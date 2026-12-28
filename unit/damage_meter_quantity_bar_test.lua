local Sentinel = dofile("tests/helpers/secret_sentinel.lua")
local Instrument = dofile("tests/helpers/secret_instrument.lua")
local restoreSecretStub = Sentinel.InstallSecretStub()
local isSecret = _G.issecretvalue
local secretMax = Sentinel.MakeSecretSentinel()
local secretAmount = Sentinel.MakeSecretSentinel()
local quantityMax = Sentinel.MakeSecretSentinel()
local quantityAmount = Sentinel.MakeSecretSentinel()
local secretText = Sentinel.MakeSecretSentinel()
local function noop() end

local function hasQuantityTag(value)
    return rawequal(value, quantityMax) or rawequal(value, quantityAmount)
end

local function rejectsValue(requiresQuantity, value)
    return requiresQuantity and isSecret(value) and not hasQuantityTag(value)
end

local function loadMeter(requiresQuantity)
    local env = setmetatable({
        Enum = { DamageMeterType = { DamageDone = 0, Deaths = 9 } },
        QUI = { db = { profile = { damageMeter = { native = {
            appearance = { global = { showSecondaryValue = false } },
        } } } } },
        CreateFrame = function()
            return { RegisterEvent = noop, SetScript = noop, Hide = noop, SetAttribute = noop }
        end,
        CreateAbbreviateConfig = function() return {} end,
        AbbreviateNumbers = function(value)
            if isSecret(value) then return secretText end
            return tostring(value)
        end,
        SlashCmdList = {},
    }, { __index = _G })
    env._G = env
    if requiresQuantity == "denied" then
        env.Enum.SecretCapability = { Scalar = 2 }
        env.hasallsecretcaps = function() error("secret value probe unavailable") end
    elseif requiresQuantity then
        env.Enum.SecretTag = { Quantity = 0 }
        env.hassecrettag = function(value, tag)
            assert(tag == env.Enum.SecretTag.Quantity, "status bars only require the Quantity tag")
            return hasQuantityTag(value)
        end
    end
    local ns = {
        L = setmetatable({}, { __index = function(_, key) return key end }),
        Helpers = { IsSecretValue = isSecret, ApplyBarStyle = noop },
    }
    dofile("tests/helpers/load_secret_caps.lua")(ns.Helpers, env)
    local path = "QUI_DamageMeter/damage_meter/damage_meter.lua"
    local file = assert(io.open(path))
    local source = file:read("*a")
    file:close()
    local load = assert(Instrument.loadString(source, path))
    setfenv(load, env)("QUI_DamageMeter", ns)
    return ns.QUI_DamageMeter
end

local function newRow(requiresQuantity)
    local function label()
        return {
            SetText = function(self, text) self.text = text end,
            SetFormattedText = function(self, format, ...) self.text = format:format(...) end,
            SetTextColor = noop,
            GetFont = function() return "font", 11, "OUTLINE" end,
        }
    end
    return {
        Name = label(),
        Value = label(),
        Icon = { SetTexture = noop, SetTexCoord = noop },
        Bar = {
            SetMinMaxValues = function(self, low, high)
                assert(not (rejectsValue(requiresQuantity, low) or rejectsValue(requiresQuantity, high)),
                    "SetMinMaxValues rejects damage-meter secrets without the Quantity tag")
                self.low, self.high = low, high
            end,
            SetValue = function(self, value)
                assert(not rejectsValue(requiresQuantity, value),
                    "SetValue rejects a secret value without the required capability")
                self.value = value
            end,
            SetStatusBarColor = noop,
        },
    }
end

local meter = loadMeter(true)
local parent = { windowID = 1, damageMeterType = 0 }
local breakdown = { parentWindowID = 1, parentWindow = parent }
for _, render in ipairs({
    function(row, source, max) meter.Window._SetRowSource(parent, row, source, max) end,
    function(row, source, max) meter.Breakdown._SetSpellRow(breakdown, row, source, max, 300) end,
    function(row, source, max) meter.Breakdown._SetTargetRow(breakdown, row, source, max) end,
}) do
    local row = newRow(true)
    local source = { name = "Entry", rank = 2, totalAmount = 25 }
    render(row, source, 100)
    assert(row.Bar.low == 0 and row.Bar.high == 100 and row.Bar.value == 25, "readable amounts should scale")
    local readableText = row.Value.text

    source.totalAmount = secretAmount
    render(row, source, secretMax)
    assert(row.Bar.low == 0 and row.Bar.high == 1 and row.Bar.value == 0, "secret max should clear the old fill")
    assert(rawequal(row.Value.text, secretText), "secret amount text should still reach the row")
    render(row, source, 100)
    assert(row.Bar.low == 0 and row.Bar.high == 1 and row.Bar.value == 0, "a secret amount can't size a bar")
    assert(rawequal(row.Value.text, secretText), "secret amount text should still reach the row")

    source.totalAmount = 25
    render(row, source, secretMax)
    assert(row.Bar.low == 0 and row.Bar.high == 1 and row.Bar.value == 0, "a secret max can't scale a readable amount")
    assert(row.Value.text == readableText, "a secret max should not affect the readable amount text")

    source.totalAmount = quantityAmount
    render(row, source, quantityMax)
    assert(rawequal(row.Bar.high, quantityMax) and rawequal(row.Bar.value, quantityAmount),
        "the bar accepts Blizzard-tagged Quantity values")
    render(row, source, secretMax)
    assert(row.Bar.high == 1 and row.Bar.value == 0, "a tagged amount can't make its untagged maximum usable")

    source.totalAmount = 40
    render(row, source, 200)
    assert(row.Bar.low == 0 and row.Bar.high == 200 and row.Bar.value == 40, "readable widths should recover")
end

local row = newRow(true)
parent.damageMeterType = 9
meter.Window._SetRowSource(parent, row, { name = "Death", totalAmount = secretAmount }, secretMax)
assert(row.Bar.low == 0 and row.Bar.high == 1 and row.Bar.value == 1, "Deaths should keep a full-width bar")

local spell = { name = "Entry", totalAmount = 25 }
meter.Breakdown._SetSpellRow(breakdown, row, spell, 100, 300)
meter.Breakdown._SetDeathRow(breakdown, row, { spellName = "Hit", amount = 12, currentHP = 50 }, 100)
assert(row.Bar.high == 1 and row.Bar.value == 0.5)
meter.Breakdown._SetSpellRow(breakdown, row, spell, 100, 300)
assert(row.Bar.high == 100 and row.Bar.value == 25, "recycled breakdown rows must restore the previous fill")

local deathEvent = { spellName = "Hit", amount = 12, currentHP = quantityAmount }
meter.Breakdown._SetDeathRow(breakdown, row, deathEvent, quantityMax)
assert(rawequal(row.Bar.high, quantityMax) and rawequal(row.Bar.value, quantityAmount),
    "death recap keeps secret health fill when Blizzard tags both quantities")
meter.Breakdown._SetDeathRow(breakdown, row, deathEvent, secretMax)
assert(row.Bar.high == 1 and row.Bar.value == 0 and row.Value.text == "-12",
    "an untagged death recap health value clears the fill and preserves damage text")

local restrictedMeter = loadMeter("denied")
parent.damageMeterType = 0
restrictedMeter.Window._SetRowSource(parent, row, { name = "Test", totalAmount = quantityAmount }, quantityMax)
assert(rawequal(row.Bar.high, quantityMax) and rawequal(row.Bar.value, quantityAmount))
restrictedMeter.Window._SetRowSource(parent, row, { name = "Test", totalAmount = secretAmount }, quantityMax)
assert(row.Bar.high == 1 and row.Bar.value == 0, "invalid fills must clear after denied probes")

local legacyMeter = loadMeter(false)
local legacyRow = newRow(false)
parent.damageMeterType = 0
legacyMeter.Window._SetRowSource(parent, legacyRow, { name = "Entry", totalAmount = secretAmount }, secretMax)
assert(rawequal(legacyRow.Bar.high, secretMax) and rawequal(legacyRow.Bar.value, secretAmount),
    "clients without the Quantity requirement should still pass secret amounts through")

Sentinel.RestoreSecretStub(restoreSecretStub)
print("OK: damage_meter_quantity_bar_test")
