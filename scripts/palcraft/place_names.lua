local M = {}
local kinds = { pc_pal_workpost = "岗位牌", icebox = "冰箱", saltbox = "盐盒",
    pc_pal_supply_crate = "补给箱", fish_box = "锡鱼宾（鱼仓）", treasurechest = "木箱", dragonflychest = "龙鳞箱" }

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
    local title = M.Clean(component.route_name) or M.Clean(component.box_name)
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

function M.CanRename(player, inst)
    if not require("palcraft/rules").AlivePlayer(player) or not inst or not inst:IsValid()
        or not kinds[inst.prefab] or inst:IsInLimbo() or inst:HasTag("burnt") then
        return nil, "目标已失效。"
    end
    if player:GetDistanceSqToInst(inst) > 4 ^ 2 then return nil, "请走近后再改名。" end
    local sign = inst.prefab == "pc_pal_workpost"
    local component = sign and inst.components.pal_workplace or inst.components.pal_storage_owner
    if not component then return nil, "目标已失效。" end
    local access = require("palcraft/access")
    local owner = component.builder or access.Owner(inst)
    if not owner and not sign then
        local base = access.BaseFor(inst, player.userid)
        owner = base and base.components.pal_base_terminal.owner
    end
    if not owner and sign and not component.builder and not component.base then
        return nil, "旧岗位牌没有归属，请在所属营地的监工台改名。"
    end
    if owner ~= player.userid then return nil, "请让建造者或所属营地的主人改名。" end
    return component
end

function M.SaveNearby(player, token, value)
    local request = player._pc_rename
    if not request or request.token ~= token then return end
    player._pc_rename = nil
    if value == nil then return end
    local component, reason = M.CanRename(player, request.inst)
    if not component then return reason end
    if component.id ~= request.id or M.Name(component) ~= request.label then
        return "名字已经变了，请重新右键确认。"
    end
    local name = M.Clean(value)
    if not name then return "名称不能为空，最多 12 个汉字。" end
    if request.inst.prefab == "pc_pal_workpost" then component.route_name = name
    else component.box_name = name end
    M.Sync(component)
    return "已改名为「" .. name .. "」。"
end

function M.RegisterAction(env)
    local ns = env.modname
    local action = env.AddAction("PC_RENAME_PLACE", "改名", function(act)
        local player, target = act.doer, act.target
        local component, reason = M.CanRename(player, target)
        if not component then
            if player.components.talker then player.components.talker:Say(reason) end
            return false
        end
        local token = ((player._pc_rename_seq or 0) + 1) % 100000
        player._pc_rename_seq = token
        local request = {token = token, inst = target, id = component.id, label = M.Name(component)}
        player._pc_rename = request
        player:DoTaskInTime(90, function()
            if player._pc_rename == request then player._pc_rename = nil end
        end)
        SendModRPCToClient(CLIENT_MOD_RPC[ns].PC_RENAME_PROMPT, player.userid, token,
            request.label, component.route_name or component.box_name or "")
        return true
    end)
    action.rmb, action.distance, action.priority = true, 2, 3
    local function collect(inst, doer, actions, right)
        if not right or not kinds[inst.prefab] or doer:HasTag("playerghost") or inst:HasTag("burnt") then return end
        local inventory = doer.replica and doer.replica.inventory
        if inventory and inventory:GetActiveItem() then return end
        actions[#actions+1] = action
    end
    env.AddComponentAction("SCENE", "pal_workplace", collect)
    env.AddComponentAction("SCENE", "pal_storage_owner", collect)
    env.AddModRPCHandler(ns, "PC_RENAME_SAVE", function(player, token, value)
        if not player or not player:IsValid() then return end
        local message = M.SaveNearby(player, token, value)
        if message and player.components.talker then player.components.talker:Say(message) end
    end)
    env.AddClientModRPCHandler(ns, "PC_RENAME_PROMPT", function(token, label, current)
        local dialog
        local function save()
            if TheFrontEnd:GetActiveScreen() ~= dialog then return end
            local name = M.Clean(dialog.edit_text:GetString())
            if not name then
                dialog.bg.body:SetString("请输入名称，最多 12 个汉字。")
                dialog.edit_text:SetEditing(true)
                return
            end
            dialog:Close()
            SendModRPCToServer(MOD_RPC[ns].PC_RENAME_SAVE, token, name)
        end
        dialog = require("screens/redux/inputdialog")("改名 · " .. label, {
            {text = "保存", cb = save},
            {text = "取消", cb = function() dialog:Close() end},
        }, true)
        dialog.edit_text:SetTextLengthLimit(36)
        dialog:OverrideText(current)
        dialog.edit_text.OnTextEntered = save
        TheFrontEnd:PushScreen(dialog)
        dialog.edit_text:SetEditing(true)
    end)
    return action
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
