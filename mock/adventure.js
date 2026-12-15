pages.A01 = () => {
  const heavy = v.heavy,
    target = heavy
      ? companion(
          "月角",
          "皮弗娄牛",
          1,
          "运输",
          "合并驮运",
          [],
          "稳重",
          ["宽肩厚背", "月相共鸣"],
          "球内",
        )
      : companion(
          "松露",
          "猪人",
          1,
          "伐木",
          "林场号子",
          [],
          "勤勉",
          ["暗影契约者", "巧手匠心"],
          "球内",
          true,
        );
  const rates = heavy ? [20, 26, 32, 80] : [38, 76, 30, 24],
    ball = v.ball || 0;
  debug("切换月圆皮弗娄牛", set("heavy", !heavy));
  debug("模拟下次脱逃", set("roll", 99));
  if (v.hit != null) {
    const p = S.pets[v.hit];
    if (v.until > Date.now())
      tick = setTimeout(
        () => {
          if (!dlg.open) render();
        },
        v.until - Date.now() + 10,
      );
    return pane(
      (v.until > Date.now() ? "捕获成功！" : "已收录 · " + p.type) +
        (p.star ? " ★ 异色印记" : ""),
      identity(p),
      line(
        "原生一阶 Lv.1 · " + p.mood,
        "初始信赖 " + p.trust + " · 已收入九格球袋 " + S.bag.length + "/9",
      ),
      attributes(p),
      row(
        v.until > Date.now() ? btn("跳过", set("until", 0)) : "",
        primary("前往球袋", jumpTo("A02", { pet: v.hit })),
        btn("继续探索", set("hit", null)),
      ),
    );
  }
  return grid(
    `<div class="encounter">${avatar(target, "wild")}<h2>${heavy ? "月圆 · 天象个体" : "★ 异色偶遇"}</h2></div>`,
    pane(
      "野生" + target.type + "　" + badge(target),
      note(heavy ? "高体量 · 受伤" : "正在进食 · 异色仅改变外观"),
      note(
        "4 拍心跳捕捉：投球 → 吸入 → 摇晃 → 星环；可快速跳过，不中断移动。捕获为原生一阶 Lv.1，初始信赖 25。",
      ),
      grid(
        ...balls.map((k, i) =>
          btn(
            art("sphere") + k + " " + rates[i] + "% ×" + S.stock[k],
            set("ball", i),
            ball === i ? "active" : "",
          ),
        ),
      ),
      line(
        "捕捉率 " + rates[ball] + "%",
        "理智 " + S.sanity + " → " + (S.sanity - 5),
      ),
      meter(rates[ball], 100),
      note(v.miss ? "挣脱了，再试一次。" : "推荐 " + balls[heavy ? 3 : 1]),
      primary(
        "投球捕捉",
        pay(
          { [balls[ball]]: 1 },
          () => {
            S.sanity -= 5;
            // Fixed first roll keeps the guided encounter reproducible.
            v.miss =
              (v.roll ?? (S.caught ? Math.random() * 100 : 18)) >= rates[ball];
            delete v.roll;
            if (!v.miss) {
              v.hit = addToBag(target);
              if (!S.seenSpecies.includes(target.type))
                S.seenSpecies.push(target.type);
              S.caught = true;
              v.until = Date.now() + 1000;
            }
          },
          () => fullBag(),
        ),
        S.bag.length >= 9
          ? "球袋已满"
          : S.sanity < 5
            ? "理智不足"
            : shortage({ [balls[ball]]: 1 }),
      ),
      btn("九格球袋", "A02"),
    ),
  );
};
function directInteract(p, kind) {
  const i = S.pets.indexOf(p);
  const block =
    breedingReason(i) ||
    (!p.hp ? "先复活" : "") ||
    (kind === "装备" && p.gear ? "已装备工匠齿轮" : "") ||
    (kind === "食物" && p.hunger === 100 ? "已吃饱" : "");
  if (block) return toast(block);
  const item = { 食物: "饲料", 装备: "工匠齿轮", 空球: "暗影捕兽球" }[kind];
  pay({ [item]: 1 }, () => {
    if (kind === "食物") {
      p.hunger = Math.min(100, p.hunger + 20);
      if ((p.fed || 0) < 6) {
        p.trust = Math.min(100, p.trust + 1);
        p.fed = (p.fed || 0) + 1;
      }
      p.memory = "主人手持食物左键直喂";
    } else if (kind === "装备") p.gear = true;
    else {
      p.ballBinding++;
      p.ballLost = false;
      p.memory = "空球补绑，旧球已失效";
    }
  })();
}
function scavenge(i) {
  if (S.hasCamp || combat(S.pets[i]) || dispatchBlock(i)) return;
  if (movePet(i, "随行", "随身拾荒 · 主人 10 格移动工作圈", { working: true }))
    S.pets[i].scavenging = true;
}
function recallBlock(i) {
  const p = S.pets[i];
  if (!inBag(i) || !p?.hp || p.place === "球内")
    return "伙伴位置已变化，请重新选择";
  return breedingReason(i) || battleReason(p);
}
function bagMenu(p) {
  const i = v.pet;
  if (!p.hp) return btn("前往档案复活", jumpTo("C01", { pet: i }));
  if (isBreedingLocked(i))
    return note(breedingReason(i)) + btn("前往孵化巢", "E02");
  if (v.menu) v.dismiss = () => delete v.menu;
  if (v.menu === "bag")
    return pane(
      "驮包 · 随身物品独立存放",
      line(
        "随身驮包",
        Object.entries(p.pack)
          .map(([k, n]) => k + " ×" + n)
          .join(" · ") || "空包",
      ),
      line("独立工作货舱", "木头 " + p.cargo),
      btn("返回菜单", set("menu", null)),
    );
  if (v.menu === "recall")
    return pane(
      "卸货预览",
      line("就近授权仓库", "木头 ×" + p.cargo),
      primary(
        "确认卸货并收回",
        change(() => {
          const reason =
            recallBlock(i) ||
            (p.revision !== v.previewRevision ? "收球预览已过期" : "") ||
            (p.cargo ? woodBlock(p.cargo) : "");
          if (reason) return toast(reason);
          if (!movePet(i, "球内", "休息")) return;
          if (p.cargo) storeWood(p.cargo);
          p.cargo = 0;
          v.menu = null;
        }),
        recallBlock(i) || (p.cargo ? woodBlock(p.cargo) : ""),
      ),
      btn("取消", set("menu", null)),
    );
  if (p.place === "球内")
    return primary(
      "放出伙伴",
      change(() => {
        movePet(i, "营地", "待命");
      }),
    );
  const command = (k) =>
    change(() => {
      movePet(i, k === "跟随" ? "随行" : "营地", k);
    });
  return (
    `<div class="quadrants" aria-label="4 象限轻轮盘">` +
    pane(
      "① 指令",
      S.hasCamp || combat(p)
        ? dispatchLink(p, i)
        : btn(
            "第 1 天 · 随身拾荒（主人 10 格移动工作圈）",
            change(() => scavenge(i)),
            "",
            dispatchBlock(i) ||
              (p.place !== "随行" && countPlace("随行") >= followCap()
                ? "随行已满"
                : ""),
          ),
      p.scavenging
        ? note("已开启随身拾荒 · 收获进入随身驮包") +
            btn(
              "模拟路边拾荒",
              change(() => {
                if (!p.scavenging || !S.fieldWood) return;
                S.fieldWood--;
                p.pack.木头 = (p.pack.木头 || 0) + 1;
                useMove(p, p.core);
                gainXP(p, "contribution", 1);
              }),
              "",
              S.fieldWood ? "" : "路边资源已采尽",
            )
        : "",
    ) +
    pane(
      "② 打开驮包",
      btn("打开驮包", set("menu", "bag")),
      note("独立于工作货舱，不嵌套容器"),
    ) +
    pane(
      "③ 互动与手账",
      btn(
        "摸摸",
        change(() => (p.memory = "主人摸了摸头"), "它向你靠近了"),
      ),
      btn("查看双页手账 C01", jumpTo("C01", { pet: i })),
    ) +
    pane(
      "④ 跟随 / 待命 / 回家 / 收回球内",
      row(
        ...["跟随", "待命", "回家"].map((k) =>
          btn(
            k,
            command(k),
            "",
            k === "跟随" &&
              p.place !== "随行" &&
              countPlace("随行") >= followCap()
              ? "随行已满"
              : "",
          ),
        ),
        btn(
          "收回球内",
          change(() => {
            const reason = recallBlock(i);
            if (reason) return toast(reason);
            v.previewRevision = p.revision;
            v.menu = "recall";
          }),
          "",
          recallBlock(i),
        ),
        battleReason(p) ? note(battleReason(p)) + btn("前往撤回", "A03") : "",
      ),
    ) +
    "</div>"
  );
}
pages.A02 = () => {
  debug(
    "第 1 天 · 未建基地随身拾荒",
    change(() => {
      if (
        S.pets.some(
          (p, i) =>
            p.place === "随行" && (breedingReason(i) || battleReason(p)),
        )
      )
        return toast("需先脱战或领取幼崽，再切换第 1 天场景");
      if (S.hasCamp === true) S.demoCampLevel = S.level;
      S.hasCamp = false;
      S.level = 1;
      S.fieldWood = 8;
      S.pets.forEach((p, i) => {
        if (p.place === "随行") movePet(i, "球内", "待命");
      });
    }),
  );
  debug(
    "返回已建基地场景",
    change(() => {
      if (S.hasCamp) return;
      S.hasCamp = true;
      S.level = Math.max(S.level, S.demoCampLevel || 3);
    }),
  );
  if (!inBag(v.pet)) {
    if (v.menu) toast("伙伴已离开球袋，操作已取消");
    delete v.menu;
    v.pet = S.bag.find(inBag);
  } else if (
    v.menu === "recall" &&
    (recallBlock(v.pet) || v.previewRevision !== pet().revision)
  ) {
    toast(recallBlock(v.pet) || "收球预览已过期");
    delete v.menu;
  }
  if (pet())
    debug(
      "带货预览",
      change(() => (pet().cargo = 4)),
    );
  const slots = Array.from({ length: 9 }, (_, j) => {
    const i = S.bag[j],
      p = S.pets[i];
    if (!p) return '<span class="empty">+</span>';
    return `<div data-ball="${i}" title="${titleOf(p)} Lv.${p.level} ${phase(p)} · ${species[p.type][0]} · HP ${p.hp} 饱食 ${p.hunger} 理智 ${p.sanity} · ${p.action} ${html(duty(p))}">${btn(
      avatar(p, "icon") + titleOf(p) + " · " + p.place,
      change(() => {
        v.pet = i;
        v.menu = null;
      }),
      i === v.pet ? "active" : "",
    )}</div>`;
  });
  return grid(
    pane(
      "九格球袋 " + S.bag.length + "/9",
      `<div class="bag">${slots.join("")}</div>`,
      note("当前随行 " + countPlace("随行") + "/" + followCap()),
      note("悬停查看详情，右键或轻触打开行动菜单。"),
      btn("收藏换阵", "E03"),
    ),
    pet()
      ? pane(
          "空手右键 · 4 象限轻轮盘",
          identity(pet()),
          vitals(pet()),
          note(pet().action + " · " + duty(pet())),
          pane(
            "手持物左键直交互 · 零弹窗",
            row(
              ...["食物", "装备", "空球"].map((kind) =>
                btn(
                  "手持" +
                    kind +
                    "左键" +
                    { 食物: "直喂", 装备: "直穿", 空球: "补绑" }[kind],
                  () => directInteract(pet(), kind),
                  "",
                  breedingReason(v.pet),
                ),
              ),
            ),
            note("空球补绑后旧球失效；驮包与工作货舱独立。"),
          ),
          bagMenu(pet()),
        )
      : btn("野外捕捉", "A01"),
  );
};
function combatCommand(k) {
  S.command = k;
  S.pets.forEach((a, i) => {
    if (a.place !== "随行" || isBreedingLocked(i)) return;
    a.action = k;
    if (k === "集火目标") a.inCombat = true;
    if (k === "全员紧急撤回") a.inCombat = false;
  });
  if (k === "全员紧急撤回" && S.bossWindup) {
    S.bossWindup = false;
    bubble("Boss AoE 前摇：全队撤回散开，配合主人走位避开冰砸", null, {
      ownerOnly: true,
      urgent: true,
    });
  }
  render();
}
function playerAttack() {
  if (Date.now() - (S.comboStarted || 0) > 5000) {
    S.comboStarted = Date.now();
    S.playerHits = 0;
  }
  S.playerHits = (S.playerHits || 0) + 1;
  const ally = S.pets.find(
    (p) => p.place === "随行" && p.job === "强攻" && p.hp,
  );
  if (S.playerHits % 3 === 0 && ally) {
    if (Date.now() < (S.concertReady || 0)) return;
    S.concertReady = Date.now() + 12000;
    ally.inCombat = true;
    useMove(ally, ally.core);
    ally.deliveries = (ally.deliveries || 0) + 1;
    gainXP(ally, "contribution", 3);
    bubble(
      "主宠协奏 · 主人 3 连击触发" +
        ally.name +
        "协力追击（120% 普攻；共享 12 秒冷却）",
      ally,
      { ownerOnly: true },
    );
  }
}
pages.A03 = () => {
  const dog = S.pets[2],
    p = combat(pet()) ? pet() : dog;
  debug(
    "模拟遇袭",
    change(() => {
      if (dog.hp) {
        dog.hp = 25;
        bubble("黑牙在" + S.sign + "遇袭", dog, {
          urgent: true,
          ownerOnly: true,
        });
      }
    }),
  );
  const commands = ["护主", "守点", "护送", "全员紧急撤回", "集火目标"];
  v.command = combatCommand;
  return (
    note(
      "默认 V 键呼出（modinfo.lua 可自定义，绝不劫持原版左键） · 随行 " +
        countPlace("随行") +
        "/" +
        followCap() +
        " 经典战阵 · Lv.5 解锁 1 坦 + 1 攻 + 1 辅/控",
    ) +
    grid(
      `<div class="wheel">${commands.map((k, i) => btn(k, () => v.command(k), S.command === k ? "active" : "")).join("")}${btn(
        "策略 · " + (S.care ? "稳妥" : "常规"),
        change(() => (S.care = !S.care)),
      )}</div>`,
      pane(
        "紧凑日志 · 最近 3 条",
        row(
          btn(
            "铃铛 · " + ["正常", "仅紧急", "全部静默"][S.quiet],
            change(() => (S.quiet = (S.quiet + 1) % 3)),
          ),
          btn(
            p.name + (p.mute ? "取消静音" : "单只静音"),
            change(() => (p.mute = !p.mute)),
          ),
        ),
        ...[
          ...S.events,
          {
            ownerOnly: true,
            urgent: true,
            pet: 2,
            msg:
              "黑牙 · " +
              S.sign +
              (dog.hp ? "遇袭 HP " + dog.hp + "%" : "倒下"),
            link: btn("定位", jumpTo("C01", { pet: 2 })),
          },
          {
            ownerOnly: false,
            urgent: false,
            pet: S.hauler ?? 0,
            msg:
              "★ 黄金伐木队 · " +
              (S.team ? S.team + "与大壮共鸣" : "等待北林交接"),
            link: S.team ? guide() : btn("前往派工", "D01"),
          },
          {
            ownerOnly: false,
            urgent: false,
            pet: null,
            msg: S.visitor ? "慕名来访 · " + S.visitor : "访客已入伙",
            link: btn("前往接待", "F01"),
          },
        ]
          .filter(visibleEvent)
          .slice(0, 3)
          .map(
            (event) =>
              `<div class="compact-event">${line(event.msg, event.link || (event.pet != null ? btn("定位", jumpTo("C01", { pet: event.pet })) : ""))}</div>`,
          ),
        btn("展开最近 30 条", set("more", !v.more)),
        v.more
          ? S.events
              .filter(visibleEvent)
              .map((event) => note((event.urgent ? "！" : "") + event.msg))
              .join("")
          : "",
        note("数字 1～5 快捷指挥 · 当前 " + S.command),
        row(
          btn(
            "场景演示 · 主人普攻（" + (S.playerHits || 0) + "）",
            change(playerAttack),
          ),
          btn(
            "模拟 Boss AoE 前摇预警",
            change(() => {
              S.bossWindup = true;
              bubble(
                "Boss AoE 前摇预警：独眼巨鹿蓄力冰砸，请用 V 轮盘撤回！",
                null,
                { ownerOnly: true, urgent: true },
              );
            }),
          ),
        ),
        S.bossWindup && !S.member
          ? '<p class="red">Boss 蓄力中 · AoE 保留完整碰撞与硬直，请全员紧急撤回并走位！</p>'
          : "",
        note(
          "Boss 免疫硬控、减速上限 5%；常驻物减上限 50%（守护姿态 65%）、攻速 +30%，60 秒持续贡献 2.0～2.5×。",
        ),
      ),
    )
  );
};

function visitors() {
  if (!S.visitor)
    return pane(
      "东口 · 暂无访客",
      btn("查看新伙伴", jumpTo("C01", { pet: S.lastGuest })),
    );
  const guest = companion(
    S.visitor,
    "冰猎犬",
    1,
    "牵制",
    "寒流吐息",
    [],
    "警觉",
    ["猎杀本能", "霜雪厚皮"],
    "球内",
  );
  const ball = balls.find((k) => available(k));
  const cost = { ...(!v.wish ? { 香气冰淇淋: 1 } : {}), [ball || balls[0]]: 1 };
  const check = () =>
    !S.seenSpecies.includes(guest.type)
      ? "遵守图鉴见闻前置：尚未见闻冰猎犬"
      : fullBag() || reserveBlock(cost);
  return pane(
    "慕名来访 · 东口停留 1.6 天",
    identity(guest),
    note("遵守图鉴见闻前置（仅已见闻物种）；原生一阶 Lv.1，初始信赖 25。"),
    attributes(guest),
    tabs("wish", ["品尝营地香气料理", "参观乡村厨房"]),
    note("心愿达成后 100% 和平收服 · 零理智消耗"),
    note(costText(cost)),
    primary(
      "满足心愿并和平招揽",
      pay(
        cost,
        () => {
          S.lastGuest = addToBag(guest);
          S.visitor = null;
          S.history.push("和平招揽 · " + guest.name);
        },
        check,
      ),
      check(),
    ),
    btn("收藏箱", "E03"),
  );
}
function project() {
  return pane(
    "经营项目 · 大型林场",
    note(
      S.sign +
        " · " +
        (S.team ? "采伐、交接已入库" : "待采伐与木箱交接") +
        " · 补栽 " +
        Number(!!S.planted) +
        "/1",
    ),
    S.project
      ? note("已验收 · 林业营地专精已解锁") + btn("启用专精", "B03")
      : row(
          btn("北林派工", "D01"),
          btn(
            "补栽松果 ×1",
            pay({ 松果: 1 }, () => (S.planted = true)),
            "",
            ownerOnly() || (S.planted ? "已补栽" : shortage({ 松果: 1 })),
          ),
          primary(
            "验收大型林场 · 名声 +50",
            change(() => {
              S.project = true;
              S.fame += 50;
              S.tm.顺手归拢 = 1;
              S.history.push("大型林场验收 · 解锁林业营地");
              if (!S.visitor) S.visitor = "雪耳";
              v.section = 0;
              bubble("大型林场落成 · " + S.visitor + "慕名来访");
            }),
            ownerOnly() ||
              (!S.team || !S.planted ? "需完成北林交接与补栽" : ""),
          ),
        ),
  );
}
function trade(label, cost, fn, reason) {
  const check = () => reason || reserveBlock(cost);
  return pane(
    label,
    note(costText(cost)),
    ...Object.entries(cost).map(([k, n]) =>
      line(
        "兑换后" + k + " " + (S.stock[k] - n),
        "保留底线 " + S.boxes[stockBox(k)].min,
      ),
    ),
    primary("兑换 " + label, pay(cost, fn, check), check()),
  );
}
function shop() {
  const next = Object.keys(combos).find(
    (k) => !S.clues.includes(k) && !knownCombo(k),
  );
  return (
    trade("连斧破木 TM", { 木头: 40 }, () => S.tm.连斧破木++) +
    trade("诱饵球 ×3", { 绳子: 6, 金块: 4 }, () => (S.stock.诱饵球 += 3)) +
    trade(
      "图鉴密函",
      { 木头: 20 },
      () => S.clues.push(next),
      next ? "" : "已全部揭晓",
    ) +
    (S.clues.length ? note(combos[S.clues.at(-1)][0]) : "") +
    pane(
      "工匠礼券 ×3 · 定向定制已解锁 TM",
      note(
        "礼券实存 " +
          S.stock.工匠礼券 +
          "；四季首领生态高阶 TM 须至少击败对应首领 1 次，未解锁不能定制。",
      ),
      ...customOrders.map((order) =>
        row(
          primary(
            "定向定制 " + order.label,
            pay(
              { 工匠礼券: 3 },
              () => {
                S.tm[order.move] = (S.tm[order.move] || 0) + 1;
              },
              () => customBlock(order),
            ),
            customBlock(order),
          ),
          customBlock(order)
            ? note(customBlock(order))
            : note("已解锁，可定制"),
        ),
      ),
    ) +
    contestDay()
  );
}
const customOrders = [
  { move: "连斧破木", label: "连斧破木 TM" },
  { move: "顺手归拢", label: "顺手归拢 TM", project: true },
  { move: "碎冰重击", label: "碎冰重击 TM · 寒冬首领高阶", boss: "独眼巨鹿" },
  { move: "生命绽放", label: "生命绽放 TM · 新生首领高阶", boss: "鹿鸭" },
  { move: "反震荆棘", label: "反震荆棘 TM · 盛夏首领高阶", boss: "蚁狮" },
  { move: "猎杀之势", label: "猎杀之势 TM · 丰收首领高阶", boss: "熊獾" },
];
function customBlock(order) {
  return (
    (S.fame < 80 ? "需名声 Lv.2" : "") ||
    (order.boss && !S.defeatedBosses.includes(order.boss)
      ? "须先击败" + order.boss + " 1 次"
      : "") ||
    (order.project && !S.project ? "需验收大型林场解锁" : "") ||
    reserveBlock({ 工匠礼券: 3 })
  );
}
const tributeRecipes = {
  林木贡箱: { 木板: 10, 绳子: 4 },
  美食贡箱: { 香气冰淇淋: 4 },
  矿石贡箱: { 石砖: 8, 燧石: 6 },
  蜂蜡贡箱: { 蜂蜜: 12, 花瓣: 12 },
};
function tributeBlock(kind) {
  return (
    ownerOnly() ||
    (S.level < 4 ? "基地 Lv.4 解锁商队驿站" : "") ||
    (S.tributeWeek >= 3 ? "本周已交 3 箱" : "") ||
    (S.tributeKinds.includes(kind) ? "同品类每周限 1 箱" : "") ||
    campBlock(1) ||
    reserveBlock(tributeRecipes[kind])
  );
}
function deliverTribute(kind) {
  return pay(
    tributeRecipes[kind],
    () => {
      const fame = Math.min(10, Math.max(0, 120 - S.tributeFame));
      S.stock.工匠礼券++;
      S.fame += fame;
      S.tributeFame += fame;
      S.tributeWeek++;
      S.tributeKinds.push(kind);
      S.tributeReceipt =
        kind +
        "送达 · 工匠礼券 ×1 + 名声 +" +
        fame +
        (fame ? "" : "（已达 120 终身上限）");
      S.history.push("第 " + S.week + " 周 · " + S.tributeReceipt);
    },
    () => tributeBlock(kind),
  );
}
function nextTributeWeek() {
  S.week++;
  S.tributeWeek = 0;
  S.tributeKinds = [];
}
function tribute() {
  return pane(
    "每周商队贡箱 · 第 " + S.week + " 周",
    line(
      "本周 " + S.tributeWeek + "/3 · 同品类每周限 1 箱",
      "贡箱终身名声 " + S.tributeFame + "/120",
    ),
    note(
      "遵守仓库保留底线；每箱工匠礼券 ×1 + 名声 +10；不奖励金块。Lv.4 开放，派大壮押送至商队驿站。",
    ),
    S.tributeFame >= 120
      ? note("名声 +0（已达 120 终身上限），继续交箱仍得工匠礼券 ×1")
      : "",
    grid(
      ...Object.entries(tributeRecipes).map(([kind, cost]) =>
        pane(
          kind,
          note(costText(cost)),
          primary(
            "派牛押送 · " + kind,
            deliverTribute(kind),
            tributeBlock(kind),
          ),
        ),
      ),
    ),
    S.tributeReceipt ? note(S.tributeReceipt) : "",
    btn("升级商队驿站", "B03"),
  );
}
function contestDay() {
  const id = S.seasonCycle + ":" + S.season;
  const check = () =>
    S.seasonProgress < 0.7
      ? "每季 70% 进度开放"
      : S.contests.includes(id)
        ? "本季已完成"
        : "";
  return pane(
    "季节主题竞赛日 · " +
      S.season +
      "季 " +
      Math.round(S.seasonProgress * 100) +
      "%",
    note(
      "每季 70% 进度开放；自愿参赛，忽略无惩罚。春·花田丰收赛 / 夏·极寒保鲜赛 / 秋·伐木竞速赛 / 冬·暖冬厨艺赛。",
    ),
    primary(
      "参加并完成主题竞赛 · 纪念 + 礼券 ×1",
      change(() => {
        if (check()) return toast(check());
        S.contests.push(id);
        S.stock.工匠礼券++;
        S.fame += 10;
        S.history.push(S.season + "季竞赛纪念 · 全队参与完赛");
      }),
      check(),
    ),
    S.contests.includes(id)
      ? note("本季纪念已收录 · 工匠礼券 ×1，参与名声 +10；不重复颁奖")
      : "",
  );
}
pages.F01 = () => {
  debug("跨周重置贡箱订单", change(nextTributeWeek));
  debug(
    "贡箱名声触顶 120",
    change(() => {
      S.fame += Math.max(0, 120 - S.tributeFame);
      S.tributeFame = 120;
    }),
  );
  debug(
    "模拟击败独眼巨鹿解锁高阶 TM",
    change(() => {
      if (!S.defeatedBosses.includes("独眼巨鹿"))
        S.defeatedBosses.push("独眼巨鹿");
    }),
  );
  debug(
    "补齐贡箱与定制测试物资",
    change(() => {
      for (const cost of Object.values(tributeRecipes))
        for (const [k, n] of Object.entries(cost))
          S.stock[k] = Math.max(S.stock[k], S.boxes[stockBox(k)].min + n * 4);
      S.stock.工匠礼券 = 6;
    }),
  );
  debug(
    "复核近 7 日北林交接",
    change(() => {
      if (!S.team) S.team = "阿福";
    }),
  );
  return split(
    pane(
      "营地事务",
      reputation(),
      tabs("section", [
        "慕名来访",
        "经营项目",
        "每周商队贡箱",
        "流浪工匠与竞赛日",
      ]),
      note("大型林场 · " + (S.project ? "已验收" : "进行中")),
      btn("周评与图鉴", "F02"),
    ),
    [visitors, project, tribute, shop][v.section || 0](),
  );
};
const knownCombo = (k) =>
  S.pets.some(
    (p) => p.attributes.filter((a) => combos[k][0].includes(a)).length === 2,
  );
function handbook() {
  const book = v.book || 0,
    table = [species, districts, combos, moves, moods, traits][book];
  const knownMoves = new Set(S.pets.flatMap((p) => [p.core, ...p.library]));
  return (
    note(
      "图鉴覆盖度：物种 " +
        new Set(S.pets.map((p) => p.type)).size +
        "/23 · ★异色 " +
        S.pets.filter((p) => p.star).length +
        " · 街区 " +
        S.districts.length +
        "/6 · 组合 " +
        Object.keys(combos).filter(knownCombo).length +
        "/20 · 招式 " +
        knownMoves.size +
        "/42；12 性格纯气质、零数值微调。",
    ) +
    tabs("book", [
      "物种与异色 23",
      "契合街区 6",
      "词条组合 20",
      "招式 42",
      "性格 12",
      "机制词条 58",
    ]) +
    grid(
      ...Object.entries(table).map(([k, data]) => {
        const found = S.pets.filter((p) => p.type === k);
        const known = [
          found.length,
          S.districts.includes(k),
          book === 2 && knownCombo(k),
          knownMoves.has(k),
          true,
          true,
        ][book];
        const hint = [
          data[0] + "生态 · 喜爱 " + data[4],
          data[0],
          S.clues.includes(k) ? data[0] : data[2],
          data.at(-1),
        ][book];
        return `<section class="pane entry">${book === 0 ? art(portraits[k], known ? "portrait" : "portrait silhouette") : ""}<h3>${known ? (found.some((p) => p.star) ? "★ " : "") + k : "??? · 未发现"}</h3>${note(html(known ? data.join(" · ") : hint))}</section>`;
      }),
    )
  );
}
function celebration() {
  const remaining = Math.ceil(((v.end || 0) - Date.now()) / 1000);
  if (remaining > 0)
    tick = setTimeout(() => {
      if (!dlg.open) render();
    }, 1000);
  const highlights = [
    "本季劳模 · ★阿福 入库 412 木",
    "最佳拍档 · " + (S.team ? S.team + "与大壮" : "尚未结成"),
    "点亮街区 · " + S.districts.join("、"),
  ];
  return (
    pane(
      "秋 → 冬 · 15 秒换季庆典",
      remaining > 0
        ? meter(15 - remaining, 15) +
            note(highlights[Math.floor((15 - remaining) / 5)]) +
            btn("跳过回顾", set("end", 0))
        : highlights.map(note).join(""),
      row(
        btn("重播庆典", () => {
          v.end = Date.now() + 15000;
          render();
        }),
        btn(
          S.medal ? "★ 奖牌已挂在监工台" : "挂上季节奖牌",
          change(() => (S.medal = true)),
        ),
      ),
      note("下季焦点 · 火焰迎战独眼巨鹿"),
      btn("收藏换阵", "E03"),
    ) +
    pane(
      "联机全队玩家趣味头衔榜",
      ...S.playerAwards.map(([name, title]) => line(title, name)),
      note(
        "离线场景样本；全队颁奖，记录各玩家的后勤、捕手、建筑、救援与料理贡献。",
      ),
    ) +
    pane("营地发展史", S.history.map(note).join(""))
  );
}
pages.F02 = () => {
  debug("预览换季庆典", set("report", 1));
  return (
    tabs("report", ["轻量周评", "换季庆典与发展史", "全收集图鉴"]) +
    (v.report === 2
      ? handbook()
      : v.report === 1
        ? celebration()
        : pane(
            "第 3 周 · A 级　生产 S / 物流 B / 储备 A",
            line("本周亮点", "林场入库 184 根"),
            line("上次改派前后 · 每百根耗粮", "166 → 142 点　↓14%"),
            S.team
              ? primary("建议 · 优化收货箱上限", jumpTo("D02", { box: 0 }))
              : primary(
                  "建议 · 北林改派大壮接力",
                  jumpTo("D01", {
                    step: 3,
                    north: true,
                    relay: true,
                    job: "伐木",
                  }),
                ),
            note("今日实收 " + S.received + " 根 · 本次调整待完整周期结算"),
          ))
  );
};
