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
    function terminal:Dispatch() self.dispatched = true end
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

H.test("work signs preserve personal skills, shared ranges and access checks", function()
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
    H.equal(#snapshot.stations, 0)
    H.equal(handle("reserve").pals[1].reserve, false)
    handle("role_set", "mine")
    H.equal(workplace.role, "area")
    H.equal(#workplace.primary, 1)
    local changed = management.Handle(member, base.id, "duty_only", palid, "water")
    H.equal(changed.pals[1].duty.zone_id, workplace.id)
    H.equal(changed.pals[1].duty.role, "water")
    local cleared = handle("unassign")
    H.equal(cleared.pals[1].duty.role, "water")
    H.equal(cleared.pals[1].duty.zone_id, nil)
    handle("forest_mode")
    H.equal(workplace.forest_mode, "protect")
    H.equal(handle("assign").pals[1].duty.role, "water")
    base.workers[pet] = true
    H.equal(handle("auto_all").pals[1].duty.role, "water")
    H.equal(handle("auto_all", "", owner).pals[1].duty.mode, "auto")
    H.equal(#workplace.primary, 1)
    workplace.inst.components.pal_storage_owner = { owner = "KU_outsider" }
    handle("unassign")
    H.equal(#workplace.primary, 1)
    pet.components.pal_worker.base = S.entity("pc_dark_terminal")
    H.equal(#handle("recover").pals, 0)
    H.equal(pet.components.pal_worker.recovering, nil)
end)

H.test("one work plan preserves the old job on stale range, bad skill, or unauthorized destination", function()
    local base, owner, member, zone, pet = staffed()
    local panel = require("palcraft/management")
    local orders = require("palcraft/work_plan")
    local pal = panel.Snapshot(base, nil, owner).pals[1]
    local function assign(player, role, area, dest)
        return panel.Handle(player, base.id, "work_plan", pal.id, orders.Encode(role, pal, area, dest)).pals[1]
    end
    H.equal(assign(owner, "mine", zone).assigned, false)
    H.equal(assign(member, "plant", zone, "box").assigned, false)
    H.equal(assign(owner, "plant", zone, "missing").assigned, false)
    H.equal(assign(member, "water", zone).duty.zone_id, zone.id)
    H.equal(assign(member, "plant").duty.role, "water")
    pal = panel.Snapshot(base, nil, owner).pals[1]
    zone.destination = "box-new"
    H.equal(assign(owner, "plant", { id = zone.id, destination = "box-old" }).duty.role, "water")
    H.equal(zone.destination, "box-new")
    local result = assign(owner, "plant")
    H.equal(result.duty.zone_id, nil)
    H.equal(result.duty.role, "plant")
    H.equal(base.dispatched, true)
end)

H.test("management tab changes preserve controls on refresh and require destructive confirmation", function()
    local base, owner, _, workplace = staffed()
    local facility = S.entity("pc_farm")
    local fixed = require("components/pal_workplace")(facility)
    facility.components.pal_workplace = fixed
    fixed.base, fixed.role = base.id, "plant"
    local management = require("palcraft/management")
    local snapshot = management.Snapshot(base, nil, owner)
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
        function item:SetTooltip(text) self.tip = text end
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
        H.equal(screen.controls.btab6, nil)
        screen.controls.bsubupgrade.click()
        H.equal(screen.page, "upgrade")
        H.equal(screen.controls.bupgradeBase.pc_action, nil)
        H.equal(screen.controls.bupgradeBase.tip:find("差", 1, true) ~= nil, true)
        local saved = snapshot.pals[1].sanity
        snapshot.pals[1].sanity = 10
        tab.click()
        H.equal(screen.controls.breportTarget.pc_value, "安排休养")
        screen.controls.breportTarget.click()
        H.equal(calls[1][2], "recover")
        H.equal(calls[1][3], snapshot.pals[1].id)
        calls = {}
        snapshot.pals[1].sanity = saved
        screen.controls.bcrew1.click()
        H.equal(screen.page, "jobs")
        screen.controls.bplanProfile.click()
        H.equal(screen.page, "pals")
        screen.controls.bpalDuty.click()
        H.equal(screen.controls.bplanRole1 ~= nil, true)
        screen.controls.bplanProfile.click()
        H.equal(snapshot.pals[1].at_camp, true)
        screen.controls.bpalOrders.click()
        H.equal(calls[1][2], "open_orders")
        calls = {}
        local profile = screen.controls.profile
        screen:UpdateSnapshot(management.Snapshot(base, nil, owner))
        H.equal(screen.controls.profile, profile)
        screen.controls.btab3.click()
        H.equal(screen.page, "jobs")
        screen.snapshot.routes[1].name = "北边农田"
        screen.controls.bplanPal1.click()
        H.equal(screen.controls.bplanRole3, nil)
        screen.controls.bplanRole1.click()
        H.equal(screen.controls.bplanArea1.pc_value, "北边农田")
        screen.controls.bplanArea1.click()
        screen:UpdateSnapshot(screen.snapshot)
        screen.controls.bplanBack.click()
        H.equal(#calls, 0)
        screen.controls.bplanArea1.click()
        local field = screen.snapshot.routes[1]
        field.remote = true
        field.sources = {{ id = "field-box", name = "北林木箱", location = "东", distance = 32 }}
        screen:Render()
        screen.controls.bplanTransport.click()
        screen.controls.bplanSource1.click()
        H.equal(screen.pending.operation, "route_source")
        H.equal(screen.pending.palid, "field-box")
        screen.controls.bconfirm.click()
        H.equal(calls[1][2], "route_source")
        H.equal(screen.work_plan.transport, nil)
        field.source, screen.snapshot.message = "field-box", "已设置交接"
        screen.snapshot.pals[2] = {id="cow-1", name="大壮", species="牛", has_haul=true,
            status="待命", station="自动", carry=40, duty={mode="auto"}}
        screen:UpdateSnapshot(screen.snapshot)
        screen.controls.bcarrier1.click()
        H.equal(calls[2][2], "route_assign")
        H.equal(calls[2][3], "cow-1")
        H.equal(calls[2][4], field.id)
        H.equal(screen.work_plan.site, field.id)
        screen.snapshot.pals[2], field.source, screen.snapshot.message = nil, nil, nil
        calls = {}
        field.sources, field.remote = {}, false
        screen.snapshot.logistics.warehouses[1] = { id = "box", name = "一号箱", used = 2,
            filter_name = "全部", slots = 9 }
        screen:Render()
        screen.controls.bplanBox1.click()
        H.equal(#calls, 0)
        H.equal(screen.pending.operation, "work_plan")
        screen.controls.bcancel.click()
        screen.controls.bplanKeep.click()
        H.equal(calls[1][2], "work_plan")
        H.equal(calls[1][4], "plant::" .. workplace.id .. "::")
        calls = {}
        screen.controls.bsubadvanced.click()
        screen.controls.bopenAreas.click()
        H.equal(screen.controls.bassignSign1.pc_value, "北边农田")
        screen.controls.bassignSign1.click()
        H.equal(calls[1][2], "assign")
        H.equal(calls[1][4], workplace.id)
        calls = {}
        screen.controls.bbackToJobs.click()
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
        H.equal(calls[1][4], fixed.id)
        screen:UpdateSnapshot(management.Snapshot(base, nil, owner))
        H.equal(screen.controls.bpost1cell1, cell)
        H.equal(screen.controls.bshift.pc_action, nil)
        H.equal(screen.controls.bshift.tip:find("夜班", 1, true) ~= nil, true)
        screen.controls.bclear.click()
        H.equal(#calls, 1)
        screen.controls.bcancel.click()
        H.equal(#calls, 1)
        H.equal(screen.controls.bjobRole, nil)
        screen.controls.bclear.click()
        screen.controls.bconfirm.click()
        H.equal(calls[2][2], "clear")
        H.equal(calls[2][4], fixed.id)
        screen.controls.btab4.click()
        H.equal(screen.page, "warehouse")
        screen.controls.bsubhistory.click()
        H.equal(screen.page, "history")
        screen.controls.btab5.click()
        H.equal(screen.page, "welfare")
        H.equal(screen.controls.bpolicy13.pc_action, nil)
        H.equal(screen.controls.bpolicy13.tip:find("二级", 1, true) ~= nil, true)
        screen.controls.bsubmembers.click()
        H.equal(screen.page, "members")
        screen:Navigate("areas")
        H.equal(screen.controls.bareaSelect1 ~= nil, true)
        H.equal(screen.controls.bareaSource, nil)
        screen.snapshot.logistics.warehouses[1] = { id = "box-first", name = "农场收货箱", used = 2,
            filter_name = "全部", slots = 9, owner = owner.userid, location = "东", distance = 2 }
        screen.controls.bareaSelect3.click()
        H.equal(screen.controls.bpickArea2.pc_value, "农场收货箱")
        H.equal(screen.controls.bpickRename2.pc_action ~= nil, true)
        screen.controls.bpickArea2.click()
        H.equal(calls[3][2], "route_dest")
        H.equal(calls[3][3], "box-first")
        H.equal(calls[3][4], workplace.id)
        calls[3] = nil
        screen.snapshot.logistics.warehouses[1] = nil
        screen.snapshot.routes[1].remote = true
        screen:Render()
        H.equal(screen.controls.bareaSource.pc_action ~= nil, true)
        screen.snapshot.routes[1].remote = false
        screen.controls.bareaSelect1.click()
        screen.controls.bpickArea1.click()
        H.equal(screen.pending, nil)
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
        screen.controls.bsubrevival.click()
        H.equal(screen.page, "revival")
        H.equal(screen.controls.topEmptyTitle ~= nil, true)
        local entry = { id = "pal-lost", name = "test", species_id = "grassgekko", level = 4, tier = 1, value = 3,
            cost_text = "log x 4", missing = "log x 2", can_pay = false, state = "lost", seconds = 80, remaining = 80 }
        snapshot.revivals = { entry }
        screen:UpdateSnapshot(snapshot)
        H.equal(screen.controls.brevivalPay.pc_action, nil)
        H.equal(screen.controls.brevivalPay.tip:find("log x 2", 1, true) ~= nil, true)
        entry.can_pay, entry.missing = true, ""
        screen:UpdateSnapshot(snapshot)
        screen.controls.brevivalPay.click()
        H.equal(#calls, 4)
        H.equal(screen.pending.palid, entry.id)
        entry.cost_text = "log x 5"
        screen:UpdateSnapshot(snapshot)
        H.equal(screen.pending, nil)
        screen.controls.brevivalPay.click()
        screen.controls.bconfirm.click()
        H.equal(calls[5][2], "revive_start")
        H.equal(calls[5][3], entry.id)
        entry.state, entry.remaining, entry.can_pay = "healing", 75, false
        screen:UpdateSnapshot(snapshot)
        H.equal(screen.controls.brevivalPay.pc_action, nil)
        H.equal(screen.controls.trevivalClock.pc_value:find("15", 1, true) ~= nil, true)
        screen.received_at = GetTime() - 10
        screen.update_revival()
        H.equal(screen.controls.trevivalClock.pc_value:find("05", 1, true) ~= nil, true)
        entry.state, entry.remaining, entry.can_claim, entry.claim_reason = "ready", 0, false, "no slot"
        screen:UpdateSnapshot(snapshot)
        H.equal(screen.controls.brevivalClaim.pc_action, nil)
        H.equal(screen.controls.brevivalClaim.tip, entry.claim_reason)
        H.equal(screen.update_revival, nil)
        entry.can_claim = true
        screen:UpdateSnapshot(snapshot)
        screen.controls.brevivalClaim.click()
        H.equal(calls[6][2], "revive_claim")
        H.equal(calls[6][3], entry.id)
        H.equal(screen.controls.btab1, tab)
        H.equal(tab.killed, nil)
    end)
    Class, ThePlayer = originalClass, player
    for name, value in pairs(old_modules) do package.loaded[name] = value[1] end
    if not ok then error(err) end
end)

H.test("death and revival records in shared terminals belong to the viewer, not the camp", function()
    local base, owner, member, outsider = world()
    local terminal = base.components.pal_base_terminal
    terminal:SetMember(member.userid, true)
    local management = require("palcraft/management")
    local society = { archive = {}, revivals = {} }
    TheWorld.components.pal_society = society
    for _, player in ipairs({owner, member}) do
        local id = player.userid
        table.insert(society.archive, { owner = id, name = id, day = 1, species = "grassgekko", reason = "death" })
        local record = S.data(id)
        record.career = require("palcraft/career_data").New("grassgekko", "captured")
        record.career.id, record.career.nickname = id, id
        record.bond, record.traits = {xp = 0}, {}
        society.revivals[id] = {record = record}
    end
    H.equal(#management.Snapshot(terminal).revivals, 0)
    H.equal(#management.Snapshot(terminal).archive, 0)
    local personal = management.Snapshot(terminal, nil, owner)
    H.equal(#personal.revivals, 1)
    H.equal(personal.revivals[1].id, owner.userid)
    local guest = management.Handle(member, terminal.id, "refresh")
    H.equal(#guest.archive, 1)
    H.equal(guest.archive[1]:find(member.userid, 1, true) ~= nil, true)
    H.equal(#guest.revivals, 1)
    H.equal(guest.revivals[1].id, member.userid)
    H.equal(management.Handle(outsider, terminal.id, "revive_start", owner.userid).closed, true)
    management.Handle(member, terminal.id, "revive_start", owner.userid)
    H.equal(society.revivals[owner.userid].deadline, nil)
    management.Handle(member, terminal.id, "revive_claim", owner.userid)
    H.equal(society.revivals[owner.userid] ~= nil, true)
end)

H.test("upgrade quotes count personal inventory without leaking it to other viewers", function()
    local base, owner, member = world()
    local terminal = base.components.pal_base_terminal
    terminal:SetMember(member.userid, true)
    local management = require("palcraft/management")
    local function add(kind, size)
        local item = S.entity(kind)
        item.components.inventoryitem = {}
        item.components.stackable = { StackSize = function() return size end }
        owner.components.inventory:GiveItem(item)
    end
    add("boards", 4)
    add("cutstone", 4)
    add("goldnugget", 4)
    add("cutgrass", 4)
    local personal = management.Handle(owner, terminal.id, "refresh")
    local guest = management.Handle(member, terminal.id, "refresh")
    H.equal(personal.upgrade_quote.ready, true)
    H.equal(personal.home_quote.ready, true)
    H.equal(guest.upgrade_quote, nil)
    H.equal(guest.home_quote.ready, false)
    H.equal(management.Handle(member, terminal.id, "wood_target", "160").forestry.target, 160)
    H.equal(management.Handle(member, terminal.id, "wood_target", "999").forestry.target, 160)
end)
