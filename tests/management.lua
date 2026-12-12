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
    H.equal(snapshot.worker_limit, 3)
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
end)
