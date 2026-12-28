const $ = selector => document.querySelector(selector)
const output = $('#output'), controls = $('#controls')
const colors = ['#a13e22','#23675b','#b17c22','#4d5874','#743c53','#53642a','#7b5432']
const labels = {wilson:'威尔逊',wolfgang:'沃尔夫冈 · 强壮',wendy:'温蒂',wanda:'旺达',wathgrithr:'薇格弗德',
  sword_lunarplant:'亮茄剑',staff_lunarplant:'亮茄魔杖',hambat:'火腿棒',nightsword:'暗影剑',glasscutter:'玻璃刀',ruins_bat:'铥矿棒',
  voidcloth_scythe:'暗影收割者',none:'无',armorwood:'木甲',footballhat:'猪皮帽',ruinshat:'铥矿皇冠',
  armor_dreadstone:'绝望石甲',armor_lunarplant:'亮茄甲',dragonfly:'龙蝇',deerclops:'独眼巨鹿',moose:'鹿鸭',bearger:'熊獾',
  antlion:'蚁狮',beequeen:'蜂王',daywalker2:'拾荒疯猪',daywalker:'噩梦猪人',stalker_atrium:'远古织影者',
  mutatedwarg:'附身座狼',mutatedbearger:'装甲熊獾',mutateddeerclops:'晶化巨鹿',lunarthrall_plant:'致命亮茄',
  klaus:'克劳斯',crabking:'帝王蟹',sharkboi:'大霜鲨',malbatross:'邪天翁',worm_boss:'巨大洞穴蠕虫',
  shadowthrall_hands:'墨荒 · 手',shadowthrall_wings:'墨荒 · 翼',shadowthrall_horns:'墨荒 · 角',
  alterguardian_phase1:'天体英雄 I',alterguardian_phase2:'天体英雄 II',alterguardian_phase3:'天体英雄 III',
  basicShiny:'普通变异',advancedShiny:'高级变异',hybrid:'冰火犬',gem:'彩虹宝石'}
const fmt = n => n == null ? '无' : +n.toFixed(2)
const pct = n => n==null?'无':fmt(n*100)+'%'
const policies = {off:'关闭',manual:'手动一次',auto:'条件自动'}
const scenarios = {focus:'指定集火',protect:'护主接战',farm:'保持农忙'}
const cost = obj => Object.entries(obj||{}).map(([k,v])=>k+' × '+fmt(v)).join(' · ')
const entries = obj => Object.entries(obj).map(([k,d])=>[k,d.name||labels[k]||k])
let live=false, tab='combat', data={}, cat, charts=[], timer, version=0, settings, overrides={}
const notice = s => $('#notice').textContent=s
const post = async (cfg, path='simulate') => {
  const response=await fetch('./api/'+path,{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify(cfg)})
  const result=await response.json()
  if (!response.ok) throw Error(result.error||response.status)
  return result
}
function defaults() {
  settings={
    combat:{hero:'wilson',boss:'dragonfly',weapon:'sword_lunarplant',armor:'armor_lunarplant',dodge:.8,
      scenario:'focus',supplyMode:'off',honey:10,honeyReserve:0,supplyLimit:4,
      pets:structuredClone(cat.party).map(p=>({...p,level:20,offset:0}))},
    economy:{days:live?100:(data.economy?.horizon ?? 100),level:5,offline:.5,districts:Object.fromEntries(cat.districts.map(d=>[d.id,true]))},
    montecarlo:{hp:.3,shinyParents:1},lint:{}
  }
  overrides={}
}
function fields() {
  const c=settings[tab], v=cat.vanilla
  const bind=[]
  function input(name,obj,key,options,mode='select',refresh=false) {
    const id=bind.push({obj,key,refresh})-1
    const value=obj[key]??''
    let html
    if (mode==='select') html=`<select data-i="${id}">${options.map(([k,s])=>`<option value="${k}" ${k===value?'selected':''}>${s}</option>`).join('')}</select>`
    if (mode==='range') html=`<output>${value}</output><input data-i="${id}" type="range" min="${options[0]}" max="${options[1]}" step="${options[2]}" value="${value}">`
    if (mode==='check') html=`<input data-i="${id}" type="checkbox" ${value?'checked':''}>`
    return `<label>${name}${html}</label>`
  }
  const slider=(name,obj,k,...range)=>input(name,obj,k,range,'range')
  const toggle=(name,obj,k)=>input(name,obj,k,[],'check')
  const group=(title,body,open=false)=>`<details ${open?'open':''}><summary>${title}</summary>${body}</details>`
  const none=[['','无']]
  function tune(title,group,id,key,val,range) {
    const obj=group==='tuning' ? overrides.tuning : overrides[group]?.[id]
    const holder={[key]:obj?.[key]??val}
    const html=slider(title,holder,key,...range)
    bind.at(-1).change=n=>{
      const parent=overrides[group]??={}
      const row=group==='tuning'?parent:(parent[id]??={})
      if (n===val) delete row[key]
      else row[key]=n
    }
    return html
  }
  let html=''
  if (tab==='combat') {
    c.size??=3
    html=input('目标',c,'boss',entries({...v.bosses,...v.mobs}))+input('主角',c,'hero',entries(v.heroes))+
      input('武器',c,'weapon',entries(v.weapons))+input('护甲',c,'armor',entries(v.armor))+
      slider('走位躲避率',c,'dodge',0,1,.01)+toggle('降雨',c,'rain')+toggle('满月',c,'fullmoon')+slider('随行数量',c,'size',0,3,1)+
      input('场景',c,'scenario',Object.entries(scenarios))+
      group('出征授权仓 · 蜂蜜',input('强化授权',c,'supplyMode',Object.entries(policies))+
        slider('每场初始',c,'honey',0,40,1)+slider('库存底线',c,'honeyReserve',0,40,1)+
        slider('本轮额度',c,'supplyLimit',0,20,1)+'<p>每场重置同一仓库。普通治疗不收费，强化须同时满足伤势、授权和余量。</p>',true)
    c.pets.forEach((p,i)=>{
      const d=cat.pets[p.species]
      const stages=[['','随等级'],['stage1','初始']]
      if(p.level>=5) stages.push(['morphed','成形'])
      if(p.level>=12) stages.push(['evolved','进化'],['ascended','升华'])
      if(!stages.some(([k])=>k===p.stage)) delete p.stage
      const advanced=p.level>=12 && !['stage1','morphed'].includes(p.stage)
      if(!advanced) delete p.form
      const allowed=d.branchSkills?.[p.form]??d.skills
      const skillOptions=entries(cat.skills).filter(([k])=>allowed.includes(k)&&cat.skills[k].category!=='life')
      p.skills=p.skills.map(id=>allowed.includes(id)?id:'')
      let body=input('物种',p,'species',entries(cat.pets),'select',true)+slider('等级',p,'level',1,20,1)+
        slider('生产偏移',p,'offset',-20,20,1)+input('阶段',p,'stage',stages,'select',true)+
        (advanced?input('分支',p,'form',none.concat(d.forms.map(f=>[f.id,f.name])),'select',true):'')+
        input('亲和',p,'affinity',none.concat([['lunar','月亮'],['shadow','暗影']]))+
        input('携带',p,'gear',none.concat(entries(cat.gear)))+toggle('稳妥后撤',p,'cautious')
      for(let j=0;j<2;j++) body+=input('特性 '+(j+1),p.traits,j,none.concat(entries(cat.traits)))
      for(let j=0;j<3;j++) body+=input('技能 '+(j+1),p.skills,j,none.concat(skillOptions))
      body+=tune('物种攻击','species',p.species,'damage',d.damage,[1,80,1])+tune('物种生命','species',p.species,'health',d.health,[50,800,10])
      html+=group('0'+(i+1)+' / '+d.name,body,i===0)
    })
    html+=group('全局调参',tune('虚空獠牙 · 位面伤','gear','pc_void_fang','planar_damage',cat.gear.pc_void_fang.modifiers.planar_damage,[0,40,1])+
      tune('虚空突袭 · 倍率','skills','void_raid','power',cat.skills.void_raid.power,[.1,4,.05])+
      tune('普攻间隔 / 秒','tuning','','COMPANION_ATTACK_PERIOD',cat.tuning.COMPANION_ATTACK_PERIOD,[.5,5,.1]))
  } else if(tab==='economy') {
    c.petLevel??=20
    c.meatPerDay??=12
    c.winterFarm??=.5
    const periods=[...new Set([10,100,500,1000,c.days])].sort((a,b)=>a-b)
    html=input('连续推演',c,'days',periods.map(n=>[n,n+' 天']))+
      slider('监工台等级',c,'level',1,5,1)+slider('工宠等级',c,'petLevel',1,20,1)+slider('离屏占比',c,'offline',0,1,.05)+
      slider('肉类日供应',c,'meatPerDay',0,40,2)+slider('冬季农产比',c,'winterFarm',0,1,.05)+
      group('街区组合',cat.districts.map(d=>toggle(d.name,c.districts,d.id)).join(''),true)+
      tune('林场装卸加成','district','golden_forestry','loading_speed',cat.districts[0].bonuses.loading_speed,[0,1,.01])
  } else if(tab==='montecarlo') {
    html=slider('剩余生命比例',c,'hp',0,1,.01)+slider('特殊变异亲代',c,'shinyParents',0,2,1)+
      ['夜晚','已进食','降雨潮湿','月岛','洞穴','满月'].map((s,i)=>toggle(s,c,['night','fed','rain','moonisland','cave','fullmoon'][i])).join('')+
      input('状态',c,'status',none.concat([['hit','硬直'],['electrocute','触电']]))+
      tune('捕捉基率','tuning','','CAPTURE_BASE',cat.tuning.CAPTURE_BASE,[.01,1,.01])
  } else {
    html='<p style="color:inherit">扫描标准三宠与默认营地，应用所有全局调参。场景选择不改标准阵容。</p><pre id="edits"></pre>'
  }
  const open=[...controls.querySelectorAll('details[open]')].map(el=>el.querySelector('summary').textContent.slice(0,2))
  controls.innerHTML=`<fieldset ${live?'':'disabled'}>${html}</fieldset>`
  if(tab==='lint') $('#edits').textContent=JSON.stringify(overrides,null,2)
  for(const el of controls.querySelectorAll('details')) if(open.includes(el.querySelector('summary').textContent.slice(0,2))) el.open=true
  controls.oninput=e=>{
    const el=e.target, b=bind[el.dataset.i]
    if(!b) return
    const n=el.type==='checkbox'?el.checked:el.type==='range'||b.key==='days'?+el.value:el.value
    if(el.type==='range') el.previousElementSibling.value=n
    b.obj[b.key]=n
    if(b.change)b.change(n)
    if(b.refresh) {
      if(b.key==='species') {
        delete b.obj.form
        b.obj.skills=[]
      }
      fields()
    }
    request()
  }
  controls.onchange=e=>{
    if(tab==='combat' && bind[e.target.dataset.i]?.key==='level') {
      fields()
      request()
    }
  }
}
function request() {
  clearTimeout(timer)
  const current=++version
  if(!live){render();return}
  notice('正在运行 Lua 5.1 …')
  const engine=tab, c=structuredClone(settings[tab])
  if(engine==='combat') c.pets=c.pets.slice(0,c.size).map(p=>{
    for(const k of ['gear','stage','affinity','form']) if(!p[k])delete p[k]
    if(p.level<12) {
      delete p.form
      if(['evolved','ascended'].includes(p.stage))delete p.stage
    }
    if(p.level<5 && p.stage==='morphed')delete p.stage
    for(const k of ['traits','skills']) p[k]=[...new Set(p[k].filter(Boolean))]
    return p
  })
  timer=setTimeout(async()=>{
    try {
      const result=await post({...c,engine,overrides})
      if(current!==version)return
      data[engine]=result
      render()
      notice('实时结果 · 每次重载模组源码 · 场景假设见说明文档')
    } catch(e){if(current===version) notice('未更新 · '+e.message)}
  },180)
}
function chart(el,x,series,type='line') {
  const dom=document.getElementById(el)
  if(!window.echarts) return fallback(dom,x,series,type)
  const chart=window.echarts.init(dom,null,{renderer:'svg'})
  charts.push(chart)
  const pie=type==='pie', heat=type==='heatmap'
  const option={animationDuration:300,color:colors,tooltip:{trigger:pie||heat?'item':'axis'},
    grid:{left:8,right:15,bottom:10,top:45,containLabel:true},legend:{type:'scroll',show:!heat}}
  if(!pie) {
    option.xAxis={type:'category',data:x,axisLabel:{interval:heat?0:'auto',rotate:heat?28:0}}
    option.yAxis=heat?{type:'category',data:series.map(s=>s.name),axisLabel:{interval:0}}:{type:'value'}
  }
  if(heat) {
    option.visualMap={min:0,max:100,show:false,inRange:{color:['#efe3c9','#d99853','#266555']}}
    option.series=[{type,data:series.flatMap((s,i)=>s.data.map((v,j)=>[j,i,v])),label:{show:true,formatter:p=>p.value[2]+'%'}}]
  } else if(pie) option.series=[{type,radius:['44%','69%'],center:['50%','56%'],data:x.map((name,i)=>({name,value:series[0].data[i]})),label:{formatter:'{d}%'}}]
  else option.series=series.map(s=>({...s,type,showSymbol:x.length<16,lineStyle:{width:2.5}}))
  chart.setOption(option)
}
function fallback(dom,x,series,type) {
  if(type==='heatmap'){
    dom.style.overflow='auto'
    dom.innerHTML=table(['物种',...x],series.map(s=>[s.name,...s.data.map(v=>`<span style="padding:4px;background:rgba(43,115,83,${v/130})">${v}%</span>`)]))
    return
  }
  const max=Math.max(1,...series.flatMap(s=>s.data))
  let html=`<path d="M48 24V220H580" stroke="#847558" fill="none"/><text x="1" y="30">${fmt(max)}</text>`
  series.forEach((s,i)=>{
    const color=colors[i%colors.length], w=530/x.length
    html+=`<text x="${i*115+45}" y="13" fill="${color}">${s.name}</text>`
    const points=s.data.map((v,j)=>[48+(j+.5)*w,220-v/max*185])
    if(type==='line')html+=`<polyline stroke="${color}" fill="none" stroke-width="3" points="${points.join(' ')}"/>`
    points.forEach(([a,b],j)=>{
      const bar=type!=='line'
      html+=(bar?`<rect x="${a-w*.38+i*w*.76/series.length}" y="${b}" width="${w*.72/series.length}" height="${220-b}" fill="${type==='pie'?colors[j]:color}">`:
        `<circle cx="${a}" cy="${b}" r="4" fill="transparent">`)+`<title>${x[j]} / ${s.name} ${fmt(s.data[j])}</title></${bar?'rect':'circle'}>`
      if(!i && j%Math.ceil(x.length/10)===0)html+=`<text text-anchor="middle" x="${a}" y="241">${x[j]}</text>`
    })
  })
  dom.innerHTML=`<svg viewBox="0 0 610 252" font-size="13">${html}</svg>`
}
const table=(headers,rows)=>`<div class="scroll"><table><thead><tr>${headers.map(k=>'<th>'+k+'</th>').join('')}</tr></thead><tbody>${rows.map(r=>'<tr>'+r.map(k=>'<td>'+k+'</td>').join('')+'</tr>').join('')}</tbody></table></div>`
const metrics=obj=>`<div class="metrics">${Object.entries(obj).map(([k,v])=>`<div>${k}<span class="num">${v}</span></div>`).join('')}</div>`
const panel=(title,body,wide=false)=>`<section class="${wide?'wide':''}"><h3>${title}</h3>${body}</section>`
const plot=(id,h=260)=>`<div class="chart" id="${id}" style="height:${h}px"></div>`
function battleReport(d,name) {
  const s=d.supply, c=d.control
  const row=(a,i)=>[name(a.id),i?(a.mode==='combat'?'参战':'工作'):'主人',pct(a.survival),pct(a.share),
    fmt(a.taken),fmt(a.healing),fmt(a.overheal),fmt(a.received),fmt(a.recovery),fmt(a.intercepts)]
  return panel('讨伐结局 / '+d.runs+' 场平均',table(['成员','状态','存活','伤害占比','承伤','有效治疗','治疗溢出',
      '受治疗','自身恢复','嘲讽承击'],d.actors.map(row))+
      '<p>有效治疗按伤员真实生命增量归给施法者，包含蜂蜜强化。吸血和装备再生只算自身恢复。超时仍活着计为存活，不计胜利。</p>',true)+
    panel('保护与控制 / 讨伐场均',table(['记录','实测'],[
      ['有效治疗',fmt(d.healing)+' HP'],['其中蜂蜜强化',fmt(d.honeyHealing)+' HP'],
      ['减速覆盖',fmt(c.slowSeconds)+' 秒 · '+pct(c.slowCoverage)],
      ['触发受击状态',fmt(c.interrupts)+' 次'],['嘲讽承接主攻击',fmt(c.tauntHits)+' 次']])+
      '<p>减速只计不重叠的时段。打断仅记录普通目标的受击状态，不模拟被取消的招式，不折算伤害。</p>')+
    panel('出征授权仓 / '+policies[s.mode],table(['蜂蜜','数量'],[
      ['每场初始 / 底线 / 额度',[s.initial,s.reserve,s.limit].join(' / ')],
      ['场均实耗 / 结余',fmt(s.meanUsed)+' / '+fmt(s.meanLeft)],['全部场次实耗',s.totalUsed]])+
      '<p>每场独立建仓，用实际库存差核对消耗账。强化回血与用料不一定成比例，特性和装备可能节省蜂蜜。</p>')+
    panel('逐场核对 / '+scenarios[d.scenario],
      '<details><summary>查看 '+d.runs+' 场生命与用料明细</summary>'+
      table(['场次','秒','结局','主人','全员存活','有效治疗','其中强化','实耗','账本','结余'],
        d.samples.map((r,i)=>[i+1,fmt(r.time),r.win?'胜利':r.heroAlive?'超时':'倒下',
          r.heroAlive?'存活':'倒下',r.allAlive?'是':'否',fmt(r.healing),fmt(r.honeyHealing),r.used,r.logged,r.left]))+
      '</details>',true)
}
function render(){
  if(!data[tab])return
  charts.forEach(chart=>chart.dispose())
  charts=[]
  const d=data[tab], name=k=>cat.pets[k]?.name||labels[k]||k
  if(tab==='combat') {
    const actors=d.actors.map(a=>name(a.id))
    output.innerHTML=metrics({'讨伐胜率':pct(d.winRate),'胜场 TTK':d.ttk==null?'无':fmt(d.ttk)+'s',
      '主人存活':pct(d.heroSurvival),'伙伴平均存活':pct(d.petSurvival),'全员存活':pct(d.allAliveRate)})+
      panel(name(d.boss)+' / 首场生命轨迹 · 秒',plot('hp')+'<p>首场轨迹与多场平均分开显示。图中的首场对应下方逐场核对的第 1 行。</p>',true)+
      battleReport(d,name)+
      metrics({'全队 60 秒 DPS':fmt(d.dps),'前 6 秒 DPS':fmt(d.burstDps),'伙伴持续伤害':d.sustain?fmt(d.sustain)+'×':'无','伙伴爆发伤害':d.burst?fmt(d.burst)+'×':'无'})+
      panel('固定靶 / 秒伤',plot('dps')+'<p>固定靶不还手。倍率只比较伙伴对同一目标的伤害，不是总战力，不含治疗、护盾或控制。</p>')+
      panel('讨伐 / 伤害占比',plot('share'))+
      panel('老宠与裂隙宠 / 单宠 DPS',table(['成员','阶级','60 秒'],Object.entries(d.comparison).map(([k,v])=>[name(k),cat.pets[k].tier,fmt(v)])))
    chart('hp',d.curve.map(pt=>fmt(pt.t)),[name(d.boss),...actors].map((s,i)=>({name:s,data:d.curve.map(pt=>fmt(i?pt.hp[i-1]:pt.boss))})))
    chart('dps',actors,[{name:'持续',data:d.actors.map(a=>fmt(a.dps))},{name:'爆发',data:d.actors.map(a=>fmt(a.burstDps))}],'bar')
    chart('share',actors,[{name:'伤害百分比',data:d.actors.map(a=>fmt(a.share*100))}],'pie')
  } else if(tab==='economy'){
    const cook=d.jobs?.kindle, flow=d.flow
    const season={autumn:'秋',winter:'冬',spring:'春',summer:'夏'}
    const ledger=flow?
      panel('连续 '+d.horizon+' 天 / 断粮与物流',
        metrics({'首次断粮日':d.firstShort??'无','累计缺粮天数':d.shortHalves/2,'最长连续天数':d.longestShort/2,
          '原料实收':fmt(flow.received),'仓容受限':fmt(flow.storageLimited),'运力受限':fmt(flow.haulLimited)})+
        '<p>未满足整锅需求的半日次数：'+Object.entries({unfed:'工宠缺粮',storage:'成品仓容',meat:'肉类',produce:'农产',kitchen:'厨房产能'})
          .map(([id,label])=>label+' '+d.mealLimits[id]).join(' · ')+'。受限量为模型估算，不是实际丢失的货物。</p>',true)+
      panel('季末收支 / 口粮与原料',
        table(['天数','季节','初粮','出锅','进食','进贡','腐败','余粮','缺餐','实收','限仓','限运'],
          d.seasons.map(r=>[r.first+'–'+r.last,season[r.season]+(r.complete?'':'（未完）'),
            ...[r.opening,r.cooked,r.foodUsed,r.tributeMeals,r.waste,r.closing,r.missing,r.received,r.storageLimited,r.haulLimited].map(fmt)])),true):''
    output.innerHTML=metrics({'上岗':d.workers,'动作工效':fmt(d.efficiency)+'×','毛产倍数':fmt(d.yieldRatio)+'×','收益差':fmt(d.delta),'腐败':pct(d.wasteRate),'贡箱':d.crates})+
      ledger+
      (cook?.baseClock?panel('厨房 / 伙伴工速与实际锅次',
        '<p>开局同级裸身对照：工速 '+fmt(cook.speed/cook.base)+' 倍，含锅本身计时的烹饪进度 '+fmt(cook.clock/cook.baseClock)+' 倍。'+d.days.length+' 天估算出锅 '+d.cooked+' 份，仍受原料、备货目标和库存限制。</p>',true):'')+
      panel('秋 · 冬 · 春 · 夏 / 日末库存',plot('stock'),true)+panel('预计可撑天数',plot('stockdays'))+panel('累计毛产量 / 件',plot('online'))+
      metrics({'花园新花':d.flowers,'整夜恢复':pct(d.restFraction),'冶炼秒数':fmt(d.smeltSeconds||0),'矿脉再生':d.regens,'缺餐':fmt(d.missing)})+
      panel('逐日账本',table(['天','季节','金块','蜂蜜','料理','矿脉耐久'],d.days.map(r=>[r.day,season[r.season],fmt(r.gold),fmt(r.honey),fmt(r.meals),r.durability])),true)
    const x=d.days.map(r=>r.day)
    const line=(key,s)=>({name:s,data:d.days.map(r=>fmt(r[key]))})
    chart('stock',x,Object.entries({wood:'木头',stone:'石块',meals:'料理',honey:'蜂蜜',fuel:'燃料',gold:'金块',durability:'耐久'}).map(([k,s])=>line(k,s)))
    chart('stockdays',x,[line('winter','过冬'),line('summer','过夏')])
    chart('online',x,[line('gross','当前'),{name:'全在线',data:d.onlineCurve.map(fmt)}])
  } else if(tab==='montecarlo'){
    const balls=d.balls.map(k=>cat.tuning.SPHERES[k].name)
    const rows=d.rows.flatMap(r=>r.cells.map((cell,j)=>[name(r.species),balls[j],pct(cell.rate),fmt(cell.balls),fmt(cell.sanity),cell.reason||cost(cell.cost)]))
    output.innerHTML=panel('捕捉率 / 每格 '+d.samples+' 次',plot('heat',800),true)+
      panel('冰火犬 / 第几次孵化成功',plot('eggs'))+panel('繁育期望',table(['目标','孵化','天数','成本'],Object.entries(d.breeding).map(([k,r])=>[name(k),fmt(r.attempts),fmt(r.days),cost(r.cost)])))+
      panel('捕捉投入 / 期望成本',table(['物种','精灵球','样本率','耗球','理智','材料'],rows),true)
    chart('heat',balls,d.rows.map(r=>({name:name(r.species),data:r.cells.map(cell=>fmt(cell.rate*100))})),'heatmap')
    const hist=d.breeding.hybrid.histogram
    chart('eggs',hist.map((_,i)=>i+1),[{name:'次数',data:hist}],'bar')
  } else {
    const order=['FAIL','WARN','PASS']
    const rows=order.flatMap(level=>d.checks.filter(r=>r.status===level).map(r=>[`<b class="${level}">${level}</b>`,r.name,r.detail]))
    output.innerHTML=metrics({...d.summary,'枚举组合':d.grid.tested})+
      panel('建议补丁 / 只导出，不写入游戏源码',`<p><button id="download" ${live?'':'disabled'}>导出 Lua Diff</button></p><pre id="patch"></pre>`,true)+
      panel('蓝图 §16 / 全量扫描',table(['级别','检查项','结果'],rows)+'<p>固定靶仅检查伤害，不能代替治疗、控制与生存验收。持续目标 1.8～2.3 倍，前 6 秒不超过 2.8 倍。单阶段耗时阈值按场景设定。</p>',true)
    $('#download').onclick=async()=>{
      try{
        const {diff}=await post(overrides,'patch')
        $('#patch').textContent=diff||'尚未修改任何全局数值。'
        if(!diff)return
        const a=document.createElement('a')
        a.href=URL.createObjectURL(new Blob([diff],{type:'text/plain'}))
        a.download='pal-balance.diff'
        a.click()
        setTimeout(()=>URL.revokeObjectURL(a.href),1000)
      }catch(e){notice(e.message)}
    }
  }
}
function switchTab(id) {
  tab=id
  document.querySelectorAll('button[data-tab]').forEach(el=>el.classList.toggle('active',el.dataset.tab===tab))
  fields()
  output.replaceChildren()
  request()
}
window.addEventListener('resize',()=>charts.forEach(c=>c.resize()))
async function boot(){
  const script=document.createElement('script')
  script.src='https://cdn.jsdelivr.net/npm/echarts@5.6.0/dist/echarts.min.js'
  script.onload=()=>{ $('#renderer').textContent='ECHARTS 5.6'; render() }
  $('#renderer').textContent='SVG · 离线回退'
  document.head.append(script)
  try {live=(await (await fetch('./api/live')).json()).live===true} catch{}
  if(live) cat=await post({engine:'catalog'})
  else {
    data=await (await fetch('./sim_data.json')).json()
    cat=data.catalog
    notice('预计算快照 · 启动本地 serve.py 可编辑场景并生成补丁')
  }
  $('#mode').textContent=live?'实时调参':'静态只读'
  defaults()
  $('#reset').disabled=!live
  $('#reset').onclick=()=>{defaults();switchTab(tab)}
  document.querySelectorAll('button[data-tab]').forEach(button=>{
    button.onclick=()=>switchTab(button.dataset.tab)
  })
  switchTab('combat')
}
boot().catch(e=>notice('加载失败，请使用 HTTP 访问，并检查 sim_data.json。'+e.message))
