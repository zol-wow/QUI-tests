-- tests/unit/aura_events_nonroster_tooltip_scope_test.lua
-- Run: lua tests/unit/aura_events_nonroster_tooltip_scope_test.lua
--
-- Regression: mousing over a unit frame in a raid caused a significant FPS drop.
-- Root cause: core/aura_events.lua IsNonRosterEventInteresting let EVERY
-- non-roster UNIT_AURA token (nameplate1..40, mouseover, focus, boss, arena)
-- through whenever ANY GameTooltip was shown. In a raid/M+ the 40 enemy
-- nameplates ticking DoTs flood the dispatcher's queue/merge/fan-out the instant
-- a tooltip appears. The sole "all" subscriber (QoL tooltip mount line) only acts
-- on the unit the tooltip is showing and bails in combat, so all that work is
-- discarded. The predicate must scope the tooltip pass to the tooltip's own unit
-- (and drop everything but `target` in combat, where the subscriber bails).

local function noop() end

-- Controllable WoW environment ------------------------------------------------
local env = { inCombat = false, tooltipShown = false, tooltipUnit = nil }

function InCombatLockdown() return env.inCombat end
function wipe(tbl)
    for k in pairs(tbl) do tbl[k] = nil end
    return tbl
end

local tooltipHooks = {}
GameTooltip = {
    CanBeAccessedInContext = function() return not env.denied end,
    IsForbidden = function() return false end,
    IsShown = function()
        assert(not env.denied, "IsShown on denied GameTooltip")
        return env.tooltipShown
    end,
    GetUnit = function() return env.tooltipUnit and "SomeName" or nil, env.tooltipUnit end,
    HookScript = function(_, script, fn)
        tooltipHooks[script] = tooltipHooks[script] or {}
        tooltipHooks[script][#tooltipHooks[script] + 1] = fn
    end,
}
local function syncTooltip(shown, unit)
    env.tooltipShown, env.tooltipUnit = shown, unit
    local ev = shown and "OnShow" or "OnHide"
    for _, fn in ipairs(tooltipHooks[ev] or {}) do fn(GameTooltip) end
end

local createdFrames = {}
function CreateFrame()
    local f = {
        _onEvent = nil,
        _onUpdate = nil,
        _registeredEvents = {},
        _registeredUnits = {},
        RegisterEvent = function(self, event)
            self._registeredEvents[event] = true
        end,
        UnregisterEvent = function(self, event)
            self._registeredEvents[event] = nil
        end,
        UnregisterAllEvents = function(self)
            self._registeredEvents = {}
            self._registeredUnits = {}
        end,
        RegisterUnitEvent = function(self, event, unit)
            if event == "UNIT_AURA" then self._registeredUnits[unit] = true end
        end,
        Show = noop,
        Hide = noop,
        SetScript = function(self, script, handler)
            if script == "OnEvent" then self._onEvent = handler
            elseif script == "OnUpdate" then self._onUpdate = handler end
        end,
    }
    createdFrames[#createdFrames + 1] = f
    return f
end

-- Load the live dispatcher with a fresh namespace --------------------------------
local ns = {}
function LibStub() end
assert(loadfile("core/utils.lua"))("QUI", ns)
assert(loadfile("core/aura_events.lua"))("QUI", ns)
local AuraEvents = ns.AuraEvents
assert(AuraEvents, "core/aura_events.lua must publish ns.AuraEvents")

local lifecycleFrame, coalesceFrame
for _, f in ipairs(createdFrames) do
    if f._onEvent and f._registeredEvents["ADDON_RESTRICTION_STATE_CHANGED"] then lifecycleFrame = f end
    if f._onUpdate then coalesceFrame = f end
    assert(not f._registeredEvents["UNIT_AURA"], "dispatcher must never register global UNIT_AURA")
end
assert(lifecycleFrame, "could not find the lifecycle frame")
assert(coalesceFrame, "could not find the coalescing frame")

-- Record every unit dispatched to "all" subscribers.
local seen = {}
AuraEvents:Subscribe("all", function(unit) seen[unit] = (seen[unit] or 0) + 1 end)

local function fireUnit(unit)
    for _, f in ipairs(createdFrames) do
        if f._registeredUnits[unit] and f._onEvent then
            f._onEvent(f, "UNIT_AURA", unit, nil)
        end
    end
end
local function drain()
    seen = {}
    coalesceFrame._onUpdate(coalesceFrame)
end

local function test(n, f) print(n); f(); print("  ok") end

test("OOC tooltip on a nameplate: only that unit is registered and reaches 'all', not the storm", function()
    env.inCombat = false
    syncTooltip(true, "nameplate7")
    fireUnit("nameplate7")   -- the tooltip's own unit — must pass
    fireUnit("nameplate3")   -- unregistered enemy nameplate — zero delivery
    fireUnit("nameplate12")  -- ditto
    fireUnit("mouseover")    -- unregistered token — zero delivery
    drain()
    assert(seen["nameplate7"], "tooltip's own unit must reach 'all' subscribers")
    assert(not seen["nameplate3"], "non-tooltip nameplate must be dropped (FPS firehose)")
    assert(not seen["nameplate12"], "non-tooltip nameplate must be dropped (FPS firehose)")
    assert(not seen["mouseover"], "non-tooltip token must be dropped (FPS firehose)")
end)

test("In combat: tooltip registration parks, so only 'target' stays active", function()
    env.inCombat = true
    lifecycleFrame._onEvent(lifecycleFrame, "PLAYER_REGEN_DISABLED")
    fireUnit("nameplate7")   -- unregistered in combat
    fireUnit("nameplate3")
    fireUnit("target")       -- target consumer path stays alive
    drain()
    assert(not seen["nameplate7"], "in combat the storm must not flood the dispatcher")
    assert(not seen["nameplate3"], "in combat the storm must not flood the dispatcher")
    assert(seen["target"], "target must always reach 'all' (cdm target-debuff path)")
    env.inCombat = false
    lifecycleFrame._onEvent(lifecycleFrame, "PLAYER_REGEN_ENABLED")
end)

test("No tooltip shown: every non-roster non-target token stays unregistered", function()
    env.inCombat = false
    syncTooltip(false, nil)
    fireUnit("nameplate7")
    fireUnit("mouseover")
    drain()
    assert(not seen["nameplate7"], "no tooltip → nothing interesting")
    assert(not seen["mouseover"], "no tooltip → nothing interesting")
end)

test("Denied tooltip skips non-roster reads and keeps target dispatch", function()
    env.denied = true
    syncTooltip(true, "targettarget")
    fireUnit("targettarget")
    fireUnit("target")
    drain()
    assert(seen.target and not seen.targettarget)
    env.denied = false
    syncTooltip(true, "targettarget")
    fireUnit("targettarget")
    drain()
    assert(seen.targettarget)
end)

print("ALL PASS")
