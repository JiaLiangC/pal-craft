// Keep public route order identical to the authoritative prototype catalog.
for (const id of ids) {
  const page = pages[id];
  delete pages[id];
  pages[id] = page;
}
document.addEventListener("click", (e) => {
  const control = e.target.closest("[data-fn],[data-view]");
  if (!control) return;
  if (control.dataset.view) go(control.dataset.view);
  else actions[Number(control.dataset.fn)]?.(e);
});
document.addEventListener("change", (e) => {
  if (e.target.id === "book-select") {
    v.book = e.target.value;
    render();
  }
});
document.addEventListener("contextmenu", (e) => {
  if (!e.target.closest(".pet-target,.nine-grid .btn")) return;
  e.preventDefault();
  if (e.target.closest(".nine-grid .btn")) e.target.closest(".btn").click();
  else toast("四象限已展开，选一个指令就出发。");
});
let heldKey = null;
const cancelHotkey = () => {
  clearTimeout(heldKey);
  heldKey = null;
};
document.addEventListener("keydown", (e) => {
  if (e.key === "Escape") {
    e.preventDefault();
    cancelHotkey();
    back();
    return;
  }
  if (
    dlg.open ||
    e.target.closest("input,select,textarea,[contenteditable]") ||
    e.altKey ||
    e.ctrlKey ||
    e.metaKey
  )
    return;
  if (e.key === "/") {
    e.preventDefault();
    catalog();
  }
  if (e.key.toLowerCase() === S.hotkey && !e.repeat) {
    e.preventDefault();
    cancelHotkey();
    heldKey = setTimeout(() => {
      heldKey = null;
      if (
        !dlg.open &&
        !document.activeElement.closest("input,select,textarea")
      ) {
        if (v.id !== "A03") go("A03");
        else toast("战斗轮盘已呼出");
      }
    }, 1000);
  }
  if (
    v.id === "C01" &&
    ["ArrowLeft", "ArrowRight", "ArrowUp", "ArrowDown"].includes(e.key)
  ) {
    e.preventDefault();
    v.arrow(["ArrowLeft", "ArrowUp"].includes(e.key) ? -1 : 1);
  }
});
document.addEventListener("keyup", (e) => {
  if (e.key.toLowerCase() === S.hotkey) cancelHotkey();
});
window.addEventListener("blur", cancelHotkey);
$("home").onclick = home;
$("items").onclick = inventory;
$("tools").onclick = toolsMenu;
const route = () => {
  const id = location.hash.slice(1);
  if (id !== v.id) go(ids.includes(id) ? id : "B01");
};
window.addEventListener("hashchange", route);
S = initial();
route();
