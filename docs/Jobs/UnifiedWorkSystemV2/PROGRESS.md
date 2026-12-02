# Progress: UnifiedWorkSystemV2

- **Parent Goal:** IN PROGRESS (Phases W0–W2 ACCEPTED — Proceeding to Phase W3)
- **Current Phase:** Phase W3 — Unified `WorkToilRunner` VM & High-Fidelity Abstract/Live Domains
- **Primary Repo:** `/home/psychopatz/Zomboid/Workshop/ProjectHoomans` (`main`)

## Accepted Phases
- **Phase W0 — Immediate Unblock & Critical Hotfix (`TEST_VERIFIED`, commit `6e70e37d1`):**
  - 3-state `WorldEffectService` wait fix, legacy `work:12` zombie self-repair, `pendingCorpseOrderCount` exclusion + cap `4`, `WORK_POLICY_CHANGED` + `WorkRepository.Revision` + `P1..P4` autonomous work precedence, `PCUtil.sort` replacements.
- **Phase W1 — Chunk-Indexed `WorldEffectJournal` & `WorldAgeHours` Clocks (`TEST_VERIFIED`, commit `492b62f22`):**
  - 8x8 chunk index (`byChunk`), O(1) `LoadGridsquare` -> `dirtyChunks`, 4/tick server `finish` drain, 3-state `TREE_REMOVE`, immediate ModData pruning + 20-entry debug ring buffer, `WorldClock.GetWorldAgeHours()` abstract work/retry clocks.
- **Phase W2 — Pull-Based `WorkGiver` Registry, `WorkBlackboard` & Unified `WorkZoneService` (`TEST_VERIFIED`):**
  - Added `WorkDefinitions.PRIORITY`, `WorkDefinitions.JobForOperation`, and `WorkPolicy.WorkServicePriority`; fixed `PNC_WorkZoneService_Dispatch.lua`; added `WorkZoneService.UpsertZone` and unified Farming, Lumber, Fishing, and CorpseHaul zone sync onto `WorkZoneService` + `WorkBlackboard`.
  - Implemented `PNC.WorkBlackboard` (`PNC_WorkBlackboard.lua`): event-driven dirty flags (zone edit, `LoadGridsquare`, zombie death, storage delta, claim release), bounded `<= 64` tiles/slice cursor scanning, bounded `128`-entry Known-Corpse ledger per base, and O(1) `HasAnyDirty()`.
  - Implemented `PNC.WorkGivers` (`PNC_WorkGivers.lua`): `OrderQueue`, `CorpseHaul`, `Farming`, `Lumber`, `Fishing` givers with strict `P1 -> P2 -> P3 -> P4` evaluation, early short-circuit, and atomic `Tasking.Claims` contention safety; wired into `PNC_WorkTaskProvider_Assignment.lua` and `PNC_Production.lua`.
  - Added O(1) idle fast-path in `PNC_WorkService_Scheduler_Pump.lua` when 0 active orders and 0 dirty boards exist.
  - Added `tests/pnc_w2_work_giver_blackboard_smoke.lua` and updated `tests/pnc_mp_server_file_guard_smoke.lua` (`1163` server files); verified 14/14 focused smokes, `pz-kahlua-lint --severity=ERROR` = 0 errors, and `git diff --check` clean.

## Next Chunk (Single Active Target)
- **Phase W3 — Unified `WorkToilRunner` VM & High-Fidelity Abstract/Live Domains:** Wire compiled `WorkScenario/Defs/Colony.lua` (`workDefs`) as single metadata truth, route `FARMING`/`LUMBER`/`FISHING`/`CORPSE_HAUL` through `WorkToilRunner.RunToilStep` & `AbortOrder`, retire Farming shadow tiles in favor of direct `SFarmingSystem` (`SPlantGlobalObject`) mutation + `FARM_PLOW` WorldEffect + `gos_farming.bin` caps/dead-plot cleanup, add `CORPSE_TRANSFER` dump auto-retarget + `HoursForCorpseRemoval` decay expiry + opt-in `DISPOSE` toggle (hard-protecting `PNC_DeathMarkerID` & player corpses), refactor `BUILD_OBJECT_SPAWN` for dedicated MP servers without `requesterOnlineID`/`getSpecificPlayer(0)` (+ material refund on player conflict), and retire legacy duplicate Tasking providers (`"farming"`, `"lumber"`, standalone `"fishing"`).
