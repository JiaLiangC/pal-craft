local Widget = require("widgets/widget")
local UI = require("palcraft/forgeui")
local network = require("palcraft/network")
local C = UI.colors
local Radial = Class(Widget, function(self, data, submit, close)
    Widget._ctor(self, "CompanionFourQuadrants")
    self.data, self.submit, self.close = data, submit, close
    UI.Image(self, "ui_radial_ring", 0, 0, 222):SetTint(.65,.55,.4,.94)
    UI.Seal(self, 0, 0, 90)
    local face = self:AddChild(require("widgets/pcportrait")(data.record or data, 76))
    face:SetPosition(0, 4)
    UI.Card(self, 0, -42, 144, 26, "dark")
    UI.Label(self, (data.name or "伙伴") .. " Lv." .. (data.level or 1), 15, 0, -42, 136, 24, C.cream_light)
    local function command(action, args)
        if submit then submit(action, args or {})
        else network.Request(action, { pal_id = data.id, base_id = data.home or data.base_id }, args or {}) end
        if close then close() end
    end
    self.buttons = {
        UI.Medallion(self,"chop",0,119,data.garden and "花艺派工" or "派工拾荒",function() self:Drawer("work",command) end),
        UI.Medallion(self,"heart",-119,0,"互动",function() self:Drawer("interact",command) end),
        UI.Medallion(self,"book",119,0,"详情",function() command("open_profile") end),
        UI.Medallion(self,"sphere",0,-108,"随行收回",function() self:Drawer("follow",command) end),
    }
    self:StartUpdating()
    self.command = command
end)
function Radial:OnUpdate(dt)
    for _, node in ipairs(self.buttons) do node:Highlight(node.pc_focus,dt) end
end
function Radial:Drawer(kind, command)
    if self.drawer then self.drawer:Kill() end
    self.lastfocus = TheFrontEnd:GetFocusWidget()
    local root = self:AddChild(Widget("RadialOptions"))
    self.drawer = root
    UI.Card(root, 0, -221, 330, 98, "dark")
    local data, rows = self.data
    if kind == "work" then
        rows = { { "跟着拾荒 · 主人 10 格圈", "scavenge" }, { "去监工台快速派工", "open_management", nil, not (data.base_id or data.home) and "先建好监工台。" or nil } }
        if data.garden then rows[1] = { "花谱 · 种花与维护", "garden" } end
    elseif kind == "interact" then rows = { { "摸摸它", "pet" }, { "打开驮包", "bag", nil, not data.bag and "这位伙伴没有驮包。" or nil } }
    else
        rows = { { data.following and "原地待命" or "跟我走", data.following and "stay" or "follow" }, { "卸货后收回球内", "recall", { unload = true }, data.fighting and "战斗中不能收回球内。" or nil } }
    end
    for i, row in ipairs(rows) do
        UI.Button(root, row[1], 0, -199 - (i - 1) * 40, 302, 34, not row[4] and function()
            if row[2] == "garden" then
                if self.close then self.close() end
                require("palcraft/field_order").OpenGarden(data)
            elseif row[2] == "recall" and (data.cargo_count or 0) > 0 then self:ConfirmRecall(command)
            else command(row[2], row[3]) end
        end or nil, false, row[4], "dark")
    end
end
function Radial:ConfirmRecall(command)
    if self.drawer then self.drawer:Kill() end
    self.drawer = self:AddChild(Widget("UnloadPreview"))
    UI.Card(self.drawer, 0, -221, 356, 104, "dark")
    UI.Label(self.drawer, "先卸下 " .. (self.data.cargo_count or 0) .. " 件货物再收回？", 18, 0, -198, 332, 37, C.cream_light)
    UI.Button(self.drawer, "确认卸货回球", 0, -245, 310, 35, function() command("recall", { unload = true }) end)
end
function Radial:Back()
    if not self.drawer then return false end
    self.drawer:Kill()
    self.drawer = nil
    if self.lastfocus and self.lastfocus.inst:IsValid() then self.lastfocus:SetFocus() end
    return true
end
return Radial
