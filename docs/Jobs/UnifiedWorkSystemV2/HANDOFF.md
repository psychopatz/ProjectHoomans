# Handoff: UnifiedWorkSystemV2

## Session Snapshot
- **Updated At:** 2026-12-02T03:15:00Z
- **Mode:** `committed_handoff` (`phase_commit: self`)
- **State:** `CLEAN_CHECKPOINT`
- **Parent Goal:** IN PROGRESS — Phase W0 complete, continuing automatically to Phase W1
- **Repo:** `/home/psychopatz/Zomboid/Workshop/ProjectHoomans` (`main`)
- **Participant Repo Note:** `/home/psychopatz/Zomboid/Workshop/psychopatzCore` untouched (4 unrelated dirty Travel/SurvivorWorld files preserved).

## What Became True (Phase W0 — `TEST_VERIFIED`)
1. `PNC_WorldEffectService_Reconciliation.lua` enforces strict 3-state `{ status = "APPLIED" | "RETRY_WAIT" | "TERMINAL_DROP" }` handling and self-repairs legacy zombified `work:12` orders (`status == "WORLD_EFFECT_PENDING"` with `effect.state == "APPLIED"`).
2. `PNC_CorpseHaulService_WorkAdapter_Transfer.lua` + `_Tick.lua` use 3-state returns; `pendingCorpseOrderCount` excludes `WORLD_EFFECT_PENDING`; `MAX_PENDING_CORPSE_ORDERS_PER_BASE = 4`.
3. `setJobPermission` emits `WORK_POLICY_CHANGED` (in `IMMEDIATE_INVALIDATE_CAUSES`), `WorkRepository.Revision` increments monotonically on `Put`/`Remove`/`MarkDirty`/`Import`, and autonomous colony work prioritizes `P1 > P2 > P3 > P4` ahead of arbitrary `order.priority` differences while keeping `FORCED_ORDER`.
4. Bare `table.sort` removed from `candidateKeys` and `numericKeys` via `PCUtil.sort`.
5. Validation: 14/14 focused smokes pass (`pnc_w0_work_unblock_smoke`, `pnc_mp_server_file_guard_smoke`, `pnc_u1_work_foundation_unification_smoke`, etc.); `pz-kahlua-lint --severity=ERROR` = 0 errors; `git diff --check` clean.

## Exact Resume Action (Phase W1)
1. Add 8x8 chunk indexing (`byChunk[cx:cy]`) + O(1) `dirtyChunks[cx:cy] = true` in `LoadGridsquare` + 4/tick drain in server `finish` (`PNC_WorldEffectService_*`).
2. Standardize `CORPSE_TRANSFER` and `TREE_REMOVE` onto 3-state contract, prune `APPLIED`/`TERMINAL_DROP` from ModData, and retain a 20-entry in-memory debug ring buffer.
3. Introduce `WorldAgeHours` clock helper (`GameTime:getWorldAgeHours()` with test seam) and migrate abstract work duration, decay expiry, and retry clocks.
4. Add W1 smoke tests, lint, update docs, commit locally, and continue to W2.
