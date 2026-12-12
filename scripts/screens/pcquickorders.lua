local Screen = require("widgets/screen")
local Widget = require("widgets/widget")
local ImageButton = require("widgets/imagebutton")
local Portrait = require("widgets/pcportrait")
local UI = require("palcraft/forgeui")
local C = UI.colors

local Orders = Class(Screen, function(self, data, send)
    Screen._ctor(self, "PalCraftOrders")
    local root = self:AddChild(Widget("Orders"))
    root:SetHAnchor(ANCHOR_MIDDLE)
    root:SetVAnchor(ANCHOR_MIDDLE)
    root:SetScaleMode(SCALEMODE_PROPORTIONAL)
    UI.Image(root, "frame", 0, 0, 690, 507)
    local species = require("palcraft/species").Get(data.species)
    local anchor = root:AddChild(Widget("Portrait"))
    anchor:SetPosition(-242, 158)
    anchor:AddChild(Portrait(species, 98, 98))
    UI.Label(root, data.name .. "  /  " .. species.name, 26, -30, 203, 324, 35, C.gold)
    UI.Label(root, data.duty .. "  ·  " .. data.status, 18, 26, 162, 466, 40, C.teal)
    UI.Label(root, "生命 " .. data.hp .. "    饱食 " .. data.hunger .. "    理智 " .. data.sanity ..
        "    随行 " .. data.followers .. "/" .. data.slots, 18, 26, 122, 470)
    local rows = {}
    local function add(op, title, icon, tip)
        rows[#rows + 1] = { op, title, icon, tip }
    end
    add("follow", "跟我走", "paw", "离开基地编制，跟随你一起冒险")
    add("stay", "原地待命", "bed", "停止手头工作，保留驻守岗位")
    add("resume", "恢复", "workpost", "恢复原有工作；没有基地时恢复随行")
    if data.stationed then add("home", "回家待命", "terminal", "走回所属监工台，抵达后待命")
    else add("station", "加入基地", "terminal", "加入附近有空位的基地") end
    if species.skills.chop then add("chop", "砍一棵树", "chop", "砍最近的成熟树，跳过禁伐区，木材留在原地") end
    if species.skills.haul then add("haul", "把木材捡来", "haul", "将地上的木头或树种送到你脚边") end
    if data.bag then add("bag", "打开驮包", "cargo", "收球前记得卸货") end
    local tex = UI.tex("banner")
    local function button(x, y, width, title, icon, action)
        local button = root:AddChild(ImageButton(UI.atlas, tex, tex, tex, tex, tex))
        button:ForceImageSize(width, 52)
        button:SetPosition(x, y)
        button.scale_on_focus = false
        if icon then UI.Image(button, icon, 30 - width / 2, 0, 31) end
        UI.Label(button, title, 21, icon and 12 or 0, 0, width - 35, 42, C.cream)
        button:SetOnClick(action)
        return button
    end
    for i, row in ipairs(rows) do
        local op = row[1]
        local b = button(i % 2 == 1 and -143 or 143, 57 - math.floor((i-1)/2)*66, 270, row[2], row[3],
            function() TheFrontEnd:PopScreen(self) send(op) end)
        b:SetTooltip(row[4])
    end
    button(242, 203, 92, "关闭", nil, function() TheFrontEnd:PopScreen(self) end)
    UI.Label(root, (species.skills.chop or species.skills.haul) and "临时指令只找附近 4 格的目标，完成后恢复原安排。"
        or "在监工台安排长期工作。空球右键伙伴可收纳。", 18, 0, -180, 600, 42, C.muted)
    UI.Label(root, "收球时货物会掉在伙伴脚边，请先卸货。", 17, 0, -213, 600, 28, C.gold)
end)
function Orders:OnControl(control, down)
    if Orders._base.OnControl(self, control, down) then return true end
    if not down and (control == CONTROL_CANCEL or control == CONTROL_PAUSE) then
        TheFrontEnd:PopScreen(self)
        return true
    end
end
return Orders
