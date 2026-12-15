document.addEventListener("click", (e) => {
  const control = e.target.closest("[data-fn],[data-view]");
  if (!control) return;
  if (control.dataset.view) go(control.dataset.view);
  else actions[control.dataset.fn](e);
});
document.addEventListener("contextmenu", (e) => {
  const slot = e.target.closest("[data-ball]");
  if (slot) {
    e.preventDefault();
    slot.querySelector("button").click();
  }
});
document.addEventListener("keydown", (e) => {
  if (e.key === "Escape") {
    e.preventDefault();
    back();
    return;
  }
  if (
    dlg.open ||
    e.target.matches("input,select,textarea") ||
    e.altKey ||
    e.ctrlKey ||
    e.metaKey
  )
    return;
  if (e.key === "/") {
    e.preventDefault();
    catalog();
  }
  if (e.key.toLowerCase() === "v" && !e.repeat) {
    e.preventDefault();
    if (v.id !== "A03") go("A03");
    else toast("V 战斗轮盘已呼出");
  }
  if (v.id === "C01" && ["ArrowRight", "ArrowLeft"].includes(e.key)) {
    e.preventDefault();
    v.arrow(e.key === "ArrowLeft" ? -1 : 1);
  }
  if (v.id === "A03" && /^[1-5]$/.test(e.key))
    document.querySelectorAll(".wheel button")[Number(e.key) - 1].click();
});
$("home").onclick = home;
$("items").onclick = inventory;
$("source").onclick = source;
$("catalog").onclick = catalog;
$("debug").onclick = debugTools;
const route = () => {
  const id = location.hash.slice(1);
  if (id !== v.id) go(ids.includes(id) ? id : "B01");
};
window.addEventListener("hashchange", route);
S = initial();
route();
