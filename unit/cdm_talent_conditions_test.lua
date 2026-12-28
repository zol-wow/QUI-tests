-- End-to-end from the active config through the curated list, layout and alerts.
local frames, timers, sounds, voices = {}, {}, {}, {}
local combat, config, scans, saves = false, 1, 0, 0
local ns
local secret = {}
local function noop() end
_G.issecretvalue = function(value) return value == secret end
_G.InCombatLockdown = function() return combat end
_G.IsSpellKnown = function(id) return id ~= 200 end
_G.IsPlayerSpell = function() return false end
_G.wipe = function(t) for k in pairs(t) do t[k] = nil end end
_G.CopyTable = function(t)
    local result = {}
    for k, v in pairs(t) do result[k] = type(v) == "table" and CopyTable(v) or v end
    return result
end
_G.CreateFrame = function()
    local frame = { events = {}, RegisterUnitEvent = noop, UnregisterAllEvents = noop }
    function frame:SetScript(name, callback) self[name] = callback end
    function frame:RegisterEvent(event) self.events[event] = true end
    function frame:UnregisterEvent(event) self.events[event] = nil end
    frames[#frames + 1] = frame
    return frame
end
_G.C_Timer = { After = function(_, callback) timers[#timers + 1] = callback end }
local function Drain()
    while timers[1] do table.remove(timers, 1)() end
end

local nodes = {
    [1] = { activeRank = 1, ranksPurchased = 0, activeEntry = { entryID = 11 }, entryIDs = { 11, 12 } },
    [2] = { activeRank = 2, activeEntry = { entryID = 13 }, entryIDs = { 13 } },
    [3] = { activeRank = 0, activeEntry = { entryID = 14 }, entryIDs = { 14 } },
    [4] = { activeRank = 1, subTreeActive = false, activeEntry = { entryID = 15 }, entryIDs = { 15 } },
    [5] = { activeRank = secret, entryIDs = { 16 } },
    [6] = { activeRank = 1, entryIDs = { 17 } },
    [7] = { activeRank = 0, isVisible = false, entryIDs = { 16, 18 } },
}
_G.C_ClassTalents = { GetActiveConfigID = function()
    scans = scans + 1
    assert(not combat or ns._inInitSafeWindow)
    return config
end }
_G.C_Traits = {
    GetConfigInfo = function(id)
        if id == 999 then error("secret value") end
        return { treeIDs = { 51, 52 } }
    end,
    GetTreeNodes = function(tree) return tree == 51 and { 1, 2, 3 } or { 4, 5, 6, 7 } end,
    GetNodeInfo = function(_, id) return nodes[id] end,
    GetEntryInfo = function(_, id) return { definitionID = id + 10 } end,
    GetDefinitionInfo = function(id) return { spellID = id + 80, overriddenSpellID = 200 } end,
}

local function Spell(id)
    return { type = "spell", kind = "cooldown", id = id, row = 1 }
end
local entry = Spell(200)
entry.quiAlerts = {
    available = { enabled = true, sound = "Bell" },
    onCooldown = { enabled = true, mode = "tts", text = "Used" },
}
local essential = {
    ownedSpells = { Spell(100), entry, Spell(300) },
    row1 = { iconCount = 3, iconSize = 32, padding = 2 },
    spellOverrides = { [200] = { sizeOverride = 48, glowEnabled = false } },
}
local utility = { ownedSpells = { Spell(200) } }
local custom = { containerType = "customBar", entries = { Spell(200) } }
local ncdm = { essential = essential, utility = utility, containers = { custom = custom } }
ns = {
    L = setmetatable({}, { __index = function(_, key) return key end }),
    Addon = { db = { profile = { ncdm = ncdm }, global = {} } },
    Helpers = { IsSecretValue = issecretvalue, SafeValue = function(v) return v end },
    CDMShared = { IsRuntimeEnabled = function() return true end },
    CDMSources = {
        QueryOverrideSpell = function(id) return id == 200 and 201 or id end,
        QueryBaseSpell = function(id) return id == 201 and 200 or id end,
    },
    CDMContainers = {
        SaveActiveSpecProfile = function() saves = saves + 1 end,
        GetContainers = function()
            return { { key = "essential", settings = essential }, { key = "utility", settings = utility } }
        end,
    },
    Announce = {
        PlaySound = function(sound) sounds[#sounds + 1] = sound end,
        Speak = function(text) voices[#voices + 1] = text end,
    },
}
dofile("tests/helpers/load_cdm_spelldata_runtime.lua")(ns)
assert(loadfile("core/safecall.lua"))("QUI", ns)
local queue = dofile("tools/_combat_queue.lua")(ns)
local function Load(name)
    assert(loadfile("QUI_CDM/cdm/" .. name .. ".lua"))("QUI", ns)
end
Load("cdm_talent_conditions")
local events = frames[#frames]
local function Fire(event, ...)
    assert(events.events[event], event)
    events:OnEvent(event, ...)
end
Load("cdm_alerts")
Load("cdm_spelldata")
Load("cdm_layout")
Load("settings/composer")
local rules, data = ns.CDMTalentConditions, ns.CDMSpellData
local refreshes = 0
local list
_G.QUI_OnSpellDataChanged = function()
    assert(not combat)
    refreshes = refreshes + 1
    list = data:BuildSpellListFromOwned("essential")
    ns.CDMAlerts.RequestNativeSoundRefresh()
end

Fire("PLAYER_TALENT_UPDATE")
assert(#data:GetSpellList("essential") == 3 and scans == 0 and #timers == 0)
local draft = { [101] = true, [102] = false, [103] = true, [104] = false, [105] = false }
assert(data:SetTalentConditions("essential", 2, entry, draft))
draft[101] = false
Drain()
assert(scans == 1 and saves == 1 and #list == 3)
assert(list[2].id == 200 and list[2].overrideSpellID == 201 and list[2].talentConditions[101])
assert(list[2].quiAlerts == entry.quiAlerts and data:GetSpellOverride("essential", 200).sizeOverride == 48)
assert(not rules.Check({ [101] = true, [102] = true }))
assert(not rules.Check({ [101] = true, [103] = false }))
assert(not rules.Check({ [101] = true, [104] = true }))
-- A hidden copy of spell 106 cannot prove absence while its visible rank is secret.
assert(not rules.Check({ [106] = false }) and not rules.Check({ [107] = false }))
assert(rules.Check({ [108] = false }))
assert(not data:SetTalentConditions("essential", 2, entry, { [101] = true, [102] = true }))
assert(not data:SetTalentConditions("essential", 2, entry, { [109] = false }))
assert(not data:SetTalentConditions("essential", 2, entry, { [101] = 1 }))
assert(not data:SetTalentConditions("essential", 2, entry, { [-1] = true }))
assert(not data:SetTalentConditions("essential", 1, entry, {}))
assert(not data:SetTalentConditions("utility", 1, entry, {}))
assert(saves == 1 and entry.talentConditions[101] == true)

local icon = { _spellEntry = list[2] }
local function State(onCooldown)
    ns.CDMAlerts.OnStateChanged(icon, { key = "same", isOnCooldown = onCooldown })
end
State(false)
State(true)
-- Other players and non-class configs must not silence an existing icon
-- or drop it from a viewer-driven layout refresh, even during lockdown.
for _, locked in ipairs({ false, true }) do
    combat = locked
    Fire("PLAYER_SPECIALIZATION_CHANGED", "raid7")
    Fire("TRAIT_CONFIG_UPDATED", 99)
    assert(rules.AllowsAlert(icon._spellEntry))
    assert(#data:BuildSpellListFromOwned("essential") == 3)
    assert(scans == 1 and #timers == 0)
end
State(false)
assert(sounds[1] == "Bell" and voices[1] == "Used")
combat = false
queue.CombatEnd()
assert(#timers == 0)
State(true)
for _ = 1, 100 do State(true) end
assert(scans == 1)

-- Same config ID, another choice. Suppress stale frames immediately.
nodes[1].activeEntry.entryID = 12
Fire("TRAIT_CONFIG_UPDATED", config)
assert(not rules.AllowsAlert(icon._spellEntry))
Fire("PLAYER_TALENT_UPDATE")
assert(#timers == 1)
State(false)
Drain()
State(true)
State(false)
assert(#sounds == 1 and #voices == 2 and not icon._quiAlertState)
assert(scans == 2 and refreshes == 2 and saves == 1)
assert(#list == 2 and list[1].id == 100 and list[2].id == 300)
local layout = ns.CDMLayout.BuildIconLayout(essential, list)
assert(layout.metrics.rawContentWidth == 66 and layout.placements[2].x - layout.placements[1].x == 34)
-- Exercise the native placement path too. The excluded frame must lose its
-- claim and cannot reserve a click target between the two remaining icons.
Load("cdm_reanchor_runtime")
local native = { [100] = {}, [200] = {}, [300] = {} }
local dropped, slots = {}, 0
local runtime = ns.CDMReanchorRuntime.New({
    bridge = {
        InstallAnchorGuard = noop, OverlayRect = noop,
        Sink = function(_, frame) dropped[frame] = true end,
    },
    wiring = {
        GetViewerForKey = function() return {} end,
        BuildFrameMap = function() return native, { native[100], native[200], native[300] } end,
        MatchCuratedToFrames = function(_, curated)
            local matched, claimed = {}, {}
            for i, resolved in ipairs(curated) do
                local frame = native[resolved.id]
                matched[i] = { entry = resolved, frame = frame }
                claimed[frame] = true
            end
            return matched, {}, claimed
        end,
    },
    getContainer = function() return {} end,
    getSettings = function() return essential end,
    getCurated = function(key) return data:BuildSpellListFromOwned(key) end,
    buildLayout = ns.CDMLayout.BuildIconLayout,
    positionClickSlot = function() slots = slots + 1 return {} end,
    updateClickOverlay = noop,
})
assert(runtime:RefreshContainer("essential") == 2 and slots == 2)
assert(dropped[native[200]] and not dropped[native[100]] and not dropped[native[300]])
assert(not runtime:GetEntryForFrame(native[200]))
assert(#essential.ownedSpells == 3 and #data:GetSpellList("utility") == 1)
assert(#_G.QUI_GetCDMPreviewEntries("essential", essential) == 2)
assert(#_G.QUI_GetCDMPreviewEntries("utility", utility) == 1)
assert(data:SetTalentConditions("custom", 1, custom.entries[1], { [102] = true }))
Drain()
assert(#_G.QUI_GetCDMPreviewEntries("custom", custom) == 1)

combat = true
nodes[1].activeEntry.entryID = 11
Fire("ACTIVE_COMBAT_CONFIG_CHANGED")
Fire("SELECTED_LOADOUT_CHANGED")
assert(not data:SetTalentConditions("essential", 2, entry, {}))
assert(not rules.Matches(entry.talentConditions))
assert(#timers == 0 and scans == 2 and #list == 2)
combat = false
queue.CombatEnd()
Drain()
assert(scans == 3 and #list == 3 and #_G.QUI_GetCDMPreviewEntries("custom", custom) == 0)
assert(runtime:RefreshContainer("essential") == 3 and runtime:GetEntryForFrame(native[200]))
State(false)
assert(#sounds == 1, "restore silently")

-- An unavailable configuration is never evidence that a talent is absent.
assert(data:SetTalentConditions("essential", 2, entry, { [102] = false }))
Drain()
for _, unavailable in ipairs({ false, secret, 999 }) do
    config = unavailable
    Fire("PLAYER_SPECIALIZATION_CHANGED", "player")
    Drain()
    assert(#list == 2 and not rules.Matches(entry.talentConditions))
end
config = 2
Fire("SPELLS_CHANGED")
Drain()
assert(#list == 3)

-- A draft choice must not affect the alert or icon until committed.
nodes[1].entryIDsWithCommittedRanks = { 11 }
nodes[1].activeEntry.entryID = 12
C_Traits.ConfigHasStagedChanges = function() return true end
Fire("TRAIT_CONFIG_LIST_UPDATED")
Drain()
assert(#list == 3)
C_Traits.ConfigHasStagedChanges = function() return false end
Fire("TRAIT_SUB_TREE_CHANGED")
Drain()
assert(#list == 2)

assert(data:SetTalentConditions("essential", 2, entry, {}))
Drain()
assert(entry.talentConditions == nil and entry.quiAlerts.available.enabled and entry.row == 1)
assert(essential.spellOverrides[200].glowEnabled == false)
icon._spellEntry = list[2]
State(true)
assert(data:SetTalentConditions("essential", 2, entry, { [101] = true }))
State(false)
assert(#sounds == 1, "an old icon must go silent as soon as its rule changes")
Drain()

-- A duplicate on another bar must keep its own alert registration.
local added, removed = 0, 0
_G.C_UnitAuras = {
    AddAuraSound = function() added = added + 1 return added end,
    RemoveAuraSound = function() removed = removed + 1 end,
}
ns.CDMCustomAuraRuns = { ResolveAuraConfig = function()
    return { unit = "player", includeSpellIDs = { [200] = true } }
end }
entry.quiAlerts.auraApplied = { enabled = true, sound = "Bell.ogg" }
utility.ownedSpells[1].quiAlerts = CopyTable(entry.quiAlerts)
ns.CDMAlerts.ReconcileNativeSounds()
assert(added == 1 and removed == 0)
assert(data:SetTalentConditions("utility", 1, utility.ownedSpells[1], { [101] = true }))
Drain()
assert(added == 1 and removed == 1 and #data:GetSpellList("utility") == 0)
nodes[1].activeEntry.entryID = 11
Fire("PLAYER_TALENT_UPDATE")
Drain()
assert(added == 2 and removed == 1 and #data:GetSpellList("utility") == 1)
assert(#list == 3 and list[2].id == 200 and list[2].overrideSpellID == 201)
assert(not rules.Supports("buff", {}, Spell(200)))
assert(not rules.Supports("custom", custom, { kind = "aura" }))

-- A combat reload can request the list before the containers' safe window.
-- Such a lookup must not cache a failed match through RefreshAll(true).
combat = true
Load("cdm_talent_conditions")
rules, events = ns.CDMTalentConditions, frames[#frames]
local before = scans
Fire("PLAYER_ENTERING_WORLD", false, true)
assert(#data:BuildSpellListFromOwned("essential") == 2 and scans == before)
ns._inInitSafeWindow = true
local reloaded = data:BuildSpellListFromOwned("essential")
ns._inInitSafeWindow = nil
assert(#reloaded == 3 and rules.AllowsAlert(reloaded[2]) and scans == before + 1)
assert(#data:BuildSpellListFromOwned("utility") == 1 and scans == before + 1)

-- List updates may describe unrelated loadouts. Keep the current snapshot
-- until it is safe to reconcile, then evaluate the committed change once.
nodes[1].activeEntry.entryID = 12
Fire("TRAIT_CONFIG_LIST_UPDATED")
Fire("SELECTED_LOADOUT_CHANGED")
Fire("TRAIT_CONFIG_UPDATED", secret)
Fire("TRAIT_CONFIG_UPDATED", config)
Fire("PLAYER_TALENT_UPDATE")
assert(rules.AllowsAlert(reloaded[2]) and #data:BuildSpellListFromOwned("essential") == 3)
assert(#timers == 0 and scans == before + 1)
combat = false
queue.CombatEnd()
Drain()
assert(#list == 2 and scans == before + 2 and not rules.AllowsAlert(reloaded[2]))

-- A cold reload with no readable config must still retry on combat exit
-- even if no talent event arrives in the meantime.
Load("cdm_talent_conditions")
events = frames[#frames]
combat, config = true, nil
Fire("PLAYER_ENTERING_WORLD", false, true)
ns._inInitSafeWindow = true
assert(#data:BuildSpellListFromOwned("essential") == 2)
ns._inInitSafeWindow = nil
combat, config, nodes[1].activeEntry.entryID = false, 2, 11
queue.CombatEnd()
Drain()
assert(#list == 3)

-- One shared custom bar follows the player between specs without losing
-- an exclusion when the second spec cannot select that talent.
assert(data:SetTalentConditions("custom", 1, custom.entries[1], { [108] = false }))
Drain()
assert(#_G.QUI_GetCDMPreviewEntries("custom", custom) == 1)
nodes[7].isVisible, nodes[7].activeRank, nodes[7].activeEntry = true, 1, { entryID = 18 }
Fire("PLAYER_SPECIALIZATION_CHANGED", "player")
Drain()
assert(#_G.QUI_GetCDMPreviewEntries("custom", custom) == 0)
nodes[7].isVisible = false
Fire("PLAYER_SPECIALIZATION_CHANGED", "player")
Drain()
assert(#_G.QUI_GetCDMPreviewEntries("custom", custom) == 1)
assert(custom.entries[1].talentConditions[108] == false)
print("OK: cdm_talent_conditions_test")
