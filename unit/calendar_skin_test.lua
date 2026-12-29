local env = dofile("tests/helpers/character_chrome_harness.lua").Build()
local skin, general = env.SkinBase, env.profile.general
local callbacks = {}
skin.OnAddOnLoaded = function(name, fn) callbacks[name] = fn end
assert(loadfile("modules/skinning/frames/misc_frames.lua"))("QUI", env.ns)
local apply = assert(callbacks.Blizzard_Calendar)
local frame = env.NewFrame("Frame")
_G.CalendarFrame = frame
local parchment = frame:CreateTexture()
local day = env.NewFrame("Button", nil, frame)
_G.CalendarDayButton1 = day
day:SetSize(91, 91)
day.normalTexture = day:CreateTexture()
day.highlightTexture = day:CreateTexture()
function day.highlightTexture:SetBlendMode(mode) self.blend = mode end
day.highlightTexture:SetAlpha(0.5)
local event = env.NewFrame("Button", nil, day)
_G.CalendarDayButton1EventButton1 = event
event.highlightTexture = event:CreateTexture()
event.highlightTexture.SetBlendMode = day.highlightTexture.SetBlendMode
local banner = day:CreateTexture()
banner:SetTexture("holiday")
_G.CalendarTodayFrame = env.NewFrame("Frame", nil, day)
_G.CalendarViewHolidayFrame = env.NewFrame("Frame", nil, frame)
local editor = env.NewFrame("Frame", nil, frame)
_G.CalendarCreateEventFrame = editor
_G.CalendarCreateEventFrameButtonBackground = editor:CreateTexture()
_G.CalendarCreateEventDivider = editor:CreateTexture()
local list = env.NewFrame("Frame", nil, editor)
_G.CalendarCreateEventInviteList = list
list.ScrollBox = env.NewFrame("Frame", nil, list)
local acquired
skin.HookScrollBoxAcquired = function(box, fn)
    assert(box == list.ScrollBox and not acquired)
    acquired = fn
end
local row = env.NewFrame("Button", nil, list.ScrollBox)
row.Name = row:CreateFontString()
row.Class = row:CreateFontString()
row.Name:SetPoint("LEFT", row, "LEFT")
row.Name:SetWidth(110)
row.Name:SetTextColor(1, 1, 1)
row.Class:SetTextColor(1, 1, 1)
function row.Name:SetWordWrap(value) self.wrap = value end
local viewer = env.NewFrame("Frame", nil, frame)
_G.CalendarViewEventFrame = viewer
local description = env.NewFrame("Frame", nil, viewer)
_G.CalendarViewEventDescriptionContainer = description
description.NineSlice = env.NewFrame("Frame", nil, description)
local edge = description.NineSlice:CreateTexture()
edge:SetTexture("silver")
row.highlightTexture = row:CreateTexture()
row.highlightTexture.SetBlendMode = day.highlightTexture.SetBlendMode
_G.CalendarMassInviteFrame = env.NewFrame("Frame", nil, frame)
_G.CalendarCreateEventMassInviteButton = env.NewFrame("Button", nil, editor)
_G.CalendarCreateEventMassInviteButton.DisabledTexture = false
_G.CalendarCreateEventMassInviteButtonBorder = editor:CreateTexture()
general.skinFriends = true
general.skinCalendar = false
assert(apply() == false and not skin.GetBackdrop(frame))
general.skinCalendar = nil
apply()
acquired(row)
assert(edge:GetTexture() == nil)
assert(row.Name.width == 0 and row.Name.wrap == false)
assert(row.Name.points[1][2] == row)
local right = row.Name.points[2]
assert(right[1] == "RIGHT" and right[2] == row.Class and right[3] == "LEFT" and right[4] < 0)
assert(row.highlightTexture.blend == "ADD" and row.highlightTexture.allPoints)
assert(_G.CalendarCreateEventFrameButtonBackground:GetAlpha() == 0)
assert(_G.CalendarCreateEventMassInviteButtonBorder:GetAlpha() == 0)
assert(_G.CalendarCreateEventDivider:GetAlpha() == 0)
local line = assert(skin.GetFrameData(list, "inviteDivider"))
local backdrop = assert(skin.GetBackdrop(frame))
assert(skin.GetBackdrop(_G.CalendarViewHolidayFrame))
assert(parchment:GetAlpha() == 0 and day.normalTexture.color)
assert(day.highlightTexture.blend == "BLEND" and day.highlightTexture:GetAlpha() == 0.5)
assert(_G.CalendarTodayFrame:GetWidth() == 91)
general.skinCalendar = true
general.skinFriends = false
day.highlightTexture:SetAlpha(1)
apply()
assert(skin.GetFrameData(list, "inviteDivider") == line)
assert(day.highlightTexture:GetAlpha() == 1 and skin.GetBackdrop(frame) == backdrop)
assert(event.highlightTexture.allPoints and event.highlightTexture.blend == "BLEND")
assert(banner.texture == "holiday" and banner:GetAlpha() == 1)
print("OK: calendar_skin_test")
