-- Phase C1 real-runtime verification: single paced-turn queue in DialogueBeats for
-- CombatTargetCallouts ally replies + SceneAdopters Steps 2-3 (with live death/combat abort),
-- and bubble-scoped floor isolation for combat callouts across SP loopback and Dedicated MP.
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

local function setupRealC1Stack(topology)
    T.addPackagePaths()

    local isSrv = topology == "mp_server"
    isServer = function() return isSrv end
    isClient = function() return false end

    local clockMs = 300000
    getTimeInMillis = function() return clockMs end
    getTimestampMs = function() return clockMs end
    getGameTime = function()
        return { getWorldAgeHours = function() return 48.0 end }
    end

    local players = {}
    local sentCommands = {}

    getOnlinePlayers = function()
        return {
            size = function() return #players end,
            get = function(_, idx) return players[idx + 1] end,
        }
    end
    getNumActivePlayers = function() return #players end
    getSpecificPlayer = function(idx) return players[(idx or 0) + 1] end
    getPlayer = function() return players[1] end

    sendServerCommand = function(player, modId, cmd, args)
        sentCommands[#sentCommands + 1] = { mode = "mp_socket", player = player, modId = modId, cmd = cmd, args = args }
    end
    Events = Events or {}
    Events.OnInitGlobalModData = Events.OnInitGlobalModData or { Add = function() end }
    triggerEvent = function(evName, modId, cmd, args)
        if evName == "OnServerCommand" then
            sentCommands[#sentCommands + 1] = { mode = "sp_loopback", modId = modId, cmd = cmd, args = args }
        end
    end

    local resetModules = {
        "PsychopatzCore/Runtime/PC_RuntimeRole",
        "PsychopatzCore/Runtime/PC_Players",
        "PsychopatzCore/Runtime/PC_Transport",
        "PsychopatzCore/Events/PC_TickBus",
        "PNC/Core/Base/PNC_Core",
        "PNC/Core/Networking/PNC_Network",
        "PNC/Core/Networking/PNC_Network_Server/PNC_Network_Server_Social",
        "PNC/Semantics/PNC_SemanticSpeechTransport_Resolve",
        "PNC/Semantics/PNC_SemanticSpeechTransport",
        "PNC/Semantics/PNC_SemanticDialogueBeats",
        "PNC/Semantics/PNC_SemanticCombatTargetCallouts_AllyReplies",
        "PNC/ConvoEngine/Interaction/SceneAdopters",
    }
    for i = 1, #resetModules do package.loaded[resetModules[i]] = nil end

    require("PsychopatzCore/Collections/PC_Util")
    require("PsychopatzCore/Events/PC_TickBus")
    require("PsychopatzCore/Runtime/PC_RuntimeRole")
    require("PsychopatzCore/Runtime/PC_Players")
    local PCTransport = require("PsychopatzCore/Runtime/PC_Transport")

    require("PNC/Core/Base/PNC_Constants")
    require("PNC/Core/Base/PNC_Core")
    require("PNC/Core/Networking/PNC_Network")
    require("PNC/Core/Networking/PNC_Network_Server/PNC_Network_Server_Social")
    require("PNC/ConvoEngine/TokenFormatter")
    require("PNC/ConvoEngine/Lexicon")
    require("PNC/ConvoEngine/GrammarJoin")
    require("PNC/ConvoEngine/Social/Reaction")

    local Beats = require("PNC/Semantics/PNC_SemanticDialogueBeats")
    local Callouts = require("PNC/Semantics/PNC_SemanticCombatTargetCallouts_AllyReplies")
    local Adopters = require("PNC/ConvoEngine/Interaction/SceneAdopters")

    Beats.ResetRuntime()
    Callouts.ResetRuntime()
    Adopters.ResetForTests()

    return {
        Beats = Beats,
        Callouts = Callouts,
        Adopters = Adopters,
        players = players,
        sentCommands = sentCommands,
        getClock = function() return clockMs end,
        advanceClock = function(d) clockMs = clockMs + d end,
        flushLoopback = function()
            if PCTransport and type(PCTransport.FlushLoopback) == "function" then
                PCTransport.FlushLoopback()
            elseif PsychopatzCore and PsychopatzCore.TickBus and type(PsychopatzCore.TickBus.Tick) == "function" then
                PsychopatzCore.TickBus.Tick(clockMs)
            end
        end,
    }
end

local function makePlayer(id, x, y, z)
    return {
        getOnlineID = function() return id end,
        getUsername = function() return "player_" .. tostring(id) end,
        getX = function() return x end,
        getY = function() return y end,
        getZ = function() return z end,
        isDead = function() return false end,
        isLocalPlayer = function() return not isServer() end,
        getCurrentSquare = function() return nil end,
    }
end

T.suite("conversation_director.single_queue_and_unified_transport", function()
    T.test("ally_replies_and_scene_steps_share_dialogue_beats_queue_sp_and_mp", function()
        for _, topology in ipairs({ "sp_loopback", "mp_server" }) do
            local env = setupRealC1Stack(topology)
            local Beats = env.Beats
            local Callouts = env.Callouts
            local Adopters = env.Adopters

            env.players[1] = makePlayer(1, 100, 100, 0)
            local ally = { id = "npc_ally_1", name = "Glenn", x = 102, y = 100, z = 0, alive = true, runtime = { target = { id = "z1" } } }
            local caller = { id = "npc_caller_1", name = "Rick", x = 103, y = 100, z = 0, alive = true }

            -- 1. CombatTargetCallouts ally reply schedules into DialogueBeats.PendingTurns (zero duplicate queue)
            local queued = Callouts.EnqueueCustomReply({
                speaker = ally,
                addressee = caller,
                now = env.getClock(),
                delayMs = 600,
                eventRef = "c1_ally_" .. topology,
                threadID = "c1_ally_" .. topology,
            })
            assert(queued == 1, topology .. ": EnqueueCustomReply must queue 1 reply")
            assert(#Callouts.PendingReplies == 0, topology .. ": legacy Callouts.PendingReplies must stay empty")
            assert(Beats.CountPendingByTag("ally_reply") == 1, topology .. ": ally_reply must live in DialogueBeats queue")
            assert(Beats.PendingCount >= 1, topology .. ": Beats.PendingCount must reflect ally_reply")

            -- Drains via Beats.Pump(now) even while ally is in active combat (allowInCombat = true)
            env.advanceClock(700)
            local fired = Beats.Pump(env.getClock())
            assert(fired >= 1, topology .. ": Beats.Pump(now) must drain combat ally reply")
            assert(Beats.CountPendingByTag("ally_reply") == 0, topology .. ": ally_reply drained")

            -- 2. SceneAdopters multi-step social scene schedules into DialogueBeats and aborts on speaker death
            local Providers = require("PNC/ConvoEngine/Interaction/Providers")
            local Catalog = require("PNC/ConvoEngine/Interaction/Catalog")
            local SocialDirector = require("PNC/ConvoEngine/Social/Director")
            Catalog.ResetDraftOverlay()
            local regOk, regErr = Catalog.Behaviors.RegisterDraft({
                id = "behavior.test.single_queue_social",
                owner = "SingleQueueTest",
                act = "ACKNOWLEDGE",
                mode = "one_shot",
                stimuli = { "AMBIENT_SOCIAL_OPPORTUNITY", "NPC_SEMANTIC_ACT" },
                requiredCapabilities = { "speech" },
                outputs = {
                    speech = { dialogueAct = "ACKNOWLEDGE", contentTemplateID = "social.acknowledged" },
                },
                continuation = { mode = "emit", target = "source", expectedResponse = "ANSWER_OR_ACK" },
                baseRelevance = 1,
                modifiers = {},
            })
            assert(regOk == true, topology .. ": RegisterDraft must succeed: " .. tostring(regErr))
            SocialDirector.RegisterProvider()

            local function makeProjection(id)
                return {
                    actor = Providers.NormalizeActor({
                        id = id,
                        capabilities = { speech = true, emote = true, movement = true },
                        disposition = { aggression = 0.4, confidence = 0.5, forgiveness = 0.5, sociability = 0.6, empathy = 0.5, riskTolerance = 0.5 },
                        condition = { panic = 0, stress = 0 },
                        activity = { currentTask = "idle", idle = true },
                    }, "single.queue.test"),
                    relationship = Providers.NormalizeRelationship({ state = "neutral", familiarity = 2, approval = 0, respect = 0 }, "single.queue.test"),
                    knowledge = Providers.NormalizeKnowledge({ available = true, factRefs = {} }, "single.queue.test"),
                    evidence = { schemaVersion = 1, rows = {}, providers = {}, truncated = false, matched = 0 },
                    provenance = { actor = "single.queue.test", relationship = "single.queue.test", knowledge = "single.queue.test" },
                }
            end

            require("PNC/Core/Registry/PNC_Registry")
            local npcA = { id = "npc_sa", kind = "npc", name = "Alice", x = 101, y = 100, z = 0, alive = true, projection = makeProjection("npc_sa") }
            local npcB = { id = "npc_sb", kind = "npc", name = "Bob", x = 102, y = 100, z = 0, alive = true, projection = makeProjection("npc_sb") }
            local npcC = { id = "npc_sc", kind = "npc", name = "Cara", x = 103, y = 100, z = 0, alive = true, projection = makeProjection("npc_sc") }
            PNC.Registry.AddRecord(npcA)
            PNC.Registry.AddRecord(npcB)
            PNC.Registry.AddRecord(npcC)
            local okSub, subReason = Adopters.SubmitSocial({
                id = "c1-scene-" .. topology,
                motive = "SOCIALIZE",
                relevance = 0.9,
                priority = 55,
                eventType = "AMBIENT_SOCIAL_OPPORTUNITY",
                eventID = "ev-c1-" .. topology,
                intent = "SOCIAL_TEST_SINGLE_QUEUE",
                speechAct = "INFORM",
                topic = "NEWS",
                speakerID = "npc_sa",
                recipientID = "npc_sb",
                participants = { npcA, npcB, npcC },
                audience = {
                    { actorID = "npc_sa", kind = "npc" },
                    { actorID = "npc_sb", kind = "npc" },
                    { actorID = "npc_sc", kind = "npc" },
                },
                areaKey = "camp-c1-" .. topology,
                perceived = false,
                maxTurns = 3,
                at = env.getClock(),
                maxSocialSteps = 3,
            })
            assert(okSub == true, topology .. ": SubmitSocial must succeed, got reason=" .. tostring(subReason))
            assert(Adopters.PendingStepCount() > 0, topology .. ": SceneAdopters must queue follow-up steps into DialogueBeats")
            assert(Adopters.PendingStepCount() == Beats.CountPendingByTag("scene_step"),
                topology .. ": Adopters.PendingStepCount must delegate to DialogueBeats scene_step tag")

            -- Kill speakers mid-scene -> Beats.Pump must drop dead-speaker scene steps cleanly
            npcA.alive = false
            npcB.alive = false
            npcC.alive = false
            env.advanceClock(10000)
            local firedDead = Beats.Pump(env.getClock())
            assert(firedDead == 0, topology .. ": dead speakers must not fire SceneAdopters steps")
            assert(Adopters.PendingStepCount() == 0, topology .. ": dead-speaker scene steps cleaned up")

            -- 2b. Fatal ShockingEvent near a non-combat SceneAdopters participant cancels pending scene_step turns
            Adopters.ResetForTests()
            local npcD = { id = "npc_sd", kind = "npc", name = "Dave", x = 101, y = 100, z = 0, alive = true, projection = makeProjection("npc_sd") }
            local npcE = { id = "npc_se", kind = "npc", name = "Eve", x = 102, y = 100, z = 0, alive = true, projection = makeProjection("npc_se") }
            local npcF = { id = "npc_sf", kind = "npc", name = "Frank", x = 103, y = 100, z = 0, alive = true, projection = makeProjection("npc_sf") }
            PNC.Registry.AddRecord(npcD)
            PNC.Registry.AddRecord(npcE)
            PNC.Registry.AddRecord(npcF)
            local okShockSub, shockSubReason = Adopters.SubmitSocial({
                id = "c5r1-shock-scene-" .. topology,
                motive = "SOCIALIZE",
                relevance = 0.9,
                priority = 55,
                eventType = "AMBIENT_SOCIAL_OPPORTUNITY",
                eventID = "ev-c5r1-shock-" .. topology,
                intent = "SOCIAL_TEST_SINGLE_QUEUE",
                speechAct = "INFORM",
                topic = "SUPPLIES",
                speakerID = "npc_sd",
                recipientID = "npc_se",
                participants = { npcD, npcE, npcF },
                audience = {
                    { actorID = "npc_sd", kind = "npc" },
                    { actorID = "npc_se", kind = "npc" },
                    { actorID = "npc_sf", kind = "npc" },
                },
                areaKey = "camp-shock-" .. topology,
                perceived = false,
                maxTurns = 3,
                at = env.getClock(),
                maxSocialSteps = 3,
            })
            assert(okShockSub == true, topology .. ": shock SubmitSocial must succeed, got " .. tostring(shockSubReason))
            assert(Adopters.PendingStepCount() > 0, topology .. ": shock scene must queue scene_step entries")
            local shockAffected = Beats.HandleShockingEvent({
                x = 101, y = 100, z = 0, radius = 15, fatal = true, severity = "critical", eventType = "explosion",
            }, env.getClock())
            assert(shockAffected >= 1, topology .. ": fatal shock must affect standalone SceneAdopters entries")
            assert(Adopters.PendingStepCount() == 0 and Beats.CountPendingByTag("scene_step") == 0,
                topology .. ": fatal shock must cancel pending SceneAdopters scene_step turns cleanly")

            -- 3. Bubble-scoped floor isolation for combat callouts
            local bA = Beats.ResolveBubbleKey(100, 100)
            local bB = Beats.ResolveBubbleKey(900, 900)
            Beats.NotifyExternalSpeech(env.getClock(), 1500, 100, 100)
            assert((Beats.FloorByBubble[bA] or 0) > env.getClock(), topology .. ": Bubble A floor reserved")
            assert((Beats.FloorByBubble[bB] or 0) == 0, topology .. ": Bubble B floor must remain untouched")
        end
    end)

    T.test("combat_banter_arbiter_delegates_to_conversation_director_and_traces_audit", function()
        local env = setupRealC1Stack("sp_loopback")
        local Beats = env.Beats
        local Director = require("PNC/Semantics/PNC_ConversationDirector")
        local Arbiter = require("PNC/ConvoEngine/CombatBanterArbiter")
        Director.ResetRuntime()
        Beats.ResetAuditRuntime()

        -- CombatBanterArbiter is a zero-state facade (no duplicated Streams/Speakers/Families/Teams maps)
        assert(Arbiter.Streams == nil and Arbiter.Speakers == nil and Arbiter.Families == nil and Arbiter.Teams == nil,
            "CombatBanterArbiter must not hold duplicated state maps")

        -- Zero audit trace overhead when BeatsAuditEnabled ~= true
        require("PNC/Core/Diagnostics/PNC_PerformanceScalingDiagnostics")
        local diag = PNC.PerformanceScalingDiagnostics
        diag.BeatsAuditEnabled = false
        local ok1, reason1 = Arbiter.Reserve({
            streamKey = "combat:c3:stream1",
            now = env.getClock(),
            cooldownMs = 5000,
            speakerID = "npc_c3_1",
            audienceKey = "p1",
            family = "combat_kill_self",
            priority = 60,
        })
        assert(ok1 == true and reason1 == "speak", "first combat reservation must succeed")
        assert(#Beats.GetDecisionTraces(10) == 0, "no audit traces written when BeatsAuditEnabled is false")

        -- When BeatsAuditEnabled == true, suppression emits structured BeatsAudit trace
        diag.BeatsAuditEnabled = true
        local ok2, reason2 = Arbiter.Reserve({
            streamKey = "combat:c3:stream1",
            now = env.getClock() + 500,
            cooldownMs = 5000,
            speakerID = "npc_c3_2",
            audienceKey = "p1",
            family = "combat_kill_self",
            priority = 60,
        })
        assert(ok2 == false and reason2 == "stream_cooldown", "stream cooldown must suppress rapid repeat")
        local traces = Beats.GetDecisionTraces(10)
        assert(#traces >= 1 and traces[1].dropReason == "stream_cooldown",
            "ConversationDirector combat arbiter must emit BeatsAudit trace on suppression when Audit ON")
        local snap = Director.CombatArbiterSnapshot(8)
        assert(snap.decisionSequence >= 2, "ConversationDirector owns the combat arbiter snapshot")

        -- Combat admission feeds ConversationDirector's 15s ambient recent-speaker penalty
        local _, resRecent = Director.EvaluateCandidate({
            scopeKey = "recency_check",
            topic = "group_banter:road",
            speaker = { id = "npc_c3_1" },
            salience = 60,
            silenceThreshold = 0,
            deterministic = true,
            markOnAdmit = false,
            now = env.getClock() + 1000,
        })
        local _, resFresh = Director.EvaluateCandidate({
            scopeKey = "recency_check",
            topic = "group_banter:road",
            speaker = { id = "npc_c3_fresh" },
            salience = 60,
            silenceThreshold = 0,
            deterministic = true,
            markOnAdmit = false,
            now = env.getClock() + 1000,
        })
        assert(type(resRecent) == "table" and type(resFresh) == "table"
            and tonumber(resRecent.score) < tonumber(resFresh.score),
            "admitted combat speaker must incur ConversationDirector recent-speaker penalty ("
            .. tostring(resRecent and resRecent.score) .. " vs " .. tostring(resFresh and resFresh.score) .. ")")
        diag.BeatsAuditEnabled = false
    end)
end)

return T.finish("conversation_director.single_queue_and_unified_transport")
