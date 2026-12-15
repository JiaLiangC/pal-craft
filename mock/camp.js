const fameSteps = [0, 80, 200, 380, 600];
function reputation() {
  const i = fameSteps.filter((n) => S.fame >= n).length;
  return (
    line(
      "名声 Lv." +
        i +
        " · " +
        ["初露头角", "远近闻名", "荒野名镇", "传奇营地", "永恒乐园"][i - 1],
      S.fame + "/" + (fameSteps[i] || "满级"),
    ) + meter(S.fame, fameSteps[i] || 600)
  );
}
const ownerOnly = () => (S.member ? "仅基地主人可以修改" : "");
function discover(name) {
  if (S.districts.includes(name)) return;
  S.districts.push(name);
  S.fame += 30;
  S.history.push("点亮街区 · " + name);
  bubble("★ " + name + " · 名声 +30");
}
const guide = () =>
  btn(
    "街区图鉴 " + S.districts.length + "/6",
    jumpTo("F02", { report: 2, book: 1 }),
  );
pages.B01 = () => {
  debug(
    "模拟收货箱堵塞",
    change(() => (S.boxes[0].max = S.stock.木头)),
  );
  const entries = [
    ["paw", "我的伙伴", "档案 · 成长与配招", "C01"],
    ["workpost", "一键派工", "作业 · 木箱交接", "D01"],
    ["storage", "统一仓储", "箱子 · 样品分拣", "D02"],
    ["workshop", "基地建设", "相性拼图 · 升级", "B02"],
    ["ration", "生产计划", "预设 · 换季备货", "D03"],
    ["book", "营地事务", "项目 · 来访与图鉴", "F01"],
  ];
  const dead = S.pets.findIndex((p) => !p.hp);
  const urgent =
    dead >= 0
      ? btn(
          S.pets[dead].name + " 倒下了 · 办理复活 ›",
          jumpTo("C01", { pet: dead }),
        )
      : woodBlock(1)
        ? btn(woodBlock(1) + " · 处理堵点 ›", "D02")
        : S.visitor
          ? btn(
              "★ 慕名访客「" + S.visitor + "」正在东口观望 · 立即接待 ›",
              "F01",
            )
          : btn("距入冬 5 天 · 检查储备 ›", "D03");
  return (
    grid(
      `<div class="dashboard"><div class="scene">${art("building-bed", "hut")}${art("building-terminal", "station")}${art("building-storage", "crate")}${art("fire", "bonfire")}<h2>灰松营地 Lv.${S.level} ${S.medal ? "★ 秋季奖牌" : ""}</h2></div>${reputation()}${line("驻守 " + countPlace("营地") + "/" + S.level * 4 + " · 随行 " + countPlace("随行") + " / " + followCap(), "后勤 14/" + S.level * 6)}${line("距入冬 5 天", forecast().summary)}</div>`,
      `<div class="entries">${entries.map(([img, title, sub, id]) => btn(art(img) + `<span>${title}<small>${sub}</small></span>`, id, "tile")).join("")}</div>`,
    ) +
    line(
      "今日变化　木头入库 +" + S.received + "　肉丸 +" + S.cooked,
      "已点亮街区 " + S.districts.length + "/6",
    ) +
    `<div class="urgent">当前最迫切 ${urgent}</div>` +
    row(
      btn("孵化巢", "E02"),
      btn("收藏换阵", "E03"),
      btn("补给台", "E01"),
      btn("周评与图鉴", "F02"),
      btn("营地规划", "B03"),
    ) +
    offscreenPanel()
  );
};
const countPlace = (name) =>
  S.pets.filter((p) => p.place === name && p.hp).length;
const buildings = [
  [
    "改善宠物窝",
    "building-bed",
    "温泉",
    "building-spa",
    { 木板: 4, 牛毛: 4, 绳子: 2 },
  ],
  ["温泉", "building-spa", "改善宠物窝", "building-bed", { 木板: 4, 石砖: 4 }],
  ["烹饪锅", "kindle", "冰箱", "ice", { 石头: 6, 木炭: 6 }],
  ["蜂箱", "apiary", "花田", "plant", { 木板: 2, 蜂蜜: 3 }],
];
pages.B02 = () => {
  const i = v.build || 0,
    [name, img, neighbor, icon, cost] = buildings[i],
    kitchen = i === 2,
    garden = i === 3;
  const risk = v.site === 1,
    far = v.site === 2;
  const target = garden ? "蜜蜂花园" : kitchen ? "乡村厨房" : "康复庭院",
    lit = S.districts.includes(target);
  const positive = garden
    ? "四株花与两块田 · 顺路照料"
    : kitchen
      ? "食材保鲜 · 营地香气"
      : "休养恢复 +25%";
  const need = garden
    ? "养蜂伙伴采蜜"
    : kitchen
      ? "厨师出锅"
      : "治疗蜂接待伤员";
  const relocating = name in S.placed;
  debug("熔炉旁夜间高温", set("site", 1));
  const map = `<div class="ground ${far ? "far" : ""}">
 <svg viewBox="0 0 400 260" preserveAspectRatio="none" aria-label="地面相性连线">
 ${
   far
     ? ""
     : `<path class="good" d="M60 65 L205 130"><title>${positive}</title></path>
 <path class="mystery" d="M60 210 L205 130"/>`
 }
 ${risk ? '<path class="danger" d="M345 65 L205 130"/>' : ""}</svg>
 <span>${art(icon)}${neighbor}</span><span>${art("building-smelt")}伙伴熔炉</span>
 <span>${art(kitchen ? "firehound" : "bee")}${lit ? "★" : "???"} ${need}</span>
 <span>${art(img)}${S.placed[name] === (v.site || 0) ? "已建" : "拟建"} · ${name}</span></div>`;
  return split(
    pane(
      "选择建筑",
      buildings
        .map(([n, a], j) =>
          btn(art(a) + n, set("build", j), i === j ? "active" : ""),
        )
        .join(""),
      note(relocating ? "已建成，可免费移位" : costText(cost)),
      btn("升级、专精与住宿", "B03"),
    ),
    tabs("site", [neighbor + "旁", "熔炉旁", "远处空地"]) +
      map +
      (far
        ? note("相距 6 格，超过 " + (garden ? 5 : 4) + " 格范围")
        : line("绿线 · 3.2 格", positive) +
          line(lit ? "★ " + target : "金色 ??? · 2/3", need)) +
      (risk
        ? '<p class="red">红色虚线 · 2.5 格，夜间高温扰眠，建议移至' +
          neighbor +
          "旁</p>"
        : "") +
      row(
        btn("预览安全位置", set("site", 0)),
        primary(
          relocating ? "确认移位" : "确认建造并放置",
          pay(relocating ? {} : cost, () => {
            S.placed[name] = v.site || 0;
            if (!far) discover(target);
          }),
          ownerOnly() ||
            (relocating
              ? S.placed[name] === (v.site || 0)
                ? "已在此位置"
                : ""
              : shortage(cost)),
        ),
        guide(),
      ) +
      note(
        "已点亮　" +
          S.districts.join(" · ") +
          (lit && !far ? "　" + districts[target][2] : ""),
      ),
  );
};
pages.B03 = () => {
  const forest = !v.spec,
    spec = forest ? "林业营地" : "美食工坊";
  const locked = ownerOnly(),
    cost = { 木板: 6, 石砖: 4 };
  debug(
    "切换成员身份",
    change(() => (S.member = !S.member)),
  );
  const role = btn(
    "切换为" + (S.member ? "主人" : "成员"),
    change(() => (S.member = !S.member)),
  );
  return split(
    pane(
      "灰松营地 Lv." + S.level,
      tabs("tab", ["升级与专精", "住宿与邻里", "班次与成员权限"]),
      line("当前身份", S.member ? "成员" : "主人"),
      role,
      note("主专精 · " + (S.specialty || "未启用")),
      btn("查看经营项目", "F01"),
    ),
    v.tab === 1
      ? pane(
          "住宿与邻里",
          row(avatar(S.pets[0]), avatar(S.pets[11])),
          note(
            S.swapped
              ? "已换至西侧空窝 · 相距 5 格"
              : "宿敌 · 猪人与蜘蛛战士窝距 1.5 格（≤2 格），同寝低吼，建议换窝",
          ),
          primary(
            S.swapped ? "恢复原窝" : "一键互换空窝",
            change(() => (S.swapped = !S.swapped)),
            locked,
          ),
        )
      : v.tab === 2
        ? pane(
            "班次与成员权限",
            note("成员可查看排班。主人管理共用仓、建设、项目与专精。"),
            line("小蛛 · 夜行", S.night ? "夜班" : "日班"),
            btn(
              "切换昼夜轮休",
              change(() => (S.night = !S.night)),
              "",
              locked,
            ),
          )
        : pane(
            "升级与专精",
            line("驻守上限", S.level * 4 + " 只"),
            line("随行上限", followCap() + " 只 · Lv.1～5：1/1/2/2/3"),
            S.level < 5
              ? line(
                  "升级后容量",
                  "驻守 " +
                    (S.level + 1) * 4 +
                    " 只 · 随行 " +
                    followCap(S.level + 1) +
                    " 只",
                ) +
                  note(costText(cost)) +
                  btn(
                    "升级至 Lv." + (S.level + 1),
                    pay(cost, () => S.level++),
                    "",
                    locked || shortage(cost),
                  )
              : note(
                  "满级 · 副专精开放 · 3 宠经典铁三角：1 坦 + 1 攻 + 1 辅/控",
                ),
            tabs("spec", ["林业营地", "美食工坊"]),
            note(
              forest
                ? "验收大型林场后开放 · 自动轮伐与错峰补栽"
                : "已完成多种招牌餐 · 自动轮换菜谱，营地香气 100%",
            ),
            note("保留建筑与在途货物，旧计划暂停。"),
            primary(
              "确认启用主专精",
              change(() => {
                if (S.secondary === spec) S.secondary = S.specialty;
                S.specialty = spec;
              }),
              locked || (forest && !S.project ? "先验收大型林场" : ""),
            ),
            S.level === 5
              ? row(
                  "副专精 · " + (S.secondary || "未启用"),
                  btn(
                    "确认启用副专精",
                    change(() => (S.secondary = spec)),
                    "",
                    locked ||
                      (!S.specialty
                        ? "请先选择主专精"
                        : spec === S.specialty
                          ? "不能与主专精重复"
                          : forest && !S.project
                            ? "先验收大型林场"
                            : ""),
                  ),
                )
              : "",
          ),
  );
};
