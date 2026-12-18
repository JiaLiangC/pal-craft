local Widget = require("widgets/widget")
local UI = require("palcraft/forgeui")
local colors = { bonus = { .35, .64, .40, .85 }, hidden = { .80, .64, .31, .82 }, conflict = { .76, .31, .27, .85 } }
local pairs_by_prefab = {
    cookpot = { icebox = { "aroma_kitchen", 4 }, treasurechest = { "aroma_kitchen", 4 } },
    beebox = { farm_soil = { "bee_garden", 5 }, flower = { "bee_garden", 5 } },
    pc_shadow_spa = { pc_pal_bed_improved = { "recovery_court", 4 } },
    pc_dark_terminal = { treasurechest = { "logistics_hub", 5 }, dragonflychest = { "logistics_hub", 5 } },
    pc_pal_furnace = { treasurechest = { "hearth_workshop", 4 }, pc_pal_bed = { "conflict", 2.5 }, pc_pal_bed_improved = { "conflict", 2.5 } },
    pc_pal_workpost = { treasurechest = { "golden_forest", 4 }, dragonflychest = { "golden_forest", 4 } },
}
local function position(inst)
    local x, _, z = inst.Transform:GetWorldPosition()
    return { x = x, z = z }
end
local Lines = Class(Widget, function(self)
    Widget._ctor(self, "DistrictGroundLines")
    self:SetClickable(false)
    self:SetHAnchor(ANCHOR_LEFT)
    self:SetVAnchor(ANCHOR_BOTTOM)
    self.pool, self.labels, self.discovered = {}, {}, {}
    self.mouse = TheInput:AddMouseButtonHandler(function(button, down)
        if button == MOUSEBUTTON_LEFT and down then
            local entity = TheInput:GetWorldEntityUnderMouse()
            if entity ~= self.selected then self.supplied, self.supplied_guid = nil, nil end
            self.selected = entity and entity:HasTag("structure") and entity or nil
        end
    end)
    self:StartUpdating()
end)
function Lines:SetLinks(links, discovered, guid)
    self.supplied = links
    self.supplied_guid = guid or self.selected and self.selected.GUID
    self.discovered = discovered or self.discovered
    self.next_refresh = nil
end
function Lines:Preview(inst)
    local origin, result = position(inst), {}
    local nearby = TheSim:FindEntities(origin.x, 0, origin.z, 20, nil, { "INLIMBO", "FX", "DECOR" })
    local prefab = (inst.prefab or ""):gsub("_placer$", "")
    for _, target in ipairs(nearby) do
        if target ~= inst and target:IsValid() then
            local rule = (pairs_by_prefab[prefab] or {})[target.prefab]
                or (pairs_by_prefab[target.prefab] or {})[prefab]
            if rule then
                local endpoint = position(target)
                local distance = math.sqrt((endpoint.x - origin.x) ^ 2 + (endpoint.z - origin.z) ^ 2) / 4
                if distance <= rule[2] then
                    local kind = rule[1] == "conflict" and "conflict" or self.discovered[rule[1]] and "bonus" or "hidden"
                    result[#result + 1] = { source = origin, target = endpoint, kind = kind,
                        text = kind == "hidden" and "待发现相性" or kind == "conflict" and "高温扰眠" or require("palcraft/strings").Districts[rule[1]].name }
                end
            end
        end
        if #result >= 8 then break end
    end
    return result
end
function Lines:Dot(index)
    local dot = self.pool[index]
    if dot then return dot end
    -- A local entity with no Network component cannot enter the world save.
    dot = CreateEntity()
    dot.entity:AddTransform()
    dot.entity:AddAnimState()
    dot.AnimState:SetBank("reticule")
    dot.AnimState:SetBuild("reticule")
    dot.AnimState:PlayAnimation("idle", true)
    dot.AnimState:SetOrientation(ANIM_ORIENTATION.OnGround)
    dot.AnimState:SetLayer(LAYER_BACKGROUND)
    dot.AnimState:SetSortOrder(3)
    dot.Transform:SetScale(.025, .025, .025)
    dot:AddTag("FX")
    dot.persists = false
    self.pool[index] = dot
    return dot
end
function Lines:Draw(links)
    local used, label_count = 0, 0
    local placed = {}
    for _, link in ipairs(links or {}) do
        local a, b, kind = link.source, link.target, link.kind
        if a and b and colors[kind] and type(a.x) == "number" and type(a.z) == "number" and type(b.x) == "number" and type(b.z) == "number" then
            local dx, dz = b.x - a.x, b.z - a.z
            local length = math.sqrt(dx * dx + dz * dz)
            local max_distance = kind == "conflict" and 10 or 20
            if length <= max_distance then
                local count = math.max(1, math.ceil(length / .22))
                for step = 0, count do
                    if used < 240 and (kind == "bonus" or math.floor(step / 4) % 2 == 0) then
                        used = used + 1
                        local dot = self:Dot(used)
                        dot.Transform:SetPosition(a.x + dx * step / count, .025, a.z + dz * step / count)
                        dot.AnimState:SetMultColour(unpack(colors[kind]))
                        dot:Show()
                    end
                end
                local text = kind == "hidden" and "待发现相性" or link.text or "相性加成"
                if not placed[text] then
                    local x, y = TheSim:GetScreenPos((a.x + b.x) / 2, .35, (a.z + b.z) / 2)
                    for _ = 1, label_count do
                        local clear = true
                        for _, pos in pairs(placed) do
                            if math.abs(x - pos.x) < 140 and math.abs(y - pos.y) < 28 then
                                y, clear = pos.y + 28, false
                            end
                        end
                        if clear then break end
                    end
                    placed[text] = { x = x, y = y }
                    label_count = label_count + 1
                    local label = self.labels[label_count]
                    if not label then
                        label = UI.Label(self, "", 18, 0, 0, 140, 28, UI.colors.paper, { font = HEADERFONT })
                        self.labels[label_count] = label
                    end
                    label:SetPosition(x, y)
                    label:SetString(text)
                    label:SetColour(unpack(colors[kind]))
                    label:Show()
                end
            end
        end
    end
    for index = used + 1, #self.pool do self.pool[index]:Hide() end
    for index = label_count + 1, #self.labels do self.labels[index]:Hide() end
end
function Lines:Bubble(entry)
    if not entry or type(entry.x) ~= "number" or type(entry.z) ~= "number" then return end
    if self.bubble then self.bubble:Kill() end
    self.bubble = self:AddChild(Widget("DistrictWorldBubble"))
    UI.Card(self.bubble, 0, 0, 300, 56, "strip")
    UI.Label(self.bubble, entry.text or "街区点亮！", 18, 0, 0, 278, 47)
    self.bubble_entry, self.bubble_until = entry, GetTime() + 5
end
function Lines:OnUpdate()
    local player = ThePlayer
    local hud = player and player.HUD
    local crafting = hud and hud.IsCraftingOpen and hud:IsCraftingOpen()
    if crafting then
        if not self.crafting then self:Draw({}) end
        if self.bubble then self.bubble:Hide() end
        self.crafting = true
        return
    elseif self.crafting then
        self.crafting, self.next_refresh = nil, nil
        if self.bubble then self.bubble:Show() end
    end
    if self.bubble then
        if GetTime() >= self.bubble_until then self.bubble:Kill() self.bubble = nil
        else
            local entry = self.bubble_entry
            local x, y = TheSim:GetScreenPos(entry.x, 1.7, entry.z)
            self.bubble:SetPosition(x, y)
        end
    end
    if self.next_refresh and GetTime() < self.next_refresh then return end
    self.next_refresh = GetTime() + .15
    local controller = player and player.components.playercontroller
    local target = controller and (controller.placer or controller.deployplacer) or self.selected
    if not player or not target or not target:IsValid() or TheFrontEnd:GetActiveScreen() ~= player.HUD then self:Draw({}) return end
    self:Draw(self.supplied and self.supplied_guid == target.GUID and self.supplied or self:Preview(target))
end
function Lines:OnDestroy()
    if self.mouse then self.mouse:Remove() end
    for _, entity in ipairs(self.pool) do if entity:IsValid() then entity:Remove() end end
    Lines._base.OnDestroy(self)
end
return Lines
