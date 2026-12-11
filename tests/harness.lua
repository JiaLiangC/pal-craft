local H = { tests = {}, checks = 0 }

function H.test(name, fn)
    H.tests[#H.tests + 1] = { name = name, fn = fn }
end

function H.equal(actual, expected)
    H.checks = H.checks + 1
    if actual ~= expected then
        error("expected " .. tostring(expected) .. ", got " .. tostring(actual), 2)
    end
end

function H.near(actual, expected)
    H.checks = H.checks + 1
    if math.abs(actual - expected) > 0.000001 then
        error("expected approximately " .. tostring(expected) .. ", got " .. tostring(actual), 2)
    end
end

function H.run()
    local failures = 0
    for _, test in ipairs(H.tests) do
        local ok, message = xpcall(test.fn, debug.traceback)
        if ok then
            print("PASS " .. test.name)
        else
            failures = failures + 1
            print("FAIL " .. test.name .. "\n" .. message)
        end
    end
    print(string.format("%d tests, %d assertions, %d failures", #H.tests, H.checks, failures))
    if failures > 0 then
        os.exit(1)
    end
end

return H
