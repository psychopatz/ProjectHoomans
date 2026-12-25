# Handoff: Incapacitated Carry & Emergent Flee-Rescue Pipeline

- `updated_at`: `2026-12-07T14:25:30Z`
- `state`: `USER_ACCEPTANCE`
- `evidence`: `TEST_VERIFIED`
- `mode`: `committed_handoff`
- `phase_commit`: `self`

## Current State
* **Parent Objective:** Developer-side implementation **COMPLETE** (Phases **C0 -> C5** all DONE and committed locally on `main`).
* **Primary Repo (`ProjectHoomans`):** `main` (5 sequential phase commits C1–C5, clean worktree, no push, no new branches).

## What Became True Across C1–C5
1. **C1 — Puppet Opera Gameplay Readiness:** `StartGameplaySession`, concurrent `StartAutonomousSession` (`system:carry:<sessionId>`), non-debug gameplay ack/`stop` authorization on `gameplayOwned` sessions, `RequestGracefulEnd` (`lower` beat + `RegisterCloseListener`), downed NPC admission (`onground`/`onground-ragdoll`/`falldown`), `ApplyDowned` yield when `PNC_AnimActive`/`ClientVisualSync` active, `choreographySafetyBoundary` grounded exemption, and Live->Abstract `abstractCoMove` sync via `Tether.SyncAbstractPair`.
2. **C2 — Authoritative `PNC.CarryService` & Safety Guards:** `_Policy`, `_Runtime`, `_Commands`, facade; strict 3-style pool `{ "shoulder", "princess", "piggyback" }` (zero `drag`); atomic `PNC.Tasking.Claims` (`carry:<targetNpcId>`); `forced` flag contract; non-debug `CMD_CARRY_REQUEST`; weapon/combat suppression (`CombatStance`, `BehaviorCombat`); mid-carry recovery graceful drop (`Health_Incapacitation`); medical deferral & wakeup (`MedicalCareExecutor`); tethered passenger aggro skip (`ZombieAggro`).
3. **C3 — Player Context UX & Player Combat Safety:** `PNC_ContextProvider_Carry` (**Carry [Name]**, **Order Teammate to Carry -> [Companion (Xm)]**, **Put Down [Name]**), world-ground **Put Down [Name]** in `PNC_ContextHub`, player attack/aim/hit/vehicle emergency auto-drop + bounded stamina drain in `PlayerAnimationAdapter`, EN/TL `UI.json` parity.
4. **C4 — Emergent AI Flee-Rescue & Cowardice:** `PNC_CarryService_FleeRescue` (dirty-driven on `StartFlee`, `SmartFlee`, `EnterIncapacitated`; zero per-tick world scans; bounded 2.5s cowardice check emitting `abandoned_in_combat` only on `forced == false`; safe-arrival graceful drop awarding `RecordRescueContribution` and waking medical care); wired `BehaviorFlee.Step` into `BehaviorSystem_Tick_Ownership`.
5. **C5 — Domain Tests & Closeout:** Added `tests/domains/carry/carry_incapacitated_test.lua` and `tests/domains/carry/carry_flee_rescue_test.lua`, caught and fixed `PNC_Choreography_Override_Lifecycle.lua` missing `allowIncapacitated` forwarding into `Override.CanAcquire`, rebuilt `tests/test_manifest.json`, and passed all unit, regression, tier0, and lint gates.

## Validation Run
* `python3 tests/run_tests.py --domain carry` -> `PASS 2/2 lua | tier0=13/13`
* `python3 tests/run_tests.py --case choreography` -> `PASS 4/4 lua | tier0=13/13`
* `python3 tests/run_tests.py --case medical` -> `PASS 4/4 lua | tier0=13/13`
* `python3 tests/run_tests.py --case flee` -> `PASS 2/2 lua | tier0=13/13`
* `python3 tests/run_tests.py --case context` -> `PASS 15/15 lua | tier0=13/13`
* `python3 tests/run_tests.py --case translation_catalog` -> `PASS 1/1 lua | tier0=13/13`
* `python3 tests/run_tests.py --case mp_server_file_guard` -> `PASS 1/1 lua | tier0=13/13`
* `pz-kahlua-lint --severity=ERROR` on all touched/new files -> `No issues found.`

## Remaining Acceptance
* User-owned live in-game SP/MP visual smoke verification (right-click carry, companion order, Put Down `lower` beat, AI flee-rescue).
