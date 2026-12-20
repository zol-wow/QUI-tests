-- Run from the QUI checkout with lua tests/unit/groupframes_health_scheduling_test.lua
-- Exercise the real event handler, scheduler, roster reset and combat disable.
local file = assert(io.open("QUI_GroupFrames/groupframes/groupframes.lua", "rb"))
local source = file:read("*a")
file:close()

local function section(first, last)
    local start = assert(source:find(first, 1, true), first)
    local finish = assert(source:find(last, start, true), last)
    return source:sub(start, finish - 1)
end

local chunk = assert(loadstring(
    section("local powerThrottle = {}", "ns.QUI_GroupFrameIconLayout.HEADER_INIT_CONFIG_FUNC")
    .. section("local function GRU_DeferredWork()", 'eventFrame:SetScript("OnEvent", OnEvent)')
    .. section("function _state.UnregisterUnitEventsForUnit(unit)", "function _state.UnregisterAllUnitEventFrames()")
    .. section("function QUI_GF:Disable()", "local initFrame = CreateFrame")
    .. "return OnEvent, GRU_DeferredWork"))

local function noop() end
local function wipe(t)
    for k in pairs(t) do t[k] = nil end
end

local function fixture()
    local ms, drivers, timers = 0, {}, {}
    local function createFrame()
        local frame = {
            shown = true,
            Hide = function(self) self.shown = false end,
            Show = function(self) self.shown = true end,
            SetScript = function(self, name, fn) self[name] = fn end,
        }
        drivers[#drivers + 1] = frame
        return frame
    end
    local log = {}
    local function record(family)
        return function(frame)
            local key = family .. "/" .. frame.name
            local value = ms .. "=" .. frame.value
            log[key] = log[key] and log[key] .. "," .. value or value
        end
    end
    local map = { raid1 = { { name = "a" } }, raid2 = { { name = "b" } } }
    local missing = {}
    local gf = { initialized = true, unitFrameMap = map, RefreshAllFrames = noop }
    local state = {
        cachedModuleEnabled = true, healthThrottle = {}, healAbsorbThrottle = {},
        cachedMarkers = {}, unitGuidCache = {},
        unitEventFrames = {}, rangeListenerFrames = {}, unitEventRegistered = {},
    }
    local env = setmetatable({
        ns = {}, QUI_GF = gf, frameState = {}, _state = state, _range = { selfUnits = {}, cache = {}, cacheTime = {} },
        GetTime = function() return 100 + ms / 1000 end,
        UnitExists = function(unit) return not missing[unit] end,
        CreateFrame = createFrame, gruCoalesceFrame = { SetScript = noop }, wipe = wipe,
        C_Timer = { After = function(delay, fn)
            timers[#timers + 1] = { due = ms + delay * 1000, run = fn }
        end },
        UpdateHealth = record("health"), UpdatePower = record("power"),
        UpdateAbsorbs = record("absorb"), UpdateHealAbsorb = record("healAbsorb"),
        UpdateHealPrediction = record("healPred"),
        UnitGUID = function(unit) return unit end, IsSecretValue = function() return false end,
        RebuildUnitFrameMap = noop, UpdateHeaderSizes = noop, StartRangeCheck = noop,
        InCombatLockdown = function() return true end, UnregisterEvents = noop,
    }, { __index = _G })
    local onEvent, roster = setfenv(chunk, env)()
    -- Deliver events and frame ticks separately so an event can beat an overdue drain.
    local function send(at, event, unit)
        ms = at
        unit = unit or "raid1"
        for _, frame in ipairs(map[unit]) do frame.value = at end
        onEvent(nil, event or "UNIT_HEALTH", unit)
    end
    local function tick(at)
        ms = at
        for i = #timers, 1, -1 do
            if timers[i].due <= ms then table.remove(timers, i).run() end
        end
        for _, frame in ipairs(drivers) do
            if frame.shown and frame.OnUpdate then frame:OnUpdate() end
        end
    end
    local function expect(key, expected)
        assert(log[key] == expected, key .. " expected " .. expected .. ", got " .. tostring(log[key]))
    end
    local function idle()
        assert(#timers == 0, "orphaned timer")
        for _, frame in ipairs(drivers) do
            assert(not (frame.shown and frame.OnUpdate), "scheduler should sleep when idle")
        end
    end
    return {
        send = send, tick = tick, expect = expect, idle = idle,
        map = map, missing = missing, roster = roster, gf = gf, state = state,
    }
end

do
    local h = fixture()
    h.map.raid1[2] = { name = "spotlight" }
    h.send(0)
    h.send(80, "UNIT_MAXHEALTH")
    h.tick(99)
    h.expect("health/a", "0=0")
    h.tick(100)
    h.expect("health/a", "0=0,100=80")
    h.send(110)
    h.tick(180)
    h.expect("health/a", "0=0,100=80")
    h.tick(200)
    h.expect("health/a", "0=0,100=80,200=110")
    h.expect("health/spotlight", "0=0,100=80,200=110")
    h.idle()
end

do
    local h = fixture()
    h.send(0)
    h.send(80)
    h.send(110) -- the UI stalled before the 100 ms tick
    h.tick(110)
    h.tick(180)
    h.expect("health/a", "0=0,110=110")
    h.idle()
    h.send(190)
    h.send(210) -- event wins at the exact deadline
    h.send(220)
    h.tick(220)
    h.tick(309)
    h.expect("health/a", "0=0,110=110,210=210")
    h.tick(310)
    h.expect("health/a", "0=0,110=110,210=210,310=220")
    h.idle()
end

do
    local h = fixture()
    h.send(0)
    h.send(40, "UNIT_HEALTH", "raid2")
    h.send(60, "UNIT_HEALTH", "raid2") -- later deadline enters the queue first
    h.send(80)
    h.send(90)
    h.tick(100)
    h.expect("health/a", "0=0,100=90")
    h.expect("health/b", "40=40")
    h.send(120)
    h.tick(140)
    h.expect("health/b", "40=40,140=60")
    h.tick(200)
    h.expect("health/a", "0=0,100=90,200=120")
    h.idle()
end

do
    local h = fixture()
    local events = {
        power = "UNIT_POWER_UPDATE", absorb = "UNIT_ABSORB_AMOUNT_CHANGED",
        healAbsorb = "UNIT_HEAL_ABSORB_AMOUNT_CHANGED", healPred = "UNIT_HEAL_PREDICTION",
    }
    for _, at in ipairs({ 0, 20, 40, 80 }) do
        for _, event in pairs(events) do h.send(at, event) end
    end
    h.tick(100)
    for family in pairs(events) do h.expect(family .. "/a", "0=0,100=80") end
    h.send(150, "UNIT_POWER_FREQUENT")
    h.tick(200)
    h.expect("power/a", "0=0,100=80,200=150")
    h.idle()
end

do
    local h = fixture()
    h.send(0, "UNIT_POWER_UPDATE")
    h.send(20, "UNIT_POWER_FREQUENT")
    h.send(40, "UNIT_MAXPOWER")
    h.send(80, "UNIT_POWER_UPDATE")
    h.tick(100)
    h.expect("power/a", "0=0,40=40")
    h.tick(150) -- actual drain time becomes the start of the next window
    h.send(160, "UNIT_POWER_UPDATE")
    h.tick(240)
    h.expect("power/a", "0=0,40=40,150=80")
    h.tick(250)
    h.expect("power/a", "0=0,40=40,150=80,250=160")
    h.idle()
end

do
    local h = fixture()
    for _, at in ipairs({ 0, 80 }) do
        h.send(at)
        h.send(at, "UNIT_HEALTH", "raid2")
    end
    h.map.raid1 = nil
    h.missing.raid2 = true
    h.tick(100)
    h.expect("health/a", "0=0")
    h.expect("health/b", "0=0")
    h.idle()
end

do
    local h = fixture()
    h.send(0)
    h.send(20)
    h.roster()
    h.idle()
    h.send(40)
    h.send(60)
    h.tick(100)
    h.expect("health/a", "0=0,40=40")
    h.gf:Disable()
    h.idle()
    h.state.cachedModuleEnabled = true
    h.send(120)
    h.tick(140)
    h.expect("health/a", "0=0,40=40,120=120")
    h.idle()
end

do
    local h = fixture()
    h.send(0)
    h.send(20)
    h.state.UnregisterUnitEventsForUnit("raid1")
    h.idle()
    h.map.raid1 = { { name = "replacement" } }
    h.send(40)
    h.tick(100)
    h.expect("health/replacement", "40=40")
    h.idle()
end

print("PASS groupframes_health_scheduling_test")
