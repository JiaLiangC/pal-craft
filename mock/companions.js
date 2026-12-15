function phase(p) {
  if (!p.adult) return p.origin;
  if (!p.evolved) return "成长蜕变";
  if (p.evolutionForm) return p.evolutionForm;
  const [, jobs, routes] = species[p.type];
  const i = jobs.split(" / ").findIndex((job) => job.includes(p.job));
  return routes.split(" / ")[Math.max(i, 0)].split("：")[0];
}
const appearance = (p) =>
  p.everstone
    ? "不变印记 · " + p.lockedForm + "萌态（全部高阶能力保留）"
    : phase(p);
const duty = (p) =>
  p.place === "营地" ? (p.area ? S.sign : "基地") + " · " + p.job : p.place;
const vitals = (p) =>
  line("HP " + p.hp + "/100", "饱食 " + p.hunger + "　理智 " + p.sanity) +
  meter(p.hp, 100);
function feed(p) {
  return btn(
    "喂食 · 饲料 ×1",
    pay({ 饲料: 1 }, () => {
      p.hunger = Math.min(100, p.hunger + 20);
      if ((p.fed || 0) < 6) {
        p.trust = Math.min(100, p.trust + 1);
        p.fed = (p.fed || 0) + 1;
      }
      p.memory = "主人亲手喂食";
    }),
    "",
    p.hunger === 100 ? "已吃饱" : shortage({ 饲料: 1 }),
  );
}
function simulateDeath(p) {
  const i = S.pets.indexOf(p);
  if (!movePet(i, "倒下", "等待复活")) return;
  Object.assign(p, {
    hp: 0,
    trust: Math.max(0, p.trust - 5),
    gear: false,
    cargo: 0,
  });
  delete S.orders[i];
  bubble(p.name + "倒下了", p, { urgent: true, ownerOnly: true });
}
function revive(p) {
  const value = p.level + Number(p.adult) + 2 * Number(p.evolved) + p.training,
    cost = { 噩梦燃料: Math.ceil(value / 5) };
  return pane(
    "地表监工台 · 复活办理",
    note("倒下地点已标记，货物与装备原地掉落。保留成长和招式。"),
    p.reviving
      ? primary(
          "快进并领回专属球",
          change(() => {
            if (movePet(S.pets.indexOf(p), "球内", "待重新派工"))
              Object.assign(p, { hp: 50, reviving: false });
          }),
          fullBag(),
        )
      : note(costText(cost) + " · " + value + " 分钟") +
          primary(
            "开始复活",
            pay(cost, () => (p.reviving = true)),
            shortage(cost),
          ),
  );
}
function profile(p) {
  const skill = Object.keys(combos).find(
    (k) => p.attributes.filter((a) => combos[k][0].includes(a)).length >= 2,
  );
  switch (v.tab) {
    case 1:
      return (
        p.attributes
          .map((k) => line(traits[k][0] + " · " + k, traits[k][1]))
          .join("") +
        (skill
          ? pane(
              "隐藏组合 · " + skill + " · 生效中",
              note(combos[skill].slice(0, 2).join(" · ")),
            )
          : note("未发现组合")) +
        note(loadout(p))
      );
    case 2:
      return (
        line("工具槽", p.gear ? "工匠齿轮 · 作业加速" : "未装备") +
        row(
          btn(
            p.gear ? "卸下齿轮" : "装备工匠齿轮",
            change(() => {
              if (p.gear) {
                p.gear = false;
                S.stock.工匠齿轮++;
              } else directInteract(p, "装备");
            }),
            "",
            !p.hp ? "先复活" : !p.gear ? shortage({ 工匠齿轮: 1 }) : "",
          ),
          btn("铭印与超频", "E01"),
        ) +
        line("护符槽", "黄铜铃铛") +
        line(
          "随身驮包",
          Object.entries(p.pack)
            .map(([k, n]) => k + " ×" + n)
            .join(" · ") || "空包",
        ) +
        line("独立工作货舱", p.cargo + " 木头")
      );
    case 3:
      return (
        line("信赖", p.trust + "/100") +
        note(p.memory || "在灰松营地安家") +
        note(p.egg ? "遗传蛋招式 · " + p.egg : "今天 · " + p.action) +
        btn("发展史", jumpTo("F02", { report: 1 }))
      );
    default:
      return (
        vitals(p) +
        line("性格 · " + p.mood + "（纯气质，零数值）", moods[p.mood][1]) +
        line("信赖 " + p.trust, "阶段 · " + phase(p)) +
        line("外形", appearance(p)) +
        attributes(p) +
        line("长期分工", duty(p)) +
        line("眼下动作", p.action) +
        (p.egg ? note("蛋招式 · " + p.egg) : "")
      );
  }
}
const dispatchLink = (p, i) =>
  combat(p)
    ? btn("战斗指令", jumpTo("A03", { pet: i }), "", breedingReason(i))
    : btn(
        "安排工作",
        jumpTo("D01", { pet: i, step: 1, job: p.job }),
        "",
        dispatchBlock(i),
      );
pages.C01 = () => {
  const filters = ["全部", "工作", "战斗", "异常"];
  const list = S.pets
    .map((p, i) => i)
    .filter(
      (i) =>
        [true, !combat(S.pets[i]), combat(S.pets[i]), !S.pets[i].hp][
          v.filter || 0
        ],
    );
  if (list.length && !list.includes(v.pet)) v.pet = list[0];
  const p = pet(),
    i = v.pet;
  const select = (changeIndex) => {
    v.pet = changeIndex;
    render();
  };
  v.arrow = (delta) => {
    if (list.length)
      select(list[(list.indexOf(i) + delta + list.length) % list.length]);
  };
  debug(
    "模拟死亡 · " + p.name,
    change(() => {
      if (p.hp) simulateDeath(p);
    }),
  );
  const start = Math.floor(list.indexOf(i) / 4) * 4;
  const roster =
    tabs("filter", filters) +
    list
      .slice(start, start + 4)
      .map((j) => {
        const a = S.pets[j];
        return btn(
          avatar(a) +
            `<span>${titleOf(a)} Lv.${a.level} ${badge(a)}<small>长期分工　${duty(a)}</small><small>眼下动作　${a.action}</small></span>`,
          () => select(j),
          "pet " + (i === j ? "active" : ""),
        );
      })
      .join("") +
    (list.length
      ? row(
          btn("上页", () => select(list[start - 4] ?? list[0])),
          `${start / 4 + 1} / ${Math.ceil(list.length / 4)}`,
          btn("下页", () => select(list[start + 4] ?? list[0])),
        )
      : note("暂无匹配伙伴"));
  return split(
    roster,
    !list.length
      ? btn("显示全部", set("filter", 0))
      : identity(p) +
          tabs("tab", ["概况", "能力词条", "装备", "经历"]) +
          profile(p) +
          (p.hp
            ? row(
                btn("成长进化", jumpTo("C02", { pet: i })),
                btn("双槽配招", jumpTo("C03", { pet: i })),
                btn("对比 / 带徒", "C04"),
                dispatchLink(p, i),
                feed(p),
                btn(
                  "打开驮包",
                  jumpTo("A02", { pet: i, menu: "bag" }),
                  "",
                  breedingReason(i) || (!inBag(i) ? "伙伴不在球袋" : ""),
                ),
              )
            : revive(p)) +
          btn(
            "复活名单 (" + S.pets.filter((a) => !a.hp).length + ")",
            set("filter", 3),
          ),
  );
};
const training = {
  伐木: [
    "连斧 · 大树少挥 2 刀",
    "自动衔接邻树并收种",
    "满载木材不降移速",
    "先交满仓 / 沿途补栽",
  ],
  运输: ["装卸加快", "满载减速减半", "合并顺路箱货", "急单优先 / 大宗满载"],
  守护: ["截击加速", "格挡抗击退", "替低血伙伴挡位", "护盾回充加快"],
  强攻: ["追击加速", "利落撤步", "异常追伤", "集火零迟滞"],
  牵制: ["控制增程", "打断提速", "优先后排威胁", "加大脱身距离"],
  支援: ["吟唱加速", "低血优先", "节省蜂蜜", "急救加速安抚"],
};
const numerals = ["I", "II", "III", "IV"];
const trainingLevels = [12, 15, 18, 20];
function talentChoices(p) {
  const choices = {
    "兔子:采集": ["疾采", "记路"],
    "草蜥蜴:播种": ["节种", "润土"],
    "水獭:收割": ["沿岸连割", "保鲜入袋"],
    "水獭:渔夫": ["耐竿巧钓", "多鱼满篓"],
    "火猎犬:强攻": ["连焰爆发", "破冰先手"],
    "冰企鹅:冷藏": ["极冻锁鲜", "双箱兼顾"],
    "石虾:采矿": ["深岩破脉", "省耗稳采"],
    "发条战车:守护": ["铁壁冲锋", "护阵固守"],
    "蜘蛛战士:牵制": ["密网封路", "影袭毒牙"],
    "高脚鸟:强攻": ["哨卫反击", "破甲啄击"],
    "迷你树精:园丁": ["林野共育", "幼树护苗"],
    "小火龙蝇:冶炼": ["余温接炉", "节燃提纯"],
    "小火龙蝇:强攻": ["炽翼速冷", "融盾爆发"],
    "兔人:收割": ["月夜连收", "细心整田"],
    "皮弗娄牛:运输": ["满载疾行", "急件冷链"],
    "皮弗娄牛:守护": ["铁角分伤", "坚盾续航"],
    "鼹鼠:采矿": ["远距探脉", "轻掘省力"],
    "乌鸦:轻运": ["空投急送", "顺路拾羽"],
    "蝴蝶:照料": ["双株齐护", "引蜂授粉"],
    "蜜蜂:养蜂": ["轮采护巢", "花粉扩繁"],
    "蜜蜂:强攻": ["连刺破甲", "游击避伤"],
    "伏特羊:牵制": ["连电打断", "雨幕增幅"],
    "伏特羊:运输": ["雨天稳驮", "山地疾步"],
    "浣猫:理货": ["高速并箱", "急缺补台"],
  };
  return (
    choices[p.type + ":" + p.job] ||
    {
      伐木: ["赶工", "养林"],
      运输: ["急单优先", "大宗满载"],
      强攻: ["追击", "接应"],
      守护: ["不动岩阵", "反震护后"],
      牵制: ["深寒迟缓", "冰雾护友"],
      支援: ["节蜜群护", "极速救急"],
      烹饪: ["旺火快煮", "香气秘方"],
      温控: ["广域调温", "节能恒温"],
      理货: ["高速并箱", "急缺补台"],
    }[p.job] || ["疾采", "记路"]
  );
}
function trainCost(p, n) {
  const material = species[p.type][3],
    sub = { 红宝石: "木炭", 蓝宝石: "冰", 猫尾: "树枝", 电羊奶: "草" };
  const special =
    p.type === "冰火变种猎犬"
      ? n === 4
        ? { 红宝石: 1, 蓝宝石: 1 }
        : { 木炭: n, 冰: n }
      : sub[material]
        ? n === 4
          ? { [material]: 1 }
          : { [sub[material]]: n }
        : { [material]: n };
  const cost = { 木头: n * 4, 石头: n * 2 };
  for (const [k, amount] of Object.entries(special))
    cost[k] = (cost[k] || 0) + amount;
  return cost;
}
function growthCost(p) {
  return evolutionChoice(p).cost;
}
function evolutionOptions(p) {
  const options = {
    猪人: [
      {
        label: "成长蜕变 · 林地长老猪",
        form: "林地长老猪",
        cost: S.relayBatches >= 3 ? {} : { 松果: 4 },
        reason:
          (p.deliveries || 0) >= 40 || S.relayBatches >= 3
            ? ""
            : "需累计伐木 40 棵或黄金林场交接 3 批",
      },
      {
        label: "天象奇遇 · 月圆月岩",
        form: "月光狂猪",
        cost: { 月岩: 2 },
        reason: S.fullMoon ? "" : "需月圆",
        job: "强攻",
        core: "月辉狂袭",
        eco: "暗影/重甲",
      },
    ],
    猎犬: [
      {
        label: "触媒分支 · 暗影噬魂犬",
        form: "暗影噬魂犬",
        cost: { 紫宝石: 1, 噩梦燃料: 3 },
      },
      {
        label: "触媒分支 · 炽焰魔犬",
        form: "炽焰魔犬",
        cost: { 红宝石: 1 },
        eco: "火焰",
        core: "炽焰连袭",
        job: "强攻",
      },
      {
        label: "触媒分支 · 霜牙冰狼",
        form: "霜牙冰狼",
        cost: { 蓝宝石: 1 },
        eco: "寒冰",
        core: "寒流吐息",
        job: "牵制",
      },
      {
        label: "高信赖羁绊 · 苍原狼王",
        form: "苍原狼王",
        cost: {},
        reason: p.trust >= 80 ? "" : "狼王需信赖 ≥80",
      },
    ],
    蜜蜂: [
      {
        label: "触媒分支 · 圣蜜医蜂",
        form: "圣蜜医蜂",
        cost: { 蜂蜜: 6, 花瓣: 6 },
        job: "支援",
        core: "蜂蜜急救",
      },
      {
        label: "奇遇顿悟 · 首次救起濒死队友",
        form: "圣蜜医蜂",
        cost: {},
        reason: p.savedAlly ? "" : "需首次救起濒死队友",
        job: "支援",
        core: "蜂蜜急救",
      },
      {
        label: "触媒分支 · 鎏金花后蜂",
        form: "鎏金花后蜂",
        cost: { 蜂王浆: 1 },
        job: "养蜂",
        core: "丰收之歌",
      },
      {
        label: "触媒分支 · 赤针战蜂",
        form: "赤针战蜂",
        cost: { 红宝石: 1, 蜂刺: 6 },
        job: "强攻",
        core: "赤针疾刺",
      },
    ],
    火猎犬: [
      {
        label: "触媒分支 · " + (combat(p) ? "灰烬炎魔犬" : "灶火暖炉犬"),
        form: combat(p) ? "灰烬炎魔犬" : "灶火暖炉犬",
        cost: combat(p) ? { 红宝石: 1, 狗牙: 4 } : { 木炭: 6, 红宝石: 1 },
      },
    ],
    冰猎犬: [
      {
        label: "触媒分支 · " + (combat(p) ? "极寒霜狼" : "霜巡雪犬"),
        form: combat(p) ? "极寒霜狼" : "霜巡雪犬",
        cost: combat(p) ? { 蓝宝石: 1, 狗牙: 4 } : { 冰: 6, 蓝宝石: 1 },
      },
    ],
    冰火变种猎犬: [
      {
        label: "触媒分支 · 双极冰火魔狼",
        form: "双极冰火魔狼",
        cost: { 红宝石: 1, 蓝宝石: 1, 噩梦燃料: 2 },
      },
    ],
    兔子: [
      {
        label: "高信赖羁绊 · 绒耳灌丛斥候",
        form: "绒耳灌丛斥候",
        cost: {},
        reason: p.trust >= 75 ? "" : "需信赖 ≥75",
      },
    ],
    草蜥蜴: [
      {
        label: "成长蜕变 · 翠叶育苗龙",
        form: "翠叶育苗龙",
        cost: { 种子: 6, 活木: 1 },
      },
    ],
    水獭: [
      { label: "成长蜕变 · 银鳞滩主", form: "银鳞滩主", cost: { 芦苇: 6 } },
      {
        label: "触媒分支 · 极地寒獭",
        form: "极地寒獭",
        cost: { 冰: 6, 蓝宝石: 1 },
      },
    ],
    冰企鹅: [
      {
        label: "成长蜕变 · 极地寒窖领主",
        form: "极地寒窖领主",
        cost: { 冰: 8, 石砖: 2 },
      },
    ],
    石虾: [
      {
        label: "触媒分支 · 地脉晶岩巨虾",
        form: "地脉晶岩巨虾",
        cost: { 石砖: 4, 金块: 4 },
      },
    ],
    发条战车: [
      {
        label: "触媒分支 · 重装进化",
        form: combat(p) ? "铁壁圣盾战车" : "重装开路机",
        cost: { 齿轮: 1, 大理石: 4, 金块: 2 },
      },
    ],
    蜘蛛战士: [
      {
        label: "成长蜕变 · 暗影织网魔",
        form: "暗影织网魔",
        cost: { 蜘蛛丝: 8, 噩梦燃料: 3 },
      },
    ],
    高脚鸟: [
      {
        label: "成长蜕变 · 铁喙守望者",
        form: "铁喙守望者",
        cost: { 鸟羽: 4, 石砖: 2 },
      },
    ],
    迷你树精: [
      {
        label: "成长蜕变 · 远古森灵树王",
        form: "远古森灵树王",
        cost: { 活木: 4, 松果: 6 },
      },
    ],
    小火龙蝇: [
      {
        label: "触媒分支 · 炽翼熔岩龙蝇",
        form: "炽翼熔岩龙蝇",
        cost: { 红宝石: 1, 木炭: 8 },
      },
    ],
    兔人: [
      {
        label: "成长蜕变 · 月下花匠兔人",
        form: "月下花匠兔人",
        cost: { 兔绒: 1, 胡萝卜: 6 },
      },
    ],
    皮弗娄牛: [
      {
        label: "成长蜕变 · 霜毛商队巨牛",
        form: "霜毛商队巨牛",
        cost: { 牛毛: 6, 鞍绳: 2 },
      },
    ],
    鼹鼠: [
      {
        label: "成长蜕变 · 金爪探脉鼹鼠",
        form: "金爪探脉鼹鼠",
        cost: { 燧石: 6, 金块: 2 },
      },
    ],
    乌鸦: [
      {
        label: "成长蜕变 · 夜羽急递信使",
        form: "夜羽急递信使",
        cost: { 黑色羽毛: 6, 绳子: 2 },
      },
    ],
    蝴蝶: [
      {
        label: "高信赖羁绊 · 琉璃花田蝶",
        form: "琉璃花田蝶",
        cost: {},
        reason:
          p.trust >= 75 && S.districts.includes("蜜蜂花园")
            ? ""
            : "需信赖 ≥75 与蜜蜂花园",
      },
    ],
    伏特羊: [
      {
        label: "天象奇遇 · 雷雨引雷",
        form: "苍雷羊王",
        cost: {},
        reason: S.thunderstorm && p.deliveries ? "" : "需雷雨天有效出战或运货",
      },
      {
        label: "触媒分支 · 苍雷羊王",
        form: "苍雷羊王",
        cost: { 电羊奶: 1, 金块: 4 },
      },
    ],
    浣猫: [
      {
        label: "高信赖羁绊 · 灵尾藏宝猫",
        form: "灵尾藏宝猫",
        cost: {},
        reason: p.trust >= 75 ? "" : "需信赖 ≥75",
      },
    ],
  };
  return options[p.type] || [];
}
function evolutionChoice(p) {
  const list = evolutionOptions(p);
  return (
    list[v.evolution || 0] ||
    list[0] || {
      label: "查看物种进化条件",
      cost: {},
      reason: "请查物种图鉴的进化条件",
    }
  );
}
function trainingBlock(p, talent = v.talent) {
  const n = p.training + 1;
  return (
    campBlock(S.pets.indexOf(p)) ||
    battleReason(p) ||
    (!p.evolved ? "先 Lv.12 生物进化" : "") ||
    (p.level < trainingLevels[n - 1] ? "需 Lv." + trainingLevels[n - 1] : "") ||
    (n > 4 ? "IV 级训练已完成" : "") ||
    (n === 4 && !talentChoices(p).includes(talent)
      ? "请在 IV 级选择专长风格"
      : "") ||
    shortage(trainCost(p, n))
  );
}
function growthBlock(p) {
  return (
    campBlock(S.pets.indexOf(p)) ||
    battleReason(p) ||
    (p.cargo ? "请先卸货" : "") ||
    (p.level < (p.adult ? 12 : 5) ? "需 Lv." + (p.adult ? 12 : 5) : "") ||
    (!p.adult && !p.deliveries ? "需一次有效交货或协战" : "") ||
    (p.adult ? evolutionChoice(p).reason || shortage(growthCost(p)) : "")
  );
}
pages.C02 = () => {
  const p = pet(),
    n = p.training + 1,
    cost = trainCost(p, n);
  for (const level of [5, 12, 15, 18, 20])
    debug(
      "经验升至 Lv." + level,
      change(() => {
        p.level = Math.max(p.level, level);
        p.experience = levelXP(p.level);
      }),
    );
  debug(
    "有效交货与月圆奇遇",
    change(() => {
      p.deliveries = 40;
      S.fullMoon = true;
    }),
  );
  const steps = training[p.job] || [
    "工序提速",
    "优先临期材料",
    "连续作业",
    "作业偏好",
  ];
  const locked = trainingBlock(p);
  const growCost = p.adult ? growthCost(p) : {};
  const xp = Object.values(p.dailyXP).reduce((a, b) => a + b, 0);
  return split(
    identity(p) +
      note(
        "幼崽（仅蛋孵）/ 原生一阶 Lv.1 → 成长蜕变 Lv.5 → 生物进化 Lv.12 → Lv.20 满级专长暨训练 IV 级",
      ) +
      line("当前阶段", phase(p)) +
      line("外形", appearance(p)) +
      btn(
        "不变印记 · " + (p.everstone ? "开" : "关"),
        change(() => {
          if (!p.everstone) p.lockedForm = p.origin;
          p.everstone = !p.everstone;
        }),
        "",
        campBlock(v.pet),
      ) +
      pane(
        "今日经验 · " + xp + "/120",
        meter(xp, 120),
        note(
          `工时 ${p.dailyXP.work}/45（含提前完工补记） + 贡献 ${p.dailyXP.contribution}/45 + 目标 ${p.dailyXP.goal}/30`,
        ),
      ),
    pane(
      "永久训练 · " + (numerals[p.training - 1] || "未训练"),
      steps
        .map((s, i) =>
          line(
            numerals[i] +
              " 级 · Lv." +
              trainingLevels[i] +
              (i < p.training ? " ✓" : ""),
            i === 3
              ? "满级专长二选一 · " + (p.talent || talentChoices(p).join(" / "))
              : s,
          ),
        )
        .join(""),
      note("日常基础耗粮变化：+0% · 仅计复活价值"),
      n === 4 || p.training === 4
        ? row(
            ...talentChoices(p).map((t) =>
              btn(
                t,
                change(() => {
                  if (p.training === 4) p.talent = t;
                  else v.talent = t;
                }),
                (p.training === 4 ? p.talent : v.talent) === t ? "active" : "",
                campBlock(v.pet),
              ),
            ),
            note("IV 级即 Lv.20 专长；解锁后基地免费切换"),
          )
        : "",
      n <= 4
        ? note(costText(cost)) +
            primary(
              "确认训练 " + numerals[n - 1] + " 级",
              pay(
                cost,
                () => {
                  p.training++;
                  if (n === 4) p.talent = v.talent;
                },
                () =>
                  p.training !== n - 1
                    ? "训练状态已变化，请重新确认"
                    : trainingBlock(p),
              ),
              locked,
            )
        : note("IV 级训练完成"),
      !p.evolved
        ? note(costText(growCost)) +
            primary(
              p.adult ? "确认 Lv.12 生物进化" : "确认 Lv.5 成长蜕变",
              pay(
                growCost,
                () => {
                  if (p.adult) {
                    const choice = evolutionChoice(p);
                    p.evolved = true;
                    p.evolutionForm = choice.form;
                    if (choice.job) {
                      p.job = choice.job;
                      p.core = choice.core;
                    }
                    if (choice.eco) p.eco = choice.eco;
                    p.working = false;
                    if (S.orders[v.pet]) S.orders[v.pet].orderId = null;
                    p.free =
                      p.library.find((k) => !incompatibleMove(p, k)) || null;
                  } else p.adult = true;
                },
                () => growthBlock(p),
              ),
              growthBlock(p),
            )
        : "",
    ) +
      pane(
        "路线预览 · " + p.type,
        note(
          "四大途径：① 成长蜕变（Lv.5 免费） / ② 触媒分支（Lv.12） / ③ 天象奇遇（月圆月岩） / ④ 高信赖 ≥75 羁绊（物种条件另列）",
        ),
        !p.evolved
          ? row(
              ...evolutionOptions(p).map((choice, i) =>
                btn(
                  choice.label,
                  set("evolution", i),
                  (v.evolution || 0) === i ? "active" : "",
                ),
              ),
            )
          : "",
        routePreview(p),
        btn("双槽配招", jumpTo("C03", { pet: v.pet })),
      ),
  );
};

const loadout = (p) =>
  p.core + " + " + (p.evolved ? p.free || "待配招" : "Lv.12 解锁");
function learnBlock(p, k) {
  if (!p.hp) return "先复活";
  if (p.library.includes(k)) return "已经学会";
  if (!S.tm[k]) return "缺少卷轴";
  return incompatibleMove(p, k);
}
function incompatibleMove(p, k) {
  const jobs = moves[k][1].split("/");
  if (
    !jobs.includes(p.job) &&
    !jobs.includes(combat(p) ? "全战" : "全生活") &&
    !(p.job === "伐木" && jobs.includes("林矿")) &&
    !jobs.includes(p.job + "·" + ecoOf(p))
  )
    return "职业不兼容";
  return "";
}
function slot(p, k, i) {
  return pane(
    "槽位 " + i + (i === 1 ? " · 核心招牌技" : " · 自由配招技"),
    k
      ? line(k + " " + moveRank(p, k), p.forms[k] || "原形态") +
          note(moves[k][2]) +
          note(
            "自动熟练 " +
              (p.proficiency[k] || 0) +
              ((p.proficiency[k] || 0) < 25 ? "/25" : "/80") +
              (i === 1
                ? " · 成长档 Lv." + (p.evolved ? 12 : p.adult ? 5 : 1)
                : ""),
          )
      : note("Lv.12 进化后从招式库选择"),
  );
}
function catalyst(p, key) {
  if (!key) return "";
  const context = () => campBlock(S.pets.indexOf(p)) || battleReason(p);
  return pane(
    "宝石定向变异催化 · " + key,
    note("原形态 · " + moves[key][2]),
    moves[key][3]
      .split("；")
      .map((s) => {
        const [color, desc] = s.split("→"),
          name = desc.split("（")[0],
          cost = { [color + "宝石"]: 1, 噩梦燃料: 2 };
        return (
          line("变异分支", desc) +
          (p.unlocked.includes(name)
            ? btn(
                "免费切换 · " + name,
                change(() => (p.forms[key] = name)),
                "",
                context(),
              )
            : note(costText(cost)) +
              primary(
                "确认催化 · " + name,
                pay(
                  cost,
                  () => {
                    p.unlocked.push(name);
                    p.forms[key] = name;
                  },
                  context,
                ),
                context() || shortage(cost),
              ))
        );
      })
      .join(""),
    btn(
      "免费切回原形态",
      change(() => delete p.forms[key]),
      "",
      context(),
    ),
  );
}
pages.C03 = () => {
  const p = pet(),
    core = p.core;
  debug(
    "模拟核心技有效触发 25 次",
    change(() => useMove(p, core, 25)),
  );
  debug(
    "补充连斧破木 TM",
    change(() => S.tm.连斧破木++),
  );
  return (
    identity(p) +
    note(
      "42 招式 · 槽位 1：Lv.1 基础 / Lv.5 进阶 / Lv.12 终阶；槽位 2：Lv.12 进化解锁。熟练度 I→II(25次)→III(80次) 全自动升级、零突破材料费。",
    ) +
    grid(slot(p, core, 1), slot(p, p.free, 2)) +
    (p.free
      ? line(
          "联动效果",
          p.free === "顺手归拢"
            ? "提速伐木 + 自动收种，衔接领班补栽"
            : moves[core][2].split("，")[0] + " + " + moves[p.free][2],
        )
      : "") +
    (p.hp
      ? grid(
          pane(
            "已学招式库 · 免费更换槽位 2",
            row(
              ...p.library.map((k) =>
                btn(
                  k,
                  change(() => (p.free = k)),
                  p.free === k ? "active" : "",
                  p.evolved
                    ? campBlock(v.pet) ||
                        battleReason(p) ||
                        incompatibleMove(p, k)
                    : "Lv.12 进化后解锁",
                ),
              ),
            ),
            "<h3>招式卷轴（TM）</h3>",
            row(
              ...Object.keys(S.tm).map((k) =>
                btn(
                  "学习 " + k + " TM ×" + S.tm[k],
                  change(() => {
                    S.tm[k]--;
                    p.library.push(k);
                    p.memory = "卷轴习得 " + k;
                  }),
                  "",
                  learnBlock(p, k),
                ),
              ),
            ),
            btn("流浪工匠兑换", jumpTo("F01", { section: 3 })),
          ),
          core
            ? tabs("slot", p.free ? [core, p.free] : [core]) +
                catalyst(p, v.slot && p.free ? p.free : core)
            : btn("去成年", jumpTo("C02", { pet: v.pet })),
        )
      : note("请先复活"))
  );
};
function routePreview(p) {
  const [, jobs, routes] = species[p.type];
  const choices = jobs.split(" / "),
    index = v.route || 0;
  return (
    (choices.length > 1
      ? tabs("route", choices) + note("互斥路线，选择后失去另一职业能力")
      : "") +
    note(routes.split(" / ")[index]) +
    note("背包 · " + species[p.type][5])
  );
}
function mentorBlock({ master, apprentice, move }) {
  const a = S.pets[master],
    b = S.pets[apprentice];
  return (
    campBlock(master) ||
    campBlock(apprentice) ||
    battleReason(a) ||
    battleReason(b) ||
    (a.level !== 20 || b.level >= 20 || a.job !== b.job
      ? "需 Lv.20 满级师傅与同工种未满级徒弟"
      : !move || !a.library.includes(move) || b.library.includes(move)
        ? "没有可传招式"
        : incompatibleMove(b, move))
  );
}
function practice() {
  const lesson = S.mentor;
  if (!lesson || lesson.paused || lesson.done || mentorBlock(lesson)) return;
  if (lesson.progress < 3) {
    lesson.progress++;
    return;
  }
  const student = S.pets[lesson.apprentice];
  student.library.push(lesson.move);
  gainXP(student, "goal", 12);
  student.memory = S.pets[lesson.master].name + "传授 " + lesson.move;
  lesson.done = true;
  S.history.push("首次带徒 · " + student.name + " 学会 " + lesson.move);
}
pages.C04 = () => {
  const bound = S.mentor;
  const lesson = bound || {
    master: 0,
    apprentice: 5,
    move: v.lesson,
    progress: 0,
  };
  const master = S.pets[lesson.master],
    student = S.pets[lesson.apprentice];
  const eligible = master.library.filter((k) => !student.library.includes(k));
  if (!bound && !eligible.includes(lesson.move)) lesson.move = eligible[0];
  const block = mentorBlock(lesson);
  debug(
    "示范至 2/3",
    change(() => {
      if (!lesson.done && !block) S.mentor = { ...lesson, progress: 2 };
    }),
  );
  return (
    grid(
      ...[0, 4].map((i, j) => {
        const a = S.pets[i];
        return pane(
          "同种同职 · 伐木",
          identity(a),
          line(phase(a), a.talent || "专长待选"),
          note(loadout(a)),
          line("近 3 日实收", j ? "194 根" : "218 根"),
          line("每百根耗粮", j ? "152 点" : "138 点"),
          btn("查看档案", jumpTo("C01", { pet: i })),
        );
      }),
    ) +
    pane(
      "老伙伴带徒传招",
      note(
        "同营同工种 · Lv.20 师傅带 <Lv.20 徒弟；示范不产货，课题去重传授一项自由技。",
      ),
      btn(
        "联机共享名师登记 · " + (master.sharedMentor ? "已登记" : "未登记"),
        change(() => (master.sharedMentor = !master.sharedMentor)),
        "",
        master.level === 20 ? campBlock(lesson.master) : "需 Lv.20 师傅",
      ),
      row(
        titleOf(master) +
          " Lv." +
          master.level +
          " → " +
          student.name +
          " Lv." +
          student.level,
        avatar(student),
      ),
      meter(lesson.progress, 3),
      line(
        "实操示范 " + lesson.progress + "/3",
        lesson.done
          ? "已出师 · " + lesson.move
          : block
            ? "已暂停 · " + block
            : lesson.paused
              ? "已暂停"
              : bound
                ? "已绑定"
                : "同营 · 同工种",
      ),
      lesson.done
        ? row(
            btn("查看徒弟招式库", jumpTo("C03", { pet: lesson.apprentice })),
            btn(
              "解除关系",
              change(() => (S.mentor = null)),
            ),
          )
        : row(
            ...eligible.map((k) =>
              btn(
                k,
                change(() => {
                  v.lesson = k;
                  if (bound && bound.move !== k) {
                    bound.move = k;
                    bound.progress = 0;
                  }
                }),
                lesson.move === k ? "active" : "",
              ),
            ),
            !bound
              ? primary(
                  "绑定师徒",
                  change(() => {
                    if (!mentorBlock(lesson)) S.mentor = lesson;
                  }),
                  block,
                )
              : row(
                  btn(
                    lesson.paused ? "继续" : "暂停",
                    change(() => (lesson.paused = !lesson.paused)),
                  ),
                  btn(
                    "解除",
                    change(() => (S.mentor = null)),
                  ),
                  primary(
                    lesson.progress < 3
                      ? "实操示范"
                      : "出师传授 " + lesson.move,
                    change(practice),
                    block || (lesson.paused ? "请先继续" : ""),
                  ),
                ),
          ),
    )
  );
};
