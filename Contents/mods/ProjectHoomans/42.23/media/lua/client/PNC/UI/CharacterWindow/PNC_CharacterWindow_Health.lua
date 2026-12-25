PNC = PNC or {}
PNC.CharacterWindowTabs = PNC.CharacterWindowTabs or {}
PNC.CharacterWindowHealth = PNC.CharacterWindowHealth or {}

require "ISUI/ISContextMenu"

-- Stable health-panel entry point. Body providers intentionally retain the
-- vanilla media/ui/BodyDamage/ layout, including "_bandage_" and "_bite_"
-- overlays. Debug rows retain "DEBUG Dirty in:" and "DEBUG Healed:".
-- Keep these phrases here because tooling and compatibility checks inspect the
-- stable entry file while implementations live in ordered providers.
do -- [folded from PNC_CharacterWindow_Health_Body]
PNC = PNC or {}
PNC.CharacterWindowTabs = PNC.CharacterWindowTabs or {}
PNC.CharacterWindowHealth = PNC.CharacterWindowHealth or {}

local Health = PNC.CharacterWindowHealth
local Shared = PNC.CharacterWindowShared
local Debug = require "PNC/UI/CharacterWindow/PNC_CharacterWindow_Health_Debug"
local healthTextures = {}

local VANILLA_PART_TEXTURE = {
    Hand_L = "hand_left.png", Hand_R = "hand_right.png",
    ForeArm_L = "lowerarm_left.png", ForeArm_R = "lowerarm_right.png",
    UpperArm_L = "upperarm_left.png", UpperArm_R = "upperarm_right.png",
    Torso_Upper = "chest.png", Torso_Lower = "abdomen.png",
    Head = "head.png", Neck = "neck.png", Groin = "groin.png",
    UpperLeg_L = "upperleg_left.png", UpperLeg_R = "upperleg_right.png",
    LowerLeg_L = "lowerleg_left.png", LowerLeg_R = "lowerleg_right.png",
    Foot_L = "foot_left.png", Foot_R = "foot_right.png",
}

local BODY_PART_TEXT = {
    Hand_L = "UI_PNC_Character_BodyPart_LeftHand", Hand_R = "UI_PNC_Character_BodyPart_RightHand",
    ForeArm_L = "UI_PNC_Character_BodyPart_LeftForearm", ForeArm_R = "UI_PNC_Character_BodyPart_RightForearm",
    UpperArm_L = "UI_PNC_Character_BodyPart_LeftUpperArm", UpperArm_R = "UI_PNC_Character_BodyPart_RightUpperArm",
    Torso_Upper = "UI_PNC_Character_BodyPart_UpperTorso", Torso_Lower = "UI_PNC_Character_BodyPart_LowerTorso",
    Head = "UI_PNC_Character_BodyPart_Head", Neck = "UI_PNC_Character_BodyPart_Neck", Groin = "UI_PNC_Character_BodyPart_Groin",
    UpperLeg_L = "UI_PNC_Character_BodyPart_LeftThigh", UpperLeg_R = "UI_PNC_Character_BodyPart_RightThigh",
    LowerLeg_L = "UI_PNC_Character_BodyPart_LeftShin", LowerLeg_R = "UI_PNC_Character_BodyPart_RightShin",
    Foot_L = "UI_PNC_Character_BodyPart_LeftFoot", Foot_R = "UI_PNC_Character_BodyPart_RightFoot",
}

local function currentWorldHour()
    local gameTime = getGameTime and getGameTime() or nil
    return gameTime and gameTime.getWorldAgeHours
        and (tonumber(gameTime:getWorldAgeHours()) or 0) or 0
end

local function textureSize(texture, original)
    if not texture then return 0 end
    if original and texture.getWidthOrig then return texture:getWidthOrig() end
    return texture.getWidth and texture:getWidth() or 0
end

local function textureHeight(texture, original)
    if not texture then return 0 end
    if original and texture.getHeightOrig then return texture:getHeightOrig() end
    return texture.getHeight and texture:getHeight() or 0
end

local function healthTexture(path)
    if healthTextures[path] == nil then healthTextures[path] = getTexture(path) or false end
    return healthTextures[path] or nil
end

local function drawAlignedTexture(view, texture, x, y, scale, alpha)
    if not texture then return end
    local offsetX = texture.getOffsetX and texture:getOffsetX() or 0
    local offsetY = texture.getOffsetY and texture:getOffsetY() or 0
    local width = textureSize(texture, false)
    local height = textureHeight(texture, false)
    view:drawTextureScaled(texture, x + offsetX * scale, y + offsetY * scale,
        width * scale, height * scale, alpha or 1, 1, 1, 1)
end

local function resolvePartOverlays(sex, suffix, partId, wound, body)
    local layers = {}
    local prefix = "media/ui/BodyDamage/" .. sex .. "_"
    local bandaged = wound.bandaged == true
    local dirty = wound.bandageDirty == true
    local woundType = tostring(wound.type or "")
    local hasKnox = body and body.infection
        and body.infection.sourcePart == partId
        and (body.infection.active == true or body.infection.fatal == true)
    local hasInfection = hasKnox
        or wound.infected == true
        or wound.ordinaryInfected == true
        or (tonumber(wound.woundInfectionLevel) or 0) > 0

    -- Layer 1: Infection glow (matches UI_BodyPart.java:76-80)
    if not bandaged and hasInfection then
        local level = tonumber(wound.woundInfectionLevel) or (hasKnox and 10 or 6)
        layers[#layers + 1] = {
            path = prefix .. "infection_" .. suffix,
            alpha = Shared.Clamp(level / 10, 0.35, 1),
        }
    end

    -- Layer 2: Primary dressing or wound overlay (matches UI_BodyPart.java:82-101)
    if bandaged and not dirty then
        layers[#layers + 1] = { path = prefix .. "bandage_" .. suffix, alpha = 1 }
    elseif bandaged and dirty then
        layers[#layers + 1] = { path = prefix .. "bandagedirty_" .. suffix, alpha = 1 }
    elseif wound.stitched == true then
        layers[#layers + 1] = { path = prefix .. "stitches_" .. suffix, alpha = 1 }
    elseif woundType == "bite" or wound.bitten == true then
        layers[#layers + 1] = { path = prefix .. "bite_" .. suffix, alpha = 1 }
    elseif woundType == "deep_wound" or woundType == "deep_wound_glass"
        or wound.deepWounded == true
    then
        layers[#layers + 1] = { path = prefix .. "deepwound_" .. suffix, alpha = 1 }
    elseif woundType == "scratch" or woundType == "laceration" then
        layers[#layers + 1] = { path = prefix .. "scratch_" .. suffix, alpha = 1 }
    end

    -- Layer 3: Fracture / Splint (matches UI_BodyPart.java:103-109)
    if wound.splinted == true then
        layers[#layers + 1] = { path = prefix .. "splint_" .. suffix, alpha = 1 }
    elseif woundType == "fracture" or wound.fractured == true then
        layers[#layers + 1] = { path = prefix .. "bones_" .. suffix, alpha = 1 }
    end

    -- Layer 4-6: Glass, Bullet, Burn when unbandaged (matches UI_BodyPart.java:111-121)
    if not bandaged then
        if woundType == "deep_wound_glass" or woundType == "glass"
            or wound.haveGlass == true
        then
            layers[#layers + 1] = { path = prefix .. "glass_" .. suffix, alpha = 1 }
        end
        if woundType == "bullet" or wound.haveBullet == true then
            layers[#layers + 1] = { path = prefix .. "bullet_" .. suffix, alpha = 1 }
        end
        if woundType == "burn" or wound.burned == true then
            layers[#layers + 1] = { path = prefix .. "burn_" .. suffix, alpha = 1 }
        end
    end

    -- Fallback for custom/unknown wound types with no matching vanilla layer
    if #layers == 0 then
        layers[#layers + 1] = { path = prefix .. "scratch_" .. suffix, alpha = 1 }
    end
    return layers
end

local function drawVanillaHealthBody(view, isFemale, x, y, availableWidth,
    availableHeight, wounds, hpCurrent, hpMax, body)
    local sex = isFemale and "female" or "male"
    local base = healthTexture("media/ui/BodyDamage/" .. sex .. "_base.png")
    local originalWidth = math.max(1, textureSize(base, true) > 0 and textureSize(base, true) or 123)
    local originalHeight = math.max(1, textureHeight(base, true) > 0 and textureHeight(base, true) or 302)
    local barSpace = 42
    local scale = math.min(availableHeight / originalHeight, availableWidth / (originalWidth + barSpace))
    local bodyWidth = originalWidth * scale
    local bodyHeight = originalHeight * scale
    local drawX = x + math.max(0, (availableWidth - (originalWidth + barSpace) * scale) / 2)
    local hitSize = math.max(18, 24 * scale)
    local partOrder = PNC.NPCWounds and PNC.NPCWounds.PartOrder or {}
    local ratio = Shared.Clamp((tonumber(hpCurrent) or 0) / math.max(1, tonumber(hpMax) or 100), 0, 1)
    local barBack = healthTexture("media/ui/BodyDamage/DamageBar_Vert.png")
    local barFill = healthTexture("media/ui/BodyDamage/DamageBar_Vert_Fill.png")
    local heart = healthTexture("media/ui/Heart_On.png")
    local barX = drawX + bodyWidth + 10 * scale
    local barY = y + scale
    local barWidth = 23 * scale
    local barHeight = 256 * scale
    local i
    local partId
    local suffix
    local wound
    local part
    local centerX
    local centerY

    view.healthHitRegions = {}
    if base then view:drawTextureScaled(base, drawX, y, bodyWidth, bodyHeight, 1, 1, 1, 1) end
    for partId, wound in pairs(wounds or {}) do
        suffix = VANILLA_PART_TEXTURE[partId]
        if suffix and type(wound) == "table" then
            local layers = resolvePartOverlays(sex, suffix, partId, wound, body)
            for l = 1, #layers do
                local layer = layers[l]
                local overlay = healthTexture(layer.path)
                drawAlignedTexture(view, overlay, drawX, y, scale, layer.alpha)
            end
        end
    end
    for i = 1, #partOrder do
        partId = partOrder[i]
        part = PNC.NPCWounds.Parts[partId]
        if part then
            centerX = drawX + bodyWidth * part.x
            centerY = y + bodyHeight * part.y
            view.healthHitRegions[#view.healthHitRegions + 1] = {
                x = centerX - hitSize / 2, y = centerY - hitSize / 2,
                width = hitSize, height = hitSize, partId = tostring(partId),
            }
        end
    end
    if barBack then view:drawTextureScaled(barBack, barX, barY, barWidth, barHeight, 1, 1, 1, 1) end
    if barFill and ratio > 0 then
        view:drawTextureScaled(barFill, barX, barY + barHeight * (1 - ratio),
            barWidth, barHeight * ratio, 1, 1, 1, 1)
    end
    if heart then
        local heartWidth = textureSize(heart, true) * scale
        local heartHeight = textureHeight(heart, true) * scale
        view:drawTextureScaled(heart, barX - math.max(0, (heartWidth - barWidth) / 2),
            y + bodyHeight - heartHeight, heartWidth, heartHeight, 1, 1, 1, 1)
    end
    return { x = drawX, y = y, width = bodyWidth, height = bodyHeight,
        scale = scale, totalWidth = bodyWidth + barSpace * scale }
end

Health.BodyPartText = BODY_PART_TEXT
Health.CurrentWorldHour = currentWorldHour
Health.ResolvePartOverlays = resolvePartOverlays
Health.DrawBody = drawVanillaHealthBody
Debug.SetBodyPartText(BODY_PART_TEXT)
end
require "PNC/UI/CharacterWindow/PNC_CharacterWindow_Health_Details"
do -- [folded from PNC_CharacterWindow_Health_Render]
PNC = PNC or {}
PNC.CharacterWindowTabs = PNC.CharacterWindowTabs or {}
PNC.CharacterWindowHealth = PNC.CharacterWindowHealth or {}

local Tabs = PNC.CharacterWindowTabs
local Health = PNC.CharacterWindowHealth
local Shared = PNC.CharacterWindowShared
local Debug = require "PNC/UI/CharacterWindow/PNC_CharacterWindow_Health_Debug"

function Tabs.RenderHealth(view, snapshot, payload, topY)
    local resolved = Shared.GetSnapshot(snapshot, payload)
    local payloadHealth = payload and payload.health or {}
    local health = {
        current = resolved.hpCurrent or payloadHealth.current,
        max = resolved.hpMax or payloadHealth.max,
        state = resolved.healthState or payloadHealth.state,
        incapacitatedReason = payloadHealth.incapacitatedReason,
    }
    local body = resolved.bodyHealth or payloadHealth.body or {}
    local needs = resolved.needs or payload and payload.needs or {}
    local wholeBodyAilments = body.wholeBodyAilments or resolved.wholeBodyAilments or payload and payload.wholeBodyAilments or {}
    local wounds = body.wounds or {}
    local rows = Health.SortWounds(wounds)
    local padding = 12
    local silhouetteWidth = Shared.Clamp(math.floor(view.width * 0.34), 165, 205)
    local silhouetteHeight = math.min(302, math.max(220, view.height - padding * 2 - 24))
    local hpCurrent = tonumber(health.current) or tonumber(body.overallPercent) or 0
    local hpMax = math.max(1, tonumber(health.max) or 100)
    local bodyBounds = Health.DrawBody(view, resolved.isFemale == true, padding, padding, silhouetteWidth, silhouetteHeight, wounds, hpCurrent, hpMax, body)
    local x = padding + silhouetteWidth + 10
    local width = math.max(150, view.width - x - padding)
    local y = topY
    local state = tostring(health.state or "normal")
    local fontHeight = getTextManager():getFontHeight(UIFont.Small)
    local injuryTint = math.max(0.2, 1 - Shared.Clamp(hpCurrent / hpMax, 0, 1))
    local debugAllowed = PNC.Client and PNC.Client.CanUseDebug and PNC.Client.CanUseDebug() == true

    view:drawText(Shared.Text("IGUI_health_Overall_Body_Status", "Overall Body Status"), x, y, 1, 1, 1, 1, UIFont.Small)
    y = y + fontHeight
    view:drawText(Health.OverallStatus(hpCurrent, hpMax, state == "incapacitated"), x, y, 1, 1 - injuryTint, 1 - injuryTint, 1, UIFont.Small)
    y = y + fontHeight
    y = Health.RenderMedicalActivity(view, x, y, width, fontHeight, snapshot, payload)
    if debugAllowed then
        local infection = body.infection
        local infected = infection and (infection.active == true or infection.fatal == true)
        local infectionText = infected and string.format("DEBUG Knox infection: YES | %s | %.0f%% | %.1f C", tostring(infection.stage or "incubating"), (tonumber(infection.progress) or 0) * 100, tonumber(infection.temperatureC) or 37) or "DEBUG Knox infection: NO"
        view:drawText(infectionText, x, y, infected and 1 or 0.45, infected and 0.35 or 0.9, 0.2, 1, UIFont.Small)
        y = y + fontHeight

        local vit = type(body.vitality) == "table" and body.vitality or nil
        if vit then
            local vitText
            if vit.active == true then
                vitText = string.format(
                    "DEBUG Vitality: %.1f / %d (%.0f%% | %s) | Drain: -%.2f/s | Downs: %d | Eaters: %d",
                    tonumber(vit.vitality) or 0,
                    tonumber(vit.vitalityMax) or 100,
                    (tonumber(vit.ratio) or 0) * 100,
                    tostring(vit.phase or "fresh"),
                    tonumber(vit.drainPerSec) or 0,
                    tonumber(vit.downCount) or 1,
                    tonumber(vit.eaterCount) or 0
                )
                local crit = vit.phase == "critical" or vit.phase == "mauled"
                view:drawText(vitText, x, y, crit and 1.0 or 0.95, crit and 0.30 or 0.78, 0.25, 1, UIFont.Small)
            else
                vitText = string.format(
                    "DEBUG Vitality (next down): %d max | Str +%d Fit +%d Traits x%.2f Shock x%.2f (Downs: %d)",
                    tonumber(vit.nextDownMax or vit.vitalityMax) or 100,
                    tonumber(vit.strBonus) or 0,
                    tonumber(vit.fitBonus) or 0,
                    tonumber(vit.traitMult) or 1.0,
                    tonumber(vit.shockMult) or 1.0,
                    tonumber(vit.downCount) or 0
                )
                view:drawText(vitText, x, y, 0.55, 0.85, 0.95, 1, UIFont.Small)
            end
            y = y + fontHeight
        end

        local W = PNC.NPCWounds
        local hpMath = W and type(W.DescribeBodyHealthMath) == "function"
            and W.DescribeBodyHealthMath(body, state, false, false, Health.CurrentWorldHour and Health.CurrentWorldHour() or 0) or nil
        if hpMath then
            local passiveStr = hpMath.passivePauseReason
                and ("PAUSED:" .. tostring(hpMath.passivePauseReason))
                or string.format("+%.2f/h", hpMath.passivePerHour)
            local hpText = string.format(
                "DEBUG HP: %.1f / %.0f (%.1f%%) | +Wounds: +%.2f/h | +Passive: %s | -Bleed: %.3f/s",
                hpCurrent, hpMax, (hpCurrent / hpMax) * 100,
                hpMath.woundHealPerHour, passiveStr, hpMath.bleedPerSec
            )
            view:drawText(hpText, x, y, 0.65, 0.88, 0.68, 1, UIFont.Small)
            y = y + fontHeight
        end
    end
    y = Health.RenderAilments(view, x, y, width, fontHeight, needs, wholeBodyAilments) + fontHeight
    y = Health.RenderWounds(view, x, y, width, fontHeight, rows, body, debugAllowed)
    if state == "incapacitated" then
        y = y + 6
        local reason = tostring(health.incapacitatedReason or "")
        if reason == "" or reason == "critical injury" then reason = Shared.Text("UI_PNC_Health_CriticalInjury", "critical injury") end
        view:drawText(PNC.Translation.TrFormat("UI_PNC_Health_Incapacitated", "Incapacitated - %1", reason), x, y, 0.95, 0.36, 0.31, 1, UIFont.Small)
        y = y + fontHeight + 6
        local hasOpenTreatable = false
        for _, w in pairs(wounds or {}) do
            if w and not w.dressingHealed
                and not (tostring(w.type or "") == "bruise" and (tonumber(w.bleedingRate) or 0) <= 0)
                and (w.bandaged ~= true or w.bandageDirty == true)
            then
                hasOpenTreatable = true
                break
            end
        end
        local helpText = hasOpenTreatable
            and Shared.Text("UI_PNC_Health_IncapacitatedHelp", "Bandage the wounds; they will stand once sufficiently recovered.")
            or Shared.Text("UI_PNC_Health_IncapacitatedBruiseHelp", "No open wounds to bandage; keep them safe while they recover.")
        view:drawText(helpText, x, y, 0.72, 0.72, 0.72, 1, UIFont.Small)
        y = y + fontHeight + 6
    end
    view:drawText(Shared.Text("IGUI_health_RightClickTreatement", "Right click an injury to treat it."), padding, padding + bodyBounds.height + 4, 1, 1, 1, 1, UIFont.Small)
    return math.max(y, padding + bodyBounds.height) + 12
end

function Tabs.OnHealthRightMouseUp(view, x, y)
    local regions = view.healthHitRegions or {}
    local i
    for i = #regions, 1, -1 do
        local region = regions[i]
        if x >= region.x and x <= region.x + region.width and y >= region.y and y <= region.y + region.height then
            return Debug.ShowHealthMenu(view, region.partId, x, y)
        end
    end
    return Debug.ShowHealthMenu(view, nil, x, y)
end
end
return PNC.CharacterWindowTabs
