local ns = {}
assert(loadfile("modules/qol/group_finder_filter.lua"))("QUI", ns)
local finder = ns.GroupFinder
local group = {
    hasbl = 1, hasbr = 1, healer = 1, dps = 2, tank = 0, mage = 1, monk = 0,
    rating = 2700, ilvl = 245, age = 120, members = 3, opentank = 1, required = 2100,
}
local function Expect(source, value)
    local predicate = assert(finder.Parse(source), source)
    assert(predicate(group) == value, source)
end
Expect("", true)
Expect("hasBL and hasBR and healer > 0", true)
Expect("NOT Mage AND healer or DPS >= 2", true)
Expect("not (mage or healer) and dps == 2", false)
Expect("openTank and rating >= 2700 and ilvl <= 245 and age = 120", true)
Expect("required != 2099 and members ~= 4 and dps < 3 and not tank", true)
Expect("not (warrior or monk)", nil)
Expect("not warrior and tank", false)
Expect("warrior or mage", true)
Expect("not (pvp > 0)", nil)
Expect(("("):rep(12) .. "mage" .. (")"):rep(12), true)
Expect(("mage or "):rep(25) .. "mage", true)
Expect(("dps>0 " .. ("and dps>0 "):rep(18)), true)
for _, text in ipairs({
    "mage healer", "healer >", "dps = -1", "dps=1.5", "tank and", "or healer", "not",
    "unknown or mage", "(healer", "tank)", "( )", "() or tank", "tank and ()", "mage #",
    "not not", "dps >= mage", "dps=<5", "dps = 1234567", "rating 3000", "healer\0",
    "healer; return true", "_G", "x.y", "print(1)", "function() end", "dps[1]", "'mage'",
    ("("):rep(13) .. "mage" .. (")"):rep(13), ("not "):rep(13) .. "mage",
    ("dps>0 " .. ("and dps>0 "):rep(20)), (" "):rep(257), {}, 42,
}) do
    assert(not finder.Parse(text), "accepted malformed input " .. tostring(text))
end
assert(not finder.Filter({expression = "tank or"}))
local cfg = {expression = "not tank", minRating = 2700, maxAge = 2, maxItemLevel = 245,
    requireBL = true, requireBR = true}
local filter = assert(finder.Filter(cfg))
assert(filter(group))
for key, value in pairs({tank = 1, rating = 2699, ilvl = 246, age = 121, hasbl = 0, hasbr = 0}) do
    local previous = group[key]
    group[key] = value
    assert(filter(group) == false, "ignored limit " .. key)
    group[key] = nil
    assert(filter(group) == nil, "missing data was treated as a match or mismatch " .. key)
    group[key] = previous
end
print("OK: group_finder_filter_test")
