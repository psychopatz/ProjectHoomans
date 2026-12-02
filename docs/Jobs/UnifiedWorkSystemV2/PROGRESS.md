# Progress: UnifiedWorkSystemV2

- **Parent Goal:** IN PROGRESS (Phases W0–W1 ACCEPTED — Proceeding to Phase W2)
- **Current Phase:** Phase W2 — Pull-Based `WorkGiver` Registry, `WorkBlackboard` & Unified `WorkZoneService`
- **Primary Repo:** `/home/psychopatz/Zomboid/Workshop/ProjectHoomans` (`main`)

## Accepted Phases
- **Phase W0 — Immediate Unblock & Critical Hotfix (`TEST_VERIFIED`, commit `6e70e37d1`):**
  - Adopted strict 3-state `{ status = "APPLIED" | "RETRY_WAIT" | "TERMINAL_DROP" }` handling in `WorldEffectService_Reconciliation` and `CorpseHaulService_WorkAdapter_Transfer`/`_Tick`; added legacy zombified `work:12` self-repair; excluded `WORLD_EFFECT_PENDING` from `pendingCorpseOrderCount` and raised `MAX_PENDING_CORPSE_ORDERS_PER_BASE` to `4`; wired `WORK_POLICY_CHANGED` + monotonic `WorkRepository.Revision` + `P1..P4` autonomous work precedence; replaced bare `table.sort` with `PCUtil.sort`.
- **Phase W1 — Chunk-Indexed `WorldEffectJournal` & `WorldAgeHours` Clocks (`TEST_VERIFIED`):**
  - Added 8x8 chunk indexing (`byChunk[cx:cy]`, `ChunkKey(x, y)`) in `PNC_WorldEffectService_{Context,Registry,Reconciliation}`.
  - Converted `Events.LoadGridsquare` in `PNC_WorldEffectService_Bootstrap.lua` to O(1) `Service.MarkChunkDirty(x, y)` (skipping empty chunks once indexed) and drained `dirtyChunks` on server `finish` (`DrainDirtyChunks` / `Pump`) at `MAX_EFFECTS_PER_TICK = 4`.
  - Standardized `TREE_REMOVE` (`PNC_LumberService_Trees_Access.lua`) onto the strict 3-state contract; added `PruneEffect` to `WORK_ORDER` and `LUMBER` providers to immediately prune `APPLIED`/`TERMINAL_DROP` from `GlobalModData`, retaining a 20-entry in-memory debug ring buffer (`recentHistory`, exposed in `BuildSnapshot`).
  - Added `WorldClock.SetTestWorldAgeHours`, `WORK_SECONDS_PER_GAME_HOUR`, and `ElapsedWorkSeconds` in `PNC_WorldClock.lua`, and migrated abstract work duration/retry clocks in `WorldEffectService`, `WorkService_Scheduler_Orders`, `WorkService_Progress_Accounting`, `CorpseHaulService_WorkAdapter_Tick`, and `LumberService_Execution_TreeWork` to `GameTime:getWorldAgeHours()`.
  - Replaced remaining bare `table.sort` calls in `Production/` (`PNC_WorldEffectService_Snapshot`, `PNC_ResearchRepository`, `PNC_ResearchService_Knowledge`) with `PCUtil.sort`.
  - Added `tests/pnc_w1_world_effect_journal_clock_smoke.lua`; verified 16/16 focused smokes, `pz-kahlua-lint --severity=ERROR` = 0 errors, and `git diff --check` clean.

## Next Chunk (Single Active Target)
- **Phase W2 — Pull-Based `WorkGiver` Registry, `WorkBlackboard` & Unified `WorkZoneService`:** Fix `PNC_WorkZoneService_Dispatch.lua` (`WorkPolicy.WorkServicePriority`, `Definitions.PRIORITY`), unify Farming/Lumber/Fishing/CorpseHaul zones onto `WorkZoneService`, implement `PNC.WorkBlackboard` (event-driven dirty flags, <= 64 tiles/slice cursor scan, bounded 128-entry Known-Corpse ledger), implement `PNC.WorkGivers` (`OrderQueue`, `CorpseHaul`, `Farming`, `Lumber`, `Fishing`) + strict `P1..P4` pull short-circuit in `PNC_WorkTaskProvider.GetCandidates`, and ensure O(1) idle `WorkService.Tick`.
