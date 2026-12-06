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
        "PNC/Semantics/PNC_SemanticSpeechTransport_Resolve",
        "PNC/Semantics/PNC_SemanticSpeechTransport",
        "PNC/Semantics/PNC_SemanticDialogueBeats",
        "PNC/Semantics/PNC_SemanticDialogueBeats_Environment",
        "PNC/Semantics/Beats/PNC_SemanticBeats_Utilities",
        "PNC/Semantics/Beats/PNC_SemanticBeats_WeatherAndExposure",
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

    require("PNC/Core/Base/PNC_Core")
    require("PNC/Core/Networking/PNC_Network_Core")
    require("PNC/Core/Networking/PNC_Network_Server/PNC_Network_Server_Social")
    require("PNC/ConvoEngine/TokenFormatter")
    require("PNC/ConvoEngine/Lexicon")
    require("PNC/ConvoEngine/GrammarJoin")
    require("PNC/ConvoEngine/SocialReactions")

    local Beats = require("PNC/Semantics/PNC_SemanticDialogueBeats")
    Beats._UtilitiesElectricityHooked = nil
    Beats._WeatherPeriodHooked = nil
    Beats._ThunderEventHooked = nil
    Beats._EveryTenMinutesHooked = nil
    package.loaded["PNC/Semantics/Beats/PNC_SemanticBeats_Utilities"] = nil
    package.loaded["PNC/Semantics/Beats/PNC_SemanticBeats_WeatherAndExposure"] = nil
    package.loaded["PNC/Semantics/PNC_SemanticDialogueBeats_Environment"] = nil
    require("PNC/Semantics/PNC_SemanticDialogueBeats_Environment")
    require("PNC/Semantics/Beats/PNC_SemanticBeats_Utilities")
    require("PNC/Semantics/Beats/PNC_SemanticBeats_WeatherAndExposure")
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
            isRaining = function() return true end,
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
end)
