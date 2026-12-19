local M = {}
M.Items = {
    purebrilliance="纯粹辉煌", horrorfuel="纯粹恐惧", moonglass_charged="充能月亮碎片",
    voidcloth="暗影碎布", dreadstone="绝望石", tallbirdegg="高脚鸟蛋", lavae_egg="龙蝇蛋",
    opalpreciousgem="彩虹宝石",
    log="原木", meatballs="肉丸", rocks="石头", seeds="种子", honey="蜂蜜", charcoal="木炭",
    goldnugget="金块", flint="燧石", cutgrass="草", twigs="树枝", boards="木板", rope="绳子",
    cutstone="石砖", nitre="硝石", ice="冰块", berries="浆果", berries_juicy="多汁浆果",
    nightmarefuel="噩梦燃料", livinglog="活木", moonglass="月亮碎片", moonrocknugget="月岩",
    royal_jelly="蜂王浆", royal_jellybean="糖豆", jellybean="糖豆", pinecone="松果", acorn="桦栗果",
    twiggy_nut="多枝树种", palmcone_seed="棕榈松果树芽", pondfish="淡水鱼", pondeel="鳗鱼",
    fish="鱼肉", meat="大肉", monstermeat="怪物肉", bonestew="炖肉汤", dragonpie="火龙果派",
    pierogi="饺子", kabobs="肉串", honeyham="蜜汁火腿", thulecite="铥矿", thulecite_pieces="铥矿碎片",
    silk="蜘蛛丝", pigskin="猪皮", beefalowool="牛毛", manure="便便", ash="灰烬", stinger="蜂刺",
    healingsalve="治疗药膏", papyrus="莎草纸", purplegem="紫宝石", bluegem="蓝宝石", redgem="红宝石",
    gears="齿轮", marble="大理石", carrot="胡萝卜", smallmeat="小肉", goldenshovel="黄金铲子",
    pc_pal_ration="伙伴饲料", pc_ley_essence="地脉精华", pc_season_core_spring="春季核心",
    pc_season_core_summer="夏季核心", pc_season_core_autumn="秋季核心", pc_season_core_winter="冬季核心",
}
function M.ItemName(prefab)
    return M.Items[prefab] or (STRINGS and STRINGS.NAMES and STRINGS.NAMES[prefab:upper()]) or prefab
end
M.SpeciesOrder = { "pigman", "beefalo", "hound", "firehound", "icehound", "bee", "rabbit", "grassgekko", "otter", "penguin", "rocky", "rook", "spider_warrior", "tallbird", "leif", "lavae", "frostfirehound", "bunnyman", "mole", "crow", "butterfly", "lightninggoat", "catcoon", "moonmoth", "saladmander", "shadow_monkey", "cave_bat" }
M.Species = {}
for i, name in ipairs({ "猪人", "皮弗娄牛", "猎犬", "火猎犬", "冰猎犬", "蜜蜂", "兔子", "草蜥蜴", "水獭", "冰企鹅", "石虾", "发条战车", "蜘蛛战士", "高脚鸟", "迷你树精", "小火龙蝇", "冰火变种猎犬", "兔人", "鼹鼠", "乌鸦", "蝴蝶", "伏特羊", "浣猫", "月蛾", "沙拉蝾螈", "暗影猴", "洞穴蝙蝠" }) do M.Species[M.SpeciesOrder[i]] = name end
M.Spheres = { shadow = "暗影球", bait = "诱饵球", dusk = "夜行球", heavy = "重锤球", void = "虚空球", brilliant = "辉煌球" }
M.Attributes = { fire = "火", ice = "冰", thunder = "雷", grass = "草", rock = "岩", dark = "暗", lunar = "月亮", shadow = "暗影", neutral = "无阵营" }
M.Stages = { cub = "幼崽", stage1 = "一阶", morphed = "成长蜕变", evolved = "正式进化", ascended = "裂隙升华" }
M.Personalities = { diligent = "勤勉", steady = "稳重", lively = "活泼", quiet = "安静", alert = "警觉", brave = "勇敢", cautious = "谨慎", gluttonous = "贪吃", nocturnal = "夜行", curious = "好奇", stubborn = "倔强", gentle = "温柔" }
M.PersonalityBubbles = { diligent = "这就接着干！", steady = "我在这里。", lively = "看我的新收获！", quiet = "嗯，陪着你。", alert = "前面有动静。", brave = "我来护着你！", cautious = "这里更安全。", gluttonous = "闻到好吃的了。", nocturnal = "天黑正精神。", curious = "那里是什么？", stubborn = "还差一点就好了。", gentle = "慢慢来，我陪你。" }
M.Traits = {}
local trait_ids = { "lumber_pro", "swift_foot", "huge_power", "frugal", "pickup", "iron_gut", "glutton", "early_bird", "gourmet", "night_owl", "lightning_rod", "ice_coat", "flame_body", "flower_veil", "sturdy", "tough_claws", "healer", "loyal_guard", "lunar_grace", "planar_bond" }
local trait_rows = {
    { "老林工", "伐木与采矿快 15%", "white" }, { "飞毛腿", "跑得快 15%", "white" },
    { "大力士", "多背 25% 货物，攻击高 10%", "blue" }, { "省力手", "干活少耗 20% 心情、15% 工具耐久", "white" },
    { "顺手拾遗", "路过同类散落物就顺手捎上", "white" }, { "铁胃", "吃生食和怪物肉不闹肚子", "white" },
    { "贪吃鬼", "干活和攻击强 20%，饭量多 25%", "blue" }, { "浅眠快充", "回窝睡觉恢复快 30%", "white" },
    { "美食家", "吃喜欢的菜后，当天干活快 15%", "purple" }, { "夜猫子", "黄昏和夜里干活快 15%", "blue" },
    { "避雷针", "雷雨不受惊，跑快 15%，雷伤减半", "purple" }, { "冷链皮毛", "不怕严寒，背包食物变质慢 25%", "blue" },
    { "耐热体魄", "不怕酷暑与炉火，能抗轻度灼烧", "blue" }, { "花间灵韵", "花田蜂箱附近干活快 15%，慢慢回心情", "blue" },
    { "铁壁", "生命多 15%，重击也不容易被打退", "blue" }, { "尖牙利爪", "攻击高 12%，更擅长破甲", "blue" },
    { "神医手", "治疗强 25%，有 25% 机会省一份蜂蜜", "purple" }, { "忠心护主", "主人半血时跑快 20%，立刻赶来护主", "purple" },
    { "月神眷顾", "月圆或月岛上全能力高 20%，不受月灵干扰", "gold" }, { "位面亲和", "普攻多 6 点位面伤害，更容易打穿裂隙护盾", "gold" },
}
for i, row in ipairs(trait_rows) do M.Traits[trait_ids[i]] = { name = row[1], effect = row[2], quality = row[3] } end
M.SkillOrder = { "work_chant", "chain_chop", "replant", "rock_breaker", "vein_scent", "bulk_haul", "urgent_delivery", "fresh_saddle", "gather_all", "camp_chef", "frugal_cook", "frost_firefight", "honey_care", "sample_sort", "pack_pounce", "shadow_fang", "flame_combo", "fire_storm", "cold_breath", "ice_smash", "thunder_interrupt", "thunder_call", "iron_charge", "rock_guard", "thorn_aura", "heavy_combo", "web_ambush", "honey_heal", "life_bloom", "agile_escape", "shadow_curtain", "despair_hammer", "void_assault", "abyss_bite", "enlightened_beam", "crystal_burst", "moon_stomp", "moon_shelter" }
M.SkillKinds = { life = "生活自动", active = "战斗主动", aura = "团队光环" }
local skill_rows = {
    { "干劲号子", "砍树快 18%，鼓舞 6 格内同伴", 0 }, { "连斧破木", "砍大树少挥两刀，顺手劈树根", 0 },
    { "顺手补种", "收完顺手把树种或种子种回去", 0 }, { "重锤碎石", "采矿快 20%，也能凿开高阶矿石", 0 },
    { "矿脉嗅觉", "优先找高产矿，15% 机会多掉一块", 0 }, { "大宗驮运", "顺路合并多箱货，装卸快 25%", 0 },
    { "急单飞奔", "送药和口粮时跑快 25%", 0 }, { "保鲜鞍囊", "背包里易腐食物变质速度减半", 0 },
    { "顺手归拢", "干活时顺手收起 4 格内散落物", 0 }, { "灶火掌勺", "烹饪冶炼快 20%，更容易做出香气菜", 0 },
    { "精打细算", "出锅出炉有 20% 机会省一份材料", 0 }, { "冰霜灭火", "自动扑灭火点，平日给冰箱保鲜", 0 },
    { "蜜香照料", "照料花田，采蜜不惊蜂", 0 }, { "样品整理", "照箱内样品归类，抢收月光碎片", 0 },
    { "群猎扑击", "扑向威胁主人的敌人并留下标记", 6 }, { "影牙破甲", "对高防或有标记敌人打出 135% 伤害", 8 },
    { "炽焰连袭", "连咬两次，烧蛛网不烧家", 7 }, { "烈焰风暴", "范围火焰爆发，融化冻结", 14 },
    { "寒流吐息", "减速 30%，潮湿普通怪会被冻结", 8 }, { "碎冰重击", "对减速或冻结敌人打出 150% 重击", 9 },
    { "雷鸣打断", "打断普通怪蓄力，雨天连锁三敌", 8 }, { "苍雷降临", "落雷麻痹敌人，削弱移动速度", 14 },
    { "铁角截击", "吸引 3 格内敌人，替低血队友分伤", 8 }, { "岩盾缩壳", "缩壳 4 秒减伤 60%，护住身后队友", 12 },
    { "反震荆棘", "受击反弹 20% 伤害并减速近敌", 0 }, { "连击重压", "震晕普通怪，击破护甲", 10 },
    { "织网伏击", "退路洒网减速 4 秒", 9 }, { "蜂蜜急救", "耗一份蜂蜜，给低血友军回 45% 血并解减速", 6 },
    { "生命绽放", "耗两份蜂蜜，为周围友军持续回血 6 秒", 16 }, { "灵动脱身", "低于 35% 血时后撤，3 秒内减伤 30%", 20 },
    { "暗影幕布", "6 秒位面护膜，挡一次重击的 40% 伤害", 18 }, { "绝望重锤", "暗影位面猛击，专破晶化护甲", 10 },
    { "虚空突袭", "化影闪弹道并背刺，对月亮多 25% 伤害", 9 }, { "深渊吞噬", "位面撕咬吸血 25%，破防 4 秒", 10 },
    { "启迪光束", "穿透月辉照亮黑暗，对暗影多 25% 伤害", 10 }, { "晶霜爆裂", "范围位面冰伤，获得临时冰盾", 12 },
    { "月震重踏", "位面震地，5 秒内抗击退并吸引敌人", 12 }, { "月华庇护", "驱散毒雾恐惧酸雨，回血并减位面伤 6 秒", 16 },
}
M.Skills = {}
for i, row in ipairs(skill_rows) do
    local kind = i <= 14 and "life" or (i == 25 or i == 29 or i == 31 or i == 38) and "aura" or "active"
    M.Skills[M.SkillOrder[i]] = { name = row[1], effect = row[2], cooldown = row[3], kind = kind }
end
M.GearOrder = { "craftsman", "saddlebag", "bell", "shield_collar", "fang_badge", "clover", "dragonscale_collar", "beequeen_crown", "scrap_cog", "dreadstone_collar", "void_fang", "brightshade_blade", "brilliant_collar", "lunar_cooler_bag" }
local gear_rows = {
    { "工匠齿轮", "干活更快", 1 }, { "大号驮包", "一次多背些货", 1 }, { "暖心铃铛", "陪伴与休息更舒心", 1 },
    { "坚盾项圈", "替前排挡伤", 1 }, { "尖牙徽章", "咬得更有力", 1 }, { "幸运四叶草", "收获时添些小幸运", 1 },
    { "龙鳞护甲项圈", "红金鳞甲抵挡强敌", 3, "dragonfly" }, { "蜂王蜜冠", "让治疗与照料更强", 3, "beequeen" },
    { "发条精工齿轮", "精密传动让工作更顺", 3, "scrappy_werepig" }, { "绝望石护领", "暗影护甲与自愈", 4, "nightmare_werepig" },
    { "虚空獠牙徽章", "暗影位面攻坚", 4, "fuelweaver" }, { "亮茄魔刃徽章", "月亮位面斩击", 4, "celestial_champion" },
    { "辉煌护甲项圈", "月辉护甲，免疫洞穴酸雨", 4, "celestial_champion" }, { "辉煌保鲜鞍囊", "月辉冷藏，守住远途口粮", 4, "celestial_champion" },
}
M.Gear = {}
for i, row in ipairs(gear_rows) do M.Gear[M.GearOrder[i]] = { name = row[1], effect = row[2], tier = row[3], boss = row[4] } end
M.DistrictOrder = { "golden_forest", "aroma_kitchen", "bee_garden", "recovery_court", "logistics_hub", "hearth_workshop" }
M.Districts = {
    golden_forest = { name = "黄金林场", need = "木牌、中转箱与猪牛完成一次交接", effect = "装卸快 25%，双方回 4 心情" },
    aroma_kitchen = { name = "香气厨房", need = "锅旁 4 格内冰箱、食材箱与一次出锅", effect = "60% 出香气菜，多回 5 心情、慢腐 15%" },
    bee_garden = { name = "蜜蜂花园", need = "蜂箱旁 5 格内四朵花、两块田与养蜂宠", effect = "采蜜顺带照料，每三次繁一朵花" },
    recovery_court = { name = "康复庭院", need = "温泉旁 4 格内改善窝与治疗宠接待伤员", effect = "恢复快 25%，清除雷雨受惊" },
    logistics_hub = { name = "物流中心", need = "主仓旁 5 格内三类授权箱与搬运理货", effect = "顺路配送，药品口粮急单快 20%" },
    hearth_workshop = { name = "炉火工坊", need = "熔炉旁 4 格内燃料箱、矿石箱与一次冶炼", effect = "冶炼快 15%，20% 返一份燃料" },
}
M.BossRows = {
    { "四季入门", "deerclops", "moosegoose", "antlion", "bearger" },
    { "荒野强敌", "dragonfly", "beequeen", "klaus", "scrappy_werepig" },
    { "暗影终局", "nightmare_werepig", "fuelweaver", "ink_blights", "great_worm" },
    { "月亮终局", "celestial_champion", "crystal_deerclops", "armored_bearger", "possessed_varg" },
}
M.Bosses = {}
local boss_names = { "独眼巨鹿", "鹿鸭", "蚁狮", "熊獾", "龙蝇", "蜂王", "克劳斯", "拾荒疯猪", "噩梦猪人", "远古织影者", "墨荒三煞", "巨大洞穴蠕虫", "天体英雄", "晶化巨鹿", "装甲熊獾", "附身座狼" }
local medals = { "破冬巨鹿", "驭雷鹿鸭", "平沙蚁狮", "御秋熊獾", "屠龙勇士", "御蜂先锋", "破锁寒冬", "废土开拓者", "绝望破壁", "斩影之证", "墨荒清道夫", "深渊征服者", "摘星者", "碎晶破冬", "撼月重甲", "月夜猎手" }
local boss_unlocks = { "碎冰重击、冬季核心", "苍雷降临、春季核心", "反震荆棘、夏季核心", "连击重压、秋季核心", "烈焰风暴、龙鳞项圈", "生命绽放、蜂王蜜冠", "灵动脱身", "发条精工齿轮", "绝望重锤、绝望石护领", "暗影幕布、虚空球与暗影升华", "虚空突袭", "深渊吞噬", "启迪光束、辉煌球与月亮升华", "晶霜爆裂", "月震重踏", "月华庇护" }
for row, list in ipairs(M.BossRows) do
    for col = 2, 5 do
        local i = (row - 1) * 4 + col - 1
        M.Bosses[list[col]] = { name = boss_names[i], medal = medals[i], unlock = boss_unlocks[i] }
    end
end
M.Roles = { chop = "伐木", mine = "采矿", gather = "采集", tend = "农田", fish = "钓鱼", cook = "烹饪", haul = "运输理货", guard = "守护", attack = "强攻", control = "牵制", support = "支援", auto = "自动分工" }
M.UI = { A01 = "野外捕捉", A02 = "球袋与伙伴指令", A03 = "战斗轮盘", B01 = "营地总览", B02 = "相性建造与科技升级", C01 = "我的伙伴", D01 = "派工与物流", D02 = "仓库与换季备货", E02 = "收藏箱与繁育", F01 = "图鉴与 Boss 讨伐录" }
M.DND = { normal = "正常", urgent = "仅紧急", silent = "全部静默" }
M.Messages = { INVALID = "现在办不了，请靠近后再试。", NOT_OWNER = "请让这位伙伴的主人操作。", TOO_FAR = "距离太远，请靠近一些。", LOW_SANITY = "投球需要 5 点理智。", CAPTURED = "捕捉成功，已收入球袋！", RECALLED = "货物已卸下，伙伴回球休息了。", RELEASED = "伙伴正在跟随你。", FOLLOWER_LIMIT = "随行已满，先换阵或让一只回营。", BAD_RECORD = "需要当前版本的伙伴记录。", PAL_LOST = "伙伴倒下了，到监工台复活。", BUSY = "上一条指令还在办理。", UNAVAILABLE = "当前设施尚不能办理这件事。" }
local messages = {
    UNSUPPORTED = "这种生物不能结为伙伴。", BALL_TIER = "这只伙伴需要对应阶段的精灵球。",
    BOSS_LOCKED = "先击败对应 Boss，再来解锁这件装备或技能。", UNSAFE = "请在安全的陆地上操作。",
    LIMIT = "当前世界伙伴已满，先让一位回球休息。", FOLLOW_LIMIT = "随行名额已满，先调整队伍。",
    WRONG_SPHERE = "这颗球没有绑定这位伙伴。", HAS_SPHERE = "它的球就在身上，可以从球袋收回。",
    PAL_AWAY = "这位伙伴在别处，去监工台定位看看。", PAL_ACTIVE = "这位伙伴已经在外面了。",
    BASE_FULL = "营地驻守位满了，升级监工台或调整伙伴。", NO_BASE = "附近还没有已授权监工台。",
    LICENSE_COST = "先把安置伙伴所需的材料带到营地。", SPAWN_FAILED = "这次没能放出，伙伴仍在球里。",
    MISSED = "没命中，落地的球还可以捡回来。", ESCAPED = "它挣脱了，趁睡着或冻住时更容易结契。",
    CARGO_CHANGED = "货物刚有变化，先检查驮包再收回。", STATIONED = "伙伴已到营地，吃饱睡好就能开工。",
    FIGHTING = "正在战斗，脱战后才能收回或整队换阵。", NURSERY_LOCKED = "亲代正在孵化，结束后才能换阵。",
    BAG_FULL = "球袋没空格了，先整理九格球袋。", SKILL_INCOMPATIBLE = "这招与伙伴定位不合，选兼容的招式吧。",
    GEAR_MISSING = "已有装备不在背包或授权仓了，请刷新换装抽屉。", EVERSTONE = "不变之石已锁定幼崽或一阶外观。",
}
for key, text in pairs(messages) do M.Messages[key] = text end
M.SupplyStatus = { idle = "已经备足", crafting = "正在备货", disabled = "已暂停", no_base = "请先授权营地", missing_materials = "还缺原料", output_full = "收货箱满了", locked = "需要科技或 Boss 进度" }
-- Art manifest identifiers stay stable; gameplay uses the authoritative catalogs.
M.SphereArt = { pc_pal_sphere = "shadow", pc_bait_sphere = "bait", pc_night_sphere = "dusk",
    pc_heavy_sphere = "heavy", pc_void_sphere = "void", pc_lunar_sphere = "brilliant" }
M.GearArt, M.SkillArt, M.BossArt = {}, {}, {}
local gear_ids = { "pc_work_gear", "pc_large_pack", "pc_warm_bell", "pc_shield_collar", "pc_fang_badge", "pc_lucky_clover",
    "pc_dragon_collar", "pc_queen_crown", "pc_precision_gear", "pc_dreadstone_collar", "pc_void_fang", "pc_lunar_blade", "pc_lunar_collar", "pc_lunar_saddle" }
local skill_ids = { "work_chant", "timber_combo", "replant", "rock_smash", "ore_scent", "bulk_haul", "rush_delivery", "fresh_saddle", "tidy_pickup", "hearth_cook", "frugal_recipe", "frost_firefight", "honey_tend", "sample_sort",
    "pack_pounce", "shadow_fang", "flame_combo", "firestorm", "cold_breath", "ice_shatter", "thunder_interrupt", "thunder_descent", "horn_intercept", "rock_shell", "thorn_aura", "combo_slam", "web_ambush", "honey_aid", "life_bloom", "agile_escape",
    "shadow_curtain", "despair_hammer", "void_raid", "abyss_devour", "enlightened_beam", "crystal_burst", "lunar_stomp", "lunar_shelter" }
local old_gear, old_skills = M.Gear, M.Skills
M.Gear, M.Skills = {}, {}
for i, id in ipairs(gear_ids) do M.GearArt[id], M.Gear[id] = M.GearOrder[i], old_gear[M.GearOrder[i]] end
for i, id in ipairs(skill_ids) do M.SkillArt[id], M.Skills[id] = M.SkillOrder[i], old_skills[M.SkillOrder[i]] end
M.GearOrder, M.SkillOrder = gear_ids, skill_ids
-- Preserve the historical art aliases, but new skills use their real IDs.
local catalog=require("palcraft/pal_skills")
M.BookOrder = {}
for _,id in ipairs(catalog.Ordered) do
    local def=catalog.Skills[id]
    if not M.SkillArt[id] then
        M.SkillOrder[#M.SkillOrder+1]=id
        M.SkillArt[id]=id
        M.Skills[id]={name=def.name, effect=def.description, cooldown=def.cooldown,
            kind=def.category=="life" and "life" or "active"}
    end
    if catalog.Books["pc_skillbook_"..id] then M.BookOrder[#M.BookOrder+1]=id end
end
local boss_ids = { "deerclops", "moose", "antlion", "bearger", "dragonfly", "beequeen", "klaus", "daywalker2",
    "daywalker", "stalker_atrium", "shadowthrall", "worm_boss", "alterguardian_phase3", "mutateddeerclops", "mutatedbearger", "mutatedwarg" }
local old_bosses = M.Bosses
M.Bosses = {}
for row, list in ipairs(M.BossRows) do
    for col = 2, 5 do
        local id, art = boss_ids[(row - 1) * 4 + col - 1], list[col]
        M.BossArt[id], M.Bosses[id], list[col] = art, old_bosses[art], id
    end
end
for _, entry in pairs(M.Gear) do
    if entry.boss then for id, art in pairs(M.BossArt) do if art == entry.boss then entry.boss = id break end end end
end

M.Messages.PACK_FULL = "战斗背包放不下，请先清空超出的驮包栏位。"
M.Messages.NOT_STATIONED = "先让这位伙伴驻守本营地。"
M.Messages.NOT_GUARD = "这位伙伴不能参加守卫，请安排它避险。"
M.Messages.INVALID_POST = "守点已不可用，请选择本营地的设施。"
M.Messages.INVENTORY_FULL = "先在背包留一格，用来接收换下的装备。"
M.Messages.WAREHOUSE_CHANGED = "装备、可取余量或仓库权限已变化，请重新选择。"
M.Messages.NOT_OWNER_OR_RANGE = "请靠近自己的伙伴，或到它驻守的营地操作。"
M.Messages.NOT_OWNER = "只能管理自己的伙伴或仓库。"
M.Messages.INVALID_POLICY = "请核对用途与额度。"
M.Messages.UNAUTHORIZED = "请先允许营地取用这只箱子。"
M.Messages.PRESET = "技能预设已变，请重新选择。"
M.Messages.PRESET_CHANGED = M.Messages.PRESET
M.Messages.NO_CAMP_PERMISSION = "请靠近有权管理的监工台。"
function M.Say(doer, key)
    if doer and doer.components.talker then doer.components.talker:Say(M.Messages[key] or M.Messages.INVALID) end
end

function M.Install(strings)
    local function item(id, name, description)
        local upper = string.upper(id)
        strings.NAMES[upper], strings.RECIPE_DESC[upper], strings.RECIPE_DESC[id] = name, description, description
        strings.CHARACTERS.GENERIC.DESCRIBE[upper] = description
    end
    for id, name in pairs(M.Species) do item(id == "grassgekko" and "pc_grassgekko" or "pc_pal_" .. id, name .. "伙伴", "一起生活、干活与冒险的伙伴。") end
    for id, art in pairs(M.SphereArt) do item(id, M.Spheres[art], "在原版制作栏打造，手持左键投球，消耗 5 点理智。") end
    for id, data in pairs(M.Gear) do item(id, data.name, data.effect .. "；手持左键伙伴直接穿戴。") end
    for _,id in ipairs(M.BookOrder) do
        local data=M.Skills[id]
        item("pc_skillbook_" .. id, data.name .. "技能书", data.effect)
    end
    for _,flower in ipairs(require("palcraft/flowers").Pool) do
        strings.NAMES[flower.prefab:upper()]=flower.name
    end
    local buildings = { pc_dark_terminal = "暗影监工台", pc_pal_bed = "宠物窝", pc_pal_bed_improved = "改善宠物窝", pc_shadow_spa = "温泉", pc_pal_feeder = "自动食槽", pc_flesh_nursery = "孵化巢", pc_pal_furnace = "伙伴熔炉", pc_pal_archive = "伙伴收藏箱", pc_pal_workpost = "野外工作木牌", pc_pal_vein = "远古再生矿脉", pc_pal_supply_crate = "补给仓" }
    for id, name in pairs(buildings) do item(id, name, "吃饱睡好，一起把营地过好。") end
    item("pc_tribute_crate", "猪王贡箱", "打包超过保留底线的富余库存，派牛运给真正的猪王换特殊球或基础书；每周三箱，同类一箱。")
    item("pc_ley_essence", "地脉精华", "矿脉恢复 30 耐久；自动维护不动四季核心和紫宝石。")
    item("pc_pal_ration", "伙伴饲料", "食槽有饭、窝里睡好，就能安心工作。")
    strings.ACTIONS.PAL_CAPTURE = { GENERIC = "投球捕捉", RECALL = "卸货回球" }
    strings.ACTIONS.PAL_RELEASE = { GENERIC = "放出伙伴", RECALL = "召回伙伴" }
    strings.ACTIONS.PAL_FEED, strings.ACTIONS.PAL_COMMAND, strings.ACTIONS.PAL_WORK_MODE = "喂一口", "伙伴指令", "查看营地"
    strings.ACTIONS.PAL_BREED = "开始孵化"
end
return M
