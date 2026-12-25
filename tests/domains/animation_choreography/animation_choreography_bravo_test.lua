-- Consolidated ProjectHoomans domain test suite: animation_choreography/animation_choreography_bravo (2 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("animation_choreography.animation_choreography_bravo", function()
    T.test("vanilla_emote_interactions", function()
        -- uses shared kernel T
        local SHARED = T.path("ProjectHoomans", "shared", "")
        local CLIENT = T.path("ProjectHoomans", "client", "")
        local SERVER = T.path("ProjectHoomans", "server", "")
        T.addPackagePaths()

        local records = {
            companion = {
                id = "npc-companion",
                recruited = true,
                alive = true,
                presenceState = "live",
                x = 4,
                y = 0,
                z = 0,
            },
            neutral = {
                id = "npc-neutral",
                recruited = false,
                alive = true,
                presenceState = "live",
                x = 7,
                y = 0,
                z = 0,
            },
        }
        local liveBodies = {}
        local appliedEffects = {}
        local relationships = {}
        local relationshipBroadcasts = {}

        local function relationshipFor(npcID)
            relationships[npcID] = relationships[npcID] or {
                approval = 35,
                respect = 10,
                familiarity = 0,
                memories = {},
                cooldowns = {},
                revision = 1,
            }
            return relationships[npcID]
        end

        PNC = {
            Const = {
                PRESENCE_LIVE = "live",
                COMPANION_COMMAND_RADIUS = 20,
                CMD_PLAYER_EMOTE_INTERACTION = "PlayerEmoteInteraction",
            },
            Core = {
                Now = function() return 1000 end,
                IsAuthority = function() return true end,
            },
            Network = {
                ClientState = { snapshots = {} },
                SendPlayerEmoteInteractionResult = function() return true end,
                SendConversationRelationship = function(_, summary, reason)
                    relationshipBroadcasts[#relationshipBroadcasts + 1] = {
                        summary = summary,
                        reason = reason,
                    }
                    return true
                end,
            },
            CompanionCommands = {
                IsCompanion = function(source) return source.recruited == true end,
            },
            Registry = {
                ForEach = function(callback)
                    for id, record in pairs(records) do callback(record, id) end
                end,
                ForEachLive = function(callback)
                    for id, body in pairs(liveBodies) do
                        callback(records[id], body, id)
                    end
                end,
            },
            PlayerCharacters = {
                GetEntityKey = function() return "player:slot:character-1" end,
            },
            EntityRef = {
                ForNPC = function(id) return "npc:" .. tostring(id) end,
            },
            ServerCommandRouter = {
                Register = function(command, handler)
                    PNC.ServerCommandRouter.handler = handler
                    PNC.ServerCommandRouter.command = command
                    return true
                end,
            },
            Relationships = {
                Get = function(npcID)
                    return relationshipFor(npcID)
                end,
                ApplyConversationEffect = function(npcID, _, effect, context)
                    local current = relationshipFor(npcID)
                    local after = {
                        approval = current.approval + (tonumber(effect.approval) or 0),
                        respect = current.respect + (tonumber(effect.respect) or 0),
                        familiarity = current.familiarity
                            + (tonumber(effect.familiarity) or 0),
                        memories = current.memories,
                        cooldowns = current.cooldowns,
                        revision = current.revision + 1,
                    }
                    after.memories[#after.memories + 1] = {
                        type = effect.memoryType,
                        createdAt = 42,
                    }
                    current.approval = after.approval
                    current.respect = after.respect
                    current.familiarity = after.familiarity
                    current.memories = after.memories
                    current.revision = after.revision
                    appliedEffects[#appliedEffects + 1] = {
                        effect = effect,
                        context = context,
                    }
                    return true, "applied", {
                        relationship = after,
                        memoryID = context.eventID,
                        eventID = context.eventID,
                        memoryType = effect.memoryType,
                        interactionType = effect.interactionType,
                    }
                end,
            },
        }

        getGameTime = function()
            return { getWorldAgeHours = function() return 42 end }
        end

        T.load(SHARED .. "PNC/ConvoEngine/Dialogue/ResponseCatalog.lua")
        require("tests.dialogue_test_loader").loadAll()
        T.load(SHARED .. "PNC/ConvoEngine/Dialogue/RealizationAuthority.lua")
        T.load(SHARED .. "PNC/ConvoEngine/CompanionSpeech.lua")
        T.load(SHARED .. "PNC/Core/Commands/PNC_VanillaEmoteInteractions.lua")
        T.load(SHARED .. "PNC/Core/Relationships/PNC_SocialEventDefinitions.lua")
        T.load(SHARED .. "PNC/Core/Conduct/PNC_ConductDefinitions.lua")

        local Lifecycle = T.load(
            SHARED .. "PNC/ConvoEngine/Interaction/Lifecycle.lua"
        )
        local lifecycleStore = Lifecycle.New({ worldHour = 0 })
        PNC.ConvoEngine = PNC.ConvoEngine or {}
        PNC.ConvoEngine = PNC.ConvoEngine or {}
        PNC.ConvoEngine.InteractionLifecycle = Lifecycle
        PNC.Conversation = {
            InteractionLifecyclePersistence = {
                Apply = function(envelope, options)
                    return Lifecycle.Apply(lifecycleStore, envelope, options)
                end,
                Project = function(playerUUID, npcID)
                    return Lifecycle.Project(lifecycleStore, playerUUID, npcID)
                end,
                RecordNPCSpeech = function(spec)
                    return Lifecycle.RecordNPCSpeech(lifecycleStore, spec)
                end,
            },
        }

        local Interactions = PNC.VanillaEmoteInteractions
        local CompanionSpeech = PNC.ConvoEngine.CompanionSpeech
        require("tests.dialogue_test_loader").loadAll()
        local all = Interactions.List()
        T.equal(#all, 9, "first vanilla emote slice has nine interactions")
        for _, id in ipairs(all) do
            local definition = Interactions.Get(id)
            T.truthy(definition.eventType, id .. " event type")
            T.truthy(CompanionSpeech.ResolvePlayerEmote(id, {
                npcID = "player:one",
                renderTokens = { names = "Mara", name = "Mara", count = 1 },
            }), id .. " player semantic realization")
            T.truthy(CompanionSpeech.ResolveNPCEmote(id, {
                npcID = "npc-one",
                renderTokens = { names = "Mara", name = "Mara", count = 1 },
            }), id .. " NPC semantic realization")
        end
        T.contains(
            CompanionSpeech.ResolvePlayerEmote("wavehi", {
                npcID = "player:one",
                renderTokens = { names = "Mara and Ellis" },
            }).fallback,
            "Mara and Ellis",
            "player flavor includes dynamic target names"
        )
        T.equal(
            PNC.SocialEventDefinitions.player_emote_insult.cooldownHours,
            nil,
            "negative insult emote has no cooldown"
        )
        T.equal(
            PNC.SocialEventDefinitions.player_emote_thumbsdown.cooldownHours,
            nil,
            "negative thumbs-down emote has no cooldown"
        )
        T.equal(
            CompanionSpeech.ResolveNPCEmote("wavehi", {
                npcID = "npc-one", relationshipTier = "warm",
                greetingState = "first",
            }).responsePlanID,
            "semantic.emote.reply",
            "daily greeting reply uses the semantic emote response pool"
        )
        T.equal(
            Interactions.ResolveNPCType({ tacticalClass = "hostile" }),
            "hostile",
            "hostile NPC type is resolved from tactical class"
        )
        T.equal(
            Interactions.ResolveNPCType({
                tacticalClass = "neutral",
                generation = { relationshipKind = "lover" },
            }),
            "lover",
            "lover NPC type is resolved from the established relationship kind"
        )
        T.equal(
            Interactions.ResolveNPCType({
                tacticalClass = "neutral",
                generation = { relationshipKind = "mother" },
            }),
            "family",
            "family NPC type is resolved from the established relationship kind"
        )
        T.equal(
            Interactions.ResolveNPCType({ tacticalClass = "colonist" }),
            "colonist",
            "colonist NPC type is resolved from tactical class"
        )
        T.equal(
            Interactions.ResolveNPCType({ tacticalClass = "neutral" }),
            "neutral",
            "neutral NPC type remains the default"
        )

        T.load(CLIENT .. "PNC/Commands/PNC_CompanionTargetResolver.lua")
        local player = {
            getX = function() return 0 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
            isDead = function() return false end,
        }
        local social = PNC.CompanionTargetResolver.ResolveRecipients(
            player,
            "nearby",
            12,
            PNC.CompanionTargetResolver.SCOPE_SOCIAL
        )
        T.equal(#social.targets, 2, "social scope includes companions and other NPCs")
        local colonists = PNC.CompanionTargetResolver.ResolveRecipients(
            player,
            "nearby",
            12,
            PNC.CompanionTargetResolver.SCOPE_COLONISTS
        )
        T.equal(#colonists.targets, 1, "colonist scope remains companion-only")

        records["npc-neutral"] = records.neutral
        liveBodies["npc-neutral"] = {
            isDead = function() return false end,
            getX = function() return 5 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
        }
        local serverPlayer = {
            getX = function() return 0 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
            isDead = function() return false end,
        }
        T.load(SERVER .. "PNC/Networking/Handlers/PNC_ServerPlayerEmoteInteractionCommandHandler.lua")
        local result = PNC.PlayerEmoteInteractionAuthority.Handle(serverPlayer, {
            requestID = "request-1",
            emote = "insult",
            targets = { "forged-client-target" },
        })
        T.truthy(result.accepted, "authority accepts a live NPC interaction")
        T.equal(#appliedEffects, 1,
            "authority applies one relationship effect through the shared API")
        T.equal(appliedEffects[1].context.eventID,
            "conversation:vanilla_emote:player:slot:character-1:request-1:npc-neutral",
            "authority supplies an idempotent conversation event ID")
        T.equal(result.targets[1].npcType, "neutral",
            "authority resolves the NPC type from the authoritative record")
        T.truthy(
            result.targets[1].realizationID == "em_er_in"
                or result.targets[1].realizationID == "semantic.emote.reply.insult",
            "authority selects an NPC semantic reply"
        )
        T.equal(result.targets[1].replyFlavorID, nil,
            "authority does not emit the retired wording-registry alias")
        T.equal(result.targets[1].interaction.source, "emote",
            "authority preserves the canonical player emote meaning")
        T.equal(result.targets[1].replyInteraction.source, "npc_speech",
            "authority gives the NPC reply its own semantic provenance")
        T.truthy(
            Lifecycle.Project(
                lifecycleStore,
                "player:slot:character-1",
                "npc-neutral"
            ).thread.activeBeat,
            "accepted emote creates a bounded NPC response beat"
        )
        T.equal(#relationshipBroadcasts, 1,
            "authority broadcasts the live relationship presentation")

        local greeting = PNC.PlayerEmoteInteractionAuthority.Handle(serverPlayer, {
            requestID = "request-greeting-1",
            emote = "wavehi",
        })
        T.truthy(greeting.accepted, "first daily greeting is accepted")
        T.truthy(greeting.targets[1].applied,
            "first daily greeting applies its relationship effect")
        local repeatedGreeting = PNC.PlayerEmoteInteractionAuthority.Handle(
            serverPlayer,
            { requestID = "request-greeting-2", emote = "wavehi" }
        )
        T.truthy(repeatedGreeting.accepted,
            "same-day greeting still receives an NPC reply")
        T.equal(repeatedGreeting.targets[1].applied, false,
            "same-day greeting does not apply a second relationship effect")
        T.equal(repeatedGreeting.targets[1].greetingState, "returning",
            "same-day greeting is marked as already greeted")
        T.equal(repeatedGreeting.targets[1].replyInteraction.source, "npc_speech",
            "cooldown reply retains presentation-only NPC provenance")
        T.equal(#appliedEffects, 2,
            "same-day greeting does not duplicate the relationship mutation")
    end)

    T.test("vanilla_emote_presentation", function()
        -- uses shared kernel T
        local SHARED = T.path("ProjectHoomans", "shared", "")
        local CLIENT = T.path("ProjectHoomans", "client", "")
        T.addPackagePaths()

        local spoken = {}
        local diaryEntries = {}
        local received = {}
        local state = {
            snapshots = {
                ["npc-one"] = { id = "npc-one", name = "Mara" },
            },
            relationshipDebug = {
                observer = { npcID = "npc-one" },
                target = { kind = "player" },
                relationship = { approval = 20, respect = 20 },
            },
        }

        local player = {
            getUsername = function() return "player-one" end,
        }

        local body = {
            isDead = function() return false end,
            Say = function(_, value) spoken[#spoken + 1] = value end,
        }

        PNC = {
            Core = { Now = function() return 1234 end },
            Network = { ClientState = state },
            NPCIdentityPresentation = {
                GetName = function(value) return value.name or value.id end,
            },
            Conversation = {
                Diary = {
                    Append = function(npcID, entry)
                        diaryEntries[#diaryEntries + 1] = {
                            npcID = npcID,
                            entry = entry,
                        }
                        return true
                    end,
                },
                Relationship = {
                    ReceiveAfter = function(npcID, after, delta, metadata)
                        received[#received + 1] = {
                            npcID = npcID,
                            after = after,
                            delta = delta,
                            metadata = metadata,
                        }
                        return true
                    end,
                },
            },
            Registry = {
                Get = function(id) return state.snapshots[id] end,
                GetLiveZombie = function(id)
                    return id == "npc-one" and body or nil
                end,
            },
        }
        PNC.ConvoEngine = PNC.ConvoEngine or {}

        package.preload["PNC/Knowledge/PNC_NPCIdentityPresentation"] =
            function() return PNC.NPCIdentityPresentation end
        getSpecificPlayer = function() return player end

        T.load(SHARED .. "PNC/ConvoEngine/Dialogue/ResponseCatalog.lua")
        require("tests.dialogue_test_loader").loadAll()
        T.load(SHARED .. "PNC/ConvoEngine/Dialogue/RealizationAuthority.lua")
        T.load(SHARED .. "PNC/ConvoEngine/CompanionSpeech.lua")
        T.load(CLIENT .. "PNC/Commands/PNC_CompanionCommandPresentation.lua")

        local playerEmoteRealization =
            PNC.CompanionCommandPresentation.ResolvePlayerEmoteRealization(
                "wavehi",
                { requestID = "player-realization-one", playerActor = player }
            )
        T.equal(playerEmoteRealization.responsePlanID, "semantic.emote.player",
            "player emote presentation selects a semantic response plan")
        T.truthy(
            playerEmoteRealization.realizationID == "ph_em_hi"
                or playerEmoteRealization.realizationID == "ph_em_hi_u"
                or playerEmoteRealization.realizationID == "semantic.emote.player.wavehi",
            "player emote presentation selects a gesture realization"
        )
        T.equal(playerEmoteRealization.compatibilityFlavorID, nil,
            "player emote no longer carries a wording-registry alias")

        local unknownTarget = {
            id = "npc-unknown",
            name = "Unknown survivor",
            relationshipKind = "neutral",
        }
        local knownTarget = { id = "npc-one", name = "Mara" }
        state.semanticAddressHistory = nil
        local unknownAddressContext =
            PNC.CompanionCommandPresentation.BuildSpeechContext(
                player,
                { targets = { unknownTarget, knownTarget } }
            )
        T.equal(unknownAddressContext.names, "stranger and Mara",
            "player emote replaces the internal unknown identity placeholder")
        T.equal(string.find(
            unknownAddressContext.names,
            "Unknown survivor",
            1,
            true
        ), nil, "player emote target addresses do not leak the placeholder")
        local unknownAddressLine = PNC.ConvoEngine.CompanionSpeech.ResolvePlayerEmote(
            "wavehi",
            {
                npcID = "player:one",
                requestID = "unknown-address",
                renderTokens = unknownAddressContext,
            }
        ).fallback
        T.truthy(string.find(unknownAddressLine, "stranger and Mara", 1, true),
            "rendered emote speech uses semantic target addresses")
        T.truthy(state.semanticAddressHistory
            and state.semanticAddressHistory["npc-unknown"],
            "unknown target address history is bounded per NPC")
        T.equal(state.semanticAddressHistory["npc-unknown"][1], "stranger",
            "first unknown target address is recorded")
        local nextUnknownAddress =
            PNC.CompanionCommandPresentation.BuildSpeechContext(
                player,
                { targets = { unknownTarget } }
            )
        T.equal(nextUnknownAddress.names, "mate",
            "unknown target address advances within the bounded semantic family")

        local result = PNC.CompanionCommandPresentation
            .HandlePlayerEmoteInteractionResult({
                requestID = "request-one",
                eventID = "event-one",
                emote = "insult",
                targets = {
                    {
                        npcID = "npc-one",
                        accepted = true,
                        eventID = "event-one",
                        realizationID = "semantic.emote.reply.insult",
                        relationshipBefore = { approval = 20, respect = 20 },
                        relationshipAfter = {
                            approval = 16,
                            respect = 17,
                            familiarity = 4,
                        },
                        relationshipDelta = {
                            approval = -4,
                            respect = -3,
                            familiarity = 0,
                        },
                        memoryID = "memory-one",
                        memoryType = "player_insulted",
                        interactionType = "player_emote_insult",
                    },
                },
            })

        T.equal(result, true, "emote result was presented")
        T.equal(#received, 1, "authoritative relationship result was received")
        T.equal(received[1].after.approval, 16,
            "relationship presentation uses the authoritative after state")
        T.equal(state.lastConversationDelta.npcID, "npc-one",
            "legacy conversation delta points to the affected NPC")
        T.equal(state.lastConversationDeltas["npc-one"].after.respect, 17,
            "per-NPC conversation delta stores the affected NPC")
        T.equal(state.relationshipDebug.relationship.approval, 16,
            "open relationship inspector receives the authoritative state")
        T.equal(#diaryEntries, 1, "emote result is written to the interaction diary")
        T.equal(diaryEntries[1].entry.kind, "player_emote",
            "diary identifies the vanilla emote interaction")
        T.truthy(diaryEntries[1].entry.playerText,
            "diary contains dynamic player flavor text")
        T.truthy(diaryEntries[1].entry.npcText,
            "diary contains dynamic NPC reply text")
        T.truthy(#spoken > 0, "NPC reply flavor is spoken when the body is live")

        local dogGreetingResult =
            PNC.CompanionCommandPresentation.HandleSocialGreeting({
                eventID = "dog-event-one",
                npcID = "npc-one",
                poolID = "semantic.compat.companion_dogs.greeting",
                eventType = "companion_dog_greeting",
                interactionType = "companion_dog_greeting",
                resolvedText = "Who's a good boy?",
                responsePlanID = "semantic.compat.companion_dogs.greeting",
                realizationFamily = "semantic.compat.companion_dogs.greeting",
                realizationID = "semantic.compat.companion_dogs.greeting.male",
                semanticOwned = true,
            })
        T.equal(dogGreetingResult, true,
            "Companion Dogs greeting reaches the canonical presenter")

        PNC.RelationshipPresentation = {
            Summarize = function(relationship) return relationship end,
            BuildEvaluation = function(summary) return summary end,
        }
        T.load(CLIENT .. "PNC/UI/Relationships/PNC_RelationshipDebugModel.lua")
        local evaluation = PNC.RelationshipDebugModel.BuildGraph({
            observer = { npcID = "npc-two" },
            relationship = { approval = 40, respect = 40 },
        }, "inspect", {
            conversationDeltas = {
                ["npc-two"] = {
                    after = { approval = -12, respect = -8 },
                },
            },
        })
        T.equal(evaluation.approval, -12,
            "relationship inspector selects the affected NPC delta")
        T.equal(evaluation.respect, -8,
            "relationship inspector selects the affected NPC respect")
    end)
end)

return T.finish("animation_choreography.animation_choreography_bravo")
