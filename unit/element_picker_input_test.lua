-- Input belongs to the temporary picker only. No handlers, anchors or mouse
-- flags may be installed on a gameplay frame, even when it is protected.
local combat, focus, alt, x, y = false, nil, false, 145, 110
local secret = {}
_G.issecretvalue = function(value) return rawequal(value, secret) end
_G.InCombatLockdown = function() return combat end
_G.GetCurrentKeyBoardFocus = function() return focus end
_G.IsAltKeyDown = function() return alt end
_G.GetCursorPosition = function() return x, y end
local function Noop() end
local function Node()
    local n = {
        scripts = {}, events = {}, SetAllPoints = Noop, SetFrameLevel = Noop, SetFrameStrata = Noop,
        EnableMouse = Noop, EnableKeyboard = Noop, RegisterForClicks = Noop, ClearAllPoints = Noop,
        SetTextColor = Noop, CreateFontString = Node, GetStringWidth = function() return 320 end,
        GetHeight = function() return 900 end, GetEffectiveScale = function() return 0.5 end,
    }
    function n:SetText(text) self.text = text end
    function n:SetPoint(...) self.point = { ... } end
    function n:SetSize(w, h) self.width, self.height = w, h end
    function n:IsShown() return not self.hidden end
    function n:Show() self.hidden = false end
    function n:Hide()
        if self.hidden then return end
        self.hidden = true
        if self.scripts.OnHide then self.scripts.OnHide(self) end
    end
    function n:SetShown(show) if show then self:Show() else self:Hide() end end
    function n:SetScript(key, fn) self.scripts[key] = fn end
    function n:RegisterEvent(key) self.events[key] = true end
    function n:UnregisterAllEvents() self.events = {} end
    function n:SetPropagateKeyboardInput(propagate)
        assert(not combat, "keyboard propagation changed in combat")
        self.propagate = propagate
    end
    return n
end
local overlay, picked
_G.UIParent = Node()
_G.CreateFrame = function(kind)
    local f = Node()
    if kind == "Button" then overlay = f end
    return f
end
local main, box = Node(), Node()
function box:ClearFocus() focus = nil end
function box:IsVisible() return main:IsShown() end
function box:SetFocus() focus = self end
main._searchBox = { editBox = box }
local GUI = { MainFrame = main, GetFontPath = Noop, Show = function() main:Show() end, Hide = function() main:Hide() end }
_G.QUI = { GUI = GUI }
local ns = {
    UIKit = { CreateBackground = Noop, UpdateBorderLines = Noop, GetAccentColor = function() return 1, 1, 1 end },
    SafeCall = function(_, fn, ...) return true, fn(...) end,
}
_G.LibStub = Noop
assert(loadfile("core/utils.lua"))("QUI", ns)
ns.Helpers.ApplyFontWithFallback = Noop
dofile("tests/helpers/locale.lua")(ns)
assert(loadfile("QUI_Options/element_picker.lua"))("QUI", ns)
local picker = GUI.ElementPicker
local bar = {
    GetRect = function() return 50, 50, 80, 20 end, GetEffectiveScale = function() return 2 end,
    IsVisible = function() return true end, GetEffectiveAlpha = function() return 1 end,
    GetFrameLevel = function() return 9 end, GetFrameStrata = function() return "MEDIUM" end,
    IsProtected = function() return true end,
}
local name = {
    GetRect = function() return 200, 200, 100, 30 end, GetEffectiveScale = function() return 0.5 end,
    IsVisible = function() return true end, GetAlpha = function() return 1 end,
    GetParent = function() return bar end, GetStringWidth = function() return 20 end,
    GetJustifyH = function() return "RIGHT" end,
    GetStringHeight = function() return 12 end, GetJustifyV = function() return "TOP" end,
}
setmetatable(bar, { __newindex = function() error("protected frame was modified") end })
local access = false
local native = setmetatable({
    CanBeAccessedInContext = function() return access end,
    IsForbidden = function() return false end,
    IsVisible = function() assert(access == true, "picker accessed a restricted frame"); return true end,
}, { __index = bar })
assert(not picker:Bounds(native))
access = secret
assert(not picker:Bounds(native))
access = true
assert(picker:Bounds(native))
local scans = 0
picker:RegisterSource(function(test)
    scans = scans + 1
    local body = test(bar, 1)
    if body then body.feature, body.label = "unitFramesPage", "Health" end
    local text = test(name, 3)
    if text then text.feature, text.label = "unitFramesPage", "Name" end
    assert(not test({ IsForbidden = function() return true end }, 2))
    assert(not test({ IsVisible = function() return secret end }, 2))
    assert(not test({ IsVisible = bar.IsVisible, GetRect = function() return secret, 1, 1, 1 end,
        GetEffectiveScale = bar.GetEffectiveScale }, 2))
    assert(not test({ IsVisible = bar.IsVisible, GetRect = bar.GetRect, GetEffectiveScale = bar.GetEffectiveScale,
        GetParent = name.GetParent, GetAlpha = function() return 0 end }, 2))
end)
function picker:Navigate(hit) picked = hit end
assert(scans == 0 and not overlay)
focus = box
GUI:ToggleElementPicker()
assert(overlay:IsShown() and not main:IsShown() and not focus)
assert(overlay.hint.title.text == "Name  (1/2)")
assert(overlay.outline.point[4] == 278 and overlay.outline.width == 24, "outline uses the region and overlay scales")
assert(overlay.outline.point[5] == 216 and overlay.outline.height == 16)
assert(#picker:Collect(x, 101) == 1, "unused height must not mask the bar")
local function Click(button) overlay.scripts.OnClick(overlay, button or "LeftButton") end
local function Tick() overlay.scripts.OnUpdate(overlay, 0.1) end
local function Escape() overlay.scripts.OnKeyDown(overlay, "ESCAPE") end
alt = true
Click()
Tick()
assert(overlay.hint.title.text == "Health  (2/2)" and not picked)
Click()
assert(overlay.hint.title.text == "Name  (1/2)")
alt = false
Escape()
assert(main:IsShown() and focus == box and not overlay:IsShown())
assert(not next(overlay.events) and not overlay.scripts.OnUpdate)
GUI:ToggleElementPicker()
x = 112
Tick()
assert(overlay.hint.title.text == "Health", "unused font string width should not mask the bar")
x = 145
Click()
assert(not picked and overlay:IsShown(), "never select a different region from the last highlight")
alt = true
Click()
alt = false
Click()
assert(picked.region == bar and not overlay:IsShown() and not focus)
picked = nil
main:Hide()
x = 500
GUI:ToggleElementPicker()
Click()
assert(not picked and overlay:IsShown() and not overlay.outline:IsShown())
focus = {}
Escape()
assert(overlay.propagate and overlay:IsShown() and focus, "let the focused edit box handle Escape")
Click("RightButton")
assert(not main:IsShown() and not overlay:IsShown() and focus, "slash entry leaves the panel closed on cancel")
focus = nil
GUI:ToggleElementPicker()
combat = true
overlay.scripts.OnEvent(overlay, "PLAYER_REGEN_DISABLED")
assert(not overlay:IsShown() and not overlay.scripts.OnUpdate and not next(overlay.events))
local before = scans
GUI:ToggleElementPicker()
assert(scans == before and not overlay:IsShown())
combat = false
GUI:ToggleElementPicker()
combat = true
Escape()
assert(not overlay:IsShown() and not picked and not main:IsShown())
print("OK: picker geometry, overlap cycling, focus, cancellation and combat")
