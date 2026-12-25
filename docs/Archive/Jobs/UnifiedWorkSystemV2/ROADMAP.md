# UnifiedWorkSystemV2 — Complete Roadmap & Acceptance Gates

> **Status:** `READY FOR USER LIVE TEST` — Phases W0–W5 complete and `TEST_VERIFIED` on `main`. Only user-owned native SP/MP in-game verification remains.

## Parent Goal (Completion Boundary)
Replace the fragile push-based work queue and fragmented chore executors in **ProjectHoomans** with the unified, pull-based, Kahlua2-safe, SP/MP server-authoritative **Unified Work System V2** defined in `ARCHITECTURE.md`—unblocking deadlocked corpse hauling immediately, enforcing RimWorld `P1..P4` work priorities, unifying Farming/Lumber/Fishing/CorpseHaul onto `WorkGiver` + `WorkBlackboard` + `WorkToilRunner` + `WorkZoneService`, and delivering high-fidelity, chunk-indexed `WorldEffectJournal` abstract/live parity across SP and MP.

**Done means:** All developer-side phases **W0–W5** pass their automated Kahlua2 lint, unit, scale, and MP-authority acceptance gates, documentation (`ARCHITECTURE.md`, `ROADMAP.md`, `PROGRESS.md`, `HANDOFF.md`, `docs/01_SYSTEM_MAP.md`) is reconciled to truth, and only user-owned native SP/MP in-game verification remains.

## Non-Goals
- Do **not** build a full `IsoDeadBody` visual/container vault in `GlobalModData`.
- Do **not** put ProjectHoomans gameplay policy into `psychopatzCore`.
- Do **not** touch unrelated dirty Travel/SurvivorWorld files in `psychopatzCore`.
- Do **not** launch or drive native Project Zomboid without explicit user authorization.
- Do **not** create new Git branches, push, amend, or rebase.

---

## Phases & Gates

### Phase W0 — Immediate Unblock & Critical Hotfix
*Objective:* Eliminate the live `work:12` corpse-haul deadlock, fix `P1..P4` priority wakeups/banding, fix `WorkRepository.Revision`, and remove Kahlua2 no-comparator `table.sort` hazards.
- **Deliverables:**
  1. Fix `PNC_WorldEffectService_Reconciliation.lua` (`applyEntry`) and `PNC_CorpseHaulService_WorkAdapter_Transfer.lua` (`deferredWait`) so pending waits NEVER overwrite `effect.state = "APPLIED"` (adopt `{ status = "APPLIED" | "RETRY_WAIT" | "TERMINAL_DROP", reason = ... }` with backward-safe handling).
  2. Add load-time self-repair in `WorldEffectService.RebuildIndex` / `CorpseHaulService` that recovers legacy zombified orders (`status == "WORLD_EFFECT_PENDING"` with `effect.state == "APPLIED"`).
  3. Exclude `WORLD_EFFECT_PENDING` from `pendingCorpseOrderCount` and raise `MAX_PENDING_CORPSE_ORDERS_PER_BASE` from `1` to `4`.
  4. Emit `WORK_POLICY_CHANGED` in `PNC_ColonyManagement_ColonistActions.lua` (`setJobPermission`), add `WORK_POLICY_CHANGED` to `IMMEDIATE_INVALIDATE_CAUSES` in `PNC_Tasking_Evaluation.lua`, and increment `WorkRepository.Revision` on `Put`/`Remove`/`MarkDirty`.
  5. Update `PNC_WorkTaskProvider_Assignment.lua` & `PNC_TaskPriority.lua` so within autonomous colony work, colonist `P1 > P2 > P3 > P4` takes precedence over arbitrary `order.priority` differences (while preserving `FORCED_ORDER` for manual commands).
  6. Replace no-comparator `table.sort` in `PNC_CorpseHaulService_World_Helpers.lua` (`numericKeys`) and `PNC_WorldEffectService_Reconciliation.lua` (`candidateKeys`) with `PCUtil.sort(..., comparator)`.
- **W0 Gate:** Focused regression test proves (a) `deferredWait` never marks `APPLIED`, (b) legacy zombified `work:12` self-repairs and completes, (c) changing `CorpseHaul` to `P1` wakes an idle colonist and beats `P3` jobs regardless of `order.priority`, (d) `pz-kahlua-lint` 0 errors on touched files. Commit locally, auto-continue to W1.

### Phase W1 — Chunk-Indexed `WorldEffectJournal` & `WorldAgeHours` Clocks
*Objective:* Upgrade `PNC.WorldEffectService` into a chunk-indexed, coalesced, MP-safe journal that drains on chunk load without frame spikes and never bloats ModData.
- **Deliverables:**
  1. Index all pending effects by 8x8 chunk key (`cx:cy`) alongside owner/point lookups.
  2. Convert `Events.LoadGridsquare` hook to O(1) dirty-chunk marking (`dirtyChunks[cx:cy] = true`) drained on server `finish` at `MAX_EFFECTS_PER_TICK = 4`.
  3. Standardize all registered handlers (`CORPSE_TRANSFER`, `TREE_REMOVE`) onto the 3-state `{ status, reason }` contract and auto-prune `APPLIED`/`TERMINAL_DROP` effects from ModData (keeping a 20-entry in-memory debug ring buffer).
  4. Migrate abstract work duration, decay expiry, and retry clocks from wall-clock `Core.Now()` to `GameTime:getWorldAgeHours()` (with safe test/fallback clock seam).
- **W1 Gate:** Unit tests prove chunk-coalesced drain respects 4/tick budget, `APPLIED`/`TERMINAL_DROP` prune cleanly from serialized ModData, `WorldAgeHours` fast-forward/time-leap converges deterministically, and zero bare `table.sort` calls remain. Commit locally, auto-continue to W2.

### Phase W2 — Pull-Based `WorkGiver` Registry, `WorkBlackboard` & Unified `WorkZoneService`
*Objective:* Replace push-based chore pre-queuing and full-zone polling with ONI-style dirty `WorkBlackboard` + RimWorld-style `WorkGiver` pull dispatch in strict `P1..P4` order.
- **Deliverables:**
  1. Fix `PNC_WorkZoneService_Dispatch.lua` (`WorkPolicy.WorkServicePriority`, `Definitions.PRIORITY`) and unify Farming, Lumber, Fishing, and CorpseHaul zones onto `WorkZoneService`.
  2. Implement `PNC.WorkBlackboard` (event-driven dirty flags on zone edit, `LoadGridsquare`, zombie death in zone, storage delta, claim release; bounded 64-tile incremental scan slices; bounded 128-entry Known-Corpse ledger per base).
  3. Implement `PNC.WorkGivers` registry (`OrderQueue`, `CorpseHaul`, `Farming`, `Lumber`, `Fishing`) and update `PNC_WorkTaskProvider.GetCandidates(npcId)` to scan enabled jobs in `P1 -> P2 -> P3 -> P4` order, short-circuiting on first valid highest-priority ticket.
  4. Ensure idle bases with 0 active orders and 0 dirty boards do O(1) work on `WorkService.Tick`.
- **W2 Gate:** Unit tests prove 0 idle tile scans, <= 64 tiles/slice on 361-tile zone, strict `P1 > P2 > P3 > P4` pull dispatch across all 4 chore types + durable orders, and atomic `Tasking.Claims` contention safety across multiple workers. Commit locally, auto-continue to W3.

### Phase W3 — Unified `WorkToilRunner` VM & High-Fidelity Abstract/Live Domains
*Objective:* Make `WorkToilRunner` the single execution engine backed by compiled `WorkScenario.workDefs`, retire legacy split providers, and deliver MP-safe world-mutating fidelity for Farming, CorpseHaul, Lumber, and Construction.
- **Deliverables:**
  1. Wire `WorkScenario/Defs/Colony.lua` (`workDefs`) into `WorkDefinitions` / `WorkToilRunner` as single metadata truth.
  2. Upgrade `WorkToilRunner.RunToilStep` and `AbortOrder` into the actual executor for `FARMING`, `LUMBER`, `FISHING`, and `CORPSE_HAUL` with shared Live/Abstract step parity (`toilIndex`, `stepProgress`, `WorldAgeHours` travel/work timing, `WorkFatigueGate`, tool wear, and `WorkOutputService`).
  3. **Farming Fidelity:** Retire shadow `EnsureAbstractTiles`/`advanceAbstractGrowth`; mutate `SFarmingSystem` (`SPlantGlobalObject`) directly for unloaded `SEED`/`WATER`/`CURE`/`HARVEST` (using vanilla `getVegetablesNumber` + `seedPerVeg`), add `FARM_PLOW` WorldEffect (with bundled seed/water catch-up on load), and enforce `gos_farming.bin` zone tile caps + dead-plot cleanup.
  4. **CorpseHaul Fidelity:** Implement `CORPSE_TRANSFER` auto-retarget when dump tile is occupied/blocked, `HoursForCorpseRemoval` decay expiry (`TERMINAL_DROP`), and opt-in `Dispose (Performance)` zone/sandbox mode (hard-protecting `PNC_DeathMarkerID` / player corpses).
  5. **Construction MP Fidelity:** Refactor `PNC_BuildingService_Placement.lua` to enqueue `BUILD_OBJECT_SPAWN` WorldEffect on abstract completion and spawn server-authoritatively on `LoadGridsquare` without requiring `getSpecificPlayer(0)` or an online requester (refunding materials on player-conflict `TERMINAL_DROP`).
  6. Retire legacy duplicate Tasking providers (`"farming"`, `"lumber"`, standalone `"fishing"` in `PNC_FishingExecutor.lua`) so 100% of colony labor flows through `"work"`.
- **W3 Gate:** Regression suites prove live<->abstract mid-job handoff for all 4 chores without double-accounting, real `SFarmingSystem` convergence (zero shadow tiles), `CORPSE_TRANSFER` auto-retarget + `Dispose` safety protection for named NPC corpses, dedicated-server `BUILD_OBJECT_SPAWN` without local player, and 0 legacy provider races. Commit locally, auto-continue to W4.

### Phase W4 — Medical/Scavenge Policy Alignment & Debug Observability
*Objective:* Align remaining work-adjacent policies and expose zero-cost-when-OFF diagnostics.
- **Deliverables:**
  1. Align `MedicalCare` and `Scavenge` with `WorkPolicy` priority wakeup (`WORK_POLICY_CHANGED`) while keeping critical medical emergencies in `CRITICAL_NEED` / `HIGH_WORK`.
  2. Wire "Why Not Working?" rejection summary into Colonist/Work Debug UI (backed by `WorkTaskProvider.GetDiagnostics` + `WorkBlackboard`, gated on Debug ON).
  3. Add `WorldEffectJournal` chunk-grouped view + "Force Reconcile Loaded" debug action to `PNC_WorldEffectDebugWindow.lua` (0 cost when closed).
- **W4 Gate:** Debug snapshot tests pass with zero allocations when UI/Debug is closed; UI projection tests verify accurate rejection & journal state. Commit locally, auto-continue to W5.

### Phase W5 — Multi-Scenario Scale, MP Adversarial Audit & Final Closure
*Objective:* Prove Kahlua2 safety, scaling complexity, and MP server authority across the full suite before user native SP/MP playtesting.
- **Deliverables:**
  1. Add `tests/pnc_unified_work_v2_scale_smoke.lua`: 50 abstract + 10 live colonists, 27+ corpses, split-chunk load/unload, `WorldAgeHours` time leaps, player-conflict resolution (burned corpse, chopped tree, built-over tile, plowed plot), `P1..P4` preemption, `Dispose` vs `Move` modes, and `mp_server_file_guard`.
  2. Run `pz-kahlua-lint` (`--severity=ERROR` = 0 errors across all touched/new Lua files), focused + full `ProjectHoomans` Lua test suites, and an independent read-only adversarial verification pass.
  3. Reconcile `docs/01_SYSTEM_MAP.md` and `docs/Jobs/UnifiedWorkSystemV2/{ARCHITECTURE,ROADMAP,PROGRESS,HANDOFF}.md` to `READY FOR USER LIVE TEST`.
- **W5 Gate:** All new/focused suites PASS, full Lua suite has 0 new regressions beyond documented pre-existing baseline, `pz-kahlua-lint` 0 errors, adversarial audit 0 mandatory findings, clean `git diff --check`, final local commit on `main`.
