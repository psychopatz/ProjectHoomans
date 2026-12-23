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
- **Phase P1 — Pathing System Hardening (`COMPLETE`)**
  - Split `lane.lastPumpedFrame` into `lane.lastIntentPumpFrame` (scheduler) vs `lane.lastNativePumpFrame` (`OnZombieUpdate`) so scheduler intent ticks never starve `behavior:update()` on the same frame.
  - Clear stale `WalkTowardState` whenever `navigation.nativeActive == true` and `controllerMode == "behavior2_move"` even before async A* populates `path2` (eliminating `WalkTowardState but path2 != null` rejections while preserving standalone `EnsureNativeMovementOwner(body)`).
  - Remove `combatReason` (`runtime.combatBlockReason`) from `sameMoveIntent` so debug-label churn never bumps `MoveIntent.revision`; add a bounded `2.5 s` physical-step detour grace in `handleNativeTimeout`; scope `isCampAnchorLane` strictly to `intentReason == "camp_anchor"`.
- **Phase P2 — Unified Restraint & Ceasefire Standardization (`COMPLETE`)**
  - Add symmetric `target.runtime.surrenderingUntil` protection in `PNC_ConflictPolicy.EvaluateRelation` so companions hold fire on surrendering human NPCs during the mercy window.
  - Add canonical `Combat.IsAttackDisabled(record)` and register built-in `surrender_mercy_hold` (`priority = 95`, `hold_fire`) on `PNC.CombatConstraints` so `ConflictPolicy` (relation) and `CombatConstraints` (action lane) remain strictly non-overlapping.
- **Phase P3 — Emergent Horde Pull & Herd-Thinning (`COMPLETE`)**
  - Replace melee `swarm_skirmish_flank` left/right ping-pong and short-hop `swarm_bait_kite` yo-yo with unified `herdPhase` (`none` / `pull` / `thin`) on `combatRetreat`.
  - Add persistent `pullHeadingX/Y` inertia (`+3.0` within `±45°`, `-2.5` reverse penalty), coordinated `findSquadPullHeading` cohesion (`+2.0` alignment with nearby pulling allies), stamina-smart pacing (`walk >= 2.8` tiles, `run < 2.4` tiles), and `9.0`-tile follower combat arc (`> 11` tiles yields back to `FollowOwner`).
  - Add zero-allocation `Tactics.FindSeparatedLeadStraggler` (isolated `<= 2` local crowd + `<= 1` trailing zombie within `2.6` tiles behind along `NPC -> zombie` axis), suppress `melee_footwork_kite` mid-kill during `herdPhase == "thin"`, and report `Pulling Horde` in `PNC_ActivityStatus`.
- **Phase P4 — Regression Verification & Job Docs (`COMPLETE`)**
  - Add `tests/domains/combat/combat_herd_thinning_and_pathing_test.lua` covering all `P1`–`P3` contracts and verify `7/7` Lua suites, `16/16` Tier 0 gates, `42/42` Kahlua2-clean changed files, and `git diff --check`.
