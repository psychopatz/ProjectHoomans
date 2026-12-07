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
    require("PNC/Semantics/Beats/PNC_SemanticBeats_GroupBanter")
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
            -- Load real SpatialIndex + real Perception.GetTeamKey (distinct team keys -> separate 1-member groups)
            require("PNC/Core/Spatial/PNC_SpatialIndex")
            require("PNC/Core/Perception/PNC_Perception/AllyThreatSkirmish")
            PNC.SpatialIndex.UpdateNPC(roamerA)
            PNC.SpatialIndex.UpdateNPC(roamerB)

            local ok, tid = env.Beats.CheckGroupBanter(100000)
            assert(ok == true and tid ~= nil, "Two calm nearby roamers must emit a passing neighbor exchange")
            assert(#env.sentCommands == 1, "Turn 1 should deliver immediately")
            assert(type(env.sentCommands[1].text) == "string" and #env.sentCommands[1].text > 0, "Turn 1 must have real .convo text")
            assert((env.Beats.PendingCount or 0) >= 1, "Turn 2 reply must be queued in DialogueBeats")

            -- Advance clock past Turn 2 dueAt and pump
            env.setClock(105000)
            env.Beats.Pump(105000)
            assert(#env.sentCommands >= 2, "Turn 2 partner reply must deliver after pacing delay")
            assert(env.sentCommands[1].npcId ~= env.sentCommands[2].npcId, "Turn 2 must be spoken by the partner NPC")
            assert(type(env.sentCommands[2].text) == "string" and #env.sentCommands[2].text > 0, "Turn 2 must have real .convo text")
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
end)

return T.finish("director_xray_sandbox_and_neighbor_banter")
