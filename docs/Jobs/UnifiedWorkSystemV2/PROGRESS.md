# Progress: UnifiedWorkSystemV2

- **Parent Goal:** IN PROGRESS (Phases W0–W3 ACCEPTED — Proceeding to Phase W4)
- **Current Phase:** Phase W4 — Medical/Scavenge Policy Alignment & Zero-Cost Debug Observability
- **Primary Repo:** `/home/psychopatz/Zomboid/Workshop/ProjectHoomans` (`main`)

## Accepted Phases
- **Phase W0 — Immediate Unblock & Critical Hotfix (`TEST_VERIFIED`, commit `6e70e37d1`):**
  - 3-state `WorldEffectService`, legacy `work:12` repair, `pendingCorpseOrderCount` fix + cap `4`, `WORK_POLICY_CHANGED` + `WorkRepository.Revision` + `P1..P4` precedence, `PCUtil.sort`.
- **Phase W1 — Chunk-Indexed `WorldEffectJournal` & `WorldAgeHours` Clocks (`TEST_VERIFIED`, commit `492b62f22`):**
  - 8x8 chunk index, O(1) `LoadGridsquare` -> `dirtyChunks`, 4/tick drain, 3-state `TREE_REMOVE`, immediate ModData pruning + 20-entry debug ring buffer, `WorldClock.GetWorldAgeHours()` clocks.
- **Phase W2 — Pull-Based `WorkGiver` Registry, `WorkBlackboard` & Unified `WorkZoneService` (`TEST_VERIFIED`, commit `9c8b5c361`):**
  - Fixed `WorkZoneService_Dispatch` + unified 4-chore zone sync, implemented `PNC.WorkBlackboard` (`<= 64` tiles/slice, 128-entry Known-Corpse ledger), implemented `PNC.WorkGivers` (`P1..P4` pull short-circuit + atomic `Tasking.Claims`), O(1) idle `WorkService.Tick`.
- **Phase W3 — Unified `WorkToilRunner` VM & High-Fidelity Abstract/Live Domains (`TEST_VERIFIED`):**
  - Wired compiled `WorkScenario/Defs/Colony.lua` (`workDefs`) into `PNC_WorkDefinitions_Constants.lua` (`GetWorkDef`, `ToilSteps`) and `PNC_WorkToilRunner.lua` (`ResolveWorkDef`, `AdvanceAbstractClock`, `COMMIT_MUTATION`, shared Live/Abstract `toilIndex`/`stepProgress`/`targetCoords`).
  - Routed `FARMING`, `LUMBER`, `FISHING`, and `CORPSE_HAUL` execution and cancellation through `WorkToilRunner.RunToilStep` & `AbortOrder` (plus `PNC_WorkTaskProvider_Lease.lua` and `PNC_WorkOutputService_LiveTick.lua` phase entry alignment).
  - **Farming:** Retired shadow `EnsureAbstractTiles`/`advanceAbstractGrowth`; mutated real `SFarmingSystem` (`SPlantGlobalObject`) directly for unloaded `SEED`/`WATER`/`CURE`/`HARVEST` (vanilla `getVegetablesNumber` + `seedPerVeg` + `WorkOutputService.FlushAbstractDelivery`) + dead-plot cleanup (`system:removePlant`); added 3-state `FARM_PLOW` WorldEffect (with bundled seed/water + elapsed `WorldAgeHours` catch-up and conflict seed refund) and `gos_farming.bin` caps (`144` tiles/zone, `512` tiles/base).
  - **CorpseHaul:** Added dump auto-retarget when occupied/blocked, `HoursForCorpseRemoval` decay expiry (`TERMINAL_DROP`), and opt-in `DISPOSE` performance mode (`source:removeCorpse(corpse, false)`) with hard protection (`IsProtectedCorpse`) for `PNC_DeathMarkerID` (named NPCs/colonists) and player corpses.
  - **Construction:** Decoupled `BUILD_OBJECT_SPAWN` from `requesterOnlineID`/`getSpecificPlayer(0)` via server-authoritative `ServerSpawnDirect` (`IsoThumpable`), enqueued `BUILD_OBJECT_SPAWN` on unloaded/abstract completion (committing materials + XP immediately), and refunded 100% materials on player-conflict `TERMINAL_DROP`.
  - Retired legacy duplicate Tasking providers (`"farming"`, `"lumber"`, standalone `"fishing"` in `PNC_FishingExecutor.lua`).
  - Added `tests/pnc_w3_unified_work_fidelity_smoke.lua`; verified 20/20 focused smokes, `pz-kahlua-lint --severity=ERROR` = 0 errors, and `git diff --check` clean.

## Next Chunk (Single Active Target)
- **Phase W4 — Medical/Scavenge Policy Alignment & Zero-Cost Debug Observability:** Align `MedicalCare` and `Scavenge` with `WORK_POLICY_CHANGED` wakeups while keeping critical medical emergencies in `CRITICAL_NEED`/`HIGH_WORK`; wire "Why Not Working?" rejection summary into Colonist/Work Debug UI and chunk-grouped `WorldEffectJournal` inspector + "Force Reconcile Loaded" debug action in `PNC_WorldEffectDebugWindow.lua` with zero allocations when Debug/UI is closed.
