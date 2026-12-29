-- E3 ProjectHoomans Verification: Grievance Interruption Gate in Policy_Decision,
-- aversive qa.lua wellbeing variants, repair chip filtering, and PAD -> PerformancePipeline mood sync.
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("semantics_convo_engine.e3_grievance_gate_and_repair_chips", function()
    T.test("aversive_qa_wellbeing_grievance_gate_repair_chips_and_mood_sync", function()
        T.addPackagePaths()
        local Parser = require("PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticParser")
        require("PsychopatzCore/Definitions/Lexicons/LoadBuiltins")
        require("PsychopatzCore/ConvoEngine/NLU/Social/ProfanityPragmatics")
        require("PsychopatzCore/Dialogue/Social/social_acts")
        require("PsychopatzCore/Dialogue/Social/social_profanity")
        require("PsychopatzCore/Dialogue/Social/social_grievance")
        require("PNC/Dialogue/Questions/qa")

        local Dialogue = require("PsychopatzCore/ConvoEngine/Dialogue")
        local TurnPipeline = require("PsychopatzCore/ConvoEngine/TurnPipeline")
        local SessionMemory = require("PsychopatzCore/ConvoEngine/ConvoSessionMemory")
        local Feeling = require("PsychopatzCore/Actors/PsychopatzFeeling")
        local Policy = require("PNC/ConvoEngine/Dialogue/Policy")
        local Suggestions = require("PNC/ConvoEngine/Dialogue/Suggestions")
        local CommitHelper = require("PNC/ConvoEngine/Dialogue/Input_Lifecycle_Farewell")
        require("PsychopatzCore/Performance/PsychopatzPerformancePipeline_MoodSync")

        local dLine = Dialogue.Select("semantic.question.wellbeing", { feeling = "disgust" }, {}, "ph:wb:disgust")
        T.truthy(type(dLine) == "string" and string.find(string.lower(dLine), "how about you", 1, true) == nil,
            "Disgust wellbeing line avoids cheerful reciprocation")
        local aLine = Dialogue.Select("semantic.question.wellbeing", { feeling = "angry" }, {}, "ph:wb:angry")
        T.truthy(type(aLine) == "string" and string.find(string.lower(aLine), "how about you", 1, true) == nil,
            "Angry wellbeing line avoids cheerful reciprocation")
        local nLine = Dialogue.Select("semantic.question.wellbeing", { feeling = "annoyed" }, {}, "ph:wb:annoyed")
        T.truthy(type(nLine) == "string" and string.find(string.lower(nLine), "how about you", 1, true) == nil,
            "Annoyed wellbeing line avoids cheerful reciprocation")

        local npcID = "ph_e3_angelita"
        Feeling.ClearActor(npcID)
        SessionMemory.ClearActorGist(npcID, "player:patz")

        local rel = { approval = 0, respect = 0, familiarity = 25, hostilityCount = 0 }
        local actor = {
            id = npcID, name = "Angelita", role = "guard",
            personality = { compassion = 82, sociability = 65, forgiveness = 55, bravery = 70, aggression = 30, loyalty = 80, materialism = 40 },
            social = { relationships = { ["player:patz"] = rel }, memoryBank = {} },
        }
        local irVile = Parser.ParseCandidates("are you a pedophile?", { maxCandidates = 3 }).selected.ir
        local res = TurnPipeline.ApplyInteractiveSocialTurn({
            actor = actor, actorID = npcID, targetKey = "player:patz",
            socialState = actor.social, relationship = rel, ir = irVile,
            channelMedium = "in_person", worldAgeHours = 50,
        })

        local ctx = {
            npcID = npcID, actorID = npcID, targetKey = "player:patz",
            speakerActor = actor, listenerActor = { name = "Patz", firstName = "Patz" },
            feeling = res.feeling.feeling, feelingFamily = res.feeling.feelingFamily,
            padV = res.pad.v, gist = res.gist, identityKnown = true,
        }
        TurnPipeline.HydrateTokens(ctx, nil)

        local dec = { branch = "WELLBEING_CHECK", response = { fallback = "I'm okay. How about you?" } }
        Policy.Internal.ApplyLocalResponse(dec, { intent = "QUESTION", subject = "WELLBEING", rawText = "are you ok?" }, nil, ctx)
        T.equal(dec.branch, "GRIEVANCE_INTERRUPTION", "PH Policy_Decision intercepts casual wellbeing check")
        local reply = tostring(dec.response and (dec.response.fallback or dec.response.text) or "")
        T.equal(string.find(string.lower(reply), "how about you", 1, true), nil, "PH reply never outputs 'How about you?'")

        local state = {
            revision = 1, turnID = 1, ir = {}, context = ctx, capabilities = {},
            candidates = {
                { id = "question.whats_up", enabled = true, display = { label = "What's up?", utterance = "What's up?" } },
                { id = "i_hear_you", enabled = true, display = { label = "I hear you.", utterance = "I hear you." } },
            },
            trace = {}, predicateTrace = {},
        }
        local proj = Suggestions.Internal.FinalizeSuggestionBuild(state)
        local hasRepair, hasCheerful = false, false
        for i = 1, #(proj.candidates or {}) do
            local c = proj.candidates[i]
            if c.kind == "repair" or string.find(tostring(c.id or ""), "^repair%.") then hasRepair = true end
            local lbl = string.lower(tostring(c.display and c.display.label or ""))
            if lbl == "what's up?" or lbl == "i hear you." then hasCheerful = true end
        end
        T.equal(hasRepair, true, "PH suggestions surface repair chips when grievance active")
        T.equal(hasCheerful, false, "PH suggestions suppress cheerful What's up? / I hear you. chips")

        local syncedFamily = nil
        local mockView = {
            spec = { npcID = npcID },
            portraitPart = { portrait = { setRestingMood = function(_s, fam) syncedFamily = fam end } },
        }
        CommitHelper.SyncCommittedSocialTurn(mockView, { ir = irVile, decision = { branch = "HOSTILE_REMARK_RECEIVED" }, sequence = 99 }, ctx, "are you a pedophile?")
        T.equal(syncedFamily, "aversive", "CommitHelper syncs aversive PAD shift to portrait resting mood")
    end)
end)

T.finish("semantics_convo_engine.e3_grievance_gate_and_repair_chips")
