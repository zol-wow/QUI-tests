local harness = dofile("tests/helpers/character_chrome_harness.lua").Build()
local function read(path)
    local file = assert(io.open(path))
    local source = file:read("*a")
    file:close()
    return source
end

local native = read("tests/framexml/Interface/AddOns/Blizzard_UIPanels_Game/Mainline/PaperDollFrame.lua")
local pane = read("modules/skinning/character_pane/character.lua")
local function noop() end
local function replay(enhanced)
    harness.SetGates(true, enhanced)
    local scene = harness.NewFrame("Frame")
    local art, count = {}, 0
    for name in native:gmatch("(%w+):Show%(%);") do
        if not art[name] and (name:match("^PaperDollInnerBorder") or name:match("^CharacterModelFrameBackground")) then
            count = count + 1
            local texture = scene:CreateTexture()
            _G[name], art[name] = texture, texture
            scene[name:gsub("^CharacterModelFrame", "")] = texture
        end
    end
    assert(count == 14, "Expected nine border pieces and five model backgrounds")
    local env = {
        CharacterFrame = {}, CharacterModelScene = scene, PaperDollItemsFrame = scene,
        PetPaperDollFrameExpBar = harness.NewFrame("Frame"), ModelSceneUtil = { SetPlayerActor = noop },
        PaperDollFrame_SetLevel = noop, PaperDollFrame_SetPlayer = noop,
        UnitRace = function() return "Human", "HUMAN" end, DressUpTexturePath = function() return "" end,
        strupper = string.upper, GetSettings = function() return { enabled = enhanced } end,
        AnchorCharacterFrameBottomTabs = noop, GetSkinBase = function() return harness.SkinBase end,
        frameState = {}, EMPTY = {}, ns = harness.ns,
    }
    setmetatable(env, { __index = _G })
    local function run(code)
        setfenv(assert(loadstring(code)), env)()
    end
    for _, name in ipairs({ "PaperDollFrame_ShowSidebar", "SetPaperDollBackground" }) do
        run(assert(native:match("function " .. name .. "%b().-\nend")))
    end
    if enhanced then
        run(assert(pane:match("local function HideBlizzardDecorations%b().-\nend")) .. "\nHideBlizzardDecorations()")
    else
        harness.Chrome.ApplyHalfSkinnedChrome()
    end
    env.PaperDollFrame_ShowSidebar({})
    env.SetPaperDollBackground(scene, "player")
    local mismatches = {}
    for name, texture in pairs(art) do
        local shown = texture:IsShown() and texture:GetAlpha() > 0
        if shown ~= (not enhanced and name:find("^CharacterModelFrame") ~= nil) then
            mismatches[#mismatches + 1] = name
        end
    end
    assert(#mismatches == 0, "Unexpected model art after sidebar return: " .. table.concat(mismatches, ", "))
    assert(scene:IsShown())
end
replay(true)
replay(false)
print("OK: character_model_sidebar_replay_test")
