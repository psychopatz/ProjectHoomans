# Architecture: Emergent NLP Knowledge Expansion & Conversational Coherence (`K1`–`K4`)

## 1. Parent Objective
Transform the consolidated 4-stage `ConvoEngine` (`psychopatzCore` -> `ProjectHoomans` -> `DynamicTrading`) into a genuinely **100% NLP-driven, human-like emergent conversational system** (closing the ~48% immersion break rate observed in unscripted 31-line roleplay stress testing) with zero split systems, zero breaking schema bumps, `0` extra ModData save bytes, and `< 2 ms/turn` Kahlua2 runtime speed.

This architecture upgrades **four tightly integrated layers** in place:
1. **Precedence Hygiene & Core Chatbot Coherence (`K1`):**
   - Eliminate all 6 live precedence hijacks (`"don't shoot"` -> `ATTACK`, `"can we take them"` -> trader `buying_policy`, `kind = "hostile"` bandits -> `ROLE_INQUIRY`, `"got anything good for sale"` -> `GIFT`, `"forget the deadheads, get in the car"` -> `repair` dropping order, narrow `splitSocialLead` dropping `"sorry I snapped at you earlier, follow me"`).
   - Add 4 classic, deterministic chatbot coherence mechanisms into Core (RAM-only, `0` save bytes):
     - **Context-Conditioned Intent Reranker (`DialogueStateReranker`):** Applies bounded `+-0.10..0.15` priors across top-3 candidates using live state (active combat / recent `spatial_contact` beat, `role == "trader"`, `npc.injured == true`, `channel.medium`).
     - **Negation Scope, Modality & Hedging (`Normalizer` / `EnglishGrammar`):** Emits `negatedSpan`, `modality` (`IMPERATIVE` | `CONDITIONAL` | `HYPOTHETICAL` | `ABILITY`), and `hedge` once during normalization.
     - **Typed Multi-Entity Anaphora + Elliptical Substitution (`WorkingMemory`):** Tracks 4 typed registers (`lastPerson`, `lastItem`, `lastPlace`, `lastThreat`) so `"it"`/`"one"`, `"there"`, `"them"`, `"and Sarah?"`, and slot repairs (`"I meant X"`) resolve cleanly.
     - **Consecutive Clarify/OOD Anti-Loop Ladder (`WorkingMemory` + `social_clarify.lua`):** Escalates `clarifyStreak = 1 -> 2 -> 3` (polite ask -> helpful 2-option capability nudge -> crisp wrap-up) so NPCs never repeat `"Don't have time for riddles."` back-to-back.
   - Make **`SocialDefaultRouter.RegisterRoute(key, spec)`** `PC_Registry`-backed so future mods (e.g. `Dynamic-Objectives` Mission NPCs) drop in custom routes with zero Core edits.
   - Route apology + emotion/command turns (`"my bad, I'm just stressed"`, `"sorry I snapped, follow me"`) through `PsychopatzSocialApology.Evaluate` when an active grievance exists.
2. **Human-Breadth Knowledge Packs & Tone-Locked Surface Expansion (`K2`):**
   - Expand all 3 compiled intent datasets (`compile_intent_dataset.py`): `trader_intents.json` (`5 -> 14+`), `companion_intents.json` (`28 -> 45+`), `social_intents.json` (`28 -> 45+`).
   - Add 3 new self-registering compiled word lexicons (`compile_lexicon.py`, zero Core parser edits): `tactics_and_vehicles_en.json`, `medical_and_wounds_en.json`, `trade_and_economy_en.json`, plus add everyday base emotion words (`scared`, `afraid`, `worried`, `stressed`, `anxious`, `angry`, `mad`, `sad`, `lonely`) to `emotions_and_states_en.json`.
   - Expand `surface/*.json` (`surface_combat_en.json`, `surface_trade_en.json`, `surface_survival_en.json`) to replace dry `"Okay."` acks (`DEPOSIT_STORAGE`, `BOARD_VEHICLE`, `RETREAT`, `HAGGLE`, etc.) while honoring the `<= 3` `{lex.*}` anti-Mad-Libs cap.
3. **Interactive Coherence + Live World-Truth Resolvers & Spoken Actions (`K3`):**
   - Add **Multi-Turn Slot-Filling Forms** with digression recovery (`activeForm` on `WorkingMemory`, e.g. `"go scavenge"` -> `"Food, meds, or ammo?"` -> `"meds"`), **Top-1/Top-2 Margin Disambiguation** (`top1 - top2 < 0.12` -> concrete 2-option question + `DISAMBIGUATE_CHOICE` QUD chips), **Mixed-Initiative Follow-Ups** (capped at max 1 proactive question per 3–4 turns, suppressed in urgency/low patience, pushing `QUD`), and **Fuzzy Proper-Noun Entity Linker** (edit distance `<= 2` against nearby NPCs, Knox towns, and known factions).
   - Wire **4 read-only live world-truth fact providers** (zero extra zombie/world scans): `core.perception_threat` (`PsychopatzPerceptionCache.GetThreatSnapshot`), `core.world_events_intel` (`ScopedWorldEvents` + `WorldKnowledge`/`Gossip` with strict epistemic provenance), `ph.inventory_readiness` (`rec.inventory` + `IndividualNeeds`), `dt.market_and_route` (`SettlementMarket` + `HaggleService` + Caravan route).
   - Wire **Spoken Action Parity & Radio Awareness**: `"want to team up?"` -> `RECRUIT`, `"radio frequency?"` -> `radio_contact_exchange`, `"got anything good for sale?"` -> `TradeWindow` (respecting `IsTradeLockedOut`), `"call off the meet"` -> `handleCancelRendezvous`, `"get in the car"` / `"bail out"` -> vehicle board/exit, `"carry Dennis"` -> `CarryService`, `"let me patch you up"` -> medical triage, plus `Channel.HasCapability` deflections over radio and `Performance.Pipeline` emotive cues.
4. **Roleplay Regression Gate & Closed-Loop Telemetry (`K4`):**
   - Add `convo_sandbox.py --eval-roleplay` (6 multi-turn unscripted scenarios asserting **realized reply quality** — failing on dry `"Okay."`, generic `"Let me think about that."`, consecutive duplicate OOD lines, or combat/trade hijacks).
   - Add opt-in missed-utterance collector (`0` ModData save bytes) + `convo_sandbox.py --cluster-misses` to group real playtest misses by role/channel/phrase.
   - Expand `--eval-nlu --repo all` to `300+` cases (`100.0%` pass, `0` OOD false positives).

---

## 2. Core Contracts (Additive on Existing 4-Stage Pipeline — Zero Split Systems)

### 2.1 Stage-1 Coherence Extensions (`psychopatzCore/ConvoEngine/NLU/`)
- **`Normalizer` / `EnglishGrammar`:**
  - `normalized.negatedSpan = { active = bool, cue = "don't"|"not"|"never"|"stop", startIdx, endIdx, targetTokens = { ... } }`
  - `normalized.modality = "IMPERATIVE" | "CONDITIONAL" | "HYPOTHETICAL" | "ABILITY" | "DECLARATIVE"`
  - `normalized.hedge = bool` (`maybe`, `kinda`, `i guess`, `sort of`)
- **`FuzzyEntityLinker.lua` (`<= 220 LOC`):**
  - Bounded edit-distance (`<= 2`) canonicalizer over `{ nearbyNPCNames, knoxTowns, knownFactions }` run strictly when exact match misses; zero global scans.
- **`DialogueStateReranker.lua` (`<= 200 LOC`):**
  - Reranks `result.candidates[1..3]` using live `options.dialogueState` (`inCombat`, `recentBeatType`, `actorRole`, `npcInjured`, `channelMedium`, `activeQUD`, `activeForm`) with bounded `+-0.15` priors.
  - Flags `result.diagnostics.closeAmbiguity = { top1, top2, margin }` whenever `top1.score - top2.score < 0.12` (emitting `DISAMBIGUATE_CHOICE` QUD + 2 instant clickable pills).
- **Generalized `splitSocialLead` (`Parser_Pipeline.lua`):**
  - Splits any leading social/apology/thanks/dismissal clause (`sorry ...`, `my bad ...`, `thanks ...`, `forget the ...`, `never mind the ...`) followed by `,` or `;` + a parseable command/question tail, preserving both `ir.socialLead` and the primary command/question.

### 2.2 WorkingMemory RAM-Only Discourse State (`PsychopatzConvoWorkingMemory.lua`, `0` Save Bytes)
- **Typed Anaphora Registers:** `wm.lastPerson`, `wm.lastItem`, `wm.lastPlace`, `wm.lastThreat`, plus `wm.lastQuestionIR` for elliptical substitution (`"and Sarah?"`, `"what about ammo?"`) and slot repair (`"I meant X"`).
- **Slot-Filling Form:** `wm.activeForm = { intent, action, requiredSlots, filledSlots, promptSlot, ttlTurns = 3, digressed = false }`.
- **Anti-Loop Escalation:** `wm.clarifyStreak` (`0..3`, resets to `0` on any successful understood turn).
- **Mixed-Initiative Cooldown:** `wm.lastProactiveTurn` (enforces `>= 3` turns between NPC proactive follow-up questions; suppressed whenever `inCombat`, `urgent`, or patience is `low`/`exhausted`).

### 2.3 Extensible Default Routing & World-Truth Fact Providers
- **`SocialDefaultRouter.RegisterRoute(key, spec)` (`PC_Registry`-backed):** Replaces static-only `ROUTES_BY_KEY` so Core, PH, DT, and future mods register default social routes identically to `LexiconRegistry`, `EventBeatRegistry`, and `TopicRegistry`.
- **Live World-Truth Fact Providers (`Facts.RegisterProvider`):**
  - `core.perception_threat` -> `PsychopatzPerceptionCache.GetThreatSnapshot` (nearby zombie count, urgency, cover)
  - `core.world_events_intel` -> `ScopedWorldEvents` + `WorldKnowledge` / `Gossip` (preserving `witnessed` / `rumor` / `unknown` provenance)
  - `ph.inventory_readiness` -> `rec.inventory` / equipped weapon & ammo count + `IndividualNeeds`
  - `dt.market_and_route` -> `SettlementMarket` + `HaggleService` + Caravan route state

---

## 3. Non-Negotiable Quality, Performance & Safety Invariants
- **Zero Breaking Schema Bumps & Zero Split Systems:** Keep `PsychopatzSemanticIR v1`, `Dialogue v1`, `TopicRegistry v1`, `0` extra ModData save bytes, pure-data Lua only (`0` `.convo` files), pure ASCII (`-`), 1993 Knox Country voice.
- **Anti-Mad-Libs Guardrail:** Max `3` `{lex.*}` slots per line, tone-locked to `voiceRegister` + `feelingFamily`, verified via `DialogueQualityAudit.AuditSurfaceTemplates()` inside `--audit-all --strict`.
- **Kahlua2 & SP/MP Parity:** `PC_Util.sort` / `PNC.Core.Sort` with static comparators (zero bare `table.sort`), zero `OnTick` polling, zero hot-path allocations/closures, `PC_RuntimeRole` & `PC_Players`, `<= 350 LOC` cohesive modules, zero temporary files under `Contents/mods/**/media/`.
- **Hard Safety & Quality Gates:** `hate_speech => mirrorable == false`, `0` OOD false positives, `0` strict `convo_sandbox` audit findings (`--audit-lexicon`, `--audit-shortcuts`, `--audit-all --strict`, `--audit-ui --audit-affordances --strict`), `100%` `--eval-nlu --repo all` (`300+` cases), `100%` `--eval-roleplay` (`6` scenarios), `0` Kahlua2 warnings (`pz_verify.py --kahlua --severity WARNING`), and full Core/PH/DT (`dt_standalone` + `dt_expanded`) Lua & Tier-0 parity.
