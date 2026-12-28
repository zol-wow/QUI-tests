local Secret = dofile("tests/helpers/secret_sentinel.lua")
local Instrument = dofile("tests/helpers/secret_instrument.lua")
local restore = Secret.InstallSecretStub()
local opaque = Secret.MakeSecretSentinel
local health, deficit, pct, power, powerPct, textValue = opaque(), opaque(), opaque(), opaque(), opaque(), opaque()
local scalar, color, toggle, denied = opaque(), opaque(), opaque(), opaque()
local amount, total, incoming = opaque(), opaque(), opaque()
local settings = { showPowerText = true, absorbs = {}, healPrediction = {} }
local function noop() end
local function widget()
    return setmetatable({
        SetFormattedText = function(self, fmt, ...) self.last = {fmt, ...} end,
        SetText = function(self, value) self.last = {value} end,
        SetAlpha = function(self, value)
            assert(not issecretvalue(value) or rawequal(value, color), "Color required")
            self.alpha = value
        end,
        SetAlphaFromBoolean = function(self, flag, yes, no)
            assert(rawequal(flag, toggle), "secret value missing Toggle")
            self:SetAlpha(self.clamped and yes or no)
        end,
        SetValue = function(self, value)
            assert(not rawequal(value, denied), "secret value missing Scalar")
            self.value = value
        end,
    }, { __index = function() return noop end })
end
local frame = { healthBar = widget(), healthText = widget(), powerText = widget(),
    absorbBar = widget(), absorbOverflowBar = widget(), healPredictionBar = widget() }
local calc = {
    GetDamageAbsorbs = function(self) return self.amount, self.flag end,
    GetIncomingHeals = function(self) return self.amount end,
    GetCurrentHealthPercent = function(self) return self.fraction end,
    EvaluateCurrentHealthPercent = function() return scalar end,
    amount = amount, flag = toggle, fraction = scalar,
    SetMaximumHealthMode = noop, SetDamageAbsorbClampMode = noop, SetIncomingHealClampMode = noop,
}
local ns = {}
assert(loadfile("core/safecall.lua"))("QUI", ns)
local reverseCurve = {}
local env = setmetatable({
    ns = ns, IsSecretValue = issecretvalue,
    QUI_UF = { GetFrameUnit = function() return "player" end },
    GetUnitSettings = function() return settings end,
    GetGeneralSettings = function() return { darkMode = true } end,
    ApplyHealthFillDirection = noop, GetTexturePath = noop, GetAbsorbTexturePath = noop,
    GetCachedHealthBarExtents = function() return 90, 10 end,
    Helpers = { ApplyBarStyle = noop, CreateAlphaStepCurve = function(start, visible, stop)
        assert(start == nil and visible == 0 and stop == 1)
        return { Evaluate = function(_, fraction)
            if rawequal(fraction, scalar) then return { a = color } end
            return { a = fraction < 1 and 1 or 0 }
        end }
    end },
    Enum = { SecretCapability = {}, UnitMaximumHealthMode = { Default = 0, WithAbsorbs = 1 } },
    CurveConstants = { ScaleTo100 = {}, ReverseTo100 = reverseCurve },
    UnitExists = function() return true end, UnitHealth = function() return health end,
    UnitHealthMax = function() return 100 end, UnitHealthMissing = function() return deficit end,
    UnitHealthPercent = function(_, _, curve)
        if curve == reverseCurve then return deficit end
        return pct
    end,
    UnitPower = function() return power end, UnitPowerPercent = function() return powerPct end,
    UnitGetTotalAbsorbs = function() return total end, UnitGetIncomingHeals = function() return incoming end,
    CreateUnitHealPredictionCalculator = function() return calc end, UnitGetDetailedHealPrediction = noop,
    AbbreviateNumbers = function(value)
        assert(rawequal(value, power) or rawequal(value, deficit) or rawequal(value, health))
        return textValue
    end,
}, { __index = _G })
local f = assert(io.open("QUI_UnitFrames/unitframes/unitframes.lua"))
local src = f:read("*a")
f:close()
local function slice(a,b)
    local i = assert(src:find(a,1,true))
    return src:sub(i, assert(src:find(b,i, true))-1)
end
local code = slice("local EMPTY_TABLE =", "local inInitSafeWindow")
    .. slice("local function GetHealthPct(", "local function GetGeneralSettings(")
    .. slice("local _predictionVisCurve", "local GetUnitClassColor")
    .. slice("QUI_UF.TruncateName =", "local function UpdateIndicators(")
    .. "return UpdateHealth, UpdatePowerText, UpdateAbsorbs, UpdateHealPrediction"
local function loadUpdates()
    return setfenv(assert(Instrument.loadString(code, "restricted unit frames")), env)()
end
local update, updatePower, absorbs, heals = loadUpdates()
settings.healthDisplayStyle = "missing_percent"
update(frame)
assert(rawequal(frame.healthText.last[2], deficit), "missing percent must use ReverseTo100")
settings.healthDisplayStyle = "missing_value"
update(frame)
assert(rawequal(frame.healthText.last[2], textValue), "missing value must abbreviate UnitHealthMissing")
settings.powerTextFormat = "both"
updatePower(frame)
assert(rawequal(frame.powerText.last[2], textValue) and rawequal(frame.powerText.last[4], powerPct))
settings.powerTextFormat = "percent"
updatePower(frame)
assert(rawequal(frame.powerText.last[2], powerPct))
for _, clamped in ipairs({ false, true }) do
    frame.absorbBar.clamped, frame.absorbOverflowBar.clamped = clamped, clamped
    absorbs(frame)
    assert(rawequal(frame.absorbBar.value, amount))
    assert(rawequal(frame.absorbBar.alpha, clamped and 0 or color))
    assert(rawequal(frame.absorbOverflowBar.alpha, clamped and color or 0))
end
heals(frame)
assert(rawequal(frame.healPredictionBar.alpha, color) and rawequal(frame.healPredictionBar.value, amount))
for _, fraction in ipairs({ 1, 0.99, 1 }) do
    calc.fraction = fraction
    heals(frame)
    assert(frame.healPredictionBar.alpha == (fraction < 1 and 1 or 0))
end
calc.flag = denied
absorbs(frame)
assert(frame.absorbBar.alpha == 0 and frame.absorbOverflowBar.alpha == 1)
calc.flag, calc.amount = toggle, denied
frame.absorbBar.clamped, frame.absorbOverflowBar.clamped = false, false
absorbs(frame)
assert(frame.absorbBar.alpha == 0 and frame.absorbOverflowBar.alpha == 1)
heals(frame)
assert(rawequal(frame.healPredictionBar.value, incoming))
env.Enum.SecretCapability = nil
calc.amount, calc.flag = amount, toggle
env.Helpers.CreateAlphaStepCurve = function() return "numeric" end
calc.EvaluateCurrentHealthPercent = function(_, curve)
    assert(curve == "numeric")
    return 0
end
local _, _, legacyAbsorbs, legacyHeals = loadUpdates()
legacyAbsorbs(frame)
legacyHeals(frame)
assert(frame.healPredictionBar.alpha == 0 and frame.absorbBar.alpha == 0)

env.AbbreviateNumbers = tostring
local function render(self, fmt, ...) self.text = string.format(fmt, ...) end
frame.healthText.SetFormattedText, frame.powerText.SetFormattedText = render, render
health, pct, deficit, power, powerPct = 60, 60, 40, 30, 15
settings.healthDivider = " % "
for style, expected in pairs({
    missing_value = "-40", missing_percent = "-40%", percent = "60%",
    both = "60 % 60%", both_reverse = "60% % 60",
}) do
    settings.healthDisplayStyle = style
    update(frame)
    assert(frame.healthText.text == expected, style)
end
deficit = 0
settings.healthDisplayStyle = "missing_percent"
update(frame)
assert(frame.healthText.last[1] == "0%")
settings.healthDisplayStyle = "missing_value"
update(frame)
assert(frame.healthText.last[1] == "0")
settings.hidePowerPercentSymbol, settings.powerTextFormat = true, "both"
updatePower(frame)
assert(frame.powerText.text == "30 % 15")
Secret.RestoreSecretStub(restore)
print("OK unitframes_secret_rendering_test")
