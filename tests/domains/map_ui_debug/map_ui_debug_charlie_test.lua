-- Consolidated ProjectHoomans domain test suite: map_ui_debug/map_ui_debug_charlie (12 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("map_ui_debug.map_ui_debug_charlie", function()
    T.test("radio_discovery_conflict", function()
        -- uses shared kernel T
        local ROOT = T.path("ProjectHoomans", "root", "")
        local CORE_ROOT = T.path("PsychopatzCore", "root", "")
        T.addPackagePaths()

        local characterUUID = "character:radio-conflict"
        local player = {
            getX = function() return 100 end,
            getY = function() return 100 end,
        }

        PNC = {
            Core = { Now = function() return 0 end },
            PlayerCharacters = {
                GetCharacterUUID = function() return characterUUID end,
            },
        }

        T.load(CORE_ROOT .. "shared/PsychopatzCore/00_PsychopatzCore_Init.lua")
        T.load(ROOT .. "shared/PNC/Core/Discovery/PNC_WorldDiscoveryTypes.lua")
        T.load("ProjectHoomans", "common_shared", "PNC/Core/Discovery/PNC_RadioDiscoveryChannel.lua")

        local factions = {
            faction_looter = {
                id = "faction_looter", name = "Red Hand",
                archetypeID = "looter",
            },
            faction_neutral = {
                id = "faction_neutral", name = "Wayfarers",
                archetypeID = "wanderer",
            },
            faction_player = {
                id = "faction_player", name = "Camp Survivors",
                archetypeID = "settler",
            },
        }
        local records = {
            npc_looter = {
                id = "npc_looter", name = "Bob Jones", alive = true,
                tacticalClass = "neutral",
                identity = { displayName = "Bob Jones", survivor = {
                    forename = "Bob", surname = "Jones",
                } },
                affiliation = { factionID = "faction_looter" },
            },
            npc_neutral = {
                id = "npc_neutral", name = "Janet Smith", alive = true,
                tacticalClass = "neutral",
                identity = { displayName = "Janet Smith", survivor = {
                    forename = "Janet", surname = "Smith",
                } },
                affiliation = { factionID = "faction_neutral" },
            },
            npc_colonist = {
                id = "npc_colonist", name = "Casey Doe", alive = true,
                recruited = true, tacticalClass = "colonist",
                identity = { displayName = "Casey Doe", survivor = {
                    forename = "Casey", surname = "Doe",
                } },
                affiliation = { factionID = "faction_player" },
            },
        }
        local groups = {
            group_looter = {
                id = "group_looter", factionId = "faction_looter",
                groupType = "LOOTER", memberIds = { "npc_looter" },
                location = { x = 110, y = 110, z = 0 },
            },
            group_neutral = {
                id = "group_neutral", factionId = "faction_neutral",
                groupType = "WANDERER", memberIds = { "npc_neutral" },
                location = { x = 120, y = 120, z = 0 },
            },
            group_player = {
                id = "group_player", factionId = "faction_player",
                groupType = "SETTLEMENT_PARTY", memberIds = { "npc_colonist" },
                location = { x = 130, y = 130, z = 0 },
            },
        }

        PNC.Factions = {
            Get = function(id) return factions[id] end,
            GetPlayerFaction = function() return factions.faction_player end,
        }
        PNC.Registry = {
            Get = function(id) return records[id] end,
        }
        PNC.AbstractGroups = {
            List = function()
                return { groups.group_looter, groups.group_neutral,
                    groups.group_player }
            end,
            Get = function(id) return groups[id] end,
        }
        PNC.PlayerContext = {
            Resolve = function()
                return { characterUUID = characterUUID, playerNameKnowledge = {} }
            end,
        }
        PNC.Identity = {
            GetCharacterSummary = function(record)
                return {
                    displayName = record.identity.displayName,
                    survivor = record.identity.survivor,
                }
            end,
        }

        T.load(ROOT .. "server/PNC/WorldDiscovery/PNC_WorldDiscovery.lua")
        local Discovery = PNC.WorldDiscovery
        local Types = PNC.WorldDiscoveryTypes
        local Internal = Discovery.RadioBroadcastsInternal

        Discovery.RadioRandomIndex = function() return 1 end
        Discovery.RadioConflictRoll = function() return 0 end
        Discovery.RadioArgumentRoll = function() return 99 end
        Discovery.RadioIdentityRevealRoll = function() return 99 end

        local function entityOf(entityID)
            for _, entity in ipairs(Discovery.ListWorldEntities()) do
                if entity.entityID == entityID then return entity end
            end
            return nil
        end

        local looterEntity = T.truthy(entityOf("group_looter"),
            "looter entity is available to radio discovery")
        local conflictContext = Discovery.BuildRadioTemplateContext(
            player, looterEntity, Types.PHASE_RUMORED)
        T.equal(Discovery.RADIO_CONFLICT_CHANCE, 15,
            "cross-faction conflict remains an occasional flavor variant")
        T.equal(conflictContext.conflictVariant, true,
            "deterministic conflict roll enables cross-faction flavor")
        T.equal(conflictContext.conflictScenario, "looter_neutral",
            "looter versus neutral is preferred when both are available")
        T.equal(conflictContext.conflictPrimaryFactionID, "faction_looter",
            "the scanned faction remains the conflict primary")
        T.equal(conflictContext.conflictSecondaryFactionID, "faction_neutral",
            "the conflict secondary belongs to a different faction")
        T.equal(conflictContext.speakerNPCID, "npc_looter",
            "the primary conflict voice comes from the scanned entity")
        T.equal(conflictContext.secondarySpeakerNPCID, "npc_neutral",
            "the secondary conflict voice comes from the other faction")
        T.equal(conflictContext.conflictPrimaryName, "Bob",
            "the primary target name is available only to conflict flavor")
        T.equal(conflictContext.conflictSecondaryName, "Janet",
            "the secondary target name is available only to conflict flavor")
        T.equal(conflictContext.identityIntroduced, false,
            "conflict names do not depend on the identity introduction roll")
        T.equal(conflictContext.npcFullName, "unknown caller",
            "conflict names do not leak through normal identity fields")
        T.equal(conflictContext.argumentVariant, false,
            "cross-faction conflict takes precedence over same-faction argument")

        conflictContext.random = function() return 1 end
        local conflictFlavor = PsychopatzCore.CustomRadio.SelectMessage(
            PNC.RadioDiscoveryChannel.ID, "discovery", conflictContext)
        T.equal(conflictFlavor.packID, "projecthoomans.conflict",
            "cross-faction flavor uses the dedicated conflict message pack")
        T.equal(conflictFlavor.lines[2].speakerRole, "primary",
            "conflict starts with the scanned faction speaker")
        T.equal(conflictFlavor.lines[3].speakerRole, "secondary",
            "conflict replies with the other faction speaker")
        T.equal(conflictFlavor.lines[2].text,
            "Janet, you're an idiot.",
            "conflict flavor names the other faction's target")
        T.equal(conflictFlavor.lines[3].text,
            "No, Bob, you're the one who's an idiot here.",
            "conflict flavor lets the second speaker name its target")

        local disclosures = {}
        PNC.NPCKnowledge = {
            GetDescriptor = function() return nil end,
            DiscoverTopicForPlayer = function(_, npcID, topicID, _, sourceType)
                disclosures[#disclosures + 1] = {
                    npcID = npcID, topicID = topicID, sourceType = sourceType,
                }
                return { revealed = { "faction.identity" } }
            end,
        }
        PNC.Network = nil
        Discovery.MarkFactionRevealed = function()
            return nil, "unchanged"
        end
        Discovery.RadioIdentityRevealRoll = function() return 0 end
        local introducedContext = Discovery.BuildRadioTemplateContext(
            player, looterEntity, Types.PHASE_RUMORED)
        Internal.PersistIntroduction(player, introducedContext)
        T.equal(#disclosures, 1,
            "conflict introduction persists one faction knowledge record")
        T.equal(disclosures[1].npcID, "npc_looter",
            "radio faction knowledge remains scoped to the scanned speaker")
        T.equal(disclosures[1].topicID, "faction",
            "conflict names never persist as the identity name topic")

        PNC.AbstractGroups.List = function()
            return { groups.group_player, groups.group_looter }
        end
        local playerEntity = T.truthy(entityOf("group_player"),
            "player faction entity is available for the colonist conflict case")
        local colonistContext = Discovery.BuildRadioTemplateContext(
            player, playerEntity, Types.PHASE_RUMORED)
        T.equal(colonistContext.conflictScenario, "looter_colonist",
            "looter versus player colonist is supported as a secondary scenario")
        T.equal(colonistContext.conflictPrimaryFactionID, "faction_player",
            "player colonist remains the scanned primary when selected")
        T.equal(colonistContext.conflictSecondaryFactionID, "faction_looter",
            "looter colonist conflict keeps factions distinct")
        T.equal(colonistContext.conflictPrimaryName, "Casey",
            "player colonist supplies a presentation-only target name")
        T.equal(colonistContext.conflictSecondaryName, "Bob",
            "looter supplies a presentation-only target name")
    end)

    T.test("radio_discovery_presentation", function()
        -- uses shared kernel T
        local ROOT = T.path("ProjectHoomans", "root", "")

        package.preload["PsychopatzCore/UI/Radio/PsychopatzRadioSignalHost"] =
            function() return {} end
        package.preload["PsychopatzCore/Radio/PsychopatzCustomRadioClient"] =
            function() return {} end

        local listener
        local halos = {}
        local published = {}
        local requests = {}
        local clock = 0
        local player = {}
        PsychopatzCore = {
            Conversation = {
                Message = {
                    New = function(spec) return spec end,
                    Publish = function(message) published[#published + 1] = message end,
                },
            },
            CustomRadio = {
                RegisterListener = function(_, _, callback) listener = callback end,
            },
            RadioActions = { PLACEMENT_SIGNAL = "signal", Register = function() end },
        }
        PNC = {
            VoiceGateway = {
                GetNPCBinding = function(npcID)
                    if npcID == "npc_one" then
                        return { npc_uuid = npcID, slot = "VoiceFemale:1", pitch = -2 }
                    end
                    return { npc_uuid = npcID, slot = "VoiceMale:1", pitch = 3 }
                end,
            },
            Core = { Now = function() return 0 end },
            RadioDiscoveryChannel = {
                ID = "projecthoomans.frequency_scan", FREQUENCY = 69000,
            },
            Client = {
                RequestWorldDiscovery = function(action)
                    requests[#requests + 1] = action
                end,
            },
            ContactsUI = { Open = function() end },
            ColonyManagementUI = { Open = function() end },
        }
        getText = function(key)
            local values = {
                UI_PNC_DiscoveryFoundSettlement = "Found an enclave",
                UI_PNC_DiscoveryFactionLearned = "Radio faction identified",
            }
            return values[key] or key
        end
        getSpecificPlayer = function() return player end
        getTimeInMillis = function() return clock end
        HaloTextHelper = {
            getColorGreen = function() return "green" end,
            addTextWithArrow = function(target, value, positive, color)
                halos[#halos + 1] = {
                    target = target, value = value,
                    positive = positive, color = color,
                }
            end,
        }

        T.load(ROOT .. "client/PNC/Integrations/PNC_PsychopatzCoreRadio.lua")
        T.equal(type(listener), "function", "scan listener registers")
        listener({ player = player, playerNum = 0, now = 0 })
        listener({ player = player, playerNum = 0, now = 40000 })
        listener({ player = player, playerNum = 0, now = 80000 })
        T.equal(#requests, 3,
            "radio polling does not request ambient chatter before its interval")
        listener({ player = player, playerNum = 0, now = 120000 })
        T.equal(requests[4], "radio_scan",
            "the normal discovery probe remains separate from ambience")
        T.equal(requests[5], "radio_ambient",
            "ambient chatter is requested only after its independent interval")
        T.equal(PNC.RadioDiscoveryPresentation.ShowResult({ result = {
            ok = true, notificationID = "settlement:1:1",
            kind = "settlement", phase = 1, factionRevealed = true,
        } }), true, "successful discovery displays feedback")
        T.equal(halos[1].value, "Found an enclave",
            "discovery uses a native-style positive arrow notification")
        T.equal(halos[2].value, "Radio faction identified",
            "faction disclosure displays separate feedback")
        T.equal(#published, 0, "radio speech waits for a successful broadcast payload")
        T.equal(PNC.RadioDiscoveryPresentation.ShowResult({ result = {
            ok = true, notificationID = "settlement:2:1",
            kind = "settlement", phase = 1,
            radioBroadcast = {
                speech = { effect_profile = "radio", intensity = 0.85 },
                speakerNPCID = "npc_one",
                secondarySpeakerNPCID = "npc_two",
                lines = {
                    { text = "<wzzt>" },
                    {
                        text = "Mayday, mayday.",
                        speakerRole = "primary",
                        speakerNPCID = "npc_one",
                    },
                    {
                        text = "Tell them about the wounded.",
                        speakerRole = "secondary",
                        speakerNPCID = "npc_two",
                    },
                },
            },
        } }), true, "broadcast result displays feedback")
        T.equal(#published, 1,
            "successful scan starts one radio line without a TTS burst")
        T.equal(published[1].text, "Mayday, mayday.",
            "radio labels are not sent to TTS")
        T.equal(published[1].speakerID, "npc_one",
            "primary radio line retains its internal speaker identity")
        T.equal(published[1].speakerName, nil,
            "radio does not publish a player-facing speaker name")
        T.equal(published[1].voiceBinding.slot, "VoiceFemale:1",
            "primary radio line resolves the selected NPC voice")
        T.equal(published[1].presentationState.speech.effect_profile, "radio",
            "radio broadcast selects the radio DSP profile")
        T.equal(published[1].presentationState.speech.allow_overlap, false,
            "radio speech explicitly disallows overlapping utterances")
        T.equal(published[1].presentationState.speech.can_interrupt, false,
            "radio speech cannot interrupt an active utterance")
        clock = 2000
        PNC.RadioDiscoveryPresentation.Update()
        T.equal(#published, 2,
            "the next radio line is released after the configured spacing")
        T.equal(published[2].text, "Tell them about the wounded.",
            "serialized radio playback preserves line order")
        T.equal(published[2].speakerID, "npc_two",
            "secondary radio line retains its internal speaker identity")
        T.equal(published[2].voiceBinding.slot, "VoiceMale:1",
            "secondary radio line resolves a separate NPC voice")

        T.equal(PNC.RadioDiscoveryPresentation.ShowResult({ result = {
            ok = true, notificationID = "settlement:2:1",
            kind = "settlement", phase = 1,
        } }), false, "replayed snapshots do not duplicate feedback")
        T.equal(#halos, 3, "duplicate notification produces no extra halo")

        local ambientShown = PNC.RadioDiscoveryPresentation.ShowResult({ result = {
            ok = true, eventType = "ambient", notificationID = "ambient:2:20",
            radioBroadcast = {
                eventType = "ambient",
                speech = { effect_profile = "radio", intensity = 0.7 },
                speakerNPCID = "radio:ambient:2:primary",
                secondarySpeakerNPCID = "radio:ambient:2:secondary",
                lines = {
                    {
                        text = "Static on the line.",
                        speakerRole = "primary",
                        speakerNPCID = "radio:ambient:2:primary",
                    },
                    {
                        text = "Say again?",
                        speakerRole = "secondary",
                        speakerNPCID = "radio:ambient:2:secondary",
                    },
                },
            },
        } })
        T.equal(ambientShown, true,
            "ambient broadcast is playable through the existing radio queue")
        T.equal(#halos, 3,
            "ambient chatter does not create a discovery notification")
        T.equal(#published, 3,
            "ambient chatter publishes its first line without a TTS burst")
        T.equal(published[3].presentationState.speech.effect_profile, "radio",
            "ambient chatter uses the radio DSP profile")
    end)

    T.test("radio_os_provider", function()
        -- uses shared kernel T
        -- Offline contract test for the Core Radio OS Hoomans adapter.

        local ROOT = T.path("ProjectHoomans", "client", "")
        package.path = ROOT .. "?.lua;" .. package.path

        local provider
        local calls = {}
        package.preload["PsychopatzCore/UI/Radio/OS/PsychopatzRadioOS"] = function()
            return {
                RegisterContactProvider = function(definition)
                    provider = definition
                    return true
                end,
                UnregisterContactProvider = function() return false end,
            }
        end

        PNC = {
            Network = {
                ClientState = {
                    worldDiscovery = {
                        revision = 7,
                        entities = {
                            { kind = "settlement", entityID = "s2",
                                name = "Bravo", phaseName = "LOCATED" },
                            { kind = "settlement", entityID = "s1",
                                name = "Alpha", phaseName = "RUMORED",
                                approximate = true },
                        },
                    },
                },
            },
            Client = {
                RequestWorldDiscovery = function(action, options)
                    calls[#calls + 1] = { action = action, options = options }
                    return true, { state = "known" }
                end,
            },
            Translation = {
                GetKey = function(_, fallback) return fallback end,
            },
            WorldDiscoveryPresentation = {
                SignalName = function(entity) return entity.name end,
                Phase = function(value) return value end,
            },
        }

        dofile(ROOT .. "PNC/Integrations/PNC_PsychopatzCoreRadioOS.lua")
        assert(provider and provider.id == "projecthoomans:contacts")
        local page = provider.list(provider, { offset = 0, limit = 99 })
        assert(#page.contacts == 2)
        assert(page.contacts[1].id == "settlement:s2")
        assert(page.contacts[1].actions[1].id == "projecthoomans:call_contact")
        assert(page.total == 2 and page.revision == 7)

        local accepted = provider.invoke(provider, "settlement:s1",
            "projecthoomans:call_contact")
        assert(accepted == true)
        assert(calls[1].action == "call_contact")
        assert(calls[1].options.kind == "settlement")
        assert(calls[1].options.entityID == "s1")

        print("pnc_radio_os_provider_smoke: ok")
    end)

    T.test("radio_relay_commands", function()
        -- uses shared kernel T
        -- Radio-relayed orders are the only path that lets a player command a colonist
        -- who is out of earshot or currently abstract, so both halves of the contract
        -- are pinned here: the shared verdict, and the equipment predicate it consults.

        local function newRadioGear()
            local Equipment = { Internal = {} }
            Equipment.CreateItem = function(fullType)
                if fullType == "Base.WalkieTalkie2" then
                    return { getAttachmentType = function() return "Walkie" end }
                end
                if fullType == "Base.Bandage" then
                    return { getAttachmentType = function() return "" end }
                end
                return nil, "invalid_full_type"
            end
            Equipment.EnsureRecordEquipment = function(record)
                record.equipment = record.equipment or {
                    attached = {}, worn = {},
                }
                return record.equipment
            end
            Equipment.ResolveAttachedLocation = function(_, _, occupied)
                if occupied and occupied["Walkie Belt Right"] then return nil end
                return "Walkie Belt Right"
            end
            Equipment.GetOrderedAttachedEntries = function(equipment)
                local entries = {}
                for location, fullType in pairs(equipment.attached or {}) do
                    entries[#entries + 1] = { location = location, fullType = fullType,
                        slotType = "SmallBeltRight" }
                end
                return entries
            end
            PNC.Equipment = Equipment
            local RadioGear = T["load"]("ProjectHoomans", "shared",
                "PNC/Core/Equipment/PNC_Equipment/PNC_Equipment_RadioGear.lua")
            return Equipment, RadioGear
        end

        -- Equipping a handed-over radio claims a free belt slot and reports failure
        -- instead of silently bagging the item. The real inventory mutation is loaded
        -- here so the slot-ownership rules under test are the shipped ones.
        local mutationCalls = {}
        local revisions = 0
        local synced = 0

        local function stubInventoryMutation()
            Inventory = {}
            Inventory.Internal = {
                normalizeString = function(value)
                    if value == nil or value == "" then return nil end
                    return tostring(value)
                end,
                setItemContainer = function(inv, item, containerID)
                    item.container = containerID
                    inv.containers = inv.containers or {}
                    inv.containers[containerID] = inv.containers[containerID]
                        or { items = {} }
                    return true
                end,
                buildOperation = function(op, data)
                    local payload = { op = op }
                    for key, value in pairs(data or {}) do payload[key] = value end
                    return payload
                end,
                bumpRevision = function() revisions = revisions + 1 end,
            }
            Inventory.EnsureRecordInventory = function(record)
                record.inventory = record.inventory or { items = {}, attached = {},
                    worn = {}, equipped = {}, containers = { root = { items = {} } } }
                return record.inventory
            end
            Inventory.SyncEquipmentFromInventory = function(record)
                synced = synced + 1
                record.equipment = record.equipment or { attached = {}, worn = {} }
                record.equipment.attached = {}
                for slot, itemID in pairs(record.inventory.attached or {}) do
                    local item = record.inventory.items[itemID]
                    if item then record.equipment.attached[slot] = item.type end
                end
                return record.equipment
            end
            Inventory.RebuildCaches = function() end
            PNC.Inventory = Inventory
            PNC.Registry = { MarkDirty = function() end }
            PNC.Core = PNC.Core or {}
            PNC.Core.LogWarn = function() end
            dofile(T.path("ProjectHoomans", "shared",
                "PNC/Core/Inventory/PNC_Inventory/PNC_Inventory_Mutations/"
                    .. "PNC_Inventory_Mutations_Equipment.lua"))
            T.truthy(Inventory.SetAttached, "the inventory attach mutation exists")
            local realSetAttached = Inventory.SetAttached
            Inventory.SetAttached = function(record, itemID, slot, reason)
                mutationCalls[#mutationCalls + 1] = {
                    itemID = itemID, slot = slot, reason = reason,
                }
                return realSetAttached(record, itemID, slot, reason)
            end
        end

        PsychopatzCore = { RuntimeRole = { AllowsServerCode = function() return true end } }
        PNC = PNC or {}
        PNC.Const = { PRESENCE_LIVE = "live", PRESENCE_ABSTRACT = "abstract" }

        local Gate = T["load"]("ProjectHoomans", "shared",
            "PNC/Core/Commands/PNC_CompanionCommandRelayGate.lua")
        T.truthy(Gate, "relay gate module loads")

        -- Verdicts: an order in earshot never needs radio gear, and a remote order
        -- always needs both ends.
        local allowed, reason = Gate.Evaluate({
            companion = true, owned = true, reachableDirectly = true,
            relayAllowed = true, playerRadio = false, npcRadio = false,
        })
        T.equal(allowed, true, "a colonist in earshot is commandable without a radio")
        T.equal(reason, Gate.DIRECT, "the in-earshot path reports the direct channel")

        allowed, reason = Gate.Evaluate({
            companion = true, owned = true, reachableDirectly = false,
            relayAllowed = true, playerRadio = true, npcRadio = true,
        })
        T.equal(allowed, true, "a remote colonist is commandable over two radios")
        T.equal(reason, Gate.RELAY, "the remote path reports the radio relay")

        allowed, reason = Gate.Evaluate({
            companion = true, owned = true, reachableDirectly = false,
            relayAllowed = true, playerRadio = true, npcRadio = false,
        })
        T.falsy(allowed, "a colonist without radio gear cannot be reached remotely")
        T.equal(reason, "npc_radio_missing", "the missing colonist radio is named")
        T.truthy(Gate.ReasonKey(reason), "every rejection reason is translatable")
        T.equal(Gate.ReasonKey(reason), "UI_PNC_RadioRelay_ReasonNpcRadio",
            "the colonist radio reason maps to its catalog key")

        allowed, reason = Gate.Evaluate({
            companion = true, owned = true, reachableDirectly = false,
            relayAllowed = true, playerRadio = false, npcRadio = true,
        })
        T.falsy(allowed, "a silent player radio cannot reach a remote colonist")
        T.equal(reason, "player_radio_inactive", "the silent player radio is named")

        allowed, reason = Gate.Evaluate({
            companion = true, owned = true, reachableDirectly = false,
            relayAllowed = false, playerRadio = true, npcRadio = true,
        })
        T.falsy(allowed, "an order that opts out of relay stays proximity-only")
        T.equal(reason, "relay_not_allowed", "the opt-out is reported distinctly")

        allowed, reason = Gate.Evaluate({
            companion = false, owned = false, dead = false,
            reachableDirectly = false, relayAllowed = true,
            playerRadio = true, npcRadio = true,
        })
        T.falsy(allowed, "a non-companion is never commandable")
        T.equal(reason, "not_companion", "the relationship failure is named")

        allowed, reason = Gate.Evaluate({
            companion = true, owned = true, dead = true,
            reachableDirectly = true, relayAllowed = true,
            playerRadio = true, npcRadio = true,
        })
        T.falsy(allowed, "a dead colonist is never commandable")
        T.equal(reason, "dead", "the death failure wins over every other state")

        -- Equipment predicate: the belt slot is what counts, not a carried radio.
        local Equipment, RadioGear = newRadioGear()
        T.truthy(RadioGear.IsRadioType("Base.WalkieTalkie2"),
            "vanilla walkie-talkie gear is recognised")
        T.falsy(RadioGear.IsRadioType("Base.Bandage"),
            "non-radio equipment is rejected")
        T.falsy(RadioGear.IsRadioType(nil), "missing item types fail closed")

        local equipped = { equipment = { attached = {
            ["Walkie Belt Right"] = "Base.WalkieTalkie2",
        }, worn = {} } }
        local described = RadioGear.Describe(equipped)
        T.equal(described.equipped, true, "an attached radio counts as equipped")
        T.equal(described.location, "Walkie Belt Right",
            "the equipped radio reports its attachment location")
        T.equal(described.fullType, "Base.WalkieTalkie2",
            "the equipped radio reports its item type")
        T.equal(RadioGear.HasEquipped(equipped), true, "HasEquipped agrees")

        local carried = { equipment = { attached = {}, worn = {} },
            inventory = { items = {
                ["radio:1"] = { id = "radio:1", type = "Base.WalkieTalkie2" },
            } } }
        T.equal(RadioGear.HasEquipped(carried), false,
            "a radio loose in the bag is not equipped")

        local wornRadio = { equipment = { attached = {},
            worn = { Back = "Base.WalkieTalkie2" } } }
        T.equal(RadioGear.HasEquipped(wornRadio), true,
            "radio gear worn on the body counts as equipped")

        local inHand = { equipment = { attached = {}, worn = {},
            primaryFullType = "Base.WalkieTalkie2" } }
        T.equal(RadioGear.HasEquipped(inHand), true,
            "radio gear held in hand counts as equipped")

        local stale = { equipment = nil, inventory = { items = {
            ["radio:2"] = { id = "radio:2", type = "Base.WalkieTalkie2",
                attachedSlot = "Walkie Belt Right" },
            ["bag:1"] = { id = "bag:1", type = "Base.WalkieTalkie2" },
        } } }
        T.equal(RadioGear.HasEquipped(stale), true,
            "a slot item answers even when the equipment mirror is missing")

        -- Equipping a handed-over radio claims a free belt slot and reports failure
        -- instead of silently bagging the item.
        stubInventoryMutation()
        local handed = { id = "npc:radio", runtime = {},
            equipment = { attached = {}, worn = {} },
            inventory = { items = {
                ["gift:1"] = { id = "gift:1", type = "Base.WalkieTalkie2",
                    container = "root" },
            }, attached = {}, worn = {}, containers = {} } }
        local adopted, adoptReason = RadioGear.AdoptFromInventory(
            handed, "gift:1", "Base.WalkieTalkie2")
        T.equal(adopted, true, "a handed-over radio is adopted onto the belt")
        T.equal(adoptReason, "attached", "the adoption reports the attach result")
        T.equal(handed.inventory.items["gift:1"].attachedSlot, "Walkie Belt Right",
            "the adopted radio owns the belt slot")
        T.equal(handed.inventory.attached["Walkie Belt Right"], "gift:1",
            "the attachment map points at the adopted radio")
        T.equal(handed.equipment.attached["Walkie Belt Right"], "Base.WalkieTalkie2",
            "the adopted radio reaches the equipment mirror")
        T.equal(revisions, 1, "adoption bumps the inventory revision once")
        T.equal(synced, 1, "adoption mirrors the equipment state")
        T.equal(#mutationCalls, 1, "adoption uses one inventory mutation")
        T.equal(mutationCalls[1].reason, "radio_gear_issued",
            "adoption records why the radio was attached")
        T.equal(mutationCalls[1].itemID, "gift:1",
            "adoption attaches the transferred item, not a clone")

        local secondAdopt, secondReason = RadioGear.AdoptFromInventory(
            handed, "gift:1", "Base.WalkieTalkie2")
        T.falsy(secondAdopt, "a colonist never adopts a second radio")
        T.equal(secondReason, "already_equipped",
            "the second adoption reports the existing radio")

        local notRadio, notRadioReason = RadioGear.AdoptFromInventory(handed, "gift:1",
            "Base.Bandage")
        T.falsy(notRadio, "non-radio items are never attached")
        T.equal(notRadioReason, "not_radio_gear",
            "the non-radio rejection is named")

        -- A colonist whose belt already carries a holstered weapon keeps the radio
        -- carried rather than displacing the weapon.
        local occupied = { id = "npc:occupied", runtime = {},
            equipment = { attached = { ["Walkie Belt Right"] = "Base.Axe" },
                worn = {} },
            inventory = { items = {
                ["radio:1"] = { id = "radio:1", type = "Base.WalkieTalkie2" },
            }, attached = {}, worn = {}, containers = {} } }
        local noSlot, noSlotReason = RadioGear.AdoptFromInventory(occupied, "radio:1",
            "Base.WalkieTalkie2")
        T.falsy(noSlot, "a colonist with no free belt slot keeps the radio carried")
        T.equal(noSlotReason, "no_attachment_location",
            "the missing attachment location is reported")
        T.falsy(occupied.inventory.items["radio:1"].attachedSlot,
            "the occupied belt slot is never displaced")
        T.equal(#mutationCalls, 1, "a failed adoption performs no inventory mutation")
    end)

    T.test("record_debug", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "shared" } })

        local SHARED_ROOT = T.path("ProjectHoomans", "shared", "")
        local CLIENT_ROOT = T.path("ProjectHoomans", "client", "")

        local originalPrint = print
        local output = {}
        print = function(message)
            output[#output + 1] = tostring(message)
        end

        PNC = { Runtime = { debugEnabled = true } }
        T.load(SHARED_ROOT .. "PNC/Core/Base/PNC_Core.lua")

        local legacyManagedBody = {
            getModData = function()
                return { PNC_UUID = "npc_legacy", PNC_BodyKind = "live" }
            end,
            getVariableBoolean = function(_, name)
                return name == "PNCActor"
            end,
        }
        local releasedZombie = {
            getModData = function() return {} end,
            getVariableBoolean = function() return false end,
        }
        T.equal(PNC.Core.IsManagedNPCBody(legacyManagedBody), true,
            "legacy live body remains recognizable during relog")
        T.equal(PNC.Core.IsManagedNPCBody(releasedZombie), false,
            "released reanimation remains an ordinary zombie")

        -- The native network update can arrive before the presence presentation has
        -- written carrier modData. The client identity index must close that first
        -- frame without classifying an unrelated zombie by online ID alone.
        PNC.Network = {
            ClientState = {
                managedBodyOnlineIDs = { ["73"] = true },
                managedBodyOnlineIDsReady = true,
            },
        }
        PNC.Core.IsClientOnly = function() return true end
        local untaggedReplica = {
            getModData = function() return {} end,
            getVariableBoolean = function() return false end,
            getOnlineID = function() return 73 end,
        }
        local unrelatedZombie = {
            getModData = function() return {} end,
            getVariableBoolean = function() return false end,
            getOnlineID = function() return 74 end,
        }
        T.equal(PNC.Core.IsManagedNPCBody(untaggedReplica), false,
            "online ID hint cannot admit an unbound replica")
        T.equal(PNC.Core.IsManagedNPCBody(legacyManagedBody), false,
            "client ModData alone cannot admit a replica")
        PNC.MultiplayerBodyBinding = { IsClientBody = function(body)
            return body == untaggedReplica
        end }
        T.equal(PNC.Core.IsManagedNPCBody(untaggedReplica), true,
            "client managed-body admission uses canonical binding")
        T.equal(PNC.Core.IsManagedNPCBody(unrelatedZombie), false,
            "roster identity does not classify an unrelated zombie")

        local quietRecord = { id = "npc_quiet", runtime = {} }
        local recordedRecord = { id = "npc_recorded", runtime = { debug = true } }
        PNC.Core.LogRecordDebug(quietRecord, "quiet record")
        T.equal(#output, 0, "global debug does not enable record logs")
        PNC.Core.LogRecordDebug(recordedRecord, "recorded record")
        T.equal(#output, 1, "selected record emits debug log")
        T.contains(output[1], "recorded record", "selected record log message")
        PNC.Core.LogDebug("global diagnostic")
        T.equal(#output, 2, "global diagnostics remain available")

        quietRecord.runtime.debugMovement = true
        T.load(SHARED_ROOT .. "PNC/Core/Pathing/PNC_PathService/PNC_PathService_Context.lua")
        T.equal(PNC.PathService.Internal.isMovementDebugEnabled(quietRecord), false,
            "legacy movement flag cannot bypass recording toggle")
        T.equal(PNC.PathService.Internal.isMovementDebugEnabled(recordedRecord), true,
            "recording toggle enables movement logs")

        PNC.Core.IsClientOnly = function() return true end
        PNC.Core.Now = function() return 1000 end
        PNC.ClientPresenceSync = {
            MotionLogByID = {},
            Internal = {},
        }
        T.load(
            CLIENT_ROOT
                .. "PNC/PresenceSync/PNC_ClientPresenceRuntime.lua"
        )
        PNC.ClientPresenceSync.Internal.LogClientMotionDebug({
            id = "npc_client_quiet",
            debugState = { debugEnabled = false },
        }, "npc_client_quiet", "native_controller_start", "goal=1,0,0")
        T.equal(#output, 2, "global debug does not enable client NPC logs")
        PNC.ClientPresenceSync.Internal.LogClientMotionDebug({
            id = "npc_client_recorded",
            debugState = { debugEnabled = true },
        }, "npc_client_recorded", "native_controller_start", "goal=1,0,0")
        T.equal(#output, 3, "recorded client NPC emits native-controller log")
        T.contains(output[3], "npc=npc_client_recorded", "recorded client NPC identity")
        PNC.ClientPresenceSync.Internal.LogClientMotionDebug({
            id = "npc_client_recorded",
            debugState = { debugEnabled = true },
        }, "npc_client_recorded", "native_controller_start", "goal=1,0,0")
        T.equal(#output, 3, "duplicate native-controller diagnostic is throttled")

        print = originalPrint

        local entries = {}
        PNC = {
            Runtime = { debugEnabled = false },
            NPCSelection = {
                CollectNearbyNPCs = function()
                    return entries, nil
                end,
            },
        }

        getSpecificPlayer = function() return { id = "player" } end
        getTexture = function(path) return path end

        local function newMenu()
            local menu = {
                options = {},
                submenus = {},
                visible = true,
                mouseOver = 1,
                mouseOut = false,
                topmost = nil,
            }
            function menu:isAnyVisible()
                return self.visible
            end
            function menu:topmostMenuWithMouse()
                return self.topmost
            end
            function menu:addOption(label)
                local option = { name = label }
                self.options[#self.options + 1] = option
                return option
            end
            function menu:addSubMenu(option, submenu)
                option.submenu = submenu
                submenu.parent = self
                self.submenus[#self.submenus + 1] = submenu
            end
            return menu
        end

        ISContextMenu = {
            getNew = function()
                return newMenu()
            end,
        }
        local hoverTick
        Events = {
            OnTick = {
                Add = function(callback) hoverTick = callback end,
            },
        }
        getMouseX = function() return 0 end
        getMouseY = function() return 0 end

        T.load(T.path("ProjectHoomans", "client", "PNC/Knowledge/PNC_NPCIdentityPresentation.lua"))
        package.preload["PNC/Knowledge/PNC_NPCIdentityPresentation"] =
            function() return PNC.NPCIdentityPresentation end
        T.load(CLIENT_ROOT .. "PNC/UI/Context/PNC_ContextHub.lua")
        PNC.ContextHub.RegisterProvider({
            id = "smoke",
            addOptions = function(menu)
                menu:addOption("Action")
            end,
        })

        entries = {
            { id = "npc_one", displayName = "Nigel Hidalgo", archetypeLabel = "Foreman", tacticalClass = "neutral", activeBehavior = "FollowOwner", distSq = 1, zombie = { highlights = {} } },
            { id = "npc_two", displayName = "Dario Hanna", archetypeLabel = "Foreman", tacticalClass = "hostile", distSq = 4, zombie = { highlights = {} } },
        }
        for _, entry in ipairs(entries) do
            function entry.zombie:setOutlineHighlight(playerNum, enabled)
                self.highlights[#self.highlights + 1] = {
                    playerNum = playerNum,
                    enabled = enabled,
                }
            end
            function entry.zombie:setOutlineHighlightCol() end
        end
        local menu = newMenu()
        PNC.ContextHub.BuildWorldContext(0, menu, {}, false)
        T.equal(#menu.options, 2, "NPC entries are listed at context root")
        T.equal(menu.options[1].name, "Nigel Hidalgo", "normal label hides debug metadata")
        T.equal(menu.options[2].name, "Dario Hanna", "second normal label hides debug metadata")
        T.equal(menu.options[1].iconTexture, "media/ui/emotes/insult.png", "Talk provider icon")
        T.equal(menu.options[2].iconTexture, "media/ui/emotes/insult.png", "shared Talk provider icon")
        T.equal(menu.options[1].submenu.options[1].name, "Action", "provider options remain nested under NPC")

        PNC.Runtime.debugEnabled = true
        menu = newMenu()
        PNC.ContextHub.BuildWorldContext(0, menu, {}, false)
        T.contains(menu.options[1].name, "[Foreman]", "debug label archetype")
        T.contains(menu.options[1].name, "(1.0)", "debug label distance")

        PNC.Runtime.debugEnabled = false
        entries[1].debugRecording = true
        menu = newMenu()
        PNC.ContextHub.BuildWorldContext(0, menu, {}, false)
        T.contains(menu.options[1].name, "[REC]", "recorded context indicator")
        T.contains(menu.options[1].name, "[Foreman]", "recorded NPC exposes debug metadata")
        T.equal(menu.options[2].name, "Dario Hanna", "unrecorded NPC remains uncluttered")

        -- A transient nil topmost-menu result is normal while vanilla refreshes its
        -- mouse-over bookkeeping. It must not drop the selected NPC's outline.
        menu.topmost = menu
        menu.mouseOver = 1
        hoverTick()
        T.equal(entries[1].zombie.highlights[#entries[1].zombie.highlights].enabled,
            true, "context hover enables the selected NPC outline")
        menu.topmost = nil
        hoverTick()
        T.equal(entries[1].zombie.highlights[#entries[1].zombie.highlights].enabled,
            true, "transient menu gap preserves the selected NPC outline")
        menu.mouseOver = 2
        menu.topmost = menu
        hoverTick()
        T.equal(entries[1].zombie.highlights[#entries[1].zombie.highlights].enabled,
            false, "moving to another NPC clears the old outline")
        T.equal(entries[2].zombie.highlights[#entries[2].zombie.highlights].enabled,
            true, "moving to another NPC highlights the new outline")
        menu.visible = false
        hoverTick()
        T.equal(entries[2].zombie.highlights[#entries[2].zombie.highlights].enabled,
            false, "closing the context menu clears the outline")
    end)

    T.test("sandbox_options_translation", function()
        -- uses shared kernel T
        local sandboxOptions = T.read("ProjectHoomans", "mod",
            "media/sandbox-options.txt")
        local sandboxTranslations = T.read("ProjectHoomans", "common_mod",
            "media/lua/shared/Translate/EN/Sandbox.json")

        PNC = { Core = { Now = function() return 0 end } }
        SandboxVars = nil
        T.load("ProjectHoomans", "shared", "PNC/Core/Base/PNC_Sandbox.lua")
        local settings = PNC.Sandbox

        local function escapePattern(value)
            return (value:gsub("([^%w])", "%%%1"))
        end

        local function translationValue(key)
            local pattern = '"' .. escapePattern(key)
                .. '"%s*:%s*"([^"]*)"'
            return sandboxTranslations:match(pattern)
        end

        local function assertTranslation(key, label)
            local value = translationValue(key)
            T.truthy(value, label .. " is missing")
            T.falsy(value == key, label .. " still exposes its raw key")
            return value
        end

        local knownOptions = {
            "ProjectHoomans.PlayerOwnedNPCNeedMortality",
            "ProjectHoomans.PlayerOwnedNPCNutritionMode",
        }

        local optionAccessors = {
            PlayerOwnedNPCNeedMortality = "PlayerOwnedNPCNeedMortalityEnabled",
            PlayerOwnedNPCNutritionMode = "PlayerOwnedNPCNutritionMode",
            NPCPopulation = "NPCPopulation",
            SettlementDensity = "SettlementDensity",
            RoamingGroupDensity = "RoamingGroupDensity",
            PopulationRegeneration = "PopulationRegeneration",
            SettlementRegeneration = "SettlementRegeneration",
            MultiplayerPopulationScaling = "MultiplayerPopulationScaling",
            PopulationGenerationDistance = "PopulationGenerationDistance",
            RefugeeAccidentDeathChance = "RefugeeAccidentDeathChance",
            LooterAccidentDeathChance = "LooterAccidentDeathChance",
            CaravanAccidentDeathChance = "CaravanAccidentDeathChance",
            MobileSettlementAIJoinChance = "MobileSettlementAIJoinChance",
            NPCMeleeWeaponSpawnChance = "NPCMeleeWeaponSpawnChance",
            NPCRangedWeaponSpawnChance = "NPCRangedWeaponSpawnChance",
            ZombiesTargetDownedNPC = "ZombiesTargetDownedNPC",
            NPCZombieDamageModel = "NPCZombieDamageModelEnabled",
            NPCZombieDamageStaminaStartRatio = "NPCZombieDamageStaminaStartRatio",
            NPCZombieDamageBaseChance = "NPCZombieDamageBaseChance",
            NPCZombieDamageHitRadius = "NPCZombieDamageHitRadius",
            NPCZombieDamageCrowdChancePerExtra = "NPCZombieDamageCrowdChancePerExtra",
            NPCZombieDamageCrowdEscalation = "NPCZombieDamageCrowdEscalation",
            NPCZombieDamageCrowdChanceCap = "NPCZombieDamageCrowdChanceCap",
            NPCZombieDamageMinimumSkillMitigation = "NPCZombieDamageMinimumSkillMitigation",
            NPCZombieDamageFitnessMitigationScale = "NPCZombieDamageFitnessMitigationScale",
            NPCZombieDamageMaximumSkillMitigation = "NPCZombieDamageMaximumSkillMitigation",
            NPCZombieClothingConditionExponent = "NPCZombieClothingConditionExponent",
            NPCZombieClothingBlockMultiplier = "NPCZombieClothingBlockMultiplier",
            NPCZombieClothingDowngradeLaceration = "NPCZombieClothingDowngradeLaceration",
            NPCZombieClothingDowngradeScratch = "NPCZombieClothingDowngradeScratch",
            NPCZombieClothingSafeDurabilityLoss = "NPCZombieClothingSafeDurabilityLoss",
            NPCZombieClothingPenetratingDurabilityLoss = "NPCZombieClothingPenetratingDurabilityLoss",
            NPCZombieWoundChance = "NPCZombieWoundChance",
            NPCZombieBiteChance = "NPCZombieBiteChance",
            NPCZombieLacerationChance = "NPCZombieLacerationChance",
            NPCZombieInfectionChance = "NPCZombieInfectionChance",
            NPCInfectionMortalityHours = "NPCInfectionMortalityHours",
            NPCReanimationSeconds = "NPCReanimationSeconds",
            EnableWeaponDamage = "NPCWeaponDamageEnabled",
            NPCDamageDealtMultiplier = "NPCDamageDealtMultiplier",
            NPCPlayerWounds = "NPCPlayerWoundsEnabled",
            NPCAmmoConsumption = "NPCAmmoConsumptionEnabled",
            NPCWeaponConditionLoss = "NPCWeaponConditionLossEnabled",
            NPCCorpseLowDurabilityLoot = "NPCCorpseLowDurabilityLootEnabled",
            NPCCorpseLootMaxDurabilityPercent = "NPCCorpseLootMaxDurabilityPercent",
            NPCSupplyTransactionLogging = "NPCSupplyTransactionLoggingEnabled",
            ComponentDeconstructionRefundPercent = "ComponentDeconstructionRefundPercent",
            ConstructionCancellationRefundMultiplier = "ConstructionCancellationRefundMultiplier",
            RadioDiscoveryEnabled = "RadioDiscoveryEnabled",
            RadioDiscoveryCooldownMinutes = "RadioDiscoveryCooldownHours",
            RadioDiscoverySignalChance = "RadioDiscoverySignalChance",
            RadioDiscoveryLineSpacingSeconds = "RadioDiscoveryLineSpacingSeconds",
            RadioAmbientEnabled = "RadioAmbientEnabled",
            RadioAmbientIntervalSeconds = "RadioAmbientIntervalSeconds",
            RadioAmbientChance = "RadioAmbientChance",
            ChatterDensity = "ChatterDensity",
            NPCCarryCapacityMultiplier = "NPCCarryCapacityMultiplier",
            OffCameraColonistSOSChance = "OffCameraColonistSOSChance",
            OffCameraColonistSOSItemLossPercent = "OffCameraColonistSOSItemLossPercent",
            WorldNPCShareLooters = "WorldNPCShareLooters",
            WorldNPCShareScavengers = "WorldNPCShareScavengers",
            WorldNPCShareRefugees = "WorldNPCShareRefugees",
            WorldNPCShareTraders = "WorldNPCShareTraders",
        }

        for i = 1, #knownOptions do
            T.contains(sandboxOptions, "option " .. knownOptions[i],
                knownOptions[i] .. " declaration")
        end

        local optionCount = 0
        local declaredOptions = {}
        for identifier, body in sandboxOptions:gmatch(
            "option%s+([%w_]+%.[%w_]+)%s*(%b{})"
        ) do
            optionCount = optionCount + 1
            local optionName = identifier:match("^[%w_]+%.([%w_]+)$")
            declaredOptions[optionName] = true

            local translation = body:match(
                "translation%s*=%s*([%w_]+%.[%w_]+)")
            T.equal(translation, identifier,
                identifier .. " translation declaration")

            local key = "Sandbox_" .. translation
            assertTranslation(key, key)
            assertTranslation(key .. "_tooltip", key .. " tooltip")

            local accessorName = optionAccessors[optionName]
            T.truthy(accessorName,
                key .. " is missing from the central accessor map")
            T.equal(type(settings[accessorName]), "function",
                key .. " central accessor")
            T.truthy(settings[accessorName]() ~= nil,
                key .. " central accessor returns nil")

            local optionType = body:match("type%s*=%s*([%w_]+)")
            local numValues = tonumber(body:match("numValues%s*=%s*(%d+)"))
            if optionType == "enum" then
                T.truthy(numValues and numValues > 0,
                    key .. " enum value count")
                for valueIndex = 1, numValues do
                    assertTranslation(key .. "_option" .. valueIndex,
                        key .. " option" .. valueIndex)
                end
            end
        end

        T.truthy(optionCount > 0, "sandbox option declarations were not found")
        for optionName, _ in pairs(optionAccessors) do
            T.truthy(declaredOptions[optionName],
                optionName .. " accessor map entry has no declared option")
        end

        T.equal(settings.PlayerOwnedNPCNeedMortalityEnabled(), true,
            "need mortality default")
        T.equal(settings.PlayerOwnedNPCNutritionMode(), "simple",
            "nutrition mode default")
        T.equal(settings.NPCPopulation(), 4, "population default")
        T.equal(settings.RefugeeAccidentDeathChance(), 30,
            "refugee accident default")
        T.equal(settings.LooterAccidentDeathChance(), 10,
            "looter accident default")
        T.equal(settings.CaravanAccidentDeathChance(), 1,
            "caravan accident default")
        T.equal(settings.MobileSettlementAIJoinChance(), 35,
            "AI settlement join chance default")
        T.equal(settings.RadioDiscoveryEnabled(), true,
            "radio discovery default")
        T.equal(settings.RadioDiscoveryCooldownHours(), 0.5,
            "radio discovery cooldown default")
        T.equal(settings.RadioDiscoverySignalChance(), 100,
            "radio signal chance default")
        T.equal(settings.RadioDiscoveryLineSpacingSeconds(), 2,
            "radio line spacing default")
        T.equal(settings.RadioAmbientEnabled(), true,
            "ambient radio default")
        T.equal(settings.RadioAmbientIntervalSeconds(), 90,
            "ambient radio interval default")
        T.equal(settings.RadioAmbientChance(), 65,
            "ambient radio chance default")
        T.equal(settings.NPCWeaponDamageEnabled(), true,
            "weapon damage default")
        T.near(settings.NPCDamageDealtMultiplier(), 1, 0.000001,
            "weapon damage multiplier default")
        T.equal(settings.NPCPlayerWoundsEnabled(), true,
            "player wounds default")
        T.equal(settings.NPCAmmoConsumptionEnabled(), false,
            "ammo consumption default")
        T.equal(settings.NPCWeaponConditionLossEnabled(), false,
            "weapon condition default")

        SandboxVars = { ProjectHoomans = {
            PlayerOwnedNPCNeedMortality = false,
            PlayerOwnedNPCNutritionMode = 2,
            NPCPopulation = 6,
            RefugeeAccidentDeathChance = 0,
            MobileSettlementAIJoinChance = 72.5,
            RadioDiscoveryCooldownMinutes = 90,
            EnableWeaponDamage = false,
            NPCDamageDealtMultiplier = 3.5,
            NPCAmmoConsumption = true,
        } }
        T.equal(settings.PlayerOwnedNPCNeedMortalityEnabled(), false,
            "need mortality override")
        T.equal(settings.PlayerOwnedNPCNutritionMode(), "realism",
            "nutrition mode override")
        T.equal(settings.NPCPopulation(), 6, "population override")
        T.equal(settings.RefugeeAccidentDeathChance(), 0,
            "refugee accident override")
        T.equal(settings.MobileSettlementAIJoinChance(), 72.5,
            "AI settlement join chance override")
        T.equal(settings.RadioDiscoveryCooldownHours(), 1.5,
            "radio cooldown override")
        T.equal(settings.NPCWeaponDamageEnabled(), false,
            "weapon damage override")
        T.near(settings.NPCDamageDealtMultiplier(), 3.5, 0.000001,
            "weapon damage multiplier override")
        T.equal(settings.NPCAmmoConsumptionEnabled(), true,
            "ammo consumption override")
    end)

    T.test("server_debug_command_handler", function()
        -- uses shared kernel T
        local SERVER_ROOT = T.path("ProjectHoomans", "server", "")
        T.addPackagePaths()

        local player = {
            access = "",
            getAccessLevel = function(self) return self.access end,
            getUsername = function() return "DebugAdmin" end,
            getOnlineID = function() return 42 end,
            getX = function() return 10 end,
            getY = function() return 20 end,
            getZ = function() return 0 end,
            getPrimaryHandItem = function()
                return { getFullType = function() return "Base.Axe" end }
            end,
        }
        local warnings = {}
        local apiCalls = {}
        local networkCalls = {}
        local relationshipCalls = {}
        local companionBaseline
        local diagnosticCalls = {}
        local knowledgeDisclosure
        local knowledgeSnapshot
        local spawned
        local recruited
        local teleported
        local audited

        local function networkCapture(name)
            return function(...)
                networkCalls[name] = { ... }
            end
        end

        PNC = {
            Const = {
                CMD_DEBUG = "DebugCommand",
                ORDER_HOSTILE_HUNT = "hostile_hunt",
                ORDER_FOLLOW = "follow",
                ORDER_ROAM = "roam",
                ROAM_MODE_AREA = "area",
                ROAM_DEFAULT_RADIUS = 12,
            },
            Core = {
                Now = function() return 321 end,
                LogInfo = function() end,
                LogWarn = function(message)
                    warnings[#warnings + 1] = message
                end,
            },
            Types = {},
            Inventory = {
                GetDebugEquipmentSpawnMode = function(variant, requested)
                    return requested or "sandbox_chances"
                end,
            },
            Archetypes = {
                Get = function(id) return { id = id } end,
                GetColonistDefaults = function() return { "General" } end,
                GetHostileDefaults = function() return { "Scavenger" } end,
            },
            Recruitment = {
                Assign = function(receivedPlayer, record, options)
                    recruited = record
                    T.equal(receivedPlayer, player, "debug recruitment receives command player")
                    T.equal(options.source, "debug_companion_spawn")
                    return true
                end,
            },
            PlayerCharacters = {
                GetEntityKey = function(receivedPlayer, context)
                    T.equal(receivedPlayer, player,
                        "debug companion resolves the spawning player identity")
                    T.equal(context.callback, "debug_companion_spawn",
                        "debug companion identity resolution is contextual")
                    return "player:DebugAdmin:character-debug", "resolved"
                end,
            },
            Relationships = {
                SetInitialBaseline = function(npcID, targetKey, standing, at)
                    companionBaseline = {
                        npcID = npcID,
                        targetKey = targetKey,
                        standing = standing,
                        at = at,
                    }
                    return standing
                end,
            },
            API = {
                Spawn = function(spec, prepare)
                    spawned = spec
                    local record = { id = "spawned-1" }
                    if prepare then
                        local ok, reason = prepare(record)
                        if not ok then return nil, reason end
                    end
                    return record
                end,
                DebugCommand = function(id, action, args)
                    apiCalls[#apiCalls + 1] = {
                        kind = "debug", id = id, action = action, args = args,
                    }
                end,
                SetOrder = function(id, orderSpec)
                    apiCalls[#apiCalls + 1] = {
                        kind = "order", id = id, value = orderSpec,
                    }
                end,
                SetHostility = function(id, modeSpec)
                    apiCalls[#apiCalls + 1] = {
                        kind = "hostility", id = id, value = modeSpec,
                    }
                end,
            },
            Registry = {
                Get = function(id)
                    if id == "npc-teleport" then
                        return { id = id, x = 100, y = 200, z = 0 }
                    end
                    return nil
                end,
                GetLiveZombie = function() return nil end,
            },
            Network = {
                SendNPCKnowledge = networkCapture("npcKnowledge"),
                SendRelationshipDebug = networkCapture("relationship"),
                SendConversationRelationship = networkCapture("conversation"),
                SendKnowledgeDebug = networkCapture("knowledge"),
                SendColonyManagement = networkCapture("colony"),
                SendFactionDebug = networkCapture("faction"),
                SendCommunityDebug = networkCapture("community"),
                SendNeedsDebug = networkCapture("needs"),
                SendDirectorDebug = networkCapture("director"),
                SendDebugRoster = networkCapture("roster"),
            },
            RelationshipDebug = {
                TriggerSocialEvent = function(receivedPlayer, args)
                    relationshipCalls.social = args
                    return { kind = "social" }, "social_reason"
                end,
                SetConversationStanding = function(receivedPlayer, args)
                    relationshipCalls.standing = args
                    return { kind = "standing" }, "standing_reason"
                end,
                ApplyDebugBaseline = function(receivedPlayer, args)
                    relationshipCalls.baseline = args
                    return { kind = "baseline" }, "baseline_reason"
                end,
                SetPlayerPacification = function(receivedPlayer, args)
                    relationshipCalls.pacification = args
                    return { kind = "pacification" }, "pacification_reason"
                end,
            },
            NPCKnowledge = {
                DiscoverAllForPlayer = function(receivedPlayer, npcID, at, source, deferCommit)
                    knowledgeDisclosure = {
                        player = receivedPlayer,
                        npcID = npcID,
                        at = at,
                        source = source,
                        deferCommit = deferCommit,
                    }
                    return { revealed = { "identity.name", "faction.identity" }, failures = {} }
                end,
                BuildPlayerSnapshotForPlayer = function(receivedPlayer, npcID)
                    knowledgeSnapshot = { player = receivedPlayer, npcID = npcID }
                    return { npcID = npcID, identity = { displayName = "Debug Companion" } }
                end,
                ExecuteDebugForPlayer = function(receivedPlayer, args)
                    diagnosticCalls.knowledge = args
                    return { kind = "knowledge" }, "knowledge_reason"
                end,
            },
            DebugCompanionRecruit = {
                Try = function() return true, "recruited" end,
            },
            ColonyManagement = {
                BuildSnapshot = function() return { kind = "colony" } end,
            },
            FactionDebug = {
                PerformAction = function(receivedPlayer, args)
                    diagnosticCalls.faction = args
                    return { kind = "faction" }
                end,
            },
            CommunityDebug = {
                PerformAction = function(receivedPlayer, args)
                    diagnosticCalls.community = args
                    return { kind = "community" }
                end,
            },
            NeedsDebug = {
                PerformAction = function(args)
                    diagnosticCalls.needs = args
                    return { kind = "needs" }
                end,
            },
            AbstractDirectorDebug = {
                PerformAction = function(args)
                    diagnosticCalls.director = args
                    return { kind = "director" }
                end,
            },
            BodyLifecycle = {
                LastAudit = { marker = "audit" },
                AuditLoadedBodies = function(now, forced)
                    audited = { now = now, forced = forced }
                end,
                BuildDebugRoster = function() return { { id = "npc-1" } } end,
            },
        }

        isServer = function() return true end
        getCell = function() return nil end

        local Router = require "PNC/Networking/PNC_ServerCommandRouter"
        require "PNC/Networking/Handlers/PNC_ServerDebugCommandHandler"
        PNC.ServerDebugCommandHandler.ConfigureTeleport({
            ToCoordinates = function(receivedPlayer, x, y, z)
                teleported = { player = receivedPlayer, x = x, y = y, z = z }
                return true
            end,
        })

        T.equal(Router.Handle("DebugCommand", player, { action = "heal" }), true,
            "unauthorized debug command consumed")
        T.equal(#apiCalls, 0, "unauthorized debug command executed")
        T.truthy(string.find(warnings[1], "action=heal", 1, true),
            "unauthorized action missing from warning")

        player.access = "admin"
        Router.Handle("DebugCommand", player, nil)
        T.equal(#apiCalls, 0, "nil debug payload executed")
        Router.Handle("DebugCommand", player, { action = "unknown_action" })
        T.equal(#apiCalls, 0, "unknown debug action executed")

        Router.Handle("DebugCommand", player, {
            action = "spawn", variant = "hostile_melee",
            tacticalClass = "hostile", x = 4, y = 5, z = 0,
        })
        T.equal(spawned.tacticalClass, "hostile", "debug spawn tactical class")
        T.equal(spawned.factionID, nil, "hostile debug spawn has no player faction")
        T.equal(spawned.archetypeID, "Scavenger", "debug spawn archetype")
        T.equal(spawned.orderSpec.kind, "hostile_hunt", "debug spawn order")
        T.equal(spawned.forceLive, true, "debug spawn force-live")
        T.equal(spawned.debug, true, "debug spawn flag")

        local hostileSpawn = spawned
        Router.Handle("DebugCommand", player, {
            action = "spawn", variant = "hostile_melee", faction = "hostile",
        })
        T.equal(spawned, hostileSpawn,
            "debug spawn rejects the removed tactical-class alias")

        Router.Handle("DebugCommand", player, {
            action = "spawn", variant = "companion",
            tacticalClass = "colonist", x = 6, y = 7, z = 0,
        })
        T.equal(spawned.tacticalClass, "neutral", "debug companion starts with a normal NPC definition")
        T.equal(recruited.id, "spawned-1", "MP routes the spawned NPC through recruitment")
        T.equal(companionBaseline.npcID, "spawned-1",
            "debug companion initializes the spawned NPC relationship")
        T.equal(companionBaseline.targetKey, "player:DebugAdmin:character-debug",
            "debug companion relationship targets the spawning character")
        T.equal(companionBaseline.standing.approval, 75,
            "debug companion uses Has-a-friend approval")
        T.equal(companionBaseline.standing.respect, 65,
            "debug companion uses Has-a-friend respect")
        T.equal(companionBaseline.standing.familiarity, 90,
            "debug companion uses Has-a-friend familiarity")
        T.equal(knowledgeDisclosure.player, player,
            "debug companion reveals knowledge for the spawning player")
        T.equal(knowledgeDisclosure.npcID, "spawned-1",
            "debug companion reveals knowledge for the spawned NPC")
        T.equal(knowledgeDisclosure.source, "lifelong_relationship",
            "debug companion uses the starter-companion disclosure source")
        T.equal(knowledgeDisclosure.deferCommit, true,
            "debug companion defers the disclosure commit until the snapshot")
        T.equal(knowledgeSnapshot.player, player,
            "debug companion builds a player knowledge snapshot")
        T.equal(networkCalls.npcKnowledge[1], player,
            "debug companion sends the knowledge snapshot to the player")
        T.equal(networkCalls.npcKnowledge[2].npcID, "spawned-1",
            "debug companion snapshot contains the spawned NPC")

        Router.Handle("DebugCommand", player, {
            action = "teleport_to_npc", id = "npc-teleport",
        })
        T.equal(teleported.player, player, "teleport player")
        T.equal(teleported.x, 101.5, "teleport x")
        T.equal(teleported.y, 201.5, "teleport y")

        local relationshipActions = {
            social_trigger_event = "social",
            conversation_relationship_standing = "standing",
            relationship_debug_baseline = "baseline",
            relationship_pacification = "pacification",
        }
        for action, key in pairs(relationshipActions) do
            local args = { action = action, id = "npc-2" }
            Router.Handle("DebugCommand", player, args)
            T.equal(relationshipCalls[key], args, action .. " payload")
        end

        local knowledgeArgs = { action = "knowledge_debug_action", id = "npc-3" }
        Router.Handle("DebugCommand", player, knowledgeArgs)
        T.equal(diagnosticCalls.knowledge, knowledgeArgs, "knowledge payload")
        T.equal(networkCalls.knowledge[2].kind, "knowledge",
            "knowledge response")

        Router.Handle("DebugCommand", player, {
            action = "conversation_debug_recruit", npcID = "npc-4",
        })
        T.equal(networkCalls.colony[2].kind, "colony", "recruit colony refresh")

        local diagnosticActions = {
            faction_debug_action = "faction",
            community_debug_action = "community",
            needs_debug_action = "needs",
            director_debug_action = "director",
        }
        for action, key in pairs(diagnosticActions) do
            local args = { action = action }
            Router.Handle("DebugCommand", player, args)
            T.equal(diagnosticCalls[key], args, action .. " payload")
            T.equal(networkCalls[key][2].kind, key, action .. " response")
        end

        local directActions = {
            "force_live", "force_abstract", "heal", "revive", "damage",
            "damage_part", "infection", "clear_infection",
            "bandage_almost_dirty", "animation_scene_play",
            "animation_scene_pool_step", "animation_scene_pool_start",
            "animation_scene_stop", "set_map_presentation", "set_weapon_mode",
            "set_equipment_slot", "clear_equipment", "toggle_debug",
        }
        for _, action in ipairs(directActions) do
            local args = { action = action, id = "npc-5" }
            Router.Handle("DebugCommand", player, args)
            local call = apiCalls[#apiCalls]
            T.equal(call.action, action, action .. " route")
            T.equal(call.args, args, action .. " payload identity")
        end

        local mapArgs = { action = "set_map_known", id = "npc-6" }
        Router.Handle("DebugCommand", player, mapArgs)
        T.equal(mapArgs.playerKey, "DebugAdmin", "map-known player key")

        local weaponArgs = { action = "copy_held_weapon", id = "npc-7" }
        Router.Handle("DebugCommand", player, weaponArgs)
        T.equal(weaponArgs.weaponFullType, "Base.Axe", "copied weapon type")
        T.equal(weaponArgs.sourcePlayer, player, "copied weapon source player")

        local loadoutArgs = { action = "copy_player_loadout", id = "npc-8" }
        Router.Handle("DebugCommand", player, loadoutArgs)
        T.equal(loadoutArgs.sourcePlayer, player, "copied loadout source player")

        local orderSpec = { kind = "guard" }
        Router.Handle("DebugCommand", player, {
            action = "set_order", id = "npc-9", orderSpec = orderSpec,
        })
        T.equal(apiCalls[#apiCalls].kind, "order", "set-order route")
        T.equal(apiCalls[#apiCalls].value, orderSpec, "set-order payload")
        local modeSpec = { mode = "hostile" }
        Router.Handle("DebugCommand", player, {
            action = "set_hostility", id = "npc-9", modeSpec = modeSpec,
        })
        T.equal(apiCalls[#apiCalls].kind, "hostility", "set-hostility route")
        T.equal(apiCalls[#apiCalls].value, modeSpec, "set-hostility payload")

        Router.Handle("DebugCommand", player, { action = "audit_bodies" })
        T.equal(audited.now, 321, "body audit time")
        T.equal(audited.forced, true, "body audit force")
        T.equal(networkCalls.roster[2][1].id, "npc-1", "body audit roster")
        T.equal(networkCalls.roster[3], true, "body audit authorization")
        T.equal(networkCalls.roster[4], PNC.BodyLifecycle.LastAudit,
            "body audit metadata")
    end)

    T.test("translation_catalog", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "PsychopatzCore", "common" },
        })

        local Loader = T.load(
            "PsychopatzCore", "shared",
            "PsychopatzCore/Conversation/PsychopatzConversationTextCatalog.lua")
        local Json = require "PsychopatzCore/Serialization/PsychopatzJson"

        local conversationManifest, manifestReason = Json.Decode(T.read(
            "ProjectHoomans", "common_mod",
            "media/translation/manifests/Conversation.json"))
        T.truthy(conversationManifest,
            "Conversation translation manifest loads: " .. tostring(manifestReason))

        local systems = {
            "Character", "CommandHub", "Conversation", "Debug", "Discovery",
            "Factions", "Health", "Inventory", "Needs", "Provision", "Research",
            "Scavenge", "Settlement", "Tasks", "Trading", "Workshop",
        }

        local function readCatalog(language, system)
            if system == "Conversation" then
                local values = {}
                local paths = conversationManifest.languages[language]
                T.truthy(type(paths) == "table",
                    language .. " Conversation manifest paths exist")
                for _, relativePath in ipairs(paths) do
                    local shard, reason = Loader.Decode(T.read(
                        "ProjectHoomans",
                        "common_mod",
                        "media/translation/" .. relativePath))
                    T.truthy(shard, language .. " Conversation shard: "
                        .. tostring(reason))
                    for key, value in pairs(shard) do
                        T.falsy(values[key],
                            "Conversation shard key has one owner: " .. key)
                        values[key] = value
                    end
                end
                return values
            end
            local path = "media/translation/" .. language .. "/" .. system
                .. "/" .. system .. ".json"
            local values, reason = Loader.Decode(T.read(
                "ProjectHoomans", "common_mod", path))
            T.truthy(values, language .. " " .. system .. ": " .. tostring(reason))
            return values
        end

        local function placeholderTokens(value)
            local tokens = {}
            local index = 1
            while index <= #value do
                local start, finish = string.find(value, "%", index, true)
                if not start then break end
                local cursor = finish + 1
                while cursor <= #value and string.match(
                    string.sub(value, cursor, cursor), "%d")
                do
                    cursor = cursor + 1
                end
                if cursor <= #value and string.match(
                    string.sub(value, cursor, cursor), "%a")
                then
                    cursor = cursor + 1
                end
                tokens[#tokens + 1] = string.sub(value, start, cursor - 1)
                index = cursor
            end
            return table.concat(tokens, "|")
        end

        for _, system in ipairs(systems) do
            local english = readCatalog("EN", system)
            local tagalog = readCatalog("TL", system)
            local count = 0
            for key, value in pairs(english) do
                count = count + 1
                T.equal(type(tagalog[key]), "string",
                    "TL key parity " .. system .. ":" .. key)
                T.truthy(tagalog[key] ~= "", "TL value is non-empty " .. key)
                T.equal(placeholderTokens(tagalog[key]), placeholderTokens(value),
                    "placeholder parity " .. system .. ":" .. key)
            end
            local reverse = 0
            for key in pairs(tagalog) do reverse = reverse + 1; T.truthy(
                english[key], "EN key parity " .. system .. ":" .. key)
            end
            T.equal(reverse, count, "catalog entry count parity " .. system)
        end

        for _, domain in ipairs({ "Sandbox", "ItemName", "UI" }) do
            local english = Loader.Decode(T.read(
                "ProjectHoomans", "common_mod",
                "media/lua/shared/Translate/EN/" .. domain .. ".json"))
            local tagalog = Loader.Decode(T.read(
                "ProjectHoomans", "common_mod",
                "media/lua/shared/Translate/TL/" .. domain .. ".json"))
            for key, value in pairs(english) do
                T.equal(type(tagalog[key]), "string",
                    "native " .. domain .. " key parity " .. key)
                T.truthy(tagalog[key] ~= "",
                    "native " .. domain .. " value is non-empty " .. key)
                T.equal(placeholderTokens(tagalog[key]), placeholderTokens(value),
                    "native placeholder parity " .. domain .. ":" .. key)
            end
            for key in pairs(tagalog) do
                T.truthy(english[key], "native reverse parity " .. domain .. ":" .. key)
            end
        end
    end)

    T.test("unique_npc_debug_model", function()
        -- uses shared kernel T
        local MODEL = T.path("ProjectHoomans", "client", "")
            .. "PNC/UI/UniqueNPC/PNC_UniqueNPCDebugModel.lua"

        PNC = {}
        T.load(MODEL)

        local snapshot = {
            entries = {
                {
                    definitionId = "gorgon_ramsee",
                    displayName = "Gorgon Ramsee",
                    registered = true,
                    status = "alive",
                    spawned = true,
                    isFemale = true,
                    archetypeID = "chef",
                    identitySeed = 42,
                    runtime = {
                        runtimeNpcId = "npcGorgonRamsee_ABC",
                        name = "Gorgon Ramsee",
                        presenceState = "live",
                        tacticalClass = "neutral",
                        x = 100,
                        y = 200,
                        z = 0,
                        hpCurrent = 90,
                        hpMax = 100,
                        healthState = "healthy",
                        affiliation = { id = "faction:chefs", name = "Chefs" },
                        community = { id = "community:kitchen", name = "Kitchen" },
                        skillLevels = { Cooking = 10 },
                        skillBaseLevels = { Cooking = 10 },
                    },
                    authored = {
                        skillLevels = { Cooking = 10 },
                        startingItemCount = 1,
                    },
                    resolutionTrace = {
                        fields = {
                            ["identity.nickname"] = {
                                fieldID = "identity.nickname",
                                source = "explicit",
                                value = "Gorgie",
                                editable = true,
                            },
                        },
                    },
                },
                {
                    definitionId = "lost_unique",
                    displayName = "Lost Unique",
                    registered = true,
                    status = "dead",
                    spawned = false,
                    deathReason = "test",
                },
                {
                    definitionId = "broken_unique",
                    displayName = "Broken Unique",
                    registered = false,
                    status = "unseen",
                    registrationError = { reason = "invalid_definition" },
                },
            },
            registrationErrors = {
                { id = "not_loaded", displayName = "Not Loaded", reason = "bad" },
            },
        }

        local all = PNC.UniqueNPCDebugModel.BuildItems(snapshot, "All")
        T.equal(#all, 4, "all unique NPCs and registration errors listed")
        T.equal(all[1].label, "Gorgon Ramsee", "display name preserved")
        T.truthy(all[1].locatable, "alive unique is locatable")

        local alive = PNC.UniqueNPCDebugModel.BuildItems(snapshot, "Alive")
        T.equal(#alive, 1, "alive filter")
        local dead = PNC.UniqueNPCDebugModel.BuildItems(snapshot, "Dead")
        T.equal(#dead, 1, "dead filter")
        local problems = PNC.UniqueNPCDebugModel.BuildItems(snapshot, "Problems")
        T.equal(#problems, 2, "problem filter")
        local searched = PNC.UniqueNPCDebugModel.BuildItems(snapshot, "All", "gorgon")
        T.equal(#searched, 1, "name search")

        local rows = PNC.UniqueNPCDebugModel.BuildDetailRows(snapshot.entries[1])
        local sawFaction = false
        local sawSkills = false
        local sawResolution = false
        for _, row in ipairs(rows) do
            if row.key == "faction" then
                sawFaction = true
                T.contains(row.value, "Chefs", "faction detail")
            end
            if row.key == "skills" then
                sawSkills = true
                T.contains(row.value, "Cooking=10", "skill detail")
            end
            if row.key == "resolution:identity.nickname" then
                sawResolution = true
                T.contains(row.value, "explicit", "resolution source detail")
            end
        end
        T.truthy(sawFaction, "faction detail row")
        T.truthy(sawSkills, "skill detail row")
        T.truthy(sawResolution, "resolution inspector consumes shared trace")
        T.falsy(PNC.UniqueNPCDebugModel.IsLocatable(snapshot.entries[2]),
            "dead unique cannot be located")
    end)

    T.test("unique_npc_debug_window", function()
        -- uses shared kernel T
        local WINDOW = T.path("ProjectHoomans", "client", "")
            .. "PNC/UI/UniqueNPC/PNC_UniqueNPCDebugWindow.lua"

        package.preload["PsychopatzCore/UI/PsychopatzUI"] = function() return true end

        local colors = {
            text = { r = 1, g = 1, b = 1, a = 1 },
            textMuted = { r = 0.5, g = 0.5, b = 0.5, a = 1 },
            success = { r = 0, g = 1, b = 0, a = 1 },
            danger = { r = 1, g = 0, b = 0, a = 1 },
            warning = { r = 1, g = 1, b = 0, a = 1 },
            textMuted = { r = 0.5, g = 0.5, b = 0.5, a = 1 },
        }

        local function button(definition)
            local value = {
                internal = definition.id,
                title = definition.title,
                setEnable = function(self, enabled) self.enabled = enabled end,
                setTitle = function(self, title) self.title = title end,
            }
            return value
        end

        local function list()
            local value = { items = {}, selected = 0 }
            function value:clear() self.items = {} end
            function value:addItem(label, item)
                self.items[#self.items + 1] = {
                    label = label, item = item, index = #self.items + 1,
                }
            end
            function value:getItem() return self.items[self.selected] end
            return value
        end

        local function details()
            local value = { items = {} }
            function value:clear() self.items = {} end
            function value:addItem(key, item)
                self.items[#self.items + 1] = { key = key, item = item }
            end
            return value
        end

        local UI = {
            Theme = { colors = colors },
            Layout = {
                Pixels = function(value) return value end,
                Flow = function(controls, rect)
                    return { bottom = rect.y + 30, height = 30 }
                end,
                SetBounds = function() end,
            },
            CreateButton = function(_, definition) return button(definition) end,
            CreateList = function() return list() end,
            CreateKeyValueList = function() return details() end,
            SetButtonVariant = function(buttonValue, variant)
                buttonValue.variant = variant
            end,
            DrawListSelection = function() end,
            DrawBadge = function() end,
            DrawSectionTitle = function() end,
        }

        PsychopatzCore = { UI = UI }
        UIFont = { Small = 1 }
        PNC = {
            Core = { Now = function() return 100 end },
            Network = {
                ClientState = {
                    lastUniqueNPCDebugReceiveAt = 1,
                    uniqueNPCDebug = {
                        counts = { total = 1, alive = 1, dead = 0, problems = 0 },
                        entries = {
                            {
                                definitionId = "gorgon_ramsee",
                                displayName = "Gorgon Ramsee",
                                registered = true,
                                status = "alive",
                                spawned = true,
                                runtime = {
                                    runtimeNpcId = "npcGorgonRamsee_ABC",
                                    name = "Gorgon Ramsee",
                                    x = 10, y = 20, z = 0,
                                },
                            },
                        },
                    },
                },
            },
            Client = {
                CanUseDebug = function() return true end,
                RequestUniqueNPCDebug = function() return true end,
                SendDebug = function(action, args)
                    PNC.testSpawnAction = action
                    PNC.testSpawnDefinitionID = args.definitionId
                    return true
                end,
            },
            NPCMonitor = {
                trackedId = nil,
                TrackTarget = function(item) PNC.NPCMonitor.trackedId = item.id end,
                ClearTrack = function() PNC.NPCMonitor.trackedId = nil end,
            },
        }

        local BaseWindow = {}
        BaseWindow.__index = BaseWindow
        function BaseWindow:derive(name)
            local class = { Type = name }
            class.__index = class
            setmetatable(class, { __index = self })
            return class
        end
        function BaseWindow:initialise() end
        function BaseWindow:createChildren() end
        function BaseWindow:prerender() end
        function BaseWindow:render() end
        function BaseWindow:new()
            return setmetatable({
                uiScale = 1,
                requestResponsiveLayout = function() end,
                getContentRect = function()
                    return { x = 0, y = 0, width = 900, height = 600 }
                end,
                setVisible = function() end,
                removeFromUIManager = function() end,
                addToUIManager = function() end,
                bringToTop = function() end,
            }, self)
        end
        PsychopatzWindow = BaseWindow

        T.load(WINDOW)

        local window = ISPNCUniqueNPCDebugWindow:new(0, 0, 900, 600, {})
        window:createChildren()
        T.equal(#window.list.items, 1, "unique debug window list")
        T.equal(window.list.items[1].item.label, "Gorgon Ramsee",
            "unique debug window row")
        T.truthy(window.locateButton.enabled, "locate enabled for alive unique")
        T.truthy(window.spawnTestButton.enabled, "test spawn enabled for registered unique")
        window:onAction(window.spawnTestButton)
        T.equal(PNC.testSpawnAction, "spawn_unique_test",
            "test spawn uses the debug command path")
        T.equal(PNC.testSpawnDefinitionID, "gorgon_ramsee",
            "test spawn targets the selected definition")
        window:onAction(window.locateButton)
        T.equal(PNC.NPCMonitor.trackedId, "npcGorgonRamsee_ABC",
            "locate delegates to NPC monitor tracking")
        window:onAction(window.locateButton)
        T.equal(PNC.NPCMonitor.trackedId, nil, "locate toggles off")
    end)

    T.test("window_break_traversal", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
        })

        local FILE =
            T.path("ProjectHoomans", "shared", "PNC/Core/")
            .. "Pathing/PNC_PathService/PNC_PathService_TraversalRuntime.lua"

        local now = 1000
        local smashed = false
        local finished = false

        local zombie = {
            x = 0.5,
            y = 0.5,
            z = 0,
            variables = {},
            getX = function(self) return self.x end,
            getY = function(self) return self.y end,
            getZ = function(self) return self.z end,
            setX = function(self, value) self.x = value end,
            setY = function(self, value) self.y = value end,
            setZ = function(self, value) self.z = value end,
            setVariable = function(self, key, value)
                self.variables[key] = value
            end,
            getVariableBoolean = function(self, key)
                return self.variables[key] == true
            end,
            getVariableString = function(self, key)
                return tostring(self.variables[key] or "")
            end,
            getActionStateName = function() return "bumped" end,
            setTarget = function() end,
            setPath2 = function() end,
            setRunning = function() end,
        }

        local obstacle = {
            isSmashed = function() return smashed end,
        }

        PNC = {
            PathService = {
                Internal = {
                    Core = { Now = function() return now end },
                    syncRecordPosition = function(record, body)
                        record.x = body:getX()
                        record.y = body:getY()
                        record.z = body:getZ()
                    end,
                    smashWindowForNPC = function(_, object)
                        T.truthy(object == obstacle,
                            "window traversal lost its obstacle")
                        smashed = true
                        return true
                    end,
                },
            },
            Animation = {
                PlayBump = function(_, _, bumpType)
                    T.truthy(bumpType == "PNC_WindowSmash",
                        "wrong window breach selector")
                end,
                FinishBump = function()
                    finished = true
                end,
            },
            LiveBodyControl = {
                IsMultiplayer = function() return false end,
                SetManagedBodyUseless = function() end,
                SuppressZombieState = function() end,
                SetAuthoritativePosition = function(body, x, y, z)
                    body:setX(x)
                    body:setY(y)
                    body:setZ(z)
                end,
            },
        }

        T.load("ProjectHoomans", "shared",
            "PNC/Core/Pathing/PNC_TraversalAction.lua")
        T.load(FILE)

        local lane = {}
        local record = { id = "window_breaker" }
        T.truthy(PNC.PathService.Internal.beginTraversalAction(
            zombie,
            record,
            lane,
            {
                kind = "window_smash",
                anim = "PNC_WindowSmash",
                obstacle = obstacle,
                fromX = 0.5,
                fromY = 0.5,
                fromZ = 0,
                toX = 0.5,
                toY = 0.5,
                toZ = 0,
                travelDurationMs = 600,
                finishHoldMs = 200,
            }
        ), "window breach traversal did not start")

        now = 1600
        local active = PNC.PathService.Internal.updateTraversalAction(
            zombie,
            record,
            lane,
            now
        )
        T.truthy(active == true, "window breach released before animation tail")
        T.truthy(smashed == true, "window was not smashed at breach impact")

        now = 1850
        active = PNC.PathService.Internal.updateTraversalAction(
            zombie,
            record,
            lane,
            now
        )
        T.truthy(active == false, "window breach ignored its hard timeout")
        T.truthy(lane.traversalAction == nil,
            "window breach retained a stale traversal action")
        T.truthy(finished == true, "window breach did not release its bump")
    end)

    T.test("pz_custom_translation_manager", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "PsychopatzCore", "common" },
        })

        local activeLanguage = "TL"
        local readersClosed = 0
        local virtualFiles = {}

        Translator = {
            getLanguage = function()
                return { toString = function() return activeLanguage end }
            end,
        }

        Events = {
            OnGameBoot = {
                listeners = {},
                Add = function(callback)
                    Events.OnGameBoot.listeners[#Events.OnGameBoot.listeners + 1] = callback
                end,
            },
        }

        local function splitLines(text)
            local lines = {}
            for line in string.gmatch(text, "([^\n]*)\n?") do
                lines[#lines + 1] = line
                if string.sub(text, -1) ~= "\n"
                    and lines[#lines] == ""
                    and #lines > 1
                then
                    lines[#lines] = nil
                    break
                end
            end
            return lines
        end

        local function packagedSource(modID, path)
            local key = tostring(modID) .. "|" .. tostring(path)
            if virtualFiles[key] then return virtualFiles[key] end
            if modID == "ProjectHoomans" then
                local ok, source = pcall(T.read, "ProjectHoomans", "common_mod", path)
                return ok and source or nil
            end
            if modID == "PsychopatzCore" then
                local ok, source = pcall(T.read, "PsychopatzCore", "common_mod", path)
                return ok and source or nil
            end
            return nil
        end

        getText = function(key)
            if key == "ContextMenu_WalkTo" then return "Walk to" end
            return key
        end

        getModFileReader = function(modID, path)
            local text = packagedSource(modID, path)
            if not text then return nil end
            local lines = splitLines(text)
            local index = 0
            local reader = {}
            function reader:readLine()
                index = index + 1
                return lines[index]
            end
            function reader:close()
                readersClosed = readersClosed + 1
            end
            return reader
        end

        local Manager = T.load(
            "PsychopatzCore", "shared",
            "PsychopatzCore/Translation/PsychopatzCustomTranslationManager.lua")
        local Translation = T.load(
            "ProjectHoomans", "shared",
            "PNC/Translation/PNC_TranslationBootstrap.lua")

        T.truthy(Translation, "Hoomans translation facade loads")
        T.truthy(Translation.Systems.Character,
            "Hoomans character catalog registers a handle")
        T.equal(Translation.Systems.Character.modID, "ProjectHoomans",
            "character catalog keeps its mod namespace")
        T.equal(Translation.Systems.Character.systemName, "Character",
            "character catalog keeps its system namespace")
        T.equal(Translation.Traits, Translation.Systems.Character,
            "old trait handle aliases the character catalog")

        for _, callback in ipairs(Events.OnGameBoot.listeners) do callback() end

        T.equal(Manager.getLanguage(), "TL", "active language is read from Translator")
        T.equal(Translation.Get("Character", "UI_PNC_Trait_Friendly"), "Palakaibigan",
            "localized catalog overrides the English value")
        T.equal(Translation.GetKey("UI_PNC_Trait_Brawler"), "Palaban",
            "localized catalog resolves the Tagalog value")
        T.equal(Translation.GetKey("UI_PNC_DebugHub_NPCMonitor_Title"), "Runtime Monitor ng NPC",
            "Debug Hub title resolves through the localized catalog")
        T.equal(Translation.GetKey("UI_PNC_DebugHub_NPCMonitor_Description"),
            "Siyasatin ang lifecycle, awtoridad, presensya, labanan, at runtime body ng mga NPC.",
            "Debug Hub subtitle resolves through the localized catalog")
        T.truthy(Translation.Systems.Trading,
            "Trading catalog registers through the public Hoomans facade")
        T.equal(Translation.GetKey("UI_PNC_Trading_Title", "Trading"), "Kalakalan",
            "Trading title resolves through the localized public catalog")
        T.equal(Translation.GetKey("UI_PNC_Trading_Complete", "Trade complete"),
            "Kumpleto ang kalakalan",
            "Trading completion text resolves through the localized public catalog")
        T.equal(Translation.Get("Character", "missing.key", "Visible fallback"),
            "Visible fallback",
            "missing key uses the caller fallback")
        T.truthy(Manager.Data.ProjectHoomans.Character,
            "resolved Hoomans character catalog is exposed in Core data")
        T.truthy(Manager.Data.ProjectHoomans.Trading,
            "resolved Hoomans Trading catalog is exposed in Core data")
        T.truthy(readersClosed >= 2, "English and localized readers are closed")
        T.equal(Translation.GetKey("ContextMenu_WalkTo"), "Walk to",
            "genuine native keys still use the engine translation API")
        T.equal(Translation.TrFormat("UI_PNC_VehicleSeatOccupied", "Seat occupied by %1",
            "Alex"), "Ang upuan ay inookupahan ni Alex",
            "indexed Project Zomboid placeholders are formatted")

        local CoreTranslation = PsychopatzCore and PsychopatzCore.Translation
        T.truthy(CoreTranslation and CoreTranslation.GetKey,
            "Core translation provider facade loads")
        T.equal(CoreTranslation.GetKey("UI_PNC_CommandHub_Category_Work", "Work",
            "ProjectHoomans"), "Trabaho",
            "Core resolves a source-owned Hoomans key")
        T.equal(CoreTranslation.GetKey("UI_PNC_CommandHub_WorkHelp",
            "Authorize colonists for automatic work", "ProjectHoomans"),
            "Pahintulutan ang mga kolonista para sa awtomatikong trabaho",
            "Core resolves a source-owned Hoomans tooltip key")

        local Tooltip = T.load("PsychopatzCore", "client",
            "PsychopatzCore/UI/PsychopatzCommandHubTooltip.lua")
        local commandDefinition = {
            source = "ProjectHoomans",
            titleKey = "UI_PNC_CommandHub_Category_Work",
            titleFallback = "Work",
            tooltipKey = "UI_PNC_CommandHub_WorkHelp",
            tooltipFallback = "Authorize colonists for automatic work",
        }
        T.equal(Tooltip.TitleFor(commandDefinition), "Trabaho",
            "shared Core command-hub title uses the owning provider")
        T.equal(Tooltip.For(commandDefinition, nil, true),
            "Pahintulutan ang mga kolonista para sa awtomatikong trabaho",
            "shared Core command-hub tooltip uses the owning provider")

        local ConversationText = T.load("PsychopatzCore", "client",
            "PsychopatzCore/UI/Conversation/PsychopatzConversationText.lua")
        T.equal(ConversationText.Resolve({
            key = "UI_PsychopatzConversation_Goodbye",
        }), "Paalam.", "Core conversation text formats without a nil helper")

        local DebugSettings = T.load("PsychopatzCore", "shared",
            "PsychopatzCore/Debug/PsychopatzDebugSettings.lua")
        local TranslationDiagnostics = T.load("PsychopatzCore", "shared",
            "PsychopatzCore/Translation/PsychopatzCoreTranslationDiagnostics.lua")
        local auditDefinition = DebugSettings.GetDefinition(
            "PsychopatzCore.TranslationAudit")
        T.truthy(auditDefinition, "translation audit is a central debug setting")
        T.equal(auditDefinition.title, "Audit ng fallback sa pagsasalin",
            "translation audit setting is localized")
        T.falsy(TranslationDiagnostics.IsEnabled(),
            "translation audit defaults off")
        T.truthy(DebugSettings.Set("PsychopatzCore.TranslationAudit", true, false),
            "translation audit can be staged")
        T.truthy(DebugSettings.ApplyConfigured(),
            "translation audit can be applied at runtime")
        T.truthy(TranslationDiagnostics.IsEnabled(),
            "translation audit becomes active after apply")

        local DiscoveryPresentation = T.load(
            "ProjectHoomans", "shared",
            "PNC/WorldDiscovery/PNC_WorldDiscoveryPresentation.lua")
        T.equal(DiscoveryPresentation.Phase("LOCATED"), "Natukoy ang lokasyon",
            "world discovery phase uses the localized catalog")
        T.equal(DiscoveryPresentation.Kind("mobile_group"),
            "Palipat-lipat na grupo",
            "world discovery kind resolves through the catalog")
        T.equal(DiscoveryPresentation.SignalName({
            nameKey = "UI_PNC_UnknownSignal",
        }), "Hindi kilalang signal",
            "world discovery fallback name uses the localized catalog")
        T.equal(DiscoveryPresentation.Faction({
            factionKnown = false,
        }), "Hindi ibinunyag ang pangkat",
            "world discovery faction fallback uses the localized catalog")
        T.equal(DiscoveryPresentation.Population(4), "Populasyon: 4",
            "world discovery formatted values preserve arguments")

        local ToolResultRealization = T.load(
            "ProjectHoomans", "shared",
            "PNC/ConvoEngine/ToolResultRealization.lua")
        local localizedNameReply = ToolResultRealization.Text({
            { name = "ask_name", accepted = true, reason = "dispatched" },
        }, { request_id = "translation-name-1", npc_name = "Harley" })
        T.truthy(localizedNameReply and string.find(localizedNameReply, "Harley", 1, true),
            "tool reply keeps the authoritative NPC name")
        T.falsy(string.find(localizedNameReply or "", "I am ", 1, true),
            "ask-name tool reply uses the localized catalog")
        local localizedSocialReply = ToolResultRealization.Text({
            {
                name = "social_react", reaction = "admire", subtype = "admire",
                accepted = true, authoritative = true, reason = "applied",
            },
        }, { request_id = "translation-social-1", npc_name = "Harley" })
        T.falsy(string.find(localizedSocialReply or "", "I ", 1, true),
            "social tool reply uses the localized catalog")
        local localizedOrderReply = ToolResultRealization.Text({
            {
                name = "order_follow", commandID = "follow", accepted = true,
                reason = "submitted",
            },
        }, { request_id = "translation-order-1", npc_name = "Harley" })
        T.falsy(string.find(localizedOrderReply or "", "I ", 1, true),
            "order tool reply uses the localized catalog")

        local Loader = T.load(
            "PsychopatzCore", "shared",
            "PsychopatzCore/Conversation/PsychopatzConversationTextCatalog.lua")
        local Json = require "PsychopatzCore/Serialization/PsychopatzJson"
        local conversationManifest = Json.Decode(T.read(
            "ProjectHoomans", "common_mod",
            "media/translation/manifests/Conversation.json"))
        for _, systemName in ipairs({
            "Character", "CommandHub", "Conversation", "Debug", "Discovery",
            "Factions", "Health", "Inventory", "Needs", "Provision", "Research",
            "Scavenge", "Settlement", "Tasks", "Workshop",
        }) do
            local paths = systemName == "Conversation"
                and conversationManifest.languages.TL or {
                    "TL/" .. systemName .. "/" .. systemName .. ".json",
                }
            for _, relativePath in ipairs(paths) do
                local path = "media/translation/" .. relativePath
                local catalog = Loader.Decode(T.read(
                    "ProjectHoomans", "common_mod", path))
                for key, value in pairs(catalog) do
                    T.equal(Translation.GetKey(key), value,
                        "every modular key resolves through " .. systemName)
                end
            end
        end

        virtualFiles["OtherMod|media/translation/EN/Partial/Partial.json"] =
            '{"present":"English present","missing":"English fallback"}'
        virtualFiles["OtherMod|media/translation/TL/Partial/Partial.json"] =
            '{"present":"Tagalog present","extra":"Only in active language"}'
        local partial = Manager.registerSystem({
            modID = "OtherMod",
            systemName = "Partial",
            basePath = "media/translation",
        })
        T.equal(partial:get("present"), "Tagalog present",
            "localized partial catalog resolves its available key")
        T.equal(partial:get("missing"), "English fallback",
            "missing localized key falls back to English")
        local audit = Manager.GetTranslationAuditSnapshot()
        T.equal(audit.counts.english_key_fallback, 1,
            "translation audit identifies a missing localized key")
        local warningCountBeforeRepeat = audit.warningCount
        T.truthy(warningCountBeforeRepeat >= 1,
            "translation audit emits a warning")
        partial:get("missing")
        T.equal(Manager.GetTranslationAuditSnapshot().warningCount,
            warningCountBeforeRepeat,
            "translation audit deduplicates repeated warnings")

        -- A localized entry can exist yet still be an untouched English sentence.
        -- Reset the per-session counters so this assertion isolates that signal.
        Manager.SetTranslationAuditEnabled(false)
        Manager.SetTranslationAuditEnabled(true)
        virtualFiles["OtherMod|media/translation/EN/Equal/Equal.json"] =
            '{"sentence":"This English sentence was not translated"}'
        virtualFiles["OtherMod|media/translation/TL/Equal/Equal.json"] =
            '{"sentence":"This English sentence was not translated"}'
        local equal = Manager.registerSystem({
            modID = "OtherMod",
            systemName = "Equal",
            basePath = "media/translation",
        })
        T.equal(equal:get("sentence"), "This English sentence was not translated",
            "identical localized prose remains available as a safe fallback")
        local equalAudit = Manager.GetTranslationAuditSnapshot()
        T.equal(equalAudit.counts.english_value_fallback, 1,
            "translation audit identifies an untranslated localized sentence")
        T.equal(equalAudit.warningCount, 1,
            "translation audit warns once for an untranslated localized sentence")

        virtualFiles["OtherMod|media/translation/EN/NoLocale/NoLocale.json"] =
            '{"line":"English-only line"}'
        local noLocale = Manager.registerSystem({
            modID = "OtherMod",
            systemName = "NoLocale",
            basePath = "media/translation",
        })
        T.truthy(noLocale, "missing localized catalog fixture registers")

        local coverage = Manager.GetTranslationCoverageSnapshot()
        T.equal(coverage.language, "TL", "coverage follows the active language")
        local partialCoverage
        local equalCoverage
        local noLocaleCoverage
        for _, entry in ipairs(coverage.entries or {}) do
            if entry.modID == "OtherMod" and entry.systemName == "Partial" then
                partialCoverage = partialCoverage or {}
                partialCoverage[entry.key] = entry.status
            elseif entry.modID == "OtherMod" and entry.systemName == "Equal" then
                equalCoverage = entry.status
            elseif entry.modID == "OtherMod" and entry.systemName == "NoLocale" then
                noLocaleCoverage = entry.status
            end
        end
        T.equal(partialCoverage.present, "translated",
            "coverage marks a localized key as translated")
        T.equal(partialCoverage.missing, "missing_key",
            "coverage marks a missing localized key")
        T.equal(partialCoverage.extra, "extra_key",
            "coverage marks an extra localized key")
        T.equal(equalCoverage, "same_as_english",
            "coverage marks identical English prose for review")
        T.equal(noLocaleCoverage, "missing_catalog",
            "coverage marks a missing localized catalog")
        local noLocaleSummary
        for _, summary in ipairs(coverage.systems or {}) do
            if summary.id == "OtherMod:NoLocale" then
                noLocaleSummary = summary
            end
        end
        T.equal(noLocaleSummary.state, "missing_catalog",
            "coverage system summary identifies the missing localized catalog")
        T.falsy(Manager.Data.OtherMod and Manager.Data.OtherMod.NoLocale,
            "coverage scanning does not populate the normal lazy translation cache")

        local ConversationText = T.load("PsychopatzCore", "client",
            "PsychopatzCore/UI/Conversation/PsychopatzConversationText.lua")
        ConversationText.RegisterTable("test.untranslated", "EN", {
            line = "This English conversation line was not translated",
        })
        ConversationText.RegisterTable("test.untranslated", "TL", {
            line = "This English conversation line was not translated",
        })
        local beforeConversationAudit = Manager.GetTranslationAuditSnapshot()
        T.equal(ConversationText.Resolve({
            key = "line", domain = "test.untranslated",
        }), "This English conversation line was not translated",
            "conversation text keeps an identical localized line as a safe fallback")
        local afterConversationAudit = Manager.GetTranslationAuditSnapshot()
        T.equal(
            (afterConversationAudit.counts.english_value_fallback or 0)
                - (beforeConversationAudit.counts.english_value_fallback or 0),
            1,
            "conversation text reports an identical localized line to Core audit"
        )

        activeLanguage = "FR"
        virtualFiles["OtherMod|media/translation/EN/Radio.json"] =
            '{"radio.test.line":"English radio line"}'
        local radio = Manager.registerSystem({
            modID = "OtherMod",
            systemName = "Radio",
            basePath = "media/translation",
        })
        T.equal(radio:get("radio.test.line"), "English radio line",
            "unsupported language falls back to English file")

        local duplicate = Manager.registerSystem({
            modID = "OtherMod",
            systemName = "Radio",
            basePath = "media/translation",
        })
        T.equal(duplicate, radio, "duplicate registration is idempotent")
        local conflict = Manager.registerSystem({
            modID = "OtherMod",
            systemName = "Radio",
            basePath = "media/other-translation",
        })
        T.falsy(conflict, "conflicting registration is rejected")

        virtualFiles["BadMod|media/translation/EN/Bad.json"] =
            '{"bad":null}'
        local bad = Manager.registerSystem({
            modID = "BadMod",
            systemName = "Bad",
            basePath = "media/translation",
        })
        T.equal(bad:get("bad", "Safe fallback"), "Safe fallback",
            "non-string catalog values fail closed")
        T.equal(Manager.Diagnostics["BadMod:Bad"].state, "error",
            "invalid catalog is recorded as an error")
        T.equal(Manager.GetTranslationAuditSnapshot().counts.missing_english_catalog, 1,
            "translation audit identifies a missing English catalog")
    end)
end)

return T.finish("map_ui_debug.map_ui_debug_charlie")
