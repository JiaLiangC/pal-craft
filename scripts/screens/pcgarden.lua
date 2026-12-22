local Screen = require("widgets/screen")
local Widget = require("widgets/widget")
local UI = require("palcraft/forgeui")
local layout = require("palcraft/garden_layout")
local flowers = require("palcraft/flowers")
local C = UI.colors
local tiers = { [0] = "常备", "普通", "优良", "稀有", "传说" }

local function describe(plan)
    if not plan then return "暂无" end
    local label = layout.Names[plan.kind] .. " · " .. flowers.ByID[plan.flower].name
    if plan.mix then label = label .. " / " .. flowers.ByID[plan.mix].name end
    return label
end
local Garden = Class(Screen, function(self, data, submit, previous)
    Screen._ctor(self, "PalCraftGarden")
    local root = self:AddChild(Widget("GardenBook"))
    root:SetHAnchor(ANCHOR_MIDDLE)
    root:SetVAnchor(ANCHOR_MIDDLE)
    root:SetScaleMode(SCALEMODE_PROPORTIONAL)
    self.data, self.submit = data, submit
    local info = data.garden
    self.ids, self.blooms, self.shapes = { "wild" }, {}, {}
    for _, id in ipairs(info.garden.known) do self.ids[#self.ids + 1] = id end
    self.draft = previous or { kind = "single", flower = "wild", radius = 2, rotation = 0 }
    UI.Card(root, 0, 0, 756, 590)
    local face = root:AddChild(require("widgets/pcportrait")(data.record or data, 70))
    face:SetPosition(-302, 242)
    UI.Label(root, data.name .. "的花谱  ·  Lv." .. info.level, 25, 0, 259, 508, 36)
    UI.Button(root, "返回", 293, 250, 88, 34, function() TheFrontEnd:PopScreen(self) end)
    UI.Label(root, "每株种子、花瓣各 1    主背包够种 " .. info.supplies .. " 株    今日剩余 " ..
        info.remaining .. "/" .. flowers.DAILY, 17, 0, 227, 523, 28,
        (info.supplies < 1 or info.remaining < 1) and C.red or C.muted)
    local pitch = math.floor(684 / #self.ids)
    for i, id in ipairs(self.ids) do
        local x = (i - (#self.ids + 1) * .5) * pitch
        local f = flowers.ByID[id]
        local button = UI.Button(root, f.name, x, 151, pitch - 8, 106, function()
            self.draft.flower = id
            if self.draft.mix == id then self.draft.mix = nil end
            self:Refresh()
        end)
        self.blooms[id] = button
        button.pc_label:SetPosition(0, -14)
        UI.Image(button, id == "wild" and "plant" or "flower_" .. id, 0, 23, 54)
        UI.Label(button, tiers[f.tier] .. (f.tier <= 2 and " · 蜜源" or " · 观赏"), 15, 0, -35, 122, 22,
            f.tier <= 2 and C.green or C.blue)
        button.marker = UI.Label(button, "", 15, -pitch/2 + 26, 31, 36, 24, C.wood)
    end
    for i, shape in ipairs(layout.Shapes) do
        local id = shape.id
        local x, y = ((i - 1) % 4 - 1.5) * 171, 67 - math.floor((i - 1) / 4) * 41
        local reason = layout.Blocked({ kind = id, flower = "wild" }, info)
        self.shapes[id] = UI.Button(root, shape.name, x, y, 162, 36, not reason and function()
            if id ~= self.draft.kind then
                if self.draft.kind == "free" then self.strokes = self.draft end
                local path = id == "free" and self.strokes or {}
                self.draft = { kind=id, flower=self.draft.flower, mix=self.draft.mix, save=self.draft.save,
                    radius=self.draft.radius, rotation=self.draft.rotation, path=path.path, x=path.x, z=path.z }
            end
            if id == "single" then self.draft.mix = nil end
            self:Refresh()
        end or nil, false, reason)
    end
    local master = info.design and info.level >= 20
    self.mix = UI.Button(root, "混色", -232, -22, 208, 36, master and function() self:NextMix() end or nil,
        false, "Lv.20 花艺造景：与主花交替栽种")
    self.save = UI.Button(root, "保存", 0, -22, 218, 36, master and function()
        self.draft.save = not self.draft.save
        self:Refresh()
    end or nil, false, "Lv.20 花艺造景：确认开工时替换已存模板")
    self.preview = UI.Button(root, "地面预览", 232, -22, 208, 38, function()
        self:Preview(self.draft)
    end, false, nil, "primary")
    self.message = UI.Label(root, "", 17, 0, -63, 695, 28, C.muted)

    local saved, bed = info.template, info.bed
    local savedReason = saved and layout.Blocked(saved, info)
    local hint = saved and layout.Missing(saved, info.garden)
    UI.Rect(root, 0, -83, 670, 1, C.gold)
    UI.Label(root, "已存模板  " .. describe(saved) .. (hint and ("  " .. hint) or ""), 17, -88, -112, 502, 31,
        hint and C.red or C.ink)
    UI.Button(root, "套用预览", 257, -112, 158, 36, saved and not savedReason and function()
        self:Preview(layout.Clean(saved))
    end or nil, false, savedReason or "在另一处重用模板，不会自动替换花种")
    local missing = bed and layout.Missing(bed, info.garden)
    local planted = info.planted or 0
    UI.Label(root, "登记花圃  " .. describe(bed) .. (missing and ("  " .. missing) or ""),
        17, -88, -156, 502, 30, missing and C.red or C.ink)
    if bed then
        local color = planted < info.count and C.muted or C.green
        self.progress = UI.Label(root, "实种 " .. planted .. "/" .. info.count, 17, 257, -149, 162, 24, color)
        UI.Bar(root, 257, -166, 142, planted, info.count, C.teal, 6)
    else
        UI.Label(root, "预览确认后登记", 16, 257, -156, 170, 26, C.muted)
    end
    local resume = bed and layout.Blocked(bed, info)
    local maintain = bed and layout.Blocked(bed, info, true)
    UI.Button(root, "继续未完点位", -231, -202, 210, 38, bed and not resume and info.cursor <= info.count and function()
        self:Command("resume")
    end or nil, false, resume or "从上次中断点继续，不重种已处理位置")
    UI.Button(root, "维护 · 自动补缺", 0, -202, 210, 38, bed and not maintain and function()
        self:Command("maintain")
    end or nil, false, maintain or "只补登记花圃的原品种，逐株扣料")
    UI.Button(root, "停止并随行", 231, -202, 210, 38, info.active and function()
        require("palcraft/network").Request("follow", { pal_id = data.id }, {})
        TheFrontEnd:PopScreen(self)
    end or nil)
    local gaps = bed and info.cursor > info.count and planted < info.count
    UI.Label(root, gaps and ("空缺 " .. (info.count - planted) .. " 株，" .. (maintain or "清理占位后使用「维护」按原花种补栽。"))
        or "新作业替换登记，原花不移除。仅主人可点选采摘，返 1 花瓣，不返精神。", 17,
        0, -250, 700, 34, gaps and C.red or C.muted)
    self.default_focus = self.blooms[self.draft.flower]
    self:Refresh()
end)
function Garden:NextMix()
    local d, index = self.draft, 0
    for i, id in ipairs(self.ids) do if id == d.mix then index = i end end
    repeat index = index + 1 until self.ids[index] ~= d.flower
    d.mix = self.ids[index]
    self:Refresh()
end
function Garden:Refresh()
    local d, info = self.draft, self.data.garden
    for id, button in pairs(self.blooms) do
        UI.Style(button, flowers.ByID[id].name, d.flower == id)
        UI.SetLabel(button.marker, d.flower == id and "主" or d.mix == id and "配" or "", 36)
    end
    for id, button in pairs(self.shapes) do UI.Style(button, layout.Names[id], d.kind == id) end
    UI.Style(self.mix, d.mix and "混色 · " .. flowers.ByID[d.mix].name or "混色 · 关闭", d.mix ~= nil)
    UI.Available(self.mix, d.kind ~= "single" and self.mix.pc_action ~= nil, "Lv.20 非单株布局可交替混种")
    UI.Style(self.save, d.save and "保存为新模板" or "不覆盖已有模板", d.save)
    local hint = d.kind == "free" and ("已绘 "..#(d.path or {}).." 点 · 回车确认")
        or d.kind == "hive" and "中心对准蜂箱" or d.kind == "border" and "中心对准建筑"
        or info.level < 5 and "Lv.5 领悟新花和花圃维护"
        or info.level < 12 and "Lv.12 进化花田巡游者，解锁造景"
        or info.level < 20 and "Lv.20 可保存自绘或混色模板"
        or info.design and "选择花样后预览，确认才开工"
        or "装备花艺造景可用更多花样"
    UI.SetLabel(self.message, describe(d) .. "    " .. hint, 695)
end
function Garden:Preview(plan)
    local data, submit, previous = self.data, self.submit, self.draft
    local editable = plan == previous
    local strokes = self.strokes
    TheFrontEnd:PopScreen(self)
    TheFrontEnd:PushScreen(require("screens/pcfieldpicker")(submit, plan, function(draft)
        local screen = Garden(data, submit, editable and draft or previous)
        screen.strokes = strokes
        TheFrontEnd:PushScreen(screen)
    end, { editable=editable, info=data.garden }))
end
function Garden:Command(kind)
    self.submit({ kind = kind })
    TheFrontEnd:PopScreen(self)
end
function Garden:OnControl(control, down)
    if control == CONTROL_CANCEL or control == CONTROL_PAUSE then
        if not down then TheFrontEnd:PopScreen(self) end
        return true
    end
    return Garden._base.OnControl(self, control, down)
end
return Garden
