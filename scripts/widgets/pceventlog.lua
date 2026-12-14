local Widget = require("widgets/widget")
local ImageButton = require("widgets/imagebutton")
local UI = require("palcraft/forgeui")
local C = UI.colors
local PAGE_SIZE, LIMIT = 4, 30
local kinds = {
    hit = { "遇袭", "guard", C.red },
    death = { "死亡", "alert", C.red },
    warn = { "预警", "alert", C.gold },
    info = { "动态", "paw", C.teal },
}

local function button(parent, texture, x, y, width, height, click)
    local tex = UI.tex(texture)
    local item = parent:AddChild(ImageButton(UI.atlas, tex, tex, tex, tex, tex))
    item.scale_on_focus, item.move_on_click = false, false
    item:ForceImageSize(width, height)
    item:SetPosition(x, y)
    item:SetImageNormalColour(.84, .86, .9, .96)
    item:SetImageFocusColour(1, 1, 1, 1)
    item:SetOnClick(click)
    return item
end

local function link(parent, x, label, click)
    local item = button(parent, "banner", x, 0, 60, 32, click)
    UI.Label(item, label, 16, 0, 0, 56, 28)
    return item
end

local function locate(entry)
    if type(entry.x) ~= "number" or type(entry.z) ~= "number" then return end
    local locator = require("palcraft/locator")
    if entry.kind == "death" then
        -- A revived companion keeps its ID. Pin the death site even after revival.
        locator.Track({ name = entry.name .. " · 死亡地点", x = entry.x, z = entry.z })
    else
        locator.Track(entry)
    end
end

local EventLog = Class(Widget, function(self)
    Widget._ctor(self, "PalCraftEventLog")
    self:SetPosition(-97, -359)
    self.entries, self.rows, self.expanded = {}, {}, false
    self.header = button(self, "banner", 0, 0, 172, 36, function()
        self:Expand(not self.expanded)
    end)
    UI.Image(self.header, "book", -65, 0, 24)
    self.title = UI.Label(self.header, "", 17, 13, 0, 134, 28, C.gold)
    self.previous = link(self, -240, "较新", function() self:Render(self.page - 1) end)
    self.next = link(self, -124, "较早", function() self:Render(self.page + 1) end)
    self.number = UI.Label(self, "", 16, -182, 0, 52, 30)
    for i = 1, PAGE_SIZE do
        local row
        row = button(self, "panel", -92, -47 - (i - 1) * 55, 356, 54, function()
            if self.expanded and row.entry then
                locate(row.entry)
                self:Expand(false)
            end
        end)
        row.icon = UI.Image(row, "paw", -152, 0, 30)
        row.heading = UI.Label(row, "", 17, -30, 11)
        row.day = UI.Label(row, "", 15, 125, 11, 83, 21, C.muted)
        row.detail = UI.Label(row, "", 17, 14, -10)
        self.rows[i] = row
    end
    self:Hide()
end)

local function line(label, value, width)
    -- Truncate against the measured glyphs before aligning the left edge.
    label:SetTruncatedString(value, width, nil, true)
    local w = label:GetRegionSize()
    label:SetPosition(-130 + w * .5, label:GetPosition().y)
end

function EventLog:Render(page)
    local entries = self.reading or self.entries
    local pages = math.max(1, math.ceil(#entries / PAGE_SIZE))
    self.page = math.max(1, math.min(page or 1, pages))
    self.title:SetString(self.pending or (self.expanded and "收起日志" or ("伙伴日志  " .. #entries)))
    self.header:SetTooltip(self.expanded and "收起伙伴日志" or "展开记录，点击一条记录定位")
    if self.expanded and self.page > 1 then self.previous:Show() else self.previous:Hide() end
    if self.expanded and self.page < pages then self.next:Show() else self.next:Hide() end
    if self.expanded then
        self.number:SetString(self.page .. " / " .. pages)
        self.number:Show()
    else
        self.number:Hide()
    end
    for i, row in ipairs(self.rows) do
        local entry = entries[(self.page - 1) * PAGE_SIZE + i]
        row.entry = entry
        if entry and (self.expanded or i <= (self.recent or 0)) then
            local kind = kinds[entry.kind] or kinds.info
            local hits = (entry.count or 0) > 1 and (" ×" .. entry.count) or ""
            row.icon:SetTexture(UI.atlas, UI.tex(kind[2]))
            row.icon:SetSize(30, 30)
            row.heading:SetColour(unpack(kind[3]))
            line(row.heading, kind[1] .. hits .. "  " .. entry.name, 205)
            line(row.detail, entry.text, 290)
            row.day:SetString("第" .. entry.day .. "天")
            row.image:SetClickable(self.expanded)
            row:SetTooltip(self.expanded and (entry.name .. " · " .. entry.text .. "\n"
                .. (entry.kind == "death" and "点击定位死亡地点" or "点击追踪伙伴")) or nil)
            row:Show()
        else
            row:Hide()
        end
    end
end

function EventLog:Expand(open)
    if self.timer then self.timer:Cancel() self.timer = nil end
    local pending = self.pending
    self.expanded, self.recent, self.reading, self.pending = open, nil, nil, nil
    if open then
        -- Keep a clicked row stable while more events arrive.
        self.reading = {}
        for i, entry in ipairs(self.entries) do self.reading[i] = entry end
    elseif pending then
        return self:Push(self.entries[1])
    end
    self:Render()
end

function EventLog:Push(entry)
    local recent = self.recent or 0
    for i, old in ipairs(self.entries) do
        if old.seq == entry.seq then
            table.remove(self.entries, i)
            if i <= recent then recent = recent - 1 end
            break
        end
    end
    table.insert(self.entries, 1, entry)
    if #self.entries > LIMIT then table.remove(self.entries) end
    if self.expanded then
        for i, old in ipairs(self.reading) do
            if old.seq == entry.seq then
                self.reading[i] = entry
                self:Render(self.page)
                return
            end
        end
        self.pending = (kinds[entry.kind] or kinds.info)[1] .. " · 收起查看"
        self.title:SetString(self.pending)
        return
    end
    self:Show()
    self.recent = math.min(3, recent + 1)
    self:Render()
    if self.timer then self.timer:Cancel() end
    self.timer = self.inst:DoStaticTaskInTime(entry.kind == "death" and 18 or 9, function()
        self.timer, self.recent = nil, nil
        self:Render()
    end)
end

return EventLog
