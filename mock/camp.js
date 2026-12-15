function scene(overview = false) {
  const entry = overview
    ? '<span class="overview-link">营地概况 <span aria-hidden="true">›</span></span>'
    : "";
  return `<div class="scene">${art("building-terminal", "forge")}${art("building-storage", "crate")}${art("lumber", "lumber")}${art("fire", "bonfire")}<div class="campTitle">灰松营地  <small>Lv.${S.level}</small></div>${entry}</div>`;
}
function menu(items) {
  return grid(items.map(([i, t, h, fn]) => btn(t, fn, i, h, "tile")).join(""));
}
function alertCard() {
  const a = S.pets.find((x) => !x.inBall && !x.dead && x.hunger < 30);
  const zone = S.zones[0];
  const need = Math.max(0, S.products[0].high - S.food[0]);
  const incident = S.pets.find((x) => x.dead);
  const show = (img, title, sub, action, fn) =>
    `<div class="alert live">${art(img)}<div><strong>${title}</strong><small>${sub}</small></div>${big(action, fn)}</div>`;
  if (incident && S.dnd !== "全部静默")
    return show(
      "heart",
      html(incident.name) + "倒下了",
      "查看死亡地点和领回条件",
      "查看记录",
      "E05",
    );
  if (a && S.dnd === "正常")
    return show(
      a.art,
      html(a.name) + "饿了",
      "饱食 " + a.hunger + " / 100 · 选择合适的食物",
      "立即处理",
      petGo(a.id, "A04"),
    );
  if (
    S.dnd === "正常" &&
    (!zone.delivered || deliveryProblem(zone.dest, "伐木"))
  )
    return show(
      "lumber",
      html(zone.name) +
        " · " +
        (deliveryProblem(zone.dest, "伐木") || "等待第一批货"),
      "本期入库 " + (zone.delivered || 0) + " 根 · 查看运送路线",
      "检查运输",
      openForest,
    );
  if (S.firstRelay && !S.firstRelay.seen)
    return show(
      "star",
      "首次接力已完成",
      "发现黄金伐木队 · 查看搭档与首次交接记录",
      "看发现",
      () => go("F04", { kind: "搭档" }),
    );
  if (need)
    return show(
      "ration",
      "厨房还需 " + need + " 份肉丸",
      "现存 " + S.food[0] + " 份 · 目标 " + S.products[0].high + " 份",
      "安排生产",
      openCooking,
    );
  return show(
    "star",
    "补给已就绪",
    "点击营地插画，查看伙伴们今天的成果。",
    "查看成果",
    "A06",
  );
}

function openCooking() {
  S.job = 0;
  go(S.products[0].task ? "D09" : "D04");
}
function today() {
  const a = S.pets[0],
    zone = S.zones[0],
    meal = S.products[0];
  const goals = [a.hunger >= 30, zone.delivered > 0, meal.amount >= meal.high];
  return pane(
    "今天的变化 · " + goals.filter(Boolean).length + " / 3",
    row(
      html(a.name) + " · 饱食 " + a.hunger + "/100",
      petGo(a.id, goals[0] ? "C04" : "A04"),
      goals[0] ? "查看个人能力与词条" : "去喂食",
      a.art,
      goals[0],
    ) +
      row(
        "北林 · 已入库 " + (zone.delivered || 0) + " 根",
        openForest,
        zoneName(zone) + " → " + destination(zone),
        "haul",
        goals[1],
      ) +
      row(
        "肉丸 · 库存 " + meal.amount + " / " + meal.high,
        openCooking,
        S.cooking
          ? "本期制作 " +
              S.cooking.made +
              " 份，消耗肉 " +
              S.cooking.used +
              " 份"
          : "安排厨房生产",
        "ration",
        goals[2],
      ) +
      group(btn("本周表现", "F01"), btn("发现图鉴", "F04")),
  );
}
function crew() {
  return S.pets.filter((a) => !a.inBall && !a.dead);
}
function workingPet(x) {
  return (
    !x.dead &&
    !x.inBall &&
    !x.status.includes("休息") &&
    /正在|搬运|前往|巡逻|采蜜|守点/.test(x.status)
  );
}
function rally() {
  const working = crew().filter(workingPet).length;
  return `<div class="stats">${[
    ["驻守", crew().filter((x) => !x.follow).length + "/" + 4 * S.level],
    ["工作", working],
    ["休息", crew().filter((x) => x.status.includes("休息")).length],
    ["待处理", crew().filter((x) => x.hunger < 30).length],
  ]
    .map(([k, n]) => `<span>${k}<b>${n}</b></span>`)
    .join("")}</div>`;
}
function changeMode(msg) {
  p.status = msg;
  done(msg);
}
function beginWork(a = p) {
  return () => {
    S.me = a.id;
    go(isGuard(a) ? "E01" : "B01");
  };
}
function isGuard(a) {
  return (
    a.main === "护卫" || ["强攻", "支援", "守护", "牵制"].includes(a.career)
  );
}
function canTask(a, role) {
  return !isGuard(a) && [a.main, a.extra].includes(role);
}
function partyList(view) {
  return S.pets.filter((a) => {
    if (view.target && (a.inBall || a.dead)) return false;
    if (view.jobPick && (a.inBall || a.dead)) return false;
    if (view.filter === "工作中") return workingPet(a);
    if (view.filter === "需要帮助")
      return a.hunger < 30 || a.dead || a.hp < a.max * 0.5;
    return true;
  });
}
function openPartyCard(a) {
  if (v.target) {
    log("技能命中 " + a.name);
    back();
    toast("已选择 " + a.name);
  } else if (a.dead) petGo(a.id, "E05")();
  else if (a.inBall) petGo(a.id, "C02")();
  else if (v.jobPick) beginWork(a)();
  else petGo(a.id, "A03", { filter: v.filter, start: v.start })();
}
function partyCard(a, click, selected = false) {
  const status = a.dead
    ? "等待复活"
    : a.inBall
      ? "球内"
      : a.status + " · " + a.duty + " / " + place(a);
  return `<button class="petCard${selected ? " chosen" : ""}" ${attr(click)}>${art(a.art)}<span><strong>${html(a.name)}　<small>${a.species} Lv.${a.level}</small></strong>${metric("生命", a.hp, a.max, "#db795c")}<small class="${a.hunger < 30 ? "red" : ""}">${status}</small></span></button>`;
}
function partyActions() {
  const list = partyList(v);
  const start = v.start ?? Math.floor(p.id / 6) * 6;
  const cards = list.slice(start, start + 6);
  if (!cards.includes(p)) cards.unshift(p);
  const submenu = (key) => () => {
    v.sub = key;
    render();
  };
  const root = submenu(null);
  v.onBack = v.sub ? root : null;
  const choose = (a) => {
    if (a.dead || a.inBall) return openPartyCard(a);
    S.me = v.me = a.id;
    root();
  };
  const waiting = /待命|临时|休息|休养/.test(p.status);
  let choices;
  if (p.dead || p.inBall) {
    choices = p.dead
      ? [["复活记录", "E05", "heart"]]
      : [["打开球袋", "C02", "sphere"]];
  } else if (v.sub === "action") {
    choices = [
      [
        p.follow ? "停止跟随" : "跟随我",
        () => {
          p.follow = !p.follow;
          changeMode(p.follow ? "随主人探索" : "原地待命");
        },
        "paw",
      ],
      [
        waiting ? "恢复行动" : "原地待命",
        () => {
          p.follow = false;
          changeMode(
            waiting
              ? p.hunger < 30
                ? "饥饿待工"
                : "正在" + p.duty
              : "原地待命",
          );
        },
        "lock",
      ],
      [
        "回家休息",
        () => {
          p.follow = false;
          changeMode("回家休息");
        },
        "bed",
      ],
      ...(canTask(p, "伐木") || canTask(p, "搬运")
        ? [["临时任务", "B07", "chop"]]
        : []),
      ["查看位置", "E04", "search"],
      ["基地与随行", "J03", "terminal"],
    ];
  } else if (v.sub === "care") {
    choices = [
      ["喂食", "A04", "ration"],
      ["摸摸它", () => interact("摸摸它"), "paw"],
      ["夸奖", () => interact("夸奖"), "star"],
      ["安抚", () => interact("安抚"), "heart"],
      ["检查伤势", () => toast("生命 " + p.hp + " / " + p.max), "heart"],
      ["更多互动", "E06", "book"],
    ];
  } else {
    choices = [
      [
        isGuard(p) ? "战斗指令" : "安排工作",
        beginWork(),
        isGuard(p) ? "guard" : "workpost",
      ],
      ["行动指令", submenu("action"), "arrow"],
      ["喂食互动", submenu("care"), "ration"],
      ["查看状态", "C03", "book"],
      ...(Array.isArray(p.bag) ? [["打开背包", "C07", "cargo"]] : []),
      ["收回球内", "C06", "sphere"],
    ];
  }
  const title =
    v.sub === "care"
      ? "喂食互动"
      : v.sub === "action"
        ? "行动指令"
        : "选择操作";
  return (
    '<div class="party-window"><div class="party-team">' +
    cards.map((a) => partyCard(a, () => choose(a), a === p)).join("") +
    '</div><section class="party-commands">' +
    "<h3>" +
    html(p.name) +
    " · " +
    title +
    "</h3>" +
    "<small>" +
    p.status +
    " · 饱食 " +
    p.hunger +
    " / 理智 " +
    p.sanity +
    "</small>" +
    '<div class="commands">' +
    choices.map((x) => btn(...x)).join("") +
    "</div>" +
    btn(
      v.sub ? "上一步" : "返回队伍",
      v.sub ? root : stack.length ? back : () => go("A02"),
    ) +
    "</section></div>"
  );
}
Object.assign(pages, {
  A01: () =>
    `<div class="homeGrid"><button type="button" class="dashboard" aria-label="营地概况" ${attr("A06")}>${scene(true)}${rally()}</button><div class="dashMenu">${menu(
      [
        ["paw", "我的伙伴", "状态与成长", "A02"],
        [
          "workpost",
          "安排工作",
          "分工与范围",
          () => go("A02", { jobPick: true }),
        ],
        ["storage", "仓库物资", "收货与调度", "D01"],
        ["terminal", "基地建设", "建造与升级", "D05"],
        ["workshop", "生产计划", "库存与补给", "D03"],
        ["gear", "更多管理", "战备与营地", "A05"],
      ],
    )}</div></div>${alertCard()}`,
  A02: () => {
    const list = partyList(v);
    const start = v.start || 0;
    return (
      group(
        tabs(["全部", "工作中", "需要帮助"], v.filter || "全部", updateTab),
        v.target
          ? note("请选择目标")
          : v.jobPick
            ? note("选择一位伙伴派工")
            : "",
      ) +
      grid(
        list
          .slice(start, start + 6)
          .map((a) => partyCard(a, () => openPartyCard(a)))
          .join("") || note("没有符合条件的伙伴"),
      ) +
      group(
        btn(
          "上一页",
          update(() => (v.start = start - 6)),
          "",
          "",
          "",
          !start ? "已到首页" : "",
        ),
        "<b>" +
          (1 + start / 6) +
          " / " +
          (Math.ceil(list.length / 6) || 1) +
          "</b>",
        btn(
          "下一页",
          update(() => (v.start = start + 6)),
          "",
          "",
          "",
          start + 6 >= list.length ? "没有更多" : "",
        ),
      )
    );
    function updateTab(val) {
      v.filter = val;
      v.start = 0;
      render();
    }
  },
  A03: partyActions,

  A05: () =>
    menu([
      ["workpost", "工作区域", "木牌与运输", "B06"],
      ["work_gear", "高级分工", "固定设施与替补", "B08"],
      ["bed", "生活保障", "排班与轮休", "I04"],
      ["search", "伙伴定位", "寻找伙伴", "E04"],
      ["heart", "伙伴复活", "费用与领回", "E05"],
      ["guard", "营地战备", "护送与消耗", "E02"],
      ["book", "成员权限", "授权与档案", "I03"],
      ["cargo", "七天账本", "收入与支出", "F03"],
      ["star", "基地周报", "经营与改进", "F01"],
      ["egg", "发现图鉴", "组合与称号", "F04"],
    ]),
  A06: () =>
    split(
      scene() + (v.empty ? note("驻守 0/12 · 后勤 0/18") : rally()),
      (v.empty ? "" : today()) +
        '<details class="camp-tools"><summary>营地事务</summary>' +
        grid(
          btn("升级", "I01") +
            btn("打开球袋", "C02") +
            btn("加入基地", "J03") +
            btn("找不到伙伴", "E04") +
            btn("制度与轮休", "I04") +
            btn("成员档案", "I03"),
        ) +
        "</details>" +
        btn("回首页", home) +
        debugBtn(
          "演示空营地",
          update(() => (v.empty = !v.empty)),
        ) +
        (v.empty ? note("暂无驻守伙伴。请在监工台附近放出一只伙伴。") : ""),
    ),
});
function stockType(role) {
  return {
    伐木: "木材",
    收割: "食物",
    采蜜: "食物",
    采集: "食物",
    烹饪: "食物",
  }[role];
}
function deliveryProblem(index, role) {
  if (index === -1)
    return suggestedBox(role) < 0 ? "没有兼容且有空位的仓库" : "";
  const b = S.boxes[index];
  if (!b || b.field != null) return "收货箱已失效";
  if (!b.free) return "仓库已满";
  if (b.filter === "关闭") return "已停止收货";
  const type = stockType(role);
  if (type === "木材") {
    if (!woodRoom(b))
      return b.limit && b.wood >= b.limit ? "已达木材上限" : "不收木材";
  } else if (type && !boxAccepts(b, type, "肉丸")) return "不收" + type;
  return "";
}
function suggestedBox(role) {
  const first = S.boxes.findIndex(
    (b, i) => b.filter === stockType(role) && !deliveryProblem(i, role),
  );
  return first >= 0
    ? first
    : S.boxes.findIndex((b, i) => !deliveryProblem(i, role));
}
function activeStore(area, role) {
  const b = S.boxes[area?.store];
  return (
    role !== "搬运" &&
    b &&
    b.free > 0 &&
    b.filter !== "关闭" &&
    (stockType(role) !== "木材" || woodRoom(b) > 0)
  );
}
function woodCount(area) {
  if (!area) return "18 棵可砍";
  if (area.protected) return "禁伐区";
  const n = { "0421": 43, "0317": 0, "0573": 11 }[area.tag];
  return n == null ? "未扫描" : n === 0 ? "0 棵 · 等待成熟" : n + " 棵可砍";
}
function dispatch(zone, role, dest, shared = false, leave = false) {
  const area = S.zones[zone];
  if (zone >= 0 && !area?.bound)
    return go("J02", { reason: "木牌已失效，请重新选区。" });
  if (shared && !S.owner) return toast("只有主人可以改共用收货箱");
  if (
    p.inBall ||
    p.dead ||
    isGuard(p) ||
    (role !== "自动工作" && !canTask(p, role))
  )
    return toast("请先选择能承担该工种的伙伴");
  const choice = shared ? dest : (area?.dest ?? -1);
  const issue = deliveryProblem(choice, role);
  const staged = activeStore(area, role);
  if (!leave && issue && !staged) {
    if (zone < 0) return go("J02", { reason: issue });
    S.area = zone;
    if (v.id !== "B03") go("B03", { role });
    return toast(issue + "，请换箱后派工");
  }
  if (zone >= 0) S.area = zone;
  if (shared) area.dest = dest;
  p.leaveGround = leave;
  p.lastWork = { zone, role, leave };
  p.zone = zone;
  p.duty = role;
  p.follow = false;
  p.status =
    p.hunger < 30
      ? "饥饿待工"
      : p.status.includes("休息")
        ? "正在休息"
        : role === "伐木" && area?.protected
          ? "禁伐区待命"
          : role === "伐木" && area?.tag === "0317"
            ? "等待树木成熟"
            : !leave && role !== "搬运" && area?.store != null && !staged
              ? "等待中转箱空位"
              : "前往" + place(p);
  log("已安排" + role);
  go("B05", { assignedArea: zone, deliveredBefore: area?.delivered || 0 });
}
const zoneName = (z) => html(z.name) + " #" + z.tag;
function zones(onSelect, all = false) {
  return S.zones
    .map((a, i) =>
      row(
        zoneName(a),
        () => onSelect(a, i),
        a.pos +
          " · 半径 " +
          a.radius +
          " 格" +
          (!all && (v.role || p.duty) === "伐木"
            ? " · " + woodCount(a)
            : a.protected
              ? " · 禁伐"
              : ""),
        "workpost",
        all ? S.area === i : p.zone === i,
        !all && !a.bound ? "未绑定，请先管理木牌" : "",
      ),
    )
    .join("");
}
function seeZone(a, i) {
  S.area = i;
  go("B06");
}
function boxTitle(b) {
  return b ? html(b.name) + " #" + b.tag : "自动选择仓库";
}
function destination(zone, role = p.duty) {
  if (zone?.dest === -1 && zone.remote && ["搬运", "伐木"].includes(role)) {
    const target = S.boxes.find((b) => b.field == null && acceptsWood(b));
    if (target) return "自动匹配 · " + boxTitle(target);
  }
  return boxTitle(S.boxes[zone?.dest]);
}
function transport(zone) {
  const source = S.boxes[zone?.store];
  return source ? "交接 · " + boxTitle(source) : "采集伙伴自己送";
}
function areaCarrier() {
  return crew().find((a) => a.zone === S.area && a.duty === "搬运");
}
function pickCarrier() {
  if (!S.owner || !z.bound) return toast("请基地主人先绑定林场");
  const collector = stack.at(-1)?.id === "B03" ? S.me : null;
  const choices = crew().filter(
    (a) => a.id !== collector && (a.main === "搬运" || a.extra === "搬运"),
  );
  popup(
    "谁来搬？",
    note(zoneName(z) + " → " + destination(z) + "。基地箱旁不用立牌。") +
      (choices
        .map((a) => {
          const active = a.zone === S.area && a.duty === "搬运";
          return row(
            html(a.name),
            () => {
              function assign() {
                if (active) a.duty = "自动工作";
                else {
                  a.zone = S.area;
                  a.duty = "搬运";
                  a.follow = false;
                }
                a.status = active ? "自动分工" : "前往" + place(a);
                render();
                toast(a.name + (active ? "已解除搬运" : "将负责这条路线"));
              }
              if (active || a.zone >= 0 || a.duty !== "自动工作") {
                confirmDo(
                  active ? "解除搬运" : "确认调岗",
                  html(a.name) +
                    " · " +
                    a.duty +
                    " → " +
                    (active ? "自动工作" : zoneName(z) + "专职搬运"),
                  assign,
                );
              } else assign();
            },
            active ? "正在搬运，点此解除" : a.duty + " · " + place(a),
            a.art,
            active,
          );
        })
        .join("") || note("暂时没有其他搬运伙伴，可以先存货。")) +
      btn("暂不安排", () => dlg.close()),
  );
}
function handoff(index) {
  if (!S.owner || !z.bound) return toast("需要基地主人先绑定木牌");
  const source = S.boxes[index];
  const text = source
    ? "授权同区专职搬运伙伴取走「" +
      boxTitle(source) +
      "」超过保留量的可运物品。"
    : "采集伙伴直接送回基地。之前放入中转箱的物品留在原处。";
  confirmDo("调整全区运送方式", text, () => {
    z.store = index;
    if (source && !areaCarrier()) return pickCarrier();
    back();
    toast(transport(z));
  });
}
function changeDest(index) {
  const zone = S.area;
  if (!S.owner) return toast("只有基地主人可修改");
  if (z.dest === index && !v.manage) return dispatch(zone, v.role || p.duty);
  go("B04", { dest: index, role: v.role, manage: v.manage, old: z.dest });
}
function mapView(picker) {
  const x = v.x || 55,
    y = v.y || 48;
  return `<div class="map" id="map" ${
    picker
      ? attr((e) => {
          let b = e.target.closest(".map").getBoundingClientRect();
          v.x = Math.round(((e.clientX - b.left) * 100) / b.width);
          v.y = Math.round(((e.clientY - b.top) * 100) / b.height);
          render();
        })
      : ""
  }><div class="ring" style="left:${x}%;top:${y}%;width:${Math.min(85, (v.radius || z.radius) * 5)}%">+</div>${art("building-workpost")}${art("building-terminal")}</div>`;
}
const jobBtn = (role) =>
  row(
    role + (role === p.main ? " III" : " I"),
    () => go("B02", { role }),
    role === p.main ? "擅长 · 优先推荐" : "辅助工作",
    icons[role],
    p.duty === role,
  );
Object.assign(pages, {
  B01: () => {
    if (isGuard(p)) return pane("战斗伙伴", btn("战斗指令", "E01"));
    const last = p.lastWork;
    if (last && !v.changeRole) {
      const area = S.zones[last.zone];
      return split(
        who(),
        pane(
          "上次的安排",
          lines(
            last.role + " · " + (area ? zoneName(area) : "基地附近"),
            last.leave
              ? "留在原地"
              : transport(area) + " → " + destination(area),
          ) +
            big(
              "继续上次工作",
              () =>
                dispatch(last.zone, last.role, undefined, false, last.leave),
              "arrow",
            ) +
            group(
              btn(
                "更换工种",
                update(() => (v.changeRole = true)),
              ),
              btn("更换工作区域", () => go("B02", { role: last.role })),
              area
                ? btn("调整运输", () => {
                    S.area = last.zone;
                    go("B03", { role: last.role });
                  })
                : "",
              btn("高级分工", "B08"),
            ),
        ),
      );
    }
    return split(
      who() + btn("伙伴详情", "C03"),
      pane(
        "让" + html(p.name) + "做什么？",
        p.main === "护卫"
          ? btn("战斗指令", "E01")
          : jobBtn(p.main) +
              (p.extra ? jobBtn(p.extra) : "") +
              row(
                "自动工作",
                () => go("B02", { role: "自动工作" }),
                "只接擅长的任务",
                "terminal",
              ),
      ) +
        group(
          last
            ? btn(
                "返回原计划",
                update(() => (v.changeRole = false)),
              )
            : btn("继续上次工作", () => dispatch(p.zone, p.duty)),
          btn("只改工作范围", () => go("B02", { range: true })),
          btn("高级分工", "B08"),
        ),
    );
  },
  B02: () =>
    split(
      who() + note("已选 · " + (v.role || p.duty)),
      pane(
        "去哪里" + ((v.role || p.duty) === "伐木" ? "砍树" : "工作") + "？",
        row(
          "基地附近",
          () => dispatch(-1, v.role || p.duty),
          "半径 " +
            S.config[3] +
            " 格 · 自动入库" +
            ((v.role || p.duty) === "伐木" ? " · " + woodCount() : ""),
          "terminal",
          p.zone < 0,
        ) +
          zones((a, i) => {
            S.area = i;
            if (v.range || (a.protected && (v.role || p.duty) === "伐木"))
              dispatch(i, v.role || p.duty);
            else go("B03", { role: v.role || p.duty });
          }),
      ) +
        group(
          btn("管理木牌", "B06"),
          btn("创建新工作区域", () => go("D05", { building: 3 })),
          btn("显示位置", "B11"),
        ),
    ),
  B03: () => {
    const role = v.role || p.duty;
    const disabled = deliveryProblem(z.dest, role);
    const first = suggestedBox(role);
    const staged = activeStore(z, role);
    const current = destination(z, role);
    const recommended =
      disabled && first !== -1
        ? "推荐改送" + boxTitle(S.boxes[first])
        : staged
          ? "先存进野外木箱"
          : "采集伙伴自己送";
    const keepBlocked = disabled && !staged ? disabled : "";
    return split(
      pane(
        zoneName(z),
        art("building-storage", "illustration") +
          note(current + " · " + transport(z), "storage") +
          (v.manage
            ? btn("保留当前设置", back)
            : big(
                staged && disabled ? "先暂存并派工" : "沿用并派工",
                () => dispatch(S.area, role),
                "cargo",
                staged && disabled ? "等待基地腾出空间" : current,
                keepBlocked,
              )) +
          (disabled
            ? note(
                disabled +
                  " · " +
                  (first !== -1 ? recommended : "暂无可用仓库"),
                "alert",
              )
            : ""),
      ),
      pane(
        "货物送到哪里？",
        row(
          "自动安排",
          () => changeDest(-1),
          first >= 0
            ? "选用有余量的兼容仓库 · " + (staged ? "先交接" : "直接入库")
            : "暂无可用仓库",
          "terminal",
          z.dest === -1,
          first < 0
            ? "没有可用的基地箱"
            : !S.owner && z.dest !== -1
              ? "请基地主人调整"
              : "",
        ) +
          S.boxes
            .map((b, i) =>
              b.field != null
                ? ""
                : row(
                    boxTitle(b),
                    () => changeDest(i),
                    b.pos +
                      " · " +
                      b.filter +
                      " · 剩余 " +
                      b.free +
                      " 格" +
                      (i === first && disabled
                        ? " · 推荐"
                        : i === z.dest
                          ? " · 当前"
                          : ""),
                    "storage",
                    i === z.dest,
                    deliveryProblem(i, role) ||
                      (!S.owner && i !== z.dest ? "请基地主人调整" : ""),
                  ),
            )
            .join("") +
          (z.remote
            ? row(
                "运送方式",
                "B10",
                transport(z) +
                  (staged && areaCarrier()
                    ? " · " + html(areaCarrier().name)
                    : ""),
                "supply",
              )
            : ""),
      ) +
        group(
          btn("仓储与改名", "D01"),
          btn("建新箱", () => go("D05", { building: 4 })),
          !v.manage && role === "伐木"
            ? btn("留在原地", () =>
                confirmDo(
                  "木头留在林场？",
                  "本次只伐木，木头留在地面。不会自动送进箱子。",
                  () => dispatch(S.area, role, undefined, false, true),
                ),
              )
            : "",
        ),
    );
  },
  B04: () => {
    const dest = v.dest ?? 1;
    const role = v.role || p.duty;
    return pane(
      "更换收货箱 · " + zoneName(z),
      lines(
        destination(z) + " → " + destination({ dest }),
        "影响伙伴 · " +
          (S.pets
            .filter((x) => x.zone === S.area)
            .map((x) => html(x.name))
            .join("、") || "暂无"),
        "原箱已有货物保留。新任务按新目的地交货。",
      ) +
        group(
          btn("取消", back),
          big(
            "确认更换",
            () => {
              if (!S.owner) return toast("仅主人可以操作");
              if (v.old !== undefined && z.dest !== v.old) return go("J02");
              const reason = deliveryProblem(dest, role);
              if (reason) return toast(reason);
              if (v.manage) {
                z.dest = dest;
                done("已改送，等待交货", "D08");
              } else dispatch(S.area, role, dest, true);
            },
            "",
            "",
            !S.owner ? "只有主人可修改" : deliveryProblem(dest, role),
          ),
        ),
    );
  },
  B05: () => {
    const area = S.zones[p.zone];
    const canTrack =
      area?.bound &&
      area.remote &&
      !p.leaveGround &&
      (p.duty === "伐木" || p.duty === "搬运") &&
      (v.assignedArea == null || v.assignedArea === p.zone);
    const received = Math.max(
      0,
      (area?.delivered || 0) - (v.deliveredBefore || 0),
    );
    const route = p.leaveGround
      ? "留在原地"
      : transport(area) + " → " + destination(area);
    const issue = p.leaveGround
      ? ""
      : deliveryProblem(area?.dest ?? -1, p.duty);
    const waiting = p.hunger < 30 || /休息|待命|等待/.test(p.status);
    return split(
      who(),
      pane(
        (waiting ? "已安排，等待执行 · " : "已安排 · ") +
          html(p.name) +
          " " +
          p.duty,
        note(place(p) + " · " + route, "workpost") +
          lines(
            "当前 " + p.status,
            p.hunger < 30
              ? "请先补充食物"
              : p.status.includes("休息")
                ? "天亮上工"
                : p.status.includes("等待")
                  ? "等待生产条件恢复"
                  : "任务已同步到伙伴卡片",
          ) +
          (issue
            ? note(
                issue +
                  (activeStore(area, p.duty)
                    ? "，先暂存在野外箱，等待重新交货。"
                    : "，请更换收货箱。"),
                "alert",
              )
            : "") +
          (canTrack
            ? row(
                received ? "查看运输进度" : "查看第一趟",
                () => {
                  S.area = p.zone;
                  go("D08", { firstTrip: true, workerId: p.id });
                },
                received
                  ? "本次派工以来，路线已送回 " + received + " 根木头"
                  : waiting
                    ? "伙伴还没出发，查看等待原因"
                    : "查看运送和入库进度",
                "haul",
                true,
              )
            : "") +
          group(
            p.hunger < 30 ? btn("喂食", "A04") : "",
            p.status.includes("休息") ? btn("查看住所", "I02") : "",
            issue ? btn("检查收货箱", "D01") : "",
            btn("查看位置", "E04"),
            btn("继续安排", () => go("A02", { jobPick: true })),
            big("完成", home),
          ),
      ),
    );
  },
  B06: () =>
    split(
      pane(
        "营地木牌",
        zones(seeZone, true) +
          btn("新建木牌", () => go("D05", { building: 3 })),
      ),
      pane(
        zoneName(z),
        group(
          btn("改名", () => go("D02", { type: "zone" })),
          btn("预览", "B11"),
          btn(
            z.bound ? "解除绑定" : "绑定到营地",
            () =>
              z.bound
                ? go("B11")
                : update(() => (z.bound = true), "绑定成功")(),
            "",
            "",
            "",
            !S.owner ? "由营地主人操作" : "",
          ),
        ) +
          (z.bound
            ? `<h3>工作半径 · 地皮格</h3>` +
              tabs(
                [5, 8, 12, 18].map((i) => i + " 格"),
                [5, 8, 12, 18].indexOf(z.radius),
                (_, i) => {
                  z.radius = [5, 8, 12, 18][i];
                  render();
                },
              ) +
              group(
                btn(
                  z.protected ? "恢复伐木" : "设为禁伐区",
                  update(() => (z.protected = !z.protected)),
                ),
                btn("选择伙伴", "B09"),
                btn("工作分配", () => go("A02", { jobPick: true })),
              ) +
              row(
                "收货箱",
                () => go("B03", { manage: true }),
                destination(z),
                "storage",
              ) +
              row(
                "运送方式",
                "B10",
                transport(z),
                "supply",
                false,
                !z.remote ? "营地内直接入库" : "",
              ) +
              btn("仓储设置", "D01")
            : note("绑定后可设置范围、派人和送货。")),
      ),
    ),
  B07: () => {
    const chop = canTask(p, "伐木"),
      haul = canTask(p, "搬运");
    if ((!chop && !haul) || p.inBall || p.dead) {
      return pane(
        "暂无临时任务",
        note("选择已放出、会伐木或搬运的伙伴。") + btn("返回队伍", "A02"),
      );
    }
    const choices = [
      ...(chop ? ["指定林区"] : []),
      ...(haul ? ["指定拾取区"] : []),
    ];
    const task = choices.includes(v.task) ? v.task : choices[0];
    const temporary = (kind) => {
      if (
        !canTask(
          p,
          kind.includes("林区") || kind.includes("砍") ? "伐木" : "搬运",
        )
      )
        return toast("缺少所需技能");
      p.temporary = true;
      changeMode(kind);
    };
    return split(
      who() +
        group(
          chop ? btn("砍一棵树", () => temporary("临时砍一棵树")) : "",
          haul ? btn("把木材捡来", () => temporary("临时拾取")) : "",
          btn("恢复原安排", () => {
            p.temporary = false;
            changeMode(p.hunger < 30 ? "饥饿待工" : "正在" + p.duty);
          }),
        ),
      pane(
        "点地图选中心 · 滚轮调范围",
        mapView(true) +
          tabs(choices, task, (kind) => {
            v.task = kind;
            render();
          }) +
          tabs([2, 4, 6, 8], [2, 4, 6, 8].indexOf(v.radius || 4), (_, i) => {
            v.radius = 2 * i + 2;
            render();
          }) +
          group(
            btn("取消", back),
            big("确认选点", () =>
              temporary("临时" + task + " · " + (v.radius || 4) + " 格"),
            ),
          ),
      ),
    );
  },
  B08: () =>
    pane(
      "高级分工 · " + html(p.name),
      group(
        ...["自动", "专职", "优先"].map((k) =>
          btn(k, () => {
            p.duty = k === "自动" ? "自动工作" : p.main;
            changeMode(k + " · " + p.duty);
          }),
        ),
        btn("工作范围", () => go("B02", { range: true })),
        btn("排班与住所", "I02"),
        btn("木材目标", () => {
          S.job = 2;
          go("D04");
        }),
      ),
    ) +
    pane(
      "固定设施 · 选择人员",
      group(
        ...["西炉 #82", "东炉 #19", "冰箱 #67", "住所 #22"].map((a) =>
          btn(
            a,
            update(() => (S.facility = a)),
            "",
            "",
            S.facility === a ? "active" : "",
          ),
        ),
      ) +
        grid(
          row(
            S.facility || "西炉 #82",
            () => go("B09", { fixed: true }),
            S.fixed || "点击安排专职与替补",
            "smelt",
          ) +
            row(
              "调整编制",
              update(() => (S.cap = S.cap === 2 ? 1 : 2)),
              "编制 " + (S.cap || 1),
              "gear",
            ),
        ) +
        pick(S, "priority", ["低", "中", "高"]) +
        group(
          btn("批量安排", "I05"),
          btn("清空名单", () => go("I05", { batch: "清空本设施" })),
          btn("全员恢复自动", () => go("I05", { batch: "全员恢复自动" })),
          btn("定位", "E04"),
        ),
    ),
  B09: () =>
    pane(
      v.fixed ? S.facility || "西炉 #82" : zoneName(z),
      (v.fixed
        ? pick(v, "post", ["专职", "替补"])
        : note("选择伙伴调入，再点一次改回基地。工种保持不变。")) +
        grid(
          crew()
            .map((a) =>
              row(
                html(a.name),
                () => {
                  if (v.fixed)
                    S.fixed = S.fixed?.includes(a.name)
                      ? null
                      : a.name + " · " + (v.post || "专职");
                  else a.zone = a.zone === S.area ? -1 : S.area;
                  done("安排已更新");
                },
                v.fixed ? S.fixed || "选人" : a.duty + " · " + place(a),
                a.art,
                v.fixed ? S.fixed?.includes(a.name) : a.zone === S.area,
              ),
            )
            .join(""),
        ),
    ),
  B10: () => {
    const carrier = areaCarrier();
    return split(
      pane(
        zoneName(z),
        note("当前 · " + transport(z)) +
          lines(
            "基地收货 · " + destination(z),
            carrier
              ? "同区搬运 · " + html(carrier.name)
              : "暂无搬运伙伴，货先留在箱内",
          ) +
          group(
            btn("谁来搬", pickCarrier, "haul"),
            btn("查看运输进度", "D08"),
            btn("仓库管理", "D01"),
          ),
      ),
      pane(
        "谁把货送回家？",
        row(
          "采集伙伴自己送",
          () => handoff(null),
          "无需在林场建箱",
          "paw",
          z.store == null,
        ) +
          S.boxes
            .map((b, i) =>
              b.field === S.area
                ? row(
                    "木箱交接 · " + boxTitle(b),
                    () => handoff(i),
                    b.pos + " · 木头 " + b.wood + " 根",
                    "storage",
                    z.store === i,
                  )
                : "",
            )
            .join("") +
          note(
            "林场木牌旁 3 格内放自己的木箱或龙鳞箱。基地箱旁不用立牌，点「谁来搬」直接选伙伴。",
          ),
      ),
    );
  },
  B11: () =>
    split(
      mapView(false),
      pane(
        zoneName(z),
        lines(
          z.pos,
          "半径 " + z.radius + " 格",
          z.protected ? "禁伐，其他工作照常" : "允许伐木",
        ) +
          note("解绑后，伙伴回到基地范围，个人工种不变。") +
          group(
            btn("取消", back),
            btn("确认解除", () =>
              confirmDo(
                "解除绑定",
                "将解除本区所有伙伴的范围和暂存安排。",
                () => {
                  z.bound = false;
                  z.store = null;
                  S.pets.forEach((x) => {
                    if (x.zone === S.area) x.zone = -1;
                  });
                  done("已解除绑定", "B06");
                },
              ),
            ),
          ),
      ),
    ),
});
