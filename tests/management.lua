local H = require("harness")
local S = require("support")

local function world()
    S.reset()
    for _, name in ipairs({ "palcraft/management", "components/pal_base_terminal", "components/pal_workplace" }) do
        package.loaded[name] = nil
    end
    STRINGS = { NAMES = {} }
    local owner, member, outsider = S.player("KU_owner"), S.player("KU_member"), S.player("KU_outsider")
    AllPlayers = { owner, member, outsider }
    local base = S.entity("pc_dark_terminal")
    base._pal_mode = { set = function() end }
    base.components.pal_base_terminal = require("components/pal_base_terminal")(base)
    base.components.pal_base_terminal.owner = owner.userid
    return base, owner, member, outsider
end

H.test("private bases require explicit authorization and keep distant supplies separate", function()
    local base, owner, member, outsider = world()
    local access = require("palcraft/access")
    local terminal = base.components.pal_base_terminal
    H.equal(access.CanUse(base, member.userid), false)
    H.equal(access.CanUse(terminal, owner.userid), true)
    H.equal(terminal:SetMember(member.userid, true), true)
    H.equal(access.CanUse(base, member.userid), true)
    local first, second = S.entity("pc_pal_supply_crate"), S.entity("pc_pal_supply_crate")
    first.components.pal_supply = { owner = owner.userid }
    second.components.pal_supply = { owner = member.userid }
    H.equal(access.CanShare(first, second), true)
    second.x = terminal.radius + 1
    H.equal(access.CanShare(first, second), false)
    H.equal(access.BaseFor(second, member.userid), nil)
    H.equal(access.CanUse(base, outsider.userid), false)
    terminal:SetMember(member.userid, false)
    H.equal(access.CanUse(base, member.userid), false)
end)

H.test("management permits local members but only owners can grant access", function()
    local base, owner, member, outsider = world()
    local management = require("palcraft/management")
    local terminal = base.components.pal_base_terminal
    H.equal(management.Authorize(member, terminal.id), nil)
    local snapshot = management.Handle(owner, terminal.id, "member", member.userid, "")
    H.equal(terminal.members[member.userid], true)
    H.equal(snapshot.level, 1)
    H.equal(snapshot.worker_limit, 4)
    H.equal(snapshot.follower_limit, 1)
    H.equal(management.Authorize(member, terminal.id), terminal)
    management.Handle(member, terminal.id, "member", outsider.userid, "")
    H.equal(terminal.members[outsider.userid], nil)
    outsider.x = 13
    management.Handle(owner, terminal.id, "member", outsider.userid, "")
    H.equal(terminal.members[outsider.userid], nil)
    member.x = 13
    H.equal(management.Authorize(member, terminal.id), nil)
    management.Handle(owner, terminal.id, "member", member.userid, "")
    H.equal(terminal.members[member.userid], nil)
end)

H.test("new storage ownership survives saves without claiming unowned legacy chests", function()
    S.reset()
    local create = require("components/pal_storage_owner")
    local chest = S.entity("treasurechest")
    chest.components.pal_storage_owner = create(chest)
    H.equal(require("palcraft/access").Owner(chest), nil)
    chest:PushEvent("onbuilt", { builder = S.player() })
    local saved = chest.components.pal_storage_owner:OnSave()
    local restored = S.entity("treasurechest")
    restored.components.pal_storage_owner = create(restored)
    restored.components.pal_storage_owner:OnLoad(saved)
    H.equal(require("palcraft/access").Owner(restored), "KU_test")
end)

H.test("workshop targets require a local authorized base and remain bounded", function()
    local base, owner, member, outsider = world()
    package.loaded["components/pal_autosupply"] = nil
    local workshop = S.entity("pc_pal_workshop")
    workshop.components.pal_supply = { owner = owner.userid }
    workshop.components.container = { slots = {} }
    workshop.components.pal_autosupply = require("components/pal_autosupply")(workshop)
    require("palcraft/registry").AddSupply(workshop)
    local component = workshop.components.pal_autosupply
    local management = require("palcraft/management")
    local id = base.components.pal_base_terminal.id
    local target = component:Targets().pc_pal_ration
    H.equal(management.Handle(outsider, id, "supply_target", "ration", tostring(workshop.GUID)).closed, true)
    H.equal(component:Targets().pc_pal_ration, target)
    base.components.pal_base_terminal:SetMember(member.userid, true)
    management.Handle(member, id, "supply_target", "ration", tostring(workshop.GUID))
    H.equal(component:Targets().pc_pal_ration, target + 4)
    local function adjust(op)
        return management.Handle(member, id, op, "ration", tostring(workshop.GUID)).workshops[1]
    end
    H.equal(adjust("supply_less").targets.pc_pal_ration, target)
    H.equal(adjust("supply_pause").enabled, false)
    H.equal(adjust("supply_pause").enabled, true)
    component:SetTarget("pc_pal_ration", 40)
    H.equal(adjust("supply_more").targets.pc_pal_ration, 40)
    component:SetTarget("pc_pal_ration", 0)
    H.equal(adjust("supply_less").targets.pc_pal_ration, 0)
    for _ = 1, 20 do management.Handle(owner, id, "supply_target", "ration", tostring(workshop.GUID)) end
    H.equal(component:Targets().pc_pal_ration <= 40, true)
    target = component:Targets().pc_pal_ration
    workshop.x = 200
    management.Handle(owner, id, "supply_target", "ration", tostring(workshop.GUID))
    H.equal(component:Targets().pc_pal_ration, target)
end)

H.test("members cannot silently change the owner controlled work regime", function()
    local base, owner, member = world()
    local terminal = base.components.pal_base_terminal
    terminal:SetMember(member.userid, true)
    local management = require("palcraft/management")
    local before = terminal.mode
    management.Handle(member, terminal.id, "mode", "", "")
    H.equal(terminal.mode, before)
    management.Handle(owner, terminal.id, "mode", "", "")
    H.equal(terminal.mode ~= before, true)
    H.equal(terminal.mode ~= 3, true)
    management.Handle(owner, terminal.id, "policy", "mode", "3")
    H.equal(terminal.mode ~= 3, true)
    terminal.level = 2
    management.Handle(member, terminal.id, "policy", "mode", "3")
    H.equal(terminal.mode ~= 3, true)
    management.Handle(owner, terminal.id, "policy", "mode", "3")
    H.equal(terminal.mode, 3)
    management.Handle(member, terminal.id, "policy", "rest", "1")
    H.equal(terminal.rest_policy, 1)
    management.Handle(member, terminal.id, "policy", "rest", "7")
    H.equal(terminal.rest_policy, 1)
end)

local function staffed()
    local base, owner, member = world()
    local terminal = base.components.pal_base_terminal
    terminal:SetMember(member.userid, true)
    local post = S.entity("pc_pal_workpost")
    local workplace = require("components/pal_workplace")(post)
    post.components.pal_workplace = workplace
    workplace.base, workplace.configurable = terminal.id, true
    local pet = S.pet()
    local components = pet.components
    components.pal_companion.owner = owner.userid
    components.pal_genetics = require("components/pal_genetics")(pet)
    components.pal_sanity = require("components/pal_sanity")(pet)
    package.loaded["components/pal_career"] = nil
    components.pal_career = require("components/pal_career")(pet)
    local profile = components.pal_career.profile
    profile.xp.plant, profile.xp.water = 480, 1440
    return terminal, owner, member, workplace, pet
end

H.test("the duty matrix checks assignment, primary proficiency, permissions and role changes", function()
    local base, owner, member, workplace, pet = staffed()
    local management = require("palcraft/management")
    local palid = pet.components.pal_career.profile.id
    local function handle(op, value, player)
        return management.Handle(player or member, base.id, op, value or palid, workplace.id)
    end
    local snapshot = handle("assign")
    H.equal(snapshot.pals[1].station_id, workplace.id)
    H.equal(snapshot.pals[1].reserve, false)
    H.equal(snapshot.pals[1].title, "熟手·播种")
    H.equal(snapshot.pals[1].skill_days.water, 3)
    H.equal(snapshot.pals[1].species_id, "grassgekko")
    H.equal(handle("reserve").pals[1].reserve, true)
    handle("auto_all")
    H.equal(#workplace.reserve, 1)
    handle("priority_set", "3")
    H.equal(workplace.priority, 3)
    handle("priority_set", "99")
    H.equal(workplace.priority, 3)
    handle("role_set", "home")
    H.equal(workplace.role, "plant")
    H.equal(#workplace.reserve, 1)
    handle("role_set", "mine")
    H.equal(workplace.role, "mine")
    H.equal(#workplace.reserve, 0)
    handle("assign")
    H.equal(#workplace.primary, 0)
    handle("role_set", "water")
    handle("assign")
    H.equal(#workplace.primary, 1)
    handle("auto_all", "", owner)
    H.equal(#workplace.primary, 0)
    workplace.inst.components.pal_storage_owner = { owner = "KU_outsider" }
    H.equal(#handle("role_set", "plant").stations, 0)
    H.equal(workplace.role, "water")
    pet.components.pal_worker.base = S.entity("pc_dark_terminal")
    H.equal(#handle("recover").pals, 0)
    H.equal(pet.components.pal_worker.recovering, nil)
end)

H.test("management tab changes preserve controls on refresh and require destructive confirmation", function()
    local base, owner, _, workplace = staffed()
    local management = require("palcraft/management")
    local snapshot = management.Snapshot(base)
    local calls, old_modules = {}, {}
    local function widget()
        local item = {}
        for _, method in ipairs({ "SetSize", "SetTint", "SetPosition", "SetHAnchor", "SetVAnchor", "SetScaleMode",
            "SetClickable", "SetRegionSize", "SetColour", "EnableWordWrap", "SetImageNormalColour", "SetImageFocusColour",
            "SetImageDisabledColour", "SetTooltip", "SetTexture", "SetString", "ForceImageSize", "SetSpecies", "SetPal" }) do
            item[method] = function() end
        end
        function item:AddChild(child) return child end
        function item:Kill() self.killed = true end
        function item:Disable() self.disabled = true end
        function item:Enable() self.disabled = false end
        function item:IsDisabledState() return self.disabled end
        function item:SetOnClick(fn) self.click = fn end
        return item
    end
    local originalClass, player = Class, ThePlayer
    local function substitute(name, value)
        old_modules[name] = { package.loaded[name] }
        package.loaded[name] = value
    end
    local ok, err = pcall(function()
        for _, name in ipairs({ "image", "widget", "imagebutton", "text", "pcportrait", "pccompanionprofile" }) do
            substitute("widgets/" .. name, widget)
        end
        substitute("widgets/screen", { _ctor = function() end })
        substitute("palcraft/network", { Send = function(...) calls[#calls + 1] = { ... } end })
        ThePlayer = owner
        Class = function(_, constructor)
            local class = {}
            return setmetatable(class, { __call = function(_, ...)
                local obj = setmetatable(widget(), { __index = class })
                constructor(obj, ...)
                return obj
            end })
        end
        local screen = dofile("scripts/screens/palmanagementscreen.lua")(snapshot)
        local tab = screen.controls.btab1
        screen.controls.bcrew1.click()
        H.equal(screen.page, "pals")
        local profile = screen.controls.profile
        screen:UpdateSnapshot(management.Snapshot(base))
        H.equal(screen.controls.profile, profile)
        screen.controls.btab3.click()
        H.equal(screen.page, "jobs")
        H.equal(screen.controls.bdutyRole1.disabled == true, false)
        H.equal(screen.controls.bdutyRole8, nil)
        screen.controls.bdutyPrefer1.click()
        H.equal(calls[1][2], "duty_prefer")
        H.equal(calls[1][4], "plant")
        calls = {}
        screen.controls.bjobView.click()
        local cell = screen.controls.bpost1cell1
        cell.click()
        H.equal(calls[1][2], "assign")
        H.equal(calls[1][3], snapshot.pals[1].id)
        H.equal(calls[1][4], workplace.id)
        screen:UpdateSnapshot(management.Snapshot(base))
        H.equal(screen.controls.bpost1cell1, cell)
        screen.controls.bclear.click()
        H.equal(#calls, 1)
        screen.controls.bcancel.click()
        H.equal(#calls, 1)
        screen.controls.bjobRole.click()
        screen.controls.brole2.click()
        H.equal(#calls, 1)
        screen.controls.bconfirm.click()
        H.equal(calls[2][2], "role_set")
        H.equal(calls[2][3], "harvest")
        for i = 4, 6 do screen.controls["btab" .. i].click() end
        H.equal(screen.page, "members")
        screen:Navigate("areas")
        H.equal(screen.controls.bareaSelect1 ~= nil, true)
        H.equal(screen.controls.bareaSource, nil)
        screen.snapshot.stations[1].remote = true
        screen:Render()
        H.equal(screen.controls.bareaSource.pc_action ~= nil, true)
        screen.snapshot.stations[1].remote = false
        screen.controls.bareaSelect1.click()
        screen.controls.bpickArea1.click()
        H.equal(screen.pending.operation, "assign")
        screen.controls.bconfirm.click()
        H.equal(calls[3][2], "assign")
        H.equal(calls[3][4], workplace.id)
        screen:Navigate("warehouse")
        H.equal(screen.controls.topEmptyTitle ~= nil, true)
        screen:Navigate("history")
        H.equal(screen.controls.topEmptyTitle ~= nil, true)
        screen:Navigate("battle")
        screen.controls.bbattlePolicy4.click()
        H.equal(#calls, 3)
        screen.controls.bconfirm.click()
        H.equal(calls[4][2], "readiness_set")
        H.equal(calls[4][3], "full")
        screen:Navigate("locator")
        H.equal(screen.locator_page, 1)
        H.equal(screen.controls.tfindEmpty ~= nil, true)
        H.equal(screen.controls.btab1, tab)
        H.equal(tab.killed, nil)
    end)
    Class, ThePlayer = originalClass, player
    for name, value in pairs(old_modules) do package.loaded[name] = value[1] end
    if not ok then error(err) end
end)
