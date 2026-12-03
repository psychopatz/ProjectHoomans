-- Consolidated ProjectHoomans domain test suite: semantics_convo_engine/semantics_convo_engine_golf (18 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("semantics_convo_engine.semantics_convo_engine_golf", function()
    T.test("semantic_identity_facets", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PsychopatzCore = {}
        PNC = {}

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
        local Policy = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Dialogue/Policy.lua"
        )
        local Parser = Semantic.Parser

        local nickname = Parser.Parse("what do people call you")
        T.equal(nickname.subject, "IDENTITY_NICKNAME",
            "nickname question has its own semantic subject")
        T.equal(nickname.diagnostics.matchedPattern,
            "pnc.question.identity.nickname",
            "nickname question uses the dedicated deterministic pattern")

        local surname = Parser.Parse("what's your last name")
        T.equal(surname.subject, "IDENTITY_SURNAME",
            "surname question has its own semantic subject")
        T.equal(surname.diagnostics.matchedPattern,
            "pnc.question.identity.surname",
            "surname question uses the dedicated deterministic pattern")

        local faction = Parser.Parse("who are you with")
        T.equal(faction.subject, "IDENTITY_FACTION",
            "faction question has its own semantic subject")
        T.equal(faction.diagnostics.matchedPattern,
            "pnc.question.identity.faction",
            "faction question uses the dedicated deterministic pattern")

        for _, phrasing in ipairs({
            "what faction is this",
            "which faction is this",
            "what's your faction",
            "who runs this place",
        }) do
            local parsed = Parser.Parse(phrasing)
            T.equal(parsed.intent, "QUESTION",
                phrasing .. " parses as QUESTION")
            T.equal(parsed.subject, "IDENTITY_FACTION",
                phrasing .. " parses as IDENTITY_FACTION")
        end

        local generic = Parser.Parse("what's your name")
        T.equal(generic.subject, "IDENTITY",
            "generic name question keeps the identity subject")

        local knownNickname = Policy.Decide(nickname, nil, {
            llmEnabled = false,
            npcID = "npc-pat",
            identityState = "known",
            identityLevel = "nickname",
            npcName = "Pat",
            npcKnowledge = { identity = { nickname = "Pat" } },
        })
        T.equal(knownNickname.branch, "QUESTION_RECEIVED",
            "nickname question remains a read-only question")
        T.equal(knownNickname.response.templateID,
            "hoomans.question.repeat_known.repeat_nickname",
            "known nickname selects the nickname response")
        T.contains(knownNickname.response.fallback, "Pat",
            "known nickname response uses the learned value")

        local unknownSurname = Policy.Decide(surname, nil, {
            llmEnabled = false,
            npcID = "npc-pat",
            identityState = "known",
            identityLevel = "nickname",
            npcName = "Pat",
            npcKnowledge = { identity = { nickname = "Pat" } },
        })
        T.equal(unknownSurname.response.templateID,
            "hoomans.question.about_you.gated.surname_guarded",
            "unknown surname remains undisclosed")
        T.falsy(string.find(unknownSurname.response.fallback, "Parker", 1, true),
            "unknown surname response does not invent a surname")

        local knownFaction = Policy.Decide(faction, nil, {
            llmEnabled = false,
            npcID = "npc-pat",
            identityState = "known",
            identityLevel = "nickname",
            npcName = "Pat",
            factionName = "The Rovers",
        })
        T.equal(knownFaction.response.templateID,
            "hoomans.question.repeat_known.repeat_faction",
            "known faction selects the faction response")
        T.contains(knownFaction.response.fallback, "The Rovers",
            "known faction response uses the learned value")
    end)

    T.test("semantic_identity_knowledge_mirror", function()
        -- Contract test for the identity disclosure -> client knowledge mirror.
        --
        -- Asking a spawned NPC their name must make the name reach the SAME client
        -- knowledge record that the world nameplate reads (`ClientState.npcKnowledge`),
        -- in the same handling as the authoritative result. Before this contract the
        -- semantic identity route only set `identityDisclosureVerified`, so the portrait
        -- plate and conversation log showed the learned name while the nameplate stayed
        -- hidden until an unrelated knowledge request happened to arrive.
        -- uses shared kernel T
        T.addPackagePaths()

        local SERVER = "PNC/Knowledge/PlayerKnowledgeCommands/"
        local CLIENT = "PNC/"

        local identityName = "Deon Byrd"
        local npcID = "npcDeonByrd_ZUL8"
        local relationship = { approval = 0, respect = 0, familiarity = 0, revision = 1 }
        local knowledgeRevision = 0
        local sent = {}
        local registeredCommands = {}

        -- ---------------------------------------------------------------- server stubs

        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
        }

        PNC = {
            Core = {
                Now = function() return 5000 end,
                DeepCopy = function(value)
                    if type(value) ~= "table" then return value end
                    local output = {}
                    for key, item in pairs(value) do
                        output[key] = PNC.Core.DeepCopy(item)
                    end
                    return output
                end,
            },
            Const = {
                MODULE = "ProjectHoomans",
                CMD_SEMANTIC_IDENTITY_RESULT = "SemanticIdentityResult",
            },
            Semantics = {},
            PlayerKnowledgeCommands = {
                Processed = {},
                Uncommitted = {},
                Diagnostics = {},
                Internal = {
                    SafeID = function(value)
                        value = tostring(value or "")
                        return value ~= "" and value or nil
                    end,
                    ContextFor = function()
                        return {
                            characterUUID = "char_player",
                            entityKey = "player:sp:char_player",
                            bindingRevision = 1,
                        }
                    end,
                    IntroductionText = function() return "I'm " .. identityName .. "." end,
                },
            },
            PlayerContext = {
                Resolve = function()
                    return {
                        characterUUID = "char_player",
                        entityKey = "player:sp:char_player",
                        bindingRevision = 1,
                    }, "resolved"
                end,
            },
            Registry = {
                Get = function(id)
                    if tostring(id) ~= npcID then return nil end
                    return { id = npcID, identity = { displayName = identityName } }
                end,
            },
            PlayerCharacters = {
                GetRegistryRecord = function()
                    return { displayName = "Psycho", forename = "Psycho", surname = "" }
                end,
            },
            Conversations = nil,
            Conversation = {
                Authority = {
                    Internal = {
                        ValidateLease = function(_, _, token)
                            local valid = token == "lease"
                            return valid, valid and "validated" or "invalid_lease",
                                { token = token }
                        end,
                    },
                },
            },
            Relationships = {
                Get = function() return relationship end,
                ApplyConversationEffect = function(_, _, effect, context)
                    relationship.approval = relationship.approval
                        + (tonumber(effect.approval) or 0)
                    relationship.respect = relationship.respect
                        + (tonumber(effect.respect) or 0)
                    relationship.familiarity = relationship.familiarity
                        + (tonumber(effect.familiarity) or 0)
                    relationship.revision = relationship.revision + 1
                    return true, "applied", {
                        eventID = context and context.eventID,
                        memoryID = context and context.eventID,
                        memoryType = effect.memoryType,
                    }
                end,
            },
            RelationshipPresentation = {
                Summarize = function(value) return value end,
            },
            Translation = {
                TrFormat = function(key, fallback, ...)
                    local args = { ... }
                    if type(fallback) == "string"
                        and string.find(fallback, "%%s", 1, true)
                    then
                        local index = 0
                        return (string.gsub(fallback, "%%s", function()
                            index = index + 1
                            return tostring(args[index] or "")
                        end))
                    end
                    return fallback
                end,
            },
            PersistenceCoordinator = { Commit = function() return true, "committed" end },
            Network = {
                SendSemanticIdentityResult = function(_, payload)
                    sent[#sent + 1] = payload
                    return true
                end,
                SendConversationRelationship = function() return true end,
            },
        }

        -- The knowledge API records the fact and returns the player-scoped projection.
        -- The projection carries the same snapshot shape the server really ships.
        PNC.NPCKnowledgeAPI = {
            DiscloseForPlayer = function(_, options)
                knowledgeRevision = knowledgeRevision + 1
                return {
                    accepted = true,
                    committed = true,
                    requestID = options.requestID,
                    npcID = options.npcID,
                    topicID = options.topicID,
                    revealed = { "identity.name" },
                    failures = {},
                }, nil
            end,
            GetForPlayer = function(_, id)
                return {
                    npcID = tostring(id),
                    revision = knowledgeRevision,
                    identity = { displayName = identityName },
                    categories = {
                        {
                            id = "identity",
                            descriptors = {
                                {
                                    descriptorID = "identity.name",
                                    category = "identity",
                                    status = "confirmed",
                                    value = identityName,
                                    confidence = 1,
                                },
                            },
                        },
                    },
                }, nil
            end,
        }

        T.load("ProjectHoomans", "server", SERVER .. "PNC_PlayerKnowledgeCommands_Core.lua")
        T.load("ProjectHoomans", "server", SERVER .. "PNC_PlayerKnowledgeCommands_Presentation.lua")
        T.load("ProjectHoomans", "shared", "PNC/ConvoEngine/IdentityExchange.lua")
        T.load("ProjectHoomans", "server", SERVER .. "PNC_PlayerKnowledgeCommands_Identity.lua")

        local Commands = PNC.PlayerKnowledgeCommands
        T.truthy(type(Commands.Internal.PresentationFor) == "function",
            "server presentation projection is available to the identity handler")

        -- ---------------------------------------------------------------- client stubs

        local clientSendClientCommand = nil
        sendClientCommand = function(...) clientSendClientCommand = { ... } end
        isServer = function() return false end
        getSpecificPlayer = function() return {} end
        sendServerCommand = function() end

        PNC.Client = { Internal = {} }
        PNC.Network = {
            ClientState = {
                npcKnowledge = {},
                npcPresentations = {},
                snapshots = {},
                pendingSemanticIdentity = { [npcID] = "identity_exchange:1" },
                playerContext = { characterUUID = "char_player" },
            },
        }
        PNC.Client.Internal.RegisterServerCommand = function(command, handler)
            registeredCommands[command] = handler
            return true
        end
        PNC.Const.CMD_NPC_KNOWLEDGE = "NPCKnowledge"
        PNC.Const.CMD_NPC_PRESENTATION = "NPCPresentation"
        PNC.Const.CMD_PLAYER_BOOTSTRAP = "PlayerBootstrap"
        PNC.Const.CMD_KNOWLEDGE_DISCLOSURE = "KnowledgeDisclosure"
        PNC.Const.CMD_KNOWLEDGE_DEBUG = "KnowledgeDebug"

        T.load("ProjectHoomans", "client", CLIENT .. "Knowledge/PNC_NPCIdentityPresentation.lua")
        -- The real knowledge router owns the shared presentation/knowledge receiver.
        -- Loading it (instead of stubbing it) is what proves the identity result and the
        -- nameplate read the same client record.
        T.load("ProjectHoomans", "client",
            CLIENT .. "Networking/ClientCommandRouter/PNC_ClientCommandRouter_Knowledge.lua")
        T.load("ProjectHoomans", "client",
            CLIENT .. "Networking/ClientCommandRouter/PNC_ClientCommandRouter_SemanticIdentity.lua")

        local Identity = PNC.NPCIdentityPresentation
        local ClientState = PNC.Network.ClientState

        T.falsy(Identity.IsNameKnown(npcID),
            "spawned NPC name is unknown before the disclosure")
        T.equal(Identity.GetName(npcID), "Stranger",
            "unknown spawned NPC never leaks its transport name")

        -- ------------------------------------------------------- authoritative exchange

        local accepted, payload = Commands.HandleSemanticIdentity({}, {
            requestID = "identity_exchange:1",
            npcID = npcID,
            kind = "identity_claim",
            claimedName = "Psycho",
            conversationToken = "lease",
        })

        T.truthy(accepted, "truthful claim is accepted by the server handler")
        T.truthy(payload and payload.accepted == true, "accepted result is returned")
        T.equal(payload.responseKey,
            "UI_PNC_Conversation_Semantic_IdentityExchangeConfirmed",
            "reply carries the confirmed identity exchange key")
        T.equal(payload.responseArgs[2], "Deon",
            "reply formats the NPC nickname")
        T.truthy(type(payload.presentation) == "table",
            "accepted result carries the canonical identity projection")
        T.equal(payload.presentation.state, "known",
            "carried projection is already known after the disclosure commit")
        T.equal(payload.presentation.displayName, identityName,
            "carried projection exposes the learned name")

        -- ------------------------------------------------------------------ client apply

        local handler = registeredCommands["SemanticIdentityResult"]
        T.truthy(type(handler) == "function",
            "client registers the semantic identity result handler")
        handler(payload)

        local knowledge = ClientState.npcKnowledge[npcID]
        T.truthy(knowledge ~= nil,
            "identity claim mirrors knowledge into ClientState.npcKnowledge")
        T.equal(ClientState.npcPresentations[npcID]
            and ClientState.npcPresentations[npcID].state, "known",
            "identity claim mirrors the known presentation state")
        T.truthy(ClientState.identityDisclosureVerified[npcID]
            and ClientState.identityDisclosureVerified[npcID].verified == true,
            "verified disclosure marker is retained for presentation fallback")

        -- These two assertions are the actual reported symptom: the SAME fact that the
        -- portrait plate shows must switch the world nameplate on.
        T.truthy(Identity.IsNameKnown(npcID),
            "nameplate identity gate sees the learned name immediately")
        T.equal(Identity.GetName(npcID), identityName,
            "nameplate renders the learned name immediately")

        T.equal(ClientState.identityDisclosurePending[npcID], nil,
            "knowledge mirror clears the pending disclosure marker")

        -- The authoritative fact must reach the shared map gate for a non-colonist,
        -- even while the marker and presentation cache still carry old unknown flags.
        local adapter
        local client = {
            RegisterActorKnowledgeProvider = function(_, provider) adapter = provider end,
            GetActorKnowledge = function(id) return adapter.get(id) end,
            GetPortraitSpec = function() return {} end,
            IsDebugPresentationEnabled = function() return true end,
        }
        package.loaded["PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldClient"] = client
        package.loaded["PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldMapHoverCard"] = {
            new = function() return {
                initialise = function() end, instantiate = function() end,
                setTarget = function() return true end,
                setContext = function(self, _, _, context) self.context = context end,
                setCardPosition = function() end,
                setVisible = function(self, visible) self.visible = visible end,
            } end,
        }
        local Hover = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldMapHover"
        T.load("ProjectHoomans", "client", "PNC/UI/Map/PNC_MapCoreActorKnowledge.lua")
        Hover.DELAY_MS = 0
        local map = { width = 800, addChild = function(self, panel) self.card = panel end }
        local entry = { actorID = npcID, provider = "ProjectHoomans", nameKnown = false,
            identityKnown = false, displayName = "Unknown survivor", portrait = { face = {} } }
        ClientState.npcPresentations[npcID].state = "unknown"
        ClientState.npcPresentations[npcID].knowledgePending = true
        T.truthy(Hover.Update(map, entry, 100, 100, {}),
            "delivered identity fact enables known non-colonist hover despite stale flags")
        T.equal(map.card.context.name, identityName, "hover reads learned name by canonical actorID")
        ClientState.npcKnowledge[npcID] = nil
        T.falsy(Hover.Update(map, entry, 100, 100, {}),
            "unknown non-colonist cannot hover even with debug enabled")
    end)

    T.test("semantic_identity_presentation", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local originalPNC = PNC
        local originalPsychopatzCore = PsychopatzCore
        local registeredHandler
        local queued = {}
        local appended = 0

        local view = {
            spec = { npcID = "npc-identity" },
            session = {
                queueMessage = function(self, speaker, payload, metadata)
                    queued[#queued + 1] = {
                        speaker = speaker,
                        payload = payload,
                        metadata = metadata,
                    }
                end,
                append = function()
                    appended = appended + 1
                end,
            },
        }

        PNC = {
            Const = {
                CMD_SEMANTIC_IDENTITY_RESULT = "SemanticIdentityResult",
            },
            Network = {
                ClientState = {
                    pendingSemanticIdentity = { ["npc-identity"] = "identity:1" },
                },
            },
            Translation = {
                TrFormat = function(key, fallback, name)
                    return "TL:" .. tostring(key) .. ":" .. tostring(name or fallback)
                end,
            },
            Client = {
                Internal = {
                    RegisterServerCommand = function(command, handler)
                        registeredHandler = handler
                        return true
                    end,
                },
            },
            ConvoEngine = {
                DialogueInput = { ActiveView = view },
            },
        }
        PsychopatzCore = { Conversation = { instance = nil } }

        T.load(
            "ProjectHoomans",
            "client",
            "PNC/Networking/ClientCommandRouter/PNC_ClientCommandRouter_SemanticIdentity.lua"
        )

        T.truthy(registeredHandler,
            "semantic identity result handler registers with the client router")
        registeredHandler({
            requestID = "identity:1",
            npcID = "npc-identity",
            accepted = true,
            truthful = true,
            responseText = "Nice to meet you. I'm Mara.",
            responseKey = "conversation.content.semantic.tool_reply.ask_name.named.1.neutral.01",
            responseArgs = { "Mara" },
        })

        T.equal(appended, 0,
            "authoritative identity results do not bypass the response queue")
        T.equal(#queued, 1,
            "authoritative identity result queues exactly one NPC response")
        T.equal(queued[1].payload.fallback,
            "Nice to meet you. I'm Mara.",
            "authoritative identity text reaches the active semantic view")
        T.equal(queued[1].payload.key,
            "conversation.content.semantic.tool_reply.ask_name.named.1.neutral.01",
            "authoritative identity preserves the real translation key")
        T.equal(queued[1].payload.text,
            "TL:conversation.content.semantic.tool_reply.ask_name.named.1.neutral.01:Mara",
            "identity presentation resolves the key through the active language")
        T.equal(queued[1].metadata.source.channel,
            "authoritative_response",
            "identity response remains distinguishable from local semantic replies")
        T.equal(queued[1].metadata.provenance.provider, "server",
            "identity response preserves server authority provenance")

        PNC = originalPNC
        PsychopatzCore = originalPsychopatzCore
    end)

    T.test("semantic_identity_suggestion_facets", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PsychopatzCore = {
            RuntimeRole = {
                AllowsSharedCode = function() return true end,
            },
        }
        PNC = {
            Semantics = {},
            IdentityAlias = {
                Generate = function() return "Alex Reed" end,
            },
        }

        local Provider = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Suggestions/StaticProvider.lua"
        )

        local function ids(context)
            local output = {}
            for _, definition in ipairs(Provider.collect(context) or {}) do
                output[definition.id] = true
            end
            return output
        end

        local initial = ids({
            activeHubID = nil,
            npcKnowledge = {
                identity = {},
            },
        })
        T.truthy(initial["question.identity"],
            "generic identity suggestion remains available before identity is known")
        T.falsy(initial["question.about_you"],
            "about-you hub stays hidden before identity is known")

        local aboutYouInitial = ids({
            activeHubID = "about_you",
            identityState = "known",
            familiarity = 25,
            npcKnowledge = {
                identity = {},
            },
        })
        T.truthy(aboutYouInitial["question.identity_nickname"],
            "nickname suggestion is available in about_you hub before nickname is known")
        T.truthy(aboutYouInitial["question.identity_surname"],
            "surname suggestion is available in about_you hub before surname is known")
        T.truthy(aboutYouInitial["question.identity_faction"],
            "faction suggestion is available in about_you hub before faction is known")

        local nicknameKnown = ids({
            activeHubID = "about_you",
            identityState = "known",
            familiarity = 25,
            npcKnowledge = {
                identity = {
                    nickname = "Pat",
                },
            },
        })
        T.falsy(nicknameKnown["question.identity_nickname"],
            "known nickname suggestion is removed")
        T.truthy(nicknameKnown["question.identity_surname"],
            "unknown surname suggestion remains available")
        T.truthy(nicknameKnown["question.identity_faction"],
            "unknown faction suggestion remains available")

        local allKnown = ids({
            activeHubID = "about_you",
            identityState = "known",
            familiarity = 25,
            npcKnowledge = {
                factionKnown = true,
                factionName = "The Rovers",
                identity = {
                    nickname = "Pat",
                    surname = "Parker",
                },
            },
        })
        local allKnownRoot = ids({
            activeHubID = nil,
            identityState = "known",
            familiarity = 25,
            npcKnowledge = {
                factionKnown = true,
                factionName = "The Rovers",
                identity = {
                    nickname = "Pat",
                    surname = "Parker",
                },
            },
        })
        T.falsy(allKnownRoot["question.identity"],
            "generic identity suggestion is removed after identity exchange")
        T.falsy(allKnown["question.identity_nickname"],
            "nickname suggestion is removed after disclosure")
        T.falsy(allKnown["question.identity_surname"],
            "surname suggestion is removed after disclosure")
        T.falsy(allKnown["question.identity_faction"],
            "faction suggestion is removed after disclosure")

        local factionByID = ids({
            activeHubID = nil,
            npcKnowledge = {
                factionKnown = true,
                factionID = "faction:rovers",
                identity = {},
            },
        })
        T.falsy(factionByID["question.identity_faction"],
            "known faction ID also removes the faction suggestion")
    end)

    T.test("semantic_identity_transport", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local localPlayer = {}
        local localEvents = {}
        local remoteCommands = {}

        PNC = {
            Core = { Now = function() return 42 end },
            Const = { MODULE = "ProjectHoomans" },
            Network = { Internal = {} },
            Semantics = {},
        }
        isServer = function() return true end
        isClient = function() return true end
        getSpecificPlayer = function(index)
            return index == 0 and localPlayer or nil
        end
        triggerEvent = function(eventName, module, command, payload)
            localEvents[#localEvents + 1] = {
                eventName = eventName,
                module = module,
                command = command,
                payload = payload,
            }
        end
        sendServerCommand = function(target, module, command, payload)
            remoteCommands[#remoteCommands + 1] = {
                target = target,
                module = module,
                command = command,
                payload = payload,
            }
        end

        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/IdentityExchange.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Networking/PNC_Network_Server/PNC_Network_Server_DebugPayloads.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Semantics/PNC_SemanticIdentityNetwork.lua"
        )

        local localPayload = {}
        T.truthy(PNC.Network.SendSemanticIdentityResult(
            localPlayer, localPayload
        ), "singleplayer identity result is delivered")
        T.equal(#localEvents, 1,
            "singleplayer identity result uses the local server-command event")
        T.equal(localEvents[1].command, "SemanticIdentityResult",
            "singleplayer identity result reaches the semantic client command")
        T.equal(localPayload.serverTime, 42,
            "identity transport stamps the authoritative server time")

        local remotePlayer = {}
        T.truthy(PNC.Network.SendSemanticIdentityResult(
            remotePlayer, {}
        ), "multiplayer identity result is sent")
        T.equal(#remoteCommands, 1,
            "multiplayer identity result uses the native server command")
        T.equal(remoteCommands[1].command, "SemanticIdentityResult",
            "multiplayer identity result preserves its command name")
    end)

    T.test("semantic_injury_aid", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local donor = {
            id = "aid-donor",
            alive = true,
            x = 10,
            y = 10,
            z = 0,
            inventory = { revision = 1, items = {
                bandage = { id = "bandage", type = "Base.Bandage", stack = 1 },
            } },
            social = {
                disposition = {
                    compassion = 0.85,
                    aggression = 0.15,
                    loyalty = 0.8,
                    materialism = 0.2,
                },
                demeanor = { scarcityAnxiety = 0.1 },
                relationship = { state = "friend", approval = 70, trust = 70 },
            },
            runtime = {},
        }
        local patient = {
            id = "aid-patient",
            alive = true,
            x = 11,
            y = 10,
            z = 0,
            inventory = { revision = 1, items = {} },
            wound = {
                type = "laceration",
                bandaged = false,
                bandageDirty = false,
                bleedingRate = 0.02,
                damage = 18,
            },
            runtime = { injuryRevision = 4 },
        }

        local authority = true
        local failAdd = false
        local isMedic = false
        local firstAidLevel = 3
        local treatmentCalls = {}
        local materialized = 0
        local broadcasts = 0

        PNC = {
            Const = { BANDAGE_RANGE = 3 },
            Core = {
                IsAuthority = function() return authority end,
                Now = function() return 1000 end,
                DistanceSq = function(x1, y1, x2, y2)
                    return (x1 - x2) * (x1 - x2) + (y1 - y2) * (y1 - y2)
                end,
            },
            Registry = {
                Get = function(id)
                    if id == donor.id then return donor end
                    if id == patient.id then return patient end
                    return nil
                end,
                GetLiveZombie = function() return nil end,
            },
            NPCWounds = {
                FindTreatableWound = function(record)
                    if not record.wound then return nil end
                    return "ForeArm_L", record.wound
                end,
                GetTreatableWounds = function(record)
                    if not record.wound then return {} end
                    return { { partId = "ForeArm_L", wound = record.wound } }
                end,
            },
            Treatment = {
                GetNPCBandagePlan = function(record)
                    local items = record.inventory and record.inventory.items or {}
                    for itemID, item in pairs(items) do
                        if item and item.stack ~= 0 and item.type == "Base.Bandage" then
                            return {
                                itemID = itemID,
                                fullType = item.type,
                                displayName = "Bandage",
                                requiresItem = true,
                            }
                        end
                    end
                    return nil
                end,
                IsBandageType = function(fullType)
                    return fullType == "Base.Bandage"
                end,
                GetNPCFirstAidLevel = function() return firstAidLevel end,
                TryNPCMedicalTreatment = function(helper, injured, partID, options)
                    treatmentCalls[#treatmentCalls + 1] = {
                        helperID = helper.id,
                        injuredID = injured.id,
                        partID = partID,
                        options = options,
                    }
                    helper.inventory.items[options.bandageType == "Base.Bandage"
                        and "bandage" or ""] = nil
                    injured.wound = nil
                    return true, "bandaged"
                end,
            },
            ConvoEngine = {
                DispositionProjection = {
                    Resolve = function(actor)
                        return {
                            effectiveDisposition = actor.social.disposition,
                            temporaryDemeanor = actor.social.demeanor,
                        }
                    end,
                },
                InteractionActorAdapterProjectHoomans = {
                    ProjectRelationship = function(actor)
                        return actor.social.relationship
                    end,
                },
            },
            MedicalCareExecutor = {
                IsDoctor = function() return isMedic end,
                Internal = {
                    InTreatmentRange = function(helper, _, injured)
                        local dx = helper.x - injured.x
                        local dy = helper.y - injured.y
                        return helper.z == injured.z and dx * dx + dy * dy <= 9
                    end,
                },
            },
            Inventory = {
                EnsureRecordInventory = function(record) return record.inventory end,
                CanAccept = function() return true end,
                AddItems = function(record, specs)
                    if failAdd then return false, "recipient_inventory_rejected" end
                    local item = {}
                    for key, value in pairs(specs[1]) do item[key] = value end
                    item.id = "patient-bandage-" .. tostring(record.inventory.revision + 1)
                    record.inventory.items[item.id] = item
                    record.inventory.revision = record.inventory.revision + 1
                    return true, "added", { item.id }
                end,
                RemoveItems = function(record, itemIDs)
                    for _, itemID in ipairs(itemIDs) do
                        record.inventory.items[itemID] = nil
                    end
                    record.inventory.revision = record.inventory.revision + 1
                    return true
                end,
                MaterializeItem = function()
                    materialized = materialized + 1
                    return true
                end,
            },
            SupplyInventory = {
                Consume = function(record, itemID)
                    local item = record.inventory.items[tostring(itemID)]
                    if not item then return false, "donor_bandage_unavailable" end
                    record.inventory.items[tostring(itemID)] = nil
                    record.inventory.revision = record.inventory.revision + 1
                    return true, nil, {
                        undo = function()
                            record.inventory.items[tostring(itemID)] = item
                            record.inventory.revision = record.inventory.revision + 1
                            return true
                        end,
                    }
                end,
            },
            Network = {
                BroadcastRecord = function() broadcasts = broadcasts + 1 end,
            },
            NeedFacilityAwayRoutes = {
                IsCombatActive = function() return false end,
            },
        }

        T.load("ProjectHoomans", "server", "PNC/Server/ServerInventory/PNC_ServerInventory_MedicalSupply.lua")
        T.load("ProjectHoomans", "server", "PNC/Semantics/PNC_SemanticInjuryAid.lua")

        local Aid = PNC.Semantics.InjuryAid
        local transferOffer, offerReason, transferInspection = Aid.Offer(donor, patient, {
            action = "transfer_bandage",
        })
        T.truthy(transferOffer, "eligible helper receives a server aid offer")
        T.equal(offerReason, nil, "eligible aid offer has no failure reason")
        T.equal(transferInspection.inventory.hasBandage, true,
            "inspection reads helper's live physical bandage")
        T.equal(transferInspection.reachability.reachable, true,
            "inspection checks same-floor treatment range")
        T.equal(transferInspection.social.policy, "supportive",
            "relationship and resolved disposition select supportive policy")
        T.equal(transferOffer.action, "bandage_transfer",
            "patient without supplies receives an explicit transfer action")

        local transferred, transferReason, transferResult = Aid.Execute(
            donor, patient, transferOffer)
        T.equal(transferred, true, "accepted NPC aid transfers a real bandage")
        T.equal(transferReason, "bandage_gifted", "transfer returns authoritative result")
        T.truthy(transferResult.transfer.itemID, "transfer returns compact patient item ID")
        T.equal(donor.inventory.items.bandage, nil, "transfer consumes donor inventory item")
        T.equal(next(patient.inventory.items) ~= nil, true,
            "transfer adds item to patient compact inventory")
        T.equal(broadcasts, 2, "server broadcasts donor and patient changes")

        donor.inventory.items.bandage = { id = "bandage", type = "Base.Bandage", stack = 1 }
        patient.inventory.items = {}
        patient.inventory.revision = 3
        failAdd = true
        local rollbackOffer = Aid.Offer(donor, patient, { action = "transfer_bandage" })
        local rolledBack, rollbackReason = Aid.Execute(donor, patient, rollbackOffer)
        T.equal(rolledBack, false, "failed compact recipient add rejects transfer")
        T.equal(rollbackReason, "recipient_inventory_rejected",
            "failed transfer returns compact inventory reason")
        T.truthy(donor.inventory.items.bandage,
            "failed transfer restores donor item through consume undo")
        T.equal(next(patient.inventory.items), nil,
            "failed transfer leaves patient inventory unchanged")
        failAdd = false

        local directOffer = Aid.Offer(donor, patient, { action = "treat" })
        T.equal(directOffer.action, "npc_bandage",
            "direct treatment remains a distinct accepted aid action")
        local treated, treatmentReason = Aid.Execute(donor, patient, directOffer)
        T.equal(treated, true, "direct treatment delegates to NPC treatment authority")
        T.equal(treatmentReason, "bandaged", "direct treatment returns treatment result")
        T.equal(treatmentCalls[#treatmentCalls].partID, "ForeArm_L",
            "treatment uses the currently selected treatable wound")
        T.equal(treatmentCalls[#treatmentCalls].options.consumeItem, true,
            "direct treatment requires actual item consumption")

        patient.wound = {
            type = "laceration", bandaged = false, bleedingRate = 0.01, damage = 10,
        }
        donor.inventory.items.bandage = { id = "bandage", type = "Base.Bandage", stack = 1 }
        local staleOffer = Aid.Offer(donor, patient, { action = "transfer_bandage" })
        donor.inventory.items.bandage = nil
        local stale, staleReason = Aid.Execute(donor, patient, staleOffer)
        T.equal(stale, false, "execution revalidates the live item")
        T.equal(staleReason, "missing_bandage", "stale item is rejected truthfully")

        donor.inventory.items.bandage = { id = "bandage", type = "Base.Bandage", stack = 1 }
        patient.x = 20
        local far = Aid.Inspect(donor, patient, { action = "transfer_bandage" })
        T.equal(far.reachability.reachable, false, "inspection rejects unreachable aid")
        T.equal(far.reason, "out_of_range", "unreachable reason is explicit")
        patient.x = 11

        donor.social.relationship = { state = "enemy", approval = -80, trust = -50 }
        local refused, refusedReason, refusalInspection = Aid.Offer(
            donor, patient, { action = "transfer_bandage" })
        T.equal(refused, nil, "hostile helper does not receive an aid offer")
        T.equal(refusedReason, "aid_refused", "social refusal has an explicit reason")
        T.equal(refusalInspection.outcome, "refuse",
            "inspection exposes a context-derived refusal outcome")

        donor.social.relationship = { state = "neutral", approval = 0, trust = 0 }
        donor.social.disposition = {
            compassion = 0.50, aggression = 0.20, loyalty = 0.40, materialism = 0.55,
        }
        donor.social.demeanor = { scarcityAnxiety = 0.60 }
        firstAidLevel = 0
        local scarcity = Aid.Inspect(donor, patient, { action = "transfer_bandage" })
        T.equal(scarcity.inventory.bandageCount, 1,
            "inspection reports current physical bandage stock")
        T.equal(scarcity.social.policy, "disappointed",
            "stock scarcity and materialism affect the social policy")
        T.equal(scarcity.outcome, "refuse",
            "scarcity can produce a distinct refusal outcome")

        donor.social.disposition.compassion = 0.30
        donor.social.demeanor.scarcityAnxiety = 0.10
        firstAidLevel = 4
        isMedic = true
        local clinical = Aid.Inspect(donor, patient, { action = "transfer_bandage" })
        T.equal(clinical.social.policy, "clinical",
            "medical role and skill select a distinct clinical policy")
        T.equal(clinical.social.role, "medic", "inspection exposes medical role")

        authority = false
        local unauthorized = Aid.Inspect(donor, patient)
        T.equal(unauthorized.reason, "not_authority",
            "inspection is server-authority gated")
        local unauthorizedExecution, unauthorizedReason = Aid.Execute(donor, patient, {})
        T.equal(unauthorizedExecution, false, "execution is server-authority gated")
        T.equal(unauthorizedReason, "not_authority", "unauthorized execution reason is explicit")
    end)

    T.test("semantic_input_entity_candidates", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local originalPNC = PNC
        PNC = {
            Network = {
                ClientState = {
                    snapshots = {
                        known = { name = "Private snapshot label" },
                        verified = {
                            name = "Unverified snapshot label",
                            verifiedName = "Verified snapshot name",
                        },
                        unknown = { name = "Unknown snapshot label" },
                        callbackError = { name = "Callback error label" },
                    },
                    npcPresentations = {
                        known = { state = "known", displayName = "Known snapshot" },
                        verified = { state = "unknown" },
                        unknown = { state = "unknown" },
                        callbackError = { state = "unknown" },
                    },
                },
            },
            NPCIdentityPresentation = {
                IsNameKnown = function(snapshot)
                    if snapshot.name == "Callback error label" then
                        error("identity service unavailable")
                    end
                    return snapshot.verifiedName ~= nil
                end,
                GetName = function(snapshot)
                    return snapshot.verifiedName
                        or snapshot.name == "Private snapshot label"
                            and "Identity service name" or nil
                end,
            },
        }

        local EntityCandidates = T.load(
            "ProjectHoomans", "client",
            "PNC/ConvoEngine/Dialogue/Input_EntityCandidates.lua"
        )

        local source = {
            semanticEntityCandidates = {
                { id = "npc:alice", name = "Explicit Alice", source = "authored" },
                { id = "explicit-only", name = "Explicit Entity" },
                { id = "npc:alice", name = "Duplicate Alice" },
                { id = "", name = "Invalid Entity" },
            },
            identityState = "known",
            npcID = "npc:alice",
            npcName = "Alice",
            npcFirstName = "Alice",
            npcFullName = "Alice Example",
            playerNameKnown = true,
            playerName = "Player",
            playerFirstName = "Player",
            characterUUID = "player-guid",
        }
        local candidates = EntityCandidates.Build({
            spec = { npcID = "npc:alice" },
            session = { characterUUID = "player-guid" },
        }, source)

        local function find(id)
            for index = 1, #candidates do
                if candidates[index].id == id then return candidates[index] end
            end
            return nil
        end

        T.equal(find("npc:alice").name, "Explicit Alice",
            "explicit candidate remains first when its ID duplicates conversation NPC")
        T.equal(find("explicit-only").name, "Explicit Entity",
            "explicit semantic entities are preserved")
        T.equal(find("player:player-guid").entityType, "player",
            "known player identity uses the bound character UUID")
        T.equal(find("known").name, "Identity service name",
            "known presentations use the identity gateway name")
        T.equal(find("verified").name, "Verified snapshot name",
            "snapshot names require identity gateway confirmation")
        T.equal(find("unknown"), nil,
            "unverified snapshot names are excluded")
        T.equal(find("callbackError"), nil,
            "identity gateway failure does not expose a snapshot name")
        T.equal(find(""), nil,
            "empty candidate IDs are rejected")

        local snapshots = {}
        local presentations = {}
        for index = 1, 70 do
            local id = "known-" .. tostring(index)
            snapshots[id] = { name = "Person " .. tostring(index) }
            presentations[id] = {
                state = "known",
                displayName = "Known Person " .. tostring(index),
            }
        end
        PNC.Network.ClientState.snapshots = snapshots
        PNC.Network.ClientState.npcPresentations = presentations
        local bounded = EntityCandidates.Build({}, {})
        local snapshotCandidates = 0
        for index = 1, #bounded do
            if bounded[index].source == "known_snapshot" then
                snapshotCandidates = snapshotCandidates + 1
            end
        end
        T.equal(snapshotCandidates, 64,
            "ambient known snapshot candidates remain capped at 64")

        PNC = originalPNC
    end)

    T.test("semantic_intent_dataset", function()
        -- End-to-end Tier-3 IntentClassifier + ProjectHoomans compiled intent dataset smoke test.
        package.path = "./tests/?.lua;./tests/?/init.lua;./Contents/mods/ProjectHoomans/" .. T.runtime("ProjectHoomans") .. "/media/lua/shared/?.lua;/home/psychopatz/Zomboid/Workshop/psychopatzCore/Contents/mods/PsychopatzCore/common/media/lua/shared/?.lua;" .. package.path

        -- uses shared kernel T

        local Registry = require "PsychopatzCore/Semantics/PsychopatzSemanticRegistry"
        local Parser = require "PsychopatzCore/Semantics/PsychopatzSemanticParser"
        local Classifier = require "PsychopatzCore/Semantics/PsychopatzSemanticIntentClassifier"

        Registry.Reset()
        Classifier.ResetDatasets()
        local ds = require "PNC/ConvoEngine/Intents/IntentDataset_EN"
        Classifier.RegisterDataset("project_hoomans_en", ds)

        local participants = {
            { id = "npc_meghan", name = "Meghan patz", firstName = "Meghan" },
            { id = "npc_rory", name = "Rory patz", firstName = "Rory" },
        }

        -- 1) Exact user screenshot failure: "come lets goo" -> FOLLOW!
        local ir1 = Parser.Parse("come lets goo", { groupParticipants = participants })
        T.equal(ir1.action, "FOLLOW", "come lets goo resolves to FOLLOW")
        T.truthy((ir1.confidence or 0) >= 0.68, "come lets goo has high confidence")

        -- 2) Named individual + colloquial idiom + expressive elongation:
        local ir2 = Parser.Parse("Meghan, come lets goo!", { groupParticipants = participants })
        T.equal(ir2.action, "FOLLOW", "Meghan, come lets goo -> FOLLOW")
        T.equal(ir2.extensions.audienceScope.scope, "INDIVIDUAL", "targets individual")
        T.equal(ir2.extensions.audienceScope.targetIDs[1], "npc_meghan", "targets Meghan")

        -- 3) Group broadcast + idiom:
        local ir3 = Parser.Parse("you all roll out", { groupParticipants = participants })
        T.equal(ir3.action, "FOLLOW", "you all roll out -> FOLLOW")
        T.equal(ir3.extensions.audienceScope.scope, "GROUP", "group scope")

        -- 4) Diverse survival idioms across intents:
        T.equal(Parser.Parse("chill here").action, "STAY", "chill here -> STAY")
        T.equal(Parser.Parse("watch my six").action, "GUARD", "watch my six -> GUARD")
        T.equal(Parser.Parse("patch me up").action, "HEAL", "patch me up -> HEAL")
        T.equal(Parser.Parse("clear the bodies").action, "HAUL_CORPSES", "clear the bodies -> HAUL_CORPSES")
        T.equal(Parser.Parse("check your bag").action, "OPEN_INVENTORY", "check your bag -> OPEN_INVENTORY")
        T.equal(Parser.Parse("hit the sack").action, "SLEEP", "hit the sack -> SLEEP")
        T.equal(Parser.Parse("back to base").action, "CAMP", "back to base -> CAMP")

        -- 5) Typo-tolerant char 3-gram prototype match:
        T.equal(Parser.Parse("watch my bck").action, "GUARD", "typo 'watch my bck' -> GUARD")
        T.equal(Parser.Parse("patche me up").action, "HEAL", "typo 'patche me up' -> HEAL")

        -- 6) Negation + idiom inversion:
        local irNeg = Parser.Parse("don't roll out")
        T.equal(irNeg.action, "STAY", "don't roll out -> STAY")
        T.equal(irNeg.polarity, "negative", "negative polarity preserved")

        -- 7) Gibberish rejection (must NOT false-positive!):
        local irGib1 = Parser.Parse("purple elephant saxophone")
        T.equal(irGib1.confidence, 0, "gibberish 1 rejected cleanly")
        local irGib2 = Parser.Parse("asdf qwerty zxcv")
        T.equal(irGib2.confidence, 0, "gibberish 2 rejected cleanly")

        print("pnc_semantic_intent_dataset_smoke: OK")
    end)

    T.test("semantic_interaction_arbitration_capacity", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PNC = {}

        local Providers = require "PNC/ConvoEngine/Interaction/Providers"
        local Catalog = require "PNC/ConvoEngine/Interaction/Catalog"
        local Arbitration = require "PNC/ConvoEngine/Interaction/Arbitration"

        Catalog.ResetDraftOverlay()

        local function add(id, wanted)
            local ok, reason = Catalog.Behaviors.RegisterDraft({
                id = id,
                owner = "CapacityTest",
                act = "ACKNOWLEDGE",
                mode = "one_shot",
                stimuli = { "TASK_EVENT" },
                requiredCapabilities = {},
                outputs = {},
                when = {
                    path = "stimulus.semantic.intent",
                    op = "eq",
                    value = wanted,
                },
                baseRelevance = 1,
                modifiers = {},
            })
            T.truthy(ok, reason or id)
        end

        for index = 1, 24 do
            add(
                string.format("behavior.capacity.ineligible_%02d", index),
                "NOT_THE_CURRENT_INTENT_" .. tostring(index)
            )
        end
        add("behavior.capacity.valid_last", "CAPACITY_MATCH")

        local root = {
            stimulus = {
                type = "TASK_EVENT",
                semantic = {
                    intent = "CAPACITY_MATCH",
                },
            },
            actor = Providers.NormalizeActor({
                id = "npc-capacity",
                capabilities = {},
                disposition = {},
                condition = {},
                activity = {},
            }, "capacity.test"),
        }

        local rows = Arbitration.OneShotBehaviorRows(root)
        T.truthy(#rows <= Arbitration.MAX_ONE_SHOT_CANDIDATES,
            "one-shot arbitration output remains bounded")

        local selected = Arbitration.SelectedBehavior(rows)
        T.truthy(selected, "eligible behavior survives catalog growth")
        T.equal(selected.id, "behavior.capacity.valid_last",
            "registration order cannot starve later eligible behavior")
        T.truthy(selected.eligible,
            "retained late behavior passed its semantic predicate")

        Catalog.ResetDraftOverlay()
    end)

    T.test("semantic_interaction_lifecycle", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PNC = {}
        local Lifecycle = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Interaction/Lifecycle.lua"
        )
        local Envelope = Lifecycle.Envelope

        local context = {
            actorID = "player:one",
            targetID = "npc:mara",
            playerUUID = "player-one",
            topic = "camp",
            worldHour = 100,
        }
        local typed = Envelope.TypedText(
            { speechAct = "greeting", topic = "camp" }, context
        )
        local button = Envelope.SemanticChoice({
            semantic = { act = "GREET", topic = "camp" },
        }, context)
        local emote = Envelope.Emote({ id = "wavehi" }, context)

        T.truthy(typed, "typed input creates an envelope")
        T.truthy(button, "semantic choice creates an envelope")
        T.truthy(emote, "emote creates an envelope")
        T.equal(typed.source, "typed_text", "typed source is preserved")
        T.equal(button.source, "semantic_choice", "button source is preserved")
        T.equal(emote.source, "emote", "emote source is preserved")
        T.equal(typed.act, "GREET", "typed greeting is canonical")
        T.truthy(Envelope.Equivalent(typed, button),
            "typed and button meaning converges")
        T.truthy(Envelope.Equivalent(button, emote),
            "button and emote meaning converges")

        local bounded = Envelope.Build({
            source = "world_event",
            event = { id = "event:one", type = "combat", factRefs = {
                "f1", "f2", "f3", "f4", "f5", "f6", "f7", "f8", "f9",
            } },
            actorID = "npc:mara",
            targetID = "player-one",
        })
        T.equal(#bounded.factRefs, Lifecycle.LIMITS.factRefs,
            "event references are bounded")
        T.equal(bounded.act, "REACT", "known events bypass NLU")
        T.falsy(Envelope.Build({ source = "typed_text" }),
            "malformed envelope without an act is rejected")

        local nonAuthoritative = Lifecycle.New({ authoritative = false })
        local rejected, rejectedReason = Lifecycle.Apply(
            nonAuthoritative,
            typed,
            { meaningful = true }
        )
        T.falsy(rejected, "non-authoritative stores cannot mutate lifecycle state")
        T.equal(rejectedReason, "lifecycle_not_authoritative",
            "non-authoritative mutation is rejected explicitly")
        local rejectedEvent, rejectedEventReason = Lifecycle.RegisterSharedEvent(
            nonAuthoritative,
            { id = "world:client-only:1", type = "test" }
        )
        T.falsy(rejectedEvent, "non-authoritative stores cannot register events")
        T.equal(rejectedEventReason, "lifecycle_not_authoritative",
            "event registration requires lifecycle authority")

        local store = Lifecycle.New({ worldHour = 100 })
        local npcSpeech = Lifecycle.RecordNPCSpeech(store, {
            npcID = "npc:mara",
            targetID = "player:one",
            playerUUID = "player-one",
            act = "REQUEST",
            topic = "water",
            beatID = "beat:water",
            responsePlanID = "plan:water",
            expectedReplies = { "yes", "no" },
            worldHour = 100,
        })
        T.truthy(npcSpeech and npcSpeech.persisted,
            "NPC speech creates durable semantic beat state")
        T.truthy(npcSpeech.thread.activeBeat,
            "NPC speech retains active beat provenance")
        T.falsy(npcSpeech.thread.activeBeat.renderedText,
            "NPC provenance does not persist rendered prose")

        local interrupted = Lifecycle.Apply(store, Envelope.TypedText({
            speechAct = "REACT", topic = "danger",
        }, context), {
            beatID = "beat:danger",
            meaningful = true,
        })
        T.equal(#interrupted.thread.topicStack, 1,
            "new topic suspends the previous beat")
        T.equal(interrupted.thread.activeBeat.id, "beat:danger",
            "interruption installs the new active beat")
        local resolvedDanger = Lifecycle.Apply(store, Envelope.TypedText({
            speechAct = "ACK", topic = "danger",
        }, context), {
            resolveBeat = true,
            meaningful = true,
            worldHour = 101,
        })
        local resumedTopic = Lifecycle.Apply(store, Envelope.TypedText({
            speechAct = "ACK", topic = "water",
        }, context), {
            resumeTopic = true,
            meaningful = true,
            worldHour = 101,
        })
        T.truthy(resolvedDanger, "interrupted topic can resolve")
        T.equal(resumedTopic.thread.activeBeat.id, "beat:water",
            "resolved interruption resumes the suspended beat")

        local closed = Lifecycle.Close(store, "player-one", "npc:mara", {
            worldHour = 102,
        })
        T.equal(closed.reason, "suspended", "UI close suspends meaningful context")
        local resumed = Lifecycle.Resume(store, "player-one", "npc:mara", {
            worldHour = 120,
        })
        T.equal(resumed.thread.status, "ACTIVE", "suspended context rehydrates")

        local sharedID = Lifecycle.RegisterSharedEvent(store, {
            id = "world:helicopter:1", type = "aircraft", occurredAt = 120,
        })
        local sharedAgain = Lifecycle.RegisterSharedEvent(store, {
            id = "world:helicopter:1", type = "aircraft", occurredAt = 120,
        })
        T.equal(sharedID, sharedAgain, "shared event payload is canonicalized once")

        for index = 1, 200 do
            Lifecycle.Apply(store, Envelope.TypedText({
                speechAct = "ACK", topic = "danger",
            }, context), { meaningful = true, worldHour = 120 + index / 24 })
        end
        local metrics = Lifecycle.Metrics(store)
        T.equal(metrics.maxRecentTurns, Lifecycle.LIMITS.turns,
            "long conversations retain only bounded recent turns")
        T.equal(metrics.pairRecords, 1,
            "one meaningful player/NPC pair remains materialized")
        T.truthy(metrics.pairCapsuleBytes < 12000,
            "compacted pair capsule remains bounded")

        local otherPlayer = Lifecycle.New({ worldHour = 100 })
        local trivial = Lifecycle.Apply(otherPlayer, Envelope.Emote({
            id = "wavehi",
        }, {
            actorID = "player:two",
            targetID = "npc:mara",
            playerUUID = "player-two",
        }), {})
        T.falsy(trivial.persisted, "trivial interaction leaves no pair capsule")
        T.equal(Lifecycle.Metrics(otherPlayer).pairRecords, 0,
            "absence remains the default for trivial interaction")

        local private = Lifecycle.Project(store, "player-one", "npc:mara")
        local unrelated = Lifecycle.Project(store, "player-two", "npc:mara")
        T.truthy(private.thread, "owner receives the private thread projection")
        T.falsy(unrelated.thread, "unrelated player receives no private context")
        T.equal(metrics.dormantTickWork, 0,
            "dormant actors perform no lifecycle tick work")
    end)

    T.test("semantic_interaction_lifecycle_transient", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PNC = {}
        local Lifecycle = T.load(
            "ProjectHoomans", "shared",
            "PNC/ConvoEngine/Interaction/Lifecycle.lua"
        )
        local Envelope = Lifecycle.Envelope

        local function countKeys(value)
            local count = 0
            for _ in pairs(value or {}) do count = count + 1 end
            return count
        end

        local function transientSpeech(store, suffix)
            suffix = suffix or "one"
            return Lifecycle.RecordNPCSpeech(store, {
                npcID = "npc:mara",
                targetID = "player:one",
                playerUUID = "player-one",
                act = "REACT",
                topic = "combat",
                beatID = "beat:kill:" .. suffix,
                responsePlanID = "semantic.combat.kill.witness.supportive",
                eventType = "zombie_kill_witnessed",
                eventRef = "combat:kill:" .. suffix,
                flowID = "social:zombie_kill_witnessed",
                realizationID = "semantic.combat.reaction.kill_witness_supportive_01",
                offerIDs = {
                    "semantic.followup.event.happened",
                    "semantic.followup.event.quantity",
                    "semantic.followup.event.health",
                    "semantic.followup.event.next",
                },
                factRefs = { "combat:kill:" .. suffix },
                worldHour = 100,
                meaningful = false,
                transient = true,
                ttlHours = 15 / 3600,
            })
        end

        local store = Lifecycle.New({ worldHour = 100 })
        local transient = transientSpeech(store, "one")
        T.truthy(transient and transient.accepted,
            "transient NPC speech is accepted")
        T.falsy(transient.persisted,
            "transient NPC speech is not persisted")
        T.equal(transient.reason, "transient_state",
            "transient reason is explicit")

        local projected = Lifecycle.Project(store, "player-one", "npc:mara")
        T.truthy(projected.thread and projected.thread.activeBeat,
            "transient beat remains projectable for immediate follow-up")
        T.equal(projected.thread.activeBeat.eventRef, "combat:kill:one",
            "transient projection retains event reference")
        T.equal(#(projected.thread.activeBeat.offerIDs or {}), 4,
            "transient projection retains follow-up offers")

        local exported = Lifecycle.Export(store)
        T.equal(countKeys(exported.pairs), 0,
            "transient kill speech exports no pair capsule")
        T.equal(countKeys(exported.sharedEvents), 0,
            "transient kill speech exports no shared event capsule")
        T.equal(Lifecycle.Metrics(store).applied, 0,
            "transient kill speech does not increment exported applied metrics")

        local closed = Lifecycle.Close(
            store, "player-one", "npc:mara", { worldHour = 100.001 }
        )
        T.equal(closed.reason, "transient_closed",
            "closing transient speech never promotes it")
        exported = Lifecycle.Export(store)
        T.equal(countKeys(exported.pairs), 0,
            "closed transient speech remains absent from persistence")

        local promoteStore = Lifecycle.New({ worldHour = 100 })
        transientSpeech(promoteStore, "two")
        local followUp = Lifecycle.Apply(
            promoteStore,
            Envelope.TypedText({
                speechAct = "QUESTION",
                topic = "combat",
            }, {
                actorID = "player:one",
                targetID = "npc:mara",
                playerUUID = "player-one",
                topic = "combat",
                worldHour = 100.001,
            }),
            {
                meaningful = true,
                worldHour = 100.001,
            }
        )
        T.truthy(followUp and followUp.persisted,
            "real player follow-up may promote transient context")
        local promoted = Lifecycle.Export(promoteStore)
        T.equal(countKeys(promoted.pairs), 1,
            "only the real follow-up creates a durable pair capsule")
        T.equal(countKeys(promoted.sharedEvents), 1,
            "promoted event reference is registered only after follow-up")
        T.truthy(promoted.sharedEvents["combat:kill:two"],
            "promoted event identity remains grounded")

        local expiryStore = Lifecycle.New({ worldHour = 100 })
        transientSpeech(expiryStore, "three")
        expiryStore.worldHour = 101
        local maintenance = Lifecycle.Maintenance(expiryStore, 1)
        T.equal(maintenance.expired, 1,
            "bounded maintenance expires transient state")
        T.falsy(Lifecycle.Project(expiryStore, "player-one", "npc:mara").thread,
            "expired transient beat is gone")
    end)

    T.test("semantic_interaction_persistence", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PNC = {}
        local modData = {}
        ModData = {
            get = function(key) return modData[key] end,
            getOrCreate = function(key)
                modData[key] = modData[key] or {}
                return modData[key]
            end,
        }
        Events = {
            OnInitGlobalModData = { Add = function() end },
        }

        local Lifecycle = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Interaction/Lifecycle.lua"
        )
        local Persistence = T.load(
            "ProjectHoomans",
            "server",
            "PNC/Conversation/PNC_InteractionLifecyclePersistence.lua"
        )
        Persistence.Load(true)

        local transient = Persistence.RecordNPCSpeech({
            npcID = "npc-transient",
            targetID = "player-one",
            playerUUID = "player-one",
            act = "REACT",
            topic = "combat",
            beatID = "beat:kill:transient",
            responsePlanID = "semantic.combat.kill.witness.practical",
            eventType = "zombie_kill_witnessed",
            eventRef = "combat:kill:transient",
            factRefs = { "combat:kill:transient" },
            offerIDs = { "semantic.followup.event.happened" },
            worldHour = 99,
            meaningful = false,
            transient = true,
            ttlHours = 15 / 3600,
        })
        T.truthy(transient and transient.accepted and not transient.persisted,
            "transient NPC speech remains live without persistence")
        T.falsy(Persistence.Dirty,
            "transient NPC speech does not dirty ModData")
        local transientSaved, transientSaveReason = Persistence.Save(false)
        T.falsy(transientSaved,
            "transient-only lifecycle has nothing to save")
        T.equal(transientSaveReason, "not_dirty",
            "transient-only save remains clean")
        T.falsy(modData[Persistence.MODDATA_KEY],
            "transient-only lifecycle creates no ModData payload")
        T.truthy(Persistence.Project("player-one", "npc-transient").thread,
            "transient lifecycle remains projectable for follow-up")
        T.equal(
            Persistence.Close("player-one", "npc-transient", {
                worldHour = 99.001,
            }).reason,
            "transient_closed",
            "closing transient lifecycle does not promote it"
        )

        local envelope = Lifecycle.Envelope.TypedText({
            speechAct = "REQUEST",
            topic = "water",
        }, {
            actorID = "player-one",
            targetID = "npc-mara",
            playerUUID = "player-one",
            worldHour = 100,
        })
        local applied = Persistence.Apply(envelope, {
            meaningful = true,
            beatID = "beat:water",
            worldHour = 100,
        })
        T.truthy(applied and applied.persisted,
            "server lifecycle persistence accepts meaningful state")
        T.truthy(Persistence.Dirty, "meaningful lifecycle state marks ModData dirty")

        local saved = Persistence.Save(false)
        T.truthy(saved, "lifecycle persistence writes its ModStorage shard")
        T.equal(PNC.Storage.Read(Persistence.MODDATA_KEY).schema,
            Lifecycle.SCHEMA,
            "saved lifecycle root carries the lifecycle schema")

        Persistence.Loaded = false
        Persistence.Load(true)
        local projection = Persistence.Project("player-one", "npc-mara")
        T.truthy(projection.thread,
            "server lifecycle rehydrates a meaningful pair capsule")
        T.equal(projection.thread.activeBeat.id, "beat:water",
            "rehydration preserves semantic beat provenance")

        local closed = Persistence.Close("player-one", "npc-mara", {
            worldHour = 101,
        })
        T.equal(closed.reason, "suspended",
            "closing a meaningful pair suspends its semantic capsule")
        Persistence.Save(false)
        Persistence.Loaded = false
        Persistence.Load(true)
        projection = Persistence.Project("player-one", "npc-mara")
        T.equal(projection.thread.status, "SUSPENDED",
            "save-backed rehydration preserves suspension status")

        local resumed = Persistence.Resume("player-one", "npc-mara", {
            worldHour = 120,
        })
        T.equal(resumed.reason, "resumed",
            "server persistence resumes a non-expired semantic capsule")
        Persistence.Save(false)
        Persistence.Loaded = false
        Persistence.Load(true)
        projection = Persistence.Project("player-one", "npc-mara")
        T.equal(projection.thread.status, "ACTIVE",
            "resume status is written to the authoritative pair capsule")
    end)

    T.test("semantic_interaction_provider", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PNC = {}

        local Predicate = require "PNC/Semantics/PNC_SemanticPredicate"
        local SuggestionPredicates = require
            "PNC/ConvoEngine/Dialogue/SuggestionPredicates"
        local Stimulus = require "PNC/ConvoEngine/Interaction/Stimulus"
        local Providers = require "PNC/ConvoEngine/Interaction/Providers"

        T.truthy(Predicate == SuggestionPredicates,
            "suggestions and interactions share one semantic predicate contract")

        local stimulus, stimulusReason = Stimulus.Normalize({
            type = "NPC_SEMANTIC_ACT",
            source = {
                kind = "npc",
                actorID = "third-party-a",
                providerID = "third.party.test",
            },
            targets = { "third-party-b" },
            semantic = {
                intent = "SHARE_MEMORY",
                speechAct = "DISCLOSE",
                topic = "FORMER_JOB",
                factID = "fact.former_job.mechanic",
            },
        })
        T.truthy(stimulus, stimulusReason or "semantic stimulus validates")
        T.equal(stimulus.type, "NPC_SEMANTIC_ACT",
            "NPC semantic acts use the same typed stimulus contract")
        T.equal(stimulus.semantic.factID, "fact.former_job.mechanic",
            "typed stimulus carries grounded fact identity without wording")

        local invalid = Stimulus.Normalize({ type = "NOT_A_REAL_STIMULUS" })
        T.falsy(invalid, "unknown stimulus types are rejected")

        local contextProjection = Providers.ProjectDialogue({
            npcID = "mara",
            npcPersonality = {
                aggression = 0.8,
                confidence = 0.7,
                forgiveness = 0.3,
            },
            npcState = {
                activeBehavior = "idle",
                orderKind = "idle",
                needs = {
                    hunger = 0.25,
                    thirst = 0.4,
                    fatigue = 0.2,
                },
                conditionStats = {
                    stress = 0.1,
                },
                traits = {
                    Brave = true,
                },
            },
            relationshipState = "guarded",
            relationship = {
                familiarity = 2,
                approval = -10,
                respect = 5,
            },
            worldContext = {
                worldAgeHours = 120,
            },
            dialogueSituation = {
                npc = {
                    inCombat = false,
                    emotion = {
                        highest = "panic",
                        urgency = "critical",
                    },
                },
            },
            entry = {
                id = "mara",
                snapshot = {
                    knowledge = {},
                },
            },
        })
        T.equal(contextProjection.actor.id, "mara",
            "Project Hoomans projects into the generic actor contract")
        T.equal(contextProjection.actor.disposition.aggression, 0.8,
            "normalized actor keeps grounded aggression")
        T.equal(contextProjection.actor.condition.panic, 0.85,
            "production situation panic is normalized")
        T.equal(contextProjection.relationship.familiarity, 2,
            "relationship projection stays independent of actor implementation")
        T.equal(contextProjection.world.immediateDanger, false,
            "explicit false world state is preserved rather than becoming unknown")
        T.equal(contextProjection.provenance.actor,
            "projecthoomans.dialogue_context",
            "provider provenance identifies the Project Hoomans adapter seam")

        local unknownActor = Providers.NormalizeActor({
            id = "minimal",
        }, "synthetic.minimal")
        T.truthy(unknownActor.disposition.aggression == nil,
            "missing disposition stays unknown")
        T.truthy(unknownActor.condition.panic == nil,
            "missing condition stays unknown")
        T.truthy(unknownActor.capabilities.speech == nil,
            "missing capability stays unknown")

        local registered, adapterID = Providers.RegisterActorAdapter({
            id = "synthetic.third_party",
            priority = 10,
            CanAdapt = function(actor)
                return type(actor) == "table"
                    and actor.system == "third-party"
            end,
            ProjectActor = function(actor)
                return {
                    id = actor.id,
                    capabilities = {
                        speech = actor.canSpeak,
                        emote = actor.canEmote,
                    },
                    disposition = {
                        aggression = actor.temper,
                        confidence = actor.courage,
                    },
                    condition = {
                        panic = actor.fear,
                    },
                    activity = {
                        currentTask = actor.task,
                        idle = actor.task == "idle",
                    },
                    traits = actor.tags,
                }
            end,
            ProjectRelationship = function(actor, other)
                return {
                    familiarity = actor.familiarityByID
                        and actor.familiarityByID[other.id],
                    approval = actor.approvalByID
                        and actor.approvalByID[other.id],
                }
            end,
            ProjectKnowledge = function(actor)
                return {
                    available = true,
                    factRefs = actor.factRefs,
                }
            end,
        })
        T.truthy(registered, adapterID or "synthetic adapter registers")

        local external, externalReason = Providers.ProjectExternalContext(
            {
                system = "third-party",
                id = "npc-a",
                canSpeak = true,
                canEmote = false,
                temper = 0.9,
                courage = 0.6,
                fear = 0.15,
                task = "idle",
                tags = { "outsider" },
                familiarityByID = { ["npc-b"] = 4 },
                approvalByID = { ["npc-b"] = -20 },
                factRefs = { "fact.former_job.mechanic" },
            },
            { id = "npc-b" },
            {}
        )
        T.truthy(external, externalReason or "third-party projection succeeds")
        T.equal(external.actor.id, "npc-a",
            "third-party actor uses the common actor snapshot")
        T.equal(external.actor.disposition.aggression, 0.9,
            "third-party trait model normalizes to common disposition")
        T.equal(external.actor.capabilities.speech, true,
            "third-party speech capability is explicit")
        T.equal(external.actor.capabilities.emote, false,
            "third-party false capability remains false")
        T.equal(external.relationship.familiarity, 4,
            "third-party relationship uses the common relationship snapshot")
        T.equal(external.knowledge.factRefs[1],
            "fact.former_job.mechanic",
            "third-party knowledge retains grounded semantic fact identity")
        T.equal(external.provenance.actor, "synthetic.third_party",
            "third-party projection provenance is inspectable")

        local predicate = Predicate.Evaluate({
            all = {
                {
                    path = "actor.disposition.aggression",
                    op = "gte",
                    value = 0.8,
                },
                {
                    path = "actor.capabilities.speech",
                    op = "truthy",
                },
            },
        }, external)
        T.truthy(predicate.allowed,
            "common predicates evaluate third-party normalized state")

        local rejectedMembership = Predicate.Evaluate({
            path = "actor.traits",
            op = "contains",
            value = "Brave",
        }, external)
        T.falsy(rejectedMembership.allowed,
            "collection membership rejects an absent typed value")

        local absentMembership = Predicate.Evaluate({
            path = "actor.traits",
            op = "not_contains",
            value = "Brave",
        }, external)
        T.truthy(absentMembership.allowed,
            "negative collection membership accepts an absent typed value")

        local rejectedIn = Predicate.Evaluate({
            path = "actor.id",
            op = "in",
            values = { "npc-b", "npc-c" },
        }, external)
        T.falsy(rejectedIn.allowed,
            "in rejects a value absent from its typed collection")

        local privateResult = Predicate.Evaluate({
            path = "actor.secret.plan",
            op = "exists",
        }, external)
        T.equal(privateResult.status, "private",
            "shared predicate refuses private fields")
    end)

    T.test("semantic_interaction_registry", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PNC = {}

        local ConversationRegistry = require
            "PNC/ConvoEngine/Registry"
        local Catalog = require "PNC/ConvoEngine/Interaction/Catalog"
        local Behaviors = Catalog.Behaviors
        local Beats = Catalog.Beats

        T.equal(#Behaviors.List(), 30,
            "generated Conversation source registers thirty reusable behaviors")
        T.equal(#Beats.List(), 3,
            "generated Conversation source registers three initial beats")

        local warn = Behaviors.Get("behavior.warn")
        T.truthy(warn, "warn behavior is registered")
        local canonicalWarn
        for index = 1, #(ConversationRegistry.BEHAVIORS or {}) do
            if ConversationRegistry.BEHAVIORS[index].id == "behavior.warn" then
                canonicalWarn = ConversationRegistry.BEHAVIORS[index]
                break
            end
        end
        T.truthy(warn == canonicalWarn,
            "interaction catalog returns the canonical generated behavior object")
        T.equal(warn.act, "WARN",
            "warn behavior preserves its semantic behavior act")
        T.equal(warn.mode, "beat",
            "warn behavior remains beat-bound")
        T.equal(warn.outputs.speech.dialogueAct, "BOUNDARY_WARNING",
            "warn speech output preserves its dialogue act")
        T.equal(warn.outputs.speech.contentTemplateID,
            "social.hostile_boundary",
            "warn behavior references ordinary Dialogue Content")
        T.falsy(warn.labelKey,
            "structural behavior definitions do not own localized labels")

        local argument = Beats.Get("beat.argument_escalation")
        T.truthy(argument, "argument escalation beat is registered")
        T.equal(#argument.candidates, 4,
            "argument escalation exposes bounded behavior candidates")
        T.equal(argument.candidates[1].behavior, "behavior.warn",
            "argument beat references reusable behavior ids")
        T.falsy(argument.labelKey,
            "structural beat definitions do not own localized labels")

        local badBehavior, behaviorReason = Behaviors.Validate({
            id = "behavior.bad",
            act = "BAD",
            mode = "beat",
            stimuli = { "HUMAN_UTTERANCE" },
            requiredCapabilities = { "speech" },
            outputs = {
                speech = {
                    dialogueAct = "BAD",
                    contentTemplateID = "social.hostile_boundary",
                },
            },
            baseRelevance = 2,
        })
        T.falsy(badBehavior, "out-of-range behavior relevance is rejected")
        T.equal(behaviorReason, "behavior_relevance_invalid",
            "behavior validation reports the precise invalid relevance")

        local badBeat, beatReason = Beats.Validate({
            id = "beat.bad",
            stimuli = { "HUMAN_UTTERANCE" },
            entry = {
                path = "stimulus.semantic.intent", op = "eq", value = "INSULT",
            },
            maintain = { path = "scene.ended", op = "falsy" },
            exit = { path = "scene.ended", op = "truthy" },
            candidates = {
                { behavior = "behavior.missing", relevance = 0.5 },
            },
            maxTurns = 1,
            cooldownTurns = 0,
            labelKey = "UI_Bad_Beat",
        })
        T.falsy(badBeat, "beat cannot reference an unknown behavior")
        T.equal(beatReason, "beat_behavior_unknown:behavior.missing",
            "beat validation reports its missing behavior reference")

        local draft = {
            id = "beat.lab_test",
            owner = "SemanticLab",
            version = 1,
            stimuli = { "HUMAN_UTTERANCE" },
            entry = {
                path = "stimulus.semantic.intent", op = "eq", value = "INSULT",
            },
            maintain = { path = "scene.ended", op = "falsy" },
            exit = { path = "scene.ended", op = "truthy" },
            candidates = {
                { behavior = "behavior.warn", relevance = 0.8 },
            },
            maxTurns = 2,
            cooldownTurns = 0,
            labelKey = "UI_Lab_Test_Beat",
        }
        local validDraft, normalized = Beats.Validate(draft)
        T.truthy(validDraft, "harness-style beat draft validates through production registry")
        T.equal(normalized.candidates[1].behavior, "behavior.warn",
            "validated draft retains production behavior reference")
        local registeredDraft, registered = Beats.RegisterDraft(draft)
        T.truthy(registeredDraft, "valid beat draft can register worker-locally")
        T.truthy(Beats.Get("beat.lab_test") == registered,
            "registered draft is available from the production registry")
    end)

    T.test("semantic_interaction_scene", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PNC = {}

        local Providers = require "PNC/ConvoEngine/Interaction/Providers"
        require "PNC/ConvoEngine/Dialogue/ResponseCatalog"
        local Scene = require "PNC/ConvoEngine/Interaction/Scene"

        local registered, reason = Providers.RegisterActorAdapter({
            id = "synthetic.scene_actor",
            priority = 50,
            CanAdapt = function(actor)
                return type(actor) == "table" and actor.system == "scene-test"
            end,
            ProjectActor = function(actor)
                return {
                    id = actor.id,
                    capabilities = {
                        speech = actor.canSpeak,
                        emote = actor.canEmote,
                    },
                    disposition = {
                        aggression = actor.aggression,
                        confidence = actor.confidence,
                        forgiveness = actor.forgiveness,
                        sociability = actor.sociability,
                        empathy = actor.empathy,
                    },
                    condition = {
                        panic = actor.panic,
                    },
                    activity = {
                        currentTask = actor.task or "idle",
                        idle = (actor.task or "idle") == "idle",
                    },
                    traits = actor.tags,
                }
            end,
            ProjectRelationship = function(actor, other)
                other = type(other) == "table" and other or {}
                return {
                    familiarity = actor.familiarityByID
                        and actor.familiarityByID[other.id],
                    approval = actor.approvalByID
                        and actor.approvalByID[other.id],
                    trust = actor.trustByID
                        and actor.trustByID[other.id],
                }
            end,
            ProjectKnowledge = function(actor)
                return {
                    available = true,
                    factRefs = actor.factRefs or {},
                }
            end,
        })
        T.truthy(registered, reason or "scene adapter registers")

        local function actor(id, spec)
            spec = spec or {}
            return {
                system = "scene-test",
                id = id,
                canSpeak = spec.canSpeak ~= false,
                canEmote = spec.canEmote ~= false,
                aggression = spec.aggression or 0.3,
                confidence = spec.confidence or 0.5,
                forgiveness = spec.forgiveness or 0.5,
                sociability = spec.sociability or 0.5,
                empathy = spec.empathy or 0.5,
                panic = spec.panic or 0,
                task = spec.task or "idle",
                familiarityByID = spec.familiarityByID or {},
                approvalByID = spec.approvalByID or {},
                trustByID = spec.trustByID or {},
                factRefs = spec.factRefs or {},
                tags = spec.tags or {},
            }
        end

        local memoryFact = "fact.former_job.mechanic"
        local newsFact = "fact.world.helicopter.recent"
        local dangerEvent = "event.zombie_breach.1"

        local source = actor("npc-a", {
            factRefs = { memoryFact, newsFact },
            sociability = 0.6,
            empathy = 0.5,
            familiarityByID = { ["npc-b"] = 3, ["npc-c"] = 2 },
        })
        local curious = actor("npc-b", {
            sociability = 0.9,
            empathy = 0.1,
            familiarityByID = { ["npc-a"] = 3, ["npc-c"] = 2 },
            approvalByID = { ["npc-a"] = 10 },
        })
        local empathic = actor("npc-c", {
            sociability = 0.2,
            empathy = 0.9,
            familiarityByID = { ["npc-a"] = 3, ["npc-b"] = 2 },
        })

        -- Two-NPC scene: semantic memory disclosure goes directly to the responder.
        local scene, sceneReason = Scene.New({
            id = "scene.memory.followup",
            participants = {
                { id = "npc-a", actor = source },
                { id = "npc-b", actor = curious },
            },
            perceived = true,
            distance = 8,
            topic = "FORMER_JOB",
            world = { immediateDanger = false },
            worldEvents = { dangerEvent },
        })
        T.truthy(scene, sceneReason or "memory scene opens")

        local followup, followupReason = scene:EmitSemanticAct({
            sourceID = "npc-a",
            responderID = "npc-b",
            intent = "SHARE_MEMORY",
            speechAct = "DISCLOSE",
            topic = "FORMER_JOB",
            factID = memoryFact,
        })
        T.truthy(followup, followupReason or "memory disclosure handled")
        T.equal(followup.stimulus.type, "NPC_SEMANTIC_ACT",
            "NPC-to-NPC scene uses direct semantic stimulus")
        T.truthy(followup.stimulus.text == nil,
            "NPC semantic acts carry no generated text for reparsing")
        T.equal(followup.interactionPlan.behaviorID,
            "behavior.ask_memory_followup",
            "sociable responder asks a grounded follow-up")
        T.equal(followup.interactionPlan.groundedFactRefs[1], memoryFact,
            "interaction plan retains grounded fact identity")
        T.truthy(type(followup.presentation.speech) == "table",
            "perceived scene realizes the selected speech output")
        T.equal(followup.presentation.speech.phraseSemanticTemplateID,
            "interaction.memory.followup",
            "speech uses ordinary Dialogue Content")
        T.truthy(followup.presentation.speech.fallback ~= nil,
            "speech realization produced visible wording")
        T.truthy(followup.semanticHistoryEvent.text == nil,
            "scene history event contains no rendered transcript text")

        local snap = scene:Snapshot()
        T.equal(snap.semanticHistoryCount, 1,
            "scene stores one bounded semantic history row")
        T.equal(snap.semanticHistory[1].factID, memoryFact,
            "semantic history stores fact identity")
        T.truthy(snap.semanticHistory[1].text == nil,
            "snapshot does not persist generated prose")
        T.falsy(snap.transcriptStored,
            "scene explicitly reports no transcript persistence")

        -- Same SHARE_MEMORY stimulus, different responder state: acknowledge instead.
        local empathicScene, empathicReason = Scene.New({
            id = "scene.memory.ack",
            participants = {
                { id = "npc-a", actor = source },
                { id = "npc-c", actor = empathic },
            },
            perceived = true,
            distance = 8,
            topic = "FORMER_JOB",
            world = { immediateDanger = false },
        })
        T.truthy(empathicScene, empathicReason or "empathic scene opens")
        local acknowledgement, ackReason = empathicScene:EmitSemanticAct({
            sourceID = "npc-a",
            responderID = "npc-c",
            intent = "SHARE_MEMORY",
            speechAct = "DISCLOSE",
            topic = "FORMER_JOB",
            factID = memoryFact,
        })
        T.truthy(acknowledgement, ackReason or "empathic response handled")
        T.equal(acknowledgement.interactionPlan.behaviorID,
            "behavior.acknowledge_memory",
            "empathic low-sociability responder acknowledges instead of interrogating")
        T.truthy(type(acknowledgement.presentation.speech) == "table",
            "one semantic behavior can realize speech")
        T.equal(acknowledgement.presentation.emote.id, "emote.nod",
            "same semantic behavior can realize an emote")
        T.truthy(type(acknowledgement.presentation.flavor) == "table",
            "same semantic behavior can realize ambient flavor")
        T.equal(acknowledgement.presentation.flavor.phraseSemanticTemplateID,
            "interaction.memory.acknowledge_flavor",
            "ambient flavor uses ordinary Dialogue Content")
        T.equal(acknowledgement.presentation.behaviorID,
            "behavior.acknowledge_memory",
            "speech/emote/flavor share one behavior decision")

        -- Speech-disabled actor still participates via non-speech presentation.
        local silent = actor("npc-silent", {
            canSpeak = false,
            canEmote = true,
            sociability = 0.2,
            empathy = 0.9,
            familiarityByID = { ["npc-a"] = 3 },
        })
        local silentScene, silentReason = Scene.New({
            id = "scene.memory.silent",
            participants = {
                { id = "npc-a", actor = source },
                { id = "npc-silent", actor = silent },
            },
            perceived = true,
            distance = 8,
            world = { immediateDanger = false },
        })
        T.truthy(silentScene, silentReason or "silent actor scene opens")
        local silentResult, silentResultReason = silentScene:EmitSemanticAct({
            sourceID = "npc-a",
            responderID = "npc-silent",
            intent = "SHARE_MEMORY",
            speechAct = "DISCLOSE",
            factID = memoryFact,
        })
        T.truthy(silentResult, silentResultReason or "silent actor reacts")
        T.equal(silentResult.interactionPlan.behaviorID,
            "behavior.acknowledge_memory",
            "speech capability is not required by acknowledge-memory behavior")
        T.truthy(silentResult.presentation.speech == nil,
            "speech-disabled actor does not realize speech")
        T.equal(silentResult.presentation.emote.id, "emote.nod",
            "speech-disabled actor can still realize emote")
        T.truthy(type(silentResult.presentation.flavor) == "table",
            "observer flavor remains available for the same behavior")

        -- Source may not disclose a fact it does not know.
        local unknown, unknownReason = scene:EmitSemanticAct({
            sourceID = "npc-a",
            responderID = "npc-b",
            intent = "SHARE_MEMORY",
            speechAct = "DISCLOSE",
            factID = "fact.unknown.fabricated",
        })
        T.falsy(unknown, "unknown source fact is rejected")
        T.equal(unknownReason, "source_fact_unknown:fact.unknown.fabricated",
            "unknown fact failure is grounded and explicit")

        -- Grounded news uses the same knowledge gate.
        local news, newsReason = scene:EmitSemanticAct({
            sourceID = "npc-a",
            responderID = "npc-b",
            intent = "SHARE_NEWS",
            speechAct = "DISCLOSE",
            topic = "HELICOPTER",
            factID = newsFact,
        })
        T.truthy(news, newsReason or "grounded news handled")
        T.equal(news.interactionPlan.behaviorID,
            "behavior.acknowledge_news",
            "grounded news selects reusable acknowledgement behavior")
        T.equal(news.interactionPlan.groundedFactRefs[1], newsFact,
            "news retains its grounded fact identity")

        -- Three participants do not imply broadcast or pairwise explosion.
        local multi, multiReason = Scene.New({
            id = "scene.multi",
            participants = {
                { id = "npc-a", actor = source },
                { id = "npc-b", actor = curious },
                { id = "npc-c", actor = empathic },
            },
            perceived = true,
            distance = 6,
            world = { immediateDanger = false },
        })
        T.truthy(multi, multiReason or "three participant scene opens")
        local firstMulti = multi:EmitSemanticAct({
            sourceID = "npc-a",
            responderID = "npc-b",
            intent = "SHARE_MEMORY",
            speechAct = "DISCLOSE",
            factID = memoryFact,
        })
        T.truthy(firstMulti, "first targeted multi-NPC turn succeeds")
        local secondMulti = multi:EmitSemanticAct({
            sourceID = "npc-b",
            responderID = "npc-c",
            intent = "THANK",
            speechAct = "THANK",
            topic = "social",
        })
        T.truthy(secondMulti, "second targeted multi-NPC turn succeeds")
        local multiSnap = multi:Snapshot()
        T.equal(multiSnap.participantCount, 3,
            "multi-NPC scene retains exactly three explicit participants")
        T.equal(multiSnap.semanticHistoryCount, 2,
            "two submitted semantic acts create two history events only")
        T.equal(multiSnap.semanticHistory[1].targetActorID, "npc-b",
            "first event targets only B")
        T.equal(multiSnap.semanticHistory[2].targetActorID, "npc-c",
            "second event targets only C")
        T.equal(multiSnap.scheduler.activeSceneCount, 1,
            "multi-NPC scene does not spawn pairwise sub-scenes")

        -- Active argument is interrupted by a grounded danger event.
        local argumentScene, argumentReason = Scene.New({
            id = "scene.danger.interrupt",
            participants = {
                { id = "npc-a", actor = source },
                { id = "npc-b", actor = curious },
            },
            perceived = true,
            distance = 5,
            world = { immediateDanger = false },
            worldEvents = { dangerEvent },
        })
        T.truthy(argumentScene, argumentReason or "argument scene opens")
        local hostile, hostileReason = argumentScene:EmitSemanticAct({
            sourceID = "npc-a",
            responderID = "npc-b",
            intent = "HOSTILE_REMARK",
            speechAct = "HOSTILE_REMARK",
        })
        T.truthy(hostile, hostileReason or "hostile semantic act handled")
        T.equal(hostile.decision.selectedBeat.id, "beat.argument_escalation",
            "NPC semantic hostility can enter the argument beat")
        T.equal(argumentScene:Snapshot().director.active.id,
            "beat.argument_escalation",
            "scene-local beat state commits after semantic turn")

        local warning, warningReason = argumentScene:EmitWorldEvent({
            type = "DANGER_CHANGED",
            responderID = "npc-b",
            eventID = dangerEvent,
            topic = "danger",
            worldPatch = { immediateDanger = true },
            providerID = "projectzomboid.synthetic_world_event",
        })
        T.truthy(warning, warningReason or "grounded danger event handled")
        T.equal(warning.decision.exited.id, "beat.argument_escalation",
            "danger stimulus exits the active argument")
        T.equal(warning.interactionPlan.behaviorID,
            "behavior.world_event_warn",
            "danger selects reusable group-warning behavior")
        T.equal(warning.interactionPlan.groundedEventRefs[1], dangerEvent,
            "world reaction retains grounded event identity")
        T.truthy(type(warning.presentation.speech) == "table",
            "perceived danger warning can realize speech")
        T.equal(warning.presentation.emote.id, "emote.alert",
            "same danger behavior emits alert emote")
        T.truthy(type(warning.presentation.flavor) == "table",
            "same danger behavior emits flavor presentation")
        T.truthy(argumentScene:Snapshot().director.active == nil,
            "argument remains retired after danger interruption")

        -- Unknown world event cannot be invented.
        local bogusEvent, bogusEventReason = argumentScene:EmitWorldEvent({
            responderID = "npc-b",
            eventID = "event.fabricated",
        })
        T.falsy(bogusEvent, "unregistered world event is rejected")
        T.equal(bogusEventReason, "scene_world_event_unknown:event.fabricated",
            "world event grounding failure is explicit")

        -- Nearby but unperceived scene runs semantics without presentation.
        local quietScene, quietReason = Scene.New({
            id = "scene.unperceived",
            participants = {
                { id = "npc-a", actor = source },
                { id = "npc-c", actor = empathic },
            },
            perceived = false,
            distance = 10,
            world = { immediateDanger = false },
        })
        T.truthy(quietScene, quietReason or "unperceived scene opens")
        local quiet, quietResultReason = quietScene:EmitSemanticAct({
            sourceID = "npc-a",
            responderID = "npc-c",
            intent = "SHARE_MEMORY",
            speechAct = "DISCLOSE",
            factID = memoryFact,
        })
        T.truthy(quiet, quietResultReason or "unperceived semantic event runs")
        T.equal(quiet.interactionPlan.behaviorID,
            "behavior.acknowledge_memory",
            "unperceived scene still performs semantic arbitration")
        T.truthy(quiet.presentation.speech == nil,
            "unperceived scene skips speech realization")
        T.truthy(quiet.presentation.emote == nil,
            "unperceived scene skips emote realization")
        T.truthy(quiet.presentation.flavor == nil,
            "unperceived scene skips flavor realization")
        T.truthy(quiet.realizationPolicy.semanticOnly == true,
            "unperceived scene reports semantic-only LOD")
    end)

    T.test("semantic_interaction_scheduler", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PNC = {}

        local Catalog = require "PNC/ConvoEngine/Interaction/Catalog"
        local Scheduler = require "PNC/ConvoEngine/Interaction/Scheduler"

        local humanBefore = Catalog.IndexSnapshot("HUMAN_UTTERANCE")
        local worldBefore = Catalog.IndexSnapshot("WORLD_EVENT")
        T.equal(humanBefore.beatCount, 3,
            "human stimulus initially indexes only the three social beats")
        T.equal(humanBefore.oneShotBehaviorCount, 4,
            "human stimulus indexes grounded thanks, repair, reply and clarification")

        for index = 1, 10 do
            local id = string.format("behavior.world_probe_%02d", index)
            local ok, reason = Catalog.Behaviors.RegisterDraft({
                id = id,
                version = 1,
                owner = "SchedulerSmoke",
                act = "WORLD_PROBE",
                mode = "one_shot",
                stimuli = { "WORLD_EVENT" },
                requiredCapabilities = {},
                outputs = {},
                when = {
                    path = "stimulus.type",
                    op = "eq",
                    value = "WORLD_EVENT",
                },
                baseRelevance = 0.1,
                modifiers = {},
            })
            T.truthy(ok, reason or ("register " .. id))
        end

        for index = 1, 20 do
            local id = string.format("beat.world_probe_%02d", index)
            local ok, reason = Catalog.Beats.RegisterDraft({
                id = id,
                version = 1,
                owner = "SchedulerSmoke",
                stimuli = { "WORLD_EVENT" },
                entry = {
                    path = "stimulus.type",
                    op = "eq",
                    value = "WORLD_EVENT",
                },
                maintain = {
                    path = "scene.ended",
                    op = "falsy",
                },
                exit = {
                    path = "scene.ended",
                    op = "truthy",
                },
                candidates = {
                    {
                        behavior = "behavior.warn",
                        relevance = 0.2,
                    },
                },
                baseRelevance = 0.1,
                maxTurns = 1,
                cooldownTurns = 0,
            })
            T.truthy(ok, reason or ("register " .. id))
        end

        local humanAfter = Catalog.IndexSnapshot("HUMAN_UTTERANCE")
        local worldAfter = Catalog.IndexSnapshot("WORLD_EVENT")
        T.equal(humanAfter.beatCount, 3,
            "WORLD_EVENT draft beats do not enter HUMAN_UTTERANCE index")
        T.equal(humanAfter.oneShotBehaviorCount, 4,
            "WORLD_EVENT one-shots do not enter HUMAN_UTTERANCE index")
        T.equal(worldAfter.beatCount, worldBefore.beatCount + 20,
            "WORLD_EVENT index adds its twenty draft beats to the canonical baseline")
        T.equal(
            worldAfter.oneShotBehaviorCount,
            worldBefore.oneShotBehaviorCount + 10,
            "WORLD_EVENT index adds its ten one-shot drafts to the canonical baseline"
        )
        T.truthy(worldAfter.canonicalBeatCount + 20 > humanAfter.beatCount,
            "indexed candidate count is smaller than total effective beat count")

        local participantRuntime = Scheduler.New({
            maxActiveScenes = 4,
            maxParticipants = 3,
            maxTurns = 3,
        })
        local tooMany, participantReason = participantRuntime:OpenScene({
            id = "scene.too_many",
            participants = { "a", "b", "c", "d" },
            perceived = true,
        })
        T.falsy(tooMany, "scene participant cap rejects oversized scenes")
        T.equal(participantReason, "scene_participant_limit",
            "oversized scene exposes bounded participant failure")

        local runtime = Scheduler.New({
            maxActiveScenes = 4,
            maxParticipants = 3,
            maxTurns = 3,
        })
        for index = 1, 4 do
            local scene, reason = runtime:OpenScene({
                id = "scene." .. tostring(index),
                participants = { "npc-a-" .. index, "npc-b-" .. index },
                perceived = index == 1,
                distance = index == 2 and 999 or 20,
                playerParticipant = index == 1,
            })
            T.truthy(scene, reason or "scene opens")
        end
        local fifth, fifthReason = runtime:OpenScene({
            id = "scene.5",
            participants = { "a", "b" },
            perceived = true,
        })
        T.falsy(fifth, "active scene cap rejects a fifth scene")
        T.equal(fifthReason, "scene_active_limit",
            "active scene cap reports a stable reason")

        -- scene.2 is distant. Flavor-only opportunities must never enter the director.
        local ambient = {
            type = "AMBIENT_SOCIAL_OPPORTUNITY",
            source = {
                kind = "engine",
                providerID = "scheduler.smoke",
            },
            targets = { "npc-a-2", "npc-b-2" },
            semantic = {
                topic = "ambient",
            },
        }
        for index = 1, 500 do
            local result, reason = runtime:HandleStimulus(
                "scene.2",
                ambient,
                nil,
                {},
                { meaningfulOutcome = false }
            )
            T.truthy(result, reason or "distant ambient event handled")
            T.truthy(result.skipped == true,
                "distant flavor-only event is suppressed")
            T.truthy(result.directorEvaluated == false,
                "distant flavor-only event does not run the director")
        end

        local dialogueContext = {
            npcID = "npc-a-1",
            relationship = {
                familiarity = 1,
                approval = 0,
            },
            npcPersonality = {
                aggression = 0.4,
                confidence = 0.5,
                forgiveness = 0.5,
            },
            dialogueSituation = {
                npc = {
                    inCombat = false,
                    emotion = {
                        highest = "calm",
                        urgency = "stable",
                    },
                },
            },
            semanticDialogueContext = {
                flowSessions = {},
                agenda = {},
                recentTurns = {},
                currentTopic = "social",
            },
        }
        local state = {
            sequence = 0,
            currentTopic = "social",
            Recent = function()
                return {}
            end,
        }
        local hostile = {
            type = "HUMAN_UTTERANCE",
            source = {
                kind = "human",
                actorID = "player",
                providerID = "scheduler.smoke",
            },
            targets = { "npc-a-1" },
            semantic = {
                intent = "HOSTILE_REMARK",
                speechAct = "HOSTILE_REMARK",
                confidence = 1,
            },
            text = "semantic-only scheduler smoke",
        }
        local evaluated, evalReason = runtime:HandleStimulus(
            "scene.1",
            hostile,
            state,
            dialogueContext,
            { meaningfulOutcome = true }
        )
        T.truthy(evaluated, evalReason or "nearby event evaluates")
        T.truthy(evaluated.directorEvaluated == true,
            "perceived/player event evaluates the director")
        T.truthy(evaluated.realization.speech == true,
            "player/full LOD allows speech realization")
        T.equal(evaluated.preview.metrics.indexedBeatCandidateCount, 3,
            "human event only considers the three human-indexed beats")
        T.truthy(
            evaluated.preview.metrics.indexedBeatCandidateCount
                < evaluated.preview.metrics.catalogBeatCount,
            "human event does not scan twenty unrelated WORLD_EVENT beats"
        )
        T.equal(evaluated.preview.metrics.indexedOneShotBehaviorCount, 4,
            "human event does not scan ten unrelated WORLD_EVENT one-shots")
        T.truthy(
            evaluated.preview.metrics.beatCandidatesEvaluated <= 16,
            "beat evaluation remains bounded"
        )

        local snapshot = runtime:Snapshot()
        T.equal(snapshot.activeSceneCount, 4,
            "event handling never auto-creates pairwise scenes")
        T.equal(snapshot.metrics.eventsSubmitted, 501,
            "scheduler records explicit submitted events only")
        T.equal(snapshot.metrics.directorEvaluations, 1,
            "five hundred distant flavor events caused zero director evaluations")
        T.equal(snapshot.metrics.distantFlavorSkipped, 500,
            "distant suppression count is observable")
        T.equal(snapshot.metrics.maxActiveScenes, 4,
            "active scene instrumentation stays bounded")
        T.equal(snapshot.metrics.maxParticipants, 2,
            "participant instrumentation records actual bounded cardinality")

        local nearbyRuntime = Scheduler.New({ maxTurns = 2 })
        local nearbyScene, nearbyReason = nearbyRuntime:OpenScene({
            id = "scene.nearby_unperceived",
            participants = { "a", "b" },
            perceived = false,
            distance = 10,
        })
        T.truthy(nearbyScene, nearbyReason or "nearby unperceived scene opens")
        local nearbyResult = nearbyRuntime:HandleStimulus(
            "scene.nearby_unperceived",
            hostile,
            state,
            dialogueContext,
            { meaningfulOutcome = true }
        )
        T.truthy(nearbyResult and nearbyResult.directorEvaluated == true,
            "nearby unperceived meaningful event can run semantics")
        T.truthy(nearbyResult.realization.semanticOnly == true,
            "nearby unperceived LOD skips presentation realization")
        T.truthy(nearbyResult.realization.speech == false,
            "nearby unperceived LOD does not realize speech")
    end)

    T.test("semantic_inventory_dialogue", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local originalRequire = require
        local queued = {}
        local appended = {}
        local fallbacks = {}

        PsychopatzCore = {
            Conversation = {
                Text = {
                    RegisterFallback = function(key, value)
                        fallbacks[key] = value
                        return value
                    end,
                    Resolve = function(value)
                        return value and (value.fallback or fallbacks[value.key]) or ""
                    end,
                },
            },
        }
        PNC = {
            Core = {
                Now = function() return 100 end,
                IsClientOnly = function() return false end,
            },
            Conversation = {},
            Network = { ClientState = {} },
            Semantics = {},
            PBrainZ = {
                IsProviderAvailable = function() return false end,
            },
        }
        PsychopatzConversationLLMInput = {
            new = function(_, x, y, width, height, options)
                return { x = x, y = y, width = width, height = height, options = options }
            end,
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
            "PNC/ConvoEngine/Dialogue/ResponseCatalog.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Dialogue/Policy.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Semantics/PNC_SemanticInventoryQuery.lua"
        )
        T.load(
            "ProjectHoomans",
            "client",
            "PNC/Semantics/PNC_SemanticInventoryQueryAdapter.lua"
        )
        T.load(
            "ProjectHoomans",
            "client",
            "PNC/ConvoEngine/Dialogue/Input_Context.lua"
        )
        T.load(
            "ProjectHoomans",
            "client",
            "PNC/ConvoEngine/Dialogue/Input_Presentation.lua"
        )
        T.load(
            "ProjectHoomans",
            "client",
            "PNC/ConvoEngine/Dialogue/Input_Actions.lua"
        )
        T.load(
            "ProjectHoomans",
            "client",
            "PNC/ConvoEngine/Dialogue/Input_Inventory.lua"
        )

        local inventoryRequestCount = 0
        PNC.Client = {
            RequestSemanticInventoryQuery = function(request)
                inventoryRequestCount = inventoryRequestCount + 1
                return true, "found", {
                    accepted = true,
                    status = "found",
                    requestID = request.requestID,
                    npcID = request.npcID,
                    query = request.query,
                    totalCount = 2,
                    distinctItems = 1,
                    items = {
                        {
                            itemID = "fish-1",
                            fullType = "Base.Sardines",
                            displayName = "Sardines",
                            quantity = 2,
                        },
                    },
                }
            end,
        }

        require = function() return true end
        local Input = T.load(
            "ProjectHoomans",
            "client",
            "PNC/ConvoEngine/Dialogue/Input.lua"
        )
        T.load(
            "ProjectHoomans",
            "client",
            "PNC/ConvoEngine/Dialogue/Input_Trace.lua"
        )
        T.load(
            "ProjectHoomans",
            "client",
            "PNC/ConvoEngine/Dialogue/Input_ProviderFallback.lua"
        )
        T.load(
            "ProjectHoomans",
            "client",
            "PNC/ConvoEngine/Dialogue/Input_Lifecycle.lua"
        )
        T.load(
            "ProjectHoomans",
            "client",
            "PNC/ConvoEngine/Dialogue/Input_Lifecycle_Presentation.lua"
        )
        T.load(
            "ProjectHoomans",
            "client",
            "PNC/ConvoEngine/Dialogue/Input_Lifecycle_Presentation_Interaction.lua"
        )
        T.load(
            "ProjectHoomans",
            "client",
            "PNC/ConvoEngine/Dialogue/Input_Lifecycle_Presentation_Choices.lua"
        )
        T.load(
            "ProjectHoomans",
            "client",
            "PNC/ConvoEngine/Dialogue/Input_Lifecycle_Navigation.lua"
        )
        T.load(
            "ProjectHoomans",
            "client",
            "PNC/ConvoEngine/Dialogue/Input_Lifecycle_Submission.lua"
        )
        for _, spoke in ipairs({
            "PNC/ConvoEngine/Dialogue/Input_Lifecycle_Submission_Receipts.lua",
            "PNC/ConvoEngine/Dialogue/Input_Lifecycle_Submission_Compound.lua",
            "PNC/ConvoEngine/Dialogue/Input_Lifecycle_Submission_Single_Preflight.lua",
            "PNC/ConvoEngine/Dialogue/Input_Lifecycle_Submission_Single_Interpretation.lua",
            "PNC/ConvoEngine/Dialogue/Input_Lifecycle_Submission_Single_Commit.lua",
            "PNC/ConvoEngine/Dialogue/Input_Lifecycle_Submission_Single.lua",
            "PNC/ConvoEngine/Dialogue/Input_Lifecycle_Submission_Gossip.lua",
        }) do
            T.load(
                "ProjectHoomans",
                "client",
                spoke
            )
        end
        for _, spoke in ipairs({
            "PNC/ConvoEngine/Dialogue/Input_FrameSupport.lua",
            "PNC/ConvoEngine/Dialogue/Input_NavigationFrames.lua",
            "PNC/ConvoEngine/Dialogue/Input_SubmissionFrames_Conversation.lua",
            "PNC/ConvoEngine/Dialogue/Input_SubmissionFrames_Navigation.lua",
            "PNC/ConvoEngine/Dialogue/Input_SubmissionFrames.lua",
            "PNC/ConvoEngine/Dialogue/Input_State.lua",
        }) do
            T.load(
                "ProjectHoomans",
                "client",
                spoke
            )
        end
        require = originalRequire

        local session = {
            characterUUID = "player-one",
            conversationID = "conversation-one",
            append = function(self, speaker, value, metadata)
                appended[#appended + 1] = {
                    speaker = speaker, value = value, metadata = metadata,
                }
                return { messageID = "message-" .. tostring(#appended) }
            end,
            queueMessage = function(self, speaker, payload, metadata)
                queued[#queued + 1] = {
                    speaker = speaker, payload = payload, metadata = metadata,
                }
            end,
        }
        local view = {
            spec = { npcID = "npc-alice", context = {} },
            session = session,
            animationInteractive = true,
            isConversationInteractive = function(self)
                return self.session.busy ~= true
            end,
        }
        PsychopatzCore.Conversation.instance = view

        local accepted, reason = Input.Submit(view, "do you have seefoods?")
        T.equal(accepted, true, "inventory question reaches the local dialogue route")
        T.equal(reason, nil, "inventory question is not rejected")
        T.equal(#appended, 1, "inventory question enters conversation history once")
        T.equal(#queued, 1, "inventory result queues one NPC response")
        T.equal(queued[1].payload.fallback,
            "I have 2 seafood items: Sardines (2).",
            "inventory response displays the MarketSense-backed category result")
        T.equal(queued[1].metadata.source.channel,
            "inventory_query_response",
            "inventory response remains distinguishable from task acknowledgements")
        T.truthy(session.semanticDialogueContext,
            "inventory response initializes the dialogue context store")
        local inventoryFocus = session.semanticDialogueContext:GetFocus(1)
        T.equal(inventoryFocus[1].text, "Sardines",
            "inventory response records the returned item in discourse focus")
        T.falsy(session.semanticInventoryQueries["1"],
            "completed inventory query is removed from pending state")
        T.equal(view.lastSemanticDialogueResult.decision.route, "deterministic",
            "inventory query does not use the LLM fallback route")

        local InventoryResponses = require
            "PNC/ConvoEngine/Dialogue/Input_InventoryResponses"
        local allItemsReply = InventoryResponses.ForResult({
            status = "found",
            query = { concept = "ANY_ITEM", text = "items" },
            totalCount = 3,
            distinctItems = 2,
            items = {
                { displayName = "Sardines", quantity = 2 },
                { displayName = "Pistol", quantity = 1 },
            },
        })
        T.equal(allItemsReply.fallback,
            "I have 3 items: Sardines (2), Pistol (1).",
            "open inventory responses list concrete carried items")
        local noItemsReply = InventoryResponses.ForResult({
            status = "empty",
            query = { concept = "ANY_ITEM", text = "items" },
        })
        T.equal(noItemsReply.fallback, "I don't have any items.",
            "empty open inventory questions receive a direct answer")

        local inventoryPending = Input.Internal.InventoryPending
        local pendingRequestIDs = {}
        for index = 1, inventoryPending.MAX_PENDING do
            local requestID = "bounded:" .. tostring(index)
            local registered, registerReason = inventoryPending.Register(
                view, requestID, { query = { concept = "FOOD" } })
            T.equal(registered, true, "pending inventory query is registered")
            T.equal(registerReason, nil, "pending inventory registration succeeds")
            pendingRequestIDs[#pendingRequestIDs + 1] = requestID
        end
        local duplicateRegistered, duplicateReason = inventoryPending.Register(
            view, pendingRequestIDs[1], { query = { concept = "FOOD" } })
        T.falsy(duplicateRegistered,
            "duplicate inventory request IDs are not resubmitted")
        T.equal(duplicateReason, "inventory_query_already_pending",
            "duplicate inventory requests return an explicit reason")
        local missingSession, missingSessionReason = inventoryPending.Register(
            {}, "missing-session", { query = { concept = "FOOD" } })
        T.falsy(missingSession,
            "inventory queries require a conversation session")
        T.equal(missingSessionReason, "inventory_query_session_unavailable",
            "missing inventory sessions fail explicitly")
        local missingID, missingIDReason = inventoryPending.Register(
            view, nil, { query = { concept = "FOOD" } })
        T.falsy(missingID, "inventory queries require a request ID")
        T.equal(missingIDReason, "inventory_query_request_id_missing",
            "missing inventory request IDs fail explicitly")
        local overLimitRegistered, overLimitReason = inventoryPending.Register(
            view, "bounded:overflow", { query = { concept = "FOOD" } })
        T.falsy(overLimitRegistered,
            "inventory queries beyond the pending cap are rejected")
        T.equal(overLimitReason, "inventory_query_pending_limit",
            "the pending-query limit has an explicit failure reason")
        local requestsBeforeLimit = inventoryRequestCount
        local limitedSubmission = Input.Submit(view, "do you have seefoods?")
        T.equal(limitedSubmission, true,
            "a full pending-query map does not reject local dialogue input")
        T.equal(inventoryRequestCount, requestsBeforeLimit,
            "the pending-query cap prevents another transport request")
        local pendingCount = 0
        for _ in pairs(session.semanticInventoryQueries) do
            pendingCount = pendingCount + 1
        end
        T.equal(pendingCount, inventoryPending.MAX_PENDING,
            "pending inventory query state stays bounded")
        for _, requestID in ipairs(pendingRequestIDs) do
            T.truthy(inventoryPending.Take(view, requestID),
                "completed request correlation can be removed")
        end

        for index = 1, 17 do
            local received, inactiveReason = Input.ReceiveInventoryQueryResult({
                requestID = "orphan:" .. tostring(index),
                npcID = "npc-alice",
                status = "found",
                query = { concept = "FOOD" },
                items = {},
            })
            T.equal(received, false, "unmatched inventory results are not presented")
            T.equal(inactiveReason, "inventory_query_not_active",
                "unmatched inventory result keeps its routing reason")
        end
        T.equal(#PNC.Network.ClientState.semanticInventoryQueryResultOrder, 16,
            "unmatched inventory result cache stays bounded")
        T.equal(PNC.Network.ClientState.semanticInventoryQueryResults["orphan:1"], nil,
            "old unmatched inventory results are evicted")
        T.truthy(PNC.Network.ClientState.semanticInventoryQueryResults["orphan:17"],
            "new unmatched inventory results remain available")

        -- A queued NPC line must not lock the live semantic channel.  The full view
        -- reports animationInteractive separately from Session.busy; this is the
        -- state reached while a reply is being typed or released.
        session.busy = true
        local queuedWhileSpeaking = Input.Submit(view, "do you have seafood?")
        T.equal(queuedWhileSpeaking, true,
            "a second local turn is accepted while an NPC reply is queued")
        T.equal(#queued, 2,
            "the second local turn queues its own authoritative inventory answer")
        session.busy = nil

        PNC.Client.RequestSemanticInventoryQuery = function()
            inventoryRequestCount = inventoryRequestCount + 1
            return false, "semantic_inventory_query_service_unavailable"
        end
        local requestsBeforeFailure = inventoryRequestCount
        local unavailableSubmission = Input.Submit(view, "do you have seefoods?")
        T.equal(unavailableSubmission, true,
            "an unavailable inventory transport does not reject the local turn")
        T.equal(inventoryRequestCount, requestsBeforeFailure + 1,
            "the transport rejection reaches the inventory adapter")
        local strandedPending = 0
        for _ in pairs(session.semanticInventoryQueries or {}) do
            strandedPending = strandedPending + 1
        end
        T.equal(strandedPending, 0,
            "a rejected inventory transport releases its pending correlation")
    end)

    T.test("semantic_inventory_query", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PsychopatzCore = {}
        PNC = {}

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

        local Parser = Semantic.Parser

        local target = Parser.Parse("stay at the recycle bin")
        T.equal(target.action, "WAIT_AT", "stay at object is a wait-at command")
        T.equal(target.target.text, "recycle bin", "object phrase is captured intact")
        T.equal(target.target.unresolved, true,
            "world-object names remain resolver-owned")
        T.truthy(target.confidence >= 0.85,
            "a bounded object phrase remains actionable")

        local seafood = Parser.Parse("do you have seafoods?")
        T.equal(seafood.intent, "QUESTION", "inventory query is a question")
        T.equal(seafood.subject, "INVENTORY", "inventory query subject")
        T.equal(seafood.inventoryQuery.concept, "SEAFOOD",
            "seafood maps to a compositional item concept")
        T.equal(seafood.inventoryQuery.mode, "LIST", "query asks for a list")
        T.equal(seafood.diagnostics.recommendedRoute, "deterministic",
            "known inventory categories stay local")

        local typo = Parser.Parse("do you have seefoods?")
        T.equal(typo.subject, "INVENTORY", "small item typo remains understandable")
        T.equal(typo.inventoryQuery.concept, "SEAFOOD",
            "fuzzy item vocabulary maps to the same concept")
        T.truthy(typo.diagnostics.fuzzyMatch, "typo is observable as fuzzy")

        local optionalKind = Parser.Parse("do you have any kind of seafood?")
        T.equal(optionalKind.subject, "INVENTORY",
            "optional inventory wording remains semantic")
        T.equal(optionalKind.inventoryQuery.concept, "SEAFOOD",
            "optional inventory wording preserves seafood category")

        local casualGot = Parser.Parse("you got seafood stuffs?")
        T.equal(casualGot.subject, "INVENTORY",
            "casual got question reaches inventory semantics")
        T.equal(casualGot.inventoryQuery.concept, "SEAFOOD",
            "seafood stuff wording preserves the MarketSense category")

        local haveYouGot = Parser.Parse("have you got any seafood?")
        T.equal(haveYouGot.inventoryQuery.concept, "SEAFOOD",
            "have-you-got wording resolves the same category")

        local genericGot = Parser.Parse("you got an item?")
        T.equal(genericGot.inventoryQuery.concept, "ANY_ITEM",
            "generic item questions request a bounded list of carried items")

        local beveragePhrase = Parser.Parse("do you have something to drink?")
        T.equal(beveragePhrase.inventoryQuery.concept, "BEVERAGE",
            "drink phrases resolve to the broad beverage category")

        local foodPhrase = Parser.Parse("do you have something to eat?")
        T.equal(foodPhrase.inventoryQuery.concept, "FOOD",
            "eat phrases resolve to the edible food category")

        local rifle = Parser.Parse("you got a rifle?")
        T.equal(rifle.inventoryQuery.concept, "RIFLE",
            "specific firearm words remain specific inventory concepts")

        local coffee = Parser.Parse("you got coffee?")
        T.equal(coffee.inventoryQuery.concept, "COFFEE",
            "food and liquid taxonomy branches share the coffee query concept")

        local fuel = Parser.Parse("you got fuel?")
        T.equal(fuel.inventoryQuery.concept, "FUEL",
            "resource and liquid taxonomy branches share the fuel query concept")

        local batteries = Parser.Parse("have you got any batteries?")
        T.equal(batteries.inventoryQuery.concept, "BATTERY",
            "electronics leaf tags are reachable through ordinary item wording")

        local melee = Parser.Parse("you got any melee weapons?")
        T.equal(melee.inventoryQuery.concept, "MELEE_WEAPON",
            "weapon hierarchy branches are exposed as player-facing concepts")

        local garden = Parser.Parse("do you have gardening supplies?")
        T.equal(garden.inventoryQuery.concept, "GARDENING",
            "building-root gardening tags have a direct query concept")

        local anyItems = Parser.Parse("do you have any items?")
        T.equal(anyItems.inventoryQuery.concept, "ANY_ITEM",
            "indefinite item questions select the inventory-list concept")

        local whatHave = Parser.Parse("what do you have?")
        T.equal(whatHave.subject, "INVENTORY",
            "an open inventory question remains a deterministic local query")
        T.equal(whatHave.inventoryQuery.concept, "ANY_ITEM",
            "open inventory questions request the bounded item list")

        local whatGot = Parser.Parse("what have you got?")
        T.equal(whatGot.inventoryQuery.concept, "ANY_ITEM",
            "what-have-you-got wording requests the same item list")

        local giveToMe = Parser.Parse("give it to me")
        T.equal(giveToMe.action, "GIVE",
            "give-it-to-me uses the existing transfer action")
        T.equal(giveToMe.object.reference, "IT",
            "give-it-to-me leaves the item bound to conversation context")
        T.equal(giveToMe.object.unresolved, true,
            "the transfer stays blocked until its discourse reference resolves")
    end)
end)

return T.finish("semantics_convo_engine.semantics_convo_engine_golf")
