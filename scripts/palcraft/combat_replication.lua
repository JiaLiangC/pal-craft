-- Presentation snapshots only; gameplay keeps its original saved deadlines.
local skills = require("palcraft/pal_skills")
local tuning = require("palcraft/tuning")
local M = {}
local codes = {}
for index, id in ipairs(skills.Ordered) do codes[id] = index end
local powers = { 1, 32, 1024 }
M.Statuses = {
    { bit = 1, id = "slow" }, { bit = 2, id = "shred" }, { bit = 4, id = "mark" },
    { bit = 8, id = "regen" }, { bit = 16, id = "shield" },
}

function M.IsPaused()
    local serverpaused = TheNet and TheNet.IsServerPaused and TheNet:IsServerPaused() or false
    if TheWorld and TheWorld.ismastersim or TheNet and TheNet.IsDedicated and TheNet:IsDedicated() then
        -- Dedicated IsPaused() can reflect an idle frontend, not the simulation.
        return serverpaused
    end
    return serverpaused or (IsPaused and IsPaused()) or false
end

function M.Declare(inst, prefix)
    inst._pc_skill_cooldowns = net_ushortint(inst.GUID, prefix .. ".skill_cooldowns", "pc_combat_dirty")
    inst._pc_combat_status = net_smallbyte(inst.GUID, prefix .. ".combat_status", "pc_combat_dirty")
    -- Six skill-id bits and a two-bit cast serial per equipped slot.
    for slot = 1, 3 do
        inst["_pc_combat_slot" .. slot] = net_byte(inst.GUID, prefix .. ".combat_slot" .. slot, "pc_combat_dirty")
    end
end

local function setchanged(var, value)
    if var:value() ~= value then var:set(value) end
end

local function statusmask(inst, now)
    local active = {}
    for _, buff in pairs(inst._pal_combat_buffs or {}) do
        if (buff.until_time or 0) > now then
            if buff.slow and buff.slow < 1 then active[1] = true end
            if (buff.vulnerability or 0) > 0 then active[2] = true end
            if (buff.reduction or 0) > 0 or (buff.planar_defense or 0) > 0
                or (buff.heavy_block or 0) > 0 and not buff.spent or buff.knockback_resist then active[16] = true end
        end
    end
    if (inst._pal_mark or 0) > now then active[4] = true end
    for _, deadline in pairs(inst._pal_hot_until or {}) do
        if deadline > now then active[8] = true break end
    end
    local guard = inst._pal_guard
    if guard and (guard.until_time or 0) > now and guard.inst and guard.inst:IsValid()
        and not (guard.inst.components.health and guard.inst.components.health:IsDead()) then active[16] = true end
    local mask = 0
    for _, status in ipairs(M.Statuses) do if active[status.bit] then mask = mask + status.bit end end
    return mask
end

function M.Update(inst)
    if M.IsPaused() then return end
    local follower = inst.components.follower
    local leader = follower and follower.leader
    if not leader or not leader:IsValid() or not leader:HasTag("player") then return end
    local state = inst.components.pal_genetics or inst
    local now, shared = GetTime(), 0
    -- CanUseSkill also gates direct damage on every recent direct move,
    -- including moves removed by a preset change. Never announce early readiness.
    for id, deadline in pairs(state.skill_cooldowns or {}) do
        local skill = skills.Skills[id]
        if skill and skill.power then
            shared = math.max(shared, deadline - skill.cooldown + tuning.DIRECT_SKILL_INTERVAL)
        end
    end
    local packed, unlocked = 0, skills.SlotCount(inst)
    for slot = 1, 3 do
        local id = (state.skills or {})[slot]
        local skill = id and skills.Skills[id]
        local code, identity = 0, 0
        if slot <= unlocked and skill and skill.category ~= "life" and skills.Compatible(inst, id) then
            local deadline = (state.skill_cooldowns or {})[id] or 0
            if skill.power then deadline = math.max(deadline, shared) end
            local remaining = math.max(0, deadline - now)
            local duration = math.max(skill.cooldown or 0, skill.power and tuning.DIRECT_SKILL_INTERVAL or 0, .001)
            code = remaining <= 1e-7 and 31 or math.max(1, math.min(30, math.ceil(remaining / duration * 30)))
            identity = codes[id] + 64 * ((inst._pc_hud_casts or {})[id] or 0)
        end
        packed = packed + code * powers[slot]
        setchanged(inst["_pc_combat_slot" .. slot], identity)
    end
    setchanged(inst._pc_skill_cooldowns, packed)
    setchanged(inst._pc_combat_status, statusmask(inst, now))
end

function M.Bind(inst)
    if inst._pc_combat_replication_task then return end
    inst._pc_hud_casts = {}
    inst:ListenForEvent("pal_skill_used", function(_, event)
        local id = event and event.skill
        if codes[id] then inst._pc_hud_casts[id] = ((inst._pc_hud_casts[id] or 0) + 1) % 4 end
    end)
    inst._pc_combat_replication_task = inst:DoPeriodicTask(.25, M.Update, 0)
    inst:ListenForEvent("onremove", function()
        if inst._pc_combat_replication_task then inst._pc_combat_replication_task:Cancel() end
        inst._pc_combat_replication_task = nil
    end)
end

function M.ReadSlot(inst, slot)
    local identity = inst["_pc_combat_slot" .. slot]
    identity = identity and identity:value() or 0
    local id = skills.Ordered[identity % 64]
    local packed = inst._pc_skill_cooldowns
    local code = math.floor((packed and packed:value() or 0) / powers[slot]) % 32
    if not id or code == 0 then return nil end
    return id, code == 31, code == 31 and 0 or code / 30, math.floor(identity / 64)
end

function M.HasStatus(mask, bit)
    return math.floor(mask / bit) % 2 == 1
end

return M
