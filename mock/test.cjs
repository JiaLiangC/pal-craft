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
    t.setDefaultTimeout(3000);
    const faults = [];
    t.on("pageerror", (e) => faults.push(e.stack));
    t.on("requestfailed", (r) => faults.push(r.url()));
    await t.goto(pathToFileURL(path.join(__dirname, "index.html")).href);
    const state = async (fn, expected) =>
      assert.deepEqual(await t.evaluate(fn), expected);
    const screen = (id) => state(() => v.id, id);
    await screen("B01");
    const views = await t.evaluate(() => Object.keys(prototypes));
    assert.equal(views.length, 18);
    await state(() => Object.keys(pages).sort(), views);
    await state(
      () =>
        [species, moods, traits, combos, moves, districts].map(
          (data) => Object.keys(data).length,
        ),
      [23, 12, 58, 20, 40, 6],
    );
    const initial = await t.evaluate(() => S);
    const clean = async () => {
      const text = await t.locator("#screen").innerText();
      assert.doesNotMatch(
        text,
        /undefined|NaN|先天牛马圣体|社畜|卷王|摸鱼|重铸|30 抽保底|79 个入口/,
      );
      assert.equal(
        await t.evaluate(() => document.documentElement.scrollWidth),
        t.viewportSize().width,
      );
    };
    for (const width of [1366, 390]) {
      await t.setViewportSize({ width, height: 830 });
      for (const id of views) {
        await t.evaluate((id) => go(id), id);
        await screen(id);
        await clean();
        assert.ok(
          await t.locator("#screen button:not([aria-disabled])").count(),
          id,
        );
        await t.evaluate(() =>
          Promise.all([...document.images].map((img) => img.decode())),
        );
      }
    }
    const click = async (...labels) => {
      for (const label of labels) {
        await t
          .locator("#screen button")
          .filter({ hasText: label })
          .first()
          .click();
        await clean();
      }
    };
    const dialog = (label) =>
      t.locator("dialog button").filter({ hasText: label }).first().click();
    const visit = async (id) => {
      await t.click("#catalog");
      await t.fill("#query", id);
      await t.click("#list button");
      await screen(id);
    };
    const expectText = async (re) =>
      assert.match(await t.locator("#screen").innerText(), re);
    const esc = () => t.keyboard.press("Escape");
    const reset = async () => {
      await t.click("#debug");
      await t.click("#reset");
      await dialog("确认重置");
      await screen("B01");
      await state(() => S, initial);
    };
    await t.click("#home");
    await t.click("#source");
    assert.match(await t.locator("pre").innerText(), /灰松营地/);
    await esc();
    await t.keyboard.press("/");
    assert.equal(await t.locator("#list button").count(), 18);
    await esc();
    await visit("A01");
    for (const [ball, rate] of [
      ["暗影捕兽球", 38],
      ["夜行球", 30],
      ["重锤球", 24],
      ["诱饵球", 76],
    ]) {
      await click(ball);
      await expectText(new RegExp("捕捉率 " + rate + "%"));
    }
    await click("投球捕捉", "跳过");
    await expectText(/异色印记/);
    await state(() => [S.bag.length, S.sanity, S.stock.诱饵球], [5, 95, 2]);
    await click("前往球袋", "放出伙伴", "摸摸");
    await t.locator("[data-ball='0'] button").click({ button: "right" });
    await click("收回球内");
    await expectText(/卸货预览/);
    await esc();
    await click("打开驮包");
    await expectText(/木头 4/);
    await visit("A03");
    await click("守点", "策略", "铃铛", "单只静音");
    await state(
      () => [S.command, S.care, S.quiet, S.pets[2].mute],
      ["守点", true, 1, true],
    );
    await reset();
    await t.setViewportSize({ width: 1366, height: 830 });
    await visit("B02");
    await click("熔炉旁");
    assert.equal(await t.locator(".ground path").count(), 3);
    await click("预览安全位置", "确认建造");
    await state(
      () => [S.fame, S.stock.木板, S.districts.at(-1)],
      [145, 16, "康复庭院"],
    );
    await click("升级、专精", "住宿与邻里", "一键互换空窝", "切换为成员");
    await state(() => [S.swapped, S.member], [true, true]);
    assert.equal(await t.locator("#screen button[aria-disabled]").count(), 1);
    await click("切换为主人");
    await visit("C01");
    for (const tab of ["概况", "能力词条", "装备", "经历"]) {
      await click(tab);
      await t.keyboard.press("ArrowRight");
      await state(
        () => [
          pet().name,
          document.querySelector("article .active").textContent,
        ],
        ["大壮", tab],
      );
      await t.keyboard.press("ArrowLeft");
      await clean();
    }
    await click("能力词条");
    await expectText(/孤傲工匠/);
    await click("成长进化", "确认训练 I 级");
    await expectText(/日常基础耗粮变化：\+0%/);
    await state(
      () => [
        pet().training,
        S.stock.木头,
        S.stock.石头,
        S.stock.燧石,
        forecast().food,
      ],
      [1, 58, 34, 21, 9],
    );
    await click("确认训练 II 级", "确认训练 III 级", "确认训练 IV 级");
    await state(
      () => [
        pet().training,
        S.stock.木头,
        S.stock.石头,
        S.stock.燧石,
        forecast().food,
      ],
      [4, 22, 16, 12, 9],
    );
    await click(
      "双槽配招",
      "学习 连斧破木",
      /^连斧破木$/,
      "确认催化",
      "免费切回原形态",
      "免费切换",
    );
    await state(
      () => [
        pet().free,
        S.tm.连斧破木,
        pet().forms.林场号子,
        S.stock.紫宝石,
        S.stock.噩梦燃料,
      ],
      ["连斧破木", 0, "精挑细选", 4, 18],
    );
    await visit("C04");
    await click(
      "绑定师徒",
      "实操示范",
      "实操示范",
      "实操示范",
      "出师传授",
      "查看徒弟招式库",
    );
    await state(() => [pet().name, pet().library], ["小胖", ["顺手归拢"]]);
    await visit("C01");
    await t.click("#debug");
    await dialog("模拟死亡");
    await click("开始复活", "快进并领回");
    await state(() => [pet().hp, pet().training, pet().place], [50, 4, "球内"]);
    await reset();
    await visit("F02");
    await click("建议");
    await screen("D01");
    await state(() => [v.step, v.north, v.relay], [3, true, true]);
    await t.click("#debug");
    await dialog("模拟中转未授权");
    await click("继续上次工作");
    await expectText(/受阻/);
    await click("处理收货箱", "中转交接授权");
    await esc();
    await click("继续上次工作", "模拟采集", "完成交接", "模拟采集", "完成交接");
    await state(() => [S.stock.木头, S.received, S.fame], [80, 66, 155]);
    await expectText(/库存达标/);
    await reset();
    await visit("D01");
    await click(
      "阿福 · 伐木",
      /^伐木$/,
      "西北",
      "野外中转箱",
      "确认开工",
      "模拟采集",
    );
    await state(() => [S.received, S.stock.木头, S.relay], [48, 62, 12]);
    await click("完成交接");
    await state(
      () => [S.received, S.stock.木头, S.fame, S.districts.at(-1)],
      [60, 74, 155, "黄金林场"],
    );
    await click("查看大世界冒泡");
    await expectText(/黄金伐木队/);
    await visit("D02");
    await click("数量限制", "照样品捡", "浆果");
    await state(() => [S.pick, S.samples], [true, ["松果", "浆果"]]);
    await visit("F01");
    await click("经营项目", "补栽松果", "验收大型林场", "和平招揽");
    await state(
      () => [S.project, S.fame, S.pets.at(-1).name, S.sanity],
      [true, 205, "霜牙", 100],
    );
    await click("流浪工匠", "兑换 连斧破木", "兑换 诱饵球");
    await state(
      () => [S.tm.连斧破木, S.stock.木头, S.stock.诱饵球],
      [2, 34, 6],
    );
    assert.equal(
      await t.getByText("兑换 图鉴密函").getAttribute("aria-disabled"),
      "true",
    );
    await visit("D03");
    await click("全冬");
    await expectText(/缺 60 份/);
    await click("3 天", "5 天", "追加生产", "关闭超频");
    await screen("E01");
    await click("一键暂停", "加强");
    await state(() => forecast().rate, 6.75);
    await click("休整");
    await esc();
    await expectText(/休整 · 零消耗/);
    await click("肉丸", "补足", "执行一批");
    await state(() => [S.stock.肉丸, S.cooked], [10, 11]);
    await visit("E02");
    await click("普通", "高级", "投入彩虹", "开始孵化");
    await state(
      () => [S.egg.type, S.stock.彩虹宝石, S.stock.蜂王浆],
      ["冰火变种猎犬", 0, 3],
    );
    await click("快进并领取");
    await screen("C01");
    await expectText(/蛋招式/);
    await visit("E03");
    await click(/^火焰$/, "★ 异色", "一键取出");
    await state(() => S.pets[8].place, "随行");
    await click("伙伴熔炉", "冶炼地脉", "地脉精华 +30", "自动维护");
    await state(() => [S.durability, S.stock.地脉精华, S.auto], [100, 1, true]);
    await visit("F02");
    await click(
      "换季庆典",
      "重播庆典",
      "跳过回顾",
      "挂上季节奖牌",
      "全收集图鉴",
    );
    await state(() => S.medal, true);
    for (const [label, n] of [
      ["物种与异色", 23],
      ["契合街区", 6],
      ["词条组合", 20],
      ["招式 40", 40],
      ["性格 12", 12],
      ["机制词条", 58],
    ]) {
      await click(label);
      assert.equal(await t.locator(".entry").count(), n);
    }
    await reset();
    assert.deepEqual(faults, []);
    console.log(
      "Passed 18 views at 1366px and 390px, interaction flows and reset; 0 page errors, 0 failed requests.",
    );
  } finally {
    await browser.close();
  }
}
run().catch((e) => {
  console.error(e);
  process.exitCode = 1;
});
