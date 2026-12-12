local H = require("harness")
local S = require("support")
local data = require("palcraft/bond_data")
local record = require("palcraft/record")
local calendar = require("palcraft/calendar")

local function gear(id)
    local item = S.entity(id)
    item.components.inventoryitem = { GetGrandOwner = function(self) return self.owner end }
    return item
end

local function pair()
    S.reset()
    local owner, pet = S.player(), S.pet()
    AllPlayers = { owner }
    local c = pet.components
    c.pal_companion:ApplyRecord(S.data())
    c.pal_sanity = { hunger = 100, sanity = 100, IsShadow = function() return false end, CanAct = function() return true end }
    c.pal_upkeep = { data = {}, IsOnStrike = function() return false end, OnSave = function() return nil end }
    c.locomotor = { SetExternalSpeedMultiplier = function(self, _, _, speed) self.speed = speed end,
        RemoveExternalSpeedMultiplier = function(self) self.speed = nil end }
    local function net() return { set = function(self, value) self.current = value end } end
    pet._pal_charm, pet._pal_tool, pet._pal_level = net(), net(), net()
    c.pal_bond = require("components/pal_bond")(pet)
    local dropped = {}
    SpawnPrefab = function(id)
        local result = gear(id)
        dropped[#dropped + 1] = result
        return result
    end
    return owner, pet, c.pal_bond, dropped
end

H.test("legacy spheres gain a clean bond and unknown gear cannot be materialized", function()
    local data = record.Validate(S.data())
    H.equal(data.bond.trust, 25)
    H.equal(data.bond.xp, 0)
    for _, invalid in ipairs({ { "tool", "pc_copper_bell" }, { "tool", "goldnugget" },
        { "charm", "pc_work_gear" }, { "xp", math.huge }, { "trust", 101 }, { "version", 2 } }) do
        local bad = record.Validate(S.data())
        bad.bond[invalid[1]] = invalid[2]
        H.equal(record.Validate(bad), nil)
    end
end)

H.test("equipment consumes only the owner's exact item and only an occupied slot can refund once", function()
    local owner, pet, bond, dropped = pair()
    local tool, other = gear("pc_travel_gear"), gear("pc_work_gear")
    owner.components.inventory:GiveItem(tool)
    owner.components.inventory:GiveItem(other)
    H.equal(bond:Equip(S.player("KU_other"), tool.prefab), false)
    H.equal(bond:Equip(owner, "rocks"), false)
    H.equal(bond:Equip(owner, tool.prefab), true)
    H.equal(tool:IsValid(), false)
    H.near(pet.components.locomotor.speed, 1.1)
    H.equal(bond:Equip(owner, other.prefab), false)
    H.equal(other:IsValid(), true)
    H.equal(bond:Unequip(S.player("KU_other"), tool.prefab), false)
    H.equal(bond:Unequip(owner, other.prefab), false)
    H.equal(#dropped, 0)
    H.equal(bond:Unequip(owner, tool.prefab), true)
    H.equal(dropped[1].components.inventoryitem.owner, owner)
    H.equal(pet.components.locomotor.speed, nil)
    H.equal(bond:Unequip(owner, tool.prefab), false)
    H.equal(#dropped, 1)
    H.equal(bond:Equip(owner, other.prefab), true)
    owner.x, owner.z = 7, 15
    owner.components.inventory.full = true
    H.equal(bond:Unequip(owner, other.prefab), true)
    H.equal(dropped[2].x, owner.x)
    H.equal(dropped[2].z, owner.z)
end)

H.test("growth and trust use productive time, nearby following and actual meals with bounded effects", function()
    local owner, pet, bond = pair()
    pet.components.pal_career = { Emote = function() end }
    pet.components.pal_worker.followonly = true
    bond:Tick(calendar.ToSeconds(1))
    H.equal(bond.data.xp, 25)
    H.equal(bond.data.trust, 30)
    owner.x = 30
    bond:Tick(calendar.ToSeconds(1))
    H.equal(bond.data.xp, 25)
    pet.components.pal_worker.working = true
    bond:Tick(calendar.ToSeconds(1))
    H.equal(data.Level(bond.data.xp), 2)
    H.near(bond:WorkMultiplier(), 1.02)
    bond.data.charm = "pc_copper_bell"
    bond:OnMeal(true)
    H.equal(bond.data.trust, 35)
    pet.components.pal_sanity.hunger = 20
    bond:Tick(calendar.ToSeconds(1))
    H.equal(bond.data.trust, 25)
    owner.x, pet.components.pal_sanity.hunger = 0, 100
    bond:Tick(calendar.ToSeconds(25))
    H.equal(data.Level(bond.data.xp), 10)
    H.equal(bond.data.trust, 100)
    bond.data.tool, bond.data.charm = "pc_work_gear", "pc_shadow_medal"
    H.near(bond:WorkMultiplier(), 1.26)
    H.near(bond:StrainMultiplier(), .765)
end)

H.test("sealed gear survives record and world reload, rolls back failed refund and drops once on loss", function()
    local owner, pet, bond = pair()
    bond:OnLoad({ version = 1, xp = 473, trust = 84, tool = "pc_travel_gear", charm = "pc_copper_bell" })
    local sphere = pet.components.pal_companion:GetRecord()
    bond.data.trust = 1
    H.equal(sphere.bond.trust, 84)
    local player, restored, saved, dropped = pair()
    saved:OnLoad(record.Validate(sphere).bond)
    H.equal(saved:OnSave().xp, 473)
    H.equal(restored._pal_tool.current, "pc_travel_gear")
    H.equal(restored._pal_level.current, 5)
    local spawn = SpawnPrefab
    SpawnPrefab = function() return nil end
    H.equal(saved:Unequip(player, "pc_copper_bell"), false)
    H.equal(saved.data.charm, "pc_copper_bell")
    SpawnPrefab = spawn
    saved:DropAll()
    saved:DropAll()
    H.equal(#dropped, 2)
    H.equal(dropped[1].prefab, "pc_travel_gear")
    H.equal(dropped[2].prefab, "pc_copper_bell")
    H.equal(saved:OnSave().charm, nil)
    H.equal(saved:OnSave().tool, nil)
end)
