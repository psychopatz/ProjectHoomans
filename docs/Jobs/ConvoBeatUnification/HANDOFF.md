# Handoff: Convo & Beat Unification (`ConvoBeatUnification`)

## Session Baton
- **Status:** **`READY FOR USER LIVE TEST`** — Phases `B0`–`B4` are 100% complete, verified across `psychopatzCore`, `ProjectHoomans`, and `DynamicTrading`, and committed locally on `main` (zero pushes, zero branches, zero unrelated dirty files touched).
- **Final Multi-Repo Verification Evidence:**
  - `psychopatzCore @ 5a5b4435`: `PASS 22/22 lua | py=3/3 | tier0=13/13` (21.99s)
  - `ProjectHoomans`: `PASS 82/82 lua | py=1/1 | tier0=13/13` (43.81s)
  - `DynamicTrading @ ff9abeee`: `PASS 11/11 lua | tier0=13/13` (1.54s)
  - 24-NPC / 3-bubble headless benchmark (`convo_beat_performance_test.lua`): `< 0.5 ms` avg, `< 2.0 ms` peak tick cost.

## User In-Game SP / Dedicated MP Live Test Checklist
1. **Acoustic Hearing (No Visual LOS Drop):** Stand behind a store counter, shelf, or interior doorway 4–10 tiles from two calm NPCs in the same building. Confirm overhead beats still play cleanly instead of dropping silently. Step into a separate building 10+ tiles away and confirm normal speech is muffled while shouts remain audible.
2. **Turn-by-Turn Multi-Turn Pacing (SP & MP):** Trigger a 3-turn beat (weather rain/storm start, house alarm, or squad banter). Confirm Speaker A -> Speaker B -> Speaker A play sequentially with natural reading gaps and zero silent drops on Turn 3.
3. **Combat Interruption & Non-Fatal Shock:** While two NPCs are mid-banter, aggro a nearby zombie so one enters combat; confirm Turn 2 aborts cleanly without stale chatter. Trigger a minor non-fatal noise distraction and confirm the banter pauses briefly and resumes.
4. **Street Interaction (`GREET` / `ANTAGONIZE` / `DEFUSE`):** Trigger street acts on a nearby NPC in SP and MP; confirm real grounded `.convo` spoken lines appear overhead (never raw `"GREET"`/`"ANTAGONIZE"`/`"DEFUSE"`).
5. **Event-Driven World Triggers & Fresh-Start Banter:** Start a fresh save with calm companions and confirm banter triggers without waiting for a weather cycle; trigger rain/storm or power shutoff and confirm immediate reaction via `PC_EngineSignals`.
6. **Debug Observatory & Zero-Cost Off:** Toggle `ProjectHoomans.BeatsAudit` ON in the Debug Hub, open the Beat Debug Window (`OVERVIEW` tab), and inspect live decision traces (`signal -> pool -> listeners -> floorWait -> turnState -> dropReason`). Toggle `BeatsAudit` OFF and confirm `server_finish.dialogue_beats` stays `< 0.5 ms` average in the Profiler.
