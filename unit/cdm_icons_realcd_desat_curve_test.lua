-- tests/unit/cdm_icons_realcd_desat_curve_test.lua
-- Run: lua tests/unit/cdm_icons_realcd_desat_curve_test.lua
-- luacheck: globals InCombatLockdown GetTime wipe CreateFrame C_Timer C_CurveUtil
--
-- The essential-icon saturation must be driven by the real-CD-only
-- (ignoreGCD) DurationObject through a step curve into Texture:SetDesaturation,
-- NOT by the Lua-decoded resolved mode via SetDesaturated(true). The mode is
-- only re-decided on the next SPELL_UPDATE_COOLDOWN, so a mode-gated
-- SetDesaturated lagged the real-CD->GCD transition by up to a GCD (icon stayed
-- dark seconds after the real cooldown ended). The curve binding is re-sampled
-- C-side every frame: dark while the real CD rolls, bright the instant it hits
-- zero, with the secret value never read in Lua.

local BuildCooldownStateContext = dofile("tests/helpers/cdm_context_builder_stub.lua")
local SecretSentinel = dofile("tests/helpers/secret_sentinel.lua")
local priorSecretProbe = SecretSentinel.InstallSecretStub()

local function noop() end

function InCombatLockdown() return false end
function GetTime() return 100 end
function wipe(tbl)
    for key in pairs(tbl) do
        tbl[key] = nil
    end
end

function CreateFrame()
    return {
        RegisterEvent = noop,
        RegisterUnitEvent = noop,
        UnregisterAllEvents = noop,
        SetScript = noop,
    }
end

C_Timer = {
    After = function(_, callback) callback() end,
    NewTimer = function()
        return { Cancel = noop }
    end,
}

-- Guardian Druid Thrash: a short real CD that, under Incarnation, is held
-- "active" by constant GCD from other abilities. The reference case for the
-- saturation lag this curve drive fixes.
local THRASH = 77758
local ITEM_ID = 241288
local ITEM_USE_SPELL = 91001

local fullDuration = { token = "full-duration" }

-- The real-CD-only (ignoreGCD) DurationObject. Its curve evaluation is the
-- secret-safe value that must flow into SetDesaturation.
local DESAT_FROM_CURVE = { token = "desat-from-real-cd-curve" }
local ITEM_DESAT_FROM_CURVE = { token = "item-desat-from-item-cd-curve" }
local realCdDurObj = {
    EvaluateRemainingPercent = function(_, curve)
        assert(curve ~= nil, "EvaluateRemainingPercent must receive the desat step curve")
        return DESAT_FROM_CURVE
    end,
}
local itemCdDurObj = {
    EvaluateRemainingPercent = function(_, curve)
        assert(curve ~= nil, "item cooldown desaturation must receive the desat step curve")
        return ITEM_DESAT_FROM_CURVE
    end,
}
local curveAddPoints = {}
C_CurveUtil = {
    CreateCurve = function()
        return {
            AddPoint = function(_, x, y)
                curveAddPoints[#curveAddPoints + 1] = { x = x, y = y }
            end,
        }
    end,
}

local ns = {
    Helpers = {
        GetGeneralFont = function() return "Fonts\\FRIZQT__.TTF" end,
        GetGeneralFontOutline = function() return "" end,
        CreateDBGetter = function()
            return function()
                return {
                    essential = {
                        desaturateOnCooldown = true,
                    },
                }
            end
        end,
        IsSecretValue = function() return false end,
        SafeValue = function(value) return value end,
        SafeToNumber = function(value) return value end,
        CanAccessTable = function(tbl) return type(tbl) == "table" end,
    },
    Addon = {
        db = {
            profile = { ncdm = {} },
            char = { ncdm = {} },
        },
    },
    CDMShared = {
        IsRuntimeEnabled = function() return true end,
        IsSafeNumeric = function(value) return type(value) == "number" end,
    },
    CDMSources = {
        QuerySpellUsable = function() return true, false end,
        QuerySpellCharges = function()
            error("desaturation path must not query spell charges (currentCharges is secret)")
        end,
        QuerySpellCooldown = function(spellID)
            if spellID == THRASH then
                return {
                    startTime = GetTime(),
                    duration = 6,
                    isActive = true,
                    isOnGCD = false,
                }
            end
            return nil
        end,
        -- Real-CD-only duration object query. ignoreGCD must be true so the
        -- returned remaining excludes the incidental GCD.
        QuerySpellCooldownDuration = function(spellID, ignoreGCD)
            assert(ignoreGCD == true,
                "real-CD desaturation must query GetSpellCooldownDuration with ignoreGCD=true")
            if spellID == THRASH then
                return realCdDurObj
            end
            return nil
        end,
    },
    CDMResolvers = {
        BuildCooldownStateContext = BuildCooldownStateContext,
        _textureCycleCache = {},
        _FinalizeImports = noop,
        Subscribe = noop,
        GetSpellTexture = function() return nil end,
        ResolveMacro = function() return nil end,
        GetEntryTexture = function() return nil end,
        IsAuraEntry = function(entry) return entry and entry.kind == "aura" end,
        ResolveSpellActiveState = function() return nil end,
        ResolveCooldownActivityState = function() return nil end,
        ResolveCooldownState = function(context)
            local entry = context and context.entry
            if entry and entry.id == ITEM_ID then
                return {
                    mode = "item-cooldown",
                    active = true,
                    isActive = true,
                    durObj = itemCdDurObj,
                    sourceID = "item-duration:" .. ITEM_ID,
                    spellID = ITEM_USE_SPELL,
                    isOnCooldown = true,
                    gcdOnly = false,
                }
            end
            local state = {
                cooldownID = 8203,
                viewerCategory = "essential",
                isActive = true,
                resolvedMode = "cooldown",
            }
            return {
                mode = "cooldown",
                active = true,
                isActive = true,
                durObj = fullDuration,
                sourceID = "mirror:8203:" .. THRASH,
                spellID = THRASH,
                isOnCooldown = true,
                gcdOnly = false,
                cooldownInfo = {
                    startTime = GetTime(),
                    duration = 6,
                    isActive = true,
                    isOnGCD = false,
                },
                cooldownInfoActive = true,
                cooldownInfoOnGCD = false,
                cooldownID = 8203,
                category = "essential",
                state = state,
            }
        end,
    },
    CDMIconFactory = {
        _FinalizeImports = noop,
        AcquireIcon = noop,
        ReleaseIcon = noop,
    },
    CDMRuntimeStore = {
        SetIconState = noop,
    },
    _OwnedGlows = {
        ClearPandemicState = function(icon)
            if icon and icon.PandemicGlow then
                icon.PandemicGlow:SetAlpha(0)
            end
        end,
    },
}

dofile("tests/helpers/load_cdm_icon_runtime.lua")(ns)
dofile("tests/helpers/load_secret_caps.lua")(ns.Helpers)
assert(loadfile("QUI_CDM/cdm/cdm_icon_renderer.lua"))("QUI", ns)

local function makeIcon()
    local desatAmount, desatBool
    local icon = {
        Cooldown = {
            SetCooldownFromDurationObject = noop,
            SetReverse = noop,
            SetSwipeTexture = noop,
            Clear = noop,
        },
        Icon = {
            SetDesaturated = function(_, value) desatBool = value end,
            SetDesaturation = function(_, value) desatAmount = value end,
            SetVertexColor = noop,
        },
        PandemicGlow = { SetAlpha = noop },
        _spellEntry = {
            id = THRASH,
            spellID = THRASH,
            kind = "cooldown",
            type = "spell",
            viewerType = "essential",
            name = "Thrash",
        },
    }
    return icon,
        function() return desatAmount end,
        function() return desatBool end
end

local function makeItemIcon(entryID, entryType)
    local desatAmount, desatBool
    local durationCalls, lastClearWhenZero = 0, nil
    local icon = {
        Cooldown = {
            SetCooldownFromDurationObject = function(_, value, clearWhenZero)
                durationCalls = durationCalls + 1
                lastClearWhenZero = clearWhenZero
                assert(value ~= nil)
            end,
            SetReverse = noop,
            SetSwipeTexture = noop,
            Clear = noop,
        },
        Icon = {
            SetDesaturated = function(_, value) desatBool = value end,
            SetDesaturation = function(_, value) desatAmount = value end,
            SetVertexColor = noop,
        },
        PandemicGlow = { SetAlpha = noop },
        _spellEntry = {
            id = entryID or ITEM_ID,
            itemID = entryID or ITEM_ID,
            kind = "cooldown",
            type = entryType or "item",
            viewerType = "essential",
            name = "Test Item",
        },
    }
    return icon,
        function() return desatAmount end,
        function() return desatBool end,
        function() return durationCalls end,
        function() return lastClearWhenZero end
end

-- Case 1: real CD rolling -> saturation is curve-driven off the real-CD-only
-- DurationObject (SetDesaturation gets the curve value), NOT a mode-gated
-- SetDesaturated(true).
do
    local icon, getAmount = makeIcon()
    local applied = ns.CDMIcons.ApplyResolvedCooldown(icon)
    assert(applied == true, "case1: real-CD spell should report an applied cooldown")
    assert(getAmount() == DESAT_FROM_CURVE,
        "case1: essential saturation must be driven by the real-CD-only DurationObject curve via SetDesaturation")
    assert(#curveAddPoints > 0, "case1: a desaturation step curve must be built")
end

do
    curveAddPoints = {}
    local realCdQueried = false
    ns.CDMSources.QuerySpellCooldownDuration = function(spellID, ignoreGCD)
        realCdQueried = true
        assert(ignoreGCD == true, "ignoreGCD must be true")
        if spellID == THRASH then return realCdDurObj end
        return nil
    end
    ns.CDMSources.QuerySpellCooldown = function(spellID)
        if spellID == THRASH then
            return {
                startTime = GetTime(),
                duration = 6,
                isActive = true,
                isOnGCD = false,
            }
        end
        return nil
    end

    local icon, getAmount, getBool = makeIcon()
    icon._spellEntry.hasCharges = true
    icon._blizzCooldown = {
        HasVisualDataSource_Charges = function() return true end,
    }
    local applied = ns.CDMIcons.ApplyResolvedCooldown(icon)
    assert(applied == true, "case2: charge spell should report an applied cooldown")
    assert(getAmount() ~= DESAT_FROM_CURVE,
        "case2: charge carve-out must NOT route saturation through the real-CD curve")
    assert(getBool() == false,
        "case2: charge spell with banked charges must stay saturated via SetDesaturated(false)")
    assert(realCdQueried == false,
        "case2: the real-CD duration must not even be queried when the charge carve-out keeps the icon saturated")

    realCdQueried = false
    local depletedIcon, depletedAmount = makeIcon()
    depletedIcon._spellEntry.hasCharges = true
    depletedIcon._blizzCooldown = {
        HasVisualDataSource_Charges = function() return false end,
    }
    applied = ns.CDMIcons.ApplyResolvedCooldown(depletedIcon)
    assert(applied == true, "case2: depleted charge spell should retain its cooldown")
    assert(depletedAmount() == DESAT_FROM_CURVE,
        "case2: depleted charge spell should retain cooldown desaturation")
    assert(realCdQueried == true,
        "case2: depleted charge spell should evaluate its real cooldown duration")
end

-- Case 3: item-cooldown phase must drive saturation from the item cooldown
-- DurationObject returned by the resolver. Querying the use spell's spell-CD
-- duration can report no real cooldown for item-backed trinkets.
do
    ns.CDMSources.QuerySpellCooldownDuration = function(spellID)
        if spellID == ITEM_USE_SPELL then
            error("item cooldown desaturation must use the resolved item DurationObject")
        end
        return nil
    end

    local icon, getAmount, _, _, getClearWhenZero = makeItemIcon()
    local applied = ns.CDMIcons.ApplyResolvedCooldown(icon)
    assert(applied == true, "case3: item cooldown should report an applied cooldown")
    assert(getAmount() == ITEM_DESAT_FROM_CURVE,
        "case3: item cooldown saturation must be driven by the item DurationObject curve")
    assert(getClearWhenZero() == true,
        "ordinary item duration objects should retain clear-when-zero behavior")
end

do
    local restrictedCurve = SecretSentinel.MakeSecretSentinel()
    local quantityCurve = SecretSentinel.MakeSecretSentinel()
    local curveOutput = restrictedCurve
    _G.Enum = { SecretTag = { Quantity = 0 } }
    _G.hassecrettag = function(value, tag)
        return tag == Enum.SecretTag.Quantity and rawequal(value, quantityCurve)
    end
    dofile("tests/helpers/load_secret_caps.lua")(ns.Helpers)
    ns.CDMSources.QuerySpellCooldownDuration = function()
        return { EvaluateRemainingPercent = function() return curveOutput end }
    end
    local onlyGCD = false
    local resolveCooldown = ns.CDMResolvers.ResolveCooldownState
    ns.CDMResolvers.ResolveCooldownState = function(context)
        if onlyGCD then
            return { mode = "gcd-only", spellID = THRASH, durObj = fullDuration }
        end
        return resolveCooldown(context)
    end

    local icon, getAmount, getBool = makeIcon()
    local setDesaturation = icon.Icon.SetDesaturation
    icon.Icon.SetDesaturation = function(self, value)
        assert(not issecretvalue(value) or _G.hassecrettag(value, Enum.SecretTag.Quantity),
            "Texture:SetDesaturation rejects an untagged secret duration curve result")
        setDesaturation(self, value)
    end

    assert(ns.CDMIcons.ApplyResolvedCooldown(icon), "untagged duration still drives the cooldown swipe")
    assert(getBool() == true, "an active cooldown stays grayscale with an untagged secret curve")

    onlyGCD = true
    ns.CDMIcons.ApplyResolvedCooldown(icon)
    assert(getBool() == false, "binary grayscale clears when only the GCD remains")

    onlyGCD = false
    curveOutput = quantityCurve
    assert(ns.CDMIcons.ApplyResolvedCooldown(icon), "the Quantity-tagged cooldown remains active")
    assert(rawequal(getAmount(), quantityCurve), "a compatible Quantity secret still reaches the curve sink")

    _G.Enum = { SecretCapability = { Scalar = 2 } }
    _G.hasallsecretcaps = function() error("secret value probe unavailable") end
    setDesaturation(icon.Icon, 0.6)
    dofile("tests/helpers/load_secret_caps.lua")(ns.Helpers)
    icon.Icon.SetDesaturation = function(self, value)
        if rawequal(value, restrictedCurve) then error("secret value requires Scalar") end
        setDesaturation(self, value)
    end
    ns.CDMIcons.ApplyResolvedCooldown(icon)
    assert(rawequal(getAmount(), quantityCurve), "compatible saturation must survive unavailable probes")
    curveOutput = restrictedCurve
    ns.CDMIcons.ApplyResolvedCooldown(icon)
    assert(getBool() == true, "rejected saturation must revert to grayscale")

    curveOutput = 0.8
    assert(ns.CDMIcons.ApplyResolvedCooldown(icon), "the readable cooldown remains active")
    assert(getAmount() == 0.8, "readable curve results retain their exact saturation")
end

SecretSentinel.RestoreSecretStub(priorSecretProbe)
print("OK cdm_icons_realcd_desat_curve_test")
