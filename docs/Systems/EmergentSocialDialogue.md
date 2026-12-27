# Emergent Social Dialogue & Actor-Agnostic Choices

## Purpose

Project Hoomans' dialogue system is designed to breed **organic friendships, rivalries, and social conflicts** from everyday conversations—such as world gossip, broadcasts, camp breaks, and tactical disagreements—without hardcoding linear questlines.

The architecture unifies three proven emergent-narrative patterns directly onto Project Hoomans' existing social and relationship foundations:

1. **Actor-Agnostic Shared Choices (Versu model):** Every `choice` block in a `.convo` `story` or `blueprint` is shared by both **players** (rendered as interactive dialogue choices) and **autonomous NPCs** (scored and selected by `OfferRealizer.PickAutonomous`). Zero duplicate authoring is required for Player↔NPC vs NPC↔NPC dialogue.
2. **Weighted Personality Selection (Crusader Kings 3 `ai_chance` model):** Players read the room and carefully pick choices to earn `approval`, `respect`, and `familiarity`. Autonomous NPCs score the exact same choices using their 7 numeric `SocialProfiles` axes (`compassion`, `sociability`, `forgiveness`, `bravery`, `materialism`, `aggression`, `loyalty`), categorical styles, mood, and existing relationship toward the speaker, then roll deterministically (seeded weighted pick) so choices feel authentic and varied.
3. **Asymmetric Personality Reactions & Conflict Loops (RimWorld model):** Each `reply [when]:` block inside a `choice` owns its own spoken lines, bounded `approval` / `respect` / `familiarity` / `morale` / action `do` effects, and optional nested follow-up `choice` blocks (bonding vs de-escalation vs escalation). The **same line** can delight one personality, earn cold respect from another, or spark an argument with a stressed/aggressive survivor.

---

## Integration With Existing Authorities

This system **does not** create a parallel relationship or trait store. It feeds directly into Project Hoomans' existing systems:

| Authority | Document | Role |
|---|---|---|
| Directed Personal Relationships | [Relationships.md](Relationships.md) | Owns persistent `approval` (`-100..100`), `respect` (`-100..100`), `familiarity` (`0..100`), `morale` (`-100..100`), decaying memories, cooldown/saturation bounds, and `friend` / `rival` / `enemy` hysteresis. |
| Social Profiles & Personality | [SocialProfiles.md](SocialProfiles.md) | Owns `record.social.personality` (`socialStyle` + 7 `[0..1]` numeric axes: `compassion`, `sociability`, `forgiveness`, `bravery`, `materialism`, `aggression`, `loyalty`). |
| NPC Trait Registry | [NPCTraits.md](NPCTraits.md) | Composes dynamic and authored NPC traits into personality axes and category biases. |
| Unified Primitive Feeling & Lua Dialogue | Core `Docs/Jobs/UnifiedPrimitiveFeeling/ARCHITECTURE.md` & `ConvoEngine/DIALOGUE_GUIDE.md` | Owns the 12 canonical feelings (`positive`: `happy|grateful|flirty|proud`; `vulnerable`: `sad|afraid|guilty`; `aversive`: `annoyed|angry|disgust|suspicious`; `baseline`: `calm`), 3-slot compositional speech (`feeling.opener` + domain body + branching tail), `SocialActRegistry`, and unified self-registering Lua `Dialogue` / `DialogueStories` / `DialogueCircle` packs (superseding legacy `.convo` files). |

### Unified Core Feeling Primitive (Anti-Split Rule)

Project Hoomans does **not** maintain a separate demeanor enum alongside `PsychopatzCore`:
- Transient emotional states (such as world-event `temporaryDemeanor`, moodle/injury stress, and player/NPC social acts) feed `PsychopatzCore.Feeling` stimuli/context (0 bytes persisted, lazy `WorldAgeHours` decay).
- All social acts (`INSULT`, `THREATEN`, `APOLOGIZE`, `COMPLIMENT`, `THANK`, `GIFT`, `FLIRT`, `COMFORT`, `JOKE`, `BRAG`, `MOCK`, `CONFESS`, etc.) route through `PsychopatzSocialNLU` + `SocialActRegistry`, with PH conduct/morale/faction effects attached via `SocialActRegistry.RegisterConsequenceHook`.
- Dialogue pools, `DialogueStories`, and `DialogueCircle` scenes author against canonical `feeling` / `feelingFamily` / `feelingIntensity` predicates using the automatic fallback ladder (`feeling+voiceRegister -> feeling -> feelingFamily -> stance -> fallback`).

### Why `approval` vs `respect` Breeds Real Drama

Because `Relationships.md` separates **liking (`approval`)** from **regard (`respect`)**:
- **Organic Friendships (`friend`: `approval >= 35` & `respect >= 15`)** grow when compatible personalities agree, share memories, or watch each other's backs.
- **Organic Rivalries (`rival`: `approval <= -25` & `respect >= 25`)** emerge naturally when blunt/tactical and warm/compassionate survivors clash over values (`approval -`) while still acknowledging each other's grit (`respect +`).
- **Organic Enemies (`enemy`: `approval <= -60` & `respect < 10`)** develop when repeated friction escalates unchecked (`double_down` / insults while stressed), eventually feeding faction grievances where authorized.

---

## Actor-Agnostic Choice Scoring (`OfferRealizer.PickAutonomous`)

When an NPC chooses from a story node's `branchOffers` (or blueprint offers):

1. **Eligibility Filter:** Any choice with a `when` predicate (e.g. `[actor.style=tactical]`, `[actor.role=trader]`, `[actor.social_style=protective|friendly]`) is filtered against the choosing NPC's live context.
2. **Base Utility + `ai_bias` Scoring (`OfferRealizer.ScoreOffer`):**
   - Base score uses `utility` (`compassion`, `openness`, `caution`, `assertive`, `deception`, `materialism`, `loyalty`, `forgiveness`).
   - `ai_bias` tags (e.g., `ai_bias=aggression+|bravery+|compassion-|stressed+|rival+`) add signed modifiers for:
     - All 7 personality axes (`compassion`, `sociability`, `forgiveness`, `bravery`, `materialism`, `aggression`, `loyalty`) with `+` or `-`.
     - Live mood (`stressed`, `tired`, `cheerful`, `unhappy`, `in_pain`).
     - Existing relationship toward the speaker (`friend`, `rival`, plus general `relationshipApproval` nudge).
     - Role/style markers (`tactical`, `trader`, `protective`, `guarded`, `warm`).
3. **Selection Mode:**
   - **Seeded Weighted Roll (CK3-style, default when `opts.seed` is supplied):** Cube-sharpens choice scores (`score^3`) and selects deterministically from the seed so NPCs strongly favor personality-aligned choices with natural variance.
   - **Strict Top Pick:** Pass `opts.deterministic = true` (or omit `seed`) to always pick the highest-scoring choice.

---

## Asymmetric Reactions & Nested Conflict/Bonding Branches

Inside a `.convo` `story`, each `reply [when]:` block defines a distinct reaction branch evaluated against the **listening** actor's context via `ConvoDSL.ResolveReaction(storyID, nodeID, listenerContext, opts)`:

```convo
choice negative (intent=DISAGREE, subject=MEDIA_GOSSIP, utility=assertive, ai_bias=aggression+|bravery+|compassion-|stressed+|rival+):
  label: "Push back — waste of power and risky"
  say: "Feels like a waste of power watching old tapes while the world burns."

  reply [actor.style=tactical|cold]:
    "Finally someone thinking straight. Power's too precious for reruns."
    do relationship.respect +3
    do relationship.approval +1
    do guard_perimeter
    end

  reply [actor.style=aggressive|hostile, mood.stressed]:
    "Nobody asked for a lecture, {term.address}. Mind your own watch."
    do relationship.approval -4
    do relationship.respect -1
    do morale -2

    choice deescalate (intent=APOLOGIZE, subject=SOCIAL, utility=forgiveness, ai_bias=forgiveness+|compassion+):
      label: "Back off — keep the peace"
      say: "Alright, fair enough. Didn't mean to jump down your throat."
      reply [default]:
        "Yeah. Well—just let me breathe for five minutes."
        do relationship.approval +2
        do relationship.respect +1
        end

    choice double_down (intent=INSULT, subject=CONFLICT, utility=assertive, ai_bias=aggression+|bravery+|forgiveness-|rival+):
      label: "Stand your ground"
      say: "If a loud tape gets us overrun, it is my business."
      reply [default]:
        "Unbelievable. Stay out of my way, {term.address}."
        do relationship.approval -5
        do relationship.respect +1
        do morale -3
        end
```

### Runtime Flow (Identical for Player↔NPC and NPC↔NPC)

1. **Opening:** Speaker A delivers a personality-colored opening line from the story's `start` node.
2. **Choice:**
   - If Responder B is a **Player**, the UI displays eligible `branchOffers` from `start`.
   - If Responder B is an **NPC**, `OfferRealizer.PickAutonomous` scores and selects from the exact same `branchOffers`.
3. **Reaction:** `ConvoDSL.ResolveReaction(storyID, targetNodeID, speakerAContext)` resolves Speaker A's personality-matched reply, bounded `do` effects (`memoryBound = true` for relationship/morale mutations so server authority applies decaying memories + cooldowns/saturation), and any reaction-specific `followUpOffers`.
4. **Follow-up (Optional):** If the reaction opened a bonding or conflict sub-branch (e.g., `deescalate` vs `double_down`), Responder B chooses again—continuing organically until a terminal reaction ends the scene or recommends a follow-up story.

---

## Reference Stories

The initial proof-of-concept stories implementing this full loop live in `Contents/mods/ProjectHoomans/common/media/translation/EN/ConvoBlocks/branches/`:
- `story_gossip_media.convo` — TV, skill shows, home VHS, and music broadcasts.
- `story_gossip_radio.convo` — AEBS alerts, military/pastor/cannibal/looter radio (including Trader & Tactical branches).
- `story_gossip_world.convo` — Choppers, alarms, nearby gunfire, and rumors (including Protective watch & conflict escalation branches).

---

## Reactive Beats & Actor-Agnostic State-Remediation Watchers

In addition to interactive `story` graphs, Project Hoomans runs a consolidated, actor-agnostic **State-Mutation & Remediation Watcher** (`server/PNC/Semantics/Beats/PNC_SemanticBeats_StateWatcher.lua` + `PNC_SemanticBeats_DefaultWatchers.lua`) so NPCs react both when a problem starts **and** when it is resolved—equally for **player-led groups** and **autonomous AI-controlled NPC squads**.

### Lifecycle (`inactive → active → armed → remediated`)

1. **Zero per-tick polling:** `Beats.CheckStateWatchers(now)` runs on the existing `CheckEnvironment` cadence (~10s) and reuses TTL-cached `BeatContext.GetWorldWeather`, `BeatContext.GetGroupExposure`, and `BeatContext.ResolveActorStats`.
2. **Actor-agnostic scopes:**
   - `scope = "world"`: global world conditions (e.g. `exposure.weather_cleared`).
   - `scope = "group"`: evaluated per nearby calm group (`Beats.FindCalmGroupsNearPlayer`), covering both player-led squads (using live Build 42 `Moodles`/`CharacterStat`/`isOutside`) and AI-controlled squads (using member squares via `BeatContext.IsActorIndoors`, `conditionStats`, and live weather).
   - `scope = "actor"`: evaluated per live NPC member (e.g. `actor.wound_healed`, `actor.fed_hydrated`, `actor.rested`, `actor.panic_calmed`).
3. **Anti-flicker hysteresis (`minActiveMs`) & TTL (`remediateWindowMs`):**
   - A condition must stay active for at least `minActiveMs` (or emit an onset beat) before arming remediation, preventing doorway-flicker false positives.
   - When the condition clears within `remediateWindowMs`, the watcher emits the configured ConvoDSL relief beat and records a `StoryMoment` via `ConversationDirector.RecordStoryMoment` so later `group_banter` can organically reference it.
4. **Event-driven Thunder & Weather:**
   - `PNC_SemanticBeats_WeatherAndExposure.lua` hooks `Events.OnThunderEvent(x, y, doStrike, doLightning, doRumble)` with zero polling for startled thunderclap and distant rumble reactions, plus data-driven transitions across `blizzard`, `tropical_storm`, `thunderstorm`, `storm`, `rain`, `snow`, `fog`, `wind`, `cold`, and `heat`.

### Adding a New State Watcher

Register declaratively in `PNC_SemanticBeats_DefaultWatchers.lua` (or a feature beat module) instead of creating a bespoke timer/map:

```lua
Beats.RegisterStateWatcher("domain.my_condition", {
    scope = "group",                -- "world" | "group" | "actor"
    priority = 30,
    minActiveMs = 10000,            -- hysteresis before arming remediation
    remediateWindowMs = 600000,     -- max armed age for relief beat
    remediateCooldownMs = 120000,
    sample = function(ctx, now)
        -- Pure read from cached ctx.env / ctx.exposure / ctx.actor / ctx.stats
        local active = ...
        return active, "my_variant", active and "problem_active" or "problem_cleared"
    end,
    remediate = {
        poolID = "semantic.world.exposure.relief", -- or "semantic.needs.relief"
        rolePrefix = "my_relief_role",             -- resolves *_open / *_reply / *_chime
        act = "REACT",
        replyAct = "AGREE",
        storyKind = "my_story_moment",
        storyTopic = "weather_talk",
    },
})
```

### ConvoDSL Authoring & `beats_audit` Debugging

- **Authoring:** Put onset/suggestion lines in `ConvoBlocks/world/world_exposure_suggest.convo` (`semantic.world.exposure.suggest`) and relief lines in `ConvoBlocks/world/world_exposure_relief.convo` (`semantic.world.exposure.relief`) or `ConvoBlocks/needs/needs_relief.convo` (`semantic.needs.relief`) with `[role=<rolePrefix>_open]`, `[role=<rolePrefix>_reply]`, and `[role=<rolePrefix>_chime]`.
- **Debugging (`ProjectHoomans.BeatsAudit`):** Enable `BeatsAudit` to inspect `snapshot` (`convoPools`, `convoPending`, `convoErrors`, `thunderHooked`), `env_state`, `exposure_state`, `watcher_state` (`registered`, `activeCount`, `armed`), `watcher_transition` (`phase=onset|armed|remediated|expired|cleared_unarmed`), and `thunder_event` in `console.txt`.


---

## Standardized Authoring & Wiring Recipe (Zero Split Systems)

All future dialogue features, ambient banter, world reactions, and NPC-to-NPC exchanges MUST follow this single standardized pipeline. **Never** create parallel banter directors, hardcoded `*_FRONTIER` tables, or duplicate spatial queries.

### 1. Choose the Right Lane (Hard Boundary)
- **Reactive 1-Shots (`DialogueBeats`):** Immediate single-event reactions only (`HouseAlarm`, `WeatherAndExposure`, `StateWatcher`, `Combat`, `CompanionNeeds`).
  - Urgent world events (`HouseAlarm`, `Helicopter`, `Thunder`) MUST pass `usePlayerProximity = true`, `allowAlerted = true`, and `allowInCombat = true` so fighting/alerted NPCs still react.
  - Gate every world/device sound hook with `Beats.IsNearAnyPlayer(x, y, maxRadius)` in O(1) before doing any work (`18` tiles for TV/radio, `80` tiles for alarms/choppers).
- **All Multi-Turn Conversations (`CoPresenceService` → `SceneAdopters.SubmitSocial` → `SocialDirector` → `SocialConversation`):**
  - Every ambient chat, gossip, camp talk, world news, post-combat debrief, and social stranger encounter (`reunion`, `aid`, `standoff`) MUST submit a normalized `SocialDirector` spec (`motive`, `intent`, `speechAct`, `speakerID`, `recipientID`, structured `participants` via `SceneAdopters_Context.Participant`, and `audience` via `AudienceFromPlayers`).
  - Topic priority: **1) Recent `StoryMoments` / `WorldKnowledge`** → **2) Compiled `.convo` `story` gossip (`story_gossip_*`, `thematic_social`)** → **3) Social check-in via `GeneratedAffordanceProvider`**.
  - Ambient/idle conversations are capped at **verbal drama only** (arguments, `approval`/`respect`/`morale` deltas, 3rd-party mediation via `TurnPolicy`, `rival`/`enemy` progression — never spontaneous lethal PvP).

### 2. Player-Perceived Reality & Performance Rules
- **Single Cached Witness Roster:** Use `Beats.GetPlayerBubbleWitnesses(now, radius)` (1.5s TTL around active players) instead of running new `SpatialIndex.QueryNPCs` scans per event.
- **Lazy 1-Turn-Per-Beat Pacing:** `SceneAdopters` schedules one turn at a time (`deliverAdvancePhase` → `deliverReactionPhase`) onto `DialogueBeats.SchedulePacedStep`. Never run multi-turn synchronous `SocialConversation:Run()` in live ticks, and never drop an already-generated terminal reaction just because `scene.status` transitioned to `"closed"`.
- **Roam/Idle Staging (`SceneStaging.lua`):** Call `SceneStaging.StageTurn(speaker, addressee, holdMs, now)` on paced turns. Calm `RoamArea`/idle/camp NPCs briefly pause (`runtime.socialHoldUntil`) and face each other (`body:faceLocation`); `FollowOwner` companions keep walking while talking.

### 3. Adding a New Conversation Topic or Event Seed
1. **Author the `.convo` script** in `Contents/mods/ProjectHoomans/common/media/translation/EN/ConvoBlocks/` with at least 3 distinct stance branches (`POSITIVE` / `NEUTRAL` / `NEGATIVE`) and compile/verify if needed.
2. **Record a `StoryMoment` on gameplay events** (`ConversationDirector.RecordStoryMoment("world:nearby", { kind = "...", topic = "...", salience = 74, ttlMs = 420000 }, now)`) so the next calm `CoPresenceService.TryTriggerAmbientBubble` naturally opens a multi-turn conversation about what just happened.
3. **Share the button frontier:** Both players and autonomous NPCs read the exact same buttons from `GeneratedAffordanceProvider` (4-stance social frontier) or compiled `.convo` `story` `branchOffers` (`OfferRealizer.PickAutonomous`).
4. **Player join-in works automatically:** Overheard `SceneTransport` packets carry `joinable = true` + `sceneID`; clicking either conversing NPC (or opening inline chat within 10 tiles) routes through `Input_SceneHandoff` → `SceneRuntime.JoinAndEmit` and hands the player the floor seamlessly.
5. **Observe in-game:** Open **Debug Hub → Convo & Beats Inspector → Capture: ON** (zero-cost when OFF) to verify `[SPOKE]`, `[CHOICE] (buttons=N | score=X)`, `social_ambient_probe`, and `[SKIPPED]` reasons live.


### 4. Scaling to Unlimited NPC Archetypes (5 Voice Registers + 1-Entry `RegisterRole`)
Never author combinatorial `topic × 20 archetypes` boilerplate or duplicate role `if`-chains:
- **Core Registry (`PsychopatzCore.ConvoEngine.VoiceProfileRegistry`):** Register any new archetype (in `ProjectHoomans`, `DynamicTrading`, or a third-party addon) with **one declarative call**:
  ```lua
  local VPR = require "PsychopatzCore/ConvoEngine/VoiceProfileRegistry"
  VPR.RegisterRole("smuggler", {
      voiceRegister = "rough", -- rough | mercantile | tactical | warm | guarded
      aliases = { "fence", "black_market" },
      choiceBias = { PROTECT_SOURCE = 0.18, NEGOTIATE = 0.12 },
      topicSeeds = { { motive = "INFORM", intent = "SHARE_GROUNDED_NEWS", speechAct = "INFORM", topic = "world_gossip" } },
  })
  ```
- **Single Adapter (`PNC.ConvoEngine.ActorDialogueProfile.Build(speaker, addressee)`):** Computes `{ role, voiceRegister, socialStyle, bondClass, bondKind, bondVocative, bondNoun }` once and injects it into `Interaction/Providers`, `ChoicePolicy`, `SpeechTransport.ResolveLine`, `CoPresenceService`, and `GeneratedAffordanceProvider` (`affordance_strategies.convo` + `lex_voice.convo`).
- **Organic Kinship Tokens:** Always use `{slot.bond.vocative}` (`Mom`, `Dad`, `bro`, `sis`, first name) and `{slot.bond.noun}` (`my mom`, `my dad`, `my brother`, `my sister`, `my friend`) instead of robotic `"my family"`.
