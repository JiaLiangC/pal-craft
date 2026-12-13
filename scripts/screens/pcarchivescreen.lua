local Screen = require("widgets/screen")
local Widget = require("widgets/widget")
local Image = require("widgets/image")
local Button = require("widgets/imagebutton")
local Edit = require("widgets/textedit")
local Portrait = require("widgets/pcportrait")
local UI = require("palcraft/forgeui")
local species = require("palcraft/species")
local catalog = require("palcraft/career_data")
local traits = require("palcraft/traits")
local bond = require("palcraft/bond_data")
local index = require("screens/pcarchiveindex")
local C = UI.colors
local filters = { { "all", "全部" }, { "stored", "箱内" }, { "bag", "背包" }, { "favorite", "标星" }, { "locked", "上锁" } }
local orders = { { "date", "存入顺序" }, { "xp", "成长最高" }, { "health", "生命最低" }, { "species", "物种" }, { "name", "昵称" } }

local function button(parent, x, y, width, height, text, action, icon, active, bg, tip)
    local texture = UI.tex(bg or "banner")
    local control = parent:AddChild(Button(UI.atlas, texture, texture, texture, texture, texture))
    control.scale_on_focus = false
    control:ForceImageSize(width, height)
    control:SetPosition(x, y)
    control:SetImageNormalColour(active and 1 or .75, active and .96 or .78, active and .68 or .82, 1)
    control:SetImageFocusColour(1, 1, 1, 1)
    control:SetImageDisabledColour(.45, .45, .45, .85)
    if icon then UI.Image(control, icon, -width / 2 + 23, 0, 27) end
    if text then UI.Label(control, text, 19, icon and 14 or 0, 0, width - (icon and 32 or 8), height - 4, active and C.gold or C.cream) end
    if action then control:SetOnClick(action) end
    UI.Available(control, not not action, tip or text)
    return control
end

local function portrait(parent, entry, x, y, width, height)
    local anchor = parent:AddChild(Widget("ArchivePortrait"))
    anchor:SetPosition(x, y)
    anchor:AddChild(Portrait(species.Get(entry.species), width, height))
end

local function detail(parent, entry, x, title)
    local kind = species.Get(entry.species)
    UI.Label(parent, title, 17, x, 178, 190, 26, C.muted)
    UI.Image(parent, "banner", x, 145, 198, 44)
    UI.Label(parent, entry.name, 21, x, 145, 165, 34, C.gold)
    portrait(parent, entry, x, 77, 132, 90)
    UI.Label(parent, kind.name .. "  Lv." .. bond.Level(entry.xp), 20, x, 14, 210, 27)
    UI.Label(parent, "信赖 " .. math.floor(entry.trust or 0) .. "   生命 " .. entry.health .. "%", 18, x, -13, 216, 28, C.teal)
    UI.Label(parent, "饱食 " .. entry.hunger .. "   理智 " .. entry.sanity, 17, x, -39, 200, 24)
    UI.Label(parent, catalog.RoleNames[kind.primary] .. "  Lv." .. kind.skills[kind.primary], 19, x, -66, 192, 26, C.gold)
    for i = 1, 4 do
        local trait = traits.Pool[entry.traits[i]]
        local tint = trait and (trait.color == "gold" and C.gold or trait.color == "red" and C.red or C.cream) or C.muted
        UI.Label(parent, trait and trait.name or "·", 17, x, -95 - (i - 1) * 21, 192, 21, tint)
    end
    local tool, charm = bond.Gear[entry.tool], bond.Gear[entry.charm]
    UI.Label(parent, (tool and tool.name or "无工具") .. " / " .. (charm and charm.name or "无饰品"),
        16, x, -188, 211, 24, C.muted)
end

local ArchiveScreen = Class(Screen, function(self, snapshot, submit)
    Screen._ctor(self, "PalCraftArchive")
    self.submit, self.filter, self.order, self.page = submit, "all", 1, 1
    self.root = self:AddChild(Widget("ArchiveRoot"))
    self.root:SetHAnchor(ANCHOR_MIDDLE)
    self.root:SetVAnchor(ANCHOR_MIDDLE)
    self.root:SetScaleMode(SCALEMODE_PROPORTIONAL)
    local shade = self.root:AddChild(Image("images/global.xml", "square.tex"))
    shade:SetSize(3000, 1800)
    shade:SetTint(0, 0, 0, .68)
    UI.Image(self.root, "frame", 0, 0, 1160, 680)
    UI.Image(self.root, "book", -489, 270, 66)
    UI.Label(self.root, "伙伴收藏箱", 29, -371, 271, 173, 40, C.gold)
    UI.Image(self.root, "panel", 29, 269, 348, 60)
    UI.Image(self.root, "search", -111, 269, 26)
    self.search = self.root:AddChild(Edit(BODYTEXTFONT, 21, ""))
    self.search:SetPosition(36, 269)
    self.search:SetRegionSize(246, 32)
    self.search:SetHAlign(ANCHOR_LEFT)
    self.search:SetIdleTextColour(unpack(C.cream))
    self.search:SetEditTextColour(unpack(C.gold))
    self.search:SetEditCursorColour(unpack(C.gold))
    self.search:SetTextLengthLimit(36)
    self.search:SetTextPrompt("搜索昵称或物种", C.muted)
    self.search:SetFn(function()
        self.page = 1
        self:Render()
    end)
    button(self.root, 247, 269, 86, 41, "清除", function() self.search:SetString("") end)
    button(self.root, 364, 269, 107, 41, "刷新", function() self:Send("refresh") end)
    button(self.root, 484, 269, 105, 41, "关闭", function() TheFrontEnd:PopScreen(self) end)
    self.content = self.root:AddChild(Widget("ArchiveContent"))
    self:UpdateSnapshot(snapshot)
    self.ping = self.inst:DoPeriodicTask(3, function() self:Send("ping") end)
end)

function ArchiveScreen:Send(op, entry)
    self.submit(self.snapshot.id, op, entry and entry.id)
end

function ArchiveScreen:UpdateSnapshot(data)
    self.snapshot = data
    self:Render()
end

function ArchiveScreen:Render()
    local parent, data = self.content, self.snapshot
    parent:KillAllChildren()
    UI.Label(parent, data.count .. " / " .. data.capacity .. " 藏位", 19, -218, 270, 145, 28, C.teal)
    for i, filter in ipairs(filters) do
        local id = filter[1]
        button(parent, -486 + (i - 1) * 98, 208, 95, 42, filter[2], function()
            self.filter, self.page = id, 1
            self:Render()
        end, nil, self.filter == id)
    end
    button(parent, 22, 208, 133, 42, orders[self.order][2], function()
        self.order, self.page = self.order % #orders + 1, 1
        self:Render()
    end)
    local visible, page, pages, count = index.Page(data.entries, self.filter, orders[self.order][1], self.search:GetString(), self.page)
    self.page = page
    local selected, pinned
    for _, entry in ipairs(data.entries) do if entry.id == self.pinned then pinned = entry end end
    if not pinned then self.pinned = nil end
    for _, entry in ipairs(visible) do if entry.id == self.selected then selected = entry end end
    selected = selected or visible[1]
    self.selected = selected and selected.id
    for i, entry in ipairs(visible) do
        local card = button(parent, -459 + (i - 1) % 4 * 155, 112 - math.floor((i - 1) / 4) * 133,
            152, 131, nil, function() self.selected = entry.id self:Render() end, nil, entry == selected,
            entry == selected and "leather" or "panel")
        portrait(card, entry, 0, 13, 84, 62)
        UI.Label(card, entry.name, 17, 0, -26, 122, 22, entry == selected and C.gold or C.cream)
        UI.Label(card, (entry.stored and "箱内" or "背包") .. " · Lv." .. bond.Level(entry.xp), 15, 0, -44, 123, 21, C.teal)
        if entry.favorite then UI.Image(card, "star", -48, 36, 24) end
        if entry.locked then UI.Image(card, "lock", 48, 36, 23) end
        card:SetTooltip(species.Get(entry.species).name .. (entry.ancient and " · 强化封印球" or " · 草绳暗影球"))
    end
    if count == 0 then UI.Label(parent, "没有匹配的装载球", 23, -222, 10, 505, 44, C.muted) end
    local function scroll(delta)
        self.page = page + delta
        self:Render()
    end
    button(parent, -460, -258, 135, 44, "上一页", page > 1 and function() scroll(-1) end,
        nil, nil, nil, page == 1 and "已经是第一页。")
    UI.Label(parent, string.format("%d / %d  ·  %d 只", page, pages, count), 20, -226, -258, 269, 38)
    button(parent, 6, -258, 135, 44, "下一页", page < pages and function() scroll(1) end,
        nil, nil, nil, page >= pages and "已经是最后一页。")
    UI.Image(parent, "panel", 319, -6, 455, 448)
    if selected and pinned and selected ~= pinned then
        detail(parent, pinned, 214, "已固定")
        detail(parent, selected, 425, "当前选中")
    elseif selected or pinned then
        detail(parent, selected or pinned, 319, pinned and "已固定 · 选择另一只比较" or "伙伴档案")
    else
        UI.Image(parent, "book", 319, 34, 112)
        UI.Label(parent, "暂无可显示的伙伴", 20, 319, -66, 317, 37, C.muted)
    end
    local empty = not selected and "未选中伙伴。请调整筛选或把装载球带在身上。"
    local unavailable = data.blocked and "档案版本不兼容，已保留原资料。" or empty
    local not_stored = unavailable or not selected.stored and "先将装载球存入收藏箱。"
    local no_transfer = unavailable or selected.locked and "先点左侧「解锁」，再取回伙伴。"
        or not selected.stored and data.count >= data.capacity and "藏位已满，请先取回一只箱内伙伴。"
    local can_compare = pinned or selected and #data.entries >= 2
    button(parent, 150, -246, 112, 47, pinned and "取消" or "对比", can_compare and function()
        if pinned then self.pinned = nil else self.pinned = selected.id end
        self:Render()
    end, "compare", pinned ~= nil, nil, pinned and "取消固定这只伙伴。" or empty
        or not can_compare and "至少需要两只装载球才能对比。" or "固定当前伙伴，再选一只进行比较。")
    button(parent, 262, -246, 108, 47, selected and selected.favorite and "摘星" or "标星",
        not not_stored and function() self:Send(selected.favorite and "unfavorite" or "favorite", selected) end,
        "star", selected and selected.favorite, nil, not_stored)
    button(parent, 373, -246, 108, 47, selected and selected.locked and "解锁" or "锁定",
        not not_stored and function() self:Send(selected.locked and "unlock" or "lock", selected) end,
        selected and selected.locked and "unlock" or "lock", selected and selected.locked, nil, not_stored)
    button(parent, 488, -246, 116, 47, selected and selected.stored and "取回" or "存入",
        not no_transfer and function() self:Send(selected.stored and "withdraw" or "deposit", selected) end,
        "cargo", selected ~= nil, nil, no_transfer or (selected.stored and "取回装载球需要 1 个随身空位。" or "存入这枚装载球。"))
    UI.Label(parent, data.message or "", 17, 0, -295, 1024, 27, C.teal)
end

function ArchiveScreen:OnControl(control, down)
    if ArchiveScreen._base.OnControl(self, control, down) then return true end
    if not down and (control == CONTROL_CANCEL or control == CONTROL_PAUSE) then
        TheFrontEnd:PopScreen(self)
        return true
    end
end

function ArchiveScreen:OnDestroy()
    if self.ping then self.ping:Cancel() end
    self:Send("close")
    ArchiveScreen._base.OnDestroy(self)
end

return ArchiveScreen
