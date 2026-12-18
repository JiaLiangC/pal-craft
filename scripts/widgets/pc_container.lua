local UI = require("palcraft/forgeui")
local network = require("palcraft/network")
local M = {}
function M.Decorate(window, inst, _, spec)
    local bg = window.bgimage
    if not bg or not spec then return end
    bg:SetSize(spec.width, spec.height)
    UI.Label(bg, spec.title or "伙伴容器", 24, 0, spec.height / 2 - 43, spec.width - 55, 36)
    if spec.icon == "sphere_full" then
        UI.Label(bg, "九格球袋 · 点球放出 / 收回伙伴", 16, 0, -spec.height / 2 + 32, spec.width - 35, 28, UI.colors.muted)
    elseif spec.icon == "nursery" then
        UI.Label(bg, "双亲 + 蜂蜜 / 蜂王浆 · 开孵锁果", 16, 0, -spec.height / 2 + 35, spec.width - 35, 28, UI.colors.muted)
    end
end
function M.AttachNative(window, inst)
    if not inst or (inst.prefab ~= "fish_box" and inst.prefab ~= "treasurechest" and inst.prefab ~= "dragonflychest" and inst.prefab ~= "icebox" and inst.prefab ~= "saltbox" and inst.prefab ~= "pc_pal_supply_crate") then return end
    if window.pc_native_buttons then window.pc_native_buttons:Kill() end
    local root = window:AddChild(require("widgets/widget")("NativeWarehouseTools"))
    window.pc_native_buttons = root
    local bg = window.bgimage
    local height = bg and bg.GetSize and select(2, bg:GetSize()) or 260
    local bottom = bg and bg:GetPosition().y or 0
    root:SetPosition(0, bottom - height/2 - 17)
    UI.Card(root, 0, 0, 314, 41, "dark")
    local authorized = inst._pc_authorized and inst._pc_authorized:value() or false
    local function context() return { base_id = inst._pc_base and inst._pc_base:value() or nil } end
    UI.Button(root, "改名", -77, 0, 140, 28, function()
        if root.rename then root.rename:Kill() root.rename = nil return end
        local drawer = root:AddChild(require("widgets/widget")("WarehouseRename"))
        root.rename = drawer
        UI.Frame(drawer, 0, -59, 320, 88)
        local edit = drawer:AddChild(require("widgets/textedit")(BODYTEXTFONT, 19, ""))
        edit:SetPosition(-42, -54)
        edit:SetRegionSize(210, 30)
        edit:SetTextLengthLimit(32)
        edit:SetIdleTextColour(unpack(UI.colors.cream))
        edit:SetEditTextColour(unpack(UI.colors.cream))
        edit:SetFocus()
        edit:SetEditing(true)
        UI.Button(drawer, "保存", 111, -54, 70, 30, function()
            if network.Request("warehouse_rename", context(), { box_guid = inst.GUID, name = edit:GetString() }, { key = "box_guid", entity = inst }) then drawer:Kill() root.rename = nil end
        end)
    end)
    UI.Button(root, authorized and "撤销授权仓" or "设为授权仓", 77, 0, 140, 28, function()
        network.Request("warehouse_authorize", context(), { box_guid = inst.GUID, enabled = not (inst._pc_authorized and inst._pc_authorized:value()) }, { key = "box_guid", entity = inst })
    end, false, "仅营地成员能授权；原版箱子的开关与取物方式照常。", authorized and "danger" or "primary")
    if window._pc_native_refresh then window.inst:RemoveEventCallback("pc_warehouse_dirty", window._pc_native_refresh, window._pc_native_inst) end
    window._pc_native_inst = inst
    window._pc_native_refresh = function() M.AttachNative(window, inst) end
    window.inst:ListenForEvent("pc_warehouse_dirty", window._pc_native_refresh, inst)
end
function M.Install(env)
    env.AddClassPostConstruct("widgets/containerwidget", function(window)
        local open, close = window.Open, window.Close
        window.Open = function(self, container, ...)
            local result = open(self, container, ...)
            M.AttachNative(self, container)
            return result
        end
        window.Close = function(self, ...)
            if self.pc_native_buttons then self.pc_native_buttons:Kill() self.pc_native_buttons = nil end
            if self._pc_native_refresh then self.inst:RemoveEventCallback("pc_warehouse_dirty", self._pc_native_refresh, self._pc_native_inst) self._pc_native_refresh = nil end
            return close(self, ...)
        end
    end)
end
return M
