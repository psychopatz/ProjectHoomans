# Architecture: Reusable Lexicon Framework, Compiler & English Profanity/Insult NLU

## 1. Parent Objective
Build a **reusable, compiler-driven Lexicon & Closed-Primitive Knowledge Framework** inside **`psychopatzCore`**, prove it end-to-end with **Pack #1: English Profanity, Survival Insults & Hate-Speech NLU** across **`psychopatzCore`** -> **`ProjectHoomans`** (with **`DynamicTrading`** standalone & expanded parity), and integrate live inspection directly into the existing **`convo_sandbox`** harness (CLI + GUI + `DialogueQualityAudit`) with **zero split systems** and **zero breaking schema version bumps**:
1. **Reusable Knowledge Foundation:** One generic `LexiconRegistry` (`PC_Registry`-backed) + one deterministic Python compiler (`tools/compile_lexicon.py`) so future word-lexicon domains (compliment features, survival slang, regional idioms, additional languages) drop in as `1 JSON file + 1 compile command + 1 Lua Dialogue pool`.
2. **Closed Profanity/Insult Primitives:** Hundreds of messy surface words, leetspeak/obfuscations, and hate-speech slurs collapse into a fixed 4-axis primitive (`pragmaticFrame` x `insultKind` x `insultForm` x `insultSeverity` + `mirrorable` safety invariant) inside existing `PsychopatzSemanticIR v1` and `Dialogue v1` (0 extra ModData/save bytes).
3. **Pragmatic Context Separation (7 Edge-Case Frames):** Distinguish directed insults (`INSULT`), hate speech (`HATE_SPEECH`), hostile dismissals (`HOSTILE_REMARK`), bare venting (`SWEAR_VENT`, 0 penalty), world/situation curses (`COMPLAIN`, 0 penalty), self-insults (`SELF_REFLECTION`, 0 penalty), and positive/negated profanity (`"you're not an idiot"`, `"thank fuck"`, `"you're fucking awesome"` -> positive, never hostile), plus profane-intensifier commands (`"follow me goddamn it"` -> executes `FOLLOW` with `playerTone = "rough"`).
4. **Anti-Formulaic, Personality-Driven Mirroring:** NPCs grammatically echo regular insults (`"No, you're the idiot here."` for `noun`, `"I'm not the useless one here."` for `adj`) only when personality, bond, and escalation fit (~35-45% rate via per-line `lineTokensPresent`, never twice in a row, never on Hit 2+ `annoyed`/`fed_up`, and **strictly never** on `hate_speech` where `mirrorable = false`).
5. **First-Class `convo_sandbox` Inspection & Deterministic Auditing:** CLI `--audit-lexicon` / `--inspect-lexicon`, enhanced `--say` trace (`lex=(...)`), a compact **Lexicons** tab in `convo_sandbox_gui.py`, permanent `DialogueQualityAudit` grammar & zero-slur-echo matrix checks, and held-out `eval_suites/profanity_and_insults.json`.

---

## 2. Repository Ownership & Strict Dependency Order
1. **`psychopatzCore`** *(Generic Lexicon Framework, Compiler, English Profanity Pack, NLU Pragmatic Router, Core Dialogue Pools & `convo_sandbox` Harness)*:
   - `tools/nlp_datasets/lexicons/upstream/dsojevic_en.json` + `LICENSE_dsojevic_MIT.txt` *(MIT upstream baseline: 434 entries, 809 match variants, 40 exception lists, severity 1-4, tags: `sexual`, `lgbtq`, `racial`, `general`, `shock`, `religious`)*.
   - `tools/nlp_datasets/lexicons/profanity_en.json` *(human-editable English source of truth combining curated 1993 Knox survival insults + imported MIT `dsojevic_en.json` entries with explicit `form`, `kind`, `severity`, `mirrorable`, `exceptions`)*.
   - `tools/compile_lexicon.py` *(generic deterministic compiler + Scunthorpe/normal-chat collision gate + optional `--import-dsojevic` importer)*.
   - `42.23/media/lua/shared/PsychopatzCore/ConvoEngine/Social/LexiconRegistry.lua` *(generic `PC_Registry`-backed O(1) lookup, exception guard, canonical normalization, and `Audit()` API)*.
   - `common/media/lua/shared/PsychopatzCore/Definitions/Lexicons/ProfanityLexicon_EN.lua` *(compiled Kahlua2-safe Lua pack)*.
   - `42.23/media/lua/shared/PsychopatzCore/ConvoEngine/NLU/Social/PsychopatzSocialNLU.lua` *(reads `LexiconRegistry` on `Register()` + 7-context pragmatic router)*.
   - `42.23/media/lua/shared/PsychopatzCore/ConvoEngine/Social/SocialActRegistry.lua`, `Actors/PsychopatzFeeling.lua`, `server/.../PsychopatzActorSocialServer.lua`.
   - `common/media/lua/shared/PsychopatzCore/Dialogue/Social/social_acts.lua` *(and `social_profanity.lua` for `social.act.hate_speech` and `social.act.swear_vent`)* + `DialogueQualityAudit_Matrix.lua` grammar/slur-echo probes.
   - `tools/convo_sandbox/` (`convo_sandbox.py`, `sandbox_worker.lua`, `convo_sandbox_gui.py`, `eval_suites/profanity_and_insults.json`).
2. **`ProjectHoomans`** *(Companion/Survivor Wiring & Role/Bond Dialogue Extensions)*:
   - Forward `insultTerm` -> `tokens["slot.insult_term"]` (ONLY when `insultMirrorable == true`), `complaintTarget` -> `tokens["slot.complaint_target"]`, `insultForm`, `insultKind`, `insultSeverity`, and `insultMirrorable` in `LocalResponse_SelectorContext.lua` + `LocalResponse_Resolve.lua`.
   - Enforce RAM-only `lastMirroredTurn` anti-repeat guard on the active conversation session so an NPC never mirrors an insult two turns in a row.
   - Route `SWEAR_VENT` (`0` penalty, non-directed) and `HATE_SPEECH` (immediate cutoff/harsh penalty) cleanly through `Policy_IntentBranch.lua`, `Input_Actions_Core.lua`, `PNC_ClientRequests_Semantic.lua`, and `PNC_ServerSemanticSocialInteractionCommandHandler*.lua`, scaling `INSULT` deltas by `insultSeverity`.
   - Enrich `common/media/lua/shared/PNC/Dialogue/Social/conflict_and_reactions.lua` (`semantic.hostile_remark` / `social.act.insult` / `social.act.swear_vent` / `social.act.hate_speech`) with role-, bond-, and feeling-aware mixed mirrored/non-mirrored variants.
3. **`DynamicTrading`** *(Read-Only Non-Regression + Automatic Inheritance Verification)*:
   - Verify both `DT_STANDALONE` (`PNC == nil`) and `DT_EXPANDED` stay 100% green and automatically inherit Core profanity/insult mirroring, `SWEAR_VENT` (0 penalty), and `HATE_SPEECH` cutoff via `PsychopatzActorSocialServer` + `DTCommon_TraderDemeanor`.

---

## 3. Core Contracts (Zero Breaking Schema Bumps)

### 3.1 Generic `LexiconRegistry` Contract (`PsychopatzCore.ConvoEngine.LexiconRegistry`)
Backed by `PsychopatzCore/Collections/PC_Registry` (`orderBy = "priority_desc"`, `onDuplicate = "replace"`, `:Extend()` for modder/locale packs).

Each lexicon domain (e.g., `"profanity"`, future `"compliment_features"`, `"survival_slang"`) registers entries with:
```lua
{
    canonical = "idiot",          -- clean ASCII display word for mirroring
    aliases = { "idiot", "idiots", "id10t", "idiott" },
    form = "noun",                -- noun | adj | phrase | expletive
    kind = "intelligence",        -- domain-closed category
    severity = "mild",            -- mild | moderate | severe
    mirrorable = true,            -- hard-enforced false when kind == "hate_speech"
    exceptions = {},              -- whole-word / substring false-positive guards
    lang = "EN",
}
```
Public O(1) runtime API:
- `LexiconRegistry.RegisterPack(domain, lang, entries, opts)`
- `LexiconRegistry.LookupToken(domain, token, lang)` -> `entry | nil`
- `LexiconRegistry.MatchTokens(domain, tokens, lang)` -> `{ entry, matchedText, startIdx, endIdx } | nil` *(longest-match bigram/phrase first, then single token, honoring `exceptions`)*
- `LexiconRegistry.GetAliasesByFilter(domain, filterFnOrTable, lang)` -> sorted list for `SocialNLU` concept registration
- `LexiconRegistry.Audit(domain)` -> `{ ok, counts, errors }` *(enforces closed enum values, ASCII canonicals, `hate_speech => mirrorable == false`, zero alias collisions across distinct canonicals)*

### 3.2 Closed Profanity Primitive Contract (English Pack #1)
- **Additive `Dialogue` Condition Fields (via `Dialogue.RegisterKnownWhenKeys` — `Dialogue v1` unchanged):**
  - `insultForm`: `"noun" | "adj" | "phrase" | "expletive"`
  - `insultKind`: `"intelligence" | "competence" | "character" | "trade" | "vulgar" | "hate_speech"`
  - `insultSeverity`: `"mild" | "moderate" | "severe"`
  - `insultMirrorable`: `boolean`
- **IR Slots (`PsychopatzSemanticIR v1` unchanged):**
  - `ir.slots.insultTerm` = `{ type = "TEXT", value = canonical }` *(normalized to clean canonical word)*
  - `ir.slots.insultForm`, `ir.slots.insultKind`, `ir.slots.insultSeverity`, `ir.slots.insultMirrorable`
  - `ir.slots.complaintTarget` = `{ type = "TEXT", value = worldSubject }` *(already supported)*
- **Token Injection Rule (Hard Safety Invariant):**
  - Populate `tokens["slot.insult_term"] = canonical` **ONLY IF** `insultMirrorable == true` AND `hostilityCount < 1` AND `not lastMirroredOnPreviousTurn`.
  - When `tokens["slot.insult_term"]` is `nil`, `Dialogue_Select`'s per-line `lineTokensPresent` automatically skips mirrored lines and selects non-mirrored lines cleanly.
- **Pragmatic 7-Context Routing (`PsychopatzSocialNLU.lua`):**
  1. **Directed Hate Speech:** `HATE_SPEECH` (`severity = "severe"`, `mirrorable = false`, `-14` approval, `escalationThreshold = 1` -> instant cutoff / `fed_up`, `disgust` / `angry`).
  2. **Directed Insult:** `INSULT` (`severity = mild (-3) | moderate (-6) | severe (-10)`, captures `{slot.insult_term}` + `form` + `kind`).
  3. **Directed Hostile Dismissal:** `HOSTILE_REMARK` (`"shut up"`, `"fuck off"`, `"go to hell"`, `-6` approval).
  4. **Bare Venting / Exclamation:** `SWEAR_VENT` (`"fuck"`, `"shit"`, `"damn it"`, `"what the fuck"`, `"holy shit"`, `directed = false`, **`0` approval/respect penalty**).
  5. **World / Situation Curse:** `COMPLAIN` (`"fuck this rain"`, `"fuck these zombies"`, `"this goddamn cold"`, `worldDirected = true`, **`0` penalty**, captures `{slot.complaint_target}`).
  6. **Self-Directed Insult:** `SELF_REFLECTION` (`"i'm an idiot"`, `"i'm fucking useless"`, `selfDirected = true`, **`0` penalty**, captures `{slot.insult_term}`).
  7. **Positive / Negated Profanity & Profane Commands:** `"you're not an idiot"` -> `COMPLIMENT`/`COMFORT`; `"thank fuck"` -> `THANK`; `"you're fucking awesome"` -> `COMPLIMENT`; `"hell yeah"` -> `AGREE`; `"follow me goddamn it"` -> executes `FOLLOW` with `playerTone = "rough"` (`profaneModifier = true`).

### 3.3 Deterministic Compiler (`psychopatzCore/tools/compile_lexicon.py`)
- Reads `tools/nlp_datasets/lexicons/<domain>_en.json` (and optional `--import-dsojevic` merge helper that maps `dsojevic_en.json` tags `racial`/`lgbtq`/`religious` -> `kind = "hate_speech", severity = "severe", mirrorable = false`, and preserves all 40 `exceptions` lists).
- **Mandatory Collision Check:** Scans every compiled alias against all normal-chat examples across `tools/convo_sandbox/eval_suites/*.json`, `ProjectHoomans/tools/nlp_datasets/en/companion_intents.json`, and a built-in Project Zomboid survival-word guard list (`grass`, `glass`, `pass`, `shell`, `casing`, `basement`, `dam`, `cock the gun`, `shotgun`, `class`, `classic`, `assume`, `assist`, `scrape`, `scrap`). Fails non-zero on any collision!
- **Byte-Identical Output:** Sorts all keys/entries deterministically, outputs Kahlua2-safe Lua (`0` bare `table.sort`, pure ASCII `-`), and verifies round-trip idempotency.

### 3.4 `convo_sandbox` Inspection & `DialogueQualityAudit` Matrix
- **CLI (`convo_sandbox.py`):**
  - `--audit-lexicon [domain|all]`
  - `--inspect-lexicon <word_or_phrase>`
  - `--eval-nlu --suite profanity` (`eval_suites/profanity_and_insults.json`)
  - `--say` / REPL trace appends `lex=(canonical|form|kind|severity|mirror=true|false)` when a lexicon match fired.
- **GUI (`convo_sandbox_gui.py`):**
  - Add a compact **Lexicons** tab with domain/kind/severity/mirrorable filters, table browser, and a live test input box showing token-level lexicon match, pragmatic frame, `{slot.insult_term}`, and rendered NPC reply.
- **`DialogueQualityAudit_Matrix.lua`:**
  - Add 4 deterministic probes (`idiot` [noun/mild], `useless` [adj/moderate], `piece of shit` [phrase/severe], and synthetic `hate_speech` [mirrorable=false]) across the 8-persona matrix verifying: `0` unexpanded `{slot.*}`, `0` broken English (`"a idiot"`, `"an coward"`, `"the useless here"`), `0` slur echo, and distinct persona strategies.

---

## 4. Non-Negotiable Quality & Safety Invariants
- **English-Only Phase 1 (`EN`):** Keep the lexicon cleanly scoped to `lang = "EN"` first while keeping the `lang` key in the schema so future languages (`TL`, `ES`, etc.) drop in with zero code changes.
- **Pure-Data Lua `Dialogue` Only (`0` `.convo` files):** Pure ASCII (`-`, never em/en-dash), 1993 Knox Country voice, canonical tokens (`speaker.*`, `listener.*`, `target.*`, `{slot.insult_term}`, `{slot.complaint_target}`), `DialogueQualityAudit` clean.
- **Kahlua2 & SP/MP Parity:** `PC_Util.sort` / `PNC.Core.Sort` with static comparators, zero hot-path allocations/closures, `PC_RuntimeRole` & `PC_Players`, `<= 350 LOC` modular files, zero temporary staging directories inside `Contents/mods/**/media/`.
- **Zero Regression:** Preserve all existing Social Affection (`SA1`–`SA6`), Command NLU, `DynamicTrading` (`dt_standalone` + `dt_expanded`), and `mp_server_file_guard` gates.
