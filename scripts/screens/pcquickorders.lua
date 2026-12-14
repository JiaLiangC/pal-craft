local Screen = require("widgets/screen")
local Widget = require("widgets/widget")
local ImageButton = require("widgets/imagebutton")
local Portrait = require("widgets/pcportrait")
local UI = require("palcraft/forgeui")
local catalog = require("palcraft/career_data")
local network = require("palcraft/network")
local C = UI.colors

local Orders = Class(Screen, function(self, data, send)
    Screen._ctor(self, "PalCraftOrders")
    local root = self:AddChild(Widget("Orders"))
    root:SetHAnchor(ANCHOR_MIDDLE)
    root:SetVAnchor(ANCHOR_MIDDLE)
    root:SetScaleMode(SCALEMODE_PROPORTIONAL)
    UI.Image(root, "frame", 0, 0, 740, 542)
    local species = require("palcraft/species").Get(data.species)
    local anchor = root:AddChild(Widget("Portrait"))
    anchor:SetPosition(-242, 158)
    anchor:AddChild(Portrait(species, 98, 98))
    UI.Label(root, data.name .. "  /  " .. species.name, 26, -30, 203, 324, 35, C.gold)
    UI.Label(root, data.duty .. "  ·  " .. data.status, 18, 26, 162, 466, 40, C.teal)
    UI.Label(root, "生命 " .. data.hp .. "    饱食 " .. data.hunger .. "    理智 " .. data.sanity ..
        "    随行 " .. data.followers .. "/" .. data.slots, 18, 26, 122, 470)
    local tex = UI.tex("banner")
    local function button(parent, x, y, width, title, icon, action, tip, reason)
        local button = parent:AddChild(ImageButton(UI.atlas, tex, tex, tex, tex, tex))
        button:ForceImageSize(width, 44)
        button:SetPosition(x, y)
        button.scale_on_focus = false
        if icon then UI.Image(button, icon, 30 - width / 2, 0, 31) end
        UI.Label(button, title, 19, icon and 14 or 0, 0, width - (icon and 43 or 10), 39, reason and C.muted or C.cream)
        if not reason then button:SetOnClick(action) end
        UI.Available(button, not reason, reason or tip)
    end
    button(root, 253, 203, 102, "关闭", nil, function() TheFrontEnd:PopScreen(self) end, "关闭伙伴指令")
    local blocked = data.blocked or {}
    local function issue(op, value)
        return function()
            TheFrontEnd:PopScreen(self)
            local picking = op == "area" or op == "collect"
            if data.home and (picking or op == "bag") then
                local screen = TheFrontEnd:GetActiveScreen()
                if screen and screen.name == "PalCraftManagement" then TheFrontEnd:PopScreen(screen) end
            end
            if picking then
                data.area_kind = op == "area" and "chop" or "haul"
                network.PickArea(data)
            else send(op, value) end
        end
    end
    local function render(menu, page)
        local work = menu ~= nil
        if self.actions then self.actions:Kill() end
        local container = root:AddChild(Widget("OrderChoices"))
        self.actions, self.work = container, work
        local rows = {}
        local function add(op, title, icon, tip, value, disabled)
            local fn = op == "choices" and function() render(value, 1) end or issue(op, value)
            rows[#rows + 1] = { title, icon, fn, tip, disabled or blocked[op] }
        end
        if menu == "jobs" then
            for _, role in ipairs(catalog.Roles) do
                if species.skills[role] then
                    add("duty", "专职 · " .. catalog.RoleNames[role], role, "只做这项工作，保留已选范围", role)
                end
            end
            add("auto", "自动分工", "terminal", "按需派工，保留工作范围和住所")
            add("choices", "只改工作范围", "workpost", "选基地或木牌，不改分工。", "range")
        elseif menu == "range" then
            add("clear_area", data.zone_id and "基地范围" or "当前 · 基地范围", "terminal",
                "回到基地范围工作，保留分工", data.zone_id, not data.zone_id and "当前已在基地范围工作。" or nil)
            for _, zone in ipairs(data.sites or {}) do
                local active = data.zone_id == zone.id
                local detail = zone.name .. " · " .. zone.location .. " " .. zone.distance .. " 格，半径 " .. zone.radius .. " 格"
                add("site", (active and "当前 · " or "范围 · ") .. zone.name, "workpost",
                    detail, zone.id, active and ("已选 " .. detail) or nil)
            end
        elseif menu == "temporary" then
            if species.skills.chop then
                add("chop", "砍一棵树", "chop", "只砍附近 4 格的成熟树，木头留在树旁")
                add("area", "指定林区", "chop", "临时砍伐选区内最多 8 棵成熟树，木头留在原地")
            end
            if species.skills.haul then
                add("haul", "把木材捡来", "haul", "捡起附近 4 格的一叠木头或树种，送到你脚边")
                add("collect", "指定拾取区", "cargo", "从选定区域捡一叠木头或树种，送到你脚边")
            end
        else
            add("choices", "安排工作", "workpost", "更换长期工种或派到已绑定的工作区", "jobs", blocked.duty)
            add("follow", species.skills.guard and "随行护卫" or "跟我走", "paw", "离开驻守编制，跟随你一起冒险")
            if data.paused then add("resume", "恢复原安排", "workpost", "结束待命、临时指令或主动休养")
            else add("stay", "原地待命", "bed", "暂停工作并留在原地，保留岗位") end
            if data.bag then add("bag", "打开驮包", "cargo", "查看或卸下货物") end
            if species.skills.chop or species.skills.haul then
                add("choices", "临时任务", "cargo", "就近砍树、拾取或选择临时范围，完成后恢复原安排。", "temporary")
            end
            if species.skills.guard then
                add("duty", "守卫营地", "guard", "改派为营地守卫，按出勤消耗战备", "guard")
                add("escort", "护送搬运伙伴", "guard", "改派为营地守卫，优先护送正在运货的伙伴", nil, blocked.duty)
            end
            if data.stationed then add("home", "回家待命", "terminal", "走回所属监工台，抵达后待命")
            else add("station", "加入基地", "terminal", "加入附近有空位的基地") end
            add("feed", "喂一份饲料", "ration", "从随身物品中取 1 份伙伴饲料")
            add("rest", "去休养", "bed", "去住处休养，恢复后自动继续原来的安排")
        end
        local count = work and 8 or 10
        local pages = math.ceil(#rows / count)
        for i = 1, count do
            local row = rows[(page - 1) * count + i]
            if row then
                button(container, i % 2 == 1 and -160 or 160, 65 - math.floor((i - 1) / 2) * 56, 308,
                    row[1], row[2], row[3], row[4], row[5])
            end
        end
        if work then
            self.back = function() render(menu == "range" and "jobs" or nil, 1) end
            button(container, -160, -165, 246, "上一步", nil, self.back, "不更改工作安排")
            if pages > 1 then
                for _, d in ipairs({-1, 1}) do
                    local next_page = (page - 1 + d) % pages + 1
                    button(container, 160 + d * 86, -165, 64, d < 0 and "<" or ">", nil,
                        function() render(menu, next_page) end, d < 0 and "上一页" or "下一页")
                end
                UI.Label(container, page .. " / " .. pages, 18, 160, -165, 94)
            end
        end
        local hint = menu == "range" and "选定后立即切换范围，保留原分工。新木牌请在监工台绑定。"
            or menu == "temporary" and "临时指令只做一次，保留原来的分工和范围。"
            or work and "选择工作后立即生效，保留原范围。要一起设置请到监工台。"
            or "收球前先卸货。长期派工选「安排工作」，临时指令不改岗位。"
        UI.Label(container, hint, 17, 0, -222, 650, 35, C.gold)
    end
    render(nil, 1)
end)
function Orders:OnControl(control, down)
    if Orders._base.OnControl(self, control, down) then return true end
    if not down and (control == CONTROL_CANCEL or control == CONTROL_PAUSE) then
        if self.work then self.back() else TheFrontEnd:PopScreen(self) end
        return true
    end
end
return Orders
