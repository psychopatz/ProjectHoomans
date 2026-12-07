# Handoff: Incapacitated Carry & Emergent Flee-Rescue Pipeline

- `updated_at`: `2026-12-07T14:12:00Z`
- `state`: `CLEAN_CHECKPOINT`
- `evidence`: `TEST_VERIFIED`
- `mode`: `committed_handoff`
- `phase_commit`: `self`

## Current State
* **Active Phase:** `C3` (ready to begin; `C0`–`C2` completed and verified).
* **Primary Repo (`ProjectHoomans`):** `main` (Phase C2 committed locally).

## What Became True in C2
1. Added `PNC.CarryService` under `42.23/media/lua/server/PNC/Carry/` (`PNC_CarryService.lua`, `_Policy.lua`, `_Runtime.lua`, `_Commands.lua`), registered in `PNC_ServerCommandRouting.lua`, `TickRegistry` (`prepare`, priority 15), `Authority.RegisterCloseListener`, and `ServerCommandRouter` (`CMD_CARRY_REQUEST = "CarryRequest"`).
2. `SelectCarryStyle` strictly selects from `{ "shoulder", "princess", "piggyback" }` (never `drag`).
3. Atomic `PNC.Tasking.Claims` (`carry:<targetNpcId>`) prevents concurrent carry pile-ons; `forced == true` blocks `cowardice_abandon`; safe graceful drops credit `RecordRescueContribution` (allies only) and wake `MedicalCareService`.
4. Safety guards wired: `CombatStance.IsArmed` returns `false` on carriers/passengers; `BehaviorCombat.TickEngage` blocks passenger attacks and emergency-drops carriers before fighting; `Health.ResumeFromIncapacitated`/`Recover` trigger graceful drop; `Health.EnterIncapacitated` triggers carrier emergency drop; `MedicalCareExecutor` defers carried patients; `ZombieAggro_State_Targets` skips tethered passengers.

## Validation Run
* `python3 tests/run_tests.py --affected` -> `PASS 2/2 lua | tier0=13/13`
* `pz-kahlua-lint --severity=ERROR` on all C2 files -> `No issues found.`

## Immediate Next Action
Start **Phase C3** (`PNC_ContextProvider_Carry`, world ground Put Down, companion carry submenu, player attack/aim auto-drop, translations) per `ROADMAP.md` and `ARCHITECTURE.md`.
