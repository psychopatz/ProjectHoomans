-- Phase B2 real-runtime verification: turn-by-turn paced beat runner, bubble-scoped speech floors,
-- combat abort -> StoryRecall interruption, non-fatal shock pause/resume, recent-realization LRU,
-- and StreetInteraction .convo delivery across SP loopback and Dedicated MP.
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

local function setupRealStack(topology)
    T.addPackagePaths()

    local isSrv = topology == "mp_server"
    isServer = function() return isSrv end
    isClient = function() return false end

    local clockMs = 100000
    getTimeInMillis = function() return clockMs end
    getTimestampMs = function() return clockMs end
    getGameTime = function()
        return { getWorldAgeHours = function() return 36.0 end }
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
        sentCommands[#sentCommands + 1] = {
            mode = "mp_socket",
            player = player,
            modId = modId,
            cmd = cmd,
            args = args,
        }
    end

    Events = Events or {}
    local serverCmdHandlers = {}
    Events.OnServerCommand = {
        Add = function(fn) serverCmdHandlers[#serverCmdHandlers + 1] = fn end,
    }
    triggerEvent = function(evName, modId, cmd, args)
        if evName == "OnServerCommand" then
            sentCommands[#sentCommands + 1] = {
                mode = "sp_loopback",
                modId = modId,
                cmd = cmd,
                args = args,
            }
            for i = 1, #serverCmdHandlers do
                serverCmdHandlers[i](modId, cmd, args)
            end
        end
    end

    local resetModules = {
        "PsychopatzCore/Runtime/PC_RuntimeRole",
        "PsychopatzCore/Runtime/PC_Players",
        "PsychopatzCore/Runtime/PC_Transport",
        "PsychopatzCore/Events/PC_TickBus",
        "PNC/Core/Base/PNC_Core",
        "PNC/Core/Networking/PNC_Network_Core",
        "PNC/Core/Networking/PNC_Network_Server/PNC_Network_Server_Social",
        "PNC/Semantics/PNC_SemanticSpeechTransport_Resolve",
        "PNC/Semantics/PNC_SemanticSpeechTransport",
        "PNC/Semantics/PNC_SemanticDialogueBeats",
        "PNC/Semantics/PNC_ConversationDirector",
        "PNC/ConvoEngine/Social/PNC_DialogueMicroBeatDirector",
        "PNC/ConvoEngine/Social/PNC_StreetInteractionService",
    }
    for i = 1, #resetModules do
        package.loaded[resetModules[i]] = nil
    end

    require("PsychopatzCore/Collections/PC_Util")
    require("PsychopatzCore/Events/PC_TickBus")
    require("PsychopatzCore/Runtime/PC_RuntimeRole")
    require("PsychopatzCore/Runtime/PC_Players")
    local PCTransport = require("PsychopatzCore/Runtime/PC_Transport")

    require("PNC/Core/Base/PNC_Core")
    require("PNC/Core/Networking/PNC_Network_Core")
    require("PNC/Core/Networking/PNC_Network_Server/PNC_Network_Server_Social")
    require("PNC/ConvoEngine/TokenFormatter")
    require("PNC/ConvoEngine/Lexicon")
    require("PNC/ConvoEngine/GrammarJoin")
    require("PNC/ConvoEngine/SocialReactions")

    local Transport = require("PNC/Semantics/PNC_SemanticSpeechTransport")
    local Beats = require("PNC/Semantics/PNC_SemanticDialogueBeats")
    local Director = require("PNC/Semantics/PNC_ConversationDirector")
    local MicroBeat = require("PNC/ConvoEngine/Social/PNC_DialogueMicroBeatDirector")
    local Street = require("PNC/ConvoEngine/Social/PNC_StreetInteractionService")

    Transport.ResetRuntime()
    Beats.ResetRuntime()
    if type(Director.ResetRuntime) == "function" then Director.ResetRuntime() end
    if type(MicroBeat.Reset) == "function" then MicroBeat.Reset() end

    return {
        Transport = Transport,
        Beats = Beats,
        Director = Director,
        MicroBeat = MicroBeat,
        Street = Street,
        players = players,
        sentCommands = sentCommands,
        flushLoopback = function()
            if PCTransport and type(PCTransport.FlushLoopback) == "function" then
                PCTransport.FlushLoopback()
            elseif PsychopatzCore and PsychopatzCore.TickBus and type(PsychopatzCore.TickBus.Tick) == "function" then
                PsychopatzCore.TickBus.Tick(clockMs)
            end
        end,
        getClock = function() return clockMs end,
        advanceClock = function(delta) clockMs = clockMs + delta end,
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

T.suite("conversation_director.paced_runner_bubble_floor_and_street_convo", function()
    T.test("turn_by_turn_pacing_combat_abort_and_non_fatal_shock_pause", function()
        local env = setupRealStack("sp_loopback")
        local Beats = env.Beats
        local Director = env.Director

        env.players[1] = makePlayer(1, 100, 100, 0)
        local npcA = { id = "npc_a", name = "Alice", x = 102, y = 100, z = 0, alive = true }
        local npcB = { id = "npc_b", name = "Bob", x = 104, y = 100, z = 0, alive = true }
        local npcC = { id = "npc_c", name = "Cara", x = 105, y = 100, z = 0, alive = true }

        -- 1. 3-turn paced beat: only 1 pending turn at a time, advancing turn-by-turn
        local tid, ok = Beats.StartThread({
            threadID = "paced_3turn",
            groupKey = "squad_alpha",
            topic = "rain_shelter",
            opening = { speaker = npcA, addressee = npcB, eventType = "test.paced", fallback = "Sky is turning dark." },
            replies = {
                { speaker = npcB, addressee = npcA, eventType = "test.paced", fallback = "We should check the roof before it pours." },
                { speaker = npcC, addressee = npcB, eventType = "test.paced", fallback = "I already grabbed the tarps." },
            },
        }, env.getClock(), {})
        assert(ok == true and tid == "paced_3turn", "3-turn thread should start")
        env.flushLoopback()
        assert(#env.sentCommands == 1, "only turn 1 should deliver immediately")
        assert(Beats.PendingCount == 1, "only next single turn (turn 2) should be queued")

        -- Too early (+500ms): Turn 2 must NOT fire yet
        env.advanceClock(500)
        Beats.Pump(env.getClock())
        env.flushLoopback()
        assert(#env.sentCommands == 1, "turn 2 must wait for speech hold + breath gap")

        -- After hold + breath gap (+2200ms more = 2700ms): Turn 2 delivers and queues Turn 3
        env.advanceClock(2200)
        Beats.Pump(env.getClock())
        env.flushLoopback()
        assert(#env.sentCommands == 2, "turn 2 should deliver after hold + breath gap")
        assert(Beats.PendingCount == 1, "turn 3 should now be queued")

        -- Non-fatal shock pauses Turn 3 by +2200ms
        local paused = Beats.HandleShockingEvent({
            x = 104, y = 100, z = 0, radius = 15, severity = "low", eventType = "noise",
        }, env.getClock())
        assert(paused == 1, "non-fatal shock should pause active thread")

        -- At original turn 3 time (+2700ms): still paused!
        env.advanceClock(2700)
        Beats.Pump(env.getClock())
        env.flushLoopback()
        assert(#env.sentCommands == 2, "turn 3 must stay paused during non-fatal shock")

        -- After shock pause elapses (+2500ms more): Turn 3 resumes and delivers!
        env.advanceClock(2500)
        Beats.Pump(env.getClock())
        env.flushLoopback()
        assert(#env.sentCommands == 3, "turn 3 should resume and deliver after non-fatal shock pause")
        assert(Beats.PendingCount == 0, "thread should complete cleanly")

        -- 2. Mid-conversation combat aborts Turn 2 and records StoryRecall interruption
        env.advanceClock(5000)
        local tid2, ok2 = Beats.StartThread({
            threadID = "combat_abort_thread",
            groupKey = "squad_alpha",
            topic = "camp_supplies",
            opening = { speaker = npcA, addressee = npcB, eventType = "test.combat", fallback = "How much food is left?" },
            replies = {
                { speaker = npcB, addressee = npcA, eventType = "test.combat", fallback = "Enough for two days." },
            },
        }, env.getClock(), {})
        assert(ok2 == true and tid2 ~= nil, "second thread should start")
        env.flushLoopback()
        assert(#env.sentCommands == 4, "turn 1 of second thread should deliver")

        -- Speaker B enters combat before Turn 2 fires
        npcB.runtime = { target = { id = "zed_1" } }
        env.advanceClock(3000)
        Beats.Pump(env.getClock())
        env.flushLoopback()
        assert(#env.sentCommands == 4, "turn 2 must abort when speaker enters combat")
        assert(Beats.PendingCount == 0, "aborted thread must have 0 pending turns")

        local interruption = Director.ConsumeInterruption("squad_alpha", env.getClock())
        assert(type(interruption) == "table" and interruption.topic == "camp_supplies"
            and interruption.reason == "combat_abort",
            "combat abort must record StoryRecall interruption")
    end)

    T.test("bubble_scoped_floor_isolation_and_recent_realization_lru", function()
        local env = setupRealStack("mp_server")
        local Beats = env.Beats
        local Director = env.Director

        -- Two distant players in two separate 24-tile bubbles
        env.players[1] = makePlayer(1, 100, 100, 0)
        env.players[2] = makePlayer(2, 1000, 1000, 0)

        local npcBubbleA = { id = "npc_ba", name = "A", x = 102, y = 100, z = 0, alive = true }
        local npcBubbleB = { id = "npc_bb", name = "B", x = 1002, y = 1000, z = 0, alive = true }

        local tidA, okA = Beats.StartThread({
            threadID = "bubble_a_thread",
            opening = { speaker = npcBubbleA, eventType = "test.bubble", fallback = "Bubble A speaking." },
        }, env.getClock(), {})
        assert(okA == true and tidA ~= nil, "Bubble A should deliver immediately")

        -- Bubble B speaks at the EXACT same timestamp: must NOT be deferred by Bubble A's floor!
        local tidB, okB = Beats.StartThread({
            threadID = "bubble_b_thread",
            opening = { speaker = npcBubbleB, eventType = "test.bubble", fallback = "Bubble B speaking." },
        }, env.getClock(), {})
        assert(okB == true and tidB ~= nil, "Bubble B should deliver immediately without Bubble A deferral")
        assert(Beats.PendingCount == 0, "neither bubble should have been deferred")
        assert(#env.sentCommands == 2, "both bubbles delivered independently on same tick")

        -- Per-speaker recent-realization LRU cap (16 entries)
        for i = 1, 20 do
            Director.RecordRecentRealization("npc_ba", "line_" .. tostring(i))
        end
        assert(Director.HasRecentRealization("npc_ba", "line_20") == true, "most recent line retained")
        assert(Director.HasRecentRealization("npc_ba", "line_5") == true, "16th recent line retained")
        assert(Director.HasRecentRealization("npc_ba", "line_1") == false, "oldest line evicted past LRU cap 16")
    end)

    T.test("street_interaction_emits_real_spoken_lines_in_sp_and_mp", function()
        -- Load and parse real street_interactions.convo through ConvoDSL (0 parse errors)
        local convoPath = "Contents/mods/ProjectHoomans/common/media/translation/EN/ConvoBlocks/social/street_interactions.convo"
        local fh = assert(io.open(convoPath, "r"), "street_interactions.convo must exist")
        local convoSource = fh:read("*a")
        fh:close()

        for _, topology in ipairs({ "sp_loopback", "mp_server" }) do
            local env = setupRealStack(topology)
            local Street = env.Street

            require("PNC/ConvoEngine/Dialogue/ResponseCatalog")
            local ConvoDSL = require("PNC/ConvoEngine/ConvoDSL/ConvoDSL")
            local loadOk, loadRes = ConvoDSL.LoadText(convoSource, "social/street_interactions.convo")
            assert(loadOk == true, topology .. ": street_interactions.convo must parse with 0 errors: " .. tostring(loadRes))
            assert(PNC.ConvoEngine.SocialReactions.PoolFor({ eventType = "street.greet" }) == "semantic.social.street",
                topology .. ": street.* must map to semantic.social.street in Reaction_Pools")

            local player = makePlayer(1, 100, 100, 0)
            env.players[1] = player
            local target = {
                id = "npc_street", name = "Rick", x = 103, y = 100, z = 0, alive = true,
                social = { personality = { socialStyle = "guarded" } },
            }

            local utterances = {}
            for _, act in ipairs({ "GREET", "ANTAGONIZE", "DEFUSE" }) do
                env.advanceClock(5000)
                local before = #env.sentCommands
                local ok, res = Street.HandleStreetAct(player, target, act, { at = env.getClock() })
                assert(ok == true and type(res) == "table", topology .. ": HandleStreetAct(" .. act .. ") failed")
                assert(type(res.utteranceText) == "string" and res.utteranceText ~= "" and res.utteranceText ~= act,
                    topology .. ": utteranceText must be real .convo spoken text, got '" .. tostring(res.utteranceText) .. "'")
                assert((tonumber(res.deliveredCount) or 0) >= 1,
                    topology .. ": HandleStreetAct(" .. act .. ") must deliver through SpeechTransport")
                env.flushLoopback()
                assert(#env.sentCommands > before, topology .. ": packet must reach transport for " .. act)
                utterances[act] = res.utteranceText
            end
            assert(utterances.GREET ~= utterances.ANTAGONIZE,
                topology .. ": GREET and ANTAGONIZE must produce distinct .convo utterances")
            assert(utterances.ANTAGONIZE ~= utterances.DEFUSE,
                topology .. ": ANTAGONIZE and DEFUSE must produce distinct .convo utterances")

            -- Prove compiled Lua context keys fire conditional .convo variants (not *_default fallbacks)
            local GREET_GUARDED = {
                ["Keep your hands where I can see 'em. What do you need?"] = true,
                ["Hey. Don't get too close."] = true,
                ["Yeah, hello. Make it quick."] = true,
            }
            assert(GREET_GUARDED[utterances.GREET] == true,
                topology .. ": guarded NPC on GREET must select greet_guarded variant, got '" .. tostring(utterances.GREET) .. "'")

            -- Load real RelationshipService + Registry so trusted standing flows through real PNC.Relationships.Get
            require("PNC/Core/Registry/PNC_Registry")
            require("PNC/Social/PNC_RelationshipService")
            env.advanceClock(5000)
            local warmTarget = {
                id = "npc_street_warm", name = "Glenn", x = 103, y = 100, z = 0, alive = true,
                social = { personality = { socialStyle = "neutral" } },
            }
            if PNC.Registry and type(PNC.Registry.Upsert) == "function" then
                PNC.Registry.Upsert(warmTarget)
            elseif PNC.Registry and type(PNC.Registry.Records) == "table" then
                PNC.Registry.Records[warmTarget.id] = warmTarget
            end
            if PNC.Relationships and type(PNC.Relationships.SetInitialBaseline) == "function" then
                PNC.Relationships.SetInitialBaseline("npc_street_warm", "player:player_1", "trusted", 48)
                PNC.Relationships.SetInitialBaseline("npc_street_warm", "player:1", "trusted", 48)
                PNC.Relationships.SetInitialBaseline("npc_street_warm", "player_1", "trusted", 48)
            end
            local okWarm, resWarm = Street.HandleStreetAct(player, warmTarget, "GREET", { at = env.getClock() })
            assert(okWarm == true and type(resWarm) == "table", topology .. ": warm GREET failed")
            local warmLine = tostring(resWarm.utteranceText or "")
            local isGreetWarm = warmLine:find("familiar face on this road", 1, true) ~= nil
                or warmLine:find("Glad we crossed paths", 1, true) ~= nil
                or warmLine:find("someone I actually trust", 1, true) ~= nil
            assert(isGreetWarm,
                topology .. ": trusted NPC on GREET must select greet_warm variant, got '" .. warmLine .. "'")

            env.advanceClock(5000)
            local hostileTarget = {
                id = "npc_street_hostile", name = "Negan", x = 103, y = 100, z = 0, alive = true,
                social = { personality = { socialStyle = "hostile" } },
            }
            local okHost, resHost = Street.HandleStreetAct(player, hostileTarget, "ANTAGONIZE", { at = env.getClock() })
            assert(okHost == true and type(resHost) == "table", topology .. ": hostile ANTAGONIZE failed")
            local ANTAGONIZE_HOSTILE = {
                ["Say that again and see how fast your day goes south."] = true,
                ["You're barking up the wrong tree, pal. Back off!"] = true,
                ["Keep running your mouth and we're gonna have a real problem."] = true,
            }
            assert(ANTAGONIZE_HOSTILE[tostring(resHost.utteranceText or "")] == true,
                topology .. ": hostile NPC on ANTAGONIZE must select antagonize_hostile variant, got '" .. tostring(resHost.utteranceText) .. "'")

            -- Verify opts.surfaceRephraser flows from DialogueMicroBeatDirector -> StreetInteractionService -> SpeechTransport
            env.advanceClock(5000)
            local beforeRephrase = #env.sentCommands
            local okR, resR = Street.HandleStreetAct(player, target, "GREET", {
                at = env.getClock(),
                surfaceRephraser = function(info)
                    return "Rephrased greeting for " .. tostring(info.act)
                end,
            })
            assert(okR == true and resR.utteranceText == "Rephrased greeting for GREET",
                topology .. ": surfaceRephraser must flow from DialogueMicroBeatDirector into StreetInteractionService")
            env.flushLoopback()
            assert(#env.sentCommands > beforeRephrase, topology .. ": rephrased line must deliver via SpeechTransport")
        end
    end)

    T.test("beats_pump_advances_interaction_scene_adopters_steps", function()
        local env = setupRealStack("sp_loopback")
        local Beats = env.Beats

        -- Verify resolveShockingBus unpacks real 2-return PsychopatzCore.Require("core.shocking_events")
        require("PsychopatzCore/00_PsychopatzCore_Init")
        require("PsychopatzCore/Events/PsychopatzShockingEventBus")
        local origBus = PsychopatzCore.ShockingEventBus
        PsychopatzCore.ShockingEventBus = nil
        local subOk, subBus = Beats.EnsureShockingBusSubscribed()
        PsychopatzCore.ShockingEventBus = origBus
        assert(subOk == true and type(subBus) == "table" and type(subBus.Subscribe) == "function",
            "resolveShockingBus must unpack (true, bus) from real PsychopatzCore.Require cleanly")

        package.loaded["PNC/ConvoEngine/Interaction/SceneAdopters"] = nil
        local Adopters = require("PNC/ConvoEngine/Interaction/SceneAdopters")
        assert(PNC.ConvoEngine.InteractionSceneAdopters == Adopters,
            "SceneAdopters must register under PNC.ConvoEngine.InteractionSceneAdopters")
        Adopters.ResetForTests()

        local p1 = makePlayer(1, 100, 100, 0)
        env.players[1] = p1
        local participants = {
            { id = "npc_a", kind = "npc", name = "Alice", x = 101, y = 100, z = 0 },
            { id = "npc_b", kind = "npc", name = "Bob", x = 102, y = 100, z = 0 },
            { id = "npc_c", kind = "npc", name = "Cara", x = 103, y = 100, z = 0 },
        }
        local audience = {
            { actorID = "npc_a", kind = "npc" },
            { actorID = "npc_b", kind = "npc" },
            { actorID = "npc_c", kind = "npc" },
        }

        local okSub, subReason = Adopters.SubmitSocial({
            id = "b4r2-social-1",
            motive = "REACT",
            relevance = 0.9,
            priority = 55,
            eventType = "DANGER_CHANGED",
            eventID = "ev-b4r2-1",
            intent = "POST_COMBAT_CLEAR",
            speechAct = "INFORM",
            subject = "ZOMBIE_HORDE",
            topic = "COMBAT",
            speakerID = "npc_a",
            recipientID = "npc_b",
            participants = participants,
            audience = audience,
            at = env.getClock(),
            maxSocialSteps = 3,
        })
        assert(okSub == true, "SubmitSocial must admit valid 3-NPC social scene, got: " .. tostring(subReason))
        assert(Adopters.PendingStepCount() > 0,
            "multi-step social scene must queue follow-up steps (PendingStepCount > 0), got: "
            .. tostring(Adopters.PendingStepCount()))

        -- Advance clock and pump ONLY through Beats.Pump(now) (never Adopters.Pump directly)
        for _ = 1, 5 do
            env.advanceClock(3500)
            Beats.Pump(env.getClock())
        end
        assert(Adopters.PendingStepCount() == 0,
            "Beats.Pump(now) must drain all InteractionSceneAdopters pending steps to 0, remaining="
            .. tostring(Adopters.PendingStepCount()))
    end)
end)
