-- Domain registration: UI. Ordered startup only; no gameplay policy.
local PC_Util = require "PsychopatzCore/Collections/PC_Util"
do -- [folded from PNC_NPCSelection]
--[[
    PNC NPC Selection
    Owns cursor-near NPC collection and entry building for the shared context
    hub so multiple NPCs can be selected from one world-click.
]]

PNC = PNC or {}
PNC.NPCSelection = PNC.NPCSelection or {}

require "PNC/Knowledge/PNC_NPCIdentityPresentation"

local Selection = PNC.NPCSelection
local Const = PNC.Const
local Registry = PNC.Registry
local ClientState = PNC.Network and PNC.Network.ClientState or nil
local Identity = PNC.NPCIdentityPresentation

local function getWorldSquare(worldObjects)
    local i
    local object
    if type(worldObjects) ~= "table" then
        return nil
    end
    for i = 1, #worldObjects do
        object = worldObjects[i]
        if object and object.getSquare and object:getSquare() then
            return object:getSquare()
        end
    end
    return nil
end

local function buildEntry(zombie, record, snapshot, referenceX, referenceY)
    local x = zombie and zombie.getX and zombie:getX() or snapshot and tonumber(snapshot.x) or record and tonumber(record.x) or 0
    local y = zombie and zombie.getY and zombie:getY() or snapshot and tonumber(snapshot.y) or record and tonumber(record.y) or 0
    local refX = tonumber(referenceX) or x
    local refY = tonumber(referenceY) or y
    local debugState = snapshot and snapshot.debugState or nil
    return {
        zombie = zombie,
        record = record,
        snapshot = snapshot,
        id = record and record.id or snapshot and snapshot.id or zombie and zombie.getModData and zombie:getModData().PNC_UUID or nil,
        name = Identity.GetName(snapshot or record or {
            id = zombie and zombie.getModData
                and zombie:getModData().PNC_UUID or nil,
        }),
        archetypeLabel = record and record.archetypeLabel or snapshot and snapshot.archetypeLabel or "NPC",
        debugRecording = record and record.runtime and record.runtime.debug == true
            or debugState and debugState.debugEnabled == true
            or false,
        x = x,
        y = y,
        z = zombie and zombie.getZ and zombie:getZ() or snapshot and tonumber(snapshot.z) or record and tonumber(record.z) or 0,
        distSq = ((x - refX) * (x - refX)) + ((y - refY) * (y - refY)),
    }
end

function Selection.BuildEntry(
    zombie,
    record,
    snapshot,
    referenceX,
    referenceY
)
    return buildEntry(
        zombie,
        record,
        snapshot,
        referenceX,
        referenceY
    )
end

function Selection.GetWorldSquare(worldObjects)
    return getWorldSquare(worldObjects)
end

local function _compareSort1(left, right)
    if left.distSq ~= right.distSq then
        return left.distSq < right.distSq
    end
    return tostring(left.name) < tostring(right.name)
end

function Selection.CollectNearbyNPCs(player, worldObjects, radius)
    local square = getWorldSquare(worldObjects)
    local entries = {}
    local seen = {}
    local maxDistSq = (tonumber(radius) or 3.0) * (tonumber(radius) or 3.0)
    local referenceX = square and (square:getX() + 0.5) or nil
    local referenceY = square and (square:getY() + 0.5) or nil
    local function pushEntry(zombie, record, snapshot)
        local entry
        local id = record and record.id or snapshot and snapshot.id or zombie and zombie.getModData and zombie:getModData().PNC_UUID or nil
        if not id or seen[id] then
            return
        end
        entry = buildEntry(zombie, record, snapshot, referenceX, referenceY)
        if entry.distSq <= maxDistSq then
            seen[id] = true
            entries[#entries + 1] = entry
        end
    end
    local function scanSquare(scanTarget)
        local movingObjects
        local index
        local zombie
        local record
        local modData
        local snapshot
        if not scanTarget then
            return
        end
        movingObjects = scanTarget.getMovingObjects and scanTarget:getMovingObjects() or nil
        if not movingObjects then
            return
        end
        for index = 0, movingObjects:size() - 1 do
            zombie = movingObjects:get(index)
            if zombie and instanceof and instanceof(zombie, "IsoZombie") then
                record = Registry.FindRecordByZombie(zombie)
                modData = zombie.getModData and zombie:getModData() or nil
                snapshot = modData and modData.PNC_UUID
                    and ClientState.snapshots
                    and ClientState.snapshots[tostring(modData.PNC_UUID)]
                    or nil
                if record or snapshot or (modData and modData.PNC_UUID) then
                    pushEntry(zombie, record, snapshot or {
                        id = modData.PNC_UUID,
                        name = "PNC NPC",
                        archetypeLabel = "NPC",
                    })
                end
            end
        end
    end
    local id
    local snapshot
    local dx
    local dy
    local offsetX
    local offsetY

    if not player or not square then
        return entries, square
    end

    scanSquare(square)
    for offsetX = -1, 1 do
        for offsetY = -1, 1 do
            if not (offsetX == 0 and offsetY == 0) then
                scanSquare(getCell() and getCell():getGridSquare(square:getX() + offsetX, square:getY() + offsetY, square:getZ()) or nil)
            end
        end
    end

    for id, snapshot in pairs(ClientState and ClientState.snapshots or {}) do
        if snapshot and snapshot.presenceState == Const.PRESENCE_LIVE and snapshot.alive ~= false and not seen[id] then
            dx = (tonumber(snapshot.x) or 0) - (square:getX() + 0.5)
            dy = (tonumber(snapshot.y) or 0) - (square:getY() + 0.5)
            if ((dx * dx) + (dy * dy)) <= maxDistSq then
                pushEntry(nil, nil, snapshot)
            end
        end
    end

    PC_Util.sort(entries, _compareSort1)

    return entries, square
end
end
require "PNC/UI/Context/PNC_ContextHub"
require "PNC/UI/Context/PNC_StockpileAccessContext"
require "PNC/UI/Context/PNC_WorldObjectDesignationContext"
require "PNC/UI/Context/PNC_SinkCompanionContext"
require "PNC/UI/Context/PNC_BandageMenu"
require "PNC/UI/Context/PNC_DebugSpawnMenu"
require "PNC/UI/Knowledge/PNC_KnowledgePresentation"
do -- [folded from PNC_NPCDossierWindow]
-- Compatibility bridge for callers that used the former standalone dossier.
-- The dossier now belongs to the NPC Character Window's Dossier tab.

PNC = PNC or {}
PNC.NPCDossierUI = PNC.NPCDossierUI or {}

local Dossier = PNC.NPCDossierUI

function Dossier.Open(npcID)
    if PNC.CharacterWindow and PNC.CharacterWindow.OpenDossier then
        return PNC.CharacterWindow.OpenDossier(npcID)
    end
    return nil
end

function Dossier.ReceiveSnapshot(snapshot)
    if PNC.CharacterWindow and PNC.CharacterWindow.ReceiveKnowledgeSnapshot then
        PNC.CharacterWindow.ReceiveKnowledgeSnapshot(snapshot)
    end
    if PNC.Conversation and PNC.Conversation.ReceiveKnowledgeSnapshot then
        PNC.Conversation.ReceiveKnowledgeSnapshot(snapshot)
    end
end

function Dossier.ReceiveDebugSnapshot(snapshot)
    if snapshot and snapshot.npcID and PNC.Client and PNC.Client.RequestNPCKnowledge then
        PNC.Client.RequestNPCKnowledge(snapshot.npcID)
    end
end
end