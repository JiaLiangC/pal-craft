// This exact module runs in the offline baker and in the standalone canvas.
;(function (root) {
  "use strict";
  const {filterTrack} = root.PetDynamics || require("./second_order.js");
  const families = ["biped","herd","canine","wings","heavy","birds","burrow","wild"];
  const base = {f:[.25,12],z:[.05,3],r:[-3,3]};
  const controls = {...base, squash_factor:[0,2], head_lag:[0,8,1], tail_lag:[0,8,1],
    root_weight:[0,1], anticipation_frames:[6,13,1], overshoot_damping:[.1,2]};
  function exact(value, keys, path) {
    if (!value || typeof value!=="object" || Array.isArray(value) ||
        Object.keys(value).length!==keys.length || keys.some(k=>!Object.hasOwn(value,k))) {
      throw Error(path+": expected keys "+keys.join(", "));
    }
  }
  function check(value, spec, path) {
    exact(value,Object.keys(spec),path);
    for (const [key,[lo,hi,whole]] of Object.entries(spec)) {
      const n=value[key];
      if (!Number.isFinite(n) || n<lo || n>hi || (whole && !Number.isInteger(n))) {
        throw Error(path+"."+key+": expected "+lo+".."+hi);
      }
    }
  }
  function validate(p) {
    exact(p,["version","idle","follow","families"],"preset");
    if (p.version!==1) throw Error("Unsupported preset version");
    check(p.idle,base,"idle"); check(p.follow,base,"follow");
    exact(p.families,families,"families");
    for (const k of families) check(p.families[k],controls,"families."+k);
    return true;
  }

  const tau=2*Math.PI, deg=tau/360;
  const clamp=(n,a,b)=>Math.min(b,Math.max(a,n));
  const bounded=(x,limit)=>limit*Math.tanh(x/limit);
  const smooth=t=>{t=clamp(t,0,1);return t*t*(3-2*t)};
  const id=[1,0,0,1,0,0];
  function compose([a,b,c,d,x,y],[e,f,g,h,u,v]) {
    return [a*e+c*f,b*e+d*f,a*g+c*h,b*g+d*h,a*u+c*v+x,b*u+d*v+y];
  }
  function around([x,y],a,b,c,d,dx=0,dy=0) {
    return [a,b,c,d,x-a*x-c*y+dx,y-b*x-d*y+dy];
  }
  function rotate(point,angle) {
    const c=Math.cos(angle*deg),s=Math.sin(angle*deg);
    return around(point,c,s,-s,c);
  }
  function pivot(part,m) {
    const u=part.pivot[0]-part.center[0],v=part.pivot[1]-part.center[1];
    return [m[0]*u+m[2]*v+m[4],m[1]*u+m[3]*v+m[5]];
  }
  const angle=m=>Math.atan2(m[1]-m[2],m[0]+m[3])/deg;
  const wrap=a=>a-360*Math.floor((a+180)/360);
  const response=(values,fps,params,loop,angles=false)=>
    filterTrack(values,fps,params.f,params.z,params.r,loop,angles);

  // One periodic input, evaluated at true sample rate. Filtering sinusoidal
  // input adds no harmonics. Normalisation makes the volume range independent
  // of gain, and feet never participate in the breath transform.
  function breathe(parts,clip,presets,cfg) {
    const count=clip.frames.length, rest=clip.frames[0].bones;
    const wave=response(Array.from({length:count},(_,i)=>Math.sin(tau*i/count)),
                        clip.fps,presets.idle,true);
    const max=Math.max(...wave.map(Math.abs))||1;
    const body=rest.find(b=>parts[b[0]].id==="body").slice(1);
    const norm=Math.hypot(body[2],body[3]),u=body[2]/norm,v=body[3]/norm;
    const strength=.04*Math.min(1,cfg.squash_factor);
    const matrices=wave.map(y=>{
      const diff=(1+strength*y/max)/norm-1;
      return around([200,clip.originY],1+diff*u*u,diff*u*v,diff*u*v,1+diff*v*v);
    });
    const map=[];
    for (const [k,...m] of rest) map[k]=m;
    return wave.map((_,i)=>{
      const field=parts.map((part,k)=>{
        if (part.foot) return id;
        const lag=part.role==="head"?cfg.head_lag:part.role==="follow"||part.grip?cfg.tail_lag:0;
        const at=(count+i-lag)%count;
        let delta=matrices[at];
        if (map[k] && part.role==="follow" && part.swing) {
          delta=compose(delta,rotate(pivot(part,map[k]),part.swing*wave[at]/max));
        }
        return delta;
      });
      return rest.map(([index,...m])=>{
        const proxy=parts[index].proxy;
        return [index,...compose(field[proxy>=0 ? proxy : index],m)];
      });
    });
  }

  // Keys are on the exposure clock. 30 ticks -> 12 load / 3 snap / 15 recover.
  // Rounding acts on boundaries, not on each duration, so no tick is lost.
  function phases(count,impact,config) {
    const lead=Math.round(count*config.anticipation_frames/30);
    return {anticipation:clamp(lead,1,impact-1),impact,recovery:count-impact};
  }
  function solveMotion(data,clip,presets) {
    const parts=data.parts, cfg=presets.families[data.actor.family];
    if (clip.id==="idle") return breathe(parts,clip,presets,cfg);
    const frames=clip.frames, count=frames.length, fps=clip.fps;
    const source=frames.map(f=>f.bones);
    // A knuckle-walking hand is a support only on the gait clock.
    const pinned=parts.map(p=>p.foot && (clip.travel || !p.id.endsWith("_fingers")));
    if (count===1 || clip.bridge) return source;
    const force=Number.isInteger(clip.impact), hit=clip.impact, hold=clip.hold||0;
    const weight=cfg.root_weight, local=1-weight;
    const body=parts.findIndex(p=>p.id==="body");
    const tool=parts.findIndex(p=>p.id==="slot_tool");
    const hand=parts.findIndex(p=>p.id==="grip");
    const raw=source.map(row=>{
      const map=[];
      for (const [k,...m] of row) map[k]=m;
      return map;
    });
    const loop=clip.loop;
    const y=raw.map(row=>row[body][5]);
    const center=response(y,fps,cfg,loop);
    const previous=(i,n)=>loop?(i+count-n)%count:Math.max(0,i-n);
    const passes=force?phases(count,hit,cfg):null;
    const start=passes?.anticipation;
    const step=force?response(raw.map((_,i)=>i>=start&&i<=hit?1:0),fps,cfg,loop):null;
    const drivers=parts.map((part,k)=>{
      if (pinned[k] || part.locked || raw.some(row=>!row[k])) return null;
      const late=part.role==="follow", neck=part.role==="head";
      const lag=late?cfg.tail_lag:neck?cfg.head_lag:0;
      const params=late?presets.follow:cfg;
      const parent=part.owner;
      const input=raw.map(row=>angle(row[k]));
      const delayed=input.map((_,i)=>input[previous(i,lag)]);
      const filtered=response(delayed,fps,params,loop,true);
      let track=null;
      if (late || neck) {
        // Move in the parent's world space, not the local chart of a turning
        // joint. Convert the lag to rotation around the attachment, never a gap.
        const parentY=raw.map(row=>(row[parent]||row[body])[5]);
        const chase=response(parentY,fps,params,loop);
        track=parentY.map((v,i)=>chase[previous(i,lag)]-v);
      }
      return filtered.map((v,i)=>{
        const err=wrap(v-input[i]);
        const swing=track?track[i]*.14:0;
        return bounded((err*(late ? .6 : neck ? .42 : .18)+swing)*local,late?9:5);
      });
    });
    // One shared follow-through about the hands, never independent blade IK.
    const armed=tool>=0 && hand>=0 && raw.every(row=>row[tool] && row[hand]);
    const shaft=armed ? raw.map(row=>angle(row[tool])) : [];
    const follow=armed ? response(shaft.map((_,i)=>shaft[previous(i,cfg.tail_lag)]),
                                  fps,presets.follow,loop,true) : [];
    const wind = i => {
      if (!force) return 0;
      if (i<start) return -smooth(i/start);
      if (i<hit) return -1+2*((i-start)/(hit-start))**3;
      return Math.exp(-cfg.overshoot_damping*(i-hit))*Math.cos((i-hit)*1.15);
    };
    const solved = source.map((list,i)=>{
      // Preserve the exact pose at contact. Limit residue at the seam of
      // one-shot actions and never filter a planted foot through the terrain.
      const lock=force? smooth(Math.max(hit-i,i-hit-hold,0)/3) : 1;
      const envelope=lock*(loop&&!force?1:smooth(Math.min(i,count-1-i)/3));
      const q=cfg.squash_factor;
      const secondary=bounded(center[i]-y[i],16);
      const thrust=force?wind(i)+.32*step[i]:0;
      const energy=force ? .135*thrust : secondary/245;
      const sy=clamp(1+q*weight*energy*envelope,.8,1.25);
      const squeeze=1/Math.sqrt(sy);
      const skew=q*weight*envelope*(force ? .058*thrust : secondary/750);
      const shift=weight*envelope*(force?-11*thrust:0);
      const bounce=clip.preserveBounce?0:weight*envelope*(.3*secondary-3*thrust);
      const base=around(clip.preserveBounce?pivot(parts[body],raw[i][body]):[200,clip.originY],
                        squeeze,0,skew,sy,shift,bounce);
      let grip=base;
      if (armed) {
        const pin=clip.pin||0;
        const t=pin ? smooth(Math.max(hit-i,i-hit-pin,0)/3) : 1;
        const tilt=bounded(wrap(follow[i]-shaft[i])*.25*local,3.5)*envelope*t;
        const anchor=pivot(parts[hand],raw[i][hand]);
        grip=compose(base.map((v,k)=>id[k]+(v-id[k])*t),rotate(anchor,tilt));
      }
      const field=[];
      for (let k=0;k<parts.length;k++) {
        const part=parts[k];
        const parent=part.owner;
        const inherited=parent>=0?field[parent]:base;
        let delta=pinned[k]?id:part.locked?base:inherited;
        if (part.grip && armed) {
          delta=grip;
        } else if (part.proxy>=0 && part.proxy<k) {
          delta=field[part.proxy];
        } else if (raw[i][k] && drivers[k]) {
          const rotation=drivers[k][i]*envelope;
          delta=compose(delta,rotate(pivot(part,raw[i][k]),rotation));
        }
        field.push(delta);
      }
      return list.map(([k,...m])=>[k,...compose(field[k],m)]);
    });
    if (force) {
      for(let i=1;i<=hold && hit+i<count;i++) solved[hit+i]=solved[hit];
    }
    return solved;
  }
  function closeShanks(parts,list) {
    // Rebuild the tibia from its final knee and independently locked hoof.
    const index=new Map(list.map(row=>[parts[row[0]].id,row]));
    for (const side of ["near","far"]) {
      const shin=index.get(side+"_leg"), hoof=index.get(side+"_foot");
      if (!shin || !hoof || !index.has(side+"_thigh")) continue;
      const a=parts[shin[0]], b=parts[hoof[0]];
      const [x,y]=pivot(a,shin.slice(1)), [u,v]=pivot(b,hoof.slice(1));
      const reach=Math.hypot(u-x,v-y), length=b.pivot[1]-a.pivot[1];
      if (length<=0 || reach<1 || a.pivot[0]!==b.pivot[0]) continue;
      const ratio=Math.hypot(shin[1],shin[2])/reach;
      const dx=a.center[0]-a.pivot[0],dy=a.center[1]-a.pivot[1];
      const m=(v-y)*ratio,n=(x-u)*ratio,k=(u-x)/length,l=(v-y)/length;
      shin.splice(1,6,m,n,k,l,x+m*dx+k*dy,y+n*dx+l*dy);
    }
  }
  function solve(data,clip,presets) {
    validate(presets);
    return solveMotion(data,clip,presets).map((list,i)=>{
      const weight=clip.frames[i].settle;
      if (data.actor.id==="pigman" && weight==null && !clip.id.startsWith("sleep")) {
        closeShanks(data.parts,list);
      }
      if (weight==null) return list;
      // Grounding uses the same convex ink hull before and after export.
      let bottom=-Infinity;
      for (const [k,,b,,d,,ty] of list) {
        for (const [x,y] of data.parts[k].hull) bottom=Math.max(bottom,b*x+d*y+ty);
      }
      if (!Number.isFinite(bottom)) return list;
      const gap=data.floor-bottom;
      const dy=Math.min(gap,gap*weight);
      return list.map(m=>[...m.slice(0,6),m[6]+dy]);
    });
  }
  root.MotionSolver={validate,solve,phases};
  if (typeof module!=="undefined" && module.exports) module.exports=root.MotionSolver;
})(globalThis);
