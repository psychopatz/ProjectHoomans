-- Stable entry point for equipment loadout, slot, and visual-state contracts.

PNC = PNC or {}
PNC.Equipment = PNC.Equipment or {}
PNC.Equipment.Internal = PNC.Equipment.Internal or {}

require "PNC/Core/Equipment/PNC_Equipment_Slots/Locations"
require "PNC/Core/Equipment/PNC_Equipment_Slots/VisualNormalization"
-- [folded from SlotMetadata.lua]
PNC = PNC or {}
PNC.Equipment = PNC.Equipment or {}
PNC.Equipment.Internal = PNC.Equipment.Internal or {}

local Equipment = PNC.Equipment
local Internal = Equipment.Internal

function Internal.GetBodyLocationPriority()
    local i
    if Internal.BodyLocationPriority then
        return Internal.BodyLocationPriority
    end
    Internal.BodyLocationPriority = {}
    for i = 1, #Internal.BodyLocationsOrdered do
        Internal.BodyLocationPriority[Internal.BodyLocationsOrdered[i]] = i
    end
    return Internal.BodyLocationPriority
end

function Internal.GetAttachmentLocationToType()
    local map
    local _
    local def
    local attachmentType
    local location
    if Internal.AttachmentLocationToType then
        return Internal.AttachmentLocationToType
    end
    map = {}
    if ISHotbarAttachDefinition then
        for _, def in pairs(ISHotbarAttachDefinition) do
            if type(def) == "table" and def.attachments then
                for attachmentType, location in pairs(def.attachments) do
                    if attachmentType and location and not map[location] then
                        map[location] = def.type
                    end
                end
            end
        end
    end
    Internal.AttachmentLocationToType = map
    return Internal.AttachmentLocationToType
end
PNC = PNC or {}
PNC.Equipment = PNC.Equipment or {}
PNC.Equipment.Internal = PNC.Equipment.Internal or {}

local Equipment = PNC.Equipment
local Internal = Equipment.Internal
require "PNC/Core/Equipment/PNC_Equipment_Slots/LoadoutState"
require "PNC/Core/Equipment/PNC_Equipment_Slots/AttachmentResolution"
require "PNC/Core/Equipment/PNC_Equipment_Slots/Ordering"
require "PNC/Core/Equipment/PNC_Equipment_Slots/VisualCapture"
require "PNC/Core/Equipment/PNC_Equipment_Slots/VisualSummaries"
require "PNC/Core/Equipment/PNC_Equipment_Slots/CharacterCapture"
