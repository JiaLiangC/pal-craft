local H = require("harness")

H.test("event HUD merges attacks, keeps history stable and tracks death sites after revival", function()
    local modules, oldClass, tracked = {}, Class
    local function replace(name, value)
        modules[name] = { package.loaded[name] }
        package.loaded[name] = value
    end
    local function widget()
        local item = {}
        for _, name in ipairs({ "SetImageNormalColour", "SetImageFocusColour", "ForceImageSize", "SetTexture",
            "SetSize", "SetColour", "SetRegionSize", "SetTooltip" }) do item[name] = function() end end
        function item:Show() self.shown = true end
        function item:Hide() self.shown = false end
        function item:AddChild(child) return child end
        function item:SetPosition(_, y) self.y = y end
        function item:GetPosition() return { y = self.y } end
        function item:SetString(str) self.value = str end
        item.SetTruncatedString = item.SetString
        function item:GetRegionSize() return 100 end
        function item:SetClickable(clickable) self.clickable = clickable end
        function item:SetOnClick(fn) self.click = fn end
        item.image = item
        item.inst = { DoStaticTaskInTime = function(_, _, fn)
            return { run = fn, Cancel = function(task) task.cancelled = true end }
        end }
        return item
    end
    local function event(seq, kind, count)
        return { id = "pig", name = "阿福", seq = tostring(seq), kind = kind or "hit", text = "猎犬",
            count = count, day = 13, x = 8, z = -42 }
    end
    local ok, err = pcall(function()
        replace("widgets/widget", { _ctor = function() end })
        for _, name in ipairs({ "widgets/imagebutton", "widgets/image", "widgets/text" }) do replace(name, widget) end
        replace("palcraft/locator", { Track = function(entry) tracked = entry end })
        Class = function(_, ctor)
            return setmetatable({}, { __call = function(class)
                local obj = setmetatable(widget(), { __index = class })
                ctor(obj)
                return obj
            end })
        end
        local log = dofile("scripts/widgets/pceventlog.lua")()
        H.equal(log.shown, false)
        log:Push(event(1))
        local first = log.timer
        log:Push(event(1, "hit", 2))
        H.equal(first.cancelled, true)
        H.equal(#log.entries, 1)
        H.equal(log.rows[1].entry.count, 2)
        H.equal(log.rows[1].clickable, false)
        for i = 2, 35 do log:Push(event(i)) end
        H.equal(#log.entries, 30)
        H.equal(log.rows[3].shown, true)
        H.equal(log.rows[4].shown, false)
        log.timer.run()
        H.equal(log.rows[1].shown, false)
        log.header.click()
        log.next.click()
        H.equal(log.rows[1].entry.seq, "31")
        log:Push(event(36, "death"))
        H.equal(log.rows[1].entry.seq, "31")
        log.rows[1].click()
        H.equal(tracked.id, "pig")
        H.equal(log.rows[1].entry.kind, "death")
        H.equal(log.rows[1].shown, true)
        log.header.click()
        log.rows[1].click()
        H.equal(tracked.id, nil)
        H.equal(tracked.z, -42)
    end)
    for name, old in pairs(modules) do package.loaded[name] = old[1] end
    Class = oldClass
    if not ok then error(err) end
end)
