-- Unit tests for ProjectHoomans profanity, insult mirroring, SWEAR_VENT, and HATE_SPEECH wiring.
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("semantics_convo_engine.profanity_lexicon_routing", function()
    T.test("policy_intent_branch_routes_hate_speech_and_swear_vent", function()
        T.addPackagePaths({ { "ProjectHoomans", "shared" } })
        local buildBranch = require("PNC/ConvoEngine/Dialogue/Policy_IntentBranch")
        local classify = buildBranch({ commandActions = { FOLLOW = true } })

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
    end)
end)

T.finish("profanity_lexicon_routing")
