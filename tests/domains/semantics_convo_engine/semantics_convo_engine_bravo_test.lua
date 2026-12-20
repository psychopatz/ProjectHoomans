-- Consolidated ProjectHoomans domain test suite: semantics_convo_engine/semantics_convo_engine_bravo (18 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("semantics_convo_engine.semantics_convo_engine_bravo", function()
    T.test("npc_zombie_kill_semantic_event", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
        })

        local published
        local neutralized
        local semanticKill
        local health = 0.1
        local dead = false
        local victim = {
            isDead = function() return dead end,
            getHealth = function() return health end,
            setHealth = function(_, value) health = value end,
            Kill = function() dead = true; health = 0 end,
            getOnlineID = function() return 77 end,
            getPersistentOutfitID = function() return 88 end,
            getTarget = function() return nil end,
            getX = function() return 10 end,
            getY = function() return 20 end,
            getZ = function() return 0 end,
        }
        getCell = function()
            return { getFakeZombieForHit = function() return {} end }
        end

        PNC = {
            CombatResolution = {},
            EntityRef = {
                ForNPC = function(id) return "npc:" .. tostring(id) end,
            },
            Registry = {
                FindRecordByZombie = function() return nil end,
            },
            SocialEventHooks = {
                WorldAgeHours = function() return 42 end,
                OnThreatNeutralized = function(spec)
                    neutralized = spec
                    return true
                end,
            },
            SemanticCombatReactionService = {
                OnNPCKill = function(record, zombie, spec)
                    semanticKill = { record = record, zombie = zombie, spec = spec }
                    return 0, "captured"
                end,
            },
            ConvoEngine = {
                EngineEvents = {
                    Publish = function(eventType, payload)
                        published = { eventType = eventType, payload = payload }
                        return true
                    end,
                },
            },
        }

        local Resolution = T.load(
            "ProjectHoomans", "shared",
            "PNC/Core/Combat/CombatResolution/PNC_CombatResolution_Zombie.lua"
        )

        local weapon = {
            getFullType = function() return "Base.Machete" end,
            getDisplayName = function() return "Machete" end,
        }
        local ok = Resolution.ApplyZombieDamage(
            { id = "killer", x = 9, y = 20, z = 0 },
            nil,
            { kind = "zombie", zombieId = "threat-77", worldObject = victim },
            {
                attackType = "melee",
                attackKind = "swing",
                amount = 20,
                weaponItem = weapon,
                weaponFullType = "Base.Machete",
                partId = "Head",
                woundType = "cut",
            }
        )
        T.truthy(ok, "npc zombie damage applied")
        T.truthy(dead, "test zombie was killed")
        T.truthy(neutralized, "existing encounter neutralization still runs")
        T.equal(neutralized.actorKey, "npc:killer", "encounter actor is npc")
        T.truthy(published, "npc kill published semantic engine event")
        T.equal(published.eventType, "engine:zombie_killed", "shared kill event type")
        T.equal(published.payload.actorKind, "npc", "npc actor kind")
        T.equal(published.payload.actorKey, "npc:killer", "npc actor key")
        T.equal(published.payload.zombieKey, "threat-77", "stable threat key")
        T.equal(published.payload.source, "npc_combat_resolution", "authoritative source")
        T.truthy(semanticKill, "authoritative zombie kill reaches semantic reaction service")
        T.equal(semanticKill.spec.weaponItem, weapon,
            "semantic reaction receives the exact hit weapon object")
        T.equal(semanticKill.spec.weaponFullType, "Base.Machete",
            "semantic reaction receives the exact hit weapon type")
        T.equal(semanticKill.spec.attackType, "melee",
            "semantic reaction receives actual attack type")
        T.equal(semanticKill.spec.attackKind, "swing",
            "semantic reaction receives actual attack kind")
        T.equal(semanticKill.spec.partId, "Head",
            "semantic reaction receives actual resolved body part")
        T.equal(semanticKill.spec.woundType, "cut",
            "semantic reaction receives actual resolved wound type")
    end)

    T.test("pbrainz_ambient", function()
        -- uses shared kernel T
        T.addPackagePaths()
        T.stubClientUI()

        local layout = {
            defaults = {},
            GetNormalized = function() return {} end,
        }
        package.preload["PsychopatzCore/UI/Conversation/PsychopatzConversationLayout"] =
            function() return layout end

        PsychopatzCore = {
            BridgeBootstrap = {
                IsEnabled = function() return true end,
            },
            Conversation = {
                Layout = layout,
                History = { Append = function() end },
                Text = { Resolve = function(value)
                    return type(value) == "table" and value.fallback or tostring(value or "")
                end },
            },
        }
        PNC = { Network = { ClientState = {} } }
        getTimeInMillis = function() return 1000 end
        getCurrentSaveName = function() return "ambient-llm-test" end

        T.load("ProjectHoomans", "client", "PNC/Integrations/PBrainZ/PNC_PBrainZ.lua")
        local Integration = PNC.PBrainZ
        local callbackText
        local item = {
            eventID = "ambient:event:one",
            family = "combat_commentary",
            speakerID = "npc-one",
            speakerName = "Mara",
            playerUUID = "player-one",
            context = {
                name = "Mara",
                player = "Alexandra Maximilian Longsurname",
                playerNameKnown = true,
                playerFullName = "Alexandra Maximilian Longsurname",
                socialRole = "neutral",
                relationshipState = "neutral",
                relationshipTier = "reserved",
                eventType = "zombie_kill_witnessed",
            },
        }
        T.truthy(Integration.SubmitAmbientFlavor(item, function(value)
            callbackText = value
        end), "ambient LLM request is accepted on the client")
        local packet = Integration.Poll()
        T.equal(packet.conversation_context.metadata.mode, "ambient_social",
            "ambient request identifies its non-gameplay mode")
        T.equal(packet.conversation_context.npc_uuid, "npc-one",
            "ambient request scopes the NPC")
        T.equal(#packet.conversation_context.available_tools, 0,
            "ambient request exposes no gameplay tools")
        T.truthy(string.find(packet.conversation_context.message, "zombie", 1, true),
            "ambient request carries the witnessed-kill prompt")
        T.equal(packet.conversation_context.player_name, "Alexandra",
            "ambient LLM receives the player's first name for speech")
        T.equal(packet.conversation_context.player_full_name,
            "Alexandra Maximilian Longsurname",
            "ambient LLM retains the player's full identity separately")
        T.equal(packet.conversation_context.player_surname,
            "Maximilian Longsurname",
            "ambient LLM receives the player's surname separately")
        T.truthy(string.find(packet.conversation_context.message,
            "only their first name", 1, true),
            "ambient LLM is instructed not to address the player by full name")
        local result = Integration.Deliver({
            request_id = packet.request_id,
            response_text = "That was impressive.",
        })
        T.truthy(result.accepted, "ambient LLM response is accepted")
        T.equal(callbackText, "That was impressive.",
            "ambient response returns through the Core callback")
        T.equal(Integration.Poll().status, "idle",
            "ambient request is cleared after delivery")

        local teammateCallbackText
        local teammateItem = {
            eventID = "ambient:event:teammate",
            family = "combat_commentary",
            speakerID = "npc-one",
            speakerName = "Mara",
            playerUUID = "player-one",
            context = {
                name = "Mara",
                player = "Alexandra Maximilian Longsurname",
                playerNameKnown = true,
                playerFullName = "Alexandra Maximilian Longsurname",
                victim = "Jordan Longsurname",
                victimFullName = "Jordan Longsurname",
                victimFirstName = "Jordan",
                victimSurname = "Longsurname",
                victimNPCID = "npc-two",
                socialRole = "colonist",
                relationshipState = "friend",
                relationshipTier = "warm",
                eventType = "witnessed_teammate_hurt",
            },
        }
        T.truthy(Integration.SubmitAmbientFlavor(teammateItem, function(value)
            teammateCallbackText = value
        end),
            "teammate hurt LLM request is accepted")
        local teammatePacket = Integration.Poll()
        T.truthy(string.find(
            teammatePacket.conversation_context.message,
            "teammate take damage",
            1,
            true
        ), "teammate hurt LLM receives the correct event prompt")
        T.equal(teammatePacket.conversation_context.victim_first_name, "Jordan",
            "teammate hurt LLM receives the injured first name")
        T.equal(teammatePacket.conversation_context.victim_surname, "Longsurname",
            "teammate hurt LLM retains the injured surname separately")
        local teammateDelivery = Integration.Deliver({
            request_id = teammatePacket.request_id,
            response_text = "Jordan Longsurname, Alexandra Maximilian Longsurname.",
        })
        T.truthy(teammateDelivery.accepted,
            "teammate hurt LLM response is accepted")
        T.equal(teammateCallbackText, "Jordan, Alexandra.",
            "ambient LLM output uses first names at the presentation boundary")

        -- Unknown neutral NPCs must never receive the player's real name merely
        -- because an older ambient payload omitted the knowledge flag.
        PNC.Network.ClientState.playerNameKnowledge = {
            ["npc-stranger"] = false,
        }
        local strangerItem = {
            eventID = "ambient:event:stranger",
            family = "combat_commentary",
            speakerID = "npc-stranger",
            speakerName = "Unknown Survivor",
            playerUUID = "player-one",
            context = {
                name = "Unknown Survivor",
                player = "Alexandra Maximilian Longsurname",
                playerFirstName = "Alexandra",
                playerFullName = "Alexandra Maximilian Longsurname",
                playerIsFemale = true,
                socialRole = "neutral",
                relationshipState = "neutral",
                relationshipTier = "reserved",
                eventType = "zombie_kill_witnessed",
            },
        }
        local strangerAccepted, strangerReason = Integration.SubmitAmbientFlavor(
            strangerItem,
            function() end
        )
        T.truthy(strangerAccepted,
            "unknown neutral ambient request is accepted: " .. tostring(strangerReason))
        local strangerPacket = Integration.Poll()
        T.equal(strangerPacket.conversation_context.player_name_known, false,
            "unknown ambient NPC is not granted player-name knowledge")
        T.equal(strangerPacket.conversation_context.player_name, "miss",
            "unknown neutral NPC uses the formal female address")
        T.equal(strangerPacket.conversation_context.player_full_name, nil,
            "unknown ambient payload does not expose the real full name")
        T.falsy(string.find(
            strangerPacket.conversation_context.message,
            "Alexandra",
            1,
            true
        ), "unknown ambient prompt does not expose the real first name")
        Integration.Deliver({
            request_id = strangerPacket.request_id,
            response_text = "Stay sharp.",
        })
    end)

    T.test("pbrainz_bridge_setting", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "client" },
            { "PsychopatzCore", "common_client" },
            { "PsychopatzCore", "client" },
            { "PsychopatzCore", "common" },
        })

        local configEnabled = false
        local onTick
        local bootstrap = { enabled = false }
        function bootstrap.IsEnabled()
            return bootstrap.enabled == true
        end
        function bootstrap.ReadConfig()
            return { enabled = configEnabled }
        end
        function bootstrap.TryActivate()
            bootstrap.enabled = true
            return true
        end

        local bridge = { registerCount = 0, shutdownCount = 0 }
        function bridge.RegisterCommand()
            bridge.registerCount = bridge.registerCount + 1
            return true
        end
        function bridge.Shutdown()
            bridge.shutdownCount = bridge.shutdownCount + 1
            return true
        end

        PsychopatzCore = {
            BridgeBootstrap = bootstrap,
            Bridge = bridge,
        }
        -- Prevent unrelated Core composition imports from replacing this focused
        -- bridge-setting fixture with the real bootstrap implementation.
        function bootstrap.Initialize() return bootstrap.enabled end
        package.loaded["PsychopatzCore/Bridge/PsychopatzBridgeBootstrap"] = bootstrap
        local originalRequire = require
        require = function(name)
            if name ~= "PsychopatzCore/UI/Conversation/PsychopatzConversationLayout" then
                return originalRequire(name)
            end
            local layout = {
                defaults = {},
                GetNormalized = function() return {} end,
            }
            PsychopatzCore.Conversation = { Layout = layout }
            return layout
        end
        PNC = {
            PBrainZ = {
                IsBridgeEnabled = function()
                    return bootstrap:IsEnabled()
                end,
                Poll = function() return { status = "idle" } end,
                Deliver = function() return { accepted = true } end,
            },
        }
        -- Keep this bootstrap smoke focused on the Hoomans integration. The current
        -- 42.20 package path can otherwise load Core's real shared initializer while
        -- loading the integration, which replaces the deliberately injected mock.
        package.loaded["PNC/Integrations/PBrainZ/PNC_PBrainZ"] = PNC.PBrainZ
        Events = { OnTick = {
            Add = function(callback) onTick = callback end,
        } }
        getTimeInMillis = function() return 0 end

        T.load("ProjectHoomans", "client",
            "PNC/Integrations/PBrainZ/PNC_PBrainZ_Bridge.lua")
        T.truthy(onTick, "bridge tick hook registered")
        T.equal(bridge.registerCount, 0, "disabled bridge does not register commands")

        configEnabled = true
        onTick()
        T.truthy(bootstrap.enabled, "enabled setting activates the bridge")
        T.equal(bridge.registerCount, 7,
            "enabled bridge registers LLM, speech, and memory sync commands")

        configEnabled = false
        onTick()
        T.falsy(bootstrap.enabled, "disabled setting stops the bridge")
        T.equal(bridge.shutdownCount, 1, "disabled setting shuts down the active bridge")
    end)

    T.test("pbrainz_context", function()
        -- uses shared kernel T
        local CLIENT = T.path("ProjectHoomans", "client", "")
        local SHARED = T.path("ProjectHoomans", "shared", "")
        T.addPackagePaths({ { "ProjectHoomans", "client" } })

        local resolved = function(value)
            return type(value) == "table" and value.fallback or tostring(value or "")
        end

        PNC = {
            Network = { ClientState = {
                playerContext = { characterUUID = "char_alex" },
                playerNameKnowledge = { ["npc_12"] = true },
                snapshots = {
                    npc_12 = { needs = { hunger = 0.65, thirst = 0.10, fatigue = 0.85 } },
                },
            } },
            CompanionCommands = {
                List = function()
                    return {
                        { id = "follow", clientOnly = false },
                        {
                            id = "camp",
                            clientOnly = false,
                            llmDescription = "Use when the player says stay here for now.",
                        },
                        { id = "scavenge_nearby", clientOnly = true },
                    }
                end,
            },
            Conversation = {
                Relationship = {
                    GetPresentation = function() return { state = "Acquaintance", approval = 4 } end,
                },
            },
        }
        PsychopatzCore = {
            Conversation = { Text = { Resolve = resolved } },
        }
        T.load(SHARED .. "PNC/Core/Needs/PNC_NeedsDefinitions.lua")
        T.load(SHARED .. "PNC/Conversation/PNC_ConversationLLMTools.lua")
        getCurrentSaveName = function() return "Save One" end
        getWorld = function()
            return {
                getGameMode = function() return "Apocalypse" end,
            }
        end

        T.load(CLIENT .. "PNC/Integrations/PBrainZ/PNC_PBrainZ_Context.lua")

        local view = {
            spec = {
                npcID = "npc_12",
                characterUUID = "char_alex",
                context = {
                    npcName = "Harley",
                    playerName = "Alexandra Maximilian Longsurname",
                    npcType = "survivor",
                    conversationRelationshipID = "Acquaintance",
                    audio_presentation = {
                        effect_profile = "radio",
                        environment = "normal",
                        intensity = 0.8,
                    },
                    entry = {
                        id = "npc_12",
                        snapshot = {
                            archetypeLabel = "Scout",
                            vanillaTraits = { brave = true },
                            skillLevels = { Carpentry = 4 },
                            socialProfile = { loyalty = 0.8 },
                            activeBehavior = "following",
                        },
                    },
                },
            },
            session = {
                participants = {
                    { id = "npc_13", name = "Robin", kind = "npc" },
                    { id = "char_alex", name = "Alexandra", kind = "player" },
                    { id = "npc_12", name = "Harley", kind = "npc" },
                },
            },
            historyPart = { messages = {
                { speaker = "npc", payload = { fallback = "Stay close." } },
                { speaker = "npc", payload = {
                    fallback = "I cannot answer right now. (OpenAI-compatible provider request failed: APIStatusError.)",
                } },
                { speaker = "npc", source = { providerFailure = true }, payload = {
                    fallback = "provider fallback without a legacy marker",
                } },
                { speaker = "player", payload = { fallback = "Do you need anything?" } },
            } },
        }

        local context = PNC.PBrainZ.Context.Build(view, "Where is the shelter?")
        T.equal(context.world_uuid, "pz-save:Save One", "save-scoped world identity")
        T.equal(context.world_mode, "singleplayer", "memory world mode")
        T.equal(context.save_relative_path, "Apocalypse/Save One",
            "portable save-relative memory path")
        T.equal(context.player_uuid, "char_alex", "stable player identity")
        T.equal(context.npc_uuid, "npc_12", "stable NPC identity")
        T.equal(context.audio_presentation.effect_profile, "radio",
            "interactive LLM carries audio effect profile")
        T.equal(context.audio_presentation.intensity, 0.8,
            "interactive LLM carries audio effect intensity")
        T.equal(context.player_name, "Alexandra",
            "interactive LLM uses the player's first name for speech")
        T.equal(context.player_full_name, "Alexandra Maximilian Longsurname",
            "interactive LLM retains the player's full identity separately")
        T.equal(context.player_surname, "Maximilian Longsurname",
            "interactive LLM retains the player's surname separately")
        T.equal(context.character_card.archetype, "Scout", "canonical character card")
        T.equal(context.character_card.skills.Carpentry, 4,
            "canonical character card exposes NPC skill truth to the provider")
        T.equal(context.current_state.activeBehavior, "following", "compact state snapshot")
        T.equal(context.current_state.needs.hunger_level, "SEVERE", "needs severity")
        T.equal(context.current_state.needs.highest, "hunger", "highest current need")
        T.equal(context.current_state.needs.urgency, "severe", "needs urgency")
        T.truthy(#context.relationship_capabilities.available_reactions >= 4,
            "relationship capabilities exposed")
        T.equal(#context.recent_conversation, 2, "provider failures pruned from recent conversation")
        T.equal(context.recent_conversation[1].content, "Stay close.", "recent dialogue content")
        T.equal(context.recent_conversation[2].role, "user", "player dialogue retained")
        T.equal(context.recent_conversation[2].content, "Do you need anything?", "player content retained")
        T.equal(context.available_tools[1]["function"].name, "social_react", "valid social tool name")
        T.equal(context.available_tools[2]["function"].name, "ask_name", "valid identity tool name")
        T.equal(context.available_tools[3]["function"].name, "disclose_knowledge", "valid knowledge tool name")
        T.equal(context.available_tools[4]["function"].name, "order_follow", "valid order tool name")
        T.equal(context.available_tools[5]["function"].name, "order_camp", "valid camp tool name")
        T.truthy(string.find(
            context.available_tools[5]["function"].description,
            "stay here for now",
            1,
            true
        ), "camp intent guidance is exposed to the LLM")
        T.equal(#context.available_tools, 5, "client-only tools are not exposed")
        T.equal(context.semantic_ir_contract.outputField, "semantic_ir",
            "LLM context advertises the shared semantic output contract")
        T.equal(context.dialogue_situation.npc.activity.id, "traveling",
            "legacy provider callers still receive a bounded activity situation")
        T.equal(context.dialogue_situation.social.relationshipState, "Acquaintance",
            "legacy provider callers retain the relationship situation")
        T.equal(context.scene.current_speaker_id, "npc_12",
            "provider scene binds the actual current speaker")
        T.equal(context.participants[1].id, "npc_13",
            "provider context preserves the first group participant")
        T.equal(context.participants[2].id, "char_alex",
            "provider context preserves the player participant")
        T.equal(context.participants[3].id, "npc_12",
            "provider context preserves the current NPC participant")
        T.equal(context.scene.participants[1].id, "npc_13",
            "scene participants reuse the bounded participant projection")

        view.session.semanticDialoguePending = {
            rawText = "Can you do something about this?",
            preview = {
                ir = {
                    rawText = "Can you do something about this?",
                    normalizedText = "can you do something about this",
                    intent = nil,
                    confidence = 0.20,
                    confidenceBand = "low",
                    modifiers = { unresolved = true },
                    diagnostics = {
                        noMatch = true,
                        recommendedRoute = "llm_fallback",
                    },
                    extensions = {
                        topic = { id = "help" },
                        facts = {
                            LOCATION = { status = "unknown" },
                        },
                    },
                },
                decision = {
                    diagnostics = { reason = "no_match" },
                },
            },
            context = {
                semanticEntityIndex = {
                    candidates = { { id = "npc_12", name = "Harley" } },
                },
                semanticFactValues = {
                    LOCATION = { status = "unknown" },
                },
            },
        }
        local fallbackContext = PNC.PBrainZ.Context.Build(
            view,
            "Can you do something about this?"
        )
        T.equal(fallbackContext.current_topic, "help",
            "LLM fallback context uses the current semantic topic")
        T.equal(fallbackContext.semantic_fallback.route, "llm_fallback",
            "LLM fallback is explicitly marked in the provider payload")
        T.equal(
            fallbackContext.semantic_fallback.lua_interpretation.diagnostics.no_match,
            true,
            "LLM fallback receives bounded Lua diagnostics")
        T.equal(
            fallbackContext.semantic_fallback.lua_interpretation.facts.LOCATION.status,
            "unknown",
            "LLM fallback receives bounded semantic fact evidence")
        T.equal(fallbackContext.semantic_entity_index.candidates[1].id, "npc_12",
            "LLM fallback receives authorized semantic entity projections")
    end)

    T.test("pbrainz_highlight", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local HeadlessInput = {}
        local keyDown = true
        local registeredPress
        local keybinds = {
            TYPE_PRESS = "press",
            TYPE_LONG_PRESS = "longpress",
            RegisterPress = function(definition)
                definition.type = "press"
                registeredPress = definition
                return definition
            end,
            IsDown = function() return keyDown end,
        }
        PsychopatzCore = {
            Conversation = {
                Text = {
                    Resolve = function(value, fallback)
                        return type(value) == "table" and (value.fallback or fallback)
                            or tostring(value or fallback or "")
                    end,
                },
            },
            Keybinds = keybinds,
        }
        PNC = {
            Conversation = {},
            CompanionTargetResolver = { SCOPE_SOCIAL = "social" },
        }
        UIFont = { Small = "Small", Medium = "Medium" }
        getKeyCode = function(name) return name == "SLASH" and 53 or 0 end

        package.preload["PsychopatzCore/Input/PsychopatzKeybinds"] = function() return keybinds end
        package.preload["PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationHeadlessInput"] = function()
            PsychopatzConversationHeadlessInput = HeadlessInput
            return HeadlessInput
        end
        package.preload["PNC/Commands/PNC_CompanionTargetResolver"] = function()
            return PNC.CompanionTargetResolver
        end

        T.load("ProjectHoomans", "client", "PNC/Conversation/InlineChat/PNC_InlineChat.lua")
        local InlineChat = PNC.Conversation.InlineChat

        function HeadlessInput:new(_, _, _, _, options) return options end

        T.equal(registeredPress.type, keybinds.TYPE_PRESS, "inline talk action uses a single press")
        T.equal(registeredPress.defaultKey, 53, "inline talk key defaults to /")
        T.equal(InlineChat.Internal.Config.DEFAULT_MODE, "nearby", "inline chat defaults to multi-selection mode")

        local targetPlayer = {
            getX = function() return 100 end,
            getY = function() return 100 end,
            getZ = function() return 0 end,
        }
        local requestedScopes = {}
        PNC.CompanionTargetResolver.NormalizeMode = function(mode) return mode or "nearest" end
        PNC.CompanionTargetResolver.NormalizeScope = function(scope) return scope or "colonists" end
        PNC.CompanionTargetResolver.ResolveRecipients = function(_, _, _, scope)
            requestedScopes[#requestedScopes + 1] = scope
            if scope == "social" then
                local target = { id = "network-npc", name = "Network NPC" }
                return { scope = scope, target = target, targets = { target } }
            end
            return { scope = scope, target = nil, targets = {} }
        end
        getSpecificPlayer = function() return targetPlayer end
        local inlineResolved = InlineChat.ResolveRecipients(targetPlayer)
        T.truthy(inlineResolved and inlineResolved.primary, "keybind recipient resolver falls back to social MP NPCs")
        T.equal(inlineResolved.primary.id, "network-npc", "social fallback selected the network NPC")
        T.equal(requestedScopes[1], "colonists", "companion scope remains first")
        T.equal(requestedScopes[2], "social", "social scope is used as fallback")

        local first, second = { highlights = {}, colors = {} }, { highlights = {}, colors = {} }
        for _, obj in ipairs({ first, second }) do
            function obj:setOutlineHighlight(playerIndex, enabled)
                self.highlights[#self.highlights + 1] = { playerIndex = playerIndex, enabled = enabled }
            end
            function obj:setOutlineHighlightCol(playerIndex, r, g, b, a)
                self.colors[#self.colors + 1] = { playerIndex = playerIndex, r = r, g = g, b = b, a = a }
            end
        end

        InlineChat.State.entries = { { id = "npc-one", zombie = first }, { id = "npc-two", zombie = second } }
        InlineChat.RefreshHighlights()
        T.equal(first.highlights[1].enabled, true, "nearby selection enables the native outline")
        T.equal(second.highlights[1].enabled, true, "nearby selection enables every recipient outline")
        T.equal(first.colors[1].r, 0, "selection outline is cyan")
        T.equal(first.colors[1].g, 1, "selection outline is cyan")
        T.equal(first.colors[1].b, 1, "selection outline is cyan")
        T.equal(first.colors[1].a, 0.85, "selection outline has visible alpha")

        InlineChat.State.entries = { { id = "npc-one", zombie = first } }
        InlineChat.RefreshHighlights()
        T.equal(second.highlights[2].enabled, false, "removed nearby recipient loses the native outline")
        InlineChat.ClearHighlights()
        T.equal(first.highlights[3].enabled, false, "closing the inline chat clears the selected outline")

        local focusPart = { focusCount = 0 }
        function focusPart:focusInput() self.focusCount = self.focusCount + 1 end
        InlineChat.State.part = focusPart
        InlineChat.State.triggerBinding = { type = keybinds.TYPE_LONG_PRESS }
        InlineChat.State.focusAfterTriggerRelease = true
        T.falsy(InlineChat.FocusInputWhenReady(), "long-press input stays unfocused while the trigger is held")
        T.equal(focusPart.focusCount, 0, "the held trigger cannot send its key into the text field")
        keyDown = false
        T.truthy(InlineChat.FocusInputWhenReady(), "long-press input focuses after the trigger is released")
        T.equal(focusPart.focusCount, 1, "released trigger focuses the input once")

        -- Pressing the configured keybind again while open auto-closes the inline panel.
        local lifecycle = InlineChat.Internal.Lifecycle
        InlineChat.State.part = focusPart
        InlineChat.State.toggleKeyHeld = true
        InlineChat.State.suppressReopenUntilRelease = false
        keyDown = true
        T.falsy(lifecycle.PollToggleClose(), "held opening key does not immediately close inline chat")
        T.truthy(InlineChat.State.part ~= nil, "inline chat stays open while opening key is still held")
        keyDown = false
        T.falsy(lifecycle.PollToggleClose(), "releasing opening key arms toggle-close")
        keyDown = true
        T.truthy(lifecycle.PollToggleClose(), "pressing configured keybind again closes inline chat")
        T.equal(InlineChat.State.part, nil, "toggle-close cleared active inline panel")
        T.falsy(registeredPress.isEnabled(), "reopen is suppressed until toggle key is released")
        keyDown = false
        T.truthy(registeredPress.isEnabled(), "keybind re-enables once toggle key is released")

        local inputOptions = InlineChat.CreateInputPart({ x = 0, y = 0, width = 320, height = 108 })
        local readyState = inputOptions.getState({
            session = {},
            isConversationInteractive = function() return true end,
        }, inputOptions)
        T.equal(readyState.statusText, "", "ready inline input does not render a generic status footer")

        -- Fail closed when DialogueInput is genuinely unloaded; route cleanly through PNC.ConvoEngine.DialogueInput when present.
        local semanticRequire = require
        local legacyCalled = false
        PNC.ConvoEngine = nil
        PNC.PBrainZ = { Submit = function() legacyCalled = true; return true end }
        require = function(name)
            if name == "PNC/ConvoEngine/RuntimeFacade" or name == "PNC/ConvoEngine/Dialogue/Input" then return true end
            return semanticRequire(name)
        end
        local unavailAccepted, unavailReason = inputOptions.submit({}, "hello there", inputOptions)
        T.equal(unavailAccepted, false, "missing ConvoEngine input rejects submission")
        T.equal(unavailReason, "semantic_input_unavailable", "missing ConvoEngine input returns stable reason")
        T.falsy(legacyCalled, "missing semantic input never bypasses into PBrainZ")

        local submitCalls = {}
        PNC.ConvoEngine = {
            DialogueInput = {
                Submit = function(view, val)
                    submitCalls[#submitCalls + 1] = val
                    if val == "bye" then
                        view.lastSemanticDialogueResult = {
                            decision = { route = "deterministic", branch = "FAREWELL_ACKNOWLEDGED", closeConversation = true },
                        }
                    else
                        view.lastSemanticDialogueResult = {
                            decision = { route = "deterministic", branch = "GREET_ACKNOWLEDGED" },
                        }
                    end
                    return true, "accepted"
                end,
            },
        }
        local testHostClosedReason
        local submitView = { close = function(_, r) testHostClosedReason = r end }
        local okSub, okReason = InlineChat.Submit(submitView, "hello", {})
        T.equal(okSub, true, "InlineChat.Submit routes cleanly through PNC.ConvoEngine.DialogueInput")
        T.equal(okReason, "accepted", "InlineChat.Submit returns accepted")
        T.equal(submitCalls[1], "hello", "InlineChat.Submit passes submitted utterance")
        InlineChat.State.part = { inputMode = "nearest" }
        InlineChat.State.host = submitView
        InlineChat.State.hosts = { submitView }
        local byeSub = InlineChat.Submit(submitView, "bye", InlineChat.State.part)
        T.equal(byeSub, true, "InlineChat.Submit accepts semantic farewell")
        T.equal(testHostClosedReason, "semantic_farewell", "semantic farewell closes InlineChat cleanly")
        T.falsy(InlineChat.IsActive(), "InlineChat closes after semantic farewell")
        require = semanticRequire

        -- Verify group silent-close & single-primary farewell reason dedup.
        local closeReasons = {}
        local h1 = { close = function(_, r) closeReasons[1] = r end }
        local h2 = { close = function(_, r) closeReasons[2] = r end }
        InlineChat.State.part = { inputMode = "nearby" }
        InlineChat.State.host = h1
        InlineChat.State.hosts = { h1, h2 }
        InlineChat.State.hasUserSubmitted = false
        InlineChat.Close("user_closed")
        T.equal(closeReasons[1], "inline_silent_close", "untouched inline open/close uses silent close reason")
        T.equal(closeReasons[2], "inline_silent_close", "untouched inline group uses silent close reason")

        InlineChat.State.part = { inputMode = "nearby" }
        InlineChat.State.host = h1
        InlineChat.State.hosts = { h1, h2 }
        InlineChat.State.hasUserSubmitted = true
        InlineChat.Close("user_closed")
        T.equal(closeReasons[1], "user_closed", "interacted inline close fires farewell only for primary host")
        T.equal(closeReasons[2], "inline_group_silent_close", "interacted inline group suppresses duplicate farewells on secondary hosts")

        local inlineSource = T.read("ProjectHoomans", "client", "PNC/Conversation/InlineChat/PNC_InlineChatConfig.lua")
        T.contains(inlineSource, 'image = "media/ui/MP/mp_ui_emptyServer.png"', "inline single-target control keeps its person icon")
        T.contains(inlineSource, 'fallback = "SINGLE NPC"', "inline single-target control has a distinct hover name")
        T.contains(inlineSource, 'image = "media/ui/MP/mp_ui_playerCount.png"', "inline multi-target control keeps its group icon")
        T.contains(inlineSource, 'fallback = "NEARBY NPCS"', "inline multi-target control has a distinct hover name")

        local firstTarget = { id = "npc-one", name = "First NPC", zombie = first }
        local secondTarget = { id = "npc-two", name = "Second NPC", zombie = second }
        local otherTarget = { id = "npc-other", name = "Other NPC" }
        local failHostID
        local failAllHosts = false
        PNC.CompanionTargetResolver.ResolveNearestCycle = function(_, currentID, _, scope)
            local target = tostring(currentID or "") == firstTarget.id and secondTarget or firstTarget
            return { scope = scope, target = target, targets = { target } }
        end
        PNC.CompanionTargetResolver.ResolveRecipients = function(_, mode, _, scope)
            if scope == "other" then
                return { scope = scope, target = otherTarget, targets = { otherTarget } }
            end
            if mode == "nearby" then
                return { scope = scope, target = firstTarget, targets = { firstTarget, secondTarget } }
            end
            return { scope = scope, target = firstTarget, targets = { firstTarget } }
        end
        PNC.CompanionTargetResolver.BuildConversationEntry = function(target)
            return { id = target.id, name = target.name, source = target, zombie = target.zombie }
        end
        PNC.Conversation.BuildDefinition = function(entry)
            return { npcID = entry.id, context = {} }
        end
        PsychopatzCore.Conversation = {
            CreateHeadless = function(definition)
                if failAllHosts or failHostID == definition.npcID then
                    return { spec = definition, closed = true, lifecycleError = "npc_unavailable" }
                end
                local host = { spec = definition, closed = false }
                function host:close() self.closed = true end
                return host
            end,
        }
        local modePart = {
            inputMode = "nearest",
            refreshControls = function() end,
            updateModeButtonStyles = function(self) self.visualMode = self.inputMode end,
        }
        local function commitModeForTest(mode)
            modePart.inputMode = mode
            modePart:updateModeButtonStyles()
        end
        InlineChat.State.part = modePart
        InlineChat.State.mode = "nearest"
        InlineChat.State.scope = "social"
        InlineChat.State.targetID = firstTarget.id
        InlineChat.State.hosts = {}
        InlineChat.State.entries = {}
        InlineChat.State.host = nil
        getSpecificPlayer = function() return targetPlayer end

        T.truthy(InlineChat.SetMode(modePart, "nearest", modePart), "repeated nearest mode click succeeds cleanly as no-op")
        commitModeForTest("nearest")
        T.equal(InlineChat.State.targetID, firstTarget.id, "repeated nearest mode click keeps current target unchanged")

        T.truthy(InlineChat.SetMode(modePart, "nearby", modePart), "nearby mode switches immediately")
        commitModeForTest("nearby")
        T.equal(modePart.inputMode, "nearby", "nearby mode updates the selected mode button state")
        T.equal(modePart.visualMode, "nearby", "nearby mode refreshes the selected mode styling")
        T.equal(#InlineChat.State.hosts, 2, "nearby mode creates a host for every nearby NPC")
        T.equal(InlineChat.State.targetID, firstTarget.id, "nearby mode preserves the selected target")

        T.truthy(InlineChat.SetMode(modePart, "nearest", modePart), "nearest mode switches back immediately")
        commitModeForTest("nearest")
        T.equal(InlineChat.State.targetID, firstTarget.id, "switching back to nearest selects the closest NPC")
        T.equal(#InlineChat.State.hosts, 1, "switching back to nearest retires the extra host")
        T.equal(second.highlights[#second.highlights].enabled, false, "switching back clears unselected outline")

        T.truthy(InlineChat.SetScope(modePart, true, modePart), "scope toggle switches to other NPCs immediately")
        T.equal(InlineChat.State.scope, "other", "scope toggle commits the other-NPC scope")
        T.equal(InlineChat.State.targetID, otherTarget.id, "scope toggle selects a target in the new scope")

        InlineChat.State.mode = "nearby"
        InlineChat.State.scope = "social"
        InlineChat.State.part = modePart
        local activeTargetID = InlineChat.State.targetID
        T.truthy(InlineChat.RequestFallback({ id = "fallback-npc" }, "test_fallback"), "fallback request is accepted")
        T.equal(InlineChat.State.mode, "nearby", "fallback request preserves active nearby mode")
        T.equal(InlineChat.State.targetID, activeTargetID, "fallback request preserves active target")
        T.equal(InlineChat.State.pendingFallbackMode, "nearest", "fallback mode is deferred until fallback open")
        InlineChat.State.pendingTargetEntry = nil
        InlineChat.State.pendingFallbackMode = nil
        InlineChat.State.pendingFallbackScope = nil
        InlineChat.State.pendingFallbackReason = nil
        InlineChat.State.pendingFallbackDeadline = nil
        InlineChat.State.pendingFallbackNextAttemptAt = nil

        failHostID = secondTarget.id
        modePart.inputMode = "nearest"
        InlineChat.State.mode = "nearest"
        InlineChat.State.scope = "social"
        InlineChat.State.targetID = firstTarget.id
        T.truthy(InlineChat.SetMode(modePart, "nearby", modePart), "nearby mode accepts healthy hosts when one is unavailable")
        T.equal(#InlineChat.State.hosts, 1, "nearby mode prunes unavailable host")
        T.equal(InlineChat.State.targetID, firstTarget.id, "nearby mode preserves healthy primary host")
        failHostID = nil

        failAllHosts = true
        modePart.inputMode = "nearest"
        InlineChat.State.mode = "nearest"
        InlineChat.State.scope = "social"
        InlineChat.State.targetID = firstTarget.id
        InlineChat.State.hosts = {}
        InlineChat.State.entries = {}
        T.falsy(InlineChat.SetMode(modePart, "nearby", modePart), "mode switch rejects when no host can be built")
        T.equal(InlineChat.State.mode, "nearest", "rejected mode switch preserves committed mode")
        T.equal(modePart.inputMode, "nearest", "rejected mode switch preserves widget mode")
        failAllHosts = false

        local replacement = { highlights = {}, colors = {} }
        function replacement:setOutlineHighlight(playerIndex, enabled)
            self.highlights[#self.highlights + 1] = { playerIndex = playerIndex, enabled = enabled }
        end
        function replacement:setOutlineHighlightCol(playerIndex, r, g, b, a)
            self.colors[#self.colors + 1] = { playerIndex = playerIndex, r = r, g = g, b = b, a = a }
        end
        PNC.Registry = { GetLiveZombie = function(id) return tostring(id) == "npc-one" and replacement or nil end }
        InlineChat.State.entries = { { id = "npc-one", zombie = first } }
        InlineChat.State.highlightedZombies = { ["npc-one"] = first }
        InlineChat.RefreshHighlights()
        T.equal(first.highlights[#first.highlights].enabled, false, "stale body loses native outline after replacement")
        T.equal(replacement.highlights[1].enabled, true, "current body receives native outline after replacement")
        InlineChat.ClearHighlights()

        InlineChat.State.part = nil
        local closedReason
        PsychopatzCore.Conversation.instance = { close = function(_, reason) closedReason = reason end }
        local selectedEntry = { id = "hostile-selected", name = "Hostile Selected", x = 2, y = 0, z = 0 }
        T.truthy(InlineChat.OpenForTarget(selectedEntry), "hostile conversation requests nameplate handoff")
        T.equal(InlineChat.State.pendingTargetEntry, selectedEntry, "handoff keeps selected target entry")
        T.equal(InlineChat.State.scope, "other", "hostile handoff selects non-colonist scope")
        T.equal(closedReason, "nameplate_fallback", "handoff closes full conversation view")
        PsychopatzCore.Conversation.instance = nil
        InlineChat.State.pendingTargetEntry = nil
        InlineChat.State.pendingFallbackReason = nil
        InlineChat.State.pendingFallbackDeadline = nil
        InlineChat.State.pendingFallbackNextAttemptAt = nil
        InlineChat.Close("test_cleanup")

        local lifecyclePart = { inputMode = "nearby", refreshControls = function() end, updateModeButtonStyles = function() end }
        local lifecyclePrimary = { closed = false, session = { updates = 0 } }
        function lifecyclePrimary.session:update() self.updates = self.updates + 1 end
        function lifecyclePrimary:updateLifecycle() return nil end
        local lifecycleSecondary = { closed = false }
        function lifecycleSecondary:updateLifecycle() self.closed = true; return "npc_unavailable" end
        InlineChat.State.part = lifecyclePart
        InlineChat.State.host = lifecyclePrimary
        InlineChat.State.hosts = { lifecyclePrimary, lifecycleSecondary }
        InlineChat.State.entries = { { id = "primary" }, { id = "secondary" } }
        InlineChat.State.nextLifecycleAt, InlineChat.State.nextContextRefreshAt, InlineChat.State.nextControlsRefreshAt = 0, math.huge, math.huge
        InlineChat.Update()
        T.truthy(InlineChat.State.part, "secondary nearby recipient does not close compact input")
        T.equal(#InlineChat.State.hosts, 1, "unavailable secondary recipient is pruned")
        T.equal(lifecyclePrimary.session.updates, 1, "headless inline host advances conversation queue")
        InlineChat.Close("test_cleanup_lifecycle")

        local promotedPart = { inputMode = "nearby", refreshControls = function() end, updateModeButtonStyles = function() end }
        local failedPrimary = { closed = false }
        function failedPrimary:updateLifecycle() self.closed = true; return "npc_unavailable" end
        local promotedSecondary = { closed = false }
        function promotedSecondary:updateLifecycle() return nil end
        InlineChat.State.part = promotedPart
        InlineChat.State.mode = "nearby"
        InlineChat.State.host = failedPrimary
        InlineChat.State.hosts = { failedPrimary, promotedSecondary }
        InlineChat.State.entries = { { id = "primary" }, { id = "secondary" } }
        InlineChat.State.nextLifecycleAt, InlineChat.State.nextContextRefreshAt, InlineChat.State.nextControlsRefreshAt = 0, math.huge, math.huge
        InlineChat.Update()
        T.equal(InlineChat.State.host, promotedSecondary, "healthy nearby recipient is promoted")
        T.equal(InlineChat.State.targetID, "secondary", "promoted nearby recipient becomes target")
        InlineChat.Close("test_cleanup_promoted_lifecycle")

        local recoveryPart = { inputMode = "nearby", refreshControls = function() end, updateModeButtonStyles = function() end }
        failAllHosts = true
        InlineChat.State.part = recoveryPart
        InlineChat.State.mode = "nearby"
        InlineChat.State.scope = "social"
        InlineChat.State.targetID = firstTarget.id
        InlineChat.State.host = nil
        InlineChat.State.hosts = {}
        InlineChat.State.entries = {}
        InlineChat.State.nextLifecycleAt, InlineChat.State.nextContextRefreshAt, InlineChat.State.nextControlsRefreshAt = 0, math.huge, math.huge
        InlineChat.Update()
        T.truthy(InlineChat.State.part, "all unavailable hosts preserve panel for grace recovery")
        failAllHosts = false
        InlineChat.State.nextLifecycleAt = 0
        InlineChat.State.nextRecoveryAt = 0
        InlineChat.Update()
        T.equal(#InlineChat.State.hosts, 2, "compact input recovers nearby hosts")
        T.equal(InlineChat.State.targetID, firstTarget.id, "recovered nearby hosts preserve selected target")
        InlineChat.Close("test_cleanup_recovery")
    end)

    T.test("pbrainz_identity", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "client" } })

        PNC = {}
        local mode = "Multiplayer"
        local save = "/home/player/Zomboid/Saves/Multiplayer/TestServer"
        getWorld = function()
            return {
                getGameMode = function() return mode end,
                getWorld = function() return "Muldraugh, KY" end,
            }
        end
        getCurrentSaveName = function() return save end
        getServerName = function() return "TestServer" end
        getServerIP = function() return "127.0.0.1" end
        getServerPort = function() return "16261" end

        local identity = T.load(
            "ProjectHoomans",
            "client",
            "PNC/Integrations/PBrainZ/PNC_PBrainZ_Identity.lua"
        )
        local multiplayer = identity.Current()
        T.equal(multiplayer.world_mode, "multiplayer", "multiplayer mode")
        T.equal(multiplayer.server_instance_id, "TestServer|127.0.0.1|16261",
            "stable multiplayer server identity")
        T.equal(multiplayer.server_world_generation, "Multiplayer/TestServer",
            "portable multiplayer world generation")

        mode = "Apocalypse"
        save = "C:/Users/player/Zomboid/Saves/Apocalypse/Save One"
        local singleplayer = identity.Current()
        T.equal(singleplayer.world_mode, "singleplayer", "singleplayer mode")
        T.equal(singleplayer.save_relative_path, "Apocalypse/Save One",
            "Windows save path normalized below Saves")
    end)

    T.test("pbrainz_input", function()
        -- uses shared kernel T
        T.addPackagePaths()
        package.path = T.path("PsychopatzCore", "common_client", "?.lua")
            .. ";" .. package.path

        local function derive(base)
            local child = {}
            child.__index = child
            setmetatable(child, { __index = base })
            return child
        end

        local Part = {
            derive = function(self)
                return derive(self)
            end,
        }
        Part.__index = Part

        ISPanel = {
            update = function(self)
                self.baseUpdateCount = (self.baseUpdateCount or 0) + 1
            end,
        }

        function Part:new(x, y, width, height, options)
            local object = {
                x = x,
                y = y,
                width = width,
                height = height,
                minimumHeight = options.minimumHeight,
                owner = options.owner,
                partID = options.partID,
            }
            setmetatable(object, self)
            return object
        end

        function Part:setHeight(value)
            self.height = value
        end

        function Part:getContentOpacity()
            return 1
        end
        function Part:getBackgroundOpacity()
            return 1
        end

        function Part:setVisible(value)
            self.visible = value
        end
        function Part:addChild(child)
            self.children = self.children or {}
            self.children[#self.children + 1] = child
        end

        local function makeEntry()
            local entry = {
                text = "",
                cursorPos = 0,
                width = 1,
                height = 1,
            }

            function entry:setMultipleLine(value)
                self.multipleLine = value
            end

            function entry:setMaxLines(value)
                self.maxLines = value
            end

            function entry:getText()
                return self.text
            end

            function entry:getInternalText()
                return self.text
            end

            function entry:setText(value)
                self.text = value or ""
            end

            function entry:getCursorPos()
                return self.cursorPos
            end

            function entry:setCursorPos(value)
                self.cursorPos = value
            end

            function entry:getWidth()
                return self.width
            end

            function entry:setX(value) self.x = value end
            function entry:setY(value) self.y = value end
            function entry:setWidth(value) self.width = value end
            function entry:setHeight(value) self.height = value end
            function entry:setEditable(value) self.editable = value end
            function entry:focus() self.focused = true end
            function entry:unfocus() self.unfocused = true end

            return entry
        end

        ISTextEntryBox = {}
        function ISTextEntryBox:new(text, x, y, width, height)
            local entry = makeEntry()
            entry.text = text or ""
            entry.x, entry.y = x or 0, y or 0
            entry.width, entry.height = width or 1, height or 1
            function entry:initialise() end
            function entry:instantiate() end
            function entry:setClearButton(value) self.clearButton = value end
            function entry:setOnlyNumbers(value) self.onlyNumbers = value end
            function entry:setMaxTextLength(value) self.maxTextLength = value end
            return entry
        end

        local function makeButton()
            local button = {}
            function button:setX(value) self.x = value end
            function button:setY(value) self.y = value end
            function button:setWidth(value) self.width = value end
            function button:setHeight(value) self.height = value end
            function button:setEnable(value)
                -- Mirrors the relevant ISButton behavior: the native control keeps
                -- the first enabled colors and restores them on later setEnable(true)
                -- calls.  The style marker is intentionally not restored; this is
                -- the stale-rendering case the production refresh must repair.
                if self.enabledVariant == nil then self.enabledVariant = self.variant end
                self.enabled = value
                if value and self.enabledVariant ~= nil then
                    self.variant = self.enabledVariant
                end
            end
            function button:setTitle(value) self.title = value end
            function button:setImage(value) self.image = value end
            return button
        end

        local entry
        local variantCalls = 0
        local UI = {
            CreateTextEntry = function()
                entry = makeEntry()
                return entry
            end,
            CreateButton = function(_, options)
                local button = makeButton()
                if options then
                    button:setTitle(options.title)
                    if options.image then button:setImage(options.image) end
                end
                return button
            end,
            SetButtonVariant = function(button, variant)
                variantCalls = variantCalls + 1
                button.variant = variant
                button.psychopatzVariant = variant
            end,
        }

        PsychopatzCore = {
            Conversation = {
                Text = {
                    Resolve = function(value, fallback)
                        return type(value) == "table" and (value.fallback or fallback)
                        or tostring(value or fallback or "")
                    end,
                },
                Opacity = {
                    GetSignature = function() return "test-opacity" end,
                },
            },
            UI = UI,
        }
        Keyboard = {
            KEY_LSHIFT = 42,
            KEY_RSHIFT = 54,
            down = {},
        }
        function Keyboard.isKeyDown(key)
            return Keyboard.down[key] == true
        end

        package.preload["ISUI/ISButton"] = function() return true end
        package.preload["ISUI/ISPanel"] = function() return ISPanel end
        package.preload["ISUI/ISTextEntryBox"] = function() return true end
        package.preload["ISUI/ISScrollingListBox"] = function() return true end
        package.preload["PsychopatzCore/UI/PsychopatzUI"] = function() return UI end
        package.preload["PsychopatzCore/UI/Components/PsychopatzUIControls"] =
            function() return UI end
        package.preload["PsychopatzCore/UI/Components/PsychopatzTextEntry"] =
            function() return UI end
        package.preload["PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationPart"] =
            function()
                PsychopatzConversationPart = Part
                return Part
            end

        T.load(
            "PsychopatzCore",
            "common_client",
            "PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationHeadlessInput.lua"
        )

        local submitted = {}
        local input = PsychopatzConversationHeadlessInput:new(0, 0, 280, 82, {
            submit = function(_, value)
                submitted[#submitted + 1] = value
                return true
            end,
        })
        input:createChildren()

        T.falsy(entry.multipleLine, "submit-on-enter input remains in command mode")

        entry:setText("hello")
        entry:setCursorPos(5)
        entry.onCommandEntered()
        T.equal(submitted[1], "hello", "plain Enter submits the input")
        T.equal(entry:getText(), "", "accepted submission clears the input")

        entry:setText("hello world")
        entry:setCursorPos(5)
        Keyboard.down[Keyboard.KEY_LSHIFT] = true
        entry.onCommandEntered()
        Keyboard.down[Keyboard.KEY_LSHIFT] = false
        T.equal(#submitted, 1, "Shift+Enter does not submit")
        T.equal(entry:getText(), "hello\n world", "Shift+Enter inserts a newline at the caret")
        T.equal(entry:getCursorPos(), 6, "newline leaves the caret after the inserted line break")
        T.truthy(input.inputHeight > 26, "newline expands the input height")

        input:focusInput()
        T.truthy(input:blurInput(), "input exposes a reusable blur operation")
        T.truthy(entry.unfocused, "blur operation releases the native text entry")

        local interactive = false
        local dynamicInput = PsychopatzConversationHeadlessInput:new(0, 0, 280, 82, {
            getState = function()
                return { visible = true, enabled = interactive }
            end,
        })
        dynamicInput:createChildren()
        T.falsy(dynamicInput.sendButton.enabled,
            "input starts disabled before the conversation session is ready")
        interactive = true
        dynamicInput:update()
        T.truthy(dynamicInput.sendButton.enabled,
            "full-screen input enables itself when the session becomes interactive")
        T.equal(dynamicInput.baseUpdateCount, 1,
            "input update keeps the native child update lifecycle")

        local modeInput = PsychopatzConversationHeadlessInput:new(0, 0, 320, 108, {
            modeButtons = {
                { id = "nearest", mode = "nearest", title = "SINGLE NPC", image = "single.png" },
                { id = "nearby", mode = "nearby", title = "NEARBY NPCS", image = "group.png" },
            },
        })
        modeInput:createChildren()
        local initialVariantCalls = variantCalls
        T.equal(modeInput.modeButtons[1].button.image, "single.png",
            "single-target mode keeps its icon")
        T.equal(modeInput.modeButtons[2].button.image, "group.png",
            "multiple-target mode keeps its icon")
        T.equal(modeInput.modeButtons[1].button.title, "",
            "single-target mode uses its hover name instead of a visible label")
        T.equal(modeInput.modeButtons[1].button.tooltip, "SINGLE NPC",
            "single-target mode exposes its distinct hover name")
        T.equal(modeInput.modeButtons[2].button.tooltip, "NEARBY NPCS",
            "multiple-target mode exposes its distinct hover name")
        T.equal(modeInput.modeButtons[1].button.variant, "selected",
            "nearest mode starts selected")
        T.equal(modeInput.modeButtons[2].button.variant, "quiet",
            "nearby mode starts unselected")
        modeInput:updateModeButtonStyles()
        T.equal(variantCalls, initialVariantCalls,
            "stable mode refresh does not repaint the mode buttons")
        T.equal(modeInput.modeButtons[1].button.variant, "selected",
            "stable mode refresh does not change the selected state")
        local repairVariantCalls = variantCalls
        modeInput.modeButtons[2].button.variant = "selected"
        modeInput.modeButtons[2].button.psychopatzVariant = "selected"
        modeInput:updateModeButtonStyles()
        T.equal(variantCalls, repairVariantCalls + 1,
            "mode refresh repairs a stale native button variant")
        T.equal(modeInput.modeButtons[2].button.variant, "quiet",
            "mode refresh restores the unselected button variant")

        local refreshInput = PsychopatzConversationHeadlessInput:new(0, 0, 320, 108, {
            modeButtons = {
                { id = "nearest", mode = "nearest", title = "SINGLE NPC" },
                { id = "nearby", mode = "nearby", title = "NEARBY NPCS" },
            },
            getState = function()
                return { visible = true, enabled = true }
            end,
        })
        refreshInput:createChildren()
        refreshInput:refreshControls()
        refreshInput.inputMode = "nearby"
        refreshInput:refreshControls()
        T.equal(refreshInput.modeButtons[1].button.variant, "quiet",
            "control refresh clears the old single-target selected style")
        T.equal(refreshInput.modeButtons[2].button.variant, "selected",
            "control refresh paints the nearby-target selected style last")

        local modeChanges = {}
        local selectableInput = PsychopatzConversationHeadlessInput:new(0, 0, 320, 108, {
            modeButtons = {
                { id = "nearest", mode = "nearest", title = "NEAREST NPC" },
                { id = "nearby", mode = "nearby", title = "NEARBY NPCS" },
            },
            onModeChanged = function(_, mode)
                modeChanges[#modeChanges + 1] = mode
                return true
            end,
        })
        selectableInput:createChildren()
        selectableInput:onModePressed("nearest")
        selectableInput:onModePressed("nearest")
        selectableInput:onModePressed("nearby")
        T.equal(modeChanges[1], "nearest",
            "nearest mode invokes its integration callback")
        T.equal(modeChanges[2], "nearest",
            "repeated nearest clicks invoke the callback for cycling")
        T.equal(modeChanges[3], "nearby",
            "nearby mode invokes its integration callback live")

        local callbackMode
        local rejectingInput = PsychopatzConversationHeadlessInput:new(0, 0, 320, 108, {
            modeButtons = {
                { id = "nearest", mode = "nearest", title = "NEAREST NPC" },
                { id = "nearby", mode = "nearby", title = "NEARBY NPCS" },
            },
            onModeChanged = function(_, mode, widget)
                callbackMode = widget.inputMode
                return mode ~= "nearby"
            end,
        })
        rejectingInput:createChildren()
        T.falsy(rejectingInput:onModePressed("nearby"),
            "rejected mode callback does not commit the new mode")
        T.equal(callbackMode, "nearest",
            "mode callback observes the previously committed selection")
        T.equal(rejectingInput.inputMode, "nearest",
            "rejected mode callback preserves the widget selection")

        local toggleChanges = {}
        local toggleInput = PsychopatzConversationHeadlessInput:new(0, 0, 320, 108, {
            submit = function() return true end,
            toggleButton = {
                id = "scope",
                title = "COLONISTS",
                alternateTitle = "OTHER NPCS",
            },
            onToggleChanged = function(_, value)
                toggleChanges[#toggleChanges + 1] = value
                return true
            end,
        })
        toggleInput:createChildren()
        T.equal(toggleInput.inputY, 54,
            "a scope toggle keeps the input below the control row")
        T.equal(toggleInput.toggleButton.button.title, "COLONISTS",
            "the scope toggle starts on colonists")
        toggleInput:onTogglePressed()
        T.equal(toggleInput.toggleValue, true,
            "the scope toggle switches to the alternate scope")
        T.equal(toggleInput.toggleButton.button.title, "OTHER NPCS",
            "the scope toggle updates its title")
        T.equal(toggleChanges[1], true,
            "the scope toggle notifies its integration callback")
    end)

    T.test("pbrainz_memory", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PsychopatzCore = { Conversation = {} }
        PNC = {
            Network = {
                ClientState = {
                    playerContext = { characterUUID = "player-one" },
                },
            },
        }
        local modData = {}
        getTimeInMillis = function() return 1000 end
        getCurrentSaveName = function()
            return "/home/player/Zomboid/Saves/Apocalypse/Save One"
        end
        getWorld = function()
            return {
                getGameMode = function() return "Apocalypse" end,
                getWorld = function() return "Muldraugh, KY" end,
            }
        end
        getGameTime = function()
            return {
                getWorldAgeHours = function() return 73.5 end,
                getYear = function() return 1993 end,
                getMonth = function() return 6 end,
                getDay = function() return 3 end,
                getHour = function() return 9 end,
                getMinutes = function() return 30 end,
            }
        end
        getSpecificPlayer = function()
            return {
                getFullName = function() return "Alex Survivor" end,
            }
        end
        ModData = {
            getOrCreate = function(key)
                modData[key] = modData[key] or {}
                return modData[key]
            end,
        }
        -- A retired pre-canonical root must not be imported into current state.
        local retiredMemoryKey = "PNC_HoomansLLM" .. "Memory"
        modData[retiredMemoryKey] = {
            version = 1,
            records = {
                {
                    event_id = "retired-memory-event",
                    primitive_type = "first_meeting",
                    player_uuid = "player-one",
                    npc_uuid = "npc-retired",
                    event_time = { kind = "pre_outbreak" },
                },
            },
            index = { ["retired-memory-event"] = true },
            indexReady = true,
        }

        T.load("PsychopatzCore", "common",
            "PsychopatzCore/Conversation/PsychopatzConversationMessage.lua")
        T.load("ProjectHoomans", "client",
            "PNC/Integrations/PBrainZ/PNC_PBrainZ_Memory.lua")

        local Memory = PNC.PBrainZ.Memory
        local initialBatch = Memory.Poll()
        T.equal(initialBatch.pendingCount, 0,
            "canonical memory starts empty when only a retired root exists")
        T.truthy(Memory.IsNameQuestion("What's your name?"),
            "natural-language name question is recognized")
        T.truthy(Memory.IsNameQuestion("what is your name"),
            "plain name question is recognized")
        T.falsy(Memory.IsNameQuestion("Where are you going?"),
            "unrelated question is not recognized")
        local ok, state = Memory.EnqueueFirstMeeting("npc-one", "Harley", "request-one")
        T.truthy(ok, "first meeting queues")
        T.equal(state, "queued", "first meeting queue state")
        local duplicate, duplicateState = Memory.EnqueueFirstMeeting(
            "npc-one", "Harley", "request-retry"
        )
        T.truthy(duplicate, "duplicate first meeting is accepted")
        T.equal(duplicateState, "duplicate", "duplicate first meeting state")

        local queued = Memory.EnqueueSnapshotPrimitives({
            {
                primitive_type = "pre_outbreak_relationship",
                player_uuid = "player-one",
                npc_uuid = "npc-two",
                npc_name = "Morgan",
                relationship_kind = "friend",
                variant_key = "friend-01",
                event_time = { kind = "pre_outbreak" },
                source = "lifelong_relationship",
                authoritative = true,
            },
        })
        T.equal(queued, 1, "server relationship primitive queues")

        local batch = Memory.Poll()
        T.equal(#batch.memory_primitives, 2, "primitive batch is bounded and populated")
        T.equal(batch.memory_primitives[1].event_time.game_day, 3,
            "first meeting uses in-world game day")
        T.equal(batch.memory_primitives[1].event_time.month, 7,
            "calendar month is normalized to one-based")
        T.equal(batch.memory_primitives[1].event_time.day, 4,
            "calendar day is normalized to one-based")
        T.equal(batch.memory_primitives[2].event_time.kind, "pre_outbreak",
            "relationship uses pre-outbreak event time")

        local sync = T.load("ProjectHoomans", "client",
            "PNC/Integrations/PBrainZ/PNC_PBrainZ_ConversationMemorySync.lua")
        local syncBatch = sync.Poll()
        T.equal(#syncBatch.memory_primitives, 2,
            "conversation sync exposes primitive outbox")
        T.equal(syncBatch.memory_context.world_mode, "singleplayer",
            "conversation sync exposes active world mode")
        T.equal(syncBatch.memory_context.event_time.label,
            "July 4, 1993 (Day 3, 09:30)",
            "conversation sync exposes parseable calendar label")

        local eventIDs = {
            batch.memory_primitives[1].event_id,
            batch.memory_primitives[2].event_id,
        }
        local ack = sync.Ack({ event_ids = eventIDs })
        T.equal(ack.primitivesAcknowledged, 2, "primitive IDs are acknowledged")
        T.equal(Memory.Poll().pendingCount, 0, "ack clears durable primitive outbox")

        local handlers = {}
        PNC.Client = {
            Internal = {
                RegisterServerCommand = function(command, handler)
                    handlers[command] = handler
                end,
            },
        }
        PNC.Const = {
            CMD_KNOWLEDGE_DEBUG = "KnowledgeDebug",
            CMD_KNOWLEDGE_DISCLOSURE = "KnowledgeDisclosure",
            CMD_NPC_KNOWLEDGE = "NPCKnowledge",
            CMD_NPC_PRESENTATION = "NPCPresentation",
            CMD_PLAYER_BOOTSTRAP = "PlayerBootstrap",
        }
        PNC.Core = {}
        PNC.Conversation = {}
        T.load("ProjectHoomans", "client",
            "PNC/Networking/ClientCommandRouter/PNC_ClientCommandRouter_Knowledge.lua")
        handlers[PNC.Const.CMD_KNOWLEDGE_DISCLOSURE]({
            success = true,
            topicID = "identity_name",
            npcID = "npc-three",
            presentation = { displayName = "Jordan" },
            requestID = "request-three",
        })
        local disclosureBatch = Memory.Poll()
        T.equal(#disclosureBatch.memory_primitives, 1,
            "successful name disclosure records first meeting")
        T.equal(disclosureBatch.memory_primitives[1].npc_name, "Jordan",
            "first meeting keeps the NPC display name")
    end)

    T.test("pbrainz_native_button", function()
        -- uses shared kernel T
        T.addPackagePaths()
        package.path = T.path("PsychopatzCore", "common_client", "?.lua")
            .. ";" .. package.path

        local function copyColor(color)
            return {
                r = color.r, g = color.g, b = color.b, a = color.a,
            }
        end

        local function sameColor(left, right)
            return left and right
                and left.r == right.r
                and left.g == right.g
                and left.b == right.b
                and left.a == right.a
        end

        local colors = {
            surface = { r = 0.065, g = 0.078, b = 0.092, a = 0.98 },
            surfaceRaised = { r = 0.09, g = 0.108, b = 0.125, a = 0.98 },
            surfaceHover = { r = 0.12, g = 0.145, b = 0.17, a = 1 },
            border = { r = 0.23, g = 0.28, b = 0.32, a = 0.9 },
            accent = { r = 0.2, g = 0.72, b = 0.82, a = 1 },
            accentDark = { r = 0.08, g = 0.31, b = 0.38, a = 1 },
            text = { r = 0.91, g = 0.94, b = 0.96, a = 1 },
            textMuted = { r = 0.58, g = 0.65, b = 0.7, a = 1 },
        }
        local themeRevision = 1
        local panelOpacity = 1
        local contentOpacity = 1

        local UI = {
            Theme = {
                colors = colors,
                Color = function(name, alpha)
                    local color = colors[name] or colors.text
                    local result = copyColor(color)
                    if alpha ~= nil then result.a = alpha end
                    return result
                end,
                GetRevision = function() return themeRevision end,
            },
            ImageResolver = {
                Resolve = function(path) return path end,
            },
            Layout = {
                Pixels = function(value) return value end,
            },
        }

        PsychopatzCore = {
            UI = UI,
            Conversation = {
                Text = {
                    Resolve = function(value, fallback)
                        return type(value) == "table"
                            and (value.fallback or fallback)
                        or tostring(value or fallback or "")
                    end,
                },
                Opacity = {
                    GetSignature = function()
                        return tostring(panelOpacity) .. ":" .. tostring(contentOpacity)
                    end,
                },
            },
        }

        -- This is the relevant Build 42 ISButton contract from the installed game's
        -- ISUI/ISButton.lua. In particular, setEnable() snapshots the first enabled
        -- colors and restores that cache on every later enable call.
        ISButton = {}
        function ISButton:new(x, y, width, height, title, target, onclick)
            local button = {
                x = x,
                y = y,
                width = width,
                height = height,
                title = title,
                target = target,
                onclick = onclick,
                enable = true,
                backgroundColor = { r = 0, g = 0, b = 0, a = 1 },
                backgroundColorMouseOver = { r = 0.3, g = 0.3, b = 0.3, a = 1 },
                borderColor = { r = 0.7, g = 0.7, b = 0.7, a = 1 },
                textColor = { r = 1, g = 1, b = 1, a = 1 },
                textureColor = { r = 1, g = 1, b = 1, a = 1 },
            }
            setmetatable(button, { __index = self })
            return button
        end
        function ISButton:initialise() end
        function ISButton:instantiate() end
        function ISButton:setX(value) self.x = value end
        function ISButton:setY(value) self.y = value end
        function ISButton:setWidth(value) self.width = value end
        function ISButton:setHeight(value) self.height = value end
        function ISButton:getX() return self.x end
        function ISButton:getY() return self.y end
        function ISButton:getWidth() return self.width end
        function ISButton:getHeight() return self.height end
        function ISButton:setTitle(value) self.title = value end
        function ISButton:setImage(value)
            self.image = value
        end
        function ISButton:setFont(value) self.font = value end
        function ISButton:setTextureRGBA(r, g, b, a)
            self.textureColor = { r = r, g = g, b = b, a = a }
        end
        function ISButton:setBorderRGBA(r, g, b, a)
            self.borderColor = { r = r, g = g, b = b, a = a }
        end
        function ISButton:setBackgroundRGBA(r, g, b, a)
            self.backgroundColor = { r = r, g = g, b = b, a = a }
        end
        function ISButton:setEnable(value)
            self.enable = value
            if not self.borderColorEnabled then
                self.borderColorEnabled = copyColor(self.borderColor)
                self.backgroundColorEnabled = copyColor(self.backgroundColor)
            end
            if value then
                self:setTextureRGBA(1, 1, 1, 1)
                self:setBorderRGBA(
                    self.borderColorEnabled.r,
                    self.borderColorEnabled.g,
                    self.borderColorEnabled.b,
                    self.borderColorEnabled.a
                )
                self:setBackgroundRGBA(
                    self.backgroundColorEnabled.r,
                    self.backgroundColorEnabled.g,
                    self.backgroundColorEnabled.b,
                    self.backgroundColorEnabled.a
                )
            else
                self:setTextureRGBA(0.3, 0.3, 0.3, 1)
                self:setBorderRGBA(0.7, 0.1, 0.1, 0.7)
                self:setBackgroundRGBA(0, 0, 0, 1)
            end
        end

        ISPanel = {}
        function ISPanel:derive(name)
            local child = { Type = name }
            child.__index = child
            setmetatable(child, { __index = self })
            return child
        end
        ISScrollingListBox = {}
        ISTextEntryBox = {}
        function ISTextEntryBox:new(text, x, y, width, height)
            local entry = {
                text = text or "",
                x = x or 0,
                y = y or 0,
                width = width or 1,
                height = height or 1,
            }
            setmetatable(entry, { __index = self })
            return entry
        end
        function ISTextEntryBox:initialise() end
        function ISTextEntryBox:instantiate() end
        function ISTextEntryBox:setX(value) self.x = value end
        function ISTextEntryBox:setY(value) self.y = value end
        function ISTextEntryBox:setWidth(value) self.width = value end
        function ISTextEntryBox:setHeight(value) self.height = value end
        function ISTextEntryBox:getWidth() return self.width end
        function ISTextEntryBox:getHeight() return self.height end
        function ISTextEntryBox:setText(value) self.text = value or "" end
        function ISTextEntryBox:getText() return self.text end
        function ISTextEntryBox:setMultipleLine(value) self.multipleLine = value end
        function ISTextEntryBox:setMaxLines(value) self.maxLines = value end
        function ISTextEntryBox:setMaxTextLength(value) self.maxTextLength = value end
        function ISTextEntryBox:setClearButton(value) self.clearButton = value end
        function ISTextEntryBox:setOnlyNumbers(value) self.onlyNumbers = value end
        package.preload["ISUI/ISButton"] = function() return true end
        package.preload["ISUI/ISPanel"] = function() return true end
        package.preload["ISUI/ISImage"] = function()
            ISImage = ISImage or {}
            function ISImage:new(x, y, width, height, texture)
                return {
                    x = x, y = y, width = width, height = height, texture = texture,
                    initialise = function() end,
                    instantiate = function() end,
                    setWantMouseEvents = function() end,
                    setX = function(self, value) self.x = value end,
                    setY = function(self, value) self.y = value end,
                    setWidth = function(self, value) self.width = value end,
                    setHeight = function(self, value) self.height = value end,
                }
            end
            return ISImage
        end
        package.preload["ISUI/ISTextEntryBox"] = function() return true end
        package.preload["ISUI/ISScrollingListBox"] = function() return true end
        package.preload["PsychopatzCore/UI/Core/PsychopatzUILayout"] = function()
            return UI.Layout
        end
        package.preload["PsychopatzCore/UI/Components/PsychopatzVirtualizedList"] =
            function() return {} end
        package.preload["PsychopatzCore/UI/PsychopatzUI"] = function()
            return UI
        end

        local Part = {}
        Part.__index = Part
        function Part:derive()
            local child = {}
            child.__index = child
            setmetatable(child, { __index = self })
            return child
        end
        function Part:new(x, y, width, height, options)
            local object = {
                x = x,
                y = y,
                width = width,
                height = height,
                owner = options and options.owner,
                minimumHeight = options and options.minimumHeight,
                minimumWidth = options and options.minimumWidth,
                children = {},
            }
            setmetatable(object, self)
            return object
        end
        function Part:addChild(child) self.children[#self.children + 1] = child end
        function Part:setHeight(value) self.height = value end
        function Part:setVisible(value) self.visible = value end
        function Part:getContentOpacity() return contentOpacity end
        function Part:getBackgroundOpacity() return panelOpacity end

        package.preload["PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationPart"] =
            function()
                PsychopatzConversationPart = Part
                return Part
            end

        UI.CreateButton = function(parent, definition)
            local button = ISButton:new(
                0, 0, 1, 1,
                tostring(definition.title or ""),
                definition.target or parent,
                definition.onclick
            )
            button.internal = definition.id
            button:initialise()
            button:instantiate()
            if definition.image then button:setImage(definition.image) end
            UI.StyleButton(button, definition.variant)
            if parent then parent:addChild(button) end
            return button
        end

        UI.CreateTextEntry = function(parent)
            local entry = {
                width = 1,
                height = 1,
                text = "",
            }
            function entry:setX(value) self.x = value end
            function entry:setY(value) self.y = value end
            function entry:setWidth(value) self.width = value end
            function entry:setHeight(value) self.height = value end
            function entry:getWidth() return self.width end
            function entry:getText() return self.text end
            function entry:setText(value) self.text = value or "" end
            function entry:setEditable(value) self.editable = value end
            function entry:setMultipleLine(value) self.multipleLine = value end
            function entry:setMaxLines(value) self.maxLines = value end
            if parent then parent:addChild(entry) end
            return entry
        end

        T.load(
            "PsychopatzCore",
            "client",
            "PsychopatzCore/UI/Components/PsychopatzUIControls.lua"
        )
        T.load(
            "PsychopatzCore",
            "common_client",
            "PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationHeadlessInput.lua"
        )
        UI.ImageResolver.Resolve = function(path) return path end
        UI.Theme.colors = colors
        UI.Theme.Color = function(name, alpha)
            local color = colors[name] or colors.text
            local result = copyColor(color)
            if alpha ~= nil then result.a = alpha end
            return result
        end
        UI.Theme.GetRevision = function() return themeRevision end

        local input = PsychopatzConversationHeadlessInput:new(0, 0, 320, 108, {
            modeButtons = {
                {
                    id = "nearest",
                    mode = "nearest",
                    title = "SINGLE NPC",
                    image = "single.png",
                },
                {
                    id = "nearby",
                    mode = "nearby",
                    title = "NEARBY NPCS",
                    image = "group.png",
                },
            },
            getState = function()
                return { visible = true, enabled = true }
            end,
        })
        input:createChildren()
        input:refreshControls()

        local function assertVariant(definition, expectedVariant)
            local button = definition.button
            local expectedBackground = colors[
                expectedVariant == "selected" and "accentDark" or "surface"
            ]
            local expectedBorder = colors[
                expectedVariant == "selected" and "accent" or "border"
            ]
            T.equal(button.psychopatzVariant, expectedVariant,
                definition.mode .. " variant marker")
            T.truthy(sameColor(button.backgroundColor, expectedBackground),
                definition.mode .. " live background")
            T.truthy(sameColor(button.backgroundColorEnabled, expectedBackground),
                definition.mode .. " native enabled background cache")
            T.truthy(sameColor(button.borderColor, expectedBorder),
                definition.mode .. " live border")
            T.truthy(sameColor(button.borderColorEnabled, expectedBorder),
                definition.mode .. " native enabled border cache")
            T.equal(button.enable, true, definition.mode .. " is enabled")
        end

        T.equal(#input.modeButtons, 2, "compact input owns one mode-button pair")
        T.equal(#input.children, 4, "compact input has one pair plus entry and send controls")
        T.equal(input.modeButtons[1].button.title, "", "single mode stays icon-only")
        T.equal(input.modeButtons[2].button.title, "", "nearby mode stays icon-only")
        T.equal(input.modeButtons[1].button.image, "single.png", "single icon is preserved")
        T.equal(input.modeButtons[2].button.image, "group.png", "nearby icon is preserved")
        T.equal(input.modeButtons[1].button.tooltip, "SINGLE NPC",
            "single icon has an unambiguous hover name")
        T.equal(input.modeButtons[2].button.tooltip, "NEARBY NPCS",
            "nearby icon has an unambiguous hover name")
        T.equal(input.modeButtons[1].button.x, 10, "single button x bound")
        T.equal(input.modeButtons[1].button.y, 29, "single button y bound")
        T.equal(input.modeButtons[2].button.x, 162, "nearby button x bound")
        T.equal(input.modeButtons[2].button.y, 29, "nearby button y bound")
        assertVariant(input.modeButtons[1], "selected")
        assertVariant(input.modeButtons[2], "quiet")

        -- Exercise the live click -> commit -> native refresh -> theme refresh path
        -- repeatedly. This catches the old bug where the marker changed but the
        -- native setEnable() cache restored the first variant on the next refresh.
        for iteration = 1, 24 do
            local requested = iteration % 2 == 1 and "nearby" or "nearest"
            T.truthy(input:onModePressed(requested),
                "mode click accepted without rebuilding the input panel")
            T.equal(input.inputMode, requested, "committed mode after click")
            input:refreshControls()
            UI.RefreshTheme(input)
            input:refreshControls()
            local selected = requested == "nearest" and 1 or 2
            local quiet = requested == "nearest" and 2 or 1
            assertVariant(input.modeButtons[selected], "selected")
            assertVariant(input.modeButtons[quiet], "quiet")
        end

        colors.accentDark = { r = 0.28, g = 0.12, b = 0.42, a = 1 }
        colors.accent = { r = 0.68, g = 0.48, b = 0.95, a = 1 }
        themeRevision = themeRevision + 1
        input:refreshControls()
        assertVariant(input.modeButtons[1], "selected")
        assertVariant(input.modeButtons[2], "quiet")

        panelOpacity = 0.25
        contentOpacity = 0.75
        input:refreshOpacity()
        T.equal(input.modeButtons[1].button.backgroundColor.a, 0.75,
            "native button surfaces use content opacity")
        T.equal(input.modeButtons[1].button.textColor.a, 0.75,
            "native button labels use content opacity")
        T.equal(input.modeButtons[1].button.textureColor.a, 0.75,
            "native button icons use content opacity")
    end)

    T.test("pbrainz_provider_availability", function()
        -- uses shared kernel T
        T.addPackagePaths()
        local mem, StoreManager = T.installMemoryStorage()

        local originalCore = PsychopatzCore
        local originalPNC = PNC
        local originalClock = getTimeInMillis

        PsychopatzCore = {
            Bridge = {
                GetRuntimeInfo = function()
                    return { runtime_id = "runtime-current" }
                end,
            },
            BridgeBootstrap = {
                IsEnabled = function() return true end,
            },
        }
        PNC = { PBrainZ = {} }
        getTimeInMillis = function() return 5000 end

        local Runtime = T.load(
            "ProjectHoomans",
            "client",
            "PNC/Integrations/PBrainZ/PNC_PBrainZ_Runtime.lua"
        )
        local statePath = "bridge/state/provider_state.json"
        local markerPath = "bridge/state/provider_state.ready.txt"
        StoreManager.saveLocalText("core", statePath,
            "{\"runtime_id\":\"runtime-current\",\"status\":\"ready\",\"ready\":true,\"heartbeat_ms\":4000}")
        StoreManager.saveLocalText("core", markerPath, "runtime-current")

        local ready = Runtime.GetProviderStatus()
        T.equal(ready.ready, true, "fresh matching worker heartbeat is ready")
        T.equal(Runtime.IsProviderAvailable(), true,
            "runtime exposes the provider availability gate")

        StoreManager.saveLocalText("core", statePath,
            "{\"runtime_id\":\"runtime-current\",\"status\":\"ready\",\"ready\":true,\"heartbeat_ms\":0}")
        local stale = Runtime.GetProviderStatus()
        T.equal(stale.ready, false, "stale heartbeat disables the remote route")
        T.equal(stale.reason, "heartbeat_stale", "stale heartbeat is diagnosable")

        StoreManager.saveLocalText("core", statePath,
            "{\"runtime_id\":\"runtime-old\",\"status\":\"ready\",\"ready\":true,\"heartbeat_ms\":4000}")
        StoreManager.saveLocalText("core", markerPath, "runtime-old")
        local oldRuntime = Runtime.GetProviderStatus()
        T.equal(oldRuntime.ready, false, "old game runtime cannot enable the provider")
        T.equal(oldRuntime.reason, "stale_runtime", "runtime mismatch is diagnosable")

        StoreManager.deleteLocal("core", statePath)
        StoreManager.deleteLocal("core", markerPath)
        local stopped = Runtime.GetProviderStatus()
        T.equal(stopped.ready, false, "missing worker heartbeat disables the provider")

        PsychopatzCore = originalCore
        PNC = originalPNC
        getTimeInMillis = originalClock
    end)

    T.test("pbrainz_semantic_result", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PsychopatzCore = {}
        PNC = {
            ConvoEngine = {},
            PBrainZ = { Internal = {} },
        }
        PNC.ConvoEngine = PNC.ConvoEngine or {}

        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/PNC_SemanticLLMResult.lua"
        )

        local dispatched
        PNC.ConvoEngine.DialogueInput = {
            Internal = {
                DispatchAction = function(view, result, rawText)
                    dispatched = {
                        view = view,
                        result = result,
                        rawText = rawText,
                    }
                    return { status = "accepted", accepted = true }
                end,
            },
        }

        local router = {
            ProcessIR = function(_, ir, context)
                return {
                    accepted = true,
                    ir = ir,
                    context = context,
                    decision = {
                        actionIntent = {
                            intent = ir.intent,
                            action = ir.action,
                        },
                    },
                }
            end,
        }
        local session = {
            semanticDialogueRouter = router,
            semanticDialoguePending = {
                rawText = "Could you bring me water?",
                normalizedText = "could you bring me water",
            },
        }
        local view = {
            spec = { npcID = "npc:alice" },
            session = session,
        }
        local pending = {
            view = view,
            npcID = "npc:alice",
            requestID = "llm:1",
            packet = {
                conversation_context = {
                    player_uuid = "player:one",
                    world_context = { timeBand = "dusk" },
                    current_topic = "resources",
                    semantic_dialogue_state = {
                        previousTopic = "weather",
                    },
                    semantic_entity_index = { byName = {} },
                    semantic_fact_values = {
                        LOCATION = { status = "unknown" },
                    },
                },
            },
        }

        local Adapter = T.load(
            "ProjectHoomans",
            "client",
            "PNC/Integrations/PBrainZ/PNC_PBrainZ_SemanticResult.lua"
        )
        local result, reason = Adapter.Apply(pending, {
            semantic_ir = {
                intent = "REQUEST",
                speech_act = "REQUEST",
                action = "FETCH",
                object = { category = "WATER" },
                confidence = 0.88,
            },
        })
        T.truthy(result, "structured LLM IR enters the conversation router")
        T.equal(reason, nil, "valid structured LLM IR has no reason")
        T.equal(result.ir.provenance.provider, "llm",
            "structured result retains LLM provenance")
        T.equal(result.context.worldContext.timeBand, "dusk",
            "structured result reuses the bounded world context")
        T.equal(result.context.currentTopic, "resources",
            "structured result reuses the current topic")
        T.equal(result.context.previousTopic, "weather",
            "structured result reuses prior dialogue context")
        T.equal(result.context.semanticFactValues.LOCATION.status, "unknown",
            "structured result reuses semantic fact projections")
        T.equal(session.semanticDialoguePending, nil,
            "accepted structured result clears the pending handoff")
        T.equal(session.semanticDialogueIR.object.category, "WATER",
            "session retains the canonical semantic IR")
        T.equal(dispatched.rawText, "Could you bring me water?",
            "downstream action sees the original utterance")
        T.equal(result.actionResult.status, "accepted",
            "action result remains downstream-owned")

        local missing, missingReason = Adapter.Apply(pending, {
            response_text = "legacy prose",
        })
        T.falsy(missing, "legacy response has no structured semantic result")
        T.equal(missingReason, "semantic_ir_missing",
            "legacy path is explicitly distinguishable")
    end)

    T.test("pbrainz_social_reaction", function()
        -- uses shared kernel T
        local SHARED = T.path("ProjectHoomans", "shared", "")
        local SERVER = T.path("ProjectHoomans", "server", "")
        T.addPackagePaths()

        local sent = {}
        local applyCount = 0
        local appliedEffect
        local appliedContext
        local relation = {
            exists = true,
            state = "Acquaintance",
            approval = 10,
            respect = 10,
            familiarity = 5,
            revision = 1,
            cooldowns = {},
        }
        local player = {
            getUsername = function() return "Tester" end,
            getOnlineID = function() return 7 end,
        }
        local record = {
            id = "npc-tool",
            alive = true,
            runtime = {
                conversationLease = {
                    token = "lease-token",
                    playerUsername = "Tester",
                    playerOnlineID = 7,
                },
            },
        }

        getGameTime = function()
            return { getWorldAgeHours = function() return 20 end }
        end

        PNC = {
            Const = { CMD_LLM_SOCIAL_REACTION = "LLMSocialReaction" },
            ServerCommandRouter = {},
            Registry = { Get = function(id) return id == record.id and record or nil end },
            Network = {
                SendLLMSocialReactionResult = function(_, result)
                    sent[#sent + 1] = result
                    return true
                end,
                SendConversationRelationship = function() return true end,
            },
            Conversation = {
                Authority = { Internal = {
                    ValidateLease = function(_, receivedRecord, token)
                        if receivedRecord ~= record or token ~= "lease-token" then
                            return false, "invalid_lease"
                        end
                        return true, "renewed", receivedRecord.runtime.conversationLease
                    end,
                    ValidateLLMRequest = function(_, receivedRecord, token, requestID)
                        if requestID == "pending-request"
                            and receivedRecord == record
                            and token == "lease-token"
                        then
                            return true, "reserved", receivedRecord.runtime.llmRequestLease
                        end
                        return PNC.Conversation.Authority.Internal.ValidateLease(
                            _, receivedRecord, token
                        )
                    end,
                } },
            },
            PlayerCharacters = {
                GetEntityKey = function() return "player:account:character-1" end,
            },
            Relationships = {
                Personal = { Queries = {
                    Get = function() return relation end,
                } },
                ApplyConversationEffect = function(_, _, effect, context)
                    applyCount = applyCount + 1
                    appliedEffect = effect
                    appliedContext = context
                    relation.approval = relation.approval + (effect.approval or 0)
                    relation.respect = relation.respect + (effect.respect or 0)
                    relation.familiarity = relation.familiarity + (effect.familiarity or 0)
                    relation.revision = relation.revision + 1
                    if context.cooldownType and context.cooldownUntil then
                        relation.cooldowns[context.cooldownType] =
                            context.cooldownUntil
                    end
                    return true, "applied", { memoryID = "memory-1" }
                end,
            },
        }

        T.load(SHARED .. "PNC/Core/Needs/PNC_NeedsDefinitions.lua")
        T.load(SHARED .. "PNC/Conversation/PNC_ConversationLLMTools.lua")
        T.load(SERVER .. "PNC/Networking/PNC_ServerCommandRouter.lua")
        local LoadedAuthority = T.load(SERVER .. "PNC/Conversation/PNC_LLMSocialReactionService.lua")

        local Authority = PNC.Conversation.Authority
        T.equal(LoadedAuthority, Authority,
            "Conversation LLM social reaction service populates PNC.Conversation.Authority")
        local accepted = Authority.HandleLLMSocialReaction(player, {
            requestID = "request-1",
            callID = "call-1",
            npcID = record.id,
            token = "lease-token",
            kind = "comfort",
            intensity = "normal",
        })
        T.truthy(accepted.accepted, "social reaction accepted")
        T.equal(accepted.reaction, "comfort", "reaction normalized")
        T.equal(accepted.replyContext.outcome, "accepted",
            "accepted result carries reply context")
        T.equal(applyCount, 1, "relationship effect applied once")
        T.truthy(sent[1] and sent[1].relationship, "bounded result returned")
        T.equal(appliedContext.cooldownType, "llm_positive_social",
            "positive reaction carries the shared cooldown into mutation")
        T.equal(appliedContext.cooldownUntil, 44,
            "positive reaction cooldown is one in-game day")
        T.equal(accepted.capabilities.positive_action_cooldown_active, true,
            "accepted result reports the positive cooldown")

        local positiveBlocked = Authority.HandleLLMSocialReaction(player, {
            requestID = "request-positive-blocked",
            callID = "call-positive-blocked",
            npcID = record.id,
            token = "lease-token",
            kind = "admire",
            intensity = "normal",
        })
        T.falsy(positiveBlocked.accepted,
            "a second positive reaction is blocked during the shared cooldown")
        T.equal(positiveBlocked.reason, "positive_cooldown_active",
            "positive cooldown rejection is diagnostic")
        T.equal(positiveBlocked.retryAfterWorldHours, 24,
            "cooldown rejection tells the LLM when it can retry")

        local duplicate = Authority.HandleLLMSocialReaction(player, {
            requestID = "request-1",
            callID = "call-1",
            npcID = record.id,
            token = "lease-token",
            kind = "comfort",
            intensity = "normal",
        })
        T.truthy(duplicate.accepted, "duplicate returns original result")
        T.equal(applyCount, 1, "duplicate does not mutate relationship twice")

        local insult = Authority.HandleLLMSocialReaction(player, {
            requestID = "request-3",
            callID = "call-3",
            npcID = record.id,
            token = "lease-token",
            kind = "insult",
            intensity = "normal",
            subtype = "hostile_abuse",
        })
        T.truthy(insult.accepted, "insult reaction accepted")
        T.equal(applyCount, 2, "insult relationship effect applied")
        T.equal(appliedEffect.memoryType, "player_insulted",
            "insult creates a named player-insulted memory")
        T.equal(appliedEffect.interactionType, "player_insulted",
            "insult creates a named interaction event")
        T.equal(appliedEffect.approval, -4, "insult lowers approval")
        T.equal(appliedEffect.respect, -3, "insult lowers respect")
        T.equal(appliedContext.interactionType, "player_insulted",
            "named interaction type reaches the mutation boundary")
        T.equal(insult.relationshipDelta.approval, -4,
            "authoritative result reports the applied approval delta")
        T.equal(insult.relationshipDelta.respect, -3,
            "authoritative result reports the applied respect delta")
        T.equal(insult.relationshipDelta.familiarity, 0,
            "authoritative result reports the applied familiarity delta")
        T.equal(insult.subtype, "hostile_abuse",
            "authoritative result preserves hostile subtype")
        T.equal(appliedEffect.subtype, "hostile_abuse",
            "relationship effect persists hostile subtype metadata")
        T.equal(insult.replyContext.subtype, "hostile_abuse",
            "reply context preserves hostile subtype")
        T.equal(insult.relationshipBefore.approval, 13,
            "authoritative result preserves the pre-mutation relationship")
        T.equal(insult.relationshipAfter.approval, 9,
            "authoritative result exposes the post-mutation relationship")
        T.equal(insult.capabilities.available_reactions[1], "insult",
            "insult remains available while positive actions are cooling down")

        record.runtime.llmRequestLease = {
            requestID = "pending-request",
            token = "lease-token",
            playerUsername = "Tester",
            playerOnlineID = 7,
            llmToolCalls = {},
            consumed = false,
        }
        local pendingInsult = Authority.HandleLLMSocialReaction(player, {
            requestID = "pending-request",
            callID = "pending-call",
            npcID = record.id,
            token = "lease-token",
            kind = "insult",
            intensity = "normal",
        })
        T.truthy(pendingInsult.accepted,
            "reserved request applies its social reaction after UI close")
        T.equal(record.runtime.llmRequestLease.consumed, true,
            "reserved request is consumed exactly once")
        local secondPendingCall = Authority.HandleLLMSocialReaction(player, {
            requestID = "pending-request",
            callID = "pending-call-2",
            npcID = record.id,
            token = "lease-token",
            kind = "insult",
            intensity = "normal",
        })
        T.falsy(secondPendingCall.accepted,
            "a consumed request rejects a second distinct tool call")
        T.equal(secondPendingCall.reason, "llm_request_consumed",
            "consumed request rejection is diagnostic")

        relation.cooldowns = {}
        local admire = Authority.HandleLLMSocialReaction(player, {
            requestID = "request-admire",
            callID = "call-admire",
            npcID = record.id,
            token = "lease-token",
            kind = "admire",
            intensity = "normal",
            subtype = "compliment",
        })
        T.truthy(admire.accepted, "admire reaches the authoritative mutation path")
        T.equal(admire.subtype, "compliment", "admire preserves compliment subtype")
        T.equal(appliedEffect.memoryType, "player_admired",
            "admire creates a typed relationship memory")
        T.equal(appliedEffect.interactionType, "player_admired",
            "admire creates a typed interaction event")

        relation.state = "Acquaintance"
        relation.approval = 10
        relation.familiarity = 5
        local gated = Authority.HandleLLMSocialReaction(player, {
            requestID = "request-2",
            callID = "call-2",
            npcID = record.id,
            token = "lease-token",
            kind = "flirt",
            intensity = "normal",
            subtype = "sexual_advance",
        })
        T.falsy(gated.accepted, "flirt is relationship-gated")
        T.equal(gated.reason, "relationship_gate", "relationship gate reason")
        T.equal(gated.subtype, "sexual_advance",
            "rejected result preserves sexual subtype")
        T.equal(gated.replyContext.subtype, "sexual_advance",
            "rejected reply context preserves sexual subtype")
    end)

    T.test("pbrainz_tool_catalog", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "client" },
            { "PsychopatzCore", "common_client" },
            { "PsychopatzCore", "client" },
            { "PsychopatzCore", "common" },
        })

        PsychopatzCore = {
            Bridge = {
                GetToolCatalog = function()
                    return {
                        catalog_id = "catalog-1",
                        tools = {
                            { id = "pbrainz.llm:social_react" },
                            { id = "pbrainz.llm:ask_name" },
                            { id = "pbrainz.llm:order_follow" },
                            { id = "pbrainz.llm:order_camp" },
                        },
                    }
                end,
            },
            Conversation = {
                Message = {
                    GetSaveID = function() return "save-1" end,
                    GetGameDay = function() return 3 end,
                },
                Text = { Resolve = function() return "" end },
            },
        }
        PNC = {
            Network = { ClientState = { playerContext = { characterUUID = "player-1" } } },
            CompanionCommands = {
                List = function()
                    return {
                        { id = "follow", clientOnly = false },
                        {
                            id = "camp",
                            clientOnly = false,
                            llmDescription = "Use when the player says stay here for now.",
                        },
                    }
                end,
            },
        }
        getCurrentSaveName = function() return "Save One" end
        getTimeInMillis = function() return 1000 end

        T.load("ProjectHoomans", "client",
            "PNC/Integrations/PBrainZ/PNC_PBrainZ_Context.lua")

        local Context = PNC.PBrainZ.Context
        local view = {
            spec = {
                npcID = "npc-1",
                context = {
                    npcName = "Harley", playerName = "Alex", entry = { id = "npc-1" },
                },
            },
            session = { participants = {}, llmSessionID = "conversation-1" },
            historyPart = { messages = {} },
        }

        local context = Context.Build(view, "hello")
        T.load("ProjectHoomans", "shared", "PNC/Conversation/PNC_ConversationLLMTools.lua")
        local definition = PNC.ConversationLLMTools.BuildDefinition()
        local properties = definition["function"].parameters.properties
        T.equal(properties.subtype.enum[3], "sexual_advance",
            "sexual subtype is exposed in the social tool schema")
        T.equal(properties.explicit.type, "boolean",
            "explicit social metadata is exposed in the social tool schema")
        T.equal(context.available_tools, nil, "catalog mode avoids repeated full schemas")
        T.equal(context.tool_catalog_id, "catalog-1", "catalog ID missing")
        T.equal(#context.available_tool_ids, 4, "allowed tool IDs missing")
        T.equal(context.available_tool_ids[2], "pbrainz.llm:ask_name",
            "identity tool ID missing")
        T.equal(context.available_tool_ids[3], "pbrainz.llm:order_follow",
            "command tool ID missing")
        T.equal(context.available_tool_ids[4], "pbrainz.llm:order_camp",
            "camp command tool ID missing")
    end)

    T.test("semantic_action_plan_path_provider", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local now = 100
        local records = {}
        local bodies = {}
        local resetCalls = 0
        local moveCalls = 0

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
                Get = function(id) return records[tostring(id or "")] end,
                ForEach = function(callback)
                    for _, record in pairs(records) do callback(record) end
                end,
                GetLiveZombie = function(id) return bodies[tostring(id or "")] end,
                MarkDirty = function() end,
            },
            PathService = {
                AdvanceAbstract = function(record, x, y, z, stopDistance)
                    local dx = x - record.x
                    local dy = y - record.y
                    local distance = math.sqrt((dx * dx) + (dy * dy))
                    if distance <= (stopDistance or 0.7) then
                        record.x, record.y, record.z = x, y, z
                        return true
                    end
                    local step = math.min(5, distance)
                    record.x = record.x + (dx / distance) * step
                    record.y = record.y + (dy / distance) * step
                    record.z = z
                    return false
                end,
                GetMovementRecoveryState = function()
                    return { active = true, phase = "active" }
                end,
                Commands = {
                    Reset = function()
                        resetCalls = resetCalls + 1
                        return true
                    end,
                },
            },
            BehaviorCommon = {
                MoveRecord = function(record, body, x, y, z)
                    moveCalls = moveCalls + 1
                    record.runtime = record.runtime or {}
                    record.runtime.moveIntent = {
                        kind = "move", x = x, y = y, z = z,
                    }
                    body.targetX, body.targetY, body.targetZ = x, y, z
                    return true, "move_intent"
                end,
            },
            BehaviorMoveIntent = {},
            ConvoEngine = {},
        }

        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/PNC_SemanticActionPlan.lua"
        )
        local Service = T.load(
            "ProjectHoomans",
            "server",
            "PNC/ConvoEngine/PNC_SemanticActionPlanService.lua"
        )
        T.load(
            "ProjectHoomans",
            "server",
            "PNC/ConvoEngine/PNC_SemanticWorldTargetResolver.lua"
        )
        T.load(
            "ProjectHoomans",
            "server",
            "PNC/ConvoEngine/ActionPlanProviders/PNC_SemanticActionPlanPathProvider.lua"
        )

        Service.PUMP_INTERVAL_MS = 0
        Service.RECONCILE_INTERVAL_MS = 0

        local abstract = { id = "npc:abstract", alive = true, x = 0, y = 0, z = 0 }
        records[abstract.id] = abstract
        local accepted, plan = Service.Submit({
            planID = "plan:abstract_move",
            npcID = abstract.id,
            steps = {
                {
                    id = "step:move",
                    action = "MOVE_TO",
                    parameters = {
                        target = { kind = "world_point", id = "campfire:1",
                            x = 10, y = 0, z = 0 },
                    },
                },
            },
        })
        T.equal(accepted, true, "abstract move plan submits")
        now = 101
        Service.Pump(now)
        T.equal(plan.steps[1].state, "ASSIGNED",
            "the path provider resolves a bounded coordinate assignment")
        now = 102
        Service.Pump(now)
        T.equal(plan.steps[1].state, "TRAVEL",
            "abstract movement starts as a travel step")
        for _ = 1, 4 do
            now = now + 1
            Service.Pump(now)
        end
        T.equal(plan.state, "COMPLETED",
            "abstract movement advances the plan after arrival")
        T.equal(abstract.x, 10, "abstract movement reaches the target")

        local live = { id = "npc:live", alive = true, x = 0, y = 0, z = 0,
            runtime = {} }
        local body = {
            x = 0, y = 0, z = 0,
            getX = function(self) return self.x end,
            getY = function(self) return self.y end,
            getZ = function(self) return self.z end,
        }
        records[live.id] = live
        bodies[live.id] = body
        local liveAccepted, livePlan = Service.Submit({
            planID = "plan:live_move",
            npcID = live.id,
            steps = {
                {
                    id = "step:move",
                    action = "MOVE_TO",
                    parameters = { target = { x = 4, y = 5, z = 0 } },
                },
            },
        })
        T.equal(liveAccepted, true, "live move plan submits")
        now = now + 1
        Service.Pump(now)
        now = now + 1
        Service.Pump(now)
        T.equal(livePlan.steps[1].state, "TRAVEL",
            "live movement starts through the provider")
        T.equal(moveCalls, 1,
            "live movement delegates to the existing behavior/path seam")
        body.x, body.y, body.z = 4, 5, 0
        now = now + 1
        Service.Pump(now)
        now = now + 1
        Service.Pump(now)
        T.equal(livePlan.state, "COMPLETED",
            "live arrival completes the movement step")
        T.equal(resetCalls, 1, "arrival releases the path lane")

        local player = {
            x = 20, y = 5, z = 0,
            getX = function(self) return self.x end,
            getY = function(self) return self.y end,
            getZ = function(self) return self.z end,
        }
        local dynamicAccepted, dynamicPlan = Service.Submit({
            planID = "plan:dynamic_player",
            npcID = live.id,
            steps = {
                {
                    id = "step:follow_player",
                    action = "MOVE_TO",
                    parameters = {
                        target = {
                            kind = "player",
                            targetID = "player:1",
                            dynamic = true,
                        },
                    },
                },
            },
        }, { player = player })
        T.equal(dynamicAccepted, true, "dynamic target plan submits")
        T.equal(Service.GetRuntimeContext(dynamicPlan.planID).player, player,
            "live target context stays outside the persisted plan")
        now = now + 1
        Service.Pump(now)
        T.equal(dynamicPlan.steps[1].assignment.x, 20,
            "dynamic player target resolves from runtime context")
        now = now + 1
        Service.Pump(now)
        T.equal(body.targetX, 20,
            "dynamic target starts through the existing movement lane")
        player.x = 22
        now = now + 1
        Service.Pump(now)
        T.equal(body.targetX, 22,
            "movement target refreshes after the player moves")
        body.x, body.y, body.z = 22, 5, 0
        now = now + 1
        Service.Pump(now)
        now = now + 1
        Service.Pump(now)
        T.equal(dynamicPlan.state, "COMPLETED",
            "dynamic target movement completes after arrival")
        T.equal(Service.GetRuntimeContext(dynamicPlan.planID), nil,
            "terminal plans release live target context")
    end)

    T.test("semantic_action_plan_service", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local now = 100
        local dirty = 0
        local record = { id = "npc:alice", alive = true }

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
                ForEach = function(callback) callback(record) end,
                MarkDirty = function() dirty = dirty + 1 end,
            },
            ConvoEngine = {},
        }

        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/PNC_SemanticActionPlan.lua"
        )
        local Service = T.load(
            "ProjectHoomans",
            "server",
            "PNC/ConvoEngine/PNC_SemanticActionPlanService.lua"
        )
        local Plan = PNC.ConvoEngine.ActionPlan

        Service.PUMP_INTERVAL_MS = 0
        Service.RECONCILE_INTERVAL_MS = 0

        local resolveCalls = 0
        local startCalls = 0
        local tickCalls = 0
        local registered, provider = Service.RegisterProvider("guard", {
            Resolve = function(plan, step, owner)
                resolveCalls = resolveCalls + 1
                T.equal(owner, record, "provider receives authoritative record")
                return { kind = "world_point", x = 10, y = 20, z = 0 }
            end,
            Start = function(_, step)
                startCalls = startCalls + 1
                T.equal(step.assignment.kind, "world_point",
                    "provider receives the bounded assignment")
                return { state = "TRAVEL", leaseID = "plan-lease:1" }
            end,
            Tick = function(_, step)
                tickCalls = tickCalls + 1
                if step.state == "TRAVEL" then return { state = "ARRIVED" } end
                return { complete = true, result = { guarded = true } }
            end,
        })
        T.equal(registered, true, "provider registration succeeds")
        T.equal(provider.action, nil, "provider remains a plain authored table")

        local submitted, plan = Service.Submit({
            planID = "plan:guard",
            npcID = record.id,
            source = "semantic_dialogue",
            rawText = "wait at the campfire",
            confidence = 0.96,
            steps = {
                { id = "step:guard", action = "GUARD" },
            },
        })
        T.equal(submitted, true, "authority accepts a normalized action plan")
        T.equal(plan.state, "RUNNING", "submitted plan starts running")
        T.equal(plan.steps[1].state, "RESOLVING", "first step starts resolving")
        T.equal(record.semanticActionPlan, plan,
            "the authoritative record owns the active plan")
        local owner = Service.GetExecutionOwner(record)
        T.equal(owner.action, "GUARD", "the plan exposes its current owner")
        T.equal(Service.ShouldYieldBehavior(record), true,
            "normal behavior yields while a plan step is active")

        now = 101
        Service.Pump(now)
        T.equal(plan.steps[1].state, "ASSIGNED", "resolve advances exactly once")
        T.equal(resolveCalls, 1, "resolve callback runs once")

        now = 102
        Service.Pump(now)
        T.equal(plan.steps[1].state, "TRAVEL", "start hands movement to provider")
        T.equal(startCalls, 1, "start callback runs once")

        now = 103
        Service.Pump(now)
        T.equal(plan.steps[1].state, "ARRIVED", "provider arrival is semantic state")

        now = 104
        Service.Pump(now)
        T.equal(plan.state, "COMPLETED", "completed step completes the plan")
        T.equal(plan.currentStep, 2, "advance moves beyond the final step")
        T.equal(tickCalls, 2, "provider tick owns travel and arrival completion")
        T.equal(Service.Queries.ActiveCount(), 0,
            "terminal plans leave the bounded active index")
        T.equal(Service.GetExecutionOwner(record), nil,
            "terminal plans release behavior ownership")
        T.truthy(dirty > 0, "plan transitions mark the authoritative record dirty")

        local snapshot = Service.Get(record.id)
        T.truthy(snapshot, "query returns a plan snapshot")
        snapshot.state = "FAILED"
        T.equal(plan.state, "COMPLETED", "queries cannot mutate live plan state")

        local activeAccepted, activePlan = Service.Submit({
            planID = "plan:active",
            npcID = record.id,
            steps = { { action = "ACTIVE" } },
        })
        T.equal(activeAccepted, true, "a new active plan can start after completion")
        local rejected, activeReason, activeDetails = Service.Submit({
            planID = "plan:while-active",
            npcID = record.id,
            steps = { { action = "OTHER" } },
        })
        T.equal(rejected, false, "a genuinely active plan remains exclusive")
        T.equal(activeReason, "npc_action_plan_active",
            "active-plan rejection keeps its stable reason")
        T.equal(activeDetails.reason, "active",
            "active-plan rejection exposes admission diagnostics")
        T.equal(activeDetails.stepState, "RESOLVING",
            "admission diagnostics identify the current step state")
        Service.Cancel(record.id, "test_active_cleanup")

        Service.UnregisterProvider("GUARD")
        local blocked, blockedPlan = Service.Submit({
            planID = "plan:missing",
            npcID = record.id,
            steps = { { action = "CAMPFIRE" } },
        })
        T.equal(blocked, true, "a later plan can replace a terminal plan")
        now = 105
        Service.Pump(now)
        now = 106
        Service.Pump(now)
        T.equal(blockedPlan.steps[1].state, "BLOCKED",
            "missing providers fail closed as a retryable block")
        local blockedAdmission = Service.GetAdmissionState(record.id)
        T.equal(blockedAdmission.reason, "blocked",
            "blocked plans are visible as recoverable admission state")
        T.equal(blockedAdmission.active, false,
            "blocked plans are removed from the active execution index")
        T.equal(Service.Retry(record.id), true, "blocked plans can be retried")
        T.equal(blockedPlan.steps[1].state, "RESOLVING",
            "retry returns the step to resolution")

        now = 107
        Service.Pump(now)
        T.equal(blockedPlan.steps[1].state, "BLOCKED",
            "a failed retry remains explicitly blocked")
        local replacementAccepted, replacementPlan = Service.Submit({
            planID = "plan:replacement",
            npcID = record.id,
            steps = { { action = "RECOVER" } },
        })
        T.equal(replacementAccepted, true,
            "a new command can replace a blocked persisted plan")
        T.equal(blockedPlan.state, "CANCELLED",
            "superseded blocked plans are retired")
        T.equal(replacementPlan.state, "RUNNING",
            "the replacement plan owns the execution lease")
        T.equal(Service.GetAdmissionState(record.id).reason, "active",
            "replacement admission state is active")
        Service.Cancel(record.id, "test_replacement_cleanup")
    end)

    T.test("semantic_action_plan", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PsychopatzCore = {}
        PNC = {}

        T.load(
            "PsychopatzCore",
            "common",
            "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic.lua"
        )
        local Plan = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/PNC_SemanticActionPlan.lua"
        )

        local plan, reason = Plan.Normalize({
            planID = "conversation:1",
            npcID = "npc:alice",
            source = "semantic_dialogue",
            rawText = "Eat your food, refill your bottle and go to sleep.",
            confidence = 0.96,
            steps = {
                {
                    id = "eat",
                    action = "EAT",
                    parameters = {
                        selector = { concept = "FOOD", owner = "actor" },
                    },
                },
                {
                    id = "refill",
                    action = "REFILL",
                    parameters = {
                        selector = { concept = "WATER_CONTAINER", owner = "actor" },
                    },
                },
                {
                    id = "sleep",
                    action = "SLEEP",
                    parameters = { target = { concept = "SLEEP_SURFACE" } },
                },
            },
        })

        T.truthy(plan, "ordered plan normalizes")
        T.equal(reason, nil, "valid plan has no normalization reason")
        T.equal(plan.kind, "semantic_action_plan", "plan kind is stable")
        T.equal(#plan.steps, 3, "all steps are retained")
        T.equal(plan.steps[1].action, "EAT", "step action is canonical")
        T.equal(plan.steps[2].parameters.selector.concept, "WATER_CONTAINER",
            "step parameters remain structured")

        local valid, validationReason = Plan.Validate(plan)
        T.equal(valid, true, "normalized plan validates")
        T.equal(validationReason, plan, "validation returns the plan")

        local started, startReason = Plan.Start(plan, 10)
        T.equal(started, true, "plan starts")
        T.equal(startReason, plan, "start returns the plan")
        T.equal(plan.state, "RUNNING", "plan enters running state")
        T.equal(plan.steps[1].state, "RESOLVING", "first step resolves first")

        T.equal(Plan.SetStepState(plan, "EXECUTING", nil, 20), false,
            "resolution cannot skip assignment")

        T.equal(Plan.SetStepState(plan, "ASSIGNED", { leaseID = "lease:1" }, 21),
            true, "step becomes assigned")
        T.equal(Plan.SetStepState(plan, "TRAVEL", nil, 22), true,
            "assigned step enters travel")
        T.equal(Plan.SetStepState(plan, "ARRIVED", { reason = "path_arrived" }, 23),
            true, "arrival is an explicit state")
        T.equal(Plan.SetStepState(plan, "EXECUTING", nil, 24), true,
            "arrival transfers ownership to execution")
        T.equal(Plan.SetStepState(plan, "COMPLETED", { itemID = "item:food" }, 25),
            true, "step completes")

        local advanced, advanceReason = Plan.Advance(plan, { consumed = true }, 26)
        T.equal(advanced, true, "completed step advances once")
        T.equal(advanceReason, plan, "advance returns the plan")
        T.equal(plan.currentStep, 2, "current step moves to the next action")
        T.equal(plan.steps[2].state, "PENDING", "next action is pending")

        local advancedAgain = Plan.Advance(plan, nil, 27)
        T.equal(advancedAgain, false, "a step cannot advance before completion")

        local paused, pauseReason = Plan.Pause(plan, "combat", 28)
        T.equal(paused, true, "running plan pauses")
        T.equal(pauseReason, plan, "pause returns the plan")
        T.equal(plan.state, "PAUSED", "plan pause is durable")
        T.equal(plan.steps[2].state, "PAUSED", "active step pauses")

        local resumed = Plan.Resume(plan, 29)
        T.equal(resumed, true, "paused plan resumes")
        T.equal(plan.state, "RUNNING", "plan returns to running")
        T.equal(plan.steps[2].state, "PENDING", "pending step resumes for re-resolution")

        local cancelled = Plan.Cancel(plan, "new_command", 30)
        T.equal(cancelled, true, "plan cancellation is explicit")
        T.equal(plan.state, "CANCELLED", "cancelled plan is terminal")
        T.equal(Plan.SetStepState(plan, "RESOLVING"), false,
            "terminal plans cannot mutate steps")

        local tooMany = { planID = "conversation:many", npcID = "npc:alice", steps = {} }
        for index = 1, Plan.MAX_STEPS + 1 do
            tooMany.steps[index] = { id = "step:" .. tostring(index), action = "WAIT" }
        end
        local rejected, rejectedReason = Plan.Normalize(tooMany)
        T.falsy(rejected, "oversized plans are rejected")
        T.equal(rejectedReason, "plan_steps_exceeded",
            "oversized plan failure is diagnosable")

        local unsafe = Plan.Normalize({
            planID = "conversation:unsafe",
            npcID = "npc:alice",
            steps = {
                { id = "step:1", action = "SAY", parameters = { callback = function() end } },
            },
        })
        T.falsy(unsafe, "functions cannot enter a plan")
    end)

    T.test("semantic_actor_conversation_service", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local previousPNC = PNC
        PNC = {
            Registry = {},
            ConvoEngine = {},
        }

        local Adapter = T.load(
            "ProjectHoomans", "shared",
            "PNC/ConvoEngine/PNC_SemanticActorConversationService.lua"
        )

        local router = {
            state = { sequence = 0 },
            Process = function() return { accepted = true } end,
        }
        local view = {
            spec = {
                npcID = "mara",
                context = {
                    entry = {
                        record = {
                            identity = { seed = 42, displayName = "Mara" },
                            persona = { selectionSetVersion = 3 },
                            personality = { warmth = 0.8 },
                            relationships = { faction = "traders" },
                        },
                    },
                },
            },
            session = { conversationID = "conversation-1" },
        }

        T.truthy(Adapter.IsAvailable(), "Core actor service is available")
        local service, reason = Adapter.Attach(view, router, { context = {} })
        T.truthy(service, reason)
        T.equal(service.actor.actorId, "mara", "adapter preserves actor ID")
        T.equal(service.actor.identity.seed, 42, "adapter projects authored identity")
        T.equal(service.actor.persona.selectionSetVersion, 3,
            "adapter projects versioned persona metadata")
        T.equal(service.router, router, "adapter injects the production router")

        local same = Adapter.Attach(view, router, { context = {} })
        T.equal(same, service, "one service remains attached to the session")
        T.equal(view.session.semanticActorConversationService, service,
            "service is discoverable from the conversation session")

        PNC = previousPNC
    end)

    T.test("semantic_actor_neutral_affordance_frontier", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
        })

        PNC = {
            ConvoEngine = {
                UtterancePlan = {
                    New = function(spec)
                        return spec
                    end,
                    Realize = function(plan)
                        local name = plan.slots and plan.slots.name
                        return {
                            text = name and ("I'm " .. tostring(name) .. ".")
                                or tostring(plan.strategy or plan.dialogueAct or "response"),
                        }
                    end,
                },
            },
        }

        package.loaded["PNC/ConvoEngine/Interaction/Providers"] = {
            EvidenceQueryForStimulus = function() return nil end,
            QueryEvidence = function()
                return { rows = { { relation = "test", confidence = 1 } } }
            end,
        }
        package.loaded["PNC/ConvoEngine/PNC_SemanticPragmaticResolver"] = {
            ResolveEvidence = function()
                return { status = "resolved", confidence = 1 }
            end,
        }
        package.loaded["PNC/ConvoEngine/Interaction/Stimulus"] = {
            FromIR = function(ir)
                local output = {}
                for key, value in pairs(ir or {}) do output[key] = value end
                output.type = output.type or "DIALOGUE"
                return output
            end,
        }
        package.loaded["PNC/ConvoEngine/Interaction/Relations"] = {
            ContextualActs = function() return {} end,
            GetAct = function() return nil end,
        }

        local Provider = T.load(
            "ProjectHoomans", "shared",
            "PNC/ConvoEngine/Suggestions/GeneratedAffordanceProvider.lua"
        )

        local legacyRows = Provider.collect({
            playerName = "Patrick Patz",
            playerTraits = { Brave = true },
            dialogueIR = {
                intent = "QUESTION",
                speechAct = "QUESTION",
                subject = "IDENTITY",
            },
            semanticDialogueContext = {
                pendingFollowUp = {
                    status = "open",
                    kind = "QUESTION",
                    flowID = "identity",
                    topic = "identity",
                },
            },
        })
        T.equal(#legacyRows, 2, "legacy player identity frontier stays bounded")
        T.equal(legacyRows[1].providerID, "projecthoomans.generated_affordances",
            "historical provider id remains stable")
        T.equal(legacyRows[1].strategy, "DISCLOSE_NAME",
            "legacy identity disclosure remains first")
        T.equal(legacyRows[1].visibility, "player",
            "legacy candidate remains player-visible")
        T.equal(legacyRows[1].utterancePlan.speaker, "player",
            "legacy utterance plan remains player-authored")
        T.equal(legacyRows[1].frame.slots.identityClaim.name, "Patrick Patz",
            "legacy identity claim keeps player name")

        local npcRows = Provider.collectForResponder({
            affordanceRecipientRef = "npc-percy",
            dialogueIR = {
                intent = "QUESTION",
                speechAct = "QUESTION",
                subject = "IDENTITY",
            },
            semanticDialogueContext = {
                pendingFollowUp = {
                    status = "open",
                    kind = "QUESTION",
                    flowID = "identity",
                    topic = "identity",
                },
            },
        }, {
            actorID = "npc-aaron",
            turnSpeaker = "npc-aaron",
            name = "Aaron Hitchcock",
            traits = { Brave = true },
            visibility = "semantic",
        })
        T.equal(#npcRows, 2, "NPC uses the same bounded identity frontier")
        T.equal(npcRows[1].providerID, "projecthoomans.generated_affordances",
            "NPC reuses the existing provider authority")
        T.equal(npcRows[1].id, "generated.disclose_name",
            "NPC candidate id matches the player semantic vocabulary")
        T.equal(npcRows[1].strategy, "DISCLOSE_NAME",
            "NPC receives the same disclosure strategy")
        T.equal(npcRows[1].visibility, "semantic",
            "NPC candidate is semantic rather than UI visibility")
        T.equal(npcRows[1].utterancePlan.speaker, "npc-aaron",
            "NPC utterance plan is authored by the responder")
        T.equal(npcRows[1].frame.slots.identityClaim.name, "Aaron Hitchcock",
            "NPC identity disclosure uses responder identity")
        T.equal(npcRows[2].frame.target.ref, "npc-percy",
            "directed NPC response targets the explicit recipient")

        local hostileContext = {
            affordanceRecipientRef = "npc-percy",
            dialogueIR = {
                intent = "THREATEN",
                speechAct = "THREATEN",
                subject = "RECIPIENT",
                extensions = {
                    socialFeatures = { hostility = 0.9 },
                },
            },
        }

        local braveRows = Provider.collectForResponder(hostileContext, {
            actorID = "npc-aaron",
            turnSpeaker = "npc-aaron",
            name = "Aaron Hitchcock",
            traits = { Brave = true },
            visibility = "semantic",
        })
        local braveByStrategy = {}
        for _, row in ipairs(braveRows) do braveByStrategy[row.strategy] = row end
        T.equal(#braveRows, Provider.MAX_CANDIDATES,
            "NPC hostility frontier keeps the existing hard cap")
        T.truthy(braveByStrategy.CALL_BLUFF,
            "NPC Brave trait unlocks the shared challenge affordance")
        T.equal(braveByStrategy.CALL_BLUFF.contextReason, "responder_trait:Brave",
            "NPC trait provenance is actor-neutral")
        T.equal(braveByStrategy.CALL_BLUFF.frame.target.ref, "npc-percy",
            "NPC hostile response keeps explicit recipient")

        local kindRows = Provider.collectForResponder(hostileContext, {
            actorID = "npc-aaron",
            turnSpeaker = "npc-aaron",
            name = "Aaron Hitchcock",
            traits = { Kind = true },
            visibility = "semantic",
        })
        local kindByStrategy = {}
        for _, row in ipairs(kindRows) do kindByStrategy[row.strategy] = row end
        T.truthy(kindByStrategy.COMFORT,
            "NPC Kind trait unlocks the shared comfort affordance")
        T.equal(kindByStrategy.COMFORT.contextReason, "responder_trait:Kind",
            "NPC empathy provenance is actor-neutral")
    end)
end)

return T.finish("semantics_convo_engine.semantics_convo_engine_bravo")
