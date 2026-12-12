-- Client console only after tools/client_setup.lua has prepared the server world.
assert(TheWorld ~= nil and not TheWorld.ismastersim and ThePlayer ~= nil, "remote client world required")
local qa = { checks = 0, failures = 0 }
local x, y, z = ThePlayer.Transform:GetWorldPosition()
local nearby = TheSim:FindEntities(x, y, z, 20)
for _, inst in ipairs(nearby) do
    if inst.prefab == "pc_dark_terminal" then qa.base = inst end
    if inst:HasTag("pal_companion") then qa.pet = inst end
end
for _, inst in pairs(ThePlayer.replica.inventory:GetItems()) do
    if inst:HasTag("pal_sphere") then
        if inst._pal_filled:value() then qa.ball = inst else qa.empty = inst end
    end
end
function qa.Check(name, fn)
    qa.checks = qa.checks + 1
    local ok, err = pcall(fn)
    if not ok then qa.failures = qa.failures + 1 end
    print("[Pal-Craft Client QA] " .. (ok and "PASS " or "FAIL ") .. name .. (ok and "" or ": " .. tostring(err)))
end
function qa.HasAction(inst, context, action, target)
    local available = {}
    if context == "USEITEM" then inst:CollectActions(context, ThePlayer, target, available, true)
    else inst:CollectActions(context, ThePlayer, available, true) end
    for _, item in ipairs(available) do if item == ACTIONS[action] then return true end end
    return false
end
qa.Check("client owns no authoritative capture component", function()
    assert(qa.ball ~= nil and qa.ball.components.pal_capture == nil)
    assert(qa.ball._pal_filled:value() and not qa.ball._pal_inflight:value())
end)
qa.Check("filled sphere exposes inventory release action", function()
    assert(qa.HasAction(qa.ball, "INVENTORY", "PAL_RELEASE"))
end)
qa.Check("terminal exposes management scene action", function()
    assert(qa.base ~= nil and qa.base.components.pal_base_terminal == nil)
    assert(qa.HasAction(qa.base, "SCENE", "PAL_WORK_MODE"))
end)
function qa.Release()
    local item = assert(qa.ball)
    ThePlayer:DoStaticTaskInTime(1, function() ThePlayer.replica.inventory:UseItemFromInvTile(item) end)
end
function qa.Scene(action, target)
    target = target or qa.base
    ThePlayer:DoStaticTaskInTime(1, function()
        local position = target:GetPosition()
        local definition = assert(ACTIONS[action])
        SendRPCToServer(RPC.RightClick, definition.code, position.x, position.z, target, nil, true, 0, nil, definition.mod_name)
    end)
end
function qa.AfterRelease()
    local px, py, pz = ThePlayer.Transform:GetWorldPosition()
    for _, inst in ipairs(TheSim:FindEntities(px, py, pz, 30, { "pal_companion" })) do
        if inst._pal_owner:value() == ThePlayer.userid then qa.pet = inst break end
    end
    qa.Check("native inventory RPC releases exactly one private replicated companion", function()
        assert(not qa.ball._pal_filled:value(), "sphere stayed filled")
        assert(qa.pet ~= nil and qa.pet.components.pal_companion == nil, "companion was not replicated")
        assert(qa.pet._pal_owner:value() == ThePlayer.userid and qa.pet._pal_identity:value() ~= "", "identity missing")
    end)
end
function qa.Recall()
    assert(qa.pet ~= nil and qa.ball ~= nil and not qa.ball._pal_filled:value())
    local inventory = ThePlayer.replica.inventory
    for slot, item in pairs(inventory:GetItems()) do
        if item == qa.ball then inventory:TakeActiveItemFromAllOfSlot(slot) break end
    end
    ThePlayer:DoStaticTaskInTime(1, function()
        local target, definition = qa.pet, ACTIONS.PAL_CAPTURE
        local position = target:GetPosition()
        SendRPCToServer(RPC.RightClick, definition.code, position.x, position.z, target, nil, true, 0, nil, definition.mod_name)
    end)
end
PalCraftClientQA = qa
print("[Pal-Craft Client QA] READY", qa.checks, qa.failures)
