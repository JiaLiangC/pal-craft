local C = require("palcraft/forgeui").colors

return function(self, data, area)
    local destination = area.destination and "收货箱已失效" or "基地自动入库"
    for _, box in ipairs(data.logistics.warehouses) do
        if box.id == area.destination then destination = box.name break end
    end
    self:Label("carryTitle", "谁来搬？", 25, -420, 154, 200, C.gold)
    self:Label("carryPath", area.name .. " → " .. destination, 20, 25, 154, 626, C.teal)
    self:Button("carryBack", "返回", 433, 154, 152, 37, function() self:PickCarrier(nil) end)
    local candidates = {}
    for _, pal in ipairs(data.pals) do
        if pal.has_haul and not (self.work_plan and self.work_plan.id == pal.id) then
            candidates[#candidates + 1] = pal
        end
    end
    if #candidates == 0 then
        self:Label("carryEmpty", "暂无其他搬运伙伴。可以先存货，或改为自己送回基地。", 21, 0, 0, 920)
    end
    local offset = self:Pager("carrier_page", candidates, 6, 0, -225)
    for i = 1, 6 do
        local pal = candidates[offset + i]
        if pal then
            local active = pal.station_id == area.id and pal.hauler
            local y = 96 - (i - 1) * 54
            local function assign()
                if active then
                    self:Confirm("解除" .. pal.name .. "的专职搬运？", "route_unassign", pal.id, area.id)
                elseif pal.station_id or pal.duty.mode ~= "auto" then
                    self:Confirm("将" .. pal.name .. "从原工作调到「" .. area.name .. "」专职搬运？", "route_assign", pal.id, area.id)
                else
                    self:Send("route_assign", pal.id, area.id)
                end
            end
            self:Button("carrier" .. i, pal.name .. " · " .. pal.species, -300, y, 390, 44,
                not pal.entry_block and assign or nil, active, "haul", pal.entry_block or pal.status)
            self:Label("carrierDetail" .. i, pal.entry_block or (active and "正在搬运，点此解除"
                or pal.station .. " · 载量 " .. pal.carry), 18, 192, y, 573, C.cream, 47)
        end
    end
end
