local file = assert(io.open("QUI_CDM/cdm/cdm_containers.lua", "rb"))
local source = file:read("*a")
file:close()
local recoveryStart = assert(source:find("function ownedEngine:DrainPendingReanchorRefresh()", 1, true))
local recoveryEnd = assert(source:find("function ownedEngine:Initialize()", recoveryStart, true))
local start = assert(source:find("    local function DrainPendingLoadoutSwitch(", 1, true))
local stop = assert(source:find("\n    ns.DebugRegister(function()", start, true))
local install = assert(loadstring(source:sub(recoveryStart, recoveryEnd - 1)
    .. source:sub(start, stop - 1), "@cdm_containers.lua#events"))

local frame = { events = {} }
function frame:RegisterEvent(event) self.events[event] = true end
function frame:SetScript(_, handler) self.onEvent = handler end

local accessible, pending = false, true
local drains, completed, hookRefreshes, prepared = 0, 0, 0, 0
local timers = {}
local inactive, activating, challengeMode = 0, 1, 2
setfenv(install, setmetatable({
    CreateFrame = function() return frame end,
    RegisterClassTalentSwitchCallbacks = function() end,
    IsCDMRuntimeEnabled = function() return true end,
    IsCooldownViewerReady = function() return true end,
    InCombatLockdown = function() return false end,
    specTrackingReady = true,
    issecretvalue = function(value) return value == "secret" end,
    Enum = { AddOnRestrictionState = { Inactive = inactive, Activating = activating }, AddOnRestrictionType = { Chat = 5 } },
    C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end },
    ns = {
        Client = { interfaceVersion = 120200 },
        _cdmBoot = {
            runtime = { PrepareBuffRestriction = function() prepared = prepared + 1 end },
            DrainPendingCombatRefresh = function()
                drains = drains + 1
                if not pending or not accessible then return {} end
                pending = false
                return { essential = 0 }
            end,
        },
    },
    MarkInitialReanchorDone = function(key)
        assert(key == "essential")
        completed = completed + 1
    end,
    ownedEngine = {
        RefreshReanchorRuntimeHooks = function(_, markDirty)
            assert(markDirty == false)
            hookRefreshes = hookRefreshes + 1
        end,
    },
}, { __index = _G }))
install()

local function fire(event, ...)
    if frame.events[event] then frame:onEvent(event, ...) end
end

fire("PLAYER_REGEN_ENABLED")
assert(drains == 1 and pending and completed == 0,
    "leaving combat cannot complete the layout while the challenge restriction remains")
fire("ADDON_RESTRICTION_STATE_CHANGED", challengeMode, activating)
fire("ADDON_RESTRICTION_STATE_CHANGED", challengeMode, "secret")
fire("ADDON_RESTRICTION_STATE_CHANGED", "secret", activating)
fire("ADDON_RESTRICTION_STATE_CHANGED", 5, activating)
assert(prepared == 1, "prepare buff visibility synchronously before combat-style restrictions, excluding chat")
assert(#timers == 0, "activation and secret states must leave pending layouts alone")

accessible = true
fire("ADDON_RESTRICTION_STATE_CHANGED", "secret", inactive)
assert(drains == 1 and #timers == 1, "restriction lift must schedule the existing drain")
timers[1]()
assert(drains == 2 and not pending and completed == 1 and hookRefreshes == 1,
    "the restriction lift must complete layout and refresh hooks without another combat event")

print("OK: cdm_reanchor_restriction_recovery_test")
