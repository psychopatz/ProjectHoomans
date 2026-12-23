# Roadmap: Combat Robustness, Corpse Hygiene & Emergent Tactics

## Parent Objective
Eliminate combat `Engaging` freezes, fence-corner pathing stalls, corpse vanilla-loot/ID-card leaks, and missed bitten-NPC reanimations in `ProjectHoomans` while expanding emergent combat maneuverability, reusable action constraints (`push_only`), personality-driven squad synergy, zombie morale, and the turned-ally emotional arc — strictly in place with zero split systems and `< 2.0 ms` tick cost.

## Phases & Acceptance Gates
- **Phase R1 — Corpse Loot Hygiene, Guaranteed Reanimation & Treatment Unblock (`COMPLETE`)**
  - Mark corpse containers and nested bags `setExplored(true)` before/after `IsoDeadBody.new` and strip unmanaged vanilla `Base.IDcard*` items so `ItemPickerJava` never injects vanilla zombie loot or foreign citizen IDs while preserving canonical `ID Card: <Name>` + `Dog Tags`.
  - Promote active Knox infection to fatal inside `Health.Kill` (unless head destroyed) and record zombie wounds/infection before lethal damage in `Wounds.ApplyCombatDamage` so vital-part deaths (e.g. `vital_part_Neck`) always reanimate.
  - Cap distant zombie `groupAlert` interruptions in `PNC_Behavior_Treatment_Tick.lua` so wounded NPCs behind cover finish self-bandaging.
  - Bypass neutral cooldowns on `combat.ally_reanimated` and add distinct reply rules to `semantic.corpse.death_witness` and `semantic.corpse.reanimated`.
- **Phase R2 — Eradicate `Engaging` Deadlocks & Obstacle-Aware Footwork (`COMPLETE`)**
  - Add bounded 16-node connected `CanStep` BFS fallback + 3-term anti-cornering retreat scoring (threat clearance, cardinal open-exit count, owner anchor) and crippled-leg walk cap in `PNC_CombatTactics_Movement.lua`.
  - Pause retreat stall timers during `IsTraversalActive` / throttled animation frames.
  - Add zero-allocation `FindIsolatedPerimeterZombie` straggler pivot + lateral skirmish flank in `PNC_Combat_Engagement_Lanes.lua` and a `1.8 s` `Engaging` no-progress watchdog in `PNC_Combat_Engagement_Tick.lua`.
  - Tighten `MELEE_APPROACH_STOP_DISTANCE` (`0.85`) and `MELEE_HIT_TOLERANCE` (`0.22`); make `PNC_ActivityStatus` distinguish `Alerted`, `Repositioning`, `Engaging`, and `Fighting`.
- **Phase R3 — Reusable `CombatConstraints` Hook (`push_only`) & Emergent Squad Tactics (`COMPLETE`)**
  - Add `shared/PNC/Core/Combat/PNC_Combat_Constraints.lua` (`push_only`, `non_lethal`, `hold_fire`, timed overrides, priority provider registry, `BreakOnDamage`, watchdog reset on expiry/break).
  - Extend `Combat.TryShove` and `AttackExecution_HitResolution` to support non-lethal shoves on `zombie`, `npc`, and `player` targets.
  - Add cached personality combat styles (`vanguard` / `skirmisher` / `cautious` / `loyal`), ally-in-distress peel priority + anti-dogpile target spreading, opportunistic `climbfence` ground-stomp punish, winded survival shove reflex, mid-fight backup melee swap, and `CanStep`-validated `RepositionForClearShot`.
- **Phase R4 — Zombie Morale Wiring, Turned-Ally Emotional Arc & Debug Telemetry (`COMPLETE`)**
  - Add `CombatMoraleService.OnZombieDamaged` + wire zombie hits, deaths, and reanimations: player companions stay loyal (`loyal_cautious`) while non-companions break morale into `BehaviorFlee` + `CarryService.FleeRescue`.
  - Stamp `PNC_ReanimatedName` / `PNC_ReanimatedFactionId` / `PNC_ReanimatedColonyOwned` on reanimation; register built-in `turned_ally_hesitation` `push_only` provider (`2.2-4.8 s`, breaks on damage); wire `CombatResolution_Zombie` second-death container `setExplored(true)` + mercy-kill beat + `StoryMoment("put_down_turned_ally")`.
  - Surface read-only `Combat Style / Pivot / NoProgress` and `Combat Constraint` rows in `PNC_UnifiedAIDebugService` & `PNC_UnifiedAIDebugWindow` (zero cost when closed).
- **Phase R5 — Full Domain Tests, Perf Proof & Closure (`COMPLETE`)**
  - Add domain suites (`corpse_hygiene_and_reanimation_test.lua`, `combat_deadlock_and_footwork_test.lua`, `combat_constraints_and_squad_tactics_test.lua`, `turned_ally_and_zombie_morale_test.lua`) including a 24-NPC combat hot-path benchmark (`< 2.0 ms/tick`), verify `pz_verify.py --kahlua --changed` (`0` errors), and hand off for native SP/MP playtesting.
