-- Local client console, disposable QA client only.
local function run(mode)
    local screen
    for _, current in ipairs(TheFrontEnd.screenstack) do
        if current.name == "PalCraftManagement" then screen = current end
    end
    if screen == nil then print("[Pal-Craft UI QA] FAIL management screen missing") return end
    if mode == "tour" then
        for _, page in ipairs({"pals", "jobs", "areas", "warehouse", "battle", "history", "locator", "supply", "welfare", "members", "upgrade", "base"}) do
            screen:Navigate(page)
            assert(screen.page == page)
            print("[Pal-Craft UI QA] PASS", page)
        end
    elseif mode == "jobs" then
        screen.facility_jobs = false
        screen:Navigate("jobs")
        if screen.controls.bplanPal1 == nil then print("[Pal-Craft UI QA] FAIL job controls") return end
        screen.controls.bplanPal1.pc_action()
        assert(screen.controls.bplanRole1 and screen.controls.bplanBack)
    elseif mode == "facilities" then
        screen:Navigate("advanced")
        screen.facility_jobs = true
        screen:Render()
        assert(screen.controls.breturnToDuty and not screen.controls.bjobRole)
        screen:Navigate("areas")
        assert(screen.controls.bareaSelect1 and not screen.controls.bareaRole)
    elseif mode == "locator" then
        screen:Navigate("locator")
        if screen.controls.bfindTrack1 == nil then print("[Pal-Craft UI QA] FAIL owned locator") return end
    elseif mode == "track" then
        local locator = require("palcraft/locator")
        local entry = screen.snapshot.companions[1]
        locator.Track(entry)
        for _, area in ipairs(screen.snapshot.routes) do locator.Preview(area) end
        TheFrontEnd:PopScreen(screen)
    end
    print("[Pal-Craft UI QA] PASS", mode)
end
run(rawget(_G, "PalCraftUIMode") or "jobs")
