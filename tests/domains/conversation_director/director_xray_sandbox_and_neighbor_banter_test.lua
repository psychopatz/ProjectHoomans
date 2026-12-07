-- Real-runtime verification for ConvoBeatUnification Phase D:
--   1. Real .convo pack resolution across ambient beat event types (zero mocked ResolveLine).
--   2. SandboxVar (Off / Quiet / Cinematic / Lively) end-to-end tuning & admission scaling.
--   3. Two calm nearby roaming/non-squad NPCs holding a 2-turn ambient exchange.
--   4. Zero empty bubbles in Conversation Log UI + faction logging reconciliation.
--   5. BeatDebugModel X-Ray Observatory telemetry when ON and zero allocations when OFF.
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

local function setupRealStack()
    T.addPackagePaths()

    isServer = function() return false end
    isClient = function() return false end

    local clockMs = 100000
    getTimeInMillis = function() return clockMs end
    getTimestampMs = function() return clockMs end
    getGameTime = function()
        return { getWorldAgeHours = function() return 48.0 end }
    end

    local players = {}
    local sentCommands = {}

    getOnlinePlayers = function()
        return {
            size = function() return #players end,
            get = function(_, idx) return players[idx + 1] end,
        }
    end
    getNumActivePlayers = function() return #players end
    getSpecificPlayer = function(idx) return players[(idx or 0) + 1] end
    getPlayer = function() return players[1] end

    Events = Events or {}
    Events.OnServerCommand = Events.OnServerCommand or { Add = function() end }
    Events.OnInitGlobalModData = Events.OnInitGlobalModData or { Add = function() end }
    Events.EveryTenMinutes = Events.EveryTenMinutes or { Add = function() end }
    Events.OnTick = Events.OnTick or { Add = function() end }

    local resetModules = {
        "PsychopatzCore/Runtime/PC_RuntimeRole",
        "PsychopatzCore/Runtime/PC_Players",
        "PsychopatzCore/Conversation/PsychopatzSocialFlavorClient",
        "PNC/Core/Spatial/PNC_SpatialIndex",
        "PNC/Core/Perception/PNC_Perception/AllyThreatSkirmish",
        "PNC/Semantics/PNC_ConversationDirector",
        "PNC/Semantics/PNC_SemanticSpeechTransport_Resolve",
        "PNC/Semantics/PNC_SemanticSpeechTransport",
        "PNC/Semantics/PNC_SemanticDialogueBeats",
        "PNC/Semantics/PNC_SemanticDialogueBeats_Environment",
        "PNC/Semantics/Beats/PNC_SemanticBeats_Audit",
        "PNC/Semantics/Beats/PNC_SemanticBeats_GroupBanter",
        "PNC/ConvoEngine/Social/Reaction_Pools",
        "PNC/ConvoEngine/Social/Reaction",
        "PNC/UI/ConvoEngine/PNC_BeatDebugModel",
    }
    for i = 1, #resetModules do
        package.loaded[resetModules[i]] = nil
    end

    SandboxVars = { ProjectHoomans = { ChatterDensity = 2 } }
    PNC = {
        Const = { PRESENCE_LIVE = "live", PRESENCE_CORPSE = "corpse", SPATIAL_CELL_SIZE = 16 },
        Core = {
            Now = function() return clockMs end,
            NowWorldAgeHours = function() return 48.0 end,
            ForEachPlayer = function(fn)
                for i = 1, #players do fn(players[i]) end
            end,
            Sort = function(list, cmp)
                for i = 2, #list do
                    local key = list[i]
                    local j = i - 1
                    while j >= 1 and cmp(key, list[j]) do
                        list[j + 1] = list[j]
                        j = j - 1
                    end
                    list[j + 1] = key
                end
                return list
            end,
        },
        Network = {
            SendConversationRelationshipForNPC = function(player, npcId, ev, payload)
                sentCommands[#sentCommands + 1] = {
                    player = player,
                    npcId = npcId,
                    ev = ev,
                    payload = payload,
                    text = payload and payload.ambientFlavor and payload.ambientFlavor.text or nil,
                }
                return true
            end,
        },
        PerformanceScalingDiagnostics = {
            BeatsAuditEnabled = false,
            LogBeatsAudit = function() return true end,
        },
    }

    require("PsychopatzCore/Runtime/PC_RuntimeRole")
    require("PsychopatzCore/Runtime/PC_Players")
    local SocialFlavorClient = require("PsychopatzCore/Conversation/PsychopatzSocialFlavorClient")
    local ConvoDSL = require("PNC/ConvoEngine/ConvoDSL/ConvoDSL")
    require("PNC/ConvoEngine/Dialogue/ResponseCatalog")
    require("PNC/ConvoEngine/Social/Reaction_Pools")
    require("PNC/ConvoEngine/Social/Reaction")
    local Director = require("PNC/Semantics/PNC_ConversationDirector")
    local Transport = require("PNC/Semantics/PNC_SemanticSpeechTransport")
    local Beats = require("PNC/Semantics/PNC_SemanticDialogueBeats")
    require("PNC/Semantics/PNC_SemanticDialogueBeats_Environment")
    require("PNC/Semantics/Beats/PNC_SemanticBeats_Audit")
    local CoPresence = require("PNC/Tasking/Autonomy/PNC_CoPresenceService")
    local Staging = require("PNC/ConvoEngine/Interaction/SceneStaging")
    local DebugModel = require("PNC/UI/ConvoEngine/PNC_BeatDebugModel")

    -- Load real .convo files needed for ambient beats
    local convoFiles = {
        "Contents/mods/ProjectHoomans/common/media/translation/EN/ConvoBlocks/social/group_banter.convo",
        "Contents/mods/ProjectHoomans/common/media/translation/EN/ConvoBlocks/social/npc_introductions.convo",
        "Contents/mods/ProjectHoomans/common/media/translation/EN/ConvoBlocks/social/stranger_encounters.convo",
        "Contents/mods/ProjectHoomans/common/media/translation/EN/ConvoBlocks/social/street_interactions.convo",
        "Contents/mods/ProjectHoomans/common/media/translation/EN/ConvoBlocks/world/world_weather.convo",
        "Contents/mods/ProjectHoomans/common/media/translation/EN/ConvoBlocks/world/world_chopper.convo",
        "Contents/mods/ProjectHoomans/common/media/translation/EN/ConvoBlocks/world/world_ambient_reactions.convo",
        "Contents/mods/ProjectHoomans/common/media/translation/EN/ConvoBlocks/social/player_sight.convo",
        "Contents/mods/ProjectHoomans/common/media/translation/EN/ConvoBlocks/social/social_generic_reactions.convo",
        "Contents/mods/ProjectHoomans/common/media/translation/EN/ConvoBlocks/social/affordance_strategies.convo",
        "Contents/mods/ProjectHoomans/common/media/translation/EN/ConvoBlocks/lexicons/lex_voice.convo",
        "Contents/mods/ProjectHoomans/common/media/translation/EN/ConvoBlocks/combat/combat_wound_callouts.convo",
    }
    local scripts = {}
    for _, path in ipairs(convoFiles) do
        local f = io.open(path, "r")
        if f then
            local src = f:read("*a")
            f:close()
            local script, errs = ConvoDSL.ParseText(src, path)
            assert(script and (not errs or #errs == 0), "ConvoDSL parse error in " .. path .. ": " .. tostring(errs and errs[1]))
            scripts[#scripts + 1] = script
        end
    end
    ConvoDSL.ApplyScripts(scripts)

    return {
        players = players,
        sentCommands = sentCommands,
        SocialFlavorClient = SocialFlavorClient,
        Director = Director,
        Transport = Transport,
        Beats = Beats,
        DebugModel = DebugModel,
        setClock = function(ms) clockMs = ms end,
        getClock = function() return clockMs end,
    }
end

local function makePlayer(x, y, z, name)
    return {
        getX = function() return x end,
        getY = function() return y end,
        getZ = function() return z or 0 end,
        getUsername = function() return name or "tester" end,
        getOnlineID = function() return 0 end,
        isDead = function() return false end,
    }
end

T.suite("director_xray_sandbox_and_neighbor_banter", function()
    T.test("real_convo_resolution_succeeds_across_ambient_beat_event_types", function()
            local env = setupRealStack()
            local speaker = { id = "npc_kristi", name = "Kristi Duckett", x = 100, y = 100, z = 0, alive = true }
            local cases = {
                { eventType = "ambient_group_banter", topic = "road_morale", role = "open", act = "CHAT" },
                { eventType = "ambient_neighbor_exchange", topic = "road_morale", role = "reply", act = "CHAT" },
                { eventType = "ambient_npc_introduction", topic = "identity_exchange", role = "ask_name_meet_stranger", act = "GREET" },
                { eventType = "ambient_stranger_encounter", topic = "stranger_reunion", role = "reunion_open", act = "GREET" },
                { eventType = "world_weather_beat", topic = "weather", role = "weather_rain_open", act = "REACT" },
                { eventType = "world_event_beat", poolID = "semantic.world.chopper.react", topic = "helicopter_event", role = "chopper_start_open", act = "WARN" },
                { eventType = "ambient_chopper_shelter_enter", topic = "chopper_shelter", role = "open", act = "REACT" },
                { eventType = "ambient_rain_shelter_enter", topic = "rain_shelter", role = "open", act = "REACT" },
                { eventType = "ambient_world_event_react", topic = "meta_gunshot", role = "open", act = "REACT" },
                { eventType = "ambient_player_sight", topic = "unarmed", act = "REACT" },
                { eventType = "street.greet", topic = "street", act = "GREET", context = { street_act = "GREET", relationship_tier = "neutral" } },
            }
            for i = 1, #cases do
                local c = cases[i]
                local line = env.Transport.ResolveLine(speaker, c)
                assert(type(line) == "string" and #line > 0, "Expected non-empty real .convo line for " .. tostring(c.eventType))
            end
    end)

    T.test("sandbox_var_scales_tuning_client_cadence_and_admission_rate", function()
            local env = setupRealStack()
            local Dir = env.Director

            SandboxVars.ProjectHoomans.ChatterDensity = 0
            local tOff = Dir.GetSandboxTuning()
            assert(tOff.ambientEnabled == false, "Off(0) must disable ambient chatter")

            SandboxVars.ProjectHoomans.ChatterDensity = 1
            local tLow = Dir.GetSandboxTuning()
            SandboxVars.ProjectHoomans.ChatterDensity = 2
            local tNorm = Dir.GetSandboxTuning()
            SandboxVars.ProjectHoomans.ChatterDensity = 3
            local tHigh = Dir.GetSandboxTuning()

            assert(tLow.cooldownScale > tNorm.cooldownScale and tNorm.cooldownScale > tHigh.cooldownScale,
                "cooldownScale must decrease from Quiet -> Cinematic -> Lively")
            assert(tLow.thresholdScale > tNorm.thresholdScale and tNorm.thresholdScale > tHigh.thresholdScale,
                "thresholdScale must decrease from Quiet -> Cinematic -> Lively")
            assert(tLow.envCheckIntervalMs > tNorm.envCheckIntervalMs and tNorm.envCheckIntervalMs > tHigh.envCheckIntervalMs,
                "envCheckIntervalMs must decrease from Quiet -> Cinematic -> Lively")
            assert(tLow.floorGapMs > tNorm.floorGapMs and tNorm.floorGapMs > tHigh.floorGapMs,
                "floorGapMs must decrease from Quiet -> Cinematic -> Lively")

            -- SyncClientCadence pushes scale and ambientEnabled into PsychopatzSocialFlavorClient
            SandboxVars.ProjectHoomans.ChatterDensity = 3
            Dir.SyncClientCadence()
            local cfgHigh = env.SocialFlavorClient.GetCadenceConfig()
            assert(cfgHigh.ambientEnabled == true and cfgHigh.effectiveAmbientCadenceMs < 4500,
                "Lively must reduce SocialFlavorClient effective ambient cadence")

            SandboxVars.ProjectHoomans.ChatterDensity = 0
            Dir.SyncClientCadence()
            local cfgOff = env.SocialFlavorClient.GetCadenceConfig()
            assert(cfgOff.ambientEnabled == false, "Off must disable SocialFlavorClient ambient lane")

            -- Borderline ambient candidate: Off suppresses, Low suppresses, High admits
            local speaker = { id = "npc_guarded", socialStyle = "guarded", x = 100, y = 100, z = 0 }
            local evalSpec = {
                speaker = speaker,
                scopeKey = "sandbox_rate_test",
                topic = "group_banter:road_morale",
                tier = 1,
                urgency = 24,
                salience = 54,
                silenceThreshold = 42,
                deterministic = true,
                markOnAdmit = false,
                now = 100000,
            }
            SandboxVars.ProjectHoomans.ChatterDensity = 0
            local okOff, resOff = Dir.EvaluateCandidate(evalSpec)
            assert(okOff == false and resOff.reason == "AMBIENT_SILENCED", "Off must silence ambient candidate")

            SandboxVars.ProjectHoomans.ChatterDensity = 1
            local okLow = Dir.EvaluateCandidate(evalSpec)
            SandboxVars.ProjectHoomans.ChatterDensity = 3
            local okHigh = Dir.EvaluateCandidate(evalSpec)
            assert(okLow == false and okHigh == true,
                "Guarded speaker borderline banter should be suppressed at Quiet(1) and admitted at Lively(3)")
    end)

    T.test("two_calm_nearby_roaming_npcs_trigger_two_turn_ambient_exchange", function()
            local env = setupRealStack()
            SandboxVars.ProjectHoomans.ChatterDensity = 3
            env.players[1] = makePlayer(100, 100, 0, "player1")

            local roamerA = {
                id = "roamer_a",
                name = "Kristi Duckett",
                x = 102, y = 100, z = 0,
                alive = true,
                activeJob = "RoamArea",
                tacticalClass = "neutral",
                affiliation = { factionID = "copper_exchange" },
                socialStyle = "warm",
            }
            local roamerB = {
                id = "roamer_b",
                name = "Marcus Hale",
                x = 106, y = 101, z = 0,
                alive = true,
                activeJob = "RoamArea",
                tacticalClass = "neutral",
                affiliation = { factionID = "independent" },
                socialStyle = "friendly",
            }
            require("PNC/Core/Spatial/PNC_SpatialIndex")
            require("PNC/Core/Perception/PNC_Perception/AllyThreatSkirmish")
            PNC.SpatialIndex.UpdateNPC(roamerA)
            PNC.SpatialIndex.UpdateNPC(roamerB)

            local CoPresence = require("PNC/Tasking/Autonomy/PNC_CoPresenceService")
            local Staging = require("PNC/ConvoEngine/Interaction/SceneStaging")
            local submittedSpec = nil
            local ok, reason = CoPresence.TryTriggerAmbientBubble(100000, {
                player = env.players[1],
                submitSocial = function(spec)
                    submittedSpec = spec
                    return true, "social_scene_admitted", { accepted = true, sceneID = spec.id }
                end,
            })
            assert(ok == true and type(submittedSpec) == "table",
                "Two calm nearby roamers must submit a unified SocialScene: " .. tostring(reason))
            assert(submittedSpec.speakerID ~= nil and submittedSpec.recipientID ~= nil
                and submittedSpec.speakerID ~= submittedSpec.recipientID,
                "SocialScene must assign distinct speakerID and recipientID")
            assert(type(submittedSpec.participants) == "table" and #submittedSpec.participants == 2
                and type(submittedSpec.participants[1]) == "table" and submittedSpec.participants[1].actor ~= nil,
                "SocialScene must pass structured participant tables")
            assert(submittedSpec.motive ~= nil and submittedSpec.intent ~= nil and submittedSpec.speechAct ~= nil,
                "SocialScene must pass normalized motive, intent, and speechAct")

            -- Verify physical staging: RoamArea pauses + faces each other; FollowOwner keeps walking
            local facedA, facedB = false, false
            roamerA.job = "RoamArea"
            roamerA.body = { faceLocation = function() facedA = true end }
            roamerB.job = "RoamArea"
            roamerB.body = { faceLocation = function() facedB = true end }
            local follower = {
                id = "follower_c",
                name = "Lenny",
                x = 104, y = 100, z = 0,
                alive = true,
                job = "FollowOwner",
                runtime = {},
                body = { faceLocation = function() end },
            }
            Staging.StageTurn(roamerA, roamerB, 3000, 100000)
            assert(facedA == true and facedB == true, "RoamArea NPCs must face each other on turn")
            assert((roamerA.runtime and roamerA.runtime.socialHoldUntil or 0) > 100000,
                "RoamArea speaker must hold movement briefly during turn")
            assert(Staging.CanHoldMovement(follower, 100000) == false,
                "FollowOwner companion must keep walking while talking")

            -- Verify actor-agnostic player join-in (ScenePresentation caches joinable overheard scene)
            local ScenePres = require("PNC/Conversation/PNC_SemanticInteractionScenePresentation")
            require("PNC/Conversation/PNC_SemanticSpeechPresentation")
            pcall(ScenePres.Receive, {
                kind = "semantic_scene_speech",
                sceneID = "scene:overheard:1",
                eventID = "scene:overheard:1:turn:1",
                sequence = 1,
                speakerID = "roamer_a",
                recipientID = "roamer_b",
                topic = "world_gossip",
                text = "Heard a chopper south of town.",
                observerOnly = true,
                audienceRole = "observer",
                joinable = true,
            })
            local joinable = ScenePres.GetJoinableSceneForNPC("roamer_a")
            assert(type(joinable) == "table" and joinable.sceneID == "scene:overheard:1",
                "Overheard joinable scene must be cached for clicking either conversing NPC")

            -- Verify SocialDirector respects Sandbox ChatterDensity=0 (Off)
            local SocialDirector = require("PNC/ConvoEngine/Social/Director")
            local fakeMgr = { Admit = function() return { accepted = true, sceneID = "s1" } end }
            local sDir = SocialDirector.New(fakeMgr, { clock = function() return 100000 end })
            SandboxVars.ProjectHoomans.ChatterDensity = 0
            local rej = sDir:Submit({
                motive = "SOCIALIZE",
                intent = "SOCIAL_BANTER",
                speechAct = "CHAT",
                speakerID = "roamer_a",
                recipientID = "roamer_b",
                participants = {
                    { id = "roamer_a", actor = roamerA, kind = "npc" },
                    { id = "roamer_b", actor = roamerB, kind = "npc" },
                },
            })
            assert(rej.accepted == false and rej.reason == "social_sandbox_disabled",
                "SocialDirector must honor Sandbox ChatterDensity=Off for ambient motives")
            SandboxVars.ProjectHoomans.ChatterDensity = 2
    end)

    T.test("tragedy_reanimation_and_family_lover_bond_reactions_resolve_real_convo", function()
            local env = setupRealStack()
            require("PNC/Semantics/Beats/PNC_SemanticBeats_TragedyAndReanimation")
            local WoundArb = require("PNC/Semantics/PNC_SemanticCombatTargetCallouts_WoundArbitration")
            require("PNC/Core/Spatial/PNC_SpatialIndex")
            env.players[1] = makePlayer(100, 100, 0, "player1")

            local victim = { id = "npc_victim", name = "Lenny Burrell", x = 102, y = 100, z = 0, alive = false }
            local sibling = {
                id = "npc_sibling", name = "Kristy Burrell", x = 104, y = 100, z = 0, alive = true,
                social = { relationships = { ["npc:npc_victim"] = { bond = { class = "family", kind = "brother" }, approval = 10 } } },
            }
            local squadmate = {
                id = "npc_squad", name = "Vance Holcomb", x = 103, y = 100, z = 0, alive = true,
                affiliation = { factionID = "burrells" },
            }
            PNC.SpatialIndex.UpdateNPC(sibling)
            PNC.SpatialIndex.UpdateNPC(squadmate)

            -- 1. Zombie reanimation prioritizes family witness over closer squadmate and uses natural kinship ("bro"/"my brother")
            local okReanim = env.Beats.OnNPCReanimated(victim, nil, 200000)
            assert(okReanim == true, "OnNPCReanimated must emit reaction when loved one turns near player")
            assert(#env.sentCommands >= 1, "Reanimation opening turn must deliver immediately")
            assert(env.sentCommands[1].npcId == "npc_sibling", "Family member must be prioritized as speaker 1")
            assert(string.find(env.sentCommands[1].text, "bro", 1, true) ~= nil,
                "Reanimation line must use natural kinship term (bro/my brother), got: " .. tostring(env.sentCommands[1].text))
            assert(string.find(env.sentCommands[1].text, "my family", 1, true) == nil,
                "Reanimation line must never say robotic 'my family'")

            -- 2. WoundArbitration reads rel.bond.class for family/lover instead of falling back to robotic tactical lines
            local cand = WoundArb.ScoreWoundResponderCandidate(sibling, victim, {
                effectiveWoundTier = "laceration",
                physicalSeverityBand = "critical",
                patchState = "unpatched",
            }, 200000)
            assert(cand.role == "family_critical", "Family bond on critical wound must pick family_critical, got: " .. tostring(cand.role))
            assert(cand.isBond == true, "Family bond must mark isBond=true")
    end)

    T.test("actor_dialogue_profile_differentiates_looter_trader_guard_and_neutral_choices_and_voice", function()
            local env = setupRealStack()
            local ActorProfile = require("PNC/ConvoEngine/ActorDialogueProfile")
            local ChoicePolicy = require("PNC/ConvoEngine/Social/ChoicePolicy")
            local Catalog = PNC.ConvoEngine.ResponseCatalog

            local looter = { id = "npc_looter", name = "Slick", archetypeID = "pnc_raider_heavy", x = 101, y = 100, z = 0, alive = true }
            local trader = { id = "npc_trader", name = "Marcus", trader = true, x = 102, y = 100, z = 0, alive = true }
            local guard = { id = "npc_guard", name = "Vance", role = "military", x = 103, y = 100, z = 0, alive = true }

            local pLooter = ActorProfile.Build(looter)
            local pTrader = ActorProfile.Build(trader)
            local pGuard = ActorProfile.Build(guard)
            assert(pLooter.role == "looter" and pLooter.voiceRegister == "rough", "looter -> rough")
            assert(pTrader.role == "trader" and pTrader.voiceRegister == "mercantile", "trader -> mercantile")
            assert(pGuard.role == "guard" and pGuard.voiceRegister == "tactical", "guard -> tactical")

            -- Same 2-button frontier: looter picks DISAGREE while trader picks NEGOTIATE
            local frontier = {
                { strategy = "DISAGREE", stance = "NEGATIVE", eligibility = { allowed = true } },
                { strategy = "NEGOTIATE", stance = "NEUTRAL", eligibility = { allowed = true } },
            }
            local looterPick = ChoicePolicy.Select(frontier, {
                motive = "SOCIALIZE",
                relevance = 0.9,
                responderProjection = { actor = { role = pLooter.role, disposition = {} } },
            })
            local traderPick = ChoicePolicy.Select(frontier, {
                motive = "SOCIALIZE",
                relevance = 0.9,
                responderProjection = { actor = { role = pTrader.role, disposition = {} } },
            })
            assert(looterPick.selected and looterPick.selected.strategy == "DISAGREE",
                "Looter must favor DISAGREE over NEGOTIATE")
            assert(traderPick.selected and traderPick.selected.strategy == "NEGOTIATE",
                "Trader must favor NEGOTIATE over DISAGREE")

            -- Real .convo affordance_strategies resolution differs by voice_register
            local roughLine = Catalog.Select("semantic.affordance.strategy", { topic = "DISAGREE", actorVoiceRegister = "rough" }, "s1")
            local mercLine = Catalog.Select("semantic.affordance.strategy", { topic = "DISAGREE", actorVoiceRegister = "mercantile" }, "s1")
            assert(type(roughLine) == "table" and type(mercLine) == "table"
                and type(roughLine.fallback) == "string" and type(mercLine.fallback) == "string"
                and roughLine.fallback ~= mercLine.fallback,
                "rough and mercantile voice registers must resolve distinct DISAGREE lines")
    end)

    T.test("zero_empty_bubbles_and_faction_logging_reconciliation", function()
            T.addPackagePaths()
            -- Verify Input_Presentation_Responses_Payloads drops empty responses
            local ResponseAdapter = require("PNC/ConvoEngine/Dialogue/Input_Presentation_Responses_Payloads")
            local emptyPayloads = ResponseAdapter.Payloads({ response = {} }, {})
            assert(#emptyPayloads == 0, "Empty semantic response must produce 0 payloads, not an empty bubble")

            -- Verify PsychopatzConversationChat rejects empty/whitespace messages
            PsychopatzConversationChat = PsychopatzConversationChat or { Internal = {} }
            local Text = require("PsychopatzCore/UI/Conversation/PsychopatzConversationText")
            PsychopatzConversationChat.Internal.Text = Text
            PsychopatzConversationChat.Internal.DebugTrace = { Record = function() end }
            PsychopatzConversationChat.Internal.traceEnabled = function() return false end
            PsychopatzConversationChat.Internal.fontHeight = function() return 14 end
            PsychopatzConversationChat.Internal.wrap = function(s) return s ~= "" and { s } or {} end
            package.loaded["PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationChat_Layout"] = nil
            require("PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationChat_Layout")

            local chat = setmetatable({ messages = {}, width = 400, height = 300, headerHeight = 24 }, { __index = PsychopatzConversationChat })
            assert(chat:addMessage({ speaker = "npc", speakerName = "KRISTI DUCKETT", text = "", fallback = "" }) == false,
                "Blank NPC bubble must be rejected by Conversation Log UI")
            assert(chat:addMessage({ speaker = "npc", speakerName = "KRISTI DUCKETT", text = "   ", fallback = "   " }) == false,
                "Whitespace-only NPC bubble must be rejected by Conversation Log UI")
            assert(chat:addMessage({ speaker = "npc", speakerName = "KRISTI DUCKETT", text = "I'm with Copper Exchange.", fallback = "I'm with Copper Exchange." }) == true,
                "Grounded faction reply must be accepted")
            assert(#chat.messages == 1, "Exactly 1 non-empty bubble should be in Conversation Log (0 empty bubbles)")

            -- Verify PathService logging prints actual affiliation faction instead of tacticalClass
            package.loaded["PNC/Core/Pathing/PNC_PathService/PNC_PathService_Logging"] = nil
            require("PNC/Core/Pathing/PNC_PathService/PNC_PathService_Logging")
            local PathLog = PNC.PathService and PNC.PathService.Internal
            local desc = PathLog.describeRecord({
                id = "npc_kristi",
                name = "Kristi Duckett",
                tacticalClass = "neutral",
                affiliation = { factionID = "copper_exchange" },
                activeJob = "RoamArea",
            })
            assert(string.find(desc, "faction=copper_exchange", 1, true) ~= nil,
                "PathService log must report real factionID, got: " .. tostring(desc))
            assert(string.find(desc, "tacticalClass=neutral", 1, true) ~= nil,
                "PathService log must report tacticalClass separately, got: " .. tostring(desc))
    end)

    T.test("beat_debug_xray_captures_telemetry_when_on_and_allocates_nothing_when_off", function()
            local env = setupRealStack()
            local Beats = env.Beats
            local DebugModel = env.DebugModel
            env.players[1] = makePlayer(100, 100, 0, "player1")

            -- OFF path: zero allocations
            PNC.PerformanceScalingDiagnostics.BeatsAuditEnabled = false
            Beats.ResetAuditRuntime()
            Beats.RecordFunnel("signals", 1)
            Beats.RecordDrop("NO_ELIGIBLE_PAIR")
            Beats.RecordConvoTrace({ eventType = "ambient_group_banter", poolID = "semantic.banter.group", role = "open", matchedRuleOrNil = nil, dropReason = "CONVO_RESOLVE_NIL" })
            Beats.RecordDeliveryOrigin({ eventID = "ev1", eventType = "ambient_group_banter", lane = "beat", text = "hi" })
            local allocOff = Beats.GetAuditAllocatedState()
            assert(allocOff.hasTraceRing == false and allocOff.hasFunnelStats == false
                and allocOff.hasDropCounts == false and allocOff.hasConvoTraceRing == false
                and allocOff.hasDeliveryMonitor == false,
                "Audit OFF must allocate zero telemetry tables")

            -- ON path: captures funnel, sandbox tuning, local bubble blockers, .convo misses, and bypass tags
            PNC.PerformanceScalingDiagnostics.BeatsAuditEnabled = true
            local npc = { id = "npc_1", name = "Kristi Duckett", x = 104, y = 100, z = 0, alive = true, activeJob = "RoamArea", affiliation = { factionID = "copper_exchange" } }
            require("PNC/Core/Spatial/PNC_SpatialIndex")
            require("PNC/Core/Perception/PNC_Perception/AllyThreatSkirmish")
            PNC.SpatialIndex.UpdateNPC(npc)

            Beats.RecordFunnel("signals", 3)
            Beats.RecordDrop("CONVO_RESOLVE_NIL")
            Beats.RecordConvoTrace({ eventType = "ambient_test", poolID = "missing.pool", role = "open", matchedRuleOrNil = nil, dropReason = "CONVO_RESOLVE_NIL" })
            Beats.RecordDeliveryOrigin({ eventID = "bypass_1", eventType = "direct_say", text = "Direct bypass line" })

            local snap = DebugModel.GetXRaySnapshot()
            assert(snap.auditEnabled == true, "X-Ray snapshot must report auditEnabled=true")
            assert(snap.tuning and snap.tuning.level == 2, "X-Ray snapshot must expose sandbox tuning")
            assert(snap.funnel.signals == 3, "X-Ray snapshot must track funnel signals")
            assert(#snap.topDrops >= 1 and snap.topDrops[1].code == "CONVO_RESOLVE_NIL", "X-Ray snapshot must rank top drops")
            assert(#snap.localBubble == 1 and snap.localBubble[1].raw.faction == "copper_exchange", "Local bubble inspector must report nearby NPCs and faction")
            assert(#snap.convoTraces == 1 and string.find(snap.convoTraces[1].detail, "CONVO_RESOLVE_NIL", 1, true) ~= nil, "Convo trace must surface .convo misses")
            assert(snap.deliveryMonitor.byOrigin.BYPASS_DIRECT == 1, "Delivery monitor must tag BYPASS_DIRECT utterances")

            local kv = DebugModel.BuildOverview()
            assert(type(kv) == "table" and #kv >= 10, "BuildOverview must return enriched X-Ray KV rows")
    end)

    T.test("meta_event_router_handles_ambient_sounds_and_world_stories_with_voice_registers", function()
            local env = setupRealStack()
            local Router = require("PNC/Semantics/Beats/PNC_SemanticMetaEventRouter")
            local Catalog = PNC.ConvoEngine.ResponseCatalog
            Router.Reset()

            -- 1. Quiet low-severity events record StoryMoments without firing overhead barks
            local okOwl, resOwl = Router.HandleAmbientMetaSound("MetaOwl", 105, 100, "animal", 10000)
            assert(okOwl == true and resOwl == "story_moment_only", "MetaOwl must be story_moment_only, got: " .. tostring(resOwl))
            local okRoadkill, resRk = Router.Dispatch("discovery.vehicle_story.roadkill", { x = 105, y = 100, label = "roadkill" }, 10500)
            assert(okRoadkill == true and resRk == "story_moment_only", "roadkill must be story_moment_only, got: " .. tostring(resRk))

            -- 2. Route resolution covers all ambient sounds + road/zone/building story families
            local rScream = Router.ResolveRoute(Router.ResolveAmbientSoundSemantic("MetaScream", "scream"))
            local rDog = Router.ResolveRoute(Router.ResolveAmbientSoundSemantic("MetaDogBark", "animal"))
            local rWolf = Router.ResolveRoute(Router.ResolveAmbientSoundSemantic("MetaWolfHowl", "animal"))
            local rAmb = Router.ResolveRoute("discovery.vehicle_story.ambulance_crash")
            local rBandit = Router.ResolveRoute("discovery.vehicle_story.bandit_road")
            local rSafe = Router.ResolveRoute("discovery.building_scene.safehouse")
            local rOverrun = Router.ResolveRoute("discovery.zone_story.overrun_camp")

            assert(rScream and rScream.topic == "meta_scream" and rScream.urgentWitness == true, "MetaScream route must set urgentWitness=true")
            assert(rDog and rDog.topic == "meta_dog_bark" and rDog.react == true, "MetaDogBark must react")
            assert(rWolf and rWolf.topic == "meta_wolf_howl" and rWolf.react == true, "MetaWolfHowl must react")
            assert(rAmb and rAmb.topic == "road_medical_wreck" and rAmb.react == true, "ambulance_crash must map to road_medical_wreck")
            assert(rBandit and rBandit.topic == "road_bandit_ambush" and rBandit.react == true, "bandit_road must map to road_bandit_ambush")
            assert(rSafe and rSafe.topic == "building_safehouse" and rSafe.react == true, "safehouse must map to building_safehouse")
            assert(rOverrun and rOverrun.topic == "zone_overrun_camp" and rOverrun.react == true, "overrun_camp must map to zone_overrun_camp")

            -- 3. Compiled .convo voice-register differentiation on meta_scream and road_medical_wreck
            local roughScream = Catalog.Select("semantic.ambient.world_event.react", {
                topic = "meta_scream", combatReactionRole = "open", actorVoiceRegister = "rough",
            }, "m1")
            local warmScream = Catalog.Select("semantic.ambient.world_event.react", {
                topic = "meta_scream", combatReactionRole = "open", actorVoiceRegister = "warm",
            }, "m1")
            local mercMed = Catalog.Select("semantic.ambient.world_event.react", {
                topic = "road_medical_wreck", combatReactionRole = "open", actorVoiceRegister = "mercantile",
            }, "m1")
            local roughSafe = Catalog.Select("semantic.ambient.world_event.react", {
                topic = "building_safehouse", combatReactionRole = "open", actorVoiceRegister = "rough",
            }, "m1")
            assert(type(roughScream) == "table" and type(warmScream) == "table"
                and roughScream.fallback ~= warmScream.fallback,
                "rough and warm voice registers must resolve distinct meta_scream lines")
            assert(type(mercMed) == "table" and type(mercMed.fallback) == "string" and mercMed.fallback ~= "",
                "mercantile road_medical_wreck must resolve")
            assert(type(roughSafe) == "table" and type(roughSafe.fallback) == "string" and roughSafe.fallback ~= "",
                "rough building_safehouse must resolve")

            -- 4. ConversationDirector.GetRecentStoryMoment returns the newest recorded StoryMoment
            local Dir = PNC.Semantics.ConversationDirector
            local recent = Dir.GetRecentStoryMoment("world:nearby", 11000)
            assert(type(recent) == "table" and recent.topic == "road_roadkill",
                "GetRecentStoryMoment must return latest recorded StoryMoment")

            -- 5. Door/window/adjacent-room location formatting & 5-Voice-Register / bond zombie callouts
            local Callouts = require("PNC/Semantics/PNC_SemanticCombatTargetCallouts")
            local spk = { id = "npc_c1", name = "Vance", x = 100, y = 100, z = 0 }
            local caller = { id = "npc_c2", name = "Sherri" }
            local winToks = Callouts.BuildRichSpeechTokens(spk, caller, {
                enemyType = "zombie", x = 104, y = 100, z = 0,
                roomName = "kitchen", roomPortal = "window", isIndoors = false,
            }, 12000, "neutral")
            local doorToks = Callouts.BuildRichSpeechTokens(spk, caller, {
                enemyType = "zombie", x = 104, y = 100, z = 0,
                roomName = "garage", roomPortal = "door", isIndoors = false,
            }, 12000, "neutral")
            assert(winToks["scene.location"] == "at the kitchen window",
                "Expected 'at the kitchen window', got: " .. tostring(winToks["scene.location"]))
            assert(doorToks["scene.location"] == "at the garage door",
                "Expected 'at the garage door', got: " .. tostring(doorToks["scene.location"]))

            local roughWarn = Catalog.Select("semantic.combat.ally_warn.callout.zombie", { actorVoiceRegister = "rough" }, "w1")
            local mercWarn = Catalog.Select("semantic.combat.ally_warn.callout.zombie", { actorVoiceRegister = "mercantile" }, "w1")
            local bondWarn = Catalog.Select("semantic.combat.ally_warn.callout.zombie", { relBond = "family" }, "w1")
            assert(roughWarn and mercWarn and bondWarn
                and roughWarn.fallback ~= mercWarn.fallback
                and string.find(bondWarn.fallback, "{slot.bond.vocative}", 1, true) ~= nil,
                "combat_ally_warn must differentiate rough, mercantile, and family bond callouts")
    end)
end)

return T.finish("director_xray_sandbox_and_neighbor_banter")
