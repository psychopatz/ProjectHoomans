# Handoff: Convo & Beat Unification (`ConvoBeatUnification`)

## Session Baton
- **Status:** Phase **C4** complete and verified (`ProjectHoomans`: `PASS 83/83 lua | py=1/1 | tier0=13/13`, 54.39s). Advancing directly to final **Phase C5**.
- **Phase C4 Deliverables:**
  - Added O(1) `activeAlarmCount <= 0` fast-path to `PNC_SemanticBeats_HouseAlarm.lua` (`CheckHouseAlarmEnded`).
  - Fixed bare `table.sort` in `PNC_NeedsScheduler.lua` (replaced with `PNC.Core.Sort` + static comparator) and wired live NPC need updates into `Beats.OnCompanionNeedUpdated(record, now)` with hysteresis bands (retiring blind 10s polling of `CheckCompanionNeeds` and `CheckGroupItemShare` from `CheckEnvironment`).
  - Gated `PNC_SemanticBeats_WorldObjects.lua` (`CheckNearbyWorldObjects`) on room/building or `>= 4`-tile movement delta so stationary NPCs execute **0** `IsoGridSquare` scans.
