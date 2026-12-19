local ecology = require("palcraft/ecology")
local species = {}
local function budget(production, combat)
    assert(production >= 0 and combat >= 0 and production + combat <= 200)
    return { production = production, combat = combat, support = 200 - production - combat }
end
local function form(id, name, role, aptitude, conditions)
    local value = conditions or {}
    value.id, value.name, value.role, value.aptitude = id, name, role, aptitude
    return value
end
-- Rift species share the base species' stat budget and level curve.
local function add(id, name, element, health, damage, role, aptitude, jobs, pack, cargo, bank, build, forms, extra)
    local d = extra or {}
    d.id, d.name, d.element, d.health, d.damage = id, name, element, health, damage
    d.primary, d.aptitude, d.work_roles, d.skills = role, aptitude, jobs, jobs
    d.pack, d.cargo, d.bank, d.build = pack, cargo, bank, build
    d.forms, d.tier, d.budget = forms, d.faction and 4 or 1, "standard"
    d.prefab = id == "grassgekko" and "pc_grassgekko" or "pc_pal_" .. id
    d.assets = d.assets or { bank }
    d.idle, d.walk, d.run, d.attack = d.idle or "idle", d.walk or "walk_loop", d.run or "run_loop", d.attack or "atk"
    d.ecology = ecology.Get(id)
    d.diet, d.activity = d.ecology.diet, d.ecology.activity
    d.default_mode = d.default_mode or (role == "guard" and "combat" or "work")
    d.can_fight = not d.noncombatant
    d.combat_role = d.noncombatant and "none" or d.combat_role or (jobs.guard and "attack" or "auxiliary")
    d.ability = d.ability or {}
    species[id] = d
end
add("pigman", "猪人", "grass", 250, 28, "chop", budget(140, 60), { chop = 3, haul = 2, guard = 2 }, { 2, 4, 6 }, 20, "pigman", "pig_build", {
    form("forest_foreman", "林场领班", "chop", budget(170, 30)),
    form("moon_pig", "月光狂猪", "guard", budget(60, 140), { fullmoon = true, catalyst_any = { "moonrocknugget", "purebrilliance" }, faction = "lunar", combat_role = "attack" }),
}, { family = "pig", mark_height = 2.9 })
add("rabbit", "兔子", "grass", 120, 12, "gather", budget(140, 30), { gather = 3, haul = 1 }, { 1, 2, 3 }, 12, "rabbit", "rabbit_build", {
    form("bush_scout", "灌丛斥候", "gather", budget(135, 20)),
}, { family = "rabbit", mark_height = 1.55 })
add("grassgekko", "草蜥蜴", "grass", 150, 14, "plant", budget(180, 20), { plant = 3, water = 1, haul = 1 }, { 1, 2, 3 }, 12, "grassgecko", "grassgecko", {
    form("seedling_keeper", "育苗师", "plant", budget(180, 20)),
}, { family = "plant", mark_height = 2.35 })
add("otter", "水獭", "ice", 200, 22, "harvest", budget(130, 50), { harvest = 3, fish = 3 }, { 2, 4, 6 }, 18, "otter_basics", "otter_build", {
    form("paddy_reaper", "水田收割手", "harvest", budget(160, 30)),
    form("pond_fisher", "塘边渔夫", "fish", budget(145, 25), { bond = 75 }),
}, { family = "otter", mark_height = 2.4, aquatic = true })
add("hound", "猎犬", "dark", 220, 32, "guard", budget(20, 180), { guard = 3 }, { 1, 2, 2 }, 0, "hound", "hound_ocean", {
    form("pack_leader", "群猎头犬", "guard", budget(25, 175)),
    form("flame_wolf", "炽焰狼王", "guard", budget(20, 180), { materials = { redgem = 1 }, element = "fire" }),
    form("shadow_hound", "暗影冥犬", "guard", budget(20, 175), { materials = { horrorfuel = 1 }, faction = "shadow" }),
    form("lunar_wolf", "月辉雪狼", "guard", budget(20, 170), { catalyst_any = { "purebrilliance", "bluegem" }, element = "ice", faction = "lunar" }),
}, { family = "hound", ability = { guard = true }, mark_height = 2.7 })
add("firehound", "火猎犬", "fire", 230, 34, "kindle", budget(60, 140), { kindle = 3, smelt = 1, guard = 3 }, { 1, 2, 4 }, 16, "hound", "hound_red_ocean", {
    form("hearth_chef", "灶火大厨", "kindle", budget(150, 50), { materials = { redgem = 1 } }),
    form("ash_hound", "灰烬猎犬", "guard", budget(30, 170)),
}, { family = "hound", ability = { thermal = "warm" }, combat_pack = { 1, 2, 2 }, mark_height = 2.7 })
add("icehound", "冰猎犬", "ice", 230, 30, "extinguish", budget(80, 120), { extinguish = 3, cool = 2, guard = 3 }, { 1, 2, 4 }, 16, "hound", "hound_ice_ocean", {
    form("frost_inspector", "冰霜巡查员", "extinguish", budget(150, 50), { materials = { bluegem = 1 } }),
    form("frost_fang", "霜牙猎犬", "guard", budget(40, 160)),
}, { family = "hound", ability = { thermal = "cold" }, combat_role = "control", combat_pack = { 1, 2, 2 }, mark_height = 2.7 })
add("penguin", "冰企鹅", "ice", 170, 16, "cool", budget(150, 30), { cool = 3 }, { 1, 2, 4 }, 14, "penguin", "penguin_build", {
    form("icehouse_keeper", "冰窖看守", "cool", budget(170, 20)),
}, { family = "bird", mark_height = 2.3 })
add("rocky", "石虾", "rock", 420, 30, "mine", budget(100, 100), { mine = 3, haul = 1, guard = 3 }, { 2, 4, 6 }, 24, "rocky", "rocky", {
    form("rock_miner", "破岩矿工", "mine", budget(150, 50)),
    form("rock_guard", "岩盾卫士", "guard", budget(40, 160), { materials = { marble = 1 } }),
    form("enlightened_lobster", "启迪晶虾", "guard", budget(40, 150), { materials = { purebrilliance = 1, moonglass_charged = 1 }, faction = "lunar" }),
}, { family = "rock", combat_role = "guard", combat_pack = { 1, 2, 2 }, speed = 3, mark_height = 3.9 })
add("rook", "发条战车", "rock", 400, 36, "chop", budget(90, 110), { chop = 3, guard = 3 }, { 2, 4, 6 }, 28, "rook", "rook_build", {
    form("heavy_pathfinder", "重装开路机", "chop", budget(145, 55)),
    form("iron_rook", "铁壁战车", "guard", budget(35, 165), { materials = { gears = 1, marble = 1 } }),
    form("shadow_rook", "暗影战车", "guard", budget(30, 170), { materials = { horrorfuel = 1, dreadstone = 1 }, faction = "shadow" }),
}, { family = "clockwork", combat_role = "guard", combat_pack = { 1, 2, 2 }, mark_height = 5 })
add("spider_warrior", "蜘蛛战士", "dark", 240, 30, "guard", budget(20, 180), { guard = 3 }, { 1, 2, 2 }, 0, "spider", "spider_warrior_build", {
    form("web_sentry", "织网伏兵", "guard", budget(30, 170)),
    form("void_spider", "虚空织网蛛", "guard", budget(20, 180), { materials = { horrorfuel = 1, voidcloth = 1 }, faction = "shadow" }),
}, { family = "spider", combat_role = "control", mark_height = 2.5 })
add("tallbird", "高脚鸟", "rock", 300, 38, "guard", budget(60, 140), { guard = 3, harvest = 3 }, { 1, 2, 2 }, 16, "tallbird", "ds_tallbird_basic", {
    form("watchtower_guard", "瞭望卫士", "guard", budget(30, 160)),
    form("field_patroller", "田间巡守", "harvest", budget(135, 65)),
}, { family = "bird", work_pack = { 1, 2, 4 }, mark_height = 5.1 })
add("leif", "迷你树精", "grass", 340, 26, "tend", budget(125, 75), { water = 3, tend = 3 }, { 1, 2, 4 }, 18, "leif", "leif_build", {
    form("ancient_warden", "古木守林者", "tend", budget(145, 55)),
}, { family = "plant", speed = 3, mark_height = 3.9 })
add("lavae", "小火龙蝇", "fire", 260, 36, "smelt", budget(100, 100), { smelt = 3, kindle = 2, guard = 3 }, { 1, 2, 4 }, 18, "lavae", "lavae", {
    form("furnace_master", "熔炉大师", "smelt", budget(155, 45), { materials = { redgem = 1 } }),
    form("blazing_dragonfly", "炽翼龙蝇", "guard", budget(45, 155)),
}, { family = "lavae", ability = { thermal = "warm" }, combat_pack = { 1, 2, 2 }, mark_height = 2.4 })
add("frostfirehound", "冰火变种猎犬", "fire", 250, 26, "kindle", budget(125, 55), { kindle = 3, cool = 3 }, { 1, 2, 4 }, 16, "hound", "hound_ocean", {
    form("dual_temperature_keeper", "双温看守", "kindle", budget(150, 35)),
}, { family = "hound", elements = { "fire", "ice" }, rare = true, bred_only = true, ability = { thermal = "adaptive" }, mark_height = 2.7 })
add("bunnyman", "兔人", "grass", 240, 24, "harvest", budget(130, 70), { harvest = 3, tend = 2 }, { 2, 4, 6 }, 18, "manrabbit", "manrabbit_build", {
    form("moon_gardener", "月下园丁", "harvest", budget(155, 45)),
}, { family = "rabbit", mark_height = 3.2 })
add("beefalo", "皮弗娄牛", "rock", 480, 30, "haul", budget(100, 100), { haul = 3, farm = 1, guard = 3 }, { 6, 9, 12 }, 40, "beefalo", "beefalo_build", {
    form("caravan_leader", "商队头牛", "haul", budget(155, 45)),
    form("iron_horn_guard", "铁角护卫", "guard", budget(45, 155), { bond = 75 }),
}, { family = "beefalo", combat_role = "guard", combat_pack = { 1, 2, 2 }, ability = { cargo = true }, mark_height = 4.4 })
add("mole", "鼹鼠", "rock", 160, 16, "mine", budget(140, 35), { mine = 2, haul = 1 }, { 1, 2, 3 }, 14, "mole", "mole_build", {
    form("vein_seeker", "探脉者", "mine", budget(140, 20)),
}, { family = "mole", mark_height = 1.55 })
add("crow", "乌鸦", "dark", 140, 14, "haul", budget(140, 30), { haul = 2, gather = 1 }, { 1, 2, 3 }, 10, "crow", "crow_build", {
    form("camp_courier", "营地信使", "haul", budget(155, 20)),
}, { family = "bird", mark_height = 1.6, walk = "walk", run = "walk" })
add("butterfly", "蝴蝶", "grass", 110, 10, "flower", budget(160, 0), { flower = 3, tend = 2, water = 1 }, { 1, 1, 2 }, 8, "butterfly", "butterfly_basic", {
    form("flower_rambler", "花田巡游者", "flower", budget(170, 0)),
}, { family = "insect", noncombatant = true, mark_height = 1.7, idle = "flight_cycle", walk = "flight_cycle", run = "flight_cycle" })
add("bee", "蜜蜂", "grass", 160, 16, "apiary", budget(100, 100), { apiary = 3, guard = 3 }, { 1, 2, 3 }, 12, "bee", "bee_build", {
    form("apiary_steward", "蜂场管家", "apiary", budget(160, 40)),
    form("holy_honey_healer", "圣蜜医蜂", "guard", budget(40, 160), { catalyst_any = { "royal_jelly" }, rescue = true, condition_any = true }),
}, { family = "bee", combat_role = "support", mark_height = 1.8, run = "walk_loop" })
add("lightninggoat", "伏特羊", "thunder", 300, 32, "guard", budget(70, 130), { guard = 3, haul = 3 }, { 1, 2, 2 }, 24, "lightning_goat", "lightning_goat_build", {
    form("thunder_king", "苍雷羊王", "guard", budget(30, 170), { thunderstorm = true }),
    form("mountain_carrier", "山地驮手", "haul", budget(145, 55)),
}, { family = "goat", combat_role = "control", work_pack = { 2, 4, 6 }, mark_height = 3.7 })
add("catcoon", "浣猫", "grass", 210, 22, "gather", budget(145, 40), { gather = 3, sort = 3 }, { 2, 4, 6 }, 16, "catcoon", "catcoon_build", {
    form("warehouse_steward", "仓库管家", "sort", budget(165, 25)),
}, { family = "catcoon", mark_height = 2.5 })
add("moonmoth", "月蛾", "grass", 160, 16, "guard", budget(60, 100), { guard = 3, tend = 3 }, { 1, 2, 3 }, 12, "butterfly", "butterfly_moon", {
    form("moonlight_moth", "月华灵蛾", "guard", budget(40, 110)),
}, { family = "insect", faction = "lunar", sphere = "pc_lunar_sphere", combat_role = "support", permanent_light = true,
    cleanse = { shadow_poison = true, acidrain = true }, idle = "flight_cycle", walk = "flight_cycle", run = "flight_cycle", mark_height = 1.8 })
add("saladmander", "沙拉蝾螈", "fire", 230, 32, "guard", budget(65, 135), { guard = 3, gather = 3 }, { 1, 2, 2 }, 16, "fruit_dragon", "fruit_dragon_build", {
    form("radiant_salamander", "炽辉蝾螈", "guard", budget(45, 155)),
}, { family = "salamander", faction = "lunar", sphere = "pc_lunar_sphere", work_pack = { 1, 2, 4 }, temperature_forms = true, mark_height = 2.4 })
add("shadow_monkey", "暗影猴", "dark", 220, 31, "guard", budget(75, 110), { guard = 3, haul = 3, sort = 3 }, { 1, 2, 2 }, 18, "kiki", "kiki_nightmare_skin", {
    form("void_monkey", "虚空影猴", "guard", budget(60, 120)),
}, { family = "monkey", faction = "shadow", sphere = "pc_void_sphere", work_pack = { 2, 4, 6 }, insanity_immune = true, rift_pickup = true, clear_lunarthralls = true, mark_height = 2.5 })
add("cave_bat", "洞穴蝙蝠", "dark", 210, 28, "guard", budget(20, 120), { guard = 3, explore = 3 }, { 1, 2, 3 }, 12, "bat", "bat_basic", {
    form("void_bat_king", "虚空蝠王", "guard", budget(20, 130)),
}, { family = "bat", faction = "shadow", sphere = "pc_void_sphere", combat_role = "control", night_lifesteal = 0.1, mark_veins = true, mark_height = 2.4, idle = "idle_loop", walk = "fly_loop", run = "fly_loop" })

-- Native bank, build and animation archives are distinct identifiers in DST.
local native = {
    pigman = { "SGpig", { "ds_pig_basic", "ds_pig_actions", "ds_pig_attacks", "pig_build" } },
    rabbit = { "SGrabbit", { "ds_rabbit_basic", "rabbit_build" } }, grassgekko = { "SGgrassgekko", { "grassgecko" } },
    otter = { "SGotter", { "otter_basic", "otter_basic_water", "otter_build" } },
    hound = { "SGhound", { "hound_basic", "hound_ocean" } }, firehound = { "SGhound", { "hound_basic", "hound_red_ocean" } },
    icehound = { "SGhound", { "hound_basic", "hound_ice_ocean" } }, frostfirehound = { "SGhound", { "hound_basic", "hound_ocean" } },
    penguin = { "SGpenguin", { "penguin", "penguin_build" } }, rocky = { "SGrocky", { "rocky" } },
    rook = { "SGrook", { "rook", "rook_build" } }, spider_warrior = { "SGspider", { "ds_spider_basic", "ds_spider_warrior", "spider_warrior_build" } },
    tallbird = { "SGtallbird", { "ds_tallbird_basic" } }, leif = { "SGLeif", { "leif_walking", "leif_actions", "leif_attacks", "leif_idles", "leif_build" } },
    lavae = { "SGlavae", { "lavae" } }, bunnyman = { "SGbunnyman", { "manrabbit_basic", "manrabbit_actions", "manrabbit_attacks", "manrabbit_build" } },
    beefalo = { "SGBeefalo", { "beefalo_basic", "beefalo_actions", "beefalo_build" } }, mole = { "SGmole", { "mole_basic", "mole_build" } },
    crow = { "SGbird", { "crow", "crow_build" } }, butterfly = { "SGbutterfly", { "butterfly_basic" } }, bee = { "SGbee", { "bee", "bee_build" } },
    lightninggoat = { "SGlightninggoat", { "lightning_goat_basic", "lightning_goat_actions", "lightning_goat_build" } },
    catcoon = { "SGcatcoon", { "catcoon_basic", "catcoon_actions", "catcoon_build" } },
    moonmoth = { "SGbutterfly", { "butterfly_basic", "butterfly_moon" } },
    saladmander = { "SGfruitdragon", { "fruit_dragon", "fruit_dragon_build", "fruit_dragon_ripe_build" } },
    shadow_monkey = { "SGmonkey", { "kiki_basic", "kiki_nightmare_skin" } }, cave_bat = { "SGbat", { "bat_basic" } },
}
local poses = {
    pigman = { "idle_loop", "walk_loop", "run_loop", "atk" }, rabbit = { "idle", "walk", "run", "hit" },
    grassgekko = { "idle_loop", "walk_loop", "run_loop", "tail_off" },
    bunnyman = { "idle_loop", "walk_loop", "run_loop", "atk" },
    hound = { "idle", "run_loop", "run_loop", "atk" }, firehound = { "idle", "run_loop", "run_loop", "atk" },
    icehound = { "idle", "run_loop", "run_loop", "atk" }, frostfirehound = { "idle", "run_loop", "run_loop", "atk" },
    otter = { "idle", "run_loop", "run_loop", "attack" }, rocky = { "idle_tendrils", "walk_loop", "walk_loop", "atk" },
    penguin = { "idle_loop", "walk", "slide_loop", "atk" },
    leif = { "idle_loop", "walk_loop", "walk_loop", "atk" }, lavae = { "idle", "walk_loop", "walk_loop", "atk" },
    mole = { "idle", "walk_loop", "walk_loop", "action" }, crow = { "idle", "hop", "flap_loop", "peck" },
    rook = { "idle", "walk_loop", "walk_loop", "atk" },
    spider_warrior = { "idle", "walk_loop", "walk_loop", "warrior_atk" }, tallbird = { "idle", "walk_loop", "walk_loop", "atk" },
    beefalo = { "idle_loop", "walk_loop", "run_loop", "atk" }, lightninggoat = { "idle_loop", "walk", "walk", "atk" },
    catcoon = { "idle_loop", "walk_loop", "walk_loop", "atk" }, shadow_monkey = { "idle_loop", "walk_loop", "walk_loop", "atk" },
    saladmander = { "idle_loop", "walk_loop", "run_loop", "attack" }, cave_bat = { "fly_loop", "fly_loop", "fly_loop", "atk" },
}
local ordered, wild = {}, { leif_sparse = "leif", moonbutterfly = "moonmoth", fruitdragon = "saladmander", bat = "cave_bat" }
for id, d in pairs(species) do
    d.wild_prefab = not d.bred_only and ({ moonmoth = "moonbutterfly", saladmander = "fruitdragon", shadow_monkey = "monkey", cave_bat = "bat" })[id] or nil
    if not d.bred_only then d.wild_prefab = d.wild_prefab or id end
    d.native_stategraph, d.assets = native[id][1], native[id][2]
    if poses[id] then d.idle, d.walk, d.run, d.attack = unpack(poses[id]) end
    if id == "beefalo" or id == "otter" or id == "lavae" or id == "shadow_monkey" then d.facings = 6 end
    if id == "saladmander" then d.hot_build = "fruit_dragon_ripe_build" end
    ordered[#ordered + 1] = id
    if not d.bred_only and id ~= "shadow_monkey" then wild[id] = id end
    for _, f in ipairs(d.forms) do f.scale, f.silhouette = 1.12, f.id end
end
table.sort(ordered)
local M = { All = species, Ordered = ordered }
function M.Get(id) return species[id] end
function M.Form(id, form_id)
    local d = species[id]
    for _, f in ipairs(d and d.forms or {}) do if f.id == form_id then return f end end
end
function M.FromWild(prefab, inst)
    if prefab == "monkey" and inst and ((inst.HasTag and inst:HasTag("nightmare")) or inst.is_nightmare) then return species.shadow_monkey end
    return species[wild[prefab]]
end
return M
