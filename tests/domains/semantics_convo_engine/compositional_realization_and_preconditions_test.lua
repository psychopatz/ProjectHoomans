-- ProjectHoomans tests for Core SurfaceLexicon/ClausePlan delegation in UtterancePlan &
-- SpeechRealization, voice-conditioned compositional BehaviorScriptRunner readbacks,
-- and 6-field causal SurvivalAffordances pre-speech codeblock precondition feedback.
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("semantics_convo_engine.compositional_realization_and_preconditions", function()
    T.test("utterance_plan_and_speech_realization_delegate_to_core_surface_lexicon", function()
        T.addPackagePaths({
            { "PsychopatzCore", "common" }, { "PsychopatzCore", "shared" },
            { "ProjectHoomans", "common" }, { "ProjectHoomans", "shared" },
        })
        require "PsychopatzCore/Definitions/SurfaceLexicons/LoadBuiltins"
        local UtterancePlan = require "PNC/ConvoEngine/UtterancePlan"
        local SpeechRealization = require "PNC/ConvoEngine/SpeechRealization"
        local Interaction = require "PNC/ConvoEngine/UtterancePlan_Interaction"

        -- Core SurfaceLexicon concept delegation (zero parallel PH concept table)
        local cTact = Interaction.ResolveCoreSurfaceConcept("THREAT_WALKER", { voiceRegister = "tactical", selectionSalt = "u1" }, "EN")
        local cRough = Interaction.ResolveCoreSurfaceConcept("THREAT_WALKER", { voiceRegister = "rough", profanityStyle = "rough", selectionSalt = "u1" }, "EN")
        T.truthy(type(cTact) == "string" and cTact ~= "", "tactical concept resolved via Core SurfaceLexicon")
        T.truthy(type(cRough) == "string" and cRough ~= "", "rough concept resolved via Core SurfaceLexicon")

        -- SpeechRealization expands {lex.*} tokens via Core SurfaceLexicon with tone lock
        local applied = SpeechRealization.Apply({
            selectionID = "test.surface.lex",
            fallback = "Watch out - {lex.threat.walker|a_an} by the fence!",
        }, { voiceRegister = "tactical", feelingFamily = "baseline", phraseSalt = "sr1" })
        T.truthy(applied and type(applied.fallback) == "string", "SpeechRealization.Apply returns string")
        T.falsy(string.find(applied.fallback, "{lex.", 1, true), "no unexpanded {lex.*}: " .. applied.fallback)
        T.falsy(string.find(string.lower(applied.fallback), " a infected", 1, true), "proper article polish")

        -- Existing UtterancePlan combat injury construction remains intact
        local plan = UtterancePlan.New({
            strategy = "INJURY_DRESSING", dialogueAct = "INFORM",
            lexemes = { wound_part = "COMBAT_INJURY_SHIN" },
        })
        local real = UtterancePlan.Realize(plan)
        T.truthy(real and string.find(real.text, "shin", 1, true) ~= nil, "combat injury realization intact")
    end)

    T.test("compositional_script_readbacks_and_causal_precondition_feedback", function()
        T.addPackagePaths({
            { "PsychopatzCore", "common" }, { "PsychopatzCore", "shared" },
            { "ProjectHoomans", "common" }, { "ProjectHoomans", "shared" }, { "ProjectHoomans", "server" },
        })
        require "PsychopatzCore/Definitions/Lexicons/LoadBuiltins"
        require "PsychopatzCore/Definitions/SurfaceLexicons/LoadBuiltins"
        local Compiler = require "PNC/ConvoEngine/BehaviorScriptCompiler"
        local Speech = require "PNC/ConvoEngine/ActionPlanProviders/PNC_BehaviorScriptRunner_Speech"

        local recWarm = {
            id = "ph_e8b_warm", name = "Meghan Reyes", alive = true,
            tacticalClass = "colonist", colonist = true, recruited = true,
            personality = { compassion = 85, sociability = 82, aggression = 20, bravery = 60 },
        }
        local recRough = {
            id = "ph_e8b_rough", name = "Vince Harlan", alive = true,
            tacticalClass = "colonist", colonist = true, recruited = true,
            personality = { compassion = 18, sociability = 24, aggression = 86, bravery = 75 },
        }
        local mockPlayer = {
            firstName = "Patz", displayName = "Patz Reyes",
            getOnlineID = function() return 1 end, getUsername = function() return "Patz" end,
        }

        local warmLine = Speech.composeScriptReadback(recWarm, mockPlayer, "ack_script_plan", "grab food from the fridge", nil, nil, { feelingFamily = "positive" })
        local roughLine = Speech.composeScriptReadback(recRough, mockPlayer, "ack_script_plan", "grab food from the fridge", nil, nil, { feelingFamily = "aversive" })
        T.truthy(type(warmLine) == "string" and warmLine ~= "", "warm compositional readback non-empty")
        T.truthy(type(roughLine) == "string" and roughLine ~= "", "rough compositional readback non-empty")
        T.falsy(string.find(warmLine, "{", 1, true), "no unexpanded token in warm readback: " .. warmLine)
        T.falsy(string.find(roughLine, "{", 1, true), "no unexpanded token in rough readback: " .. roughLine)
        T.truthy(warmLine ~= roughLine, "warm vs rough compositional script readbacks diverge")

        -- Pre-speech codeblock precondition feedback: barricade without nails/planks
        local pBar = Compiler.CompileFromText("barricade the windows", recWarm, mockPlayer, {})
        T.truthy(pBar ~= nil, "barricade compiled")
        local preMissing = Compiler.EvaluatePreconditions(recWarm, pBar, nil, { inventory = { "Hammer" }, checkPreconditions = true })
        T.equal(preMissing.ok, false, "barricade blocked when nails and planks missing")
        T.equal(preMissing.skill, "Carpentry", "Carpentry skill from SurvivalAffordances_EN")
        T.truthy(string.find(string.lower(preMissing.reply), "nails", 1, true) ~= nil, "reply mentions missing nails: " .. tostring(preMissing.reply))
        T.truthy(string.find(string.lower(preMissing.reply), "garage", 1, true) ~= nil or string.find(string.lower(preMissing.reply), "hardware", 1, true) ~= nil, "reply names search rooms")

        local preReady = Compiler.EvaluatePreconditions(recWarm, pBar, nil, { inventory = { "Hammer", "Nails", "Plank" }, checkPreconditions = true })
        T.equal(preReady.ok, true, "barricade passes precondition when hammer/nails/plank present")

        -- Pre-speech precondition feedback: refuel generator without gas can
        local pRef = Compiler.CompileFromText("refuel the generator", recWarm, mockPlayer, {})
        T.truthy(pRef ~= nil, "refuel compiled")
        local preGas = Compiler.EvaluatePreconditions(recWarm, pRef, nil, { inventory = {}, checkPreconditions = true })
        T.equal(preGas.ok, false, "refuel blocked without gas can")
        T.equal(preGas.skill, "Mechanics", "Mechanics skill from SurvivalAffordances_EN")
        T.truthy(string.find(string.lower(preGas.reply), "gas can", 1, true) ~= nil, "reply mentions missing gas can: " .. tostring(preGas.reply))
    end)
end)

T.finish()
