-- Tests PH GroupFloor delegation onto Core ConversationFloor, zero-chorus 4-NPC
-- broadcast, kin-defend back_up interjection, live WorkingMemory coreference,
-- and rain-exhausted small-talk refusal vs. command bypass.
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("semantics_convo_engine.multi_actor_floor_and_patience", function()
    T.addPackagePaths({
        { "PsychopatzCore", "common" },
        { "PsychopatzCore", "shared" },
        { "ProjectHoomans", "common" },
        { "ProjectHoomans", "shared" },
    })

    T.test("ph_group_floor_delegates_to_core_conversation_floor", function()
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
            { "ProjectHoomans", "common" },
            { "ProjectHoomans", "shared" },
        })
        local CoreFloor = require("PsychopatzCore/ConvoEngine/ConversationFloor")
        local GroupFloor = require("PNC/ConvoEngine/GroupFloor")
        GroupFloor.Reset()

        local participants = {
            { id = "mom", name = "Helen", socialStyle = "friendly", orderKind = "stay" },
            {
                id = "dad", name = "Frank", socialStyle = "neutral", orderKind = "stay",
                personality = { loyalty = 0.9, bravery = 0.9 },
                social = { relationships = { mom = { bond = "spouse", trust = 95, approval = 95 } } },
            },
            { id = "kid", name = "Tim", socialStyle = "withdrawn", orderKind = "stay" },
            { id = "guard", name = "Cole", socialStyle = "neutral", orderKind = "stay" },
        }

        -- 4-NPC broadcast executes FOLLOW on all 4 while speaking with 1 primary + <=1 bystander
        local rGrp = GroupFloor.ResolveTurn("ph_sq", participants, { action = "FOLLOW" }, {
            broadcast = true, scope = "GROUP",
        })
        T.equal(#rGrp.commandTargetIDs, 4, "all 4 receive FOLLOW command")
        T.truthy(rGrp.primaryID ~= nil)
        T.truthy(rGrp.interjector ~= nil)
        T.equal(rGrp.interjector.kind, "chime_in")
        T.truthy(rGrp.interjector.id ~= rGrp.primaryID)

        -- Insulting Mom triggers Dad's back_up interjection (1-hop cap)
        local rIns = GroupFloor.ResolveTurn("ph_sq", participants, { intent = "INSULT", heat = 35 }, {
            vocative = true, targetID = "mom", scope = "INDIVIDUAL",
        })
        T.equal(rIns.primaryID, "mom")
        T.truthy(rIns.interjector ~= nil)
        T.equal(rIns.interjector.id, "dad")
        T.equal(rIns.interjector.kind, "back_up")

        -- Verify strict 1-hop cap via Core floor
        T.equal(CoreFloor.PickInterjection("ph_sq", participants, {
            speakerID = "dad", isInterjection = true, heat = 50,
        }), nil)
    end)

    T.test("live_working_memory_coreference_he_is_an_idiot", function()
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
        })
        local WM = require("PsychopatzCore/ConvoEngine/NLU/PsychopatzConvoWorkingMemory")
        local Pragmatics = require("PsychopatzCore/ConvoEngine/NLU/Social/ProfanityPragmatics")
        require("PsychopatzCore/Definitions/Lexicons/LoadBuiltins")

        local wm = WM.New()
        wm.lastActorName = "Dennis"

        local res = { candidates = {}, diagnostics = {} }
        Pragmatics.AnnotateResult("he's an idiot", res, { workingMemory = wm })
        T.truthy(res.selected ~= nil and res.selected.ir ~= nil)
        T.equal(res.selected.ir.speechAct, "INFORM")
        T.equal(res.selected.ir.socialContext.target, "THIRD_PARTY")
        T.equal(res.selected.ir.socialContext.resolvedTargetName, "Dennis")
    end)

    T.test("rain_exhausted_patience_declines_small_talk_allows_follow", function()
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
        })
        local Atmo = require("PsychopatzCore/ConvoEngine/PsychopatzConvoAtmosphere")
        local Dialogue = require("PsychopatzCore/ConvoEngine/Dialogue")
        require("PsychopatzCore/Dialogue/Social/social_patience")

        local p = Atmo.NewPatience({ id = "npc_rain" }, { raining = true })
        p.current = 1
        local tick = Atmo.TickTurn(p, { id = "npc_rain" }, { raining = true }, { cost = 1 })
        T.equal(tick.level, "exhausted")

        local weatherIR = { intent = "QUESTION", subject = "WEATHER" }
        T.equal(Atmo.IsSmallTalkIntent(weatherIR), true)
        local line = Dialogue.Select("social.patience.exhausted", { actorID = "npc_rain", raining = true })
        T.truthy(type(line) == "string" and #line > 5)

        local followIR = { intent = "REQUEST", action = "FOLLOW" }
        T.equal(Atmo.IsSmallTalkIntent(followIR), false)
    end)
end)

T.finish("multi_actor_floor_and_patience")
