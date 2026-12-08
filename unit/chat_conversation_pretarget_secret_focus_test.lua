-- tests/unit/chat_conversation_pretarget_secret_focus_test.lua
-- The chat edit box's HasFocus() returns a secret boolean under restriction.
-- Clicking a whisper tab runs PreTargetEditBox, which used to test that value
-- directly: "attempt to perform boolean test on a secret boolean value".
-- The module is loaded instrumented so truthiness tests on a secret throw
-- here exactly as they do in game.
-- Run: luajit tests/unit/chat_conversation_pretarget_secret_focus_test.lua

local Secrets = dofile("tests/helpers/secret_sentinel.lua")
local restore = Secrets.InstallSecretStub()
local secret = Secrets.MakeSecretSentinel()

local settings = { enabled = true, customDisplay = { whisperTabs = {}, windows = { {} } } }
local ns = {
    Helpers = { IsSecretValue = function(v) return _G.issecretvalue(v) end },
    QUI = { Chat = {
        _internals = {
            GetSettings = function() return settings end,
            IsChatEnabled = function(s) return s and s.enabled ~= false end,
        },
        MessageStore = { OnAppend = function() end },
        DisplayLayer = { GetWindowCount = function() return 1 end },
        TabUI = { Rebuild = function() end },
    } },
}
_G.Ambiguate = function(name) return (name:gsub("%-.*$", "")) end
_G.GetNormalizedRealmName = function() return "Realm" end
function _G.GetCVar() return "inline" end

local eb = { attrs = { chatType = "SAY" }, focus = false, text = "" }
function eb:SetChatType(t) self.attrs.chatType = t end
function eb:GetChatType() return self.attrs.chatType end
function eb:SetTellTarget(t) self.attrs.tellTarget = t end
function eb:GetTellTarget() return self.attrs.tellTarget end
function eb:UpdateHeader() end
function eb:HasFocus() return self.focus end
function eb:HasText()
    if self.secretText then return secret end
    return self.text ~= ""
end
_G.ChatFrame1EditBox = eb

assert(Secrets.LoadInstrumented("QUI_Chat/chat/conversation_manager.lua"))("QUI", ns)
local Conv = ns.QUI.Chat.ConversationManager
local key = Conv.Open("WHISPER", "Somebody-Realm", 1, false)
assert(key, "conversation opened")

local function reset(chatType)
    Conv.ClearPreTarget()
    eb.focus, eb.text, eb.secretText = false, "", nil
    eb.attrs.chatType, eb.attrs.tellTarget = chatType or "SAY", nil
end

-- The reported error: whisper tab clicked while focus is unreadable.
eb.focus = secret
Conv.PreTargetEditBox(key)
assert(eb.attrs.chatType == "WHISPER" and eb.attrs.tellTarget == "Somebody-Realm",
    "an empty edit box is pre-targeted even when its focus is unreadable")

-- Leaving the whisper tab with unreadable focus and no text resets to SAY.
Conv.ClearPreTarget()
assert(eb.attrs.chatType == "SAY", "an empty edit box is reset when its focus is unreadable")

-- Unreadable focus counts as focused: a draft is never retargeted.
reset("GUILD")
eb.focus, eb.text = secret, "half a guild message"
Conv.PreTargetEditBox(key)
assert(eb.attrs.chatType == "GUILD", "a draft is not hijacked when focus is unreadable")
assert(Conv.GetPreTargetedKey() == nil, "a skipped pre-target is not tracked")

-- ...and a whisper draft is never dropped back to SAY.
reset()
Conv.PreTargetEditBox(key)
eb.focus, eb.text = secret, "half a whisper"
Conv.ClearPreTarget()
assert(eb.attrs.chatType == "WHISPER", "a whisper draft stays a whisper when focus is unreadable")

-- Readable focus keeps the old rule: an unfocused edit box is retargeted even
-- with retained text.
reset("GUILD")
eb.focus, eb.text = false, "retained draft"
Conv.PreTargetEditBox(key)
assert(eb.attrs.chatType == "WHISPER", "an unfocused edit box is still pre-targeted")

-- Text unreadable too: it counts as a draft, so the box is left alone in both
-- directions and an existing draft never changes recipient.
reset("GUILD")
eb.focus, eb.secretText = secret, true
Conv.PreTargetEditBox(key)
assert(eb.attrs.chatType == "GUILD", "unreadable text is not pulled into a whisper")

reset()
Conv.PreTargetEditBox(key)
local otherKey = Conv.Open("WHISPER", "Other-Realm", 1, false)
eb.focus, eb.secretText = secret, true
Conv.PreTargetEditBox(otherKey)
assert(eb.attrs.chatType == "WHISPER" and eb.attrs.tellTarget == "Somebody-Realm",
    "an unreadable whisper draft keeps its recipient when another whisper tab is clicked")
Conv.ClearPreTarget()
assert(eb.attrs.chatType == "WHISPER" and eb.attrs.tellTarget == "Somebody-Realm",
    "an unreadable whisper draft is never reset to SAY")

Secrets.RestoreSecretStub(restore)
print("OK: chat_conversation_pretarget_secret_focus_test")
