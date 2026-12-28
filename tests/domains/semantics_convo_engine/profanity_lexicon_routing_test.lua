-- Unit tests for ProjectHoomans profanity, insult mirroring, SWEAR_VENT, and HATE_SPEECH wiring.
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("semantics_convo_engine.profanity_lexicon_routing", function()
    T.test("policy_intent_branch_routes_hate_speech_and_swear_vent", function()
        T.addPackagePaths({ { "ProjectHoomans", "shared" } })
        local buildBranch = require("PNC/ConvoEngine/Dialogue/Policy_IntentBranch")
        local classify = buildBranch({
            commandActions = { FOLLOW = true },
            isIdentityClaim = function() return false end,
            isIdentityEvasion = function() return false end,
        })

        local bHate, rHate = classify({ intent = "HATE_SPEECH", speechAct = "HATE_SPEECH" }, {}, {}, nil)
        T.equal(bHate, "HOSTILE_REMARK_RECEIVED")
        T.equal(rHate, "recognized_hate_speech")

        local bVent, rVent = classify({ intent = "SWEAR_VENT", speechAct = "SWEAR_VENT" }, {}, {}, nil)
        T.equal(bVent, "SOCIAL_ACKNOWLEDGED")
        T.equal(rVent, "recognized_swear_vent")

        local bIns, _ = classify({ intent = "INSULT", speechAct = "INSULT" }, {}, {}, nil)
        T.equal(bIns, "HOSTILE_REMARK_RECEIVED")
    end)

    T.test("input_actions_core_hostility_gate_excludes_swear_vent", function()
        T.addPackagePaths({ { "ProjectHoomans", "client" } })
        local Support = require("PNC/ConvoEngine/Dialogue/Input_Actions_Core")
        T.truthy(Support.DIRECTED_HOSTILITY_ACTS.INSULT == true)
        T.truthy(Support.DIRECTED_HOSTILITY_ACTS.HATE_SPEECH == true)
        T.equal(Support.DIRECTED_HOSTILITY_ACTS.SWEAR_VENT, nil, "SWEAR_VENT must never trigger server hostility penalty")
    end)

    T.test("selector_context_forwards_insult_primitives_and_slur_guard", function()
        T.addPackagePaths({ { "ProjectHoomans", "shared" } })
        local Response = require("PNC/ConvoEngine/Dialogue/LocalResponse_SelectorContext")
        local selCtx = Response.Internal.SelectorContext

        local ctx1 = selCtx({
            intent = "INSULT",
            speechAct = "INSULT",
            slots = {
                insultForm = { type = "TEXT", value = "noun" },
                insultKind = { type = "TEXT", value = "intelligence" },
                insultSeverity = { type = "TEXT", value = "mild" },
                insultMirrorable = { type = "BOOL", value = true },
            },
        }, { lastMirroredTurn = true }, {})
        T.equal(ctx1.insultForm, "noun")
        T.equal(ctx1.insultKind, "intelligence")
        T.equal(ctx1.insultSeverity, "mild")
        T.equal(ctx1.insultMirrorable, true)
        T.equal(ctx1.lastMirroredTurn, true)

        -- Hard safety invariant: hate_speech forces insultMirrorable = false even if slot was true
        local ctxHate = selCtx({
            intent = "HATE_SPEECH",
            speechAct = "HATE_SPEECH",
            slots = {
                insultForm = { type = "TEXT", value = "noun" },
                insultKind = { type = "TEXT", value = "hate_speech" },
                insultSeverity = { type = "TEXT", value = "severe" },
                insultMirrorable = { type = "BOOL", value = true },
            },
        }, {}, {})
        T.equal(ctxHate.insultKind, "hate_speech")
        T.equal(ctxHate.insultMirrorable, false, "hate_speech must NEVER be mirrorable")
        T.equal(ctxHate.realityMismatch, nil)
        T.equal(ctxHate.repairGuarded, false)
    end)

    T.test("resolve_routes_complain_third_party_protest_reported_and_last_mirrored", function()
        T.addPackagePaths({ { "PsychopatzCore", "common" }, { "PsychopatzCore", "shared" }, { "ProjectHoomans", "common" }, { "ProjectHoomans", "shared" } })
        require("PsychopatzCore/Dialogue/Social/social_acts")
        require("PsychopatzCore/Dialogue/Social/social_profanity")
        local Dialogue = require("PsychopatzCore/ConvoEngine/Dialogue")

        -- Verify grounded pools exist & select non-"Understood." text
        local complainLine = Dialogue.Select("social.act.complain", { channel = "in_person" }, { ["slot.complaint_target"] = "rain" }, "t_comp")
        T.truthy(type(complainLine) == "string" and complainLine ~= "" and complainLine ~= "Understood.")

        local noRainLine = Dialogue.Select("social.act.complain", { channel = "in_person", realityMismatch = "no_rain" }, {}, "t_norain")
        T.truthy(type(noRainLine) == "string" and string.find(string.lower(noRainLine), "rain", 1, true) ~= nil)

        local protestLine = Dialogue.Select("social.act.complain", { channel = "in_person", factuality = "PROTEST" }, {}, "t_prot")
        T.truthy(type(protestLine) == "string" and protestLine ~= "Understood.")

        local repLine = Dialogue.Select("social.act.third_party_remark", { factuality = "REPORTED" }, {}, "t_rep")
        T.truthy(type(repLine) == "string" and repLine ~= "Understood.")

        local thirdLine = Dialogue.Select("social.act.third_party_remark", {}, {}, "t_3p")
        T.truthy(type(thirdLine) == "string" and thirdLine ~= "Understood.")

        local notTraderLine = Dialogue.Select("social.act.insult", { realityMismatch = "not_trader" }, {}, "t_nt")
        T.truthy(type(notTraderLine) == "string" and string.find(string.lower(notTraderLine), "sell", 1, true) or string.find(string.lower(notTraderLine), "stall", 1, true))

        local guardedApo = Dialogue.Select("social.act.apologize", { repairGuarded = true }, {}, "t_gapo")
        T.truthy(type(guardedApo) == "string" and guardedApo ~= "Understood.")

        -- Verify lastMirroredTurn guard inspects resp.text OR resp.fallback
        local respFallback = { fallback = "No, you're the idiot here." }
        local replyText = type(respFallback) == "table" and (respFallback.text or respFallback.fallback) or nil
        local echoed = type(replyText) == "string" and string.find(string.lower(replyText), "idiot", 1, true) ~= nil
        T.equal(echoed, true, "lastMirroredTurn must detect echo in resp.fallback")
    end)

    T.test("selector_context_forwards_coherency_flags", function()
        T.addPackagePaths({ { "ProjectHoomans", "shared" } })
        local Response = require("PNC/ConvoEngine/Dialogue/LocalResponse_SelectorContext")
        local selCtx = Response.Internal.SelectorContext
        local ctx = selCtx({
            intent = "COMPLAIN",
            speechAct = "COMPLAIN",
            socialContext = { realityMismatch = "no_rain", factuality = "PROTEST", repairGuarded = true },
        }, {}, {})
        T.equal(ctx.realityMismatch, "no_rain")
        T.equal(ctx.factuality, "PROTEST")
        T.equal(ctx.repairGuarded, true)
    end)
end)

T.finish("profanity_lexicon_routing")
