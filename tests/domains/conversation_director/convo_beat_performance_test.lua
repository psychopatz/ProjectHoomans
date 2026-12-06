-- Phase B4 performance & observability gate: simulates 24 live NPCs across 3 bubbles
-- proving < 0.5 ms average and < 2.0 ms peak tick cost, zero trace cost when Audit OFF,
-- and live decision traces when Audit ON.
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

local function makePlayer(id, x, y, z)
    return {
        getOnlineID = function() return id end,
        getUsername = function() return "player_" .. tostring(id) end,
        getX = function() return x end,
        getY = function() return y end,
        getZ = function() return z end,
        isDead = function() return false end,
        isLocalPlayer = function() return false end,
        getCurrentSquare = function() return nil end,
    }
end

T.suite("conversation_director.convo_beat_performance", function()
    T.test("twenty_four_npcs_three_bubbles_under_half_ms_avg_tick_and_audit_trace_ring", function()
        T.addPackagePaths()

        isServer = function() return true end
        isClient = function() return false end

        local clockMs = 500000
        getTimeInMillis = function() return clockMs end
        getTimestampMs = function() return clockMs end
        getGameTime = function()
            return {
                getWorldAgeHours = function() return 72.0 end,
                getWorldAgeDaysSinceBegin = function() return 3 end,
            }
        end
        getWorld = function()
            return { isHydroPowerOn = function() return true end }
        end

        local players = {
            makePlayer(1, 100, 100, 0),
            makePlayer(2, 500, 500, 0),
            makePlayer(3, 900, 900, 0),
        }
        getOnlinePlayers = function()
            return {
                size = function() return #players end,
                get = function(_, idx) return players[idx + 1] end,
            }
        end
        getNumActivePlayers = function() return #players end
        getSpecificPlayer = function(idx) return players[(idx or 0) + 1] end
        local capturePackets = false
        local capturedPackets = {}
        sendServerCommand = function(player, mod, cmd, args)
            if capturePackets then
                capturedPackets[#capturedPackets + 1] = { mod = mod, cmd = cmd, args = args }
            end
        end
        Events = Events or {}

        require("PsychopatzCore/Collections/PC_Util")
        require("PsychopatzCore/Events/PC_TickBus")
        require("PsychopatzCore/Runtime/PC_RuntimeRole")
        require("PsychopatzCore/Runtime/PC_Players")
        require("PsychopatzCore/Runtime/PC_Transport")

        require("PNC/Core/Base/PNC_Constants")
        require("PNC/Core/Base/PNC_Core")
        require("PNC/Core/Networking/PNC_Network")
        require("PNC/Core/Networking/PNC_Network_Server/PNC_Network_Server_Social")
        require("PNC/ConvoEngine/TokenFormatter")
        require("PNC/ConvoEngine/Lexicon")
        require("PNC/ConvoEngine/GrammarJoin")
        require("PNC/ConvoEngine/Social/Reaction")

        local Beats = require("PNC/Semantics/PNC_SemanticDialogueBeats")
        local DebugModel = require("PNC/UI/ConvoEngine/PNC_BeatDebugModel")
        Beats.ResetRuntime()

        -- Build 24 live NPCs across 3 distinct 24-tile bubbles (8 per bubble)
        local npcsByBubble = { {}, {}, {} }
        local bubbleCenters = { { 100, 100 }, { 500, 500 }, { 900, 900 } }
        for b = 1, 3 do
            local cx, cy = bubbleCenters[b][1], bubbleCenters[b][2]
            for n = 1, 8 do
                npcsByBubble[b][n] = {
                    id = "npc_b" .. tostring(b) .. "_" .. tostring(n),
                    name = "Survivor_" .. tostring(b) .. "_" .. tostring(n),
                    x = cx + n,
                    y = cy + (n % 3),
                    z = 0,
                    alive = true,
                    presenceState = "live",
                }
            end
        end

        -- Warm up 3 concurrent multi-turn threads (one per bubble)
        for b = 1, 3 do
            local grp = npcsByBubble[b]
            local tid, ok = Beats.StartThread({
                threadID = "perf_thread_b" .. tostring(b),
                groupKey = "bubble_" .. tostring(b),
                topic = "road_morale",
                opening = { speaker = grp[1], addressee = grp[2], eventType = "perf.banter", fallback = "Keep your eyes peeled." },
                replies = {
                    { speaker = grp[2], addressee = grp[1], eventType = "perf.banter", fallback = "Always do." },
                    { speaker = grp[3], addressee = grp[2], eventType = "perf.banter", fallback = "Same here, stay sharp." },
                },
            }, clockMs, {})
            assert(ok == true and tid ~= nil, "bubble " .. tostring(b) .. " thread should start")
        end

        -- Verify zero trace allocation when BeatsAuditEnabled ~= true
        if PNC.PerformanceScalingDiagnostics then
            PNC.PerformanceScalingDiagnostics.BeatsAuditEnabled = false
        end
        assert(#Beats.GetDecisionTraces(10) == 0, "decision trace ring must remain empty when Audit OFF")

        -- Benchmark 200 ticks of Beats.Pump across 24 NPCs / 3 bubbles
        local TICKS = 200
        local totalMs = 0
        local peakMs = 0
        for tick = 1, TICKS do
            clockMs = clockMs + 100
            local t0 = os.clock()
            Beats.Pump(clockMs)
            local dtMs = (os.clock() - t0) * 1000.0
            totalMs = totalMs + dtMs
            if dtMs > peakMs then peakMs = dtMs end
        end
        local avgMs = totalMs / TICKS
        assert(avgMs < 0.5, string.format("average tick cost %.4f ms exceeded 0.5 ms budget", avgMs))
        assert(peakMs < 2.0, string.format("peak tick cost %.4f ms exceeded 2.0 ms budget", peakMs))

        -- Verify real ConversationDirector.EvaluateCandidate and Transport.Deliver drops populate
        -- DebugModel.CollectDecisionTraces() when BeatsAuditEnabled == true
        local Director = require("PNC/Semantics/PNC_ConversationDirector")
        local Transport = require("PNC/Semantics/PNC_SemanticSpeechTransport")
        local diag = PNC.PerformanceScalingDiagnostics
        if type(diag) ~= "table" then
            require("PNC/Core/Diagnostics/PNC_PerformanceScalingDiagnostics")
            diag = PNC.PerformanceScalingDiagnostics
        end
        if type(diag) == "table" then
            diag.BeatsAuditEnabled = true
            Beats.ResetAuditRuntime()
            -- Real Director evaluation (populates score/threshold trace)
            Director.EvaluateCandidate({
                scopeKey = "perf_scope",
                topic = "group_banter",
                speaker = npcsByBubble[1][1],
                salience = 65,
                silenceThreshold = 42,
                deterministic = true,
            }, clockMs)
            -- Real Transport drop (out-of-range speaker -> populates CAN_HEAR_RANGE trace)
            Transport.Deliver({ id = "npc_far_trace", x = 5000, y = 5000, z = 0, alive = true }, clockMs, {
                eventRef = "trace_drop_1",
                eventType = "perf.trace_drop",
                poolID = "semantic.world.weather.rain",
                text = "Far away line",
                lane = "beat",
            })
            local traces = DebugModel.CollectDecisionTraces(10)
            assert(#traces >= 2, "DebugModel must capture real director_eval and transport_drop traces when Audit ON")
            local sawDirectorScore = false
            local sawTransportDrop = false
            for i = 1, #traces do
                if string.find(traces[i].detail, "score=", 1, true) ~= nil then sawDirectorScore = true end
                if string.find(traces[i].detail, "drop=CAN_HEAR_RANGE", 1, true) ~= nil then sawTransportDrop = true end
            end
            assert(sawDirectorScore == true, "real ConversationDirector.EvaluateCandidate score/threshold must appear in traces")
            assert(sawTransportDrop == true, "real SpeechTransport CAN_HEAR_RANGE drop must appear in traces")
            diag.BeatsAuditEnabled = false
        end

        -- Verify Phase C5/C5R1 production GroupBanter dynamicResponder + real .convo blueprint offerIDs
        local bpPath = "Contents/mods/ProjectHoomans/common/media/translation/EN/ConvoBlocks/blueprints/suggest_blueprints.convo"
        local bpFh = assert(io.open(bpPath, "r"), "suggest_blueprints.convo must exist")
        local bpSrc = bpFh:read("*a")
        bpFh:close()
        local validBlueprints = {}
        for choiceId in string.gmatch(bpSrc, "choice%s+([%w_%.]+)%s*:") do
            validBlueprints[choiceId] = true
        end

        capturePackets = true

        require("PNC/Core/Spatial/PNC_SpatialIndex")
        local dynA = { id = "npc_dyn_a", name = "Alice", x = 102, y = 100, z = 0, alive = true, presenceState = "live" }
        local dynBusy = { id = "npc_dyn_busy", name = "BusyBob", x = 103, y = 100, z = 0, alive = true, presenceState = "live", runtime = { target = { id = "z1" } } }
        local dynCalm = { id = "npc_dyn_calm", name = "CalmCara", x = 104, y = 100, z = 0, alive = true, presenceState = "live" }
        PNC.SpatialIndex.UpdateNPC(dynA)
        PNC.SpatialIndex.UpdateNPC(dynBusy)
        PNC.SpatialIndex.UpdateNPC(dynCalm)

        -- 1. Production ambient.group_banter hook: real blueprint offers + dynamic Turn-2 responder (CalmCara)
        local banterOk, banterTid = Beats.Emit("ambient.group_banter", {
            anchor = dynA,
            topic = "road_morale",
        }, clockMs + 12000)
        assert(banterOk == true and banterTid ~= nil, "production ambient.group_banter hook must emit")
        local banterThread = Beats.ActiveThreads[banterTid]
        assert(type(banterThread) == "table" and type(banterThread.resolveNextTurn) == "function",
            "production ambient.group_banter must wire dynamicResponder resolveNextTurn")
        local banterOpenOffers = nil
        for i = 1, #capturedPackets do
            local a = capturedPackets[i].args
            local af = type(a) == "table" and type(a.ambientFlavor) == "table" and a.ambientFlavor or nil
            local sp = type(a) == "table" and (a.npcID or a.speakerID or (af and af.npcID)) or nil
            local offs = (af and type(af.offerIDs) == "table" and #af.offerIDs > 0 and af.offerIDs)
                or (type(a) == "table" and type(a.offerIDs) == "table" and #a.offerIDs > 0 and a.offerIDs)
                or nil
            if tostring(sp or "") == "npc_dyn_a" and offs then
                banterOpenOffers = offs
            end
        end
        assert(type(banterOpenOffers) == "table" and #banterOpenOffers >= 1,
            "solo production ambient.group_banter must emit real blueprint offerIDs")
        for i = 1, #banterOpenOffers do
            assert(validBlueprints[banterOpenOffers[i]] == true,
                "banter offerID '" .. tostring(banterOpenOffers[i]) .. "' must exist in suggest_blueprints.convo")
        end

        local firedDyn = Beats.Pump(clockMs + 18000)
        assert(firedDyn >= 1, "production ambient.group_banter dynamic Turn-2 responder (CalmCara) must fire")
        local sawCalmCara = false
        for i = 1, #capturedPackets do
            local a = capturedPackets[i].args
            local af = type(a) == "table" and type(a.ambientFlavor) == "table" and a.ambientFlavor or nil
            local sp = type(a) == "table" and (a.npcID or a.speakerID or (af and af.npcID)) or nil
            if tostring(sp or "") == "npc_dyn_calm" then
                sawCalmCara = true
            end
        end
        assert(sawCalmCara == true, "dynamic Turn-2 responder must resolve CalmCara (skipping BusyBob)")

        -- 2. Production environment.player_exposure hook: real weather blueprint offerIDs
        local expBefore = #capturedPackets
        local expOk, expTid = Beats.Emit("environment.player_exposure", {
            anchor = dynA,
            condition = "exposed_rain",
        }, clockMs + 26000)
        assert(expOk == true and expTid ~= nil, "production environment.player_exposure hook must emit")
        local expOffers = nil
        for i = expBefore + 1, #capturedPackets do
            local a = capturedPackets[i].args
            local af = type(a) == "table" and type(a.ambientFlavor) == "table" and a.ambientFlavor or nil
            local offs = (af and type(af.offerIDs) == "table" and #af.offerIDs > 0 and af.offerIDs)
                or (type(a) == "table" and type(a.offerIDs) == "table" and #a.offerIDs > 0 and a.offerIDs)
                or nil
            if offs then expOffers = offs end
        end
        assert(type(expOffers) == "table" and #expOffers >= 1,
            "production environment.player_exposure must emit weather blueprint offerIDs")
        for i = 1, #expOffers do
            assert(validBlueprints[expOffers[i]] == true,
                "exposure offerID '" .. tostring(expOffers[i]) .. "' must exist in suggest_blueprints.convo")
        end
        capturePackets = false
    end)
end)

return T.finish("conversation_director.convo_beat_performance")
