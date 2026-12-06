# Handoff: Convo & Beat Unification (`ConvoBeatUnification`)

## Session Baton
- **Status:** **`READY FOR USER LIVE TEST`** — Phases `B0`–`B4` and post-audit repair `B4R1` (all 6 audit defects) are complete, verified across `psychopatzCore`, `ProjectHoomans`, and `DynamicTrading`, and committed locally on `main` (zero pushes, zero branches, zero unrelated dirty files touched).
- **Final Multi-Repo Verification Evidence (`B4R1`/`B4R2`):**
  - `psychopatzCore @ 30ca1229`: `PASS 22/22 lua | py=3/3 | tier0=13/13` (26.05s)
  - `ProjectHoomans`: `PASS 82/82 lua | py=1/1 | tier0=13/13` (51.78s)
  - `DynamicTrading @ ff9abeee`: `PASS 11/11 lua | tier0=13/13` (1.81s)

## B4R1 Repaired Defects (All 6 Closed)
1. **`PC_EngineSignals.HandleWeatherPeriod` (`psychopatzCore @ 30ca1229`):** Reads real Build 42 `WeatherPeriod` Java methods (`getCurrentStageID`, `getCurrentStrength`, `getPrecipitationFinal`, `isBlizzard`, `isThunderStorm`, `isTropicalStorm`, `hasHeavyRain`, `hasStorm`, `hasBlizzard`, `hasTropical`) and maps Build 42 stage IDs cleanly (`rain`/`snow`/`storm`/`blizzard`/`fog`).
2. **`InteractionSceneAdopters` Pump & Server Tick Wake:** `Beats.Pump` invokes `PNC.ConvoEngine.InteractionSceneAdopters.Pump(now)` and `PNC_Server_SubsystemPumps.lua` wakes `beatsDue` whenever `InteractionSceneAdopters.PendingStepCount() > 0`.
3. **`StreetInteractionService` Field Mismatch:** Reads `scene.lastUtterance or scene.utteranceText` (and `DialogueMicroBeatDirector` populates both), ensuring distinct act lines (`GREET`/`ANTAGONIZE`/`DEFUSE`) and `opts.surfaceRephraser` flow into `SpeechTransport.Deliver`.
4. **Generator-Toggle False Power Shutoff Guard:** `PNC_SemanticBeats_Utilities.lua` never fabricates `lastPowerState = true` on cold/reloaded nil state when `hydroPowerOn == false` unless `powerOutToday == true`.
5. **Weather Signal Event Routing:** `PNC_SemanticBeats_WeatherAndExposure.lua` routes `rain`/`storm` to `environment.weather_changed` and `blizzard`/`snow`/`fog`/etc. to `environment.weather_condition_changed` (skipping no-op `prev == cur`).
6. **Debug Observatory Live Trace Capture & Kahlua Cleanups:** Routed `director_eval` (`score`/`threshold`) and `transport_drop`/`transport_deliver` (`CAN_HEAR_*`/`COOLDOWN`/`sent`) into `Beats.AuditLog` -> `Beats.RecordDecisionTrace` (zero overhead when `BeatsAuditEnabled ~= true`), hoisted sort comparators to module scope in `BaseSetup`/`GroupBanter`/`WorldObjects`, checked `rec.zombie` / `Registry.GetLiveZombie` + `math.floor` coords in `resolveSpeakerBuilding`, and resolved `ShockingEventBus` via `PsychopatzCore.Require` fallback.

## User In-Game SP / Dedicated MP Live Test Checklist
1. **Acoustic Hearing:** Behind a counter/shelf/doorway (4–10 tiles, same building) -> beats play cleanly; different building 10+ tiles away -> normal muffled, shout audible.
2. **Multi-Turn Pacing (SP & MP):** 3-turn beats & `InteractionSceneAdopters` social scenes advance turn-by-turn without silent Turn 3 drops.
3. **Combat Interruption & Non-Fatal Shock:** Mid-banter combat aborts cleanly; non-fatal shock pauses briefly and resumes.
4. **Street Interaction (`GREET` / `ANTAGONIZE` / `DEFUSE`):** Emits distinct grounded spoken lines overhead.
5. **Weather & Generator Safety:** Rain/snow/blizzard/fog trigger immediately via `WEATHER_PERIOD`; toggling a generator days after power shutoff (even after save/reload) triggers **0** false power-shutoff beats.
6. **Debug Observatory:** Enable `ProjectHoomans.BeatsAudit` to inspect live `director_eval` (`score`/`threshold`) and `transport_drop` (`CAN_HEAR_*`) traces in the Beat Debug Window (`OVERVIEW` tab); disable it and confirm `< 0.5 ms` average in Profiler.
