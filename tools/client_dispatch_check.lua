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
        if screen.controls.bdutyRole9 == nil or screen.controls.bdutyFind == nil then print("[Pal-Craft UI QA] FAIL job controls") return end
    elseif mode == "facilities" then
        screen:Navigate("jobs")
        screen.facility_jobs = true
        for _, station in ipairs(screen.snapshot.stations) do
            if station.configurable then screen.selected_station = station.id end
        end
        screen:Render()
        if screen.controls.breturnToDuty == nil or screen.controls.bradius1 == nil then print("[Pal-Craft UI QA] FAIL region controls") return end
    elseif mode == "locator" then
        screen:Navigate("locator")
        if screen.controls.bfindTrack1 == nil then print("[Pal-Craft UI QA] FAIL owned locator") return end
    elseif mode == "track" then
        local locator = require("palcraft/locator")
        local entry = screen.snapshot.companions[1]
        locator.Track(entry)
        for _, station in ipairs(screen.snapshot.stations) do if station.configurable then locator.Preview(station) end end
        TheFrontEnd:PopScreen(screen)
    end
    print("[Pal-Craft UI QA] PASS", mode)
end
run(rawget(_G, "PalCraftUIMode") or "jobs")
