local H = require("harness")
local S = require("support")

local function installPrefabEnvironment(master)
    S.reset()
    TheWorld.ismastersim = master
    TUNING = { TOTAL_DAY_TIME = 480, GRASSGEKKO_LIFE = 150, GRASSGEKKO_WALK_SPEED = 2,
        GRASSGEKKO_RUN_SPEED = 6 }
    STRINGS = { NAMES = {}, RECIPE_DESC = {}, ACTIONS = {},
        CHARACTERS = { GENERIC = { DESCRIBE = {} } } }
    local slots = {}
    for slot = 1, 9 do slots[slot] = Vector3((slot - 1) % 3, math.floor((slot - 1) / 3), 0) end
    local containers = { params = { treasurechest = { widget = { slotpos = slots } } } }
    containers.widgetsetup = function(container, prefab, data)
        local definition = data or containers.params[prefab or container.inst.prefab]
        if definition ~= nil then
            for key, value in pairs(definition) do container[key] = value end
            container:SetNumSlots(container.widget.numslots or (container.widget.slotpos and #container.widget.slotpos or 0))
        end
    end
    package.loaded["containers"] = containers
    package.loaded["json"] = { encode = function() return "{}" end, decode = function() return {} end }
    require("palcraft/strings").Install(STRINGS)
    Asset = function(kind, path) return { kind = kind, path = path } end
    Prefab = function(name, fn, assets, prefabs)
        return { name = name, fn = fn, assets = assets, prefabs = prefabs }
    end
    local function net(default)
        return { current = default, set = function(self, value) self.current = value end,
            value = function(self) return self.current end }
    end
    net_bool = function() return net(false) end
    net_string = function() return net("") end
    net_byte = function() return net(0) end
    net_tinybyte = net_byte
    MakeInventoryPhysics = function() end
    MakeCharacterPhysics = function() end
    MakeObstaclePhysics = function() end
    MakeInventoryFloatable = function() end
    MakeSmallBurnableCharacter = function() end
    MakeSmallFreezableCharacter = function() end
    MakeSmallBurnable = function(inst) inst:AddComponent("burnable") end
    MakeSmallPropagator = function() end
    MakePlacer = function(name, bank, build, anim, ground, snap, metersnap, scale)
        return { name = name, anim = anim, scale = scale }
    end
    DefaultBurntFn = function(inst) inst:Remove() end
    FOODTYPE = { GOODIES = "GOODIES" }
    ACTIONS = { HAMMER = { id = "HAMMER" }, MINE = { id = "MINE" } }
    package.loaded["brains/pc_grassgekkobrain"] = {}
    local methods = { "SetDefaultDamage", "SetAttackPeriod", "SetRange", "SetRetargetFunction", "SetBaseDamage",
        "SetKeepTargetFunction", "SetHurtSound", "KeepLeaderOnAttacked",
        "SetHorizontalSpeed", "SetGravity", "SetLaunchOffset", "SetOnHit",
        "ChangeImageName", "SetLeader", "SetThermics", "WidgetSetup", "SetWorkAction",
        "SetWorkLeft", "SetOnFinishCallback", "SetPerishTime", "StartPerishing", "SetHeatRadiusCutoff" }
    CreateEntity = function()
        local inst = S.entity("smoke")
        inst.entity = setmetatable({ SetPristine = function() inst.pristine = true end },
            { __index = function() return function() end end })
        inst.entity.AddLight = function()
            inst.Light = setmetatable({}, { __index = function() return function() end end })
        end
        inst.DynamicShadow = { SetSize = function() end }
        inst.Transform.SetFourFaced = function() end
        inst.Transform.SetSixFaced = function() end
        inst.Transform.SetScale = function(_, x, y, z) inst.scale = x == y and y == z and x end
        inst.AnimState.SetBank = function(_, bank) inst.bank = bank end
        inst.AnimState.SetBuild = function(_, build) inst.build = build end
        inst.AnimState.SetMultColour = function() end
        inst.AnimState.PlayAnimation = function(_, name)
            inst.animation = name
        end
        function inst:AddTag(tag) self.tags[tag] = true end
        function inst:AddComponent(name)
            assert(master, "client must not create authoritative components")
            assert(self.pristine, "server components must be added after SetPristine")
            if name == "pal_capture" or name == "pal_companion" then
                self.components[name] = require("components/" .. name)(self)
            else
                local component = self.components[name] or {}
                self.components[name] = component
                for _, method in ipairs(methods) do component[method] = function() end end
                if name == "inventoryitem" then
                    component.GetGrandOwner = function(self) return self.owner end
                    component.ChangeImageName = function(self, icon) self.imagename = icon end
                end
                component.SetOnBurntFn = function(self, fn) self.onburnt = fn end
                component.SetMaxHealth = function(_, value)
                    self.components.health.maxhealth = value
                    self.components.health.currenthealth = value
                end
            end
        end
        function inst:SetStateGraph(name) self.graph = name end
        function inst:SetBrain(brain) self.brain = brain end
        return inst
    end
end

H.test("client prefab constructors stop before server-only components", function()
    installPrefabEnvironment(false)
    for _, path in ipairs({ "pc_pal_sphere", "pc_grassgekko", "pc_pals", "pc_structures", "pc_pal_vein", "pc_supplies" }) do
        for _, prefab in ipairs({ dofile("scripts/prefabs/" .. path .. ".lua") }) do
            if prefab.fn ~= nil then
                local inst = prefab.fn()
                H.equal(inst.pristine, true)
                H.equal(inst.components.pal_capture, nil)
                H.equal(inst.components.pal_companion, nil)
            end
        end
    end
end)

H.test("all building previews match the placed building scale and initial pose", function()
    installPrefabEnvironment(false)
    local seen = 0
    for _, file in ipairs({ "pc_structures", "pc_pal_archive", "pc_pal_vein" }) do
        local list = { dofile("scripts/prefabs/" .. file .. ".lua") }
        for i = 1, #list, 2 do
            local inst, placer = list[i].fn(), list[i + 1]
            H.equal(placer.name, list[i].name .. "_placer")
            H.equal(placer.anim, inst.animation)
            H.equal(placer.scale, inst.scale)
            H.equal(inst.scale > 1, true)
            seen = seen + 1
        end
    end
    H.equal(seen, 12)
end)

H.test("native container replicas resolve their own layout and saved slot numbers", function()
    installPrefabEnvironment(false)
    require("palcraft/containers").Install()
    local containers, seen = require("containers"), {}
    for _, path in ipairs({ "pc_pal_sphere", "pc_grassgekko", "pc_pals", "pc_structures", "pc_pal_vein", "pc_supplies", "pc_sphere_bag" }) do
        for _, prefab in ipairs({ dofile("scripts/prefabs/" .. path .. ".lua") }) do
            if prefab.fn ~= nil then
                local inst = prefab.fn()
                inst.prefab = prefab.name
                if inst:HasTag("_container") then
                    H.equal(inst.components.container, nil)
                    local replica = { inst = inst, numslots = 0,
                        SetNumSlots = function(self, count) self.numslots = count end }
                    containers.widgetsetup(replica)
                    assert(replica.widget ~= nil, "client container widget missing for " .. prefab.name)
                    H.equal(replica.numslots, prefab.name == "pc_flesh_nursery" and 5 or 9)
                    H.equal(replica.widget == containers.params.treasurechest.widget, false)
                    H.equal(#replica.widget.slotbg, replica.numslots)
                    H.equal(type(replica.widget.bganim_visualfn), "function")
                    seen[prefab.name] = true
                end
            end
        end
    end
    for _, name in ipairs({ "pc_pal_beefalo", "pc_pal_storage", "pc_pal_supply_crate", "pc_pal_workshop",
        "pc_pal_feeder", "pc_pal_furnace", "pc_flesh_nursery", "pc_sphere_bag" }) do H.equal(seen[name], true) end
end)

H.test("sphere bags only accept grounded spheres and close without losing their contents", function()
    installPrefabEnvironment(true)
    require("palcraft/containers").Install()
    local bag = dofile("scripts/prefabs/pc_sphere_bag.lua").fn()
    bag.prefab = "pc_sphere_bag"
    H.equal(bag:HasTag("portablestorage"), true)
    H.equal(bag.components.inventoryitem.imagename, "pc_cargo")
    local accept = require("containers").params.pc_sphere_bag.itemtestfn
    local player = S.player()
    local sphere = S.sphere()
    sphere.tags.pal_sphere = true
    H.equal(accept(nil, bag), false)
    H.equal(accept(nil, S.entity("log")), false)
    H.equal(accept(nil, sphere), true)
    sphere._pal_inflight:set(true)
    H.equal(accept(nil, sphere), false)
    sphere._pal_inflight:set(false)
    local contents = bag.components.container
    contents.slots = { [9] = sphere }
    local closes = 0
    function contents:Close() closes = closes + 1 end
    bag:PushEvent("ondropped")
    bag:PushEvent("onputininventory")
    H.equal(closes, 2)
    H.equal(contents.slots[9], sphere)
    local find = require("palcraft/sphere_bag").Find
    local inventory = player.components.inventory
    local backpack = { slots = { [6] = bag } }
    function inventory:GetOverflowContainer() return backpack end
    local function match(item) return item == sphere end
    H.equal(find(player, match), sphere)
    backpack.slots[6] = nil
    H.equal(find(player, match), nil)
    inventory.itemslots[3] = sphere
    H.equal(find(player, match), sphere)
    inventory.itemslots[3], inventory.activeitem = nil, sphere
    H.equal(find(player, match), sphere)
end)

H.test("eight distinct container windows use native non-overlapping slots and shipped art", function()
    installPrefabEnvironment(false)
    require("palcraft/containers").Install()
    local source = assert(io.open("images/pc_forge.xml", "r"))
    local atlas = source:read("*a")
    source:close()
    local seen, count = {}, 0
    for name, info in pairs(require("containers").params) do
        if name:match("^pc_") then
            local w, shape = info.widget, {}
            H.equal(atlas:find('name="' .. w.bgimage .. '"', 1, true) ~= nil, true)
            for i, slot in ipairs(w.slotpos) do
                H.equal(atlas:find('name="' .. w.slotbg[i].image .. '"', 1, true) ~= nil, true)
                shape[#shape + 1] = slot.x .. "," .. slot.y
                for j = 1, i - 1 do
                    local other = w.slotpos[j]
                    assert(math.abs(slot.x - other.x) >= 72 or math.abs(slot.y - other.y) >= 72, name)
                end
            end
            local key = table.concat(shape, "|")
            H.equal(seen[key], nil)
            seen[key], count = true, count + 1
        end
    end
    H.equal(count, 8)
end)

H.test("cargo and nursery buttons only run in an authorized open container", function()
    installPrefabEnvironment(true)
    require("palcraft/containers").Install()
    local params = require("containers").params
    local owner, stranger = S.player(), S.player("KU_remote")
    local cow, nest = S.entity("pc_pal_beefalo"), S.entity("pc_flesh_nursery")
    local opened, moved, started = false, {}, 0
    local container = {
        IsOpenedBy = function() return opened end,
        GetNumSlots = function() return 9 end,
        GetItemInSlot = function(_, i) return i == 2 or i == 8 or nil end,
        MoveItemFromAllOfSlot = function(_, i, target, opener)
            assert(target == owner and opener == owner)
            moved[#moved + 1] = i
        end,
    }
    cow.components.container, nest.components.container = container, container
    cow.components.pal_companion = { owner = owner.userid }
    nest.components.pal_nursery = { Begin = function(_, player)
        assert(player == owner)
        started = started + 1
    end }
    local cargo = params.pc_pal_beefalo.widget.buttoninfo
    local breed = params.pc_flesh_nursery.widget.buttoninfo
    cargo.fn(cow, owner)
    breed.fn(nest, owner)
    H.equal(#moved, 0)
    H.equal(started, 0)
    opened = true
    cargo.fn(cow, stranger)
    H.equal(#moved, 0)
    cargo.fn(cow, owner)
    breed.fn(nest, owner)
    H.equal(table.concat(moved, ","), "2,8")
    H.equal(started, 1)
    container.readonlycontainer = true
    cargo.fn(cow, owner)
    breed.fn(nest, owner)
    H.equal(#moved, 2)
    H.equal(started, 1)
end)

H.test("opening and refreshing each container reads replicated items and progress", function()
    installPrefabEnvironment(false)
    require("palcraft/containers").Install()
    local originals = { package.loaded["widgets/image"], package.loaded["widgets/text"] }
    local labels
    local function noop() end
    local function widget(_, _, str)
        local node = { inst = S.entity("ui"), SetPosition = noop, SetClickable = noop, SetTint = noop,
            SetColour = noop, SetRegionSize = noop, Show = noop, Hide = noop,
            SetSize = function(self, width, height) self.width, self.height = width, height end,
            SetString = function(self, value) labels[self] = value end,
            AddChild = function(_, child) return child end }
        labels[node] = str
        return node
    end
    local function visible(text)
        for _, value in pairs(labels) do if value:find(text, 1, true) then return true end end
        return false
    end
    package.loaded["widgets/image"], package.loaded["widgets/text"] = widget, widget
    local ok, err = pcall(function()
        for name, info in pairs(require("containers").params) do
            if name:match("^pc_") then
                labels = {}
                local inst, items = S.entity(name), {}
                inst.replica = { container = { GetItems = function() return items end } }
                inst._pal_progress, inst._pal_panel_status = net_byte(), net_string()
                inst._pal_ready, inst._pal_misses, inst._pal_inheritance = net_bool(), net_byte(), net_string()
                local window = { bgimage = widget() }
                info.widget.bganim_visualfn({ parent = window }, inst, S.player())
                for _, point in ipairs(info.widget.slotpos) do
                    assert(math.abs(point.x) + 32 < window.bgimage.width / 2
                        and math.abs(point.y) + 32 < window.bgimage.height / 2, name)
                end
                if name == "pc_flesh_nursery" then
                    H.equal(visible("蜂蜜 ×3"), true)
                    window.button = {
                        SetText = noop,
                        SetTooltip = function(self, text) self.tip = text end,
                        Enable = function(self) self.enabled = true end,
                        Disable = function(self) self.enabled = false end,
                    }
                    inst._pal_parent_owner, inst._pal_nursery_hint = net_string(), net_string()
                    items[1], items[2], items[3] = { _pal_species = net_string() }, { _pal_species = net_string() }, S.entity("royal_jelly")
                    items[1]._pal_species:set("firehound")
                    items[2]._pal_species:set("icehound")
                    inst._pal_ready:set(true)
                    inst._pal_misses:set(9)
                    inst._pal_inheritance:set("手脚麻利")
                    inst._pal_parent_owner:set("KU_other")
                    inst:PushEvent("pal_station_dirty")
                    H.equal(window.button.enabled, false)
                    H.equal(window.button.tip:find("双亲的主人", 1, true) ~= nil, true)
                    inst._pal_parent_owner:set("KU_test")
                    inst:PushEvent("pal_station_dirty")
                    H.equal(window.button.enabled, true)
                    H.equal(visible("100%"), true)
                    H.equal(visible("确保继承：手脚麻利"), true)
                    inst._pal_ready:set(false)
                    inst._pal_nursery_hint:set("还缺 1 份蜂蜜。")
                    inst:PushEvent("pal_station_dirty")
                    H.equal(window.button.enabled, false)
                    H.equal(window.button.tip, "还缺 1 份蜂蜜。")
                    items[5] = { _pal_species = net_string() }
                    items[5]._pal_species:set("frostfirehound")
                    inst:PushEvent("itemget")
                    H.equal(visible("请先领取后代球"), true)
                elseif name == "pc_pal_furnace" or name == "pc_pal_workshop" then
                    inst._pal_progress:set(63)
                    inst:PushEvent("pal_station_dirty")
                    H.equal(visible("63%"), true)
                else
                    items[9] = S.entity("berries")
                    inst:PushEvent("itemget")
                    H.equal(visible("已用 1 / 9 格"), true)
                    items[9] = nil
                    inst:PushEvent("itemlose")
                    H.equal(visible("已用 0 / 9 格"), true)
                end
            end
        end
    end)
    package.loaded["widgets/image"], package.loaded["widgets/text"] = originals[1], originals[2]
    if not ok then error(err, 0) end
end)

H.test("ground spheres and supplies use their own builds on clients and servers", function()
    local icons = { pc_pal_sphere = "pc_sphere", pc_ancient_sphere = "pc_ancient",
        pc_pal_ration = "pc_ration", pc_pal_toolkit = "pc_toolkit", pc_pal_spiritfeed = "pc_spiritfeed" }
    for _, master in ipairs({ false, true }) do
        installPrefabEnvironment(master)
        local seen = {}
        for _, source in ipairs({ "pc_pal_sphere", "pc_supplies" }) do
            for _, prefab in ipairs({ dofile("scripts/prefabs/" .. source .. ".lua") }) do
                local inst = prefab.fn()
                local asset_found = false
                for _, asset in ipairs(prefab.assets) do
                    if asset.kind == "ANIM" and asset.path == "anim/" .. prefab.name .. ".zip" then asset_found = true end
                end
                H.equal(asset_found, true)
                H.equal(inst.bank, prefab.name)
                H.equal(inst.build, prefab.name)
                H.equal(inst.animation, "idle")
                if master then
                    H.equal(inst.components.inventoryitem.atlasname, "images/pc_forge.xml")
                    H.equal(inst.components.inventoryitem.imagename, icons[prefab.name])
                end
                seen[prefab.name] = true
            end
        end
        for name in pairs(icons) do H.equal(seen[name], true) end
    end
end)

H.test("loaded spheres keep their ground animation across saves and empty on release", function()
    installPrefabEnvironment(true)
    for _, prefab in ipairs({ dofile("scripts/prefabs/pc_pal_sphere.lua") }) do
        local owner = S.player("KU_" .. prefab.name)
        AllPlayers = { owner }
        local sphere = prefab.fn()
        local capture = sphere.components.pal_capture
        capture:SetRecord(S.data(owner.userid))
        H.equal(sphere.animation, "filled")
        local saved = capture:OnSave()
        sphere:Remove()
        local restored = prefab.fn()
        local item = restored.components.inventoryitem
        local empty_icon = item.imagename
        restored.components.pal_capture:OnLoad(saved)
        H.equal(restored.animation, "filled")
        local loaded_icon = empty_icon == "pc_sphere" and "pc_bound_grassgekko_in" or "pc_relic_grassgekko_in"
        H.equal(item.imagename, loaded_icon)
        H.equal(owner.components.inventory:GiveItem(restored), true)
        H.equal(restored.components.pal_capture:Release(S.player("KU_other")), false)
        H.equal(restored.animation, "filled")
        H.equal(item.imagename, loaded_icon)
        H.equal(restored.components.pal_capture:Release(owner), true)
        H.equal(restored.animation, "idle")
        H.equal(item.imagename, empty_icon)
    end
end)

H.test("server prefab constructors register capture and companion components", function()
    installPrefabEnvironment(true)
    local sphere = dofile("scripts/prefabs/pc_pal_sphere.lua").fn()
    H.equal(sphere.components.pal_capture ~= nil, true)
    H.equal(sphere.animation, "idle")
    H.equal(sphere.components.stackable, nil)
    H.equal(sphere._pal_filled:value(), false)
    sphere.components.pal_capture:SetRecord(S.data())
    H.equal(sphere._pal_filled:value(), true)
    local pet = dofile("scripts/prefabs/pc_grassgekko.lua").fn()
    H.equal(pet.components.pal_companion ~= nil, true)
    H.equal(pet.graph, "SGpc_grassgekko")
    H.equal(pet.components.follower.noleashing, true)
    H.equal(pet.components.follower.canaccepttarget, false)
    H.equal(pet:HasTag("pal_companion"), true)
end)

H.test("mod entry point exposes client actions and both player stategraph handlers", function()
    installPrefabEnvironment(false)
    GLOBAL = _G
    TECH = { SCIENCE_ONE = {}, SCIENCE_TWO = {}, MAGIC_THREE = {}, ANCIENT_FOUR = {} }
    GetModConfigData = function() return nil end
    modname = "pal-craft-test"
    AddPrefabPostInit = function() end
    RegisterInventoryItemAtlas = function() end
    local clientrpcs, serverrpcs = {}, {}
    AddClientModRPCHandler = function(namespace, name, fn)
        H.equal(namespace, modname)
        H.equal(type(name), "string")
        H.equal(type(fn), "function")
        clientrpcs[name] = fn
    end
    AddModRPCHandler = function(namespace, name, fn)
        H.equal(namespace, modname)
        H.equal(type(name), "string")
        H.equal(type(fn), "function")
        serverrpcs[name] = fn
    end
    Ingredient = function(prefab, amount) return { prefab = prefab, amount = amount } end
    local recipes, actions, collectors, handlers = {}, {}, {}, {}
    AddRecipe2 = function(name, ingredients, tech, config)
        recipes[name] = { ingredients = ingredients, tech = tech, config = config }
    end
    AddAction = function(id, label, fn)
        local action = { id = id, label = label, fn = fn }
        actions[id] = action
        return action
    end
    AddComponentAction = function(kind, component, fn)
        collectors[kind] = collectors[kind] or {}
        collectors[kind][component] = fn
    end
    ActionHandler = function(action, state) return { action = action, state = state } end
    AddStategraphActionHandler = function(graph, handler)
        handlers[#handlers + 1] = { graph = graph, handler = handler }
    end
    local modenv = setmetatable({}, { __index = function(_, key)
        if key == "pcall" or key == "xpcall" then return nil end
        return _G[key]
    end })
    local entry = assert(loadfile("modmain.lua"))
    modenv.env = modenv
    setfenv(entry, modenv)
    entry()
    H.equal(type(clientrpcs.PAL_PANEL), "function")
    H.equal(type(serverrpcs.PAL_MANAGE), "function")
    local previous_frontend, json = TheFrontEnd, require("json")
    local previous_decode = json.decode
    local updated = false
    local panel = { name = "PalCraftManagement", snapshot = { id = "base-qa" },
        UpdateSnapshot = function() updated = true end }
    TheFrontEnd = { GetActiveScreen = function() return panel end }
    json.decode = function() return { id = "base-qa", pals = {}, stations = {} } end
    clientrpcs.PAL_PANEL("{}", false)
    H.equal(updated, true)
    json.decode, TheFrontEnd = previous_decode, previous_frontend
    H.equal(#handlers, 16)
    H.equal(type(clientrpcs.PC_RENAME_PROMPT), "function")
    H.equal(type(serverrpcs.PC_RENAME_SAVE), "function")
    local doer = S.player()
    local active
    doer.replica = {inventory = {GetActiveItem = function() return active end}}
    for _, prefab in ipairs({"pc_pal_workpost", "pc_pal_storage", "pc_pal_supply_crate", "treasurechest", "dragonflychest"}) do
        local target = S.entity(prefab, 20)
        local pick = collectors.SCENE[prefab == "pc_pal_workpost" and "pal_workplace" or "pal_storage_owner"]
        local choices = {}
        pick(target, doer, choices, false)
        H.equal(#choices, 0)
        active = {}
        pick(target, doer, choices, true)
        H.equal(#choices, 0)
        active = nil
        pick(target, doer, choices, true)
        H.equal(choices[1], actions.PC_RENAME_PLACE)
    end
    H.equal(recipes.pc_pal_sphere.tech, TECH.SCIENCE_ONE)
    H.equal(recipes.pc_pal_storage, nil)
    H.equal(recipes.pc_pal_supply_crate.tech, TECH.SCIENCE_ONE)
    H.equal(recipes.pc_sphere_bag.tech, TECH.SCIENCE_ONE)
    H.equal(actions.PAL_CAPTURE.distance, 8)
    local sphere = dofile("scripts/prefabs/pc_pal_sphere.lua").fn()
    local player = S.player()
    local available = {}
    collectors.USEITEM.pal_capture(sphere, player, S.entity("grassgekko"), available, true)
    H.equal(available[1], actions.PAL_CAPTURE)
    sphere._pal_filled:set(true)
    available = {}
    collectors.USEITEM.pal_capture(sphere, player, S.entity("grassgekko"), available, true)
    H.equal(#available, 0)
    collectors.INVENTORY.pal_capture(sphere, player, available, false)
    H.equal(#available, 0)
    collectors.INVENTORY.pal_capture(sphere, player, available, true)
    H.equal(available[1], actions.PAL_RELEASE)
    available = {}
    collectors.INVENTORY.pal_capture(sphere, player, available)
    H.equal(available[1], actions.PAL_RELEASE)
    sphere._pal_inflight:set(true)
    available = {}
    collectors.INVENTORY.pal_capture(sphere, player, available, true)
    H.equal(#available, 0)
end)

H.test("burning a nursery or storage drops its contents before removing the building", function()
    installPrefabEnvironment(true)
    local count = 0
    for _, prefab in ipairs({ dofile("scripts/prefabs/pc_structures.lua") }) do
        if prefab.fn ~= nil then
            local inst = prefab.fn()
            if inst.components.container ~= nil then
                local dropped = false
                inst.components.container.DropEverything = function()
                    H.equal(inst:IsValid(), true)
                    dropped = true
                end
                inst.components.burnable.onburnt(inst)
                H.equal(dropped, true)
                H.equal(inst:IsValid(), false)
                count = count + 1
            end
        end
    end
    H.equal(count, 6)
end)

H.test("nursery transfers select matching empty input slots and keep the output slot reserved", function()
    installPrefabEnvironment(true)
    require("palcraft/containers").Install()
    local params = require("containers").params.pc_flesh_nursery
    local container = { inst = {}, slots = {} }
    function container:GetItemInSlot(slot) return self.slots[slot] end
    local parent = S.entity("pc_pal_sphere")
    parent.tags.pal_sphere = true
    parent._pal_filled = net_bool()
    parent._pal_filled:set(true)
    local function autoslot(item)
        if not params.itemtestfn(container, item) then return nil end
        for slot = 1, 9 do
            if params.itemtestfn(container, item, slot) then return slot end
        end
    end
    H.equal(params.usespecificslotsforitems, true)
    H.equal(autoslot(parent), 1)
    container.slots[1] = S.entity("pc_pal_sphere")
    H.equal(autoslot(parent), 2)
    H.equal(autoslot(S.entity("royal_jelly")), 3)
    H.equal(autoslot(S.entity("lavae_egg")), 4)
    H.equal(autoslot(S.entity("rocks")), nil)
    parent._pal_filled:set(false)
    H.equal(autoslot(parent), nil)
    H.equal(params.itemtestfn(container, parent, 5), false)
    container.inst._pal_insertoutput = true
    H.equal(params.itemtestfn(container, parent, 5), true)
end)

H.test("loading a saved nursery restores its output sphere without allowing later player inserts", function()
    installPrefabEnvironment(true)
    require("palcraft/containers").Install()
    local itemtest = require("containers").params.pc_flesh_nursery.itemtestfn
    for _, prefab in ipairs({ dofile("scripts/prefabs/pc_structures.lua") }) do
        if prefab.name == "pc_flesh_nursery" then
            local inst = prefab.fn()
            local container = { inst = inst }
            local sphere = S.entity("pc_pal_sphere")
            sphere.tags.pal_sphere = true
            H.equal(itemtest(container, sphere, 5), false)
            inst:OnPreLoad({})
            H.equal(itemtest(container, sphere, 5), true)
            inst:OnLoad({})
            H.equal(itemtest(container, sphere, 5), false)
        end
    end
end)

do
    H.test("species assets and animations cover their configured DST banks and directions", function()
        local function quote(value) return "'" .. value:gsub("'", "'\\''") .. "'" end
        local function readbundle(path, entry)
            local pipe = assert(io.popen("unzip -p " .. quote(path) .. " " .. entry .. " 2>/dev/null"))
            local data = pipe:read("*a")
            pipe:close()
            return data
        end
        local function contains(data, name)
            return data:find(string.char(#name, 0, 0, 0) .. name, 1, true) ~= nil
        end
        local function u32(data, offset)
            local a, b, c, d = data:byte(offset, offset + 3)
            assert(d ~= nil, "truncated DST animation data")
            return a + b * 256 + c * 65536 + d * 16777216
        end
        local function hash(value)
            local result = 0
            for i = 1, #value do result = (result * 65599 + value:lower():byte(i)) % 4294967296 end
            return result
        end
        local function addanimations(data, result)
            if data == "" then return end
            assert(data:sub(1, 4) == "ANIM" and u32(data, 5) == 4, "unsupported DST animation format")
            local offset = 25
            for _ = 1, u32(data, 21) do
                local length = u32(data, offset)
                local name = data:sub(offset + 4, offset + 3 + length)
                offset = offset + 4 + length
                local facing, bank = data:byte(offset), u32(data, offset + 1)
                local frames = u32(data, offset + 9)
                offset = offset + 13
                result[bank] = result[bank] or {}
                result[bank][name] = result[bank][name] or {}
                table.insert(result[bank][name], facing)
                for _ = 1, frames do
                    local events = u32(data, offset + 16)
                    offset = offset + 20 + events * 4
                    local elements = u32(data, offset)
                    offset = offset + 4 + elements * 40
                    assert(offset <= #data + 1, "truncated DST animation frames")
                end
            end
        end
        for _, id in ipairs(require("palcraft/species").Ordered) do
            local definition = require("palcraft/species").Get(id)
            local animations, builds = {}, ""
            for _, asset in ipairs(definition.assets) do
                local path = "anim/" .. asset .. ".zip"
                local file = assert(io.open(path, "rb"), id .. ": missing " .. path)
                file:close()
                addanimations(readbundle(path, "anim.bin"), animations)
                builds = builds .. readbundle(path, "build.bin")
            end
            assert(contains(builds:lower(), definition.build:lower()), id .. ": missing build " .. definition.build)
            local names = { definition.idle, definition.walk, definition.run, definition.attack, "work",
                definition.hit or "hit", "death", "frozen", "frozen_loop_pst" }
            if definition.sleep ~= false then
                for _, name in ipairs({ "sleep_pre", "sleep_loop", "sleep_pst" }) do
                    names[#names + 1] = name
                end
            end
            local bank = assert(animations[hash(definition.bank)], id .. ": missing bank " .. definition.bank)
            local directions = definition.facings == 6 and { 1, 4, 16, 32, 64, 128 } or { 1, 2, 4, 8 }
            for _, name in ipairs(names) do
                local facings = assert(bank[name], id .. ": missing animation " .. name)
                for _, direction in ipairs(directions) do
                    local covered = false
                    for _, facing in ipairs(facings) do
                        if facing % (direction * 2) >= direction then covered = true break end
                    end
                    assert(covered, id .. ": animation " .. name .. " missing direction " .. direction)
                    H.equal(covered, true)
                end
            end
        end
    end)
end

H.test("companion movement and attack callbacks only enter defined states", function()
    S.reset()
    State = function(data) return data end
    EventHandler = function(name, fn) return { name = name, fn = fn } end
    TimeEvent = function(time, fn) return { time = time, fn = fn } end
    FRAMES = 1 / 30
    FrameEvent = function(frame, fn) return TimeEvent(frame * FRAMES, fn) end
    StateGraph = function(name, states, events, initial)
        return { name = name, states = states, events = events, initial = initial }
    end
    local reference = os.getenv("DST_REFERENCE_SCRIPTS")
    if reference ~= nil then
        dofile(reference .. "/stategraphs/commonstates.lua")
        print("  Common states API: provided DST scripts (not the game runtime)")
    else
        CommonStates = {}
        for method, name in pairs({ AddHitState = "hit", AddDeathState = "death",
            AddSleepStates = "sleep", AddFrozenStates = "frozen" }) do
            local state_name = name
            CommonStates[method] = function(states)
                states[#states + 1] = State { name = state_name }
            end
        end
        CommonHandlers = {}
        for _, name in ipairs({ "OnAttacked", "OnDeath", "OnSleep", "OnFreeze" }) do
            CommonHandlers[name] = function() return EventHandler("common", function() end) end
        end
    end
    package.loaded["stategraphs/commonstates"] = true
    local graph = dofile("scripts/stategraphs/SGpc_grassgekko.lua")
    local states, events = {}, {}
    for _, state in ipairs(graph.states) do states[state.name] = state end
    for _, event in ipairs(graph.events) do events[event.name] = event.fn end
    local player = S.player()
    AllPlayers = { player }
    local pet = S.pet()
    pet.components.pal_companion:ApplyRecord(S.data())
    pet.sg = {
        currentstate = { name = "idle" },
        HasStateTag = function(self, tag)
            local name = self.currentstate.name
            return tag == "idle" and name == "idle" or tag == "moving" and (name == "walk" or name == "run")
        end,
        GoToState = function(self, name)
            assert(states[name] ~= nil, "undefined state: " .. name)
            self.currentstate = states[name]
        end,
    }
    pet.components.locomotor = {
        WantsToMoveForward = function(self) return self.moving end,
        WantsToRun = function(self) return self.running end,
    }
    local loco = pet.components.locomotor
    loco.moving, loco.running = true, false
    events.locomote(pet)
    H.equal(pet.sg.currentstate.name, "walk")
    loco.running = true
    events.locomote(pet)
    H.equal(pet.sg.currentstate.name, "run")
    loco.moving = false
    events.locomote(pet)
    H.equal(pet.sg.currentstate.name, "idle")
    local target = S.entity("hound", 2)
    target.components.combat = {}
    pet.components.combat.target = target
    events.doattack(pet)
    H.equal(pet.sg.currentstate.name, "attack")
end)

H.test("brain constructs its priority tree using DST's global Brain base", function()
    local originalClass = Class
    Brain = { _ctor = function(self, inst) self.inst = inst end }
    Class = function(base, constructor)
        local class = setmetatable({}, { __index = base })
        class.__index = class
        return setmetatable(class, {
            __index = base,
            __call = function(_, ...)
                local instance = setmetatable({}, class)
                constructor(instance, ...)
                return instance
            end,
        })
    end
    for _, name in ipairs({ "chaseandattack", "follow", "standstill" }) do
        package.loaded["behaviours/" .. name] = true
    end
    ChaseAndAttack = function(inst) return { name = "combat", inst = inst } end
    Follow = function(inst, target) return { name = "follow", inst = inst, target = target } end
    StandStill = function(inst) return { name = "stand", inst = inst } end
    PalWork = function(inst, mode) return { name = mode and "specialwork" or "work", mode = mode, inst = inst } end
    package.loaded["behaviours/palwork"] = true
    WhileNode = function(predicate, _, node) return { name = "while", predicate = predicate, child = node } end
    PriorityNode = function(children, interval) return { children = children, interval = interval } end
    BT = function(inst, root) return { inst = inst, root = root } end
    local ok, err = pcall(function()
        local definition = dofile("scripts/brains/pc_grassgekkobrain.lua")
        local inst = S.entity("pc_grassgekko")
        local brain = definition(inst)
        brain:OnStart()
        H.equal(brain.bt.inst, inst)
        H.equal(#brain.bt.root.children, 10)
        H.equal(brain.bt.root.children[3].child.name, "combat")
        H.equal(brain.bt.root.children[4].child.mode, "hold")
        H.equal(brain.bt.root.children[5].child.mode, "recover")
        H.equal(brain.bt.root.children[6].child.mode, "quick")
        H.equal(brain.bt.root.children[7].child.name, "work")
        H.equal(brain.bt.root.children[9].name, "follow")
        H.equal(brain.bt.root.children[10].name, "stand")
        H.near(brain.bt.root.interval, 0.5)
    end)
    Class = originalClass
    if not ok then error(err, 0) end
end)

H.test("Lua version and workshop metadata match the intended DST runtime", function()
    H.equal(_VERSION, "Lua 5.1")
    dofile("modinfo.lua")
    H.equal(api_version, 10)
    H.equal(dst_compatible, true)
    H.equal(all_clients_require_mod, true)
    H.equal(client_only_mod, false)
    H.equal(version, "0.7.0")
end)
