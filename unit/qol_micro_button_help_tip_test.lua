-- Run the native alert and HelpTip layout, including the horizontal slide on
-- subsequent updates. The Info Bar occupies the first 22 units of the screen.
local function noop() end
local function widget()
    local f = { alpha = 1, mouse = true, shown = true }
    function f:GetAlpha() return self.alpha end
    function f:SetAlpha(a) self.alpha = a end
    function f:EnableMouse(enabled) self.mouse = enabled end
    function f:IsMouseEnabled() return self.mouse end
    function f:IsShown() return self.shown end
    function f:Show() self.shown = true end
    function f:Hide() self.shown = false end
    function f:SetPoint(...) self.point = { ... } end
    function f:GetPoint() return unpack(self.point) end
    function f:GetNumPoints() return self.point and 1 or 0 end
    function f:ClearAllPoints() self.point = nil end
    function f:SetScript(name, script) self[name .. "Script"] = script end
    function f:SetParent(parent) self.parent = parent end
    function f:GetParent() return self.parent end
    function f:GetEffectiveScale() return self.scale or 1 end
    function f:GetEffectiveAlpha() return self.alpha end
    function f:GetCenter() return (self.x or 64) / self:GetEffectiveScale(), (self.top - 20) / self:GetEffectiveScale() end
    f.IsVisible = f.IsShown
    f.RegisterEvent, f.UnregisterEvent, f.SetFrameStrata = noop, noop, noop
    return f
end
local function exercise(client)
    local root = client .. "/framexml/Interface/AddOns/"
    local tip = widget()
    local active
    local env = setmetatable({
        UIParent = widget(), StaticPopup_Show = noop, CreateFrame = widget, CreateFromMixins = function() return {} end,
        FrameWatcher = { StopWatchingFrame = noop }, SetClampedTextureRotation = noop,
        C_AddOns = { IsAddOnLoaded = function() return false end },
        C_Timer = { After = function(_, callback) callback() end },
        min = math.min, max = math.max,
    }, { __index = _G })
    env._G = env
    env.UIParent.top = 800
    function env.UIParent:GetLeft() return 0 end
    function env.UIParent:GetRight() return 1200 end
    function env.UIParent:GetCenter() return 600, 400 end
    function env.UIParent:GetChildren() if active then return tip end end
    function env.CreateFramePool(_, _, _, reset)
        return {
            Acquire = function() active = true; return tip end,
            Release = function(pool, frame) active = nil; reset(pool, frame) end,
            EnumerateActive = function()
                return function(_, previous) if active and not previous then return tip end end
            end,
        }
    end
    function env.hooksecurefunc(target, method, callback)
        if type(target) == "string" then target, method, callback = env, target, method end
        local original = assert(target[method])
        target[method] = function(...)
            local result = original(...)
            callback(...)
            return result
        end
    end
    local function run(chunk, ...) setfenv(chunk, env); chunk(...) end
    run(assert(loadfile(root .. "Blizzard_SharedXML/HelpTip.lua")))
    local help = env.HelpTip
    help.CanShow = function() return true end
    setmetatable(tip, { __index = env.HelpTipTemplateMixin })
    tip.Arrow = widget()
    tip.Arrow.Arrow, tip.Arrow.Glow = widget(), widget()
    tip.Text, tip.CloseButton, tip.OkayButton = {}, widget(), widget()
    function tip:SetWidth(width) self.width = width end
    local file = assert(io.open(root .. "Blizzard_MicroMenu/Mainline/MainMenuBarMicroButtons.lua"))
    local source = file:read("*a")
    file:close()
    local first = assert(source:find("function MainMenuMicroButton_ShowAlert(", 1, true))
    local last = assert(source:find("function MainMenuMicroButton_HideAlert(", first, true))
    env.MainMenuMicroButton_AreAlertsEnabled = function() return true end
    env.g_acknowledgedMicroButtonAlerts = {}
    local closed, acknowledged, closedButton = 0
    env.MainMenuMicroButton_OnAlertClose = function(accepted, target)
        closed, acknowledged, closedButton = closed + 1, accepted, target
    end
    run(assert(loadstring(source:sub(first, last - 1))))

    local settings = { popupBlocker = { enabled = false } }
    local bar = { enabled = true }
    env.QUI = { db = { profile = { actionBars = { bars = { microbar = bar } } } } }
    local container = widget()
    local ns = {
        Helpers = {
            CreateDBGetter = function() return function() return settings end end,
            SafeToNumber = function(v, fallback) return tonumber(v) or fallback end,
            HasSecretValue = function() return false end,
        },
        SafeCall = pcall, SafeCallMethod = noop, WhenLoggedIn = noop, Registry = { Register = noop },
        ActionBarsOwned = { containers = { microbar = container } },
    }
    local function showAlert(button)
        env.g_activeMicroButtonAlert = nil
        assert(env.MainMenuMicroButton_ShowAlert(button, "Unspent points"))
    end
    local forever = client ~= "tests"
    local button = widget()
    if forever then env.TalentMicroButton = button else env.PlayerSpellsMicroButton = button end
    button.top, button.parent = 770, container
    showAlert(button)
    tip:OnUpdateScript()
    assert(tip.point[1] == "BOTTOMLEFT" and button.top + tip.point[5] == 790,
        "native placement should reproduce a ten-unit strip over the Info Bar")
    run(assert(loadfile("modules/qol/qol.lua")), "QUI", ns)
    env.QUI_RefreshPopupBlocker()
    tip:OnUpdateScript()
    assert(tip.point[1] == "TOPLEFT" and tip.point[2] == button and tip.point[3] == "BOTTOM"
        and tip.point[5] < 0, "already active top-edge tip must open below the button")
    assert(not tip.Arrow:IsShown() and tip.Arrow.rotation == help.ArrowRotation.Down
        and tip.info.targetPoint == help.Point.TopEdgeCenter and tip.appliedTargetPoint == help.Point.TopEdgeCenter,
        "leave shared native layout and rotation fields untouched")
    assert(tip.point[4] == -35 and tip.info.callbackArg == button and closed == 0,
        "preserve native slide and alert callbacks")
    button.FlashBorder = widget()
    container:Hide()
    env.QUI_RefreshPopupBlocker()
    assert(not button.FlashBorder:IsShown(), "hide an existing talent pulse along with its reminder")
    assert(tip.alpha == 0 and not tip.mouse and not tip.CloseButton.mouse,
        "the hidden menu must not leave a talent reminder over the Info Bar with the popup blocker off")
    container:Show()
    tip:OnUpdateScript()
    assert(tip.alpha == 1 and tip.mouse and tip.CloseButton.mouse and tip.point[1] == "TOPLEFT")
    button.x = 1150
    tip:OnUpdateScript()
    assert(tip.point[1] == "TOPRIGHT" and tip.point[4] == 35 and not tip.Arrow:IsShown(),
        "track a horizontal slide without exposing the downward arrow")
    button.top = 110
    tip:OnUpdateScript()
    assert(tip.point[1] == "BOTTOMRIGHT" and tip.point[4] == 35 and tip.point[5] == 20
        and tip.Arrow:IsShown(), "restore the latest native placement at the bottom")
    button.x = 64
    button.top, button.scale = 770, 2
    tip:OnUpdateScript()
    assert(tip.point[1] == "TOPLEFT", "screen edge detection must account for button scale")
    button.alpha = 0
    tip:OnUpdateScript()
    assert(tip.alpha == 0 and not tip.mouse and not tip.CloseButton.mouse, "a faded button cannot leave a clickable tip")
    button.alpha = 1
    tip:OnUpdateScript()
    assert(tip.alpha == 1 and tip.mouse and tip.CloseButton.mouse and closed == 0)
    button.parent = env.UIParent
    bar.enabled = false
    tip:OnUpdateScript()
    assert(tip.point[1] == "BOTTOMLEFT" and tip.Arrow:IsShown() and tip.alpha == 1,
        "yield placement and visibility when the game takes back the button")
    bar.enabled = true
    button.parent = container
    local owned = ns.ActionBarsOwned
    ns.ActionBarsOwned = nil
    tip:OnUpdateScript()
    assert(tip.point[1] == "BOTTOMLEFT" and tip.alpha == 1, "leave native placement when Action Bars is disabled")
    ns.ActionBarsOwned = {}
    tip:OnUpdateScript()
    assert(tip.point[1] == "BOTTOMLEFT", "wait for the menu container")
    ns.ActionBarsOwned = owned
    ns.Helpers.HasSecretValue = function() return true end
    tip:OnUpdateScript()
    assert(tip.point[1] == "BOTTOMLEFT", "do not reposition using restricted coordinates")
    ns.Helpers.HasSecretValue = function() return false end
    tip:OnUpdateScript()
    assert(tip.point[1] == "TOPLEFT", "recheck placement once coordinates become available")
    tip:Acknowledge()
    tip:OnHide()
    assert(closed == 1 and acknowledged and closedButton == button and not active,
        "native acknowledgement should close the correct alert exactly once")

    local spell = widget()
    spell.top, spell.parent = 770, container
    env.SpellbookMicroButton = spell
    bar.enabled = false
    showAlert(spell)
    assert(tip.alpha == 0 and not tip.mouse and not tip.CloseButton.mouse, "suppress new hidden-menu alerts immediately")
    tip:OnUpdateScript()
    assert(tip.alpha == 0, "native updates must keep the alert suppressed")
    help:Release(tip)
    bar.enabled = true
    showAlert(spell)
    tip:OnUpdateScript()
    tip:OnUpdateScript()
    assert(tip.point[1] == "TOPLEFT" and tip.alpha == 1, "new alerts should move below the menu")
    spell:Hide()
    tip:OnUpdateScript()
    assert(tip.alpha == 0, "a hidden individual button cannot leave a floating alert")
    spell:Show()
    help:Release(tip)
    settings.popupBlocker.enabled = true
    settings.popupBlocker.blockHelpTips = true
    showAlert(button)
    assert(tip.alpha == 0, "respect the talent/spellbook Help Tips setting")
    settings.popupBlocker.blockHelpTips = false
    env.QUI_RefreshPopupBlocker()
    assert(tip.alpha == 1 and tip.mouse and tip.CloseButton.mouse, "unblocking must restore an active reminder")
    settings.popupBlocker.blockTalentMicroButtonAlerts = true
    env.QUI_RefreshPopupBlocker()
    assert(tip.alpha == 0, "the talent reminder toggle also blocks talent alerts")
    help:Release(tip)
    local collections = widget()
    collections.top, collections.parent = 770, container
    env.CollectionsMicroButton = collections
    local direct = { text = "Collection", system = "MicroButtons", targetPoint = help.Point.TopEdgeCenter,
        autoHorizontalSlide = true }
    assert(help:Show(env.UIParent, direct, collections))
    tip:OnUpdateScript()
    assert(tip.alpha == 1, "a reused frame must not inherit the previous button's block setting")
    help:Release(tip)
    settings.popupBlocker.blockHelpTips = true
    showAlert(collections)
    assert(tip.alpha == 1, "talent-specific settings should leave collections alerts visible")
    settings.popupBlocker.blockTalentMicroButtonAlerts = false
    spell.FlashContent = widget()
    settings.popupBlocker.blockMicroButtonGlows = true
    env.QUI_RefreshPopupBlocker()
    assert(not spell.FlashContent:IsShown(), "block an existing spellbook pulse")
    assert(tip.alpha == 0, "the all-microbutton setting must include collections")
    help:Release(tip)
    local other = { text = "Other tutorial", targetPoint = help.Point.TopEdgeCenter, autoHorizontalSlide = true }
    assert(help:Show(env.UIParent, other, spell))
    tip:OnUpdateScript()
    assert(tip.alpha == 1 and tip.mouse and tip.CloseButton.mouse and tip.point[1] == "BOTTOMLEFT" and tip.Arrow:IsShown()
        and closed == 1, "pool reuse must leave unrelated tutorials visible, clickable and in their native position")
end
exercise("tests/clients/forever")
exercise("tests")
print("OK: micro button HelpTips")
