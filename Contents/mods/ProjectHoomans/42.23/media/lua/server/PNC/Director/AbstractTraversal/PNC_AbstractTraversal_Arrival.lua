if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end

local Traversal = PNC.AbstractTraversal
local H = Traversal.Internal
local Store = PNC.HoomansWorldView
local Groups = PNC.AbstractGroups
local Locations = PNC.AbstractLocations
local Encounters = PNC.AbstractEncounters
local Actions = PNC.AbstractActions
local ResourceNeeds = PNC.AbstractResourceNeeds
local Config = PNC.DirectorConfig
local CoreGroupTravel = require
    "PNC/Core/Director/PNC_CoreGroupTraversalBridge"
local TravelConditions = require
    "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldTravelConditions"
local ScavengeLedger = require
    "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldScavengeLedger"
local GroupJourney = require
    "PsychopatzCore/World/SurvivorWorld/Traversal/PsychopatzSurvivorWorldGroupJourney"
local RoutePlanner = require
    "PsychopatzCore/World/SurvivorWorld/Traversal/PsychopatzSurvivorWorldRoutePlanner"
local CorridorGraph = require
    "PsychopatzCore/World/SurvivorWorld/Traversal/PsychopatzSurvivorWorldCorridorGraph"
local WorldEvents = require
    "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldEvents"
local SettlementOps = require
    "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldSettlementOps"
local RosterPool = require
    "PsychopatzCore/World/SurvivorWorld/PsychopatzRosterPool"
local ScopedWorldEvents = require
    "PsychopatzCore/WorldEvents/PsychopatzScopedWorldEvents"

local function accumulateCarriedYield(group, yieldTable)
    if type(group) ~= "table" or type(yieldTable) ~= "table" then return 0 end
    group.carriedYield = type(group.carriedYield) == "table" and group.carriedYield or {}
    local added = 0
    for i = 1, #RosterPool.RESOURCE_KEYS do
        local key = RosterPool.RESOURCE_KEYS[i]
        local amt = math.max(0, tonumber(yieldTable[key]) or 0)
        if amt > 0 then
            group.carriedYield[key] = (tonumber(group.carriedYield[key]) or 0) + amt
            added = added + amt
        end
    end
    group.carriedSupplies = (tonumber(group.carriedSupplies) or 0) + added
    return added
end


function Traversal.Arrive(groupOrID, at)
    local group = type(groupOrID) == "table" and groupOrID
        or Groups.Get(groupOrID)
    at = tonumber(at) or Store.WorldAgeHours()
    if not group or not group.targetLocation then return false, "no_target" end
    local faction = group.factionId and PNC.Factions
        and PNC.Factions.Get(group.factionId) or nil
    local mobile = faction and PNC.Factions.IsMobileGroup
        and PNC.Factions.IsMobileGroup(faction)
        and faction.mobile or nil
    local settlementTraveling = mobile
        and mobile.activity
            == PNC.FactionConstants.MOBILE_ACTIVITY_TRAVELING_TO_SETTLEMENT
    local settlementTravel = mobile and mobile.travel
        and PNC.Core and PNC.Core.DeepCopy
        and PNC.Core.DeepCopy(mobile.travel) or nil
    local target = Locations.Get(group.targetLocation.id)
    if not target and type(group.targetLocation) == "table"
        and string.lower(tostring(group.targetLocation.type or "")) == "rendezvous"
        and tonumber(group.targetLocation.x) ~= nil
        and tonumber(group.targetLocation.y) ~= nil
    then
        target = group.targetLocation
    end
    if not target then
        if group.journey then
            CoreGroupTravel.Cancel(group, "target_missing")
        end
        group.targetLocation = nil
        Groups.SetState(group, "IDLE", at, at)
        -- Resilient reroute: if migrating away from threat, pick a replacement
        -- far waypoint once instead of stranding the group IDLE.
        if group.mission == "FLEE_MIGRATE" and group._rerouteAttempted ~= true
            and type(Traversal.BeginFarMigration) == "function"
        then
            group._rerouteAttempted = true
            local rerouted = Traversal.BeginFarMigration(group, {}, at)
            if rerouted then return true, "target_missing_rerouted" end
        end
        group._rerouteAttempted = nil
        if settlementTraveling and PNC.Factions.SetMobileGroup then
            local failedMobile = PNC.Core and PNC.Core.DeepCopy
                and PNC.Core.DeepCopy(faction.mobile) or faction.mobile
            failedMobile.activity =
                PNC.FactionConstants.MOBILE_ACTIVITY_STREET_ROAMING
            failedMobile.travel = nil
            failedMobile.ambient = nil
            PNC.Factions.SetMobileGroup(
                faction.id,
                failedMobile,
                "mobile_settlement_target_missing"
            )
        elseif settlementTraveling and PNC.Factions.UpdateMobileGroup then
            PNC.Factions.UpdateMobileGroup(faction.id, {
                activity = PNC.FactionConstants.MOBILE_ACTIVITY_STREET_ROAMING,
            }, "mobile_settlement_target_missing")
        end
        return false, "target_missing"
    end
    local completedJourney, completeReason =
        CoreGroupTravel.Complete(group, target, at)
    if not completedJourney then
        return false, completeReason or "group_journey_complete_failed"
    end
    group.location = Locations.Ref(target)
    group.targetLocation = nil
    group._lastPitStopIndex = nil
    group.visited[target.id] = true
    if ScavengeLedger and type(ScavengeLedger.RecordScavenge) == "function"
        and (group.mission == "SCAVENGE" or target.type == "BUILDING" or target.type == "SCAVENGE_POI")
    then
        ScavengeLedger.RecordScavenge(target.x, target.y, 0.50, at)
        if group.homeCommunityId or group.groupType == "SCAVENGER" then
            local agg = ScopedWorldEvents and type(ScopedWorldEvents.AggregateEffects) == "function"
                and ScopedWorldEvents.AggregateEffects({ factionID = group.factionId }, at) or nil
            local scavYield = RosterPool.ComputeRunYield(group.memberIds, 18, agg and agg.effects or nil)
            accumulateCarriedYield(group, scavYield)
        end
    end
    if group.homeCommunityId
        and (type(group.carriedYield) == "table" or (tonumber(group.carriedSupplies) or 0) > 0)
        and (target.type == "SETTLEMENT" or target.communityId == group.homeCommunityId)
        and PNC.CommunitySustainabilityService
        and type(PNC.CommunitySustainabilityService.DepositScavengerSupplies) == "function"
    then
        PNC.CommunitySustainabilityService.DepositScavengerSupplies(group, at)
    elseif (target.type == "SETTLEMENT" or target.communityId)
        and PNC.SettlementInteractionService
        and type(PNC.SettlementInteractionService.OnGroupArriveAtSettlement) == "function"
    then
        PNC.SettlementInteractionService.OnGroupArriveAtSettlement(group, target, at)
    end
    Groups.SetState(group, "ARRIVED", at, at)
    Groups.SynchronizeMembersAtLocation(group)
    if mobile and PNC.Factions.UpdateMobileGroup
    then
        local mobilePatch = {
            lastMovedAt = at,
            nextMoveAt = at + (tonumber(faction.mobile.relocationHours) or 1),
            relocationCount = (tonumber(faction.mobile.relocationCount) or 0) + 1,
        }
        if target.sourceSite then mobilePatch.site = target.sourceSite end
        if settlementTraveling then
            -- Settlement travel is a one-shot activity. Leaving this flag set
            -- after the abstract group arrives makes every later traversal
            -- tick return mobile_settlement_arrival_pending forever.
            mobilePatch.activity =
                PNC.FactionConstants.MOBILE_ACTIVITY_STREET_ROAMING
            mobilePatch.travel = nil
            mobilePatch.ambient = nil
        end
        if settlementTraveling and PNC.Factions.SetMobileGroup
        then
            local settledMobile = PNC.Core and PNC.Core.DeepCopy
                and PNC.Core.DeepCopy(faction.mobile) or faction.mobile
            for key, value in pairs(mobilePatch) do
                settledMobile[key] = value
            end
            settledMobile.travel = nil
            settledMobile.ambient = nil
            PNC.Factions.SetMobileGroup(
                faction.id,
                settledMobile,
                "abstract_group_arrival"
            )
        else
            PNC.Factions.UpdateMobileGroup(
                faction.id, mobilePatch, "abstract_group_arrival")
        end
    end
    Locations.Arrive(group, at, 0)
    local reports = Encounters.DetectAt(target, group, at)
    if settlementTravel
        and PNC.MobileSettlementVisitService
        and PNC.MobileSettlementVisitService.OnSettlementArrival
    then
        PNC.MobileSettlementVisitService.OnSettlementArrival(
            faction,
            target,
            settlementTravel,
            at,
            group,
            reports
        )
    end
    Store.Emit("GROUP_ARRIVED", { groupId = group.id,
        locationId = target.id, encounters = #reports })
    if string.lower(tostring(target and target.type or "")) == "rendezvous" then
        local rv = PsychopatzCore and PsychopatzCore.ActorRendezvous or nil
        local leaderRef = group.leaderActorID
            or (type(group.memberIds) == "table" and group.memberIds[1])
            or group.id
        if rv and type(rv.MarkArrived) == "function" then
            pcall(rv.MarkArrived, leaderRef, at)
        end
        local dtWorld = rawget(_G, "DTCommon") and DTCommon.TraderWorld or nil
        local dtSvc = rawget(_G, "DTCommon") and DTCommon.TraderService or nil
        if dtWorld and type(dtWorld.MarkRendezvousArrived) == "function"
            and dtSvc and type(dtSvc.ForEach) == "function" and group.factionId
        then
            local matchedTID = nil
            dtSvc.ForEach(function(tid, rec)
                if not matchedTID and type(rec) == "table"
                    and tostring(rec.g or "") == tostring(group.factionId)
                then
                    matchedTID = tid
                end
            end)
            if matchedTID then
                pcall(dtWorld.MarkRendezvousArrived, matchedTID, at)
            end
        end
        Groups.SetState(group, "WAITING", at, at)
        return true, "rendezvous_waiting", reports
    end
    if group.mission == "FLEE" then
        local previous = group.previousMission
        Groups.SetMission(group, previous and previous.type or "SCAVENGE", at, true)
        group.previousMission = nil
        Groups.SetState(group, "ACTION_COMPLETE", at, at)
    elseif Actions then
        Actions.StartForMission(group, at)
    end
    return true, "arrived", reports
end

function Traversal.Advance(group, at)
    at = tonumber(at) or Store.WorldAgeHours()
    if type(group) == "table" and type(group.rendezvous) == "table" then
        if not Groups.HasLiveMembers(group) or at >= (tonumber(group.rendezvous.timeoutAt) or 0) then
            return Traversal.CompleteRendezvousRegroup(group, at)
        end
        return false, "rendezvous_regrouping"
    end
    local lod = Groups.RefreshLOD(group, at)
    if lod == "ACTIVE" then
        -- If a summoned rendezvous caravan has already materialized inside
        -- standoff range of its rendezvous destination, complete arrival into
        -- WAITING instead of stalling indefinitely in paused transit.
        local rvTarget = type(group.targetLocation) == "table"
            and string.lower(tostring(group.targetLocation.type or "")) == "rendezvous"
            and group.targetLocation or nil
        if rvTarget and tonumber(rvTarget.x) ~= nil and tonumber(rvTarget.y) ~= nil then
            if type(Groups.SyncLocationFromMembers) == "function" then
                pcall(Groups.SyncLocationFromMembers, group)
            end
            local gx = group.location and tonumber(group.location.x) or nil
            local gy = group.location and tonumber(group.location.y) or nil
            local closeEnough = false
            if gx and gy then
                local dx, dy = gx - tonumber(rvTarget.x), gy - tonumber(rvTarget.y)
                closeEnough = (dx * dx + dy * dy) <= (65 * 65)
            end
            if closeEnough or (type(group.journey) == "table" and group.journey.state == "arrived") then
                return Traversal.Arrive(group, at)
            end
        end
        -- Pause the abstract Core journey while members are live/materialized so
        -- the map stops extrapolating them forward (eliminates rubber-banding)
        -- and they don't teleport forward after talking/fighting when abstracted.
        if type(group.journey) == "table" and group.journey.state == "en_route" then
            group.journey.state = "paused"
            group.journey.pausedForLive = true
            group.journey.lastAdvancedAt = at
            local adapter = PNC.CoreSurvivorWorldAdapter
            if adapter and type(adapter.CommitGroup) == "function" then
                pcall(adapter.CommitGroup, group, "pnc_group_journey_paused_live")
            end
        end
        return false, "active_simulation"
    end
    if group.state == "TRAVELING" then
        -- Seamlessly resume abstract travel from where live members left off.
        if type(group.journey) == "table"
            and group.journey.state == "paused"
            and group.journey.pausedForLive == true
        then
            group.journey.state = "en_route"
            group.journey.pausedForLive = nil
            group.journey.lastAdvancedAt = at
        end
        local journey, journeyReason =
            CoreGroupTravel.Advance(group, at)
        if not journey then
            return false, journeyReason or "group_journey_advance_failed"
        end
        if journey.state == "arrived" then
            return Traversal.Arrive(group, at)
        end
        if journey.state == "cancelled"
            or journey.state == "blocked"
        then
            group.targetLocation = nil
            Groups.SetState(group, "IDLE", at, at)
            return false, journey.failureReason
                or "group_journey_terminal"
        end
        return false, "in_transit"
    end
    local faction = group.factionId and PNC.Factions
        and PNC.Factions.Get(group.factionId) or nil
    if faction and faction.mobile
        and faction.mobile.activity
            == PNC.FactionConstants.MOBILE_ACTIVITY_TRAVELING_TO_SETTLEMENT
    then
        return false, "mobile_settlement_arrival_pending"
    end
    if group.mobileAmbient and group.state ~= "ACTIVE" then
        return false, "mobile_ambient_hold"
    end
    local rv = PsychopatzCore and PsychopatzCore.ActorRendezvous or nil
    if rv and type(rv.IsActorHeld) == "function" then
        local leaderRef = group.leaderActorID
            or (type(group.memberIds) == "table" and group.memberIds[1])
            or group.id
        if rv.IsActorHeld(leaderRef, at) == true then
            return false, "rendezvous_waiting_hold"
        end
    end
    if group.state == "IDLE" or group.state == "ARRIVED"
        or group.state == "WAITING" or group.state == "ACTION_COMPLETE"
    then
        local target = Traversal.ChooseDestination(group)
        if target then return Traversal.Begin(group, target, at) end
        return false, "no_destination"
    end
    return false, "state_not_traversable"
end
