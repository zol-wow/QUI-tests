local originalLoadfile = loadfile
local baseline = os.getenv("QUI_FORM_SOURCE")
if baseline then
    _G.loadfile = function(path, ...)
        return originalLoadfile(path == "QUI_Options/framework.lua" and baseline or path, ...)
    end
end
-- tests/unit/test_form_slider_init.lua
-- Regression: building a slider widget must NOT write the DB. framework.lua
-- used to call the local SetValue(GetValue(), true) at construction time,
-- which both clamps the stored value to the widget's min/max (silently
-- rewriting stored values outside the widget's range on every options-panel
-- open) and seeds absent keys with the widget's min (violating the raw-SV
-- absent-key-means-default convention aura element stores rely on). Init
-- must be display-only; only user interaction (drag, nudge, editbox enter,
-- sibling broadcast from a user action) may write dbTable[dbKey].
--
-- Loads the REAL framework headlessly via the search-cache generator's WoW-API
-- stub preamble, then drives the real GUI:CreateFormSlider constructor.
-- Run: lua tests/unit/test_form_slider_init.lua

local GEN_PATH = "tools/generate_search_cache.lua"
local CUT_MARKER = 'local frame = create_stub_node("Frame", nil, false)'
local fh = assert(io.open(GEN_PATH, "rb"), "cannot open " .. GEN_PATH)
local src = fh:read("*a"); fh:close()
local cut = assert(src:find(CUT_MARKER, 1, true),
    "generator preamble cut marker not found -- update CUT_MARKER")
assert((loadstring or load)(src:sub(1, cut - 1), "@gen-preamble"))()

local GUI = assert(_G.QUI and _G.QUI.GUI, "framework did not initialize QUI.GUI")
assert(type(GUI.CreateFormSlider) == "function", "framework must expose CreateFormSlider")

-- The generator's stub CreateFrame has no GetThumbTexture handler -- the
-- generator itself never builds a real slider (CreateFormSlider is
-- monkey-patched to a capture stub before any page walk runs), so this gap
-- never surfaces there. A real Slider widget calls slider:GetThumbTexture()
-- during construction, so give Slider stubs a thumb-texture handle.
local realCreateFrame = _G.CreateFrame
_G.CreateFrame = function(frameType, name, parent, ...)
    local node = realCreateFrame(frameType, name, parent, ...)
    if frameType == "Slider" then
        node.GetThumbTexture = function() return realCreateFrame("Texture", nil, node) end
        local scripts = {}
        node.SetScript = function(_, event, handler) scripts[event] = handler end
        node.GetScript = function(_, event) return scripts[event] end
    end
    return node
end

local parent = _G.CreateFrame("Frame")

-- Case A: a stored value above the widget's max must survive widget creation
-- (the display clamps to the widget range; the store does not).
local store = { maxIcons = 40 }
GUI:CreateFormSlider(parent, "Max Icons", 0, 10, 1, "maxIcons", store, nil, {}, {})
assert(store.maxIcons == 40,
    "widget init clamped store: " .. tostring(store.maxIcons))

-- Case B: an absent key must stay absent (raw-SV absent-key-means-default).
local store2 = {}
GUI:CreateFormSlider(parent, "Max Icons", 0, 10, 1, "maxIcons", store2, nil, {}, {})
assert(store2.maxIcons == nil,
    "widget init seeded absent key: " .. tostring(store2.maxIcons))

print("OK: test_form_slider_init")

local roomy=GUI:CreateFormSlider(parent,nil,0,100,1,'value',{value=50},nil,{}, {})
assert(roomy:GetWidth()>=216,'slider must reserve a full track beside numeric controls')

-- Alpha is inherited by each texture. Neither track segment may run under
-- the thumb, even when the parent row changes opacity after layout.
local slider = roomy.slider
local function checkTrack(percent)
    local width, radius = slider:GetWidth(), slider.thumb:GetWidth() / 2
    local x = width * percent / 100
    local anchor, relative, edge, offset = slider.thumb:GetPoint()
    assert(anchor == "CENTER" and relative == slider and edge == "LEFT" and offset == x)
    local function checkSegment(texture, side, length)
        assert(texture:IsShown() == (length > 0), side .. " track must disappear at the endpoint")
        if length <= 0 then return end
        assert(texture:GetWidth() == length, side .. " track must stop at the thumb edge")
        assert(texture:GetHeight() == slider:GetHeight(), side .. " track must span the slider height")
        assert(texture:GetNumPoints() == 1, side .. " track must have only one anchor")
        local point, owner, target, dx, dy = texture:GetPoint()
        assert(point == side and owner == slider and target == side and (dx or 0) == 0 and (dy or 0) == 0,
            side .. " track must start at the outer edge")
    end
    checkSegment(slider.fill, "LEFT", x - radius)
    checkSegment(slider.trackBg, "RIGHT", width - x - radius)
end

roomy:SetEnabled(false)
assert(slider:GetAlpha() < 1)
checkTrack(50)
for _, width in ipairs({ 0, 10, 140 }) do
    slider:SetWidth(width)
    slider:GetScript("OnSizeChanged")(slider, width, slider:GetHeight())
    checkTrack(50)
end
roomy:SetEnabled(true)
assert(slider:GetAlpha() == 1)
parent:SetAlpha(0.4)
for _, value in ipairs({ 0, 5, 25, 95, 100, 50 }) do
    slider:GetScript("OnValueChanged")(slider, value, true)
    checkTrack(value)
end
parent:SetAlpha(1)
print("OK: form slider track clears the thumb")

local responsive = GUI:CreateFormSlider(parent, "Visible Buttons", 1, 12, 1, "value", {value=12}, nil, {}, {})
assert(type(responsive._quiLayoutFormSlider) == "function", "labeled form sliders must adapt before their tracks collapse")
responsive:_quiLayoutFormSlider(336)
assert(responsive.label:GetHeight() >= 18, "stacked slider labels must have an explicit visible text height")
assert(responsive:GetHeight() == 52 and responsive._quiDualColumnRowHeight == 52, "narrow slider labels must move above a usable track and reserve row height")
responsive:_quiLayoutFormSlider(500)
assert(responsive:GetHeight() < 52, "wide sliders must retain their compact inline layout")
print("OK: responsive_form_slider")
