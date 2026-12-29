local env = dofile("tests/helpers/character_chrome_harness.lua").Build()
local skin = env.SkinBase
local callbacks = {}
skin.OnAddOnLoaded = function(name, callback) callbacks[name] = callback end
env.profile.general.skinFriends = true
local function child(parent, key, kind)
    local frame = env.NewFrame(kind or "Frame", nil, parent)
    if kind == "Button" then frame.DisabledTexture = frame:CreateTexture() end
    parent[key] = frame
    return frame
end
local frame = env.NewFrame("Frame")
_G.AddFriendFrame = frame
frame:Hide()
local border = child(frame, "Border")
child(frame, "CloseButton", "Button")
local entry = child(frame, "EntryFrame")
local controls = child(entry, "EditBoxContainer")
local send = child(controls, "AcceptButton", "Button")
local cancel = child(controls, "CancelButton", "Button")
local edit = child(controls, "NameEditBox", "EditBox")
local okay = child(child(frame, "InfoFrame"), "OkayButton", "Button")
local icon = entry:CreateTexture()
local click = function() error("skinning must not submit a request") end
send:SetScript("OnClick", click)
send.enabled = false
assert(loadfile("modules/skinning/frames/social.lua"))("QUI", env.ns)
callbacks.Blizzard_AddFriend()
assert(not skin.GetBackdrop(frame), "hidden layout must defer to first show")
frame:Show()
local surface = skin.GetBackdrop(frame)
assert(surface and surface.ignoreInLayout and not border:IsShown())
assert(skin.GetBackdrop(send) and skin.GetBackdrop(cancel) and skin.GetBackdrop(okay) and skin.GetBackdrop(edit))
assert(skin.GetFrameData(frame.CloseButton, "closeLabel") and icon:GetAlpha() == 1)
local hooks = #frame.hooks.OnShow
frame:Hide()
border:Show()
frame:Show()
assert(not border:IsShown() and skin.GetBackdrop(frame) == surface and #frame.hooks.OnShow == hooks)
assert(send:GetScript("OnClick") == click and not send:IsEnabled())
local name = env.NewFrame("EditBox")
skin.SkinEditBox(name, { insetY = 11 })
skin.RefreshWidget(name)
local bd = skin.GetBackdrop(name)
assert(select(5, bd:GetPoint(1)) == -11 and select(5, bd:GetPoint(2)) == 11,
    "loadout name background must clear the native label after refresh")
print("OK: Retail Add Friend, page controls, reopen and name field insets")
