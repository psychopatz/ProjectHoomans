# UnifiedWorkSystemV2 — Architecture Contract

> **Status:** `READY FOR USER LIVE TEST` — All developer-verifiable phases (W0–W5) are implemented, `TEST_VERIFIED`, lint-clean (`pz-kahlua-lint --severity=ERROR` = 0 errors), and adversarially audited. Native Project Zomboid SP/MP live playtesting remains user-owned.

## 1. Purpose & Authority Boundary
Deliver a single-authority, pull-based, Kahlua2-friendly, SP/MP server-authoritative colony work architecture in **ProjectHoomans** that bridges **Live** and **Abstract** simulation—including world-mutating chores (Corpse Hauling, Farming, Lumber, Fishing, Construction)—without split task providers, stale pre-queued chore deadlocks, or unbounded world scans.

- **Primary Owner:** `ProjectHoomans` (`42.20/media/lua/server/PNC/Production/`, `server/PNC/Tasking/`, `shared/PNC/Core/Production/`).
- **Zero Split Systems:** `PNC.WorkService` + `PNC.Tasking` (`"work"` provider) is the single authoritative owner for colony labor. Retire legacy duplicate providers (`"farming"`, `"lumber"`, standalone `"fishing"` in `PNC_FishingExecutor.lua`).
- **No `psychopatzCore` Gameplay Policy:** `psychopatzCore` owns only reusable mechanisms (`PC_GridRegion`, `PC_ZoneRegistry`, `PC_Util`, `Events`, `Inventory`). All colony work policy stays in `ProjectHoomans`.

## 2. Verified Engine Constraints (Project Zomboid Build 42.22 + Kahlua2)
1. **Independent Actor vs. World Locality (SP & MP):** Chunk loading is per-square across all connected players, not per-base or per-NPC. An `ABSTRACT` NPC can act on a loaded square, and a `LIVE` NPC can target an unloaded destination. Never couple `record.presenceState` to `square ~= nil`.
2. **Engine Global Systems vs. Chunk-Bound Objects:**
   - **Farming (`SFarmingSystem` / `SPlantGlobalObject`):** Verified in vanilla `SFarmingSystem.lua` and `SPlantGlobalObject.lua`—once plowed, `SPlantGlobalObject` persists in `gos_farming.bin` and ticks growth, rain watering, drying, disease, and seasons every 10 in-game minutes even while unloaded. `plant:seed(typeOfSeed, skill)` and `plant:water(nil, uses)` work safely when `plant:getSquare() == nil`, and Java invokes `stateToIsoObject(isoObject)` + `sendObjectChange(NAME/SPRITE)` + `transmitModData()` automatically on chunk load. Only initial `SFarmingSystem:plow(square)` requires a loaded square.
   - **Build 42.22 `gos_farming.bin` Ceiling:** `SliceY.SliceBuffer` has a 10 MiB cap; cap Colony Farming Zones (default max 144 tiles/zone, 512 tiles/base) and clean up dead/abandoned plots via `system:removePlant(plant)`.
   - **Corpses (`IsoDeadBody`), Trees (`IsoTree`), Structures (`IsoThumpable`/`IsoObject`):** Chunk-bound (`map_X_Y.bin`), requiring loaded squares to mutate.
   - **Build 42 Corpse MP Replication (Verified in `IsoGridSquare.java`):** `IsoGridSquare.removeCorpse(body, false)` natively broadcasts `RemoveCorpseFromMap` via `INetworkPacket.sendToRelative` on dedicated servers (line 3035). `IsoGridSquare.addCorpse(body, false)` does **not** send on dedicated servers (line 3070), so server moves/placements must call `GameServer.sendCorpse(body)` / `sendCorpse(body)` (`PNC_BodyLifecycle_World.lua:announceCorpse`).
   - **Build 42 Corpse Item Serialization Hazard:** Never call `IsoDeadBody:getItem()` during broad scans (`BufferOverflowException` risk).
3. **Kahlua2 Safety:** Zero no-comparator `table.sort(list)` calls (always `PCUtil.sort(list, comparator)`). Zero per-tick full-zone scans or idle allocations. Drive abstract progress, growth catch-up, and decay from `GameTime:getWorldAgeHours()`, never wall-clock ms.
4. **FPS-Dip Movement Protection:** Delegate live travel stall detection to `PNC_WorkToilRunner.ObserveLiveApproach` + `PNC.PathService.GetMovementRecoveryState` (respecting `watchable == false` / `nativeBackoff` below 20 FPS).

## 3. Core Architecture Pillars

### Pillar A: Dual-Source Work Discovery (Durable Bills + Pull-Based `WorkGiver`s)
1. **Durable Project Queue (`PNC.WorkRepository`):** Only player-authored persistent work remains persisted as `WorkOrder`s (`CRAFT`, `DISASSEMBLE`, `CONSTRUCT`, `RECONSTRUCT`, `DECONSTRUCT`, `BUILD_OBJECT`, `RESEARCH`, `READ_BOOK`, `PROVISION_PICKUP`, `WORK_ITEM_PICKUP`, `WORK_ITEM_RETURN`). Maintain monotonic `Repository.Revision` on every `Put`, `Remove`, and `MarkDirty`.
2. **Pull-Based `WorkGiver` Registry (`PNC.WorkGivers`):** Dynamic chores (`CORPSE_HAUL`, `FARMING`, `LUMBER`, `FISHING`) do not pre-materialize idle durable orders. Each registers `{ id, job, operation, HasWork(baseId), PullTicket(baseId, record, claims) }`.
3. **Strict Priority Precedence:** `FORCED_ORDER` (direct player assignment/manual) > autonomous colony work. Inside autonomous colony work, **colonist `WorkPolicy` (`P1 > P2 > P3 > P4`) is primary**, breaking ties by `order.priority`/urgency, age, and `taskId`. `setJobPermission` MUST emit `WORK_POLICY_CHANGED` (in `IMMEDIATE_INVALIDATE_CAUSES`).

### Pillar B: Dirty-State `WorkBlackboard` & Unified `WorkZoneService`
- Per-base in-memory `WorkBlackboard` (`dirty`, `approxCount`, bounded target cache, scan cursor) dirtied only on zone edit, `LoadGridsquare`, zombie death in zone, storage delta, crop tick, or claim release.
- Bounded scanning: max **64 tiles/slice** when dirty; O(1) zero-work on idle bases.
- Fix `PNC_WorkZoneService_Dispatch.lua` (`WorkPolicy.WorkServicePriority`, `Definitions.PRIORITY`) and unify Farming, Lumber, Fishing, and CorpseHaul zones onto `WorkZoneService` + `PNC.Tasking.Claims`.

### Pillar C: Unified Toil VM (`PNC.WorkToilRunner` v2) & CodeBuilder IR
- Wire compiled `WorkScenario/Defs/Colony.lua` (`workDefs`) as the single metadata source for `toilSteps`, `executionPolicy`, `usesFatigueGate`, `toolTag`, and capability tags.
- `PNC_WorkTaskProvider.Tick` drives all `WorkDef`-backed operations through `RunToilStep`:
  `ENSURE_TOOLS -> COLLECT_INPUTS -> APPROACH_TARGET -> WORK_TARGET -> COMMIT_MUTATION -> DELIVER_OUTPUTS`
- Shared `toilIndex`, `stepProgress`, `targetCoords`, `WorldAgeHours` travel/work math, `WorkFatigueGate`, tool wear, and `WorkOutputService` across Live and Abstract modes. `AbortOrder` handles deterministic teardown on every cancel/preempt/death.

### Pillar D: Chunk-Indexed `WorldEffectJournal` (`PNC.WorldEffectService` v2)
- **Strict 3-State Result Contract:** Every handler returns `{ status = "APPLIED" | "RETRY_WAIT" | "TERMINAL_DROP", reason = "..." }`. Never treat a wait return as `APPLIED`.
- **8x8 Chunk Indexing + Coalesced `LoadGridsquare`:** Index pending effects by `cx:cy`. `Events.LoadGridsquare` only marks `dirtyChunks[cx:cy] = true`; server `finish` drains at max **4 effects/tick**.
- **Decoupled From Worker Caps:** Committed effects release the worker immediately and never count against active dispatch caps.
- **Live-World-Wins Conflict Resolution & Pruning:** Never overwrite player structures or duplicate loot; immediately prune `APPLIED`/`TERMINAL_DROP` from `GlobalModData` (keep 20-entry in-memory debug ring buffer).

## 4. World-Mutating Domain Fidelity Contracts
- **Farming (`FARMING`):** Retire shadow `EnsureAbstractTiles`/`advanceAbstractGrowth`. Mutate `SFarmingSystem` (`SPlantGlobalObject`) directly for unloaded `SEED`/`WATER`/`CURE`/`HARVEST` (using vanilla `getVegetablesNumber` + `seedPerVeg` + `WorkOutputService.FlushAbstractDelivery`). Emit `FARM_PLOW` WorldEffect only for unloaded grass/dirt tiles (with bundled seed/water + elapsed-hour catch-up on load).
- **Corpse Hauling (`CORPSE_HAUL`):** Known-Corpse Ledger in `WorkBlackboard` (cap 128/base, observed corpses only).
  - **Default Mode (`MOVE`):** Compact (~100 byte) `CORPSE_TRANSFER` effect; in-place `Lifecycle.Corpses.Move` when both ends load (zero visual/container vaulting; preserves `PNC_CorpseDumpLootService`), auto-retargeting to nearest free tile in `destinationRegion` if occupied, and expiring via `TERMINAL_DROP (CORPSE_DECAYED)` past `HoursForCorpseRemoval`.
  - **Opt-In Mode (`DISPOSE`):** Optional zone/sandbox performance toggle removing ordinary zombie corpses on source load via `source:removeCorpse(corpse, false)` (verified MP broadcast). **Hard Safety Rule:** Corpses with `PNC_DeathMarkerID` (named NPCs/colonists) or player corpses ALWAYS use `MOVE` and are NEVER auto-disposed.
- **Lumber (`LUMBER`):** Chunk-indexed `TREE_REMOVE` with 3-state return contract, `treeSignature` verification, and automatic ModData pruning of reconciled entries.
- **Construction (`BUILD_OBJECT`):** Enqueue `BUILD_OBJECT_SPAWN` on abstract completion (commit materials + award XP immediately) and spawn server-authoritatively on chunk load without requiring `requesterOnlineID`/`getSpecificPlayer(0)`; refund materials to `ColonyStorageService` on player-conflict `TERMINAL_DROP`.

## 5. Complexity Contract
- Idle tick: O(1). Candidate evaluation: O(enabled jobs <= 10) with `P1 -> P4` short-circuit. Zone scan: <= 64 tiles/slice. WorldEffect drain: <= 4 effects/tick. Debug UI closed: zero allocations.
