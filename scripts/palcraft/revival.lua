local logistics = require("palcraft/logistics")
local registry = require("palcraft/registry")
local M = {}
local function layer()
    return TheShard and TheShard.GetShardId and tostring(TheShard:GetShardId()) or TheWorld:HasTag("cave") and "caves" or "surface"
end
local function clean(data)
    if type(data) ~= "table" or data.version ~= 4 then return nil end
    local copy = logistics.Copy(data)
    copy.health, copy.gear, copy.release_at = 0.5, nil, nil
    copy.hunger = math.max(50, copy.hunger or 0)
    if copy.bond then copy.bond.trust = math.max(0, (copy.bond.trust or 25) - (copy._death_bond_applied and 0 or 5)) end
    copy._death_bond_applied = nil
    return require("palcraft/record").Validate(copy)
end
function M.Quote(data)
    local level = math.max(1, math.min(20, tonumber(data.level) or 1))
    return { level = level, seconds = 30 + (level - 1) * 6, cost = { nightmarefuel = math.min(4, 1 + math.floor((level - 1) / 6)) } }
end
function M.Remember(society, pet)
    local companion = pet and pet.components.pal_companion
    local data = companion and companion:GetRecord(0.5)
    if not data or not pet.components.health:IsDead() or society.revivals[data.id] then return false end
    data = clean(data)
    if not data then return false end
    local x, y, z = pet.Transform:GetWorldPosition()
    society.revivals[data.id] = { record = data, layer = layer(), position = { x = x, y = y, z = z }, death_day = TheWorld.state.cycles or 0 }
    society:RecordLoss(data.id)
    society:RecordDeparture(data.career, data.owner, data.species, "death", "倒下，可在本世界层复活")
    for station in registry.Stations() do if station:IsValid() and station.components.pal_workplace then station.components.pal_workplace:Unassign(data.id) end end
    local player = companion:GetOwnerPlayer()
    if player and player.components.talker then player.components.talker:Say((data.nickname or "伙伴") .. "倒下了，成长与勋章已保留，到本层监工台领回") end
    return true
end
function M.Save(society)
    local saved = {}
    for id, entry in pairs(society.revivals or {}) do
        saved[id] = { record = logistics.Copy(entry.record), layer = entry.layer, position = entry.position, death_day = entry.death_day,
            duration = entry.duration, remaining = entry.deadline and math.max(0, entry.deadline - GetTime()) }
    end
    return saved
end
function M.Load(saved)
    local result = {}
    for id, entry in pairs(type(saved) == "table" and saved or {}) do
        local data = type(entry) == "table" and entry.record
        if data and data.version == 4 and data.id == id then
            local clean_record = require("palcraft/record").Validate(data)
            if clean_record then
                result[id] = { record = clean_record, layer = entry.layer, position = entry.position, death_day = entry.death_day, duration = entry.duration }
                if type(entry.remaining) == "number" and entry.remaining >= 0 and entry.remaining <= (entry.duration or 0) then result[id].deadline = GetTime() + entry.remaining end
            end
        end
    end
    return result
end
local function originalSphere(player, data)
    local bag = logistics.Optional("sphere_bag")
    if not bag or not bag.Find then return nil end
    return bag.Find(player, function(item)
        local capture = item.components.pal_capture
        local binding = capture and capture.binding
        return capture and not capture._busy and not capture._flight and not capture.record and capture:IsHeldBy(player)
            and binding and binding.id == data.id and binding.owner == data.owner
    end)
end
function M.Snapshot(base, player)
    local society, result = TheWorld.components.pal_society, {}
    if not society or not logistics.CanManage(base, player) then return result end
    for id, entry in pairs(society.revivals) do
        if entry.record.owner == player.userid and entry.layer == layer() then
            local quote = M.Quote(entry.record)
            local remaining = entry.deadline and math.max(0, math.ceil(entry.deadline - GetTime())) or quote.seconds
            local state = not entry.deadline and "lost" or remaining > 0 and "healing" or "ready"
            result[#result + 1] = { id = id, name = entry.record.nickname, level = entry.record.level, species = entry.record.species,
                state = state, seconds = quote.seconds, remaining = remaining, cost = quote.cost, position = logistics.Copy(entry.position),
                can_claim = state == "ready" and originalSphere(player, entry.record) ~= nil,
                claim_reason = "携带原先绑定的空球，在倒下的世界层领取" }
        end
    end
    table.sort(result, function(a, b) return a.id < b.id end)
    return result
end
function M.Handle(base, player, op, id)
    local society = TheWorld.components.pal_society
    if not society or not logistics.CanManage(base, player) then return "请靠近有权使用的本层监工台" end
    local entry = society.revivals[id]
    if not entry or entry.record.owner ~= player.userid or entry.layer ~= layer() or registry.Pal(id) then return "请在伙伴倒下的世界层办理复活" end
    if entry.busy then return "正在办理" end
    entry.busy = true
    if op == "revive_start" then
        if entry.deadline then entry.busy = nil return "材料已支付，无需再次交付" end
        local quote = M.Quote(entry.record)
        if not logistics.Spend(base, player, quote.cost) then entry.busy = nil return "噩梦燃料不足，保留底线内的材料不取用" end
        entry.duration, entry.deadline, entry.busy = quote.seconds, GetTime() + quote.seconds, nil
        return "已开始复活，成长不会增加日常饭量"
    elseif op == "revive_claim" then
        if not entry.deadline or entry.deadline > GetTime() then entry.busy = nil return "请等待复活完成" end
        local sphere = originalSphere(player, entry.record)
        if not sphere then entry.busy = nil return "请携带原绑定的空伙伴球" end
        local capture, payload = sphere.components.pal_capture, logistics.Copy(entry.record)
        payload.health = 0.5
        local binding = logistics.Copy(capture.binding)
        local ok = pcall(capture.SetRecord, capture, payload)
        if not ok or not capture.record then
            capture:SetRecord(nil, binding) entry.busy = nil return "装球失败，档案和材料进度仍保留"
        end
        society.revivals[id] = nil society:ClearLoss(id)
        player:PushEvent("pal_revived", { id = id, sphere = sphere })
        return "已领回伙伴：50%生命，保留完整成长、技能、勋章和记忆"
    end
    entry.busy = nil
    return "请选择复活或领回"
end
return M
