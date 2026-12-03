-- Consolidated ProjectHoomans domain test suite: presence_body/presence_body_runtime_scale_d (1 case)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("presence_body.presence_body_runtime_scale_d", function()
    T.test("lightweight_runtime_simulation_stress", function()
        -- uses shared kernel T
        local Simulator = require "tests/support/lightweight_runtime_simulator"

        local baseOptions = {
            worldSeed = 123456,
            actorCount = 100,
            nearbyActors = 14,
            expectedPromotedActors = 6,
            zombieCount = 40,
            playerCount = 1,
            clientCount = 1,
            simulatedMs = 15000,
            stepMs = 50,
            deepDurationMs = 5000,
            quiet = true,
        }

        local function withMode(mode, overrides)
            local opts = {}
            for k, v in pairs(baseOptions) do opts[k] = v end
            for k, v in pairs(overrides or {}) do opts[k] = v end
            opts.profilerMode = mode
            return Simulator.New(opts):Run()
        end

        -- 10. L2 mutation storm: rapid logical knowledge mutations coalesce without synchronous flushes.
        local mutStormReport = withMode("OFF", {
            actorCount = 100,
            simulatedMs = 6000,
            knowledgeMutationIntervalMs = 250,
        })
        print("MUT_STRM:" .. Simulator.FormatSummary(mutStormReport))
        T.equal(mutStormReport.SafePhaseFailures, 0, "MUT_STORM SafePhase failures")
        T.truthy(mutStormReport.LogicalCommits >= 20,
            "MUT_STORM must exercise >= 20 logical commits, got "
                .. tostring(mutStormReport.LogicalCommits))
        T.equal(mutStormReport.GlobalSaveCalls, 1,
            "MUT_STORM must coalesce global flushes to 1 OnSave call")
        T.truthy(mutStormReport.PersistencePumps < mutStormReport.LogicalCommits,
            "MUT_STORM pumps (" .. tostring(mutStormReport.PersistencePumps)
                .. ") must be < logical commits (" .. tostring(mutStormReport.LogicalCommits) .. ")")
        T.truthy(mutStormReport.SerializationAttempts <= 20,
            "MUT_STORM must not re-serialize unchanged abstract actors, got "
                .. tostring(mutStormReport.SerializationAttempts))
        T.truthy((mutStormReport.CoreRuntimeStoreSaves or 0) <= 2,
            "MUT_STORM CoreRuntimeStoreSaves <= 2, got "
                .. tostring(mutStormReport.CoreRuntimeStoreSaves))
        T.equal(mutStormReport.DirtyRecordsEnd, 0, "MUT_STORM dirty records at end must be 0")
        T.equal(mutStormReport.TerminalPersistenceOutcomes, 0, "MUT_STORM terminal errors must be 0")
        T.equal(mutStormReport.RetryablePersistenceFailures, 0, "MUT_STORM retryable failures must be 0")

        -- 11. L3 mixed-capability domain deltas + revision-gap repair scenario.
        local netDeltaReport = withMode("OFF", {
            actorCount = 100,
            playerCount = 2,
            clientCount = 2,
            simulatedMs = 8000,
            mixedCapabilities = true,
            injectRevisionGap = true,
        })
        print("NET_DLT: " .. Simulator.FormatSummary(netDeltaReport))
        T.equal(netDeltaReport.SafePhaseFailures, 0, "NET_DELTA SafePhase failures")
        T.truthy((netDeltaReport.PresenceDeltas or 0) > 0, "NET_DELTA modern client received presence deltas")
        T.truthy((netDeltaReport.CombatDeltas or 0) > 0, "NET_DELTA modern client received combat deltas")
        T.truthy((netDeltaReport.FallbackSnapshots or 0) > 0,
            "NET_DELTA legacy fallback client must receive full snapshots")
        T.truthy((netDeltaReport.RepairSnapshots or 0) >= 1,
            "NET_DELTA injected revision gap must produce targeted repair snapshot")

        -- 12. L4 zombie-pressure scenario (Z=200 nearby ordinary zombies): shared census, bounded aggro.
        local zPressureReport = withMode("OFF", {
            actorCount = 100,
            nearbyActors = 14,
            expectedPromotedActors = 6,
            zombieCount = 200,
            simulatedMs = 15000,
        })
        print("Z_PRESS: " .. Simulator.FormatSummary(zPressureReport))
        T.equal(zPressureReport.SafePhaseFailures, 0, "Z_PRESSURE SafePhase failures")
        T.equal(zPressureReport.PerNpcGlobalZombieScans, 0,
            "Z_PRESSURE must perform 0 per-NPC global zombie scans")
        T.equal(zPressureReport.Materializations, 9,
            "Z_PRESSURE must still materialize all 9 active NPCs")
        T.truthy((zPressureReport.MaterializationAttempts or 0) <= 55,
            "Z_PRESSURE MaterializationAttempts must stay <= 55; got "
                .. tostring(zPressureReport.MaterializationAttempts))
        T.truthy((zPressureReport.ZombieAggroProcessed or 0) > 0
            and (zPressureReport.ZombieAggroProcessed or 0) <= 9500,
            "Z_PRESSURE ZombieAggroProcessed must stay active yet throttled; got "
                .. tostring(zPressureReport.ZombieAggroProcessed))

        -- 13. L4 idle zero-live scenario (Z=200, L=0): slow census cadence and 0 aggro work.
        local idleZeroReport = withMode("OFF", {
            actorCount = 100,
            nearbyActors = 0,
            expectedPromotedActors = 0,
            zombieCount = 200,
            simulatedMs = 15000,
        })
        print("IDLE_0:  " .. Simulator.FormatSummary(idleZeroReport))
        T.equal(idleZeroReport.SafePhaseFailures, 0, "IDLE_ZERO SafePhase failures")
        T.equal(idleZeroReport.PerNpcGlobalZombieScans, 0,
            "IDLE_ZERO must perform 0 extra zombie scans")
        T.equal(idleZeroReport.ZombieAggroProcessed, 0,
            "IDLE_ZERO must process 0 zombie aggro entries")
        T.equal(idleZeroReport.EndPromotedHoomansRecords, 0,
            "IDLE_ZERO must retain 0 promoted Hoomans records")
        T.truthy((idleZeroReport.CensusScans or 0) <= 20,
            "IDLE_ZERO WorldCensus scans must obey idle cadence (<= 20 over 15s); got "
                .. tostring(idleZeroReport.CensusScans))

        local recruitmentReport = withMode("OFF", {
            actorCount = 20,
            nearbyActors = 0,
            zombieCount = 0,
            simulatedMs = 100,
            recruitmentRoundtrip = true,
        })
        T.equal(recruitmentReport.RecruitmentRoundtrip, true,
            "Core adoption, recruitment, roster, persistence and promotion roundtrip")

        -- ============================================================================
        -- 14. L6 Mandatory Fast Combined Smoke (COMBINED_MATERIALIZE_COMBAT + JUMP)
        -- Full four-family fast smoke runs in parallel in pnc_lightweight_runtime_l6_smoke.lua.
        -- ============================================================================
        local CombinedWL = require "tests/support/lightweight_runtime_workloads/combined"

        local matCombatRep = Simulator.New({
            actorCount = 1, nearbyActors = 0, expectedPromotedActors = 0, zombieCount = 0,
            simulatedMs = 5500, stepMs = 50, profilerMode = "OFF", quiet = true,
            workload = CombinedWL.New({ scenario = "COMBINED_MATERIALIZE_COMBAT", fast = true }),
        }):Run()
        print("L6_MAT_CB: " .. CombinedWL.Format(matCombatRep.Workload))
        T.equal(matCombatRep.SafePhaseFailures, 0, "L6_MAT_CB SafePhase failures")
        T.truthy(matCombatRep.Workload.Promotions >= 1 and matCombatRep.Workload.CombatHits >= 1,
            "L6_MAT_CB materialized travelling hostile group and landed deterministic hits")
        T.equal(matCombatRep.Workload.LiveAtEnd, 0, "L6_MAT_CB abstracted safely after player departure")

        local fastJumpRep = Simulator.New({
            actorCount = 1, nearbyActors = 0, expectedPromotedActors = 0, zombieCount = 0,
            simulatedMs = 4000, stepMs = 50, profilerMode = "OFF", quiet = true,
            workload = CombinedWL.New({ scenario = "PLAYER_FAST_INTEREST_JUMP", fast = true }),
        }):Run()
        print("L6_JUMP:   " .. CombinedWL.Format(fastJumpRep.Workload))
        T.equal(fastJumpRep.SafePhaseFailures, 0, "L6_JUMP SafePhase failures")
        T.truthy(fastJumpRep.Workload.JumpSpawnX > 12100,
            "L6_JUMP materialized near projected route position, not departure staging")
        T.truthy(fastJumpRep.MaxPromotionsInSingleRefresh <= 4,
            "L6_JUMP respected per-refresh promotion budget")
        T.truthy(fastJumpRep.MaxMaterializationsInSingleTick <= 2,
            "L6_JUMP respected per-tick materialization budget")
    end)
end)

T.finish("presence_body.presence_body_runtime_scale_d")
