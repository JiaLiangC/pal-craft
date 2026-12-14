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
  S.box = i;
  v.box = i;
  render();
}
function nameTarget() {
  if (v.type === "pet") return p;
  if (v.type === "zone") return z;
  return box;
}
function setPlan(i) {
  S.job = i;
  go("D04");
}
function preset(k) {
  const multiplier = [1, 2, 3][k];
  confirmDo(
    "应用" + ["开荒", "过冬", "出征"][k] + "预设",
    S.products
      .map((a, i) =>
        pair(a.name, [10, 10, 80, 16, 40, 8][i] * multiplier + " 份"),
      )
      .join(""),
    () => {
      S.products.forEach((a, i) => {
        a.low = [4, 4, 40, 8, 20, 3][i] * multiplier;
        a.high = [10, 10, 80, 16, 40, 8][i] * multiplier;
      });
      done("已启用预设", "D03");
    },
  );
}
function makeStructure(i) {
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
  if (!b || b.free <= 0 || !["全部", "木材"].includes(b.filter)) return 0;
  return b.limit ? Math.max(0, b.limit - b.wood) : Infinity;
}
function stageWood() {
  const field = S.boxes[z.store];
  const amount = Math.min(6, woodRoom(field));
  if (!amount) return toast("中转箱已满或拒收木头");
  field.wood += amount;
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
  }
  target.wood += amount;
  target.free--;
  S.stock.木头 += amount;
  S.products[2].amount += amount;
  z.delivered = (z.delivered || 0) + amount;
  worker.status = "返回林场";
  done(worker.name + "送回 " + amount + " 根木头");
}
Object.assign(pages, {
  D01: () =>
    split(
      pane(
        "全部仓库",
        S.boxes
          .map((b, i) =>
            row(
              boxTitle(b),
              () => selectBox(i),
              (b.field != null ? "野外 · " : "") +
                b.pos +
                " · " +
                (b.free ? "余 " + b.free + " 格" : "已满"),
              "storage",
              S.box === i,
            ),
          )
          .join("") + btn("建新箱", () => go("D05", { building: 4 })),
      ),
      pane(
        boxTitle(box),
        group(btn("定位", "E04"), btn("改名", "D02"), btn("查看库存", "H01")) +
          `<h3>收货类别</h3>` +
          pick(box, "filter", [
            "全部",
            "木材",
            "种子",
            "矿石",
            "食物",
            "补给",
            "其他",
            "关闭",
          ]) +
          counter("每种保留", box.reserve, (x) => (box.reserve = x), 4) +
          counter("入库上限", box.limit, (x) => (box.limit = x), 4) +
          pair("木头", box.wood + " 根") +
          (box.field != null
            ? row(
                "设置野外交接",
                () => {
                  S.area = box.field;
                  go("B10");
                },
                "仅限本区搬运伙伴取货",
                "workpost",
              )
            : row(
                box.auto ? "禁止自动取用" : "允许自动取用",
                () =>
                  confirmDo(
                    "调整取用权限",
                    "生产和战备只消耗保留量以外的物品。",
                    () => {
                      box.auto = !box.auto;
                      done("已保存", "D01");
                    },
                  ),
                box.auto ? "已授权 · 点击关闭" : "仅收货 · 点击授权",
                "supply",
                box.auto,
                !S.owner ? "请让仓库主人操作" : "",
              )),
      ) +
        group(
          btn("换收货箱", () => go("B03", { manage: true })),
          btn("查看来货", "D08"),
          btn("照样品捡", "D07"),
          v.unload
            ? big(
                "交货",
                () => {
                  p.cargo = 0;
                  p.bag = [];
                  done("已交货", "C06");
                },
                "",
                "",
                "",
                !box.free ? "仓库已满" : "",
              )
            : "",
        ),
    ),
  D02: () => {
    const target = nameTarget();
    return pane(
      "改名 · " + html(target.name),
      note("保留所有绑定、当前工作和存货。") +
        `<form id="rename"><input maxlength="12" aria-label="新名称" value="${html(target.name)}"><div class="group"><button type="button" class="btn" ${attr(back)}>取消</button><button class="btn primary">保存</button></div></form>`,
    );
  },
  D03: () =>
    group(
      ...["开荒", "过冬", "出征"].map((a, i) =>
        btn(a + "预设", () => preset(i)),
      ),
      btn("自定义", "D04"),
      btn("补给台", "H03"),
      btn("七天账本", "F03"),
    ) +
    grid(
      S.products
        .map((a, i) =>
          row(
            a.name + "　" + a.amount + " / " + a.high,
            () => setPlan(i),
            "低于 " +
              a.low +
              " 份开始 · " +
              (a.paused
                ? "已暂停"
                : a.amount >= a.high
                  ? "已达标"
                  : a.amount < a.low
                    ? "等待生产"
                    : "等待消耗"),
            a.icon,
          ),
        )
        .join(""),
    ),
  D04: () =>
    split(
      pane(
        product.name + " · 库存",
        art(product.icon, "illustration") +
          metric("库存", product.amount, product.high || 1) +
          note(
            "缺口 " +
              Math.max(0, product.high - product.amount) +
              " · 保留量不参与生产",
          ),
      ),
      pane(
        "调整储备目标",
        counter("低于", v.low ?? product.low, (x) => (v.low = x)) +
          counter(
            "补至",
            v.high ?? product.high,
            (x) => (v.high = x),
            1,
            1,
            480,
          ) +
          group(
            btn(
              "使用推荐",
              update(() => {
                v.low = [4, 4, 40, 8, 20, 3][S.job];
                v.high = [10, 10, 80, 16, 40, 8][S.job];
              }),
            ),
            btn("查材料", "D01"),
            btn("选人和设施", "D06"),
            btn("任务详情", "D09"),
          ) +
          group(
            btn(
              product.paused ? "恢复" : "暂停",
              update(() => (product.paused = !product.paused)),
            ),
            big(
              "启用计划",
              () => {
                product.low = v.low ?? product.low;
                product.high = v.high ?? product.high;
                product.paused = false;
                done("生产计划已启用", "D03");
              },
              "",
              "",
              "",
              (v.low ?? product.low) >= (v.high ?? product.high)
                ? "目标必须高于最低储量"
                : "",
            ),
          ),
      ) +
        pane(
          "林业目标",
          tabs(
            ["40", "80", "160", "不限"],
            String(S.products[2].high || "不限"),
            (n) => {
              S.products[2].high = +n || 0;
              render();
            },
          ) +
            btn(
              S.replant ? "自动补种 · 开" : "自动补种 · 关",
              set("replant", !S.replant),
            ),
        ),
    ),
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
          note(
            i === 2 ? "留意熔炉、相邻住户和温泉" : "点击地面换位置，预览通路。",
          ) +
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
  D06: () => {
    const task = v.task || "钓鱼",
      i = ["钓鱼", "烹饪", "农田", "采矿"].indexOf(task);
    return split(
      pane(
        "选择工序",
        pick(v, "task", ["钓鱼", "烹饪", "农田", "采矿"]) +
          row(
            ["阿河 · 渔夫", "小焰 · 炉工", "豆苗 · 播种工", "石虾 · 矿工"][i],
            update(() => (v.worker = true)),
            "选择合适的伙伴",
            ["otter", "firehound", "grassgekko", "rocky"][i],
            v.worker,
          ) +
          btn("更换工作区域", "B06"),
      ),
      pane(
        task + "计划",
        pick(
          v,
          "site",
          [
            ["西池塘", "东池塘"],
            ["北锅", "东锅"],
            ["播种", "浇水", "照料", "收获"],
            ["矿点一", "矿点二"],
          ][i],
        ) +
          (i === 1
            ? pick(v, "recipe", ["肉丸", "炸鱼条", "蔬菜杂烩"])
            : note(
                [
                  "钓具耐久 85%",
                  "等候锅空闲",
                  "仅用保留以外的种子",
                  "只选可开采的矿石",
                ][i],
              )) +
          counter("目标数量", v.amount || 10, (x) => (v.amount = x), 1, 1) +
          group(
            btn("选收货箱", "B03"),
            big("确认安排", () => {
              product.task = task;
              product.high = v.amount || 10;
              done(task + "已安排", "D09");
            }),
          ),
      ),
    );
  },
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
  D08: () =>
    split(
      hero(
        transport(z),
        z.store != null ? "beefalo" : "lumber",
        zoneName(z) + " → " + destination(z),
      ),
      pane(
        "来货详情",
        lines(
          "本区已送回 " + (z.delivered || 0) + " 根木头",
          z.store != null
            ? "中转箱现存 " +
                S.boxes[z.store].wood +
                " 根，保留 " +
                S.boxes[z.store].reserve +
                " 根"
            : "采集后直接送往营地",
          "当前 " +
            (S.boxes[z.dest]?.free === 0
              ? "满仓等待"
              : z.delivered
                ? "已恢复"
                : "等待送达"),
        ) +
          group(
            btn("换收货箱", () => go("B03", { manage: true })),
            btn("查过滤", "D01"),
            btn(
              "清出空间",
              update(() => {
                if (S.boxes[z.dest]) S.boxes[z.dest].free += 1;
              }, "已清出一格"),
            ),
            btn("运送方式", "B10"),
            z.store != null ? btn("模拟采集入箱", stageWood) : "",
            big("模拟交货", runDelivery),
            btn("回到周报", "F01"),
          ),
      ),
    ),
  D09: () =>
    pane(
      (product.task || product.name) + " · 任务详情",
      lines(
        "备料　完成",
        "制作　" + (product.paused ? "暂停" : "准备就绪"),
        "入库　" + product.amount + " / " + product.high,
      ) +
        group(
          btn("查看保留量", "D01"),
          btn("重新选设施", "D06"),
          btn("更换负责伙伴", "B09"),
          btn(
            product.paused ? "继续生产" : "暂停本单",
            update(() => (product.paused = !product.paused)),
          ),
          btn(
            "模拟生产",
            update(
              () =>
                (product.amount = Math.min(product.high, product.amount + 4)),
            ),
            "",
            "",
            "",
            product.paused ? "本单已暂停" : "",
          ),
          btn("撤销未开工部分", () =>
            confirmDo("撤销计划", "已进锅的材料留在原锅。", () => {
              product.paused = true;
              done("已取消", "D03");
            }),
          ),
          btn("返回计划", "D03"),
        ),
    ),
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
            ? big("快进并领取幼崽", () => {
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
            btn("模拟冶炼", () => {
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
            btn("快进再生", set("spent", false)),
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
