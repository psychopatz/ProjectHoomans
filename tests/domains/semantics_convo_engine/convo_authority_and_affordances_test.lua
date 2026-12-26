-- Phase 4 regression tests for non-companion authority gating, in-character
-- command acknowledgments, post-turn affordance hygiene, and KnownWhenKeys registration.
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("semantics_convo_engine.convo_authority_and_affordances", function()
    T.test("response_catalog_registers_domain_known_when_keys", function()
        T.addPackagePaths()
        local Dialogue = require("PsychopatzCore/ConvoEngine/Dialogue")
        local Core = require("PNC/ConvoEngine/Dialogue/ResponseCatalog_Core")
        T.truthy(type(Core.CONDITION_FIELDS) == "table" and #Core.CONDITION_FIELDS > 0, "CONDITION_FIELDS defined")
        for _, k in ipairs({
            "lootCategory", "friendlyPushTier", "leaderGrief",
            "farewellSpeaker", "medicalBandageStatus", "assaultKind", "worldFoodCrisis",
        }) do
            T.truthy(Dialogue.KnownWhenKeys[k] == true,
                "ResponseCatalog_Core must register " .. k .. " in Dialogue.KnownWhenKeys")
        end
    end)

    T.test("non_companion_authority_blocks_command_and_companion_uses_ack_pool", function()
        T.addPackagePaths()
        T.autoLoadDir("PsychopatzCore", "common_shared", "PsychopatzCore/Dialogue")
        T.autoLoadDir("ProjectHoomans", "common_shared", "PNC/Dialogue")
        local IR = require("PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticIR")
        local Policy = require("PNC/ConvoEngine/Dialogue/Policy")
        local LocalResponse = require("PNC/ConvoEngine/Dialogue/LocalResponse")

        local irStay = IR.New({
            intent = "REQUEST",
            speechAct = "REQUEST",
            action = "STAY",
            confidence = 0.99,
            rawText = "stay here",
            normalizedText = "stay here",
            provenance = { source = "pattern", pattern = "pnc.command.wait" },
        })
        local strangerCtx = {
            npcID = "npc_stranger",
            role = "survivor",
            actorAuthority = { eligible = false, reason = "not_companion" },
        }
        local strangerDecision = Policy.Decide(irStay, {}, strangerCtx)
        T.equal(strangerDecision.branch, "ACTION_UNAVAILABLE",
            "non-companion stranger must get ACTION_UNAVAILABLE instead of COMMAND_ACCEPTED")
        local strangerReply = LocalResponse.Resolve(irStay, {}, strangerCtx, strangerDecision.branch)
        T.truthy(type(strangerReply) == "table" and type(strangerReply.fallback) == "string" and strangerReply.fallback ~= "",
            "non-companion authority refusal produces grounded reply")

        local companionCtx = {
            npcID = "npc_comp",
            role = "companion",
            stance = "positive",
            actorAuthority = { eligible = true, reason = "owned_companion" },
        }
        local compDecision = Policy.Decide(irStay, {}, companionCtx)
        T.equal(compDecision.branch, "COMMAND_ACCEPTED", "owned companion accepts STAY command")
        local compReply = LocalResponse.Resolve(irStay, {}, companionCtx, compDecision.branch)
        T.equal(compReply and compReply.sourcePoolID, "semantic.command.ack",
            "COMMAND_ACCEPTED resolves through semantic.command.ack pool")
        T.truthy(compReply and compReply.selectionID ~= "co_ack_def",
            "STAY ack matches specific co_ack_sty* variant, not generic co_ack_def")
    end)

    T.test("affordance_provider_suppresses_debate_after_clarification_and_backstory_refusal", function()
        T.addPackagePaths()
        local Gen = require("PNC/ConvoEngine/Suggestions/GeneratedAffordanceProvider")

        local clarif = Gen.collect({
            dialogueDecision = { branch = "ASK_CLARIFICATION" },
            dialogueResult = {
                accepted = false,
                decision = { branch = "ASK_CLARIFICATION" },
                response = { templateID = "semantic.ask_clarification" },
            },
        })
        for _, item in ipairs(clarif or {}) do
            T.truthy(item.id ~= "generated.accept" and item.id ~= "generated.agree" and item.id ~= "generated.disagree",
                "ASK_CLARIFICATION must not surface debate affordance: " .. tostring(item.id))
        end

        local refusal = Gen.collect({
            dialogueIR = { intent = "QUESTION", subject = "NPC_BACKSTORY" },
            dialogueDecision = { branch = "QUESTION_RECEIVED" },
            dialogueResult = {
                accepted = true,
                ir = { intent = "QUESTION", subject = "NPC_BACKSTORY" },
                decision = { branch = "QUESTION_RECEIVED" },
                response = { templateID = "semantic.question.backstory.refusal", sourcePoolID = "semantic.question.backstory" },
            },
        })
        for _, item in ipairs(refusal or {}) do
            T.truthy(item.id ~= "generated.accept" and item.id ~= "generated.agree" and item.id ~= "generated.disagree",
                "NPC_BACKSTORY refusal must not surface debate affordance: " .. tostring(item.id))
        end
    end)

    T.test("static_provider_hides_known_identity_and_crisis_weather", function()
        T.addPackagePaths()
        local Static = require("PNC/ConvoEngine/Suggestions/StaticProvider")

        local knownItems = Static.collect({
            identityKnown = true,
            identityState = "known",
        })
        for _, item in ipairs(knownItems or {}) do
            T.truthy(item.id ~= "question.identity",
                "question.identity must be hidden when identityKnown == true")
        end

        local crisisHub = Static.collect({
            activeHubID = "whats_up",
            injured = true,
            mood = "panicked",
            dialogueSituation = { npc = { healthState = "injured" } },
        })
        for _, item in ipairs(crisisHub or {}) do
            T.truthy(item.id ~= "question.weather",
                "question.weather must be suppressed in whats_up hub during panicked/injured crisis")
        end
    end)
end)

T.finish("semantics_convo_engine.convo_authority_and_affordances")
