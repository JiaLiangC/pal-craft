local S = {}

function Class(constructor)
    local class = {}
    class.__index = class
    return setmetatable(class, {
        __call = function(_, ...)
            local instance = setmetatable({}, class)
            constructor(instance, ...)
            return instance
        end,
    })
end

function Vector3(x, y, z)
    return { x = x, y = y, z = z, Get = function(self)
        return self.x, self.y, self.z
    end }
end

local next_guid = 0

function S.entity(prefab, x, z)
    next_guid = next_guid + 1
    local entity = {
        GUID = next_guid, prefab = prefab, components = {}, tags = {},
        valid = true, x = x or 0, z = z or 0, y = 0, tasks = {}, listeners = {},
    }
    function entity:IsValid() return self.valid end
    function entity:IsInLimbo() return self.limbo == true end
    function entity:HasTag(tag) return self.tags[tag] == true end
    function entity:GetPosition() return Vector3(self.x, self.y, self.z) end
    function entity:GetDistanceSqToInst(other)
        return (self.x - other.x) ^ 2 + (self.y - other.y) ^ 2 + (self.z - other.z) ^ 2
    end
    function entity:ListenForEvent(event, fn, source)
        source = source or self
        source.listeners[event] = source.listeners[event] or {}
        source.listeners[event][#source.listeners[event] + 1] = { owner = self, fn = fn }
    end
    function entity:RemoveEventCallback(event, fn, source)
        source = source or self
        local list = source.listeners[event] or {}
        for i = #list, 1, -1 do
            if list[i].owner == self and list[i].fn == fn then
                table.remove(list, i)
            end
        end
    end
    function entity:PushEvent(event, data)
        local callbacks = {}
        for _, entry in ipairs(self.listeners[event] or {}) do
            callbacks[#callbacks + 1] = entry.fn
        end
        for _, fn in ipairs(callbacks) do fn(self, data) end
    end
    function entity:Remove()
        self:PushEvent("onremove")
        self.valid = false
    end
    function entity:DoTaskInTime(delay, fn)
        local task = { delay = delay, fn = fn, Cancel = function(self) self.cancelled = true end }
        self.tasks[#self.tasks + 1] = task
        return task
    end
    function entity:DoPeriodicTask(delay, fn) return self:DoTaskInTime(delay, fn) end
    entity.Transform = {
        GetWorldPosition = function() return entity.x, entity.y, entity.z end,
        SetPosition = function(_, px, py, pz) entity.x, entity.y, entity.z = px, py, pz end,
    }
    entity.AnimState = { Hide = function(_, symbol) entity.hidden = symbol end }
    entity.components.health = {
        currenthealth = 100, maxhealth = 100,
        IsDead = function(self) return self.currenthealth <= 0 end,
        IsInvincible = function(self) return self.invincible == true end,
        GetPercent = function(self) return self.currenthealth / self.maxhealth end,
        SetPercent = function(self, value) self.currenthealth = self.maxhealth * value end,
        DoDelta = function(self, value) self.currenthealth = self.currenthealth + value end,
    }
    return entity
end

function S.player(userid)
    local player = S.entity("wilson")
    player.userid = userid or "KU_test"
    player.tags.player = true
    player.components.sanity = { current = 100, DoDelta = function(self, delta)
        self.current = self.current + delta
    end }
    player.components.talker = { Say = function(_, value) player.message = value end }
    player.components.inventory = {
        items = {}, itemslots = {},
        GetOverflowContainer = function() return nil end,
        RemoveItem = function(self, item)
            if not self.items[item] then return nil end
            self.items[item] = nil
            self.itemslots[item.GUID] = nil
            item.components.inventoryitem.owner = nil
            return item
        end,
        GiveItem = function(self, item)
            if not self.full then
                self.items[item] = true
                self.itemslots[item.GUID] = item
                item.components.inventoryitem.owner = player
                return true
            end
            return false
        end,
    }
    local function supply(count)
        local item = S.entity("pc_pal_ration")
        item.components.inventoryitem = {
            GetGrandOwner = function(self) return self.owner end,
            RemoveFromOwner = function(self) return self.owner ~= nil and self.owner.components.inventory:RemoveItem(item, true) or nil end,
        }
        item.components.stackable = {
            count = count,
            StackSize = function(self) return self.count end,
            Get = function(self, amount) self.count = self.count - amount return supply(amount) end,
        }
        return item
    end
    local rations = supply(40)
    player.components.inventory:GiveItem(rations)
    player._ration_stock = rations.components.stackable
    player.components.leader = {
        followers = {},
        AddFollower = function(self, pet)
            self.followers[pet] = true
            pet.components.follower:SetLeader(player)
        end,
        RemoveFollower = function(self, pet)
            self.followers[pet] = nil
            pet.components.follower:SetLeader(nil)
        end,
    }
    return player
end

function S.sphere(player)
    local item = S.entity("pc_pal_sphere")
    local function netvar()
        return { set = function(self, value) self.current = value end,
            value = function(self) return self.current or false end }
    end
    item._pal_filled, item._pal_inflight = netvar(), netvar()
    item.components.inventoryitem = {
        canbepickedup = true,
        GetGrandOwner = function(self) return self.owner end,
    }
    item.components.complexprojectile = {
        Launch = function(self, pos) self.destination = pos end,
        Cancel = function(self) self.cancelled = true end,
    }
    item.components.pal_capture = require("components/pal_capture")(item)
    if player ~= nil then player.components.inventory:GiveItem(item) end
    return item, item.components.pal_capture
end

function S.pet()
    local pet = S.entity("pc_grassgekko")
    pet.pal_species = require("palcraft/species").Get("grassgekko")
    pet.tags.pal_companion = true
    pet.components.follower = { SetLeader = function(self, leader) self.leader = leader end }
    pet.components.combat = {
        CanTarget = function(_, target) return not target.untargetable end,
        SetTarget = function(self, target) self.target = target end,
    }
    pet._pal_followonly = { set = function(self, value) self.current = value end,
        value = function(self) return self.current == true end }
    pet.components.pal_worker = {
        followonly = true,
        Level = function(_, kind) return pet.pal_species.skills[kind] or 0 end,
        EffectiveMode = function() return pet.components.pal_sanity ~= nil and pet.components.pal_sanity.mode or 2 end,
        SetFollowOnly = function(self, value, base)
            self.followonly, self.base = value, value and nil or base
            self.standby = nil
            pet._pal_followonly:set(value)
            return true
        end,
        FindBase = function() end, FindThreat = function() end, UpdateAura = function() end,
        CancelJob = function() end, ExitRoutine = function() end,
    }
    pet.components.pal_companion = require("components/pal_companion")(pet)
    return pet
end

function S.data(owner, health)
    return { version = 1, species = "grassgekko", owner = owner or "KU_test",
        health = health or 0.35, tail = true }
end

function S.reset()
    require("palcraft/tuning").COMPANION_LIMIT = 1
    require("palcraft/tuning").FOLLOWER_LIMIT = 1
    package.loaded["palcraft/registry"] = nil
    package.loaded["palcraft/access"] = nil
    package.loaded["palcraft/economy"] = nil
    package.loaded["palcraft/forestry"] = nil
    package.loaded["palcraft/locator"] = nil
    for _, module in ipairs({ "routes", "outpost", "logistics", "readiness", "quick", "rest_schedule", "speech", "field_order" }) do
        package.loaded["palcraft/" .. module] = nil
    end
    package.loaded["components/pal_capture"] = nil
    package.loaded["components/pal_companion"] = nil
    AllPlayers = {}
    GetTime = function() return 0 end
    TheWorld = { ismastersim = true, state = { isnight = false, isdusk = false, cycles = 0, temperature = 20 }, components = {}, Map = {
        IsPassableAtPoint = function() return true end,
        IsOceanAtPoint = function() return false end,
        IsPointNearHole = function() return false end,
    } }
    SpawnPrefab = function(name)
        assert(name == "pc_grassgekko", "only the companion whitelist may spawn")
        return S.pet()
    end
end

function S.runTasks(entity)
    local tasks = entity.tasks
    entity.tasks = {}
    for _, task in ipairs(tasks) do
        if not task.cancelled then task.fn(entity) end
    end
end

function S.roll(value, fn)
    local original = math.random
    math.random = function(first, last)
        if last ~= nil then return first end
        if first ~= nil then return 1 end
        return value
    end
    local ok, err = pcall(fn)
    math.random = original
    if not ok then error(err, 0) end
end

return S
