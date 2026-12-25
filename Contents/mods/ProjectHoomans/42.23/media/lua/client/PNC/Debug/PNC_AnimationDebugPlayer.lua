local PC_RuntimeRole = require "PsychopatzCore/Runtime/PC_RuntimeRole"
require "PNC/Debug/PNC_AnimationDebugCatalog"

PNC = PNC or {}
PNC.AnimationDebugPlayer = PNC.AnimationDebugPlayer or {}

local Player = PNC.AnimationDebugPlayer
local Internal = Player.Internal or {}
Player.Internal = Internal
local Catalog = PNC.AnimationDebugCatalog
local Core = PNC.Core
local Animation = PNC.Animation
local staleActiveAtLoad = Player.active
local Equipment = {}
local Track = {}
local Conditions = {}

-- Direct body:PlayAnim* calls are part of the earlier ILuaGameCharacter
-- surface. Build 42's model path is driven by AnimationPlayer tracks, so the
-- debugger uses that path when it is exposed and retains the earlier call as a
-- compatibility fallback for older bodies/test doubles.
Player.holdPose = Player.holdPose ~= false
Player.forceRanged = Player.forceRanged == true

local SELECTOR_ADAPTERS = {
    targetseentime = {
        get = function(body)
            return body.getTargetSeenTime
                and body:getTargetSeenTime()
                or 0
        end,
        set = function(body, value)
            if body.setTargetSeenTime then
                body:setTargetSeenTime(tonumber(value) or 0)
            end
        end,
    },
    playerattackposition = {
        get = function(body)
            return body.getPlayerAttackPosition
                and tostring(body:getPlayerAttackPosition() or "")
                or ""
        end,
        set = function(body, value)
            if body.setPlayerAttackPosition then
                body:setPlayerAttackPosition(tostring(value or ""))
            end
        end,
    },
    hitforce = {
        get = function(body)
            return body.getHitForce
                and body:getHitForce()
                or 0
        end,
        set = function(body, value)
            if body.setHitForce then
                body:setHitForce(tonumber(value) or 0)
            end
        end,
    },
    hitreaction = {
        get = function(body)
            return body.getHitReaction
                and tostring(body:getHitReaction() or "")
                or ""
        end,
        set = function(body, value)
            if body.setHitReaction then
                body:setHitReaction(tostring(value or ""))
            end
        end,
    },
    sitonground = {
        get = function(body)
            return body.isSitOnGround
                and body:isSitOnGround() == true
                or false
        end,
        set = function(body, value)
            if body.setSitOnGround then
                body:setSitOnGround(value == true)
            end
        end,
    },
    frombehind = {
        get = function(body)
            return body.isHitFromBehind
                and body:isHitFromBehind() == true
                or false
        end,
        set = function(body, value)
            if body.setHitFromBehind then
                body:setHitFromBehind(value == true)
            end
        end,
    },
    fallonfront = {
        get = function(body)
            return body.isFallOnFront
                and body:isFallOnFront() == true
                or false
        end,
        set = function(body, value)
            if body.setFallOnFront then
                body:setFallOnFront(value == true)
            end
        end,
    },
}

-- These selectors are computed from engine state and have no safe public
-- setter. Writing them through setVariable produces warning spam and still
-- cannot make the corresponding XML branch true.
local READ_ONLY_SELECTORS = {
    bclient = true,
    bhastarget = true,
    bistargetissmallvehicle = true,
    bpassengerexposed = true,
    intrees = true,
    issitting = true,
    previousstate = true,
    waseating = true,
}

local function nowMillis()
    return Core and Core.Now and Core.Now() or 0
end

local function topologyName()
    if PC_RuntimeRole.IsClient() then return "multiplayer client" end
    if PC_RuntimeRole.IsServer() then return "dedicated server" end
    return "singleplayer"
end

local function bodyID(body)
    local modData = body
        and body.getModData
        and body:getModData()
        or nil
    return tostring(modData and modData.PNC_UUID or "")
end

local function getBodyFromPresence(npcId)
    local sync = PNC.ClientPresenceSync
    local id = tostring(npcId or "")
    if id == "" or not sync then return nil end
    if sync.BodyByID and sync.BodyByID[id] then
        return sync.BodyByID[id]
    end
    if sync.BodyByLease then
        for _, body in pairs(sync.BodyByLease) do
            if bodyID(body) == id then return body end
        end
    end
    return nil
end

function Player.ResolveBody(npcId, fallback)
    local requestedID = tostring(npcId or "")
    local fallbackID = bodyID(fallback)
    if fallback
        and (not fallback.isDead or fallback:isDead() ~= true)
        and (
            requestedID == ""
            or fallbackID == ""
            or fallbackID == requestedID
        )
    then
        return fallback
    end
    return getBodyFromPresence(npcId)
end

local function findBumpType(entry)
    if not entry or entry.state ~= "bumped" then return nil end
    for _, condition in ipairs(entry.conditions or {}) do
        if condition.name == "BumpType"
            and condition.kind == "STRING"
            and condition.value
            and condition.value ~= ""
        then
            return tostring(condition.value)
        end
    end
    return nil
end

local function invoke(target, methodName, ...)
    local method
    local ok
    local first
    local second
    if not target then return false, nil, "missing_target" end
    method = target[methodName]
    if type(method) ~= "function" then
        return false, nil, "missing_method:" .. tostring(methodName)
    end
    ok, first, second = pcall(method, target, ...)
    if not ok then return false, nil, tostring(first) end
    return true, first, second
end

local function readValue(target, methodName, ...)
    local ok
    local value
    ok, value = invoke(target, methodName, ...)
    return ok and value or nil
end

local function writeField(target, fieldName, value)
    if not target then return false end
    return pcall(function() target[fieldName] = value end)
end

function Player.CanPipeline(entry)
    return findBumpType(entry) ~= nil
end

function Player.GetPlaybackRoute(entry)
    if Player.CanPipeline(entry) then
        return "PNC BumpType → XML node"
    end
    if entry and entry.playable then
        return "resolved selectors + native animation track"
    end
    return "selectors only (no direct clip)"
end

function Player.GetEntryNote(entry)
    local state = tostring(entry and entry.state or "")
    if state == "attack" or state == "attack-network" then
        return "Zombie bite-graph guard; this PNC node intentionally uses an idle/aim clip. NPC weapon swings are under bumped."
    end
    if Player.CanPipeline(entry) then
        return "Engine XML playback through the same BumpType route used by live NPC actions."
    end
    return "Preview applies writable selectors, then owns a native animation track. Hold mode freezes its final frame."
end

local function isPipelineMode(mode)
    return mode == "pipeline" or mode == "xml_pipeline"
end

function Player.GetCatalog()
    return Catalog
end

Player.Internal = Player.Internal or {}
Player.Internal.Equipment = Equipment
Player.Internal.Track = Track
Player.Internal.Conditions = Conditions
Player.Internal.SELECTOR_ADAPTERS = SELECTOR_ADAPTERS
Player.Internal.READ_ONLY_SELECTORS = READ_ONLY_SELECTORS
Player.Internal.Animation = Animation
Player.Internal.invoke = invoke
Player.Internal.readValue = readValue
Player.Internal.writeField = writeField
Player.Internal.nowMillis = nowMillis
Player.Internal.topologyName = topologyName
Player.Internal.bodyID = bodyID
Player.Internal.findBumpType = findBumpType
Player.Internal.isPipelineMode = isPipelineMode
require "PNC/Debug/PNC_AnimationDebugPlayer_Conditions"
require "PNC/Debug/PNC_AnimationDebugPlayer_Track"
require "PNC/Debug/PNC_AnimationDebugPlayer_Equipment"
require "PNC/Debug/PNC_AnimationDebugPlayer_Playback"
require "PNC/Debug/PNC_AnimationDebugPlayer_Runtime"

-- Lua reloads retain the PNC namespace. Recover a preview interrupted by an
-- earlier debugger break so it cannot keep snapshot animation ownership.
if staleActiveAtLoad and Player.active == staleActiveAtLoad then
    Player.Stop("module_reload")
end

return Player
