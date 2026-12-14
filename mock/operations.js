const buildings = [
  "监工台",
  "食槽",
  "伙伴窝",
  "工作木牌",
  "木箱",
  "补给仓",
  "自动补给台",
  "孵化巢",
  "温泉",
  "熔炉",
  "矿脉",
  "收藏箱",
];
const buildingArt = [
  "terminal",
  "feeder",
  "bed",
  "workpost",
  "storage",
  "supply",
  "workshop",
  "nursery",
  "spa",
  "smelt",
  "vein",
  "book",
];
const uses = [
  "A01",
  "H01",
  "I02",
  "B06",
  "D01",
  "H01",
  "H03",
  "H04",
  "I02",
  "H02",
  "H02",
  "H06",
];
function selectBox(i) {
  S.box = v.box = i;
  v.detail = "menu";
  render();
}
function acceptsWood(b) {
  return woodRoom(b) > 0;
}
function boxAccepts(b, kind, item) {
  return (
    b &&
    (b.filter === "全部" ||
      b.filter === kind ||
      (b.filter === "自定义" && b.custom?.includes(item)))
  );
}
function storageMenu() {
  const setDetail = (key) => {
    v.detail = key;
    render();
  };
  if (!v.detail) {
    v.onBack = null;
    return (
      pane(
        v.unload ? "选择卸货仓库" : "选择仓库",
        grid(
          S.boxes
            .map((b, i) =>
              row(
                boxTitle(b),
                () => selectBox(i),
                (b.field != null ? "野外 · " : "") +
                  b.pos +
                  " · " +
                  b.filter +
                  " · " +
                  (b.slots - b.free) +
                  "/" +
                  b.slots +
                  (b.free ? "" : " 已满"),
                b.field != null ? "workpost" : "storage",
                false,
                v.unload && !b.free ? "已满，请另选" : "",
              ),
            )
            .join(""),
        ),
      ) +
      group(
        btn("新建仓库", () => go("D05", { building: 4 })),
        btn("查看七天账本", "F03"),
      )
    );
  }
  const up = {
    menu: null,
    stock: "menu",
    location: "menu",
    filters: "menu",
    custom: "filters",
    access: "menu",
    limits: "filters",
    routes: "menu",
  };
  v.onBack = () => setDetail(up[v.detail]);
  const noOwner = S.owner ? "" : "请让仓库主人操作";
  const option = (title, key, icon, sub) =>
    row(title, () => setDetail(key), sub, icon);
  const detail = () => {
    switch (v.detail) {
      case "stock":
        return pane(
          "库存与操作",
          pair("木头", box.wood + " 根") +
            pair("空仓位", box.free + " 格") +
            group(
              btn("打开箱子", () =>
                go("H01", {
                  container: box.auto
                    ? "补给仓"
                    : box.name.includes("龙鳞")
                      ? "龙鳞箱"
                      : "木箱",
                }),
              ),
              btn("照样品捡", "D07"),
              btn("显示位置", () => setDetail("location")),
            ),
        );
      case "limits":
        return pane(
          "每种物品分别计算",
          counter("保留数量", box.reserve, (n) => (box.reserve = n), 4) +
            counter("入库上限", box.limit, (n) => (box.limit = n), 4) +
            note(
              box.limit && box.reserve >= box.limit
                ? "保留量已达上限，伙伴将无货可取。"
                : "保留量以内不供自动消耗。上限为 0 时不限。",
            ),
        );
      case "access":
        return pane(
          "取用权限",
          box.field != null
            ? row(
                "设置野外交接",
                () => {
                  S.area = box.field;
                  go("B10");
                },
                "仅限同区专职搬运取货，基地旁不用木牌",
                "workpost",
              )
            : row(
                box.auto ? "禁止自动取用" : "允许自动取用",
                () =>
                  confirmDo(
                    "调整取用权限",
                    "生产和战备只消耗超过保留量的物品。",
                    () => {
                      if (!S.owner) return toast(noOwner);
                      box.auto = !box.auto;
                      done("权限已保存");
                    },
                  ),
                box.auto ? "当前允许自动取用" : "当前仅收货",
                "supply",
                box.auto,
                noOwner,
              ),
        );
      case "filters":
        return pane(
          "允许送入哪些物资？",
          grid(
            [
              "全部",
              "木材",
              "种子",
              "矿石",
              "食物",
              "补给",
              "其他",
              "自定义",
              "关闭",
            ]
              .map((k) =>
                btn(
                  k === "关闭" ? "禁止送入" : k,
                  () => {
                    if (k === "自定义") {
                      v.custom = [...(box.custom || [])];
                      setDetail("custom");
                    } else {
                      box.filter = k;
                      setDetail("menu");
                      toast("已保存收货规则");
                    }
                  },
                  "",
                  "",
                  k === box.filter ? "active" : "",
                  noOwner,
                ),
              )
              .join(""),
            3,
          ) +
            group(
              btn(
                "数量限制",
                () => setDetail("limits"),
                "gear",
                "",
                "",
                noOwner,
              ),
            ),
        );
      case "custom":
        return pane(
          "勾选可送入的物品",
          grid(
            Object.keys(S.stock)
              .map((k) =>
                btn(
                  k,
                  update(() => {
                    v.custom = v.custom.includes(k)
                      ? v.custom.filter((n) => n !== k)
                      : [...v.custom, k];
                  }),
                  "",
                  "",
                  v.custom.includes(k) ? "active" : "",
                ),
              )
              .join(""),
            3,
          ) +
            group(
              big(
                "保存清单",
                () => {
                  box.custom = v.custom;
                  box.filter = "自定义";
                  setDetail("menu");
                },
                "",
                "",
                !v.custom.length ? "请至少勾选一样物品" : noOwner,
              ),
            ),
        );
      case "location":
        return pane(
          "仓库位置",
          mapView(false) +
            note(boxTitle(box) + " · " + box.pos + "，按地皮格计。"),
        );
      case "routes": {
        const paths = S.zones
          .map((a, i) =>
            a.bound && (a.dest === S.box || a.store === S.box)
              ? row(
                  zoneName(a),
                  () => {
                    S.area = i;
                    go("D08");
                  },
                  transport(a) + " → " + destination(a),
                  "haul",
                )
              : "",
          )
          .join("");
        return pane(
          "关联路线",
          (paths || note("暂无指定路线，可在工作区域设置收货箱。")) +
            btn("管理工作区域", "B06"),
        );
      }
      default:
        return pane(
          "想做什么？",
          grid(
            option("查看物资", "stock", "cargo", "库存、转移与样品拾取") +
              option("设置收货", "filters", "storage", "类别与数量限制") +
              option(
                "设置取用",
                "access",
                "supply",
                box.field != null ? "野外授权" : box.auto ? "已授权" : "仅收货",
              ) +
              option("查看运输路线", "routes", "haul", "查看来货与堵点") +
              row("改名", "D02", "保留绑定", "gear", false, noOwner) +
              row("显示位置", () => setDetail("location"), box.pos, "search"),
          ) +
            (v.unload
              ? big(
                  "交货",
                  () => {
                    p.cargo = 0;
                    p.bag = [];
                    done("已交货", "C06");
                  },
                  "cargo",
                  "",
                  !box.free ? "仓库已满" : "",
                )
              : ""),
        );
    }
  };
  return split(
    pane(
      boxTitle(box),
      art("building-storage", "illustration") +
        pair("剩余", box.free + " / " + box.slots + " 格") +
        pair("收货", box.filter) +
        note(box.field != null ? "野外 · " + box.pos : box.pos) +
        group(btn(v.detail === "menu" ? "所有仓库" : "上一步", v.onBack)),
    ),
    detail(),
  );
}
function nameTarget() {
  if (v.type === "pet") return p;
  if (v.type === "zone") return z;
  return box;
}
function setPlan(i) {
  S.job = i;
  v.job = i;
  go("D04");
}
function preset(k) {
  const multiplier = [1, 2, 3][k];
  confirmDo(
    "应用" + ["开荒", "过冬", "出征"][k] + "预设",
    S.products
      .map((a) => pair(a.name, a.defaults.high * multiplier + " 份"))
      .join(""),
    () => {
      S.products.forEach((a) => {
        a.low = a.defaults.low * multiplier;
        a.high = a.defaults.high * multiplier;
      });
      done("已启用预设", "D03");
    },
  );
}
const bedLocations = [
  ["温泉旁", "休养区 · 附近的温泉方便伤员休养"],
  ["林间空地", "安静 · 远离熔炉和其他住户"],
  ["熔炉旁", "有风险 · 夜间开炉会影响怕热住户"],
];
function bedSpot() {
  return Math.min(2, Math.max(0, Math.floor(((v.pos?.[0] ?? 50) * 3) / 100)));
}
function makeStructure(i) {
  if (i === 2) {
    S.bedSpot = bedLocations[bedSpot()];
    S.bedSites ??= [];
    S.bedSites.push(S.bedSpot);
    S.rooms.push(-1);
    done("新窝已安放在" + S.bedSpot[0] + "，可以安排住户", "I02");
    return;
  }
  if (i === 3) {
    S.zones.push({
      name: "新工作区",
      tag: "0" + (780 + S.zones.length),
      radius: 8,
      pos: "北 15 格",
      dest: -1,
      bound: false,
      remote: true,
    });
    S.area = S.zones.length - 1;
  }
  if ([4, 5].includes(i)) {
    const field = i === 4 && v.nearSign;
    S.boxes.push({
      name: buildings[i],
      field: field ? S.area : null,
      wood: 0,
      tag: String(1060 + S.boxes.length),
      pos: field ? "距牌 2 格" : "南 8 格",
      free: 9,
      slots: 9,
      auto: i === 5,
      limit: 80,
      reserve: 0,
      filter: "全部",
    });
    S.box = S.boxes.length - 1;
  }
  done("已建好" + buildings[i], uses[i]);
}
function woodRoom(b) {
  if (!b || b.free <= 0 || !boxAccepts(b, "木材", "木头")) return 0;
  return b.limit ? Math.max(0, b.limit - b.wood) : Infinity;
}
function stageWood() {
  const collector = crew().find((a) => a.zone === S.area && a.duty === "伐木");
  if (!collector || z.protected || !z.bound)
    return toast("请先为可伐木的林场安排采集伙伴");
  const field = S.boxes[z.store];
  const amount = Math.min(6, woodRoom(field));
  if (!amount) return toast("中转箱已满或拒收木头");
  field.wood += amount;
  field.collector = collector.id;
  field.free--;
  done("已暂存 " + amount + " 根，基地库存不变");
}
function runDelivery() {
  const field = S.boxes[z.store];
  const target =
    z.dest < 0
      ? S.boxes.find((b) => b.field == null && woodRoom(b))
      : S.boxes[z.dest];
  if (!woodRoom(target)) return toast("基地箱满或拒收，请先调整仓储");
  const worker = crew().find(
    (a) => a.zone === S.area && (field ? a.duty === "搬运" : a.duty === "伐木"),
  );
  if (!worker)
    return toast(field ? "请给同区安排搬运伙伴" : "请给同区安排伐木伙伴");
  const amount = Math.min(
    woodRoom(target),
    field ? field.wood - field.reserve : 6,
  );
  if (amount <= 0) return toast("没有超过保留量的木头，请先暂存");
  if (field) {
    field.wood -= amount;
    if (!field.wood) field.free = field.slots;
    const collector = S.pets[field.collector];
    if (!S.firstRelay && collector && collector.id !== worker.id) {
      S.firstRelay = {
        collector: collector.name,
        carrier: worker.name,
        area: z.name,
        day: S.day,
        amount,
      };
      const memory =
        "第 " +
        S.day +
        " 天 · " +
        collector.name +
        " 和 " +
        worker.name +
        " 在" +
        z.name +
        "首次交接 " +
        amount +
        " 根木头";
      collector.notes.unshift(memory);
      worker.notes.unshift(memory);
      log("黄金伐木队 · 第一次合作送回木材", "F04", worker.id);
    }
  }
  target.wood += amount;
  target.free--;
  S.stock.木头 += amount;
  S.products[2].amount += amount;
  z.delivered = (z.delivered || 0) + amount;
  worker.status = "返回林场";
  log("送回 " + amount + " 根木头", "D08", worker.id);
  render();
  toast(worker.name + "送回 " + amount + " 根木头");
}
const productionTypes = {
  食物: ["肉丸", "鱼", "炸鱼条", "蔬菜杂烩", "蔬菜"],
  建筑材料: ["木头", "石头", "石砖"],
  伙伴饲料: ["饲料", "灵性补给"],
  装备耗材: ["维护包"],
  战备物资: ["战备"],
};
const productSpecs = {
  肉丸: [
    "烹饪",
    "小焰",
    ["东边的锅", "北锅"],
    "厨房补给箱",
    "一号冰箱",
    "肉",
    6,
  ],
  炸鱼条: ["烹饪", "小焰", ["东边的锅", "北锅"], "鱼篓", "一号冰箱", "鱼", 4],
  蔬菜杂烩: [
    "烹饪",
    "小焰",
    ["东边的锅", "北锅"],
    "田边菜篮",
    "一号冰箱",
    "蔬菜",
    10,
  ],
  蔬菜: ["农田", "豆苗", ["东田", "西田"], "种子仓", "菜篮子", "种子", 7],
  鱼: ["钓鱼", "阿河", ["西池塘", "东池塘"], "渔具箱", "一号冰箱", "鱼饵", 8],
  木头: [
    "伐木",
    "阿福",
    ["北部林场", "基地附近"],
    "林场工具箱",
    "木材专用箱",
    "工具耐久",
    80,
  ],
  石头: [
    "采矿",
    "石虾",
    ["矿点一", "矿点二"],
    "矿区工具箱",
    "矿料仓",
    "工具耐久",
    30,
  ],
  石砖: ["冶炼", "炉工", ["东炉", "北炉"], "矿料仓", "石料仓", "木炭", 3],
  饲料: [
    "制作饲料",
    "自动补给台",
    ["北营补给台", "东营补给台"],
    "食材箱",
    "北营补给仓",
    "浆果",
    8,
  ],
  灵性补给: [
    "制作补给",
    "自动补给台",
    ["北营补给台", "东营补给台"],
    "原料箱",
    "北营补给仓",
    "花瓣",
    4,
  ],
  维护包: [
    "制作耗材",
    "自动补给台",
    ["北营补给台", "东营补给台"],
    "矿料仓",
    "北营补给仓",
    "燧石",
    2,
  ],
  战备: [
    "制作战备",
    "自动补给台",
    ["北营补给台", "东营补给台"],
    "木材仓",
    "战备仓",
    "石头",
    6,
  ],
};
function ensureProducts() {
  for (const k of Object.keys(productSpecs)) {
    if (!S.products.some((a) => a.name === k))
      S.products.push({
        name: k,
        amount: 0,
        low: 4,
        high: 10,
        icon: "workshop",
      });
  }
  for (const a of S.products) a.defaults ??= { low: a.low, high: a.high };
}
// The mock tracks the limiting ingredient per product. Reopening the planner
// must not refill the kitchen or grant another set of finished goods.
function batchPreview(item, target = item.high) {
  const [, , , , , material, opening] = productSpecs[item.name];
  const stock = item.input ?? opening;
  const needed = target ? Math.max(0, target - item.amount) : opening;
  const count = Math.min(needed, stock);
  return { material, stock, needed, count, short: needed - count };
}

function shortage(batch) {
  if (!batch.needed) return "已达标，暂停补货";
  return batch.short
    ? "还差 " + batch.short + " 份" + batch.material
    : "用" + batch.material + " " + batch.count + " 份，正好补齐";
}

function completeBatch() {
  const { count, material, stock, short } = batchPreview(product);
  if (!product.task || product.paused || !count) return;
  const chef = product.worker;
  product.last = { before: product.amount, count, stock, material, chef };
  product.input = stock - count;
  product.amount += count;
  if (product.name === "肉丸") {
    S.food[0] = product.amount;
    S.cooking = {
      made: (S.cooking?.made ?? 0) + count,
      used: (S.cooking?.used ?? 0) + count,
      chef,
    };
  }
  if (product.name === "饲料") S.food[1] += count;
  if (product.name in S.stock) S.stock[product.name] += count;
  done(
    product.name +
      "入库 " +
      count +
      " 份" +
      (short ? "，等待补料" : "，已完成本批"),
  );
}

function restock(target = product.high) {
  const batch = batchPreview(product, target);
  if (!batch.short) return;
  product.input = batch.stock + batch.short;
  if (product.task) product.paused = true;
  done("从外部调入 " + batch.short + " 份" + batch.material + "，库存成品不变");
}

function productionMenu() {
  ensureProducts();
  v.onBack = null;
  if (v.existing) {
    v.onBack = update(() => (v.existing = false));
    const existing = S.products
      .map((item, i) =>
        item.task
          ? row(
              item.name + " · " + item.worker,
              () => {
                S.job = i;
                go("D09");
              },
              item.paused
                ? "已暂停"
                : "库存 " + item.amount + " / " + (item.high || "不限"),
              item.icon,
            )
          : "",
      )
      .join("");
    return pane(
      "现有计划",
      (existing || note("尚未下单，选一种成品开始安排。")) +
        btn("上一步", v.onBack),
    );
  }
  if (v.category) {
    v.onBack = update(() => (v.category = null));
    return pane(
      v.category + " / 选择成品",
      grid(
        productionTypes[v.category]
          .map((k) => {
            const index = S.products.findIndex((a) => a.name === k),
              a = S.products[index];
            return row(
              k,
              () => setPlan(index),
              "库存 " +
                a.amount +
                " / " +
                (a.high || "不限") +
                " · " +
                (a.paused ? "已暂停" : shortage(batchPreview(a))),
              a.icon,
            );
          })
          .join(""),
      ) +
        group(
          btn("上一步", v.onBack),
          btn(
            "查看全部预设",
            update(() => {
              v.category = null;
              v.presets = true;
            }),
          ),
        ),
    );
  }
  if (v.presets) {
    v.onBack = update(() => (v.presets = false));
    return pane(
      "整套预设",
      group(
        ...["开荒", "过冬", "出征"].map((a, i) =>
          btn(a + "预设", () => preset(i)),
        ),
        btn("上一步", v.onBack),
      ),
    );
  }
  return (
    pane(
      "你想生产什么？",
      grid(
        Object.keys(productionTypes)
          .map((k, i) =>
            row(
              k,
              update(() => (v.category = k)),
              productionTypes[k].join(" · "),
              ["ration", "storage", "feeder", "toolkit", "guard"][i],
            ),
          )
          .join(""),
      ),
    ) +
    group(
      btn(
        "整套预设",
        update(() => (v.presets = true)),
      ),
      btn("补给台", "H03"),
      btn(
        "现有计划",
        update(() => (v.existing = true)),
      ),
      btn("七天账本", "F03"),
    )
  );
}
function targetMenu() {
  ensureProducts();
  const { name, defaults } = product;
  const supply = batchPreview(product);
  const choose = (low, high) => go("D06", { low, high });
  const tree = name === "木头";
  v.onBack = v.custom ? update(() => (v.custom = false)) : null;
  return (
    split(
      pane(
        name + " · 储备目标",
        art(product.icon, "illustration") +
          pair("当前库存", product.amount) +
          pair("可用" + supply.material, supply.stock + " 份") +
          pair(
            "当前计划",
            product.high
              ? "低于 " + product.low + " 时补至 " + product.high
              : "不限量",
          ) +
          group(
            btn("任务详情", "D09"),
            btn(
              product.paused ? "恢复" : "暂停",
              update(() => (product.paused = !product.paused)),
            ),
          ),
      ),
      pane(
        "希望保持多少库存？",
        v.custom
          ? counter("低于", v.low, (n) => (v.low = n), 1, 0, 479) +
              counter("补至", v.high, (n) => (v.high = n), 1, 1, 480) +
              note(shortage(batchPreview(product, v.high))) +
              group(
                btn("返回预设", v.onBack),
                big(
                  "选人和设施",
                  () => choose(v.low, v.high),
                  "",
                  "",
                  v.low >= v.high ? "最低储量需要小于目标" : "",
                ),
              )
          : ["少量", "推荐", "大量"]
              .map((label, i) => {
                const factor = [0.5, 1, 2][i],
                  high = Math.round(defaults.high * factor),
                  low = Math.round(defaults.low * factor);
                return row(
                  label + " · " + high + " 份",
                  () => choose(low, high),
                  "低于 " +
                    low +
                    " 份补货 · " +
                    shortage(batchPreview(product, high)),
                  "workshop",
                  i === 1,
                );
              })
              .join("") +
              group(
                btn(
                  "自定义",
                  update(() => {
                    v.custom = true;
                    v.low = product.low;
                    v.high = product.high || defaults.high;
                  }),
                ),
                btn("选人和设施", () => choose(product.low, product.high)),
              ),
      ),
    ) +
    (tree
      ? group(
          btn("取消上限", () => choose(0, 0)),
          btn(
            S.replant ? "自动补种 · 开" : "自动补种 · 关",
            set("replant", !S.replant),
          ),
        )
      : "")
  );
}
function jobConditions() {
  v.onBack = null;
  const [task, worker, sites, from, to] = productSpecs[product.name];
  const skilled = crew()
    .filter((a) => [a.main, a.extra].includes(task))
    .map((a) => html(a.name));
  const workers = skilled.length ? skilled : [worker];
  const opts = {
    worker: ["执行伙伴", workers],
    site: ["作业地点", sites],
    source: [
      "物资来源",
      [from, ...S.boxes.filter((b) => b.field == null && b.auto).map(boxTitle)],
    ],
    dest: [
      "成品去向",
      [
        to,
        ...S.boxes
          .filter(
            (b) =>
              b.field == null &&
              b.free &&
              boxAccepts(
                b,
                {
                  食物: "食物",
                  建筑材料: product.name === "木头" ? "木材" : "矿石",
                }[
                  Object.keys(productionTypes).find((k) =>
                    productionTypes[k].includes(product.name),
                  )
                ] || "补给",
                product.name,
              ),
          )
          .map(boxTitle),
      ],
    ],
  };
  const high = v.high ?? product.high,
    low = v.low ?? product.low;
  const plan = { task, high, low };
  for (const [key, [, values]] of Object.entries(opts)) {
    const last = v[key] ?? product[key];
    plan[key] = values.includes(last) ? last : values[0];
  }
  if (v.change) {
    v.onBack = update(() => (v.change = null));
    const [label, items] = opts[v.change];
    return pane(
      product.name + " / " + label,
      items
        .map((item) =>
          row(
            item,
            update(() => {
              v[v.change] = item;
              v.change = null;
            }),
            plan[v.change] === item ? "当前选择" : "改用此项",
            "gear",
            plan[v.change] === item,
          ),
        )
        .join("") + btn("取消", v.onBack),
    );
  }
  const batch = batchPreview(product, high);
  return split(
    pane(
      product.name + " · " + task,
      lines(
        "现存 " + product.amount,
        "储备目标 " + (high || "不限"),
        "当前可制作 " + batch.count + " 份",
        "完成后库存 " + product.amount + " → " + (product.amount + batch.count),
      ) +
        note(shortage(batch)) +
        group(
          batch.short
            ? btn("补足 " + batch.short + " 份" + batch.material, () => {
                restock(high);
              })
            : "",
          btn("查看用料", "D01"),
          btn("返回修改数量", back),
        ),
    ),
    pane(
      "推荐安排",
      Object.entries(opts)
        .map(([key, [label]]) =>
          row(
            label + " · " + plan[key],
            update(() => (v.change = key)),
            "点击调整",
            "gear",
          ),
        )
        .join("") +
        group(
          big(
            "开始生产",
            () => {
              Object.assign(product, plan, { paused: false });
              done("已创建" + product.name + "计划", "D09");
            },
            "workshop",
            batch.count ? "本批 " + batch.count + " 份" : "",
            batch.needed && !batch.count
              ? "原料不足，请先补足"
              : !batch.needed
                ? "已达标，无需开工"
                : "",
          ),
          btn(
            "调整安排",
            update(() => (v.change = "site")),
          ),
        ),
    ),
  );
}
function taskDetails() {
  const [task] = productSpecs[product.name];
  const batch = batchPreview(product);
  const last = product.last;
  const status = !product.task
    ? "待确认安排"
    : !batch.needed
      ? "库存已达标"
      : !batch.count
        ? "等待补料"
        : product.paused
          ? "等待继续"
          : "执行中";
  const supply =
    batch.short && product.task
      ? big(
          "补足 " + batch.short + " 份" + batch.material,
          () => restock(),
          "supply",
          "从外部调入",
        )
      : "";
  const action = !product.task
    ? big("选人和设施", "D06")
    : !batch.needed || !batch.count
      ? ""
      : product.paused
        ? big(
            "继续生产",
            update(() => (product.paused = false)),
          )
        : big(
            "完成本批",
            completeBatch,
            "workshop",
            "入库 " +
              batch.count +
              " 份，用" +
              batch.material +
              " " +
              batch.count +
              " 份",
          );
  const result = last
    ? pair(
        last.chef + " · 上批成品",
        last.before + " → " + (last.before + last.count),
      ) +
      pair(
        last.material + " · 上批消耗 " + last.count + " 份",
        last.stock + " → " + (last.stock - last.count),
      )
    : note("完成一批后会在这里显示原料与成品的变化。");
  return split(
    pane(
      product.name + " · " + task + " · " + status,
      metric(
        "库存",
        product.amount,
        product.high || Math.max(1, product.amount),
      ) +
        pair("原料 · " + batch.material, batch.stock + " 份") +
        note(shortage(batch)) +
        group(
          action,
          supply,
          product.task && !product.paused && batch.count
            ? btn(
                "暂停本单",
                update(() => (product.paused = true)),
              )
            : "",
        ),
    ),
    pane(
      "本批安排",
      (product.task
        ? pair("执行者", product.worker + " · " + product.site) +
          pair("流向", product.source + " → " + product.dest)
        : "") +
        result +
        (product.name === "肉丸" && S.cooking
          ? pair(
              "累计制作",
              S.cooking.made + " 份，用肉 " + S.cooking.used + " 份",
            )
          : ""),
    ) +
      group(
        btn("查看保留量", "D01"),
        btn("调整安排", "D06"),
        btn("查看账本", "F03"),
        product.task
          ? btn("撤销未开工部分", () =>
              confirmDo("撤销计划", "保留已入库的成品和未用原料。", () => {
                product.task = null;
                product.paused = true;
                done("已取消", "D03");
              }),
            )
          : "",
        btn("返回计划", "D03"),
      ),
  );
}
Object.assign(pages, {
  D01: storageMenu,
  D02: () => {
    const target = nameTarget();
    return pane(
      "改名 · " + html(target.name),
      note("保留所有绑定、当前工作和存货。") +
        `<form id="rename"><input maxlength="12" aria-label="新名称" value="${html(target.name)}"><div class="group"><button type="button" class="btn" ${attr(back)}>取消</button><button class="btn primary">保存</button></div></form>`,
    );
  },
  D03: productionMenu,
  D04: targetMenu,
  D05: () => {
    const i = v.building || 0;
    return split(
      pane(
        "选择设施",
        grid(
          buildings
            .map((a, n) =>
              btn(
                a,
                update(() => (v.building = n)),
                buildingArt[n],
                "",
                n === i ? "active" : "",
              ),
            )
            .join(""),
        ),
      ),
      pane(
        "摆放预览 · " + buildings[i],
        `<div id="map" class="map" ${attr((e) => {
          let r = e.target.getBoundingClientRect();
          v.pos = [
            ((e.clientX - r.left) * 100) / r.width,
            ((e.clientY - r.top) * 100) / r.height,
          ];
          render();
        })}><img alt="" style="width:32%;left:${v.pos?.[0] || 50}%;top:${v.pos?.[1] || 50}%;transform:translate(-50%,-50%)" src="art/building-${buildingArt[i]}.webp"></div>` +
          (i === 2
            ? tabs(
                bedLocations.map((a) => a[0]),
                bedSpot(),
                (_, n) => {
                  v.pos = [18 + n * 32, 50];
                  render();
                },
              ) +
              note(
                bedLocations[bedSpot()][1],
                bedSpot() === 2 ? "alert" : "bed",
              ) +
              (S.bedSpot ? pair("上次布置", S.bedSpot[0]) : "")
            : note("点击地面换位置，预览通路。")) +
          (i === 4 && z.remote
            ? tabs(["营地内", "当前木牌旁"], v.nearSign ? 1 : 0, (_, n) => {
                v.nearSign = n === 1;
                render();
              })
            : "") +
          group(
            btn("取消", back),
            btn("邻居", "I06"),
            big("确认放置", () => makeStructure(i)),
          ),
      ) +
        group(btn("升级基地", "I01"), btn("查配方", "J04"), btn("拆除", "J06")),
    );
  },
  D06: jobConditions,
  D07: () =>
    pane(
      "照样品捡 · " + boxTitle(box),
      note("只拾取勾选的种类，跳过装备、刚掉落的物品和其他玩家的物资。") +
        group(
          ...["木头", "树枝", "松果", "种子", "石头"].map((k) =>
            btn(
              (S.marks.includes(k) ? "☑ " : "□ ") + k,
              update(() => {
                S.marks = S.marks.includes(k)
                  ? S.marks.filter((x) => x !== k)
                  : [...S.marks, k];
              }),
            ),
          ),
        ) +
        pick(S, "range", ["基地附近", "北部林场", "东田"]) +
        group(
          btn("清除样品", set("marks", [])),
          btn("预览", () => toast("待整理 " + S.marks.join("、"))),
          big(
            "确认并开始",
            () => done("已设拾取清单", "D09"),
            "",
            "",
            "",
            !S.marks.length ? "先选择样品" : "",
          ),
        ),
    ),
  D08: () => {
    const target =
      z.dest < 0
        ? S.boxes.find((b) => b.field == null && acceptsWood(b))
        : S.boxes[z.dest];
    const field = S.boxes[z.store],
      carrier = crew().find(
        (a) => a.zone === S.area && a.duty === (field ? "搬运" : "伐木"),
      );
    const blocked = !target
      ? "无可用仓库"
      : !target.free
        ? "仓库已满"
        : !acceptsWood(target)
          ? "过滤拒收或已达上限"
          : !carrier
            ? "缺少" + (field ? "搬运伙伴" : "伐木伙伴")
            : field && field.wood <= field.reserve
              ? "等待采集入箱"
              : "";
    function viewBox() {
      if (!target) return go("D01");
      S.box = S.boxes.indexOf(target);
      go("D01", { detail: "menu" });
    }
    const alternative = S.boxes.findIndex(
      (b) => b.field == null && b !== target && acceptsWood(b),
    );
    return split(
      hero(
        transport(z),
        field ? "beefalo" : "lumber",
        zoneName(z) +
          " → " +
          (field ? boxTitle(field) + " → " : "") +
          (target ? boxTitle(target) : destination(z)),
      ),
      pane(
        "运输进度",
        lines(
          "已送回 " + (z.delivered || 0) + " 根木头",
          field
            ? "中转箱 " + field.wood + " 根，保留 " + field.reserve + " 根"
            : "采集后自己送回",
          carrier ? "负责人 " + html(carrier.name) : "待选人",
        ) +
          note(
            blocked || (z.delivered ? "已恢复入库" : "等待下一批交货"),
            blocked ? "alert" : "haul",
          ) +
          (!acceptsWood(target) && alternative >= 0
            ? row(
                "建议改送 " + boxTitle(S.boxes[alternative]),
                () =>
                  go("B04", { manage: true, dest: alternative, old: z.dest }),
                "可收木材，剩余 " + S.boxes[alternative].free + " 格",
                "storage",
                false,
                S.owner ? "" : "请基地主人调整",
              )
            : "") +
          group(
            field ? btn("采集一批", stageWood, "chop") : "",
            blocked
              ? btn("检查收货箱", viewBox, "storage")
              : big(field ? "搬运回家" : "自己送回一批", runDelivery, "haul"),
            S.firstRelay
              ? btn("黄金伐木队", () => go("F04", { kind: "搭档" }), "star")
              : "",
            v.firstTrip ? btn("回到派工结果", back) : "",
          ) +
          group(
            btn("运送方式", "B10"),
            btn("回到周报", returnToReport),
            btn(
              v.more ? "收起设置" : "更多设置",
              update(() => (v.more = !v.more)),
            ),
          ) +
          (v.more
            ? group(
                btn("换收货箱", () => go("B03", { manage: true })),
                btn("查过滤", viewBox),
                btn("新建木箱", () => go("D05", { building: 4 })),
              )
            : "") +
          debugBtn(
            "清出空间",
            update(() => {
              if (target) target.free = Math.min(target.slots, target.free + 1);
            }, "已清出一格"),
          ) +
          (field ? debugBtn("模拟采集入箱", stageWood) : "") +
          debugBtn("模拟交货", runDelivery),
      ),
    );
  },
  D09: taskDetails,
});
document.addEventListener("submit", (e) => {
  if (e.target.id !== "rename") return;
  e.preventDefault();
  const name = e.target.querySelector("input").value.trim();
  if (!name) return toast("名称不能为空");
  if (v.type !== "pet" && !S.owner) return toast("请让主人改名");
  if (/[<>&]/.test(name)) return toast("名称不能包含尖括号和 &");
  nameTarget().name = name;
  back();
  toast("已改名为 " + name);
});
function containerView() {
  const name = v.container || "木箱",
    slots = (S[name] ??= Array.from({ length: 9 }, (_, i) =>
      i < 3 ? ["草", "木头", "种子"][i] : "",
    ));
  return split(
    pane(
      name,
      grid(
        slots
          .map((item, i) =>
            btn(
              item || "空格",
              update(() => {
                if (slots[i]) {
                  S.inventory.push(slots[i]);
                  slots[i] = "";
                } else slots[i] = S.inventory.shift() || "";
              }),
              item ? "cargo" : "",
            ),
          )
          .join(""),
        3,
      ) +
        btn(
          "全部取出",
          update(() => {
            slots.forEach((x) => x && S.inventory.push(x));
            slots.fill("");
          }),
        ),
    ),
    pane(
      "物品转移",
      note("点物品取出或放入，点击空格放入背包首件。") +
        grid(
          S.inventory
            .map((a, i) =>
              btn(
                a,
                update(() => {
                  let n = slots.indexOf("");
                  if (n !== -1) slots[n] = S.inventory.splice(i, 1)[0];
                  else toast("容器已满");
                }),
              ),
            )
            .join(""),
          3,
        ) +
        group(btn("收货权限", "D01"), btn("喂食", "A04")),
    ),
  );
}
function archive() {
  let items = S.archive.filter(
    (a) =>
      (!v.search || a.name.includes(v.search)) &&
      (!v.filter ||
        v.filter === "全部" ||
        { 箱内: a.stored, 背包: !a.stored, 标星: a.fav, 上锁: a.locked }[
          v.filter
        ]),
  );
  if (v.order === "成长最高") items.sort((a, b) => b.lv - a.lv);
  if (v.order === "生命最低") items.sort((a, b) => a.hp - b.hp);
  if (v.order === "物种") items.sort((a, b) => a.art.localeCompare(b.art));
  if (v.order === "昵称") items.sort((a, b) => a.name.localeCompare(b.name));
  const start = (v.num || 0) * 6;
  const a = v.item && items.includes(v.item) ? v.item : items[start];
  return (
    group(
      btn(v.search || "搜索", () =>
        edit("搜索昵称", v.search || "", (s) => {
          v.search = s;
          v.num = 0;
        }),
      ),
      btn(
        "清除",
        update(() => {
          v.search = "";
          v.num = 0;
        }),
      ),
      btn(
        "刷新",
        update(() => {}, "已更新"),
      ),
      btn("关闭", back),
    ) +
    tabs(["全部", "箱内", "背包", "标星", "上锁"], v.filter || "全部", (f) => {
      v.num = 0;
      v.filter = f;
      v.item = null;
      render();
    }) +
    pick(v, "order", ["存入顺序", "成长最高", "生命最低", "物种", "昵称"]) +
    split(
      a
        ? pane(
            html(a.name),
            art(a.art, "illustration") +
              pair("生命", a.hp + "%") +
              group(
                btn(
                  a.stored ? "取回" : "存入",
                  update(() => {
                    a.stored = !a.stored;
                    v.item = null;
                    v.num = 0;
                  }),
                  "",
                  "",
                  "",
                  a.locked ? "请先解锁" : "",
                ),
                btn(
                  a.fav ? "摘星" : "标星",
                  update(() => (a.fav = !a.fav)),
                  "star",
                  "",
                  "",
                  a.stored ? "" : "先存入",
                ),
                btn(
                  a.locked ? "解锁" : "锁定",
                  update(() => (a.locked = !a.locked)),
                  "lock",
                  "",
                  "",
                  a.stored ? "" : "先存入",
                ),
                btn(v.pin ? "对比选中伙伴" : "固定对比", () => {
                  if (v.pin && v.pin !== a) go("G08", { a: v.pin, b: a });
                  else {
                    v.pin = a;
                    render();
                    toast("请选择另一只伙伴");
                  }
                }),
                v.pin
                  ? btn(
                      "取消固定",
                      update(() => (v.pin = null)),
                    )
                  : "",
              ),
          )
        : note("没有找到，试试清除筛选"),
      grid(
        items
          .slice(start, start + 6)
          .map((x) =>
            row(
              html(x.name),
              update(() => (v.item = x)),
              "Lv." + x.lv + (x.stored ? " · 箱内" : " · 背包"),
              x.art,
              x === a,
            ),
          )
          .join(""),
      ) +
        group(
          btn(
            "上一页",
            update(() => {
              v.num = 0;
              v.item = null;
            }),
          ),
          btn(
            "下一页",
            update(() => {
              if (items.length > 6) {
                v.num = 1;
                v.item = null;
              }
            }),
          ),
        ),
    )
  );
}
function incubate() {
  const adv = S.advanced,
    cost = adv ? { 蜂王浆: 1 } : { 蜂蜜: 3 };
  if (S.gem) cost.彩虹宝石 = 1;
  return split(
    hero(
      "血肉孵化巢",
      "building-nursery",
      S.baby
        ? "领取完成"
        : S.incubating
          ? "亲代和结果已锁定"
          : "同科亲代 · 火猎犬与冰猎犬",
    ),
    pane(
      "遗传预览",
      lines(
        "火猎犬 · " + (S.parent1 || "手脚麻利"),
        "冰猎犬 · " + (adv ? S.parent2 || "永动机" : "随机遗传"),
        adv
          ? S.gem
            ? "使用彩虹宝石，必定变种"
            : "冰火变种 10% · 保底 3/10"
          : "普通孵化",
      ) +
        costs(cost) +
        group(
          S.incubating
            ? debugBtn("快进并领取幼崽", () => {
                const id = S.pets.length,
                  base = S.pets[3];
                S.pets.push({
                  ...base,
                  id,
                  name: "幼崽" + id,
                  art: S.gem ? "frostfirehound" : "firehound",
                  species: S.gem ? "冰火变种猎犬" : "火猎犬",
                  inBall: true,
                  status: "球内",
                  level: 1,
                  stage: 0,
                  traits: [
                    ...new Set(
                      adv
                        ? [S.parent1 || "手脚麻利", S.parent2 || "永动机"]
                        : [S.parent1 || "手脚麻利"],
                    ),
                  ],
                  skill: "掌火",
                  candidates: null,
                  training: 0,
                  mark: 0,
                  rank: 1,
                  notes: ["孵化出生"],
                  bag: [],
                });
                S.me = id;
                S.baby = true;
                S.incubating = false;
                done("已领取幼崽", "C03");
              })
            : big("确认孵化", () =>
                spending(cost, () => {
                  S.incubating = true;
                  S.baby = false;
                  done("孵化中 · 可暂时离开");
                }),
              ),
          btn("回到选材", "H04"),
          btn("离开", home),
        ),
    ),
  );
}
Object.assign(pages, {
  H01: () =>
    pick(v, "container", ["木箱", "龙鳞箱", "补给仓", "食槽"]) +
    containerView(),
  H02: () =>
    split(
      hero("熔炉", "building-smelt", "石头 ×3 + 木炭 ×1 → 石砖 ×1"),
      pane(
        "原料与产物",
        pair("石头", S.stock.石头) +
          pair("石砖", S.stock.石砖 || 0) +
          pair("木炭", S.stock.木炭 ?? 3) +
          group(
            btn("选冶炼工", () => go("B09", { fixed: true })),
            debugBtn("模拟冶炼", () => {
              S.stock.木炭 ??= 3;
              spending({ 石头: 3, 木炭: 1 }, () => {
                S.stock.石砖 = (S.stock.石砖 || 0) + 1;
                done("石砖已入炉");
              });
            }),
            btn("看配方", () =>
              popup("配方", "石头 ×3、月亮碎片 ×3 或铥矿碎片 ×6，加木炭一份。"),
            ),
          ),
      ) +
        pane(
          "矿脉",
          group(
            btn(
              "开采",
              update(() => {
                S.stock.石头 += 3;
                S.spent = true;
              }),
              "mine",
              "",
              "",
              S.spent ? "等待再生" : "",
            ),
            debugBtn("快进再生", set("spent", false)),
            btn("工作范围", "B06"),
          ),
        ),
    ),
  H03: () =>
    split(
      hero(
        "北营自动补给台",
        "building-workshop",
        "每批 4 份饲料，使用浆果 3、种子 3，另保留 3 粒种子。",
      ) + btn("放入原料", () => go("H01", { container: "补给仓" })),
      pane(
        "生产目标",
        ["伙伴饲料", "维护包", "灵性补给"]
          .map((n, i) =>
            counter(n, S.feeders[i], (val) => (S.feeders[i] = val), 4, 0, 40),
          )
          .join("") +
          group(
            btn(S.paused ? "恢复" : "暂停", set("paused", !S.paused)),
            btn(
              "制作一批",
              () =>
                spending({ 浆果: 3, 种子: 3 }, () => {
                  S.food[1] += 4;
                  S.products[3].amount += 4;
                  done("饲料 +4");
                }),
              "",
              "",
              "",
              S.paused
                ? "已暂停"
                : S.stock.种子 < 6
                  ? "需备齐 6 粒种子"
                  : S.products[3].amount >= S.feeders[0]
                    ? "已达标"
                    : "",
            ),
            btn("库存目标", "D03"),
          ),
      ),
    ),
  H04: () =>
    S.incubating
      ? incubate()
      : split(
          hero("孵化巢", "building-nursery", "切换亲代遗传词条，检查配料。"),
          pane(
            "放入亲代球",
            row(
              "亲代一 · 火猎犬",
              () => go("H07", { parent: 1 }),
              S.parent1 || "手脚麻利",
              "firehound",
            ) +
              row(
                "亲代二 · 冰猎犬",
                () => go("H07", { parent: 2 }),
                S.parent2 || "永动机",
                "icehound",
                false,
                !S.advanced ? "高级孵化可选" : "",
              ) +
              group(
                btn(
                  S.advanced ? "高级 · 蜂王浆" : "普通 · 蜂蜜 ×3",
                  update(() => {
                    S.advanced = !S.advanced;
                    S.gem = false;
                  }),
                  "honey",
                ),
                btn(
                  S.gem ? "取回宝石" : "放入彩虹宝石",
                  set("gem", !S.gem),
                  "egg",
                  "",
                  "",
                  S.advanced ? "" : "需高级配种",
                ),
                big(S.incubating ? "孵化中" : "预览与开始", "H05"),
              ),
          ),
        ),
  H05: incubate,
  H06: archive,
  H07: () =>
    pane(
      "亲代 " + (v.parent || 1) + " · 选择遗传",
      ["手脚麻利", "永动机", "大力士"]
        .map((x) =>
          row(
            x,
            update(() => (v.trait = x)),
            x === "手脚麻利"
              ? "移速提高"
              : x === "大力士"
                ? "载量提升"
                : "可安排夜班",
            "star",
            v.trait === x,
          ),
        )
        .join("") +
        group(
          btn("返回", back),
          big("确认本只选择", () => {
            S["parent" + (v.parent || 1)] = v.trait || "手脚麻利";
            back();
          }),
        ),
    ),
});
