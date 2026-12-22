// A02 ground preview only. The sample plot is not a player, pet or registered bed.
function gardenExample() {
  const drawing = [];
  const shapes = {
    圆环: [1, 2, 3, 9, 14, 19, 23, 22, 21, 15, 10, 5],
    沿路: [2, 7, 12, 17, 22],
    自绘: drawing,
  };
  const existing = new Map([[1, "雏菊"], [3, "雏菊"], [19, "雏菊"], [22, "向日葵"]]);
  const obstacles = new Set([9, 12]);
  let shape = "圆环", mix = false;
  popup("蝴蝶花圃 · 地面预览示例", `<div id="garden-example">
    <div class="garden-tools">
      ${Object.keys(shapes).map(k => `<button class="btn" data-shape="${k}">${k}</button>`).join("")}
      <button class="btn" id="demo-mix">混色</button>
      <button class="btn" id="demo-undo">撤销</button>
    </div>
    <div class="garden-grid"></div>
    <div class="garden-readout" aria-live="polite"></div>
    <p class="muted">游戏中确认新方案会替换原登记，不移除原花。已见同种不代表归属，实种由服务器核验。</p>
    <p class="muted">示例不登记、不扣料。实际每株需种子、花瓣各 1 份。</p>
  </div>`);
  const root = $("garden-example");
  const field = root.querySelector(".garden-grid");
  const cells = Array.from({ length: 25 }, (_, index) => {
    const cell = document.createElement("button");
    cell.onclick = () => {
      if (shape !== "自绘" || drawing.includes(index) || drawing.length === 12) return;
      drawing.push(index);
      refresh();
    };
    field.append(cell);
    return cell;
  });
  function refresh() {
    const order = shapes[shape];
    const count = { seen: 0, open: 0, blocked: 0 };
    for (const button of root.querySelectorAll("[data-shape]"))
      button.setAttribute("aria-pressed", String(button.dataset.shape === shape));
    $("demo-mix").setAttribute("aria-pressed", String(mix));
    $("demo-undo").disabled = shape !== "自绘" || !drawing.length;
    cells.forEach((cell, index) => {
      const step = order.indexOf(index);
      const chosen = mix && step % 2 === 1 ? "向日葵" : "雏菊";
      const found = existing.get(index);
      let state = "";
      if (step >= 0) {
        state = found === chosen ? "seen" : found || obstacles.has(index) ? "blocked" : "open";
        count[state]++;
      }
      cell.dataset.state = state;
      cell.disabled = shape !== "自绘" || step >= 0 || drawing.length === 12;
      cell.textContent = state === "blocked" ? "受阻" : state === "seen" ? "同种" :
        state === "open" ? (chosen === "雏菊" ? "菊" : "葵") : found || (obstacles.has(index) ? "占位" : "·");
      cell.title = step < 0 ? cell.textContent : "第 " + (step + 1) + " 点 · " + chosen;
    });
    const note = !order.length ? "点击格子落笔，最多 12 点" :
      count.blocked ? "受阻原因：已有其他花或地块占用" : "当前方案没有受阻点";
    root.querySelector(".garden-readout").innerHTML =
      `<strong>已见同种 ${count.seen}</strong><strong>空位可补 ${count.open}</strong><strong>受阻 ${count.blocked}</strong>
       <p>${mix ? "雏菊与向日葵交替" : "主花：雏菊"} · ${note}</p>`;
  }
  for (const button of root.querySelectorAll("[data-shape]"))
    button.onclick = () => { shape = button.dataset.shape; refresh(); };
  $("demo-mix").onclick = () => { mix = !mix; refresh(); };
  $("demo-undo").onclick = () => { drawing.pop(); refresh(); };
  refresh();
}
