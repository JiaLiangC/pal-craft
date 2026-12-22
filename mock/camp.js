function discover(name) {
  if (S.districts.includes(name)) return;
  S.districts.push(name);
  bubble(`★ ${name}点亮了！`);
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
  ["F01", "book", "荒野与图鉴", "循香访客、贡箱与讨伐录"],
];
function hotspot(cls, id, img, label, sub, petIds, lit = false) {
  return `<div class="hotspot ${cls} ${lit ? "lit" : ""}">${btn(`${lit ? '<span class="halo-star">★</span>' : ""}${art(img, "building")}<strong>${label}</strong><small>${sub}</small>`, () => go(id, id === "E02" ? { sub: 0 } : {}), "hotspot-button")}<div class="workers">${petIds.map((i) => btn(avatar(S.pets[i], "tiny"), () => go("C01", { pet: i }), "worker", "", "worker-" + i)).join("")}</div></div>`;
}
function campReminder() {
  if (!ownerOnly()) {
    if (S.away) return [S.away.invalid ? "离屏摘要已失效，回营核对。" : "本次离营成果待确认。",
      change(returnToCamp), "回营核对"];
    for (const r of S.routes) {
      const p = S.pets[r.pet], carrier = S.pets[r.hauler];
      if (!p || p.owner === "队友") continue;
      const title = p.name + " · " + r.area;
      const fix = (step, focus) => () => go("D01", { ...orderRoute(r), step, focus });
      if (p.hp <= 0) return [title + " · 伙伴倒下", () => go("C01", { pet: p.id }), "去照料"];
      if (p.combat) return [title + " · 战斗中", () => go("C01", { pet: p.id }), "查看伙伴"];
      if (!p.working || p.place !== "营地" || !r.verified || r.blocked)
        return [title + " · 请核对原派工", fix(1), "重新安排"];
      const box = orderBoxBlock(0) ? 0 : r.relay && orderBoxBlock(3, S.boxes, true) ? 3 : null;
      if (box !== null) return [title + " · " + orderBoxBlock(box), () => go("D02", { box }),
        "查看" + (S.boxes[box]?.name || "仓库")];
      if (r.relay && !onHaul(carrier, r.area))
        return [title + " · 中转缺人", fix(3, "order-repair"), "安排运输"];
      if (r.relay && S.relay > 0 && S.pendingRoute === r.pet)
        return [title + " · 有木头待交接", fix(3, "order-handoff"), "去交接"];
    }
    const downed = S.pets.find((p) => p.hp <= 0 && p.owner !== "队友");
    if (downed) return [downed.name + " 在休养，去详情办理复活。",
      () => go("C01", { pet: downed.id }), "去照料"];
  }
  return !visitorBlock() ? ["流浪宠「霜牙」循香来到东口。", () => go("F01"), "立即接待"]
    : ["距入冬 " + S.winter + " 天，核对仓库备货。", () => go("D02"), "查看备货"];
}
pages.B01 = () => {
  debug("体验 Lv.5 三宠战阵", () => {
    S.level = 5;
  });
  debug("运输牛脱岗", () => { S.pets[1].working = false; S.pets[1].revision++; });
  const prompt = campReminder();
  return `<section class="camp-status paper"><div><span class="eyebrow">HOME, SWEET CAMP</span><h2>灰松营地 <span class="gold">Lv.${S.level}</span></h2><div class="district-progress"><span>运转街区 ${S.districts.length}/6</span>${meter(S.districts.length, 6, "gold", "运转街区")}</div></div><div class="camp-counts"><b>驻守 <em>${residents().length}<small>/${caps[S.level - 1]}</small></em></b><b>随行 <em>${followers().length}<small>/${followCap()}</small></em></b><span>吃饱睡好<br><strong>零维护税</strong></span></div></section>
  <section class="camp-map" aria-label="可视化营地沙盘"><div class="map-caption"><span>灰松镇 · 秋日晴</span><small>点点建筑，看看伙伴在忙什么</small></div><svg class="camp-paths" viewBox="0 0 1100 370" preserveAspectRatio="none" aria-hidden="true"><path d="M120 130 Q380 310 560 240 T990 200 M560 240 Q700 130 710 70"/></svg><span class="map-tree tree-one">♠</span><span class="map-tree tree-two">♠</span><span class="map-tree tree-three">♠</span><div class="campfire">${art("kindle", "fire-art")}<small>有饭、有窝、有伙伴。</small></div>
  ${hotspot("north", "D01", "building-workshop", "北林木场", "查看派工与交接", [0, 1], S.districts.includes("黄金林场"))}
  ${hotspot("kitchen", "D02", "building-feeder", "香气厨房", "招牌肉丸，刚刚出锅", [4], S.districts.includes("香气厨房"))}
  ${hotspot("spring", "B02", "building-spa", "温泉庭院", "忙完了，泡一会儿", [3])}
  ${hotspot("nest", "E02", "building-nursery", "孵化巢", S.egg ? "小家伙就快出生啦" : "为新的相遇留一盏灯", [])}
  ${hotspot("gate", "F01", "building-workpost", "东口访客点", visitorBlock() ? "等待下次来访" : "霜牙：闻到好香的料理…", [5])}</section>
  <div class="reminder"><span>✦ ${html(prompt[0])}</span>${btn(html(prompt[2]) + " →", prompt[1], "small")}</div>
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
const seasonalBosses = ["独眼巨鹿", "鹿鸭", "蚁狮", "熊獾"];
const wildDrops = { 龙蝇: "龙鳞", 蜂王: "蜂王浆", 克劳斯: "麋鹿茸钥匙", 拾荒疯猪: "废料" };
const finalDrops = { 远古织影者: "纯粹恐惧", 天体英雄: "纯粹辉煌" };
const industryCosts = {
  3: { 木板: 8, 石砖: 6, 绳子: 4 },
  4: { 木板: 12, 石砖: 10, 金块: 8 },
  5: { 木板: 16, 石砖: 12, 绳子: 8, 金块: 12 },
};
function industryGap() {
  const proof = S.industryProof.level === S.level ? S.industryProof : {};
  if (S.level === 2) return proof.harvestStored ? "" : "缺本级播种、成熟收割后由伙伴交入授权仓";
  if (S.level === 3) {
    const count = new Set(proof.outputs).size;
    return [count < 3 && `产业产出 ${count}/3`, !proof.processed && "缺一次跨环节加工或使用"].filter(Boolean).join(" · ");
  }
  return [S.districts.length < 3 && "需三个运转街区", !proof.fed && "缺收获至食槽进食",
    !proof.built && "缺另一类物资从采集到加工或建设"].filter(Boolean).join(" · ");
}
function campQuotes() {
  const target = S.level + 1;
  const alchemy = S.technology.alchemy ? "" : "需炼金引擎";
  if (target > 5) return [];
  if (target === 2) return [{ name: "基础建设", hint: "炼金引擎", cost: { 木板: 6, 石砖: 4, 金块: 4 }, gap: alchemy }];
  const quotes = [{ name: "经营", hint: ["农业与物流", "多产业协作", "大型生态营地"][target - 3],
    cost: industryCosts[target], gap: industryGap() }];
  if (target === 3) {
    quotes.push({ name: "讨伐", hint: "炼金引擎 · 任一四季巨兽首杀", cost: { 齿轮: 4, 红宝石: 1, 蓝宝石: 1 },
      gap: alchemy || (seasonalBosses.some(name => S.bosses[name]) ? "" : "未击败四季巨兽") });
  } else {
    const wild = target === 4;
    const needTech = wild && !S.technology.magic && !S.technology.ancient;
    const drops = wild ? wildDrops : finalDrops;
    const defeated = Object.keys(drops).filter(name => S.bosses[name]);
    if (!defeated.length) quotes.push({ name: "讨伐",
      hint: wild ? "魔法或远古科技 · 紫宝石 ×2 + 对应强敌掉落 ×1" : "远古织影者或天体英雄 · 对应纯粹恐惧或辉煌 ×3",
      gap: "未击败" + Object.keys(drops).join("、") });
    for (const boss of defeated) quotes.push({ name: "讨伐 · " + boss, hint: wild ? "魔法或远古科技" : "双终局任选其一",
      cost: wild ? { 紫宝石: 2, [drops[boss]]: 1 } : { [drops[boss]]: 3 },
      gap: needTech ? "需魔法或远古科技" : "" });
  }
  return quotes;
}
function upgrade(level, route) {
  const quote = campQuotes().find(q => q.name === route);
  if (S.level !== level || !quote?.cost) return toast("报价已变化，重新查看升级条件");
  pay(quote.cost, () => {
    S.level++;
    S.industryProof = { level: S.level };
    bubble("营地已升至 Lv." + S.level);
  }, () => ownerOnly() || quote.gap);
}
function construction() {
  const [name, img, cost] = buildings[v.build || 0];
  return `<div class="construction"><section class="paper"><h2>想添些什么？</h2><div class="building-list">${buildings.map(([name, img, cost], i) => btn(`${art(img)}<span><b>${name}</b><small>${costText(cost)}</small></span>`, set("build", i), (v.build || 0) === i ? "selected" : "")).join("")}</div></section><section class="paper"><div class="section-heading"><h2>地面相性预览</h2>${tag(S.safe ? "位置安全" : "避开高温扰眠", S.safe ? "positive" : "danger")}</div><div class="ground"><svg viewBox="0 0 600 210" aria-label="绿线相性、金虚线线索、红虚线警告"><path class="good-line" d="M100 65 L300 105"/><path class="hint-line" d="M300 105 L500 50"/><path class="bad-line" d="M300 105 L500 170"/><text x="170" y="64">3.2 格 · 恢复 +25%</text><text x="370" y="52">待发现相性</text><text x="380" y="152">${S.safe ? "已避开 2.5 格" : "2.5 格 · 高温"}</text></svg><div class="ground-node spa-node">${art("building-spa")}<span>温泉</span></div><div class="ground-node bed-node">${art(img)}<span>${name}</span></div><div class="ground-node bee-node">${art("bee")}<span>康复庭院线索</span></div><div class="ground-node furnace-node">${art("building-smelt")}<span>熔炉</span></div></div>${row(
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
  const level = S.level;
  const track = caps.map((cap, i) => {
    const name = ["营地派工", "孵化与贡箱", "双宠随行", "三宠编队", "双队换阵"][i];
    return `<article class="paper ${i + 1 === level ? "current" : ""}"><b class="gold">Lv.${i + 1}${i + 1 === level ? " · 当前" : ""}</b><h3>${name}</h3><p>驻守 <b>${cap}</b> · 随行 <b>${followCap(i + 1)}</b></p></article>`;
  }).join("");
  const quotes = campQuotes().map(({ name, hint, cost, gap }) => {
    const missing = cost ? shortage(cost) : "";
    return pane(name, note(hint), cost ? "<b>演示库存扣除 · " + costText(cost) + "</b>" : "",
      gap ? "" : note("成果已满足"), row(primary(`${name}升至 Lv.${level + 1}`,
        change(() => upgrade(level, name)), ownerOnly() || [gap, missing].filter(Boolean).join("；"))));
  });
  return `<div class="level-track">${track}</div>` + (quotes.length ?
    note("每次只扣所选路线的材料。升级不授予首领战利品，也不解锁裂隙。") +
    `<div class="two-col">${quotes.join("")}</div>` : note("已达 Lv.5，首领进度请查看讨伐录。"));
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
      "成员可以看排班、借共享师傅、授权双人联姻。建造、升级、仓库与贡箱由主人管理。",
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
  if (S.level >= 2 && S.level < 5 && !S.member) debug("演示本级经营成果与建材齐备", () => {
    S.industryProof = { level: S.level, ...({
      2: { harvestStored: true },
      3: { outputs: ["农业", "林业", "烹饪"], processed: true },
      4: { fed: true, built: true },
    })[S.level] };
    if (S.level === 4) discover("物流中心");
    for (const [item, count] of Object.entries(industryCosts[S.level + 1]))
      S.stock[item] = Math.max(S.stock[item] || 0, count);
  });
  return (
    tabs("sub", ["相性建造", "营地升级", "住宿与权限"]) +
    [construction, campUpgrades, housing][v.sub || 0]()
  );
};
