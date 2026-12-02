local T = require "tests/support/test"

T.load("tests/pnc_npc_foundation_parity_baseline_smoke.lua")
T.load("ProjectHoomans", "shared", "PNC/Core/Travel/PNC_Travel.lua")
T.load("ProjectHoomans", "shared", "PNC/Core/Relationships/PNC_RelationshipTypes.lua")
T.load("ProjectHoomans", "shared", "PNC/Core/Relationships/PNC_RelationshipConstants.lua")
T.load("ProjectHoomans", "shared", "PNC/Core/Persistence/PNC_Persistence_CoreSocial.lua")
T.load("ProjectHoomans", "server", "PNC/Social/RelationshipService/PNC_RelationshipService_Context.lua")
T.load("ProjectHoomans", "server", "PNC/Social/RelationshipService/PNC_RelationshipService_Commit.lua")
T.load("ProjectHoomans", "server", "PNC/Social/RelationshipService/PNC_RelationshipService_Queries.lua")
T.load("ProjectHoomans", "server", "PNC/Server/Server/PNC_Server_TickRegistry.lua")

local CoreActors = require "PsychopatzCore/Actors/PsychopatzActors"
local Adapter = PNC.Persistence.CoreSocial

-- 1. Unified CoreSocial incremental sync preserves foreign DynamicTrading
--    extensions, avoids bumping untouched edges, and detects Core drift.
local registry = CoreActors.NewRegistry()
PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Actors = CoreActors
PsychopatzCore.Actors.DefaultRegistry = registry

local actor = assert(registry:Create({
    actorId = "actor:lagfix:trader",
    identitySeed = "seed-lagfix-trader",
    archetypeID = "trader.resident",
    providerLease = { leaseID = "lease:lagfix:1", provider = "DTAbstract", owner = "DynamicTrading" },
}))

local playerKey = "player:online:7"
local peerKey = "npc:peer_idle"
local committed = assert(registry:Commit(actor.actorId, {
    social = {
        relationships = {
            [playerKey] = {
                approval = 10,
                respect = 10,
                familiarity = 5,
                extensions = {
                    DynamicTrading = { totalTrades = 2, commercialReliability = 85 },
                    ProjectHoomans = { bond = { schemaVersion = 1, class = "none", stage = "none" } },
                },
            },
            [peerKey] = {
                approval = 25,
                respect = 20,
                familiarity = 15,
                extensions = {
                    ProjectHoomans = { bond = { schemaVersion = 1, class = "none", stage = "none" } },
                },
            },
        },
    },
}))

local rec = {
    id = "npc:lagfix:trader",
    coreActorID = actor.actorId,
    alive = true,
    runtime = {},
}
local okFrom = Adapter.SyncFromCore(rec, PsychopatzCore)
T.truthy(okFrom, "initial SyncFromCore succeeded")
local peerRevBefore = registry:Peek(actor.actorId).social.relationships[peerKey].revision

-- Single-edge Hoomans update on playerKey via incremental path
rec.social.relationships[playerKey].approval = 18
rec.social.relationships[playerKey].revision = (rec.social.relationships[playerKey].revision or 0) + 1
local okInc, incReason = Adapter.SyncToCore(rec, PsychopatzCore, {
    kind = "npc_social_exchange",
    targetKey = playerKey,
}, playerKey)
T.truthy(okInc, incReason)

local afterInc = registry:Peek(actor.actorId)
T.equal(afterInc.social.relationships[playerKey].approval, 18, "Core immediately reflects Hoomans approval update")
T.equal(afterInc.social.relationships[playerKey].extensions.DynamicTrading.totalTrades, 2, "DynamicTrading extension preserved")
T.equal(afterInc.social.relationships[peerKey].revision, peerRevBefore, "untouched peer edge revision was not needlessly bumped")

-- Simulate external DynamicTrading write advancing Core revision on playerKey
assert(registry:Commit(actor.actorId, {
    social = (function()
        local s = CoreActors.Social.NewState(afterInc.social)
        s.relationships[playerKey].approval = 30
        s.relationships[playerKey].extensions.DynamicTrading.totalTrades = 3
        s.relationships[playerKey].revision = (s.relationships[playerKey].revision or 0) + 1
        s.revision = (s.revision or 0) + 1
        return s
    end)(),
}))

-- Next Hoomans update on peerKey detects Core drift and pulls DT's update into rec.social!
rec.social.relationships[peerKey].approval = 28
rec.social.relationships[peerKey].revision = (rec.social.relationships[peerKey].revision or 0) + 1
local okDrift, driftReason = Adapter.SyncToCore(rec, PsychopatzCore, {
    kind = "npc_social_exchange",
    targetKey = peerKey,
}, peerKey)
T.truthy(okDrift, driftReason)
T.equal(rec.social.relationships[playerKey].approval, 30, "Hoomans picks up external DynamicTrading Core update on drift")
T.equal(registry:Peek(actor.actorId).social.relationships[playerKey].extensions.DynamicTrading.totalTrades, 3, "DT totalTrades remains intact")
T.equal(registry:Peek(actor.actorId).social.relationships[peerKey].approval, 28, "Hoomans peerKey update committed to Core")

-- 2. TickRegistry deferrable pump defers under tick budget pressure and never starves
local TickRegistry = PNC.Server.TickRegistry
TickRegistry.Unregister("test_deferrable_pump")
local deferRuns = 0
TickRegistry.Register("test_deferrable_pump", {
    phase = "finish",
    priority = 99,
    deferrable = true,
    pump = function()
        deferRuns = deferRuns + 1
    end,
})
for tick = 1, 4 do
    TickRegistry.PumpPhase("finish", 1000 + tick * 16, nil, function() return true end)
end
T.equal(deferRuns, 0, "deferrable pump deferred for 4 consecutive over-budget ticks")
TickRegistry.PumpPhase("finish", 1000 + 5 * 16, nil, function() return true end)
T.equal(deferRuns, 1, "deferrable pump executes on 5th tick to prevent starvation")
TickRegistry.Unregister("test_deferrable_pump")

T.finish("pnc_server_lag_budget_and_unified_social_smoke")
