const { chromium } = require("playwright-core");
const { pathToFileURL } = require("node:url");
const path = require("node:path");
const assert = require("node:assert/strict");
const { execFileSync } = require("node:child_process");
const { readFileSync } = require("node:fs");

const viewIds = [
  "A01",
  "A02",
  "A03",
  "B01",
  "B02",
  "C01",
  "D01",
  "D02",
  "E02",
  "F01",
];
const owned = [
  "index.html",
  "style.css",
  "camp.css",
  "companions.css",
  "adventure.css",
  "app.js",
  "items.js",
  "camp.js",
  "companions.js",
  "operations.js",
  "adventure.js",
  "start.js",
  "README.md",
  "test.cjs",
];
const forbidden = [
  "双槽" + "配招",
  "槽位 " + "1",
  "槽位 " + "2",
  "变异" + "催化",
  "永久" + "训练",
  "勤作" + "铭印",
  "守护" + "铭印",
  "双层" + "维护",
  "超频" + "开关",
  "战备" + "动员",
  "58" + " 条",
  "20 组" + "隐藏",
  "42" + " 招",
  "40" + " 招",
];

async function run() {
  const sync = execFileSync(
    process.execPath,
    [path.join(__dirname, "sync.cjs"), "--check"],
    { encoding: "utf8" },
  ).trim();
  assert.equal(sync, "10 prototypes");
  for (const file of owned) {
    const content = readFileSync(path.join(__dirname, file), "utf8");
    for (const word of forbidden)
      assert.ok(!content.includes(word), `${file}: obsolete text ${word}`);
  }
  console.log(
    "PASS sync: 10 prototypes; owned files contain no removed concepts",
  );
  const browser = await chromium.launch({
    executablePath: process.env.CHROME || undefined,
    headless: true,
    args: ["--mute-audio"],
  });
  const faults = [],
    failed = [],
    screenshots = [];
  let assertions = 0,
    layouts = 0;
  try {
    const t = await browser.newPage({
      viewport: { width: 1366, height: 900 },
      reducedMotion: "reduce",
    });
    t.setDefaultTimeout(5000);
    t.on("pageerror", (e) => faults.push(e.stack));
    t.on("requestfailed", (r) =>
      failed.push(r.url() + ": " + r.failure()?.errorText),
    );
    await t.goto(pathToFileURL(path.join(__dirname, "index.html")).href);
    const eq = async (fn, expected, message) => {
      assert.deepEqual(await t.evaluate(fn), expected, message);
      assertions++;
    };
    const text = async (re, root = "#screen") => {
      assert.match(await t.locator(root).innerText(), re);
      assertions++;
    };
    const reset = async (id = "B01", opts = {}) => {
      await t.evaluate(
        ({ id, opts }) => {
          S = initial();
          stack = [];
          v = {};
          go(id, opts);
        },
        { id, opts },
      );
    };
    const click = async (label, root = "#screen") => {
      const button = t
        .locator(root)
        .getByRole("button")
        .filter({ hasText: label })
        .first();
      await button.click({
        force: (await button.getAttribute("aria-disabled")) === "true",
      });
    };
    const esc = () => t.keyboard.press("Escape");
    const geometry = async () => {
      await t.evaluate(() =>
        Promise.all([...document.images].map((i) => i.decode())),
      );
      const result = await t.evaluate(() => ({
        width: document.documentElement.scrollWidth,
        viewport: innerWidth,
        images: [...document.images].every(
          (i) => i.complete && i.naturalWidth > 0,
        ),
        disabled: [
          ...document.querySelectorAll("#screen [aria-disabled='true']"),
        ].every((b) => b.title && b.querySelector(".blocked")?.textContent),
        badText: /undefined|NaN/.test(
          document.querySelector("#screen").textContent,
        ),
        outside: [...document.querySelectorAll("#screen button")]
          .filter((b) => {
            const r = b.getBoundingClientRect();
            return r.width > 0 && (r.left < -1 || r.right > innerWidth + 1);
          })
          .map((b) => b.textContent),
      }));
      assert.equal(
        result.width,
        result.viewport,
        "horizontal document overflow",
      );
      assert.equal(result.images, true, "all local art decodes");
      assert.equal(
        result.disabled,
        true,
        "disabled actions explain their reason",
      );
      assert.equal(result.badText, false);
      assert.deepEqual(result.outside, [], "buttons stay within screen");
      assertions += 5;
      layouts++;
    };
    await eq(() => Object.keys(pages), viewIds);
    await eq(() => Object.keys(prototypes), viewIds);
    await eq(
      () =>
        [species, districts, combos, traits, moves, moods, gears].map(
          (x) => Object.keys(x).length,
        ),
      [27, 6, 12, 20, 46, 12, 6],
    );
    await eq(
      () => [1, 2, 3, 4, 5].map((n) => [caps[n - 1], followCap(n)]),
      [
        [4, 1],
        [8, 1],
        [12, 2],
        [16, 3],
        [20, 3],
      ],
    );
    await eq(
      () =>
        [...document.querySelectorAll("header nav button")].map(
          (b) => b.textContent,
        ),
      ["营地首页", "野外捕捉", "球袋", "V键指挥", "物品包"],
    );
    await eq(() => document.querySelectorAll("audio,video").length, 0);

    for (const width of [1366, 390]) {
      await t.setViewportSize({ width, height: width === 390 ? 844 : 900 });
      for (const id of viewIds) {
        for (
          let sub = 0;
          sub < ({ B02: 3, C01: 3, E02: 3, F01: 4 }[id] || 1);
          sub++
        ) {
          await t.evaluate(({ id, sub }) => go(id, { sub }), { id, sub });
          await geometry();
          if (id === "F01" && sub === 3)
            for (let dex = 0; dex < 6; dex++) {
              await t.evaluate((dex) => {
                v.dex = dex;
                render();
              }, dex);
              await geometry();
              assert.equal(
                await t.locator(dex === 0 ? ".dex-matrix article" : ".dex-grid article").count(),
                [27, 6, 12, 20, 46, 12][dex],
              );
              assertions++;
            }
          if (["B01", "A02"].includes(id) || (id === "C01" && sub < 2)) {
            await t.evaluate(() => document.activeElement.blur());
            const name = `/tmp/pal-craft-${id}${id === "C01" ? "-" + sub : ""}-${width}.png`;
            if (!process.env.PC_NO_SCREENSHOTS) await t.screenshot({
              path: name,
              fullPage: true,
              animations: "disabled",
            });
            if (!process.env.PC_NO_SCREENSHOTS) screenshots.push(name);
            // Check actual hit targets, including scrollable roster buttons.
            for (const button of await t.locator("#screen button").all()) {
              await button.scrollIntoViewIfNeeded();
              const clear = await button.evaluate((el) => {
                const r = el.getBoundingClientRect(),
                  x = r.left + r.width / 2,
                  y = r.top + r.height / 2;
                const hit = document.elementFromPoint(x, y);
                return el === hit || el.contains(hit);
              });
              assert.ok(
                clear,
                `${id} ${width}: obscured button ${await button.innerText()}`,
              );
              assertions++;
            }
          }
        }
      }
    }
    console.log(
      `PASS layouts: ${layouts} view/tab/catalog states at 1366x900 and 390x844; all images and button targets checked`,
    );
    await t.setViewportSize({ width: 1366, height: 900 });

    await reset();
    assert.equal(await t.locator(".camp-entries > button").count(), 5);
    assertions++;
    for (const [cls, id] of [
      ["north", "D01"],
      ["kitchen", "D02"],
      ["spring", "B02"],
      ["nest", "E02"],
      ["gate", "F01"],
    ]) {
      await reset();
      await t.locator(`.hotspot.${cls} > button`).click();
      await eq(() => v.id, id);
      await esc();
      await eq(() => v.id, "B01");
    }
    await reset();
    await click("我的伙伴");
    await eq(() => v.id, "C01");
    await esc();
    assert.match(
      await t.evaluate(() => document.activeElement.textContent),
      /我的伙伴/,
    );
    assertions++;
    await t.click("#tools");
    await click("原型目录", "#overlay");
    await eq(() => document.querySelectorAll("#list button").length, 10);
    await t.fill("#query", "A02");
    await eq(() => document.querySelectorAll("#list button").length, 1);
    await esc();
    await eq(
      () => dlg.open && document.activeElement.textContent.includes("原型目录"),
      true,
    );
    await esc();
    await eq(() => document.activeElement.id, "tools");
    await t.click("#tools");
    await click("ASCII原图对照", "#overlay");
    await text(/灰松营地/, "pre");
    await esc();
    await esc();
    await t.click("#tools");
    await click("场景调试与重置", "#overlay");
    await click("重置全部数据", "#overlay");
    await click("确认重置", "#overlay");
    await eq(() => v.id, "B01");
    console.log(
      "PASS shell: five game links, nested tools, ASCII, reset, Esc and focus restoration",
    );

    await reset("A01");
    for (const name of ["暗影球", "诱饵球", "夜行球", "重锤球"])
      await click(name);
    await click("诱饵球");
    await click("投球捕捉");
    await text(/四拍心跳/);
    await t.click("#items");
    await t.waitForTimeout(350);
    await eq(() => dlg.open, true, "capture timer must not dismiss a popup");
    await esc();
    await click("移动跳过");
    await eq(() => {
      const p = S.pets[S.captured];
      return [
        S.bag.length,
        S.sanity,
        S.stock.诱饵球,
        p.level,
        p.bond,
        p.baby,
        p.learned,
        p.traits,
      ];
    }, [5, 95, 3, 1, 25, false, ["干劲号子"], ["老林工"]]);
    await click("投球捕捉");
    await eq(() => [S.bag.length, S.sanity], [5, 95]);
    await click("前往球袋");
    await eq(() => v.id, "A02");
    await reset("A01");
    await t.evaluate(() => {
      S.bag = Array(9).fill(0);
      capture();
    });
    await eq(() => [S.sanity, S.stock.诱饵球], [100, 4]);
    await reset("A01");
    await t.evaluate(() => {
      S.sanity = 4;
      capture();
    });
    await eq(() => S.bag.length, 4);
    console.log(
      "PASS capture: four ball cards, four beats, Lv.1 wild record, initial bond 25, bag and sanity limits",
    );

    await reset("A02");
    await click("食物直喂");
    await t.locator(".pet-target").click();
    await eq(() => [S.pets[0].hunger, S.stock.食物, dlg.open], [98, 7, false]);
    await click("装备直穿");
    await t.locator(".pet-target").click();
    await eq(() => [S.pets[0].gear, dlg.open], ["工匠齿轮", false]);
    await click("空球补绑");
    await t.locator(".pet-target").click();
    await eq(
      () => [
        S.stock.空球,
        S.pets[0].binding,
        S.pets[0].oldBallInvalid,
        dlg.open,
      ],
      [11, 1, true, false],
    );
    await click("随行", ".brass");
    await click("收回球内");
    await text(/卸货预览/, "#overlay");
    await esc();
    await eq(() => [S.pets[0].cargo, S.pets[0].pack.木头], [4, 4]);
    await click("收回球内");
    await click("确认卸货并收球", "#overlay");
    await eq(
      () => [
        S.stock.木头,
        S.pets[0].cargo,
        S.pets[0].pack,
        S.pets[0].place,
        S.pets[0].cooldown > Date.now(),
      ],
      [8, 0, {}, "球内", true],
    );
    await t.evaluate(() => recall(S.pets[0]));
    await eq(() => S.stock.木头, 8);
    await reset("A02");
    await click("互动");
    await click("打开驮包");
    await text(/木头 ×4/, "#overlay");
    await click("放入食物", "#overlay");
    await eq(() => [S.pets[0].pack.食物, S.pets[0].cargo], [1, 4]);
    await reset("A02");
    for (let i = 0; i < 3; i++) {
      await click("体验第 1 天");
      await eq(() => [S.level, followCap(), followers().length], [1, 1, 1]);
      await click("派工", ".brass");
      await click("跟着拾荒");
      await eq(() => S.pets[0].scavenging, true);
      await click("返回营地场景");
      await eq(() => [S.level, followCap(), followers().length], [3, 2, 2]);
    }
    await t.evaluate(() => {
      S.pets[0].combat = true;
      S.pets[0].scavenging = false;
      scavenge(S.pets[0]);
    });
    await eq(() => S.pets[0].scavenging, false);
    console.log(
      "PASS ball bag: direct food/gear/rebind, atomic unload, independent pack, cooldowns, repeated day-one scenes preserve followCap",
    );

    await reset("A03");
    await eq(
      () => document.querySelectorAll(".compact-log .log-entry").length,
      0,
    );
    await click("主人攻击一次");
    await click("主人攻击一次");
    await click("主人攻击一次");
    await text(/主宠配合补刀/);
    await click("Boss AoE 前摇");
    await eq(() => followers().every((p) => p.combat), true);
    await click("全员紧急撤回");
    await eq(
      () => followers().every((p) => !p.combat && p.cooldown > Date.now()),
      true,
    );
    await eq(
      () => document.querySelectorAll(".compact-log .log-entry").length,
      1,
    );
    await click("铃铛");
    await eq(
      () => [S.quiet, visibleEvents().every((e) => e.urgent)],
      [1, true],
    );
    await click("铃铛");
    await eq(
      () => [
        S.quiet,
        document.querySelectorAll(".compact-log .log-entry").length,
      ],
      [2, 0],
    );
    await click("铃铛");
    await t.locator(".formation button").first().click();
    await eq(() => S.pets[2].mute, true);
    await t.evaluate(() => {
      S.pets[2].mute = false;
      for (let i = 0; i < 40; i++) bubble("事件 " + i);
      render();
    });
    await eq(
      () => [
        S.events.length,
        document.querySelectorAll(".compact-log .log-entry").length,
      ],
      [30, 1],
    );
    await click("伙伴动态");
    assert.equal(await t.locator("dialog .log-entry").count(), 5);
    await click("较早", "#overlay");
    await text(/事件 34/, "#overlay");
    assertions++;
    await esc();
    await reset();
    await t.keyboard.press("v");
    await t.waitForTimeout(1100);
    await eq(() => v.id, "B01");
    await t.keyboard.down("v");
    await t.waitForTimeout(300);
    await t.keyboard.up("v");
    await eq(() => v.id, "A03");
    await click("自定义 V 键");
    await t.fill("#key-input", "q");
    await click("保存按键", "#overlay");
    await eq(() => S.hotkey, "q");
    await reset();
    await t.keyboard.press("/");
    await t.fill("#query", "v");
    await t.keyboard.down("v");
    await t.waitForTimeout(1100);
    await t.keyboard.up("v");
    await eq(() => [v.id, dlg.open], ["B01", true]);
    await esc();
    await t.evaluate(() => {
      S.member = true;
      go("A03");
    });
    await eq(() => document.querySelectorAll(".log-entry").length, 0);
    console.log(
      "PASS combat: four directions, 0.18-second configurable key, no input interception, AoE withdrawal, three/30 logs and personal mute",
    );

    await reset("B02");
    await click("确认建造");
    await eq(() => S.stock.木板, 20);
    await click("移至安全位");
    await click("确认建造");
    await eq(
      () => [S.stock.木板, S.stock.牛毛, S.buildings],
      [16, 16, ["改善宠物窝"]],
    );
    await click("已建造");
    await eq(() => S.stock.木板, 16);
    await eq(
      () =>
        [...document.querySelectorAll(".ground path")].map((x) =>
          x.getAttribute("class"),
        ),
      ["good-line", "hint-line", "bad-line"],
    );
    await t.getByRole("tab", { name: "营地升级" }).click();
    await click("经营升至 Lv.4");
    await eq(() => [S.level, S.stock.木板, S.stock.紫宝石], [3, 16, 3]);
    await t.getByRole("tab", { name: "住宿与权限" }).click();
    await click("宿敌一键换窝");
    await click("昼夜轮休");
    await click("切换为成员");
    await eq(() => [S.swapped, S.nightShift, S.member], [true, true, true]);
    await t.getByRole("tab", { name: "相性建造", exact: true }).click();
    await eq(
      () =>
        [...document.querySelectorAll("#screen button[aria-disabled]")].some(
          (b) => b.title.includes("主人"),
        ),
      true,
    );
    await t.evaluate(() => {
      upgrade(3, "经营");
      S.member = false;
      S.level = 1;
      S.technology.alchemy = false;
      upgrade(1, "基础建设");
    });
    await eq(() => [S.level, S.stock.木板], [1, 16]);
    await t.evaluate(() => {
      S.technology.alchemy = true;
      upgrade(1, "基础建设");
      upgrade(1, "基础建设");
      upgrade(2, "经营");
      upgrade(2, "讨伐");
    });
    await eq(() => [S.level, S.stock.木板, S.stock.齿轮], [2, 10, 8]);
    await t.evaluate(() => {
      S.industryProof.harvestStored = true;
      S.bosses.熊獾 = 1;
      upgrade(2, "经营");
      S.technology.magic = true;
      S.bosses.大霜鲨 = 1;
      upgrade(3, "讨伐 · 大霜鲨");
    });
    await eq(() => [S.level, S.stock.木板, S.stock.齿轮, S.stock.紫宝石], [3, 2, 8, 3]);
    await t.evaluate(() => {
      S.bosses.蜂王 = 1;
      S.member = true;
      upgrade(3, "讨伐 · 蜂王");
    });
    await eq(() => [S.level, S.stock.蜂王浆], [3, 3]);
    await t.evaluate(() => {
      S.member = false;
      upgrade(3, "讨伐 · 蜂王");
      S.bosses.天体英雄 = 1;
      S.stock.纯粹恐惧 = 3;
      upgrade(4, "讨伐 · 天体英雄");
    });
    await eq(() => [S.level, S.stock.蜂王浆, S.stock.紫宝石], [4, 2, 1]);
    await t.evaluate(() => {
      S.stock.纯粹辉煌 = 3;
      upgrade(4, "讨伐 · 天体英雄");
    });
    await eq(() => [S.level, caps[S.level - 1], followCap(), S.stock.纯粹恐惧, S.stock.纯粹辉煌], [5, 20, 3, 3, 0]);
    console.log(
      "PASS construction: affinity, relocation, level-specific costs and proof, route choice, permissions and housing",
    );

    await reset("C01");
    await eq(() => document.querySelectorAll(".skill-card").length, 3);
    await eq(
      () =>
        [...document.querySelectorAll(".vitals .meter i")].map(
          (el) => getComputedStyle(el).backgroundColor,
        ),
      ["rgb(212, 85, 74)", "rgb(217, 155, 60)", "rgb(87, 177, 168)"],
    );
    await t.locator('[data-focus="skill-0-1"]').click();
    await t.locator('[data-focus="preview-顺手归拢"]').click();
    await eq(() => [S.books.顺手归拢, S.pets[0].skills[1], dlg.open], [1, "连斧破木", true]);
    await t.locator('[data-focus="replace-顺手归拢"]').click();
    await eq(
      () => [
        S.pets[0].learned.includes("顺手归拢"),
        S.books.顺手归拢,
        v.id,
        dlg.open,
      ],
      [true, 0, "C01", false],
    );
    await t.locator('[data-focus="skill-0-1"]').click();
    await t.locator('[data-focus="replace-连斧破木"]').click();
    await eq(() => [S.books.顺手归拢, S.pets[0].skills[1]], [0, "连斧破木"]);
    await t.locator('[data-focus="skill-0-1"]').click();
    await t.locator('[data-focus="replace-顺手归拢"]').click();
    await eq(() => S.pets[0].skills, ["干劲号子", "顺手归拢", "顺手补种"]);
    await t
      .locator(".gear-options button")
      .filter({ hasText: "大号驮包" })
      .click();
    await eq(
      () => [S.pets[0].gear, v.id, dlg.open],
      ["大号驮包", "C01", false],
    );
    await t.getByRole("tab", { name: "进化与特性", exact: true }).click();
    await t.keyboard.press("ArrowRight");
    await eq(() => [v.pet, v.sub], [1, 1]);
    await click("不变之石");
    await eq(
      () => [S.pets[1].stone, S.pets[1].level, S.pets[1].skills.length],
      [true, 14, 3],
    );
    await t.evaluate(() => {
      S.pets[1].evolved = false;
      S.pets[1].form = "";
      S.pets[1].bond = 74;
      v.route = 1;
      render();
      evolve(S.pets[1], 1);
    });
    await eq(() => S.pets[1].job, "运输");
    await t.evaluate(() => {
      S.pets[1].bond = 75;
      evolve(S.pets[1], 1);
      render();
    });
    await eq(() => [S.pets[1].job, S.pets[1].form], ["守护", "铁角护卫"]);
    await reset("C01", { pet: 4, sub: 1 });
    await eq(() => slots(S.pets[4]), 2);
    await t.evaluate(() => {
      S.pets[4].level = 12;
      S.pets[4].evolved = false;
      render();
    });
    await click("立即进化！");
    await eq(() => [S.pets[4].evolved, S.stock.红宝石, dlg.open], [false, 3, true]);
    await click("确认进化", "dialog");
    await eq(
      () => [
        S.pets[4].evolved,
        S.stock.红宝石,
        S.pets[4].form,
        slots(S.pets[4]),
      ],
      [true, 2, "灶火大厨", 3],
    );
    await reset("C01", { pet: 0, sub: 1 });
    await t.evaluate(() => {
      v.route = 1;
      evolve(S.pets[0], 1);
    });
    await eq(() => S.pets[0].form, "林场领班");
    await t.evaluate(() => {
      S.moon = true;
      evolve(S.pets[0], 1);
    });
    await eq(() => S.pets[0].form, "林场领班");
    await t.evaluate(() => {
      S.pets[0].evolved = false;
      S.pets[0].form = "";
      S.bosses.天体英雄 = 1;
      evolve(S.pets[0], 1);
    });
    await eq(
      () => [S.pets[0].form, S.pets[0].element, S.stock.月岩],
      ["月光狂猪", "草", 2],
    );
    await reset("C01", { pet: 0, sub: 2 });
    await click("绑定师徒");
    await click("暂停带徒");
    await t.evaluate(() => demonstrate());
    await eq(() => S.lesson.count, 0);
    await click("继续带徒");
    for (let i = 0; i < 3; i++) await click("安全示范一次");
    await eq(
      () => [S.lesson.done, S.pets[6].learned.includes("顺手补种")],
      [true, true],
    );
    await click("解除关系");
    await eq(() => S.lesson, null);
    await t.evaluate(() => {
      learnSkill(S.pets[0], "顺手归拢");
      render();
    });
    await click("课题 · 顺手归拢");
    await click("绑定师徒");
    for (let i = 0; i < 3; i++) await click("安全示范一次");
    await eq(
      () => [S.lesson.done, S.pets[6].learned.includes("顺手归拢")],
      [true, true],
    );
    await reset("C01", { sub: 2 });
    await t.evaluate(() => {
      S.level = 4;
      render();
    });
    await click("共享师傅：");
    await click("老松 · 队友");
    await click("绑定师徒");
    await eq(() => S.lesson.master, 9);
    await reset("C01", { pet: 10 });
    await click("办理复活");
    await click("演示：快进恢复");
    await click("领回复活伙伴");
    await eq(
      () => [
        S.pets[10].hp,
        S.pets[10].place,
        S.pets[10].level,
        S.pets[10].traits,
      ],
      [125, "球内", 3, ["顺手拾遗"]],
    );
    await t.evaluate(() => {
      const p = S.pets[6];
      p.dayXP = 119;
      gainXP(p, 30);
      gainXP(p, 30);
    });
    await eq(() => S.pets[6].dayXP, 120);
    await reset("C01");
    await t.getByRole("tab", { name: "工作", exact: true }).click();
    await eq(
      () => document.querySelectorAll(".roster-list > button").length,
      4,
    );
    await t.getByRole("tab", { name: "倒下", exact: true }).click();
    await eq(() => [v.pet, S.pets[v.pet].hp], [10, 0]);
    await eq(
      () => document.querySelectorAll(".roster-list > button").length,
      1,
    );
    console.log(
      "PASS companion card: three colored vitals, 3 skills/1 gear, same-page learning/replacement, evolution conditions, stone, comparison, teaching and revival",
    );

    await reset("D01");
    await click("继续上次工作");
    await click("模拟采集入箱");
    await eq(() => [S.boxes[3].qty, S.relay, S.received], [12, 12, 48]);
    await click("搬运交接");
    await eq(() => [S.boxes[0].qty, S.relay, S.received], [74, 0, 60]);
    await click("搬运交接");
    await eq(() => S.received, 60);
    await reset("D01");
    await t.evaluate(() => {
      S.boxes[0].qty = 95;
      collect(S.routes[0]);
      handoff(S.routes[0]);
    });
    await eq(
      () => [S.boxes[0].qty, S.boxes[3].qty, S.relay, S.received],
      [100, 7, 7, 53],
    );
    await reset("D01");
    await t.evaluate(() => {
      S.boxes[0].allow = false;
      continueOrder();
    });
    await eq(() => [v.step, S.pets[0].revision], [3, 0]);
    await reset("D02");
    await t.evaluate(() => {
      S.boxes[0].reserved = 5;
      S.relay = 999;
    });
    await eq(() => supplyDays(S.boxes[0]), 37 / 8);
    await t.evaluate(() => {
      S.boxes[0].allow = false;
    });
    await eq(() => supplyDays(S.boxes[0]), 0);
    await reset("D02");
    await click("箱子改名");
    await t.fill("#edit-name", "北林总仓");
    await click("保存名称", "#overlay");
    await text(/北林总仓/);
    await click("调整保留底线与上限");
    await t.fill("#box-min", "25");
    await t.fill("#box-max", "120");
    await click("保存仓储设置", "#overlay");
    await eq(() => [S.boxes[0].min, S.boxes[0].max], [25, 120]);
    await click("过冬预设");
    await click("确认启用预设", "#overlay");
    await eq(() => [S.preset, S.boxes[0].qty], ["过冬", 62]);
    await click("浣猫样品清单");
    await click("浆果", "#overlay");
    await eq(() => S.boxes[0].samples.includes("浆果"), true);
    await t.evaluate(() => {
      S.noSamples = true;
      render();
    });
    await text(/样本不足/);
    console.log(
      "PASS logistics: four steps, reuse, true handoff/partial delivery, original box rename/limits/samples, authorized-stock forecasts and preset confirmation",
    );

    await reset("D01");
    await t.evaluate(() => simulateOffscreen(1));
    await eq(
      () => [
        S.away.total,
        S.away.ticks,
        S.away.rations,
        S.away.seeds,
        S.boxes[0].qty,
        S.boxes[2].qty,
      ],
      [36, 2, 2, 4, 62, 14],
    );
    await t.evaluate(() => {
      simulateOffscreen(5);
      returnToCamp();
      returnToCamp();
    });
    await eq(
      () => [S.boxes[0].qty, S.boxes[2].qty, S.boxes[4].qty, S.received],
      [98, 12, 16, 84],
    );
    const boundaryCases = [
      [
        "receiver full",
        () => {
          S.boxes[0].qty = 100;
        },
        0,
      ],
      [
        "receiver reserved",
        () => {
          S.boxes[0].qty = 95;
          S.boxes[0].reserved = 3;
        },
        2,
      ],
      [
        "relay min/max",
        () => {
          S.boxes[3].min = 39;
        },
        1,
      ],
      [
        "relay occupied",
        () => {
          S.boxes[3].qty = 39;
        },
        1,
      ],
      [
        "receiver permission",
        () => {
          S.boxes[0].allow = false;
        },
        0,
      ],
      [
        "relay permission",
        () => {
          S.boxes[3].allow = false;
        },
        0,
      ],
      [
        "collector down",
        () => {
          S.pets[0].hp = 0;
        },
        0,
      ],
      [
        "collector off duty",
        () => {
          S.pets[0].working = false;
        },
        0,
      ],
      [
        "collector combat",
        () => {
          S.pets[0].combat = true;
        },
        0,
      ],
      [
        "hauler down",
        () => {
          S.pets[1].hp = 0;
        },
        0,
      ],
      [
        "hauler off duty",
        () => {
          S.pets[1].working = false;
        },
        0,
      ],
      [
        "hauler combat",
        () => {
          S.pets[1].combat = true;
        },
        0,
      ],
      [
        "hauler wrong role",
        () => {
          S.pets[1].job = "守护";
        },
        0,
      ],
      [
        "unverified route",
        () => {
          S.routes[0].verified = false;
        },
        0,
      ],
      [
        "food floor",
        () => {
          S.boxes[2].qty = S.boxes[2].min;
        },
        0,
      ],
      [
        "food denied",
        () => {
          S.boxes[2].take = false;
        },
        0,
      ],
      [
        "seed floor",
        () => {
          S.boxes[4].qty = S.boxes[4].min;
        },
        0,
      ],
      [
        "seed denied",
        () => {
          S.boxes[4].allow = false;
        },
        0,
      ],
      [
        "no mature trees",
        () => {
          S.routes[0].remaining = 0;
        },
        0,
      ],
      [
        "tool exhausted",
        () => {
          S.routes[0].tool = 0;
        },
        0,
      ],
      [
        "partial trees",
        () => {
          S.routes[0].remaining = 7;
        },
        7,
      ],
      [
        "in transit",
        () => {
          S.relay = 2;
        },
        0,
      ],
    ];
    for (const [name, mutation, expected] of boundaryCases) {
      await reset();
      await t.evaluate(mutation);
      const floors = await t.evaluate(() =>
        S.boxes.map((b) => Math.min(b.min, b.qty)),
      );
      await t.evaluate(() => simulateOffscreen(1));
      await eq(() => S.away.total, expected, name);
      await t.evaluate(() => returnToCamp());
      assert.ok(
        await t.evaluate(
          (floors) =>
            S.boxes.every(
              (b, i) => b.qty >= floors[i] && b.qty + b.reserved <= b.max,
            ),
          floors,
        ),
        name + " conserves limits",
      );
      assertions++;
    }
    const mutations = [
      () => {
        S.pets[1].working = false;
      },
      () => {
        S.pets[0].hp = 0;
      },
      () => {
        S.pets[1].combat = true;
      },
      () => {
        S.boxes[0].allow = false;
      },
      () => {
        S.boxes[0].max = 80;
      },
      () => {
        S.routes[0].id++;
      },
      () => {
        S.boxes[2].qty--;
      },
      () => {
        S.boxes[4].min++;
      },
      () => {
        S.member = true;
      },
    ];
    for (const mutation of mutations) {
      await reset();
      await t.evaluate(() => simulateOffscreen(1));
      await t.evaluate(mutation);
      const before = await t.evaluate(() =>
        JSON.stringify([S.boxes, S.routes, S.received]),
      );
      await t.evaluate(() => returnToCamp());
      await eq(() => JSON.stringify([S.boxes, S.routes, S.received]), before);
      await eq(() => S.offscreenInvalid, true);
    }
    await reset();
    await t.evaluate(() => {
      S.boxes[0].max = 200;
      S.boxes[0].qty = 0;
      S.boxes[0].min = 0;
      S.pets[6].working = true;
      S.routes.push({ ...structuredClone(S.routes[0]), id: 2, pet: 6 });
      simulateOffscreen(1);
    });
    await eq(
      () => [S.away.total, S.away.rations, S.away.boxes[2].qty],
      [72, 3, 11],
      "shared hauler is fed once per half-day",
    );
    await reset();
    await t.evaluate(() => {
      S.routes[0].history = [];
      simulateOffscreen(1);
    });
    await eq(() => S.away.total, 20, "no-sample conservative base");
    await reset();
    await t.evaluate(() => {
      simulateOffscreen(1);
      S.boxes[0].allow = false;
      render();
      S.boxes[0].allow = true;
      render();
      returnToCamp();
    });
    await eq(
      () => [S.offscreenInvalid, S.boxes[0].qty, S.boxes[2].qty, S.received],
      [true, 62, 14, 48],
      "a reverted mid-away edit still invalidates the old draft",
    );
    console.log(
      `PASS EntitySleep: atomic half-day x0.85; ${boundaryCases.length} resource/duty boundaries; ${mutations.length} stale-commit cases; deduplicated shared-hauler rations; no-sample x0.7`,
    );

    await reset("E02");
    await click("双人联姻：");
    await click("开始孵化");
    await eq(() => S.egg, null);
    await click("队友确认授权");
    await click("彩虹宝石必出");
    await click("开始孵化");
    await eq(
      () => [
        S.egg.type,
        S.egg.traits.length,
        S.stock.蜂王浆,
        S.stock.彩虹宝石,
        S.stock.空球,
      ],
      ["冰火变种猎犬", 2, 2, 0, 11],
    );
    const egg = await t.evaluate(() => JSON.stringify(S.egg));
    await t.evaluate(() => startHatch());
    await eq(() => JSON.stringify(S.egg), egg);
    await click("取出亲代");
    await eq(() => S.parentOut, false);
    await click("演示：快进孵化");
    await click("领取幼崽");
    await eq(() => {
      const p = S.pets.at(-1);
      return [
        p.level,
        p.baby,
        p.bond,
        p.gear,
        p.traits.length,
        p.skills.length,
        S.egg,
      ];
    }, [1, true, 25, "", 2, 1, null]);
    await t.evaluate(() => claimHatch());
    await eq(() => S.pets.length, 13);
    await reset("E02");
    await t.evaluate(() => {
      S.pity = 9;
      v.rainbow = true;
      startHatch();
    });
    await eq(
      () => [S.egg.type, S.stock.彩虹宝石, S.pity],
      ["冰火变种猎犬", 1, 0],
    );
    await reset("E02");
    await click("普通 · 蜂蜜");
    await click("开始孵化");
    await eq(
      () => [S.egg.traits.length, S.stock.蜂蜜, S.stock.蜂王浆],
      [1, 27, 3],
    );
    await reset("E02", { sub: 1 });
    for (const e of ["火", "冰", "雷", "草", "岩", "暗"]) {
      await t.evaluate((e) => {
        v.element = e;
        render();
      }, e);
      await eq(
        () =>
          [
            ...document.querySelectorAll(".collection-grid article .element"),
          ].every((b) => b.textContent === v.element),
        true,
      );
    }
    for (let level = 1; level <= 5; level++) {
      await reset("E02", { sub: 1 });
      await t.evaluate((level) => {
        S.level = level;
        switchTeam();
      }, level);
      await eq(() => followers().length, [1, 1, 2, 3, 3][level - 1]);
    }
    await reset("E02", { sub: 2 });
    await click("冶炼地脉精华");
    await eq(
      () => [S.stock.噩梦燃料, S.stock.活木, S.stock.木炭, S.stock.地脉精华],
      [18, 7, 20, 2],
    );
    await click("精华维护 +30");
    await eq(
      () => [S.durability, S.stock.地脉精华, S.stock.四季核心, S.stock.紫宝石],
      [100, 1, 4, 3],
    );
    await click("自动维护：");
    for (let i = 0; i < 3; i++) await click("模拟 3 天再生");
    await eq(
      () => [S.durability, S.stock.地脉精华, S.stock.四季核心, S.stock.紫宝石],
      [100, 0, 4, 3],
    );
    console.log(
      "PASS facilities: ordinary/advanced locked hatch, inheritance, marriage authorization, 10th pity/gem preservation, six-element filters, all followCaps and core-safe mine maintenance",
    );

    await reset("F01");
    await t.evaluate(() => {
      S.seen = [];
      render();
    });
    await text(/还没有新的访客/);
    await t.evaluate(() => meetWish(true));
    await eq(() => S.wish, false);
    await reset("F01");
    await click("招牌料理 ×1");
    await click("同类伙伴打招呼");
    await eq(() => [S.wish, S.stock.招牌料理], [true, 1]);
    await reset("F01");
    await click("同类伙伴打招呼");
    await click("和平收留");
    await eq(
      () => [
        S.recruited,
        S.sanity,
        S.stock.空球,
        S.pets.at(-1).bond,
        S.pets.at(-1).level,
      ],
      [true, 100, 11, 25, 1],
    );
    await t.evaluate(() => recruit());
    await eq(() => [S.pets.length, S.stock.空球, S.stock.招牌料理], [13, 11, 2]);
    await reset("F01", { sub: 1 });
    await click("打包料理箱");
    await eq(() => [S.boxes[1].qty, S.tributeCrates], [5, []]);
    await t.evaluate(() => {
      S.boxes[0].reserved = 3;
      packTribute("林木箱");
      S.boxes[6].take = false;
      packTribute("蜂蜜矿石箱");
    });
    await eq(() => [S.boxes[0].qty, S.boxes[5].qty, S.boxes[6].qty, S.tributeCrates], [62, 30, 65, []]);
    await t.evaluate(() => {
      S.boxes[0].reserved = 2;
      S.boxes[6].take = true;
      S.boxes[1].qty = 11;
      S.level = 1;
      packTribute("林木箱");
      S.level = 2;
      S.member = true;
      packTribute("料理箱");
      S.member = false;
      render();
    });
    await eq(() => S.tributeCrates, []);
    for (const name of ["林木箱", "料理箱", "蜂蜜矿石箱"]) await click("打包" + name);
    await click("打包蜂蜜矿石箱");
    await eq(() => [S.boxes[0].qty, S.boxes[1].qty, S.boxes[5].qty, S.boxes[6].qty,
      S.tributeCrates, S.books, S.stock.诱饵球],
      [22, 1, 20, 45, ["林木箱", "料理箱", "蜂蜜矿石箱"], { 顺手归拢: 1 }, 4]);
    await t.getByRole("tab", { name: "四阶Boss讨伐录" }).click();
    await text(/暗影终局/);
    await text(/月亮终局/);
    await eq(() => [document.querySelectorAll(".boss-locks").length, S.bosses], [4, {}]);
    console.log(
      "PASS events: sighting and wish gates, peaceful recruitment, surplus-only tribute packing, read-only boss tiers",
    );

    assert.deepEqual(faults, [], "page errors");
    assert.deepEqual(failed, [], "failed requests");
    console.log(
      `PASS ${assertions} assertions; 10 views; 0 page errors; 0 failed requests`,
    );
    if (screenshots.length) console.log("PASS screenshots (8):\n" + screenshots.join("\n"));
  } finally {
    await browser.close();
  }
}
run().catch((e) => {
  console.error(e);
  process.exitCode = 1;
});
