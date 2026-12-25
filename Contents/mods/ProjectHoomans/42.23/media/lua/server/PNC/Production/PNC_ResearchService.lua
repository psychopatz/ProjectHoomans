-- Stable production research service entry point.

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local PC_RuntimeRole = require "PsychopatzCore/Runtime/PC_RuntimeRole"
PNC = PNC or {}
PNC.ResearchService = PNC.ResearchService or {}
PNC.ResearchService.Commands = PNC.ResearchService.Commands or {}
PNC.ResearchService.Queries = PNC.ResearchService.Queries or {}

require "PNC/Production/PNC_WorkInputService"
-- [folded from PNC_ResearchService_Context.lua]
-- Shared research repository, event, and network helpers.
PNC = PNC or {}
PNC.ResearchService = PNC.ResearchService or {}
PNC.ResearchService.Internal = PNC.ResearchService.Internal or {}

local Service = PNC.ResearchService
local Repository = PNC.ResearchRepository
local RegistryRepository = PNC.KnowledgeRepository
local Registry = PNC.RecipeKnowledgeRegistry
local Definitions = PNC.ColonyResearchDefinitions

Service.Commands = Service.Commands or {}
Service.Queries = Service.Queries or {}
local EventsBus = PsychopatzCore and PsychopatzCore.Events
local EventTypes = PNC.EventTypes or {}

local function emit(eventType, payload)
    if eventType and EventsBus and EventsBus.emit then
        EventsBus.emit(eventType, payload)
    end
end

local function broadcast(colonyId, factionId, delta)
    delta.colonyId, delta.factionId = tostring(colonyId), tostring(factionId or "")
    if not PNC.Network or not PNC.Network.SendColonyKnowledgeDelta then return end
    if PC_RuntimeRole.IsServer() and getOnlinePlayers then
        local players = getOnlinePlayers()
        if players and type(players.size) == "function"
            and type(players.get) == "function"
        then
            for index = 0, players:size() - 1 do
                local player = players:get(index)
                local faction = PNC.Factions and PNC.Factions.GetPlayerFaction
                    and PNC.Factions.GetPlayerFaction(player) or nil
                if faction and tostring(faction.id) == delta.factionId then
                    PNC.Network.SendColonyKnowledgeDelta(player, delta)
                end
            end
        end
    elseif getSpecificPlayer then
        local player = getSpecificPlayer(0)
        if player then PNC.Network.SendColonyKnowledgeDelta(player, delta) end
    end
end

local function runtime(colonyId)
    Repository.Get(colonyId)
    return Repository.Runtime[tostring(colonyId or "")]
end

local Internal = Service.Internal
Internal.Emit = emit
Internal.Broadcast = broadcast
Internal.Runtime = runtime
require "PNC/Production/ResearchService/PNC_ResearchService_Knowledge"
require "PNC/Production/ResearchService/PNC_ResearchService_Queueing"
require "PNC/Production/ResearchService/PNC_ResearchService_Artifacts"
require "PNC/Production/ResearchService/PNC_ResearchService_Lifecycle"
require "PNC/Production/ResearchService/PNC_ResearchService_Snapshot"

return PNC.ResearchService
