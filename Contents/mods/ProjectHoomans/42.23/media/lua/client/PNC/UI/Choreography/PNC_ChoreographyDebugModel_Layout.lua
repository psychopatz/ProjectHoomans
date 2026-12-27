-- Compatibility entry hub for Puppet Opera layout model responsibilities.
--
-- Keep the existing module path and public model namespace stable while
-- loading projection and editing spokes in their dependency order.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
PNC = PNC or {}
PNC.ChoreographyDebugModel = PNC.ChoreographyDebugModel or {}

local Model = PNC.ChoreographyDebugModel
local Internal = Model.Internal or {}
Model.Internal = Internal
do -- [folded from PNC_ChoreographyDebugModel_Layout_Projections]
-- Scene actor and grid projections for the Puppet Opera layout model.

PNC = PNC or {}
PNC.ChoreographyDebugModel = PNC.ChoreographyDebugModel or {}

local Model = PNC.ChoreographyDebugModel
local Internal = Model.Internal or {}
Model.Internal = Internal

local State = Internal.State or Model.State
local currentDraft = Internal.currentDraft
local actorLabel = Internal.actorLabel
local actorOrder = Internal.actorOrder
local actorBinding = Internal.actorBinding
local allowedActorKinds = Internal.allowedActorKinds
local findLiveActorRow = Internal.findLiveActorRow
local actorDiscoveryRadius = Internal.actorDiscoveryRadius
local Anchors = Internal.Anchors

local function snapshotIsActive(snapshot)
    local phase = snapshot and tostring(snapshot.phase or "") or ""
    return snapshot ~= nil
        and phase ~= "completed"
        and phase ~= "restored"
        and phase ~= "aborted"
end

local function runtimeFlowStage(bindingID, state, phase)
    if not bindingID then return "Unassigned" end
    state = tostring(state or "")
    phase = tostring(phase or "")
    if phase == "completed" or phase == "restored"
        or phase == "aborted"
    then
        return "Done / " .. phase
    end
    if phase == "stopping" then return "Stopping" end
    if state == "moving" or state == "arrived" or state == "facing"
        or state == "preview_ready" or state == "pending"
    then
        return "Position / " .. (state == "preview_ready" and "ready"
            or state)
    end
    if state == "animation_queued" or state == "animation_ready"
        or state == "animating" or state == "animation_delay"
        or state == "animation_finished"
    then
        local suffix = state
        if state == "animation_queued" then suffix = "queued" end
        if state == "animation_ready" then suffix = "ready" end
        if state == "animating" then suffix = "playing" end
        if state == "animation_delay" then suffix = "delay" end
        if state == "animation_finished" then suffix = "finished" end
        return "Animation / " .. suffix
    end
    return "Idle / " .. (state ~= "" and state or "bound")
end

function Model.GetActorRows(snapshot)
    local refreshCache = Internal.getRefreshCache
        and Internal.getRefreshCache() or nil
    if refreshCache
        and refreshCache.actorRowsSet
        and refreshCache.actorRowsSnapshot == snapshot
    then
        return refreshCache.actorRows
    end
    local draft = currentDraft()
    local rows = {}
    local liveRows = Model.GetLiveActorRows(actorDiscoveryRadius())
    for id, definition in pairs(draft and draft.actors or {}) do
        local runtime = snapshot and snapshot.actors
            and snapshot.actors[id] or nil
        local binding = actorBinding(id, definition)
        local liveID = binding
        local live = findLiveActorRow(liveID, liveRows)
        local resolvedKind = Model.GetActorKind(id)
        rows[#rows + 1] = {
            id = id,
            label = actorLabel(definition, id),
            kind = resolvedKind or "unbound",
            allowedKinds = allowedActorKinds(definition),
            anchor = definition.anchor or "-",
            state = runtime and runtime.state
                or (binding and "bound" or "unbound"),
            flow = runtimeFlowStage(
                binding,
                runtime and runtime.state or (binding and "bound" or "unbound"),
                snapshot and snapshot.phase
            ),
            bindingID = binding,
            liveID = liveID,
            liveName = live and live.name or nil,
            liveShortID = live and live.shortID or nil,
            target = runtime and runtime.target or nil,
            arrived = runtime and runtime.arrived == true or false,
            facing = runtime and runtime.facing == true or false,
            lastReason = runtime and runtime.lastReason or nil,
            timelineNodeID = runtime and runtime.timelineNodeID or nil,
            timelineNodeType = runtime and runtime.timelineNodeType or nil,
            timelineElapsedMs = runtime and runtime.timelineElapsedMs or nil,
            movementOwned = runtime and runtime.movementOwned == true
                or false,
            animationOwned = runtime and runtime.animationOwned == true
                or false,
            overrideOwned = runtime and runtime.overrideOwned == true
                or false,
            overrideOwnerKind = runtime and runtime.overrideOwnerKind or nil,
            controlled = runtime ~= nil and snapshotIsActive(snapshot) or false,
            owned = runtime and (
                runtime.movementOwned == true
                or runtime.animationOwned == true
                or runtime.overrideOwned == true
            ) or false,
            supported = resolvedKind == "local_player"
                or resolvedKind == "nearby_live_npc",
        }
    end
    PC_Util.sort(rows, actorOrder)
    if refreshCache then
        refreshCache.actorRowsSet = true
        refreshCache.actorRowsSnapshot = snapshot
        refreshCache.actorRows = rows
    end
    return rows
end

function Model.GetGridActors()
    local refreshCache = Internal.getRefreshCache
        and Internal.getRefreshCache() or nil
    if refreshCache and refreshCache.gridRows then
        return refreshCache.gridRows
    end
    local draft = currentDraft()
    local anchors = draft and draft.anchorFrame
        and draft.anchorFrame.anchors or {}
    local rows = {}
    for id, definition in pairs(draft and draft.actors or {}) do
        local anchor = anchors[definition.anchor]
        if anchor then
            rows[#rows + 1] = {
                id = id,
                label = actorLabel(definition, id),
                kind = Model.GetActorKind(id) or "unbound",
                allowedKinds = allowedActorKinds(definition),
                bindingID = actorBinding(id, definition),
                anchor = definition.anchor,
                right = tonumber(anchor.right) or 0,
                forward = tonumber(anchor.forward) or 0,
                z = tonumber(anchor.z) or 0,
                faceTarget = anchor.faceTarget,
                selected = id == State.selectedActorID,
            }
        end
    end
    PC_Util.sort(rows, actorOrder)
    if refreshCache then refreshCache.gridRows = rows end
    return rows
end

function Model.GetGridPreview()
    local draft = currentDraft()
    return Anchors and Anchors.GetGridPreview
        and Anchors.GetGridPreview(draft) or {}
end

function Model.GetActorAtOffset(right, forward)
    for _, row in ipairs(Model.GetGridActors()) do
        if row.right == right and row.forward == forward then return row end
    end
    return nil
end
end
do -- [folded from PNC_ChoreographyDebugModel_Layout_Anchors]
-- Relative anchor validation and mutation for the Puppet Opera layout model.

PNC = PNC or {}
PNC.ChoreographyDebugModel = PNC.ChoreographyDebugModel or {}

local Model = PNC.ChoreographyDebugModel
local Internal = Model.Internal or {}
Model.Internal = Internal

local currentDraft = Internal.currentDraft
local markChanged = Internal.markChanged

local function validateAnchorOffset(actorID, right, forward, z)
    local draft = currentDraft()
    local actorKey = tostring(actorID)
    local actor = draft and draft.actors and draft.actors[actorKey]
    local anchors = draft and draft.anchorFrame
        and draft.anchorFrame.anchors or nil
    local anchor = actor and anchors and anchors[actor.anchor]
    right = tonumber(right)
    forward = tonumber(forward)
    z = tonumber(z)
    if not anchor or not right or not forward or not z then
        return false, "anchor_not_found"
    end
    if right ~= math.floor(right) or forward ~= math.floor(forward)
        or z ~= math.floor(z)
        or right < -8 or right > 8
        or forward < -8 or forward > 8
        or z < -1 or z > 1
    then
        return false, "anchor_offset_out_of_range"
    end
    for _, other in ipairs(Model.GetGridActors()) do
        if other.id ~= actorKey
            and other.right == right
            and other.forward == forward
            and other.z == z
        then
            return false, "anchor_tile_occupied_by:" .. tostring(other.id)
        end
    end
    return true, anchor, right, forward, z
end

local function commitAnchorOffset(anchor, right, forward, z)
    if anchor.right == right and anchor.forward == forward
        and anchor.z == z
    then
        return true
    end
    anchor.right = right
    anchor.forward = forward
    anchor.z = z
    markChanged()
    return true
end

Internal.validateAnchorOffset = validateAnchorOffset
Internal.commitAnchorOffset = commitAnchorOffset

function Model.SetActorAnchorOffset(actorID, right, forward, z)
    local valid, anchorOrReason, normalizedRight, normalizedForward,
        normalizedZ = validateAnchorOffset(actorID, right, forward, z)
    if not valid then return false, anchorOrReason end
    return commitAnchorOffset(
        anchorOrReason,
        normalizedRight,
        normalizedForward,
        normalizedZ
    )
end
end
do -- [folded from PNC_ChoreographyDebugModel_Layout_ActorSlots]
-- Actor-slot lifecycle editing for the Puppet Opera layout model.

PNC = PNC or {}
PNC.ChoreographyDebugModel = PNC.ChoreographyDebugModel or {}

local Model = PNC.ChoreographyDebugModel
local Internal = Model.Internal or {}
Model.Internal = Internal

local State = Internal.State or Model.State
local currentDraft = Internal.currentDraft
local markChanged = Internal.markChanged
local actorBinding = Internal.actorBinding
local ensureTracks = Internal.ensureTracks
local uniqueID = Internal.uniqueID

function Model.AddActorContainer()
    local draft = currentDraft()
    if not draft or type(draft.actors) ~= "table" then
        return false, "actors_required"
    end
    draft.anchorFrame = draft.anchorFrame or {}
    draft.anchorFrame.anchors = draft.anchorFrame.anchors or {}
    local actorID = uniqueID("actor", draft.actors)
    local anchorID = uniqueID("anchor_" .. actorID,
        draft.anchorFrame.anchors)
    local occupied = {}
    for _, row in ipairs(Model.GetGridActors()) do
        occupied[tostring(row.right) .. ":" .. tostring(row.forward)
            .. ":" .. tostring(row.z)] = true
    end
    local right
    local forward
    for candidateRight = -8, 8 do
        local key = tostring(candidateRight) .. ":0:0"
        if not occupied[key] then
            right, forward = candidateRight, 0
            break
        end
    end
    if right == nil then
        return false, "no_free_anchor_tile"
    end
    local targetID
    for existingID in pairs(draft.actors) do
        if not targetID or tostring(existingID) < tostring(targetID) then
            targetID = tostring(existingID)
        end
    end
    draft.anchorFrame.anchors[anchorID] = {
        right = right,
        forward = forward,
        z = 0,
        faceTarget = targetID or actorID,
    }
    draft.actors[actorID] = {
        allowedKinds = { "local_player", "nearby_live_npc" },
        dynamic = true,
        required = true,
        anchor = anchorID,
        label = "Actor " .. tostring(actorID),
    }
    -- Adding a slot must not silently author an animation. The scene builder
    -- is intentionally explicit: the user binds a live actor, selects that
    -- actor's route, and assigns a beat track from the matching catalog tab.
    for _, beat in ipairs(draft.beats or {}) do
        local tracks = ensureTracks(beat)
        tracks[actorID] = { byKind = {} }
    end
    -- A first slot has no meaningful facing target yet. Once a second slot is
    -- added, point the first slot at it so the draft becomes a normal
    -- two-person arrangement without requiring hidden defaults.
    if targetID then
        for existingID, existingDefinition in pairs(draft.actors) do
            local existingAnchor = draft.anchorFrame.anchors[
                existingDefinition.anchor
            ]
            if existingID ~= actorID
                and existingAnchor
                and tostring(existingAnchor.faceTarget or "")
                    == tostring(existingID)
            then
                existingAnchor.faceTarget = actorID
            end
        end
    end
    State.selectedActorID = actorID
    State.pendingLiveActorID = nil
    markChanged()
    return true, actorID
end

function Model.RemoveActor(actorID)
    local draft = currentDraft()
    actorID = tostring(actorID or "")
    if not draft or not draft.actors or not draft.actors[actorID] then
        return false, "actor_not_found"
    end
    local remaining = {}
    for id in pairs(draft.actors) do
        if id ~= actorID then remaining[#remaining + 1] = id end
    end
    if #remaining < 2 then return false, "at_least_two_actors_required" end
    PC_Util.sort(remaining, PC_Util.compareMixedAsc)
    local removed = draft.actors[actorID]
    local removedBinding = actorBinding(actorID, removed)
    draft.actors[actorID] = nil
    Internal.bindingMap()[actorID] = nil
    for _, survivor in pairs(draft.actors) do
        if type(survivor) == "table" and type(survivor.coupling) == "table"
            and tostring(survivor.coupling.attachTo or "") == actorID
        then
            survivor.coupling = nil
        end
    end
    if draft.anchorFrame and draft.anchorFrame.anchors then
        local anchorID = removed.anchor
        draft.anchorFrame.anchors[anchorID] = nil
        for _, anchor in pairs(draft.anchorFrame.anchors) do
            if tostring(anchor.faceTarget or "") == actorID then
                anchor.faceTarget = remaining[1]
            end
        end
        -- Removing the player is the normal way to turn a three-actor draft
        -- into a two-NPC scene.  Never leave a surviving anchor facing itself.
        for survivorID, survivor in pairs(draft.actors) do
            local survivorAnchor = draft.anchorFrame.anchors[survivor.anchor]
            if survivorAnchor
                and tostring(survivorAnchor.faceTarget or "") == survivorID
            then
                for _, candidateID in ipairs(remaining) do
                    if candidateID ~= survivorID then
                        survivorAnchor.faceTarget = candidateID
                        break
                    end
                end
            end
        end
    end
    for _, beat in ipairs(draft.beats or {}) do
        local tracks = ensureTracks(beat)
        tracks[actorID] = nil
        if actorID == "player" then beat.player = nil end
        if actorID == "npc" then beat.npc = nil end
    end
    if removedBinding
        and tostring(State.selectedNPCID or "") == tostring(removedBinding)
    then
        State.selectedNPCID = nil
        for survivorID, survivor in pairs(draft.actors) do
            local survivorBinding = actorBinding(survivorID, survivor)
            if survivorBinding then
                local survivorKind = Model.GetActorKind(survivorID)
                if survivorKind == "nearby_live_npc" then
                    State.selectedNPCID = survivorBinding
                    break
                end
            end
        end
    end
    State.selectedActorID = nil
    State.pendingLiveActorID = nil
    markChanged()
    return true
end
end
require "PNC/UI/Choreography/PNC_ChoreographyDebugModel_Layout_LivePlacement"

return Model
