local M = { VERSION = 4, handlers = {}, listeners = {}, pending = {}, serial = 0 }
local json = require("json")
local S = require("palcraft/strings")
-- RPC payloads contain intent and identifiers only. W1/W2 retain authority over
-- costs, ownership, progress locks and atomic inventory/formation mutations.
M.Actions = {
    refresh = { "management", {} },
    capture_preview = { "management", { target_guid = "guid" } },
    terminal_upgrade = { "management", { route = "upgradeRoute", level = "count" } },
    skill_preset = { "management", { preset = "loadout" } },
    skill_replace = { "management", { slot = "slot", skill_id = "id", preset = "loadout?", book_guid = "guid?", mentor_id = "id?" } },
    gear_equip = { "management", { item_guid = "guid", gear_id = "id", box_id = "id?" } },
    gear_unequip = { "management", {} },
    evolve = { "management", { branch = "id", catalyst_guid = "guid?" } },
    ascend = { "management", { faction = "faction", catalyst_guid = "guid?" } },
    everstone = { "management", { enabled = "bool" } },
    pack_training = { "management", { actor = "guid" } },
    combat_order = { "combat", { order = "order", x = "coordinate?", z = "coordinate?", target_guid = "guid?" } },
    combat_strategy = { "combat", { strategy = "strategy" } },
    scavenge = { "quick", {} }, pet = { "quick", {} }, follow = { "quick", {} }, release = { "quick", {} },
    stay = { "quick", {} }, recall = { "quick", { unload = "bool" } }, bag = { "quick", {} }, feed = { "quick", {} },
    open_profile = { "management", {} }, open_management = { "management", {} },
    work_plan = { "management", { role = "id", area_id = "id", transport = "transport", box_id = "id?",
        carrier_id = "id?", source_id = "id?", destination_id = "id?", collector_id = "id?",
        previous_role = "id?", previous_area = "id?", previous_destination = "id?", previous_assignment = "id?" } },
    work_repeat = { "management", {} },
    work_preference = { "management", { role="id", previous="jobMode", mode="jobMode" } },
    production_preview = { "management", {} },
    wall_preview = { "management", {box_id="id",box_guid="guid"} },
    wall_repair = { "management", {box_id="id",box_guid="guid",token="id"} },
    replenishment = { "management", {item="id",target="count",revision="revision",order_id="id?"} },
    work_preview = { "management", {} },
    expedition_preview = { "management", { box_id="id", box_guid="guid", kind="tripKind", trips="slot" } },
    expedition_transfer = { "management", { box_id="id", box_guid="guid", kind="tripKind", trips="slot",
        direction="packDirection", token="id" } },
    guard_duty = { "management", { enabled="bool", post="guid?" } },
    supply_policy = { "management", { box_id="id", box_guid="guid", purpose="supplyPurpose", mode="supplyMode", limit="count" } },
    warehouse_authorize = { "management", { box_guid = "guid", box_id = "id?", enabled = "bool" } },
    warehouse_rename = { "management", { box_guid = "guid", name = "name" } },
    warehouse_limits = { "management", { box_id = "id", item = "id", minimum = "count", maximum = "count" } },
    warehouse_samples = { "management", { box_id = "id", samples = "ids" } },
    stock_preset = { "management", { preset = "preset", days = "days" } },
    tribute_pack = { "management", { category = "tribute" } },
    tribute_deliver = { "management", { crate_id = "id", carrier_id = "id" } },
    wanderer_adopt = { "management", { visitor_id = "id", method = "adopt", item_guid = "guid?" } },
    mentor_share = { "management", { pupil_id = "id", skill_id = "id", shared = "bool" } },
    mentor_authorize = { "management", { shared = "bool" } },
    squad_save = { "archive", { slot = "squad", members = "team" } },
    squad_swap = { "archive", { slot = "squad" } },
    archive_store = { "archive", { entry_id = "id" } }, archive_take = { "archive", { entry_id = "id" } },
    archive_refresh = { "archive", {} }, archive_close = { "archive", {} },
    nursery_start = { "management", { plan = "revision", parent1 = "id", parent2 = "id", advanced = "bool", shared = "bool", rainbow = "bool", trait1 = "id?", trait2 = "id?" } },
    vein_maintain = { "management", { vein_id = "id" } },
    revive = { "management", { state = "revival" } },
    preferences_get = { "preferences", {} },
    dnd = { "preferences", { mode = "dnd" } }, mute_pal = { "preferences", { id = "id", muted = "bool" } },
}
local enums = { upgradeRoute = {boss=true,industry=true}, faction = { shadow = true, lunar = true }, order = { protect = true, hold = true, focus = true, retreat = true },
    strategy = { normal = true, cautious = true }, transport = { self = true, relay = true, staff = true },
    loadout = { camp = true, adventure = true },
    preset = { pioneer = true, winter = true, expedition = true }, tribute = { timber = true, meals = true, honey_ore = true },
    adopt = { meal = true, visit = true }, dnd = { normal = true, urgent = true, silent = true } }
enums.supplyPurpose = {guard=true,adventure=true}
enums.supplyMode = {off=true,manual=true,auto=true}
enums.jobMode = {priority=true,spare=true,blocked=true}
enums.tripKind = {short=true,hunt=true,rift=true}
enums.packDirection = {pack=true,unpack=true}
enums.revival = {lost=true,ready=true}
local function valid(kind, value)
    if kind:sub(-1) == "?" then
        if value == nil then return true end
        kind = kind:sub(1, -2)
    end
    if kind == "bool" then return type(value) == "boolean" end
    if kind == "id" or kind == "name" then
        return type(value) == "string" and #value > 0 and #value <= (kind == "name" and 96 or 80)
            and not value:find("[%z\1-\31]") and (kind == "name" or not value:find("[^%w_:%-%.]"))
    end
    if kind == "ids" or kind == "team" then
        if type(value) ~= "table" or #value > (kind == "team" and 3 or 24) then return false end
        local seen, count = {}, 0
        for index, id in pairs(value) do
            count = count + 1
            if type(index) ~= "number" or index % 1 ~= 0 or index < 1 or index > #value
                or not valid("id", id) or seen[id] then return false end
            seen[id] = true
        end
        return count == #value
    end
    if enums[kind] then return type(value) == "string" and enums[kind][value] == true end
    if type(value) ~= "number" or value ~= value or value == math.huge or value == -math.huge then return false end
    if kind == "coordinate" then return math.abs(value) <= 100000 end
    if value % 1 ~= 0 then return false end
    if kind == "revision" then return value >= 1 and value <= 4294967295 end
    if kind == "slot" or kind == "squad" then return value >= 1 and value <= 3 end
    if kind == "days" then return value == 3 or value == 5 or value == 15 end
    return value >= 0 and value <= (kind == "guid" and 4294967295 or 9999)
end
function M.Validate(action, args)
    local definition = M.Actions[action]
    if not definition or type(args) ~= "table" then return false end
    for key in pairs(args) do if not definition[2][key] then return false end end
    for key, kind in pairs(definition[2]) do if not valid(kind, args[key]) then return false end end
    if action == "warehouse_limits" and args.maximum < args.minimum then return false end
    if action == "replenishment" and (args.target>999 or args.target==0 and not args.order_id) then return false end
    if action == "guard_duty" and not args.enabled and args.post then return false end
    if action == "supply_policy" and (args.limit<1 or args.limit>20) then return false end
    if action == "terminal_upgrade" and (args.level<2 or args.level>5 or args.level==2 and args.route~="boss") then return false end
    if action == "nursery_start" and (args.parent1 == args.parent2 or not args.advanced and args.trait2) then return false end
    if action == "combat_order" then
        if args.order == "focus" and not args.target_guid then return false end
        if args.order == "hold" and (not args.x or not args.z) then return false end
    end
    return true
end
function M.Bind(action, handler)
    assert(M.Actions[action] and type(handler) == "function", "Unknown UI action or invalid handler")
    M.handlers[action] = handler
end
function M.Subscribe(owner, callback) M.listeners[owner] = callback end
function M.Unsubscribe(owner) M.listeners[owner] = nil end
function M.Forget(id)
    if id then M.pending[id] = nil end
end
local function emit(message)
    for _, callback in pairs(M.listeners) do callback(message) end
end
function M.Request(action, context, args, reference)
    context, args = context or {}, args or {}
    if not M.env or not M.Validate(action, args) then return false end
    local G, ns = M.env.GLOBAL, M.env.modname
    local rpc = G.MOD_RPC[ns] and G.MOD_RPC[ns]["PC_UI_" .. string.upper(action)]
    if not rpc then return false end
    M.serial = M.serial % 1000000000 + 1
    local request = { version = 4, request_id = M.serial, base_id = context.base_id or context.id,
        pal_id = context.pal_id, facility_id = context.facility_id, args = args }
    for _, key in ipairs({ "base_id", "pal_id", "facility_id" }) do
        if request[key] ~= nil and not valid("id", request[key]) then return false end
    end
    if reference then
        if type(reference) ~= "table" or type(reference.key) ~= "string"
            or M.Actions[action][2][reference.key] ~= "guid" and M.Actions[action][2][reference.key] ~= "guid?"
            or not reference.entity or not reference.entity:IsValid() then return false end
    end
    M.pending[request.request_id] = { action = action, time = G.GetTime() }
    for id, pending in pairs(M.pending) do if G.GetTime() - pending.time > 15 then M.pending[id] = nil end end
    if reference then
        -- Entity RPC parameters are translated by the engine between peer GUID spaces.
        G.SendModRPCToServer(rpc, json.encode(request), reference.key, reference.entity)
    else G.SendModRPCToServer(rpc, json.encode(request)) end
    return true, request.request_id
end
function M.Track(entry) require("palcraft/locator").Track(entry) end
function M.Preview(entry) require("palcraft/locator").Preview(entry) end

local function dispatch(player, action, request)
    if M.handlers[action] then return M.handlers[action](player, request) end
    local service = M.Actions[action][1]
    if service == "preferences" then
        local prefs = player._pc_ui_preferences or { mode = "normal", muted = {} }
        player._pc_ui_preferences = prefs
        if action == "dnd" then prefs.mode = request.args.mode
        elseif action == "mute_pal" then prefs.muted[request.args.id] = request.args.muted or nil end
        local society = TheWorld.components.pal_society
        if society then society.notifications[player.userid] = { mode = prefs.mode, muted = require("palcraft/logistics").Copy(prefs.muted) } end
        return { preferences = prefs }
    elseif service == "archive" then
        local box = player._pc_archive_open
        local archive = box and box:IsValid() and box.components.pal_archive
        if not archive or archive.id ~= request.facility_id or not archive:CanUse(player) then
            return { id = request.facility_id, closed = true, message = "请在自己的收藏箱旁操作。" }
        end
        if action == "archive_close" then player._pc_archive_open = nil return { id = archive.id, closed = true } end
        if action == "archive_refresh" then return archive:Snapshot(player) end
        local ok, reason = archive:Act(player, action, request.args)
        if not ok then return nil, reason end
        return archive:Snapshot(player)
    elseif service == "quick" then
        if action == "release" then
            local sphere = require("palcraft/sphere_bag").Find(player, function(item)
                local c = item.components.pal_capture
                return c.record and c.record.id == request.pal_id and c.record.owner == player.userid
            end)
            if not sphere then return nil, "SPHERE_REQUIRED" end
            local ok, why = sphere.components.pal_capture:Release(player)
            return ok and { message = "伙伴已放出" } or nil, why
        end
        local pet = require("palcraft/registry").Pal(request.pal_id)
        if not pet then return nil, "请靠近场上的伙伴。" end
        return { message = require("palcraft/quick").Handle(player, pet, action, request.args, request.base_id) }
    end
    local management = require("palcraft/management")
    -- The versioned command is also usable by W1/W2 as a single dispatcher.
    if management.HandleUI then return management.HandleUI(player, action, request) end
    if service == "combat" then
        local component = player.components.pal_combat
        if component and component.HandleUI then return component:HandleUI(player, action, request.args) end
        return nil, S.Messages.UNAVAILABLE
    end
    return management.Handle(player, request.base_id, action, request.pal_id or "", json.encode(request.args))
end

local function open_result(message)
    local G = M.env.GLOBAL
    local frontend = G.TheFrontEnd
    if not frontend then return end
    if message.capture_preview then require("widgets/pccompanionmark").CapturePreview(message.capture_preview) end
    if message.captured then
        local record = message.captured
        require("widgets/pccompanionmark").Captured(record.species, record.nickname, record)
    end
    if message.evolution_preview then
        local preview, choices, dialog = message.evolution_preview, {}
        for _, form in ipairs(preview.forms) do
            local selected = form
            choices[#choices + 1] = { text = form.name, cb = function()
                frontend:PopScreen(dialog)
                M.Request("evolve", { pal_id = preview.pal_id }, { branch = selected.id, catalyst_guid = preview.item_guid })
            end }
        end
        for _, faction in ipairs(preview.ascensions) do
            local selected = faction
            choices[#choices + 1] = { text = faction == "shadow" and "暗影升华" or "月亮升华", cb = function()
                frontend:PopScreen(dialog)
                M.Request("ascend", { pal_id = preview.pal_id }, { faction = selected, catalyst_guid = preview.item_guid })
            end }
        end
        choices[#choices + 1] = { text = "取消", cb = function() frontend:PopScreen(dialog) end }
        dialog = require("screens/redux/popupdialog")("进化预览", "确认后消耗对应材料，伙伴原地变身。", choices)
        frontend:PushScreen(dialog)
    end
    local screen = frontend:GetActiveScreen()
    local snapshot = message.snapshot
    if snapshot and snapshot.closed then
        if screen and screen.snapshot and screen.snapshot.id == snapshot.id
            and (screen.name == "PalCraftManagement" or screen.name == "PalCraftArchive") then frontend:PopScreen(screen) end
    elseif snapshot and screen and screen.UpdateSnapshot and screen.snapshot and screen.snapshot.id == snapshot.id
        and ((screen.name == "PalCraftManagement" and type(snapshot.pals) == "table")
        or (screen.name == "PalCraftArchive" and type(snapshot.entries) == "table")) then
        screen:UpdateSnapshot(snapshot)
        if message.open == "profile" and message.focus_pal then
            screen.selected_pal = message.focus_pal
            screen:Navigate("pals")
        end
    elseif message.open and snapshot then
        if message.open == "profile" or message.open == "management" then
            local page = message.open == "profile" and "pals" or message.focus_pal and "jobs" or "base"
            local next_screen = require("screens/palmanagementscreen")(snapshot, page)
            if message.focus_pal then
                next_screen.selected_pal = message.focus_pal
                if page == "jobs" then next_screen.work_plan = { id = message.focus_pal, step = 2 } end
                next_screen:Render()
            end
            frontend:PushScreen(next_screen)
        elseif message.open == "archive" then frontend:PushScreen(require("screens/pcarchivescreen")(snapshot)) end
    end
    emit(message)
end

function M.Install(env)
    if M.env then return end
    M.env = env
    local G, ns = env.GLOBAL, env.modname
    for action in pairs(M.Actions) do
        local name = action
        env.AddModRPCHandler(ns, "PC_UI_" .. string.upper(name), function(player, payload, reference_key, reference_entity)
            if not player or not player:IsValid() or not player.userid or player:HasTag("playerghost")
                or type(payload) ~= "string" or #payload > 4096 then return end
            local ok, request = pcall(json.decode, payload)
            if not ok or type(request) ~= "table" or request.version ~= 4 or not valid("guid", request.request_id) or request.request_id == 0
                or not M.Validate(name, request.args) then return end
            local client_reference
            if reference_key ~= nil then
                local kind = M.Actions[name][2][reference_key]
                if kind ~= "guid" and kind ~= "guid?" or type(reference_entity) ~= "table"
                    or not reference_entity.IsValid or not reference_entity:IsValid() or not reference_entity.GUID then return end
                client_reference = request.args[reference_key]
                request.args[reference_key] = reference_entity.GUID
            elseif reference_entity ~= nil then return end
            for _, key in ipairs({ "base_id", "pal_id", "facility_id" }) do
                if request[key] ~= nil and not valid("id", request[key]) then return end
            end
            for key in pairs(request) do
                if key ~= "version" and key ~= "request_id" and key ~= "base_id" and key ~= "pal_id" and key ~= "facility_id" and key ~= "args" then return end
            end
            local now = G.GetTime()
            local limits = player._pc_ui_limits or { next = {}, seen = {}, since = now, count = 0 }
            player._pc_ui_limits = limits
            if now - limits.since >= 1 then limits.since, limits.count = now, 0 end
            for id, time in pairs(limits.seen) do if now - time > 15 then limits.seen[id] = nil end end
            if limits.seen[request.request_id] then return end
            if limits.count >= 12 or (limits.next[name] or 0) > now then
                M.Reply(player, { version = 4, request_id = request.request_id, action = name, ok = false, message = S.Messages.BUSY })
                return
            end
            limits.count, limits.next[name], limits.seen[request.request_id] = limits.count + 1, now + .15, now
            local success, result, reason = pcall(dispatch, player, name, request)
            local response = { version = 4, request_id = request.request_id, action = name, ok = success and result ~= nil and result ~= false,
                unverified = not success or nil,
                message = not success and S.Messages.UNAVAILABLE or reason or (type(result) == "table" and result.message or nil) }
            if success and type(result) == "table" then
                if result.preferences then response.preferences = result.preferences
                elseif result.snapshot then response.snapshot = result.snapshot
                elseif result.id and (result.pals or result.entries or result.closed) then response.snapshot = result end
                response.open = result.open
                response.capture_preview = result.capture_preview
                if response.capture_preview and reference_key == "target_guid" then
                    response.capture_preview.target_guid = client_reference
                end
                response.evolution_preview = result.evolution_preview
                response.planning = result.planning
            end
            response.focus_pal = request.pal_id
            if not response.ok then response.message = S.Messages[response.message] or response.message or S.Messages.UNAVAILABLE end
            M.Reply(player, response)
        end)
    end
    local buffers = {}
    env.AddClientModRPCHandler(ns, "PC_UI_RESULT", function(chunk, serial, index, total)
        if type(chunk) ~= "string" or #chunk > 16000 or not valid("guid", serial)
            or type(total) ~= "number" or total < 1 or total > 24 or total % 1 ~= 0
            or type(index) ~= "number" or index % 1 ~= 0 or index < 1 or index > total then return end
        local now = G.GetTime()
        for key, buffer in pairs(buffers) do if now - buffer.at > 10 then buffers[key] = nil end end
        if index == 1 then buffers = { [serial] = { chunks = {}, at = now, total = total } } end
        local buffer = buffers[serial]
        if not buffer or buffer.total ~= total or index ~= #buffer.chunks + 1 then return end
        buffer.chunks[index] = chunk
        if index ~= total then return end
        buffers[serial] = nil
        local ok, message = pcall(json.decode, table.concat(buffer.chunks))
        if not ok or type(message) ~= "table" or message.version ~= 4 or not valid("guid", message.request_id) then return end
        -- ID zero is reserved for unsolicited opens and gameplay notifications.
        if message.request_id ~= 0 then
            local pending = M.pending[message.request_id]
            if not pending or pending.action ~= message.action or now - pending.time > 15 then return end
            M.Forget(message.request_id)
        end
        open_result(message)
    end)
    function M.Reply(player, response)
        local payload = json.encode(response)
        local total = math.ceil(#payload / 16000)
        if total > 24 then return false end
        M.reply_serial = (M.reply_serial or 0) % 1000000000 + 1
        for i = 1, total do
            G.SendModRPCToClient(G.CLIENT_MOD_RPC[ns].PC_UI_RESULT, player.userid,
                payload:sub((i - 1) * 16000 + 1, i * 16000), M.reply_serial, i, total)
        end
        return true
    end
    env.AddPlayerPostInit(function(inst)
        if G.TheWorld.ismastersim then
            local save, load = inst.OnSave, inst.OnLoad
            inst.OnSave = function(entity, data, ...)
                local references = save and save(entity, data, ...)
                data.pc_ui_preferences = entity._pc_ui_preferences
                return references
            end
            inst.OnLoad = function(entity, data, ...)
                if load then load(entity, data, ...) end
                local prefs = data and data.pc_ui_preferences
                if type(prefs) == "table" and enums.dnd[prefs.mode] then
                    local clean, count = {}, 0
                    for id, muted in pairs(type(prefs.muted) == "table" and prefs.muted or {}) do
                        if valid("id", id) and muted == true and count < 128 then clean[id], count = true, count + 1 end
                    end
                    entity._pc_ui_preferences = { mode = prefs.mode, muted = clean }
                end
            end
        end
    end)
    env.AddClassPostConstruct("widgets/controls", function(controls)
        if G.TheNet:IsDedicated() then return end
        require("widgets/pc_combat_wheel").Install(controls, env)
        require("widgets/pc_party_hud").Install(controls, env)
        require("widgets/pccompanionmark").Install(controls)
        controls.pc_district_lines = controls:AddChild(require("widgets/pc_district_lines")())
        local log = controls.pc_eventlog
        if not log then
            log = controls:AddChild(require("widgets/pceventlog")())
            log:SetHAnchor(G.ANCHOR_RIGHT)
            log:SetVAnchor(G.ANCHOR_TOP)
            controls.pc_eventlog = log
        end
        M.Subscribe(controls, function(message)
            if message.snapshot and message.snapshot.district_links then
                controls.pc_district_lines:SetLinks(message.snapshot.district_links, message.snapshot.district_discovered, nil)
            end
        end)
        controls.inst:DoTaskInTime(0, function()
            if not G.ThePlayer then return end
            controls.inst:ListenForEvent("pc_event", function(_, entry) log:Push(entry) end, G.ThePlayer)
            controls.inst:ListenForEvent("pc_district_preview", function(_, data)
                controls.pc_district_lines:SetLinks(data.links, data.discovered, data.target_guid)
            end, G.ThePlayer)
            controls.inst:ListenForEvent("pc_district_bubble", function(_, entry)
                controls.pc_district_lines:Bubble(entry)
            end, G.ThePlayer)
            M.Request("preferences_get")
        end)
    end)
    require("widgets/pc_container").Install(env)
end
return M
