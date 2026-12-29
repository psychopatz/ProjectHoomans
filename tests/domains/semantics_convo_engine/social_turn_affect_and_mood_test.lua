-- Verifies ProjectHoomans PatienceTracker.ResolveMood delegates cleanly to
-- PsychopatzCore.Feeling + ConvoAtmosphere and interactive social turns sync
-- Core PAD + ConversationGist without SP double-counting.
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("semantics_convo_engine.social_turn_affect_and_mood", function()
    T.test("patience_resolve_mood_delegates_to_core_feeling_pad", function()
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
            { "ProjectHoomans", "common" },
            { "ProjectHoomans", "shared" },
        })
        local Feeling = require("PsychopatzCore/Actors/PsychopatzFeeling")
        local Patience = require("PNC/ConvoEngine/PatienceTracker")
        Feeling.Reset()
        Patience.Reset()

        local npc = { id = "ph_guard_1", personality = { aggression = 70, bravery = 65, forgiveness = 30 } }
        -- Baseline calm/physical stats still drive physical mood flags cleanly
        local mdBase = Patience.ResolveMood({ id = "ph_guard_1", needs = { boredom = 0.75 } })
        T.equal(mdBase.primary, "bored", "baseline physical boredom stays bored")

        -- Pushing severe PAD affect through Core Feeling immediately projects fed_up via PatienceTracker.ResolveMood
        Feeling.RecordStimulus(npc, "*", { actID = "VILE_HARASSMENT", worldAgeHours = 20.0 })
        Feeling.RecordStimulus(npc, "*", { actID = "VILE_HARASSMENT", offenseCount = 2, worldAgeHours = 20.1 })
        local mdAngry = Patience.ResolveMood(npc)
        T.equal(mdAngry.primary, "fed_up", "severe Core PAD projects fed_up through PatienceTracker.ResolveMood")
        T.equal(mdAngry.feelingFamily, "aversive", "exposes unified Core feelingFamily")
        T.truthy(type(mdAngry.pad) == "table" and mdAngry.pad.v <= -55, "exposes unified Core PAD vector")
    end)

    T.test("ph_commit_helper_syncs_core_pad_and_gist_once_per_turn", function()
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
            { "ProjectHoomans", "common" },
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "client" },
        })
        local Feeling = require("PsychopatzCore/Actors/PsychopatzFeeling")
        local SessionMemory = require("PsychopatzCore/ConvoEngine/ConvoSessionMemory")
        require("PsychopatzCore/ConvoEngine/TurnPipeline")
        local CommitHelper = require("PNC/ConvoEngine/Dialogue/Input_Lifecycle_Farewell")
        Feeling.Reset()
        SessionMemory.ResetAll()

        local view = {
            spec = { npcID = "ph_npc_sync" },
            session = { conversationID = "conv_1" },
            lastSemanticActionResult = { requestID = "req_99" },
        }
        local ctx = {
            npcID = "ph_npc_sync",
            playerKey = "player:patz",
            worldAgeHours = 12.0,
            relationship = { approval = -10, respect = -5, familiarity = 5, hostilityCount = 1 },
        }
        local result = {
            sequence = 1,
            ir = { intent = "INSULT", speechAct = "INSULT", slots = { insultSeverity = "moderate" } },
            decision = { branch = "HOSTILE_REMARK_RECEIVED" },
        }

        local res1 = CommitHelper.SyncCommittedSocialTurn(view, result, ctx, "you're pathetic")
        T.truthy(res1 ~= nil and res1.gist ~= nil, "PH commit sync creates ConversationGist")
        T.equal(res1.gist.offenseCount, 1, "first commit records offenseCount=1")
        T.equal(ctx.feelingFamily, "aversive", "context updated with unified Core feelingFamily")

        -- Re-calling with same requestID (SP client+server VM) deduplicates cleanly
        local res2 = CommitHelper.SyncCommittedSocialTurn(view, result, ctx, "you're pathetic")
        T.equal(res2.deduplicated, true, "same requestID deduplicates cleanly in SP")
        T.equal(SessionMemory.GetGist("ph_npc_sync", "player:patz").offenseCount, 1, "no double increment in SP")
    end)
end)

T.finish("semantics_convo_engine.social_turn_affect_and_mood")
