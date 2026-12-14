local H = require("harness")
local S = require("support")
local stats = require("palcraft/pccompanionprofile")
local species = require("palcraft/species")

H.test("profile traits follow current work conditions rather than a cached description", function()
    S.reset()
    local pet = S.pet()
    local station = S.entity("pc_pal_workpost", 3, 0)
    pet.components.pal_genetics = { traits = { "innate_worker", "pretend_stable", "welded_to_desk", "coworker_dependent" } }
    pet.components.pal_career = { nearby = 0, GetStation = function() return station end }
    pet.components.pal_sanity = { hunger = 60, sanity = 49 }
    local states = stats.TraitStates(pet)
    H.equal(states[1], "已激活")
    H.equal(states[2], "低理智惩罚")
    H.equal(states[3], "已激活")
    H.equal(states[4], "独处惩罚")
    station.x = 7
    pet.components.pal_sanity.hunger = 25
    pet.components.pal_sanity.sanity = 50
    pet.components.pal_career.nearby = 1
    states = stats.TraitStates(pet)
    H.equal(states[1], "低饱食惩罚")
    H.equal(states[2], "效率提升")
    H.equal(states[3], "条件未满足")
    H.equal(states[4], "结伴加成")
end)

H.test("profile progress measures the current proficiency tier", function()
    for _, row in ipairs({ { .5, 0, .5, 1 }, { 1, 1, 0, 3 }, { 2, 1, .5, 3 },
        { 3, 2, 0, 7 }, { 5, 2, .5, 7 }, { 7, 3, 1 }, { 15, 3, 1 } }) do
        local tier, progress, nexttier = stats.Proficiency(row[1])
        H.equal(tier, row[2])
        H.near(progress, row[3])
        H.equal(nexttier, row[4])
    end
end)

-- Run widget logic with a strict, isolated subset of the DST UI API.
local function ui()
    local env = setmetatable({ FACING_RIGHT = 0, FACING_UP = 1, FACING_LEFT = 2, FACING_DOWN = 3,
        FACING_UPRIGHT = 4, FACING_UPLEFT = 5, FACING_DOWNRIGHT = 6, FACING_DOWNLEFT = 7 }, { __index = _G })
    function env.Class(base, init)
        local class = { _ctor = init }
        class.__index = class
        return setmetatable(class, { __index = base, __call = function(_, ...)
            local instance = setmetatable({}, class)
            init(instance, ...)
            return instance
        end })
    end
    local Widget = env.Class(nil, function(self, name)
        self.name, self.shown, self.children = name, true, {}
        self.inst = S.entity("widget")
        self.inst.DoStaticTaskInTime = self.inst.DoTaskInTime
    end)
    function Widget:AddChild(child)
        self.children[#self.children + 1] = child
        return child
    end
    function Widget:KillAllChildren() self.children = {} end
    function Widget:Kill() self.inst:Remove() end
    function Widget:Hide() self.shown = false end
    function Widget:Show() self.shown = true end
    function Widget:SetScale(scale) self.scale = scale end
    function Widget:SetFacing(value) self.facing = value end
    function Widget:GetAnimState() return self end
    function Widget:GetVisualBB() return -120, -50, 120, 185 end
    function Widget:PlayAnimation(value) self.animation = value end
    function Widget:SetString(value) self.string = value end
    function Widget:SetOnClick(value) self.click = value end
    function Widget:Enable() self.enabled = true end
    function Widget:Disable() self.enabled = false end
    function Widget:SetTooltip(text) self.tooltip = text end
    function Widget:IsDisabledState() return self.enabled == false end
    for _, name in ipairs({ "SetTextFocusColour", "SetTextSize", "SetClickable", "SetTextColour", "ForceImageSize",
        "SetFont", "SetText", "SetHAlign", "SetPosition", "SetSize", "SetRegionSize", "SetColour", "EnableWordWrap",
        "SetTint", "SetBank", "SetBuild", "SetMultColour", "StartUpdating", "MoveToBack", "SetTexture" }) do
        Widget[name] = function() end
    end
    local modules = { ["widgets/widget"] = Widget, ["widgets/uianim"] = Widget, ["widgets/text"] = Widget,
        ["widgets/image"] = Widget, ["widgets/imagebutton"] = env.Class(Widget, function(self)
            Widget._ctor(self, "button")
            self.image = Widget("image")
        end) }
    function env.require(name)
        if not modules[name] then
            if name:match("^widgets/pc") or name == "palcraft/forgeui" then
                modules[name] = setfenv(assert(loadfile("scripts/" .. name .. ".lua")), env)()
            else
                return require(name)
            end
        end
        return modules[name]
    end
    return env
end

H.test("all companions can change poses and pages, preserving the selected tab on refresh", function()
    local env = ui()
    local Profile = env.require("widgets/pccompanionprofile")
    local pal = { health = 30, maxhealth = 100, hunger = 0, sanity = 60, name = "Test", personality = "hardy",
        title = "Test", status = "idle", following = false, station = "station", home = "home", diet = "diet",
        buddy = "buddy", favorite = "berries", mood = "fine", satisfaction = 90, grief = 0, labor = 0,
        work = 1, commute = .5, rest = .25, habitat_efficiency = 95, supply_efficiency = 80, has_haul = true,
        carry = 3, strength = "near water", weakness = "dry", adventure = "follows", skill_days = { plant = 2 },
        traits = { "nimble", "planar", "innate_worker", "picky" }, trait_states = {},
        points = 1, food_rate = 1.4, license = "gears", maintenance = "gears", interval = 3,
        wear = 1, shortage = 0, overwork = 0, day = 2, battles = 5, rescues = 0, production = 21,
        transported = 15, journal = { "arrived", "promoted" } }
    local view
    for _, id in ipairs(species.Ordered) do
        local data = species.Get(id)
        pal.species_id, pal.species = id, data.name
        if view == nil then view = Profile(pal) else view:SetPal(pal) end
        H.equal(view.portrait.data, data)
        H.equal(#view.portrait.facings, data.facings or 4)
        for i = 1, 8 do
            view.tabs[i].click()
            H.equal(view.tab, i)
            view.portrait:Rotate(1)
            local children, facing = view.page.children, view.portrait.facing
            view:SetPal(pal)
            H.equal(view.page.children, children)
            H.equal(view.portrait.facing, facing)
        end
    end
    env.ThePlayer = { userid = "KU_test", replica = { inventory = { Has = function() return false end } } }
    pal.owner, pal.bond = "KU_test", require("palcraft/bond_data").Clean()
    view:SetPal(pal)
    local function hint(fragment)
        for _, child in ipairs(view.page.children) do
            if child.enabled == false and child.tooltip and child.tooltip:find(fragment, 1, true) then return true end
        end
        return false
    end
    view.tabs[6].click()
    H.equal(hint("背包里缺少"), true)
    pal.at_camp = false
    view:SetPal(pal)
    H.equal(hint("回营后"), true)
    view.tabs[7].click()
    H.equal(hint("还差 900 点经验"), true)
    pal.traits = {}
    view:Select(3)
    H.equal(view.tab, 3)
end)

H.test("a capture notice lives on the local HUD and expires without affecting game objects", function()
    local env = ui()
    local root = env.require("widgets/widget")("HUD")
    env.ThePlayer = { HUD = { controls = root } }
    local mark = env.require("widgets/pccompanionmark")
    mark.Captured("unknown", "Test", {})
    H.equal(root._pc_capture, nil)
    mark.Captured("firehound", "Test", { "nimble" })
    local toast = root._pc_capture
    H.equal(toast.inst:IsValid(), true)
    S.runTasks(toast.inst)
    H.equal(toast.inst:IsValid(), false)
    H.equal(root._pc_capture, nil)
end)

H.test("local companion marks follow role and needs and detach on removal", function()
    S.reset()
    local env, inst = ui(), S.pet()
    local root = env.require("widgets/widget")("HUD")
    env.TheWorld = S.entity("forest")
    env.ThePlayer = S.player()
    env.ThePlayer.HUD = { controls = root }
    local hovered
    env.TheInput = { GetWorldEntityUnderMouse = function() return hovered end }
    env.TheSim = { GetScreenPos = function() return 500, 300 end }
    inst.entity = { IsVisible = function() return true end }
    local function net(value)
        return { current = value, value = function(self) return self.current end }
    end
    inst._pal_owner, inst._pal_followonly = net(env.ThePlayer.userid), net(false)
    inst._pal_state, inst._pal_labor = net(0), net(0)
    inst._pal_hunger, inst._pal_sanity = net(70), net(90)
    env.require("widgets/pccompanionmark").Attach(inst)
    env.TheWorld:PushEvent("playeractivated", env.ThePlayer)
    S.runTasks(inst)
    local mark = inst._pc_mark
    H.equal(#root.children, 1)
    H.equal(mark.icon, "plant")
    H.equal(mark.hint.shown, false)
    hovered, inst._pal_followonly.current = inst, true
    mark:OnUpdate()
    H.equal(mark.icon, "paw")
    H.equal(mark.hint.shown, true)
    H.equal(mark.food.string, "70%")
    inst._pal_hunger.current = 20
    mark:OnUpdate()
    H.equal(mark.icon, "ration")
    inst._pal_state.current = 1
    mark:OnUpdate()
    H.equal(mark.icon, "alert")
    inst.x = 40
    mark:OnUpdate()
    H.equal(mark.shown, false)
    inst:Remove()
    H.equal(inst._pc_mark, nil)
end)

H.test("sphere inventory uses distinct empty and loaded icons and updates its tooltip on recall", function()
    S.reset()
    local function net()
        return { set = function(self, v) self.current = v end, value = function(self) return self.current end }
    end
    local env = setmetatable({
        Asset = function() end, Prefab = function(name, fn) return fn end,
        MakeInventoryPhysics = function() end, MakeInventoryFloatable = function() end,
        net_bool = net, net_string = net,
        STRINGS = { NAMES = { PC_PAL_SPHERE = "Basic", PC_ANCIENT_SPHERE = "Advanced" } },
        CreateEntity = function()
            local inst = S.entity("pc_pal_sphere")
            local function noop() end
            function inst:AddTag(tag) self.tags[tag] = true end
            inst.entity = { AddTransform = noop, AddAnimState = noop, AddNetwork = noop, SetPristine = noop }
            inst.AnimState = { SetBank = noop, SetBuild = noop, PlayAnimation = noop, SetMultColour = noop }
            function inst:AddComponent(name)
                if name == "pal_capture" then self.components[name] = require("components/pal_capture")(self)
                elseif name == "inventoryitem" then
                    self.components[name] = { ChangeImageName = function(item, image) item.imagename = image end }
                elseif name == "complexprojectile" then
                    self.components[name] = { SetHorizontalSpeed = noop, SetGravity = noop, SetLaunchOffset = noop, SetOnHit = noop }
                else self.components[name] = {} end
            end
            return inst
        end,
    }, { __index = _G })
    local basic, advanced = setfenv(assert(loadfile("scripts/prefabs/pc_pal_sphere.lua")), env)()
    for i, create in ipairs({ basic, advanced }) do
        local sphere = create()
        local item, capture = sphere.components.inventoryitem, sphere.components.pal_capture
        local empty = i == 1 and "pc_sphere" or "pc_ancient"
        H.equal(item.atlasname, "images/pc_forge.xml")
        H.equal(item.imagename, empty)
        local stored = S.data(nil, .25)
        stored.career = require("palcraft/career_data").New("grassgekko")
        capture:SetRecord(stored)
        local image = i == 1 and "pc_bound_grassgekko" or "pc_relic_grassgekko"
        H.equal(item.imagename, image .. "_in")
        H.equal(sphere.displaynamefn(sphere):find(stored.career.nickname, 1, true) ~= nil, true)
        H.equal(sphere.displaynamefn(sphere):find("25%", 1, true) ~= nil, true)
        H.equal(sphere.components.inspectable.descriptionfn(sphere):find("正常收放免费", 1, true) ~= nil, true)
        capture:SetRecord(nil, { id = stored.career.id, shell_id = "key-1", nickname = stored.career.nickname,
            owner = stored.owner, species = stored.species })
        H.equal(item.imagename, image .. "_out")
        H.equal(sphere.displaynamefn(sphere):find(stored.career.nickname, 1, true) ~= nil, true)
        H.equal(sphere._pal_filled:value(), false)
        capture:SetRecord(nil)
        H.equal(item.imagename, empty)
        H.equal(sphere._pal_label:value(), "")
    end
end)
