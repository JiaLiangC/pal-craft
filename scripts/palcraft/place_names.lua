local M = {}
local kinds = { pc_pal_workpost = "岗位牌", pc_pal_storage = "分类箱",
    pc_pal_supply_crate = "补给箱", treasurechest = "木箱", dragonflychest = "龙鳞箱" }

function M.Clean(value)
    if type(value) ~= "string" or #value > 36 or value:find("%c") then return nil end
    value = value:gsub("　", " "):match("^%s*(.-)%s*$")
    if value == "" then return nil end
    -- Reject truncated UTF-8 before the name reaches the JSON snapshot.
    local i = 1
    while i <= #value do
        local b, second = value:byte(i, i+1)
        local n = b < 128 and 1 or b < 194 and 0 or b < 224 and 2 or b < 240 and 3 or b < 245 and 4 or 0
        if n == 0 or i+n-1 > #value then return nil end
        for j = i+1, i+n-1 do
            if value:byte(j) < 128 or value:byte(j) > 191 then return nil end
        end
        if (b == 224 and second < 160) or (b == 237 and second >= 160)
            or (b == 240 and second < 144) or (b == 244 and second >= 144) then return nil end
        i = i+n
    end
    return value
end

function M.Name(component)
    local title = component.route_name or component.box_name
    return title or ((kinds[component.inst.prefab] or "仓库") .. " #" .. component.id:sub(-4))
end

function M.Short(text, limit)
    local n = 0
    for i in text:gmatch("()[^\128-\191]") do
        n = n + 1
        if n > limit then return text:sub(1, i-1) .. "…" end
    end
    return text
end

function M.Location(base, inst)
    local bx, _, bz = base.inst.Transform:GetWorldPosition()
    local x, _, z = inst.Transform:GetWorldPosition()
    local dx, dz = x-bx, z-bz
    if dx*dx + dz*dz < 1 then return "台旁" end
    local ns = math.abs(dz) < math.abs(dx)*.414 and "" or (dz > 0 and "北" or "南")
    local ew = math.abs(dx) < math.abs(dz)*.414 and "" or (dx > 0 and "东" or "西")
    return ns .. ew
end

function M.Sync(component)
    local label = component.inst._pc_place_name
    if label then label:set(M.Name(component)) end
end

function M.Install(inst)
    if not kinds[inst.prefab] then return end
    local original = inst.displaynamefn
    inst._pc_place_name = net_string(inst.GUID, "palcraft.place_name")
    inst.displaynamefn = function(item, ...)
        local label = item._pc_place_name:value()
        if label == "" then return original and original(item, ...) or STRINGS.NAMES[item.prefab:upper()] end
        return label
    end
    if TheWorld.ismastersim then
        local component = inst.components.pal_storage_owner or inst.components.pal_workplace
        if component then M.Sync(component) end
    end
end
return M
