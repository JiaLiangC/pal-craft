function capture() {
  const ball = balls[v.ball ?? 1];
  if (S.bag.length >= 9 || S.captured !== null)
    return toast("球袋已满，或本次遭遇已完成");
  if (S.sanity < 5 || S.stock[ball] < 1)
    return toast("投球需要 5 理智和 1 枚精灵球");
  S.sanity -= 5;
  S.stock[ball]--;
  S.captureAttempts++;
  const success =
    S.captureAttempts === 1 ||
    Math.random() * 100 < [38, 76, 30, 24][v.ball ?? 1];
  if (success) {
    const p = addPet(
      makePet("松露", "猪人", 1, {
        shiny: true,
        place: "球内",
        bond: 25,
        evolved: false,
        xp: 0,
        dayXP: 0,
      }),
    );
    S.captured = p.id;
  }
  v.captureEnd = Date.now() + 1800;
  v.captureStart = Date.now();
  v.captureSuccess = success;
}
pages.A01 = () => {
  const p = S.captured !== null ? S.pets[S.captured] : null,
    active = v.captureEnd > Date.now();
  if (active && !dlg.open) tick = setTimeout(() => render(), 250);
  debug("新的异色遭遇", () => {
    S.captured = null;
    v.captureEnd = 0;
  });
  return `<div class="capture-layout"><section class="encounter"><span class="eyebrow">A RARE LITTLE ENCOUNTER</span><div class="wild-title"><h2>松林深处，闪过一点金光。</h2>${badge({ type: "猪人" })}</div><div class="wild-art">${avatar(p || makePet("松露", "猪人", 1, { shiny: true }), "wild-pet")}<span class="wild-grass">⌁ ⌁ ⌁</span></div><div class="wild-name"><h3>野生猪人 <span class="gold">★ 异色</span></h3><p>正在进食 · 勤勉 · 纯外观异色，不增加数值</p>${tag("野外异色 1/200", "gold")}</div></section><section class="paper capture-options"><div class="section-heading"><h2>选一颗球，交个朋友。</h2><small>理智 ${S.sanity}</small></div><div class="ball-options">${balls.map((name, i) => btn(`${art(i === 1 ? "sphere_full" : "sphere", "ball-art")}<span><b>${name}</b><small>${["通用基础球", "进食 / 温顺 ×1.6", "黄昏 / 夜晚 ×1.6", "高体量 ×1.8"][i]}</small></span><strong>${[38, 76, 30, 24][i]}%</strong>${i === 1 ? tag("推荐", "positive") : ""}${meter([38, 76, 30, 24][i], 100, "", name + "捕捉率")}`, set("ball", i), (v.ball ?? 1) === i ? "selected" : "")).join("")}</div>${row(primary("投球捕捉 · 理智 -5", change(capture), S.captured !== null ? "本次遭遇已完成" : S.bag.length >= 9 ? "九格球袋已满" : S.sanity < 5 ? "还需 5 理智" : shortage({ [balls[v.ball ?? 1]]: 1 })))}${
    active
      ? `<div class="capture-beats"><b>四拍心跳 · ${["吸收", "轻晃", "再晃", "定格"][Math.min(3, Math.floor((Date.now() - v.captureStart) / 450))]}</b><div>${[0, 1, 2, 3].map((i) => `<i class="${Date.now() - v.captureStart >= i * 450 ? "on" : ""}">✦</i>`).join("")}</div>${btn("移动跳过演出", set("captureEnd", 0), "small")}</div>`
      : p
        ? `<div class="capture-result"><span class="eyebrow">WELCOME TO THE FAMILY</span><h2>捕获成功！★ 松露</h2><p>猪人 · 一阶 Lv.1 · 初亲密 25</p><p><b>天生特性 · 老林工</b><br>伐木与采矿效率 +15%</p><p><b>自带技能 · 干劲号子 / 生活自动</b><br>砍树提速 18%，鼓舞周边同伴</p><small>已收入九格球袋 ${S.bag.length}/9</small>${row(
            btn(
              "立即放出",
              change(() => movePet(p, "随行")),
              "",
              moveReason(p, "随行"),
            ),
            primary("前往球袋 →", () => go("A02", { pet: p.id })),
          )}</div>`
        : v.captureSuccess === false
          ? note("小家伙挣脱了，换一颗合适的球再试试。")
          : note("受伤、睡眠、冻结、潮湿与喂食都会让伙伴更愿意留下。")
  }</section></div>`;
};
function toggleDawn() {
  if (!S.dawn) {
    S.dawnSnapshot = {
      level: S.level,
      pets: S.pets.map((p) => ({
        id: p.id,
        place: p.place,
        working: p.working,
        cooldown: p.cooldown,
      })),
    };
    S.level = 1;
    S.pets.forEach((p) => {
      if (p.place === "随行") p.place = "球内";
    });
    S.pets[0].place = "随行";
    S.pets[0].working = false;
    S.pets[0].cooldown = 0;
    v.pet = 0;
    S.dawn = true;
  } else {
    S.level = S.dawnSnapshot.level;
    for (const p of S.pets) {
      const old = S.dawnSnapshot.pets.find((x) => x.id === p.id);
      if (old)
        Object.assign(p, {
          place: old.place,
          working: old.working,
          cooldown: old.cooldown,
        });
      else if (p.place === "随行") p.place = "球内";
    }
    S.dawn = false;
    S.dawnSnapshot = null;
  }
}
function scavenge(p) {
  const reason = moveReason(p, "随行");
  if (reason) return toast(reason);
  if (combat(p)) return toast("战斗伙伴不拾荒");
  p.place = "随行";
  p.scavenging = true;
  p.working = false;
  p.revision++;
  bubble(p.name + "开始在主人 10 格圈内拾荒，跑远 14 格就跟上。", p);
}
function directInteract(p, kind) {
  if (p.hp <= 0 || S.egg?.parents.includes(p.id))
    return toast("伙伴当前不能互动");
  if (kind === "food") feed(p);
  else if (kind === "gear") equip(p, "工匠齿轮");
  else if (kind === "ball")
    pay({ 空球: 1 }, () => {
      p.binding = (p.binding || 0) + 1;
      p.oldBallInvalid = true;
      toast("空球补绑完成，旧球已经作废");
    });
  else petting(p);
}
function recall(p) {
  const reason = moveReason(p, "球内");
  if (reason) return toast(reason);
  const cargo = p.cargo,
    packItems = { ...p.pack },
    total = cargo + Object.values(packItems).reduce((a, b) => a + b, 0);
  if (!total) {
    movePet(p, "球内");
    render();
    return;
  }
  popup(
    "收球前 · 卸货预览",
    `<div class="unload-preview"><b>工作货舱：木头 ×${cargo}</b><p>随身驮包：${
      Object.entries(packItems)
        .map(([k, n]) => `${k} ×${n}`)
        .join("、") || "空"
    }</p><p>确认后全部交给主人，再收入原球。</p></div>` +
      primary(
        "确认卸货并收球",
        change(() => {
          const block = moveReason(p, "球内");
          if (block) return toast(block);
          if (
            p.cargo !== cargo ||
            JSON.stringify(p.pack) !== JSON.stringify(packItems)
          )
            return toast("货物已经变更，请重新预览");
          S.stock.木头 = (S.stock.木头 || 0) + cargo;
          for (const [k, n] of Object.entries(packItems))
            S.stock[k] = (S.stock[k] || 0) + n;
          p.cargo = 0;
          p.pack = {};
          movePet(p, "球内");
        }),
      ),
  );
}
pages.A02 = () => {
  if (!S.bag.includes(v.pet)) v.pet = S.bag[0] ?? 0;
  const p = S.pets[v.pet];
  debug(S.dawn ? "返回灰松营地场景" : "第 1 天无基地开荒", toggleDawn);
  debug("解除当前伙伴收放冷却", () => {
    p.cooldown = 0;
  });
  return `<div class="bag-layout"><section class="paper ball-bag"><div class="section-heading"><h2>九格球袋</h2><span>${S.bag.length}/9</span></div><p class="muted">随行 <b>${followers().length}/${followCap()}</b> · ${S.dawn ? "第 1 天，无基地开荒" : "每一颗球，都是一个名字"}</p><div class="nine-grid">${Array.from(
    { length: 9 },
    (_, i) => {
      const x = S.pets[S.bag[i]];
      return x
        ? btn(
            `${avatar(x, "bag-portrait")}<b>${titleOf(x)}</b><small>Lv.${x.level} · ${duty(x)}</small>`,
            set("pet", x.id),
            p.id === x.id ? "selected" : "",
            "",
            "ball-" + i,
          )
        : '<div class="empty-ball">＋<small>等一次新相遇</small></div>';
    },
  ).join(
    "",
  )}</div><div class="bag-note">${art("sphere")}<p>一球一宠，永久绑定。<br>放出 8 秒 / 收回 5 秒 / 脱战 10 秒。</p></div>${btn(S.dawn ? "返回营地场景" : "体验第 1 天无基地开荒", change(toggleDawn), "text-button")}</section><section class="paper interaction-panel"><div class="direct-bar"><div><b>手持物 · 左键直接交给它</b><small>选好手持物，再点中间伙伴。不弹窗。</small></div><div>${[
    ["food", "食物直喂"],
    ["gear", "装备直穿"],
    ["ball", "空球补绑"],
    ["", "空手摸摸"],
  ]
    .map(([key, text]) =>
      btn(text, set("held", key), (v.held || "") === key ? "selected" : ""),
    )
    .join(
      "",
    )}</div></div><div class="battle-wheel brass" aria-label="四象限伙伴环形菜单">${[
      ["north", "chop", "派工"], ["west", "cargo", "互动"],
      ["east", "paw", "详情"], ["south", "sphere_full", "随行"],
    ].map(([pos, icon, label]) => btn(art(icon, "command-art") + "<b>" + label + "</b>",
      pos === "east" ? () => go("C01", { pet: p.id }) : set("drawer", pos),
      "wheel-command " + pos)).join("")}<div class="battle-center">${btn(
    avatar(p, "wheel-pet"), change(() => directInteract(p, v.held || "")), "pet-target", "", "pet-target",
  )}<b>${titleOf(p)} Lv.${p.level}</b></div></div>
  <div class="wood-drawer">${v.drawer === "north" ? `${row(
    btn(
      "派工",
      () => go("D01", { pet: p.id, step: 1 }),
      "",
      combat(p) ? "战斗伙伴不干农活" : "",
    ),
    btn(
      "跟着拾荒 · 10格",
      change(() => scavenge(p)),
      "",
      combat(p) ? "生活伙伴可拾荒" : "",
    ),
    btn("战斗", "A03"),
  )}` : v.drawer === "west" ? `${btn(art("cargo", "wheel-icon") + '<span class="sr-only">打开驮包</span>', () => pack(p), "round-action", "", "wheel-pack")}${btn(
    "♡ 摸摸互动",
    change(() => petting(p)),
  )}` : v.drawer === "south" ? `${row(
    btn(
      "跟随",
      change(() => movePet(p, "随行")),
      "",
      moveReason(p, "随行"),
    ),
    btn(
      "待命",
      change(() => {
        if (!moveReason(p, "球内")) {
          p.working = false;
          p.scavenging = false;
          p.revision++;
        }
      }),
      "",
      moveReason(p, "球内"),
    ),
    btn("收回球内", () => recall(p), "", moveReason(p, "球内")),
  )}` : duty(p)}</div><p class="wheel-footnote">空手右键伙伴，也可以选择四象限；带货收球会先预览卸货。</p></section></div>`;
};
function combatCommand(cmd) {
  S.command = cmd;
  if (cmd === "全员紧急撤回")
    followers().forEach((p) => {
      p.combat = false;
      p.cooldown = Date.now() + 10000;
    });
  bubble(
    cmd === "全员紧急撤回"
      ? "全员撤回安全位置！脱战 10 秒后可收球"
      : "战阵指令：" + cmd,
    null,
    cmd === "全员紧急撤回",
  );
}
function playerAttack() {
  S.attacks++;
  if (S.attacks % 3 === 0) bubble("黑牙响应主宠配合补刀！", S.pets[2]);
}
const visibleEvents = () =>
  S.events
    .filter((e) => !S.member || !e.owner)
    .filter(
      (e) => S.quiet !== 2 && (!S.quiet || e.urgent) && !S.pets[e.pet]?.mute,
    );
function logHistory(page = 0) {
  const pages = Math.max(1, Math.ceil(visibleEvents().length / 5));
  const body = logs(true, page) + row(
    btn("较新", () => logHistory((page + pages - 1) % pages)),
    tag(`${page + 1} / ${pages}`),
    btn("较早", () => logHistory((page + 1) % pages)),
  );
  if (dlg.open) $("history-list").innerHTML = body;
  else {
    for (const event of visibleEvents()) event.read = true;
    popup("营地日志 · 最近30条", `<div id="history-list">${body}</div>`);
  }
}
function logs(expanded = false, page = 0) {
  return `<div class="log-list">${
    visibleEvents()
      .filter((e) => expanded || (!e.read && e.expires > Date.now()))
      .sort((a, b) => expanded ? 0 : Number(!!b.urgent) - Number(!!a.urgent))
      .slice(page * 5, expanded ? page * 5 + 5 : 1)
      .map(
        (e) =>
          `<article style="--ttl:${e.expires - Date.now()}ms" class="log-entry ${e.urgent ? "urgent" : ""}"><i>${e.urgent ? "!" : "✦"}</i><p>${html(e.msg)}</p>${!expanded && e.urgent ? btn("撤回", change(() => combatCommand("全员紧急撤回")), "small") : btn("定位", () => (e.msg.includes("访客") ? go("F01") : e.pet !== null ? go("C01", { pet: e.pet }) : go("B01")), "small")}</article>`,
      )
      .join("") ||
    (expanded ? note("暂无动态") : "")
  }</div>`;
}
function rebindKey() {
  popup(
    "自定义战斗轮盘按键",
    '<form id="key-form"><label>输入一个英文字母<input id="key-input" maxlength="1" pattern="[A-Za-z]" value="' +
      S.hotkey.toUpperCase() +
      '" required></label><button class="btn primary">保存按键</button></form>',
  );
  $("key-input").select();
  $("key-form").onsubmit = (e) => {
    e.preventDefault();
    const key = $("key-input").value.toLowerCase();
    if (/^[a-z]$/.test(key)) {
      S.hotkey = key;
      render();
    }
  };
}
pages.A03 = () => {
  debug("Boss AoE 前摇预警", () => {
    followers().forEach((p) => {
      p.combat = true;
    });
    bubble("Boss AoE 前摇！全员撤回！", S.pets[2], true);
  });
  debug("演示三宠战阵", () => {
    S.level = 5;
    S.pets[7].place = "随行";
  });
  return `<div class="combat-layout"><section class="paper combat-field"><div class="section-heading"><div><span class="eyebrow">STAND TOGETHER, STAY ALIVE</span><h2>你的声音，就是他们的方向。</h2></div>${tag(`随行 ${followers().length}/${followCap()}`, "gold")}</div><div class="battle-wheel brass" aria-label="四向战斗轮盘">${[
    ["护主", "north", "5 格内，保护主人", "guard"],
    ["守点", "west", "留守指定位置", "workpost"],
    ["集火目标", "east", "跟着主人攻击", "chop"],
    ["全员紧急撤回", "south", "躲开 Boss 范围攻击", "paw"],
  ]
    .map(([cmd, pos, sub, img]) =>
      btn(
        `${art(img, "command-art")}<b>${cmd}</b><small>${sub}</small>`,
        change(() => combatCommand(cmd)),
        `wheel-command ${pos} ${S.command === cmd ? "selected" : ""}`,
      ),
    )
    .join(
      "",
    )}<div class="battle-center">${art("sphere_full", "battle-sphere")}<strong>${S.careful ? "稳妥" : "常规"}</strong><small>${S.hotkey.toUpperCase()} · 0.18 秒</small></div></div><div class="combat-settings">${btn(
    "策略：" + (S.careful ? "稳妥" : "常规"),
    change(() => {
      S.careful = !S.careful;
    }),
  )}${btn("自定义 " + S.hotkey.toUpperCase() + " 键", rebindKey)}<small>输入框与弹窗内不触发轮盘</small></div><div class="formation">${followers()
    .map(
      (p) =>
        `<article>${avatar(p)}<div><b>${p.name}</b>${badge(p)}<small>${p.job} · 低血自动后撤吃补给</small></div>${btn(
          p.mute ? "已静音" : "单宠静音",
          change(() => {
            p.mute = !p.mute;
          }),
          "small",
        )}</article>`,
    )
    .join(
      "",
    )}</div><div class="matchups"><span class="positive">火 → 冰 / 草 · 克制 ↑ +25%</span><span class="danger">火 → 冰的反制 · 抵抗 ↓ -15%</span></div>${row(
    btn("主人攻击一次", change(playerAttack)),
    btn(
      "Boss AoE 前摇",
      change(() => {
        followers().forEach((p) => {
          p.combat = true;
        });
        bubble("Boss AoE 前摇预警！请撤回", S.pets[2], true);
      }),
    ),
  )}</section><aside class="compact-log"><div class="section-heading">${btn(art("copper_bell") + "伙伴动态 " + visibleEvents().filter(e => !e.read && e.expires).length, () => logHistory(), "bell-pill")}${btn(
    "铃铛 · " + ["正常", "仅急", "静默"][S.quiet],
    change(() => {
      S.quiet = (S.quiet + 1) % 3;
    }),
    "small",
  )}</div>${logs()}</aside></div>`;
};
const orderRecipes = {
  林木订单: { 木头: 80 },
  农产料理订单: { 肉丸: 6 },
  蜂蜜矿石订单: { 蜂蜜: 12 },
};
function orderBlock(kind) {
  const cost = orderRecipes[kind];
  if (!cost) return "订单不存在";
  return (
    ownerOnly() ||
    (S.level < 2
      ? "2★ 开放商队订单"
      : S.orders.length >= 3
        ? "本周已完成 3 单"
        : S.orders.includes(kind)
          ? "同类每周只能交 1 单"
          : Object.entries(cost)
              .map(([item, n]) => {
                const b = S.boxes.find((b) => b.item === item);
                return available(b) < n
                  ? `${item}富余不足 ${n}，不能动保留底线`
                  : "";
              })
              .find(Boolean) || "")
  );
}
function deliverOrder(kind) {
  const reason = orderBlock(kind);
  if (reason) return toast(reason);
  for (const [item, n] of Object.entries(orderRecipes[kind]))
    S.boxes.find((b) => b.item === item).qty -= n;
  S.orders.push(kind);
  S.tickets++;
  const fame = Math.min(10, 120 - S.orderFame);
  S.orderFame += fame;
  S.fame += fame;
  bubble(`商队礼券 +1 · 人气 +${fame}，谢谢这份营地特产！`);
}
function bookBlock(key) {
  const m = moves[key];
  return !m
    ? "技能不存在"
    : m.boss && !(S.bosses[m.boss] >= 1)
      ? `锁定：须击败${m.boss} ≥1 次`
      : S.tickets < 3
        ? `还缺 ${3 - S.tickets} 张商队礼券`
        : "";
}
function redeemBook(key) {
  const reason = ownerOnly() || bookBlock(key);
  if (reason) return toast(reason);
  S.tickets -= 3;
  S.books[key] = (S.books[key] || 0) + 1;
  toast("获得技能书「" + key + "」");
}
function recruitBlock() {
  return !S.seen.includes("冰猎犬")
    ? "先在野外见闻冰猎犬"
    : S.level < 2
      ? "2★ 开放慕名来访"
      : S.recruited
        ? "霜牙已经加入"
        : !S.wish
          ? "先满足料理或参观心愿"
          : S.bag.length >= 9
            ? "九格球袋已满"
            : shortage({ 空球: 1 });
}
function recruit() {
  const reason = recruitBlock();
  if (reason) return toast(reason);
  pay({ 空球: 1 }, () => {
    addPet(
      makePet("霜牙", "冰猎犬", 1, {
        traits: ["冷链皮毛"],
        personality: "警觉",
        bond: 25,
        place: "球内",
        xp: 0,
        dayXP: 0,
      }),
    );
    S.recruited = true;
    bubble("霜牙加入了！零理智，100% 和平收服。");
  });
}
function visitors() {
  const seen = S.seen.includes("冰猎犬"),
    p = makePet("霜牙", "冰猎犬", 1, {
      traits: ["冷链皮毛"],
      personality: "警觉",
    });
  return `<div class="visitor-layout"><section class="visitor-scene"><span class="eyebrow">SOMEONE FOLLOWED THE SCENT</span>${avatar(p, "visitor-art")}<div class="visitor-speech">「听说这里的厨房，很暖和。」</div><h2>${seen ? "冰猎犬 · 霜牙" : "还没有新的访客"}</h2><p>${seen ? "已见闻物种 · 东口停留 1.6 天" : "先去野外，留下你们相遇的见闻。"}</p></section>${pane(
    "留下一份心愿，成为一家人。",
    row(badge(p), tag("冷链皮毛", "positive"), tag("警觉 · 纯气质")),
    note("满足心愿 100% 零理智和平收服。不接待也没有惩罚。"),
    `<div class="visitor-wishes">${btn(
      art("ration") + "招牌料理 ×1",
      change(() =>
        pay({ 招牌料理: 1 }, () => {
          S.wish = true;
        }),
      ),
      "",
      !seen
        ? "先在野外见闻冰猎犬"
        : shortage({ 招牌料理: 1 }) || (S.wish ? "心愿已满足" : ""),
    )}${btn(
      art("building-feeder") + "参观人气厨房",
      change(() => {
        S.wish = true;
      }),
      "",
      !seen
        ? "先在野外见闻冰猎犬"
        : !S.districts.includes("人气厨房")
          ? "先点亮人气厨房"
          : S.wish
            ? "心愿已满足"
            : "",
    )}</div>`,
    S.wish
      ? tag("心愿已满足", "positive")
      : note("料理带着营地香气，访客好感翻倍。"),
    row(
      primary(
        S.recruited ? "已成为伙伴" : "交付并和平招揽",
        change(recruit),
        recruitBlock(),
      ),
      btn("去东口看看", "B01"),
    ),
  )}</div>`;
}
function caravan() {
  const selected = v.book || "顺手归拢";
  const orders = pane(
    "本周商队 · 三份心意就够了",
    `<div class="caravan-numbers"><b>${S.orders.length}/3<small>本周交单 · 第 ${S.week} 周</small></b><b>${S.tickets}<small>商队礼券</small></b><b>${S.orderFame}/120<small>订单终身人气</small></b></div>`,
    note(
      "每周限 3 单，同类限 1 单。只收超出仓库保留底线的富余库存，不发金块。",
    ),
    `<div class="orders">${Object.entries(orderRecipes)
      .map(
        ([name, cost]) =>
          `<article><div>${art("cargo")}<b>${name}</b><small>${costText(cost)}</small></div><p>商队礼券 ×1 + 人气 +${Math.min(10, 120 - S.orderFame)}</p>${primary(
            "交付「" + name + "」",
            change(() => deliverOrder(name)),
            orderBlock(name),
          )}</article>`,
      )
      .join("")}</div>`,
  );
  const books = pane(
    "3 张礼券，自选一本技能书",
    note("高阶首领技能书须先击败对应四季首领 ≥1 次。"),
    `<label>选择技能书<select id="book-select">${Object.keys(moves)
      .map(
        (k) =>
          `<option value="${k}" ${selected === k ? "selected" : ""}>${k}${moves[k].boss ? " · " + moves[k].boss : ""}</option>`,
      )
      .join(
        "",
      )}</select></label><div class="book-preview">${art(moves[selected].art, "feature-art")}<h3>${selected}</h3><p>${moves[selected].effect}</p>${tag(moves[selected].kind)}</div>`,
    primary(
      "礼券 ×3 兑换技能书",
      change(() => redeemBook(selected)),
      ownerOnly() || bookBlock(selected),
    ),
    `<div class="boss-locks">${Object.entries(moves)
      .filter(([, m]) => m.boss)
      .map(
        ([k, m]) =>
          `<div><b>${k}</b><span>${S.bosses[m.boss] >= 1 ? "已解锁 · 击败 " + m.boss : "锁定：须击败" + m.boss + " ≥1 次"}</span></div>`,
      )
      .join("")}</div>`,
  );
  return `<div class="two-col">${orders}${books}</div>`;
}
function contestReward() {
  if (S.contest || ownerOnly() || S.level < 3) return;
  S.contest = true;
  S.tickets++;
  S.fame += 25;
  S.books.生命绽放 = (S.books.生命绽放 || 0) + 1;
  bubble("黄金伐木赛获奖！奖杯、礼券与技能书已收好。");
}
function awards() {
  const left = Math.max(0, Math.ceil((S.awardUntil - Date.now()) / 1000));
  if (left && !dlg.open) tick = setTimeout(() => render(), 500);
  return `<div class="two-col">${pane("这周，大家都很棒。", `<div class="weekly-highlight">${art("star")}<h3>黄金林场入库 184 木</h3><p>这一周，效率提升了 14%。</p></div>`, note("直达建议：肉丸最早告急，去厨房食材箱补齐过冬口粮。"), primary("去仓库备货 →", "D02"))}${pane("季节主题大赛", art("forest", "feature-art"), `<h3>秋 · 黄金伐木赛</h3>`, note("季节进度 70% 开赛，可选参赛，跳过零惩罚。获奖：奖杯 + 礼券 ×1 + 生命绽放技能书。"), primary(S.contest ? "本季已参赛获奖" : "报名并演示真实成果评奖", change(contestReward), ownerOnly() || (S.level < 3 ? "3★ 解锁季节大赛" : S.contest ? "每季只领一次奖励" : "")))}</div><section class="paper celebration"><div class="section-heading"><h2>把这个秋天，放进回忆。</h2>${btn(
    "播放 10 秒换季颁奖",
    change(() => {
      S.awardUntil = Date.now() + 10000;
    }),
  )}</div>${
    left
      ? `<div class="award-timer"><b>${left}s</b>${btn(
          "跳过回顾",
          change(() => {
            S.awardUntil = 0;
          }),
          "small",
        )}</div>`
      : ""
  }<div class="award-cards"><article>${avatar(S.pets[0])}<small>本季劳模</small><h3>★ 阿福</h3></article><article>${art("haul", "portrait")}<small>最佳拍档</small><h3>黄金伐木队</h3></article><article>${art("camp", "portrait")}<small>营地成长史</small><h3>小营 → 活力小镇</h3></article></div><div class="team-titles">${["你 · 最佳后勤官", "小雨 · 荒野捕手", "阿川 · 建筑大师"].map((s) => tag(s, "gold")).join("")}</div><p class="muted">全队玩家趣味头衔，共同留下这个季节的名字。</p></section>`;
}
function handbook() {
  const sections = [
    ["23 物种", species],
    ["6 大街区", districts],
    ["12 经典搭档", combos],
    ["20 个特性", traits],
    ["30 个技能", moves],
    ["12 纯气质性格", moods],
  ];
  const sub = v.dex || 0,
    [title, data] = sections[sub];
  return `<div class="dex-tabs">${sections.map(([title], i) => btn(title, set("dex", i), sub === i ? "selected" : "")).join("")}</div><section class="paper"><div class="section-heading"><h2>${title}</h2>${tag("每一份相遇，都有名字", "gold")}</div><div class="dex-grid">${Object.entries(
    data,
  )
    .map(
      ([key, value], i) =>
        `<article>${sub === 0 ? art(value.art, "dex-art") : sub === 1 ? art(value[0], "dex-art") : sub === 4 ? art(value.art, "dex-art") : art(sub === 2 ? "paw" : "star", "dex-art")}<small>Nº ${String(i + 1).padStart(2, "0")}</small><h3>${key}</h3><p>${html(sub === 0 ? value.job + " · " + value.routes.join(" / ") : sub === 1 ? value[1] : sub === 3 || sub === 4 ? value.effect : value)}</p>${sub === 0 ? badge({ type: key }) : ""}</article>`,
    )
    .join("")}</div></section>`;
}
pages.F01 = () => {
  debug("商队下一周", () => {
    S.week++;
    S.orders = [];
  });
  debug("击败四季首领各 1 次", () => {
    ["独眼巨鹿", "鹿鸭", "蚁狮", "夏季首领"].forEach((k) => {
      S.bosses[k] = 1;
    });
  });
  debug("补足订单富余库存", () => {
    S.boxes.forEach((b) => {
      if (b.item === "木头" && b !== S.boxes[3]) {
        b.max = 200;
        b.qty = 180;
      } else if (b.item === "肉丸") b.qty = 20;
    });
  });
  debug("未见闻冰猎犬", () => {
    S.seen = S.seen.filter((s) => s !== "冰猎犬");
  });
  return (
    tabs("sub", [
      "慕名访客",
      "每周商队订单与礼券",
      "周评、季节大赛与换季颁奖",
      "全收集图鉴",
    ]) + [visitors, caravan, awards, handbook][v.sub || 0]()
  );
};
