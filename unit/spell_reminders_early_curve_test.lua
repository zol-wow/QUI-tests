local sentinel = dofile("tests/helpers/secret_sentinel.lua")
sentinel.InstallSecretStub()
local remaining, alpha = sentinel.MakeSecretSentinel(), sentinel.MakeSecretSentinel()
local function noop() end
function CreateColor(_, _, _, a) return { a = a } end
local config = { showBeforeReady = true, beforeReadyTime = 5, glow = "none", animation = "none" }
local output = { show = false, ready = false }
local frame = {
    effectKey = "none:none", texture = { SetDesaturated = noop }, label = { SetText = noop },
    cooldown = { SetCooldownFromDurationObject = noop }, Show = noop,
    SetAlpha = function(self, value) self.alpha = value end,
    Hide = function(self) self.hidden = true end,
}
for _, retail in ipairs({ false, true }) do
    Enum = { LuaCurveType = { Step = 1 }, SecretCapability = retail and { Scalar = 2, Color = 32 } or nil }
    local count = 0
    local function create()
        count = count + 1
        return {
            SetType = function(_, t) assert(t == Enum.LuaCurveType.Step) end,
            AddPoint = function(self, x, y) self[x] = retail and y.a or y end,
            Evaluate = function(_, v) assert(rawequal(v, remaining)) return { a = alpha } end,
        }
    end
    C_CurveUtil = { [retail and "CreateColorCurve" or "CreateCurve"] = create }
    local ns = { Helpers = {} }
    dofile("tests/helpers/load_secret_caps.lua")(ns.Helpers)
    assert(loadfile("QUI_Reminders/spell_reminders/presentation.lua"))("QUI", ns)
    local duration = {
        GetRemainingDuration = function() assert(retail) return remaining end,
        EvaluateRemainingDuration = function() assert(not retail) return alpha end,
    }
    if retail then duration.EvaluateRemainingDuration = nil end
    frame.effectKey = "none:none"
    frame.earlyThreshold = nil
    for _ = 1, 2 do ns.SpellReminderPresentation.Draw(frame, config, output, duration) end
    assert(count == 1 and rawequal(frame.alpha, alpha))
    assert(frame.earlyCurve[0] == 0 and frame.earlyCurve[0.001] == 1 and frame.earlyCurve[5.001] == 0)
    frame.hidden = false
    ns.SpellReminderPresentation.Draw(frame, config, output, {})
    assert(frame.hidden, "a duration without a supported getter must not reveal an early reminder")
    frame.hidden, frame.earlyCurve, C_CurveUtil = false, nil, {}
    ns.SpellReminderPresentation.Draw(frame, config, output, duration)
    assert(frame.hidden, "a missing curve constructor must not reveal an early reminder")
end
print("OK: spell_reminders_early_curve_test")
