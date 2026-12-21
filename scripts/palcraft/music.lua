local M = {}
local HEARING_RANGE_SQ = 28 * 28
local REFRESH, DURATION = 6, 10
local refreshed = setmetatable({}, { __mode = "k" })

-- Values are keys of official dynamicmusic.TRIGGERED_DANGER_MUSIC.
-- Seasonal bosses have no named entry; twins share the official eye track.
M.BossTracks = {
    dragonfly = "dragonfly", deerclops = "default", bearger = "default", moose = "default",
    beequeen = "beequeen", klaus = "klaus", toadstool = "toadstool", toadstool_dark = "toadstool",
    antlion = "antlion", stalker = "stalker", stalker_forest = "stalker", stalker_atrium = "stalker",
    malbatross = "malbatross", crabking = "crabking", eyeofterror = "eyeofterror",
    twinofterror1 = "eyeofterror", twinofterror2 = "eyeofterror",
    daywalker = "daywalker", daywalker2 = "daywalker2",
    alterguardian_phase1 = "alterguardian_phase1", alterguardian_phase2 = "alterguardian_phase2",
    alterguardian_phase3 = "alterguardian_phase3",
}

local function valid(inst)
    return inst and inst.IsValid and inst:IsValid() and not (inst.IsInLimbo and inst:IsInLimbo())
end

function M.NotifyBossCombat(inst, target)
    if not valid(inst) or not valid(target) or not target:HasTag("epic") then return false end
    local c = target.components or {}
    if c.health and c.health:IsDead() then return false end
    -- triggeredevent is local, not an RPC. Dedicated/remote clients retain the
    -- vanilla boss engagement netvar bridge; never push a server-only placebo.
    local player = ThePlayer
    if TheNet and TheNet:IsDedicated() or not valid(player) or not player:HasTag("player")
        or player:HasTag("playerghost") or not player.PushEvent then return false end
    if not player.GetDistanceSqToInst or player:GetDistanceSqToInst(target) > HEARING_RANGE_SQ
        or player:GetDistanceSqToInst(inst) > HEARING_RANGE_SQ then return false end
    local now = GetTime()
    if (refreshed[player] or -REFRESH) + REFRESH > now then return false end
    refreshed[player] = now
    -- dynamicmusic owns enabled/volume state and chooses its valid level 1.
    player:PushEvent("triggeredevent", { name = M.BossTracks[target.prefab] or "default", duration = DURATION })
    return true
end

return M
