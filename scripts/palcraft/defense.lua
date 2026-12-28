local access = require("palcraft/access")
local logistics = require("palcraft/logistics")
local supply = require("palcraft/battle_supply")
local places = require("palcraft/place_names")
local M = {}
local MAX_RESPONDERS, POST_RANGE, MAX_POSTS = 3, 16, 64
local function awake(inst)
    return inst and inst:IsValid() and not inst:IsInLimbo() and not inst:IsAsleep()
end
local function living(inst)
    return awake(inst) and inst.components.health and not inst.components.health:IsDead() and not inst:HasTag("playerghost")
end
local function inside(base, inst)
    return inst and inst:IsValid() and base.inst:GetDistanceSqToInst(inst) <= base.radius ^ 2
end
local function eligible(base, pet)
    local w = living(pet) and pet.components.pal_worker
    return w and w.base == base.inst and base.workers[pet] and not w.followonly and not w.standby
        and not (pet.sg and pet.sg:HasStateTag("frozen"))
        and not w.pending_release and not w.virtual and not w.quick and not w.returning
        and base:IsMember(access.Owner(pet)) and inside(base, pet)
end

function M.Assigned(w)
    return w.base and not w.followonly and (w.guard == true or w.guard == nil and w.plan and w.plan.role == "guard") or false
end

function M.Stop(pet)
    local duty = pet._pal_defense
    if not duty then return end
    pet._pal_defense = nil
    local c = pet.components
    if c.combat then c.combat:SetTarget(nil) end
    if c.locomotor then c.locomotor:Stop() end
    if duty.switched then require("palcraft/pal_skills").EndDefense(pet) end
    if living(pet) then
        if c.health:GetPercent() < 0.3 then c.pal_worker.rest_requested = true end
        c.pal_worker:SetStatus("idle", "警报解除，返回原岗")
    end
end

function M.Release(pet)
    local w = pet.components.pal_worker
    if w.base and w.base:IsValid() and M.Assigned(w) then
        w.base.components.pal_base_terminal.defense_summary = "守卫离岗，请检查排班"
    end
    M.Stop(pet)
    w.guard, w.guard_anchor = nil, nil
end

local facilities = {
    pc_pal_bed = { "pal_rest", "宠物窝" }, pc_pal_bed_improved = { "pal_rest", "改善宠物窝" },
    pc_shadow_spa = { "pal_rest", "温泉" }, pc_pal_feeder = { "pal_feeder", "自动食槽" },
    pc_pal_furnace = { "pal_furnace", "伙伴熔炉" }, pc_flesh_nursery = { "pal_nursery", "孵化巢" },
    cookpot = { "stewer", "烹饪锅" },
}

-- A managed work area can extend outside camp. Defense cannot. A storage
-- owner authorizes withdrawals separately from protecting the building.
local function validPost(base, anchor, stores)
    if not anchor or anchor == base.inst then return true end
    if not inside(base, anchor) or anchor:IsInLimbo() or anchor:HasTag("burnt")
        or anchor.components.inventoryitem or anchor:HasTag("player") or anchor:HasTag("pal_companion") then return false end
    local c = anchor.components
    local site = c.pal_workplace
    if site and (site.unbound or site.base and site.base ~= base.id) then return false end
    if anchor.prefab == "pc_pal_workpost" then
        return logistics.ManagedArea(base, anchor) and access.BaseFor(anchor, site.builder) == base.inst
    end
    if logistics.IsWarehouse(anchor) then
        if stores then return stores[anchor] == true end
        local owner = access.Owner(anchor)
        return c.pal_storage_owner ~= nil and base:IsMember(owner) and access.BaseFor(anchor, owner) == base.inst
    end
    local def = facilities[anchor.prefab]
    if not def or not c[def[1]] then return false end
    local owner = c[def[1]].owner or c.pal_supply and c.pal_supply.owner or c.pal_storage_owner and c.pal_storage_owner.owner
    return base:IsMember(owner) and access.BaseFor(anchor, owner) == base.inst
end

function M.Posts(base, entities)
    local rows, selected, stores = {}, {}, {}
    for _, box in ipairs(logistics.Warehouses(base)) do stores[box] = true end
    for pet in pairs(base.workers) do
        local w = pet:IsValid() and pet.components.pal_worker
        if w and w.base == base.inst and w.guard_anchor then selected[w.guard_anchor.GUID] = true end
    end
    if not entities then
        local x, y, z = base.inst.Transform:GetWorldPosition()
        entities = TheSim:FindEntities(x, y, z, base.radius, nil, { "INLIMBO" })
    end
    for _, entity in ipairs(entities) do
        local def = facilities[entity.prefab]
        if (def or stores[entity] or entity.prefab == "pc_pal_workpost") and validPost(base, entity, stores) then
            local name = def and def[2] or places.Name(stores[entity] and entity.components.pal_storage_owner
                or entity.components.pal_workplace)
            rows[#rows + 1] = { guid = entity.GUID, prefab = entity.prefab, name = name, location = places.Location(base, entity),
                distance = math.floor(math.sqrt(base.inst:GetDistanceSqToInst(entity)) * 2.5) / 10 }
        end
    end
    table.sort(rows, function(a, b)
        if selected[a.guid] ~= selected[b.guid] then return selected[a.guid] == true end
        return a.distance < b.distance or a.distance == b.distance and a.guid < b.guid
    end)
    local omitted = math.max(0, #rows - MAX_POSTS)
    for i = #rows, MAX_POSTS + 1, -1 do rows[i] = nil end
    -- Equal bearings and rounded distances can still coincide. Number only
    -- ambiguous labels, independent of the selected-post sort order.
    local labels = {}
    for _, row in ipairs(rows) do
        local key = places.Short(row.name, 9) .. ":" .. row.location .. ":" .. row.distance
        labels[key] = labels[key] or {}
        table.insert(labels[key], row)
    end
    for _, group in pairs(labels) do
        if #group > 1 then
            table.sort(group, function(a, b) return a.guid < b.guid end)
            for i, row in ipairs(group) do row.name = i .. "号" .. row.name end
        end
    end
    return rows, omitted
end

local function listedPost(base, anchor)
    if not validPost(base, anchor) then return false end
    for _, row in ipairs(M.Posts(base)) do if row.guid == anchor.GUID then return true end end
    return false
end

function M.Assign(base, player, pet, enabled, anchor)
    if TheWorld.ismastersim == false or not logistics.CanManage(base, player) or not pet or not pet:IsValid()
        or not base.workers[pet] or access.Owner(pet) ~= player.userid then return false, "NOT_OWNER" end
    local w = pet.components.pal_worker
    if not w or w.base ~= base.inst or w.followonly or w.pending_release or type(enabled) ~= "boolean" then
        return false, "NOT_STATIONED"
    end
    if enabled and (pet.components.health:IsDead() or w:Level("guard") <= 0 or pet.pal_species.id == "butterfly") then
        return false, "NOT_GUARD"
    end
    if enabled and (not inside(base, pet) or w.pending_base_id) then return false, "NOT_STATIONED" end
    if anchor == base.inst then anchor = nil end
    if enabled and anchor and not listedPost(base, anchor) then return false, "INVALID_POST" end
    if not enabled or w.guard_anchor ~= anchor then
        M.Stop(pet)
        if w.job and w.job.kind == "guard" then
            w:CancelJob()
            pet.components.locomotor:Stop()
        end
    end
    w.guard, w.guard_anchor = enabled, enabled and anchor or nil
    return true
end

local function protects(w, target)
    local post = w.guard_anchor
    return not post or post == w.base or w.base and w.base:IsValid() and validPost(w.base.components.pal_base_terminal, post)
        and post:GetDistanceSqToInst(target) <= POST_RANGE ^ 2
end

function M.CanSupply(pet)
    local duty, w = pet._pal_defense, pet.components.pal_worker
    if not duty or not duty.base or not (duty.kind == "intercept" or duty.kind == "aid" or duty.kind == "fire") then return false end
    local base = duty.base
    if base.removed or base.offscreen or not base.inst:IsValid() or not base.defense_active
        or not eligible(base, pet) or pet.components.health:GetPercent() < 0.3 or w:Level("guard") <= 0
        or not (M.Assigned(w) or duty.kind == "intercept" and w.rift_guard and w.guard ~= false) then return false end
    return inside(base, duty.target) and protects(w, duty.target)
end
local function boss(enemy)
    return enemy:HasTag("epic") or enemy:HasTag("boss")
end
local function lunar(enemy)
    return enemy.prefab == "lunarthrall_plant" or enemy.prefab == "lunarthrall_plant_vine"
end
local function threatened(base, enemy)
    if not living(enemy) or not inside(base, enemy) or not enemy.components.combat or enemy:HasTag("player")
        or enemy:HasTag("pal_companion") or enemy.components.health:IsInvincible() then return false end
    local follower = enemy.components.follower
    if follower and follower.leader then
        local leader = follower.leader
        if leader.components.inventoryitem then leader = leader.components.inventoryitem:GetGrandOwner() end
        if leader and (leader:HasTag("player") or leader:HasTag("pal_companion")) then return false end
    end
    if lunar(enemy) then return true end
    local victim = enemy.components.combat.target
    if not awake(victim) or not inside(base, victim) or not base:IsMember(access.Owner(victim)) then return false end
    if victim.components.health and not living(victim) then return false end
    return victim:HasTag("player") or base.workers[victim] or victim:HasTag("structure") or victim == base.inst
end

function M.CanTarget(pet, target, pursuit)
    local duty = pet._pal_defense
    if not duty or duty.kind ~= "intercept" or not target or not target:IsValid() then return false end
    local base, w = duty.base, pet.components.pal_worker
    return base.defense_active and not base.offscreen and not base.removed and eligible(base, pet)
        and w:Level("guard") > 0 and pet.pal_species.id ~= "butterfly" and not boss(target)
        and (pursuit or pet:GetDistanceSqToInst(target) <= 6 ^ 2)
        and protects(w, target) and target._pal_responder_base == base.inst and threatened(base, target)
        and pet.components.health:GetPercent() >= 0.3
end

local function allies(base, center, radius)
    local result = {}
    local function add(ally)
        if living(ally) and base:IsMember(access.Owner(ally)) and inside(base, ally)
            and center:GetDistanceSqToInst(ally) <= radius ^ 2 then result[#result + 1] = ally end
    end
    for pet in pairs(base.workers) do
        local w = pet:IsValid() and pet.components.pal_worker
        if w and not w.virtual and w.base == base.inst then add(pet) end
    end
    for _, player in ipairs(AllPlayers) do add(player) end
    return result
end
function M.Allies(pet, radius, eligible)
    local result = allies(pet._pal_defense.base, pet, radius)
    local w = pet.components.pal_worker
    if w.guard_anchor or eligible then
        for i = #result, 1, -1 do
            local ally = result[i]
            if w.guard_anchor and not protects(w, ally) or eligible and not eligible(ally) then
                table.remove(result, i)
            end
        end
    end
    if #result > MAX_RESPONDERS then
        table.sort(result, function(a, b)
            local x, y = a.components.health:GetPercent(), b.components.health:GetPercent()
            return x < y or x == y and a.GUID < b.GUID
        end)
        for i = #result, MAX_RESPONDERS + 1, -1 do result[i] = nil end
    end
    return result
end

local function fireInCamp(base, target)
    if not supply.Burning(target) or not awake(target) or not inside(base, target) then return false end
    local owner = access.Owner(target)
    return not owner or base:IsMember(owner) and access.BaseFor(target, owner) == base.inst
end

function M.FireTarget(pet, target)
    local duty = pet._pal_defense
    return duty and duty.kind == "fire" and target._pal_responder_base == duty.base.inst
        and fireInCamp(duty.base, target) and protects(pet.components.pal_worker, target)
end

-- An entity in overlapping bases has one responding terminal. Keep its
-- existing owner while the encounter is still inside that owner's radius.
local function claim(base, target)
    local previous = target._pal_responder_base
    if previous and previous:IsValid() and previous ~= base.inst then
        local old = previous.components.pal_base_terminal
        if old and not old.removed and not old.offscreen and inside(old, target)
            and (fireInCamp(old, target) or threatened(old, target)) then return false end
    end
    target._pal_responder_base = base.inst
    return true
end

local function scan(base)
    local fires, enemies, giant = {}, {}, nil
    local x, y, z = base.inst.Transform:GetWorldPosition()
    for _, item in ipairs(TheSim:FindEntities(x, y, z, base.radius, nil, { "INLIMBO", "FX" },
            { "_combat", "fire", "smolder", "burning" })) do
        if awake(item) then
            if fireInCamp(base, item) and claim(base, item) then fires[#fires + 1] = item
            elseif living(item) and boss(item) then giant = item
            elseif threatened(base, item) and claim(base, item) then enemies[#enemies + 1] = item end
        end
    end
    return fires, enemies, giant
end

local function announce(base, text, active)
    base.inst:PushEvent("pal_defense_alert", { active = active, text = text })
    for _, player in ipairs(AllPlayers) do
        if player:IsValid() and base:IsMember(player.userid) then
            player:PushEvent("pal_defense_alert", { base = base.inst, active = active, text = text })
            require("palcraft/activity_log").Defense(base, player, text, active)
        end
    end
end

local function retreatPoint(pet, duty)
    local home, danger = duty.base.inst:GetPosition(), duty.target:GetPosition()
    local x, z = home.x - danger.x, home.z - danger.z
    if x == 0 and z == 0 then x = 1 end
    local factor = math.min(8, duty.base.radius / 2) / math.sqrt(x * x + z * z)
    local point = Vector3(home.x + x * factor, home.y, home.z + z * factor)
    if require("palcraft/rules").SafeGround(point.x, point.y, point.z) then return point end
    return home
end

function M.Step(pet)
    local duty = pet._pal_defense
    if not duty then return false end
    local base, kind, target = duty.base, duty.kind, duty.target
    if not base.defense_active or base.offscreen or not eligible(base, pet) or not awake(target)
        or kind ~= "evacuate" and pet.components.health:GetPercent() < 0.3 then
        M.Stop(pet)
        return false
    end
    local move = pet.components.locomotor
    if kind == "intercept" then
        if not M.CanTarget(pet, target, true) then M.Stop(pet) return false end
        if pet.components.combat.target ~= target then pet.components.combat:SetTarget(target) end
    elseif kind == "evacuate" then
        local point, here = retreatPoint(pet, duty), pet:GetPosition()
        if (point.x - here.x) ^ 2 + (point.z - here.z) ^ 2 > 3 ^ 2 then move:GoToPoint(point, nil, true)
        else move:Stop() end
    elseif not inside(base, target) or not protects(pet.components.pal_worker, target)
        or kind == "fire" and not M.FireTarget(pet, target) or kind == "aid" and not living(target) then
        M.Stop(pet)
        return false
    elseif pet:GetDistanceSqToInst(target) > 3 ^ 2 then
        move:GoToPoint(target:GetPosition(), nil, true)
    else
        move:Stop()
        if kind == "fire" then
            supply.Extinguish(pet, target, base.defense_fires)
        end
        -- The existing combat brain casts support skills on its normal tick.
    end
    return true
end

local status = { evacuate = "警报：撤往安全位置", intercept = "守卫：截击来敌", aid = "守卫：救护伤员", fire = "守卫：扑灭火点" }
local function respond(base, pet, kind, target)
    local w, current = pet.components.pal_worker, pet._pal_defense
    -- A nearer responder can put out this fire (or a neighbouring one)
    -- synchronously while the same dispatch queue is being drained.
    if kind == "fire" and (not eligible(base, pet) or not M.Assigned(w)
        or target._pal_responder_base ~= base.inst or not fireInCamp(base, target)
        or not protects(w, target)) then return false end
    if not current or current.kind ~= kind then
        M.Stop(pet)
        local switched = kind == "intercept" or kind == "aid"
        if switched and not require("palcraft/pal_skills").BeginDefense(pet) then return false end
        w:CancelJob()
        w:ExitRoutine()
        pet.components.combat:SetTarget(nil)
        pet._pal_defense = { base = base, kind = kind, switched = switched }
        if kind == "evacuate" and pet.pal_species.id == "butterfly" then require("palcraft/talents").PollenMist(pet) end
        w:SetStatus("combat", status[kind])
    end
    pet._pal_defense.target = target
    return M.Step(pet)
end

local function nearest(pet, list, check)
    local best, distance
    for _, item in ipairs(list) do
        if protects(pet.components.pal_worker, item) and check(item) then
            local d = pet:GetDistanceSqToInst(item)
            if not distance or d < distance then best, distance = item, d end
        end
    end
    return best
end

local function patientFilter(pet)
    local skills = require("palcraft/pal_skills")
    local combat = require("palcraft/pal_combat")
    local g = pet.components.pal_genetics
    local list = skills.ActivePreset(pet) == "adventure" and g.skills or g.career.reserve_skills or g.learned_skills
    local heals = {}
    for _, id in ipairs(list or {}) do
        local d = skills.Skills[id]
        if d and d.heal and skills.Compatible(pet, id) then heals[#heals+1] = d end
    end
    if #heals == 0 then return end
    return function(patient)
        for _, skill in ipairs(heals) do
            if combat.CanSupport(patient, skill) then return true end
        end
        return false
    end
end

local utility = require("palcraft/utility_ai")
local function plan(base, awake_workers, fires, enemies, giant)
    local queue, selected, patients = {}, {}, allies(base, base.inst, base.radius)
    local alarm = giant or fires[1] or enemies[1]
    for pet, w in pairs(awake_workers) do
        if eligible(base, pet) then
            local id, c = pet.pal_species.id, pet.components
            local assigned = M.Assigned(w)
            local kind, target, priority
            if id == "butterfly" or c.health:GetPercent() < 0.3 then
                selected[pet] = respond(base, pet, "evacuate", alarm)
            elseif (assigned or w.rift_guard and w.guard ~= false) and w:Level("guard") > 0 and not w.rest_requested
                and not w.tribute_delivery and (not c.pal_sanity or c.pal_sanity:CanAct())
                and not (pet.sg and pet.sg:HasStateTag("frozen")) then
                if assigned and w:Level("extinguish") > 0 then
                    kind, priority, target = "fire", 3, nearest(pet, fires, supply.Burning)
                end
                if not target and assigned and id == "bee" then
                    kind, priority = "aid", 2
                    local check = patientFilter(pet)
                    if check then target = nearest(pet, patients, check) end
                end
                if not target and not giant then
                    kind, priority = "intercept", 1
                    target = nearest(pet, enemies, function(enemy) return assigned or lunar(enemy) end)
                end
                if target then
                    queue[#queue + 1] = { pet = pet, target = target, kind = kind,
                        priority = priority, score = utility.ResponseScore(w, target) }
                end
            end
        end
    end
    table.sort(queue, function(a, b)
        if a.priority ~= b.priority then return a.priority > b.priority end
        return a.score > b.score or a.score == b.score and a.pet.GUID < b.pet.GUID
    end)
    local count = 0
    for _, row in ipairs(queue) do
        if count >= MAX_RESPONDERS then break end
        if respond(base, row.pet, row.kind, row.target) then
            selected[row.pet], count = true, count + 1
        end
    end
    for pet in pairs(base.workers) do
        if pet:IsValid() and not selected[pet] then
            if giant and awake_workers[pet] and eligible(base, pet) then respond(base, pet, "evacuate", giant)
            else M.Stop(pet) end
        end
    end
end

function M.Clear(base, silent)
    if not base.defense_active then return end
    for pet in pairs(base.workers) do if pet:IsValid() then M.Stop(pet) end end
    base.defense_active, base.defense_alert, base.defense_fires, base.defense_recent = nil, nil, nil, GetTime()
    base.defense_severity = nil
    local detail = {}
    base.defense_shortage = nil
    for _, id in ipairs({"honey","silk","ice"}) do
        local used = base.defense_materials and base.defense_materials[id] or 0
        if used > 0 then
            detail[#detail+1] = require("palcraft/strings").ItemName(id).."×"..used
            if not base.defense_shortage and logistics.UsableStock(base,id) < used then base.defense_shortage = id end
        end
    end
    local spent = #detail>0 and table.concat(detail,"、") or tostring(base.defense_spent or 0).." 份"
    base.defense_summary = "警报解除，实耗 "..spent.."，恢复派工"
    if #detail>0 then base.nextscan = 0 end
    if not silent then announce(base, base.defense_summary, false) end
end

local function encounter(base, enemies, giant)
    local now = GetTime()
    local known = base.defense_active or base.defense_recent and now - base.defense_recent < supply.QUIET
    local targets = {}
    local function include(target)
        if target._pal_alert_id == base.id and target._pal_alert_round == base.defense_round then known = true end
        targets[#targets + 1] = target
    end
    -- A living enemy may re-enter. A building, by contrast, can catch fire
    -- again in a distinct incident; its GUID is not the fire's identity.
    for _, target in ipairs(enemies) do include(target) end
    if giant then include(giant) end
    if not known then
        base.defense_round, base.defense_spent = (base.defense_round or 0) + 1, 0
        base.defense_materials, base.defense_shortage = {}, nil
    end
    for _, target in ipairs(targets) do
        target._pal_alert_id, target._pal_alert_round = base.id, base.defense_round
    end
    base.defense_recent, base.defense_sources = now, targets
end

function M.Save(base, refs)
    local sources = {}
    for _, target in ipairs(base.defense_sources or {}) do
        if target:IsValid() and target.persists ~= false then
            sources[#sources + 1] = target.GUID
            refs[#refs + 1] = target.GUID
        end
    end
    return { summary = base.defense_summary, round = base.defense_round, spent = base.defense_spent,
        materials = logistics.Copy(base.defense_materials),
        sources = sources, age = base.defense_recent and GetTime() - base.defense_recent }
end

function M.Load(base, saved)
    if type(saved) ~= "table" then return end
    if type(saved.summary) == "string" then base.defense_summary = saved.summary end
    if type(saved.round) == "number" then base.defense_round = saved.round end
    if type(saved.spent) == "number" then base.defense_spent = saved.spent end
    base.defense_materials = {}
    for _, id in ipairs({"honey","silk","ice"}) do
        local n = type(saved.materials) == "table" and saved.materials[id]
        if type(n)=="number" and n>0 and n%1==0 and n<=(base.defense_spent or 0) then base.defense_materials[id] = n end
    end
    if type(saved.age) == "number" and saved.age >= 0 then base.defense_recent = GetTime() - saved.age end
    if type(saved.sources) == "table" then base._loaded_defense = saved.sources end
end

function M.Rebind(base, ents)
    if not base._loaded_defense then return end
    base.defense_sources = {}
    for _, guid in ipairs(base._loaded_defense) do
        local target = ents[guid] and ents[guid].entity
        if target then
            target._pal_alert_id, target._pal_alert_round = base.id, base.defense_round
            if not boss(target) then target._pal_responder_base = base.inst end
            base.defense_sources[#base.defense_sources + 1] = target
        end
    end
    base._loaded_defense = nil
end

function M.Tick(base, awake_workers)
    if TheWorld.ismastersim == false then return end
    if base.offscreen or base.removed or base.sleeping and not next(awake_workers) or not next(AllPlayers) then M.Clear(base, true) return end
    for pet, w in pairs(awake_workers) do
        if w.guard_anchor and not validPost(base, w.guard_anchor) then
            M.Release(pet)
            w.guard = false
            base.defense_summary = "守点失效，请重新安排守卫"
        end
    end
    local fires, enemies, giant = scan(base)
    local alarm = giant or fires[1] or enemies[1]
    if not alarm then M.Clear(base) return end
    local severity = giant and 3 or fires[1] and 2 or 1
    encounter(base, enemies, giant)
    base.defense_active, base.defense_fires = true, fires
    local direction = places.Location(base, alarm)
    base.defense_alert = direction .. (direction == "台旁" and "" or "侧")
        .. (giant and "首领接近，撤离" or fires[1] and "发生火情" or "来敌")
    if severity > (base.defense_severity or 0) then
        base.defense_severity = severity
        announce(base, base.defense_alert, true)
    end
    plan(base, awake_workers, fires, enemies, giant)
end

function M.Snapshot(base)
    local assigned, engaged = 0, 0
    for pet in pairs(base.workers) do
        local w = pet:IsValid() and pet.components.pal_worker
        if w and w.base == base.inst and not pet.components.health:IsDead() then
            if M.Assigned(w) then assigned = assigned + 1 end
            if pet._pal_defense and pet._pal_defense.kind ~= "evacuate" then engaged = engaged + 1 end
        end
    end
    local shortage = base.defense_shortage
    if shortage and (base.defense_active or require("palcraft/production_ledger").Active(base,shortage)
        or logistics.UsableStock(base,shortage) >= (base.defense_materials[shortage] or 0)) then shortage = nil end
    return { active = base.defense_active == true, alert = base.defense_alert or "",
        threats = base.defense_active and #(base.defense_sources or {}) or 0,
        spent = base.defense_spent or 0,
        materials = logistics.Copy(base.defense_materials), shortage = shortage,
        assigned = assigned, engaged = engaged, summary = base.battle_returns and "战备物资退回受阻，请检查原仓主的箱子"
            or base.defense_summary or (assigned == 0 and "暂无守卫" or "营地平安") }
end

return M
