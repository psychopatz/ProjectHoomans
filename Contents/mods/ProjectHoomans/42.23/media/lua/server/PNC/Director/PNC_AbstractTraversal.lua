-- Stable timer-based abstract traversal entry point.

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.AbstractTraversal = PNC.AbstractTraversal or {}
PNC.AbstractTraversal.Internal = PNC.AbstractTraversal.Internal or {}

local Traversal = PNC.AbstractTraversal
Traversal.TravelCursor = Traversal.TravelCursor or 0
Traversal.DecisionCursor = Traversal.DecisionCursor or 0

require "PNC/Director/AbstractTraversal/PNC_AbstractTraversal_Destinations"
require "PNC/Director/AbstractTraversal/PNC_AbstractTraversal_Travel"
-- [folded from PNC_AbstractTraversal_Batches.lua]
do
local Traversal = PNC.AbstractTraversal
local H = Traversal.Internal
local Store = PNC.HoomansWorldView
local Groups = PNC.AbstractGroups
local Locations = PNC.AbstractLocations
local Encounters = PNC.AbstractEncounters
local Actions = PNC.AbstractActions
local ResourceNeeds = PNC.AbstractResourceNeeds
local Config = PNC.DirectorConfig

function H.RunBatch(at, budget, cursorName, predicate)
    local groups = Groups.List()
    if #groups == 0 then return 0 end
    budget = math.max(1, math.floor(tonumber(budget)
        or Config.DIRECTOR_JOB_BUDGET))
    local processed = 0
    local visited = 0
    while processed < budget and visited < #groups do
        Traversal[cursorName] = (Traversal[cursorName] % #groups) + 1
        local group = groups[Traversal[cursorName]]
        if predicate(group) then
            if group.state == "TRAVELING" then
                if type(Traversal.ProcessEnRoutePitStop) == "function" then
                    Traversal.ProcessEnRoutePitStop(group, at)
                end
                if type(Traversal.EvaluateWeatherShelter) == "function" then
                    Traversal.EvaluateWeatherShelter(group, at)
                end
                if PNC.AbstractAftermathService
                    and type(PNC.AbstractAftermathService.MaybePublishSighting) == "function"
                then
                    PNC.AbstractAftermathService.MaybePublishSighting(group, at)
                end
            end
            if type(Groups.TickAbstractRecovery) == "function" then
                Groups.TickAbstractRecovery(group, at)
            end
            Traversal.Advance(group, at)
            processed = processed + 1
        end
        visited = visited + 1
    end
    return processed
end

function Traversal.AdvanceTravelBatch(at, budget)
    if PNC.CommunitySustainabilityService
        and type(PNC.CommunitySustainabilityService.TickBatch) == "function"
    then
        PNC.CommunitySustainabilityService.TickBatch(at, 2)
    end
    return H.RunBatch(at, budget, "TravelCursor",
        function(group) return group.state == "TRAVELING"
            or group.state == "ACTIVE"
            or type(group.rendezvous) == "table" end)
end

function Traversal.DecideBatch(at, budget)
    return H.RunBatch(at, budget, "DecisionCursor",
        function(group) return group.state ~= "TRAVELING"
            and group.state ~= "ACTIVE" and group.state ~= "PERFORMING_ACTION"
            and group.state ~= "ENGAGED" end)
end

function Traversal.AdvanceBatch(at, budget)
    return Traversal.AdvanceTravelBatch(at, budget)
        + Traversal.DecideBatch(at, budget)
end

function Traversal.ForceArrival(groupID, at)
    local group = Groups.Get(groupID)
    if not group or group.state ~= "TRAVELING" then
        return false, "not_traveling"
    end
    return Traversal.Arrive(group, tonumber(at) or Store.WorldAgeHours())
end
end

return Traversal
