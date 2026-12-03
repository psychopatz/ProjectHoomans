-- Consolidated ProjectHoomans domain test suite: semantics_convo_engine/semantics_convo_engine_juliet (18 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("semantics_convo_engine.semantics_convo_engine_juliet", function()
    T.test("semantic_speech_delivery", function()
        -- uses shared kernel T
        local CLIENT = T.path("ProjectHoomans", "client", "")
        T.addPackagePaths()

        local speech = {}
        local diary = {}
        local player = {
            getUsername = function() return "alice" end,
        }
        local body = {}
        local target = { id = "npc-one", name = "Morgan" }

        PNC = {
            Core = { Now = function() return 1000 end },
            Semantics = {},
            Registry = {
                GetLiveZombie = function(id)
                    return id == target.id and body or nil
                end,
                Get = function(id)
                    return id == target.id and target or nil
                end,
            },
            NPCIdentityPresentation = {
                GetName = function(value) return value.name or value.id end,
            },
            Conversation = {
                Diary = {
                    Append = function(npcID, entry)
                        diary[#diary + 1] = { npcID = npcID, entry = entry }
                    end,
                },
            },
            SemanticSpeechPresentation = {
                Receive = function(packet)
                    speech[#speech + 1] = packet
                    return true, "queued"
                end,
            },
        }
        PNC.ConvoEngine = PNC.ConvoEngine or {}

        getSpecificPlayer = function() return player end

        local SpeechProvider = T.load(
            CLIENT .. "PNC/ConvoEngine/ConversationSpeechProvider.lua")
        T.truthy(SpeechProvider, "semantic speech provider is composed")
        T.truthy(SpeechProvider.Bind(PNC.SemanticSpeechPresentation),
            "semantic speech test binds its presentation sink")
        T.load(CLIENT .. "PNC/ConvoEngine/SpeechDelivery.lua")
        local Delivery = PNC.ConvoEngine.SemanticSpeechDelivery

        local sessionMessages = {}
        local session = {
            queueMessage = function(_, speaker, payload, metadata)
                sessionMessages[#sessionMessages + 1] = {
                    speaker = speaker,
                    payload = payload,
                    metadata = metadata,
                }
            end,
        }

        local accepted, reason = Delivery.NPC({
            session = session,
            dedupeStore = {},
            eventID = "event-session",
            npcID = target.id,
            text = "Good.",
            semanticAct = "ACK",
            topic = "water",
            responsePlanID = "semantic.emote.reply",
            realizationFamily = "emote_reply",
            realizationID = "semantic.emote.reply.thumbsup",
            factRefs = { "fact:water" },
        })
        T.equal(accepted, true, "active conversation speech was not accepted")
        T.equal(reason, "conversation_session", "active session route")
        T.equal(#sessionMessages, 1, "active conversation delivered more than once")
        T.equal(sessionMessages[1].speaker, "npc", "active session speaker")
        T.equal(sessionMessages[1].payload.text, "Good.",
            "active session kept the selected semantic text")
        T.equal(sessionMessages[1].metadata.source.realizationID,
            "semantic.emote.reply.thumbsup", "active session realization provenance")

        local worldAccepted, worldReason = Delivery.NPC({
            dedupeStore = {},
            eventID = "event-world",
            npcID = target.id,
            target = target,
            playerActor = player,
            text = "Take care.",
            semanticAct = "FAREWELL",
            topic = "farewell",
            responsePlanID = "semantic.emote.reply",
            realizationFamily = "emote_reply",
            realizationID = "semantic.emote.reply.wavebye",
        })
        T.equal(worldAccepted, true, "world speech was not accepted")
        T.equal(worldReason, "queued", "world speech route")
        T.equal(#speech, 1, "world speech was delivered more than once")
        T.equal(speech[1].text, "Take care.",
            "world route did not preserve resolved semantic text")
        T.equal(speech[1].source.kind, "semantic_speech",
            "world route changed semantic speech provenance")
        T.equal(speech[1].priority, 100,
            "world semantic speech is not protected from ambient suppression")
        T.equal(speech[1].pumpImmediately, false,
            "generic world semantic speech changed its default pump policy")
        T.equal(#diary, 0,
            "semantic delivery seam must not create a second diary write in this unit")
    end)

    T.test("semantic_speech_presentation", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "client" },
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "common_lua" },
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "common_client" },
        })

        local now = 1000
        getTimeInMillis = function() return now end
        getCurrentSaveName = function() return "presentation-test" end
        getText = function(key) return key end
        Events = { OnTick = { Add = function() end } }
        getSpecificPlayer = function()
            return {
                getUsername = function() return "tester" end,
                getDisplayName = function()
                    return "Alexandra Maximilian Longsurname"
                end,
                getDescriptor = function()
                    return {
                        getForename = function() return "Alexandra" end,
                        getSurname = function() return "Maximilian Longsurname" end,
                    }
                end,
            }
        end

        PsychopatzCore = { Conversation = {} }
        PNC = {
            Conversation = {},
            Network = {
                ClientState = {
                    playerContext = { characterUUID = "character-one" },
                    playerNameKnowledge = { ["npc-one"] = true },
                    snapshots = {
                        ["npc-one"] = { id = "npc-one", name = "Mara" },
                        ["npc-two"] = {
                            id = "npc-two",
                            name = "Jordan Longsurname",
                        },
                    },
                },
            },
            NPCIdentityPresentation = {
                GetName = function(value) return value.name or value.id end,
            },
            VoiceGateway = {
                GetNPCBinding = function(npcID)
                    return {
                        npc_uuid = tostring(npcID),
                        slot = "VoiceFemale:0",
                        pitch = 0,
                    }
                end,
            },
        }

        local EventBus = require "PsychopatzCore/Events/PC_EventBus"
        local Message = require "PsychopatzCore/Conversation/PsychopatzConversationMessage"
        local Client = require "PsychopatzCore/Conversation/PsychopatzSocialFlavorClient"
        -- Native shared composition loads the production response registry before
        -- client presentation; the standalone fixture must honor that contract.
        require "PNC/ConvoEngine/Dialogue/ResponseCatalog"
        local Reactions = require "PNC/ConvoEngine/Social/Reaction"
        local Presentation = require "PNC/Conversation/PNC_SemanticSpeechPresentation"
        local Diary = PNC.Conversation.Diary
        local received
        EventBus.subscribe(Message.EVENT_TYPE, function(message)
            received = message
        end, "presentation-message-test")

        local function semanticFlavor(eventID, eventType, context)
            context = context or {}
            context.eventType = eventType
            context.npcID = context.npcID or "npc-one"
            context.socialRole = context.socialRole or "neutral"
            local semantic = Reactions.Resolve({
                eventID = eventID,
                eventType = eventType,
                npcID = context.npcID,
                context = context,
            })
            T.truthy(semantic, "semantic event realization is available: " .. eventType)
            T.truthy(semantic.fallback, "semantic event has selected wording: " .. eventType)
            return {
                eventID = eventID,
                eventType = eventType,
                family = "semantic_event",
                npcID = context.npcID,
                socialRole = context.socialRole,
                llmEligible = false,
                semanticOwned = true,
                resolvedText = semantic.fallback,
                responsePlanID = semantic.responsePlanID,
                realizationFamily = semantic.realizationFamily,
                realizationID = semantic.realizationID,
                factRefs = semantic.groundedFactRefs,
                offerIDs = semantic.offerIDs,
                context = context,
                source = {
                    kind = "semantic_speech",
                    channel = "social_event",
                    eventType = eventType,
                },
            }
        end

        Client.Reset()
        local accepted = Presentation.Receive(semanticFlavor(
            "social:event:one",
            "zombie_kill_witnessed"
        ), {
            npcID = "npc-one",
            state = "neutral",
        }, {
            relationshipBefore = { state = "neutral" },
        })
        T.truthy(accepted, "Hoomans adapter accepts a social event")
        Client.Pump(now)
        T.truthy(received, "adapter reaches the Core message bus")
        T.equal(received.speakerID, "npc-one", "adapter preserves NPC identity")
        T.equal(received.speakerName, "Mara", "adapter resolves NPC display name")
        T.truthy(received.text ~= "", "adapter resolves relationship-aware text")
        T.equal(received.source.kind, "semantic_speech",
            "event delivery preserves semantic speech ownership")
        T.equal(received.source.eventType, "zombie_kill_witnessed",
            "event delivery preserves the typed semantic event")
        local entries = Diary.Get("npc-one")
        T.equal(#entries, 1, "adapter records the delivered flavor in the diary")
        T.equal(entries[1].kind, "social_flavor", "diary identifies reusable flavor")
        T.equal(entries[1].eventID, "social:event:one", "diary preserves event identity")

        Client.Reset()
        local diaryCountBeforeInteraction = #Diary.Get("npc-one")
        T.truthy(Client.Enqueue({
            eventID = "emote:event:player",
            text = "Let's camp here.",
            family = "emote_interaction",
            priority = 100,
            weight = 100,
            speakerID = "tester",
            speakerKind = "player",
            source = { kind = "emote_interaction" },
        }), "interaction line enters the shared queue")
        Client.Pump(now)
        T.equal(#Diary.Get("npc-one"), diaryCountBeforeInteraction,
            "ambient presentation ignores queued player interaction lines")

        Client.Reset()
        received = nil
        local teammateAccepted = Presentation.Receive(semanticFlavor(
            "social:event:teammate",
            "witnessed_teammate_hurt",
            { victimNPCID = "npc-two" }
        ), {
            npcID = "npc-one",
            state = "neutral",
        }, {
            relationshipBefore = { state = "neutral" },
        })
        T.truthy(teammateAccepted, "teammate flavor is accepted")
        Client.Pump(now)
        T.truthy(received, "teammate flavor reaches the Core message bus")
        T.equal(received.source.kind, "semantic_speech",
            "teammate delivery preserves semantic speech ownership")
        T.equal(received.source.eventType, "witnessed_teammate_hurt",
            "teammate delivery preserves its typed semantic event")

        local capturedBinding
        local capturedSpeechMessage
        Client.SetLLMProvider(function(item, complete)
            capturedBinding = item.context and item.context.voiceBinding
            if item.context and item.context.eventType == "player_spoke" then
                capturedSpeechMessage = item.context.playerMessage
            end
            complete("Stay close.", { ttsManaged = true })
            return true
        end)
        Client.Reset()
        local voiceFlavor = semanticFlavor(
            "social:event:voice-binding",
            "zombie_kill_witnessed"
        )
        voiceFlavor.llmEligible = true
        local llmAccepted = Presentation.Receive(voiceFlavor, {
            npcID = "npc-one",
            state = "neutral",
        }, {
            relationshipBefore = { state = "neutral" },
        })
        T.truthy(llmAccepted, "voice-bound flavor is accepted")
        Client.Pump(now)
        T.truthy(capturedBinding, "ambient flavor resolves an NPC voice binding")
        T.equal(capturedBinding.slot, "VoiceFemale:0",
            "ambient flavor preserves the reusable voice slot")

        Client.Reset()
        received = nil
        local speechAccepted = Presentation.ReceivePlayerSpeech(
            getSpecificPlayer(),
            "The road is clear.",
            { targets = { { id = "npc-one", name = "Mara" } } }
        )
        T.truthy(speechAccepted, "player speech enters local social flavor")
        Client.Pump(now)
        T.equal(capturedSpeechMessage, "The road is clear.",
            "PBrainZ receives the raw player speech context")
        T.truthy(received, "player speech reaction reaches the Core message bus")
        T.equal(received.speakerID, "npc-one",
            "player speech reaction is voiced by the colonist")
        Client.SetLLMProvider(nil)

        EventBus.clearOwner("presentation-message-test")
    end)

    T.test("semantic_speech_transport_boundary", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "server" },
            { "ProjectHoomans", "client" },
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "common_lua" },
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "common_client" },
        })

        local nowMs = 50000
        local powerGridOn = true
        local elecShutDay = 30
        local waterShutDay = 30
        local tvTurnedOn = true
        local tvCanPower = true
        local worldSquareObjects = {}
        local deliveredBarks = {}
        local worldSoundHandlers = {}
        local ambientSoundHandlers = {}
        local elecChangedHandlers = {}
        local deviceTextHandlers = {}

        isClient = function() return false end
        isServer = function() return true end
        getTimeInMillis = function() return nowMs end
        getTimestampMs = function() return nowMs end
        getCurrentSaveName = function() return "d3-transport-boundary-smoke" end
        getText = function(k) return k end
        getTextOrNull = function() return nil end
        getGameTime = function()
            return {
                getWorldAgeDaysSinceBegin = function() return 14.2 end,
                getWorldAgeHours = function() return 14.2 * 24 end,
                getTimeOfDay = function() return 15 end,
            }
        end
        getClimateManager = function()
            return {
                isRaining = function() return false end,
                getRainIntensity = function() return 0 end,
                getFogIntensity = function() return 0 end,
                isSnowing = function() return false end,
                getTemperature = function() return 19 end,
            }
        end
        getSandboxOptions = function()
            return {
                doesPowerGridExist = function() return powerGridOn end,
                getElecShutModifier = function() return elecShutDay end,
                getWaterShutModifier = function() return waterShutDay end,
            }
        end
        getWorld = function()
            return { isHydroPowerOn = function() return powerGridOn end }
        end
        getCell = function()
            return {
                getGridSquare = function(_, x, y, z)
                    local key = tostring(x) .. ":" .. tostring(y) .. ":" .. tostring(z)
                    local objs = worldSquareObjects[key] or {}
                    return {
                        getRoom = function() return nil end,
                        getObjects = function()
                            return {
                                size = function() return #objs end,
                                get = function(_, idx) return objs[idx + 1] end,
                            }
                        end,
                    }
                end,
            }
        end
        ZomboidRadio = {
            getInstance = function()
                return { getChannelName = function() return "Life and Living TV" end }
            end,
        }
        instanceof = function(obj, className)
            return type(obj) == "table" and obj._class == className
        end

        Events = {
            OnWorldSound = { Add = function(fn) worldSoundHandlers[#worldSoundHandlers + 1] = fn end },
            OnAmbientSound = { Add = function(fn) ambientSoundHandlers[#ambientSoundHandlers + 1] = fn end },
            OnElectricityChanged = { Add = function(fn) elecChangedHandlers[#elecChangedHandlers + 1] = fn end },
            OnDeviceText = { Add = function(fn) deviceTextHandlers[#deviceTextHandlers + 1] = fn end },
            OnTick = { Add = function() end },
            OnResetLua = { Add = function() end },
        }

        PsychopatzCore = PsychopatzCore or {}
        PsychopatzCore.RuntimeRole = { AllowsServerCode = function() return true end }

        local playerObj = {
            getX = function() return 10 end,
            getY = function() return 10 end,
            getZ = function() return 0 end,
            getOnlineID = function() return 1 end,
            getUsername = function() return "Pat" end,
            getDisplayName = function() return "Pat" end,
            getDescriptor = function()
                return {
                    getForename = function() return "Pat" end,
                    getSurname = function() return "Tester" end,
                }
            end,
        }
        getSpecificPlayer = function() return playerObj end

        local npcA = {
            id = "npc_d3_1", name = "Sammie", fullName = "Sammie Patz",
            tacticalClass = "friendly", factionID = "survivors",
            x = 10, y = 10, z = 0, alive = true, presenceState = "live", runtime = {},
        }
        local npcB = {
            id = "npc_d3_2", name = "Adrienne", fullName = "Adrienne Patz",
            tacticalClass = "friendly", factionID = "survivors",
            x = 11, y = 10, z = 0, alive = true, presenceState = "live", runtime = {},
        }
        local npcStore = { [npcA.id] = npcA, [npcB.id] = npcB }

        PNC = {
            Const = {
                MODULE = "ProjectHoomans",
                CMD_CONVERSATION_RELATIONSHIP = "ConversationRelationship",
                CMD_SEMANTIC_SCENE_SPEECH = "SemanticSceneSpeech",
                ZOMBIE_TARGET_RADIUS = 16,
                ALLY_WARNING_RADIUS = 16,
                TACTICAL_CLASS_HOSTILE = "hostile",
                PRESENCE_LIVE = "live",
            },
            Core = {
                Now = function() return nowMs end,
                ForEachPlayer = function(cb) cb(playerObj) end,
                DistanceSq = function(x1, y1, x2, y2)
                    local dx, dy = (x2 or 0) - (x1 or 0), (y2 or 0) - (y1 or 0)
                    return dx * dx + dy * dy
                end,
            },
            EntityRef = { ForNPC = function(id) return "npc:" .. tostring(id) end },
            Factions = {
                GetFactionID = function(rec) return rec.factionID end,
                AreAllied = function(f1, f2) return f1 == f2 end,
            },
            Relationships = {
                AreNPCsEnemies = function(a, b) return a.tacticalClass ~= b.tacticalClass end,
            },
            SecondaryChannel = { RequestBark = function() end },
            PerceptionService = {
                GetProfile = function() return { id = "default", hearingRange = 36, tactical = false } end,
            },
            Perception = {
                CanSeeWorldObject = function() return true end,
                GetTeamKey = function(rec) return rec.factionID or "survivors" end,
                AreWarningAllies = function(a, b) return a.id ~= b.id end,
                GetActiveSkirmish = function() return nil end,
                PublishAllyThreatWarning = function(caller, target, opts)
                    return {
                        emitted = true,
                        descriptor = {
                            kind = target.kind or "zombie",
                            semanticClass = "zombie",
                            enemyType = "zombie",
                            enemyCount = 1,
                            x = target.x or 14,
                            y = target.y or 10,
                            z = target.z or 0,
                        },
                        notified = {
                            { record = npcB, canEngage = true },
                        },
                    }
                end,
                CanAllyEngageThreat = function() return true, { _id = "z-1" } end,
                ResetAllyThreatWarnings = function() end,
            },
            Registry = {
                Data = npcStore,
                Get = function(id) return npcStore[tostring(id)] end,
                GetLiveZombie = function()
                    return {
                        isFemale = function() return true end,
                        getModData = function() return { PNC_UUID = npcA.id } end,
                    }
                end,
            },
            SpatialIndex = {
                QueryNPCs = function()
                    local out = {}
                    for _, rec in pairs(npcStore) do out[#out + 1] = rec end
                    return out
                end,
            },
            Network = {
                ClientState = {
                    playerContext = { characterUUID = "player-one" },
                    playerNameKnowledge = { [npcA.id] = true, [npcB.id] = true },
                    snapshots = {
                        [npcA.id] = { id = npcA.id, name = "Sammie", identitySeed = 11, isFemale = true },
                        [npcB.id] = { id = npcB.id, name = "Adrienne", identitySeed = 22, isFemale = true },
                    },
                },
                SendConversationRelationshipForNPC = function(_, npcID, eventType, payload)
                    deliveredBarks[#deliveredBarks + 1] = {
                        npcID = tostring(npcID),
                        eventType = tostring(eventType),
                        payload = payload,
                        ambientFlavor = payload and payload.ambientFlavor or nil,
                    }
                    return true
                end,
            },
            NPCIdentityPresentation = {
                GetName = function(value) return value.name or value.id end,
            },
        }

        T.load("PsychopatzCore", "common", "PsychopatzCore/Spatial/PsychopatzSpatialRelation.lua")
        T.load("PsychopatzCore", "common", "PsychopatzCore/Semantics/PsychopatzSemantic.lua")
        T.load("PsychopatzCore", "common", "PsychopatzCore/ConvoEngine/DialogueState.lua")
        T.load("PsychopatzCore", "common", "PsychopatzCore/ConvoEngine/DialogueRouter.lua")
        T.load("ProjectHoomans", "common_lua", "PNC/ConvoEngine/Registry.lua")
        T.load("ProjectHoomans", "shared", "PNC/ConvoEngine/Dialogue/ResponseCatalog.lua")
        T.load("ProjectHoomans", "shared", "PNC/ConvoEngine/SpeechRealization.lua")
        require("PNC/ConvoEngine/ConvoDSL/ConvoDSL").EnsureActiveLanguage()
        require("PNC/ConvoEngine/ConvoDSL/ConvoDSL").EnsureActiveLanguage()
        T.load("ProjectHoomans", "shared", "PNC/ConvoEngine/Social/Reaction.lua")
        T.load("ProjectHoomans", "shared", "PNC/ConvoEngine/CombatBanterArbiter.lua")

        local Arbiter = PNC.ConvoEngine.CombatBanterArbiter
        Arbiter.ResetRuntime()

        -- Load domain-neutral transport and DialogueBeats WITHOUT loading CombatTargetCallouts!
        local SpeechTransport = T.load("ProjectHoomans", "server", "PNC/Semantics/PNC_SemanticSpeechTransport.lua")
        T.load("ProjectHoomans", "server", "PNC/Semantics/PNC_SemanticBeatContext.lua")
        local Beats = T.load("ProjectHoomans", "server", "PNC/Semantics/PNC_SemanticDialogueBeats.lua")

        T.falsy(PNC.Semantics.CombatTargetCallouts,
            "1. DialogueBeats loads cleanly with zero CombatTargetCallouts dependency")

        -- 1. Non-combat beats (weather, house alarm, utility, TV, social) via SpeechTransport
        Beats.ResetRuntime()
        Arbiter.ResetRuntime()

        local function assertNonCombatBark(entry, expectedTopic, expectedChannel, label)
            local af = entry.ambientFlavor
            T.truthy(af, label .. " has ambientFlavor")
            T.equal(af.lane, "beat", label .. " uses lane='beat'")
            T.truthy(af.threadID and af.threadID ~= "", label .. " has threadID")
            T.equal(af.sceneID, nil, label .. " has no sceneID")
            T.equal(af.topic, expectedTopic, label .. " topic=" .. expectedTopic)
            T.equal(af.source.channel, expectedChannel, label .. " channel=" .. expectedChannel)
            T.truthy(af.topic ~= "combat", label .. " never stamps topic='combat'")
            T.truthy(af.source.channel ~= "combat", label .. " never stamps channel='combat'")
            T.falsy(string.find(tostring(entry.eventType), "combat_ally_warn", 1, true),
                label .. " has no combat_ally_warn eventID")
        end

        -- Weather rain beat (open + reply)
        local rainOk = Beats.Emit("environment.weather_changed", {
            weather = "rain", previous = "clear", anchor = npcA, partner = npcB,
        }, nowMs)
        T.truthy(rainOk, "1a. weather_rain emits without CombatTargetCallouts")
        T.equal(#deliveredBarks, 1, "1a. weather_rain opening delivered")
        assertNonCombatBark(deliveredBarks[1], "weather", "weather", "weather_rain open")
        T.equal(deliveredBarks[1].eventType, "world_weather_beat", "1a. weather_rain uses world_weather_beat")

        nowMs = nowMs + 1000
        Beats.Pump(nowMs)
        T.equal(#deliveredBarks, 2, "1a. weather_rain reply delivered on Pump")
        assertNonCombatBark(deliveredBarks[2], "weather", "weather", "weather_rain reply")
        T.contains(deliveredBarks[2].ambientFlavor.text, "Sammie", "1a. weather_rain reply addresses Sammie")

        -- House alarm beat
        nowMs = nowMs + 5000
        worldSoundHandlers[1](12, 11, 0, 100, 100, { _class = "Alarm" })
        T.equal(#deliveredBarks, 3, "1b. house_alarm opening delivered")
        assertNonCombatBark(deliveredBarks[3], "world_event", "world", "house_alarm")

        -- Utility shutoff beat
        nowMs = nowMs + 10000
        powerGridOn = false
        elecShutDay = 14
        PNC.Semantics.BeatContext.GetWorldUtilities(nowMs, true)
        Beats.CheckUtilities(nowMs)
        T.equal(#deliveredBarks, 4, "1c. utility shutoff beat delivered")
        assertNonCombatBark(deliveredBarks[4], "world_event", "world", "power_shutoff")

        -- TV beat
        nowMs = nowMs + 10000
        local tvObj = {
            _class = "IsoTelevision",
            getX = function() return 11 end,
            getY = function() return 10 end,
            getZ = function() return 0 end,
            getDeviceData = function()
                return {
                    getIsTelevision = function() return true end,
                    getIsTurnedOn = function() return true end,
                    canBePoweredHere = function() return true end,
                    getChannel = function() return 203 end,
                    getMediaData = function() return { getTitleEN = function() return "Woodcraft" end } end,
                }
            end,
        }
        deviceTextHandlers[1]("guid-tv-1", "show", 11, 10, 0, "Welcome to Woodcraft!", tvObj)
        T.equal(#deliveredBarks, 5, "1d. television beat delivered")
        assertNonCombatBark(deliveredBarks[5], "skill_show", "world", "television")

        -- Direct domain-neutral social delivery with tts=false
        nowMs = nowMs + 5000
        local socialSent = SpeechTransport.Deliver(npcA, nowMs, {
            eventType = "social_chat_beat",
            eventRef = "social:test:1",
            domain = "social",
            topic = "social",
            channel = "social",
            lane = "beat",
            threadID = "beat:social:1",
            priority = 45,
            tts = false,
            text = "Quiet night out here.",
        })
        T.equal(socialSent, 1, "1e. direct SpeechTransport.Deliver delivers social beat")
        assertNonCombatBark(deliveredBarks[6], "social", "social", "direct social")
        T.equal(deliveredBarks[6].ambientFlavor.presentationState.tts, false, "1e. tts=false preserved")
        T.equal(#Arbiter.Decisions, 0,
            "1f. non-combat beats never invoke CombatBanterArbiter")

        -- 2. CombatTargetCallouts works as a combat adopter of SpeechTransport
        T.load("ProjectHoomans", "shared", "PNC/Core/Compatibility/PNC_Compatibility_API.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Compatibility/PNC_Compatibility_Targeting.lua")
        local Callouts = T.load("ProjectHoomans", "server", "PNC/Semantics/PNC_SemanticCombatTargetCallouts.lua")

        nowMs = nowMs + 10000
        local beforeCombat = #deliveredBarks
        local okCombat = Callouts.OnTargetChanged({
            target = { kind = "zombie", zombieId = "z-d3-1", x = 14, y = 10, z = 0 },
            at = nowMs,
        }, npcA)
        T.truthy(okCombat, "2. CombatTargetCallouts emits through SpeechTransport")
        T.equal(#deliveredBarks, beforeCombat + 1, "2. combat opening bark delivered")
        local combatFlavor = deliveredBarks[#deliveredBarks].ambientFlavor
        T.equal(combatFlavor.topic, "combat", "2. combat adopter sets topic='combat'")
        T.equal(combatFlavor.source.channel, "combat", "2. combat adopter sets channel='combat'")
        T.equal(combatFlavor.lane, "beat", "2. combat callout stays on lane='beat'")
        T.truthy(#Arbiter.Decisions > 0, "2. combat adopter invokes CombatBanterArbiter")

        nowMs = nowMs + 800
        Callouts.PumpPendingReplies(nowMs)
        T.equal(#deliveredBarks, beforeCombat + 2, "2. combat ally reply delivers via SpeechTransport")
        T.equal(deliveredBarks[#deliveredBarks].ambientFlavor.topic, "combat", "2. combat reply sets topic='combat'")

        -- 3. Bounded thread cleanup (death / leave / expiry / cap) in DialogueBeats
        Beats.ResetRuntime()
        deliveredBarks = {}
        nowMs = 200000

        -- 3a. Death cleanup
        Beats.StartThread({
            threadID = "beat:death:1",
            replies = {
                { speaker = npcB, addressee = npcA, eventType = "world_weather_beat", poolID = "semantic.world.weather.rain", role = "weather_rain_reply", delayMs = 500, ttlMs = 4000 },
            },
        }, nowMs)
        T.equal(Beats.GetThreadSnapshot().pendingCount, 1, "3a. reply queued before death")
        npcB.alive = false
        nowMs = nowMs + 600
        local firedDead = Beats.Pump(nowMs)
        T.equal(firedDead, 0, "3a. dead speaker reply does not fire")
        T.equal(Beats.GetThreadSnapshot().pendingCount, 0, "3a. dead speaker turn pruned")
        T.equal(Beats.GetThreadSnapshot().activeThreadCount, 0, "3a. dead thread removed")
        npcB.alive = true

        -- 3b. Leave cleanup (registry removal)
        Beats.StartThread({
            threadID = "beat:leave:1",
            replies = {
                { speaker = npcB, addressee = npcA, eventType = "world_weather_beat", poolID = "semantic.world.weather.rain", role = "weather_rain_reply", delayMs = 500, ttlMs = 4000 },
            },
        }, nowMs)
        npcStore[npcB.id] = nil
        nowMs = nowMs + 200 -- even before dueAt!
        Beats.Pump(nowMs)
        T.equal(Beats.GetThreadSnapshot().pendingCount, 0, "3b. left speaker turn pruned before dueAt")
        T.equal(Beats.GetThreadSnapshot().activeThreadCount, 0, "3b. left thread removed")
        npcStore[npcB.id] = npcB

        -- 3c. Explicit OnActorUnavailable cleanup
        Beats.StartThread({
            threadID = "beat:unavail:1",
            replies = {
                { speaker = npcB, addressee = npcA, eventType = "world_weather_beat", poolID = "semantic.world.weather.rain", role = "weather_rain_reply", delayMs = 500, ttlMs = 4000 },
            },
        }, nowMs)
        local cancelledCount = Beats.OnActorUnavailable(npcA.id)
        T.equal(cancelledCount, 1, "3c. OnActorUnavailable cancels thread turn for departed addressee")
        T.equal(Beats.GetThreadSnapshot().pendingCount, 0, "3c. pending queue empty after OnActorUnavailable")

        -- 3d. Expiry cleanup
        Beats.StartThread({
            threadID = "beat:expire:1",
            replies = {
                { speaker = npcB, addressee = npcA, eventType = "world_weather_beat", poolID = "semantic.world.weather.rain", role = "weather_rain_reply", delayMs = 500, ttlMs = 1500 },
            },
        }, nowMs)
        nowMs = nowMs + 2000
        local firedExpired = Beats.Pump(nowMs)
        T.equal(firedExpired, 0, "3d. expired reply does not fire")
        T.equal(Beats.GetThreadSnapshot().pendingCount, 0, "3d. expired turn pruned")
        T.equal(Beats.GetThreadSnapshot().activeThreadCount, 0, "3d. expired thread pruned")

        -- 3e. Bounded queue & thread cap (<= 32)
        for idx = 1, 40 do
            Beats.StartThread({
                threadID = "beat:cap:" .. tostring(idx),
                replies = {
                    { speaker = npcB, addressee = npcA, eventType = "world_weather_beat", poolID = "semantic.world.weather.rain", role = "weather_rain_reply", delayMs = 5000, ttlMs = 10000 },
                },
            }, nowMs)
        end
        local capSnap = Beats.GetThreadSnapshot()
        T.truthy(capSnap.pendingCount <= 32, "3e. pending turns bounded <= 32")
        T.truthy(capSnap.activeThreadCount <= 32, "3e. active threads bounded <= 32")
        Beats.ResetRuntime()

        -- 4. Interactive Scene sceneID priority floor beats ordinary transient barks + VoiceGateway keeps sceneID
        isServer = function() return false end
        isClient = function() return true end
        local EventBus = require "PsychopatzCore/Events/PC_EventBus"
        local Message = require "PsychopatzCore/Conversation/PsychopatzConversationMessage"
        local FlavorClient = require "PsychopatzCore/Conversation/PsychopatzSocialFlavorClient"
        T.load("ProjectHoomans", "client", "PNC/Conversation/PNC_SemanticSpeechPresentation.lua")
        local ScenePresentation = T.load("ProjectHoomans", "client", "PNC/Conversation/PNC_SemanticInteractionScenePresentation.lua")

        local voicePackets = {}
        PsychopatzCore.Bridge = {
            lifecycle = "READY",
            RegisterPacketChannel = function() return true end,
            SetPacketSnapshot = function() return true end,
            PublishPacket = function(_, _, packet)
                voicePackets[#voicePackets + 1] = packet
                return true, #voicePackets
            end,
            RegisterCommand = function() return true end,
        }
        PsychopatzCore.Audio = { IsPlayerSpeechEnabled = function() return false end }
        T.load("PsychopatzCore", "common", "PsychopatzCore/Voice/PsychopatzVoiceGateway.lua")
        T.load("ProjectHoomans", "client", "PNC/Integrations/PNC_VoiceGateway.lua")

        local publishedMsgs = {}
        EventBus.subscribe(Message.EVENT_TYPE, function(msg)
            publishedMsgs[#publishedMsgs + 1] = msg
        end, "d3-scene-priority-test")

        FlavorClient.Reset()
        nowMs = 300000

        -- Seed floor with one short bark so subsequent enqueues wait in queue together
        T.truthy(PNC.SemanticSpeechPresentation.Receive({
            eventID = "beat:floor:seed",
            eventRef = "beat:floor:seed",
            eventType = "world_weather_beat",
            family = "environment_weather_rain",
            lane = "beat",
            threadID = "beat:seed",
            npcID = npcA.id,
            semanticOwned = true,
            text = "Seed floor line.",
            priority = 30,
            holdMs = 500,
            respectShortHold = true,
            pumpImmediately = true,
            source = { kind = "semantic_speech", channel = "weather", lane = "beat" },
        }), "4. seed beat accepted")
        T.equal(#publishedMsgs, 1, "4. seed beat occupies floor briefly")

        -- Now enqueue an ordinary transient bark (priority 62) AND an interactive Scene turn
        nowMs = nowMs + 100
        T.truthy(PNC.SemanticSpeechPresentation.Receive({
            eventID = "beat:bark:normal",
            eventRef = "beat:bark:normal",
            eventType = "combat_ally_warn_callout",
            family = "combat_target_acquired",
            lane = "beat",
            threadID = "beat:bark:1",
            npcID = npcB.id,
            semanticOwned = true,
            text = "Ordinary transient bark.",
            priority = 62,
            cooldowns = { familyMs = 0, speakerMs = 0, ambientMs = 0, mergeWindowMs = 0 },
            source = { kind = "semantic_speech", channel = "combat", lane = "beat" },
        }), "4. transient bark queued")

        local okScenePres, scenePresReason = ScenePresentation.Receive({
            kind = "semantic_scene_speech",
            sceneID = "scene:conv:42",
            eventID = "scene:conv:42:turn:1",
            sequence = 1,
            speakerID = npcA.id,
            recipientID = "player-one",
            audienceRole = "recipient",
            observerOnly = false,
            act = "ASK",
            topic = "CAMP",
            text = "Do you want me on watch tonight?",
        })
        T.truthy(okScenePres, scenePresReason or "4. scene speech accepted")
        -- Clear floor so Pump selects by priority from queue (scene=80 > bark=62)
        nowMs = nowMs + 10000
        FlavorClient.Pump(nowMs)
        T.equal(#publishedMsgs, 2, "4. Pump delivers next highest-priority message")
        local sceneMsg = publishedMsgs[2]
        T.equal(sceneMsg.text, "Do you want me on watch tonight?",
            "4. interactive Scene priority (80) beats ordinary transient bark (62)")
        T.equal(sceneMsg.conversationID, "scene:conv:42",
            "4. interactive Scene preserves sceneID as conversationID (not ambient_floor)")
        T.equal(sceneMsg.source.lane, "scene", "4. Scene message preserves lane='scene'")
        T.equal(sceneMsg.source.sceneID, "scene:conv:42", "4. Scene message preserves source.sceneID")
        T.equal(sceneMsg.source.threadID, nil, "4. Scene message does not collide with beat threadID")

        -- Verify voice gateway packet preserves conversation_id = sceneID and speech.priority >= 80
        local lastVoice = voicePackets[#voicePackets]
        T.truthy(lastVoice, "4. VoiceGateway published packet for Scene message")
        T.equal(lastVoice.conversation_id, "scene:conv:42",
            "4. VoiceGateway does not collapse sceneID into ambient_floor")
        T.truthy(lastVoice.speech and tonumber(lastVoice.speech.priority) >= 80,
            "4. VoiceGateway preserves Scene speech priority >= 80")

        -- 5. Beat-to-scene handoff transitions cleanly without threadID/sceneID collision
        isServer = function() return true end
        isClient = function() return false end
        local Providers = T.load("ProjectHoomans", "shared", "PNC/ConvoEngine/Interaction/Providers.lua")
        local SceneRuntime = T.load("ProjectHoomans", "shared", "PNC/ConvoEngine/Interaction/SceneRuntime.lua")
        local SceneTransport = T.load("ProjectHoomans", "shared", "PNC/ConvoEngine/Interaction/SceneTransport.lua")

        Providers.RegisterActorAdapter({
            id = "d3.test.npc_adapter",
            priority = 99,
            CanAdapt = function(actor) return type(actor) == "table" and actor.id ~= nil end,
            ProjectActor = function(actor)
                return {
                    id = tostring(actor.id or "player-one"),
                    capabilities = { speech = true, emote = true },
                    disposition = { sociability = 0.7, empathy = 0.6, confidence = 0.5 },
                    condition = { panic = 0 },
                    activity = { currentTask = "idle", idle = true },
                    traits = {},
                }
            end,
            ProjectRelationship = function() return { familiarity = 2, approval = 5, trust = 3 } end,
            ProjectKnowledge = function() return { available = true, factRefs = {} } end,
        })
        SceneRuntime.ResetForTests()
        Beats.ResetRuntime()
        powerGridOn = true
        elecShutDay = 30
        waterShutDay = 30
        deliveredBarks = {}

        local handoffThreadID = "world:alarm:handoff:1"
        Beats.StartThread({
            threadID = handoffThreadID,
            opening = {
                speaker = npcA, addressee = npcB, eventType = "world_event_beat",
                poolID = "semantic.world.alarm.react", domain = "world", topic = "world_event",
                channel = "world", role = "house_alarm_open",
            },
            replies = {
                {
                    speaker = npcB, addressee = npcA, eventType = "world_event_beat",
                    poolID = "semantic.world.alarm.react", domain = "world", topic = "world_event",
                    channel = "world", role = "house_alarm_reply", delayMs = 900, ttlMs = 6000,
                },
            },
        }, nowMs)
        T.equal(Beats.GetThreadSnapshot().pendingCount, 1, "5. beat thread has pending reply before handoff")

        -- Even if a caller passes id=handoffThreadID, HandoffToScene prevents threadID/sceneID collision
        local handedScene, handedSceneID, handoffMeta = Beats.HandoffToScene(handoffThreadID, {
            id = handoffThreadID,
            topic = "ALARM",
            perceived = true,
            playerParticipant = true,
            participants = {
                { id = npcA.id, actor = npcA, kind = "npc" },
                { id = "player-one", actor = playerObj, isPlayer = true, kind = "player" },
            },
        })
        T.truthy(handedScene, tostring(handedSceneID) or "5. Beats.HandoffToScene opens interactive Scene via SceneRuntime")
        T.truthy(handedSceneID ~= handoffThreadID, "5. handoff prevents threadID/sceneID collision")
        T.equal(handoffMeta.cancelledTurns, 1, "5. handoff cancels remaining transient beat turns")
        T.equal(Beats.GetThreadSnapshot().pendingCount, 0, "5. pending beat queue cleared on handoff")

        -- Advancing time past reply delay must NOT fire the cancelled transient beat reply
        local countBeforePump = #deliveredBarks
        nowMs = nowMs + 2000
        Beats.Pump(nowMs)
        T.equal(#deliveredBarks, countBeforePump, "5. cancelled beat reply stays silent after handoff")

        -- Scene transport packet routes to ScenePresentation without colliding with beat threadID
        local sentScenePackets = {}
        PNC.Network.SendToPlayer = function(_, command, packet)
            sentScenePackets[#sentScenePackets + 1] = { command = command, packet = packet }
            return true
        end
        local syntheticResult = {
            semanticHistoryEvent = {
                sequence = 1,
                targetActorID = npcA.id,
                sourceActorID = "player-one",
            },
            interactionPlan = {
                behaviorID = "behavior.d3.handoff_ack",
                dialogueAct = "ASK",
                topic = "ALARM",
                groundedFactRefs = {},
                groundedEventRefs = {},
            },
            presentation = {
                speech = {
                    fallback = "We need to sweep the perimeter now.",
                    realizationFamily = "alarm",
                    phraseID = "alarm.sweep.1",
                },
            },
            continuation = { mode = "wait", targetID = "player-one", expectedResponse = "semantic" },
        }
        local deliveredSceneCount = SceneTransport.Deliver(handedScene, syntheticResult, {
            { player = playerObj, actorID = "player-one", role = "recipient" },
        })
        T.equal(deliveredSceneCount, 1, "5. SceneTransport delivers interactive Scene turn")

        isServer = function() return false end
        isClient = function() return true end
        nowMs = nowMs + 10000
        local beforeSceneDeliver = #publishedMsgs
        local okDeliveredScene = ScenePresentation.Receive(sentScenePackets[1].packet)
        T.truthy(okDeliveredScene, "5. ScenePresentation accepts handed-off Scene packet")
        T.equal(#publishedMsgs, beforeSceneDeliver + 1, "5. handed-off Scene turn publishes cleanly")
        T.equal(publishedMsgs[#publishedMsgs].conversationID, handedSceneID,
            "5. handed-off Scene turn uses sceneID as conversationID")
        T.equal(publishedMsgs[#publishedMsgs].source.sceneID, handedSceneID,
            "5. handed-off Scene turn preserves source.sceneID")
        T.equal(publishedMsgs[#publishedMsgs].source.threadID, nil,
            "5. handed-off Scene turn has nil threadID")
    end)

    T.test("semantic_speech_transport", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
        })

        local received
        isServer = function() return false end
        triggerEvent = function(_, _, _, payload) received = payload end

        PNC = {
            Network = { Internal = {} },
            Core = { Now = function() return 1234 end },
            Const = {
                MODULE = "ProjectHoomans",
                CMD_CONVERSATION_RELATIONSHIP = "ConversationRelationship",
            },
        }

        T.load("ProjectHoomans", "shared",
            "PNC/Core/Networking/PNC_Network_Server/PNC_Network_Server_DebugPayloads.lua")
        local Network = PNC.Network
        local flavor = {
            speechEventID = "semantic.combat.reaction.threat",
            eventType = "zombie_kill_witnessed",
            priority = 35,
        }
        Network.SendConversationRelationship(
            nil,
            { npcID = "npc-one", approval = 3 },
            "zombie_kill_witnessed",
            {
                npcID = "npc-one",
                ambientFlavor = flavor,
                relationshipDelta = { approval = 2 },
            }
        )
        T.truthy(received, "SP transport emits a local relationship packet")
        T.equal(received.ambientFlavor.speechEventID,
            "semantic.combat.reaction.threat",
            "relationship transport preserves the flavor hint")
        T.equal(received.relationshipDelta.approval, 2,
            "relationship transport preserves authoritative delta")
    end)

    T.test("semantic_state_response", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PsychopatzCore = {}
        PNC = {}

        local Semantic = T.load(
            "PsychopatzCore",
            "common",
            "PsychopatzCore/Semantics/PsychopatzSemantic.lua"
        )
        T.load("PsychopatzCore", "common", "PsychopatzCore/ConvoEngine/DialogueState.lua")
        T.load("PsychopatzCore", "common", "PsychopatzCore/ConvoEngine/DialogueRouter.lua")
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Semantics/PNC_SemanticCatalog.lua"
        )
        local Policy = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Dialogue/Policy.lua"
        )
        local Router = PsychopatzCore.ConvoEngine.DialogueRouter

        local router = Router.New({
            stateSpec = { maxEvents = 4 },
            parser = Semantic.Parser.Parse,
            policy = Policy,
            context = {
                llmEnabled = false,
                identityState = "known",
                npcName = "Mara Hale",
                npcFullName = "Mara Hale",
            },
        })

        local request = router:Process(
            "Can you bring me some water?",
            nil,
            { timestamp = 100 }
        )
        T.equal(request.decision.branch, "REQUEST_ACKNOWLEDGED",
            "request keeps its deterministic semantic branch")

        local accepted = router:Preview("Sure", nil, { timestamp = 200 })
        T.equal(accepted.decision.branch, "SOCIAL_ACKNOWLEDGED",
            "acceptance is evaluated as a social act")
        T.truthy(string.find(accepted.decision.response.fallback or "", "started", 1, true)
            or string.find(accepted.decision.response.fallback or "", "take care", 1, true),
            "acceptance responds to the pending request")
        T.equal(router:Snapshot().sequence, 1,
            "previewing a response does not record a second event")

        local acceptedResult = router:Process("Sure", nil, { timestamp = 250 })
        T.truthy(string.find(acceptedResult.decision.response.fallback or "", "started", 1, true)
            or string.find(acceptedResult.decision.response.fallback or "", "take care", 1, true),
            "recorded acceptance composes before completing the request")
        T.equal(router:Snapshot().pendingRequest, nil,
            "recorded acceptance completes the pending request")

        local repeatedAccept = router:Preview("Sure", nil, { timestamp = 275 })
        T.equal(repeatedAccept.decision.response.fallback, "All right.",
            "a completed request does not leak into the next turn")

        local thanks = router:Process("Thanks", nil, { timestamp = 300 })
        T.truthy(thanks.decision.response.templateID
            and (string.find(thanks.decision.response.templateID, "thanks", 1, true) ~= nil),
            "thanks receives a generated local social response")
        T.truthy(thanks.decision.response.fallback ~= nil
            and thanks.decision.response.fallback ~= "",
            "thanks response keeps readable fallback text")

        local identity = router:Preview(
            "Who are you?",
            nil,
            { timestamp = 400 }
        )
        T.equal(identity.ir.subject, "IDENTITY",
            "identity question is represented semantically")
        T.truthy(string.find(string.lower(identity.decision.response.fallback or ""),
            "mara", 1, true),
            "known identity response uses authorized conversation context")

        for _, phrase in ipairs({ "what's your name?", "whats your name", "what is your name" }) do
            local result = router:Preview(phrase)
            T.equal(result.ir.subject, "IDENTITY", "name question stays deterministic: " .. phrase)
            T.truthy(result.decision.response and result.decision.response.fallback ~= "",
                "name question has a local response")
        end
        for _, phrase in ipairs({ "what's up?", "whats up", "whatsup" }) do
            local result = router:Preview(phrase)
            T.equal(result.ir.subject, "CONVERSATION_TOPIC", "small talk stays deterministic: " .. phrase)
            T.equal(result.ir.extensions.hubID, "whats_up", "small talk opens the semantic hub")
            T.truthy(result.decision.response and result.decision.response.fallback ~= "",
                "small talk has a local response")
        end
    end)

    T.test("semantic_suggestion_availability", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PsychopatzCore = {
            RuntimeRole = { AllowsSharedCode = function() return true end },
        }
        PNC = { Semantics = {} }

        local Predicates = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Dialogue/SuggestionPredicates.lua"
        )
        local Provider = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Suggestions/CapabilityProvider.lua"
        )

        local function context(baseEstablished)
            return {
                baseEstablished = baseEstablished,
                actorAuthority = {
                    owned = true,
                    companion = true,
                },
                npcState = {
                    activeBehavior = "idle",
                    healthState = "healthy",
                },
            }
        end

        local unavailable = Predicates.Evaluate(
            Provider.Definitions.GO.constraints,
            context(false)
        )
        T.equal(unavailable.status, "rejected",
            "Go Home is rejected when no base has been established")
        T.falsy(unavailable.allowed,
            "Go Home is not executable without a base")
        T.truthy(Provider.Definitions.GO.showWhenUnavailable,
            "Go Home remains visible for an explanatory disabled state")
        T.equal(Provider.Definitions.GO.unavailableReasonCode, "base_required",
            "Go Home exposes a stable availability reason code")

        local available = Predicates.Evaluate(
            Provider.Definitions.GO.constraints,
            context(true)
        )
        T.equal(available.status, "allowed",
            "Go Home becomes eligible after a base is established")
        T.truthy(available.allowed,
            "Go Home is executable when its base gate passes")
    end)

    T.test("semantic_tactical_spatial_language", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PNC = {
            Semantics = {},
            Translation = {
                GetKey = function(_, fallback) return fallback end,
            },
        }
        PsychopatzCore = {}

        require "PsychopatzCore/Spatial/PsychopatzSpatialRelation"
        local Language = require
            "PNC/Semantics/PNC_SemanticTacticalSpatialLanguage"

        local spatial = {
            clockToken = "CLOCK_08",
            relativeSector8 = "REAR_LEFT",
        }

        local clockMode, clockReason = Language.SelectMode({
            affiliation = { role = "guard" },
        }, {}, spatial)
        T.equal(clockMode, "clock", "guard uses clock presentation")
        T.contains(clockReason, "tactical_role", "guard mode has grounded reason")

        local veteranMode = Language.SelectMode({}, {
            traits = { pnc_veteran = true },
        }, spatial)
        T.equal(veteranMode, "clock", "veteran trait uses clock presentation")

        local civilianMode, civilianReason = Language.SelectMode({
            affiliation = { role = "trader" },
        }, { traits = {} }, spatial)
        T.equal(civilianMode, "coarse", "ordinary civilian uses coarse presentation")
        T.equal(civilianReason, "civilian_fallback", "civilian mode reason")

        local clockText, clockTextReason, clockMeta = Language.Decorate(
            "Fight or fall back?", "zombie_group", spatial, "clock"
        )
        T.truthy(clockText, clockTextReason)
        T.contains(clockText, "Zombies, 8 o'clock!",
            "clock callout is composed from canonical phrase plus Core label")
        T.equal(clockMeta.clockToken, "CLOCK_08", "clock metadata retained")

        local coarseText, coarseReason, coarseMeta = Language.Decorate(
            "Fight or fall back?", "zombie_group", spatial, "coarse"
        )
        T.truthy(coarseText, coarseReason)
        T.contains(coarseText, "Zombies behind us, left side!",
            "civilian callout uses same fact as coarse relation")
        T.equal(coarseMeta.relativeSector8, "REAR_LEFT",
            "coarse metadata retained")

        local hostileText = Language.Decorate(
            "", "human_hostile",
            { clockToken = "CLOCK_03", relativeSector8 = "RIGHT" },
            "clock"
        )
        T.contains(hostileText, "Hostiles at 3 o'clock!",
            "hostile callout reuses generic clock language")

        local omitted, omittedReason = Language.ComposePrefix(
            "zombie_group", {}, "clock"
        )
        T.equal(omitted, nil, "missing clock is safely omitted")
        T.equal(omittedReason, "clock_unavailable", "missing clock reason")
    end)

    T.test("semantic_task_adapter", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PNC = { Semantics = {} }
        local Adapter = T.load(
            "ProjectHoomans",
            "client",
            "PNC/Semantics/PNC_SemanticTaskAdapter.lua"
        )

        T.truthy(type(Adapter.Actions.FETCH) == "table",
            "fetch is registered by the production task adapter")
        local builtInSubmitted
        PNC.Client = {
            RequestSemanticTask = function(request, context)
                builtInSubmitted = { request = request, context = context }
                return true, "sent"
            end,
        }
        local builtInFetch = Adapter.Dispatch({
            intent = "REQUEST",
            speechAct = "REQUEST",
            action = "FETCH",
            object = { text = "apple", unresolved = true, quantity = "SOME" },
            confidence = 0.94,
        }, {
            requestID = "dialogue:fetch:builtin",
            npcID = "npc:alice",
            rawText = "Fetch me an apple",
        })
        T.equal(builtInFetch.status, "accepted",
            "built-in fetch action uses the shared task transport")
        T.equal(builtInSubmitted.request.action, "FETCH",
            "built-in fetch dispatch preserves its action")

        local submitted
        Adapter.RegisterAction("FETCH", {
            CanSubmit = function(request)
                return request.object and request.object.category == "WATER"
            end,
            Dispatch = function(request, context)
                submitted = { request = request, context = context }
                return true, "sent"
            end,
        })

        local accepted = Adapter.Dispatch({
            intent = "REQUEST",
            speechAct = "REQUEST",
            action = "FETCH",
            object = { category = "WATER", quantity = "SOME" },
            confidence = 0.94,
        }, {
            requestID = "dialogue:1",
            npcID = "npc:alice",
            actor = { id = "player:one" },
            recipient = { id = "npc:alice" },
            rawText = "Bring me water",
        })
        T.equal(accepted.status, "accepted", "registered task handler is dispatched")
        T.equal(accepted.reason, "sent", "transport result is preserved")
        T.equal(submitted.request.action, "FETCH", "adapter builds the task contract")
        T.equal(submitted.request.object.category, "WATER",
            "adapter preserves compositional object data")
        T.equal(submitted.context.npcID, "npc:alice",
            "adapter passes conversation context to transport")
        T.equal(submitted.request.actor.id, "player:one",
            "task contract preserves the conversation actor")
        T.equal(submitted.request.recipient.id, "npc:alice",
            "task contract preserves the addressed recipient")

        local giveSubmitted
        PNC.Client = {
            RequestSemanticTask = function(request, context)
                giveSubmitted = { request = request, context = context }
                return true, "sent"
            end,
        }
        local giveAccepted = Adapter.Dispatch({
            intent = "REQUEST",
            speechAct = "REQUEST",
            action = "GIVE",
            object = { text = "apple", unresolved = true, quantity = "SOME" },
            confidence = 0.89,
        }, {
            requestID = "dialogue:give:1",
            npcID = "npc:alice",
            conversationToken = "lease:1",
            rawText = "Can you give me an apple?",
        })
        T.equal(giveAccepted.status, "accepted",
            "give item uses the shared task transport")
        T.equal(giveSubmitted.request.action, "GIVE",
            "give item preserves its semantic action")
        T.equal(giveSubmitted.request.object.text, "apple",
            "give item preserves unresolved MarketSense text")
        T.equal(giveSubmitted.context.conversationToken, "lease:1",
            "give item carries the conversation authority token")

        local campSubmitted
        PNC.Client.RequestSemanticTask = function(request, context)
            campSubmitted = { request = request, context = context }
            return true, "sent"
        end
        local campAccepted = Adapter.Dispatch({
            intent = "REQUEST",
            speechAct = "REQUEST",
            action = "CAMP",
            target = { kind = "camp_site", scope = "room",
                roomType = "BEDROOM", roomQuery = "bedroom" },
            confidence = 0.95,
        }, {
            requestID = "dialogue:camp:1",
            npcID = "npc:alice",
            conversationToken = "lease:1",
            rawText = "Let's camp in the bedroom",
        })
        T.equal(campAccepted.status, "accepted",
            "camp uses the shared semantic task transport")
        T.equal(campSubmitted.request.action, "CAMP",
            "camp preserves its semantic action")
        T.equal(campSubmitted.request.target.scope, "room",
            "camp preserves the room-scoped target")

        local negated = Adapter.Dispatch({
            action = "FETCH",
            modifiers = { negated = true },
        }, { rawText = "Don't fetch that" })
        T.equal(negated.status, "skipped", "negated task actions never dispatch")
        T.equal(submitted.request.action, "FETCH",
            "negation does not replace a prior submitted request")

        local unmapped = Adapter.Dispatch({ action = "BUILD" }, {})
        T.equal(unmapped.status, "unmapped", "unknown task actions fail closed")
        T.equal(unmapped.reason, "unmapped_action",
            "unknown task reason is diagnosable")
    end)

    T.test("semantic_task_dispatch", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local observedProvisionalRequest
        local dispatchedAction
        local taskDispatchCalls = 0
        local session = { semanticTaskRequests = {} }
        local view = {
            spec = { npcID = "npc:alice" },
            session = session,
        }

        PNC = {
            Core = { Now = function() return 100 end },
            ConvoEngine = {
                DialogueInput = { Internal = {} },
            },
            Semantics = {
                CommandAdapter = {
                    Dispatch = function()
                        return { status = "unmapped", accepted = false }
                    end,
                },
                TaskAdapter = {},
            },
        }

        local Input = T.load(
            "ProjectHoomans",
            "client",
            "PNC/ConvoEngine/Dialogue/Input_Actions.lua"
        )
        Input.ActiveView = view
        PNC.Semantics.TaskAdapter.Dispatch = function(actionIntent, context)
            taskDispatchCalls = taskDispatchCalls + 1
            dispatchedAction = actionIntent.action
            observedProvisionalRequest = session.semanticTaskRequests[
                tostring(context.requestID)
            ]
            local accepted, reason = Input.ReceiveSemanticTaskResult({
                requestID = context.requestID,
                npcID = context.npcID,
                action = actionIntent.action,
                accepted = true,
                status = "accepted",
            })
            T.equal(accepted, true,
                "same-tick admission finds its provisional task request")
            T.equal(reason, "task_admitted", "same-tick admission is retained")
            return {
                status = "accepted",
                accepted = true,
                request = { requestID = "task:17" },
                planID = "plan:wait",
            }
        end

        local viewResult = Input.Internal.DispatchAction(view, {
            sequence = "dialogue:17",
            ir = { normalizedText = "wait here", confidence = 0.95 },
            decision = {
                action = "WAIT_AT",
                branch = "COMMAND_ACCEPTED",
                route = "deterministic",
                actionIntent = { action = "WAIT_AT" },
            },
        }, "wait here")

        T.equal(dispatchedAction, "WAIT_AT",
            "unmapped commands continue through task dispatch")
        T.equal(observedProvisionalRequest.action, "WAIT_AT",
            "task lifecycle registers the pending action before transport")
        T.equal(viewResult.status, "accepted", "accepted task result is preserved")
        T.equal(session.semanticTaskRequests["dialogue:17"], nil,
            "provisional request state is removed after transport assigns an ID")
        T.equal(session.semanticTaskRequests["task:17"].request.requestID,
            "task:17", "task lifecycle stores the canonical transport request")
        T.equal(session.semanticTaskRequests["task:17"].rawText, "wait here",
            "pending task state retains the original utterance")

        local clarification = Input.Internal.DispatchAction(view, {
            sequence = "dialogue:18",
            decision = {
                branch = "ASK_CLARIFICATION",
                route = "deterministic",
                actionIntent = { action = "WAIT_AT" },
            },
        }, "maybe wait here")
        T.equal(clarification.reason, "clarification_required",
            "a clarification candidate never reaches gameplay dispatch")
        T.equal(taskDispatchCalls, 1,
            "clarification leaves the task adapter untouched")

        local missingBranch = Input.Internal.DispatchAction(view, {
            sequence = "dialogue:19",
            decision = {
                route = "deterministic",
                actionIntent = { action = "WAIT_AT" },
            },
        }, "wait here")
        T.equal(missingBranch.reason, "dispatch_branch_not_approved",
            "an action without an approved policy branch fails closed")
        T.equal(taskDispatchCalls, 1,
            "a missing branch does not reach the task adapter")

        local pendingLLM = Input.Internal.DispatchAction(view, {
            sequence = "dialogue:20",
            decision = {
                branch = "COMMAND_ACCEPTED",
                route = "llm_fallback",
                actionIntent = { action = "WAIT_AT" },
            },
        }, "wait here")
        T.equal(pendingLLM.reason, "llm_fallback_pending",
            "an unresolved LLM route cannot dispatch a candidate action")
        T.equal(taskDispatchCalls, 1,
            "a pending LLM route does not reach the task adapter")

        local giftDispatchCalls = 0
        Input.Internal.DispatchGiftOffer = function()
            giftDispatchCalls = giftDispatchCalls + 1
            return { status = "accepted", accepted = true }
        end
        local blockedGift = Input.Internal.DispatchAction(view, {
            sequence = "dialogue:21",
            decision = {
                branch = "ASK_CLARIFICATION",
                route = "deterministic",
                giftOffer = { mode = "explicit", query = "water" },
            },
        }, "maybe this is a gift")
        T.equal(blockedGift.reason, "clarification_required",
            "a clarification candidate never reaches gift dispatch")
        T.equal(giftDispatchCalls, 0,
            "clarification leaves the gift handler untouched")
        local approvedGift = Input.Internal.DispatchAction(view, {
            sequence = "dialogue:22",
            decision = {
                branch = "GIFT_OFFER_DISPATCHED",
                route = "deterministic",
                giftOffer = { mode = "explicit", query = "water" },
            },
        }, "I have water for you")
        T.equal(approvedGift.accepted, true,
            "an approved gift branch keeps the existing gift dispatch path")
        T.equal(giftDispatchCalls, 1,
            "an approved gift branch reaches the gift handler")

        local inventoryDispatchCalls = 0
        Input.Internal.DispatchInventoryQuery = function()
            inventoryDispatchCalls = inventoryDispatchCalls + 1
            return { status = "accepted", accepted = true }
        end
        local blockedInventory = Input.Internal.DispatchAction(view, {
            sequence = "dialogue:23",
            decision = {
                branch = "ASK_CLARIFICATION",
                route = "deterministic",
                inventoryQuery = { concept = "FOOD", mode = "LIST" },
            },
        }, "do you have food?")
        T.equal(blockedInventory.reason, "clarification_required",
            "a clarification candidate never reaches inventory dispatch")
        T.equal(inventoryDispatchCalls, 0,
            "clarification leaves the inventory query handler untouched")
        local approvedInventory = Input.Internal.DispatchAction(view, {
            sequence = "dialogue:24",
            decision = {
                branch = "INVENTORY_QUERY_RECEIVED",
                route = "deterministic",
                inventoryQuery = { concept = "FOOD", mode = "LIST" },
            },
        }, "do you have food?")
        T.equal(approvedInventory.accepted, true,
            "an approved inventory branch keeps the existing query path")
        T.equal(inventoryDispatchCalls, 1,
            "an approved inventory branch reaches the query handler")
    end)

    T.test("semantic_task_request", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PsychopatzCore = {}
        PNC = {}

        local Semantic = T.load(
            "PsychopatzCore",
            "common",
            "PsychopatzCore/Semantics/PsychopatzSemantic.lua"
        )
        local Contract = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Semantics/PNC_SemanticTaskRequest.lua"
        )

        local ir = Semantic.IR.New({
            rawText = "Can you bring me some water?",
            normalizedText = "can you bring me some water",
            intent = "REQUEST",
            speechAct = "REQUEST",
            action = "FETCH",
            object = { category = "WATER", quantity = "SOME" },
            confidence = 0.94,
            provenance = { provider = "lua", parser = "deterministic" },
        })
        local request, reason = Contract.FromIR(ir, {
            requestID = "dialogue:1",
            rawText = ir.rawText,
            recipient = { id = "player:1" },
        })

        T.truthy(request, "semantic request is built from the common IR")
        T.equal(reason, nil, "valid semantic request has no reason")
        T.equal(request.kind, "semantic_task_request", "request kind is stable")
        T.equal(request.requestID, "dialogue:1", "request identity is preserved")
        T.equal(request.action, "FETCH", "task action is normalized")
        T.equal(request.object.category, "WATER", "task object is preserved")
        T.equal(request.recipient.id, "player:1", "context recipient is attached")
        T.equal(request.rawText, ir.rawText, "raw text remains bounded and inspectable")

        local valid, validationReason = Contract.Validate(request)
        T.equal(valid, true, "normalized semantic request validates")
        T.equal(validationReason, request, "validation returns the request")

        local notRequest, notRequestReason = Contract.FromIR(
            Semantic.IR.New({
                rawText = "Thanks.", normalizedText = "thanks",
                intent = "THANK", speechAct = "THANK", confidence = 0.96,
            }),
            { requestID = "dialogue:2" }
        )
        T.falsy(notRequest, "social acts cannot become task requests")
        T.equal(notRequestReason, "task_request_requires_request_intent",
            "non-request rejection is explicit")

        local invalid, invalidReason = Contract.Normalize({
            kind = "semantic_task_request",
            schemaVersion = Contract.VERSION,
            intent = "REQUEST",
            action = "FETCH",
            rawText = "x",
            normalizedText = "x",
            confidence = 3,
        })
        T.truthy(invalid, "confidence is clamped before validation")
        T.equal(invalid.confidence, 1, "confidence clamp is bounded")
        T.equal(invalidReason, nil, "clamped confidence remains valid")
    end)

    T.test("semantic_task_result", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PsychopatzCore = { Conversation = {} }
        PNC = { Semantics = {} }
        T.load(
            "ProjectHoomans",
            "client",
            "PNC/ConvoEngine/Dialogue/Input_Presentation.lua"
        )
        local Input = T.load(
            "ProjectHoomans",
            "client",
            "PNC/ConvoEngine/Dialogue/Input_Tasks.lua"
        )

        local queued = {}
        local session = {
            semanticTaskRequests = {},
            queueMessage = function(self, speaker, payload, metadata)
                queued[#queued + 1] = {
                    speaker = speaker,
                    payload = payload,
                    metadata = metadata,
                }
            end,
        }
        local view = {
            spec = { npcID = "npc:alice" },
            session = session,
        }
        Input.ActiveView = view

        session.semanticTaskRequests["task:wait"] = {
            action = "WAIT_AT",
        }
        local admitted, admittedReason = Input.ReceiveSemanticTaskResult({
            requestID = "task:wait",
            npcID = "npc:alice",
            action = "WAIT_AT",
            accepted = true,
            status = "accepted",
        })
        T.equal(admitted, true, "task admission is accepted")
        T.equal(admittedReason, "task_admitted", "admission reason is stable")
        T.truthy(session.semanticTaskRequests["task:wait"],
            "admission keeps the request pending for execution")
        T.equal(#queued, 0, "admission does not duplicate the acknowledgement")

        local completed = Input.ReceiveSemanticTaskResult({
            requestID = "task:wait",
            npcID = "npc:alice",
            action = "WAIT_AT",
            accepted = true,
            status = "completed",
        })
        T.equal(completed, true, "completed task reaches the conversation queue")
        T.falsy(session.semanticTaskRequests["task:wait"],
            "completed task is removed from the pending map")
        T.equal(queued[1].payload.fallback, "I'm here.",
            "completed wait task has a human-readable response")

        session.semanticTaskRequests["task:camp"] = {
            action = "CAMP",
            request = {
                target = {
                    kind = "camp_site",
                    clientHint = {
                        label = "client guessed room",
                        scope = "room",
                    },
                },
            },
        }
        local campAdmitted = Input.ReceiveSemanticTaskResult({
            requestID = "task:camp",
            npcID = "npc:alice",
            action = "CAMP",
            accepted = true,
            status = "accepted",
            siteLabel = "living room",
            siteScope = "room",
        })
        T.equal(campAdmitted, true, "camp admission is accepted")
        T.equal(session.semanticTaskRequests["task:camp"].siteLabel,
            "living room", "authoritative camp label overrides the client hint")

        local campCompleted = Input.ReceiveSemanticTaskResult({
            requestID = "task:camp",
            npcID = "npc:alice",
            action = "CAMP",
            accepted = true,
            status = "completed",
        })
        T.equal(campCompleted, true, "completed camp reaches the conversation queue")
        T.equal(queued[2].payload.fallback,
            "We're set up in the living room.",
            "completed camp response names the selected room")

        local immediateCamp = Input.Internal.QueueDeterministicResponse(
            view,
            "let's camp here",
            {
                ir = {},
                decision = {
                    branch = "CAMP_REQUESTED",
                    action = "CAMP",
                    actionIntent = { action = "CAMP" },
                    response = {
                        templateID = "semantic.camp.requested",
                        fallback = "I'll find us a safe place to camp.",
                    },
                },
            },
            {
                accepted = true,
                status = "accepted",
                action = "CAMP",
                request = {
                    target = {
                        kind = "camp_site",
                        clientHint = {
                            label = "campfire",
                            scope = "campfire",
                        },
                    },
                },
            }
        )
        T.equal(immediateCamp, true,
            "camp admission acknowledgement is queued")
        T.equal(queued[3].payload.fallback,
            "I'll set up camp by the campfire.",
            "immediate camp acknowledgement names the observed campfire")

        session.semanticTaskRequests["task:give"] = { action = "GIVE" }
        local failed = Input.ReceiveSemanticTaskResult({
            requestID = "task:give",
            npcID = "npc:alice",
            action = "GIVE",
            accepted = false,
            status = "blocked",
            reason = "item_not_found",
            admissionReason = "blocked",
            admissionPlanState = "RUNNING",
            admissionStepState = "BLOCKED",
        })
        T.equal(failed, true, "failed task reaches the conversation queue")
        T.equal(queued[4].payload.fallback, "I don't have that.",
            "item failure has a semantic response")
        T.equal(queued[4].metadata.source.reason, "item_not_found",
            "internal failure reason remains available in metadata")
        T.equal(queued[4].metadata.source.admissionReason, "blocked",
            "admission diagnostics remain available in metadata")

        local taskResponses = Input.Internal.TaskResponses
        T.equal(taskResponses.ForResult({ status = "completed" }, nil, "FETCH"),
            "Here you go.", "completed fetch has an item handoff response")
        T.equal(taskResponses.ForResult({
            status = "blocked",
            reason = "item_not_found",
        }, nil, "FETCH"), "I don't have that.",
            "missing fetch item has a useful response")
        T.equal(taskResponses.ForResult({
            status = "rejected",
            reason = "fetch_source_unsupported",
        }, nil, "FETCH"),
            "I can only fetch something I'm already carrying.",
            "unsupported fetch source is explained")
        T.equal(taskResponses.ForResult({
            status = "rejected",
            reason = "fetch_destination_unsupported",
        }, nil, "FETCH"),
            "I can bring that to you, but not to someone else right now.",
            "unsupported fetch destination is explained")

        local function campFailureResponse(requestID, reason)
            session.semanticTaskRequests[requestID] = { action = "CAMP" }
            local received = Input.ReceiveSemanticTaskResult({
                requestID = requestID,
                npcID = "npc:alice",
                action = "CAMP",
                accepted = false,
                status = "blocked",
                reason = reason,
            })
            T.equal(received, true, "camp failure reaches the conversation queue")
            return queued[#queued].payload.fallback
        end

        T.equal(campFailureResponse("task:camp-no-site", "camp_no_visible_site"),
            "I don't see a safe place to camp nearby.",
            "missing visible camp sites retain their response")
        T.equal(campFailureResponse("task:camp-room", "room_not_found"),
            "I can't find a safe room like that nearby.",
            "missing requested rooms retain their response")
        T.equal(campFailureResponse("task:campfire", "campfire_not_found"),
            "There isn't a usable campfire nearby.",
            "missing campfires retain their response")

        local groupQueued = {}
        local groupSession = {
            queueMessage = function(self, speaker, payload, metadata)
                groupQueued[#groupQueued + 1] = {
                    speaker = speaker,
                    payload = payload,
                    metadata = metadata,
                }
            end,
        }
        view.groupConversation = {
            id = "group:1",
            participantIDs = { "npc:alice", "npc:bob" },
            activeTurn = { id = "turn:2" },
            PrimarySession = function() return groupSession end,
            SpeakerFor = function(_, memberView)
                T.equal(memberView, view, "group presentation uses the matching view")
                return "npc:bob", "Bob"
            end,
        }
        session.semanticTaskRequests["task:group"] = { action = "WAIT_AT" }
        local groupResult = Input.ReceiveSemanticTaskResult({
            requestID = "task:group",
            npcID = "npc:alice",
            action = "WAIT_AT",
            accepted = true,
            status = "completed",
        })
        T.equal(groupResult, true, "group task result is presented")
        T.equal(#queued, 7, "group result uses the primary session")
        T.equal(groupQueued[1].speaker, "npc", "group result keeps its speaker role")
        T.equal(groupQueued[1].metadata.speakerID, "npc:bob",
            "group result uses the selected speaker identity")
        T.equal(groupQueued[1].metadata.speakerName, "Bob",
            "group result uses the selected speaker name")
        T.equal(groupQueued[1].metadata.participants[2], "npc:bob",
            "group result retains its participant list")
        T.equal(groupQueued[1].metadata.source.groupID, "group:1",
            "group result records its group")
        T.equal(groupQueued[1].metadata.source.groupTurnID, "turn:2",
            "group result records its active turn")
    end)

    T.test("semantic_task_service", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PsychopatzCore = {
            RuntimeRole = {
                AllowsServerCode = function() return true end,
            },
        }
        PNC = {
            Core = { IsAuthority = function() return true end },
            Semantics = {},
        }

        local Service = T.load(
            "ProjectHoomans",
            "server",
            "PNC/Semantics/PNC_SemanticTaskRequestService.lua"
        )

        local handled
        local registered, definition = Service.RegisterHandler("FETCH", {
            Validate = function(request, context)
                return request.object and request.object.category == "WATER"
                    and context.npcID == "npc:alice", "unsupported_fetch"
            end,
            Submit = function(request, context)
                handled = { request = request, context = context }
                return true, "queued", { durable = false }
            end,
        })
        T.equal(registered, true, "domain handler registration succeeds")
        T.equal(definition.action, "FETCH", "handler action is normalized")

        local accepted = Service.Submit({
            kind = "semantic_task_request",
            schemaVersion = 1,
            requestID = "dialogue:1",
            intent = "REQUEST",
            speechAct = "REQUEST",
            action = "fetch",
            object = { category = "WATER" },
            rawText = "Bring me water",
            normalizedText = "bring me water",
            confidence = 0.94,
        }, { npcID = "npc:alice" })
        T.equal(accepted.status, "accepted", "server routes a valid task request")
        T.equal(accepted.reason, "queued", "domain result is preserved")
        T.equal(handled.request.action, "FETCH", "server normalizes action identity")
        T.equal(handled.context.npcID, "npc:alice",
            "server keeps domain context separate from the contract")

        local authorityRecord = { id = "npc:alice", alive = true }
        local authorityPlayer = {}
        PNC.Registry = {
            Get = function(id)
                return tostring(id or "") == authorityRecord.id
                    and authorityRecord or nil
            end,
        }
        PNC.Conversation = {
            Authority = {
                Internal = {
                    ValidateLease = function(player, record, token)
                        return player == authorityPlayer
                            and record == authorityRecord
                            and token == "lease:ok",
                            token == "lease:ok" and nil or "invalid_lease"
                    end,
                },
            },
        }
        Service.RegisterHandler("AUTH", {
            Submit = function() return true, "authorized" end,
        })
        local unauthorized = Service.Submit({
            kind = "semantic_task_request",
            schemaVersion = 1,
            intent = "REQUEST",
            action = "AUTH",
            rawText = "Wait",
            normalizedText = "wait",
            confidence = 0.90,
        }, {
            player = authorityPlayer,
            npcID = authorityRecord.id,
            conversationToken = "lease:bad",
        })
        T.equal(unauthorized.status, "rejected",
            "client-originated tasks require authority")
        T.equal(unauthorized.reason, "invalid_lease",
            "invalid conversation leases fail closed")
        local authorized = Service.Submit({
            kind = "semantic_task_request",
            schemaVersion = 1,
            intent = "REQUEST",
            action = "AUTH",
            rawText = "Wait",
            normalizedText = "wait",
            confidence = 0.90,
        }, {
            player = authorityPlayer,
            npcID = authorityRecord.id,
            conversationToken = "lease:ok",
        })
        T.equal(authorized.status, "accepted",
            "a valid conversation lease reaches the domain handler")

        local missing = Service.Submit({
            kind = "semantic_task_request",
            schemaVersion = 1,
            intent = "REQUEST",
            action = "HELP",
            rawText = "Help Sarah",
            normalizedText = "help sarah",
            confidence = 0.90,
        }, { npcID = "npc:alice" })
        T.equal(missing.status, "unhandled",
            "unsupported task actions do not enter Tasking")
        T.equal(missing.reason, "no_task_handler",
            "missing downstream ownership is explicit")
        T.falsy(missing.executed, "router never claims to execute gameplay")

        Service.UnregisterHandler("FETCH")
        local noHandler = Service.Submit({
            kind = "semantic_task_request",
            schemaVersion = 1,
            intent = "REQUEST",
            action = "FETCH",
            rawText = "Bring me water",
            normalizedText = "bring me water",
            confidence = 0.94,
        })
        T.equal(noHandler.status, "unhandled",
            "removing a handler fails closed")
    end)

    T.test("semantic_tool_result_authority", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PNC = {}
        PNC.ConvoEngine = PNC.ConvoEngine or {}
        T.load("ProjectHoomans", "shared",
            "PNC/ConvoEngine/ToolResultRealization.lua")

        local Realization = PNC.ConvoEngine.ToolResultRealization
        local Catalog = PNC.ConvoEngine.ResponseCatalog

        T.falsy(
            package.loaded["PNC/Conversation/PNC_ConversationToolReplyCatalog"],
            "semantic tool-result realization does not load the retired wording table"
        )
        T.falsy(PNC.Conversation and PNC.Conversation.ToolReplies,
            "retired Conversation.ToolReplies namespace is not recreated")

        local social = Realization.Resolve({
            {
                id = "p5-social-1",
                name = "social_react",
                accepted = true,
                authoritative = true,
                reason = "applied",
                reaction = "admire",
            },
        }, { request_id = "p5-1", npc_name = "Harley" })
        T.truthy(social and social.semanticOwned,
            "social tool-result speech is marked semantic-owned")
        T.equal(social.selectionSource, "semantic_response_catalog",
            "social tool-result speech selects through the semantic catalog")
        T.equal(social.contentOwner,
            "projecthoomans.dialogue_content.tool_replies",
            "social tool-result speech exposes its canonical content owner")
        T.equal(social.poolID, "semantic.tool_reply.social.accepted.admire",
            "social tool-result speech maps result facts to the explicit semantic pool")
        T.truthy(social.responsePlan,
            "social tool-result speech carries the selected response plan")
        T.falsy(string.find(social.text or "", "LEGACY SHOULD NOT BE USED", 1, true),
            "substituted legacy tool-result speech prose cannot change the semantic result")

        local cooldown = Realization.Resolve({
            {
                id = "p5-social-2",
                name = "social_react",
                accepted = false,
                authoritative = true,
                reason = "positive_cooldown_active",
                reaction = "praise",
            },
        }, { request_id = "p5-2", npc_name = "Harley" })
        T.equal(cooldown.poolID,
            "semantic.tool_reply.social.rejected.positive_cooldown_active",
            "rejection reason selects the explicit semantic boundary pool")

        local named = Realization.Resolve({
            { id = "p5-name", name = "ask_name", accepted = true },
        }, { request_id = "p5-3", npc_name = "Harley" })
        T.equal(named.poolID, "semantic.tool_reply.ask_name.named",
            "ask-name uses the semantic identity response pool")
        T.truthy(string.find(named.text or "", "Harley", 1, true),
            "ask-name keeps the authoritative NPC identity argument")

        local order = Realization.Resolve({
            {
                id = "p5-order",
                name = "order_camp",
                commandID = "camp",
                accepted = true,
            },
        }, { request_id = "p5-4", npc_name = "Harley" })
        T.equal(order.poolID, "semantic.tool_reply.order.camp",
            "companion order uses the semantic command-result pool")
        T.truthy(order.text and string.find(order.text, "camp", 1, true),
            "camp acknowledgement preserves the accepted wording family")

        T.truthy(Catalog.Get("semantic.tool_reply.social.accepted.admire"),
            "tool-result speech pools are registered in the production ResponseCatalog")
    end)

    T.test("semantic_tool_result_realization", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PNC = {}
        PNC.ConvoEngine = PNC.ConvoEngine or {}
        T.load("ProjectHoomans", "shared",
            "PNC/ConvoEngine/ToolResultRealization.lua")

        local Realization = PNC.ConvoEngine.ToolResultRealization
        local context = {
            request_id = "reply-catalog-1",
            npc_name = "Harley",
        }

        local admire = Realization.Text({
            {
                id = "admire-1",
                name = "social_react",
                accepted = true,
                authoritative = true,
                reason = "applied",
                reaction = "admire",
            },
        }, context)
        T.truthy(admire and admire ~= "I hear you.",
            "accepted admiration uses a dedicated contextual reply")

        local cooldown = Realization.Text({
            {
                id = "cooldown-1",
                name = "social_react",
                accepted = false,
                authoritative = true,
                reason = "positive_cooldown_active",
                reaction = "praise",
            },
        }, context)
        T.truthy(cooldown and (
            string.find(cooldown, "today", 1, true)
                or string.find(cooldown, "tomorrow", 1, true)
        ),
            "cooldown rejection gets a specific reply")

        local queued = Realization.Text({
            {
                id = "queued-1",
                name = "social_react",
                accepted = true,
                authoritative = false,
                reason = "network_queued",
                reaction = "flirt",
            },
        }, context)
        T.truthy(queued and queued ~= admire,
            "queued actions use a separate non-committal reply")

        local sexualBoundary = Realization.Text({
            {
                id = "sexual-boundary-1",
                name = "social_react",
                accepted = false,
                authoritative = true,
                reason = "relationship_gate",
                reaction = "flirt",
                subtype = "sexual_advance",
            },
        }, context)
        T.truthy(sexualBoundary and (
            string.find(sexualBoundary, "happening", 1, true)
                or string.find(sexualBoundary, "talk to me", 1, true)
                or string.find(sexualBoundary, "fast", 1, true)
        ), "sexual advances get a direct boundary reply")

        local hostile = Realization.Text({
            {
                id = "hostile-1",
                name = "social_react",
                accepted = true,
                authoritative = true,
                reason = "applied",
                reaction = "insult",
                subtype = "hostile_abuse",
            },
        }, context)
        T.truthy(hostile and (
            string.find(hostile, "mouth", 1, true)
                or string.find(hostile, "habit", 1, true)
                or string.find(hostile, "happens", 1, true)
        ), "hostile abuse gets a boundary reply")

        local nameReply = Realization.Text({
            {
                id = "name-1",
                name = "ask_name",
                accepted = true,
                reason = "dispatched",
            },
        }, context)
        T.truthy(nameReply and string.find(nameReply, "Harley", 1, true),
            "name tool reply uses the authoritative NPC name")

        local orderReply = Realization.Text({
            {
                id = "order-1",
                name = "order_follow",
                commandID = "follow",
                accepted = true,
                reason = "submitted",
            },
        }, context)
        T.truthy(orderReply and orderReply ~= "All right.",
            "order tools use dedicated contextual replies")

        local campReply = Realization.Text({
            {
                id = "order-camp-1",
                name = "order_camp",
                commandID = "camp",
                accepted = true,
                reason = "submitted",
            },
        }, context)
        T.truthy(campReply and (
            string.find(campReply, "camp", 1, true)
                or string.find(campReply, "settle", 1, true)
                or string.find(campReply, "needs", 1, true)
        ), "camp order uses a dedicated contextual reply")

        local secondAdmire = Realization.Text({
            {
                id = "admire-2",
                name = "social_react",
                accepted = true,
                authoritative = true,
                reason = "applied",
                reaction = "admire",
            },
        }, context)
        T.truthy(secondAdmire ~= admire,
            "successive replies avoid immediately repeating a variant")

        Realization.Reset()
        for index = 1, 300 do
            Realization.Text({
                {
                    id = "bounded-" .. tostring(index),
                    name = "social_react",
                    accepted = true,
                    authoritative = true,
                    reason = "applied",
                    reaction = "admire",
                    subtype = "bounded_" .. tostring(index),
                },
            }, context)
        end
        T.equal(#Realization.lastVariantOrder, Realization.MAX_LAST_VARIANTS,
            "tool-result realization anti-repeat state remains bounded")
    end)

    T.test("semantic_topic", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PsychopatzCore = {}
        PNC = {}

        local Semantic = T.load(
            "PsychopatzCore",
            "common",
            "PsychopatzCore/Semantics/PsychopatzSemantic.lua"
        )
        T.load("PsychopatzCore", "common", "PsychopatzCore/ConvoEngine/DialogueState.lua")
        T.load("PsychopatzCore", "common", "PsychopatzCore/ConvoEngine/DialogueRouter.lua")
        local Topics = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Semantics/PNC_SemanticTopicCatalog.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Semantics/PNC_SemanticCatalog.lua"
        )

        local weather = Semantic.Parser.Parse("Is it raining?")
        Topics.Annotate(weather, "Is it raining?")
        T.equal(weather.extensions.topic.id, "weather",
            "weather question receives a world topic")
        T.equal(weather.diagnostics.topicSource, "keyword",
            "keyword topic records its source")

        local greeting = Semantic.Parser.Parse("Hello there")
        Topics.Annotate(greeting, "Hello there")
        T.equal(greeting.extensions.topic.id, "greeting",
            "greeting receives a social topic")

        local morning = Semantic.Parser.Parse("Good morning")
        Topics.Annotate(morning, "Good morning")
        T.equal(morning.extensions.topic.id, "greeting",
            "time-shaped greetings remain greeting topics")

        local state = PsychopatzCore.ConvoEngine.DialogueState.New({ maxEvents = 2 })
        local recorded, event = state:Record(weather, { timestamp = 100 })
        T.equal(recorded, true, "annotated IR enters dialogue state")
        T.equal(state.currentTopic, "weather",
            "state prefers the explicit topic extension")
        T.equal(event.topic, "weather", "event keeps the compact topic")

        local fetch = Semantic.Parser.Parse("Bring me water")
        Topics.Annotate(fetch, "Bring me water")
        state:Record(fetch, { timestamp = 200 })
        T.equal(state.currentTopic, "resources",
            "resource requests continue a resource topic")
        T.equal(state.previousTopic, "weather",
            "previous topic remains available")

        local switched, switchedTopic = state:SetTopic("trade")
        T.equal(switched, true, "authored topic changes do not create an event")
        T.equal(switchedTopic, "trade", "authored topic setter returns the topic")
        T.equal(state.currentTopic, "trade",
            "authored topic becomes the active semantic context")
        T.equal(state.previousTopic, "resources",
            "authored topic changes preserve the previous topic")
        local invalidTopic, invalidReason = state:SetTopic({})
        T.equal(invalidTopic, false, "invalid authored topics are rejected")
        T.equal(invalidReason, "invalid_topic",
            "invalid authored topics return a stable diagnostic")

        local noTopic = Topics.Resolve(nil, "something entirely unrelated")
        T.falsy(noTopic, "unknown text does not receive a false topic")

        local customTopicOK = Topics.RegisterAuthoredTopic(
            "testmod:radio", "radio"
        )
        T.equal(customTopicOK, true, "authored categories can register topics")
        T.equal(Topics.AuthoredTopic({ category = "testmod:radio" }), "radio",
            "authored category topic is resolved from data")
        T.equal(
            Topics.AuthoredTopic({ category = "testmod:radio", topic = "briefing" }),
            "briefing", "an authored block can override its category topic"
        )
    end)

    T.test("semantic_value_bounds", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PNC = {}

        local ValueBounds = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Semantics/PNC_SemanticValueBounds.lua"
        )

        local source = {
            nested = { value = "kept" },
            callback = function() end,
        }
        local copied = ValueBounds.Copy(source)
        T.truthy(copied ~= source, "copy creates a new table")
        T.equal(copied.nested.value, "kept", "copy preserves nested values")
        T.equal(copied.callback, nil, "copy omits function values")

        local deep = { value = "too deep" }
        for _ = 1, 10 do deep = { child = deep } end
        T.equal(ValueBounds.Copy(deep, 10), nil,
            "copy stops at the configured depth")
        T.equal(ValueBounds.Copy(deep, 0, 6).child.child.child.child.child.child, nil,
            "copy accepts a caller-owned depth bound")

        T.equal(ValueBounds.Text("abcdef", 3), "abc",
            "text applies the requested maximum")
        T.equal(ValueBounds.Text(nil, nil, 4), "",
            "text preserves empty-value semantics")
    end)

    T.test("semantic_wait_at", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local now = 100
        local dirty = 0
        local findCalls = 0
        local record = { id = "npc:alice", alive = true, x = 0, y = 0, z = 0 }
        local campfire = {
            getID = function() return 77 end,
            isCampfire = function() return true end,
        }
        local recycleBin = {
            getObjectName = function() return "IsoObject" end,
            getSpriteName = function() return "trashcontainers_01_16" end,
        }

        PsychopatzCore = {
            RuntimeRole = {
                AllowsServerCode = function() return true end,
            },
        }
        PNC = {
            Core = {
                IsAuthority = function() return true end,
                Now = function() return now end,
            },
            Registry = {
                Get = function(id)
                    return tostring(id or "") == record.id and record or nil
                end,
                GetLiveZombie = function() return nil end,
                ForEach = function(callback) callback(record) end,
                MarkDirty = function() dirty = dirty + 1 end,
            },
            NearbyResourceLocator = {
                FindObject = function(_, options)
                    findCalls = findCalls + 1
                    local isRecycle = tostring(options.cacheKey or "")
                        == "semantic_object:recycle_bin"
                    local candidate = isRecycle and {
                        object = recycleBin,
                        key = "recycle_bin@7:0:0#88",
                        x = 7, y = 0, z = 0,
                    } or {
                        object = campfire,
                        key = "campfire@5:0:0#77",
                        x = 5, y = 0, z = 0,
                    }
                    return options.accept(candidate) and candidate or nil
                end,
            },
            PathService = {
                AdvanceAbstract = function(owner, x, y, z, stopDistance)
                    local dx = x - owner.x
                    local dy = y - owner.y
                    local distance = math.sqrt((dx * dx) + (dy * dy))
                    if distance <= (stopDistance or 0.7) then
                        owner.x, owner.y, owner.z = x, y, z
                        return true
                    end
                    local step = math.min(5, distance)
                    owner.x = owner.x + (dx / distance) * step
                    owner.y = owner.y + (dy / distance) * step
                    owner.z = z
                    return false
                end,
            },
            BehaviorCommon = {},
            BehaviorMoveIntent = {},
            Semantics = {},
        }

        local Semantic = T.load(
            "PsychopatzCore",
            "common",
            "PsychopatzCore/Semantics/PsychopatzSemantic.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Semantics/PNC_SemanticCatalog.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Semantics/PNC_SemanticTaskRequest.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Semantics/PNC_SemanticActionPlan.lua"
        )
        local Plans = T.load(
            "ProjectHoomans",
            "server",
            "PNC/Semantics/PNC_SemanticActionPlanService.lua"
        )
        Plans.PUMP_INTERVAL_MS = 0
        Plans.RECONCILE_INTERVAL_MS = 0

        T.load(
            "ProjectHoomans",
            "server",
            "PNC/Semantics/PNC_SemanticWorldTargetResolver.lua"
        )
        T.load(
            "ProjectHoomans",
            "server",
            "PNC/Semantics/ActionPlanProviders/PNC_SemanticActionPlanPathProvider.lua"
        )
        T.load(
            "ProjectHoomans",
            "server",
            "PNC/Semantics/ActionPlanProviders/PNC_SemanticActionPlanWaitProvider.lua"
        )
        local Requests = T.load(
            "ProjectHoomans",
            "server",
            "PNC/Semantics/PNC_SemanticTaskRequestService.lua"
        )
        T.load(
            "ProjectHoomans",
            "server",
            "PNC/Semantics/PNC_SemanticActionPlanTaskHandler.lua"
        )

        local ir = Semantic.Parser.Parse("Wait at the campfire")
        T.equal(ir.action, "WAIT_AT", "campfire command is compositional")
        T.equal(ir.target.category, "CAMPFIRE",
            "campfire is a semantic target, not a live object")

        local request = PNC.Semantics.TaskRequest.FromIR(ir, {
            requestID = "dialogue:campfire:1",
            rawText = "Wait at the campfire",
            recipient = { id = record.id },
        })
        request.modifiers.durationMs = 0

        local result = Requests.Submit(request, {
            npcID = record.id,
            scope = "single",
        })
        T.equal(result.accepted, true, "semantic task request is admitted")
        T.equal(result.action, "WAIT_AT", "task result preserves the semantic action")
        local plan = Plans.GetMutable(record.id)
        T.truthy(plan, "accepted request creates an action plan")
        T.equal(plan.steps[1].action, "MOVE_TO",
            "the first step reuses the movement provider")
        T.equal(plan.steps[2].action, "WAIT",
            "the second step is queued after arrival")

        now = 101
        Plans.Pump(now)
        T.equal(plan.steps[1].state, "ASSIGNED",
            "world target resolution occurs inside the plan pump")
        T.equal(plan.steps[1].assignment.targetID, "campfire@5:0:0#77",
            "the nearest campfire becomes a stable primitive assignment")
        T.equal(findCalls, 1, "campfire discovery is performed once during resolve")

        now = 102
        Plans.Pump(now)
        now = 103
        Plans.Pump(now)
        T.equal(plan.steps[1].state, "TRAVEL",
            "movement remains active while the path provider advances")
        now = 104
        Plans.Pump(now)
        T.equal(plan.steps[1].state, "ARRIVED",
            "movement reports arrival before the next task starts")
        now = 105
        Plans.Pump(now)
        T.equal(plan.steps[2].state, "PENDING",
            "arrival advances the ordered queue")

        now = 106
        Plans.Pump(now)
        now = 107
        Plans.Pump(now)
        now = 108
        Plans.Pump(now)
        T.equal(plan.steps[2].state, "WAITING",
            "the wait action starts only after movement completes")
        now = 109
        Plans.Pump(now)
        T.equal(plan.state, "COMPLETED", "the queued wait action completes")
        T.equal(record.activeBehavior, nil,
            "terminal plan releases semantic behavior ownership")
        T.truthy(dirty > 0, "queue transitions persist through the registry seam")

        local recycleIR = Semantic.Parser.Parse("stay at the recycle bin")
        T.equal(recycleIR.action, "WAIT_AT",
            "named world-object phrase reaches the wait-at action")
        local recycleRequest = PNC.Semantics.TaskRequest.FromIR(recycleIR, {
            requestID = "dialogue:recycle-bin:1",
            rawText = "stay at the recycle bin",
            recipient = { id = record.id },
        })
        recycleRequest.modifiers.durationMs = 0
        local recycleResult = Requests.Submit(recycleRequest, {
            npcID = record.id,
            scope = "single",
        })
        T.equal(recycleResult.accepted, true,
            "named world-object wait request is admitted")
        local recyclePlan = Plans.GetMutable(record.id)
        T.truthy(recyclePlan, "named world-object request creates a plan")
        now = 110
        Plans.Pump(now)
        T.equal(recyclePlan.steps[1].state, "ASSIGNED",
            "recycle-bin object is resolved during the action-plan pump")
        T.equal(recyclePlan.steps[1].assignment.targetID,
            "recycle_bin@7:0:0#88",
            "the logged recycle-bin sprite resolves to a stable target")
    end)

    T.test("semantic_whereabouts_production", function()
        -- Production semantic whereabouts path:
        -- question -> cognition request -> authoritative live fact -> response
        -- catalog/realization. The test never calls GetSemanticContext.
        -- uses shared kernel T
        T.addPackagePaths()

        local worldAge = 10
        local requestClock = 1000
        local playerFactionID = "home-faction"
        local communities = {
            home = {
                id = "home",
                name = "Home A",
                status = "active",
                factionID = "home-faction",
                home = { x = 0, y = 0, z = 0 },
            },
            riverside = {
                id = "riverside",
                name = "Riverside Collective",
                status = "active",
                factionID = "riverside-faction",
                home = { x = 100, y = -100, z = 0 },
            },
        }

        PsychopatzCore = {}
        PNC = {
            Core = {
                Now = function() return requestClock end,
                IsAuthority = function() return true end,
                IsClientOnly = function() return false end,
            },
            Semantics = {},
            Network = { ClientState = {} },
            Registry = { Data = {} },
            ConversationScene = {},
            Communities = {},
            Factions = {},
        }
        PNC.ConvoEngine = PNC.ConvoEngine or {}

        local player = {
            getUsername = function() return "Alex" end,
        }
        getSpecificPlayer = function() return player end
        getGameTime = function()
            return {
                getWorldAgeHours = function() return worldAge end,
            }
        end

        function PNC.Registry.Get(id)
            return PNC.Registry.Data[tostring(id)]
        end

        function PNC.ConversationScene.ValidateConversationLease(
            record, _, token
        )
            local lease = record and record.runtime
                and record.runtime.conversationLease or nil
            if lease and tostring(lease.token) == tostring(token or "") then
                return true, lease
            end
            return false, "invalid_conversation"
        end

        function PNC.Communities.Get(id)
            return communities[tostring(id)]
        end

        function PNC.Factions.GetMembers(factionID)
            if tostring(factionID) ~= "home-faction" then return {} end
            return {
                {
                    npcID = "npc-trader",
                    alive = true,
                    affiliation = {
                        factionID = "home-faction",
                        communityID = "home",
                        role = "trader",
                    },
                },
            }
        end

        function PNC.Factions.GetPlayerFaction()
            return playerFactionID and { id = playerFactionID } or nil
        end

        PNC.CommunityExcursionService = {
            Get = function(factionID)
                if tostring(factionID) ~= "home-faction" then return nil end
                return {
                    homeCommunityID = "home",
                    participants = { "npc-trader" },
                    revision = 7,
                }
            end,
            GetSocialStatus = function(factionID, viewer)
                if tostring(factionID) ~= "home-faction" then
                    return nil, "faction_not_found"
                end
                local known = type(viewer) == "table"
                    and tostring(viewer.factionID or "") == "home-faction"
                return {
                    status = "away",
                    phase = "VISITING",
                    state = "VISITING",
                    locationState = "visiting",
                    publicReason = "trading run",
                    destinationKnown = known,
                    destinationCommunityID = known and "riverside" or nil,
                    expectedReturnKnown = known,
                    expectedReturnAt = known and 40 or nil,
                    revision = 7,
                }
            end,
        }

        local Semantic = T.load(
            "PsychopatzCore", "common",
            "PsychopatzCore/Semantics/PsychopatzSemantic.lua"
        )
        T.load(
            "PsychopatzCore", "common",
            "PsychopatzCore/Spatial/PsychopatzSpatialRelation.lua"
        )
        T.load(
            "ProjectHoomans", "shared",
            "PNC/Conversation/Memory/PNC_ConversationMemory.lua"
        )
        T.load(
            "ProjectHoomans", "shared",
            "PNC/Semantics/PNC_SemanticCognitionProjection.lua"
        )
        local Service = T.load(
            "ProjectHoomans", "server",
            "PNC/Semantics/PNC_SemanticCognitionService.lua"
        )
        T.load(
            "ProjectHoomans", "server",
            "PNC/Communities/PNC_CommunityPlaceProjection.lua"
        )
        T.load(
            "ProjectHoomans", "server",
            "PNC/Semantics/PNC_SemanticCommunityRoleWhereabouts.lua"
        )
        local Cognition = T.load(
            "ProjectHoomans", "client",
            "PNC/Semantics/PNC_SemanticCognitionClient.lua"
        )
        T.load(
            "ProjectHoomans", "shared",
            "PNC/ConvoEngine/Dialogue/Facts.lua"
        )
        T.load(
            "ProjectHoomans", "client",
            "PNC/ConvoEngine/Dialogue/CognitionFactSource.lua"
        )
        T.load(
            "ProjectHoomans", "shared",
            "PNC/Semantics/PNC_SemanticCatalog.lua"
        )
        T.load(
            "ProjectHoomans", "shared",
            "PNC/ConvoEngine/Dialogue/LocalResponse.lua"
        )
        local Policy = T.load(
            "ProjectHoomans", "shared",
            "PNC/ConvoEngine/Dialogue/Policy.lua"
        )
        local ResponseAdapter = T.load(
            "ProjectHoomans", "client",
            "PNC/ConvoEngine/Dialogue/Input_Presentation_Responses.lua"
        )

        PNC.Const = {
            MODULE = "PNC",
            CMD_SEMANTIC_COGNITION_REQUEST = "RequestSemanticCognition",
        }
        PNC.Client = { Internal = {} }
        T.load(
            "ProjectHoomans", "client",
            "PNC/Networking/ClientRequests/PNC_ClientRequests_Internal.lua"
        )
        local ClientRequest = T.load(
            "ProjectHoomans", "client",
            "PNC/Networking/ClientRequests/PNC_ClientRequests_SemanticCognition.lua"
        )

        local sent
        PNC.Network.SendSemanticCognition = function(
            _, projection, reason, requestID, npcID, targetID
        )
            sent = {
                projection = projection,
                reason = reason,
                requestID = requestID,
                npcID = npcID,
                targetID = targetID,
            }
            return Cognition.ApplyPayload({
                projection = projection,
                reason = reason,
                requestID = requestID,
                npcID = npcID,
                targetID = targetID,
            })
        end

        PNC.Registry.Data["npc-speaker"] = {
            id = "npc-speaker",
            alive = true,
            affiliation = { factionID = "home-faction", communityID = "home" },
            runtime = { conversationLease = { token = "lease:whereabouts" } },
        }

        Cognition.Reset()

        local accepted, reason = ClientRequest.RequestSemanticCognition(
            "npc-speaker",
            {
                subject = "COMMUNITY_ROLE_WHEREABOUTS",
                targetID = "trader",
                conversationToken = "lease:whereabouts",
            }
        )
        T.equal(accepted, true,
            "production cognition request reaches the Hoomans authority")
        T.equal(reason, "dispatched",
            "production cognition request keeps its dispatch status")
        T.truthy(sent and sent.projection,
            "authority sends a live cognition projection")

        local function produce(question)
            local ir = Semantic.Parser.Parse(question)
            local context = {
                npcID = "npc-speaker",
                llmEnabled = false,
                worldContext = { worldAgeHours = worldAge },
            }
            local resolved, fact = PNC.ConvoEngine.DialogueFacts.Annotate(
                ir, nil, context)
            local decision = Policy.Decide(resolved, nil, context)
            local payload = ResponseAdapter.Payload(decision, {
                npcID = context.npcID,
                worldContext = context.worldContext,
                dialogueIR = resolved,
                dialogueDecision = decision,
            })
            return resolved, fact, decision, payload
        end

        local variants = {
            "Where is your trader?",
            "Where's the trader?",
            "Do you know where the trader went?",
        }
        for index = 1, #variants do
            local ir = Semantic.Parser.Parse(variants[index])
            T.equal(ir and ir.subject, "COMMUNITY_ROLE_WHEREABOUTS",
                "natural trader whereabouts question parses as a generic role fact")
            T.equal(ir and ir.target and ir.target.role, "trader",
                "natural trader whereabouts question resolves the trader role")
        end

        local resolved, fact, decision, payload = produce("Where is your trader?")
        T.equal(fact.status, "known",
            "production fact resolver consumes the live Hoomans projection")
        T.equal(fact.provider, "client_npc_cognition_projection",
            "production question uses the cognition fact provider")
        T.truthy(string.find(payload.text or payload.fallback or "",
            "Riverside Collective", 1, true),
            "realized production response contains the authoritative destination name")
        T.truthy(string.find(string.lower(payload.text or payload.fallback or ""),
            "northeast", 1, true),
            "realized production response contains the Core spatial direction")
        T.truthy(string.find(string.lower(payload.text or payload.fallback or ""),
            "tomorrow", 1, true),
            "realized production response contains the grounded ETA")
        T.equal(decision.response.dialogueAct, "FACT_ANSWER",
            "whereabouts response keeps the fact-answer dialogue act")

        -- The live provider is re-evaluated on later questions. A rename and
        -- relocation therefore affect later output without rewriting excursion state.
        worldAge = 11
        requestClock = requestClock + 1001
        communities.riverside.name = "New Riverside"
        communities.riverside.home = { x = -100, y = 100, z = 0 }
        accepted = ClientRequest.RequestSemanticCognition(
            "npc-speaker",
            {
                subject = "COMMUNITY_ROLE_WHEREABOUTS",
                targetID = "trader",
                conversationToken = "lease:whereabouts",
            }
        )
        T.equal(accepted, true,
            "later whereabouts questions refresh the live projection")
        _, fact, _, payload = produce("Where is your trader?")
        T.equal(fact.value.destinationName, "New Riverside",
            "settlement rename is resolved from authoritative community state")
        T.truthy(string.find(string.lower(payload.text or payload.fallback or ""),
            "southwest", 1, true),
            "settlement relocation changes the later derived direction")

        -- An outsider sees the public away state but not the privileged route, name,
        -- direction, or ETA. This uses the social-status contract, not a second
        -- semantic privacy table.
        playerFactionID = "outsider-faction"
        worldAge = 12
        requestClock = requestClock + 1001
        accepted = ClientRequest.RequestSemanticCognition(
            "npc-speaker",
            {
                subject = "COMMUNITY_ROLE_WHEREABOUTS",
                targetID = "trader",
                conversationToken = "lease:whereabouts",
            }
        )
        T.equal(accepted, true,
            "outsider whereabouts request remains readable")
        resolved, fact, _, payload = produce("Where is your trader?")
        T.equal(fact.value.destinationName, nil,
            "outsider projection omits the privileged destination name")
        T.equal(fact.value.directionLabel, nil,
            "outsider projection omits the privileged route direction")
        T.equal(fact.value.expectedReturnAt, nil,
            "outsider projection omits the privileged ETA")
        local outsiderText = string.lower(payload.text or payload.fallback or "")
        T.falsy(string.find(outsiderText, "new riverside", 1, true),
            "outsider realization does not leak the destination name")
        T.falsy(string.find(outsiderText, "southwest", 1, true),
            "outsider realization does not leak the route direction")
    end)
end)

return T.finish("semantics_convo_engine.semantics_convo_engine_juliet")
