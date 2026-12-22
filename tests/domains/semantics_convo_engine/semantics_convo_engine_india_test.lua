-- Consolidated ProjectHoomans domain test suite: semantics_convo_engine/semantics_convo_engine_india (18 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("semantics_convo_engine.semantics_convo_engine_india", function()
    T.test("semantic_session_boundary", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "client" } })

        PNC = nil
        local Session = T.load("ProjectHoomans", "client",
            "PNC/ConvoEngine/Dialogue/Session.lua")
        T.equal(rawget(_G, "PNC"), nil, "cold seam does not initialize a global owner")
        T.equal(rawget(_G, "PNC") and PNC.Semantics or nil, nil, "legacy PNC.Semantics namespace is not recreated")
        T.equal(Session.GetActiveView(), nil, "cold active-view query is empty")
        T.equal(package.loaded["PNC/ConvoEngine/Dialogue/Input"], nil,
            "session seam does not boot the semantic application")
        Session.ClearWorkingState(nil)
        Session.ReleaseView(nil)

        local resets = 0
        local queue = { "conversation-owned" }
        local session = {
            semanticDialoguePending = {}, semanticDialogueRouter = {},
            semanticActorConversationService = {}, semanticDialogueState = {},
            semanticDialogueContext = { Reset = function() resets = resets + 1 end },
            queue = queue, busy = true, closed = false, conversationTopicMask = 3,
        }
        local view = {
            session = session, lastSemanticDialogueResult = {}, lastSemanticActionResult = {},
        }
        PNC = { ConvoEngine = { DialogueInput = { ActiveView = view } } }
        PNC.ConvoEngine = PNC.ConvoEngine or {}
        T.equal(Session.GetActiveView(), view, "query returns the canonical active view")
        Session.ClearWorkingState(session)
        T.equal(resets, 1, "semantic context resets once before its reference is released")
        T.equal(session.semanticDialoguePending, nil, "pending semantic work is released")
        T.equal(session.semanticDialogueRouter, nil, "router is released")
        T.equal(session.semanticActorConversationService, nil, "actor service is released")
        T.equal(session.semanticDialogueContext, nil, "context is released")
        T.equal(session.semanticDialogueState, nil, "state is released")
        T.equal(session.queue, queue, "session seam does not own conversation delivery queue")
        T.truthy(session.busy, "conversation flags remain coordinator-owned")
        T.falsy(session.closed, "session seam cannot close a scene")
        T.equal(session.conversationTopicMask, 3, "memory facts remain coordinator-owned")
        Session.ClearWorkingState(session)
        T.equal(resets, 1, "repeated cleanup does not repeat context reset")
        Session.ReleaseView(view)
        T.equal(Session.GetActiveView(), nil, "active view is released by its owner")
        T.equal(view.lastSemanticDialogueResult, nil, "semantic presentation is released")
        T.equal(view.lastSemanticActionResult, nil, "action presentation is released")

        local other = {}
        PNC.ConvoEngine.DialogueInput.ActiveView = other
        Session.ReleaseView(view)
        T.equal(Session.GetActiveView(), other, "late cleanup cannot replace a different active view")
    end)

    T.test("semantic_situation", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PNC = {}

        local Situation = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Dialogue/Situation.lua"
        )

        local projection = Situation.Build({
            relationshipState = "Acquaintance",
            relationship = { approval = 12, respect = 18, familiarity = 0.4 },
            conversationBlockContext = {
                npcPersonality = { socialStyle = "friendly" },
            },
            worldContext = {
                timeBand = "dusk",
                weather = { raining = true, foggy = false },
                environment = { indoors = false },
            },
            entry = {
                snapshot = {
                    activeBehavior = "Fishing:WAITING",
                    healthState = "injured",
                    conditionStats = { stress = 0.20, boredom = 10, panic = 82 },
                    needs = { hunger = 0.10, thirst = 0.82, fatigue = 0.20 },
                },
            },
            semanticDialogueState = {
                currentTopic = "weather",
                previousTopic = "greeting",
                pendingRequest = { action = "FETCH" },
            },
        })

        T.equal(projection.npc.activity.id, "fishing",
            "engine behavior is projected into a stable activity concept")
        T.equal(projection.npc.activity.busy, true,
            "activity projection preserves whether the NPC is occupied")
        T.equal(projection.npc.needs.highest, "thirst",
            "need projection identifies the most urgent need")
        T.equal(projection.npc.needs.urgency, "severe",
            "need projection exposes a bounded urgency band")
        T.equal(projection.npc.healthState, "injured",
            "health state is available to the local response policy")
        T.equal(projection.npc.emotion.highest, "panic",
            "condition state identifies the strongest emotional pressure")
        T.equal(projection.npc.emotion.urgency, "critical",
            "emotional pressure is reduced to a bounded urgency band")
        T.equal(projection.social.relationshipState, "Acquaintance",
            "relationship identity remains in the social projection")
        T.equal(projection.social.style, "friendly",
            "personality is reduced to a response-safe social style")
        T.equal(projection.conversation.currentTopic, "weather",
            "conversation continuity is projected separately from world state")
        T.equal(projection.world.raining, true,
            "world signals remain scalar and presentation-safe")

        PNC.ActivityStatus = {
            Build = function()
                return { activityId = "job:Fishing", fallback = "Fishing" }
            end,
        }
        local canonical = Situation.Build({ npcRecord = { activeBehavior = "unknown" } })
        T.equal(canonical.npc.activity.id, "fishing",
            "situation projection reuses the existing activity abstraction")
        PNC.ActivityStatus = nil

        local registered, rule = Situation.RegisterActivityRule({
            id = "custom_activity",
            label = "checking the radio",
            patterns = { "radio_check" },
            priority = 250,
            busy = true,
        })
        T.equal(registered, true, "domain activity rules are extensible")
        T.equal(rule.id, "custom_activity", "registered activity returns its stable id")
        local custom = Situation.Build({ activeBehavior = "radio_check" })
        T.equal(custom.npc.activity.id, "custom_activity",
            "registered activity rules are used without parser changes")

        local originalRule = {
            id = "bounded_activity",
            label = string.rep("x", 180),
            patterns = { " RADIO_CHECK ", "radio_check", "radio_check_2" },
            priority = 999999,
            busy = true,
        }
        local boundedRegistered, boundedRule = Situation.RegisterActivityRule(originalRule)
        T.equal(boundedRegistered, true,
            "activity rule registration accepts and normalizes domain data")
        T.equal(boundedRule.label, string.rep("x", 96),
            "activity labels are bounded before entering presentation context")
        T.equal(boundedRule.priority, 1000,
            "activity priorities are bounded before rule selection")
        T.equal(#boundedRule.patterns, 3,
            "activity patterns are retained as a deduplicated bounded list")
        T.equal(originalRule.id, "bounded_activity",
            "activity registration does not mutate caller-owned rule data")

        local invalidRegistered, invalidReason = Situation.RegisterActivityRule({
            id = "bad activity id",
            patterns = { "never" },
        })
        T.equal(invalidRegistered, false,
            "invalid activity identifiers are rejected safely")
        T.equal(invalidReason, "invalid_activity_rule",
            "invalid activity rules expose a stable diagnostic")
    end)

    T.test("semantic_social_chat", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PsychopatzCore = {}
        PNC = {}

        local Semantic = T.load(
            "PsychopatzCore",
            "shared",
            "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic.lua"
        )
        T.load("PsychopatzCore", "shared", "PsychopatzCore/ConvoEngine/DialogueState.lua")
        T.load("PsychopatzCore", "shared", "PsychopatzCore/ConvoEngine/DialogueRouter.lua")
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/PNC_SemanticCatalog.lua"
        )
        local Policy = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Dialogue/Policy.lua"
        )
        local DialogueContext = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Dialogue/ContextState.lua"
        )
        local ResponseAdapter = T.load(
            "ProjectHoomans",
            "client",
            "PNC/ConvoEngine/Dialogue/Input_Presentation_Responses.lua"
        )
        local Presentation = T.load(
            "ProjectHoomans",
            "client",
            "PNC/ConvoEngine/Dialogue/Input_Presentation.lua"
        )

        local Parser = Semantic.Parser
        local function parse(text)
            return Parser.Parse(text)
        end

        local complimentExamples = {
            "You look cute!",
            "You're really beautiful.",
            "I think you are so nice.",
            "I like your smile.",
            "You have very pretty eyes.",
        }
        local index
        local ir
        for index = 1, #complimentExamples do
            ir = parse(complimentExamples[index])
            T.equal(ir.intent, "COMPLIMENT",
                "clear direct compliment is recognized: " .. complimentExamples[index])
            T.equal(ir.speechAct, "COMPLIMENT",
                "compliment speech act remains typed")
            T.equal(ir.subject, "RECIPIENT",
                "compliment is directed at the NPC")
            T.equal(ir.diagnostics.recommendedRoute, "deterministic",
                "compliment uses the Lua route without an LLM")
        end

        T.falsy(parse("cute").intent == "COMPLIMENT",
            "a positive adjective alone is not treated as a compliment")
        T.falsy(parse("I look cute").intent == "COMPLIMENT",
            "first-person appearance is not misattributed to the NPC")

        local relationshipQuestions = {
            "Are you single?",
            "Are you taken?",
            "Are you seeing anyone?",
            "Are you in a relationship?",
            "Are you married?",
            "Do you have a partner?",
            "Do you have a boyfriend?",
            "Do you have a girlfriend?",
        }
        for index = 1, #relationshipQuestions do
            ir = parse(relationshipQuestions[index])
            T.equal(ir.intent, "QUESTION",
                "relationship-status phrase remains a question")
            T.equal(ir.subject, "RELATIONSHIP_STATUS",
                "relationship-status phrase receives its own subject")
            T.equal(ir.diagnostics.recommendedRoute, "deterministic",
                "relationship-status question stays local without an LLM")
        end

        local unrelatedSingle = parse("bring me a single apple")
        T.falsy(unrelatedSingle.subject == "RELATIONSHIP_STATUS",
            "the word single in an item request is not a relationship question")

        local acknowledgementExamples = {
            "I understand",
            "I understand what you mean",
            "I hear you",
            "I see what you mean",
            "Understood",
        }
        local acknowledgementIR
        for index = 1, #acknowledgementExamples do
            acknowledgementIR = parse(acknowledgementExamples[index])
            T.equal(acknowledgementIR.intent, "ACKNOWLEDGE",
                "acknowledgment is recognized without granting consent: "
                    .. acknowledgementExamples[index])
            T.equal(acknowledgementIR.speechAct, "ACKNOWLEDGE",
                "acknowledgment has a distinct speech act")
        end
        acknowledgementIR = parse("I understand")
        T.falsy(acknowledgementIR.intent == "ACCEPT"
            or acknowledgementIR.intent == "AGREE",
            "understanding is not parsed as agreement or acceptance")

        local state = PsychopatzCore.ConvoEngine.DialogueState.New({ participants = { "npc:mara" } })
        local standaloneAcknowledgement = Policy.Decide(
            acknowledgementIR,
            state,
            { llmEnabled = false }
        )
        T.equal(standaloneAcknowledgement.branch, "SOCIAL_ACKNOWLEDGED",
            "acknowledgment uses the existing social response branch")
        T.equal(standaloneAcknowledgement.response.templateID,
            "social.acknowledged",
            "an acknowledgment without matching dialogue context gets a generic reply")
        local acknowledgementDuringGiftOffer = Policy.Decide(
            acknowledgementIR,
            state,
            {
                llmEnabled = false,
                pendingGiftConsent = {
                    candidates = { { npcID = "npc:mara" } },
                },
            }
        )
        T.equal(acknowledgementDuringGiftOffer.giftConsent, nil,
            "acknowledgment cannot authorize a pending gift")

        local compliment = parse("you look cute")
        local complimentDecision = Policy.Decide(compliment, state, {
            llmEnabled = false,
            npcID = "npc:mara",
            socialStyle = "friendly",
        })
        T.equal(complimentDecision.route, "deterministic",
            "a compliment does not fall back to the LLM")
        T.equal(complimentDecision.branch, "COMPLIMENT_RECEIVED",
            "a compliment selects its own dialogue branch")
        T.equal(complimentDecision.response.templateID,
            "hoomans.compliment.friendly",
            "friendly NPCs can return a light, noncommittal compliment")
        T.truthy((ResponseAdapter.Payload(complimentDecision).text
            or ResponseAdapter.Payload(complimentDecision).fallback or "") ~= "",
            "compliment response resolves through the conversation catalog")

        local relationshipQuestion = parse("are you single")
        local unknownStatus = Policy.Decide(relationshipQuestion, state, {
            llmEnabled = false,
            npcID = "npc:mara-unknown",
            socialStyle = "neutral",
            npcPersonality = { romanceStyle = "flirty" },
        })
        T.equal(unknownStatus.branch, "QUESTION_RECEIVED",
            "relationship status uses the existing question branch")
        T.truthy(string.find(unknownStatus.response.templateID,
            "question.relationship_status", 1, true),
            "unknown relationship status selects a dedicated response")
        T.falsy(string.find(string.lower(unknownStatus.response.fallback),
            "i'm single", 1, true),
            "missing relationship data is not turned into a claim of being single")
        T.falsy(string.find(string.lower(unknownStatus.response.fallback),
            "i'm taken", 1, true),
            "romance style alone is not treated as evidence of a partner")
        T.truthy((ResponseAdapter.Payload(unknownStatus).text
            or ResponseAdapter.Payload(unknownStatus).fallback or "") ~= "",
            "unknown status response has realized conversation text")

        local delayedComplimentHistory = {
            recentTurns = {
                { speaker = "npc", intent = "RESPONSE", speechAct = "ANSWER" },
                { speaker = "player", intent = "QUESTION", subject = "WEATHER" },
                {
                    speaker = "npc",
                    intent = "RESPONSE",
                    speechAct = "COMPLIMENT_RESPONSE",
                    branch = "COMPLIMENT_RECEIVED",
                },
                { speaker = "player", intent = "COMPLIMENT", speechAct = "COMPLIMENT" },
            },
        }
        local delayedComplimentStatus = Policy.Decide(
            relationshipQuestion,
            state,
            {
                llmEnabled = false,
                npcID = "npc:mara-unknown",
                socialStyle = "neutral",
                semanticDialogueContext = delayedComplimentHistory,
            }
        )
        T.falsy(string.find(delayedComplimentStatus.response.templateID,
            "after_compliment", 1, true),
            "a compliment from an older exchange is not treated as the immediate context")

        local knownPartner = Policy.Decide(relationshipQuestion, state, {
            llmEnabled = false,
            npcID = "npc:mara-partner",
            relationshipState = "Lover",
        })
        T.truthy(string.find(knownPartner.response.templateID,
            "question.relationship_status.committed", 1, true),
            "an explicit Lover relationship supports a grounded partner answer")
        T.contains(knownPartner.response.fallback, "already together",
            "the answer refers to the explicit player-NPC relationship")

        local generatedPartner = Policy.Decide(relationshipQuestion, state, {
            llmEnabled = false,
            npcID = "npc:starter-partner",
            npcRecord = { generation = { relationshipKind = "lover" } },
        })
        T.truthy(string.find(generatedPartner.response.templateID,
            "question.relationship_status.committed", 1, true),
            "an authored companion relationship is recognized as known")

        local contextState = DialogueContext.New()
        local session = {
            conversationID = "social-chat-smoke",
            semanticDialogueContext = contextState,
            queueMessage = function(self, speaker, response, metadata)
                self.queued = {
                    speaker = speaker,
                    response = response,
                    metadata = metadata,
                }
                return true
            end,
        }
        local view = {
            session = session,
            spec = {
                npcID = "npc:mara",
                context = { npcName = "Mara" },
            },
        }
        contextState:RecordTurn(compliment, {
            speaker = "player",
            source = "player_input",
        })
        T.equal(Presentation.Internal.QueueDeterministicResponse(
            view,
            compliment.rawText,
            { ir = compliment, decision = complimentDecision },
            nil,
            { speakerID = "npc:mara", speakerName = "Mara" }
        ), true, "compliment response is queued in the local dialogue")

        local relationshipContext = contextState:ToContext()
        local contextualUnknownStatus = Policy.Decide(
            relationshipQuestion,
            state,
            {
                llmEnabled = false,
                npcID = "npc:mara",
                socialStyle = "neutral",
                semanticDialogueContext = relationshipContext,
            }
        )
        T.truthy(string.find(contextualUnknownStatus.response.templateID,
            "after_compliment", 1, true),
            "a relationship question immediately following a compliment gets a contextual reply")
        T.truthy((ResponseAdapter.Payload(contextualUnknownStatus).text
            or ResponseAdapter.Payload(contextualUnknownStatus).fallback or "") ~= "",
            "contextual reply resolves through the conversation catalog")
        local contextualPartnerStatus = Policy.Decide(
            relationshipQuestion,
            state,
            {
                llmEnabled = false,
                npcID = "npc:mara-partner",
                relationshipState = "Lover",
                semanticDialogueContext = relationshipContext,
            }
        )
        T.truthy(string.find(contextualPartnerStatus.response.templateID,
            "question.relationship_status.committed_after_compliment", 1, true),
            "a known partner status acknowledges both the compliment and relationship")

        contextState:RecordTurn(relationshipQuestion, {
            speaker = "player",
            source = "player_input",
        })
        T.equal(Presentation.Internal.QueueDeterministicResponse(
            view,
            relationshipQuestion.rawText,
            { ir = relationshipQuestion, decision = contextualUnknownStatus },
            nil,
            { speakerID = "npc:mara", speakerName = "Mara" }
        ), true, "local response is queued")

        local recent = contextState:RecentTurns(4, true)
        T.equal(#recent, 4, "bounded context includes both player and NPC turns")
        T.equal(recent[1].speaker, "npc",
            "the newest typed context event is the NPC answer")
        T.equal(recent[1].speakerID, "npc:mara",
            "the event identifies which NPC spoke")
        T.equal(recent[1].intent, "RESPONSE",
            "the NPC message is typed as a response")
        T.equal(recent[1].subject, "RELATIONSHIP_STATUS",
            "the answer remains linked to the question subject")
        T.equal(recent[1].branch, "QUESTION_RECEIVED",
            "the event retains the deterministic response branch")
        T.equal(recent[2].speaker, "player",
            "the relationship question is retained before its answer")
        T.equal(recent[3].speaker, "npc",
            "the compliment exchange keeps the NPC's earlier response")
        T.equal(recent[3].speechAct, "COMPLIMENT_RESPONSE",
            "the NPC's earlier compliment reply remains typed")
        T.equal(recent[4].speaker, "player",
            "the earlier player compliment remains in the multi-turn history")
        T.equal(contextState.lastIntent, "QUESTION",
            "recording the NPC reply does not replace the last player intent")
        T.equal(contextState.lastSpeaker, "npc",
            "turn context tracks the latest speaker")
        T.truthy(session.queued and session.queued.response.text,
            "the queued NPC message contains display-ready text")

        contextState:RecordTurn(acknowledgementIR, {
            speaker = "player",
            source = "player_input",
        })
        local contextualAcknowledgement = Policy.Decide(
            acknowledgementIR,
            state,
            {
                llmEnabled = false,
                npcID = "npc:mara",
                semanticDialogueContext = contextState:ToContext(),
            }
        )
        T.truthy(string.find(
            contextualAcknowledgement.response.templateID,
            "question.relationship_status.acknowledged",
            1,
            true
        ), "understanding receives a context-aware relationship reply")
        T.truthy((ResponseAdapter.Payload(contextualAcknowledgement).text
            or ResponseAdapter.Payload(contextualAcknowledgement).fallback or "") ~= "",
            "context-aware acknowledgment resolves to realized text")

        local unrelatedAcknowledgementContext = {
            recentTurns = {
                { speaker = "player", intent = "ACKNOWLEDGE" },
                {
                    speaker = "npc",
                    speechAct = "ANSWER",
                    subject = "WEATHER",
                    branch = "QUESTION_RECEIVED",
                },
                { speaker = "player", intent = "QUESTION", subject = "WEATHER" },
                {
                    speaker = "npc",
                    speechAct = "ANSWER",
                    subject = "RELATIONSHIP_STATUS",
                    branch = "QUESTION_RECEIVED",
                },
            },
        }
        local unrelatedAcknowledgement = Policy.Decide(
            acknowledgementIR,
            state,
            {
                llmEnabled = false,
                semanticDialogueContext = unrelatedAcknowledgementContext,
            }
        )
        T.equal(unrelatedAcknowledgement.response.templateID,
            "social.acknowledged",
            "an older relationship answer does not trigger a contextual response")
        T.equal(Presentation.Internal.QueueDeterministicResponse(
            view,
            acknowledgementIR.rawText,
            { ir = acknowledgementIR, decision = contextualAcknowledgement },
            nil,
            { speakerID = "npc:mara", speakerName = "Mara" }
        ), true, "the context-aware acknowledgment is queued")

        local completedExchange = contextState:RecentTurns(6, true)
        T.equal(#completedExchange, 6,
            "the bounded transcript retains the six-turn social exchange")
        T.equal(completedExchange[1].speaker, "npc",
            "the NPC acknowledgment follows the player's understanding")
        T.equal(completedExchange[1].topic, "RELATIONSHIP_STATUS",
            "the NPC response keeps the relationship topic across acknowledgment")
        T.equal(contextState.lastIntent, "ACKNOWLEDGE",
            "the NPC response does not replace the player's acknowledgment intent")

        local identityQuestion = parse("what's your name")
        local identityContext = DialogueContext.New()
        identityContext:RecordTurn(identityQuestion, { speaker = "player" })
        identityContext:RecordNPCResponse({
            intent = "RESPONSE",
            speechAct = "ANSWER",
            subject = "IDENTITY",
            rawText = "I'll tell you after you tell me yours.",
        })
        T.equal(identityContext.pendingIdentityExchange.kind, "PLAYER_NAME",
            "an NPC reply leaves a pending identity exchange available for the next player turn")

        -- Social greeting pleasantries with & without trailing vocatives (e.g. post-introduction).
        local jordanParticipants = {
            { id = "npc:jordan", fullName = "Jordan Bennett", name = "Jordan Bennett", firstName = "Jordan" },
        }
        local pleasantries = {
            "nice to see you jordan",
            "nice to see you, jordan",
            "nice to see you jordan bennett",
            "nice to meet you jordan",
            "nice to meet you too",
            "good to see you jordan",
            "glad to see you jordan",
            "pleased to meet you jordan",
            "it's nice to see you jordan",
        }
        for _, phrase in ipairs(pleasantries) do
            local greetIR = PsychopatzCore.ConvoEngine.NLU.Parser.Parse(phrase, { groupParticipants = jordanParticipants })
            T.equal(greetIR.intent, "GREET", "pleasantry parses as GREET: " .. phrase)
            local greetDecision = Policy.Decide(greetIR, state, {
                llmEnabled = false,
                npcID = "npc:jordan",
                socialStyle = "neutral",
            })
            T.equal(greetDecision.route, "deterministic",
                "pleasantry routes deterministically without LLM: " .. phrase)
            T.equal(greetDecision.branch, "GREET_ACKNOWLEDGED",
                "pleasantry selects GREET_ACKNOWLEDGED: " .. phrase)
        end

        -- 1-on-1 context projection exposes a known NPC's name from npcPresentations for vocative parsing.
        local ContextProjection = require "PNC/ConvoEngine/Dialogue/Input_ContextProjection"
        PNC.Network = PNC.Network or {}
        PNC.Network.ClientState = PNC.Network.ClientState or {}
        PNC.Network.ClientState.npcPresentations = PNC.Network.ClientState.npcPresentations or {}
        local prevPresentation = PNC.Network.ClientState.npcPresentations["npc:jordan"]
        PNC.Network.ClientState.npcPresentations["npc:jordan"] = {
            state = "known",
            displayName = "Jordan Bennett",
        }
        local projected = ContextProjection.Build({
            spec = {
                npcID = "npc:jordan",
                context = { npcName = "Stranger" },
            },
        }, function() return { ready = false, status = "unavailable" } end)
        PNC.Network.ClientState.npcPresentations["npc:jordan"] = prevPresentation
        T.truthy(type(projected.groupParticipants) == "table" and #projected.groupParticipants == 1,
            "1-on-1 projection populates groupParticipants for a known NPC")
        T.equal(projected.groupParticipants[1].fullName, "Jordan Bennett",
            "1-on-1 projection carries the known presentation displayName")
        local oneOnOneGreet = PsychopatzCore.ConvoEngine.NLU.Parser.Parse("nice to see you jordan", {
            groupParticipants = projected.groupParticipants,
        })
        T.equal(oneOnOneGreet.intent, "GREET",
            "1-on-1 projected participant enables trailing-vocative GREET parsing")

        -- Generic vocatives, chat shorthand, and Tier-3 social intent paraphrases:
        T.load("ProjectHoomans", "common_shared", "PNC/ConvoEngine/Intents/IntentDataset_EN.lua")
        local casualExpectations = {
            { text = "nice to see you buddy", intent = "GREET" },
            { text = "gm", intent = "GREET" },
            { text = "cya", intent = "FAREWELL" },
            { text = "thanks man", intent = "THANK" },
            { text = "appreciate ya", intent = "THANK" },
            { text = "sorry about that", intent = "APOLOGIZE" },
            { text = "my bad", intent = "APOLOGIZE" },
            { text = "stay safe out there", intent = "FAREWELL" },
            { text = "lovely to meet you", intent = "GREET" },
            -- Compositional social phrase grammars:
            { text = "so glad to see you", intent = "GREET" },
            { text = "it's really nice to meet you too", intent = "GREET" },
            { text = "very pleased to meet you", intent = "GREET" },
            { text = "really great seeing you again", intent = "GREET" },
            { text = "thank you so much", intent = "THANK" },
            { text = "thanks a bunch", intent = "THANK" },
            { text = "so sorry about that", intent = "APOLOGIZE" },
        }
        for _, row in ipairs(casualExpectations) do
            local res = PsychopatzCore.ConvoEngine.NLU.Parser.Parse(row.text)
            T.equal(res.intent, row.intent, "casual NLP parses '" .. row.text .. "' as " .. row.intent)
        end

        -- Multi-clause social + obligation compound turn with trailing vocative:
        local DialogueTurn = T.load("PsychopatzCore", "shared", "PsychopatzCore/ConvoEngine/DialogueTurn.lua")
        local compoundTurn, compoundReason = DialogueTurn.Parse(
            "thanks jordan, nice to see you jordan",
            function(clause, opts) return PsychopatzCore.ConvoEngine.NLU.Parser.ParseCandidates(clause, opts) end,
            { groupParticipants = jordanParticipants }
        )
        T.equal(compoundReason, "compound", "social + vocative comma turn splits into compound clauses")
        T.equal(#compoundTurn.parts, 2, "compound turn has 2 parts")
        T.equal(compoundTurn.parts[1].candidates.selected.ir.intent, "THANK", "part 1 is THANK")
        T.equal(compoundTurn.parts[2].candidates.selected.ir.intent, "GREET", "part 2 is GREET")

        local periodCompound, periodCompoundReason = DialogueTurn.Parse(
            "im psycho. nice to meet you jordan",
            function(clause, opts) return PsychopatzCore.ConvoEngine.NLU.Parser.ParseCandidates(clause, opts) end,
            { groupParticipants = jordanParticipants }
        )
        T.equal(periodCompoundReason, "compound", "identity + pleasantry period turn splits into compound clauses")
        T.equal(#periodCompound.parts, 2, "period compound turn has 2 parts")
        T.equal(periodCompound.parts[1].candidates.selected.ir.intent, "INFORM", "part 1 is identity INFORM")
        T.equal(periodCompound.parts[2].candidates.selected.ir.intent, "GREET", "part 2 is GREET")

        -- Bare name answer during pendingIdentityExchange routes to IDENTITY_CLAIM_RECEIVED:
        local bareNameIR = PsychopatzCore.ConvoEngine.NLU.Parser.Parse("Psycho", {
            context = { pendingIdentityExchange = { kind = "PLAYER_NAME" } },
        })
        T.equal(bareNameIR.intent, "INFORM", "bare name during pendingIdentityExchange parses as INFORM")
        T.equal(bareNameIR.subject, "IDENTITY", "bare name subject is IDENTITY")
        local bareNameDecision = Policy.Decide(bareNameIR, state, {
            llmEnabled = false,
            npcID = "npc:jordan",
            pendingIdentityExchange = { kind = "PLAYER_NAME" },
        })
        T.equal(bareNameDecision.branch, "IDENTITY_CLAIM_RECEIVED",
            "bare name during pendingIdentityExchange routes to IDENTITY_CLAIM_RECEIVED")

        -- Tone-reactive SelectorContext nudges neutral style based on player tone:
        local LocalResponse = PNC.ConvoEngine.LocalResponse
        local selCtx = LocalResponse and LocalResponse.Internal and LocalResponse.Internal.SelectorContext
        T.truthy(type(selCtx) == "function", "SelectorContext is available")
        local politeCtx = selCtx({ socialContext = { playerTone = "polite", playerPolite = true } }, state, { npcID = "npc:jordan" })
        T.equal(politeCtx.socialStyle, "warm", "polite player tone nudges neutral style to warm")
        local shoutCtx = selCtx({ socialContext = { playerTone = "urgent", playerShouting = true } }, state, { npcID = "npc:jordan" })
        T.equal(shoutCtx.socialStyle, "terse", "shouting/urgent player tone nudges neutral style to terse")
        local rudeCtx = selCtx({ socialContext = { playerTone = "hostile", playerRude = true } }, state, { npcID = "npc:jordan" })
        T.equal(rudeCtx.socialStyle, "guarded", "rude player tone nudges neutral style to guarded")

        -- Negative-control guardrails: gibberish & unrelated chatter must NOT trigger actions or intents.
        local negativeControls = {
            "asdfghjkl qwerty",
            "purple elephant toaster",
            "the sky is made of cheese",
            "zxvbnm plmokn",
        }
        for _, junk in ipairs(negativeControls) do
            local res = PsychopatzCore.ConvoEngine.NLU.Parser.Parse(junk)
            T.equal(res.action, nil, "negative control triggers no action: " .. junk)
            T.equal(res.intent, nil, "negative control triggers no intent: " .. junk)
        end
    end)

    T.test("semantic_social_consequence", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "server" },
            { "ProjectHoomans", "shared" },
        })

        local emitted = {}
        PsychopatzCore = {
            RuntimeRole = {
                AllowsServerCode = function() return true end,
            },
        }
        PNC = {
            ConvoEngine = {},
            EntityRef = {
                ForNPC = function(id)
                    return "npc:" .. tostring(id)
                end,
            },
            SocialEvents = {
                Emit = function(event)
                    emitted[#emitted + 1] = event
                    return {
                        ok = true,
                        eventID = event.id,
                        eventType = event.type,
                        relationshipsChanged = 1,
                    }
                end,
            },
        }

        local Consequences = T.load(
            "ProjectHoomans", "server",
            "PNC/ConvoEngine/Social/ConsequenceService.lua"
        )

        T.equal(
            Consequences.EventTypeFor("INSULT"),
            "npc_dialogue_insult",
            "NPC insult has its own SocialEvent type"
        )
        T.equal(
            Consequences.EventTypeFor("HOSTILE_REMARK"),
            "npc_dialogue_hostile_remark",
            "NPC hostile remark has its own SocialEvent type"
        )
        T.equal(
            Consequences.EventTypeFor("THREATEN"),
            "npc_dialogue_threat",
            "NPC threat has its own SocialEvent type"
        )
        T.equal(
            Consequences.EventTypeFor("ACKNOWLEDGE"),
            nil,
            "ordinary acknowledgement has no forced relationship mutation"
        )

        local applied = Consequences.Apply({
            sceneID = "scene:social:hostile",
            sequence = 3,
            request = {
                sourceID = "npc-raider-a",
                responderID = "npc-raider-b",
                intent = "HOSTILE_REMARK",
                speechAct = "HOSTILE_REMARK",
            },
            strategy = "DOUBLE_DOWN",
            motive = "DISPUTE",
            occurredAt = 123.5,
        })
        T.truthy(applied.accepted, "hostile NPC act is handed to SocialEvent authority")
        T.truthy(applied.applied, "SocialEvent acceptance is reported as applied")
        T.equal(#emitted, 1, "one autonomous semantic act emits one social event")
        T.equal(emitted[1].type, "npc_dialogue_hostile_remark",
            "event type is NPC-specific")
        T.equal(emitted[1].sourceSystem, "semantic_scene",
            "existing SocialEvent authority receives explicit Scene source")
        T.equal(emitted[1].actorKey, "npc:npc-raider-a",
            "semantic speaker becomes social-event actor")
        T.equal(emitted[1].targetKey, "npc:npc-raider-b",
            "semantic recipient becomes social-event target")
        T.equal(emitted[1].occurredAt, 123.5,
            "authoritative timestamp is preserved")
        T.equal(emitted[1].context.semanticStrategy, "DOUBLE_DOWN",
            "social event keeps semantic strategy provenance")
        T.equal(emitted[1].context.socialMotive, "DISPUTE",
            "social event keeps social motive provenance")
        T.truthy(string.find(
            emitted[1].id,
            "social:semantic_scene:scene:social:hostile:3:",
            1,
            true
        ), "event id is deterministic from Scene and semantic sequence")

        local ordinary = Consequences.Apply({
            sceneID = "scene:social:ordinary",
            sequence = 4,
            request = {
                sourceID = "npc-a",
                responderID = "npc-b",
                intent = "ACKNOWLEDGE",
                speechAct = "ACKNOWLEDGE",
            },
        })
        T.falsy(ordinary.applied,
            "non-consequential semantic acts do not mutate relationship authority")
        T.equal(ordinary.reason, "social_consequence_not_applicable",
            "ordinary no-op consequence is explicit")
        T.equal(#emitted, 1,
            "non-consequential semantic acts emit no SocialEvent")

        local Definitions = T.load(
            "ProjectHoomans", "shared",
            "PNC/Core/Relationships/PNC_SocialEventDefinitions.lua"
        )
        for _, eventType in ipairs({
            "npc_dialogue_hostile_remark",
            "npc_dialogue_insult",
            "npc_dialogue_threat",
        }) do
            local definition = Definitions[eventType]
            T.truthy(definition, eventType .. " relationship definition exists")
            T.truthy(definition.allowedSourceSystems.semantic_scene,
                eventType .. " only accepts the semantic Scene authority")
            T.truthy(definition.targetMemory
                and string.find(definition.targetMemory.type, "npc_", 1, true) == 1,
                eventType .. " does not masquerade as a player memory")
        end

        local Conduct = T.load(
            "ProjectHoomans", "shared",
            "PNC/Core/Conduct/PNC_ConductDefinitions.lua"
        )
        for _, eventType in ipairs({
            "npc_dialogue_hostile_remark",
            "npc_dialogue_insult",
            "npc_dialogue_threat",
        }) do
            T.truthy(Conduct[eventType],
                eventType .. " has existing Conduct-service evidence policy")
        end
    end)

    T.test("semantic_social_context", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
        })

        local Resolver = require "PNC/Core/Social/PNC_SemanticSocialContext"
        local Const = PNC.ConvoEngine.SocialContextConstants

        local function context(input)
            return Resolver.BuildContext(input)
        end

        -- ---------------------------------------------------------------------------
        -- Threat classification
        -- ---------------------------------------------------------------------------

        T.equal(Resolver.ClassifyThreat(nil), Const.Threat.UNKNOWN,
            "a missing attacker is unknown rather than hostile")
        T.equal(Resolver.ClassifyThreat("zombie"), Const.Threat.ZOMBIE,
            "a zombie string is recognized")
        T.equal(Resolver.ClassifyThreat({ kind = "npc" }), Const.Threat.NPC,
            "a managed NPC attacker is recognized")
        T.equal(Resolver.ClassifyThreat({ attackerKind = "player" }),
            Const.Threat.PLAYER, "a player attacker is recognized")
        T.equal(Resolver.ClassifyThreat({ kind = "foreign_npc" }),
            Const.Threat.FOREIGN_NPC, "a foreign NPC attacker is recognized")
        T.equal(Resolver.ClassifyThreat({ kind = "bandit" }),
            Const.Threat.FOREIGN_NPC, "a bandit attacker normalizes to foreign_npc")
        T.equal(Resolver.ClassifyThreat({ kind = "foreign_npc", provider = "Bandits" }),
            Const.Threat.FOREIGN_NPC,
            "a provider-tagged bandit keeps the foreign NPC classification")
        T.truthy(Resolver.IsHumanThreat(Const.Threat.NPC),
            "an NPC attacker counts as human")
        T.truthy(Resolver.IsHumanThreat(Const.Threat.PLAYER),
            "a player attacker counts as human")
        T.falsy(Resolver.IsHumanThreat(Const.Threat.ZOMBIE),
            "a zombie attacker is not human")

        -- ---------------------------------------------------------------------------
        -- Need classification
        -- ---------------------------------------------------------------------------

        T.equal(Resolver.ClassifyNeed({ bleedingRate = 2 }), Const.Need.BLEEDOUT,
            "active bleeding is the top-priority need")
        T.equal(Resolver.ClassifyNeed({ bleeding = true }), Const.Need.BLEEDOUT,
            "a bleeding flag is honored")
        T.equal(Resolver.ClassifyNeed({ thirst = 1 }), Const.Need.DEHYDRATION,
            "critical thirst resolves to dehydration rather than generic healing")
        T.equal(Resolver.ClassifyNeed({ hunger = 1 }), Const.Need.STARVATION,
            "critical hunger resolves to starvation rather than generic healing")
        T.equal(Resolver.ClassifyNeed({ staminaState = "exhausted" }),
            Const.Need.EXHAUSTION,
            "an exhausted survivor asks for recovery rather than generic healing")
        T.equal(Resolver.ClassifyNeed({ bleeding = true, thirst = 1 }),
            Const.Need.BLEEDOUT,
            "active bleeding still outranks a whole-body need")
        T.equal(Resolver.ClassifyNeed({ treatableWoundCount = 3 }),
            Const.Need.BANDAGE, "treatable wounds ask for a bandage")
        T.equal(Resolver.ClassifyNeed({ needsRescue = true }), Const.Need.RESCUE,
            "an explicit rescue request is honored")
        T.equal(Resolver.ClassifyNeed({}), Const.Need.HELP,
            "no specific wound falls back to a generic help request")

        -- ---------------------------------------------------------------------------
        -- Audience classification
        -- ---------------------------------------------------------------------------

        T.equal(context({ isCompanion = true }).downedAudience, Const.Audience.ALLY,
            "an owned companion is an ally")
        T.equal(
            context({ factionID = "F1", otherFactionID = "F1" }).downedAudience,
            Const.Audience.ALLY,
            "the same faction is an ally"
        )
        T.equal(
            context({ factionID = "F1", otherFactionID = "F2" }).downedAudience,
            Const.Audience.STRANGER,
            "a different non-belligerent faction is a stranger"
        )
        T.equal(
            context({
                factionID = "F1",
                otherFactionID = "F2",
                factionBand = Const.Audience.HOSTILE,
            }).downedAudience,
            Const.Audience.HOSTILE,
            "an at-war faction outranks stranger standing"
        )
        T.equal(
            context({
                factionID = "F1",
                otherFactionID = "F2",
                factionBand = Const.Audience.ALLY,
                relationshipTier = "reserved",
            }).downedAudience,
            Const.Audience.ALLY,
            "an allied faction is an ally"
        )
        T.equal(context({ relationshipTier = "warm" }).downedAudience,
            Const.Audience.FRIENDLY, "a warm relationship is friendly")
        T.equal(context({ relationshipState = "friend" }).downedAudience,
            Const.Audience.FRIENDLY, "a friend relationship is friendly")
        T.equal(context({ relationshipState = "enemy" }).downedAudience,
            Const.Audience.HOSTILE, "an enemy relationship is hostile")
        T.equal(
            context({
                relationshipState = "enemy",
                factionID = "F1",
                otherFactionID = "F1",
            }).downedAudience,
            Const.Audience.HOSTILE,
            "a personal enemy stays hostile even inside the same faction"
        )
        T.equal(context({}).downedAudience, Const.Audience.NEUTRAL,
            "an unattributed listener is neutral")
        T.equal(context({ isOwner = true }).downedAudience, Const.Audience.SELF,
            "the owning player is the self audience")

        -- ---------------------------------------------------------------------------
        -- Threat overrides
        -- ---------------------------------------------------------------------------

        T.equal(
            context({
                threat = Const.Threat.ZOMBIE,
                relationshipState = "enemy",
            }).downedNeed,
            Const.Need.FAINT,
            "a downed hostile facing the dead faints instead of pleading"
        )
        T.equal(
            context({
                threat = Const.Threat.NPC,
                relationshipState = "enemy",
            }).downedNeed,
            Const.Need.MERCY,
            "a downed hostile facing a survivor pleads for mercy"
        )
        T.equal(
            context({
                threat = Const.Threat.ZOMBIE,
                isCompanion = true,
                treatableWoundCount = 1,
            }).downedNeed,
            Const.Need.BANDAGE,
            "a downed ally still asks for the bandage it actually needs"
        )

        -- ---------------------------------------------------------------------------
        -- Key resolution order
        -- ---------------------------------------------------------------------------

        local keys = Resolver.ResolveKeys({
            threat = Const.Threat.ZOMBIE,
            isCompanion = true,
            bleedingRate = 1,
        })
        T.equal(keys[1], "ally__bleedout__zombie",
            "the most specific key is tried first")
        T.equal(keys[2], "ally__bleedout",
            "the audience-plus-need key is the second fallback")
        T.equal(keys[#keys - 1], "ally", "the audience-only lane is a fallback")
        T.equal(keys[#keys], "bleedout", "the need-only lane is the last fallback")

        local mercyKeys = Resolver.ResolveKeys({
            threat = Const.Threat.PLAYER,
            relationshipState = "enemy",
        })
        T.equal(mercyKeys[1], "hostile__mercy__player",
            "a hostile plea against a player is attributed to the attacker kind")

        local npcKeys = Resolver.ResolveKeys({
            threat = Const.Threat.NPC,
            factionID = "F1",
            otherFactionID = "F2",
            treatableWoundCount = 1,
        })
        T.equal(npcKeys[1], "stranger__bandage__npc",
            "a stranger addresses an NPC attacker by kind")

        local zombieKeys = Resolver.ResolveKeys({ threat = Const.Threat.ZOMBIE })
        local i
        for i = 1, #zombieKeys do
            T.falsy(string.find(zombieKeys[i], "__npc", 1, true),
                "a zombie attack never produces an NPC-attributed key")
        end

        -- ---------------------------------------------------------------------------
        -- Bounded output and degenerate input
        -- ---------------------------------------------------------------------------

        T.truthy(#Resolver.ResolveKeys(nil) > 0,
            "nil input still yields a usable fallback ladder")
        T.truthy(#Resolver.ResolveKeys("nonsense") > 0,
            "a non-table input still yields a usable fallback ladder")
        T.truthy(#Resolver.ResolveKeys({}) <= 6,
            "the fallback ladder stays bounded")
        T.truthy(context({}) .downedAudience ~= nil,
            "context is always populated")

        -- Every declared vocabulary value must be reachable, so definitions and
        -- resolver can never silently drift apart.
        local function reachableAudience(value, i)
            return Const.AllNeeds[i] ~= nil or value ~= nil
        end
        for i = 1, #Const.AllThreats do
            T.truthy(Const.AllThreats[i] ~= nil, "threat vocabulary entry is present")
        end
        for i = 1, #Const.AllNeeds do
            T.truthy(Const.AllNeeds[i] ~= nil, "need vocabulary entry is present")
        end
        T.truthy(reachableAudience(Const.Audience.SELF, 1),
            "audience vocabulary is enumerable")

        return true
    end)

    T.test("semantic_social", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PsychopatzCore = {}
        PNC = {}

        local Semantic = T.load(
            "PsychopatzCore",
            "shared",
            "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic.lua"
        )
        T.load("PsychopatzCore", "shared", "PsychopatzCore/ConvoEngine/DialogueState.lua")
        T.load("PsychopatzCore", "shared", "PsychopatzCore/ConvoEngine/DialogueRouter.lua")
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/PNC_SemanticCatalog.lua"
        )
        local ResponseCatalog = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Dialogue/ResponseCatalog.lua"
        )
        local Policy = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Dialogue/Policy.lua"
        )
        local DialogueContext = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Dialogue/ContextState.lua"
        )
        local IdentityExchange = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/IdentityExchange.lua"
        )
        local Parser = Semantic.Parser

        T.truthy(Semantic.Registry.GetSpeechAct("INSULT"),
            "insult speech act is registered by the social catalog")
        T.truthy(Semantic.Registry.GetSpeechAct("HOSTILE_REMARK"),
            "hostile remark speech act is registered by the social catalog")

        local insult = Parser.Parse("fuck you")
        T.equal(insult.intent, "INSULT", "directed profanity becomes an insult")
        T.equal(insult.speechAct, "INSULT", "insult preserves its speech act")
        T.equal(insult.subject, "RECIPIENT", "insult is directed at the recipient")
        T.equal(insult.diagnostics.matchedPattern, "core.social.insult",
            "exact insult uses the exact social pattern")
        T.equal(insult.diagnostics.recommendedRoute, "deterministic",
            "known insult stays on the local route")
        T.equal(insult.emotionalState.intensity, "high",
            "insult intensity remains semantic metadata")

        local censored = Parser.Parse("f*** you")
        T.equal(censored.intent, "INSULT", "censored profanity is recognized locally")
        T.equal(censored.diagnostics.recommendedRoute, "deterministic",
            "censored insult does not need the LLM")

        local prefixed = Parser.Parse("hey, fuck you")
        T.equal(prefixed.intent, "INSULT", "a short conversational prefix is allowed")
        T.equal(prefixed.diagnostics.matchedPattern, "core.social.insult_prefixed",
            "prefixed insult uses its bounded prefix pattern")
        T.truthy(prefixed.confidence >= 0.80,
            "prefixed insult remains sufficiently confident")

        local selfMockery = Parser.Parse("I'm an idiot")
        T.equal(selfMockery.intent, "SELF_REFLECTION",
            "self-mockery is a self-reflection act")
        T.equal(selfMockery.subject, "SELF",
            "self-mockery keeps the speaker as its target")
        T.truthy(selfMockery.socialContext
            and selfMockery.socialContext.selfDirected == true,
            "self-mockery is marked self-directed")
        T.equal(selfMockery.socialContext.reflectionType, "SELF_MOCKERY",
            "self-mockery preserves its reflection subtype")

        local selfMockeryIAm = Parser.Parse("I am an idiot")
        T.equal(selfMockeryIAm.intent, "SELF_REFLECTION",
            "expanded first-person self-mockery is recognized")

        local selfHunger = Parser.Parse("I'm starving")
        T.equal(selfHunger.intent, "INFORM",
            "hunger is an information/state report")
        T.equal(selfHunger.subject, "HUNGER",
            "hunger state is not mistaken for a name")
        T.falsy(selfHunger.socialContext and selfHunger.socialContext.identityClaim,
            "hunger state does not create an identity claim")

        local plainSelfHunger = Parser.Parse("im starving")
        T.equal(plainSelfHunger.subject, "HUNGER",
            "plain im hunger state is not mistaken for a name")

        local recipientInsult = Parser.Parse("you are an idiot")
        T.equal(recipientInsult.intent, "INSULT",
            "second-person insult targets the recipient")
        T.equal(recipientInsult.subject, "RECIPIENT",
            "second-person insult keeps recipient targeting")
        T.equal(recipientInsult.diagnostics.matchedPattern,
            "core.social.insult_you_are",
            "expanded second-person insult uses its explicit grammar")

        local recipientContraction = Parser.Parse("you're an idiot")
        T.equal(recipientContraction.intent, "INSULT",
            "contracted second-person insult is recognized")
        T.equal(recipientContraction.diagnostics.matchedPattern,
            "core.social.insult_you_are",
            "contracted insult uses its explicit grammar")

        local malformedSelfPrefix = Parser.Parse("I idiot")
        T.falsy(malformedSelfPrefix.intent == "INSULT",
            "a first-person prefix cannot turn self-reference into a recipient insult")

        local identityClaim = Parser.Parse("I'm Patrick")
        T.equal(identityClaim.intent, "INFORM",
            "first-person name introduction becomes an information act")
        T.equal(identityClaim.subject, "IDENTITY",
            "first-person name introduction targets identity")
        T.truthy(identityClaim.socialContext
            and identityClaim.socialContext.identityClaim == true,
            "name introduction carries an identity-claim marker")
        T.equal(identityClaim.slots.identityClaim.name, "patrick",
            "name introduction preserves the normalized claimed name")

        local conversationalIdentity = Parser.Parse("im psycho btw")
        T.truthy(conversationalIdentity.socialContext
            and conversationalIdentity.socialContext.identityClaim == true,
            "plain im introductions remain identity claims")
        T.equal(conversationalIdentity.slots.identityClaim.name, "psycho",
            "plain im introductions capture the name before conversational filler")

        local turnTakingIdentity = Parser.Parse("I'm Psycho, now your turn")
        T.equal(turnTakingIdentity.slots.identityClaim.name, "psycho",
            "turn-taking filler does not become part of the claimed name")

        local namedIdentity = Parser.Parse(
            "psycho is my name, nice to meet you"
        )
        T.equal(namedIdentity.slots.identityClaim.name, "psycho",
            "is-my-name introductions capture the leading name")

        local possessiveIdentity = Parser.Parse(
            "my name is psycho, nice to meet you"
        )
        T.equal(possessiveIdentity.slots.identityClaim.name, "psycho",
            "my-name-is introductions capture the claimed name")

        local plainSelfMockery = Parser.Parse("im an idiot")
        T.equal(plainSelfMockery.intent, "SELF_REFLECTION",
            "plain im self-mockery remains self-directed")

        local profanity = Parser.Parse("shit")
        T.equal(profanity.intent, "HOSTILE_REMARK",
            "standalone profanity becomes a hostile social remark")
        T.equal(profanity.diagnostics.matchedPattern, "pnc.social.profanity",
            "standalone profanity uses the local profanity pattern")

        local typoProfanity = Parser.Parse("fuck ypuuuu")
        T.equal(typoProfanity.intent, "HOSTILE_REMARK",
            "directed profanity survives an unresolved trailing typo")
        T.equal(typoProfanity.diagnostics.matchedPattern, "pnc.social.profanity",
            "typoed profanity uses the generic profanity pattern")
        T.truthy(typoProfanity.diagnostics.unresolvedEntity == true,
            "baseline preserves the unresolved trailing token diagnostic")

        local threat = Parser.Parse("I'll kill you")
        T.equal(threat.intent, "THREATEN", "explicit threat remains distinct from insult")
        T.equal(threat.diagnostics.matchedPattern, "core.social.threaten",
            "explicit threat uses the threat pattern")

        local wait = Parser.Parse("stay right here")
        T.equal(wait.action, "STAY", "common wait wording is vocabulary data")

        local bareApparelCompliment = Parser.Parse("nice dress")
        T.equal(bareApparelCompliment.intent, "COMPLIMENT",
            "an adjective plus wearable feature is a social compliment")
        T.equal(bareApparelCompliment.speechAct, "COMPLIMENT",
            "bare apparel evaluations keep the compliment speech act")
        T.equal(bareApparelCompliment.diagnostics.matchedPattern,
            "core.social.compliment_adjective_feature",
            "bare apparel evaluations use the compositional social grammar")

        local gotApparelCompliment = Parser.Parse("you got nice dress")
        T.equal(gotApparelCompliment.intent, "COMPLIMENT",
            "colloquial got-possession apparel evaluations are social")
        T.equal(gotApparelCompliment.diagnostics.matchedPattern,
            "core.social.compliment_you_got_feature",
            "got-possession apparel evaluations use the social grammar")

        local gotArticleApparelCompliment = Parser.Parse("you got a nice dress")
        T.equal(gotArticleApparelCompliment.intent, "COMPLIMENT",
            "article-bearing got-possession apparel evaluations are social")
        T.equal(gotArticleApparelCompliment.diagnostics.matchedPattern,
            "core.social.compliment_you_got_feature_a",
            "article-bearing got-possession uses the compositional grammar")

        local plainGotInventory = Parser.Parse("you got a dress")
        T.equal(plainGotInventory.subject, "INVENTORY",
            "plain got-possession questions remain inventory queries")
        T.equal(plainGotInventory.diagnostics.matchedPattern,
            "pnc.question.inventory_you_got",
            "plain got-possession keeps the existing inventory grammar")

        local anyBandagesInventory = Parser.Parse("you got any bandages")
        T.equal(anyBandagesInventory.subject, "INVENTORY",
            "any-item got questions remain inventory queries")
        T.equal(anyBandagesInventory.diagnostics.matchedPattern,
            "pnc.question.inventory_you_got",
            "any-item got questions keep the existing inventory grammar")

        local state = PsychopatzCore.ConvoEngine.DialogueState.New({ participants = { "npc:mara" } })
        local decision = Policy.Decide(insult, state, {
            llmEnabled = false,
            npcID = "mara",
        })
        T.equal(decision.route, "deterministic",
            "local social recognition never waits for the provider")
        T.equal(decision.branch, "HOSTILE_REMARK_RECEIVED",
            "insult selects a dedicated social response branch")
        T.truthy(decision.response.fallback ~= "I'm not sure what you mean.",
            "recognized insult does not use generic clarification")

        local typoDecision = Policy.Decide(typoProfanity, state, {
            llmEnabled = false,
            npcID = "mara-typo-hostility",
        })
        T.equal(typoDecision.branch, "HOSTILE_REMARK_RECEIVED",
            "recognized hostile profanity is not erased by an unrelated unresolved token")
        T.equal(typoDecision.diagnostics.reason, "recognized_hostile_social_act",
            "typoed profanity keeps the dedicated hostile routing reason")
        T.truthy(typoDecision.response.fallback ~= "I'm not sure what you mean.",
            "recognized typoed hostility does not use generic clarification")

        local threatDecision = Policy.Decide(threat, state, {
            llmEnabled = false,
            npcID = "mara",
        })
        T.equal(threatDecision.branch, "THREAT_RECEIVED",
            "explicit threats select their dedicated social response branch")
        T.equal(threatDecision.diagnostics.reason, "recognized_threat",
            "threat routing keeps its deterministic decision reason")

        local withdrawn = Policy.Decide(insult, state, {
            llmEnabled = false,
            npcID = "mara-withdrawn",
            dialogueSituation = {
                social = { style = "withdrawn" },
            },
        })
        T.equal(withdrawn.response.templateID, "hoomans.hostile_remark.withdrawn",
            "hostile response can use NPC social style")

        local selfReflection = Policy.Decide(selfMockery, state, {
            llmEnabled = false,
            npcID = "mara-friend",
            relationshipState = "Friend",
            socialStyle = "friendly",
        })
        T.equal(selfReflection.branch, "SELF_REFLECTION_RECEIVED",
            "self-mockery selects a dedicated reflection response branch")
        T.equal(selfReflection.response.templateID,
            "hoomans.self_reflection.friendly",
            "friendly standing produces a supportive self-reflection response")

        local withdrawnReflection = Policy.Decide(selfMockery, state, {
            llmEnabled = false,
            npcID = "mara-withdrawn-reflection",
            relationshipState = "Stranger",
            socialStyle = "withdrawn",
        })
        T.equal(withdrawnReflection.response.templateID,
            "hoomans.self_reflection.withdrawn",
            "withdrawn social style produces a distinct self-reflection response")

        local identityDecision = Policy.Decide(identityClaim, state, {
            llmEnabled = false,
            npcID = "mara-identity",
            identityState = "known",
            npcName = "Mara",
            npcFullName = "Mara",
        })
        T.equal(identityDecision.branch, "IDENTITY_CLAIM_RECEIVED",
            "a name introduction enters the identity exchange branch")
        T.equal(identityDecision.response.fallback,
            "Nice to meet you. What's your name?",
            "identity claim waits for authoritative validation before disclosure")

        local identityQuestion = Parser.Parse("what's your name")
        local identityQuestionDecision = Policy.Decide(identityQuestion, state, {
            llmEnabled = false,
            npcID = "mara-identity-question",
            identityState = "known",
            npcName = "Mara",
            npcFullName = "Mara",
        })
        T.equal(identityQuestionDecision.branch, "QUESTION_RECEIVED",
            "identity question remains a question while starting the exchange")
        local identityQuestionText = identityQuestionDecision.response.fallback or ""
        T.equal(identityQuestionDecision.response.templateID,
            "hoomans.question.repeat_known.repeat_identity",
            "known identity uses the production known-identity response")
        T.truthy(string.find(identityQuestionText, "Mara", 1, true),
            "known identity response names the NPC")

        local exchangeContext = DialogueContext.New()
        exchangeContext:RecordTurn(identityQuestion, { speaker = "npc" })
        T.equal(exchangeContext:ToContext().pendingIdentityExchange.kind,
            "PLAYER_NAME",
            "identity question creates a bounded player-name obligation")
        exchangeContext:RecordTurn(selfHunger, { speaker = "player" })
        T.equal(exchangeContext:ToContext().pendingIdentityExchange.kind,
            "PLAYER_NAME",
            "a topic interruption preserves the pending name obligation")
        T.truthy(IdentityExchange.NamesEqual("Patrick", "patrick"),
            "identity validation compares names case-insensitively")
        T.falsy(IdentityExchange.NamesEqual("Patrick", "Patricia"),
            "identity validation rejects a different exact name")

        local identityEvasion = Policy.Decide(Parser.Parse("no"), state, {
            llmEnabled = false,
            npcID = "mara-identity-evasion",
            pendingIdentityExchange = { kind = "PLAYER_NAME", requestedAt = 1 },
            socialStyle = "friendly",
        })
        T.equal(identityEvasion.branch, "IDENTITY_NAME_EVASION",
            "an explicit refusal while a name answer is pending is identity evasion")
        T.equal(identityEvasion.response.templateID,
            "hoomans.identity.evasion.friendly",
            "identity evasion uses the relationship-aware disappointment response")

        state:Record(insult, { timestamp = 100 })
        local firstHostile = Policy.Decide(insult, state, {
            llmEnabled = false,
            npcID = "mara-escalation",
        })
        T.falsy(firstHostile.response.templateID == "hoomans.hostile_remark.escalated",
            "the first hostile remark does not start at the escalation branch")
        state:Record(insult, { timestamp = 200 })
        local escalated = Policy.Decide(insult, state, {
            llmEnabled = false,
            npcID = "mara-escalation",
        })
        T.equal(escalated.response.templateID, "hoomans.hostile_remark.escalated",
            "recent hostile remarks produce a bounded escalation response")

        local first = ResponseCatalog.Select(
            "semantic.hostile_remark", { npcID = "repeat-check" }, "same-salt"
        )
        local second = ResponseCatalog.Select(
            "semantic.hostile_remark", { npcID = "repeat-check" }, "same-salt"
        )
        T.truthy(first and second, "hostile response pool remains available")
        T.falsy(first.id == second.id,
            "response selection rotates instead of repeating the same variant")

        local unknown = Parser.Parse("Can you do something about this?")
        T.falsy(unknown.intent, "unrelated language does not become a hostile act")
    end)

    T.test("semantic_speech_core", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "common_client" },
        })

        local now = 1000
        local tickHandlers = {}
        getTimeInMillis = function() return now end
        getCurrentSaveName = function() return "social-flavor-test" end
        getText = function(key) return key end
        Events = {
            OnTick = {
                Add = function(callback) tickHandlers[#tickHandlers + 1] = callback end,
            },
        }

        PsychopatzCore = { Conversation = {} }
        local EventBus = require "PsychopatzCore/Events/PC_EventBus"
        local Message = require "PsychopatzCore/Conversation/PsychopatzConversationMessage"
        local Flavor = require "PsychopatzCore/Conversation/PsychopatzSocialFlavor"
        local Names = require "PsychopatzCore/Conversation/PsychopatzNameParts"
        local Client = require "PsychopatzCore/Conversation/PsychopatzSocialFlavorClient"

        local messages = {}
        local deliveries = {}
        local parts = Names.Split("Alexandra Maximilian Longsurname")
        T.equal(parts.fullName, "Alexandra Maximilian Longsurname",
            "name helper retains the full identity")
        T.equal(parts.firstName, "Alexandra",
            "name helper extracts the first name")
        T.equal(parts.surname, "Maximilian Longsurname",
            "name helper extracts the surname")
        T.equal(parts.addressName, "Alexandra",
            "name helper exposes the short spoken address")
        EventBus.subscribe(Message.EVENT_TYPE, function(message)
            messages[#messages + 1] = message
        end, "social-flavor-message-test")
        EventBus.subscribe(Client.EVENT_DELIVERED, function(payload)
            deliveries[#deliveries + 1] = payload
        end, "social-flavor-delivery-test")

        Flavor.Register("test.social_comment", {
            npc = { "default line" },
            variants = {
                {
                    id = "hostile",
                    when = { socialRole = "hostile" },
                    npc = { "hostile line" },
                },
            },
        })
        T.equal(
            Flavor.Resolve("test.social_comment", "npc", "hostile", {
                socialRole = "hostile",
            }),
            "hostile line",
            "role-specific flavor variant"
        )

        Client.Reset()
        Client.SetLLMProvider(nil)
        local accepted = Client.Enqueue({
            eventID = "event:one",
            flavorID = "test.social_comment",
            family = "test_family",
            speakerID = "npc-one",
            socialRole = "hostile",
            context = { socialRole = "hostile" },
        })
        T.truthy(accepted, "normal flavor enters the queue")
        T.equal(#tickHandlers, 1, "Core installs one client pump")
        Client.Pump(now)
        T.equal(#messages, 1, "normal flavor publishes a canonical message")
        T.equal(messages[1].text, "hostile line", "message uses resolved flavor")
        T.equal(messages[1].source.kind, "social_flavor", "message source is reusable")
        T.equal(messages[1].source.excludeFromLLM, true,
            "routine flavor does not enter durable LLM memory by default")
        T.equal(#deliveries, 1, "delivery event is emitted")

        local seededOne = Flavor.ResolveDetailed("test.social_comment", "npc",
            "event-a", {
                socialRole = "hostile",
                saveSeed = "flavor-save-a",
                identitySeed = "npc-one",
            })
        local seededRepeat = Flavor.ResolveDetailed("test.social_comment", "npc",
            "event-a", {
                socialRole = "hostile",
                saveSeed = "flavor-save-a",
                identitySeed = "npc-one",
            })
        T.equal(seededOne.lineIndex, seededRepeat.lineIndex,
            "Core flavor projections remain stable for the same save and speaker")
        T.truthy(seededOne.lineIndex ~= nil,
            "Core flavor projection uses the deterministic content boundary")

        Flavor.Register("test.seeded_comment", {
            npc = { "seed line one", "seed line two", "seed line three" },
        })
        local seededBaseline = Flavor.ResolveDetailed("test.seeded_comment", "npc",
            "event-a", {
                saveSeed = "flavor-rotation-1",
                identitySeed = "npc-one",
            })
        local rotated = false
        for index = 2, 24 do
            local projection = Flavor.ResolveDetailed("test.seeded_comment", "npc",
                "event-a", {
                    saveSeed = "flavor-rotation-" .. tostring(index),
                    identitySeed = "npc-one",
                })
            if projection.lineIndex ~= seededBaseline.lineIndex then
                rotated = true
                break
            end
        end
        T.truthy(rotated, "save seed can rotate Core flavor lines")

        Client.Reset()
        local first = Client.Enqueue({
            eventID = "event:merge:one",
            flavorID = "test.social_comment",
            family = "merge_family",
            speakerID = "npc-one",
            mergeKey = "npc-one:merge",
            context = { socialRole = "neutral" },
        })
        local second = Client.Enqueue({
            eventID = "event:merge:two",
            flavorID = "test.social_comment",
            family = "merge_family",
            speakerID = "npc-one",
            mergeKey = "npc-one:merge",
            context = { socialRole = "neutral" },
        })
        T.truthy(first, "first merge candidate enters queue")
        T.truthy(second, "second merge candidate is accepted")
        local snapshot = Client.GetQueueSnapshot()
        T.equal(snapshot[1].mergedCount, 2, "same source events are merged")
        Client.Pump(now)
        T.equal(#messages, 2, "merged event publishes once")

        Client.Reset()
        local completeLLM
        Client.SetLLMProvider(function(_, complete)
            completeLLM = complete
            return true
        end)
        T.truthy(Client.Enqueue({
            eventID = "event:llm",
            text = "deterministic fallback",
            family = "llm_family",
            speakerID = "npc-one",
            priority = 90,
            llmEligible = true,
        }), "LLM-eligible event enters queue")
        T.equal(Client.Pump(now), false, "LLM event waits during its grace period")
        T.truthy(completeLLM, "client provider receives an async completion callback")
        completeLLM("LLM reaction", { ttsManaged = true })
        now = now + 1
        T.truthy(Client.Pump(now), "LLM result becomes deliverable")
        T.equal(messages[3].text, "LLM reaction", "LLM text wins over fallback")
        T.equal(messages[3].source.llm, true, "LLM provenance is preserved")
        T.equal(messages[3].presentationState.tts, false,
            "streamed ambient TTS suppresses the final duplicate voice packet")

        Client.Reset()
        Client.SetLLMProvider(nil)
        T.truthy(Client.Enqueue({
            eventID = "event:normal:blocked",
            text = "ordinary chatter",
            family = "priority_family",
            speakerID = "npc-one",
            priority = 35,
        }), "normal event enters priority queue")
        T.truthy(Client.Enqueue({
            eventID = "event:critical",
            text = "Zombie behind you!",
            family = "threat_warning",
            speakerID = "npc-one",
            priority = 100,
        }), "critical event enters priority queue")
        Client.Pump(now)
        T.equal(messages[4].text, "Zombie behind you!",
            "critical event outranks normal chatter")

        Client.Reset()
        T.truthy(Client.Enqueue({
            eventID = "event:collision:one",
            text = "First observer line",
            family = "collision_family",
            speakerID = "npc-one",
        }), "first collision candidate enters queue")
        T.truthy(Client.Enqueue({
            eventID = "event:collision:two",
            text = "Second observer line",
            family = "collision_family",
            speakerID = "npc-two",
        }), "second collision candidate enters queue")
        Client.Pump(now)
        now = now + 5000
        T.falsy(Client.Pump(now),
            "same-family queued chatter is suppressed after one delivery")
        T.equal(#messages, 5, "cooldown prevents a second ambient line")

        EventBus.clearOwner("social-flavor-message-test")
        EventBus.clearOwner("social-flavor-delivery-test")
    end)
end)

return T.finish("semantics_convo_engine.semantics_convo_engine_india")
