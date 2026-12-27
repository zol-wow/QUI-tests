local source = assert(io.open("tools/generate_search_cache.lua", "rb"))
local generator = source:read("*a")
source:close()
local start = assert(generator:find('local frame = create_stub_node("Frame", nil, false)', 1, true))
local ns = assert(loadstring(generator:sub(1, start - 1) .. "\nreturn ns", "@finder-search"))()
local cache = dofile("tests/helpers/search_cache.lua")()
local gui = _G.QUI.GUI

for _, forever in ipairs({true, false}) do
    ns.Client = {isForever = forever}
    assert(gui:ApplyGeneratedSearchCache(cache))
    local found = {}
    for _, entry in ipairs(gui.StaticSettingsRegistry) do
        if entry.featureId == "groupFinder" then
            local binding = assert(entry.widgetDescriptor)
            assert(entry.tileId == "qol" and entry.subPageIndex == 15)
            assert(binding.dbPath == "profile.general.groupFinder")
            assert(not found[binding.dbKey])
            found[binding.dbKey] = true
        end
    end
    for _, key in ipairs({"enabled", "expression", "minRating", "maxItemLevel", "maxAge", "privacy", "requireBL", "requireBR"}) do
        assert(found[key], "missing common filter " .. key)
    end
    for _, key in ipairs({"applicants", "review", "staleSeconds", "quickSignup", "prioritize", "note1", "note2", "note3"}) do
        assert((found[key] == true) == not forever, "unexpected client availability for " .. key)
    end
    local config
    local original = ns.QUI_Options.RegisterFeatureTile
    ns.QUI_Options.RegisterFeatureTile = function(_, tile) config = tile end
    ns.QUI_QoLTile.Register({})
    ns.QUI_Options.RegisterFeatureTile = original
    local page = assert(config.subPages[15])
    assert(page.featureId == "groupFinder" and page.searchContext.subTabIndex == 17)
    if forever then
        assert(#page.searchSections == 2 and page.searchSections[2] == "Group Filters")
    else
        assert(not page.searchSections)
    end
end
print("OK: group_finder_search_test")
