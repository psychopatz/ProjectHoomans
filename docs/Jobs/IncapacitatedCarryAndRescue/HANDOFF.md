# Handoff: Incapacitated Carry & Emergent Flee-Rescue Pipeline

- `updated_at`: `2026-12-07T14:18:50Z`
- `state`: `CLEAN_CHECKPOINT`
- `evidence`: `TEST_VERIFIED`
- `mode`: `committed_handoff`
- `phase_commit`: `self`

## Current State
* **Active Phase:** `C5` (ready to begin; `C0`–`C4` completed and verified).
* **Primary Repo (`ProjectHoomans`):** `main` (Phase C4 committed locally).

## What Became True in C4
1. Added `PNC_CarryService_FleeRescue.lua` (loaded by `PNC_CarryService.lua`) with dirty/event-driven `ConsiderRescueForFleeingActor`, `ConsiderRescueForDownedActor`, bounded 2.5s `TickActiveCarry` cowardice resolve checks (`forced == false` only), and `OnCarrierReachedSafety` graceful drops.
2. Wired `PNC.BehaviorFlee.Step(record, now, zombie)` into `PNC_BehaviorSystem_Tick_Ownership.lua` so both solo and carrying fleeing NPCs move away from threats and hand off to `AbstractTraversal.BeginFarMigration`.
3. Connected dirty-driven rescue triggers in `PNC_Behavior_Flee.lua` (`StartFlee`, `Step` safe-arrival), `PNC_ShockingReactionTaskProvider.lua` (`SmartFlee` start/complete), and `PNC_Health_Incapacitation.lua` (`EnterIncapacitated`).
4. Updated `mp_server_file_guard` server inventory count to 1180.

## Validation Run
* `python3 tests/run_tests.py --case flee` -> `PASS 1/1`
* `python3 tests/run_tests.py --case reaction` -> `PASS 9/9`
* `python3 tests/run_tests.py --case mp_server_file_guard` -> `PASS 1/1`
* `pz-kahlua-lint --severity=ERROR` on all C4 files -> `No issues found.`

## Immediate Next Action
Start **Phase C5** (`tests/domains/carry/carry_incapacitated_test.lua`, `tests/domains/carry/carry_flee_rescue_test.lua`, manifest rebuild, full carry + regression + lint verification) per `ROADMAP.md`.
