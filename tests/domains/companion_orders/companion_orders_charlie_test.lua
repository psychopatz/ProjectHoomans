-- Consolidated ProjectHoomans domain test suite: companion_orders/companion_orders_charlie (13 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("companion_orders.companion_orders_charlie", function()
    T.test("starting_companion_authoring", function()
        -- uses shared kernel T
        T.addPackagePaths()
        PNC = { Identity = {} }
        T.load(T.path("ProjectHoomans", "shared", "PNC/Core/Identity/PNC_Identity.lua"))
        T.load(T.path("ProjectHoomans", "shared", "PNC/Core/Relationships/PNC_SocialProfileConstants.lua"))
        T.load(T.path("ProjectHoomans", "shared", "PNC/Core/Relationships/PNC_SocialProfileTypes.lua"))
        T.load(T.path("ProjectHoomans", "shared", "PNC/Core/Relationships/PNC_SocialTraits.lua"))

        local StartingTraits = require "PNC/Core/Traits/PNC_StartingCompanionTraits"
        local Session = require "PNC/CharacterCreation/PNC_StartingCompanionSession"
        local Presets = require "PNC/CharacterCreation/PNC_StartingCompanionPresets"
        local Sanitizer = require "PNC/Core/Identity/PNC_StartingCompanionSanitizer"
        local Composer = require "PNC/CharacterCreation/PNC_StartingCompanionComposer"
        local Authoring = require "PNC/Core/Identity/PNC_NPCAuthoring"
        local Blueprint = Authoring.Blueprint

        local TID = StartingTraits.IDS
        local appearance = {
            skinTexture = "FemaleBody03",
            skinColor = { r = 0.44, g = 0.31, b = 0.22 },
            hairColor = { r = 0.12, g = 0.07, b = 0.03 },
        }
        local function context(surname, female, orientation)
            return {
                playerSurname = surname,
                playerFemale = female,
                orientation = orientation,
                playerAppearance = appearance,
            }
        end

        local session = Session.New({
            sessionSeed = 41,
            context = context("Reyes", true, "straight"),
        })
        local first = session:Reconcile({ TID.BROTHER, TID.IS_MARRIED },
            context("Reyes", true, "straight"))
        T.equal(first.added[1], TID.BROTHER, "first reconcile adds brother")
        T.equal(first.added[2], TID.IS_MARRIED, "first reconcile adds lover")
        T.equal(#first.removed, 0, "first reconcile removes nothing")

        local custom = session:SetField(TID.BROTHER, "identity.forename", "Riley")
        T.truthy(custom, "forename is editable through the shared composer")
        local nickname = session:SetField(TID.BROTHER, "identity.nickname", "Rye")
        T.truthy(nickname, "canonical nickname is editable")
        local beforeRemove = Blueprint.Fingerprint(session:GetBlueprint(TID.BROTHER))
        local removed = session:Reconcile({ TID.IS_MARRIED },
            context("Reyes", true, "straight"))
        T.equal(removed.removed[1], TID.BROTHER,
            "removed trait is deactivated")
        T.equal(#session:GetActiveSlots(), 1, "removed slot is absent from active set")
        local restored = session:Reconcile({ TID.BROTHER, TID.IS_MARRIED },
            context("Reyes", true, "straight"))
        T.equal(restored.added[1], TID.BROTHER, "re-added trait is restored")
        T.equal(Blueprint.Fingerprint(session:GetBlueprint(TID.BROTHER)), beforeRemove,
            "re-added trait restores the cached blueprint")
        T.equal(session:FinalSummary()[1].displayName,
            session:GetSlot(TID.BROTHER).resolvedDefinition.displayName,
            "final summary uses the resolved preview")

        local locked, lockedReason = session:SetField(
            TID.BROTHER, "identity.surname", "Spoofed")
        T.falsy(locked, "mandatory relationship field is not editable")
        T.equal(lockedReason, "field_locked:identity.surname",
            "composer reports the mandatory binding lock")

        local brotherRows = Composer.New({ session = session, traitID = TID.BROTHER })
        local rows = brotherRows:FieldRows()
        local sawInherited = false
        for _, row in ipairs(rows) do
            if row.fieldID == "identity.surname" then
                sawInherited = row.sourceLabel == "Inherited from Player"
                    and row.editable == false
            end
        end
        T.truthy(sawInherited, "composer consumes the shared inherited trace")

        local deterministicA = Session.New({
            sessionSeed = 77,
            context = context("North", false, "straight"),
        })
        local deterministicB = Session.New({
            sessionSeed = 77,
            context = context("North", false, "straight"),
        })
        deterministicA:Reconcile({ TID.FRIEND }, context("North", false, "straight"))
        deterministicB:Reconcile({ TID.FRIEND }, context("North", false, "straight"))
        T.equal(
            deterministicA:GetSlot(TID.FRIEND).resolvedDefinition.identity.displayName,
            deterministicB:GetSlot(TID.FRIEND).resolvedDefinition.identity.displayName,
            "same session seed and context resolve the same friend preview"
        )
        local friendBefore = Blueprint.Fingerprint(deterministicA:GetBlueprint(TID.FRIEND))
        deterministicA:RandomizeSlot(TID.FRIEND, 78)
        T.falsy(Blueprint.Fingerprint(deterministicA:GetBlueprint(TID.FRIEND)) == friendBefore,
            "explicit randomize changes only the generation state")
        deterministicA:ResetSlot(TID.FRIEND)
        T.equal(Blueprint.Get(deterministicA:GetBlueprint(TID.FRIEND), "identity.forename"),
            "absent", "reset clears authored fields")

        local preset = Presets.FromSession(session, "Family setup")
        T.truthy(preset, "whole setup preset serializes")
        local presetLoaded = Presets.Deserialize(preset)
        T.truthy(presetLoaded, "whole setup preset round-trips")
        local encodedPreset = Presets.Encode(preset)
        local decodedPreset = Presets.Decode(encodedPreset)
        T.truthy(decodedPreset, "whole setup preset JSON round-trips")
        T.falsy(decodedPreset.slots[TID.BROTHER].fields["identity.surname"],
            "preset omits resolved inherited surname")
        T.falsy(decodedPreset.slots[TID.IS_MARRIED].fields["identity.isFemale"],
            "preset omits relationship-derived sex")
        local template = Presets.TemplateFromSession(session, TID.BROTHER, "Brother")
        T.truthy(template, "individual companion template serializes")

        local other = Session.New({
            sessionSeed = 41,
            context = context("Cruz", false, "straight"),
        })
        local applied = Presets.ApplyToSession(other, presetLoaded)
        T.truthy(applied, "whole setup applies to a session")
        T.equal(applied.addedTraits, false, "preset does not add paid traits")
        other:Reconcile({ TID.BROTHER }, context("Cruz", false, "straight"))
        T.equal(other:GetSlot(TID.BROTHER).resolvedDefinition.identity.survivor.surname,
            "Cruz", "preset resolves against the current player")
        local direct = Session.New({ sessionSeed = 94, context = context("Cruz", false, "straight") })
        direct:Reconcile({ TID.BROTHER }, context("Cruz", false, "straight"))
        T.truthy(direct:SetField(TID.BROTHER, "identity.nickname", "Keep me"))
        local foreign = Blueprint.New({ id = "saved-sister", generationSeed = 411 })
        foreign = assert(Blueprint.Set(foreign, "identity.forename", "Jamie"))
        foreign = assert(Blueprint.Set(foreign, "identity.surname", "Old family"))
        foreign = assert(Blueprint.Set(foreign, "identity.isFemale", true))
        foreign = assert(Blueprint.Set(foreign, "identity.displayName", "Jamie Old family"))
        foreign = assert(Blueprint.Set(foreign, "appearance.skinTexture", "FemaleBody05"))
        foreign = assert(Blueprint.Set(foreign, "appearance.hairColor", { r = 1, g = 0, b = 0 }))
        foreign = assert(Blueprint.Set(foreign, "factionID", "preset-faction"))
        foreign = assert(Blueprint.Set(foreign, "attackType", "preset-only-attack"))
        local foreignTemplate = assert(Presets.Serialize({
            schemaId = Presets.SCHEMA_ID, schemaVersion = Presets.SCHEMA_VERSION,
            kind = "template", companionTraitID = TID.SISTER,
            slots = { [TID.SISTER] = Blueprint.Serialize(foreign) },
        }))
        local result = assert(Presets.ApplyToSession(direct, foreignTemplate, {
            targetTraitID = TID.BROTHER, activeOnly = true,
        }))
        T.equal(result.applied[1], TID.BROTHER, "template applies to the currently selected companion")
        T.equal(#result.pending, 0, "loading a template does not queue a different relationship")
        local resolved = direct:GetSlot(TID.BROTHER).resolvedDefinition
        T.equal(resolved.identity.survivor.forename, "Jamie", "editable preset fields apply")
        T.equal(resolved.identity.survivor.surname, "Cruz", "loaded family surname comes from the current player")
        T.equal(resolved.identity.survivor.skinTexture, "MaleBody03", "skin is inherited and adapted to the target")
        T.equal(resolved.identity.survivor.hairColor.r, appearance.hairColor.r, "family hair color is inherited")
        T.equal(resolved.isFemale, false, "target relationship controls sex")
        T.equal(resolved.displayName, "Jamie Cruz", "the current family name is used in the preview")
        T.equal(resolved.identity.nickname, "Keep me", "an unspecified field retains the existing edit")
        T.equal(direct:GetBlueprint(TID.BROTHER).fields["identity.surname"], nil, "preset does not store spoofed inheritance")
        T.equal(direct:GetBlueprint(TID.BROTHER).fields.factionID, nil, "preset cannot assign server-owned faction")
        T.equal(direct:GetBlueprint(TID.BROTHER).fields.attackType, nil, "preset cannot apply a debug-only field")
        local missing, missingReason = Presets.ApplyToSession(direct, {
            schemaId = Presets.SCHEMA_ID, schemaVersion = Presets.SCHEMA_VERSION,
            kind = "whole", slots = { [TID.SISTER] = Blueprint.Serialize(foreign) },
        }, { activeOnly = true })
        T.falsy(missing, "unmatched roster cannot silently succeed")
        T.equal(missingReason, "preset_no_matching_companions")
        T.equal(next(direct.pendingBlueprints), nil, "unmatched UI load does not change pending slots")

        local loadedForename = other:GetSlot(TID.BROTHER).blueprint.fields["identity.forename"]
        other:SetField(TID.BROTHER, "identity.forename", "Changed")
        other:RevertToPreset(TID.BROTHER)
        T.equal(other:GetSlot(TID.BROTHER).blueprint.fields["identity.forename"],
            loadedForename, "revert to preset restores its baseline")

        local lover = Session.New({ sessionSeed = 90 })
        lover:Reconcile({ TID.IS_MARRIED }, context("North", false, "straight"))
        T.equal(lover:GetSlot(TID.IS_MARRIED).resolvedDefinition.isFemale, true,
            "straight lover uses the opposite sex")
        lover:Refresh(context("North", false, "gay"))
        T.equal(lover:GetSlot(TID.IS_MARRIED).resolvedDefinition.isFemale, false,
            "gay lover uses the player's sex")
        lover:Refresh(context("North", false, "bisexual"))
        local bisexualSex = lover:GetSlot(TID.IS_MARRIED).resolvedDefinition.isFemale
        lover:Refresh(context("North", false, "bisexual"))
        T.equal(lover:GetSlot(TID.IS_MARRIED).resolvedDefinition.isFemale, bisexualSex,
            "bisexual lover resolution remains deterministic")

        local imported, report = Sanitizer.SanitizeDefinition({
            id = "npc:source",
            uniqueDefinitionId = "npc:source",
            generationSeed = 101,
            displayName = "Riley Reyes",
            factionID = "spoofed_faction",
            ownerUsername = "spoofed_owner",
            debug = true,
            identity = {
                nickname = "Rye",
                isFemale = true,
                displayName = "Riley Reyes",
                survivor = {
                    forename = "Riley",
                    surname = "Reyes",
                    skinTexture = "FemaleBody03",
                    skinColor = appearance.skinColor,
                    hairColor = appearance.hairColor,
                    hairModel = "Long",
                },
            },
        }, TID.BROTHER)
        T.truthy(imported, "canonical Unique NPC import sanitizes")
        T.equal(Blueprint.Get(imported, "identity.nickname"), "value",
            "sanitizer preserves canonical nickname")
        T.equal(Blueprint.Get(imported, "identity.surname"), "absent",
            "sanitizer removes inherited surname")
        T.equal(Blueprint.Get(imported, "identity.isFemale"), "absent",
            "sanitizer removes relationship-derived sex")
        T.equal(Blueprint.Get(imported, "appearance.skinTexture"), "absent",
            "sanitizer removes family texture binding")
        T.equal(Blueprint.Get(imported, "factionID"), "absent",
            "sanitizer removes faction authority")
        local function contains(values, target)
            for _, value in ipairs(values or {}) do
                if value == target then return true end
            end
            return false
        end
        T.truthy(contains(report.rebound, "identity.surname"),
            "sanitizer reports surname rebinding")
        T.truthy(contains(report.removed, "factionID"),
            "sanitizer reports removed faction authority")
        T.truthy(contains(report.regenerated, "identity.displayName"),
            "sanitizer reports regenerated display projection")
        T.truthy(contains(report.preserved, "identity.nickname"),
            "sanitizer reports preserved nickname")

        local _, legacyReason = Sanitizer.SanitizeDefinition({
            identity = { survivor = { firstName = "Legacy" } },
        }, TID.FRIEND)
        T.equal(legacyReason, "unsupported_source_schema",
            "superseded source aliases are rejected")
    end)

    T.test("starting_companion_authority", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "server" },
        })

        local function copy(value)
            if type(value) ~= "table" then return value end
            local output = {}
            for key, child in pairs(value) do output[copy(key)] = copy(child) end
            return output
        end

        PNC = {
            Identity = {
                NormalizeSeed = function(value) return tonumber(value) or 17 end,
                Index = function() return 1 end,
                MixSeed = function() return 17 end,
                GetCharacterAppearance = function()
                    return {
                        skinTexture = "FemaleBody03",
                        skinColor = { r = 0.44, g = 0.31, b = 0.22 },
                        hairColor = { r = 0.12, g = 0.07, b = 0.03 },
                    }
                end,
                GenerateResolvedIdentity = function(source)
                    local authored = source and source.identity or {}
                    local survivor = authored.survivor or {}
                    local forename = survivor.forename or "Alex"
                    local surname = survivor.surname or "Generated"
                    return {
                        displayName = tostring(forename) .. " " .. tostring(surname),
                        nickname = authored.nickname,
                        isFemale = source.isFemale == true,
                        survivor = copy(survivor),
                    }
                end,
            },
            Registry = { MarkDirty = function() end },
            SocialProfiles = {
                GetPlayerProfile = function()
                    return { orientation = "gay" }
                end,
            },
            StartingCompanionTraits = {},
        }

        T.load("ProjectHoomans", "shared", "PNC/Core/Identity/PNC_NPCAuthoring.lua")
        local Authoring = PNC.NPCAuthoring
        local Blueprint = Authoring.Blueprint
        local H = PNC.StartingCompanionServiceInternal or {}
        PNC.StartingCompanionServiceInternal = H
        T.load("ProjectHoomans", "server",
            "PNC/Companions/StartingCompanionService/PNC_StartingCompanionService_Core.lua")
        T.load("ProjectHoomans", "server",
            "PNC/Companions/StartingCompanionService/PNC_StartingCompanionService_Identity.lua")

        local spec = {
            id = "PNC_HasBrother",
            relationshipKind = "brother",
            sex = "male",
            sharesSurname = true,
            sharesAppearance = true,
        }
        local blueprint = Blueprint.New({
            id = "starter:PNC_HasBrother",
            generationSeed = 17,
        })
        blueprint = Blueprint.Set(blueprint, "identity.forename", "Riley")
        blueprint = Blueprint.Set(blueprint, "identity.surname", "Spoofed")
        blueprint = Blueprint.Set(blueprint, "identity.nickname", "Rye")
        blueprint = Blueprint.Set(blueprint, "identity.isFemale", true)

        local player = {
            isFemale = function() return true end,
            getDescriptor = function()
                return {
                    getSurname = function() return "Reyes" end,
                    isFemale = function() return true end,
                }
            end,
        }
        local character = { uuid = "character-authority" }
        local definition, plan = H.ResolveAuthoringDefinition(
            player,
            character,
            "starting:authority:brother",
            spec,
            17,
            blueprint
        )

        T.truthy(definition, "authoritative starter resolution produces a definition")
        T.truthy(plan, "authoritative starter resolution retains the shared plan")
        T.equal(definition.identity.nickname, "Rye",
            "authoritative resolution preserves canonical nickname")
        T.equal(definition.identity.survivor.surname, "Reyes",
            "authoritative relationship binding uses the current player surname")
        T.equal(definition.identity.survivor.forename, "Riley",
            "authoritative resolution preserves explicit forename")
        T.equal(definition.isFemale, false,
            "authoritative brother policy overrides spoofed sex")
        T.equal(definition.identity.survivor.skinTexture, "MaleBody03",
            "authoritative family appearance uses the relationship sex")
        T.equal(definition.identity.survivor.skinColor.r, 0.44,
            "authoritative family appearance uses current player color")
        T.equal(definition.resolutionTrace.fields["identity.nickname"].source,
            "explicit", "authoritative definition carries the shared trace")
        T.equal(definition.resolutionTrace.fields["identity.surname"].source,
            "inherited", "trace identifies authoritative surname inheritance")
    end)

    T.test("starting_companion_character_creation", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PNC = { Identity = {} }
        T.load(T.path("PsychopatzCore", "shared",
            "PsychopatzCore/Traits/PsychopatzTraitRegistry.lua"))
        T.load(T.path("ProjectHoomans", "shared",
            "PNC/Core/Identity/PNC_Identity.lua"))
        T.load(T.path("ProjectHoomans", "shared",
            "PNC/Core/Relationships/PNC_SocialProfileConstants.lua"))
        T.load(T.path("ProjectHoomans", "shared",
            "PNC/Core/Relationships/PNC_SocialProfileTypes.lua"))
        T.load(T.path("ProjectHoomans", "shared",
            "PNC/Core/Relationships/PNC_SocialTraits.lua"))

        local StartingTraits = require "PNC/Core/Traits/PNC_StartingCompanionTraits"
        local SocialConstants = PNC.SocialProfileConstants
        local Session = require "PNC/CharacterCreation/PNC_StartingCompanionSession"
        local Customization = require
            "PNC/Core/Identity/PNC_StartingCompanionCustomization"

        local TID = StartingTraits.IDS

        -- The final-screen patch is exercised against the same narrow button/class
        -- surface vanilla exposes.  This is a journey test, not a second UI runner.
        local function button(x, y, width, height, label, target, callback)
            local value = {
                x = x, y = y, width = width, height = height,
                title = label, target = target, onclick = callback,
                enabled = true,
            }
            function value:getX() return self.x end
            function value:getY() return self.y end
            function value:getWidth() return self.width end
            function value:getHeight() return self.height end
            function value:getRight() return self.x + self.width end
            function value:setX(nextX) self.x = nextX end
            function value:setEnable(nextEnabled) self.enabled = nextEnabled end
            function value:initialise() end
            function value:instantiate() end
            function value:setAnchorLeft() end
            function value:setAnchorRight() end
            function value:setAnchorTop() end
            function value:setAnchorBottom() end
            function value:enableAcceptColor() end
            return value
        end

        ISButton = {
            new = function(_, x, y, width, height, label, target, callback)
                return button(x, y, width, height, label, target, callback)
            end,
        }

        ISLabel = {
            new = function(_, x, y, height, label)
                local value = {
                    x = x, y = y, height = height, label = label,
                    visible = true,
                }
                function value:initialise() end
                function value:instantiate() end
                function value:setName(nextName) self.label = nextName end
                function value:setVisible(nextVisible) self.visible = nextVisible end
                return value
            end,
        }

        local function finalScreenClass()
            local class = {
                create = function(self)
                    self.children = {}
                    self.backButton = button(10, 90, 60, 24, "BACK")
                    self.presetPanel = {
                        getRight = function() return 180 end,
                    }
                    self.randomButton = button(300, 90, 80, 24, "RANDOM")
                    self.playButton = button(500, 90, 80, 24, "PLAY")
                    self.playButton.internal = "NEXT"
                    self.randomButton.internal = "RANDOM"
                    self.backButton.internal = "BACK"
                    self.addChild = function(screen, child)
                        screen.children[#screen.children + 1] = child
                    end
                    self.surnameEntry = {
                        text = "",
                        getText = function(entry) return entry.text end,
                    }
                    self.forenameEntry = {
                        text = "Alex",
                        getText = function(entry) return entry.text end,
                    }
                    return true
                end,
                setVisible = function(self, visible)
                    self.visible = visible
                    return true
                end,
                prerender = function() return true end,
                onKeyRelease = function(self) self.vanillaKey = true end,
                onOptionMouseDown = function(self, option)
                    if option and option.internal == "NEXT" then
                        self.vanillaNextCount = (self.vanillaNextCount or 0) + 1
                    end
                    return "vanilla"
                end,
                initPlayer = function(self)
                    self.desc:setForename(self.forenameEntry:getText())
                    self.desc:setSurname(self.surnameEntry:getText())
                end,
            }
            class.__index = class
            return class
        end

        CharacterCreationProfession = {
            repopulateTraitLists = function() end,
            onSelectProf = function() end,
            create = function() end,
            setVisible = function() end,
        }
        package.preload["OptionScreens/CharacterCreationProfession"] =
            function() return CharacterCreationProfession end

        CharacterCreationMain = finalScreenClass()
        CoopCharacterCreationMain = {
            onOptionMouseDown = function(self, option)
                if option and option.internal == "NEXT" then
                    self.coopVanillaNextCount = (self.coopVanillaNextCount or 0) + 1
                end
                return "coop-vanilla"
            end,
        }
        setmetatable(CoopCharacterCreationMain, { __index = CharacterCreationMain })
        package.preload["OptionScreens/CharacterCreationMain"] =
            function() return CharacterCreationMain end
        package.preload["OptionScreens/CoopCharacterCreationMain"] =
            function() return CoopCharacterCreationMain end

        local capturedVanillaPlay = CharacterCreationMain.onOptionMouseDown
        Events = {
            OnCreatePlayer = { Add = function() end },
            OnGameBoot = { Add = function() end },
            OnGameStart = { Add = function() end },
        }

        T.load(T.path("PsychopatzCore", "client",
            "PsychopatzCore/Traits/PsychopatzTraitCharacterCreation.lua"))
        T.load(T.path("ProjectHoomans", "client",
            "PNC/Patches/PNC_SocialTraitCharacterCreationPatch.lua"))

        local Adapter = PNC.StartingCompanionCharacterCreationAdapter
        local Patch = PNC.SocialTraitCharacterCreationPatch
        local descriptor
        local profession
        local final

        PNC.Identity.GetCharacterAppearance = function(value)
            return value.appearance
        end

        local function newDescriptor(surname, female, appearance)
            local value = {
                forename = "Alex",
                surname = surname,
                female = female,
                appearance = appearance,
            }
            function value:getForename() return self.forename end
            function value:setForename(nextName) self.forename = nextName end
            function value:getSurname() return self.surname end
            function value:setSurname(nextName) self.surname = nextName end
            function value:isFemale() return self.female end
            return value
        end

        local function traitEntry(id)
            local trait = {
                getName = function() return id end,
            }
            return {
                item = {
                    getType = function() return trait end,
                },
            }
        end

        local function setTraits(screen, ids)
            screen.listboxTraitSelected = { items = {} }
            for _, id in ipairs(ids or {}) do
                screen.listboxTraitSelected.items[#screen.listboxTraitSelected.items + 1] =
                    traitEntry(id)
            end
        end

        local function startFlow(ids, playerIndex)
            playerIndex = playerIndex or 0
            descriptor = newDescriptor("Reyes", true, {
                skinTexture = "FemaleBody03",
                skinColor = { r = 0.44, g = 0.31, b = 0.22 },
                hairColor = { r = 0.12, g = 0.07, b = 0.03 },
            })
            profession = {
                playerIndex = playerIndex,
                listboxTraitSelected = { items = {} },
            }
            setTraits(profession, ids)
            if playerIndex == 0 then
                MainScreen = {
                    instance = {
                        desc = descriptor,
                        charCreationProfession = profession,
                    },
                }
                CoopCharacterCreation = nil
                final = setmetatable({
                    playerIndex = 0,
                    professionScreen = profession,
                    desc = descriptor,
                }, { __index = CharacterCreationMain })
            else
                local coop = {
                    playerIndex = playerIndex,
                    charCreationProfession = profession,
                }
                CoopCharacterCreation = { instance = coop }
                final = setmetatable({
                    playerIndex = playerIndex,
                    professionScreen = profession,
                    desc = descriptor,
                }, { __index = CoopCharacterCreationMain })
                coop.charCreationMain = final
            end
            final:create()
            final.surnameEntry.text = descriptor.surname
            final.forenameEntry.text = descriptor.forename
            Adapter.HandleEvent(profession, {
                event = "screen_created",
                selectedTraitIDs = ids,
            })
            Adapter.HandleEvent(profession, {
                event = "trait_set_changed",
                selectedTraitIDs = ids,
            })
            Adapter.UpdateFinalActionState(final)
            return final
        end

        local openCount = 0
        local openedSessions = {}
        Adapter.OpenComposer = function(screen)
            local session = Adapter.ReconcileFinalScreen(screen, "test_open")
            openCount = openCount + 1
            openedSessions[#openedSessions + 1] = session
            return { session = session }
        end

        -- 1. No trait: the action is disabled and ordinary Play remains unblocked.
        local noTraitFinal = startFlow({}, 0)
        T.falsy(noTraitFinal.pncStartingCompanionButton.enabled,
            "no-companion final action is disabled")
        noTraitFinal:onOptionMouseDown(noTraitFinal.playButton)
        T.equal(noTraitFinal.vanillaNextCount, 1,
            "no-companion Play reaches vanilla transition")
        T.falsy(Customization.LocalEnvelope, "no-companion Play stages no envelope")

        -- 2. A selected trait alone keeps the canonical default starter path.
        local defaultFinal = startFlow({ TID.BROTHER }, 0)
        T.truthy(defaultFinal.pncStartingCompanionButton.enabled,
            "selected companion enables final action")
        local openCountBeforeVisibility = openCount
        Adapter.HandleEvent(profession, {
            event = "screen_shown",
            selectedTraitIDs = { TID.BROTHER },
        })
        T.equal(openCount, openCountBeforeVisibility,
            "profession visibility never auto-opens the composer")
        defaultFinal:onOptionMouseDown(defaultFinal.playButton)
        T.equal(defaultFinal.vanillaNextCount, 1,
            "unopened companion Play reaches vanilla transition")
        T.falsy(Adapter.LastPreCommit.authored,
            "unopened companion Play remains unmodified")
        T.falsy(Customization.LocalEnvelope,
            "unopened companion Play stages no envelope")

        local unchangedFinal = startFlow({ TID.BROTHER }, 0)
        unchangedFinal:onOptionMouseDown(unchangedFinal.pncStartingCompanionButton)
        unchangedFinal:onOptionMouseDown(unchangedFinal.pncStartingCompanionButton)
        unchangedFinal:onOptionMouseDown(unchangedFinal.playButton)
        T.falsy(Adapter.LastPreCommit.authored,
            "open and close without edits remains unmodified")
        T.falsy(Customization.LocalEnvelope,
            "open and close without edits stages no envelope")

        -- 3-5. Open, edit, close, then re-open against a changed final player.
        local authoredFinal = startFlow({ TID.BROTHER }, 0)
        local authoredSession = Adapter.GetSession(authoredFinal)
        local originalBlueprintFingerprint
        local updatedBlueprintFingerprint
        authoredFinal:onOptionMouseDown(authoredFinal.pncStartingCompanionButton)
        T.equal(openCount >= 1, true, "final-screen Companions opens the composer")
        T.equal(openedSessions[#openedSessions], authoredSession,
            "composer uses the profession-owned logical session")
        authoredSession:SetField(TID.BROTHER, "identity.forename", "Riley")
        originalBlueprintFingerprint =
            require("PNC/Core/Identity/PNC_NPCAuthoring").Blueprint.Fingerprint(
                authoredSession:GetBlueprint(TID.BROTHER)
            )
        authoredFinal:onOptionMouseDown(authoredFinal.pncStartingCompanionButton)
        T.equal(authoredSession:GetBlueprint(TID.BROTHER).fields["identity.forename"],
            "Riley", "edit persists after the composer closes and reopens")

        descriptor.surname = "Reyes"
        descriptor.female = false
        descriptor.appearance = {
            skinTexture = "MaleBody05",
            skinColor = { r = 0.2, g = 0.3, b = 0.4 },
            hairColor = { r = 0.5, g = 0.4, b = 0.3 },
        }
        authoredFinal.surnameEntry.text = "Cruz"
        authoredFinal:onOptionMouseDown(authoredFinal.pncStartingCompanionButton)
        local resolvedBrother = authoredSession:GetSlot(TID.BROTHER).resolvedDefinition
        updatedBlueprintFingerprint =
            require("PNC/Core/Identity/PNC_NPCAuthoring").Blueprint.Fingerprint(
                authoredSession:GetBlueprint(TID.BROTHER)
            )
        T.equal(updatedBlueprintFingerprint, originalBlueprintFingerprint,
            "rebinding does not mutate stored blueprint intent")
        T.equal(resolvedBrother.identity.survivor.surname, "Cruz",
            "reopen inherits the current player surname")
        T.equal(resolvedBrother.identity.survivor.skinTexture, "MaleBody05",
            "reopen inherits the current family appearance")
        authoredFinal.playButton.onclick = capturedVanillaPlay
        authoredFinal.playButton.target = authoredFinal
        authoredFinal:setVisible(true)
        local dispatchedBack = false
        authoredFinal.backButton.onclick = function() dispatchedBack = true end
        authoredFinal:setVisible(true)
        PNC.StartingCompanionComposerUI = { IsOpen = function() return true end }
        authoredFinal.playButton.onclick(authoredFinal, authoredFinal.playButton)
        authoredFinal.backButton.onclick(authoredFinal, authoredFinal.backButton)
        authoredFinal:onKeyRelease(1)
        T.falsy(authoredFinal.vanillaNextCount, "Play is blocked while composer owns input")
        T.falsy(dispatchedBack, "cached native Back callback is blocked")
        T.falsy(authoredFinal.vanillaKey, "background key navigation is blocked")
        PNC.StartingCompanionComposerUI = nil
        local preCommitCalls, preCommit = 0, Adapter.PreCommit
        Adapter.PreCommit = function(screen)
            preCommitCalls = preCommitCalls + 1
            return preCommit(screen)
        end
        authoredFinal.playButton.onclick(authoredFinal.playButton.target, authoredFinal.playButton)
        Adapter.PreCommit = preCommit
        T.equal(preCommitCalls, 1, "the real Play callback stages once even if it cached the unpatched native method")
        T.equal(authoredFinal.vanillaNextCount, 1,
            "authored Play reaches vanilla only after staging")
        T.truthy(Adapter.LastPreCommit.authored,
            "meaningful field edit creates authored intent")
        T.truthy(Customization.LocalEnvelope,
            "authored Play stages a canonical local envelope")

        local mixedFinal = startFlow({ TID.BROTHER, TID.FRIEND }, 0)
        local mixed = Adapter.GetSession(mixedFinal)
        mixed:SetField(TID.BROTHER, "identity.forename", "Custom")
        mixed:SetField(TID.FRIEND, "identity.forename", "Discard me")
        mixed:ResetSlot(TID.FRIEND)
        mixed:RememberPreview(TID.FRIEND, mixed:GetBlueprint(TID.FRIEND))
        T.truthy(Adapter.PreCommit(mixedFinal))
        local mixedEnvelope = assert(Customization.DecodeEnvelope(Customization.LocalEnvelope))
        T.truthy(mixedEnvelope.blueprints[TID.BROTHER], "custom companion remains in spawn payload")
        T.falsy(mixedEnvelope.blueprints[TID.FRIEND], "reset companion is generated through the default server path")

        -- 6. Lover sex follows current player sex and social orientation.
        local loverFinal = startFlow({
            TID.IS_MARRIED, SocialConstants.TRAIT_IDS.GAY,
        }, 0)
        loverFinal:onOptionMouseDown(loverFinal.pncStartingCompanionButton)
        local loverSession = Adapter.GetSession(loverFinal)
        T.equal(loverSession:GetSlot(TID.IS_MARRIED).resolvedDefinition.isFemale,
            true, "gay female player receives a female lover")
        descriptor.female = false
        loverFinal:onOptionMouseDown(loverFinal.pncStartingCompanionButton)
        T.equal(loverSession:GetSlot(TID.IS_MARRIED).resolvedDefinition.isFemale,
            false, "gay male player receives a male lover")
        setTraits(profession, { TID.IS_MARRIED })
        loverFinal:onOptionMouseDown(loverFinal.pncStartingCompanionButton)
        T.equal(loverSession:GetSlot(TID.IS_MARRIED).resolvedDefinition.isFemale,
            true, "straight lover follows the current player sex")

        -- 7. Back-navigation keeps the same session and removed-slot cache.
        local backFinal = startFlow({ TID.BROTHER }, 0)
        local backSession = Adapter.GetSession(backFinal)
        backSession:SetField(TID.BROTHER, "identity.forename", "Morgan")
        setTraits(profession, { TID.SISTER })
        Adapter.HandleEvent(profession, {
            event = "trait_set_changed",
            selectedTraitIDs = { TID.SISTER },
        })
        setTraits(profession, { TID.BROTHER, TID.SISTER })
        Adapter.HandleEvent(profession, {
            event = "trait_set_changed",
            selectedTraitIDs = { TID.BROTHER, TID.SISTER },
        })
        T.equal(Adapter.GetSession(backFinal), backSession,
            "back-navigation does not create a second session")
        T.equal(backSession:GetBlueprint(TID.BROTHER).fields["identity.forename"],
            "Morgan", "removed and re-added slot restores its cached blueprint")
        T.equal(#backSession:GetActiveSlots(), 2,
            "reconciled session exposes only the selected active slots")

        -- 8. Explicit Randomize is authored and stable until used again.
        local randomFinal = startFlow({ TID.FRIEND }, 0)
        local randomSession = Adapter.GetSession(randomFinal)
        local beforeRandomize = randomSession:GetBlueprint(TID.FRIEND).generationSeed
        randomSession:RandomizeSlot(TID.FRIEND, 777)
        local randomizedSeed = randomSession:GetBlueprint(TID.FRIEND).generationSeed
        T.truthy(randomizedSeed ~= beforeRandomize,
            "explicit Randomize changes the generation seed")
        T.truthy(randomSession:HasAuthoredIntent(),
            "explicit Randomize creates authored intent")
        Adapter.ReconcileFinalScreen(randomFinal, "repeat_preview")
        T.equal(randomSession:GetBlueprint(TID.FRIEND).generationSeed, randomizedSeed,
            "repeated preview does not silently reroll")

        -- 9. Invalid authored data blocks Play and reports a useful reason.
        local invalidFinal = startFlow({ TID.BROTHER }, 0)
        local invalidSession = Adapter.GetSession(invalidFinal)
        invalidSession:SetField(TID.BROTHER, "identity.forename", "Riley")
        invalidSession:GetSlot(TID.BROTHER).blueprint.fields["identity.forename"] =
            string.rep("x", 65)
        invalidFinal:onOptionMouseDown(invalidFinal.playButton)
        T.equal(invalidFinal.vanillaNextCount, nil,
            "invalid authored customization does not begin vanilla transition")
        T.truthy(invalidFinal.pncStartingCompanionError,
            "invalid authored customization surfaces a failure reason")
        T.falsy(Customization.LocalEnvelope,
            "invalid authored customization stages no envelope")

        -- 10. Co-op uses the same explicit action and pre-commit semantics.
        local coopFinal = startFlow({ TID.BROTHER }, 1)
        T.truthy(coopFinal.pncStartingCompanionButton.enabled,
            "co-op final screen exposes the Companions action")
        coopFinal:onOptionMouseDown(coopFinal.pncStartingCompanionButton)
        local coopSession = Adapter.GetSession(coopFinal)
        coopSession:SetField(TID.BROTHER, "identity.forename", "Casey")
        coopFinal:onOptionMouseDown(coopFinal.playButton)
        T.equal(coopFinal.coopVanillaNextCount, 1,
            "co-op authored Play reaches vanilla after pre-commit")
        T.truthy(Adapter.LastPreCommit.staged,
            "co-op authored Play stages before accept")

        -- 11-12. Remote MP keeps authored intent pending until the player exists.
        PNC.Core = PNC.Core or {}
        PNC.Core.IsClientOnly = function() return true end
        PNC.Const = {
            MODULE = "ProjectHoomans",
            CMD_STARTING_COMPANION_CUSTOMIZATION = "StartingCompanionCustomization",
        }
        local sent = 0
        sendClientCommand = function()
            sent = sent + 1
        end
        local remoteFinal = startFlow({ TID.BROTHER }, 2)
        local remoteSession = Adapter.GetSession(remoteFinal)
        remoteFinal:onOptionMouseDown(remoteFinal.pncStartingCompanionButton)
        remoteSession:SetField(TID.BROTHER, "identity.forename", "Taylor")
        remoteFinal:onOptionMouseDown(remoteFinal.playButton)
        T.truthy(Adapter.PendingEnvelopes[2],
            "MP authored Play stages before the player entity exists")
        T.equal(sent, 0, "MP does not transmit before player creation")
        T.truthy(Adapter.SubmitPending(2, {}),
            "MP submits staged intent when the player exists")
        T.equal(sent, 1, "MP sends one authored customization envelope")
        T.falsy(Adapter.PendingEnvelopes[2],
            "MP pending envelope is consumed once")
    end)

    T.test("starting_companion_customization", function()
        -- uses shared kernel T
        T.addPackagePaths()
        PNC = { Identity = {} }
        T.load(T.path("ProjectHoomans", "shared", "PNC/Core/Identity/PNC_Identity.lua"))
        T.load(T.path("ProjectHoomans", "shared", "PNC/Core/Relationships/PNC_SocialProfileConstants.lua"))
        T.load(T.path("ProjectHoomans", "shared", "PNC/Core/Relationships/PNC_SocialProfileTypes.lua"))
        T.load(T.path("ProjectHoomans", "shared", "PNC/Core/Relationships/PNC_SocialTraits.lua"))

        local StartingTraits = require "PNC/Core/Traits/PNC_StartingCompanionTraits"
        local Session = require "PNC/CharacterCreation/PNC_StartingCompanionSession"
        local Authoring = require "PNC/Core/Identity/PNC_NPCAuthoring"
        local Customization = require
            "PNC/Core/Identity/PNC_StartingCompanionCustomization"
        local Blueprint = Authoring.Blueprint
        local TID = StartingTraits.IDS

        local function context(surname, female, orientation)
            return {
                playerSurname = surname,
                playerFemale = female,
                orientation = orientation,
                playerAppearance = {
                    skinTexture = "FemaleBody02",
                    skinColor = { r = 0.4, g = 0.3, b = 0.2 },
                    hairColor = { r = 0.1, g = 0.1, b = 0.1 },
                },
            }
        end

        local session = Session.New({
            sessionSeed = 111,
            context = context("Reyes", true, "straight"),
        })
        session:Reconcile(
            { TID.BROTHER, TID.IS_MARRIED },
            context("Reyes", true, "straight")
        )
        session:SetField(TID.BROTHER, "identity.forename", "Riley")
        session:SetField(TID.BROTHER, "identity.nickname", "Rye")
        session:ClearField(TID.BROTHER, "identity.nickname")
        session:SetField(TID.BROTHER, "appearance", { outfit = { mode = "none" }, slots = {
            ["base:makeup_lips"] = { mode = "item", type = "Base.MakeUp_LipsPink" },
            Tshirt = { mode = "item", type = "Base.Tshirt_Rock", itemState = { visualDecal = "RockPrint" } },
        } })

        local envelope, reason = Customization.BuildEnvelope(
            session,
            { TID.BROTHER, TID.IS_MARRIED }
        )
        T.truthy(envelope, "starter envelope builds from the canonical session")
        T.equal(envelope.schemaId, Customization.SCHEMA_ID,
            "envelope has the explicit customization schema")
        T.equal(envelope.registryFingerprint, Authoring.Registry.Fingerprint(),
            "envelope carries the canonical registry fingerprint")
        T.equal(#envelope.slots, 2, "envelope contains only selected slots")

        local decoded, decodeReason = Customization.DecodeEnvelope(envelope)
        T.truthy(decoded, "compact starter envelope decodes atomically")
        T.equal(decoded.selectedTraitIDs[1], TID.BROTHER,
            "decoded slot IDs remain canonical strings")
        T.equal(Blueprint.Get(decoded.blueprints[TID.BROTHER], "identity.forename"),
            "value", "compact codec preserves explicit values")
        T.equal(Blueprint.Get(decoded.blueprints[TID.BROTHER], "identity.nickname"),
            "clear", "compact codec preserves explicit clears")
        T.equal(Customization.Fingerprint(envelope), envelope.fingerprint,
            "envelope fingerprint is deterministic metadata")

        local badFingerprint = Authoring.Registry.Copy(envelope)
        badFingerprint.registryFingerprint = "registry:v1:incompatible"
        local rejected, rejectedReason = Customization.DecodeEnvelope(badFingerprint)
        T.falsy(rejected, "registry mismatch rejects the complete envelope")
        T.equal(rejectedReason, "customization_registry_fingerprint_mismatch",
            "registry mismatch is explicit")

        local badAuthority = Authoring.Registry.Copy(envelope)
        badAuthority.runtimeNPCID = "spoofed-runtime-id"
        rejected, rejectedReason = Customization.DecodeEnvelope(badAuthority)
        T.falsy(rejected, "authority keys are not accepted by the envelope")
        T.truthy(rejectedReason and string.find(rejectedReason, "key_invalid", 1, true),
            "spoofed authority is rejected before decode")

        local conflict = Authoring.Registry.Copy(envelope)
        conflict.slots[1].blueprint.clears[2] = true
        conflict.fingerprint = nil
        rejected, rejectedReason = Customization.DecodeEnvelope(conflict)
        T.falsy(rejected, "a compact value and clear conflict is rejected")
        T.equal(rejectedReason, "compact_value_clear_conflict",
            "compact conflict has an explicit reason")

        local sanitized, report = Customization.SanitizeBlueprint(
            Blueprint.Set(
                Blueprint.New({ id = "starter:" .. TID.BROTHER }),
                "identity.surname",
                "Spoofed"
            ),
            StartingTraits.GetDefinition(TID.BROTHER)
        )
        T.truthy(sanitized, "server sanitizer accepts the canonical blueprint shape")
        T.equal(Blueprint.Get(sanitized, "identity.surname"), "absent",
            "mandatory surname intent is removed before authoritative resolution")
        T.equal(report.rebound[1], "identity.surname",
            "sanitizer reports the relationship rebinding")

        local family = assert(Customization.SanitizeBlueprint(
            decoded.blueprints[TID.BROTHER], StartingTraits.GetDefinition(TID.BROTHER)))
        local _, familyOutfit = Blueprint.Get(family, "appearance")
        T.equal(familyOutfit.slots["base:makeup_lips"].type, "Base.MakeUp_LipsPink", "family inheritance keeps equipped makeup")
        T.equal(familyOutfit.slots.Tshirt.itemState.visualDecal, "RockPrint", "family inheritance keeps clothing variants")

        local clock = 100000
        local oldNow = PNC.Core and PNC.Core.Now
        PNC.Core = PNC.Core or {}
        PNC.Core.Now = function() return clock end
        PNC.PlayerCharacters = {
            GetCharacterUUID = function(player) return player.uuid end,
        }
        PNC.StartingCompanions = {
            Ensure = function(_, _, _, options)
                local value = options and options.blueprints
                    and options.blueprints[TID.BROTHER] or nil
                if value then
                    local _, outfit = Blueprint.Get(value, "appearance")
                    T.equal(outfit.slots["base:makeup_lips"].type, "Base.MakeUp_LipsPink",
                        "server grant receives the makeup through the validated envelope")
                end
                return true, "granted", { customized = value ~= nil }
            end,
        }
        local originalSelections = StartingTraits.ResolveSelections
        StartingTraits.ResolveSelections = function()
            return {
                StartingTraits.GetDefinition(TID.BROTHER),
                StartingTraits.GetDefinition(TID.IS_MARRIED),
            }, "selected"
        end
        package.loaded["PNC/Companions/PNC_StartingCompanionCustomizationService"] = nil
        local Service = require
            "PNC/Companions/PNC_StartingCompanionCustomizationService"
        Service.Reset()

        local player = { uuid = "char_customization" }
        local state = Service.Begin(player, player.uuid, 42)
        T.equal(state.phase, Service.PHASE_PENDING,
            "creation begins in the bounded pending state")
        T.equal(state.createdAt, clock,
            "customization deadline uses the server millisecond clock")
        local pending, pendingReason = Service.Ensure(player, player.uuid, clock)
        T.falsy(pending, "missing payload does not block character creation")
        T.equal(pendingReason, "customization_pending",
            "payload has a bounded pending window")

        local received, receivedReason = Service.Receive(player, envelope)
        T.truthy(received, "payload received before the deadline is retained")
        T.equal(receivedReason, "validated",
            "payload is validated against actual selected traits")
        local granted, grantedReason = Service.Ensure(player, player.uuid, clock)
        T.truthy(granted, "validated payload reaches the starter grant owner")
        T.equal(grantedReason, "granted", "starter owner result is preserved")
        T.equal(Service.GetState(player.uuid).phase, Service.PHASE_GRANTS_COMPLETE,
            "successful grants close the lifecycle")
        local duplicate = Service.Ensure(player, player.uuid, clock)
        T.truthy(duplicate, "reconnect is idempotent")

        Service.Reset()
        StartingTraits.ResolveSelections = function()
            return { StartingTraits.GetDefinition(TID.BROTHER) }, "selected"
        end
        local invalidEnvelope = Authoring.Registry.Copy(envelope)
        invalidEnvelope.slots[1].traitID = TID.FRIEND
        local invalidAccepted = Service.Receive(player, invalidEnvelope)
        T.falsy(invalidAccepted, "a slot for an unselected trait is rejected")
        T.equal(Service.GetState(player.uuid).phase, Service.PHASE_DEFAULTED,
            "invalid customization atomically falls back to default")

        Service.Reset()
        clock = 200000
        Service.Begin(player, player.uuid, 42)
        local beforeTimeout = Service.Ensure(player, player.uuid, clock)
        T.falsy(beforeTimeout, "timeout fallback waits only for the bounded window")
        clock = 200000 + Service.TIMEOUT_MS + 1
        local fallback, fallbackReason = Service.Ensure(player, player.uuid, clock)
        T.truthy(fallback, "timeout falls back to deterministic starter generation")
        T.equal(fallbackReason, "granted", "fallback preserves starter grant status")
        T.equal(Service.GetState(player.uuid).phase, Service.PHASE_GRANTS_COMPLETE,
            "fallback reaches grants complete")

        StartingTraits.ResolveSelections = originalSelections
        if oldNow then PNC.Core.Now = oldNow end
    end)

    T.test("starting_companion_general_collections", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local function list()
            local value = { items = {}, selected = 0, visible = false }
            function value:clear() self.items = {} end
            function value:addItem(label, item)
                self.items[#self.items + 1] = { label = label, item = item }
            end
            function value:getItem() return self.items[self.selected] end
            function value:setVisible(nextVisible) self.visible = nextVisible end
            return value
        end

        local function combo(data)
            return { selected = 1, options = { { data = data } } }
        end

        local Model = {
            TryAddSkill = function(draft, id, level)
                draft.skillLevels = draft.skillLevels or {}
                draft.skillLevels[id] = level
                return true, nil, id
            end,
            TryAddTrait = function(draft, kind, id)
                local field = kind == "npc" and "npcTraits"
                    or kind == "vanilla" and "vanillaTraits" or "dynamicTraits"
                draft[field] = draft[field] or {}
                draft[field][id] = true
                return true, nil, id
            end,
            ListAuthoredItems = function() return {} end,
            NameParts = function() return "Jane", "patz" end,
        }

        local Profile = {
            Label = function(_, value) return tostring(value) end,
            SourceHelp = function(_, value) return tostring(value) end,
        }

        ISPNCNPCAuthoringEditor = {
            fieldCapability = function() return { editable = true } end,
            Internal = {
                Model = Model,
                Presentation = Profile,
                tr = function(key, fallback) return fallback or key end,
                comboData = function(value)
                    local option = value.options and value.options[value.selected]
                    return option and option.data or nil
                end,
                collectionIDs = function(source, valueEntries)
                    local output = {}
                    for id, enabled in pairs(source or {}) do
                        if enabled == true or valueEntries and tonumber(enabled) ~= nil then
                            output[#output + 1] = tostring(id)
                        end
                    end
                    table.sort(output, function(a, b) return a < b end)
                    return output
                end,
                removeCollection = function(source, id)
                    local output = {}
                    for key, value in pairs(source or {}) do
                        if tostring(key) ~= tostring(id) and value then output[key] = value end
                    end
                    return next(output) and output or nil
                end,
            },
        }

        PNC = {
            SkillCatalog = {
                GetGroups = function()
                    return { { skills = { { id = "Farming", display = "Agriculture" } } } }
                end,
            },
            NPCTraits = {
                GetDefinitions = function()
                    return {
                        { id = "PNC_HasBrother", labelKey = "Has a Brother" },
                        { id = "PNC_Berserker", label = "Berserker" },
                    }
                end,
            },
            Translation = { GetKey = function(key, fallback) return fallback or key end },
        }
        CharacterTraitDefinition = {
            getTraits = function()
                return {
                    size = function() return 1 end,
                    get = function()
                        return {
                            getType = function()
                                return { getName = function() return "Strong" end }
                            end,
                            getLabel = function() return "Strong" end,
                        }
                    end,
                }
            end,
        }

        T.load("ProjectHoomans", "client",
            "PNC/UI/UniqueNPCEditor/PNC_UniqueNPCEditorWindow_Details.lua")

        local window = setmetatable({
            presentationMode = "companion",
            inspectorVisible = false,
            draft = {
                skillLevels = {}, npcTraits = {}, vanillaTraits = {}, dynamicTraits = {},
                authoredFields = {}, identity = { survivor = {} },
            },
            configuredDetails = list(),
            details = list(),
            removeConfiguredButton = {
                setVisible = function(self, value) self.visible = value end,
                setEnable = function(self, value) self.enabled = value end,
            },
            removeButton = { setVisible = function() end },
            resetDetailsButton = { setVisible = function() end },
        }, { __index = ISPNCNPCAuthoringEditor })
        function window:refreshPreview() end
        function window:setStatus(value) self.statusText = value end

        window.skillCombo = combo("Farming")
        window.skillLevelCombo = combo(3)
        window.npcTraitCombo = combo("PNC_Berserker")
        window.vanillaTraitCombo = combo("Strong")
        window.dynamicTraitCombo = combo("PNC_HasBrother")

        window:addSkill()
        window:addTrait("npcTrait", window.npcTraitCombo)
        window:addTrait("vanillaTrait", window.vanillaTraitCombo)
        window:addTrait("dynamicTrait", window.dynamicTraitCombo)
        T.equal(#window.configuredDetails.items, 4,
            "all configured skill and trait kinds are visible in General")
        T.equal(window.configuredDetails.items[1].label, "Agriculture",
            "skills use a human catalog label")
        for _, row in ipairs(window.configuredDetails.items) do
            T.falsy(string.find(row.label, "PNC_", 1, true),
                "normal collection rows do not expose internal IDs")
        end

        while #window.configuredDetails.items > 0 do
            window.configuredDetails.selected = 1
            window:removeSelectedConfigured()
        end
        T.equal(#window.configuredDetails.items, 0,
            "configured skills and traits can be removed from General")
    end)

    T.test("starting_companion_relationship_key_continuity", function()
        -- uses shared kernel T
        local SHARED_ROOT = T.path("ProjectHoomans", "shared", "PNC/Core/")
        local SERVER_ROOT = T.path("ProjectHoomans", "server", "PNC/")

        T.load(T.path(
            "PsychopatzCore",
            "shared",
            "PsychopatzCore/Traits/PsychopatzTraitRegistry.lua"
        ))
        PNC = {}
        T.load(SHARED_ROOT .. "Base/PNC_Core.lua")
        T.load(SHARED_ROOT .. "Base/PNC_Constants.lua")
        T.load(SHARED_ROOT .. "Identity/PNC_Identity.lua")
        T.load(SHARED_ROOT .. "Relationships/PNC_EntityRef.lua")
        T.load(SHARED_ROOT .. "Relationships/PNC_SocialProfileConstants.lua")
        T.load(SHARED_ROOT .. "Relationships/PNC_SocialProfileGenerator.lua")
        T.load(SHARED_ROOT .. "Relationships/PNC_SocialProfileTypes.lua")
        T.load(SHARED_ROOT .. "Relationships/PNC_SocialTraits.lua")
        T.load(SHARED_ROOT .. "Relationships/PNC_SocialProfileMath.lua")
        T.load(SHARED_ROOT .. "Conduct/PNC_ConductConstants.lua")
        T.load(SHARED_ROOT .. "Conduct/PNC_ConductTypes.lua")
        T.load(SHARED_ROOT .. "Conduct/PNC_ConductMath.lua")
        T.load(SHARED_ROOT .. "Factions/PNC_FactionConstants.lua")
        T.load(SHARED_ROOT .. "Factions/PNC_FactionArchetypes.lua")
        T.load(SHARED_ROOT .. "Factions/PNC_FactionEmblems.lua")
        T.load(SHARED_ROOT .. "Factions/PNC_FactionTypes.lua")
        T.load(SHARED_ROOT .. "Relationships/PNC_RelationshipConstants.lua")
        T.load(SHARED_ROOT .. "Relationships/PNC_RelationshipStates.lua")
        T.load(SHARED_ROOT .. "Relationships/PNC_RelationshipTypes.lua")
        T.load(SHARED_ROOT .. "Relationships/PNC_RelationshipMath.lua")
        T.load(SHARED_ROOT .. "Base/PNC_Types.lua")
        T.load(SHARED_ROOT .. "Relationships/PNC_Relationships.lua")

        PNC.Core.IsAuthority = function() return true end
        PNC.Registry = {
            Data = {},
            MarkDirty = function() return true end,
        }
        PNC.Registry.Get = function(id)
            return PNC.Registry.Data[tostring(id)]
        end
        T.load(SERVER_ROOT .. "Social/PNC_RelationshipService.lua")

        PNC.StartingCompanions = {}
        PNC.StartingCompanionServiceInternal = {}
        PNC.StartingCompanionTraits = {}
        PNC.PlayerCharacters = {}
        PNC.PlayerCharacters.GetEntityKey = function(_, context)
            return PNC.EntityRef.ForPlayerIdentity(
                "sp_slot_0",
                context and context.characterUUID or "char_player"
            )
        end
        T.load(SERVER_ROOT ..
            "Companions/StartingCompanionService/PNC_StartingCompanionService_Core.lua")
        T.load(SERVER_ROOT ..
            "Companions/StartingCompanionService/PNC_StartingCompanionService_Assignment.lua")

        local player = {}
        local character = {
            uuid = "char_player",
            accountIdentity = "Bob",
            accountKey = "sp_slot_0",
        }
        local playerKey = PNC.EntityRef.ForPlayerIdentity(
            "sp_slot_0",
            character.uuid
        )
        local legacyKey = PNC.EntityRef.ForPlayerIdentity(
            character.accountIdentity,
            character.uuid
        )

        local function newNPC(id)
            local record = {
                id = id,
                alive = true,
                social = PNC.RelationshipTypes.NewSocialState(),
            }
            PNC.Registry.Data[id] = record
            return record
        end

        local newNPCRecord = newNPC("npc_new_companion")
        local H = PNC.StartingCompanionServiceInternal
        H.ApplyLifelongKnowledge(
            player,
            character,
            newNPCRecord.id,
            { id = "PNC_HasBrother", relationshipKind = "brother" },
            12
        )
        local newRelationship = PNC.Relationships.Get(
            newNPCRecord.id,
            playerKey
        )
        T.truthy(newRelationship, "new companion uses the canonical player key")
        T.equal(newRelationship.approval, 85,
            "new companion relationship is visible through canonical lookup")
        T.equal(newRelationship.respect, 70,
            "new companion respect is visible through canonical lookup")
        T.equal(newRelationship.familiarity, 100,
            "new companion familiarity is visible through canonical lookup")
        T.equal(PNC.Relationships.Get(newNPCRecord.id, legacyKey), nil,
            "new companion does not write the legacy player key")
    end)

    T.test("starting_companion_shared_adapter", function()
        local F = require('tests/support/pnc_authoring_session')()
        local T, StartingTraits, Session, Adapter = F.T, F.StartingTraits, F.Session, F.Adapter
        local Authoring, Blueprint, Model, TID, context, copy = F.Authoring, F.Blueprint, F.Model, F.TID, F.context, F.copy
        local session = Session.New({ sessionSeed = 123, context = context(
            "Reyes", true, "straight") })
        session:Reconcile({ TID.BROTHER }, context("Reyes", true, "straight"))
        local adapter = Adapter.New(session, TID.BROTHER)
        local initialFingerprint = Blueprint.Fingerprint(session:GetBlueprint(TID.BROTHER))
        local draft = adapter:BuildDraft()
        T.truthy(draft, "shared adapter builds a resolved authoring draft")
        T.equal(draft.appearance.outfit.mode, "random", "new companions inherit a clothed default without authoring an override")
        local initialPreviewIdentity = adapter:PreviewIdentity()
        local initialGenerationIdentity = adapter:PreviewGenerationIdentity()
        T.contains(initialPreviewIdentity, TID.BROTHER,
            "preview identity contains the active companion trait")
        T.contains(initialPreviewIdentity, tostring(draft.previewSeed),
            "preview identity contains the generation seed")
        T.truthy(string.find(initialPreviewIdentity, "context:", 1, true),
            "preview identity contains a context fingerprint")
        T.falsy(adapter:CommitDraft(draft),
            "opening and closing without edits does not author customization")
        T.equal(Blueprint.Fingerprint(session:GetBlueprint(TID.BROTHER)),
            initialFingerprint, "no-op presentation preserves blueprint intent")

        draft.identity.survivor.forename = "Riley"
        draft.identity.survivor.surname = "Spoofed"
        draft.identity.nickname = "Rye"
        draft.displayName = "Riley Spoofed"
        T.truthy(adapter:CommitDraft(draft),
            "shared adapter commits an edited identity and nickname")
        local blueprint = session:GetBlueprint(TID.BROTHER)
        local forenameState, forename = Blueprint.Get(blueprint, "identity.forename")
        local nicknameState, nickname = Blueprint.Get(blueprint, "identity.nickname")
        local surnameState = Blueprint.Get(blueprint, "identity.surname")
        T.equal(forenameState, "value", "first name remains canonical")
        T.equal(forename, "Riley", "first name edit round-trips")
        T.equal(nicknameState, "value", "nickname remains canonical")
        T.equal(nickname, "Rye", "nickname edit round-trips")
        T.equal(surnameState, "absent",
            "relationship surname cannot become authored through the adapter")

        local visualDraft = adapter:BuildDraft()
        local generationSeed = visualDraft.previewSeed
        visualDraft.identity.survivor.hairModel = "Long"
        visualDraft.appearanceAuthored.hairModel = true
        T.truthy(adapter:FieldCapability("appearance.hairStubble").editable, "companion scalp stubble is editable")
        T.truthy(adapter:FieldCapability("appearance.beardStubble").editable, "companion beard stubble is editable")
        visualDraft.identity.survivor.hairStubble = true
        visualDraft.identity.survivor.beardStubble = true
        visualDraft.identity.survivor.chestHair = true
        visualDraft.appearanceAuthored.hairStubble = true
        visualDraft.appearanceAuthored.beardStubble = true
        visualDraft.appearanceAuthored.chestHair = true
        T.truthy(adapter:CommitDraft(visualDraft),
            "shared adapter commits a visual field edit")
        local visualBlueprint = session:GetBlueprint(TID.BROTHER)
        local hairState, hair = Blueprint.Get(
            visualBlueprint, "appearance.hairModel")
        local seedState, seedValue = Blueprint.Get(visualBlueprint, "identity.forename")
        T.equal(hairState, "value", "hair edit remains canonical")
        T.equal(hair, "Long", "hair edit round-trips through the session")
        local resolvedStubble = adapter:BuildDraft().identity.survivor
        T.equal(resolvedStubble.hairStubble, true, "companion scalp stubble survives session resolution")
        T.equal(resolvedStubble.beardStubble, true, "companion beard stubble survives session resolution")
        T.equal(resolvedStubble.chestHair, true, "companion chest hair survives session resolution")
        T.equal(seedState, "value", "unrelated identity remains authored")
        T.equal(seedValue, "Riley", "visual edit does not reroll unrelated values")
        T.equal(visualBlueprint.generationSeed, generationSeed,
            "visual edit does not advance the generation seed")
        T.equal(adapter:PreviewGenerationIdentity(), initialGenerationIdentity,
            "ordinary visual edit preserves preview generation identity")
        T.truthy(adapter:PreviewIdentity() ~= initialPreviewIdentity,
            "ordinary visual edit changes full preview identity")

        local randomizedBlueprint = session:RandomizeSlot(TID.BROTHER)
        local randomizedSeed = randomizedBlueprint.generationSeed
        local randomizedIdentity = adapter:PreviewIdentity()
        T.truthy(randomizedSeed ~= generationSeed,
            "explicit randomize changes the canonical generation seed")
        T.truthy(randomizedIdentity ~= initialPreviewIdentity,
            "explicit randomize changes the preview identity")
        T.equal(adapter.traitID, TID.BROTHER,
            "randomize keeps the adapter bound to the selected companion")

        local reboundFingerprint = Blueprint.Fingerprint(
            session:GetBlueprint(TID.BROTHER))
        session:Refresh(context("Cruz", false, "straight"))
        local rebound = adapter:BuildDraft()
        local _, reboundSurname = Model.NameParts(rebound)
        T.equal(reboundSurname, "Cruz",
            "player surname rebinding updates the shared preview")
        T.equal(rebound.isFemale, false,
            "brother sex remains relationship-derived")
        T.equal(rebound.identity.survivor.skinTexture, "MaleBody03",
            "family appearance rebinding updates the shared preview")
        T.equal(Blueprint.Fingerprint(session:GetBlueprint(TID.BROTHER)),
            reboundFingerprint, "rebinding does not mutate stored blueprint intent")
        T.falsy(adapter:CommitDraft(rebound),
            "rebinding alone does not author generated relationship values")

        local second = adapter:BuildDraft()
        T.equal(second.previewSeed, rebound.previewSeed,
            "ordinary refresh keeps deterministic generation state")

        local Loadout = require "PNC/UI/NPCAuthoring/PNC_NPCAuthoringLoadout"
        local loadoutDraft = adapter:BuildDraft()
        local stableSeed = loadoutDraft.previewSeed
        T.truthy(Loadout.SetSlot(loadoutDraft, { kind = "held", id = "primary" },
            { type = "Base.Axe", stack = 1 }), "held item edits canonical startingItems")
        T.truthy(adapter:CommitDraft(loadoutDraft), "held item persists through companion adapter")
        local _, held = Blueprint.Get(session:GetBlueprint(TID.BROTHER), "startingItems")
        T.equal(held[1].type, "Base.Axe", "held type is stored in blueprint")
        T.equal(held[1].equipSlot, "primary", "held slot is stored in blueprint")
        local roundTrip = adapter:BuildDraft()
        T.equal(roundTrip.startingItems[1].type, "Base.Axe", "held item survives resolved refresh")
        T.equal(roundTrip.previewSeed, stableSeed, "loadout changes preserve seed")
        T.falsy(adapter:CommitDraft(roundTrip), "loadout refresh is not another authored edit")
        T.truthy(Loadout.SetSlot(roundTrip, { kind = "carry", id = "new" },
            { type = "Base.WaterBottle", stack = 3, preferredContainer = "bag" }), "carried item authoring")
        T.truthy(adapter:CommitDraft(roundTrip), "carried item commits")
        local serialized = Blueprint.Serialize(session:GetBlueprint(TID.BROTHER))
        local restored = Blueprint.Deserialize(serialized)
        local _, inventory = Blueprint.Get(restored, "startingItems")
        T.equal(#inventory, 2, "loadout survives serialized preset payload")
        T.equal(inventory[2].stack, 3, "quantity survives preset payload")
        T.equal(inventory[2].preferredContainer, "bag", "container intent survives preset payload")
        local cleared = adapter:BuildDraft()
        T.truthy(Loadout.SetSlot(cleared, { kind = "held", id = "primary" }), "held clear is explicit")
        T.truthy(adapter:CommitDraft(cleared), "held clear commits")
        local afterClear = adapter:BuildDraft()
        T.equal(#afterClear.startingItems, 1, "clearing a hand preserves carried items")
        T.truthy(Loadout.SetSlot(afterClear, { kind = "item", id = afterClear.startingItems[1].key }), "remove final carried item")
        T.truthy(adapter:CommitDraft(afterClear), "empty inventory intent commits")
        local emptyState = Blueprint.Get(session:GetBlueprint(TID.BROTHER), "startingItems")
        T.equal(emptyState, "clear", "empty loadout cannot resurrect previous authored items")

        -- Free-sex companion traits accept both concrete choices; fixed family and
        -- orientation policies remain authoritative through preview and serialization.
        session:Reconcile({ TID.FRIEND, TID.BROTHER }, context("Reyes", true, "straight"))
        local friend = Adapter.New(session, TID.FRIEND)
        T.truthy(friend:FieldCapability("identity.isFemale").editable, "Friend gender is editable")
        T.truthy(session:SetField(TID.FRIEND, "identity.isFemale", false), "free-sex policy accepts an explicit male default")
        for _, female in ipairs({ true, false }) do
            local selected = friend:BuildDraft()
            selected.isFemale = female
            friend:CommitDraft(selected)
            T.equal(session:GetSlot(TID.FRIEND).resolvedDefinition.isFemale, female, "friend gender choice survives resolution")
            local state, value = Blueprint.Get(session:GetBlueprint(TID.FRIEND), "identity.isFemale")
            T.equal(state, "value", "friend gender is authored")
            T.equal(value, female, "false male value is preserved")
            local serialized = Blueprint.Serialize(session:GetBlueprint(TID.FRIEND))
            local decoded = Blueprint.Deserialize(serialized)
            local _, restoredGender = Blueprint.Get(decoded, "identity.isFemale")
            T.equal(restoredGender, female, "friend gender round trips in canonical presets")
        end
        local freeFingerprint = Blueprint.Fingerprint(session:GetBlueprint(TID.FRIEND))
        session:Refresh(context("Changed", false, "gay"))
        T.equal(session:GetSlot(TID.FRIEND).resolvedDefinition.isFemale, false, "player sex/orientation cannot override a selected friend gender")
        T.equal(Blueprint.Fingerprint(session:GetBlueprint(TID.FRIEND)), freeFingerprint, "context rebinding does not rewrite friend intent")
        local trace = Authoring.Resolver.AttachIdentityTrace({}, { isFemale = false, survivor = {} })
        T.equal(trace.fields['identity.isFemale'].value, false, "trace preserves male values")

        -- Exercise the real policy-aware visual transaction with controlled native
        -- materialization at the runtime boundary, never changing nonvisual defaults.
        local savedEnsure, savedPortrait = Model.EnsureRuntimeRecord, Model.BuildPortraitSpec
        Model.EnsureRuntimeRecord = function() return { inventory = { items = { shirt = { type = "Base.VariationShirt", wornSlot = "Torso", itemState = { visualTextureChoice = 2 } } } } } end
        Model.BuildPortraitSpec = function() return { appearance = { hairModel = "Short", beardModel = "", skinTexture = "MaleBody02",
            hairColor = { r = .2, g = .3, b = .4 }, skinColor = { r = .5, g = .5, b = .5 } } } end
        local oldSeed = session:GetBlueprint(TID.FRIEND).generationSeed
        local beforeName = session:GetSlot(TID.FRIEND).resolvedDefinition.displayName
        T.truthy(friend:VaryLook(), "explicit companion variation uses the canonical transaction")
        T.equal(session:GetBlueprint(TID.FRIEND).generationSeed, oldSeed, "visual variation preserves the biography generation seed")
        T.equal(session:GetSlot(TID.FRIEND).resolvedDefinition.displayName, beforeName, "visual variation preserves name")
        T.equal(session:GetSlot(TID.FRIEND).resolvedDefinition.isFemale, false, "visual variation preserves selected gender")
        local _, variedHair = Blueprint.Get(session:GetBlueprint(TID.FRIEND), "appearance.hairModel")
        T.equal(variedHair, "Short", "concrete generated visual fields are authored")
        local _, wardrobe = Blueprint.Get(session:GetBlueprint(TID.FRIEND), "appearance")
        T.equal(wardrobe.slots.Torso.type, "Base.VariationShirt", "fallback generated wardrobe is frozen into concrete slots")
        T.equal(wardrobe.slots.Torso.itemState.visualTextureChoice, 2, "concrete wardrobe preserves its reviewed native visual state")
        local brotherAdapter = Adapter.New(session, TID.BROTHER)
        T.falsy(brotherAdapter:FieldCapability("identity.isFemale").editable, "fixed-sex family gender remains locked")
        T.truthy(brotherAdapter:VaryLook(), "family look can vary within relationship rules")
        T.equal(Blueprint.Get(session:GetBlueprint(TID.BROTHER), "appearance.skinTexture"), "absent", "variation never authors inherited family skin")
        T.equal(Blueprint.Get(session:GetBlueprint(TID.BROTHER), "appearance.hairColor"), "absent", "variation never authors inherited family hair color")
        local beforeFailure = Blueprint.Fingerprint(session:GetBlueprint(TID.FRIEND))
        Model.EnsureRuntimeRecord = function() return nil, "preview_unavailable" end
        local failed, why = friend:VaryLook()
        T.falsy(failed, "failed native materialization rejects variation")
        T.equal(why, "preview_unavailable", "variation explains materialization failure")
        T.equal(Blueprint.Fingerprint(session:GetBlueprint(TID.FRIEND)), beforeFailure, "failed variation leaves accepted state unchanged")
        Model.EnsureRuntimeRecord, Model.BuildPortraitSpec = savedEnsure, savedPortrait

        local previewSession = Session.New({ sessionSeed = 821, context = context("Reyes", true, "straight") })
        previewSession:Reconcile({ TID.BROTHER }, context("Reyes", true, "straight"))
        local previewAdapter = Adapter.New(previewSession, TID.BROTHER)
        local shown = {
            runtime = { previewVisualSnapshot = { appearance = {
                hairModel = "Long", beardModel = "", skinTexture = "MaleBody05",
            } } },
            inventory = { items = { shirt = {
                type = "Base.Shirt", wornSlot = "Shirt",
                itemState = { visualFullType = "Base.Shirt", visualTextureChoice = 2 },
            } } },
        }
        previewAdapter:RememberPreview(shown)
        T.truthy(previewSession:HasPreviewLook(), "a displayed default look is eligible for spawn packaging")
        T.falsy(previewSession:HasAuthoredIntent(), "preview does not mutate the editing blueprint")
        local packed = previewSession:FinalBlueprints()[TID.BROTHER]
        local _, packedHair = Blueprint.Get(packed, "appearance.hairModel")
        local _, packedClothing = Blueprint.Get(packed, "appearance")
        local _, packedBeard = Blueprint.Get(packed, "appearance.beardModel")
        T.equal(packedBeard, "", "a clean-shaven preview stays clean-shaven")
        T.equal(packedHair, "Long", "spawn carries native hair shown to the user")
        T.equal(packedClothing.slots.Shirt.itemState.visualTextureChoice, 2, "spawn carries shown item variant")
        T.equal(Blueprint.Get(packed, "appearance.skinTexture"), "absent", "family appearance stays policy-bound")
        previewSession:Reconcile({ TID.BROTHER }, context("Cruz", true, "straight"))
        T.truthy(previewSession:HasPreviewLook(), "current player surname can rebind without losing the wardrobe")
        T.equal(previewSession:GetSlot(TID.BROTHER).resolvedDefinition.identity.survivor.surname, "Cruz")
        previewSession:RandomizeSlot(TID.BROTHER)
        T.falsy(previewSession:HasPreviewLook(), "randomization invalidates the old look")
    end)

    T.test("starting_companion", function()
        -- uses shared kernel T
        local SERVER_ROOT =
            T.path("ProjectHoomans", "server", "PNC/")

        local record = {
            uuid = "char_online_survivor",
            accountIdentity = "steam_123",
            startingCompanions = { resolved = false, grants = {} },
        }
        local npcs = {}
        local spawnCount = 0
        local assignCount = 0
        local relationshipCount = 0
        local relationshipKeys = {}
        local knowledgeCount = 0
        local commitCount = 0
        local randomSequence = 1000
        ZombRand = function(maximum)
            randomSequence = randomSequence + 1
            return randomSequence % maximum
        end
        local specs = {
            { id = "PNC_HasBrother", relationshipKind = "brother", sex = "male",
                sharesSurname = true, sharesAppearance = true },
            { id = "PNC_HasSister", relationshipKind = "sister", sex = "female",
                sharesSurname = true, sharesAppearance = true },
            { id = "PNC_HasMom", relationshipKind = "mother", sex = "female",
                sharesSurname = true, sharesAppearance = true },
            { id = "PNC_HasDad", relationshipKind = "father", sex = "male",
                sharesSurname = true, sharesAppearance = true },
            { id = "PNC_IsMarried", relationshipKind = "lover", sex = "orientation",
                sharesSurname = true },
            { id = "PNC_HasFriend", relationshipKind = "friend", sex = "random",
                sharesSurname = false },
        }
        local byID = {}
        for _, spec in ipairs(specs) do byID[spec.id] = spec end

        PNC = {
            StartingCompanionTraits = {
                DEFINITIONS = specs,
                GetDefinition = function(id) return byID[id] end,
                ResolveSelections = function() return specs, "selected" end,
                ResolveCompanionFemale = function(spec, survivorFemale, orientation, roll)
                    if spec.sex == "female" then return true end
                    if spec.sex == "male" then return false end
                    if spec.sex == "random" then return roll end
                    if orientation == "gay" then return survivorFemale end
                    if orientation == "bisexual" then return roll end
                    return not survivorFemale
                end,
            },
            Identity = {
                NormalizeSeed = function() return 41 end,
                Index = function() return 2 end,
                GetCharacterAppearance = function()
                    return {
                        skinColor = { r = 0.44, g = 0.31, b = 0.22 },
                        hairColor = { r = 0.12, g = 0.07, b = 0.03 },
                        skinTexture = "FemaleBody03",
                    }
                end,
                GenerateResolvedIdentity = function(definition)
                    return {
                        displayName = "Casey Random",
                        isFemale = definition.isFemale,
                        survivor = {
                            forename = "Casey",
                            surname = "Random",
                            skinColor = { r = 0.8, g = 0.7, b = 0.6 },
                            hairColor = { r = 0.6, g = 0.5, b = 0.4 },
                            skinTexture = "MaleBody01",
                        },
                    }
                end,
            },
            Registry = {
                Data = npcs,
                Loaded = false,
                Internal = {},
                Get = function(id) return npcs[id] end,
                MarkDirty = function() end,
            },
            PlayerCharacterTypes = {
                NormalizeStartingCompanionState = function(value)
                    return value or { resolved = false, grants = {} }
                end,
            },
            PlayerCharacters = {
                GetRegistryRecord = function() return record end,
                GetEntityKey = function(_, context)
                    return "player:canonical:" .. record.uuid, "resolved"
                end,
                ApplyStartingCompanionState = function(_, value)
                    record.startingCompanions = value
                    return true, "updated", value
                end,
                Save = function() return true end,
            },
            SocialProfiles = {
                GetPlayerProfile = function() return { orientation = "gay" } end,
            },
            API = {
                Spawn = function(definition)
                    spawnCount = spawnCount + 1
                    local npc = {
                        id = definition.id,
                        isFemale = definition.isFemale,
                        identity = definition.identity,
                        name = definition.identity.displayName,
                        generation = definition.generation,
                        alive = true,
                    }
                    npcs[definition.id] = npc
                    return npc
                end,
            },
            Recruitment = {
                Assign = function(player, npc)
                    assignCount = assignCount + 1
                    npc.recruited = true
                    npc.ownerUsername = player:getUsername()
                    npc.affiliation = {
                        factionID = "faction_player",
                        communityID = "community_player",
                    }
                    return true, "recruited"
                end,
            },
            Factions = {
                GetPlayerFaction = function() return { id = "faction_player" } end,
                GetNPCAffiliation = function(npc)
                    return npcs[npc] and npcs[npc].affiliation or nil
                end,
            },
            Communities = {
                GetNPCCommunity = function(npc)
                    local affiliation = npcs[npc] and npcs[npc].affiliation or nil
                    return affiliation and affiliation.communityID
                        and {
                            id = affiliation.communityID,
                            factionID = affiliation.factionID,
                            status = "active",
                        } or nil
                end,
            },
            Relationships = {
                SetInitialBaseline = function(_, targetKey, standing)
                    relationshipCount = relationshipCount + 1
                    relationshipKeys[#relationshipKeys + 1] = targetKey
                    T.equal(standing.familiarity >= 90, true,
                        "lifelong familiarity baseline")
                    return {}
                end,
            },
            NPCKnowledge = {
                DiscoverAllForPlayer = function()
                    knowledgeCount = knowledgeCount + 1
                    return { revealed = { "identity.name" } }
                end,
                BuildPlayerSnapshotForPlayer = function() return {} end,
            },
            Network = {
                SendNPCKnowledge = function() end,
                BroadcastRecord = function() end,
            },
            PersistenceCoordinator = {
                Commit = function()
                    commitCount = commitCount + 1
                    return true, "committed"
                end,
            },
            EntityRef = {
                ForPlayerIdentity = function(account, uuid)
                    return "player:" .. account .. ":" .. uuid
                end,
            },
            Const = {
                TACTICAL_CLASS_NEUTRAL = "neutral",
                MODDATA_NPC_PREFIX = "PNC_npc",
            },
            Persistence = { Reset = {} },
            Core = { Now = function() return 1000 end, LogInfo = function() end },
        }

        local player = {
            getUsername = function() return "OnlinePlayer" end,
            getX = function() return 10 end,
            getY = function() return 20 end,
            getZ = function() return 0 end,
            isFemale = function() return true end,
            getDescriptor = function()
                return {
                    getSurname = function() return "SurvivorFamily" end,
                    isFemale = function() return true end,
                }
            end,
        }

        T.load("ProjectHoomans", "shared", "PNC/Core/Identity/PNC_Identity_ID.lua")
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Registry/PNC_Registry/PNC_Registry_StorageCore.lua"
        )
        T.load(SERVER_ROOT .. "Companions/PNC_StartingCompanionService.lua")

        local granted, reason, result = PNC.StartingCompanions.Ensure(
            player, record.uuid, 12
        )
        T.equal(granted, true, "first ensure grants all companions")
        T.equal(reason, "granted", "first ensure result")
        T.equal(#result.npcIDs, 6, "six selected companions returned")
        T.equal(spawnCount, 6, "one NPC per selected trait")
        T.equal(assignCount, 6, "all companions assigned")
        T.equal(relationshipCount, 6, "all relationships initialized")
        for _, key in ipairs(relationshipKeys) do
            if type(key) == "string" then
                T.equal(key, "player:canonical:" .. record.uuid,
                    "relationships use the canonical player entity key")
            end
        end
        T.equal(knowledgeCount, 6, "all dossiers initialized")
        T.equal(commitCount, 13, "selection, ID assignment, and each grant committed")
        for _, npcID in ipairs(result.npcIDs) do
            T.truthy(string.match(npcID,
                "^npc[%a%d]+_[0-9A-Z][0-9A-Z][0-9A-Z][0-9A-Z]$"),
                "trait companion uses readable collision-safe ID")
            T.truthy(string.match(npcID, "^npcCasey"),
                "trait companion ID uses generated identity name")
            T.truthy(string.match(PNC.Registry.StorageKeyForID(npcID), "^hoomans%.npc_ext:b%d%d:" .. npcID .. "$"),
                "trait companion uses canonical shard key")
        end

        local brother = npcs[record.startingCompanions.grants.PNC_HasBrother.npcID]
        local sister = npcs[record.startingCompanions.grants.PNC_HasSister.npcID]
        local mom = npcs[record.startingCompanions.grants.PNC_HasMom.npcID]
        local dad = npcs[record.startingCompanions.grants.PNC_HasDad.npcID]
        local lover = npcs[record.startingCompanions.grants.PNC_IsMarried.npcID]
        local friend = npcs[record.startingCompanions.grants.PNC_HasFriend.npcID]
        T.equal(brother.generation.source, "starting_companion_trait",
            "trait generation source persisted on the record")
        T.equal(brother.generation.traitID, "PNC_HasBrother",
            "trait generation ID persisted on the record")
        T.equal(brother.generation.playerCharacterUUID, record.uuid,
            "trait generation owner persisted on the record")
        for _, familyMember in ipairs({ brother, sister, mom, dad }) do
            T.equal(familyMember.identity.survivor.surname, "SurvivorFamily",
                "blood relative shares player surname")
            T.equal(familyMember.identity.survivor.skinColor.r, 0.44,
                "blood relative shares player skin color")
            T.equal(familyMember.identity.survivor.skinColor.g, 0.31,
                "blood relative shares player skin color green channel")
            T.equal(familyMember.identity.survivor.hairColor.b, 0.03,
                "blood relative shares player hair color")
            local expectedTexture = familyMember.isFemale
                and "FemaleBody03" or "MaleBody03"
            T.equal(familyMember.identity.survivor.skinTexture, expectedTexture,
                "blood relative shares player skin texture index")
        end
        T.equal(lover.identity.survivor.surname, "SurvivorFamily",
            "married lover shares player surname")
        T.equal(friend.identity.survivor.surname, "Random",
            "friend keeps independently generated surname")
        T.equal(lover.isFemale, true,
            "gay female survivor receives female lover")

        brother.identity.survivor.skinColor = { r = 0.1, g = 0.1, b = 0.1 }
        brother.identity.survivor.skinTexture = "MaleBody01"
        brother.isFemale = nil
        record.startingCompanions.grants.PNC_HasBrother.enrichmentVersion = 4
        granted, reason = PNC.StartingCompanions.Ensure(
            player, record.uuid, 13
        )
        T.equal(granted, true, "existing blood relative is enriched")
        T.equal(reason, "granted", "existing blood relative enrichment result")
        T.equal(brother.identity.survivor.skinColor.r, 0.44,
            "existing blood relative receives player skin color")
        T.equal(brother.identity.survivor.skinTexture, "MaleBody03",
            "existing blood relative receives player skin texture")

        granted, reason = PNC.StartingCompanions.Ensure(
            player, record.uuid, 15
        )
        T.equal(granted, false, "reconnect does not grant again")
        T.equal(reason, "granted", "reconnect sees persisted grants")
        T.equal(spawnCount, 6, "reconnect creates no duplicates")
        T.equal(assignCount, 6, "reconnect performs no reassignment")

        -- Existing grants repair a stale faction/community link exactly once.
        lover.affiliation = nil
        record.startingCompanions.grants.PNC_IsMarried.enrichmentVersion =
            PNC.StartingCompanions.ENRICHMENT_VERSION
        granted, reason = PNC.StartingCompanions.Ensure(
            player, record.uuid, 16
        )
        T.equal(granted, true, "stale enrollment is repaired")
        T.equal(reason, "granted", "repair completes grant")
        T.equal(assignCount, 7, "only stale companion is reassigned")
        granted, reason = PNC.StartingCompanions.Ensure(
            player, record.uuid, 17
        )
        T.equal(granted, false, "completed repair is not repeated")
        T.equal(reason, "granted", "completed repair remains resolved")
        T.equal(assignCount, 7, "repair performs no per-frame reassignment")
        T.equal(
            record.startingCompanions.grants.PNC_HasBrother.relationshipKeyVersion,
            1,
            "existing grant records relationship key repair version"
        )
        local stableCommitCount = commitCount
        for frame = 1, 120 do
            PNC.StartingCompanions.Ensure(player, record.uuid, 17 + frame)
        end
        T.equal(assignCount, 7,
            "steady lifecycle checks never repeat companion assignment")
        T.equal(commitCount, stableCommitCount,
            "steady lifecycle checks never save companion state per frame")
    end)

    T.test("starting_companion_state_normalization", function()
        -- uses shared kernel T
        local SHARED_ROOT = T.path("ProjectHoomans", "shared", "PNC/Core/")

        PNC = {}
        T.load(T.path(
            "PsychopatzCore",
            "shared",
            "PsychopatzCore/Traits/PsychopatzTraitRegistry.lua"
        ))
        T.load(SHARED_ROOT .. "Base/PNC_Core.lua")
        T.load(SHARED_ROOT .. "Base/PNC_Constants.lua")
        T.load(SHARED_ROOT .. "Identity/PNC_PlayerCharacterConstants.lua")
        T.load(SHARED_ROOT .. "Identity/PNC_PlayerCharacterTypes.lua")

        local normalized = PNC.PlayerCharacterTypes.NormalizeStartingCompanionState({
            resolved = true,
            grants = {
                PNC_HasBrother = {
                    status = "granted",
                    traitID = "PNC_HasBrother",
                    npcID = "npc_brother",
                    enrichmentVersion = 5,
                    relationshipKeyVersion = 1,
                },
            },
        })

        T.equal(
            normalized.grants.PNC_HasBrother.relationshipKeyVersion,
            1,
            "starting-companion normalization preserves relationship key version"
        )
    end)

    T.test("starting_companion_ui_interaction", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local function button(definition)
            local value = {
                internal = definition.id,
                title = definition.title,
                visible = true,
                enabled = true,
            }
            function value:setVisible(nextVisible) self.visible = nextVisible end
            function value:setEnable(enabled) self.enabled = enabled end
            function value:setEnabled(enabled) self.enabled = enabled end
            function value:setTitle(nextTitle) self.title = nextTitle end
            function value:getTitle() return self.title end
            return value
        end

        local function label(_, x, y, height, name)
            local value = { x = x, y = y, height = height, name = name, visible = true }
            function value:setVisible(nextVisible) self.visible = nextVisible end
            function value:setName(nextName) self.name = nextName end
            function value:initialise() end
            return value
        end

        local function combo()
            local value = { options = {}, selected = 0, visible = true }
            function value:initialise() end
            function value:instantiate() end
            function value:setVisible(nextVisible) self.visible = nextVisible end
            function value:setEnabled(enabled) self.enabled = enabled end
            function value:setEnable(enabled) self.enabled = enabled end
            function value:clear()
                self.options = {}
                self.selected = 0
            end
            function value:addOptionWithData(text, data)
                self.options[#self.options + 1] = { text = text, label = text, data = data }
            end
            function value:selectData(data)
                self.selected = 0
                for index, option in ipairs(self.options) do
                    if option.data == data then
                        self.selected = index
                        return
                    end
                end
            end
            function value:invokeChange()
                return self.onChange(self.target, self)
            end
            return value
        end

        local function keyValueList()
            local value = { items = {}, currentTraitID = nil }
            function value:clear() self.items = {} end
            function value:addItem(labelText, item)
                self.items[#self.items + 1] = { label = labelText, item = item }
            end
            return value
        end

        local UI = {
            Layout = {},
            CreateButton = function(_, definition) return button(definition) end,
            CreateKeyValueList = function() return keyValueList() end,
            AddKeyValue = function(list, labelText, valueText)
                list:addItem(labelText, { label = labelText, value = valueText })
            end,
            SetLabelText = function(target, value) target:setName(value) end,
            NewWindow = function() return nil end,
        }
        function UI.Layout.Pixels(value) return value end
        function UI.Layout.Flow(controls, rect)
            for index, control in ipairs(controls) do UI.Layout.SetBounds(control, rect.x + (index - 1) * 110, rect.y, 100, 32) end
            return { bottom = rect.y + 32 }
        end
        function UI.Layout.SetBounds(control, x, y, width, height)
            if not control then return end
            control.x, control.y = x, y
            control.width, control.height = width, height
        end

        PsychopatzCore = { UI = UI }
        UIFont = { Small = 1 }

        local BaseWindow = {}
        BaseWindow.__index = BaseWindow
        function BaseWindow:derive(name)
            local class = { Type = name }
            class.__index = class
            setmetatable(class, { __index = self })
            return class
        end
        function BaseWindow:new(x, y, width, height, options)
            local object = {
                x = x, y = y, width = width, height = height,
                options = options or {}, children = {}, uiScale = 1,
            }
            return setmetatable(object, self)
        end
        function BaseWindow:initialise() end
        function BaseWindow:createChildren() end
        function BaseWindow:addChild(child) self.children[#self.children + 1] = child end
        function BaseWindow:setVisible(value) self.visible = value end
        function BaseWindow:removeFromUIManager() self.removed = true end
        function BaseWindow:bringToTop() self.broughtToTop = true end
        function BaseWindow:getContentRect(options)
            options = options or {}
            local top = options.top or 30
            return { x = 8, y = top, width = self.width - 16, height = self.height - top - (options.bottom or 8) }
        end
        function BaseWindow:close() self:setVisible(false) end
        PsychopatzFixedWindow = BaseWindow:derive("PsychopatzFixedWindow")

        ISComboBox = { new = function() return combo() end }
        ISLabel = { new = label }

        local brother = "PNC_HasBrother"
        local sister = "PNC_HasSister"
        local selectedPreset = "sister-template.txt"
        local slots = {
            {
                traitID = brother,
                active = true,
                spec = { relationshipKind = "brother", uiName = "Brother" },
            },
            {
                traitID = sister,
                active = true,
                spec = { relationshipKind = "sister", uiName = "Sister" },
            },
        }

        local session = {}
        function session:GetActiveSlots() return slots end
        function session:GetSlot(traitID, includeInactive)
            for _, slot in ipairs(slots) do
                if slot.traitID == traitID and (includeInactive or slot.active) then
                    return slot
                end
            end
            return nil
        end
        function session:FinalSummary()
            return {
                { traitID = brother, relationshipKind = "brother", displayName = "Jorge patz" },
                { traitID = sister, relationshipKind = "sister", displayName = "Jane patz" },
            }
        end

        local function draftFor(traitID, seed)
            local female = traitID == sister
            return {
                identity = {
                    nickname = nil,
                    survivor = { forename = female and "Jane" or "Jorge", surname = "patz" },
                },
                isFemale = female,
                previewSeed = seed,
            }
        end

        local Adapter = {}
        function Adapter.New(owner, traitID)
            local value = { session = owner, traitID = traitID, seed = 10 }
            return setmetatable(value, { __index = Adapter })
        end
        function Adapter:BuildDraft() return draftFor(self.traitID, self.seed) end
        function Adapter:PreviewIdentity()
            return self.traitID .. ":blueprint:stable:seed:" .. self.seed
        end
        function Adapter:PreviewGenerationIdentity() return self:PreviewIdentity() end
        function Adapter:Randomize() self.seed = self.seed + 1 return true end
        function Adapter:Reset() self.seed = 10 return true end
        function Adapter:RevertToPreset() self.seed = 12 return true end

        local editorClass = {}
        function editorClass:new()
            local explorer = { visible = false }
            function explorer:getIsVisible() return self.visible end
            function explorer:Show(options) self.visible = true; self.options = options end
            function explorer:Hide() self.visible = false; if self.onDismiss then self.onDismiss() end end
            return setmetatable({ itemExplorer = explorer }, { __index = self })
        end
        function editorClass:initialise() end
        function editorClass:instantiate() end
        function editorClass:setAdapter(adapter)
            self.adapter = adapter
            if not adapter then
                self.draft = nil
                self.form = nil
                self.portraitTarget = nil
                self.statusText = "No companion selected"
                return
            end
            self.draft = adapter:BuildDraft()
            self.form = {
                gender = self.draft.isFemale and "Female" or "Male",
                surname = self.draft.identity.survivor.surname,
                firstName = self.draft.identity.survivor.forename,
            }
            self.previewIdentity = adapter:PreviewIdentity()
            self.portraitTarget = { traitID = adapter.traitID }
            self.statusText = "Companion ready"
        end
        function editorClass:invokeWorkflow(action)
            local method = action == "randomize" and "Randomize"
                or action == "reset" and "Reset"
                or action == "revert" and "RevertToPreset" or nil
            if not method then return false end
            local ok = self.adapter[method](self.adapter)
            self:setAdapter(self.adapter)
            return ok
        end
        function editorClass:pullForm() self.flushed = true end
        function editorClass:requestResponsiveLayout() end
        function editorClass:setRoster(rows, selected, callback)
            self.rosterRows, self.rosterSelection, self.onSelectRoster = rows, selected, callback
        end

        local appliedPreset, appliedOptions
        local Presets = {
            TemplateFromSession = function(_, traitID, label)
                return { kind = "template", companionTraitID = traitID, label = label }, nil
            end,
            FromSession = function() return { kind = "whole", label = "set" }, nil end,
            ApplyToSession = function(_, payload, options)
                appliedPreset, appliedOptions = payload, options
                return { applied = { options.targetTraitID or brother } }, nil
            end,
        }
        local Store, presetReads = {}, 0
        function Store.List()
            presetReads = presetReads + 1
            return { { fileName = selectedPreset, label = "Sister template" } }
        end
        function Store.Load(fileName)
            return { kind = "template", companionTraitID = sister, fileName = fileName }, nil
        end
        function Store.Save() return true, selectedPreset end

        PNC = {
            Translation = { GetKey = function(key, fallback) return fallback or key end },
            StartingCompanionTraits = {
                GetDefinition = function(traitID)
                    return traitID == brother and slots[1].spec
                        or traitID == sister and slots[2].spec or nil
                end,
            },
            StartingCompanionPresets = Presets,
            StartingCompanionPresetStore = Store,
            StartingCompanionAuthoringAdapter = Adapter,
        }

        package.preload["PsychopatzCore/UI/PsychopatzUI"] = function() return UI end
        package.preload["PsychopatzCore/UI/PsychopatzFixedWindow"] = function()
            _G.PsychopatzFixedWindow = PsychopatzFixedWindow
            return PsychopatzFixedWindow
        end
        package.preload["ISUI/ISComboBox"] = function() return ISComboBox end
        package.preload["ISUI/ISLabel"] = function() return ISLabel end
        package.preload["PNC/Core/Traits/PNC_StartingCompanionTraits"] = function()
            return PNC.StartingCompanionTraits
        end
        package.preload["PNC/CharacterCreation/PNC_StartingCompanionPresets"] = function()
            return Presets
        end
        package.preload["PNC/CharacterCreation/PNC_StartingCompanionPresetStore"] = function()
            return Store
        end
        package.preload["PNC/CharacterCreation/PNC_StartingCompanionAuthoringAdapter"] = function()
            return Adapter
        end
        package.preload["PNC/UI/NPCAuthoring/PNC_NPCAuthoringEditor"] = function()
            ISPNCNPCAuthoringEditor = editorClass
            return { ISPNCNPCAuthoringEditor = editorClass }
        end

        PNC.NPCAuthoringFields = { NativeMetrics = function() end, EnableButton = function(control, enabled) control:setEnable(enabled) end }

        local UIState = T.load("ProjectHoomans", "client",
            "PNC/UI/StartingCompanions/PNC_StartingCompanionComposerWindow.lua")
        local window = ISPNCStartingCompanionComposerWindow:new(0, 0, 1060, 800,
            { session = session })
        window:initialise()
        window:createChildren()
        window:onResponsiveLayout()
        T.falsy(window.revertButton, "there is one reset action")
        T.truthy(window.doneButton.y > window.loadButton.y, "Done sits in the footer")
        T.equal((window.resetButton.x + window.doneButton.x + window.doneButton.width) / 2,
            window.width / 2, "Reset and Done are centered together")
        window:refresh()
        T.equal(presetReads, 0, "opening does not read saved preset files")
        T.truthy(window.loadButton.y >= 30, "toolbar reserves the native title bar")
        T.truthy(window.editor.y >= window.loadButton.y + 32, "editor starts below the toolbar")
        T.falsy(window.saveSetButton, 'roster saving is absent from the editing toolbar')

        T.equal(window.selectedTraitID, brother,
            "native callback harness starts on the first active companion")
        T.equal(window.adapter.traitID, brother, "initial adapter matches selector")

        window.editor.onSelectRoster(sister)
        T.equal(window.selectedTraitID, sister,
            "vanilla onChange(target, combo) updates selected companion")
        T.equal(window.adapter.traitID, sister, "adapter follows selected companion")
        T.equal(window.editor.form.gender, "Female", "sister form gender is refreshed")
        T.equal(window.editor.form.surname, "patz", "sister inherited surname is refreshed")
        T.equal(window.editor.form.firstName, "Jane", "sister form identity is refreshed")
        T.equal(window.currentSelection.traitID, sister,
            "summary current selection follows the slot transaction")
        T.equal(window.editor.portraitTarget.traitID, sister,
            "portrait target follows the slot transaction")
        T.falsy(window.statusText == "No starting companion trait selected",
            "valid selection does not leave the no-selection status")

        local oldSeed = window.adapter.seed
        local oldIdentity = window.editor.previewIdentity
        window:onAction({ internal = "randomize" })
        T.equal(window.selectedTraitID, sister,
            "randomize retains the selected companion")
        T.equal(window.adapter.seed, oldSeed,
            "companion host rejects randomization")
        T.equal(window.editor.previewIdentity, oldIdentity,
            "rejected randomization preserves preview identity")
        T.equal(window.editor.portraitTarget.traitID, sister,
            "randomize keeps the portrait on the selected companion")

        window:SelectCompanion(brother)
        window:refreshPresets()
        window.presetCombo:selectData(selectedPreset)
        window.presetCombo:invokeChange()
        T.equal(window.selectedPresetFile, selectedPreset,
            "vanilla preset callback stores the visible preset")
        window:onAction({ internal = "load" })
        T.falsy(appliedPreset, "opening the preset browser does not apply a preset")
        local explorer = window.editor.itemExplorer
        T.equal(explorer.options.mode, "preset", "presets use the contextual shared browser")
        local portraitProviders = 0
        function session:GetContext() return { playerSurname = 'patz' } end
        package.loaded['PNC/UI/StartingCompanions/PNC_StartingCompanionPresetPreview'] = {
            BuildProvider = function(payload, context, _, target)
                portraitProviders = portraitProviders + 1
                T.equal(payload.companionTraitID, sister, 'browser previews the saved file instead of the edited NPC')
                T.equal(context.playerSurname, 'patz', 'preview receives current inheritance context')
                T.equal(target, brother, 'preview uses the selected companion policy')
                return function() return { key = 'saved-sister' }, 'Jane patz', 1 end
            end,
        }
        T.equal(explorer.options.preview(explorer.options.items[1], 1).key, 'saved-sister', 'host supplies a portrait for preset selection')
        explorer.options.preview(explorer.options.items[1], 1)
        T.equal(portraitProviders, 1, 'reselecting a saved record reuses its read-only provider')
        T.falsy(appliedPreset, 'previewing a saved record never applies it to the current companions')
        explorer.options.onChoose(explorer.options.items[1])
        explorer:Hide()
        T.equal(appliedPreset.companionTraitID, sister, "explicit browser apply loads the selected preset")
        T.equal(appliedOptions.targetTraitID, brother, "loading a template targets the selected companion")
        T.truthy(appliedOptions.activeOnly, "UI preset loads operate on active slots")
        T.equal(window.selectedTraitID, brother, "template load refreshes the selected companion")
        T.equal(window.statusText, "Preset loaded", "successful load gives visible feedback")

        window.editor.onSelectRoster(nil)
        T.falsy(window.selectedTraitID, "invalid selection clears selected trait")
        T.falsy(window.adapter, "invalid selection detaches the adapter")
        T.falsy(window.editor.form, "invalid selection clears the form")
        T.falsy(window.editor.portraitTarget, "invalid selection clears the portrait")
        T.equal(window.statusText, "No starting companion trait selected",
            "invalid selection explains the cleared state")

        window.editor.onSelectRoster(brother)
        T.equal(window.selectedTraitID, brother,
            "a later valid selection restores the cleared companion transaction")
        T.equal(window.editor.form.gender, "Male",
            "rebinding after an invalid selection restores the shared form")
        T.equal(window.editor.portraitTarget.traitID, brother,
            "rebinding after an invalid selection restores the portrait target")

        T.truthy(UIState, "starting companion UI state remains loadable")
        window.editor.draft = { displayName = 'Lemuel Colbert' }
        T.equal(window:currentLabel(), 'Lemuel Colbert', 'the real host defaults single-character saves to the NPC name rather than the relationship trait')
        -- Saving a reusable copy has an explicit single-NPC/whole-roster scope.
        local prompt, persisted
        package.loaded['PNC/UI/NPCAuthoring/PNC_NPCAuthoringSaveDialog'] = {
            Open = function(_, name, library, callback, options)
                prompt = { name = name, library = library, callback = callback, title = options.title }
            end,
        }
        PNC.NPCAuthoring = { Registry = { Copy = function(value)
            return { displayName = value.displayName }
        end } }
        function window.editor:effectiveDraft() return self.draft end
        function window:saveTemplate(label, filename, library, prepared)
            persisted = { label = label, filename = filename, library = library, prepared = prepared }
            return true
        end
        function window:saveSet(label, filename, preset)
            persisted = { label = label, filename = filename, preset = preset }
            return true
        end
        window:onAction({ internal = 'save' })
        T.equal(prompt.title, 'Save NPC preset...', 'single-character action names its reusable scope')
        T.equal(prompt.name, 'Lemuel Colbert', 'single-character prompt defaults to selected NPC')
        window.editor.draft.displayName = 'Changed after prompt'
        prompt.callback('Lemuel', 'Lemuel.txt', false)
        T.equal(persisted.prepared.draft.displayName, 'Lemuel Colbert', 'save retains the reviewed NPC snapshot')
        T.equal(persisted.library, false, 'preset-only save remains available')
        window:onAction({ internal = 'load' })
        T.truthy(window.editor.itemExplorer.options.contextAction, 'Presets owns the roster-save action')
        window.editor.itemExplorer.options.contextAction.onClick()
        T.equal(prompt.title, 'Save roster preset...', 'roster action names its whole-roster scope')
        T.equal(prompt.library, nil, 'roster does not offer single-NPC encounter publication')
        prompt.callback('My roster', 'My_roster.txt')
        T.equal(persisted.preset.kind, 'whole', 'roster save serializes the whole set')
        T.truthy(window.editor.itemExplorer.visible, 'saving a roster returns to its preset browser')

        window.editor.pullForm = function() return false end
        window:close()
        T.falsy(window.removed, 'native close cannot dismiss the composer')
        window:finish()
        T.falsy(window.removed, 'Done leaves an invalid pending edit visible for correction')
        window.editor.pullForm = function() return true end
        local stopped = false
        window.editor.appearanceTab = { onStopVoice = function() stopped = true end }
        window:finish()
        T.truthy(window.removed, 'Done returns to character creation after committing valid edits')
        T.truthy(stopped, 'Done releases voice preview')
        local mounted = {}
        getCore = function()
            return { getScreenWidth = function() return 1920 end, getScreenHeight = function() return 1080 end }
        end
        ISPanel = {}
        function ISPanel:new()
            local panel = { width = 1, height = 1 }
            function panel:initialise() end
            function panel:instantiate() end
            function panel:setWidth(value) self.width = value end
            function panel:setHeight(value) self.height = value end
            function panel:setVisible(value) self.visible = value end
            function panel:addChild(child) self.child = child end
            function panel:removeChild(child) if self.child == child then self.child = nil end end
            function panel:addToUIManager() mounted[#mounted + 1] = self end
            function panel:removeFromUIManager() self.unmounted = true end
            function panel:bringToTop() self.onTop = true end
            return panel
        end
        UI.NewWindow = function(class, options)
            local created = class:new(0, 0, 1060, 800, options)
            function created:instantiate() self:createChildren() end
            function created:addToUIManager() mounted[#mounted + 1] = self end
            return created
        end
        local modal = assert(UIState.Open(session))
        local root = modal.modalRoot
        T.equal(#mounted, 1, "only the modal root is registered at the top level")
        T.equal(mounted[1], root)
        T.equal(root.child, modal, "native child dispatch reaches the composer before the backdrop")
        T.truthy(root.onMouseDown(), "clicks outside the composer are consumed")
        T.equal(root.width, 1920)
        modal:onAction({ internal = "done" })
        T.truthy(root.unmounted, "Done unregisters the entire modal root")
        T.falsy(UIState.IsOpen(), "closing the composer unlocks character creation")
    end)

    T.test("starting_companion_ui_layout", function()
        -- uses shared kernel T
        T.addPackagePaths()
        UIFont = { Small = 1 }
        getTextManager = function() return { getFontHeight = function() return 18 end } end
        local function control()
            local c = { visible = true, height = 1, width = 1 }
            function c:setVisible(v) self.visible = v end
            function c:getIsVisible() return self.visible end
            function c:setEnabled(v) self.enabled = v end
            function c:setEnable(v) self.enabled = v end
            function c:setScrollHeight(v) self.scrollHeight = v end
            function c:getYScroll() return self.yScroll or 0 end
            function c:setYScroll(v) self.yScroll = v end
            function c:onResize() end
            return c
        end
        local Layout = {}
        function Layout.Pixels(value, scale) return math.floor(value * (scale or 1)) end
        function Layout.SetBounds(c, x, y, w, h)
            c.x, c.y, c.width, c.height = x, y, w, h
        end
        function Layout.Flow(controls, rect, options)
            local size, gap = Layout.Pixels(100, options.scale), Layout.Pixels(6, options.scale)
            local x, y, h = rect.x, rect.y, Layout.Pixels(30, options.scale)
            for _, c in ipairs(controls) do
                if x > rect.x and x + size > rect.x + rect.width then x, y = rect.x, y + h + gap end
                Layout.SetBounds(c, x, y, size, h)
                x = x + size + gap
            end
            return { bottom = y + h }
        end
        PsychopatzCore = { UI = { Layout = Layout, CreateButton = function() return control() end } }
        PNC = {}
        T.load("ProjectHoomans", "client", "PNC/UI/NPCAuthoring/PNC_NPCAuthoringFields.lua")
        ISPNCNPCAuthoringEditor = { Internal = { Layout = Layout } }
        T.load("ProjectHoomans", "client", "PNC/UI/UniqueNPCEditor/PNC_UniqueNPCEditorWindow_Layout.lua")
        local Class = ISPNCNPCAuthoringEditor
        local e = setmetatable({ toolbar = { control(), control(), control(), control() },
            coreRows = {}, addRows = {}, sectionLabels = {}, draft = {},
            pages = {}, roster = control(), rosterLabel = control(), tabPanel = control(),
            fileLabel = control(), fileCombo = control(), configuredDetails = control(),
            removeConfiguredButton = control(), details = control(), resetDetailsButton = control(),
            removeButton = control(), statusLabel = control(), portraitPanel = control(),
        }, { __index = Class })
        for _, id in ipairs({ "bio", "appearance", "attributes", "loadout", "relations" }) do e.pages[id] = control() end
         e.formView, e.appearanceTab = e.pages.bio, e.pages.appearance
         e.tabPanel.tabHeight = 24
        function e.appearanceTab:onResponsiveLayout() end
        function e:layoutLoadoutPage() end
        function e.portraitPanel:setPortraitBounds(x, y, w, h)
            self.nativeWidth, self.nativeHeight = w, h
        end
        function e:getContentRect() return { x = 0, y = 0, width = self.width, height = self.height } end
        function e:fieldCapability(id) return { visible = id ~= "faction", editable = id ~= "surname" } end
        for _, id in ipairs({ "forename", "surname", "nickname", "gender", "archetype", "faction", "hair", "beard", "equipmentMode" }) do
            e.coreRows[#e.coreRows + 1] = { id = id, fieldID = id, labelControl = control(), entry = control(), readOnlyValue = control() }
        end
        for index = 1, 4 do
            e.addRows[index] = { fieldID = "skill", labelControl = control(), button = control(), entries = index == 1 and { control(), control() } or { control() } }
        end
        local function inside(c, w, h, message)
            T.truthy(c.x >= 0 and c.y >= 0 and c.x + c.width <= w + 1 and c.y + c.height <= h + 1, message)
        end
        for _, mode in ipairs({ "companion", "debug" }) do
            e.presentationMode = mode
            for _, scale in ipairs({ 1, 1.25, 1.5 }) do
                for _, size in ipairs({ { 780, 420 }, { 1060, 620 }, { 1540, 900 }, { 2480, 1300 } }) do
                    e.width, e.height, e.uiScale = size[1], size[2], scale
                    e:onResponsiveLayout()
                    inside(e.roster, e.width, e.height, "roster bounded")
                    inside(e.tabPanel, e.width, e.height, "tab viewport bounded")
                    inside(e.statusLabel, e.width, e.height, "status bounded")
                    if e.portraitPanel.visible then inside(e.portraitPanel, e.width, e.height, "portrait bounded") end
                    T.equal(e.portraitPanel.nativeWidth, e.portraitPanel.width, "native model viewport follows panel width")
                    T.equal(e.portraitPanel.nativeHeight, e.portraitPanel.height, "native model viewport follows panel height")
                    for _, row in ipairs(e.coreRows) do
                        if row.labelControl.visible then
                            inside(row.labelControl, e.formView.width, e.formView.contentHeight, "Bio label bounded")
                            inside(row.entry, e.formView.width, e.formView.contentHeight, "Bio value bounded")
                        end
                    end
                    for _, row in ipairs(e.addRows) do
                        inside(row.button, e.pages.attributes.width, e.pages.attributes.contentHeight, "attribute action bounded")
                        for _, c in ipairs(row.entries) do inside(c, e.pages.attributes.width, e.pages.attributes.contentHeight, "attribute input bounded") end
                    end
                    if e.layout.compact then
                        e.previewExpanded = true
                        e:onResponsiveLayout()
                        T.falsy(e.tabPanel.visible, "compact preview replaces form instead of overlapping it")
                        T.truthy(e.portraitPanel.visible, "compact preview is accessible")
                        inside(e.portraitPanel, e.width, e.height, "expanded preview bounded")
                        e.previewExpanded = false
                    end
                end
            end
        end
    end)

    T.test("unified_authority_event_followup", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PNC = { ConvoEngine = {} }
        local Semantic = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic"
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/PNC_SemanticCatalog.lua"
        )
        local Catalog = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Dialogue/ResponseCatalog.lua"
        )
        local Lifecycle = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Interaction/Lifecycle.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Identity/PNC_Identity.lua"
        )
        local Suggestions = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Dialogue/Suggestions.lua"
        )
        local Response = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Dialogue/LocalResponse.lua"
        )

        local selected = Catalog.Select(
            "semantic.combat.reaction",
            { npcID = "npc-horde", eventType = "zombie_horde_detected" },
            "event-followup-horde"
        )
        T.equal(
            selected.id,
            "semantic.combat.reaction.threat",
            "horde event selects the semantic combat reaction"
        )
        local selectedOffers = Catalog.OffersForSelection(
            "semantic.combat.reaction",
            selected.id
        )
        T.equal(#selectedOffers, 3, "selected response exposes bounded follow-up offers")

        local offerIDs = {}
        for index = 1, #selectedOffers do
            offerIDs[index] = selectedOffers[index].id
        end
        local store = Lifecycle.New({ worldHour = 100 })
        local recorded = Lifecycle.RecordNPCSpeech(store, {
            npcID = "npc-horde",
            targetID = "player-one",
            playerUUID = "player-one",
            act = "REACT",
            topic = "combat",
            eventType = "zombie_horde_detected",
            eventRef = "event:horde:followup",
            beatID = "beat:horde:followup",
            responsePlanID = "semantic.combat.reaction",
            poolID = "semantic.combat.reaction",
            realizationID = selected.id,
            factRefs = { "event:horde:followup", "horde.location", "horde.count" },
            offerIDs = offerIDs,
            meaningful = true,
            worldHour = 100,
        })
        T.truthy(recorded and recorded.thread and recorded.thread.activeBeat,
            "NPC event speech records a lifecycle response window")
        local beat = recorded.thread.activeBeat
        T.equal(beat.eventRef, "event:horde:followup", "event reference is retained")
        T.equal(beat.realizationID, selected.id,
            "selected realization is retained without rendered text")
        T.equal(#beat.offerIDs, 3, "only stable offer IDs are retained")
        T.falsy(beat.renderedText, "lifecycle beat does not retain rendered speech")

        local window = Lifecycle.ResponseWindow(store, "player-one", "npc-horde")
        local context = {
            npcID = "npc-horde",
            interactionLifecycle = window,
            actorAuthority = { owned = true, companion = true },
            npcState = { activeBehavior = "idle", healthState = "healthy" },
        }
        local result = {
            sequence = 1,
            accepted = true,
            ir = { subject = "CONTEXT_REFERENCE" },
            decision = {
                response = {
                    topic = "combat",
                    plan = selected.plan,
                },
            },
        }
        local projection = Suggestions.Build(result, context, {})
        local locationCandidate
        for _, candidate in ipairs(projection.candidates or {}) do
            if candidate.id == "semantic.followup.event.location" then
                locationCandidate = candidate
                break
            end
        end
        T.truthy(locationCandidate,
            "eligible event follow-up is projected into normal Suggestions")
        T.equal(locationCandidate.frame.origin.kind, "npc_event_response_plan",
            "event follow-up origin is lifecycle-backed")
        T.equal(locationCandidate.frame.origin.eventRef, "event:horde:followup",
            "event follow-up carries the canonical event reference")

        local clickIR = Suggestions.FrameToIR(locationCandidate.frame, {
            spec = { npcID = "npc-horde" },
            session = { semanticInteractionLifecycle = window },
        })
        T.equal(clickIR.subject, "CONTEXT_REFERENCE",
            "clicked event follow-up keeps the context-reference subject")
        T.equal(clickIR.references.reference, "EVENT_LOCATION",
            "clicked event follow-up keeps the question reference")
        T.equal(clickIR.extensions.contextQuestion, "EVENT_LOCATION",
            "clicked event follow-up carries the typed question kind")

        local typedIR = Semantic.Parser.Parse("Where are they?")
        T.equal(typedIR.subject, clickIR.subject,
            "typed and clicked event follow-ups share the subject")
        T.equal(typedIR.extensions.contextQuestion, clickIR.extensions.contextQuestion,
            "typed and clicked event follow-ups share the question kind")

        local state = { sequence = 2, currentTopic = "combat" }
        local answerContext = {
            npcID = "npc-horde",
            interactionLifecycle = window,
            semanticEventFacts = {
                ["event:horde:followup"] = {
                    eventRef = "event:horde:followup",
                    authoritative = true,
                    location = "north of the farmhouse",
                },
            },
        }
        local clickedResponse = Response.Resolve(
            clickIR, state, answerContext, "QUESTION_RECEIVED"
        )
        local typedResponse = Response.Resolve(
            typedIR, state, answerContext, "QUESTION_RECEIVED"
        )
        T.equal(clickedResponse.selectionID, typedResponse.selectionID,
            "clicked and typed event follow-ups select the same semantic answer")
        T.equal(clickedResponse.fallback, "north of the farmhouse",
            "event answer is grounded in the authoritative event fact")
        T.equal(typedResponse.eventRef, "event:horde:followup",
            "typed answer retains the authoritative event reference")

        local staleContext = {
            npcID = "npc-horde",
            interactionLifecycle = window,
            semanticEventFacts = {
                ["event:stale"] = {
                    eventRef = "event:stale",
                    authoritative = true,
                    location = "a stale place",
                },
            },
        }
        local staleResponse = Response.Resolve(
            typedIR, state, staleContext, "QUESTION_RECEIVED"
        )
        T.equal(staleResponse.referenceResolution, "event_fact_unavailable",
            "stale event facts cannot answer from a different event reference")
        T.equal(staleResponse.uncertainty, "unknown",
            "stale event facts produce an explicit unknown answer")

        local noFactsWindow = {
            activeBeat = {
                id = "beat:no-facts",
                eventRef = "event:no-facts",
                responsePlanID = "semantic.combat.reaction",
                realizationID = selected.id,
                factRefs = {},
                offerIDs = offerIDs,
            },
        }
        local noFactsProjection = Suggestions.Build(
            result,
            {
                npcID = "npc-horde",
                interactionLifecycle = noFactsWindow,
            },
            {}
        )
        local leaked = false
        for _, candidate in ipairs(noFactsProjection.candidates or {}) do
            if candidate.id == "semantic.followup.event.location" then
                leaked = true
                break
            end
        end
        T.falsy(leaked, "event follow-ups are hidden without lifecycle fact refs")

        local expired = Lifecycle.ResponseWindow(store, "player-one", "npc-horde")
        store.worldHour = 200
        local expiredWindow = Lifecycle.ResponseWindow(store, "player-one", "npc-horde")
        T.truthy(expired and expired.activeBeat, "event window exists before expiry")
        T.falsy(expiredWindow.activeBeat, "expired event window stops projecting offers")
    end)

    T.test("vehicle_pathing", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "shared" } })

        local ROOT = T.path("ProjectHoomans", "shared", "PNC/Core/Pathing/")

        PNC = {
            Const = {},
            Core = {
                Now = function() return 1000 end,
                Distance = function(x1, y1, x2, y2)
                    local dx = x2 - x1
                    local dy = y2 - y1
                    return math.sqrt((dx * dx) + (dy * dy))
                end,
                LogWarn = function(message)
                    PNC._lastWarning = message
                    PNC._warningCount = (PNC._warningCount or 0) + 1
                end,
                LogRecordDebug = function() end,
            },
        }

        T.load(ROOT .. "PNC_LiveBodyControl.lua")
        T.load(ROOT .. "PNC_TraversalQuery.lua")

        local position = {}
        local lastPosition = {}
        local body = {
            setX = function(_, value) position.x = value end,
            setY = function(_, value) position.y = value end,
            setZ = function(_, value) position.z = value end,
            setLastX = function(_, value) lastPosition.x = value end,
            setLastY = function(_, value) lastPosition.y = value end,
            setLastZ = function(_, value) lastPosition.z = value end,
        }

        T.equal(
            PNC.LiveBodyControl.SetAuthoritativePosition(body, 10.25, 11.5, 0),
            true,
            "authoritative position accepted"
        )
        T.equal(position.x, 10.25, "body x")
        T.equal(position.y, 11.5, "body y")
        T.equal(position.z, 0, "body z")
        T.equal(lastPosition.x, position.x, "last x synchronized")
        T.equal(lastPosition.y, position.y, "last y synchronized")
        T.equal(lastPosition.z, position.z, "last z synchronized")

        local function makeSquare(vehicleIntersecting)
            return {
                isFree = function() return true end,
                isSolid = function() return false end,
                isSolidTrans = function() return false end,
                isVehicleIntersecting = function() return vehicleIntersecting == true end,
            }
        end

        local clearSquare = makeSquare(false)
        local vehicleBlocking = true
        local vehicleSquare = makeSquare(true)
        vehicleSquare.isVehicleIntersecting = function()
            return vehicleBlocking
        end
        local cell = {
            getGridSquare = function(_, x)
                return x == 1 and vehicleSquare or clearSquare
            end,
        }
        getCell = function() return cell end

        T.equal(
            PNC.TraversalQuery.CanOccupy(0.5, 0.5, 0, cell),
            true,
            "clear square remains walkable"
        )
        T.equal(
            PNC.TraversalQuery.CanOccupy(1.5, 0.5, 0, cell),
            false,
            "vehicle footprint blocks NPC occupancy"
        )
        T.equal(
            PNC.TraversalQuery.GetOccupancyReason(1.5, 0.5, 0, cell),
            "vehicle",
            "vehicle occupancy reason"
        )
        local safeX, safeY, safeZ, recoveryReason =
            PNC.TraversalQuery.FindNearestOccupable(1.5, 0.5, 0, 4, cell)
        T.equal(safeX, 0.5, "nearest safe recovery x")
        T.equal(safeY, 0.5, "nearest safe recovery y")
        T.equal(safeZ, 0, "nearest safe recovery z")
        T.equal(recoveryReason, "vehicle", "nearest safe recovery reason")
        local canStep, stepReason = PNC.TraversalQuery.CanStep(
            0.5,
            0.5,
            0,
            1.5,
            0.5,
            0,
            cell
        )
        T.equal(canStep, false, "route does not enter exact vehicle footprint")
        T.equal(stepReason, "vehicle", "exact vehicle reason")
        canStep, stepReason = PNC.TraversalQuery.CanStep(
            2.5,
            0.5,
            0,
            3.5,
            0.5,
            0,
            cell
        )
        T.equal(canStep, true, "route may pass near vehicle clearance")
        T.equal(stepReason, "clear", "nearby vehicle is not a clearance block")

        local windowObject = {
            isDestroyed = function() return false end,
            IsOpen = function() return false end,
        }
        local windowFromSquare = makeSquare(false)
        local windowVehicleSquare = makeSquare(true)
        windowFromSquare.getWindowTo = function() return windowObject end
        local windowCell = {
            getGridSquare = function(_, x)
                return x == 4 and windowVehicleSquare or windowFromSquare
            end,
        }
        canStep, stepReason = PNC.TraversalQuery.CanStep(
            3.5,
            0.5,
            0,
            4.5,
            0.5,
            0,
            windowCell
        )
        T.equal(canStep, false, "vehicle landing blocks window traversal")
        T.equal(stepReason, "vehicle", "vehicle wins over window interaction")

        PNC.LocomotionProfiles = {
            GetBaseProfile = function()
                return { speed = 1, moveAnim = "Walk" }
            end,
        }
        T.load(ROOT .. "PNC_FakeLocomotion.lua")

        local authoritativeWrites = 0
        local setAuthoritativePosition = PNC.LiveBodyControl.SetAuthoritativePosition
        PNC.LiveBodyControl.SetAuthoritativePosition = function(...)
            authoritativeWrites = authoritativeWrites + 1
            return setAuthoritativePosition(...)
        end
        body.getX = function() return position.x end
        body.getY = function() return position.y end
        body.getZ = function() return position.z end
        body.faceLocation = function() end
        position.x = 0.5
        position.y = 0.5
        position.z = 0
        local record = { x = 0.5, y = 0.5, z = 0 }
        local lane = {
            resolvedMode = "walk",
            mode = "walk",
            lastStepAt = 950,
        }
        local moved = PNC.FakeLocomotion.StepTowardGoal(
            body,
            record,
            lane,
            { x = 0.8, y = 0.5, z = 0, mode = "walk" },
            1000
        )
        T.equal(moved, true, "clear fake-locomotion step")
        T.equal(authoritativeWrites, 1, "fake locomotion uses safe authoritative writer")
        T.equal(lastPosition.x, position.x, "fake locomotion synchronizes last x")

        PNC.PathService = { Internal = {} }
        PNC.Registry = {
            MarkDirty = function(_, domain)
                PNC._dirtyDomain = domain
            end,
        }
        T.load(ROOT .. "PNC_PathService/PNC_PathService_Context.lua")
        PNC._dirtyDomain = nil
        PNC._lastWarning = nil
        PNC._warningCount = 0
        position.x = 1.5
        position.y = 0.5
        position.z = 0
        record = {
            id = "vehicle_stuck",
            name = "Vehicle Stuck",
            x = position.x,
            y = position.y,
            z = position.z,
            runtime = {
                moveIntent = {
                    kind = "move",
                    x = 8.5,
                    y = 0.5,
                    z = 0,
                    mode = "walk",
                    stopDistance = 0.7,
                    reason = "test_vehicle_goal",
                },
            },
        }
        lane = {
            phase = "active",
            goal = {
                x = 8.5,
                y = 0.5,
                z = 0,
                mode = "walk",
                stopDistance = 0.7,
            },
        }
        local repaired, repairedReason =
            PNC.PathService.Internal.repairInvalidBodyPosition(record, body, lane, 2000)
        T.equal(repaired, false, "vehicle contact is not forcibly relocated")
        T.equal(repairedReason, "vehicle", "vehicle contact remains observable")
        T.equal(position.x, 1.5, "vehicle position remains engine-owned")
        T.equal(record.x, 1.5, "record is not rewritten by vehicle contact")
        T.equal(record.runtime.positionRecovery, nil, "vehicle contact has no recovery metadata")
        T.equal(PNC._dirtyDomain, nil, "vehicle contact is not persisted as recovery")
        T.equal(lane.phase, "active", "vehicle contact does not cancel lane")

        PNC.PathService.Internal.logMoveTransition = function() end
        T.load(ROOT .. "PNC_PathService/PNC_PathService_Lane.lua")
        lane.phase = "idle"
        local intentState = PNC.PathService.Internal.consumeMoveIntent(
            record,
            lane,
            body
        )
        T.equal(intentState, "requested", "same goal remains restartable")
        T.equal(lane.phase, "requested", "vehicle contact does not quarantine goal")

        lane.phase = "active"
        lane.lastStepAt = 777
        record.runtime.moveIntent.x = 9.5
        record.runtime.moveIntent.navigationPolicy = "travel"
        record.runtime.moveIntent.navigationProvider = "engine_path"
        record.runtime.moveIntent.waypointIndex = 2
        record.runtime.moveIntent.steeringIndex = 3
        intentState = PNC.PathService.Internal.consumeMoveIntent(
            record,
            lane,
            body
        )
        T.equal(
            intentState,
            "retargeted",
            "adjacent local waypoint retarget"
        )
        T.equal(lane.goal.x, 9.5, "active lane adopted new waypoint")
        T.equal(
            lane.lastStepAt,
            777,
            "continuous retarget reset movement cadence"
        )
        T.equal(lane.steeringIndex, 3, "look-ahead index captured")
        lane.lastGoalProgressAt = 100
        lane.lastPhysicalMoveAt = 0
        local stalledRetarget = PNC.PathService.Internal.retargetLaneGoal(
            record,
            lane,
            { x = 10.5, y = 10.5, z = 0, mode = "walk", stopDistance = 0.7 }
        )
        T.equal(stalledRetarget, true, "stalled route accepts a follow retarget")
        T.equal(lane.lastGoalProgressAt, 100,
            "follow retarget does not hide a native physical stall")
    end)
end)

return T.finish("companion_orders.companion_orders_charlie")
