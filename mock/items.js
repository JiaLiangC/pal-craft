// Catalogs follow docs/design; mutable demo records live only in S.
const elements = {
  火: "#D95B38",
  冰: "#58A7C8",
  雷: "#D8B33F",
  草: "#6FA353",
  岩: "#9A8A76",
  暗: "#7C60A6",
};
// Keep the short job labels used by dispatch; compatibility comes from Lua, not the label.
const jobLabel = (def) => ({
  haul: "运输", gather: "采集", tend: "园丁", kindle: "烹饪",
  cool: "冷藏", extinguish: "消防", apiary: "养蜂",
}[def.role] || def.job);
const species = Object.fromEntries(companionCatalog.species.map((def, index) => [
  def.name,
  { ...def, number: index + 1, art: def.faction ? null : def.id, job: jobLabel(def),
    forms: def.forms.map(form => ({ ...form, job: jobLabel(form) })) },
]));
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
const moveIcons = {
  work_chant: "lumber", timber_combo: "chop", replant: "plant", rock_smash: "mine", ore_scent: "vein",
  bulk_haul: "haul", rush_delivery: "arrow", fresh_saddle: "cool", tidy_pickup: "gather",
  hearth_cook: "kindle", frugal_recipe: "ration", frost_firefight: "extinguish", honey_tend: "honey",
  sample_sort: "storage", flower_sow: "plant", flower_maintain: "tend", flower_design: "butterfly",
  pollen_mist: "butterfly", fragrant_company: "heart", farm_care: "water",
  instinct_strike: "paw", echo_strike: "alert", pack_pounce: "hound", shadow_fang: "shadow_medal",
  flame_combo: "firehound", firestorm: "fire", cold_breath: "icehound", ice_shatter: "ice",
  thunder_interrupt: "lightninggoat", thunder_descent: "star", horn_intercept: "beefalo",
  rock_shell: "rocky", thorn_aura: "guard", combo_slam: "rook", web_ambush: "spider_warrior",
  honey_aid: "honey", life_bloom: "heart", agile_escape: "paw", shadow_curtain: "shadow_medal",
  despair_hammer: "mine", void_raid: "shadow_medal", abyss_devour: "ancient_full",
  enlightened_beam: "star", crystal_burst: "ice", lunar_stomp: "guard", lunar_shelter: "heart",
};
const moves = Object.fromEntries(companionCatalog.moves.map(move => [
  move.name,
  { ...move, art: moveIcons[move.id] || "book",
    cost: move.cooldown ? move.cooldown + " 秒" : "自动" },
]));
function bookRequirement(key, level = 0) {
  const move = moves[key];
  if (!move?.bookTier) return "这招没有技能书";
  if (level >= move.levelAlternative) return "";
  if (move.source === "ancient" && !S.ancient) return "需探索远古遗迹或升至 Lv." + move.levelAlternative;
  const missing = move.bosses.filter(name => !S.bosses[name]);
  if (!missing.length || (move.any && missing.length < move.bosses.length)) return "";
  return "先击败" + missing.join(move.any ? "或" : "、");
}
const districts = {
  黄金林场: ["forest", "木牌 + 授权中转箱 + 真实采运交接", "装卸快 25%"],
  香气厨房: ["kindle", "锅 + 冰箱 + 食材箱 + 厨师出锅", "招牌菜带营地香气"],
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
  caps = [4, 8, 12, 16, 20];
const followCap = (level = S.level) =>
  [1, 1, 2, 3, 3][Math.max(0, Math.min(4, level - 1))];
const followers = () => S.pets.filter((p) => p.place === "随行");
const residents = () => S.pets.filter((p) => p.place === "营地");
const combat = (p) => ["强攻", "守护", "牵制", "支援"].includes(p.job);
const titleOf = (p) => (p.shiny ? "★ " : "") + p.name;
const elementOf = (p) => p.element || species[p.type].element;
const badge = (p) =>
  `<span class="element" style="--element:${elements[elementOf(p)]}"><i></i>${elementOf(p)}</span>`;
// The contact sheet is shared by the handbook and the unlocked C01 previews.
const portraitIndex = new Map(companionCatalog.portraits.map((name, i) => [name, i]));
const portraitSide = Math.ceil(Math.sqrt(portraitIndex.size));
const basePaintings = {
  frostfirehound: "frostfire_hound_base", moonmoth: "moonmoth_lunar",
  saladmander: "saladmander_lunar", shadow_monkey: "shadow_monkey", cave_bat: "cave_bat_shadow",
};
const branchPaintings = {
  forest_foreman: "pigman_foreman", caravan_leader: "beefalo_caravan",
  pack_leader: "hound_alpha", hearth_chef: "firehound_chef",
  frost_inspector: "icehound_warden", holy_honey_healer: "bee_medic",
};
function specimenArt(def, form, shiny = false, label = "") {
  const initial = basePaintings[def.id] || def.id + "_base";
  const branch = form && (branchPaintings[form.id] || "evo_" + def.id + "_" + form.id);
  const special = shiny && ("shiny_" + def.id);
  const name = [shiny && branch && branch + "_shiny", branch, special, initial]
    .find(key => key && portraitIndex.has(key));
  if (!name) return art("lock", "pet-image", "暂无立绘");
  const index = portraitIndex.get(name), step = 100 / (portraitSide - 1);
  const xy = (index % portraitSide) * step + "% " + Math.floor(index / portraitSide) * step + "%";
  return `<span class="pet-image" role="img" aria-label="${html(label)}" style="display:block;background:url(art/specimens.webp) ${xy}/${portraitSide * 100}% auto no-repeat"></span>`;
}
function avatar(p, cls = "portrait") {
  if (cls !== "evo-art" && v.id === "C01" && p.id === v.flashPet && v.revealAt > Date.now())
    p = v.flashBefore;
  const def = species[p.type];
  const branch = p.evolved && !p.stone && def.forms.find(f => f.name === (p.riftForm || p.form));
  const image = branch || !def.art ? specimenArt(def, branch, p.shiny, p.type) : art(def.art, "pet-image", p.type);
  return `<span class="avatar ${p.shiny ? "shiny" : ""} ${cls}" data-stone="${!!p.stone}" data-evolved="${!!p.evolved}">${image}${p.shiny ? '<b class="sparkle">✦</b>' : ""}${p.gear && ["hero", "wheel-pet"].includes(cls) ? art(gears[p.gear][0], "worn-gear", p.gear) : ""}</span>`;
}
function makePet(name, type, level = 1, opts = {}) {
  const base = species[type];
  const evolved = opts.evolved ?? level >= 12;
  const form = evolved && (base.forms.find(f => opts.form ? f.name === opts.form : f.job === opts.job) || base.forms[0]);
  const job = opts.job || form?.job || base.job;
  const learned = base.defaults.slice(0, level >= 5 ? 2 : 1);
  if (form && form.skill && !learned.includes(form.skill)) learned.push(form.skill);
  const allowed = form?.allowed || base.allowed;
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
    xp: companionCatalog.xp[level - 1],
    dayXP: 86,
    traits: ["老林工"],
    personality: "勤勉",
    learned,
    skills: learned.filter(key => allowed.includes(key)),
    preset: ["强攻", "守护", "支援", "牵制"].includes(job) ? "adventure" : "camp",
    reserveSkills: null,
    gear: "",
    place: "收藏",
    working: false,
    combat: false,
    cooldown: 0,
    revision: 0,
    cargo: 0,
    pack: {},
    evolved,
    form: form?.name || "",
    affinity: form?.faction,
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
    makePet("火花", "火猎犬", 12, { job: "强攻" }),
  ];
  pets.forEach((p, id) => {
    p.id = id;
  });
  return {
    pets,
    bag: [0, 1, 2, 3],
    level: 3,
    technology: { alchemy: true, magic: false },
    industryProof: { level: 3, outputs: ["农业", "林业"], processed: false },
    winter: 5,
    member: false,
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
      犬牙: 6,
      蓝宝石: 3,
      紫宝石: 3,
      月岩: 3,
      大理石: 8,
      齿轮: 8,
      木板: 20,
      金块: 12,
      绳子: 8,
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
    districts: ["黄金林场", "香气厨房"],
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
    tributeCrates: [],
    bosses: {},
    seen: ["草蜥蜴", "乌鸦", "蝴蝶", ...new Set(pets.filter(isOwnedPet).map(p => p.type))],
    collection: pets.reduce(recordSpecimen, {}),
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
function isOwnedPet(p) {
  return p.owner !== "队友" && p.owned !== false;
}
// Record acquisitions, never page visits. Keep history when a pet leaves or ascends.
function recordSpecimen(records, p) {
  if (!isOwnedPet(p)) return records;
  const entry = (records[p.type] ??= { forms: [] });
  if (p.evolved && p.form && !entry.forms.includes(p.form)) entry.forms.push(p.form);
  if (p.ascended && p.riftForm && !entry.forms.includes(p.riftForm)) entry.forms.push(p.riftForm);
  if (p.shiny) {
    entry.shiny = true;
    if (p.evolved) entry.shinyForm = p.form;
  }
  return records;
}
function rememberPet(p) {
  if (!isOwnedPet(p)) return;
  if (!S.seen.includes(p.type)) S.seen.push(p.type);
  recordSpecimen(S.collection, p);
}
function addPet(p, bag = true) {
  p.id = S.pets.length;
  S.pets.push(p);
  rememberPet(p);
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
                ? "驻守已满，请先升级营地或换人"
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
