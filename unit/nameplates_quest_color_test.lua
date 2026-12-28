-- Run from QUI with lua5.1 tests/unit/nameplates_quest_color_test.lua
-- Forever keeps completed objectives in the tooltip until turn-in (QUI#1143).
local onEvent
CreateFrame = function()
    return {
        RegisterEvent = function() end,
        SetScript = function(_, script, fn)
            if script == "OnEvent" then onEvent = fn end
        end,
    }
end
wipe = function(t) for k in pairs(t) do t[k] = nil end end
C_Timer = { After = function(_, fn) fn() end }
UnitName = function() return "Selfie" end
local lines
C_TooltipInfo = { GetUnit = function() return { lines = lines } end }

local secret = {}
local ns = { Helpers = { IsSecretValue = function(value) return value == secret end } }
for _, file in ipairs({ "shared", "plate_colors", "plate_health", "plate_extras" }) do
    assert(loadfile("QUI_Nameplates/nameplates/" .. file .. ".lua"))("QUI_Nameplates", ns)
end
local NP = ns.QUI_Nameplates
local colors = { questEnabled = true, quest = { 1, 0.82, 0 }, hostile = { 0.39, 0.11, 0.09 } }
NP.GetTypeSettings = function() return { colors = colors } end

local red, green, blue
NP.plates.nameplate1 = {
    unit = "nameplate1",
    npReaction = "hostile",
    healthBar = { SetStatusBarColor = function(_, r, g, b) red, green, blue = r, g, b end },
}

local function check(label, expected, tooltipLines)
    lines = tooltipLines
    onEvent(nil, "QUEST_LOG_UPDATE")
    local color = colors[expected]
    assert(red == color[1] and green == color[2] and blue == color[3],
        ("%s: expected %s, got %s,%s,%s"):format(label, expected, tostring(red), tostring(green), tostring(blue)))
end

-- Keep the plate visible while the final objective completes.
local tooltip = {
    { type = 2, leftText = "Witchwing Slayer" },
    { type = 0, leftText = "Level 17" },
    { type = 0, leftText = "Humanoid" },
    { type = 17, leftText = "Harpy Lieutenants" },
    { type = 8, leftText = "5/6 Harpy Lieutenant Ring", completed = false },
}
check("before final drop", "quest", tooltip)
tooltip[5] = { type = 8, leftText = "6/6 Harpy Lieutenant Ring", completed = true }
check("after final drop", "hostile", tooltip)

check("title alone", "hostile", { { type = 17, leftText = "1/2" } })
check("completed flag takes precedence", "hostile", { { type = 8, leftText = "5/6", completed = true } })
check("full count without flag", "hostile", { { type = 8, leftText = "6 / 6" } })
check("another open objective", "quest", { tooltip[5], { type = 8, leftText = "Find the scout" } })
check("generic count", "quest", { { type = 0, leftText = "Rings: 0 / 6" } })
check("generic full count", "hostile", { { type = 0, leftText = "6/6" } })
check("generic percentage", "quest", { { type = 0, leftText = "99%" } })
check("full percentage", "hostile", { { type = 0, leftText = "100%" } })
check("fractional percentage", "quest", { { type = 8, leftText = "99.5%" } })
check("localized full percentage", "hostile", { { type = 8, leftText = "100,0 %" } })
check("over target", "hostile", { { type = 8, leftText = "7/6" } })
check("unavailable progress on objective", "quest", { { type = 8, leftText = secret, completed = secret } })
check("unavailable generic text", "hostile", { { type = 0, leftText = secret } })
print("OK: nameplates_quest_color_test")
