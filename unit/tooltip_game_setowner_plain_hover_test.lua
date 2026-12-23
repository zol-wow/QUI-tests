-- tests/unit/tooltip_game_setowner_plain_hover_test.lua
-- Run: lua tests/unit/tooltip_game_setowner_plain_hover_test.lua
--
-- Plain hover tooltips often build GameTooltip with:
--   GameTooltip:SetOwner(owner, anchor); GameTooltip:SetText/AddLine(...); Show()
-- They do not necessarily call GameTooltip_SetDefaultAnchor or produce tooltip
-- data post-calls. GameTooltip intentionally has no Show hook, so SetOwner needs
-- a narrow styling trigger for safe owners.

local capturedSetOwnerHook, capturedHealthBarHook
local updateBorderCalls = 0
local roundedChrome

local function makeFrame(name, objectType)
    local frame = {
        name = name,
        objectType = objectType or "Frame",
        shown = false,
        children = {},
    }

    function frame:GetName() return self.name end
    function frame:GetObjectType() return self.objectType end
    function frame:IsShown()
        assert(self:CanBeAccessedInContext(), "IsShown called on a restricted frame")
        return self.shown
    end
    function frame:Show() self.shown = true end
    function frame:Hide() self.shown = false end
    function frame:SetShown(shown) self.shown = shown and true or false end
    function frame:IsForbidden() return false end
    function frame:SetAllPoints() self.allPoints = true end
    function frame:EnableMouse() end
    function frame:SetFrameLevel(level) self.frameLevel = level end
    function frame:SetFrameStrata(strata) self.frameStrata = strata end
    function frame:GetFrameLevel() return 10 end
    function frame:GetFrameStrata() return "TOOLTIP" end
    function frame:GetWidth() return 220 end
    function frame:GetHeight() return 80 end
    function frame:GetNumChildren() return #self.children end
    function frame:GetChildren() return table.unpack(self.children) end
    function frame:GetParent() return self.parent end
    function frame:CanBeAccessedInContext() return self.accessible ~= false end
    function frame:GetOwner()
        assert(self:CanBeAccessedInContext(), "GetOwner called on a restricted tooltip")
        return self.owner
    end
    function frame:RegisterEvent(event)
        self.events = self.events or {}
        self.events[event] = true
    end
    function frame:SetScript(scriptName, handler)
        self.scripts = self.scripts or {}
        self.scripts[scriptName] = handler
    end
    function frame:SetOwner(owner, anchor)
        self.owner = owner
        self.anchor = anchor
    end
    function frame:NumLines() return 0 end

    return frame
end

local function makeNineSlice()
    local ns = makeFrame("GameTooltipNineSlice", "Frame")
    ns.shown = true
    function ns:IsShown() return self.shown end
    function ns:Show() self.shown = true end
    function ns:Hide() self.shown = false end
    function ns:SetFrameLevel(level) self.frameLevel = level end
    return ns
end

local function makeFontObject(path, size, flags)
    local fontObject = { path = path, size = size, flags = flags }
    function fontObject:GetFont() return self.path, self.size, self.flags end
    function fontObject:SetFont(pathArg, sizeArg, flagsArg)
        self.path = pathArg
        self.size = sizeArg
        self.flags = flagsArg
    end
    return fontObject
end

local eventFrame
local inCombat = false
local safeOwner = makeFrame("QUIPlainHoverOwner")

_G.UIParent = makeFrame("UIParent")
_G.WorldFrame = makeFrame("WorldFrame")
_G.GameTooltip = makeFrame("GameTooltip", "GameTooltip")
_G.GameTooltip.NineSlice = makeNineSlice()
_G.GameTooltip.StatusBar = makeFrame("GameTooltipStatusBar")
_G.GameTooltipHeaderText = makeFontObject("Fonts\\FRIZQT__.TTF", 14, "")
_G.GameTooltipText = makeFontObject("Fonts\\FRIZQT__.TTF", 12, "")
_G.GameTooltipTextSmall = makeFontObject("Fonts\\FRIZQT__.TTF", 10, "")

_G.InCombatLockdown = function() return inCombat end
_G.issecretvalue = function() return false end
_G.STANDARD_TEXT_FONT = "Fonts\\FRIZQT__.TTF"
_G.ADDON_LOADED = "ADDON_LOADED"
_G.CreateFrame = function()
    local frame = makeFrame()
    if not eventFrame then eventFrame = frame end
    return frame
end
_G.C_Timer = { After = function(_, callback) callback() end }
_G.hooksecurefunc = function(target, method, callback)
    if target == _G.GameTooltip and method == "SetOwner" then
        capturedSetOwnerHook = callback
    elseif target == GameTooltip.StatusBar and method == "Show" then
        capturedHealthBarHook = callback
    end
end
_G.wipe = function(tbl)
    for key in pairs(tbl) do tbl[key] = nil end
end

_G.LibStub = function() end
local utils = { SafeCallMethod = function(_, frame, method) frame[method](frame) end }
assert(loadfile("core/utils.lua"))("QUI", utils)

local ns = {
    Helpers = {
        GetCore = function()
            return {
                db = { profile = { tooltip = {
                    enabled = true,
                    skinTooltips = true,
                    hideHealthBar = true,
                    fontSize = 13,
                } } },
            }
        end,
        CreateStateTable = function() return setmetatable({}, { __mode = "k" }) end,
        GetWindowColors = function() return 0.4, 0.7, 1, 1, 0.02, 0.02, 0.02, 0.9 end,
        GetSkinBorderColor = function() return 0.4, 0.7, 1, 1 end,
        GetSkinBgColor = function() return 0.02, 0.02, 0.02, 0.9 end,
        GetGeneralFont = function() return "Fonts\\FRIZQT__.TTF" end,
        GetGeneralFontOutline = function() return "" end,
        IsSecretValue = function() return false end,
        CanAccessFrame = utils.Helpers.CanAccessFrame,
        SafeHide = utils.Helpers.SafeHide,
        FrameIsProtected = function() return false end,
    },
    SkinBase = {
        CHROME = { BG_FALLBACK = { 0.02, 0.02, 0.02, 0.9 } },
        ApplyChromeBackdrop = function(_, opts)
            roundedChrome = opts
            updateBorderCalls = updateBorderCalls + 1
        end,
    },
    UIKit = {
        CreateBackground = function()
            return { SetVertexColor = function() end }
        end,
        CreateBorderLines = function() end,
        UpdateBorderLines = function()
            updateBorderCalls = updateBorderCalls + 1
        end,
    },
    WhenLoggedIn = function(fn) fn() end,
    -- core/safecall.lua stub: silent pcall swallow matches the pre-SafeCall
    -- shape these tests were written against.
    SafeCall = function(_policy, fn, ...) return pcall(fn, ...) end,
    SafeCallMethod = function(_policy, obj, name, ...) return pcall(function(...) return obj[name](obj, ...) end, ...) end,
    SafeCallMethodIfPresent = function(_policy, obj, name, ...) if obj == nil then return nil end local okP, m = pcall(function() return obj[name] end) if not okP then return false end if m == nil then return nil end return pcall(m, obj, ...) end,
}

assert(loadfile(os.getenv("QUI_TOOLTIP_SOURCE") or "modules/skinning/system/tooltips.lua"))("QUI", ns)

assert(type(capturedSetOwnerHook) == "function",
    "GameTooltip plain SetOwner hovers must install a narrow skinning trigger")

-- Simulate a prior protected/fallback path that left Blizzard NineSlice visible.
_G.GameTooltip.NineSlice:Show()
updateBorderCalls = 0

_G.GameTooltip:SetOwner(safeOwner, "ANCHOR_RIGHT")
capturedSetOwnerHook(_G.GameTooltip, safeOwner, "ANCHOR_RIGHT")

assert(_G.GameTooltip.NineSlice:IsShown() == false,
    "safe plain GameTooltip:SetOwner hovers must re-hide Blizzard NineSlice")
assert(updateBorderCalls > 0,
    "safe plain GameTooltip:SetOwner hovers must refresh QUI tooltip chrome")

-- Combat hovers should still refresh addon-owned chrome. The production path
-- must use the existing CombatRefreshTooltip branch, not the normal font/layout
-- mutation path.
inCombat = true
_G.GameTooltip.NineSlice:Show()
updateBorderCalls = 0

_G.GameTooltip:SetOwner(safeOwner, "ANCHOR_RIGHT")
capturedSetOwnerHook(_G.GameTooltip, safeOwner, "ANCHOR_RIGHT")

assert(_G.GameTooltip.NineSlice:IsShown() == false,
    "safe combat GameTooltip:SetOwner hovers must re-hide Blizzard NineSlice")
assert(updateBorderCalls > 0,
    "safe combat GameTooltip:SetOwner hovers must refresh QUI tooltip chrome")

assert(roundedChrome and roundedChrome.radius == 6 and roundedChrome.background,
    "plain hover tooltips must use rounded QUI chrome")
assert(roundedChrome.bgColor[4] == 0.9 and roundedChrome.borderPixels == 1,
    "rounded tooltip chrome must preserve configured opacity and border thickness")

GameTooltip.accessible = false
GameTooltip.NineSlice:Show()
updateBorderCalls = 0
capturedSetOwnerHook(GameTooltip, safeOwner, "ANCHOR_RIGHT")
assert(updateBorderCalls == 0 and GameTooltip.NineSlice:IsShown(),
    "SetOwner must leave restricted GameTooltip chrome to Blizzard")

inCombat = false
local bar = GameTooltip.StatusBar
bar:Show()
bar.accessible = false
capturedHealthBarHook(bar)
assert(bar.shown, "restricted tooltip health bar must remain untouched")
bar.accessible = true
capturedHealthBarHook(bar)
assert(not bar.shown, "health bar hiding must resume when accessible")
eventFrame.scripts.OnEvent(eventFrame, "PLAYER_REGEN_ENABLED")
ns.QUI_RefreshTooltipSkinColors()
assert(updateBorderCalls == 0, "restricted tooltip must skip post-combat styling")

GameTooltip.accessible = true
GameTooltip:Show()
eventFrame.scripts.OnEvent(eventFrame, "PLAYER_REGEN_ENABLED")
assert(updateBorderCalls > 0, "post-combat styling must resume when access returns")
GameTooltip.NineSlice:Show()
updateBorderCalls = 0
safeOwner.accessible = false
function safeOwner:GetParent() error("GetParent called on a restricted owner") end
capturedSetOwnerHook(GameTooltip, safeOwner, "ANCHOR_RIGHT")
assert(updateBorderCalls == 0, "SetOwner must leave a restricted owner alone")

safeOwner.accessible = true
safeOwner.GetParent = nil
capturedSetOwnerHook(GameTooltip, safeOwner, "ANCHOR_RIGHT")
assert(updateBorderCalls > 0, "SetOwner must resume styling when the tooltip is accessible")

print("OK: tooltip_game_setowner_plain_hover_test")
