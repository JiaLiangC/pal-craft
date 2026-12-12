local species = require("palcraft/species")
local M = { page_size = 12 }

function M.Page(entries, filter, order, query, page)
    local matches = {}
    query = (query or ""):lower()
    for _, entry in ipairs(entries) do
        local kind = species.Get(entry.species)
        local included = filter == "all" or (filter == "stored" and entry.stored)
            or (filter == "bag" and not entry.stored) or (filter == "favorite" and entry.favorite)
            or (filter == "locked" and entry.locked)
        if included and kind and (entry.name:lower():find(query, 1, true)
            or kind.name:find(query, 1, true) or entry.species:find(query, 1, true)) then
            matches[#matches + 1] = entry
        end
    end
    table.sort(matches, function(a, b)
        if order == "species" and a.species ~= b.species then return a.species < b.species end
        if order == "name" and a.name ~= b.name then return a.name < b.name end
        if order == "xp" and a.xp ~= b.xp then return a.xp > b.xp end
        if order == "health" and a.health ~= b.health then return a.health < b.health end
        if a.stored ~= b.stored then return a.stored end
        return tonumber(a.id:match("%d+$")) < tonumber(b.id:match("%d+$"))
    end)
    local pages = math.max(1, math.ceil(#matches / M.page_size))
    page = math.max(1, math.min(page, pages))
    local visible = {}
    for i = (page - 1) * M.page_size + 1, math.min(#matches, page * M.page_size) do
        visible[#visible + 1] = matches[i]
    end
    return visible, page, pages, #matches
end

return M
