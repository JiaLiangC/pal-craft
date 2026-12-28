local G = GLOBAL
local UI = G.require("palcraft/forgeui")
local tuning = G.require("palcraft/tuning")
local species = G.require("palcraft/species")
local network = G.require("palcraft/network")
local quick = G.require("palcraft/quick")
Assets = { G.Asset("ATLAS", UI.atlas), G.Asset("IMAGE", UI.texture) }
PrefabFiles = { "pc_pal_sphere", "pc_grassgekko", "pc_pals", "pc_structures", "pc_pal_vein", "pc_supplies",
    "pc_pal_gear", "pc_pal_archive", "pc_sphere_bag", "pc_garden_flowers", "pc_fx_myth", "pc_camp_fx" }
for _, path in ipairs(G.require("palcraft/fx_assets")) do Assets[#Assets + 1] = G.Asset("ANIM", path) end
for _, path in ipairs(G.require("palcraft/ui_myth_assets")) do Assets[#Assets + 1] = G.Asset(path:sub(-4) == ".xml" and "ATLAS" or "IMAGE", path) end
for _, path in ipairs(G.require("palcraft/sig_assets")) do Assets[#Assets + 1] = G.Asset("ANIM", path) end
-- The journal can preview an animal before its first instance is spawned.
for _, name in ipairs(G.require("palcraft/motion_assets").All()) do
    Assets[#Assets + 1] = G.Asset("ANIM", "anim/" .. name .. ".zip")
end
tuning.CAPTURE_BASE = GetModConfigData("capture_base") or tuning.CAPTURE_BASE
tuning.COMPANION_LIMIT = GetModConfigData("companion_limit") or tuning.COMPANION_LIMIT
tuning.BASE_RADIUS = GetModConfigData("base_radius") or tuning.BASE_RADIUS
G.require("palcraft/strings").Install(G.STRINGS)
G.require("palcraft/sphere_icons").Install(env)
G.require("palcraft/containers").Install()
network.Install(env)
G.require("palcraft/bond_install").Install(env)
G.require("palcraft/sphere_bag").Install(env)
quick.Install(env)
G.require("palcraft/archive_install").Install(env)
G.require("palcraft/field_order").Install(env)
G.require("palcraft/guidance").Install(env)
G.require("palcraft/recall").Install(env)
G.require("palcraft/activity_log").Install(env)
G.require("palcraft/camp_hooks").Install(env)
G.require("palcraft/wall_repair").Install(env)

local actions = {}
local function action(id, label, callback, right, distance, priority)
    local a = AddAction(id, label, callback)
    a.rmb, a.distance, a.priority, a.mount_valid = right, distance or 3, priority or 5, false
    actions[#actions + 1] = a
    return a
end
local capture = action("PAL_CAPTURE", "投球捕捉", function(act)
    local c = act.invobject and act.invobject.components.pal_capture
    if not c then return false end
    if act.target and act.target:HasTag("pal_stray") then
        return G.require("palcraft/pal_world_loop").AdoptStray(act.target, act.doer, act.invobject)
    end
    return c:Throw(act.doer, act.target)
end, false, tuning.THROW_RANGE, 10)
capture.strfn = function(act) return act.target and act.target:HasTag("pal_companion") and "RECALL" or "GENERIC" end
local release = action("PAL_RELEASE", "放出伙伴", function(act)
    local c = act.invobject and act.invobject.components.pal_capture
    return c and c:Release(act.doer) or false
end, true)
release.strfn = function(act) return act.invobject._pal_bound:value() ~= "" and "RECALL" or "GENERIC" end
AddComponentAction("USEITEM", "pal_capture", function(inst, doer, target, available, right)
    if not right and not inst._pal_filled:value() and not inst._pal_inflight:value()
        and not doer:HasTag("playerghost") and (species.FromWild(target.prefab, target) or target:HasTag("pal_companion") or target:HasTag("pal_stray")) then
        available[#available + 1] = capture
    end
end)
AddComponentAction("INVENTORY", "pal_capture", function(inst, doer, available, right)
    if right and not inst._pal_inflight:value() and not doer:HasTag("playerghost")
        and (inst._pal_filled:value() or inst._pal_bound:value() ~= "") then available[#available + 1] = release end
end)
local interact = action("PAL_INTERACT", "交给伙伴", function(act)
    return quick.HeldInteract(act.doer, act.target, act.invobject)
end, false, 6, 12)
AddComponentAction("USEITEM", "inventoryitem", function(inst, doer, target, available, right)
    if right or doer:HasTag("playerghost") or not target then return end
    if target:HasTag("pal_stray") and inst:HasTag("preparedfood") then available[#available + 1] = interact return end
    if not target:HasTag("pal_companion") or target._pal_owner:value() ~= doer.userid or inst:HasTag("pal_sphere") then return end
    local catalyst = ({ redgem = true, bluegem = true, purplegem = true, royal_jelly = true, gears = true, marble = true,
        moonrocknugget = true, horrorfuel = true, purebrilliance = true, dreadstone = true, voidcloth = true, moonglass_charged = true })[inst.prefab]
    if inst:HasTag("pal_gear") or inst:HasTag("pal_skillbook") or inst:HasTag("pal_skill_book") or catalyst
        or G.require("palcraft/ecology").CanMaterial(target.pal_species.id, inst.prefab) then available[#available + 1] = interact end
end)
AddComponentAction("USEITEM", "edible", function(_, doer, target, available, right)
    if not right and target:HasTag("pal_companion") and target._pal_owner:value() == doer.userid then
        for _, a in ipairs(available) do if a == interact then return end end
        available[#available + 1] = interact
    end
end)
local command = action("PAL_COMMAND", "伙伴指令", function(act) return quick.Open(act.doer, act.target) end, true, 6, 2)
AddComponentAction("SCENE", "pal_garden_plant", function(inst, _, available, right)
    if not right and not inst:HasTag("fire") and not inst:HasTag("intense") then
        available[#available + 1] = G.ACTIONS.PICK
    end
end)
AddComponentAction("SCENE", "pal_companion", function(inst, doer, available, right)
    local inv = doer.replica.inventory
    if right and inst._pal_owner:value() == doer.userid and not (inv and inv:GetActiveItem()) then available[#available + 1] = command end
end)
local manage = action("PAL_WORK_MODE", "查看营地", function(act)
    return G.require("palcraft/management").Open(act.doer, act.target)
end, true)
AddComponentAction("SCENE", "pal_base_terminal", function(_, _, available, right) if right then available[#available + 1] = manage end end)
local breed = action("PAL_BREED", "开始孵化", function(act) return act.target.components.pal_nursery:Begin(act.doer) end, true)
AddComponentAction("SCENE", "pal_nursery", function(inst, _, available, right)
    if right and inst._pal_ready:value() then available[#available + 1] = breed end
end)
actions[#actions + 1] = G.require("palcraft/place_names").RegisterAction(env)
for _, graph in ipairs({ "wilson", "wilson_client" }) do
    for _, a in ipairs(actions) do AddStategraphActionHandler(graph, G.ActionHandler(a, "doshortaction")) end
end
AddPrefabPostInit("world", function(inst)
    if inst.ismastersim and not inst.components.pal_society then inst:AddComponent("pal_society") end
end)
-- Vanilla accepts only smalloceancreature. Pond catches need a slot on both peers.
local fishbin = G.require("containers").params.fish_box
local vanillaFishTest = fishbin.itemtestfn
fishbin.itemtestfn = function(container, item, slot)
    return G.require("palcraft/logistics").IsLiveFish(item)
        and (vanillaFishTest(container, item, slot) or not item:HasTag("smalloceancreature"))
end
for _, name in ipairs({ "treasurechest", "dragonflychest", "icebox", "saltbox", "fish_box", "cookpot", "pc_pal_supply_crate" }) do
    AddPrefabPostInit(name, function(inst)
        inst._pc_authorized = G.net_bool(inst.GUID, "pc_warehouse.authorized", "pc_warehouse_dirty")
        inst._pc_base = G.net_string(inst.GUID, "pc_warehouse.base", "pc_warehouse_dirty")
        if G.TheWorld.ismastersim and not inst.components.pal_storage_owner then inst:AddComponent("pal_storage_owner") end
        if G.TheWorld.ismastersim then
            inst.SyncPalWarehouse = function(item)
                local storage = item.components.pal_storage_owner
                local base = G.require("palcraft/access").BaseFor(item, storage.owner)
                item._pc_authorized:set(base ~= nil and storage.auto == true)
                item._pc_base:set(base and base.components.pal_base_terminal.id or "")
            end
            inst:ListenForEvent("onbuilt", inst.SyncPalWarehouse)
            inst:DoPeriodicTask(5, inst.SyncPalWarehouse)
        end
    end)
end
for _, prefab in ipairs({ "pc_pal_workpost", "pc_pal_supply_crate", "treasurechest", "dragonflychest", "fish_box" }) do
    AddPrefabPostInit(prefab, G.require("palcraft/place_names").Install)
end
for name, role in pairs({ cookpot = "kindle", icebox = "cool", saltbox = "cool" }) do
    local station_role = role
    AddPrefabPostInit(name, function(inst)
        if not G.TheWorld.ismastersim then return end
        if not inst.components.pal_workplace then inst:AddComponent("pal_workplace") end
        inst.components.pal_workplace.role = station_role
    end)
end
local management = G.require("palcraft/management")
management.Open = function(player, inst)
    local base = inst and inst.components.pal_base_terminal
    if not base or not management.Authorize(player, base.id) then return false end
    base:Scan()
    return network.Reply(player, { version = 4, request_id = 0, ok = true, open = "management", snapshot = management.Snapshot(base, nil, player) })
end
