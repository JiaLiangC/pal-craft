const phase = (p) =>
  p.ascended ? "裂隙升华" : p.evolved ? "正式进化" : p.level >= 5 ? "成长蜕变" : p.baby ? "幼崽" : "一阶";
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
            ? "香气厨房"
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
  return `<section class="pet-header paper"><div class="hero-art ${p.shiny ? "shiny-frame" : ""}"><span class="specimen">Nº ${String(Object.keys(species).indexOf(p.type) + 1).padStart(3, "0")}</span>${avatar(p, "hero")}<span class="form-label">${p.stone ? "萌态外形 · 数值完整" : phase(p)}</span></div><div class="pet-summary"><div class="name-row"><div><span class="eyebrow">${p.job} · ${duty(p)}</span><h2>${titleOf(p)} <small>Lv.${p.level}</small></h2><p>${p.type} · ${p.form || phase(p)}</p></div>${badge(p)}</div><div class="pet-tags">${tag(p.personality + " · 纯气质")}${tag(p.place, "positive")}</div><div class="xp-label"><span>${p.level === 20 ? "满级 · 可以带徒" : "成长经验 " + p.xp + " / 1600"}</span><span>今日 ${p.dayXP}/120</span></div>${meter(p.dayXP, 120, "gold", "每日经验上限120")}<div class="vitals">${vital("生命", p.hp, p.maxHp, "hp")}${vital("饱食", p.hunger, 100, "hunger")}${vital("心情", p.mood, 100, "mood")}</div><div class="bond">♡ 亲密度 <b>${p.bond}</b>/100 <small>${moods[p.personality]}</small></div>${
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
const presetLabel = key => key === "camp" ? "营地" : "冒险";
const otherPreset = preset => preset === "camp" ? "adventure" : "camp";
function compatible(p, key) {
  const def = species[p.type];
  const branch = p.evolved && def.forms.find(f => f.name === p.form);
  const pool = branch?.allowed || (p.level < 5 && def.young) || def.allowed;
  return !!moves[key] && pool.includes(key);
}
// Mirror pal_skills.fill: keep legal slots in place; reserve a matching
// new last slot, then fill holes by preset preference and learned order.
function fillMoves(p, list, preset, unlocked) {
  const chosen = [], n = slots(p);
  const valid = key => p.learned.includes(key) && compatible(p, key) && !chosen.includes(key);
  (list || []).slice(0, n).forEach((key, i) => {
    if (valid(key)) chosen[i] = key;
  });
  if (unlocked && !chosen[n - 1] && moves[unlocked].preset === preset && valid(unlocked))
    chosen[n - 1] = unlocked;
  let next = 0;
  for (const preferred of [true, false]) {
    for (const key of p.learned) {
      while (chosen[next]) next++;
      if (next >= n) return chosen;
      if (valid(key) && (!preferred || moves[key].preset === preset)) chosen[next] = key;
    }
  }
  return chosen.filter(Boolean);
}
function normalizeMoves(p, unlocked) {
  p.skills = fillMoves(p, p.skills, p.preset, unlocked);
  if (p.reserveSkills) p.reserveSkills = fillMoves(p, p.reserveSkills, otherPreset(p.preset), unlocked);
}
function switchPreset(p, preset) {
  if (p.preset === preset) return;
  const old = p.skills;
  p.skills = fillMoves(p, p.reserveSkills, preset);
  p.reserveSkills = old;
  p.preset = preset;
}
function learnSkill(p, key, book = true) {
  if (p.hp <= 0 || !compatible(p, key) || p.learned.includes(key)) return;
  if (book && !(S.books[key] > 0)) return toast("还没有这本技能书");
  if (book && bookRequirement(key, p.level)) return toast(bookRequirement(key, p.level));
  if (book) S.books[key]--;
  p.learned.push(key);
  toast("学会了「" + key + "」！可以免费替换上阵");
}
// The preview is local to the open drawer. Only its neighbouring commit button
// may replace a slot, learn a skill or decrement the current inventory.
function companionLock(p) {
  if (p.hp <= 0) return "请先复活";
  if (p.owner === "队友" || p.owned === false) return "仅主人可改配";
  if (p.place !== "营地" && p.place !== "随行") return "先放出伙伴";
  if (p.defending) return "临时防卫中，结束后再换招";
  return p.edit_blocked || "";
}

function moveInfo(p, key) {
  const move = moves[key];
  if (!move) return null;
  const extra = move.extraFor === p.type ? "可选强化：" + move.extra : "";
  return { ...move, extra };
}

function rehearsal(p, key) {
  const m = moveInfo(p, key);
  const jobs = {
    干劲号子: "伐木", 连斧破木: "伐木", 重锤碎石: "采矿", 矿脉嗅觉: "采矿",
    大宗驮运: "搬运", 急单飞奔: "疾跑", 顺手归拢: "拾取", 顺手补种: "补种",
    蜜香照料: "照料", 灶火掌勺: "烹饪", 精打细算: "加工", 冰霜灭火: "消防", 样品整理: "理货",
  };
  let label = "共用施法动作";
  if (m.kind.includes("被动")) label = "被动生效 · 无独立动作";
  else if (m.kind.startsWith("生活")) label = "生活演示 · " + (jobs[key] || "工作");
  else if (m.kind === "团队光环" || ["蜂蜜急救", "岩盾缩壳"].includes(key)) label = "共用守护动作";
  else if (p.type.includes("猎犬"))
    label = ["群猎扑击", "影牙破甲"].includes(key) ? "共用原生扑跃" :
      ["炽焰连袭", "碎冰重击"].includes(key) ? "共用原生攻击" : "共用原生嚎叫";
  else if (p.type === "皮弗娄牛")
    label = key === "铁角截击" && (p.stone || p.form !== "铁角护卫") ? "招牌动作 · 冲锋" : "共用原生吼叫";
  else if ((!p.evolved || p.stone) && (
    (p.type === "伏特羊" && ["雷鸣打断", "苍雷降临"].includes(key)) ||
    (p.type === "蜘蛛战士" && key === "织网伏击"))) label = "招牌动作";
  return `<div class="rehearsal-art">${avatar(p, "roster-avatar")}${art(m.art, "skill-art")}</div>
    <strong>${key}</strong><p>${label}</p><small>${m.kind} · ${m.cost}</small>
    <p>${m.effect}</p>${m.extra ? tag(m.extra + " · 缺料仍可用") : ""}
    <small>只读图示，不施放、不用书</small>`;
}

function openMoveDrawer(p, slot) {
  const current = p.skills[slot], preset = p.preset;
  const stale = () => companionLock(p) || p !== S.pets[v.pet] || p.preset !== preset ||
    p.skills[slot] !== current || slot >= slots(p) || slot > p.skills.length;
  if (stale()) return toast("当前槽位不可调整");
  const learned = (key) => p.learned.includes(key);
  const reason = (key) => {
    const at = p.skills.indexOf(key);
    if (at >= 0) return "已在第 " + (at + 1) + " 槽";
    if (!compatible(p, key)) return "当前形态不适用";
    if (!learned(key) && !(S.books[key] > 0)) return "没有技能书";
    return learned(key) ? "" : bookRequirement(key, p.level);
  };
  const available = [...new Set([...p.learned, ...Object.keys(S.books).filter(k => compatible(p, k))])]
    .filter(k => moves[k] && k !== current)
    .sort((a, b) => Number(!!reason(a)) - Number(!!reason(b)));
  const pages = Math.max(1, Math.ceil(available.length / 2));
  let page = 0;
  function preview(key) {
    if (stale()) return closePopup();
    $("c01-rehearsal").innerHTML = rehearsal(p, key);
  }
  function commit(key, book) {
    if (stale() || reason(key) || learned(key) === book) {
      closePopup();
      return toast("伙伴或背包已变化，请重新选择");
    }
    if (book) learnSkill(p, key);
    if (!learned(key)) return;
    p.skills[slot] = key;
    closePopup();
    toast("第 " + (slot + 1) + " 槽已替换为「" + key + "」");
  }
  function choices() {
    const entries = available.slice(page * 2, page * 2 + 2).map(key => {
      const m = moveInfo(p, key), book = !learned(key);
      return `<article><div class="c01-choice-name">${art(m.art)}<strong>${key}</strong>
        <small>${m.kind} · ${m.cost}</small></div><p>${m.effect}</p>
        ${m.extra ? tag(m.extra) : ""}${row(
          btn("演示", () => preview(key), "", "", "preview-" + key),
          btn(book ? "消耗 1 本并替换" : "免费替换", () => commit(key, book),
            book ? "primary" : "", reason(key), "replace-" + key),
        )}</article>`;
    });
    const turn = delta => {
      page = (page + delta + pages) % pages;
      $("c01-choices").innerHTML = choices();
      restoreFocus(delta < 0 ? "prev-skill" : "next-skill", dlg);
    };
    return (entries.join("") || note("没有替换招式。带上兼容技能书，或向同职师傅学习。")) +
      (pages > 1 ? row(
        btn("上一页", () => turn(-1), "", "", "prev-skill"),
        `${page + 1} / ${pages}`,
        btn("下一页", () => turn(1), "", "", "next-skill"),
      ) : "");
  }
  popup("第 " + (slot + 1) + " 槽 · 当前 " + (current || "空位"),
    `<div class="c01-drawer"><div>
      <div id="c01-rehearsal" aria-live="polite">${current && moves[current] ? rehearsal(p, current) : "选择招式查看演示"}</div>
      ${current && moves[current] ? btn("演示当前招式", () => preview(current)) : ""}
    </div><div id="c01-choices">${choices()}</div></div>
    ${note("替换不重置冷却，原招式仍保留在已学池。")}`);
}

function skillCard(p, i) {
  const key = p.skills[i], m = moveInfo(p, key);
  if (i >= slots(p))
    return `<article class="skill-card locked">${art("lock", "skill-art")}<span class="skill-type">尚未解锁</span><h3>${i === 1 ? "Lv.5 蜕变解锁" : "Lv.12 进化解锁"}</h3><p>成长时，自然领悟下一招。</p></article>`;
  const cls = m?.kind.startsWith("生活") ? "life" : m?.kind === "团队光环" ? "aura" : "battle";
  return btn(`${m ? `<span class="skill-type">${m.kind}</span><small class="skill-cost">${m.cost}</small>` : ""}
    ${art(m?.art || "book", "skill-art")}
    <b>${key || "还可以学一招"}</b>
    <span class="skill-description">${m?.effect || "选择已学技能或兼容技能书。"}</span>
    ${m?.extra ? `<small class="skill-extra">${m.extra}</small>` : ""}`,
    () => openMoveDrawer(p, i), "skill-card " + cls,
    companionLock(p) || (i > p.skills.length ? "先补齐前一槽" : ""), "skill-" + p.id + "-" + i);
}
function skillsPanel(p) {
  const known = () => popup(p.name + " · 已学招式",
    p.learned.map(key => {
      const move = moveInfo(p, key);
      const status = compatible(p, key) ? skillPlacement(p, key) : "已学，当前形态不适用";
      return `<article>${row(art(move.art), "<b>" + key + "</b>", tag(status))}${note(move.effect)}</article>`;
    }).join("") + note("两套预设共用已学池。关闭后点技能卡选择要替换的槽位。"));
  return `<div class="section-heading"><h2>已装 ${p.skills.length} / ${slots(p)}</h2>
    ${row(...["camp", "adventure"].map(preset => btn(presetLabel(preset), change(() => {
      if (!companionLock(p)) switchPreset(p, preset);
    }), p.preset === preset ? "selected" : "", companionLock(p))),
    btn("已学 " + p.learned.length + " 招", known))}</div>
  <div class="skill-grid">${[0, 1, 2].map(i => skillCard(p, i)).join("")}</div>
  <p class="c01-readonly">${p.receipt ? "成长回执：" + p.receipt + "<br>" : ""}点技能卡演示或换招 · 已学免费换 · 切换预设不重置冷却</p>
  <section class="equipment-card"><div class="equipment-current">${art(gears[p.gear]?.[0] || "gear", "equipment-art")}<div><span class="eyebrow">ONE HELD ITEM</span><h3>${p.gear || "还没有携带装备"}</h3><p>${gears[p.gear]?.[1] || "选一件，为今天的冒险做准备。"}</p></div>${tag("1 格携带装备", "gold")}</div><div class="gear-options">${Object.entries(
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
const riftBoss = { shadow: "远古织影者", lunar: "天体英雄" };
const riftNames = { shadow: "暗影", lunar: "月亮" };

function evolutionRoutes(p) {
  return species[p.type].forms.map(form => {
    const cost = { ...form.cost }, needs = [], missing = [];
    if (form.bond) {
      needs.push("亲密 ≥" + form.bond);
      if (p.bond < form.bond) missing.push("亲密还差 " + (form.bond - p.bond));
    }
    if (form.moon) {
      needs.push("月圆");
      if (!S.moon) missing.push("等待月圆");
    }
    if (form.storm) {
      needs.push("雷雨");
      if (!S.storm) missing.push("等待雷雨");
    }
    if (form.faction) {
      const boss = riftBoss[form.faction];
      needs.push("击败" + boss);
      if (!S.bosses[boss]) missing.push("尚未击败" + boss);
    }
    if (Object.keys(cost).length) needs.push(costText(cost));
    if (form.options.length) {
      const label = form.options.map(k => k + " ×1").join("或") + (form.rescue ? "或实战救人" : "");
      needs.push(label);
      const chosen = form.options.find(key => S.stock[key] > 0);
      if (chosen) cost[chosen] = 1;
      else if (!(form.rescue && p.rescued)) missing.push("还需" + label);
    }
    return { ...form, cost, condition: needs.join(" · ") || "自然进化", extra: missing.join("、") };
  });
}
function ascendRoutes(p) {
  return Object.entries(riftNames).map(([faction, label]) => {
    const form = species[p.type].forms.find(f => f.faction === faction);
    const cost = form && Object.keys(form.cost).length ? form.cost :
      faction === "shadow" ? { 纯粹恐惧: 1 } : { 纯粹辉煌: 1 };
    const boss = riftBoss[faction];
    return {
      id: faction, ascend: true, faction, name: label + "升华", appearance: form?.name, cost,
      condition: "击败" + boss + " · " + costText(cost),
      extra: !S.bosses[boss] ? "尚未击败" + boss : "",
    };
  });
}
function evolveBlock(p, route) {
  return companionLock(p) || (S.egg?.parents.includes(p.id) && "亲代正在孵化") ||
    (p.level < 12 && "还差 " + (12 - p.level) + " 级") ||
    (route.ascend ? (!p.evolved && "请先正式进化") || (route.faction === p.affinity && "已是该阵营")
      : p.evolved && "已经完成正式进化") ||
    [route.extra, shortage(route.cost)].filter(Boolean).join("、");
}
function skillPlacement(p, key) {
  const slot = p.skills.indexOf(key);
  return slot < 0 ? "已学，当前未装" : "已装入" + presetLabel(p.preset) + "第 " + (slot + 1) + " 槽";
}
function learnPreview(p, r) {
  return (p.learned.includes(r.skill) ? "已学" : "领悟") + "「" + r.skill + "」";
}
function evolve(p, index, ascend = false, snapshot) {
  const r = (ascend ? ascendRoutes(p) : evolutionRoutes(p))[index];
  if (!r || snapshot && (S.pets[v.pet] !== p || p.revision !== snapshot.revision ||
      p.preset !== snapshot.preset || r.id !== snapshot.id || costText(r.cost) !== snapshot.cost))
    return toast("伙伴或材料已变化，请重新确认");
  const reason = evolveBlock(p, r);
  if (reason) return toast(reason);
  pay(r.cost, () => {
    v.flashBefore = { ...p };
    v.flashPet = p.id;
    v.ritualDuration = ascend || r.faction ? 2400 : 3200;
    v.flashUntil = Date.now() + v.ritualDuration;
    v.revealAt = v.flashUntil - v.ritualDuration * .625;
    p.affinity = r.faction;
    p.revision++;
    if (ascend) {
      v.route = undefined;
      p.ascended = true;
      p.riftForm = r.appearance;
      p.receipt = r.name + " · 保留" + p.form + "的技能与两套预设";
    } else {
      const wasCombat = combat(p), known = p.learned.includes(r.skill);
      p.evolved = true;
      p.form = r.name;
      p.job = r.job;
      p.element = r.element;
      p.working = false;
      if (combat(p) !== wasCombat) switchPreset(p, combat(p) ? "adventure" : "camp");
      if (!known) p.learned.push(r.skill);
      normalizeMoves(p, r.skill);
      p.receipt = r.name + " · " + (known ? "已会" : "新学") + "「" + r.skill + "」 · " + skillPlacement(p, r.skill);
    }
    rememberPet(p);
    bubble(p.name + " · " + p.receipt, p);
  });
}
function confirmEvolution(p, index, ascend = false) {
  const r = (ascend ? ascendRoutes(p) : evolutionRoutes(p))[index];
  if (!r || evolveBlock(p, r)) return;
  const snapshot = { id: r.id, cost: costText(r.cost), revision: p.revision, preset: p.preset };
  popup(p.name + " · 确认" + r.name,
    (ascend ? note("保留「" + p.form + "」的分支技能与原有三槽，不再领悟其他路线的招式。") :
      `<h3>${p.job} → ${r.job} · ${learnPreview(p, r)}</h3><p>${moves[r.skill].effect}</p>
      ${note("正式进化只能选择一次。保留已学池和兼容的原槽位，不再适用的招式会卸下。")}`) +
      note(snapshot.cost ? "本次消耗：" + snapshot.cost : "本次不消耗材料") +
      row(btn("再想想", closePopup), primary(ascend ? "确认升华" : "确认进化", () => {
        evolve(p, index, ascend, snapshot);
        closePopup();
      })));
}
function packTraining(p) {
  if (!p.evolved || p.type !== "猎犬" || p.form !== "群猎头犬") return "";
  if (p.tusk) return tag("已突破 · 巨獠兽王", "positive");
  const cost = { 犬牙: 6 };
  const blocked = () => companionLock(p) || (p.level < 20 && "需满级") ||
    (p.bond < 90 && "亲密不足") || ((p.hunts || 0) < 12 && "猎胜不足") || shortage(cost);
  return btn("培养突破", () => {
    const revision = p.revision;
    popup("群猎头犬 → 巨獠兽王", note("等级 " + p.level + "/20 · 亲密 " + p.bond +
      "/90 · 猎胜 " + (p.hunts || 0) + "/12 · 犬牙 " + S.stock.犬牙 + "/6") +
      note("只改变体态，保留技能和属性。") + row(btn("返回", closePopup),
        primary("消耗 6 颗犬牙突破", () => {
          if (S.pets[v.pet] !== p || p.tusk || p.revision !== revision) return toast("请重新查看伙伴");
          pay(cost, () => { p.tusk = true; p.revision++; closePopup(); }, blocked);
        }, blocked())));
  });
}
function evolutionPanel(p) {
  const routes = evolutionRoutes(p);
  const selected = routes[v.route] ? v.route : Math.max(0, routes.findIndex(f => f.name === p.form));
  const r = routes[selected], current = routes.find(f => f.name === p.form);
  const owned = p.evolved && current?.id === r.id;
  const remaining = v.flashPet === p.id && owned ? v.flashUntil - Date.now() : 0;
  const duration = v.ritualDuration || 3200;
  const stages = [
    [p.baby && p.level < 5 ? "幼崽" : "基础形态", "Lv.1", "Lv.5 学会" + species[p.type].defaults[1],
      { evolved: false, form: "" }],
    [r.name, "Lv.12", owned ? "正式进化" : r.job,
      owned && { evolved: true, form: p.form, riftForm: null }],
    [p.ascended && owned ? riftNames[p.affinity] + "升华" : "裂隙升华", "进化后", "保留分支技能",
      p.ascended && owned && { evolved: true, form: p.riftForm || p.form }],
  ];
  const routeButtons = routes.map((option, i) =>
    btn(`<b>${option.name} · ${option.job}</b><br><span>${learnPreview(p, option)}</span>`,
      set("route", i), selected === i ? "selected" : "", "", "route-" + option.id)).join("");
  return `<section class="evolution-panel ${remaining > 0 ? "evolving" : ""}" style="--duration:${duration}ms;--elapsed:${remaining > 0 ? remaining-duration : 0}ms">
    <div class="section-heading"><h2>${p.evolved ? "成长记录" : "选择进化分支"}</h2>${btn(
      p.stone ? "不变之石 · 开" : "不变之石 · 关",
      change(() => { p.stone = !p.stone; v.flashUntil = v.revealAt = 0; }), p.stone ? "selected" : "",
      companionLock(p))}</div>
    <div class="evolution-chain">${stages.map(([name, lv, detail, view], i) =>
      `<article class="evo-node ${i === (p.ascended ? 2 : 1) ? "final-node" : ""}">
        <span>${lv}</span><div style="--pet-scale:1">${view ?
          avatar({ ...p, ...view, shiny: false, stone: false }, "evo-art") :
          '<strong class="evo-unknown" aria-label="形态未解锁">?</strong>'}</div>
        <h3>${name}</h3><small>${detail}</small></article>${i < 2 ? '<span class="evo-arrow">→</span>' : ""}`).join("")}</div>
    ${p.receipt && !(remaining > duration*.625) ? `<div role="status">${tag(p.receipt, "positive")}</div>` : ""}
    <div class="route-options">${routeButtons}</div>
    <div class="evolution-action"><div><b>${r.job} · ${r.condition}</b><br>
      ${moves[r.skill].effect}${p.evolved && current?.id !== r.id ? "<br>仅供对照，正式进化不能重选。" : ""}</div>
      ${p.evolved ? btn("查看配招", set("sub", 0)) : primary("立即进化！", () => confirmEvolution(p, selected), evolveBlock(p, r))}
    </div>${p.evolved ? row(...ascendRoutes(p).map((route, i) =>
      btn(route.name + " · " + costText(route.cost), () => confirmEvolution(p, i, true), "", evolveBlock(p, route)))) : ""}
    ${packTraining(p)}
    ${note("不变之石只锁定基础外观，不影响招式、驮包和能力。")}</section>
    <div class="trait-grid">${p.traits.map((key) => `<article class="trait-card quality-${traits[key].quality}">${art("star")}<div><span>${traits[key].quality}色品质 · 天生特性</span><h3>${key}</h3><p>${traits[key].effect}</p></div></article>`).join("")}</div>`;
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
            ? "Lv.4 登记共享师傅后可借用"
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
  while (p.level < companionCatalog.xp.length && p.xp >= companionCatalog.xp[p.level]) p.level++;
  if (old < 5 && p.level >= 5) {
    const key = species[p.type].defaults[1], known = p.learned.includes(key);
    if (!known) p.learned.push(key);
    normalizeMoves(p, key);
    p.receipt = "Lv.5 · " + (known ? "已会" : "新学") + "「" + key + "」 · " + skillPlacement(p, key);
    bubble(p.name + " · " + p.receipt, p);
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
      S.level < 4 ? "Lv.4 解锁共享师傅" : "",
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
    v.route = undefined;
  }
  const p = S.pets[v.pet] || S.pets[0];
  debug("当前伙伴倒下", () => simulateDeath(p));
  debug("重置为 Lv.12 待进化样例（重置配招）", () => {
    const def = species[p.type];
    p.level = 12;
    p.xp = companionCatalog.xp[11];
    p.evolved = false;
    p.form = "";
    p.ascended = p.affinity = p.riftForm = p.element = p.receipt = null;
    p.job = def.job;
    p.learned = [...def.defaults];
    p.skills = [...p.learned];
    p.preset = combat(p) ? "adventure" : "camp";
    p.reserveSkills = null;
    p.revision++;
    v.flashUntil = v.revealAt = v.route = 0;
  });
  debug("演示：已击败裂隙首领并带齐材料", () => {
    for (const name of Object.values(riftBoss)) S.bosses[name] = 1;
    for (const key of ["纯粹恐惧", "纯粹辉煌", "充能月亮碎片", "绝望石", "暗影碎布"]) S.stock[key] = 2;
  });
  debug("月圆与雷雨", () => {
    S.moon = true;
    S.storm = true;
  });
  debug("当前伙伴亲密度达到 75", () => {
    p.bond = Math.max(75, p.bond);
  });
  const untilReveal = v.revealAt - Date.now();
  if (untilReveal > 0 && !dlg.open)
    tick = setTimeout(() => render(), untilReveal + 1);
  else if (p.reviveAt > Date.now() && !dlg.open)
    tick = setTimeout(() => render(), 1000);
  v.arrow = (delta) => {
    if (!filtered.length) return;
    const at = filtered.findIndex((x) => x.id === v.pet);
    v.pet = filtered[(at + delta + filtered.length) % filtered.length].id;
    v.route = undefined;
    render();
  };
  return `<div class="companion-layout"><aside class="roster paper"><div class="section-heading"><h2>我的伙伴</h2><small>${S.pets.length} 位</small></div>${tabs("filter", ["全部", "工作", "战斗", "倒下"])}<div class="roster-list">${
    filtered
      .map((x) =>
        btn(
          `${avatar(x, "roster-avatar")}<span class="roster-info"><b>${titleOf(x)} <small>Lv.${x.level}</small></b><span>${x.type} ${badge(x)}</span><small>${duty(x)}</small></span>`,
          change(() => {
            v.pet = x.id;
            v.route = undefined;
          }),
          x.id === p.id ? "selected" : "",
          "",
          "pet-" + x.id,
        ),
      )
      .join("") || '<p class="empty">这个分类还没有伙伴</p>'
  }</div>${filtered.length === 1 ? `<section class="roster-duty"><h3>当前任务</h3><strong>${duty(p)}</strong><p>${p.type} · ${p.job}</p><p>驮包中 ${p.cargo || 0} 件 · 亲密 ${p.bond}</p>${vital("饱食", p.hunger, 100, "hunger")}${vital("心情", p.mood, 100, "mood")}</section>` : ""}<p class="roster-tip">← → 方向键切换伙伴<br>保留当前子页签</p></aside><article class="pet-detail">${profileHeader(p)}<section class="pet-tabs paper">${tabs("sub", ["技能与装备", "进化与特性", "对比与带徒"])}<div class="pet-tab-content">${[skillsPanel, evolutionPanel, comparePanel][v.sub || 0](p)}</div></section></article></div>`;
};
