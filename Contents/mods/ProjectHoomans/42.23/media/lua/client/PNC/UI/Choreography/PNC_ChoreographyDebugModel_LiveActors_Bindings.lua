-- Authoritative editor binding transitions for live Puppet Opera actors.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
PNC = PNC or {}
PNC.ChoreographyDebugModel = PNC.ChoreographyDebugModel or {}

local Model = PNC.ChoreographyDebugModel
local Internal = Model.Internal or {}
Model.Internal = Internal

local State = Internal.State or Model.State
local currentDraft = Internal.currentDraft
local markChanged = Internal.markChanged
local actorDefinition = Internal.actorDefinition
local actorBinding = Internal.actorBinding
local bindingMap = Internal.bindingMap
local kindAllowed = Internal.kindAllowed
local actorDiscoveryRadius = Internal.actorDiscoveryRadius

function Model.GetActorBinding(actorID)
    return actorBinding(actorID, actorDefinition(actorID))
end

function Model.BindLiveActor(actorID, liveID)
    actorID = tostring(actorID or "")
    liveID = liveID and tostring(liveID) or ""
    local definition = actorDefinition(actorID)
    if not definition then return false, "actor_not_found" end
    if liveID == "" then return false, "live_actor_id_missing" end

    local found
    for _, row in ipairs(Model.GetLiveActorRows(actorDiscoveryRadius())) do
        if tostring(row.id) == liveID then
            found = row
            break
        end
    end
    if not found then return false, "nearby_live_actor_not_found" end
    if not kindAllowed(definition, found.kind) then
        return false, "actor_kind_not_allowed:" .. tostring(found.kind)
    end
    for otherID, otherBinding in pairs(bindingMap()) do
        if tostring(otherID) ~= actorID
            and tostring(otherBinding or "") == liveID
        then
            return false, "live_actor_already_bound:" .. tostring(otherID)
        end
    end
    if definition.dynamic == true and not definition.kind then
        definition.kind = found.kind
        definition.allowedKinds = { found.kind }
    end
    bindingMap()[actorID] = liveID
    State.selectedActorID = actorID
    State.selectedNPCID = found.kind == "nearby_live_npc" and liveID or nil
    State.pendingLiveActorID = nil
    markChanged()
    return true, actorID
end

function Model.UnbindLiveActor(actorID)
    actorID = tostring(actorID or "")
    if not actorDefinition(actorID) then return false, "actor_not_found" end
    if not bindingMap()[actorID] then return false, "actor_unbound" end
    bindingMap()[actorID] = nil
    local definition = actorDefinition(actorID)
    if definition and definition.dynamic == true then
        definition.kind = nil
        definition.allowedKinds = { "local_player", "nearby_live_npc" }
    end
    if State.selectedActorID == actorID then State.selectedActorID = nil end
    State.pendingLiveActorID = nil
    State.selectedNPCID = nil
    markChanged()
    return true
end

local function _compareSort1(a, b)
    return (tonumber(a.distSq) or 999999) < (tonumber(b.distSq) or 999999)
end

local function _compareSort2(a, b) if type(a) == "number" and type(b) == "number" then return a < b end return tostring(a) < tostring(b) end

function Model.AutoBindLiveActors()
    local draft = currentDraft()
    if not draft or type(draft.actors) ~= "table" then
        return false, "actors_required", 0
    end
    local liveRows = Model.GetLiveActorRows
        and Model.GetLiveActorRows(actorDiscoveryRadius()) or {}
    local sortedLive = {}
    for _, row in ipairs(liveRows) do
        sortedLive[#sortedLive + 1] = row
    end
    PC_Util.sort(sortedLive, _compareSort1)

    local slotIDs = {}
    for actorID in pairs(draft.actors) do
        slotIDs[#slotIDs + 1] = tostring(actorID)
    end
    PC_Util.sort(slotIDs, _compareSort2)

    local used = {}
    for _, boundID in pairs(bindingMap()) do
        if boundID and boundID ~= "" then used[tostring(boundID)] = true end
    end

    local boundCount = 0
    for _, slotID in ipairs(slotIDs) do
        local def = draft.actors[slotID]
        if def and not actorBinding(slotID, def) then
            for _, live in ipairs(sortedLive) do
                local lid = tostring(live.id or "")
                if lid ~= "" and not used[lid]
                    and kindAllowed(def, live.kind)
                then
                    local ok = Model.BindLiveActor(slotID, lid)
                    if ok then
                        used[lid] = true
                        boundCount = boundCount + 1
                        break
                    end
                end
            end
        end
    end
    if boundCount == 0 then
        return false, "no_eligible_live_actors", 0
    end
    return true, "auto_bound_" .. tostring(boundCount), boundCount
end

function Model.GetRuntimeActorBindings()
    local draft = currentDraft()
    if not draft or type(draft.actors) ~= "table" then
        return nil, "actors_required"
    end
    local bindings = {}
    for actorID, definition in pairs(draft.actors) do
        local bound = actorBinding(actorID, definition)
        if not bound and definition.required ~= false then
            return nil, "actor_unassigned:" .. tostring(actorID)
        end
        if bound then bindings[tostring(actorID)] = bound end
    end
    return bindings
end

return Model
