local ns = dofile("tools/_addon_env.lua").LoadCore()
local frame = { unit = "party1" }
local state = {}
local general = { hideTooltipsInCombat = true }
local frames = { GetFrameUnit = function(f) return f.unit end }
local tooltip = { accessible = false }
function tooltip:CanBeAccessedInContext() return self.accessible end
function tooltip:IsForbidden() return false end
function tooltip:IsShown()
    assert(self.accessible, "restricted tooltip visibility read")
    return self.shown
end
function tooltip:GetOwner() return self.owner end
function tooltip:SetOwner(owner)
    assert(self.accessible, "restricted tooltip anchor")
    self.owner = owner
end
function tooltip:SetUnit(unit) assert(self.accessible and unit == frame.unit) end
function tooltip:Show() assert(self.accessible); self.shown = true end
function tooltip:Hide() assert(self.accessible, "restricted tooltip hide"); self.shown = false end

local function loadHandlers(path, first, last)
    local file = assert(io.open(path))
    local source = file:read("*a")
    file:close()
    local start = assert(source:find(first, 1, true))
    local stop = assert(source:find(last, start, true))
    local chunk = assert(loadstring(source:sub(start, stop - 1) .. "\nreturn ShowUnitTooltip, HideUnitTooltip"))
    setfenv(chunk, {
        _state = state, Helpers = ns.Helpers, QUI_GF = frames, QUI_UF = frames,
        GameTooltip = tooltip, GameTooltip_SetDefaultAnchor = tooltip.SetOwner,
        GetGeneralSettings = function() return general end,
        GetDB = function() return { general = general } end,
        UnitExists = function() return true end,
        InCombatLockdown = function() return false end,
    })
    return chunk()
end

local showGroup, hideGroup = loadHandlers("QUI_GroupFrames/groupframes/groupframes.lua",
    "function _state.TooltipsSuppressed", "local function GetHealthBarColor")
local showUnit, hideUnit = loadHandlers("QUI_UnitFrames/unitframes/unitframes.lua",
    "local function ShowUnitTooltip", "local GetFontPath")
showGroup(frame)
showUnit(frame)
hideGroup()
hideUnit()
state.HideUnitTooltipOnCombatStart()
local timer = { Cancel = function(self) self.cancelled = true end }
state._tooltipPending, state._tooltipTimer = frame, timer
state.HideUnitTooltipOnCombatStart()
assert(timer.cancelled and not state._tooltipPending and not state._tooltipTimer)

tooltip.accessible = true
showGroup(frame)
assert(tooltip.shown)
tooltip.owner = { CanBeAccessedInContext = function() return false end, unit = "party1" }
state.HideUnitTooltipOnCombatStart()
assert(tooltip.shown)
tooltip.owner = frame
state.HideUnitTooltipOnCombatStart()
assert(not tooltip.shown)
showUnit(frame)
assert(tooltip.shown)
hideUnit()
assert(not tooltip.shown)
print("OK: groupframes_unitframes_tooltip_access_test")
