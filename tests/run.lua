package.path = "./scripts/?.lua;./tests/?.lua;" .. package.path
local H = require("harness")
local S = require("support")
for i = 1, 12 do require(string.format("t%02d", i)) end
require("audit_v4")
require("alife")
require("assets")
for _, test in ipairs(H.tests) do
    local original = test.fn
    test.fn = function() S.reset() original() end
end
H.run()
