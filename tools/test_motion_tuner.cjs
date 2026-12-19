#!/usr/bin/env node
"use strict";

// CHROME=/usr/bin/google-chrome NODE_PATH=/tmp/pcmock-browser/node_modules \
//   node tools/test_motion_tuner.cjs path/to/tuner.html
const assert = require("node:assert/strict");
const { pathToFileURL } = require("node:url");
const { chromium } = require("playwright-core");

// Observe the public solver boundary, not the injected script text. Only numbers
// from the last Canvas pass are retained; source bitmaps never cross into Node.
function observe() {
  const probe = window.__motionProbe = { draws: [], joints: [], exports: 0, solves: 0 };
  Object.defineProperty(window, "MotionSolver", {
    configurable: true,
    set(solver) {
      const solve = solver.solve;
      probe.solve = solve.bind(solver);
      solver.solve = function (data, clip, presets) {
        const frames = solve.call(this, data, clip, presets);
        Object.assign(probe, { data, clip, presets, frames });
        probe.solves++;
        return frames;
      };
      Object.defineProperty(window, "MotionSolver", { value: solver, configurable: true });
    }
  });
  const proto = CanvasRenderingContext2D.prototype;
  for (const name of ["clearRect", "drawImage", "arc", "setLineDash"]) {
    const original = proto[name];
    proto[name] = function (...args) {
      if (this.canvas.id === "stage") {
        if (name === "clearRect") {
          probe.draws.length = probe.joints.length = 0;
          probe.dashes = 0;
        } else if (name === "drawImage") {
          const { a, b, c, d, e, f } = this.getTransform();
          probe.draws.push([a, b, c, d, e, f, ...args.slice(1)]);
        } else if (name === "arc") {
          probe.joints.push(args.slice(0, 2));
        } else if (args[0]?.length) probe.dashes++;
      }
      return original.apply(this, args);
    };
  }
  const create = URL.createObjectURL;
  URL.createObjectURL = function (blob) {
    if (blob.type?.startsWith("application/json")) probe.blob = blob;
    return create.call(this, blob);
  };
  document.addEventListener("click", event => {
    const link = event.target.closest("a[download]");
    if (!link) return;
    event.preventDefault();
    probe.filename = link.download;
    probe.exports++;
  }, true);
}

function exercise() {
  const probe = window.__motionProbe;
  const { data, solve } = probe;
  const $ = id => document.getElementById(id);
  const click = id => $(id).click();
  const pressed = id => $(id).getAttribute("aria-pressed") === "true";
  const check = (condition, message) => { if (!condition) throw Error(message); };
  function change(id, value, type = "input") {
    $(id).value = value;
    $(id).dispatchEvent(new Event(type, { bubbles: true }));
  }
  const select = id => change("clip", id, "change");
  const current = () => $("timeline").valueAsNumber;
  const close = (a, b) => Math.abs(a - b) < .001;
  const map = (m, u, v) => [m[1]*u + m[3]*v + m[5], m[2]*u + m[4]*v + m[6]];

  check(data?.version === 1 && data.actor?.family && data.parts.length >= 4, "Missing rig");
  check(data.clips.length === $("clip").options.length, "Clip menu incomplete");
  check($("actor-label").textContent === data.actor.label, "Wrong actor");
  for (const part of data.parts) {
    check(part.w > 0 && part.h > 0 && [...part.pivot, ...part.center].every(Number.isFinite),
      "Invalid bind data: " + part.id);
  }
  const defaults = structuredClone(data.presets);
  MotionSolver.validate(defaults);
  const family = defaults.families[data.actor.family];
  let idleResidual = null;
  let total = 0;
  for (const clip of data.clips) {
    const poses = solve(data, clip, defaults);
    check(clip.frames.length > 0 && poses.length === clip.frames.length && clip.fps > 0,
      "Bad timing: " + clip.id);
    poses.forEach((pose, i) => {
      check(clip.frames[i].bones?.length && pose.length, "No bones: " + clip.id);
      for (const m of pose) {
        check(m.length === 7 && data.parts[m[0]] && m.every(Number.isFinite) &&
          Math.abs(m[1]*m[4] - m[2]*m[3]) > 1e-8, "Bad matrix: " + clip.id + ":" + i);
      }
    });
    if (clip.id === "idle") {
      // The idle body has one sinusoidal volume input. Fit its fundamental
      // instead of pinning the test to a particular phase or damping preset.
      const body = pose => pose.find(m => data.parts[m[0]].id === "body");
      const wave = poses.map(pose => Math.hypot(body(pose)[3],body(pose)[4]));
      const count = wave.length;
      const theta = i => i * 2 * Math.PI / count;
      const mean = wave.reduce((a,b) => a+b,0)/count;
      const mode = fn => 2*wave.reduce((sum,y,i) => sum+(y-mean)*fn(theta(i)),0)/count;
      const c = mode(Math.cos), s = mode(Math.sin);
      idleResidual = Math.max(...wave.map((y,i) => Math.abs(y-mean-c*Math.cos(theta(i))-s*Math.sin(theta(i)))));
      check(idleResidual < .0001 && (!family.squash_factor || Math.hypot(c,s) > 1e-6),
        "Idle lost its single-frequency response");
    }
    total += poses.length;
  }

  // Recover the fixed camera from each draw call, independent of DPR or CSS.
  function camera() {
    const frame = probe.frames[current()];
    check(frame.length === probe.draws.length, "Art layer count");
    let reference;
    for (let i = 0; i < frame.length; i++) {
      const m = frame[frame.length - i - 1];
      const { w, h } = data.parts[m[0]];
      const [a,b,c,d,x,y,u,v] = probe.draws[i];
      const zoom = Math.hypot(a,b) / Math.hypot(m[1],m[2]);
      const at = [zoom, x - zoom*m[5], y - zoom*m[6]];
      reference ||= at;
      check(at.every((value,k) => close(value,reference[k])) &&
        [a,b,c,d].every((value,k) => close(value,zoom*m[k+1])) &&
        close(u,-w/2) && close(v,-h/2), "Layer order, centring or camera drift: " + i);
    }
    return reference;
  }

  const chop = data.clips.find(c => c.id === "chop");
  check(chop && $("clip").value === "chop" && pressed("art") && pressed("family"), "Initial mode");
  check(Number.isInteger(chop.impact) && chop.target?.length === 2, "No impact point");
  change("timeline", 0);
  const initial = camera();
  click("prev");
  check(current() === chop.frames.length-1 && !pressed("play"), "Back step must pause and wrap");
  click("next");
  check(current() === 0, "Forward step failed");
  click("impact");
  check(current() === chop.impact && $("impact").classList.contains("active"), "Contact jump");
  check(camera().every((n,i) => close(n,initial[i])), "Camera changed at contact");

  const tool = parts => parts.find(m => data.parts[m[0]].id === "slot_tool");
  const blade = tool(chop.frames[chop.impact].bones);
  check(blade, "No axe at contact");
  const [,a,b,c,d,x,y] = blade;
  const dx = chop.target[0]-x, dy = chop.target[1]-y, det = a*d-b*c;
  const local = [(d*dx-c*dy)/det, (a*dy-b*dx)/det];
  function contactError() {
    let worst = 0;
    for (let i = chop.impact; i <= chop.impact + (chop.hold || 0); i++) {
      const [u,v] = map(tool(probe.frames[i]),...local);
      worst = Math.max(worst, Math.hypot(u-chop.target[0],v-chop.target[1]));
    }
    check(worst < .1, "Blade left target by " + worst + " px");
    return worst;
  }
  const drift = contactError();
  click("stick");
  check(!probe.draws.length && pressed("stick"), "Skeleton still drawing bitmaps");
  for (const m of probe.frames[current()]) {
    const p = data.parts[m[0]];
    const [u,v] = map(m,p.pivot[0]-p.center[0],p.pivot[1]-p.center[1]);
    check(probe.joints.some(([x,y]) => close(x,u) && close(y,v)), "Missing joint: " + p.id);
  }
  click("overlay");
  camera();
  const guides = probe.dashes;
  click("bounds");
  check(probe.dashes > guides && pressed("overlay"), "Bounding-box overlay");
  click("bounds");
  check(probe.dashes === guides, "Bounds not cleared");
  click("art");

  const before = JSON.stringify(probe.frames);
  const edits = { f:5.37, z:.78, r:-1.23, squash_factor:.45, head_lag:5, tail_lag:7 };
  for (const [key, value] of Object.entries(edits)) {
    const calls = probe.solves;
    change(key,value);
    check(probe.solves > calls && current() === chop.impact &&
      $(key+"_value").valueAsNumber === value &&
      probe.presets.families[data.actor.family][key] === value, "Slider: " + key);
  }
  check(JSON.stringify(probe.frames) !== before, "Tuning did not alter any pose");
  const tuned = contactError();
  change("f_value",4.25,"change");
  check($("f").valueAsNumber === 4.25, "Numeric control not linked");
  select("idle");
  check(pressed("idle") && $("f").valueAsNumber === defaults.idle.f &&
    $("squash_factor").disabled && $("tail_lag_value").disabled, "Idle group");
  change("r",.41);
  click("follow");
  change("z",.63);
  check(pressed("follow") && probe.presets.follow.z === .63 &&
    probe.presets.idle.r === .41 && probe.presets.families[data.actor.family].f === 4.25,
    "Preset groups are not isolated");
  click("family");
  check($("clip").value === "chop" && !$("head_lag").disabled, "Restore family action");
  click("idle");
  check($("clip").value === "idle", "Idle preset button");
  for (const id of ["walk","run"]) {
    select(id);
    const start = camera();
    change("timeline",5);
    const end = camera();
    check(probe.clip.id === id && probe.clip.travel && end[1] < start[1] &&
      close(start[0],end[0]) && close(start[2],end[2]), "No horizontal tracking: " + id);
  }
  select("chop");
  click("reset");
  check(JSON.stringify(probe.presets) === JSON.stringify(defaults) &&
    $("f").valueAsNumber === family.f, "Reset changed the defaults");
  for (const clip of data.clips) {
    select(clip.id);
    check(probe.clip.id === clip.id && current() === 0 &&
      Number($("timeline").max) === clip.frames.length-1, "Clip switch: " + clip.id);
    const start = camera();
    for (let i=1; i<clip.frames.length; ++i) {
      change("timeline",i);
      const [zoom,x,y] = camera();
      check(current()===i && close(zoom,start[0]) && close(y,start[2]) &&
        (clip.travel || close(x,start[1])), "Unstable camera: " + clip.id + ":" + i);
    }
  }
  select("chop");
  return { actor:data.actor.key, parts:data.parts.length, clips:data.clips.length, frames:total,
    impact:chop.impact, drift:Math.max(drift,tuned), idleResidual, fps:chop.fps, defaults, family:data.actor.family };
}

async function playback(page, fps) {
  const click = id => page.evaluate(id => document.getElementById(id).click(),id);
  const ticks = [];
  for (const speed of ["normal","slow"]) {
    await click(speed);
    await page.evaluate(() => {
      const time = document.getElementById("timeline");
      time.value = 0;
      time.dispatchEvent(new Event("input"));
    });
    await click("play");
    await page.clock.runFor(512);
    await click("play");
    const n = await page.locator("#timeline").evaluate(el => el.valueAsNumber);
    assert.ok(Math.abs(n - .5*fps*(speed === "normal" ? 1 : .5)) <= 1, speed + ": " + n);
    ticks.push(n);
  }
  await click("normal");
  return ticks;
}

async function roundTrip(page, defaults, family) {
  async function load(text, accepted) {
    const previous = await page.locator("#status").textContent();
    const choosing = page.waitForEvent("filechooser");
    await page.evaluate(() => document.getElementById("import").click());
    const picker = await choosing;
    await picker.setFiles({ name:"check.json", mimeType:"application/json", buffer:Buffer.from(text) });
    await page.waitForFunction(([ok,previous]) => {
      const el = document.querySelector("#status");
      return el && el.textContent !== previous && el.classList.contains("error") !== ok &&
        !document.querySelector("#file").value;
    },[accepted,previous],{ polling:30 });
  }
  async function save() {
    return page.evaluate(async () => {
      const probe = window.__motionProbe;
      const n = probe.exports;
      probe.blob = null;
      document.getElementById("export").click();
      if (probe.exports !== n+1 || !probe.filename.endsWith(".json") || !probe.blob) {
        throw Error("Export did not create a JSON preset");
      }
      return JSON.parse(await probe.blob.text());
    });
  }
  const next = structuredClone(defaults);
  next.families[family].f = 8.15;
  next.families[family].head_lag = 6;
  next.idle.z = .76;
  next.follow.r = -.63;
  await load(JSON.stringify(next),true);
  assert.deepEqual(await save(),next);
  await load("{broken",false);
  assert.deepEqual(await save(),next);
  const invalid = structuredClone(next);
  // Invalid fields not exposed by any slider must also reach schema validation.
  invalid.families[family].root_weight = 1.1;
  await load(JSON.stringify(invalid),false);
  assert.deepEqual(await save(),next);
  await page.evaluate(() => document.getElementById("reset").click());
  assert.deepEqual(await save(),defaults);
}

// Optional 288x192 fixture from test_cotracker3.py, encoded for the browser.
async function picking(page, path) {
  await page.evaluate(()=>{
    const $=id=>document.getElementById(id);
    $("clip").value="chop";
    $("clip").dispatchEvent(new Event("change"));
    $("points-open").click();
  });
  await page.locator("#ref-source").setInputFiles(path);
  await page.waitForFunction(()=>!document.getElementById("ref-controls").hidden,null,{polling:30});
  const expected = {body:[143,142], head:[111,55], near_arm:[69,102], far_arm:[220,97]};
  const meta = await page.evaluate(points=>{
    const $=id=>document.getElementById(id);
    const v=$("reference"), rect=v.getBoundingClientRect();
    const place=([x,y])=>$("target-field").dispatchEvent(new MouseEvent("click",{
      bubbles:true,clientX:Math.round(rect.x+rect.width*(x+.5)/v.videoWidth),
      clientY:Math.round(rect.y+rect.height*(y+.5)/v.videoHeight)}));
    if (v.videoWidth!==288 || v.videoHeight!==192 || !v.muted) throw Error("Unexpected test footage");
    for (const xy of Object.values(points)) place(xy);
    place([160,24]);
    if ($("ref-pins").childElementCount!==5) throw Error("Missing fifth mark");
    $("ref-undo").click();
    if ($("ref-pins").childElementCount!==4 || !$("ref-save").disabled) throw Error("Invalid partial export");
    $("ref-clock").value=.404;
    $("ref-clock").dispatchEvent(new Event("input"));
    return {overflow:$("picker").scrollWidth>$("picker").clientWidth+1, pixels:rect.width};
  },expected);
  assert.ok(!meta.overflow && meta.pixels>240);
  await page.waitForFunction(()=>!document.getElementById("ref-mark").disabled,null,{polling:30});
  const {preset,name} = await page.evaluate(async()=>{
    const $=id=>document.getElementById(id);
    $("ref-mark").click();
    $("ref-save").click();
    const {blob,filename}=window.__motionProbe;
    const preset=JSON.parse(await blob.text());
    $("points-close").click();
    return {preset,name:filename};
  });
  assert.equal(name,"points-pigman-cast.json");
  assert.equal(preset.contact_seconds,.404);
  assert.equal(preset.width,288);
  assert.equal(preset.height,192);
  assert.equal(preset.species,"pigman");
  assert.equal(preset.action,"cast");
  assert.deepEqual(Object.keys(preset.points),Object.keys(expected));
  for (const [k,point] of Object.entries(expected)) {
    point.forEach((v,i)=>assert.ok(Math.abs(v-preset.points[k][i])<=1));
  }
  await page.clock.runFor(40);
  await page.waitForFunction(()=>!document.getElementById("reference").hasAttribute("src"),null,{polling:30});
  return preset;
}

async function run(source) {
  if (!source || process.argv.length !== 3) throw Error("Usage: node tools/test_motion_tuner.cjs <file or URL>");
  const url = /^(?:file|https?):\/\//i.test(source) ? new URL(source) : pathToFileURL(source);
  const browser = await chromium.launch({
    executablePath:process.env.CHROME || "/usr/bin/google-chrome",
    headless:true, args:["--disable-background-networking","--mute-audio"]
  });
  try {
    const page = await browser.newPage({ reducedMotion:"reduce", acceptDownloads:false,
      serviceWorkers:"block", viewport:{ width:1440, height:900 } });
    page.setDefaultTimeout(5000);
    const issues = [];
    page.on("pageerror",err => issues.push(err.message));
    page.on("download",() => issues.push("Unexpected download"));
    await page.route("**/*",route => {
      if (route.request().resourceType() === "document") return route.continue();
      issues.push("External resource: " + route.request().resourceType());
      return route.abort();
    });
    await page.addInitScript(observe);
    await page.clock.install({ time: new Date("2025-01-01T00:00:00Z") });
    await page.clock.pauseAt(new Date("2025-01-01T00:00:01Z"));
    const response = await page.goto(url.href,{ waitUntil:"load", timeout:20000 });
    if (response) assert.ok(response.ok(), "Tuner HTTP status " + response.status());
    await page.waitForFunction(() => document.querySelector("#load-message")?.hidden ||
      document.querySelector("#status")?.classList.contains("error"),null,{ polling:30 });
    const message = await page.locator("#status").textContent();
    assert.ok(await page.locator("#load-message").isHidden(),message);

    for (const [width,height] of [[1440,900],[360,800]]) {
      await page.setViewportSize({width,height});
      await page.clock.runFor(64);
      const layout = await page.evaluate(() => {
        const rect = selector => document.querySelector(selector).getBoundingClientRect();
        const a = rect(".instrument"), b = rect(".console"), c = rect("#stage");
        return { split:b.left>=a.right, width:c.width, height:c.height,
          overflow:document.documentElement.scrollWidth > innerWidth,
          clipped:[...document.querySelectorAll("button,select,.knob,.value,.tools,.readout")]
            .filter(el => el.scrollWidth>el.clientWidth+1).map(el => el.id || el.className) };
      });
      assert.equal(layout.split,width>940);
      assert.ok(!layout.overflow && layout.width>250 && layout.height>250);
      assert.deepEqual(layout.clipped,[]);
      const { defaults, family, ...report } = await page.evaluate(exercise);
      const ticks = await playback(page,report.fps);
      await roundTrip(page,defaults,family);
      const picked = process.env.MOTION_TEST_VIDEO ? await picking(page,process.env.MOTION_TEST_VIDEO) : undefined;
      assert.deepEqual(issues,[]);
      console.log(JSON.stringify({ viewport:[width,height], ...report, ticks, presets:"ok", picked }));
    }
  } finally {
    await browser.close();
  }
}

run(process.argv[2]).catch(error => {
  console.error(error);
  process.exitCode = 1;
});
