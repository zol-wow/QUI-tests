-- Both hero paths can retain ranks while the player previews a switch.
local secret = {}
local events, staged
local nodes = {
    [1] = {
        subTreeID = 31, subTreeActive = true, isVisible = true, activeRank = 1,
        entryIDs = { 11 }, activeEntry = { entryID = 11 }, entryIDsWithCommittedRanks = { 11 },
    },
    [2] = {
        subTreeID = 32, subTreeActive = false, isVisible = true, activeRank = 1,
        entryIDs = { 12 }, activeEntry = { entryID = 12 }, entryIDsWithCommittedRanks = { 12 },
    },
    [3] = {
        type = 3, isVisible = true, activeRank = 1, entryIDs = { 21, 22 },
        activeEntry = { entryID = 21 }, entryIDsWithCommittedRanks = { 21 },
    },
    [4] = {
        isVisible = true, activeRank = 1, activeEntry = { entryID = 14 },
        entryIDs = { 13, 14 }, entryIDsWithCommittedRanks = { 13 },
    },
    -- Another spec can also select tree 32. Its hidden selector cannot
    -- activate it or prove absence when the visible selector is unreadable.
    [5] = {
        type = 3, isVisible = false, activeRank = 1, entryIDs = { 23, 24 },
        activeEntry = { entryID = 23 }, entryIDsWithCommittedRanks = { 23 },
    },
}
local entries = {
    [11] = { definitionID = 101 }, [12] = { definitionID = 102 },
    [13] = { definitionID = 103 }, [14] = { definitionID = 104 },
    [21] = { subTreeID = 31 }, [22] = { subTreeID = 32 },
    [23] = { subTreeID = 32 }, [24] = { subTreeID = 33 },
}
_G.Enum = { TraitNodeType = { SubTreeSelection = 3 } }
_G.issecretvalue = function(value) return value == secret end
_G.InCombatLockdown = function() return false end
_G.CreateFrame = function()
    events = { RegisterEvent = function() end }
    function events:SetScript(key, fn) self[key] = fn end
    return events
end
_G.C_ClassTalents = { GetActiveConfigID = function() return 1 end }
_G.C_Traits = {
    ConfigHasStagedChanges = function() return staged end,
    GetConfigInfo = function() return { treeIDs = { 1 } } end,
    GetTreeNodes = function() return { 1, 2, 3, 4, 5 } end,
    GetNodeInfo = function(_, id) return nodes[id] end,
    GetEntryInfo = function(_, id) return entries[id] end,
    GetDefinitionInfo = function(id) return { spellID = id } end,
}
local ns = {}
assert(loadfile("core/safecall.lua"))("QUI", ns)
assert(loadfile("QUI_CDM/cdm/cdm_talent_conditions.lua"))("QUI", ns)
local check = ns.CDMTalentConditions.Check
local original = { [101] = true, [102] = false }
staged = false
assert(check(original))

-- An ordinary draft must not enable an inactive hero path.
staged = true
events:OnEvent("TRAIT_CONFIG_UPDATED", 1)
assert(check(original) and check({ [103] = true, [104] = false }))

-- The selection node comes after the spells. Draft visibility and the
-- previewed active entry disagree with the committed selection.
nodes[1].subTreeActive, nodes[1].isVisible = false, false
nodes[2].subTreeActive, nodes[3].activeEntry.entryID = true, 22
events:OnEvent("TRAIT_SUB_TREE_CHANGED", 32)
assert(check(original))
local _, options = ns.CDMTalentConditions.GetStates()
assert(options[101] and options[102], "both hero paths must remain configurable")
nodes[3].entryIDsWithCommittedRanks = {}
events:OnEvent("TRAIT_SUB_TREE_CHANGED", 32)
assert(check({ [101] = false, [102] = false }))

-- Unreadable committed data cannot prove either presence or absence.
nodes[3].entryIDsWithCommittedRanks = { secret }
events:OnEvent("TRAIT_CONFIG_UPDATED", 1)
for _, want in ipairs({ true, false }) do
    local matches, reason = check({ [102] = want })
    assert(not matches and reason == "unknown")
end
assert(check({ [103] = true }))
nodes[3].entryIDsWithCommittedRanks = { 22 }
events:OnEvent("TRAIT_CONFIG_UPDATED", 1)
assert(check({ [101] = false, [102] = true }))
staged = false
events:OnEvent("PLAYER_TALENT_UPDATE")
assert(check({ [101] = false, [102] = true, [104] = true }))
print("OK: cdm_talent_hero_test")
