local record = require("palcraft/record")
local cooldown = require("palcraft/cooldown")
local rules = require("palcraft/rules")
local catalog = require("palcraft/career_data")
local species = require("palcraft/species")
local Archive = Class(function(self, inst)
    self.inst, self.entries, self.capacity = inst, {}, 48
    self.id, self.serial = catalog.ID("archive"), 0
    inst:ListenForEvent("onbuilt", function(_, data)
        if self.owner == nil and data and data.builder then self.owner = data.builder.userid end
    end)
end)

local function valid_ball(name)
    return name == "pc_pal_sphere" or name == "pc_ancient_sphere"
end

local function clean(raw)
    local ok, data = pcall(record.Validate, raw)
    return ok and data or nil
end

function Archive:CanUse(player)
    return self.inst:IsValid() and rules.AlivePlayer(player)
        and self.owner ~= nil and self.owner == player.userid and player.components.inventory ~= nil
        and player:GetDistanceSqToInst(self.inst) <= 6 ^ 2 and not self.inst:IsInLimbo()
end

function Archive:IsEmpty()
    return not self.blocked and not self.busy and #self.entries == 0
end

local function inventory_balls(player, visit)
    local inventory = player.components.inventory
    local function scan(slots)
        for _, item in pairs(slots or {}) do
            local capture = item.components.pal_capture
            if item:IsValid() and valid_ball(item.prefab) and capture and capture.record and not capture._flight
                and not capture._busy and not item.components.inventoryitem.islockedinslot
                and item.components.inventoryitem:GetGrandOwner() == player then
                local data = clean(capture.record)
                if data and data.owner == player.userid then
                    visit(item, "bag-" .. item.GUID, data)
                end
            end
        end
    end
    scan(inventory.itemslots)
    local backpack = inventory:GetOverflowContainer()
    if backpack then scan(backpack.slots) end
end

local function summary(key, data, entry, prefab)
    local career = data.career or {}
    local bond = data.bond or {}
    return {
        id = key, species = data.species, name = career.nickname or species.Get(data.species).name,
        traits = data.traits, health = math.floor(data.health * 100 + .5),
        hunger = math.floor(data.hunger), sanity = math.floor(data.sanity),
        xp = bond.xp or 0, trust = bond.trust, tool = bond.tool, charm = bond.charm,
        favorite = entry ~= nil and entry.favorite == true, locked = entry ~= nil and entry.locked == true,
        stored = entry ~= nil, ancient = prefab == "pc_ancient_sphere",
    }
end

function Archive:Snapshot(player, message)
    if not self:CanUse(player) then return { closed = true } end
    local list = {}
    for _, entry in ipairs(self.entries) do
        local data = clean(entry.record)
        if data and data.owner == self.owner then
            list[#list + 1] = summary(entry.id, data, entry, entry.prefab)
        end
    end
    local unavailable = #self.entries - #list
    inventory_balls(player, function(item, id, data)
        list[#list + 1] = summary(id, data, nil, item.prefab)
    end)
    return { id = self.id, entries = list, capacity = self.capacity, count = #self.entries, blocked = self.blocked ~= nil,
        message = self.blocked and "此存档版本暂不支持，原资料已保留。"
            or (unavailable > 0 and "部分记录暂不兼容，已原样保留。" or message) }
end

local function deposit(self, player, id)
    if #self.entries >= self.capacity then return false, "藏位已满，请先取回一只箱内伙伴。" end
    local ball
    inventory_balls(player, function(item, key)
        if id == key then ball = item end
    end)
    if not ball then return false, "装载球已移动，或不属于你。" end
    local raw = ball.components.pal_capture.record
    if player.components.inventory:RemoveItem(ball, true) ~= ball then return false, "请把装载球放回随身背包，点刷新后再存入。" end
    -- Keep the full, server-validated payload, never the small UI projection.
    self.serial = self.serial + 1
    self.entries[#self.entries + 1] = { id = "case-" .. self.serial, prefab = ball.prefab, record = raw }
    ball:Remove()
    return true, "已存入收藏箱。"
end

local function withdraw(self, player, entry, index)
    if entry.locked then return false, "已锁定，请先解锁。" end
    local inventory = player.components.inventory
    local ball = SpawnPrefab(entry.prefab)
    if not ball then return false, "暂时无法创建伙伴球，记录仍在箱内。" end
    -- A failed native GiveItem may put an item on the ground. Do not leave a
    -- second filled ball there when the archive retains the original record.
    local ok, accepted = pcall(function()
        if inventory:CanAcceptCount(ball, 1) < 1 then return false end
        ball.components.pal_capture:SetRecord(entry.record)
        return inventory:GiveItem(ball)
    end)
    if ball:IsValid() and ball.components.inventoryitem:GetGrandOwner() == player then
        table.remove(self.entries, index)
        return true, "已取回装载球。"
    end
    if ball:IsValid() then ball:Remove() end
    return false, ok and not accepted and "背包空间不足，记录仍在箱内。" or "取回失败，记录仍在箱内。"
end

local function update(self, player, operation, id)
    if operation == "deposit" then return deposit(self, player, id) end
    for i, entry in ipairs(self.entries) do
        if entry.id == id then
            local data = clean(entry.record)
            if not valid_ball(entry.prefab) or not data or data.owner ~= player.userid then
                return false, "伙伴球资料不兼容，原记录已保留。"
            end
            if operation == "withdraw" then return withdraw(self, player, entry, i) end
            if operation == "lock" or operation == "unlock" then
                entry.locked = operation == "lock"
                return true, entry.locked and "已锁定。" or "已解锁。"
            elseif operation == "favorite" or operation == "unfavorite" then
                entry.favorite = operation == "favorite"
                return true, entry.favorite and "已标星。" or "已取消标星。"
            end
            break
        end
    end
    return false, "记录已变更，请重新选择。"
end

function Archive:Act(player, operation, id)
    if not self:CanUse(player) then return false, "请靠近自己建造的收藏箱。" end
    if self.busy then return false, "收藏箱正在存取，请稍后再试。" end
    if self.blocked then return false, "此存档版本暂不支持，原资料已保留。" end
    if type(id) ~= "string" or #id > 64 then return false, "请刷新并重新选择装载球。" end
    self.busy = true
    local ok, result, message = pcall(update, self, player, operation, id)
    self.busy = nil
    if not ok then
        print("[Pal-Craft] archive transaction failed: " .. tostring(result))
        return false, "操作失败，请检查库存。"
    end
    return result, message
end

function Archive:OnSave()
    return self.blocked or { version = 1, owner = self.owner, id = self.id, serial = self.serial,
        entries = cooldown.Archive(self.entries, cooldown.SaveRecord) }
end

function Archive:OnLoad(saved)
    if type(saved) ~= "table" then return end
    if saved.version ~= 1 or not catalog.ValidID(saved.id) or type(saved.entries) ~= "table" then
        self.blocked = saved
        return
    end
    self.id, self.owner = saved.id, saved.owner
    local seen, count, serial = {}, 0, 0
    for index, entry in pairs(saved.entries) do
        local number = type(entry) == "table" and type(entry.id) == "string" and tonumber(entry.id:match("^case%-(%d+)$"))
        if type(index) ~= "number" or index < 1 or index > self.capacity or math.floor(index) ~= index
            or not number or number > 1000000000 or seen[entry.id] or not valid_ball(entry.prefab) then
            self.blocked = saved
            return
        end
        count, seen[entry.id], serial = count + 1, true, math.max(number, serial)
    end
    if count ~= #saved.entries or count > self.capacity then self.blocked = saved return end
    self.serial = math.max(serial, math.floor(tonumber(saved.serial) or 0))
    self.entries = cooldown.Archive(saved.entries, cooldown.LoadRecord)
end

return Archive
