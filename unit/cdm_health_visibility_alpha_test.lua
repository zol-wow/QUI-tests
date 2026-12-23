local f = assert(io.open("QUI_CDM/cdm/hud_visibility.lua"))
local source = f:read("*a")
f:close()
local function extract(pattern)
    return assert(source:match(pattern .. ".-\nend")) .. "\n"
end
local code = extract("local _damagedAlphaCurve")
    .. extract("local function ApplyUnitframeVisibilityAlpha")
    .. extract("local function ApplyUnitframeListAlpha")
    .. extract("UpdateCDMVisibility = function%(")
    .. extract("UpdateUnitframesVisibility = function%(")
local function noop() end
local function settings() return { showWhenHealthBelow100 = true } end
local controller = { StopFade = noop, ShouldBeVisible = function() return false end }
local function frame()
    return { SetAlpha = function(self, value) self.alpha = value end }
end
for _, retail in ipairs({ true, false }) do
    local bar, player = frame(), frame()
    local health, scalar, color = 1, {}, {}
    local ns = {}
    local function curve()
        local points = {}
        return {
            SetType = noop,
            AddPoint = function(_, x, y) points[x] = y end,
            Evaluate = function(_, fraction)
                if fraction == scalar then return { a = color } end
                return points[math.floor(fraction)]
            end,
        }
    end
    local env = setmetatable({
        LibStub = noop, ns = ns, Enum = { SecretCapability = retail and {} or nil, LuaCurveType = { Step = 1 } },
        CreateColor = function(_, _, _, a) return { a = a } end,
        C_CurveUtil = { CreateCurve = curve, CreateColorCurve = curve },
        UnitHealthPercent = function(unit, predicted, numeric)
            assert(unit == "player" and predicted and (numeric == nil) == retail)
            if numeric then return numeric:Evaluate(health) end
            return health
        end,
        GetCDMFrames = function() return { bar } end,
        GetPlayerUnitframes = function() return { player } end,
        GetUnitframeFramesExcludingPlayer = function() return {} end,
        CDMVisibility = controller, UnitframesVisibility = controller,
        IsCDMMasterEnabled = function() return true end,
        GetCDMVisibilitySettings = settings, GetUnitframesVisibilitySettings = settings,
        ApplyReanchorViewerAlpha = noop,
    }, { __index = _G })
    setfenv(assert(loadfile("core/utils.lua")), env)("QUI", ns)
    setfenv(assert(loadfile("core/safecall.lua")), env)("QUI", ns)
    env.Helpers = ns.Helpers
    env.Helpers.IsEditModeActive, env.Helpers.IsLayoutModeActive = noop, noop
    setfenv(assert(loadstring(code)), env)()
    local function check(value, expected)
        health = value
        env.UpdateCDMVisibility()
        env.UpdateUnitframesVisibility()
        assert(bar.alpha == expected and player.alpha == expected)
    end
    check(1, 0)
    check(0.99, 1)
    if retail then check(scalar, color) end
    check(1, 0)
end
