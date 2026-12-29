local env = dofile("tests/helpers/character_chrome_harness.lua").Build()
local bar = env.NewFrame("Frame")
bar.Track = env.NewFrame("Frame", nil, bar)
bar.Track.Thumb = env.NewFrame("Button", nil, bar.Track)
local thumb = bar.Track.Thumb
function thumb:HasScript() return true end
for _, owner in ipairs({ bar.Track, thumb }) do
    for _, key in ipairs({ "Begin", "Middle", "End" }) do owner[key] = owner:CreateTexture() end
end
local drag = function() end
thumb:SetScript("OnMouseDown", drag)
env.SkinBase.SkinTrimScrollBar(bar)
local function CheckThumbColor()
    local surface = env.SkinBase.GetBackdrop(thumb)._quiRoundedSurface
    local color = surface.fill.center.vertex
    local expected = QUI.GUI.Colors.scrollThumb
    for i = 1, 4 do
        assert(color[i] == expected[i], "native thumb must retain shared color after scale refresh")
    end
end
CheckThumbColor()
env.UIKit.RefreshScaleBoundWidgets()
CheckThumbColor()
assert(bar.Track:GetAlpha() == 1, "native thumb parent must stay visible")
assert(env.SkinBase.GetBackdrop(thumb), "nested native thumb must have visible skin")
assert(thumb:GetScript("OnMouseDown") == drag, "native drag handler must be retained")
thumb.Begin:SetAlpha(1)
assert(thumb.Begin:GetAlpha() == 0, "native hover artwork must remain suppressed")
print("OK: minimal_scrollbar_thumb_test")

local f=assert(io.open("tests/clients/forever/framexml/Interface/AddOns/Blizzard_SharedXML/Shared/Scroll/ScrollBar.lua"))
local native=f:read("*a");f:close()
_G.ScrollBarMixin={Event={OnScroll="OnScroll"}}
for _,name in ipairs({"Update","SetThumbExtent","GetTrack","GetThumb","GetBackStepper","GetForwardStepper","GetThumbAnchor","HasScrollableExtent","SetScrollPercentageInternal"}) do
    assert(loadstring(assert(native:match("(function ScrollBarMixin:"..name.."%b().-\nend)"))))()
end
for name,fn in pairs(_G.ScrollBarMixin) do if type(fn)=="function" then bar[name]=fn end end
_G.MathUtil={Epsilon=.00001}
_G.WithinRangeExclusive=function(value,a,b) return value>a and value<b end
_G.ScrollUtil.GetScrollableDirections=function(self)
    return self.scroll>0 and self.allowed,self.scroll<1 and self.allowed
end
_G.ScrollControllerMixin={SetScrollPercentage=function(self,value) self.scroll=math.max(0,math.min(1,value)) end}
bar.Back=env.NewFrame("Button",nil,bar);bar.Forward=env.NewFrame("Button",nil,bar)
for _,control in ipairs({thumb,bar.Back,bar.Forward}) do
    function control:SetEnabled(value) self.enabled=value end
end
bar.Track:SetSize(8,400);bar.thumbAnchor="TOP";bar.minThumbExtent=23;bar.useProportionalThumb=true
bar.visible=.25;bar.scroll=0;bar.allowed=true;bar.hideIfUnscrollable=true
function bar:GetTrackExtent() return self.Track:GetHeight() end
function bar:GetFrameExtent(frame) return frame:GetHeight() end
function bar:SetFrameExtent(frame,value) frame:SetHeight(value) end
function bar:GetVisibleExtentPercentage() return self.visible end
function bar:GetScrollPercentage() return self.scroll end
function bar:IsScrollAllowed() return self.allowed end
local scrollEvents=0
function bar:TriggerEvent(event,value) assert(event=="OnScroll" and value==self.scroll);scrollEvents=scrollEvents+1 end
local function ApplyRecipeOwner()
    local file=assert(io.open("modules/skinning/frames/professions.lua"))
    local source=file:read("*a");file:close()
    local first=assert(source:find("local function SkinRecipeList(",1,true))
    local last=assert(source:find("local function SkinCraftingPage(",first,true))
    local chunk=assert(loadstring(source:sub(first,last-1).."\nreturn SkinRecipeList"))
    setfenv(chunk,setmetatable({SkinBase=env.SkinBase,HookRecipeRowHover=function() end,StyleScrollBoxRow=function() end},{__index=_G}))
    local owner=env.NewFrame("Frame");owner.RegisterForWidgetSet=false;owner.ScrollBar=bar
    chunk()(owner)
end
bar:Update();ApplyRecipeOwner()
assert(bar:IsShown() and thumb:IsShown() and thumb.enabled and thumb:GetHeight()==100
    and bar.Track:GetAlpha()==1 and env.SkinBase.GetBackdrop(thumb)._quiRoundedSurface,
    "recipe owner styling must retain native visible proportional thumb")
bar:SetScrollPercentageInternal(.5)
local point=thumb.points[#thumb.points]
assert(point[2]==bar.Track and point[4]==0 and point[5]==-150 and scrollEvents==1
    and bar.Back.enabled and bar.Forward.enabled,"native scrollbar percentage update must retain thumb geometry and scroll event")
bar.visible=1;bar:Update()
assert(not bar:IsShown() and not thumb:IsShown() and not thumb.enabled,
    "native unscrollable recipe list must hide scrollbar and thumb")
ApplyRecipeOwner();assert(not bar:IsShown() and not thumb:IsShown(),"theme styling must respect native unscrollable visibility")
bar.visible=.1;bar:Update()
assert(bar:IsShown() and thumb:IsShown() and thumb:GetHeight()==40,"native provider transition must restore proportional thumb")
bar.Track:SetHeight(15);bar:Update()
assert(not thumb:IsShown(),"native clamped thumb must hide when the track is smaller than minimum extent")
bar.Track:SetHeight(400);bar.allowed=false;bar:Update()
assert(thumb:IsShown() and not thumb.enabled,"native disabled scrolling must retain its visible but disabled thumb")
bar.allowed=true;bar:Update();assert(thumb.enabled)
local mf=assert(io.open("tests/clients/forever/framexml/Interface/AddOns/Blizzard_SharedXML/Shared/Scroll/MinimalScrollBar.lua"))
local minimal=mf:read("*a");mf:close()
_G.MinimalScrollBarThumbScriptsMixin={}
for _,name in ipairs({"GetAtlas","OnButtonStateChanged","OnSizeChanged"}) do
    assert(loadstring(assert(minimal:match("(function MinimalScrollBarThumbScriptsMixin:"..name.."%b().-\nend)"))))()
    thumb[name]=_G.MinimalScrollBarThumbScriptsMixin[name]
end
function thumb:IsEnabled() return self.enabled end
_G.TextureKitConstants={UseAtlasSize=true}
_G.C_Texture={GetAtlasInfo=function(atlas) assert(atlas=="down-middle");return {width=8,height=100} end}
function thumb.Middle:GetAtlas() return self.atlas end
for _,state in ipairs({"up","over","down"}) do
    thumb[state.."MiddleTexture"]=state.."-middle";thumb[state.."BeginTexture"]=state.."-begin";thumb[state.."EndTexture"]=state.."-end"
end
thumb.down=true;thumb:OnButtonStateChanged();thumb:OnSizeChanged(8,40)
assert(thumb.Middle:GetAtlas()=="down-middle" and thumb.Middle:GetHeight()==40 and thumb.Middle:GetAlpha()==0
    and env.SkinBase.GetBackdrop(thumb) and thumb:GetScript("OnMouseDown")==drag,
    "native pressed thumb atlas/sizing updates must retain QUI chrome and original drag script")
print("Native recipe scrollbar extent, state and thumb updates passed")

local skin = env.SkinBase
local function alpha()
    return skin.GetBackdrop(thumb)._quiRoundedSurface.fill.center.vertex[4]
end
local idle = alpha()
thumb:Fire("OnEnter")
assert(alpha() > idle)
thumb:Fire("OnMouseDown", "LeftButton")
local held = alpha()
thumb:Fire("OnLeave")
assert(alpha() == held and held > idle, "dragging outside the thumb retains feedback")
thumb:Fire("OnMouseUp", "LeftButton")
assert(alpha() == idle and #thumb.hooks.OnMouseDown == 1, "only one hook after reskin")
thumb:Fire("OnMouseDown", "LeftButton")
thumb.enabled = false
thumb:Fire("OnDisable")
assert(alpha() < idle, "disabled thumb must dim and cancel a drag")
thumb.enabled = true
thumb:Fire("OnEnable")
assert(alpha() == idle)
QUI.GUI.Colors.scrollThumb[1] = 0.73
for _, listener in ipairs(env.accentListeners) do listener() end
CheckThumbColor()

local horizontal = env.NewFrame("Slider")
horizontal.ThumbTexture = horizontal:CreateTexture()
horizontal.ThumbTexture:SetSize(48, 24)
function horizontal:GetOrientation() return "HORIZONTAL" end
skin.SkinTrimScrollBar(horizontal)
assert(horizontal.ThumbTexture:GetWidth() == 48 and horizontal.ThumbTexture:GetHeight() < 24,
    "styling must preserve the horizontal thumb's length")

local slider = env.NewFrame("Slider")
slider.NineSlice = env.NewFrame("Frame", nil, slider)
local nativeThumb = slider:CreateTexture()
nativeThumb:SetSize(32, 32)
function slider:GetThumbTexture() return nativeThumb end
function slider:CreateMaskTexture() return self:CreateTexture() end
local create = slider.CreateTexture
function slider:CreateTexture(...)
    local texture = create(self, ...)
    function texture:AddMaskTexture(mask) self.mask = mask end
    return texture
end
local changes = 0
QUI.GUI.Colors.sliderThumb = {1, 1, 1, 1}
QUI.GUI.Colors.accent = {1, 0, 0, 1}
slider:SetScript("OnValueChanged", function() changes = changes + 1 end)
skin.SkinSlider(slider)
local handle = skin.GetFrameData(slider, "scrollThumb").texture
skin.SkinSlider(slider)
assert(handle == skin.GetFrameData(slider, "scrollThumb").texture and handle.mask
    and select(2, handle:GetPoint()) == nativeThumb and nativeThumb:GetWidth() == 32,
    "value slider must follow its native thumb without resizing it or creating duplicate art")
assert(changes == 0 and #slider.hooks.OnMouseDown == 1)
slider:Fire("OnEnter")
assert(handle.color[2] < 1 and handle.color[2] > 0, "opaque thumb should tint on hover")
slider:Fire("OnMouseDown", "LeftButton")
assert(handle.color[2] == 0)
slider:Fire("OnMouseUp", "LeftButton")
slider:Fire("OnLeave")
assert(handle.color[2] == 1)
slider:Fire("OnValueChanged", 15)
assert(changes == 1)
