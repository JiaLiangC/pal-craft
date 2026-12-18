"use strict";
const $ = (id) => document.getElementById(id),
  dlg = $("overlay");
const pages = {},
  ids = Object.keys(prototypes),
  layers = [];
let S,
  v = {},
  stack = [],
  actions = [],
  scenarios = [],
  toastTimer,
  tick,
  popupOrigin;
const html = (s) =>
  String(s)
    .replaceAll("&", "&amp;")
    .replaceAll("<", "&lt;")
    .replaceAll(">", "&gt;")
    .replaceAll('"', "&quot;");
const art = (name, cls = "icon", alt = "") =>
  `<img class="${cls}" src="art/${name}.webp" alt="${html(alt)}" draggable="false">`;
const row = (...a) => `<div class="row">${a.join("")}</div>`;
const pane = (title, ...a) =>
  `<section class="paper"><h2>${title}</h2>${a.join("")}</section>`;
const note = (s) => `<p class="muted">${s}</p>`;
const tag = (s, cls = "") => `<span class="tag ${cls}">${s}</span>`;
function btn(label, fn, cls = "", reason = "", key = "") {
  return `<button class="btn ${cls}" data-fn="${actions.push(reason ? () => toast(reason) : typeof fn === "string" ? () => go(fn) : fn) - 1}" data-focus="${html(key || label.replace(/<[^>]*>/g, ""))}" ${reason ? `aria-disabled="true" title="${html(reason)}"` : ""}>${label}${reason ? `<small class="blocked">${html(reason)}</small>` : ""}</button>`;
}
const primary = (label, fn, reason = "") => btn(label, fn, "primary", reason);
const change = (fn, message) => () => {
  fn();
  render();
  if (message) toast(message);
};
const set = (key, val) =>
  change(() => {
    v[key] = val;
  });
const tabs = (key, labels) =>
  `<div class="tabs" role="tablist">${labels.map((label, i) => `<button role="tab" aria-selected="${(v[key] || 0) === i}" class="${(v[key] || 0) === i ? "active" : ""}" data-focus="tab-${key}-${i}" data-fn="${actions.push(set(key, i)) - 1}">${label}</button>`).join("")}</div>`;
const meter = (n, max, cls = "", label = "进度") =>
  `<div class="meter ${cls}" role="progressbar" aria-label="${label}" aria-valuenow="${n}" aria-valuemin="0" aria-valuemax="${max}"><i style="width:${Math.min(100, Math.max(0, (n / max) * 100))}%"></i></div>`;
function toast(msg) {
  $("toast").textContent = msg;
  $("toast").classList.add("visible");
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => $("toast").classList.remove("visible"), 3500);
}
const focusKey = (el) => el?.dataset.focus || el?.id;
function restoreFocus(key, root = document) {
  if (!key) return false;
  const el = [...root.querySelectorAll("button,input,select")].find(
    (e) => focusKey(e) === key,
  );
  el?.focus({ preventScroll: true });
  return !!el;
}
function go(id, opts = {}) {
  if (!Object.hasOwn(pages, id)) throw Error("Unknown view " + id);
  if (v.id)
    stack.push({
      ...v,
      scroll: scrollY,
      focus: focusKey(document.activeElement),
    });
  v = { id, pet: 0, ...opts };
  render(true);
}
function home() {
  stack = [];
  v = { id: "B01", pet: 0 };
  render(true);
}
function back() {
  if (dlg.open) return closePopup();
  if (v.sub) {
    v.sub = 0;
    render();
    return;
  }
  if (!stack.length) return home();
  v = stack.pop();
  render(true);
  scrollTo(0, v.scroll || 0);
}
function render(moved = false) {
  clearTimeout(tick);
  if (moved) $("toast").classList.remove("visible");
  if (S.away && S.away.signature !== offscreenSignature()) {
    S.away.invalid = true;
    S.summary = "离屏摘要已失效：路线或仓储发生变更，回营将放弃旧摘要。";
  }
  const focus = moved ? v.focus : focusKey(document.activeElement);
  if (dlg.open) dlg.close();
  layers.length = 0;
  actions = [];
  scenarios = [];
  const id = v.id,
    p = prototypes[id];
  history.replaceState(null, "", "#" + id);
  $("frame").dataset.screen = id;
  $("top").innerHTML =
    `<div class="page-heading">${id === "B01" ? "" : btn("‹ 返回", back, "back")}<div><span class="eyebrow">${id === "B01" ? "A LITTLE HOME IN THE WILD" : "PAL-CRAFT / " + id}</span><h1>${id === "B01" ? "欢迎回家，冒险家。" : p.title}</h1></div></div><span class="season">${art("star")} 秋 · 第16天 <b>距入冬 ${S.winter} 天</b></span>`;
  $("screen").innerHTML = pages[id]();
  document.querySelectorAll("nav [data-view]").forEach((el) => {
    el.classList.toggle("active", el.dataset.view === id);
    el.setAttribute("aria-current", el.dataset.view === id ? "page" : "false");
  });
  if (moved) scrollTo(0, 0);
  if (focus) restoreFocus(focus);
  if (moved && !restoreFocus(focus))
    $("top").querySelector("button")?.focus({ preventScroll: true });
}
function popup(title, body) {
  clearTimeout(tick);
  if (dlg.open)
    layers.push({
      nodes: [...dlg.childNodes],
      focus: focusKey(document.activeElement),
      scroll: dlg.scrollTop,
    });
  else popupOrigin = focusKey(document.activeElement);
  dlg.innerHTML = `<div class="dialog-head"><h2 id="dialog-title">${title}</h2>${btn("关闭 ×", closePopup, "small")}</div>${body}`;
  if (!dlg.open) dlg.showModal();
  dlg.querySelector("input,button")?.focus();
}
function closePopup() {
  const layer = layers.pop();
  if (layer) {
    dlg.replaceChildren(...layer.nodes);
    restoreFocus(layer.focus, dlg);
    dlg.scrollTop = layer.scroll;
  } else {
    dlg.close();
    render();
    restoreFocus(popupOrigin);
  }
}
dlg.addEventListener("cancel", (e) => {
  e.preventDefault();
  closePopup();
});
function edit(title, obj, key) {
  popup(
    title,
    `<form id="edit-form"><label>新名称<input id="edit-name" required maxlength="16" value="${html(obj[key])}"></label><button class="btn primary">保存名称</button></form>`,
  );
  $("edit-name").select();
  $("edit-form").onsubmit = (e) => {
    e.preventDefault();
    const value = $("edit-name").value.trim();
    if (!value) return;
    obj[key] = value;
    render();
  };
}
function toolsMenu() {
  popup(
    "演示工具",
    `<div class="tool-menu">${btn("原型目录 · 10 个核心视图", catalog)}${btn("ASCII原图对照", source)}${btn("场景调试与重置", debugTools)}</div>` +
      note("演示使用本地原画，全程静音。刷新恢复初始数据。"),
  );
}
function catalog() {
  popup(
    "原型目录",
    '<label>查找视图<input id="query" placeholder="编号或功能名称"></label><div id="list" class="catalog"></div>',
  );
  $("query").oninput = () => {
    const q = $("query").value.toLowerCase();
    $("list").innerHTML =
      ids
        .filter((id) => (id + prototypes[id].title).toLowerCase().includes(q))
        .map(
          (id) =>
            `<button class="btn" data-view="${id}"><b>${id}</b> ${prototypes[id].title}</button>`,
        )
        .join("") || note("没有匹配的视图");
  };
  $("query").oninput();
  $("query").focus();
}
function source() {
  const p = prototypes[v.id];
  popup(
    v.id + " · ASCII原图对照",
    `<pre>${html(p.art)}</pre>${note(html(p.help))}`,
  );
}
function debugTools() {
  popup(
    "场景调试与重置",
    `<div class="tool-menu">${scenarios.map(([name, fn]) => btn(name, change(fn))).join("")}${btn(
      "补充演示材料",
      change(() => {
        for (const k in S.stock) S.stock[k] += 10;
      }),
    )}${btn("重置全部数据", () =>
      popup(
        "重置演示数据？",
        note("恢复灰松营地和全部本次试玩进度。") +
          primary("确认重置", () => {
            S = initial();
            home();
          }),
      ),
    )}</div>`,
  );
}
const debug = (label, fn) => scenarios.push([label, fn]);
function bubble(msg, p, urgent = false) {
  const event = { expires: Date.now() + (urgent ? 12000 : 6000), msg, pet: p?.id ?? null, urgent, owner: true };
  S.events.unshift(event);
  S.events.length = Math.min(30, S.events.length);
  if (v.id !== "A03" && S.quiet !== 2 && !p?.mute && (!S.quiet || urgent)) toast(msg);
}
const ownerOnly = () => (S.member ? "仅基地主人可修改" : "");
