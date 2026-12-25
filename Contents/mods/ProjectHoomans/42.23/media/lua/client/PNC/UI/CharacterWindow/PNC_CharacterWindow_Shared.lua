PNC = PNC or {}
PNC.CharacterWindowShared = PNC.CharacterWindowShared or {}

local Shared = PNC.CharacterWindowShared

require "PNC/UI/CharacterWindow/PNC_CharacterWindow_Shared_Core"
do -- [folded from PNC_CharacterWindow_Shared_Activity]
PNC = PNC or {}
PNC.CharacterWindowShared = PNC.CharacterWindowShared or {}

local Shared = PNC.CharacterWindowShared

local function activityPhase(state)
    if type(state) ~= "table" or state.phase == nil then return nil end
    local phase = string.lower(tostring(state.phase))
    return phase ~= "" and phase or nil
end

local function activityLabel(source, phase)
    if source == "self" then
        if phase == "bandaging" then
            return Shared.Text("UI_PNC_Medical_Self_Bandaging", "Self-bandaging")
        end
        if phase == "abstract" then
            return Shared.Text("UI_PNC_Medical_Self_Treatment", "Self-treatment")
        end
        return Shared.Text("UI_PNC_Medical_Self_Care", "Self-care")
    end
    if phase == "traveling" or phase == "travel" then
        return Shared.Text("UI_PNC_Medical_Doctor_Traveling", "Doctor traveling")
    end
    if phase == "at_patient" then
        return Shared.Text("UI_PNC_Medical_Doctor_At_Patient", "Doctor at patient")
    end
    if phase == "treating" or phase == "working" then
        return Shared.Text("UI_PNC_Medical_Doctor_Treating", "Doctor treating")
    end
    if phase == "waiting" or phase == "waiting_for_doctor" then
        return Shared.Text("UI_PNC_Medical_Waiting", "Medical care waiting")
    end
    return Shared.Text("UI_PNC_Medical_Activity", "Medical care")
end

local function nowMillis()
    if PNC.Core and PNC.Core.Now then
        return tonumber(PNC.Core.Now()) or 0
    end
    if getTimeInMillis then return tonumber(getTimeInMillis()) or 0 end
    if getTimestampMs then return tonumber(getTimestampMs()) or 0 end
    return 0
end

local function activityProgress(startedAt, finishAt)
    startedAt = tonumber(startedAt) or 0
    finishAt = tonumber(finishAt) or 0
    if startedAt <= 0 or finishAt <= startedAt then return nil end
    local now = nowMillis()
    if now <= 0 then return nil end
    return Shared.Clamp((now - startedAt) / (finishAt - startedAt), 0, 1)
end

function Shared.GetMedicalActivity(snapshot, payload)
    local resolved = Shared.GetSnapshot(snapshot, payload)
    local medical = resolved.medicalCareState
    local treatment = resolved.treatmentState
    local phase = activityPhase(medical)
    local source = "medical"
    local state = medical
    if not phase or phase == "idle" then
        phase = activityPhase(treatment)
        source = "self"
        state = treatment
    end
    if not phase or phase == "idle" then return nil end
    return {
        source = source,
        phase = phase,
        label = state.useSplint == true and Shared.Text("ContextMenu_Splint", "Splint")
            or activityLabel(source, phase),
        useSplint = state.useSplint == true,
        taskId = state.taskId,
        patientId = state.patientId,
        partId = state.partId,
        bandageType = state.bandageType,
        bandageName = state.bandageName,
        startedAt = state.startedAt,
        finishAt = state.finishAt,
        progress = activityProgress(state.startedAt, state.finishAt),
        blockedReason = state.blockedReason,
        interruptedReason = state.interruptedReason,
        lastResult = state.lastResult,
    }
end

function Shared.BuildActivitySignature(snapshot, payload)
    local resolved = Shared.GetSnapshot(snapshot, payload)
    local treatment = resolved.treatmentState or {}
    local medical = resolved.medicalCareState or {}
    local feedback = resolved.bandageFeedback or {}
    local body = resolved.bodyHealth or {}
    return table.concat({
        tostring(resolved.activeBehavior or ""),
        tostring(resolved.activeJob or ""),
        tostring(resolved.healthState or ""),
        tostring(resolved.hpCurrent or ""),
        tostring(resolved.hpMax or ""),
        tostring(body.revision or 0),
        tostring(treatment.phase or ""),
        tostring(treatment.partId or ""),
        tostring(treatment.startedAt or 0),
        tostring(treatment.finishAt or 0),
        tostring(treatment.lastResult or ""),
        tostring(treatment.interruptedReason or ""),
        tostring(medical.phase or ""),
        tostring(medical.taskId or ""),
        tostring(medical.patientId or ""),
        tostring(medical.partId or ""),
        tostring(medical.startedAt or 0),
        tostring(medical.finishAt or 0),
        tostring(medical.revision or 0),
        tostring(feedback.revision or 0),
        tostring(feedback.completedAt or 0),
    }, "|")
end
end
do -- [folded from PNC_CharacterWindow_Shared_Data]
PNC = PNC or {}
PNC.CharacterWindowShared = PNC.CharacterWindowShared or {}

local Shared = PNC.CharacterWindowShared

function Shared.GetCharacterData(snapshot, payload)
    local resolved = Shared.GetSnapshot(snapshot, payload)
    return resolved.characterWindow or snapshot and snapshot.characterWindow or {}
end

function Shared.GetIdentity(snapshot, payload)
    local resolved = Shared.GetSnapshot(snapshot, payload)
    return resolved.identity or {}
end

function Shared.GetEquipment(snapshot, payload)
    local resolved = Shared.GetSnapshot(snapshot, payload)
    return payload and payload.equipment or resolved.equipmentSummary or {}
end

function Shared.GetCarry(snapshot, payload)
    local resolved = Shared.GetSnapshot(snapshot, payload)
    return payload and payload.inventory and payload.inventory.summary or resolved.inventorySummary or {}
end

function Shared.GetLiveCharacter(npcId)
    local key = npcId and tostring(npcId) or nil
    local sync = PNC.ClientPresenceSync
    local character = key and sync and sync.BodyByID and sync.BodyByID[key] or nil
    local function isUsable(candidate)
        if not candidate then return false end
        if not candidate.isDead then return true end
        local ok, dead = pcall(candidate.isDead, candidate)
        return ok and dead ~= true
    end
    if isUsable(character) then return character end
    if PNC.Registry and PNC.Registry.GetLiveZombie then
        character = PNC.Registry.GetLiveZombie(key)
        if isUsable(character) then return character end
    end
    return nil
end

local ClientPortraitSpec = require "PNC/UI/PNC_ClientPortraitSpec"

function Shared.BuildPortraitSpec(npcId, snapshot, payload)
    local resolved = Shared.GetSnapshot(snapshot, payload)
    local id = npcId or resolved.id
    local built = ClientPortraitSpec.Build(id, {
        id = id,
        snapshot = resolved,
        payload = payload,
        faceOnly = false,
        includeCurrentClothing = true,
        clothingMode = "current",
    })
    if built then return built end
    return {
        id = id,
        identitySeed = resolved.identitySeed or 1,
        preferDescriptor = true,
        faceOnly = false,
        includeCurrentClothing = true,
        clothingMode = "current",
        outfit = resolved.appearance and resolved.appearance.outfit or nil,
        appearance = resolved.appearance or {},
        equipment = Shared.GetEquipment(snapshot, payload),
    }
end
end
require "PNC/UI/CharacterWindow/PNC_CharacterWindow_Shared_Clothing"
do -- [folded from PNC_CharacterWindow_Shared_Render]
PNC = PNC or {}
PNC.CharacterWindowShared = PNC.CharacterWindowShared or {}

local Shared = PNC.CharacterWindowShared

local Internal = Shared.Internal
local round = Internal.round
local bodyTextureCache = Internal.bodyTextureCache

local function bodyTexture(path)
    local key = tostring(path)
    if bodyTextureCache[key] == nil then
        bodyTextureCache[key] = getTexture(path)
    end
    return bodyTextureCache[key]
end

function Shared.ProtectionColor(value)
    local ratio = Shared.Clamp((tonumber(value) or 0) / 100, 0, 1)
    return 0.9 - ratio * 0.62, 0.12 + ratio * 0.72, 0.1
end

function Shared.TemperatureColor(value)
    local ratio = Shared.Clamp(tonumber(value) or 0, 0, 1)
    if ratio < 0.5 then return 0.08, 0.35 + ratio, 1 - ratio * 0.7 end
    return 0.2 + ratio * 0.8, 1 - (ratio - 0.5) * 1.6, 0.12
end

function Shared.DrawBodyMap(view, isFemale, x, y, width, height, values, colorForValue)
    local sex = isFemale and "female" or "male"
    local base = bodyTexture("media/ui/BodyParts/" .. sex .. "_base_white")
    local outline = bodyTexture("media/ui/BodyParts/bps_" .. sex .. "_outlines")
    local originalWidth = base and (base.getWidthOrig and base:getWidthOrig() or base:getWidth()) or 123
    local originalHeight = base and (base.getHeightOrig and base:getHeightOrig() or base:getHeight()) or 302
    local scale = math.min(width / math.max(1, originalWidth), height / math.max(1, originalHeight))
    local drawWidth = originalWidth * scale
    local drawHeight = originalHeight * scale
    local drawX = x + (width - drawWidth) / 2
    local bounds = { x = drawX, y = y, width = drawWidth, height = drawHeight, scale = scale, parts = {} }
    if base then view:drawTextureScaled(base, drawX, y, drawWidth, drawHeight, 0.25, 1, 1, 1) end
    for _, definition in ipairs(Shared.BodyParts) do
        local entry = values and values[definition.id] or nil
        local value = type(entry) == "table" and entry.value or entry
        local texture = bodyTexture("media/ui/BodyParts/bps_" .. sex .. "_" .. definition.texture)
        if texture then
            local offsetX = texture.getOffsetX and texture:getOffsetX() or 0
            local offsetY = texture.getOffsetY and texture:getOffsetY() or 0
            local textureWidth = texture.getWidth and texture:getWidth() or 0
            local textureHeight = texture.getHeight and texture:getHeight() or 0
            local nodeX = tonumber(definition.nodeX) or 0
            local nodeY = tonumber(definition.nodeY) or 0
            if isFemale and definition.femaleNodeX then nodeX = definition.femaleNodeX end
            if not isFemale and definition.maleNodeX then nodeX = definition.maleNodeX end
            bounds.parts[definition.id] = {
                x = drawX + (offsetX + textureWidth / 2 + nodeX) * scale,
                y = y + (offsetY + textureHeight / 2 + nodeY) * scale,
            }
        end
        if value ~= nil then
            local r, g, b = 1, 1, 1
            if colorForValue then r, g, b = colorForValue(value) end
            if texture then
                local offsetX = texture.getOffsetX and texture:getOffsetX() or 0
                local offsetY = texture.getOffsetY and texture:getOffsetY() or 0
                local textureWidth = texture.getWidth and texture:getWidth() or 0
                local textureHeight = texture.getHeight and texture:getHeight() or 0
                view:drawTextureScaled(texture, drawX + offsetX * scale, y + offsetY * scale,
                    textureWidth * scale, textureHeight * scale, 0.8, r, g, b)
            end
        end
    end
    if outline then view:drawTextureScaled(outline, drawX, y, drawWidth, drawHeight, 1, 1, 1, 1) end
    return bounds
end
function Shared.DrawSection(panel, title, x, y, width)
    panel:drawText(tostring(title), x, y, 1, 1, 1, 1, UIFont.Medium)
    local lineY = y + (getTextManager and getTextManager():getFontHeight(UIFont.Medium) or 18) + 2
    panel:drawRect(x, lineY, width, 1, 0.6, 0.4, 0.4, 0.4)
    return lineY + 8
end

function Shared.DrawLabelValue(panel, label, value, x, y, labelWidth, valueAlpha)
    panel:drawTextRight(tostring(label), x + labelWidth, y, 1, 1, 1, 1, UIFont.Small)
    panel:drawText(tostring(value), x + labelWidth + 10, y, 1, 1, 1, valueAlpha or 0.62, UIFont.Small)
    return y + (getTextManager and getTextManager():getFontHeight(UIFont.Small) or 14) + 6
end

function Shared.DrawBar(panel, label, value, maximum, x, y, width, color)
    local fontHeight = getTextManager and getTextManager():getFontHeight(UIFont.Small) or 14
    local ratio = Shared.Clamp((tonumber(value) or 0) / math.max(0.0001, tonumber(maximum) or 1), 0, 1)
    color = color or { r = 0.72, g = 0.72, b = 0.72 }
    panel:drawText(tostring(label), x, y, 1, 1, 1, 1, UIFont.Small)
    panel:drawTextRight(tostring(round(value, 1)) .. "/" .. tostring(round(maximum, 1)), x + width, y, 0.8, 0.8, 0.8, 1, UIFont.Small)
    y = y + fontHeight + 3
    panel:drawRect(x, y, width, 10, 0.85, 0.08, 0.08, 0.08)
    panel:drawRect(x + 1, y + 1, math.max(0, (width - 2) * ratio), 8, 0.9, color.r, color.g, color.b)
    panel:drawRectBorder(x, y, width, 10, 0.85, 0.45, 0.45, 0.45)
    return y + 18
end
end
return Shared
