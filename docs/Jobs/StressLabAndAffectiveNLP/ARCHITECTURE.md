# Architecture: EN Offline Stress Lab, Affective Fallback & Dataset Distillation (`K6-0`–`K6-4`)

## 1. Parent Objective
Harden and elevate the **English (`EN`)** conversational pipeline across `psychopatzCore`, `ProjectHoomans`, and `DynamicTrading`—without breaking schema versions, adding runtime lag, or introducing split systems—by:
1. Closing the 3 verified post-`K5` live edge cases and adding compact English indirect-speech / litotes normalization (`K6-0`).
2. Turning `psychopatzCore/tools/convo_sandbox/` into a deterministic **6-mode Offline Stress Lab** (`--stress-fuzz`, `--stress-ood` using CC-BY 3.0 CLINC150 `1,000` real OOS queries, `--stress-soak`, `--stress-surface`, `--stress-bot`, and `--stress-autocomplete`) with per-stage failure attribution (`K6-1`).
3. Adding a lean, permissive open-dataset **Affective Fallback Scorer** (distilled from **MIT VADER** + **Apache-2.0 GoEmotions**, strictly filtered for 1993 Knox Country English) + a compact **Survival Affordance Map** (`survival_affordances_en.json`) so unseen emotional or symptom-only player utterances receive personality-, bond-, and mood-grounded survivor replies instead of `"Speak plain"` (`K6-2`).
4. Adding offline, collision-checked English synonym mining (**OEWN CC-BY 4.0** + **Moby Thesaurus Public Domain**, EN-only) and unifying playtest miss triage (`--triage-misses`) over `MissedUtteranceCollector` + `ingest_telemetry_to_dataset.py` (`K6-3`).
5. Running a stress-driven fix pass until every Stress Lab, NLU, Roleplay, RAM/latency, and cross-repo gate passes cleanly (`K6-4`).

**Language Scope:** Strictly **English (`EN`)** in this job. Keep `lang = "EN"` registry keys extensible so future languages can plug in later without architectural rework, but do not add Tagalog or non-EN extraction/datasets yet.

---

## 2. Architecture Contracts (Zero Split Systems, Zero Breaking Schema Bumps)

### 2.1 Stage-1 EN Indirect-Speech & Litotes Normalization (`PsychopatzSemanticEnglishNLP.lua`)
- Add a compact, pure-data EN indirect-request wrapper table (`~60–80` rules, `0` regex bloat):
  - Strips polite/conversational frames before matching: `"any chance you could <X>"`, `"mind <verb>ing <X>"`, `"would you please <X>"`, `"could you maybe <X>"`, `"do you think you could <X>"`.
  - Flips common EN litotes before scoring: `"not bad"` / `"not terrible"` / `"pretty decent"` -> positive valence marker; `"not great"` / `"not good"` -> negative valence marker.
- Preserves raw `rawText` and sets `normalized.indirectRequest = true` so downstream policy/tone knows the player asked politely rather than barking an order.

### 2.2 Distilled Affective Fallback Scorer (`PsychopatzCore/ConvoEngine/NLU/AffectiveFallbackScorer.lua`, `<= 250 LOC`)
- **Upstream Provenance & Licensing (Stored under `psychopatzCore/tools/nlp_datasets/lexicons/upstream/`):**
  - `vader_lexicon.txt` + `LICENSE_vader_MIT.txt` (**MIT**)
  - `goemotions_cues.json` + `LICENSE_goemotions_APACHE2.txt` (**Apache-2.0**)
  - `clinc150_oos.json` + `LICENSE_clinc150_CCBY3.txt` (**CC-BY 3.0**, test-only OOD harness input)
- **Offline Compiler (`psychopatzCore/tools/compile_affect_lexicon.py` with `--check`):**
  - Filters strictly to pure ASCII (`-`), 1993 Knox Country English (explicit modern/internet/tech blocklist: `lol`, `wifi`, `uber`, `netflix`, `emoji`, `crypto`, `broski`, `tbh`, `fomo`, `app`, `smartphone`, `website`, `email`, etc.).
  - Auto-shards into `<= 600`-entry Kahlua2-safe Lua tables under `common/media/lua/shared/PsychopatzCore/Definitions/Lexicons/AffectLexicon_EN*.lua` (`~1,200–1,500` high-signal valence/emotion words + degree modifiers `really`/`barely`/`kinda`/`very`/`hardly`).
  - Hard RAM budget: `AffectLexicon_EN*` `<= 250 KB` under `lua5.1`; combined boot RAM across all input + surface + affect lexicons `<= 1.6 MB`.
- **Runtime Firing Contract (Inside `TurnPipeline.lua` ONLY — Zero Parallel Pipelines):**
  1. Runs **only** when no concrete command, question, trade, form, or QUD intent matched (`conf < 0.60`).
  2. **Question & Task OOD Guard:** Refuses to fire on factual/task interrogatives (`what's`, `how do i`, `can i book`, `where is my`, `reset my`, `balance`, `flight`, `account`, `password`) or random gibberish so **CLINC150 1,000-query OOD false positives stay `< 1.5%`** (and **`0%`** false `ATTACK`/`INSULT`/`GIFT`/`TRADE`).
  3. Applies `negatedSpan` valence inversion (`"not happy"` -> negative, `"never scared"` -> calm/reassured) and degree modifiers (`"really"` `* 1.3`, `"barely"` `* 0.5`).
  4. Fires only when strong affective signal exists (`|valence| >= 0.45` or `>= 1` concrete emotion cue with `>= 2` recognizable English content tokens) -> emits `{ affectKind = "grief"|"fear"|"anger"|"gratitude"|"warmth"|"relief"|"despair", valence }` routed through `SocialDefaultRouter` into personality-, bond-, and mood-gated pure-data pools (`common/.../Dialogue/Social/social_affect_fallback.lua`).
  5. **Personality & Bond Grounding:** Warm companions comfort; guarded strangers stay grounded/cautious; hostile rivals brush off or sneer—never generic customer-service empathy.

### 2.3 Compact Survival Affordance Map (`survival_affordances_en.json` -> `SurvivalAffordances_EN.lua`)
- Small curated JSON (`~60` entries, compiled via `compile_lexicon.py` or `compile_affect_lexicon.py`) mapping symptom/problem cues to concrete survival needs (`bleeding -> bandage`, `freezing/shivering -> warmth_fire`, `pitch dark -> flashlight`, `locked door -> crowbar`, `starving -> food`, `out of shells/dry -> ammo`).
- Consulted in `TurnPipeline.lua` when the player states a survival symptom without an explicit command (*"I'm freezing out here"*, *"I'm bleeding bad"*), linking directly to grounded survivor reactions or aid/triage offers.

### 2.4 Six-Mode Offline Stress Lab (`psychopatzCore/tools/convo_sandbox/`)
All stress modes run offline through `sandbox_worker.lua` (exact same `TurnPipeline.lua` as live gameplay) and report **per-stage attribution** (`PatternMatcher` | `VerbFrameParser` | `IntentClassifier` | `LexiconRegistry` | `AffectiveFallback` | `Policy`):
1. **`--stress-fuzz --seed 42`:** `2,000+` seeded mutations of golden cases (typos, dropped apostrophes, elongation, casual prefixes, ALL-CAPS, random 2-clause splices). Gate: `>= 94%` intent stability, `0` false `INSULT`/`ATTACK`.
2. **`--stress-ood`:** `1,000` real English non-PZ queries (`clinc150_oos.json`). Gate: `< 1.5%` OOD false positives, `0%` false `ATTACK`/`INSULT`/`GIFT`/`TRADE`.
3. **`--stress-soak`:** `100` turns × `8` personas × `3` channels in `lua5.1`. Gate: `<= 20 KB` heap drift across 100 consecutive turns, `p95 < 2.0 ms/turn`, `0` Lua errors, `0` consecutive duplicate replies, `0` stuck `activeForm`/`activeQUD`.
4. **`--stress-surface`:** Exhaustive `(feelingFamily × role × socialStyle × bondClass)` expansion over every `{lex.*}` template via real `Dialogue.Select`. Gate: `0` stripped tokens/punctuation-only lines, `0` `"a <vowel>"`, `0` double spaces.
5. **`--stress-bot`:** Automated multi-turn state-machine player mixing shortcut clicks, 2-word QUD replies, mid-form digressions, insult->apology recovery, and combat-beat follow-ups. Gate: `0` dead ends, `0` crashes, `0` forbidden replies.
6. **`--stress-autocomplete`:** Queries every registered `PsychopatzSemanticAutocomplete` suggestion and executes it right back through `TurnPipeline`. Gate: `100%` of suggested phrases resolve cleanly (zero bounces to `ASK_CLARIFICATION`).

### 2.5 Unified Playtest Miss Triage (`--triage-misses`)
- Extends `convo_sandbox.py --cluster-misses` + `tools/ingest_telemetry_to_dataset.py` to classify each real playtest miss into:
  - **Paraphrase Gap** (candidate for `*_intents.json`),
  - **Collision / Precedence Bug** (exact stage that hijacked it), or
  - **Reply / Pool Gap** (parsed cleanly but fell to generic reply).

---

## 3. Non-Negotiable Quality, Performance & Safety Invariants
- **EN-Only Scope:** English pipeline only (`lang = "EN"`). No Tagalog/non-EN mining or translation files in this job.
- **Zero Breaking Schema Bumps & Zero Split Systems:** Keep `PsychopatzSemanticIR v1`, `Dialogue v1`, `TopicRegistry v1`, `0` extra ModData save bytes, pure-data Lua only (`0` `.convo` files), pure ASCII (`-`), 1993 Knox Country voice.
- **Anti-Mad-Libs & License Hygiene:** Hard cap `<= 3` `{lex.*}` tokens/line; commit only permissive upstream extracts (`MIT`, `Apache-2.0`, `CC-BY 3.0/4.0`, Public Domain) with exact `LICENSE_*.txt` files; never commit NC-SA corpora (`DailyDialog`) into shipping Lua.
- **Kahlua2 & SP/MP Parity:** `PC_Util.sort` / `PNC.Core.Sort` with static comparators, zero `OnTick` polling, zero hot-path allocations/closures, `PC_RuntimeRole` & `PC_Players`, `<= 350 LOC` cohesive modules, `DT_STANDALONE` (`PNC == nil`) + `DT_EXPANDED` parity.
- **Hard Safety & Budget Gates:** `hate_speech => mirrorable == false`, total boot RAM `<= 1.6 MB`, `<= 20 KB` 100-turn soak drift, `p95 < 2.0 ms/turn`, `0` strict audit findings, `0` Kahlua2 warnings (`pz_verify.py --kahlua --severity WARNING`).
