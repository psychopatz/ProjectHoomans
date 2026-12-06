# Handoff: Convo & Beat Unification (`ConvoBeatUnification`)

## Session Baton
- **Status:** Phase **C3** complete and verified (`ProjectHoomans`: `PASS 83/83 lua | py=1/1 | tier0=13/13`, 53.50s). Advancing directly to **Phase C4**.
- **Phase C3 Deliverables:**
  - Folded combat stream coalescing, max-speakers-per-moment, team priority-hold, burst tracking, and `BeatsAudit` trace emission into `PNC_ConversationDirector_CombatArbiter.lua` (owned by `PNC_ConversationDirector.lua`).
  - Reduced `shared/PNC/ConvoEngine/CombatBanterArbiter.lua` to a thin zero-state delegating facade with a read-only `Decisions` view pointing to `ConversationDirector`'s single decision ring.
