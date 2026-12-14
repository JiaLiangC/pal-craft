let debugActions = [];
document.addEventListener("click", (e) => {
  const el = e.target.closest("[data-fn]");
  if (el) actions[el.dataset.fn]?.(e);
});
document.addEventListener("keydown", (e) => {
  if (e.key === "Escape") {
    e.preventDefault();
    back();
    return;
  }
  if (e.target.matches("input,textarea,select")) return;
  navigateKeys(e);
  if (dlg.open) return;
  if (e.key === "/") {
    e.preventDefault();
    catalog();
  }
});
document.addEventListener(
  "wheel",
  (e) => {
    if (v.id !== "B07" || !e.target.closest("#map")) return;
    e.preventDefault();
    v.radius = Math.min(
      8,
      Math.max(2, (v.radius || 4) + (e.deltaY < 0 ? 2 : -2)),
    );
    render();
  },
  { passive: false },
);
$("home").onclick = home;
$("catalog").onclick = catalog;
$("source").onclick = source;
$("items").onclick = () => go("A04", { fromItem: true });
$("debug").onclick = debugTools;
function resetDialog() {
  dlg.close();
  popup(
    "重置演示数据？",
    '<p>恢复初始营地和物资，清除本次模拟操作。</p><div class="group"><button class="btn" onclick="dlg.close()">取消</button><button class="btn primary" onclick="S=initial(); home()">确认重置</button></div>',
  );
}
dlg.addEventListener("click", (e) => {
  if (e.target === dlg && e.clientX < dlg.getBoundingClientRect().left)
    dlg.close();
});
window.addEventListener("hashchange", () => {
  const id = location.hash.slice(1);
  if (id !== v.id && pages[id]) go(id);
});
go(pages[location.hash.slice(1)] ? location.hash.slice(1) : "A01");
function debugBtn(label, fn) {
  debugActions.push([label, fn]);
  return "";
}
function debugTools() {
  const run = (fn) => () => {
    dlg.close();
    if (typeof fn === "function") fn();
    else go(fn);
  };
  const tasks = debugActions.map(([label, fn]) => btn(label, run(fn), "gear"));
  popup(
    "演示调试栏",
    pane(
      v.id + " · 当前场景",
      tasks.length ? grid(tasks.join("")) : note("此页无需模拟操作。"),
    ) +
      pane(
        "场景入口",
        grid(
          [
            ["遇袭或死亡", "E03"],
            ["生长升级", "G01"],
            ["模拟交货", "D08"],
            ["补给材料", "J04"],
            ["切换成员身份", "I03"],
            ["世界设置", "J05"],
          ]
            .map(([t, k]) => btn(t, run(k)))
            .join(""),
        ),
      ) +
      group(
        '<button class="btn" id="reset">重置全部数据</button>',
        btn("返回演示", () => dlg.close()),
      ),
  );
  $("reset").onclick = resetDialog;
}
function navigateKeys(e) {
  if (e.altKey || e.ctrlKey || e.metaKey || !e.key.startsWith("Arrow")) return;
  const root = dlg.open ? dlg : $("screen");
  const els = [...root.querySelectorAll("button,input")].filter(
    (el) => el.offsetWidth && !el.disabled,
  );
  if (!els.length) return;
  e.preventDefault();
  const horizontal = e.key === "ArrowLeft" || e.key === "ArrowRight";
  const delta = e.key === "ArrowLeft" || e.key === "ArrowUp" ? -1 : 1;
  if (!dlg.open && horizontal && v.onArrow) {
    v.onArrow(delta);
    return;
  }
  const pos = els.indexOf(document.activeElement);
  const next = pos < 0 ? 0 : (pos + delta + els.length) % els.length;
  els[next].focus();
}
