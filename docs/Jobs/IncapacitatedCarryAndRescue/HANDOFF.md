# Handoff: Incapacitated Carry & Emergent Flee-Rescue Pipeline

- `updated_at`: `2026-12-07T14:16:40Z`
- `state`: `CLEAN_CHECKPOINT`
- `evidence`: `TEST_VERIFIED`
- `mode`: `committed_handoff`
- `phase_commit`: `self`

## Current State
* **Active Phase:** `C4` (ready to begin; `C0`–`C3` completed and verified).
* **Primary Repo (`ProjectHoomans`):** `main` (Phase C3 committed locally).

## What Became True in C3
1. Added `PNC_ContextProvider_Carry.lua` (registered in `PNC_ContextNPCProviders.lua`):
   - Right-click any incapacitated NPC -> **Carry [Name]** (`start_player_carry`) and **Order Teammate to Carry -> [Companion (Xm)]** (`order_companion_carry`).
   - Right-click a carrying companion -> **Put Down [Carried Name]** (`order_companion_drop`, graceful).
   - Right-click world ground while local player is carrying -> top-level **Put Down [Name]** (`request_drop`, graceful) via `PNC_ContextHub.BuildWorldContext`.
2. Updated `PNC_Choreography_PlayerAnimationAdapter.lua` with attack/aim/hit/vehicle emergency auto-drop guard (`CMD_CARRY_REQUEST` `request_drop` mode=`emergency`) and bounded 500ms-cadence stamina drain during locomotive carry.
3. Added EN + TL translation keys (`UI_PNC_Carry_Target`, `UI_PNC_Carry_OrderTeammate`, `UI_PNC_Carry_PutDown`, `UI_PNC_Carry_PutDownGeneric`) and updated `mp_server_file_guard` server inventory count (1179).

## Validation Run
* `python3 tests/run_tests.py --case translation_catalog` -> `PASS 1/1`
* `python3 tests/run_tests.py --case mp_server_file_guard` -> `PASS 1/1`
* `python3 tests/run_tests.py --case context` -> `PASS 15/15`
* `pz-kahlua-lint --severity=ERROR` on all C3 files -> `No issues found.`

## Immediate Next Action
Start **Phase C4** (`PNC_CarryService_FleeRescue.lua`, `BehaviorFlee.Step` wiring in `PNC_BehaviorSystem_Tick_Ownership.lua`, dirty-driven rescue triggers in `PNC_Behavior_Flee.lua`, `PNC_ShockingReactionTaskProvider.lua`, and `PNC_Health_Incapacitation.lua`) per `ROADMAP.md` and `ARCHITECTURE.md`.
