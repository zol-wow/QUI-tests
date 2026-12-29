local env = dofile("tests/helpers/character_chrome_harness.lua").Build()
local owner = env.NewFrame("Button")
local label = owner:CreateFontString()
function label:SetWordWrap(value) self.wrap = value end
function label:SetMaxLines(value) self.lines = value end
function label:SetJustifyV(value) self.vertical = value end
local function check(left, right, justify)
    env.UIKit.InsetLabel(label, owner, left, right, justify)
    assert(label.wrap == false and label.lines == 1)
    assert(label.justifyH == justify and label.vertical == "MIDDLE")
    assert(#label.points == 2)
    local a, b = unpack(label.points)
    assert(a[1] == "LEFT" and a[2] == owner and a[4] == left)
    assert(b[1] == "RIGHT" and b[2] == owner and b[4] == -right)
end
check(6, 20, "LEFT")
check(24, 24, "CENTER")
function label:IsForbidden() return true end
env.UIKit.InsetLabel(label, owner, 0, 0, "RIGHT")
assert(label.justifyH == "CENTER" and label.points[1][4] == 24)
print("OK: skinning_label_layout_test")
