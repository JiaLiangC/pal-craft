local M = {}
local traits = require("palcraft/pal_traits")
local gear = require("palcraft/pal_gear")
local growth = require("palcraft/pal_growth")
local skills = require("palcraft/pal_skills")
local tuning = require("palcraft/tuning")
local rules = require("palcraft/rules")
M.Elements = {
    fire = { name = "火", strong = { ice = true, grass = true } },
    ice = { name = "冰", strong = { fire = true, rock = true } },
    thunder = { name = "雷", strong = { aquatic = true, wet = true } },
    grass = { name = "草", strong = {} }, rock = { name = "岩", strong = {} }, dark = { name = "暗", strong = {} },
}
local function now() return GetTime and GetTime() or 0 end
local function tag(inst, id) return inst.HasTag and inst:HasTag(id) end
local function alive(inst)
    return inst and (not inst.IsValid or inst:IsValid()) and not tag(inst, "INLIMBO")
        and (not inst.components or not inst.components.health or not inst.components.health:IsDead())
end
local function state(inst) return inst.components and inst.components.pal_genetics or inst end
local function ownerid(inst)
    local c = inst.components and inst.components.pal_companion
    return inst.userid or (c and c.owner) or inst.owner
end
function M.FactionMultiplier(attacker_faction, target_faction)
    if (attacker_faction == "lunar" and target_faction == "shadow") or (attacker_faction == "shadow" and target_faction == "lunar") then return 1.2 end
    return 1
end
function M.Faction(inst)
    local mods = gear.GetModifiers(inst)
    local g = growth.State(inst)
    if mods.faction then return mods.faction end
    if g.rift_affinity then return g.rift_affinity end
    if inst.pal_species and inst.pal_species.faction then return inst.pal_species.faction end
    if inst.faction then return inst.faction end
    if tag(inst, "lunar_aligned") or tag(inst, "lunarthrall") then return "lunar" end
    if tag(inst, "shadow_aligned") or tag(inst, "shadowcreature") then return "shadow" end
end
function M.Element(inst)
    if inst.pal_element then return inst.pal_element end
    local stats = growth.GetStats(inst)
    if stats then
        return stats.element
    end
    if inst.element then return inst.element end
    local element = ({ deerclops = "ice", moose = "thunder", antlion = "rock", bearger = "rock", dragonfly = "fire",
        beequeen = "grass", klaus = "dark", mutateddeerclops = "ice", mutatedbearger = "rock", mutatedwarg = "dark" })[inst.prefab]
    if element then return element end
    local d = require("palcraft/species").FromWild(inst.prefab, inst)
    return d and d.element
end
function M.IsWet(inst)
    local moisture = inst.components and inst.components.moisture
    return inst.wet == true or tag(inst, "wet") or (inst.GetIsWet and inst:GetIsWet())
        or (moisture and moisture.GetMoisture and moisture:GetMoisture() > 0) or false
end
function M.ElementMultiplier(element, target)
    local d, target_element = M.Elements[element], M.Element(target)
    if not d then return 1 end
    if element == "thunder" and (M.IsWet(target) or tag(target, "aquatic") or target.aquatic) then return 1.25 end
    local ctx = require("palcraft/ecology").Context(target)
    if element == "thunder" and ctx.rain and not ctx.cave then return 1.25 end
    if d.strong[target_element] then return 1.25 end
    if M.Elements[target_element] and M.Elements[target_element].strong[element] then return 0.85 end
    return 1
end
local function activeBuffs(inst)
    local result = {}
    for id, b in pairs(inst._pal_combat_buffs or {}) do
        if b.until_time > now() then result[id] = b end
    end
    return result
end
function M.Defense(inst)
    local stats = growth.GetStats(inst)
    local reduction, planar, shell, heavy = stats and stats.reduction or inst.reduction or 0, stats and stats.planar_defense or inst.planar_defense or 0, false
    local component = inst.components and inst.components.planardefense
    if not stats and component and component.GetDefense then planar = component:GetDefense() end
    for id, b in pairs(activeBuffs(inst)) do
        reduction = 1 - (1 - reduction) * (1 - (b.reduction or 0))
        planar = math.max(planar, (stats and stats.planar_defense or 0) + (b.planar_defense or 0))
        shell = shell or b.shell
        if b.heavy_block and not b.spent then heavy = { id = id, value = b.heavy_block } end
    end
    if inst._pal_guard and alive(inst._pal_guard.inst) and inst._pal_guard.until_time > now() then
        reduction = 1 - (1 - reduction) * (1 - inst._pal_guard.share)
    end
    return math.min(shell and 0.65 or 0.5, reduction), planar, heavy
end
local function noDamage()
    return 0, { physical = 0, planar = 0, raw_physical = 0, raw_planar = 0, total = 0 }
end
function M.EffectScale(inst)
    local stats = growth.GetStats(inst)
    return stats and math.min(1, stats.combat_scale) or 1
end
function M.ComputeDamage(attacker, target, base_dmg, skill_id, native_multiplier, hit_weight)
    if type(base_dmg) ~= "number" or base_dmg ~= base_dmg or base_dmg <= 0 or base_dmg == math.huge then return noDamage() end
    local d, stats = skills.Skills[skill_id], growth.GetStats(attacker)
    if stats and stats.combat_scale == 0 then return noDamage() end
    if skill_id and (not d or not d.power or stats and not skills.Compatible(attacker, skill_id)) then return noDamage() end
    local naked = stats and stats.base_damage or base_dmg
    local def = attacker.pal_species or require("palcraft/species").Get(state(attacker).species)
    if hit_weight ~= nil and (type(hit_weight) ~= "number" or hit_weight ~= hit_weight
        or hit_weight <= 0 or hit_weight > 1) then return noDamage() end
    local share = hit_weight or (stats and math.min(base_dmg / def.damage, 1 / (d and d.hits or 1)) or 1)
    -- A direct skill supplies its own power and planar payload. A basic hit
    -- in that swing still lands, but cannot stack another enhanced hit on it.
    local charged = stats and not d and not skills.RecentAttack(attacker, tuning.COMPANION_ATTACK_PERIOD)
    local physical = (charged and stats.damage or naked) * share
    local power = d and d.power or 1
    local buffs = activeBuffs(target)
    if skill_id == "shadow_fang" and (target._pal_mark and target._pal_mark > now() or target.high_armor or (target.components and target.components.planardefense)) then power = 1.35 end
    if skill_id == "ice_shatter" and (buffs.pal_slow or tag(target, "frozen") or (target.components and target.components.freezable and target.components.freezable:IsFrozen())) then power = 1.5 end
    local element = d and d.element or attacker.pal_element or stats and stats.element or M.Element(attacker)
    local multiplier = M.ElementMultiplier(element, target)
    -- DST passes either electric damage or an area-hit fraction to CalcDamage.
    -- Don't count a wet target twice, or scale the planar component with it.
    if native_multiplier and native_multiplier > 1 then multiplier = math.max(multiplier, native_multiplier) end
    local vulnerability = 0
    for _, b in pairs(buffs) do vulnerability = math.max(vulnerability, b.vulnerability or 0) end
    physical = physical * power * multiplier * (1 + vulnerability)
    -- Basic-hit gear never adds a second planar payload to a skill. Each hit
    -- and ricochet receives only its share of the same action's allowance.
    local effect = stats and math.min(1, stats.combat_scale) or 1
    -- Only the ceiling follows an elemental disadvantage. Do not multiply
    -- the actual gear payload (or apply career scaling a second time).
    local planar = d and math.min((d.planar or 0) * effect, naked * tuning.SKILL_PLANAR_SHARE)
        or (charged and math.min(stats.planar_damage, naked * .4 * math.min(1, multiplier)) or 0)
    local faction = d and d.faction or stats and stats.faction or M.Faction(attacker)
    local opposing = M.FactionMultiplier(faction, M.Faction(target))
    planar = planar * share * opposing
    if d and d.versus_bonus and opposing > 1 then planar = planar * (1 + d.versus_bonus) end
    local limit = naked * share * (d and tuning.COMBAT_BURST_CAP or tuning.COMBAT_SUSTAIN_CAP)
    if physical + planar > limit then
        local scale = limit / (physical + planar)
        physical, planar = physical * scale, planar * scale
    end
    if native_multiplier and native_multiplier < 1 then physical = physical * math.max(0, native_multiplier) end
    local raw_physical, raw_planar = physical, planar
    local reduction, defense, heavy = M.Defense(target)
    local pierce = ((d and d.armor_pierce or 0) + traits.GetEffect(attacker, "armor_pierce")) * effect
    local blocked = heavy and physical >= (target.components and target.components.health and target.components.health.maxhealth or 100) * 0.15
    physical = physical * (1 - reduction * (1 - math.min(1, pierce))) * (blocked and 1 - heavy.value or 1)
    planar = math.max(0, planar - defense)
    local info = { physical = physical, planar = planar, total = physical + planar, raw_physical = raw_physical,
        raw_planar = raw_planar, element = element, faction = faction, element_multiplier = multiplier,
        faction_multiplier = opposing, heavy_block = blocked and heavy.id or nil, armor_pierce = pierce }
    return info.total, info
end
local function validTarget(inst, target)
    if not alive(inst) or not alive(target) or inst == target or tag(target, "player") or tag(target, "pal_companion") then return false end
    if inst._pal_defense and not require("palcraft/defense").CanTarget(inst, target) then return false end
    local c = target.components
    if not c or not c.health or not c.combat or (c.health.IsInvincible and c.health:IsInvincible()) then return false end
    local follower = c.follower
    if follower and follower.leader and tag(follower.leader, "player") then return false end
    local combat = inst.components and inst.components.combat
    return not combat or not combat.CanTarget or combat:CanTarget(target)
end
function M.CanTarget(inst, target)
    if not validTarget(inst, target) or rules.Disengaged(inst) then return false end
    local stats = growth.GetStats(inst)
    return not stats or stats.mode == "combat"
end
function M.DealDamage(inst, target, parts)
    if not M.CanTarget(inst, target) then return false end
    local c = target.components
    local companion = inst.components and inst.components.pal_companion
    if companion then target._pal_last_player, inst._pal_boss_target = companion.owner, target end
    -- The engine applies its armor and planar defense once. Pal reductions have
    -- already been calculated here; do not also install a health absorb modifier.
    local planar = parts.planar
    if planar > 0 and c.planardefense and c.planardefense.GetDefense then
        planar = math.min(parts.raw_planar, planar + c.planardefense:GetDefense())
    end
    local previous = target._pal_calculated_damage
    local before = c.health.currenthealth
    target._pal_calculated_damage = true
    local ok, result = pcall(c.combat.GetAttacked, c.combat, inst, parts.physical, nil, nil, planar > 0 and { planar = planar } or nil)
    target._pal_calculated_damage = previous
    if not ok then error(result, 0) end
    if parts.heavy_block and target._pal_combat_buffs and target._pal_combat_buffs[parts.heavy_block] then target._pal_combat_buffs[parts.heavy_block].spent = true end
    local link = target._pal_guard
    if link and link.until_time > now() and alive(link.inst) and link.inst ~= inst and link.inst.components.combat then
        link.inst.components.combat:GetAttacked(inst, parts.raw_physical * link.share)
    end
    return result ~= false, math.max(0, before - c.health.currenthealth)
end
function M.StatusFX(target, kind, duration)
    if not alive(target) or not target.entity or not SpawnPrefab
        or not TheWorld or not TheWorld.ismastersim or duration <= 0
        or target.IsAsleep and target:IsAsleep() then return end
    local key = kind == "armor_shred" and "shred" or kind == "heal_hot" and "regen" or kind
    local active = target._pc_status_fx and target._pc_status_fx[key]
    if active and active:IsValid() then active:Refresh(duration) return active end
    local fx = SpawnPrefab("pc_fx_status")
    if fx and (not fx.Attach or not fx:Attach(target, key, duration)) then fx:Remove() return end
    return fx
end
function M.Buff(inst, id, effect, duration)
    inst._pal_combat_buffs = inst._pal_combat_buffs or {}
    local b = { until_time = now() + (duration or 4) }
    for key, value in pairs(effect) do b[key] = value end
    inst._pal_combat_buffs[id] = b
    if effect.slow and effect.slow < 1 then M.StatusFX(inst, "slow", duration or 4) end
    if effect.vulnerability and effect.vulnerability > 0 then M.StatusFX(inst, "shred", duration or 4) end
    if inst.PushEvent then inst:PushEvent("pal_combat_buff", { id = id, duration = duration, effect = effect }) end
end
local function position(inst) return inst.Transform:GetWorldPosition() end
local function distance(a, b) return a.GetDistanceSqToInst and a:GetDistanceSqToInst(b) or 0 end
function M.Allies(inst, radius)
    if inst._pal_defense then return require("palcraft/defense").Allies(inst, radius) end
    local result, userid = { inst }, ownerid(inst)
    local companion = inst.components and inst.components.pal_companion
    local owner = companion and companion:GetOwnerPlayer()
    if alive(owner) and distance(inst, owner) <= radius ^ 2 then result[#result + 1] = owner end
    if userid then
        for pet in require("palcraft/registry").Owned(userid) do
            if pet ~= inst and alive(pet) and distance(inst, pet) <= radius ^ 2 then result[#result + 1] = pet end
        end
    end
    return result
end
function M.SupportTargets(inst, d)
    local result = {}
    for _, ally in ipairs(M.Allies(inst, d.radius or 4)) do
        local health = ally.components and ally.components.health
        local covered = d.hot and ally._pal_hot_until and (ally._pal_hot_until[d.id] or 0) > now()
        if health and alive(ally) and not tag(ally, "playerghost") and not covered
            and (not d.heal or d.cleanse or health:GetPercent() < 1 and not (health.IsInvincible and health:IsInvincible())) then
            result[#result + 1] = ally
        end
    end
    if #result > 0 then return result end
end
function M.EnemiesNear(inst, center, radius)
    if not TheSim or not center.Transform then return {} end
    local x, y, z = position(center)
    local result = {}
    for _, target in ipairs(TheSim:FindEntities(x, y, z, radius, { "_combat" }, { "INLIMBO", "player", "pal_companion" })) do
        if M.CanTarget(inst, target) then result[#result + 1] = target end
    end
    table.sort(result, function(a, b) return distance(a, center) < distance(b, center) end)
    return result
end
function M.SkillTargets(inst, target, d)
    local result = { target }
    local ctx = require("palcraft/ecology").Context(inst)
    if d.radius or (d.chain and ctx.rain) then
        for _, enemy in ipairs(M.EnemiesNear(inst, target, d.radius or 4)) do
            if enemy ~= target and (not d.chain or #result < d.chain) then
                local include = true
                if d.cone or d.beam then
                    local x, _, z = position(inst)
                    local tx, _, tz = position(target)
                    local ex, _, ez = position(enemy)
                    local ax, az, bx, bz = tx - x, tz - z, ex - x, ez - z
                    local length = math.sqrt(ax * ax + az * az)
                    local dot = length > 0 and (ax * bx + az * bz) / length or 0
                    local side = length > 0 and math.abs(ax * bz - az * bx) / length or 0
                    include = dot >= 0 and (d.beam and side <= 1 or not d.beam and side <= dot)
                end
                if include then result[#result + 1] = enemy end
            end
        end
    end
    return result
end
function M.Cleanse(ally, all)
    local c = ally.components or {}
    if c.locomotor then c.locomotor:RemoveExternalSpeedMultiplier(ally, "pal_slow") end
    if ally._pal_combat_buffs then ally._pal_combat_buffs.pal_slow = nil end
    ally._pal_slow_until = nil
    local fx = ally._pc_status_fx and ally._pc_status_fx.slow
    if fx and fx:IsValid() then fx:Remove() end
    if all then
        for _, id in ipairs({ "shadow_poison", "fear", "acidrain", "shadow_fear", "acid_burn" }) do
            if c.debuffable then c.debuffable:RemoveDebuff(id) end
            if ally.RemoveTag then ally:RemoveTag(id) end
        end
    end
end
function M.Support(inst, d, allies)
    allies = allies or M.SupportTargets(inst, d)
    if not allies then return end
    local recipients = d.hot and {} or nil
    if d.id == "honey_aid" then
        table.sort(allies, function(a, b) return a.components.health:GetPercent() < b.components.health:GetPercent() end)
        allies = { allies[1] }
    end
    local stats = growth.GetStats(inst)
    local healing, effect = stats.healing, math.min(1, stats.combat_scale)
    if inst.pal_species.id == "moonmoth" then healing = healing * 0.8 end
    for _, ally in ipairs(allies) do
        if alive(ally) and ally.components and ally.components.health then
            local health = ally.components.health
            if d.cleanse or d.cleanse_slow then M.Cleanse(ally, d.cleanse) end
            if d.heal then
                local function heal(amount, tick)
                    if not alive(ally) then return end
                    local before = health.currenthealth
                    health:DoDelta(amount, true, "pal_healing")
                    if health.currenthealth > before and alive(inst) and inst.PushEvent then
                        inst:PushEvent("pal_skill_hit", { skill = d.id, target = ally, healing = true, hit = tick or 1,
                            actual = health.currenthealth - before, intensity = "medium", interrupted = false })
                    end
                end
                if d.hot and ally.DoTaskInTime then
                    -- A second caster may serve a different patient, never add
                    -- another copy of a running effect to the same patient.
                    ally._pal_hot_until = ally._pal_hot_until or {}
                    ally._pal_hot_until[d.id] = now() + d.duration
                    M.StatusFX(ally, "regen", d.duration)
                    recipients[ally] = true
                    for tick = 1, d.duration do
                        local beat = tick
                        ally:DoTaskInTime(beat, function()
                            heal(health.maxhealth * d.heal * healing / d.duration, beat)
                        end)
                    end
                else heal(health.maxhealth * d.heal * healing) end
            end
            if d.planar_defense or d.heavy_block then
                M.Buff(ally, d.id, { planar_defense = d.planar_defense and d.planar_defense * effect,
                    heavy_block = d.heavy_block and d.heavy_block * effect }, d.duration)
            end
        end
    end
    return recipients
end
function M.ProtectAllies(inst, d)
    local cover = 0.2 * M.EffectScale(inst)
    for _, ally in ipairs(M.Allies(inst, 3)) do
        if ally ~= inst then M.Buff(ally, "rock_shell_cover", { reduction = cover }, d.duration) end
    end
end
function M.Taunt(inst, radius, duration)
    local share = 0.2 * M.EffectScale(inst)
    for _, enemy in ipairs(M.EnemiesNear(inst, inst, radius)) do enemy.components.combat:SetTarget(inst) end
    M.Buff(inst, "taunt", { knockback_resist = true }, duration)
    for _, ally in ipairs(M.Allies(inst, radius)) do
        if ally ~= inst and ally.components.health:GetPercent() < 0.5 then
            ally._pal_guard = { inst = inst, until_time = now() + duration, share = share }
        end
    end
end
function M.Escape(inst)
    -- Cautious retreat repeats while wounded. Only agile_escape grants a shield.
    local c = inst.components
    if c.combat then c.combat:SetTarget(nil) end
    local companion = c.pal_companion
    local owner = companion and companion:GetOwnerPlayer()
    if owner and c.locomotor and c.locomotor.GoToPoint then c.locomotor:GoToPoint(owner:GetPosition()) end
end
function M.SkillEffects(inst, target, d)
    local c = target.components
    local effect = M.EffectScale(inst)
    if effect <= 0 or not alive(target) then return false end
    local interrupted = false
    if d.mark then
        target._pal_mark = now() + d.mark * effect
        M.StatusFX(target, "mark", d.mark * effect)
    end
    if d.vulnerability then M.Buff(target, "vulnerability", { vulnerability = d.vulnerability * effect }, d.duration) end
    if d.melt and c.freezable and c.freezable:IsFrozen() then c.freezable:Unfreeze() end
    if d.slow and c.locomotor then
        local slow = 1 - (1 - d.slow) * effect
        c.locomotor:SetExternalSpeedMultiplier(target, "pal_slow", slow)
        M.Buff(target, "pal_slow", { slow = slow }, d.duration or 2)
        local deadline = now() + (d.duration or 2)
        target._pal_slow_until = deadline
        target:DoTaskInTime(d.duration or 2, function()
            if target._pal_slow_until == deadline then c.locomotor:RemoveExternalSpeedMultiplier(target, "pal_slow") end
        end)
    end
    local boss = tag(target, "epic") or tag(target, "boss")
    if not boss and (d.freeze_wet and M.IsWet(target) or d.interrupt) and (target._pal_control_after or 0) <= now() then
        if d.freeze_wet and c.freezable then
            local frozen = c.freezable:IsFrozen()
            c.freezable:Freeze()
            interrupted = not frozen and c.freezable:IsFrozen()
        elseif target.sg and target.sg.sg.states.hit then
            local previous = target.sg.statemem
            target.sg:GoToState("hit")
            interrupted = target.sg.currentstate.name == "hit" and target.sg.statemem ~= previous
        end
        if interrupted then target._pal_control_after = now() + 4 end
    end
    if d.burn_web and TheSim then
        local x, y, z = position(target)
        for _, web in ipairs(TheSim:FindEntities(x, y, z, 2, nil, { "INLIMBO" })) do
            if web.prefab == "spider_web" or web.prefab == "spider_web_ground" then web:Remove() end
        end
    end
    if d.light then M.Buff(inst, "lunar_light", { light = true }, 6) end
    return interrupted
end
local function party(userid)
    local result = {}
    for inst in require("palcraft/registry").Owned(userid) do
        local worker = inst.components.pal_worker
        if alive(inst) and worker and worker.followonly and not worker.standby then result[#result + 1] = inst end
    end
    table.sort(result, function(a, b) return (state(a).id or "") < (state(b).id or "") end)
    while #result > 3 do table.remove(result) end
    return result
end
function M.ApplyOrder(owner_userid, order_type, target_or_pos)
    if TheWorld and TheWorld.ismastersim == false then return false, "SERVER_ONLY" end
    if order_type == "protect" then order_type = "guard" end
    if type(owner_userid) ~= "string" or not ({ guard = true, hold = true, focus = true, retreat = true, cautious = true })[order_type] then return false, "ORDER" end
    local pets = party(owner_userid)
    if #pets == 0 then return false, "NO_FOLLOWERS" end
    local engage = order_type == "focus" or order_type == "guard" or order_type == "hold"
    if engage then
        -- Check the whole order before switching anyone's preset. A butterfly
        -- or a retreating scavenger must not veto the other two followers.
        local fighters = {}
        for _, inst in ipairs(pets) do
            if inst.pal_species.can_fight and not inst.components.pal_worker.scavenge then
                local ok, reason = skills.CanSetMode(inst, "combat")
                if not ok then return false, reason end
                fighters[#fighters + 1] = inst
            end
        end
        if #fighters == 0 then return false, "ROLE" end
        pets = fighters
    end
    if order_type == "focus" then
        for _, inst in ipairs(pets) do
            if not validTarget(inst, target_or_pos) or distance(inst, target_or_pos) > 20 ^ 2 then return false, "TARGET" end
        end
    end
    if order_type == "hold" then
        if type(target_or_pos) ~= "table" or type(target_or_pos.x) ~= "number" or type(target_or_pos.z) ~= "number"
            or target_or_pos.x ~= target_or_pos.x or target_or_pos.z ~= target_or_pos.z or math.abs(target_or_pos.x) > 1000000 or math.abs(target_or_pos.z) > 1000000
            or not require("palcraft/rules").SafeGround(target_or_pos.x, 0, target_or_pos.z) then return false, "POSITION" end
        for _, inst in ipairs(pets) do
            local x, _, z = position(inst)
            if (x - target_or_pos.x) ^ 2 + (z - target_or_pos.z) ^ 2 > 16 ^ 2 then return false, "RANGE" end
        end
    end
    for _, inst in ipairs(pets) do
        local c = inst.components
        if engage and (growth.GetStats(inst).mode ~= "combat" or skills.ActivePreset(inst) ~= "adventure") then
            local ok, reason = skills.SetMode(inst, "combat")
            if not ok then return false, reason end
        end
        if order_type == "cautious" then
            local career = state(inst).career
            if type(target_or_pos) == "boolean" then career.cautious = target_or_pos else career.cautious = not career.cautious end
        else
            inst.pal_combat_order = { type = order_type, target = order_type == "focus" and target_or_pos or nil,
                position = order_type == "hold" and { x = target_or_pos.x, y = 0, z = target_or_pos.z } or nil, radius = order_type == "guard" and 5 or nil }
            if c.pal_worker.CancelJob then c.pal_worker:CancelJob() end
            if c.combat then c.combat:SetTarget(order_type == "focus" and target_or_pos or nil) end
        end
        if inst.PushEvent then inst:PushEvent("pal_combat_order", inst.pal_combat_order) end
    end
    return true, #pets
end
function M.UpdateOrder(inst)
    local order, c = inst.pal_combat_order, inst.components
    if not order then return end
    local companion = c.pal_companion
    local owner = companion and companion:GetOwnerPlayer()
    if not alive(owner) then return end
    local cautious = state(inst).career.cautious
    if cautious and order.type ~= "retreat" and c.health:GetPercent() < 0.35 then M.Escape(inst) return end
    if order.type == "focus" then
        if M.CanTarget(inst, order.target) then c.combat:SetTarget(order.target) else order.type, order.target = "guard", nil end
    elseif order.type == "hold" then
        if c.locomotor and c.combat.target == nil then c.locomotor:GoToPoint(Vector3(order.position.x, 0, order.position.z)) end
    elseif order.type == "guard" then
        if distance(inst, owner) > 25 then c.combat:SetTarget(nil) c.locomotor:GoToPoint(owner:GetPosition()) end
    elseif order.type == "retreat" then
        c.combat:SetTarget(nil)
        if c.locomotor then c.locomotor:GoToPoint(owner:GetPosition()) end
        if distance(inst, owner) <= 9 and not require("palcraft/cooldown").RecallReason(companion) then
            local ball = require("palcraft/sphere_bag").Find(owner, function(item)
                local capture = item.components.pal_capture
                return capture and capture.binding and capture.binding.id == state(inst).id
            end)
            if ball and ball.components.pal_capture.Recall then ball.components.pal_capture:Recall(owner, inst) end
        end
    end
end
function M.TrySynergy(owner, target, trigger_type)
    if TheWorld and TheWorld.ismastersim == false then return false, "SERVER_ONLY" end
    if not owner or not owner.userid then return false, "OWNER" end
    if not ({ combo = true, heavy_hit = true, elemental = true })[trigger_type] then return false, "TRIGGER" end
    local used = false
    for _, pet in ipairs(party(owner.userid)) do
        if distance(pet, owner) <= 25 and (pet._pal_synergy_after or 0) <= now() then
            local role = pet.pal_species.combat_role
            local match = trigger_type == "combo" and role == "attack" or trigger_type == "heavy_hit" and role == "guard"
                or trigger_type == "elemental" and M.Element(pet) == owner.pal_weapon_element
            if match and M.CanTarget(pet, target) then
                for _, id in ipairs(skills.AutoOrder(state(pet))) do
                    local d = skills.Skills[id]
                    if d.category ~= "life" and d.trigger == "active"
                        and skills.RequestSkill(pet, id, target, { synergy = owner }) then
                        used = true
                        break
                    end
                end
            end
        end
    end
    return used
end
function M.OnAttacked(inst, event)
    if not event then return end
    if skills.CanUseSkill(inst, "agile_escape") then skills.TriggerSkill(inst, "agile_escape") end
    local attacker = event.attacker
    if attacker and M.CanTarget(inst, attacker) and not attacker._pal_reflect and not inst._pal_reflect then
        for _, id in ipairs(state(inst).skills or {}) do
            if id == "thorn_aura" and skills.CanUseSkill(inst, id) then
                local stats = growth.GetStats(inst)
                local reflected = math.min((event.damage or 0) * .2 * math.min(1, stats.combat_scale), stats.base_damage)
                inst._pal_reflect = true
                attacker.components.combat:GetAttacked(inst, reflected)
                inst._pal_reflect = nil
                M.SkillEffects(inst, attacker, { slow = 0.9, duration = 2 })
                break
            end
        end
    end
end
return M
