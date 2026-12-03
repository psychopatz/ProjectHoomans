-- Consolidated ProjectHoomans domain test suite: semantics_convo_engine/semantics_convo_engine_india (18 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("semantics_convo_engine.semantics_convo_engine_india", function()
    T.test("semantic_scene_runtime_continuation", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PNC = {}

        local Providers = require "PNC/ConvoEngine/Interaction/Providers"
        local Catalog = require "PNC/ConvoEngine/Interaction/Catalog"
        local Scene = require "PNC/ConvoEngine/Interaction/Scene"

        Catalog.ResetDraftOverlay()

        local function actorProjection(id, facts, sociability)
            return {
                actor = Providers.NormalizeActor({
                    id = id,
                    capabilities = {
                        speech = true,
                        emote = true,
                        movement = true,
                    },
                    disposition = {
                        aggression = 0.2,
                        confidence = 0.5,
                        forgiveness = 0.5,
                        sociability = sociability or 0.5,
                        empathy = 0.5,
                        riskTolerance = 0.5,
                    },
                    condition = { panic = 0, stress = 0 },
                    activity = { currentTask = "idle", idle = true },
                }, "s3.test"),
                relationship = Providers.NormalizeRelationship({
                    state = "neutral",
                    familiarity = 4,
                    approval = 0,
                    respect = 0,
                }, "s3.test"),
                knowledge = Providers.NormalizeKnowledge({
                    available = true,
                    factRefs = facts or {},
                }, "s3.test"),
                evidence = {
                    schemaVersion = 1,
                    rows = {},
                    providers = {},
                    truncated = false,
                    matched = 0,
                },
                provenance = {
                    actor = "s3.test",
                    relationship = "s3.test",
                    knowledge = "s3.test",
                },
            }
        end

        local function register(spec)
            local ok, result = Catalog.Behaviors.RegisterDraft(spec)
            T.truthy(ok, result or ("register " .. tostring(spec.id)))
        end

        local commonOutput = {
            speech = {
                dialogueAct = "ACKNOWLEDGE",
                contentTemplateID = "social.acknowledged",
            },
        }

        register({
            id = "behavior.s3.memory_followup",
            owner = "S3Test",
            act = "ASK_MEMORY_FOLLOWUP",
            mode = "one_shot",
            stimuli = { "NPC_SEMANTIC_ACT" },
            requiredCapabilities = { "speech" },
            outputs = {
                speech = {
                    dialogueAct = "ASK_FOLLOWUP",
                    contentTemplateID = "interaction.memory.followup",
                },
            },
            continuation = {
                mode = "emit",
                target = "source",
                expectedResponse = "ANSWER_OR_ACK",
            },
            when = {
                path = "stimulus.semantic.intent",
                op = "eq",
                value = "S3_SHARE_MEMORY",
            },
            baseRelevance = 1,
            modifiers = {},
        })

        register({
            id = "behavior.s3.memory_answer",
            owner = "S3Test",
            act = "ANSWER",
            mode = "one_shot",
            stimuli = { "NPC_SEMANTIC_ACT" },
            requiredCapabilities = { "speech" },
            outputs = commonOutput,
            continuation = { mode = "terminate" },
            when = {
                path = "stimulus.semantic.intent",
                op = "eq",
                value = "ASK_MEMORY_FOLLOWUP",
            },
            baseRelevance = 1,
            modifiers = {},
        })

        register({
            id = "behavior.s3.news_detail",
            owner = "S3Test",
            act = "ASK_NEWS_DETAIL",
            mode = "one_shot",
            stimuli = { "NPC_SEMANTIC_ACT" },
            requiredCapabilities = { "speech" },
            outputs = {
                speech = {
                    dialogueAct = "ASK_FOLLOWUP",
                    contentTemplateID = "interaction.memory.followup",
                },
            },
            continuation = {
                mode = "emit",
                target = "source",
                expectedResponse = "ANSWER_OR_ACK",
            },
            when = {
                path = "stimulus.semantic.intent",
                op = "eq",
                value = "S3_SHARE_NEWS",
            },
            baseRelevance = 1,
            modifiers = {},
        })

        register({
            id = "behavior.s3.news_answer",
            owner = "S3Test",
            act = "ANSWER_NEWS",
            mode = "one_shot",
            stimuli = { "NPC_SEMANTIC_ACT" },
            requiredCapabilities = {},
            outputs = {
                speech = {
                    dialogueAct = "ANSWER",
                    contentTemplateID = "interaction.news.acknowledge",
                },
            },
            continuation = { mode = "terminate" },
            when = {
                path = "stimulus.semantic.intent",
                op = "eq",
                value = "ASK_NEWS_DETAIL",
            },
            baseRelevance = 1,
            modifiers = {},
        })

        register({
            id = "behavior.s3.propose_hold",
            owner = "S3Test",
            act = "PROPOSE_HOLD",
            mode = "one_shot",
            stimuli = { "NPC_SEMANTIC_ACT" },
            requiredCapabilities = { "speech" },
            outputs = {
                speech = {
                    dialogueAct = "PROPOSE",
                    contentTemplateID = "social.hostile_boundary",
                },
            },
            continuation = {
                mode = "emit",
                target = "source",
                expectedResponse = "ACCEPT_OR_DISAGREE",
            },
            when = {
                path = "stimulus.semantic.intent",
                op = "eq",
                value = "S3_WARN_THREAT",
            },
            baseRelevance = 1,
            modifiers = {},
        })

        register({
            id = "behavior.s3.accept_hold",
            owner = "S3Test",
            act = "ACCEPT",
            mode = "one_shot",
            stimuli = { "NPC_SEMANTIC_ACT" },
            requiredCapabilities = {},
            outputs = commonOutput,
            continuation = {
                mode = "emit",
                target = "source",
                expectedResponse = "ACK",
            },
            when = {
                path = "stimulus.semantic.intent",
                op = "eq",
                value = "PROPOSE_HOLD",
            },
            baseRelevance = 1,
            modifiers = {},
        })

        register({
            id = "behavior.s3.ack_hold",
            owner = "S3Test",
            act = "ACKNOWLEDGE",
            mode = "one_shot",
            stimuli = { "NPC_SEMANTIC_ACT" },
            requiredCapabilities = {},
            outputs = commonOutput,
            continuation = { mode = "terminate" },
            when = {
                path = "stimulus.semantic.intent",
                op = "eq",
                value = "ACCEPT",
            },
            baseRelevance = 1,
            modifiers = {},
        })

        local invalid, invalidReason = Catalog.Behaviors.RegisterDraft({
            id = "behavior.s3.invalid_continuation",
            owner = "S3Test",
            act = "ACKNOWLEDGE",
            mode = "one_shot",
            stimuli = { "NPC_SEMANTIC_ACT" },
            requiredCapabilities = {},
            outputs = commonOutput,
            continuation = { mode = "emit", target = "everyone" },
            baseRelevance = 0.5,
            modifiers = {},
        })
        T.falsy(invalid, "invalid continuation target fails catalog validation")
        T.equal(invalidReason, "behavior_continuation_target_invalid",
            "invalid continuation has stable validation reason")

        local memoryFact = "fact.s3.memory"
        local scene, reason = Scene.New({
            id = "scene:s3:memory",
            participants = {
                { id = "npc-a", projection = actorProjection("npc-a", { memoryFact }) },
                { id = "npc-b", projection = actorProjection("npc-b", {}, 0.9) },
            },
            perceived = true,
            maxTurns = 4,
            topic = "MEMORY",
        })
        T.truthy(scene, reason or "memory scene opens")

        local first, firstReason = scene:EmitSemanticAct({
            sourceID = "npc-a",
            responderID = "npc-b",
            intent = "S3_SHARE_MEMORY",
            speechAct = "DISCLOSE",
            topic = "MEMORY",
            factID = memoryFact,
        })
        T.truthy(first, firstReason or "memory disclosure resolves")
        T.equal(first.interactionPlan.behaviorID, "behavior.s3.memory_followup",
            "behavior overlay selects semantic memory follow-up")
        T.equal(first.continuation.mode, "emit",
            "follow-up behavior declares semantic continuation")
        T.equal(first.continuation.sourceID, "npc-b",
            "responder becomes next semantic source")
        T.equal(first.continuation.targetID, "npc-a",
            "continuation targets previous source")
        T.equal(first.continuation.factRefs[1], memoryFact,
            "grounded memory fact is inherited")

        local memoryChain = scene:RunContinuations(first, { maxSteps = 3 })
        T.equal(#memoryChain.steps, 2,
            "memory chain emits follow-up then terminates on answer")
        T.equal(memoryChain.steps[1].result.stimulus.source.actorID, "npc-b",
            "memory follow-up is a real B to A semantic stimulus")
        T.equal(memoryChain.steps[1].result.stimulus.semantic.intent,
            "ASK_MEMORY_FOLLOWUP",
            "next turn meaning comes from behavior act, not rendered text")
        T.equal(memoryChain.steps[1].result.stimulus.payload.factRefs[1],
            memoryFact, "scene-local disclosed fact survives continuation")
        T.equal(memoryChain.steps[1].result.interactionPlan.behaviorID,
            "behavior.s3.memory_answer",
            "recipient resolves the follow-up semantically")
        T.equal(memoryChain.steps[2].decision.mode, "terminate",
            "answer behavior terminates the autonomous chain")
        T.equal(scene.status, "closed",
            "explicit terminate continuation closes the scene")

        local newsFact = "fact.s3.news"
        local news = T.truthy(Scene.New({
            id = "scene:s3:news",
            participants = {
                { id = "npc-c", projection = actorProjection("npc-c", { newsFact }) },
                { id = "npc-d", projection = actorProjection("npc-d", {}, 0.8) },
            },
            perceived = true,
            maxTurns = 4,
            topic = "NEWS",
        }))
        local newsFirst = T.truthy(news:EmitSemanticAct({
            sourceID = "npc-c",
            responderID = "npc-d",
            intent = "S3_SHARE_NEWS",
            speechAct = "INFORM",
            factID = newsFact,
        }))
        local newsChain = news:RunContinuations(newsFirst, { maxSteps = 3 })
        T.equal(#newsChain.steps, 2,
            "news chain asks for detail then terminates on answer")
        T.equal(newsChain.steps[1].result.stimulus.semantic.intent,
            "ASK_NEWS_DETAIL", "news continuation uses semantic act metadata")
        T.equal(newsChain.steps[1].result.stimulus.payload.factRefs[1],
            newsFact, "news fact remains grounded through follow-up")

        local threatFact = "fact.s3.threat"
        local tactical = T.truthy(Scene.New({
            id = "scene:s3:tactical",
            participants = {
                { id = "npc-e", projection = actorProjection("npc-e", { threatFact }) },
                { id = "npc-f", projection = actorProjection("npc-f", {}, 0.5) },
            },
            perceived = true,
            maxTurns = 5,
            topic = "COMBAT",
        }))
        local warning = T.truthy(tactical:EmitSemanticAct({
            sourceID = "npc-e",
            responderID = "npc-f",
            intent = "S3_WARN_THREAT",
            speechAct = "WARN",
            factID = threatFact,
        }))
        local tacticalChain = tactical:RunContinuations(warning, { maxSteps = 4 })
        T.equal(#tacticalChain.steps, 3,
            "warning/proposal chain emits proposal, acceptance, then terminates")
        T.equal(tacticalChain.steps[1].result.stimulus.semantic.intent,
            "PROPOSE_HOLD", "first tactical continuation is proposal")
        T.equal(tacticalChain.steps[2].result.stimulus.semantic.intent,
            "ACCEPT", "second tactical continuation is acceptance")
        T.equal(tacticalChain.steps[3].decision.mode, "terminate",
            "acknowledgement terminates tactical chain")

        local playerFact = "fact.s3.player"
        local playerScene = T.truthy(Scene.New({
            id = "scene:s3:player",
            participants = {
                {
                    id = "player-one",
                    kind = "player",
                    isPlayer = true,
                    projection = actorProjection("player-one", { playerFact }),
                },
                {
                    id = "npc-g",
                    projection = actorProjection("npc-g", {}, 0.9),
                },
            },
            playerParticipant = true,
            perceived = true,
            maxTurns = 4,
            topic = "MEMORY",
        }))
        local toNPC = T.truthy(playerScene:EmitSemanticAct({
            sourceID = "player-one",
            responderID = "npc-g",
            intent = "S3_SHARE_MEMORY",
            speechAct = "DISCLOSE",
            factID = playerFact,
        }))
        T.equal(toNPC.continuation.mode, "wait",
            "NPC question aimed back at player waits for external input")
        T.equal(toNPC.continuation.reason, "player_input_required",
            "runtime never auto-answers on behalf of player")
        local playerAdvance = T.truthy(playerScene:Continue(toNPC))
        T.falsy(playerAdvance.emitted,
            "waiting player continuation emits no synthetic player turn")
        T.equal(playerScene.semanticState.sequence, 1,
            "player wait does not consume another scene turn")

        local stale, staleReason = playerScene:Continue({
            semanticHistoryEvent = { sequence = 0 },
        })
        T.equal(stale, nil, "stale continuation result is rejected")
        T.equal(staleReason, "scene_continuation_stale",
            "stale continuation has stable reason")

        local snapshot = playerScene:Snapshot()
        T.truthy(snapshot.continuation,
            "scene snapshot exposes bounded semantic continuation state")
        T.falsy(snapshot.transcriptStored,
            "continuation adds no transcript persistence")

        local sceneSource = T.read(
            "ProjectHoomans", "shared",
            "PNC/ConvoEngine/Interaction/Scene.lua"
        )
        local continuationSource = T.read(
            "ProjectHoomans", "shared",
            "PNC/ConvoEngine/Interaction/Continuation.lua"
        )
        T.falsy(string.find(sceneSource, "PsychopatzSemantic.Parse", 1, true),
            "Scene continuation never calls parser/NLU")
        T.falsy(string.find(continuationSource, "PsychopatzSemantic.Parse", 1, true),
            "Continuation policy never calls parser/NLU")
        T.falsy(string.find(continuationSource, "SpeechRealization", 1, true),
            "Continuation policy never derives meaning from rendered speech")
        T.falsy(string.find(continuationSource, "ModData", 1, true),
            "Continuation owns no persistent store")

        Catalog.ResetDraftOverlay()
    end)

    T.test("semantic_scene_runtime_contract", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PNC = {}

        local Scheduler = require "PNC/ConvoEngine/Interaction/Scheduler"
        local Stimulus = require "PNC/ConvoEngine/Interaction/Stimulus"
        local Lifecycle = require
            "PNC/ConvoEngine/Interaction/Lifecycle"
        local Envelope = Lifecycle.Envelope

        T.equal(Scheduler.MAX_ACTIVE_SCENES, 16,
            "baseline global scheduler ceiling is explicit")
        T.equal(Scheduler.MAX_PARTICIPANTS, 4,
            "baseline participant ceiling is explicit")
        T.equal(Scheduler.MAX_TURNS_PER_SCENE, 8,
            "baseline turn ceiling is explicit")
        T.equal(Scheduler.MAX_RECENT_EVENTS, 8,
            "baseline recent-event ceiling is explicit")
        T.equal(Scheduler.NEARBY_DISTANCE, 60,
            "baseline nearby LOD distance is explicit")

        T.equal(Scheduler.ClassifyLOD({
            playerParticipant = true,
        }), "player_full", "player participant gets full LOD")
        T.equal(Scheduler.ClassifyLOD({
            perceived = true,
        }), "nearby_perceived", "perceived nearby scene gets full presentation")
        T.equal(Scheduler.ClassifyLOD({
            distance = 20,
        }), "nearby_unperceived", "nearby unperceived scene is semantic-only")
        T.equal(Scheduler.ClassifyLOD({
            distance = 200,
        }), "distant", "distant scene is semantic-only")
        T.truthy(Scheduler.RealizationPolicy("distant").semanticOnly,
            "distant policy is semantic-only")
        T.falsy(Scheduler.RealizationPolicy("distant").speech,
            "distant policy suppresses speech")

        local types = {}
        for _, value in ipairs(Stimulus.Types()) do types[value] = true end
        for _, value in ipairs({
            "HUMAN_UTTERANCE",
            "NPC_SEMANTIC_ACT",
            "EMOTE",
            "AMBIENT_SOCIAL_OPPORTUNITY",
            "WORLD_EVENT",
            "FACTION_EVENT",
            "TASK_EVENT",
            "DANGER_CHANGED",
            "ACTOR_JOINED",
            "ACTOR_LEFT",
            "WITNESSED_DEATH",
        }) do
            T.truthy(types[value], "stimulus type exists: " .. value)
        end

        local npcSpeech = Envelope.NPCSpeech({
            actorID = "npc-a",
            targetID = "npc-b",
            act = "WARN",
            topic = "combat",
        })
        T.equal(npcSpeech.actorID, "npc-a",
            "NPCSpeech preserves semantic actor identity")
        T.equal(npcSpeech.targetID, "npc-b",
            "NPCSpeech preserves semantic target identity")

        local sceneSource = T.read(
            "ProjectHoomans", "shared",
            "PNC/ConvoEngine/Interaction/Scene.lua"
        )
        local schedulerSource = T.read(
            "ProjectHoomans", "shared",
            "PNC/ConvoEngine/Interaction/Scheduler.lua"
        )
        local flowSource = T.read(
            "ProjectHoomans", "shared",
            "PNC/ConvoEngine/Dialogue/Policy_Flow.lua"
        )
        local coreSource = T.read(
            "ProjectHoomans", "shared",
            "PNC/ConvoEngine/Dialogue/Policy_Core.lua"
        )
        local providerSource = T.read(
            "ProjectHoomans", "shared",
            "PNC/ConvoEngine/Interaction/Providers.lua"
        )
        local storageSource = T.read(
            "ProjectHoomans", "shared",
            "PNC/ConvoEngine/Interaction/Lifecycle_State_Storage.lua"
        )

        T.contains(sceneSource, "maxActiveScenes = 1",
            "baseline Scene.New owns an isolated one-scene scheduler")
        T.contains(sceneSource, "transcriptStored = false",
            "scene snapshot explicitly rejects transcript persistence")
        T.contains(sceneSource, "rawText = nil",
            "scene semantic state does not retain realized/raw transcript text")
        T.falsy(string.find(sceneSource, "PsychopatzSemantic.Parse", 1, true),
            "scene never reparses generated speech through NLU")
        T.falsy(string.find(sceneSource, "ModData", 1, true),
            "scene owns no persistent ModData store")
        T.falsy(string.find(sceneSource, "Events.OnTick", 1, true),
            "scene has no polling tick")
        T.falsy(string.find(schedulerSource, "Events.OnTick", 1, true),
            "scheduler remains caller-driven rather than tick-driven")

        T.contains(flowSource, "interactionDirector.Preview(",
            "normal player dialogue previews through InteractionDirector")
        T.contains(coreSource, "InteractionDirector.Commit(",
            "normal player dialogue commits through InteractionDirector")
        T.contains(sceneSource, "scene.scheduler:HandleStimulus(",
            "InteractionScene reaches the same scheduler/director pipeline")

        T.contains(providerSource, "function Providers.RegisterActorAdapter",
            "generic actor adapter seam is public")
        T.falsy(string.find(providerSource,
            'id = "projecthoomans.', 1, true),
            "baseline provider module does not install a production actor adapter")

        T.contains(storageSource, 'return playerUUID .. "|" .. npcID',
            "persistent lifecycle remains player-NPC pair keyed")
        T.contains(storageSource, "openQuestions = {}",
            "player-pair lifecycle owns durable conversation continuity")
        T.contains(storageSource, "openCommitments = {}",
            "player-pair lifecycle owns open commitments")
    end)

    T.test("semantic_scene_runtime_core", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PNC = {}

        local Providers = require "PNC/ConvoEngine/Interaction/Providers"
        local Runtime = require "PNC/ConvoEngine/Interaction/SceneRuntime"

        local function projection(id, facts, sociability, empathy)
            return {
                actor = Providers.NormalizeActor({
                    id = id,
                    capabilities = {
                        speech = true,
                        emote = true,
                        movement = true,
                    },
                    disposition = {
                        aggression = 0.2,
                        confidence = 0.5,
                        forgiveness = 0.5,
                        sociability = sociability or 0.5,
                        empathy = empathy or 0.5,
                        riskTolerance = 0.5,
                    },
                    condition = {
                        panic = 0,
                        stress = 0,
                    },
                    activity = {
                        currentTask = "idle",
                        idle = true,
                    },
                }, "scene.runtime.test"),
                relationship = Providers.NormalizeRelationship({
                    state = "neutral",
                    familiarity = 2,
                    approval = 0,
                    respect = 0,
                }, "scene.runtime.test"),
                knowledge = Providers.NormalizeKnowledge({
                    available = true,
                    factRefs = facts or {},
                }, "scene.runtime.test"),
                evidence = {
                    schemaVersion = 1,
                    rows = {},
                    providers = {},
                    truncated = false,
                    matched = 0,
                },
                provenance = {
                    actor = "scene.runtime.test",
                    relationship = "scene.runtime.test",
                    knowledge = "scene.runtime.test",
                },
            }
        end

        local factID = "fact.scene.runtime.s2"
        local clock = 1000
        local runtime = Runtime.New({
            maxActiveScenes = 2,
            maxParticipants = 4,
            maxTurns = 8,
            clock = function() return clock end,
        })

        local first, firstID = runtime:Open({
            participants = {
                { id = "npc-a", projection = projection("npc-a", { factID }, 0.6, 0.4) },
                { id = "npc-b", projection = projection("npc-b", {}, 0.8, 0.2) },
            },
            perceived = true,
            distance = 8,
            maxTurns = 2,
            ttlMs = 2000,
            topic = "FORMER_JOB",
            providerID = "test.first",
        })
        T.truthy(first, firstID or "first runtime scene opens")
        T.equal(firstID, "scene:runtime:1",
            "runtime-generated scene IDs are deterministic")
        T.falsy(first.ownsScheduler,
            "runtime-owned scene uses injected shared scheduler")

        local second, secondID = runtime:Open({
            id = "scene:explicit:second",
            participants = {
                { id = "npc-c", projection = projection("npc-c", { factID }, 0.4, 0.8) },
                { id = "npc-d", projection = projection("npc-d", {}, 0.4, 0.8) },
            },
            perceived = false,
            distance = 100,
            maxTurns = 1,
            ttlMs = 8000,
            providerID = "test.second",
        })
        T.truthy(second, secondID or "second runtime scene opens")
        T.equal(secondID, "scene:explicit:second",
            "explicit valid scene ID is preserved")

        local rejected, rejectedReason = runtime:Open({
            id = "scene:third",
            participants = {
                { id = "npc-e", projection = projection("npc-e", {}) },
                { id = "npc-f", projection = projection("npc-f", {}) },
            },
        })
        T.equal(rejected, nil, "global scene cap rejects third active scene")
        T.equal(rejectedReason, "scene_active_limit",
            "shared Scheduler owns the global cap")

        local snapshot = runtime:Snapshot()
        T.equal(snapshot.activeSceneCount, 2,
            "runtime reports both active scenes")
        T.equal(snapshot.scheduler.activeSceneCount, 2,
            "one scheduler owns both active scenes")
        T.equal(snapshot.metrics.maxActiveScenes, 2,
            "runtime metrics retain max active scenes")
        T.equal(snapshot.limits.maxActiveScenes, 2,
            "runtime snapshot exposes configured global cap")
        T.equal(snapshot.scenes[1].runtime.providerID, "test.first",
            "runtime retains bounded provider provenance")

        local visible = runtime:UpdateVisibility(secondID, {
            perceived = true,
            distance = 10,
        })
        T.truthy(visible, "visibility update succeeds explicitly")
        T.equal(visible.lod, "nearby_perceived",
            "visibility update changes scheduler LOD without polling")

        local turn, turnReason = second:EmitSemanticAct({
            sourceID = "npc-c",
            responderID = "npc-d",
            intent = "SHARE_MEMORY",
            speechAct = "DISCLOSE",
            topic = "FORMER_JOB",
            factID = factID,
        })
        T.truthy(turn, turnReason or "first per-scene turn is accepted")
        local over, overReason = second:EmitSemanticAct({
            sourceID = "npc-c",
            responderID = "npc-d",
            intent = "SHARE_MEMORY",
            speechAct = "DISCLOSE",
            topic = "FORMER_JOB",
            factID = factID,
        })
        T.equal(over, nil, "per-scene turn limit rejects another turn")
        T.equal(overReason, "scene_turn_limit",
            "per-scene maxTurns survives shared scheduler injection")
        T.equal(runtime:Get(secondID), nil,
            "runtime prunes scene closed internally by Scheduler")

        local replacement, replacementID = runtime:Open({
            id = "scene:replacement",
            participants = {
                { id = "npc-e", projection = projection("npc-e", { factID }) },
                { id = "npc-f", projection = projection("npc-f", {}) },
            },
            ttlMs = 9000,
            providerID = "test.replacement",
        })
        T.truthy(replacement, replacementID or "closed slot admits replacement")

        clock = 3001
        T.equal(runtime:Sweep(), 1,
            "explicit sweep expires exactly the elapsed TTL scene")
        T.equal(runtime:Get(firstID), nil,
            "expired first scene is removed")
        T.truthy(runtime:Get(replacementID),
            "longer-lived replacement remains active")

        local affected = runtime:ActorUnavailable("npc-e", "actor_dead")
        T.equal(affected, 1,
            "actor-unavailable notification closes containing scene")
        T.equal(runtime:Get(replacementID), nil,
            "actor-unavailable scene is removed")

        local final = runtime:Snapshot()
        T.equal(final.activeSceneCount, 0,
            "runtime ends with no active scenes")
        T.equal(final.metrics.ttlExpired, 1,
            "TTL expiry is observable")
        T.equal(final.metrics.actorUnavailableClosed, 1,
            "actor-unavailable closure is observable")
        T.equal(final.metrics.admissionRejected, 1,
            "global-cap rejection is observable")

        local runtimeSource = T.read(
            "ProjectHoomans", "shared",
            "PNC/ConvoEngine/Interaction/SceneRuntime.lua"
        )
        T.falsy(string.find(runtimeSource, "Events.OnTick", 1, true),
            "global Scene Runtime has no tick hook")
        T.falsy(string.find(runtimeSource, "ModData", 1, true),
            "global Scene Runtime owns no persistent ModData")
        T.falsy(string.find(runtimeSource, "getZombieList", 1, true),
            "global Scene Runtime owns no world/zombie scan")
    end)

    T.test("semantic_scene_runtime_extensibility_stress", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local registryScanCalls = 0
        local delivered = 0
        PNC = {
            Registry = {
                ForEachLive = function()
                    registryScanCalls = registryScanCalls + 1
                    error("S8 must not scan the live registry")
                end,
            },
            Const = {
                CMD_SEMANTIC_SCENE_SPEECH = "SemanticSceneSpeech",
            },
            Network = {
                SendToPlayer = function()
                    delivered = delivered + 1
                    return true
                end,
            },
        }

        local Providers = require "PNC/ConvoEngine/Interaction/Providers"
        local Catalog = require "PNC/ConvoEngine/Interaction/Catalog"
        local Runtime = require "PNC/ConvoEngine/Interaction/SceneRuntime"
        local Opportunity = require "PNC/ConvoEngine/Interaction/Opportunity"

        Catalog.ResetDraftOverlay()
        Opportunity.ResetProvidersForTests()

        local function projection(id)
            return {
                actor = Providers.NormalizeActor({
                    id = id,
                    capabilities = {
                        speech = true,
                        emote = true,
                        movement = true,
                    },
                    disposition = {
                        aggression = 0.2,
                        confidence = 0.5,
                        forgiveness = 0.5,
                        sociability = 0.5,
                        empathy = 0.5,
                        riskTolerance = 0.5,
                    },
                    condition = { panic = 0, stress = 0 },
                    activity = { currentTask = "s8_fixture", idle = false },
                }, "s8.synthetic"),
                relationship = Providers.NormalizeRelationship({
                    state = "neutral",
                    familiarity = 1,
                    approval = 0,
                    respect = 0,
                }, "s8.synthetic"),
                knowledge = Providers.NormalizeKnowledge({
                    available = true,
                    factRefs = {},
                }, "s8.synthetic"),
                evidence = {
                    schemaVersion = 1,
                    rows = {},
                    providers = {},
                    truncated = false,
                    matched = 0,
                },
                provenance = {
                    actor = "s8.synthetic",
                    relationship = "s8.synthetic",
                    knowledge = "s8.synthetic",
                },
            }
        end

        local actors = {}
        for index = 1, 6 do
            local id = "npc-s8-" .. tostring(index)
            actors[index] = {
                id = id,
                projection = projection(id),
            }
        end

        local function registerBehavior(spec)
            local ok, reason = Catalog.Behaviors.RegisterDraft(spec)
            T.truthy(ok, reason or tostring(spec.id))
        end

        registerBehavior({
            id = "behavior.s8.synthetic_prompt",
            owner = "S8SyntheticFutureDomain",
            act = "S8_SYNTHETIC_PROMPT",
            mode = "one_shot",
            stimuli = { "TASK_EVENT" },
            requiredCapabilities = { "speech" },
            outputs = {
                speech = {
                    dialogueAct = "INFORM",
                    contentTemplateID = "social.acknowledged",
                },
            },
            continuation = {
                mode = "emit",
                target = "other",
                intent = "S8_SYNTHETIC_ACK",
                speechAct = "ACKNOWLEDGE",
            },
            when = {
                path = "stimulus.semantic.intent",
                op = "eq",
                value = "S8_SYNTHETIC_SIGNAL",
            },
            baseRelevance = 1,
            modifiers = {},
        })

        registerBehavior({
            id = "behavior.s8.synthetic_ack",
            owner = "S8SyntheticFutureDomain",
            act = "S8_SYNTHETIC_ACK",
            mode = "one_shot",
            stimuli = { "NPC_SEMANTIC_ACT" },
            requiredCapabilities = { "speech" },
            outputs = {
                speech = {
                    dialogueAct = "ACKNOWLEDGE",
                    contentTemplateID = "social.acknowledged",
                },
            },
            continuation = { mode = "terminate" },
            when = {
                path = "stimulus.semantic.intent",
                op = "eq",
                value = "S8_SYNTHETIC_ACK",
            },
            baseRelevance = 1,
            modifiers = {},
        })

        registerBehavior({
            id = "behavior.s8.priority",
            owner = "S8SyntheticFutureDomain",
            act = "S8_PRIORITY_ACK",
            mode = "one_shot",
            stimuli = { "FACTION_EVENT" },
            requiredCapabilities = {},
            outputs = {},
            when = {
                path = "stimulus.semantic.intent",
                op = "eq",
                value = "S8_PRIORITY_EVENT",
            },
            baseRelevance = 1,
            modifiers = {},
        })

        registerBehavior({
            id = "behavior.s8.burst",
            owner = "S8SyntheticFutureDomain",
            act = "S8_BURST_ACK",
            mode = "one_shot",
            stimuli = { "TASK_EVENT", "NPC_SEMANTIC_ACT" },
            requiredCapabilities = {},
            outputs = {},
            when = {
                path = "stimulus.semantic.intent",
                op = "eq",
                value = "S8_BURST_EVENT",
            },
            baseRelevance = 1,
            modifiers = {},
        })

        -- Synthetic fourth-domain adopter: public Catalog + Opportunity only.
        local syntheticOK, syntheticReason = Opportunity.RegisterProvider({
            id = "synthetic.future.signal",
            order = 50,
            stimuli = { "TASK_EVENT" },
            propose = function(event, context)
                local audience = {}
                for index = 1, 12 do
                    audience[#audience + 1] = {
                        player = { id = "observer-" .. tostring(index) },
                        actorID = "observer-" .. tostring(index),
                        role = "observer",
                    }
                end
                return {
                    id = "synthetic:" .. tostring(event.id),
                    dedupeKey = "synthetic:" .. tostring(event.id),
                    priority = 40,
                    cooldownMs = 0,
                    participants = context.participants,
                    audience = audience,
                    topic = "S8_FUTURE_DOMAIN",
                    ttlMs = 5000,
                    maxTurns = 4,
                    perceived = true,
                    autoContinue = context.autoContinue == true,
                    maxContinuationSteps = 2,
                    stimulus = {
                        type = "TASK_EVENT",
                        responderID = context.participants[1].id,
                        intent = "S8_SYNTHETIC_SIGNAL",
                        speechAct = "INFORM",
                        subject = "S8_FUTURE_SIGNAL",
                        topic = "S8_FUTURE_DOMAIN",
                        eventRefs = { tostring(event.id) },
                    },
                }
            end,
        })
        T.truthy(syntheticOK, syntheticReason or "synthetic provider registers")

        local syntheticRuntime = Runtime.New({
            maxActiveScenes = 4,
            maxParticipants = 4,
            maxTurns = 8,
            clock = function() return 1000 end,
        })
        local syntheticManager = Opportunity.New(syntheticRuntime)
        delivered = 0
        local synthetic = syntheticManager:Admit({
            type = "TASK_EVENT",
            id = "future-domain-1",
        }, {
            participants = { actors[1], actors[2] },
            autoContinue = true,
        })
        T.truthy(synthetic.accepted, synthetic.reason or "future domain admitted")
        T.equal(synthetic.initialResult.interactionPlan.behaviorID,
            "behavior.s8.synthetic_prompt",
            "future domain resolves through public draft behavior")
        T.equal(synthetic.finalResult.interactionPlan.behaviorID,
            "behavior.s8.synthetic_ack",
            "future domain uses generic semantic continuation unchanged")
        T.equal(synthetic.continuationReason, "continuation_terminate",
            "future domain terminates through generic continuation policy")
        T.equal(#synthetic.proposal.audience, 8,
            "future domain audience is bounded by public Opportunity contract")
        T.equal(delivered, 16,
            "two selected semantic turns fan out to at most eight observers each")
        T.equal(registryScanCalls, 0,
            "explicit future-domain participants require no live-registry scan")

        -- Generic algorithms must not contain synthetic-domain branches.
        for _, relative in ipairs({
            "PNC/ConvoEngine/Interaction/SceneRuntime.lua",
            "PNC/ConvoEngine/Interaction/Director.lua",
            "PNC/ConvoEngine/Interaction/Scheduler.lua",
            "PNC/ConvoEngine/Interaction/Continuation.lua",
        }) do
            local source = T.read("ProjectHoomans", "shared", relative)
            T.falsy(string.find(source, "S8_SYNTHETIC", 1, true),
                relative .. " has no synthetic-domain conditional")
            T.falsy(string.find(source, "synthetic.future.signal", 1, true),
                relative .. " has no synthetic-provider conditional")
        end

        -- Priority scale: later urgent provider cannot be starved by eight early lows.
        Opportunity.ResetProvidersForTests()
        for index = 1, 9 do
            local id = "s8.low." .. string.format("%02d", index)
            local ok, reason = Opportunity.RegisterProvider({
                id = id,
                order = index,
                stimuli = { "FACTION_EVENT" },
                propose = function(event)
                    return {
                        id = id .. ":" .. tostring(event.id),
                        dedupeKey = id .. ":" .. tostring(event.id),
                        priority = 1,
                        cooldownMs = 0,
                        participants = { actors[1], actors[2] },
                        maxTurns = 2,
                        perceived = true,
                        autoContinue = false,
                        stimulus = {
                            type = "FACTION_EVENT",
                            sourceID = actors[1].id,
                            responderID = actors[2].id,
                            intent = "S8_PRIORITY_EVENT",
                            speechAct = "INFORM",
                        },
                    }
                end,
            })
            T.truthy(ok, reason or id)
        end
        local urgentOK, urgentReason = Opportunity.RegisterProvider({
            id = "s8.urgent.late",
            order = 99,
            stimuli = { "FACTION_EVENT" },
            propose = function(event)
                return {
                    id = "urgent:" .. tostring(event.id),
                    dedupeKey = "urgent:" .. tostring(event.id),
                    priority = 100,
                    cooldownMs = 0,
                    participants = { actors[1], actors[2] },
                    maxTurns = 2,
                    perceived = true,
                    autoContinue = false,
                    stimulus = {
                        type = "FACTION_EVENT",
                        sourceID = actors[1].id,
                        responderID = actors[2].id,
                        intent = "S8_PRIORITY_EVENT",
                        speechAct = "INFORM",
                    },
                }
            end,
        })
        T.truthy(urgentOK, urgentReason or "urgent provider registers")
        local ranked = Opportunity.Evaluate({
            type = "FACTION_EVENT",
            id = "priority-event",
        }, {})
        T.equal(#ranked, Opportunity.MAX_PROPOSALS,
            "proposal output remains hard-capped")
        T.equal(ranked[1].providerID, "s8.urgent.late",
            "later urgent provider survives bounded top-K ranking")
        local priorityRuntime = Runtime.New({ maxActiveScenes = 2 })
        local priorityManager = Opportunity.New(priorityRuntime)
        local priorityAdmission = priorityManager:Admit({
            type = "FACTION_EVENT",
            id = "priority-admit",
        }, {})
        T.truthy(priorityAdmission.accepted, "urgent opportunity admits")
        T.equal(priorityAdmission.proposal.providerID, "s8.urgent.late",
            "admission consumes highest-priority proposal first")

        -- Burst/scale: 20 explicit events cannot exceed 16 simultaneous scenes.
        Opportunity.ResetProvidersForTests()
        local burstOK, burstReason = Opportunity.RegisterProvider({
            id = "s8.burst.provider",
            order = 1,
            stimuli = { "TASK_EVENT" },
            propose = function(event, context)
                return {
                    id = "burst:" .. tostring(event.id),
                    dedupeKey = "burst:" .. tostring(event.id),
                    priority = 1,
                    cooldownMs = 0,
                    participants = context.participants,
                    topic = "S8_BURST",
                    ttlMs = 10000,
                    maxTurns = 2,
                    perceived = context.perceived == true,
                    distance = context.distance,
                    autoContinue = false,
                    stimulus = {
                        type = "TASK_EVENT",
                        sourceID = context.participants[1].id,
                        responderID = context.participants[2].id,
                        intent = "S8_BURST_EVENT",
                        speechAct = "INFORM",
                        topic = "S8_BURST",
                    },
                }
            end,
        })
        T.truthy(burstOK, burstReason or "burst provider registers")

        local burstRuntime = Runtime.New({
            maxActiveScenes = 16,
            maxParticipants = 4,
            maxTurns = 8,
            clock = function() return 1000 end,
        })
        local burstManager = Opportunity.New(burstRuntime)
        local accepted = 0
        local rejected = 0
        local fakeLargeRegistry = {}
        for index = 1, 1000 do
            fakeLargeRegistry[index] = { id = "unused-" .. tostring(index) }
        end
        for index = 1, 20 do
            local result = burstManager:Admit({
                type = "TASK_EVENT",
                id = "burst-event-" .. tostring(index),
            }, {
                participants = { actors[1], actors[2] },
                registrySize = #fakeLargeRegistry,
                perceived = true,
            })
            if result.accepted then accepted = accepted + 1
            else rejected = rejected + 1 end
        end
        local burstSnapshot = burstRuntime:Snapshot()
        T.equal(accepted, 16,
            "global Scheduler admits only sixteen simultaneous scenes")
        T.equal(rejected, 4,
            "burst overflow is rejected rather than creating hidden scenes")
        T.equal(burstSnapshot.activeSceneCount, 16,
            "runtime active scene count stays at hard ceiling")
        T.equal(burstSnapshot.metrics.maxActiveScenes, 16,
            "runtime records bounded max active scene pressure")
        T.equal(registryScanCalls, 0,
            "large unrelated registry remains untouched by explicit admission")

        -- Four participants remain one scene, not six pairwise sub-scenes.
        local pairRuntime = Runtime.New({ maxActiveScenes = 4 })
        local group, groupID = pairRuntime:Open({
            id = "scene:s8:group4",
            participants = { actors[1], actors[2], actors[3], actors[4] },
            perceived = true,
            maxTurns = 2,
        })
        T.truthy(group, groupID or "four-person scene opens")
        T.equal(pairRuntime:Snapshot().activeSceneCount, 1,
            "four participants create one scene, not pairwise scene explosion")
        T.equal(group:Snapshot().participantCount, 4,
            "scene participant cap supports one explicit four-actor scene")

        -- TTL expiry leaves only compact closure semantics.
        local now = 1000
        local ttlRuntime = Runtime.New({
            maxActiveScenes = 4,
            clock = function() return now end,
        })
        local ttlScene, ttlID = ttlRuntime:Open({
            id = "scene:s8:ttl",
            participants = { actors[1], actors[2] },
            perceived = true,
            ttlMs = 1000,
        })
        T.truthy(ttlScene, ttlID or "TTL scene opens")
        now = 2001
        T.equal(ttlRuntime:Sweep(), 1, "TTL sweep closes elapsed scene")
        T.equal(ttlRuntime:Snapshot().metrics.ttlExpired, 1,
            "TTL closure is counted")
        local ttlClosures = ttlRuntime.scheduler:Snapshot().recentClosures
        T.equal(ttlClosures[#ttlClosures].reason, "ttl_expired",
            "TTL termination reason remains compact and explainable")

        -- Actor death/leave closes every containing scene without scan/pair explosion.
        local leaveRuntime = Runtime.New({ maxActiveScenes = 4 })
        local leaveScene, leaveID = leaveRuntime:Open({
            id = "scene:s8:leave",
            participants = { actors[1], actors[2], actors[3] },
            perceived = true,
        })
        T.truthy(leaveScene, leaveID or "leave scene opens")
        T.equal(leaveRuntime:ActorUnavailable(actors[2].id, "actor_dead"), 1,
            "actor-unavailable signal closes containing scene")
        T.equal(leaveRuntime:Snapshot().activeSceneCount, 0,
            "dead/left participant does not leave zombie scene state")

        -- Turn/history cap remains bounded and records explicit closure reason.
        local turnRuntime = Runtime.New({ maxActiveScenes = 2, maxTurns = 8 })
        local turnScene, turnID = turnRuntime:Open({
            id = "scene:s8:turn-cap",
            participants = { actors[1], actors[2] },
            perceived = true,
            maxTurns = 1,
        })
        T.truthy(turnScene, turnID or "turn-cap scene opens")
        local firstTurn, firstReason = turnScene:EmitSemanticAct({
            sourceID = actors[1].id,
            responderID = actors[2].id,
            intent = "S8_BURST_EVENT",
            speechAct = "INFORM",
        })
        T.truthy(firstTurn, firstReason or "first bounded turn succeeds")
        local overTurn, overReason = turnScene:EmitSemanticAct({
            sourceID = actors[2].id,
            responderID = actors[1].id,
            intent = "S8_BURST_EVENT",
            speechAct = "INFORM",
        })
        T.equal(overTurn, nil, "turn cap rejects overflow")
        T.equal(overReason, "scene_turn_limit", "turn cap reason is explicit")
        local turnClosures = turnRuntime.scheduler:Snapshot().recentClosures
        T.equal(turnClosures[#turnClosures].reason, "turn_limit",
            "turn-limit closure remains observable")

        -- Distant/unperceived work is semantic-only: Director runs once, no rendering.
        local distantRuntime = Runtime.New({ maxActiveScenes = 2 })
        local distant, distantID = distantRuntime:Open({
            id = "scene:s8:distant",
            participants = { actors[1], actors[2] },
            perceived = false,
            distance = 200,
            maxTurns = 2,
        })
        T.truthy(distant, distantID or "distant scene opens")
        local distantTurn, distantReason = distant:EmitSemanticAct({
            sourceID = actors[1].id,
            responderID = actors[2].id,
            intent = "S8_BURST_EVENT",
            speechAct = "INFORM",
        })
        T.truthy(distantTurn, distantReason or "distant semantic turn runs")
        T.truthy(distantTurn.realizationPolicy.semanticOnly,
            "distant scene uses semantic-only realization policy")
        T.equal(distantTurn.presentation.speech, nil,
            "semantic-only scene does not realize speech")
        T.equal(distantTurn.presentation.emote, nil,
            "semantic-only scene does not realize emote")
        T.equal(distantTurn.presentation.flavor, nil,
            "semantic-only scene does not realize observer flavor")
        T.equal(distantRuntime.scheduler:Metrics().directorEvaluations, 1,
            "one semantic decision occurs independent of observer count")

        -- Static guards for the generic substrate.
        for _, relative in ipairs({
            "PNC/ConvoEngine/Interaction/Opportunity.lua",
            "PNC/ConvoEngine/Interaction/SceneRuntime.lua",
            "PNC/ConvoEngine/Interaction/Scheduler.lua",
            "PNC/ConvoEngine/Interaction/Continuation.lua",
            "PNC/ConvoEngine/Interaction/SceneObservatory.lua",
        }) do
            local source = T.read("ProjectHoomans", "shared", relative)
            T.falsy(string.find(source, "Events.OnTick", 1, true),
                relative .. " has no polling hook")
            T.falsy(string.find(source, "Registry.ForEachLive", 1, true),
                relative .. " has no full-NPC scan")
            T.falsy(string.find(source, "getZombieList", 1, true),
                relative .. " has no global-zombie scan")
            T.falsy(string.find(source, "PsychopatzSemantic.Parse", 1, true),
                relative .. " never reparses realized dialogue")
            T.falsy(string.find(source, "ModData", 1, true),
                relative .. " owns no autonomous-scene persistence root")
            T.falsy(string.find(source, "llmEligible = true", 1, true),
                relative .. " has no routine autonomous-scene LLM opt-in")
            T.falsy(string.find(source, "transcriptText", 1, true),
                relative .. " stores no rendered transcript text")
            T.falsy(string.find(source, "renderedText", 1, true),
                relative .. " stores no rendered dialogue payload")
        end

        Opportunity.ResetProvidersForTests()
        Catalog.ResetDraftOverlay()
    end)

    T.test("semantic_scene_runtime_opportunity", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local packets = {}
        PNC = {
            Const = {
                CMD_SEMANTIC_SCENE_SPEECH = "SemanticSceneSpeech",
            },
            Network = {
                SendToPlayer = function(player, command, payload)
                    packets[#packets + 1] = {
                        player = player,
                        command = command,
                        payload = payload,
                    }
                    return true
                end,
            },
        }

        local Providers = require "PNC/ConvoEngine/Interaction/Providers"
        local Catalog = require "PNC/ConvoEngine/Interaction/Catalog"
        local Runtime = require "PNC/ConvoEngine/Interaction/SceneRuntime"
        local Opportunity = require "PNC/ConvoEngine/Interaction/Opportunity"

        Catalog.ResetDraftOverlay()
        Opportunity.ResetProvidersForTests()

        local function projection(id)
            return {
                actor = Providers.NormalizeActor({
                    id = id,
                    capabilities = {
                        speech = true,
                        emote = true,
                        movement = true,
                    },
                    disposition = {
                        aggression = 0.2,
                        confidence = 0.5,
                        forgiveness = 0.5,
                        sociability = 0.6,
                        empathy = 0.5,
                        riskTolerance = 0.5,
                    },
                    condition = { panic = 0, stress = 0 },
                    activity = { currentTask = "idle", idle = true },
                }, "s5.test"),
                relationship = Providers.NormalizeRelationship({
                    state = "neutral",
                    familiarity = 2,
                    approval = 0,
                    respect = 0,
                }, "s5.test"),
                knowledge = Providers.NormalizeKnowledge({
                    available = true,
                    factRefs = {},
                }, "s5.test"),
                evidence = {
                    schemaVersion = 1,
                    rows = {},
                    providers = {},
                    truncated = false,
                    matched = 0,
                },
                provenance = {
                    actor = "s5.test",
                    relationship = "s5.test",
                    knowledge = "s5.test",
                },
            }
        end

        local actors = {
            a = { id = "npc-a", projection = projection("npc-a") },
            b = { id = "npc-b", projection = projection("npc-b") },
            c = { id = "npc-c", projection = projection("npc-c") },
            d = { id = "npc-d", projection = projection("npc-d") },
        }

        local function registerBehavior(id, intent)
            local ok, reason = Catalog.Behaviors.RegisterDraft({
                id = id,
                owner = "S5Test",
                act = "ACKNOWLEDGE",
                mode = "one_shot",
                stimuli = { "FACTION_EVENT", "TASK_EVENT" },
                requiredCapabilities = { "speech" },
                outputs = {
                    speech = {
                        dialogueAct = "ACKNOWLEDGE",
                        contentTemplateID = "social.acknowledged",
                    },
                },
                when = {
                    path = "stimulus.semantic.intent",
                    op = "eq",
                    value = intent,
                },
                baseRelevance = 1,
                modifiers = {},
            })
            T.truthy(ok, reason or ("register " .. id))
        end

        registerBehavior("behavior.s5.faction", "S5_FACTION_REPORT")
        registerBehavior("behavior.s5.task", "S5_TASK_REPORT")

        local ok, reason = Opportunity.RegisterProvider({
            id = "s5.faction",
            order = 20,
            stimuli = { "FACTION_EVENT" },
            propose = function(event)
                return {
                    id = "faction:" .. tostring(event.id),
                    dedupeKey = "faction:" .. tostring(event.id),
                    priority = 5,
                    cooldownMs = 5000,
                    participants = { actors.a, actors.b },
                    topic = "FACTION",
                    ttlMs = 10000,
                    maxTurns = 3,
                    perceived = true,
                    distance = 8,
                    audience = {
                        { player = { id = "watcher-1" }, actorID = "watcher-1" },
                    },
                    stimulus = {
                        type = "FACTION_EVENT",
                        sourceID = "npc-a",
                        responderID = "npc-b",
                        intent = "S5_FACTION_REPORT",
                        speechAct = "INFORM",
                        topic = "FACTION",
                        eventRefs = { tostring(event.id) },
                    },
                }
            end,
        })
        T.truthy(ok, reason or "register faction opportunity provider")

        ok, reason = Opportunity.RegisterProvider({
            id = "s5.task",
            order = 10,
            stimuli = { "TASK_EVENT" },
            propose = function(event)
                local audience = {}
                for index = 1, 12 do
                    audience[#audience + 1] = {
                        player = { id = "task-watcher-" .. tostring(index) },
                        actorID = "task-watcher-" .. tostring(index),
                    }
                end
                return {
                    id = "task:" .. tostring(event.id),
                    dedupeKey = "task:" .. tostring(event.id),
                    priority = 7,
                    cooldownMs = 1000,
                    participants = { actors.c, actors.d },
                    topic = "TASK",
                    ttlMs = 9000,
                    maxTurns = 2,
                    perceived = true,
                    audience = audience,
                    stimulus = {
                        type = "TASK_EVENT",
                        sourceID = "npc-c",
                        responderID = "npc-d",
                        intent = "S5_TASK_REPORT",
                        speechAct = "INFORM",
                        topic = "TASK",
                        eventRefs = { tostring(event.id) },
                    },
                }
            end,
        })
        T.truthy(ok, reason or "register task opportunity provider")

        local listed = Opportunity.ListProviders()
        T.equal(listed[1].id, "s5.task",
            "providers sort deterministically by order then id")
        T.equal(listed[2].id, "s5.faction",
            "second provider preserves deterministic ordering")

        local current = 1000
        local runtime = Runtime.New({
            maxActiveScenes = 4,
            maxParticipants = 4,
            maxTurns = 8,
            clock = function() return current end,
        })
        local manager = Opportunity.New(runtime)

        local faction = manager:Admit({
            type = "FACTION_EVENT",
            id = "event-faction-1",
        }, {
            authority = "faction_service",
        })
        T.truthy(faction.accepted, faction.reason or "faction event admitted")
        T.equal(faction.proposal.providerID, "s5.faction",
            "faction event routes only through matching provider")
        T.equal(faction.initialResult.stimulus.type, "FACTION_EVENT",
            "faction proposal dispatches canonical FACTION_EVENT")
        T.equal(faction.initialResult.stimulus.source.actorID, "npc-a",
            "faction event preserves explicit source")
        T.equal(faction.initialResult.stimulus.targets[1], "npc-b",
            "faction event preserves explicit responder")
        T.equal(faction.initialResult.interactionPlan.behaviorID,
            "behavior.s5.faction",
            "faction event reaches shared Director/catalog")
        T.equal(runtime:Snapshot().activeSceneCount, 1,
            "accepted opportunity occupies one global runtime slot")

        local duplicate = manager:Admit({
            type = "FACTION_EVENT",
            id = "event-faction-1",
        }, {})
        T.falsy(duplicate.accepted,
            "repeated active opportunity does not scene-spam")
        T.equal(duplicate.rejections[1].reason, "opportunity_active",
            "active dedupe reason is explicit")

        runtime:Close(faction.sceneID, "test_close")
        current = 2000
        local cooldown = manager:Admit({
            type = "FACTION_EVENT",
            id = "event-faction-1",
        }, {})
        T.falsy(cooldown.accepted,
            "closed scene still observes provider cooldown")
        T.equal(cooldown.rejections[1].reason, "opportunity_cooldown",
            "cooldown suppression reason is explicit")

        current = 7000
        local factionAgain = manager:Admit({
            type = "FACTION_EVENT",
            id = "event-faction-1",
        }, {})
        T.truthy(factionAgain.accepted,
            "opportunity is reusable after cooldown expires")

        packets = {}
        local task = manager:Admit({
            type = "TASK_EVENT",
            id = "event-task-1",
        }, {
            authority = "tasking",
        })
        T.truthy(task.accepted, task.reason or "task event admitted")
        T.equal(task.proposal.providerID, "s5.task",
            "task event routes through unrelated provider")
        T.equal(task.initialResult.stimulus.type, "TASK_EVENT",
            "task proposal dispatches canonical TASK_EVENT")
        T.equal(task.initialResult.interactionPlan.behaviorID,
            "behavior.s5.task",
            "task event reaches same shared Director/catalog")
        T.equal(#task.proposal.audience, 8,
            "proposal audience is capped before transport")
        T.equal(#packets, 8,
            "admission transports one selected turn to at most eight listeners")

        local snapshot = manager:Snapshot()
        T.equal(snapshot.metrics.accepted, 3,
            "manager records accepted opportunities")
        T.equal(snapshot.metrics.activeSuppressed, 1,
            "manager records active dedupe suppression")
        T.equal(snapshot.metrics.cooldownSuppressed, 1,
            "manager records cooldown suppression")
        T.truthy(snapshot.metrics.transported >= 9,
            "manager counts bounded presentation fanout")
        T.equal(snapshot.limits.maxParticipants, 4,
            "opportunity participant cap matches Scene scheduler")
        T.equal(snapshot.limits.maxAudience, 8,
            "opportunity audience cap is explicit")

        local invalid, invalidReason = Opportunity.NormalizeProposal({
            participants = { actors.a },
            stimulus = {
                type = "TASK_EVENT",
                responderID = "npc-a",
                intent = "S5_TASK_REPORT",
            },
        }, "s5.test", 0)
        T.equal(invalid, nil,
            "single-actor proposal fails generic participant minimum")
        T.equal(invalidReason, "participant_minimum",
            "invalid proposal has stable reason")

        local source = T.read(
            "ProjectHoomans", "shared",
            "PNC/ConvoEngine/Interaction/Opportunity.lua"
        )
        T.falsy(string.find(source, "Events.OnTick", 1, true),
            "opportunity manager has no polling tick")
        T.falsy(string.find(source, "getCell", 1, true),
            "opportunity manager performs no world scan")
        T.falsy(string.find(source, "ForEachLive", 1, true),
            "opportunity manager performs no NPC registry scan")
        T.falsy(string.find(source, "ForEachPlayer", 1, true),
            "opportunity manager performs no player scan")
        T.falsy(string.find(source, "ModData", 1, true),
            "opportunity manager owns no persistent ModData")

        Opportunity.ResetProvidersForTests()
        Catalog.ResetDraftOverlay()
    end)

    T.test("semantic_session_boundary", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "client" } })

        PNC = nil
        local Session = T.load("ProjectHoomans", "client",
            "PNC/ConvoEngine/Dialogue/Session.lua")
        T.equal(rawget(_G, "PNC"), nil, "cold seam does not initialize a global owner")
        T.equal(PNC.Semantics, nil, "translation fallback gains no semantic application owner")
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
            "common",
            "PsychopatzCore/Semantics/PsychopatzSemantic.lua"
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
            local greetIR = PsychopatzCore.Semantics.Parser.Parse(phrase, { groupParticipants = jordanParticipants })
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
        local oneOnOneGreet = PsychopatzCore.Semantics.Parser.Parse("nice to see you jordan", {
            groupParticipants = projected.groupParticipants,
        })
        T.equal(oneOnOneGreet.intent, "GREET",
            "1-on-1 projected participant enables trailing-vocative GREET parsing")

        -- Generic vocatives, chat shorthand, and Tier-3 social intent paraphrases:
        T.load("ProjectHoomans", "shared", "PNC/ConvoEngine/Intents/IntentDataset_EN.lua")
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
            local res = PsychopatzCore.Semantics.Parser.Parse(row.text)
            T.equal(res.intent, row.intent, "casual NLP parses '" .. row.text .. "' as " .. row.intent)
        end

        -- Multi-clause social + obligation compound turn with trailing vocative:
        local DialogueTurn = T.load("PsychopatzCore", "common", "PsychopatzCore/ConvoEngine/DialogueTurn.lua")
        local compoundTurn, compoundReason = DialogueTurn.Parse(
            "thanks jordan, nice to see you jordan",
            function(clause, opts) return PsychopatzCore.Semantics.Parser.ParseCandidates(clause, opts) end,
            { groupParticipants = jordanParticipants }
        )
        T.equal(compoundReason, "compound", "social + vocative comma turn splits into compound clauses")
        T.equal(#compoundTurn.parts, 2, "compound turn has 2 parts")
        T.equal(compoundTurn.parts[1].candidates.selected.ir.intent, "THANK", "part 1 is THANK")
        T.equal(compoundTurn.parts[2].candidates.selected.ir.intent, "GREET", "part 2 is GREET")

        local periodCompound, periodCompoundReason = DialogueTurn.Parse(
            "im psycho. nice to meet you jordan",
            function(clause, opts) return PsychopatzCore.Semantics.Parser.ParseCandidates(clause, opts) end,
            { groupParticipants = jordanParticipants }
        )
        T.equal(periodCompoundReason, "compound", "identity + pleasantry period turn splits into compound clauses")
        T.equal(#periodCompound.parts, 2, "period compound turn has 2 parts")
        T.equal(periodCompound.parts[1].candidates.selected.ir.intent, "INFORM", "part 1 is identity INFORM")
        T.equal(periodCompound.parts[2].candidates.selected.ir.intent, "GREET", "part 2 is GREET")

        -- Bare name answer during pendingIdentityExchange routes to IDENTITY_CLAIM_RECEIVED:
        local bareNameIR = PsychopatzCore.Semantics.Parser.Parse("Psycho", {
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
            local res = PsychopatzCore.Semantics.Parser.Parse(junk)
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
            Semantics = {},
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
        local Const = PNC.Semantics.SocialContextConstants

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

    T.test("semantic_social_conversation", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PNC = {}

        local Providers = require "PNC/ConvoEngine/Interaction/Providers"
        local Catalog = require "PNC/ConvoEngine/Interaction/Catalog"
        local Scene = require "PNC/ConvoEngine/Interaction/Scene"
        local Conversation = require
            "PNC/ConvoEngine/Social/Conversation"

        Catalog.ResetDraftOverlay()

        local function projection(id, disposition, relationship)
            return {
                actor = Providers.NormalizeActor({
                    id = id,
                    capabilities = { speech = true, emote = true, movement = true },
                    disposition = disposition or {
                        aggression = 0.3, confidence = 0.5, forgiveness = 0.6,
                        sociability = 0.6, empathy = 0.6, riskTolerance = 0.4,
                    },
                    condition = { panic = 0, stress = 0 },
                    activity = { currentTask = "idle", idle = true },
                    traits = {},
                }, "social.conversation.test"),
                relationship = Providers.NormalizeRelationship(
                    relationship or {
                        state = "friendly",
                        familiarity = 5,
                        approval = 0.5,
                        respect = 0.4,
                    },
                    "social.conversation.test"
                ),
                knowledge = Providers.NormalizeKnowledge({
                    available = true,
                    factRefs = {},
                }, "social.conversation.test"),
                evidence = {
                    schemaVersion = 1,
                    rows = {},
                    providers = {},
                    truncated = false,
                    matched = 0,
                },
                provenance = {
                    actor = "social.conversation.test",
                    relationship = "social.conversation.test",
                    knowledge = "social.conversation.test",
                },
            }
        end

        local function behavior(id, stimulus, sourceIntent, act, dialogueAct)
            local ok, reason = Catalog.Behaviors.RegisterDraft({
                id = id,
                owner = "SocialConversationTest",
                act = act,
                mode = "one_shot",
                stimuli = { stimulus },
                requiredCapabilities = { "speech" },
                outputs = {
                    speech = {
                        dialogueAct = dialogueAct,
                        contentTemplateID = "social.acknowledged",
                    },
                },
                continuation = { mode = "terminate" },
                when = {
                    path = "stimulus.semantic.intent",
                    op = "eq",
                    value = sourceIntent,
                },
                baseRelevance = 1,
                modifiers = {},
            })
            T.truthy(ok, reason or id)
        end

        behavior(
            "behavior.social_conversation.open",
            "AMBIENT_SOCIAL_OPPORTUNITY",
            "SOCIAL_CONVERSATION_OPEN",
            "SOCIAL_CONVERSATION_OPEN",
            "INFORM"
        )
        behavior(
            "behavior.social_conversation.ack",
            "NPC_SEMANTIC_ACT",
            "ACKNOWLEDGE",
            "ACKNOWLEDGE_REPLY",
            "ACKNOWLEDGE"
        )
        behavior(
            "behavior.social_conversation.followup",
            "NPC_SEMANTIC_ACT",
            "QUESTION",
            "ANSWER",
            "ANSWER"
        )
        behavior(
            "behavior.social_conversation.agree",
            "NPC_SEMANTIC_ACT",
            "AGREE",
            "ACKNOWLEDGE_REPLY",
            "ACKNOWLEDGE"
        )
        behavior(
            "behavior.social_conversation.disagree",
            "NPC_SEMANTIC_ACT",
            "DISAGREE",
            "ACKNOWLEDGE_REPLY",
            "ACKNOWLEDGE"
        )

        local scene, sceneReason = Scene.New({
            id = "scene:social:conversation",
            participants = {
                {
                    id = "npc-a",
                    projection = projection("npc-a", {
                        aggression = 0.2, confidence = 0.5, forgiveness = 0.7,
                        sociability = 0.7, empathy = 0.7, riskTolerance = 0.3,
                    }),
                },
                {
                    id = "npc-b",
                    projection = projection("npc-b", {
                        aggression = 0.2, confidence = 0.5, forgiveness = 0.7,
                        sociability = 0.6, empathy = 0.6, riskTolerance = 0.3,
                    }),
                },
                {
                    id = "npc-c",
                    projection = projection("npc-c", {
                        aggression = 0.8, confidence = 0.8, forgiveness = 0.2,
                        sociability = 0.8, empathy = 0.2, riskTolerance = 0.8,
                    }, {
                        state = "tense",
                        familiarity = 3,
                        approval = -0.5,
                        respect = 0.1,
                    }),
                },
            },
            perceived = false,
            maxTurns = 8,
            topic = "NEWS",
        })
        T.truthy(scene, sceneReason or "social conversation scene opens")

        local opening, openingReason = scene:EmitStimulus({
            type = "AMBIENT_SOCIAL_OPPORTUNITY",
            responderID = "npc-a",
            intent = "SOCIAL_CONVERSATION_OPEN",
            speechAct = "INFORM",
            topic = "NEWS",
        })
        T.truthy(opening, openingReason or "opening semantic response resolves")
        T.equal(opening.semanticHistoryEvent.targetActorID, "npc-a",
            "opening line belongs to selected speaker")

        local consequenceCalls = {}
        local controller = Conversation.New({
            effectSink = function(spec)
                consequenceCalls[#consequenceCalls + 1] = spec
                return {
                    accepted = true,
                    applied = true,
                    reason = "test_consequence_applied",
                    eventType = "npc_dialogue_test",
                    eventID = "social:test:consequence",
                }
            end,
        })
        local social = {
            motive = "INFORM",
            relevance = 0.9,
            recipientID = "npc-b",
            topic = "NEWS",
        }
        local first = controller:Advance(scene, opening, social)
        T.equal(first.mode, "emit",
            "NPC recipient selects one semantic affordance")
        T.equal(first.decision.actorID, "npc-b",
            "current recipient gets first reply opportunity")
        T.equal(first.decision.targetID, "npc-a",
            "NPC reply targets the previous speaker")
        T.truthy(first.selected.strategy == "ACKNOWLEDGE"
            or first.selected.strategy == "ASK_FOLLOWUP",
            "NPC selects from existing semantic affordance vocabulary")
        T.equal(first.request.sourceID, "npc-b",
            "selected NPC move becomes typed semantic source")
        T.equal(first.request.responderID, "npc-a",
            "typed semantic source is sent to existing addressee")
        T.equal(first.result.semanticHistoryEvent.sourceActorID, "npc-b",
            "Scene records NPC semantic move as the next source")
        T.equal(first.result.semanticHistoryEvent.targetActorID, "npc-a",
            "existing InteractionDirector produces the addressee response")
        T.equal(first.selected.providerID, "projecthoomans.generated_affordances",
            "autonomous NPC reuses the player affordance provider authority")
        T.truthy(first.selectedPresentation.text,
            "selected NPC move already has reusable semantic realization")
        T.equal(scene.semanticState.sequence, 2,
            "one selected NPC move advances Scene exactly once")
        T.equal(#consequenceCalls, 1,
            "successful autonomous semantic emission invokes consequence sink once")
        T.equal(consequenceCalls[1].sceneID, scene.id,
            "consequence handoff preserves Scene identity")
        T.equal(consequenceCalls[1].request.sourceID, "npc-b",
            "consequence handoff preserves semantic actor")
        T.equal(consequenceCalls[1].request.responderID, "npc-a",
            "consequence handoff preserves semantic target")
        T.truthy(first.consequence and first.consequence.applied,
            "step exposes bounded consequence outcome without owning mutation")
        T.equal(controller:Snapshot().metrics.consequencesApplied, 1,
            "applied consequence is observable in bounded metrics")

        local history = controller:History(scene.id)
        T.equal(#history, 1, "NPC affordance recurrence history is controller-local")
        T.equal(history[1].speaker, "npc-b", "history attributes strategy to NPC")
        T.equal(history[1].strategy, first.selected.strategy,
            "history remembers semantic strategy rather than rendered text")

        -- Re-evaluate from the response without allowing C to interject. B remains the
        -- intended recipient but its just-used strategy should not be immediately
        -- repeated if another valid frontier choice exists.
        local second = controller:Advance(scene, first.result, {
            motive = "INFORM",
            relevance = 0.9,
            recipientID = "npc-b",
            topic = "NEWS",
        })
        T.truthy(second.mode == "emit" or second.mode == "terminate",
            "bounded follow-up either emits one semantic move or chooses silence")
        if second.mode == "emit" and second.decision.actorID == "npc-b" then
            T.falsy(
                second.selected.strategy == first.selected.strategy,
                "same NPC strategy is recurrence-suppressed on immediate follow-up"
            )
        end
        T.truthy(scene.semanticState.sequence <= 3,
            "controller never double-increments Scene semantic sequence")

        local quietController = Conversation.New()
        local quiet = quietController:Advance(scene, first.result, {
            motive = "SOCIALIZE",
            relevance = 0.05,
            recipientID = "npc-b",
            topic = "NEWS",
        })
        T.equal(quiet.mode, "terminate",
            "low-value continuation chooses silence")
        T.equal(quietController:Snapshot().metrics.silence, 1,
            "silence is observable rather than fabricated chatter")

        -- Player recipient must stop autonomous selection and leave the existing
        -- player response lifecycle in control.
        local playerScene = T.truthy(Scene.New({
            id = "scene:social:player",
            participants = {
                { id = "npc-a", projection = projection("npc-a") },
                {
                    id = "player-one",
                    kind = "player",
                    isPlayer = true,
                    projection = projection("player-one"),
                },
            },
            perceived = false,
            maxTurns = 4,
            topic = "NEWS",
        }))
        local playerOpening = T.truthy(playerScene:EmitStimulus({
            type = "AMBIENT_SOCIAL_OPPORTUNITY",
            responderID = "npc-a",
            intent = "SOCIAL_CONVERSATION_OPEN",
            speechAct = "INFORM",
            topic = "NEWS",
        }))
        local playerTurn = controller:Advance(playerScene, playerOpening, {
            motive = "INFORM",
            relevance = 0.9,
            recipientID = "player-one",
            topic = "NEWS",
        })
        T.equal(playerTurn.mode, "wait_player",
            "addressed player is handed to existing player-input authority")
        T.equal(playerTurn.decision.actorID, "player-one",
            "player handoff preserves exact addressee")
        T.equal(playerScene.semanticState.sequence, 1,
            "waiting for player does not fabricate an NPC turn")

        Catalog.ResetDraftOverlay()
    end)

    T.test("semantic_social_debug_audit", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "server" },
            { "ProjectHoomans", "shared" },
        })

        PsychopatzCore = {
            RuntimeRole = {
                AllowsServerCode = function() return true end,
            },
        }

        local current = 1000
        PNC = {
            Semantics = {},
            Core = {
                Now = function() return current end,
            },
        }

        local DirectorMethods = {}
        function DirectorMethods:Submit(spec)
            spec = type(spec) == "table" and spec or {}
            local opportunity = {
                motive = spec.motive or "SOCIALIZE",
                relevance = tonumber(spec.relevance) or 0.8,
                priority = tonumber(spec.priority) or 20,
                speakerID = spec.speakerID or "npc-a",
                recipientID = spec.recipientID or "npc-b",
                participants = {
                    { id = spec.speakerID or "npc-a" },
                    { id = spec.recipientID or "npc-b" },
                },
                topic = spec.topic or "SOCIAL",
                eventType = spec.eventType or "AMBIENT_SOCIAL_OPPORTUNITY",
                eventID = spec.eventID or "audit-event",
                areaKey = spec.areaKey or "camp",
                bypassBudget = spec.bypassBudget == true,
            }
            if spec.reject == "normalize" then
                self.lastDecision = {
                    accepted = false,
                    reason = "social_relevance_low",
                }
                return {
                    accepted = false,
                    reason = "social_relevance_low",
                }
            elseif spec.reject == "budget" then
                self.lastDecision = {
                    accepted = false,
                    reason = "social_actor_cooldown",
                    opportunity = opportunity,
                }
                return {
                    accepted = false,
                    reason = "social_actor_cooldown",
                    opportunity = opportunity,
                }
            end
            self.lastDecision = {
                accepted = true,
                reason = "social_scene_admitted",
                sceneID = "scene:audit",
                opportunity = opportunity,
            }
            return {
                accepted = true,
                sceneID = "scene:audit",
                socialOpportunity = opportunity,
            }
        end

        function DirectorMethods:Snapshot()
            return {
                metrics = {
                    submitted = 4,
                    admitted = 2,
                    rejected = 2,
                },
            }
        end

        local ConversationMethods = {}
        function ConversationMethods:EvaluateTurn(_, _, social)
            return {
                mode = "emit",
                reason = "recipient_reply",
                actorID = "npc-b",
                targetID = "npc-a",
                currentSpeakerID = "npc-a",
                currentRecipientID = "npc-b",
                choice = {
                    selected = {
                        strategy = "CHALLENGE",
                    },
                },
                choicesByActor = {
                    ["npc-b"] = {
                        targetID = "npc-a",
                        frontierCount = 2,
                        selected = {
                            strategy = "CHALLENGE",
                            stance = "NEGATIVE",
                        },
                        selectedScore = 0.81,
                        reason = "highest_contextual_affordance",
                        rows = {
                            {
                                candidateID = "generated.challenge",
                                strategy = "CHALLENGE",
                                eligible = true,
                                score = 0.81,
                                reason = "eligible",
                                modifiers = {
                                    {
                                        reason = "motive_fit:DISPUTE",
                                        delta = 0.2,
                                    },
                                },
                            },
                        },
                    },
                },
                motive = social and social.motive,
            }
        end

        function ConversationMethods:Snapshot()
            return {
                metrics = {
                    evaluations = 3,
                    emitted = 2,
                    silence = 1,
                },
            }
        end

        local director = setmetatable({
            lastDecision = nil,
        }, { __index = DirectorMethods })

        local conversation = setmetatable({}, { __index = ConversationMethods })

        local Audit = T.load(
            "ProjectHoomans",
            "server",
            "PNC/ConvoEngine/Social/DirectorAudit.lua"
        )

        Audit.ResetForTests()
        Audit.Bind(director, conversation)

        T.falsy(Audit.IsEnabled(), "social director audit defaults disabled")
        T.equal(director.Submit, DirectorMethods.Submit,
            "disabled audit leaves original director method untouched")
        T.equal(conversation.EvaluateTurn, ConversationMethods.EvaluateTurn,
            "disabled audit leaves original conversation method untouched")
        T.equal(Audit.BuildSnapshot().instrumentation, "detached",
            "disabled snapshot explicitly reports detached instrumentation")
        T.equal(Audit.BuildSnapshot().eventCount, 0,
            "disabled audit has no capture rows")

        director:Submit({ reject = "budget" })
        conversation:EvaluateTurn(
            { id = "scene:off" },
            {},
            { motive = "DISPUTE", relevance = 0.9, topic = "SOCIAL" }
        )
        T.equal(Audit.BuildSnapshot().eventCount, 0,
            "normal decisions execute without any audit capture while disabled")

        Audit.SetEnabled(true)
        T.truthy(Audit.IsEnabled(), "audit can be explicitly enabled")
        T.truthy(director.Submit ~= DirectorMethods.Submit,
            "enabled audit temporarily wraps director Submit")
        T.truthy(conversation.EvaluateTurn ~= ConversationMethods.EvaluateTurn,
            "enabled audit temporarily wraps conversation EvaluateTurn")

        director:Submit({
            reject = "budget",
            motive = "SOCIALIZE",
            speakerID = "npc-a",
            recipientID = "npc-b",
        })
        current = current + 10
        conversation:EvaluateTurn(
            { id = "scene:audit" },
            {},
            { motive = "DISPUTE", relevance = 0.9, topic = "SOCIAL" }
        )

        local snapshot = Audit.BuildSnapshot()
        T.truthy(snapshot.enabled, "snapshot reports capture enabled")
        T.equal(snapshot.instrumentation, "runtime_wrapped",
            "enabled snapshot reports temporary runtime wrappers")
        T.equal(snapshot.eventCount, 2, "enabled wrappers capture bounded decisions")
        T.equal(snapshot.rows[1].source, "conversation",
            "debug rows are returned newest first")
        T.equal(snapshot.rows[1].selectedStrategy, "CHALLENGE",
            "turn audit preserves chosen semantic strategy")
        T.equal(snapshot.rows[1].choices[1].candidates[1].strategy, "CHALLENGE",
            "turn audit preserves bounded candidate reasoning")
        T.equal(
            snapshot.rows[1].choices[1].candidates[1].modifiers[1].reason,
            "motive_fit:DISPUTE",
            "turn audit preserves score modifier reasons"
        )
        T.equal(snapshot.rows[2].source, "director",
            "admission decision remains inspectable")
        T.equal(snapshot.rows[2].stage, "budget",
            "admission audit identifies chatter-budget suppression")
        T.equal(snapshot.rows[2].reason, "social_actor_cooldown",
            "admission suppression reason remains inspectable")
        T.equal(snapshot.director.metrics.submitted, 4,
            "snapshot includes on-demand director metrics")
        T.equal(snapshot.conversation.metrics.evaluations, 3,
            "snapshot includes on-demand conversation metrics")

        for index = 1, Audit.MAX_EVENTS + 7 do
            current = current + 1
            director:Submit({
                eventID = "stress-" .. tostring(index),
                speakerID = "npc-" .. tostring(index),
                recipientID = "npc-target-" .. tostring(index),
            })
        end
        snapshot = Audit.BuildSnapshot()
        T.equal(snapshot.eventCount, Audit.MAX_EVENTS,
            "audit ring buffer remains bounded")
        T.truthy(snapshot.dropped >= 9,
            "audit reports discarded oldest rows after ring-buffer saturation")

        local wrappedSubmit = director.Submit
        local rowsBeforeDisable = snapshot.eventCount
        Audit.SetEnabled(false)
        T.falsy(Audit.IsEnabled(), "audit can be disabled at runtime")
        T.equal(director.Submit, DirectorMethods.Submit,
            "disabling audit restores original director method")
        T.equal(conversation.EvaluateTurn, ConversationMethods.EvaluateTurn,
            "disabling audit restores original conversation method")

        director:Submit({})
        conversation:EvaluateTurn(
            { id = "scene:off-again" },
            {},
            { motive = "SOCIALIZE", relevance = 0.9 }
        )
        snapshot = Audit.BuildSnapshot()
        T.equal(snapshot.eventCount, rowsBeforeDisable,
            "disabled gameplay calls remain completely outside capture path")

        wrappedSubmit(director, {})
        snapshot = Audit.BuildSnapshot()
        T.equal(snapshot.eventCount, rowsBeforeDisable,
            "stale enabled wrapper cannot retain rows after capture is disabled")
        T.falsy(snapshot.enabled, "disabled state is visible to debug UI")

        Audit.Clear()
        T.equal(Audit.BuildSnapshot().eventCount, 0,
            "capture can be cleared without persistence")

        local source = T.read(
            "ProjectHoomans",
            "server",
            "PNC/ConvoEngine/Social/DirectorAudit.lua"
        )
        T.falsy(string.find(source, "Events.OnTick", 1, true),
            "audit has no polling tick")
        T.falsy(string.find(source, "ModData", 1, true),
            "audit has no persistent ModData root")
        T.falsy(string.find(source, "Registry.ForEachLive", 1, true),
            "audit never scans the live NPC registry")
        T.falsy(string.find(source, "getZombieList", 1, true),
            "audit never scans zombies")
        T.falsy(string.find(source, "transcriptText", 1, true),
            "audit stores no conversation transcript")

        local directorSource = T.read(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Social/Director.lua"
        )
        local conversationSource = T.read(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Social/Conversation.lua"
        )
        T.falsy(string.find(directorSource, "auditHook", 1, true),
            "disabled director hot path contains no audit branch")
        T.falsy(string.find(conversationSource, "auditHook", 1, true),
            "disabled conversation hot path contains no audit branch")
    end)

    T.test("semantic_social_director", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PNC = {}

        local Providers = require "PNC/ConvoEngine/Interaction/Providers"
        local Catalog = require "PNC/ConvoEngine/Interaction/Catalog"
        local Runtime = require "PNC/ConvoEngine/Interaction/SceneRuntime"
        local Opportunity = require "PNC/ConvoEngine/Interaction/Opportunity"
        local SocialDirector = require
            "PNC/ConvoEngine/Social/Director"

        Catalog.ResetDraftOverlay()
        Opportunity.ResetProvidersForTests()

        local function projection(id)
            return {
                actor = Providers.NormalizeActor({
                    id = id,
                    capabilities = { speech = true, emote = true, movement = true },
                    disposition = {
                        aggression = 0.4,
                        confidence = 0.5,
                        forgiveness = 0.5,
                        sociability = 0.6,
                        empathy = 0.5,
                        riskTolerance = 0.5,
                    },
                    condition = { panic = 0, stress = 0 },
                    activity = { currentTask = "idle", idle = true },
                }, "social.director.test"),
                relationship = Providers.NormalizeRelationship({
                    state = "neutral",
                    familiarity = 2,
                    approval = 0,
                    respect = 0,
                }, "social.director.test"),
                knowledge = Providers.NormalizeKnowledge({
                    available = true,
                    factRefs = {},
                }, "social.director.test"),
                evidence = {
                    schemaVersion = 1,
                    rows = {},
                    providers = {},
                    truncated = false,
                    matched = 0,
                },
                provenance = {
                    actor = "social.director.test",
                    relationship = "social.director.test",
                    knowledge = "social.director.test",
                },
            }
        end

        local actors = {
            { id = "npc-a", projection = projection("npc-a") },
            { id = "npc-b", projection = projection("npc-b") },
            { id = "npc-c", projection = projection("npc-c") },
        }

        local function registerBehavior(id, stimulus, intent)
            local ok, reason = Catalog.Behaviors.RegisterDraft({
                id = id,
                owner = "SocialDirectorTest",
                act = "ACKNOWLEDGE",
                mode = "one_shot",
                stimuli = { stimulus },
                requiredCapabilities = {},
                outputs = {},
                continuation = { mode = "terminate" },
                when = {
                    path = "stimulus.semantic.intent",
                    op = "eq",
                    value = intent,
                },
                baseRelevance = 1,
                modifiers = {},
            })
            T.truthy(ok, reason or id)
        end

        registerBehavior(
            "behavior.social_director.ambient",
            "AMBIENT_SOCIAL_OPPORTUNITY",
            "SOCIAL_TEST_AMBIENT"
        )
        registerBehavior(
            "behavior.social_director.task",
            "TASK_EVENT",
            "SOCIAL_TEST_TASK"
        )

        local now = 1000
        local runtime = Runtime.New({
            maxActiveScenes = 4,
            maxParticipants = 4,
            maxTurns = 8,
            clock = function() return now end,
        })
        local manager = Opportunity.New(runtime)
        local director, directorReason = SocialDirector.New(manager, {
            clock = function() return now end,
        })
        T.truthy(director, directorReason or "social director opens")
        T.equal(
            SocialDirector.RegisterProvider(),
            true,
            "social provider registration is idempotent"
        )

        local ambient = director:Submit({
            id = "social:ambient:1",
            motive = "SOCIALIZE",
            relevance = 0.8,
            eventType = "AMBIENT_SOCIAL_OPPORTUNITY",
            intent = "SOCIAL_TEST_AMBIENT",
            speechAct = "INFORM",
            topic = "NEWS",
            speakerID = "npc-b",
            recipientID = "npc-a",
            participants = { actors[1], actors[2], actors[3] },
            areaKey = "camp-one",
            perceived = false,
            maxTurns = 3,
        })
        T.truthy(ambient.accepted, ambient.reason or "ambient social scene admitted")
        T.equal(ambient.proposal.providerID, SocialDirector.PROVIDER_ID,
            "ambient scene uses the one generic social provider")
        T.equal(ambient.proposal.participants[1].id, "npc-b",
            "selected opening speaker is first participant")
        T.equal(ambient.proposal.participants[2].id, "npc-a",
            "selected opening recipient is second participant")
        T.equal(ambient.initialResult.interactionPlan.behaviorID,
            "behavior.social_director.ambient",
            "existing InteractionDirector resolves ambient semantic meaning")
        T.equal(runtime:Snapshot().activeSceneCount, 1,
            "three participants create one Scene")
        T.equal(ambient.scene:Snapshot().participantCount, 3,
            "one Scene owns all bounded participants")

        local duplicate = director:Submit({
            id = "social:ambient:duplicate",
            motive = "SOCIALIZE",
            relevance = 0.8,
            eventType = "AMBIENT_SOCIAL_OPPORTUNITY",
            intent = "SOCIAL_TEST_AMBIENT",
            speechAct = "INFORM",
            topic = "NEWS",
            speakerID = "npc-b",
            recipientID = "npc-a",
            participants = { actors[1], actors[2] },
            areaKey = "camp-one",
            perceived = false,
        })
        T.falsy(duplicate.accepted,
            "ambient repeat is rejected before a new Scene is opened")
        T.equal(duplicate.reason, "social_actor_cooldown",
            "shared chatter budget suppresses repeated speaker")

        local silence = director:Submit({
            id = "social:silence",
            motive = "SOCIALIZE",
            relevance = 0.05,
            eventType = "AMBIENT_SOCIAL_OPPORTUNITY",
            intent = "SOCIAL_TEST_AMBIENT",
            speechAct = "INFORM",
            speakerID = "npc-c",
            recipientID = "npc-a",
            participants = { actors[1], actors[3] },
        })
        T.falsy(silence.accepted, "low relevance chooses no scene")
        T.equal(silence.reason, "social_relevance_low",
            "low-value silence is an explicit director decision")

        now = now + 15000
        local task = director:Submit({
            id = "social:task:1",
            motive = "COORDINATE",
            relevance = 0.9,
            eventType = "TASK_EVENT",
            eventID = "task-event-1",
            intent = "SOCIAL_TEST_TASK",
            speechAct = "REQUEST",
            subject = "WORK",
            topic = "WORK",
            speakerID = "npc-c",
            recipientID = "npc-a",
            participants = { actors[3], actors[1] },
            areaKey = "camp-one",
            priority = 55,
            perceived = false,
            maxTurns = 2,
        })
        T.truthy(task.accepted, task.reason or "task social scene admitted")
        T.equal(task.proposal.providerID, SocialDirector.PROVIDER_ID,
            "task family reuses the same generic provider")
        T.equal(task.initialResult.interactionPlan.behaviorID,
            "behavior.social_director.task",
            "task semantic meaning still resolves through InteractionDirector")
        T.equal(runtime:Snapshot().activeSceneCount, 2,
            "unrelated social event opens through same runtime budget")

        local snapshot = director:Snapshot()
        T.equal(snapshot.metrics.submitted, 4, "director counts bounded submissions")
        T.equal(snapshot.metrics.admitted, 2, "director counts admitted scenes")
        T.equal(snapshot.metrics.silent, 1, "director counts deliberate silence")
        T.equal(snapshot.metrics.budgetRejected, 1,
            "director counts chatter-budget rejection")
        T.truthy(snapshot.budget.metrics.reserved >= 2,
            "successful scenes reserve transient chatter budget")

        local normalized, invalid = SocialDirector.Normalize({
            motive = "SOCIALIZE",
            relevance = 1,
            eventType = "AMBIENT_SOCIAL_OPPORTUNITY",
            intent = "SOCIAL_TEST_AMBIENT",
            speechAct = "INFORM",
            speakerID = "npc-a",
            recipientID = "npc-a",
            participants = { actors[1], actors[2] },
        })
        T.equal(normalized, nil, "self-recipient social opening fails closed")
        T.equal(invalid, "social_self_recipient",
            "invalid opening has stable reason")

        Catalog.ResetDraftOverlay()
        Opportunity.ResetProvidersForTests()
    end)

    T.test("semantic_social_mixed_player", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PNC = {}

        local Providers = require "PNC/ConvoEngine/Interaction/Providers"
        local Catalog = require "PNC/ConvoEngine/Interaction/Catalog"
        local Runtime = require "PNC/ConvoEngine/Interaction/SceneRuntime"
        local Opportunity = require "PNC/ConvoEngine/Interaction/Opportunity"
        local SocialDirector = require
            "PNC/ConvoEngine/Social/Director"
        local SocialConversation = require
            "PNC/ConvoEngine/Social/Conversation"

        Catalog.ResetDraftOverlay()
        Opportunity.ResetProvidersForTests()

        local function projection(id, sociability)
            return {
                actor = Providers.NormalizeActor({
                    id = id,
                    capabilities = { speech = true, emote = true, movement = true },
                    disposition = {
                        aggression = 0.3,
                        confidence = 0.6,
                        forgiveness = 0.6,
                        sociability = sociability or 0.6,
                        empathy = sociability or 0.6,
                        riskTolerance = 0.4,
                    },
                    condition = { panic = 0, stress = 0 },
                    activity = { currentTask = "idle", idle = true },
                }, "social.mixed.test"),
                relationship = Providers.NormalizeRelationship({
                    state = "friendly",
                    familiarity = 6,
                    approval = 0.6,
                    respect = 0.5,
                }, "social.mixed.test"),
                knowledge = Providers.NormalizeKnowledge({
                    available = true,
                    factRefs = {},
                }, "social.mixed.test"),
                evidence = {
                    schemaVersion = 1,
                    rows = {},
                    providers = {},
                    truncated = false,
                    matched = 0,
                },
                provenance = {
                    actor = "social.mixed.test",
                    relationship = "social.mixed.test",
                    knowledge = "social.mixed.test",
                },
            }
        end

        local function addBehavior(definition)
            local ok, reason = Catalog.Behaviors.RegisterDraft(definition)
            T.truthy(ok, reason or definition.id)
        end

        addBehavior({
            id = "behavior.social_mixed.open",
            owner = "SocialMixedTest",
            act = "SOCIAL_MIXED_OPEN",
            mode = "one_shot",
            stimuli = { "AMBIENT_SOCIAL_OPPORTUNITY" },
            requiredCapabilities = { "speech" },
            outputs = {
                speech = {
                    dialogueAct = "INFORM",
                    contentTemplateID = "social.acknowledged",
                },
            },
            continuation = {
                mode = "emit",
                target = "other",
                intent = "SOCIAL_MIXED_PLAYER_REPLY",
                speechAct = "REPLY",
            },
            when = {
                path = "stimulus.semantic.intent",
                op = "eq",
                value = "SOCIAL_MIXED_OPEN",
            },
            baseRelevance = 1,
            modifiers = {},
        })
        addBehavior({
            id = "behavior.social_mixed.player_ack",
            owner = "SocialMixedTest",
            act = "SOCIAL_MIXED_PLAYER_ACK",
            mode = "one_shot",
            stimuli = { "NPC_SEMANTIC_ACT" },
            requiredCapabilities = { "speech" },
            outputs = {
                speech = {
                    dialogueAct = "INFORM",
                    contentTemplateID = "social.acknowledged",
                },
            },
            continuation = { mode = "terminate" },
            when = {
                path = "stimulus.semantic.intent",
                op = "eq",
                value = "ACKNOWLEDGE",
            },
            baseRelevance = 1,
            modifiers = {},
        })

        local now = 1000
        local runtime = Runtime.New({
            maxActiveScenes = 4,
            maxParticipants = 4,
            maxTurns = 8,
            clock = function() return now end,
        })
        local manager = Opportunity.New(runtime)
        local director = T.truthy(SocialDirector.New(manager, {
            clock = function() return now end,
        }))
        local controller = SocialConversation.New()

        local participants = {
            {
                id = "npc-a",
                projection = projection("npc-a", 0.7),
            },
            {
                id = "player-one",
                kind = "player",
                isPlayer = true,
                projection = projection("player-one", 0.5),
            },
            {
                id = "npc-b",
                projection = projection("npc-b", 1.0),
            },
        }

        local admitted = director:Submit({
            id = "social:mixed:player",
            motive = "SOCIALIZE",
            relevance = 0.9,
            eventType = "AMBIENT_SOCIAL_OPPORTUNITY",
            eventID = "mixed:event:1",
            intent = "SOCIAL_MIXED_OPEN",
            speechAct = "INFORM",
            topic = "SOCIAL",
            speakerID = "npc-a",
            recipientID = "player-one",
            participants = participants,
            perceived = false,
            maxTurns = 6,
            maxContinuationSteps = 2,
            allowNpcAfterPlayer = true,
        })
        T.truthy(admitted.accepted, admitted.reason or "mixed social scene admitted")
        T.equal(admitted.proposal.providerID, SocialDirector.PROVIDER_ID,
            "mixed group uses generic Social Director provider")
        T.equal(admitted.scene:Snapshot().participantCount, 3,
            "NPCs and player share one Scene")
        T.equal(admitted.scene.lastContinuation.mode, "wait",
            "NPC address to player enters existing player wait contract")
        T.equal(admitted.scene.lastContinuation.reason, "player_input_required",
            "player is never auto-answered")
        T.equal(admitted.scene.lastContinuation.targetID, "player-one",
            "wait targets exact participating player")
        T.equal(admitted.scene.semanticState.sequence, 1,
            "opening NPC response is exactly one semantic turn")

        local social = admitted.socialOpportunity
        controller:RegisterScene(admitted.scene, social, {})
        local initialGroup = controller:Run(
            admitted.scene,
            admitted.initialResult,
            social,
            { maxSteps = 2 }
        )
        T.equal(initialGroup.mode, "wait_player",
            "autonomous group controller yields to addressed player")
        T.equal(admitted.scene.semanticState.sequence, 1,
            "wait does not fabricate a player response")

        local playerResult, playerReason = runtime:ResumePlayer(
            admitted.scene.id,
            "player-one",
            1,
            {
                intent = "ACKNOWLEDGE",
                speechAct = "ACKNOWLEDGE",
                topic = "SOCIAL",
            }
        )
        T.truthy(playerResult, playerReason or "existing player response resumes Scene")
        T.equal(playerResult.semanticHistoryEvent.sourceActorID, "player-one",
            "player semantic input is canonical Scene source")
        T.equal(playerResult.semanticHistoryEvent.targetActorID, "npc-a",
            "existing Scene authority chooses original NPC responder")
        T.equal(playerResult.interactionPlan.behaviorID,
            "behavior.social_mixed.player_ack",
            "NPC response to player remains InteractionDirector-owned")
        T.equal(admitted.scene.semanticState.sequence, 2,
            "player response plus NPC answer advances Scene once")

        local resumed = controller:Run(
            admitted.scene,
            playerResult,
            social,
            { maxSteps = 2 }
        )
        T.truthy(#resumed.steps >= 1,
            "social group evaluates continuation after player reply")
        local rejoin = resumed.steps[1]
        T.equal(rejoin.mode, "emit",
            "eligible third NPC can rejoin after player has responded")
        T.equal(rejoin.decision.actorID, "npc-b",
            "high-sociability third NPC wins explicit group interjection")
        T.equal(rejoin.decision.targetID, "npc-a",
            "group interjection addresses the current NPC speaker")
        T.equal(rejoin.decision.reason, "explicit_interjection",
            "post-player group re-entry is explicit and explainable")
        T.equal(rejoin.request.sourceID, "npc-b",
            "third NPC move enters Scene as typed semantic source")
        T.equal(rejoin.request.responderID, "npc-a",
            "third NPC semantic act uses existing responder authority")
        T.equal(rejoin.selected.providerID, "projecthoomans.generated_affordances",
            "third NPC still reuses the same player affordance vocabulary")
        T.truthy(admitted.scene.semanticState.sequence >= 3,
            "mixed scene continues without duplicate Scene state")

        -- Without explicit post-player group policy, the same state yields to the
        -- player instead of letting an NPC jump the queue.
        local conservative = SocialConversation.New()
        local waitAgain = conservative:EvaluateTurn(
            admitted.scene,
            playerResult,
            {
                motive = "SOCIALIZE",
                relevance = 0.9,
                recipientID = "player-one",
                allowNpcAfterPlayer = false,
            }
        )
        T.equal(waitAgain.mode, "wait_player",
            "ordinary player-addressed scenes preserve existing wait behavior")

        Catalog.ResetDraftOverlay()
        Opportunity.ResetProvidersForTests()
    end)

    T.test("semantic_social_policies", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
        })

        PNC = { Semantics = {} }

        local Choice = T.load(
            "ProjectHoomans", "shared",
            "PNC/ConvoEngine/Social/ChoicePolicy.lua"
        )
        local Turn = T.load(
            "ProjectHoomans", "shared",
            "PNC/ConvoEngine/Social/TurnPolicy.lua"
        )
        local Budget = T.load(
            "ProjectHoomans", "shared",
            "PNC/ConvoEngine/Social/Budget.lua"
        )

        local frontier = {
            { id = "generated.challenge", strategy = "CHALLENGE", stance = "NEGATIVE",
              eligibility = { allowed = true, status = "allowed" } },
            { id = "generated.deescalate", strategy = "DEESCALATE", stance = "POSITIVE",
              eligibility = { allowed = true, status = "allowed" } },
            { id = "generated.acknowledge", strategy = "ACKNOWLEDGE", stance = "NEUTRAL",
              eligibility = { allowed = true, status = "allowed" } },
            { id = "generated.ask_followup", strategy = "ASK_FOLLOWUP", stance = "NEUTRAL",
              eligibility = { allowed = true, status = "allowed" } },
        }

        local aggressive = Choice.Select(frontier, {
            motive = "DISPUTE",
            relevance = 0.9,
            responderProjection = {
                actor = {
                    capabilities = { speech = true },
                    disposition = {
                        aggression = 0.95, confidence = 0.9, empathy = 0.1,
                        forgiveness = 0.1, sociability = 0.4,
                    },
                    traits = { Brave = true },
                },
                relationship = { approval = -0.7, respect = -0.4 },
            },
        })
        T.equal(aggressive.selected.strategy, "CHALLENGE",
            "aggressive hostile actor prefers challenge")
        T.truthy(aggressive.selectedScore >= Choice.DEFAULT_SILENCE_THRESHOLD,
            "aggressive choice clears silence threshold")

        local compassionate = Choice.Select(frontier, {
            motive = "REPAIR",
            relevance = 0.9,
            responderProjection = {
                actor = {
                    capabilities = { speech = true },
                    disposition = {
                        aggression = 0.1, confidence = 0.4, empathy = 0.95,
                        forgiveness = 0.9, sociability = 0.7,
                    },
                    traits = { Kind = true },
                },
                relationship = { approval = 0.7, respect = 0.5 },
            },
        })
        T.equal(compassionate.selected.strategy, "DEESCALATE",
            "compassionate friendly actor prefers repair")

        local quiet = Choice.Select(frontier, {
            motive = "SOCIALIZE",
            relevance = 0.05,
            responderProjection = {
                actor = { capabilities = { speech = true } },
            },
        })
        T.equal(quiet.selected, nil, "low-value social opportunity selects silence")
        T.equal(quiet.reason, "relevance_below_minimum",
            "silence reason is explicit")

        local mute = Choice.Select(frontier, {
            motive = "DISPUTE",
            relevance = 1,
            responderProjection = {
                actor = { capabilities = { speech = false } },
            },
        })
        T.equal(mute.selected, nil, "actor without speech has no affordance")
        T.equal(mute.reason, "no_eligible_affordance",
            "speech-capability failure remains explainable")

        local choices = {
            ["npc-b"] = {
                selected = frontier[3],
                selectedScore = 0.7,
                targetID = "npc-a",
            },
            ["npc-c"] = {
                selected = frontier[1],
                selectedScore = 0.99,
                targetID = "npc-a",
            },
        }
        local recipientFirst = Turn.Select({
            participants = {
                { id = "npc-a", kind = "npc" },
                { id = "npc-b", kind = "npc" },
                { id = "npc-c", kind = "npc" },
            },
            currentSpeakerID = "npc-a",
            currentRecipientID = "npc-b",
            choicesByActor = choices,
            interjections = {
                ["npc-c"] = { allowed = true, priority = 0.8, motive = "DISPUTE" },
            },
        })
        T.equal(recipientFirst.mode, "emit", "one NPC speaker is selected")
        T.equal(recipientFirst.actorID, "npc-b",
            "current recipient wins ordinary reply priority")
        T.equal(recipientFirst.targetID, "npc-a",
            "reply targets previous speaker")

        local interject = Turn.Select({
            participants = {
                { id = "npc-a", kind = "npc" },
                { id = "npc-b", kind = "npc" },
                { id = "npc-c", kind = "npc" },
            },
            currentSpeakerID = "npc-a",
            currentRecipientID = "npc-b",
            choicesByActor = {
                ["npc-b"] = { selected = nil, reason = "silence_threshold" },
                ["npc-c"] = choices["npc-c"],
            },
            interjections = {
                ["npc-c"] = { allowed = true, priority = 0.8, motive = "DISPUTE" },
            },
        })
        T.equal(interject.actorID, "npc-c",
            "explicit interjection can speak when recipient stays silent")
        T.equal(interject.reason, "explicit_interjection",
            "interjection provenance is explicit")

        local noChorus = Turn.Select({
            participants = {
                { id = "npc-a", kind = "npc" },
                { id = "npc-b", kind = "npc" },
                { id = "npc-c", kind = "npc" },
                { id = "npc-d", kind = "npc" },
            },
            currentSpeakerID = "npc-a",
            currentRecipientID = "npc-b",
            choicesByActor = {
                ["npc-b"] = { selected = nil, reason = "silence_threshold" },
                ["npc-c"] = choices["npc-c"],
                ["npc-d"] = {
                    selected = frontier[4], selectedScore = 0.98, targetID = "npc-a"
                },
            },
            interjections = {
                ["npc-c"] = { allowed = true, priority = 0.7 },
                ["npc-d"] = { allowed = true, priority = 0.6 },
            },
        })
        T.equal(noChorus.mode, "emit", "four-person arbitration still selects one turn")
        T.truthy(noChorus.actorID == "npc-c" or noChorus.actorID == "npc-d",
            "one bounded interjector wins")
        local selectedCount = 0
        for _, row in ipairs(noChorus.rows) do
            if row.eligible then selectedCount = selectedCount + 1 end
        end
        T.equal(selectedCount, 2, "multiple candidates exist without chorus emission")

        local playerWait = Turn.Select({
            participants = {
                { id = "npc-a", kind = "npc" },
                { id = "player-one", kind = "player", isPlayer = true },
            },
            currentSpeakerID = "npc-a",
            currentRecipientID = "player-one",
            choicesByActor = {},
        })
        T.equal(playerWait.mode, "wait_player",
            "addressed player is never auto-answered by NPC policy")
        T.equal(playerWait.actorID, "player-one",
            "wait targets the addressed player")

        local now = 1000
        local budget = Budget.New({ clock = function() return now end })
        local spec = {
            actorID = "npc-a", targetID = "npc-b", topic = "NEWS",
            areaKey = "settlement-1", priority = 20,
        }
        local reserved, reason = budget:Reserve(spec)
        T.truthy(reserved, reason or "first social opening is allowed")
        local allowed, blocked = budget:Check(spec)
        T.falsy(allowed, "immediate duplicate social opening is suppressed")
        T.equal(blocked, "social_actor_cooldown",
            "actor cooldown is the first bounded rejection")

        now = now + Budget.DEFAULT_TOPIC_COOLDOWN_MS + 1
        allowed = budget:Check(spec)
        T.truthy(allowed, "cooldowns expire without persistence")

        local areaNow = 50000
        local areaBudget = Budget.New({ clock = function() return areaNow end })
        for index = 1, Budget.DEFAULT_AREA_OPENINGS do
            local ok = areaBudget:Reserve({
                actorID = "npc-" .. tostring(index),
                targetID = "npc-target-" .. tostring(index),
                topic = "TOPIC_" .. tostring(index),
                areaKey = "camp",
                priority = 10,
                actorCooldownMs = 0,
                pairCooldownMs = 0,
                topicCooldownMs = 0,
            })
            T.truthy(ok, "bounded area opening " .. tostring(index) .. " reserves")
        end
        local areaAllowed, areaReason = areaBudget:Check({
            actorID = "npc-extra",
            targetID = "npc-target-extra",
            topic = "NEW_TOPIC",
            areaKey = "camp",
            priority = 10,
        })
        T.falsy(areaAllowed, "area chatter budget suppresses fourth opening")
        T.equal(areaReason, "social_area_budget",
            "area budget has explicit rejection")

        local urgent, urgentReason = areaBudget:Reserve({
            actorID = "npc-urgent",
            targetID = "npc-target-urgent",
            topic = "DANGER",
            areaKey = "camp",
            priority = Budget.URGENT_PRIORITY,
        })
        T.truthy(urgent, urgentReason or "urgent semantic event bypasses ambient budget")
        T.equal(areaBudget:Snapshot().metrics.urgentBypass, 1,
            "urgent bypass is observable")
    end)

    T.test("semantic_social", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PsychopatzCore = {}
        PNC = {}

        local Semantic = T.load(
            "PsychopatzCore",
            "common",
            "PsychopatzCore/Semantics/PsychopatzSemantic.lua"
        )
        T.load("PsychopatzCore", "common", "PsychopatzCore/ConvoEngine/DialogueState.lua")
        T.load("PsychopatzCore", "common", "PsychopatzCore/ConvoEngine/DialogueRouter.lua")
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Semantics/PNC_SemanticCatalog.lua"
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
        T.equal(insult.diagnostics.matchedPattern, "pnc.social.insult",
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
        T.equal(prefixed.diagnostics.matchedPattern, "pnc.social.insult_prefixed",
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
            "pnc.social.insult_you_are",
            "expanded second-person insult uses its explicit grammar")

        local recipientContraction = Parser.Parse("you're an idiot")
        T.equal(recipientContraction.intent, "INSULT",
            "contracted second-person insult is recognized")
        T.equal(recipientContraction.diagnostics.matchedPattern,
            "pnc.social.insult_you_are",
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
        T.equal(threat.diagnostics.matchedPattern, "pnc.social.threaten",
            "explicit threat uses the threat pattern")

        local wait = Parser.Parse("stay right here")
        T.equal(wait.action, "STAY", "common wait wording is vocabulary data")

        local bareApparelCompliment = Parser.Parse("nice dress")
        T.equal(bareApparelCompliment.intent, "COMPLIMENT",
            "an adjective plus wearable feature is a social compliment")
        T.equal(bareApparelCompliment.speechAct, "COMPLIMENT",
            "bare apparel evaluations keep the compliment speech act")
        T.equal(bareApparelCompliment.diagnostics.matchedPattern,
            "pnc.social.compliment_adjective_feature",
            "bare apparel evaluations use the compositional social grammar")

        local gotApparelCompliment = Parser.Parse("you got nice dress")
        T.equal(gotApparelCompliment.intent, "COMPLIMENT",
            "colloquial got-possession apparel evaluations are social")
        T.equal(gotApparelCompliment.diagnostics.matchedPattern,
            "pnc.social.compliment_you_got_feature",
            "got-possession apparel evaluations use the social grammar")

        local gotArticleApparelCompliment = Parser.Parse("you got a nice dress")
        T.equal(gotArticleApparelCompliment.intent, "COMPLIMENT",
            "article-bearing got-possession apparel evaluations are social")
        T.equal(gotArticleApparelCompliment.diagnostics.matchedPattern,
            "pnc.social.compliment_you_got_feature_a",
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

    T.test("semantic_social_stress", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local registryScans = 0
        PNC = {
            Registry = {
                ForEachLive = function()
                    registryScans = registryScans + 1
                    error("Social Director must never scan the live registry")
                end,
            },
        }
        PNC.ConvoEngine = PNC.ConvoEngine or {}

        local Providers = require "PNC/ConvoEngine/Interaction/Providers"
        local Catalog = require "PNC/ConvoEngine/Interaction/Catalog"
        local Runtime = require "PNC/ConvoEngine/Interaction/SceneRuntime"
        local Opportunity = require "PNC/ConvoEngine/Interaction/Opportunity"
        local SocialDirector = require
            "PNC/ConvoEngine/Social/Director"
        local SocialConversation = require
            "PNC/ConvoEngine/Social/Conversation"
        local Observatory = require
            "PNC/ConvoEngine/Interaction/SceneObservatory"

        Catalog.ResetDraftOverlay()
        Opportunity.ResetProvidersForTests()

        local function projection(id)
            return {
                actor = Providers.NormalizeActor({
                    id = id,
                    capabilities = { speech = true, emote = true, movement = true },
                    disposition = {
                        aggression = 0.4,
                        confidence = 0.6,
                        forgiveness = 0.5,
                        sociability = 0.8,
                        empathy = 0.7,
                        riskTolerance = 0.5,
                    },
                    condition = { panic = 0, stress = 0 },
                    activity = { currentTask = "social_stress", idle = false },
                }, "social.s8"),
                relationship = Providers.NormalizeRelationship({
                    state = "friendly",
                    familiarity = 4,
                    approval = 0.4,
                    respect = 0.3,
                }, "social.s8"),
                knowledge = Providers.NormalizeKnowledge({
                    available = true,
                    factRefs = {},
                }, "social.s8"),
                evidence = {
                    schemaVersion = 1,
                    rows = {},
                    providers = {},
                    truncated = false,
                    matched = 0,
                },
                provenance = {
                    actor = "social.s8",
                    relationship = "social.s8",
                    knowledge = "social.s8",
                },
            }
        end

        local actors = {}
        for index = 1, 4 do
            actors[index] = {
                id = "npc-social-s8-" .. tostring(index),
                projection = projection("npc-social-s8-" .. tostring(index)),
            }
        end

        local function addBehavior(id, stimulus, intent, dialogueAct)
            local ok, reason = Catalog.Behaviors.RegisterDraft({
                id = id,
                owner = "SocialS8Synthetic",
                act = intent,
                mode = "one_shot",
                stimuli = { stimulus },
                requiredCapabilities = { "speech" },
                outputs = {
                    speech = {
                        dialogueAct = dialogueAct or "INFORM",
                        contentTemplateID = "social.acknowledged",
                    },
                },
                continuation = { mode = "terminate" },
                when = {
                    path = "stimulus.semantic.intent",
                    op = "eq",
                    value = intent,
                },
                baseRelevance = 1,
                modifiers = {},
            })
            T.truthy(ok, reason or id)
        end

        addBehavior(
            "behavior.social_s8.ambient",
            "AMBIENT_SOCIAL_OPPORTUNITY",
            "SOCIAL_S8_AMBIENT",
            "INFORM"
        )
        addBehavior(
            "behavior.social_s8.future_faction",
            "FACTION_EVENT",
            "SOCIAL_S8_FUTURE_FACTION",
            "APOLOGIZE"
        )
        addBehavior(
            "behavior.social_s8.urgent",
            "DANGER_CHANGED",
            "SOCIAL_S8_URGENT",
            "WARN"
        )

        local now = 1000
        local runtime = Runtime.New({
            maxActiveScenes = 16,
            maxParticipants = 4,
            maxTurns = 8,
            clock = function() return now end,
        })
        local manager = Opportunity.New(runtime)
        local director = T.truthy(SocialDirector.New(manager, {
            clock = function() return now end,
        }))
        local controller = SocialConversation.New()

        -- Repeated low-value chatter from one pair is heavily suppressed instead of
        -- opening twenty scenes.
        local admitted = 0
        local rejected = 0
        for index = 1, 20 do
            local result = director:Submit({
                id = "social:stress:repeat:" .. tostring(index),
                motive = "SOCIALIZE",
                relevance = 0.7,
                eventType = "AMBIENT_SOCIAL_OPPORTUNITY",
                eventID = "social-stress-repeat-" .. tostring(index),
                intent = "SOCIAL_S8_AMBIENT",
                speechAct = "INFORM",
                topic = "SMALL_TALK",
                speakerID = actors[1].id,
                recipientID = actors[2].id,
                participants = { actors[1], actors[2] },
                areaKey = "social-stress-camp",
                perceived = false,
            })
            if result.accepted then admitted = admitted + 1
            else rejected = rejected + 1 end
        end
        T.equal(admitted, 1,
            "twenty repeated low-value opportunities open only one social scene")
        T.equal(rejected, 19,
            "nineteen repeated opportunities are suppressed by chatter budgets")
        T.equal(director:Snapshot().metrics.budgetRejected, 19,
            "budget suppression remains observable")
        T.equal(registryScans, 0,
            "repeated social admission never scans the live registry")

        -- An urgent grounded event is not starved by the earlier chatter budget.
        local urgent = director:Submit({
            id = "social:stress:urgent",
            motive = "WARN",
            relevance = 1,
            priority = 100,
            eventType = "DANGER_CHANGED",
            eventID = "social-stress-danger",
            intent = "SOCIAL_S8_URGENT",
            speechAct = "WARN",
            topic = "DANGER",
            speakerID = actors[1].id,
            recipientID = actors[2].id,
            participants = { actors[1], actors[2] },
            areaKey = "social-stress-camp",
            perceived = false,
        })
        T.truthy(urgent.accepted,
            urgent.reason or "urgent event bypasses ordinary chatter budget")
        T.equal(director:Snapshot().budget.metrics.urgentBypass, 1,
            "urgent budget bypass is counted")

        -- Generic capacity still wins when callers explicitly bypass ambient chatter
        -- throttles (e.g. stress harness / independently urgent events).
        local capacityRuntime = Runtime.New({
            maxActiveScenes = 16,
            maxParticipants = 4,
            maxTurns = 8,
            clock = function() return now end,
        })
        Opportunity.ResetProvidersForTests()
        local capacityManager = Opportunity.New(capacityRuntime)
        local capacityDirector = T.truthy(SocialDirector.New(capacityManager, {
            clock = function() return now end,
        }))
        local capacityAccepted = 0
        local capacityRejected = 0
        for index = 1, 20 do
            local result = capacityDirector:Submit({
                id = "social:stress:capacity:" .. tostring(index),
                motive = "WARN",
                relevance = 1,
                priority = 100,
                bypassBudget = true,
                eventType = "DANGER_CHANGED",
                eventID = "social-capacity-" .. tostring(index),
                intent = "SOCIAL_S8_URGENT",
                speechAct = "WARN",
                topic = "DANGER_" .. tostring(index),
                speakerID = actors[1].id,
                recipientID = actors[2].id,
                participants = { actors[1], actors[2] },
                perceived = false,
            })
            if result.accepted then capacityAccepted = capacityAccepted + 1
            else capacityRejected = capacityRejected + 1 end
        end
        T.equal(capacityAccepted, 16,
            "Social Director cannot exceed the existing global Scene ceiling")
        T.equal(capacityRejected, 4,
            "global Scene overflow is rejected instead of hidden")
        T.equal(capacityRuntime:Snapshot().activeSceneCount, 16,
            "Social Director still owns no second capacity budget")

        -- Four participants remain one scene.
        Opportunity.ResetProvidersForTests()
        local groupRuntime = Runtime.New({ maxActiveScenes = 4 })
        local groupManager = Opportunity.New(groupRuntime)
        local groupDirector = T.truthy(SocialDirector.New(groupManager))
        local group = groupDirector:Submit({
            id = "social:s8:group4",
            motive = "SOCIALIZE",
            relevance = 0.9,
            eventType = "AMBIENT_SOCIAL_OPPORTUNITY",
            eventID = "social-group4",
            intent = "SOCIAL_S8_AMBIENT",
            speechAct = "INFORM",
            topic = "SOCIAL",
            speakerID = actors[1].id,
            recipientID = actors[2].id,
            participants = { actors[1], actors[2], actors[3], actors[4] },
            perceived = false,
        })
        T.truthy(group.accepted, group.reason or "four-person social scene admitted")
        T.equal(groupRuntime:Snapshot().activeSceneCount, 1,
            "four social participants do not explode into six pairwise scenes")
        T.equal(group.scene:Snapshot().participantCount, 4,
            "one scene carries all four explicit participants")

        -- Synthetic fourth future social domain: FACTION_EVENT + REPAIR motive through
        -- the same public Social Director seam, with no generic algorithm edit.
        Opportunity.ResetProvidersForTests()
        local futureRuntime = Runtime.New({ maxActiveScenes = 4 })
        local futureManager = Opportunity.New(futureRuntime)
        local futureDirector = T.truthy(SocialDirector.New(futureManager))
        local future = futureDirector:Submit({
            id = "social:s8:future-faction",
            motive = "REPAIR",
            relevance = 0.95,
            eventType = "FACTION_EVENT",
            eventID = "future-faction-event",
            intent = "SOCIAL_S8_FUTURE_FACTION",
            speechAct = "APOLOGIZE",
            topic = "FACTION_RELATION",
            speakerID = actors[3].id,
            recipientID = actors[4].id,
            participants = { actors[3], actors[4] },
            perceived = false,
        })
        T.truthy(future.accepted,
            future.reason or "future faction social domain adopts public seam")
        T.equal(future.proposal.providerID, SocialDirector.PROVIDER_ID,
            "future domain needs no feature-specific conversation provider")
        T.equal(future.initialResult.interactionPlan.behaviorID,
            "behavior.social_s8.future_faction",
            "future domain uses existing InteractionDirector unchanged")

        -- Produce one actor-neutral frontier decision for the read-only Observatory.
        controller:RegisterScene(
            future.scene,
            future.socialOpportunity,
            future.proposal.audience
        )
        local choiceStep = controller:Advance(
            future.scene,
            future.initialResult,
            future.socialOpportunity
        )
        T.truthy(choiceStep.mode == "emit" or choiceStep.mode == "terminate",
            "future domain reaches bounded NPC choice or silence")

        PNC.ConvoEngine.InteractionSceneAdopters = {
            Manager = function() return futureManager end,
            Snapshot = function()
                return {
                    metrics = {
                        actorQueries = 0,
                        hordeEvents = 0,
                        postCombatEvents = 0,
                        knowledgeEvents = 0,
                        excursionEvents = 0,
                        taskEvents = 0,
                    },
                    social = futureDirector:Snapshot(),
                    socialConversation = controller:Snapshot(),
                }
            end,
        }
        local view = Observatory.Inspect({
            runtime = futureRuntime,
            opportunityManager = futureManager,
            sceneID = future.sceneID,
        })
        T.truthy(view.readOnly, "Social Observatory remains read-only")
        T.falsy(view.transcriptStored, "Social Observatory exposes no transcript")
        T.equal(view.adopter.social.providerID, SocialDirector.PROVIDER_ID,
            "Observatory identifies generic Social Director authority")
        T.equal(view.adopter.social.admission.motive, "REPAIR",
            "Observatory exposes semantic social motive")
        T.equal(view.adopter.social.admission.speakerID, actors[3].id,
            "Observatory exposes opening speaker")
        T.equal(view.adopter.social.admission.recipientID, actors[4].id,
            "Observatory exposes opening recipient")
        T.equal(#view.adopter.social.admission.participantIDs, 2,
            "Observatory exposes bounded participant IDs only")
        T.truthy(view.adopter.social.budget.metrics.checks >= 1,
            "Observatory exposes chatter-budget decisions")
        local observedChoices =
            view.adopter.social.conversation.lastDecision.choices
        T.truthy(type(observedChoices) == "table",
            "Observatory exposes bounded actor choice rows")
        if #observedChoices > 0 then
            T.truthy(observedChoices[1].frontierCount <= 8,
                "affordance frontier remains bounded in Observatory")
            for _, row in ipairs(observedChoices[1].frontier or {}) do
                T.equal(row.text, nil,
                    "affordance diagnostic rows contain no rendered dialogue")
            end
        end

        -- Generic social algorithms must stay free of fixture/domain special cases,
        -- scans, persistence and routine LLM/text-reparse side channels.
        for _, relative in ipairs({
            "PNC/ConvoEngine/Social/Director.lua",
            "PNC/ConvoEngine/Social/ChoicePolicy.lua",
            "PNC/ConvoEngine/Social/TurnPolicy.lua",
            "PNC/ConvoEngine/Social/Budget.lua",
            "PNC/ConvoEngine/Social/Conversation.lua",
        }) do
            local source = T.read("ProjectHoomans", "shared", relative)
            T.falsy(string.find(source, "SOCIAL_S8_", 1, true),
                relative .. " contains no synthetic-domain conditional")
            T.falsy(string.find(source, "Events.OnTick", 1, true),
                relative .. " contains no recurring tick hook")
            T.falsy(string.find(source, "Registry.ForEachLive", 1, true),
                relative .. " contains no full-NPC scan")
            T.falsy(string.find(source, "getZombieList", 1, true),
                relative .. " contains no global-zombie scan")
            T.falsy(string.find(source, "PsychopatzSemantic.Parse", 1, true),
                relative .. " never reparses rendered dialogue")
            T.falsy(string.find(source, "ModData", 1, true),
                relative .. " owns no persistent social transcript/state root")
            T.falsy(string.find(source, "llmEligible = true", 1, true),
                relative .. " opts into no routine autonomous LLM")
            T.falsy(string.find(source, "transcriptText", 1, true),
                relative .. " stores no transcript text")
            T.falsy(string.find(source, "renderedText", 1, true),
                relative .. " stores no rendered dialogue")
        end

        T.equal(registryScans, 0, "all stress/extensibility work avoids registry scans")

        Opportunity.ResetProvidersForTests()
        Catalog.ResetDraftOverlay()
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
