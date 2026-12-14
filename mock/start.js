document.addEventListener("click", (e) => {
  const el = e.target.closest("[data-fn]");
  if (el) actions[el.dataset.fn]?.(e);
});
document.addEventListener("keydown", (e) => {
  if (dlg.open || e.target.matches("input")) return;
  if (e.key === "Escape") back();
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
$("reset").onclick = () =>
  popup(
    "重置演示数据？",
    '<p>恢复初始营地和物资，清除本次模拟操作。</p><div class="group"><button class="btn" onclick="dlg.close()">取消</button><button class="btn primary" onclick="S=initial(); home()">确认重置</button></div>',
  );
dlg.addEventListener("click", (e) => {
  if (e.target === dlg && e.clientX < dlg.getBoundingClientRect().left)
    dlg.close();
});
window.addEventListener("hashchange", () => {
  const id = location.hash.slice(1);
  if (id !== v.id && pages[id]) go(id);
});
go(pages[location.hash.slice(1)] ? location.hash.slice(1) : "A01");
