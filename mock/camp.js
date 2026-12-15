function discover(name) {
  if (S.districts.includes(name)) return;
  S.districts.push(name);
  S.fame += 30;
  bubble(`★ ${name}点亮了！人气 +30`);
}
const districtCards = () =>
  `<div class="districts">${Object.entries(districts)
    .map(
      ([name, [img, condition, benefit]]) =>
        `<article class="district ${S.districts.includes(name) ? "lit" : ""}">${art(img)}<div><b>${S.districts.includes(name) ? "★" : "◇"} ${name}</b><small>${condition}</small><span>${benefit}</span></div></article>`,
    )
    .join("")}</div>`;
const campEntries = [
  ["C01", "paw", "我的伙伴", "一张卡，看懂你的搭档"],
  ["D01", "haul", "派工路线", "去哪里，送到哪"],
  ["B02", "workshop", "建造街区", "把营地拼成小镇"],
  ["D02", "storage", "仓库备货", "好好准备下一个季节"],
  ["F01", "book", "访客与商队", "今天，又有新朋友"],
];
function hotspot(cls, id, img, label, sub, petIds, lit = false) {
  return `<div class="hotspot ${cls} ${lit ? "lit" : ""}">${btn(`${lit ? '<span class="halo-star">★</span>' : ""}${art(img, "building")}<strong>${label}</strong><small>${sub}</small>`, () => go(id, id === "E02" ? { sub: 0 } : {}), "hotspot-button")}<div class="workers">${petIds.map((i) => btn(avatar(S.pets[i], "tiny"), () => go("C01", { pet: i }), "worker", "", "worker-" + i)).join("")}</div></div>`;
}
pages.B01 = () => {
  debug("营地升至 5★（体验三宠战阵）", () => {
    S.level = 5;
    S.fame = 600;
  });
  const prompt = S.away
    ? [
        "你的伙伴还在忙碌，回营收下这次成果。",
        () => {
          returnToCamp();
          render();
        },
        "回营收货",
      ]
    : S.pets.some((p) => p.hp <= 0)
      ? [
          "小灰在休养，去详情卡为它办理复活。",
          () => go("C01", { pet: S.pets.findIndex((p) => p.hp <= 0) }),
          "去照料",
        ]
      : !S.recruited
        ? ["慕名访客「霜牙」正在东口观望。", () => go("F01"), "立即接待"]
        : ["仓库准备好了么？冬天还有 5 天就到。", () => go("D02"), "查看备货"];
  return `<section class="camp-status paper"><div><span class="eyebrow">HOME, SWEET CAMP</span><h2>灰松营地 <span class="gold">${"★".repeat(S.level)}${"☆".repeat(5 - S.level)}</span></h2><div class="fame"><span>营地人气 ${S.fame} / ${fameSteps[S.level] || 600}</span>${meter(S.fame, fameSteps[S.level] || 600, "gold", "营地人气")}</div></div><div class="camp-counts"><b>驻守 <em>${residents().length}<small>/${caps[S.level - 1]}</small></em></b><b>随行 <em>${followers().length}<small>/${followCap()}</small></em></b><span>吃饱睡好<br><strong>零维护税</strong></span></div></section>
  <section class="camp-map" aria-label="可视化营地沙盘"><div class="map-caption"><span>灰松镇 · 秋日晴</span><small>点点建筑，看看伙伴在忙什么</small></div><svg class="camp-paths" viewBox="0 0 1100 370" preserveAspectRatio="none" aria-hidden="true"><path d="M120 130 Q380 310 560 240 T990 200 M560 240 Q700 130 710 70"/></svg><span class="map-tree tree-one">♠</span><span class="map-tree tree-two">♠</span><span class="map-tree tree-three">♠</span><div class="campfire">${art("kindle", "fire-art")}<small>有饭、有窝、有伙伴。</small></div>
  ${hotspot("north", "D01", "building-workshop", "北林木场", "黄金伐木队，交接完成！", [0, 1], S.districts.includes("黄金林场"))}
  ${hotspot("kitchen", "D02", "building-feeder", "人气厨房", "招牌肉丸，刚刚出锅", [4], S.districts.includes("人气厨房"))}
  ${hotspot("spring", "B02", "building-spa", "温泉庭院", "忙完了，泡一会儿", [3])}
  ${hotspot("nest", "E02", "building-nursery", "孵化巢", S.egg ? "小家伙就快出生啦" : "为新的相遇留一盏灯", [])}
  ${hotspot("gate", "F01", "building-workpost", "东口访客点", S.recruited ? "欢迎下次再来" : "霜牙：闻到好香的料理…", [5])}</section>
  <div class="reminder"><span>✦ ${prompt[0]}</span>${btn(prompt[2] + " →", prompt[1], "small")}</div>
  <div class="day-summary"><div>${art("lumber")}<span>今日实收 <b>木头 +${S.received}</b></span>${art("ration")}<span>招牌肉丸 <b>+${S.meals}</b></span><span>街区 <b>${S.districts.length}/6</b></span></div>${btn(S.away ? "离屏摘要 · 待回营" : "离屏摘要 · 就绪", () => popup("离屏 EntitySleep 摘要", offscreenPanel()), "small")}</div>
  <div class="camp-entries">${campEntries.map(([id, img, title, sub], i) => btn(`${art(img, "entry-art")}<span class="entry-number">0${i + 1}</span><strong>${title}</strong><small>${sub}</small><b class="entry-arrow">↗</b>`, id, "entry-card")).join("")}</div>
  <div class="camp-bottom">${btn("孵化与收藏 →", "E02", "text-button")}${btn(
    S.away ? "回营 · 原子入库" : "一键离营 1 天演示",
    change(() => (S.away ? returnToCamp() : simulateOffscreen(1))),
    "text-button",
    ownerOnly(),
  )}<small>${html(S.summary)}</small></div>`;
};
const buildings = [
  ["改善宠物窝", "building-bed", { 木板: 4, 牛毛: 4 }],
  ["温泉", "building-spa", { 木板: 4, 石砖: 4 }],
  ["烹饪锅", "building-feeder", { 石头: 6, 木炭: 6 }],
  ["蜂箱", "apiary", { 木板: 2, 蜂蜜: 3 }],
];
function build() {
  const [name, , cost] = buildings[v.build || 0];
  if (!S.safe) return toast("先移至安全位，避开高温与宿敌");
  if (S.buildings.includes(name))
    return toast(ownerOnly() || "已免费移至安全位");
  pay(
    cost,
    () => {
      if (!S.buildings.includes(name)) S.buildings.push(name);
      toast("建造完成！安排伙伴真实运转后点亮街区");
    },
    ownerOnly,
  );
}
function upgrade() {
  const next = fameSteps[S.level];
  if (ownerOnly()) return toast(ownerOnly());
  if (S.level >= 5 || S.fame < next) return toast("人气还不够，去点亮街区吧");
  S.level++;
}
function construction() {
  const [name, img, cost] = buildings[v.build || 0];
  return `<div class="construction"><section class="paper"><h2>想添些什么？</h2><div class="building-list">${buildings.map(([name, img, cost], i) => btn(`${art(img)}<span><b>${name}</b><small>${costText(cost)}</small></span>`, set("build", i), (v.build || 0) === i ? "selected" : "")).join("")}</div></section><section class="paper"><div class="section-heading"><h2>地面相性预览</h2>${tag(S.safe ? "位置安全" : "避开高温扰眠", S.safe ? "positive" : "danger")}</div><div class="ground"><svg viewBox="0 0 600 210" aria-label="绿线相性、金虚线线索、红虚线警告"><path class="good-line" d="M100 65 L300 105"/><path class="hint-line" d="M300 105 L500 50"/><path class="bad-line" d="M300 105 L500 170"/><text x="170" y="64">3.2 格 · 恢复 +25%</text><text x="370" y="52">??? 缺治疗蜂</text><text x="380" y="152">${S.safe ? "已避开 2.5 格" : "2.5 格 · 高温"}</text></svg><div class="ground-node spa-node">${art("building-spa")}<span>温泉</span></div><div class="ground-node bed-node">${art(img)}<span>${name}</span></div><div class="ground-node bee-node">${art("bee")}<span>康复庭院线索</span></div><div class="ground-node furnace-node">${art("building-smelt")}<span>熔炉</span></div></div>${row(
    btn(
      "移至安全位 · 免费",
      change(() => {
        S.safe = true;
      }),
      "",
      ownerOnly(),
    ),
    primary(
      S.buildings.includes(name) ? "已建造 · 可免费移位" : "确认建造",
      change(build),
      ownerOnly() ||
        (S.buildings.includes(name) ? "" : shortage(cost)) ||
        (!S.safe ? "请先移至安全位" : ""),
    ),
  )}</section></div><div class="section-heading"><h2>六大核心街区</h2>${tag(`已点亮 ${S.districts.length}/6`, "gold")}</div>${districtCards()}`;
}
function campUpgrades() {
  const track = caps
    .map(
      (cap, i) =>
        `<article class="paper ${i + 1 === S.level ? "current" : ""}"><b class="gold">${"★".repeat(i + 1)}</b><h3>${["荒野小营", "热闹营地", "活力小镇", "荒野名镇", "传奇乐园"][i]}</h3><p>驻守 <b>${cap}</b> · 随行 <b>${followCap(i + 1)}</b></p><small>人气 ${fameSteps[i]}${i + 1 === S.level ? " · 当前" : ""}</small></article>`,
    )
    .join("");
  const directions = ["林业营地", "美食工坊", "农牧庄园", "守护要塞"]
    .map((name, i) =>
      btn(
        `${art(["forest", "kindle", "plant", "guard"][i])}<b>${name}</b><small>${["自动轮伐补栽", "招牌菜 100% 带香气", "田块接力提速", "营地遇袭响应"][i]}</small>`,
        change(() => {
          S.direction = name;
        }),
        S.direction === name ? "selected" : "",
        ownerOnly() || (S.level < 3 ? "升至 3★ 解锁" : ""),
      ),
    )
    .join("");
  const upgradeButton = primary(
    S.level === 5 ? "已达传奇乐园" : "升至 " + (S.level + 1) + "★",
    change(upgrade),
    ownerOnly() ||
      (S.level === 5
        ? "已满星"
        : S.fame < fameSteps[S.level]
          ? `还差 ${fameSteps[S.level] - S.fame} 人气`
          : ""),
  );
  return `<div class="star-track">${track}</div>${row(upgradeButton)}${pane("营地主打方向", note("3★ 开放。无损切换，建筑与在途货都保留。"), `<div class="direction-grid">${directions}</div>`)}`;
}
function housing() {
  return `<div class="two-col">${pane(
    "一起好好住",
    art("building-bed", "feature-art"),
    note(
      S.swapped
        ? "宿敌已分开，大家都能睡个好觉。"
        : "猪人与蜘蛛的窝相距不足 2 格，换个空窝就好。",
    ),
    btn(
      "宿敌一键换窝",
      change(() => {
        S.swapped = true;
      }),
      "",
      ownerOnly(),
    ),
    row(
      btn(
        "昼夜轮休：" + (S.nightShift ? "夜班" : "日班"),
        change(() => {
          S.nightShift = !S.nightShift;
        }),
        "",
        ownerOnly(),
      ),
    ),
    note("睡满一夜：普通窝恢复 55、改善窝 65、温泉 75；睡眠期间暂停饥饿掉血。"),
  )}${pane(
    "营地权限",
    tag(S.member ? "成员视角" : "主人视角", "gold"),
    note(
      "成员可以看排班、借共享师傅、授权双人联姻。建造、升星、仓库与商队由主人管理。",
    ),
    btn(
      S.member ? "切换为主人" : "切换为成员",
      change(() => {
        S.member = !S.member;
      }),
    ),
  )}</div>`;
}
pages.B02 = () => {
  debug("补齐 5★ 所需人气", () => {
    S.fame = 600;
  });
  return (
    tabs("sub", ["相性建造", "营地升星与主打方向", "住宿与权限"]) +
    [construction, campUpgrades, housing][v.sub || 0]()
  );
};
