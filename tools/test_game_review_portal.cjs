#!/usr/bin/env node
"use strict";
// Static-portal browser checks only; never starts the game or records game audio.
const assert = require("node:assert/strict");
const { chromium } = require("playwright-core");
const base = (process.argv[2] || "http://127.0.0.1:18791/game-review/").replace(/\/?$/, "/");

async function main() {
  const browser = await chromium.launch({
    executablePath: process.env.CHROME || "/usr/bin/google-chrome",
    headless: true, args: ["--no-sandbox", "--mute-audio"],
  });
  const failures = [];
  try {
    const page = await browser.newPage({ viewport: { width: 1440, height: 1000 } });
    page.on("pageerror", error => failures.push(error.message));
    page.on("response", response => { if (response.status() >= 400) failures.push(`${response.status()} ${response.url()}`); });
    const paths = ["index.html", "animations.html", "camp.html", "ui.html", "art.html", "art/pets.html",
      "art/pet/pigman.html", "art/pet/rook.html", "art/pet/firehound_hearth_chef.html", "art/buildings.html",
      "art/building/furnace.html", "art/fx.html", "art/misc.html"];
    for (const path of paths) {
      const response = await page.goto(base + path);
      assert.equal(response.status(), 200, path);
      const nav = await page.locator(".primary a").evaluateAll(items => items.map(a => a.textContent));
      assert.deepEqual(nav, ["总览", "猪人", "皮弗娄牛", "实机动画", "营地建筑", "界面与 HUD", "原画详情"], path);
      assert.equal(await page.locator(".primary [aria-current=page]").count(), 1, path);
      if (path !== "index.html") {
        assert(await page.locator(".breadcrumbs").isVisible(), path);
        assert(await page.locator(".return-bar .back").isVisible(), path);
      }
      assert(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth), `desktop overflow: ${path}`);
      const videos = await page.locator("video").evaluateAll(items => items.every(video => video.muted && video.loop && video.controls));
      assert(videos, `unmuted or uncontrolled video: ${path}`);
    }
    await page.goto(base + "art/pets.html");
    for (const [filter, count] of [["base", 27], ["flagship", 5], ["other", 63], ["all", 95]]) {
      await page.locator(`[data-pet-filter="${filter}"]`).click();
      assert.equal(await page.locator("[data-pet-tags]:visible").count(), count, filter);
    }
    await page.locator('[data-pet-filter="signature"]').click();
    assert.equal(await page.locator('[data-pet-tags]:visible').count(), 5);
    assert.equal(await page.locator('[data-pet-tags]:visible a[href^="pet/pigman"]').count(), 0);
    await page.locator('[data-pet-filter="other"]').click();
    await page.locator("[data-pet-tags]:visible [data-lightbox]").first().click();
    assert(await page.locator("#lightbox").isVisible());
    await page.keyboard.press("Escape");
    assert.equal(await page.locator("#lightbox").isVisible(), false);

    await page.goto(base + "art/pet/pigman.html");
    const original = page.locator("#master [data-lightbox]").first();
    const originalURL = await original.getAttribute("href");
    await original.click();
    await page.waitForFunction(() => {
      const image = document.getElementById("lightbox-image");
      return image.complete && image.naturalWidth > 0;
    });
    assert(await page.locator("#lightbox-download").getAttribute("href").then(value => value.endsWith("pigman_base.png")));
    assert((await page.locator("#lightbox-meta").innerText()).includes("512 × 512"));
    const file = page.waitForEvent("download");
    await page.locator("#lightbox-download").click();
    assert.equal((await file).suggestedFilename(), "pigman_base.png");
    const before = await page.locator("#lightbox-image").getAttribute("src");
    await page.keyboard.press("ArrowRight");
    assert.notEqual(await page.locator("#lightbox-image").getAttribute("src"), before);
    await page.keyboard.press("ArrowLeft");
    assert.equal(await page.locator("#lightbox-image").getAttribute("src"), before);
    await page.locator("#lightbox-zoom").click();
    assert.equal(await page.locator("#lightbox-zoom").getAttribute("aria-pressed"), "true");
    const zoomSize = await page.locator("#lightbox-image").evaluate(image => ({ shown: image.getBoundingClientRect().width, original: image.naturalWidth }));
    assert.equal(zoomSize.shown, zoomSize.original);
    await page.keyboard.press("Escape");
    assert.equal(await page.locator("#lightbox").isVisible(), false);
    assert.equal(await page.locator(":focus").getAttribute("href"), originalURL);
    const previous = await page.locator(".return-bar a").filter({ hasText: "上一位" }).getAttribute("href");
    assert(previous.endsWith(".html"));
    await page.goto(base + "camp.html");
    assert.equal(await page.locator("#buildings .card").count(), 16);
    await page.locator('#buildings a[href="art/building/furnace.html"]').click();
    assert((await page.locator("h1").innerText()).includes("熔炉"));
    assert.equal(await page.locator(".large-art").count(), 2);

    for (const [path, selector] of [["index.html", "video"], ["animations.html", 'video[src*="pigman_fx-"]']]) {
      await page.goto(base + path);
      const video = page.locator(selector).first();
      await video.evaluate(item => item.play());
      await page.waitForFunction(selector => {
        const video = document.querySelector(selector);
        return video.currentTime > 0.15 && video.readyState >= 2 && video.muted;
      }, selector);
      await video.evaluate(item => item.pause());
    }

    for (const width of [360, 768]) {
      await page.setViewportSize({ width, height: 800 });
      for (const path of paths) {
        await page.goto(base + path);
        assert(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth), `overflow at ${width}: ${path}`);
      }
      await page.goto(base + "art/pet/pigman.html");
      await page.locator("#contract [data-lightbox]").first().click();
      await page.waitForFunction(() => document.getElementById("lightbox-image").complete);
      const fitted = await page.locator("#lightbox-image").evaluate(image => {
        const bounds = image.getBoundingClientRect();
        const stage = image.parentElement.getBoundingClientRect();
        return bounds.width <= stage.width && bounds.height <= stage.height;
      });
      assert(fitted, `lightbox fit at ${width}`);
      await page.locator("#lightbox-zoom").click();
      const fullSize = await page.locator("#lightbox-image").evaluate(image => image.getBoundingClientRect().width === image.naturalWidth);
      assert(fullSize, `1:1 original at ${width}`);
      await page.keyboard.press("Escape");
    }
    await page.setViewportSize({ width: 1440, height: 1100 });
    await page.goto(base);
    await page.emulateMedia({ reducedMotion: "reduce" });
    await page.screenshot({ path: "/tmp/palcraft-game-review-desktop.png", fullPage: true });
    await page.setViewportSize({ width: 360, height: 800 });
    await page.goto(base + "art/pet/pigman.html");
    await page.locator("img[loading=lazy]").evaluateAll(items => items.forEach(image => { image.loading = "eager"; }));
    await page.waitForFunction(() => [...document.images].filter(image => image.id !== "lightbox-image").every(image => image.complete && image.naturalWidth));
    await page.screenshot({ path: "/tmp/palcraft-game-review-mobile.png", fullPage: true });
    assert.deepEqual(failures, []);
    console.log(JSON.stringify({ browser: "passed", pages: paths.length, widths: [1440, 768, 360],
      checks: ["hierarchy", "filters", "lightbox", "keyboard", "1:1", "PNG download", "building details", "muted playback", "layout", "no page/request errors"] }));
  } finally {
    await browser.close();
  }
}
main().catch(error => { console.error(error); process.exitCode = 1; });
