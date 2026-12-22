-- Presentation only. Layer visibility never changes the baked pose or hit clock.
local M = {}
local none, lid, lids, half = {}, { "lid" }, { "lids" }, { "lid", "lid_half" }
local variant_lids = {
    bunnyman=lids, butterfly=lid, catcoon=lid, cave_bat=lids, crow=lid, grassgekko=lid,
    lavae={ "lid0", "lid1" }, leif=lids, lightninggoat={ "eyelids" }, mole=lid,
    moonmoth=lid, otter=lid, penguin=half, pigman=lids, rabbit=lid, rocky=lids,
    rook=lids, saladmander=lid, shadow_monkey=lids, spider_warrior=lids, tallbird=half,
}
local tones = { wince={ .14, .035, .025, 0 }, happy={ .045, .055, .015, 0 }, focus={ .045, .022, .008, 0 } }
local moods = { neutral=true, focus=true, wince=true, sleep=true, happy=true }
local states = { attack="focus", cast="focus", pal_cast="focus", guard="focus",
    hit="wince", hurt="wince", sleep="sleep", sleeping="sleep", sleep_pre="sleep", sleep_loop="sleep",
    celebrate="happy", petted="happy", feed="happy", death="sleep" }

-- Native eyes belong to their ANIM; whole-body cels have no separate expression ink.
function M.Eyelids(inst)
    local id = inst.pal_species and inst.pal_species.id
    local build = inst._pc_rig_build
    if not inst._pc_painted or not variant_lids[id] or not build
        or build == "pc_buddy_pigman_forest_foreman" or build == "pc_buddy_bee_holy_honey_healer"
        or build:find("pc_buddy_" .. id .. "_", 1, true) ~= 1 then return none end
    return variant_lids[id]
end

local function layers(inst, mem, closed, focused)
    local anim = inst.AnimState
    if not anim or mem.build ~= inst._pc_rig_build then return end
    for _, name in ipairs(mem.lids) do
        local visible = closed == nil or focused and name == "lid_half" or closed and name ~= "lid_half"
        local method = visible and "Show" or "Hide"
        if anim[method] then anim[method](anim, name) end
    end
end

local function cancel(mem)
    for _, task in ipairs(mem.tasks) do if task.Cancel then task:Cancel() end end
    mem.tasks = {}
end

local function later(inst, mem, delay, fn)
    if not inst.DoTaskInTime then return end
    local task = inst:DoTaskInTime(delay, function()
        if inst._pc_expression == mem and (not inst.IsValid or inst:IsValid()) then fn() end
    end)
    if task then mem.tasks[#mem.tasks+1] = task end
end

local function clearTone(inst, mem)
    local colour = inst.components and inst.components.colouradder
    if mem.tinted and colour and colour.PopColour then colour:PopColour("pc_expression") end
    mem.tinted = nil
end

function M.Reset(inst)
    local mem = inst._pc_expression
    if not mem then return end
    inst._pc_expression = nil
    cancel(mem)
    clearTone(inst, mem)
    layers(inst, mem, nil)
end

function M.Apply(inst, mood)
    if not moods[mood] then return false end
    M.Reset(inst)
    if mood == "neutral" then return true end
    local mem = { mood=mood, tasks={}, lids=M.Eyelids(inst), build=inst._pc_rig_build }
    inst._pc_expression = mem
    layers(inst, mem, mood ~= "focus", mood == "focus")
    local colour = inst.components and inst.components.colouradder
    if tones[mood] and colour and colour.PushColour and colour.PopColour and inst.DoTaskInTime then
        colour:PushColour("pc_expression", unpack(tones[mood]))
        mem.tinted = true
        later(inst, mem, mood == "wince" and .10 or mood == "happy" and .12 or .18,
            function() clearTone(inst, mem) end)
    end
    if mood == "happy" then
        if #mem.lids > 0 then
            later(inst, mem, .12, function() layers(inst, mem, false, false) end)
            later(inst, mem, .24, function() layers(inst, mem, true, false) end)
        end
        later(inst, mem, .34, function() M.Reset(inst) end)
    elseif mood == "wince" then
        later(inst, mem, .20, function() M.Reset(inst) end)
    end
    return true
end

function M.Bind(inst)
    if inst._pc_expressions_bound or not inst.ListenForEvent then return end
    inst._pc_expressions_bound = true
    inst:ListenForEvent("pal_motion_cue", function(_, cue)
        if type(cue) ~= "table" then return end
        if cue.id == "windup" then M.Apply(inst, "focus")
        elseif cue.id == "recover" then M.Reset(inst)
        elseif cue.id == "impact" then
            -- Reapply a brief fierce highlight without adding gameplay events.
            M.Apply(inst, "focus")
        end
    end)
    inst:ListenForEvent("newstate", function(_, data)
        local state = data and (data.statename or data.name) or inst.sg and inst.sg.currentstate and inst.sg.currentstate.name
        M.Apply(inst, states[state] or "neutral")
    end)
    inst:ListenForEvent("attacked", function() M.Apply(inst, "wince") end)
    for _, event in ipairs({ "celebrate", "petted", "feed" }) do
        inst:ListenForEvent(event, function() M.Apply(inst, "happy") end)
    end
    for _, event in ipairs({ "enterlimbo", "entitysleep", "onremove" }) do
        inst:ListenForEvent(event, M.Reset)
    end
end

return M
