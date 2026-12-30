-- Client roster commands are composed from snapshot storage and command groups.
PNC = PNC or {}
PNC.Client = PNC.Client or {}
PNC.Client.Internal = PNC.Client.Internal or {}

require "PNC/Networking/PNC_ClientRosterCommands_Snapshots"
do -- [folded from PNC_ClientRosterCommands_Sync]
local Internal = PNC.Client.Internal
local ActorMap = require
    "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldActorMap"
local Const = PNC.Const
local ClientState = PNC.Network.ClientState
local requestRosterRetry = Internal.RequestRosterRetry
local clearPendingRoster = Internal.ClearPendingRoster
local rosterSyncID = Internal.RosterSyncID
local isSnapshotRecord = Internal.IsSnapshotRecord
local normalizeSnapshotID = Internal.NormalizeSnapshotID
local isStaleSnapshot = Internal.IsStaleSnapshot
local storeSnapshot = Internal.StoreSnapshot
local refreshClientBodyIdentityIndex =
    Internal.RefreshClientBodyIdentityIndex

local function invalidateMapTravelCache()
    if ActorMap and type(ActorMap.InvalidateCache) == "function" then
        ActorMap.InvalidateCache()
    end
end

Internal.RegisterServerCommand(Const.CMD_FULL_SYNC, function(args)
    local snapshots = args.snapshots
    local snapshot
    local i
    if snapshots == nil then snapshots = {} end
    if type(snapshots) ~= "table" then
        requestRosterRetry()
        return
    end
    -- Validate the complete batch before mutating client state. A malformed
    -- later row must not leave a partially applied full-sync response.
    for i = 1, #snapshots do
        if not isSnapshotRecord(snapshots[i]) then
            requestRosterRetry()
            return
        end
    end
    for i = 1, #snapshots do
        snapshot = snapshots[i]
        storeSnapshot(snapshot, true, true, "full_sync")
    end
    refreshClientBodyIdentityIndex()
end)

Internal.RegisterServerCommand(Const.CMD_ROSTER_SYNC_BEGIN, function(args)
    local syncID = rosterSyncID(args)
    if args.portraitProtocol ~= nil
        and (args.portraitProtocol ~= Const.ROSTER_PORTRAIT_PROTOCOL
            or (ClientState.latestRosterRequestID and syncID ~= ClientState.latestRosterRequestID))
    then
        return
    end
    local expectedChunks = tonumber(args.chunkCount)
    local expectedTotal = tonumber(args.total)
    if expectedChunks == nil or expectedChunks < 0
        or expectedChunks ~= math.floor(expectedChunks)
        or (expectedTotal ~= nil and (
            expectedTotal < 0 or expectedTotal ~= math.floor(expectedTotal)
        ))
    then
        requestRosterRetry()
        return
    end
    ClientState.pendingRoster = {}
    ClientState.pendingRosterRevision = args.directoryRevision or 0
    ClientState.pendingRosterExpectedChunks = expectedChunks
    ClientState.pendingRosterExpectedTotal = expectedTotal
    ClientState.pendingRosterSyncID = syncID and tostring(syncID) or nil
    ClientState.pendingRosterPortraitProtocol = args.portraitProtocol
    ClientState.pendingRosterChunks = {}
    ClientState.pendingRosterChunkRecords = {}
    ClientState.pendingRosterReceivedTotal = 0
end)

Internal.RegisterServerCommand(Const.CMD_ROSTER_SYNC_CHUNK, function(args)
    local syncID = rosterSyncID(args)
    if ClientState.pendingRosterSyncID
        and tostring(syncID or "") ~= ClientState.pendingRosterSyncID
    then
        return
    end
    local chunkIndex = tonumber(args.chunkIndex)
    local expectedChunks = tonumber(ClientState.pendingRosterExpectedChunks)
    local snapshotIDs = {}
    local snapshot
    local i
    if not ClientState.pendingRoster
        or (ClientState.pendingRosterSyncID ~= nil
            and tostring(syncID or "") ~= ClientState.pendingRosterSyncID)
        or (args.directoryRevision ~= nil
            and tostring(args.directoryRevision)
                ~= tostring(ClientState.pendingRosterRevision or ""))
        or (args.chunkCount ~= nil and tonumber(args.chunkCount) ~= expectedChunks)
        or not chunkIndex or chunkIndex ~= math.floor(chunkIndex)
        or not expectedChunks or chunkIndex < 1 or chunkIndex > expectedChunks
        or ClientState.pendingRosterChunks[chunkIndex] ~= nil
        or type(args.snapshots) ~= "table"
    then
        requestRosterRetry()
        return
    end
    for i = 1, #(args.snapshots or {}) do
        snapshot = args.snapshots[i]
        local snapshotID
        if not isSnapshotRecord(snapshot) then
            requestRosterRetry()
            return
        end
        snapshotID = normalizeSnapshotID(snapshot.id)
        if not snapshotID or snapshotIDs[snapshotID]
            or ClientState.pendingRoster[snapshotID] ~= nil
        then
            requestRosterRetry()
            return
        end
        snapshotIDs[snapshotID] = true
        ClientState.pendingRoster[snapshotID] = snapshot
    end
    ClientState.pendingRosterChunks[chunkIndex] = true
    ClientState.pendingRosterChunkRecords[chunkIndex] = snapshotIDs
    ClientState.pendingRosterReceivedTotal =
        (tonumber(ClientState.pendingRosterReceivedTotal) or 0)
            + #args.snapshots
end)

Internal.RegisterServerCommand(Const.CMD_ROSTER_SYNC_END, function(args)
    local receivedChunks = 0
    local syncID = rosterSyncID(args)
    if ClientState.pendingRosterSyncID
        and tostring(syncID or "") ~= ClientState.pendingRosterSyncID
    then
        return
    end
    local expectedChunks = tonumber(ClientState.pendingRosterExpectedChunks) or 0
    local expectedTotal = tonumber(ClientState.pendingRosterExpectedTotal)
    local receivedTotal = tonumber(ClientState.pendingRosterReceivedTotal) or 0
    local committed = {}
    local current = ClientState.snapshots or {}
    local incomingRevision = tonumber(ClientState.pendingRosterRevision) or 0
    local currentRevision = tonumber(ClientState.rosterRevision) or 0
    local id
    local incoming
    for _, _ in pairs(ClientState.pendingRosterChunks or {}) do
        receivedChunks = receivedChunks + 1
    end
    if not ClientState.pendingRoster
        or args.portraitProtocol ~= ClientState.pendingRosterPortraitProtocol
        or (args.portraitProtocol and ClientState.latestRosterRequestID
            and syncID ~= ClientState.latestRosterRequestID)
        or (ClientState.pendingRosterSyncID ~= nil
            and tostring(syncID or "") ~= ClientState.pendingRosterSyncID)
        or (args.directoryRevision ~= nil
            and tostring(args.directoryRevision)
                ~= tostring(ClientState.pendingRosterRevision or ""))
        or (args.chunkCount ~= nil and tonumber(args.chunkCount) ~= expectedChunks)
        or (args.total ~= nil and tonumber(args.total) ~= expectedTotal)
        or incomingRevision < currentRevision
        or receivedChunks ~= expectedChunks
        or (expectedTotal ~= nil and receivedTotal ~= expectedTotal)
    then
        requestRosterRetry()
        return
    end

    -- A full sync is a snapshot of an earlier point in time. Preserve a
    -- newer per-record update that arrived while its chunks were in flight.
    for id, incoming in pairs(ClientState.pendingRoster) do
        if isStaleSnapshot(current[id], incoming) then
            committed[id] = current[id]
        else
            committed[id] = incoming
        end
        ClientState.rosterEntryRevisions = ClientState.rosterEntryRevisions or {}
        if (tonumber(ClientState.rosterEntryRevisions[id]) or 0) < incomingRevision then
            ClientState.rosterEntryRevisions[id] = incomingRevision
        end
    end
    if PNC.Client.ResetRosterPortraits then PNC.Client.ResetRosterPortraits() end
    ClientState.snapshots = committed
    ClientState.domainRevisions = {}
    ClientState.lastRepairRequestAt = {}
    ClientState.characterPayloads = {}
    ClientState.rosterRevision = incomingRevision
    clearPendingRoster()
    invalidateMapTravelCache()
    refreshClientBodyIdentityIndex()
end)
end
require "PNC/Networking/PNC_ClientRosterCommands_Deltas"

if PNC.Const.CMD_ROSTER_PORTRAIT then
do -- [folded from PNC_ClientRosterPortraits]
local Codec = require "PNC/Core/Networking/PNC_RosterPortraitCodec"
local Patch = require "PNC/Core/Networking/PNC_RosterPortraitPatch"
local Client = PNC.Client
local Internal = Client.Internal
local State = PNC.Network.ClientState
local Const = PNC.Const
local Core = PNC.Core

local MAX_CLIENT_PORTRAITS = 64
local RETRY_MS = 2000
local MIN_REQUEST_SPACING_MS = 100

local entries = {}
local size = 0
local lastRequestAt

function Client.ResetRosterPortraits()
    entries = {}
    size = 0
    lastRequestAt = nil
end

function Client.ForgetRosterPortrait(id)
    if entries[id] then
        entries[id] = nil
        size = size - 1
    end
end

local function reserve(id)
    if entries[id] then return entries[id] end
    if size >= MAX_CLIENT_PORTRAITS then
        local oldestID, oldest
        for otherID, entry in pairs(entries) do
            if not oldest or entry.usedAt < oldest.usedAt then
                oldestID, oldest = otherID, entry
            end
        end
        Client.ForgetRosterPortrait(oldestID)
    end
    local entry = {}
    entries[id] = entry
    size = size + 1
    return entry
end

local function matches(a, b)
    return type(a) == "table" and type(b) == "table"
        and type(a.incarnation) == "string" and a.incarnation == b.incarnation
        and type(a.revision) == "number" and a.revision == b.revision
end

function Client.GetRosterPortrait(id)
    local snapshot = State.snapshots[id]
    local ref = snapshot and snapshot.portraitRef
    if type(ref) ~= "table" or snapshot.deathMarker then
        return snapshot and snapshot.portrait or nil
    end
    local entry = entries[id]
    local now = Core.Now()
    local displayed, displayRevision
    if entry then
        entry.usedAt = now
        if matches(entry.portraitReference, ref) then
            displayed, displayRevision = entry.portrait, entry.displayRevision
            if displayed and (not entry.expiresAt or now < entry.expiresAt) then
                return displayed, displayRevision
            end
        end
        if matches(entry.reference, ref) and entry.requestAt
            and now - entry.requestAt < RETRY_MS
        then
            return displayed, displayRevision
        end
    end
    local player = Internal.GetPlayer()
    local transport = (PsychopatzCore and PsychopatzCore.Transport)
        or require "PsychopatzCore/Runtime/PC_Transport"
    if not player or not transport or not transport.CanSendToAuthority(Const.MODULE, Const.CMD_REQUEST_ROSTER_PORTRAIT)
        or (lastRequestAt and now - lastRequestAt < MIN_REQUEST_SPACING_MS)
    then
        return displayed, displayRevision
    end
    entry = reserve(id)
    entry.usedAt, entry.reference = now, ref
    entry.requestID = Internal.RequestID("roster-portrait")
    entry.requestAt, lastRequestAt = now, now
    local base = entry.portraitReference
    local baseRevision = base and base.incarnation == ref.incarnation
        and type(base.revision) == "number" and base.revision + 1 == ref.revision
        and not entry.expiresAt and base.revision or nil
    transport.SendToAuthority(Const.MODULE, Const.CMD_REQUEST_ROSTER_PORTRAIT, {
        id = id, incarnation = ref.incarnation, requestID = entry.requestID,
        baseRevision = baseRevision, targetRevision = ref.revision,
        forceResolved = entry.forceResolved or nil,
    }, player)
    return displayed, displayRevision
end

Internal.RegisterServerCommand(Const.CMD_ROSTER_PORTRAIT, function(args)
    local entry = entries[args.id]
    local snapshot = State.snapshots[args.id]
    if not entry or not entry.requestID or entry.requestID ~= args.requestID
        or not snapshot or snapshot.deathMarker
        or not matches(snapshot.portraitRef, args.portraitRef)
        or not matches(entry.reference, args.portraitRef)
    then
        return
    end
    local portrait = args.portrait
    local patch = args.portraitPatch
    if patch ~= nil then
        local base = entry.portraitReference
        if type(patch) == "table" and patch.protocol == Patch.Protocol
            and entry.forceResolved ~= true
            and base and base.incarnation == args.portraitRef.incarnation
            and patch.baseRevision == base.revision
            and patch.targetRevision == args.portraitRef.revision
            and base.revision + 1 == patch.targetRevision
        then
            portrait = Patch.Apply(entry.portrait, patch.changes)
        else
            portrait = nil
        end
    elseif args.portraitCodec == Codec.Fingerprint then
        portrait = Codec.Unpack(args.packedPortrait)
    end
    if not Codec.ValidateResolved(portrait) then
        if not entry.forceResolved then entry.requestAt = nil end
        entry.forceResolved = true
        entry.requestID = nil
        return
    end
    entry.forceResolved = nil
    entry.portraitReference = args.portraitRef
    entry.displayRevision = args.portraitRef.incarnation .. ":" .. tostring(args.portraitRef.revision)
    if args.transient == true then
        entry.displayRevision = entry.displayRevision .. ":" .. entry.requestID
    end
    entry.requestID = nil
    entry.portrait = portrait
    entry.expiresAt = args.transient == true and Core.Now() + RETRY_MS or nil
end)

if Events and Events.OnDisconnect then
    Events.OnDisconnect.Add(function()
        Client.ResetRosterPortraits()
        State.latestRosterRequestID = nil
        State.rosterRevision = 0
        State.rosterEntryRevisions = {}
        State.snapshots = {}
        State.characterPayloads = {}
        State.inventoryResyncPending = {}
        State.pendingCharacterInventoryRequest = nil
        Internal.ClearPendingRoster()
    end)
end
end
end
