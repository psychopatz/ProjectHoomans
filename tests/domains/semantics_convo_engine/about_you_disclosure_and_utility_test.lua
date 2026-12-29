-- Non-mocked ProjectHoomans tests for AboutYou disclosure gating, fresh first-time vs.
-- genuine repeat-ask replies, gate-blocked vs. no-nickname replies, and PH utility outcomes.
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("semantics_convo_engine.about_you_disclosure_and_utility", function()
    T.test("about_you_familiarity_gate_fresh_first_time_repeat_and_no_nickname", function()
        T.addPackagePaths()
        require("PNC/Dialogue/Questions/qa")
        local Response = require("PNC/ConvoEngine/Dialogue/LocalResponse")
        local resolveFacet = Response.Internal.ResolveIdentityFacetQuestion

        local actor = {
            id = "ph_e6_angelita",
            name = "Angelita Scroggins",
            firstName = "Angelita",
            surname = "Scroggins",
            factionName = "Muldraugh Watch",
            traits = {},
        }

        -- 1. Familiarity gate enforced BEFORE revealing surname/faction (zero false "Already told you")
        local lowFamCtx = {
            npcID = actor.id, npcRecord = actor, npcName = "Angelita", npcFullName = "Angelita Scroggins",
            npcSurname = "Scroggins", factionName = "Muldraugh Watch",
            familiarity = 0, minFamiliarity = 15, relationship = { familiarity = 0 },
        }
        local gatedSur = resolveFacet("surname", { intent = "QUESTION", subject = "IDENTITY_SURNAME" }, { sequence = 1 }, lowFamCtx)
        T.truthy(type(gatedSur) == "table" and type(gatedSur.fallback) == "string", "gated surname returned response")
        T.equal(string.find(gatedSur.fallback, "Scroggins", 1, true), nil, "gated surname does not leak surname")
        T.equal(string.find(string.lower(gatedSur.fallback), "already told", 1, true), nil, "gated surname never says 'Already told you'")

        -- 2. Once familiarity passes, first-time ask emits fresh answer (NOT "Already told you")
        local okState = { sequence = 2 }
        local okCtx = {
            npcID = actor.id, npcRecord = actor, npcName = "Angelita", npcFullName = "Angelita Scroggins",
            npcSurname = "Scroggins", factionName = "Muldraugh Watch",
            familiarity = 40, relationship = { familiarity = 40 },
        }
        local firstSur = resolveFacet("surname", { intent = "QUESTION", subject = "IDENTITY_SURNAME" }, okState, okCtx)
        T.truthy(string.find(firstSur.fallback, "Scroggins", 1, true) ~= nil, "first-time surname discloses Scroggins")
        T.equal(string.find(string.lower(firstSur.fallback), "already told", 1, true), nil, "first-time surname never emits 'Already told you'")

        -- 3. Genuine second ask emits repeat-ask line
        local secondSur = resolveFacet("surname", { intent = "QUESTION", subject = "IDENTITY_SURNAME" }, okState, okCtx)
        T.truthy(string.find(secondSur.fallback, "Scroggins", 1, true) ~= nil, "repeat surname includes Scroggins")
        T.truthy(secondSur.templateID ~= firstSur.templateID, "repeat surname uses repeat-ask response")

        -- 4. Nickname distinguishes gate-blocked refusal vs. no-nickname reply
        local gatedNickCtx = {
            npcID = actor.id, npcRecord = actor, npcName = "Angelita",
            familiarity = 0, nicknameGated = true, relationship = { familiarity = 0 },
        }
        local gatedNick = resolveFacet("nickname", { intent = "QUESTION", subject = "IDENTITY_NICKNAME" }, { sequence = 1 }, gatedNickCtx)
        T.equal(string.find(string.lower(gatedNick.fallback), "no nickname", 1, true), nil, "gate-blocked nickname uses refusal, not no-nickname")

        local noNickCtx = {
            npcID = actor.id, npcRecord = actor, npcName = "Angelita",
            familiarity = 40, relationship = { familiarity = 40 },
        }
        local noNick = resolveFacet("nickname", { intent = "QUESTION", subject = "IDENTITY_NICKNAME" }, { sequence = 2 }, noNickCtx)
        T.equal(noNick.templateID, "semantic.question.identity.nickname.none")
        T.truthy(string.find(noNick.fallback, "Angelita", 1, true) ~= nil
            and (string.find(noNick.fallback, "No nickname", 1, true) ~= nil
                or string.find(noNick.fallback, "Never really picked one up", 1, true) ~= nil),
            "no-nickname reply cleanly states no nickname - just Angelita")
    end)

    T.test("ph_recruitment_and_spoken_action_utility_outcomes", function()
        T.addPackagePaths()
        local Graph = require("PNC/Core/Relationships/PNC_RelationshipGraph")
        local Bridge = require("PNC/ConvoEngine/Facts/PHFactProviders")

        local ev = Graph.EvaluateRecruitment(
            { approval = 55, respect = 45, familiarity = 60 },
            { personality = { materialism = 20, compassion = 85, sociability = 80, loyalty = 60, bravery = 50 }, seed = "ph_rec_1" }
        )
        T.truthy(type(ev) == "table" and type(ev.utilityOutcome) == "string", "EvaluateRecruitment surfaces utilityOutcome")
        T.truthy(type(ev.utilityDiag) == "table", "EvaluateRecruitment surfaces utilityDiag")

        local recAct = Bridge.ResolveSpokenAction({ action = "RECRUIT" }, {
            axes = { materialism = 90, compassion = 25, sociability = 55 }, approval = 15, seed = "ph_act_r",
        })
        T.truthy(recAct and recAct.allowed == true and recAct.dispatch == "recruit" and type(recAct.utilityOutcome) == "string",
            "PHFactProviders RECRUIT resolves utilityOutcome")

        local shareAct = Bridge.ResolveSpokenAction({ action = "SHARE" }, {
            axes = { materialism = 92, compassion = 20, sociability = 60 }, approval = 15, seed = "ph_act_s",
        })
        T.truthy(shareAct and shareAct.allowed == true and shareAct.dispatch == "share_favor" and type(shareAct.utilityOutcome) == "string",
            "PHFactProviders SHARE resolves utilityOutcome")
    end)
end)

T.finish("semantics_convo_engine.about_you_disclosure_and_utility")
