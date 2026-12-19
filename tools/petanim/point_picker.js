// Embedded by build_motion_tuner.py. Video frames stay in the browser.
function setupPointPicker(data,download,pause) {
  const $=id=>document.getElementById(id);
  const dialog=$("picker"), video=$("reference"), field=$("target-field");
  const file=$("ref-source"), action=$("ref-action"), time=$("ref-clock");
  const info=$("reference-info"), pins=$("ref-pins");
  const priority=["body","head","near_arm","far_arm","ear"];
  const labels={body:"躯干",head:"头部",near_arm:"近臂",far_arm:"远臂",ear:"耳朵",
                near_wrist:"近腕",far_wrist:"远腕",near_foot:"近脚",far_foot:"远脚"};
  const available=new Map();
  for (const clip of data.clips) {
    if (!["cast","guard","haul"].includes(clip.id)) continue;
    const names=data.parts.filter((p,i)=>!p.id.startsWith("slot_") &&
      !/_strip[0-9]+_[01]$/.test(p.id) && clip.frames.every(f=>f.bones.some(b=>b[0]===i)))
      .map(p=>p.id);
    if (names.length<4) continue;
    const order=priority.filter(n=>names.includes(n));
    available.set(clip.id,order.concat(names.filter(n=>!order.includes(n))));
    action.add(new Option(clip.label,clip.id));
  }
  if (!available.size) return;
  $("points-open").hidden=false;
  let undo=[], points=new Map(), current, seconds=null, url=null, resume=null;
  function select() {
    current=available.get(action.value).find(n=>!points.has(n));
  }
  function redraw() {
    const first=Number(time.value)===0;
    const size=points.size;
    const names=available.get(action.value);
    $("ref-bones").replaceChildren();
    pins.replaceChildren();
    pins.hidden=!first || video.seeking;
    for (const name of names) {
      const b=document.createElement("button");
      b.textContent=labels[name]||name;
      b.title=name;
      b.disabled=!first || (!points.has(name) && size===5);
      b.setAttribute("aria-pressed",String(current===name));
      if (points.has(name)) {
        const i=Array.from(points.keys()).indexOf(name)+1;
        const [x,y]=points.get(name);
        b.textContent=i+" "+b.textContent;
        b.title=name+" ("+x+", "+y+")";
        b.className="plotted";
        const tag=document.createElement("mark");
        tag.textContent=i;
        tag.style.left=100*(x+.5)/video.videoWidth+"%";
        tag.style.top=100*(y+.5)/video.videoHeight+"%";
        pins.append(tag);
      }
      b.onclick=()=>{current=name;redraw();};
      $("ref-bones").append(b);
    }
    $("ref-time").textContent=Number(time.value).toFixed(3)+" s";
    $("ref-contact").textContent=seconds==null ? "未定接触" : "接触 "+seconds.toFixed(3)+" s";
    $("ref-save").disabled=size<4 || seconds==null || video.seeking;
    $("ref-mark").disabled=first || video.seeking;
    $("ref-undo").disabled=!undo.length;
    $("ref-clear").disabled=!size;
    field.style.cursor=first?"crosshair":"default";
    info.textContent=video.videoWidth+" × "+video.videoHeight+" · 已标 "+size+"/5 · "+
      (first ? (size<4 ? "选择部件后点画面，至少 4 点。" :
        "可重选部件改点；拖动时间线确定接触时刻。") : "检查接触动作，回首帧可改点。");
  }
  function seek(t) {
    time.value=t;
    if (Math.abs(video.currentTime-t)>1e-6) video.currentTime=t;
    redraw();
  }
  function reset() {
    points.clear(); undo=[]; seconds=null; select();
    if (!$("ref-controls").hidden) seek(0);
  }
  function release() {
    $("ref-controls").hidden=true;
    if (url) {
      URL.revokeObjectURL(url);
      url=null;
      video.removeAttribute("src");
      video.load();
    }
    file.value="";
    reset();
  }
  $("points-open").onclick=()=>{
    resume=pause();
    const selected=$("clip").value;
    if (available.has(selected)) action.value=selected;
    else if (available.has("cast")) action.value="cast";
    dialog.showModal();
  };
  $("points-close").onclick=()=>dialog.close();
  dialog.onclose=()=>{
    release();
    info.textContent="关闭后已移除本地视频和标点。";
    resume?.();
  };
  $("ref-load").onclick=()=>file.click();
  file.onchange=()=>{
    const local=file.files[0];
    if (!local) return;
    release();
    info.textContent="正在读取本地视频…";
    video.muted=true;
    url=URL.createObjectURL(local);
    video.src=url;
  };
  video.onloadeddata=()=>{
    if (!url || video.currentSrc!==url) return;
    if (!Number.isFinite(video.duration) || video.duration<=.002 || !video.videoWidth || !video.videoHeight) {
      release();
      info.textContent="无法确认视频时长或尺寸。";
      return;
    }
    $("ref-controls").hidden=false;
    field.style.width="min(100%, "+48*video.videoWidth/video.videoHeight+"vh)";
    time.max=Math.floor(video.duration*1000-1)/1000;
    reset();
  };
  video.onerror=()=>{
    if (!url) return;
    release();
    info.textContent="无法解码这段视频，请换用浏览器支持的 MP4 或 WebM。";
  };
  video.onseeked=()=>{ if (url && !$("ref-controls").hidden) redraw(); };
  action.onchange=reset;
  field.onclick=e=>{
    if (Number(time.value)!==0 || video.seeking || video.readyState<2 || !current) return;
    if (points.size>=5 && !points.has(current)) return;
    const rect=video.getBoundingClientRect();
    const x=Math.floor((e.clientX-rect.left)/rect.width*video.videoWidth);
    const y=Math.floor((e.clientY-rect.top)/rect.height*video.videoHeight);
    if (x<0 || y<0 || x>=video.videoWidth || y>=video.videoHeight) return;
    if (Array.from(points).some(([k,p])=>k!==current && p[0]===x && p[1]===y)) {
      info.textContent="两个标记不能重合，请选择不同位置。";
      return;
    }
    undo.push(new Map(points));
    points.set(current,[x,y]);
    select();
    redraw();
  };
  time.oninput=()=>seek(Number(time.value));
  $("ref-zero").onclick=()=>seek(0);
  $("ref-undo").onclick=()=>{
    if (undo.length) points=undo.pop();
    select(); seek(0);
  };
  $("ref-clear").onclick=reset;
  $("ref-mark").onclick=()=>{seconds=Number(time.value);redraw();};
  $("ref-save").onclick=()=>{
    const name="points-"+data.actor.id+"-"+action.value+".json";
    download(name,{species:data.actor.id,action:action.value,
                   width:video.videoWidth,height:video.videoHeight,contact_seconds:seconds,
                   points:Object.fromEntries(points)});
    info.textContent="已导出 "+name+"；传给 track_motion.py 的 --points 参数。";
  };
}
