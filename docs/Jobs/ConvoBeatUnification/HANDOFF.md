# Handoff: Convo & Beat Unification (`ConvoBeatUnification`)

## Session Baton
- **Status:** **`READY FOR USER LIVE TEST`** — All Phase B (`B0`–`B4R2`), Phase C (`C0`–`C5`), and `C5R1` post-audit repairs are complete, verified across `psychopatzCore`, `ProjectHoomans`, and `DynamicTrading`, and committed locally on `main` (zero pushes, zero branches, zero unrelated dirty files touched).
- **Final Multi-Repo Verification Evidence (`C5R1`):**
  - `psychopatzCore @ 30ca1229`: `PASS 22/22 lua | py=3/3 | tier0=13/13` (22.23s)
  - `ProjectHoomans`: `PASS 83/83 lua | py=1/1 | tier0=13/13` (45.80s)
  - `DynamicTrading @ ff9abeee`: `PASS 11/11 lua | tier0=13/13` (1.57s)

## Phase C Consolidation Summary (`C1`–`C5R1`)
- **C1 (`785cf4a80`):** Collapsed `CombatTargetCallouts` ally replies and `SceneAdopters` Steps 2..N into `DialogueBeats`'s single paced-turn queue (`SchedulePacedStep`), removed `server_finish.ally_warn_replies` pump and `pendingSceneSteps`, fixed combat callout bubble-floor coordinates, added `SpeechTransport.DeliverToPlayer`, and eliminated greeting double-sends.
- **C2 (`105e5fc16`):** Authored `common/media/translation/EN/ConvoBlocks/social/street_interactions.convo` (`dialogue semantic.social.street`, 0 ConvoDSL errors), mapped `"street.*"` in `Reaction_Pools.lua`, and removed hardcoded English `STREET_ACT_FALLBACKS` + legacy `DIRECTOR_INDEX` selector from `PNC_DialogueMicroBeatDirector.lua`.
- **C3 (`a84ec9934`):** Folded `CombatBanterArbiter` stream/speaker/family/team/decision state into `PNC_ConversationDirector_CombatArbiter.lua` (with zero-cost-when-OFF `BeatsAudit` trace emission) and reduced `CombatBanterArbiter.lua` to a thin zero-state delegating facade.
- **C4 (`cfe89aa84`):** Added O(1) `activeAlarmCount` fast-path to `HouseAlarm`, replaced bare `table.sort` in `PNC_NeedsScheduler.lua` + wired live need hysteresis (`Beats.OnCompanionNeedUpdated`) retiring blind 10s polling in `CheckEnvironment`, and gated `WorldObjects` scanning on room/building or `>= 4`-tile movement delta (0 scans when stationary).
- **C5 (`2c5caee8e`):** Added dynamic Turn-2 responder selection (`resolveNextTurn` + `BuildDynamicResponderResolver`), unified `SpeechPerformance.Perform` across beats, `SecondaryChannel`, and `SocialGreetingService_TryGreet`, added contextual `offerIDs` for player-directed ambient beats, and reconciled `docs/01_SYSTEM_MAP.md`.
- **C5R1 (Closure Commit):** Fixed compiled Lua context keys in `resolveStreetUtterance` so conditional `street_interactions.convo` variants fire (`greet_guarded`, `greet_warm`, `antagonize_hostile`); split out lightweight local-bubble `Beats.CheckLeaderMoodlesAndKnoxFX` on `CheckEnvironment` (keeping NPC self-needs and `GroupItemShare` event-driven); wired `dynamicResponder` into `ambient.group_banter` and real `suggest_blueprints.convo` `offerIDs` into weather/exposure/alarm/chopper/solo-banter beats; extended `Beats.HandleShockingEvent` to cover standalone `SchedulePacedStep` (`SceneAdopters`) entries; and unified combat speaker recency with `ConversationDirector` via `Director.TouchRecentSpeaker`.

## User In-Game SP / Dedicated MP Live Test Checklist
1. **Single Paced Queue (Beats, Ally Replies, Multi-Step Scenes):** Trigger combat ally callouts and multi-NPC social scenes in SP and MP; confirm turns pace cleanly without overlapping, and confirm killing or aggroing a non-combat scene speaker aborts pending Steps 2–3 cleanly.
2. **Street Acts from `.convo` (`GREET` / `ANTAGONIZE` / `DEFUSE`):** Test street acts across friendly vs. guarded/hostile NPCs and confirm varied Kentucky survivor lines from `street_interactions.convo` appear overhead with single-packet delivery.
3. **Unified Combat + Ambient Admission & Debug Observatory:** Enable `ProjectHoomans.BeatsAudit` in Debug Hub during a skirmish and verify `combat_arbiter:*`, `director_eval`, and `transport_drop`/`transport_deliver` traces appear in the Beat Debug Window (`OVERVIEW` tab). Disable `BeatsAudit` and confirm `< 0.5 ms` average in the Profiler.
4. **Zero Stationary Polling & Event-Driven Needs:** Stand idle in a room with companions and confirm zero periodic object-scan spikes; move into a room with a TV or let a companion cross a hunger/thirst threshold to verify immediate event-driven triggers.
5. **Unified Speech Performance & Player Quick-Reply Offers:** Trigger a proximity greeting and confirm wave animation + voice cue fire once without double-triggering; verify player-directed ambient beats surface non-modal quick-reply offers cleanly.
