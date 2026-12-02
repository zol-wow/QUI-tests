local sourcePath = arg[1] or "QUI_ActionBars/actionbars/actionbars_skinning.lua"
local file = assert(io.open(sourcePath, "r"))
local source = file:read("*a")
file:close()
local start = assert(source:find("FadeHideEffects = function", 1, true))
local finish = assert(source:find("DRAG_PREVIEW_ALPHA =", start, true))
local secretAlpha = {}
local env = setmetatable({
    GetFrameState = function(button) return button.state end,
    SuppressButtonProcVisuals = function() end,
    Helpers = { SafeValue = function(value, fallback) return value == secretAlpha and fallback or value end },
}, { __index = _G })
local chunk = assert(loadstring(source:sub(start, finish - 1)))
setfenv(chunk, env)
chunk()

local secretDuration = {}
local function newButton(shown, alpha)
    local cooldown = { shown = shown, alpha = alpha or 1, swipe = true, edge = true }
    function cooldown:IsShown()
        assert(not self.secretShown, "fade must not read a secret visibility flag")
        return self.shown
    end
    function cooldown:GetAlpha() return self.alpha end
    function cooldown:SetAlpha(value) self.alpha = value end
    function cooldown:Show()
        if self.shown then return end
        self.shown = true
        if self.onShow then self.onShow(self) end
    end
    function cooldown:Hide() self.shown = false end
    function cooldown:SetCooldownFromDurationObject(duration)
        if duration == secretDuration then
            assert(not self.onShow, "Cannot be called with secrets due to existing script handlers.")
            self.secretShown = true
        end
        self:Show()
    end
    function cooldown:Clear()
        self.shown = false
        self.secretShown = false
    end
    function cooldown:HookScript(event, callback)
        assert(event == "OnShow")
        assert(not self.onShow, "fade hook must only be installed once")
        self.onShow = callback
    end
    function cooldown:GetDrawSwipe() return self.swipe end
    function cooldown:GetDrawEdge() return self.edge end
    function cooldown:SetDrawSwipe(value) self.swipe = value end
    function cooldown:SetDrawEdge(value) self.edge = value end
    return { cooldown = cooldown, state = {} }
end

local button = newButton(false, 0.7)
env.FadeHideTextures(button.state, button)
button.cooldown:SetCooldownFromDurationObject(secretDuration)
assert(button.cooldown.shown and button.cooldown.alpha == 0, "new cooldown must stay visually suppressed while faded")
env.FadeHideEffects(button, button.state)
assert(button.cooldown.swipe and button.cooldown.edge, "fade must preserve the native swipe and edge settings")
env.FadeShowTextures(button.state, button)
assert(button.cooldown.shown and button.cooldown.alpha == 0.7, "reveal must show an active cooldown at its original alpha")
env.FadeHideTextures(button.state, button)
button.cooldown:Clear()
env.FadeShowTextures(button.state, button)
assert(not button.cooldown.shown and button.cooldown.alpha == 0.7, "reveal must leave expired cooldowns hidden")

local idle = newButton(false)
env.FadeHideTextures(idle.state, idle)
env.FadeShowTextures(idle.state, idle)
assert(not idle.cooldown:IsShown(), "reveal must not show a cooldown that never started")

local secret = newButton(true, secretAlpha)
env.FadeHideTextures(secret.state, secret)
env.FadeShowTextures(secret.state, secret)
assert(secret.cooldown.alpha == 1, "a secret previous opacity must use the default on reveal")

print("OK: actionbars_hidden_cooldown_restore_test")
