function phase(p) {
  if (!p.adult) return "幼年";
  if (!p.evolved) return "成年";
  const [, jobs, routes] = species[p.type];
  const i = jobs.split(" / ").findIndex((job) => job.includes(p.job));
  return routes.split(" / ")[Math.max(i, 0)].split("：")[0];
}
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
            change(() => (p.gear = !p.gear)),
            "",
            p.hp ? "" : "先复活",
          ),
          btn("铭印与超频", "E01"),
        ) +
        line("护符槽", "黄铜铃铛") +
        line("驮包 · 工作货物", p.cargo + " 木头")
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
        line("性格 · " + p.mood, moods[p.mood][1]) +
        line("信赖 " + p.trust, "阶段 · " + phase(p)) +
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
  if (p.type === "冰火变种猎犬")
    return p.adult
      ? { 木板: 6, 石砖: 4, 金块: 6, 噩梦燃料: 3, 红宝石: 1, 蓝宝石: 1 }
      : { 木头: 12, 石头: 8, 绳子: 3, 噩梦燃料: 1 };
  if (p.type === "冰猎犬")
    return p.adult
      ? { 木板: 4, 石砖: 2, 金块: 4, 蓝宝石: 1 }
      : { 木头: 10, 石头: 6, 绳子: 2, 冰: 2 };
  const material = species[p.type][3];
  return p.adult
    ? { 木板: 2, 金块: 2, [material]: 4 }
    : { 木头: 6, 草: 4, [material]: 2 };
}
pages.C02 = () => {
  const p = pet(),
    n = p.training + 1,
    cost = trainCost(p, n);
  debug(
    "经验升至 Lv.10",
    change(() => (p.level = 10)),
  );
  const steps = training[p.job] || [
    "工序提速",
    "优先临期材料",
    "连续作业",
    "作业偏好",
  ];
  const locked = !p.hp
    ? "先办理复活"
    : !p.evolved
      ? "先特殊进化"
      : p.level < n + 6
        ? "需 Lv." + (n + 6)
        : shortage(cost);
  const growCost = growthCost(p);
  return split(
    identity(p) +
      note("幼年 → Lv.3 成年 → Lv.7 进化 → Lv.10 专长") +
      line("当前阶段", phase(p)) +
      pane(
        "今日经验 · 84/100",
        meter(84, 100),
        note("工时 32（含提前完工补记 16） + 贡献 32 + 目标 20"),
      ),
    pane(
      "永久训练 · " + (numerals[p.training - 1] || "未训练"),
      steps
        .map((s, i) =>
          line(numerals[i] + " 级 " + (i < p.training ? "✓" : ""), s),
        )
        .join(""),
      note("日常基础耗粮变化：+0% · 仅计复活价值"),
      n <= 4
        ? note(costText(cost)) +
            primary(
              "确认训练 " + numerals[n - 1] + " 级",
              pay(cost, () => p.training++),
              locked,
            )
        : note("IV 级训练完成"),
      !p.evolved
        ? note(costText(growCost)) +
            primary(
              p.adult ? "特殊进化" : "确认成年",
              pay(growCost, () => {
                if (p.adult) {
                  p.evolved = true;
                  p.free = p.library[0];
                } else p.adult = true;
              }),
              !p.hp
                ? "先复活"
                : p.level < (p.adult ? 7 : 3)
                  ? "等级不足"
                  : shortage(growCost),
            )
        : "",
      p.level === 10 && p.evolved
        ? row(
            "专长 · " + (p.talent || "待选"),
            ...(p.job === "伐木" ? ["赶工", "养林"] : ["稳健", "迅捷"]).map(
              (t) =>
                btn(
                  t,
                  change(() => (p.talent = t)),
                ),
            ),
          )
        : "",
    ) +
      pane(
        "路线预览 · " + p.type,
        routePreview(p),
        btn("双槽配招", jumpTo("C03", { pet: v.pet })),
      ),
  );
};

const loadout = (p) =>
  (p.adult ? p.core : "成年解锁") + " + " + (p.free || "待配招");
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
    !jobs.includes(p.job + "·" + species[p.type][0])
  )
    return "职业不兼容";
  return "";
}
function slot(p, k, i) {
  return pane(
    "槽位 " + i + (i === 1 ? " · 核心招牌技" : " · 自由配招技"),
    k
      ? line(
          k + (i === 1 && p.evolved ? " II" : " I"),
          p.forms[k] || "原形态",
        ) + note(moves[k][2])
      : note(i === 1 ? "成年解锁" : "进化后从招式库选择"),
  );
}
function catalyst(p, key) {
  if (!key) return "";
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
              )
            : note(costText(cost)) +
              primary(
                "确认催化 · " + name,
                pay(cost, () => {
                  p.unlocked.push(name);
                  p.forms[key] = name;
                }),
                shortage(cost),
              ))
        );
      })
      .join(""),
    btn(
      "免费切回原形态",
      change(() => delete p.forms[key]),
    ),
  );
}
pages.C03 = () => {
  const p = pet(),
    core = p.adult ? p.core : null;
  debug(
    "补充连斧破木 TM",
    change(() => S.tm.连斧破木++),
  );
  return (
    identity(p) +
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
                  p.evolved ? incompatibleMove(p, k) : "进化后解锁",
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
            btn("流浪工匠兑换", jumpTo("F01", { section: 2 })),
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
    (a.level !== 10 || b.level >= 10 || a.job !== b.job
      ? "需满级师傅与同工种未满级徒弟"
      : !move || !a.library.includes(move) || b.library.includes(move)
        ? "没有可传招式"
        : "")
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
      row(
        titleOf(master) + " Lv.10 → " + student.name + " Lv." + student.level,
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
        ? btn("查看徒弟招式库", jumpTo("C03", { pet: lesson.apprentice }))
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
