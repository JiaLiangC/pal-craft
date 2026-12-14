local catalog = require("palcraft/career_data")
local record = require("palcraft/record")
local M = {}

local function clean(data)
    local ok, saved = pcall(record.Validate, data)
    if not ok or not saved or not saved.career then return end
    -- A death record is a new placement, never a second copy of the dropped cargo or gear.
    saved.bond.tool, saved.bond.charm = nil, nil
    saved.career.station, saved.career.home, saved.career.buddy = nil, nil, nil
    saved.career.bonds, saved.career.duty_role, saved.career.duty_mode = {}, nil, "auto"
    saved.upkeep.escort, saved.release_at = false, nil
    saved.hunger, saved.sanity = math.max(saved.hunger, 20), math.max(saved.sanity, 15)
    return saved
end

function M.Remember(society, pet)
    local c = pet.components
    if not society.revivals or not c.health:IsDead() or not c.pal_companion.owner
        or (c.pal_sanity and c.pal_sanity:IsShadow())
        or (c.pal_upkeep and c.pal_upkeep.data.deserted) then return end
    local saved = clean(c.pal_companion:GetRecord(.5))
    if not saved then return end
    local id = saved.career.id
    if society.revivals[id] then return end
    society.revivals[id] = {record = saved}
    for station in require("palcraft/registry").Stations() do
        if station:IsValid() then station.components.pal_workplace:Unassign(id) end
    end
    local owner = c.pal_companion:GetOwnerPlayer()
    if owner and owner.components.talker then
        owner.components.talker:Say(saved.career.nickname .. "倒下了。到监工台办理复活，装备和货物留在原地。")
    end
end

local function delivered(ball, player)
    return ball and ball:IsValid() and ball.components.inventoryitem:GetGrandOwner() == player
end

function M.Save(society)
    local saved = {}
    for id, entry in pairs(society.revivals) do
        if not delivered(entry.ball, entry.claimant) then
            saved[id] = { record = entry.record, seconds = entry.seconds,
                remaining = entry.deadline and math.max(0, entry.deadline - GetTime()) or nil }
        end
    end
    return saved
end

function M.Load(saved)
    local result = {}
    if type(saved) ~= "table" then return result end
    for id, row in pairs(saved) do
        if catalog.ValidID(id) and type(row) == "table" then
            local payload = clean(row.record)
            if payload and payload.career.id == id then
                local entry = {record = payload}
                if type(row.seconds) == "number" and row.seconds > 0 and row.seconds < math.huge
                    and type(row.remaining) == "number" and row.remaining >= 0 and row.remaining <= row.seconds then
                    entry.seconds, entry.deadline = row.seconds, GetTime() + row.remaining
                end
                result[id] = entry
            end
        end
    end
    return result
end

local function authorized(base, player)
    if not base or not require("palcraft/rules").AlivePlayer(player) or not player.components.inventory
        or not base.inst or not base.inst:IsValid() or base.inst:GetDistanceSqToInst(player) > 12 ^ 2
        or require("palcraft/registry").Base(base.id) ~= base.inst or base.inst.components.pal_base_terminal ~= base
        or not require("palcraft/access").CanUse(base, player.userid) then return end
    return TheWorld.components.pal_society
end

local function quote(entry)
    local data = entry.record
    return require("palcraft/value").Quote(data.species, data.bond, data.traits)
end

local function costs(sources, cost)
    local parts, missing = {}, {}
    local economy = require("palcraft/economy")
    for id, amount in pairs(cost) do
        local name = STRINGS.NAMES[id:upper()] or id
        parts[#parts+1] = name .. "×" .. amount
        local gap = amount - economy.Count(sources, id)
        if gap > 0 then missing[#missing+1] = name .. "×" .. gap end
    end
    table.sort(parts)
    table.sort(missing)
    return table.concat(parts, "、"), table.concat(missing, "、")
end

local function boundBall(player, data)
    if not data.career.shell_id then return end
    return require("palcraft/sphere_bag").Find(player, function(item)
        local capture = item.components.pal_capture
        return capture and not capture._flight and capture:Matches(data.career, player.userid) and capture:IsHeldBy(player)
    end)
end

function M.Snapshot(base, player)
    local society, result = authorized(base, player), {}
    if not society or not society.revivals then return result end
    local sources
    local inv = player.components.inventory
    local overflow = inv:GetOverflowContainer()
    local no_room = inv.IsFull and inv:IsFull() and (not overflow or (overflow.IsFull and overflow:IsFull()))
    for id, entry in pairs(society.revivals) do
        local data = entry.record
        if data.owner == player.userid and not require("palcraft/registry").Pal(id) then
            sources = sources or require("palcraft/economy").ExplicitSources(player.userid, base.inst)
            local offer = quote(entry)
            local total = entry.seconds or offer.seconds
            local remaining = entry.deadline and math.ceil(math.max(0, entry.deadline - GetTime())) or total
            local state = not entry.deadline and "lost" or remaining > 0 and "healing" or "ready"
            local text, missing = costs(sources, offer.cost)
            local full = no_room and not boundBall(player, data)
            result[#result+1] = {
                id = id, name = data.career.nickname, species_id = data.species,
                level = offer.level, tier = offer.tier, value = offer.value,
                seconds = total, remaining = remaining, state = state,
                cost_text = text, missing = state == "lost" and missing or "",
                can_pay = state == "lost" and missing == "" and not entry.busy,
                can_claim = state == "ready" and not entry.busy and not full,
                claim_reason = full and "背包已满，请先留一个空位。" or "",
            }
        end
    end
    local order = {ready = 1, healing = 2, lost = 3}
    table.sort(result, function(a, b)
        if a.state ~= b.state then return order[a.state] < order[b.state] end
        return a.id < b.id
    end)
    return result
end

local function start(entry, player, base)
    if entry.deadline then return "已交过材料，不用再次支付。" end
    local offer = quote(entry)
    local economy = require("palcraft/economy")
    local sources = economy.ExplicitSources(player.userid, base.inst)
    local _, missing = costs(sources, offer.cost)
    if missing ~= "" then return "还缺" .. missing .. "。可放进允许取用的仓库或随身携带。" end
    if not economy.SpendSources(sources, offer.cost) then return "材料已变动，请核对后重试。" end
    entry.seconds, entry.deadline = offer.seconds, GetTime() + offer.seconds
    return "复活已开始，约 " .. math.ceil(offer.seconds) .. " 秒后回来领取伙伴球。"
end

local function claim(entry, player)
    if not entry.deadline then return "请先交付复活材料。" end
    if entry.deadline > GetTime() then return "还需 " .. math.ceil(entry.deadline - GetTime()) .. " 秒。" end
    local payload = clean(entry.record)
    if not payload then return "档案暂不兼容，已保留原记录。" end
    local bound = boundBall(player, payload)
    payload.career.shell_id = nil
    if bound then
        bound.components.pal_capture:SetRecord(payload)
        entry.ball, entry.claimant = bound, player
        return
    end
    local tier = require("palcraft/species").Get(payload.species).tier
    local sphere = SpawnPrefab(tier > 1 and "pc_ancient_sphere" or "pc_pal_sphere")
    if not sphere then return "暂时无法创建伙伴球，请稍后再领。" end
    entry.ball, entry.claimant = sphere, player
    local inv = player.components.inventory
    if inv:CanAcceptCount(sphere, 1) < 1 then return "请在背包留一个空位，再来领取。" end
    sphere.components.pal_capture:SetRecord(payload)
    inv:GiveItem(sphere)
end

function M.Handle(base, player, op, id)
    local society = authorized(base, player)
    if not society then return "请靠近有权使用的监工台。" end
    local entry = catalog.ValidID(id) and society.revivals and society.revivals[id]
    if not entry or entry.record.owner ~= player.userid or require("palcraft/registry").Pal(id) then
        return "没有可操作的伙伴档案，请刷新。"
    end
    if entry.busy then return "正在办理，请勿重复操作。" end
    if op ~= "revive_start" and op ~= "revive_claim" then return "无法识别复活操作。" end
    entry.busy = true
    local ok, message
    if op == "revive_start" then ok, message = pcall(start, entry, player, base)
    else ok, message = pcall(claim, entry, player) end
    -- GiveItem can drop a ball or raise after ownership has actually transferred.
    if delivered(entry.ball, player) then
        society.revivals[id] = nil
        society:ClearLoss(id)
        return "已领回 " .. entry.record.career.nickname .. "，右键装载球放出伙伴。"
    end
    if entry.ball and entry.ball:IsValid() then entry.ball:Remove() end
    entry.ball, entry.claimant, entry.busy = nil, nil, nil
    if not ok then print("[Pal-Craft] revival failed: " .. tostring(message)) end
    return ok and message or "未能完成操作，档案仍在，请稍后重试。"
end
return M
