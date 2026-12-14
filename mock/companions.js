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
    ...S.pets[0],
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
const profileMenu = [
  ["能力", "C04"],
  ["词条", "C04"],
  ["装备", "C05"],
  ["维护", "C05"],
  ["关系", "E07"],
  ["履历", "E07"],
  ["成长", "G01"],
  ["铭印", "G04"],
];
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
            lines(p.main + " I", "手脚麻利 · 移速提升") +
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
                btn(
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
          ? btn(
              "快进冷却",
              update(() => (p.cooldown = 0)),
            )
          : ""),
    ),
  C03: () =>
    split(
      group(
        btn("‹ 上一只", () => pickPet(p.id - 1)),
        btn("下一只 ›", () => pickPet(p.id + 1)),
      ) +
        who() +
        tabs(["待机", "工作", "进食", "战斗"], v.show || "待机", (val, i) => {
          v.show = val;
          v.pose = [null, "effort", "sleep", "effort"][i];
          render();
        }) +
        metric("信赖", p.trust, 100) +
        group(
          btn("喂食", "A04"),
          btn("互动", "E06"),
          btn("改名", () => go("D02", { type: "pet" })),
        ),
      pane(
        "伙伴手册",
        grid(
          profileMenu
            .map(([t, id]) => btn(t, () => go(id, { tab: t, slot: t })))
            .join(""),
          3,
        ) +
          pair("性格", ["安静", "独立", "谨慎", "活泼"][p.id % 4]) +
          pair("主职", p.main + " III") +
          pair("当前", p.status),
      ) +
        group(
          btn("随行与驻守", "J03"),
          big("安排工作", beginWork()),
          btn("驮包", "C07"),
          btn("收纳", "C06"),
        ),
    ),
  C04: () =>
    split(
      who() + pair("最高熟练", p.main + " · 3天"),
      pane(
        "四个先天词条位",
        grid(
          [
            [
              "先天牛马圣体",
              "金",
              p.hunger >= 60 ? "饱食充足，工作加速" : "未激活，饱食低于 60",
            ],
            ["手脚麻利", "白", "移动更快，常驻"],
            ["工位焊死", "白", "离岗过远时失效"],
            ["空位", "无", "没有获得词条"],
          ]
            .map(([n, t, d], i) =>
              btn(
                n,
                update(() => (v.trait = d)),
                "star",
                t,
              ),
            )
            .join(""),
        ) + note(v.trait || "点选词条查看条件与实际收益"),
      ) + group(btn("看觉醒", "G05"), btn("看组合", "F04"), btn("对比", "G08")),
    ),
  C05: () => {
    const key = v.slot === "护符" ? "charm" : "tool",
      options =
        key === "tool" ? ["工匠齿轮", "行旅绑带"] : ["黄铜铃铛", "暗影勋章"];
    return split(
      who() + pair("工具", p.tool || "空") + pair("护符", p.charm || "空"),
      pane(
        "替换或卸下",
        pick(v, "slot", ["工具", "护符", "维护"]) +
          (v.slot === "维护"
            ? note(
                "需要木头 2、石头 1、燧石 1。维护材料不足时仍保留基础能力。",
              ) + btn("查补给箱", "D01")
            : options
                .map((o, i) =>
                  row(
                    o,
                    () =>
                      confirmDo(
                        "更换装备",
                        "原装备退回背包。新装备 " + o,
                        () => {
                          p[key] = o;
                          done("已装备", "C05");
                        },
                      ),
                    {
                      工匠齿轮: "工作 +8%",
                      行旅绑带: "移动 +10%",
                      黄铜铃铛: "额外信赖 +2",
                      暗影勋章: "理智损耗 -15%",
                    }[o],
                    key === "tool"
                      ? ["work_gear", "travel_gear"][i]
                      : ["copper_bell", "shadow_medal"][i],
                    p[key] === o,
                  ),
                )
                .join("") +
              btn(
                "卸下",
                update(() => (p[key] = null)),
              )),
      ) + group(btn("制作装备", "J04"), btn("看维护费", "G04")),
    );
  },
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
            ? btn(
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
  confirmDo(action, costs(cost), () =>
    spending(cost, () => {
      fn();
      done(action + "成功", "G01");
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
  if (p.level < 7 && !p.candidates) return toast("需要 7 级，成长页可演示升级");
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
          btn(
            "演示升级",
            update(() => (p.level = Math.min(10, p.level + 1))),
          ),
          btn("旧档选职", "G02"),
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
      progression() + btn("试试大壮的双路线", petGo(1, "G02")),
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
        costs(cost) + note("演示配方 · 进化会解锁新动作与专属能力。"),
      ) +
        group(
          btn("取消", back),
          btn("材料来源", "D01"),
          btn(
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
            btn(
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
        btn("用满级黑牙试验", petGo(5, "G06")) +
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
    return split(
      progression() + note("当前 " + p.skill + " · 强化进度保留"),
      pane(
        p.candidates ? "本次重铸结果" : "预览候选示例",
        options
          .map((a) =>
            row(
              a,
              update(() => (v.selected = a)),
              "选择后查看对比",
              "star",
              a === v.selected,
            ),
          )
          .join("") + pair("保底", p.pity + "/30"),
      ) +
        group(
          btn("保留原技能", () => chooseSkill()),
          btn("对比", () => go("G09", { skill: v.selected })),
          big(
            "确认替换",
            () => chooseSkill(v.selected),
            "",
            "",
            "",
            v.selected ? "" : "先选一个候选",
          ),
        ),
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
  G09: () =>
    pane(
      v.skill || p.skill,
      pick(v, "tab", ["单体演变", "群体", "光环", "变异方向"]) +
        note(
          {
            单体演变: "蜂蜜治疗 · 恢复 30 / 45",
            群体: "最多三名，各恢复 35",
            光环: "5 格内至少两名生命不足 60%，先治疗 60，持续 8 秒",
            变异方向: "复苏花粉 · 牺牲部分治疗，增加净化",
          }[v.tab] || "示例 · 生命绽放，冷却 35 秒。选择标签查看效果。",
        ) +
        group(
          btn("显示作用范围", "B11"),
          btn("查看来源", "C04"),
          btn("手动指定目标", () => go("A02", { target: true })),
          btn("查看概率", "G10"),
        ),
    ),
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
          btn(
            "演示保底",
            update(() => (p.pity = 30)),
          ),
          big("核对消耗", "G06"),
        ),
    ),
});
