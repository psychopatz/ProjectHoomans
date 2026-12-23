# Progress: Combat Robustness, Corpse Hygiene & Emergent Tactics

- **Parent goal:** `READY FOR USER LIVE TEST` (Developer-side Phases `R1`–`R5` `COMPLETE`)
- **Repository:** `ProjectHoomans` (`main` @ `1b4dea2c688ed63374ee0906cc79b20f3833106c`, local uncommitted edits ready for playtest / commit)

## Completed Phases
- **R1 (`TEST_VERIFIED`):** Corpse container + nested-bag `setExplored(true)` & unmanaged vanilla `Base.IDcard*` stripping; central active-infection fatal promotion inside `Health.Kill` + pre-damage zombie wound/infection application in `Wounds.ApplyCombatDamage`; capped distant zombie `groupAlert` inside `PNC_Behavior_Treatment_Tick.lua`; reanimation beat cooldown bypass + distinct reply lines in `conflict_and_reactions.lua`.
- **R2 (`TEST_VERIFIED`):** Anti-cornering open-exit scoring + 16-node connected `CanStep` BFS retreat fallback + crippled-leg walk cap (`PNC_CombatTactics_Movement.lua`); stall-timer pause during traversal/throttled animation frames; zero-alloc perimeter straggler pivot + lateral skirmish flank; `1.8 s` `Engaging` no-progress watchdog; tighter melee stop/hit tolerance; honest `Alerted` / `Repositioning` / `Engaging` / `Fighting` nameplates.
- **R3 (`TEST_VERIFIED`):** Reusable O(1) `PNC.CombatConstraints` (`push_only`, `non_lethal`, `hold_fire`, timed overrides, priority provider registry, `BreakOnDamage`, watchdog reset on expiry/break); universal `Combat.TryShove` (`zombie`, `npc`, `player`); cached personality combat styles (`vanguard` / `skirmisher` / `cautious` / `loyal`); ally-in-distress peel + anti-dogpile target spreading; `climbfence` ground-stomp punish; winded defensive shove; mid-fight backup melee swap; `CanStep`-validated `RepositionForClearShot`.
- **R4 (`TEST_VERIFIED`):** Zombie morale wiring (`CombatMoraleService.OnZombieDamaged` + death/reanimation hooks: companions stay loyal, non-companions flee/rescue); turned-ally `push_only` hesitation provider (`PNC_ReanimatedFrom` + bond tier) + mercy-kill beat, `StoryMoment("put_down_turned_ally")`, and second-death container `setExplored(true)`; read-only combat telemetry in `PNC_UnifiedAIDebugService` & `PNC_UnifiedAIDebugWindow`.
- **R5 (`TEST_VERIFIED`):** 4 new domain test suites + 24-NPC combat hot-path benchmark (`< 2.0 ms/tick`), Kahlua2 static verification, and `test_manifest.json` rebuilt.

## Live Verification Evidence (Post-Final-Edit)
- `python3 tests/run_tests.py corpse_hygiene_and_reanimation combat_deadlock_and_footwork combat_constraints_and_squad_tactics turned_ally_and_zombie_morale combat_smart_kiting combat_retaliation_morale`: **PASS `6/6` lua | `tier0=16/16` (`6.05 s`)**
- `pz_verify.py --mod-dir Contents/mods/ProjectHoomans --kahlua --changed --severity ERROR`: **PASS (`33/33` files, `0` errors, `0` warnings)**
- `git diff --check`: **PASS**
