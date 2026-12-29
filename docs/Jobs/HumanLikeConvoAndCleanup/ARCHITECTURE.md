# Architecture: Human-Like Conversational Coherency, Self-Registering Shortcuts & Surgical Legacy Cleanup

## 1. Parent Objective
Deliver an interactive, natural, LLM-like conversational experience across **`psychopatzCore`**, **`ProjectHoomans`**, and **`DynamicTrading`** (zero breaking schema bumps, zero split systems, `< 2 ms/turn` Kahlua2 budget, `0` extra ModData save bytes) across three pillars:
1. **Self-Registering Shortcut & Nested Hub Registry + Lifecycle Unification (`C1`):**
   - Collapse the 4 competing QoL shortcut builders (Full GUI `Menu_Root_Choices`, post-turn `Suggestions_Build_Sources`, `/` `PNC_InlineChat`, and DT `TraderConvoChoices`) onto **one** Core-owned `TopicRegistry.ProjectShortcuts(ctx, opts)` + `RegisterShortcutProvider(id, spec)` (`PC_Registry`-backed) pipeline.
   - Support arbitrary future NPC types & mods (including future Mission NPCs) via `archetypes`, `factionTypes`, `tags`, `surfaces`, `semanticKey` deduplication, `salience` ranking, and first-class nested hubs (`opensHub`, `parentHub`, `autoHideWhenEmpty`, `autoExitWhenEmpty`).
   - Route every clicked shortcut through the **exact same** turn commit path (`WorkingMemory`, `activeQUD`, `ConversationFloor`, `ConvoAtmosphere` patience, `RepeatHistory`) as typed text.
   - Unify Openings, Mutual Introductions, and Farewells in one thin Core `ConvoLifecycle.lua` (`<= 250 LOC`) so `ConvoHooks`, `RepeatHistory` time-gap greetings, and `RecordVisit` work identically across Full GUI, `/` InlineChat, and Radio.
   - Surgically purge **only proven dead legacy code** (`01_PNC_ConversationDefinitionHelpers.lua`, `10_PNC_ConversationCategories.lua`, 0-block `categoryChoices()`, `_Blocks*` node builders, `HubPresentationState.lua`, and `PNC_DialogueMicroBeatDirector*` after rewiring street acts to `DialogueBeats`), while **preserving** all active colonist/neutral/looter/trader QoL shortcuts and stateful gameplay flows (`Gifts`, `Outcomes`, `Recruitment`, `Requests`).
2. **Human-Like Conversational Coherency Engine (`C2`):**
   - **2-Slot QUD (Question Under Discussion) Expectation Stack** on `WorkingMemory` (`activeQUD`, `expiresInTurns = 2`, RAM-only) so bare human fragments (*"just a scratch"*, *"yeah, let's go"*, *"nah, too risky"*, bare names on `"Who's asking?"`) resolve naturally AND surface 2–3 instant clickable 1st-person answer chips via `core.qud_answers`.
   - **2-Clause Social + Action Splitting** in `Parser_Pipeline` so compound turns (*"Sorry about earlier, follow me"*, *"Thanks, now watch the door"*, *"Fuck it, let's move"*) apply both the social act and the command/question in one turn.
   - **Slot-Aware Human Clarification & In-Character OOD Deflection** anchoring low-confidence utterances on recognized entities or close intent pairs (*"You asking where Dennis is, or how he's holding up?"*) instead of robotic `"Didn't catch that."`.
   - **2-Part Compositional Micro-Planner + Contradiction Guard:** Tone-locked optional lead-in (2–5 words) + grounded factual/command core (strictly max 1–2 sentences) validated against live wounds, weather, and policy.
3. **Human-Breadth Knowledge Packs & 200+ Adversarial Edge-Case Suite (`C3`):**
   - Add **4 self-registering word lexicons** (`compile_lexicon.py`, zero Core parser edits): `roles_and_relations_en.json`, `emotions_and_states_en.json`, `compliment_features_en.json`, `knox_world_en.json`.
   - Add **Core Everyday Social Intent Dataset** (`psychopatzCore/tools/nlp_datasets/en/social_intents.json`, ~25–30 everyday human intents compiled via `compile_intent_dataset.py`).
   - Add a **200+ minimal-pair & multi-turn adversarial eval suite** in `convo_sandbox` covering negation, double-negation, compound turns, QUD fragments, partial-entity disambiguation, sarcasm, reported speech, and 3–6 actor vocative switches (`0` OOD false positives, `0` strict audit findings).

---

## 2. Core Contracts (Zero Breaking Schema Bumps)

### 2.1 Self-Registering Shortcut & Nested Hub Schema (`PsychopatzCore.ConvoEngine.TopicRegistry`)
Extends existing `TopicRegistry v1` additively (zero parallel shortcut registries; 100% self-registering drop-in under `common/media/lua/shared/`):

- **Additive Fields on `TopicRegistry.Register(spec)`:**
  - Actor targeting: `archetypes = { ... }`, `factionTypes = { ... }`, `tags = { ... }` (alongside existing `roles`, `excludeRoles`, `modes`, `capabilities`).
  - Surface & dedup: `surfaces = { "root", "inline", "radio" }`, `semanticKey = "INTENT:SUBJECT:..."`, `salience = 0..100` (deterministic intra-band rank).
  - Nested hubs (max depth `2`): `opensHub = "<hubID>"`, `parentHub = "<hubID>"`, `autoHideWhenEmpty = true`, `autoExitWhenEmpty = true`.
  - Click-commit parity: `choice.commitThroughPipeline = true` (stamps `WorkingMemory`, `activeQUD`, `ConversationFloor`, `ConvoAtmosphere` patience, and `RepeatHistory`).
- **Dynamic Shortcut Provider (`TopicRegistry.RegisterShortcutProvider(id, spec)`):**
  - Backed by `PC_Registry` (`priority_desc`, `PC_Util.safeBoundary`).
  - Spec: `{ owner, priority, surfaces, modes, parentHub, matches = function(ctx) -> bool, collect = function(ctx, opts) -> rows }`.
  - Fast `matches(ctx)` pre-filter ensures unrelated NPCs (e.g. non-mission NPCs) pay O(1) cost with zero table allocations.
  - Built-in providers: `core.qud_answers`, `core.convo_hooks`, `core.social_inquiry`, `core.trade_registry`, `ph.beat_offers`, `ph.faction_toll`, `ph.generated_affordances`.
- **Single Projection Entry Point (`TopicRegistry.ProjectShortcuts(ctx, opts)`):**
  - `opts = { surface = "root"|"inline"|"radio", activeHub = nil|"<hubID>", maxChoices = 6, owners = nil }`.
  - Pipeline: (1) gather static topics across ALL registered owners (or filtered `owners`), (2) gather matching dynamic providers, (3) filter once by actor targeting + surface/mode + capabilities + `ActorKnowledge` (`knowledgeFacet`) + `RepeatHistory` (`choiceRepeat` + optional `invalidateKey`) + `when`, (4) evaluate `autoHideWhenEmpty` on hub openers (hide if `0` visible children), (5) deduplicate by `semanticKey` (highest band + salience wins), (6) sort via `PC_Util.sort` (`band_asc -> salience_desc -> order_asc -> id_asc`, pinning `isFarewell == true` strictly last), (7) apply surface cap (`root`: full list | `inline` & `radio`: flatten hub wrappers and keep top 5 + farewell).
  - Unified 5-variant button palette everywhere: `success`, `primary`, `warning`, `danger`, `quiet` (farewell pinned strictly by `isFarewell == true` / `band == "farewell"`, never `variant == "danger"`).

### 2.2 Unified Lifecycle Helper (`PsychopatzCore/ConvoEngine/ConvoLifecycle.lua`, `<= 250 LOC`)
- **`ConvoLifecycle.ResolveOpening(actor, ctx)`:**
  1. Unseen urgent/recent `ConvoHooks` (deduped via `RepeatHistory.Check`/`Commit`, `maxUses = 1`),
  2. `RepeatHistory.GetLastVisitGapHours`: `< 2h` crisp resume (*"Back already? Forgot something?"*) vs. `>= 72h` grounded reunion (*"Been a few days - glad to see you're still in one piece."*),
  3. Channel + feeling + bond + `worldEra` standard opening (`in_person` vs. `radio`).
- **`ConvoLifecycle.ResolveFarewell(actor, ctx)`:**
  - Single resolver for `PNC_ConversationFarewell`, `ConversationSwitchAndFarewell`, and DT `trader_farewell`.
  - Respects `channel.medium`, `closeReason` (`patience_exhausted`, `hostile_cutoff`, `danger`, `user_goodbye`), suppresses double-farewells, always calls `RepeatHistory.RecordVisit(playerKey, actorID, nowHours)`, and clears `activeQUD`.

### 2.3 Human-Like Coherency Primitives (`C2`, RAM-Only, `0` ModData Bytes)
- **2-Slot QUD Stack (`WorkingMemory.PushQUD` / `ResolveQUD` / `DecayQUD`):**
  - `activeQUD = { kind = "YES_NO" | "HEALTH_CHECK" | "PROPOSAL" | "IDENTITY_CLAIM" | "TOPIC_OFFER", topic, action, subject, expectedSlots, ttlTurns = 2, choices = { ... } }`.
  - Bare fragments (*"just a scratch"*, *"yeah, let's go"*, *"nah, too risky"*, *"maybe later"*, bare name `"Patz"`) resolve against `activeQUD` before falling back to `ASK_CLARIFICATION`.
  - Registered `core.qud_answers` shortcut provider automatically floats 2–3 clickable 1st-person answer chips to the `urgent` band.
- **2-Clause Social + Action Splitter (`Parser_Pipeline`):**
  - Splits `[Social/Repair Lead] + [Command/Question Core]` (e.g. `"Sorry about earlier, follow me"`, `"Thanks, now watch the door"`, `"Fuck it, let's move"`) via a bounded 2-clause pass so the IR carries `socialLead = { act, tone }` alongside the primary command/question.
- **Slot-Aware Human Clarification & In-Character OOD:**
  - When confidence is in the ambiguous zone (`0.30..0.64`) and an entity, lexicon concept, or top-2 close intents exist, emit `CLARIFY_DISAMBIGUATE` with concrete slots (*"You asking where Dennis is, or how he's holding up?"*).
  - True gibberish / OOD (`< 0.30`, no entities) uses mood/role-grounded in-character deflections (`social.clarify.ood`) rather than robotic parser errors.
- **2-Part Compositional Micro-Planner (`ConvoEngine/MicroPlanner.lua`, `<= 250 LOC`) + Contradiction Guard:**
  - Composes at most `[1 brief tone-locked lead-in (2-5 words)] + [1 grounded factual/command core]` (strictly `<= 2` sentences; never chains 3+ clauses; locks lead-in tone to current `feelingFamily`).
  - `GuardConsistency(replyText, ctx, decision)` blocks contradictions (e.g. chipper health claim while bleeding, verbal agreement when policy refused).

---

## 3. Non-Negotiable Quality, Performance & Safety Invariants
- **Zero Split Systems & Zero Breaking Schema Bumps:** Keep `PsychopatzSemanticIR v1`, `Dialogue v1` (use `Dialogue.RegisterKnownWhenKeys`), `TopicRegistry v1`, `0` extra ModData save bytes, pure-data Lua `Dialogue` only (`0` `.convo` files), pure ASCII (`-`), 1993 Knox Country voice.
- **Preserve Working Gameplay Flows:** Never delete `PNC_ConversationComposer_{Gifts,Outcomes,Recruitment,Requests,Runtime}.lua` or `PNC_ConversationOpeners.lua` — delete ONLY the proven 0-block dead code (`01_PNC_ConversationDefinitionHelpers.lua`, `10_PNC_ConversationCategories.lua`, `categoryChoices()`, `_Blocks*`, `HubPresentationState.lua`, `PNC_DialogueMicroBeatDirector*`).
- **Kahlua2 & Build 42 SP/MP Parity:** `PC_Util.sort` / `PNC.Core.Sort` with static comparators (zero bare `table.sort`), zero `OnTick` polling, zero hot-path closures/allocations, `PC_RuntimeRole` & `PC_Players`, `<= 350 LOC` cohesive modules, zero temporary files under `Contents/mods/**/media/`.
- **Hard Safety Invariant:** `hate_speech => mirrorable == false` enforced across all lexicons, compiler, and runtime; `0` OOD false positives across all eval suites.
