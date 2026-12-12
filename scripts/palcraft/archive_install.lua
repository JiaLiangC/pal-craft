local UI = require("palcraft/forgeui")
local json = require("json")

return function(env)
    local namespace = env.modname
    local title = "伙伴收藏箱"
    STRINGS.NAMES.PC_PAL_ARCHIVE = title
    STRINGS.RECIPE_DESC.PC_PAL_ARCHIVE = "收纳装载球，标星、锁定和比较伙伴。"
    STRINGS.CHARACTERS.GENERIC.DESCRIBE.PC_PAL_ARCHIVE = "每只伙伴都有自己的藏位。"
    STRINGS.ACTIONS.PC_ARCHIVE = "查看伙伴收藏"
    env.AddRecipe2("pc_pal_archive", {
        env.Ingredient("boards", 3), env.Ingredient("papyrus", 2), env.Ingredient("goldnugget", 2),
    }, TECH.SCIENCE_TWO, { placer = "pc_pal_archive_placer", atlas = UI.atlas, image = UI.tex("book") }, { "STRUCTURES" })

    local serial, partial = 0, nil
    local function send(player, snapshot, open)
        local data = json.encode(snapshot)
        serial = (serial + 1) % 1000000
        local total = math.ceil(#data / 24000)
        for i = 1, total do
            SendModRPCToClient(CLIENT_MOD_RPC[namespace].PC_ARCHIVE_PANEL, player.userid,
                data:sub((i - 1) * 24000 + 1, i * 24000), open, serial, i, total)
        end
    end
    local function act(doer, inst)
        local box = inst and inst.components.pal_archive
        if not box or not box:CanUse(doer) then
            if doer.components.talker then doer.components.talker:Say("请在自己的收藏箱旁查看。") end
            return false
        end
        doer._pc_archive_open = inst
        inst.AnimState:PlayAnimation("open")
        inst.AnimState:PushAnimation("idle", true)
        if inst._pc_archive_lid then inst._pc_archive_lid:Cancel() end
        inst._pc_archive_lid = inst:DoTaskInTime(2, function(item)
            item.AnimState:PlayAnimation("closed", true)
            item._pc_archive_lid = nil
        end)
        send(doer, box:Snapshot(doer), true)
        return true
    end
    local open = env.AddAction("PC_ARCHIVE", STRINGS.ACTIONS.PC_ARCHIVE, function(action)
        return act(action.doer, action.target)
    end)
    open.rmb, open.distance, open.priority = true, 3, 6
    env.AddComponentAction("SCENE", "pal_archive", function(_, player, actions, right)
        if right and not player:HasTag("playerghost") then actions[#actions + 1] = open end
    end)
    for _, graph in ipairs({ "wilson", "wilson_client" }) do
        env.AddStategraphActionHandler(graph, ActionHandler(open, "doshortaction"))
    end

    env.AddModRPCHandler(namespace, "PC_ARCHIVE_REQUEST", function(player, boxid, op, key)
        if not player or not player:IsValid() or not player.userid then return end
        local inst = player._pc_archive_open
        local box = inst and inst:IsValid() and inst.components.pal_archive
        if not box or box.id ~= boxid then return end
        if op == "close" then player._pc_archive_open = nil return end
        if not box:CanUse(player) then
            player._pc_archive_open = nil
            return send(player, { closed = true, id = boxid }, false)
        end
        if op == "ping" then return end
        if (player._pc_archive_next or 0) > GetTime() then return end
        player._pc_archive_next = GetTime() + .12
        local message
        if op ~= "refresh" then
            local _, result = box:Act(player, op, key)
            message = result
        end
        send(player, box:Snapshot(player, message), false)
    end)
    local function submit(boxid, op, key)
        SendModRPCToServer(MOD_RPC[namespace].PC_ARCHIVE_REQUEST, boxid, op, key or "")
    end
    env.AddClientModRPCHandler(namespace, "PC_ARCHIVE_PANEL", function(chunk, opening, seq, index, total)
        if type(chunk) ~= "string" or #chunk > 24000 or type(total) ~= "number" or total > 12 then return end
        if index == 1 then partial = { seq = seq, chunks = {} } end
        if not partial or partial.seq ~= seq or index ~= #partial.chunks + 1 then return end
        partial.chunks[index] = chunk
        if index ~= total then return end
        local ok, data = pcall(json.decode, table.concat(partial.chunks))
        partial = nil
        if not ok or type(data) ~= "table" or not TheFrontEnd then return end
        local screen = TheFrontEnd:GetActiveScreen()
        if screen and screen.name == "PalCraftArchive" and screen.snapshot.id == data.id then
            if data.closed then TheFrontEnd:PopScreen(screen) else screen:UpdateSnapshot(data) end
        elseif opening and data.entries then
            TheFrontEnd:PushScreen(require("screens/pcarchivescreen")(data, submit))
        end
    end)
end
