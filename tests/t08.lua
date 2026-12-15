local H, S = require("harness"), require("support")
local loop, items = require("palcraft/pal_world_loop"), require("palcraft/items")
local function scene()
    local p = S.player() local _, base = S.base(p, 2) local box = S.box(p, base)
    local king = S.entity("pigking") king:AddTag("king")
    return p, base, box
end
H.test("T08: tribute consumes only surplus above the authorized warehouse floor", function()
    local p, base, box = scene() local c = box.components.container
    box.components.pal_storage_owner.reserve = 10 c:GiveItem(S.item("log", 40))
    H.equal(loop.PackTributeCrate(p, box, "timber"), false) H.equal(items.Count(c, "log"), 40)
    c:GiveItem(S.item("log", 10)) local crate = loop.PackTributeCrate(p, box, "timber")
    H.equal(type(crate), "table") H.equal(items.Count(c, "log"), 10)
    H.equal(crate._pal_tribute.owner, p.userid)
end)
H.test("T08: three weekly categories redeem once each and never produce gold or advanced books", function()
    local p, base, box = scene()
    for _, row in ipairs({ { "log", 40 }, { "meatballs", 10 }, { "honey", 10 }, { "rocks", 20 } }) do box.components.container:GiveItem(S.item(row[1], row[2])) end
    for _, category in ipairs({ "timber", "meals", "honey_ore" }) do
        local crate = assert(loop.PackTributeCrate(p, box, category))
        local ok, reward = loop.SubmitTribute(p, crate)
        H.equal(ok, true) H.equal(reward ~= "goldnugget", true)
        H.equal(loop.SubmitTribute(p, crate), false)
    end
    H.equal(loop.GetTributeWeek(p.userid).count, 3)
    H.equal(loop.PackTributeCrate(p, box, "timber"), false)
    for _, e in pairs(Ents) do if e._pal_skill_book then H.equal(e._pal_skill_book.tier, 1) H.equal(require("palcraft/pal_skills").Skills[e._pal_skill_book.skill_id].category, "life") end end
    TheWorld.state.cycles = 7 H.equal(loop.GetTributeWeek(p.userid).count, 0)
end)
H.test("T08: tribute cannot redeem at home, by another owner or before camp level two", function()
    local p, base, box = scene() base.level = 1 box.components.container:GiveItem(S.item("log", 40))
    H.equal(loop.PackTributeCrate(p, box, "timber"), false) base.level = 2
    local crate = assert(loop.PackTributeCrate(p, box, "timber"))
    H.equal(loop.SubmitTribute(S.player("KU_thief"), crate), false)
    p.x = 100 H.equal(loop.SubmitTribute(p, crate), false) H.equal(crate:IsValid(), true)
end)
H.test("T08: weekly limits and redeemed serials persist in v4 society saves", function()
    local p, base, box = scene() box.components.container:GiveItem(S.item("log", 40))
    local crate = assert(loop.PackTributeCrate(p, box, "timber")) H.equal(loop.SubmitTribute(p, crate), true)
    local save = TheWorld.components.pal_society:OnSave()
    local restored = require("components/pal_society")(S.entity("world")) restored:OnLoad(save)
    H.equal(restored.tribute_weeks[p.userid].count, 1) H.equal(restored.tribute_redeemed[crate._pal_tribute.id], true)
end)
