local S = require("palcraft/strings")
local C = require("palcraft/forgeui").colors
local roleNames = require("palcraft/career_data").RoleNames
local preferenceNames = {priority="优先", spare="空闲时", blocked="禁止"}
local nextPreference = {priority="spare", spare="blocked", blocked="priority"}
local jobIcons = { harvest=true, plant=true, water=true, apiary=true, kindle=true, smelt=true, cool=true, extinguish=true }
local function find(list, id)
    for _, entry in ipairs(list or {}) do if entry.id == id then return entry end end
end
local function orderReason(pal)
    if not pal then return "伙伴已离开，请重新选择" end
    if pal.owned == false then return "队友的伙伴 · 仅主人可派工" end
    if pal.downed then return "伙伴倒下，请先复活" end
    if pal.fighting then return "战斗中，请先撤回脱战" end
    if pal.active == false then return "请先放出伙伴" end
    return pal.order_reason or pal.blocked_reason
end
local function canDo(pal, role)
    if role == "auto" then return true end
    for _, id in ipairs(pal.roles or {}) do if id == role then return true end end
end
local function chooseArea(draft, area)
    if draft.area_id ~= area.id or draft.source_id ~= area.source or draft.destination_id ~= area.destination then
        draft.transport, draft.box_id, draft.carrier_id = nil, nil, nil
    end
    draft.area_id, draft.source_id, draft.destination_id = area.id, area.source, area.destination
end
local function areaReason(data, draft)
    if draft.area_id == data.id then return end
    local area = find(data.routes, draft.area_id)
    if not area or not area.bound then return "工作木牌已失效，请返回重选区域" end
    if area.reason then return area.reason end
    if draft.source_id ~= area.source or draft.destination_id ~= area.destination then
        return "木牌的中转箱或收货仓已变化，请返回重选区域"
    end
    if area.destination and not find(data.warehouses, area.destination) then return "收货仓已失效，请重选" end
end
local function staffReason(data, pal, candidate)
    if not candidate or candidate.id == pal.id or not candidate.can_haul then return "需要另一位会搬运的运输牛" end
    local reason = orderReason(candidate) or (candidate.role_reasons or {}).haul
    if reason then return reason end
    local incoming = (pal.stationed and 0 or 1) + (candidate.stationed and 0 or 1)
    if data.worker_limit and (data.workers or 0) + incoming > data.worker_limit then
        return "驻守名额不足，需同时容纳两位伙伴"
    end
end
local function relayFor(data, area_id, box_id, carrier_id)
    for _, r in ipairs(data.relays or {}) do
        if r.area_id == area_id and r.box_id == box_id and r.carrier_id == carrier_id then return r end
    end
end
local function routeArgs(draft, transport)
    return {role=draft.role, area_id=draft.area_id, transport=transport,
        source_id=draft.source_id ~= "" and draft.source_id or nil,
        destination_id=draft.destination_id ~= "" and draft.destination_id or nil}
end
local function assignment(candidate)
    return candidate.following and "follow" or candidate.stationed and "station" or "free"
end
local function staffing(self, data, draft, pal, reason)
    local repair = draft.repair
    local relay = relayFor(data,draft.area_id,repair.box_id,nil)
    reason = reason or (not relay and "中转状态已变化，请返回重选" or relay and relay.reason)
    local list = {}
    for _, p in ipairs(data.pals or {}) do
        if p.species_id == "beefalo" then list[#list+1] = p end
    end
    local pending = self.pending
    if pending and pending.operation == "work_plan" then
        local candidate = find(list,pending.palid)
        local previous = candidate and candidate.plan or {}
        if reason or staffReason(data,pal,candidate) or pending.args.previous_role ~= previous.role
            or (pending.args.previous_area or "") ~= (previous.area or "")
            or (pending.args.previous_destination or "") ~= (previous.destination or "")
            or pending.args.previous_assignment ~= assignment(candidate) then
            self:InvalidateConfirmation("work_plan")
        end
    end
    self:Label("staffTitle","补派运输 · "..repair.area.." → "..repair.name,20,0,151,820,C.ink)
    self:Label("staffHint",reason or "只调整所选运输伙伴；原派工与木牌中转设置留待最后确认。",17,0,112,815,reason and C.red or C.muted)
    local offset = self:Pager("plan_staff_page",list,3,308,-152)
    for i=1,3 do
        local p = list[offset+i]
        if p then
            local key, y = "crew"..i, 58-(i-1)*75
            local why = reason or staffReason(data,pal,p)
            local previous = p.plan or {}
            local old = find(data.routes,previous.area)
            local duty = p.following and "随行" or previous.role and ((roleNames[previous.role] or S.Roles[previous.role] or "自动分工")
                .." · "..(old and old.name or (previous.area and previous.area ~= "" and "原区域" or "基地")))
                or p.status or "待命"
            self:Button(key,"",0,y,800,67,not why and not self.waiting and function()
                local args = routeArgs(draft,"staff")
                args.role, args.box_id, args.collector_id = "haul",repair.box_id,pal.id
                args.previous_role = previous.role
                args.previous_area = previous.area ~= "" and previous.area or nil
                args.previous_destination = previous.destination ~= "" and previous.destination or nil
                args.previous_assignment = assignment(p)
                self.job_focus = "confirmNo"
                self:Confirm(p.name.." · 原安排："..duty.."。确认调至"..repair.area.."专职运输？",
                    "work_plan",p.id,args)
            end or nil,false,nil,why,"card")
            self:Portrait(key,p,-353,y,50)
            self:Label(key,p.name.."  ·  原安排："..duty,17,29,y+12,683,C.ink,24,ANCHOR_LEFT)
            self:Label(key.."State",why or "可调派 · 确认后返回原草稿",16,29,y-13,683,
                why and C.red or C.teal,24,ANCHOR_LEFT)
        end
    end
    if #list == 0 then self:Label("noCrew","暂无运输牛，请先放出伙伴，或返回选择自送。",19,0,0,800,C.muted) end
    self:Button("returnDraft","返回原草稿",-254,-155,235,36,function() self:Back() end)
end

return function(self, data)
    local draft = self.work_plan or { step = 1 }
    self.work_plan = draft
    local pal = find(data.pals, draft.id)
    if not pal then
        if draft.id then self.notice = "原伙伴已离开，请重新选择" end
        draft.id, draft.step, draft.repair = nil, 1, nil
        self:InvalidateConfirmation("work_plan")
    end
    local reason = orderReason(pal)
    if draft.step >= 3 and not reason then
        reason = not canDo(pal,draft.role) and "工种已变化，请返回重选" or (pal.role_reasons or {})[draft.role]
    end
    if draft.step == 4 then reason = reason or areaReason(data,draft) end
    local function advance(step, focus)
        draft.step, self.job_focus, self.switch_content = step, focus, true
        self:Render()
    end
    for i, caption in ipairs({ "1 选伙伴", "2 做什么", "3 去哪里", "4 怎么送" }) do
        local x = -223 + (i-1)*182
        self:Card("step" .. i, x, 201, 154, 32, i == draft.step and "active" or "inset")
        self:Label("step" .. i, caption, 17, x, 201, 145, C.ink)
        if i < 4 then self:Label("stepArrow" .. i, "→", 18, x+91, 201, 24, C.gold) end
    end
    if draft.repair then return staffing(self,data,draft,pal,reason) end
    if pal and pal.last_plan and not reason then
        self:Button("repeat", "继续上次工作：" .. (pal.last_plan.label or S.Roles[pal.last_plan.role] or "沿用上次安排"), -198, 153, 425, 38,
            function()
                local last = pal.last_plan
                local area = last.area and last.area ~= "" and find(data.routes,last.area) or nil
                draft.role, draft.transport, draft.box_id, draft.carrier_id = last.role, nil, nil, nil
                if last.area and last.area ~= "" and not area or area and area.reason then
                    self.notice = "上次工作区已变化，请重新选择"
                    advance(3,"planBase")
                    return
                end
                chooseArea(draft,area or data)
                if area and area.source and last.role ~= "haul" then
                    draft.transport, draft.box_id = "relay", area.source
                elseif last.destination and last.destination ~= "" and not find(data.warehouses,last.destination) then
                    self.notice = "上次收货仓已失效，请重新选择"
                else
                    draft.transport = "self"
                    draft.box_id = last.destination ~= "" and last.destination or nil
                end
                advance(4,"planSelf")
            end, true)
    end
    if draft.step == 1 then
        local list = data.pals or {}
        local best, counts = {}, {}
        for _, p in ipairs(list) do
            if p.role and p.work_percent and not (p.downed or p.fighting) then
                counts[p.role] = (counts[p.role] or 0) + 1
                local value = p.role == "guard" and p.attack or p.work_percent
                best[p.role] = math.max(best[p.role] or 0, value)
            end
        end
        if not (pal and pal.last_plan and not reason) then
            self:Label("chooseHint", "选择要派工的伙伴  ·  " .. #list .. " 位在册", 19, -198, 152, 425, C.ink, 29, ANCHOR_LEFT)
        end
        self:Button("guardRoster", "守卫排班 · "..(data.defense and data.defense.assigned or 0), 122,152,180,35,
            function() self:Navigate("defense") end)
        local offset = self:Pager("plan_pal_page", list, 6, 319, 151)
        for i = 1, 6 do
            local entry = list[offset + i]
            if entry then
                local x, y = i % 2 == 1 and -210 or 210, 89 - math.floor((i - 1) / 2) * 84
                local blocked = orderReason(entry)
                self:Button("choosePal" .. i, "", x, y, 405, 75, not blocked and function()
                    if draft.id ~= entry.id then
                        draft.role, draft.area_id, draft.transport, draft.box_id, draft.carrier_id = nil,nil,nil,nil,nil
                    end
                    draft.id, self.plan_role_page = entry.id, 1
                    advance(2,"planRole1")
                end or nil, false, nil, blocked, "card")
                self:Portrait("candidate" .. i, entry, x-160, y, 58)
                self:Label("candidate" .. i, (entry.name or "伙伴") .. " Lv." .. (entry.level or 1), 19, x-24, y+13, 192, C.ink, 25, ANCHOR_LEFT)
                local role = entry.plan and entry.plan.role or entry.role
                local status = ({blocked="受阻", resting="休息", departed="已出发", idle="待命"})[entry.state] or entry.status or "待命"
                self:Image("task"..i,roleNames[role] and role~="home" and role or "workpost",x-108,y-14,24)
                self:Label("duty" .. i, blocked or (roleNames[role] or S.Roles[role] or "自动分工").." · "..status,
                    16, x-5, y-15, 176, blocked and C.red or C.muted, 35, ANCHOR_LEFT)
                local guard = entry.role=="guard"
                local value = guard and entry.attack or entry.work_percent
                local top = not entry.downed and not entry.fighting and (counts[entry.role] or 0)>1 and best[entry.role]==value
                self:Card("dutyBadge"..i,x+139,y,105,57,top and "primary" or "inset")
                self:Label("aptitude"..i, (top and "优选 " or "")..(roleNames[entry.role] or "工作"), 14, x+139,y+11,100,top and C.cream_light or C.ink)
                self:Label("dutyBadge"..i, value and (guard and "攻击 "..value or "效率 "..value.."%") or "待评估", 16, x+139,y-11,100,top and C.cream_light or C.ink)
            end
        end
        self:Card("routeSummary", 0, -162, 825, 72, "inset")
        self:Label("routeSummary", "营地活跃路线与中转状态", 18, 0, -147, 795, C.ink)
        local active, line = 0, "设置野外木牌和中转箱可接力运输"
        for _, area in ipairs(data.routes or {}) do
            if area.bound and (#(area.workers or {}) > 0 or area.source) then
                active = active + 1
                if area.source then
                    local relay = find(area.sources, area.source)
                    local carrier = find(list, (area.haulers or {})[1])
                    local dest = find(data.warehouses, area.destination)
                    line = (relay and relay.name or "野外中转箱") .. " -> "
                        .. (carrier and carrier.stationed and carrier.name or "缺在岗运输伙伴") .. " -> "
                        .. (dest and dest.name or "主仓")
                elseif active == 1 then line = area.name .. " · 自送回营" end
            end
        end
        self:Label("routeState", "活跃路线 " .. active .. " · " .. line, 16, 0, -176, 800, C.teal)
        if #list == 0 then self:Label("planEmpty", "先放出一位伙伴，再一起安排工作。", 22, 0, 0, 800, C.muted) end
        return
    end
    self:Card("worker", -293, -3, 243, 240, "specimen")
    self:Portrait("worker", pal, -293, 36, 134)
    self:Label("workerName", pal.name, 24, -293, -51, 235)
    self:Label("workerState", pal.status or "待命", 17, -293, -87, 236, C.muted, 48)
    local function option(key, i, caption, action, blocked, selected, role, fix)
        local y = 93 - (i - 1) * (draft.step == 4 and 58 or 52)
        local mode = draft.step == 2 and (pal.work_preferences or {})[role]
        local width = fix and 380 or mode and 400 or 550
        local why = reason or blocked
        self:Button("plan" .. key, "", -152+width/2, y, width, draft.step == 4 and 52 or 44,
            not why and not self.waiting and action or nil, selected, nil, why, "card")
        local icon = draft.step == 3 and "workpost" or draft.step == 4 and "haul" or "gear"
        if role and (S.Roles[role] or jobIcons[role]) and role ~= "auto" then icon = role end
        self:Image("plan" .. key, icon, -118, y, 32)
        local title = why and caption:match("^[^\n]+") or caption
        self:Label("plan" .. key, title, 16, -90+(width-84)/2, why and y+10 or y, width-84,
            why and C.muted or C.ink, why and 20 or 42, ANCHOR_LEFT)
        if why then
            self:Label("why" .. key, why, 16, -90+(width-84)/2, y-10, width-84, C.red, 20, ANCHOR_LEFT)
        end
        if fix then self:Button("repair"..key,"补派运输",318,y,157,40,not self.waiting and fix or nil,true) end
        if mode then
            self:Button("preference"..key, preferenceNames[mode], 330, y, 136, 40,
                not reason and not self.waiting and function()
                    self:Send("work_preference",pal.id,{role=role,previous=mode,mode=nextPreference[mode]})
                    self:Render()
                end or nil, mode=="priority", nil, "自动派工：优先、空闲时、禁止")
        end
    end
    if draft.step == 2 then
        local roles = pal.roles or {}
        self:Label("prefHint","右侧切换偏好，立即保存",16,216,153,370,C.muted)
        if pal.stationed and pal.owned ~= false then
            self:Button("jobExplanation","查看派工依据",-293,-157,218,36,not self.waiting and function()
                self.work_report = nil
                self:Navigate("work_preview",pal)
                self:Send("work_preview",pal.id)
            end or nil)
        end
        local offset = self:Pager("plan_role_page", roles, 4, 309, -150)
        local visible=math.min(4,#roles-offset)
        for i = 1, 4 do
            local role = roles[offset + i]
            if role then
                local def = require("palcraft/species").Get(pal.species_id)
                local rank = def and def.work_roles[role]
                local caption = (roleNames[role] or S.Roles[role] or role) ..
                    (type(rank)=="number" and "    适性 "..rank or "")..(role==pal.role and "    当前专长" or "")
                option("Role" .. i, i, caption, function()
                    if draft.role ~= role then draft.transport, draft.box_id, draft.carrier_id = nil,nil,nil end
                    draft.role = role
                    advance(3,"planBase")
                end, (pal.role_reasons or {})[role], draft.role == role, role)
            end
        end
        option("Auto", visible+1, "自动分工", function()
            if draft.role ~= "auto" then draft.transport, draft.box_id, draft.carrier_id = nil,nil,nil end
            draft.role = "auto"
            advance(3,"planBase")
        end,(pal.role_reasons or {}).auto,draft.role=="auto")
        if visible<3 then
            self:Card("workerHelp",123,-86,550,90,"inset")
            self:Image("workerHelp","journal_book",-92,-86,77)
            self:Label("workerHelp","适性越高，伙伴越擅长这项工作。\n选自动分工，让它根据营地需要安排工作。",17,168,-86,424,C.ink,63,ANCHOR_LEFT)
        end
    elseif draft.step == 3 then
        option("Base", 1, "基地范围 · 25 格", function()
            chooseArea(draft,data)
            advance(4,"planSelf")
        end,nil,draft.area_id==data.id)
        local routes = data.routes or {}
        if #routes<=2 then
            self:Card("routeHelp",123,-84,550,100,"inset")
            self:Image("routeHelp","camp_settlement",-45,-84,188,65)
            self:Label("routeHelp","营地内直接送回仓库。\n远处可用工作木牌划定区域。",17,215,-84,323,C.ink,68,ANCHOR_LEFT)
        end
        local offset = self:Pager("plan_area_page", routes, 3, 309, -149)
        for i = 1, 3 do
            local area = routes[offset + i]
            if area then option("Area" .. i, i + 1, area.name .. (area.distance and " · " .. area.distance .. " 格" or ""), function()
                chooseArea(draft,area)
                self.plan_relay_page = nil
                advance(4,"planSelf")
            end, area.reason or (not area.bound and "木牌未绑定到本营地" or nil), draft.area_id==area.id) end
        end
    else
        local area = find(data.routes,draft.area_id)
        local unloading = draft.role == "haul"
        local stops = area and area.source and not unloading
        local destination = find(data.warehouses,draft.destination_id)
        local label = destination and destination.name or "自动选择可收货仓"
        local selfTitle = unloading and "负责搬运 · 保留现有中转" or stops and "自己扛回 · 停止本区中转" or "自己扛回"
        local selfBlock = stops and not self:IsOwner() and "仅营地主人可停止中转" or nil
        local previousBox = draft.transport=="self" and find(data.warehouses,draft.box_id)
        option("Self", 1, selfTitle.."\n"..(previousBox and previousBox.name or label), function()
            draft.transport, draft.box_id, draft.carrier_id = "self",nil,nil
            advance(4,"startWork")
        end, selfBlock, draft.transport == "self")
        local relays = {}
        if area and not unloading then
            for _, r in ipairs(data.relays or {}) do
                if r.area_id == area.id then
                    relays[#relays+1] = r
                    if r.box_id == draft.box_id and (not draft.carrier_id or r.carrier_id==draft.carrier_id)
                        and not self.plan_relay_page then self.plan_relay_page=math.ceil(#relays/2) end
                end
            end
        end
        if #relays==0 then
            self:Label("noRelays",unloading and "运输岗位沿用木牌已有的中转箱，不修改授权。" or
                (area and "木牌附近没有可选中转箱。请在牌旁 3 格内放置合规仓箱。" or "基地范围直接入仓，无需中转。"),
                16,123,7,514,C.muted,60)
        end
        local offset = self:Pager("plan_relay_page", relays, 2, 309, -150)
        for i = 1, 2 do
            local relay = relays[offset + i]
            if relay then
                local selected = draft.box_id==relay.box_id and draft.carrier_id==relay.carrier_id
                local other = not relay.carrier_id and area.source and area.source ~= "" and relay.box_id ~= area.source
                local missing = not relay.reason and not relay.carrier_id and not other
                local disabled = relay.reason or other and "先按当前中转箱补派，再换箱" or missing and "缺同区在岗运输伙伴" or
                    relay.carrier_id==pal.id and "不能自己接力" or nil
                if self.job_focus=="repairRelay" and draft.box_id==relay.box_id then
                    self.job_focus = missing and "repairRelay"..i or "planRelay"..i
                end
                option("Relay"..i, i+1, relay.name.."\n"..(relay.carrier_name or "待安排").." → "..label, function()
                    draft.transport, draft.box_id, draft.carrier_id = "relay",relay.box_id,relay.carrier_id
                    advance(4,"startWork")
                end, disabled, selected, nil, not reason and missing and function()
                    draft.repair = {area=area.name,name=relay.name,box_id=relay.box_id}
                    self.plan_staff_page=1
                    advance(4,"crew1")
                end or nil)
            end
        end
        local disabled = reason
        if not draft.transport then disabled = disabled or "请先选择送货方式"
        elseif draft.transport=="self" then
            disabled = disabled or selfBlock
            if draft.box_id and not find(data.warehouses,draft.box_id) then disabled = "收货仓失效，请重选" end
        else
            local selected = relayFor(data,draft.area_id,draft.box_id,draft.carrier_id)
            if not selected then disabled = disabled or "原中转箱或运输伙伴已变化，请重选"
            else
                disabled = disabled or selected.reason or not draft.carrier_id and "请先补派运输伙伴"
                    or draft.carrier_id==pal.id and "不能自己接力" or nil
            end
        end
        if disabled then self:InvalidateConfirmation("work_plan") end
        self:Button("startWork", "确认开工", 123, -99, 550, 40, not disabled and not self.waiting and function()
            local args = routeArgs(draft,draft.transport)
            args.box_id, args.carrier_id = draft.box_id,draft.carrier_id
            if stops and draft.transport == "self" or draft.transport == "relay" and draft.source_id ~= draft.box_id then
                self.job_focus = "confirmNo"
                self:Confirm("本区交接方式将随派工一起调整，其他在岗伙伴也会沿用。确认？","work_plan",pal.id,args)
            else
                self:Send("work_plan",pal.id,args)
                self:Render()
            end
        end or nil, true, nil, disabled, "primary")
        self:Label("routeChoice",disabled or "已选："..(draft.transport=="relay" and "中转交接" or selfTitle),
            16,10,-150,310,disabled and C.red or C.teal,35,ANCHOR_LEFT)
    end
    if draft.step ~= 2 or not pal.stationed or pal.owned == false then
        self:Label("planStep", "第 " .. draft.step .. " 步 / 4 · " .. (roleNames[draft.role] or S.Roles[draft.role] or "选择工作"), 19, -293, -152, 243, C.teal)
    end
    self:Label("planHint", reason or "确认前保留原工作；中转箱与运输岗位以服务端回执为准。", 16, 0, -192, 820, reason and C.red or C.muted)
end
