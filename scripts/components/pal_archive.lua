local record = require("palcraft/record")
local cooldown = require("palcraft/cooldown")
local rules = require("palcraft/rules")
local catalog = require("palcraft/career_data")
local species = require("palcraft/species")
local camp = require("palcraft/camp_state")
local Archive = Class(function(self, inst)
    self.inst, self.entries, self.capacity = inst, {}, 48
    self.id, self.serial = catalog.ID("archive"), 0
    inst:ListenForEvent("onbuilt", function(_, data)
        if self.owner == nil and data and data.builder then self.owner = data.builder.userid end
    end)
end)

local function valid_ball(name)
    return require("palcraft/tuning").SPHERES[name] ~= nil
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
            if item:IsValid() and item.prefab == "pc_sphere_bag" and item.components.container then scan(item.components.container.slots) end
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
    local row = require("palcraft/snapshot").Pal(data)
    row.entry_id, row.stored = key, entry ~= nil
    row.favorite, row.locked = entry and entry.favorite == true, entry and entry.locked == true
    row.lock_reason = row.locked and "请先解除收藏锁定" or nil
    return row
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
    inventory_balls(player, function(item, id, data)
        list[#list + 1] = summary(id, data, nil, item.prefab)
    end)
    local registry = require("palcraft/registry")
    for pet in registry.Owned(player.userid) do
        local data = pet.components.pal_companion:GetRecord()
        if data then local row = require("palcraft/snapshot").Pal(data, pet) row.active = true list[#list + 1] = row end
    end
    local baseinst = require("palcraft/access").BaseFor(self.inst, player.userid)
    local base, squads = baseinst and baseinst.components.pal_base_terminal, {}
    for slot = 1, 3 do
        local team = base and base.squads[player.userid] and base.squads[player.userid][slot]
        squads[slot] = { name = team and team.name, members = team and require("palcraft/logistics").Copy(team.ids) or {},
            can_swap = team ~= nil and #team.ids <= base:FollowerLimit() }
    end
    return { version = 4, id = self.id, base_id = base and base.id, entries = list, capacity = self.capacity,
        count = #self.entries, squads = squads, message = message }
end

local function deposit(self, player, id)
    if #self.entries >= self.capacity then return false, "藏位已满，请先取回一只箱内伙伴。" end
    local pet = require("palcraft/registry").Pal(id)
    if pet and pet.components.pal_companion.owner == player.userid then
        if require("palcraft/recall").Manifest(pet) > 0 then return false, "先卸下货物再存入收藏箱。" end
        local sphere = require("palcraft/sphere_bag").Find(player, function(item)
            local link = item.components.pal_capture.binding
            return link and link.id == id
        end)
        if not sphere then return false, "请携带这位伙伴绑定的空球。" end
        local ok, reason = sphere.components.pal_capture:Recall(player, pet)
        if not ok then return false, reason end
    end
    local ball
    inventory_balls(player, function(item, key, data)
        if id == key or id == data.id then ball = item end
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
        if entry.id == id or entry.record.id == id then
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
    if operation == "squad_save" or operation == "squad_swap" then
        local baseinst = require("palcraft/access").BaseFor(self.inst, player.userid)
        local base = baseinst and baseinst.components.pal_base_terminal
        if not base or type(id) ~= "table" then return false, "COLLECTION_CAMP_REQUIRED" end
        local management = require("palcraft/management")
        if operation == "squad_save" then return management.SaveSquad(base, player, id.slot, id.members) end
        local result, message = management.ApplySquad(base, player, id.slot)
        if result then camp.Transfer(self.inst, player, self.inst, "archive") end
        return result, message
    end
    if type(id) == "table" then id = id.entry_id end
    if type(id) ~= "string" or #id > 96 then return false, "请刷新并重新选择装载球。" end
    if operation == "archive_store" then operation = "deposit"
    elseif operation == "archive_take" then operation = "withdraw" end
    self.busy = true
    local ok, result, message = pcall(update, self, player, operation, id)
    self.busy = nil
    if not ok then
        print("[Pal-Craft] archive transaction failed: " .. tostring(result))
        return false, "操作失败，请检查库存。"
    end
    if result and (operation == "deposit" or operation == "withdraw") then
        camp.Transfer(self.inst, operation == "deposit" and player or self.inst,
            operation == "deposit" and self.inst or player, "archive")
    end
    return result, message
end

function Archive:OnSave()
    return { version = 4, owner = self.owner, id = self.id, serial = self.serial,
        entries = cooldown.Archive(self.entries, cooldown.SaveRecord) }
end

function Archive:OnLoad(saved)
    if type(saved) ~= "table" then return end
    if saved.version ~= 4 or not catalog.ValidID(saved.id) or type(saved.entries) ~= "table" then
        return
    end
    self.id, self.owner = saved.id, saved.owner
    local seen, count, serial = {}, 0, 0
    for index, entry in pairs(saved.entries) do
        local number = type(entry) == "table" and type(entry.id) == "string" and tonumber(entry.id:match("^case%-(%d+)$"))
        if type(index) ~= "number" or index < 1 or index > self.capacity or math.floor(index) ~= index
            or not number or number > 1000000000 or seen[entry.id] or not valid_ball(entry.prefab) then
            return
        end
        count, seen[entry.id], serial = count + 1, true, math.max(number, serial)
    end
    if count ~= #saved.entries or count > self.capacity then return end
    self.serial = math.max(serial, math.floor(tonumber(saved.serial) or 0))
    self.entries = {}
    for _, entry in ipairs(cooldown.Archive(saved.entries, cooldown.LoadRecord)) do
        if clean(entry.record) and entry.record.owner == self.owner then
            self.entries[#self.entries + 1] = entry
            require("palcraft/pal_world_loop").RememberCompanion(entry.record)
        end
    end
end

return Archive
