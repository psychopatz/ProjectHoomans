# Progress: UnifiedWorkSystemV2

- **Parent Goal:** IN PROGRESS (Phases W0–W4 ACCEPTED — Proceeding to Phase W5)
- **Current Phase:** Phase W5 — Scale Proof, Adversarial Self-Audit & Final Closure
- **Primary Repo:** `/home/psychopatz/Zomboid/Workshop/ProjectHoomans` (`main`)

## Accepted Phases
- **Phase W0 — Immediate Unblock & Critical Hotfix (`TEST_VERIFIED`, commit `6e70e37d1`):**
  - 3-state `WorldEffectService`, legacy `work:12` repair, `pendingCorpseOrderCount` fix + cap `4`, `WORK_POLICY_CHANGED` + `WorkRepository.Revision` + `P1..P4` precedence, `PCUtil.sort`.
- **Phase W1 — Chunk-Indexed `WorldEffectJournal` & `WorldAgeHours` Clocks (`TEST_VERIFIED`, commit `492b62f22`):**
  - 8x8 chunk index, O(1) `LoadGridsquare` -> `dirtyChunks`, 4/tick drain, 3-state `TREE_REMOVE`, immediate ModData pruning + 20-entry debug ring buffer, `WorldClock.GetWorldAgeHours()` clocks.
- **Phase W2 — Pull-Based `WorkGiver` Registry, `WorkBlackboard` & Unified `WorkZoneService` (`TEST_VERIFIED`, commit `9c8b5c361`):**
  - Fixed `WorkZoneService_Dispatch` + unified 4-chore zone sync, `PNC.WorkBlackboard` (`<= 64` tiles/slice, 128-entry Known-Corpse ledger), `PNC.WorkGivers` (`P1..P4` pull short-circuit + atomic `Tasking.Claims`), O(1) idle `WorkService.Tick`.
- **Phase W3 — Unified `WorkToilRunner` VM & High-Fidelity Abstract/Live Domains (`TEST_VERIFIED`, commit `3b82306b1`):**
  - Compiled `WorkScenario/Defs/Colony.lua` (`workDefs`), `WorkToilRunner.RunToilStep`/`AbortOrder` across all 4 chores, direct `SFarmingSystem` unloaded mutation + `FARM_PLOW` + `gos_farming.bin` caps/dead-plot cleanup, `CORPSE_TRANSFER` dump auto-retarget + decay expiry + opt-in `DISPOSE` (hard-protecting `PNC_DeathMarkerID` & player corpses), dedicated-MP `BUILD_OBJECT_SPAWN` (+ conflict refund), legacy duplicate Tasking providers retired.
- **Phase W4 — Medical/Scavenge Policy Alignment & Zero-Cost Debug Observability (`TEST_VERIFIED`):**
  - Subscribed `MedicalCareExecutor_Lifecycle` to `WORK_POLICY_CHANGED` (clearing empty candidate caches immediately) while keeping critical medical emergencies in `CRITICAL_NEED` and urgent care in `HIGH_WORK`.
  - Aligned `WorldItemExecutor_Lifecycle` (`Scavenge`) with `WorkPolicy` + `WORK_POLICY_CHANGED` while never blocking urgent `rip_bandage` medical self-aid.
  - Wired on-demand "Why Not Working?" summary (`WorkTaskProvider.GetDiagnostics` + `WorkGivers` + `WorkBlackboard`, zero allocations on hot path) into `PNC_ColonistTask.lua` (also replacing bare `table.sort(providerIDs)`).
  - Added 8x8 `chunkGroups` to `PNC_WorldEffectService_Snapshot.lua`, `ForceReconcileLoaded` to `PNC_WorldEffectService_Reconciliation.lua`, server/client debug command routing (`PNC_ServerAuthorityDiagnosticCommandHandler.lua`, `PNC_ClientRequests_DebugServices.lua`), and chunk-grouped view + `"FORCE RECONCILE"` action in `PNC_WorldEffectDebugWindow.lua` (zero cost when closed).
  - Added `tests/pnc_w4_policy_debug_observability_smoke.lua`; verified 9/9 focused smokes, `pz-kahlua-lint --severity=ERROR` = 0 errors, and `git diff --check` clean.

## Next Chunk (Single Active Target)
- **Phase W5 — Scale Proof, Adversarial Self-Audit & Final Closure:** Add `tests/pnc_unified_work_v2_scale_smoke.lua` (50 abstract + 10 live colonists, 27+ corpses, split-chunk load/unload, `WorldAgeHours` time leaps, player-conflict resolution across burned corpse / chopped tree / built-over tile / plowed plot, `P1..P4` preemption, `DISPOSE` vs `MOVE`, `mp_server_file_guard`), run `pz-kahlua-lint --severity=ERROR`, run full `python3 tests/run_tests.py`, execute strict 6-point final audit, reconcile `docs/01_SYSTEM_MAP.md` and `docs/Jobs/UnifiedWorkSystemV2/*` to `READY FOR USER LIVE TEST`, and commit locally.
