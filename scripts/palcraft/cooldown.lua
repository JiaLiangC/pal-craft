local M = { AFTER_RELEASE = 8, AFTER_RECALL = 5, AFTER_COMBAT = 10 }

local function remaining(deadline, limit)
    return math.min(limit, math.max(0, (deadline or 0) - GetTime()))
end

local function restore(seconds, limit)
    if type(seconds) == "number" and seconds == seconds and seconds > 0 then
        return GetTime() + math.min(seconds, limit)
    end
end

local function copy(source)
    local result = {}
    for k, v in pairs(source) do result[k] = v end
    return result
end

-- Deadlines are shard-local. Only durations belong in the serialized payload.
function M.SaveRecord(record)
    if type(record) ~= "table" or type(record.release_at) ~= "number" then return record end
    local saved = copy(record)
    local seconds = remaining(record.release_at, M.AFTER_RECALL)
    saved.release_left, saved.release_at = seconds > 0 and seconds or nil, nil
    return saved
end

function M.LoadRecord(saved)
    if type(saved) ~= "table" or saved.release_left == nil then return saved end
    local record = copy(saved)
    record.release_at, record.release_left = restore(saved.release_left, M.AFTER_RECALL), nil
    return record
end

function M.Archive(entries, convert)
    local result = {}
    for i, entry in ipairs(entries) do
        result[i] = copy(entry)
        result[i].record = convert(entry.record)
    end
    return result
end

function M.Combat(companion)
    companion.combat_until = GetTime() + M.AFTER_COMBAT
end

local function watchThreat(companion, hostile)
    local pet = companion.inst
    companion.threats = companion.threats or setmetatable({}, { __mode = "k" })
    if companion.threats[hostile] then return end
    local function disengage()
        if hostile:IsValid() and hostile.components.combat and hostile.components.combat.target == pet then return end
        pet:RemoveEventCallback("droppedtarget", disengage, hostile)
        pet:RemoveEventCallback("newcombattarget", disengage, hostile)
        companion.threats[hostile] = nil
        M.Combat(companion)
    end
    companion.threats[hostile] = true
    pet:ListenForEvent("droppedtarget", disengage, hostile)
    pet:ListenForEvent("newcombattarget", disengage, hostile)
end

function M.Track(companion)
    local pet = companion.inst
    local combat = pet.components.combat
    if combat and combat.target and combat.target:IsValid() then
        M.Combat(companion)
        return true
    end
    -- A passive pet may be targeted before it ever receives an attack event.
    if TheSim and TheSim.FindEntities then
        local x, y, z = pet.Transform:GetWorldPosition()
        for _, other in ipairs(TheSim:FindEntities(x, y, z, 24, { "_combat" }, { "INLIMBO", "playerghost" })) do
            if other:IsValid() and other.components.combat and other.components.combat.target == pet
                and not (other.components.health and other.components.health:IsDead()) then
                watchThreat(companion, other)
                M.Combat(companion)
                return true
            end
        end
    end
    return false
end

function M.SavePet(companion)
    local recall = remaining(companion.recall_after, M.AFTER_RELEASE)
    local combat = remaining(companion.combat_until, M.AFTER_COMBAT)
    return recall > 0 and recall or nil, combat > 0 and combat or nil
end

function M.LoadPet(companion, saved)
    companion.recall_after = restore(saved.recall_left, M.AFTER_RELEASE)
    companion.combat_until = restore(saved.combat_left, M.AFTER_COMBAT)
end

function M.RecallReason(companion)
    if M.Track(companion) then return "伙伴还在战斗，脱战 10 秒后才能收纳。" end
    local recall, combat = M.SavePet(companion)
    if combat and combat >= (recall or 0) then return "刚脱战，再等 " .. math.ceil(combat) .. " 秒才能收纳。" end
    if recall then return "伙伴刚出来，再等 " .. math.ceil(recall) .. " 秒才能收纳。" end
end

function M.ReleaseReason(record)
    local seconds = remaining(record.release_at, M.AFTER_RECALL)
    if seconds > 0 then return "伙伴刚收回，再等 " .. math.ceil(seconds) .. " 秒才能放出。" end
end

function M.Notify(player, reason)
    if player and player:IsValid() and player.components.talker then player.components.talker:Say(reason) end
    return false
end
return M
