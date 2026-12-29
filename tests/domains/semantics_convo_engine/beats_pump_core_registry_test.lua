-- Regression test verifying PNC_SemanticDialogueBeats_Pump dispatches Core
-- EventBeatRegistry hooks whose eventTypes are stored as arrays (not hash sets).
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("semantics_convo_engine.beats_pump_core_registry", function()
    T.test("emits_array_event_types_from_core_event_beat_registry", function()
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
            { "ProjectHoomans", "common" },
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "server" },
        })
        local EventBeatRegistry = require("PsychopatzCore/ConvoEngine/EventBeatRegistry")
        local Pump = require("PNC/ConvoEngine/PNC_SemanticDialogueBeats_Pump")

        local fired = 0
        EventBeatRegistry.RegisterBeat("test.array_house_alarm", {
            owner = "ProjectHoomans",
            priority = 90,
            cooldownMs = 0,
            eventTypes = { "environment.house_alarm" },
            evaluate = function(evName, _payload, _ctx)
                if evName == "environment.house_alarm" then
                    fired = fired + 1
                    return { opening = { text = "Alarm!" }, replies = {} }
                end
                return nil
            end,
        })

        local Beats = {
            URGENT_PRIORITY = 80,
            PendingTurns = {},
            PendingCount = 0,
            ActiveThreads = {},
            StartThread = function(_plan, _now, _ctx) return "tid_1", true, nil end,
            IsAuditEnabled = function() return false end,
        }
        Pump.attach(Beats, {
            SpeechPerf = nil,
            hooks = {},
            hookCooldowns = {},
            threadOrder = {},
            safeSort = function() end,
            compareHookPriority = function(a, b) return (a.priority or 0) > (b.priority or 0) end,
            nowMs = function(v) return v or 1000 end,
            isActorAvailable = function() return true end,
            syncMeta = function() end,
            pruneCompletedThreads = function() end,
            getSandboxTuning = function() return nil end,
            deliverTurn = function() return true, "" end,
            setBubbleFloor = function() end,
            isInActiveCombat = function() return false end,
            areSpeakersWithinAcousticPairRange = function() return true end,
            scheduleNextThreadStep = function() end,
        })

        local ok, tid = Beats.Emit("environment.house_alarm", {}, 1000)
        T.truthy(ok == true, "Beats.Emit must match array eventTypes from Core EventBeatRegistry")
        T.equal(tid, "tid_1")
        T.equal(fired, 1)

        if type(EventBeatRegistry.ResetForTests) == "function" then
            EventBeatRegistry.ResetForTests()
        end
    end)
end)

T.finish("semantics_convo_engine.beats_pump_core_registry")
