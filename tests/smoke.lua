local H = require("harness")
local S = require("support")

local function installPrefabEnvironment(master)
    S.reset()
    TheWorld.ismastersim = master
    TUNING = { GRASSGEKKO_LIFE = 150, GRASSGEKKO_WALK_SPEED = 2,
        GRASSGEKKO_RUN_SPEED = 6 }
    STRINGS = { NAMES = {}, RECIPE_DESC = {}, ACTIONS = {},
        CHARACTERS = { GENERIC = { DESCRIBE = {} } } }
    package.loaded["containers"] = { params = { treasurechest = { widget = {} } } }
    package.loaded["json"] = { encode = function() return "{}" end, decode = function() return {} end }
    require("palcraft/strings").Install(STRINGS)
    Asset = function(kind, path) return { kind = kind, path = path } end
    Prefab = function(name, fn, assets, prefabs)
        return { name = name, fn = fn, assets = assets, prefabs = prefabs }
    end
    net_bool = function()
        return { set = function(self, value) self.current = value end,
            value = function(self) return self.current == true end }
    end
    net_string, net_byte, net_tinybyte = net_bool, net_bool, net_bool
    MakeInventoryPhysics = function() end
    MakeCharacterPhysics = function() end
    MakeInventoryFloatable = function() end
    MakeSmallBurnableCharacter = function() end
    MakeSmallFreezableCharacter = function() end
    package.loaded["brains/pc_grassgekkobrain"] = {}
    local methods = { "SetDefaultDamage", "SetAttackPeriod", "SetRange", "SetRetargetFunction", "SetBaseDamage",
        "SetKeepTargetFunction", "SetHurtSound", "KeepLeaderOnAttacked",
        "SetHorizontalSpeed", "SetGravity", "SetLaunchOffset", "SetOnHit",
        "ChangeImageName", "SetLeader" }
    CreateEntity = function()
        local inst = S.entity("smoke")
        inst.entity = setmetatable({ SetPristine = function() inst.pristine = true end },
            { __index = function() return function() end end })
        inst.DynamicShadow = { SetSize = function() end }
        inst.Transform.SetFourFaced = function() end
        inst.AnimState.SetBank = function() end
        inst.AnimState.SetBuild = function() end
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
    for _, path in ipairs({ "pc_pal_sphere", "pc_grassgekko" }) do
        local prefab = dofile("scripts/prefabs/" .. path .. ".lua")
        local inst = prefab.fn()
        H.equal(inst.pristine, true)
        H.equal(inst.components.pal_capture, nil)
        H.equal(inst.components.pal_companion, nil)
    end
end)

H.test("server prefab constructors register capture and companion components", function()
    installPrefabEnvironment(true)
    local sphere = dofile("scripts/prefabs/pc_pal_sphere.lua").fn()
    H.equal(sphere.components.pal_capture ~= nil, true)
    H.equal(sphere.animation, "idle_loop")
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
    AddClientModRPCHandler = function() end
    AddModRPCHandler = function() end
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
    dofile("modmain.lua")
    H.equal(#handlers, 12)
    H.equal(recipes.pc_pal_sphere.tech, TECH.SCIENCE_ONE)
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
    sphere._pal_inflight:set(true)
    available = {}
    collectors.INVENTORY.pal_capture(sphere, player, available, true)
    H.equal(#available, 0)
end)

H.test("companion movement and attack callbacks only enter defined states", function()
    S.reset()
    State = function(data) return data end
    EventHandler = function(name, fn) return { name = name, fn = fn } end
    TimeEvent = function(time, fn) return { time = time, fn = fn } end
    FRAMES = 1 / 30
    StateGraph = function(name, states, events, initial)
        return { name = name, states = states, events = events, initial = initial }
    end
    local reference = os.getenv("DST_REFERENCE_SCRIPTS")
    if reference ~= nil then
        dofile(reference .. "/stategraphs/commonstates.lua")
        print("  Common states API: public DST source reference (not the game runtime)")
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
    PalWork = function(inst, mode) return { name = mode and "specialwork" or "work", inst = inst } end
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
        H.equal(#brain.bt.root.children, 8)
        H.equal(brain.bt.root.children[3].child.name, "combat")
        H.equal(brain.bt.root.children[7].name, "follow")
        H.equal(brain.bt.root.children[8].name, "stand")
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
    H.equal(version, "0.3.3")
end)
