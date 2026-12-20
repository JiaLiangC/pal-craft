#!/usr/bin/env node
"use strict";
// Render the real tuner at fixed exposures, not a wall-clock screen capture.
const { spawn } = require("node:child_process");
const { once } = require("node:events");
const { createHash } = require("node:crypto");
const fs = require("node:fs");
const path = require("node:path");
const { pathToFileURL } = require("node:url");

const cuts = [
  ["walk",5],["chop",5],["run",5],["idle",2],["work",3],["haul",3],
  ["attack",3],["cast",3],["guard",3],["hit",6],["frozen",1,44],
  ["sleep_pre",1],["sleep_loop",2],["sleep_pst",1],["death",1,41]
];
const fps = 30;
function publish(dest,record) {
  const template=fs.readFileSync(path.join(__dirname,"game_review_overlay.html"),"utf8");
  record.comparisons=fs.existsSync(path.join(dest,"..","motion-qa.html"));
  const data=JSON.stringify(record).replace(/</g,"\\u003c");
  fs.writeFileSync(path.join(dest,"overlay.json"),JSON.stringify(record,null,2)+"\n");
  fs.writeFileSync(path.join(dest,"..","overlay.html"),template.replace("/*__REEL__*/null",data));
}
function setup() {
  const $ = id => document.getElementById(id);
  const stage = $("stage");
  if ($("clip").value!=="chop" || !$("actor-id").textContent.startsWith("pigman")) {
    throw Error("Expected the pigman tuner");
  }
  if ($("play").getAttribute("aria-pressed")==="true") $("play").click();
  $("overlay").click();
  const film = document.createElement("canvas");
  film.width=1280; film.height=800;
  const ctx=film.getContext("2d",{alpha:false});
  const paper=ctx.createRadialGradient(590,250,45,640,320,810);
  paper.addColorStop(0,"#ead8af");
  paper.addColorStop(.7,"#d6bd8e");
  paper.addColorStop(1,"#b69b70");
  const type='"Noto Sans CJK SC","Microsoft YaHei",sans-serif';
  const text=(s,x,y,color,size,weight=500,align="left")=>{
    ctx.fillStyle=color;
    ctx.font=weight+" "+size+"px "+type;
    ctx.textAlign=align;
    ctx.fillText(s,x,y);
  };
  let source=0, name, index;
  window.cut=(id,number)=>{
    const menu=$("clip");
    menu.value=id;
    menu.dispatchEvent(new Event("change"));
    if (menu.value!==id || $("status").classList.contains("error")) throw Error("Unavailable "+id);
    source=0;
    name=menu.selectedOptions[0].textContent;
    index=number;
    return {id,name,count:Number($("timeline").max)+1,rate:parseFloat($("read-speed").textContent)};
  };
  window.expose=(tick,i,total)=>{
    while (source<tick) { $("next").click(); ++source; }
    const n=Number($("timeline").value), count=Number($("timeline").max)+1;
    if (n!==tick%count || $("overlay").getAttribute("aria-pressed")!=="true" ||
        stage.width!==1280 || stage.height!==730) throw Error("Bad exposure "+n+" at "+tick);
    ctx.fillStyle=paper;
    ctx.fillRect(0,0,1280,730);
    ctx.drawImage(stage,0,0);
    ctx.fillStyle="#162823";
    ctx.fillRect(0,730,1280,70);
    ctx.fillStyle="#d99b43";
    ctx.fillRect(0,726,1280*(i+1)/total,4);
    const pad=x=>String(x).padStart(2,"0");
    text("猪人  /  林场领班",30,46,"#423522",23,700);
    text("原画 + 骨架",1248,46,"#53442f",22,600,"right");
    text(pad(index),30,776,"#eac17d",23);
    text(name,83,778,"#f8e8c9",32,700);
    const phase=$("phase").textContent;
    if (phase!==name) text(phase,290,776,"#99d6ba",25);
    text($("motion-value").textContent,642,776,"#e1cba8",22,500,"center");
    text($("compression").textContent,1018,776,"#c3d4c8",21,500,"right");
    text("帧 "+pad(n)+" / "+pad(count-1),1248,776,"#f7d89d",23,500,"right");
    return film.toDataURL("image/png").split(",")[1];
  };
  return [...$("clip").options].map(el=>el.value);
}

async function main() {
  const { chromium } = require("playwright-core");
  const [tuner,dest]=process.argv.slice(2);
  if (!tuner || !dest) throw Error("Usage: node tools/record_pigman_overlay.cjs tuner.html output-directory");
  fs.mkdirSync(dest,{recursive:true});
  const temp=path.join(dest,".pigman-overlay-"+process.pid+".mp4");
  const browser=await chromium.launch({executablePath:process.env.CHROME,headless:true,
    args:["--mute-audio","--disable-background-networking"]});
  let encoder;
  try {
    const page=await browser.newPage({viewport:{width:1280,height:800},reducedMotion:"reduce",deviceScaleFactor:1});
    await page.goto(pathToFileURL(path.resolve(tuner)).href);
    await page.waitForSelector("#load-message",{state:"hidden",timeout:10000});
    await page.addStyleTag({content:"#viewport{position:fixed;top:0;left:0;width:1280px;height:730px;min-height:0;border:0}"});
    await page.waitForFunction(()=>document.querySelector("#stage").height===730);
    const keys=await page.evaluate(setup);
    if (keys.sort().join()!==cuts.map(c=>c[0]).sort().join()) throw Error("Update the shot list");
    encoder=spawn(process.env.FFMPEG || "ffmpeg",["-nostdin","-loglevel","error","-f","image2pipe",
      "-framerate",String(fps),"-c:v","png","-i","pipe:0","-an","-c:v","libx264","-threads","6",
      "-preset","fast","-crf","16","-pix_fmt","yuv420p","-g","30","-movflags","+faststart",temp],
      {stdio:["pipe","ignore","inherit"]});
    const finished=once(encoder,"close");
    let failed;
    encoder.stdin.on("error",e=>{failed=e;});
    const chapters=[];
    let total=0;
    for (const [id,loops,freeze=0] of cuts) {
      const meta=await page.evaluate(([key,index])=>window.cut(key,index),[id,chapters.length+1]);
      const length=Math.round(meta.count*loops*fps/meta.rate)+freeze;
      if (!Number.isFinite(length) || length<=0) throw Error("Invalid clock "+id);
      chapters.push({...meta,start:total,frames:length});
      console.log(id,total,length);
      for (let i=0;i<length;i++) {
        if (failed || encoder.exitCode!=null) throw failed || Error("ffmpeg stopped");
        const tick=Math.min(meta.count*loops-1,Math.floor(i*meta.rate/fps));
        const png=await page.evaluate(args=>window.expose(...args),[tick,i,length]);
        if (!encoder.stdin.write(Buffer.from(png,"base64"))) await once(encoder.stdin,"drain");
        total++;
      }
    }
    encoder.stdin.end();
    if ((await finished)[0]!==0) throw Error("Encoding failed");
    const hash=createHash("sha256").update(fs.readFileSync(temp)).digest("hex").slice(0,12);
    const video="pigman-overlay-"+hash+".mp4";
    fs.renameSync(temp,path.join(dest,video));
    publish(dest,{video,fps,total,chapters});
    console.log(video,total+" frames",total/fps+" s");
  } finally {
    if (encoder && encoder.exitCode===null) encoder.kill();
    await browser.close();
    fs.rmSync(temp,{force:true});
  }
}
if (require.main===module) main().catch(error=>{console.error(error);process.exitCode=1;});
module.exports={publish};
