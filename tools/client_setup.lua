-- Dedicated console only, in the disposable client QA cluster after joining as Wilson.
assert(TheWorld ~= nil and TheWorld.ismastersim, "server world required")
local player = assert(AllPlayers[1], "a connected player is required")
local x, _, z = player.Transform:GetWorldPosition()
local function spawn(name, dx, dz)
    local inst = assert(SpawnPrefab(name), "cannot spawn " .. name)
    inst.Transform:SetPosition(x + (dx or 0), 0, z + (dz or 0))
    return inst
end
local function build(name, dx, dz)
    local inst = spawn(name, dx, dz)
    inst:PushEvent("onbuilt", { builder = player })
    return inst
end
local function give(name, amount)
    local inst = spawn(name)
    if amount ~= nil then inst.components.stackable:SetStackSize(amount) end
    assert(player.components.inventory:GiveItem(inst), "cannot give " .. name)
    return inst
end
player.components.health:SetInvincible(true)
TheWorld:PushEvent("ms_setclocksegs", { day = 16, dusk = 0, night = 0 })
TheWorld:PushEvent("ms_setphase", "day")
local qa = { player = player, base = build("pc_dark_terminal", 4, 0),
    post = build("pc_pal_workpost", 5, -3), home = build("pc_pal_bed", 6, 3),
    feeder = build("pc_pal_feeder", 5, 3) }
give("pc_pal_ration", 40)
qa.ball = give("pc_pal_sphere")
qa.ball.components.pal_capture:SetRecord(assert(require("palcraft/record").New("grassgekko", player.userid, { health = .42 })))
qa.identity = qa.ball.components.pal_capture.record.id
qa.empty = give("pc_pal_sphere")
qa.base.components.pal_base_terminal:Scan()
PalCraftClientServerQA = qa
print("[Pal-Craft Client QA] SETUP", player.userid, qa.base.components.pal_base_terminal.id, qa.identity)
