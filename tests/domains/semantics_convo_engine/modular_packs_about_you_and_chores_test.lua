-- Non-mocked ProjectHoomans tests verifying BaseAndChores_EN pack loading,
-- typed "Tell me about yourself." -> semantic.question.about_you routing,
-- and DISCOURSE_BACKCHANNEL branch routing in Policy_IntentBranch.
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("semantics_convo_engine.modular_packs_about_you_and_chores", function()
    T.test("base_chores_pack_typed_about_you_and_backchannel_branch", function()
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
            { "ProjectHoomans", "common_shared" },
            { "ProjectHoomans", "shared" },
        })
        local Classifier = require("PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticIntentClassifier")
        local Normalizer = require("PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticNormalizer")
        require("PsychopatzCore/Definitions/Intents/Packs/LoadPacks_EN")
        require("PNC/ConvoEngine/Intents/Packs/LoadPacks_EN")

        T.truthy(Classifier.Datasets["pnc.base_and_chores.en"] ~= nil, "PH BaseAndChores_EN loaded")
        local cBar = Classifier.Classify(Normalizer.Normalize("board up the windows", {}), {})
        local cLoot = Classifier.Classify(Normalizer.Normalize("sort the scavenged loot into crates", {}), {})
        local cGen = Classifier.Classify(Normalizer.Normalize("how much gas is left in the generator?", {}), {})
        T.truthy(cBar and cBar.ir and cBar.ir.action == "GUARD", "board up windows -> GUARD")
        T.truthy(cLoot and cLoot.ir and cLoot.ir.action == "DEPOSIT_STORAGE", "sort loot -> DEPOSIT_STORAGE")
        T.truthy(cGen and cGen.ir and cGen.ir.subject == "BASE_CHORE", "generator fuel -> BASE_CHORE")

        -- Typed "Tell me about yourself." routes cleanly to semantic.question.about_you via LocalResponse.
        require("PNC/Dialogue/Questions/qa")
        local LocalResponse = require("PNC/ConvoEngine/Dialogue/LocalResponse")
        local cAbout = Classifier.Classify(Normalizer.Normalize("Tell me about yourself.", {}), {})
        T.truthy(cAbout and cAbout.ir and cAbout.ir.topic == "about_you")
        local resp = LocalResponse.Resolve(cAbout.ir, { sequence = 1 }, { npcID = "test_npc", socialStyle = "warm" }, "QUESTION_RECEIVED")
        T.truthy(type(resp) == "table" and resp.sourcePoolID == "semantic.question.about_you"
            and type(resp.fallback) == "string" and #resp.fallback > 0,
            "typed AboutYou resolves semantic.question.about_you")

        -- DISCOURSE_BACKCHANNEL routes cleanly to SOCIAL_BACKCHANNEL in Policy_IntentBranch.
        local makeBranch = require("PNC/ConvoEngine/Dialogue/Policy_IntentBranch")
        local resolveBranch = makeBranch({
            commandActions = {},
            isInventoryQuery = function() return false end,
            isIdentityClaim = function() return false end,
            isIdentityEvasion = function() return false end,
        })
        local cBack = Classifier.Classify(Normalizer.Normalize("fair enough", {}), {})
        local branch = resolveBranch(cBack.ir, {}, {}, nil)
        T.equal(branch, "SOCIAL_BACKCHANNEL", "DISCOURSE_BACKCHANNEL maps to SOCIAL_BACKCHANNEL")
    end)
end)

T.finish()
