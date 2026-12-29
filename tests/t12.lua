local H, S = require("harness"), require("support")
local network = require("palcraft/network")
local function environment()
    local env = setmetatable({ GLOBAL = _G, modname = "palcraft", Assets = {}, recipes = {}, actions = {},
        post = {}, classes = {}, rpc = {}, clientrpc = {}, componentactions = {}, stateactions = {} }, { __index = _G })
    env.env = env
    TECH = { SCIENCE_ONE = {}, SCIENCE_TWO = {}, MAGIC_THREE = {}, ANCIENT_FOUR = {}, SHADOWFORGING_TWO = {}, LUNARFORGING_TWO = {} }
    MOD_RPC, CLIENT_MOD_RPC = { palcraft = {} }, { palcraft = {} }
    KEY_V, KEY_B, KEY_G = 118, 98, 103
    env.GetModConfigData = function(key) return key == "combat_wheel_key" and "KEY_V" or nil end
    env.Ingredient = function(id, amount) return { type = id, amount = amount } end
    env.AddRecipe2 = function(id, ingredients, tech, config)
        assert(not env.recipes[id], "duplicate recipe " .. id) env.recipes[id] = { ingredients = ingredients, tech = tech, config = config }
    end
    env.RegisterInventoryItemAtlas = function(atlas, texture)
        env.atlases = env.atlases or {} env.atlases[#env.atlases + 1] = { atlas = atlas, texture = texture }
    end
    env.AddAction = function(id, text, fn) local a = { id = id, fn = fn } env.actions[id] = a return a end
    env.AddComponentAction = function(kind, name, fn) env.componentactions[#env.componentactions + 1] = { kind = kind, name = name, fn = fn } end
    env.AddStategraphActionHandler = function(graph, handler) env.stateactions[graph .. handler.action.id] = handler end
    ActionHandler = function(action, state) return { action = action, state = state } end
    env.AddPrefabPostInit = function(id, fn) env.post[id] = env.post[id] or {} table.insert(env.post[id], fn) end
    env.AddPrefabPostInitAny = function(fn) env.anypost = fn end
    env.playerposts = {}
    env.AddPlayerPostInit = function(fn) env.playerposts[#env.playerposts + 1] = fn end
    env.playerpost = function(inst) for _, fn in ipairs(env.playerposts) do fn(inst) end end
    env.builderposts = {}
    env.AddComponentPostInit = function(id, fn) if id == "builder" then env.builderposts[#env.builderposts + 1] = fn end end
    env.builderpost = function(builder) for _, fn in ipairs(env.builderposts) do fn(builder) end end
    env.AddClassPostConstruct = function(id, fn) env.classes[id] = fn end
    env.AddModRPCHandler = function(_, id, fn) env.rpc[id], MOD_RPC.palcraft[id] = fn, id end
    env.AddClientModRPCHandler = function(_, id, fn) env.clientrpc[id], CLIENT_MOD_RPC.palcraft[id] = fn, id end
    env.AddSimPostInit = function(fn) env.simpost = fn end
    env.AddPrefabPostInitAny = function(fn) env.anypost = fn end
    SendModRPCToClient = function(id, owner, ...) env.sent = { id = id, owner = owner, args = { ... } } end
    SendModRPCToServer = function(id, ...) env.request = { id = id, args = { ... } } end
    network.env = nil require("palcraft/pal_world_loop")._installed = nil
    local entry = assert(loadfile("modmain.lua")) setfenv(entry, env) entry()
    return env
end
H.test("T12: shared entry registers all v4 recipes, actions, RPCs and assets once", function()
    local env = environment()
    for id in pairs(require("palcraft/tuning").SPHERES) do H.equal(env.recipes[id] ~= nil, true) end
    for _, id in ipairs(require("palcraft/pal_gear").Ordered) do H.equal(env.recipes[id] ~= nil, true) end
    for _, id in ipairs({ "pc_dark_terminal", "pc_pal_bed", "pc_pal_bed_improved", "pc_shadow_spa", "pc_pal_feeder", "pc_flesh_nursery", "pc_pal_furnace", "pc_pal_archive", "pc_pal_workpost", "pc_pal_vein", "pc_pal_ration", "pc_tribute_crate", "pc_ley_essence" }) do H.equal(env.recipes[id] ~= nil, true) end
    H.equal(env.recipes.pc_pal_toolkit, nil) H.equal(env.recipes.pc_pal_spiritfeed, nil)
    for action in pairs(network.Actions) do H.equal(type(env.rpc["PC_UI_" .. action:upper()]), "function") end
    H.equal(env.actions.PAL_CAPTURE.rmb, false) H.equal(env.actions.PAL_INTERACT.rmb, false)
    H.equal(env.stateactions.wilsonPAL_CAPTURE ~= nil, true) H.equal(env.stateactions.wilson_clientPAL_CAPTURE ~= nil, true)
    H.equal(type(env.classes["widgets/controls"]), "function") H.equal(type(env.classes["widgets/containerwidget"]), "function")
    H.equal(type(env.post.deerclops[1]), "function")
end)
H.test("T12: every registered asset and inventory atlas texture exists", function()
    local env = environment()
    local native = { ["anim/beefalo_basic.zip"]=true, ["anim/beefalo_build.zip"]=true, ["anim/beefalo_actions.zip"]=true,
        ["anim/pig_build.zip"]=true, ["anim/werepig_build.zip"]=true, ["anim/bee_build.zip"]=true,
        ["anim/hound_basic.zip"]=true, ["anim/hound.zip"]=true, ["anim/hound_ocean.zip"]=true,
        ["anim/hound_red.zip"]=true, ["anim/hound_ice.zip"]=true }
    for _, rig in pairs(require("palcraft/native_catalog")) do
        for _, bank in ipairs(rig.assets) do
            if bank:sub(1,3) ~= "pc_" then native["anim/"..bank..".zip"] = true end
        end
    end
    local dst = os.getenv("DST_DIR") or "/home/jialiang/.steam/debian-installation/steamapps/common/Don't Starve Together"
    for _, asset in ipairs(env.Assets) do
        H.equal(asset.path == "anim/pc_beefalo_skin.zip", false)
        local path = native[asset.path] and dst .. "/data/" .. asset.path or asset.path
        local file = io.open(path, "rb") H.equal(file ~= nil, true) if file then file:close() end
    end
    for _, entry in ipairs(env.atlases) do
        local f = assert(io.open(entry.atlas)) local xml = f:read("*a") f:close()
        H.equal(xml:find('name="' .. entry.texture .. '"', 1, true) ~= nil, true)
    end
end)
H.test("T12: native entity RPC remaps client GUIDs and preserves capture correlation", function()
    local env = environment()
    local p = S.player()
    local inst, base = S.base(p, 3)
    local box = S.box(p, base)
    local client = { GUID = box.GUID + 900000, IsValid = function() return true end }
    H.equal(network.Request("warehouse_authorize", { base_id = base.id },
        { box_guid = client.GUID, enabled = false }, { key = "box_guid", entity = client }), true)
    H.equal(env.request.args[2], "box_guid") H.equal(env.request.args[3], client)
    env.rpc.PC_UI_WAREHOUSE_AUTHORIZE(p, env.request.args[1], "box_guid", box)
    H.equal(box.components.pal_storage_owner.auto, false)
    H.equal(require("json").decode(env.sent.args[1]).ok, true)
    local target = S.entity("pigman") target:AddComponent("health")
    local clientguid = target.GUID + 900000
    env.rpc.PC_UI_CAPTURE_PREVIEW(p, require("json").encode({ version = 4, request_id = 999,
        args = { target_guid = clientguid } }), "target_guid", target)
    local response = require("json").decode(env.sent.args[1])
    H.equal(response.ok, true) H.equal(response.capture_preview.target_guid, clientguid)
    H.equal(response.message, nil)
end)
H.test("T12: crafting and server builder reject missing Boss progress and occupied sphere ingredients", function()
    local env = environment() local p = S.player()
    H.equal(env.recipes.pc_void_fang.config.canbuild(nil, p), false)
    p.pal_boss_progress = { stalker_atrium = { count = 1 }, shadowthrall = true }
    H.equal(env.recipes.pc_void_fang.config.canbuild(nil, p), true)
    local calls = 0 local builder = { inst = p, CanBuild = function() calls = calls + 1 return true end, DoBuild = function() calls = calls + 1 return true end }
    env.builderpost(builder) H.equal(builder:DoBuild("pc_lunar_blade"), false) H.equal(calls, 0)
    local _, c = S.sphere(p, nil, S.data()) H.equal(env.recipes.pc_bait_sphere.config.canbuild(nil, p), false)
    c:SetRecord(nil) H.equal(env.recipes.pc_bait_sphere.config.canbuild(nil, p), true)
end)
H.test("T12: UI snapshots contain canonical v4 fields and available gear choices", function()
    local p = S.player() local inst, base = S.base(p, 4) local pet = S.pet("pigman", p, 12)
    pet.components.pal_worker:SetFollowOnly(false, inst)
    p.components.inventory:GiveItem(S.spawn("pc_work_gear"))
    local snapshot = require("palcraft/management").BuildCampSnapshot(inst, p)
    H.equal(snapshot.version, 4) H.equal(snapshot.pals[1].species_id, "pigman") H.equal(snapshot.pals[1].level, 12)
    H.equal(snapshot.pals[1].nature, "steady") H.equal(snapshot.pals[1].abilities[1], "swift_foot")
    H.equal(snapshot.pals[1].gear_choices[1].id, "pc_work_gear") H.equal(snapshot.followers_limit, 3)
    H.equal(snapshot.districts.golden_forest.active, false)
end)
H.test("T12: RPC rejects unknown payload fields, replay, bad enums and unauthorized gear", function()
    local env = environment() local p = S.player() local pet = S.pet("pigman", p)
    local json = require("json")
    local request = { version = 4, request_id = 1, args = { mode = "urgent" } }
    env.rpc.PC_UI_DND(p, json.encode(request)) H.equal(p._pc_ui_preferences.mode, "urgent")
    request.args.mode = "silent" env.rpc.PC_UI_DND(p, json.encode(request)) H.equal(p._pc_ui_preferences.mode, "urgent")
    request.request_id, request.args.mode = 2, "invalid" env.rpc.PC_UI_DND(p, json.encode(request)) H.equal(p._pc_ui_preferences.mode, "urgent")
    H.equal(network.Validate("gear_equip", { item_guid = 1, gear_id = "pc_work_gear", damage = 999 }), false)
    H.equal(network.Validate("combat_order", { order = "focus" }), false)
    H.equal(network.Validate("squad_save", { slot = 4, members = {} }), false)
    H.equal(network.Validate("squad_save", { slot = 1, members = { "a", "a" } }), false)
end)
H.test("T12: three DND states and per-pet mute persist and gate speech", function()
    local env = environment() local p = S.player() local pet = S.pet("pigman", p)
    local json = require("json")
    for index, mode in ipairs({ "normal", "urgent", "silent" }) do
        S.advance(1) env.rpc.PC_UI_DND(p, json.encode({ version = 4, request_id = index, args = { mode = mode } }))
        H.equal(require("palcraft/activity_log").CanNotify(pet, false), mode == "normal")
        H.equal(require("palcraft/activity_log").CanNotify(pet, true), mode ~= "silent")
    end
    S.advance(1) env.rpc.PC_UI_DND(p, json.encode({ version = 4, request_id = 4, args = { mode = "normal" } }))
    env.rpc.PC_UI_MUTE_PAL(p, json.encode({ version = 4, request_id = 5, args = { id = pet.components.pal_genetics.id, muted = true } }))
    H.equal(require("palcraft/activity_log").CanNotify(pet, true), false)
    env.playerpost(p) local saved = {} p:OnSave(saved)
    local q = S.player("KU_test") env.playerpost(q) q:OnLoad(saved)
    H.equal(q._pc_ui_preferences.muted[pet.components.pal_genetics.id], true)
end)
H.test("T12: archive accepts every ball type and saves three whole squad presets", function()
    local p = S.player() local inst, base = S.base(p, 4) local archive = S.spawn("pc_pal_archive") archive.components.pal_archive.owner = p.userid
    local a = S.pet("hound", p) local b = S.pet("beefalo", p) b.components.pal_worker:SetFollowOnly(false, inst)
    local c = S.data(p.userid, "bee") S.sphere(p, "pc_bait_sphere", c)
    local ids = { a.components.pal_genetics.id, b.components.pal_genetics.id, c.id }
    for slot = 1, 3 do H.equal(archive.components.pal_archive:Act(p, "squad_save", { slot = slot, members = ids }), true) end
    local snapshot = archive.components.pal_archive:Snapshot(p)
    H.equal(#snapshot.squads, 3) H.equal(#snapshot.squads[1].members, 3)
    H.equal(archive.components.pal_archive:Act(p, "squad_swap", { slot = 1 }), true)
    H.equal(require("palcraft/registry").CountFollowing(p.userid), 3)
    H.equal(require("palcraft/registry").Pal(c.id) ~= nil, true)
    a.components.combat.target = S.entity("spider")
    H.equal(archive.components.pal_archive:Act(p, "squad_swap", { slot = 2 }), false)
end)
H.test("T12: archive transactions preserve v4 details and rollback on full inventory", function()
    local p = S.player() S.base(p, 2) local inst = S.spawn("pc_pal_archive") local box = inst.components.pal_archive box.owner = p.userid
    local d = S.data(p.userid, "hound", 12) d.medals = { "deerclops" }
    S.sphere(p, "pc_heavy_sphere", d)
    H.equal(box:Act(p, "archive_store", { entry_id = d.id }), true) H.equal(#box.entries, 1)
    p.components.inventory.full = true H.equal(box:Act(p, "archive_take", { entry_id = d.id }), false)
    H.equal(box.entries[1].record.level, 12) p.components.inventory.full = false
    H.equal(box:Act(p, "archive_take", { entry_id = d.id }), true) H.equal(#box.entries, 0)
end)
H.test("T12: all client and server prefab constructors use shipped art and v4 components", function()
    package.loaded["brains/pc_grassgekkobrain"] = {}
    require("ui_support")()
    TheNet.IsDedicated = function() return false end
    for _, master in ipairs({ false, true }) do
        TheWorld.ismastersim = master
        for _, file in ipairs({ "pc_pal_sphere", "pc_grassgekko", "pc_pals", "pc_structures", "pc_pal_vein", "pc_supplies", "pc_pal_gear", "pc_pal_archive", "pc_sphere_bag" }) do
            for _, def in ipairs({ dofile("scripts/prefabs/" .. file .. ".lua") }) do
                if def.fn then
                    local inst = def.fn() inst.prefab = def.name H.equal(inst.pristine, true)
                    if inst:HasTag("pal_companion") then
                        local beefalo = inst.pal_species.id == "beefalo"
                        local appearance = require("palcraft/appearance")
                        local hound = appearance.IsHound(inst)
                        local id = inst.pal_species.id
                        local rig = require("palcraft/native_catalog")[id]
                        local painted = "pc_buddy_"..id
                        local complete = not beefalo and not hound and not rig
                        H.equal(inst.facings, beefalo and 6 or hound and 4 or rig and rig.facings or 2)
                        H.equal(inst.bank, beefalo and "beefalo" or hound and "hound" or rig and rig.bank or painted)
                        H.equal(inst.build, beefalo and "beefalo_build" or hound and appearance.Hound.builds[id]
                            or rig and require("palcraft/companion_outfit").Base(id,rig.skin) or painted)
                        H.equal(inst.animation, beefalo and "idle_loop" or rig and rig.clips.idle.name or "idle")
                        H.equal(inst._pc_painted == true, complete)
                        H.equal(inst._pc_native_skin, beefalo and "pc_leaf" or rig and rig.skin or not complete and "pc_"..id.."_skin" or nil)
                        H.equal(inst._pc_insert_net ~= nil, rig ~= nil and rig.inserts ~= nil)
                        H.equal(inst._pc_charge_net, nil)
                        if complete then
                            H.equal(inst._pc_rig_bank, painted)
                            H.equal(inst._pc_rig_build, painted)
                            H.equal(inst._pc_painted_net, nil)
                        end
                        if not rig then
                            H.equal(inst.layers.slot_pack, false) H.equal(inst.layers.slot_gear, false)
                        end
                        if beefalo then
                            H.equal(next(inst.override_builds or {}), nil)
                            H.equal(inst.layers.SADDLE, false)
                            H.equal(inst.layers.slot_cargo, nil) H.equal(inst.layers.slot_cargo_half, nil)
                        end
                        if not master and not complete then
                            inst._pal_gear:set("pc_large_pack") inst:RefreshPalGear()
                            H.equal(inst._pc_effect_gear,nil)
                            H.equal(inst.overrides.slot_pack,nil)
                            H.equal(inst._pal_gear:value(),"pc_large_pack")
                        elseif not master then
                            local serial = S.serial
                            inst._pal_gear:set("pc_large_pack") inst:RefreshPalGear()
                            H.equal(inst._pc_effect_gear.slot, "slot_pack")
                            H.equal(inst.overrides.slot_pack.build, "pc_gear_saddlebag")
                            H.equal(inst.overrides.slot_pack.source, "slot_gear")
                            H.equal(inst.layers.slot_pack, true)
                            local changes = inst.layer_changes
                            inst:RefreshPalGear()
                            H.equal(inst.layer_changes, changes)
                            inst._pal_gear:set("pc_shield_collar") inst:RefreshPalGear()
                            H.equal(inst.overrides.slot_pack, nil) H.equal(inst.layers.slot_pack, false)
                            H.equal(inst.overrides.slot_gear.build, "pc_gear_shield_collar")
                            H.equal(inst.layers.slot_gear, true)
                            inst._pal_stage:set("evolved")
                            inst:PushEvent("pc_gear_dirty")
                            H.equal(inst.overrides.slot_gear.bank, inst.bank)
                            inst._pal_gear:set("") inst:RefreshPalGear()
                            H.equal(inst._pc_effect_gear, nil) H.equal(inst.layers.slot_gear, false)
                            H.equal(next(inst.overrides), nil)
                            H.equal(S.serial, serial)
                        end
                    elseif inst:HasTag("pal_skillbook") then H.equal(inst.bank, "pc_skillbook") end
                    if not master and inst:HasTag("pal_companion") then
                        local sync = assert(inst.components.colouraddersync)
                        H.equal(next(inst.components), "colouraddersync")
                        H.equal(next(inst.components, "colouraddersync"), nil)
                        H.equal(type(sync.colourchangedfn), "function")
                        sync.colour = {.15,.22,.04,0}
                        sync:ForceRefresh()
                        H.near(inst.glow[2], .22)
                    elseif not master then H.equal(next(inst.components), nil)
                    elseif inst:HasTag("pal_companion") then
                        H.equal(inst.components.pal_upkeep, nil) H.equal(inst._pal_gear ~= nil, true)
                        H.equal(inst.components.pal_companion:ApplyRecord(S.data("KU_test", inst.pal_species.id)), true)
                        H.equal(inst.components.pal_companion:GetRecord().version, 4)
                    end
                end
            end
        end
    end
end)
H.test("T12: standard woodcut clips resolve work overrides and common graph states", function()
    local resolve = require("palcraft/animations").Resolve
    local pet = S.entity("pc_grassgekko")
    pet.pal_species = require("palcraft/species").Get("grassgekko")
    pet.sg = { currentstate = {name="work"} }
    H.equal(resolve(pet, "idle"), "work") H.equal(resolve(pet, "attack"), "work")
    pet.sg.currentstate.name = "attack"
    for state, pose in pairs({ attack="attack", walk="walk", run="run", sleep="sleep_pre", sleeping="sleep_loop",
        wake="sleep_pst", hit="hit", death="death", frozen="frozen" }) do H.equal(resolve(pet, state), pose) end
end)
H.test("T12: nine-slice button bounds, selection, focus and disabled state", function()
    local Widget = require("ui_support")()
    local ui, root = require("palcraft/forgeui"), Widget("layout")
    local button = ui.Button(root, "test", 0, 0, 162, 218, function() end, false, nil, "panel")
    local tiles = button.pc_skin.tiles
    H.equal(tiles[11].texture, "pc_card_11.tex")
    H.equal(tiles[11].width, 20)
    H.equal(tiles[21].width + tiles[22].width + tiles[23].width, 162+2)
    H.equal(tiles[12].height + tiles[22].height + tiles[32].height, 218+2)
    ui.Style(button, "next", true, "tab")
    H.equal(tiles[33].texture, "pc_btna_33.tex")
    H.equal(tiles[33].height, 20)
    button:OnGainFocus() H.equal(tiles[11].tint[1] > 1, true)
    button:OnLoseFocus() H.near(tiles[11].tint[1], 1.10)
    ui.Available(button, false) H.equal(tiles[22].tint[4] < 1, true)
    local label = ui.Label(root, "name", 19, 0, 0, 90, 27, nil, { font=HEADERFONT, align=ANCHOR_LEFT })
    H.equal(label.font, HEADERFONT) H.equal(label.align, ANCHOR_LEFT)
end)
H.test("T12: retained cards and buttons resize tiles, hitbox and label together", function()
    environment()
    require("ui_support")()
    local inst = S.base(ThePlayer,4)
    local screen = require("screens/palmanagementscreen")(require("palcraft/management").BuildCampSnapshot(inst,ThePlayer))
    local card = screen:Card("resize",0,0,32,27)
    local button = screen:Button("resize","A",0,0,32,27)
    local hit
    function button:ForceImageSize(w,h) hit = {w,h} end
    H.equal(screen:Card("resize",0,0,168,37),card)
    H.equal(screen:Button("resize","B",0,0,168,37),button)
    for _,tiles in ipairs({card.tiles,button.pc_skin.tiles}) do
        H.equal(tiles[11].width+tiles[12].width+tiles[13].width,168+2)
        H.equal(tiles[11].height+tiles[21].height+tiles[31].height,37+2)
    end
    H.equal(button.pc_width,168)
    H.equal(hit[1],168)
    H.equal(hit[2],37)
    H.equal(button.pc_label.region[1],168)
    H.equal(button.pc_label.region[2],37)
end)

H.test("T12: ten core UI views and profile drawers render against actual snapshots and atlas keys", function()
    local env = environment() local Widget = require("ui_support")()
    local p = ThePlayer local inst, base = S.base(p, 4) local pet = S.pet("pigman", p, 12)
    pet.components.pal_worker:SetFollowOnly(false, inst)
    local data = require("palcraft/management").BuildCampSnapshot(inst, p)
    local screen = require("screens/palmanagementscreen")(data)
    for _, page in ipairs({ "base", "upgrade", "pals", "jobs", "warehouse", "stock_preview", "facilities", "world", "bosses", "encyclopedia", "summary", "tribute" }) do
        screen:Navigate(page) H.equal(screen.page, page)
    end
    screen:Navigate("bosses")
    local id = require("palcraft/strings").BossRows[1][2]
    screen.controls["bboss"..id].onclick()
    H.equal(screen.boss_detail,id)
    screen.controls["bboss"..id].onclick()
    H.equal(screen.boss_detail,nil)
    screen:Navigate("pals")
    H.equal(screen.controls.bnav2.pc_skin.prefix, "btna")
    H.equal(screen.controls.proster1.width, 36)
    local roster = data.pals
    data.pals = { roster[1] }
    for i = 2, 8 do data.pals[i] = { id="test"..i, species_id="pigman", level=i } end
    screen:UpdateSnapshot(data)
    H.equal(screen.controls.brosterNext,nil)
    H.equal(screen.controls.broster8~=nil,true)
    data.pals[9]={id="test9", species_id="pigman", level=9}
    screen:UpdateSnapshot(data)
    screen.controls.brosterNext.onclick()
    H.equal(screen.selected_pal, "test5")
    H.equal(screen.controls.broster5~=nil,true)
    H.equal(screen.controls.broster6, nil)
    screen.controls.brosterPrev.onclick()
    H.equal(screen.selected_pal, roster[1].id)
    data.pals = roster
    screen:UpdateSnapshot(data)
    H.equal(screen.controls.brosterNext, nil)
    H.equal(screen.controls.bnav2.pc_skin.prefix, "btna")
    screen:Navigate("facilities")
    screen.controls.bfacilityTab3.onclick()
    H.equal(screen.controls.ivein.texture, "pc_vein.tex")
    screen.controls.bfacilityTab2.onclick()
    H.equal(screen.controls.iarchive.texture, "pc_archive.tex")
    local reused = screen:Label("fontProbe", "旧", 15, 0, 0, 90)
    H.equal(screen:Label("fontProbe","新",24,0,0,90),reused)
    H.equal(reused.pc_size,24)
    local UI = require("palcraft/forgeui")
    for _,style in ipairs({"primary","dark","danger"}) do
        local disabled = UI.Button(screen.content, "不可用",0,0,140,32,nil,false,"条件未满足",style)
        H.equal(disabled.clickable,true)
        H.equal(disabled.tooltip,"条件未满足")
        disabled:OnGainFocus()
        H.equal(disabled.onclick(),false)
        H.equal(disabled.pc_skin.tiles[11].width,15.5)
        H.equal(disabled.pc_skin.tiles[22].height,3)
        H.near(disabled.pc_skin.tiles[11].tint[1],.88)
        H.near(disabled.pc_skin.tiles[11].tint[4],.94)
    end
    local profile = require("widgets/pccompanionprofile")(data.pals[1])
    for tab = 1, 3 do profile.tab = tab profile:Render() end
    for _, drawer in ipairs({ "skills", "gear", "medals", "evolution", "ascension", "mentor" }) do profile:OpenDrawer(drawer, 1) H.equal(profile:Back(), true) end
    profile.drawer = "gear" profile.show_locks = true profile:Render()
    local menu = require("widgets/pc_radial_menu")({ id = data.pals[1].id, level = 12, bag = true })
    menu.buttons[2]:OnGainFocus() menu:OnUpdate(.1)
    H.near(menu.buttons[2].zoom,1.22-.27*math.exp(-1.4))
    menu:OnUpdate(1) H.near(menu.buttons[2].zoom,1.22)
    for _, name in ipairs({ "work", "interact", "follow" }) do menu:Drawer(name, function() end) H.equal(menu:Back(), true) end
    local archive = S.spawn("pc_pal_archive") archive.components.pal_archive.owner = p.userid
    require("screens/pcarchivescreen")(archive.components.pal_archive:Snapshot(p))
    local captured = require("widgets/pccompanionmark")
    captured.Install(p.HUD.controls) captured.Captured(pet.pal_species.id, "test", pet.components.pal_companion:GetRecord())
    H.equal(p.HUD.controls._pc_capture ~= nil, true)
end)
H.test("T12: fish bin rejects tag-only creatures and reports distinct storage problems",function()
    local env = environment()
    local test = require("containers").params.fish_box.itemtestfn
    local decoy = S.item("decoy")
    decoy:AddTag("smalloceancreature")
    H.equal(test(nil,decoy),false)
    H.equal(test(nil,S.item("pondfish")),true)
    local pet = S.pet("otter",S.player())
    local logistics = require("palcraft/logistics")
    for _,reason in ipairs({logistics.FISH_HINT, logistics.FISH_UNAUTHORIZED, logistics.FISH_FILTERED, logistics.FISH_FULL}) do
        pet.components.pal_worker:SetStatus("blocked",reason,"warehouse")
        H.equal(pet.components.pal_career:StatusText(),reason)
        H.equal(env.sent.args[4],reason)
    end
end)

H.test("T12: urgent warnings survive history and ordinary arrivals until the original expiry",function()
    environment() require("ui_support")()
    local log = require("widgets/pceventlog")()
    local hud = ThePlayer.HUD
    ThePlayer.HUD = nil
    log:OnUpdate()
    H.equal(log.content.shown,false)
    ThePlayer.HUD = hud
    log:Expand(true)
    local death = {text="fallen",kind="death"}
    log:Push(death)
    H.equal(log.unread,1)
    H.equal(log.pending_urgent,death)
    S.advance(2)
    log:Expand(false)
    H.equal(log.toast,death)
    H.near(log.expires_at-GetTime(),10)
    local hit = {text="attack",kind="hit"}
    log:Push(hit)
    local deadline = GetTime()+12
    S.advance(.1)
    log:Push({text="ordinary"})
    H.equal(log.toast,hit)
    H.near(log.expires_at,deadline)
    H.equal(log.entries[1].text,"ordinary")
    H.equal(log.unread,3)
    log:Expand(true)
    log:Push({text="danger",kind="boss_aoe"})
    S.advance(13)
    log:Expand(false)
    H.equal(log.toast,nil)
end)

H.test("T12: event HUD merges hit sequences, keeps 30 history entries and filters transient alerts", function()
    environment() require("ui_support")()
    local log = require("widgets/pceventlog")()
    H.equal(log.expanded,false)
    log:Push({text="first"})
    log:Push({text="second"})
    H.equal(log.toast.text,"first")
    H.equal(log.next_toast.text,"second")
    S.advance(2.61) log:OnUpdate() H.equal(log.toast.text,"second")
    S.advance(6) log:OnUpdate() H.equal(log.toast,nil)
    TheFrontEnd:PushScreen({}) log:OnUpdate() H.equal(log.content.shown,false)
    TheFrontEnd:PopScreen() log:OnUpdate() H.equal(log.content.shown,true)
    for i = 1, 31 do log:Push({ id = "pal-test", seq = tostring(i), name = "test", kind = "info", text = "entry" }) end
    H.equal(#log.entries, 30) log:Push({ id = "pal-test", seq = "31", kind = "hit", text = "hit again" })
    H.equal(#log.entries, 30) H.equal(log.entries[1].text, "hit again")
    S.advance(11) log:OnUpdate() H.equal(log.toast.text,"hit again")
    S.advance(1) log:OnUpdate() H.equal(log.toast,nil)
    log:CycleMode() H.equal(log.mode, "urgent") log:CycleMode() H.equal(log.mode, "silent")
    log:Push({text="hidden",kind="death"}) H.equal(log.toast,nil)
    log:Mute("pal-test") H.equal(log.muted["pal-test"], true)
    log:Expand(true) H.equal(#log.reading, 30) log:Expand(false) H.equal(log.reading, nil)
end)
H.test("T12: repeat restores the saved work plan without committing until confirmed", function()
    local env = environment() require("ui_support")()
    local p = S.player() local inst, base = S.base(p, 4) local pet = S.pet("pigman", p, 12)
    require("palcraft/work_plan").Apply(base, p, pet, { role = "chop", area = "" })
    H.equal(pet.components.pal_worker.last_plan.role, "chop")
    local data = require("palcraft/management").BuildCampSnapshot(inst, p)
    local screen = require("screens/palmanagementscreen")(data)
    screen:Navigate("jobs", data.pals[1])
    H.equal(screen.controls.brepeat ~= nil, true)
    screen.controls.brepeat.onclick()
    H.equal(env.request,nil)
    H.equal(screen.work_plan.step,4)
    H.equal(screen.work_plan.role,"chop")
    screen.controls.bstartWork.onclick()
    H.equal(env.request.id, "PC_UI_WORK_PLAN")
    H.equal(require("json").decode(env.request.args[1]).pal_id, pet.components.pal_genetics.id)
    env.rpc.PC_UI_WORK_PLAN(p, env.request.args[1])
    H.equal(require("json").decode(env.sent.args[1]).ok, true)
end)
H.test("T12: release between frames qualifies at 200 ms and respects cancellation",function()
    local env = environment() require("ui_support")()
    local wheel = require("widgets/pc_combat_wheel").Install(ThePlayer.HUD.controls,env)
    wheel:Begin()
    S.advance(.17) wheel:OnUpdate()
    H.equal(wheel.opened,nil)
    S.advance(.03) wheel:Release()
    H.equal(env.request.id,"PC_UI_COMBAT_STRATEGY")
    env.request = nil
    wheel:Begin() S.advance(.2) wheel:Cancel() wheel:Release()
    H.equal(env.request,nil)
end)

H.test("T12: configurable V wheel opens after 180 ms and dispatches protect", function()
    local env = environment() local Widget = require("ui_support")()
    env.GetModConfigData = function() return "KEY_B" end
    local wheel = require("widgets/pc_combat_wheel").Install(ThePlayer.HUD.controls, env)
    H.equal(wheel.key, KEY_B) wheel:Begin() S.advance(.17) wheel:OnUpdate() H.equal(wheel.opened, nil)
    S.advance(.01) wheel:OnUpdate() H.equal(wheel.opened, true)
    TheInput.position.y = TheInput.position.y + 100 wheel:OnUpdate(.1)
    H.near(wheel.nodes[1].zoom,1.22-.27*math.exp(-1.4))
    H.near(wheel.nodes[2].zoom,.95) wheel:Release()
    H.equal(env.request.id, "PC_UI_COMBAT_ORDER")
    local request = require("json").decode(env.request.args[1]) H.equal(request.args.order, "protect")
    H.equal(wheel.opened, nil)
end)
H.test("T12: the HUD wheel respects field order range and has no second input binding",function()
    local legacy={modname="test",AddModRPCHandler=function() end,AddSimPostInit=function() error("duplicate input binding") end}
    require("palcraft/field_order").Install(legacy)
    environment()
    require("ui_support")()
    local p=ThePlayer
    local pet=S.pet("hound",p,5)
    local function hold(x)
        return require("palcraft/ui_actions").Handle(p,"combat_order",{args={order="hold",x=x,z=0}})
    end
    pet.Transform:SetPosition(20,0,0)
    H.equal(hold(25),nil)
    H.equal(pet.pal_combat_order,nil)
    H.equal(hold(21)~=nil,true)
    H.equal(pet.pal_combat_order.type,"hold")
end)
H.test("T12: full RPC round trip changes skills and sends an updated canonical snapshot", function()
    local env = environment() local p = S.player() local inst, base = S.base(p, 3) local pet = S.pet("pigman", p, 5)
    pet.components.pal_worker:SetFollowOnly(false, inst)
    require("palcraft/pal_skills").Learn(pet, "tidy_pickup")
    local request = { version = 4, request_id = 1, base_id = base.id, pal_id = pet.components.pal_genetics.id, args = { slot = 2, skill_id = "tidy_pickup" } }
    env.rpc.PC_UI_SKILL_REPLACE(p, require("json").encode(request))
    local response = require("json").decode(env.sent.args[1]) H.equal(response.ok, true)
    H.equal(response.snapshot.pals[1].skills[2], "tidy_pickup") H.equal(env.sent.owner, p.userid)
end)
H.test("T12: the active camp can teach a distant stationed worker from one real book; stale or failed withdrawals cost nothing", function()
    environment()
    require("ui_support")()
    local p, skills = ThePlayer, require("palcraft/pal_skills")
    local inst,base = S.base(p,3)
    local pig = S.pet("pigman",p,20)
    assert(pig.components.pal_worker:SetFollowOnly(false,inst))
    pig.Transform:SetPosition(11,0,0)
    local g, bond = pig.components.pal_genetics, pig.components.pal_bond
    local book=S.spawn("pc_skill_book")
    assert(book:SetSkillBook("tidy_pickup",1,"tribute"))
    assert(p.components.inventory:GiveItem(book))
    local snapshot=require("palcraft/snapshot")
    H.equal(snapshot.Pal(pig.components.pal_companion:GetRecord(),pig,p).edit_blocked~=nil,true)
    local row=snapshot.Pal(pig.components.pal_companion:GetRecord(),pig,p,base)
    H.equal(row.edit_blocked,nil)
    local req
    local profile=require("widgets/pccompanionprofile")(row,function(action,args)
        H.equal(action,"skill_replace")
        req={args=args,base_id=base.id,pal_id=g.id}
    end)
    profile:OpenDrawer("skills",1)
    local function active(node)
        if node.pc_action and node.pc_caption=="消耗 1 本并替换" then return node end
        for child in pairs(node.children or {}) do
            local found=active(child)
            if found then return found end
        end
    end
    assert(active(profile.content)).onclick()
    H.equal(req.args.book_guid,book.GUID)
    H.equal(req.args.skill_id,"tidy_pickup")
    H.equal(req.args.preset,"camp")
    local handle=require("palcraft/ui_actions").Handle
    H.equal(require("palcraft/quick").HeldInteract(p,pig,book),false)
    req.base_id = "another_camp"
    H.equal(handle(p,"skill_replace",req),nil)
    H.equal(handle(p,"skill_preset",{base_id=req.base_id,pal_id=g.id,args={preset="adventure"}}),nil)
    H.equal(handle(p,"skill_replace",{base_id=req.base_id,pal_id=g.id,args={skill_id=g.skills[1],slot=1}}),nil)
    req.base_id = base.id
    local outsider=S.player("KU_neighbour")
    H.equal(handle(outsider,"skill_replace",req),nil)
    p.Transform:SetPosition(-14,0,0)
    H.equal(handle(p,"skill_replace",req),nil)
    p.Transform:SetPosition(0,0,0)
    local inv=book.components.inventoryitem
    local remove=inv.RemoveFromOwner
    inv.RemoveFromOwner=function() return nil end
    H.equal(handle(p,"skill_replace",req),nil)
    H.equal(skills.Knows(pig,"tidy_pickup"),false)
    H.equal(book:IsValid(),true)
    inv.RemoveFromOwner=function(...)
        local item = remove(...)
        assert(skills.SetPreset(pig,"adventure"))
        return item
    end
    H.equal(handle(p,"skill_replace",req),nil)
    H.equal(skills.Knows(pig,"tidy_pickup"),false)
    H.equal(inv:GetGrandOwner(),p)
    inv.RemoveFromOwner=remove
    assert(skills.SetPreset(pig,"camp"))
    local result=assert(handle(p,"skill_replace",req))
    H.equal(result.snapshot.pals[1].skills[1],"tidy_pickup")
    H.equal(book:IsValid(),false)
    H.equal(skills.Knows(pig,"tidy_pickup"),true)
    H.equal(handle(p,"skill_replace",req),nil)
    H.equal(bond.busy,nil)
    local gear=S.spawn("pc_work_gear")
    assert(p.components.inventory:GiveItem(gear))
    H.equal(bond:Equip(p,gear.prefab,gear),false)
    H.equal(bond:Equip(p,gear.prefab,gear,base),true)
    H.equal(bond:Unequip(p,nil,base),true)
end)
H.test("T12: guard page sends the chosen facility, protects other owners and never assigns a butterfly", function()
    local env = environment()
    require("ui_support")()
    local p = ThePlayer
    local inst, base = S.base(p,3)
    local station = S.station(base, "chop", nil, 2, 0)
    local pig, butterfly = S.pet("pigman", p, 5), S.pet("butterfly", p, 5)
    assert(pig.components.pal_worker:SetFollowOnly(false, inst))
    assert(butterfly.components.pal_worker:SetFollowOnly(false, inst))
    local data = require("palcraft/management").BuildCampSnapshot(inst, p)
    local screen = require("screens/palmanagementscreen")(data, "defense")
    local index = data.pals[1].species_id == "pigman" and 1 or 2
    local other = 3 - index
    H.equal(screen.controls["bwatchSet"..other],nil)
    H.equal(screen.controls["twatchEvade"..other]:GetString(),"遇敌只避险")
    screen.controls.blaterPost.onclick()
    H.equal(screen.watch_post, station.GUID)
    screen.controls["bwatchSet"..index].onclick()
    local request = require("json").decode(env.request.args[1])
    H.equal(env.request.id, "PC_UI_GUARD_DUTY")
    H.equal(request.args.post, station.GUID)
    H.equal(request.args.enabled, true)
    H.equal(request.pal_id, pig.components.pal_genetics.id)
    env.rpc[env.request.id](p, env.request.args[1])
    local response = require("json").decode(env.sent.args[1])
    H.equal(response.ok,true)
    H.equal(pig.components.pal_worker.guard_anchor,station)
    screen:UpdateSnapshot(response.snapshot)
    H.equal(screen.controls["bwatchSet"..index].pc_caption,"解除值守")
    response.snapshot.pals[index].owned=false
    response.snapshot.guard_posts={}
    screen:UpdateSnapshot(response.snapshot)
    H.equal(screen.watch_post,nil)
    H.equal(screen.controls["bwatchSet"..index],nil)
    H.equal(network.Validate("guard_duty",{enabled=false,post=station.GUID}),false)
    H.equal(network.Validate("guard_duty",{enabled=true,post=-1}),false)
    H.equal(network.Validate("guard_duty",{enabled=true,post="1"}),false)
end)

H.test("T12: battle stock sends frozen per-purpose settings and abandons a revoked pending box", function()
    local env = environment()
    require("ui_support")()
    local p = ThePlayer
    local inst, base = S.base(p,3)
    local box = S.box(p,base)
    box.components.container:GiveItem(S.item("silk",4))
    assert(require("palcraft/battle_supply").Configure(base,p,box,"guard","auto",2))
    local management = require("palcraft/management")
    local function current() return management.BuildCampSnapshot(inst,p) end
    local data=current()
    local screen=require("screens/palmanagementscreen")(data,"battle_stock")
    screen.controls.bsupplyPurpose2.onclick()
    H.equal(screen.controls.tleft2:GetString(),"余量 2 · 守营留 2")
    screen.controls.bmore.onclick()
    screen.controls.bpolicy2.onclick()
    H.equal(screen.pending.args.limit,3)
    H.equal(screen.controls.bsupplyPurpose1.onclick(),false)
    H.equal(screen.controls.bmore.onclick(),false)
    screen:UpdateSnapshot(current())
    H.equal(screen.pending.args.purpose,"adventure")
    screen.controls.bconfirmYes.onclick()
    H.equal(env.request.id,"PC_UI_SUPPLY_POLICY")
    local request=require("json").decode(env.request.args[1])
    H.equal(request.args.box_id,data.warehouses[1].id)
    H.equal(request.args.purpose,"adventure")
    H.equal(request.args.mode,"manual")
    H.equal(request.args.limit,3)
    env.rpc[env.request.id](p,env.request.args[1])
    local response=require("json").decode(env.sent.args[1])
    H.equal(response.ok,true)
    local rules=response.snapshot.warehouses[1].battle
    H.equal(rules.guard.mode,"auto")
    H.equal(rules.adventure.mode,"manual")
    TheFrontEnd.active = screen
    env.clientrpc.PC_UI_RESULT(unpack(env.sent.args))
    screen.controls.bpolicy3.onclick()
    H.equal(screen.pending.args.mode,"auto")
    box.components.pal_storage_owner.auto=false
    screen:UpdateSnapshot(current())
    H.equal(screen.pending,nil)
    H.equal(screen.controls.bconfirmYes,nil)
    H.equal(screen.controls.bpolicy3.onclick(),false)
    for _, patch in ipairs({{limit=0},{limit=21},{purpose="all"},{mode="free"},{extra=true}}) do
        local args={box_id="store",box_guid=box.GUID,purpose="guard",mode="auto",limit=3}
        for k,v in pairs(patch) do args[k]=v end
        H.equal(network.Validate("supply_policy",args),false)
    end
end)
H.test("T12: native warehouse buttons authorize only owned boxes and replicate their state", function()
    local env = environment() local p = S.player() local inst, base = S.base(p, 3) local box = S.box(p, base)
    for _, fn in ipairs(env.post.treasurechest) do fn(box) end
    box:SyncPalWarehouse() H.equal(box._pc_base:value(), base.id) H.equal(box._pc_authorized:value(), true)
    local ui = require("palcraft/ui_actions")
    H.equal(ui.Handle(p, "warehouse_authorize", { base_id = base.id, args = { box_guid = box.GUID, enabled = false } }) ~= nil, true)
    H.equal(box._pc_authorized:value(), false)
    H.equal(ui.Handle(S.player("KU_other"), "warehouse_rename", { args = { box_guid = box.GUID, name = "stolen" } }), nil)
end)
H.test("T12: upgrade snapshot enables a material-ready next level and UI work accepts camp area", function()
    local p = S.player() local inst, base = S.base(p, 1)
    for _, row in ipairs({ { "boards", 6 }, { "cutstone", 4 }, { "goldnugget", 4 } }) do p.components.inventory:GiveItem(S.item(row[1], row[2])) end
    local data = require("palcraft/management").BuildCampSnapshot(inst, p) H.equal(data.upgrade.available, true)
    H.equal(base:Upgrade(p), true) H.equal(base.level, 2)
    local pet = S.pet("pigman", p)
    local response = require("palcraft/ui_actions").Handle(p, "work_plan", { base_id = base.id, pal_id = pet.components.pal_genetics.id,
        args = { role = "chop", area_id = base.id, transport = "self" } })
    H.equal(response ~= nil, true) H.equal(pet.components.pal_worker.plan.role, "chop")
end)
local function swap_scene()
    local p = S.player() local inst, base = S.base(p, 4)
    local boxinst = S.spawn("pc_pal_archive") local box = boxinst.components.pal_archive box.owner = p.userid
    local sphere, capture = S.sphere(p, nil, S.data(p.userid, "hound")) H.equal(capture:Release(p), true)
    local previous = capture.binding.id
    require("palcraft/registry").Pal(previous).components.pal_worker:SetFollowOnly(true)
    S.advance(8)
    local nextdata = S.data(p.userid, "beefalo")
    box.serial, box.entries = 1, { { id = "case-1", prefab = "pc_bait_sphere", record = nextdata } }
    H.equal(box:Act(p, "squad_save", { slot = 1, members = { nextdata.id } }), true)
    return p, base, box, capture, previous, nextdata
end
H.test("T12: whole-team swap stores outgoing companions and retires their shells atomically", function()
    local p, base, box, capture, previous, nextdata = swap_scene()
    H.equal(box:Act(p, "squad_swap", { slot = 1 }), true)
    H.equal(require("palcraft/registry").Pal(previous), nil)
    H.equal(capture.inst:IsValid(), false) H.equal(#box.entries, 1) H.equal(box.entries[1].record.id, previous)
    H.equal(require("palcraft/registry").Pal(nextdata.id) ~= nil, true)
    H.equal(require("palcraft/registry").CountFollowing(p.userid), 1)
end)
H.test("T12: failed whole-team delivery retains outgoing pet, shell and incoming archive entry", function()
    local p, base, box, capture, previous, nextdata = swap_scene()
    local give = p.components.inventory.GiveItem
    p.components.inventory.GiveItem = function(self, item, ...)
        local link = item.components.pal_capture and item.components.pal_capture.binding
        if link and link.id == nextdata.id then return false end
        return give(self, item, ...)
    end
    H.equal(box:Act(p, "squad_swap", { slot = 1 }), false)
    H.equal(require("palcraft/registry").Pal(previous) ~= nil, true)
    H.equal(require("palcraft/registry").Pal(nextdata.id), nil)
    H.equal(capture.inst.components.inventoryitem.owner, p)
    H.equal(#box.entries, 1) H.equal(box.entries[1].record.id, nextdata.id)
    H.equal(base.squad_busy, nil) H.equal(capture._busy, nil)
end)
H.test("T12: single active companion stores through its matching shell and preserves its record", function()
    local p, base, box, capture, previous = swap_scene()
    H.equal(box:Act(p, "archive_store", { entry_id = previous }), true)
    H.equal(require("palcraft/registry").Pal(previous), nil) H.equal(capture.inst:IsValid(), false)
    H.equal(box.entries[2].record.id, previous)
end)
H.test("T12: warehouse min/max values chosen in the UI survive v4 save and load", function()
    local p = S.player() local _, base = S.base(p, 3) local inst = S.box(p, base)
    local c = inst.components.pal_storage_owner c.reserve, c.limit = 10, 130
    local data = c:OnSave() local loaded = require("components/pal_storage_owner")(S.entity("treasurechest"))
    loaded:OnLoad(data) H.equal(loaded.reserve, 10) H.equal(loaded.limit, 130)
end)
H.test("T12: warehouse actions target only a visible box, refresh preserves a valid confirmation", function()
    environment()
    require("ui_support")()
    local data = {warehouses={}, pals={}}
    for i=1,5 do
        data.warehouses[i]={id="box"..i,guid=i,name="箱"..i,authorized=true,can_edit=true}
    end
    local screen = require("screens/palmanagementscreen")(data,"warehouse")
    screen.controls.bbox_pageNext.onclick()
    H.equal(screen.selected_box,"box5")
    screen.controls.bauthorize.onclick()
    H.equal(screen.pending.args.box_guid,5)
    H.equal(screen.controls.bbox_pagePrev.onclick(),false)
    screen:Send("refresh")
    screen:UpdateSnapshot(data)
    H.equal(screen.pending.args.box_guid,5)
    data.warehouses[5]=nil
    screen:UpdateSnapshot(data)
    H.equal(screen.pending,nil)
    H.equal(screen.selected_box,"box1")
    data.warehouses={}
    screen:UpdateSnapshot(data)
    H.equal(screen.controls.bauthorize,nil)
end)
H.test("T12: nursery uses real slots and freezes costs until cancellation or invalidation", function()
    environment()
    require("ui_support")()
    local nursery={id="nest",plan=1,ready=true,parents={
        {id="left",slot=1,name="小火",species_id="firehound",abilities={"tough_claws","keen"}},
        {id="right",slot=2,name="小冰",species_id="icehound",abilities={}}}}
    local data={pals={},nursery=nursery,facility_id="nest"}
    local screen=require("screens/palmanagementscreen")(data,"facilities")
    screen.controls.bnurseryStart.onclick()
    H.equal(screen.controls.binheritTrait1.onclick(),false)
    H.equal(screen.pending.args.parent1,"left")
    H.equal(screen.pending.args.advanced,false)
    H.equal(network.Validate("nursery_start",screen.pending.args),true)
    screen.nursery_draft.advanced=true
    H.equal(screen.pending.args.advanced,false)
    screen.nursery_draft.advanced=false
    screen:Send("refresh")
    screen:UpdateSnapshot(data)
    H.equal(screen.pending.args.parent2,"right")
    nursery.advanced=true
    screen:UpdateSnapshot(data)
    H.equal(screen.pending,nil)
    screen.controls.bnurseryStart.onclick()
    H.equal(screen.pending.args.advanced,true)
    nursery.locked=true
    screen:UpdateSnapshot(data)
    H.equal(screen.pending,nil)
    H.equal(screen.controls.bnurseryStart.onclick(),false)
end)
H.test("T12: compare uses real peers and locked growth branches still show requirements", function()
    environment()
    require("ui_support")()
    local function has(node, value)
        if type(node.text)=="string" and node.text:find(value,1,true) then return true end
        for child in pairs(node.children or {}) do if has(child,value) then return true end end
        return false
    end
    local function row(level)
        local pet = S.pet("hound", ThePlayer, level)
        return require("palcraft/snapshot").Pal(pet.components.pal_companion:GetRecord(),pet,ThePlayer)
    end
    local a,b=row(1),row(5)
    b.name="同职测试伙伴"
    local profile=require("widgets/pccompanionprofile")(a)
    profile.tab=3
    profile:SetPal(a,{pals={a,b}})
    H.equal(has(profile.content,b.name),true)
    b.role="different"
    profile:Render()
    H.equal(has(profile.content,b.name),false)
    H.equal(a.can_evolve,false)
    H.equal(a.evolve_reason,"升到 Lv.12")
    profile.tab=2
    profile:OpenDrawer("evolution")
    H.equal(has(profile.content,"升到 Lv.12"),true)
    H.equal(has(profile.content,"确认变身"),false)
    a.shiny=true
    profile:Render()
    H.equal(has(profile.content,"?"),true)
    profile:SetPal(a,{encyclopedia={hound={forms={pack_leader=true,flame_wolf=true}}}})
    local art={}
    local content = next(profile.content.children)
    for tile in pairs(content.children) do
        for child in pairs(tile.children) do
            if child.name=="WoodcutCompanionPortrait" then art[child.image.texture]=true end
        end
    end
    H.equal(art["pc_pet_hound_alpha.tex"],true)
    H.equal(art["pc_pet_evo_hound_flame_wolf.tex"],true)
    H.equal(a.shiny,true)
end)
H.test("T12: existing sightings stay sightings, collection is per owner and survives saves", function()
    local loop = require("palcraft/pal_world_loop")
    local society = TheWorld.components.pal_society
    local player = S.player()
    local user = player.userid
    society:OnLoad({version=4,species_seen={[user]={hound=true}}})
    H.equal(loop.HasSeenSpecies(user,"hound"),true)
    H.equal(society.collection[user],nil)
    local data=S.data(user,"hound",12)
    data.shiny=true
    H.equal(loop.RememberCompanion(data),true)
    local other=S.data("KU_second","hound",1)
    loop.RememberCompanion(other)
    local save=society:OnSave()
    society.collection={}
    society:OnLoad(save)
    local page=society.collection[user].hound
    H.equal(page.shiny,true)
    H.equal(page.owned,true)
    H.equal(page.forms[data.form],true)
    H.equal(society.collection[other.owner].hound.shiny,nil)
    H.equal(society.collection[other.owner].hound.evolved,nil)
    loop.RememberCompanion(S.data(user,"hound",1))
    H.equal(page.shiny,true)
    H.equal(page.forms[data.form],true)
end)

H.test("T12: single-page journal filters and preview buttons never award a collection mark", function()
    environment()
    require("ui_support")()
    local seen={hound={},pigman={owned=true}}
    local data={pals={},encyclopedia=seen}
    local journal=require("screens/palmanagementscreen")(data,"encyclopedia")
    H.equal(journal.controls.bdexCard27~=nil,true)
    journal.controls.bdexCard2.onclick()
    H.equal(journal.dex_selected,"beefalo")
    assert(journal.controls.tclueTitle and not seen.beefalo)
    journal.controls.bdexCard3.onclick()
    H.equal(journal.dex_selected,"hound")
    journal.controls.bform6.onclick()
    H.equal(journal.dex_form,6)
    H.equal(journal.controls.pspecimen,nil)
    H.equal(journal.controls.unknownspecimen~=nil,true)
    H.equal(journal.controls.pthumb6,nil)
    H.equal(seen.hound.shiny,nil)
    H.equal(seen.hound.owned,nil)
    seen.hound.shiny=true
    journal:Render()
    H.equal(journal.controls.unknownspecimen,nil)
    H.equal(journal.controls.pspecimen.data.stage,"stage1")
    seen.hound.shiny_evolved=true
    journal:Render()
    H.equal(journal.controls.pspecimen.data.stage,"evolved")
    journal.controls.bdexFilter4.onclick()
    H.equal(journal.dex_selected,"beefalo")
    assert(journal.controls.tclueTitle and not seen.beefalo)
    journal.controls.bdexFilter1.onclick()
    H.equal(journal.dex_form,1)
    H.equal(journal.controls.bdexCard27~=nil,true)
end)
H.test("T12: displayed supply horizons match applied production goals", function()
    environment()
    require("ui_support")()
    local inst,base=S.base(ThePlayer,2)
    local l=require("palcraft/logistics")
    TheWorld.state.cycles=3
    for day=1,3 do
        base.ledger[day]={day=day,complete=true,observed_from_start=true,received={},produced={},used={charcoal=6}}
    end
    local data=require("palcraft/management").BuildCampSnapshot(inst,ThePlayer)
    local screen=require("screens/palmanagementscreen")(data,"warehouse")
    screen.controls.bpreset2.onclick()
    for i,days in ipairs({3,5,15}) do
        screen.controls["bstockHorizon"..i].onclick()
        screen.controls.bstockApply.onclick()
        l.ApplySupply(base,"winter",days)
        H.equal(screen.controls.tpresetCount1:GetString(),"0  /  "..days*6)
        H.equal(base.production_targets.charcoal,days*6)
        H.equal(base.supply_days,days)
        screen:Back()
    end
    H.equal(base.production_targets.log,160)
    base.production_targets.rocks=0
    H.equal(base:ProductRoom("rocks"),0)
    H.equal(l.FreshMealGap(16,20,20),4)
    H.equal(l.FreshMealGap(16,24,20),0)
    H.equal(l.FreshMealGap(16,8,0),0)
    screen.controls.bpreset3.onclick()
    H.equal(screen.controls.tstockItem1:GetString():find("治疗药膏",1,true)~=nil,true)
end)
H.test("T12: industry quotes are level-local, persistent and never grant boss kills",function()
    environment()
    require("ui_support")()
    local player=ThePlayer
    local inst,base=S.base(player,2)
    local progress=require("palcraft/camp_progress")
    local function supply()
        local quote=base:UpgradeQuote(player.userid,"industry")
        for name,n in pairs(quote.materials) do player.components.inventory:GiveItem(S.item(name,n)) end
    end
    local function upgrade(to)
        local args={level=to,route="industry"}
        H.equal(network.Validate("terminal_upgrade",args),true)
        return require("palcraft/ui_actions").Handle(player,"terminal_upgrade",{base_id=base.id,args=args})
    end
    H.equal(network.Validate("terminal_upgrade",{level=3,route="invented"}),false)
    H.equal(base:UpgradeQuote(player.userid).boss_ready,false)
    progress.Plant(base,"1:2")
    progress.Output(base,"harvest","carrot","4:5")
    progress.Deposit(base,"carrot")
    H.equal(progress.Quote(base).boss_ready,false)
    progress.Output(base,"harvest","carrot","1:2")
    H.equal(progress.Quote(base).boss_ready,false)
    progress.Deposit(base,"carrot")
    H.equal(progress.Quote(base).boss_ready,true)
    H.equal(upgrade(3),nil)
    H.equal(base.level,2)
    local save=base:OnSave()
    base.industry=nil
    base:OnLoad(save)
    supply()
    local data=require("palcraft/management").BuildCampSnapshot(inst,player)
    H.equal(data.industry_upgrade.available,true)
    local screen=require("screens/palmanagementscreen")(data,"upgrade")
    screen.controls.bpath2.onclick()
    H.equal(screen.controls.bdoUpgrade.onclick(),false)
    screen.controls.bpath1.onclick()
    screen.controls.bdoUpgrade.onclick()
    H.equal(screen.pending.args.level,3)
    H.equal(screen.pending.args.route,"industry")
    H.equal(upgrade(3)~=nil,true)
    H.equal(base.level,3)
    for _=1,5 do progress.Deposit(base,"berries") end
    H.equal(progress.Quote(base).boss_ready,false)
    progress.Output(base,"gather","berries")
    progress.Output(base,"chop","log")
    progress.Output(base,"cooked","meatballs")
    H.equal(progress.Quote(base).boss_ready,false)
    progress.Deposit(base,"berries")
    progress.Process(base,{berries=3},"meatballs")
    supply()
    H.equal(upgrade(3),nil)
    H.equal(base.level,3)
    H.equal(upgrade(4)~=nil,true)
    H.equal(base.level,4)
    progress.Output(base,"harvest","carrot","1:2")
    progress.Deposit(base,"carrot")
    progress.Fed(base,"carrot")
    progress.Output(base,"mine","rocks")
    progress.Deposit(base,"rocks")
    progress.Process(base,{rocks=3},"cutstone")
    supply()
    H.equal(upgrade(5),nil)
    local district=require("palcraft/pal_district")
    local evaluate=district.EvaluateBase
    district.EvaluateBase=function() base.district_cache={active={"a","b","c"}} return base.district_cache end
    local ok=upgrade(5)
    district.EvaluateBase=evaluate
    H.equal(ok~=nil,true)
    H.equal(base.level,5)
    H.equal(base:WorkerLimit(),20)
    H.equal(base:FollowerLimit(),3)
    H.equal(require("palcraft/pal_world_loop").HasDefeated(player.userid,"stalker_atrium"),false)
end)
return { environment = environment, swap_scene = swap_scene }
