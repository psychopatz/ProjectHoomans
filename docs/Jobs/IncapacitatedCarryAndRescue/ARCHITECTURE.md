# Architecture: Incapacitated Carry & Emergent Flee-Rescue Pipeline

## 1. Purpose & Non-Negotiables
Connect Project Hoomans' native Puppet Opera multi-actor carry animations (`common/media/anims_X/Bob/PNC_Carry/*`, `PNC_Choreography_Blueprints_PlayerCarry.lua`) into live gameplay through **one server-authoritative pipeline** shared identically across:
1. **Player -> Any Incapacitated NPC** (companions, neutrals, or downed hostiles) via right-click context menu.
2. **Player -> Companion Order** (commanding a nearby standing companion to carry a downed teammate).
3. **Autonomous AI -> Downed Teammate** during emergent flee/retreat (colonists, neutrals, raiders, and faction squads).

### Core Invariants
* **Zero Split Systems:** Reuse `PNC.Choreography.Authority`, `PNC.ActorControl`, `PNC.Choreography.Tether`, `PNC.Choreography.AuthorityVisualSync`, `PNC.Tasking.Claims`, `PNC.BehaviorFlee`, and `PNC.SocialEventHooks`. Never build a parallel animation driver, parallel tether system, or SP-only client carry shortcut.
* **Single SP/MP Server Authority:** All carry start, companion order, graceful lower, emergency drop, and cowardice-abandonment decisions run strictly on the server (host in SP, authoritative server in MP). Clients submit gameplay requests via `CMD_CARRY_REQUEST` and receive compact state + existing `ChoreographyVisual` deltas.
* **Kahlua2 & O(active) Performance Safety:** Zero per-tick world/registry scans. Rescues evaluate strictly on dirty/event triggers (`StartFlee`, `SmartFlee`, `EnterIncapacitated`, player command). No bare `table.sort`; guard all server code with `PsychopatzCore.RuntimeRole.AllowsServerCode()`.

---

## 2. Carry Style Selection Policy
* **Incapacitated Carry Pool (Player & NPC Identical):**
  `{ "shoulder", "princess", "piggyback" }`
  * **`drag` (`Back Drag`) is explicitly excluded** from random incapacitated carry selection (remains available for Corpse Hauling and Animation Studio).
  * `assist` and `handhold` remain `allowDowned = false`.
* **Single Resolver:** `PNC.CarryService.SelectCarryStyle(carrierRef, targetRecord, opts)` uniformly randomizes across `{ "shoulder", "princess", "piggyback" }` unless an explicit valid override is passed (e.g., unit tests).
* **Blueprint Mapping:**
  * Local Player carrier -> `carry.<style>` (`local_player` -> `nearby_live_npc`)
  * NPC carrier -> `carry_npc.<style>` (`nearby_live_npc` -> `nearby_live_npc`)

---

## 3. Domain Authority: `PNC.CarryService`
Located under `42.23/media/lua/server/PNC/Carry/`:
* `PNC_CarryService.lua` — Composition root & public `Commands` / `Queries` / `Events` facade.
* `PNC_CarryService_Policy.lua` — Eligibility, style selection, cowardice/resolve scoring, companion carry movement policy.
* `PNC_CarryService_Runtime.lua` — Active carry metadata registry, claim binding, graceful lower vs. emergency drop, recovery/combat/damage interrupt hooks.
* `PNC_CarryService_FleeRescue.lua` — Dirty-driven AI flee-rescue candidate selection, mid-flee cowardice checks, safe-arrival drop & medical handoff.
* `PNC_CarryService_Commands.lua` — Non-debug `CMD_CARRY_REQUEST` transport handler (`start_player_carry`, `order_companion_carry`, `request_drop`, `order_companion_drop`).

### Carry Record Contract (`CarryService.ActiveBySession[sessionId]`)
```lua
{
    sessionId = "puppet:...",
    style = "shoulder" | "princess" | "piggyback",
    blueprintId = "carry.shoulder" | "carry_npc.shoulder",
    carrierKind = "player" | "npc",
    carrierId = "<ownerId or npcId>",
    targetNpcId = "<npcId>",
    forced = true | false,            -- true: player self-carry or player-ordered companion; false: autonomous AI
    source = "player_self" | "player_order" | "ai_flee_rescue",
    claimKey = "carry:<targetNpcId>", -- PNC.Tasking.Claims key preventing multi-rescuer pile-ons
    startedAt = nowMs,
    nextResolveCheckAt = nowMs + 2500,
    dropRequested = false,
    dropMode = nil,                   -- "graceful" | "emergency"
    dropReason = nil,
}
```

### The `forced` Flag & Cowardice Abandonment Contract
* **`forced = true`** (Player right-click self-carry, OR Player commanding a companion to carry a downed teammate):
  * **Never** triggers cowardice abandonment.
  * Ends only on:
    1. Explicit player **Put Down** / companion **Put Down** command (`"graceful"`).
    2. Base/home-duty companion arriving at Base Zone / bed drop-off (`"graceful"`).
    3. Target recovering from incapacitation mid-carry (`"graceful"`).
    4. Physical hard safety interrupt: carrier hit/stagger/knockdown, carrier incapacitated/dead, vehicle entry, or carrier forced to fight back (`"emergency"`).
* **`forced = false`** (Autonomous AI Flee-Rescue):
  * On flee start or teammate incapacitation under threat, eligible same-group/same-faction/care-group allies evaluate rescue willingness using numeric `bravery`, `loyalty`, `compassion`, relationship approval toward the downed ally, current `panic`/`stress`, and immediate threat proximity.
  * While fleeing with `forced == false`, periodic bounded resolve checks (on existing behavior think cadence, every ~2.5s) evaluate whether threat pressure + panic + low bravery/loyalty overcomes resolve.
  * On resolve break:
    1. Calls `CarryService.Commands.RequestDrop(carrierId, "emergency", { reason = "cowardice_abandon" })`.
    2. Carrier immediately resumes full-speed unencumbered flee.
    3. Emits grounded semantic beat + records existing `abandoned_in_combat` social event (`PNC_KnowledgeSocialEventAdapter` already maps `abandoned_in_combat` to `loyalty -0.70`, `compassion -0.55`, `bravery -0.50`).
  * On successful safe arrival and graceful drop (allies/companions only, never downed hostiles):
    * Calls `PNC.SocialEventHooks.RecordRescueContribution(targetRecord, carrierActorKey)` so subsequent recovery awards `saved_from_incapacitation` (`compassion +0.65`, `bravery +0.55`, `loyalty +0.55`).

---

## 4. Behavioral Rules (Locked Decisions)

### A. Companion Forced Carry Movement (Option A — Preserve Current Order)
* When a player commands a companion to carry a downed teammate (`forced = true`):
  * **If following the player (`ORDER_FOLLOW`):** The companion keeps following the player while carrying the teammate until the player orders **Put Down** (or target recovers).
  * **If on Base / Home Duty (`colony_home` / base anchor):** The companion carries the downed teammate back into the Base Zone (preferring an unclaimed bed/safe interior square if available) and automatically performs a **`"graceful"`** drop, then wakes `PNC.MedicalCareService`.

### B. Combat & Weapon Suppression While Carrying
* **NPC Carriers (`IsLocomotiveCarrier`):**
  * `PNC.CombatStance.IsArmed(record)` returns `false` while `IsLocomotiveCarrier(record)` or `IsTetheredPassenger(record)` is true (weapon holstered cleanly).
  * Melee/ranged attack initiation is blocked while carrying. If immediate unavoidable combat engagement or carrier damage/stagger occurs, `CarryService` executes an `"emergency"` drop before the NPC fights back.
* **Player Carriers:**
  * `PNC_Choreography_PlayerAnimationAdapter` blocks sprinting and auto-vaulting during locomotive carry.
  * Pressing attack/aim (or taking combat stagger/damage, entering a vehicle, or dying) triggers a clean `"emergency"` drop immediately so combat/animations never glitch or soft-lock the player.

### C. Mid-Carry Recovery (`graceful` Drop)
* When `PNC.Health.ResumeFromIncapacitated(record, zombie, reason)` transitions a carried NPC back to `"normal"` (or `record.health.state ~= "incapacitated"` is observed during active carry):
  * `CarryService` immediately triggers a **`"graceful"`** drop (advancing Puppet Opera into the `lower` beat `PNC_Carry*Lower` / `PNC_Carried*Lower`), placing the recovered NPC safely on `Tether.FindSafeDropSquare` and releasing all leases.

---

## 5. Required Puppet Opera & Subsystem Fixes (Verified Blockers)

1. **Server-Autonomous Multi-Actor Sessions (`PNC_Choreography_Authority_Admission_Session.lua`, `_Lifecycle.lua`):**
   * Add `Authority.StartAutonomousSession(args)` allowing `player = nil`, synthetic unique `ownerId = "system:carry:" .. sessionId`, no 12-tile player range requirement, and multiple concurrent AI carry sessions indexed cleanly by `sessionId` and `ByActor[npcId]`.
2. **Gameplay Authorization & Non-Debug Player Acknowledgements (`PNC_Choreography_Authority_Requests.lua`):**
   * Keep Animation Studio debug commands (`start`, `preview_*`, `replay`, `dump_trace`, `preflight`) gated behind `debugAllowed(player)`.
   * Allow `isPlayerAcknowledgement(action)` (`player_moving`, `player_arrived`, `player_facing`, `player_beat_started`, `player_beat_finished`, `player_cancelled`) and `stop` for any player who **owns an active gameplay session** (`session.gameplayOwned == true and session.ownerPlayer == player`).
3. **Graceful Lower Transition (`PNC_Choreography_Authority_Runtime_Phases.lua`, `_Lifecycle.lua`):**
   * Add `Authority.AdvanceToNextBeat(session, reason)` (or `Authority.RequestGracefulEnd(session, reason)`): when in a locomotive `carry` beat (`beatIndex == 2`), advance cleanly to the `lower` beat (`beatIndex == 3`, `mode = "timed"`), play both `PNC_Carry*Lower` and `PNC_Carried*Lower`, and close cleanly to `COMPLETED` via `beatFinished`.
   * Keep `abortSession` / `closeSession` for `"emergency"` instant drops (`Tether.FindSafeDropSquare` + immediate var clear).
4. **Downed NPC Admission & Visual Precedence:**
   * `PNC_Choreography_Override_Readiness.lua`: Pass `actorDefinition` (or `allowIncapacitated = true`) so `onground` / `onground-ragdoll` / `falldown` are permitted when the blueprint actor declares `allowedInitialStates` containing `"incapacitated"`.
   * `PNC_ClientPresenceVisuals_ActionMotion.lua`: Before applying `Animation.ApplyDowned`, check whether the body has `PNC_AnimActive == true` (or active replicated carry visual in `ClientVisualSync`), so client presence sync never overwrites active carry animations with prone crawl vars.
   * `PNC_BehaviorSystem_Tick_Preflight.lua`: In `choreographySafetyBoundary`, do **not** treat `IsGrounded` as a safety abort when `ActorControl.IsTetheredPassenger(record)` is true (and skip `Incapacitated.Tick` when `choreographyOwnsBehavior(record)` holds the passenger).
5. **Medical, Aggro & Abstract Flee Parity:**
   * `PNC_MedicalCareExecutor_Core.lua`: Reject/defer patient assignment while `ActorControl.IsTetheredPassenger(patient) == true`; re-emit medical dirty wakeup when `CarryService` completes a drop.
   * `PNC_ZombieAggro`: Skip tethered passengers (`IsTetheredPassenger(record)`) as independent zombie targets so pursuing zombies target the carrier instead of locking onto the passenger's disabled collision box.
   * `PNC_BehaviorSystem_Tick_Ownership.lua`: Wire `PNC.BehaviorFlee.Step(record, now, zombie)` so fleeing NPCs (both solo and carrying a downed teammate) actually execute flee movement and `AbstractTraversal.BeginFarMigration`.
   * `PNC_Choreography_Authority_Runtime_Safety.lua`: When a coupled `abstractCoMove == true` NPC pair transitions from live to abstract mid-flee (`Registry.GetLiveZombie == nil` for both while `record.alive ~= false`), sync coordinates via `Tether.SyncAbstractPair` instead of aborting with `npc_body_changed`, and gracefully close the session when abstract migration completes or carrier drops.

---

## 6. Client Context UX (`PNC_ContextProvider_Carry.lua` + `PNC_ContextHub.lua`)
* **Right-Clicking Any Incapacitated NPC:**
  * **Carry [Name]** — Visible when target `healthState == "incapacitated"`, target is not already carried, and local player is not already carrying someone. Sends `CMD_CARRY_REQUEST { action = "start_player_carry", targetNpcId = entry.id }`.
  * **Order Teammate to Carry -> [Companion Name (Xm)]** — Submenu shown when local player has eligible live standing commandable companions nearby (not incapacitated, not already carrying, within command radius). Sends `CMD_CARRY_REQUEST { action = "order_companion_carry", carrierNpcId = comp.id, targetNpcId = entry.id }`.
* **Right-Clicking World Ground While Local Player Is Carrying:**
  * Top-level **Put Down [Name]** option in `PNC_ContextHub.BuildWorldContext` sending `CMD_CARRY_REQUEST { action = "request_drop", mode = "graceful" }`.
* **Right-Clicking a Carrying Companion:**
  * **Put Down [Carried Name]** option sending `CMD_CARRY_REQUEST { action = "order_companion_drop", carrierNpcId = entry.id, mode = "graceful" }`.
