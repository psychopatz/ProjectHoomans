-- Stable server camp movement coordinator entry point.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end

PNC = PNC or {}
PNC.CampMovementCoordinator = PNC.CampMovementCoordinator or {}

require "PNC/World/PNC_CampMovementCoordinator_Core"
-- [folded: PNC_CampMovementCoordinator_Sessions.lua]
do
-- Session retention, selection, cancellation, and public lookups.
local Coordinator = PNC.CampMovementCoordinator
local Internal = Coordinator.Internal
local number = Internal.number
local runtimeNow = Internal.runtimeNow
local recordFor = Internal.recordFor
local setRecordOrder = Internal.setRecordOrder
local isLiveRecord = Internal.isLiveRecord
local Const = PNC.Const

local function removeSessionFromOrder(sessionID)
    for index = #Coordinator.SessionOrder, 1, -1 do
        if tostring(Coordinator.SessionOrder[index]) == tostring(sessionID) then
            table.remove(Coordinator.SessionOrder, index)
        end
    end
end

local function pruneSessionOrder()
    for index = #Coordinator.SessionOrder, 1, -1 do
        if not Coordinator.Sessions[Coordinator.SessionOrder[index]] then
            table.remove(Coordinator.SessionOrder, index)
        end
    end
end

local function finishSession(session, phase, reason)
    if not session then return end
    session.phase = phase or "completed"
    session.reason = reason
    session.updatedAt = runtimeNow()
    if tostring(Coordinator.ActiveSessionID or "") == tostring(session.id) then
        Coordinator.ActiveSessionID = nil
    end
    Coordinator.Sessions[session.id] = nil
    removeSessionFromOrder(session.id)
    Coordinator.PendingCount = math.max(0,
        (tonumber(Coordinator.PendingCount) or 1) - 1)
end

local function activeSession()
    local id = Coordinator.ActiveSessionID
    local session = id and Coordinator.Sessions[id] or nil
    if session and session.phase == "running" then return session end
    Coordinator.ActiveSessionID = nil
    return nil
end

local function selectSession()
    local session = activeSession()
    if session then return session end
    for index = 1, #Coordinator.SessionOrder do
        session = Coordinator.Sessions[Coordinator.SessionOrder[index]]
        if session and session.phase == "running" then
            Coordinator.ActiveSessionID = session.id
            return session
        end
    end
    return nil
end

local function cancelOwnedSessions(ownerKey, reason)
    local ids = {}
    local session
    for index = 1, #Coordinator.SessionOrder do
        session = Coordinator.Sessions[Coordinator.SessionOrder[index]]
        if session and session.ownerKey == ownerKey then
            ids[#ids + 1] = session.id
        end
    end
    for index = 1, #ids do
        Coordinator.Cancel(ids[index], reason or "camp_replaced")
    end
end

function Coordinator.IsPlacementLocked(record)
    local runtime = record and record.runtime or nil
    local placement = runtime and runtime.campPlacement or nil
    local order = record and record.orderSpec or nil
    local state = placement and placement.state
        or order and order.placementState or ""
    state = string.lower(tostring(state))
    return state == "queued" or state == "moving" or state == "failed"
end

function Coordinator.Get(campID)
    return Coordinator.Sessions[tostring(campID or "")]
end

function Coordinator.Cancel(campID, reason)
    local session = Coordinator.Sessions[tostring(campID or "")]
    local record
    local entry
    if not session then return false, "camp_session_not_found" end
    for index = 1, #session.queue do
        entry = session.queue[index]
        if entry.state == "queued" or entry.state == "moving"
            or entry.state == "failed"
        then
            record = recordFor(entry.npcID)
            if record and record.runtime and record.runtime.campPlacement
                and tostring(record.runtime.campPlacement.campID)
                    == tostring(session.id)
            then
                record.runtime.campPlacement.state = "cancelled"
                record.runtime.campPlacement.reason = reason
                if record.orderSpec
                    and tostring(record.orderSpec.campId or "")
                        == tostring(session.id)
                then
                    record.orderSpec.placementState = "cancelled"
                end
            end
            entry.state = "cancelled"
        end
    end
    finishSession(session, "cancelled", reason or "cancelled")
    return true, "cancelled"
end


Internal.removeSessionFromOrder = removeSessionFromOrder
Internal.pruneSessionOrder = pruneSessionOrder
Internal.finishSession = finishSession
Internal.activeSession = activeSession
Internal.selectSession = selectSession
Internal.cancelOwnedSessions = cancelOwnedSessions
end
-- [folded: PNC_CampMovementCoordinator_Start.lua]
do
-- Group camp admission and one-at-a-time placement queue creation.
local Coordinator = PNC.CampMovementCoordinator
local Internal = Coordinator.Internal
local compactSite = Internal.compactSite
local compactAssignment = Internal.compactAssignment
local runtimeNow = Internal.runtimeNow
local isLiveRecord = Internal.isLiveRecord
local setRecordOrder = Internal.setRecordOrder
local cancelOwnedSessions = Internal.cancelOwnedSessions
local pruneSessionOrder = Internal.pruneSessionOrder
local selectSession = Internal.selectSession
local finishSession = Internal.finishSession

function Coordinator.StartGroupCamp(campSite, records, directory, options)
    local root
    local ownerKey
    local sessionID
    local session
    local assignment
    local zone
    local entry
    local record
    local state
    local accepted = 0
    local affectedTargets = {}
    local activeAssigned = false
    local slotOccupied
    local at
    options = type(options) == "table" and options or {}
    if type(campSite) ~= "table" or type(records) ~= "table"
        or #records == 0
    then
        return nil, "camp_coordinator_input_invalid"
    end
    root = compactSite(campSite)
    if root.x == nil or root.y == nil then
        return nil, "camp_root_position_missing"
    end
    sessionID = tostring(options.campId or "")
    if sessionID == "" then return nil, "camp_session_id_missing" end
    ownerKey = tostring(options.ownerKey or "player")
    cancelOwnedSessions(ownerKey, "camp_replaced")
    pruneSessionOrder()
    if #Coordinator.SessionOrder >= Coordinator.MAX_SESSIONS then
        return 0, "camp_coordinator_busy", affectedTargets
    end
    slotOccupied = selectSession() ~= nil
    session = {
        version = Coordinator.VERSION,
        id = sessionID,
        ownerKey = ownerKey,
        root = root,
        directoryRevision = directory and directory.revision or nil,
        queue = {},
        cursor = 1,
        activeEntry = nil,
        phase = "running",
        startedAt = runtimeNow(options.now),
        updatedAt = runtimeNow(options.now),
        nextEligibleAt = 0,
    }
    Coordinator.Sessions[sessionID] = session
    Coordinator.SessionOrder[#Coordinator.SessionOrder + 1] = sessionID
    Coordinator.PendingCount = (tonumber(Coordinator.PendingCount) or 0) + 1
    at = session.startedAt

    local firstAcceptedRecord
    local slots = type(campSite.slots) == "table" and campSite.slots or nil
    for index = 1, math.min(#records, Coordinator.MAX_QUEUE) do
        record = records[index]
        if record and record.id ~= nil and isLiveRecord(record) then
            assignment = directory and directory.assignments
                and directory.assignments[tostring(record.id)] or nil
            -- First iteration deliberately uses the validated root for every
            -- member, spreading members across the room's pre-analyzed open
            -- interior slots so they do not pile up at the doorway.
            zone = compactSite(root)
            if slots and #slots > 0 then
                local slotIndex = #session.queue + 1
                local slot = slots[((slotIndex - 1) % #slots) + 1]
                if type(slot) == "table"
                    and slot.x ~= nil and slot.y ~= nil
                then
                    zone.x = slot.x
                    zone.y = slot.y
                    zone.z = slot.z or zone.z
                    zone.movementX = slot.x
                    zone.movementY = slot.y
                    zone.movementZ = slot.z or zone.movementZ
                    zone.hasSlot = true
                end
            end
            entry = {
                npcID = tostring(record.id),
                index = #session.queue + 1,
                zone = zone,
                assignment = compactAssignment(assignment, zone),
                state = "queued",
            }
            if not slotOccupied and not activeAssigned then
                state = "moving"
            else
                state = "queued"
            end
            local applied, applyReason = setRecordOrder(
                session, entry, record, state, at, "camp_started")
            if applied then
                entry.state = state
                session.queue[#session.queue + 1] = entry
                accepted = accepted + 1
                if not firstAcceptedRecord then firstAcceptedRecord = record end
                affectedTargets[#affectedTargets + 1] = tostring(record.id)
                if state == "moving" then
                    entry.startedAt = at
                    session.activeEntry = entry
                    activeAssigned = true
                    slotOccupied = true
                end
            else
                entry.state = "skipped"
                entry.reason = applyReason
            end
        end
    end
    if accepted <= 0 then
        finishSession(session, "failed", "no_live_targets")
        return 0, "no_targets", affectedTargets
    end
    -- Schedule one non-blocking shared room/camp resource scan while the group
    -- walks in so chairs, beds, sofas, and faucets are ready upon arrival.
    if firstAcceptedRecord and PNC.CampResourceService
        and type(PNC.CampResourceService.GetSnapshot) == "function"
    then
        pcall(PNC.CampResourceService.GetSnapshot, firstAcceptedRecord, false)
    end
    if activeAssigned then Coordinator.ActiveSessionID = sessionID end
    Coordinator.NextPumpAt = 0
    return accepted, "commanded", affectedTargets
end

end
require "PNC/World/PNC_CampMovementCoordinator_Pump"

return PNC.CampMovementCoordinator
