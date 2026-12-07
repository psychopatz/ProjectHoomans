# Handoff: Incapacitated Carry & Emergent Flee-Rescue Pipeline

- `updated_at`: `2026-12-07T14:07:00Z`
- `state`: `CLEAN_CHECKPOINT`
- `evidence`: `TEST_VERIFIED`
- `mode`: `committed_handoff`
- `phase_commit`: `self`

## Current State
* **Active Phase:** `C2` (ready to begin; `C0` and `C1` completed and verified).
* **Primary Repo (`ProjectHoomans`):** `main` (Phase C1 committed locally).

## What Became True in C1
1. `Authority.StartGameplaySession(player, args)` and `Authority.StartAutonomousSession(args)` unlock non-debug player carry sessions and concurrent playerless NPC->NPC sessions (`ownerId = "system:carry:" .. sessionId`, no 12-tile player range check).
2. `Authority.HandleRequest` permits `isPlayerAcknowledgement(action)` and `stop` for non-debug players who own an active `gameplayOwned` session while keeping Animation Studio debug commands gated.
3. `Authority.RequestGracefulEnd(session, reason)` (`AdvanceToNextBeat`) cleanly transitions locomotive `carry` beats into the `lower` beat (`beatIndex + 1`) and closes to `COMPLETED`; `Authority.RegisterCloseListener` notifies downstream services on close.
4. Downed NPCs in `onground`/`onground-ragdoll`/`falldown` pass `Override.CanAcquire` and `activeSafety` when `actorDefinition.allowedInitialStates` allows `"incapacitated"`, are protected from `Animation.ApplyDowned` overwrite when `PNC_AnimActive` or `ClientVisualSync` is active, and do not trip `choreographySafetyBoundary` on `IsGrounded`.
5. Coupled `abstractCoMove` NPC sessions survive Live -> Abstract chunk transitions via `Tether.SyncAbstractPair` without aborting on `npc_body_changed`.

## Validation Run
* `python3 tests/run_tests.py --case choreography` -> `PASS 4/4 lua | tier0=13/13`
* `pz-kahlua-lint --severity=ERROR` on all C1 files -> `No issues found.`

## Immediate Next Action
Start **Phase C2** (`PNC.CarryService`, `CMD_CARRY_REQUEST`, CombatStance/Health/Medical/Aggro hooks) per `ROADMAP.md` and `ARCHITECTURE.md`.
