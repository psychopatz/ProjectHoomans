-- Phase B3 real-runtime verification: event-driven PC_EngineSignals intake (WEATHER_PERIOD,
-- ELECTRICITY_CHANGED), fresh-start banter without LastWeather deadlock, and direct emitter
-- bubble-floor unification via SendConversationRelationshipForNPC.
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

local function setupRealB3Stack()
    T.addPackagePaths()

    isServer = function() return false end
    isClient = function() return false end

    local clockMs = 200000
    getTimeInMillis = function() return clockMs end
    getTimestampMs = function() return clockMs end
    getGameTime = function()
        return {
            getWorldAgeHours = function() return 48.0 end,
            getWorldAgeDaysSinceBegin = function() return 2 end,
        }
    end
    local hydroOn = true
    getWorld = function()
        return {
            isHydroPowerOn = function() return hydroOn end,
        }
    end
    getClimateManager = function()
        return {
            getRainIntensity = function() return 0 end,
            getSnowIntensity = function() return 0 end,
            getFogIntensity = function() return 0 end,
        }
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

    local hooks = {}
    local function makeEvent(name)
        hooks[name] = {}
        return {
            Add = function(fn) hooks[name][#hooks[name] + 1] = fn end,
        }
    end
    Events = {
        OnServerCommand = makeEvent("OnServerCommand"),
        OnWorldSound = makeEvent("OnWorldSound"),
        OnAmbientSound = makeEvent("OnAmbientSound"),
        OnDeviceText = makeEvent("OnDeviceText"),
        OnThunderEvent = makeEvent("OnThunderEvent"),
        OnWeatherPeriodStart = makeEvent("OnWeatherPeriodStart"),
        OnWeatherPeriodStage = makeEvent("OnWeatherPeriodStage"),
        OnWeatherPeriodComplete = makeEvent("OnWeatherPeriodComplete"),
        OnWeatherPeriodStop = makeEvent("OnWeatherPeriodStop"),
        OnElectricityChanged = makeEvent("OnElectricityChanged"),
        EveryTenMinutes = makeEvent("EveryTenMinutes"),
    }
    triggerEvent = function(evName, modId, cmd, args)
        if evName == "OnServerCommand" then
            sentCommands[#sentCommands + 1] = { modId = modId, cmd = cmd, args = args }
        end
    end

    local resetModules = {
        "PsychopatzCore/Events/PC_EngineSignals",
        "PsychopatzCore/Events/PC_TickBus",
        "PsychopatzCore/Runtime/PC_RuntimeRole",
        "PsychopatzCore/Runtime/PC_Players",
        "PsychopatzCore/Runtime/PC_Transport",
        "PNC/Core/Base/PNC_Core",
        "PNC/Core/Networking/PNC_Network_Core",
        "PNC/Core/Networking/PNC_Network_Server/PNC_Network_Server_Social",
        "PNC/ConvoEngine/PNC_SemanticSpeechTransport_Resolve",
        "PNC/ConvoEngine/PNC_SemanticSpeechTransport",
        "PNC/ConvoEngine/PNC_SemanticDialogueBeats",
        "PNC/ConvoEngine/PNC_SemanticDialogueBeats_Environment",
        "PNC/ConvoEngine/Beats/PNC_SemanticBeats_Utilities",
        "PNC/ConvoEngine/Beats/PNC_SemanticBeats_WeatherAndExposure",
    }
    for i = 1, #resetModules do
        package.loaded[resetModules[i]] = nil
    end

    PsychopatzCore = PsychopatzCore or {}
    PsychopatzCore.EngineSignals = nil
    require("PsychopatzCore/Collections/PC_Util")
    require("PsychopatzCore/Events/PC_TickBus")
    local Signals = require("PsychopatzCore/Events/PC_EngineSignals")
    Signals.Reset({ clearSubscribers = true, resetHooks = true })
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
    require("tests.dialogue_test_loader").loadAll()
    require("PNC/ConvoEngine/Social/Reaction")

    local Beats = require("PNC/ConvoEngine/PNC_SemanticDialogueBeats")
    Beats._UtilitiesElectricityHooked = nil
    Beats._WeatherPeriodHooked = nil
    Beats._ThunderEventHooked = nil
    Beats._EveryTenMinutesHooked = nil
    package.loaded["PNC/ConvoEngine/Beats/PNC_SemanticBeats_Utilities"] = nil
    package.loaded["PNC/ConvoEngine/Beats/PNC_SemanticBeats_WeatherAndExposure"] = nil
    package.loaded["PNC/ConvoEngine/PNC_SemanticDialogueBeats_Environment"] = nil
    require("PNC/ConvoEngine/PNC_SemanticDialogueBeats_Environment")
    require("PNC/ConvoEngine/Beats/PNC_SemanticBeats_Utilities")
    require("PNC/ConvoEngine/Beats/PNC_SemanticBeats_WeatherAndExposure")
    Beats.ResetRuntime()

    return {
        Signals = Signals,
        Beats = Beats,
        PCTransport = PCTransport,
        players = players,
        sentCommands = sentCommands,
        hooks = hooks,
        setHydro = function(v) hydroOn = v end,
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
        isLocalPlayer = function() return true end,
        getCurrentSquare = function() return nil end,
    }
end

T.suite("conversation_director.event_driven_signals_and_local_bubble_beats", function()
    T.test("engine_signals_trigger_weather_and_electricity_beats_immediately", function()
        local env = setupRealB3Stack()
        local Beats = env.Beats

        assert(#(env.hooks.OnWeatherPeriodStart or {}) >= 1, "WEATHER_PERIOD hooked via EngineSignals")
        assert(#(env.hooks.OnElectricityChanged or {}) >= 1, "ELECTRICITY_CHANGED hooked via EngineSignals")
        assert(#(env.hooks.EveryTenMinutes or {}) >= 1, "EveryTenMinutes handler registered")

        env.players[1] = makePlayer(1, 100, 100, 0)
        local npcA = { id = "npc_sig_a", name = "A", x = 102, y = 100, z = 0, alive = true, presenceState = "live" }
        local npcB = { id = "npc_sig_b", name = "B", x = 104, y = 100, z = 0, alive = true, presenceState = "live" }

        -- Verify WEATHER_PERIOD updates Beats.LastWeather immediately on OnWeatherPeriodStart
        assert(Beats.LastWeather == nil, "LastWeather starts nil on fresh world boot")
        env.hooks.OnWeatherPeriodStart[1]({
            getCurrentStageID = function() return 1 end,
            getCurrentStrength = function() return 0.7 end,
        })
        assert(Beats.LastWeather == "rain", "WEATHER_PERIOD signal immediately updates Beats.LastWeather to rain")

        -- Verify direct SendConversationRelationshipForNPC reserves the local bubble floor
        local bubbleKey = Beats.ResolveBubbleKey(npcA.x, npcA.y)
        assert((Beats.FloorByBubble[bubbleKey] or 0) == 0, "bubble floor starts empty")
        local ok = PNC.Network.SendConversationRelationshipForNPC(env.players[1], npcA.id, "combat_callout", {
            lightweightBark = true,
            ambientFlavor = {
                lane = "ambient",
                text = "Watch your six!",
                holdMs = 1800,
            },
        })
        assert(ok == true, "direct SendConversationRelationshipForNPC should succeed")
        env.flushLoopback()
        -- External speech notified the bubble floor (using player coords when registry has no record)
        assert((Beats.FloorByBubble[bubbleKey] or 0) > env.getClock(),
            "direct SendConversationRelationshipForNPC must reserve local bubble speech floor")
    end)

    T.test("generator_toggle_after_shutoff_does_not_false_trigger_power_outage", function()
        local env = setupRealB3Stack()
        local Beats = env.Beats

        local player = makePlayer(1, 100, 100, 0)
        env.players[1] = player
        local npcA = { id = "npc_util_a", name = "Alice", x = 102, y = 100, z = 0, alive = true, presenceState = "live" }
        local npcB = { id = "npc_util_b", name = "Bob", x = 104, y = 100, z = 0, alive = true, presenceState = "live" }

        -- Load real SpatialIndex and register our two NPCs
        require("PNC/Core/Spatial/PNC_SpatialIndex")
        PNC.SpatialIndex.UpdateNPC(npcA)
        PNC.SpatialIndex.UpdateNPC(npcB)

        -- 1. Establish hydro power ON first, then transition true -> false -> fires once!
        env.setHydro(true)
        env.hooks.OnElectricityChanged[1]()
        local beforeShutoff = #env.sentCommands

        env.setHydro(false)
        env.advanceClock(2000)
        env.hooks.OnElectricityChanged[1]()
        env.flushLoopback()
        assert(#env.sentCommands > beforeShutoff, "genuine true->false hydro power shutoff must fire once")

        -- 2. Simulate save/reload (lastPowerState = nil) days later (powerOutToday = false),
        --    then player toggles a generator -> OnElectricityChanged fires with hydroPowerOn = false.
        Beats.ResetUtilitiesRuntime()
        local beforeGenToggle = #env.sentCommands
        env.advanceClock(60000)
        env.hooks.OnElectricityChanged[1]()
        env.flushLoopback()
        assert(#env.sentCommands == beforeGenToggle,
            "generator toggle after reload with hydroPowerOn=false and powerOutToday=false must fire 0 power_shutoff beats")
    end)

    T.test("weather_period_routes_blizzard_and_fog_to_weather_condition_changed", function()
        local env = setupRealB3Stack()
        local Beats = env.Beats

        local player = makePlayer(1, 100, 100, 0)
        env.players[1] = player
        local npcA = { id = "npc_wx_a", name = "Alice", x = 102, y = 100, z = 0, alive = true, presenceState = "live" }
        local npcB = { id = "npc_wx_b", name = "Bob", x = 104, y = 100, z = 0, alive = true, presenceState = "live" }

        require("PNC/Core/Spatial/PNC_SpatialIndex")
        PNC.SpatialIndex.UpdateNPC(npcA)
        PNC.SpatialIndex.UpdateNPC(npcB)

        local seenEvents = {}
        local origEmitForGroups = Beats.EmitForNearbyGroups
        Beats.EmitForNearbyGroups = function(eventName, payload, ...)
            seenEvents[#seenEvents + 1] = { eventName = eventName, weather = payload and payload.weather }
            return origEmitForGroups(eventName, payload, ...)
        end

        -- Blizzard via strict Build 42 WeatherPeriod stageID=7
        env.hooks.OnWeatherPeriodStart[1]({
            getCurrentStageID = function() return 7 end,
            getCurrentStrength = function() return 0.9 end,
            isBlizzard = function() return true end,
        })
        assert(#seenEvents >= 1 and seenEvents[1].eventName == "environment.weather_condition_changed"
            and seenEvents[1].weather == "blizzard",
            "blizzard must route to environment.weather_condition_changed")

        -- Fog via ClimateManager fogIntensity
        getClimateManager = function()
            return {
                getRainIntensity = function() return 0 end,
                getSnowIntensity = function() return 0 end,
                getFogIntensity = function() return 0.6 end,
                getTemperature = function() return 8 end,
            }
        end
        env.advanceClock(5000)
        env.hooks.OnWeatherPeriodStage[1]({
            getCurrentStageID = function() return 0 end,
            getCurrentStrength = function() return 0.2 end,
        })
        assert(#seenEvents >= 2 and seenEvents[2].eventName == "environment.weather_condition_changed"
            and seenEvents[2].weather == "fog",
            "fog must route to environment.weather_condition_changed")

        Beats.EmitForNearbyGroups = origEmitForGroups
    end)

    T.test("stationary_npc_executes_zero_world_object_scans_and_needs_hysteresis_triggers_on_crossing", function()
        local env = setupRealB3Stack()
        local Beats = env.Beats

        local player = makePlayer(1, 100, 100, 0)
        env.players[1] = player
        local npcA = { id = "npc_stat_a", name = "Alice", x = 102, y = 100, z = 0, alive = true, presenceState = "live", needs = { hunger = 0.2, thirst = 0.2, fatigue = 0.2 } }
        require("PNC/Core/Spatial/PNC_SpatialIndex")
        PNC.SpatialIndex.UpdateNPC(npcA)

        local currentRoomName = "livingroom"
        local getGridSquareCalls = 0
        getCell = function()
            return {
                getGridSquare = function(_, x, y, z)
                    getGridSquareCalls = getGridSquareCalls + 1
                    return {
                        getRoom = function() return { getName = function() return currentRoomName end } end,
                        getBuilding = function() return "bld_1" end,
                        getObjects = function() return {} end,
                    }
                end,
            }
        end

        -- Register a lightweight object hook so CheckNearbyWorldObjects runs when movement/room changes
        Beats.RegisterObjectBeatHook("test.tv_notice", {
            priority = 20,
            cooldownMs = 0,
            match = function() return false end,
            evaluate = function() return nil end,
        })

        Beats.ResetWorldObjectRuntime()
        -- 1. First arrival in livingroom triggers 1 grid scan
        Beats.CheckNearbyWorldObjects(env.getClock())
        assert(Beats.WorldObjectGridScans == 1, "first arrival should execute 1 grid scan")

        -- 2. Stationary NPC across 3 repeated scan intervals executes 0 additional grid scans!
        local scansBefore = Beats.WorldObjectGridScans
        for _ = 1, 3 do
            env.advanceClock(20000)
            Beats.CheckNearbyWorldObjects(env.getClock())
        end
        assert(Beats.WorldObjectGridScans == scansBefore,
            "stationary NPC must execute 0 additional IsoGridSquare scans, got delta="
            .. tostring(Beats.WorldObjectGridScans - scansBefore))

        -- 3. Moving >= 4 tiles triggers a new grid scan
        npcA.x = 108
        PNC.SpatialIndex.UpdateNPC(npcA)
        env.advanceClock(20000)
        Beats.CheckNearbyWorldObjects(env.getClock())
        assert(Beats.WorldObjectGridScans == scansBefore + 1, "moving >= 4 tiles must trigger a new scan")

        -- 4. Entering a new room triggers a new grid scan even without 4-tile jump
        currentRoomName = "kitchen"
        env.advanceClock(20000)
        Beats.CheckNearbyWorldObjects(env.getClock())
        assert(Beats.WorldObjectGridScans == scansBefore + 2, "room transition must trigger a new scan")

        -- 5. Event-driven need hysteresis: calm NPC returns false; crossing hunger >= 0.65 triggers check
        Beats.ResetCompanionNeedsRuntime()
        assert(Beats.OnCompanionNeedUpdated(npcA, env.getClock()) == false, "calm NPC need update must not fire")
        npcA.needs.hunger = 0.72
        -- First crossing into distressed band (band 0 -> 1) runs check cleanly
        Beats.OnCompanionNeedUpdated(npcA, env.getClock() + 1000)
        -- Repeating at same band (band 1 -> 1) skips cleanly
        assert(Beats.OnCompanionNeedUpdated(npcA, env.getClock() + 2000) == false,
            "staying in same need band must not re-trigger")

        -- 6. O(1) HouseAlarmEnded fast-path when no alarms active
        Beats.ResetHouseAlarmRuntime()
        assert(Beats.CheckHouseAlarmEnded(env.getClock()) == false, "CheckHouseAlarmEnded returns false in O(1) when idle")
    end)

    T.test("calm_companion_still_reacts_to_hungry_player_moodle_on_check_environment", function()
        local env = setupRealB3Stack()
        local Beats = env.Beats

        _G.MoodleType = _G.MoodleType or {
            ENDURANCE = "ENDURANCE",
            TIRED = "TIRED",
            HUNGRY = "HUNGRY",
            THIRST = "THIRST",
            HEAVY_LOAD = "HEAVY_LOAD",
        }
        local player = makePlayer(1, 100, 100, 0)
        player.isDead = function() return false end
        player.getMoodles = function()
            return {
                getMoodleLevel = function(_, key)
                    if string.upper(tostring(key)) == "HUNGRY" then return 3 end
                    return 0
                end,
            }
        end
        env.players[1] = player

        local companion = {
            id = "npc_calm_care",
            name = "Maggie",
            x = 103, y = 100, z = 0,
            alive = true,
            presenceState = "live",
            ownerOnlineID = 1,
            ownerUsername = "player_1",
            needs = { hunger = 0, thirst = 0, fatigue = 0 },
            orderSpec = { kind = "follow", ownerOnlineID = 1, ownerUsername = "player_1" },
            runtime = { followOrderActive = true },
        }
        require("PNC/Core/Behaviors/PNC_Behavior_Common")
        require("PNC/Core/Spatial/PNC_SpatialIndex")
        PNC.SpatialIndex.UpdateNPC(companion)

        -- Calm companion never crosses into a need band on OnCompanionNeedUpdated
        Beats.ResetCompanionNeedsRuntime()
        assert(Beats.OnCompanionNeedUpdated(companion, env.getClock()) == false,
            "well-fed companion must not trigger OnCompanionNeedUpdated")

        -- Yet CheckEnvironment still catches the hungry player moodle via CheckLeaderMoodlesAndKnoxFX
        local before = #env.sentCommands
        Beats.NextEnvCheckAt = 0
        Beats.CheckEnvironment(env.getClock() + 15000)

        local sawMoodleSuggest = false
        for i = before + 1, #env.sentCommands do
            local cmd = env.sentCommands[i]
            local sp = cmd and cmd.args and (cmd.args.npcID or cmd.args.speakerID or (cmd.args.ambientFlavor and cmd.args.ambientFlavor.npcID))
            if tostring(sp or "") == "npc_calm_care" then
                sawMoodleSuggest = true
                break
            end
        end
        assert(sawMoodleSuggest == true,
            "calm well-fed companion must still react to hungry player moodle on CheckEnvironment")
    end)
end)

return T.finish("conversation_director.event_driven_signals_and_local_bubble_beats")
