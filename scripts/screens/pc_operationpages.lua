local UI = require("palcraft/forgeui")
local C = UI.colors
local S = require("palcraft/strings")
local function supplyGoal(item, draft)
    local goal = (item.goals or {})[tostring(draft.days)] or item.target or item.maximum or 0
    return goal, (item.freshGaps or {})[tostring(draft.days)] or 0
end
local function warehouse(self, data)
    self:Label("stockTitle", "仓库与备货", 20, -236, 201, 166)
    self:Button("battleStock","战备授权",348,201,132,34,function() self:Navigate("battle_stock") end)
    local stock = data.stock or {}
    local draft = self.stock_draft or { preset=stock.preset or "winter", days=stock.horizon or 5 }
    self.stock_draft = draft
    local selected = (stock.presets or {})[draft.preset] or stock
    local boxes = data.warehouses or {}
    self:Card("stockLeft", -219, -11, 420, 379)
    self:Card("stockRight", 215, -11, 416, 379)
    self:Image("warehouse", "storage", -387, 154, 32)
    self:Label("warehouse", "授权箱列表", 19, -292, 154, 135, C.ink, 29, ANCHOR_LEFT)
    self:Label("stockDays", "换季备货 · 最早告急：" .. (selected.urgent and S.ItemName(selected.urgent) or "暂无"), 17, 215, 154, 378, C.teal)
    local offset = self:Pager("box_page", boxes, 4, -107, 154)
    local box = boxes[offset + 1]
    for i = offset+1, math.min(offset+4, #boxes) do
        if boxes[i].id == self.selected_box then box = boxes[i] break end
    end
    if not box or box.id ~= self.selected_box then
        self.selected_box, self.box_draft = box and box.id, nil
    end
    self:Button("production","生产缺口",-80,201,132,34,function()
        self.production_report, self.production_page = nil, 1
        self:Navigate("production")
        self:Send("production_preview")
    end)
    local canPack = box and box.authorized and box.can_edit
    self:Button("wallCare","墙体修缮",204,201,132,34,canPack and function()
        self.wall_box, self.wall_guid, self.wall_quote = box.id, box.guid, nil
        self:Navigate("wall_care")
        self:Send("wall_preview",nil,{box_id=box.id,box_guid=box.guid})
    end or nil,false,nil,not canPack and "请选择本人授权仓" or nil)
    self:Button("expedition","出征装包",62,201,132,34,canPack and function()
        self.trip_box, self.trip_guid = box.id, box.guid
        self.trip_kind, self.trip_count, self.trip_quote = "short", 1, nil
        self:Navigate("expedition")
        self:Send("expedition_preview",nil,{box_id=box.id,box_guid=box.guid,kind="short",trips=1})
    end or nil, false, nil, not canPack and "请先选中自己的授权取料仓" or nil)
    local pending = self.pending
    if pending and pending.operation == "warehouse_authorize" and
        (not box or not box.can_edit or pending.args.box_id ~= box.id or pending.args.box_guid ~= box.guid
            or pending.args.enabled == box.authorized) then
        self:InvalidateConfirmation("warehouse_authorize")
    end
    for i = 1, 4 do
        local box = boxes[offset + i]
        if box then
            local y=109-(i-1)*44
            self:Button("box" .. i,"", -219, y, 386, 40,
                function() self.selected_box = box.id self.box_draft = nil self:Render() end, box.id == self.selected_box, nil, box.reason, "card")
            self:Image("boxType"..i,box.prefab=="fish_box" and "fish" or "storage",-384,y,30)
            self:Label("boxName"..i,box.name,17,-262,y,197,C.ink,25,ANCHOR_LEFT)
            self:Label("boxState"..i,box.authorized and "已授权" or "未授权",15,-93,y,113,box.authorized and C.green or C.muted)
        end
    end
    if box then
        local top=84-math.min(4,#boxes-offset)*44
        local h=top+184
        local y=top+44-h/2
        self:Card("boxSummary",-219,y,381,h,"inset")
        local slots,used=box.slots or 0,box.used or 0
        self:Label("selectedBox",box.name.." · "..used.."/"..slots.." 格",16,-265,top+21,265,C.ink,23,ANCHOR_LEFT)
        self:Label("expiring",(box.expiring or 0)>0 and ("临期 "..box.expiring) or "无临期",15,-85,top+21,99,C.muted)
        self:Meter("boxFill",-219,top+1,346,used/math.max(1,slots),C.green)
        if h>165 then
            self:Image("stockCrate",box.prefab=="fish_box" and "fish" or "storage",-343,top-59,83)
            self:Label("stockFilter","收货 · "..(box.filter_name or "不限"),17,-157,top-27,238,C.ink,26,ANCHOR_LEFT)
            self:Label("stockLimits","保留 "..(box.minimum or 0).." · 上限 "..(box.maximum or 100),16,-157,top-56,238,C.ink,26,ANCHOR_LEFT)
            self:Label("distance","距监工台 "..(box.distance or 0).." 格",16,-157,top-85,238,C.muted,26,ANCHOR_LEFT)
            self:Label("selectedStock",box.summary or "空箱",16,-219,-114,351,C.ink,42)
        else
            self:Label("selectedStock",box.summary or "空箱",16,-219,top-24,351,C.ink,30)
            if h>125 then self:Label("stockLimits","保留 "..(box.minimum or 0).." · 上限 "..(box.maximum or 100),16,-219,top-60,338,C.muted) end
        end
        self:Button("authorize", box.authorized and "撤销授权" or "设为授权仓", -321, -174, 178, 32,
            box.can_edit and function() self:Confirm((box.authorized and "撤销" or "允许") .. "营地从「" .. box.name .. "」取料？", "warehouse_authorize", nil, { box_guid = box.guid, box_id = box.id, enabled = not box.authorized }) end or nil, false, nil, nil, box.authorized and "danger" or "primary")
        self:Button("rename", "改名 / 样品 / 底线", -122, -174, 198, 32, box.can_edit and function() self:Navigate("box_detail") end or nil, false, nil, box.reason)
    else
        self:Image("emptyStorage","storage",-218,48,122)
        self:Label("emptyTitle","还没有可用的仓库",20,-218,-39,363,C.ink)
        self:Label("noBoxes","在营地放一个木箱，打开后点击\n「设为授权仓」供伙伴存取物资。",17,-218,-98,360,C.muted,66)
    end
    for i, entry in ipairs({ { "pioneer", "开荒" }, { "winter", "过冬" }, { "expedition", "出征" } }) do
        self:Button("preset" .. i, entry[2], 86 + (i - 1) * 129, 111, 121, 34, function() draft.preset = entry[1] self:Render() end, draft.preset == entry[1])
    end
    for i, days in ipairs({ 3, 5, 15 }) do
        self:Button("stockHorizon" .. i, days == 15 and "全冬" or days .. "天", 86 + (i - 1) * 129, 66, 121, 30,
            function() draft.days = days self:Render() end, draft.days == days)
    end
    local rows = selected.items or {}
    local start = self:Pager("stock_page", rows, 4, 322, -133)
    for i = 1, math.min(4, #rows-start) do
        local item, y = rows[start+i], 31 - (i-1)*40
        local days = item.days and string.format("可撑 %.1f 天", item.days) or item.status or "样本不足"
        local name = item.label or (item.prefab and S.ItemName(item.prefab)) or item.name
        local goal, fresh = supplyGoal(item,draft)
        local count = item.available or item.count or 0
        if fresh>0 then days="临期，需补鲜 "..fresh end
        self:Label("stockItem" .. i, name .. "  " .. count .. " / " .. goal .. "  ·  " .. days, 15, 215, y, 366,
            (count<goal or fresh>0) and C.red or C.ink, 20, ANCHOR_LEFT)
        self:Meter("stock" .. i, 215, y-15, 364, goal>0 and count/goal or 1, (count<goal or fresh>0) and C.food or C.teal)
    end
    self:Label("stockScope", "只算获准实存，不计在途。", 15, 126, -133, 212, C.muted)
    self:Button("stockApply", "预览并启用备货预设", 215, -173, 382, 36, stock.can_edit and function() self:Navigate("stock_preview") end or nil, true, nil, stock.reason, "primary")
end
local function stock_preview(self, data)
    local draft = self.stock_draft or { preset = "winter", days = 5 }
    local preview = ((data.stock or {}).presets or {})[draft.preset] or {}
    self:Label("stockPreviewTitle", "确认备货目标 · " .. draft.days .. " 天", 23, 0, 201, 550)
    local items=preview.items or {}
    local offset=self:Pager("preset_page",items,5,316,201)
    self:Card("presetInfo",-272,14,274,309,"specimen")
    self:Image("presetPack","supply",-272,70,141)
    self:Label("presetName",({winter="过冬",pioneer="开荒",expedition="出征"})[draft.preset].."备货",22,-272,-25,245,C.ink)
    self:Label("presetGuide","按近三天日耗估算。\n样本不足时用预设数量。",17,-272,-85,248,C.muted,66)
    self:Card("presetList",145,14,536,309)
    for i,label in ipairs({"物资","可用 / 目标","需补"}) do
        self:Label("presetHead"..i,label,17,-22+(i-1)*164,139,153,C.green)
    end
    for i=1,math.min(5,#items-offset) do
        local item=items[offset+i]
        local y=94-(i-1)*50
        self:Card("presetRow"..i,145,y,508,44,"inset")
        self:Label("presetItem"..i,item.name,17,-22,y,146,C.ink)
        local goal,fresh = supplyGoal(item,draft)
        local count = item.available or item.count or 0
        self:Label("presetCount"..i,count.."  /  "..goal,17,145,y,166,C.ink)
        local gap=math.max(goal-count,fresh)
        local text=gap>0 and ((fresh>0 and fresh>=goal-count and "补鲜 " or "缺 ")..gap) or "已备齐"
        self:Label("presetGap"..i,text,16,306,y,167,gap>0 and C.red or C.green)
    end
    if #items==0 then self:Label("presetEmpty",preview.reason or "暂无可用预设，返回选择其他方案。",18,145,10,490,C.muted,52) end
    self:Button("stockConfirm", "启用预设", 0, -174, 280, 40, preview.available and function() self:Send("stock_preset", nil, draft) end or nil, true, nil, preview.reason, "primary")
end
local function box_detail(self, data)
    local box
    for _, entry in ipairs(data.warehouses or {}) do if entry.id == self.selected_box then box = entry end end
    if not box then self:Label("lostBox", "这个箱子已经不在营地里，请返回刷新。", 22, 0, 0, 750) return end
    local draft = self.box_draft
    if not draft or draft.box_id ~= box.id or draft.guid ~= box.guid then
        draft = { box_id = box.id, guid = box.guid, name = box.name, minimum = box.minimum or 0, maximum = box.maximum or 100, samples = {} }
        for i, id in ipairs(box.samples or {}) do draft.samples[i] = id end
        self.box_draft = draft
    end
    self:Label("boxTitle", "授权仓 · " .. box.name, 23, 0, 201, 550)
    self:Card("limitsGroup",0,61,840,220)
    self:Card("examplesGroup",0,-126,840,149,"inset")
    self:Image("boxIcon","storage",-381,140,51)
    self:Card("nameEdit", -80, 140, 540, 42, "inset")
    local edit = self:Keep("boxNameEdit:" .. box.id .. ":" .. tostring(box.guid), function()
        local control = self.content:AddChild(require("widgets/textedit")(BODYTEXTFONT, 21, draft.name))
        control:SetPosition(-80, 140)
        control:SetRegionSize(510, 32)
        control:SetTextLengthLimit(32)
        control:SetIdleTextColour(unpack(C.cream))
        control:SetEditTextColour(unpack(C.cream))
        control:SetFn(function() draft.name = control:GetString() end)
        return control
    end)
    self:Button("saveBoxName", "保存改名", 318, 140, 180, 34, box.can_edit and function() self:Send("warehouse_rename", nil, { box_guid = box.guid, name = edit:GetString() }) end or nil)
    self:Label("boxLimit", "保留 " .. draft.minimum .. " · 补至 / 上限 " .. draft.maximum, 23, 0, 80, 750)
    for i, entry in ipairs({ { "minimum", -10, "保留 -10" }, { "minimum", 10, "保留 +10" }, { "maximum", -10, "上限 -10" }, { "maximum", 10, "上限 +10" } }) do
        self:Button("limit" .. i, entry[3], -307 + (i - 1) * 204, 32, 192, 34, function()
            draft[entry[1]] = math.max(0, math.min(9999, draft[entry[1]] + entry[2]))
            if draft.maximum < draft.minimum then draft.maximum = draft.minimum end
            self:Render()
        end)
    end
    self:Button("saveLimits", "保存保留底线与上限", 0, -18, 350, 38, box.can_edit and box.item and function()
        self:Send("warehouse_limits", nil, { box_id = box.id, item = box.item, minimum = draft.minimum, maximum = draft.maximum })
    end or nil, true, nil, "搬运和贡箱只取超底线余量。", "primary")
    self:Label("samplesTitle", "浣猫样品清单 · 点已有物品切换", 19, 0, -66, 800, C.muted)
    local offset = self:Pager("sample_page", box.sample_choices or {}, 4, 300, -66)
    local visible=math.min(4,#(box.sample_choices or {})-offset)
    if visible==0 then self:Label("noSamples","往箱中放入要收集的物品，再来选择样品。",17,0,-110,740,C.ink) end
    for i = 1, visible do
        local item = box.sample_choices[offset + i]
        if item then
            local selected
            for index, id in ipairs(draft.samples) do if id == item.id then selected = index end end
            self:Button("sample" .. i, item.name, (i-(visible+1)/2)*204, -110, 192, 36, function()
                if selected then table.remove(draft.samples, selected) else draft.samples[#draft.samples + 1] = item.id end
                self:Render()
            end, selected ~= nil)
        end
    end
    self:Button("saveSamples", "保存样品清单", 0, -167, 350, 38, box.can_edit and function() self:Send("warehouse_samples", nil, { box_id = box.id, samples = draft.samples }) end or nil)
end
local function summary(self, data)
    local report = data.offscreen or {}
    self:Label("summaryTitle", "回营摘要 · 只记实际入库", 25, 100, 202, 630)
    self:Card("summaryElapsed", 0, 140, 824, 58, "strip")
    local elapsed = report.days and string.format("离营 %.1f 天 · ",report.days) or ""
    self:Label("summaryElapsed", elapsed .. (report.status or "暂无离屏结算"), 20, 0, 140, 800, C.ink)
    self:Card("summaryItems", -208, -30, 408, 251)
    self:Card("summaryInfo", 208, -30, 408, 251, "inset")
    local items=report.items or {}
    if #items==0 then
        self:Image("summaryCamp","camp_settlement",-208,11,366,122)
        self:Label("summaryEmpty","本次没有新物资入库",20,-208,-94,379,C.muted)
    else
        local offset=self:Pager("summary_page",items,4,-208,-126)
        for i=1,math.min(4,#items-offset) do
            local item=items[offset+i]
            local y=61-(i-1)*49
            self:Label("summaryItem"..i,item.name,19,-257,y,255,C.ink,28,ANCHOR_LEFT)
            self:Label("summaryCount"..i,"+"..item.count,20,-71,y,95,C.green,28,ANCHOR_RIGHT)
        end
    end
    self:Image("summaryStorage","storage",83,32,84)
    self:Label("summaryBlock",report.blocked or "伙伴在岗、仓库有空位\n才会结算。",18,263,32,253,C.ink,92)
    self:Label("summaryRule","满足离屏条件才计产，回营复核后入账。",17,208,-49,375,C.muted,44)
    self:Button("summaryStock","查看仓库与备货",208,-110,292,40,function() self:Navigate("warehouse") end,false,nil,nil,"primary")
end
return function(pages)
    require("screens/pc_planningpages")(pages)
    pages.warehouse, pages.stock_preview, pages.box_detail, pages.summary = warehouse, stock_preview, box_detail, summary
end
