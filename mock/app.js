"use strict";
const $ = (id) => document.getElementById(id),
  dlg = $("overlay"),
  pages = {},
  ids = Object.keys(prototypes);
let S,
  v = {},
  stack = [],
  actions = [],
  scenarios = [],
  toastTimer,
  tick;
const html = (s) =>
  String(s)
    .replaceAll("&", "&amp;")
    .replaceAll("<", "&lt;")
    .replaceAll(">", "&gt;")
    .replaceAll('"', "&quot;");
const art = (name, cls = "icon") =>
  `<img class="${cls}" alt="" src="art/${name}.webp">`;
const row = (...a) => `<div class="row">${a.join("")}</div>`;
const grid = (...a) => `<div class="grid">${a.join("")}</div>`;
const split = (left, right) =>
  `<div class="split"><aside>${left}</aside><article>${right}</article></div>`;
const pane = (title, ...a) =>
  `<section class="pane"><h2>${title}</h2>${a.join("")}</section>`;
const note = (s) => `<p>${s}</p>`;
const line = (key, val) =>
  `<div class="line"><span>${key}</span><b>${val}</b></div>`;
const meter = (n, max) => `<progress value="${n}" max="${max}"></progress>`;
function btn(label, fn, cls = "", reason = "", focusId = "") {
  const action = reason
    ? () => toast(reason)
    : typeof fn === "string"
      ? () => go(fn)
      : fn;
  return `<button class="btn ${cls}" data-fn="${actions.push(action) - 1}" ${focusId ? 'data-focus="' + html(focusId) + '"' : ""} ${reason ? `aria-disabled="true" title="${html(reason)}"` : ""}>${label}</button>`;
}
const primary = (label, fn, reason) => btn(label, fn, "primary", reason);
const change = (fn, msg) => () => {
  fn();
  render();
  if (msg) toast(msg);
};
const set = (key, val) => change(() => (v[key] = val));
const tabs = (key, list) =>
  row(
    ...list.map((label, i) =>
      btn(label, set(key, i), (v[key] || 0) === i ? "active" : ""),
    ),
  );
const jumpTo = (id, opts) => () => go(id, opts);
const debug = (label, fn) => scenarios.push([label, fn]);
function toast(msg) {
  $("toast").textContent = msg;
  $("toast").classList.add("visible");
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => $("toast").classList.remove("visible"), 2300);
}
function visibleEvent(event) {
  return !event.ownerOnly || !S.member;
}
function bubble(msg, pet, { ownerOnly = false, urgent = false } = {}) {
  const event = {
    msg,
    pet: pet ? S.pets.indexOf(pet) : null,
    ownerOnly,
    urgent,
  };
  S.events.unshift(event);
  S.events.length = Math.min(30, S.events.length);
  if (
    visibleEvent(event) &&
    S.quiet !== 2 &&
    (urgent || (!S.quiet && !pet?.mute))
  )
    toast(msg);
}
const focusKey = (el) => el?.dataset.focus || el?.textContent;
function go(id, opts = {}) {
  if (!Object.hasOwn(pages, id)) throw Error("Unknown view " + id);
  if (v.id) {
    v.scroll = scrollY;
    v.focus = focusKey(document.activeElement);
    stack.push(v);
  }
  v = { id, pet: 0, ...opts };
  render(true);
}
function home() {
  stack = [];
  v = {};
  go("B01");
}
function back() {
  if (dlg.open) return closePopup();
  if (v.dismiss) {
    v.dismiss();
    render();
    return;
  }
  if (!stack.length) return home();
  v = stack.pop();
  render(true);
  scrollTo(0, v.scroll);
}
function render(moved = false) {
  clearTimeout(tick);
  layers.length = 0;
  if (dlg.open) dlg.close();
  const focus = moved ? v.focus : focusKey(document.activeElement);
  if (moved) $("toast").classList.remove("visible");
  actions = [];
  scenarios = [];
  v.dismiss = null;
  const id = v.id,
    i = ids.indexOf(id),
    data = prototypes[id];
  if (location.hash !== "#" + id) history.replaceState(null, "", "#" + id);
  $("frame").dataset.screen = id;
  $("top").innerHTML =
    (id === "B01" ? art("terminal", "crest") : btn("‹ 返回", back)) +
    `<div class="heading"><small>${id}　/　${data.group}</small><h1>${id === "B01" ? "暗影监工台" : data.title}</h1></div>` +
    row(btn("秋 · 第16天", "D03"), btn("日志", "A03"));
  $("screen").innerHTML = pages[id]();
  $("foot").innerHTML = btn(`<b>${id}</b>　${data.title}`, catalog);
  $("pager").innerHTML = row(
    btn("‹", () => go(ids[(i + ids.length - 1) % ids.length])),
    `<small>${i + 1} / ${ids.length}</small>`,
    btn("›", () => go(ids[(i + 1) % ids.length])),
  );
  if (moved) scrollTo(0, 0);
  if (focus)
    Array.from($("screen").querySelectorAll("button"))
      .find((b) => focusKey(b) === focus)
      ?.focus({ preventScroll: true });
}
const layers = [];
function closePopup() {
  const layer = layers.pop();
  if (layer) {
    dlg.replaceChildren(...layer.nodes);
    layer.focus?.focus({ preventScroll: true });
    dlg.scrollTop = layer.scroll;
  } else dlg.close();
}
dlg.addEventListener("close", () => {
  if (dlg.open) return;
  layers.length = 0;
  if (
    (v.id === "A01" && v.until) ||
    (v.id === "F02" && v.report === 1 && v.end)
  )
    render();
});
function popup(title, body) {
  if (dlg.open)
    layers.push({
      nodes: [...dlg.childNodes],
      focus: document.activeElement,
      scroll: dlg.scrollTop,
    });
  clearTimeout(tick);
  dlg.innerHTML =
    `<div class="line"><h2>${title}</h2>${btn("关闭", closePopup)}</div>` +
    body;
  if (!dlg.open) dlg.showModal();
}
function edit(title, obj, key) {
  popup(
    title,
    `<form><input required maxlength="12" value="${html(obj[key])}"><button class="btn primary">保存</button></form>`,
  );
  const input = dlg.querySelector("input");
  input.select();
  input.form.onsubmit = (e) => {
    e.preventDefault();
    const val = input.value.trim();
    if (!val || /[<>&]/.test(val)) return toast("请输入有效名称");
    obj[key] = val;
    render();
  };
}
function catalog() {
  popup(
    "原型目录 · " + ids.length,
    '<input id="query" placeholder="搜索编号、功能或按钮"><div id="list"></div>',
  );
  $("query").oninput = () => {
    const q = $("query").value.trim().toUpperCase();
    let group = "";
    $("list").innerHTML =
      ids
        .filter((id) =>
          ids.includes(q)
            ? id === q
            : (id + Object.values(prototypes[id]).join(" "))
                .toUpperCase()
                .includes(q),
        )
        .map((id) => {
          const p = prototypes[id],
            head = p.group === group ? "" : `<h3>${p.group}</h3>`;
          group = p.group;
          return (
            head +
            `<button class="btn" data-view="${id}"><b>${id}</b> ${p.title}</button>`
          );
        })
        .join("") || "没有匹配项";
  };
  $("query").oninput();
  $("query").focus();
}
function source() {
  const p = prototypes[v.id];
  popup(
    v.id + " · " + p.title,
    `<pre>${html(p.art)}</pre>${note(html(p.help))}`,
  );
}
function debugTools() {
  popup(
    "调试 · " + v.id,
    row(...scenarios.map(([name, fn]) => btn(name, fn))) +
      note("本次模拟仅保留到刷新。") +
      row(
        btn(
          "补充演示材料",
          change(() => {
            for (const key in S.stock) S.stock[key] += 10;
          }),
        ),
        '<button id="reset" class="btn">重置全部数据</button>',
      ),
  );
  $("reset").onclick = () =>
    popup(
      "重置演示数据？",
      note("恢复初始营地和物资，清除本次模拟操作。") +
        primary("确认重置", () => {
          S = initial();
          home();
        }),
    );
}
