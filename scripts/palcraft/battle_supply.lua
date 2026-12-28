local access = require("palcraft/access")
local logistics = require("palcraft/logistics")
local items = require("palcraft/items")
local M = {}
local purposes = { "guard", "adventure" }
local materials = { honey = true, silk = true, ice = true }
local recipes = {
    honey_aid = { species = "bee", prefab = "honey", cost = 1 },
    life_bloom = { species = "bee", prefab = "honey", cost = 2 },
    web_ambush = { species = "spider_warrior", prefab = "silk", cost = 1 },
    cold_breath = { species = "icehound", prefab = "ice", cost = 1 },
    frost_firefight = { species = "icehound", prefab = "ice", cost = 1 },
}

-- Describe a possible upgrade, never a reservation or permission to spend.
function M.RecipeFor(id)
    local recipe = recipes[id]
    if recipe then return recipe.species, recipe.prefab, recipe.cost end
end

local LOCAL_RANGE, ONCE = 12, 60
M.QUIET = 90
local function window() return TUNING and TUNING.TOTAL_DAY_TIME or 480 end
local function integer(n, max)
    return type(n) == "number" and n >= 0 and n <= max and n % 1 == 0
end

-- Store elapsed time, not server clock deadlines. A reconnect, new guard or
-- permission toggle cannot reset either the encounter or rolling allowance.
function M.Save(storage)
    local saved, now = {}, GetTime()
    for _, purpose in ipairs(purposes) do
        local rule = storage.battle and storage.battle[purpose]
        if rule then
            local row = { auto = rule.auto, limit = rule.limit, base = rule.base, owner = rule.owner,
                used = rule.used, round = rule.round, age = rule.last and now - rule.last, history = {} }
            for _, spend in ipairs(rule.history) do
                if now - spend.at < window() then
                    row.history[#row.history + 1] = { amount = spend.amount, age = now - spend.at }
                end
            end
            saved[purpose] = row
        end
    end
    return next(saved) and saved or nil
end

function M.Load(storage, saved)
    storage.battle = {}
    for _, purpose in ipairs(purposes) do
        local row = type(saved) == "table" and saved[purpose]
        if type(row) == "table" and type(row.base) == "string" and row.owner == access.Owner(storage.inst)
            and integer(row.limit, 20) and integer(row.used, 20) then
            local rule = { base = row.base, owner = row.owner, limit = row.limit, auto = row.auto == true,
                used = row.used, round = row.round, history = {} }
            if type(row.age) == "number" and row.age >= 0 then rule.last = GetTime() - row.age end
            for _, spend in ipairs(type(row.history) == "table" and row.history or {}) do
                if #rule.history < 40 and type(spend) == "table" and integer(spend.amount, 2)
                    and type(spend.age) == "number" and spend.age >= 0 and spend.age < window() then
                    rule.history[#rule.history + 1] = { amount = spend.amount, at = GetTime() - spend.age }
                end
            end
            storage.battle[purpose] = rule
        end
    end
end

local function getRule(base, box, purpose)
    local storage = box and box:IsValid() and box.components.pal_storage_owner
    local rule = storage and storage.battle and storage.battle[purpose]
    if rule and rule.base == base.id and rule.owner == access.Owner(box) and base:IsMember(rule.owner) then
        return rule
    end
end

function M.Configure(base, player, box, purpose, mode, limit)
    if TheWorld.ismastersim == false or not logistics.CanManage(base, player) or not box or not box:IsValid() or box:HasTag("burnt")
        or access.Owner(box) ~= player.userid or not box.components.pal_storage_owner
        or logistics.Find(base, logistics.ID(box)) ~= box then return false, "NOT_OWNER" end
    if purpose ~= "guard" and purpose ~= "adventure" or mode ~= "off" and mode ~= "manual" and mode ~= "auto"
        or not integer(limit, 20) then return false, "INVALID_POLICY" end
    if mode ~= "off" and not logistics.AllowsWithdrawal(base, box) then return false, "UNAUTHORIZED" end
    local storage = box.components.pal_storage_owner
    storage.battle = storage.battle or {}
    local rule = storage.battle[purpose] or { used = 0, history = {} }
    rule.owner, rule.base, rule.limit = player.userid, base.id, limit
    rule.revision = (rule.revision or 0) + 1
    rule.auto, rule.once = mode == "auto", mode == "manual" and GetTime() + ONCE or nil
    storage.battle[purpose] = rule
    return true
end

function M.Revoke(storage)
    -- Disabling warehouse withdrawal also expires outstanding packing offers,
    -- even when no guard or adventure enhancement rule was configured.
    if storage then storage._pc_withdraw_epoch = (storage._pc_withdraw_epoch or 0) + 1 end
    for _, rule in pairs(storage and storage.battle or {}) do
        rule.auto, rule.once = false, nil
        rule.revision = (rule.revision or 0) + 1
    end
end

local function quota(rule, base)
    local now, used = GetTime(), 0
    for i = #rule.history, 1, -1 do
        local spend = rule.history[i]
        if now - spend.at >= window() then table.remove(rule.history, i)
        else used = used + spend.amount end
    end
    local current = rule.used
    if base then
        if rule.round ~= base.defense_round or not base.defense_active and base.defense_recent
            and now - base.defense_recent >= M.QUIET then current = 0 end
    elseif rule.last and now - rule.last >= M.QUIET then current = 0 end
    local rolling = math.max(0, rule.limit * 2 - used)
    return math.max(0, math.min(rolling, rule.limit - current)), rolling, current
end

local function mode(rule)
    if (rule.once or 0) > GetTime() then return "manual" end
    return rule.auto and "auto" or "off"
end

function M.Snapshot(base, box)
    local result = {}
    for _, purpose in ipairs(purposes) do
        local rule = getRule(base, box, purpose) or { limit = 2, history = {}, used = 0 }
        local left, rolling = quota(rule, purpose == "guard" and base)
        result[purpose] = { mode = mode(rule), limit = rule.limit, left = left, rolling_left = rolling,
            manual_left = math.max(0, math.ceil((rule.once or 0) - GetTime())) }
    end
    return result
end

function M.GuardFloor(base, box, prefab)
    if not materials[prefab] then return 0 end
    local rule = getRule(base, box, "guard")
    if not rule or mode(rule) == "off" then return 0 end
    return (quota(rule, base))
end

function M.Reserved(base, box, prefab)
    local left = M.GuardFloor(base, box, prefab)
    if left <= 0 then return 0 end
    return math.min(left, logistics.Unreserved(base, box, prefab))
end

local function context(pet)
    if not pet:IsValid() then return end
    local c = pet.components
    local w, owner = c.pal_worker, c.pal_companion and c.pal_companion.owner
    if not w or not owner or w.virtual or w.pending_base_id or w.pending_release or w.returning
        or require("palcraft/rules").Disengaged(pet)
        or pet:IsInLimbo() or pet:IsAsleep()
        or not c.health or c.health:IsDead() or (c.pal_sanity and not c.pal_sanity:CanAct()) then return end
    local duty = pet._pal_defense
    if duty then
        if require("palcraft/defense").CanSupply(pet) then return duty.base, "guard" end
    elseif w.followonly and not w.base then
        local player = c.pal_companion:GetOwnerPlayer()
        local anchor = access.BaseFor(pet, owner)
        if anchor and player and player.userid == owner and not player:IsInLimbo() and not player:HasTag("playerghost")
            and player.components.health and not player.components.health:IsDead() and pet:GetDistanceSqToInst(player) <= 16 ^ 2 then
            return anchor.components.pal_base_terminal, "adventure"
        end
    end
end

-- Damage, healing and inventory callbacks can all change the caster's duty.
-- Never bill the next camp or the next team for an earlier cast.
function M.CastContext(pet, skill)
    local recipe = recipes[skill.id]
    if not recipe or not pet.pal_species or pet.pal_species.id ~= recipe.species then return end
    local base, purpose = context(pet)
    if not base then return end
    return { pet = pet, recipe = recipe, owner = access.Owner(pet), base = base, purpose = purpose,
        order = pet.pal_combat_order, gear = pet.components.pal_genetics.gear,
        skill = skill.id, preset = require("palcraft/pal_skills").ActivePreset(pet),
        duty = pet._pal_defense, round = purpose == "guard" and base.defense_round }
end

local function sameCast(cast)
    local pet, base = cast.pet, cast.base
    local camp, purpose = context(pet)
    local skills = require("palcraft/pal_skills")
    return camp == base and purpose == cast.purpose and access.Owner(pet) == cast.owner
        and pet.pal_combat_order == cast.order and pet.components.pal_genetics.gear == cast.gear
        and skills.ActivePreset(pet) == cast.preset and skills.IsEquipped(pet, cast.skill)
        and pet._pal_defense == cast.duty and (purpose ~= "guard" or base.defense_round == cast.round)
end

local function canTake(base, box, purpose, pet, rule)
    return rule and mode(rule) ~= "off" and getRule(base, box, purpose) == rule
        and not box:HasTag("burnt") and logistics.AllowsWithdrawal(base, box) and pet:GetDistanceSqToInst(box) <= LOCAL_RANGE ^ 2
end

local function returnItems(base, escrow, owner, box_id)
    for _, row in ipairs(escrow) do
        local item, source = row.item, row.source
        if item:IsValid() and not item.components.inventoryitem.owner and source.inst:IsValid()
            and source.component == source.inst.components.container and access.Owner(source.inst) == owner then
            source.component:GiveItem(item, nil, nil, false)
        end
        if item:IsValid() and not item.components.inventoryitem.owner then
            if base.removed then
                items.Drop(item, base.inst)
            else
                -- Serialize a failed physical return once, just like A-Life
                -- cargo. It is not stock and cannot be spent by another cast.
                base.battle_returns = base.battle_returns or {}
                base.battle_returns[#base.battle_returns + 1] = { owner = owner, box_id = box_id,
                    prefab = item.prefab, count = logistics.Quantity(item), record = item.GetSaveRecord and item:GetSaveRecord() }
                item:Remove()
            end
        end
    end
end

function M.RetryReturns(base, closing)
    if not base.battle_returns or base.battle_busy then return end
    local boxes = not closing and logistics.Warehouses(base) or {}
    for i = #base.battle_returns, 1, -1 do
        local row = base.battle_returns[i]
        local candidates = {}
        for _, box in ipairs(boxes) do
            if access.Owner(box) == row.owner and (logistics.ID(box) == row.box_id or logistics.AllowsWithdrawal(base, box)) then
                candidates[#candidates + 1] = box
            end
        end
        if closing or #candidates > 0 then
            local item
            if row.record and SpawnSaveRecord then item = SpawnSaveRecord(row.record)
            else item = SpawnPrefab(row.prefab) end
            if item then
                local stack = item.components.stackable
                if stack and stack.SetStackSize then stack:SetStackSize(row.count)
                elseif stack then stack.count = row.count end
                local dest
                for _, box in ipairs(candidates) do
                    local accepts, room = logistics.Accepts(base, box, item)
                    if accepts and room >= row.count then
                        if logistics.ID(box) == row.box_id then dest = box break end
                        dest = dest or box
                    end
                end
                if closing or dest then
                    table.remove(base.battle_returns, i)
                    if closing then items.Drop(item, base.inst)
                    else
                        returnItems(base, { { item = item, source = { inst = dest, component = dest.components.container } } },
                            row.owner, row.box_id)
                    end
                else item:Remove() end
            end
        end
    end
    if #base.battle_returns == 0 then base.battle_returns = nil end
end

function M.LoadReturns(base, saved)
    for _, row in ipairs(type(saved) == "table" and saved or {}) do
        if type(row) == "table" and materials[row.prefab] and type(row.owner) == "string" and type(row.box_id) == "string"
            and integer(row.count, 2) and row.count > 0
            and (not row.record or type(row.record) == "table" and row.record.prefab == row.prefab) then
            base.battle_returns = base.battle_returns or {}
            base.battle_returns[#base.battle_returns + 1] = logistics.Copy(row)
        end
    end
end

local function spend(cast, box, rule, apply)
    local base, pet, purpose, recipe = cast.base, cast.pet, cast.purpose, cast.recipe
    local guard = purpose == "guard"
    local available = guard and logistics.Unreserved or logistics.Available
    local cost, prefab = recipe.cost, recipe.prefab
    if not canTake(base, box, purpose, pet, rule) or quota(rule, guard and base) < cost
        or available(base, box, prefab) < cost then return false end
    if prefab == "honey" then
        local trait = require("palcraft/pal_traits").GetEffect(pet, "honey_save")
        local gear = require("palcraft/pal_gear").GetModifiers(pet).honey_save
        if math.random() < 1 - (1 - trait) * (1 - gear) then cost = cost - 1 end
    end
    -- Detach one complete recipe. Item callbacks may change either the target
    -- or access rights, so validate them again before granting any benefit.
    local source = { inst = box, component = box.components.container,
        available = function(name) return available(base, box, name) end }
    local owner, box_id, revision = rule.owner, logistics.ID(box), rule.revision
    local function refund(rows) returnItems(base, rows, owner, box_id) end
    local escrow = logistics.Extract({ source }, { [prefab] = cost }, refund)
    if not escrow then return false end
    local left, _, current = quota(rule, guard and base)
    if not sameCast(cast) or not canTake(base, box, purpose, pet, rule)
        or source.component ~= box.components.container or logistics.ID(box) ~= box_id or rule.revision ~= revision
        or left < cost or not logistics.AboveFloor(base, box, prefab, guard) or not apply() then
        refund(escrow)
        return false
    end
    rule.once, rule.last, rule.used = nil, GetTime(), current + cost
    if guard then rule.round = base.defense_round end
    if cost > 0 then
        rule.history[#rule.history + 1] = { at = rule.last, amount = cost }
        if guard then
            base.defense_spent = (base.defense_spent or 0) + cost
            local spent = base.defense_materials or {}
            spent[prefab] = (spent[prefab] or 0) + cost
            base.defense_materials = spent
        end
        logistics.ConsumeEscrow(escrow, base)
    end
    return true
end

local function attempt(cast, apply)
    if TheWorld.ismastersim == false or not cast or cast.base.battle_busy or not sameCast(cast) then return false end
    local base, purpose = cast.base, cast.purpose
    for _, box in ipairs(logistics.Warehouses(base)) do
        local rule = getRule(base, box, purpose)
        if rule then
            base.battle_busy = true
            local ok, result = pcall(spend, cast, box, rule, apply)
            base.battle_busy = nil
            if not ok then error(result, 0) end
            if result then return true end
        end
    end
    return false
end

local function heal(cast, skill, combat, recipients)
    local pet = cast.pet
    local pending = skill.hot and skill.heal * require("palcraft/pal_growth").GetStats(pet).healing or 0
    local bonus = 0.1 * combat.EffectScale(pet)
    local function candidates()
        return combat.Allies(pet, skill.radius, function(ally)
            local health = ally.components.health
            local attached = recipients and recipients[ally] and ally._pal_hot_until
                and (ally._pal_hot_until[skill.id] or 0) > GetTime()
            return (not skill.hot or attached) and health and not health:IsDead() and not health:IsInvincible() and not ally:HasTag("playerghost")
                and (health.GetMaxWithPenalty and health:GetMaxWithPenalty() or health.maxhealth)
                    - health.currenthealth >= health.maxhealth * (bonus + pending)
                and (ally._pal_aid_until or 0) <= GetTime()
        end)
    end
    if #candidates() == 0 then return false end
    return attempt(cast, function()
        local applied = false
        for _, ally in ipairs(candidates()) do
            local health = ally.components.health
            local before = health.currenthealth
            health:DoDelta(health.maxhealth * bonus, true, "pal_honey_boost")
            if health.currenthealth > before then
                ally._pal_aid_until = GetTime() + (skill.duration or 3)
                applied = true
            end
        end
        return applied
    end)
end

local function control(cast, skill, target, combat)
    local pet = cast.pet
    local function candidates()
        local result = {}
        if not target or not target:IsValid() or pet:GetDistanceSqToInst(target) > 6 ^ 2 then return result end
        for _, enemy in ipairs(combat.EnemiesNear(pet, target, 4)) do
            if enemy ~= target and not enemy:HasTag("boss") and not enemy:HasTag("epic")
                and enemy.components.locomotor and (enemy._pal_slow_until or 0) <= GetTime()
                and (enemy:HasTag("hostile") or enemy.components.combat.target == pet) then
                result[#result + 1] = enemy
                if #result == 2 then break end
            end
        end
        return result
    end
    if #candidates() == 0 then return false end
    return attempt(cast, function()
        local applied = false
        for _, enemy in ipairs(candidates()) do
            combat.SkillEffects(pet, enemy, { id = skill.id, slow = skill.slow, duration = skill.duration })
            applied = applied or (enemy._pal_slow_until or 0) > GetTime()
        end
        return applied
    end)
end

-- The original skill owns its one cooldown, including manual casts. Only an
-- owner's explicit per-box policy can authorize a withdrawal.
function M.Enhance(pet, skill, target, dealt, manual, recipients, cast)
    local recipe = recipes[skill.id]
    if not recipe or not pet.pal_species or pet.pal_species.id ~= recipe.species then return false end
    local genes = pet.components.pal_genetics
    local deadline = genes and genes.skill_cooldowns and genes.skill_cooldowns[skill.id]
    if not deadline or deadline <= GetTime() then return false end
    genes._boost_checked = genes._boost_checked or {}
    if genes._boost_checked[skill.id] == deadline then return false end
    genes._boost_checked[skill.id] = deadline
    if not cast or cast.pet ~= pet or cast.recipe ~= recipe or not sameCast(cast) then return false end
    local combat = require("palcraft/pal_combat")
    if skill.heal then return heal(cast, skill, combat, recipients) end
    if skill.slow and dealt and dealt > 0 then return control(cast, skill, target, combat) end
    return false
end

function M.Burning(target)
    local c = target and target:IsValid() and target.components
    local b = c and c.burnable
    return b and not c.fueled and not target:HasTag("campfire") and not target:HasTag("controlled_burner")
        and (b:IsBurning() or b.IsSmoldering and b:IsSmoldering() or target:HasTag("smolder")) or false
end

local function putOut(target)
    if not M.Burning(target) then return false end
    target.components.burnable:Extinguish()
    if M.Burning(target) then return false end
    if target:IsValid() and target.components.propagator then target.components.propagator:StopSpreading() end
    return true
end

function M.Extinguish(pet, target, fires)
    local w = pet.components.pal_worker
    if TheWorld.ismastersim == false or not w or w:Level("extinguish") <= 0 or w.virtual or w.standby
        or pet:IsAsleep() or pet.components.health:IsDead() or not target or not target:IsValid()
        or pet:GetDistanceSqToInst(target) > 3 ^ 2 then return false end
    local skills = require("palcraft/pal_skills")
    local cast = fires and M.CastContext(pet, skills.Skills.frost_firefight)
    if not putOut(target) then return false end
    if not cast or cast.purpose ~= "guard" or not skills.CanUseSkill(pet, "frost_firefight") then return true end
    local function nearby(fire)
        return fire ~= target and target:IsValid() and require("palcraft/defense").FireTarget(pet, fire)
            and fire:GetDistanceSqToInst(target) <= 4 ^ 2
    end
    for _, other in ipairs(fires) do
        if nearby(other) then
            attempt(cast, function()
                local n = 0
                for _, fire in ipairs(fires) do
                    if nearby(fire) and putOut(fire) then n = n + 1 end
                    if n == 2 then break end
                end
                return n > 0
            end)
            break
        end
    end
    return true
end

return M
