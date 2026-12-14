function pair(label, value) {
  return `<div class="line">${label}<b>${value}</b></div>`;
}
function hero(label, key, desc) {
  return art(key, "illustration") + `<h2>${label}</h2>` + note(desc);
}
function set(k, value, msg) {
  return update(() => (S[k] = value), msg);
}
function pickPet(a) {
  S.me = (a + S.pets.length) % S.pets.length;
  v.me = S.me;
  render();
}
function selectedCard(a) {
  return row(
    html(a.name),
    petGo(a.id, "C03"),
    a.species + " · Lv." + a.level,
    a.art,
    a.id === p.id,
  );
}
function capture() {
  const k = S.pets.length;
  const a = {
    ...S.pets[v.catch === "hound" ? 5 : 0],
    id: k,
    art: v.catch || "pigman",
    species: v.catch === "hound" ? "猎犬" : "猪人",
    main: v.catch === "hound" ? "护卫" : "伐木",
    extra: v.catch === "hound" ? "" : "搬运",
    level: 1,
    name: "新伙伴" + k,
    notes: ["刚刚收服"],
    rank: 1,
    training: 0,
    stage: 0,
    traits: ["手脚麻利"],
    candidates: null,
    mark: 0,
    bag: [],
    inBall: true,
    status: "球内",
    zone: -1,
    hunger: 80,
    dead: false,
  };
  a.duty = a.career = a.main;
  S.pets.push(a);
  S.me = k;
  v.caught = true;
  done("捕获成功");
}
function releasePet() {
  if (p.dead) return go("E05");
  if (p.inBall) {
    p.inBall = false;
    p.status = "已放出";
    p.cooldown = 8;
    done("放出成功", "C03");
  } else go("C06");
}
function takeBack(drop) {
  if (p.cooldown || p.fighting) return toast("请等待冷却或脱战");
  if (drop) {
    p.cargo = 0;
    p.bag = [];
  }
  p.status = "球内";
  p.inBall = true;
  p.cooldown = 5;
  done("已收回专属球", "C02");
}
function manageBag() {
  const board = grid(
    Array.from({ length: Math.max(9, p.bag.length) }, (_, i) =>
      btn(
        p.bag[i] || "空格",
        update(() => {
          if (p.bag[i]) S.inventory.push(p.bag.splice(i, 1)[0]);
          else if (S.inventory.length) p.bag.push(S.inventory.shift());
        }),
        p.bag[i] ? "cargo" : "",
      ),
    ).join(""),
    3,
  );
  return (
    pane("随身物品 · 点击取出或放入", board) +
    pane(
      "主人背包",
      group(
        ...S.inventory.map((a, i) =>
          btn(
            a,
            update(() => {
              if (p.bag.length >= 9) return;
              p.bag.push(...S.inventory.splice(i, 1));
            }),
          ),
        ),
      ) +
        group(
          btn(
            "全部取出",
            update(() => S.inventory.push(...p.bag.splice(0))),
          ),
          btn(
            p.allow ? "已允许补给" : "允许消耗补给槽",
            update(() => (p.allow = !p.allow)),
          ),
        ),
    )
  );
}
const profileTabs = ["概况", "能力", "装备", "经历"];
const gearInfo = {
  工匠齿轮: ["work_gear", "工作 +8%"],
  行旅绑带: ["travel_gear", "移动 +10%"],
  黄铜铃铛: ["copper_bell", "额外信赖 +2"],
  暗影勋章: ["shadow_medal", "理智损耗 -15%"],
};
const skillInfo = {
  利爪: ["攻击 +12%，持续生效", "持续作战"],
  好战: ["攻击速度 +8%", "长时间接战"],
  连击: ["每 4 次普攻追加一次半额伤害", "持续输出"],
  狂暴: ["攻击提高 30%，持续 8 秒，结束后短暂疲劳", "短时间爆发"],
  强力运输: ["搬运量 +30%", "大宗运输"],
  掌火: ["生火效率 +15%", "炉火作业"],
  扩散授粉: ["一次照料最多 3 株作物", "邻近作物"],
  致命一击: ["20% 概率造成双倍伤害", "爆发输出"],
  狩猎之王: ["连续攻击同一目标，最高增伤 50%", "长时间对抗强敌"],
  熟能生巧: ["工作速度提高 10%", "通用作业"],
  精打细算: ["维护消耗减少 20%", "节省补给"],
  连续作业: ["连续工作时逐渐提高效率", "长时作业"],
  丰收体质: ["额外获得普通产物，有每日上限", "生产收获"],
  天生工匠: ["主业效率提高 40%，工具损耗降低 20%", "高强度生产"],
  生命绽放: [
    "先恢复 60 生命，再每秒恢复 5 点，持续 8 秒",
    "群体治疗，冷却 35 秒",
  ],
  战吼: ["附近友方攻击提高 15%，持续 10 秒", "协作增益"],
  减速: ["移动速度暂时降低", "异常状态"],
  扑击: ["扑向正在攻击主人的敌人", "护卫反击"],
};
function skillDetail(skill, rank = p.rank) {
  const key = skill.split(" · ").find((k) => skillInfo[k]);
  if (key === "狩猎之王")
    return [
      "连续攻击同一目标，最高增伤 " + [25, 30, 35, 42, 50][rank - 1] + "%",
      skillInfo[key][1],
    ];
  return skillInfo[key] || [p.main + "作业时提高本职效率", "适用于" + p.main];
}
const traitEffects = {
  先天牛马圣体: {
    grade: "金",
    work: 30,
    threshold: 60,
    effect: "工作 +30% · 耗粮 +20%",
  },
  天生战狂: { grade: "金", attack: 45, effect: "攻击 +45% · 战备消耗 +20%" },
  手脚麻利: { grade: "白", effect: "移速 +15%" },
  永动机: { grade: "金", effect: "耗粮 -30% · 可上夜班" },
  大力士: { grade: "蓝", carry: 25, effect: "载量 +25%" },
  节俭: { grade: "绿", effect: "耗粮 -12%" },
  大胃王: { grade: "白", work: 15, effect: "工作 +15% · 耗粮 +40%" },
};
function abilities() {
  const combat = isGuard(p);
  const hauling = !combat && p.main === "搬运";
  const metricName = combat ? "攻击" : hauling ? "搬运载量" : "作业效率";
  const traitStat = combat ? "attack" : hauling ? "carry" : "work";
  const base = combat
    ? { hound: 24, beefalo: 12, firehound: 18, bee: 3 }[p.art] || 12
    : hauling
      ? 40
      : 100;
  const sources = [
    [
      "等级",
      combat
        ? p.level - 1
        : hauling
          ? p.level >= 7
            ? 25
            : 0
          : 2 * (p.level - 1),
    ],
    ["训练", p.training * (combat ? 4 : hauling ? 5 : 3)],
    ["工具", !combat && !hauling && p.tool === "工匠齿轮" ? 8 : 0],
    [
      "铭印",
      (combat ? [0, 50, 75, 100] : hauling ? [0, 10, 20, 30] : [0, 15, 30, 45])[
        p.mark
      ] || 0,
    ],
  ];
  const traits = (p.traits || [])
    .map((name) => {
      const trait = traitEffects[name];
      if (!trait) return "";
      const inactive = p.hunger < trait.threshold;
      if (!inactive && trait[traitStat]) sources.push([name, trait[traitStat]]);
      const detail = inactive
        ? "工作 +30% 需饱食 60 · 耗粮 +20%"
        : trait.effect;
      return abilityRow(
        "先天词条",
        name,
        detail,
        trait.grade +
          " · " +
          (inactive ? "待激活" : trait.threshold ? "已激活" : "常驻"),
        inactive ? "muted" : "",
      );
    })
    .join("");
  const skill = p.stage && p.skill;
  const skillName = skill && skill.split(" · ").find((k) => skillInfo[k]);
  const skillBonus =
    (skillName &&
      (combat
        ? { 利爪: 12 }
        : hauling
          ? { 强力运输: 30 }
          : { 熟能生巧: 10, 天生工匠: 40, 掌火: 15 })[skillName]) ||
    0;
  const add = sources
    .filter(([key]) => !combat || key === "等级" || key === "训练")
    .reduce((sum, [, n]) => sum + n, 0);
  const gear = combat
    ? sources[3][1] +
      (S.mode === "休整"
        ? 0
        : S.mode === "加强"
          ? 20
          : S.mode === "全面动员"
            ? 35
            : 10)
    : 0;
  const raw =
    base * (1 + add / 100) * (1 + gear / 100) * (1 + skillBonus / 100);
  const total = hauling ? Math.ceil(raw) : Number(raw.toFixed(2));
  const unit = combat ? "" : hauling ? " 件" : "%";
  const breakdown = sources
    .filter(([, n]) => n)
    .map(([name, n]) => name + " +" + n + "%");
  if (combat && gear > sources[3][1])
    breakdown.push("战备 +" + (gear - sources[3][1]) + "%");
  if (skillBonus) breakdown.push("觉醒 +" + skillBonus + "%");
  const role = combat
    ? p.career
    : p.main +
      (p.stage ? " III" : " I") +
      (p.extra ? " / " + p.extra + " I" : "");
  return `<div class="ability-sheet">
    <div class="ability-head">${art(icons[p.main] || "paw")}
      <div><small>${metricName} · 常态试算</small><strong>${total}${unit}</strong>
      <b>+${Number((total - base).toFixed(2))}${unit}</b></div>
      <button class="explain" ${attr(update(() => (v.sources = !v.sources)))}>${v.sources ? "收起" : "明细"}</button>
    </div>
    ${v.sources ? note("基础 " + base + unit + " · " + breakdown.join(" · ") + "。临时效果不计入，数值仅供预览。") : ""}
    ${abilityRow("职业技能", role, p.special ? "专长 · " + p.special : "", "训练 " + p.training + "/4")}
    ${traits}
    ${skill ? abilityRow("觉醒技能", skill, skillDetail(skill)[0], p.rank + " 阶 ›", "skill", "G09") : abilityRow("觉醒技能", "成年后解锁", "", "", "muted")}
    ${group(btn("对比", "G08", "compare"), skill ? btn("培养技能", "G05", "star") : btn("查看成长", "G01", "star"), btn("看组合", "F04", "book"))}
  </div>`;
}
function abilityRow(
  type,
  title,
  description,
  badge,
  style = "",
  action = null,
) {
  const tag = action ? "button" : "div";
  return `<${tag} class="ability-line ${style}" ${action ? attr(action) : ""}><small>${type}</small>
 <div><strong>${html(title)}</strong><span>${html(description)}</span></div><b>${badge}</b></${tag}>`;
}

function equipment() {
  v.slot ??= "工具";
  const key = v.slot === "护符" ? "charm" : "tool";
  const items =
    key === "tool" ? ["工匠齿轮", "行旅绑带"] : ["黄铜铃铛", "暗影勋章"];
  function swap(next) {
    const old = p[key];
    const desc = (name) => (name ? name + " · " + gearInfo[name][1] : "空位");
    confirmDo(
      next ? "更换装备" : "卸下装备",
      pair("当前", desc(old)) +
        pair("更换后", desc(next)) +
        note("原装备归还背包。"),
      () => {
        if (old) S.inventory.push(old);
        const i = S.inventory.indexOf(next);
        if (i >= 0) S.inventory.splice(i, 1);
        p[key] = next;
        v.change = desc(old) + " → " + desc(next);
        done(next ? "已装备" : "已卸下");
      },
    );
  }
  return (
    pick(v, "slot", ["工具", "护符", "维护"]) +
    (v.slot === "维护"
      ? note("需木头 2、石头 1、燧石 1。缺料时仍保留基础能力。") +
        btn("查补给箱", "D01")
      : items
          .map((item) =>
            row(
              item,
              () => swap(item),
              gearInfo[item][1],
              gearInfo[item][0],
              p[key] === item,
              p[key] === item ? "已装备 · " + gearInfo[item][1] : "",
            ),
          )
          .join("") +
        group(
          p[key] ? btn("卸下", () => swap(null)) : "",
          btn("制作装备", "J04"),
          btn("铭印", () => go("G04", { tab: "铭印" })),
        )) +
    (v.change ? note(v.change) : "")
  );
}
function showProfile(defaultTab) {
  const tab = v.pageTab || defaultTab;
  const switchPet = (delta) => {
    delete v.change;
    delete v.sources;
    delete v.pose;
    pickPet(p.id + delta);
  };
  v.onArrow = switchPet;
  const pose = v.pose || "待机";
  const portrait =
    p.id < 8 && pose !== "待机"
      ? p.art + (pose === "休息" ? "-sleep" : "-effort")
      : p.art;
  const groupTabs = tabs(profileTabs, tab, (t) => {
    v.pageTab = t;
    delete v.sources;
    render();
  });
  const card = `<section class="folio"><div class="folio-top">
 ${btn("‹ 上一只", () => switchPet(-1))}
 <div><h2>${html(p.name)}　<small>Lv.${p.level}</small></h2>${p.species} · ${["安静", "独立", "谨慎", "活泼"][p.id % 4]} · ${["beefalo", "bunnyman", "otter"].includes(p.art) ? "稀有" : "普通"}</div>
 ${btn("下一只 ›", () => switchPet(1))}</div>
 <div class="folio-identity">
 <button class="folio-art" title="点击切换姿势" ${attr(
   update(() => {
     v.pose = { 待机: "工作", 工作: "休息", 休息: "待机" }[pose];
   }),
 )}>${art(portrait)}</button>
 <div>${metric("生命", p.hp, p.max, "#df7760") + metric("饱食", p.hunger, 100, "#daa857") + metric("理智", p.sanity, 100) + metric("信赖", p.trust, 100)}</div></div>
 <div class="folio-tabs">${groupTabs}</div>`;
  let body;
  if (tab === "概况") {
    body =
      note(p.status + " · " + place(p), icons[p.duty] || "paw") +
      pair("职业", p.career) +
      metric("经验", p.level >= 10 ? 100 : 60, 100) +
      `<small>${nextBenefit()}</small>` +
      group(
        big("成长", "G01", "star"),
        btn("喂食", "A04"),
        btn("互动", "E06"),
        btn("改名", () => go("D02", { type: "pet" })),
        btn("伙伴指令", "A03"),
      );
  } else if (tab === "能力") {
    body = abilities();
  } else if (tab === "装备") body = equipment();
  else
    body =
      lines(...p.notes.slice(0, 4).map(html)) +
      group(btn("关系与履历", "E07"), btn("今日贡献", "F02"));
  return card + `<div class="folio-content">${body}</div></section>`;
}
function nextBenefit() {
  if (p.level >= 10) return "已达满级，可选择专长";
  return (
    "再获 40 经验升至 " +
    (p.level + 1) +
    " 级 · " +
    ({
      2: "开放成年与选职",
      3: "解锁二级铭印",
      4: "解锁技能强化",
      6: "开放特殊进化与重铸",
      9: "可选择满级专长",
    }[p.level] || (p.main === "护卫" ? "基础攻击成长 +1%" : "工作效率 +2%"))
  );
}
function resultCard(title, desc, more = "G01") {
  popup(
    title,
    `<div class="growth-result">${art(p.art, "illustration")}${desc}</div>` +
      group(
        big("查看成长", () => go(more)),
        btn("稍后", () => dlg.close()),
      ),
  );
}
function advanceLevel() {
  if (p.level === 10) return toast("已满级");
  const old = p.level++;
  render();
  resultCard(
    html(p.name) + " 升级了",
    pair("等级", old + " → " + p.level) +
      note(
        p.level === 7
          ? "可以进行特殊进化了"
          : p.main === "护卫"
            ? "基础攻击成长 +1%"
            : "工作效率 +2%",
      ),
    p.level === 7 ? "G03" : "G01",
  );
}
Object.assign(pages, {
  C01: () =>
    split(
      hero(
        v.caught ? "捕获成功 · " + html(p.name) : "野外相遇",
        v.caught ? p.art : v.catch || "pigman",
        v.caught ? "新伙伴已存入专属球" : "消耗 5 点理智，虚弱时更容易捕捉",
      ),
      v.caught
        ? pane(
            "首次捕获",
            lines(p.main + " I", p.traits.join("、")) +
              group(
                big("查看伙伴", "C03"),
                btn("放出", "C02"),
                btn(
                  "继续捕捉",
                  update(() => (v.caught = false)),
                ),
              ),
          )
        : pane(
            "选择目标",
            tabs(
              ["野生猪人", "野生猎犬"],
              v.catch === "hound" ? 1 : 0,
              (_, i) => {
                v.catch = i ? "hound" : "pigman";
                render();
              },
            ) +
              group(
                big("投掷暗影球", capture, "sphere"),
                debugBtn(
                  "模拟未命中",
                  update(() => (v.miss = true)),
                ),
                btn("查看配方", "J04"),
              ) +
              (v.miss
                ? row(
                    "捡回空球",
                    update(() => (v.miss = false), "空球已收回"),
                    "未命中，球落在地上",
                    "sphere",
                  )
                : ""),
          ),
    ),
  C02: () =>
    split(
      pane(
        "随身球袋 · 九格",
        grid(
          S.pets
            .slice(v.start || 0, (v.start || 0) + 9)
            .map((a) =>
              btn(
                html(a.name),
                () => pickPet(a.id),
                a.art,
                a.dead ? "倒下" : a.inBall ? "球内" : "外出",
                a === p ? "active" : "",
              ),
            )
            .join(""),
          3,
        ) +
          group(
            btn("空球", "C01", "sphere", "投掷捕捉"),
            btn(
              "换一页",
              update(
                () =>
                  (v.start =
                    (v.start || 0) + 9 >= S.pets.length
                      ? 0
                      : (v.start || 0) + 9),
              ),
              "",
              "",
              "",
              S.pets.length < 10 ? "只有一页" : "",
            ),
            btn("补绑", "C08"),
            btn("安置条件", "C09"),
          ),
      ),
      who() +
        group(
          big(
            p.dead ? "查看复活" : p.inBall ? "放出" : "召回",
            releasePet,
            "sphere_full",
            "",
            p.cooldown ? "冷却 " + p.cooldown + " 秒" : "",
          ),
          btn("查看手册", "C03"),
          btn("追踪", "E04"),
          btn("收藏箱", "H06"),
        ) +
        (p.cooldown
          ? debugBtn(
              "快进冷却",
              update(() => (p.cooldown = 0)),
            )
          : ""),
    ),
  C03: () => showProfile("概况"),
  C04: () => showProfile("能力"),
  C05: () => showProfile("装备"),
  C06: () =>
    split(
      who() +
        pair("货物", p.cargo + " 件") +
        pair("驮包", p.bag.length + " 格"),
      pane(
        "召回前处理货物",
        row(
          "先卸到背包",
          update(() => {
            S.inventory.push(...p.bag.splice(0));
            p.cargo = 0;
          }, "已卸货"),
          "能带走的先带走",
          "cargo",
        ) +
          row(
            "交到附近箱子",
            () => go("D01", { unload: true }),
            "选择可用仓库",
            "storage",
          ) +
          row(
            "落地并收纳",
            () =>
              confirmDo("确认落货？", "剩余物品将留在脚边。", () =>
                takeBack(true),
              ),
            "物品不会跟进球内",
            "sphere",
          ),
      ) +
        group(
          btn("取消", back),
          big(
            "收纳",
            () => takeBack(false),
            "",
            "",
            p.inBall ? "已经在球内" : p.bag.length || p.cargo ? "还有货物" : "",
          ),
          p.cooldown
            ? debugBtn(
                "快进 " + p.cooldown + " 秒",
                update(() => (p.cooldown = 0)),
              )
            : "",
        ),
    ),
  C07: () =>
    split(
      who() +
        pair("工作货物", p.cargo + " 件") +
        group(btn("查看路线", "B06"), btn("卸货", "C06")),
      manageBag(),
    ),
  C08: () =>
    pane(
      "给 " + html(p.name) + " 补绑",
      note("原球失效，保留名字、等级和词条。", "sphere") +
        group(
          btn("取消", back),
          btn("打开球袋", "C02"),
          big("确认用空球", () => {
            p.inBall = true;
            p.status = "球内";
            done("已补绑，原球失效", "C02");
          }),
        ),
    ),
  C09: () =>
    split(
      who(),
      pane(
        "安置与洞穴迁移",
        lines(
          "当前同层伙伴 " + crew().length + " / " + S.config[2],
          "普通伙伴首次放出无需维护包",
          "跨分片前请先召回外出的伙伴",
        ) +
          group(
            btn("如何制作", "J04"),
            btn("逐只查看", "A02"),
            btn("先卸货", "C06"),
            btn(p.inBall ? "放出" : "召回", releasePet),
            btn(
              "结束冷却",
              update(() => (p.cooldown = 0)),
            ),
          ),
      ),
    ),
});
function grow(action, cost, fn) {
  const before = p.career,
    stage = p.stage,
    rank = p.rank,
    mark = p.mark,
    training = p.training;
  confirmDo(action, costs(cost), () =>
    spending(cost, () => {
      fn();
      const gain =
        action === "成长"
          ? pair("形态与职业", before + " → " + p.career) +
            (stage < 2 && p.stage === 2 && p.art === "pigman"
              ? note("解锁补栽记录 · 背包 4 → 6 格 · 开放永久训练")
              : note("已解锁当前路线的职业能力。"))
          : action === "强化"
            ? pair("觉醒技能", rank + " 阶 → " + p.rank + " 阶")
            : action === "提升铭印"
              ? pair("铭印", mark + " 阶 → " + p.mark + " 阶")
              : action === "重训"
                ? pair("新专长", p.special)
                : pair("永久训练", training + " → " + p.training) +
                  note(p.main === "护卫" ? "攻击成长 +4%" : "主职效率 +3%");
      done(action + "成功", "G01");
      resultCard(html(p.name) + " · " + action + "成功", gain);
    }),
  );
}
const abilitySets = [
  ["利爪", "好战", "连击", "狂暴", "狩猎之王"],
  ["熟能生巧", "精打细算", "连续作业", "丰收体质", "天生工匠"],
];
const rolls = [
  ["普通", 1, { 红宝石: 1, 噩梦燃料: 2 }, [30, 35, 22, 10, 3], 2],
  ["高级", 3, { 紫宝石: 1, 噩梦燃料: 4 }, [0, 35, 40, 20, 5], 5],
  ["定向", 6, { 彩虹宝石: 1, 紫宝石: 2, 噩梦燃料: 8 }, [0, 0, 55, 35, 10], 8],
];
function roll() {
  if (p.level < 7 && !p.candidates) return toast("需要 7 级才能重铸。");
  if (S.roll === 2 && p.level < 10 && !p.candidates)
    return toast("定向重铸需 10 级");
  const [name, progress, cost, weights, rate] = rolls[S.roll || 0];
  if (p.candidates) return go("G07");
  confirmDo(
    name + "重铸",
    costs(cost) + note("付费后保留或替换，费用均不退还。"),
    () =>
      spending(cost, () => {
        let gold = false;
        const skills = abilitySets[+(p.main !== "护卫")];
        const names = ["白", "绿", "蓝", "紫", "金"];
        p.candidates = Array.from(
          { length: name === "普通" ? 1 : 3 },
          (_, i) => {
            let rand = Math.random() * 100;
            const grade =
              p.pity >= 30 && !i
                ? 4
                : weights.findIndex((w) => (rand -= w) < 0);
            if (grade === 4) gold = true;
            return (
              names[grade] +
              " · " +
              skills[(grade + i) % 5] +
              (Math.random() * 100 < rate ? " · 变异" : "")
            );
          },
        );
        p.pity = gold ? 0 : Math.min(30, p.pity + progress);
        go("G07");
      }),
  );
}
function chooseSkill(skill) {
  if (skill) p.skill = skill;
  p.candidates = null;
  done(skill ? "技能已替换" : "已保留原技能", "G05");
}
function progression() {
  return (
    who() +
    pair("阶段", ["幼年", "成年", "特殊进化"][p.stage]) +
    pair("永久训练", p.training + " / 4")
  );
}
Object.assign(pages, {
  G01: () =>
    split(
      progression() +
        group(
          debugBtn("演示升级", advanceLevel),
          debugBtn("旧档选职", () => go("G02")),
        ),
      pane(
        "成长路线",
        metric("经验", p.level === 10 ? 100 : 60, 100) +
          grid(
            [
              ["查看进化", "G03"],
              ["训练", "G04"],
              ["铭印", "G04"],
              ["满级专长", "G04"],
              ["觉醒技能", "G05"],
              ["职业路线", "G02"],
              ["装备", "C05"],
              ["信赖与合作", "E07"],
              ["对比", "G08"],
            ]
              .map(([n, id]) => btn(n, () => go(id, { tab: n })))
              .join(""),
          ),
      ),
    ),
  G02: () => {
    const list = {
      beefalo: ["运输", "守护"],
      firehound: ["烹饪", "强攻"],
      bee: ["采蜜", "支援"],
    }[p.art] || [p.main];
    return split(
      progression() + debugBtn("试试大壮的双路线", petGo(1, "G02")),
      pane(
        "成年与转职",
        list
          .map((a) =>
            row(
              a,
              update(() => (v.path = a)),
              a === "运输"
                ? "九格驮包 · 大宗交货"
                : a === "守护"
                  ? "补给格 · 拦截保护"
                  : "本职路线",
              "star",
              a === (v.path || list[0]),
            ),
          )
          .join("") + note("仅一条路线生效。原训练与铭印封存，重选时恢复。"),
      ) +
        group(
          btn("比较路线", "G08"),
          btn("卸货", "C06"),
          big("核对材料", () => go("G03", { path: v.path || list[0] })),
        ),
    );
  },
  G03: () => {
    const cost =
      p.stage === 0
        ? { 木头: 6, 草: 4, 燧石: 2 }
        : { 木板: 2, 金块: 2, 燧石: 4 };
    const next =
      v.path ||
      [
        "成年" + p.main,
        p.art === "pigman" ? "林场领班" : "进化" + p.main,
        "已进化",
      ][p.stage];
    const miss = Object.keys(cost).some((k) => S.stock[k] < cost[k]);
    return split(
      progression(),
      pane(
        "下一阶段 · " + next,
        costs(cost) +
          note(
            p.stage === 1 && p.art === "pigman"
              ? "林场领班 · 记录缺种位置，背包 4 → 6 格，开放永久训练"
              : "进化解锁新动作与专属能力。",
          ),
      ) +
        group(
          btn("取消", back),
          btn("材料来源", "D01"),
          debugBtn(
            "模拟补齐材料",
            update(() => {
              for (const k in cost) S.stock[k] += cost[k];
            }),
          ),
          big(
            "确认成长",
            () =>
              grow("成长", cost, () => {
                p.stage = v.path
                  ? Math.max(1, p.stage)
                  : Math.min(2, p.stage + 1);
                p.career = next;
              }),
            "",
            "",
            p.stage === 2 && !v.path
              ? "已进化"
              : p.level < (p.stage === 0 ? 3 : 7)
                ? "等级不足，请先升级"
                : miss
                  ? "材料不足"
                  : "",
          ),
        ),
    );
  },
  G04: () =>
    split(
      progression(),
      pane(
        "本职成长",
        pick(v, "tab", ["训练", "铭印", "满级专长"]) +
          (v.tab === "满级专长"
            ? group(
                ...["赶工", "养林"].map((a) =>
                  btn(
                    a,
                    () => grow("重训", {}, () => (p.special = a)),
                    "star",
                    p.special === a ? "已选" : "选择专长",
                    "",
                    p.level < 10 ? "10级开放" : "",
                  ),
                ),
              )
            : v.tab === "铭印"
              ? pair("铭印阶数", p.mark) +
                big(
                  "提升铭印",
                  () => grow("提升铭印", { 木板: 2, 燧石: 4 }, () => p.mark++),
                  "work_gear",
                  "计时工作效率与载量",
                  p.mark >= 3
                    ? "已达到顶阶"
                    : p.level < (p.mark === 1 ? 4 : 7)
                      ? "等级不足"
                      : "",
                )
              : costs({ 木头: 4, 石头: 2 }) +
                big(
                  "永久训练",
                  () =>
                    grow("永久训练", { 木头: 4, 石头: 2 }, () => p.training++),
                  "work_gear",
                  "本职属性永久提高",
                  p.stage < 2
                    ? "请先特殊进化"
                    : p.training >= 4
                      ? "训练已满"
                      : p.level < 7 + p.training
                        ? "下一等级开放"
                        : "",
                )),
      ) + btn("查补给箱", "D01"),
    ),
  G05: () =>
    split(
      progression(),
      pane(
        "随机觉醒槽 1/1",
        row(p.skill + " · " + p.rank + " 阶", "G09", "看家族与效果", "star") +
          group(
            debugBtn(
              "演示初次觉醒",
              update(() => {
                p.skill =
                  abilitySets[+(p.main !== "护卫")][
                    Math.floor(Math.random() * 5)
                  ];
              }, "觉醒成功"),
            ),
            btn("保底 " + p.pity + "/30", "G10"),
            btn("查看试算", "G08"),
          ),
      ) +
        group(
          big(
            "确认强化",
            () => grow("强化", { 金块: 3 }, () => p.rank++),
            "gear",
            "金块 ×3",
            p.rank >= 5 ? "已满阶" : p.level < 5 ? "5级开放" : "",
          ),
          btn(
            "宝石重铸",
            "G06",
            "ancient",
            "",
            "",
            p.level < 7 ? "7级开放" : "",
          ),
        ),
    ),
  G06: () => {
    const idx = S.roll || 0;
    return split(
      progression() +
        debugBtn("用满级黑牙试验", petGo(5, "G06")) +
        pair("保底进度", p.pity + "/30"),
      pane(
        "原技能 · " + p.skill,
        rolls
          .map(([n, c, cost], i) =>
            row(
              n + "重铸",
              set("roll", i),
              Object.entries(cost)
                .map(([k, a]) => k + " ×" + a)
                .join("  "),
              "ancient",
              idx === i,
              i === 2 && p.level < 10 ? "10级开放" : "",
            ),
          )
          .join(""),
      ) +
        group(
          btn("定向与概率", "G10"),
          btn("查物资", "D01"),
          big(p.candidates ? "继续选择" : "确认重铸", roll),
        ),
    );
  },
  G07: () => {
    const options =
      p.candidates ||
      (p.main === "护卫"
        ? ["蓝 · 连击", "金 · 狩猎之王", "紫 · 致命一击"]
        : ["蓝 · 连续作业", "金 · 天生工匠", "紫 · 丰收体质"]);
    const selected = options.includes(v.selected) ? v.selected : options[0];
    const compare = (label, name) =>
      pane(label, `<h2>${name}</h2>` + lines(...skillDetail(name)));
    return (
      group(
        `<h2>${html(p.name)} · ${p.candidates ? "重铸完成" : "预览候选"}</h2>`,
        btn(
          S.quickReveal ? "快速模式 · 开" : "跳过动画",
          set("quickReveal", !S.quickReveal),
        ),
      ) +
      `<div class="roll-cards ${S.quickReveal || v.selected ? "" : "roll-reveal"}">${options
        .map((a) =>
          btn(
            a,
            update(() => (v.selected = a)),
            "star",
            skillDetail(a)[1],
            "roll-card grade-" + a[0] + (a === selected ? " active" : ""),
          ),
        )
        .join("")}</div>` +
      '<div class="skill-compare">' +
      compare("当前技能 · " + p.rank + " 阶", p.skill) +
      compare("候选技能 · " + p.rank + " 阶", selected) +
      "</div>" +
      group(
        btn("保留原技能", () => chooseSkill()),
        btn("查看详情", () => go("G09", { skill: selected })),
        big(
          "确认替换",
          () => chooseSkill(selected),
          "",
          "",
          p.candidates ? "" : "请先付费重铸",
        ),
        `<small>保底 ${p.pity}/30 · 保留强化等级</small>`,
      )
    );
  },
  G08: () => {
    const a = v.a || p,
      b = v.b || S.pets[(p.id + 1) % 8];
    const compare = (x) =>
      pane(
        html(x.name) + "  Lv." + (x.level || x.lv),
        art(x.art, "illustration") +
          lines(
            "主职 " + (x.career || "未选"),
            "生命 " + x.hp,
            "专长 " + (x.special || "未选"),
            v.tab === "实绩"
              ? "过去三日交货 " + x.hp + " 件"
              : "同等级、同装备、满补给",
          ),
      );
    return (
      group(
        pick(v, "tab", ["标准条件", "实绩"]),
        btn("取消固定", back),
        btn(
          "下一只",
          update(() => (v.b = S.pets[((b.id ?? 0) + 1) % 8])),
        ),
        btn("路线预览", "G02"),
      ) + grid(compare(a) + compare(b))
    );
  },
  G09: () => {
    const key = v.skill || p.skill,
      detail = skillDetail(key);
    const skillRow = key.includes("生命绽放")
      ? lines(
          "半径 5 格 · 最多 5 名友方 · 消耗蜂蜜 2",
          "至少两名友方的生命低于 60% 时自动释放",
        )
      : key.includes("狂暴")
        ? lines("作用对象：自身", "自动触发 · 战斗中周期性生效")
        : lines("适用职业 · " + p.career);
    return split(
      who(),
      pane(
        key,
        lines(...detail) +
          skillRow +
          pair("强化", p.rank + " / 5") +
          (key.includes("变异")
            ? note("技能已变异，替换原版本，仅占一个觉醒槽。")
            : ""),
      ) +
        group(
          btn("查看来源", "C04"),
          btn("查看概率", "G10"),
          btn("培养技能", "G05"),
        ),
    );
  },
  G10: () =>
    pane(
      "觉醒概率与保底",
      tabs(
        rolls.map((r) => r[0]),
        S.roll || 0,
        (_, i) => {
          S.roll = i;
          render();
        },
      ) +
        lines(
          "白 / 绿 / 蓝 / 紫 / 金",
          rolls[S.roll || 0][3].join("%   /   ") + "%",
          "独立变异 " + rolls[S.roll || 0][4] + "%",
          "累计 30 后下一次必有传奇，当前 " + p.pity,
        ) +
        pick(
          S,
          "direction",
          p.main === "护卫" ? ["强攻", "生存", "协作"] : ["通用作业", "主职业"],
        ) +
        group(
          btn("看技能", "G09"),
          debugBtn(
            "演示保底",
            update(() => (p.pity = 30)),
          ),
          big("核对消耗", "G06"),
        ),
    ),
});
