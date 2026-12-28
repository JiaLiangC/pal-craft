-- Small DST boundary double. All pal_* components and transactions run unchanged.
local S = { time = 0, serial = 0, definitions = {} }
function Class(base, constructor)
    if constructor == nil then constructor, base = base, nil end
    local c = { _ctor = constructor, _base = base }
    c.__index = c
    return setmetatable(c, { __index = base, __call = function(_, ...)
        local object = setmetatable({}, c) constructor(object, ...) return object
    end })
end
function Vector3(x, y, z) return { x = x or 0, y = y or 0, z = z or 0,
    Get = function(p) return p.x, p.y, p.z end } end
local function noop() end
function S.copy(value) return require("palcraft/logistics").Copy(value) end
function S.net(value) return { current = value, set = function(self, v) self.current = v end, value = function(self) return self.current end } end
function S.entity(prefab, x, z)
    S.serial = S.serial + 1
    local e = { GUID = S.serial, prefab = prefab, components = {}, replica = {}, tags = {}, listeners = {}, tasks = {},
        valid = true, x = x or 0, y = 0, z = z or 0 }
    Ents[e.GUID] = e
    function e:IsValid() return self.valid end
    function e:IsInLimbo() return self.limbo == true end
    function e:IsAsleep() return self.asleep == true end
    function e:HasTag(tag) return self.tags[tag] == true end
    function e:AddTag(tag) self.tags[tag] = true end
    function e:RemoveTag(tag) self.tags[tag] = nil end
    function e:GetPosition() return Vector3(self.x, self.y, self.z) end
    function e:GetDistanceSqToInst(other) return (self.x - other.x) ^ 2 + (self.z - other.z) ^ 2 end
    function e:GetDisplayName() return self.prefab end
    function e:AddChild(child) self.child = child end
    function e:Show() self.hidden = false end
    function e:Hide() self.hidden = true end
    function e:ListenForEvent(name, fn, source)
        source = source or self source.listeners[name] = source.listeners[name] or {}
        table.insert(source.listeners[name], { owner = self, fn = fn })
    end
    function e:RemoveEventCallback(name, fn, source)
        source = source or self
        for i = #(source.listeners[name] or {}), 1, -1 do
            local row = source.listeners[name][i]
            if row.owner == self and row.fn == fn then table.remove(source.listeners[name], i) end
        end
    end
    function e:PushEvent(name, data)
        self.events = self.events or {} self.events[name] = data or true
        local pending = {} for _, row in ipairs(self.listeners[name] or {}) do pending[#pending + 1] = row end
        for _, row in ipairs(pending) do if row.owner.valid then row.fn(self, data) end end
    end
    function e:Remove()
        if not self.valid then return end
        self:PushEvent("onremove") self.valid = false
        if self.components.inventoryitem then self.components.inventoryitem:RemoveFromOwner(true) end
        Ents[self.GUID] = nil
    end
    function e:DoTaskInTime(delay, fn)
        local t = { at = S.time + delay, fn = fn, Cancel = function(self) self.cancelled = true end }
        self.tasks[#self.tasks + 1] = t return t
    end
    function e:DoPeriodicTask(delay, fn) local t = self:DoTaskInTime(delay, fn) t.period = delay return t end
    function e:WatchWorldState(name, fn) self.worldwatch = self.worldwatch or {} self.worldwatch[name] = fn end
    function e:StopWatchingWorldState(name) if self.worldwatch then self.worldwatch[name] = nil end end
    function e:SetStateGraph(name) self.graph = name end
    function e:SetBrain(brain) self.brain = brain end
    function e:AddComponent(name)
        if name:sub(1, 4) == "pal_" then self.components[name] = require("components/" .. name)(self)
        else self.components[name] = S.native(self, name) end
    end
    e.Transform = { GetWorldPosition = function() return e.x, e.y, e.z end,
        SetPosition = function(_, a, b, c) e.x, e.y, e.z = a, b, c end,
        SetScale = function(_, a) e.scale = a end, SetTwoFaced = function() e.facings = 2 end,
        SetFourFaced = function() e.facings = 4 end, SetSixFaced = function() e.facings = 6 end,
        SetRotation = function(_, value) e.rotation = value end,
        GetRotation = function() return e.rotation or 0 end,
        GetScale = function() return e.scale or 1, e.scale or 1, e.scale or 1 end }
    e.layers, e.overrides, e.layer_changes = {}, {}, 0
    e.AnimState = { SetBank = function(_, v) e.bank = v end, SetBuild = function(_, v) e.build = v end,
        PlayAnimation = function(_, v) e.animation = v end, PushAnimation = noop,
        SetBankAndPlayAnimation = function(_, bank, clip) e.bank, e.animation = bank, clip end,
        SetBloomEffectHandle = function(_, value) e.bloom = value end,
        ClearBloomEffectHandle = function() e.bloom = nil end,
        SetDeltaTimeMultiplier = function(_, value) e.anim_rate = value end,
        SetTime = function(_, value) e.anim_time = value end,
        SetScale = function(_, x, y) e.anim_scale = { x, y } end,
        SetOrientation = noop, SetLayer = noop, SetSortOrder = noop,
        Show = function(_, name) e.layers[name], e.layer_changes = true, e.layer_changes + 1 end,
        Hide = function(_, name) e.layers[name], e.layer_changes = false, e.layer_changes + 1 end,
        OverrideSymbol = function(_, slot, build, source)
            e.overrides[slot] = { build = build, source = source, bank = e.bank }
            e.layer_changes = e.layer_changes + 1
        end,
        ClearOverrideSymbol = function(_, slot) e.overrides[slot], e.layer_changes = nil, e.layer_changes + 1 end,
        AddOverrideBuild = function(_, build) e.override_builds = e.override_builds or {} e.override_builds[build] = true end,
        ClearOverrideBuild = function(_, build) if e.override_builds then e.override_builds[build] = nil end end,
        SetMultColour = function(_, ...) e.tint = { ... } end, SetFinalOffset = noop,
        BuildHasSymbol = function(_, symbol) return symbol == "body" or symbol == "wing" end,
        SetSymbolMultColour = function(_, symbol, ...) e.symbol_tints = e.symbol_tints or {} e.symbol_tints[symbol] = { ... } end,
        SetAddColour = function(_, ...) e.glow = { ... } end, SetLightOverride = function(_, value) e.light_override = value end,
        IsCurrentAnimation = function(_, v) return e.animation == v end }
    e.DynamicShadow = { SetSize = noop }
    e.entity = setmetatable({ SetPristine = function() e.pristine = true end, AddLight = function()
        e.Light = setmetatable({ Enable = function(_, v) e.lit = v end }, { __index = function() return noop end })
    end }, { __index = function() return noop end })
    return e
end
function S.inventory(inst, slots, isinventory)
    local c = { inst = inst, maxslots = slots or 40 }
    if isinventory then c.itemslots = {} else c.slots = {} end
    local function storage() return c.itemslots or c.slots end
    function c:GetNumSlots() return self.maxslots end
    function c:GetItemInSlot(slot) return storage()[slot] end
    function c:GetItemSlot(item) for key, value in pairs(storage()) do if value == item then return key end end end
    function c:GetActiveItem() return self.activeitem end
    function c:GetOverflowContainer() return self.overflow end
    function c:CanTakeItemInSlot(item, slot) return not self.itemtestfn or self.itemtestfn(self, item, slot) end
    function c:CanAcceptCount(item, n)
        if self.full then return 0 end
        local room = 0
        for i = 1, self.maxslots do
            local stored = storage()[i]
            if not stored and self:CanTakeItemInSlot(item, i) then room = room + (item.components.stackable and item.components.stackable.maxsize or 1)
            elseif stored and stored.prefab == item.prefab and stored.components.stackable and item.components.stackable then
                room = room + stored.components.stackable.maxsize - stored.components.stackable.count
            end
        end
        return math.min(n or 9999, room)
    end
    function c:GiveItem(item, slot)
        if not item or not item:IsValid() or self.full then return false end
        if not slot then
            for i = 1, self.maxslots do if not storage()[i] and self:CanTakeItemInSlot(item, i) then slot = i break end end
        end
        if not slot or storage()[slot] or not self:CanTakeItemInSlot(item, slot) then return false end
        if item.components.inventoryitem.owner then item.components.inventoryitem:RemoveFromOwner(true) end
        storage()[slot] = item
        item.components.inventoryitem.owner = inst
        inst:PushEvent("itemget", { item = item, slot = slot })
        return true
    end
    function c:RemoveItem(item)
        for slot, stored in pairs(storage()) do
            if item == stored then storage()[slot] = nil
                item.components.inventoryitem.owner = nil inst:PushEvent("itemlose", { prev_item = item, slot = slot }) return item end
        end
        if self.activeitem == item then self.activeitem = nil item.components.inventoryitem.owner = nil return item end
    end
    function c:Has(id, count)
        return require("palcraft/items").Count(self, id) >= count
    end
    function c:ConsumeByName(id, count)
        local pending = {} require("palcraft/items").Visit(self, function(item) if item.prefab == id then pending[#pending + 1] = item end end)
        for _, item in ipairs(pending) do
            local n = math.min(count, require("palcraft/logistics").Quantity(item))
            if n > 0 then
                if item.components.stackable and n < item.components.stackable.count then item.components.stackable.count = item.components.stackable.count - n
                else self:RemoveItem(item) item:Remove() end
                count = count - n
            end
        end
    end
    function c:DropEverything()
        local pending = {} for _, item in pairs(storage()) do pending[#pending + 1] = item end
        for _, item in ipairs(pending) do self:RemoveItem(item) item.Transform:SetPosition(inst.Transform:GetWorldPosition()) end
    end
    function c:Open(player) self.opener = player return self.canbeopened ~= false end
    function c:Close() self.opener = nil end
    function c:IsOpenedBy(player) return self.opener == player end
    function c:IsOpen() return self.opener ~= nil end
    function c:WidgetSetup(name)
        local spec = require("containers").params[name]
        if spec then self.maxslots, self.itemtestfn = #spec.widget.slotpos, spec.itemtestfn end
    end
    return c
end
function S.native(inst, name)
    if name == "colouradder" then
        local adder = { channels = {} }
        local function refresh()
            local result = {0,0,0,0}
            for _, colour in pairs(adder.channels) do
                for i=1,4 do result[i] = math.min(1, result[i] + colour[i]) end
            end
            local sync = inst.components.colouraddersync
            if sync then sync:SyncColour(unpack(result)) else inst.AnimState:SetAddColour(unpack(result)) end
        end
        function adder:PushColour(id,r,g,b,a)
            self.channels[id] = {r,g,b,a}
            refresh()
        end
        function adder:PopColour(id)
            self.channels[id] = nil
            refresh()
        end
        return adder
    end
    if name == "colouraddersync" then
        local sync = { colour = {0,0,0,0} }
        function sync:ForceRefresh()
            if self.colourchangedfn then self.colourchangedfn(inst, unpack(self.colour)) end
        end
        function sync:SetColourChangedFn(fn)
            self.colourchangedfn = fn
            self:ForceRefresh()
        end
        function sync:SyncColour(r,g,b,a)
            self.colour = {r,g,b,a}
            if inst.AnimState then inst.AnimState:SetAddColour(r,g,b,a) end
            self:ForceRefresh()
        end
        return sync
    end
    if name == "pickable" then return {
        SetUp = function(self, product, regen, count)
            self.product, self.regentime, self.numtoharvest, self.canbepicked = product, regen, count or 1, true
        end,
        CanBePicked = function(self) return self.canbepicked end,
        Pick = function(self, picker)
            if not self.canbepicked then return false end
            local item = S.item(self.product, self.numtoharvest)
            picker.components.inventory:GiveItem(item)
            if self.onpickedfn then self.onpickedfn(inst, picker, item) end
            self.canbepicked = false
            if self.remove_when_picked then inst:Remove() end
            return true, { item }
        end,
    } end
    if name == "inventory" or name == "container" then return S.inventory(inst, name == "container" and 9 or 40, name == "inventory") end
    if name == "inventoryitem" then return { inst = inst, canbepickedup = true,
        GetGrandOwner = function(self)
            local owner = self.owner
            if owner and owner.components.inventoryitem then return owner.components.inventoryitem:GetGrandOwner() end
            return owner
        end,
        RemoveFromOwner = function(self)
            local owner = self.owner
            if not owner then return nil end
            local inv, pack = owner.components.inventory, owner.components.container
            if inv then return inv:RemoveItem(inst, true) end
            return pack and pack:RemoveItem(inst, true)
        end, ChangeImageName = function(self, id) self.imagename = id end } end
    if name == "health" then return { currenthealth = 100, maxhealth = 100,
        IsDead = function(self) return self.currenthealth <= 0 end, IsInvincible = function(self) return self.invincible end,
        GetPercent = function(self) return self.currenthealth / self.maxhealth end,
        SetPercent = function(self, v) self.currenthealth = self.maxhealth * v end,
        SetMaxHealth = function(self, v) self.maxhealth = v self.currenthealth = math.min(v, self.currenthealth) end,
        DoDelta = function(self, v) self.currenthealth = math.max(0, math.min(self.maxhealth, self.currenthealth + v)) end } end
    if name == "combat" then return { inst = inst, SetTarget = function(self, v) self.target = v end,
        CanTarget = function(_, target) return target:IsValid() and not target.untargetable end,
        SetDefaultDamage = function(self, v) self.defaultdamage = v end,
        CalcDamage = function(self) return self.defaultdamage, nil end,
        GetAttacked = function(_, attacker, damage) inst.components.health:DoDelta(-(damage or 0)) return true end,
        SetRange = noop, SetAttackPeriod = noop, SetKeepTargetFunction = noop, SetRetargetFunction = noop,
        SetShouldAvoidAggro = noop, StartAttack = noop, DoAttack = noop } end
    if name == "stackable" then return { count = 1, maxsize = 40,
        StackSize = function(self) return self.count end, IsFull = function(self) return self.count >= self.maxsize end,
        SetStackSize = function(self, n)
            local old = self.count
            self.count = n
            inst:PushEvent("stacksizechange", { oldstacksize = old, stacksize = n })
        end,
        Get = function(self, n) self:SetStackSize(self.count - n) return S.item(inst.prefab, n) end,
        Put = function(self, other) local n = math.min(self.maxsize - self.count, other.components.stackable.count)
            self:SetStackSize(self.count + n) other.components.stackable:SetStackSize(other.components.stackable.count - n)
            if other.components.stackable.count == 0 then other:Remove() return nil end return other end } end
    if name == "locomotor" then return { Stop = noop, StopMoving = noop, WalkForward = noop, RunForward = noop,
        GoToPoint = function(self, pos) self.destination = pos end, SetExternalSpeedMultiplier = function(self, _, _, n) self.multiplier = n end } end
    if name == "follower" then return { SetLeader = function(self, v) self.leader = v end, KeepLeaderOnAttacked = noop } end
    if name == "workable" then return { left = 0, SetWorkAction = function(self, a) self.action = a end,
        GetWorkAction = function(self) return self.action end, SetWorkLeft = function(self, n) self.left = n end,
        GetWorkLeft = function(self) return self.left end, CanBeWorked = function(self) return self.left > 0 end,
        SetOnFinishCallback = function(self, fn) self.finish = fn end,
        SetOnWorkCallback = function(self, fn) self.onwork = fn end, WorkedBy = function(self, worker, amount)
            self.left = math.max(0, self.left - amount)
            if self.onwork then self.onwork(inst, worker, self.left) end
            if self.left == 0 and self.finish then self.finish(inst, worker) end end } end
    if name == "timer" then return { timers = {}, StartTimer = function(self, id, seconds) self.timers[id] = seconds end,
        TimerExists = function(self, id) return self.timers[id] ~= nil end, StopTimer = function(self, id) self.timers[id] = nil end } end
    if name == "edible" then return { foodtype = "GENERIC", hungervalue = 12.5, sanityvalue = 0, healthvalue = 0,
        GetHunger = function(self) return self.hungervalue end, GetSanity = function(self) return self.sanityvalue end,
        GetHealth = function(self) return self.healthvalue end } end
    if name == "lootdropper" then return { SpawnLootPrefab = function(_, id) local item = SpawnPrefab(id) item.Transform:SetPosition(inst.Transform:GetWorldPosition()) return item end } end
    if name == "talker" then return { Say = function(_, text) inst.message = text end, IsTalking = function() return false end } end
    local methods = { SetBaseDamage = function(self, v) self.basedamage = v end, SetBaseDefense = function(self, v) self.defense = v end,
        SetPerishTime = noop, StartPerishing = noop, GetPercent = function() return 1 end,
        SetHorizontalSpeed = noop, SetGravity = noop, SetLaunchOffset = noop, SetOnHit = noop, Launch = noop, Cancel = noop,
        SetThermics = noop, SetHeatRadiusCutoff = noop, SetOnBurntFn = function(self, fn) self.onburnt = fn end,
        IsBurning = function() return false end, SetPerishRateMultiplier = noop, GetPerishRateMultiplier = function() return .5 end, OnRemoveFromEntity = noop }
    return methods
end
function S.item(id, count)
    local e = S.entity(id) e:AddComponent("inventoryitem")
    if count ~= false then e:AddComponent("stackable") e.components.stackable.count = count or 1 end
    if id == "pc_pal_ration" then e:AddTag("pal_feed") e:AddTag("edible_GOODIES") e:AddComponent("edible") end
    return e
end
function S.player(id)
    local e = S.entity("wilson") e.userid = id or "KU_test" e:AddTag("player")
    for _, name in ipairs({ "health", "inventory", "talker" }) do e:AddComponent(name) end
    e.components.sanity = { current = 100, DoDelta = function(self, n) self.current = self.current + n end }
    e.components.builder = { accessible_tech_trees = { SCIENCE = 2, MAGIC = 3, ANCIENT = 4 } }
    e.components.leader = { AddFollower = function(_, pet) pet.components.follower.leader = e end,
        RemoveFollower = function(_, pet) pet.components.follower.leader = nil end }
    AllPlayers[#AllPlayers + 1] = e return e
end
function S.data(owner, id, level)
    local data = assert(require("palcraft/record").New(id or "pigman", owner or "KU_test", {
        roll = { nature = "steady", abilities = { "swift_foot" }, shiny = false } }))
    if level then
        local skills, thresholds = require("palcraft/pal_skills"), require("palcraft/pal_growth").XpThresholds
        if level >= 5 then
            data.level, data.xp, data.stage = 5, thresholds[5], "morphed"
            skills.UnlockDefaults(data)
        end
        data.xp, data.level = thresholds[level], level
        if level >= 12 then
            local form = require("palcraft/species").Get(data.species).forms[1]
            data.stage, data.form, data.rift_affinity = "evolved", form.id, form.faction
            skills.UnlockDefaults(data)
        end
    end
    return assert(require("palcraft/record").Validate(data))
end
function S.pet(id, owner, level)
    local def = require("palcraft/species").Get(id or "pigman")
    local e = S.entity(def.prefab) e.pal_species = def e:AddTag("pal_companion")
    for _, key in ipairs({ "owner", "identity", "nickname", "status", "gear", "stage", "form", "faction", "nature", "_unused" }) do e["_pal_" .. key] = S.net("") end
    for _, key in ipairs({ "level", "hunger", "mood", "bond", "state", "satisfaction", "labor" }) do e["_pal_" .. key] = S.net(0) end
    e._pal_followonly, e._pal_everstone, e._pal_shiny = S.net(false), S.net(false), S.net(false)
    for _, key in ipairs({ "activity", "advice", "order" }) do e["_pc_" .. key] = S.net("") end
    for _, name in ipairs({ "health", "combat", "inventory", "locomotor", "follower", "planardamage", "talker",
        "pal_worker", "pal_genetics", "pal_sanity", "pal_companion", "pal_career", "pal_bond" }) do e:AddComponent(name) end
    if owner ~= false then
        local uid = type(owner) == "table" and owner.userid or owner or "KU_test"
        assert(e.components.pal_companion:ApplyRecord(S.data(uid, def.id, level)))
        e.components.pal_worker.followonly = true
    end
    return e
end
function S.sphere(player, name, data)
    local e = S.item(name or "pc_pal_sphere", false) e:AddTag("pal_sphere")
    e._pal_filled, e._pal_inflight, e._pal_bound = S.net(false), S.net(false), S.net("")
    e._pal_species, e._pal_label = S.net(""), S.net("")
    e:AddComponent("complexprojectile") e:AddComponent("pal_capture")
    if player then player.components.inventory:GiveItem(e) end
    if data then assert(e.components.pal_capture:SetRecord(data)) end
    return e, e.components.pal_capture
end
function S.base(player, level)
    local e = S.entity("pc_dark_terminal") e:AddComponent("pal_base_terminal")
    local b = e.components.pal_base_terminal b.owner, b.level = player.userid, level or 1
    return e, b
end
function S.box(player, base, id, x, z)
    local e = S.entity(id or "treasurechest", x, z) e:AddComponent("container") e:AddComponent("pal_storage_owner")
    e.components.pal_storage_owner.owner, e.components.pal_storage_owner.auto = player.userid, true
    return e
end
function S.station(base, role, id, x, z)
    local e = S.entity(id or "pc_pal_workpost", x, z) e:AddComponent("pal_workplace")
    local w = e.components.pal_workplace w.role, w.base, w.builder = role, base.id, base.owner
    return e, w
end
function S.spawn(id)
    local def
    for _, value in pairs(require("palcraft/species").All) do if value.prefab == id then def = value break end end
    if def then return S.pet(def.id, false) end
    if require("palcraft/tuning").SPHERES[id] then return S.sphere(nil, id) end
    local files = { pc_tribute_crate = "pc_supplies", pc_ley_essence = "pc_supplies", pc_skill_book = "pc_supplies",
        pc_pal_archive = "pc_pal_archive", pc_pal_vein = "pc_pal_vein", pc_camp_fx = "pc_camp_fx" }
    local file = files[id] or id:find("pc_season_core_", 1, true) and "pc_supplies"
    if file then
        for _, definition in ipairs({ dofile("scripts/prefabs/" .. file .. ".lua") }) do
            if definition.name == id then local e = definition.fn() e.prefab = id return e end
        end
    end
    local e = S.item(id, require("palcraft/pal_gear").Gear[id] and false or 1)
    if require("palcraft/pal_gear").Gear[id] then e:AddTag("pal_gear") end
    if require("palcraft/pal_skills").Books[id] then e:AddTag("pal_skillbook") end
    return e
end
function S.advance(seconds)
    S.time = S.time + seconds
end
function S.runTasks(e)
    local tasks = e.tasks e.tasks = {}
    for _, t in ipairs(tasks) do
        if not t.cancelled then if t.at <= S.time then t.fn(e) else e.tasks[#e.tasks + 1] = t end end
    end
end
function S.roll(value, fn)
    local original = math.random
    math.random = function(a, b) if b then return a elseif a then return 1 else return value end end
    local ok, message = pcall(fn) math.random = original if not ok then error(message, 0) end
end
function S.reset()
    for _, entity in pairs(Ents or {}) do entity.valid = false end
    S.time = 0 Ents, AllPlayers = {}, {}
    GetTime = function() return S.time end
    TheWorld = S.entity("world") TheWorld.ismastersim = true
    TheWorld.state = { cycles = 0, time = 0, temperature = 20, season = "autumn", isnight = false, isdusk = false, timeinphase = 0 }
    WORLD_TILES = { FARMING_SOIL = 42, GRASS = 1 }
    S.tilled = {}
    TheWorld.Map = { GetTileAtPoint = function(_,x,_,z)
            return S.tilled[x..":"..z] and WORLD_TILES.FARMING_SOIL or WORLD_TILES.GRASS
        end, IsPassableAtPoint = function() return true end, IsOceanAtPoint = function() return false end,
        IsPointNearHole = function() return false end }
    TheSim = { FindEntities = function(_, x, y, z, radius, must, exclude, oneof)
        local result = {}
        for _, e in pairs(Ents) do
            local ok = e:IsValid() and (e.x - x) ^ 2 + (e.z - z) ^ 2 <= radius ^ 2
            for _, tag in ipairs(must or {}) do ok = ok and e:HasTag(tag) end
            for _, tag in ipairs(exclude or {}) do ok = ok and not e:HasTag(tag) end
            if oneof then local any = false for _, tag in ipairs(oneof) do any = any or e:HasTag(tag) end ok = ok and any end
            if ok then result[#result + 1] = e end
        end
        return result
    end, GetLightAtPoint = function() return 1 end }
    TheNet = { IsDedicated = function() return true end }
    TUNING, FOODTYPE, BODYTEXTFONT = { TOTAL_DAY_TIME = 480 }, { GOODIES = "GOODIES" }, "font"
    ACTIONS = { CHOP = "CHOP", MINE = "MINE", HAMMER = "HAMMER", PICK = "PICK" }
    STRINGS = { NAMES = {}, ACTIONS = {}, RECIPE_DESC = {}, CHARACTERS = { GENERIC = { DESCRIBE = {} } } }
    Asset = function(kind, path) return { kind = kind, path = path } end
    Prefab = function(name, fn, assets, deps) return { name = name, fn = fn, assets = assets, dependencies = deps } end
    MakePlacer = function(name, bank, build, animation, _, _, _, scale) return { name = name, bank = bank, build = build, animation = animation, scale = scale } end
    CreateEntity = function() return S.entity("prefab") end
    for _, name in ipairs({ "MakeInventoryPhysics", "MakeCharacterPhysics", "MakeObstaclePhysics", "MakeInventoryFloatable",
        "MakeSmallBurnableCharacter", "MakeSmallFreezableCharacter", "MakeSmallBurnable", "MakeSmallPropagator" }) do _G[name] = noop end
    MakeSmallBurnable = function(inst) inst:AddComponent("burnable") end
    net_string = function() return S.net("") end net_bool = function() return S.net(false) end
    net_byte = function() return S.net(0) end net_tinybyte = net_byte
    net_ushortint, net_smallbyte, net_float = net_byte, net_byte, net_byte
    net_entity = function() return S.net(nil) end
    IsPaused = nil
    ANIM_ORIENTATION, LAYER_BACKGROUND, LAYER_WORLD, FRAMES = { OnGround = 1, Default = 0 }, 1, 2, 1/30
    SpawnPrefab = S.spawn
    Prefabs = nil
    local r = require("palcraft/registry")
    for e in r.Members() do r.Remove(e) end for e in r.Bases() do r.RemoveBase(e) end
    for e in r.Stations() do r.RemoveStation(e) end for e in r.Supplies() do r.RemoveSupply(e) end
    require("palcraft/tuning").COMPANION_LIMIT = 25
    package.loaded["containers"] = { params = { fish_box = { itemtestfn = function(_, item) return item:HasTag("smalloceancreature") end } } }
    require("palcraft/containers").Install()
    TheWorld:AddComponent("pal_society")
end
-- The engine ships json; this transport double preserves tables and rejects
-- malformed text while exercising the real RPC schemas and handlers.
local messages, serial = {}, 0
package.loaded.json = { encode = function(value) serial = serial + 1 local token = "json:" .. serial messages[token] = S.copy(value) return token end,
    decode = function(token) assert(messages[token], "invalid JSON") return S.copy(messages[token]) end }
return S
