-- tests/unit/cdm_spelldata_spells_changed_reconcile_guard_test.lua
-- Run: lua tests/unit/cdm_spelldata_spells_changed_reconcile_guard_test.lua
-- luacheck: globals InCombatLockdown GetTime wipe CreateFrame C_Timer C_ClassTalents
--
-- A SPELLS_CHANGED that changes nothing structural (a transient proc override
-- like Hammer of Light replacing Wake of Ashes) must NOT drive the full
-- container refresh (QUI_OnSpellDataChanged -> RefreshAll). That refresh tore
-- glows down/up and rewrote stack text on every proc. The debounced reconcile
-- now skips the refresh when no dormant spell was folded back AND the
-- persistent learned-cooldown set is unchanged across the rebuild. A real
-- talent/spec change moves that set, so it still refreshes.

local function noop() end
local knownSpells = {}
local learnedCooldowns = {}   -- spellID -> true: preferred id of a LEARNED slot

local inCombat = false
function InCombatLockdown() return inCombat end
function GetTime() return 100 end
_G.Enum = { SpellBookSpellBank = { Player = 0 } }
_G.C_SpellBook = {
    IsSpellKnownOrInSpellBook = function(id, bank, includeOverrides)
        assert(bank == 0 and type(includeOverrides) == "boolean")
        return knownSpells[id] == true
    end,
}
function wipe(tbl) for k in pairs(tbl) do tbl[k] = nil end end

-- Capture event frames so we can drive the SPELLS_CHANGED handler.
local frames = {}
function CreateFrame()
    local f = {
        events = {},
        RegisterEvent = function(self, e) self.events[e] = true end,
        RegisterUnitEvent = noop,
        UnregisterEvent = noop,
        UnregisterAllEvents = noop,
        SetScript = function(self, script, handler) self[script] = handler end,
    }
    frames[#frames + 1] = f
    return f
end

-- Run deferred callbacks (the SPELLS_CHANGED 0.3s debounce, Initialize's setup
-- timer) synchronously so each fired event resolves in-line.
C_Timer = {
    After = function(_, fn) fn() end,
    NewTicker = function() return { Cancel = noop } end,
    NewTimer = function() return { Cancel = noop } end,
}

C_ClassTalents = {
    GetActiveConfigID = function() return 777 end,
    GetActiveHeroTalentSpec = function() return 100 end,
}

local WAKE = 255937   -- base; stays known + learned across the HoL proc
local FIRE_BREATH = 357208

local essentialDB = {
    builtIn = true,
    ownedSpells = {
        { type = "spell", id = WAKE, kind = "cooldown", source = "blizzardCDM" },
        { type = "spell", id = FIRE_BREATH, kind = "cooldown", source = "blizzardCDM" },
    },
    dormantSpells = {},
    removedSpells = {},
}

-- The other builtin containers need a db with a non-nil ownedSpells so
-- SnapshotBlizzardCDM reports "ready" (steady state, not cold-login).
-- Without them, SnapshotUnsetBuiltinContainers reports not-ready and
-- Initialize()'s guaranteed cold-load-grace closer (Task 7) falls into
-- RunColdLoadReconcile's retry loop, which recurses forever against this
-- test's synchronous C_Timer.After stub.
local function ReadyDB()
    return { builtIn = true, ownedSpells = {}, dormantSpells = {}, removedSpells = {} }
end

local ns = {
    Addon = { db = { profile = { ncdm = {
        essential = essentialDB,
        utility = ReadyDB(),
        buff = ReadyDB(),
        trackedBar = ReadyDB(),
    } }, global = {} } },
    Helpers = {
        IsSecretValue = function() return false end,
        SafeValue = function(v) return v end,
        IsAuraOwnedByPlayerOrPet = function() return true end,
    },
    CDMShared = { IsRuntimeEnabled = function() return true end },
    CDMContainers = { GetAllContainerKeys = function() return { "essential" } end },
    -- Runtime reads ns.CDMCatalog directly; ns.CDMComposer is only the alias
    -- that ships in the LoadOnDemand options addon.
    CDMCatalog = {
        RebuildBlizzardCatalogMaps = function(spellToCDID, inCooldowns)
            for id in pairs(learnedCooldowns) do
                spellToCDID[id] = id
                inCooldowns[id] = true
            end
        end,
        -- SelectPersistentSpellID-backed learned set: base-stable. A proc
        -- override never adds the override id here, so the set is unchanged
        -- across a proc; a talent change adds/removes ids.
        RebuildCooldownLearnedPreferredIDs = function(outSet)
            for id in pairs(learnedCooldowns) do outSet[id] = true end
        end,
        CollectKnownCDMSpellIDs = function() end,
    },
}

-- Count container refreshes (the expensive path the guard avoids).
local refreshCount = 0
_G.QUI_OnSpellDataChanged = function() refreshCount = refreshCount + 1 end

knownSpells[WAKE] = true
knownSpells[FIRE_BREATH] = true
learnedCooldowns = { [WAKE] = true, [FIRE_BREATH] = true }

assert(loadfile("QUI_CDM/cdm/cdm_sources.lua"))("QUI", ns)
dofile("tests/helpers/load_cdm_spelldata_runtime.lua")(ns)
assert(loadfile("QUI_CDM/cdm/cdm_spelldata.lua"))("QUI", ns)

-- Initialize() creates the runtime event frame that owns the SPELLS_CHANGED
-- handler (timers run inline, so its deferred setup completes here too).
ns.CDMSpellData:Initialize()

local eventFrame
for _, f in ipairs(frames) do
    if f.events and f.events.SPELLS_CHANGED and f.OnEvent then eventFrame = f break end
end
assert(eventFrame, "spelldata should register a SPELLS_CHANGED event frame with an OnEvent handler")

local function fireSpellsChanged() eventFrame.OnEvent(eventFrame, "SPELLS_CHANGED") end

-- Baseline: establish the learned set + a clean refresh count.
ns.CDMSpellData:ReconcileAllContainers()
refreshCount = 0

-- CASE 1: proc-style SPELLS_CHANGED -- learned set unchanged, nothing shelved.
-- The debounced reconcile must NOT refresh.
fireSpellsChanged()
assert(refreshCount == 0,
    "SPELLS_CHANGED with no structural change (proc override) must not trigger a "
        .. "container refresh; got " .. refreshCount)

-- CASE 2: talent change -- a learned cooldown is added. The reconcile must
-- refresh.
knownSpells[88888] = true
learnedCooldowns = { [WAKE] = true, [FIRE_BREATH] = true, [88888] = true }
fireSpellsChanged()
assert(refreshCount == 1,
    "SPELLS_CHANGED that adds a learned cooldown (talent change) must refresh once; got "
        .. refreshCount)

-- CASE 3: talent change that drops a learned cooldown must also refresh.
refreshCount = 0
learnedCooldowns = { [WAKE] = true, [FIRE_BREATH] = true }
fireSpellsChanged()
assert(refreshCount == 1,
    "SPELLS_CHANGED that drops a learned cooldown must refresh once; got " .. refreshCount)

-- CASE 4: a dormant spell folded back into the list refreshes even when the
-- learned set is unchanged (the restore is itself a structural change).
refreshCount = 0
essentialDB.dormantSpells = { [424242] = { slot = 1 } }
fireSpellsChanged()
assert(refreshCount == 1,
    "SPELLS_CHANGED that folds a shelved spell back must refresh once; got " .. refreshCount)

-- CASE 5: steady state again -- after the fold cleared the shelf and the
-- learned set is stable, a further proc-style SPELLS_CHANGED is silent.
refreshCount = 0
fireSpellsChanged()
assert(refreshCount == 0,
    "a stable SPELLS_CHANGED after the shelf cleared must not refresh; got " .. refreshCount)

local GLAIVE, MANUAL = 185123, 424242
local slots = {
    [1001] = { spellID = GLAIVE, isKnown = true },
    [1002] = { spellID = WAKE, isKnown = true, overrideSpellID = 427453 },
}
_G.C_CooldownViewer = {
    GetCooldownViewerCategorySet = function(category)
        return category == 0 and { 1001, 1002 } or {}
    end,
    GetCooldownViewerCooldownInfo = function(id) return slots[id] end,
}
ns.SafeCall = function(_, fn, ...) return pcall(fn, ...) end
assert(loadfile("QUI_CDM/cdm/cdm_catalog.lua"))("QUI", ns)
essentialDB.ownedSpells = {
    { type = "spell", id = GLAIVE, kind = "cooldown", source = "blizzardCDM" },
    { type = "spell", id = WAKE, kind = "cooldown", source = "blizzardCDM" },
    { type = "spell", id = MANUAL, kind = "cooldown" },
}
local data = ns.CDMSpellData
data:RunColdLoadReconcile()
local visible = data:BuildSpellListFromOwned("essential")
assert(data:IsSpellKnown(GLAIVE), "the usability filter must recognize a learned cooldown")
assert(visible[1] and visible[1].spellID == GLAIVE,
    "learned Throw Glaive must render while the spellbook still reports unknown")
assert(#visible == 2 and visible[2].spellID == WAKE,
    "a transient override must preserve the learned base and leave the unknown manual entry hidden")

refreshCount = 0
knownSpells[MANUAL] = true
fireSpellsChanged()
assert(refreshCount == 1, "late spellbook readiness must refresh a saved manual cooldown")
assert(#data:BuildSpellListFromOwned("essential") == 3, "manual cooldown must now render")
fireSpellsChanged()
assert(refreshCount == 1, "stable spellbook and catalog must stay quiet")

inCombat = true
knownSpells[MANUAL] = false
fireSpellsChanged()
assert(refreshCount == 1, "combat must defer the visibility change")
inCombat = false
eventFrame.OnEvent(eventFrame, "PLAYER_REGEN_ENABLED")
assert(refreshCount == 2 and #data:BuildSpellListFromOwned("essential") == 2,
    "combat end must apply a deferred visibility change")
knownSpells[MANUAL] = true
fireSpellsChanged()

refreshCount = 0
knownSpells[GLAIVE] = true
fireSpellsChanged()
assert(refreshCount == 0, "spellbook confirmation of an already visible cooldown must stay quiet")

local glaive = slots[1001]
slots[1001] = nil
fireSpellsChanged()
assert(essentialDB.ownedSpells[1].id == GLAIVE and data:IsEntryApplicableForContainer("essential", essentialDB.ownedSpells[1]),
    "missing cooldown info must not discard or exclude the saved Throw Glaive entry")
assert(#data:BuildSpellListFromOwned("essential") == 3,
    "a partial catalog must allow the spellbook to confirm a missing cooldown")
refreshCount = 0
slots[1001] = glaive
fireSpellsChanged()
assert(refreshCount == 1 and #data:BuildSpellListFromOwned("essential") == 3,
    "restored cooldown info must refresh and render Throw Glaive")

knownSpells[WAKE] = false
knownSpells[427453] = true
ns.CDMSources.QueryOverrideSpell = function(id) return id == WAKE and 427453 or id end
fireSpellsChanged()
assert(data:IsEntryDormantForContainer("essential", essentialDB.ownedSpells[2]))
slots[1001] = nil
fireSpellsChanged()
assert(data:IsEntryDormantForContainer("essential", essentialDB.ownedSpells[2]),
    "an unrelated missing slot must not reactivate the replaced base")

local timeout
C_Timer.After = function(_, fn) timeout = fn end
for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "COOLDOWN_VIEWER_SPELL_OVERRIDE_UPDATED" }) do
    refreshCount = 0
    timeout = nil
    eventFrame.OnEvent(eventFrame, event)
    knownSpells[MANUAL] = not knownSpells[MANUAL]
    if event == "PLAYER_ENTERING_WORLD" then fireSpellsChanged() end
    inCombat = true
    timeout()
    assert(refreshCount == 0)
    inCombat = false
    eventFrame.OnEvent(eventFrame, "PLAYER_REGEN_ENABLED")
    assert(refreshCount == 1, event .. " must defer a pending refresh through combat")
end

refreshCount = 0
inCombat = true
ns._cdmColdLoadActive = true
data:RunColdLoadReconcile()
assert(refreshCount == 0 and not ns._cdmColdLoadActive)
inCombat = false
eventFrame.OnEvent(eventFrame, "PLAYER_REGEN_ENABLED")
eventFrame.OnEvent(eventFrame, "PLAYER_REGEN_ENABLED")
assert(refreshCount == 1, "combat-interrupted cold load must resume exactly once")

print("OK: cdm_spelldata_spells_changed_reconcile_guard_test")
