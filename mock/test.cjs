const { chromium } = require("playwright-core");
const { pathToFileURL } = require("node:url");
const path = require("node:path");
const assert = require("node:assert/strict");
const { execFileSync } = require("node:child_process");
const { readFileSync } = require("node:fs");

async function run() {
  assert.equal(
    execFileSync(
      process.execPath,
      [path.join(__dirname, "sync.cjs"), "--check"],
      { encoding: "utf8" },
    ).trim(),
    "18 prototypes",
  );
  const browser = await chromium.launch({
    ...(process.env.CHROME ? { executablePath: process.env.CHROME } : {}),
    headless: true,
    args: ["--mute-audio"],
  });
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
      [23, 12, 58, 20, 42, 6],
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
    await click("确认训练 II 级", "确认训练 III 级", "养林", "确认训练 IV 级");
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
    await expectText(/缺 37 份/);
    await click("3 天", "5 天", "追加生产", "关闭超频");
    await screen("E01");
    await click("一键暂停", "加强");
    await state(() => forecast().rate, 4.5);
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
    await t.evaluate(() => movePet(2, "球内", "待命"));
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
      ["招式 42", 42],
      ["性格 12", 12],
      ["机制词条", 58],
    ]) {
      await click(label);
      assert.equal(await t.locator(".entry").count(), n);
    }
    await reset();
    const blocked = async (label) => {
      const button = t
        .locator("#screen button")
        .filter({ hasText: label })
        .first();
      assert.equal(
        await button.getAttribute("aria-disabled"),
        "true",
        String(label),
      );
      // Exercise the handler too, since Playwright won't click an aria-disabled button.
      await button.evaluate((el) => el.click());
    };
    const collection = (name, action) =>
      t
        .locator("#screen .pane")
        .filter({ hasText: name })
        .getByRole("button", { name: action })
        .click();
    const noText = async (pattern) =>
      assert.doesNotMatch(await t.locator("#screen").innerText(), pattern);

    // A different view can invalidate an open recall preview.
    await visit("A02");
    await click("大壮", "收回球内");
    await visit("E03");
    await collection("大壮", "存入收藏箱");
    await esc();
    await noText(/确认卸货/);
    await state(
      () => [S.pets[1].place, S.bag.includes(1), !!v.menu, forecast().workers],
      ["收藏", false, false, 1],
    );
    await visit("C01");
    await t.click("#debug");
    await dialog("模拟死亡");
    await click("开始复活");
    await t.evaluate(() => {
      for (const i of [1, 4, 5, 6, 7, 8, 9]) movePet(i, "球内", "待命");
      render();
    });
    await blocked("快进并领回");
    await state(() => [pet().hp, S.bag.length], [0, 9]);
    await reset();

    await visit("D01");
    await click("继续上次工作");
    await visit("D01");
    await click("继续上次工作");
    await esc();
    await expectText(/派工已失效/);
    await noText(/模拟采集/);
    await t.evaluate(() => collect());
    await state(
      () => [S.relay, S.stock.木头, v.orderId !== S.orders[0].orderId],
      [0, 62, true],
    );
    await click("继续上次工作", "模拟采集");
    await visit("D02");
    await click("中转箱", "石头");
    await esc();
    await blocked("完成交接");
    await t.evaluate(() => handoff());
    await state(() => [S.relay, S.stock.木头], [12, 62]);
    await visit("C01");
    await t.click("#debug");
    await dialog("模拟死亡");
    await esc();
    await t.evaluate(() => {
      S.boxes[3].kind = "木材";
      render();
    });
    await click("完成交接");
    await state(
      () => [S.stock.木头, pet().action, pet().sanity],
      [74, "等待复活", 92],
    );
    await reset();
    await visit("A02");
    await click("待命");
    await state(() => forecast().workers, 1);
    await click("安排工作", /^伐木$/, "基地范围", "确认开工");
    await state(() => [forecast().workers, pet().area], [2, false]);

    await reset();
    await t.evaluate(() => movePet(2, "球内", "待命"));
    await visit("E03");
    await collection("霜爪", "一键取出换阵");
    await visit("E02");
    await click("投入彩虹", "开始孵化");
    await state(() => [S.egg.parents, S.egg.egg], [[6, 7], "节衣缩食"]);
    await visit("D01");
    await blocked("赤焰");
    await visit("A02");
    await click("霜爪");
    await expectText(/孵化锁定/);
    await noText(/收回球内/);
    await visit("E03");
    await state(
      () => [movePet(6, "收藏", "待命"), movePet(7, "球内", "待命")],
      [false, false],
    );
    await visit("C01");
    await click("下页", "赤焰");
    await blocked("安排工作");
    await visit("E02");
    await click("快进并领取");
    await state(
      () => [
        isBreedingLocked(6),
        isBreedingLocked(7),
        pet().job,
        pet().library,
      ],
      [false, false, "温控", ["节衣缩食"]],
    );
    await reset();

    await visit("A02");
    await click("黑牙", "收回球内");
    await visit("A03");
    await click("集火目标");
    await esc();
    await blocked("收回球内");
    await expectText(/战斗中禁止召回/);
    await noText(/确认卸货/);
    await visit("A03");
    await click("全员紧急撤回");
    await esc();
    await click("收回球内", "确认卸货");
    await state(() => S.pets[2].place, "球内");
    await reset();

    await visit("F01");
    await t.evaluate(() => {
      S.boxes[1].min = S.stock.香气冰淇淋;
    });
    await click("和平招揽");
    await state(
      () => [S.visitor, S.stock.香气冰淇淋, S.stock.暗影捕兽球],
      ["霜牙", 2, 5],
    );
    await click("流浪工匠");
    await t.evaluate(() => {
      S.boxes[2].min = 11;
    });
    await click("兑换 诱饵球");
    await state(
      () => [S.stock.绳子, S.stock.金块, S.stock.诱饵球],
      [16, 20, 3],
    );
    await t.evaluate(() => {
      S.boxes[0].allow = false;
      render();
    });
    await blocked("兑换 连斧破木");
    await visit("D03");
    await click("追加生产");
    await state(() => S.plans.战备[1], 26);
    await t.evaluate(() => {
      S.boxes[2].allow = false;
      render();
    });
    await click("去授权补给仓");
    await state(() => v.box, 2);
    await reset();
    await visit("D03");
    await t.evaluate(() => {
      S.boxes[1].max = 8;
      S.stock.肉 = 5;
      render();
    });
    await blocked("执行一批");
    await t.evaluate(() => {
      S.boxes[1].max = 100;
      simulateDeath(S.pets[6]);
      render();
    });
    await blocked("执行一批");
    await state(() => [S.stock.肉丸, S.stock.肉], [5, 5]);
    await click(/^木头$/);
    await t.evaluate(() => {
      S.boxes[0].kind = "石头";
      render();
    });
    await blocked("执行一批");
    await t.locator('[data-focus="plan-木头-1-1"]').click();
    await state(() => document.activeElement.dataset.focus, "plan-木头-1-1");
    await reset();

    await visit("C04");
    await click("绑定师徒", "实操示范", "老手默契");
    await state(() => S.mentor, {
      master: 0,
      apprentice: 5,
      move: "老手默契",
      progress: 0,
    });
    await click("实操示范", "实操示范", "实操示范");
    await visit("E03");
    await collection("小胖", "存入收藏箱");
    await esc();
    await blocked("出师传授");
    await state(() => S.pets[5].library, []);
    await visit("E03");
    await click("伙伴熔炉", "自动维护", "玩家手采");
    await state(() => [S.stock.地脉精华, S.durability], [0, 90]);
    await blocked("自动采矿");
    await reset();

    await visit("A02");
    await click("大壮");
    await t.click("#items");
    await dialog("连斧破木");
    await esc();
    await dialog("喂食与装备");
    await state(() => pet().name, "大壮");
    await t.click("#debug");
    await t.click("#reset");
    await esc();
    assert.ok(await t.isVisible("#reset"));
    await esc();
    await visit("A01");
    await click("投球捕捉");
    await t.click("#items");
    await t.waitForFunction(() => Date.now() > v.until);
    await esc();
    await t.waitForFunction(() => !$("screen").textContent.includes("跳过"));
    await visit("F02");
    await click("换季庆典", "重播庆典");
    await t.click("#source");
    await t.evaluate(() => (v.end = Date.now() - 1));
    await esc();
    await t.waitForFunction(
      () => !$("screen").textContent.includes("跳过回顾"),
    );
    await visit("A03");
    await click("铃铛", "单只静音");
    await t.click("#debug");
    await dialog("模拟遇袭");
    await state(() => $("toast").textContent, "黑牙在北林遇袭");
    await click("铃铛");
    await t.evaluate(() => bubble("静默测试", S.pets[2], { urgent: true }));
    await state(() => $("toast").textContent, "黑牙在北林遇袭");
    await visit("B03");
    await click("切换为成员");
    await esc();
    await click("展开最近");
    await noText(/遇袭|倒下/);
    await reset();
    await t.evaluate(() => (S.project = true));
    await visit("B03");
    await click(
      "升级至 Lv.4",
      "升级至 Lv.5",
      "确认启用主专精",
      "美食工坊",
      "确认启用副专精",
    );
    await state(
      () => [S.level, S.specialty, S.secondary],
      [5, "林业营地", "美食工坊"],
    );
    for (const [pet, pattern] of [
      [1, /商队头牛/],
      [3, /蜂场管家/],
      [6, /灶火厨师/],
      [7, /冰霜巡查员/],
    ]) {
      await t.evaluate((pet) => go("C02", { pet }), pet);
      await expectText(pattern);
      await clean();
    }
    await visit("E03");
    await click(/^运输$/, "锁定");
    await blocked("存入收藏箱");
    await state(() => [S.pets[1].locked, S.pets[1].place], [true, "营地"]);
    await reset();

    // The finalized catalogs are also checked against the source document.
    const moveNames = [
      ...readFileSync(
        path.join(__dirname, "../docs/design/traits-and-moves.md"),
        "utf8",
      ).matchAll(/^\| ([^|]+) \| (核心|自由) \|/gm),
    ].map((m) => m[1].trim());
    assert.equal(moveNames.length, 42);
    assert.deepEqual(
      await t.evaluate(() => Object.keys(moves).sort()),
      moveNames.sort(),
    );
    await state(
      () => [S.level, countPlace("随行"), S.pets.map((p) => p.level)],
      [3, 2, [20, 14, 12, 11, 15, 5, 8, 13, 14, 15, 12, 12, 11, 10]],
    );
    assert.doesNotMatch(
      await t.evaluate(() => JSON.stringify(moods)),
      /[±+\-]\d|%/,
    );
    await state(() => [levelXP(5), levelXP(12), levelXP(20)], [160, 720, 1600]);
    await state(() => {
      const p = companion(
        "经验样本",
        "猪人",
        1,
        "伐木",
        "林场号子",
        [],
        "勤勉",
        [],
      );
      for (const key of ["work", "contribution", "goal"]) gainXP(p, key, 999);
      return [p.level, p.experience, p.dailyXP, p.origin, p.trust, loadout(p)];
    }, [
      4,
      120,
      { work: 45, contribution: 45, goal: 30 },
      "原生一阶",
      25,
      "林场号子 + Lv.12 解锁",
    ]);

    // A01 capture, Lv.5 growth, Lv.12 evolution, locked appearance and IV style.
    await visit("A01");
    await expectText(/4 拍心跳/);
    await click("投球捕捉", "跳过");
    await expectText(/原生一阶 Lv.1/);
    await state(
      () => [S.pets.at(-1).origin, S.pets.at(-1).trust],
      ["原生一阶", 25],
    );
    await click("前往球袋", "放出伙伴");
    assert.equal(await t.locator(".quadrants > .pane").count(), 4);
    await click("手持食物左键直喂", "手持装备左键直穿", "手持空球左键补绑");
    await state(
      () => [
        pet().hunger,
        pet().gear,
        pet().ballBinding,
        S.stock.工匠齿轮,
        dlg.open,
      ],
      [98, true, 2, 1, false],
    );
    await click("查看双页手账", "成长进化", "不变印记");
    await blocked("确认 Lv.5");
    await t.click("#debug");
    await dialog("经验升至 Lv.5");
    await blocked("确认 Lv.5");
    await t.click("#debug");
    await dialog("有效交货与月圆");
    const beforeGrowth = await t.evaluate(() => S.stock);
    await click("确认 Lv.5");
    await state(() => S.stock, beforeGrowth);
    await state(
      () => [pet().adult, pet().evolved, pet().everstone, appearance(pet())],
      [true, false, true, "不变印记 · 原生一阶萌态（全部高阶能力保留）"],
    );
    await expectText(/成长蜕变.*触媒分支.*天象奇遇.*高信赖/);
    await blocked("确认 Lv.12");
    await t.click("#debug");
    await dialog("经验升至 Lv.12");
    await click("确认 Lv.12", "确认训练 I 级");
    await blocked("确认训练 II 级");
    await t.click("#debug");
    await dialog("经验升至 Lv.15");
    await click("确认训练 II 级");
    await blocked("确认训练 III 级");
    await t.click("#debug");
    await dialog("经验升至 Lv.18");
    await click("确认训练 III 级");
    await blocked("确认训练 IV 级");
    await t.click("#debug");
    await dialog("经验升至 Lv.20");
    await blocked("确认训练 IV 级");
    await click("养林", "确认训练 IV 级");
    const beforeStyle = await t.evaluate(() => S.stock);
    await click("赶工");
    await state(
      () => [pet().training, pet().talent, pet().everstone],
      [4, "赶工", true],
    );
    await state(() => S.stock, beforeStyle);
    await click("双槽配招", "学习 连斧破木", /^连斧破木$/);
    await expectText(/I→II\(25次\)→III\(80次\).*零突破材料费/);
    const beforePractice = await t.evaluate(() => S.stock);
    await state(() => {
      useMove(pet(), pet().core, 24);
      const a = moveRank(pet(), pet().core);
      useMove(pet(), pet().core);
      const b = moveRank(pet(), pet().core);
      useMove(pet(), pet().core, 55);
      render();
      return [a, b, moveRank(pet(), pet().core), pet().free, pet().everstone];
    }, ["I", "II", "III", "连斧破木", true]);
    await state(() => S.stock, beforePractice);
    await click("流浪工匠兑换");
    await state(() => [v.id, v.section], ["F01", 3]);
    await expectText(/定向定制已解锁 TM/);
    await reset();

    // Both catalyst and celestial branches change the real core/ecology; bond is free.
    await t.evaluate(() => {
      movePet(13, "营地", "待命");
      S.pets[13].level = 12;
      go("C02", { pet: 13 });
    });
    await click("触媒分支 · 炽焰魔犬", "确认 Lv.12");
    await state(
      () => [pet().evolutionForm, pet().core, ecoOf(pet()), S.stock.红宝石],
      ["炽焰魔犬", "炽焰连袭", "火焰", 4],
    );
    await t.evaluate(() => {
      const i = addToBag(
        companion("月圆样本", "猪人", 12, "伐木", "林场号子", [], "勤勉", []),
      );
      movePet(i, "营地", "待命");
      S.pets[i].evolved = false;
      go("C02", { pet: i });
    });
    await click("天象奇遇 · 月圆月岩");
    await blocked("确认 Lv.12");
    await t.click("#debug");
    await dialog("有效交货与月圆");
    await click("确认 Lv.12");
    await state(
      () => [phase(pet()), pet().core, ecoOf(pet()), S.stock.月岩],
      ["月光狂猪", "月辉狂袭", "暗影/重甲", 2],
    );
    await t.evaluate(() => {
      const i = addToBag(
        companion("羁绊样本", "兔子", 12, "采集", "丰收之歌", [], "温柔", []),
      );
      movePet(i, "营地", "待命");
      Object.assign(S.pets[i], { evolved: false, trust: 74 });
      go("C02", { pet: i });
    });
    await blocked("确认 Lv.12");
    const beforeBond = await t.evaluate(() => S.stock);
    await t.evaluate(() => {
      pet().trust = 75;
      render();
    });
    await click("确认 Lv.12");
    await state(() => [pet().evolved, phase(pet())], [true, "绒耳灌丛斥候"]);
    await state(() => S.stock, beforeBond);
    await reset();

    // One cap function protects direct state transitions and all UI entry points.
    await state(() => {
      const results = [];
      for (let level = 1; level <= 5; level++) {
        S = initial();
        S.level = level;
        movePet(2, "球内", "待命");
        movePet(3, "球内", "待命");
        const accepted = [7, 8, 9, 10].map((i) =>
          movePet(i, "随行", "随行护主"),
        );
        results.push([followCap(), countPlace("随行"), accepted]);
      }
      S = initial();
      render();
      return results;
    }, [
      [1, 1, [true, false, false, false]],
      [1, 1, [true, false, false, false]],
      [2, 2, [true, true, false, false]],
      [2, 2, [true, true, false, false]],
      [3, 3, [true, true, true, false]],
    ]);
    await visit("A02");
    await blocked(/^跟随$/);
    await visit("E03");
    await collection("霜爪", "锁定");
    await t.evaluate(() => {
      S.pets[7].locked = false;
      render();
    });
    assert.equal(
      await t
        .locator(".pane")
        .filter({ hasText: "霜爪" })
        .getByRole("button", { name: "一键取出换阵" })
        .getAttribute("aria-disabled"),
      "true",
    );
    await visit("B03");
    await expectText(/随行.*2 只/);
    await click("升级至 Lv.4");
    await state(() => followCap(), 2);
    await click("升级至 Lv.5");
    await expectText(/3 宠经典铁三角/);
    await visit("E03");
    await collection("霜爪", "一键取出换阵");
    await state(
      () => [countPlace("随行"), forecast().fighters, forecast().rate],
      [3, 3, 4.5],
    );
    await visit("E01");
    await expectText(/3 只随行 · 日耗 4.5/);
    await visit("D03");
    await expectText(/战备日耗 4.5/);
    await reset();

    await visit("A02");
    await t.click("#debug");
    await dialog("第 1 天");
    await click("随身拾荒", "模拟路边拾荒");
    await state(
      () => [
        pet().scavenging,
        pet().place,
        pet().action,
        pet().pack,
        S.stock.木头,
      ],
      [true, "随行", "随身拾荒 · 主人 10 格移动工作圈", { 木头: 1 }, 62],
    );
    await click("打开驮包");
    await expectText(/木头 ×1/);
    await esc();
    await click("待命");
    await state(() => pet().scavenging, false);
    await reset();
    // Re-entering day one preserves the original camp level; returning never downgrades it.
    await visit("A02");
    for (let i = 0; i < 2; i++) {
      await t.click("#debug");
      await dialog("第 1 天");
      await state(
        () => [
          S.demoCampLevel,
          S.level,
          S.hasCamp,
          countPlace("随行") <= followCap(),
        ],
        [3, 1, false, true],
      );
    }
    await t.click("#debug");
    await dialog("返回已建基地场景");
    await state(() => [S.level, S.hasCamp, followCap()], [3, true, 2]);
    await t.click("#debug");
    await dialog("第 1 天");
    await t.evaluate(() => {
      S.level = 5;
      for (const i of [2, 3, 7]) movePet(i, "随行", "随行护主");
      render();
    });
    await t.click("#debug");
    await dialog("返回已建基地场景");
    await state(
      () => [
        S.level,
        S.demoCampLevel,
        S.hasCamp,
        countPlace("随行"),
        followCap(),
      ],
      [5, 3, true, 3, 3],
    );
    await reset();
    await t.keyboard.press("v");
    await screen("A03");
    await expectText(/默认 V 键呼出.*modinfo.lua.*随行 2\/2/);
    await click("主人普攻", "主人普攻", "主人普攻");
    await state(
      () => [
        S.playerHits,
        S.events[0].msg.includes("黑牙协力追击"),
        S.pets[2].proficiency.群猎扑击,
      ],
      [3, true, 1],
    );
    await click("主人普攻", "主人普攻", "主人普攻");
    await state(() => S.pets[2].proficiency.群猎扑击, 1);
    assert.equal(await t.locator(".compact-event").count(), 3);
    await click("模拟 Boss AoE");
    await expectText(/请全员紧急撤回/);
    await t.keyboard.press("4");
    await state(
      () => [S.bossWindup, S.pets[2].inCombat, S.command],
      [false, false, "全员紧急撤回"],
    );
    await reset();

    // Lv.20 master, shared registration, pause and graduation are independent of training.
    await visit("C04");
    await click("联机共享名师登记");
    await state(() => S.pets[0].sharedMentor, true);
    await t.evaluate(() => {
      S.pets[0].level = 19;
      render();
    });
    await blocked("绑定师徒");
    await t.evaluate(() => {
      S.pets[0].level = 20;
      S.pets[5].level = 20;
      render();
    });
    await blocked("绑定师徒");
    await t.evaluate(() => {
      S.pets[5].level = 5;
      render();
    });
    await click("绑定师徒", "暂停");
    await t.evaluate(() => practice());
    await state(() => S.mentor.progress, 0);
    await click("继续", "实操示范", "实操示范", "实操示范", "出师传授");
    await t.evaluate(() => practice());
    await state(
      () => [S.mentor.done, S.pets[5].library, S.pets[5].dailyXP.goal],
      [true, ["顺手归拢"], 30],
    );
    await click("解除关系");
    await state(() => S.mentor, null);
    await click("老手默契", "绑定师徒");
    await state(
      () => [
        S.mentor.move,
        S.mentor.progress,
        !!S.mentor.done,
        S.pets[5].library,
      ],
      ["老手默契", 0, false, ["顺手归拢"]],
    );
    await reset();

    // Weekly stock transactions: dedup, three boxes, no gold, lifetime fame cap.
    await visit("F01");
    await click("每周商队贡箱");
    await blocked("派牛押送");
    await t.evaluate(() => {
      S.level = 4;
      S.stock.香气冰淇淋 = 4;
      render();
    });
    await click("林木贡箱");
    await state(
      () => [
        S.tributeWeek,
        S.tributeKinds,
        S.stock.工匠礼券,
        S.fame,
        S.tributeFame,
        S.stock.金块,
      ],
      [1, ["林木贡箱"], 1, 125, 10, 20],
    );
    await blocked("林木贡箱");
    await click("矿石贡箱", "蜂蜡贡箱");
    await blocked("美食贡箱");
    await state(
      () => [S.tributeWeek, S.stock.工匠礼券, S.fame, S.stock.金块],
      [3, 3, 145, 20],
    );
    await t.click("#debug");
    await dialog("跨周重置");
    await state(
      () => [S.tributeWeek, S.tributeKinds, S.tributeFame],
      [0, [], 30],
    );
    await click("美食贡箱");
    await t.click("#debug");
    await dialog("跨周重置");
    await t.click("#debug");
    await dialog("补齐贡箱");
    await t.evaluate(() => {
      S.tributeFame = 115;
      render();
    });
    const fameBeforeCap = await t.evaluate(() => S.fame);
    await click("林木贡箱");
    await state(() => S.tributeFame, 120);
    assert.equal(await t.evaluate(() => S.fame), fameBeforeCap + 5);
    await click("矿石贡箱");
    assert.equal(await t.evaluate(() => S.fame), fameBeforeCap + 5);
    await expectText(/\+0（已达 120 终身上限）/);
    await state(() => S.stock.金块, 20);
    await t.click("#debug");
    await dialog("跨周重置");
    await t.evaluate(() => {
      S.boxes[2].min = S.stock.木板 - 9;
      render();
    });
    await blocked("林木贡箱");
    await t.evaluate(() => {
      const before = JSON.stringify(S.stock);
      deliverTribute("林木贡箱")();
      if (before !== JSON.stringify(S.stock))
        throw Error("Tribute crossed reserve");
      S.boxes[2].min = 0;
      S.boxes[2].allow = false;
      render();
    });
    await blocked("林木贡箱");
    await reset();

    await visit("F01");
    await click("流浪工匠");
    await t.evaluate(() => {
      S.stock.工匠礼券 = 6;
      render();
    });
    for (const name of ["碎冰重击", "生命绽放", "反震荆棘", "猎杀之势"])
      await blocked("定向定制 " + name);
    await click("定向定制 连斧破木");
    await state(() => [S.stock.工匠礼券, S.tm.连斧破木], [3, 2]);
    await t.click("#debug");
    await dialog("模拟击败独眼巨鹿");
    await click("定向定制 碎冰重击");
    await state(
      () => [S.stock.工匠礼券, S.tm.碎冰重击, S.defeatedBosses],
      [0, 1, ["独眼巨鹿"]],
    );
    await blocked("定向定制 连斧破木");
    await t.evaluate(() => {
      S.seasonProgress = 0.69;
      render();
    });
    await blocked("参加并完成");
    await t.evaluate(() => {
      S.seasonProgress = 0.7;
      render();
    });
    await click("参加并完成");
    await blocked("参加并完成");
    await state(
      () => [S.stock.工匠礼券, S.contests, S.history.at(-1)],
      [1, ["1:秋"], "秋季竞赛纪念 · 全队参与完赛"],
    );
    await visit("F02");
    await click("换季庆典");
    await expectText(/联机全队玩家趣味头衔榜/);
    for (const title of ["最佳后勤官", "最佳捕手", "荒野建筑师"])
      await expectText(new RegExp(title));
    await click("全收集图鉴");
    await expectText(/图鉴覆盖度.*招式.*\/42/);
    await click("性格 12");
    await noText(/±|[+-][45]%/);
    await reset();

    // Visitor discovery cannot be bypassed by the cached pay handler.
    await visit("F01");
    await t.evaluate(() => {
      S.seenSpecies = [];
      render();
    });
    await blocked("和平招揽");
    await t.evaluate(() => {
      S.seenSpecies.push("冰猎犬");
      render();
    });
    await click("和平招揽");
    await state(
      () => [
        S.pets.at(-1).level,
        S.pets.at(-1).trust,
        S.pets.at(-1).origin,
        S.pets.at(-1).evolved,
      ],
      [1, 25, "原生一阶", false],
    );
    await reset();

    // Marriage consent and owner are locked together with the actual hatch result.
    await visit("E02");
    await click("双人联姻孵化 · 关");
    await blocked("开始孵化");
    await click("阿明授权");
    await blocked("开始孵化");
    await click("小兰授权", "幼崽归属", "投入彩虹", "开始孵化");
    await state(
      () => [
        S.egg.origin,
        S.egg.trust,
        S.egg.owner,
        S.egg.marriage,
        S.egg.parents,
      ],
      ["幼崽", 25, "小兰", true, [6, 7]],
    );
    await click("快进并领取");
    await state(
      () => [
        phase(pet()),
        pet().level,
        pet().training,
        pet().evolved,
        pet().owner,
      ],
      ["幼崽", 1, 0, false, "小兰"],
    );
    await reset();

    // Offscreen state is staged, constrained and committed once on wake-up.
    await t.evaluate(() => {
      S.imprint = false;
      S.plans.木头[1] = 200;
      S.boxes[0].max = 200;
      simulateOffscreen();
    });
    await state(
      () => [S.stock.木头, S.received, S.offscreen.received, S.offscreen.stops],
      [62, 48, 40, []],
    );
    await t.evaluate(() => {
      returnToCamp();
      render();
    });
    await state(
      () => [S.stock.木头, S.received, S.stock.饲料, S.stock.松果],
      [102, 88, 12, 1],
    );
    await reset();
    await t.evaluate(() => {
      S.imprint = false;
      S.offscreenRoutes[0].history = [];
      simulateOffscreen();
      returnToCamp();
      render();
    });
    await state(() => [S.stock.木头, S.received], [78, 64]);
    await reset();
    await t.evaluate(() => {
      S.imprint = false;
      S.plans.木头[1] = 100;
    });
    await visit("B01");
    await click("模拟离营 1 天");
    await state(
      () => [S.stock.木头, S.received, S.offscreen.received, S.offscreen.ticks],
      [62, 48, 38, 2],
    );
    await click("回营 · 原子写入");
    await state(
      () => [
        S.stock.木头,
        S.received,
        S.stock.饲料,
        S.stock.松果,
        S.offscreenRoutes[0].remaining,
        S.offscreenRoutes[0].tool,
      ],
      [100, 86, 12, 1, 118, 70],
    );
    await expectText(/外出 1 天离屏摘要.*入库木头 \+38/);
    await t.evaluate(() => returnToCamp());
    await state(() => S.received, 86);
    await reset();
    await t.evaluate(() => {
      S.imprint = false;
      S.boxes[0].max = 65;
    });
    await visit("D01");
    await click("模拟离营 1 天");
    await state(
      () => [S.offscreen.received, S.offscreen.ticks, S.stock.木头],
      [3, 1, 62],
    );
    await expectText(/立即截断停算/);
    await click("回营 · 原子写入");
    await state(() => [S.stock.木头, S.received], [65, 51]);
    await reset();
    await t.evaluate(() => {
      S.boxes[0].max = 62;
    });
    await visit("B01");
    await click("模拟离营 1 天", "回营 · 原子写入");
    await state(
      () => [
        S.stock.木头,
        S.received,
        S.stock.饲料,
        S.offscreenRoutes[0].remaining,
      ],
      [62, 48, 14, 156],
    );
    await reset();
    await visit("B01");
    await click("模拟离营 1 天");
    await t.evaluate(() => {
      S.boxes[0].allow = false;
    });
    await click("回营 · 原子写入");
    await expectText(/摘要已取消/);
    await state(() => [S.stock.木头, S.received, S.stock.饲料], [62, 48, 14]);
    await reset();
    for (const condition of ["food", "trees", "blocked", "permission"]) {
      await t.evaluate((condition) => {
        if (condition === "food") S.stock.饲料 = 0;
        if (condition === "trees") S.offscreenRoutes[0].remaining = 0;
        if (condition === "blocked") S.offscreenRoutes[0].blocked = "道路被堵";
        if (condition === "permission") S.boxes[3].allow = false;
        simulateOffscreen();
        returnToCamp();
        render();
      }, condition);
      await state(() => [S.stock.木头, S.received], [62, 48]);
      await expectText(/立即截断停算/);
      await reset();
    }
    // A relay cannot use reserved space, idle/fighting haulers, or unpaid hauler upkeep.
    for (const condition of [
      "reserved",
      "idle",
      "combat",
      "haulerFood",
      "haulerImprint",
    ]) {
      const before = await t.evaluate((condition) => {
        if (condition === "reserved") S.boxes[3].min = S.boxes[3].max;
        if (condition === "idle") S.pets[1].working = false;
        if (condition === "combat") S.pets[1].inCombat = true;
        if (condition === "haulerFood") S.stock.饲料 = 0.75;
        if (condition === "haulerImprint") S.stock.燧石 = 0.75;
        const before = [
          structuredClone(S.stock),
          S.received,
          structuredClone(S.offscreenRoutes),
        ];
        simulateOffscreen();
        return before;
      }, condition);
      await state(() => [S.offscreen.received, S.offscreen.ticks], [0, 1]);
      await t.evaluate(() => {
        returnToCamp();
        render();
      });
      await state(() => [S.stock, S.received, S.offscreenRoutes], before);
      await expectText(/立即截断停算/);
      await reset();
    }
    await t.evaluate(() => {
      S.imprint = false;
      S.boxes[3].min = S.boxes[3].max - 5;
      simulateOffscreen();
    });
    await state(() => [S.offscreen.received, S.offscreen.ticks], [5, 1]);
    await t.evaluate(() => {
      returnToCamp();
      render();
    });
    await state(() => [S.stock.木头, S.received, S.stock.饲料], [67, 53, 13]);
    await expectText(/中转箱有效交接空间不足/);
    await reset();
    for (const condition of ["reserved", "idle", "combat"]) {
      await t.evaluate((condition) => {
        simulateOffscreen();
        if (condition === "reserved") S.boxes[3].min = S.boxes[3].max;
        if (condition === "idle") S.pets[1].working = false;
        if (condition === "combat") S.pets[1].inCombat = true;
        returnToCamp();
        render();
      }, condition);
      await state(
        () => [
          S.stock.木头,
          S.received,
          S.stock.饲料,
          S.offscreenRoutes[0].remaining,
        ],
        [62, 48, 14, 156],
      );
      await expectText(/摘要已取消/);
      await reset();
    }
    // Relay upkeep includes both workers, with a shared hauler charged once each half-day.
    for (const relay of [false, true]) {
      await t.evaluate((relay) => {
        S.orders[0].relay = relay;
        S.plans.木头[1] = S.boxes[0].max = 200;
        simulateOffscreen();
        returnToCamp();
        render();
      }, relay);
      await state(
        () => [
          S.received,
          S.stock.木头,
          S.stock.饲料,
          S.stock.石头,
          S.stock.燧石,
        ],
        relay ? [88, 98, 12, 34, 20] : [88, 100, 13, 35, 21],
      );
      await reset();
    }
    await t.evaluate(() => {
      S.plans.木头[1] = S.boxes[0].max = 200;
      S.stock.松果 = 20;
      movePet(4, "营地", "伐木", { working: true, north: true });
      S.orders[4] = { job: "伐木", north: true, relay: true, orderId: 1 };
      S.offscreenRoutes.push({
        ...structuredClone(S.offscreenRoutes[0]),
        pet: 4,
        orderId: 1,
      });
      simulateOffscreen();
    });
    await state(
      () => [S.offscreen.received, S.offscreen.ticks, S.stock.饲料],
      [80, 2, 14],
    );
    await t.evaluate(() => {
      returnToCamp();
      render();
    });
    await state(
      () => [
        S.received,
        S.stock.木头,
        S.stock.饲料,
        S.stock.石头,
        S.stock.燧石,
        S.stock.松果,
      ],
      [128, 136, 11, 33, 19, 12],
    );
    await reset();
    console.log(
      "Passed P2 boundary regressions: relay reserved capacity & batch limit / hauler duty & combat rechecks / hauler upkeep & half-day dedup / day-one level restoration / mentor release & rebinding.",
    );
    // New drawer states and tab bodies must also fit the mobile viewport.
    for (const width of [1366, 390]) {
      await t.setViewportSize({ width, height: 830 });
      for (const [id, opts] of [
        ["A02", {}],
        ["A03", { more: true }],
        ["C02", {}],
        ["F01", { section: 2 }],
        ["F01", { section: 3 }],
        ["F02", { report: 1 }],
        ["F02", { report: 2, book: 3 }],
      ]) {
        await t.evaluate(([id, opts]) => go(id, opts), [id, opts]);
        await clean();
      }
    }
    await reset();
    console.log(
      "Passed finalized-design regressions: Lv.1–20 / 42 moves / 1,1,2,2,3 followers / 4 quadrants / V concert & AoE / weekly tribute & boss TM gates / marriage & shared mentor / atomic EntitySleep settlement.",
    );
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
