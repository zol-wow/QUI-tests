-- tests/unit/bonus_roll_anchor_defer_test.lua
-- Run: lua tests/unit/bonus_roll_anchor_defer_test.lua
--
-- The BonusRollFrame hook is installed at login by the eager Layout Mode stub.
-- The LoD Layout Mode module delegates to that installer and keeps an inline
-- copy only for builds where the stub is absent. Both must defer.

local function readFile(path)
    local fh = assert(io.open(path, "rb"), "failed to open " .. path)
    local text = fh:read("*a")
    fh:close()
    return text
end

local function slice(source, startMarker, endMarker, what)
    local a = assert(source:find(startMarker, 1, true), what .. " should exist")
    local b = assert(source:find(endMarker, a, true), what .. " should end at " .. endMarker)
    return source:sub(a, b - 1)
end

local layoutmode = readFile("modules/layout/layoutmode.lua")
local stub = readFile("modules/layout/layoutmode_stub.lua")

local installer = slice(stub,
    "local function InstallBonusRollAnchorHook()",
    "ns._InstallBonusRollAnchorHook = InstallBonusRollAnchorHook",
    "stub BonusRollFrame hook installer")
local fallback = slice(layoutmode,
    "elseif _G.BonusRollFrame and not ns._bonusRollAnchorHooked then",
    "local function ChatDB()",
    "Layout Mode BonusRollFrame hook fallback")

assert(
    layoutmode:find("if ns%._InstallBonusRollAnchorHook then%s+ns%._InstallBonusRollAnchorHook%(%)%s+"
        .. "elseif _G%.BonusRollFrame and not ns%._bonusRollAnchorHooked then"),
    "Layout Mode must delegate to the stub installer and share its hooked flag")

for label, block in pairs({ stub = installer, fallback = fallback }) do
    assert(
        block:find("C_Timer.After%(0", 1, false) or block:find("RunNextFrame", 1, true),
        label .. ": BonusRollFrame anchoring must defer out of Blizzard Show/SetPoint setup")

    assert(
        not block:find('hooksecurefunc%(bonusRollFrame, "SetPoint", ApplyBonusRollAnchor%)', 1, false),
        label .. ": BonusRollFrame SetPoint hook must schedule, not apply synchronously")

    assert(
        not block:find('hooksecurefunc%(bonusRollFrame, "Show", ApplyBonusRollAnchor%)', 1, false),
        label .. ": BonusRollFrame Show hook must schedule, not apply synchronously")

    assert(
        not block:find('HookScript%("OnShow", ApplyBonusRollAnchor%)', 1, false),
        label .. ": BonusRollFrame OnShow hook must schedule, not apply synchronously")

    -- Neither copy may write the hooked flag onto the Blizzard frame.
    assert(not block:find("_QUI_AnchorHooked", 1, true),
        label .. ": the hooked flag must live on ns, not on BonusRollFrame")
end

---------------------------------------------------------------------------
-- Behaviour: run each copy against the same fake client.
---------------------------------------------------------------------------
local loadChunk = loadstring or load

local function newClient(code, chunkName)
    local client = { applied = {}, nextFrame = {}, hooks = {}, hookCount = 0, combat = false }
    local bonusRollFrame = {}
    function bonusRollFrame.SetPoint() end
    function bonusRollFrame.Show() end
    function bonusRollFrame.HookScript(_, script, fn)
        client.hooks[script] = fn
        client.hookCount = client.hookCount + 1
    end

    local ns = { QUI_LayoutMode = { isActive = false } }
    function ns.SafeCall(_, fn, ...) return pcall(fn, ...) end
    client.ns = ns

    local globals = { BonusRollFrame = bonusRollFrame }
    globals.QUI_ApplyFrameAnchor = function(key)
        client.applied[#client.applied + 1] = key
        -- Re-anchoring calls SetPoint, which re-enters the hook.
        client.hooks.SetPoint(bonusRollFrame)
    end
    globals.QUI_IsLayoutModeActive = function() return ns.QUI_LayoutMode.isActive end
    globals.RunNextFrame = function(fn) client.nextFrame[#client.nextFrame + 1] = fn end

    local env = setmetatable({
        _G = globals,
        ns = ns,
        RunNextFrame = globals.RunNextFrame,
        InCombatLockdown = function() return client.combat end,
        SafeCallBulkhead = function(fn, ...) return pcall(fn, ...) end,
        hooksecurefunc = function(frame, method, fn)
            assert(frame == bonusRollFrame, "only BonusRollFrame may be hooked")
            client.hooks[method] = fn
            client.hookCount = client.hookCount + 1
        end,
        CreateFrame = function()
            return {
                RegisterEvent = function(_, event) client.combatEvent = event end,
                UnregisterEvent = function() client.combatEvent = nil end,
                SetScript = function(_, _, fn) client.onCombatEnd = fn end,
            }
        end,
    }, { __index = _G })

    function client.runFrame()
        local queue = client.nextFrame
        client.nextFrame = {}
        for i = 1, #queue do queue[i]() end
    end

    client.install = assert(loadChunk(code, chunkName))
    setfenv(client.install, env)
    dofile("tools/_combat_queue.lua")(ns, { env = env })
    return client
end

local copies = {
    stub = installer .. "\nInstallBonusRollAnchorHook()",
    fallback = "if false then\n" .. fallback,
}

for label, code in pairs(copies) do
    local client = newClient(code, "@bonus_roll_" .. label)
    client.install()
    assert(client.hooks.SetPoint and client.hooks.Show and client.hooks.OnShow,
        label .. ": SetPoint, Show and OnShow must all be hooked")
    assert(client.ns._bonusRollAnchorHooked == true, label .. ": hooked flag must be set on ns")
    assert(#client.applied == 0, label .. ": installing must not anchor synchronously")
    client.runFrame()
    assert(#client.applied == 1 and client.applied[1] == "bonusRollFrame",
        label .. ": the login anchor must run on the next frame")
    assert(#client.nextFrame == 0, label .. ": anchoring must not re-schedule itself")

    client.hooks.SetPoint()
    client.hooks.Show()
    client.hooks.OnShow()
    assert(#client.applied == 1, label .. ": Blizzard hooks must not anchor synchronously")
    assert(#client.nextFrame == 1, label .. ": one Show burst must queue one anchor pass")
    client.runFrame()
    assert(#client.applied == 2, label .. ": the queued pass must anchor once")

    -- Combat that starts between scheduling and running must also hold it back.
    client.hooks.Show()
    client.combat = true
    client.runFrame()
    client.hooks.Show()
    assert(#client.applied == 2 and #client.nextFrame == 0,
        label .. ": combat must hold the anchor back")
    assert(client.combatEvent == "PLAYER_REGEN_ENABLED", label .. ": combat end must be watched")
    client.combat = false
    client.onCombatEnd()
    client.runFrame()
    assert(#client.applied == 3, label .. ": combat end must replay the held anchor once")
    client.onCombatEnd()
    client.runFrame()
    assert(#client.applied == 3, label .. ": combat end with nothing held must not anchor")

    client.ns.QUI_LayoutMode.isActive = true
    client.hooks.Show()
    client.runFrame()
    assert(#client.applied == 3, label .. ": Layout Mode owns the frame while it is active")
    client.ns.QUI_LayoutMode.isActive = false

    -- A second install (login stub, then the LoD module) must add no hooks.
    local hooks = client.hookCount
    client.install()
    assert(client.hookCount == hooks, label .. ": a second install must not hook twice")
end

print("OK: bonus_roll_anchor_defer_test")
