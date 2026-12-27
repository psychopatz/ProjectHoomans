--[[
    PNC Perception
    Stable entry point for target history, visibility, hostile scanning, and
    high-level target resolution providers.
]]

PNC = PNC or {}
PNC.Perception = PNC.Perception or {}
PNC.Perception.Internal = PNC.Perception.Internal or {}

local Perception = PNC.Perception
local Core = PNC.Core or {}
local Const = PNC.Const or {}
local Spatial = PNC.SpatialIndex
local Diagnostics = PNC.PerformanceScalingDiagnostics

Perception.CandidateCache = Perception.CandidateCache or {}
Perception.CandidateCacheKeys = Perception.CandidateCacheKeys or {}

local function isIsoZombieBody(body)
    if not body then return false end
    if type(instanceof) == "function" then
        return instanceof(body, "IsoZombie")
    end
    return type(body.isZombie) == "function"
        and body:isZombie() == true
end

-- The engine represents a materialized Hoomans NPC with an IsoZombie shell.
-- Target kind must therefore be decided by ownership/registry state, not by
-- the Java class alone. This is the shared boundary for perception, recent
-- threat recovery, and combat authorization.
function Perception.IsActualZombieBody(body)
    local registry
    if not isIsoZombieBody(body) then return false end
    local modData = body.getModData and body:getModData() or nil
    if modData and (modData.PNC_Owner == "ProjectHoomans"
        or modData.PNC_NPC == true
        or modData.PNC_PersistedShell == true
        or (modData.PNC_UUID ~= nil and modData.PNC_BodyKind == "live"))
    then
        return false
    end
    if Core and type(Core.IsManagedNPCBody) == "function"
        and Core.IsManagedNPCBody(body) == true
    then
        return false
    end
    registry = PNC.Registry
    if registry and type(registry.FindRecordByZombie) == "function" then
        -- Skip the second getModData() call on ordinary zombies when using
        -- the canonical UUID-based Registry.FindRecordByZombie implementation.
        if registry.FindRecordByZombie ~= registry._canonicalFindRecordByZombie
            or (modData and modData.PNC_UUID ~= nil)
        then
            if registry.FindRecordByZombie(body) ~= nil then
                return false
            end
        end
    end
    return true
end

function Perception.IsActualZombieTarget(target)
    local body
    if type(target) ~= "table" or target.kind ~= "zombie" then
        return false
    end
    body = target.zombie or target.worldObject
    if not body and target.zombieId
        and type(Perception.FindZombieByID) == "function"
    then
        body = Perception.FindZombieByID(target.zombieId)
    end
    return Perception.IsActualZombieBody(body)
end

local function candidateNow(value)
    if value ~= nil then return tonumber(value) or 0 end
    if Core and type(Core.Now) == "function" then
        return Core.Now()
    end
    return 0
end

local okCoreCache, CorePerceptionCache = pcall(require, "PsychopatzCore/World/PsychopatzPerceptionCache")
if not okCoreCache or type(CorePerceptionCache) ~= "table" then CorePerceptionCache = nil end

if CorePerceptionCache then
    if type(CorePerceptionCache.RegisterCandidateProvider) == "function" then
        CorePerceptionCache.RegisterCandidateProvider("projecthoomans.spatial_index", function(x, y, radius, outBuffer)
            local sp = PNC.SpatialIndex
            if sp and type(sp.QueryZombies) == "function" then
                return sp.QueryZombies(x, y, radius, outBuffer)
            end
            return nil
        end, 100)
    end
    if type(CorePerceptionCache.RegisterEntityClassifier) == "function" then
        CorePerceptionCache.RegisterEntityClassifier("projecthoomans.entity_classifier", function(candidate, ctx)
            if not candidate then return "ignore" end
            if Perception.IsActualZombieBody(candidate) then
                return "zombie"
            end
            local registry = PNC.Registry
            local candRec = registry and type(registry.FindRecordByZombie) == "function"
                and registry.FindRecordByZombie(candidate) or nil
            if candRec then
                local speakerID = type(ctx) == "table" and ctx.speakerID or nil
                if speakerID and tostring(candRec.id or "") == tostring(speakerID) then
                    return "ignore"
                end
                local speakerRec = type(ctx) == "table" and ctx.speakerRecord or nil
                local rels = PNC.Relationships
                if speakerRec and rels and type(rels.AreNPCsEnemies) == "function"
                    and rels.AreNPCsEnemies(speakerRec, candRec) == true
                then
                    return "hostile_npc"
                end
                if candRec.hostileToPlayer == true
                    or (type(candRec.hostility) == "table" and candRec.hostility.attackPlayers == true)
                then
                    return "hostile_npc"
                end
                return "friendly_npc"
            end
            local md = candidate.getModData and candidate:getModData() or nil
            local managedID = md and md.PNC_UUID or nil
            if managedID then
                local snaps = PNC.Network and PNC.Network.ClientState and PNC.Network.ClientState.snapshots or nil
                local snap = snaps and snaps[tostring(managedID)] or nil
                if snap and type(snap.hostility) == "table" and snap.hostility.attackPlayers == true then
                    return "hostile_npc"
                end
                return "friendly_npc"
            end
            return "zombie"
        end, 100)
    end
end

-- The spatial index remains the storage/query primitive. Delegates directly to
-- PsychopatzCore.PerceptionCache so ProjectHoomans, DynamicTrading, SquadStage,
-- DangerGuard, and future mods share ONE single zero-alloc candidate cache.
function Perception.GetZombieCandidatesAt(
    x,
    y,
    z,
    radius,
    cacheKey,
    ttl,
    reuseDistance,
    now
)
    local ttlVal = math.max(
        0,
        tonumber(ttl) or tonumber(Const.PERCEPTION_CANDIDATE_CACHE_MS) or 100
    )
    local nowVal = candidateNow(now)
    if CorePerceptionCache and type(CorePerceptionCache.GetZombieCandidatesAt) == "function" then
        local candidates, hit = CorePerceptionCache.GetZombieCandidatesAt(
            x, y, z, radius, cacheKey, ttlVal, reuseDistance, nowVal
        )
        if Diagnostics and Diagnostics.Increment then
            Diagnostics.Increment(hit and "Perception.CandidateSnapshot.CacheHits"
                or "Perception.CandidateSnapshot.Queries")
        end
        return candidates, hit
    end
    if not Spatial or type(Spatial.QueryZombies) ~= "function" then
        return {}, false
    end
    return Spatial.QueryZombies(tonumber(x) or 0, tonumber(y) or 0, math.max(0, tonumber(radius) or 0)) or {}, false
end

require "PNC/Core/Perception/PNC_Perception/ThreatHistory"
require "PNC/Core/Perception/PNC_Perception/Visibility"
require "PNC/Core/Perception/PNC_Perception/ActorSearch"
require "PNC/Core/Perception/PNC_Perception/NPCThreatAlert"
require "PNC/Core/Perception/PNC_Perception/AllyThreatEligibility"
require "PNC/Core/Perception/PNC_Perception/AllyThreatMeta"
require "PNC/Core/Perception/PNC_Perception/AllyThreatSkirmish"
require "PNC/Core/Perception/PNC_Perception/AllyThreatTargets"
require "PNC/Core/Perception/PNC_Perception/AllyThreatAlert"
require "PNC/Core/Perception/PNC_Perception/AllyThreatPublish"
require "PNC/Core/Perception/PNC_Perception/ZombieSearch"
require "PNC/Core/Perception/PNC_Perception/ImmediateEnemy"
require "PNC/Core/Perception/PNC_Perception/ImmediateThreat"
require "PNC/Core/Perception/PNC_Perception/ZombieRanking"
require "PNC/Core/Perception/PNC_Perception/OwnerDefense"
require "PNC/Core/Perception/PNC_Perception/Resolvers"
require "PNC/Core/Perception/PNC_Perception/TerritoryPerception"
