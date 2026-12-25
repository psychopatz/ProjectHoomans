-- Stable abstract-group manager entry point.

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.AbstractGroups = PNC.AbstractGroups or {}

require "PNC/Director/AbstractGroupManager/PNC_AbstractGroupManager_Core"
-- [folded from PNC_AbstractGroupManager_MobileImport.lua]
PNC = PNC or {}
PNC.AbstractGroups = PNC.AbstractGroups or {}
PNC.AbstractGroupManagerInternal =
    PNC.AbstractGroupManagerInternal or {}

local Groups = PNC.AbstractGroups
local H = PNC.AbstractGroupManagerInternal
local Store = PNC.HoomansWorldView
local Types = PNC.AbstractWorldTypes
local Config = PNC.DirectorConfig
local Locations = PNC.AbstractLocations
local Core = PNC.Core
local Const = PNC.Const
local FactionConstants = PNC.FactionConstants or {}
local MOBILE_TRAVELING = FactionConstants
    .MOBILE_ACTIVITY_TRAVELING_TO_SETTLEMENT
    or "traveling_to_settlement"

function Groups.ImportMobileFaction(factionOrID, options)
    if not H.Authority() then return nil, "not_authority" end
    options = type(options) == "table" and options or {}
    local faction = type(factionOrID) == "table" and factionOrID
        or PNC.Factions and PNC.Factions.Get(factionOrID) or nil
    if not faction or not PNC.Factions.IsMobileGroup(faction) then
        return nil, "not_mobile_group"
    end
    local commercial = PNC.FactionArchetypes
        and PNC.FactionArchetypes.HasCapability
        and PNC.FactionArchetypes.HasCapability(
            faction.archetypeID, "commercial") == true
    local location, reason = Locations.RegisterSite(faction.mobile.site, {
        tags = { SHELTER = true,
            SAFE = faction.archetypeID == "refugee",
            COMMERCIAL = commercial },
    })
    if not location then return nil, reason end
    local existing = Groups.FindByFactionID(faction.id)
    if existing then
        local at = Store.WorldAgeHours()
        local traveling = faction.mobile.activity
            == MOBILE_TRAVELING
        local ambient = not traveling
            and faction.mobile.controlMode == "ambient"
        local objective = faction.mobile.ambient
            and not traveling
            and faction.mobile.ambient.objective or nil
        if existing.mobileAmbient ~= ambient
            or existing.ambientObjective ~= objective
        then
            existing.mobileAmbient = ambient
            existing.ambientObjective = objective
            H.Touch(existing, "mobile_ambient_import")
        end
        local _, reconcileReason = Groups.ReconcileMembers(existing, faction)
        if reconcileReason == "dissolved_empty" then
            return nil, "empty_mobile_faction"
        end
        -- Relocation updates the faction site and member records first. Keep
        -- the abstract group anchor in sync as well, otherwise discovery can
        -- continue pointing at the previous site after a mobile move.
        local live = Groups.HasLiveMembers
            and Groups.HasLiveMembers(existing) or false
        if not live and existing.state ~= "TRAVELING"
            and existing.location
            and existing.location.id ~= location.id
        then
            Locations.Depart(existing, at)
            existing.location = Locations.Ref(location)
            Locations.Arrive(existing, at, 0)
            if Groups.SynchronizeMembersAtLocation then
                Groups.SynchronizeMembersAtLocation(existing)
            end
            H.Touch(existing, "mobile_site_import")
        end
        return existing, "existing"
    end
    local ids = H.MemberIDs(faction)
    if #ids == 0 then
        return nil, "empty_mobile_faction"
    end
    if faction.archetypeID == "looter" then
        faction.tags = type(faction.tags) == "table" and faction.tags or {}
        if faction.tags.noToll ~= true then
            faction.tags.mobileToll = true
        end
    end
    local group, createReason = Groups.Create({
        id = options.groupID
            or ("agroup_" .. tostring(faction.id)),
        factionId = faction.id,
        homeCommunityId = nil,
        groupType = H.GroupTypeForFaction(faction),
        memberIds = ids,
        leaderId = faction.leaderNPCID,
        -- Advanced trade/migration execution is deferred. Existing mobile
        -- factions begin with the supported foundational SCAVENGE mission.
        mission = "SCAVENGE",
        state = "IDLE",
        location = Locations.Ref(location),
        resources = { food = 50, water = 50,
            ammo = faction.archetypeID == "looter" and 50 or 15,
            medical = 10, materials = 0 },
        combatProfileDirty = true,
        combatProfileReason = "mobile_faction_import",
        mobileAmbient = faction.mobile.activity ~= MOBILE_TRAVELING
            and faction.mobile.controlMode == "ambient",
        ambientObjective = faction.mobile.ambient
            and faction.mobile.activity ~= MOBILE_TRAVELING
            and faction.mobile.ambient.objective or nil,
        diagnostics = { memberSignature = H.MemberSignature(ids) },
    })
    if group then Groups.RefreshLOD(group, Store.WorldAgeHours()) end
    return group, createReason
end
require "PNC/Director/AbstractGroupManager/PNC_AbstractGroupManager_Membership"
require "PNC/Director/AbstractGroupManager/PNC_AbstractGroupManager_ThreatAndLOD"
require "PNC/Director/AbstractGroupManager/PNC_AbstractGroupManager_State"

return PNC.AbstractGroups
