local UI = require("palcraft/forgeui")
local S = require("palcraft/strings")
local C = UI.colors

local function indexOf(list, field, key)
    for i,v in ipairs(list) do if v[field]==key then return i end end
    return 1
end

local function defense(self,data)
    local status=data.defense or {}
    local candidates={}
    for _,p in ipairs(data.pals or {}) do
        if p.stationed and not p.downed then candidates[#candidates+1]=p end
    end
    self:Label("watchTitle","值守 "..(status.assigned or 0).." 位   ·   应急 "..(status.engaged or 0).." 位",19,-191,201,264)
    self:Button("defenseOrders","持续补库",78,201,176,34,not self.waiting and function()
        self.production_report, self.restock_target = nil,nil
        self.restock_item = status.shortage or "honey"
        self:Navigate("restock")
        self:Send("production_preview")
    end or nil)
    self:Button("watchStock","管理战备物资",313,201,203,34,function() self:Navigate("battle_stock") end)
    self:Card("watchInfo",0,143,834,57,status.active and "danger" or "dark")
    self:Image("watchIcon",status.active and "alert" or "guard",-377,143,37)
    local report=status.summary or "营地平安"
    if status.active then
        report=(status.alert or "营地警报").."    ·    威胁 "..(status.threats or 0).."    ·    本轮已用 "..(status.spent or 0).." 份战备"
    end
    self:Label("watchReport",report,19,22,143,719,C.cream_light)
    if #candidates==0 then
        self:Image("watchCamp","camp_settlement",0,16,409,134)
        self:Label("watchEmpty","先把自己的伙伴派到营地，再选守卫。",21,0,-90,752)
        self:Button("assignWork","去派工",0,-150,193,40,function() self:Navigate("jobs") end)
        return
    end
    local posts={{label="整个营地"}}
    local labels={}
    for _,post in ipairs(data.guard_posts or {}) do
        local label=require("palcraft/place_names").Short(post.name,9)
        if post.location then label=label.." · "..post.location..(post.distance or 0).."格" end
        posts[#posts+1]={guid=post.guid,label=label}
        labels[post.guid]=label
    end
    if self.watch_post and not labels[self.watch_post] then
        self.notice="上次选择的守点已失效，已切回整个营地。"
    end
    local pos=indexOf(posts,"guid",self.watch_post)
    self.watch_post=posts[pos].guid
    self:Label("postLabel","安排到",17,-367,86,92)
    local function step(delta)
        self.watch_post=posts[(pos-1+delta)%#posts+1].guid
        self:Render()
    end
    self:Button("earlierPost","<",-287,86,40,32,#posts>1 and function() step(-1) end or nil)
    self:Label("postName",posts[pos].label,17,-85,86,353,C.green)
    self:Button("laterPost",">",120,86,40,32,#posts>1 and function() step(1) end or nil)
    self:Label("postIndex",pos.."/"..#posts,15,189,86,85,C.muted)
    local first=self:Pager("guard_page",candidates,4,325,86)
    for i=1,math.min(4,#candidates-first) do
        local p=candidates[first+i]
        local y=33-(i-1)*57
        local same=p.guard and p.guard_post==self.watch_post
        local tag=p.guard and (p.guard_post and (labels[p.guard_post] or "守点失效") or "整个营地") or "未排班"
        local can=p.can_guard or p.guard
        self:Card("guard"..i,0,y,826,52,p.guard and "inset" or "card")
        self:Portrait("guard"..i,p,-374,y,45)
        self:Label("watchName"..i,(p.name or S.Species[p.species_id]).." Lv."..p.level,17,-256,y,175,C.ink,26,ANCHOR_LEFT)
        if status.active and p.defending then
            self:Label("watchDuty"..i,p.status or "响应警报",17,-29,y+10,263,C.wood)
            self:Label("watchScope"..i,can and tag or "不参与值守",14,-29,y-11,263,C.muted)
        else
            self:Label("watchDuty"..i,can and tag or "不参与值守",16,-29,y,263,C.ink)
        end
        self:Label("watchPower"..i,can and "战斗 "..(p.aptitude and p.aptitude.combat or 0) or "非战斗",16,166,y,103,C.muted)
        if can and p.owned~=false then
            self:Button("watchSet"..i,same and "解除值守" or p.guard and "更换守点" or "安排值守",310,y,172,36,function()
                local args={enabled=not same}
                if not same then args.post=self.watch_post end
                self:Send("guard_duty",p.id,args)
            end,false,nil,nil,same and "secondary" or "primary")
        else
            self:Label("watchEvade"..i,can and "仅主人可安排" or "遇敌只避险",17,310,y,172,C.green)
        end
    end
    local omitted=data.guard_posts_omitted or 0
    self:Label("watchHint",omitted>0 and ("优先显示已选和附近守点，另有 "..omitted.." 处未列出。全营地最多三只直接接战。")
        or "平时照常工作，遇袭时最多三只直接接战。首领接近先避险，解除警报后恢复原岗。",16,0,-185,838,C.muted,31)
end

local modes={off="关闭",manual="手动一次",auto="条件自动"}
local function battleStock(self,data)
    local boxes=data.warehouses or {}
    local index=indexOf(boxes,"id",self.battle_box or self.selected_box)
    local box=boxes[index]
    local function choose(delta)
        self.battle_box=boxes[(index-1+delta)%#boxes+1].id
        self.battle_limit=nil
        self:Render()
    end
    if not box then
        self:InvalidateConfirmation("supply_policy")
        self:Image("supplyEmpty","storage",0,45,129)
        self:Label("supplyEmpty","请在营地放置木箱并允许营地取料。",20,0,-60,730)
        return
    end
    local purpose=self.battle_purpose or "guard"
    local rule=(box.battle or {})[purpose] or {mode="off",limit=2,left=2,rolling_left=4}
    local editable=box.can_edit and box.authorized
    if self.battle_box~=box.id or self.battle_guid~=box.guid then self.battle_limit=nil end
    self.battle_box,self.battle_guid=box.id,box.guid
    local limit=self.battle_limit or rule.limit
    local pending = self.pending and self.pending.operation=="supply_policy" and self.pending.args
    if pending and (not editable or pending.box_id~=box.id or pending.box_guid~=box.guid
        or pending.purpose~=purpose or pending.limit~=limit or pending.mode==rule.mode and pending.limit==rule.limit) then
        self:InvalidateConfirmation("supply_policy")
    end
    self:Button("boxLeft","<",-272,201,39,32,#boxes>1 and function() choose(-1) end or nil)
    self:Label("supplyBox",box.name.."   "..index.."/"..#boxes,20,42,201,545)
    self:Button("boxRight",">",356,201,39,32,#boxes>1 and function() choose(1) end or nil)
    for i,key in ipairs({"guard","adventure"}) do
        local kind=key
        self:Button("supplyPurpose"..i,i==1 and "营地守卫" or "随行冒险",i==1 and -207 or 207,146,406,40,function()
            self.battle_purpose=kind self.battle_limit=nil self:Render()
        end,kind==purpose)
    end
    for i,item in ipairs({"honey","silk","ice"}) do
        local x=(i-2)*279
        local stock=(box.battle_stock or {})[item] or {}
        self:Card("supply"..i,x,68,270,91)
        self:Image("item"..i,({"honey","skill_web_ambush","ice"})[i],x-89,68,61)
        self:Label("material"..i,S.ItemName(item).." · "..({"治疗","控场","扑火"})[i],18,x+33,86,187)
        local reserve=stock.reserved or 0
        local available=math.max(0,(stock.available or 0)-(purpose=="adventure" and reserve or 0))
        self:Label("left"..i,"余量 "..available.." · 守营留 "..reserve,15,x+34,51,183,C.muted)
    end
    self:Card("quota",0,-27,827,78,"inset")
    local mode=modes[rule.mode] or modes.off
    if rule.mode=="manual" then mode=mode.." · "..(rule.manual_left or 0).."秒" end
    local quota=rule.mode=="off" and "未授权" or "本战余 "..(rule.mode=="manual" and math.min(1,rule.left) or rule.left).." 份"
    self:Label("policy","当前："..mode.."  /  "..quota.."  /  滚动余 "..rule.rolling_left,17,-140,-27,509,C.ink)
    local function adjust(delta)
        self.battle_limit=math.min(20,math.max(1,limit+delta))
        self:Render()
    end
    self:Button("less","-",143,-27,45,34,editable and limit>1 and function() adjust(-1) end or nil)
    self:Label("supplyLimit","单战 "..limit.." 份",17,253,-27,156)
    self:Button("more","+",363,-27,45,34,editable and limit<20 and function() adjust(1) end or nil)
    for i,id in ipairs({"off","manual","auto"}) do
        local setting=id
        local changed = rule.mode~=setting or rule.limit~=limit
        self:Button("policy"..i,modes[setting],(i-2)*244,-100,226,43,editable and changed and function()
            local note=setting=="off" and "关闭" or setting=="manual" and "60 秒内一次" or "条件自动"
            self:Confirm(box.name.." · "..(purpose=="guard" and "守营" or "随行").." · "..note.." · 每战 "..limit.." 份？",
                "supply_policy",nil,{box_id=box.id,box_guid=box.guid,purpose=purpose,mode=setting,limit=limit})
        end or nil,rule.mode==setting)
    end
    local hint=not box.can_edit and "只有仓主可以修改授权。" or not box.authorized and "先在仓库列表允许营地取料。" or
        "选模式并确认后生效。守营优先留料，随行只取附近仓库余量；缺料仍用普通技能。"
    self:Label("policyHint",hint,16,0,-152,820,C.ink,32)
    self:Label("rolling","同仓两种用途分开授权。每个游戏日滚动上限为单战额度的两倍。",15,0,-183,812,C.muted,30)
end

return function(pages)
    pages.defense=defense
    pages.battle_stock=battleStock
end
