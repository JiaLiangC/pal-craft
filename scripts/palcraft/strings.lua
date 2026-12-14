local M = {}

M.SupplyStatus = { idle = "目标已满足", crafting = "制作中", disabled = "已暂停",
    no_base = "需要已授权基地", missing_materials = "缺少原料", output_full = "等待出料空位", locked = "等待基地升级" }

M.Messages = {
    INVALID = "现在无法使用捕捉球。",
    NOT_OWNER = "这位伙伴不属于我。",
    UNSUPPORTED = "这种生物暂时不能捕捉。",
    BALL_TIER = "这只生物需要强化封印球。",
    UNSAFE = "请在安全的陆地上使用。",
    TOO_FAR = "距离太远了。",
    LOW_SANITY = "至少需要 5 点理智才能尝试捕捉。",
    LIMIT = "当前世界的出战伙伴已达上限，请先召回一只。",
    WRONG_SPHERE = "球与伙伴不匹配，请使用最新绑定的球。",
    HAS_SPHERE = "它的球就在身上，请在背包或球袋里右键它的球召回。",
    PAL_LOST = "伙伴已倒下。请带球到监工台办理复活。",
    PAL_AWAY = "当前世界找不到它，请检查监工台的伙伴定位和复活记录。",
    PAL_ACTIVE = "这只伙伴已经在外面了。",
    SUPPORT_CAP = "基地后勤不足：升级当前基地或先收纳其他伙伴。",
    FOLLOWER_LIMIT = "随行编制已满：先让另一只伙伴驻守或收纳。",
    FOLLOW_LIMIT = "随行编制已满：先让另一只伙伴驻守或收纳。",
    BASE_FULL = "这座基地岗位已满，可以升级基地或调整人员。",
    NO_BASE = "附近没有可驻守的已授权基地。",
    LICENSE_COST = "缺少该种伙伴的首次安置材料，请检查补给箱或随身物品。",
    BAD_RECORD = "伙伴数据版本不兼容，已保留球内数据。",
    SPAWN_FAILED = "释放失败，伙伴仍在球内。",
    MISSED = "没有命中，球可以回收。",
    ESCAPED = "它挣脱了！削弱生命或让它冰冻、睡眠会更容易。",
    CAPTURED = "捕捉成功！右键球可释放伙伴。",
    RECALLED = "伙伴已收纳。",
    CARGO_CHANGED = "伙伴刚捡了东西，已取消收纳。请先检查货物。",
    RELEASED = "正在跟随你。空手右键伙伴下令，靠近后右键它的球召回。",
    STATIONED = "已加入基地。右键监工台安排工作，或空手右键伙伴下令。",
}

function M.Say(doer, key)
    if doer ~= nil and doer:IsValid() and doer.components.talker ~= nil then
        doer.components.talker:Say(M.Messages[key] or M.Messages.INVALID)
    end
end

function M.Install(strings)
    strings.NAMES.PC_PAL_SPHERE = "草绳暗影球"
    strings.NAMES.PC_GRASSGEKKO = "草蜥蜴伙伴"
    strings.NAMES.PC_ANCIENT_SPHERE = "强化封印球"
    strings.NAMES.PC_PAL_RATION = "伙伴饲料"
    strings.NAMES.PC_PAL_TOOLKIT = "伙伴维护包"
    strings.NAMES.PC_PAL_SPIRITFEED = "灵性补给"
    strings.RECIPE_DESC.PC_PAL_RATION = "四份日常饲料，正常进食不影响编制。"
    strings.RECIPE_DESC.PC_PAL_TOOLKIT = "两份工具耗材，放进补给箱供机械伙伴使用。"
    strings.RECIPE_DESC.PC_PAL_SPIRITFEED = "两份灵性补给，维持元素伙伴的能力。"
    strings.CHARACTERS.GENERIC.DESCRIBE.PC_PAL_RATION = "可投喂的基础饲料，也可在自动补给台定量制作。"
    strings.CHARACTERS.GENERIC.DESCRIBE.PC_PAL_TOOLKIT = "工业伙伴的工作耗材。"
    strings.CHARACTERS.GENERIC.DESCRIBE.PC_PAL_SPIRITFEED = "元素伙伴的维护物资。"
    local buildings = {
        PC_DARK_TERMINAL = { "暗影监工台", "右键安排伙伴、查看库存和查找离家的伙伴。" },
        PC_PAL_FEEDER = { "伙伴食槽", "放入食物，自动喂养八单位内的伙伴。" },
        PC_PAL_BED = { "基础宠物窝", "指定住户每个休息天恢复二十四点理智。" },
        PC_SHADOW_SPA = { "暗影温泉", "每个休息天恢复九十六点理智，安抚崩溃。" },
        PC_FLESH_NURSERY = { "血肉孵化巢", "放入两枚同科伙伴球和三份蜂蜜。蜂王浆可用于高级孵化。" },
        PC_PAL_FURNACE = { "伙伴熔炉", "需要冶炼伙伴和木炭才能加工材料。" },
        PC_PAL_STORAGE = { "伙伴分类箱", "以已有物品类别引导搬运，空箱接收新类别。" },
        PC_PAL_WORKPOST = { "伙伴岗位牌", "划定工作范围。不同工种的伙伴可以共用一块牌。" },
        PC_PAL_SUPPLY_CRATE = { "伙伴补给箱", "存放饲料、工具耗材和特殊伙伴的维护物资。" },
        PC_PAL_WORKSHOP = { "自动补给台", "放入原料，定量制作日常补给并喂养附近伙伴。" },
        PC_PAL_VEIN = { "再生矿脉", "产出石头和燧石，三天再生一次。" },
    }
    for id, entry in pairs(buildings) do
        strings.NAMES[id] = entry[1]
        strings.RECIPE_DESC[string.lower(id)] = entry[2]
        strings.RECIPE_DESC[id] = entry[2]
        strings.CHARACTERS.GENERIC.DESCRIBE[id] = entry[2]
    end
    for _, data in pairs(require("palcraft/species").All) do
        strings.NAMES[string.upper(data.prefab)] = data.name .. "伙伴"
        strings.CHARACTERS.GENERIC.DESCRIBE[string.upper(data.prefab)] = "一起生活与劳作的伙伴。"
    end
    strings.RECIPE_DESC.PC_ANCIENT_SPHERE = "封印大型伙伴，捕获倍率 2.5。"
    strings.RECIPE_DESC.PC_PAL_SPHERE = "拿起球右键捕捉猪人、兔子等。每次消耗 5 点理智。"
    strings.CHARACTERS.GENERIC.DESCRIBE.PC_PAL_SPHERE = {
        GENERIC = "拿起空球，右键草蜥蜴捕捉；右键自己的伙伴收纳。",
        FILLED = "里面有一位伙伴，右键球让它出战。",
    }
    strings.CHARACTERS.GENERIC.DESCRIBE.PC_GRASSGEKKO = "一起冒险的草蜥蜴。"
    strings.ACTIONS.PAL_CAPTURE = { GENERIC = "投掷捕捉", RECALL = "收纳伙伴" }
    strings.ACTIONS.PAL_RELEASE = { GENERIC = "释放伙伴", RECALL = "召回伙伴" }
    strings.ACTIONS.PAL_FEED = "投喂伙伴"
    strings.ACTIONS.PAL_WORK_MODE = "管理基地"
    strings.ACTIONS.PAL_COMMAND = "伙伴指令"
    strings.ACTIONS.PAL_BREED = "开始孵化"
end

return M
