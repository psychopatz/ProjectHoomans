-- Compatibility entry hub for live-actor model responsibilities.
--
-- Keep this earlier module path stable.  The implementation is split by
-- cohesion so existing root-model callers and Project Zomboid load order do
-- not need to know about the internal migration.

PNC = PNC or {}
PNC.ChoreographyDebugModel = PNC.ChoreographyDebugModel or {}

local Model = PNC.ChoreographyDebugModel
local Internal = Model.Internal or {}
Model.Internal = Internal
do -- [folded from PNC_ChoreographyDebugModel_LiveActors_Contracts]
-- Shared actor identity and live-actor contracts for Puppet Opera.
--
-- This module owns the small Internal surface shared by the live-actor
-- spokes and by the scene layout model.  It does not discover actors or
-- mutate editor state itself.

PNC = PNC or {}
PNC.ChoreographyDebugModel = PNC.ChoreographyDebugModel or {}

local Model = PNC.ChoreographyDebugModel
local Internal = Model.Internal or {}
Model.Internal = Internal

local State = Internal.State or Model.State
local Opera = Internal.Opera
local currentDraft = Internal.currentDraft
local translatedLabel = Internal.translatedLabel

local function actorLabel(definition, fallback)
    return translatedLabel(
        definition and definition.labelKey,
        definition and definition.label ~= ""
            and definition.label or fallback
    )
end

local function actorOrder(left, right)
    local order = {
        actor_1 = 1,
        actor_2 = 2,
        player = 1,
        npc = 2,
    }
    local leftOrder = order[left.id] or 10
    local rightOrder = order[right.id] or 10
    if leftOrder ~= rightOrder then return leftOrder < rightOrder end
    return tostring(left.id) < tostring(right.id)
end

local function firstActorID(draft)
    local first
    for id in pairs(draft and draft.actors or {}) do
        if not first or tostring(id) < tostring(first) then
            first = id
        end
    end
    return first or "player"
end

local function actorDefinition(actorID)
    local draft = currentDraft()
    return draft and draft.actors and draft.actors[tostring(actorID)] or nil
end

local function bindingMap()
    local id = tostring(State.blueprintID or "")
    State.actorBindings[id] = State.actorBindings[id] or {}
    return State.actorBindings[id]
end

local function actorBinding(actorID, definition)
    local bindings = bindingMap()
    local bound = bindings[tostring(actorID)]
    if bound and tostring(bound) ~= "" then return tostring(bound) end
    return nil
end

local function allowedActorKinds(definition)
    if not definition then return {} end
    if definition.kind then return { definition.kind } end
    local result = {}
    for _, kind in ipairs(definition.allowedKinds or {}) do
        result[#result + 1] = tostring(kind)
    end
    if #result == 0 then
        result = { "local_player", "nearby_live_npc" }
    end
    return result
end

local function kindAllowed(definition, actorKind)
    actorKind = tostring(actorKind or "")
    for _, kind in ipairs(allowedActorKinds(definition)) do
        if kind == actorKind then return true end
    end
    return false
end

-- This is a live-list identity, not a blueprint actor id. Keeping it
-- separate prevents a drag from the live list from being confused with the
-- scene's ordinary `player` slot.
local LIVE_PLAYER_ID = "__local_player__"

local function compactLiveID(value)
    local id = tostring(value or "")
    if id == "" or id == LIVE_PLAYER_ID then return nil end
    if #id <= 8 then return id end
    return string.sub(id, -8)
end

local function findLiveActorRow(id, rows)
    id = id and tostring(id) or nil
    if not id then return nil end
    for _, row in ipairs(rows or {}) do
        if tostring(row.id) == id then return row end
    end
    return nil
end

local function liveActorName(row, fallback)
    local name = row and row.name or fallback
    name = tostring(name or "")
    return name ~= "" and name or tostring(fallback or "Unknown actor")
end

local function actorDiscoveryRadius()
    return Opera and Opera.Config
        and tonumber(Opera.Config.actorDiscoveryRadius) or 12
end

Internal.actorLabel = actorLabel
Internal.actorOrder = actorOrder
Internal.firstActorID = firstActorID
Internal.actorDefinition = actorDefinition
Internal.bindingMap = bindingMap
Internal.actorBinding = actorBinding
Internal.allowedActorKinds = allowedActorKinds
Internal.kindAllowed = kindAllowed
Internal.LIVE_PLAYER_ID = LIVE_PLAYER_ID
Internal.compactLiveID = compactLiveID
Internal.findLiveActorRow = findLiveActorRow
Internal.liveActorName = liveActorName
Internal.actorDiscoveryRadius = actorDiscoveryRadius
end
do -- [folded from PNC_ChoreographyDebugModel_LiveActors_Discovery]
-- Nearby live-actor discovery and read-only row materialization.

PNC = PNC or {}
PNC.ChoreographyDebugModel = PNC.ChoreographyDebugModel or {}

local Model = PNC.ChoreographyDebugModel
local Internal = Model.Internal or {}
Model.Internal = Internal

local Client = Internal.Client
local currentDraft = Internal.currentDraft
local translatedLabel = Internal.translatedLabel
local actorBinding = Internal.actorBinding
local actorDiscoveryRadius = Internal.actorDiscoveryRadius
local compactLiveID = Internal.compactLiveID
local LIVE_PLAYER_ID = Internal.LIVE_PLAYER_ID

function Model.GetNearbyNPCs(radius)
    return Client and Client.GetNearbyNPCs
        and Client.GetNearbyNPCs(radius or actorDiscoveryRadius()) or {}
end

function Model.GetActorDiscoveryRadius()
    return actorDiscoveryRadius()
end

function Model.GetSelectedNPC()
    local id = Model.State.selectedNPCID
    if not id then return nil end
    for _, npc in ipairs(Model.GetNearbyNPCs(actorDiscoveryRadius())) do
        if tostring(npc.id) == tostring(id) then return npc end
    end
    return nil
end

function Model.GetUnassignedNearbyNPCs(radius)
    local assigned = {}
    for _, bound in pairs(Internal.bindingMap()) do
        assigned[tostring(bound)] = true
    end
    local result = {}
    for _, npc in ipairs(Model.GetNearbyNPCs(radius or actorDiscoveryRadius())) do
        if not assigned[tostring(npc.id)] then result[#result + 1] = npc end
    end
    return result
end

function Model.GetLiveActorRows(radius)
    local radiusValue = tonumber(radius) or actorDiscoveryRadius()
    local refreshCache = Internal.getRefreshCache
        and Internal.getRefreshCache() or nil
    if refreshCache
        and refreshCache.liveRows
        and refreshCache.liveRowsRadius == radiusValue
    then
        return refreshCache.liveRows
    end

    local assignments = {}
    local playerAssignment
    local draft = currentDraft()
    for actorID, definition in pairs(draft and draft.actors or {}) do
        local bound = actorBinding(actorID, definition)
        if bound then
            assignments[tostring(bound)] = actorID
            if tostring(bound) == LIVE_PLAYER_ID then
                playerAssignment = actorID
            end
        end
    end

    local result = {}
    local playerBody = Client and Client.GetLocalPlayer
        and Client.GetLocalPlayer() or nil
    if playerBody and playerBody.getX and playerBody.getY then
        local playerName = playerBody.getUsername
            and playerBody:getUsername() or translatedLabel(
                "UI_PNC_Choreography_LocalPlayer", "Local player")
        if not playerName or tostring(playerName) == "" then
            playerName = translatedLabel(
                "UI_PNC_Choreography_LocalPlayer", "Local player")
        end
        local playerRow = {
            id = LIVE_PLAYER_ID,
            name = playerName,
            kind = "local_player",
            shortID = nil,
            distSq = 0,
            assignedActorID = playerAssignment,
            body = playerBody,
            record = nil,
            snapshot = nil,
        }
        local playerReadiness = Model.GetLiveActorReadiness(LIVE_PLAYER_ID)
        if playerReadiness then
            playerRow.ready = playerReadiness.ready
            playerRow.reason = playerReadiness.reasonDetail
                or playerReadiness.reason
            playerRow.actionState = playerReadiness.actionState
            playerRow.actionContextState = playerReadiness.actionContextState
            playerRow.owner = playerReadiness.owner
        end
        result[#result + 1] = playerRow
    end

    for _, npc in ipairs(Model.GetNearbyNPCs(radiusValue)) do
        local id = tostring(npc.id)
        local row = {
            id = id,
            name = npc.name or id,
            kind = "nearby_live_npc",
            shortID = compactLiveID(id),
            distSq = npc.distSq,
            assignedActorID = assignments[id],
            body = npc.zombie,
            record = npc.record,
            snapshot = npc.snapshot,
        }
        local readiness = Model.GetLiveActorReadiness(id)
        if readiness then
            row.ready = readiness.ready
            row.reason = readiness.reasonDetail or readiness.reason
            row.actionState = readiness.actionState
            row.actionContextState = readiness.actionContextState
            row.owner = readiness.owner
            row.distance = readiness.distance
        end
        result[#result + 1] = row
    end

    if refreshCache then
        refreshCache.liveRowsRadius = radiusValue
        refreshCache.liveRows = result
    end
    return result
end

function Model.GetNPCForActor(actorID)
    local id = Model.GetActorBinding(actorID)
    if not id then return nil end
    for _, npc in ipairs(Model.GetNearbyNPCs(actorDiscoveryRadius())) do
        if tostring(npc.id) == tostring(id) then return npc end
    end
    return nil
end

function Model.GetNPCForLiveID(liveID)
    liveID = liveID and tostring(liveID) or nil
    if not liveID then return nil end
    for _, npc in ipairs(Model.GetNearbyNPCs(actorDiscoveryRadius())) do
        if tostring(npc.id) == liveID then return npc end
    end
    return nil
end
end
require "PNC/UI/Choreography/PNC_ChoreographyDebugModel_LiveActors_Bindings"
require "PNC/UI/Choreography/PNC_ChoreographyDebugModel_LiveActors_Selection"

return Model
