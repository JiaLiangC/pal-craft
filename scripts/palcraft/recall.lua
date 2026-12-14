local M = {}

function M.Manifest(pet)
    local c, slots = pet.components, {}
    for _, source in ipairs({ c.inventory and c.inventory.itemslots or {}, c.container and c.container.slots or {} }) do
        for _, item in pairs(source) do
            if item:IsValid() then
                local stack = item.components.stackable
                slots[#slots+1] = item.GUID .. ":" .. (stack and stack:StackSize() or 1)
            end
        end
    end
    table.sort(slots)
    return #slots, table.concat(slots, ",")
end

local function unload(player, pet)
    local c, inventory = pet.components, player.components.inventory
    local count = 0
    for _, src in ipairs({ c.inventory, c.container }) do
        local pending = {}
        for _, item in pairs(src.itemslots or src.slots or {}) do pending[#pending+1] = item end
        for _, item in ipairs(pending) do
            local n = item.components.stackable and item.components.stackable:StackSize() or 1
            if item:IsValid() and inventory:CanAcceptCount(item, n) >= n then
                local moved = src:RemoveItem(item, true)
                if moved then
                    if inventory:GiveItem(moved) then count = count + 1
                    elseif moved:IsValid() and not moved.components.inventoryitem.owner then src:GiveItem(moved) end
                end
            end
        end
    end
    local remaining = M.Manifest(pet)
    return "转入背包 " .. count .. " 格。" .. (remaining == 0 and "可以收纳伙伴了。" or "还有 " .. remaining .. " 格，请腾出空间。")
end

function M.Resolve(player, serial, op)
    local request = player._pc_recall
    if not request or serial ~= request.serial then return end
    player._pc_recall = nil
    if op == "cancel" then return end
    local pet, capture = request.pet, request.capture
    if GetTime() > request.until_time or not capture.inst:IsValid() or not capture:IsHeldBy(player)
        or capture.record or capture._flight or not require("palcraft/rules").Target(player, pet)
        or not pet.components.pal_companion or pet.components.pal_companion.owner ~= player.userid
        or player:GetDistanceSqToInst(pet) > require("palcraft/tuning").THROW_RANGE ^ 2 then
        return "请靠近伙伴，使用它的球再试。"
    end
    local _, current = M.Manifest(pet)
    if current ~= request.manifest then return "货物已变化，请重新确认。" end
    if op == "unload" then return unload(player, pet) end
    if op == "drop" then capture:Throw(player, pet, request.manifest) end
end

function M.Install(env)
    local ns = env.modname
    function M.Ask(player, pet, capture, loads, manifest, replace)
        player._pc_recall_seq = ((player._pc_recall_seq or 0) + 1) % 100000
        local serial = player._pc_recall_seq
        player._pc_recall = { pet = pet, capture = capture, serial = serial, manifest = manifest, until_time = GetTime()+30 }
        player:DoTaskInTime(30, function()
            if player._pc_recall and player._pc_recall.serial == serial then player._pc_recall = nil end
        end)
        SendModRPCToClient(CLIENT_MOD_RPC[ns].PC_RECALL_CONFIRM, player.userid, serial, pet.components.pal_career:Name(), loads, replace == true)
    end
    env.AddModRPCHandler(ns, "PC_RECALL_CHOICE", function(player, serial, op)
        if not player or not player:IsValid() then return end
        local message = M.Resolve(player, serial, op)
        if message and player.components.talker then player.components.talker:Say(message) end
    end)
    env.AddClientModRPCHandler(ns, "PC_RECALL_CONFIRM", function(serial, name, loads, replace)
        local dialog
        local function choice(text, op)
            return { text = text, cb = function()
                TheFrontEnd:PopScreen(dialog)
                SendModRPCToServer(MOD_RPC[ns].PC_RECALL_CHOICE, serial, op)
            end }
        end
        local message = replace and "正在使用空球补绑。收纳成功后，原来的球会失效。" or ""
        local options = {}
        if loads > 0 then
            message = message .. "还有 " .. loads .. " 格货物。先卸货会转入背包，伙伴留在外面。直接收纳会把货物留在脚下。"
            options[#options+1] = choice("先卸货", "unload")
        end
        options[#options+1] = choice(loads > 0 and "落地并收纳" or "补绑并收纳", "drop")
        options[#options+1] = choice("取消", "cancel")
        dialog = require("screens/redux/popupdialog")("收纳 " .. name .. "？", message, options)
        TheFrontEnd:PushScreen(dialog)
    end)
end
return M
