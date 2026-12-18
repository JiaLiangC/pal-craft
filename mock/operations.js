function dispatchBlock(p) {
  return (
    ownerOnly() ||
    (p.hp <= 0
      ? "伙伴倒下，请先复活"
      : combat(p)
        ? "战斗伙伴不从事农活"
        : S.egg?.parents.includes(p.id)
          ? "亲代正在孵化"
          : p.combat
            ? "先撤回脱战"
            : "")
  );
}
function runOrder(p = S.pets[v.pet || 0], relay = v.delivery !== "self") {
  const reason = dispatchBlock(p);
  if (reason) return toast(reason);
  if (p.job !== "伐木") return toast("这条林场路线需要伐木伙伴");
  const box = S.boxes[0],
    mid = S.boxes[3];
  if (!box.allow || (relay && !mid.allow))
    return toast("收货箱或中转箱未授权，请去仓库修复");
  const arriving = [p, ...(relay ? [S.pets[1]] : [])].filter(
    (x, i, all) =>
      x.place !== "营地" && all.findIndex((y) => y.id === x.id) === i,
  ).length;
  if (residents().length + arriving > caps[S.level - 1])
    return toast("营地驻守已满");
  if (
    relay &&
    (S.pets[1].hp <= 0 || S.pets[1].combat || S.pets[1].job !== "运输")
  )
    return toast("运输牛倒下、在战斗或工种不符");
  p.place = "营地";
  p.working = true;
  p.revision++;
  if (relay) {
    S.pets[1].place = "营地";
    S.pets[1].working = true;
    S.pets[1].revision++;
  }
  const old = S.routes.find((r) => r.pet === p.id);
  const route = {
    id: (old?.id || 0) + 1,
    pet: p.id,
    hauler: 1,
    relay,
    verified: true,
    history: old?.history || [],
    base: 30,
    remaining: old?.remaining ?? 200,
    tool: old?.tool ?? 100,
    area: v.area || "北部林场",
  };
  S.routes = [...S.routes.filter((r) => r.pet !== p.id), route];
  S.lastOrder = { pet: p.id, relay, area: route.area };
  S.orderStatus =
    "已出发干活 · " + (relay ? "大壮负责中转运回" : "自己扛回一号仓");
}
function continueOrder() {
  const last = S.lastOrder || { pet: 0, relay: true, area: "北部林场" };
  if (!S.boxes[0].allow) {
    v.step = 3;
    return toast("上次收货箱失效，请先重新授权");
  }
  v.pet = last.pet;
  v.delivery = last.relay ? "relay" : "self";
  v.area = last.area;
  runOrder(S.pets[last.pet], last.relay);
}
function routeReason(r, boxes = S.boxes) {
  const p = S.pets[r.pet],
    h = S.pets[r.hauler],
    receiver = boxes[0],
    mid = boxes[3];
  return !r.verified || r.blocked
    ? "路线未验证或已经受阻"
    : !p ||
        p.hp <= 0 ||
        p.place !== "营地" ||
        !p.working ||
        p.job !== "伐木" ||
        p.combat
      ? "采集伙伴未在岗、倒下或处于战斗"
      : r.relay &&
          (!h ||
            h.hp <= 0 ||
            h.place !== "营地" ||
            !h.working ||
            h.job !== "运输" ||
            h.combat)
        ? "运输牛未在岗、倒下或处于战斗"
        : !receiver?.allow || receiver.item !== "木头"
          ? "收货箱未授权或类别不符"
          : r.relay && (!mid?.allow || mid.item !== "木头")
            ? "中转箱未授权或类别不符"
            : S.relay > 0
              ? "尚有在途木头，先完成交接"
              : "";
}
function collect() {
  const r = S.routes.find((r) => r.pet === (v.pet || 0));
  const reason = ownerOnly() || (!r ? "先确认派工" : routeReason(r));
  if (reason) return toast(reason);
  const box = S.boxes[r.relay ? 3 : 0],
    seed = S.boxes[4];
  const n = Math.min(
    12,
    box.max - box.qty - box.reserved,
    r.remaining,
    r.tool * 4,
    available(seed) * 12,
  );
  if (n <= 0) return toast("满仓、缺树种或没有成熟树，已停工");
  box.qty += n;
  seed.qty -= Math.ceil(n / 12);
  r.remaining -= n;
  r.tool -= Math.ceil(n / 4);
  if (r.relay) S.relay += n;
  else S.received += n;
  S.orderStatus = r.relay
    ? `已采集 ${n} 木头到中转箱，等待大壮交接`
    : `已入基地主仓 ${n} 木头`;
}
function handoff() {
  const p = S.pets[1],
    mid = S.boxes[3],
    box = S.boxes[0];
  const reason =
    ownerOnly() ||
    (p.hp <= 0 ||
    !p.working ||
    p.job !== "运输" ||
    p.place !== "营地" ||
    p.combat
      ? "运输牛不在岗或无法运输"
      : !mid.allow || !box.allow
        ? "中转箱或收货箱未授权"
        : "");
  if (reason) return toast(reason);
  const n = Math.max(
    0,
    Math.min(S.relay, mid.qty - mid.min, box.max - box.qty - box.reserved),
  );
  if (!n) return toast("没有可交接货物，或收货箱已满");
  mid.qty -= n;
  box.qty += n;
  S.relay -= n;
  S.received += n;
  discover("黄金林场");
  if (!S.combos.includes("黄金伐木队")) S.combos.push("黄金伐木队");
  S.pets[0].mood = Math.min(100, S.pets[0].mood + 4);
  p.mood = Math.min(100, p.mood + 4);
  S.orderStatus = `最终入库木头 +${n}，仅记一次实收${S.relay ? `；剩余 ${S.relay} 木头仍在中转箱` : ""}`;
  bubble("黄金伐木队！阿福与大壮击掌完成交接", S.pets[0]);
}
function offscreenSignature() {
  return JSON.stringify({
    boxes: S.boxes,
    routes: S.routes,
    received: S.received,
    relay: S.relay,
    level: S.level,
    member: S.member,
    pets: S.pets.map((p) => [
      p.id,
      p.hp,
      p.place,
      p.working,
      p.combat,
      p.job,
      p.revision,
      p.cargo,
      p.gear,
    ]),
  });
}
function simulateOffscreen(days = 1) {
  if (ownerOnly() || S.away) return;
  if (!(days > 0) || days % 0.5 !== 0 || days > 20)
    return toast("请按半日演示，最多 20 天");
  const boxes = structuredClone(S.boxes),
    routes = structuredClone(S.routes),
    stops = [],
    halted = new Set();
  let total = 0,
    ticks = 0,
    rations = 0,
    seeds = 0;
  for (let time = 0; time < days; time += 0.5) {
    ticks++;
    const fed = new Set();
    for (const r of routes) {
      if (halted.has(r.id + ":" + r.pet)) continue;
      const stop = (reason) => {
        halted.add(r.id + ":" + r.pet);
        stops.push(S.pets[r.pet].name + "：" + reason + "，立即截断");
      };
      const reason = routeReason(r, boxes);
      if (reason) {
        stop(reason);
        continue;
      }
      const box = boxes[0],
        mid = boxes[3],
        food = boxes[2],
        seed = boxes[4];
      const room = Math.max(
        0,
        Math.min(box.max, box.physical) - box.qty - box.reserved,
      );
      const relayRoom = r.relay
        ? Math.max(
            0,
            Math.min(mid.max, mid.physical) -
              Math.max(mid.min, mid.qty) -
              mid.reserved,
          )
        : Infinity;
      if (!room || !relayRoom) {
        stop("仓满或中转箱 max - min 空间不足");
        continue;
      }
      const mean =
        r.history.length >= 3
          ? (r.history.slice(-3).reduce((a, b) => a + b, 0) / 3) * 0.85
          : r.base * 0.7;
      const wanted = Math.floor(mean * 0.5);
      const people = [
        ...new Set([r.pet, ...(r.relay ? [r.hauler] : [])]),
      ].filter((i) => !fed.has(i));
      const foodCost = people.reduce(
        (n, i) => n + 0.5 * (S.pets[i].traits.includes("贪吃鬼") ? 1.25 : 1),
        0,
      );
      if (available(food) < foodCost) {
        stop("口粮不足或触及保留底线");
        continue;
      }
      const n = Math.max(
        0,
        Math.floor(
          Math.min(
            wanted,
            room,
            relayRoom,
            r.remaining,
            r.tool * 4,
            Math.floor(available(seed)) * 12,
          ),
        ),
      );
      if (!n) {
        stop("缺树种、工具或成熟树");
        continue;
      }
      const seedCost = Math.ceil(n / 12);
      food.qty -= foodCost;
      seed.qty -= seedCost;
      box.qty += n;
      r.remaining -= n;
      r.tool -= Math.ceil(n / 4);
      people.forEach((i) => fed.add(i));
      total += n;
      rations += foodCost;
      seeds += seedCost;
      if (
        n < wanted ||
        box.qty + box.reserved >= box.max ||
        r.remaining <= 0 ||
        r.tool <= 0
      )
        stop(
          n === relayRoom
            ? "中转箱有效交接空间不足"
            : "满仓、缺料或可采余量耗尽",
        );
    }
    if (routes.length && halted.size === routes.length) break;
  }
  S.away = {
    days,
    signature: offscreenSignature(),
    boxes,
    routes,
    total,
    stops,
    ticks,
    rations,
    seeds,
  };
  S.summary = `离营 ${days} 天 · 摘要待回营确认，预计木头 +${total}`;
}
function returnToCamp() {
  const a = S.away;
  if (!a) return;
  if (ownerOnly() || a.invalid || a.signature !== offscreenSignature()) {
    S.summary =
      "摘要已失效：权限、在岗状态或仓储中途变更，本次库存与消耗均未提交。";
    S.offscreenInvalid = true;
  } else {
    // Commit resources, route depletion and receipts together after revalidation.
    S.boxes = a.boxes;
    S.routes = a.routes;
    S.received += a.total;
    S.offscreenInvalid = false;
    S.summary = `外出 ${a.days} 天离屏摘要：入库木头 +${a.total}，口粮 -${a.rations}、树种 -${a.seeds}。${a.stops.join("；") || "原子入库完成"}`;
  }
  S.away = null;
  toast(S.summary);
}
function offscreenPanel() {
  const a = S.away;
  return `<section class="offscreen"><div class="section-heading"><h3>${a ? "伙伴还在忙，你可以放心出发。" : "离营后，也好好照顾营地。"}</h3>${tag(a ? "休眠摘要" : "就绪", "positive")}</div><p>EntitySleep · 离营超过 60 格后每半日结算，近三日实收 ×0.85。没有完整样本则取基础 ×0.7。</p>${a ? `<div class="offline-numbers"><b>+${a.total}<small>预计入库木头</small></b><b>${a.ticks}<small>半日摘要</small></b><b>${a.rations}<small>参与伙伴口粮</small></b></div><p>${a.stops.join("；") || "路线通畅，回营时复检权限、仓容和在岗状态。"}</p>` : note("口粮、树种、工具、真实林木与双宠在岗均受校验。回营前不写入仓库。")}${row(
    primary(
      a
        ? a.invalid
          ? "回营 · 清除失效摘要"
          : "回营 · 原子提交"
        : "一键离营 1 天演示",
      change(() => (a ? returnToCamp() : simulateOffscreen(1))),
      ownerOnly(),
    ),
    btn("去仓库调整", "D02"),
  )}<p class="summary-text">${html(S.summary)}</p></section>`;
}
pages.D01 = () => {
  const p = S.pets[v.pet || 0],
    step = v.step ?? 2;
  const steps = ["谁", "干什么", "去哪片", "送到哪"];
  const choices = [
    row(
      ...S.pets
        .filter((p) => !combat(p) && p.hp > 0)
        .map((p) =>
          btn(
            `${avatar(p, "tiny")}${p.name} · ${p.job}`,
            set("pet", p.id),
            p.id === v.pet ? "selected" : "",
          ),
        ),
    ),
    row(btn(p.job, set("step", 2), "selected")),
    row(
      ...["基地近林", "北部林场"].map((area) =>
        btn(
          `${art("forest")}<b>${area}</b><small>${area === "北部林场" ? "32 格 · 成熟树 26" : "25 格 · 禁伐区已避开"}</small>`,
          set("area", area),
          (v.area || "北部林场") === area ? "selected" : "",
        ),
      ),
    ),
    row(
      btn(
        "自己扛回",
        set("delivery", "self"),
        v.delivery === "self" ? "selected" : "",
      ),
      btn(
        "野外中转箱 · 大壮运回",
        set("delivery", "relay"),
        v.delivery !== "self" ? "selected" : "",
      ),
    ),
  ];
  debug("收货箱已满", () => {
    S.boxes[0].qty = S.boxes[0].max;
  });
  debug("运输牛脱岗", () => {
    S.pets[1].working = false;
    S.pets[1].revision++;
  });
  return `<div class="breadcrumbs">${steps.map((label, i) => btn(`<small>0${i + 1}</small>${label}<b>${[p.name, p.job, v.area || "北部林场", v.delivery === "self" ? "自送回营" : "中转交接"][i]}</b>`, set("step", i), i === step ? "selected" : "")).join("")}</div><div class="dispatch-layout"><section class="paper"><div class="section-heading"><h2>第 ${step + 1} 步 · ${steps[step]}？</h2>${tag("简单四步就开工")}</div><div class="dispatch-choices">${choices[step]}</div>${row(
    primary(
      step === 3 ? "确认开工" : "下一步 →",
      change(() => (step === 3 ? runOrder() : (v.step = step + 1))),
      step === 3 ? dispatchBlock(p) : "",
    ),
    btn("继续上次工作", change(continueOrder), "", ownerOnly()),
  )}<div class="order-receipt">${art("paw")}<span>${S.orderStatus || "路线通畅 · 猪人采集，牛来运回"}</span></div></section><section class="paper route-scene"><h2>活跃路线与中转状态</h2><div class="route-visual"><div>${avatar(p)}<b>北林木牌</b><small>采集成熟树</small></div><span>→</span><div>${art("storage", "route-art")}<b>中转箱</b><small>${S.relay} 木头在途</small></div><span>→</span><div>${avatar(S.pets[1])}<b>一号主仓</b><small>仅最终入库记实收</small></div></div>${row(btn("模拟采集入箱", change(collect), "", ownerOnly()), primary("大壮搬运交接", change(handoff), ownerOnly()))}</section></div>${pane("离屏半日轻结算", offscreenPanel())}`;
};
const presets = {
  开荒: { 木头: [20, 40], 肉丸: [2, 6], 饲料: [4, 8] },
  过冬: { 木头: [40, 80], 肉丸: [4, 10], 饲料: [8, 16] },
  出征: { 木头: [20, 40], 肉丸: [6, 16], 饲料: [6, 12] },
};
const dailyUse = { 木头: 8, 肉丸: 1.3, 饲料: 1.5 };
function supplyDays(b) {
  return S.noSamples ? null : available(b) / (dailyUse[b.item] || 1);
}
function saveBox(b, min, max, name) {
  if (ownerOnly()) return toast(ownerOnly());
  if (
    !Number.isInteger(min) ||
    !Number.isInteger(max) ||
    min < 0 ||
    max < min ||
    max > b.physical ||
    max < b.qty + b.reserved
  )
    return toast("底线须为非负整数，上限须覆盖实存且不超物理容量");
  b.min = min;
  b.max = max;
  if (name?.trim()) b.name = name.trim();
  render();
}
function boxSettings(b) {
  popup(
    "调整保留底线与上限",
    `<form id="box-form"><label>箱子名称<input id="box-name" value="${html(b.name)}" maxlength="16" required></label><div class="two-col"><label>保留底线<input id="box-min" type="number" min="0" step="1" value="${b.min}" required></label><label>库存上限（物理容量 ${b.physical}）<input id="box-max" type="number" min="0" max="${b.physical}" step="1" value="${b.max}" required></label></div><button class="btn primary">保存仓储设置</button></form>`,
  );
  $("box-form").onsubmit = (e) => {
    e.preventDefault();
    saveBox(
      b,
      Number($("box-min").value),
      Number($("box-max").value),
      $("box-name").value,
    );
  };
}
function sampleSettings(b) {
  popup(
    "浣猫样品清单",
    note(
      "按已记住的样品分类拾取；箱空也记得。跳过背包、伙伴球、装备与玩家刚放下的物品。",
    ) +
      row(
        ...["木头", "松果", "肉丸", "浆果", "饲料", "蜂蜜", "石头"].map(
          (name) =>
            btn(
              (b.samples.includes(name) ? "✓ " : "+ ") + name,
              change(() => {
                b.samples = b.samples.includes(name)
                  ? b.samples.filter((x) => x !== name)
                  : [...b.samples, name];
              }),
              b.samples.includes(name) ? "selected" : "",
              ownerOnly(),
            ),
        ),
      ),
  );
}
function previewPreset(name) {
  popup(
    "预览「" + name + "」备货预设",
    `<div class="preset-preview">${Object.entries(presets[name])
      .map(
        ([item, [min, target]]) =>
          `<p><b>${item}</b> · 低于 ${min} 补至 ${target} · 当前缺 ${Math.max(0, target - S.boxes.find((b) => b.item === item).qty)}</p>`,
      )
      .join("")}</div>` +
      note("确认后只登记生产目标，不会凭空补入物资。") +
      primary(
        "确认启用预设",
        change(() => {
          if (!ownerOnly()) S.preset = name;
        }),
        ownerOnly(),
      ),
  );
}
pages.D02 = () => {
  const at = v.box || 0,
    b = S.boxes[at],
    span = v.days || 5;
  debug("缺少近三日消耗样本", () => {
    S.noSamples = true;
  });
  debug("途中木头 +100（不计实存）", () => {
    S.relay += 100;
  });
  return `<div class="warehouse-layout"><section class="paper"><div class="section-heading"><h2>熟悉的箱子，放心托管。</h2>${tag("原版容器")}</div><div class="box-list">${S.boxes.map((box, i) => btn(`${art("storage")}<span><b>${html(box.name)}</b><small>${box.type} · ${box.item} ${box.qty}/${box.max} · 留 ${box.min}</small></span>${tag(box.allow ? (box.type === "鱼仓" ? "[已授权·鱼仓]" : "已授权") : "未授权", box.allow ? "positive" : "")}`, set("box", i), at === i ? "selected" : "")).join("")}</div><div class="warehouse-actions">${row(
    btn(
      b.allow ? "取消管理授权" : "授权管理",
      change(() => {
        b.allow = !b.allow;
      }),
      "",
      ownerOnly(),
    ),
    btn(
      b.take ? "允许自动取料 ✓" : "禁止自动取料",
      change(() => {
        b.take = !b.take;
      }),
      "",
      ownerOnly(),
    ),
    btn("左键原版开箱", () =>
      popup(
        html(b.name),
        note(`${b.item} ×${b.qty} · 原版共享开箱不受营地管理授权影响`),
      ),
    ),
  )}${row(
    btn("箱子改名", () => edit("箱子改名", b, "name"), "", ownerOnly()),
    btn("调整保留底线与上限", () => boxSettings(b), "", ownerOnly()),
    btn("浣猫样品清单", () => sampleSettings(b), "", ownerOnly()),
  )}${note("样品：" + b.samples.map(html).join("、"))}</div></section><section class="paper provisions"><div class="section-heading"><div><span class="eyebrow">BEFORE THE FIRST SNOW</span><h2>距入冬 ${S.winter} 天</h2></div>${art("ice", "feature-icon")}</div><p class="muted">只算获准实存，扣除保留与预留；不计在途 ${S.relay} 木头。</p><div class="supply-cards">${S.boxes
    .slice(0, 3)
    .map((box) => {
      const days = supplyDays(box),
        need = Math.max(
          0,
          Math.ceil((dailyUse[box.item] || 1) * span - available(box)),
        );
      return `<article><div><b>${box.item}</b><span>可撑 <strong>${days === null ? "样本不足" : days.toFixed(1) + " 天"}</strong></span></div>${meter(available(box), (dailyUse[box.item] || 1) * span, box.item === "肉丸" ? "hunger" : "", box.item + "备货")}<small>可用 ${available(box)} · ${span} 天缺 ${need}${box.item === "肉丸" ? " · 临期 1 份请先吃" : ""}</small>${btn("追加生产 →", () => go("D01", { pet: box.item === "木头" ? 0 : 4, step: 1 }), "text-button")}</article>`;
    })
    .join(
      "",
    )}</div><div class="forecast-tabs">${row(...[3, 5, 15].map((days) => btn(days === 15 ? "全冬 15 天" : days + " 天试算", set("days", days), span === days ? "selected" : "")))}</div><h3>一键备货</h3><p class="muted">当前：${S.preset || "尚未启用"}</p><div class="preset-options">${Object.keys(
    presets,
  )
    .map((name) =>
      btn(
        name + "预设",
        () => previewPreset(name),
        S.preset === name ? "selected" : "",
        ownerOnly(),
      ),
    )
    .join("")}</div></section></div>`;
};
function hatchBlock() {
  return S.egg
    ? "已有锁果中的蛋，先领取"
    : S.parentOut
      ? "亲代已取出，请先放回"
      : S.pets[4].hp <= 0 || S.pets[5].hp <= 0
        ? "亲代倒下，请先复活"
        : S.marriage && !S.authorized
          ? "等待队友授权双亲与幼崽归属"
          : S.bag.length >= 9
            ? "球袋已满，先将一只移入收藏"
            : shortage({
                [v.hatch === "normal" ? "蜂蜜" : "蜂王浆"]:
                  v.hatch === "normal" ? 3 : 1,
                空球: 1,
                ...(v.rainbow && v.hatch !== "normal" && S.pity < 9
                  ? { 彩虹宝石: 1 }
                  : {}),
              });
}
function startHatch() {
  const reason = hatchBlock();
  if (reason) return toast(reason);
  const advanced = v.hatch !== "normal",
    guaranteed = advanced && (S.pity >= 9 || !!v.rainbow),
    serial = ++S.hatchSerial;
  pay(
    {
      [advanced ? "蜂王浆" : "蜂蜜"]: advanced ? 1 : 3,
      空球: 1,
      ...(advanced && v.rainbow && S.pity < 9 ? { 彩虹宝石: 1 } : {}),
    },
    () => {
      const variant = advanced && (guaranteed || Math.random() < 0.1);
      S.egg = {
        parents: [4, 5],
        type: variant ? "冰火变种猎犬" : "火猎犬",
        traits: advanced
          ? [v.traitA || S.pets[4].traits[0], v.traitB || S.pets[5].traits[0]]
          : [v.traitA || S.pets[4].traits[0]],
        shiny: !!S.pets[4].shiny && Math.random() < 0.05,
        skill: v.inherit || "灶火掌勺",
        ready: Date.now() + 20000,
        serial,
        owner: "发起方",
        advanced,
      };
      S.pity = advanced ? (variant ? 0 : S.pity + 1) : S.pity;
      bubble("新的生命在巢里轻轻动了一下。开孵结果已锁定。");
    },
  );
}
function claimHatch() {
  const e = S.egg;
  if (!e || Date.now() < e.ready) return toast("小家伙还需要一点时间");
  if (S.bag.length >= 9) return toast("球袋已满，先腾出一个位置");
  const p = makePet("小火苗", e.type, 1, {
    baby: true,
    bond: 25,
    traits: [...e.traits],
    shiny: e.shiny,
    gear: "",
    learned: [e.skill],
    skills: [e.skill],
    place: "球内",
    xp: 0,
    dayXP: 0,
  });
  addPet(p);
  S.egg = null;
  toast("Lv.1 幼崽出生了！初亲密 25");
}
function switchTeam() {
  const team = [11, 7, 3],
    count = followCap(),
    selected = team.slice(0, count).map((i) => S.pets[i]);
  if (
    S.pets.some(
      (p) => p.place === "随行" && (p.combat || p.cooldown > Date.now()),
    )
  )
    return toast("先撤回脱战并等待冷却结束");
  if (
    S.relay ||
    followers().some((p) => p.cargo || Object.values(p.pack).some(Boolean))
  )
    return toast("随行伙伴带货，先在球袋预览卸货");
  if (
    selected.some(
      (p) =>
        p.hp <= 0 || p.cooldown > Date.now() || S.egg?.parents.includes(p.id),
    )
  )
    return toast("战阵伙伴倒下或正在孵化");
  const missing = selected.filter((p) => !S.bag.includes(p.id));
  const nextBag = S.bag.filter(
    (i) =>
      !followers().some((p) => p.id === i) || selected.some((p) => p.id === i),
  );
  if (nextBag.length + missing.length > 9)
    return toast("球袋容量不足，先存入收藏箱");
  followers().forEach((p) => {
    p.place = "收藏";
    p.revision++;
  });
  S.bag = [...new Set([...nextBag, ...selected.map((p) => p.id)])];
  selected.forEach((p) => {
    p.place = "随行";
    p.working = false;
    p.revision++;
    p.cooldown = Date.now() + 8000;
  });
  toast(`已切换 ${count} 宠战阵，随行 ${count}/${count}`);
}
function smeltEssence() {
  pay({ 噩梦燃料: 2, 活木: 1, 木炭: 4 }, () => {
    S.stock.地脉精华++;
  });
}
function maintainMine() {
  if (S.durability >= 100) return;
  pay({ 地脉精华: 1 }, () => {
    S.durability = Math.min(100, S.durability + 30);
  });
}
function regenerateMine() {
  if (S.durability < 10) {
    if (S.autoMine) maintainMine();
    if (S.durability < 10) return toast("矿脉耐久不足，先维护");
  }
  S.durability -= 10;
  S.stock.石头 += 12;
  if (S.autoMine && S.durability <= 70 && S.stock.地脉精华) maintainMine();
}
function nursery() {
  const e = S.egg;
  if (e?.ready > Date.now() && !dlg.open)
    tick = setTimeout(() => render(), 1000);
  return `<div class="nursery-layout"><section class="paper"><div class="section-heading"><h2>新的冒险，从一枚蛋开始。</h2>${tag("Lv.1 幼崽", "gold")}</div><div class="parents">${avatar(S.pets[4], "parent-art")}<span>＋</span>${avatar(S.pets[5], "parent-art")}<div><b>赤焰 × 霜爪</b><small>异色亲代提高后代异色率 · 亲密从 25 开始</small></div></div>${row(btn("普通 · 蜂蜜 ×3", set("hatch", "normal"), v.hatch === "normal" ? "selected" : "", e ? "开孵后不能更改" : ""), btn("高级 · 蜂王浆 ×1", set("hatch", "advanced"), v.hatch !== "normal" ? "selected" : "", e ? "开孵后不能更改" : ""))}<div class="inheritance"><h3>遗传预览</h3><p>普通选第一亲代 1 条特性；高级双亲各选 1 条，最多 2 条。</p>${row(...S.pets[4].traits.map((k) => btn("亲代一 · " + k, set("traitA", k), (v.traitA || S.pets[4].traits[0]) === k ? "selected" : "", e ? "结果已锁定" : "")), ...S.pets[5].traits.map((k) => btn("亲代二 · " + k, set("traitB", k), v.hatch !== "normal" ? "selected" : "", e ? "结果已锁定" : v.hatch === "normal" ? "高级可遗传第二条" : "")))}${row(...S.pets[4].learned.map((k) => btn("遗传技能 · " + k, set("inherit", k), (v.inherit || "灶火掌勺") === k ? "selected" : "", e ? "结果已锁定" : "")))}</div><div class="pity-card">${art("egg")}<div><b>冰火变种 · 高级孵化 10%</b><p>保底 ${S.pity}/10 · 第 10 次必出</p>${meter(S.pity, 10, "gold", "变种保底")}</div></div>${row(
    btn(
      "彩虹宝石必出：" + (v.rainbow ? "放入" : "未放入"),
      set("rainbow", !v.rainbow),
      "",
      e
        ? "结果已锁定"
        : S.pity >= 9
          ? "本次已保底，宝石会保留"
          : v.hatch === "normal"
            ? "仅高级孵化可用"
            : shortage({ 彩虹宝石: 1 }),
    ),
    btn(
      S.parentOut ? "放回亲代" : "取出亲代",
      change(() => {
        S.parentOut = !S.parentOut;
      }),
      "",
      e ? "孵化中亲代已锁定" : "",
    ),
  )}${
    e
      ? `<div class="locked-result"><b>开孵锁果 #${e.serial} · 归属 ${e.owner}</b><p>${e.type} · ${e.traits.join(" / ")} · 遗传 ${e.skill}</p>${row(
          primary(
            "领取幼崽",
            change(claimHatch),
            Date.now() < e.ready ? "等待孵化倒计时" : "",
          ),
          btn(
            "演示：快进孵化倒计时",
            change(() => {
              e.ready = Date.now() - 1;
            }),
          ),
        )}</div>`
      : row(primary("开始孵化 · 锁定结果", change(startHatch), hatchBlock()))
  }</section>${pane(
    "联机双人联姻",
    art("building-nursery", "feature-art"),
    note("队友授权双亲与幼崽归属后才能开孵。锁果后不能取出亲代或更改继承。"),
    btn(
      "双人联姻：" + (S.marriage ? "开" : "关"),
      change(() => {
        S.marriage = !S.marriage;
        S.authorized = false;
      }),
      "",
      e ? "孵化结果已锁定" : "",
    ),
    row(
      btn(
        "队友确认授权 · 幼崽归发起方",
        change(() => {
          S.authorized = true;
        }),
        "",
        !S.marriage
          ? "请先打开双人联姻"
          : e
            ? "已经锁果"
            : S.authorized
              ? "已授权"
              : "",
      ),
    ),
  )}</div>`;
}
function collection() {
  return pane(
    "为下一场冒险，换一队伙伴。",
    `<div class="element-filters">${btn("全部", set("element", ""), !v.element ? "selected" : "")}${Object.keys(
      elements,
    )
      .map((e) =>
        btn(
          badge({ type: "猪人", element: e }),
          set("element", e),
          v.element === e ? "selected" : "",
        ),
      )
      .join(
        "",
      )}</div><p class="muted">当前随行 ${followers().length}/${followCap()} · 营地 ${S.level}★ · 战阵随星级取前 1 / 2 / 3 宠。</p><div class="collection-grid">${S.pets
      .filter((p) => !v.element || elementOf(p) === v.element)
      .map(
        (p) =>
          `<article>${avatar(p)}<h3>${titleOf(p)}</h3><p>Lv.${p.level} · ${p.job} ${badge(p)}</p>${btn("详情卡", () => go("C01", { pet: p.id }), "small")}${btn(
            S.bag.includes(p.id) ? "存入收藏" : "取回球袋",
            change(() => {
              if (S.bag.includes(p.id)) {
                S.bag = S.bag.filter((i) => i !== p.id);
                p.place = "收藏";
                p.working = false;
                p.revision++;
              } else if (S.bag.length < 9) {
                S.bag.push(p.id);
                p.place = "球内";
              }
            }),
            "small",
            S.egg?.parents.includes(p.id)
              ? "亲代正在孵化"
              : p.combat
                ? "战斗中不能换阵"
                : p.cooldown > Date.now()
                  ? "收放冷却中"
                  : p.cargo || Object.values(p.pack).some(Boolean)
                    ? "先在球袋预览卸货"
                    : !S.bag.includes(p.id) && S.bag.length >= 9
                      ? "球袋已满"
                      : "",
          )}</article>`,
      )
      .join("")}</div>`,
    primary("秒切经典战阵 · 火攻 + 岩坦 + 奶蜂", change(switchTeam)),
  );
}
function ancientMine() {
  return `<div class="two-col">${pane(
    "远古再生矿脉",
    art("building-vein", "feature-art"),
    `<h3>耐久 ${S.durability}/100</h3>`,
    meter(S.durability, 100, "gold", "矿脉耐久"),
    note(
      "完整远古伪科学站旁集齐四季核心建造。每 3 天再生扣 10 耐久，石虾可自动开采。",
    ),
    row(
      btn("模拟 3 天再生与采矿", change(regenerateMine)),
      btn(
        "自动维护：" + (S.autoMine ? "开" : "关"),
        change(() => {
          S.autoMine = !S.autoMine;
        }),
      ),
    ),
  )}${pane("伙伴熔炉 · 地脉精华", art("building-smelt", "feature-art"), note("噩梦燃料 ×2 + 活木 ×1 + 木炭 ×4 → 地脉精华 ×1（恢复 30 耐久）"), row(primary("冶炼地脉精华", change(smeltEssence), shortage({ 噩梦燃料: 2, 活木: 1, 木炭: 4 })), btn("精华维护 +30", change(maintainMine), "", S.durability >= 100 ? "耐久已满" : shortage({ 地脉精华: 1 }))), tag("核心与紫宝石不会用于维护", "positive"))}</div>`;
}
pages.E02 = () => {
  debug("变种保底来到第 10 次", () => {
    S.pity = 9;
  });
  return (
    tabs("sub", ["孵化巢", "收藏箱秒切战阵", "远古再生矿脉"]) +
    [nursery, collection, ancientMine][v.sub || 0]()
  );
};
