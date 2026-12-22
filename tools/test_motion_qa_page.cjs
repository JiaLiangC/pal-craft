#!/usr/bin/env node
"use strict";

// NODE_PATH=/tmp/pcmock-browser/node_modules CHROME=/usr/bin/google-chrome \
//   node tools/test_motion_qa_page.cjs [--smoke] /path/to/game-review/motion-qa.html
const assert = require("node:assert/strict");
const { existsSync } = require("node:fs");
const { pathToFileURL } = require("node:url");
const { chromium } = require("playwright-core");

function checkPage(smoke) {
  const $ = id => document.getElementById(id);
  const click = id => $(id).click();
  const src = () => $("sheet").getAttribute("src");
  const pressed = id => $(id).getAttribute("aria-pressed") === "true";
  const check = (value,message) => { if (!value) throw Error(message); };
  const buttons = id => [...$(id).querySelectorAll("button")];
  const first = boards.find(row => row.key === "pet_pigman_foreman" &&
    row.view === "side" && row.action === "chop") || boards.find(row => row.action === "chop") || boards[0];

  function selected(row) {
    const context = [row.key,row.view,row.action].join("/");
    check($("appearance").value === row.key, "Wrong actor: "+context);
    check(buttons("views").find(b => pressedButton(b))?.dataset.view === row.view, "Wrong view: "+context);
    check(buttons("actions").find(b => b.getAttribute("aria-current")==="true")?.dataset.action === row.action,
      "Wrong action: "+context);
    check($("subject").textContent.includes(row.label), "Missing appearance name");
    check($("frames").textContent === row.frames.map(i => "F"+String(i).padStart(2,"0")).join(" "),
      "Wrong frame numbers: "+context);
    check($("b-errors").textContent === String(row.errors) &&
      $("b-score").textContent === row.score.toFixed(3), "After metrics: "+context);
    if (row.previous_errors !== undefined) {
      check(!$("before").hidden && $("a-errors").textContent === String(row.previous_errors) &&
        $("a-score").textContent === row.previous_score.toFixed(3), "Before metrics: "+context);
    } else check($("before").hidden, "Fabricated baseline: "+context);
  }
  function pressedButton(button) {
    return button.getAttribute("aria-pressed") === "true";
  }

  const nav = [...document.querySelectorAll("nav a")].map(a => a.getAttribute("href"));
  check(nav.length === 2 && nav.includes("./") && nav.includes("animations.html#lineups"),"Invalid gallery links");
  check(document.images.length === 1 && window.initialSources.length === 1 &&
    window.initialSources[0] === first.thumb && src() === first.thumb, "Initial view must request only the active thumbnail");
  check(document.documentElement.scrollWidth <= innerWidth,"Overflow outside scrollable viewer");
  selected(first);
  click("clean");
  check(pressed("clean") && $("legend").hidden && src() === first.clean,"Clean switch");
  click("heat");
  check(pressed("heat") && !$("legend").hidden && src() === first.thumb,"Heat preview");
  click("hd");
  check(src() === first.heat && $("original").getAttribute("href") === first.heat,"Wrong full-size heat asset");

  const viewer = $("viewer");
  click("fit");
  check(viewer.scrollWidth <= viewer.clientWidth+1,"Fit did not fit");
  click("plus");
  check(viewer.scrollWidth > viewer.clientWidth && $("scale").textContent === "150%","Zoom-in failed");
  click("minus");
  check($("scale").textContent === "100%","Zoom-out failed");
  if (first.previous_errors !== undefined) {
    click("after");
    check(viewer.scrollLeft > 0,"Cannot pan to the right-hand result");
    const x = viewer.scrollLeft;
    click("clean");
    check(Math.abs(viewer.scrollLeft-x)<2,"Switching the heat layer lost the scroll position");
    click("before");
    check(viewer.scrollLeft === 0,"Cannot return to baseline");
    click("heat");
  }
  click("fit");
  if (!$("next").disabled) {
    click("next");
    check(src() !== first.heat && !$("hd").hidden,"New action did not start in preview mode");
    click("prev");
    selected(first);
  }
  if (!smoke) {
    for (const row of boards) {
      if ($("appearance").value !== row.key) {
        $("appearance").value = row.key;
        $("appearance").dispatchEvent(new Event("change"));
      }
      buttons("views").find(b => b.dataset.view === row.view).click();
      buttons("actions").find(b => b.dataset.action === row.action).click();
      selected(row);
      check(src() === row.thumb,"Unexpected full-resolution load");
      click("clean");
      check(src() === row.clean, "Incorrect clean board");
      click("heat");
    }
  }
  return { rows:boards.length, keys:new Set(boards.map(r => r.key)).size,
    views:new Set(boards.map(r => r.view)).size,
    files:[...new Set(boards.flatMap(r => [r.thumb,r.heat,r.clean]))] };
}

async function run() {
  const args = process.argv.slice(2);
  const smoke = args.includes("--smoke");
  const paths = args.filter(s => s !== "--smoke");
  if (paths.length !== 1) throw Error("Usage: node tools/test_motion_qa_page.cjs [--smoke] <file or URL>");
  const url = /^(file|https?):\/\//i.test(paths[0]) ? new URL(paths[0]) : pathToFileURL(paths[0]);
  url.hash = "";
  const browser = await chromium.launch({
    executablePath:process.env.CHROME || "/usr/bin/google-chrome",headless:true,
    args:["--disable-background-networking","--mute-audio","--blink-settings=imagesEnabled=false"]
  });
  try {
    for (const width of [1440,360]) {
      const page = await browser.newPage({viewport:{width,height:860},serviceWorkers:"block",acceptDownloads:false});
      page.setDefaultTimeout(5000);
      const issues = [];
      page.on("pageerror",e => issues.push(e.message));
      // No board fetches or image decoding: only DOM attributes and dimensions.
      await page.route("**/*",route => route.request().resourceType()==="document"
        ? route.continue() : route.abort());
      await page.addInitScript(() => {
        window.initialSources = [];
        new MutationObserver(changes => {
          for (const m of changes) if (m.target.tagName==="IMG") {
            window.initialSources.push(m.target.getAttribute("src"));
          }
        }).observe(document,{subtree:true,attributes:true,attributeFilter:["src"]});
      });
      const response = await page.goto(url.href,{waitUntil:"load",timeout:20000});
      if (response) assert.ok(response.ok(),"HTTP "+response.status());
      const { files,...summary } = await page.evaluate(checkPage,smoke);
      for (const name of files) {
        assert.match(name,/^motion-qa\/(thumb|heat|clean)-[a-f0-9]{16}\.webp$/);
        if (url.protocol==="file:") assert.ok(existsSync(new URL(name,url)),name);
      }
      const row = await page.evaluate(() => boards.find(r => r.action==="run") || boards[0]);
      await page.evaluate(action => { location.hash = action; },row.action);
      await page.waitForFunction(action => document.querySelector("#actions [aria-current=true]").dataset.action === action,
        row.action);
      await page.evaluate(({key,view,action}) => {
        location.hash = new URLSearchParams({key,view,action,layer:"clean"}).toString();
      },row);
      await page.waitForFunction(expected => document.getElementById("sheet").getAttribute("src")===expected,row.clean);
      assert.deepEqual(issues,[]);
      console.log(JSON.stringify({width,...summary,assets:files.length,mode:smoke?"smoke":"all"}));
      await page.close();
    }
  } finally {
    await browser.close();
  }
}

run().catch(error => { console.error(error); process.exitCode = 1; });
