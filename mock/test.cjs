// Browser checks for the offline mock. Uses an external playwright-core install.
const { chromium } = require("playwright-core");
const { pathToFileURL } = require("node:url");
const path = require("node:path");
const assert = require("node:assert/strict");

async function run() {
  const browser = await chromium.launch(
    process.env.CHROME ? { executablePath: process.env.CHROME } : {},
  );
  try {
    const t = await browser.newPage();
    t.setDefaultTimeout(2500);
    const faults = [];
    t.on("pageerror", (error) => faults.push(error.message));
    t.on("requestfailed", (request) => faults.push(request.url()));
    const start = pathToFileURL(path.join(__dirname, "index.html")).href;
    await t.goto(start);
    const screens = await t.evaluate(() => Object.keys(prototypes));
    assert.deepEqual(
      (await t.evaluate(() => Object.keys(pages))).sort(),
      screens,
    );
    for (const width of [1366, 390]) {
      await t.setViewportSize({ width, height: 830 });
      for (const k of screens) {
        const state = await t.evaluate((key) => {
          jump(key);
          return [
            v.id,
            document.documentElement.scrollWidth,
            $("screen").textContent.includes("undefined"),
            $("screen").querySelectorAll("button").length > 0,
          ];
        }, k);
        assert.deepEqual(state, [k, width, false, true], k);
      }
    }
    await t.setViewportSize({ width: 1366, height: 840 });
    const click = (text) =>
      t.locator("#screen button").filter({ hasText: text }).first().click();
    const screen = async (id) => assert.equal(await t.evaluate(() => v.id), id);
    const debug = async (name) => {
      await t.click("#debug");
      await t
        .locator("dialog button")
        .filter({ hasText: name })
        .first()
        .click();
    };
    const visit = async (id) => {
      await t.locator("#catalog").click();
      await t.locator("#query").fill(id);
      await t.locator("#list button").first().click();
      await screen(id);
    };
    await t.goto(start);
    await visit("A01");
    const body = () => t.locator("#screen").innerText();
    await t.click("#items");
    await click("肉丸");
    await click("喂给伙伴");
    assert.match(await body(), /不吃肉/);
    await click("阿福");
    assert.match(await body(), /21 → 51/);
    assert.equal(await t.evaluate(() => S.food[0]), 1);
    await debug("重置全部数据");
    await t.getByText("确认重置").click();
    await visit("A02");
    await click("小白");
    await click("行动指令");
    assert.doesNotMatch(await body(), /临时任务|砍一棵树/);
    await t.keyboard.press("Escape");
    await screen("A03");
    await click("查看状态");
    await click("技能");
    await t.keyboard.press("ArrowRight");
    assert.equal(await t.evaluate(() => p.id), 3);
    assert.match(await body(), /职业技能/);
    await visit("A02");
    await click("黑牙");
    await click("查看状态");
    await click("技能");
    await click("狂暴");
    assert.match(await body(), /提高攻击/);
    assert.doesNotMatch(await body(), /生命绽放/);
    await visit("E05");
    assert.doesNotMatch(await body(), /开始复活/);
    await visit("D01");
    assert.doesNotMatch(await body(), /数量限制/);
    await click("木材专用箱");
    await click("设置收货");
    await click("数量限制");
    assert.match(await body(), /保留数量/);
    await t.keyboard.press("Escape");
    assert.match(await body(), /允许送入哪些物资/);
    await visit("D03");
    await click("食物");
    await click("肉丸");
    await click("推荐");
    assert.match(await body(), /肉丸 · 烹饪/);
    assert.doesNotMatch(await body(), /钓鱼/);
    await visit("F01");
    await click("物流 B");
    const transport = await body();
    assert.match(transport, /等待/);
    await t.keyboard.press("Escape");
    await click("生产 S");
    assert.notEqual(await body(), transport);
    await t.click("#home");
    await click("立即处理");
    await click("肉丸");
    assert.equal(await t.evaluate(() => p.hunger), 51);
    await click("完成");
    await click("安排工作");
    await click("阿福");
    await click("伐木");
    await click("#0421");
    assert.equal(
      await t
        .locator("#screen button")
        .filter({ hasText: "沿用并派工" })
        .first()
        .getAttribute("aria-disabled"),
      "true",
    );
    await click("木材专用箱");
    await screen("B04");
    await click("取消");
    await screen("B03");
    assert.equal(await t.evaluate(() => z.dest), 0);
    await click("木材专用箱");
    await click("确认更换");
    await screen("B05");
    await visit("D08");
    await debug("模拟交货");
    assert.equal(await t.evaluate(() => z.delivered), 6);
    await click("运送方式");
    await click("谁来搬");
    await t.locator("dialog button").filter({ hasText: "大壮" }).click();
    await click("确认操作");
    await click("北林中转");
    await click("确认操作");
    await t.locator("dialog button").filter({ hasText: "大壮" }).click();
    await click("确认操作");
    assert.deepEqual(await t.evaluate(() => [S.pets[1].duty, S.pets[1].zone]), [
      "搬运",
      0,
    ]);
    await t.keyboard.press("Escape");
    await screen("D08");
    await debug("模拟采集入箱");
    assert.deepEqual(
      await t.evaluate(() => [S.boxes[z.store].wood, z.delivered]),
      [6, 6],
    );
    await debug("模拟交货");
    assert.deepEqual(
      await t.evaluate(() => [S.boxes[z.store].wood, z.delivered]),
      [0, 12],
    );
    await click("运送方式");
    await click("采集伙伴自己送");
    await click("确认操作");
    assert.equal(await t.evaluate(() => z.store), null);
    await visit("B06");
    await click("改名");
    await t.fill("#rename input", "雪松林场");
    await click("保存");
    await visit("B02");
    assert(
      await t
        .locator("#screen")
        .textContent()
        .then((x) => x.includes("雪松林场")),
    );
    await t.locator("#source").click();
    await t.locator("dialog pre").waitFor();
    await t.keyboard.press("Escape");
    await visit("C06");
    await click("先卸到背包");
    await t.getByRole("button", { name: "收纳", exact: true }).click();
    await screen("C02");
    await debug("快进冷却");
    await click("放出");
    await screen("C03");
    await visit("G06");
    await debug("满级黑牙");
    await click("高级重铸");
    await click("确认重铸");
    await click("确认操作");
    await screen("G07");
    assert.equal(await t.evaluate(() => p.candidates.length), 3);
    const paid = await t.evaluate(() => S.stock.紫宝石);
    await visit("G06");
    await click("继续选择");
    await click("保留原技能");
    assert.equal(await t.evaluate(() => S.stock.紫宝石), paid);
    await visit("H04");
    await click("蜂蜜");
    await click("预览与开始");
    await click("确认孵化");
    await debug("快进并领取");
    await screen("C03");
    await visit("E03");
    await debug("模拟死亡");
    await click("复活记录");
    await click("开始复活");
    await click("确认操作");
    await debug("快进");
    await click("领回专属球");
    assert.equal(await t.evaluate(() => S.pets[2].inBall), true);
    await debug("重置全部数据");
    await t.getByText("确认重置").click();
    await screen("A01");
    assert.equal(await t.evaluate(() => S.pets.length), 8);
    assert.deepEqual(faults, []);
    console.log(
      "Passed",
      screens.length,
      "screen pairs and main interaction flows",
    );
  } finally {
    await browser.close();
  }
}
run().catch((e) => {
  console.error(e);
  process.exitCode = 1;
});
