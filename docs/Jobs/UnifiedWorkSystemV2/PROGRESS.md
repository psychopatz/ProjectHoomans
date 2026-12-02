# Progress: UnifiedWorkSystemV2

- **Parent Goal:** IN PROGRESS (Phase W0 ACCEPTED — Proceeding to Phase W1)
- **Current Phase:** Phase W1 — Chunk-Indexed `WorldEffectJournal` & `WorldAgeHours` Clocks
- **Primary Repo:** `/home/psychopatz/Zomboid/Workshop/ProjectHoomans` (`main`)

## Accepted Phases
- **Phase W0 — Immediate Unblock & Critical Hotfix (`TEST_VERIFIED`):**
  - Adopted strict 3-state `{ status = "APPLIED" | "RETRY_WAIT" | "TERMINAL_DROP", reason = ... }` return handling in `PNC_WorldEffectService_Reconciliation.lua` (`applyEntry`) with backward-safe handling that never marks `WORLD_EFFECT_PENDING` or `RETRY_WAIT` as `APPLIED`.
  - Migrated `PNC_CorpseHaulService_WorkAdapter_Transfer.lua` (`deferredWait`, `finishDeferredTransfer`, `applyDeferredTransfer`) and `PNC_CorpseHaulService_WorkAdapter_Tick.lua` to the 3-state contract.
  - Added load-time & active-reconciliation self-repair for legacy zombified `WORLD_EFFECT_PENDING` orders (`effect.state == "APPLIED"`) in `PNC_WorldEffectService_Reconciliation.lua` (`RebuildIndex`) and `PNC_CorpseHaulService_Reconciliation_Active.lua`.
  - Excluded `WORLD_EFFECT_PENDING` from `pendingCorpseOrderCount` (`PNC_CorpseHaulService_World_Helpers.lua`) and raised `MAX_PENDING_CORPSE_ORDERS_PER_BASE` from `1` to `4` (`PNC_CorpseHaulService.lua`).
  - Wired `WORK_POLICY_CHANGED` emission in `PNC_ColonyManagement_ColonistActions.lua` (`setJobPermission`), registered it in `PNC_Tasking_EventInbox.lua` and `IMMEDIATE_INVALIDATE_CAUSES` (`PNC_Tasking_Evaluation.lua`), and maintained monotonic `WorkRepository.Revision` / `State.revision` (`PNC_WorkRepository.lua`).
  - Updated `PNC_WorkTaskProvider_Assignment.lua` & `PNC_TaskPriority.lua` so autonomous colony work respects `P1 > P2 > P3 > P4` regardless of raw `order.priority` differences while keeping `FORCED_ORDER` precedence for manual commands.
  - Replaced bare `table.sort` in `PNC_WorldEffectService_Reconciliation.lua` (`candidateKeys`) and `PNC_CorpseHaulService_World_Helpers.lua` (`numericKeys`) with `PCUtil.sort`.
  - Added `tests/pnc_w0_work_unblock_smoke.lua`; verified 14/14 focused smokes (including `pnc_mp_server_file_guard_smoke` and `pnc_u1_work_foundation_unification_smoke`), `pz-kahlua-lint --severity=ERROR` = 0 errors, and `git diff --check` clean.

## Next Chunk (Single Active Target)
- **Phase W1 — Chunk-Indexed `WorldEffectJournal` & `WorldAgeHours` Clocks:** Index pending effects by 8x8 chunk key (`cx:cy`), convert `Events.LoadGridsquare` to O(1) `dirtyChunks[cx:cy] = true` drained in server `finish` at `<= 4` effects/tick, standardize `CORPSE_TRANSFER` and `TREE_REMOVE` onto 3-state contract with immediate ModData pruning + 20-entry in-memory debug ring buffer, and migrate abstract work duration/decay/retry clocks to `GameTime:getWorldAgeHours()`.
