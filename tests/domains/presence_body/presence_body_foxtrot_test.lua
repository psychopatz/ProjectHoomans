-- Consolidated ProjectHoomans domain test suite: presence_body/presence_body_foxtrot (18 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("presence_body.presence_body_foxtrot", function()
    T.test("npc_authoring_outfit_transaction", function()
        -- uses shared kernel T
        local F = require('tests/support/pnc_authoring_ui')()
        local function copy(v)
            if type(v) ~= 'table' then return v end
            local out = {}; for k, child in pairs(v) do out[k] = copy(child) end; return out
        end
        PNC.NPCAuthoring = { Registry = { Copy = copy } }
        T.load('ProjectHoomans', 'shared', 'PNC/Core/Identity/PNC_Identity_Appearance.lua')
        T.load('ProjectHoomans', 'client', 'PNC/UI/NPCAuthoring/PNC_NPCAuthoringLoadout.lua')
        T.load('ProjectHoomans', 'client', 'PNC/UI/NPCAuthoring/PNC_NPCAuthoringCatalog.lua')
        T.load('ProjectHoomans', 'client', 'PNC/UI/NPCAuthoring/PNC_NPCAuthoringEditor_Loadout.lua')
        local e = F.Class:new(0, 0, 1060, 620, { mode = 'companion', uiScale = 1 })
        e:initialise(); e:instantiate()
        e.draft = { identity = { survivor = {} }, appearance = { outfit = { mode = 'none' }, slots = {} }, startingItems = {
            { type = 'Base.OldShirt', wornSlot = 'Torso' }, { type = 'Base.Axe', equipSlot = 'primary' },
            { type = 'Base.Bag', wornSlot = 'Back', maxWeight = 20 } } }
        function e:pullForm() return true end
        local applied = 0
        function e.appearanceTab:markChanged() applied = applied + 1 end
        F.Model.BuildPreviewDraft = copy
        F.Model.EnsureRuntimeRecord = function(preview) preview.runtimeRecord = {}; return preview.runtimeRecord end
        F.Model.BuildPortraitSpec = function(preview) return { key = preview.appearance.outfit.id or 'none', appearance = copy(preview.appearance) } end
        F.Model.BuildBlueprint = function() return {} end
        local captures = 0
        PNC.NPCAuthoringLoadout.CaptureOutfit = function()
            captures = captures + 1
            return { Torso = { mode = 'item', type = 'Base.NewShirt', itemState = { visualTextureChoice = captures } } }
        end
        local options = { { data = '__current', text = 'Current value' }, { data = 'random', text = 'Random' },
            { data = 'named:Bandit', text = 'Bandit' }, { data = 'none', text = 'None' } }
        e.appearanceTab.outfitCombo.options = options
        local before = e.draft
        e:browseOutfits()
        local browser = e.itemExplorer
        T.equal(#browser.visibleRows, 2, 'companion outfit browser omits random/current pseudo entries')
        browser.tiles[1].onclick(browser, browser.tiles[1])
        T.equal(captures, 1, 'only the focused outfit is materialized')
        browser.tiles[1].onclick(browser, browser.tiles[1])
        T.equal(captures, 1, 'reselecting an outfit reuses its exact preview')
        T.equal(e.draft, before, 'focused preview leaves accepted draft untouched')
        T.equal(e.draft.startingItems[1].type, 'Base.OldShirt', 'preview does not strip accepted clothing')
        browser:Hide()
        T.equal(applied, 0, 'Cancel never applies clothing')
        e:browseOutfits(); browser.tiles[1].onclick(browser, browser.tiles[1])
        local previewState = captures
        browser.confirm.onclick(browser)
        T.equal(applied, 1, 'Apply commits exactly once')
        T.equal(e.draft.appearance.slots.Torso.itemState.visualTextureChoice, previewState, 'Apply uses the exact reviewed clothing state')
        T.equal(#e.draft.startingItems, 2, 'complete outfit replaces old authored clothing')
        T.equal(e.draft.startingItems[1].type, 'Base.Axe', 'outfit application preserves held equipment')
        T.equal(e.draft.startingItems[2].type, 'Base.Bag', 'outfit application preserves bag capacity/ownership')
        e:browseOutfits(); browser.tiles[2].onclick(browser, browser.tiles[2]); browser.confirm.onclick(browser)
        T.equal(e.draft.appearance.outfit.mode, 'none', 'explicit None remains available')
        T.falsy(next(e.draft.appearance.slots), 'None cannot resurrect the previous outfit')
    end)

    T.test("npc_authoring_page_lifecycle", function()
        -- uses shared kernel T
        T.addPackagePaths()

        -- Load the production component without its engine/UI dependency graph. The
        -- methods under test are not replaced by an imitation editor.
        ISPanel = { derive = function(_, name) return { Type = name } end }
        PsychopatzCore = { UI = {} }
        PNC = { UniqueNPCEditorModel = { UpdatePreviewDraft = function(previous) return previous end }, NPCAuthoringEditorProfile = {} }
        local savedRequire = require
        require = function() return {} end
        T.load("ProjectHoomans", "client", "PNC/UI/NPCAuthoring/PNC_NPCAuthoringEditor.lua")
        require = savedRequire
        local Editor = ISPNCNPCAuthoringEditor
        local function page()
            return { setVisible = function(self, value) self.visible = value end }
        end
        local bio, appearance, attributes = page(), page(), page()
        function appearance:onStopVoice() end
        local tabs = { viewList = {
            { name = "Bio", view = bio }, { name = "Appearance", view = appearance },
            { name = "Attributes", view = attributes },
        } }
        tabs.activeView = tabs.viewList[2]
        function tabs:getActiveView() return self.activeView.view end
        function tabs:activateView(name)
            for _, entry in ipairs(self.viewList) do
                if entry.name == name then
                    self.activeView.view:setVisible(false)
                    entry.view:setVisible(true)
                    self.activeView = entry
                end
            end
        end
        local editor = setmetatable({
            tabPanel = tabs, formView = bio, appearanceTab = appearance,
            portraitPanel = page(), presentationMode = "companion",
        }, { __index = Editor })
        function editor:requestResponsiveLayout() end
        function editor:syncControls() end
        function editor:refreshPreview()
            self.portraitPanel:setVisible(self.draft ~= nil)
            self.previewDraft = self.previewDraft or { id = self.draft.id }
        end
        local function adapter(id)
            return { traitID = id, BuildDraft = function() return { id = id } end,
                PreviewGenerationIdentity = function() return "seed:" .. id end,
                PreviewIdentity = function() return "intent:" .. id end }
        end
        local function assertPage(expected, message)
            for _, entry in ipairs(tabs.viewList) do
                T.equal(entry.view.visible == true, entry.view == expected, message .. entry.name)
            end
        end
        editor:setAdapter(adapter("brother"))
        assertPage(appearance, "selection preserves active page: ")
        editor:setAdapter(adapter("sister"))
        T.equal(editor.draft.id, "sister", "selection replaces the draft")
        assertPage(appearance, "switching NPC leaves exactly one page visible: ")
        local sisterPreview = editor.previewDraft
        editor:setAdapter(adapter("brother"))
        editor:setAdapter(adapter("sister"))
        T.equal(editor.previewDraft, sisterPreview, "switching away and back retains the generated preview")
        tabs:activateView("Attributes")
        editor:refreshFromAdapter(true)
        assertPage(attributes, "refresh preserves page: ")
        editor:setAdapter(nil)
        assertPage(nil, "empty selection hides every page: ")
        T.falsy(editor.portraitPanel.visible, "empty selection clears portrait")
        editor:setAdapter(adapter("friend"))
        assertPage(attributes, "selection recovery restores only active page: ")
        T.equal(editor.draft.id, "friend", "selection recovery replaces cleared draft")
    end)

    T.test("npc_authoring_pitch_drag", function()
        -- uses shared kernel T
        T.addPackagePaths()
        PNC = { Identity = {} }
        T.load('ProjectHoomans', 'shared', 'PNC/Core/Identity/PNC_Identity_Appearance.lua')
        ISPNCUniqueNPCAppearanceWindow = { Internal = { Appearance = PNC.Identity.Appearance, setLabelText = function() end, tr = function(_, fallback) return fallback end } }
        T.load('ProjectHoomans', 'client', 'PNC/UI/UniqueNPCEditor/PNC_UniqueNPCAppearanceWindow_Editing.lua')
        local commits = 0
        local e = setmetatable({ draft = { identity = { survivor = {} },
            appearance = { voice = { mode = 'item', prefix = 'VoiceMale', pitch = 0 } } },
            voicePitchValue = { setName = function(self, value) self.name = value end },
        }, { __index = ISPNCUniqueNPCAppearanceWindow })
        function e:markChanged() commits = commits + 1 end
        for value = -100, 100 do e:onVoicePitchChanged(value) end
        T.equal(commits, 0, 'drag callbacks do not rebuild the editor while the mouse moves')
        T.equal(e.draft.identity.survivor.voicePitch, 100, 'pending endpoint is preserved')
        e:commitPendingVoice()
        T.equal(commits, 1, 'mouse-release boundary commits the final pitch once')
        e:commitPendingVoice()
        T.equal(commits, 1, 'outside/inside release callbacks do not duplicate the commit')
        e.draft.appearance.voice = { mode = 'random' }
        function e:voiceProfile() return { prefix = 'VoiceMale', voiceType = 1, pitch = 0 } end
        e:onVoicePitchChanged(-50)
        T.equal(e.draft.appearance.voice.prefix, 'VoiceMale', 'editing a generated voice starts from its effective profile')
        T.equal(e.draft.appearance.voice.pitch, -50, 'a current generated voice can accept an explicit pitch edit')
        e:commitPendingVoice()
        T.equal(commits, 2, 'generated voice edit follows the same release commit boundary')
    end)

    T.test("npc_authoring_presentation_policy", function()
        -- uses shared kernel T
        local F = require('tests/support/pnc_authoring_ui')()
        local Fields = PNC.NPCAuthoringFields
        local companion = F.Class:new(0, 0, 1060, 620, { mode = 'companion', parent = { presentationMode = 'debug' }, uiScale = 1 })
        companion:initialise(); companion:instantiate()
        T.falsy(Fields.CanRandomize(companion), 'host capability uses the actual editor mode')
        T.falsy(companion.randomizeButton, 'companion toolbar has no random action')
        local called = 0
        companion.presentationAdapter = { Randomize = function() called = called + 1 end }
        T.falsy(companion:invokeWorkflow('randomize'), 'hidden companion workflow route is rejected')
        T.equal(called, 0, 'rejected workflow cannot touch canonical generation')
        local combo = F.Base:new(0, 0, 1, 1)
        Fields.Options(companion, combo, { { id = 'random', label = 'Random' }, { id = '__random', label = 'Random' }, { id = '', label = 'None' }, { id = 'Long', label = 'Long' } }, nil)
        for _, option in ipairs(combo.options) do T.falsy(option.text == 'Random', 'no Random option is visible in companion mode') end
        T.equal(combo.options[combo.selected].data, '__current', 'generated appearance is a display-only current selection')
        Fields.Select(companion, combo, 'Long')
        T.equal(combo.options[combo.selected].data, 'Long', 'concrete styles bind by semantic value')
        local debug = { presentationMode = 'debug' }
        Fields.Options(debug, combo, { { id = 'random', label = 'Random' } }, 'random')
        T.equal(combo.options[combo.selected].data, 'random', 'debug retains random choices')
        -- Production appearance builders obey the same capability, not option indexes.
        local A = ISPNCUniqueNPCAppearanceWindow
        A.Internal = { tr = function(_, fallback) return fallback end,
            voiceOptions = function() return { { id = 1, label = 'Chris' } } end,
            addOptions = function(control, values) Fields.Options(debug, control, values, values[1] and values[1].id) end,
            selectData = function(control, id) Fields.Select(debug, control, id) end,
            comboData = function(control) return control.options[control.selected].data end }
        T.load('ProjectHoomans', 'client', 'PNC/UI/UniqueNPCEditor/PNC_UniqueNPCAppearanceWindow_Controls_Options.lua')
        getAllOutfits = function() return { size = function() return 1 end, get = function() return 'Bandit' end } end
        local appearance = setmetatable({ parentEditor = companion, draft = { isFemale = false }, outfitCombo = F.Base:new(0, 0, 1, 1), voiceCombo = F.Base:new(0, 0, 1, 1), voiceSampleCombo = F.Base:new(0, 0, 1, 1) }, { __index = A })
        appearance:buildOutfitOptions(); appearance:buildVoiceOptions()
        for _, control in ipairs({ appearance.outfitCombo, appearance.voiceCombo }) do
            for _, option in ipairs(control.options) do T.falsy(option.text == 'Random', 'production appearance catalogs omit companion random choices') end
        end
        local changed = 0
        A.Internal.Appearance = { Normalize = function(value) return value end }
        T.load('ProjectHoomans', 'client', 'PNC/UI/UniqueNPCEditor/PNC_UniqueNPCAppearanceWindow_Editing.lua')
        function appearance:markChanged() changed = changed + 1 end
        appearance.draft.identity = { survivor = { hairModel = 'Long' } }
        appearance:onHairChanged({ selected = 1, options = { { data = '__random' } } })
        T.equal(appearance.draft.identity.survivor.hairModel, 'Long', 'stale random style callback cannot clear companion hair')
        T.equal(changed, 0, 'rejected random style cannot commit')
        appearance:onAppearanceToggle(1, true, "chestHair")
        T.equal(appearance.draft.identity.survivor.chestHair, true, 'checked appearance toggle authors true')
        appearance:onAppearanceToggle(1, false, "chestHair")
        T.equal(appearance.draft.identity.survivor.chestHair, false, 'unchecked appearance toggle authors false')
        appearance.draft.isFemale = true
        appearance:onAppearanceToggle(1, true, "chestHair")
        T.equal(changed, 2, 'disabled female chest hair cannot be authored by a stale click')
        appearance:onAppearanceToggle(1, true, "hairStubble")
        T.equal(appearance.draft.identity.survivor.hairStubble, true, 'female scalp stubble stays editable')
    end)

    T.test("npc_authoring_preset_preview", function()
        local F = require('tests/support/pnc_authoring_session')()
        local T, Session, copy, ID = F.T, F.Session, F.copy, F.TID
        local Presets = require 'PNC/CharacterCreation/PNC_StartingCompanionPresets'
        local Preview = require 'PNC/UI/NPCAuthoring/PNC_NPCAuthoringPresetPreview'
        local CompanionPreview = require 'PNC/UI/StartingCompanions/PNC_StartingCompanionPresetPreview'
        local created, resolved = 0, {}
        PNC.UniqueNPCs.Resolve = function(def, options)
            created = created + 1
            resolved[#resolved + 1] = copy(def)
            local record = copy(def)
            record.identitySeed = options.identitySeed
            record.inventory = { items = {}, worn = {}, attached = {}, equipped = {} }
            record.runtime = { appearanceCache = copy(def.identity and def.identity.survivor or {}) }
            return record
        end
        PNC.Identity.RollAppearance = function(record) return record.runtime.appearanceCache end
        PNC.Identity.BuildPortraitSummary = function() return { revision = 1 } end
        local context = F.context('Reyes', true, 'straight')
        local session = Session.New({ sessionSeed = 42, context = context })
        session:Reconcile({ ID.BROTHER, ID.FRIEND }, context)
        T.truthy(session:SetField(ID.BROTHER, 'identity.forename', 'Riley'))
        T.truthy(session:SetField(ID.FRIEND, 'identity.forename', 'Sam'))
        T.truthy(session:SetField(ID.FRIEND, 'identity.isFemale', true))
        T.truthy(session:SetField(ID.FRIEND, 'startingItems', { { type = 'Base.Axe', equipSlot = 'primary' } }))
        local payload = Presets.FromSession(session, 'My roster')
        local hash = F.Authoring.Registry.Hash
        local payloadBefore, sessionBefore = hash(payload), hash(session:FinalBlueprints())
        local provider = CompanionPreview.BuildProvider(payload, context)
        T.equal(created, 0, 'opening a roster does not construct every native portrait')
        local first, label, count = provider(1)
        T.truthy(first, 'first saved roster member has a portrait')
        T.equal(count, 2, 'roster reports every saved member')
        T.contains(label, 'Riley', 'portrait caption uses resolved identity')
        T.equal(first.isFemale, false, 'brother preview follows fixed gender policy')
        T.equal(resolved[1].identity.survivor.surname, 'Reyes', 'preview resolves current-player surname inheritance')
        T.equal(provider(1), first, 'reselecting a member reuses its stable native snapshot')
        T.equal(created, 1, 'cached selection never rerolls or creates another NPC')
        local second, secondLabel = provider(2)
        T.truthy(second, 'second roster member has a portrait')
        T.truthy(second.isFemale, 'friend preview retains freely authored gender')
        T.contains(secondLabel, 'Sam', 'cycling portraits follows the selected roster member')
        T.equal(resolved[2].startingItems[1].type, 'Base.Axe', 'saved exact weapon reaches preview resolution')
        T.equal(created, 2, 'only visited members construct a native preview')
        T.equal(hash(payload), payloadBefore, 'browsing never mutates the saved preset')
        T.equal(hash(session:FinalBlueprints()), sessionBefore, 'browsing never applies a preset to the live session')
        local single = CompanionPreview.BuildProvider(Presets.TemplateFromSession(session, ID.FRIEND, 'Sam'), context)
        local _, _, singleCount = single(1)
        T.equal(singleCount, 1, 'single companion presets expose one portrait')
        local invalid = CompanionPreview.BuildProvider({}, context)
        T.falsy(invalid(1), 'invalid saved data does not construct or leak an old portrait')

        local draft = F.Adapter.New(session, ID.FRIEND):BuildDraft()
        local before = hash(draft)
        local debugPreview = Preview.Draft(draft)
        T.truthy(debugPreview(1), 'debug saved-character provider uses the same canonical model')
        T.equal(hash(draft), before, 'debug browsing does not attach runtime state to the saved draft')
    end)

    T.test("npc_authoring_schema", function()
        -- uses shared kernel T
        PNC = { Identity = {} }
        T.addPackagePaths({ { "ProjectHoomans", "shared" } })

        local Authoring = require "PNC/Core/Identity/PNC_NPCAuthoring"
        local Registry = Authoring.Registry
        local Blueprint = Authoring.Blueprint
        local Resolver = Authoring.Resolver

        T.truthy(Registry.Validate(), "canonical field registry validates")
        T.truthy(Registry.Get("identity.nickname"), "nickname is registered")
        T.falsy(Registry.Get("alias"), "legacy alias is not registered")
        T.truthy(Registry.Fingerprint(), "registry fingerprint is available")

        local blueprint = Blueprint.New({ id = "unique:authoring", generationSeed = 17 })
        blueprint = Blueprint.Set(blueprint, "identity.forename", "Riley")
        blueprint = Blueprint.Set(blueprint, "identity.surname", "North")
        blueprint = Blueprint.Set(blueprint, "identity.nickname", "Rye")
        blueprint = Blueprint.Set(blueprint, "identity.isFemale", true)
        blueprint = Blueprint.Set(blueprint, "skills.baseLevels", { Cooking = 7 })
        blueprint = Blueprint.Set(blueprint, "appearance.hairStubble", true)
        blueprint = Blueprint.Set(blueprint, "appearance.beardStubble", false)
        blueprint = Blueprint.Clear(blueprint, "identity.nickname")

        local state, value = Blueprint.Get(blueprint, "identity.nickname")
        T.equal(state, "clear", "explicit clear is distinct from absent")
        T.equal(value, nil, "explicit clear has no value")
        T.equal(Blueprint.Get(blueprint, "identity.surname"), "value",
            "explicit value is distinct from clear")
        T.equal(Blueprint.Get(blueprint, "appearance.hairModel"), "absent",
            "absent field remains absent")

        local serialized = Blueprint.Serialize(blueprint)
        local loaded = Blueprint.Deserialize(serialized)
        T.truthy(loaded, "canonical sparse blueprint round-trips")
        T.equal(Blueprint.Fingerprint(loaded), Blueprint.Fingerprint(blueprint),
            "blueprint fingerprint is stable")
        local beardState, beardValue = Blueprint.Get(loaded, "appearance.beardStubble")
        T.equal(beardState, "value", "explicitly disabled beard stubble survives save")
        T.equal(beardValue, false, "disabled stubble stays a boolean")
        local definition = Blueprint.ToDefinition(loaded)
        T.equal(definition.identity.survivor.hairStubble, true, "scalp stubble reaches the survivor definition")
        T.equal(definition.identity.survivor.beardStubble, false, "disabled stubble reaches the survivor definition")
        local randomized = Blueprint.Randomize(blueprint, 18)
        T.falsy(Blueprint.Fingerprint(randomized) == Blueprint.Fingerprint(blueprint),
            "explicit randomize changes the blueprint fingerprint")

        local generated = Blueprint.New({ id = "unique:generated", generationSeed = 31 })
        local generatedA = Resolver.ResolvePlan(
            generated, {}, Resolver.Policies.Debug, { id = generated.id })
        local generatedB = Resolver.ResolvePlan(
            generated, {}, Resolver.Policies.Debug, { id = generated.id })
        T.equal(generatedA.definition.displayName, generatedB.definition.displayName,
            "same seed produces the same generated preview")
        T.equal(generatedA.definition.identity.survivor.forename,
            generatedB.definition.identity.survivor.forename,
            "same seed produces the same generated forename")
        local generatedRandom = Resolver.ResolvePlan(
            Blueprint.Randomize(generated, 32), {}, Resolver.Policies.Debug,
            { id = generated.id })
        T.falsy(generatedRandom.definition.displayName
            == generatedA.definition.displayName,
            "randomize changes the generated preview")

        local compact = Registry.EncodeCompact(blueprint)
        T.truthy(compact, "compact codec encodes canonical blueprint")
        local compactLoaded = Registry.DecodeCompact(compact)
        T.equal(Blueprint.Fingerprint(compactLoaded), Blueprint.Fingerprint(blueprint),
            "compact codec preserves sparse intent")
        local incompatible = Registry.Copy(compact)
        incompatible.registryFingerprint = "registry:incompatible"
        local rejected, reason = Registry.DecodeCompact(incompatible)
        T.falsy(rejected, "incompatible compact schema is rejected atomically")
        T.equal(reason, "registry_fingerprint_mismatch", "incompatibility reason")

        local policy = Resolver.PolicyForStartingCompanion({
            id = "PNC_HasBrother",
            relationshipKind = "brother",
            sex = "male",
            sharesSurname = true,
            sharesAppearance = true,
        })
        local starter = Blueprint.New({ id = "starter:brother", generationSeed = 23 })
        starter = Blueprint.Set(starter, "identity.surname", "Authored")
        starter = Blueprint.Set(starter, "identity.isFemale", true)
        starter = Blueprint.Clear(starter, "identity.nickname")
        local rejectedClear, clearReason = Blueprint.Clear(
            starter, "appearance.skinTexture", policy)
        T.falsy(rejectedClear, "mandatory relationship field cannot be cleared")
        T.equal(clearReason, "mandatory_field_cannot_clear:appearance.skinTexture",
            "mandatory clear rejection is explicit")
        local plan = Resolver.ResolvePlan(starter, {
            playerSurname = "Current",
            playerFemale = true,
            playerAppearance = {
                skinTexture = "FemaleBody03",
                skinColor = { r = 0.8, g = 0.7, b = 0.6 },
                hairColor = { r = 0.1, g = 0.2, b = 0.3 },
            },
        }, policy, { id = "starter:brother" })
        T.truthy(plan, "relationship policy resolves a starter blueprint")
        T.equal(plan.definition.identity.survivor.surname, "Current",
            "mandatory surname binding overrides authored value")
        T.equal(plan.definition.isFemale, false,
            "mandatory relationship sex binding overrides authored value")
        T.equal(plan.trace.fields["identity.surname"].source, "inherited",
            "trace identifies inherited relationship surname")
        T.equal(plan.trace.fields["identity.isFemale"].source, "derived",
            "trace identifies derived relationship sex")
        T.equal(plan.trace.fields["appearance.skinTexture"].value, "MaleBody03",
            "trace carries bounded inherited appearance value")

        local explicitDisplayName = Blueprint.Set(
            Blueprint.New({ id = "starter:display", generationSeed = 23 }),
            "identity.displayName",
            "Riley Authored"
        )
        local displayPlan = Resolver.ResolvePlan(explicitDisplayName, {
            playerSurname = "Current",
            playerFemale = true,
            playerAppearance = {
                skinTexture = "FemaleBody03",
                skinColor = { r = 0.8, g = 0.7, b = 0.6 },
                hairColor = { r = 0.1, g = 0.2, b = 0.3 },
            },
        }, policy, { id = "starter:display" })
        T.truthy(displayPlan, "starter name projection resolves")
        T.equal(displayPlan.definition.displayName, "Riley Current",
            "inherited surname is reflected in the shared preview name")
        T.equal(displayPlan.definition.identity.survivor.forename, "Riley",
            "explicit display name supplies the canonical forename")
        T.equal(displayPlan.trace.fields["identity.displayName"].source, "derived",
            "name projection is visible as a derived trace field")
        T.equal(displayPlan.trace.fields["identity.displayName"].editable, false,
            "relationship name projection is locked by policy")

        local retired = Registry.RetireWireCode(900)
        T.truthy(retired, "unused wire code can be retired")
        local registered, registerReason = Registry.Register({
            id = "test.retiredWireCode",
            wireCode = 900,
            valueType = "string",
            authorable = true,
            persistable = true,
            networkable = true,
        })
        T.falsy(registered, "retired wire code cannot be reused")
        T.equal(registerReason, "wire_code_retired",
            "wire-code lifecycle is immutable")

        local futureRegistered, futureReason = Registry.Register({
            id = "test.futureField",
            wireCode = 901,
            valueType = "string",
            runtimePath = { "futureField" },
            draftPath = { "futureField" },
            authorable = true,
            persistable = true,
            networkable = true,
            bindingAllowed = false,
            clearable = true,
            limits = { maxLength = 32 },
        })
        T.truthy(futureRegistered, futureReason)
        local futureBlueprint = Blueprint.New({ generationSeed = 41 })
        futureBlueprint = Blueprint.Set(futureBlueprint, "test.futureField", "kept")
        local futureDefinition = Blueprint.ToDefinition(futureBlueprint)
        T.equal(futureDefinition.futureField, "kept",
            "one registry registration reaches the concrete serializer")
        T.truthy(Registry.Get("test.futureField"),
            "future field is visible through the shared registry")
    end)

    T.test("npc_authoring_scoped_generation", function()
        local F = require('tests/support/pnc_authoring_session')()
        local T, Session, Adapter, B, M, IDs = F.T, F.Session, F.Adapter, F.Blueprint, F.Model, F.TID
        local V = PNC.NPCAuthoringVariation
        local session = Session.New({ sessionSeed = 77, context = F.context('Family', false, 'straight') })
        session:Reconcile({ IDs.BROTHER, IDs.FRIEND, IDs.IS_MARRIED }, session:GetContext())
        PNC.IdentityNames.Generate = function(seed) return 'New' .. seed .. ' Surname' end
        PNC.IdentityNames.ResolveNickname = function() return 'Nickname' end
        PNC.SkillCatalog.GetGroups = function() return { { skills = { { id = 'Cooking' }, { id = 'Aiming' } } } } end
        PNC.SkillCatalog.Find = function(id) return (id == 'Cooking' or id == 'Aiming') and {} end
        PNC.NPCTraits.GetDefinitions = function() return { { id = 'steady' }, { id = 'reckless' }, { id = IDs.FRIEND } } end
        PNC.NPCTraits.ResolveSet = function(set) return set, set.steady and set.reckless and { 'conflict' } or {} end
        local types = { 'Brave', 'Cowardly', 'pnc:pnc_hasfriend' }
        CharacterTraitDefinition = { getTraits = function() return { size = function() return #types end, get = function(_, n)
            local id = types[n + 1]
            return { getType = function() return { getName = function() return id end } end }
        end } end }
        M.EnsureRuntimeRecord = function() return { inventory = { items = {
            shirt = { type = 'Base.NewShirt', wornSlot = 'Torso', itemState = { visualTextureChoice = 3 } },
            axe = { type = 'Base.Axe', equipSlot = 'primary', stack = 1 },
            document = { type = 'Base.IDcard', templateKey = 'tmpl:identity_card:identity' },
        } } } end
        M.BuildPortraitSpec = function() return { appearance = { hairModel = 'Short', beardModel = '', skinTexture = 'MaleBody05', hairColor = { r = .8, g = .7, b = .6 } } } end
        local brother = Adapter.New(session, IDs.BROTHER)
        local original = session:GetBlueprint(IDs.BROTHER)
        local seed = original.generationSeed
        T.truthy(brother:RandomizeTab('bio'), 'Bio dice commits a canonical variation')
        local afterBio = session:GetBlueprint(IDs.BROTHER)
        T.equal(B.Get(afterBio, 'identity.surname'), 'absent', 'Bio dice cannot author inherited surname')
        T.equal(session:GetSlot(IDs.BROTHER).resolvedDefinition.identity.survivor.surname, 'Family', 'family surname is respected')
        T.equal(afterBio.generationSeed, seed, 'Bio does not reroll other generated tabs')
        T.truthy(brother:RandomizeTab('attributes'), 'attribute dice uses canonical skill/trait validators')
        local afterAttrs = session:GetBlueprint(IDs.BROTHER)
        local _, skills = B.Get(afterAttrs, 'skills.baseLevels')
        T.truthy(skills.Cooking ~= nil and skills.Aiming ~= nil, 'loaded skill catalog is used')
        local _, physiological = B.Get(afterAttrs, 'traits.physiological')
        T.falsy(physiological['pnc:pnc_hasfriend'], 'native companion-selection traits are excluded')
        local _, npc = B.Get(afterAttrs, 'traits.npc')
        local _, dynamic = B.Get(afterAttrs, 'traits.dynamic')
        T.falsy((npc or {}).steady and (dynamic or {}).reckless or (npc or {}).reckless and (dynamic or {}).steady, 'conflicting NPC/dynamic traits are not combined')
        local friend = Adapter.New(session, IDs.FRIEND)
        T.truthy(friend:RandomizeTab('loadout'), 'loadout dice materializes exact clothing and gear')
        local loadout = session:GetBlueprint(IDs.FRIEND)
        local _, appearance = B.Get(loadout, 'appearance')
        T.equal(appearance.slots.Torso.type, 'Base.NewShirt', 'new clothing is stored exactly')
        local _, items = B.Get(loadout, 'startingItems')
        T.equal(#items, 1, 'identity documents are not promoted into authored gear')
        T.equal(items[1].type, 'Base.Axe', 'generated held equipment becomes canonical gear')
        local gearHash = PNC.NPCAuthoring.Registry.Hash(items)
        T.truthy(friend:RandomizeTab('appearance'), 'appearance dice commits visual fields')
        local _, retainedGear = B.Get(session:GetBlueprint(IDs.FRIEND), 'startingItems')
        T.equal(PNC.NPCAuthoring.Registry.Hash(retainedGear), gearHash, 'appearance dice leaves loadout unchanged')
        local _, retainedAppearance = B.Get(session:GetBlueprint(IDs.FRIEND), 'appearance')
        T.equal(retainedAppearance.slots.Torso.type, 'Base.NewShirt', 'appearance dice does not reroll clothing')
        T.equal(B.Get(session:GetBlueprint(IDs.BROTHER), 'appearance.skinTexture'), 'absent', 'family skin remains un-authored')
        local before = B.Fingerprint(session:GetBlueprint(IDs.FRIEND))
        local clearedDraft = friend:BuildDraft()
        clearedDraft.authoringClears = { ['appearance.skinTexture'] = true, ['identity.nickname'] = true }
        local variedDraft = V.Generate(clearedDraft, 'appearance', 937)
        local variedBlueprint = M.BuildBlueprint(variedDraft)
        local textureState, texture = B.Get(variedBlueprint, 'appearance.skinTexture')
        T.equal(textureState, 'value', 'dice replaces an earlier explicit clear in its scope')
        T.equal(texture, 'MaleBody05', 'the newly materialized tone survives canonical serialization')
        T.truthy(variedDraft.authoringClears['identity.nickname'], 'dice retains unrelated explicit clears')
        local ok, why = friend:RandomizeTab('relations')
        T.falsy(ok, 'relationship randomization is left as a TODO')
        T.equal(why, 'backstory_pending', 'relationship TODO has an explicit reason')
        T.equal(B.Fingerprint(session:GetBlueprint(IDs.FRIEND)), before, 'relationship TODO does not mutate canonical data')
        -- A bisexual Lover is editable; changing orientation reinstates the real rule.
        session:Refresh(F.context('Family', false, 'bisexual'))
        local lover = Adapter.New(session, IDs.IS_MARRIED)
        T.truthy(lover:FieldCapability('identity.isFemale').editable, 'bisexual Lover has no gender constraint')
        T.truthy(session:SetField(IDs.IS_MARRIED, 'identity.isFemale', false), 'bisexual Lover accepts male choice')
        session:Refresh(F.context('Family', false, 'straight'))
        T.falsy(lover:FieldCapability('identity.isFemale').editable, 'constraint changes with player orientation without cached policy')
        T.equal(session:GetSlot(IDs.IS_MARRIED).resolvedDefinition.isFemale, true, 'straight rule remains authoritative')
        T.truthy(string.find(lover:FieldCapability('identity.isFemale').explanation, 'straight', 1, true), 'lock reason explains the current constraint')
        local rows = PNC.NPCAuthoringRelationshipPresentation.Rows(lover, lover:BuildDraft())
        T.truthy(string.find(rows[1].value, 'partner', 1, true), 'relationship page explains the NPC role in a full sentence')
        local Customization = require 'PNC/Core/Identity/PNC_StartingCompanionCustomization'
        local sanitized = Customization.SanitizeBlueprint(session:GetBlueprint(IDs.IS_MARRIED), F.StartingTraits.GetDefinition(IDs.IS_MARRIED))
        local biContext = F.context('Family', false, 'bisexual')
        local biPlan = F.Authoring.Resolver.ResolvePlan(sanitized, biContext, F.Authoring.Resolver.PolicyForStartingCompanion(F.StartingTraits.GetDefinition(IDs.IS_MARRIED), biContext))
        T.equal(biPlan.definition.isFemale, false, 'authority sanitization retains a valid bisexual partner choice')
        local straightContext = F.context('Family', false, 'straight')
        local straightPlan = F.Authoring.Resolver.ResolvePlan(sanitized, straightContext, F.Authoring.Resolver.PolicyForStartingCompanion(F.StartingTraits.GetDefinition(IDs.IS_MARRIED), straightContext))
        T.equal(straightPlan.definition.isFemale, true, 'authoritative orientation still overrides incompatible imported intent')
        UIFont = { Small = 1 }
        getTextManager = function() return { getFontHeight = function() return 20 end, MeasureStringX = function(_, _, text) return #text * 8 end } end
        local list = { items = {}, width = 180, setFont = function() end, setScrollHeight = function(self, height) self.scrollHeight = height end }
        for _, row in ipairs(rows) do list.items[#list.items + 1] = { item = row } end
        PNC.NPCAuthoringRelationshipPresentation.Layout(list)
        T.truthy(#list.items[1].item.lines > 1, 'long relationship descriptions wrap on compact layouts')
        T.truthy(list.scrollHeight > 8 * 20, 'relationship scroll extent includes wrapped explanation lines')
    end)

    T.test("npc_authoring_text_edit", function()
        -- uses shared kernel T
        local F = require("tests/support/pnc_authoring_ui")()
        local Fields, commits, previews = PNC.NPCAuthoringFields, 0, 0
        local editor = { textEdits = {}, syncing = false }
        function editor:fieldCapability() return { editable = true, visible = true } end
        function editor:pullForm() commits = commits + 1; self.textEdits = {}; return true end
        function editor:refreshPreview() previews = previews + 1 end
        local entry = F.Base:new(0, 0, 200, 28)
        Fields.BindText(editor, entry, 'identity.forename')
        editor.syncing = true
        entry:setText('Robin')
        editor.syncing = false
        entry:focus()
        entry.caret = 2
        local function insert(text, deleteCount)
            local caret = entry.caret
            entry.text = string.sub(entry.text, 1, caret - (deleteCount or 0)) .. text .. string.sub(entry.text, caret + 1)
            entry.caret = caret - (deleteCount or 0) + #text
            entry:onTextChange()
        end
        insert(' X')
        T.equal(entry:getText(), 'Ro Xbin', 'middle insertion and a space remain in native edit buffer')
        local cursor = entry.caret
        Fields.SyncText(editor, entry, 'Robin')
        T.equal(entry:getText(), 'Ro Xbin', 'resolved state cannot overwrite pending text')
        T.equal(entry.caret, cursor, 'caret stays where the user left it')
        T.truthy(entry.focused, 'synchronization does not remove focus')
        insert('', 1)
        insert('Pasted name')
        T.equal(commits, 0, 'typing/backspace/paste never runs the full form pipeline')
        entry:onCommandEntered()
        T.equal(commits, 1, 'Enter commits once')
        entry:unfocus()
        T.equal(commits, 1, 'focus loss after Enter does not recommit')
        entry:focus(); entry.caret = #entry.text; insert(' End')
        entry:unfocus()
        T.equal(commits, 2, 'focus loss commits a later edit once')
        T.equal(previews, 2, 'preview updates at commit boundaries only')
        entry:focus(); entry.caret = 0; insert('Start ')
        T.equal(commits, 2, 'first-character edits remain buffered')
        editor.textEdits = {}
        local old = entry.caret
        Fields.SyncText(editor, entry, entry:getText())
        T.equal(entry.caret, old, 'unchanged synchronization never calls SetText and moves caret')
        local parent = F.Base:new(0, 0, 300, 200)
        function editor:fieldCapability() return { editable = false, visible = true,
            sourceLabel = 'Inherited from Player', rule = 'relationship.family_appearance' } end
        Fields.Lock(editor, entry, 'appearance.skinTexture', parent)
        T.falsy(entry.editable, 'derived data stays in a non-editable input')
        T.truthy(entry.pncLock.visible, 'derived data exposes a lock')
        T.truthy(#entry.pncLock.tooltip > 0, 'disabled control has a separate hover reason')
        local gender = Fields.Gender(editor, parent)
        Fields.Lock(editor, gender, 'identity.isFemale', parent)
        local changed = 0
        function editor:onComboChanged() changed = changed + 1 end
        gender.buttons[2].onclick(gender)
        T.equal(changed, 0, 'locked gender cannot toggle even through the callback boundary')
        F.UI.StyleButton = function(button, variant)
            button.psychopatzVariant = variant
            button.backgroundColor = { g = variant == 'selected' and .34 or .10 }
        end
        gender:setEnabled(true)
        gender:selectData(true)
        T.equal(gender.buttons[2].psychopatzVariant, 'selected', 'selected gender belongs to theme state')
        gender:setEnabled(true)
        T.equal(gender.buttons[2].backgroundColor.g, .34, 'enabling cannot erase selected gender color')
        for _, b in ipairs(gender.buttons) do F.UI.StyleButton(b, b.psychopatzVariant) end
        T.equal(gender.buttons[2].backgroundColor.g, .34, 'theme refresh retains selection')
        gender:setEnabled(false)
        T.equal(gender.buttons[2].psychopatzVariant, 'selected', 'locked selected value remains identifiable')
        T.equal(gender.buttons[2].textureColor.r, 1, 'disabled gender retains readable icon contrast')
        T.equal(gender.buttons[2].textureColor.a, 1, 'selected read-only icon remains fully visible')
        gender:setEnabled(true); gender.buttons[1].onclick(gender)
        T.equal(gender.selected, 1, 'unlocked friend-style gender toggles to male')
        T.equal(gender.buttons[1].psychopatzVariant, 'selected', 'new selection is highlighted')
        function editor:fieldCapability() return { editable = false, visible = true, source = 'generated' } end
        Fields.Lock(editor, entry, 'appearance.skinTexture', parent)
        T.equal(entry.pncLocked, false, 'generic unavailable data has no trait-constraint padlock')
        T.falsy(entry.pncLock.visible, 'lock icon is hidden without a real constraint')
        function editor:fieldCapability() return { editable = false, visible = true, constraint = true, explanation = 'Father requires a male companion.' } end
        Fields.Lock(editor, gender, 'identity.isFemale', parent)
        T.equal(gender.pncLock.tooltip, 'Father requires a male companion.', 'constraint tooltip uses the current relationship explanation')
        function editor:fieldCapability() return { editable = true, visible = true, constraint = false } end
        Fields.Lock(editor, gender, 'identity.isFemale', parent)
        T.falsy(gender.pncLock.visible, 'switching to an unconstrained type removes the lock')
        T.truthy(gender.enabled, 'the unconstrained control is editable again')
    end)

    T.test("npc_authoring_variation_action", function()
        -- uses shared kernel T
        local F = require('tests/support/pnc_authoring_ui')()
        T.load('ProjectHoomans', 'client', 'PNC/UI/UniqueNPCEditor/PNC_UniqueNPCEditorWindow_Actions.lua')
        local e = F.Class:new(0, 0, 1060, 620, { mode = 'companion', uiScale = 1 })
        function e:syncControls() end -- Form synchronization is covered separately.
        function e:setStatus(value) self.statusText = value end
        e:initialise(); e:instantiate()
        local varied, refreshed = 0, 0
        local allowed, generationAllowed = true, true
        e.presentationAdapter = { RandomizeTab = function(_, scope) e.lastScope = scope; varied = varied + 1; return generationAllowed end }
        function e:pullForm() return allowed end
        function e:refreshFromAdapter(force) T.equal(force, false, 'scoped variation preserves unaffected preview state'); refreshed = refreshed + 1 end
        T.falsy(PNC.NPCAuthoringFields.CanRandomize(e), 'random selector policies remain disabled in companion creation')
        for _, scope in ipairs({ 'bio', 'appearance', 'attributes', 'loadout' }) do
            T.truthy(e.pageDice[scope].visible, 'a dice action is visible on each editable tab')
            e.pageDice[scope].onclick(e, e.pageDice[scope])
            T.equal(e.lastScope, scope, 'the real dice callback identifies its tab scope')
        end
        T.equal(varied, 4, 'all four editable tab actions use the companion transaction')
        T.equal(refreshed, 4, 'successful scoped actions refresh exactly once')
        T.falsy(e.pageDice.relations.enabled, 'relationship/backstory dice is a visible disabled TODO')
        allowed = false
        e.pageDice.appearance.onclick(e, e.pageDice.appearance)
        T.equal(varied, 4, 'invalid pending form cannot mutate appearance')
        e.textEdits = { firstName = 'Uncommitted name' }
        generationAllowed = false
        T.falsy(e:randomizeTab('bio'), 'rejected name generation reports failure')
        T.equal(e.textEdits.firstName, 'Uncommitted name', 'rejected generation preserves the pending name buffer')
        generationAllowed = true
        T.truthy(e:randomizeTab('bio'), 'successful name generation can replace pending names')
        T.equal(e.textEdits.firstName, nil, 'successful name generation releases the replaced buffer')
    end)

    T.test("npc_damage_commit", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local now = 1000
        local authority = true
        local dirty = {}

        PNC = {
            Core = {
                Now = function() return now end,
                IsAuthority = function() return authority end,
                Clamp = function(value, minimum, maximum)
                    return math.max(minimum, math.min(maximum, value))
                end,
            },
            Const = {
                DEFAULT_HP_MAX = 100,
                RECENT_DAMAGE_SHOW_MS = 4000,
                DEBUG_COMBAT_HOLD_MS = 1000,
                INCAPACITATED_GRACE_MS = 1000,
            },
            Sandbox = {
                CanZombieTargetRecord = function() return true end,
            },
            Registry = {
                MarkDirty = function(record, domain)
                    dirty[record.id] = domain
                end,
            },
            Health = { Internal = {} },
            NPCWounds = { Internal = {} },
        }

        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Health/PNC_Health/PNC_Health_LiveState.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Health/PNC_Health/PNC_Health_Damage.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Health/PNC_NPCWounds/PNC_NPCWounds_Definitions.lua"
        )

        PNC.NPCWounds.Ensure = function(record)
            local health = PNC.Health.Ensure(record)
            return health.body
        end
        PNC.NPCWounds.Recalculate = function() end
        PNC.NPCWounds.HasActiveInfection = function() return false end
        PNC.NPCWounds.Internal.Events = { emit = function() end }
        PNC.NPCWounds.Internal.EventTypes = { NPC_WOUNDED = "npc_wounded" }

        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Health/PNC_NPCWounds/PNC_NPCWounds_Mutation.lua"
        )

        local function makeRecord(id)
            return {
                id = id,
                alive = true,
                presenceState = "live",
                runtime = {},
                health = {
                    current = 100,
                    max = 100,
                    state = "normal",
                    downedAt = 0,
                },
            }
        end

        local function liveBody()
            return { isDead = function() return false end }
        end

        local function deadBody()
            return { isDead = function() return true end }
        end

        local target = makeRecord("hostile")
        local applied, detail = PNC.NPCWounds.ApplyCombatDamage(
            target,
            liveBody(),
            {
                amount = 10,
                partId = "Torso_Upper",
                type = "combat_melee",
                woundType = "scratch",
                attackerKind = "npc",
                attackerID = "follower",
            }
        )
        T.truthy(applied, "NPC melee damage reaches the health writer")
        T.equal(target.health.current, 90, "NPC melee damage reduces target HP")
        T.equal(detail.outcome, "wounded", "accepted damage returns a wound outcome")
        T.equal(detail.healthState, "normal", "accepted damage reports health state")
        T.truthy(target.health.body.wounds.Torso_Upper,
            "accepted damage creates the corresponding wound")

        target = makeRecord("ranged_target")
        applied, detail = PNC.NPCWounds.ApplyCombatDamage(
            target,
            liveBody(),
            {
                amount = 12,
                partId = "Torso_Upper",
                type = "combat_ranged",
                attackType = "ranged",
                attackKind = "ranged",
                woundType = "laceration",
                weaponFullType = "Base.Pistol",
                attackerKind = "npc",
                attackerID = "shooter",
            }
        )
        T.truthy(applied, "ranged NPC damage reaches the same authority writer")
        T.equal(detail.woundType, "bullet",
            "ranged damage is normalized to a bullet at the wound boundary")
        T.equal(target.health.body.wounds.Torso_Upper.type, "bullet",
            "ranged wound storage keeps the bullet type")

        target = makeRecord("dead_body_target")
        applied, detail = PNC.NPCWounds.ApplyCombatDamage(
            target,
            deadBody(),
            { amount = 10, partId = "Torso_Upper", attackerKind = "npc" }
        )
        T.falsy(applied, "dead engine body rejects NPC damage")
        T.equal(detail.reason, "dead_body", "dead body rejection is preserved")

        target = makeRecord("downed_target")
        target.health.state = "incapacitated"
        target.health.downedAt = now
        applied, detail = PNC.NPCWounds.ApplyCombatDamage(
            target,
            liveBody(),
            { amount = 10, partId = "Torso_Upper", attackerKind = "npc" }
        )
        T.falsy(applied, "incapacitated grace rejects immediate follow-up damage")
        T.equal(detail.reason, "incapacitated_grace",
            "incapacitated grace rejection is preserved")

        authority = false
        target = makeRecord("client_target")
        applied, detail = PNC.NPCWounds.ApplyCombatDamage(
            target,
            liveBody(),
            { amount = 10, partId = "Torso_Upper", attackerKind = "npc" }
        )
        T.falsy(applied, "non-authority cannot mutate NPC health")
        T.equal(detail.reason, "not_authority",
            "authority rejection is preserved")
    end)

    T.test("npc_fall_plant_protection", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "shared" } })

        local function list(values)
            return {
                size = function() return #values end,
                get = function(_, index) return values[index + 1] end,
            }
        end

        local function square(x, y, hasPlant)
            return {
                getX = function() return x end,
                getY = function() return y end,
                getZ = function() return 0 end,
                hasFarmingPlant = function() return hasPlant == true end,
            }
        end

        local scriptItem = {
            chanceToFall = 17,
            getChanceToFall = function(self) return self.chanceToFall end,
            DoParam = function(self, name, value)
                if name == "ChanceToFall" then
                    self.chanceToFall = tonumber(value)
                end
            end,
        }

        local visual = {
            getItemType = function() return "Base.Hat_Test" end,
            getScriptItem = function() return scriptItem end,
        }

        local safeSquare = square(10, 10, false)
        local plantSquare = square(11, 10, true)
        local currentSquare = plantSquare
        local currentX = 11.5
        local currentY = 10.5
        local currentZ = 0
        local cell = {
            getGridSquare = function(_, x, y)
                if x == 10 and y == 10 then return safeSquare end
                return nil
            end,
        }
        local zombie = {
            getModData = function() return { PNC_NPC = true } end,
            getItemVisuals = function() return list({ visual }) end,
            getSquare = function() return currentSquare end,
            getCell = function() return cell end,
            getX = function() return currentX end,
            getY = function() return currentY end,
            getZ = function() return currentZ end,
            setX = function(_, value) currentX = value end,
            setY = function(_, value) currentY = value end,
            setZ = function(_, value) currentZ = value end,
            setCurrent = function(_, value) currentSquare = value end,
        }

        PNC = {
            Core = {},
            LiveBodyControl = {
                EnforceManagedSafety = function() return true end,
                IsMultiplayer = function() return false end,
            },
        }

        local zombieUpdateHandler
        local tickHandler
        local weaponHitHandler
        Events = {
            OnZombieUpdate = {
                Remove = function() end,
                Add = function(handler) zombieUpdateHandler = handler end,
            },
            OnTick = {
                Remove = function() end,
                Add = function(handler) tickHandler = handler end,
            },
            OnWeaponHitCharacter = {
                Remove = function() end,
                Add = function(handler) weaponHitHandler = handler end,
            },
            OnGameStart = { Remove = function() end, Add = function() end },
            OnServerStarted = { Remove = function() end, Add = function() end },
        }

        T.load("ProjectHoomans", "shared", "PNC/Core/Base/PNC_Core.lua")
        T.load("ProjectHoomans", "shared",
            "PNC/Core/Pathing/PNC_LiveBodyControl/PNC_LiveBodyControl_Events.lua")

        zombieUpdateHandler(zombie)
        T.equal(scriptItem.chanceToFall, 0,
            "managed NPC visual clothing is protected during zombie update")
        T.equal(currentSquare, safeSquare,
            "managed NPC is moved off a crop square before vanilla trampling")

        tickHandler()
        T.equal(scriptItem.chanceToFall, 17,
            "visual clothing ChanceToFall is restored after the engine update")

        weaponHitHandler({}, zombie)
        T.equal(scriptItem.chanceToFall, 0,
            "weapon-hit knockdowns protect visual clothing before damage resolves")
        tickHandler()
        T.equal(scriptItem.chanceToFall, 17,
            "weapon-hit visual protection is restored after the tick")
    end)

    T.test("npc_foundation_core_presentation", function()
        -- uses shared kernel T
        T.load("tests/support/npc_foundation_fixture.lua")
        local Core = require "PsychopatzCore/Actors/PsychopatzActors"
        local Adapter = PNC.Persistence.CorePresentation
        local registry = Core.NewRegistry()
        local actor, actorReason = registry:Create({
            actorId = "npc:p6:hoomans-bridge",
            identitySeed = "p6-hoomans-bridge",
            world = { position = { x = 4, y = 8, z = 0 } },
        })
        T.truthy(actor, actorReason)
        T.truthy(Adapter, "Core presentation adapter missing")

        local portrait, portraitReason = Adapter.BuildPortrait(actor, PsychopatzCore)
        T.truthy(portrait, portraitReason)
        T.equal(portrait.actorID, actor.actorId, "portrait actor identity")
        T.equal(portrait.face.hairModel, actor.appearance.resolved.hairModel,
            "portrait appearance bridge")

        local entry, entryReason = Adapter.BuildMapEntry(actor, PsychopatzCore, {
            visibility = "public",
            knownTo = { "player:bridge" },
        })
        T.truthy(entry, entryReason)
        T.equal(entry.position.x, 4, "map position bridge")

        local request, requestReason = Adapter.BuildNearbyConversation(entry,
            PsychopatzCore, "player:bridge", 1)
        T.truthy(request, requestReason)
        T.equal(request.actorID, actor.actorId, "conversation actor bridge")

        local queue = Core.Notifications.NewQueue()
        local notice, noticeReason = Adapter.PublishNotification(queue,
            PsychopatzCore, {
                notificationID = "notice:p6:bridge",
                kind = "conversation_available",
                actorID = actor.actorId,
            })
        T.truthy(notice, noticeReason)
        T.equal(queue:List()[1].kind, "conversation_available",
            "notification bridge")
    end)

    T.test("npc_foundation_end_to_end", function()
        -- uses shared kernel T
        T.load("tests/support/npc_foundation_fixture.lua")
        local Core = require "PsychopatzCore/Actors/PsychopatzActors"
        local ActorInventory = Core.Inventory
        local HoomansProvider = PNC.Persistence.CoreProvider
        local dtRepository = os.getenv("PZ_TEST_DT_REPOSITORY")
            or "../DynamicTrading"

        DTLive = {}
        local DTProvider = dofile(dtRepository
            .. "/Contents/mods/DTCommon/" .. T.runtime("ProjectHoomans") .. "/media/lua/shared/DTLive/"
            .. "DTLive_CoreProvider.lua")
        DTAbstract = {}
        local AbstractProvider = dofile(dtRepository
            .. "/Contents/mods/DTCommon/" .. T.runtime("ProjectHoomans") .. "/media/lua/shared/DTAbstract/"
            .. "DTAbstract_CoreProvider.lua")

        DTCommon = {
            TraderStock = {
                EncodeItem = function(fullType, quantity)
                    return { fullType = fullType, quantity = quantity }
                end,
            },
            StockGenerator = {
                GenerateCandidates = function()
                    return { { fullType = "Base.Bandage", quantity = 2 } }
                end,
            },
            DEFAULT_STOCK = {},
        }
        pcall(dofile, dtRepository
            .. "/Contents/mods/DTCommon/" .. T.runtime("ProjectHoomans") .. "/media/lua/shared/DTCommon/"
            .. "DTCommon_TraderRestock.lua")
        local Policy = dofile(dtRepository
            .. "/Contents/mods/DTCommon/" .. T.runtime("ProjectHoomans") .. "/media/lua/shared/DTCommon/"
            .. "DTCommon_CoreActorPolicy.lua")

        local function truthy(value, label)
            if not value then error(label or "expected truthy") end
        end

        local function equal(actual, expected, label)
            if actual ~= expected then
                error((label or "equal") .. " expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual))
            end
        end


        local function coreInventoryCount(payload)
            local ledger, reason = ActorInventory.Decode(payload)
            truthy(ledger, reason)
            return ledger:Count()
        end

        local function firstCoreInventoryItemID(payload)
            local ledger, reason = ActorInventory.Decode(payload)
            truthy(ledger, reason)
            local items = ledger:List()
            truthy(items[1], "Core inventory item required")
            return items[1].itemId
        end

        local registry = Core.NewRegistry()
        local actor, actorReason = registry:Create({
            actorId = "npc:p9:combined",
            identitySeed = "p9-combined-seed",
            social = {
                relationships = {
                    ["player:user:alice"] = {
                        target = "player:user:alice",
                        approval = 55,
                        respect = 25,
                        familiarity = 20,
                    },
                },
            },
            world = { position = { x = 40, y = 41, z = 0 } },
        })
        truthy(actor, actorReason)
        truthy(Core.DefaultRegistry:Register(actor),
            "combined Core actor default registry projection")

        local function sync(updated)
            local current = registry:Get(actor.actorId)
            local committed, reason = registry:Commit(actor.actorId, {
                providerLease = updated.providerLease,
            }, current.revision)
            truthy(committed, reason)
            return registry:Get(actor.actorId)
        end

        local leased, leaseReason = DTProvider.Acquire(actor, PsychopatzCore, {
            owner = "ProjectHoomans:p9",
            authority = "server",
            now = 1,
        })
        truthy(leased, leaseReason)
        actor = sync(leased)

        local body = { bodyID = "body:p9:combined" }
        local bodyConfigured = false
        local materialized, materializeReason = DTProvider.Materialize(
            actor, PsychopatzCore, {
                owner = "ProjectHoomans:p9",
                authority = "server",
                now = 2,
                bodyFactory = function()
                    bodyConfigured = true
                    return "p9-fixture", body
                end,
                applyProjection = function(spawned, projection, record)
                    return spawned == body
                        and projection.identity.identitySeed
                            == record.identity.identitySeed
                        and projection.appearance.contract.policyHash
                            == record.appearance.contract.policyHash
                end,
            })
        truthy(materialized, materializeReason)
        truthy(bodyConfigured, "combined body lease configuration")
        actor = sync(materialized.actor)

        local record = {
            ca = Policy.New({
                actorID = actor.actorId,
                providerLease = actor.providerLease,
                relationshipPricing = true,
                restockItems = { { fullType = "Base.Bandage", quantity = 2 } },
            }),
        }
        local stock = { records = {} }
        function stock:add(item)
            self.records[#self.records + 1] = item
            return true
        end
        local restocked, restockReason = Policy.Restock(record, stock, {
            authority = "server",
            atSettlement = true,
            settlementID = "settlement:p9:integration",
            earned = true,
            now = 24,
        })
        truthy(restocked, restockReason)
        equal(#stock.records, 1, "combined DT stock exists")
        equal(coreInventoryCount(actor.personalInventory), 3,
            "merchant stock does not enter personal inventory")
        local pricing = Policy.PriceContext(record, {
            getUsername = function() return "alice" end,
        })
        truthy(pricing.relationshipModifier > 0,
            "combined relationship pricing reads Core social")
        equal(record.ca.provider, "DTLive", "DT records provider lease")

        local dematerialized, dematerializeReason = DTProvider.Dematerialize(
            actor, PsychopatzCore, {
                owner = "ProjectHoomans:p9",
                authority = "server",
                body = body,
                removeBody = function(record, removedBody)
                    return record.runtime.bodyLease ~= nil and removedBody == body
                end,
                now = 25,
            }
        )
        truthy(dematerialized, dematerializeReason)
        actor = sync(dematerialized.actor)
        equal(actor.providerLease.state, "abstract", "combined body release")

        local released, releaseReason = DTProvider.Release(actor, PsychopatzCore, {
            owner = "ProjectHoomans:p9",
            authority = "server",
            now = 26,
        })
        truthy(released, releaseReason)
        actor = sync(released)
        local abstract, abstractReason = AbstractProvider.Acquire(actor, PsychopatzCore, {
            owner = "DTAbstract:p9",
            authority = "server",
            now = 27,
        })
        truthy(abstract, abstractReason)
        local abstractProjection, projectionReason = AbstractProvider.Project(
            abstract, PsychopatzCore)
        truthy(abstractProjection, projectionReason)
        actor = sync(abstract)
        equal(abstractProjection.identity.identitySeed,
            actor.identity.identitySeed, "abstract provider identity continuity")
        equal(firstCoreInventoryItemID(abstractProjection.personalInventory),
            firstCoreInventoryItemID(actor.personalInventory),
            "abstract provider inventory continuity")

        local finalActor, finalReason = AbstractProvider.Release(abstract,
            PsychopatzCore, {
                owner = "DTAbstract:p9",
                authority = "server",
                now = 28,
            })
        truthy(finalActor, finalReason)
        actor = sync(finalActor)
        local saved = registry:Save()
        truthy(saved, "combined save")
        local fresh = Core.NewRegistry()
        truthy(fresh:Load(saved), "combined reload")
        local restored = fresh:Get(actor.actorId)
        equal(restored.providerLease.state, "released", "combined reload lease")
        equal(restored.identity.identitySeed, actor.identity.identitySeed,
            "combined reload identity")
        equal(restored.social.relationships["player:user:alice"].respect,
            actor.social.relationships["player:user:alice"].respect,
            "combined reload social")
    end)

    T.test("npc_foundation_gap_characterization", function()
        -- uses shared kernel T
        -- Reuse the source-backed parity baseline setup.  This loads the real Hoomans identity,
        -- appearance, inventory, relationship, and persistence modules before the
        -- focused foundation characterizations below.
        T.load("tests/support/npc_foundation_fixture.lua")

        local function newRecord(id)
            return PNC.Types.NewRecord({
                id = id,
                displayName = "Parity Merchant",
                identitySeed = 731,
                archetypeID = "parity_merchant",
                tacticalClass = "neutral",
                x = 104.5,
                y = 208.25,
                z = 0,
                anchorX = 100,
                anchorY = 200,
                anchorZ = 0,
                equipment = { worn = {}, attached = {} },
            })
        end

        -- Authored policy is now part of the normal versioned persistence contract.
        local authoredPolicy = {
            schemaVersion = 2,
            outfit = { mode = "none" },
            slots = {
                Torso_Upper = {
                    mode = "item",
                    type = "Base.Jacket",
                    wornSlot = "Torso_Upper",
                    itemState = { modData = { source = "authored" } },
                },
            },
        }
        local authored = newRecord("npc:foundation:appearance")
        authored.appearance = authoredPolicy
        local authoredPayload = PNC.Persistence.SerializeRecord(authored)
        T.truthy(authoredPayload.appearance,
            "authored appearance policy was unexpectedly omitted")
        T.equal(authoredPayload.appearanceContract.authored, true,
            "authored appearance contract missing")
        local restoredAuthored = PNC.Persistence.DeserializeRecord(
            authoredPayload, authored.id)
        T.truthy(restoredAuthored, "authored appearance record rejected")
        T.truthy(restoredAuthored.appearance,
            "authored appearance policy was not restored")

        -- SurvivorFactory resolves all four voice values and the serializer carries
        -- them under an explicit versioned profile.
        local voiced = newRecord("npc:foundation:voice")
        local sourceVoice = voiced.identity.survivor
        T.equal(sourceVoice.voice, "parity_voice", "factory voice")
        T.equal(sourceVoice.voicePrefix, "parity_voice", "factory voice prefix")
        T.equal(sourceVoice.voiceType, 3, "factory voice type")
        T.near(sourceVoice.voicePitch, 1.25, 0.000001, "factory voice pitch")
        local voicePayload = PNC.Persistence.SerializeRecord(voiced)
        local persistedVoice = voicePayload.identity.survivor
        T.equal(persistedVoice.voice, "parity_voice", "legacy voice persistence")
        T.equal(persistedVoice.voiceProfile.schemaVersion, 1,
            "voice profile schema")
        T.equal(persistedVoice.voiceProfile.voicePrefix, "parity_voice",
            "voice prefix persistence")
        T.equal(persistedVoice.voiceProfile.voiceType, 3,
            "voice type persistence")
        T.near(persistedVoice.voiceProfile.voicePitch, 1.25, 0.000001,
            "voice pitch persistence")
        T.truthy(persistedVoice.voiceProfile.complete,
            "complete voice profile marker")

        -- Exercise the real Hoomans -> Core virtual inventory bridge.  Custom names
        -- are a first-class item field; portable modData remains itemState data.
        local inventoryRecord = newRecord("npc:foundation:item-state")
        T.truthy(PNC.Inventory.CreateFromTemplate(inventoryRecord),
            "inventory template creation")
        T.truthy(PNC.Inventory.ApplyDelta(inventoryRecord, {
            {
                op = "add",
                item = {
                    id = "loot:foundation:01",
                    type = "Base.CustomLoot",
                    stack = 1,
                    container = "root",
                    customName = "Ledger",
                    legacyTemplateKey = "compat:foundation:item",
                    itemState = { modData = { source = "p0b" } },
                },
            },
        }, "p0b_item_state"), "item-state mutation")
        local beforeItem = inventoryRecord.inventory.items["loot:foundation:01"]
        T.equal(beforeItem.customName, "Ledger", "source custom name")
        T.equal(beforeItem.legacyTemplateKey, "compat:foundation:item",
            "source legacy template key")
        T.equal(beforeItem.itemState.modData.source, "p0b", "source modData")
        local inventoryPayload = PNC.Inventory.Serialize(inventoryRecord)
        T.truthy(inventoryPayload, "inventory payload")
        T.equal(inventoryPayload[2], "BASELINE_DELTA",
            "item-state fixture unexpectedly changed persistence mode")
        local legacyDelta
        for i = 1, #(inventoryPayload[5] and inventoryPayload[5][3] or {}) do
            local candidate = inventoryPayload[5][3][i]
            if candidate[3] and candidate[3][1] == "loot:foundation:01" then
                legacyDelta = candidate
                break
            end
        end
        T.truthy(legacyDelta, "legacy item delta missing")
        T.equal(legacyDelta[4], 2, "delta metadata schema was not versioned")
        local restoredInventoryRecord = newRecord("npc:foundation:item-state")
        T.truthy(PNC.Inventory.Deserialize(restoredInventoryRecord, inventoryPayload),
            "inventory payload rehydration")
        local afterItem = restoredInventoryRecord.inventory.items["loot:foundation:01"]
        T.truthy(afterItem, "portable item missing after rehydration")
        T.equal(afterItem.customName, "Ledger", "custom name changed")
        T.equal(afterItem.legacyTemplateKey, "compat:foundation:item",
            "legacy template key changed")
        T.equal(afterItem.itemState.modData.source, "p0b", "modData changed")

        -- The FULL bridge uses the same versioned metadata contract, so the exact
        -- item state is not dependent on delta mode.
        local fullRecord = newRecord("npc:foundation:item-state-full")
        T.truthy(PNC.Inventory.CreateFromTemplate(fullRecord),
            "full inventory template creation")
        T.truthy(PNC.Inventory.ApplyDelta(fullRecord, {
            {
                op = "add",
                item = {
                    id = "loot:foundation:full",
                    type = "Base.CustomLoot",
                    stack = 1,
                    container = "root",
                    legacyTemplateKey = "compat:foundation:full",
                    itemState = { modData = { source = "full" } },
                },
            },
        }, "p0b_item_state_full"), "full item-state mutation")
        fullRecord.inventoryPersistenceMode = "FULL"
        local fullPayload = PNC.Inventory.Serialize(fullRecord)
        T.equal(fullPayload[2], "FULL", "full inventory mode changed")
        T.equal(fullPayload[3][5], 2, "full metadata schema was not versioned")
        local restoredFullRecord = newRecord("npc:foundation:item-state-full")
        T.truthy(PNC.Inventory.Deserialize(restoredFullRecord, fullPayload),
            "full inventory payload rehydration")
        T.equal(restoredFullRecord.inventory.items["loot:foundation:full"].legacyTemplateKey,
            "compat:foundation:full", "full legacy template key changed")
    end)

    T.test("npc_foundation_parity_baseline", function()
        -- uses shared kernel T
        local CORE_ROOT = T.path("ProjectHoomans", "shared", "PNC/Core/")
        local SHARED_ROOT = CORE_ROOT

        T.addPackagePaths()

        local function deepCopy(value, seen)
            if type(value) ~= "table" then return value end
            seen = seen or {}
            if seen[value] then return seen[value] end
            local output = {}
            seen[value] = output
            for key, item in pairs(value) do
                output[deepCopy(key, seen)] = deepCopy(item, seen)
            end
            return output
        end

        local function equalValue(left, right, seen)
            if type(left) ~= type(right) then return false end
            if type(left) ~= "table" then return left == right end
            if left == right then return true end
            seen = seen or {}
            seen[left] = seen[left] or {}
            if seen[left][right] then return true end
            seen[left][right] = true
            for key, item in pairs(left) do
                if not equalValue(item, right[key], seen) then return false end
            end
            for key in pairs(right) do
                if left[key] == nil then return false end
            end
            return true
        end

        local function assertInventoryParity(before, after)
            local fields = {
                "id", "type", "stack", "container", "templateKey", "wornSlot",
                "equipSlot", "bagContainer", "wearableSlot", "fav",
                "interactionLocked", "interactionLockReason", "cond", "ammoCount",
            }
            local beforeItems = before and before.items or {}
            local afterItems = after and after.items or {}
            for itemID, item in pairs(beforeItems) do
                local restored = afterItems[itemID]
                T.truthy(restored, "inventory item missing: " .. tostring(itemID))
                for _, field in ipairs(fields) do
                    T.equal(restored[field], item[field],
                        "inventory field changed: " .. tostring(itemID) .. "." .. field)
                end
                T.truthy(equalValue(restored.itemState, item.itemState),
                    "portable item state changed: " .. tostring(itemID))
            end
            for itemID in pairs(afterItems) do
                T.truthy(beforeItems[itemID],
                    "unexpected inventory item after rehydration: " .. tostring(itemID))
            end
            T.truthy(equalValue(after.equipped, before.equipped),
                "equipped inventory slots changed")
            T.truthy(equalValue(after.worn, before.worn),
                "worn inventory slots changed")
        end

        local function persistedIdentityView(identity)
            local survivor = identity and identity.survivor or {}
            return {
                seed = identity and identity.seed,
                birth = identity and identity.birth,
                archetypeID = identity and identity.archetypeID,
                displayName = identity and identity.displayName,
                isFemale = identity and identity.isFemale,
                survivor = {
                    forename = survivor.forename,
                    surname = survivor.surname,
                    hairModel = survivor.hairModel,
                    beardModel = survivor.beardModel,
                    skinColor = survivor.skinColor,
                    hairColor = survivor.hairColor,
                    skinTexture = survivor.skinTexture,
                    voice = survivor.voice,
                },
            }
        end

        local function persistedAppearanceView(appearance)
            return {
                outfitItems = appearance and appearance.outfitItems,
                outfitItemSpecs = appearance and appearance.outfitItemSpecs,
                skinTexture = appearance and appearance.skinTexture,
                skinColor = appearance and appearance.skinColor,
                hairModel = appearance and appearance.hairModel,
                beardModel = appearance and appearance.beardModel,
                hairColor = appearance and appearance.hairColor,
                voice = appearance and appearance.voice,
            }
        end

        -- The engine boundary is deliberately deterministic and isolated.  The
        -- production identity factory still runs; only SurvivorFactory's native
        -- descriptor and equipment item construction are represented by fixtures.
        ZombRand = function(maximum)
            return math.max(0, math.floor(tonumber(maximum) or 1) - 1)
        end

        local visual = {
            getSkinTexture = function() return "MaleBody01" end,
            getHairModel = function() return "Hair_Short" end,
            getBeardModel = function() return "Beard_Short" end,
            getSkinColor = function()
                return { r = 0.41, g = 0.32, b = 0.27 }
            end,
            getHairColor = function()
                return { r = 0.12, g = 0.08, b = 0.04 }
            end,
        }

        local survivorDescription = {
            isFemale = function() return false end,
            setFemale = function(self, value) self.female = value end,
            getForename = function() return "Factory" end,
            getSurname = function() return "Merchant" end,
            getVoicePrefix = function() return "parity_voice" end,
            getVoiceType = function() return 3 end,
            getVoicePitch = function() return 1.25 end,
            getHumanVisual = function(self) return visual end,
        }

        SurvivorType = { Neutral = 1 }
        SurvivorFactory = {
            CreateSurvivor = function()
                return survivorDescription
            end,
        }

        PNC = {}
        T.load("PsychopatzCore", "shared", "PsychopatzCore/Traits/PsychopatzTraitRegistry.lua")
        T.load(CORE_ROOT .. "Base/PNC_Core.lua")
        T.load(CORE_ROOT .. "Base/PNC_Constants.lua")

        local archetype = {
            id = "parity_merchant",
            label = "Parity Merchant",
            skillBias = {},
            appearance = {
                schemaVersion = 2,
                mode = "authored",
                authority = "authored",
                variants = {
                    male = { { "Base.Shirt" } },
                    female = { { "Base.Dress" } },
                },
                spawnOutfit = { male = "Survivor", female = "Survivor" },
            },
            loadout = {
                bagChoices = {},
                supplies = {
                    {
                        key = "parity_bandage",
                        type = "Base.Bandage",
                        stack = 2,
                        preferredContainer = "root",
                    },
                },
                attached = {},
            },
            allowedJobs = { "merchant" },
        }

        PNC.Archetypes = {
            Get = function(id)
                return archetype
            end,
            GetColonistDefaults = function() return { archetype.id } end,
            GetHostileDefaults = function() return { archetype.id } end,
        }

        local bodyLocations = {
            ["Base.Shirt"] = "Torso_Upper",
            ["Base.Dress"] = "Dress",
        }
        PNC.Equipment = {
            NormalizeLoadoutSpec = function(value)
                value = type(value) == "table" and value or {}
                value.worn = type(value.worn) == "table" and value.worn or {}
                value.attached = type(value.attached) == "table" and value.attached or {}
                return value
            end,
            CreateItem = function(fullType)
                return {
                    getBodyLocation = function()
                        return bodyLocations[fullType]
                    end,
                    getFullType = function() return fullType end,
                    IsWeapon = function()
                        return fullType == "Base.HuntingKnife"
                    end,
                }
            end,
        }

        PNC.Sandbox = {
            NPCMeleeWeaponSpawnChance = function() return 0 end,
            NPCRangedWeaponSpawnChance = function() return 0 end,
        }
        PNC.UniqueNPCs = {
            GetInventoryTemplate = function() return nil end,
        }
        PNC.SkillCatalog = {
            GetAllSkillIDs = function() return {} end,
        }

        T.load(CORE_ROOT .. "Identity/PNC_Identity.lua")
        T.load(CORE_ROOT .. "Identity/PNC_Identity_Names.lua")
        T.load(CORE_ROOT .. "Identity/PNC_Identity_Appearance.lua")
        T.load(CORE_ROOT .. "Identity/PNC_Identity_Factory.lua")
        T.load(CORE_ROOT .. "Identity/PNC_Identity_Profile.lua")

        PNC.Identity.GetCoreArchetypePlan = function(record)
            local female = record and record.isFemale == true
            return {
                archetypeID = archetype.id,
                appearance = archetype.appearance,
                appearanceItems = female
                    and { "Base.Dress" } or { "Base.Shirt" },
                spawnOutfit = archetype.appearance.spawnOutfit,
                inventory = {
                    attached = archetype.loadout.attached,
                    items = archetype.loadout.supplies,
                },
            }
        end

        -- Use the production relationship normalizer so directed targets and memory
        -- records are tested through the same schema used by the live service.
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
        require "PsychopatzCore/Actors/PsychopatzFactionBanners"
        T.load(SHARED_ROOT .. "Factions/PNC_FactionTypes.lua")
        T.load(SHARED_ROOT .. "Relationships/PNC_RelationshipConstants.lua")
        T.load(SHARED_ROOT .. "Relationships/PNC_RelationshipStates.lua")
        T.load(SHARED_ROOT .. "Relationships/PNC_RelationshipTypes.lua")
        T.load(SHARED_ROOT .. "Relationships/PNC_RelationshipMath.lua")
        T.load(CORE_ROOT .. "Base/PNC_Types.lua")
        T.load(CORE_ROOT .. "Inventory/PNC_Inventory.lua")
        T.load(CORE_ROOT .. "Persistence/PNC_Persistence.lua")

        PNC.Registry = {
            Data = {},
            MarkDirty = function(record, domain)
                record._baselineDirtyDomain = domain
                return true
            end,
        }

        local targetKey = "npc:parity_friend"
        local social = PNC.RelationshipTypes.NewSocialState()
        local relationship = PNC.RelationshipTypes.NewRelationship(targetKey)
        relationship.approval = 21
        relationship.respect = 8
        relationship.familiarity = 4
        relationship.memories = {
            PNC.RelationshipTypes.NewMemory({
                id = "memory:parity:friend",
                type = "trade_helped",
                aboutKey = targetKey,
                createdAt = 12,
                lastEvaluatedAt = 12,
                approvalEffect = 21,
                respectEffect = 8,
                strength = 1,
                knowledgeSource = "experienced",
                tags = { merchant = true },
            }),
        }
        social.relationships[targetKey] = relationship
        social.revision = 2

        local record = PNC.Types.NewRecord({
            id = "npc:parity:merchant",
            displayName = "Parity Merchant",
            identitySeed = 731,
            archetypeID = archetype.id,
            tacticalClass = "neutral",
            x = 104.5,
            y = 208.25,
            z = 0,
            anchorX = 100,
            anchorY = 200,
            anchorZ = 0,
            recruited = true,
            social = social,
            equipment = { worn = {}, attached = {} },
        })
        T.truthy(record, "canonical NPC generator returned no record")
        PNC.Registry.Data[record.id] = record

        local initialIdentity = deepCopy(record.identity)
        local initialAppearance = deepCopy(PNC.Identity.RollAppearance(record))
        T.equal(initialIdentity.displayName, "Parity Merchant", "factory display name")
        T.equal(initialIdentity.survivor.voicePrefix, "parity_voice", "factory voice")
        T.equal(initialIdentity.survivor.hairModel, "Hair_Short", "factory hair")
        T.equal(initialIdentity.survivor.skinTexture, "MaleBody01", "factory skin texture")
        T.equal(initialAppearance.outfitItems[1], "Base.Shirt", "seeded clothing")

        local inventory = PNC.Inventory.CreateFromTemplate(record)
        T.truthy(inventory and inventory.items, "canonical inventory template missing")
        T.truthy(PNC.Inventory.ApplyDelta(record, {
            {
                op = "add",
                item = {
                    id = "loot:parity:01",
                    type = "Base.CustomLoot",
                    stack = 3,
                    container = "root",
                    itemState = { modData = { source = "parity" } },
                },
            },
        }, "npc_foundation_baseline"), "acquired item mutation")
        T.truthy(PNC.Inventory.ApplyDelta(record, {
            {
                op = "add",
                item = {
                    id = "weapon:parity:01",
                    type = "Base.HuntingKnife",
                    container = "root",
                },
            },
        }, "npc_foundation_weapon"), "weapon mutation")
        T.equal(PNC.Inventory.EquipPrimary(record, "weapon:parity:01"), true,
            "equipped weapon mutation")

        local payload = PNC.Persistence.SerializeRecord(record)
        T.truthy(payload, "NPC persistence payload missing")
        T.equal(payload.schemaVersion, PNC.Const.PERSISTENCE_VERSION,
            "current persistence schema")
        T.equal(payload.id, record.id, "stable NPC id serialized")
        T.truthy(payload.identity and payload.identity.survivor,
            "resolved identity omitted")
        T.truthy(payload.inventory, "personal inventory omitted")
        T.truthy(payload.social and payload.social.relationships[targetKey],
            "directed social record omitted")
        T.equal(payload.position.x, 104.5, "position x serialized")
        T.equal(payload.anchor.x, 100, "anchor x serialized")

        local restored = PNC.Persistence.DeserializeRecord(payload, record.id)
        T.truthy(restored, "NPC persistence rehydration rejected current payload")
        T.equal(restored.id, record.id, "stable NPC id rehydrated")
        T.equal(restored.identitySeed, record.identitySeed, "identity seed changed")
        T.truthy(equalValue(
            persistedIdentityView(restored.identity),
            persistedIdentityView(initialIdentity)
        ),
            "resolved identity changed during rehydration")
        T.equal(restored.x, record.x, "position changed during rehydration")
        T.equal(restored.anchorX, record.anchorX, "anchor changed during rehydration")

        local restoredRelationship = restored.social.relationships[targetKey]
        T.truthy(restoredRelationship, "directed relationship missing")
        T.equal(restoredRelationship.approval, relationship.approval,
            "relationship approval changed")
        T.equal(restoredRelationship.respect, relationship.respect,
            "relationship respect changed")
        T.equal(restoredRelationship.memories[1].id,
            "memory:parity:friend", "relationship memory changed")

        T.truthy(restored.persistedInventory, "inventory was not kept for lazy hydration")
        T.truthy(PNC.Inventory.Deserialize(restored, restored.persistedInventory),
            "personal inventory rehydration failed")
        assertInventoryParity(record.inventory, restored.inventory)
        T.truthy(equalValue(
            PNC.Inventory.Serialize(record),
            PNC.Inventory.Serialize(restored)
        ), "inventory payload changed after rehydration")

        local restoredAppearance = PNC.Identity.RollAppearance(restored)
        T.truthy(equalValue(
            persistedAppearanceView(restoredAppearance),
            persistedAppearanceView(initialAppearance)
        ),
            "seeded resolved appearance changed during rehydration")
        T.equal(restored.identity.survivor.voice,
            initialIdentity.survivor.voice, "voice changed during rehydration")
        T.equal(restored.inventory.equipped.primary, "weapon:parity:01",
            "equipped primary changed during rehydration")

        local unsupported = deepCopy(payload)
        unsupported.schemaVersion = payload.schemaVersion - 1
        T.equal(PNC.Persistence.DeserializeRecord(unsupported, record.id), nil,
            "unsupported persistence version was accepted")
    end)

    T.test("npc_monitor_track", function()
        -- uses shared kernel T
        local CLIENT_ROOT = T.path("ProjectHoomans", "client", "")

        package.preload["PsychopatzCore/UI/PsychopatzUI"] = function() return true end
        package.preload["PsychopatzCore/EventMarkers/PsychopatzEventMarkerHandler"] = function() return true end
        package.preload["PNC/UI/NPCMonitor/PNC_NPCMonitorSupport"] = function() return true end
        package.preload["PNC/UI/NPCMonitor/PNC_NPCMonitorView"] = function() return true end
        package.preload["ISUI/ISContextMenu"] = function()
            ISContextMenu = ISContextMenu or {}
            return ISContextMenu
        end

        local markerCalls = {}
        local removals = {}
        local rosterRequests = 0
        local onTick
        local now = 1000
        local selected = {
            id = "npc_anton",
            name = "Anton",
            tacticalClass = "colonist",
            presenceState = "abstract",
            x = 100,
            y = 200,
        }

        PsychopatzCore = {
            UI = {
                SetButtonVariant = function() end,
                NewWindow = function() return nil end,
            },
            EventMarkers = {
                markers = {},
                Set = function(id, icon, duration, x, y, color, description)
                    markerCalls[#markerCalls + 1] = {
                        id = id, icon = icon, duration = duration, x = x, y = y,
                        color = color, description = description,
                    }
                end,
                Remove = function(id) removals[#removals + 1] = id end,
            },
        }

        Events = {
            OnTick = { Add = function(callback) onTick = callback end },
            OnResetLua = { Add = function() end },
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
        function BaseWindow:new() return setmetatable({}, self) end
        PsychopatzWindow = BaseWindow

        PNC = {
            EventMarkers = PsychopatzCore.EventMarkers,
            Core = { Now = function() return now end },
            Network = {
                ClientState = {
                    debugRoster = { selected },
                },
            },
            Client = {
                RequestDebugRoster = function() rosterRequests = rosterRequests + 1 end,
            },
            NPCMonitorSupport = {
                FindBody = function(item) return item and item.body or nil end,
                SetOutlined = function() end,
            },
            NPCMonitorView = {
                CreateChildren = function() end,
                Layout = function() end,
                Render = function() end,
            },
        }

        T.load(CLIENT_ROOT .. "PNC/UI/PNC_NPCMonitor.lua")

        local window = setmetatable({
            list = {
                getItem = function()
                    return { item = selected }
                end,
            },
            updateControlState = function() end,
            requestResponsiveLayout = function() end,
        }, { __index = ISPNCNPCMonitor })

        window:onTrack()
        T.equal(PNC.NPCMonitor.trackedId, "npc_anton", "selected NPC tracked")
        T.equal(markerCalls[1].id, "pnc_npc_track:npc_anton", "marker namespace")
        T.equal(markerCalls[1].icon, "friend.png", "colonist marker icon")
        T.equal(markerCalls[1].x, 100, "abstract marker x")
        T.equal(markerCalls[1].y, 200, "abstract marker y")
        T.equal(markerCalls[1].description, "Anton", "marker description")

        selected.body = {
            getX = function() return 111 end,
            getY = function() return 222 end,
        }
        now = 2200
        onTick()
        T.equal(rosterRequests, 1, "tracking refreshes roster while monitor is closed")
        T.equal(markerCalls[2].x, 111, "live body marker x")
        T.equal(markerCalls[2].y, 222, "live body marker y")

        window:onTrack()
        T.equal(PNC.NPCMonitor.trackedId, nil, "second click clears tracking")
        T.equal(removals[1], "pnc_npc_track:npc_anton", "tracked marker removed")

        window:onTrack()
        T.equal(PNC.NPCMonitor.trackedId, "npc_anton", "NPC can be tracked again")
        PNC.Network.ClientState.debugRoster = {}
        now = 3400
        onTick()
        T.equal(PNC.NPCMonitor.trackedId, nil,
            "tracking clears when authoritative metadata disappears")
        T.equal(removals[2], "pnc_npc_track:npc_anton",
            "stale direction marker removed with metadata")

        PNC.Network.ClientState.uniqueNPCDebug = {
            entries = {
                {
                    displayName = "Gorgon Ramsee",
                    status = "alive",
                    runtime = {
                        runtimeNpcId = "npcGorgonRamsee_ABC",
                        name = "Gorgon Ramsee",
                        tacticalClass = "neutral",
                        presenceState = "abstract",
                        x = 300,
                        y = 400,
                        z = 0,
                    },
                },
            },
        }
        PNC.NPCMonitor.TrackTarget({
            id = "npcGorgonRamsee_ABC",
            name = "Gorgon Ramsee",
            x = 300,
            y = 400,
            z = 0,
        })
        T.equal(PNC.NPCMonitor.trackedId, "npcGorgonRamsee_ABC",
            "unique NPC can reuse tracking")
        T.equal(markerCalls[4].id, "pnc_npc_track:npcGorgonRamsee_ABC",
            "unique marker namespace")
        T.equal(markerCalls[4].description, "Gorgon Ramsee",
            "unique marker description")
    end)

    T.test("npc_type_palette", function()
        -- uses shared kernel T
        local FILE =
            T.path("ProjectHoomans", "client", "PNC/Presentation/")
            .. "PNC_NPCTypePalette.lua"

        PNC = {
            Const = { ORDER_FOLLOW = "follow" },
        }

        local Palette = T.load(FILE)
        T.equal(Palette, PNC.NPCTypePalette, "canonical presentation path retains the public palette object")
        T.equal(Palette.ResolveType({ tacticalClass = "neutral" }), "neutral",
            "neutral type")
        T.equal(Palette.ResolveType({ tacticalClass = "hostile" }), "hostile",
            "hostile type")
        T.equal(Palette.ResolveType({
            record = {
                recruited = true,
                tacticalClass = "colonist",
                orderSpec = { kind = "follow" },
            },
        }), "follower", "nested follower type")
        T.equal(Palette.ResolveType({
            snapshot = {
                recruited = true,
                tacticalClass = "colonist",
            },
        }), "colonist", "snapshot colonist type")
        T.equal(Palette.ResolveType({
            deathMarker = true,
            colonyOwned = true,
            colonist = true,
        }), "deadColonist", "dead colonist type")

        local hostile = Palette.Resolve({ tacticalClass = "hostile" })
        local theme = Palette.BuildConversationTheme({ tacticalClass = "hostile" })
        T.equal(hostile.r, 1, "map hostile red")
        T.equal(theme.accent.r, hostile.r, "conversation uses map red")
        T.equal(theme.accent.g, hostile.g, "conversation uses map green")
        T.equal(theme.accent.b, hostile.b, "conversation uses map blue")
    end)

    T.test("online_id_lookup_fallback", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local body = {
            getOnlineID = function() return 77 end,
        }
        local other = {
            getOnlineID = function() return 88 end,
        }
        local zombies = { other, body }
        local list = {
            size = function() return #zombies end,
            get = function(_, index) return zombies[index + 1] end,
        }

        PNC = {
            Const = {},
            Core = {
                Now = function() return 1000 end,
                IsAuthority = function() return false end,
            },
            Network = {
                Internal = {
                    SendToInterestedNPC = function() return 0 end,
                    SendToPlayer = function() return false end,
                },
            },
            WorldCensus = {
                FindByOnlineID = function()
                    -- Fresh remote replicas may not have entered the bounded census
                    -- yet. A miss must not terminate exact online-id resolution.
                    return nil
                end,
            },
        }

        getCell = function()
            return {
                getZombieList = function() return list end,
            }
        end

        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Networking/PNC_Network_CombatEvents.lua"
        )

        T.equal(PNC.Network.FindZombieByOnlineID(77), body,
            "census miss prevented exact engine-list online-id recovery")
        T.equal(PNC.Network.FindZombieByOnlineID(88), other,
            "fallback selected the wrong engine replica")
        T.equal(PNC.Network.FindZombieByOnlineID(99), nil,
            "missing online id returned an unrelated zombie")

        -- Ambiguous engine online IDs fail closed.
        zombies[#zombies + 1] = {
            getOnlineID = function() return 77 end,
        }
        T.equal(PNC.Network.FindZombieByOnlineID(77), nil,
            "duplicate engine online ids were guessed")
    end)
end)

return T.finish("presence_body.presence_body_foxtrot")
