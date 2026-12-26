# Architecture: Conversation UI Audit, 1st-Person Perspective & Grounded NLP Polish

## 1. Parent Objective
Audit and polish the entire player-facing conversation experience across **PsychopatzCore**, **ProjectHoomans**, and **DynamicTrading** in place—with zero split systems—so that:
1. Every spoken player button reads in natural **1st-person 1993 Knox Country voice** (no 3rd-person narrator meta-labels like `"Ask about wellbeing"` or `"Remind them who caused the rift"`).
2. Every clickable button, hub, story branch, and free-text NLU turn functions cleanly end-to-end across Full GUI, `/` InlineChat, and Radio surfaces.
3. Replies and post-turn button suggestions feel grounded, persona-aware, and coherent ("talking to a person without an LLM"), verified continuously by an upgraded, filterable `convo_sandbox` audit/eval harness and Tier-0 quality gates.

## 2. Repository Dependency & Ownership Boundaries
All changes flow strictly in dependency order:
1. **`psychopatzCore`** — Portable conversation UI engines, `Dialogue`, `DialogueStories`, `TopicRegistry`, `FoundationRegistry`, `DialogueQualityAudit`, NLU pipeline (`PsychopatzSemantic*`), and the shared `tools/convo_sandbox/` audit/eval harness. Zero product-specific gameplay policy.
2. **`ProjectHoomans`** — Companion/survivor conversation UI adapters (`DialogueInput`, `DialogueSuggestions`, `ConversationComposer`), `RootChoices`, `PNC/Dialogue/*` packs & stories, `PNC/ConvoEngine/Intents/IntentDataset_EN.lua`, and EN/TL translations.
3. **`DynamicTrading`** — Trader conversation topics, choices, policies (`DTCommon/Conversation/*`), `DTCommon/Dialogue/*` packs & stories, and trader intent datasets. Must stay clean in both **DT_STANDALONE** (`PNC == nil`) and **DT_EXPANDED** modes.

## 3. Spoken-Button Perspective & `[Tag]` Contract
Every choice displayed in Conversation UI, InlineChat `/`, Radio Inline, and `convo_sandbox` falls into exactly one of two explicit kinds:

### A. Spoken Choices (Default)
* **Display rule:** Render the player's actual 1st-person spoken utterance (`utterance` / `say`) rather than a 3rd-person meta summary (`label`).
* **Forbidden patterns (blocking Tier-0 error):** Narrator/meta prefixes on spoken choices (`Ask ...`, `Tell ...`, `Say you're ...`, `Thank ...`, `Check in ...`, `Remind ...`, `Order ...`, `Cover ...`, `Press them ...`, `Confront ...`, `Warn ...`, `Acknowledge ...`, `Verify ...`, `Rotate ...`, `Look to ...`, `Invite ...`, `Confirm ...`, `Lie about ...`, `Don't tell ...`, `Give a fake ...`, `Part ways`, `Open trading`, `Trade with ...`, `Double down ...`, `Hold your ground ...`, `Swap notes ...`, etc.).
* **Allowed `[Tag]` Intent Cues (Whitelisted & Sparing):**
  A short bracketed tag is permitted **only** when two spoken lines would otherwise be ambiguous in intent or consequence (e.g., bluffing vs. telling the truth, de-escalating vs. intimidating, haggling, ending a standoff):
  * Whitelist: `[Bluff]`, `[Truth]`, `[Calm]`, `[Back off]`, `[Warn]`, `[Intimidate]`, `[Haggle]`, `[Apologize]`, `[Firm]`, `[Dismiss]`, `[Refuse]`, `[Spare]`, `[Pay]`, `[Quiet]`, `[Careful]`, `[Offer]`.
  * Format: `[Tag] <1st-person spoken line>` (e.g., `[Bluff] Call me Danny.`, `[Back off] Easy - nobody's drawing.`, `[Haggle] That's steep. Knock a little off?`).
  * Pure 1st-person quotes require **no** tag when intent is already obvious (`"Who are you?"`, `"How are you feeling?"`, `"Are you hurt?"`, `"Let's trade."`).
* **Single Text Authority:** Spoken suggestion copy lives once per surface/pack rather than drifting across `UI.json`, `UI_PNC_Conversation.json`, `suggestion_labels.lua`, and Lua `labelFallback` literals.

### B. UI Utility Controls (`kind = "ui_utility"`)
* Pure navigation/tool actions that are **not** spoken aloud (`[Back]`, `[View Dossier]`, `[Show Debug Text]`, `[More topics...]`, `[Cancel]`, `[Re-open]`) must set `kind = "ui_utility"` and `log = false` so the UI and perspective linter treat them as controls rather than speech.

## 4. Four-Layer Hybrid NLU Architecture (Zero Split Engines)
All free-text input flows through the existing `PsychopatzCore.ConvoEngine.NLU` pipeline with strict layer ownership:
1. **Layer 1 — Structural Normalizer, Clause Pre-Parser, Splitter & Elliptical Follow-Up:** Owns contractions, elongation, negation, multi-clause splitting, and discourse prefixes (`"wait, why?"`, `"hey, hold on"`) so discourse fillers never get stolen by imperative command rules (`STAY`).
2. **Layer 2 — High-Precision Patterns, Verb Frames & TopicRegistry:** Owns slot-bearing commands (`STORE`, `FETCH`, `WAIT_AT`, `MOVE`), exact trader/radio topics, and social acts (`SocialNLU`).
3. **Layer 3 — Compiled TF-IDF Intent Datasets (`IntentClassifier`):** Owns colloquial paraphrase breadth, survival slang, and typo tolerance across Core/Hoomans/DT datasets compiled via `psychopatzCore/tools/compile_intent_dataset.py` with strict gibberish rejection (`0%` OOD false positives).
4. **Layer 4 — Grounded Policy, Authority & Post-Turn Affordances:**
   * Companion orders require `actorAuthority.eligible == true` (non-companions refuse/deflect orders rather than saying `"Okay."`).
   * Bond resolution strictly binds to `player:*` target keys (never bleeding NPC-to-NPC family/friend bonds into player conversations).
   * Post-turn `generated_affordances` must respect the NPC's last speech act (never offer `"Yes, I accept."` / `"No, I don't agree."` after `ASK_CLARIFICATION` or identity repetition), and known one-shot facts (`knowsName == true`) hide `"Who are you?"` immediately.

## 5. `convo_sandbox` Audit & Evaluation Harness Contract
`psychopatzCore/tools/convo_sandbox/` is the canonical headless audit & QA lab (read-only against real saves, Kahlua2-guarded Lua 5.1):
* **Universal Scope Filters:** `--repo core|hoomans|dt|all`, `--surface full|inline|radio|all`, `--persona <id>|all`, `--suite nlu|ui|stories|hubs|edge|all`.
* **`--audit-context`:** Attaches a grounded Context Card (`situation`, `selection` + top-3 rejected higher-priority variants + `isFallback`, and annotated `nextChoices`) to every turn.
* **`--audit-ui` (`ui_perspective_audit.py`):** Scans static authoring files + live rendered choices across all 3 repos for 3rd-person/meta leaks, invalid `[Tag]` usage, and dead handlers.
* **`--audit-affordances`:** Checks post-turn button coherence across speech acts (`ASK_CLARIFICATION`, `QUESTION_RECEIVED`, `COMMAND_ACCEPTED`, `REFUSE`, `STORY_STEP`).
* **`--eval-nlu` (`nlu_eval.py`):** Evaluates held-out JSON suites (`tools/convo_sandbox/eval_suites/*.json`) for exact intent/action accuracy, minimal-pair collisions, negation flips, slang/typos, elliptical follow-ups, authority gates, and gibberish rejection, printing a Confusion Matrix.
* **`--crawl-ui` (`transcript_crawler.py`):** Walks landing choices, hubs, stories, and farewells across the filtered persona × surface matrix, writing a human- and AI-auditable Markdown + JSONL Transcript Pack with automatic invariant flags.

## 6. Performance & Safety Invariants
* Pure ASCII (`-`, never em/en-dash) across all authored strings.
* Kahlua2-safe Lua 5.1: `PC_Util.sort` / `PNC.Core.Sort` (zero bare `table.sort`), zero hot-path allocations/closures, zero `OnTick` polling.
* Single-authority SP/MP parity (`PC_RuntimeRole`, `PC_Transport`) and standalone `DTCommon` (`PNC == nil`) safety.
