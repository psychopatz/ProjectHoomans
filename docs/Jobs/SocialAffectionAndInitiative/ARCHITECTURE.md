# Architecture: Social Affection, Human Cadence & Autonomous Initiative

## 1. Parent Objective
Make relational affection (`I love you`, `Miss you`, `Hug`, `Forehead Kiss`, `Kiss`, and future drop-in gestures) genuinely interactive, human, memory-backed, and scalable across **`psychopatzCore`** and **`ProjectHoomans`** (preserving **`DynamicTrading`** standalone/expanded non-regression) with **zero split systems**:
1. **Spoken & Physical Affection Works End-to-End:** Players can say `"I love you"`, `"hug"`, `"forehead kiss"`, `"let's kiss"`, or `"let's kiss and hug"` naturally to spouses, family, and friends — and see accurate, bond-aware 1st-person pills inside `TALK TO` (`/`) and full Conversation UI.
2. **One Self-Registering Declarative Registry:** Future social gestures (`cheek_kiss`, `high_five`, `pat_shoulder`, `slow_dance`, `console_grief`, etc.) register in **one** `PC_Registry`-backed table + pure-data Lua `Dialogue` pack — zero `if/elseif` sprawl across NLU, UI, Bridge, Server Authority, and AI Director.
3. **Human Realism (Memory, Cadence & Rapid-Spam Escalation):** Genuine affection strengthens bonds, writes decaying `SocialMemory` entries, feeds `PsychopatzConvoHooks` callbacks, and grants bounded survival relief. Rapid-session spamming stops stat gain and escalates realistically (`genuine -> amused -> weirded_out -> annoyed`) modulated by numeric `personality`, `ConvoAtmosphere` physical/weather strain, and natural crisis/reunion resets.
4. **Two-Way Initiative & World Life:** Upgrade existing `PNC_CoPresenceService` + `PNC_ConvoSessionService` + `PNC_Choreography_Authority` (zero new polling loops) so:
   - **NPC<->NPC** bonded pairs (especially **Mom <-> Dad** as `spouse`, parents <-> children, siblings, close friends) share spontaneous hugs/kisses/check-ins during calm camp downtime, post-combat relief, or injury comfort, with occasional witness banter from nearby relatives/squadmates.
   - **NPC->Player** invitations speak overhead and route through the existing overhead response surface + `NameplateDialoguePromptIndicator` (`promptKind`-aware icon, no longer `#@!` for warm prompts) -> press `/` (`InlineChat`) to reply with 1-tap 1st-person pills (never hijacking WASD).
   - **Cancelled / Interrupted Scenes** fire grounded, reason-aware spoken lines via `Authority.CloseListeners` (walked away, weapon drawn, zombie danger, cramped space, seated/busy).

---

## 2. Repository Ownership & Strict Dependency Order
1. **`psychopatzCore`** *(Portable Mechanisms & Pure-Data Dialogue Pools — Zero PH Policy)*:
   - `SocialInteractionRegistry.lua` (`PC_Registry`-backed declarative social interaction registry + bond/despise evaluator).
   - `SocialCadence.lua` (RAM-only 0-byte rolling rapid-session escalation + crisis/reunion reset evaluator).
   - `PsychopatzSocialNLU.lua` & `SocialActRegistry.lua`: add `EXPRESS_LOVE` and `MISS_YOU` core social acts.
   - Pure-data Lua `Dialogue` packs (`common/media/lua/shared/PsychopatzCore/Dialogue/Social/` + `Stories/` + `Text/TL/`): `social_acts_love.lua`, `social_affection.lua`, `core.social.affection_moment` story.
   - `PsychopatzConvoHooks.lua`: bounded memory callback templates for affection & crisis-comfort memories.
2. **`ProjectHoomans`** *(Gameplay Registration, Family Graph, Puppet Opera & AI Director Wiring)*:
   - Register `social.hug`, `social.kiss`, `social.kiss_forehead`, and `social.express_love` into Core `SocialInteractionRegistry` (single truth for `SocialProvider`, `ConversationBridge`, `Authority_Requests`, and `CoPresenceService`).
   - Compositional Kiss/Hug NLU + multi-clause handling (`"hug"`, `"kiss"`, `"forehead kiss"`, `"lets kiss and hug"`, `"i love you, hug me"`).
   - Canonical `ResolvePlayerTargetKey(player)` parity in `ConversationBridge` + `Authority_Requests`; `InlineChat` hide/restore handoff; auto-stand seated NPCs (`facility.living.sit`) before paired `MOVING`.
   - Inter-companion family graph seeding (`Relationships.SeedReciprocalBond`) in `StartingCompanionService` (+ idempotent repair for existing saves so Mom <-> Dad = `spouse`, Parents <-> Siblings = `mother`/`father`/`son`/`daughter`, Siblings <-> Siblings = `brother`/`sister`).
   - Upgrade `PNC_CoPresenceService` + `PNC_ConvoSessionService` (fix ambient repeat leak, add server-side autonomous `social_hug`/`social_kiss`/`social_kiss_forehead` story actions, add NPC->Player overhead `/` prompt offers + RAM-only 12h reunion detection).
   - Wire `Authority.CloseListeners["social_interaction_feedback"]` for post-act memory/bond/relief/afterglow, contextual cancel reactions, and `PNC_SocialWitnessService` witness banter.
   - Generalize `CombatResponseSurface` + `PNC_NameplateDialoguePromptIndicator` with `promptKind` (`"affection"` / `"social"` vs. `"tactical"`).
3. **`DynamicTrading`** *(Read-Only Non-Regression Verification)*:
   - Verify both `DT_STANDALONE` (`PNC == nil`) and `DT_EXPANDED` stay 100% green after Core changes.

---

## 3. Core Contracts

### 3.1 Declarative `PsychopatzCore.ConvoEngine.SocialInteractionRegistry`
Backed by `PsychopatzCore/Collections/PC_Registry` (self-registering, order-independent `:Extend()`, `PC_Util.safeBoundary` fault isolation, Debug Hub inspectable).

```lua
-- Registered once; consumed by UI pills, NLU dispatch, Client Bridge, Server Auth, and AI Director.
SocialInteractions.Register("social.hug", {
    id = "social.hug",
    action = "SOCIAL_HUG",
    category = "hug",                    -- shared rapid-session cadence bucket across variants
    choreographyEvent = "social_hug",    -- nil for purely verbal acts like social.express_love
    requiresPhysicalContact = true,      -- auto-blocked on radio via Channel.HasCapability
    despiseCutoff = -20,                 -- hard-blocked if approval <= -20, state == "enemy", bond == "enmity", or estranged
    allowedBonds = {
        lover = { minApproval = -19 },
        family = { minApproval = -19 },
        friend = { minApproval = -19 },
        none = { minApproval = 35, distressedMinApproval = 15 },
    },
    forbidBonds = { enmity = true },
    memory = {
        type = "affection_hug",
        approval = 3, respect = 1, familiarity = 2, morale = 4,
        saturationMax = 25, decayPerDay = 0.12, retentionClass = "MEDIUM",
        shareable = false,
    },
    playerRelief = { stress = -0.08, unhappiness = -6, panic = -8, cooldownHours = 3.0 },
    cadence = { windowHours = 2.0, baseTolerance = 2 },
    aiDirector = {
        allowNpcToNpc = true,
        allowNpcToPlayer = true,
        contexts = { "reunion_12h", "post_combat_relief", "comfort_injured", "grief_support", "quiet_camp" },
        pairCooldownMinutes = 10,
    },
    pools = {
        accept = "social.affection.hug.accept",
        refuse = "social.affection.refuse",
        afterglow = "social.affection.afterglow",
        cancelled = "social.affection.cancelled",
        offerToPlayer = "social.affection.hug.offer",
        witness = "social.affection.witness",
    },
    pill = {
        utteranceKey = "UI_PNC_Convo_Pill_Hug_Utterance",
        utteranceFallback = "Come here, give me a hug.",
        priority = 20,
    },
})
```

#### Bond Eligibility Matrix (Single Authority via `SocialInteractions.Evaluate(id, rel, ctx)`)
| Interaction ID | `lover` / `spouse` | `family` (Mom/Dad/Siblings) | `friend` | `none` (Stranger / Acquaintance) | Despised (`<= -20` / `enemy` / `enmity` / `estranged`) |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `social.express_love` | Romantic reply (`flirty`/`happy`) | Warm family reply (`happy`/`grateful`) | Loyal platonic reply (`happy`/`grateful`) | Awkward / guarded reply (`suspicious`) | Cold / bitter rejection (`annoyed`/`angry`) |
| `social.hug` | Allowed | Allowed | Allowed | `approval >= 35` (or `>= 15` if distressed) | Blocked -> grounded refusal |
| `social.kiss_forehead` | Allowed (preferred if hurt/scared) | Allowed (preferred if hurt/scared/tender) | Blocked (`family`/`lover` only) | Blocked | Blocked -> grounded refusal |
| `social.kiss` (`short`/`normal`/`long`) | Allowed (context-smart variant) | **Strictly Blocked** -> redirects to `social.kiss_forehead` / `social.hug` or warm family boundary line | Blocked unless romantic threshold reached (`bond.class ~= "family"`) | Blocked | Blocked -> grounded refusal |

#### Context-Smart Variant Picker (`PickBlueprint`)
- Outdoors / recent threat / combat nearby -> `social.kiss_short` (quick reassuring peck).
- Safe camp / indoors / calm high-bond spouse -> `social.kiss` or `social.kiss_long`.
- Target injured, panicked, sad, or grieving -> favors `social.hug` or `social.kiss_forehead`.

### 3.2 Human Cadence & Rapid-Session Escalation (`PsychopatzCore.ConvoEngine.SocialCadence`)
RAM-only bounded LRU ring (`MAX_PAIRS = 256`, **0 bytes persisted**, cleared on `StoreManager` unmount / `OnResetLua`), keyed by `pairKey(actorA, actorB) .. ":" .. category`:
- **Rolling Window:** `windowHours` (default `2.0` in-game hours).
- **Personality & Atmosphere Tolerance (`effectiveTolerance`):**
  - Starts at `baseTolerance` (default `2`).
  - `+1` for `spouse`/`lover` or high `sociability`/`compassion` (`>= 68`).
  - `-1` for low `sociability` (`<= 35`), `reserved` romance style, or active `ConvoAtmosphere` physical strain (`raining`, `freezing`, `injured`, `exhausted`, `panicked`).
  - Clamped to `[1, 4]`.
- **Natural Human Reset Triggers (`SocialCadence.ResetForContext(pairKey, reason)`):**
  - Post-combat survival (`inCombatUntil` within 30s), mutual medical aid/bandaging, `RepeatHistory.GetLastVisitGapHours >= 12.0` (reunion), or squadmate death grief.
- **4 Stages Returned by `SocialCadence.Evaluate(actorA, actorB, category, ctx)`:**
  1. **`genuine` (`count == 0`):** Full memory write + bounded approval/morale/familiarity gain (capped by `saturationMax`) + bounded player stress/unhappiness/panic relief + full animation/afterglow.
  2. **`amused` (`count == 1` and `<= effectiveTolerance`):** `0` stat gain (anti-farm), no duplicate memory spam, playful/teasing line (`happy`/`flirty` mild); still allows quick hug/peck for spouse/family (never long kiss).
  3. **`weirded_out` (`count == effectiveTolerance` or `+1`):** `0` stat gain, burns `ConvoAtmosphere` patience (`cost = 2`), sets `suspicious`/`afraid` mild feeling, Knox-grounded reaction (*"Hey - stop a second. You keep saying that... did you get scratched?"* / *"You're acting weird right now - everything alright?"*), declines physical contact.
  4. **`annoyed` (`count > effectiveTolerance + 1`):** `-2` approval, `-1` morale, burns patience to `low`, sets `annoyed` feeling, *"Okay, enough - give me some space."* Hard-blocks physical contact until window decays.

### 3.3 Bi-Directional Memory Integration
- **Write-In:** Genuine affection commits a decaying memory (`affection_love`, `affection_hug`, `affection_kiss`, `affection_comfort`, `affection_reunion`) via `PNC.Relationships.ApplyEventMutation` (`retentionClass = "MEDIUM"`, `decayPerDay = 0.12`, respecting `relationship.saturation[eventType]` caps).
- **Read-Out (`PsychopatzConvoHooks.lua`):** Add `affection_comfort` and `affection_reunion` templates to `MEMORY_TEMPLATES` (keeping `MAX_MEMORY_SCAN = 8`, 0 extra persisted bytes) so companions naturally recall comfort hugs or post-fight relief later, deduplicated via `RepeatHistory`.

### 3.4 Overhead Prompt -> Press `/` Reply Pipeline (Zero Split UI)
Reuses the exact existing overhead speech -> response surface -> nameplate indicator -> `InlineChat` pipeline:
1. **Server (`PNC_CoPresenceService_Ambient` -> `PNC_ConvoSessionService`):**
   - Evaluates eligible nearby bonded NPC -> Player opportunities (`reunion_12h`, `post_combat_relief`, `comfort_injured`, `grief_support`, `quiet_camp`), checking `SocialInteractionRegistry`, `SocialCadence`, despise gate, and per-NPC offer cooldown.
   - Stages NPC to face player (`SceneStaging.StageTurn`), opens a lightweight `ConvoSession` (`mode = "social_offer"`, TTL ~14s), and delivers 1 overhead line via `SpeechTransport.Deliver` carrying `offerIDs`, `promptKind = "affection"` (or `"social"`), and `responsePlan`.
2. **Client (`PNC_SemanticSpeechPresentation_Receive` -> `CombatResponseSurface` -> `PNC_NameplateDialoguePromptIndicator`):**
   - Populates the existing response surface (preserving `promptKind` on `Surface.active`).
   - `PNC_NameplateDialoguePromptIndicator` maps `promptKind` to native verified Build 42 textures:
     - `"affection"` -> `media/ui/emotes/thankyou.png` (fallback `media/ui/emotes/comehere.png` -> `insult.png`)
     - `"social"` -> `media/ui/emotes/wavehello.png` (fallback `insult.png`)
     - `"tactical"` / default -> `media/ui/emotes/insult.png`
3. **Player Presses `/` (`PNC_InlineChat`) OR Types Directly:**
   - Surfaces 1st-person 1993 Knox Country quick-reply pills (obeying `ConversationUIAuditAndPolish` perspective rules - **zero** 3rd-person meta labels like `"Give a hug"` or `"Say 'I love you'"`):
     - `"Come here, give me a hug."`
     - `"Come here..."` / `"[Kiss] Come here."` *(spouse/lover only)*
     - `"I love you too."`
     - `"Rain check - not right now."`
   - Clicking Hug/Kiss cleanly hides `PNC_InlineChat` (and full `ConversationView` if open), plays Puppet Opera 2-actor scene, and restores on completion.
   - Walking away (`> 7` tiles) or TTL expiry cleanly closes the offer with one soft line (*"Alright - later then."*) and stamps a long cooldown.

### 3.5 Server-Side `Authority.CloseListeners` Feedback & Witness Banter
Register **one** listener `PNC.Choreography.Authority.CloseListeners["social_interaction_feedback"]` handling both Player<->NPC and NPC<->NPC social scenes:
- **On `COMPLETED`:**
  1. Look up the interaction definition in `SocialInteractionRegistry`.
  2. Check `SocialCadence.Evaluate` -> if `genuine`, commit `SocialMemory` + bond/morale deltas + bounded player stress/unhappiness/panic relief; record cadence tick.
  3. Trigger positive `PsychopatzCore.Feeling` (`flirty` for kiss, `happy`/`grateful` for hug/forehead kiss) and deliver a brief `social.affection.afterglow` line via `SpeechTransport`.
  4. Notify `PNC_SocialWitnessService` -> nearby non-hostile witnesses (e.g., siblings seeing Mom & Dad kiss, or squadmates seeing you hug your spouse) have a bounded chance (~25%, long pair/witness cooldown) to emit a single `social.affection.witness` 1-liner.
- **On `ABORTED`:**
  1. Normalize abort reason into 5 canonical buckets:
     - `voluntary_cancel` (`player_voluntary_cancel`, `user_stop`)
     - `weapon_drawn` (`player_attacking`, `player_aiming`)
     - `danger_combat` (`npc_in_combat`, `player_in_combat`, `danger_*`, `hit_reaction`, `threat`)
     - `cramped_blocked` (`blocked_space`, `player_anchor_square_unavailable`, `out_of_range`, `phase_timeout*`, `movement_failed`)
     - `distracted_busy` (`player_entered_vehicle`, `npc_seated`, `npc_sleeping`, `session_replaced`, `watchguard_*`)
  2. Deliver a context-appropriate `social.affection.cancelled` line via `SpeechTransport` (zero relationship penalty on danger/blocked; mild temporary `sad`/`annoyed` shift only if player abruptly bailed on a vulnerable comfort hug).

### 3.6 Family Graph Backfill & Ambient Repeat Fix
- **Inter-Companion Family Graph (`PNC_StartingCompanionService_Ensure.lua`):**
  - After companions exist (and idempotently on existing saves via a clean bump/reconcile check), call `PNC.Relationships.SeedReciprocalBond`:
    - `mother` <-> `father` -> `spouse` (`class = "lover"`, `kind = "spouse"`, approval `90`, respect `80`, familiarity `100`).
    - `mother`/`father` <-> `brother`/`sister` -> `mother`/`father` <-> `son`/`daughter` (shared `familyId`).
    - `brother` <-> `sister` -> `brother`/`sister` (shared `familyId`).
    - Player `lover`/`spouse` <-> player parents/siblings -> `friend` (approval `65`, familiarity `75`).
- **Ambient Repeat Fix (`PNC_CoPresenceService_Ambient.lua` & `PNC_ConvoSessionService.lua`):**
  - Record NPC-to-NPC session topics in `SessionMemory` even when no player is in `participants`, and stamp `StoryCooldownUntil` inside `resolveSubmitter` fallback paths so `"convo.camp_rest_break"` (`"Been on our feet for hours..."`) never loops back-to-back.

---

## 4. Non-Negotiable Quality & Safety Invariants
- **Pure-Data Lua `Dialogue` Only (`0` `.convo` files):** Pure ASCII (`-`, never em/en-dash), 1993 Knox Country voice, closed-end story leaves, EN + TL overlay parity, passing `DialogueQualityAudit >= 80` and `convo_sandbox.py --audit-all --audit-ui --audit-affordances --strict`.
- **1st-Person Perspective Compliance:** All spoken player pills/buttons strictly use 1st-person spoken utterances (zero 3rd-person meta labels).
- **Canonical Tokens Only:** `speaker.*`, `listener.*`, `target.*`, `{slot.*}`, `{scene.location}` (never legacy pronoun/prefix tokens).
- **Kahlua2 & SP/MP Parity:** `PC_Util.sort` / `PNC.Core.Sort` with static comparators (zero bare `table.sort`), zero hot-path allocations/closures, `PC_RuntimeRole` & `PC_Players`, `PC_Transport`, `WorldAgeHours` clocks, zero `pcall` for normal control flow, `<= 350 LOC` modular files.
- **No Unrelated Edits:** Preserve all pre-existing dirty/untracked files across `psychopatzCore`, `ProjectHoomans`, and `DynamicTrading`.
