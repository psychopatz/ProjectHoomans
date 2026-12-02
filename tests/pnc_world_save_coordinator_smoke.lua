local T = require "tests/support/test"

local SERVER = T.path("ProjectHoomans", "server", "PNC/")

local saveHook
local globalSaves = 0
local calls = {}

Events = {
    OnSave = {
        Add = function(callback)
            T.equal(saveHook, nil, "one coordinated save hook")
            saveHook = callback
        end,
    },
}
GlobalModData = {
    save = function() globalSaves = globalSaves + 1 end,
}

local function service(name)
    return {
        Dirty = true,
        Save = function(flushGlobal)
            T.equal(flushGlobal, false, name .. " defers global flush")
            calls[name] = (calls[name] or 0) + 1
            PNC[name].Dirty = false
            return true, "saved"
        end,
    }
end

PNC = {
    Storage = {
        FlushAll = function() globalSaves = globalSaves + 1 end,
    },
    Core = {
        DeepCopy = function(value) return value end,
        Now = function() return 1000 end,
        LogWarn = function(message) error(message) end,
    },
    PlayerCharacterTypes = {
        NormalizeRegistry = function(registry) return registry end,
    },
    Registry = {
        DirtyByID = { npc_one = true },
        DirtyDomains = { npc_one = { test = true } },
        DirectoryDirty = true,
        FlushDirty = function()
            calls.Registry = (calls.Registry or 0) + 1
            return 1
        end,
    },
}
PNC.PlayerCharacters = service("PlayerCharacters")
PNC.PlayerCharacters.Registry = { byUUID = {}, uuidAliases = {} }
PNC.NPCKnowledge = service("NPCKnowledge")
PNC.Factions = service("Factions")
PNC.Communities = service("Communities")
PNC.HoomansWorldView = service("HoomansWorldView")
PNC.SurvivorWorldExtensions = service("SurvivorWorldExtensions")
PNC.SurvivorWorldExtensions.Save = function(flushGlobal)
    T.equal(flushGlobal, false,
        "SurvivorWorldExtensions defers global flush")
    calls.SurvivorWorldExtensions =
        (calls.SurvivorWorldExtensions or 0) + 1
    PNC.SurvivorWorldExtensions.Dirty = false
    PNC.Factions.Dirty = false
    PNC.Communities.Dirty = false
    PNC.HoomansWorldView.Dirty = false
    return true, "saved"
end
PNC.WorldDiscovery = service("WorldDiscovery")
PNC.Conversation = { History = service("ConversationHistory") }
-- The generic mock looks services up directly on PNC.
PNC.ConversationHistory = PNC.Conversation.History

T.load(SERVER .. "Server/PNC_PersistenceCoordinator.lua")
T.equal(type(saveHook), "function", "coordinator registers world-save hook")

saveHook()

for _, name in ipairs({
    "PlayerCharacters", "NPCKnowledge",
    "SurvivorWorldExtensions", "WorldDiscovery",
    "ConversationHistory", "Registry",
}) do
    T.equal(calls[name], 1, name .. " saved once")
end
T.equal(calls.Factions, nil,
    "factions no longer own an active persistence write")
T.equal(calls.Communities, nil,
    "communities no longer own an active persistence write")
T.equal(calls.HoomansWorldView, nil,
    "abstract world no longer owns an active persistence write")
T.equal(globalSaves, 1, "all services share one GlobalModData flush")
T.finish("pnc_world_save_coordinator_smoke")

T.finish("pnc_world_save_coordinator_smoke")
