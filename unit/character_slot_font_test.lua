local env = dofile("tests/helpers/character_chrome_harness.lua").Build()
local file = assert(io.open("modules/skinning/character_pane/character.lua"))
local source = file:read("*a")
file:close()
local function section(first, last)
    local start = assert(source:find(first, 1, true))
    return source:sub(start, assert(source:find(last, start, true)) - 1)
end
local settings = { slotTextSize = 13, inspectSlotTextSize = 15, enchantFont = "Custom" }
local function noop() end
local function frame(...)
    local f = env.NewFrame(...)
    f.SetClipsChildren, f.SetOrientation, f.SetMinMaxValues, f.SetStatusBarColor = noop, noop, noop, noop
    local create = f.CreateFontString
    function f:CreateFontString(...)
        local text = create(self, ...)
        text.SetWordWrap = noop
        return text
    end
    return f
end
local world = setmetatable({
    GetSkinBase = function() return env.SkinBase end,
    UIKit = env.UIKit,
    ns = { Helpers = { ApplyBarStyle = noop }, LSM = { Fetch = function(_, _, name) return name .. ".ttf" end } },
    Helpers = env.ns.Helpers, CJKFont = env.ns.Helpers.ApplyFontWithFallback,
    CreateFrame = frame, GetSettings = function() return settings end,
    IsInspectUnit = function(unit) return unit ~= "player" end,
    C = { enchanted = { 1, 1, 1 } },
}, { __index = _G })
local chunk = assert(loadstring(section("local trackedEnchantFonts", "local sidebarTabBorders")
    .. section("local function CreateSlotOverlay(", "local function UpdateSlotOverlay(")
    .. "return CreateSlotOverlay"))
setfenv(chunk, world)
local create = chunk()
local function check(unit, size, enchant)
    local side = unit == "player" and "left" or "right"
    local overlay = create(frame("Frame"), { side = side }, unit)
    for _, label in ipairs({ overlay.itemName, overlay.itemLevel, overlay.enchant }) do
        assert(label.width == 140 and label.justifyH == side:upper())
    end
    assert(overlay.itemName.font == "QUIFont.ttf" and overlay.itemName.fontSize == size)
    assert(overlay.itemLevel.font == "QUIFont.ttf" and overlay.itemLevel.fontSize == size)
    assert(overlay.enchant.font == enchant and overlay.enchant.fontSize == size)
end
check("player", 13, "Custom.ttf")
check("target", 15, "Custom.ttf")
settings = {}
check("player", 12, "QUIFont.ttf")
check("target", 12, "QUIFont.ttf")
print("OK: character_slot_font_test")
