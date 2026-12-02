# Handoff: UnifiedWorkSystemV2

## Session Snapshot
- **Updated At:** 2026-12-02T03:32:00Z
- **Mode:** `committed_handoff` (`phase_commit: self`)
- **State:** `CLEAN_CHECKPOINT`
- **Parent Goal:** IN PROGRESS — Phases W0–W2 complete, continuing automatically to Phase W3
- **Repo:** `/home/psychopatz/Zomboid/Workshop/ProjectHoomans` (`main`)
- **Participant Repo Note:** `/home/psychopatz/Zomboid/Workshop/psychopatzCore` untouched (4 unrelated dirty Travel/SurvivorWorld files preserved).

## What Became True (Phase W2 — `TEST_VERIFIED`)
1. `WorkZoneService_Dispatch` wired to real `WorkDefinitions.PRIORITY`, `WorkDefinitions.JobForOperation`, and `WorkPolicy.WorkServicePriority`; Farming, Lumber, Fishing, and CorpseHaul zones sync onto `WorkZoneService` + `WorkBlackboard`.
2. `PNC.WorkBlackboard` enforces `<= 64` tiles/slice bounded cursor scans, 0 idle scans, and a 128-entry Known-Corpse ledger per base.
3. `PNC.WorkGivers` (`OrderQueue`, `CorpseHaul`, `Farming`, `Lumber`, `Fishing`) + `PNC_WorkTaskProvider_Assignment` evaluate `FORCED_ORDER` then strict `P1 -> P2 -> P3 -> P4` with early short-circuit and atomic `Tasking.Claims` contention safety.
4. `WorkService.Tick` runs in O(1) when 0 active orders and 0 dirty boards exist.
5. Validation: 14/14 focused smokes PASS (`pnc_w2_work_giver_blackboard_smoke`, `pnc_mp_server_file_guard_smoke` @ 1163 files, etc.); `pz-kahlua-lint --severity=ERROR` = 0 errors; `git diff --check` clean.

## Exact Resume Action (Phase W3)
1. Wire compiled `WorkScenario/Defs/Colony.lua` (`workDefs`) into `WorkDefinitions` / `WorkToilRunner`.
2. Route `FARMING`, `LUMBER`, `FISHING`, `CORPSE_HAUL` through `WorkToilRunner.RunToilStep` & `AbortOrder` with Live/Abstract parity.
3. Farming: retire shadow `EnsureAbstractTiles`/`advanceAbstractGrowth`; mutate `SFarmingSystem` (`SPlantGlobalObject`) directly + `FARM_PLOW` WorldEffect + `gos_farming.bin` zone tile caps & dead-plot cleanup.
4. CorpseHaul: add dump auto-retarget, `HoursForCorpseRemoval` decay expiry (`TERMINAL_DROP`), and opt-in `DISPOSE` toggle (hard-protecting `PNC_DeathMarkerID` & player corpses).
5. Construction: enqueue `BUILD_OBJECT_SPAWN` on abstract completion and spawn server-authoritatively on `LoadGridsquare` without `requesterOnlineID`/`getSpecificPlayer(0)`, refunding materials on player-conflict `TERMINAL_DROP`.
6. Retire legacy duplicate Tasking providers (`"farming"`, `"lumber"`, standalone `"fishing"` in `PNC_FishingExecutor.lua`).
