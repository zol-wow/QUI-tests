local Sentinel = dofile("tests/helpers/secret_sentinel.lua")
local restore = Sentinel.InstallSecretStub()
local secret = Sentinel.MakeSecretSentinel()
local function New(forever)
    local s = {
        spec = 1, groups = 2, kind = "none", difficulty = 0, combat = false, equip = {}, loads = {}, updates = {},
        messages = {}, selected = 51, active = 99, result = 2, canEdit = true, staged = false, rollbacks = {},
        groupConfigs = { 81, 82 },
        gear = { [0] = "Travel", [8] = "Tank" }, equipped = 0, lost = 0, locked = false, accept = true,
        builds = { [51] = "Single", [52] = "Cleave", [53] = "Heal" },
        talents = { [99] = "original", [51] = "original", [52] = "target", [53] = "heal" },
    }
    s.cfg = { autoGear = false, autoTalents = false, rules = {}, preferredGroups = {} }
    local events, timers = {}, {}
    local env = setmetatable({
        LibStub = function() end,
        GetInstanceInfo = function() return "Zone", s.kind, s.difficulty end,
        GetNumSpecializations = function() assert(not forever); return 2 end,
        GetNumSpecGroups = function() assert(forever); return s.groups end,
        InCombatLockdown = function() return s.combat end,
        UnitCastingInfo = function() return s.casting end,
        UnitChannelInfo = function() return s.channel end,
        C_ChallengeMode = { IsChallengeModeActive = function() return s.keyActive or false end },
        C_SpecializationInfo = {
            GetSpecialization = function() assert(not forever); return s.spec end,
            GetSpecializationInfo = function(index)
                assert(not forever)
                return index + 100, "Spec " .. index
            end,
            GetActiveSpecGroup = function() assert(forever); return s.spec end,
            GetCombatConfigIDForSpecGroup = function(group) return s.groupConfigs[group] end,
            SetActiveSpecGroup = function(index)
                assert(forever and not s.combat)
                s.loads[#s.loads + 1] = index
            end,
        },
        C_EquipmentSet = {
            GetEquipmentSetIDs = function() return s.ids or { 0, 8 } end,
            CanUseEquipmentSets = function() return true end,
            GetEquipmentSetInfo = function(id)
                return s.gear[id], nil, id, s.equipped == id, 1, 0, 1, s.lost
            end,
            EquipmentSetContainsLockedItems = function() return s.locked end,
            UseEquipmentSet = function(id)
                assert(not s.combat)
                s.equip[#s.equip + 1] = id
                if s.onEquip then s.onEquip(id) end
                return s.accept
            end,
        },
        C_ClassTalents = {
            GetConfigIDsBySpecID = function(id)
                assert(not forever)
                if s.noList then return {} end
                return id == 101 and { 51, 52 } or { 53 }
            end,
            GetActiveConfigID = function() return s.active end,
            GetLastSelectedSavedConfigID = function() return s.selected end,
            GetStarterBuildActive = function() return s.starter or false end,
            CanEditTalents = function() return s.canEdit, "Not here" end,
            LoadConfig = function(id, apply)
                assert(not forever and not s.combat and apply and id ~= s.active)
                s.loads[#s.loads + 1] = id
                if s.result ~= 1 then s.staged = true end
                if s.onLoad then s.onLoad() end
                return s.result, s.reason
            end,
            UpdateLastSelectedSavedConfigID = function(spec, id)
                assert(not s.combat and spec == s.spec + 100)
                s.updates[#s.updates + 1] = id
                s.selected = id
            end,
        },
        C_Traits = {
            GetConfigInfo = function(id) return { name = s.builds[id] } end,
            ConfigHasStagedChanges = function(id) return s.staged or s.editedConfig == id end,
            GetStagedChanges = function(id)
                assert(id == 99)
                if s.staged then return { s.node or 11 }, {}, {} end
            end,
            GetNodeInfo = function(_, id)
                return { ID = id, currentRank = s.rank or 1, ranksPurchased = 1, activeEntry = { entryID = s.entry or 42 } }
            end,
            RollbackConfig = function(id)
                assert(not forever and not s.combat and id == 99)
                s.rollbacks[#s.rollbacks + 1] = id
                if s.cannotRollback then return false end
                s.staged = false
                return true
            end,
            GenerateImportString = function(id) return s.talents[id] end,
        },
        Enum = { LoadConfigResult = { Error = 0, NoChangesNecessary = 1, LoadInProgress = 2, Ready = 3 } },
        C_Timer = { After = function(delay, callback) timers[#timers + 1] = { delay, callback } end },
        CreateFrame = function()
            return {
                RegisterEvent = function(_, event) events[event] = true end,
                SetScript = function(frame, key, callback) assert(key == "OnEvent"); frame.event = callback; s.frame = frame end,
            }
        end,
    }, { __index = _G })
    env._G = env
    local ns = {
        Client = { isForever = forever },
        Addon = { db = { char = { loadouts = s.cfg }, profile = {} },
            Print = function(_, message) s.messages[#s.messages + 1] = message end },
    }
    dofile("tests/helpers/locale.lua")(ns)
    function s.load(path, instrument)
        local chunk = assert((instrument and Sentinel.LoadInstrumented or loadfile)(path))
        setfenv(chunk, env)
        chunk("QUI", ns)
    end
    s.load("core/utils.lua")
    s.load("core/safecall.lua")
    s.queue = dofile("tools/_combat_queue.lua")(ns, { env = env, createFrame = false })
    s.load("modules/qol/loadouts.lua", true)
    s.load("modules/qol/loadout_switching.lua", true)
    s.env, s.ns, s.m = env, ns, ns.Loadouts
    function s.fire(event, ...)
        if event == "PLAYER_REGEN_ENABLED" then
            s.queue.CombatEnd()
            s.queue.FlushDeferred()
            return
        end
        assert(events[event], "missing event " .. event)
        s.frame:event(event, ...)
    end
    function s.flush(all)
        local old = timers
        timers = {}
        for _, timer in ipairs(old) do
            if all or timer[1] < 1 then timer[2]() else timers[#timers + 1] = timer end
        end
    end
    function s.event(event, ...)
        s.fire(event, ...)
        s.flush()
    end
    function s.commit()
        s.staged, s.talents[99] = false, "target"
        s.event("TRAIT_CONFIG_UPDATED", 99)
    end
    function s.status(text, pending)
        local message, busy = s.m.Status()
        assert(message and message:find(text, 1, true) and busy == pending, tostring(message))
        assert(not pending or s.queue.events.PLAYER_REGEN_ENABLED, "outstanding work must retry when combat ends")
    end
    return s
end

local function Rule(gear, build)
    return {
        gear = gear and { id = gear, name = gear == 0 and "Travel" or "Tank" },
        build = build and { id = build, name = build == 52 and "Cleave" or "Heal" },
    }
end

do
    local s = New()
    local m, cfg = s.m, s.cfg
    cfg.rules["101/none"] = Rule(8, 52)
    s.event("PLAYER_ENTERING_WORLD")
    assert(#s.loads == 0 and #s.equip == 0, "opt in required")
    cfg.autoGear = true
    m.Edited()
    s.event("ZONE_CHANGED_NEW_AREA")
    assert(#s.equip == 0, "editing never equips")
    m.Command("apply")
    assert(s.loads[1] == 52 and #s.equip == 0 and #s.updates == 0)
    s.event("TRAIT_CONFIG_UPDATED", 52)
    s.event("TRAIT_CONFIG_UPDATED", secret)
    assert(#s.updates == 0)
    s.combat = true
    s.commit()
    s.status("Queued", true)
    assert(#s.equip == 0 and #s.updates == 0)
    s.combat = false
    s.event("PLAYER_REGEN_ENABLED")
    assert(s.selected == 52 and s.equip[1] == 8 and #s.loads == 1)
    s.event("EQUIPMENT_SWAP_FINISHED", true, 0)
    s.status("Waiting", true)
    s.equipped = 8
    s.event("EQUIPMENT_SWAP_FINISHED", true, 8)
    s.status("Equipment set applied", false)
    s.flush(true)
    m.Apply(101, "none")
    s.status("already active", false)
    assert(#s.loads == 1 and #s.equip == 1)
    s.spec = 2
    m.Apply(101, "none")
    s.status("Activate this specialization", false)
end

do
    local s = New()
    local cfg = s.cfg
    cfg.rules["101/party"] = Rule(8)
    cfg.rules["101/keystone"] = Rule(0)
    cfg.rules["102/keystone"] = Rule(8)
    cfg.autoGear = true
    s.kind, s.difficulty, s.combat = "party", 23, true
    s.fire("PLAYER_ENTERING_WORLD")
    s.event("ZONE_CHANGED_NEW_AREA")
    s.status("Queued", true)
    s.difficulty = 8
    s.event("CHALLENGE_MODE_START")
    s.status("Mythic+", true)
    s.equipped, s.combat = 8, false
    s.event("PLAYER_REGEN_ENABLED")
    assert(#s.equip == 1 and s.equip[1] == 0, "only the latest context runs, including ID zero")
    s.event("EQUIPMENT_SWAP_FINISHED", false, 0)
    s.status("failed", false)
    s.event("PLAYER_ENTERING_WORLD")
    s.event("PLAYER_DIFFICULTY_CHANGED")
    s.event("EQUIPMENT_SETS_CHANGED")
    assert(#s.equip == 1, "failed swaps must not loop")
    s.spec, s.equipped = 2, 0
    s.event("PLAYER_SPECIALIZATION_CHANGED", "party1")
    assert(#s.equip == 1)
    s.event("PLAYER_SPECIALIZATION_CHANGED", "player")
    assert(s.equip[2] == 8)
    s.flush(true)
    s.status("unconfirmed", false)
    s.event("EQUIPMENT_SWAP_FINISHED", true, 8)
    assert(#s.equip == 2)
end

do
    local s = New()
    s.cfg.rules["101/raid"] = Rule(8, 52)
    s.combat = true
    s.m.Apply(101, "raid")
    s.m.Command("cancel")
    s.combat = false
    s.event("PLAYER_REGEN_ENABLED")
    s.combat = true
    s.m.Apply(101, "raid")
    s.m.Save(101, "raid", Rule(0))
    s.combat = false
    s.event("PLAYER_REGEN_ENABLED")
    assert(#s.equip == 0 and #s.loads == 0)
    s.combat = true
    s.m.Apply(101, "raid")
    s.kind, s.combat = "arena", false
    s.event("PLAYER_REGEN_ENABLED")
    assert(#s.equip == 0, "off-context manual queue expires on activity change")
    s.cfg.autoGear, s.combat, s.kind = true, true, "raid"
    s.event("PLAYER_ENTERING_WORLD")
    s.status("Queued", true)
    s.cfg.autoGear, s.combat = false, false
    s.event("PLAYER_REGEN_ENABLED")
    assert(#s.equip == 0, "no deferred work once permission is revoked")
end

do
    local s = New()
    s.cfg.rules["101/none"] = Rule(8, 52)
    local function blocked(match)
        s.m.Command("apply")
        s.status(match, false)
        assert(#s.loads == 0 and #s.equip == 0 and #s.updates == 0)
    end
    s.gear[8] = "Reused"
    blocked("missing or renamed")
    s.gear[8], s.lost = "Tank", 1
    blocked("missing")
    s.lost, s.locked = 0, true
    blocked("locked")
    s.locked, s.ids = false, secret
    blocked("missing")
    s.ids, s.builds[52] = nil, secret
    blocked("missing")
    s.builds[52], s.staged = "Cleave", true
    blocked("Review")
    s.staged = secret
    blocked("Review")
    s.staged, s.selected = false, nil
    blocked("Review")
    s.selected, s.starter = 51, true
    blocked("Review")
    s.starter, s.canEdit = false, false
    blocked("Not here")
    s.canEdit, s.talents[52] = true, secret
    blocked("unavailable")
    s.talents[52], s.env.C_ClassTalents.LoadConfig = "target", nil
    blocked("unavailable")
    s.kind = secret
    assert(not s.m.Context())
    s.kind, s.difficulty = "party", secret
    assert(not s.m.Context())
    s.spec = secret
    assert(not s.m.Context())
end

do
    local s = New()
    s.spec, s.cfg.autoGear, s.cfg.autoTalents = 5, true, true
    s.cfg.rules["101/none"] = Rule(8)
    s.event("PLAYER_ENTERING_WORLD", true, false)
    s.event("ZONE_CHANGED_NEW_AREA")
    assert(not s.m.Context() and #s.messages == 0, "initial spec is not a selectable specialization")
    s.spec = 1
    s.event("PLAYER_SPECIALIZATION_CHANGED", "player")
    assert(s.equip[1] == 8)
end

do
    local s = New()
    s.cfg.autoTalents, s.cfg.autoGear = true, true
    s.cfg.rules["101/none"] = Rule(8, 52)
    s.result, s.reason = 0, "Try later"
    s.event("PLAYER_ENTERING_WORLD", true, false)
    s.status(s.reason, false)
    assert(s.rollbacks[1] == 99 and not s.staged, "a rejected load must undo its working copy")
    s.event("ACTIVE_PLAYER_SPECIALIZATION_CHANGED")
    s.event("TRAIT_CONFIG_LIST_UPDATED")
    assert(#s.loads == 1)
    s.result, s.reason = 3, nil
    s.m.Command("apply")
    s.status("failed", false)
    assert(#s.rollbacks == 2 and not s.staged, "Ready has no safe Apply target")
    s.result = 2
    s.m.Command("apply")
    s.event("CONFIG_COMMIT_FAILED", 53)
    s.event("CONFIG_COMMIT_FAILED", secret)
    assert(#s.rollbacks == 2 and s.staged)
    s.event("CONFIG_COMMIT_FAILED", 99)
    s.status("failed", false)
    assert(#s.rollbacks == 3 and not s.staged and #s.updates == 0 and #s.equip == 0)
    s.result = 1
    s.talents[51], s.talents[99] = "target", "target"
    s.accept = false
    s.m.Command("apply")
    s.status("Talents switched", false)
    assert(s.selected == 52 and #s.equip == 1)
end

local function StartSwitch()
    local s = New()
    s.cfg.rules["101/none"] = Rule(8, 52)
    s.m.Command("apply")
    assert(s.staged and #s.loads == 1)
    return s
end

for _, stop in ipairs({ "cancel", "edit", "leave", "timeout", "before refresh", "combat" }) do
    local s = StartSwitch()
    if stop == "edit" then
        s.m.Save(101, "none", Rule(0))
    elseif stop == "leave" then
        s.kind = "raid"
        s.event("ZONE_CHANGED_NEW_AREA")
    elseif stop == "timeout" then
        s.flush(true)
        s.status("unconfirmed", false)
    else
        if stop == "before refresh" then
            s.staged, s.talents[99] = false, "target"
            s.fire("TRAIT_CONFIG_UPDATED", 99)
        end
        s.m.Cancel()
    end
    assert(not select(2, s.m.Status()) and #s.rollbacks == 0, stop)
    if stop == "combat" then s.combat = true end
    if stop == "before refresh" then s.flush() else s.commit() end
    if s.combat then
        assert(#s.updates == 0)
        s.combat = false
        s.event("PLAYER_REGEN_ENABLED")
    end
    assert(s.selected == 52 and #s.updates == 1, "late selection after " .. stop)
    s.event("TRAIT_CONFIG_UPDATED", 99)
    assert(#s.loads == 1 and #s.equip == 0 and #s.updates == 1 and #s.rollbacks == 0, stop)
end

do
    local s = StartSwitch()
    s.event("TRAIT_CONFIG_UPDATED", 99)
    s.status("Waiting", true)
    assert(#s.updates == 0 and #s.equip == 0, "an update with edits still staged is not a commit")
    s.commit()
    assert(s.selected == 52 and s.equip[1] == 8 and #s.loads == 1)
    s.event("CONFIG_COMMIT_FAILED", 99)
    assert(#s.rollbacks == 0)
end

do
    local s = StartSwitch()
    s.combat = true
    s.event("TRAIT_CONFIG_UPDATED", 99)
    s.flush(true)
    s.combat = false
    s.event("PLAYER_REGEN_ENABLED")
    s.status("unconfirmed", false)
    s.commit()
    assert(s.selected == 52 and #s.equip == 0, "an early update in combat cannot extend permission to equip")
end

do
    local s = StartSwitch()
    s.event("EQUIPMENT_SWAP_PENDING")
    s.event("EQUIPMENT_SWAP_FINISHED", true, 0)
    s.commit()
    assert(s.selected == 52 and #s.equip == 0, "respect a new manual equipment choice")
end

do
    local s = StartSwitch()
    s.m.Cancel()
    s.combat = true
    s.event("CONFIG_COMMIT_FAILED", 52)
    assert(#s.rollbacks == 0)
    s.combat = false
    s.event("PLAYER_REGEN_ENABLED")
    assert(#s.rollbacks == 1 and not s.staged and #s.equip == 0)
    s.m.Command("apply")
    s.commit()
    assert(#s.loads == 2 and #s.equip == 1 and s.selected == 52)
end

for _, change in ipairs({ "spec", "active", "selected", "starter", "node", "rank", "entry", "hidden", "unknown" }) do
    local s = StartSwitch()
    s.m.Cancel()
    if change == "spec" then s.spec = 2
    elseif change == "active" then s.active = 100
    elseif change == "selected" then s.selected = 53
    elseif change == "starter" then s.starter = true
    elseif change == "node" then s.node = 12
    elseif change == "rank" then s.rank = 2
    elseif change == "entry" then s.entry = 43
    elseif change == "hidden" then s.entry = secret
    else s.staged = secret end
    s.event("CONFIG_COMMIT_FAILED", 99)
    assert(#s.rollbacks == 0 and #s.updates == 0 and #s.equip == 0, "foreign pending changes: " .. change)
end

for _, change in ipairs({ "spec", "active", "selected", "starter", "renamed", "changed", "staged" }) do
    local s = StartSwitch()
    s.m.Cancel()
    if change == "spec" then s.spec = 2
    elseif change == "active" then s.active = 100
    elseif change == "selected" then s.selected = 53
    elseif change == "starter" then s.starter = true
    elseif change == "renamed" then s.builds[52] = "Replacement"
    elseif change == "changed" then s.talents[52] = "new"
    else s.editedConfig = 99 end
    s.commit()
    assert(#s.updates == 0 and #s.equip == 0 and #s.rollbacks == 0, "stale completion: " .. change)
end

do
    local s = New()
    s.cfg.rules["101/none"] = Rule(8, 52)
    s.onLoad = function() s.fire("CONFIG_COMMIT_FAILED", 99) end
    s.m.Command("apply")
    s.status("failed", false)
    assert(#s.rollbacks == 1 and not s.staged, "a synchronous failure must settle once")
    s.onLoad, s.result, s.cannotRollback = nil, 0, true
    s.m.Command("apply")
    s.status("unconfirmed", false)
    assert(s.staged and #s.rollbacks == 2 and #s.equip == 0 and #s.updates == 0)
end

for _, forever in ipairs({ false, true }) do
    local s = New(forever)
    local spec = forever and 2 or 101
    s.cfg.rules[spec .. "/none"] = Rule(8, 52)
    local frame = {}
    s.env.PlayerSpellsFrame = { TalentsFrame = frame }
    frame.IsCommitInProgress = function() return true end
    s.m.Apply(spec, "none")
    frame.IsCommitInProgress = function() return false end
    frame.isConfigReadyToApply = true
    s.m.Apply(spec, "none")
    frame.isConfigReadyToApply = false
    frame.HasAnyPendingChanges = function() return secret end
    s.m.Apply(spec, "none")
    if not forever then
        frame.HasAnyPendingChanges = nil
        frame.IsSpecActivationInProgress = function() return true end
        s.m.Apply(spec, "none")
    end
    assert(#s.loads == 0 and #s.equip == 0 and #s.rollbacks == 0, "respect pending native work")

    s = New(forever)
    s.cfg.autoTalents, s.cfg.autoGear = true, true
    s.cfg.rules[spec .. "/party"] = Rule(8, 52)
    s.cfg.preferredGroups.party = 2
    s.kind, s.difficulty = "party", 23
    s.event("ACTIVE_PLAYER_SPECIALIZATION_CHANGED")
    assert(#s.loads == 0 and #s.equip == 0, "wait for the world entry flags")
    s.spec = nil
    s.event("PLAYER_ENTERING_WORLD", false, true)
    s.spec = 1
    s.event("ACTIVE_PLAYER_SPECIALIZATION_CHANGED")
    s.event("ZONE_CHANGED_NEW_AREA")
    s.flush(true)
    assert(#s.loads == 0 and #s.equip == 0, "reload must preserve a manual choice")
    s.kind = "none"
    s.event("ZONE_CHANGED_NEW_AREA")
    s.kind = "party"
    s.event("PLAYER_ENTERING_WORLD", false, false)
    assert(#s.loads == 1, "the next actual entry can still switch")
end

for _, missing in ipairs({ "list", "active", "import", "spec" }) do
    local s = New()
    s.cfg.autoTalents, s.cfg.autoGear = true, true
    s.cfg.rules["101/none"] = Rule(8, 52)
    if missing == "list" then s.noList = true
    elseif missing == "active" then s.active = nil
    elseif missing == "import" then s.talents[52] = nil
    else s.spec = nil end
    s.event("PLAYER_ENTERING_WORLD", true, false)
    assert(#s.messages == 0 and #s.loads == 0 and #s.equip == 0, missing)
    s.noList, s.active, s.talents[52], s.spec = false, 99, "target", 1
    if missing == "spec" then s.event("PLAYER_TALENT_UPDATE")
    elseif missing == "active" then s.event("ACTIVE_COMBAT_CONFIG_CHANGED", 99)
    else s.event("TRAIT_CONFIG_LIST_UPDATED") end
    assert(#s.loads == 1, "late login data: " .. missing)
    s.event("TRAIT_CONFIG_LIST_UPDATED")
    assert(#s.loads == 1 and #s.equip == 0, "login data must only trigger one load")
    s.commit()
    assert(#s.equip == 1 and #s.updates == 1)
end

for _, stop in ipairs({ "cancel", "edit", "leave", "timeout", "manual" }) do
    local s = New()
    s.cfg.autoTalents, s.cfg.autoGear, s.noList = true, true, true
    s.cfg.rules["101/none"] = Rule(8, 52)
    s.event("PLAYER_ENTERING_WORLD", true, false)
    if stop == "cancel" then s.m.Cancel()
    elseif stop == "edit" then s.m.Save(101, "none", Rule(0))
    elseif stop == "leave" then s.kind = "raid"
    elseif stop == "manual" then s.selected, s.talents[99] = 52, "target"
    else s.flush(true) end
    s.noList = false
    s.event("TRAIT_CONFIG_LIST_UPDATED")
    s.flush(true)
    assert(#s.loads == 0 and #s.equip == 0, "obsolete login attempt: " .. stop)
end

do
    local s = New(true)
    s.groupConfigs[2] = secret
    s.m.Apply(2, "none")
    s.groupConfigs[2], s.editedConfig = 82, 82
    s.m.Apply(2, "none")
    s.groupConfigs[2], s.editedConfig = nil, 81
    s.m.Apply(2, "none")
    assert(#s.loads == 0, "both groups must be safe to leave alone")
    s.editedConfig = nil
    s.m.Apply(2, "none")
    assert(s.loads[1] == 2, "an unlocked inactive group may lack a config until first activation")
    s.spec = 2
    s.event("ACTIVE_TALENT_GROUP_CHANGED", 2, 1)
    s.status("applied", false)
end

for _, stop in ipairs({ "timeout", "leave", "edit", "gear" }) do
    local s = New(true)
    s.cfg.autoGear, s.cfg.autoTalents = true, true
    s.cfg.rules["2/none"] = Rule(8)
    s.cfg.rules["2/raid"] = Rule(8)
    s.cfg.preferredGroups.none = 2
    s.event("PLAYER_ENTERING_WORLD", true, false)
    if stop == "timeout" then s.flush(true)
    elseif stop == "leave" then
        s.kind = "raid"
        s.event("ZONE_CHANGED_NEW_AREA")
    elseif stop == "gear" then s.event("EQUIPMENT_SWAP_FINISHED", true, 0)
    else s.m.Edited() end
    s.spec = 2
    s.event("ACTIVE_TALENT_GROUP_CHANGED", 2, 1)
    s.event("PLAYER_TALENT_UPDATE")
    assert(#s.loads == 1 and #s.equip == 0, "no automatic equipment after group " .. stop)
end

do
    local s = New(true)
    s.cfg.autoGear, s.cfg.autoTalents = true, true
    s.cfg.preferredGroups.none = 2
    s.cfg.rules["2/none"] = Rule(8)
    s.event("PLAYER_ENTERING_WORLD", true, false)
    s.spec = 2
    s.fire("ACTIVE_TALENT_GROUP_CHANGED", 2, 1)
    s.combat = true
    s.flush()
    s.flush(true)
    s.status("Queued", true)
    assert(#s.equip == 0)
    s.combat = false
    s.event("PLAYER_REGEN_ENABLED")
    assert(#s.loads == 1 and s.equip[1] == 8)
    s.equipped = 8
    s.event("EQUIPMENT_SWAP_FINISHED", true, 8)
    s.equipped = 0
    s.event("PLAYER_TALENT_UPDATE")
    assert(#s.equip == 1, "the completed group was observed even during combat")
end

for _, forever in ipairs({ false, true }) do
    local s = New(forever)
    s.cfg.rules[forever and "1/none" or "101/none"] = Rule(8)
    s.onEquip = function()
        s.fire("EQUIPMENT_SWAP_PENDING")
        s.locked = true
    end
    s.m.Command("apply")
    s.event("ZONE_CHANGED_NEW_AREA")
    s.status("Waiting", true)
    s.event("EQUIPMENT_SWAP_FINISHED", true, nil)
    s.status("Waiting", true)
    s.locked, s.equipped = false, 8
    s.event("EQUIPMENT_SWAP_FINISHED", true, 8)
    s.status("applied", false)
    assert(#s.equip == 1, "temporary locks after sending the swap are expected")

    s.onEquip, s.equipped = nil, 0
    s.m.Command("apply")
    s.fire("EQUIPMENT_SWAP_FINISHED", true, nil)
    s.combat, s.equipped = true, 8
    s.flush()
    s.flush(true)
    s.status("Queued", true)
    s.combat = false
    s.event("PLAYER_REGEN_ENABLED")
    s.status("applied", false)
    assert(#s.equip == 2, "read back an unnamed completion after combat without re-equipping")

    s.equipped = 0
    s.m.Command("apply")
    s.combat = true
    s.event("EQUIPMENT_SWAP_FINISHED", true, nil)
    s.flush(true)
    s.combat = false
    s.event("PLAYER_REGEN_ENABLED")
    s.status("unconfirmed", false)
    assert(#s.equip == 3, "an unnamed event cannot prove success or leave the request pending forever")
end

do
    local s = New(true)
    s.cfg.autoTalents, s.cfg.autoGear = true, true
    s.cfg.preferredGroups.raid = 2
    s.cfg.rules["2/raid"] = Rule(8)
    s.cfg.rules["1/raid"] = Rule(0)
    s.kind = "raid"
    s.event("PLAYER_ENTERING_WORLD")
    assert(s.loads[1] == 2 and #s.equip == 0)
    s.spec = 2
    s.event("ACTIVE_TALENT_GROUP_CHANGED")
    assert(#s.loads == 1 and s.equip[1] == 8)
    s.equipped = 8
    s.event("EQUIPMENT_SWAP_FINISHED", true, 8)
    s.spec = 1
    s.event("PLAYER_TALENT_UPDATE")
    assert(#s.loads == 1 and s.equip[2] == 0, "manual group changes must not trigger a switch back")
    s.equipped = 0
    s.event("EQUIPMENT_SWAP_FINISHED", true, 0)
    s.groups = 1
    s.m.Apply(2, "raid")
    assert(#s.loads == 1 and #s.m.Specializations() == 1)
end

do
    local s = New()
    s.kind, s.difficulty, s.keyActive = "party", 8, true
    s.cfg.rules["101/keystone"] = Rule(8, 52)
    s.m.Command("apply")
    s.status("Keystone in progress", false)
    s.keyActive, s.casting = false, secret
    s.m.Command("apply")
    s.casting, s.channel = nil, "Cast"
    s.m.Command("apply")
    assert(#s.loads == 0 and #s.equip == 0)
    s.channel = nil
    s.m.Command("apply")
    s.spec = 2
    s.commit()
    assert(#s.loads == 1 and #s.updates == 0 and #s.equip == 0, "stale commit must not touch the new spec")
    s.env.C_DelvesUI = { HasActiveDelve = function() return true end }
    assert(s.m.Context().activity == "scenario")
    s.env.C_DelvesUI.HasActiveDelve = function() return secret end
    assert(not s.m.Context())
end

do
    local s = New(true)
    s.cfg.autoGear, s.cfg.autoTalents = true, true
    s.cfg.rules["2/none"] = Rule(8)
    s.cfg.preferredGroups.none = 2
    s.event("PLAYER_ENTERING_WORLD")
    s.m.Cancel()
    s.spec = 2
    s.event("ACTIVE_PLAYER_SPECIALIZATION_CHANGED")
    s.event("PLAYER_TALENT_UPDATE")
    assert(#s.loads == 1 and #s.equip == 0, "late activation after a cancellation must not start a new swap")
    s.env.C_SpecializationInfo.GetActiveSpecGroup = nil
    assert(not s.m.Context(), "a missing group is never a Retail spec")
end

do
    local s = New()
    s.cfg.rules["101/none"] = Rule(8)
    s.m.Command("apply")
    s.equipped = 8
    s.event("EQUIPMENT_SWAP_FINISHED", true, nil)
    s.status("applied", false)
    s.equipped = 0
    s.onEquip = function(id) s.fire("EQUIPMENT_SWAP_FINISHED", false, id) end
    s.m.Command("apply")
    s.status("failed", false)
    s.onEquip = function() error("ADDON_ACTION_BLOCKED") end
    s.m.Command("apply")
    s.status("failed", false)
    s.flush(true)
    assert(#s.equip == 3)
end

-- Exercise the page callbacks with the same character and client APIs.
for _, forever in ipairs({ false, true }) do
    local s = New(forever)
    local widgets, buttons, page, confirmation = {}, {}
    local function noop() end
    local function frame()
        return { SetPoint = noop, SetJustifyH = noop, SetWordWrap = noop, HookScript = noop,
            SetText = function(self, value) self.text = value end, IsVisible = function() return true end,
            SetEnabled = function(self, enabled) self.enabled = enabled end }
    end
    local gui = { Colors = {}, CreateLabel = frame }
    function gui:CreateFormCheckbox(_, _, key, db, callback)
        local widget = frame()
        widgets[key] = widget
        function widget:SetValue(value, silent)
            db[key] = value
            self.value = value
            if not silent then callback(value) end
        end
        function widget:SetOptions(options) self.options = options end
        return widget
    end
    function gui:CreateFormDropdown(parent, label, _, key, db, callback)
        return self:CreateFormCheckbox(parent, label, key, db, callback)
    end
    function gui:CreateButton(_, label, _, _, action)
        local button = frame()
        buttons[label] = button
        button.click = action
        return button
    end
    function gui:ShowConfirmation(options) confirmation = options.onAccept end
    local function passthrough(value) return value end
    s.env.QUI = { GUI = gui }
    s.env.CreateFrame = frame
    s.ns.QUI_Options = { BuildSettingRow = noop }
    s.ns.QUI_SettingsLayoutShared = {
        MakeLayout = function()
            return { headerAt = noop, intro = noop, closeSection = noop, placeCustom = noop, finish = noop,
                sectionAt = function() return { frame = frame(), AddRow = noop } end }
        end,
    }
    s.ns.Settings = {
        Schema = { Feature = passthrough, Section = passthrough },
        Registry = { RegisterFeature = function(_, feature) page = feature.sections[1].build end },
    }
    s.load("modules/qol/settings/loadouts.lua")
    page(frame())
    assert(not next(s.cfg.rules) and #s.equip == 0 and #s.loads == 0)
    assert(widgets.spec.value == (forever and 1 or 101) and widgets.activity.value == "none")
    widgets.activity:SetValue("raid")
    widgets.spec:SetValue(forever and 2 or 102)
    widgets.gear:SetValue(8)
    widgets.autoTalents:SetValue(true)
    assert(s.cfg.autoTalents and #s.loads == 0 and #s.equip == 0)
    if forever then
        widgets.preferred:SetValue(true)
        assert(s.cfg.preferredGroups.raid == 2 and not widgets.build)
        buttons["Apply Loadout"].click()
        assert(confirmation and #s.loads == 0, "group activation requires an explicit confirmation")
        confirmation()
        assert(s.loads[1] == 2)
        buttons["Cancel Pending"].click()
    else
        assert(#widgets.build.options == 2 and widgets.build.options[2].value == 53)
        widgets.build:SetValue(53)
        assert(s.cfg.rules["102/raid"].build.id == 53 and not buttons["Apply Loadout"].enabled)
        widgets.spec:SetValue(101)
        widgets.gear:SetValue(0)
        widgets.build:SetValue(52)
        assert(s.cfg.rules["101/raid"].gear.id == 0 and s.cfg.rules["102/raid"].gear.id == 8)
        s.gear[0] = "Different"
        s.event("EQUIPMENT_SETS_CHANGED")
        assert(widgets.gear.value == "missing" and not buttons["Apply Loadout"].enabled)
        widgets.gear:SetValue("none")
        assert(buttons["Apply Loadout"].enabled and not s.cfg.rules["101/raid"].gear)
        buttons["Apply Loadout"].click()
        assert(s.loads[1] == 52)
    end
    buttons["Clear Assignment"].click()
    assert(s.m.Rule(widgets.spec.value, "raid"))
    confirmation()
    assert(not s.m.Rule(widgets.spec.value, "raid") and not s.cfg.preferredGroups.raid)
    buttons["Show Current"].click()
    assert(widgets.activity.value == "none")
end

Sentinel.RestoreSecretStub(restore)
print("OK: loadout manager")
