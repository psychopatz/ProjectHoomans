-- Consolidated NPC Authoring preview helpers: weapon pose classification,
-- zoom buttons, and presentation body-part grouping.

local UI = PsychopatzCore and PsychopatzCore.UI or nil
local Helpers = {}

-- Weapon animation categories (native and modded HandWeapons).
function Helpers.DescribeWeapon(item)
    if not item or not WeaponType or not WeaponType.getWeaponType
        or not instanceof or not instanceof(item, "HandWeapon") then return nil end
    local kind = WeaponType.getWeaponType(item)
    return kind and kind:getType()
end

-- Portrait zoom controls.
function Helpers.BuildZoom(parent, portrait)
    local ui = UI or PsychopatzCore.UI
    local buttons = {}
    for index, delta in ipairs({ -1, 1 }) do
        local out = delta < 0
        local button = ui.CreateButton(parent, {
            title = out and "-" or "+", target = portrait, variant = "quiet",
            onclick = function(target) target:zoomBy(delta, true) end,
        })
        button.tooltip = PNC.Translation.GetKey(
            out and "UI_PNC_Authoring_ZoomOut" or "UI_PNC_Authoring_ZoomIn",
            out and "Zoom out" or "Zoom in")
        buttons[index] = button
    end
    return buttons
end

function Helpers.LayoutZoom(buttons, x, y, width, height, gap, visible)
    local ui = UI or PsychopatzCore.UI
    local buttonWidth = math.max(1, (width - gap) / 2)
    for index, button in ipairs(buttons) do
        button:setVisible(visible)
        if visible then
            ui.Layout.SetBounds(button, x + (index - 1) * (buttonWidth + gap), y, buttonWidth, height)
        end
    end
end

-- Presentation body-part groups (native/mod body-location IDs remain canonical).
local BODY_PART_DEFINITIONS = {
    { id = "head", key = "Head", label = "Head and face", tokens = "fullsuithead|scba|head|helmet|mask|hood|hat|makeup|lipstick|eyeshadow|lefteye|righteye|eyes|eye|ears|ear|nose" },
    { id = "neck", key = "Neck", label = "Neck", tokens = "necklace|neck|scarf|gorget" },
    { id = "torso", key = "Torso", label = "Torso and layers", tokens = "underwearbra|underweartop|underweartorso|hoodedponcho|sweaterhood|tshirt|shortsleeveshirt|jersey|fulltop|tanktop|shoulderholster|shoulderpad|vesttexture|leftarm|rightarm|elbow|wound|bandage|zeddmg|bodycostume|boilersuit|cuirass|shirt|vest|jacket|torso|suit|sweater|longdress|dress|bathrobe|fullrobe|robe|poncho|sportshoulderpad|sportshoulderpadontop" },
    { id = "hands", key = "Hands", label = "Hands and jewelry", tokens = "forearm|hand|glove|ringfinger|middlefinger|finger|leftwrist|rightwrist|wrist|bracelet" },
    { id = "waist", key = "Waist", label = "Waist and holsters", tokens = "belt|holster|ammo|strap|bellybutton|codpiece|tail" },
    { id = "legs", key = "Legs", label = "Legs", tokens = "shortpants|pants|trousers|longskirt|skirt|leg|thigh|knee|gaiter|calf|shorts|underwear" },
    { id = "feet", key = "Feet", label = "Feet", tokens = "ankleholster|shoe|sock|foot|boot" },
    { id = "back", key = "Back", label = "Back and bags", tokens = "back|bag|fanny|webbing|satchel" },
    { id = "other", key = "Other", label = "Other equipment", tokens = "" },
    { id = "held", key = "Held", label = "Held items and attachments", tokens = "" },
    { id = "carry", key = "Carried", label = "Carried items", tokens = "" },
}

function Helpers.AllBodyParts()
    return BODY_PART_DEFINITIONS
end

function Helpers.BodyPartGroup(location)
    local suffix = string.match(tostring(location or ""), "([^:]+)$") or ""
    local words = " " .. string.lower(string.gsub(string.gsub(suffix, "([a-z])([A-Z])", "%1 %2"), "[^%w]+", " ")) .. " "
    local raw = string.gsub(words, "[^%w]", "")
    local best, score = BODY_PART_DEFINITIONS[9], 0
    for _, group in ipairs(BODY_PART_DEFINITIONS) do
        for token in string.gmatch(group.tokens, "[^|]+") do
            if #token > score and (string.sub(raw, 1, #token) == token or string.find(words, " " .. token .. " ", 1, true)) then
                best, score = group, #token
            end
        end
    end
    return best
end

return Helpers
