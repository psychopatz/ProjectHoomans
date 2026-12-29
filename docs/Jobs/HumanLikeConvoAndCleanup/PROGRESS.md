# Progress: Human-Like Conversational Coherency, Self-Registering Shortcuts & Surgical Legacy Cleanup

## Status
- **Current State:** `SUPERSEDED BY ConvoEngineConsolidationAndSurfaceLexicon (S1-S4)`
- **Active Next Chunk:** Post-`C3` audit caught 7 defects (`Beats_Pump.lua` array-vs-hash bug, `C2` unwired in PH, `9` NLU eval failures, `convo_working_memory_and_perf_test`, `mp_server_file_guard`, `PH_ShortcutProviders` require, `TopicRegistry_Shortcuts.lua` 531 LOC); all 7 are folded directly into `ProjectHoomans/docs/Jobs/ConvoEngineConsolidationAndSurfaceLexicon/` **Phase `S1`** alongside the `SemanticCatalog` collapse (`S2`) and Core `SurfaceLexicon` migration (`S3`–`S4`).

## Verified Live Baseline (Captured Before Execution)
| Repository | Branch | HEAD | Worktree Note |
| :--- | :--- | :--- | :--- |
| `psychopatzCore` | `main` | `c00b0d65` | Clean (`F1`–`F6` + polish complete; `2` lexicons: `profanity` 363 + `survival_slang` 30; `78/78` NLU eval) |
| `ProjectHoomans` | `main` | `4a4ef4949` | Clean (`F3`–`F6` + polish complete; `0` `.convo` files; `974` audited pools = `0` findings) |
| `DynamicTrading` | `main` | `8837aff3` | Clean (`dt_standalone` 26/26 & `dt_expanded` 26/26; `0` strict audit findings) |

## Verified Pre-`C1` Splits & Gaps Being Closed
1. **4-Way QoL Shortcut Split:** `Menu_Root_Choices` (Full GUI landing), `Suggestions_Build_Sources` (post-turn, no `RepeatHistory`), `PNC_InlineChat` (`isPrebuiltRootRow` blacklist), and `DTCommon_TraderConvoChoices` (single-owner `TopicRegistry.BuildChoices`) diverge across surfaces, and clicked `TopicRegistry` shortcuts bypass `WorkingMemory` & `ConversationFloor`.
2. **3-Way Nested Hub & 2-Way Farewell Split:** `HubPresentationState.lua` duplicates `RepeatHistory` for `whats_up` only; empty hubs strand players on `"Back to topics"`; `PNC_ConversationFarewell.lua` & `ConversationSwitchAndFarewell.lua` overlap on close without unified `RecordVisit`.
3. **Proven 0-Block Dead Legacy:** `0` `RegisterBlock`/`RegisterSimple` callers exist anywhere in `ProjectHoomans`, yet `categoryChoices()` still evaluates 10 empty categories on every conversation open; `PNC_DialogueMicroBeatDirector*` (`846` LOC) duplicates `DialogueBeats`; `PNC_SemanticDialogueBeats_Pump` still iterates local `hooks` instead of Core `EventBeatRegistry`.
4. **Coherency & Knowledge Gaps:** No QUD expectation stack for bare human fragments, no 2-clause social+action splitting in live chat, robotic `"Didn't catch that."` on partial-entity prompts (`"what about Dennis?"`), only `2` word lexicons (`profanity`, `survival_slang`), and `0` Core everyday social intent dataset (`"who leads this place?"` -> `ASK_CLARIFICATION`).

## Phase Tracker
- [x] **`C1`** (`psychopatzCore@b0d4592d` -> `ProjectHoomans`, `DynamicTrading` verify 26/26 dual-profile): Self-registering `TopicRegistry` shortcut + nested-hub schema (`RegisterShortcutProvider`, `ProjectShortcuts`, `semanticKey` dedup, unified click-commit), Core `ConvoLifecycle`, `--audit-shortcuts` (`errors=0 warnings=0`), synthetic Mission-NPC provider test, 4-way QoL convergence, surgical dead-code purge (`01_PNC_ConversationDefinitionHelpers`, `10_PNC_ConversationCategories`, `Blocks_Graph`, `HubPresentationState`, `PNC_DialogueMicroBeatDirector*`), `street_interactions.lua` pure-data pool, `Beats_Pump` -> `EventBeatRegistry` + local commits.
- [x] **`C2`** (`psychopatzCore` committed): 2-slot QUD expectation stack (`WorkingMemory` + `core.qud_answers` clickable chips), 2-clause Social+Action splitting (`Parser_Pipeline`), slot-aware human clarification & in-character OOD (`social_clarify.lua`), 2-part tone-locked `MicroPlanner` + contradiction guard, `convo_engine_semantics` **8/8 PASS**.
- [x] **`C3`** (`psychopatzCore@3fcaacb2` -> `ProjectHoomans`, `DynamicTrading` verify 26/26 dual-profile): 4 new self-registering word lexicons (`roles_and_relations` 14, `emotions_and_states` 12, `compliment_features` 10, `knox_world` 14 — **6 domains / 443 entries / 1021 aliases / 0 collisions**), Core `social_intents.json` (**28 intents / 136 phrases** -> `SocialIntents_EN.lua`), `HumanLexiconAnnotator.lua` (self-registered, zero Core parser edits), `social_everyday.lua`, `adversarial_human_chat.json` (total `--eval-nlu --repo all`: **202/211 = 95.7%, OOD false positives: 0/14**), `--audit-lexicon all` OK, `--audit-shortcuts --strict` 0/0, `--audit-all --repo all --strict` 985 pools 0 findings, `--audit-ui --audit-affordances --strict` 0 findings.
