local Widget = require("widgets/widget")
local UI = require("palcraft/forgeui")
local network = require("palcraft/network")
local C = UI.colors
local Radial = Class(Widget, function(self, data, submit, close)
    Widget._ctor(self, "CompanionFourQuadrants")
    self.data, self.submit, self.close = data, submit, close
    UI.Image(self, "ui_radial_ring", 0, 0, 260)
    UI.Label(self, (data.shiny and "★ " or "") .. (data.name or "伙伴"), 19, 0, 15, 144, 32)
    UI.Label(self, "Lv." .. (data.level or 1), 16, 0, -13, 140, 26, C.muted)
    local function command(action, args)
        if submit then submit(action, args or {})
        else network.Request(action, { pal_id = data.id, base_id = data.home or data.base_id }, args or {}) end
        if close then close() end
    end
    self.buttons = {}
    self.buttons[1] = UI.Button(self, (data.base_id or data.home) and "派工 / 拾荒" or "跟着拾荒", 0, 96, 154, 43,
        function() self:Drawer("work", command) end, false, "无基地时跟着主人在 10 格内拾荒。")
    self.buttons[2] = UI.Button(self, "抚摸 / 互动", -113, 0, 126, 46,
        function() self:Drawer("interact", command) end)
    self.buttons[3] = UI.Button(self, "查看详情", 113, 0, 126, 46,
        function() command("open_profile") end)
    self.buttons[4] = UI.Button(self, "随行 / 收回", 0, -96, 154, 43,
        function() self:Drawer("follow", command) end)
    self.command = command
end)
function Radial:Drawer(kind, command)
    if self.drawer then self.drawer:Kill() end
    self.lastfocus = TheFrontEnd:GetFocusWidget()
    local root = self:AddChild(Widget("RadialOptions"))
    self.drawer = root
    UI.Frame(root, 0, -184, 338, 142)
    local data, rows = self.data
    if kind == "work" then
        rows = { { "跟着拾荒 · 主人 10 格圈", "scavenge" }, { "去监工台快速派工", "open_management", nil, not (data.base_id or data.home) and "先建好监工台。" or nil } }
    elseif kind == "interact" then rows = { { "摸摸它", "pet" }, { "打开驮包", "bag", nil, not data.bag and "这位伙伴没有驮包。" or nil } }
    else
        rows = { { data.following and "原地待命" or "跟我走", data.following and "stay" or "follow" }, { "卸货后收回球内", "recall", { unload = true }, data.fighting and "战斗中不能收回球内。" or nil } }
    end
    for i, row in ipairs(rows) do
        UI.Button(root, row[1], 0, -153 - (i - 1) * 40, 302, 34, not row[4] and function()
            if row[2] == "recall" and (data.cargo_count or 0) > 0 then self:ConfirmRecall(command)
            else command(row[2], row[3]) end
        end or nil, false, row[4])
    end
end
function Radial:ConfirmRecall(command)
    if self.drawer then self.drawer:Kill() end
    self.drawer = self:AddChild(Widget("UnloadPreview"))
    UI.Frame(self.drawer, 0, -184, 368, 145)
    UI.Label(self.drawer, "先卸下 " .. (self.data.cargo_count or 0) .. " 件货物再收回？", 18, 0, -151, 332, 37)
    UI.Button(self.drawer, "确认卸货回球", 0, -203, 310, 35, function() command("recall", { unload = true }) end)
end
function Radial:Back()
    if not self.drawer then return false end
    self.drawer:Kill()
    self.drawer = nil
    if self.lastfocus and self.lastfocus.inst:IsValid() then self.lastfocus:SetFocus() end
    return true
end
return Radial
