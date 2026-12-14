local G = GLOBAL
local UI = G.require("palcraft/forgeui")
Assets = { G.Asset("ATLAS", UI.atlas), G.Asset("IMAGE", "images/pc_forge.tex") }
G.require("palcraft/sphere_icons").Install(env)
for _, key in ipairs({ "sphere", "ancient", "sphere_full", "ancient_full", "ration", "toolkit", "spiritfeed" }) do
    RegisterInventoryItemAtlas(UI.atlas, UI.tex(key))
end
local tuning = G.require("palcraft/tuning")
local strings = G.require("palcraft/strings")
local species = G.require("palcraft/species")
strings.Install(G.STRINGS)
G.require("palcraft/containers").Install()

tuning.CAPTURE_BASE = GetModConfigData("capture_base") or tuning.CAPTURE_BASE
tuning.COMPANION_LIMIT = GetModConfigData("companion_limit") or tuning.COMPANION_LIMIT
tuning.BASE_RADIUS = GetModConfigData("base_radius") or tuning.BASE_RADIUS

PrefabFiles = { "pc_pal_sphere", "pc_grassgekko", "pc_pals", "pc_structures", "pc_pal_vein", "pc_supplies",
    "pc_pal_gear", "pc_pal_archive", "pc_sphere_bag" }
G.require("palcraft/bond_install").Install(env)
G.require("palcraft/sphere_bag").Install(env)

AddRecipe2("pc_pal_sphere", {
    Ingredient("rope", 2),
    Ingredient("nightmarefuel", 1),
    Ingredient("cutgrass", 4),
}, G.TECH.SCIENCE_ONE, {
    atlas = UI.atlas,
    image = UI.tex("sphere"),
}, { "MAGIC", "TOOLS" })

AddRecipe2("pc_ancient_sphere", {
    Ingredient("goldnugget", 4), Ingredient("nightmarefuel", 2), Ingredient("silk", 2), Ingredient("rope", 2),
}, G.TECH.SCIENCE_TWO, { atlas = UI.atlas, image = UI.tex("ancient") }, { "MAGIC" })

AddRecipe2("pc_pal_ration", { Ingredient("berries", 3), Ingredient("seeds", 3) }, G.TECH.SCIENCE_ONE,
    { numtogive = 4, atlas = UI.atlas, image = UI.tex("ration") }, { "FOOD" })
AddRecipe2("pc_pal_toolkit", { Ingredient("rocks", 2), Ingredient("twigs", 2), Ingredient("flint", 1) }, G.TECH.SCIENCE_ONE,
    { numtogive = 2, atlas = UI.atlas, image = UI.tex("toolkit") }, { "TOOLS" })
AddRecipe2("pc_pal_spiritfeed", { Ingredient("nightmarefuel", 1), Ingredient("petals", 4), Ingredient("berries", 2) }, G.TECH.SCIENCE_TWO,
    { numtogive = 2, atlas = UI.atlas, image = UI.tex("spiritfeed") }, { "MAGIC" })

local buildings = {
    { "pc_dark_terminal", G.TECH.SCIENCE_ONE, { { "boards", 2 }, { "cutstone", 2 }, { "nightmarefuel", 1 } } },
    { "pc_pal_feeder", G.TECH.SCIENCE_ONE, { { "boards", 2 }, { "rope", 2 } } },
    { "pc_pal_bed", G.TECH.SCIENCE_ONE, { { "boards", 2 }, { "cutgrass", 10 } } },
    { "pc_shadow_spa", G.TECH.MAGIC_THREE, { { "cutstone", 6 }, { "nightmarefuel", 10 }, { "purplegem", 1 } } },
    { "pc_flesh_nursery", G.TECH.SCIENCE_TWO, { { "boards", 4 }, { "cutstone", 4 }, { "honey", 6 } } },
    { "pc_pal_furnace", G.TECH.SCIENCE_TWO, { { "cutstone", 6 }, { "goldnugget", 4 }, { "charcoal", 6 } } },
    { "pc_pal_storage", G.TECH.SCIENCE_ONE, { { "boards", 3 } } },
    { "pc_pal_workpost", G.TECH.SCIENCE_ONE, { { "boards", 2 }, { "papyrus", 1 } } },
    { "pc_pal_supply_crate", G.TECH.SCIENCE_ONE, { { "boards", 3 }, { "rope", 1 } } },
    { "pc_pal_workshop", G.TECH.SCIENCE_ONE, { { "boards", 3 }, { "cutstone", 2 }, { "rope", 1 } } },
    { "pc_pal_vein", G.TECH.ANCIENT_FOUR, { { "goldnugget", 12 }, { "moonrocknugget", 6 }, { "rocks", 20 } } },
}
local building_icons = {
    pc_dark_terminal = "terminal", pc_pal_feeder = "feeder", pc_pal_bed = "bed",
    pc_shadow_spa = "spa", pc_flesh_nursery = "nursery", pc_pal_furnace = "smelt",
    pc_pal_storage = "storage", pc_pal_workpost = "workpost", pc_pal_supply_crate = "supply",
    pc_pal_workshop = "workshop", pc_pal_vein = "vein",
}
for _, entry in ipairs(buildings) do
    local ingredients = {}
    for _, ingredient in ipairs(entry[3]) do ingredients[#ingredients + 1] = Ingredient(ingredient[1], ingredient[2]) end
    AddRecipe2(entry[1], ingredients, entry[2], {
        placer = entry[1] .. "_placer", atlas = UI.atlas, image = UI.tex(building_icons[entry[1]]),
        nounlock = entry[2] == G.TECH.ANCIENT_FOUR,
    }, { "STRUCTURES", "MAGIC" })
end

local capture = AddAction("PAL_CAPTURE", "投掷捕捉", function(act)
    local component = act.invobject ~= nil and act.invobject.components.pal_capture or nil
    if component == nil then
        return false
    end
    return component:Throw(act.doer, act.target)
end)
capture.rmb = true
capture.distance = tuning.THROW_RANGE
capture.priority = 10
capture.mount_valid = false
capture.strfn = function(act)
    return act.target ~= nil and act.target:HasTag("pal_companion") and act.target._pal_labor:value() ~= 3 and "RECALL" or "GENERIC"
end

local release = AddAction("PAL_RELEASE", "释放伙伴", function(act)
    local component = act.invobject ~= nil and act.invobject.components.pal_capture or nil
    if component == nil then
        return false
    end
    return component:Release(act.doer)
end)
release.rmb = true
release.mount_valid = false
release.strfn = function(act)
    local ball = act.invobject
    return ball and ball._pal_bound and ball._pal_bound:value() ~= "" and "RECALL" or "GENERIC"
end

AddComponentAction("USEITEM", "pal_capture", function(inst, doer, target, actions, right)
    if right and not inst._pal_filled:value() and not inst._pal_inflight:value()
        and (not inst._pal_bound or inst._pal_bound:value() == ""
            or target._pal_identity and target._pal_identity:value() == inst._pal_bound:value())
        and not doer:HasTag("playerghost")
        and (species.FromWild(target.prefab) ~= nil or target:HasTag("pal_companion")) then
        actions[#actions + 1] = capture
    end
end)

local feed = AddAction("PAL_FEED", "投喂伙伴", function(act)
    local pet, food = act.target, act.invobject
    if pet == nil or food == nil or pet.components.pal_companion == nil
        or pet.components.pal_companion.owner ~= act.doer.userid or food.components.inventoryitem == nil
        or food.components.inventoryitem:GetGrandOwner() ~= act.doer then return false end
    return pet.components.pal_sanity:Feed(food, act.doer, true)
end)
feed.rmb, feed.distance, feed.priority = true, 3, 5
AddComponentAction("USEITEM", "edible", function(_, doer, target, actions, right)
    if right and target:HasTag("pal_companion") and target._pal_owner:value() == doer.userid
        and target._pal_state:value() ~= 2 then actions[#actions + 1] = feed end
end)
AddComponentAction("USEITEM", "inventoryitem", function(inst, doer, target, actions, right)
    if right and target:HasTag("pal_companion") and target._pal_owner:value() == doer.userid
        and target._pal_state:value() ~= 2 and G.require("palcraft/ecology").CanMaterial(target.pal_species.id, inst.prefab) then
        for _, action in ipairs(actions) do if action == feed then return end end
        actions[#actions + 1] = feed
    end
end)

local mode = AddAction("PAL_WORK_MODE", "切换工作制度", function(act)
    return act.target ~= nil and act.target.components.pal_base_terminal ~= nil
        and G.require("palcraft/management").Open(act.doer, act.target)
end)
mode.rmb, mode.distance, mode.priority = true, 3, 5
AddComponentAction("SCENE", "pal_base_terminal", function(_, _, actions, right)
    if right then actions[#actions + 1] = mode end
end)

local quick = G.require("palcraft/quick")
quick.Install(env)
G.require("palcraft/field_order").Install(env)
G.require("palcraft/guidance").Install(env)
G.require("palcraft/recall").Install(env)
G.require("palcraft/activity_log").Install(env)
local command = AddAction("PAL_COMMAND", "伙伴指令", function(act)
    return quick.Open(act.doer, act.target)
end)
command.rmb, command.distance, command.priority = true, 3, 2
AddComponentAction("SCENE", "pal_companion", function(inst, doer, actions, right)
    if right and inst._pal_owner:value() == doer.userid and inst._pal_state:value() ~= 2 then
        actions[#actions + 1] = command
    end
end)

local breed = AddAction("PAL_BREED", "开始孵化", function(act)
    return act.target ~= nil and act.target.components.pal_nursery ~= nil
        and act.target.components.pal_nursery:Begin(act.doer)
end)
breed.rmb, breed.distance, breed.priority = true, 3, 5
AddComponentAction("SCENE", "pal_nursery", function(inst, _, actions, right)
    if right and inst._pal_ready:value() then actions[#actions + 1] = breed end
end)

AddComponentAction("INVENTORY", "pal_capture", function(inst, doer, actions, right)
    if right ~= false and (inst._pal_filled:value() or inst._pal_bound and inst._pal_bound:value() ~= "")
        and not inst._pal_inflight:value()
        and not doer:HasTag("playerghost") then
        actions[#actions + 1] = release
    end
end)

local renamePlace = G.require("palcraft/place_names").RegisterAction(env)
for _, graph in ipairs({ "wilson", "wilson_client" }) do
    AddStategraphActionHandler(graph, G.ActionHandler(renamePlace, "doshortaction"))
    AddStategraphActionHandler(graph, G.ActionHandler(capture, "doshortaction"))
    AddStategraphActionHandler(graph, G.ActionHandler(release, "doshortaction"))
    AddStategraphActionHandler(graph, G.ActionHandler(feed, "doshortaction"))
    AddStategraphActionHandler(graph, G.ActionHandler(mode, "doshortaction"))
    AddStategraphActionHandler(graph, G.ActionHandler(command, "doshortaction"))
    AddStategraphActionHandler(graph, G.ActionHandler(breed, "doshortaction"))
end

AddPrefabPostInit("world", function(inst)
    if inst.ismastersim and inst.components.pal_society == nil then inst:AddComponent("pal_society") end
end)
for _, name in ipairs({ "treasurechest", "dragonflychest", "icebox", "saltbox", "cookpot" }) do
    AddPrefabPostInit(name, function(inst)
        if G.TheWorld.ismastersim and inst.components.pal_storage_owner == nil then inst:AddComponent("pal_storage_owner") end
    end)
end
for _, prefab in ipairs({ "pc_pal_workpost", "pc_pal_storage", "pc_pal_supply_crate", "treasurechest", "dragonflychest" }) do
    AddPrefabPostInit(prefab, G.require("palcraft/place_names").Install)
end
for name, role in pairs({ cookpot = "kindle", icebox = "cool", saltbox = "cool" }) do
    local station_role = role
    AddPrefabPostInit(name, function(inst)
        if not G.TheWorld.ismastersim then return end
        if inst.components.pal_workplace == nil then inst:AddComponent("pal_workplace") end
        inst.components.pal_workplace.role = station_role
    end)
end

local management = G.require("palcraft/management")
local network = G.require("palcraft/network")
local json = G.require("json")
local namespace = modname
local panel_serial, partial = 0, nil
local chunk_size = 24000
local function sendPanel(player, snapshot, open)
    if not snapshot.closed then snapshot.companions = G.require("palcraft/locator").Snapshot(player) end
    local payload = json.encode(snapshot)
    panel_serial = (panel_serial + 1) % 1000000
    local total = G.math.ceil(#payload / chunk_size)
    for i = 1, total do
        G.SendModRPCToClient(G.CLIENT_MOD_RPC[namespace].PAL_PANEL, player.userid,
            payload:sub((i - 1) * chunk_size + 1, i * chunk_size), open == true, panel_serial, i, total)
    end
end
AddClientModRPCHandler(namespace, "PAL_PANEL", function(payload, open, serial, index, total)
    if type(payload) ~= "string" or #payload > chunk_size then return end
    -- Ordered RPCs: decode only complete snapshots, never a partial UTF-8 string.
    if total ~= nil and total > 1 then
        if total > 16 then return end
        if index == 1 then partial = { serial = serial, chunks = {} } end
        if not partial or serial ~= partial.serial or index ~= #partial.chunks + 1 then return end
        partial.chunks[index] = payload
        if index < total then return end
        payload = G.table.concat(partial.chunks)
        partial = nil
    end
    local ok, snapshot = G.pcall(json.decode, payload)
    if not ok or type(snapshot) ~= "table" or G.TheFrontEnd == nil then return end
    local screen = G.TheFrontEnd:GetActiveScreen()
    if snapshot.closed then
        if screen ~= nil and screen.name == "PalCraftManagement" then G.TheFrontEnd:PopScreen(screen) end
        return
    end
    if type(snapshot.pals) ~= "table" or type(snapshot.stations) ~= "table" then return end
    if screen ~= nil and screen.name == "PalCraftManagement" and screen.snapshot.id == snapshot.id then
        screen:UpdateSnapshot(snapshot)
    elseif open then
        G.TheFrontEnd:PushScreen(G.require("screens/palmanagementscreen")(snapshot))
    end
end)
AddModRPCHandler(namespace, "PAL_MANAGE", function(player, baseid, operation, palid, stationid)
    if player == nil or not player:IsValid() then return end
    local now = G.GetTime()
    if player._pal_manage_next ~= nil and now < player._pal_manage_next then return end
    player._pal_manage_next = now + 0.2
    sendPanel(player, management.Handle(player, baseid, operation, palid, stationid), false)
end)
network.Send = function(baseid, operation, palid, stationid)
    G.SendModRPCToServer(G.MOD_RPC[namespace].PAL_MANAGE, baseid, operation, palid, stationid)
end
network.Track = function(entry) G.require("palcraft/locator").Track(entry) end
network.Preview = function(entry) G.require("palcraft/locator").Preview(entry) end
network.NotifyCapture = function(player, kind, name, traits)
    G.SendModRPCToClient(G.CLIENT_MOD_RPC[namespace].PAL_CAPTURED, player.userid, kind, name, json.encode(traits))
end
AddClientModRPCHandler(namespace, "PAL_CAPTURED", function(kind, name, payload)
    local ok, traits = G.pcall(json.decode, payload)
    if ok and G.type(traits) == "table" then G.require("widgets/pccompanionmark").Captured(kind, name, traits) end
end)
management.Open = function(player, inst)
    local base = inst.components.pal_base_terminal
    if management.Authorize(player, base.id) == nil then return false end
    base:Scan()
    sendPanel(player, management.Snapshot(base, nil, player), true)
    return true
end
G.require("palcraft/archive_install")(env)
strings.Install(G.STRINGS)
