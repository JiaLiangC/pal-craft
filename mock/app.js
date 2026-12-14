"use strict";
const $ = (id) => document.getElementById(id),
  dlg = $("overlay"),
  pages = {},
  ids = Object.keys(prototypes);
const icons = {
  伐木: "chop",
  搬运: "haul",
  采集: "gather",
  播种: "plant",
  收割: "harvest",
  采蜜: "apiary",
  护卫: "guard",
  烹饪: "kindle",
  照料: "tend",
  自动工作: "gear",
  浇水: "water",
};
function initial() {
  const roster = [
    [
      "阿福",
      "猪人",
      "pigman",
      5,
      182,
      220,
      21,
      "伐木",
      "搬运",
      "北部林场",
      "饥饿待工",
    ],
    [
      "大壮",
      "皮弗娄牛",
      "beefalo",
      8,
      420,
      450,
      80,
      "搬运",
      "",
      "北部林场",
      "搬运木头",
    ],
    [
      "小白",
      "兔人",
      "bunnyman",
      3,
      210,
      250,
      70,
      "收割",
      "照料",
      "东田",
      "正在休息",
    ],
    [
      "小焰",
      "火猎犬",
      "firehound",
      6,
      128,
      150,
      64,
      "烹饪",
      "",
      "基地附近",
      "正在生火",
    ],
    ["小蜜", "蜜蜂", "bee", 7, 50, 50, 90, "采蜜", "", "东田", "采蜜中"],
    [
      "黑牙",
      "猎犬",
      "hound",
      10,
      125,
      150,
      76,
      "护卫",
      "",
      "基地附近",
      "巡逻中",
    ],
    [
      "豆苗",
      "草蜥蜴",
      "grassgekko",
      4,
      137,
      150,
      82,
      "播种",
      "浇水",
      "东田",
      "正在播种",
    ],
    [
      "小灰",
      "浣猫",
      "catcoon",
      2,
      140,
      150,
      81,
      "采集",
      "",
      "基地附近",
      "正在休息",
    ],
  ];
  return {
    day: 35,
    level: 3,
    me: 0,
    area: 0,
    box: 0,
    owner: true,
    food: [3, 8, 3],
    stock: {
      树枝: 4,
      木头: 62,
      石头: 18,
      金块: 9,
      燧石: 2,
      木板: 5,
      蜘蛛丝: 1,
      噩梦燃料: 16,
      紫宝石: 3,
      彩虹宝石: 2,
      红宝石: 5,
      蓝宝石: 2,
      狗牙: 9,
      草: 17,
      绳子: 5,
      蜂蜜: 6,
      蜂王浆: 2,
      浆果: 8,
      种子: 10,
    },
    pets: roster.map(
      (
        [
          name,
          species,
          art,
          level,
          hp,
          max,
          hunger,
          main,
          extra,
          place,
          status,
        ],
        id,
      ) => ({
        name,
        species,
        art,
        level,
        hp,
        max,
        hunger,
        main,
        extra,
        zone: ["北部林场", "东田"].indexOf(place),
        status,
        id,
        duty: main,
        sanity: 76,
        trust: 61,
        stage: level >= 7 ? 2 : level >= 3 ? 1 : 0,
        bag: ["木头", "药品", "草"],
        cargo: 0,
        tool: "工匠齿轮",
        charm: "黄铜铃铛",
        speciesJob: main,
        traits: [
          ["先天牛马圣体"],
          ["大力士"],
          ["手脚麻利"],
          ["永动机"],
          ["节俭"],
          ["天生战狂"],
          ["大胃王"],
          ["手脚麻利"],
        ][id],
        skill: [
          "熟能生巧",
          "强力运输",
          "丰收体质",
          "掌火",
          "扩散授粉",
          "狂暴",
          "连续作业",
          "精打细算",
        ][id],
        rank: 1,
        pity: 18,
        mark: 1,
        training: 0,
        career: main,
        notes: ["第 3 天  在北林相遇", "第 16 天  一起送回第一批货"],
        shift: id === 2 ? "夜班" : "白班",
      }),
    ),
    zones: ["北部林场", "东田", "北部林场", "南坡"].map((name, i) => ({
      name,
      tag: ["0421", "0317", "0573", "0635"][i],
      pos: ["西北 32 格", "东 7 格", "东 6 格", "南 24 格"][i],
      radius: [12, 8, 8, 5][i],
      bound: i !== 3,
      dest: i === 1 ? 2 : 0,
      store: null,
      remote: i === 0,
    })),
    boxes: [
      "一号仓库",
      "木材专用箱",
      "菜篮子",
      "北林补给仓",
      "北林中转",
      "林边龙鳞箱",
    ].map((name, i) => ({
      name,
      tag: "05" + (11 + i * 11),
      pos: [
        "东 2 格",
        "南 3 格",
        "西 4 格",
        "东 6 格",
        "距牌 2 格",
        "距牌 3 格",
      ][i],
      filter: ["全部", "木材", "食物", "补给", "全部", "木材"][i],
      field: i >= 4 ? 0 : null,
      wood: 0,
      reserve: i >= 4 ? 0 : 4,
      limit: 80,
      free: [0, 8, 3, 7, 9, 12][i],
      slots: i === 5 ? 12 : 9,
      auto: i === 3,
    })),
    products: ["肉丸", "鱼", "木头", "饲料", "石头", "战备"].map((name, i) => ({
      name,
      icon: ["food", "otter", "chop", "ration", "mine", "guard"][i],
      low: [4, 4, 40, 8, 20, 3][i],
      high: [10, 10, 80, 16, 40, 8][i],
      amount: [3, 6, 62, 6, 18, 2][i],
    })),
    job: 0,
    replant: true,
    packed: false,
    feeders: [16, 8, 0],
    marks: [],
    members: [false, true],
    mode: "常规",
    policy: ["标准劳作", "熟食待遇", "常规"],
    dnd: "正常",
    habit: "自然",
    rooms: [0, -1, 1],
    activeLog: 0,
    logs: [
      { id: 0, msg: "阿福  ·  食槽里没有肉丸", to: "A04" },
      { id: 1, msg: "大壮  ·  一号仓库已满", to: "D08" },
      { id: 5, msg: "黑牙  ·  遭猎犬攻击 ×3", to: "E04" },
      { id: 2, msg: "小白  ·  历史死亡地点", to: "E04" },
    ],
    inventory: ["木头", "石头", "种子", "浆果", "燧石", "蜂蜜", "草"],
    archive: [
      "小鹿",
      "栗子",
      "乌青",
      "阿霜",
      "米粒",
      "小雪",
      "阿木",
      "阿苇",
      "皮皮",
      "黑炭",
    ].map((name, i) => ({
      name,
      art: [
        "rabbit",
        "catcoon",
        "crow",
        "icehound",
        "mole",
        "penguin",
        "leif",
        "grassgekko",
        "pigman",
        "hound",
      ][i],
      stored: i % 3 !== 1,
      fav: i % 3 === 0,
      locked: i === 2,
      lv: 10 - i,
      hp: 45 + i * 5,
    })),
    config: [true, 20, 25, 25],
  };
}
let S = initial(),
  v = {},
  p,
  z,
  box,
  product,
  actions = [],
  stack = [],
  timer;
const html = (s) =>
  String(s)
    .replaceAll("&", "&amp;")
    .replaceAll("<", "&lt;")
    .replaceAll(">", "&gt;")
    .replaceAll('"', "&quot;");
const art = (key, cl = "") =>
  key
    ? `<img draggable="false" class="${cl}" src="art/${key === "food" ? "ration" : key}.webp" alt="">`
    : "";
function attr(fn) {
  if (typeof fn === "string") {
    const id = fn;
    fn = () => go(id);
  }
  return `data-fn="${actions.push(fn) - 1}"`;
}
function btn(t, fn, icon = "", sub = "", cl = "", why = "") {
  return `<button class="btn ${cl}" ${attr(why ? () => toast(why) : fn)} ${why ? `aria-disabled="true" title="${html(why)}"` : ""}>${art(icon)}<span>${t}${sub || why ? `<small>${why || sub}</small>` : ""}</span></button>`;
}
const big = (t, fn, icon, sub, why) => btn(t, fn, icon, sub, "primary", why);
const row = (t, fn, sub, icon, on = false, why = "") =>
  btn(t, fn, icon, sub, "row" + (on ? " active" : ""), why);
const group = (...items) => `<div class="group">${items.join("")}</div>`;
const grid = (s, n = 2) => `<div class="grid n${n}">${s}</div>`;
const pane = (title, s) =>
  `<section class="pane"><h3>${title}</h3>${s}</section>`;
const split = (a, b) =>
  `<div class="split"><aside>${a}</aside><article>${b}</article></div>`;
const note = (s, icon = "book") =>
  `<div class="note">${art(icon)}<span>${s}</span></div>`;
const metric = (name, n, max, color = "") =>
  `<div class="meter">${name}<i><em style="width:${Math.max(0, Math.min((n / max) * 100, 100))}%;background:${color || "var(--aqua)"}"></em></i><b>${n}/${max}</b></div>`;
function tabs(items, active, fn) {
  return group(
    ...items.map((a, i) =>
      btn(
        a,
        () => fn(a, i),
        "",
        "",
        a === active || i === active ? "active" : "",
      ),
    ),
  );
}
function pick(obj, key, items, after) {
  return tabs(items, obj[key], (val, i) => {
    obj[key] = val;
    after?.(val, i);
    render();
  });
}
const lines = (...l) => l.map((x) => `<div class="line">${x}</div>`).join("");
function toast(text) {
  $("toast").textContent = text;
  $("toast").classList.add("visible");
  clearTimeout(timer);
  timer = setTimeout(() => $("toast").classList.remove("visible"), 2400);
}
function update(fn, msg) {
  return () => {
    fn();
    render();
    if (msg) toast(msg);
  };
}
function log(msg, to = "C03", id = S.me) {
  S.logs.unshift({ msg: S.pets[id].name + " · " + msg, to, id });
  S.logs.length = Math.min(30, S.logs.length);
}
function done(msg, to) {
  log(msg);
  if (to) go(to);
  else render();
  toast(msg);
}
function confirmDo(title, detail, fn, label = "确认操作") {
  go("J01", { title, detail, fn, label });
}
function spending(cost, fn) {
  const miss = Object.keys(cost).find((k) => (S.stock[k] || 0) < cost[k]);
  if (miss) {
    toast("还缺 " + (cost[miss] - (S.stock[miss] || 0)) + " 份" + miss);
    return;
  }
  for (const k in cost) S.stock[k] -= cost[k];
  fn();
}
function costs(cost) {
  return Object.entries(cost)
    .map(
      ([k, n]) =>
        `<div class="line">${k}<b class="${(S.stock[k] || 0) < n ? "red" : ""}">${S.stock[k] || 0} / ${n}</b></div>`,
    )
    .join("");
}
function counter(label, value, fn, step = 1, min = 0, max = 160) {
  return `<div class="line">${label} ${group(
    btn("−", () => {
      fn(Math.max(min, value - step));
      render();
    }),
    `<b>${value}</b>`,
    btn("+", () => {
      fn(Math.min(max, value + step));
      render();
    }),
  )}</div>`;
}
function who(a = p, summary = true) {
  return (
    `<div class="who">${art(a.art + (v.pose && a.id < 8 ? "-" + v.pose : ""), "portrait")}<div><h2>${html(a.name)} <small>Lv.${a.level}</small></h2>${a.species} · ${a.career}</div></div>` +
    (summary
      ? metric("生命", a.hp, a.max, "#df7760") +
        metric("饱食", a.hunger, 100, "#daa857") +
        metric("理智", a.sanity, 100) +
        note(a.status + " · " + place(a), icons[a.duty] || "paw")
      : "")
  );
}
const place = (a) => html(S.zones[a.zone]?.name || "基地附近");
function petGo(i, id, props = {}) {
  return () => {
    S.me = i;
    go(id, props);
  };
}
// Restore the originating control after a sheet, target picker or detail page.
function currentFocus() {
  const root = $("screen"),
    active = document.activeElement;
  if (!root.contains(active)) return;
  return {
    index: [...root.querySelectorAll("button,input")].indexOf(active),
    text: active.textContent,
  };
}
function restoreFocus(saved) {
  if (!saved) return;
  const controls = [...$("screen").querySelectorAll("button,input")];
  const button =
    controls.find((b) => b.textContent === saved.text) || controls[saved.index];
  button?.focus({ preventScroll: true });
}
function go(id, opts = {}) {
  if (!pages[id]) throw Error("Unknown page " + id);
  if (v.id) {
    v.savedFocus = currentFocus();
    v.scroll = window.scrollY;
    stack.push(v);
  }
  if (id === "D08" && opts.fromReport) S.area = 0;
  v = { id, ...opts, me: S.me, area: S.area, box: S.box, job: S.job };
  render(true);
}
function back() {
  if (dlg.open) {
    dlg.close();
    return;
  }
  if (v.onBack) {
    v.onBack();
    return;
  }
  if (!stack.length) return home();
  v = stack.pop();
  for (const key of ["me", "area", "box", "job"]) S[key] = v[key];
  render(true);
  restoreFocus(v.savedFocus);
  window.scrollTo(0, v.scroll || 0);
}
function home() {
  stack = [];
  v = {};
  go("A01");
}
function render(moved = false) {
  const focus = moved ? null : currentFocus();
  if (dlg.open) dlg.close();
  if (moved) $("toast").classList.remove("visible");
  p = S.pets[S.me];
  z = S.zones[S.area];
  box = S.boxes[S.box];
  product = S.products[S.job];
  actions = [];
  debugActions = [];
  v.onBack = null;
  v.onArrow = null;
  const { id } = v,
    item = prototypes[id],
    idx = ids.indexOf(id);
  if (location.hash !== "#" + id) history.replaceState(null, "", "#" + id);
  $("frame").className = id === "A01" ? "landing" : "";
  $("frame").dataset.screen = id;
  $("screen").innerHTML = pages[id]();
  const names = {
    A01: "暗影监工台",
    A02: v.jobPick ? "谁去工作？" : "我的伙伴",
    A03: html(p.name) + "的指令",
    A04: v.fromItem ? "随身物品" : "喂食",
    A05: "更多管理",
    A06: "营地概况",
    B01: "让谁做什么？",
    B02: "选择工作范围",
    B03: "选择收货箱",
    B04: "确认改派",
    B05: "工作安排",
    B06: "工作区域",
    B07: "临时任务",
    B08: "高级分工",
    B09: "选择伙伴",
    B10: "谁来搬？",
    B11: "查看范围",
    C01: "野外捕捉",
    C02: "伙伴球袋",
    C03: html(p.name) + "的档案",
    C04: html(p.name) + "的档案",
    C05: "更换装备",
    C06: "收回球内",
    C07: "伙伴驮包",
    C08: "补绑专属球",
    C09: "放出伙伴",
    D01: "仓库物资",
    D02: "改名",
    D03: "生产计划",
    D04: "储备目标",
    D05: "基地建设",
    D06: "生产安排",
    D07: "拾取规则",
    D08: "查看来货",
    D09: "生产进度",
    E01: "战斗指令",
    E02: "战备",
    E03: "伙伴日志",
    E04: "定位伙伴",
    E05: "伙伴复活",
    E06: "互动与提醒",
    E07: "共同经历",
    E08: "战斗状态",
    E09: "营地偶遇",
    F01: "营地周报",
    F02: "伙伴贡献",
    F03: "七天账本",
    F04: "发现图鉴",
    F05: "经营事件",
    F06: v.topic || "本周表现",
    G01: "成长",
    G02: "选择职业",
    G03: "成长预览",
    G04: "本职训练",
    G05: "觉醒技能",
    G06: "技能重铸",
    G07: "重铸结果",
    G08: "伙伴对比",
    G09: "技能详情",
    G10: "重铸概率",
    H01: "查看物资",
    H02: "伙伴熔炉",
    H03: "自动补给台",
    H04: "挑选亲代",
    H05: "孵化巢",
    H06: "伙伴收藏箱",
    H07: "选择遗传词条",
    I01: "升级基地",
    I02: "排班与住所",
    I03: "成员与权限",
    I04: "生活保障",
    I05: "批量安排",
    I06: "邻里相性",
    J01: "确认操作",
    J02: "遇到问题",
    J03: "行动指令",
    J04: "制作",
    J05: "世界设置",
    J06: "设施管理",
  };
  $("top").innerHTML =
    `${id === "A01" ? art("terminal", "crest") : btn("‹ 返回", back)}<div class="heading"><small>${id === "A01" ? "GREYPINE   /   CAMP 0" + S.level : item.group.split("与")[0]}</small><h1>${names[id] || item.title}</h1></div>${group(btn("第 " + S.day + " 天", "F01", "star", "", "day"), btn("日志", "E03", "book"))}`;
  $("debug").classList.toggle("available", debugActions.length > 0);
  $("foot").innerHTML =
    `<button id="pageid" onclick="catalog()"><b>${id}</b>　${item.title}</button>`;
  $("pager").innerHTML = group(
    btn("‹", () => jump(ids[(idx + ids.length - 1) % ids.length])),
    `<small>${idx + 1} / ${ids.length}</small>`,
    btn("›", () => jump(ids[(idx + 1) % ids.length])),
  );
  if (moved) window.scrollTo(0, 0);
  restoreFocus(focus);
}
function jump(id) {
  if (dlg.open) dlg.close();
  go(id);
}
function popup(title, body) {
  dlg.innerHTML =
    `<div class="dialogtop"><h2>${title}</h2><button aria-label="关闭" onclick="dlg.close()">×</button></div>` +
    body;
  dlg.showModal();
}
function catalog() {
  let groupName = "";
  popup(
    "原型目录 · " + ids.length,
    `<input id="query" placeholder="搜索 编号、功能或按钮…" autocomplete="off"><div id="list"></div>`,
  );
  function list() {
    const q = $("query").value.trim().toLowerCase();
    groupName = "";
    $("list").innerHTML =
      ids
        .filter((k) =>
          prototypes[q.toUpperCase()]
            ? k === q.toUpperCase()
            : (k + Object.values(prototypes[k]).join(" "))
                .toLowerCase()
                .includes(q),
        )
        .map((id) => {
          const item = prototypes[id],
            head = item.group !== groupName ? `<h3>${item.group}</h3>` : "";
          groupName = item.group;
          return (
            head +
            `<button onclick="jump('${id}')" class="${id === v.id ? "active" : ""}"><b>${id}</b> ${item.title}</button>`
          );
        })
        .join("") || "没有匹配项";
  }
  list();
  $("query").oninput = list;
  $("query").focus();
}
function source() {
  const a = prototypes[v.id];
  popup(
    v.id + " · " + a.title,
    `<pre>${html(a.art)}</pre><p>${html(a.help)}</p><a href="../docs/ui-ascii/${a.name}#${v.id.toLowerCase()}" target="_blank">打开原型文件 ↗</a>`,
  );
}
function edit(title, initial, apply) {
  popup(
    title,
    `<form><input name="value" maxlength="12" required value="${html(initial)}"><div class="group"><button class="btn primary">保存</button></div></form>`,
  );
  const f = dlg.querySelector("form");
  f.elements.value.select();
  f.onsubmit = (e) => {
    e.preventDefault();
    const val = f.elements.value.value.trim();
    if (!val || /[<>&]/.test(val)) return;
    apply(val);
    render();
    toast("已保存");
  };
}
