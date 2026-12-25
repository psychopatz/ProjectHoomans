local PC_RuntimeRole = require "PsychopatzCore/Runtime/PC_RuntimeRole"
PNC = PNC or {}
PNC.Visuals = PNC.Visuals or {}

local Visuals = PNC.Visuals
local Stubble = require "PNC/Core/Visuals/PNC_Visuals_Stubble"

local function applyIdentityVoice(zombie, record, appearance)
    local identity = record and record.identity or nil
    local survivor = identity and identity.survivor or nil
    local descriptor = zombie and zombie.getDescriptor
        and zombie:getDescriptor() or nil
    if not descriptor then return end
    if not survivor then survivor = {} end
    if appearance and survivor.voicePrefix == nil then
        survivor = {
            voice = appearance.voice,
            voicePrefix = appearance.voicePrefix or appearance.voice,
            voiceType = appearance.voiceType,
            voicePitch = appearance.voicePitch,
        }
    end
    if survivor.voicePrefix and descriptor.setVoicePrefix then
        descriptor:setVoicePrefix(survivor.voicePrefix)
    elseif survivor.voice and descriptor.setVoicePrefix then
        descriptor:setVoicePrefix(survivor.voice)
    end
    if survivor.voiceType ~= nil and descriptor.setVoiceType then
        descriptor:setVoiceType(
            math.max(0, math.min(3, math.floor(
                tonumber(survivor.voiceType) or 0))))
    end
    if survivor.voicePitch ~= nil and descriptor.setVoicePitch then
        descriptor:setVoicePitch(
            math.max(-100, math.min(100, tonumber(survivor.voicePitch) or 0)))
    end
end
local Identity = PNC.Identity
local Core = PNC.Core

local function isReplicaRuntime()
    if Core and Core.IsAuthority then
        return Core.IsAuthority() ~= true
    end
    return PC_RuntimeRole.IsPureClient()
end

local function makeImmutableColor(color)
    if not color or not ImmutableColor then
        return nil
    end
    return ImmutableColor.new(
        tonumber(color.r) or 0.2,
        tonumber(color.g) or 0.1,
        tonumber(color.b) or 0.1
    )
end

local function clearBodySoiledState(humanVisual)
    local maxIndex
    local i
    local part
    if not humanVisual then
        return
    end
    if humanVisual.removeDirt then
        humanVisual:removeDirt()
    end
    if humanVisual.removeBlood then
        humanVisual:removeBlood()
    end
    if not BloodBodyPartType or not BloodBodyPartType.MAX or not BloodBodyPartType.FromIndex then
        return
    end
    maxIndex = BloodBodyPartType.MAX:index()
    for i = 0, maxIndex - 1 do
        part = BloodBodyPartType.FromIndex(i)
        humanVisual:setBlood(part, 0)
        humanVisual:setDirt(part, 0)
    end
end

function Visuals.ClearBodySoiledState(zombie)
    local humanVisual = zombie and zombie.getHumanVisual and zombie:getHumanVisual() or nil
    clearBodySoiledState(humanVisual)
end

-- HumanVisual skips body hair for IsoZombie. The native human texture
-- variants let the actor use the same authored look as the portrait.
function Visuals.ResolveSkinTexture(appearance, isFemale)
    local texture = appearance.skinTexture
    if isFemale or type(appearance.chestHair) ~= "boolean" then return texture end
    local tone = string.match(tostring(texture or "MaleBody01"), "^(MaleBody0[1-5])a?$")
    return tone and (tone .. (appearance.chestHair and "a" or "")) or texture
end

function Visuals.MaintainHumanAppearance(zombie, appearance, isFemale, refreshModel)
    local humanVisual
    local immutableColor
    if not zombie or not appearance then
        return false
    end
    if zombie.setFemaleEtc
        and (
            not zombie.isFemale
            or zombie:isFemale() ~= (isFemale == true)
        )
    then
        zombie:setFemaleEtc(isFemale == true)
    end
    if zombie.setNoTeeth then
        zombie:setNoTeeth(true)
    end
    humanVisual = zombie.getHumanVisual and zombie:getHumanVisual() or nil
    clearBodySoiledState(humanVisual)
    if humanVisual then
        Stubble.Apply(humanVisual, appearance, isFemale == true)
        local skinTexture = Visuals.ResolveSkinTexture(appearance, isFemale == true)
        if skinTexture and humanVisual.setSkinTextureName then
            humanVisual:setSkinTextureName(skinTexture)
        end
        if appearance.hairModel and humanVisual.setHairModel then
            humanVisual:setHairModel(appearance.hairModel)
        end
        if appearance.beardModel and humanVisual.setBeardModel then
            humanVisual:setBeardModel(appearance.beardModel)
        end
        immutableColor = makeImmutableColor(appearance.skinColor)
        if immutableColor and humanVisual.setSkinColor then
            humanVisual:setSkinColor(immutableColor)
        end
        immutableColor = makeImmutableColor(appearance.hairColor)
        if immutableColor and humanVisual.setHairColor then
            humanVisual:setHairColor(immutableColor)
        end
        if immutableColor and humanVisual.setBeardColor then
            humanVisual:setBeardColor(immutableColor)
        end
    end
    if refreshModel == true then
        Visuals.RefreshModel(zombie)
    end
    return true
end

function Visuals.ClearAttachedItems(zombie)
    local attachedItems
    local i
    local entry
    local item
    if not zombie or not zombie.getAttachedItems then
        return
    end
    attachedItems = zombie:getAttachedItems()
    if not attachedItems or not attachedItems.size then
        return
    end
    for i = attachedItems:size() - 1, 0, -1 do
        entry = attachedItems:get(i)
        item = entry and entry.getItem and entry:getItem() or nil
        if item and zombie.removeAttachedItem then
            zombie:removeAttachedItem(item)
        end
    end
end

function Visuals.RefreshModel(zombie)
    if not zombie then
        return
    end
    if zombie.resetModelNextFrame then
        zombie:resetModelNextFrame()
    end
    if zombie.resetModel then
        zombie:resetModel()
    end
end

local function safeSetWornItem(zombie, item)
    local bodyLocation
    if not zombie or not item or not zombie.setWornItem then
        return false
    end
    bodyLocation = item.getBodyLocation and item:getBodyLocation() or nil
    if not bodyLocation then
        return false
    end
    if Core and Core.ProtectClothingFromFall then
        Core.ProtectClothingFromFall(item)
    end
    zombie:setWornItem(bodyLocation, item)
    return true
end

function Visuals.AddClothingVisual(zombie, fullType, visualState)
    local itemVisuals
    local itemVisual
    if not zombie or not fullType or not ItemVisual then
        return false, "visual_api_unavailable"
    end
    itemVisuals = zombie.getItemVisuals and zombie:getItemVisuals() or nil
    if not itemVisuals or not itemVisuals.add then
        return false, "missing_item_visuals"
    end
    itemVisual = ItemVisual.new()
    if itemVisual.setItemType then
        itemVisual:setItemType(fullType)
    end
    if itemVisual.setClothingItemName then
        itemVisual:setClothingItemName(fullType)
    end
    if visualState then
        if visualState.hue ~= nil and itemVisual.setHue then itemVisual:setHue(visualState.hue) end
        if visualState.baseTexture ~= nil
            and itemVisual.setBaseTexture
        then
            itemVisual:setBaseTexture(
                tonumber(visualState.baseTexture) or -1
            )
        end
        if visualState.textureChoice ~= nil
            and itemVisual.setTextureChoice
        then
            itemVisual:setTextureChoice(
                tonumber(visualState.textureChoice) or -1
            )
        end
        if visualState.decal ~= nil
            and itemVisual.setDecal
        then
            itemVisual:setDecal(tostring(visualState.decal))
        end
        if visualState.tint
            and ImmutableColor
            and itemVisual.setTint
        then
            itemVisual:setTint(ImmutableColor.new(
                tonumber(visualState.tint.r) or 1,
                tonumber(visualState.tint.g) or 1,
                tonumber(visualState.tint.b) or 1,
                1
            ))
        end
    end
    itemVisuals:add(itemVisual)
    return true, "visual_added"
end

local function applyBaseOutfitItems(zombie, appearance)
    local equipment = PNC.Equipment
    local items
    local specs
    local count
    local i
    local spec
    local fullType
    local visualState
    local item
    local reason
    if not zombie or not appearance then
        return
    end
    items = appearance.outfitItems or {}
    specs = appearance.outfitItemSpecs or {}
    if type(items) ~= "table" or type(specs) ~= "table"
        or not equipment or not equipment.CreateItem
    then
        return
    end
    count = math.max(#items, #specs)
    for i = 1, count do
        spec = type(specs[i]) == "table" and specs[i] or nil
        fullType = spec and spec.type or items[i]
        if fullType then
            visualState = equipment.VisualStateFromItemState
                and equipment.VisualStateFromItemState(
                    spec and spec.itemState or nil,
                    fullType
                ) or nil
        end
        if fullType and not Visuals.AddClothingVisual(
            zombie, fullType, visualState)
        then
            item, reason = equipment.CreateItem(fullType)
            if item then
                if visualState and equipment.ApplyItemVisualState
                then
                    equipment.ApplyItemVisualState(item, visualState)
                end
                safeSetWornItem(zombie, item)
            elseif reason and reason ~= "invalid_full_type" then
                PNC.Core.LogWarn("PNC visuals could not create outfit item "
                    .. tostring(fullType) .. ": " .. tostring(reason))
            end
        end
    end
end

function Visuals.ApplyResolvedAppearance(zombie, appearance, isFemale, record)
    local humanVisual
    local itemVisuals
    local wornItems

    if not zombie or not appearance then
        return
    end

    if zombie.setFemaleEtc then
        zombie:setFemaleEtc(isFemale == true)
    end
    applyIdentityVoice(zombie, record, appearance)

    humanVisual = zombie.getHumanVisual and zombie:getHumanVisual() or nil
    itemVisuals = zombie.getItemVisuals and zombie:getItemVisuals() or nil
    wornItems = zombie.getWornItems and zombie:getWornItems() or nil

    if itemVisuals and itemVisuals.clear then
        itemVisuals:clear()
    end
    if wornItems and wornItems.clear then
        wornItems:clear()
    end

    Visuals.ClearAttachedItems(zombie)
    clearBodySoiledState(humanVisual)

    if appearance.outfit and zombie.dressInNamedOutfit then
        zombie:dressInNamedOutfit(appearance.outfit)
    end
    applyBaseOutfitItems(zombie, appearance)

    Visuals.MaintainHumanAppearance(zombie, appearance, isFemale, true)
end

-- Multiplayer bodies keep their worn inventory and ItemVisuals under server
-- ownership.  The client may repair human-only fields, but must never clear or
-- rebuild clothing: native zombie/equipment packets apply those collections.
function Visuals.ApplyReplicaAppearance(zombie, appearance, isFemale, record)
    local humanVisual
    if not zombie or not appearance then
        return false, "missing_body_or_appearance"
    end
    humanVisual = zombie.getHumanVisual and zombie:getHumanVisual() or nil
    applyIdentityVoice(zombie, record, appearance)
    clearBodySoiledState(humanVisual)
    Visuals.MaintainHumanAppearance(
        zombie,
        appearance,
        isFemale,
        true
    )
    return true, "replica_appearance"
end

require "PNC/Core/Visuals/PNC_Visuals_ReplicaIntegrity"

function Visuals.HasClothingVisuals(zombie)
    local itemVisuals
    if not zombie or not zombie.getItemVisuals then
        return false
    end
    itemVisuals = zombie:getItemVisuals()
    return itemVisuals
        and itemVisuals.size
        and itemVisuals:size() > 0
        or false
end

function Visuals.ApplyHumanVisuals(zombie, record)
    local appearance
    if not zombie or not record then
        return
    end
    appearance = Identity.RollAppearance(record)
    if isReplicaRuntime() then
        Visuals.ApplyReplicaAppearance(
            zombie,
            appearance,
            record.isFemale == true,
            record
        )
    else
        Visuals.ApplyResolvedAppearance(
            zombie,
            appearance,
            record.isFemale == true,
            record
        )
    end
end
