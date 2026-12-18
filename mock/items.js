// Catalogs follow docs/design; mutable demo records live only in S.
const elements = {
  火: "#D95B38",
  冰: "#58A7C8",
  雷: "#D8B33F",
  草: "#6FA353",
  岩: "#9A8A76",
  暗: "#7C60A6",
};
const species = Object.fromEntries(
  [
    ["猪人", "草", "pigman", "伐木", "林场领班", "月光狂猪"],
    ["兔子", "草", "rabbit", "采集", "灌丛斥候"],
    ["草蜥蜴", "草", "grassgekko", "播种", "育苗师"],
    ["水獭", "冰", "otter", "收割", "水田收割手", "塘边渔夫"],
    [
      "猎犬",
      "暗",
      "hound",
      "强攻",
      "群猎头犬",
      "炽焰狼王",
      "寒霜雪狼",
      "暗影冥犬",
    ],
    ["火猎犬", "火", "firehound", "烹饪", "灶火大厨", "灰烬猎犬"],
    ["冰猎犬", "冰", "icehound", "消防", "冰霜巡查员", "霜牙猎犬"],
    ["冰企鹅", "冰", "penguin", "冷藏", "冰窖看守"],
    ["石虾", "岩", "rocky", "采矿", "破岩矿工", "岩盾卫士"],
    ["发条战车", "岩", "rook", "伐木", "重装开路机", "铁壁战车"],
    ["蜘蛛战士", "暗", "spider_warrior", "牵制", "织网伏兵"],
    ["高脚鸟", "岩", "tallbird", "强攻", "瞭望卫士", "田间巡守"],
    ["迷你树精", "草", "leif", "园丁", "古木守林者"],
    ["小火龙蝇", "火", "lavae", "冶炼", "熔炉大师", "炽翼龙蝇"],
    ["冰火变种猎犬", "火", "frostfirehound", "温控", "双温看守"],
    ["兔人", "草", "bunnyman", "收割", "月下园丁"],
    ["皮弗娄牛", "岩", "beefalo", "运输", "商队头牛", "铁角护卫"],
    ["鼹鼠", "岩", "mole", "采矿", "探脉者"],
    ["乌鸦", "暗", "crow", "轻运", "营地信使"],
    ["蝴蝶", "草", "butterfly", "照料", "花田巡游者"],
    ["蜜蜂", "草", "bee", "养蜂", "蜂场管家", "圣蜜医蜂"],
    ["伏特羊", "雷", "lightninggoat", "牵制", "苍雷羊王", "山地驮手"],
    ["浣猫", "草", "catcoon", "理货", "仓库管家"],
  ].map(([name, element, art, job, ...routes]) => [
    name,
    { element, art, job, routes },
  ]),
);
const traits = Object.fromEntries(
  [
    ["老林工", "白", "伐木与采矿效率 +15%"],
    ["飞毛腿", "白", "移动速度 +15%"],
    ["大力士", "蓝", "工作载货量 +25%，攻击 +10%"],
    ["省力手", "白", "干活心情少耗 20%，工具少耗 15%"],
    ["顺手拾遗", "白", "路过同类散落物时顺手捎带入包"],
    ["铁胃", "白", "吃怪物肉和生食不闹肚子"],
    ["贪吃鬼", "蓝", "干活与攻击 +20%，平时饭量 +25%"],
    ["浅眠快充", "白", "睡觉恢复速度 +30%"],
    ["美食家", "紫", "吃喜爱料理后，当天效率 +15%"],
    ["夜猫子", "蓝", "黄昏与夜间干活效率 +15%"],
    ["避雷针", "紫", "雷雨不受惊，速度 +15%，雷伤减半"],
    ["冷链皮毛", "蓝", "免疫严寒减速，驮包食材变质慢 25%"],
    ["耐热体魄", "蓝", "熔炉旁与酷暑不掉状态，抗轻度灼烧"],
    ["花间灵韵", "蓝", "花田蜂箱旁干活 +15%，缓回心情"],
    ["铁壁", "蓝", "最大生命 +15%，不易被击退"],
    ["尖牙利爪", "蓝", "攻击 +12%，对高防目标破甲更强"],
    ["神医手", "紫", "治疗 +25%，25% 几率省 1 份蜂蜜"],
    ["忠心护主", "紫", "主人低于半血时提速 20% 并驰援"],
    ["月神眷顾", "金", "月圆或月岛全能力 +20%"],
    ["位面亲和", "金", "普攻附加 6 点位面伤害"],
  ].map(([name, quality, effect]) => [name, { quality, effect }]),
);
const moods = Object.fromEntries([
  ["勤勉", "爱拍拍工具，主动接下一单"],
  ["稳重", "安静守岗，很少打扰"],
  ["活泼", "蹦跳着迎接主人回家"],
  ["安静", "爱呆在清净角落"],
  ["警觉", "敌人靠近时竖耳示警"],
  ["勇敢", "遇险迎前一步"],
  ["谨慎", "雷雨天主动靠火"],
  ["贪吃", "闻到料理摇尾抬头"],
  ["夜行", "黄昏精神十足"],
  ["好奇", "爱指向周边的新发现"],
  ["倔强", "认准目标专注到底"],
  ["温柔", "陪伤员和幼崽轻轻安抚"],
]);
const combos = Object.fromEntries([
  ["黄金伐木队", "猪人 + 皮弗娄牛"],
  ["坚盾医护", "牛 / 石虾 + 蜜蜂"],
  ["冷暖双厨", "火猎犬 + 冰猎犬"],
  ["田间三宝", "草蜥蜴 + 蝴蝶 + 兔人"],
  ["暗夜双猎", "猎犬 + 蜘蛛战士"],
  ["雷雨护航", "伏特羊 + 水獭"],
  ["深渊采掘", "石虾 + 鼹鼠"],
  ["蜜香花苑", "蜜蜂 + 蝴蝶"],
  ["疾风快递", "乌鸦 + 皮弗娄牛"],
  ["冰火重铸", "小火龙蝇 + 冰企鹅"],
  ["林间双影", "猪人 + 迷你树精"],
  ["仓库双管家", "浣猫 + 兔子"],
]);
const moves = Object.fromEntries(
  [
    [
      "干劲号子",
      "生活自动",
      "lumber",
      "自动",
      "砍树提速 18%，顺带鼓舞周边同伴",
      "伐木",
    ],
    [
      "连斧破木",
      "生活自动",
      "chop",
      "自动",
      "砍大树少挥 2 刀，顺手劈开树根",
      "伐木",
    ],
    [
      "顺手补种",
      "生活自动",
      "plant",
      "树种 ×1",
      "砍完或收完，把种子种回原地",
      "伐木/播种/收割/园丁",
    ],
    [
      "重锤碎石",
      "生活自动",
      "mine",
      "自动",
      "采矿提速 20%，高阶矿也能稳稳凿开",
      "采矿",
    ],
    [
      "矿脉嗅觉",
      "生活自动",
      "search",
      "自动",
      "优先找高产矿点，15% 几率多掉 1 块",
      "采矿",
    ],
    [
      "大宗驮运",
      "生活自动",
      "haul",
      "自动",
      "多箱顺路合运，装卸快 25%",
      "运输/轻运",
    ],
    [
      "急单飞奔",
      "生活自动",
      "cargo",
      "自动",
      "送药品和口粮时，跑得快 25%",
      "运输/轻运",
    ],
    [
      "保鲜鞍囊",
      "生活自动",
      "cool",
      "随身生效",
      "背着的易腐食物，变质速度减半",
      "运输/轻运/采集",
    ],
    [
      "顺手归拢",
      "生活自动",
      "gather",
      "自动",
      "吸拢身边 4 格散落物，少弯腰",
      "生活",
    ],
    [
      "灶火掌勺",
      "生活自动",
      "kindle",
      "自动",
      "做饭冶炼快 20%，更易做出招牌菜",
      "烹饪/冶炼",
    ],
    [
      "精打细算",
      "生活自动",
      "smelt",
      "自动",
      "20% 几率省下 1 份配料或燃料",
      "烹饪/冶炼",
    ],
    [
      "冰霜灭火",
      "生活自动",
      "extinguish",
      "自动",
      "发现火点连着扑灭，平日看护冰箱",
      "消防/冷藏",
    ],
    [
      "蜜香照料",
      "生活自动",
      "tend",
      "自动",
      "照料作物，催熟花草，采蜜不惊蜂",
      "养蜂/照料/播种/园丁",
    ],
    [
      "样品整理",
      "生活自动",
      "storage",
      "自动",
      "照箱内样品，把物资分门别类放好",
      "理货/采集",
    ],
    [
      "群猎扑击",
      "战斗主动",
      "hound",
      "6 秒",
      "扑向威胁主人的目标，留下追击标记",
      "强攻",
    ],
    [
      "影牙破甲",
      "战斗主动",
      "shadow_medal",
      "8 秒",
      "对高防或标记敌人打出 135% 破甲伤害",
      "强攻",
    ],
    [
      "炽焰连袭",
      "战斗主动",
      "fire",
      "7 秒",
      "连续两次火焰咬击，烧蛛网不烧家",
      "强攻",
    ],
    [
      "烈焰风暴",
      "战斗主动",
      "fire",
      "14 秒",
      "高热范围爆发，同时融化冻结",
      "强攻",
      "夏季首领",
    ],
    [
      "寒流吐息",
      "战斗主动",
      "ice",
      "8 秒",
      "扇形减速 30%，潮湿普通怪直接冻结",
      "牵制",
    ],
    [
      "碎冰重击",
      "战斗主动",
      "ice",
      "9 秒",
      "对减速或冻结敌人打出 150% 重击",
      "强攻/牵制",
      "独眼巨鹿",
    ],
    [
      "雷鸣打断",
      "战斗主动",
      "lightninggoat",
      "8 秒",
      "打断普通怪蓄力，雨天连锁 3 名敌人",
      "牵制",
    ],
    [
      "苍雷降临",
      "战斗主动",
      "lightninggoat",
      "14 秒",
      "落雷麻痹并削弱一小片敌人的速度",
      "牵制",
      "鹿鸭",
    ],
    [
      "铁角截击",
      "战斗主动",
      "guard",
      "8 秒",
      "吸引身边敌人，替低血队友分伤",
      "守护",
    ],
    [
      "岩盾缩壳",
      "战斗主动",
      "rocky",
      "12 秒",
      "缩壳 4 秒，减伤 60%，挡住身后队友",
      "守护",
    ],
    [
      "反震荆棘",
      "团队光环",
      "guard",
      "受击生效",
      "反弹 20% 伤害，轻轻减速近身敌人",
      "守护",
      "蚁狮",
    ],
    [
      "战阵守护",
      "团队光环",
      "guard",
      "16 秒",
      "为身边队友撑起 8 秒的 15% 减伤盾",
      "战斗",
    ],
    [
      "织网伏击",
      "战斗主动",
      "spider_warrior",
      "9 秒",
      "在敌人退路洒网，减速 4 秒",
      "牵制",
    ],
    [
      "蜂蜜急救",
      "战斗主动",
      "honey",
      "6 秒 / 蜂蜜 ×1",
      "回复低血友军 45% 生命，清除减速",
      "支援",
    ],
    [
      "生命绽放",
      "团队光环",
      "heart",
      "16 秒 / 蜂蜜 ×2",
      "让身边所有友军持续回血 6 秒",
      "支援",
    ],
    [
      "灵动脱身",
      "战斗主动",
      "paw",
      "20 秒",
      "血量低于 35% 时轻跃后退，减伤 3 秒",
      "战斗",
    ],
  ].map(([name, kind, art, cost, effect, jobs, boss]) => [
    name,
    { kind, art, cost, effect, jobs, boss },
  ]),
);
const districts = {
  黄金林场: ["forest", "木牌 + 授权中转箱 + 真实采运交接", "装卸快 25%"],
  人气厨房: ["kindle", "锅 + 冰箱 + 食材箱 + 厨师出锅", "招牌菜带营地香气"],
  蜜蜂花园: ["apiary", "蜂箱 + 4 株花 + 2 块田 + 养蜂", "每 3 次扩繁一朵花"],
  康复庭院: ["spa", "温泉 + 改善窝 + 医蜂接待伤员", "休养恢复 +25%"],
  物流中心: ["storage", "主仓旁 3 类授权箱 + 理货运转", "急单移速 +20%"],
  炉火工坊: ["smelt", "熔炉 + 燃料箱 + 矿石箱 + 冶炼", "连续冶炼快 15%"],
};
const gears = {
  工匠齿轮: ["work_gear", "干活速度 +20%"],
  大号驮包: ["cargo", "工作货舱 +30%，满载不减速"],
  坚盾项圈: ["guard", "减伤 15%，抗击退"],
  尖牙徽章: ["shadow_medal", "攻击 +15%"],
  暖心铃铛: ["copper_bell", "干活心情消耗 -25%"],
  幸运四叶草: ["plant", "12% 几率多掉一份材料"],
};
const balls = ["暗影球", "诱饵球", "夜行球", "重锤球"],
  caps = [4, 8, 12, 16, 20],
  fameSteps = [0, 80, 200, 380, 600];
const followCap = (level = S.level) =>
  [1, 1, 2, 2, 3][Math.max(0, Math.min(4, level - 1))];
const followers = () => S.pets.filter((p) => p.place === "随行");
const residents = () => S.pets.filter((p) => p.place === "营地");
const combat = (p) => ["强攻", "守护", "牵制", "支援"].includes(p.job);
const titleOf = (p) => (p.shiny ? "★ " : "") + p.name;
const elementOf = (p) => p.element || species[p.type].element;
const badge = (p) =>
  `<span class="element" style="--element:${elements[elementOf(p)]}"><i></i>${elementOf(p)}</span>`;
const avatar = (p, cls = "portrait") =>
  `<span class="avatar ${p.shiny ? "shiny" : ""} ${cls}" data-stone="${!!p.stone}" data-evolved="${p.evolved}">${art(species[p.type].art, "pet-image", p.type)}${p.shiny ? '<b class="sparkle">✦</b>' : ""}${p.gear && ["hero", "wheel-pet"].includes(cls) ? art(gears[p.gear][0], "worn-gear", p.gear) : ""}</span>`;
function makePet(name, type, level = 1, opts = {}) {
  const base = species[type];
  const starts = {
    伐木: ["干劲号子", "连斧破木", "顺手补种"],
    运输: ["大宗驮运", "急单飞奔", "保鲜鞍囊"],
    强攻: ["群猎扑击", "灵动脱身", "影牙破甲"],
    支援: ["蜂蜜急救", "灵动脱身", "生命绽放"],
    烹饪: ["灶火掌勺", "顺手归拢", "精打细算"],
    消防: ["冰霜灭火", "顺手归拢"],
    采矿: ["重锤碎石", "顺手归拢", "矿脉嗅觉"],
    牵制: ["雷鸣打断", "灵动脱身", "苍雷降临"],
    守护: ["岩盾缩壳", "灵动脱身", "战阵守护"],
    采集: ["样品整理", "顺手归拢"],
  };
  const job = opts.job || base.job;
  const list =
    type === "火猎犬" && job === "强攻"
      ? ["炽焰连袭", "灵动脱身", "影牙破甲"]
      : type === "冰猎犬" && job === "牵制"
        ? ["寒流吐息", "灵动脱身"]
        : starts[job] || ["蜜香照料", "顺手归拢"];
  const learned = list.slice(0, level >= 12 ? 3 : level >= 5 ? 2 : 1);
  return {
    id: 0,
    name,
    type,
    level,
    job,
    hp: 250,
    maxHp: 250,
    hunger: 78,
    mood: 92,
    bond: 25,
    xp: Math.round(1600 * Math.pow((level - 1) / 19, 1.4)),
    dayXP: 86,
    traits: ["老林工"],
    personality: "勤勉",
    learned,
    skills: [...learned],
    gear: "",
    place: "收藏",
    working: false,
    combat: false,
    cooldown: 0,
    revision: 0,
    cargo: 0,
    pack: {},
    evolved: level >= 12,
    form: level >= 12 ? base.routes[0] : "",
    baby: false,
    ...opts,
  };
}
function initial() {
  const pets = [
    makePet("阿福", "猪人", 20, {
      shiny: true,
      place: "营地",
      working: true,
      bond: 76,
      gear: "工匠齿轮",
      cargo: 4,
      pack: { 木头: 4 },
    }),
    makePet("大壮", "皮弗娄牛", 14, {
      place: "营地",
      working: true,
      traits: ["大力士"],
      personality: "稳重",
    }),
    makePet("黑牙", "猎犬", 12, {
      place: "随行",
      traits: ["尖牙利爪"],
      personality: "勇敢",
      gear: "尖牙徽章",
    }),
    makePet("蜜儿", "蜜蜂", 11, {
      place: "随行",
      job: "支援",
      traits: ["神医手"],
      personality: "温柔",
    }),
    makePet("赤焰", "火猎犬", 8, {
      shiny: true,
      place: "营地",
      working: true,
      traits: ["耐热体魄"],
      personality: "贪吃",
    }),
    makePet("霜爪", "冰猎犬", 12, {
      place: "营地",
      working: true,
      traits: ["冷链皮毛"],
      personality: "警觉",
    }),
    makePet("小胖", "猪人", 5, { place: "营地", traits: ["省力手"] }),
    makePet("岩岩", "石虾", 12, { job: "守护", traits: ["铁壁"] }),
    makePet("小雷", "伏特羊", 12, { traits: ["避雷针"] }),
    makePet("老松", "猪人", 20, {
      place: "营地",
      owner: "队友",
      traits: ["飞毛腿"],
    }),
    makePet("小灰", "兔子", 3, { hp: 0, traits: ["顺手拾遗"] }),
    makePet("火花", "火猎犬", 12, {
      job: "强攻",
      learned: ["炽焰连袭", "灵动脱身", "影牙破甲"],
      skills: ["炽焰连袭", "灵动脱身", "影牙破甲"],
    }),
  ];
  pets.forEach((p, id) => {
    p.id = id;
  });
  return {
    pets,
    bag: [0, 1, 2, 3],
    level: 3,
    fame: 215,
    winter: 5,
    member: false,
    direction: "林业营地",
    quiet: 0,
    stock: {
      暗影球: 4,
      诱饵球: 4,
      夜行球: 4,
      重锤球: 4,
      空球: 12,
      食物: 8,
      蜂蜜: 30,
      蜂王浆: 3,
      彩虹宝石: 1,
      红宝石: 3,
      蓝宝石: 3,
      紫宝石: 3,
      月岩: 3,
      大理石: 8,
      齿轮: 8,
      木板: 20,
      牛毛: 20,
      石砖: 20,
      木炭: 24,
      石头: 30,
      噩梦燃料: 20,
      活木: 8,
      地脉精华: 1,
      四季核心: 4,
      招牌料理: 2,
    },
    boxes: [
      {
        name: "一号木材仓",
        type: "原版木箱",
        item: "木头",
        qty: 62,
        min: 20,
        max: 100,
        physical: 200,
        allow: true,
        take: true,
        reserved: 0,
        samples: ["木头", "松果"],
      },
      {
        name: "厨房食材箱",
        type: "龙鳞箱",
        item: "肉丸",
        qty: 5,
        min: 1,
        max: 30,
        physical: 100,
        allow: true,
        take: true,
        reserved: 0,
        samples: ["肉丸", "浆果"],
      },
      {
        name: "急救补给仓",
        type: "补给仓",
        item: "饲料",
        qty: 14,
        min: 2,
        max: 40,
        physical: 100,
        allow: true,
        take: true,
        reserved: 0,
        samples: ["饲料"],
      },
      {
        name: "北林中转箱",
        type: "原版木箱",
        item: "木头",
        qty: 0,
        min: 0,
        max: 40,
        physical: 100,
        allow: true,
        take: true,
        reserved: 0,
        samples: ["木头"],
      },
      {
        name: "良种箱",
        type: "原版木箱",
        item: "松果",
        qty: 20,
        min: 3,
        max: 40,
        physical: 100,
        allow: true,
        take: true,
        reserved: 0,
        samples: ["松果"],
      },
      {
        name: "蜂蜜仓",
        type: "龙鳞箱",
        item: "蜂蜜",
        qty: 30,
        min: 4,
        max: 60,
        physical: 100,
        allow: true,
        take: true,
        reserved: 0,
        samples: ["蜂蜜"],
      },
      {
        name: "石料仓",
        type: "原版木箱",
        item: "石头",
        qty: 65,
        min: 20,
        max: 100,
        physical: 200,
        allow: true,
        take: true,
        reserved: 0,
        samples: ["石头"],
      },
      {
        name: "锡鱼宾（鱼仓）", type: "鱼仓", item: "活鱼", qty: 2, min: 0,
        max: 12, physical: 12, allow: true, take: true, reserved: 0, samples: ["活鱼"],
      },
    ],
    routes: [
      {
        id: 1,
        pet: 0,
        hauler: 1,
        relay: true,
        verified: true,
        history: [40, 44, 48],
        base: 30,
        remaining: 200,
        tool: 100,
        area: "北部林场",
      },
    ],
    districts: ["黄金林场", "人气厨房"],
    combos: ["黄金伐木队"],
    buildings: [],
    safe: false,
    received: 48,
    meals: 6,
    relay: 0,
    away: null,
    summary: "路线通畅 · 可以放心出门",
    offscreenInvalid: false,
    books: { 顺手归拢: 1 },
    lesson: null,
    shared: false,
    egg: null,
    pity: 4,
    hatchSerial: 0,
    marriage: false,
    authorized: false,
    parentOut: false,
    durability: 70,
    autoMine: false,
    tickets: 0,
    week: 1,
    orders: [],
    orderFame: 30,
    bosses: {},
    contest: false,
    awardUntil: 0,
    seen: ["猪人", "冰猎犬", "火猎犬", "皮弗娄牛", "蜜蜂", "猎犬"],
    recruited: false,
    wish: false,
    sanity: 100,
    captured: null,
    captureAttempts: 0,
    dawn: false,
    command: "护主",
    careful: false,
    hotkey: "v",
    attacks: 0,
    events: [
      { msg: "Boss AoE 前摇！记得全员撤回", urgent: true, pet: 2, owner: true },
      {
        msg: "黄金伐木队！阿福与大壮完成北林交接",
        urgent: false,
        pet: 0,
        owner: true,
      },
      { msg: "访客霜牙在东口等你", urgent: false, pet: null, owner: true },
    ],
  };
}
function shortage(cost) {
  return Object.entries(cost)
    .filter(([k, n]) => (S.stock[k] || 0) < n)
    .map(([k, n]) => `还缺 ${k} ×${n - (S.stock[k] || 0)}`)
    .join("、");
}
const costText = (cost) =>
  Object.entries(cost)
    .map(([k, n]) => `${k} ×${n}`)
    .join(" + ");
function pay(cost, fn, validate = () => "") {
  const reason = validate() || shortage(cost);
  if (reason) return toast(reason);
  for (const [k, n] of Object.entries(cost)) S.stock[k] -= n;
  fn();
}
function addPet(p, bag = true) {
  p.id = S.pets.length;
  S.pets.push(p);
  if (bag) S.bag.push(p.id);
  return p;
}
function moveReason(p, place) {
  return p.hp <= 0
    ? "伙伴倒下，请先复活"
    : S.egg?.parents.includes(p.id)
      ? "亲代正在孵化，领取后可操作"
      : p.combat
        ? "战斗中不可收放，请先撤回"
        : p.cooldown > Date.now()
          ? "脱战与收放冷却中，请稍候"
          : place === "随行" &&
              p.place !== "随行" &&
              followers().length >= followCap()
            ? `随行已满 ${followCap()}/${followCap()}，先让一只待命`
            : ["随行", "球内"].includes(place) &&
                !S.bag.includes(p.id) &&
                S.bag.length >= 9
              ? "九格球袋已满，先存入一只伙伴"
              : place === "营地" &&
                  p.place !== "营地" &&
                  residents().length >= caps[S.level - 1]
                ? "驻守已满，请先升星或换人"
                : "";
}
function movePet(p, place) {
  const reason = moveReason(p, place);
  if (reason) return toast(reason);
  if (["随行", "球内"].includes(place) && !S.bag.includes(p.id))
    S.bag.push(p.id);
  p.place = place;
  p.working = false;
  p.revision++;
  p.cooldown = Date.now() + (place === "球内" ? 5000 : 8000);
}
const available = (b) =>
  b.allow && b.take ? Math.max(0, b.qty - b.min - b.reserved) : 0;
function inventory() {
  popup(
    "物品包",
    `<div class="inventory">${Object.entries(S.stock)
      .map(
        ([name, n]) =>
          `<div>${art(balls.includes(name) || name === "空球" ? "sphere" : name.includes("宝石") ? "star" : "supply")}<span>${name}</span><b>×${n}</b></div>`,
      )
      .join("")}</div>`,
  );
}
