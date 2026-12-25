-- Consolidated ProjectHoomans domain test suite: presence_body/presence_body_delta (14 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("presence_body.presence_body_delta", function()
    T.test("identity_metadata_only", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
        })

        package.preload["PsychopatzCore/Inventory/PsychopatzPortableItemState"] =
            function()
                return {}
            end

        local bumpCalls = 0
        PNC = {
            Inventory = {
                Internal = {
                    normalizeString = function(value)
                        if value == nil or value == "" then return nil end
                        return tostring(value)
                    end,
                    nextItemID = function() return "generated" end,
                    removeItemByID = function(inv, itemID)
                        if not inv.items[itemID] then return false end
                        inv.items[itemID] = nil
                        return true
                    end,
                    bumpRevision = function(record)
                        bumpCalls = bumpCalls + 1
                        record.inventory.revision =
                            (tonumber(record.inventory.revision) or 0) + 1
                    end,
                },
            },
        }

        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Inventory/PNC_Inventory/Model/PNC_Inventory_Items/PNC_Inventory_Items_Construction.lua"
        )
        local Internal = PNC.Inventory.Internal

        local record = {
            id = "npc:metadata",
            inventory = {
                revision = 0,
                persistenceMode = "SEED_ONLY",
                items = {
                    legacyCard = {
                        id = "legacyCard",
                        type = "Base.IDcard",
                        templateKey = "tmpl:identity_card:0",
                    },
                    legacyDogtag = {
                        id = "legacyDogtag",
                        type = "Base.Necklace_DogTag",
                        interactionLockReason = "faction_dogtag",
                    },
                    vanillaCard = {
                        id = "vanillaCard",
                        type = "Base.IDcard",
                        customName = "ID Card: A survivor",
                    },
                },
            },
        }

        local removed, ids = Internal.removeLegacyIdentityItems(
            record,
            record.inventory,
            { reason = "test" }
        )
        T.truthy(removed, "legacy identity items are removed")
        T.equal(#ids, 2, "only Project Hoomans identity items are selected")
        T.falsy(record.inventory.items.legacyCard,
            "legacy identity card is not retained in logical inventory")
        T.falsy(record.inventory.items.legacyDogtag,
            "legacy faction dogtag is not retained in logical inventory")
        T.truthy(record.inventory.items.vanillaCard,
            "vanilla identity item is preserved")
        T.equal(bumpCalls, 1, "metadata cleanup creates one bounded revision")
        T.equal(record.inventory.persistenceMode, "BASELINE_DELTA",
            "cleanup remains representable in inventory persistence")
    end)

    T.test("identity_nickname", function()
        -- uses shared kernel T
        PNC = { Identity = {} }
        T.load("ProjectHoomans", "shared", "PNC/Core/Identity/PNC_Identity.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Identity/PNC_Identity_Names.lua")

        local Names = PNC.IdentityNames
        local seen = {}
        for seed = 1, 64 do
            local first = Names.ResolveNickname("Patrick", seed)
            local second = Names.ResolveNickname("Patrick", seed)
            T.equal(first, second, "nickname resolution is deterministic for a seed")
            seen[first] = true
        end

        T.truthy(seen.Pat, "Patrick has the expected Pat alias available")
        T.equal(Names.ResolveNickname("Patrick", 17, { nickname = "Patch" }),
            "Patch", "authored nickname overrides generated aliases")
        T.equal(Names.ResolveNickname("Ben", 17), "Ben",
            "short forenames remain valid public nicknames")
        T.equal(Names.ResolveNickname("Adrienne", 17), "Adrienne",
            "unlisted forenames fall back to first name instead of 3-letter slices")
        T.equal(Names.ResolveNickname("Faustino", 17), "Faustino",
            "unlisted forenames never synthesize 3-letter fragments")
        T.equal(Names.ResolveNickname("Raymond", 17), "Ray",
            "authored nicknames resolve from catalog")
        T.equal(Names.FormatDisplayName("Clay Prentice", "Clay"), "Clay Prentice",
            "display name omits redundant (FirstName) suffix")
        T.equal(Names.FormatDisplayName("Raymond Coker", "Ray"), "Raymond Coker (Ray)",
            "display name includes distinct authored nickname")
        T.truthy(Names.NicknameCatalog.Register("Faustino", { "Tino" }, "male"),
            "catalog supports registering gender-specific authored nicknames")
        T.equal(Names.ResolveNickname("Faustino", 17, { isFemale = false }), "Tino",
            "registered male authored nickname takes effect for male actors")
        T.equal(Names.ResolveNickname("Faustino", 17, { isFemale = true }), "Faustino",
            "male-only registered nickname does not leak to female actors")

        local maleFrancis = Names.ResolveNickname("Francis", 42, { isFemale = false })
        local femaleFrancis = Names.ResolveNickname("Francis", 42, { isFemale = true })
        T.truthy(maleFrancis == "Frank" or maleFrancis == "Frankie",
            "male Francis resolves to male nickname pool")
        T.truthy(femaleFrancis == "Fran",
            "female Francis resolves to female nickname pool")
    end)

    T.test("identity_placeholder_projection", function()
        -- Placeholder hardening for the conversation identity projection.
        --
        -- A presentation placeholder is a transport value, not something the player was
        -- told. The server's own projection sets `displayName = "Unknown survivor"` while
        -- the name is unknown, so a projection carrying that literal must still resolve to
        -- the stranger label instead of being rendered as a learned name.
        -- uses shared kernel T
        T.addPackagePaths()

        local npcID = "npcDeonByrd_ZUL8"
        local CLIENT = "PNC/"

        PsychopatzCore = {
            Conversation = {
                Text = {
                    Resolve = function(payload)
                        return payload and payload.key
                    end,
                },
            },
        }

        PNC = {
            Conversation = {
                TextCatalog = {
                    EnsureSource = function() return true end,
                },
            },
            ConvoEngine = {
                AddressResolver = {
                ResolveForNPC = function()
                    return { addressName = "you", known = false }
                end,
                ResolveNPCSeed = function() return 1 end,
                },
            },
            Network = {
                ClientState = {
                    npcKnowledge = {},
                    npcPresentations = {},
                    snapshots = {},
                    identityDisclosureVerified = {},
                    playerContext = { characterUUID = "char_player" },
                },
            },
        }

        T.load("ProjectHoomans", "client", CLIENT .. "Knowledge/PNC_NPCIdentityPresentation.lua")
        -- The context module returns its table instead of publishing it on PNC.
        local function loadContext()
            return dofile(T.path(
                "ProjectHoomans",
                "client",
                CLIENT .. "Conversation/Definition/PNC_ConversationDefinition_Context.lua"
            ))
        end
        local Context = loadContext()
        PNC.Conversation.DefinitionContext = Context

        local Identity = PNC.NPCIdentityPresentation
        T.truthy(type(Context) == "table",
            "identity projection module returns its context table")

        local projection = Context.IdentityProjection
        T.truthy(type(projection) == "function",
            "identity projection helper is reachable")

        local ClientState = PNC.Network.ClientState
        local entry = { id = npcID }

        T.truthy(Identity.IsPlaceholderName("Unknown survivor"),
            "shared placeholder helper recognises the server projection default")
        T.truthy(Identity.IsPlaceholderName("STRANGER"),
            "shared placeholder helper recognises the stranger token")
        T.falsy(Identity.IsPlaceholderName("Deon Byrd"),
            "a real name is never treated as a placeholder")
        T.falsy(Identity.IsPlaceholderName(nil),
            "nil is not a placeholder string")

        -- 1. Unknown NPC: the server-shaped projection default must not become a name.
        ClientState.npcPresentations[npcID] = {
            npcID = npcID,
            state = "unknown",
            displayName = "Unknown survivor",
        }
        local state, name = projection(entry)
        T.equal(state, "unknown",
            "placeholder projection stays unknown before any disclosure")
        T.equal(name, "UI_PsychopatzConversation_Identity_Stranger",
            "placeholder projection renders the stranger label, not the placeholder")

        -- 2. Learned fact present: the real fact wins over the stale placeholder.
        ClientState.npcKnowledge[npcID] = {
            npcID = npcID,
            revision = 1,
            categories = {
                {
                    id = "identity",
                    descriptors = {
                        {
                            descriptorID = "identity.name",
                            status = "confirmed",
                            value = "Deon Byrd",
                        },
                    },
                },
            },
        }
        state, name = projection(entry)
        T.equal(state, "known",
            "learned name makes the projection known")
        T.equal(name, "Deon Byrd",
            "learned name is rendered instead of the stale placeholder")

        -- 3. Valueless fact: present but unusable is still unknown.
        ClientState.npcKnowledge[npcID] = {
            npcID = npcID,
            revision = 2,
            categories = {
                {
                    id = "identity",
                    descriptors = {
                        { descriptorID = "identity.name", status = "suspected" },
                    },
                },
            },
        }
        state, name = projection(entry)
        T.equal(state, "unknown",
            "a descriptor without a usable value stays unknown")
        T.equal(name, "UI_PsychopatzConversation_Identity_Stranger",
            "a valueless descriptor cannot surface a name")
    end)

    T.test("identity_presentation", function()
        -- uses shared kernel T
        PNC = {
            Network = {
                ClientState = {
                    npcKnowledge = {},
                    snapshots = {},
                },
            },
        }

        T.load(T.path("ProjectHoomans", "client", "PNC/Knowledge/PNC_NPCIdentityPresentation.lua"))

        local Identity = PNC.NPCIdentityPresentation
        local stranger = { id = "npc-stranger", displayName = "Morgan Reed" }

        T.equal(Identity.GetName(stranger), "Stranger",
            "raw transport name is hidden until learned")
        T.equal(Identity.GetContextLabel(stranger), "Talk to stranger",
            "unknown NPC context label")
        T.equal(Identity.GetArchetype(stranger), "Unknown background",
            "raw archetype is hidden until learned")
        T.equal(Identity.GetFactionName(stranger), "Unknown",
            "raw faction is hidden until learned")

        PNC.Network.ClientState.npcKnowledge["npc-stranger"] = {
            knownFaction = { id = "ashwood", name = "Ashwood Haven" },
            categories = {
                {
                    descriptors = {
                        { descriptorID = "identity.name", value = "Morgan Reed", status = "confirmed" },
                        { descriptorID = "identity.archetype", value = "doctor", status = "confirmed" },
                        { descriptorID = "faction.identity", value = "ashwood", status = "confirmed" },
                    },
                },
            },
        }

        T.equal(Identity.GetName(stranger), "Morgan Reed",
            "learned identity name")
        T.equal(Identity.GetContextLabel(stranger), "Morgan Reed",
            "learned NPC context label")
        T.equal(Identity.GetArchetype(stranger), "doctor",
            "learned archetype")
        T.equal(Identity.GetFactionName(stranger), "Ashwood Haven",
            "learned faction")

        PNC.Network.ClientState.npcKnowledge["npc-stranger"].categories[1].descriptors[#PNC.Network.ClientState.npcKnowledge["npc-stranger"].categories[1].descriptors + 1] = {
            descriptorID = "identity.nickname",
            value = "Mo",
            status = "confirmed",
        }
        T.equal(Identity.GetName(stranger), "Morgan Reed (Mo)",
            "full identity appends the learned nickname")
        T.equal(Identity.GetFullName(stranger), "Morgan Reed",
            "full identity remains separately available")
        T.equal(Identity.GetNickname(stranger), "Mo",
            "nickname remains separately available")

        PNC.Network.ClientState.npcKnowledge["npc-nickname-only"] = {
            categories = {
                {
                    descriptors = {
                        { descriptorID = "identity.nickname", value = "Pat", status = "confirmed" },
                    },
                },
            },
        }
        T.equal(Identity.GetName({ id = "npc-nickname-only" }), "Pat",
            "nickname is the visible identity before full name disclosure")

        T.equal(Identity.GetName({
            id = "npc-companion", displayName = "Riley", recruited = true,
        }), "Riley", "player companion name remains usable")
        PNC.Network.ClientState.snapshots["npc-starting-family"] = {
            id = "npc-starting-family",
            displayName = "Casey Survivor",
            recruited = true,
        }
        T.equal(Identity.GetName("npc-starting-family"), "Casey Survivor",
            "companion lookup by ID uses its replicated identity immediately")
    end)

    T.test("identity_verifier", function()
        -- uses shared kernel T
        local FILE = T.path(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Identity/PNC_Identity_Verifier.lua"
        )

        local factions = {
            faction_alpha = {
                id = "faction_alpha",
                name = "Alpha Colony",
                archetypeID = "settler",
                ownerPlayerKey = "player:account:char_alpha",
                playerMemberKeys = {
                    ["player:account:char_alpha"] = true,
                    ["player:account:char_beta"] = true,
                },
            },
            faction_raiders = {
                id = "faction_raiders",
                name = "Raiders",
                archetypeID = "raider",
                playerMemberKeys = {},
            },
        }

        local records = {
            alpha = {
                id = "npc_alpha",
                tacticalClass = "colonist",
                recruited = true,
                affiliation = {
                    factionID = "faction_alpha",
                    membershipStatus = "member",
                    role = "civilian",
                    rank = "member",
                },
            },
            raider = {
                id = "npc_raider",
                tacticalClass = "colonist",
                recruited = false,
                affiliation = { factionID = "faction_raiders" },
            },
            factionless = {
                id = "npc_factionless",
                tacticalClass = "colonist",
                recruited = true,
                ownerUsername = "alice",
            },
            hostile = {
                id = "npc_hostile",
                tacticalClass = "colonist",
                recruited = false,
                hostility = { attackPlayers = true },
            },
        }

        local function player(username, uuid)
            return {
                getUsername = function() return username end,
                getOnlineID = function() return username == "alice" and 7 or 8 end,
                uuid = uuid,
            }
        end

        local alice = player("alice", "char_alpha")
        local bob = player("bob", "char_beta")
        local outsider = player("outsider", "char_outsider")

        PNC = {
            FactionTypes = {
                IsValidFactionID = function(value)
                    return type(value) == "string"
                        and string.sub(value, 1, 8) == "faction_"
                end,
            },
            Factions = {
                Get = function(id) return factions[id] end,
                GetFactionForPlayerKey = function(key)
                    if key == "player:account:char_alpha"
                        or key == "player:account:char_beta"
                    then
                        return factions.faction_alpha
                    end
                    return nil
                end,
                IsMember = function(id, npcID)
                    local record = records[npcID == "npc_alpha" and "alpha"
                        or npcID == "npc_raider" and "raider" or "factionless"]
                    return record and record.affiliation
                        and record.affiliation.factionID == id or false
                end,
            },
            PlayerContext = {
                Peek = function() return nil end,
            },
            PlayerCharacters = {
                GetCharacterUUID = function(value) return value.uuid end,
                Registry = {
                    byUUID = {
                        char_alpha = { accountKey = "account" },
                        char_beta = { accountKey = "account" },
                        char_outsider = { accountKey = "other" },
                    },
                },
            },
            EntityRef = {
                ForPlayerIdentity = function(account, uuid)
                    return "player:" .. account .. ":" .. uuid
                end,
            },
        }

        local Verifier = T.load(FILE)

        T.equal(Verifier.GetFactionID(records.alpha), "faction_alpha",
            "affiliation factionID should be authoritative")
        T.equal(Verifier.GetFactionID({
            factionID = "faction_alpha",
        }), "faction_alpha", "payload factionID should be readable")
        T.equal(Verifier.GetFactionID({
            record = { id = "npc_alpha" },
            snapshot = { factionID = "faction_alpha" },
        }), "faction_alpha", "snapshot fallback should be readable")

        T.equal(Verifier.IsOwnedByPlayer(records.alpha, alice), true,
            "faction owner should own NPC")
        T.equal(Verifier.IsOwnedByPlayer(records.alpha, bob), true,
            "second player in same faction should own NPC")
        T.equal(Verifier.IsOwnedByPlayer(records.alpha, outsider), false,
            "unaffiliated player should not own NPC")
        T.equal(Verifier.GetPlayerFactionID(bob), "faction_alpha",
            "player faction should resolve from character-scoped key")
        T.equal(Verifier.IsColonyOwnedNPC(records.alpha), true,
            "player faction NPC should be colony-owned")
        T.equal(Verifier.IsColonyOwnedNPC(records.raider), false,
            "non-player faction NPC should not be colony-owned")
        T.equal(Verifier.IsColonyOwnedNPC(records.hostile), false,
            "tactical class should not make NPC colony-owned")
        T.equal(Verifier.IsColonyOwnedNPC(records.factionless), false,
            "factionless recruited NPC should be readable but not owned")

        local view = Verifier.BuildView(records.alpha, { player = bob })
        T.equal(view.factionID, "faction_alpha", "view factionID")
        T.equal(view.tacticalClass, nil, "public identity view omits tactical class")
        T.equal(view.viewerOwned, true, "view resolves faction membership")
        T.equal(view.identitySource, "factionID", "view identifies authority")
        T.equal(view.identityVerified, true, "view verifier status")

        local factionlessVerification = Verifier.Verify(records.factionless)
        T.equal(factionlessVerification.ok, true, "factionless payload remains readable")
        T.equal(#factionlessVerification.warnings, 0,
            "identity verification does not emit compatibility warnings")
        local requiredVerification = Verifier.Verify(records.factionless, {
            requireFaction = true,
        })
        T.equal(requiredVerification.ok, false,
            "strict consumers should require factionID")
        local invalidVerification = Verifier.Verify({
            id = "npc_invalid",
            factionID = "wrong",
        })
        T.equal(invalidVerification.ok, false,
            "invalid factionID should fail verification")

        PNC.Registry = {
            Get = function(id) return id == "npc_alpha" and records.alpha or nil end,
        }
        PNC.Network = {
            ClientState = {
                snapshots = {
                    npc_raider = records.raider,
                },
            },
        }
        local IdentityAPI = T.load(T.path(
            "ProjectHoomans",
            "shared",
            "PNC/Core/API/PNC_API/Identity.lua"
        ))
        local capabilities = IdentityAPI.GetCapabilities()
        T.equal(capabilities.factionAuthority, "factionID",
            "public API should advertise factionID authority")
        T.equal(capabilities.multiPlayerFaction, true,
            "public API should advertise shared player factions")
        T.equal(IdentityAPI.Get("npc_alpha", { player = bob }).viewerOwned,
            true, "public API should expose verified ownership")
        T.equal(IdentityAPI.Get("npc_raider").colonyOwned, false,
            "public API should not treat an NPC faction as colony-owned")
        T.equal(IdentityAPI.GetPlayerFactionID(bob), "faction_alpha",
            "public API should resolve a character-scoped player faction")
        T.equal(IdentityAPI.ResolveOwnership("npc_alpha", bob), true,
            "public API should resolve shared-faction ownership")
        T.equal(IdentityAPI.IsOwnedByPlayer("npc_alpha", outsider), false,
            "public API should reject an outsider")
        T.equal(IdentityAPI.VerifyPayload({ id = "npc_alpha",
            factionID = "faction_alpha" }).ok, true,
            "public API should verify transport payloads")
    end)

    T.test("ingame_settings_location", function()
        -- uses shared kernel T
        local FILE =
            T.path("ProjectHoomans", "client", "PNC/UI/")
            .. "PNC_Settings.lua"

        local createdID
        local createdName
        local writes = {}
        local options = {
            data = {},
            dict = {},
            addTitle = function(self, name)
                self.data[#self.data + 1] = { type = "title", name = name }
            end,
            addSeparator = function(self)
                self.data[#self.data + 1] = { type = "separator" }
            end,
            addTickBox = function(self, id, name, value)
                local option = {
                    id = id,
                    name = name,
                    value = value,
                    getValue = function(item) return item.value end,
                }
                self.data[#self.data + 1] = option
                self.dict[id] = option
                return option
            end,
            getOption = function(self, id) return self.dict[id] end,
            apply = function() end,
        }

        PZAPI = {
            ModOptions = {
                getOptions = function() return nil end,
                create = function(_, id, name)
                    createdID = id
                    createdName = name
                    return options
                end,
            },
        }
        package.preload["PZAPI/ModOptions"] =
            function() return PZAPI.ModOptions end

        PNC = {
            SettingsStore = {
                Set = function(_, id, value)
                    writes[id] = value
                end,
            },
            Runtime = {},
            Nameplates = {
                Settings = {},
            },
        }

        T.load(FILE)

        T.equal(createdID, "ProjectHoomans",
            "native mod-options registration id")
        T.equal(createdName, "Project Hoomans",
            "native mod-options translated title")
        T.truthy(options:getOption("showNameplateDebug"),
            "nameplate debug overlay missing from native options")
        T.truthy(options:getOption("showCampDebug"),
            "camp facility overlay missing from native options")
        T.truthy(options:getOption("debugShowAnimation"),
            "animation detail missing from native options")
        T.truthy(options:getOption("storageTransactionLogging"),
            "storage transaction logging missing from native options")

        options:getOption("showNameplateDebug").value = true
        options:apply()
        T.equal(PNC.Nameplates.Settings.showNameplateDebug, true,
            "native settings did not apply nameplate debug overlay")
        T.equal(writes.showNameplateDebug, true,
            "native settings did not persist nameplate debug overlay")
        options:getOption("storageTransactionLogging").value = true
        options:apply()
        T.equal(PNC.Nameplates.Settings.storageTransactionLogging, true,
            "storage transaction logging setting did not apply")
        T.equal(writes.storageTransactionLogging, true,
            "storage transaction logging setting did not persist")
        T.equal(PNC.Settings.Open(), options,
            "compatibility settings surface")
    end)

    T.test("input_presentation_parity", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "client" },
            { "ProjectHoomans", "shared" },
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "common_client" },
        })

        local now = 5000
        getTimeInMillis = function() return now end
        getTimestampMs = function() return now end
        getText = function(key) return key end
        getGameTime = function()
            return { getWorldAgeHours = function() return 48 end }
        end

        local spoken = {}
        local player = {
            getUsername = function() return "player-one" end,
            getDisplayName = function() return "Alex Survivor" end,
            Say = function(_, text) spoken[#spoken + 1] = text end,
            isFemale = function() return false end,
            getDescriptor = function()
                return {
                    isFemale = function() return false end,
                    getVoicePrefix = function() return "VoiceMale" end,
                    getVoiceType = function() return 1 end,
                    getVoicePitch = function() return 1.0 end,
                }
            end,
        }
        getSpecificPlayer = function() return player end
        getPlayer = function() return player end
        Events = {
            OnTick = { Add = function() end },
            OnKeyPressed = { Add = function() end },
        }

        -- ============================================================================
        -- 1. InlineChat -> semantic submission -> same context/scene +
        -- 2. Typed / fuzzy / clicked affordance equivalence
        -- ============================================================================
        do
            local submittedCalls = {}
            local closedReasons = {}
            local decidedIRs = {}

            PsychopatzCore = {
                Conversation = {
                    Text = {
                        Resolve = function(spec, fallback)
                            return (type(spec) == "table" and spec.fallback) or fallback or ""
                        end,
                    },
                    CreateHeadless = function(def)
                        return {
                            spec = def,
                            session = {
                                conversationID = "conv-parity-1",
                                characterUUID = "player-uuid",
                                semanticSuggestionReceipts = {},
                            },
                            isConversationInteractive = function() return true end,
                            close = function(self, reason)
                                self.closed = true
                                closedReasons[#closedReasons + 1] = reason
                            end,
                        }
                    end,
                },
                UI = {},
            }
            PsychopatzConversationMsgInput = {
                new = function() return {} end,
            }
            package.loaded["PsychopatzCore/Input/PsychopatzKeybinds"] = {}
            package.loaded["PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationMsgInput"] =
                PsychopatzConversationMsgInput
            package.loaded["PNC/Commands/PNC_CompanionTargetResolver"] = {
                NormalizeMode = function(m) return m or "nearest" end,
                NormalizeScope = function(s) return s or "colonists" end,
                BuildConversationEntry = function(c) return c end,
            }
            package.loaded["PNC/ConvoEngine/RuntimeFacade"] = {}

            local function makeRouter()
                local router = { state = { sequence = 4 } }
                function router:Preview(value, context)
                    local lower = string.lower(tostring(value or ""))
                    if lower == "follow me" then
                        return {
                            accepted = true,
                            ir = {
                                intent = "COMMAND",
                                subject = "follow",
                                action = "FOLLOW_PLAYER",
                                normalizedText = "follow me",
                            },
                            decision = self:Decide({
                                intent = "COMMAND",
                                subject = "follow",
                                action = "FOLLOW_PLAYER",
                            }, context),
                            state = self.state,
                            sequence = self.state.sequence,
                        }
                    end
                    return {
                        accepted = true,
                        ir = {
                            intent = "UNKNOWN",
                            subject = nil,
                            action = nil,
                            normalizedText = lower,
                        },
                        decision = { route = "llm_fallback", branch = "LLM_FALLBACK" },
                        state = self.state,
                        sequence = self.state.sequence,
                    }
                end
                function router:Decide(ir)
                    decidedIRs[#decidedIRs + 1] = ir
                    if ir and ir.action == "FOLLOW_PLAYER" then
                        return {
                            route = "deterministic",
                            branch = "COMMAND_FOLLOW",
                            action = "FOLLOW_PLAYER",
                        }
                    end
                    if ir and ir.intent == "FAREWELL" then
                        return {
                            route = "deterministic",
                            branch = "FAREWELL_ACKNOWLEDGED",
                            closeConversation = true,
                        }
                    end
                    return { route = "llm_fallback", branch = "LLM_FALLBACK" }
                end
                return router
            end

            local sharedRouter = makeRouter()
            local auditEvents = {}

            PNC = {
                Core = { Now = function() return now end },
                CompanionTargetResolver = package.loaded["PNC/Commands/PNC_CompanionTargetResolver"],
                Conversation = {
                    BuildDefinition = function(entry, p)
                        return {
                            npcID = entry.id,
                            context = {
                                entry = entry,
                                player = p,
                                npcName = entry.name,
                                sceneID = "scene-parity-1",
                            },
                        }
                    end,
                },                ConvoEngine = {
                    DialogueInput = {
                        MAX_INPUT_LENGTH = 4000,
                        Submit = function(view, value, part)
                            submittedCalls[#submittedCalls + 1] = { view = view, value = value, part = part }
                            return PNC.ConvoEngine.DialogueInput.Internal.SubmitSingle(view, value, part)
                        end,
                        Internal = {
                            Now = function() return now end,
                            Interactive = function() return true end,
                            RouterFor = function() return sharedRouter end,
                            ShallowContext = function(view)
                                return view and view.spec and view.spec.context or {}
                            end,
                            audit = function(name, data)
                                auditEvents[#auditEvents + 1] = { name = name, data = data }
                            end,
                            attachInteractionEnvelope = function() end,
                            ParseTurn = nil,
                            Recover = function(ir)
                                if ir and ir.normalizedText == "folow me" then
                                    return {
                                        intent = "COMMAND",
                                        subject = "follow",
                                        action = "FOLLOW_PLAYER",
                                        normalizedText = "follow me",
                                        confidence = 0.85,
                                        provenance = { pattern = "fuzzy_follow" },
                                    }
                                end
                                return nil
                            end,
                            Suggestions = {
                                FrameToIR = function(frame)
                                    return {
                                        intent = frame.intent or "COMMAND",
                                        subject = frame.subject or "follow",
                                        action = frame.action or "FOLLOW_PLAYER",
                                        normalizedText = "follow me",
                                    }
                                end,
                                CheckFrame = function() return true end,
                                ResolveFrameText = function(frame) return frame.utterance or "" end,
                            },
                            CommitSingleSubmission = function(view, prepared, interpretation)
                                view.lastSemanticDialogueResult = interpretation.preview
                                return true, "committed"
                            end,
                        },
                    },
                },
            }

            T.load("ProjectHoomans", "client", "PNC/Conversation/InlineChat/PNC_InlineChatConfig.lua")
            T.load("ProjectHoomans", "client", "PNC/Conversation/InlineChat/PNC_InlineChat.lua")
            T.load("ProjectHoomans", "client", "PNC/Conversation/InlineChat/PNC_InlineChatDiagnostics.lua")
            T.load("ProjectHoomans", "client", "PNC/Conversation/InlineChat/PNC_InlineChatTargets.lua")
            T.load("ProjectHoomans", "client", "PNC/Conversation/InlineChat/PNC_InlineChatHosts.lua")
            T.load("ProjectHoomans", "client", "PNC/Conversation/InlineChat/PNC_InlineChatSession.lua")
            T.load("ProjectHoomans", "client", "PNC/Conversation/InlineChat/PNC_InlineChatOpen.lua")
            package.loaded["PNC/ConvoEngine/Dialogue/Input_Lifecycle_Submission_Single_Commit"] = true
            T.load("ProjectHoomans", "client", "PNC/ConvoEngine/Dialogue/Input_Lifecycle_Submission_Single.lua")

            local InlineChat = PNC.Conversation.InlineChat
            local headlessHost = InlineChat.Internal.Hosts.Build({ id = "npc-1", name = "Mara Stone" }, player)
            T.truthy(headlessHost ~= nil, "InlineChat builds headless host")
            T.equal(headlessHost.inlineChat, true, "InlineChat host marked inlineChat")
            T.equal(headlessHost.spec.context.sceneID, "scene-parity-1", "InlineChat host preserves sceneID context")

            -- Full UI view sharing the same spec/context/router
            local fullView = {
                spec = headlessHost.spec,
                session = {
                    conversationID = "conv-parity-1",
                    characterUUID = "player-uuid",
                    semanticSuggestionReceipts = {},
                },
            }

            -- Typed via InlineChat.Submit
            local okInline = InlineChat.Submit(headlessHost, "follow me")
            T.equal(okInline, true, "InlineChat.Submit accepts typed semantic input")
            T.equal(#submittedCalls, 1, "InlineChat.Submit delegates to ConvoEngine.DialogueInput.Submit")

            -- Typed via Full UI
            local okFull = PNC.ConvoEngine.DialogueInput.Submit(fullView, "follow me")
            T.equal(okFull, true, "Full UI Submit accepts identical typed input")

            -- Fuzzy/typo text via Full UI
            local okFuzzy = PNC.ConvoEngine.DialogueInput.Submit(fullView, "folow me")
            T.equal(okFuzzy, true, "Fuzzy/typo text recovers cleanly")

            -- Clicked affordance semanticFrame via InlineChat
            local okClicked = InlineChat.Submit(headlessHost, "Follow me", {
                semanticFrame = {
                    kind = "semantic_click_frame",
                    requestRevision = 4,
                    candidateID = "cand-follow-1",
                    intent = "COMMAND",
                    subject = "follow",
                    action = "FOLLOW_PLAYER",
                    utterance = "Follow me",
                },
            })
            T.equal(okClicked, true, "Clicked affordance semanticFrame accepted")

            -- Verify all 4 converged onto the exact same canonical semantic meaning/action
            local inlineRes = headlessHost.lastSemanticDialogueResult
            local fullRes = fullView.lastSemanticDialogueResult
            T.equal(inlineRes.ir.intent, "COMMAND", "InlineChat typed intent matches")
            T.equal(inlineRes.ir.action, "FOLLOW_PLAYER", "InlineChat typed action matches")
            T.equal(inlineRes.decision.branch, "COMMAND_FOLLOW", "InlineChat typed branch matches")
            T.equal(fullRes.ir.action, "FOLLOW_PLAYER", "Full UI / fuzzy action matches")
            T.equal(fullRes.decision.branch, "COMMAND_FOLLOW", "Full UI / fuzzy branch matches")
            T.equal(#decidedIRs >= 3, true, "Typed, fuzzy, and clicked all routed through router:Decide")

            -- Verify InlineChat closes on semantic_farewell
            headlessHost.lastSemanticDialogueResult = nil
            local farewellRouter = {
                state = { sequence = 5 },
                Preview = function(self, _, context)
                    local ir = { intent = "FAREWELL", subject = "farewell" }
                    return {
                        accepted = true,
                        ir = ir,
                        decision = self:Decide(ir, context),
                        state = self.state,
                        sequence = 5,
                    }
                end,
                Decide = function()
                    return {
                        route = "deterministic",
                        branch = "FAREWELL_ACKNOWLEDGED",
                        closeConversation = true,
                    }
                end,
            }
            PNC.ConvoEngine.DialogueInput.Internal.RouterFor = function() return farewellRouter end
            InlineChat.State.hosts = { headlessHost }
            InlineChat.State.host = headlessHost
            local okFarewell = InlineChat.Submit(headlessHost, "goodbye")
            T.equal(okFarewell, true, "InlineChat.Submit accepts farewell")
            T.equal(closedReasons[#closedReasons], "semantic_farewell",
                "InlineChat.Submit closes with semantic_farewell on FAREWELL_ACKNOWLEDGED")
        end

        -- ============================================================================
        -- 3. Group input & 2/3/4-actor role binding (player + NPCs & NPC-only)
        -- ============================================================================
        do
            local singleSubmitCount = 0
            local memberDispatches = {}

            PsychopatzCore = {
                Semantics = {
                    IR = { Clone = function(v) return v end },
                },
            }
            PNC = {
                Core = { Now = function() return now end },
                Conversation = {},
                ConvoEngine = {
                    DialogueInput = {
                        Internal = {},
                    },
                },
            }

            for name in pairs(package.loaded) do
                if string.find(name, "PNC/Conversation/PNC_ConversationGroup", 1, true) then
                    package.loaded[name] = nil
                end
            end
            local Group = T.load("ProjectHoomans", "client", "PNC/Conversation/PNC_ConversationGroup.lua")

            local function makeHost(id, name)
                return {
                    spec = {
                        npcID = id,
                        context = { npcName = name, npcFullName = name, playerName = "Alex" },
                    },
                    session = {
                        conversationID = "conv-" .. id,
                        characterUUID = "player-uuid",
                        queueMessage = function() end,
                    },
                    closed = false,
                }
            end

            local function makeGroupInput(decisionOverride)
                local input = { Internal = {} }
                input.Internal.SubmitSingle = function(primary, value)
                    singleSubmitCount = singleSubmitCount + 1
                    primary.lastSemanticDialogueResult = {
                        accepted = true,
                        ir = { intent = "SOCIAL", subject = "greeting", normalizedText = value, confidence = 0.9 },
                        decision = decisionOverride or { route = "deterministic", branch = "GREETING" },
                    }
                    return true, "committed"
                end
                input.Internal.RouterFor = function()
                    return {
                        ProcessIR = function(_, ir)
                            return {
                                accepted = true,
                                ir = ir,
                                decision = { route = "deterministic", branch = "GREETING" },
                            }
                        end,
                    }
                end
                input.Internal.ShallowContext = function(h) return h.spec.context end
                input.Internal.Now = function() return now end
                input.Internal.QueueDeterministicResponse = function(host, _, _, _, opts)
                    memberDispatches[#memberDispatches + 1] = opts.speakerID
                    return true
                end
                return input
            end

            -- 2-actor (player + 1 NPC), 3-actor (player + 2 NPCs), 4-actor (player + 3 NPCs)
            local h1 = makeHost("npc-1", "Alice Garner")
            local h2 = makeHost("npc-2", "Bob Garner")
            local h3 = makeHost("npc-3", "Charlie Garner")
            local e1 = { id = "npc-1", name = "Alice Garner" }
            local e2 = { id = "npc-2", name = "Bob Garner" }
            local e3 = { id = "npc-3", name = "Charlie Garner" }

            -- 2-actor (player + h1)
            singleSubmitCount = 0
            memberDispatches = {}
            local g2 = Group.Create(h1, { h1 }, { e1 }, player, { dialogueInput = makeGroupInput() })
            T.equal(#g2.members, 1, "2-actor group has 1 NPC member + player")
            local ok2 = g2:Submit("hello")
            T.equal(ok2, true, "2-actor group submit succeeds")
            T.equal(singleSubmitCount, 1, "2-actor group runs SubmitSingle exactly once")

            -- 3-actor (player + h1, h2) with addressed single speaker
            singleSubmitCount = 0
            memberDispatches = {}
            local g3 = Group.Create(h1, { h1, h2 }, { e1, e2 }, player, { dialogueInput = makeGroupInput() })
            T.equal(#g3.members, 2, "3-actor group has 2 NPC members + player")
            local ok3 = g3:Submit("Bob how are you")
            T.equal(ok3, true, "3-actor group submit succeeds")
            T.equal(singleSubmitCount, 1, "3-actor group runs SubmitSingle exactly once")
            T.equal(#memberDispatches, 1, "3-actor addressed turn dispatches ONE ordinary next speaker")
            T.equal(memberDispatches[1], "npc-2", "3-actor addressed turn binds Bob (npc-2)")

            -- 4-actor (player + h1, h2, h3) & NPC-only (player = nil, 3 NPCs)
            singleSubmitCount = 0
            memberDispatches = {}
            local g4 = Group.Create(h1, { h1, h2, h3 }, { e1, e2, e3 }, nil, { dialogueInput = makeGroupInput() })
            T.equal(#g4.members, 3, "NPC-only 3-NPC / 4-actor-cap group binds 3 members")
            local ok4 = g4:Submit("Charlie check the perimeter")
            T.equal(ok4, true, "4-actor/NPC-only group submit succeeds")
            T.equal(singleSubmitCount, 1, "4-actor group runs SubmitSingle exactly once")
            T.equal(#memberDispatches, 1, "4-actor addressed turn dispatches ONE ordinary next speaker")
            T.equal(memberDispatches[1], "npc-3", "4-actor addressed turn binds Charlie (npc-3)")

            -- Guard giftOffer and llm_fallback against fanout duplication
            memberDispatches = {}
            local gGift = Group.Create(h1, { h1, h2 }, { e1, e2 }, player, {
                dialogueInput = makeGroupInput({
                    route = "deterministic",
                    giftOffer = { item = "Base.Bandage", recipientID = "npc-1" },
                }),
            })
            gGift:Submit("take this bandage")
            T.equal(#memberDispatches, 0, "giftOffer is guarded from multi-member fanout")

            memberDispatches = {}
            local gLlm = Group.Create(h1, { h1, h2 }, { e1, e2 }, player, {
                dialogueInput = makeGroupInput({ route = "llm_fallback" }),
            })
            gLlm:Submit("tell me a story")
            T.equal(#memberDispatches, 0, "llm_fallback is guarded from multi-member fanout")
        end

        -- ============================================================================
        -- 4. Relationship-aware farewell close/handoff + SILENT_CLOSE_REASONS parity
        -- ============================================================================
        do
            local enqueued = {}
            local resolvedPools = {}
            local resolvedStyles = {}

            PsychopatzCore = {
                Conversation = {
                    Text = { Resolve = function(s, f) return (type(s) == "table" and s.fallback) or f or "" end },
                    SocialFlavorClient = {
                        Enqueue = function(payload)
                            enqueued[#enqueued + 1] = payload
                            return true, "queued"
                        end,
                    },
                },
            }
            package.loaded["PsychopatzCore/Conversation/PsychopatzSocialFlavorClient"] =
                PsychopatzCore.Conversation.SocialFlavorClient
            package.loaded["PNC/Audio/PNC_PlayerSpeech"] = { Speak = function() return true end }
            package.loaded["PNC/ConvoEngine/Interaction/Lifecycle"] = {}
            package.loaded["PNC/Conversation/PNC_SemanticInteractionPresentationRegistry"] = {
                Remember = function() end,
            }
            package.loaded["PNC/ConvoEngine/Dialogue/RealizationAuthority"] = {
                Resolve = function(req)
                    resolvedPools[#resolvedPools + 1] = req.poolID
                    resolvedStyles[#resolvedStyles + 1] = req.context and req.context.socialStyle
                    return {
                        responsePlanID = req.responsePlanID,
                        realizationFamily = req.realizationFamily,
                        realizationID = "farewell.depart.1",
                        semanticAct = "FAREWELL",
                        topic = req.topic,
                        fallback = "Stay safe.",
                    }
                end,
            }
            package.loaded["PNC/ConvoEngine/SpeechRealization"] = {}

            PNC = {
                Core = { Now = function() return now end },
                ConvoEngine = {
                    RealizationAuthority = package.loaded["PNC/ConvoEngine/Dialogue/RealizationAuthority"],
                },
                Conversation = { InlineChat = { State = {}, Internal = { Config = {}, Diagnostics = {}, Targets = {} } } },
                Network = {
                    ClientState = {
                        playerContext = { characterUUID = "player-uuid" },
                        conversationRelationships = {},
                    },
                },
                NPCIdentityPresentation = { GetName = function(v) return v.name or v.id end },
                PlayerSpeech = package.loaded["PNC/Audio/PNC_PlayerSpeech"],
            }

            local Farewell = T.load("ProjectHoomans", "client", "PNC/Conversation/PNC_ConversationFarewell.lua")
            Farewell.RollChance = function() return true end

            local silentReasons = {
                "danger", "npc_unavailable", "nameplate_fallback", "lifecycle_error",
                "replaced", "headless_closed", "conversation_opened", "conversation_handoff",
                "retargeted", "message_submitted", "conversation_interrupted",
                "bridge_disabled", "semantic_farewell", "inline_silent_close",
                "inline_group_silent_close",
            }
            for _, reason in ipairs(silentReasons) do
                local ok, res = Farewell.Schedule(
                    { npcID = "npc-silent", context = { player = player, npcName = "Mara" } },
                    { npcID = "npc-silent" },
                    reason
                )
                T.equal(ok, false, "SILENT_CLOSE_REASON rejected by Farewell: " .. reason)
                T.equal(res, "ineligible_close", "Rejected as ineligible_close: " .. reason)
            end

            -- Relationship-aware ordinary close: family -> friendly, hostile -> withdrawn
            Farewell.Reset()
            local okFam, resFam = Farewell.Schedule(
                {
                    npcID = "npc-fam",
                    context = {
                        player = player,
                        npcName = "Mara Stone",
                        entry = { id = "npc-fam", snapshot = { name = "Mara Stone" }, record = { generation = { relationshipKind = "sister" } } },
                    },
                },
                { npcID = "npc-fam", token = "t1" },
                "user_closed"
            )
            T.equal(okFam, true, "Family ordinary close schedules farewell")
            T.equal(resFam, "scheduled", "Family farewell scheduled")
            T.equal(resolvedPools[1], "semantic.social.farewell.depart", "Resolves through canonical social.farewell.depart")
            T.equal(resolvedStyles[1], "friendly", "Family farewell uses friendly socialStyle")

            Farewell.Reset()
            local okHostile = Farewell.Schedule(
                {
                    npcID = "npc-hostile",
                    context = {
                        player = player,
                        npcName = "Vex",
                        conversationRelationshipID = "Hostile",
                        tacticalClass = "hostile",
                    },
                },
                { npcID = "npc-hostile", token = "t2" },
                "closed"
            )
            T.equal(okHostile, true, "Hostile ordinary close schedules farewell")
            T.equal(resolvedStyles[#resolvedStyles], "withdrawn", "Hostile farewell uses withdrawn socialStyle")
        end

        -- ============================================================================
        -- 5. Observer-only transient Beat vs addressed interactive Scene +
        --    sceneID/threadID + TTS/VoiceGateway + PBrainZ optional fallback boundary
        -- ============================================================================
        do
            local receivedPayloads = {}
            local publishedVoicePackets = {}

            PNC = {
                SemanticSpeechPresentation = {
                    Receive = function(payload)
                        receivedPayloads[#receivedPayloads + 1] = payload
                        return true, "received"
                    end,
                },
                SemanticSpeechPresentationInternal = {
                    Clean = function(v, fb)
                        v = tostring(v or "")
                        return v ~= "" and v or fb
                    end,
                    FirstBoolean = function(a, b)
                        if a ~= nil then return a == true end
                        return b == true
                    end,
                    PlayerUUID = function() return "player-uuid" end,
                },
                Registry = {
                    GetLiveZombie = function()
                        return {
                            isFemale = function() return true end,
                            getModData = function() return { PNC_UUID = "npc-1" } end,
                        }
                    end,
                },
                Network = { ClientState = { snapshots = {} } },
                NPCVoice = {
                    GetProfile = function() return { prefix = "VoiceFemale", voiceType = 0, pitch = 1.0 } end,
                },
                PlayerVoice = {
                    GetProfile = function() return nil end,
                },
                ConvoEngine = {
                    DialoguePolicy = {
                        ResponseTemplates = {
                            ASK_CLARIFICATION = "What did you mean by that?",
                        },
                    },
                    DialogueInput = { Internal = {} },
                    DialogueInputTrace = { RecordTurn = function() return true end },
                },
            }

            PsychopatzCore = {
                Conversation = {
                    instance = {
                        spec = { context = { sceneID = "scene-42", entry = { id = "npc-1" } } },
                        session = { conversationID = "scene-42" },
                    },
                },
                Audio = { IsPlayerSpeechEnabled = function() return false end },
                Bridge = {
                    lifecycle = "READY",
                    RegisterPacketChannel = function() return true end,
                    SetPacketSnapshot = function() return true end,
                    PublishPacket = function(_, _, pkt)
                        publishedVoicePackets[#publishedVoicePackets + 1] = pkt
                        return true, #publishedVoicePackets
                    end,
                    RegisterCommand = function() return true end,
                },
            }

            local ReceivePayload = T.load(
                "ProjectHoomans",
                "client",
                "PNC/Conversation/PNC_SemanticSpeechPresentation_Receive_Payload.lua"
            )
            local ScenePresentation = T.load(
                "ProjectHoomans",
                "client",
                "PNC/Conversation/PNC_SemanticInteractionScenePresentation.lua"
            )

            -- Transient Beat: lane="beat", threadID present, sceneID nil
            local beatPayload = PNC.SemanticSpeechPresentationInternal.BuildReceivePayload({
                eventID = "evt-beat-1",
                npcID = "npc-1",
                family = "ambient",
                eventType = "ambient_beat",
                role = "colonist",
                relationshipState = "friendly",
                relationshipTier = "friend",
                active = false,
                speaker = { fullName = "Mara Stone" },
                context = { threadID = "thread-99" },
                ambientFlavor = { text = "Quiet out here.", lane = "beat", threadID = "thread-99" },
                sourceOverrides = {},
                presentationOverrides = {},
            })
            T.equal(beatPayload.lane, "beat", "Transient beat uses lane='beat'")
            T.equal(beatPayload.threadID, "thread-99", "Transient beat preserves threadID")
            T.equal(beatPayload.sceneID, nil, "Transient beat has nil sceneID")
            T.equal(beatPayload.priority, 35, "Transient beat uses beat priority 35")

            -- Observer-only Scene packet: non-interactive / presentation-only
            local okObs = ScenePresentation.Receive({
                kind = "semantic_scene_speech",
                sceneID = "scene-42",
                eventID = "evt-scene-obs",
                speakerID = "npc-1",
                text = "Watch the gate.",
                observerOnly = true,
                audienceRole = "observer",
                sceneHandoff = { waiting = true, sceneID = "scene-42" },
                responsePlan = { id = "plan-1" },
                interaction = { kind = "prompt" },
                offerIDs = { "offer-1" },
            })
            T.equal(okObs, true, "Observer-only scene packet accepted for presentation")
            local obsMsg = receivedPayloads[1]
            T.equal(obsMsg.lane, "scene", "Observer scene uses lane='scene'")
            T.equal(obsMsg.sceneID, "scene-42", "Observer scene preserves sceneID")
            T.equal(obsMsg.presentationState.conversationUI, false, "Observer scene disables conversationUI")
            T.equal(obsMsg.interaction, nil, "Observer scene strips interactive envelope")
            T.equal(obsMsg.offerIDs, nil, "Observer scene strips player offerIDs")
            T.equal(obsMsg.context.sceneHandoff, nil, "Observer scene strips sceneHandoff")

            -- Addressed recipient Scene packet: interactive state preserved
            local okRec = ScenePresentation.Receive({
                kind = "semantic_scene_speech",
                sceneID = "scene-42",
                eventID = "evt-scene-rec",
                speakerID = "npc-1",
                text = "Can you help me?",
                observerOnly = false,
                audienceRole = "recipient",
                sceneHandoff = { waiting = true, sceneID = "scene-42" },
                responsePlan = { id = "plan-2" },
                interaction = { kind = "prompt" },
                offerIDs = { "offer-2" },
            })
            T.equal(okRec, true, "Addressed recipient scene packet accepted")
            local recMsg = receivedPayloads[2]
            T.equal(recMsg.lane, "scene", "Addressed scene uses lane='scene'")
            T.equal(recMsg.sceneID, "scene-42", "Addressed scene preserves sceneID")
            T.equal(recMsg.presentationState.conversationUI, true, "Addressed scene enables conversationUI")
            T.truthy(recMsg.context.sceneHandoff ~= nil, "Addressed scene preserves sceneHandoff")
            T.truthy(recMsg.interaction ~= nil, "Addressed scene preserves interaction")

            -- VoiceGateway TTS routing with sceneID
            T.load("PsychopatzCore", "shared", "PsychopatzCore/Events/PC_EventBus.lua")
            T.load("PsychopatzCore", "shared", "PsychopatzCore/Voice/PsychopatzVoiceGateway.lua")
            T.load("ProjectHoomans", "client", "PNC/Integrations/PNC_VoiceGateway.lua")
            local Message = PsychopatzCore.Conversation.Message
            Message.Publish(Message.New({
                saveUUID = "save-1",
                conversationID = "scene-42",
                sequence = 1,
                speaker = "npc",
                speakerID = "npc-1",
                speakerName = "Mara Stone",
                speakerKind = "npc",
                npcUUID = "npc-1",
                text = "Can you help me?",
                source = { lane = "scene", sceneID = "scene-42", channel = "interaction_scene" },
            }))
            T.equal(#publishedVoicePackets, 1, "VoiceGateway publishes TTS packet for scene speech")
            T.equal(publishedVoicePackets[1].speech.priority, 80, "Scene TTS priority defaults to 80")

            -- PBrainZ strictly optional: absent -> deterministic ASK_CLARIFICATION
            local Fallback = T.load(
                "ProjectHoomans",
                "client",
                "PNC/ConvoEngine/Dialogue/Input_ProviderFallback.lua"
            )
            local view = { session = {} }
            local decision = { route = "llm_fallback", branch = "LLM_FALLBACK" }
            local context = { llmAvailable = false, llmEnabled = false }
            local options = {}
            local llmUsed = Fallback.SubmitProviderFallback(
                view, "blargle", nil, { ir = { normalizedText = "blargle" } }, decision, context, options
            )
            T.equal(llmUsed, false, "Absent PBrainZ does not submit LLM fallback")
            T.equal(decision.route, "deterministic", "Absent PBrainZ falls back to deterministic route")
            T.equal(decision.branch, "ASK_CLARIFICATION", "Absent PBrainZ falls back to ASK_CLARIFICATION")
            T.equal(decision.response, "What did you mean by that?", "Absent PBrainZ uses deterministic clarification text")
        end
    end)

    T.test("leader_loss_pipeline", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "client" },
            { "ProjectHoomans", "common_lua" },
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "common_client" },
        })

        -- ---------------------------------------------------------------------------
        -- This test drives the REAL client flavor pipeline (PsychopatzCore's
        -- arbitration queue) rather than a stub, because the risk it guards against is
        -- a queue-level interaction: several mourners from one faction share a flavor
        -- family, and a family cooldown would silently reduce the whole scene to a
        -- single voice.  Only the real queue proves otherwise.
        -- ---------------------------------------------------------------------------

        local now = 1000
        local tickHandlers = {}
        getTimeInMillis = function() return now end
        getCurrentSaveName = function() return "leader-loss-test" end
        getText = function(key) return key end
        Events = {
            OnTick = {
                Add = function(callback) tickHandlers[#tickHandlers + 1] = callback end,
            },
        }

        PsychopatzCore = { Conversation = {} }
        local EventBus = require "PsychopatzCore/Events/PC_EventBus"
        local Message = require "PsychopatzCore/Conversation/PsychopatzConversationMessage"
        local Client = require "PsychopatzCore/Conversation/PsychopatzSocialFlavorClient"

        local messages = {}
        EventBus.subscribe(Message.EVENT_TYPE, function(message)
            messages[#messages + 1] = message
        end, "leader-loss-message-test")

        PNC = { ConvoEngine = {} }
        require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic"
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Dialogue/ResponseCatalog.lua"
        )
        local Reactions = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Social/Reaction.lua"
        )
        require "PNC/Core/Social/PNC_SemanticSocialContext"
        local Const = PNC.ConvoEngine.SocialContextConstants

        -- ---------------------------------------------------------------------------
        -- Enqueue three mourners exactly as the server emitter's packets arrive.
        -- ---------------------------------------------------------------------------

        local function mournerPacket(npcID, grief, succession)
            require("tests.dialogue_test_loader").loadAll()
            local eventID = "leader_loss:F1:1000:" .. npcID
            local semantic = Reactions.Resolve({
                eventType = "witnessed_leader_death",
                eventID = eventID,
                npcID = npcID,
                act = "REACT",
                context = {
                    eventType = "witnessed_leader_death",
                    eventRef = eventID,
                    leaderGrief = grief,
                    leaderSuccession = succession,
                    leaderDied = true,
                    leaderName = "Mara",
                    successorName = "Rook",
                    factRefs = { eventID },
                    semanticEventFacts = {
                        [eventID] = {
                            eventRef = eventID,
                            authoritative = true,
                            disclosure = "player",
                            summary = "the settlement leader died",
                            deceasedName = "Mara",
                            successorName = "Rook",
                        },
                    },
                },
            })
            T.truthy(semantic and semantic.fallback,
                "leader-loss packet has selected Dialogue Content text")
            return {
                eventID = eventID,
                eventType = "witnessed_leader_death",
                family = "semantic.leader_loss.reaction",
                text = semantic.fallback,
                semanticOwned = true,
                poolID = semantic.realizationFamily,
                responsePlanID = semantic.responsePlanID,
                realizationFamily = semantic.realizationFamily,
                realizationID = semantic.realizationID,
                offerIDs = semantic.offerIDs,
                priority = Const.LEADER_DEATH_PRIORITY,
                weight = Const.LEADER_DEATH_WEIGHT,
                llmEligible = false,
                memoryEligible = true,
                npcID = npcID,
                npcType = grief,
                socialRole = grief,
                relationshipState = grief,
                relationshipTier = "reserved",
                mergeKey = npcID .. ":semantic.leader_loss.reaction",
                cooldowns = {
                    familyMs = 0,
                    speakerMs = Const.LEADER_DEATH_COOLDOWN_MS,
                    ambientMs = 0,
                    mergeWindowMs = 5000,
                },
                ttlMs = Const.LEADER_DEATH_TTL_MS,
                holdMs = Const.LEADER_DEATH_HOLD_MS,
                context = {
                    eventType = "witnessed_leader_death",
                    eventRef = eventID,
                    eventID = eventID,
                    leaderGrief = grief,
                    leaderSuccession = succession,
                    leaderDied = true,
                    leaderName = "Mara",
                    successorName = "Rook",
                },
                source = {
                    kind = "semantic_speech",
                    channel = "succession",
                    eventType = "witnessed_leader_death",
                    contextEligible = true,
                },
            }
        end

        local speakerIDs = { "npc-mate", "npc-friend", "npc-colonist" }
        local griefs = { "devoted", "close", "colonist" }
        local accepted = 0
        local i
        for i = 1, #speakerIDs do
            local ok = Client.Enqueue(mournerPacket(
                speakerIDs[i], griefs[i], Const.Succession.PROMOTED))
            if ok == true then accepted = accepted + 1 end
        end
        T.equal(accepted, #speakerIDs,
            "every mourner is admitted to the real queue, not just the first")

        local snapshot = Client.GetQueueSnapshot()
        T.equal(#snapshot, #speakerIDs,
            "all mourners are queued together")

        -- Deliver them one at a time, advancing past each hold window.
        local delivered = 0
        for i = 1, #speakerIDs do
            local ok = Client.Pump(now)
            if ok == true then delivered = delivered + 1 end
            -- The next voice waits out the previous line's hold window.
            now = now + (Const.LEADER_DEATH_HOLD_MS or 4500) + 100
        end
        T.equal(delivered, #speakerIDs,
            "each mourner is delivered in sequence, got " .. tostring(delivered))
        T.equal(#messages, #speakerIDs,
            "the scene produced one message per mourner")

        -- The three lines must actually differ, and each must resolve to authored
        -- text rather than a raw key.
        local seen = {}
        for i = 1, #messages do
            local text = messages[i].text
            T.truthy(text and text ~= "", "mourner " .. tostring(i) .. " has text")
            T.falsy(string.find(text, "social." .. "witnessed_leader_death", 1, true),
                "no raw flavor key leaks into mourner " .. tostring(i))
            T.falsy(string.find(text, "{leaderName}", 1, true),
                "the leader name is substituted in mourner " .. tostring(i))
            T.falsy(string.find(text, "{", 1, true),
                "no unresolved token in mourner " .. tostring(i) .. ": " .. text)
            seen[text] = true
        end
        local distinct = 0
        for _ in pairs(seen) do distinct = distinct + 1 end
        T.equal(distinct, #speakerIDs,
            "the mourners say different things rather than one repeated line")

        -- ---------------------------------------------------------------------------
        -- A single mourner must not be able to repeat inside its speaker cooldown.
        -- ---------------------------------------------------------------------------

        messages = {}
        local before = #messages
        local repeatEventID = "leader_loss:F1:1000:npc-mate:repeat"
        local repeatSemantic = Reactions.Resolve({
            eventType = "witnessed_leader_death",
            eventID = repeatEventID,
            npcID = "npc-mate",
            act = "REACT",
            context = {
                eventType = "witnessed_leader_death",
                eventRef = repeatEventID,
                leaderGrief = "devoted",
                leaderDied = true,
                factRefs = { repeatEventID },
                semanticEventFacts = {
                    [repeatEventID] = {
                        eventRef = repeatEventID,
                        authoritative = true,
                        disclosure = "player",
                        summary = "the settlement leader died",
                    },
                },
            },
        })
        local readmitted = Client.Enqueue({
            eventID = repeatEventID,
            family = "semantic.leader_loss.reaction",
            text = repeatSemantic.fallback,
            semanticOwned = true,
            priority = Const.LEADER_DEATH_PRIORITY,
            npcID = "npc-mate",
            speakerID = "npc-mate",
            mergeKey = "npc-mate:semantic.leader_loss.reaction",
            cooldowns = { familyMs = 0, speakerMs = 60000, ambientMs = 0 },
            context = {
                eventType = "witnessed_leader_death",
                eventRef = repeatEventID,
                leaderGrief = "devoted",
                leaderDied = true,
            },
            source = { kind = "client_flavor", eventType = "witnessed_leader_death" },
        })
        T.falsy(readmitted,
            "the same mourner cannot replay its line inside the speaker cooldown")
        T.equal(#messages, before, "the repeat produced no message")

        return true
    end)

    T.test("live_body_lost", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local SHARED = T.path("ProjectHoomans", "shared", "")
        local BODY_ROOT = SHARED .. "PNC/Core/Presence/PNC_BodyLifecycle/"

        local records = {}
        local nowMs = 2000

        PNC = {
            Core = {
                Now = function() return nowMs end,
                GenerateID = function(prefix) return prefix .. "_1" end,
                IsAuthority = function() return true end,
                LogInfo = function() end,
                LogWarn = function() end,
                LogDebug = function() end,
                IsManagedNPCBody = function() return false end,
            },
            Const = {
                PRESENCE_LIVE = "live",
                PRESENCE_ABSTRACT = "abstract",
                PRESENCE_CORPSE = "corpse",
                ORDER_FOLLOW = "follow",
                MATERIALIZE_DISTANCE = 28,
                ABSTRACT_DISTANCE = 40,
                BODY_TAG_VERSION = 1,
                BODY_LOST_GRACE_MS = 400,
                HUSK_LEDGER_MATCH_RADIUS = 2.0,
            },
            BehaviorCommon = {},
            Presence = {
                Internal = {
                    FindNearestPlayer = function()
                        return { distSq = 100 }
                    end,
                },
            },
        }

        PNC.Registry = {
            LiveByID = {},
            EnsureLoaded = function() end,
            MarkDirty = function() end,
            Get = function(id) return records[tostring(id)] end,
            GetLiveZombie = function(id)
                return PNC.Registry.LiveByID[tostring(id)]
            end,
            ForEach = function(callback)
                local _, record
                for _, record in pairs(records) do
                    callback(record)
                end
            end,
        }

        getCell = function()
            return {
                getZombieList = function()
                    return { size = function() return 0 end }
                end,
            }
        end

        getGameTime = function()
            return {
                getWorldAgeHours = function() return 100 end,
            }
        end

        local function makeBody(id, outfitId, attached)
            local body
            body = {
                current = attached and { x = 0, y = 0, z = 0 } or nil,
                modData = {
                    PNC_UUID = id,
                    PNC_BodyKind = "live",
                    PNC_BodyLease = "body_1",
                    PNC_NPC = true,
                },
                getModData = function() return body.modData end,
                getPersistentOutfitID = function() return outfitId end,
                persistentId = id == "npc_lost" and 901 or nil,
                getX = function() return 12.5 end,
                getY = function() return 34.5 end,
                getZ = function() return 0 end,
                getCurrentSquare = function() return body.current end,
                removeFromWorld = function(self) self.removedFromWorld = true end,
                removeFromSquare = function(self)
                    self.removedFromSquare = true
                    self.current = nil
                end,
            }
            return body
        end

        local function makeRecord(id)
            local record = {
                id = id,
                alive = true,
                x = 10,
                y = 20,
                z = 0,
                presenceState = "live",
                presenceRevision = 1,
                runtime = { bodyLease = "body_1" },
            }
            records[id] = record
            return record
        end

        T.load(BODY_ROOT .. "PNC_BodyLifecycle_State.lua")
        T.load(BODY_ROOT .. "PNC_BodyLifecycle_World.lua")
        T.load(BODY_ROOT .. "PNC_BodyLifecycle_HuskLedger.lua")
        T.load(BODY_ROOT .. "PNC_BodyLifecycle_LiveBodies.lua")
        T.load(SHARED .. "PNC/Core/Behaviors/PNC_Behavior_Common.lua")
        T.load(SHARED .. "PNC/Core/Presence/PNC_Presence/PNC_Presence_Decisions.lua")

        local Lifecycle = PNC.BodyLifecycle
        local Internal = Lifecycle.Internal
        local Presence = PNC.Presence

        -- 1. Attachment detection is what distinguishes a live shell from a body the
        -- engine already virtualized away.
        local attachedRecord = makeRecord("npc_attached")
        local attachedBody = makeBody("npc_attached", 42, true)
        PNC.Registry.LiveByID.npc_attached = attachedBody
        T.falsy(Lifecycle.IsRecordBodyLost(attachedRecord),
            "attached live shell was reported as lost")
        T.truthy(Internal.isBodyAttached(attachedBody), "attached body read as detached")
        T.falsy(Internal.isBodyDetached(attachedBody), "attached body read as removed")

        -- A transient square-less frame (engine cull, teleport in progress) must not
        -- abstract the record or arm a reap; only a persistent loss may.
        local function assertLost(record, label)
            T.falsy(Lifecycle.IsRecordBodyLost(record),
                label .. ": lost on the first square-less frame")
            nowMs = nowMs + 500
            T.truthy(Lifecycle.IsRecordBodyLost(record), label)
        end

        local lostRecord = makeRecord("npc_lost")
        local lostBody = makeBody("npc_lost", 42, false)
        PNC.Registry.LiveByID.npc_lost = lostBody
        assertLost(lostRecord, "virtualized live shell was not reported as lost")
        T.falsy(Internal.isBodyAttached(lostBody), "virtualized body read as attached")

        -- An attached body clears the pending loss so a recovered shell cannot be
        -- abstracted by a stale grace window.
        nowMs = nowMs + 500
        T.falsy(Lifecycle.IsRecordBodyLost(attachedRecord), "attached shell read as lost")
        T.equal(attachedRecord.runtime.bodyLostSince, nil,
            "attachment did not clear the pending loss marker")

        local orphanRecord = makeRecord("npc_orphan")
        assertLost(orphanRecord,
            "record without a live body handle was not reported as lost")

        local passengerRecord = makeRecord("npc_passenger")
        passengerRecord.runtime.vehiclePassenger = { active = true }
        T.falsy(Lifecycle.IsRecordBodyLost(passengerRecord),
            "vehicle passenger without a body was reported as lost")

        -- 2. Presence must release a record whose shell is gone even when forceLive or
        -- a combat target would otherwise keep it embodied.
        local forceLiveLost = makeRecord("npc_force_live_lost")
        forceLiveLost.runtime.forceLive = true
        forceLiveLost.runtime.bodyLease = nil
        PNC.Registry.LiveByID.npc_force_live_lost = nil
        T.equal(Presence.ShouldAbstract(forceLiveLost), true,
            "lost shell did not override forceLive")

        local forceLiveAttached = makeRecord("npc_force_live_attached")
        forceLiveAttached.runtime.forceLive = true
        PNC.Registry.LiveByID.npc_force_live_attached =
            makeBody("npc_force_live_attached", 42, true)
        T.equal(Presence.ShouldAbstract(forceLiveAttached), false,
            "forceLive protection was lost for an attached shell")

        local targetLost = makeRecord("npc_target_lost")
        targetLost.runtime.target = { kind = "zombie", zombieId = 7 }
        assertLost(targetLost, "lost shell was not detected against a combat target")
        T.equal(Presence.ShouldAbstract(targetLost), true,
            "lost shell did not override a combat target")

        local targetAttached = makeRecord("npc_target_attached")
        targetAttached.runtime.target = { kind = "zombie", zombieId = 7 }
        PNC.Registry.LiveByID.npc_target_attached =
            makeBody("npc_target_attached", 42, true)
        T.equal(Presence.ShouldAbstract(targetAttached), false,
            "combat target protection was lost for an attached shell")

        -- 3. Releasing a virtualized shell records the loss so the reaper can delete
        -- the body the population manager hands back.
        PNC.Registry.LiveByID.npc_lost = lostBody
        T.equal(Lifecycle.HuskLedgerCount(), 0, "ledger started dirty")
        Lifecycle.RemoveLiveBody(lostRecord, lostBody, "range_exit")
        T.equal(lostRecord.presenceState, "abstract", "lost shell was not abstracted")
        T.equal(lostRecord.runtime.bodyLease, nil, "lost shell kept its lease")
        T.equal(PNC.Registry.LiveByID.npc_lost, nil, "lost shell stayed registered")
        T.equal(Lifecycle.HuskLedgerCount(), 1,
            "virtualized shell was not recorded in the husk ledger")
        local lossEntry = Lifecycle.FindHuskEntry(makeBody("npc_lost", 42, true))
        T.truthy(lossEntry, "recorded loss was not matchable by identity")
        T.near(lossEntry.x, 12.5, 0.001, "recorded loss x")
        T.near(lossEntry.y, 34.5, 0.001, "recorded loss y")

        -- 4. A handle the record no longer leases must never be removed: the engine
        -- recycles removed IsoZombie objects, so a stale reference can point at an
        -- unrelated body.
        local staleRecord = makeRecord("npc_stale")
        staleRecord.runtime.bodyLease = "body_1"
        local staleBody = makeBody("someone_else", 42, true)
        PNC.Registry.LiveByID.npc_stale = nil
        Lifecycle.RemoveLiveBody(staleRecord, staleBody, "range_exit")
        T.falsy(staleBody.removedFromWorld, "stale handle was removed from the world")
        T.falsy(staleBody.removedFromSquare, "stale handle was removed from its square")
        T.equal(staleRecord.presenceState, "abstract",
            "stale handle left the record live")
        T.equal(Lifecycle.HuskLedgerCount(), 2,
            "stale handle loss was not recorded in the husk ledger")
    end)

    T.test("live_detach_restart_proof", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PNC = {
            Const = {
                PRESENCE_LIVE = "live",
                PRESENCE_ABSTRACT = "abstract",
                PRESENCE_CORPSE = "corpse",
                BODY_SHELL_OUTFIT = "PNCShellCarrier",
            },
            Core = {
                Now = function() return 1000 end,
                GenerateID = function(prefix) return prefix .. "_test" end,
            },
            BodyLifecycle = {
                Internal = {},
            },
        }

        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Presence/PNC_BodyLifecycle/"
                .. "PNC_BodyLifecycle_LiveBodies.lua"
        )

        local capture = PNC.BodyLifecycle.Internal.CaptureDetachedBodyHint
        T.truthy(capture, "detached live-body hint helper missing")

        -- Clean hosted-server shutdown may detach a live record before SaveAll. Even
        -- when the engine supplied no durable instance/population id, the save must
        -- retain that this record genuinely owned a live carrier.
        local record = {
            id = "npc_shutdown_live",
            alive = true,
            presenceState = "live",
            x = 8078.5,
            y = 11547.5,
            z = 1,
            runtime = {
                bodyLease = "body_saved_lease",
            },
        }
        local hint = capture(record)
        T.truthy(hint, "live detach without engine id lost its restart hint")
        T.equal(hint.wasLive, true,
            "live detach did not preserve saved-live ownership")
        T.equal(hint.lease, "body_saved_lease",
            "live detach lost the body lease")
        T.equal(hint.x, 8078.5, "live detach lost saved x")
        T.equal(hint.y, 11547.5, "live detach lost saved y")
        T.equal(hint.z, 1, "live detach lost saved z")

        -- With an engine identity available, the same contract retains both kinds of
        -- proof rather than choosing one or the other.
        record.liveBodyInstanceID = "6554001"
        record.liveBodyPopulationID = "pop_42"
        record.liveBodyOnlineID = 11961
        hint = capture(record)
        T.equal(hint.instanceID, "6554001",
            "live detach lost persistent outfit/body identity")
        T.equal(hint.populationId, "pop_42",
            "live detach lost population identity")
        T.equal(hint.onlineID, 11961,
            "live detach lost online id hint")
        T.equal(hint.wasLive, true,
            "engine identity capture cleared live ownership")

        -- A death/corpse transition is not restartable live-body evidence. Even if a
        -- previous weak live hint exists, capture must not leave wasLive=true.
        record.alive = false
        record.presenceState = "corpse"
        record.liveBodyInstanceID = nil
        record.liveBodyPopulationID = nil
        record.liveBodyOnlineID = nil
        record.runtime.bodyLease = nil
        record.runtime.lastLiveBodyInstanceID = nil
        record.runtime.lastLiveBodyPopulationID = nil
        record.runtime.lastLiveBodyOnlineID = nil
        record.runtime.lastLiveBodyLease = nil
        record.runtime.startupBodyHint = {
            wasLive = true,
            lease = "old_live_lease",
            x = record.x,
            y = record.y,
            z = record.z,
        }
        hint = capture(record)
        T.equal(hint.wasLive, false,
            "corpse detach inherited stale live-restart admission")

        local candidateSource = T.read(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Presence/PNC_BodyLifecycle/"
                .. "PNC_BodyLifecycle_Startup/"
                .. "PNC_BodyLifecycle_Startup_LateStream_Candidates.lua"
        )
        T.contains(
            candidateSource,
            "and tonumber(hint.x) ~= nil",
            "late-stream admission still requires only engine ids"
        )
        T.contains(
            candidateSource,
            'and tostring(hint.lease or "") ~= ""',
            "late-stream admission lost lease proof"
        )
    end)

    T.test("live_shell_identity_token", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "shared" } })

        local ROOT = T.path(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Presence/PNC_BodyLifecycle/"
        )

        local function makeItem(id)
            local data = {}
            return {
                id = id,
                getFullType = function() return "Base.IDcard" end,
                getModData = function() return data end,
                setName = function(self, name) self.name = name end,
            }
        end

        local items = {}
        local itemList = {
            size = function() return #items end,
            get = function(_, index) return items[index + 1] end,
        }
        local container = {
            getItems = function() return itemList end,
            AddItem = function(_, item)
                items[#items + 1] = item
                return item
            end,
            Remove = function(_, item)
                for index = #items, 1, -1 do
                    if items[index] == item then
                        table.remove(items, index)
                        return
                    end
                end
            end,
        }
        local body = {
            getInventory = function() return container end,
        }

        PNC = {
            Core = {
                IsAuthority = function() return true end,
            },
            BodyLifecycle = { Internal = {} },
            Equipment = {
                CreateItem = function()
                    return makeItem("created")
                end,
            },
        }

        T.load(ROOT .. "PNC_BodyLifecycle_LiveShellToken.lua")

        local Lifecycle = PNC.BodyLifecycle
        local record = {
            id = "npc_token_test",
            name = "Token Test",
        }

        local token, created, reason =
            Lifecycle.EnsureLiveShellIdentityToken(record, body)
        T.truthy(token, "live-shell token was not created")
        T.truthy(created, "new live-shell token was not reported as created")
        T.equal(reason, "created", "new token reason")
        T.equal(#items, 1, "new token count")
        T.equal(token:getModData().PNC_LiveShellToken, true,
            "live-shell token marker")
        T.equal(token:getModData().PNC_LiveShellTokenVersion, 1,
            "live-shell token version")
        T.equal(token:getModData().PNC_LiveShellTokenNPCId, record.id,
            "live-shell token npc id")

        local found, foundReason = Lifecycle.GetLiveShellTokenNPCId(body)
        T.equal(found, record.id, "exact live-shell token was not readable")
        T.equal(foundReason, "live_shell_token", "exact token read reason")

        local same, recreated, sameReason =
            Lifecycle.EnsureLiveShellIdentityToken(record, body)
        T.equal(same, token, "existing live-shell token was replaced")
        T.falsy(recreated, "existing live-shell token reported as created")
        T.equal(sameReason, "existing", "existing token reason")
        T.equal(#items, 1, "existing token duplicated")

        -- Conflicting PNC lifecycle tokens fail closed until canonical repair runs.
        local conflict = makeItem("conflict")
        local conflictData = conflict:getModData()
        conflictData.PNC_LiveShellToken = true
        conflictData.PNC_LiveShellTokenVersion = 1
        conflictData.PNC_LiveShellTokenNPCId = "npc_other"
        items[#items + 1] = conflict

        local ambiguous, ambiguousReason =
            Lifecycle.GetLiveShellTokenNPCId(body)
        T.equal(ambiguous, nil, "conflicting token identities were guessed")
        T.equal(ambiguousReason, "ambiguous_live_shell_tokens",
            "conflicting token reason")

        Lifecycle.EnsureLiveShellIdentityToken(record, body)
        T.equal(#items, 1, "canonical token repair kept stale token")
        T.equal(Lifecycle.GetLiveShellTokenNPCId(body), record.id,
            "canonical token repair lost actor identity")

        -- Lifecycle-only identity must not enter logical inventory, and death must
        -- strip it before the proper corpse identity card is created.
        local captureSource = T.read(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Inventory/PNC_Inventory/Persistence/PNC_Inventory_CorePhysicalAdapter.lua"
        )
        T.contains(captureSource, "PNC_LiveShellToken",
            "live-shell token is not excluded from physical inventory capture")
        T.contains(captureSource, "isLifecycleOnlyItem",
            "live-shell token capture filter missing")

        local corpseIdentitySource = T.read(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Presence/PNC_BodyLifecycle/PNC_BodyLifecycle_CorpseItems_Identity.lua"
        )
        T.contains(corpseIdentitySource, "PNC_LiveShellToken",
            "death identity cleanup does not own live-shell token")

        local materializeSource = T.read(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Presence/PNC_Presence/PNC_Presence_Materialize.lua"
        ) .. "\n" .. T.read(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Presence/PNC_Presence/PNC_Presence_MaterializeStages.lua"
        )
        T.contains(materializeSource, "EnsureLiveShellIdentityToken",
            "normal/rebound materialization does not stamp live-shell token")

        local startupIdentitySource = T.read(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Presence/PNC_BodyLifecycle/PNC_BodyLifecycle_Startup/PNC_BodyLifecycle_Startup_Identity.lua"
        )
        T.contains(startupIdentitySource, "GetLiveShellTokenNPCId",
            "startup identity does not consume exact live-shell token")

        -- Functional startup proof: stripped zombie ModData/outfit identity can still
        -- recover the exact durable NPC id from the engine-saved physical token.
        PNC.Const = {
            PRESENCE_LIVE = "live",
            PRESENCE_CORPSE = "corpse",
        }
        PNC.BodyLifecycle.Internal.registry = function()
            return { LiveByID = {} }
        end
        T.load(ROOT
            .. "PNC_BodyLifecycle_Startup/PNC_BodyLifecycle_Startup_Identity.lua")
        local startupId, startupStrong =
            PNC.BodyLifecycle.Internal.GetLiveShellIdentity(body)
        T.equal(startupId, record.id,
            "startup identity did not recover npc id from live-shell token")
        T.truthy(startupStrong,
            "live-shell token was not classified as strong startup identity")

        -- StripLiveShellIdentityTokens removes all lifecycle tokens while preserving
        -- ordinary inventory items.
        local bandage = {
            id = "bandage",
            getFullType = function() return "Base.Bandage" end,
            getModData = function() return {} end,
        }
        items[#items + 1] = bandage
        local extraToken = makeItem("extra")
        local extraData = extraToken:getModData()
        extraData.PNC_LiveShellToken = true
        extraData.PNC_LiveShellTokenVersion = 1
        extraData.PNC_LiveShellTokenNPCId = record.id
        items[#items + 1] = extraToken

        local strippedCount = Lifecycle.StripLiveShellIdentityTokens(body)
        T.equal(strippedCount, 2, "StripLiveShellIdentityTokens did not remove all tokens")
        T.equal(#items, 1, "StripLiveShellIdentityTokens removed non-token inventory items")
        T.equal(items[1], bandage, "StripLiveShellIdentityTokens did not preserve bandage")
        T.equal(Lifecycle.GetLiveShellTokenNPCId(body), nil,
            "stripped body still reports a live-shell token identity")
    end)

    T.test("local_body_reuse", function()
        -- uses shared kernel T
        T.addPackagePaths()
        local Registry = require "PNC/PresenceSync/PNC_ClientPresenceBodies_Registry"
        local md = { PNC_UUID = "companion", PNC_NPC = true, PNC_BodyLease = "lease1" }
        local square = {}
        local dead = false
        local body = {
            getModData = function() return md end,
            getCurrentSquare = function() return square end,
            isDead = function() return dead end,
        }
        local snapshot = { id = "companion", liveBodyLease = "lease1",
            liveBodyInstanceID = 6553607, liveBodyOnlineID = 4,
            presenceState = "live", alive = true }
        local indexes = { BodyByID = { companion = body },
            BodyByLease = { ["companion:lease1"] = body },
            BodyByInstanceID = { ["6553607"] = body },
            BodyByOnlineID = { ["4"] = body } }
        T.equal(Registry.ResolveSnapshotBody(indexes, snapshot), body, "valid companion did not resolve")
        square = nil
        T.equal(Registry.ResolveSnapshotBody(indexes, snapshot), nil, "detached body resolved")
        square = {}
        -- Same Java object, now an ordinary zombie after resetForReuse wiped ModData.
        md = {}
        T.equal(Registry.ResolveSnapshotBody(indexes, snapshot), nil, "recycled anonymous zombie resolved")
        md = { PNC_UUID = "companion", PNC_NPC = true }
        T.equal(Registry.ResolveSnapshotBody(indexes, snapshot), nil, "missing lease was accepted")
        md.PNC_BodyLease = "lease2"
        T.equal(Registry.ResolveSnapshotBody(indexes, snapshot), nil, "stale incarnation was accepted")
        md.PNC_BodyLease = "lease1"
        md.PNC_UUID = "other"
        T.equal(Registry.ResolveSnapshotBody(indexes, snapshot), nil, "another NPC was accepted")
        md.PNC_UUID = "companion"
        dead = true
        T.equal(Registry.ResolveSnapshotBody(indexes, snapshot), nil, "dead body was accepted")
        dead = false
        md.PNC_DeathMarkerID = "corpse"
        T.equal(Registry.ResolveSnapshotBody(indexes, snapshot), nil, "corpse marker was accepted")
        md.PNC_DeathMarkerID = nil
        T.equal(Registry.ResolveSnapshotBody(indexes, snapshot), body, "valid live body was blocked")

        PNC = { Registry = { GetLiveZombie = function() return {} end } }
        T.equal(Registry.ResolveSnapshotBody(indexes, snapshot), nil, "superseded body beat authority registry")
        PNC.Registry.GetLiveZombie = function() return body end
        T.equal(Registry.ResolveSnapshotBody(indexes, snapshot), body, "authority body rejected")

        -- Reproduce the presentation feedback loop: resolver rejects an old cache,
        -- but the old and/or fallback still applied identity and duplicate cleanup.
        local applications, prunes = 0, 0
        local accepted = false
        PNC = {
            Const = { PRESENCE_LIVE = "live" },
            Network = { ClientState = { snapshots = { companion = snapshot } } },
            ClientPresenceSync = indexes,
        }
        indexes.Internal = {
            PresenceTick = { RemoteSnapshots = {} },
            ResolveSnapshotBody = function() return accepted and body or nil end,
            ApplySnapshotToBody = function(_, appliedBody, remote)
                T.equal(appliedBody, body)
                T.falsy(remote)
                applications = applications + 1
            end,
            PruneSnapshotDuplicates = function() prunes = prunes + 1 end,
            IsSnapshotDebugEnabled = function() return false end,
        }
        T.load("ProjectHoomans", "client", "PNC/PresenceSync/PNC_ClientPresenceTick_Apply.lua")
        local apply = indexes.Internal.PresenceTick.Presentation.ApplySnapshots
        apply(1000, false, true, true, { companion = true })
        T.equal(applications, 0, "rejected body reached presentation through fallback")
        T.equal(prunes, 0, "rejected body triggered duplicate cleanup")
        accepted = true
        apply(1250, false, true, true, { companion = true })
        T.equal(applications, 1, "accepted live companion lost presentation")
        T.equal(prunes, 1)
    end)

    T.test("local_npc_collection", function()
        local F = require('tests/support/pnc_authoring_session')()
        local T, B, M = F.T, F.Blueprint, F.Model
        T.load('ProjectHoomans', 'shared', 'PNC/Core/Identity/PNC_UniqueNPCs.lua')
        local files = {}
        getFileReader = function(path)
            if not files[path] then return nil end
            local done = false
            return { readLine = function() if done then return nil end; done = true; return files[path] end, close = function() end }
        end
        getFileWriter = function(path)
            return { write = function(_, content) files[path] = content end, close = function() end }
        end
        local D = require 'PNC/Core/Definitions/PNC_DefinitionDatabase'
        local File = require 'PNC/Core/Definitions/PNC_NPCDefinitionFile'
        local C = require 'PNC/Core/Definitions/PNC_LocalNPCCollection'
        local Storage = require 'PNC/Identity/PNC_UniqueNPCDefinitionStore'
        T.equal(D.FileName('Bertram Henry'), 'Bertram_Henry.txt', 'NPC name is a safe editable default filename')
        T.equal(D.FileName('Custom.txt'), 'Custom.txt', 'typed extension is not duplicated')
        T.equal(D.SafeFileName('../bad.txt'), nil, 'storage boundary rejects traversal')
        local draft = M.FromDefinition({ id = 'starter:friend', displayName = 'Bertram Henry', isFemale = false,
            identity = { survivor = { forename = 'Bertram', surname = 'Henry' } } })
        local source = B.Fingerprint(M.BuildBlueprint(draft))
        M.EnsureRuntimeRecord = function() return { identity = { survivor = { skinTexture = 'MaleBody02', voicePrefix = 'Chris', voiceType = 0, voicePitch = 4 } }, inventory = { items = {
            shirt = { type = 'Base.Tshirt', wornSlot = 'Torso', itemState = { visualTextureChoice = 7 } },
            axe = { type = 'Base.Axe', equipSlot = 'primary' },
            card = { type = 'Base.IDcard', templateKey = 'tmpl:identity_card:npc' },
        } } } end
        M.BuildPortraitSpec = function() return { appearance = { skinTexture = 'MaleBody02', hairModel = 'Short' } } end
        local ok, why = Storage.SaveCharacter(draft, 'Custom.txt')
        T.truthy(ok, why)
        T.equal(B.Fingerprint(M.BuildBlueprint(draft)), source, 'independent export does not freeze or mutate companion preset intent')
        local saved = Storage.LoadFile('Custom.txt')
        T.equal(saved.id, 'user:Custom', 'library identity is independent of starter trait ID')
        T.equal(saved.appearance.slots.Torso.itemState.visualTextureChoice, 7, 'exact reviewed clothing is reusable')
        T.equal(saved.identity.survivor.skinTexture, 'MaleBody02', 'reviewed skin is persisted')
        T.equal(#saved.startingItems, 1, 'held gear is included but identity documents are not')
        local ordinary = M.BuildBlueprint(draft)
        D.WriteFile('npc', 'Draft.txt', File.Encode(ordinary, false))
        D.Upsert('npc', 'Draft.txt', { displayName = 'Draft' })
        local loaded, count = C.Load()
        T.truthy(loaded); T.equal(count, 1, 'only produced characters enter encounter catalog')
        T.truthy(PNC.UniqueNPCs.Get('user:Custom'), 'saved character is registered in existing Unique NPC catalog')
        T.equal(PNC.UniqueNPCs.Get('starter:friend'), nil, 'ordinary templates do not become encounter characters')
        PNC.Core.IsAuthority = function() return true end
        PNC.HoomansWorldView = { Registry = {}, EnsureLoaded = function() end, WorldAgeHours = function() return 1 end, Touch = function() end }
        PNC.DirectorConfig = { UNIQUE_NPC_POOL_CHANCE = 1 }
        local Registry = require 'PNC/Director/PNC_UniqueNPCRegistry'
        local claim = Registry.ReserveForGeneration({ force = true, seed = 12 })
        T.equal(claim.definitionId, 'user:Custom', 'local character participates in normal generation')
        T.truthy(Registry.CommitSpawn(claim, { id = 'runtime:1' }, 1))
        T.truthy(Registry.MarkDead({ uniqueDefinitionId = 'user:Custom', id = 'runtime:1' }, 'combat', 2))
        C.Load()
        T.equal(Registry.Get('user:Custom').status, 'dead', 'reload never resurrects a dead character in the same world')
        T.equal(Registry.ReserveForGeneration({ force = true, seed = 12 }), nil, 'dead character is excluded from later generation')
        T.truthy(C.Delete(nil, 'Custom.txt'), 'singleplayer can delete its reusable character')
        T.equal(PNC.UniqueNPCs.Get('user:Custom'), nil, 'deletion withdraws future catalog encounters')
        T.equal(Registry.Get('user:Custom').status, 'dead', 'deleting the template cannot erase world death records')
        T.truthy(Storage.SaveCharacter(draft, 'Custom.txt'), 'saved character can be created again under the same identity')
        T.equal(Registry.Get('user:Custom').status, 'dead', 'recreating the file does not revive the character in this world')
        PNC.HoomansWorldView.Registry = {}
        T.truthy(Registry.ReserveForGeneration({ force = true, seed = 12 }), 'a different world can encounter the same saved character')
        isServer = function() return true end
        local admin = { getAccessLevel = function() return 'admin' end }
        local member = { getAccessLevel = function() return '' end }
        local encoded = B.Serialize(M.BuildBlueprint(saved))
        local before = files[D.GetPath('npc', 'Custom.txt')]
        T.falsy(C.Publish(member, 'Custom.txt', encoded), 'authority rejects non-admin publication')
        T.falsy(C.Delete(member, 'Custom.txt'), 'authority rejects non-admin library deletion')
        T.equal(files[D.GetPath('npc', 'Custom.txt')], before, 'rejected client cannot write the server library')
        T.truthy(C.Publish(admin, 'Custom.txt', encoded), 'admin can publish through the same validated file pipeline')
        isClient = function() return true end
        T.falsy(C.Load(), 'multiplayer clients never auto-register their local files')
    end)

    T.test("manual_activity_commands", function()
        -- uses shared kernel T
        local SERVER_ROOT = T.path("ProjectHoomans", "server", "")
        local stopped = {}
        local cancelledLeases = 0
        local acquiredCount = 0
        local releasedAssignments = 0

        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
        }

        local facilities = {
            ["bed:home"] = {
                id = "bed:home", baseId = "home", definitionId = "barracks",
            },
        }

        PNC = {
            Const = {
                MODULE = "PNC",
                CMD_COMPANION_COMMAND_RESULT = "CompanionCommandResult",
            },
            Core = {
                Now = function() return 1000 end,
                DeepCopy = function(value)
                    if type(value) ~= "table" then return value end
                    local output = {}
                    for key, item in pairs(value) do output[key] = item end
                    return output
                end,
            },
            FacilityJobs = {},
            SettlementRepository = {
                State = { bases = {
                    home = { id = "home", factionId = "faction" },
                } },
                GetFacility = function(id) return facilities[tostring(id)] end,
            },
            FacilityJobDefinitions = {
                Get = function(capability)
                    return {
                        sceneId = capability == "sleep"
                            and "facility.sleep.floor" or "survival.eat.inventory",
                        arrivalDistance = 0.85,
                        activityLabel = capability == "sleep" and "SLEEPING" or "EATING",
                        activeJob = capability == "sleep" and "Sleep" or "Eat",
                        activityText = capability == "sleep" and "Sleeping" or "Eating",
                    }
                end,
            },
            FacilityDefinitions = {
                Get = function() return { displayNameKey = "Barracks" } end,
                GetLevel = function() return { capabilities = { "sleep" } } end,
            },
            BaseService = { Get = function(id)
                return tostring(id) == "home" and { id = "home" } or nil
            end },
            Registry = { GetLiveZombie = function(target)
                local targetID = type(target) == "table" and target.id or target
                if targetID == "npc_manual" or targetID == "npc:manual-drink"
                then
                    return {
                        getX = function() return 10 end,
                        getY = function() return 12 end,
                        getZ = function() return 0 end,
                    }
                end
                return nil
            end },
            FacilityService = {
                AcquireActivity = function(baseId, npcId, capability)
                    acquiredCount = acquiredCount + 1
                    return {
                        ok = true,
                        facilityId = "bed:home",
                        componentId = "bed:1",
                        reservationId = "reservation:1",
                        role = "sleep.bed",
                        target = { x = 10, y = 12, z = 0,
                            sceneId = "facility.sleep.floor" },
                    }
                end,
            },
            NPCSupplyService = {
                HasPersonalSupply = function(_, kind)
                    if kind == "FOOD" then
                        return true, "Base.Apple", "food:1"
                    end
                    return true, "Base.Apple", "drink:1"
                end,
            },
            ItemUtility = {
                DescribeNPCItem = function(item)
                    if item and item.type == "Base.Apple" then
                        return { hunger = 0.20, thirst = 0.10, fluidSafe = true }
                    end
                end,
            },
            OrderSystem = {
                SetOrder = function(record, order) record.orderSpec = order end,
            },
            AnimationScenes = {},
            FacilityReservations = {
                Release = function() return true end,
            },
            Tasking = {
                Commands = {
                    CancelForNPC = function(recordID, reason)
                        cancelledLeases = cancelledLeases + 1
                        return true
                    end,
                },
            },
        }

        local record = {
            id = "npc_manual",
            alive = true,
            affiliation = { factionID = "faction" },
            x = 10, y = 12, z = 0,
            orderSpec = { kind = "follow", ownerUsername = "alice" },
            runtime = {},
            needs = { hunger = 0.8 },
            inventory = { items = {
                ["food:1"] = { id = "food:1", type = "Base.Apple" },
                ["drink:1"] = { id = "drink:1", type = "Base.Apple" },
            } },
        }

        local originalStop = function(target, reason)
            stopped[#stopped + 1] = reason
            local activity = target.runtime.facilityActivity
            target.runtime.facilityActivity = nil
            target.runtime.facilityDebugWork = nil
            target.orderSpec = activity and activity.previousOrder or nil
            return true, "facility_activity_stopped"
        end
        PNC.FacilityJobs.Stop = originalStop
        T["load"](SERVER_ROOT .. "PNC/Settlement/FacilityJobs/PNC_FacilityJobs_Service.lua")

        local started, reason = PNC.FacilityJobs.ToggleManual(record, "sleep")
        T.equal(started, true, "manual sleep starts through facility service")
        T.equal(reason, "facility_activity_started", "manual sleep start reason")
        T.equal(record.runtime.facilityActivity.capability, "sleep",
            "sleep capability is authoritative")
        T.equal(record.runtime.facilityActivity.manual, true,
            "manual ownership is recorded")
        T.equal(record.orderSpec.kind, "facility_activity",
            "manual sleep owns the order")

        local stoppedSleep, stopReason = PNC.FacilityJobs.ToggleManual(record, "sleep")
        T.equal(stoppedSleep, true, "sleep toggles off")
        T.equal(stopReason, "facility_activity_stopped", "sleep stop reason")
        T.equal(record.runtime.facilityActivity, nil,
            "sleep toggle clears facility activity")
        T.equal(record.runtime.manualActivityDisabled, "sleep",
            "sleep toggle suppresses automatic re-entry")
        T.equal(record.orderSpec.kind, "follow",
            "sleep toggle restores the previous order")

        local restarted = PNC.FacilityJobs.ToggleManual(record, "sleep")
        T.equal(restarted, true, "sleep can be enabled again")
        T.equal(record.runtime.manualActivityDisabled, nil,
            "explicit sleep enable clears suppression")

        record.runtime.facilityActivity.taskLeaseId = "lease:automatic"
        local replaced = PNC.FacilityJobs.ToggleManual(record, "survival.eat.inventory")
        T.equal(replaced, true, "manual eat replaces an existing task activity")
        T.equal(cancelledLeases, 1,
            "replacing task-owned activity cancels its lease first")
        T.equal(record.runtime.facilityActivity.capability,
            "survival.eat.inventory", "manual eat capability is authoritative")
        T.equal(record.runtime.facilityActivity.manual, true,
            "manual eat ownership is recorded")
        T.equal(record.runtime.facilityActivity.activityItemFullType,
            "Base.Apple", "manual eating preserves the selected item type")
        T.equal(record.runtime.facilityActivity.activityItemID, "food:1",
            "manual eating preserves the exact selected item ID")
        T.equal(record.runtime.facilityActivity.activityConsumptionMode, "dual",
            "facility activity records the selected item's dual-purpose mode")
        T.equal(acquiredCount, 2, "only sleep starts reserve a home activity")
        T.truthy(#stopped >= 1, "manual stop path was exercised")

        local actualStart = PNC.FacilityJobs.Start
        local drinkCapability
        local drinkOptions
        PNC.FacilityJobs.Start = function(_, _, capability, options)
            drinkCapability, drinkOptions = capability, options
            return true, "started"
        end
        local drinkRecord = {
            id = "npc:manual-drink", alive = true, x = 10, y = 12, z = 0,
            orderSpec = { kind = "follow" }, runtime = {},
            needs = { thirst = 0.80 },
        }
        local drinkStarted, drinkReason = PNC.FacilityJobs.ToggleManual(
            drinkRecord, "survival.drink.inventory")
        T.equal(drinkStarted, true, "manual drink starts from personal hydration")
        T.equal(drinkReason, "started", "manual drink returns the executor result")
        T.equal(drinkCapability, "survival.drink.inventory",
            "manual drink uses the personal-item capability")
        T.equal(drinkOptions.activityItemFullType, "Base.Apple",
            "manual drink passes the selected carried item")
        T.equal(drinkOptions.activityItemID, "drink:1",
            "manual drink passes the exact selected carried item ID")
        PNC.FacilityJobs.Start = actualStart

        local abstractRecord = {
            id = "npc:abstract-manual", alive = true, x = 10, y = 12, z = 0,
            orderSpec = { kind = "follow" }, runtime = {},
            needs = { hunger = 0.80 },
        }
        local abstractStarted, abstractReason = PNC.FacilityJobs.ToggleManual(
            abstractRecord, "survival.eat.inventory")
        T.falsy(abstractStarted, "abstract manual eating is rejected cleanly")
        T.equal(abstractReason, "NPC_NOT_MATERIALIZED",
            "abstract manual eating reports why it cannot run")
        T.falsy(abstractRecord.runtime.facilityActivity,
            "abstract manual rejection does not leave a stuck activity")

        -- Manual refill must use the same planner and away route as automatic water
        -- refilling, while preserving the selected source and container metadata.
        local refillSource = { key = "sink:manual", object = {} }
        local refillAssignment = {
            ok = true, facilityId = "water_refill:sink:manual",
            resource = refillSource, resourceKey = refillSource.key,
            activityItemID = "water-container:1",
            activityItemFullType = "Base.WaterBottle",
            approachCandidates = { { x = 11, y = 12, z = 0 } },
        }
        PNC.NearbyWaterService = {
            ResolveHydrationPlan = function(_, mode)
                T.equal(mode, "refill",
                    "manual refill did not request the dedicated refill plan")
                return { action = "fill_container" }
            end,
        }
        PNC.NeedFacilityAwayRoutes = {
            Get = function(sourceRef)
                T.equal(sourceRef, "water_refill",
                    "manual refill selected the wrong shared route")
                return {
                    Assign = function(_, options)
                        T.truthy(options and options.manualOverride == true,
                            "manual refill passes explicit override authority")
                        return refillAssignment
                    end,
                }
            end,
        }
        local refillRecord = {
            id = "npc:manual-refill", alive = true, x = 10, y = 12, z = 0,
            orderSpec = { kind = "follow" }, runtime = {}, needs = { thirst = 0.8 },
        }
        local refillCapability
        local refillOptions
        PNC.FacilityJobs.Start = function(_, _, capability, options)
            refillCapability, refillOptions = capability, options
            return true, "started"
        end
        local refillStarted, refillReason = PNC.FacilityJobs.ToggleManual(
            refillRecord, "survival.fill.water")
        T.equal(refillStarted, true, "manual water refill starts")
        T.equal(refillReason, "started", "manual water refill returns executor result")
        T.equal(refillCapability, "survival.fill.water",
            "manual refill uses the refill capability")
        T.equal(refillOptions.resource, refillSource,
            "manual refill does not preserve the shared water source")
        T.equal(refillOptions.resourceKey, "sink:manual",
            "manual refill does not preserve the source key")
        T.equal(refillOptions.activityItemID, "water-container:1",
            "manual refill does not preserve the selected container")
        T.truthy(refillOptions.manualOverride,
            "manual refill preserves override authority in the facility start")
        PNC.FacilityJobs.Start = actualStart

        -- A manual refill rejection must stop at the planner and preserve its exact
        -- reason for the command/network response layer.
        local originalHydrationPlanner = PNC.NearbyWaterService.ResolveHydrationPlan
        PNC.NearbyWaterService.ResolveHydrationPlan = function(_, mode)
            T.equal(mode, "refill",
                "manual refill failure did not use the dedicated refill plan")
            return nil, "WATER_CONTAINER_FULL"
        end
        local rejectedRefill, rejectedRefillReason = PNC.FacilityJobs.ToggleManual({
            id = "npc:manual-refill-full", alive = true, x = 10, y = 12, z = 0,
            orderSpec = { kind = "follow" }, runtime = {}, needs = { thirst = 0.8 },
        }, "survival.fill.water")
        PNC.NearbyWaterService.ResolveHydrationPlan = originalHydrationPlanner
        T.falsy(rejectedRefill, "manual refill forwards a planner rejection")
        T.equal(rejectedRefillReason, "WATER_CONTAINER_FULL",
            "manual refill preserves the precise planner rejection reason")

        -- Manual sleep is allowed to preempt durable work, but the work claim must be
        -- released through the canonical WorkService boundary before sleep starts.
        local workRecord
        PNC.WorkService = {
            Commands = {
                ReleaseAssignment = function(targetID)
                    releasedAssignments = releasedAssignments + 1
                    T.equal(targetID, "npc:manual-work",
                        "sleep releases the correct durable worker")
                    workRecord.runtime.workOrderId = nil
                    return true, "released"
                end,
            },
        }
        workRecord = {
            id = "npc:manual-work", alive = true,
            affiliation = { factionID = "faction" },
            x = 10, y = 12, z = 0,
            orderSpec = { kind = "follow" }, runtime = { workOrderId = "work:1" },
            needs = { fatigue = 0.01 },
        }
        local forced, forcedReason = PNC.FacilityJobs.ToggleManual(
            workRecord, "sleep")
        T.equal(forced, true, "manual sleep overrides ordinary work")
        T.equal(forcedReason, "facility_activity_started",
            "work override returns the sleep start result")
        T.equal(releasedAssignments, 1,
            "manual sleep releases the durable work assignment")
        T.equal(workRecord.runtime.facilityActivity.sleepCompletionPolicy,
            "MANUAL_TOGGLE", "manual sleep uses toggle completion")
        PNC.FacilityJobs.Stop(workRecord, "test_cleanup")

        -- A camped companion uses the nearby resource service rather than the home
        -- facility resolver, even when sleep is manually requested.
        PNC.NeedFacilityAwayRoutes = {
            IsCamped = function(target)
                return target.orderSpec and target.orderSpec.kind == "camp"
            end,
        }
        PNC.CampResourceService = {
            AcquireSleep = function(target)
                return {
                    ok = true, facilityId = "camp:manual", campId = "camp:manual",
                    campActivity = true, campX = target.x, campY = target.y,
                    campZ = target.z, campRadius = 3, resourceRadius = 12,
                    reservationId = "reservation:camp", resourceKey = "bed:camp",
                    resourceKind = "sleep_surface", resource = { resourceKey = "bed:camp" },
                    target = { x = target.x, y = target.y, z = target.z,
                        sceneId = "facility.sleep.bed", sleepSurface = "bed" },
                }
            end,
        }
        local campRecord = {
            id = "npc:manual-camp", alive = true, x = 20, y = 20, z = 0,
            orderSpec = { kind = "camp", campId = "camp:manual" }, runtime = {},
            needs = { fatigue = 0.01 },
        }
        local campStarted, campReason = PNC.FacilityJobs.ToggleManual(
            campRecord, "sleep")
        T.equal(campStarted, true, "manual camp sleep starts")
        T.equal(campReason, "facility_activity_started",
            "camp sleep returns the shared facility start result")
        T.equal(campRecord.runtime.facilityActivity.sleepVariant, "CAMP_NEARBY",
            "camp sleep records the nearby variant")
        T.equal(campRecord.runtime.facilityActivity.sleepTargetPolicy,
            "CAMP_NEARBY_BED", "camp sleep records the nearby-bed policy")
        PNC.FacilityJobs.Stop(campRecord, "test_cleanup")

        -- Manual sleep must remain toggle-owned even when fatigue is already below
        -- the automatic completion threshold, so future sleep healing can continue.
        local restOptions
        PNC.IndividualNeeds = {
            Commands = {
                ApplyRest = function(_, _, _, options)
                    restOptions = options
                    return true, "REST_COMPLETE", 0.05
                end,
            },
        }
        local Effects = T.load("ProjectHoomans", "server",
            "PNC/Needs/NeedFacilityTriggers/PNC_NeedFacilityEffects.lua")
        local manualResultPayload
        triggerEvent = function(eventName, moduleName, commandName, payload)
            if eventName == "OnServerCommand"
                and moduleName == PNC.Const.MODULE
                and commandName == PNC.Const.CMD_COMPANION_COMMAND_RESULT
            then
                manualResultPayload = payload
            end
        end
        local manualResultState = {
            manual = true,
            manualCommandID = "manual_refill",
            manualRequestID = "activity-request-1",
            manualCommandSource = "colonist_activities",
        }
        local manualResultRecord = { id = "npc:manual-refill-full" }
        T.truthy(Effects.ReportWaterRefillResult(manualResultRecord,
            manualResultState, false, "WATER_CONTAINER_FULL", {
                stage = "transaction", itemID = "water-container:1",
            }), "manual refill emits its delayed transaction result")
        T.equal(manualResultPayload.commandID, "manual_refill",
            "manual refill result preserves its command ID")
        T.falsy(manualResultPayload.accepted,
            "manual refill result marks the full-container transaction rejected")
        T.equal(manualResultPayload.reason, "WATER_CONTAINER_FULL",
            "manual refill result preserves the precise transaction reason")
        T.equal(manualResultPayload.requestID, "activity-request-1",
            "manual refill result preserves the Activities request correlation")
        T.equal(manualResultPayload.details.itemID, "water-container:1",
            "manual refill result preserves the selected container diagnostic")
        T.falsy(Effects.ReportWaterRefillResult(manualResultRecord,
            manualResultState, false, "WATER_CONTAINER_FULL"),
            "manual refill emits its final result only once")
        local lowFatigueRecord = {
            runtime = { facilityActivity = {
                capability = "sleep", manual = true, manualToggleable = true,
            }},
        }
        local applied, complete = Effects.Tick(lowFatigueRecord,
            lowFatigueRecord.runtime.facilityActivity, {
                needEffect = "need", needType = "fatigue",
                recoveryPerGameHour = 0.45, completionThreshold = 0.12,
            }, 0.10, 1000)
        T.truthy(applied, "manual low-fatigue sleep applies its effect")
        T.falsy(complete, "manual low-fatigue sleep does not auto-complete")
        T.truthy(restOptions and restOptions.ignoreCompletion == true,
            "manual sleep passes the toggle completion policy")
    end)
end)

return T.finish("presence_body.presence_body_delta")
