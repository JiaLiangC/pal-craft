function woodBlock(n) {
  const b = S.boxes[0];
  if (!b.allow) return b.name + "未授权收货";
  if (b.kind !== "木材") return "收货类别不符";
  if (S.stock.木头 + n > b.max) return b.name + "已满";
  return "";
}
function storeWood(n) {
  S.stock.木头 += n;
  S.received += n;
}
function handoffBlock() {
  const b = S.boxes[3];
  if (!S.relay) return "中转箱无货";
  if (!b.allow || b.kind !== "木材") return "中转箱未授权或类别不符";
  return woodBlock(S.relay) || campBlock(1);
}
function handoff() {
  const reason = handoffBlock();
  if (reason) return toast(reason);
  const [pig, ox] = [S.pets[S.hauler], S.pets[1]];
  storeWood(S.relay);
  S.relay = 0;
  S.relayBatches = (S.relayBatches || 0) + 1;
  ox.action = "交接完成 · 已入库";
  if (
    !campBlock(S.hauler) &&
    pig.working &&
    S.orders[S.hauler]?.orderId === S.relayOrderId
  ) {
    pig.action = ox.action;
    pig.sanity = Math.min(100, pig.sanity + 4);
  }
  ox.sanity = Math.min(100, ox.sanity + 4);
  if (!S.team) {
    S.fame += 10;
    S.team = pig.name;
    S.history.push("黄金伐木队 · " + pig.name + "与大壮");
  }
  discover("黄金林场");
  bubble("★ 黄金伐木队！" + pig.name + "与大壮 · 交接装卸 +25%", pig);
}
function dispatchBlock(i) {
  const p = S.pets[i];
  return (
    breedingReason(i) ||
    battleReason(p) ||
    (!p.hp || p.place === "收藏"
      ? "请先复活或取出伙伴"
      : combat(p)
        ? "仅生活伙伴可派工"
        : "")
  );
}
function currentOrder() {
  const order = S.orders[v.pet];
  return (
    v.running &&
    !!v.orderId &&
    !!order &&
    ["orderId", "job", "north", "relay"].every(
      (key) => order[key] === v[key],
    ) &&
    !campBlock(v.pet) &&
    pet().working &&
    pet().job === order.job &&
    pet().area === order.north
  );
}
function runOrder({ job, north, relay }) {
  const reason = dispatchBlock(v.pet);
  if (reason) return toast(reason);
  Object.assign(v, { step: 3, job, north, relay, running: false });
  if (job !== pet().job || (job === "伐木" && orderBlock(relay)))
    return render();
  if (!movePet(v.pet, "营地", "已出发 · " + job, { working: true, north }))
    return;
  v.orderId = ++S.nextOrderId;
  S.orders[v.pet] = { job, north, relay, orderId: v.orderId };
  const route = S.offscreenRoutes.find((r) => r.pet === v.pet);
  if (route) {
    route.orderId = v.orderId;
    route.verified = false;
  }
  v.running = true;
  render();
}
function collect() {
  if (!currentOrder() || v.job !== "伐木")
    return toast("派工已失效，请重新开工");
  const route = S.offscreenRoutes.find((r) => r.pet === v.pet);
  const n = Math.min(
    12,
    S.plans.木头[1] - S.stock.木头,
    route?.remaining ?? Infinity,
    (route?.tool ?? Infinity) * 4,
  );
  if (n <= 0 || S.relay || orderBlock(v.relay)) return;
  pet().deliveries = (pet().deliveries || 0) + n;
  useMove(pet(), pet().core);
  if (pet().free) useMove(pet(), pet().free);
  gainXP(pet(), "work", 4);
  gainXP(pet(), "contribution", 4);
  if (route) {
    route.verified = true;
    route.remaining -= n;
    route.tool -= Math.ceil(n / 4);
  }
  if (v.relay) {
    S.relay = n;
    S.hauler = v.pet;
    S.relayOrderId = v.orderId;
    pet().action = "等待大壮交接";
  } else {
    storeWood(n);
    pet().action = "自送已入库";
  }
}
function orderBlock(relay) {
  const b = S.boxes[3];
  if (relay && (!b.allow || b.kind !== "木材" || b.max < 12))
    return "中转箱未授权或容量、类别不符";
  return woodBlock(
    S.relay || Math.min(12, Math.max(0, S.plans.木头[1] - S.stock.木头)),
  );
}
pages.D01 = () => {
  const i = v.pet,
    p = pet(),
    step = v.step || 0,
    last = S.orders[i],
    job = v.job || p.job;
  const relay = v.north && v.relay && job === "伐木";
  const transit = S.boxes[3],
    target = S.boxes[0];
  const blocked = job === "伐木" ? orderBlock(relay) : "";
  const delivery = (useRelay) =>
    change(() => {
      v.relay = useRelay;
      v.running = false;
    });
  debug(
    "模拟中转未授权",
    change(() => (transit.allow = false)),
  );
  const crumbs = row(
    ...[
      titleOf(p),
      job,
      v.north ? S.sign : "基地",
      relay ? "木箱交接" : "自送",
    ].map((k, j) =>
      btn(
        j + 1 + ". " + k,
        change(() => {
          v.step = j;
          v.running = false;
        }),
        j === step ? "active" : "",
      ),
    ),
  );
  const choose = (key, value) =>
    change(() => {
      v[key] = value;
      v.step = step + 1;
    });
  const choices = [
    () =>
      row(
        ...S.pets.flatMap((a, j) =>
          combat(a) || !a.hp || a.place === "收藏"
            ? []
            : [
                btn(
                  avatar(a, "icon") + titleOf(a) + " · " + a.job,
                  change(() => {
                    v.pet = j;
                    v.job = a.job;
                    v.step = 1;
                  }),
                  "",
                  dispatchBlock(j),
                ),
              ],
        ),
      ),
    () =>
      row(
        btn(job, choose("job", p.job)),
        btn("自动分工 · " + p.job, choose("job", p.job)),
      ),
    () =>
      row(
        btn("基地范围 · 25 格 · 成熟树 14", choose("north", false)),
        btn(S.sign + " · 西北 32 格 · 成熟树 26", choose("north", true)),
        btn("木牌改名", () => edit("木牌改名", S, "sign"), "", ownerOnly()),
      ),
    () =>
      row(
        btn("采集自送回基地", delivery(false), relay ? "" : "active"),
        v.north && job === "伐木"
          ? btn(
              "野外中转箱交接 · 大壮运输",
              delivery(true),
              relay ? "active" : "",
            )
          : "",
        primary(
          "确认开工",
          () => runOrder({ job, north: !!v.north, relay: !!relay }),
          dispatchBlock(i) || blocked,
        ),
      ),
  ];
  const batch = Math.min(12, S.plans.木头[1] - S.stock.木头);
  const full = batch <= 0;
  return (
    crumbs +
    pane(
      ["谁去工作？", "做什么？", "去哪里作业？", "送到哪里？"][step],
      last
        ? btn(
            "继续上次工作 · " +
              (last.north ? S.sign : "基地") +
              last.job +
              " → " +
              (last.relay ? "木箱交接" : "自送"),
            () => runOrder(last),
            "",
            dispatchBlock(i),
          )
        : "",
      choices[step](),
    ) +
    grid(
      pane(
        "作业回执",
        identity(p),
        note(
          v.running && !currentOrder() ? "派工已失效，请重新开工" : p.action,
        ),
        currentOrder() && job === "伐木"
          ? full && !S.relay
            ? note("库存达标 · 休息待机")
            : primary(
                relay ? "模拟采集 · 存入中转箱" : "模拟采集并自送",
                change(collect),
                blocked || (S.relay ? "先完成交接" : ""),
              )
          : "",
        blocked
          ? row(
              "受阻 · " + blocked,
              btn(
                "处理收货箱",
                jumpTo("D02", { box: blocked.startsWith("中转") ? 3 : 0 }),
              ),
            )
          : "",
      ),
      pane(
        "中转路线 · " + S.sign,
        line(transit.name + " → " + target.name, "在途 " + S.relay + " 根"),
        line("今日实收", S.received + " 根"),
        S.relay
          ? primary("大壮搬运 · 完成交接", change(handoff), handoffBlock())
          : "",
        S.team
          ? note("★ 黄金伐木队共鸣 · 黄金林场装卸 +25%") +
              btn("查看大世界冒泡", "A03")
          : "",
        row(btn("仓储", "D02"), btn("大型林场", "F01")),
      ),
    ) +
    offscreenPanel()
  );
};
pages.D02 = () => {
  const i = v.box || 0,
    b = S.boxes[i],
    locked = ownerOnly();
  debug(
    "模拟成员身份",
    change(() => (S.member = true)),
  );
  const limit = (key, label) =>
    line(
      label,
      row(
        ...[-5, 5].map((d) =>
          btn(
            (d > 0 ? "+" : "") + d,
            change(() => (b[key] += d)),
            "",
            locked ||
              (b[key] + d < 0 ||
              (key === "min" ? b.min + d > b.max : b.max + d < b.min)
                ? "超出范围"
                : ""),
          ),
        ),
        String(b[key]),
      ),
    );
  return split(
    pane(
      "仓库物资",
      S.boxes
        .map((a, j) =>
          btn(
            art(j === 3 ? "workpost" : "storage") + a.name + " · " + a.type,
            set("box", j),
            i === j ? "active" : "",
          ),
        )
        .join(""),
      btn("成员权限", "B03"),
    ),
    pane(
      b.name,
      line(b.type, "收货 · " + b.kind),
      row(
        ...["木材", "石头", "食材", "补给"].map((k) =>
          btn(
            k,
            change(() => (b.kind = k)),
            b.kind === k ? "active" : "",
            locked,
          ),
        ),
      ),
      row(
        btn(
          (i === 3 ? "中转交接授权" : "自动取用") +
            " · " +
            (b.allow ? "开" : "关"),
          change(() => (b.allow = !b.allow)),
          "",
          locked,
        ),
        btn("现场改名", () => edit("现场改名", b, "name"), "", locked),
      ),
      btn("数量限制 · 保留底线 / 上限", set("limits", !v.limits)),
      v.limits ? limit("min", "保留底线") + limit("max", "库存上限") : "",
      note(
        [
          "木头 " + S.stock.木头,
          "肉丸 " + S.stock.肉丸 + " · 浆果 " + S.stock.浆果,
          "战备 " + S.stock.战备 + " · 饲料 " + S.stock.饲料,
          "在途 " + S.relay,
        ][i],
      ),
    ) +
      pane(
        "浣猫样品拾取清单",
        btn(
          "照样品捡 · " + (S.pick ? "开" : "关"),
          change(() => (S.pick = !S.pick)),
          "",
          locked,
        ),
        row(
          ...["松果", "木头", "石头", "浆果"].map((k) => {
            const has = S.samples.includes(k);
            return btn(
              k,
              change(
                () =>
                  (S.samples = has
                    ? S.samples.filter((x) => x !== k)
                    : [...S.samples, k]),
              ),
              has ? "active" : "",
              locked,
            );
          }),
        ),
        note("清空箱子后仍保留清单。"),
        btn("返回派工", "D01"),
      ),
  );
};
function stockBox(k) {
  if (k === "木头") return 0;
  if (["肉丸", "肉", "蜂蜜", "浆果", "香气冰淇淋"].includes(k)) return 1;
  return 2;
}
function reserveBlock(cost) {
  for (const [k, n] of Object.entries(cost)) {
    const box = S.boxes[stockBox(k)];
    if (!box.allow) return box.name + "未授权取用";
    if (n > available(k)) return k + "不足或低于保留底线 " + box.min;
  }
  return "";
}
function available(k, i = stockBox(k)) {
  const b = S.boxes[i];
  return b.allow ? Math.max(0, (S.stock[k] || 0) - b.min) : 0;
}
function offscreenSignature() {
  return JSON.stringify({
    stock: S.stock,
    boxes: S.boxes,
    orders: S.orders,
    routes: S.offscreenRoutes,
    plans: S.plans,
    imprint: S.imprint,
    relay: S.relay,
    received: S.received,
    pets: S.pets.map((p) => [
      p.place,
      p.revision,
      p.working,
      p.hp,
      p.inCombat,
      p.job,
      p.area,
      p.cargo,
    ]),
  });
}
function offscreenRelayBlock(order) {
  if (!order?.relay) return "";
  const box = S.boxes[3];
  return (
    campBlock(1) ||
    (!S.pets[1].working ? "运输牛未在岗" : "") ||
    battleReason(S.pets[1]) ||
    (!box.allow || box.kind !== "木材" || box.max - box.min <= 0
      ? "中转箱未授权或有效交接空间不足"
      : "")
  );
}
function simulateOffscreen(days = 1) {
  if (ownerOnly() || S.offscreen) return;
  const stock = { ...S.stock },
    routes = structuredClone(S.offscreenRoutes);
  const result = {
    days,
    signature: offscreenSignature(),
    stock,
    routes,
    received: 0,
    stops: [],
    ticks: 0,
  };
  const stopped = new Set();
  for (let time = 0; time < days; time += 0.5) {
    result.ticks++;
    // Shared haulers incur upkeep once per half-day, only after a successful batch.
    const maintained = new Set();
    for (const r of routes) {
      if (stopped.has(r.pet)) continue;
      const p = S.pets[r.pet],
        order = S.orders[r.pet],
        box = S.boxes[0];
      const stop = (reason) => {
        stopped.add(r.pet);
        result.stops.push(p.name + "：" + reason + "，立即截断停算");
      };
      const reason =
        campBlock(r.pet) ||
        (!r.verified ||
        r.blocked ||
        !p.working ||
        order?.job !== "伐木" ||
        order.orderId !== r.orderId ||
        p.area !== order.north
          ? r.blocked || "路线未经验证或已变更"
          : "") ||
        battleReason(p) ||
        (S.relay ? "尚有在途货物，路线受阻" : "") ||
        (!box.allow || box.kind !== "木材" ? "收货箱未授权或类别不符" : "");
      const relayReason = offscreenRelayBlock(order);
      if (reason || relayReason) {
        stop(reason || relayReason);
        continue;
      }
      const history = r.history.slice(-3);
      const rate =
        history.length === 3
          ? (history.reduce((a, b) => a + b, 0) / 3) * 0.85
          : r.baseRate * 0.7;
      const duration = Math.min(0.5, days - time);
      const wanted = Math.floor(rate * duration);
      const room = Math.max(0, Math.min(box.max, S.plans.木头[1]) - stock.木头);
      if (!room) {
        stop("仓满或库存达到上限");
        continue;
      }
      const relayRoom = order.relay
        ? S.boxes[3].max - S.boxes[3].min
        : Infinity;
      let n = Math.min(wanted, room, relayRoom, r.remaining, r.tool * 4);
      if (!n) {
        stop("成熟树可采余量或工具耐久不足");
        continue;
      }
      const participants = [
        ...new Set([r.pet, ...(order.relay ? [1] : [])]),
      ].filter((i) => !maintained.has(i));
      const upkeep = duration * participants.length;
      const costs = (amount) => ({
        饲料: upkeep,
        松果: Math.ceil(amount / 12),
        ...(S.imprint ? { 木头: 2 * upkeep, 石头: upkeep, 燧石: upkeep } : {}),
      });
      const enough = (cost) =>
        Object.entries(cost).every(
          ([k, q]) =>
            S.boxes[stockBox(k)].allow &&
            stock[k] - q >= S.boxes[stockBox(k)].min,
        );
      while (n > 0 && !enough(costs(n))) n--;
      if (!n) {
        stop("缺料或原料触及仓库保留底线（口粮/树种/超频耗材）");
        continue;
      }
      for (const [k, q] of Object.entries(costs(n))) stock[k] -= q;
      participants.forEach((i) => maintained.add(i));
      stock.木头 += n;
      r.remaining -= n;
      r.tool -= Math.ceil(n / 4);
      result.received += n;
      if (n < wanted || stock.木头 >= Math.min(box.max, S.plans.木头[1]))
        stop(
          n === relayRoom
            ? "中转箱有效交接空间不足"
            : room <= wanted
              ? "仓满或库存达到上限"
              : "缺料、工具或成熟树余量不足",
        );
    }
    if (stopped.size === routes.length) break;
  }
  S.offscreen = result;
}
function returnToCamp() {
  const result = S.offscreen;
  if (!result || ownerOnly()) return;
  const relayReason = result.routes
    .map((r) => offscreenRelayBlock(S.orders[r.pet]))
    .find(Boolean);
  if (relayReason || result.signature !== offscreenSignature()) {
    S.offscreenSummary =
      "摘要已取消：" +
      (relayReason
        ? relayReason + "，立即截断停算；"
        : "仓储、授权或派工发生变化，") +
      "库存与实收均未提交，请重新模拟";
    S.offscreenError = true;
  } else {
    S.stock = result.stock;
    S.offscreenRoutes = result.routes;
    S.received += result.received;
    S.offscreenSummary =
      "外出 " +
      result.days +
      " 天离屏摘要：黄金林场入库木头 +" +
      result.received +
      "；" +
      (result.stops.join("；") || "路线通畅，回营原子入库完成");
    S.offscreenError = !!result.stops.length;
    S.history.push(S.offscreenSummary);
  }
  S.offscreen = null;
}
function offscreenPanel() {
  const routes = S.offscreenRoutes;
  return pane(
    "离屏（EntitySleep）摘要结算",
    note(
      "离营超过 60 格后停止实体 AI 与寻路，不保活实体。每 0.5 天结算；近 3 日实测均值 ×0.85（样本不足按基础 ×0.7）；核对授权、原料、树种、工具与成熟树可采余量，仓满或缺料即停。",
    ),
    ...routes.map((r) =>
      line(
        S.pets[r.pet].name + " · 已登记林场路线",
        "近三日实收 " +
          (r.history.join("/") || "样本不足") +
          " · 可采余量 " +
          r.remaining +
          " · 工具耐久 " +
          r.tool,
      ),
    ),
    row(
      primary(
        "模拟离营 1 天（EntitySleep 离屏结算）",
        change(() => simulateOffscreen(1)),
        ownerOnly() || (S.offscreen ? "请先回营结算" : ""),
      ),
      S.offscreen
        ? primary(
            "回营 · 原子写入仓库与实收",
            change(returnToCamp),
            ownerOnly(),
          )
        : "",
    ),
    S.offscreen
      ? note(
          "离屏暂存 · 半日摘要 " +
            S.offscreen.ticks +
            " 次 · 待入库木头 +" +
            S.offscreen.received +
            "（仓库与实收尚未写入）",
        ) +
          S.offscreen.stops.map((s) => '<p class="red">' + s + "</p>").join("")
      : "",
    S.offscreenSummary
      ? '<p class="' +
          (S.offscreenError ? "red" : "") +
          '">' +
          S.offscreenSummary +
          "</p>"
      : "",
  );
}
function forecast() {
  const followers = S.pets.filter(
    (p) => combat(p) && p.place === "随行" && p.hp,
  );
  const fighters = followers.length;
  const workers = S.pets.filter(
    (p) => p.place === "营地" && p.working && !combat(p) && p.hp,
  ).length;
  const days = S.days || 5,
    rate =
      [0, 1, 1.5][S.mobilize] *
      followers.reduce((n, p) => n + (p.inCombat ? 2 : 1.5), 0);
  const food = (available("肉丸", 1) * 3 + available("浆果", 1)) / 5;
  const stock = available("战备", 2),
    arms = rate ? stock / rate : Infinity;
  const need = Math.ceil(days * rate);
  const work =
    S.imprint && workers
      ? Math.min(available("木头", 0) / 2, S.stock.石头, S.stock.燧石) / workers
      : Infinity;
  const min = Math.min(arms, food, work);
  return {
    days,
    rate,
    food,
    stock,
    arms,
    need,
    work,
    fighters,
    workers,
    summary:
      (min === arms ? "战备" : min === food ? "口粮" : "铭印") +
      "可撑 " +
      min.toFixed(1) +
      " 天",
  };
}
function prediction() {
  const { days, rate, food, stock, arms, need, work, summary } = forecast();
  const supply = S.boxes[2];
  const gap = need ? Math.max(0, supply.min + need - S.stock.战备) : 0;
  return pane(
    "换季试算 · " + summary,
    row(
      ...[3, 5, 15].map((d) =>
        btn(
          (d === 15 ? "全冬 " : "") + d + " 天",
          change(() => (S.days = d)),
          days === d ? "active" : "",
        ),
      ),
    ),
    line(
      "战备日耗 " + rate + " 份",
      rate ? "可撑 " + arms.toFixed(1) + " 天" : "休整 · 零消耗",
    ),
    line(
      days + " 天需 " + need + " 份",
      "获准实存 " + stock + " · 缺 " + gap + " 份",
    ),
    line(
      "口粮 · 近三日平均 5 份/天",
      food.toFixed(1) +
        " 天 · 缺 " +
        Math.max(0, Math.ceil((days - food) * 5)) +
        " 份",
    ),
    line(
      "勤作铭印",
      !S.imprint
        ? "已关闭"
        : Number.isFinite(work)
          ? work.toFixed(1) + " 天"
          : "待机 · 零消耗",
    ),
    note("不计在途和未授权库存。肉丸折 3 份，优先吃临期料理。"),
    row(
      !supply.allow
        ? btn("去授权补给仓", jumpTo("D02", { box: 2 }))
        : primary(
            "追加生产 +" + gap,
            change(() => {
              if (!supply.allow) return toast("请先授权补给仓");
              S.plans.战备[1] = Math.max(
                S.plans.战备[1],
                supply.min + forecast().need,
              );
              v.product = 3;
            }),
            gap ? "" : "已满足",
          ),
      btn("关闭超频 / 节流", "E01"),
    ),
  );
}

const recipes = {
  肉丸: { 肉: 1, 浆果: 3 },
  木头: {},
  饲料: { 浆果: 2 },
  战备: { 木头: 2, 石头: 1, 草: 2 },
};
const production = {
  肉丸: { box: 1, kind: "食材", worker: 6, station: "乡村厨房" },
  木头: { box: 0, kind: "木材", worker: 0, station: "成熟林区" },
  饲料: { box: 2, kind: "补给", worker: 6, station: "补给台" },
  战备: { box: 2, kind: "补给", worker: 1, station: "补给台" },
};
function productionBlock(key, n) {
  const { box, kind, worker } = production[key],
    b = S.boxes[box];
  if (!n || S.stock[key] + n > S.plans[key][1]) return "已达上限";
  if (b.kind !== kind) return b.name + "收货类别须为" + kind;
  if (S.stock[key] + n > b.max) return b.name + "容量不足";
  return campBlock(worker);
}
function productCard(key) {
  const [lo, hi] = S.plans[key],
    amount = S.stock[key];
  const { worker, station, box } = production[key];
  const n = Math.max(0, Math.min(hi - amount, key === "木头" ? 12 : 5));
  const cost = Object.fromEntries(
    Object.entries(recipes[key]).map(([k, v]) => [k, n * v]),
  );
  const needs = Object.keys(cost);
  const miss = needs.filter((k) => available(k) < cost[k]);
  const auth = needs.find((k) => !S.boxes[stockBox(k)].allow);
  const blocked = productionBlock(key, n);
  const adjust = (i, d) =>
    btn(
      (d > 0 ? "+" : "") + d,
      change(() => (S.plans[key][i] += d)),
      "",
      i
        ? hi + d <= lo
          ? "须高于下限"
          : ""
        : lo + d < 0 || lo + d >= hi
          ? "下限越界"
          : "",
      "plan-" + key + "-" + i + "-" + d,
    );
  return pane(
    key + " · 实存 " + amount,
    line(
      amount < lo ? "自动补货" : "低于开工",
      row(adjust(0, -1), String(lo), adjust(0, 1)),
    ),
    line("达到停工", row(adjust(1, -1), String(hi), adjust(1, 1))),
    note(
      S.pets[worker].name +
        " · " +
        station +
        " → " +
        S.boxes[box].name +
        "　" +
        costText(cost),
    ),
    blocked ? note(blocked) + btn("检查仓库", jumpTo("D02", { box })) : "",
    !blocked && auth
      ? btn("授权取用", jumpTo("D02", { box: stockBox(auth) }))
      : !blocked && miss.length
        ? btn(
            "缺料 · 补足 " + miss.join("、"),
            change(() => {
              for (const k of miss)
                S.stock[k] = S.boxes[stockBox(k)].min + cost[k];
            }),
          )
        : primary(
            n ? "执行一批 " + key + " ×" + n : "达标休息",
            pay(
              cost,
              () => {
                if (key === "木头") storeWood(n);
                else S.stock[key] += n;
                if (key === "肉丸") {
                  S.cooked += n;
                  bubble("乡村厨房 · 营地香气", S.pets[worker]);
                }
              },
              () => productionBlock(key, n) || reserveBlock(cost),
            ),
            blocked || reserveBlock(cost),
          ),
  );
}
pages.D03 = () => {
  const presets = ["开荒", "过冬", "出征"],
    products = Object.keys(recipes);
  const plan = [
    [
      [4, 10],
      [40, 80],
      [8, 16],
      [6, 12],
    ],
    [
      [8, 20],
      [60, 100],
      [16, 32],
      [16, 24],
    ],
    [
      [4, 12],
      [40, 80],
      [12, 24],
      [25, 40],
    ],
  ][v.preset || 0];
  debug(
    "模拟厨房缺料",
    change(() => (S.stock.肉 = 0)),
  );
  return (
    pane(
      "一键预设 · " + (S.preset || "未启用"),
      tabs("preset", presets),
      note(products.map((k, i) => k + " " + plan[i].join(" → ")).join("　")),
      btn(
        "启用预设",
        change(() => {
          S.preset = presets[v.preset || 0];
          products.forEach((k, i) => (S.plans[k] = plan[i]));
        }),
      ),
    ) +
    split(
      tabs("product", products) + productCard(products[v.product || 0]),
      prediction(),
    )
  );
};
pages.E01 = () => {
  const f = forecast();
  debug(
    "战备耗尽",
    change(() => (S.stock.战备 = 0)),
  );
  return grid(
    pane(
      "第一层 · 基础日常层",
      row(art("building-feeder", "portrait"), art("building-bed", "portrait")),
      note("食槽 + 宠物窝 · 零维护包，照常工作与休息。"),
      line(
        "肉丸 " + S.stock.肉丸 + " · 浆果 " + S.stock.浆果,
        "口粮 " + f.food.toFixed(1) + " 天",
      ),
      line(
        "补给台生产目标",
        "饲料 " +
          S.stock.饲料 +
          "/" +
          S.plans.饲料[1] +
          " · 战备 " +
          S.stock.战备 +
          "/" +
          S.plans.战备[1],
      ),
      btn("生产计划", "D03"),
    ),
    pane(
      "第二层 · 高阶超频层",
      primary(
        "勤作铭印 · " + (S.imprint ? "一键暂停省料" : "开启超频"),
        change(() => (S.imprint = !S.imprint)),
      ),
      note(
        S.imprint
          ? `${f.workers} 只在岗 · 日耗木头 ${2 * f.workers}、石头 ${f.workers}、燧石 ${f.workers}`
          : "已关闭 · 日耗 0",
      ),
      line("战备动员", f.fighters + " 只随行 · 日耗 " + f.rate + " 份"),
      row(
        ...["休整", "常规", "加强"].map((k, j) =>
          btn(
            k,
            change(() => (S.mobilize = j)),
            S.mobilize === j ? "active" : "",
          ),
        ),
      ),
      note(
        (f.arms < 1 || f.work < 1 ? "补给不足，已暂停对应加成。" : "") +
          "缺供平滑退回基础能力，无惩罚。",
      ),
      btn("收藏换阵", "E03"),
    ),
  );
};
pages.E02 = () => {
  const advanced = !v.honey,
    a = S.pets[6],
    b = S.pets[7],
    gem = advanced && v.gem && S.pity < 9;
  const cost = advanced
    ? { 蜂王浆: 1, ...(gem ? { 彩虹宝石: 1 } : {}) }
    : { 蜂蜜: 3 };
  const breedingCheck = () =>
    (S.egg ? "孵化已启动，双亲与后代已锁定" : "") ||
    (!a.hp || !b.hp ? "双亲需存活" : "") ||
    battleReason(a) ||
    battleReason(b) ||
    (v.marriage && (!v.consentA || !v.consentB)
      ? "双人联姻需两位玩家分别确认授权"
      : "") ||
    shortage(cost);
  debug(
    "下一次变种保底",
    change(() => (S.pity = 9)),
  );
  if (S.egg)
    return pane(
      "双亲已锁定 · 孵化中",
      identity(S.egg),
      attributes(S.egg),
      note("遗传蛋招式 · " + S.egg.egg + "　结果已锁定"),
      note(
        "Lv.1 幼崽 · 初始信赖 25 · 归属 " +
          S.egg.owner +
          (S.egg.marriage ? " · 双人联姻授权已锁定" : ""),
      ),
      primary(
        "快进并领取幼崽",
        () => {
          if (fullBag()) return toast(fullBag());
          const pet = addToBag(S.egg);
          delete S.egg.parents;
          S.egg = null;
          go("C01", { pet });
        },
        S.bag.length >= 9 ? "九格已满，先存入收藏箱" : "",
      ),
      btn("收藏箱", "E03"),
    );
  const selected = [
    a.attributes[v.mother || 0],
    ...(advanced ? [b.attributes[v.father || 0]] : []),
  ];
  return (
    tabs("honey", ["高级 · 蜂王浆 ×1", "普通 · 蜂蜜 ×3"]) +
    pane(
      "联机 · 双人联姻孵化",
      note(
        "同基地两位玩家各出一位亲代，分别确认授权并在启动前约定幼崽归属；启动后原子锁定双亲、材料、后代与归属，读档不重掷。",
      ),
      btn(
        "双人联姻孵化 · " + (v.marriage ? "开" : "关"),
        set("marriage", !v.marriage),
      ),
      v.marriage
        ? row(
            btn(
              "阿明授权火猎犬 · " + (v.consentA ? "已确认" : "未确认"),
              set("consentA", !v.consentA),
            ),
            btn(
              "小兰授权冰猎犬 · " + (v.consentB ? "已确认" : "未确认"),
              set("consentB", !v.consentB),
            ),
            btn(
              "幼崽归属 · " + (v.childOwner ? "小兰" : "阿明"),
              set("childOwner", !v.childOwner),
            ),
          )
        : "",
    ) +
    grid(
      ...[a, b].map((p, i) =>
        pane(
          "亲代 " + (i + 1),
          identity(p),
          i && !advanced
            ? note("普通档只选第一亲代 1 条")
            : tabs(i ? "father" : "mother", p.attributes),
        ),
      ),
    ) +
    pane(
      "★ 异色传承 · 亲代含异色，后代概率提升",
      line("遗传词条", selected.join(" · ")),
      note("遗传蛋招式 · 有机会继承碎冰重击，变种继承兼容的节衣缩食"),
      advanced
        ? row(
            "冰火变种猎犬 10% · 保底 " + S.pity + "/10",
            S.pity === 9
              ? "本次保底，不消耗宝石"
              : btn(
                  "投入彩虹宝石确保变种",
                  set("gem", !gem),
                  gem ? "active" : "",
                ),
          )
        : "",
      note(costText(cost)),
      primary(
        "开始孵化",
        pay(
          cost,
          () => {
            const variant =
              advanced && (gem || S.pity === 9 || Math.random() < 0.1);
            if (advanced) S.pity = variant ? 0 : S.pity + 1;
            const role = variant ? "温控" : "牵制";
            const egg = (variant ? a : b).library.find(
              (k) =>
                !incompatibleMove(
                  { job: role, type: variant ? "冰火变种猎犬" : "冰猎犬" },
                  k,
                ),
            );
            S.egg = companion(
              "小霜" + S.pets.length,
              variant ? "冰火变种猎犬" : "冰猎犬",
              1,
              role,
              variant ? "双温调律" : "寒流吐息",
              egg ? [egg] : [],
              "好奇",
              selected,
              "球内",
              Math.random() <
                (a.star && b.star
                  ? 1 / 16
                  : a.star || b.star
                    ? 1 / 40
                    : 1 / 200),
            );
            S.egg.egg = egg || "未遗传";
            S.egg.origin = "幼崽";
            S.egg.dailyXP = { work: 0, contribution: 0, goal: 0 };
            S.egg.owner = v.marriage && v.childOwner ? "小兰" : "阿明";
            S.egg.marriage = !!v.marriage;
            S.egg.parents = [S.pets.indexOf(a), S.pets.indexOf(b)];
            for (const id of S.egg.parents) {
              S.pets[id].working = false;
              if (S.orders[id]) S.orders[id].orderId = null;
            }
          },
          breedingCheck,
        ),
        breedingCheck(),
      ),
    )
  );
};
function miningBlock(auto) {
  if (S.durability < 10) return "矿脉休眠";
  if (
    auto &&
    !S.pets.some(
      (p, i) =>
        p.type === "石虾" && p.job === "采矿" && p.evolved && !campBlock(i),
    )
  )
    return "需要营地内采矿 III 石虾";
  return "";
}
function mineBatch(auto) {
  const reason = miningBlock(auto);
  if (reason) return toast(reason);
  S.stock.石头 += 8;
  S.stock.燧石 += 3;
  S.durability -= 10;
  if (S.auto && S.durability <= 70 && available("地脉精华") >= 1) {
    S.stock.地脉精华--;
    S.durability += 30;
  }
}
function mine() {
  const cost = { 噩梦燃料: 2, 活木: 1, 木炭: 4 };
  const durability = S.durability;
  return pane(
    "伙伴熔炉 & 远古再生矿脉",
    row(art("building-vein", "portrait"), art("building-smelt", "portrait")),
    line("耐久 " + durability + "/100", "地脉精华 " + S.stock.地脉精华),
    meter(durability, 100),
    note(costText(cost)),
    btn(
      "冶炼地脉精华",
      pay(cost, () => {
        S.stock.地脉精华++;
        discover("炉火工坊");
      }),
      "",
      shortage(cost),
    ),
    row(
      ...Object.entries({
        噩梦燃料: 5,
        地脉精华: 30,
        紫宝石: 40,
        寒冬核心: 100,
      }).map(([key, n]) =>
        btn(
          key + " +" + n,
          () => {
            const apply = pay(
              { [key]: 1 },
              () => (S.durability = Math.min(100, durability + n)),
            );
            if (n >= 40)
              popup("使用 " + key + " ×1？", primary("确认维护", apply));
            else apply();
          },
          "",
          durability === 100 ? "耐久已满" : shortage({ [key]: 1 }),
        ),
      ),
    ),
    row(
      btn(
        "自动维护 · 仅用地脉精华 " + (S.auto ? "开" : "关"),
        change(() => (S.auto = !S.auto)),
      ),
      btn(
        "玩家手采 · 采尽并快进 3 天",
        change(() => mineBatch(false)),
        "",
        miningBlock(false),
      ),
      btn(
        "自动采矿" + (miningBlock(true) ? " · " + miningBlock(true) : ""),
        change(() => mineBatch(true)),
        "",
        miningBlock(true),
      ),
    ),
  );
}
pages.E03 = () => {
  debug(
    "矿脉耐久降至 10",
    change(() => {
      S.durability = 10;
      v.facility = 1;
    }),
  );
  const header = tabs("facility", ["私人收藏箱 · 换阵", "伙伴熔炉与远古矿脉"]);
  if (v.facility) return header + mine();
  const types = ["全部", "火焰", "寒冰", "雷电", "暗影", "自然", "重甲"];
  const jobs = ["全部职业", ...new Set(S.pets.map((p) => p.job))];
  const cards = S.pets.flatMap((p, i) => {
    if (
      (v.eco && !ecoOf(p).includes(types[v.eco])) ||
      (v.star && !p.star) ||
      (v.jobFilter && p.job !== jobs[v.jobFilter])
    )
      return [];
    const stored = p.place === "收藏";
    const block = () =>
      breedingReason(i) ||
      battleReason(p) ||
      (p.locked
        ? "请先解锁"
        : !p.hp
          ? "先复活"
          : p.cargo
            ? "先卸货"
            : stored
              ? fullBag(i) ||
                (combat(p) && countPlace("随行") >= followCap()
                  ? "随行已满（上限 " + followCap() + " 只）"
                  : "")
              : "");
    return [
      pane(
        titleOf(p) + " · " + p.place,
        identity(p),
        note(loadout(p)),
        row(
          btn(
            stored ? "一键取出换阵" : "存入收藏箱",
            change(() => {
              const reason = block();
              if (reason) return toast(reason);
              const place = stored ? (combat(p) ? "随行" : "球内") : "收藏";
              movePet(i, place, place === "随行" ? "随行护主" : "待命");
            }),
            "",
            block(),
          ),
          btn(
            p.locked ? "解锁" : "锁定",
            change(() => (p.locked = !p.locked)),
          ),
          btn("档案", jumpTo("C01", { pet: i })),
        ),
      ),
    ];
  });
  return (
    header +
    note(
      "当前随行 " +
        countPlace("随行") +
        "/" +
        followCap() +
        " · 基地 Lv.5 解锁 3 宠铁三角",
    ) +
    note(
      "冬季 · 火焰克制独眼巨鹿 +20%，重甲抗砸。春雨用雷电 +25%，盛夏用寒冰降温，暗影破盾，自然续航。",
    ) +
    row(
      tabs("eco", types),
      btn("★ 异色", set("star", !v.star), v.star ? "active" : ""),
    ) +
    tabs("jobFilter", jobs) +
    grid(...cards)
  );
};
