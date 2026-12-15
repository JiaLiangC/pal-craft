function woodBlock(n) {
  const b = S.boxes[0];
  if (b.kind !== "木材") return "收货类别不符";
  if (S.stock.木头 + n > b.max) return b.name + "已满";
  return "";
}
function storeWood(n) {
  S.stock.木头 += n;
  S.received += n;
}
function handoff() {
  const [pig, ox] = [S.pets[S.hauler], S.pets[1]];
  storeWood(S.relay);
  S.relay = 0;
  pig.action = ox.action = "交接完成 · 已入库";
  pig.sanity = Math.min(100, pig.sanity + 4);
  ox.sanity = Math.min(100, ox.sanity + 4);
  if (!S.team) {
    S.fame += 10;
    S.team = pig.name;
    S.history.push("黄金伐木队 · " + pig.name + "与大壮");
  }
  discover("黄金林场");
  bubble("★ 黄金伐木队！" + pig.name + "与大壮 · 交接装卸 +25%", pig);
}
function runOrder(order) {
  const p = pet();
  Object.assign(v, order, { step: 3 });
  if (!p.hp || p.place === "收藏") return toast("请先复活或取出伙伴");
  if (order.job === "伐木" && orderBlock(order.relay)) {
    v.running = false;
    render();
    return;
  }
  S.orders[v.pet] = { ...order };
  Object.assign(p, {
    place: "营地",
    area: order.north,
    action: "已出发 · " + order.job,
  });
  v.running = true;
  render();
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
          blocked,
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
          )
        : "",
      choices[step](),
    ) +
    grid(
      pane(
        "作业回执",
        identity(p),
        note(p.action),
        v.running && job === "伐木"
          ? full && !S.relay
            ? note("库存达标 · 休息待机")
            : primary(
                relay ? "模拟采集 · 存入中转箱" : "模拟采集并自送",
                change(() => {
                  if (relay) {
                    S.relay = batch;
                    S.hauler = i;
                    p.action = "等待大壮交接";
                  } else {
                    storeWood(batch);
                    p.action = "自送已入库";
                  }
                }),
                blocked ||
                  (S.relay
                    ? "先完成交接"
                    : !p.hp || p.place !== "营地"
                      ? "请重新派工"
                      : ""),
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
          ? primary(
              "大壮搬运 · 完成交接",
              change(handoff),
              woodBlock(S.relay) ||
                (!transit.allow
                  ? "中转未授权"
                  : !S.pets[1].hp || S.pets[1].place !== "营地"
                    ? "请先让大壮回营"
                    : ""),
            )
          : "",
        S.team
          ? note("★ 黄金伐木队共鸣 · 黄金林场装卸 +25%") +
              btn("查看大世界冒泡", "A03")
          : "",
        row(btn("仓储", "D02"), btn("大型林场", "F01")),
      ),
    )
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
function available(k, i) {
  const b = S.boxes[i];
  return b.allow ? Math.max(0, S.stock[k] - b.min) : 0;
}
function forecast() {
  const fighters = S.pets.filter((p) => combat(p) && p.place === "随行").length;
  const workers = S.pets.filter(
    (p) => p.place === "营地" && p.area && !combat(p) && p.hp,
  ).length;
  const days = S.days || 5,
    rate = [0, 1.5, 2.25][S.mobilize] * fighters;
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
  const gap = Math.max(0, need - stock);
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
      primary(
        "追加生产 +" + gap,
        change(() => {
          S.plans.战备[1] = Math.max(S.plans.战备[1], S.stock.战备 + gap);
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
function productCard(key) {
  const [lo, hi] = S.plans[key],
    amount = S.stock[key],
    n = Math.max(0, Math.min(hi - amount, key === "木头" ? 12 : 5));
  const cost = Object.fromEntries(
    Object.entries(recipes[key]).map(([k, v]) => [k, v * n]),
  );
  const needs = Object.keys(cost);
  const auth = needs.some((k) => !S.boxes[k === "木头" ? 0 : 1].allow);
  const miss = needs.filter(
    (k) => available(k, k === "木头" ? 0 : 1) < cost[k],
  );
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
    );
  return pane(
    key + " · 实存 " + amount,
    line(
      amount < lo ? "自动补货" : "低于开工",
      row(adjust(0, -1), String(lo), adjust(0, 1)),
    ),
    line("达到停工", row(adjust(1, -1), String(hi), adjust(1, 1))),
    note(
      key === "木头"
        ? "阿福 · 成熟林区"
        : (key === "肉丸" ? "赤焰 · 乡村厨房" : "自动补给台") +
            "　" +
            costText(cost),
    ),
    auth
      ? btn("授权取用", "D02")
      : miss.length
        ? btn(
            "缺料 · 补足 " + miss.join("、"),
            change(() => {
              for (const k of miss)
                S.stock[k] += cost[k] - available(k, k === "木头" ? 0 : 1);
            }),
          )
        : primary(
            n ? "执行一批 " + key + " ×" + n : "达标休息",
            pay(cost, () => {
              if (key === "木头") storeWood(n);
              else S.stock[key] += n;
              if (key === "肉丸") {
                S.cooked += n;
                bubble("乡村厨房 · 营地香气");
              }
            }),
            !n ? "已达上限" : key === "木头" ? woodBlock(n) : "",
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
      primary(
        "快进并领取幼崽",
        () => {
          const pet = S.pets.push(S.egg) - 1;
          S.bag.push(pet);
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
      note("遗传蛋招式 · 有机会继承碎冰重击，变种继承兼容的精打细算"),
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
        pay(cost, () => {
          const variant =
            advanced && (gem || S.pity === 9 || Math.random() < 0.1);
          if (advanced) S.pity = variant ? 0 : S.pity + 1;
          const egg = variant ? "精打细算" : "碎冰重击";
          S.egg = companion(
            "小霜" + S.pets.length,
            variant ? "冰火变种猎犬" : "冰猎犬",
            1,
            variant ? "温控" : "牵制",
            variant ? "双温调律" : "寒流吐息",
            [egg],
            "好奇",
            selected,
            "球内",
            Math.random() < 0.1,
          );
          S.egg.egg = egg;
        }),
        !a.hp || !b.hp ? "双亲需存活" : shortage(cost),
      ),
    )
  );
};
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
        "采尽并快进 3 天",
        change(() => {
          S.stock.石头 += 8;
          S.stock.燧石 += 3;
          S.durability -= 10;
          if (S.auto && S.durability <= 70 && available("地脉精华", 2)) {
            S.stock.地脉精华--;
            S.durability += 30;
          }
        }),
        "",
        durability < 10 ? "矿脉休眠" : "",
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
  const cards = S.pets.flatMap((p, i) => {
    if (
      (v.eco && !species[p.type][0].includes(types[v.eco])) ||
      (v.star && !p.star)
    )
      return [];
    const stored = p.place === "收藏";
    return [
      pane(
        titleOf(p) + " · " + p.place,
        identity(p),
        note(loadout(p)),
        row(
          btn(
            stored ? "一键取出换阵" : "存入收藏箱",
            change(() => {
              if (stored) {
                S.bag.push(i);
                p.place = combat(p) ? "随行" : "球内";
              } else {
                S.bag = S.bag.filter((x) => x !== i);
                p.place = "收藏";
              }
              p.action = p.place === "随行" ? "随行护主" : "待命";
            }),
            "",
            !p.hp
              ? "先复活"
              : p.cargo
                ? "先卸货"
                : stored && S.bag.length >= 9
                  ? "球袋已满"
                  : stored && combat(p) && countPlace("随行") >= 5
                    ? "随行已满"
                    : S.egg && [6, 7].includes(i)
                      ? "孵化锁定"
                      : "",
          ),
          btn("档案", jumpTo("C01", { pet: i })),
        ),
      ),
    ];
  });
  return (
    header +
    note(
      "冬季 · 火焰克制独眼巨鹿 +20%，重甲抗砸。春雨用雷电 +25%，盛夏用寒冰降温，暗影破盾，自然续航。",
    ) +
    row(
      tabs("eco", types),
      btn("★ 异色", set("star", !v.star), v.star ? "active" : ""),
    ) +
    grid(...cards)
  );
};
