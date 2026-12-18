const phase = (p) =>
  p.evolved ? "正式进化" : p.level >= 5 ? "成长蜕变" : p.baby ? "幼崽" : "一阶";
const slots = (p) => (p.level >= 12 && p.evolved ? 3 : p.level >= 5 ? 2 : 1);
const duty = (p) =>
  p.hp <= 0
    ? "倒下 · 等待照料"
    : p.working
      ? p.id === 0
        ? "北林伐木"
        : p.id === 1
          ? "北林运木"
          : p.id === 4
            ? "人气厨房"
            : "在岗工作"
      : p.place === "随行"
        ? "随行" + p.job
        : p.place === "营地"
          ? "营地休息"
          : p.place === "球内"
            ? "球内待命"
            : "收藏箱中";
function feed(p) {
  if (p.hp <= 0) return toast("先复活，再给它喂食");
  pay({ 食物: 1 }, () => {
    p.hunger = Math.min(100, p.hunger + 20);
    p.mood = Math.min(100, p.mood + 5);
    const n = Math.min(6 - (p.fed || 0), 3);
    p.bond = Math.min(100, p.bond + n);
    p.fed = (p.fed || 0) + n;
    bubble("好香！" + p.name + "开心地吃下了食物", p);
  });
}
function petting(p) {
  if (p.hp <= 0) return;
  const n = Math.min(3 - (p.petted || 0), 1);
  p.bond = Math.min(100, p.bond + n);
  p.petted = (p.petted || 0) + n;
  bubble(p.name + "轻轻蹭了蹭你的手。", p);
}
function equip(p, name) {
  if (p.hp <= 0 || S.egg?.parents.includes(p.id))
    return toast("伙伴现在无法换装");
  p.gear = name;
}
function pack(p) {
  popup(
    p.name + "的随身驮包",
    note("随身补给与工作货舱独立。不接收背包、球袋和伙伴球。") +
      `<div class="pack-content">${
        Object.entries(p.pack)
          .map(([k, n]) => tag(`${k} ×${n}`))
          .join("") || note("驮包空空的，带点补给出门吧。")
      }</div>` +
      row(
        btn(
          "取出全部补给",
          change(() => {
            for (const [k, n] of Object.entries(p.pack))
              S.stock[k] = (S.stock[k] || 0) + n;
            p.pack = {};
          }),
          "",
          p.hp <= 0 ? "倒下物品在掉落点" : "",
        ),
        btn(
          "放入食物 ×1",
          change(() =>
            pay({ 食物: 1 }, () => {
              p.pack.食物 = (p.pack.食物 || 0) + 1;
            }),
          ),
          "",
          shortage({ 食物: 1 }) || (p.hp <= 0 ? "伙伴已倒下" : ""),
        ),
      ),
  );
}
function simulateDeath(p) {
  if (p.hp <= 0) return;
  p.drop = { cargo: p.cargo, gear: p.gear, pack: { ...p.pack } };
  p.cargo = 0;
  p.pack = {};
  p.gear = "";
  p.hp = 0;
  p.working = false;
  p.place = "球内";
  p.revision++;
  p.bond = Math.max(0, p.bond - 5);
  bubble(p.name + "倒下了，货物已标记在原地", p, true);
}
function reviveCost(p) {
  return { 噩梦燃料: Math.min(4, 1 + Math.floor(p.level / 6)) };
}
function startRevive(p) {
  if (p.hp > 0 || p.reviveAt) return;
  pay(reviveCost(p), () => {
    p.reviveAt = Date.now() + 20000;
  });
}
function finishRevive(p) {
  if (!p.reviveAt || Date.now() < p.reviveAt)
    return toast("还在恢复中，请稍候");
  p.hp = p.maxHp / 2;
  p.reviveAt = null;
  p.place = "球内";
  bubble(p.name + "回来了，轻轻蹭蹭主人。", p);
}
function revival(p) {
  return `<div class="revival"><div>${art("heart")}<b>在这张卡办理复活</b><p>地面层监工台 · 领回恢复 50% 生命，等级、特性与已学技能完整保留。</p></div>${
    p.reviveAt
      ? row(
          primary(
            "领回复活伙伴",
            change(() => finishRevive(p)),
            Date.now() < p.reviveAt ? "恢复倒计时中" : "",
          ),
          btn(
            "演示：快进恢复倒计时",
            change(() => {
              p.reviveAt = Date.now() - 1;
            }),
          ),
        )
      : primary(
          "办理复活 · " + costText(reviveCost(p)),
          change(() => startRevive(p)),
          shortage(reviveCost(p)),
        )
  }</div>`;
}
function vital(label, n, max, cls) {
  return `<div class="vital"><div><span>${label}</span><b>${n}<small>/${max}</small></b></div>${meter(n, max, cls, label)}</div>`;
}
function profileHeader(p) {
  return `<section class="pet-header paper"><div class="hero-art ${p.shiny ? "shiny-frame" : ""}"><span class="specimen">Nº ${String(Object.keys(species).indexOf(p.type) + 1).padStart(3, "0")}</span>${avatar(p, "hero")}<span class="form-label">${p.stone ? "萌态外形 · 数值完整" : phase(p)}</span></div><div class="pet-summary"><div class="name-row"><div><span class="eyebrow">YOUR LITTLE ADVENTURE BUDDY</span><h2>${titleOf(p)} <small>Lv.${p.level}</small></h2><p>${p.type} · ${p.form || phase(p)}</p></div>${badge(p)}</div><div class="pet-tags">${tag(p.personality + " · 纯气质")}${tag(duty(p), "positive")}</div><div class="xp-label"><span>${p.level === 20 ? "满级 · 可以带徒" : "成长经验 " + p.xp + " / 1600"}</span><span>今日 ${p.dayXP}/120</span></div>${meter(p.dayXP, 120, "gold", "每日经验上限120")}<div class="vitals">${vital("生命", p.hp, p.maxHp, "hp")}${vital("饱食", p.hunger, 100, "hunger")}${vital("心情", p.mood, 100, "mood")}</div><div class="bond">♡ 亲密度 <b>${p.bond}</b>/100 <small>${moods[p.personality]}</small></div>${
    p.hp <= 0
      ? revival(p)
      : `<div class="quick-actions">${btn("派工", () => go("D01", { pet: p.id, step: 1 }), "", combat(p) ? "战斗伙伴不从事农活" : "")}${btn(
          p.place === "随行" ? "随行中" : "跟随",
          change(() => movePet(p, "随行")),
          "",
          p.place === "随行" ? "正在跟随" : moveReason(p, "随行"),
        )}${btn(
          "喂食",
          change(() => feed(p)),
          "",
          shortage({ 食物: 1 }),
        )}${btn("打开驮包", () => pack(p))}</div>`
  }</div></section>`;
}
const compatible = (p, key) => {
  const m = moves[key];
  return (
    !!m &&
    (m.jobs.split("/").includes(p.job) ||
      m.jobs === (combat(p) ? "战斗" : "生活"))
  );
};
function learnSkill(p, key, book = true) {
  if (p.hp <= 0 || !compatible(p, key) || p.learned.includes(key)) return;
  if (book && !(S.books[key] > 0)) return toast("还没有这本技能书");
  if (book) S.books[key]--;
  p.learned.push(key);
  toast("学会了「" + key + "」！可以免费替换上阵");
}
function replaceSkill(p, key, slot) {
  if (
    slot < 0 ||
    slot >= slots(p) ||
    !p.learned.includes(key) ||
    !compatible(p, key)
  )
    return;
  const existing = p.skills.indexOf(key);
  if (existing >= 0)
    [p.skills[existing], p.skills[slot]] = [p.skills[slot], p.skills[existing]];
  else p.skills[slot] = key;
}
function skillCard(p, i) {
  const key = p.skills[i],
    m = moves[key];
  if (i >= slots(p))
    return `<article class="skill-card locked">${art("lock", "skill-art")}<span class="skill-type">尚未解锁</span><h3>${i === 1 ? "Lv.5 蜕变解锁" : "Lv.12 进化解锁"}</h3><p>成长时，自然领悟下一招。</p></article>`;
  if (!m)
    return `<article class="skill-card">${art("book", "skill-art")}<span class="skill-type">已解锁</span><h3>还可以学一招</h3><p>选择一本适合工种的技能书，再免费装上它。</p></article>`;
  return `<article class="skill-card ${m.kind === "生活自动" ? "life" : m.kind === "团队光环" ? "aura" : "battle"}"><span class="skill-type">${m.kind}</span><small class="skill-cost">${m.cost}</small>${art(m.art, "skill-art")}<h3>${key}</h3><p>${m.effect}</p><span class="skill-number">0${i + 1}</span></article>`;
}
function skillsPanel(p) {
  const key = v.skill || "顺手归拢";
  return `<div class="section-heading"><h2>让它拿手的，再多一点。</h2>${tag("升级自动变强")}</div><div class="skill-grid">${[0, 1, 2].map((i) => skillCard(p, i)).join("")}</div><div class="skill-controls">${btn("用技能书学习", set("picker", v.picker === "book" ? "" : "book"))}${btn("免费替换已学技能", set("picker", v.picker === "swap" ? "" : "swap"))}<small>最多 3 招 · 在营地随时调整</small></div>${
    v.picker
      ? `<section class="inline-picker">${
          v.picker === "book"
            ? `<h3>挑一本技能书</h3>${row(
                ...Object.entries(S.books)
                  .filter(([k]) => compatible(p, k))
                  .map(([k, n]) =>
                    btn(
                      `${k} ×${n}`,
                      change(() => learnSkill(p, k)),
                      "",
                      p.learned.includes(k)
                        ? "已经学会"
                        : n < 1
                          ? "还没有技能书"
                          : "",
                    ),
                  ),
              )}${note("商队礼券 ×3 可自选已解锁技能书。")}${btn("去访客与商队", () => go("F01", { sub: 1 }))}`
            : `<h3>先选技能，再点要替换的卡</h3>${row(...p.learned.map((k) => btn(k, set("skill", k), key === k ? "selected" : "")))}${row(
                ...Array.from({ length: slots(p) }, (_, i) =>
                  btn(
                    `替换「${p.skills[i] || "空技能"}」`,
                    change(() => replaceSkill(p, key, i)),
                    "",
                    !p.learned.includes(key) ? "请先选已学技能" : "",
                  ),
                ),
              )}`
        }</section>`
      : ""
  }<section class="equipment-card"><div class="equipment-current">${art(gears[p.gear]?.[0] || "gear", "equipment-art")}<div><span class="eyebrow">ONE HELD ITEM</span><h3>${p.gear || "还没有携带装备"}</h3><p>${gears[p.gear]?.[1] || "选一件，为今天的冒险做准备。"}</p></div>${tag("1 格携带装备", "gold")}</div><div class="gear-options">${Object.entries(
    gears,
  )
    .map(([name, [img, effect]]) =>
      btn(
        `${art(img)}<b>${name}</b><small>${effect}</small>`,
        change(() => equip(p, name)),
        p.gear === name ? "selected" : "",
        p.hp <= 0 ? "请先复活" : "",
      ),
    )
    .join(
      "",
    )}</div><small class="muted">零维护税、随时免费换装</small></section>`;
}
function evolutionRoutes(p) {
  const route = (
    name,
    condition = "升级至 Lv.12",
    cost = {},
    job = p.job,
    element = species[p.type].element,
    extra = "",
  ) => ({ name, condition, cost, job, element, extra });
  const names = species[p.type].routes;
  const map = {
    猪人: [
      route(names[0], "Lv.12 · 登记补栽"),
      route(
        names[1],
        "月圆 + 月岩 ×1",
        { 月岩: 1 },
        "强攻",
        "暗",
        S.moon ? "" : "等待月圆",
      ),
    ],
    猎犬: [
      route(names[0]),
      route(names[1], "红宝石 ×1", { 红宝石: 1 }, "强攻", "火"),
      route(names[2], "蓝宝石 ×1", { 蓝宝石: 1 }, "强攻", "冰"),
      route(names[3], "紫宝石 ×1", { 紫宝石: 1 }, "强攻", "暗"),
    ],
    火猎犬: [
      route(names[0], "红宝石 ×1", { 红宝石: 1 }, "烹饪"),
      route(names[1], "升级至 Lv.12", {}, "强攻"),
    ],
    冰猎犬: [
      route(names[0], "蓝宝石 ×1", { 蓝宝石: 1 }, "消防"),
      route(names[1], "升级至 Lv.12", {}, "牵制"),
    ],
    皮弗娄牛: [
      route(names[0], "升级至 Lv.12", {}, "运输"),
      route(
        names[1],
        "亲密度 ≥75",
        {},
        "守护",
        "岩",
        p.bond >= 75 ? "" : `亲密还差 ${75 - p.bond}`,
      ),
    ],
    蜜蜂: [
      route(names[0], "升级至 Lv.12", {}, "养蜂"),
      route(
        names[1],
        "蜂王浆 ×1 / 实战救人",
        p.rescued ? {} : { 蜂王浆: 1 },
        "支援",
      ),
    ],
    石虾: [
      route(names[0], "升级至 Lv.12", {}, "采矿"),
      route(names[1], "大理石 ×1", { 大理石: 1 }, "守护"),
    ],
    水獭: [
      route(names[0]),
      route(
        names[1],
        "亲密度 ≥75",
        {},
        "钓鱼",
        "冰",
        p.bond >= 75 ? "" : "亲密度未到 75",
      ),
    ],
    伏特羊: [
      route(names[0], "雷雨天", {}, "牵制", "雷", S.storm ? "" : "等待雷雨"),
      route(names[1], "升级至 Lv.12", {}, "运输"),
    ],
    发条战车: [
      route(names[0], "升级至 Lv.12", {}, "伐木"),
      route(names[1], "齿轮 + 大理石", { 齿轮: 1, 大理石: 1 }, "守护"),
    ],
    小火龙蝇: [
      route(names[0], "红宝石 ×1", { 红宝石: 1 }, "冶炼"),
      route(names[1], "升级至 Lv.12", {}, "强攻"),
    ],
    高脚鸟: [route(names[0]), route(names[1], "升级至 Lv.12", {}, "收割")],
  };
  return map[p.type] || [route(names[0])];
}
function evolveBlock(p, r) {
  return p.hp <= 0
    ? "伙伴倒下，请先复活"
    : S.egg?.parents.includes(p.id)
      ? "亲代正在孵化"
      : p.level < 12
        ? `还差 ${12 - p.level} 级`
        : r.extra || shortage(r.cost);
}
function evolve(p, index) {
  const r = evolutionRoutes(p)[index];
  if (!r) return;
  const reason = evolveBlock(p, r);
  if (reason) return toast(reason);
  pay(r.cost, () => {
    p.evolved = true;
    p.form = r.name;
    p.job = r.job;
    p.element = r.element;
    p.working = false;
    p.revision++;
    const defaults = makePet(p.name, p.type, p.level, { job: r.job });
    defaults.learned
      .filter((k) => compatible(p, k))
      .forEach((k) => {
        if (!p.learned.includes(k)) p.learned.push(k);
      });
    p.skills = p.learned.filter((k) => compatible(p, k)).slice(0, 3);
    v.flashUntil = Date.now() + 1500;
    bubble("✦ " + p.name + "进化为「" + p.form + "」！", p);
  });
}
function evolutionPanel(p) {
  const routes = evolutionRoutes(p),
    selected = Math.min(v.route || 0, routes.length - 1),
    r = routes[selected];
  return `<section class="evolution-panel ${v.flashUntil > Date.now() ? "evolving" : ""}"><div class="section-heading"><h2>每一段成长，都有模样。</h2>${btn(
    p.stone ? "不变之石 · 开" : "不变之石 · 关",
    change(() => {
      p.stone = !p.stone;
    }),
    p.stone ? "selected" : "",
  )}</div><div class="evolution-chain">${[
    [p.baby ? "幼崽" : "一阶", "Lv.1", "直接上岗", 0.72],
    ["成长蜕变", "Lv.5", "学会第 2 招", 1],
    [r.name, "Lv.12", r.condition, 1.12],
  ]
    .map(
      ([name, lv, detail, scale], i) =>
        `<article class="evo-node ${i === 2 ? "final-node" : ""}"><span>${lv}</span><div style="--pet-scale:${scale}">${i === 0 || (i === 1 ? p.level >= 5 : p.evolved && p.form === r.name) ? avatar(p, "evo-art") : '<strong class="evo-unknown" aria-label="形态未解锁">?</strong>'}</div><h3>${name}</h3><small>${detail}</small></article>${i < 2 ? '<span class="evo-arrow">→</span>' : ""}`,
    )
    .join(
      "",
    )}</div><div class="route-options">${routes.map((r, i) => btn(`${r.name}<small>${r.job} · ${r.condition}</small>`, set("route", i), selected === i ? "selected" : "")).join("")}</div><div class="evolution-action"><div>${tag(r.job, "positive")}<p>${p.evolved && p.job !== r.job ? `换职后不再从事${p.job}，改为${r.job}；已学技能保留。` : "成长只会让它更强，日常饭量保持不变。"}</p></div>${primary(
    p.evolved ? "选择这条路线 / 换职" : "立即进化！",
    change(() => evolve(p, selected)),
    evolveBlock(p, r),
  )}</div><p class="muted">不变之石锁定萌态外形，完整保留高阶数值、驮包与全部已解锁技能。</p></section><div class="trait-grid">${p.traits.map((key) => `<article class="trait-card quality-${traits[key].quality}">${art("star")}<div><span>${traits[key].quality}色品质 · 天生特性</span><h3>${key}</h3><p>${traits[key].effect}</p></div></article>`).join("")}</div>`;
}
function mentorBlock(master, apprentice, key) {
  return !master || !apprentice
    ? "请选择师傅和徒弟"
    : master.level < 20
      ? "师傅须满 Lv.20"
      : apprentice.level >= 20
        ? "徒弟须未满级"
        : master.job !== apprentice.job
          ? "需要同工种伙伴"
          : master.owner === "队友" && (!S.shared || S.level < 4)
            ? "4★ 登记共享师傅后可借用"
            : master.hp <= 0 || apprentice.hp <= 0
              ? "伙伴倒下，先复活"
              : !master.learned.includes(key) || !compatible(apprentice, key)
                ? "师傅未掌握这招或工种不符"
                : apprentice.learned.includes(key)
                  ? "徒弟已经学会这招"
                  : S.egg?.parents.some((i) =>
                        [master.id, apprentice.id].includes(i),
                      )
                    ? "亲代正在孵化"
                    : "";
}
function bindLesson(master = 0, apprentice = 6, key = "顺手补种") {
  const reason = mentorBlock(S.pets[master], S.pets[apprentice], key);
  if (reason) return toast(reason);
  if (S.lesson) return;
  S.lesson = { master, apprentice, key, count: 0, paused: false, done: false };
}
function demonstrate() {
  const l = S.lesson;
  if (
    !l ||
    l.paused ||
    l.done ||
    mentorBlock(S.pets[l.master], S.pets[l.apprentice], l.key)
  )
    return;
  l.count++;
  if (l.count === 3) {
    learnSkill(S.pets[l.apprentice], l.key, false);
    l.done = true;
    gainXP(S.pets[l.apprentice], 30);
  }
}
function gainXP(p, n) {
  const amount = Math.max(0, Math.min(n, 120 - p.dayXP)),
    old = p.level;
  p.dayXP += amount;
  p.xp = Math.min(1600, p.xp + amount);
  if (p.level < 20)
    p.level = Math.max(
      p.level,
      Math.min(20, 1 + Math.floor(19 * Math.pow(p.xp / 1600, 1 / 1.4))),
    );
  if (old < 5 && p.level >= 5) {
    const key = makePet(p.name, p.type, 5, { job: p.job }).learned[1];
    if (key && !p.learned.includes(key)) p.learned.push(key);
    if (key && p.skills.length < 2) p.skills.push(key);
  }
}
function comparePanel(p) {
  const other = S.pets.find((x) => x.id !== p.id && x.job === p.job),
    master = v.master ?? 0,
    teachable = S.pets[master].learned.filter((k) => compatible(S.pets[6], k)),
    key = teachable.includes(v.lessonSkill)
      ? v.lessonSkill
      : teachable.find((k) => !S.pets[6].learned.includes(k)) || teachable[0],
    l = S.lesson;
  return `<div class="compare-grid">${[p, other].map((x) => (x ? `<article class="compare-card">${avatar(x)}<div><h3>${titleOf(x)} <small>Lv.${x.level}</small></h3><p>${x.job} · 今日实收 ${x.id === 0 ? S.received : x.working ? 12 : 0}</p><small>${x.traits.join(" / ")}</small><p>${x.skills.join(" · ")}</p>${tag(x.gear || "未携带装备")}</div></article>` : '<article class="compare-card empty">还没有另一位同职伙伴，遇见后再来比一比。</article>')).join("")}</div><section class="mentor-card"><div class="section-heading"><h2>把拿手的，教给下一位。</h2>${tag("Lv.20 师傅带徒", "gold")}</div><p>同营、同工种，安全示范 3 次，直接教会 1 个师傅已学技能。</p>${row(
    btn(
      "共享师傅：" + (S.shared ? "已登记" : "未登记"),
      change(() => {
        S.shared = !S.shared;
      }),
      "",
      S.level < 4 ? "4★ 解锁共享师傅" : "",
    ),
    btn("阿福 · 本营", set("master", 0), master === 0 ? "selected" : ""),
    btn("老松 · 队友", set("master", 9), master === 9 ? "selected" : ""),
  )}<div class="lesson-topics">${row(...teachable.map((k) => btn("课题 · " + k, set("lessonSkill", k), key === k ? "selected" : "", l ? "先解除当前关系再开新课题" : S.pets[6].learned.includes(k) ? "徒弟已经学会" : "")))}</div><div class="lesson-pair">${avatar(S.pets[l?.master ?? master])}<span>→ <b>${l?.key || key}</b> →</span>${avatar(S.pets[6])}<b>小胖 · Lv.${S.pets[6].level}</b></div>${meter(l?.count || 0, 3, "gold", "带徒示范进度")}<p class="lesson-status">${l ? `${l.count}/3 次 · ${l.done ? "已出师，学会了「" + l.key + "」" : l.paused ? "课程已暂停" : "等待下一次安全示范"}` : "还没有绑定课题"}</p>${
    l
      ? row(
          btn(
            "安全示范一次",
            change(demonstrate),
            "",
            l.done
              ? "本课题已出师"
              : l.paused
                ? "先继续课程"
                : mentorBlock(S.pets[l.master], S.pets[l.apprentice], l.key),
          ),
          btn(
            l.paused ? "继续带徒" : "暂停带徒",
            change(() => {
              l.paused = !l.paused;
            }),
            "",
            l.done ? "本课题已出师" : "",
          ),
          btn(
            "解除关系",
            change(() => {
              S.lesson = null;
            }),
          ),
        )
      : primary(
          "绑定师徒 · 教" + (key || "新技能"),
          change(() => bindLesson(master, 6, key)),
          mentorBlock(S.pets[master], S.pets[6], key),
        )
  }</section>`;
}
pages.C01 = () => {
  const filtered = S.pets.filter(
    (p) =>
      !v.filter ||
      (v.filter === 1 && p.working) ||
      (v.filter === 2 && combat(p)) ||
      (v.filter === 3 && p.hp <= 0),
  );
  if (filtered.length && !filtered.some((p) => p.id === v.pet)) {
    v.pet = filtered[0].id;
    v.route = 0;
  }
  const p = S.pets[v.pet] || S.pets[0];
  debug("当前伙伴倒下", () => simulateDeath(p));
  debug("当前伙伴升至 Lv.12", () => {
    p.level = 12;
    p.evolved = false;
  });
  debug("月圆与雷雨", () => {
    S.moon = true;
    S.storm = true;
  });
  debug("当前伙伴亲密度达到 75", () => {
    p.bond = Math.max(75, p.bond);
  });
  if (p.reviveAt > Date.now() && !dlg.open)
    tick = setTimeout(() => render(), 1000);
  v.arrow = (delta) => {
    if (!filtered.length) return;
    const at = filtered.findIndex((x) => x.id === v.pet);
    v.pet = filtered[(at + delta + filtered.length) % filtered.length].id;
    v.route = 0;
    render();
  };
  return `<div class="companion-layout"><aside class="roster paper"><div class="section-heading"><h2>我的伙伴</h2><small>${S.pets.length} 位</small></div>${tabs("filter", ["全部", "工作", "战斗", "倒下"])}<div class="roster-list">${
    filtered
      .map((x) =>
        btn(
          `${avatar(x, "roster-avatar")}<span class="roster-info"><b>${titleOf(x)} <small>Lv.${x.level}</small></b><span>${x.type} ${badge(x)}</span><small>${duty(x)}</small></span>`,
          change(() => {
            v.pet = x.id;
            v.route = 0;
          }),
          x.id === p.id ? "selected" : "",
          "",
          "pet-" + x.id,
        ),
      )
      .join("") || '<p class="empty">这个分类还没有伙伴</p>'
  }</div><p class="roster-tip">← → 方向键切换伙伴<br>保留当前子页签</p></aside><article class="pet-detail">${profileHeader(p)}<section class="pet-tabs paper">${tabs("sub", ["技能与装备", "进化与特性", "对比与带徒"])}<div class="pet-tab-content">${[skillsPanel, evolutionPanel, comparePanel][v.sub || 0](p)}</div></section></article></div>`;
};
