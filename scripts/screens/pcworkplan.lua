local S = require("palcraft/strings")
local C = require("palcraft/forgeui").colors
local roleNames = require("palcraft/career_data").RoleNames
local jobIcons = { harvest=true, plant=true, water=true, apiary=true, kindle=true, smelt=true, cool=true, extinguish=true }
local function find(list, id)
    for _, entry in ipairs(list or {}) do if entry.id == id then return entry end end
end
return function(self, data)
    local draft = self.work_plan or { step = 1 }
    self.work_plan = draft
    local pal = find(data.pals, draft.id)
    if not pal then draft.step = 1 end
    for i, caption in ipairs({ "1 选伙伴", "2 做什么", "3 去哪里", "4 怎么送" }) do
        local x = -223 + (i-1)*182
        self:Card("step" .. i, x, 201, 154, 32, i == draft.step and "active" or "inset")
        self:Label("step" .. i, caption, 17, x, 201, 145, C.ink)
        if i < 4 then self:Label("stepArrow" .. i, "→", 18, x+91, 201, 24, C.gold) end
    end
    if pal and pal.last_plan then
        self:Button("repeat", "继续上次工作：" .. (pal.last_plan.label or S.Roles[pal.last_plan.role] or "沿用上次安排"), -198, 153, 425, 38,
            not pal.fighting and function() self:Send("work_repeat", pal.id) end or nil, true, nil, pal.blocked_reason)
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
        if not (pal and pal.last_plan) then
            self:Label("chooseHint", "选择要派工的伙伴  ·  " .. #list .. " 位在册", 19, -198, 152, 425, C.ink, 29, ANCHOR_LEFT)
        end
        self:Button("guardRoster", "守卫排班 · "..(data.defense and data.defense.assigned or 0), 122,152,180,35,
            function() self:Navigate("defense") end)
        local offset = self:Pager("plan_pal_page", list, 6, 319, 151)
        for i = 1, 6 do
            local entry = list[offset + i]
            if entry then
                local x, y = i % 2 == 1 and -210 or 210, 89 - math.floor((i - 1) / 2) * 84
                self:Button("choosePal" .. i, "", x, y, 405, 75, not entry.downed and not entry.fighting and function()
                    draft.id, draft.step = entry.id, 2 self:Render()
                end or nil, false, nil, entry.blocked_reason, "card")
                self:Portrait("candidate" .. i, entry, x-160, y, 58)
                self:Label("candidate" .. i, (entry.name or "伙伴") .. " Lv." .. (entry.level or 1), 19, x-24, y+13, 192, C.ink, 25, ANCHOR_LEFT)
                local role = entry.plan and entry.plan.role or entry.role
                local status = ({blocked="受阻", resting="休息", departed="已出发", idle="待命"})[entry.state] or entry.status or "待命"
                self:Image("task"..i,roleNames[role] and role~="home" and role or "workpost",x-108,y-14,24)
                self:Label("duty" .. i, (roleNames[role] or S.Roles[role] or "自动分工").." · "..(entry.downed and "需复活" or entry.fighting and "战斗中" or status), 15, x-5, y-14, 176, C.muted, 24, ANCHOR_LEFT)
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
    local function option(key, i, caption, action, reason, selected, role)
        local y = 93 - (i - 1) * (draft.step == 4 and 58 or 52)
        self:Button("plan" .. key, "", 123, y, 550, draft.step == 4 and 52 or 44, not reason and action or nil, selected, nil, reason, "card")
        local icon = draft.step == 3 and "workpost" or draft.step == 4 and "haul" or "gear"
        if role and (S.Roles[role] or jobIcons[role]) and role ~= "auto" then icon = role end
        self:Image("plan" .. key, icon, -118, y, 32)
        self:Label("plan" .. key, caption, 16, 145, y, 466, reason and C.muted or C.ink, 42, ANCHOR_LEFT)
    end
    if draft.step == 2 then
        local roles = pal.roles or {}
        local offset = self:Pager("plan_role_page", roles, 4, 309, -150)
        local visible=math.min(4,#roles-offset)
        for i = 1, 4 do
            local role = roles[offset + i]
            if role then
                local def = require("palcraft/species").Get(pal.species_id)
                local rank = def and def.work_roles[role]
                local caption = (roleNames[role] or S.Roles[role] or role) ..
                    (type(rank)=="number" and "    适性 "..rank or "")..(role==pal.role and "    当前专长" or "")
                option("Role" .. i, i, caption, function() draft.role, draft.step = role, 3 self:Render() end, nil, false, role)
            end
        end
        option("Auto", visible+1, "自动分工", function() draft.role, draft.step = "auto", 3 self:Render() end)
        if visible<3 then
            self:Card("workerHelp",123,-86,550,90,"inset")
            self:Image("workerHelp","journal_book",-92,-86,77)
            self:Label("workerHelp","适性越高，伙伴越擅长这项工作。\n选自动分工，让它根据营地需要安排工作。",17,168,-86,424,C.ink,63,ANCHOR_LEFT)
        end
    elseif draft.step == 3 then
        option("Base", 1, "基地范围 · 25 格", function() draft.area_id, draft.step = data.id, 4 self:Render() end)
        local routes = data.routes or {}
        if #routes<=2 then
            self:Card("routeHelp",123,-84,550,100,"inset")
            self:Image("routeHelp","camp_settlement",-45,-84,188,65)
            self:Label("routeHelp","营地内直接送回仓库。\n远处可用工作木牌划定区域。",17,215,-84,323,C.ink,68,ANCHOR_LEFT)
        end
        local offset = self:Pager("plan_area_page", routes, 3, 309, -149)
        for i = 1, 3 do
            local area = routes[offset + i]
            if area then option("Area" .. i, i + 1, area.name .. " · " .. (area.distance or 0) .. " 格", function()
                draft.area_id, draft.step = area.id, 4 self:Render()
            end, area.reason) end
        end
    else
        option("Self", 1, "自己扛回授权仓", function() draft.transport, draft.box_id, draft.carrier_id = "self", nil, nil self:Render() end, nil, draft.transport == "self")
        local relays = data.relays or {}
        local offset = self:Pager("plan_relay_page", relays, 2, 309, -150)
        for i = 1, 2 do
            local relay = relays[offset + i]
            if relay then option("Relay" .. i, i + 1, "野外中转箱 -> 运输伙伴 -> 主仓\n" .. relay.name .. " · " .. (relay.carrier_name or "请先安排运输伙伴在岗"), function()
                draft.transport, draft.box_id, draft.carrier_id = "relay", relay.box_id, relay.carrier_id self:Render()
            end, relay.reason or not relay.carrier_id and "中转需要运输伙伴同时在岗。" or nil, draft.box_id == relay.box_id) end
        end
        self:Button("startWork", "确认开工", 123, -99, 550, 40, draft.transport and not pal.fighting and function()
            self:Send("work_plan", pal.id, { role = draft.role, area_id = draft.area_id, transport = draft.transport, box_id = draft.box_id, carrier_id = draft.carrier_id })
        end or nil, true, nil, pal.blocked_reason, "primary")
    end
    self:Label("planStep", "第 " .. draft.step .. " 步 / 4 · " .. (roleNames[draft.role] or S.Roles[draft.role] or "选择工作"), 19, -293, -152, 243, C.teal)
    self:Label("planHint", "确认前不改原工作；中转空间和双宠在岗由服务端校验。", 16, 0, -192, 820, C.muted)
end
