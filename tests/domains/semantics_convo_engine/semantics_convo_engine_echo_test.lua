-- Consolidated ProjectHoomans domain test suite: semantics_convo_engine/semantics_convo_engine_echo (18 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("semantics_convo_engine.semantics_convo_engine_echo", function()
    T.test("semantic_conversation_memory_provider", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PNC = {}
        local Provider = T.load(
            "ProjectHoomans", "shared",
            "PNC/ConvoEngine/MemoryProvider.lua")

        T.falsy(Provider.IsBound(), "memory provider starts unbound")
        T.equal(Provider.GetBackstory({}, "hometown"), nil,
            "unbound memory does not expose a record")

        local implementation = {
            GetBackstory = function(record, kind)
                return { id = "fact:" .. tostring(kind) }
            end,
            GetBackstoryText = function(fact, language)
                return tostring(fact.id) .. ":" .. tostring(language)
            end,
            RenderText = function(template, arguments)
                return template
            end,
        }
        local bound, bindReason = Provider.Bind(implementation)
        T.truthy(bound, bindReason)
        T.truthy(Provider.IsBound(), "memory provider reports its binding")
        T.equal(Provider.GetBackstory({}, "hometown").id, "fact:hometown",
            "bound memory delegates backstory lookup")
        T.equal(Provider.GetBackstoryText({ id = "fact:hometown" }, "EN"),
            "fact:hometown:EN", "bound memory delegates text lookup")
    end)

    T.test("semantic_conversation_ownership", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PNC = {}

        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Semantics/PNC_SemanticTopicCatalog.lua"
        )
        local Ownership = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/CategoryOwnership.lua"
        )

        local expected = {
            ["projecthoomans:wellbeing"] = "wellbeing",
            ["projecthoomans:small_talk"] = "small_talk",
            ["projecthoomans:ask_about"] = "ask_about",
        }

        for categoryID, topic in pairs(expected) do
            local metadata = Ownership.Get(categoryID)
            T.truthy(metadata, categoryID .. " has an ownership record")
            T.equal(metadata.topic, topic, categoryID .. " reuses the authored topic")
            T.equal(
                metadata.semanticOwner,
                "projecthoomans.semantic." .. topic,
                categoryID .. " has a stable semantic owner"
            )
            T.equal(
                metadata.authority,
                "semantic_response_flow",
                categoryID .. " reports semantic meaning authority"
            )
            T.equal(
                metadata.registryRole,
                "eligibility_gates_effects_projection",
                categoryID .. " retains registry data/projection ownership"
            )
            T.equal(
                metadata.registryOwner,
                "conversation_registry_data",
                categoryID .. " records the registry data owner"
            )
            T.equal(metadata.meaningAuthority, "semantic_response_flow",
                categoryID .. " keeps semantic meaning authority")
            T.equal(metadata.legacyRegistry, nil,
                categoryID .. " has no migration registry marker")
            T.equal(metadata.migrationPhase, nil,
                categoryID .. " has no migration phase marker")
        end

        local blockMetadata = Ownership.ForBlock({
            id = "projecthoomans:wellbeing_neutral",
            category = "projecthoomans:wellbeing",
        })
        T.equal(
            blockMetadata.blockID,
            "projecthoomans:wellbeing_neutral",
            "block ownership keeps the exact legacy block identity"
        )
        T.truthy(
            Ownership.IsSemanticOwned("projecthoomans:ask_about"),
            "Ask About is semantic-owned"
        )
        T.falsy(
            Ownership.IsSemanticOwned("projecthoomans:trade"),
            "unmigrated categories remain outside the first ownership slice"
        )
        local valid, reason = Ownership.Validate()
        T.truthy(valid, reason)
    end)

    T.test("semantic_conversation_speech_provider", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PNC = {}
        local Provider = T.load(
            "ProjectHoomans", "client",
            "PNC/ConvoEngine/ConversationSpeechProvider.lua")

        T.falsy(Provider.IsBound(), "speech provider starts unbound")
        local accepted, reason = Provider.Receive({}, {}, {})
        T.falsy(accepted, "unbound speech fails closed")
        T.equal(reason, "conversation_speech_presentation_unavailable",
            "unbound speech reports a bounded reason")

        local received
        local implementation = {
            Receive = function(ambientFlavor, summary, networkArgs)
                received = { ambientFlavor, summary, networkArgs }
                return true, "queued"
            end,
        }
        local bound, bindReason = Provider.Bind(implementation)
        T.truthy(bound, bindReason)
        local queued, queueReason = Provider.Receive("ambient", "summary", "network")
        T.truthy(queued, "bound speech delegates to Conversation")
        T.equal(queueReason, "queued", "bound speech preserves the result")
        T.equal(received[1], "ambient", "speech preserves the payload")
    end)

    T.test("semantic_diagnostics", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local logs = {}
        local traceEntries = {}
        local setting
        local enabled = false
        local clock = 1000

        local settings = {
            Register = function(definition)
                setting = definition
                definition.apply(enabled)
                return definition
            end,
            IsEnabled = function()
                return enabled
            end,
        }

        PsychopatzCore = {
            DebugSettings = settings,
            DebugTrace = {
                Record = function(definition)
                    traceEntries[#traceEntries + 1] = definition
                    return true
                end,
            },
        }
        PNC = {
            Core = {
                Now = function() return clock end,
                LogInfo = function(message) logs[#logs + 1] = message end,
            },
            ConvoEngine = {
                DialoguePolicy = {
                    SelectCandidate = function() end,
                    CommitFlow = function() end,
                },
            },
        }
        PNC.Translation = {
            Systems = {
                Conversation = {
                    get = function() return "conversation" end,
                    load = function() return true, { loaded = true } end,
                },
            },
        }
        CustomTranslationManager = {
            Systems = {
                ProjectHoomans = {
                    Conversation = {
                        manifestPath = "media/translation/manifests/Conversation.json",
                        _manifestState = "loaded",
                        _manifestPath = "media/translation/manifests/Conversation.json",
                        _lastShardCount = 12,
                    },
                },
            },
            registerSystem = function() end,
            forMod = function() end,
            getLanguage = function() return "EN" end,
        }
        PsychopatzCore.ConvoEngine = {
            DialogueRouter = {
                VERSION = 1,
                New = function() end,
                Preview = function() end,
                ProcessIR = function() end,
                SetCandidateParser = function() end,
                SetCandidateSelector = function() end,
            },
        }
        PsychopatzCore.ConvoEngine.NLU = {
            VERSION = 1,
            IR = { Validate = function() return true end },
            Parser = {
                Parse = function() end,
                ParseCandidates = function() end,
                CANDIDATE_VERSION = 1,
            },
        }

        local Diagnostics = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Semantics/PNC_SemanticDiagnostics.lua"
        )
        local Handshake = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Semantics/PNC_SemanticCapabilityHandshake.lua"
        )

        T.equal(setting.id, "ProjectHoomans.SemanticDialogueAudit",
            "semantic audit registers a central debug setting")
        T.falsy(Diagnostics.IsEnabled(), "semantic audit defaults off")
        T.equal(Diagnostics.Record("disabled", { rawText = "not retained" }), false,
            "disabled semantic audit does not record")
        T.equal(#logs, 0, "disabled semantic audit does not log")
        T.equal(#traceEntries, 0, "disabled semantic audit does not trace")

        enabled = true
        setting.apply(true)
        T.truthy(Diagnostics.IsEnabled(), "setting apply enables semantic audit")
        T.truthy(Diagnostics.Record("nlu.parsed", {
            requestID = "request-one",
            rawText = string.rep("x", 400),
            route = "local",
            diagnostics = {
                fuzzyMatch = false,
                nested = { value = "kept" },
            },
            callback = function() end,
        }, {
            requestID = "request-one",
        }), "enabled semantic audit records")

        T.equal(#traceEntries, 1, "enabled semantic audit writes one trace event")
        T.equal(traceEntries[1].source, "ProjectHoomans.Semantics",
            "trace event uses the semantic source")
        T.equal(traceEntries[1].event, "nlu.parsed",
            "trace event preserves the stage")
        T.equal(traceEntries[1].requestID, "request-one",
            "trace event preserves correlation")
        T.equal(#traceEntries[1].data.rawText, 256,
            "trace payload bounds raw text")
        T.equal(traceEntries[1].data.callback, "[omitted:function]",
            "trace payload omits executable values")
        T.equal(traceEntries[1].data.diagnostics.nested.value, "kept",
            "trace payload preserves bounded diagnostic context")
        T.contains(logs[1], "semantic_audit event=nlu.parsed",
            "enabled semantic audit writes a compact console line")
        T.contains(logs[1], "requestID=\"request-one\"",
            "console line preserves correlation")

        Diagnostics.Record("progress", { planID = "plan-one", state = "TRAVEL" }, {
            requestID = "request-one",
            dedupeKey = "plan-one|TRAVEL",
            consoleIntervalMs = 100,
        })
        Diagnostics.Record("progress", { planID = "plan-one", state = "TRAVEL" }, {
            requestID = "request-one",
            dedupeKey = "plan-one|TRAVEL",
            consoleIntervalMs = 100,
        })
        T.equal(#traceEntries, 3,
            "console deduplication does not discard structured trace events")
        T.equal(#logs, 2, "repeated progress is bounded in the console")

        clock = 1200
        Diagnostics.Record("progress", { planID = "plan-one", state = "TRAVEL" }, {
            requestID = "request-one",
            dedupeKey = "plan-one|TRAVEL",
            consoleIntervalMs = 100,
        })
        T.equal(#logs, 3, "progress logs again after the dedupe interval")

        local handshakeOK, handshake = Diagnostics.RecordCapabilityHandshake()
        T.truthy(handshakeOK, "capability handshake accepts the matched contract")
        T.truthy(handshake.ok, "capability handshake reports an OK contract")
        T.truthy(handshake.parserCandidates,
            "capability handshake sees Core candidate parsing")
        T.truthy(handshake.candidateSelection,
            "capability handshake sees Hoomans candidate selection")
        T.truthy(handshake.flowCommit,
            "capability handshake sees Hoomans flow commit")
        T.truthy(handshake.translation.manifestRead,
            "capability handshake sees the loaded Conversation manifest")
        T.equal(traceEntries[#traceEntries].event,
            "semantic.capability_handshake",
            "capability handshake is emitted as a structured event")

        Handshake.LastReport = nil
        local parserCandidates = PsychopatzCore.ConvoEngine.NLU.Parser.ParseCandidates
        local manifestSource = CustomTranslationManager.Systems.ProjectHoomans.Conversation
        PsychopatzCore.ConvoEngine.NLU.Parser.ParseCandidates = nil
        manifestSource.manifestPath = nil
        manifestSource._manifestState = "error"
        manifestSource._manifestPath = nil
        local mismatchOK, mismatch = Diagnostics.RecordCapabilityHandshake()
        T.falsy(mismatchOK, "capability mismatch is not reported as a pass")
        local mismatchReasons = table.concat(mismatch.failures, ",")
        T.contains(mismatchReasons, "parser_parse_candidates",
            "capability mismatch names the missing parser API")
        T.contains(mismatchReasons, "conversation_manifest_registration",
            "capability mismatch names the missing manifest registration")
        T.equal(traceEntries[#traceEntries].event,
            "semantic.capability_handshake",
            "capability mismatch remains visible as a structured event")
        PsychopatzCore.ConvoEngine.NLU.Parser.ParseCandidates = parserCandidates
        manifestSource.manifestPath = "media/translation/manifests/Conversation.json"
        manifestSource._manifestState = "loaded"
        manifestSource._manifestPath = "media/translation/manifests/Conversation.json"

        setting.apply(false)
        T.falsy(Diagnostics.IsEnabled(), "setting apply disables semantic audit")
        T.equal(Diagnostics.Record("disabled_again", {}), false,
            "disabled semantic audit returns to the cheap path")
    end)

    T.test("semantic_dialogue_flow", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PsychopatzCore = {}
        PNC = {}

        local Semantic = T.load(
            "PsychopatzCore",
            "common",
            "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic.lua"
        )
        T.load("PsychopatzCore", "common", "PsychopatzCore/ConvoEngine/DialogueState.lua")
        T.load("PsychopatzCore", "common", "PsychopatzCore/ConvoEngine/DialogueRouter.lua")
        local Context = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Dialogue/ContextState.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Semantics/PNC_SemanticCatalog.lua"
        )
        local Registry = require
            "PsychopatzCore/ConvoEngine/FlowRegistry"
        local Policy = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Dialogue/Policy.lua"
        )
        local Router = PsychopatzCore.ConvoEngine.DialogueRouter

        local function contextFor(contextState, npcID)
            return {
                llmEnabled = false,
                semanticContextState = contextState,
                characterUUID = "player-one",
                npcID = npcID,
            }
        end

        local valid, reason = Registry.Validate({
            id = "invalid_unreachable",
            version = 1,
            triggers = { { intent = "QUESTION" } },
            initial = "start",
            nodes = {
                start = { terminal = true },
                orphan = { terminal = true },
            },
        })
        T.falsy(valid, "registry rejects unreachable flow nodes")
        T.equal(reason, "unreachable_node:orphan",
            "registry reports the unreachable node")

        local unsupported, unsupportedReason = Registry.Validate({
            id = "invalid_frame",
            version = 1,
            triggers = { { unsupported = true } },
            initial = "start",
            nodes = { start = { terminal = true } },
        })
        T.falsy(unsupported, "registry rejects unsupported trigger fields")
        T.equal(unsupportedReason, "flow_trigger_unsupported_field:unsupported",
            "registry explains unsupported trigger fields")

        local duplicateFrame, duplicateFrameReason = Registry.Validate({
            id = "invalid_duplicate_frame",
            version = 1,
            triggers = { { intent = "QUESTION" } },
            initial = "start",
            nodes = {
                start = {
                    accepts = { { intent = "INFORM" }, { intent = "INFORM" } },
                    onMatch = "done",
                },
                done = { terminal = true },
            },
        })
        T.falsy(duplicateFrame, "registry rejects duplicate node frames")
        T.equal(duplicateFrameReason, "duplicate_node_transition:start",
            "registry explains duplicate node frames")

        local conflictingOwner = Registry.Validate({
            id = "invalid_slot_owner",
            version = 1,
            triggers = { { intent = "QUESTION" } },
            initial = "start",
            nodes = {
                start = {
                    accepts = { { intent = "INFORM" } },
                    slots = { value = { type = "string", owner = "one" } },
                    onMatch = "done",
                },
                done = {
                    terminal = true,
                    slots = { value = { type = "string", owner = "two" } },
                },
            },
        })
        T.falsy(conflictingOwner, "registry rejects conflicting slot owners")

        local duplicateRegistered, duplicateReason = Registry.Register(
            Registry.Get("identity"))
        T.falsy(duplicateRegistered, "registry rejects duplicate flow IDs")
        T.equal(duplicateReason, "duplicate_flow_id:identity",
            "registry explains duplicate flow IDs")

        local contextState = Context.New({ maxFlows = 4, maxFlowStack = 2 })
        local state = PsychopatzCore.ConvoEngine.DialogueState.New({ maxEvents = 8 })
        local context = contextFor(contextState, "npc-a")
        local router = Router.New({
            policy = Policy,
            state = state,
            context = context,
        })

        local preview = router:Preview("who are you", context, { timestamp = 1 })
        T.truthy(preview.accepted, "flow question previews")
        T.equal(preview.decision.flow.transition, "start",
            "preview identifies the identity flow start")
        T.equal(#contextState:FlowSnapshot(), 0,
            "preview does not create a flow session")
        T.equal(state.sequence, 0, "preview does not record a semantic event")

        local first = router:Process("who are you", context, { timestamp = 2 })
        T.equal(first.flow.status, "started", "identity flow commits once")
        T.equal(first.flow.active.flowId, "identity",
            "identity flow owns the committed session")
        T.equal(first.decision.response.selectionSource, "flow",
            "identity flow selects the production response")
        T.equal(first.decision.response.sourceFlowID, "identity",
            "identity response records its owning flow")
        T.equal(first.decision.response.sourcePoolID, "semantic.question.identity",
            "identity flow response uses its registered pool")
        T.equal(#contextState:FlowSnapshot(), 1,
            "committed flow is visible in bounded context")

        local beforeRepeat = contextState:FlowSnapshot()[1]
        local beforeSequence = state.sequence
        local repeatOne = router:Preview("are you okay", context, { timestamp = 3 })
        local repeatTwo = router:Preview("are you okay", context, { timestamp = 3 })
        T.equal(repeatOne.decision.flow.transition, "interrupt_start",
            "preview identifies a bounded interruption")
        T.equal(repeatTwo.decision.flow.transition, "interrupt_start",
            "repeated preview remains deterministic")
        T.equal(state.sequence, beforeSequence,
            "repeated preview does not record state")
        T.equal(contextState:FlowSnapshot()[1].active.flowId,
            beforeRepeat.active.flowId,
            "repeated preview preserves the active flow")
        T.equal(#contextState:FlowSnapshot()[1].suspended, 0,
            "repeated preview does not push a suspended flow")

        local interruption = router:Process("are you okay", context, { timestamp = 4 })
        T.equal(interruption.flow.transition, "interrupt_start",
            "wellbeing question commits as an interruption")
        T.equal(interruption.flow.active.flowId, "wellbeing",
            "wellbeing becomes active")
        T.equal(interruption.flow.suspended[1].flowId, "identity",
            "identity is suspended per addressee")
        T.equal(interruption.decision.response.selectionSource, "flow",
            "wellbeing flow selects the production response")
        T.equal(interruption.decision.response.sourceFlowID, "wellbeing",
            "wellbeing response records its owning flow")

        local wellbeing = router:Process("im fine thanks", context, { timestamp = 5 })
        T.equal(wellbeing.flow.transition, "match",
            "wellbeing answer matches its active node")
        T.equal(wellbeing.flow.active.flowId, "identity",
            "identity resumes after wellbeing completes")
        T.falsy(wellbeing.decision.response.selectionSource == "flow",
            "wellbeing completion keeps its self-state response")
        T.equal(#wellbeing.flow.suspended, 0,
            "completed wellbeing is removed from the stack")

        local identity = router:Process("My name is Patrick", context, { timestamp = 6 })
        T.equal(identity.flow.transition, "match",
            "identity claim matches its resumed node")
        T.equal(identity.flow.status, "retired",
            "completed identity flow retires its session")
        T.falsy(identity.decision.response.selectionSource == "flow",
            "identity authority keeps its server-result response")
        T.equal(#contextState:FlowSnapshot(), 0,
            "completed flow leaves no stale session")

        local greetingContextState = Context.New()
        local greetingRouter = Router.New({
            policy = Policy,
            state = PsychopatzCore.ConvoEngine.DialogueState.New(),
            context = contextFor(greetingContextState, "npc-greeting"),
        })
        local greeting = greetingRouter:Process(
            "hello", greetingRouter.context, { timestamp = 7 }
        )
        T.equal(greeting.flow.flowId, "greeting",
            "third modular flow starts from the registered greeting frame")
        T.equal(greeting.flow.status, "started",
            "greeting flow commits once")
        T.equal(greeting.decision.response.selectionSource, "flow",
            "greeting flow owns its opening response")
        T.equal(greeting.decision.response.sourceFlowID, "greeting",
            "greeting response records its owning flow")
        T.equal(greeting.decision.response.sourcePoolID,
            "semantic.flow.greeting.opening",
            "greeting flow selects its opening response pool")

        local greetingFollowup = greetingRouter:Process(
            "thanks", greetingRouter.context, { timestamp = 8 }
        )
        T.equal(greetingFollowup.flow.transition, "match",
            "greeting flow matches the thank-you follow-up")
        T.equal(greetingFollowup.flow.status, "retired",
            "completed greeting flow retires")
        T.equal(greetingFollowup.decision.response.selectionSource, "flow",
            "greeting flow owns its follow-up response")
        T.equal(greetingFollowup.decision.response.sourceFlowID, "greeting",
            "greeting follow-up records its owning flow")
        T.equal(greetingFollowup.decision.response.sourcePoolID,
            "semantic.flow.greeting.followup",
            "greeting flow selects its follow-up response pool")
        T.equal(#greetingContextState:FlowSnapshot(), 0,
            "completed greeting flow leaves no stale session")

        local refusalContextState = Context.New()
        local refusalRouter = Router.New({
            policy = Policy,
            state = PsychopatzCore.ConvoEngine.DialogueState.New(),
            context = contextFor(refusalContextState, "npc-refusal"),
        })
        refusalRouter:Process(
            "are you okay",
            refusalRouter.context,
            { timestamp = 7 }
        )
        local refusal = refusalRouter:Process(
            "no",
            refusalRouter.context,
            { timestamp = 8 }
        )
        T.equal(refusal.flow.transition, "cancel",
            "wellbeing refusal is owned by the wellbeing flow module")
        T.equal(refusal.flow.status, "retired",
            "refused wellbeing flow retires without a central policy branch")
        T.equal(#refusalContextState:FlowSnapshot(), 0,
            "refused wellbeing leaves no flow session")

        local sharedContext = Context.New({ maxFlows = 4 })
        local routerA = Router.New({
            policy = Policy,
            state = PsychopatzCore.ConvoEngine.DialogueState.New(),
            context = contextFor(sharedContext, "npc-a"),
        })
        local routerB = Router.New({
            policy = Policy,
            state = PsychopatzCore.ConvoEngine.DialogueState.New(),
            context = contextFor(sharedContext, "npc-b"),
        })
        routerA:Process("who are you", routerA.context, { timestamp = 7 })
        routerB:Process("who are you", routerB.context, { timestamp = 7 })
        local sessions = sharedContext:FlowSnapshot()
        T.equal(#sessions, 2, "flow sessions are isolated by addressee")
        T.equal(sessions[1].key, "player-one|npc-a",
            "first addressee keeps its own flow key")
        T.equal(sessions[2].key, "player-one|npc-b",
            "second addressee keeps its own flow key")
    end)

    T.test("semantic_dialogue_input", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local originalRequire = require
        local originalCore = PsychopatzCore
        local originalPNC = PNC
        local originalInputClass = PsychopatzConversationLLMInput

        local routed = 0
        local dispatched = 0
        local queued = {}
        local appended = {}
        local testRouter
        local llmAttempts = 0

        PsychopatzCore = {
            Semantics = {},
            ConvoEngine = {
                DialogueState = {
                    New = function()
                        return { sequence = 0 }
                    end,
                },
                DialogueRouter = {
                    New = function()
                        return {
                            SetContext = function() end,
                            SetPolicy = function() end,
                            Process = function(_, value)
                                routed = routed + 1
                                if value == "Can you do something about this?" then
                                    return {
                                        accepted = true,
                                        sequence = routed,
                                        ir = {
                                            confidence = 0.20,
                                            diagnostics = { noMatch = true },
                                            provenance = {
                                                provider = "lua",
                                                parser = "deterministic",
                                            },
                                        },
                                        decision = {
                                            route = "llm_fallback",
                                            branch = "AMBIGUOUS_INPUT",
                                            response = {
                                                templateID = "semantic.ambiguous",
                                                fallback = "provider response",
                                            },
                                        },
                                        input = value,
                                    }
                                end
                                return {
                                    accepted = true,
                                    sequence = routed,
                                    ir = {
                                        confidence = 0.96,
                                        provenance = {
                                            provider = "lua",
                                            parser = "deterministic",
                                            pattern = "test.follow",
                                        },
                                    },
                                    decision = {
                                        route = "deterministic",
                                        branch = "COMMAND_ACCEPTED",
                                        action = "FOLLOW",
                                        actionIntent = { action = "FOLLOW" },
                                        response = {
                                            templateID = "semantic.test.follow",
                                            fallback = "Okay.",
                                        },
                                    },
                                    input = value,
                                }
                            end,
                            Decide = function(_, ir)
                                return {
                                    route = "deterministic",
                                    branch = "SEMANTIC_NAVIGATION_RECEIVED",
                                    response = {
                                        templateID = "semantic.navigation.subject_change",
                                        fallback = "All right. What did you want to talk about?",
                                    },
                                    ir = ir,
                                }
                            end,
                        }
                    end,
                },
            },
            Conversation = {
                Text = {
                    Resolve = function(value)
                        return value.fallback
                    end,
                },
            },
        }
        PNC = {
            Conversation = {},
            ConvoEngine = {
                DialogueSuggestions = {
                    BuildGroupFrame = function(group, revision)
                        return {
                            kind = "semantic_group_click_frame",
                            candidateID = "semantic.group:" .. tostring(group.id),
                            groupID = group.id,
                            requestRevision = revision,
                        }
                    end,
                    BuildBackFrame = function(revision, fromGroupID)
                        return {
                            kind = "semantic_back_click_frame",
                            candidateID = "semantic.back:" .. tostring(fromGroupID),
                            groupID = "conversation_landing",
                            fromGroupID = fromGroupID,
                            labelFallback = "Back",
                            requestRevision = revision,
                        }
                    end,
                    IsBackFrame = function(frame)
                        return frame and frame.kind == "semantic_back_click_frame"
                    end,
                    IsShortcutFrame = function(frame)
                        return frame and frame.kind == "semantic_shortcut_frame"
                    end,
                    IsGroupFrame = function(frame)
                        return frame and frame.kind == "semantic_group_click_frame"
                    end,
                    IsConversationRootChoiceFrame = function(frame)
                        return frame and frame.kind == "semantic_conversation_root_choice"
                    end,
                    ResolveFrameText = function(frame)
                        return frame and frame.textFallback or ""
                    end,
                    IsNavigationFrame = function(frame)
                        return frame and (
                            frame.kind == "semantic_back_click_frame"
                            or frame.kind == "semantic_group_click_frame"
                        )
                    end,
                    FrameToIR = function(frame)
                        return {
                            kind = "semantic_navigation_frame",
                            rawText = frame.textFallback,
                            normalizedText = string.lower(frame.textFallback),
                            intent = "NAVIGATE",
                            speechAct = "NAVIGATE",
                            subject = "CONVERSATION_TOPIC",
                            confidence = 1,
                            provenance = {
                                provider = "suggestion",
                                parser = "semantic_navigation_frame",
                                pattern = "subject_change",
                            },
                        }
                    end,
                    CheckFrame = function()
                        return true, "frame_allowed"
                    end,
                },
                DialogueInput = {
                    Internal = {
                        Now = function() return 0 end,
                        ShallowContext = function()
                            return { llmEnabled = true, llmAvailable = true }
                        end,
                        LLMEnabled = function() return false end,
                        Interactive = function(view)
                            return view and view.session
                                and view:isConversationInteractive() == true
                        end,
                        RouterFor = function()
                            if not testRouter then
                                testRouter = PsychopatzCore.ConvoEngine.DialogueRouter.New()
                            end
                            return testRouter
                        end,
                        AppendPlayerInput = function(view, value, result)
                            return view.session:append("player", value, {
                                source = {
                                    kind = "semantic",
                                    channel = "input",
                                    route = result.decision.route,
                                    branch = result.decision.branch,
                                },
                                provenance = {
                                    provider = result.ir.provenance.provider,
                                    parser = result.ir.provenance.parser,
                                    pattern = result.ir.provenance.pattern,
                                    confidence = result.ir.confidence,
                                },
                            })
                        end,
                        DispatchAction = function()
                            dispatched = dispatched + 1
                            return { status = "accepted", accepted = true }
                        end,
                        QueueDeterministicResponse = function(view, value, result,
                            actionResult)
                            local session = view.session
                            session:queueMessage("npc", {
                                key = result.decision.response.templateID,
                                domain = "pnc.semantic.dialogue",
                                fallback = result.decision.response.fallback,
                            }, {
                                source = {
                                    kind = "semantic",
                                    channel = "response",
                                    branch = result.decision.branch,
                                    action = result.decision.action,
                                    actionResult = actionResult,
                                    input = tostring(value or ""),
                                },
                            })
                            return true
                        end,
                    },
                },
                DialoguePolicy = {
                    ResponseTemplates = {
                        ASK_CLARIFICATION = {
                            templateID = "semantic.ask_clarification",
                            fallback = "I'm not sure what you mean.",
                        },
                    },
                },
            },
            Semantics = {
                CommandAdapter = {
                    Dispatch = function()
                        dispatched = dispatched + 1
                        return { status = "accepted", accepted = true }
                    end,
                },
            },
            PBrainZ = {
                IsBridgeEnabled = function() return false end,
                Submit = function()
                    llmAttempts = llmAttempts + 1
                    return false, "provider_unavailable"
                end,
            },
        }
        PsychopatzConversationLLMInput = {
            new = function(_, x, y, width, height, options)
                return {
                    x = x,
                    y = y,
                    width = width,
                    height = height,
                    options = options,
                }
            end,
        }

        require = function() return true end
        local Input = T.load(
            "ProjectHoomans",
            "client",
            "PNC/ConvoEngine/Dialogue/Input.lua"
        )
        T.load(
            "ProjectHoomans",
            "client",
            "PNC/ConvoEngine/Dialogue/Input_Trace.lua"
        )
        T.load(
            "ProjectHoomans",
            "client",
            "PNC/ConvoEngine/Dialogue/Input_ProviderFallback.lua"
        )
        T.load(
            "ProjectHoomans",
            "client",
            "PNC/ConvoEngine/Dialogue/Input_Lifecycle.lua"
        )
        T.load(
            "ProjectHoomans",
            "client",
            "PNC/ConvoEngine/Dialogue/Input_Lifecycle_Presentation.lua"
        )
        T.load(
            "ProjectHoomans",
            "client",
            "PNC/ConvoEngine/Dialogue/Input_Lifecycle_Presentation_Interaction.lua"
        )
        T.load(
            "ProjectHoomans",
            "client",
            "PNC/ConvoEngine/Dialogue/Input_Lifecycle_Presentation_Choices.lua"
        )
        T.load(
            "ProjectHoomans",
            "client",
            "PNC/ConvoEngine/Dialogue/Input_Lifecycle_Navigation.lua"
        )
        T.load(
            "ProjectHoomans",
            "client",
            "PNC/ConvoEngine/Dialogue/Input_Lifecycle_Submission.lua"
        )
        for _, spoke in ipairs({
            "PNC/ConvoEngine/Dialogue/Input_Lifecycle_Submission_Receipts.lua",
            "PNC/ConvoEngine/Dialogue/Input_Lifecycle_Submission_Compound.lua",
            "PNC/ConvoEngine/Dialogue/Input_Lifecycle_Submission_Single_Preflight.lua",
            "PNC/ConvoEngine/Dialogue/Input_Lifecycle_Submission_Single_Interpretation.lua",
            "PNC/ConvoEngine/Dialogue/Input_Lifecycle_Submission_Single_Commit.lua",
            "PNC/ConvoEngine/Dialogue/Input_Lifecycle_Submission_Single.lua",
            "PNC/ConvoEngine/Dialogue/Input_Lifecycle_Submission_Gossip.lua",
        }) do
            T.load(
                "ProjectHoomans",
                "client",
                spoke
            )
        end
        for _, spoke in ipairs({
            "PNC/ConvoEngine/Dialogue/Input_FrameSupport.lua",
            "PNC/ConvoEngine/Dialogue/Input_NavigationFrames.lua",
            "PNC/ConvoEngine/Dialogue/Input_SubmissionFrames_Conversation.lua",
            "PNC/ConvoEngine/Dialogue/Input_SubmissionFrames_Navigation.lua",
            "PNC/ConvoEngine/Dialogue/Input_SubmissionFrames.lua",
            "PNC/ConvoEngine/Dialogue/Input_State.lua",
        }) do
            T.load(
                "ProjectHoomans",
                "client",
                spoke
            )
        end
        require = originalRequire

        local session = {
            characterUUID = "player-one",
            conversationID = "conversation-one",
            currentNode = { choices = { { id = "menu" } } },
            append = function(self, speaker, value, metadata)
                appended[#appended + 1] = {
                    speaker = speaker,
                    value = value,
                    metadata = metadata,
                }
                return { messageID = "message-one" }
            end,
            queueMessage = function(self, speaker, payload, metadata)
                queued[#queued + 1] = {
                    speaker = speaker,
                    payload = payload,
                    metadata = metadata,
                }
            end,
        }
        local view = {
            spec = { npcID = "npc-alice" },
            session = session,
            isConversationInteractive = function() return true end,
        }

        local accepted, reason = Input.Submit(view, "Follow me.")
        T.equal(accepted, true, "deterministic input is accepted")
        T.equal(reason, nil, "deterministic input has no rejection reason")
        T.equal(routed, 1, "input is routed through semantic parsing")
        T.equal(dispatched, 1, "known actions use the downstream adapter")
        T.equal(appended[1].speaker, "player", "player utterance enters conversation history")
        T.equal(appended[1].metadata.source.kind, "semantic",
            "history records semantic provenance")
        T.equal(queued[1].speaker, "npc", "deterministic response uses the queue")
        T.equal(queued[1].payload.fallback, "Okay.",
            "deterministic response has a safe fallback")

        local fallbackAccepted = Input.Submit(
            view, "Can you do something about this?"
        )
        T.equal(fallbackAccepted, true,
            "low-confidence input remains usable after provider rejection")
        T.equal(routed, 2, "low-confidence input still passes through the router")
        T.equal(llmAttempts, 1, "low-confidence input attempts the optional provider")
        T.equal(queued[2].payload.fallback, "I'm not sure what you mean.",
            "provider rejection uses the deterministic clarification")
        T.falsy(view.session.semanticDialoguePending,
            "provider rejection retires the pending request")

        local queuedBeforeProviderAcceptance = #queued
        PNC.PBrainZ.Submit = function()
            llmAttempts = llmAttempts + 1
            return true
        end
        local providerAccepted = Input.Submit(
            view, "Can you do something about this?"
        )
        T.equal(providerAccepted, true, "optional provider can accept a fallback turn")
        T.equal(llmAttempts, 2, "accepted fallback is submitted once")
        T.equal(view.lastSemanticDialogueResult.decision.route, "llm_fallback",
            "accepted fallback keeps its pending semantic preview")
        T.equal(view.session.semanticDialoguePending.rawText,
            "Can you do something about this?",
            "accepted fallback retains the bounded request text for delivery")
        T.equal(#queued, queuedBeforeProviderAcceptance,
            "accepted provider turn does not also queue a local reply")
        T.falsy(Input.GetState(view).enabled,
            "pending provider turn prevents duplicate UI submissions")
        local duplicateAccepted, duplicateReason = Input.Submit(
            view, "Can you do something about this?"
        )
        T.falsy(duplicateAccepted,
            "direct duplicate submissions are rejected while a provider turn is pending")
        T.equal(duplicateReason, "conversation_busy",
            "duplicate submissions keep the existing busy response contract")
        T.equal(llmAttempts, 2, "a pending provider turn is never resubmitted")
        T.equal(view.session.semanticDialoguePending.rawText,
            "Can you do something about this?",
            "duplicate rejection preserves the original pending request")
        view.session.semanticDialoguePending = nil

        local part = Input.CreatePart({ x = 1, y = 2, width = 3, height = 4 }, {})
        T.equal(part.options.partID, "llmInput", "input factory owns its part id")
        T.equal(part.options.submit, Input.Submit, "input factory binds hybrid submit")

        local startupState = Input.GetState(nil)
        T.falsy(startupState.enabled, "input is disabled before session creation")
        T.falsy(startupState.visible, "orphaned input stays hidden without a view")
        local viewStartupState = Input.GetState({})
        T.truthy(viewStartupState.visible,
            "full-screen input remains mounted while its session is being created")

        session.busy = true
        local queuedTurnState = Input.GetState(view)
        T.falsy(queuedTurnState.enabled,
            "local semantic input stays disabled while an NPC line is queued")
        session.busy = nil
        session.queue = { { speaker = "npc", payload = { text = "Follow-up." } } }
        local multiQueuedTurnState = Input.GetState(view)
        T.falsy(multiQueuedTurnState.enabled,
            "local semantic input stays disabled while queued NPC messages remain")
        session.queue = {}
        local idleTurnState = Input.GetState(view)
        T.truthy(idleTurnState.enabled,
            "local semantic input re-enables once queued NPC messages finish")

        local choiceProjection = {
            currentGroupID = "conversation",
            revision = 1,
            groups = {
                {
                    id = "conversation",
                    candidates = {
                        {
                            id = "semantic:wellbeing",
                            display = { label = "Ask about wellbeing" },
                            frame = {
                                candidateID = "semantic:wellbeing",
                                requestRevision = 1,
                            },
                        },
                    },
                    capabilities = {
                        {
                            id = "semantic:follow",
                            display = { label = "Ask them to follow" },
                            status = "eligible",
                            frame = {
                                candidateID = "semantic:follow",
                                requestRevision = 1,
                            },
                        },
                    },
                },
            },
        }
        local choiceView = {
            semanticSuggestions = choiceProjection,
            session = {
                conversationID = "conversation-one",
                currentNodeID = "start",
            },
            spec = { npcID = "npc-alice" },
        }
        local presentedRows = Input.Internal.PresentSemanticChoices(choiceView, {})
        T.equal(#presentedRows, 2,
            "semantic projection adapts both candidate and capability rows")
        T.equal(presentedRows[1].id, "semantic:wellbeing",
            "semantic candidate keeps its stable row id")
        T.equal(presentedRows[2].source.semanticFrame.candidateID,
            "semantic:follow", "capability row keeps its typed click frame")

        local unavailableProjection = {
            currentGroupID = "conversation",
            revision = 2,
            groups = {
                {
                    id = "conversation",
                    candidates = {},
                    capabilities = {
                        {
                            id = "action.go_home",
                            display = { label = "Go home." },
                            status = "unavailable_rejected",
                            enabled = false,
                            reasonKey = "test.no_base",
                            reasonFallback = "No base has been established.",
                            frame = {
                                candidateID = "action.go_home",
                                requestRevision = 2,
                            },
                        },
                    },
                },
            },
        }
        local unavailableView = {
            semanticSuggestions = unavailableProjection,
            session = {
                conversationID = "conversation-one",
                currentNodeID = "start",
            },
            spec = { npcID = "npc-alice" },
        }
        local unavailableRows = Input.Internal.PresentSemanticChoices(
            unavailableView, {}
        )
        T.equal(#unavailableRows, 1,
            "unavailable capability remains visible as a semantic row")
        T.falsy(unavailableRows[1].enabled,
            "unavailable capability is disabled at the native UI boundary")
        T.equal(unavailableRows[1].tooltip, "No base has been established.",
            "unavailable capability exposes its specific reason on hover")

        local originalSubmitSemanticFrame = Input.SubmitSemanticFrame
        local submittedFrame
        Input.SubmitSemanticFrame = function(actualView, frame)
            T.equal(actualView, choiceView,
                "Core semantic row action submits against its native view")
            submittedFrame = frame
            return true, "accepted"
        end
        local clicked = presentedRows[1].action()
        T.truthy(clicked, "Core semantic row action accepts the typed frame")
        T.equal(submittedFrame.candidateID, "semantic:wellbeing",
            "Core semantic row action forwards the canonical frame")
        T.equal(choiceView.lastSemanticSuggestionReason, "accepted",
            "accepted semantic click records its result")

        local restoredChoices = 0
        PNC.Conversation = {
            Composer = {
                Internal = {
                    RestoreCurrentChoices = function(actualView)
                        T.equal(actualView, choiceView,
                            "rejected semantic click restores the native view")
                        restoredChoices = restoredChoices + 1
                        return true
                    end,
                },
            },
        }
        Input.SubmitSemanticFrame = function()
            return false, "stale_suggestion"
        end
        local rejected = presentedRows[2].action()
        T.falsy(rejected, "rejected Core semantic row action reports failure")
        T.equal(choiceView.lastSemanticSuggestionReason, "stale_suggestion",
            "rejected semantic click records its reason")
        T.equal(choiceView.lastSemanticSuggestionFailure.candidateID,
            "semantic:follow", "rejected click stores the failing candidate")
        T.equal(restoredChoices, 1,
            "rejected semantic click restores the production choice surface")

        local presentedWhileBusy = 0
        local busyView = {
            session = {
                busy = true,
                setPresentedChoices = function()
                    presentedWhileBusy = presentedWhileBusy + 1
                    return true
                end,
            },
            semanticSuggestions = choiceProjection,
        }
        local deferredRows = Input.Internal.PresentSemanticChoices(busyView, {})
        T.equal(deferredRows, nil,
            "Core presentation callback hides semantic rows while busy")
        local applied, deferredReason = Input.Internal.ApplySemanticChoices(
            busyView, choiceProjection
        )
        T.falsy(applied, "semantic rows are deferred while Core is busy")
        T.equal(deferredReason, "semantic_choices_deferred",
            "busy semantic presentation has an explicit deferred reason")
        T.equal(presentedWhileBusy, 0,
            "busy Core sessions do not receive clickable semantic rows")

        Input.SubmitSemanticFrame = originalSubmitSemanticFrame

        local authoredActionCount = 0
        local authoredResponseCount = 0
        local authoredHighlightCount = 0
        local rootFrame = {
            kind = "semantic_conversation_root_choice",
            candidateID = "conversation.root:menu:goodbye",
            requestRevision = 0,
            extensions = {
                origin = "conversation_root",
                rootNodeID = "menu",
                rootChoiceID = "goodbye",
                route = "conversation_root_choice",
            },
        }
        local authoredGoodbye = {
            id = "goodbye",
            text = "That's all. Stay safe.",
            log = true,
            enabled = true,
            action = function()
                authoredActionCount = authoredActionCount + 1
            end,
            response = function()
                authoredResponseCount = authoredResponseCount + 1
                return { fallback = "Farewell." }
            end,
            close = true,
            closeReason = "goodbye",
            onHighlightChanged = function(_, highlighted)
                if highlighted then authoredHighlightCount = authoredHighlightCount + 1 end
            end,
        }
        local coreView
        local coreSession = {
            conversationID = "conversation-native-bridge",
            context = {},
            currentNodeID = "menu",
            choices = {},
            busy = false,
            selectionCalls = 0,
            selectChoice = function(self, choice)
                self.selectionCalls = self.selectionCalls + 1
                self.choices = {}
                if choice.log ~= false then
                    self.loggedText = choice.text
                end
                choice.action(self.context, choice, self)
                self.response = type(choice.response) == "function"
                    and choice.response(self.context, choice.source, self)
                    or choice.response
                self.pendingClose = type(choice.close) == "function"
                    and choice.close(self.context, choice.source, self) == true
                    or choice.close == true
                self.pendingCloseReason = type(choice.closeReason) == "function"
                    and choice.closeReason(self.context, choice.source, self)
                    or choice.closeReason
                if self.pendingClose then
                    coreView:close(self.pendingCloseReason)
                end
                return true
            end,
        }
        coreView = {
            semanticSuggestions = {
                currentGroupID = "conversation_landing",
                rootGroupID = "conversation_landing",
                revision = 0,
                groups = {
                    {
                        id = "conversation_landing",
                        candidates = {
                            {
                                id = "conversation.root:menu:goodbye",
                                display = { label = "That's all. Stay safe." },
                                frame = rootFrame,
                            },
                        },
                        capabilities = {},
                    },
                },
            },
            session = coreSession,
            spec = { npcID = "npc-alice", context = {} },
            isConversationInteractive = function() return true end,
            close = function(self, reason)
                self.closed = true
                self.closeReason = reason
            end,
        }
        coreSession.view = coreView
        local coreRows = Input.Internal.PresentSemanticChoices(
            coreView, { {
                id = "goodbye",
                text = authoredGoodbye.text,
                log = authoredGoodbye.log,
                enabled = authoredGoodbye.enabled,
                action = authoredGoodbye.action,
                response = authoredGoodbye.response,
                close = authoredGoodbye.close,
                closeReason = authoredGoodbye.closeReason,
                onHighlightChanged = authoredGoodbye.onHighlightChanged,
                source = authoredGoodbye,
            } }
        )
        T.equal(#coreRows, 1,
            "native Core presentation keeps the authored semantic root row")
        T.equal(coreRows[1].log, true,
            "semantic root row preserves authored Core logging behavior")
        T.equal(coreRows[1].close, true,
            "semantic root row preserves authored close behavior")
        T.equal(coreRows[1].closeReason, "goodbye",
            "semantic root row preserves authored close reason")
        coreRows[1].onHighlightChanged(coreRows[1], true)
        local nativeAccepted = coreSession:selectChoice(coreRows[1])
        T.truthy(nativeAccepted, "native Core selection accepts the authored bridge")
        T.equal(coreSession.selectionCalls, 1,
            "semantic root execution does not re-enter Session:selectChoice")
        T.equal(authoredActionCount, 1,
            "authored Goodbye action executes exactly once")
        T.equal(authoredResponseCount, 1,
            "authored Goodbye response is evaluated exactly once")
        T.equal(coreSession.response.fallback, "Farewell.",
            "authored Goodbye response survives semantic decoration")
        T.equal(authoredHighlightCount, 1,
            "authored highlight callback survives semantic decoration")
        T.truthy(coreView.closed,
            "native Core close lifecycle survives semantic decoration")
        T.equal(coreView.closeReason, "goodbye",
            "native Core close lifecycle keeps the authored reason")

        local shortcutRoutedBefore = routed
        local shortcutPart
        local originalInputSubmit = Input.Submit
        Input.Submit = function(actualView, value, part)
            shortcutPart = part
            return originalInputSubmit(actualView, value, part)
        end
        local shortcutAccepted, shortcutReason = Input.SubmitSemanticFrame(view, {
            kind = "semantic_shortcut_frame",
            candidateID = "conversation.landing:whats_up",
            textFallback = "What's up?",
            requestRevision = 0,
            intent = "QUESTION",
            speechAct = "QUESTION",
            subject = "CONVERSATION_TOPIC",
            extensions = { route = "semantic_hub", hubID = "whats_up" },
        })
        T.truthy(shortcutAccepted, "shortcut frame uses the canonical text submit path")
        T.equal(shortcutReason, "accepted", "accepted shortcut has a stable reason")
        T.equal(routed, shortcutRoutedBefore,
            "shortcut is not reparsed as a second raw text turn")
        T.equal(appended[#appended].value, "What's up?",
            "shortcut submits its canonical utterance")
        T.equal(shortcutPart.semanticFrame.kind, "semantic_shortcut_frame",
            "shortcut keeps its typed semantic frame through the input seam")
        T.equal(shortcutPart.semanticFrame.extensions.route, "semantic_hub",
            "shortcut keeps its semantic hub route through the input seam")
        Input.Submit = originalInputSubmit

            local backAppended = {}
            local backQueued = {}
            local backView = {
            semanticSuggestions = {
                currentGroupID = "topic:wellbeing",
                rootGroupID = "conversation_landing",
                allowBack = true,
                revision = 0,
                groups = {
                    { id = "conversation_landing", candidates = {}, capabilities = {} },
                    { id = "topic:wellbeing", candidates = {}, capabilities = {} },
                },
            },
            session = {
                conversationID = "conversation-back",
                currentNodeID = "start",
                    append = function(self, speaker, value, metadata)
                        backAppended[#backAppended + 1] = {
                            speaker = speaker,
                            value = value,
                            metadata = metadata,
                        }
                        return { messageID = "back-message" }
                    end,
                    queueMessage = function(self, speaker, payload, metadata)
                        backQueued[#backQueued + 1] = {
                            speaker = speaker,
                            payload = payload,
                            metadata = metadata,
                        }
                    end,
                setPresentedChoices = function(self, rows)
                    self.presentedRows = rows
                    return true
                end,
            },
            isConversationInteractive = function() return true end,
        }
        local backRows = Input.Internal.PresentSemanticChoices(
            backView, backView.semanticSuggestions
        )
        T.equal(#backRows, 1, "nested topic exposes a Back row")
        T.equal(backRows[1].text, "Back", "Back row is presented first")
        local backAccepted, backReason = Input.SubmitSemanticFrame(backView, {
            kind = "semantic_back_click_frame",
            candidateID = "semantic.back:topic:wellbeing",
            groupID = "conversation_landing",
            fromGroupID = "topic:wellbeing",
            textFallback = "Let's talk about something else.",
            requestRevision = 0,
        })
        T.equal(backAccepted, true, "Back navigation uses semantic exchange path")
        T.equal(backReason, "accepted", "accepted Back navigation has stable reason")
        T.equal(#backAppended, 1, "Back navigation records one player line")
        T.equal(backAppended[1].speaker, "player",
                "Back navigation player line is attributed to player")
        T.equal(#backQueued, 1, "Back navigation queues one NPC acknowledgement")
        T.equal(backQueued[1].speaker, "npc",
                "Back navigation acknowledgement is attributed to NPC")
        T.truthy(type(backView.session.presentedRows) == "table",
            "navigation exchange reprojection leaves native choice surface valid")
        T.equal(backView.semanticSuggestions.currentGroupID,
            "conversation_landing", "Back navigation returns to landing group")

        backView.semanticSuggestions.currentGroupID = "topic:wellbeing"
        backView.semanticSuggestions.allowBack = false
        local disabledBackRows = Input.Internal.PresentSemanticChoices(
            backView, backView.semanticSuggestions
        )
        T.equal(disabledBackRows, nil,
            "required branches can disable Back through projection metadata")
        backView.semanticSuggestions.allowBack = true
        backView.semanticSuggestions.groups[2].allowBack = false
        local disabledGroupBackRows = Input.Internal.PresentSemanticChoices(
            backView, backView.semanticSuggestions
        )
        T.equal(disabledGroupBackRows, nil,
            "required groups can disable Back without disabling the whole projection")

        PNC = originalPNC
        PsychopatzCore = originalCore
        PsychopatzConversationLLMInput = originalInputClass
    end)

    T.test("semantic_dialogue_response_plan", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PNC = {}

        local Plan = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Dialogue/ResponsePlan.lua"
        )

        local ok, single = Plan.Build({
            dialogueAct = "WELLBEING_ACKNOWLEDGE",
            sourcePoolID = "semantic.question.wellbeing",
            segments = {
                {
                    kind = "translation",
                    templateID = "semantic.wellbeing.greeting",
                    fallback = "I'm glad to hear it.",
                    args = { npcName = "Mara" },
                },
                { kind = "literal", text = "Thanks for telling me." },
            },
        })
        T.equal(ok, true, "response plan accepts typed translation and literal segments")
        T.equal(single.kind, "dialogue_act_plan",
            "response plan exposes a stable typed schema")
        T.equal(single.sourcePoolID, "semantic.question.wellbeing",
            "response plan retains the contextual response pool owner")
        T.equal(#single.turns[1].segments, 2,
            "response plan keeps bounded multi-part composition")

        local firstText = Plan.Render(single, function(templateID, fallback, args)
            return fallback .. " " .. tostring(args.npcName or templateID)
        end)
        T.equal(firstText, "I'm glad to hear it. Mara Thanks for telling me.",
            "response plan renders localized and literal segments in order")
        local detailed = Plan.RenderDetailed(single, function(templateID, fallback, args)
            return fallback .. " " .. tostring(args.npcName or templateID),
                "UI_Test_ResponsePlan"
        end, 1)
        T.equal(detailed.text, firstText,
            "response plan detailed rendering preserves composed text")
        T.equal(#detailed.segments, 2,
            "response plan detailed rendering exposes every segment")
        T.equal(detailed.translationKeys[1], "UI_Test_ResponsePlan",
            "response plan detailed rendering preserves translation provenance")

        local secondOK, second = Plan.Build({
            dialogueAct = "WELLBEING_FOLLOWUP",
            turns = {
                {
                    continuation = "await_player",
                    segments = {
                        {
                            kind = "translation",
                            templateID = "semantic.wellbeing.followup",
                            fallback = "How are you holding up?",
                        },
                    },
                },
            },
        })
        T.equal(secondOK, true, "response plan accepts a bounded continuation turn")

        local composedOK, composed = Plan.Compose(single, second)
        T.equal(composedOK, true, "response plans compose without branch-specific logic")
        T.equal(#composed.turns, 2,
            "composed response plan retains both conversational turns")
        T.equal(composed.turns[2].continuation, "await_player",
            "composed plan preserves the next-turn contract")

        local renderedTurns = Plan.RenderTurns(composed)
        T.equal(#renderedTurns, 2,
            "composed plans render every bounded turn")
        T.equal(renderedTurns[2], "How are you holding up?",
            "fallback rendering remains available without a translation provider")

        local response = {
            templateID = "semantic.greet.acknowledged",
            fallback = "Hey there.",
        }
        T.equal(Plan.Attach(response, "GREET_ACKNOWLEDGED"), response,
            "response plan attaches at the shared response boundary")
        T.truthy(response.plan, "response carries its composable plan")
        T.equal(response.plan.turns[1].segments[1].templateID,
            response.templateID,
            "attached plan preserves the stable response ID")

        local invalid, invalidReason = Plan.Build({
            dialogueAct = "BROKEN",
            segments = {
                { kind = "unsupported", text = "no" },
            },
        })
        T.falsy(invalid, "response plan rejects unsupported segment kinds")
        T.equal(invalidReason, "response_plan_segment_kind_unsupported:unsupported",
            "response plan reports the unsupported segment kind")
    end)

    T.test("semantic_dialogue_rule_provider", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PNC = {}
        local Provider = T.load(
            "ProjectHoomans", "shared",
            "PNC/ConvoEngine/Dialogue/RuleProvider.lua")

        T.falsy(Provider.IsBound(), "rule provider starts unbound")
        local passed, reason = Provider.EvaluateGateStatus({}, {})
        T.equal(passed, "UNKNOWN", "unbound rules fail closed")
        T.equal(reason, "conversation_rules_unavailable",
            "unbound rules expose a bounded reason")

        local implementation = {
            EvaluateGateStatus = function(gate, context)
                return "PASS", "test_bound"
            end,
        }
        local bound, bindReason = Provider.Bind(implementation)
        T.truthy(bound, bindReason)
        T.truthy(Provider.IsBound(), "rule provider reports its binding")
        local status, statusReason = Provider.EvaluateGateStatus({}, {})
        T.equal(status, "PASS", "bound rules delegate gate evaluation")
        T.equal(statusReason, "test_bound", "bound rules preserve the reason")

        local Kernel = T.load(
            "ProjectHoomans", "shared",
            "PNC/ConvoEngine/Dialogue/FlowKernel.lua")
        T.equal(Kernel.Internal.Rules, Provider,
            "flow kernel consumes the semantic rule provider contract")
    end)

    T.test("semantic_dialogue", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PsychopatzCore = {}
        PNC = {}

        local Semantic = T.load(
            "PsychopatzCore",
            "common",
            "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic.lua"
        )
        T.load("PsychopatzCore", "common", "PsychopatzCore/ConvoEngine/DialogueState.lua")
        T.load("PsychopatzCore", "common", "PsychopatzCore/ConvoEngine/DialogueRouter.lua")
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Semantics/PNC_SemanticCatalog.lua"
        )
        local Policy = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Dialogue/Policy.lua"
        )
        local Router = PsychopatzCore.ConvoEngine.DialogueRouter
        local registered, response = Policy.RegisterResponse("TEST_BRANCH", {
            templateID = "semantic.test",
            fallback = "Test response.",
        })
        T.equal(registered, true, "response templates are data-driven")
        T.equal(response.templateID, "semantic.test", "response template registration")

        local state = PsychopatzCore.ConvoEngine.DialogueState.New({
            participants = { "player:one", "npc:alice" },
            maxEvents = 2,
        })
        local water = Semantic.Parser.Parse("Can you bring me some water?")
        local recorded, event = state:Record(water, { timestamp = 100 })
        T.equal(recorded, true, "water IR enters dialogue state")
        T.equal(event.action, "FETCH", "state stores semantic action")
        T.equal(event.object.category, "WATER", "state stores compact object")
        T.equal(event.object.quantity, "SOME", "state stores object quantity")
        T.equal(state.currentTopic, "FETCH", "state derives current topic")
        T.equal(state.pendingRequest.object.category, "WATER",
            "request remains available for downstream cognition")

        local follow = Semantic.Parser.Parse("Follow me.")
        state:Record(follow, { timestamp = 200 })
        T.equal(#state:Recent(nil, false), 2, "state history is bounded")
        T.equal(state:Recent(nil, false)[1].action, "FETCH",
            "oldest bounded event remains ordered")
        T.equal(state:Recent(1)[1].action, "FOLLOW",
            "newest event is available without full history")

        local command = Policy.Decide(follow, state, { llmEnabled = false })
        T.equal(command.route, "deterministic",
            "high-confidence command does not need LLM")
        T.equal(command.branch, "COMMAND_ACCEPTED",
            "command selects a semantic branch")
        T.equal(command.actionIntent.action, "FOLLOW",
            "policy returns an action intent only")
        T.falsy(command.executed, "policy never executes gameplay")

        local unknown = Semantic.Parser.Parse("Can you do something about this?")
        local noLLM = Policy.Decide(unknown, state, { llmEnabled = false })
        T.equal(noLLM.route, "deterministic",
            "game remains usable with LLM disabled")
        T.equal(noLLM.branch, "ASK_CLARIFICATION",
            "unknown input gets a deterministic safe response")
        T.equal(noLLM.response.templateID, "semantic.ask_clarification",
            "clarification is represented as a response template")

        local llmFallback = Policy.Decide(unknown, state, { llmEnabled = true })
        T.equal(llmFallback.route, "llm_fallback",
            "LLM is only selected for low-confidence input")
        T.equal(llmFallback.actionIntent, nil,
            "ambiguous input cannot create a gameplay action")

        local question = Semantic.Parser.Parse("Where is John?")
        local questionDecision = Policy.Decide(question, state, {
            llmEnabled = true,
        })
        T.equal(questionDecision.route, "deterministic",
            "unresolved references can clarify without forcing an LLM call")
        T.equal(questionDecision.branch, "QUESTION_RECEIVED",
            "read-only location questions reach the local fact responder")
        T.equal(questionDecision.response.templateID,
            "semantic.question.location_unknown",
            "unknown locations receive an explicit uncertainty response")
        T.equal(questionDecision.actionIntent, nil,
            "a local fact question never creates a gameplay action")

        local referenceIR = Semantic.IR.New({
            rawText = "Take this",
            normalizedText = "take this",
            intent = "REQUEST",
            speechAct = "REQUEST",
            action = "TAKE",
            object = { reference = "THIS", unresolved = true },
            confidence = 0.90,
        })
        state:Record(referenceIR, { timestamp = 300 })
        local resolved, resolveReason = state:ResolveReference({ reference = "THIS" })
        T.equal(resolved.reference, "THIS", "state preserves pronoun reference")
        T.equal(resolveReason, "last_object", "state exposes local reference reason")

        local processedIR, processedDecision = Policy.Process(
            "Stop.",
            state,
            { llmEnabled = false },
            { timestamp = 400 }
        )
        T.equal(processedIR.action, "STOP", "policy process parses input")
        T.equal(processedDecision.branch, "COMMAND_ACCEPTED",
            "policy process returns deterministic decision")

        local routed = Router.New({
            policy = Policy,
            context = { llmEnabled = false },
            stateSpec = { maxEvents = 2 },
        })
        local preview = routed:Preview("Follow me.", nil, { timestamp = 450 })
        T.equal(preview.accepted, true, "router previews parsed utterances")
        T.equal(preview.decision.actionIntent.action, "FOLLOW",
            "preview exposes the deterministic action")
        T.equal(routed:Snapshot().sequence, 0,
            "preview does not mutate dialogue state")
        local routedResult = routed:Process("Follow me.", nil, { timestamp = 500 })
        T.equal(routedResult.accepted, true, "router accepts parsed utterances")
        T.equal(routedResult.decision.route, "deterministic",
            "router keeps high-confidence input in Lua")
        T.equal(routedResult.decision.actionIntent.action, "FOLLOW",
            "router exposes the same semantic action intent")
        T.equal(routedResult.sequence, 1, "router records a bounded state event")

        local malformed = routed:ProcessIR({
            schemaVersion = 1,
            schema = "psychopatz.semantic.dialogue-ir.v1",
            kind = "utterance",
            rawText = "bad",
            normalizedText = "bad",
            intent = 7,
            confidence = 0.90,
        })
        T.falsy(malformed.accepted, "malformed provider IR is rejected")
        T.equal(malformed.reason, "invalid_intent",
            "IR validation explains malformed provider data")

        local routedUnknown = routed:Process(
            "Can you do something about this?",
            nil,
            { timestamp = 600 }
        )
        T.equal(routedUnknown.decision.branch, "ASK_CLARIFICATION",
            "router provides a safe no-LLM branch")
        T.equal(#routed:Snapshot().recentSemanticEvents, 2,
            "router state remains bounded")
    end)

    T.test("semantic_dialogue_suggestions_availability", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PsychopatzCore = {
            Semantics = {
                IR = {
                    New = function(value) return value end,
                },
            },
            Conversation = {
                Text = {
                    Resolve = function(value) return value.fallback end,
                },
            },
            Translation = {
                GetKey = function(_, _, fallback) return fallback end,
            },
        }
        PNC = {
            Semantics = {
                SemanticDialogueRuntime = {
                    IsEnabled = function() return true end,
                },
                CapabilityCatalog = {
                    ListActions = function()
                        return {
                            { id = "FOLLOW", dispatchable = true },
                            { id = "GO", dispatchable = true },
                            { id = "STAY", dispatchable = true },
                        }
                    end,
                },
            },
        }
        PNC.ConvoEngine = PNC.ConvoEngine or {}
        ZombRand = function() return 1 end

        PNC.Identity = {}
        T.load("ProjectHoomans", "shared", "PNC/Core/Identity/PNC_Identity.lua")
        PNC.ConvoEngine.SuggestionPredicates = {}
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Dialogue/SuggestionPredicates.lua"
        )
        PNC.ConvoEngine.DialogueBranchOffers = {}
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Dialogue/BranchOffers.lua"
        )
        PNC.Semantics.ActorConversationContext = {}
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Semantics/PNC_ActorConversationContext.lua"
        )
        PNC.ConvoEngine.DialogueChoiceRanking = {}
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Suggestions/Ranking.lua"
        )

        local registry = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Suggestions/Registry.lua"
        )
        local staticProvider = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Suggestions/StaticProvider.lua"
        )
        local capabilityProvider = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Suggestions/CapabilityProvider.lua"
        )
        local socialProvider = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Suggestions/SocialProvider.lua"
        )

        local originalRequire = require
        local loadedModules = {
            ["PNC/ConvoEngine/Suggestions/Registry"] = registry,
            ["PNC/ConvoEngine/Suggestions/StaticProvider"] = staticProvider,
            ["PNC/ConvoEngine/Suggestions/CapabilityProvider"] = capabilityProvider,
            ["PNC/ConvoEngine/Suggestions/SocialProvider"] = socialProvider,
        }
        require = function(name)
            return loadedModules[name] or originalRequire(name)
        end

        local Suggestions = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Dialogue/Suggestions.lua"
        )
        require = originalRequire

        local projection = Suggestions.Build({
            accepted = true,
            sequence = 7,
            ir = {},
            decision = {},
        }, {
            baseEstablished = false,
            actorAuthority = {
                eligible = true,
                owned = true,
                companion = true,
            },
            npcState = {
                activeBehavior = "idle",
                healthState = "healthy",
                orderKind = "idle",
                followState = { mode = "idle" },
            },
            campSiteCandidates = {
                {
                    id = "action.camp_site:bedroom",
                    siteID = "site:bedroom",
                    roomID = "room:bedroom",
                    roomName = "Bedroom",
                    x = 10,
                    y = 11,
                    z = 0,
                },
            },
        })

        local campGroup
        for _, group in ipairs(projection.groups or {}) do
            if group.id == Suggestions.COMPANION_CAMP_GROUP_ID then
                campGroup = group
                break
            end
        end
        T.truthy(campGroup, "camp group is projected for an owned companion")
        T.equal(#campGroup.capabilities, 2,
            "a discovered room produces an automatic and a specific camp row")
        T.equal(campGroup.capabilities[1].display.label, "Let's camp here.",
            "the automatic camp row is presented first")
        T.equal(campGroup.capabilities[1].capability.selectionMode, "auto",
            "the automatic camp row retains auto selection semantics")
        T.equal(campGroup.capabilities[1].status, "eligible",
            "automatic camp capability exposes its top-level eligible status")
        T.truthy(campGroup.capabilities[1].enabled,
            "automatic camp capability remains enabled for the UI adapter")
        T.truthy(campGroup.capabilities[1].frame.target.clientHint,
            "automatic camp capability carries the bounded best-site hint")
        T.equal(campGroup.capabilities[2].display.label, "Let's camp in the bedroom.",
            "the specific room row exposes the concrete room type")
        T.equal(campGroup.capabilities[2].capability.selectionMode, "specific",
            "the specific camp row retains explicit selection semantics")
        T.truthy(campGroup.capabilities[2].enabled,
            "the specific room capability remains enabled for the UI adapter")

        local campfireProjection = Suggestions.Build({
            accepted = true,
            sequence = 8,
            ir = {},
            decision = {},
        }, {
            baseEstablished = true,
            actorAuthority = {
                eligible = true,
                owned = true,
                companion = true,
            },
            npcState = {
                activeBehavior = "idle",
                healthState = "healthy",
                orderKind = "idle",
                followState = { mode = "idle" },
            },
            campSiteCandidates = {
                {
                    id = "action.camp_site:fire",
                    kind = "campfire",
                    campfireID = "fire:1",
                    scope = "campfire",
                    x = 12,
                    y = 11,
                    z = 0,
                },
            },
        })
        local campfireGroup
        for _, group in ipairs(campfireProjection.groups or {}) do
            if group.id == Suggestions.COMPANION_CAMP_GROUP_ID then
                campfireGroup = group
                break
            end
        end
        T.truthy(campfireGroup, "campfire candidate projects into the camp group")
        T.equal(campfireGroup.capabilities[2].display.label,
            "Let's camp by the campfire.",
            "specific campfire row exposes the concrete campfire type")

        local goHome
        for _, capability in ipairs(projection.permittedCapabilities or {}) do
            if capability.action == "GO" then
                goHome = capability
                break
            end
        end
        T.truthy(goHome, "Go Home remains visible for an owned companion")
        T.equal(goHome.status, "unavailable_rejected",
            "Go Home is unavailable without a base")
        T.falsy(goHome.enabled,
            "Go Home is disabled without a base")
        T.equal(goHome.reasonCode, "base_required",
            "Go Home carries the stable no-base reason")

        local function capabilityFor(projection, action)
            for _, capability in ipairs(projection.permittedCapabilities or {}) do
                if capability.action == action then return capability end
            end
            return nil
        end

        local follow = capabilityFor(projection, "FOLLOW")
        local stay = capabilityFor(projection, "STAY")
        T.truthy(follow, "idle companion exposes the Follow action")
        T.equal(follow.status, "eligible", "Follow is eligible while idle")
        T.falsy(stay, "idle companion hides the non-actionable Stay toggle")
        local ordersGroup
        for _, group in ipairs(projection.groups or {}) do
            if group.id == Suggestions.COMPANION_ORDERS_GROUP_ID then
                ordersGroup = group
                break
            end
        end
        local groupActions = {}
        for _, capability in ipairs(ordersGroup and ordersGroup.capabilities or {}) do
            groupActions[capability.action] = capability
        end
        T.truthy(groupActions.FOLLOW,
            "Follow is present in the rendered companion orders group")
        T.falsy(groupActions.STAY,
            "Stay is absent from the rendered group while idle")

        local followingProjection = Suggestions.Build({
            accepted = true,
            sequence = 10,
            ir = {},
            decision = {},
        }, {
            baseEstablished = true,
            actorAuthority = {
                eligible = true,
                owned = true,
                companion = true,
            },
            npcState = {
                activeBehavior = "idle",
                healthState = "healthy",
                orderKind = "follow",
                followState = { mode = "following" },
            },
            campSiteCandidates = {},
        })
        local followingAction = capabilityFor(followingProjection, "FOLLOW")
        local stayAction = capabilityFor(followingProjection, "STAY")
        T.falsy(followingAction,
            "following companion hides the redundant Follow toggle")
        T.truthy(stayAction, "following companion exposes the Stay action")
        T.equal(stayAction.status, "eligible", "Stay is eligible while following")

        local movingProjection = Suggestions.Build({
            accepted = true,
            sequence = 11,
            ir = {},
            decision = {},
        }, {
            baseEstablished = true,
            actorAuthority = {
                eligible = true,
                owned = true,
                companion = true,
            },
            npcState = {
                activeBehavior = "FollowOwner:moving",
                healthState = "healthy",
                orderKind = "idle",
                followState = { mode = "following" },
            },
        })
        local movingFollow = capabilityFor(movingProjection, "FOLLOW")
        local movingStay = capabilityFor(movingProjection, "STAY")
        T.equal(movingFollow.status, "eligible",
            "a transient moving phase does not imply a durable follow order")
        T.falsy(movingStay,
            "Stay stays hidden until the durable follow order is active")

        local busyProjection = Suggestions.Build({
            accepted = true,
            sequence = 9,
            ir = {},
            decision = {},
        }, {
            baseEstablished = true,
            actorAuthority = {
                eligible = true,
                owned = true,
                companion = true,
            },
            npcState = {
                activeBehavior = "busy",
                healthState = "healthy",
                orderKind = "idle",
                followState = { mode = "idle" },
            },
            campSiteCandidates = {},
        })
        local busyGoHome
        for _, capability in ipairs(busyProjection.permittedCapabilities or {}) do
            if capability.action == "GO" then
                busyGoHome = capability
                break
            end
        end
        T.truthy(busyGoHome, "Go Home remains visible while the companion is busy")
        T.equal(busyGoHome.reasonCode, "companion_busy",
            "busy Go Home explains the companion-state rejection")
        T.falsy(capabilityFor(busyProjection, "FOLLOW"),
            "Follow hides while the companion is busy")
        T.falsy(capabilityFor(busyProjection, "STAY"),
            "Stay hides while the companion is busy")

        local incapacitatedProjection = Suggestions.Build({
            accepted = true,
            sequence = 12,
            ir = {},
            decision = {},
        }, {
            baseEstablished = true,
            actorAuthority = {
                eligible = true,
                owned = true,
                companion = true,
            },
            npcState = {
                activeBehavior = "FollowOwner:abstract",
                healthState = "incapacitated",
                orderKind = "follow",
                followState = { mode = "abstract_follow" },
            },
            campSiteCandidates = {
                {
                    id = "action.camp_site:incapacitated",
                    siteID = "site:incapacitated",
                    roomID = "room:incapacitated",
                    x = 10,
                    y = 10,
                    z = 0,
                },
            },
        })
        T.falsy(capabilityFor(incapacitatedProjection, "FOLLOW"),
            "Follow hides while the companion is incapacitated")
        T.falsy(capabilityFor(incapacitatedProjection, "STAY"),
            "Stay hides while the companion is incapacitated")
        local incapacitatedCampGroup
        for _, group in ipairs(incapacitatedProjection.groups or {}) do
            if group.id == Suggestions.COMPANION_CAMP_GROUP_ID then
                incapacitatedCampGroup = group
                break
            end
        end
        T.truthy(incapacitatedCampGroup,
            "camp group remains inspectable while the companion is incapacitated")
        T.falsy(incapacitatedCampGroup.capabilities[1].enabled,
            "camp destination is disabled while the companion is incapacitated")
        T.equal(incapacitatedCampGroup.capabilities[1].reasonCode,
            "companion_incapacitated",
            "camp destination explains the incapacitation rejection")

        local emptyProjection = Suggestions.Build({
            accepted = true,
            sequence = 8,
            ir = {},
            decision = {},
        }, {
            baseEstablished = false,
            actorAuthority = {
                eligible = true,
                owned = true,
                companion = true,
            },
            npcState = {
                activeBehavior = "idle",
                healthState = "healthy",
                orderKind = "idle",
                followState = { mode = "idle" },
            },
            campSiteCandidates = {},
        })
        local campNavigation
        for _, candidate in ipairs(emptyProjection.candidates or {}) do
            if candidate.id == "companion.orders:camp" then
                campNavigation = candidate
                break
            end
        end
        T.truthy(campNavigation,
            "camp navigation remains visible when no location is available")
        T.falsy(campNavigation.enabled,
            "camp navigation is disabled without a candidate")
        T.equal(campNavigation.status, "unavailable_no_camp_site",
            "camp navigation exposes the empty-location status")
        T.equal(campNavigation.reasonCode, "no_camp_site",
            "camp navigation carries the stable empty-location reason")
        local emptyCampGroup
        for _, group in ipairs(emptyProjection.groups or {}) do
            if group.id == Suggestions.COMPANION_CAMP_GROUP_ID then
                emptyCampGroup = group
                break
            end
        end
        T.truthy(emptyCampGroup,
            "camp group remains inspectable when no location is available")
        T.equal(emptyCampGroup.capabilities[1].display.label,
            "Let's camp here.",
            "automatic camp choice remains visible without a valid location")
        T.falsy(emptyCampGroup.capabilities[1].enabled,
            "automatic camp choice is disabled without a valid location")
        T.equal(emptyCampGroup.capabilities[1].reasonCode, "no_camp_site",
            "automatic camp choice explains the missing-location rejection")
    end)

    T.test("semantic_discourse_risk", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PNC = PNC or {}
        PNC.Semantics = PNC.Semantics or {}

        local Risk = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Dialogue/RiskPolicy.lua"
        )

        local conversation = {
            intent = "DISAGREE",
            speechAct = "DISAGREE",
            confidence = 0.72,
            extensions = {
                discourseFrame = {
                    contextualConfidence = 0.82,
                },
            },
        }
        local result = Risk.Assess(conversation, {}, {})
        T.equal(result.accepted, true, "medium-confidence conversation is admitted")
        T.equal(
            result.riskClass,
            "conversation",
            "conversation risk class"
        )
        T.equal(
            result.reason,
            "context_reinforced_conversation",
            "context can reinforce safe conversation"
        )

        local lowConversation = {
            intent = "DISAGREE",
            speechAct = "DISAGREE",
            confidence = 0.55,
            extensions = {
                discourseFrame = {
                    contextualConfidence = 0.67,
                },
            },
        }
        result = Risk.Assess(lowConversation, {}, {})
        T.equal(
            result.accepted,
            true,
            "context may lift safe conversation over medium threshold"
        )
        T.equal(
            result.reason,
            "context_supported_conversation",
            "context-supported conversation reason"
        )

        local mutation = {
            intent = "REQUEST",
            speechAct = "REQUEST",
            action = "FOLLOW",
            confidence = 0.82,
            diagnostics = {},
            extensions = {
                discourseFrame = {
                    contextualConfidence = 1.0,
                },
            },
        }
        result = Risk.Assess(mutation, {}, {})
        T.equal(result.accepted, false, "context cannot lift mutation")
        T.equal(
            result.reason,
            "action_confidence_below_high_threshold",
            "mutation keeps high-confidence requirement"
        )

        local deferred = {
            intent = "REQUEST",
            speechAct = "REQUEST",
            action = "GIVE",
            confidence = 0.97,
            object = {
                unresolved = true,
                text = "apple",
            },
            provenance = {
                candidatePass = "exact",
            },
            diagnostics = {
                unresolvedEntity = true,
                candidateSelection = {
                    rejections = {},
                },
            },
        }
        result = Risk.Assess(deferred, {}, {})
        T.equal(
            result.accepted,
            true,
            "exact open-text item binding may defer to authoritative selectors"
        )
        T.equal(
            result.reason,
            "strict_mutation_deferred_resolution",
            "deferred exact binding is explicit"
        )

        local suspicious = {
            intent = "REQUEST",
            speechAct = "REQUEST",
            action = "GIVE",
            confidence = 0.89,
            object = {
                unresolved = true,
                text = "waterr",
            },
            provenance = {
                candidatePass = "exact",
            },
            diagnostics = {
                unresolvedEntity = true,
                candidateSelection = {
                    rejections = {
                        {
                            reason = "fuzzy_mutating_action",
                            patternID = "pnc.request.give",
                        },
                    },
                },
            },
        }
        result = Risk.Assess(suspicious, {}, {})
        T.equal(result.accepted, false, "typo-like unresolved mutation is rejected")
        T.equal(
            result.reason,
            "unresolved_action_reference",
            "typo-like unresolved mutation reason"
        )

        local recovered = {
            intent = "REQUEST",
            speechAct = "REQUEST",
            action = "GO",
            confidence = 0.99,
            provenance = {
                surfaceRecovery = {
                    kind = "segmentation",
                },
            },
            diagnostics = {
                recoveredMatch = true,
            },
        }
        result = Risk.Assess(recovered, {}, {})
        T.equal(result.accepted, false, "recovered mutation is rejected")
        T.equal(
            result.reason,
            "recovered_action_requires_confirmation",
            "recovered mutation reason"
        )

        local identity = {
            intent = "INFORM",
            speechAct = "INFORM",
            confidence = 0.81,
            socialContext = {
                identityClaim = true,
            },
        }
        result = Risk.Assess(identity, {}, {})
        T.equal(result.accepted, false, "identity mutation stays strict")
        T.equal(result.riskClass, "identity_mutation", "identity risk class")
        T.equal(
            result.reason,
            "action_confidence_below_high_threshold",
            "identity mutation keeps high-confidence requirement"
        )
    end)

    T.test("semantic_emote_result_delivery", function()
        -- uses shared kernel T
        local CLIENT = T.path("ProjectHoomans", "client", "")
        T.addPackagePaths()

        local speech = {}
        local diary = {}
        local playerResolutionCalls = 0
        local npcResolutionCalls = 0
        local player = {
            getUsername = function() return "alice" end,
        }
        local target = { id = "npc-one", name = "Morgan" }
        local body = {}

        PNC = {
            Core = { Now = function() return 1000 end },
            Semantics = {},
            Registry = {
                GetLiveZombie = function(id)
                    return id == target.id and body or nil
                end,
                Get = function(id)
                    return id == target.id and target or nil
                end,
            },
            NPCIdentityPresentation = {
                GetName = function(value) return value.name or value.id end,
            },
            Network = { ClientState = {} },
            Conversation = {
                Diary = {
                    Append = function(npcID, entry)
                        diary[#diary + 1] = { npcID = npcID, entry = entry }
                    end,
                },
            },
            SemanticSpeechPresentation = {
                Receive = function(packet)
                    speech[#speech + 1] = packet
                    return true, "queued"
                end,
            },
            CompanionCommandPresentation = {
                Internal = {},
            },
        }

        PNC.CompanionCommandPresentation.Internal.Registry = PNC.Registry
        PNC.CompanionCommandPresentation.Internal.CompanionSpeech = {
            ResolvePlayerEmote = function(_, emoteID)
                playerResolutionCalls = playerResolutionCalls + 1
                return {
                    responsePlanID = "semantic.emote.player",
                    realizationFamily = "emote_player",
                    realizationID = "semantic.emote.player." .. tostring(emoteID),
                    fallback = "semantic player text",
                    semanticOwned = true,
                }
            end,
            ResolveNPCEmote = function(_, emoteID)
                npcResolutionCalls = npcResolutionCalls + 1
                return {
                    responsePlanID = "semantic.emote.reply",
                    realizationFamily = "emote_reply",
                    realizationID = "semantic.emote.reply." .. tostring(emoteID),
                    fallback = "semantic NPC text",
                    semanticOwned = true,
                }
            end,
        }
        PNC.CompanionCommandPresentation.BuildSpeechContext = function()
            return { name = target.name, names = target.name, count = 1 }
        end

        getSpecificPlayer = function() return player end

        local SpeechProvider = T.load(
            CLIENT .. "PNC/ConvoEngine/ConversationSpeechProvider.lua")
        SpeechProvider.Bind(PNC.SemanticSpeechPresentation)

        T.load(CLIENT .. "PNC/Commands/PNC_CompanionCommandPresentation_PlayerEmoteResult.lua")

        local result = {
            requestID = "request-1",
            eventID = "interaction-1",
            emote = "thumbsup",
            targets = {
                {
                    npcID = target.id,
                    accepted = true,
                    resolvedText = "Good.",
                    responsePlanID = "semantic.emote.reply",
                    realizationFamily = "emote_reply",
                    realizationID = "semantic.emote.reply.thumbsup",
                    factRefs = { "fact:water" },
                    interactionType = "player_emote_thumbs_up",
                    interaction = {
                        source = "emote",
                        act = "ACK",
                        topic = "water",
                    },
                    replyInteraction = {
                        source = "npc_speech",
                        act = "ACK",
                        topic = "water",
                    },
                },
            },
        }

        local handled = PNC.CompanionCommandPresentation
            .HandlePlayerEmoteInteractionResult(result)
        T.equal(handled, true, "semantic emote result was not handled")
        T.equal(#speech, 1, "resolved semantic reply was not delivered once")
        T.equal(speech[1].text, "Good.",
            "semantic result delivery changed the resolved text")
        T.equal(speech[1].responsePlanID, "semantic.emote.reply",
            "semantic result lost response plan provenance")
        T.equal(speech[1].realizationID, "semantic.emote.reply.thumbsup",
            "semantic result lost realization provenance")
        T.equal(speech[1].family, "emote_interaction_reply",
            "semantic emote reply was left in the player emote queue family")
        T.equal(speech[1].priority, 100,
            "semantic emote reply is not suppressed by the player emote queue")
        T.equal(speech[1].pumpImmediately, true,
            "semantic emote reply is not pumped immediately")
        T.equal(speech[1].source.deliveryOwner, "player_emote",
            "semantic emote reply diary ownership is not explicit")
        T.equal(npcResolutionCalls, 0,
            "resolved semantic text was fed back through NPC realization selection")
        T.equal(playerResolutionCalls, 1, "player emote presentation was not resolved")
        T.equal(#diary, 1, "semantic emote result was not recorded once")
        T.equal(diary[1].entry.npcText, "Good.",
            "diary did not retain the delivered semantic text")

        local duplicate = PNC.CompanionCommandPresentation
            .HandlePlayerEmoteInteractionResult(result)
        T.equal(duplicate, false, "duplicate emote result was replayed")
        T.equal(#speech, 1, "duplicate semantic reply was delivered")
        T.equal(#diary, 1, "duplicate semantic reply was recorded")
    end)

    T.test("semantic_entity_resolution", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PsychopatzCore = {}
        PNC = {}

        local Semantic = T.load(
            "PsychopatzCore",
            "common",
            "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic.lua"
        )
        T.load("PsychopatzCore", "common", "PsychopatzCore/ConvoEngine/DialogueState.lua")
        T.load("PsychopatzCore", "common", "PsychopatzCore/ConvoEngine/DialogueRouter.lua")
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Semantics/PNC_SemanticCatalog.lua"
        )
        local Policy = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Dialogue/Policy.lua"
        )
        local EntityResolver = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Semantics/PNC_SemanticEntityResolver.lua"
        )
        local ReferenceResolver = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Dialogue/ReferenceResolver.lua"
        )

        local index = EntityResolver.BuildIndex({
            {
                id = "npc:sarah",
                entityType = "npc",
                name = "Sarah Connor",
                aliases = { "Sarah", "Sarah Connor" },
            },
            {
                id = "npc:alex-one",
                entityType = "npc",
                name = "Alex One",
                aliases = { "Alex" },
            },
            {
                id = "npc:alex-two",
                entityType = "npc",
                name = "Alex Two",
                aliases = { "Alex" },
            },
            {
                id = "npc:hidden",
                entityType = "npc",
                name = "Hidden Survivor",
                aliases = { "Hidden" },
                known = false,
            },
        })

        local router = PsychopatzCore.ConvoEngine.DialogueRouter.New({
            stateSpec = { maxEvents = 4 },
            parser = Semantic.Parser.Parse,
            contextResolver = ReferenceResolver.Resolve,
            policy = Policy,
            context = {
                llmEnabled = false,
                semanticEntityIndex = index,
            },
        })

        local named = router:Preview("Help Sarah")
        T.equal(named.ir.target.id, "npc:sarah",
            "known name binds to a stable NPC identity")
        T.equal(named.ir.target.unresolved, false,
            "known name is no longer unresolved")
        T.equal(named.ir.diagnostics.entityResolutionCount, 1,
            "entity resolver reports one resolved target")
        T.equal(named.decision.branch, "COMMAND_ACCEPTED",
            "known entity reaches deterministic policy")

        local ambiguous = router:Preview("Help Alex")
        T.equal(ambiguous.ir.target.unresolved, true,
            "ambiguous name is not guessed")
        T.equal(ambiguous.ir.diagnostics.entityResolutionFailures[1].reason,
            "ambiguous_entity", "ambiguity is diagnosable")
        T.equal(ambiguous.decision.branch, "ASK_CLARIFICATION",
            "ambiguous name asks for clarification")

        local unknown = router:Preview("Help Jordan")
        T.equal(unknown.ir.target.unresolved, true,
            "unknown name remains unresolved")
        T.equal(unknown.ir.diagnostics.entityResolutionFailures[1].reason,
            "unknown_entity", "unknown name is diagnosable")

        local hidden = router:Preview("Help Hidden")
        T.equal(hidden.ir.target.unresolved, true,
            "unauthorized identity is not exposed by the index")

        local stateful = router:Process(
            "Bring water to Sarah.",
            nil,
            { timestamp = 100 }
        )
        T.equal(stateful.ir.target.id, "npc:sarah",
            "resolved target is retained in bounded event state")

        local followUp = router:Preview(
            "Bring it to him.",
            nil,
            { timestamp = 200 }
        )
        T.equal(followUp.ir.object.category, "WATER",
            "context resolves the follow-up object")
        T.equal(followUp.ir.target.id, "npc:sarah",
            "context resolves the follow-up person")
        T.equal(followUp.ir.diagnostics.unresolvedEntity, false,
            "fully resolved follow-up has no unresolved entities")
        T.equal(followUp.ir.confidenceBand, "high",
            "context resolution restores confidence lost to pronouns")
    end)

    T.test("semantic_evidence_bounds", function()
        -- uses shared kernel T
        T.addPackagePaths()
        PNC = {}
        local Providers = require "PNC/ConvoEngine/Interaction/Providers"
        T.truthy(Providers.RegisterEvidenceAdapter({ id = "aaa.mutating_filter", sourceTier = "SESSION",
            Query = function(_, query) query.actorID = "intruder"; return {} end }))
        local terms = {}
        for index = 1, 100 do terms[index] = "term:" .. tostring(index) .. string.rep("x", 180) end
        local accepted = 0
        for adapterIndex = 1, 32 do
            local id = "fixture.bounds." .. tostring(adapterIndex)
            local ok, reason = Providers.RegisterEvidenceAdapter({ id = id, sourceTier = "SESSION",
                Query = function(_, query)
                    T.equal(query.actorID, "a", "one callback cannot mutate another callback's filter")
                    local rows = {}
                    for index = 1, 40 do rows[index] = { sourceRef = id .. ":" .. tostring(index),
                        actorID = "a", targetID = "b", eventType = string.rep("e", 200),
                        relations = { opens = terms }, classes = terms, tags = terms,
                        retentionSalience = 999, confidence = math.huge, effectiveStrength = -1,
                        ageHours = -5, arbitrary = { "not copied" }, rawText = "not copied" } end
                    return rows
                end })
            if ok then accepted = accepted + 1 else T.equal(reason, "evidence_adapter_limit", "adapter limit is explicit") end
        end
        T.truthy(accepted > 0 and accepted < 16, "first-party and addon providers share one hard bound")
        local result = Providers.QueryEvidence({}, { actorID = "a", targetID = "b" })
        T.equal(#result.rows, 16, "result rows are bounded regardless of callback output")
        T.equal(#result.providers, 16, "provider diagnostics are bounded")
        for _, row in ipairs(result.rows) do
            T.equal(#row.eventType, 128, "identifiers bounded")
            T.equal(#row.relations.opens, 8, "relation terms bounded")
            T.equal(#row.classes, 8, "classes bounded")
            T.equal(#row.tags, 8, "tags bounded")
            T.equal(row.retentionSalience, 255, "salience clamps independently")
            T.falsy(row.confidence, "non-finite confidence excluded")
            T.equal(row.effectiveStrength, 0, "strength clamps independently")
            T.equal(row.ageHours, 0, "recency clamps independently")
            T.falsy(row.arbitrary, "arbitrary payload excluded")
            T.falsy(row.rawText, "transcript text excluded")
        end
    end)

    T.test("semantic_evidence_provider", function()
        -- uses shared kernel T
        T.addPackagePaths()
        PNC = {}
        local Providers = require "PNC/ConvoEngine/Interaction/Providers"
        local Context = require "PNC/ConvoEngine/Interaction/Context"
        for _, tier in ipairs({ "SESSION", "TODAY", "DURABLE" }) do
            local sourceTier = tier
            T.truthy(Providers.RegisterEvidenceAdapter({ id = "fixture." .. tier,
                sourceTier = tier, Query = function(_, query)
                    T.equal(query.limit, 16, "adapter receives a bounded query")
                    return {{ sourceRef = sourceTier .. ":1", actorID = "player:a",
                        targetID = "npc:b", classes = { "test" },
                        relations = { opens = { "fixture_relation" } },
                        retentionSalience = 240, confidence = 0.7, effectiveStrength = 0.4,
                        ageHours = 12, rawText = "must not escape", arbitrary = {} }}
                end }))
        end
        local projection = Providers.ProjectDialogue({ evidenceQuery = {
            relation = "fixture_relation", targetID = "npc:b" } })
        T.equal(#projection.evidence.rows, 3, "all lifetimes share one schema")
        for index, tier in ipairs({ "SESSION", "TODAY", "DURABLE" }) do
            local row = projection.evidence.rows[index]
            T.equal(row.sourceTier, tier, "deterministic tier order")
            T.equal(row.retentionSalience, 240, "retention is separate")
            T.equal(row.confidence, 0.7, "confidence is separate")
            T.equal(row.effectiveStrength, 0.4, "strength is separate")
            T.equal(row.ageHours, 12, "recency is separate")
            T.falsy(row.rawText, "no transcript copied")
            T.falsy(row.arbitrary, "no arbitrary domain tables copied")
        end
        T.equal(#Providers.QueryEvidence({}, { targetID = "npc:other" }).rows, 0,
            "different target excluded")
        T.equal(#Providers.QueryEvidence({}, { relation = "other" }).rows, 0,
            "different relation excluded")
        T.equal(#Providers.QueryEvidence({}, { limit = 1 }).rows, 1, "result limit")
        T.equal(#Context.Project({}, nil, { interactionProjection = projection }).evidence.rows,
            3, "InteractionContext carries evidence")
        T.truthy(Providers.RegisterEvidenceAdapter({ id = "fixture.failure", sourceTier = "DURABLE",
            Query = function() error("external adapter unavailable") end }))
        T.equal(#Providers.QueryEvidence({}, {}).rows, 3, "failed provider contributes nothing")
        T.falsy(Providers.NormalizeEvidence({ sourceRef = "bad", sourceTier = "OTHER" }),
            "invalid lifetime rejected")
    end)

    T.test("semantic_evidence_relations", function()
        -- uses shared kernel T
        T.addPackagePaths()
        PNC = {}
        local Resolver = require "PNC/Semantics/PNC_SemanticPragmaticResolver"
        local Providers = require "PNC/ConvoEngine/Interaction/Providers"
        local Relations = require "PNC/ConvoEngine/Interaction/Relations"
        local function stimulus(act)
            return { source = { actorID = "player:a" }, targets = { "npc:b" },
                semantic = { speechAct = act, intent = act } }
        end
        local function evidence(relation, kind, sequence, actor, target)
            return Providers.NormalizeEvidence({ sourceRef = "fixture:" .. tostring(sequence),
                actorID = actor or "player:a", targetID = target or "npc:b",
                sourceTier = "SESSION", relations = { [kind or "opens"] = { relation } },
                sequence = sequence or 1, ageHours = 0, confidence = 0.9,
                effectiveStrength = 1, retentionSalience = 200 }, "fixture")
        end
        T.equal(Resolver.ResolveEvidence(stimulus("APOLOGIZE"), {rows={}}).status, "unresolved",
            "no grievance does not ground repair")
        for act, relation in pairs({ APOLOGIZE = "repair", THANK = "gratitude", ACCEPT = "response" }) do
            local reverse = Relations.Direction(relation) == "reverse"
            local result = Resolver.ResolveEvidence(stimulus(act), { rows = {
                evidence(relation, "opens", 1, reverse and "npc:b" or nil, reverse and "player:a" or nil) } })
            T.equal(result.status, "grounded", "shared relation algorithm grounds " .. act)
            T.equal(result.selected.relation, relation, "registered relation selected")
            T.equal(result.selected.retentionSalience, 200, "retention signal exposed separately")
            T.equal(result.selected.confidence, 0.9, "confidence signal exposed separately")
            T.truthy(result.selected.contextualRelevance > 0, "derived score exposed")
        end
        T.equal(Resolver.ResolveEvidence(stimulus("ACCEPT"), { rows = {
            evidence("response", "opens", 1, "npc:b", "player:a") } }).status,
            "grounded", "reply can address an offer in the reverse direction")
        T.equal(Resolver.ResolveEvidence(stimulus("APOLOGIZE"), { rows = {
            evidence("repair", "opens", 1, "player:other", "npc:b") } }).status,
            "unresolved", "another actor's grievance excluded")
        local rows = { evidence("repair", "opens", 1), evidence("repair", "addresses", 2) }
        T.equal(Resolver.ResolveEvidence(stimulus("APOLOGIZE"), { rows = rows }).reason,
            "relation_already_addressed", "repair does not reopen old evidence")
        rows[#rows+1] = evidence("repair", "opens", 3)
        T.equal(Resolver.ResolveEvidence(stimulus("APOLOGIZE"), { rows = rows }).status,
            "grounded", "new evidence can reopen repair")
        local weak = evidence("repair", "opens", 1)
        weak.effectiveStrength = 0
        T.falsy(Resolver.ResolveEvidence(stimulus("APOLOGIZE"), { rows = { weak } }).admitted,
            "expired evidence cannot ground an act")
        T.truthy(Relations.RegisterAct("FIXTURE_MULTI", { relations = { addresses = { "r1", "r2" } } }))
        T.equal(Resolver.ResolveEvidence(stimulus("FIXTURE_MULTI"), { rows = {
            evidence("r1", "opens", 1), evidence("r2", "opens", 1) } }).status,
            "ambiguous", "competing relation interpretations remain explicit")
    end)

    T.test("semantic_evidence_remote", function()
        -- uses shared kernel T
        T.addPackagePaths()
        PNC = { Conversation = { Memory = { Events = {
            CurrentWorldDay = function() return 10 end,
        } } } }
        local Providers = require "PNC/ConvoEngine/Interaction/Providers"
        local snapshot = { observedWorldDay = 10, observedWorldAgeHours = 48, rows = {} }
        for _, tier in ipairs({ "TODAY", "DURABLE" }) do
            snapshot.rows[#snapshot.rows+1] = { sourceRef = tier .. ":fact", providerID = "owning.domain",
                sourceTier = tier, actorID = "a", targetID = "b", relations = { opens = { "repair" } },
                confidence = 0.9, retentionSalience = 150 }
        end
        local context = { npcID = "b", relationship = { semanticEvidence = snapshot },
            worldContext = { worldAgeHours = 48.5 } }
        local result = Providers.QueryEvidence(context, { actorID = "a", targetID = "b" })
        T.equal(#result.rows, 2, "MP clients consume bounded server tier projections")
        T.equal(result.rows[1].ageHours, 0.5, "remote age advances ephemerally")
        T.equal(#Providers.QueryEvidence(context, { actorID = "other" }).rows, 0, "other actor excluded")
        snapshot.observedWorldDay = 9
        T.equal(#Providers.QueryEvidence(context, {}).rows, 1, "previous-day TODAY snapshot excluded")
        context.worldContext.worldAgeHours = 50
        T.equal(#Providers.QueryEvidence(context, {}).rows, 0, "stale projections fail closed")
    end)

    T.test("semantic_fact", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PsychopatzCore = {}
        PNC = {}

        local Semantic = T.load(
            "PsychopatzCore",
            "common",
            "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic.lua"
        )
        T.load("PsychopatzCore", "common", "PsychopatzCore/ConvoEngine/DialogueState.lua")
        T.load("PsychopatzCore", "common", "PsychopatzCore/ConvoEngine/DialogueRouter.lua")
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Semantics/PNC_SemanticCatalog.lua"
        )
        local Facts = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Dialogue/Facts.lua"
        )
        T.load(
            "ProjectHoomans",
            "client",
            "PNC/ConvoEngine/Dialogue/FactSources.lua"
        )
        local Policy = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Dialogue/Policy.lua"
        )
        local EntityResolver = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Semantics/PNC_SemanticEntityResolver.lua"
        )
        local ReferenceResolver = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Dialogue/ReferenceResolver.lua"
        )

        PNC.Network = {
            ClientState = {
                snapshots = {
                    john = {
                        id = "john",
                        displayName = "John",
                        presenceState = "live",
                        x = 108,
                        y = 106,
                        z = 0,
                    },
                },
            },
        }

        local index = EntityResolver.BuildIndex({
            {
                id = "john",
                entityType = "npc",
                name = "John",
                aliases = { "John" },
            },
            {
                id = "sarah",
                entityType = "npc",
                name = "Sarah",
                aliases = { "Sarah" },
            },
        })

        local function resolve(ir, state, context, options)
            local output = ReferenceResolver.Resolve(ir, state, context, options)
            return Facts.Annotate(output, state, context, options)
        end

        local router = PsychopatzCore.ConvoEngine.DialogueRouter.New({
            stateSpec = { maxEvents = 4 },
            parser = Semantic.Parser.Parse,
            contextResolver = resolve,
            policy = Policy,
            context = {
                llmEnabled = false,
                semanticEntityIndex = index,
                worldContext = {
                    environment = { position = { x = 100, y = 100, z = 0 } },
                },
            },
        })

        local strictLocation = router:Preview("Where is John?")
        T.equal(strictLocation.ir.extensions.facts.LOCATION.status, "unknown",
            "player roster visibility does not become NPC knowledge by default")
        T.equal(strictLocation.decision.response.fallback,
            "I don't know where John is.",
            "unknown NPC location receives an honest local response")

        local ambientRouter = PsychopatzCore.ConvoEngine.DialogueRouter.New({
            stateSpec = { maxEvents = 4 },
            parser = Semantic.Parser.Parse,
            contextResolver = resolve,
            policy = Policy,
            context = {
                llmEnabled = false,
                allowAmbientRosterFacts = true,
                semanticEntityIndex = index,
                worldContext = {
                    environment = { position = { x = 100, y = 100, z = 0 } },
                },
            },
        })

        local location = ambientRouter:Preview("Where is John?")
        T.equal(location.ir.extensions.facts.LOCATION.status, "known",
            "known roster position becomes a semantic fact")
        T.equal(location.ir.extensions.facts.LOCATION.provider,
            "client_roster_projection",
            "location fact records its read-only provider")
        T.equal(location.ir.extensions.facts.LOCATION.location.distanceBand,
            "nearby",
            "location fact is reduced to a presentation-safe distance band")
        T.equal(location.decision.route, "deterministic",
            "known fact stays on the local route")
        T.equal(location.decision.response.fallback, "John is nearby.",
            "local response renders the known location fact")
        T.equal(router:Snapshot().sequence, 0,
            "fact preview does not mutate dialogue state")

        local missing = router:Preview("Where is Sarah?")
        T.equal(missing.ir.extensions.facts.LOCATION.status, "unknown",
            "missing roster position remains unknown")
        T.equal(missing.decision.response.fallback, "I don't know where Sarah is.",
            "unknown location receives an honest deterministic response")
        T.equal(missing.decision.route, "deterministic",
            "a recognized question does not wait on the LLM for missing facts")

        local seenRouter = PsychopatzCore.ConvoEngine.DialogueRouter.New({
            stateSpec = { maxEvents = 4 },
            parser = Semantic.Parser.Parse,
            contextResolver = resolve,
            policy = Policy,
            context = {
                llmEnabled = false,
                semanticEntityIndex = index,
                semanticFactValues = {
                    SEEN = {
                        status = "known",
                        value = true,
                        targetID = "sarah",
                    },
                },
            },
        })
        local seen = seenRouter:Preview("Did you see Sarah?")
        T.equal(seen.ir.extensions.facts.SEEN.status, "known",
            "NPC cognition can provide a compact seen fact")
        T.equal(seen.ir.extensions.facts.SEEN.value, true,
            "fact provider preserves a boolean semantic value")
        T.equal(seen.decision.response.fallback, "Yes, I saw Sarah.",
            "seen fact uses the deterministic response layer")

        T.truthy(Facts.GetProvider("context_projection"),
            "future cognition providers have a registered extension seam")
    end)
end)

return T.finish("semantics_convo_engine.semantics_convo_engine_echo")
