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
  )}</div><div class="bag-note">${art("sphere")}<p>一球一宠，永久绑定。<br>放出 8 秒 / 收回 5 秒 / 脱战 10 秒。</p></div>${btn(p.type === "蝴蝶" ? "花艺派工 · 预览示例" : "蝴蝶花圃预览示例", gardenExample, "garden-link")}${btn(S.dawn ? "返回营地场景" : "体验第 1 天无基地开荒", change(toggleDawn), "text-button")}</section><section class="paper interaction-panel"><div class="direct-bar"><div><b>手持物 · 左键直接交给它</b><small>选好手持物，再点中间伙伴。不弹窗。</small></div><div>${[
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
  if (cmd === "集火目标" && v.targetGone) return toast("原目标已离开，请重新指向");
  S.command = cmd;
  if (cmd === "全员紧急撤回")
    followers().forEach((p) => {
      p.combat = false;
      p.cooldown = Date.now() + 10000;
    });
  bubble(
    cmd === "全员紧急撤回"
      ? "全员撤回安全位置！脱战 10 秒后可收球"
      : "战阵指令：" + (cmd === "集火目标" ? "集火 · 猎犬" : cmd === "守点" ? "守住按下时的位置" : cmd),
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
  debug(v.targetGone ? "恢复集火目标" : "模拟目标离开", () => { v.targetGone = !v.targetGone; });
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
    ["守点", "west", "守住按下时的位置", "workpost"],
    ["集火目标", "east", v.targetGone ? "原目标已离开" : "集火 · 猎犬", "chop"],
    ["全员紧急撤回", "south", "躲开 Boss 范围攻击", "paw"],
  ]
    .map(([cmd, pos, sub, img]) =>
      btn(
        `${art(img, "command-art")}<b>${cmd}</b><small>${sub}</small>`,
        change(() => combatCommand(cmd)),
        `wheel-command ${pos} ${S.command === cmd ? "selected" : ""}`,
        pos === "east" && v.targetGone ? "目标失效，请重新指向" : "",
      ),
    )
    .join(
      "",
    )}<div class="battle-center">${art("sphere_full", "battle-sphere")}<strong>${S.careful ? "稳妥" : "常规"}</strong><small>${S.hotkey.toUpperCase()} · 0.18 秒</small></div></div><div class="combat-settings">${btn(
    "策略：" + (S.careful ? "稳妥" : "常规"),
    change(() => {
      S.careful = !S.careful;
    }),
  )}${btn("自定义 " + S.hotkey.toUpperCase() + " 键", rebindKey)}<small>按下锁定 · 划动选令 · 松开确认 · Esc 取消</small></div><div class="aim-example">
    <svg viewBox="0 0 205 90" width="205" height="90" aria-label="预计技能区域示意">
      <defs><clipPath id="skill-boundary"><circle cx="121" cy="45" r="39"/></clipPath></defs>
      <circle cx="121" cy="45" r="39" fill="none" stroke="currentColor" stroke-dasharray="3 4"/>
      <path clip-path="url(#skill-boundary)" fill="#71bca8" opacity=".85" d="${v.shape === 'beam' ? 'M99 38 H180 V52 H99Z' : 'M87 45 L132 0 H180 V90 H132Z'}"/>
      <path d="M35 45H170" stroke="currentColor" stroke-dasharray="2 3"/>
      <circle cx="${v.shape === 'beam' ? 99 : 87}" cy="45" r="5" fill="#173d34"/>
      <circle cx="121" cy="45" r="5" fill="#f8ce6a" stroke="#694022"/>
    </svg><div><strong>出招预警 · ${v.shape === "beam" ? "穿透窄带" : "前方扇区"}</strong>
    <small>绿区是预计命中范围，金点是主目标。</small>
    ${row(btn("寒流吐息",set("shape","cone"),v.shape==="beam"?"small":"small selected"),btn("启迪光束",set("shape","beam"),v.shape==="beam"?"small selected":"small"))}</div></div><div class="formation">${followers()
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
function visitorBlock() {
  if (S.recruited) return "霜牙已经加入";
  if (!S.seen.includes("冰猎犬")) return "先在野外见闻冰猎犬";
  return S.districts.some(name => ["香气厨房", "蜜蜂花园", "温暖营火"].includes(name))
    ? "" : "先启用香气厨房、蜜蜂花园或温暖营火";
}
function wishBlock(greet) {
  const absent = visitorBlock();
  if (absent) return absent;
  if (S.wish) return "心愿已满足";
  if (!greet) return shortage({ 招牌料理: 1 });
  return S.pets.some(p => p.type === "冰猎犬" && p.hp > 0 && ["营地", "随行"].includes(p.place))
    ? "" : "请让一只健康的同类伙伴到场";
}
function meetWish(greet) {
  pay(greet ? {} : { 招牌料理: 1 }, () => { S.wish = true; }, () => wishBlock(greet));
}
function recruitBlock() {
  return visitorBlock() || (!S.wish ? "先提供料理或让同类打招呼" :
    S.bag.length >= 9 ? "九格球袋已满" : shortage({ 空球: 1 }));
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
  const absent = visitorBlock();
  if (absent) return pane(S.recruited ? "霜牙已成为伙伴" : "还没有新的访客",
    note(absent), note("有吸引条件时，每营每日只判定一次，15% 几率来访。来客停留两天。"),
    btn(S.recruited ? "查看伙伴" : "返回营地", S.recruited ? "C01" : "B01"));
  const p = makePet("霜牙", "冰猎犬", 1, {
    traits: ["冷链皮毛"],
    personality: "警觉",
  });
  return `<div class="visitor-layout"><section class="visitor-scene"><span class="eyebrow">SOMEONE FOLLOWED THE SCENT</span>${avatar(p, "visitor-art")}<div class="visitor-speech">「闻到厨房的香气了。」</div><h2>冰猎犬 · 霜牙</h2><p>已见闻物种 · 东口还停留 1.6 天</p></section>${pane(
    "留下一份心愿，成为一家人。",
    row(badge(p), tag("冷链皮毛", "positive"), tag("警觉 · 纯气质")),
    note("给一份合规料理或请同类打招呼，再用一枚空球收留。不消耗理智，不接待也无惩罚。"),
    `<div class="visitor-wishes">${btn(
      art("ration") + "招牌料理 ×1", change(() => meetWish(false)), "", wishBlock(false),
    )}${btn(
      art("icehound") + "同类伙伴打招呼", change(() => meetWish(true)), "", wishBlock(true),
    )}</div>`,
    S.wish ? tag("心愿已满足", "positive") : note("两个心愿任选其一。"),
    row(
      primary(
        "空球 ×1 · 和平收留",
        change(recruit),
        recruitBlock(),
      ),
      btn("去东口看看", "B01"),
    ),
  )}</div>`;
}
const tributeCosts = {
  林木箱: { 木头: 40 },
  料理箱: { 肉丸: 10 },
  蜂蜜矿石箱: { 蜂蜜: 10, 石头: 20 },
};
function tributePlan(name) {
  if (ownerOnly()) return { reason: ownerOnly() };
  if (S.level < 2) return { reason: "营地 Lv.2 开放" };
  if (!Object.hasOwn(tributeCosts, name)) return { reason: "没有这种贡箱" };
  if (S.tributeCrates.includes(name)) return { reason: "已打包，待送猪王" };
  if (S.tributeCrates.length >= 3) return { reason: "本周三箱均已打包" };
  // Stage all withdrawals before subtracting either ingredient.
  const picks = [];
  for (const [item, qty] of Object.entries(tributeCosts[name])) {
    let left = qty;
    for (const box of S.boxes) {
      if (box.item !== item || box.owner === "队友" || box === S.boxes[3]) continue;
      const count = Math.min(left, available(box));
      if (count > 0) picks.push({ box, count });
      left -= count;
      if (!left) break;
    }
    if (left) return { reason: `授权仓富余不足，还缺${item} ×${left}` };
  }
  return { picks };
}
function packTribute(name) {
  const { reason, picks } = tributePlan(name);
  if (reason) return toast(reason);
  for (const { box, count } of picks) box.qty -= count;
  S.tributeCrates.push(name);
  bubble(name + "已打包，需到猪王身边交付。");
}
function tribute() {
  const choices = Object.entries(tributeCosts).map(([name, cost]) => {
    const { reason, picks } = tributePlan(name);
    const source = picks?.map(({ box, count }) => html(box.name) + " ×" + count).join("、");
    return `<article><div>${art("cargo")}<b>${name}</b><small>${costText(cost)}</small></div>
      ${source ? note("取自 " + source) : ""}${btn("打包" + name, change(() => packTribute(name)), "", reason)}</article>`;
  }).join("");
  return `<div class="two-col">${pane("猪王贡箱 · Lv.2", note("只用本人授权仓的富余材料，保留底线与预留不动。"),
    `<div class="tribute-choices">${choices}</div>`)}${pane("带到猪王身边",
    tag("待送 " + S.tributeCrates.length + " 箱", "gold"), note("每人每游戏周最多交 3 箱，每类 1 箱。打包不算交付。"),
    note("本人持箱或派自己的皮弗娄牛送到猪王身边。网页只演示打包，不发放奖励。"),
    note("交付后各有一半机会获得诱饵、夜行、重锤球之一，或指定基础生活技能书。"),
    note("不出金块、首领技能书或进阶装备。"), btn("查看授权仓", "D02"))}</div>`;
}
function bossLedger() {
  const tiers = [
    ["四季入门", seasonalBosses, "四季核心 · 对应首领技能书"],
    ["荒野强敌", [...Object.keys(wildDrops), "邪天翁", "帝王蟹", "大霜鲨"], "海洋三强敌为可选挑战，不替代营地升级首杀"],
    ["暗影终局", ["噩梦猪人", "远古织影者", "墨荒三煞", "巨大洞穴蠕虫"], "远古织影者 · 对应暗影路线"],
    ["月亮终局", ["天体英雄", "晶化巨鹿", "装甲熊獾", "附身座狼"], "天体英雄 · 对应月亮路线"],
  ];
  return note("讨伐录只读。在场参战才记功，暗影、月亮两线可任选先后。") +
    `<div class="two-col">${tiers.map(([name, bosses, hint], i) => {
      const count = bosses.filter(boss => S.bosses[boss]).length;
      return pane(`${i + 1} · ${name} ${tag(count + "/" + bosses.length, "gold")}`, note(hint),
        `<div class="boss-locks">${bosses.map(boss =>
          `<div><b>${boss}</b><span>${S.bosses[boss] ? "已击败" : "尚未击败"}</span></div>`).join("")}</div>`);
    }).join("")}</div>`;
}
function dexGoal(def, entry, selected) {
  if (selected.shiny)
    return entry?.shiny ? "特殊变异已收藏，不改变基础能力。" : "留意带星标的伙伴，实际获得后点亮变异印章。";
  if (!entry) {
    if (def.bredOnly) return "让火猎犬和冰猎犬进行高级孵化，领取幼崽后点亮印章。";
    if (def.sphere) return "制作" + def.sphere + "，再去栖息地尝试收服。";
    return "靠近目标查看捕捉率。成功收服才会点亮印章。";
  }
  const route = selected.form || def.forms.find(form => !entry.forms.includes(form.name));
  if (route) {
    if (entry.forms.includes(route.name)) return "已收录 · 分支招式「" + route.skill + "」。";
    return "还有未收录的形态，Lv.12 到伙伴页查看进化条件。";
  }
  return entry.shiny ? "所有形态已收录，可点下方立绘对照。" : "分支已齐，继续寻找带星标的特殊变异。";
}
function dexDetail(def, seen, entry) {
  const no = String(def.number).padStart(2, "0");
  const landscape = art("journal_" + def.habitat, "dex-landscape");
  if (!seen) return `<div class="dex-clue">
    <span class="eyebrow">Nº ${no} · 尚未见闻</span>
    <div class="dex-scene">${landscape}<div class="dex-shadow" aria-hidden="true">${specimenArt(def)}</div></div>
    <h2>${def.bredOnly ? "繁育线索" : def.location + " · " + def.activity}</h2>
    <p>${def.clue}</p><div class="dex-goal"><b>下一步</b>
      ${def.bredOnly ? "尝试高级孵化，领取幼崽后记录。" : "靠近野生生物或检查它，翻阅本页不会解锁见闻。"}</div></div>`;
  const forms = [
    { title: "基础", earned: !!entry },
    ...def.forms.map((form, i) => ({ form, title: "进化 " + (i + 1), earned: entry?.forms.includes(form.name) })),
    { title: "变异", shiny: true, earned: !!entry?.shiny },
  ];
  const index = v.dexSpecies === def.number && forms[v.dexForm] ? v.dexForm : 0;
  const selected = forms[index], branch = selected.earned && selected.form;
  function thumbnail(option) {
    if (option !== forms[0] && !option.earned)
      return '<b class="dex-mystery" aria-label="未获得立绘">?</b>';
    const form = option.shiny ? def.forms.find(f => f.name === entry.shinyForm) : option.form;
    return specimenArt(def, form, option.shiny, option.title) +
      (option.shiny ? '<b class="sparkle" aria-label="特殊变异">★</b>' : "");
  }
  const goal = dexGoal(def, entry, selected);
  const candidates = S.pets.filter(p => p.type === def.name && isOwnedPet(p));
  const pet = candidates.find(p => !p.evolved && p.hp > 0) || candidates.find(p => p.form === branch?.name) || candidates[0];
  const route = branch || def.forms.find(form => !entry?.forms.includes(form.name));
  const jump = pet && btn("看伙伴", () => go("C01", { pet: pet.id, sub: 1,
    route: route && def.forms.indexOf(route) }), "small", "", "dex-detail");
  return `<div class="dex-spread">
    <div class="dex-feature"><div class="dex-scene">${landscape}<div class="dex-specimen">${thumbnail(selected)}</div></div>
      <div><span class="eyebrow">Nº ${no} · ${selected.earned ? "已获得" : index ? "尚未获得" : "已见闻"}</span>
        <h2>${def.name}</h2><h3>${branch?.name || (selected.shiny ? "特殊变异" : index ? selected.title : "基础形态")}</h3>
        ${row(badge({ type: def.name, element: branch?.element }), tag(branch?.job || def.job, "positive"))}
      </div></div>
    <div class="dex-facts"><b>生命 ${def.health}</b><b>${def.canFight ? "攻击 " + def.damage : "不参战"}</b>
      <span>${def.location} · ${def.activity} · ${def.diet}</span></div>
    <p class="dex-talent"><b>${def.talent}</b> ${def.habit}</p>
    <div class="dex-goal"><b>下一步</b><span>${goal}</span>${jump || ""}</div>
    <div class="dex-forms">${forms.map((option, i) => btn(
      `<span class="dex-mini">${thumbnail(option)}</span>${option.title}${option.earned ? art("journal_seal", "dex-seal", "已收藏") : ""}`,
      change(() => { v.dexSpecies = def.number; v.dexForm = i; }),
      index === i ? "selected" : "", "", "dex-form-" + i)).join("")}</div>
  </div>`;
}
function speciesHandbook() {
  const all = Object.values(species), seen = def => !!S.collection[def.name] || S.seen.includes(def.name);
  const entries = Object.values(S.collection), count = all.filter(seen).length;
  const groups = ["全部", "生产", "守卫", "运输"], filter = v.dexRole || 0;
  const list = all.filter(def => !filter || (def.role === "guard" ? 2 : def.role === "haul" ? 3 : 1) === filter);
  const selected = list.find(def => def.number === v.dexSpecies) || list.find(seen) || list[0];
  const columns = list.length > 20 ? 7 : list.length > 9 ? 5 : Math.min(3, list.length);
  const controls = groups.map((label, i) => btn(label, change(() => {
    v.dexRole = i;
    v.dexForm = 0;
  }), filter === i ? "selected" : "", "", "dex-role-" + i)).join("");
  const grid = list.map(def => {
    const known = seen(def), no = String(def.number).padStart(2, "0");
    const status = S.collection[def.name] ? art("journal_seal", "dex-seal", "已收服") : "";
    const label = known ? def.name : "未知伙伴，查看匿名线索";
    const pick = change(() => { v.dexSpecies = def.number; v.dexForm = 0; });
    return `<article>${btn(`<span class="dex-number">${no}</span>
      <span class="dex-tile ${known ? "" : "dex-shadow"}" aria-hidden="true">${specimenArt(def)}</span>
      <span class="dex-sr">${label}</span>${status}`, pick,
      selected === def ? "selected" : "", "", "dex-entry-" + no)}</article>`;
  }).join("");
  return `<section class="paper dex-journal"><div class="dex-status">
    ${art("journal_book")}<b>见闻 ${count} / ${all.length}</b>${meter(count, all.length, "gold", "物种见闻")}
    <b>收服 ${entries.length}</b><b>分支 ${entries.reduce((sum, item) => sum + item.forms.length, 0)}</b>
    <b>特殊变异 ${entries.filter(item => item.shiny).length}</b></div>
    <div class="dex-pages"><section class="dex-index"><div class="dex-controls">${controls}</div>
      <div class="dex-matrix" style="--columns:${columns}">${grid}</div>
      <p>${art("journal_seal", "dex-legend")} 收服印章 · 选墨色剪影查看线索</p></section>
      <section class="dex-detail" aria-live="polite">${dexDetail(selected, seen(selected), S.collection[selected.name])}</section>
    </div></section>`;
}
function handbook() {
  const sections = [
    ["物种", species], ["街区", districts], ["搭档", combos],
    ["特性", traits], ["技能", moves], ["性格", moods],
  ];
  const sub = v.dex || 0, [title, data] = sections[sub];
  const bar = `<div class="dex-tabs">${sections.map(([label, list], i) =>
    btn(label + " " + Object.keys(list).length, set("dex", i), sub === i ? "selected" : "")).join("")}</div>`;
  if (!sub) return bar + speciesHandbook();
  const cards = Object.entries(data).map(([key, value], i) => {
    const icon = sub === 1 ? value[0] : sub === 4 ? value.art : sub === 2 ? "paw" : "star";
    const detail = sub === 1 ? value[1] : sub === 3 || sub === 4 ? value.effect : value;
    const kind = sub === 4 ? tag(value.kind) : "";
    return `<article>${art(icon, "dex-art")}<small>Nº ${String(i + 1).padStart(2, "0")}</small>
      <h3>${key}</h3>${kind}<p>${html(detail)}</p></article>`;
  }).join("");
  return bar + `<section class="paper"><div class="section-heading"><h2>${title}</h2>${tag("共 " + Object.keys(data).length + " 项", "gold")}</div><div class="dex-grid">${cards}</div></section>`;
}
pages.F01 = () => {
  debug("演示四季首领已击败", () => {
    for (const name of seasonalBosses) S.bosses[name] = 1;
  });
  debug("未见闻冰猎犬", () => {
    S.seen = S.seen.filter((s) => s !== "冰猎犬");
  });
  return (
    tabs("sub", ["循香流浪宠", "猪王贡箱", "四阶Boss讨伐录", "27物种全图鉴"]) +
    [visitors, tribute, bossLedger, handbook][v.sub || 0]()
  );
};
