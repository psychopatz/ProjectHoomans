# Legacy Conversation Blocks & Micro-Beat Director Audit (Read-Only)

> **Status:** Read-only disposition manifest produced in Phase `F4`. **NO files deleted in this job.**
> All caller counts measured against `ProjectHoomans/42.23/media/lua/**/*.lua` (excluding self).

## Summary
- **`client/PNC/Conversation/Blocks/ConversationComposer/`** — `17` files (`3,574` total LOC)
- **`PNC_DialogueMicroBeatDirector*.lua`** — `2` files (`846` total LOC)
- Only `PNC_ConversationComposer.lua` (`ext=2`) is imported externally; all `16` submodule files inside `ConversationComposer/` are strictly internal (`ext=0, int=1`).

## File-by-File Disposition Manifest

| File | LOC | Ext Callers | Int Callers | Disposition | Rationale |
| :--- | ---: | ---: | ---: | :--- | :--- |
| `PNC_ConversationComposer.lua` | 456 | 2 | 5 | **KEEP (Stateful Gameplay Flow)** | Thin public facade for gift/outcome/recruitment flows until unified DialogueStories migrate all callers. |
| `PNC_ConversationComposer_Blocks.lua` | 337 | 0 | 1 | **RETIRE (Duplicate Small-Talk / Static Menu)** | Static pre-semantic block assembly superseded by Core `Dialogue` pools + `DialogueStories`. |
| `PNC_ConversationComposer_Blocks_Graph.lua` | 413 | 0 | 1 | **RETIRE (Duplicate Small-Talk / Static Menu)** | Legacy block graph runner superseded by Core `ConvoSession` + `DialogueStories`. |
| `PNC_ConversationComposer_Context.lua` | 326 | 0 | 1 | **RETIRE (Duplicate Context Builder)** | Superseded by single shared per-turn context snapshot + Core `SocialBonds.BuildDialogueContext`. |
| `PNC_ConversationComposer_Gifts.lua` | 9 | 0 | 1 | **KEEP (Stateful Gameplay Flow)** | Gift transaction shim; migrate after gift consent flow uses Core `DialogueStories` actions. |
| `PNC_ConversationComposer_Gifts_Receive.lua` | 47 | 0 | 1 | **KEEP (Stateful Gameplay Flow)** | Authoritative gift-receive orchestration. |
| `PNC_ConversationComposer_Gifts_Receive_Context.lua` | 141 | 0 | 1 | **KEEP (Stateful Gameplay Flow)** | Gift-receive item/slot context projection. |
| `PNC_ConversationComposer_Gifts_Receive_Presentation.lua` | 210 | 0 | 1 | **KEEP (Stateful Gameplay Flow)** | Gift-receive UI presentation. |
| `PNC_ConversationComposer_Menu.lua` | 202 | 0 | 1 | **RETIRE (Duplicate Small-Talk / Static Menu)** | Static fallback menu superseded by dynamic `ConvoSession` + `ConvoHooks` landing chips. |
| `PNC_ConversationComposer_Menu_Root_Choices.lua` | 179 | 0 | 1 | **RETIRE (Duplicate Small-Talk / Static Menu)** | Hardcoded root menu options superseded by Core `DialogueStories` + semantic autocomplete. |
| `PNC_ConversationComposer_Outcomes.lua` | 97 | 0 | 1 | **KEEP (Stateful Gameplay Flow)** | Authoritative outcome bridge for gameplay transactions. |
| `PNC_ConversationComposer_Outcomes_Receive.lua` | 29 | 0 | 1 | **KEEP (Stateful Gameplay Flow)** | Outcome-receive entry shim. |
| `PNC_ConversationComposer_Outcomes_Receive_Context.lua` | 109 | 0 | 1 | **KEEP (Stateful Gameplay Flow)** | Outcome-receive state snapshot. |
| `PNC_ConversationComposer_Outcomes_Receive_Presentation.lua` | 123 | 0 | 1 | **KEEP (Stateful Gameplay Flow)** | Outcome-receive presentation. |
| `PNC_ConversationComposer_Recruitment.lua` | 245 | 0 | 1 | **KEEP (Stateful Gameplay Flow)** | Stateful squad recruitment contract & acceptance rules. |
| `PNC_ConversationComposer_Requests.lua` | 248 | 0 | 1 | **KEEP (Stateful Gameplay Flow)** | Stateful request/trade/help negotiation flow. |
| `PNC_ConversationComposer_Runtime.lua` | 351 | 0 | 1 | **RETIRE (Duplicate Small-Talk / Static Menu)** | Legacy block runtime superseded by Core `ConvoSession` + `ConversationFloor`. |
| `PNC_DialogueMicroBeatDirector.lua` | 473 | 1 | 0 | **RETIRE (Duplicate Beat Director)** | Parallel micro-beat scheduler superseded by `PNC_SemanticDialogueBeats` + Core `EventBeatRegistry` (`F5`). |
| `PNC_DialogueMicroBeatDirector_Stages.lua` | 373 | 1 | 0 | **RETIRE (Duplicate Beat Director)** | Legacy stage definitions coupled to `PNC_DialogueMicroBeatDirector.lua`. |

## Totals
- **KEEP (Stateful Gameplay Flow):** `11` files (`1,694` LOC) — gifts, outcomes, recruitment, requests, thin facade.
- **RETIRE (Duplicate Small-Talk / Static Menu / Beat Director):** `8` files (`2,702` LOC) — safe to delete in a dedicated cleanup pass once all remaining references migrate to `DialogueStories` / `EventBeatRegistry`.
