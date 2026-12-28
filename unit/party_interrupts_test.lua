-- Exercise the registered events and rendered widgets with the real profile
-- defaults and secret sentinels. No client, group communications or inspection.
local env = dofile("tools/_addon_env.lua")
local h = env.BuildHarness({ noSeed = true })
local ns = h.ns
local db = h.db.profile.partyInterrupts
assert(not db.enabled and not db.friendlyPlates and not db.enemyPlates)
db.width = 274
local payload = assert(h.QUICore:ExportProfileSelectionToString({ "trackersTimers" }))
db.width = 150
assert(h.QUICore:ImportProfileSelectionFromString(payload, { "trackersTimers" }))
db = h.db.profile.partyInterrupts
assert(db.width == 274 and not db.enabled)

local secret = env.MakeSecret()
local frames, bars, plates, deferred = {}, {}, {}, {}
local now, group, raid, combat, instance, restricted = 100, true, false, false, false, false
local ticker, login
local function noop() end
local function Widget(kind, name, parent)
    local f = { parent = parent, shown = true, events = {} }
    f.SetClampedToScreen, f.SetWordWrap, f.SetJustifyH = noop, noop, noop
    f.SetAllPoints, f.SetColorTexture, f.SetTexCoord = noop, noop, noop
    f.SetTextColor, f.SetStatusBarColor, f.SetDesaturated = noop, noop, noop
    function f:SetParent(p) self.parent = p end
    function f:SetText(s) assert(s ~= secret) self.text = s end
    function f:SetTexture(t) assert(t ~= secret) self.texture = t end
    function f:SetMinMaxValues(_, max) self.max = max end
    function f:SetValue(v) self.value, self.native = v, nil end
    function f:SetHeight(v) self.height = v end
    function f:SetSize(w, ht) self.width, self.height = w, ht end
    function f:ClearAllPoints() self.point = nil end
    function f:SetPoint(...) self.point = { ... } end
    function f:SetShown(v) self.shown = v end
    function f:Show() self.shown = true end
    function f:Hide() self.shown = false end
    function f:CreateTexture() return Widget("Texture", nil, self) end
    function f:CreateFontString() return Widget("FontString", nil, self) end
    function f:RegisterEvent(event) self.events[event] = true end
    function f:RegisterUnitEvent(event, ...) self.events[event] = { ... } end
    function f:UnregisterAllEvents() self.events = {} end
    function f:SetScript(key, fn) self[key] = fn end
    if name then _G[name] = f end
    if kind == "StatusBar" then bars[#bars + 1] = f end
    if kind == "Frame" then frames[#frames + 1] = f end
    return f
end
_G.UIParent = Widget("Root")
_G.CreateFrame = Widget
_G.GetTime = function() return now end
_G.IsInGroup = function() return group end
_G.IsInRaid = function() return raid end
_G.IsInInstance = function() return instance, instance and "party" or "none" end
_G.InCombatLockdown = function() return combat end
_G.C_Timer = {
    After = function(delay, cb)
        if delay == 0 then cb() else deferred[#deferred + 1] = cb end
    end,
    NewTicker = function(_, cb)
        assert(not ticker)
        ticker = cb
        return { Cancel = function() ticker = nil end }
    end,
}
local function Advance(seconds)
    now = now + seconds
    if ticker then ticker() end
end
local people = {
    player = { "Self", "ROGUE", 260 },
    party1 = { "Frost", "MAGE", 64 },
    party2 = { "Winds", "SHAMAN" },
    party3 = { "PetOwner", "WARLOCK", 266 },
    party4 = { "Ice", "DEATHKNIGHT", 250 },
    partypet3 = { "Demon" },
    nameplate2 = { "Enemy" },
}
_G.UnitGUID = function(unit) return people[unit] and people[unit][1] end
_G.UnitIsDeadOrGhost = function(unit) return people[unit].dead or false end
_G.UnitIsConnected = function(unit) return not people[unit].offline end
_G.UnitClass = function(unit) return nil, people[unit][2] end
_G.UnitName = function(unit) return people[unit].name or people[unit][1] end
_G.UnitCanAttack = function(_, unit) return unit == "nameplate2" end
_G.C_SpecializationInfo = {
    GetInspectSpecialization = function(unit) return people[unit][3] or 0 end,
}
local cooldown = { isEnabled = true, isActive = false }
local native, durationReads = "native", 0
local override, lastQuery
local known = { [1766] = true }
_G.C_SpellBook = { IsSpellKnown = function(id) return known[id] or false end }
_G.C_Spell = {
    GetSpellTexture = function(id) return id end,
    GetSpellName = function(id) return tostring(id) end,
    GetSpellCooldown = function(id)
        assert(known[id] or id == override)
        lastQuery = id
        return cooldown
    end,
    GetSpellCooldownDuration = function(id, ignore)
        assert(known[id] and ignore)
        durationReads = durationReads + 1
        return native
    end,
}
_G.C_Secrets = { ShouldUnitSpellCastBeSecret = function() return restricted end }
_G.C_NamePlate = {
    GetNamePlateForUnit = function(unit) return plates[unit] end,
    GetNamePlates = function() return { plates.nameplate1 } end,
}
_G.Constants = { TraitConsts = { INSPECT_TRAIT_CONFIG_ID = -1 } }
local talent
_G.C_Traits = {
    HasValidInspectData = function() return true end,
    GetConfigInfo = function(id) assert(id == -1) return { treeIDs = { 7 } } end,
    GetTreeNodes = function(tree) assert(tree == 7) return { 8 } end,
    GetNodeInfo = function() return { activeEntry = { entryID = 9 }, activeRank = 1 } end,
    GetEntryInfo = function() return { definitionID = 11 } end,
    GetDefinitionInfo = function() return { spellID = talent } end,
}
ns.Helpers.ApplyFontWithFallback, ns.Helpers.ApplyBarStyle = noop, noop
ns.Helpers.GetClassColor = function() return 1, 1, 1 end
ns.UIKit = { ResolveFontPath = function() return "font" end }
-- Like core/cast_engine.lua, report whether the bar took the duration object.
ns.CastEngine = { ApplyTimerDriven = function(widget, value)
    widget.native = value
    return true
end }
ns.WhenLoggedIn = function(cb) login = cb end
local function Load(forever)
    ns.Client = { isForever = forever }
    frames, bars = {}, {}
    for _, file in ipairs({ "core/registry", "modules/dungeon/party_interrupt_spells",
        "modules/dungeon/party_interrupt_view", "modules/dungeon/party_interrupts" }) do
        assert(loadfile(file .. ".lua"))("QUI", ns)
    end
    login()
    return ns.PartyInterrupts, _G.QUI_PartyInterrupts
end
local tracker, host = Load(false)
-- Unit events live on one frame per party slot, everything else on a shared
-- frame. Deliver like the client: a unit event only reaches the frames that
-- registered its unit. The client also filters a unit it hides from addons.
local function Fire(event, ...)
    local unit = ...
    local listeners = {}
    for _, frame in ipairs(frames) do
        local registered = frame.events[event]
        if registered == true then
            listeners[#listeners + 1] = frame
        elseif registered then
            for _, token in ipairs(registered) do
                if token == unit or (unit == secret and #listeners == 0) then
                    listeners[#listeners + 1] = frame
                    break
                end
            end
        end
    end
    assert(#listeners == 1, ("%s reached %d listeners"):format(event, #listeners))
    listeners[1]:OnEvent(event, ...)
end
local function Registered(event)
    local count = 0
    for _, frame in ipairs(frames) do if frame.events[event] then count = count + 1 end end
    return count
end
local function Listening()
    for _, frame in ipairs(frames) do if next(frame.events) then return true end end
    return false
end
-- "player+pet,party1+partypet1,..." for every slot that receives the event.
local function Slots(event)
    local out = {}
    for _, frame in ipairs(frames) do
        local registered = frame.events[event]
        if type(registered) == "table" then out[#out + 1] = table.concat(registered, "+") end
    end
    return table.concat(out, ",")
end
local function Cast(unit, id, cast)
    Fire("UNIT_SPELLCAST_SUCCEEDED", unit, cast or tostring(now), id)
end
local function Check(index, name, value)
    local bar = bars[index]
    assert(bar and bar.shown and bar.label.text == name, name .. " missing at " .. index)
    assert(bar.time.text == value, name .. " expected " .. value .. ", got " .. tostring(bar.time.text))
end
local function Badge(plate)
    for _, frame in ipairs(frames) do
        if frame.parent == plate and frame.shown and frame.credit then return frame end
    end
end
assert(not host.shown and not ticker and not Listening())
tracker.Preview(true, "settings")
assert(host.shown and bars[5].shown and not ticker)
tracker.Preview(false, "settings")
assert(not host.shown and not Listening())
db.enabled = true
ns.Registry:RefreshByCategories({ "trackersTimers" })
assert(host.shown and host.width == 274 and not ticker)
assert(Slots("UNIT_SPELLCAST_SUCCEEDED")
    == "player+pet,party1+partypet1,party2+partypet2,party3+partypet3,party4+partypet4")
for _, event in ipairs({ "UNIT_PET", "UNIT_CONNECTION", "UNIT_NAME_UPDATE", "UNIT_FLAGS",
    "PLAYER_SPECIALIZATION_CHANGED" }) do
    assert(Slots(event) == "player,party1,party2,party3,party4", event .. " must follow party members only")
end
Check(1, "Self", "Ready")
Check(2, "Frost", "?")
Check(3, "Winds", "?")
assert(Registered("UNIT_SPELLCAST_SENT") == 0 and Registered("UNIT_SPELLCAST_FAILED") == 0)
Cast(secret, secret, secret)
Cast("party1", 1766)
Cast("party1", secret, secret)
Check(2, "Frost", "?")
assert(not ticker)
cooldown = { isEnabled = true, isActive = true, isOnGCD = true, startTime = now, duration = 1.5 }
Fire("SPELL_UPDATE_COOLDOWN", 1766)
Check(1, "Self", "?")
cooldown = { isEnabled = true, isActive = true, startTime = now, duration = 15, modRate = 1 }
Fire("SPELL_UPDATE_COOLDOWN", 1766)
Check(1, "Self", "15")
cooldown = { isEnabled = true, isActive = false }
Advance(16)
Check(1, "Self", "Ready")
assert(not ticker)

-- A duration object is a snapshot. Replace it on a matching update,
-- reuse it between events and confirm expiry even without a final event.
cooldown = { isEnabled = true, isActive = true, startTime = secret, duration = secret, modRate = secret }
Cast("player", 1766)
Fire("SPELL_UPDATE_COOLDOWN", 1766)
Check(1, "Self", "CD")
assert(bars[1].native == native and durationReads == 1)
Advance(1)
Fire("SPELL_UPDATE_COOLDOWN", 123)
assert(durationReads == 1)
native = "shortened"
Fire("SPELL_UPDATE_COOLDOWN", 123, 1766)
assert(bars[1].native == native and durationReads == 2, "shorter cooldown needs a fresh duration")
Advance(12)
native = "second kick"
Cast("player", 1766)
Fire("SPELL_UPDATE_COOLDOWN", 1766)
assert(bars[1].native == native and durationReads == 3, "new cast must replace the old timer")
Advance(15)
Check(1, "Self", "CD")
assert(ticker and durationReads == 3, "an estimate must never confirm readiness")
cooldown.isActive = false
Advance(1)
Check(1, "Self", "Ready")
assert(not ticker and not bars[1].native)

-- Only the cooldown event makes isOnGCD trustworthy. A hidden duration
-- object must not reach the status bar, and a held spell is never ready.
cooldown.isActive, cooldown.isOnGCD = true, true
Fire("SPELL_UPDATE_COOLDOWN", 1766)
Advance(1)
Check(1, "Self", "?")
assert(ticker and durationReads == 3)
native, cooldown.isOnGCD = secret, false
Fire("SPELL_UPDATE_COOLDOWN", 1766)
cooldown.isOnGCD = true
Advance(1)
Check(1, "Self", "CD")
assert(ticker and not bars[1].native and durationReads == 4)
cooldown.isEnabled, cooldown.isActive = false, false
Advance(1)
Check(1, "Self", "?")
assert(not ticker)
cooldown.isEnabled, cooldown.isActive, cooldown.isOnGCD = true, true, false
Cast("player", 1766)
Fire("SPELL_UPDATE_COOLDOWN", 1766)
cooldown = secret
Advance(16)
Check(1, "Self", "?")
assert(not ticker, "an unreadable spell must not advertise estimated readiness or poll forever")
cooldown = { isEnabled = true, isActive = false }
Fire("SPELL_UPDATE_COOLDOWN")
native = "native"

-- A status can lag the end of a plain timer by a frame.
cooldown = { isEnabled = true, isActive = true, startTime = now, duration = 15, modRate = 1 }
Fire("SPELL_UPDATE_COOLDOWN", 1766)
Advance(15)
assert(ticker)
cooldown.isActive = false
Advance(1)
Check(1, "Self", "Ready")
assert(not ticker)
cooldown = { isEnabled = true, isActive = true, startTime = now, duration = 15, modRate = 1.5 }
Fire("SPELL_UPDATE_COOLDOWN", 1766)
Check(1, "Self", "CD")
cooldown.isActive = false
Advance(10)
Check(1, "Self", "Ready")
assert(not ticker)

-- A spell can be spent without landing an interrupt. Only a separate,
-- attributed interruption qualifies for the conditional reduction.
Cast("party4", 47528)
talent = 378848
Fire("INSPECT_READY", "Ice")
Check(5, "Ice", "~15")
Fire("UNIT_SPELLCAST_INTERRUPTED", "nameplate2", secret, secret, secret)
Check(5, "Ice", "~15")
Fire("UNIT_SPELLCAST_CHANNEL_STOP", "nameplate2", secret, secret, "Ice")
Check(5, "Ice", "~12")
Advance(13)
Check(5, "Ice", "~Ready")
assert(not ticker)
Fire("UNIT_SPELLCAST_INTERRUPTED", "nameplate2", secret, secret, "Ice")
Check(5, "Ice", "?")
Cast("party4", 47528)
Check(5, "Ice", "~12")

Cast("party1", 2139)
Check(2, "Frost", "~25")
talent = secret
Fire("INSPECT_READY", "Frost")
Check(2, "Frost", "~25")
talent = 382297
Fire("INSPECT_READY", "Frost")
Check(2, "Frost", "~20")
people.party1.dead = true
Fire("UNIT_FLAGS", "party1")
Check(2, "Frost", "?")
people.party1.dead = false
Fire("UNIT_FLAGS", "party1")
Check(2, "Frost", "~20")
Cast("party2", 57994)
Check(3, "Winds", "~30")
people.party2[3] = 262
Fire("INSPECT_READY", "Winds")
Check(3, "Winds", "~12")
Cast("partypet3", 89766)
Advance(0.3)
Cast("party3", 119914, "command")
assert(bars[4].value < 30 and bars[4].icon.texture == 89766)
people.partypet3 = { "Replacement" }
Cast("partypet3", 19647)
Fire("UNIT_PET", "party3")
Check(4, "PetOwner", "?")
Cast("partypet3", 19647)
Check(4, "PetOwner", "~24")

people.party1, people.party2 = people.party2, people.party1
Fire("GROUP_ROSTER_UPDATE")
Check(2, "Winds", "~12")
Check(3, "Frost", "~20")
people.party1 = { "Different", "SHAMAN", 264 }
Fire("GROUP_ROSTER_UPDATE")
Check(2, "Different", "?")
Cast("party1", 57994)
Check(2, "Different", "~30")
people.party1.name = secret
Fire("UNIT_NAME_UPDATE", "party1")
Check(2, "Frost", "~20")
people.party1.name = nil
Fire("GROUP_ROSTER_UPDATE")
Check(2, "Different", "?")

cooldown = { isEnabled = true, isActive = true, startTime = now, duration = 14, modRate = 1 }
Fire("SPELL_UPDATE_COOLDOWN", 1766)
Check(1, "Self", "14")
cooldown = { isEnabled = true, isActive = true, startTime = secret, duration = secret, modRate = secret }
Fire("SPELL_UPDATE_COOLDOWN", secret)
Check(1, "Self", "CD")
assert(bars[1].native == "native")
cooldown = secret
Fire("SPELL_UPDATE_COOLDOWN")
Check(1, "Self", "?")
restricted = true
Fire("ADDON_RESTRICTION_STATE_CHANGED", 1, 1)
Advance(31)
Check(3, "Frost", "?")
assert(not ticker)
restricted = false
Fire("ADDON_RESTRICTION_STATE_CHANGED", 1, 0)
Cast("party2", 2139)
tracker.Preview(true, "layout")
Advance(3)
assert(bars[1].label.text == "Preview 1" and not ticker)
combat = true
Fire("PLAYER_REGEN_DISABLED")
Check(3, "Frost", "~17")
tracker.Preview(true, "settings")
assert(not tracker.IsPreview("settings"))
combat = false

db.friendlyPlates, db.enemyPlates = true, true
plates.nameplate1, plates.nameplate2 = { unitToken = "nameplate1" }, { unitToken = "nameplate2" }
people.nameplate1 = people.party2
tracker.Refresh()
assert(Badge(plates.nameplate1).time.text == "~17")
Fire("NAME_PLATE_UNIT_REMOVED", "nameplate1")
assert(not Badge(plates.nameplate1))
plates.nameplate1.IsForbidden = function() return true end
Fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
assert(not Badge(plates.nameplate1))
Fire("UNIT_SPELLCAST_INTERRUPTED", "nameplate2", "mob", 123, "Replacement")
assert(Badge(plates.nameplate2).credit.text == "PetOwner")
Fire("NAME_PLATE_UNIT_REMOVED", "nameplate2")
Fire("UNIT_SPELLCAST_INTERRUPTED", "nameplate2", "mob2", 123, "Ice")
deferred[1]()
assert(Badge(plates.nameplate2).credit.text == "Ice")
Advance(0.1)
Fire("SPELLS_CHANGED")
Fire("UNIT_PET", "party3")
Fire("PLAYER_REGEN_ENABLED")
assert(Badge(plates.nameplate2).credit.text == "Ice" and #deferred == 2,
    "routine rebuilds must preserve the original credit and its expiry")
deferred[2]()
assert(not Badge(plates.nameplate2))
plates.nameplate1.IsForbidden = nil
instance = true
Fire("CHALLENGE_MODE_START")
assert(not Badge(plates.nameplate1) and not ticker)
Check(3, "Frost", "?")
Cast("party2", 2139)
Check(3, "Frost", "~20")
tracker.Reset()
assert(not ticker)
db.dungeonsOnly, instance = true, false
tracker.Refresh()
assert(not host.shown and Registered("UNIT_SPELLCAST_SUCCEEDED") == 0 and Registered("UNIT_FLAGS") == 0)
db.dungeonsOnly = false
tracker.Refresh()
raid = true
Fire("GROUP_ROSTER_UPDATE")
assert(not host.shown)
raid, group = false, false
Fire("GROUP_ROSTER_UPDATE")
assert(not host.shown)
group = true
Fire("GROUP_ROSTER_UPDATE")
Cast("party2", 2139)
db.enabled = false
tracker.Refresh()
assert(not host.shown and not ticker and not Listening() and not Badge(plates.nameplate1))

-- Nameplates can run alone. Recycled tokens and hidden casts must not
-- continue to advertise a previously estimated ready time.
db.enabled, db.showBars = true, false
tracker.Refresh()
Cast("party2", 2139)
assert(not host.shown and Badge(plates.nameplate1).time.text == "~25" and ticker)
Fire("NAME_PLATE_UNIT_REMOVED", "nameplate1")
Advance(1)
assert(not ticker)
Fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
assert(Badge(plates.nameplate1).time.text == "~24")
Cast("party2", secret, secret)
Advance(26)
assert(Badge(plates.nameplate1).time.text == "?" and not ticker)
db.showBars = true
tracker.Refresh()
people.party2 = { "Healer", "PRIEST", 257 }
Fire("GROUP_ROSTER_UPDATE")
Check(3, "PetOwner", "?")
people.party2[3] = 258
Fire("PLAYER_SPECIALIZATION_CHANGED", "party2")
Cast("party2", 15487)
Check(3, "Healer", "~30")
people.party2[3] = 257
Fire("PLAYER_SPECIALIZATION_CHANGED", "party2")
Check(3, "PetOwner", "?")
assert(not ticker)

-- An inspect can be the first notification of a different build.
-- The old cached specialization cannot exclude a newly changed character.
Fire("PLAYER_SPECIALIZATION_CHANGED", "party2")
Check(3, "Healer", "?")
people.party2[3] = 258
Fire("INSPECT_READY", "Healer")
Cast("party2", 15487)
Check(3, "Healer", "~30")
people.party2[3] = 257
Fire("INSPECT_READY", "Healer")
Check(3, "PetOwner", "?")
assert(not ticker)
people.party2 = { "Druid", "DRUID", 102 }
Fire("GROUP_ROSTER_UPDATE")
Cast("party2", 78675)
people.party2[3] = 103
Fire("INSPECT_READY", "Druid")
Check(3, "Druid", "?")
assert(bars[3].icon.texture == 106839 and not ticker)

-- A hidden source can belong to any watched unit. Invalidate both a
-- ready estimate and a running estimate without erasing its countdown.
Cast("party2", 106839)
Advance(16)
Check(3, "Druid", "~Ready")
Cast("party1", 57994)
Cast(secret, secret, secret)
Check(3, "Druid", "?")
Check(2, "Different", "~30")
Advance(31)
Check(2, "Different", "?")

-- The observed secondary interrupt explains the credit. An unmatched
-- interruption later on must still retire the primary estimate.
people.party2 = { "Tank", "WARRIOR", 73 }
Fire("GROUP_ROSTER_UPDATE")
Cast("party2", 6552)
Advance(16)
Check(3, "Tank", "~Ready")
Cast("party2", 386071)
Fire("UNIT_SPELLCAST_INTERRUPTED", "nameplate2", "mob", 123, "Tank")
Check(3, "Tank", "~Ready")
Check(4, "Tank", "~90")
Advance(91)
Fire("UNIT_SPELLCAST_INTERRUPTED", "nameplate2", "mob", 123, "Tank")
Cast("party2", 386071)
Check(3, "Tank", "~Ready")
Check(4, "Tank", "~90")
Advance(1)
Fire("UNIT_SPELLCAST_INTERRUPTED", "nameplate2", "mob", 123, "Tank")
Check(3, "Tank", "?")
tracker.Reset()
assert(not Badge(plates.nameplate2) and not ticker)

-- Unlearning either interrupt must retire its row and pending checks.
people.player = { "Self", "WARRIOR", 73 }
known = { [6552] = true, [386071] = true }
cooldown = { isEnabled = true, isActive = false }
tracker.Refresh()
Cast("player", 6552)
Cast("player", 386071)
cooldown = { isEnabled = true, isActive = true, startTime = secret, duration = secret }
Fire("SPELL_UPDATE_COOLDOWN")
Check(1, "Self", "CD")
Check(2, "Self", "CD")
known[386071] = nil
Fire("PLAYER_TALENT_UPDATE")
Check(1, "Self", "CD")
Check(2, "Different", "?")
known[6552] = nil
Fire("SPELLS_CHANGED")
Check(1, "Different", "?")
assert(not ticker)

-- A local pet uses the verified pet bank. Invalidating the pet must
-- discard both the slot and the prior pet's cooldown.
people.player, people.pet = { "Self", "WARLOCK", 266 }, { "Guard" }
_G.Enum = { SpellBookSpellBank = { Pet = 1 } }
known = { [89766] = true }
C_SpellBook.FindSpellBookSlotForSpell = function(id) assert(id == 89766) return 4, 1 end
C_SpellBook.GetSpellBookItemCooldown = function(index, bank)
    assert(index == 4 and bank == 1)
    return { startTime = now, duration = 30, modRate = 1, isActive = true, isEnabled = true }
end
db.enabled = true
tracker.Refresh()
Check(1, "Self", "30")
local petDuration = "first pet cast"
local petCooldown = { startTime = secret, duration = secret, isActive = true, isEnabled = true }
C_SpellBook.GetSpellBookItemCooldown = function(index, bank)
    assert(index == 4 and bank == 1)
    return petCooldown
end
C_SpellBook.GetSpellBookItemCooldownDuration = function(index, bank, ignore)
    assert(index == 4 and bank == 1 and ignore)
    return petDuration
end
Fire("PET_BAR_UPDATE_COOLDOWN")
Check(1, "Self", "CD")
assert(bars[1].native == petDuration)
petDuration = "another pet cast"
Fire("PET_BAR_UPDATE_COOLDOWN")
assert(bars[1].native == petDuration and ticker)
petCooldown.isActive = false
Advance(1)
Check(1, "Self", "Ready")
assert(not ticker and not bars[1].native)
petCooldown.isActive = true
Fire("PET_BAR_UPDATE_COOLDOWN")
Check(1, "Self", "CD")
people.pet = { "NewGuard" }
petCooldown.isActive = false
Advance(1)
Check(1, "Self", "?")
assert(not ticker and not bars[1].native, "a recycled pet slot must be rejected before the roster event")
C_SpellBook.FindSpellBookSlotForSpell = function() return 4, 0 end
Fire("UNIT_PET", "player")
Check(1, "Self", "?")
assert(not ticker and not bars[1].native)

-- The command overrides are in the player spellbook. Sacrifice has no pet.
known = {}
C_SpellBook.IsSpellKnownOrInSpellBook = function(id) return id == override end
for _, id in ipairs({ 119910, 119914, 132409 }) do
    override, lastQuery = id, nil
    if id == 132409 then people.pet = nil end
    cooldown = { isEnabled = true, isActive = false }
    Fire("SPELLS_CHANGED")
    Check(1, "Self", "Ready")
    assert(lastQuery == id)
    cooldown = { isEnabled = true, isActive = true, startTime = now, duration = 24, modRate = 1 }
    Fire("SPELL_UPDATE_COOLDOWN", id, 119898)
    Check(1, "Self", "24")
end
override, C_SpellBook.IsSpellKnownOrInSpellBook = nil, nil
db.enabled = false
tracker.Refresh()
assert(not ticker)

-- Forever has ranked spells and different base cooldowns.
db.enabled, db.friendlyPlates, db.enemyPlates = true, false, false
db.showPlayer, db.showUnknown, db.showReady = false, false, false
people.party2 = { "Sneak", "ROGUE" }
tracker, host = Load(true)
assert(not host.shown)
assert(Slots("UNIT_SPELLCAST_SUCCEEDED")
    == "party1+partypet1,party2+partypet2,party3+partypet3,party4+partypet4",
    "a hidden player row must not watch the player")
Cast("party2", 1769)
Check(1, "Sneak", "~10")
Cast("party1", 10414)
Check(1, "Different", "~6")
Advance(11)
assert(not host.shown and not ticker)

-- A short global cooldown can mask the end of Earth Shock. Keep checking
-- even when the unknown row is hidden and the event-only GCD flag is stale.
tracker.Reset()
people.player = { "Self", "SHAMAN" }
known = { [10414] = true }
db.showPlayer, db.showReady = true, true
cooldown = { isEnabled = true, isActive = true, isOnGCD = true, startTime = now, duration = 6, modRate = 1 }
tracker.Refresh()
Check(1, "Self", "6")
cooldown = { isEnabled = true, isActive = true, startTime = now + 5, duration = 1.5, modRate = 1 }
Advance(6)
assert(not host.shown and ticker, "hidden global cooldown needs another check")
cooldown = { isEnabled = true, isActive = false }
Advance(1)
Check(1, "Self", "Ready")
assert(not ticker)

-- A rebuild cannot distinguish a hidden GCD from an interrupt timer.
cooldown = { isEnabled = true, isActive = true, isOnGCD = true, startTime = secret, duration = secret }
Fire("GROUP_ROSTER_UPDATE")
assert(not host.shown and ticker, "an ambiguous GCD must not produce a cooldown bar")
cooldown.isActive = false
Advance(2)
Check(1, "Self", "Ready")
assert(not ticker)

-- Shield Bash and Pummel may both be learned. Keep the last known
-- rank through unrelated rebuilds and follow the next observed switch.
people.player = { "Self", "WARRIOR" }
known = { [6552] = true, [1672] = true }
tracker.Refresh()
assert(lastQuery == 6552)
Cast("player", 1672)
cooldown = { isEnabled = true, isActive = true, startTime = now, duration = 12, modRate = 1 }
Fire("SPELL_UPDATE_COOLDOWN", 1672)
Check(1, "Self", "12")
Fire("GROUP_ROSTER_UPDATE")
assert(lastQuery == 1672 and bars[1].icon.texture == 72)
Check(1, "Self", "12")
cooldown = { isEnabled = true, isActive = true, startTime = now, duration = 10, modRate = 1 }
Fire("SPELL_UPDATE_COOLDOWN", 6552)
Cast("player", 6552)
Check(1, "Self", "10")
assert(lastQuery == 6552 and bars[1].icon.texture == 6552)
cooldown.isActive = false
Advance(11)
Check(1, "Self", "Ready")
assert(not ticker)
local probes = ns.SafeCallStats()["secret-probe"]
assert(not probes or probes.unexpected == 0, "unexpected error in a protected API read")
print("OK: party interrupt observations, privacy, talents, roster, UI and profiles")
