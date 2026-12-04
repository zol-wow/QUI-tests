local function noop() end
local env = (dofile("tests/helpers/load_minimap_runtime.lua"))()
local updateZoneText = assert(env.findUpvalue(env.ns.Addon.Minimap.Refresh, "UpdateZoneText"))
local settings = { enabled = false }
env.ns.Helpers.GetModuleDB = function() return settings end
local frame = getmetatable(Minimap).__index
function frame:Hide() self.shown = false end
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
MinimapCluster.ZoneTextButton = zoneButton
zoneButton.BorderTop = retailBorder

updateZoneText()
native.MinimapClusterMixin.OnEvent(MinimapCluster, "PLAYER_ENTERING_WORLD")
assert(zoneButton:GetParent() == MinimapCluster and retailBorder:IsVisible(),
    "refreshing zone text with the QUI minimap disabled must leave the native header in place")

settings.enabled = true
updateZoneText()
assert(not retailBorder:IsVisible(), "QUI's minimap must suppress the native header at initialization")

native.MinimapClusterMixin.OnEvent(MinimapCluster, "PLAYER_ENTERING_WORLD")
assert(zoneButton.shown and zoneButton.width == 175,
    "Blizzard must retain control of the zone button's shown state and width")
assert(not zoneButton:IsVisible() and not retailBorder:IsVisible(),
    "Blizzard showing the detached zone button on world entry must not reveal its border")

local quiZoneText = assert(env.findUpvalue(updateZoneText, "zoneTextFrame"))
quiZoneText:SetShown(true)
assert(quiZoneText:IsVisible(), "the outgoing profile's QUI zone label must start visible")

settings.enabled = false
settings.showZoneText = false
updateZoneText()
assert(not quiZoneText:IsVisible(),
    "switching to a profile with the QUI minimap disabled must hide the previous QUI zone label")

print("OK: minimap zone labels follow world entry and profile settings")
