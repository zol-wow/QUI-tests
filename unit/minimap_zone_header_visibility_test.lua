local function noop() end
local env = (dofile("tests/helpers/load_minimap_runtime.lua"))()
local refresh = env.ns.Addon.Minimap.Refresh
local updateZoneText = assert(env.findUpvalue(refresh, "UpdateZoneText"))
local invalidateSettings = assert(env.findUpvalue(refresh, "InvalidateSettingsCache"))
local settings = { enabled = false }
env.ns.Helpers.GetModuleDB = function() return settings end
local frame = getmetatable(Minimap).__index
function frame:Hide() self.shown = false end
function frame:Show() self.shown = true end
function frame:SetShown(shown) self.shown = shown end
function frame:SetWidth(width) self.width = width end
function frame:IsVisible() return self.shown ~= false and (not self.parent or self.parent:IsVisible()) end
function frame:CreateFontString() return { SetAllPoints = noop } end

local native = setmetatable({
    AnchorUtil = { CreateAnchor = noop },
    ButtonStateBehaviorMixin = {},
    CreateFromMixins = function() return {} end,
    Enum = {
        GarrisonFollowerType = {
            FollowerType_6_0_GarrisonFollower = 1, FollowerType_6_0_Boat = 2,
            FollowerType_7_0_GarrisonFollower = 3, FollowerType_8_0_GarrisonFollower = 4,
            FollowerType_9_0_GarrisonFollower = 5,
        },
        GarrisonType = { Type_9_0_Garrison = 9 },
    },
    EnumUtil = { MakeEnum = function() return {} end },
    GameRulesUtil = { ShouldShowZoneTextAboveMiniMap = function() return true end },
}, { __index = _G })
setfenv(assert(loadfile("tests/framexml/Interface/AddOns/Blizzard_Minimap/Mainline/Minimap.lua")), native)()
native.Minimap_Update = noop

local zoneButton = env.newFrame(nil, "Button", MinimapCluster)
local retailBorder = env.newFrame(nil, "Frame", zoneButton)
local legacyBorderParent = env.newFrame(nil, "Frame", MinimapCluster)
local legacyBorder = env.newFrame(nil, "Frame", legacyBorderParent)
MinimapCluster.ZoneTextButton = zoneButton
MinimapCluster.BorderTop = legacyBorder
zoneButton.BorderTop = retailBorder

updateZoneText()
native.MinimapClusterMixin.OnEvent(MinimapCluster, "PLAYER_ENTERING_WORLD")
assert(zoneButton:GetParent() == MinimapCluster and retailBorder:IsVisible(),
    "refreshing zone text with the QUI minimap disabled must leave the native header in place")
assert(legacyBorder:GetParent() == legacyBorderParent and legacyBorder:IsVisible(),
    "the disabled QUI minimap must leave the standalone border in place")

settings = { enabled = true }
invalidateSettings()
updateZoneText()
assert(not retailBorder:IsVisible() and not legacyBorder:IsVisible(),
    "QUI's minimap must suppress both native header layouts at initialization")

native.MinimapClusterMixin.OnEvent(MinimapCluster, "PLAYER_ENTERING_WORLD")
assert(zoneButton.shown and zoneButton.width == 175,
    "Blizzard must retain control of the zone button's shown state and width")
assert(not zoneButton:IsVisible() and not retailBorder:IsVisible(),
    "Blizzard showing the detached zone button on world entry must not reveal its border")

local quiZoneText = assert(env.findUpvalue(updateZoneText, "zoneTextFrame"))
quiZoneText:Show()
settings = { enabled = false }
invalidateSettings()
updateZoneText()
assert(zoneButton:GetParent() == MinimapCluster and retailBorder:IsVisible(),
    "switching to a disabled profile must return the visible native header")
assert(legacyBorder:GetParent() == legacyBorderParent and legacyBorder:IsVisible(),
    "switching to a disabled profile must restore the standalone border to its original parent")
assert(not quiZoneText:IsVisible(), "switching to a disabled profile must hide the QUI label")

settings = { enabled = true }
invalidateSettings()
updateZoneText()
assert(zoneButton.shown and not zoneButton:IsVisible() and not legacyBorder:IsVisible(),
    "reenabling must park the native header while preserving its local shown state")

zoneButton:SetShown(false)
settings = { enabled = false }
invalidateSettings()
updateZoneText()
assert(zoneButton:GetParent() == MinimapCluster and not zoneButton.shown,
    "disabling must preserve the native header's local hidden state")

print("OK: native minimap header stays hidden across world entry and follows profile changes")
