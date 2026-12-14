// All food choices use the same eligibility and result calculation.
const provisions = [
  {
    name: "肉丸",
    icon: "ration",
    hunger: 30,
    heal: 20,
    favorite: ["pigman", "hound"],
    reject: ["bunnyman", "beefalo", "grassgekko", "bee"],
  },
  {
    name: "伙伴饲料",
    icon: "toolkit",
    hunger: 12.5,
    heal: 0,
    favorite: [],
    reject: [],
  },
  {
    name: "浆果",
    icon: "plant",
    hunger: 15,
    heal: 4,
    favorite: ["bunnyman", "grassgekko"],
    reject: ["hound", "firehound"],
  },
];
function feedCheck(a, i) {
  const food = provisions[i];
  if (a.dead) return "已倒下，请先领回";
  if (a.inBall) return "先放出伙伴";
  if (food.reject.includes(a.art)) return i === 0 ? "不吃肉" : "不吃浆果";
  if (a.hunger >= 100) return "已吃饱";
  return !S.food[i] ? "已经用完" : "";
}
function spendFood(i) {
  S.food[i]--;
  if (i === 0) S.products[0].amount = S.food[i];
}
function giveFood(a, i) {
  const reason = feedCheck(a, i);
  if (reason) return toast(reason);
  const food = provisions[i],
    before = { ...a };
  spendFood(i);
  a.hunger = Math.min(100, a.hunger + food.hunger);
  a.hp = Math.min(a.max, a.hp + food.heal);
  a.trust = Math.min(100, a.trust + (food.favorite.includes(a.art) ? 3 : 1));
  if (a.hunger >= 30 && a.status === "饥饿待工") a.status = "正在" + a.duty;
  log("吃了" + food.name, "C03", a.id);
  v.receipt = { a, before, i };
  render();
}
function foodReceipt({ a, before, i }) {
  const resume = () => {
    delete v.receipt;
    render();
  };
  v.onBack = resume;
  return split(
    who(a),
    pane(
      html(a.name) + "吃下了" + provisions[i].name + "！",
      [
        ["饱食", "hunger"],
        ["生命", "hp"],
        ["信赖", "trust"],
      ]
        .map(([label, key]) =>
          pair(
            label,
            before[key] + " → " + a[key] + "　+" + (a[key] - before[key]),
          ),
        )
        .join("") +
        group(
          btn("继续喂食", resume),
          big("完成", () => {
            v.onBack = null;
            delete v.receipt;
            back();
          }),
        ),
    ),
  );
}
const supplies = [
  ["药品", "heart", "使用药品"],
  ["工匠齿轮", "work_gear", "查看适用装备", "C05"],
  ["训练材料", "star", "选择训练", "G04"],
  ["进化材料", "ancient", "查看进化", "G03"],
];
function bagItem(i) {
  const food = provisions[i],
    other = supplies[i - 3];
  const [name, icon, verb, page] = food
    ? [food.name, food.icon, "喂给伙伴"]
    : other;
  const leave = () => {
    if (v.picking) delete v.picking;
    else delete v.item;
    render();
  };
  v.onBack = leave;
  const summary = pane(
    name,
    art(icon, "illustration") +
      note(
        food
          ? "背包还剩 " + S.food[i] + " 份"
          : page
            ? "选择伙伴后再确认消耗"
            : "可用药品 " +
              S.inventory.filter((n) => n === "药品").length +
              " 份",
      ) +
      btn("上一步", leave),
  );
  const apply = (a) => {
    if (page) return petGo(a.id, page, { tab: "训练" })();
    if (food) return giveFood(a, i);
    const idx = S.inventory.indexOf("药品");
    if (idx < 0) return toast("背包缺少药品");
    S.inventory.splice(idx, 1);
    const old = a.hp;
    a.hp = Math.min(a.max, a.hp + 40);
    log("用药恢复 " + (a.hp - old) + " 点生命", "C03", a.id);
    render();
    toast(a.name + "的生命 " + old + " → " + a.hp);
  };
  if (v.picking)
    return split(
      summary,
      pane(
        "选择伙伴",
        grid(
          S.pets
            .map((a) => {
              const reason = food
                ? feedCheck(a, i)
                : a.dead || a.inBall
                  ? "伙伴不在场"
                  : !page && a.hp >= a.max
                    ? "生命已满"
                    : "";
              return row(
                html(a.name),
                () => apply(a),
                food
                  ? "饱食 " +
                      a.hunger +
                      " · " +
                      (food.favorite.includes(a.art) ? "最喜欢" : "可以吃")
                  : "Lv." + a.level + " · 生命 " + a.hp + "/" + a.max,
                a.art,
                false,
                reason,
              );
            })
            .join(""),
        ),
      ),
    );
  return split(
    summary,
    pane(
      "怎么使用？",
      row(
        verb,
        update(() => (v.picking = true)),
        "查看合适的伙伴",
        "paw",
        false,
        food && !S.food[i] ? "已用完" : "",
      ) +
        (food
          ? row(
              "食用",
              () => {
                if (!S.food[i]) return;
                spendFood(i);
                render();
                toast("主人吃了" + name);
              },
              "主人使用",
              "heart",
              false,
              !S.food[i] ? "已用完" : "",
            ) +
            row(
              "放入食槽",
              () => {
                const slots = (S["食槽"] ??= Array(9).fill(""));
                const slot = slots.indexOf("");
                if (slot < 0) return toast("食槽已满");
                if (!S.food[i]) return;
                slots[slot] = name;
                spendFood(i);
                go("H01", { container: "食槽" });
              },
              "转移一份到附近食槽",
              "feeder",
              false,
              !S.food[i] ? "已用完" : "",
            )
          : ""),
    ),
  );
}
pages.A04 = () => {
  if (v.receipt) return foodReceipt(v.receipt);
  if (v.fromItem) {
    if (v.item !== undefined) return bagItem(v.item);
    return (
      pane(
        "食物 · 选择要使用的物品",
        grid(
          provisions
            .map((x, i) =>
              row(
                x.name,
                update(() => (v.item = i)),
                "随身 " + S.food[i] + " 份",
                x.icon,
              ),
            )
            .join(""),
          3,
        ),
      ) +
      pane(
        "装备与养成",
        grid(
          supplies
            .map(([n, k, t], i) =>
              row(
                n,
                update(() => (v.item = 3 + i)),
                t,
                k,
              ),
            )
            .join(""),
        ),
      )
    );
  }
  return split(
    who(),
    pane(
      "给" + html(p.name) + "吃什么？",
      provisions
        .map((x, i) =>
          row(
            x.name + " ×" + S.food[i],
            () => giveFood(p, i),
            (x.favorite.includes(p.art) ? "最喜欢" : "可以吃") +
              " · 饱食 +" +
              x.hunger,
            x.icon,
            false,
            feedCheck(p, i),
          ),
        )
        .join(""),
    ) +
      group(
        btn("查看食槽", () => go("H01", { container: "食槽" })),
        btn("饲料生产", "H03"),
        btn("从物品选人", () => go("A04", { fromItem: true })),
      ),
  );
};
