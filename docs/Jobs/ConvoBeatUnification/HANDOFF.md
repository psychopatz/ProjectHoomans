# Handoff: Convo & Beat Unification (`ConvoBeatUnification`)

## Session Baton
- **Status:** Phase B2 complete and verified (`ProjectHoomans`: `PASS 80/80 lua | py=1/1 | tier0=13/13`). Advancing directly to **Phase B3**.
- **Phase B2 Deliverables:**
  - Bubble-scoped speech floors (`FloorByBubble`), dynamic turn-by-turn paced beat runner, combat/proximity re-check, non-fatal `ShockingEventBus` pause/resume, and fatal abort → `ConversationDirector.RecordInterruption` in `PNC_SemanticDialogueBeats.lua` & `..._Environment.lua`.
  - Bounded per-speaker recent-realization LRU in `PNC_ConversationDirector.lua` + `PNC_SemanticSpeechTransport_Resolve.lua` / `PNC_SemanticSpeechTransport.lua`.
  - Turn-by-turn paced `SceneAdopters.lua` (`SocialConversation`) with `Adopters.Pump(now)`.
  - `PNC_StreetInteractionService.lua` & `PNC_DialogueMicroBeatDirector.lua` wired to real actor disposition/relationship, real `.convo` realization, and `SpeechTransport.Deliver` (zero bare `table.sort`).

## Repository State Vector
- `/home/psychopatz/Zomboid/Workshop/psychopatzCore`: `main` @ `5a5b4435` (2 unrelated modified files preserved untouched)
- `/home/psychopatz/Zomboid/Workshop/ProjectHoomans`: `main` (committing B2; 2 unrelated modified files preserved untouched)
- `/home/psychopatz/Zomboid/Workshop/DynamicTrading`: `main` @ `ff9abeee` (clean)
