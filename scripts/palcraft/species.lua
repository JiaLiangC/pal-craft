local species = {
    grassgekko = { name = "草蜥蜴", family = "plant", tier = 1, prefab = "pc_grassgekko",
        bank = "grassgecko", build = "grassgecko", assets = { "grassgecko" },
        idle = "idle_loop", walk = "walk_loop", run = "run_loop", attack = "tail_off",
        health = 150, damage = 6, skills = { plant = 3, water = 1 } },
    rabbit = { name = "兔子", family = "rabbit", tier = 1,
        bank = "rabbit", build = "rabbit_build", assets = { "ds_rabbit_basic", "rabbit_build" },
        idle = "idle", walk = "walk", run = "run", attack = "idle",
        health = 25, damage = 2, skills = { gather = 2, haul = 1 } },
    otter = { name = "水獭", family = "otter", tier = 1,
        bank = "otter_basics", build = "otter_build", assets = { "otter_basic", "otter_build" },
        facings = 6,
        idle = "idle", walk = "run_loop", run = "run_loop", attack = "bite",
        health = 200, damage = 8, skills = { harvest = 3, haul = 1 } },
    hound = { name = "猎犬", family = "hound", tier = 1,
        adventure = "随行时侦测附近十二单位内的敌对生物，预警并护卫主人。", ability = { guard = true },
        bank = "hound", build = "hound_ocean", assets = { "hound_basic", "hound_ocean" },
        idle = "idle", walk = "run_loop", run = "run_loop", attack = "atk",
        health = 150, damage = 24, skills = { guard = 2 } },
    firehound = { name = "火猎犬", family = "hound", tier = 1,
        adventure = "随行时提供四单位内的温暖与夜间微光，饥饿或罢工时停止。", ability = { thermal = "warm" },
        bank = "hound", build = "hound_red_ocean", assets = { "hound_basic", "hound_red_ocean" },
        idle = "idle", walk = "run_loop", run = "run_loop", attack = "atk",
        health = 150, damage = 12, skills = { kindle = 3, smelt = 1 } },
    icehound = { name = "冰猎犬", family = "hound", tier = 1,
        adventure = "随行时提供四单位内的降温，饥饿或罢工时停止。", ability = { thermal = "cold" },
        bank = "hound", build = "hound_ice_ocean", assets = { "hound_basic", "hound_ice_ocean" },
        idle = "idle", walk = "run_loop", run = "run_loop", attack = "atk",
        health = 150, damage = 10, skills = { extinguish = 3, cool = 1 } },
    penguin = { name = "冰企鹅", family = "bird", tier = 2,
        bank = "penguin", build = "penguin_build", assets = { "penguin", "penguin_build" },
        idle = "idle_loop", walk = "walk", run = "walk", attack = "atk_pre",
        health = 150, damage = 6, skills = { cool = 3 } },
    rocky = { name = "石虾", family = "rock", tier = 2,
        bank = "rocky", build = "rocky", assets = { "rocky" },
        idle = "idle_loop", walk = "walk_loop", run = "walk_loop", attack = "atk",
        health = 600, damage = 18, speed = 3, skills = { mine = 3 } },
    rook = { name = "发条战车", family = "clockwork", tier = 2,
        bank = "rook", build = "rook_build", assets = { "rook", "rook_build" },
        idle = "idle", walk = "walk_loop", run = "walk_loop", attack = "atk",
        health = 700, damage = 24, scale = 0.7, skills = { chop = 3, mine = 1 } },
    spider_warrior = { name = "蜘蛛战士", family = "spider", tier = 2,
        bank = "spider", build = "spider_warrior_build", assets = { "ds_spider_basic", "ds_spider_warrior", "spider_warrior_build" },
        idle = "idle", walk = "walk_loop", run = "walk_loop", attack = "atk",
        health = 300, damage = 28, skills = { guard = 3 } },
    tallbird = { name = "高脚鸟", family = "bird", tier = 2,
        bank = "tallbird", build = "ds_tallbird_basic", assets = { "ds_tallbird_basic" },
        idle = "idle", walk = "walk_loop", run = "walk_loop", attack = "atk",
        health = 500, damage = 34, skills = { guard = 3, harvest = 1 } },
    leif = { name = "迷你树精", family = "plant", tier = 2,
        adventure = "浇水时，每 30 秒最多帮 3 格内的一棵幼树生长 10 秒。",
        bank = "leif", build = "leif_build", scale = 0.45,
        assets = { "leif_walking", "leif_actions", "leif_attacks", "leif_idles", "leif_build" },
        idle = "idle_loop", walk = "walk_loop", run = "walk_loop", attack = "atk", sleep = false,
        health = 500, damage = 12, speed = 3, skills = { water = 3, tend = 1 } },
    lavae = { name = "小火龙蝇", family = "lavae", tier = 2,
        bank = "lavae", build = "lavae", assets = { "lavae" },
        facings = 6,
        idle = "idle", walk = "walk_loop", run = "walk_loop", attack = "atk",
        health = 300, damage = 10, skills = { smelt = 3, kindle = 1 } },
    frostfirehound = { name = "冰火变种猎犬", family = "hound", tier = 3, rare = true,
        adventure = "随行时按主人体温切换温暖或降温；基地生火与制冷换岗无需调适。", ability = { thermal = "adaptive" },
        bank = "hound", build = "hound_ice_ocean", assets = { "hound_basic", "hound_ice_ocean" }, tint = { 1, 0.65, 0.7, 1 },
        idle = "idle", walk = "run_loop", run = "run_loop", attack = "atk",
        health = 300, damage = 14, skills = { kindle = 2, cool = 2 } },
    pigman = { name = "猪人", family = "pig", tier = 1,
        bank = "pigman", build = "pig_build", assets = { "ds_pig_basic", "ds_pig_actions", "ds_pig_attacks", "pig_build" },
        idle = "idle_loop", walk = "walk_loop", run = "run_loop", attack = "atk",
        health = 220, damage = 12, skills = { chop = 3, haul = 1 } },
    bunnyman = { name = "兔人", family = "rabbit", tier = 2,
        bank = "manrabbit", build = "manrabbit_build", assets = { "manrabbit_basic", "manrabbit_actions", "manrabbit_attacks", "manrabbit_build" },
        idle = "idle_loop", walk = "walk_loop", run = "run_loop", attack = "atk",
        health = 250, damage = 8, skills = { harvest = 3, tend = 1 } },
    beefalo = { name = "皮弗娄牛", family = "beefalo", tier = 2, scale = 0.75,
        adventure = "提供九格驮运空间；收纳或死亡时货物原地落下，不随球复制。", ability = { cargo = true },
        bank = "beefalo", build = "beefalo_build", assets = { "beefalo_basic", "beefalo_actions", "beefalo_build" },
        facings = 6,
        idle = "idle_loop", walk = "walk_loop", run = "run_loop", attack = "atk",
        health = 450, damage = 10, speed = 3, skills = { haul = 3 } },
    mole = { name = "鼹鼠", family = "mole", tier = 1,
        adventure = "跟在身边时会嗅探周围 6 格的矿石，提醒主人距离。发现不代表能开采。",
        bank = "mole", build = "mole_build", assets = { "mole_basic", "mole_build" },
        idle = "idle_under", walk = "idle_under", run = "idle_under", attack = "idle_under",
        health = 50, damage = 3, skills = { mine = 2 } },
    crow = { name = "乌鸦", family = "bird", tier = 1,
        bank = "crow", build = "crow_build", assets = { "crow", "crow_build" },
        idle = "idle", walk = "idle", run = "idle", attack = "idle",
        health = 40, damage = 2, skills = { haul = 2, gather = 1 } },
    butterfly = { name = "蝴蝶", family = "insect", tier = 1,
        bank = "butterfly", build = "butterfly_basic", assets = { "butterfly_basic" },
        idle = "idle_flight_loop", walk = "flight_cycle", run = "flight_cycle", attack = "evade", hit = "evade", sleep = false,
        health = 25, damage = 1, skills = { tend = 2, water = 1 } },
    bee = { name = "蜜蜂", family = "bee", tier = 1,
        adventure = "采蜜时，每 30 秒最多顺便照料 2 格内的一株作物。",
        bank = "bee", build = "bee_build", assets = { "bee", "bee_build" },
        idle = "idle", walk = "idle", run = "idle", attack = "atk",
        health = 50, damage = 3, skills = { apiary = 3 } },
    lightninggoat = { name = "伏特羊", family = "goat", tier = 2, scale = 0.8,
        bank = "lightning_goat", build = "lightning_goat_build", assets = { "lightning_goat_basic", "lightning_goat_actions", "lightning_goat_build" },
        idle = "idle_loop", walk = "walk", run = "walk", attack = "atk",
        health = 300, damage = 20, skills = { guard = 2, haul = 1 } },
    catcoon = { name = "浣猫", family = "catcoon", tier = 1,
        bank = "catcoon", build = "catcoon_build", assets = { "catcoon_basic", "catcoon_actions", "catcoon_build" },
        idle = "idle_loop", walk = "walk_loop", run = "walk_loop", attack = "atk",
        health = 150, damage = 6, skills = { gather = 3 } },
}

local mark_heights = {
    rabbit = 1.25, grassgekko = 1.4, crow = 1.5, mole = 1.1, bee = 1.8, butterfly = 1.7,
    beefalo = 2.7, tallbird = 3.8, rocky = 3.1, rook = 3, leif = 3.2, pigman = 2.6, bunnyman = 3,
}
for id, data in pairs(species) do
    data.mark_height = mark_heights[id]
    data.id = id
    data.prefab = data.prefab or "pc_pal_" .. id
    data.ecology = require("palcraft/ecology").Get(id)
    local best = 0
    for role, level in pairs(data.skills) do
        if level > best or (level == best and role < data.primary) then data.primary, best = role, level end
    end
end

local ordered = {}
for id in pairs(species) do ordered[#ordered + 1] = id end
table.sort(ordered)
local M = { All = species, Ordered = ordered }
function M.Get(id) return species[id] end
function M.FromWild(prefab)
    if prefab == "leif_sparse" then prefab = "leif" end
    local data = species[prefab]
    return data ~= nil and not data.rare and data or nil
end
return M
