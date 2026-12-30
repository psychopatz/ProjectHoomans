-- Acoustic CanHear (building/room muffling without visual LOS lock) and zero burn-on-drop
-- across both SP loopback and Dedicated MP server authority topologies using real PNC modules.
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

local function setupRealBeatStack(topology)
    T.addPackagePaths()

    local isSrv = topology == "mp_server"
    isServer = function() return isSrv end
    isClient = function() return false end

    local clockMs = 50000
    getTimeInMillis = function() return clockMs end
    getTimestampMs = function() return clockMs end
    getGameTime = function()
        return { getWorldAgeHours = function() return 24.0 end }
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

    -- Reset loaded modules so topology takes effect cleanly
    local resetModules = {
        "PsychopatzCore/Runtime/PC_RuntimeRole",
        "PsychopatzCore/Runtime/PC_Players",
        "PsychopatzCore/Runtime/PC_Transport",
        "PsychopatzCore/Events/PC_TickBus",
        "PNC/Core/Base/PNC_Core",
        "PNC/Core/Networking/PNC_Network",
        "PNC/Core/Networking/PNC_Network_Server/PNC_Network_Server_Social",
        "PNC/ConvoEngine/PNC_SemanticSpeechTransport_Resolve",
        "PNC/ConvoEngine/PNC_SemanticSpeechTransport",
        "PNC/ConvoEngine/PNC_SemanticDialogueBeats",
        "PNC/ConvoEngine/PNC_ConversationDirector",
    }
    for i = 1, #resetModules do
        package.loaded[resetModules[i]] = nil
    end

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
    require("PsychopatzCore/ConvoEngine/SurfaceLexicon")
    require("PNC/ConvoEngine/GrammarJoin")
    require("PNC/ConvoEngine/Social/Reaction")

    local Transport = require("PNC/ConvoEngine/PNC_SemanticSpeechTransport")
    local Beats = require("PNC/ConvoEngine/PNC_SemanticDialogueBeats")
    local Director = require("PNC/ConvoEngine/PNC_ConversationDirector")

    Beats.ResetRuntime()

    return {
        Transport = Transport,
        Beats = Beats,
        Director = Director,
        PCTransport = PCTransport,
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

local function makePlayer(id, x, y, z, building)
    return {
        getOnlineID = function() return id end,
        getUsername = function() return "player_" .. tostring(id) end,
        getX = function() return x end,
        getY = function() return y end,
        getZ = function() return z end,
        isDead = function() return false end,
        isLocalPlayer = function() return not isServer() end,
        getCurrentSquare = function()
            return { getBuilding = function() return building end }
        end,
    }
end

T.suite("conversation_director.acoustic_canhear_and_zero_drop_burn", function()
    T.test("acoustic_canhear_handles_interior_walls_building_muffling_and_z_bands", function()
        local env = setupRealBeatStack("sp_loopback")
        local Transport = env.Transport

        local bldA = { id = "bld_a" }
        local bldB = { id = "bld_b" }

        local player = makePlayer(1, 100, 100, 0, bldA)
        local npcSameBld = { id = "npc_1", x = 106, y = 100, z = 0, building = bldA, alive = true }
        local npcDiffBldDoorway = { id = "npc_2", x = 114, y = 100, z = 0, building = bldB, alive = true }
        local npcUpstairs = { id = "npc_4", x = 102, y = 100, z = 1, building = bldA, alive = true }
        local npcNormalOutOfRange = { id = "npc_5", x = 122, y = 100, z = 0, building = bldA, alive = true }
        local npcShoutOutOfRange = { id = "npc_6", x = 130, y = 100, z = 0, building = bldA, alive = true }

        -- Player is their eyes & ears: same-building & cross-doorway within 20 tiles are heard cleanly (zero doorway wall-muffling drop)
        local ok1, code1 = Transport.CanHear(player, npcSameBld, 20)
        assert(ok1 == true and code1 == nil, "same-building occluded NPC must be heard acoustically")

        local ok2, code2 = Transport.CanHear(player, npcDiffBldDoorway, 20)
        assert(ok2 == true and code2 == nil,
            "porch/doorway NPC at 14 tiles must NOT be dropped by wall muffling, got: " .. tostring(code2))

        -- Vertical Z gate: normal speech culled across floors; shout heard 1 floor away
        local ok4, code4 = Transport.CanHear(player, npcUpstairs, 20, { priority = 35 })
        assert(ok4 == false and code4 == "CAN_HEAR_Z",
            "normal speech across floors should be culled, got: " .. tostring(code4))
        local ok5, code5 = Transport.CanHear(player, npcUpstairs, 26, { priority = 65, acousticClass = "shout" })
        assert(ok5 == true and code5 == nil, "shout 1 floor away should be heard")

        -- Horizontal range: 22 tiles culled for normal (20), heard for shout (26); 30 tiles culled for shout
        local ok6, code6 = Transport.CanHear(player, npcNormalOutOfRange, 20)
        assert(ok6 == false and code6 == "CAN_HEAR_RANGE",
            "normal speech at 22 tiles should be out of range, got: " .. tostring(code6))
        local ok7, code7 = Transport.CanHear(player, npcNormalOutOfRange, 26, { priority = 65, acousticClass = "shout" })
        assert(ok7 == true and code7 == nil, "shout at 22 tiles should be heard")
        local ok8, code8 = Transport.CanHear(player, npcShoutOutOfRange, 26, { priority = 65, acousticClass = "shout" })
        assert(ok8 == false and code8 == "CAN_HEAR_RANGE", "shout at 30 tiles should be out of range")
    end)

    T.test("director_topic_saturation_fast_path_and_gossip_self_registration", function()
        local env = setupRealBeatStack("sp_loopback")
        local Director = env.Director

        -- O(1) saturation fast-path prevents combat eval storms
        assert(Director.IsTopicSaturated("sit:npc_1:swarm_help", "combat_swarm_help", 1, env.getClock()) == false,
            "fresh combat topic is not saturated")
        Director.MarkSpoken("sit:npc_1:swarm_help", "combat_swarm_help", 1, env.getClock(), "npc_1")
        assert(Director.IsTopicSaturated("sit:npc_1:swarm_help", "combat_swarm_help", 1, env.getClock() + 1000) == true,
            "recently spoken combat topic reports saturated in O(1)")

        -- ProjectHoomans self-registering SurvivorGossip plugs cleanly into PsychopatzCore.Gossip
        local Gossip = require("PsychopatzCore/WorldKnowledge/PsychopatzGossip")
        require("PNC/Definitions/Gossip/SurvivorGossip")
        assert(Gossip.GetTopic("hoomans.skirmish") ~= nil, "SurvivorGossip registered hoomans.skirmish")
        assert(Gossip.GetTopic("hoomans.rescue") ~= nil, "SurvivorGossip registered hoomans.rescue")

        -- Verify HouseAlarm & CoPresence source contracts (grounded gossip + shout alarm end)
        local alarmSrc = T.read("ProjectHoomans", "server", "PNC/ConvoEngine/Beats/PNC_SemanticBeats_HouseAlarm.lua")
        T.contains(alarmSrc, 'event = "world.house_alarm"', "HouseAlarm emits grounded rumor into Core Gossip")
        T.contains(alarmSrc, 'acousticClass = "shout"', "HouseAlarm & alarm-ended use shout audibility")
        local coSrc = T.read("ProjectHoomans", "server", "PNC/Tasking/Autonomy/PNC_CoPresenceService.lua")
            .. "\n" .. T.read("ProjectHoomans", "server", "PNC/Tasking/Autonomy/PNC_CoPresenceService_Topics.lua")
            .. "\n" .. T.read("ProjectHoomans", "server", "PNC/Tasking/Autonomy/PNC_CoPresenceService_Ambient.lua")
        T.contains(coSrc, "pickFreshCoreGossip", "CoPresenceService gates world gossip on Core Gossip PickFreshRumor")
    end)

    T.test("zero_cooldown_and_floor_burn_on_drop_sp_and_mp", function()
        for _, topology in ipairs({ "sp_loopback", "mp_server" }) do
            local env = setupRealBeatStack(topology)
            local Beats = env.Beats

            local bld = { id = "house_1" }
            local player = makePlayer(1, 200, 200, 0, bld) -- far away initially
            env.players[1] = player

            local npcA = { id = "npc_a", name = "Alice", x = 100, y = 100, z = 0, building = bld, alive = true }
            local npcB = { id = "npc_b", name = "Bob", x = 102, y = 100, z = 0, building = bld, alive = true }

            Beats.RegisterHook("test.zero_burn", {
                eventTypes = { "test.rain" },
                priority = 50,
                cooldownMs = 45000,
                evaluate = function()
                    return {
                        threadID = "rain_thread_" .. topology,
                        opening = {
                            speaker = npcA,
                            addressee = npcB,
                            eventType = "test.rain",
                            fallback = "Rain is starting up.",
                        },
                        replies = {
                            {
                                speaker = npcB,
                                addressee = npcA,
                                eventType = "test.rain",
                                fallback = "Better grab a coat.",
                                delayMs = 2000,
                            },
                        },
                    }
                end,
            })

            -- Attempt 1: player is 100 tiles away -> 0 listeners -> MUST NOT burn cooldown, floor, or queue replies
            local ok1, err1 = Beats.Emit("test.rain", { anchor = npcA }, env.getClock())
            assert(ok1 == false, topology .. ": Emit must return false when 0 players hear, got " .. tostring(ok1))
            assert(err1 == "opening_not_delivered", topology .. ": expected opening_not_delivered, got " .. tostring(err1))
            assert(Beats.NextFloorAt == 0, topology .. ": NextFloorAt must roll back to 0 on drop")
            assert(Beats.PendingCount == 0, topology .. ": replies must not be queued when opening dropped")
            env.flushLoopback()
            assert(#env.sentCommands == 0, topology .. ": zero packets should be sent")

            local auditEntries = Beats.GetHookAuditEntries(env.getClock())
            local foundCd = nil
            for i = 1, #auditEntries do
                if auditEntries[i].id == "test.zero_burn" then
                    foundCd = auditEntries[i].cooldownRemainingMs
                end
            end
            assert(foundCd == 0, topology .. ": hook cooldown must remain 0 after drop, got " .. tostring(foundCd))

            -- Attempt 2: move player within 5 tiles (same building)
            env.players[1] = makePlayer(1, 105, 100, 0, bld)
            env.advanceClock(100)
            local ok2, tid2 = Beats.Emit("test.rain", { anchor = npcA }, env.getClock())
            assert(ok2 == true and tid2 ~= nil, topology .. ": Emit must succeed once player enters earshot")
            env.flushLoopback()
            assert(#env.sentCommands >= 1, topology .. ": opening line must deliver")
            assert(Beats.PendingCount == 1, topology .. ": reply turn must be queued after opening succeeded")
            assert(Beats.NextFloorAt > env.getClock(), topology .. ": floor must be reserved on success")

            -- Hook cooldown is now committed (45000ms)
            local ok3 = Beats.Emit("test.rain", { anchor = npcA }, env.getClock() + 1000)
            assert(ok3 == false, topology .. ": hook cooldown must block immediate repeat after real delivery")
        end
    end)
end)

return T.finish("conversation_director.acoustic_canhear_and_zero_drop_burn")
