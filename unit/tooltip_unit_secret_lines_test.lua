local Secret = dofile("tests/helpers/secret_sentinel.lua")
local Instrument = dofile("tests/helpers/secret_instrument.lua")
local restore = Secret.InstallSecretStub()
local secret = Secret.MakeSecretSentinel()
local f = assert(io.open("modules/qol/tooltip.lua"))
local src = f:read("*a")
f:close()
local first = assert(src:find("local function HideTooltipLineMatching(", 1, true))
local last = assert(src:find("local function HandleUnitExtrasPost(", first, true))
local code = src:sub(first, last - 1) .. "return HandleUnitNamePost, HandleUnitGuildPost, HandleUnitClassPost"
local writes = 0
local env = setmetatable({
    Helpers = { IsSecretValue = issecretvalue, SafeValue = function(v) return v end },
    ns = { SafeCallMethod = function() writes = writes + 1 end },
    UnitClass = function() return "Mage", "MAGE" end,
    UnitName = function() return "Player" end,
    GetGuildInfo = function() return "Guild", secret end,
    UnitIsInMyGuild = function() return secret end,
    TooltipDebugCount = function() end,
    InCombatLockdown = function() return false end,
    RAID_CLASS_COLORS = { MAGE = { r = 1, g = 1, b = 1 } },
}, { __index = _G })
local name, guild, class = setfenv(assert(Instrument.loadString(code, "unit tooltip lines")), env)()
local text = secret
local line = { GetText = function() return text end }
local tooltip = { GetLeftLine = function() return line end }
local settings = { hidePlayerTitle = true, hidePvpText = true, colorGuildNames = true,
    showGuildRank = true, classColorName = true }
name(tooltip, settings, "target")
guild(tooltip, settings, "target")
class(tooltip, settings, "target")
assert(writes == 0, "secret lines must remain untouched")
text = "<Guild>"
guild(tooltip, settings, "target")
assert(writes == 1, "secret rank and membership must not prevent guild coloring")
text = "Player the Wise"
name(tooltip, settings, "target")
class(tooltip, settings, "target")
assert(writes == 3, "plain lines must still receive title and color updates")
Secret.RestoreSecretStub(restore)
