# Progress: Incapacitated Carry & Emergent Flee-Rescue Pipeline

## Verified Baseline
* **Date:** 2026-12-07
* **Primary Repo (`ProjectHoomans`):** `main` @ `18cbeb987` (clean)
* **Core Repo (`psychopatzCore`):** `main` @ `e77a157e` (clean)

## Phase Status
| Phase | Status | Summary |
| :--- | :--- | :--- |
| **C0 — Live Audit & Architecture Lock** | **DONE** | Audited Puppet Opera (`PNC_Choreography_*`), `PNC_ActorControl`, `PNC_Behavior_Flee`, `PNC_BehaviorSystem_Tick_*`, `PNC_MedicalCareExecutor`, `PNC_Combat_Stance`, `PNC_ContextHub`, and `PNC_SocialEventHooks`. Locked user decisions: 3-style pool (`shoulder`, `princess`, `piggyback`, no `drag`), all incapacitated NPCs carryable + player-commanded companion carry (`forced = true`), companion keeps current order (follow vs. base-zone bed drop), weapons/combat disabled on carrier (auto-drop on player attack/aim or combat interrupt), mid-carry recovery triggers `graceful` drop, unforced (`forced = false`) AI flee-rescue supports cowardice abandonment (`abandoned_in_combat`). |
| **C1 — Puppet Opera Gameplay & Downed Readiness** | **DONE** | Added `Authority.StartGameplaySession` & `Authority.StartAutonomousSession` (playerless concurrent sessions, unique `system:carry:<sessionId>` owner), non-debug gameplay ack/`stop` authorization on `gameplayOwned` sessions, `Authority.RequestGracefulEnd` (`lower` beat transition + close listener hook), downed NPC admission (`onground`/`onground-ragdoll`/`falldown` via `allowedInitialStates`), `ApplyDowned` yield when `PNC_AnimActive` or `ClientVisualSync` active, `choreographySafetyBoundary` grounded exemption for tethered/incapacitated passengers, and Live->Abstract `abstractCoMove` sync via `Tether.SyncAbstractPair`. Verified: `choreography` Lua suites (4/4), tier0 (13/13), `pz-kahlua-lint` clean. |
| **C2 — `PNC.CarryService` & Safety Integrations** | **DONE** | Implemented `PNC.CarryService` (`_Policy`, `_Runtime`, `_Commands`, facade), strict 3-style pool (`shoulder`, `princess`, `piggyback` — zero `drag`), atomic `PNC.Tasking.Claims` (`carry:<targetNpcId>`), `forced` flag contract (blocking `cowardice_abandon` on forced carries), non-debug `CMD_CARRY_REQUEST` routing via `PNC.ServerCommandRouter`, weapon/combat suppression (`PNC_Combat_Stance`, `PNC_Behavior_Combat`), mid-carry recovery graceful drop (`PNC_Health_Incapacitation`), medical deferral (`PNC_MedicalCareExecutor_Core`), and tethered passenger aggro skip (`PNC_ZombieAggro_State_Targets`). Verified: `--affected` (2/2 lua), tier0 (13/13 incl. updated `api_boundaries.lua`), `pz-kahlua-lint` clean. |
| **C3 — Player Context UX & Companion Orders** | **NEXT** | `PNC_ContextProvider_Carry`, world ground Put Down, companion carry submenu, player attack/aim auto-drop. |
| **C4 — Emergent AI Flee-Rescue & Cowardice** | PENDING | Wire `BehaviorFlee.Step`, dirty-driven squad rescue on flee/incapacitation, cowardice drops (`abandoned_in_combat`), safe rescue (`RecordRescueContribution`). |
| **C5 — Domain Tests & Verification** | PENDING | `tests/domains/carry/*`, SP/MP parity tests, `pz-kahlua-lint`, regression sweep. |

## Next Chunk
Execute **Phase C3** (Player Right-Click Context, Companion Carry Orders & Player Combat Safety) in `ProjectHoomans`, verify with focused Lua tests and `pz-kahlua-lint`, then continue sequentially through **C4 -> C5**.
