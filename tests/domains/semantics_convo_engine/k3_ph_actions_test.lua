-- K3 ProjectHoomans live readiness fact provider & spoken action/radio bridge tests.
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("semantics_convo_engine.k3_ph_actions", function()
    T.test("inventory_readiness_provider_and_radio_deflections", function()
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
            { "ProjectHoomans", "common" },
            { "ProjectHoomans", "shared" },
        })
        local Facts = require "PsychopatzCore/ConvoEngine/Facts/ConvoFactsRegistry"
        local Bridge = require "PNC/ConvoEngine/Facts/PHFactProviders"

        local readiness = Facts.Query("ph.inventory_readiness", {
            rec = {
                inventory = { ammoCount = 24, primaryWeapon = "Shotgun" },
                needs = { hunger = 0.2, thirst = 0.4, fatigue = 0.5 },
            },
        })
        T.equal(readiness.ammoCount, 24, "live ammo count")
        T.equal(readiness.primaryWeapon, "Shotgun", "live primary weapon")
        T.equal(readiness.provenance, "witnessed", "readiness is witnessed")

        local radioBlock = Bridge.ResolveSpokenAction({ action = "BOARD_VEHICLE" }, { channelMedium = "radio" })
        T.truthy(radioBlock and radioBlock.deflected == true, "radio deflects physical BOARD_VEHICLE")

        local faceOK = Bridge.ResolveSpokenAction({ action = "RECRUIT" }, { channelMedium = "face_to_face" })
        T.truthy(faceOK and faceOK.allowed == true and faceOK.dispatch == "recruit", "RECRUIT dispatches")

        local emo = Bridge.ResolveSpokenAction({ subject = "PRAISE_COMBAT" }, {})
        T.truthy(emo and emo.emotiveCue and emo.emotiveCue.cue == "proud", "emotive cue attached")

        local Pipeline = require "PsychopatzCore/ConvoEngine/TurnPipeline"
        local unarmed = Facts.Query("ph.inventory_readiness", {
            rec = { inventory = { ammoCount = 0, primaryWeapon = "none" } },
        })
        T.truthy(unarmed and unarmed.available == true and unarmed.unarmed == true, "unarmed readiness flagged")
        local unarmedReply = Pipeline.ResolveGroundedFactReply({ action = "AMMO_CHECK" }, {
            rec = { inventory = { ammoCount = 0, primaryWeapon = "none" } },
        })
        T.truthy(type(unarmedReply) == "string" and unarmedReply ~= "Hard to say right now." and string.find(unarmedReply, "firearm", 1, true) ~= nil, "unarmed ammo reply grounded")

        -- Verify TurnPipeline affective & survival-affordance fallback stays grounded in PH context
        local postBleed = Pipeline.PostDecision("I'm bleeding bad", { confidence = 0 }, { branch = "ASK_CLARIFICATION" }, nil, { stance = "positive" }, "Speak plain.")
        T.truthy(postBleed and postBleed.fallbackResult and postBleed.fallbackResult.need == "bandage", "PH bleeding symptom triggers bandage affordance")
        local postGrief = Pipeline.PostDecision("Everything we worked for is gone and I'm sick of burying friends.", { confidence = 0 }, { branch = "ASK_CLARIFICATION" }, nil, { stance = "positive" }, "Speak plain.")
        T.truthy(postGrief and postGrief.fallbackResult and postGrief.fallbackResult.affectKind == "grief", "PH unseen grief triggers affective fallback")
        local postOOD = Pipeline.PostDecision("What's my bank balance?", { confidence = 0 }, { branch = "ASK_CLARIFICATION" }, nil, { stance = "positive" }, "Speak plain.")
        T.equal(postOOD.fallbackResult, nil, "PH bank balance question stays guarded OOD")
    end)
end)

T.finish()
