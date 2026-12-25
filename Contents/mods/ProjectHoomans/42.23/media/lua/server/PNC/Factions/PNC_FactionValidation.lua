-- Stable faction invariant validation entry point.

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local PC_Util = require "PsychopatzCore/Collections/PC_Util"

PNC = PNC or {}
PNC.FactionValidation = PNC.FactionValidation or {}

require "PNC/Factions/FactionValidation/PNC_FactionValidation_Context"
require "PNC/Factions/FactionValidation/PNC_FactionValidation_Relations"
require "PNC/Factions/FactionValidation/PNC_FactionValidation_Factions"
require "PNC/Factions/FactionValidation/PNC_FactionValidation_Registry"
-- [folded from PNC_FactionValidation_Repair.lua]
-- Authoritative faction secondary-index reconstruction.
PNC = PNC or {}
PNC.FactionValidation = PNC.FactionValidation or {}
local Validation = PNC.FactionValidation
local Factions = PNC.Factions
local Types = PNC.FactionTypes

local function compareStringAsc(a, b) if type(a) == "number" and type(b) == "number" then return a < b end return tostring(a) < tostring(b) end

function Validation.RepairSecondaryIndexes()
    if PNC.Core and PNC.Core.IsAuthority
        and PNC.Core.IsAuthority() ~= true
    then
        return false, "not_authority"
    end
    Factions.EnsureLoaded()
    local registry = Factions.Registry
    local byArchetype = {}
    local byPlayerKey = {}
    local memberIDs = {}
    local factionIDs = {}
    local changed = false
    for factionID, _ in pairs(registry.byID or {}) do
        factionIDs[#factionIDs + 1] = factionID
        memberIDs[factionID] = {}
    end
    PC_Util.sort(factionIDs, compareStringAsc)
    for _, factionID in ipairs(factionIDs) do
        local faction = registry.byID[factionID]
        byArchetype[faction.archetypeID] =
            byArchetype[faction.archetypeID] or {}
        byArchetype[faction.archetypeID][factionID] = true
        for playerKey, enabled in pairs(
            faction.playerMemberKeys or {}
        ) do
            if enabled == true and not byPlayerKey[playerKey] then
                byPlayerKey[playerKey] = factionID
            end
        end
    end
    for npcID, record in pairs(PNC.Registry.Data or {}) do
        local factionID = record.affiliation
            and record.affiliation.factionID or nil
        local faction = factionID and registry.byID[factionID]
        if faction and faction.status == "active" then
            memberIDs[factionID][npcID] = true
        end
    end
    for _, factionID in ipairs(factionIDs) do
        local faction = registry.byID[factionID]
        if not Types.AreEqual(
            faction.memberIDs,
            memberIDs[factionID]
        ) then
            faction.memberIDs = memberIDs[factionID]
            faction.revision =
                (tonumber(faction.revision) or 0) + 1
            changed = true
        end
    end
    if not Types.AreEqual(registry.byArchetype, byArchetype) then
        registry.byArchetype = byArchetype
        changed = true
    end
    if not Types.AreEqual(registry.byPlayerKey, byPlayerKey) then
        registry.byPlayerKey = byPlayerKey
        changed = true
    end
    if not changed then return false, "unchanged" end
    registry.revision = (tonumber(registry.revision) or 0) + 1
    return true, "secondary_indexes_repaired"
end
require "PNC/Factions/FactionValidation/PNC_FactionValidation_Scenarios"

return PNC.FactionValidation
