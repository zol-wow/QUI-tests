local function readAll(path)
    local file = assert(io.open(path, "rb"))
    local data = file:read("*a"); file:close()
    return data:gsub("\r\n", "\n")
end

local src = readAll("QUI_ResourceBars/resourcebars/resourcebars.lua")

local start_pos = src:find("local function GetSecondaryResourceValue(resource)", 1, true)
assert(start_pos, "could not locate GetSecondaryResourceValue")
local end_pos = src:find("\nend\n", start_pos, true)
assert(end_pos, "could not locate the end of GetSecondaryResourceValue")

local chunk = src:sub(start_pos, end_pos + 4)
local renderStart = assert(src:find("function QUICore:UpdateSecondaryPowerBarValue(forceShown)", 1, true))
local renderEnd = assert(src:find("\nfunction QUICore:UpdateSecondaryPowerBar()", renderStart, true))
local renderChunk = src:sub(renderStart, renderEnd - 1)

local SecretSentinel = dofile("tests/helpers/secret_sentinel.lua")
local restore = SecretSentinel.InstallSecretStub()

local VENG_SOUL_FRAGMENTS = 101

QUI_POWER = {
    MaelstromWeapon = 100,
    VengSoulFragments = VENG_SOUL_FRAGMENTS,
    Whirlwind = 102,
    TipOfTheSpear = 103,
    RenewingMistCharges = 104,
}

Helpers = {
    IsSecretValue = function(value)
        return issecretvalue and issecretvalue(value) or false
    end,
}

function SafeNumberOrNil(value)
    if issecretvalue and issecretvalue(value) then
        return nil
    end
    return tonumber(value)
end

local castCount
C_Spell = {
    GetSpellCastCount = function(spellID)
        assert(spellID == 228477, "the Vengeance branch must read Soul Cleave's cast count")
        return castCount
    end,
}

local loader = assert(loadstring(chunk .. "\nreturn GetSecondaryResourceValue"))
local GetSecondaryResourceValue = loader()

castCount = 4
do
    local max, current, displayValue, valueType = GetSecondaryResourceValue(VENG_SOUL_FRAGMENTS)
    assert(valueType == "number", "a readable cast count must render as a plain number")
    assert(max == 6, "Vengeance soul fragments cap at 6")
    assert(current == 4 and displayValue == 4, "a readable cast count must reach the bar unchanged")
end

castCount = nil
do
    local max, current, _, valueType = GetSecondaryResourceValue(VENG_SOUL_FRAGMENTS)
    assert(valueType == "number" and max == 6 and current == 0,
        "a missing cast count must render as an empty bar, not nil")
end

castCount = SecretSentinel.MakeSecretSentinel()
do
    local max, current, displayValue, valueType = GetSecondaryResourceValue(VENG_SOUL_FRAGMENTS)
    assert(valueType == "secret",
        "C_Spell.GetSpellCastCount is SecretWhenCooldownsRestricted, so an in-combat read must " ..
        "pass through to the sink, never collapse to 0")
    assert(max == 6, "the cap stays plain so SetMinMaxValues keeps a real range")
    assert(current == castCount and displayValue == castCount,
        "the secret must reach StatusBar:SetValue/SetFormattedText untouched")
end

local taggedCastCount = SecretSentinel.MakeSecretSentinel()
local taggedMax = SecretSentinel.MakeSecretSentinel()
local function hasQuantity(value)
    return rawequal(value, taggedCastCount) or rawequal(value, taggedMax)
end

local bar = {
    StatusBar = {
        SetStatusBarColor = function() end,
        SetAlpha = function() end,
        SetMinMaxValues = function(self, _, max)
            assert(not issecretvalue(max) or hasQuantity(max),
                "12.2 StatusBar:SetMinMaxValues rejects an untagged secret maximum")
            self.max = max
        end,
        SetValue = function(self, value)
            assert(not issecretvalue(value) or hasQuantity(value),
                "StatusBar:SetValue rejects a secret value without Scalar")
            self.fill = value
        end,
    },
    TextValue = {
        SetText = function(self, value) self.value = value end,
        SetFormattedText = function(self, format, value)
            assert(format == "%d", "secret Soul Fragments use the integer text sink")
            self.value = value
        end,
    },
    FragmentedPowerBars = {},
    SetAlpha = function() end,
}
local core = {
    db = { profile = { secondaryPowerBar = { enabled = true } } },
    secondaryPowerBar = bar,
    UpdateChargedComboPoints = function() end,
}
local resource = VENG_SOUL_FRAGMENTS
local devourerCount, devourerMax
local env = setmetatable({
    Enum = { SecretTag = { Quantity = 0 }, PowerType = {} },
    hassecrettag = function(value, tag)
        assert(tag == 0, "check the documented Quantity tag")
        return hasQuantity(value)
    end,
    QUICore = core,
    fragmentedPowerTypes = {},
    GetSecondaryResource = function() return resource end,
    EnsureDemonHunterSoulBar = function()
        return {
            GetValue = function() return devourerCount end,
            GetMinMaxValues = function() return 0, devourerMax end,
        }
    end,
    GetCDMHiddenAlpha = function() return nil end,
    ShouldShowBar = function() return true end,
    GetSecondaryTextConfig = function() return {} end,
    GetConfiguredResourceColor = function() return { r = 1, g = 1, b = 1 } end,
    SafeShow = function() end,
}, { __index = _G })
env._G = env
dofile("tests/helpers/load_secret_caps.lua")(env.Helpers, env)
setfenv(assert(loadstring(chunk .. "\n" .. renderChunk)), env)()

castCount = 4
core:UpdateSecondaryPowerBarValue(true)
assert(bar.StatusBar.max == 6 and bar.StatusBar.fill == 4 and bar.TextValue.value == "4",
    "readable Soul Fragments still display the true fill and count")

castCount = SecretSentinel.MakeSecretSentinel()
core:UpdateSecondaryPowerBarValue(true)
assert(bar.StatusBar.max == 6 and bar.StatusBar.fill == 0 and rawequal(bar.TextValue.value, castCount),
    "untagged secret Soul Fragments clear stale fill and retain the exact count text")

castCount = taggedCastCount
core:UpdateSecondaryPowerBarValue(true)
assert(rawequal(bar.StatusBar.fill, castCount) and rawequal(bar.TextValue.value, castCount),
    "Quantity-tagged values can still reach the bar and text")

castCount = 3
core:UpdateSecondaryPowerBarValue(true)
assert(bar.StatusBar.fill == 3 and bar.TextValue.value == "3",
    "proportional fill recovers when the count is readable")

resource = "SOUL"
devourerCount, devourerMax = SecretSentinel.MakeSecretSentinel(), 50
core:UpdateSecondaryPowerBarValue(true)
assert(bar.StatusBar.max == 50 and bar.StatusBar.fill == 0 and rawequal(bar.TextValue.value, devourerCount),
    "Devourer retains a readable maximum and exact count when the count alone is untagged")

devourerCount, devourerMax = taggedCastCount, SecretSentinel.MakeSecretSentinel()
core:UpdateSecondaryPowerBarValue(true)
assert(bar.StatusBar.max == 1 and bar.StatusBar.fill == 0 and rawequal(bar.TextValue.value, devourerCount),
    "an untagged Devourer maximum clears the fill even with an eligible count")

devourerMax = taggedMax
core:UpdateSecondaryPowerBarValue(true)
assert(rawequal(bar.StatusBar.max, devourerMax) and rawequal(bar.StatusBar.fill, devourerCount)
    and rawequal(bar.TextValue.value, devourerCount),
    "both tagged Devourer values still reach their supported sinks")

resource = "STAGGER"
env.UnitStagger = function() return devourerCount end
env.UnitHealthMax = function() return devourerMax end
for _, pair in ipairs({ { taggedCastCount, 100 }, { 42, taggedMax }, { taggedCastCount, taggedMax } }) do
    devourerCount, devourerMax = pair[1], pair[2]
    core:UpdateSecondaryPowerBarValue(true)
    assert(rawequal(bar.StatusBar.max, devourerMax) and rawequal(bar.StatusBar.fill, devourerCount))
    assert(rawequal(bar.TextValue.value, devourerCount), "restricted stagger needs a numeric label")
end

env.Enum.SecretTag = nil
env.Enum.SecretCapability = { Scalar = 2 }
env.hasallsecretcaps = function() error("secret value probe unavailable") end
dofile("tests/helpers/load_secret_caps.lua")(env.Helpers, env)
core:UpdateSecondaryPowerBarValue(true)
assert(rawequal(bar.StatusBar.max, taggedMax) and rawequal(bar.StatusBar.fill, taggedCastCount))
devourerCount = SecretSentinel.MakeSecretSentinel()
core:UpdateSecondaryPowerBarValue(true)
assert(rawequal(bar.StatusBar.max, taggedMax) and bar.StatusBar.fill == 0)
assert(rawequal(bar.TextValue.value, devourerCount), "a rejected fill must not erase the count")

SecretSentinel.RestoreSecretStub(restore)

print("OK: resourcebars_vdh_soul_fragments_secret_test")
