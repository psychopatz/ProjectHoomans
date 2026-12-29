# Architecture: Living NPC Affect, Conversation Gist, Pronouns & Personality Voice (`E1`–`E4`)

## 1. Parent Objective
Unify emotional state, conversational memory, pronoun/name hydration, and personality-driven voice conditioning across `psychopatzCore`, `ProjectHoomans`, `DynamicTrading`, and `convo_sandbox` — strictly **inside existing Core owners** (zero new split systems, zero new ModStorage schemas, `0` extra save bytes for affect/personality, flat O(1) memory scaling to 1,000+ NPCs, and `< 2.0 ms/turn` Kahlua2 performance).

This job closes the 5 verified post-`K6` seams that made live conversations feel amnesiac and samey:
1. **Unify Social Act Mutation & Fix Relationship Evaporation (`E1`):** Route interactive social acts (`INSULT`, `HATE_SPEECH`, `THREATEN`, `APOLOGIZE`, `COMPLIMENT`, `THANK`, `GIFT`, `COMFORT`, `FLIRT`) through one Core social-act mutation authority shared by `PsychopatzActorSocialServer`, ProjectHoomans interactive chat, DynamicTrading, and `sandbox_worker.lua` (eliminating the throwaway local `bond` bug where `approval` snapped `0 -> -3 -> -3 -> 0`).
2. **Continuous 3-Axis `PAD` Affect Inside `PsychopatzFeeling` (`E1`):** Upgrade `PsychopatzFeeling.lua` in place with a sparse, RAM-only 3-number affect vector (`V` Valence `-100..+100`, `A` Arousal `0..100`, `D` Dominance `-100..+100`) that consumes personality baseline, physical stats (`PNC_Mood`), `DispositionProjection`, and turn-by-turn social impulses — decaying lazily via `WorldAgeHours` (zero `OnTick`) and projecting deterministically into all **12 canonical feelings + intensity + read-only legacy `mood`** (retiring disconnected `npc.mood` writes and delegating `PatienceTracker.ResolveMood`).
3. **Compressed `ConversationGist` Inside `ConvoSessionMemory` (`E1`):** Store one compact 8-field `ConversationGist` (`~100` bytes) per active NPC<->Player pair inside existing Tier-2 `ConvoSessionMemory` (`MAX_TRACKED_ACTORS = 128` sparse LRU, survives clearing the chat transcript!) and compact ONLY significant grievances or good deeds into existing Tier-3 `PsychopatzSocial.memoryBank` using `consolidationKey` (merging repeated insults into 1 memory row, `0` new ModStorage schemas, `0` mirroring into PH `record.memory`).
4. **Universal Pronoun, Name & ~35% Vocative Hydration Inside `EpistemicReference` (`E2`):** Extend `EpistemicReference.HydrateTurnTokens(ctx, tokens)` (wrapping `Pronouns.Attach` for `speaker`/`listener`/`target`, dynamic knowledge- and mood-aware `{listener.vocative}` using known names on ~35% of turns with emotional-emphasis boost, `{gist.offense_ref}`, and `{gist.good_deed_ref}`) and call it once per turn across Core, PH, DT, and `sandbox_worker` — automatically unlocking hundreds of already-authored `{listener.vocative}`, `{listener.name}`, and `{target.*}` lines across all `1,003` pools.
5. **Personality Cadence, Semantic Offense Tiers, Realistic 1993 Profanity & Grievance Interruption Gate (`E2`–`E3`):**
   - Derive 3 zero-byte cadence bands (`verbosity`, `profanityStyle`, `warmth`) inside `PsychopatzActorPersonality.lua` and expose `voiceRegister` + `profanityStyle` + `warmth` to `SurfaceLexicon.lua` and `MicroPlanner.lua`.
   - Classify severe/vile harassment (`vile_harassment`, `profanity_insult`, `threat`, `hate_speech`) with personality-gated realistic 1993 profanity (preserving hard `hate_speech => mirrorable == false`) and in-person physical escalation hooks (high-aggression weapon raise/cutoff vs. timid recoil).
   - Add the **Grievance Interruption Gate** + **Fallback Tail-Stripper** inside `MicroPlanner.lua` (fixing all `1,003` pools at once so casual `"are you ok?"` right after severe insults never hits `"I'm okay. How about you?"`), wire `SocialApology` gradual recovery (bare `"sorry"` rejected on severe strikes; specific apology or gift repairs gradually), swap tone-deaf suggestion pills (`What's up?`) for repair/de-escalation chips during active grievances, and sync `PAD -> PerformancePipeline` resting moods (`idle_aversive` / `idle_vulnerable` / `idle_positive`).

---

## 2. Authoritative Ownership & Anti-Split Contract

| Domain | Single Authoritative Owner (Upgraded In Place) | Retired / Delegated Duplicates |
| :--- | :--- | :--- |
| **Social Act Mutation** | `PsychopatzCore/Actors/PsychopatzActorSocialServer` + `SocialActRegistry` + `SocialApology` + `SocialConsequences` | `sandbox_worker.lua` stops using a throwaway local `bond` table; PH interactive chat routes social acts through the shared Core social-act bridge. |
| **Live Affect & Mood** | `PsychopatzCore/Actors/PsychopatzFeeling` (3-axis `PAD` -> 12 feelings + read-only legacy `mood`) + `PsychopatzConvoAtmosphere` | Legacy ad-hoc `npc.mood` writes retired; `PatienceTracker.ResolveMood` delegates to `PsychopatzFeeling` + `ConvoAtmosphere`. `PNC_Mood` remains strictly upstream physical stats (`stress/boredom/unhappiness/pain`). |
| **Conversational Memory** | Tier 1: `WorkingMemory` (4-turn QUD/Forms/Anaphora) · Tier 2: `ConvoSessionMemory` (`ConversationGist` sparse LRU) · Tier 3: `PsychopatzSocial.memoryBank` (consolidated durable grievances/deeds) | **Zero** 7th memory store; **zero** raw chat transcript persistence; **zero** mirroring of `ConversationGist` into PH `record.memory`. |
| **Pronouns & Vocatives** | `PsychopatzCore/ConvoEngine/EpistemicReference` (`HydrateTurnTokens`) + `Pronouns` + `PsychopatzSocialBonds_DialogueContext` | **Zero** parallel `ConvoTokenHydrator`; `sandbox_worker.lua` and PH `LocalResponse` call `EpistemicReference.HydrateTurnTokens`. |
| **Personality & Voice** | `PsychopatzCore/Actors/PsychopatzActorPersonality` (7 axes + 3 derived cadence flags) + `VoiceProfileRegistry` + `SurfaceLexicon` + `MicroPlanner` | Zero trait double-counting; `SurfaceLexicon` & `MicroPlanner` read `voiceRegister`, `profanityStyle`, `warmth`, `verbosity`. |

---

## 3. Core Data Contracts (Memory-Bounded, O(1) Scaling)

### 3.1 Sparse RAM-Only `PAD` State (`PsychopatzFeeling.lua`, `0` Save Bytes)
- Keyed by `"actorKey::targetKey"` in bounded sparse LRU (`MAX_STIMULUS_ENTRIES = 128`, ~`25 KB` max even with 1,000+ spawned NPCs; zero tables allocated for uncontacted NPCs).
- Baseline `(V0, A0, D0)` derived deterministically from 7-axis `ActorPersonality` + `PNC_Mood` physical condition + `PsychopatzSocial` standing.
- Impulse table modulated by personality (`aggression`, `bravery`, `compassion`, `forgiveness`) + `bondClass`:
  - `VILE_HARASSMENT` / `HATE_SPEECH`: `dV = -45`, `dA = +35`, `dD = +15` (guard/brave) or `-20` (timid) -> immediately projects `disgust` or `angry` (`strong`).
  - `INSULT` / `HOSTILE_REMARK`: scales with `insultSeverity` and `offenseCount`; Strike 2+ compounds toward `V <= -70` (`hostile_cutoff`).
  - `THREATEN`: `dV = -35`, `dA = +40`, `dD = +20` (defiant) or `-35` (afraid).
  - `APOLOGIZE` (accepted): gradual recovery (`dV = +18..+28`, `dA = -20`) — never instant amnesia on severe strikes.
  - `MEDICAL_AID` / `SAVED` / `GIFT` / `COMPLIMENT` / `COMFORT`: positive `dV` scaled by `compassion` / `approval`.
- Lazy `WorldAgeHours` decay toward `(V0, A0, D0)` modulated by `forgiveness` (high forgiveness cools in ~2h; low forgiveness holds a grudge for 18–36h; zero `OnTick` polling).

### 3.2 Compact `ConversationGist` (`ConvoSessionMemory.lua`, Tier-2 RAM -> Tier-3 Consolidated Save)
```lua
gist = {
    lastTone          = "neutral",  -- warm | neutral | tense | hostile | apologetic
    unresolvedOffense = nil,        -- "vile_harassment" | "profanity" | "threat" | "assault" | "betrayal" | "ripoff"
    offenseCount      = 0,
    offenseSeverity   = nil,        -- mild | moderate | severe
    offenseRef        = nil,        -- short human phrase for {gist.offense_ref}
    playerStance      = "neutral",  -- cooperative | polite | pushy | antagonistic
    lastGoodTurnTag   = nil,        -- "healed_me" | "shared_food" | "saved_in_combat" | "fair_trade" | "sincere_comfort"
    lastGoodTurnRef   = nil,        -- short human phrase for {gist.good_deed_ref}
    tension           = 0,          -- 0..100 live conversational heat
    updatedAtHours    = 0,
}
```
- **Clear-Chat Persistence:** Clearing the client chat transcript does **not** wipe `ConversationGist` or `PAD`.
- **Save-File Discipline:** Small talk never writes to `PsychopatzSocial.memoryBank`. Only significant grievances (`offenseSeverity == "moderate"|"severe"`) or major good deeds compact into `memoryBank` via `consolidationKey = "grievance:" .. offense .. ":" .. targetKey` (merging N insults into 1 memory row, `decayPerDay >= 1.0` for `SHORT` spats, `ANCHOR` only for life/kin milestones).

### 3.3 Dynamic ~35% Name / Vocative Cadence (`EpistemicReference.HydrateTurnTokens`)
- Always attaches `speaker.*`, `listener.*`, `target.*` pronouns (`he_she`, `him_her`, `his_her`, `himself_herself`, `is_are`, `was_were`).
- `{listener.vocative}`:
  - Uses deterministic turn hash: when `listener` name is known, emits the player's first name on **~35% of turns** (automatically boosted to ~70% on high-emphasis turns: `strong` anger/disgust, sincere comfort, greetings/reunions), and otherwise emits mood/register-appropriate vocative (`"friend"` / `"pal"` / `"stranger"` / bond vocative) or omits cleanly where optional.
  - Never falls back to robotic `"Survivor"` when a richer register/bond vocative applies.

---

## 4. Non-Negotiable Quality, Performance & Safety Invariants
- **EN-Only Scope:** Keep `lang = "EN"` cleanly extensible; zero Tagalog/non-EN work in this job.
- **Hard Safety Invariant:** `hate_speech => mirrorable == false` (everyday 1993 curses *hell/damn/ass/shit/fuck* are allowed for rough/pushed NPCs; hate speech/slurs remain strictly non-mirrorable and auto-cutoff).
- **Zero Breaking Schema Bumps:** Keep `PsychopatzSemanticIR v1`, `Dialogue v1`, `TopicRegistry v1`, `0` new ModStorage schemas, pure-data Lua only (`0` `.convo` files), pure ASCII (`-`), 1993 Knox Country voice.
- **Kahlua2 & SP/MP Parity:** `PC_Util.sort` / `PNC.Core.Sort` with static comparators, zero `OnTick` polling, scratch-table reuse (zero hot-path closures), `PC_RuntimeRole` & `PC_Players`, `<= 350 LOC` cohesive modules, `DT_STANDALONE` (`PNC == nil`) + `DT_EXPANDED` parity.
- **Hard Runtime Budgets:** `1,000`-NPC sparse RAM `<= 25 KB` for `PAD + Gist`, `<= 20 KB` 100-turn soak drift, `p95 < 2.0 ms/turn`, `0` unexpanded `{...}` tokens, `0` strict `convo_sandbox` audit findings, `0` Kahlua2 warnings (`pz_verify.py --kahlua --severity WARNING`).
