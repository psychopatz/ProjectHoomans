local BodyBinding = require "PNC/PresenceSync/PNC_MultiplayerBodyBinding_Runtime"
--[[
    PNC Client Presence Bodies
    Indexes replicated bodies and removes stale or duplicate local shells.
]]

PNC = PNC or {}
PNC.ClientPresenceSync = PNC.ClientPresenceSync or {}
PNC.ClientPresenceSync.Internal =
    PNC.ClientPresenceSync.Internal or {}

local Sync = PNC.ClientPresenceSync
local Internal = Sync.Internal
local Const = PNC.Const
local Network = PNC.Network
local ClientState = PNC.Network.ClientState
local Registry = require
    "PNC/PresenceSync/PNC_ClientPresenceBodies_Registry"
local Cleanup = require
    "PNC/PresenceSync/PNC_ClientPresenceBodies_Cleanup"

-- Conversation and presentation code may ask for a body before the registry
-- has been rebound on this client.  The presence scanner is still the
-- authoritative local-body index in that interval, so expose the same
-- lease/instance/UUID validation without making callers reach into Internal.
local function isLiveAttachedBody(body)
    if not body then return false end
    if body.isDead and body:isDead() == true then return false end
    if body.getCurrentSquare and body:getCurrentSquare() == nil then return false end
    return true
end

function Sync.RegisterBody(body, id, snapshot)
    if not body or id == nil then return false end
    local key = tostring(id)
    Sync.BodyByID = Sync.BodyByID or {}
    Sync.BodyByOnlineID = Sync.BodyByOnlineID or {}
    Sync.BodyByInstanceID = Sync.BodyByInstanceID or {}
    Sync.BodyByLease = Sync.BodyByLease or {}
    Sync.BodyByID[key] = body
    if PNC.ZombieUpdateDispatcher and PNC.ZombieUpdateDispatcher.RegisterManagedBody then
        PNC.ZombieUpdateDispatcher.RegisterManagedBody(body)
    end
    local modData = body.getModData and body:getModData() or nil
    local lease = (snapshot and snapshot.liveBodyLease)
        or (modData and modData.PNC_BodyLease) or nil
    if lease ~= nil then
        Sync.BodyByLease[key .. ":" .. tostring(lease)] = body
    end
    local onlineID = (snapshot and snapshot.liveBodyOnlineID)
        or (Network and Network.GetZombieOnlineID and Network.GetZombieOnlineID(body)) or nil
    if onlineID ~= nil then
        Sync.BodyByOnlineID[tostring(onlineID)] = body
    end
    local instanceID = (snapshot and snapshot.liveBodyInstanceID)
        or (body.getPersistentOutfitID and body:getPersistentOutfitID()) or nil
    if instanceID ~= nil and tostring(instanceID) ~= "" and tostring(instanceID) ~= "0" and tostring(instanceID) ~= "-1" then
        Sync.BodyByInstanceID[tostring(instanceID)] = body
    end
    return true
end

function Sync.UnregisterBody(body, id)
    if id ~= nil then
        local key = tostring(id)
        if Sync.BodyByID and (body == nil or Sync.BodyByID[key] == body) then
            Sync.BodyByID[key] = nil
        end
    end
    if body then
        if PNC.ZombieUpdateDispatcher and PNC.ZombieUpdateDispatcher.UnregisterManagedBody then
            PNC.ZombieUpdateDispatcher.UnregisterManagedBody(body)
        end
        local modData = body.getModData and body:getModData() or nil
        local uid = id or (modData and modData.PNC_UUID) or nil
        if uid ~= nil and modData and modData.PNC_BodyLease ~= nil and Sync.BodyByLease then
            local leaseKey = tostring(uid) .. ":" .. tostring(modData.PNC_BodyLease)
            if Sync.BodyByLease[leaseKey] == body then Sync.BodyByLease[leaseKey] = nil end
        end
    end
end

function Sync.ResolveBodyForNPC(id, snapshot)
    if PNC.Core.IsClientOnly() then
        snapshot = snapshot or (ClientState and ClientState.snapshots[tostring(id)])
        if not snapshot or tostring(snapshot.id) ~= tostring(id) then return nil end
        return BodyBinding.Resolve(snapshot)
    end
    local key = tostring(id or "")
    if key ~= "" then
        local authReg = PNC.Registry
        if authReg and authReg.GetLiveZombie then
            local direct = authReg.GetLiveZombie(key)
            if isLiveAttachedBody(direct) then
                Sync.RegisterBody(direct, key, snapshot)
                return direct
            end
        end
    end
    return Registry.ResolveForNPC(
        Sync,
        id,
        snapshot,
        ClientState and ClientState.snapshots or nil
    )
end

PNC.ClientPresenceBodies = Sync

local function refreshBodyMap(now)
    if PNC.Core.IsClientOnly() then
        BodyBinding.Sweep(now)
        return
    end
    local cell
    local zombieList
    local onlineID
    local instanceKey
    local scanInterval = tonumber(Const.CLIENT_BODY_SCAN_MS) or 750
    local id
    local snapshot
    local indexes
    if not getCell
        or now < ((tonumber(Sync.lastBodyScanAt) or 0) + (tonumber(Const.CLIENT_BODY_SCAN_UNRESOLVED_MS) or 200))
    then
        return
    end
    local unresolved = false
    local authReg = PNC.Registry
    for id, snapshot in pairs(ClientState and ClientState.snapshots or {}) do
        if snapshot and snapshot.interestDetailed ~= false
            and snapshot.presenceState == Const.PRESENCE_LIVE and snapshot.alive ~= false
        then
            local key = tostring(id)
            local cachedBody = authReg and authReg.GetLiveZombie
                and authReg.GetLiveZombie(key) or nil
            if isLiveAttachedBody(cachedBody) then
                Sync.RegisterBody(cachedBody, key, snapshot)
            else
                onlineID = snapshot.liveBodyOnlineID ~= nil and tostring(snapshot.liveBodyOnlineID) or nil
                instanceKey = snapshot.liveBodyInstanceID ~= nil and tostring(snapshot.liveBodyInstanceID) or nil
                local leaseKey = snapshot.liveBodyLease
                    and (key .. ":" .. tostring(snapshot.liveBodyLease)) or nil
                local existing = (leaseKey and Sync.BodyByLease[leaseKey])
                    or Sync.BodyByID[key]
                    or (onlineID and Sync.BodyByOnlineID[onlineID])
                    or (instanceKey and Sync.BodyByInstanceID[instanceKey])
                if not isLiveAttachedBody(existing) then
                    unresolved = true
                    scanInterval = tonumber(Const.CLIENT_BODY_SCAN_UNRESOLVED_MS) or 200
                    break
                end
            end
        end
    end
    if not unresolved then
        return
    end
    if now < ((tonumber(Sync.lastBodyScanAt) or 0) + scanInterval) then
        return
    end
    Sync.lastBodyScanAt = now
    indexes = Registry.CreateIndexes()
    Sync.BodyByID = indexes.byID
    Sync.BodyByOnlineID = indexes.byOnlineID
    Sync.BodyByInstanceID = indexes.byInstanceID
    Sync.BodyByLease = indexes.byLease
    cell = getCell()
    zombieList = cell and cell.getZombieList
        and cell:getZombieList() or nil
    Registry.Populate(
        indexes,
        zombieList,
        Network and Network.GetZombieOnlineID or nil
    )
end

function Sync.RefreshBodyMap(now)
    return refreshBodyMap(now)
end
Internal.RefreshBodyMap = Sync.RefreshBodyMap
Internal.ResolveSnapshotBody = function(snapshot)
    if PNC.Core.IsClientOnly() then return BodyBinding.Resolve(snapshot) end
    return Registry.ResolveSnapshotBody(Sync, snapshot)
end
Internal.PruneSnapshotDuplicates = Cleanup.PruneSnapshotDuplicates
Sync.RemoveBodyInstance = Cleanup.RemoveBodyInstance
