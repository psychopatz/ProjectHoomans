# Architecture: Living NPC Affect, Conversation Gist, Pronouns & Personality Voice (`E1`–`E7`)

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

---

## 5. Single-Pipeline Unification, Emergent Outcome Selection & Kin/Bond Nuance (`E5`–`E7`)

Phases `E5`–`E7` close every remaining cross-repo split system and variable scale mismatch discovered after `E4`, unify trait-to-personality math, unlock emergent personality/PAD-weighted outcome selection, add kin/member-type nuance, and expand EN survival coverage with 6 new 1993 Knox Country knowledge packs — strictly inside existing Core owners (`0` new split systems, `0` new ModStorage schemas, EN-only).

### 5.1 Unified Upstream Trait -> Numeric Personality Pipeline (`E5`)
- **Single Trait Authority (`PsychopatzCore.ActorTraits`):**
  - `PNC_NPCTraitRegistry.lua` eagerly `require`s `PsychopatzCore/Actors/PsychopatzActorTraits` and forwards both `RegisterGenerationGroup` and `Register` cleanly (mirroring `DTCommon_TradeTraits.lua`).
  - Add zero-allocation **`ActorTraits.PeekDefinition(id)`** (read-only internal lookup, `0` recursive clones on hot paths), **`ActorTraits.Fingerprint(traitIDs)`**, and bounded LRU caching (`MAX = 128`) inside **`ActorTraits.AggregateModifiers(traitIDs, channel)`** keyed by `Revision .. ":" .. channel .. ":" .. fingerprint`.
  - Auto-normalize `effects.personality` on registration: fractional `|delta| <= 1.0` scales cleanly by `x100` into `0..100` integer deltas (e.g., `+0.12 -> +12`, `greedy -> +35..40 materialism`), alias `greed -> materialism` and `caution -> -bravery`, and hoist top-level `def.speechStyle` into `def.effects.speechStyle`.
- **Single Numeric Personality Authority (`PsychopatzActorPersonality` — 7 Axes `0..100`, `0` Save Bytes):**
  - Scale-safe reader normalizing legacy `0..1` PH profiles (`PNC_SocialProfileGenerator`) and `0..100` Core profiles identically.
  - Include `traitFingerprint` in `ActorPersonality.Resolve`'s `cacheKey` (zero stale cache on live or Sandbox trait edits).
  - Fold aggregated `effects.speechStyle` (`warmth`, `verbosity`, `hostility`, `openness`, `directness`) into `ActorPersonality.DeriveVoice`.
  - Retire duplicate trait delta tables & hardcoded ID sets (`DispositionProjection.lua` 33-row `FALLBACK_TRAIT_DELTAS`, `PsychopatzDisclosureTraits.lua` hardcoded `FORTHCOMING_IDS`/`GUARDED_IDS`, `PNC_SemanticBeats_StrangerEncounters_Scoring.lua` hardcoded `hasTrait("withdrawn"/"friendly"/"frayed_nerves")` -> read from `ActorPersonality` + `ActorTraits.AggregateModifiers`; add `0..100 -> 0..1` & `materialism`/`greed` adapter in `PsychopatzSocialRetention.ApplyPersonalityModulation` and `PsychopatzSocialProjections_Features.lua`).
  - Keep base 7-axis personality stable during normal conversation (temporary shifts live strictly in `PAD`; long-term shifts reserved only for rare `ANCHOR` life milestones).
  - Expose deterministic soft-tendency helper **`ActorPersonality.ScoreTendency(axes, axis, opts)`** so high axis scores strongly bias outcomes without making NPCs mechanical vending machines.

### 5.2 Single Coherent State Projector (`PsychopatzFeeling.ProjectCoherentState`, `E5`)
- One canonical Core function deriving `{ feeling, feelingFamily, feelingIntensity, legacyMood, stance, route, isCutoff, canSmallTalk }` from `(pad, gist, rel, bond, actor)`.
- **Hard Coherence Invariants (Enforced by `--stress-shortcuts`, `--stress-bot`, and `--eval-emotion`):**
  1. Whenever `gist.unresolvedOffense ~= nil`, `PAD.v <= -20`, `isCutoff == true`, or `route == "hostile_inline"`, **`stance` MUST be `"negative"`** (never `"neutral"`).
  2. `legacyMood` is strictly a pure projection of `feeling` + `feelingIntensity` (`angry`/`disgust` `strong` -> `"fed_up"`, `annoyed`/`suspicious`/`angry` mild-moderate -> `"annoyed"`, `happy`/`grateful` -> `"cheerful"`, `tired` -> `"tired"`, else `"calm"`).
  3. `Dialogue.ResolveStance`, `BeatComposer.ResolveStance`, `PsychopatzSocialBonds_DialogueContext`, and `sandbox_worker.lua:computeStance` ALL delegate to this single Core projector.

### 5.3 Utility-Weighted Emergent Outcome Selector (`DialogueFlow.ResolveUtilityOutcome`, `E5`–`E6`)
- Extend existing `PsychopatzCore/ConvoEngine/DialogueFlow.lua` with **`DialogueFlow.ResolveUtilityOutcome(outcomes, ctx, seed)`** (`<= 120` LOC):
  - Scores eligible outcomes via `BaseWeight + sum(Axis_0_100 * w) + PAD(V, A, D) + Standing/Bond + VoiceProfileRegistry.GetChoiceBias(role, strategy) + Gist + LiveUrgency(injured/hungry/busy/patience)` and performs deterministic seeded weighted selection.
  - Hard safety invariants remain strictly non-probabilistic (`kin_harm` always unforgivable, `hate_speech` always cuts off, `IsTradeLockedOut` always blocks trade).
  - **Wired in `E5`:** Conflict & Repair outcomes (`APOLOGIZE` forgiveness curve, `THREATEN` compliance vs. defiance, `DEESCALATE` cooling) + listener-side pragmatic appraisal in `DialogueStateReranker` (playful friend vs. tense suspicious guard on borderline teasing).
  - **Wired in `E6`:** `RECRUIT`, `HAGGLE`, `TACTICAL_ASSESS`, `SHARE`/`FAVOR`, and `DISCLOSURE` outcomes.

### 5.4 Closed Conflict-Repair Loop, `semanticFrame` Passthrough & Fallback Re-Voicing (`E5`)
- **Closed 5-Act Loop:** `WHY_MAD` / `WHAT_DID_I_DO`, `HOW_TO_FIX`, `APOLOGIZE` (continuous forgiveness/bond curve + anti-apology-spam `lastApologyTurn` guard), `PEACE_OFFERING` (`GIFT_SELECTION_REQUIRED` in-person / radio deflection), and `DEESCALATE` (`"Alright, I'll back off"` -> `dA = -25`, `tension - 15`, stamps `gaveSpace = true`, in-character dismissal, closes chat cleanly).
- **100% Shortcut Parity (`--stress-shortcuts`):** Clicked `TopicRegistry` chips pass structured `semanticFrame = { intent, speechAct, action, topic }` alongside raw utterance (AND raw utterance parses cleanly if typed manually). All offense `.label` strings in `PsychopatzSocialApology_Offenses.lua` are strictly 1st-person (`0` `"them"`/`"him"`/`"her"` leaks).
- **Universal Aversive/Vulnerable Fallback Re-Voicing (`MicroPlanner.lua`):** Re-voices flat neutral fallbacks (`"Understood."`, `"Okay."`, `"Hard to say right now."`, `"I'll see what I can do."`) via `SurfaceLexicon` whenever `feelingFamily == "aversive"` or `"vulnerable"`.

### 5.5 Organic Kin, Bond & Member-Type Nuance, Emergent Outcomes & Hot-Path Infrastructure (`E6`)
- **Surgical Polish (`E6-0`):**
  - Check familiarity/disclosure gate (`DisclosureTraits.EffectiveFamiliarity`) BEFORE emitting repeat-ask lines on surname/faction in `LocalResponse_Questions_Observations.lua` (fresh first-time answer on first ask; `"Already told you"` strictly on real repeat asks).
  - Distinguish gate-blocked nickname refusals from no-nickname replies (*"No nickname - just Angelita."*, *"Never really picked one up."*).
  - Route `AboutYouHub` through `PsychopatzFeeling.ProjectCoherentState` (zero `stance=positive` flicker at `approval=0`), auto-size the Sandbox GUI `LIVE LANDING & CHOICES` wrapped pill container, and add a compact **`Bond`** dropdown (`none`, `mother`, `father`, `spouse`, `lover`, `sibling`, `friend`, `estranged`, `member`) to the Quick panel.
  - Guard `out == "apology_spam"` inside `PsychopatzFeeling_Stimuli.lua` so spamming `"sorry"` stays `annoyed (moderate)` (never flipping `mood=calm`).
  - Tighten `HOW_TO_FIX` so `"how do i make money"` never triggers `QUESTION:GRIEVANCE_REMEDY` (`--stress-ood <= 0.8%`), and ensure `EpistemicReference.HydrateTurnTokens` never leaks a stranger's username as `{listener.vocative}` when `knowsName == false`.
- **Hot-Path Performance & CI Infrastructure (`E6`):**
  - Add one shared O(1) **`PsychopatzCore/Collections/PC_RingCache.lua`** (`<= 120 LOC`) replacing repeated `table.remove(..., 1)` shifts across hot caches (`Dialogue`, `Dialogue_Select`, `ConvoSessionMemory`, `TurnPipeline_Social`, `ConversationFloor`, `AmbientBanter`), memoize hot-path `pcall(require, ...)` module lookups into file-local upvalues (with negative-caching `false`), and cache `capabilitiesSig` once per session in `PsychopatzSemanticParser_Cache.lua`.
  - Add **`convo_sandbox.py --ci-full`** reusing a single persistent `sandbox_worker.lua` process with `RESET` between suites (~15-20s full cross-repo verification) and pinning a live `bootRAM <= 1.60 MB` assertion inside `--stress-soak`.
- **Zero-Byte Directional Kin & Role Tokens (`EpistemicReference.HydrateTurnTokens`, `PsychopatzSocialBonds_DialogueContext`, `VoiceProfileRegistry`):**
  - **`{speaker.kin_role}`** (via `SocialBonds.ResolveReciprocal` + speaker gender, strictly speaker-relative so a mother speaking to her son resolves `"mother"` while `{listener.vocative}` resolves `"Patz"`/`"son"`, never `"Mom"`): `"mother"`, `"father"`, `"wife"`, `"husband"`, `"partner"`, `"sister"`, `"brother"`, `"grandmother"`, `"grandfather"`, `"son"`, `"daughter"`.
  - **`{bond.shared_history}`** (from `gist`/`memoryBank`/`worldDay`): `"everything we've been through"`, `"everything I've done to keep you alive"`, `"watching your back since day one"`, `"stitching you back together"`.
  - **`{speaker.role_leverage}`** (from `VoiceProfileRegistry`): `"the one stitching you up"`, `"the one standing watch while you sleep"`, `"the one keeping this camp fed"`, `"the one keeping your pack stocked"`, `"the one keeping this camp together"`.
- **Bond-Modulated `PAD` Curves, Repair Chips & Group Bystander Dynamics:**
  - Bond-specific `PAD` curves & cutoff thresholds (Parent->Child hurt & authority without Strike-1 shotgun cutoff; Child->Parent disbelief; Spouse/Lover deep sting; Sibling/Friend sharp pushback + faster cooling; Estranged/Ex bitter confirmation; Companion/Role team morale; Trader caravan blacklist; Stranger rapid cutoff).
  - Bond-personalized 1st-person repair chips (*"I'm sorry, Mom - I shouldn't have talked to you like that."*) and `ConversationFloor` 1-hop kin/squad bystander defense (*"Hey! Don't talk to Mom like that!"*) + tactical/rumor disagreement chimes when two nearby NPCs hold opposite `bravery`/`aggression`.
- **Emergent Gameplay Outcomes (`DialogueFlow.ResolveUtilityOutcome`):**
  - Wire `RECRUIT` (`JOIN_NOW`, `ASK_FOR_SUPPLIES_OR_FAVOR`, `HESITATE_NEED_TRUST`, `FLAT_REFUSE`), `HAGGLE` (`ACCEPT_DISCOUNT`, `COUNTER_OFFER`, `HOLD_FIRM`, `GET_ANNOYED`), `TACTICAL_ASSESS` (`PUSH_ATTACK`, `HOLD_CHOKE`, `FALL_BACK`, `PANIC_BOLT`), `SHARE`/`FAVOR` (`SHARE_FREELY`, `ASK_FOR_SWAP` greedy barter pivot, `HESITATE_LOW_STOCK`, `REFUSE_SELFISH`), and `DISCLOSURE` (`TELL_TRUTH`, `PARTIAL_HINT`, `EVADE_DEFLECT`) — incorporating live urgency (`injured`/`hungry`/`busy`/`patience`).

### 5.6 Unified TV/Radio Broadcast NLP Digest, Zero-Split Cleanup, Living Primitives & 6 EN Knowledge Packs (`E7A` -> `E7B`)
- **Phase `E7A` — Unified Broadcast/Event NLP Digest, Remnant Closure, Kahlua2 Perf & Living Primitives:**
  - **Single `OnDeviceText` & Flyweight Broadcast Pipeline (`PsychopatzCore/WorldKnowledge/PsychopatzBroadcastDigest.lua`):**
    - Sole authoritative `OnDeviceText` listener & `WorldKnowledge` broadcast publisher in Core (`PC_EngineSignals` -> `WorldEventAdapter` -> `BroadcastDigest`), retiring the duplicate `Events.OnDeviceText.Add` in `PNC_SemanticBeats_WorldObjects.lua` and duplicate `wkg.Publish` in `PNC_SemanticBeats_Television.lua` (PH media XP + 3D beats subscribe cleanly to Core's broadcast callback).
    - Promote channel/show/theme classification and the 3 vanilla hidden Build 42 radio story arcs (M1A1 numbers station, Civilian Radio cannibals, NNR pastor) into Core with pluggable `BroadcastDigest.RegisterClassifier(...)` and `WorldKnowledge.RegisterEventProfile(...)` (plus automatic graceful fallback for unknown future vanilla/modded TV/radio/weather events via `AffectiveFallbackScorer.ScoreBroadcast`).
    - Zero-allocation fast-path: reject static/empty lines before markup strip, reuse module-level scratch token array, buffer 3-6 non-static lines per channel (`MAX_CHANNELS = 16` via `PC_RingCache`, `0` save bytes, `0` `OnTick`), strip `<bzzt>`/`<fzzt>`/`[img=...]`, extract `{ channel, show, theme, place, claim, excerpt <= 72 chars, valence, emotion }` via existing Core Lexicons + impersonal `AffectiveFallbackScorer.ScoreBroadcast`.
    - Publish **1 flyweight shared Fact** into `PsychopatzCore.WorldKnowledge` (`MAX_BROADCAST_FACTS = 24`, `ttlHours = 24..48`, O(1) `lastBroadcastFactID` pointer, recency curve `< 2h` fresh shock vs. `2h-24h` settled news); individual NPCs store only a 1-string `factID` reference in `ActorWorldKnowledge`.
    - Push personality-scaled `PAD` impulses onto nearby listening NPCs (`PNC.SpatialIndex.QueryNPCs` with caller-owned `outBuffer`), wire `ConvoFactsRegistry` (`core.world_events_intel`) directly to live `WorldKnowledge` / `ActorWorldKnowledge` (`Ledger.Peek`) with epistemic honesty, support player-told event propagation (`provenance = "told"` weighted by trust/respect), upgrade `PsychopatzAmbientBanter.lua` to `Dialogue` + `WorldKnowledge` + provenance (`witnessed`/`radio`/`rumor`) + `DialogueFlow.ResolveUtilityOutcome` belief/skepticism appraisal, and add `--broadcast <channel> <line>` testing in `convo_sandbox.py`.
  - **Zero-Split Unification, Save-Unmount Reset & Kahlua2 Perf Sweep:**
    - Register one unified `StoreManager.registerUnmountCallback("core.convo_runtime_reset", ...)` clearing `Feeling` (`_padStore`), `ConvoSessionMemory.ResetAll()`, `ConversationFloor`, `AmbientBanter.ResetCooldowns()`, `ActorPersonality.ClearCache()`, and `BroadcastDigest` on save switch (preventing Save A -> Save B RAM bleed).
    - Register PH's 18 `GossipTemplates/**` into `PsychopatzCore.Gossip` and make `PNC_ConversationMemory_Gossip.lua` a thin Core delegate; delete `ActorDialogueProfile.lua`'s duplicate 27-row `KINSHIP_TERMS` table; add `TurnPipeline.RegisterSpokenActionBridge` removing hardcoded `PNC.*`/`DTCommon.*` globals from `TurnPipeline.lua`; push `PAD`/`Gist` on `DialogueStories_Runtime.lua` relationship effects; move `ConversationSwitchAndFarewell.lua:380` off raw `Events.OnTick.Add` onto `PsychopatzCore.TickBus` / UI lifecycle; delegate `Dialogue_Match.lua:260-268` fallback `ctx.mood` cascade to `ProjectCoherentState`.
    - Fix `PC_RingCache.NewMap:Delete()` slot-tracking guard (`self.slot[key]`), migrate remaining hot `table.remove(..., 1)` caches (`ActorPersonality._cacheOrder`, `ActorTraits._aggOrder`, `WorldKnowledge.Trace`, `Gossip._recent`, `ScopedWorldEvents._history`, `VanillaEventObserver`, `DTCommon_WorldKnowledge.Trace`, `PNC_ConversationDirector` `lruPut`) onto `PC_RingCache`, memoize top 5 hot-path `pcall(require, ...)` files (`MicroPlanner`, `SocialDefaultRouter`, `TopicRegistry_Dispatch`, `SocialConsequences`, `TopicRegistry_Shortcuts`), and add zero-copy `Ledger.Peek` / `PackRegistry.Peek*`.
  - **Activate Core Living Narrative Primitives:**
    - Migrate static `PsychopatzConvoHooks.lua` callbacks into personality-voiced `Dialogue` pools (`social.hook.*`) retired via `RepeatHistory` after acknowledgment.
    - Upgrade `MixedInitiative.lua` from 4 static lines to world-, need-, and broadcast-aware NPC follow-ups (player wounds/rain, NPC low ammo/food, just-aired TV/radio alerts).
    - Wire `PsychopatzSocialPromises.lua` live for quirk/need micro-favors (`48h` TTL, max 1 per pair) and cross-NPC alias contradiction detection (`lie_caught` grievance across `<= 4` direct peers).
- **Phase `E7B` — Modular Auto-Sharded Intent Compiler & 6 New Curated 1993 Knox Country EN Knowledge Packs:**
  - Upgrade `compile_intent_dataset.py` with `--all --check` discovery + `<= 600`-entry auto-sharding (`*_Part1.lua`, `*_Part2.lua` + thin loader), keeping each new pack isolated in `tools/nlp_datasets/en/packs/<pack_name>.json`.
  - Author & compile 6 pure-data EN packs in 2 gated batches of 3 (verifying `--stress-ood < 1.5%`, `0` dangerous, `--stress-fuzz >= 94%`, `bootRAM <= 1.60 MB` after each batch):
    1. `conflict_and_deescalation_en` (`psychopatzCore`)
    2. `knox_1993_lore_en` (`psychopatzCore`)
    3. `social_banter_and_bonds_en` (`psychopatzCore`, incl. context-aware `DISCOURSE_BACKCHANNEL` & typed `"Tell me about yourself."`)
    4. `base_and_chores_en` (`ProjectHoomans`)
    5. `negotiation_and_settlements_en` (`DynamicTrading`)
    6. `spatial_and_navigation_en` (`psychopatzCore` + `ProjectHoomans`)
- **Explicitly Deferred Optional Follow-Up (`E8`, Outside `E7A`/`E7B` Scope):** Collapsing `PNC_ConversationDirector` into Core `ConversationDirector`, retiring `SpeechStyleContext` / `TokenFormatter`, merging `CombatTargetCallouts_AllyReplies` into `DialogueBeats`, decomposing `DTCommon_TraderConvo{Choices,StockQA,Topics,Policy}`, and purging legacy `Conversation/` + `DIRECTOR_INDEX` trees.
