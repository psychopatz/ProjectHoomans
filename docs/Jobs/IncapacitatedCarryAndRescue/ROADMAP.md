# Roadmap: Incapacitated Carry & Emergent Flee-Rescue Pipeline

## Parent Objective
Deliver a unified, server-authoritative incapacitated carry and emergent AI flee-rescue system in `ProjectHoomans` built directly on Puppet Opera (`PNC.Choreography.Authority`) so that:
1. Players can right-click **any** incapacitated NPC to pick them up with a randomly selected carry style (`shoulder`, `princess`, `piggyback` — never `drag`) and put them down gracefully (`lower` beat).
2. Players can command nearby companions to carry downed teammates (`forced = true`), preserving the companion's current order (follow player or return to Base Zone / bed and auto-drop).
3. Fleeing AI squads (colonists, neutrals, raiders, faction groups) autonomously evaluate picking up downed teammates (`forced = false`), flee while carrying them (including Live -> Abstract far-migration parity), and may cowardly drop them under heavy pressure/panic (firing `abandoned_in_combat` social/knowledge effects) or earn `saved_from_incapacitation` credit on safe rescue.

## Verified Starting Baseline
* `ProjectHoomans`: `main` @ `18cbeb987` (clean)
* `psychopatzCore`: `main` @ `e77a157e` (clean, no edits expected unless transport/runtime helper gap surfaces)
* Native assets verified present: 50 `.x` clips under `common/media/anims_X/Bob/PNC_Carry/` and registered v3 blueprints `carry.*` / `carry_npc.*` in `PNC_Choreography_Blueprints_PlayerCarry.lua`.

---

## Phased Execution Plan

### Phase C1 — Puppet Opera Gameplay Readiness & Downed-Actor Fixes
**Goal:** Unlock Puppet Opera for non-debug gameplay sessions, concurrent server-autonomous AI sessions, graceful `lower` beat exits, downed-NPC admission/visual parity, and Live -> Abstract co-move safety.

**Owned Files (`ProjectHoomans`):**
* `42.23/media/lua/server/PNC/Choreography/PNC_Choreography_Authority_Admission_Session.lua`
* `42.23/media/lua/server/PNC/Choreography/PNC_Choreography_Authority_Lifecycle.lua`
* `42.23/media/lua/server/PNC/Choreography/PNC_Choreography_Authority_Requests.lua`
* `42.23/media/lua/server/PNC/Choreography/PNC_Choreography_Authority_Runtime_Phases.lua`
* `42.23/media/lua/server/PNC/Choreography/PNC_Choreography_Authority_Runtime_Safety.lua`
* `42.23/media/lua/server/PNC/Choreography/PNC_Choreography_Override_Readiness.lua`
* `42.23/media/lua/client/PNC/PresenceSync/PresenceVisuals/PNC_ClientPresenceVisuals_ActionMotion.lua`
* `42.23/media/lua/shared/PNC/Core/Behaviors/PNC_BehaviorSystem_Tick_Preflight.lua`

**Acceptance Gate:**
* 2+ simultaneous playerless NPC->NPC carry sessions start, lift, carry, advance cleanly into the `lower` beat (`RequestGracefulEnd`), and close to `COMPLETED`.
* Non-debug player can send `player_moving` / `player_arrived` / `player_facing` / `player_beat_started` / `player_beat_finished` / `player_cancelled` on a `gameplayOwned` session while Animation Studio debug actions remain blocked for non-debug players.
* Downed NPCs in `onground`/`falldown` pass `Override.CanAcquire` when blueprint allows `incapacitated`, do not get overwritten by `Animation.ApplyDowned` while `PNC_AnimActive == true`, and do not trip `choreographySafetyBoundary` on `IsGrounded`.
* Coupled `abstractCoMove` NPC sessions survive live->abstract transition via `Tether.SyncAbstractPair` without aborting on `npc_body_changed`.

---

### Phase C2 — Authoritative `PNC.CarryService` & Safety Integrations
**Goal:** Implement the single gameplay authority (`PNC.CarryService`), random 3-style selector, `forced` flag contract, atomic `PNC.Tasking.Claims` locking, combat/weapon/aggro/medical guards, mid-carry recovery graceful drop, and `CMD_CARRY_REQUEST` server routing.

**Owned Files (`ProjectHoomans`):**
* `42.23/media/lua/shared/PNC/Core/Base/PNC_Constants/NetworkCommands.lua` (`CMD_CARRY_REQUEST`)
* `42.23/media/lua/server/PNC/Carry/PNC_CarryService.lua` *(new)*
* `42.23/media/lua/server/PNC/Carry/PNC_CarryService_Policy.lua` *(new)*
* `42.23/media/lua/server/PNC/Carry/PNC_CarryService_Runtime.lua` *(new)*
* `42.23/media/lua/server/PNC/Carry/PNC_CarryService_Commands.lua` *(new)*
* `42.23/media/lua/server/PNC/Server/PNC_Server.lua` / bootstrap registration (wire `PNC_CarryService` load & pump/hooks)
* `42.23/media/lua/shared/PNC/Core/Combat/PNC_Combat_Stance.lua` (holster weapon while carrying/carried)
* `42.23/media/lua/shared/PNC/Core/Health/PNC_Health/PNC_Health_Incapacitation.lua` (graceful drop on `ResumeFromIncapacitated`)
* `42.23/media/lua/server/PNC/Medical/MedicalCareExecutor/PNC_MedicalCareExecutor_Core.lua` (defer medical care while `IsTetheredPassenger`; wake on drop)
* `42.23/media/lua/shared/PNC/Core/Zombies/` (redirect/skip aggro on tethered passenger)

**Acceptance Gate:**
* `SelectCarryStyle` only returns `shoulder`, `princess`, or `piggyback` (0% `drag`).
* Atomic claim (`carry:<targetNpcId>`) prevents two carriers (player or NPC) from grabbing the same downed NPC.
* Weapon stance is suppressed on carrying NPCs; taking damage/stagger/incapacitation triggers `"emergency"` drop; target healing above incapacitation triggers `"graceful"` drop; medical executor ignores carried patient until dropped.
* Non-debug SP loopback and Dedicated MP `CMD_CARRY_REQUEST` execute identically through `PNC.ServerCommandRouter`.

---

### Phase C3 — Player Right-Click Context, Companion Carry Orders & Player Combat Safety
**Goal:** Deliver the player-facing Carry UX (right-click any downed NPC to carry or order a companion to carry; right-click ground/companion to Put Down) and player combat/aim auto-drop safety.

**Owned Files (`ProjectHoomans`):**
* `42.23/media/lua/client/PNC/UI/Context/Providers/PNC_ContextProvider_Carry.lua` *(new)*
* `42.23/media/lua/client/PNC/UI/Context/Providers/PNC_ContextNPCProviders.lua`
* `42.23/media/lua/client/PNC/UI/Context/PNC_ContextHub.lua` (world ground "Put Down [Name]" while local player is carrying)
* `42.23/media/lua/client/PNC/Choreography/PNC_Choreography_PlayerAnimationAdapter.lua` (player attack/aim auto-drop guard + stamina drain)
* `common/media/translation/EN/...` (translation keys for Carry, Order Teammate to Carry, Put Down)

**Acceptance Gate:**
* Right-clicking any incapacitated NPC (companion, neutral, or hostile) shows **Carry [Name]** and (when eligible companions are nearby) **Order Teammate to Carry -> [Companion]**.
* Carrying player sees **Put Down [Name]** on ground right-click; pressing attack/aim or getting hit cleanly drops the carried NPC.
* Forced companion (`forced = true`) retains its current order: follows player while carrying if `ORDER_FOLLOW`, or walks into Base Zone / bed and performs automatic `"graceful"` drop if on home/base duty.

---

### Phase C4 — Emergent AI Flee-Rescue, Cowardice Abandonment & Social Hooks
**Goal:** Wire `BehaviorFlee.Step` into the behavior tick, trigger bounded dirty-driven downed-teammate rescue on flee/incapacitation, and implement `forced == false` cowardice drops + social/knowledge integration.

**Owned Files (`ProjectHoomans`):**
* `42.23/media/lua/server/PNC/Carry/PNC_CarryService_FleeRescue.lua` *(new)*
* `42.23/media/lua/shared/PNC/Core/Behaviors/PNC_Behavior_Flee.lua`
* `42.23/media/lua/shared/PNC/Core/Behaviors/PNC_BehaviorSystem_Tick_Ownership.lua`
* `42.23/media/lua/server/PNC/Tasking/Reactions/PNC_ShockingReactionTaskProvider.lua`
* `42.23/media/lua/shared/PNC/Core/Health/PNC_Health/PNC_Health_Incapacitation.lua`

**Acceptance Gate:**
* Fleeing NPCs (`BehaviorFlee.Step` and `SmartFlee`) actually move away from threat and hand off cleanly to `AbstractTraversal.BeginFarMigration`.
* When a squad flees near a downed same-group/same-faction teammate, at most 1 brave/loyal ally claims and lifts them (`forced = false`) with a random style from `{shoulder, princess, piggyback}`, flees while carrying them, and sets them down gracefully once safe (recording `RecordRescueContribution` and waking medical care).
* Under high threat pressure + panic + low bravery/loyalty, an unforced carrier (`forced == false`) triggers `cowardice_abandon` emergency drop, emits `abandoned_in_combat` social/knowledge event, and sprints away—while a `forced == true` companion never cowardly drops under identical pressure.

---

### Phase C5 — Domain Test Suite, Lint & Verification Closeout
**Goal:** Prove every gameplay, concurrency, cowardice, SP/MP transport, and Live<->Abstract invariant via real-module Lua tests and lint checks.

**Owned Files (`ProjectHoomans`):**
* `tests/domains/carry/carry_incapacitated_test.lua` *(new)*
* `tests/domains/carry/carry_flee_rescue_test.lua` *(new)*
* `docs/Jobs/IncapacitatedCarryAndRescue/{PROGRESS,HANDOFF}.md`

**Acceptance Gate:**
* All new carry/flee-rescue tests pass cleanly in both SP loopback and Dedicated MP server/client test topologies.
* Existing Choreography, Medical, Health, Flee, and ContextHub tests show zero regressions.
* `pz-kahlua-lint` clean (zero bare `table.sort`, zero Kahlua2 syntax/runtime violations).

## Non-Goals
* Adding new `.x` animation files or modifying Blender rigs (all 50 carry `.x` clips already exist and pass `pz-anim-verify`).
* NPCs carrying an incapacitated `IsoPlayer` (deferred to a separate follow-up after `Player->NPC` and `NPC->NPC` are proven live).
* Changing `Back Drag` Corpse Hauling mechanics.
