-- Consolidated ProjectHoomans domain test suite: semantics_convo_engine/semantics_convo_engine_foxtrot (18 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("semantics_convo_engine.semantics_convo_engine_foxtrot", function()
    T.test("semantic_fuzzy", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PsychopatzCore = {}
        PNC = {}

        local Semantic = T.load(
            "PsychopatzCore",
            "shared",
            "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic.lua"
        )
        T.load("PsychopatzCore", "shared", "PsychopatzCore/ConvoEngine/DialogueState.lua")
        T.load("PsychopatzCore", "shared", "PsychopatzCore/ConvoEngine/DialogueRouter.lua")
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/PNC_SemanticCatalog.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Dialogue/ResponseCatalog.lua"
        )
        local Policy = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Dialogue/Policy.lua"
        )
        local Parser = Semantic.Parser

        local fuzzyFollow = Parser.Parse("folow me")
        T.equal(fuzzyFollow.action, "FOLLOW",
            "one missing character still recognizes a follow command")
        T.equal(fuzzyFollow.diagnostics.fuzzyMatch, true,
            "fuzzy recognition is visible in diagnostics")
        T.equal(fuzzyFollow.diagnostics.correctedTokens[1].matchedAlias,
            "follow me",
            "diagnostics expose the alias selected for a typo")
        T.equal(fuzzyFollow.diagnostics.correctedTokens[1].editDistance, 1,
            "diagnostics expose bounded edit distance")
        T.equal(fuzzyFollow.analysis.symbols[1].matchType, "fuzzy",
            "analysis identifies fuzzy concept symbols")
        T.equal(fuzzyFollow.diagnostics.recommendedRoute, "deterministic",
            "a high-confidence safe typo remains local")

        local transposedWait = Parser.Parse("stya here")
        T.equal(transposedWait.action, "STAY",
            "adjacent transposition still recognizes a wait command")
        T.equal(transposedWait.diagnostics.fuzzyMatch, true,
            "transposed wait records fuzzy recognition")

        local typoGreeting = Parser.Parse("helllo there")
        T.equal(typoGreeting.intent, "GREET",
            "a common greeting typo remains conversational")
        T.equal(typoGreeting.diagnostics.recommendedRoute, "deterministic",
            "a greeting typo stays on the local route")

        local typoWater = Parser.Parse("bring watre")
        T.equal(typoWater.action, "FETCH",
            "a misspelled object is retained in the semantic request")
        T.equal(typoWater.object.category, "WATER",
            "the fuzzy object resolves to the canonical concept")
        T.equal(typoWater.diagnostics.fuzzyMatch, true,
            "fuzzy object recognition is diagnosable")

        local state = PsychopatzCore.ConvoEngine.DialogueState.New({ participants = { "npc:mara" } })
        local safeDecision = Policy.Decide(fuzzyFollow, state, {
            llmEnabled = false,
            npcID = "mara",
        })
        T.equal(safeDecision.branch, "COMMAND_ACCEPTED",
            "safe fuzzy movement commands can proceed locally")
        T.equal(safeDecision.route, "deterministic",
            "safe fuzzy movement commands do not wait for the LLM")

        local riskyDecision = Policy.Decide(typoWater, state, {
            llmEnabled = false,
            npcID = "mara",
        })
        T.equal(riskyDecision.branch, "ASK_CLARIFICATION",
            "fuzzy inventory requests require confirmation")
        T.equal(riskyDecision.diagnostics.reason,
            "fuzzy_action_requires_confirmation",
            "fuzzy action safety policy is diagnosable")
        T.equal(riskyDecision.route, "deterministic",
            "fuzzy action safety does not require an LLM")

        local disabled = Parser.Parse("folow me", { enableFuzzy = false })
        T.falsy(disabled.action,
            "callers can disable fuzzy matching for strict parsing")
        T.equal(disabled.diagnostics.noMatch, true,
            "strict parsing retains the safe no-match result")
    end)

    T.test("semantic_generated_lexicon", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PsychopatzCore = {}
        PNC = {}
        PNC.ConvoEngine = PNC.ConvoEngine or {}

        local Semantic = T.load(
            "PsychopatzCore",
            "shared",
            "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic.lua"
        )
        T.load("PsychopatzCore", "shared", "PsychopatzCore/ConvoEngine/DialogueState.lua")
        T.load("PsychopatzCore", "shared", "PsychopatzCore/ConvoEngine/DialogueRouter.lua")
        local Catalog = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/PNC_SemanticCatalog.lua"
        )
        local GeneratedLexicon = T.load(
            "PsychopatzCore",
            "common",
            "PsychopatzCore/ConvoEngine/NLU/Generated/Lexicon/Catalog.lua"
        )
        local Policy = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Dialogue/Policy.lua"
        )
        local EntityResolver = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/PNC_SemanticEntityResolver.lua"
        )
        local ReferenceResolver = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Dialogue/ReferenceResolver.lua"
        )

        local Parser = Semantic.Parser
        local retrieve = Parser.Parse("Retrieve me some water.")
        T.equal(retrieve.action, "FETCH", "WordNet retrieve synonym maps to FETCH")
        T.equal(retrieve.object.category, "WATER", "retrieve keeps the existing object slot")

        local grab = Parser.Parse("Grab some food.")
        T.equal(grab.action, "FETCH", "the base grab lemma remains an executable alias")
        T.equal(grab.diagnostics.fuzzyMatch, false,
            "the base lemma does not depend on fuzzy matching")

        local pickUp = Parser.Parse("Pick up some food.")
        T.equal(pickUp.action, "FETCH", "multiword WordNet synonym maps to FETCH")
        T.equal(pickUp.object.category, "FOOD", "pick up keeps the object slot")

        local takeHold = Parser.Parse("Take hold of some food.")
        T.equal(takeHold.action, "FETCH", "sense-selected phrase maps to FETCH")
        T.equal(takeHold.object.category, "FOOD", "take hold of keeps the object slot")

        local assist = Parser.Parse("Can you assist me?")
        T.equal(assist.action, "HELP", "expanded WordNet HELP alias reaches the existing request grammar")
        local assistForm = Catalog.ResolveVerbForm("assisting")
        T.equal(assistForm.concept, "HELP", "expanded WordNet morphology targets HELP")
        T.equal(assistForm.lemma, "assist", "expanded morphology retains its reviewed lemma")
        T.equal(assistForm.form, "PROGRESSIVE", "expanded morphology retains its grammatical form")
        local declinedForm = Catalog.ResolveVerbForm("declined")
        T.equal(declinedForm.concept, "REFUSE", "expanded refusal morphology targets REFUSE")

        for _, entry in ipairs({
            { alias = "locomote", concept = "GO" },
            { alias = "possess", concept = "HAVE" },
            { alias = "desire", concept = "WANT" },
            { alias = "concur", concept = "AGREE" },
            { alias = "dissent", concept = "DISAGREE" },
        }) do
            local matches = Semantic.Registry.GetAliasMatches(entry.alias)
            T.truthy(#matches > 0, "expanded WordNet alias is registered: " .. entry.alias)
            T.equal(matches[1].id, entry.concept,
                "expanded WordNet alias keeps its canonical concept: " .. entry.alias)
        end

        local followingForm = Catalog.ResolveVerbForm("FOLLOWING")
        T.equal(followingForm.concept, "FOLLOW",
            "WordNet progressive morphology resolves to the reviewed follow concept")
        T.equal(followingForm.lemma, "follow",
            "follow morphology retains its selected WordNet lemma")
        T.equal(followingForm.form, "PROGRESSIVE",
            "follow morphology retains its grammatical form")
        local registeredFollowing = Semantic.Registry.LookupVerbForm("following")
        T.equal(registeredFollowing.concept, "FOLLOW",
            "the generated form is registered in the existing Core index")

        local stopFollowing = Parser.Parse("Please stop following me.")
        T.equal(stopFollowing.action, "STOP",
            "the opt-in progressive form maps to the existing stop action")
        T.equal(stopFollowing.diagnostics.matchedPattern, "pnc.command.stop_following",
            "following is accepted only by the explicit stop-following grammar")
        T.equal(stopFollowing.analysis.symbols[3].matchType, "verb_form",
            "the parser retains form provenance on the recognized verb")
        T.equal(stopFollowing.analysis.symbols[3].verbForm.form, "PROGRESSIVE",
            "the matched rule sees the progressive form tag")

        local followingStatement = Parser.Parse("I was following you.")
        T.falsy(followingStatement.action,
            "a progressive statement is not converted into a gameplay command")
        T.equal(followingStatement.diagnostics.noMatch, true,
            "the statement stays unresolved without a matching conversation rule")

        local grabsForm = Catalog.ResolveVerbForm("grabs")
        T.equal(grabsForm.concept, "FETCH",
            "third-person morphology resolves to the selected game concept")
        T.equal(grabsForm.lemma, "grab",
            "third-person morphology retains its base lemma")
        T.equal(grabsForm.form, "THIRD_PERSON",
            "third-person morphology retains its grammatical form")
        local grabs = Parser.Parse("Grabs some food.")
        T.falsy(grabs.action,
            "a third-person form cannot satisfy an imperative FETCH pattern")
        T.equal(grabs.diagnostics.noMatch, true,
            "a third-person form without a conversation rule remains unmatched")
        T.equal(grabs.diagnostics.fuzzyMatch, false,
            "exact morphology does not depend on fuzzy action recognition")
        T.equal(Policy.Decide(grabs, nil, { llmEnabled = false }).branch,
            "ASK_CLARIFICATION", "an unmatched form is not approved as a command")

        local grabbedForm = Catalog.ResolveVerbForm("GRABBED")
        T.equal(grabbedForm.concept, "FETCH",
            "WordNet past morphology resolves to the selected game concept")
        T.equal(grabbedForm.lemma, "grab",
            "past morphology retains its base lemma")
        T.equal(grabbedForm.form, "PAST",
            "past morphology retains its grammatical form")
        local grabbed = Parser.Parse("Grabbed me some food.")
        T.falsy(grabbed.action,
            "a past-tense form is not accepted as an executable FETCH command")

        local grabbingForm = Catalog.ResolveVerbForm("grabbing")
        T.equal(grabbingForm.concept, "FETCH",
            "WordNet progressive morphology resolves to the selected game concept")
        T.equal(grabbingForm.lemma, "grab",
            "progressive morphology retains its base lemma")
        T.equal(grabbingForm.form, "PROGRESSIVE",
            "progressive morphology retains its grammatical form")
        local grabbing = Parser.Parse("Grabbing me some food.")
        T.falsy(grabbing.action,
            "a progressive form is not accepted as an executable FETCH command")
        T.equal(grabbing.diagnostics.noMatch, true,
            "a progressive form cannot be captured as an item request")

        local verbFormAsItem = Parser.Parse("Bring me grabbing")
        T.falsy(verbFormAsItem.action,
            "a recognized verb form is not reclassified as an item name")
        T.equal(verbFormAsItem.diagnostics.noMatch, true,
            "verb morphology stays out of generic entity captures")

        local pickedUpForm = Catalog.ResolveVerbForm("Picked up")
        T.equal(pickedUpForm.lemma, "pick up",
            "multiword morphology resolves to the selected phrase lemma")
        T.equal(pickedUpForm.form, "PAST",
            "multiword past morphology retains its grammatical form")
        local pickedUp = Parser.Parse("Picked up some food.")
        T.falsy(pickedUp.action,
            "a past form cannot satisfy an imperative FETCH pattern")
        T.equal(pickedUp.diagnostics.noMatch, true,
            "a past form without a statement rule remains unmatched")
        T.equal(pickedUp.diagnostics.fuzzyMatch, false,
            "exact past morphology does not use fuzzy action matching")
        local pickedUpDecision = Policy.Decide(pickedUp, nil, { llmEnabled = false })
        T.equal(pickedUpDecision.branch, "ASK_CLARIFICATION",
            "an unmatched past-form report is sent to clarification")
        T.equal(pickedUpDecision.actionIntent, nil,
            "the decision contains no executable FETCH candidate")

        PNC.ConvoEngine.DialogueInput = { Internal = {} }
        local DialogueInput = T.load(
            "ProjectHoomans",
            "client",
            "PNC/ConvoEngine/Dialogue/Input_Actions.lua"
        )
        local blockedCandidate = DialogueInput.Internal.DispatchAction({}, {
            sequence = "morphology:1",
            ir = pickedUp,
            decision = pickedUpDecision,
        }, "Picked up some food.")
        T.equal(blockedCandidate, nil,
            "an unmatched past-form report never enters gameplay dispatch")

        local originalAlias = Parser.Parse("Can you bring me some water?")
        T.equal(originalAlias.action, "FETCH", "authored aliases remain registered")
        T.equal(originalAlias.object.category, "WATER",
            "authored aliases keep existing object interpretation")

        -- The worker and some tests load the catalog with dofile while its submodules
        -- use require. A reload must still validate the registry state, not one
        -- module-load closure's bookkeeping.
        Catalog = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/PNC_SemanticCatalog.lua"
        )
        T.equal(Catalog.registered, true, "catalog reload keeps generated aliases valid")
        T.equal(Parser.Parse("Retrieve me some water.").action, "FETCH",
            "generated alias survives a catalog reload")

        local gotMatches = Semantic.Registry.GetAliasMatches("got")
        T.equal(#gotMatches, 1, "ambiguous got form is not imported for FETCH")
        T.equal(gotMatches[1].id, "HAVE", "authored got meaning remains HAVE")
        T.equal(Catalog.ResolveVerbForm("got"), nil,
            "the ambiguous got form is not assigned WordNet morphology")
        for _, alias in ipairs(GeneratedLexicon.aliasesByConcept.FETCH) do
            local matches = Semantic.Registry.GetAliasMatches(alias)
            T.truthy(#matches > 0, "generated alias is present in the existing registry")
            for _, match in ipairs(matches) do
                T.equal(match.id, "FETCH", "generated aliases do not collide with other concepts")
            end
        end
        for _, alias in ipairs(GeneratedLexicon.aliasesByConcept.FOLLOW) do
            local matches = Semantic.Registry.GetAliasMatches(alias)
            T.truthy(#matches > 0, "generated FOLLOW lemma is present in the registry")
            for _, match in ipairs(matches) do
                T.equal(match.id, "FOLLOW", "generated FOLLOW lemma keeps its concept")
            end
        end

        local index = EntityResolver.BuildIndex({
            {
                id = "npc:sarah",
                entityType = "npc",
                name = "Sarah Connor",
                aliases = { "Sarah" },
            },
        })
        local router = PsychopatzCore.ConvoEngine.DialogueRouter.New({
            stateSpec = { maxEvents = 4 },
            parser = Parser.Parse,
            contextResolver = ReferenceResolver.Resolve,
            policy = Policy,
            context = {
                llmEnabled = false,
                semanticEntityIndex = index,
            },
        })
        local routed = router:Preview("Retrieve some water to Sarah.", nil,
            { timestamp = 100 })
        T.equal(routed.ir.action, "FETCH", "new alias uses the existing dialogue router")
        T.equal(routed.ir.object.category, "WATER",
            "new alias preserves the existing object role")
        T.equal(routed.ir.target.id, "npc:sarah",
            "existing entity resolution still binds the target")
        T.equal(routed.ir.target.unresolved, false,
            "known target remains resolved")

        local unsupportedFrom = Parser.Parse("Take the rifle from the locker.", { enableVerbFrames = false })
        T.equal(unsupportedFrom.source, nil,
            "lexical expansion does not invent a general FROM relation")
        T.truthy(Catalog.registered, "generated and authored concepts register together")
    end)

    T.test("semantic_gift_context", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PsychopatzCore = {}
        PNC = { ConvoEngine = {} }
        PNC.ConvoEngine = PNC.ConvoEngine or {}

        local Semantic = T.load(
            "PsychopatzCore",
            "shared",
            "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Dialogue/ContextState.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/PNC_SemanticContextConstraints.lua"
        )
        local ReferenceResolver = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Dialogue/ReferenceResolver.lua"
        )

        local ContextState = PNC.ConvoEngine.DialogueContextState
        local store = ContextState.New({
            maxTurns = 4,
            maxMentions = 8,
            maxFocus = 4,
        })

        PNC.Gifts = {
            Foundation = {
                MarketSenseAdapter = {
                    BuildFacts = function(fullType)
                        return {
                            fullType = fullType,
                            primary = "food",
                            category = "food",
                            subcategory = "fruit",
                            leaf = "apple",
                            tags = { "fruit" },
                            marketSenseTags = { "fruit", "food" },
                            capabilities = {
                                edible = true,
                                consumable = true,
                            },
                        }
                    end,
                },
            },
        }

        local recordedTurns = 0
        local lastRecordedIR
        PNC.ConvoEngine.DialogueInput = {
            Internal = {
                RecordContextTurn = function(view, ir, options)
                    recordedTurns = recordedTurns + 1
                    lastRecordedIR = ir
                    return view.session.semanticDialogueContext:RecordTurn(ir, {
                        speaker = options and options.speaker,
                        source = options and options.source,
                    })
                end,
            },
        }

        local GiftContext = T.load(
            "ProjectHoomans",
            "client",
            "PNC/ConvoEngine/PNC_SemanticGiftContext.lua"
        )
        local view = { session = { semanticDialogueContext = store } }
        local recorded = GiftContext.RecordTransfer(view, {
            npcId = "npc-alice",
            itemTypes = { "Base.Apple" },
            itemIDs = { "npc-item-42" },
        }, {
            mode = "auto",
            selection = {
                fullType = "Base.Apple",
                displayName = "Apple",
                facts = PNC.Gifts.Foundation.MarketSenseAdapter.BuildFacts(
                    "Base.Apple"
                ),
            },
        })
        T.equal(recorded, true, "authoritative gift enters semantic context")
        T.equal(recordedTurns, 1, "gift context creates one bounded semantic turn")
        local focus = store:GetFocus(1)[1]
        T.equal(focus.itemID, "npc-item-42",
            "gift context keeps the authoritative NPC item identity")
        T.equal(focus.fullType, "Base.Apple",
            "gift context keeps the stable item type for fallback selection")
        T.equal(focus.concept, "APPLE", "gift context keeps the MarketSense leaf")
        T.equal(focus.capabilities.edible, true,
            "gift context keeps the MarketSense consumption capability")
        T.equal(focus.marketSenseTags[1], "fruit",
            "gift context keeps MarketSense tags")

        local eat = Semantic.IR.New({
            rawText = "eat it",
            normalizedText = "eat it",
            intent = "REQUEST",
            speechAct = "REQUEST",
            action = "EAT",
            object = { reference = "IT", unresolved = true },
            confidence = 0.90,
        })
        local resolved = ReferenceResolver.Resolve(
            eat,
            nil,
            { semanticContextState = store },
            {}
        )
        T.equal(resolved.object.itemID, "npc-item-42",
            "eat it resolves to the gifted NPC item")
        T.equal(resolved.object.fullType, "Base.Apple",
            "resolved gift reference retains the stable item type")
        T.equal(resolved.object.unresolved, false,
            "gifted item reference is resolved")

        local manyTypes = {}
        local manyIDs = {}
        for index = 1, 14 do
            manyTypes[index] = "Base.Item" .. tostring(index)
            manyIDs[index] = "npc-item-" .. tostring(index)
        end
        T.equal(GiftContext.RecordTransfer(view, {
            npcId = "npc-alice",
            itemTypes = manyTypes,
            itemIDs = manyIDs,
        }, nil), true, "multi-item authoritative gift is recorded")
        T.equal(#lastRecordedIR.extensions.semanticMentions, GiftContext.MAX_ITEMS,
            "gift context projection keeps the existing item cap")
        T.equal(lastRecordedIR.extensions.semanticMentions[12].itemID,
            "npc-item-12", "gift context keeps the final permitted item identity")
        T.equal(lastRecordedIR.extensions.semanticMentions[13], nil,
            "gift context excludes items above the cap")

        local rejected, rejectedReason = GiftContext.RecordTransfer(view, {
            npcId = "npc-alice",
            itemTypes = {},
        }, nil)
        T.equal(rejected, false, "an item-less transfer is rejected")
        T.equal(rejectedReason, "gift_items_unavailable",
            "an item-less transfer keeps its explicit failure reason")

        T.equal(GiftContext.RecordTransfer(view, {
            npcId = "npc-alice",
            itemTypes = {},
        }, {
            selection = {
                fullType = "Base.Apple",
                displayName = "Apple",
                facts = PNC.Gifts.Foundation.MarketSenseAdapter.BuildFacts(
                    "Base.Apple"
                ),
            },
        }), true, "pending selection supplies a missing transfer type")
        T.equal(lastRecordedIR.extensions.semanticMentions[1].fullType,
            "Base.Apple", "pending selection keeps the stable item type")

        local originalInput = PNC.ConvoEngine.DialogueInput
        PNC.ConvoEngine.DialogueInput = nil
        local fallbackRecorded = GiftContext.RecordTransfer(view, {
            npcId = "npc-alice",
            itemTypes = { "Base.Apple" },
        }, nil)
        T.equal(fallbackRecorded, true,
            "gift context records directly when the dialogue input adapter is absent")
        PNC.ConvoEngine.DialogueInput = originalInput

        local Lifecycle = T.load(
            "ProjectHoomans",
            "client",
            "PNC/ConvoEngine/PNC_SemanticGiftLifecycle.lua"
        )
        local session = {}
        local started = Lifecycle.Begin(session, "gift-1", {
            mode = "auto",
            npcID = "npc-alice",
        }, 100)
        T.equal(started, true, "gift lifecycle accepts a new request")
        local duplicate, duplicateReason = Lifecycle.Begin(session, "gift-1", {}, 101)
        T.equal(duplicate, false, "gift lifecycle rejects an active duplicate")
        T.equal(duplicateReason, "gift_request_active",
            "active duplicate has a stable reason")
        T.equal(Lifecycle.Active(session, "npc-alice").requestID, "gift-1",
            "active gift is discoverable by NPC")
        Lifecycle.MarkHandled(session, "gift-1", 200)
        T.equal(Lifecycle.IsHandled(session, "gift-1"), true,
            "handled gift result is remembered")
        T.equal(Lifecycle.Get(session, "gift-1"), nil,
            "handled gift no longer retains pending payload")

        local expired = {}
        Lifecycle.Begin(expired, "gift-2", { mode = "auto" }, 0)
        T.equal(Lifecycle.Expire(expired, 2000, 1000), 1,
            "stale gift request expires")
        T.equal(Lifecycle.Get(expired, "gift-2").state, "expired",
            "expired result retains its semantic selection for a late callback")
    end)

    T.test("semantic_gift_followup", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PsychopatzCore = {}
        PNC = { ConvoEngine = {} }
        PNC.ConvoEngine = PNC.ConvoEngine or {}

        local Semantic = T.load(
            "PsychopatzCore",
            "shared",
            "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Dialogue/ContextState.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/PNC_SemanticContextConstraints.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/PNC_SemanticContextResolver.lua"
        )
        local ReferenceResolver = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Dialogue/ReferenceResolver.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/PNC_SemanticCatalog.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/PNC_SemanticConsumptionCatalog.lua"
        )
        local TaskRequest = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/PNC_SemanticTaskRequest.lua"
        )

        PNC.Gifts = {
            Foundation = {
                MarketSenseAdapter = {
                    BuildFacts = function(fullType)
                        return {
                            fullType = fullType,
                            primary = "food",
                            category = "food",
                            subcategory = "fruit",
                            leaf = "apple",
                            capabilities = {
                                edible = true,
                                consumable = true,
                            },
                            marketSenseTags = { "food", "fruit" },
                        }
                    end,
                },
            },
        }

        local store = PNC.ConvoEngine.DialogueContextState.New({
            maxTurns = 4,
            maxMentions = 8,
            maxFocus = 4,
        })
        local view = { session = { semanticDialogueContext = store } }
        PNC.ConvoEngine.DialogueInput = {
            Internal = {
                RecordContextTurn = function(currentView, ir, options)
                    return currentView.session.semanticDialogueContext:RecordTurn(
                        ir,
                        options
                    )
                end,
            },
        }

        local GiftContext = T.load(
            "ProjectHoomans",
            "client",
            "PNC/ConvoEngine/PNC_SemanticGiftContext.lua"
        )
        T.equal(GiftContext.RecordTransfer(view, {
            npcId = "npc-alice",
            itemTypes = { "Base.Apple" },
            itemIDs = { "npc-item-42" },
        }, {
            mode = "auto",
            selection = {
                fullType = "Base.Apple",
                displayName = "Apple",
                facts = PNC.Gifts.Foundation.MarketSenseAdapter.BuildFacts(
                    "Base.Apple"
                ),
            },
        }), true, "gift result records the authoritative item mention")

        local parsed = Semantic.Parser.Parse("well, eat it")
        local resolved = ReferenceResolver.Resolve(
            parsed,
            nil,
            { semanticContextState = store },
            {}
        )
        T.equal(resolved.action, "EAT", "follow-up keeps the compositional action")
        T.equal(resolved.object.itemID, "npc-item-42",
            "follow-up resolves to the authoritative gifted item")
        T.equal(resolved.object.fullType, "Base.Apple",
            "follow-up keeps the stable full type")
        T.equal(resolved.object.unresolved, false,
            "resolved follow-up is no longer unresolved")

        local request = TaskRequest.FromIR(resolved, {
            requestID = "eat-followup-1",
            rawText = resolved.rawText,
            npcID = "npc-alice",
        })
        T.truthy(request, "resolved follow-up crosses the task contract")
        T.equal(request.object.itemID, "npc-item-42",
            "task contract preserves the exact gifted item ID")

        PNC.ConvoEngine.ConsumptionTaskHandler = {}
        PNC.ConvoEngine.ActionPlanService = {}
        local Handler = T.load(
            "ProjectHoomans",
            "server",
            "PNC/ConvoEngine/SemanticConsumptionTaskHandler/PNC_SemanticConsumptionTaskHandler_Contract.lua"
        )
        T.load(
            "ProjectHoomans",
            "server",
            "PNC/ConvoEngine/SemanticConsumptionTaskHandler/PNC_SemanticConsumptionTaskHandler_Plan.lua"
        )
        local plan = Handler.BuildPlan(request, { npcID = "npc-alice" })
        T.truthy(plan, "resolved follow-up builds a consumption plan")
        T.equal(plan.steps[1].parameters.object.itemID, "npc-item-42",
            "selection step is pinned to the gifted item")
        T.equal(plan.steps[2].parameters.object.itemID, "npc-item-42",
            "commit step keeps the same item identity")

        local unresolvedRequest = TaskRequest.FromIR(
            Semantic.IR.New({
                rawText = "eat it",
                normalizedText = "eat it",
                intent = "REQUEST",
                speechAct = "REQUEST",
                action = "EAT",
                object = { reference = "IT", unresolved = true },
                confidence = 0.90,
            }),
            { requestID = "eat-unresolved-1", npcID = "npc-alice" }
        )
        local noPlan, noPlanReason = Handler.BuildPlan(
            unresolvedRequest,
            { npcID = "npc-alice" }
        )
        T.falsy(noPlan, "unresolved explicit references fail closed")
        T.equal(noPlanReason, "item_reference_unresolved",
            "unresolved reference reason remains explicit")
    end)

    T.test("semantic_gift_idempotency", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PNC = {
            Registry = {},
            Network = {},
            ServerInventory = { Internal = {} },
        }

        local lease = { token = "lease-token" }
        local record = {
            id = "npc-alice",
            runtime = { conversationLease = lease },
        }
        local transferCount = 0
        local authorizationCount = 0

        PNC.Registry.Get = function(id)
            return tostring(id) == record.id and record or nil
        end
        PNC.ServerInventory.Internal.canGift = function()
            authorizationCount = authorizationCount + 1
            return true, "gift_authorized", lease
        end
        PNC.ServerInventory.Internal.canManage = function()
            return true, "authorized"
        end
        PNC.ServerInventory.Internal.notify = function(_, success, reason, args, details)
            return success == true, reason, {
                success = success == true,
                reason = reason,
                npcId = args.id,
                requestId = args.requestId,
                gift = args.gift == true,
                details = details,
            }
        end
        PNC.ServerInventory.Internal.checkRevision = function()
            return true, 7
        end
        PNC.ServerInventory.Internal.transferPlayerToNPC = function()
            transferCount = transferCount + 1
            return true, "transferred_to_npc", {
                itemTypes = { "Base.Apple" },
                itemIDs = { "npc-item-1" },
            }
        end
        PNC.ServerInventory.Internal.transferNPCToPlayer = function()
            return false, "unused"
        end
        PNC.ServerInventory.Internal.applyGiftEffect = function(_, _, _, details)
            details.giftEffect = { kind = "food", disposition = "liked" }
            return details
        end

        T.load(
            "ProjectHoomans",
            "server",
            "PNC/Server/ServerInventory/PNC_ServerInventory_Transfer.lua"
        )
        local Service = PNC.ServerInventory
        local player = {}
        local request = {
            id = record.id,
            direction = "player_to_npc",
            itemIDs = { "player-item-1" },
            inventoryRevision = 7,
            gift = true,
            conversationToken = "lease-token",
            requestId = "gift-request-1",
        }

        local first, firstReason, firstPayload = Service.Transfer(player, request)
        T.equal(first, true, "first gift transfer succeeds")
        T.equal(firstReason, "transferred_to_npc", "first gift reason is preserved")
        T.equal(firstPayload.gift, true, "gift result is marked for client routing")
        T.truthy(lease.processedGiftRequests["gift-request-1"],
            "gift result is cached in the transient lease")
        local replayEligible = true and player and record
            and request.direction == "player_to_npc"
            and lease and tostring(lease.token or "")
                == tostring(request.conversationToken or "")
            and not (PNC.Const and PNC.Const.TACTICAL_CLASS_HOSTILE ~= nil
                and tostring(record.tacticalClass or "")
                    == tostring(PNC.Const.TACTICAL_CLASS_HOSTILE))
        T.equal(replayEligible, true, "test request is eligible for replay")

        local second, secondReason, secondPayload = Service.Transfer(player, request)
        T.equal(second, true, "duplicate gift returns the original success")
        T.equal(secondReason, firstReason,
            "duplicate gift returns the original reason")
        T.equal(transferCount, 1,
            "duplicate gift request does not transfer the item twice")
        T.equal(authorizationCount, 1,
            "duplicate gift is replayed before reauthorizing the lease")
        T.equal(secondPayload.details.itemIDs[1], "npc-item-1",
            "duplicate gift replays authoritative item identity")

        request.requestId = "gift-request-2"
        local third = Service.Transfer(player, request)
        T.equal(third, true, "a new gift request remains available")
        T.equal(transferCount, 2, "a new request performs a new transfer")
    end)

    T.test("semantic_gift_offer", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local originalPsychopatzCore = PsychopatzCore
        local originalPNC = PNC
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
        PNC = {}

        local Semantic = T.load(
            "PsychopatzCore", "shared", "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic.lua"
        )
        T.load(
            "ProjectHoomans", "shared", "PNC/ConvoEngine/PNC_SemanticCatalog.lua"
        )
        local Policy = T.load(
            "ProjectHoomans", "shared",
            "PNC/ConvoEngine/Dialogue/Policy.lua"
        )
        local Offer = T.load(
            "ProjectHoomans", "shared", "PNC/Gifts/PNC_GiftSemanticOffer.lua"
        )

        local function parse(value)
            local ir = Semantic.Parser.Parse(value)
            T.truthy(ir and ir.provenance and ir.provenance.pattern,
                "gift phrase matches a registered pattern: " .. value)
            return ir
        end

        local explicit = parse("I have an apple for you")
        T.equal(explicit.intent, "OFFER", "explicit gift is an offer")
        T.equal(explicit.action, "GIFT", "explicit gift has a compositional action")
        T.equal(explicit.extensions.giftOffer.channel, "semantic",
            "explicit gift carries the semantic offer marker")
        local explicitOffer = Offer.Classify(explicit)
        T.equal(explicitOffer.mode, "explicit",
            "a named item does not open the vague-gift selector")
        T.equal(explicitOffer.query, "apple", "named gift keeps its item query")
        local addressed = parse("I have a gift for you Babe")
        T.equal(Offer.Classify(addressed).mode, "selection",
            "a trailing vocative does not break a gift phrase")

        local vague = parse("I have a gift for you")
        local vagueOffer = Offer.Classify(vague)
        T.equal(vagueOffer.mode, "selection",
            "a generic gift opens item selection")
        local vagueDecision = Policy.Decide(vague, nil, { llmAvailable = false }, {})
        T.equal(vagueDecision.route, "deterministic",
            "vague gift stays local without an LLM")
        T.equal(vagueDecision.branch, "GIFT_SELECTION_REQUIRED",
            "vague gift selects the UI handoff branch")

        local here = parse("Here's an apple for you")
        T.equal(Offer.Classify(here).query, "apple",
            "here-is gift phrasing keeps its item query")
        local waterGift = parse("Here's some water for you")
        local waterOffer = Offer.Classify(waterGift)
        T.equal(waterOffer.mode, "explicit",
            "a named water gift uses the direct gift route")
        T.equal(waterOffer.query, "water",
            "the water gift keeps the item query for inventory matching")
        local waterDecision = Policy.Decide(
            waterGift, nil, { llmAvailable = false }, {})
        T.equal(waterDecision.branch, "GIFT_OFFER_DISPATCHED",
            "a water offer reaches the existing gift dispatch branch")
        T.equal(waterDecision.giftOffer.query, "water",
            "the deterministic decision preserves the water query")
        local reference = parse("This is for you")
        T.equal(Offer.Classify(reference).mode, "selection",
            "reference gift remains unresolved until item context exists")

        local groupOffer = parse("Who wants an apple")
        T.falsy(Offer.Classify(groupOffer),
            "group demand offer is not mistaken for a direct gift")
        local groupDecision = Policy.Decide(
            groupOffer, nil, { llmAvailable = false }, {})
        T.equal(groupDecision.branch, "OFFER_RECEIVED",
            "group demand offer keeps its existing response branch")

        local agreement = parse("sounds good")
        T.equal(agreement.intent, "AGREE",
            "agreement phrases resolve through the social concept registry")
        local disagreement = parse("I don't agree")
        T.equal(disagreement.intent, "DISAGREE",
            "disagreement phrases resolve through the social concept registry")
        local politeRefusal = parse("no thanks")
        T.equal(politeRefusal.intent, "REFUSE",
            "polite refusals resolve through the existing refusal intent")
        local positiveReply = parse("yes please")
        T.equal(positiveReply.intent, "ACCEPT",
            "polite confirmations resolve through the existing accept intent")

        local unboundYes = Policy.Decide(
            parse("yes"), nil, { llmAvailable = false }, {})
        T.equal(unboundYes.branch, "SOCIAL_ACKNOWLEDGED",
            "agreement without a live offer remains a generic social response")
        T.equal(unboundYes.giftConsent, nil,
            "agreement without a live offer cannot authorize a gift")

        local function list(values)
            return {
                size = function(self) return #values end,
                get = function(self, index) return values[index + 1] end,
            }
        end

        local function item(id, fullType, displayName)
            return {
                getID = function(self) return id end,
                getFullType = function(self) return fullType end,
                getDisplayName = function(self) return displayName end,
                getName = function() return nil end,
                isFavorite = function() return false end,
                isEquipped = function() return false end,
            }
        end

        local appleA = item("apple-a", "Base.Apple", "Apple")
        local appleB = item("apple-b", "Base.Apple", "Apple")
        local fish = item("fish-a", "Base.FishFillet", "Fish Fillet")
        local waterBottle = item(
            "water-a", "Base.WaterBottleFull", "Water Bottle"
        )
        local inventory = {
            getItems = function()
                return list({ appleA, appleB, fish, waterBottle })
            end,
        }
        local player = { getInventory = function() return inventory end }

        PNC.Gifts = {
            IsValidItemType = function() return true end,
            Foundation = {
                MarketSenseAdapter = {
                    BuildFacts = function(fullType)
                        if fullType == "Base.WaterBottleFull" then
                            return {
                                primary = "drink", category = "drink",
                                subcategory = "water", leaf = "water bottle",
                                preferenceCandidates = {
                                    {
                                        type = "subcategory",
                                        value = "water",
                                        priority = 5,
                                    },
                                },
                                marketSenseTags = { "water", "drink" },
                            }
                        end
                        if fullType == "Base.FishFillet" then
                            return {
                                primary = "food", category = "food",
                                subcategory = "seafood", leaf = "fish fillet",
                                preferenceCandidates = {
                                    { type = "subcategory", value = "seafood", priority = 4 },
                                },
                                marketSenseTags = { "seafood" },
                            }
                        end
                        return {
                            primary = "food", category = "food",
                            subcategory = "fruit", leaf = "apple",
                            preferenceCandidates = {
                                { type = "leaf", value = "apple", priority = 5 },
                            },
                            marketSenseTags = { "fruit" },
                        }
                    end,
                },
            },
        }
        PNC.ConvoEngine.GiftSelection = nil
        local Selection = T.load(
            "ProjectHoomans", "client",
            "PNC/ConvoEngine/PNC_SemanticGiftSelection.lua"
        )
        local seafood = Selection.Find(player, { query = "seafood" })
        T.truthy(seafood, "MarketSense subcategory matches a seafood query")
        T.equal(seafood.fullType, "Base.FishFillet",
            "semantic gift matching chooses the MarketSense item category")
        local waterSelection = Selection.Find(player, waterDecision.giftOffer)
        T.truthy(waterSelection,
            "MarketSense item semantics resolve the water offer from inventory")
        T.equal(waterSelection.fullType, "Base.WaterBottleFull",
            "water gift selection preserves the concrete item type")
        local apples = Selection.Find(player, { query = "2 apple" })
        T.truthy(apples, "quantity-prefixed gift matches local inventory")
        T.equal(apples.quantity, 2, "quantity-prefixed gift selects both apples")
        T.equal(#apples.itemIDs, 2, "quantity selection returns authoritative item IDs")

        local sentTransfer
        local openedSelector
        PNC.Client = {
            SendInventoryTransfer = function(args)
                sentTransfer = args
                return true
            end,
        }
        PNC.InventoryWindow = {
            Open = function(npcID, options)
                openedSelector = { npcID = npcID, options = options }
                return true
            end,
        }
        getSpecificPlayer = function() return player end
        local Input = T.load(
            "ProjectHoomans", "client",
            "PNC/ConvoEngine/Dialogue/Input_Actions.lua"
        )
        T.load(
            "ProjectHoomans", "client",
            "PNC/ConvoEngine/Dialogue/Input_GiftPresentation.lua"
        )
        T.load(
            "ProjectHoomans", "client",
            "PNC/ConvoEngine/Dialogue/Input_Gifts.lua"
        )
        local actionView = {
            spec = {
                npcID = "npc-alice",
                context = {
                    conversationLifecycleState = { token = "lease-one" },
                    conversationBlockContext = {},
                },
            },
            session = {},
        }
        local actionResult = Input.Internal.DispatchAction(actionView, {
            sequence = 11,
            ir = { normalizedText = "i have an apple for you", confidence = 0.95 },
            decision = {
                branch = "GIFT_OFFER_DISPATCHED",
                route = "deterministic",
                giftOffer = { mode = "explicit", query = "apple" },
            },
        }, "I have an apple for you")
        T.equal(actionResult.status, "gift_transfer_pending",
            "explicit semantic gift submits a pending authoritative transfer")
        T.equal(sentTransfer.gift, true, "direct gift uses the gift transfer boundary")
        T.equal(sentTransfer.itemIDs[1], "apple-a",
            "direct gift sends the locally matched item ID")
        T.equal(sentTransfer.conversationToken, "lease-one",
            "direct gift preserves the conversation lease token")
        local busyResult = Input.Internal.DispatchAction(actionView, {
            sequence = 11,
            ir = { normalizedText = "i have an apple for you", confidence = 0.95 },
            decision = {
                branch = "GIFT_OFFER_DISPATCHED",
                route = "deterministic",
                giftOffer = { mode = "explicit", query = "apple" },
            },
        }, "I have an apple for you")
        T.equal(busyResult.status, "gift_request_busy",
            "a pending gift blocks a second request for the same conversation")
        T.equal(PNC.ConvoEngine.GiftLifecycle.Active(
            actionView.session, "npc-alice").requestID, sentTransfer.requestId,
            "a rejected gift leaves the active request intact")
        PNC.ConvoEngine.GiftLifecycle.Clear(actionView.session,
            sentTransfer.requestId)

        local waterTransferResult = Input.Internal.DispatchAction(actionView, {
            sequence = 15,
            ir = waterGift,
            decision = waterDecision,
        }, waterGift.normalizedText)
        T.equal(waterTransferResult.status, "gift_transfer_pending",
            "an offered water item uses the existing authoritative transfer path")
        T.equal(sentTransfer.itemIDs[1], "water-a",
            "the water offer transfers the item selected by MarketSense semantics")
        T.equal(sentTransfer.gift, true,
            "the water transfer retains the existing gift flag")
        PNC.ConvoEngine.GiftLifecycle.Clear(actionView.session,
            sentTransfer.requestId)

        local sendInventoryTransfer = PNC.Client.SendInventoryTransfer
        PNC.Client.SendInventoryTransfer = function() return false end
        local failedTransferResult = Input.Internal.DispatchAction(actionView, {
            sequence = 13,
            ir = { normalizedText = "i have an apple for you", confidence = 0.95 },
            decision = {
                branch = "GIFT_OFFER_DISPATCHED",
                route = "deterministic",
                giftOffer = { mode = "explicit", query = "apple" },
            },
        }, "I have an apple for you")
        T.equal(failedTransferResult.status, "gift_transfer_unavailable",
            "a rejected transport returns the existing transfer failure")
        T.equal(PNC.ConvoEngine.GiftLifecycle.Active(
            actionView.session, "npc-alice"), nil,
            "a failed transfer clears its pending gift request")
        PNC.Client.SendInventoryTransfer = sendInventoryTransfer

        local selectorResult = Input.Internal.DispatchAction(actionView, {
            sequence = 12,
            ir = { normalizedText = "i have a gift for you", confidence = 0.95 },
            decision = {
                branch = "GIFT_SELECTION_REQUIRED",
                route = "deterministic",
                giftOffer = { mode = "selection", query = "gift" },
            },
        }, "I have a gift for you")
        T.equal(selectorResult.status, "gift_selector_open",
            "vague semantic gift opens the existing inventory selector")
        T.equal(openedSelector.npcID, "npc-alice",
            "gift selector targets the conversation NPC")
        T.equal(openedSelector.options.mode, "gift",
            "gift selector uses the existing gift UI mode")
        T.truthy(actionView.spec.context.giftConversationActive,
            "opening the selector marks the semantic gift conversation active")
        T.truthy(actionView.spec.context.conversationBlockContext.giftConversationActive,
            "opening the selector marks the conversation block context active")

        local groupSession = { conversationID = "conversation-group" }
        local consentGroup = {
            id = "group:conversation-group",
            PrimarySession = function() return groupSession end,
            ViewFor = function(self, npcID)
                if npcID == "npc-alice" then return actionView end
                return nil
            end,
        }
        local groupPrimaryView = {
            spec = { npcID = "npc-primary", context = {} },
            session = groupSession,
            groupConversation = consentGroup,
        }
        local offerContext = {
            llmAvailable = false,
            pendingGiftConsent = {
                groupID = consentGroup.id,
                query = "apple",
                candidates = { { npcID = "npc-alice", name = "Alice" } },
            },
        }
        local consentIR = parse("yes")
        local consentDecision = Policy.Decide(consentIR, nil, offerContext, {})
        T.equal(consentDecision.branch, "GIFT_CONSENT_GRANTED",
            "a clear confirmation binds to the active one-recipient offer")
        T.equal(consentDecision.giftConsent.recipientID, "npc-alice",
            "the consent decision preserves the interested NPC identity")
        local declinedConsent = Policy.Decide(parse("no thanks"), nil,
            { llmAvailable = false, pendingGiftConsent = offerContext.pendingGiftConsent }, {})
        T.equal(declinedConsent.branch, "GIFT_CONSENT_DECLINED",
            "a clear refusal closes the active offer without dispatching a gift")
        T.equal(declinedConsent.giftConsent.recipientID, "npc-alice",
            "the refusal stays associated with the NPC who asked")
        local consentTransfer = Input.Internal.DispatchAction(groupPrimaryView, {
            sequence = 20,
            ir = consentIR,
            decision = consentDecision,
        }, "yes")
        T.equal(consentTransfer.status, "gift_transfer_pending",
            "confirmed group offer uses the existing gift transfer path")
        T.equal(sentTransfer.id, "npc-alice",
            "the confirmed item is routed to the interested secondary NPC")
        T.equal(sentTransfer.requestId, "semantic-gift:npc-alice:20",
            "consent transfer keeps the existing idempotent request identity")
        T.equal(sentTransfer.conversationToken, "lease-one",
            "consent transfer preserves the selected NPC's conversation lease")
        PNC.ConvoEngine.GiftLifecycle.Clear(actionView.session,
            sentTransfer.requestId)

        local closedGroupDecision = Policy.Decide(parse("yes"), nil, offerContext, {})
        consentGroup.closed = true
        local closedGroupDispatch = Input.Internal.DispatchAction(groupPrimaryView, {
            sequence = 22,
            ir = parse("yes"),
            decision = closedGroupDecision,
        }, "yes")
        T.equal(closedGroupDispatch.status, "gift_consent_expired",
            "a closed group cannot authorize a stale pending gift")
        consentGroup.closed = false

        local groupOfferSession = {}
        local lifecycle = PNC.ConvoEngine.GiftLifecycle
        lifecycle.StageOfferConsent(groupOfferSession, {
            query = "apple", groupID = consentGroup.id, groupTurnID = "turn:1",
        }, { npcID = "npc-alice", name = "Alice" }, 1000)
        lifecycle.StageOfferConsent(groupOfferSession, {
            query = "apple", groupID = consentGroup.id, groupTurnID = "turn:1",
        }, { npcID = "npc-bob", name = "Bob" }, 1100)
        local ambiguousContext = lifecycle.PendingOfferConsent(
            groupOfferSession, 1200, nil, consentGroup.id)
        T.equal(#ambiguousContext.candidates, 2,
            "same-turn group interest is bounded and accumulated by recipient")
        local ambiguousDecision = Policy.Decide(parse("yes"), nil, {
            llmAvailable = false,
            pendingGiftConsent = ambiguousContext,
        }, {})
        T.equal(ambiguousDecision.branch, "GIFT_CONSENT_AMBIGUOUS",
            "a generic yes cannot choose between multiple interested NPCs")
        local previousRequestID = sentTransfer.requestId
        local ambiguousDispatch = Input.Internal.DispatchAction(groupPrimaryView, {
            sequence = 21,
            ir = parse("yes"),
            decision = ambiguousDecision,
        }, "yes")
        T.equal(ambiguousDispatch, nil,
            "ambiguous consent does not dispatch a transfer")
        T.equal(sentTransfer.requestId, previousRequestID,
            "ambiguous consent leaves the prior transfer untouched")
        lifecycle.ClearOfferConsent(groupOfferSession)

        local inventoryWindow = PNC.InventoryWindow
        PNC.InventoryWindow = nil
        local unavailableSelectorResult = Input.Internal.DispatchAction(actionView, {
            sequence = 14,
            ir = { normalizedText = "i have a gift for you", confidence = 0.95 },
            decision = {
                branch = "GIFT_SELECTION_REQUIRED",
                route = "deterministic",
                giftOffer = { mode = "selection", query = "gift" },
            },
        }, "I have a gift for you")
        T.equal(unavailableSelectorResult.status, "gift_selector_unavailable",
            "missing inventory UI returns the established selector failure")
        T.equal(unavailableSelectorResult.response.key,
            "gift.selection_required",
            "missing inventory UI preserves the selection response contract")
        PNC.InventoryWindow = inventoryWindow

        PNC = originalPNC
        PsychopatzCore = originalPsychopatzCore
    end)

    T.test("semantic_gift_result_routing", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local originalPNC = PNC
        local originalRequire = require
        local primaryMessages = {}
        local targetMessages = {}
        local transferRecorded = false

        local primarySession = {
            currentNodeID = "block:gift",
            queue = {},
            append = function(_, speaker, value, metadata)
                primaryMessages[#primaryMessages + 1] = {
                    speaker = speaker, value = value, metadata = metadata,
                }
            end,
        }
        local targetSession = {
            append = function(_, speaker, value, metadata)
                targetMessages[#targetMessages + 1] = {
                    speaker = speaker, value = value, metadata = metadata,
                }
            end,
        }
        local group = {
            closed = false,
            PrimarySession = function() return primarySession end,
        }
        local targetView = {
            spec = { npcID = "npc-alice", context = {} },
            session = targetSession,
            groupConversation = group,
        }

        PNC = {
            Conversation = {
                Composer = {
                    Internal = {
                        NEEDS_FALLBACK_SOURCE = {},
                        GIFT_OFFER_KEYS = { "gift.offer" },
                        ActiveView = function(npcID)
                            return npcID == "npc-alice" and targetView or nil
                        end,
                        AppendDiary = function() return true end,
                        DialoguePayload = function(_, key, _, args)
                            return { key = key, args = args, fallback = key }
                        end,
                        FormatGiftOffer = function()
                            return {
                                itemName = "Apple",
                                itemSummary = "1 Apple",
                                count = 1,
                            }
                        end,
                        GiftOfferKey = function() return "gift.offer" end,
                        ReceiveRelationshipAfter = function() return true end,
                        ResolvedDialogue = function(value)
                            return type(value) == "table" and value.fallback
                                or tostring(value or "")
                        end,
                    },
                },
                Registry = { GetBlock = function() return nil end },
                TextCatalog = { EnsureSource = function() return true end },
            },
            ConvoEngine = {
                GiftLifecycle = {
                    IsHandled = function() return false end,
                    Get = function() return nil end,
                    MarkHandled = function() return true end,
                },
                GiftContext = {
                    RecordTransfer = function()
                        transferRecorded = true
                        return true
                    end,
                },
            },
        }

        -- Isolate this composer spoke from UI and conversation-definition loading.
        require = function(name)
            if name
                == "PNC/Conversation/Blocks/ConversationComposer/PNC_ConversationComposer_Gifts_Receive"
            then
                return T.load(
                    "ProjectHoomans",
                    "client",
                    "PNC/Conversation/Blocks/ConversationComposer/PNC_ConversationComposer_Gifts_Receive.lua"
                )
            end
            if name
                == "PNC/Conversation/Blocks/ConversationComposer/PNC_ConversationComposer_Gifts_Receive_Context"
            then
                return T.load(
                    "ProjectHoomans",
                    "client",
                    "PNC/Conversation/Blocks/ConversationComposer/PNC_ConversationComposer_Gifts_Receive_Context.lua"
                )
            end
            if name
                == "PNC/Conversation/Blocks/ConversationComposer/PNC_ConversationComposer_Gifts_Receive_Presentation"
            then
                return T.load(
                    "ProjectHoomans",
                    "client",
                    "PNC/Conversation/Blocks/ConversationComposer/PNC_ConversationComposer_Gifts_Receive_Presentation.lua"
                )
            end
            return true
        end
        local Composer = T.load(
            "ProjectHoomans",
            "client",
            "PNC/Conversation/Blocks/ConversationComposer/PNC_ConversationComposer_Gifts.lua"
        )
        require = originalRequire

        T.truthy(Composer.ReceiveGiftResult({
            success = true,
            npcId = "npc-alice",
            itemTypes = { "Base.Apple" },
            itemIDs = { "npc-item-apple" },
            requestId = "group-gift-result",
        }), "group gift result is accepted")
        T.truthy(transferRecorded,
            "the target NPC keeps its transfer context and lifecycle")
        T.equal(#targetMessages, 0,
            "the secondary NPC's private session does not split the group dialogue")
        T.equal(#primaryMessages, 2,
            "the authoritative gift offer and reaction enter the shared session")
        T.equal(primaryMessages[1].speaker, "player",
            "the shared gift history preserves the player's offer")
        T.equal(primaryMessages[2].speaker, "npc",
            "the shared gift history preserves the recipient's reaction")

        PNC = originalPNC
    end)

    T.test("semantic_give_item", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local now = 100
        local record = {
            id = "npc:alice",
            alive = true,
            x = 0,
            y = 0,
            z = 0,
            inventory = {
                revision = 4,
                items = {
                    ["item:apple:1"] = {
                        id = "item:apple:1",
                        type = "Base.Apple",
                        stack = 2,
                    },
                },
            },
        }
        local player = {
            x = 10,
            y = 0,
            z = 0,
            getX = function(self) return self.x end,
            getY = function(self) return self.y end,
            getZ = function(self) return self.z end,
        }
        local transferCalls = 0
        local transferred

        PsychopatzCore = {
            RuntimeRole = {
                AllowsServerCode = function() return true end,
            },
            IsAuthority = function() return true end,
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
                MarkDirty = function() end,
            },
            Inventory = {
                EnsureRecordInventory = function(owner)
                    return owner.inventory
                end,
            },
            ServerInventory = {
                SemanticTransferNPCToPlayer = function(owner, npc, args)
                    transferCalls = transferCalls + 1
                    transferred = {
                        player = owner,
                        record = npc,
                        args = args,
                    }
                    npc.inventory.items[args.itemIDs[1]] = nil
                    npc.inventory.revision = npc.inventory.revision + 1
                    return true, "transferred_to_player"
                end,
            },
            Conversation = {
                Authority = {
                    Internal = {
                        ValidateLease = function(owner, npc, token)
                            return owner == player and npc == record
                                and token == "lease:1", "conversation_authorized"
                        end,
                    },
                },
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
            ConvoEngine = {},
        }

        MarketSense = {
            GetTags = function(fullType)
                T.equal(fullType, "Base.Apple", "MarketSense receives the full type")
                return {
                    primary = "Apple",
                    category = "Food",
                    tags = { "fruit", "edible" },
                    expandedTags = { "fresh_food" },
                    themes = { "survival" },
                }
            end,
            GetItemCapabilities = function(fullType)
                T.equal(fullType, "Base.Apple",
                    "capability lookup receives the full type")
                return {
                    capabilities = { edible = true },
                }
            end,
        }

        local Semantic = T.load(
            "PsychopatzCore",
            "shared",
            "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/PNC_SemanticCatalog.lua"
        )
        local Policy = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Dialogue/Policy.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/PNC_SemanticTaskRequest.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/PNC_SemanticActionPlan.lua"
        )
        local Plans = T.load(
            "ProjectHoomans",
            "server",
            "PNC/ConvoEngine/PNC_SemanticActionPlanService.lua"
        )
        Plans.PUMP_INTERVAL_MS = 0
        Plans.RECONCILE_INTERVAL_MS = 0
        T.load(
            "ProjectHoomans",
            "server",
            "PNC/ConvoEngine/PNC_SemanticWorldTargetResolver.lua"
        )
        T.load(
            "ProjectHoomans",
            "server",
            "PNC/ConvoEngine/Inventory/PNC_SemanticItemSelector.lua"
        )
        local mapKeySelection, mapKeyReason = PNC.ConvoEngine.ItemSelector.Find({
            inventory = {
                items = {
                    ["item:map-key"] = {
                        type = "Base.Shoes_Random",
                        stack = 1,
                    },
                },
            },
        }, {
            itemID = "item:map-key",
            fullType = "Base.Shoes_Random",
            text = "shoes",
        })
        T.equal(mapKeyReason, "matched",
            "item selection accepts the compact inventory map key")
        T.equal(mapKeySelection.itemID, "item:map-key",
            "map-key identity survives selection when item.id is omitted")
        T.load(
            "ProjectHoomans",
            "server",
            "PNC/ConvoEngine/ActionPlanProviders/PNC_SemanticActionPlanPathProvider.lua"
        )
        T.load(
            "ProjectHoomans",
            "server",
            "PNC/ConvoEngine/ActionPlanProviders/PNC_SemanticActionPlanItemProvider.lua"
        )
        local Requests = T.load(
            "ProjectHoomans",
            "server",
            "PNC/ConvoEngine/PNC_SemanticTaskRequestService.lua"
        )
        local GiveItemHandler = T.load(
            "ProjectHoomans",
            "server",
            "PNC/ConvoEngine/PNC_SemanticGiveItemTaskHandler.lua"
        )

        local ir = Semantic.Parser.Parse("Can you give me an apple?")
        T.equal(ir.intent, "REQUEST", "give item parses as a request")
        T.equal(ir.action, "GIVE", "give item action is compositional")
        T.equal(ir.object.text, "apple", "literal item name is preserved")
        T.equal(ir.object.unresolved, true,
            "MarketSense-owned item vocabulary stays unresolved in core NLU")
        T.truthy(ir.confidence >= 0.85,
            "safe item lookup remains high confidence")

        local contextualGiveIR = Semantic.Parser.Parse("Give it to me")
        T.equal(contextualGiveIR.action, "GIVE",
            "give-it-to-me parses into the existing GIVE task")
        T.equal(contextualGiveIR.object.reference, "IT",
            "pronoun item requests remain context-resolved")
        T.equal(contextualGiveIR.object.unresolved, true,
            "the new transfer wording cannot choose an item without context")

        local decision = Policy.Decide(ir, nil, { llmEnabled = false }, {})
        T.equal(decision.route, "deterministic",
            "item request remains local without an LLM")
        T.equal(decision.actionIntent.action, "GIVE",
            "local policy exposes the item task")

        local request = PNC.ConvoEngine.TaskRequest.FromIR(ir, {
            requestID = "dialogue:give:1",
            rawText = ir.rawText,
            recipient = { id = record.id },
        })
        local result = Requests.Submit(request, {
            player = player,
            npcID = record.id,
            conversationToken = "lease:1",
        })
        T.equal(result.accepted, true, "give request creates an action plan")
        local plan = Plans.GetMutable(record.id)
        T.equal(plan.steps[1].action, "SELECT_ITEM",
            "selection is the first queued step")
        T.equal(plan.steps[2].action, "MOVE_TO",
            "movement is queued after selection")
        T.equal(plan.steps[3].action, "GIVE_ITEM",
            "authoritative handoff is queued last")

        now = 101
        Plans.Pump(now)
        T.equal(plan.steps[1].state, "ASSIGNED",
            "MarketSense-backed selection resolves locally")
        T.equal(plan.steps[1].assignment.itemID, "item:apple:1",
            "selection returns the authoritative compact item ID")
        now = 102
        Plans.Pump(now)
        T.equal(plan.steps[2].state, "PENDING",
            "selection completes before movement begins")
        now = 103
        Plans.Pump(now)
        now = 104
        Plans.Pump(now)
        now = 105
        Plans.Pump(now)
        T.equal(plan.steps[2].state, "TRAVEL",
            "NPC movement uses the existing path provider")
        now = 106
        Plans.Pump(now)
        now = 107
        Plans.Pump(now)
        now = 108
        Plans.Pump(now)
        T.equal(plan.steps[2].state, "ARRIVED",
            "NPC reaches the live player target")
        now = 109
        Plans.Pump(now)
        now = 110
        Plans.Pump(now)
        now = 111
        Plans.Pump(now)
        T.equal(plan.steps[3].state, "ASSIGNED",
            "final item selection is revalidated at execution")
        now = 112
        Plans.Pump(now)
        T.equal(plan.state, "COMPLETED",
            "item handoff completes after movement")
        T.equal(transferCalls, 1,
            "only the authoritative inventory adapter mutates the handoff")
        T.equal(transferred.args.itemIDs[1], "item:apple:1",
            "final transfer uses the selected item ID")
        T.equal(transferred.args.inventoryRevision, 4,
            "final transfer carries the checked inventory revision")
        T.equal(transferred.args.conversationToken, "lease:1",
            "final transfer carries the conversation authority token")

        record.inventory.items["item:apple:2"] = {
            id = "item:apple:2",
            type = "Base.Apple",
            stack = 1,
        }
        record.inventory.revision = record.inventory.revision + 1

        local fetchIR = Semantic.Parser.Parse("Fetch me an apple")
        T.equal(fetchIR.intent, "REQUEST", "fetch item parses as a request")
        T.equal(fetchIR.action, "FETCH", "fetch is a compositional item action")
        T.equal(fetchIR.object.text, "apple", "fetch preserves the requested item")
        local fetchDecision = Policy.Decide(
            fetchIR, nil, { llmEnabled = false }, {})
        T.equal(fetchDecision.route, "deterministic",
            "fetch remains local when the LLM is disabled")
        T.equal(fetchDecision.actionIntent.action, "FETCH",
            "local policy exposes the fetch task")

        local fetchRequest = PNC.ConvoEngine.TaskRequest.FromIR(fetchIR, {
            requestID = "dialogue:fetch:1",
            rawText = fetchIR.rawText,
            recipient = { id = record.id },
        })
        local fetchResult = Requests.Submit(fetchRequest, {
            player = player,
            npcID = record.id,
            conversationToken = "lease:1",
        })
        T.equal(fetchResult.accepted, true,
            "fetch request reuses the existing item handoff task")
        local fetchPlan = Plans.GetMutable(record.id)
        T.equal(string.sub(fetchPlan.planID, 1, 15), "semantic:fetch:",
            "fetch plans retain their task identity")
        T.equal(fetchPlan.metadata.taskAction, "FETCH",
            "fetch task action survives into result presentation")
        T.equal(fetchPlan.steps[1].action, "SELECT_ITEM",
            "fetch selects from the NPC's carried items")
        T.equal(fetchPlan.steps[2].action, "MOVE_TO",
            "fetch moves to the speaking player")
        T.equal(fetchPlan.steps[3].action, "GIVE_ITEM",
            "fetch uses the existing authoritative handoff step")

        for _ = 1, 20 do
            if fetchPlan.state == "COMPLETED" then break end
            now = now + 1
            Plans.Pump(now)
        end
        T.equal(fetchPlan.state, "COMPLETED",
            "fetch completes through the existing action plan")
        T.equal(transferCalls, 2,
            "fetch reaches the authoritative inventory transfer once")
        T.equal(transferred.args.itemIDs[1], "item:apple:2",
            "fetch transfers the selected carried item")
        T.equal(transferred.args.inventoryRevision, 6,
            "fetch revalidates the current inventory revision")
        T.equal(transferred.args.conversationToken, "lease:1",
            "fetch preserves conversation authority at handoff")

        local sourceIR = Semantic.Parser.Parse("Fetch an apple from the locker")
        T.equal(sourceIR.action, "FETCH",
            "fetch with a source still reaches semantic task validation")
        local sourceRequest = PNC.ConvoEngine.TaskRequest.FromIR(sourceIR, {
            requestID = "dialogue:fetch:source",
            rawText = sourceIR.rawText,
            recipient = { id = record.id },
        })
        local sourceResult = Requests.Submit(sourceRequest, {
            player = player,
            npcID = record.id,
            conversationToken = "lease:1",
        })
        T.equal(sourceResult.accepted, false,
            "fetch from an unsupported container is rejected")
        T.equal(sourceResult.reason, "fetch_source_unsupported",
            "unsupported fetch source has a stable reason")
        T.equal(Plans.GetMutable(record.id).planID, fetchPlan.planID,
            "rejected source does not replace the existing plan")
        sourceRequest.sourceEntity = nil
        sourceRequest.requestID = "dialogue:fetch:source-text-only"
        local rawSourceResult = Requests.Submit(sourceRequest, {
            player = player,
            npcID = record.id,
            conversationToken = "lease:1",
        })
        T.equal(rawSourceResult.reason, "fetch_source_unsupported",
            "explicit source text is rejected if a pattern loses its source capture")

        local destinationIR = Semantic.Parser.Parse("Fetch an apple to Sarah")
        T.equal(destinationIR.action, "FETCH",
            "fetch to a named recipient reaches semantic task validation")
        local destinationRequest = PNC.ConvoEngine.TaskRequest.FromIR(destinationIR, {
            requestID = "dialogue:fetch:destination",
            rawText = destinationIR.rawText,
            recipient = { id = record.id },
        })
        local destinationResult = Requests.Submit(destinationRequest, {
            player = player,
            npcID = record.id,
            conversationToken = "lease:1",
        })
        T.equal(destinationResult.accepted, false,
            "fetch to another named recipient is rejected")
        T.equal(destinationResult.reason, "fetch_destination_unsupported",
            "unsupported fetch destination has a stable reason")
        T.equal(Plans.GetMutable(record.id).planID, fetchPlan.planID,
            "rejected destination does not replace the existing plan")
        destinationRequest.target = nil
        destinationRequest.requestID = "dialogue:fetch:destination-text-only"
        local rawDestinationResult = Requests.Submit(destinationRequest, {
            player = player,
            npcID = record.id,
            conversationToken = "lease:1",
        })
        T.equal(rawDestinationResult.reason, "fetch_destination_unsupported",
            "explicit destination text is rejected if a pattern loses its target capture")

        local speakerDestinationIR = Semantic.Parser.Parse("Fetch an apple to me")
        local speakerDestinationRequest = PNC.ConvoEngine.TaskRequest.FromIR(
            speakerDestinationIR, {
                requestID = "dialogue:fetch:speaker-destination",
                rawText = speakerDestinationIR.rawText,
                recipient = { id = record.id },
            })
        local validSpeakerDestination = GiveItemHandler.Validate(
            speakerDestinationRequest, { npcID = record.id })
        T.equal(validSpeakerDestination, true,
            "explicit current-player destination remains supported")
    end)

    T.test("semantic_gossip", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PsychopatzCore = {}
        PNC = {}
        PNC.Identity = {
            HashText = function(value, seed)
                local hash = tonumber(seed) or 5381
                local index
                for index = 1, #tostring(value or "") do
                    hash = (hash * 33 + string.byte(value, index)) % 2147483646
                end
                return math.max(1, hash)
            end,
            MixSeed = function(seed)
                return tonumber(seed)
            end,
        }
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Relationships/PNC_EntityRef.lua"
        )
        local memory = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Conversation/Memory/PNC_ConversationMemory.lua"
        )
        T.load(
            "ProjectHoomans",
            "common_lua",
            "PNC/Conversation/Definitions/Memory/EventTypes/00_PNC_ConversationMemoryEventTypes.lua"
        )
        T.load(
            "ProjectHoomans",
            "common_lua",
            "PNC/Conversation/Definitions/Memory/GossipTemplates/00_PNC_ConversationGossipTemplates.lua"
        )

        local Semantic = T.load(
            "PsychopatzCore",
            "shared",
            "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic.lua"
        )
        T.load("PsychopatzCore", "shared", "PsychopatzCore/ConvoEngine/DialogueState.lua")
        T.load("PsychopatzCore", "shared", "PsychopatzCore/ConvoEngine/DialogueRouter.lua")
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/PNC_SemanticCatalog.lua"
        )
        local Topics = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/PNC_SemanticTopicCatalog.lua"
        )
        local Policy = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Dialogue/Policy.lua"
        )
        local EntityResolver = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/PNC_SemanticEntityResolver.lua"
        )
        local ReferenceResolver = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Dialogue/ReferenceResolver.lua"
        )

        local text = "Did you hear that Sarah got bitten?"
        local parsed = Semantic.Parser.Parse(text)
        T.equal(parsed.intent, "GOSSIP", "gossip is a first-class speech act")
        T.equal(parsed.speechAct, "GOSSIP", "gossip keeps its speech-act identity")
        T.equal(parsed.target.unresolved, true,
            "gossip names remain unresolved until the entity gateway authorizes them")
        T.equal(parsed.slots.information.event, "BITTEN",
            "gossip preserves the compositional event payload")
        Topics.Annotate(parsed, text)
        T.equal(parsed.extensions.topic.id, "gossip",
            "gossip receives its own current-topic classification")

        local entityIndex = EntityResolver.BuildIndex({
            { id = "sarah", entityType = "npc", name = "Sarah" },
        })
        local router = PsychopatzCore.ConvoEngine.DialogueRouter.New({
            stateSpec = { maxEvents = 4 },
            parser = Semantic.Parser.Parse,
            contextResolver = function(ir, state, context, options)
                local output = ReferenceResolver.Resolve(ir, state, context, options)
                Topics.Annotate(output, text)
                return output
            end,
            policy = Policy,
            context = {
                llmEnabled = false,
                semanticEntityIndex = entityIndex,
            },
        })

        local preview = router:Preview(text)
        T.equal(preview.ir.target.id, "sarah",
            "known gossip subjects resolve through the shared entity resolver")
        T.equal(preview.ir.diagnostics.unresolvedEntity, false,
            "resolved gossip is safe for deterministic handling")
        T.equal(preview.decision.route, "deterministic",
            "known gossip does not require the LLM")
        T.equal(preview.decision.branch, "GOSSIP_RECEIVED",
            "gossip selects a semantic response branch")
        T.equal(preview.decision.response.fallback,
            "I haven't heard anything about Sarah yet.",
            "local gossip response remains honest when private knowledge is absent")

        local remembered = router:Preview("what's the gossip?", {
            llmEnabled = false,
            semanticEntityIndex = entityIndex,
            npcGossip = {
                statements = {
                    "I got away when a whole horde came after me.",
                    "Sarah stood up for someone during an attack.",
                },
            },
        })
        T.equal(remembered.decision.response.fallback,
            "I got away when a whole horde came after me. Sarah stood up for someone during an attack.",
            "gossip response uses the server-provided shareable memories")

        local indexedRecords = {}
        PNC.Registry = {
            Get = function(id) return indexedRecords[tostring(id)] end,
        }
        local function candidate(eventCode, targetID, expectedCode)
            local targetRecord = {
                id = targetID,
                name = targetID,
                identitySeed = 37,
            }
            local targetKey = PNC.EntityRef.ForNPC(targetID)
            indexedRecords[targetID] = targetRecord
            local target = memory.Events.ResolveTarget(targetKey)
            local speaker = eventCode == 1104 and targetRecord or {
                id = "speaker_" .. targetID,
                identitySeed = 91,
            }
            speaker.memory = {
                v = memory.Events.VERSION,
                d = 1,
                l = {
                    eventCode,
                    target.seed,
                    1,
                    memory.Events.FLAG_SHAREABLE + memory.Events.FLAG_DURABLE,
                },
            }
            local codes = memory.Events.BuildGossipCodes(
                speaker,
                targetKey,
                targetRecord.name,
                "colonist",
                memory.Events.MAX_GOSSIP
            )
            T.equal(codes[1], expectedCode,
                "shareable event memory becomes a registered gossip candidate")
            return memory.GetGossipTemplateByCode(codes[1])
        end

        local abandonment = candidate(1102, "abandoned_subject", 2003)
        T.equal(abandonment.textKey, "negative.warning.abandoned",
            "abandonment maps to the localized warning candidate")
        local protection = candidate(1103, "protected_subject", 1003)
        T.equal(protection.textKey, "positive.protection",
            "protection maps to the localized praise candidate")
        local hordeSurvival = candidate(1104, "horde_survivor", 4002)
        T.equal(hordeSurvival.textKey, "neutral.horde_survival",
            "horde survival maps to the localized self-story candidate")
        local rescue = candidate(1101, "rescued_subject", 1002)
        T.equal(rescue.textKey, "positive.rescue.return",
            "rescue remains an active registered gossip candidate")
    end)

    T.test("semantic_group", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local originalPNC = PNC
        local originalCore = PsychopatzCore

        local dispatches = {}
        local queued = {}
        local recorded = {}
        local routerCalls = {}
        local submitCalls = 0
        local group

        PsychopatzCore = {
            ConvoEngine = {
                IR = {
                    Clone = function(value) return value end,
                },
            },
        }
        PNC = {
            Core = {
                Now = function() return 1234 end,
            },
            Conversation = {},
            ConvoEngine = {
                DialogueInput = {
                    Internal = {},
                },
            },
        }
        PNC.ConvoEngine = PNC.ConvoEngine or {}

        local Group = T.load(
            "ProjectHoomans",
            "client",
            "PNC/Conversation/PNC_ConversationGroup.lua"
        )

        local function makeSession(id)
            return {
                conversationID = "conversation-" .. id,
                characterUUID = "player-one",
                context = {},
                queueMessage = function() end,
            }
        end

        local function makeHost(id, name)
            return {
                spec = {
                    npcID = id,
                    context = {
                        npcName = name,
                        npcFullName = name,
                        playerName = "Player",
                    },
                },
                session = makeSession(id),
                closed = false,
            }
        end

        local alice = makeHost("npc-alice", "Alice Garner")
        local bob = makeHost("npc-bob", "Bob Garner")
        local charlie = makeHost("npc-charlie", "Charlie Garner")
        local hosts = { alice, bob, charlie }
        local entries = {
            { id = "npc-alice", name = "Alice Garner" },
            { id = "npc-bob", name = "Bob Garner" },
            { id = "npc-charlie", name = "Charlie Garner" },
        }

        local function hasCandidate(host, id, firstName)
            local candidates = host.spec.context.semanticEntityCandidates or {}
            for index = 1, #candidates do
                local candidate = candidates[index]
                if candidate.id == id and candidate.firstName == firstName then
                    return true
                end
            end
            return false
        end

        local function shouldHandle(view, result, value)
            local member = group:MemberForHost(view)
            return not member or group:ShouldRespond(member, result, value)
        end

        local function makeResult(value, sequence)
            local target
            local result
            if string.find(string.lower(value), "bob", 1, true) then
                target = { id = "npc-bob", entityType = "npc" }
            end
            result = {
                accepted = true,
                sequence = sequence,
                ir = {
                    rawText = value,
                    normalizedText = string.lower(value),
                    intent = "REQUEST",
                    speechAct = "REQUEST",
                    action = "HELP",
                    target = target,
                    confidence = 0.96,
                },
                decision = {
                    route = "deterministic",
                    branch = "COMMAND_ACCEPTED",
                    action = "HELP",
                    actionIntent = { action = "HELP" },
                    response = {
                        templateID = "semantic.test.group_ack",
                        fallback = "I can help.",
                    },
                },
            }
            if string.find(string.lower(value), "camp", 1, true) then
                result.ir.action = "CAMP"
                result.decision.action = "CAMP"
                result.decision.actionIntent = { action = "CAMP" }
            end
            if string.find(string.lower(value), "gift consent", 1, true) then
                result.decision.branch = "GIFT_CONSENT_GRANTED"
                result.decision.giftConsent = {
                    status = "granted",
                    recipientID = "npc-bob",
                }
            end
            return result
        end

        local internal = PNC.ConvoEngine.DialogueInput.Internal
        local dialogueInput = PNC.ConvoEngine.DialogueInput
        internal.Now = function() return 1234 end
        internal.ShallowContext = function(view) return view.spec.context end
        internal.RecordContextTurn = function(view, result, options)
            recorded[#recorded + 1] = {
                id = view.spec.npcID,
                result = result,
                options = options,
            }
            return true
        end
        internal.RouterFor = function(view)
            return {
                ProcessIR = function(_, ir, context, options)
                    routerCalls[#routerCalls + 1] = {
                        id = view.spec.npcID,
                        context = context,
                        options = options,
                    }
                    return {
                        accepted = true,
                        sequence = #routerCalls + 10,
                        ir = ir,
                        decision = {
                            route = "deterministic",
                            branch = "COMMAND_ACCEPTED",
                            action = "HELP",
                            actionIntent = { action = "HELP" },
                            response = {
                                templateID = "semantic.test.group_ack",
                                fallback = "I can help.",
                            },
                        },
                    }
                end,
            }
        end
        internal.DispatchAction = function(view, result)
            dispatches[#dispatches + 1] = {
                id = view.spec.npcID,
                requestID = view.semanticRequestID,
                result = result,
            }
            return { accepted = true, status = "accepted" }
        end
        internal.QueueDeterministicResponse = function(
            view, value, result, actionResult, options
        )
            queued[#queued + 1] = {
                id = view.spec.npcID,
                options = options,
                actionResult = actionResult,
            }
            return true
        end
        internal.SubmitSingle = function(view, value)
            submitCalls = submitCalls + 1
            local result = makeResult(value, submitCalls)
            local actionResult
            view.lastSemanticDialogueResult = result
            view.lastSemanticActionResult = nil
            if shouldHandle(view, result, value) then
                actionResult = internal.DispatchAction(view, result, value)
                view.lastSemanticActionResult = actionResult
                internal.QueueDeterministicResponse(
                    view, value, result, actionResult)
            end
            return true
        end

        PNC.ConvoEngine = nil
        group = Group.Create(alice, hosts, entries, { id = "player-one" }, {
            mode = "nearby",
            dialogueInput = dialogueInput,
        })
        T.truthy(group, "nearby group is created")
        T.equal(#group.members, 3, "all selected hosts become participants")
        T.equal(#group.participantIDs, 3, "participant ids include every host")
        T.truthy(hasCandidate(alice, "npc-bob", "Bob"),
            "group context exposes other participants by first name")
        T.truthy(hasCandidate(charlie, "npc-alice", "Alice"),
            "every member receives the shared entity candidates")

        local accepted = group:Submit("hello everyone", {})
        T.equal(accepted, true, "broadcast turn is accepted")
        T.equal(submitCalls, 1, "the canonical input is submitted once")
        T.equal(#dispatches, 3, "broadcast dispatches once per participant")
        T.equal(#queued, 3, "broadcast queues one response per participant")
        T.equal(#routerCalls, 2, "secondary participants use their own routers")
        T.equal(#recorded, 2, "secondary participants record the shared turn")
        T.equal(queued[2].options.session, alice.session,
            "secondary response uses the canonical primary session")
        T.equal(queued[3].options.session, alice.session,
            "all group responses use one queue")
        T.equal(queued[2].options.participants, group.participantIDs,
            "responses carry the group participant projection")
        T.equal(queued[2].options.speakerName, "Bob Garner",
            "queued response preserves the actual speaker")
        T.equal(dispatches[2].requestID ~= dispatches[3].requestID, true,
            "secondary action requests have unique ids")
        T.equal(group.activeTurn.responseCount, 3,
            "broadcast turn records all response speakers")

        dispatches = {}
        queued = {}
        routerCalls = {}
        recorded = {}
        local addressed = group:Submit("Bob, help me", {})
        T.equal(addressed, true, "named turn is accepted")
        T.equal(#dispatches, 1, "named turn dispatches only to the named NPC")
        T.equal(dispatches[1].id, "npc-bob", "named action reaches Bob")
        T.equal(#queued, 1, "named turn queues only the named response")
        T.equal(queued[1].id, "npc-bob", "named response is spoken by Bob")
        T.equal(group.activeTurn.responseCount, 1,
            "named turn records one responding participant")

        dispatches = {}
        queued = {}
        routerCalls = {}
        recorded = {}
        local groupCampAccepted = group:Submit("let's camp here", {})
        T.equal(groupCampAccepted, true, "group camp turn is accepted")
        T.equal(submitCalls, 3, "group camp still submits one canonical turn")
        T.equal(#dispatches, 1,
            "group camp dispatches one authoritative action")
        T.equal(#routerCalls, 0,
            "group camp does not re-interpret the action for every member")
        T.equal(#recorded, 0,
            "group camp does not record duplicate semantic turns")
        T.equal(#queued, 3,
            "group camp preserves one acknowledgement speaker per participant")
        T.equal(group.activeTurn.responseCount, 3,
            "group camp records all acknowledgement speakers")
        T.equal(queued[2].actionResult.status, "accepted",
            "group camp acknowledgements reuse the canonical action result")

        dispatches = {}
        queued = {}
        routerCalls = {}
        recorded = {}
        local consentAccepted = group:Submit("gift consent", {})
        T.equal(consentAccepted, true, "gift consent turn is accepted")
        T.equal(#dispatches, 1,
            "a confirmed gift dispatches once through the primary input")
        T.equal(#queued, 1,
            "a consent confirmation queues one response without group fanout")
        T.equal(#routerCalls, 0,
            "gift consent is not reinterpreted by secondary group members")

        PNC = originalPNC
        PsychopatzCore = originalCore
    end)

    T.test("semantic_harness_worker_modules", function()
        -- uses shared kernel T
        local coreRepository = os.getenv("PZ_TEST_CORE_REPOSITORY")
            or "../psychopatzCore"
        package.path = coreRepository .. "/Contents/mods/PsychopatzCore/" .. T.runtime("PsychopatzCore") .. "/media/lua/shared/?.lua;" .. "/Contents/mods/PsychopatzCore/common/media/lua/shared/?.lua;"
            .. coreRepository .. "/tools/semantic_harness/lua/?.lua;"
            .. package.path
        package.path = "./tools/providers/pnc/lua/?.lua;"
            .. package.path

        local Protocol = require "Protocol"
        local RuntimeState = require "worker/RuntimeState"
        local Values = require "worker/Values"
        local TransportEvidence = require "worker/TransportEvidence"

        T.equal(Protocol.VERSION, 1, "harness protocol version changed unexpectedly")
        T.equal(Protocol.MAX_MESSAGE_BYTES, 1024 * 1024,
            "harness protocol message bound changed unexpectedly")

        local encoded = Protocol.encode({
            greeting = "Mara",
            nested = { true, 4 },
            explicitNull = Protocol.NULL,
        })
        local decoded = Protocol.decode(encoded)
        T.equal(decoded.greeting, "Mara", "protocol JSON round trip lost a string")
        T.equal(decoded.nested[1], true, "protocol JSON round trip lost a boolean")
        T.equal(decoded.nested[2], 4, "protocol JSON round trip lost a number")
        T.truthy(string.find(encoded, '"explicitNull":null', 1, true),
            "protocol JSON round trip lost the Core null marker")

        local runtime = RuntimeState.new()
        runtime.queued = { "old" }
        runtime.transcript = { "old" }
        runtime.trace = { "old" }
        runtime.transport = { "old" }
        runtime.translationLookups = { "old" }
        runtime.llmCalls = 3
        runtime.now = 1004
        runtime.turn = 4
        RuntimeState.resetContainers(runtime)

        T.equal(#runtime.queued, 0, "runtime reset did not clear queued messages")
        T.equal(#runtime.transcript, 0, "runtime reset did not clear transcript")
        T.equal(#runtime.trace, 0, "runtime reset did not clear trace")
        T.equal(#runtime.transport, 0, "runtime reset did not clear transport")
        T.equal(#runtime.translationLookups, 0,
            "runtime reset did not clear translation lookups")
        T.equal(runtime.llmCalls, 0, "runtime reset did not clear LLM calls")
        T.equal(runtime.now, 1000, "runtime reset did not restore worker time")
        T.equal(runtime.turn, 0, "runtime reset did not restore turn count")

        local source = { nested = { value = 3 } }
        local bounded = Values.copy(source)
        bounded.nested.value = 4
        T.equal(source.nested.value, 3, "Core value copy aliased source state")
        T.equal(Values.number("4", 0), 4, "Core number normalization failed")

        local dispatches, facts = TransportEvidence.partition({
            { command = "SemanticInteractionLifecycle", id = 1 },
            { command = "UnknownCommand", id = 2 },
        })
        T.equal(#facts, 1, "Core transport evidence did not classify interaction fact")
        T.equal(#dispatches, 1, "Core transport evidence lost unknown dispatch")
    end)

    T.test("semantic_horde_command_ack", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PNC = {
            ConvoEngine = {
                CombatReactionProfile = {
                    Build = function(record)
                        return {
                            combatReactionStyle = record and record.style
                                or "practical",
                            combatReactionMood = "steady",
                        }
                    end,
                },
            },
        }

        local Json = require "PsychopatzCore/Serialization/PsychopatzJson"
        local combatCatalog = Json.Decode(T.read(
            "ProjectHoomans",
            "common_mod",
            "media/translation/EN/Conversation/Text/convo/ConvoEngine_combat.json"
        )) or {}
        PNC.Translation = PNC.Translation or {}
        PNC.Translation.GetKey = function(key, fallback)
            local val = combatCatalog[key]
            if type(val) == "string" and val ~= "" then return val end
            return fallback or key or ""
        end

        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Dialogue/ResponseCatalog.lua"
        )
        local Speech = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/CompanionSpeech.lua"
        )

        local eager = T.truthy(Speech.ResolveNPCCommand(
            "combat_engage",
            "valid",
            { npcID = "npc-eager", npcRecord = { style = "brave" } }
        ), "eager combat acknowledgement resolves")
        T.equal(eager.realizationID, "semantic.combat.horde.ack.engage_eager",
            "brave/aggressive engage uses eager acknowledgement")
        T.truthy(type(eager.fallback) == "string" and #eager.fallback > 0,
            "eager engage has active combat wording")

        local hesitant = T.truthy(Speech.ResolveNPCCommand(
            "combat_engage",
            "valid",
            { npcID = "npc-shaken", npcRecord = { style = "shaken" } }
        ), "hesitant combat acknowledgement resolves")
        T.equal(hesitant.realizationID,
            "semantic.combat.horde.ack.engage_hesitant",
            "shaken engage uses hesitant acknowledgement")
        T.truthy(type(hesitant.fallback) == "string" and #hesitant.fallback > 0,
            "hesitant engage uses guarded wording rather than enthusiasm")

        local avoid = T.truthy(Speech.ResolveNPCCommand(
            "combat_avoid",
            "valid",
            { npcID = "npc-supportive", npcRecord = { style = "supportive" } }
        ), "avoid acknowledgement resolves")
        T.equal(avoid.realizationID, "semantic.combat.horde.ack.avoid_relief",
            "supportive/shaken avoid can sound relieved")

        local hold = T.truthy(Speech.ResolveNPCCommand(
            "combat_hold",
            "valid",
            { npcID = "npc-brave", npcRecord = { style = "brave" } }
        ), "hold acknowledgement resolves")
        T.equal(hold.realizationID, "semantic.combat.horde.ack.hold_eager",
            "brave hold sounds ready rather than frightened")

        local rejected = T.truthy(Speech.ResolveNPCCommand(
            "combat_engage",
            "invalid",
            { npcID = "npc-eager", npcRecord = { style = "brave" } }
        ), "rejected tactical command still resolves a safe reply")
        T.equal(rejected.realizationID, "semantic.command.reply.generic_rejected",
            "rejected/stale tactical command never uses a success boast")

        local ordinary = T.truthy(Speech.ResolveNPCCommand(
            "follow",
            "valid",
            { npcID = "npc-ordinary" }
        ), "ordinary companion acknowledgement still resolves")
        T.equal(ordinary.realizationID, "semantic.command.reply.follow",
            "ordinary command reply path remains unchanged")
    end)

    T.test("semantic_horde_episode_characterization", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "server" },
            { "ProjectHoomans", "shared" },
        })

        PNC = {
            SocialEventHooks = {},
            SocialEventHooksInternal = {
                WorldAgeHours = function() return 1 end,
            },
            Core = {
                Now = function() return 0 end,
                ForEachPlayer = function() end,
                DistanceSq = function(x1, y1, x2, y2)
                    local dx, dy = x2 - x1, y2 - y1
                    return dx * dx + dy * dy
                end,
            },
            Const = {
                ZOMBIE_TARGET_RADIUS = 12,
            },
            ConvoEngine = {
                SocialReactions = {
                    Resolve = function() return nil end,
                },
                SocialContext = {
                    ResolveNPCType = function() return "companion" end,
                },
            },
        }
        PNC.Network = {}
        PNC.Registry = {}
        PNC.Perception = {}

        T.load(
            "ProjectHoomans",
            "server",
            "PNC/Social/SocialEventHooks/PNC_SocialEventHooks_CombatAdapter_Awareness.lua"
        )

        local Hooks = PNC.SocialEventHooks
        local record = {
            id = "npc-b1-horde",
            alive = true,
            x = 10,
            y = 20,
            z = 0,
            runtime = {},
        }

        local first, firstID, firstPhase = Hooks.ObserveZombieHorde(
            record, 4, 4, 1000, "zombie_observation"
        )
        T.truthy(first, "first above-threshold observation starts an episode")
        T.equal(firstPhase, "started", "first transition is explicitly started")
        T.contains(firstID, "social:zombie_horde_encounter:",
            "episode uses the production horde event type")
        T.truthy(record.runtime.zombieHordeAwareness.active,
            "episode state is active after start")

        local stable, stableReason = Hooks.ObserveZombieHorde(
            record, 4, 4, 9000, "zombie_observation"
        )
        T.falsy(stable,
            "same stable horde stays silent even long after presentation cooldowns")
        T.equal(stableReason, "horde_episode_stable",
            "stable episode is explicitly classified")

        local escalated, escalatedID, escalatedPhase = Hooks.ObserveZombieHorde(
            record, 8, 4, 10000, "zombie_observation"
        )
        T.truthy(escalated, "material pressure-band increase emits a transition")
        T.equal(escalatedPhase, "escalated", "increase is explicitly escalated")
        T.truthy(escalatedID ~= firstID,
            "escalation has its own event identity")
        T.equal(record.runtime.zombieHordeAwareness.episodeID, firstID,
            "escalation remains inside the same encounter episode")

        local deescalated, _, deescalatedPhase = Hooks.ObserveZombieHorde(
            record, 5, 4, 11000, "zombie_observation"
        )
        T.truthy(deescalated, "material pressure-band decrease can emit a transition")
        T.equal(deescalatedPhase, "deescalated",
            "decrease is explicitly deescalated")

        local cleared, clearReason = Hooks.ObserveZombieHorde(
            record, 0, 4, 12000, "zombie_observation"
        )
        T.falsy(cleared, "clear transition does not create another speech event")
        T.equal(clearReason, "horde_episode_cleared",
            "below-threshold observation explicitly closes the episode")
        T.falsy(record.runtime.zombieHordeAwareness.active,
            "episode state becomes inactive on clear")
        T.equal(record.runtime.zombieHordeAwareness.episodeID, nil,
            "active episode identity is released on clear")

        local later, laterID, laterPhase = Hooks.ObserveZombieHorde(
            record, 4, 4, 20000, "zombie_observation"
        )
        T.truthy(later, "a later horde after a real clear starts a new episode")
        T.equal(laterPhase, "started", "later horde is a new start")
        T.truthy(laterID ~= firstID, "new episode receives a new event identity")

        local observationSource = T.read(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Perception/PNC_ZombieObservation.lua"
        )
        local followSource = T.read(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Behaviors/BehaviorCompanion/PNC_BehaviorCompanion_FollowHazards.lua"
        )
        local combatSource = T.read(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Combat/CombatTactics/PNC_CombatTactics_ThreatAssessment.lua"
        )
        T.contains(observationSource, "hooks.ObserveZombieHorde(",
            "canonical zombie observation owns semantic horde transitions")
        T.falsy(string.find(followSource, "ObserveZombieHorde", 1, true),
            "follow behavior no longer independently emits semantic horde events")
        T.falsy(string.find(combatSource, "ObserveZombieHorde", 1, true),
            "combat threat assessment no longer independently emits semantic horde events")
        T.falsy(string.find(observationSource, "getZombieList", 1, true),
            "canonical horde transition owner adds no global zombie scan")
    end)

    T.test("semantic_horde_tactical_prompt", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PNC = { ConvoEngine = {} }
        require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic"
        local Catalog = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Dialogue/ResponseCatalog.lua"
        )
        local Reactions = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Social/Reaction.lua"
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

        local eventRef = "social:zombie_horde_encounter:npc-a:3000:1"
        local resolved = T.truthy(Reactions.Resolve({
            eventType = "zombie_horde_encounter",
            eventID = eventRef,
            npcID = "npc-a",
            act = "REACT",
            topic = "combat",
            context = {
                eventType = "zombie_horde_encounter",
                eventRef = eventRef,
                hordePhase = "started",
                combatTacticalPrompt = true,
                presentationClass = "TACTICAL_PROMPT",
                combatReactionStyle = "shaken",
                factRefs = { eventRef },
                semanticEventFacts = {
                    [eventRef] = {
                        eventRef = eventRef,
                        authoritative = true,
                        disclosure = "player",
                        summary = "a zombie horde was detected",
                        quantity = "8 zombies are close enough to matter.",
                    },
                },
            },
        }), "tactical horde prompt resolves")

        T.equal(resolved.responsePlanID, "semantic.combat.horde.prompt",
            "tactical horde uses dedicated prompt pool")
        T.equal(resolved.realizationID, "semantic.combat.horde.prompt.shaken",
            "shaken follower gets hesitant prompt wording")
        T.equal(resolved.fallback,
            "God... that's a lot. Are we really fighting all of them?",
            "hesitant high-pressure prompt uses the current authored horde wording")
        T.equal(#(resolved.offerIDs or {}), 3, "prompt exposes exactly three team choices")

        local offers = Catalog.OffersForSelection(
            resolved.responsePlanID,
            resolved.realizationID
        )
        T.equal(#offers, 3, "catalog resolves three tactical offers")
        local byID = {}
        for _, offer in ipairs(offers) do byID[offer.id] = offer end
        T.equal(byID["semantic.combat.horde.choice.engage"].frame.action,
            "COMBAT_ENGAGE", "engage choice carries typed gameplay action")
        T.equal(byID["semantic.combat.horde.choice.avoid"].frame.action,
            "COMBAT_AVOID", "avoid choice carries typed gameplay action")
        T.equal(byID["semantic.combat.horde.choice.hold"].frame.action,
            "COMBAT_HOLD", "hold choice carries typed gameplay action")
        T.equal(byID["semantic.combat.horde.choice.engage"].frame.target,
            "SELF", "tactical choice targets the speaking companion")

        local offerIDs = {}
        for index = 1, #offers do offerIDs[index] = offers[index].id end
        local store = Lifecycle.New({ worldHour = 100 })
        local recorded = Lifecycle.RecordNPCSpeech(store, {
            npcID = "npc-a",
            targetID = "player-one",
            playerUUID = "player-one",
            act = "QUESTION",
            topic = "combat",
            eventType = "zombie_horde_encounter",
            eventRef = eventRef,
            beatID = "beat:horde:tactical",
            responsePlanID = resolved.responsePlanID,
            realizationID = resolved.realizationID,
            factRefs = { eventRef },
            offerIDs = offerIDs,
            meaningful = false,
            transient = true,
            worldHour = 100,
        })
        T.truthy(recorded and recorded.thread and recorded.thread.activeBeat,
            "tactical prompt is available through transient lifecycle")
        local window = Lifecycle.ResponseWindow(store, "player-one", "npc-a")
        local projection = Suggestions.Build({
            sequence = 1,
            accepted = true,
            ir = {},
            decision = {
                response = {
                    topic = "combat",
                    plan = resolved.responsePlan,
                },
            },
        }, {
            npcID = "npc-a",
            interactionLifecycle = window,
            actorAuthority = { owned = true, companion = true },
            npcState = { activeBehavior = "FollowOwner" },
        }, {})
        local engageCandidate
        for _, candidate in ipairs(projection.candidates or {}) do
            if candidate.id == "semantic.combat.horde.choice.engage" then
                engageCandidate = candidate
                break
            end
        end
        T.truthy(engageCandidate,
            "tactical engage offer projects through normal Suggestions")
        T.equal(engageCandidate.frame.origin.eventRef, eventRef,
            "tactical offer keeps active encounter event identity")

        local engageIR = Suggestions.FrameToIR(engageCandidate.frame, {
            spec = { npcID = "npc-a" },
            session = { semanticInteractionLifecycle = window },
        })
        T.equal(engageIR.action, "COMBAT_ENGAGE",
            "clicked tactical choice remains a typed semantic action")
        T.equal(engageIR.target.id, "npc-a",
            "SELF tactical choice binds to the speaking follower")
        T.equal(engageIR.modifiers.encounterEpisodeID, eventRef,
            "clicked tactical choice carries the active encounter episode guard")
        T.equal(engageIR.provenance.parser, "semantic_click_frame",
            "tactical choice never reparses displayed text")

        local eager = T.truthy(Reactions.Resolve({
            eventType = "zombie_horde_encounter",
            eventID = eventRef .. ":eager",
            npcID = "npc-a",
            context = {
                combatTacticalPrompt = true,
                combatReactionStyle = "brave",
            },
        }), "brave tactical prompt resolves")
        T.equal(eager.realizationID, "semantic.combat.horde.prompt.eager",
            "brave/aggressive follower receives eager prompt family")
    end)

    T.test("semantic_hostile_human_kill_bridge", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "shared" } })

        local factionCalls, socialCalls, semanticCalls, removals = 0, 0, 0, 0
        local semanticSpec
        local attacker = {
            id = "attacker", alive = true, x = 5, y = 5, z = 0, runtime = {},
        }
        local target = {
            id = "target", alive = true, x = 6, y = 5, z = 0,
            runtime = {}, health = { state = "normal", current = 5, max = 100 },
        }
        local targetBody = { isDead = function() return target.alive == false end }
        local weapon = {
            getFullType = function() return "Base.Pistol" end,
            getDisplayName = function() return "M9 Pistol" end,
        }

        PNC = {
            CombatResolution = {},
            Core = { Now = function() return 1000 end },
            Const = {},
            Registry = {
                Get = function(id)
                    if tostring(id) == "attacker" then return attacker end
                    if tostring(id) == "target" then return target end
                end,
            },
            Relationships = {
                AreNPCsEnemies = function(a, b)
                    return a == attacker and b == target
                end,
            },
            NPCWounds = {
                ApplyCombatDamage = function(record)
                    if record.alive == false then
                        return false, { outcome = "dead", reason = "already_dead" }
                    end
                    record.alive = false
                    record.health.state = "dead"
                    record.health.current = 0
                    return true, { outcome = "killed", healthState = "dead" }
                end,
            },
            SocialEventHooksInternal = {
                RecordNPCDamagedByNPC = function()
                    socialCalls = socialCalls + 1
                end,
            },
            Factions = {
                OnNPCAggression = function(_, _, _, spec)
                    factionCalls = factionCalls + 1
                    T.truthy(spec.killed, "existing faction aggression sees death")
                end,
            },
            SemanticCombatReactionService = {
                OnNPCHumanKill = function(a, victim, body, spec)
                    semanticCalls = semanticCalls + 1
                    semanticSpec = {
                        attacker = a, victim = victim, body = body, spec = spec,
                    }
                end,
            },
            Network = {
                BroadcastRemoval = function(id, reason)
                    removals = removals + 1
                    T.equal(id, "target", "existing removal owner gets target")
                    T.equal(reason, "death", "existing removal reason remains death")
                end,
            },
        }

        local Resolution = T.load(
            "ProjectHoomans", "shared",
            "PNC/Core/Combat/CombatResolution/PNC_CombatResolution_NPC.lua"
        )
        local hit = {
            attackerKind = "npc",
            attackerID = "attacker",
            amount = 20,
            attackType = "ranged",
            attackKind = "ranged",
            weaponItem = weapon,
            weaponFullType = "Base.Pistol",
            partId = "Head",
            woundType = "bullet",
        }
        local ok = Resolution.ApplyNPCDamage(target, targetBody, hit)
        T.truthy(ok, "authoritative hostile NPC damage commits")
        T.equal(socialCalls, 1, "existing social damage owner runs exactly once")
        T.equal(factionCalls, 1, "existing faction aggression owner runs exactly once")
        T.equal(removals, 1, "existing removal owner runs exactly once")
        T.equal(semanticCalls, 1, "live-to-dead transition emits one semantic kill moment")
        T.equal(semanticSpec.attacker, attacker, "semantic observer receives actual attacker")
        T.equal(semanticSpec.victim, target, "semantic observer receives actual victim")
        T.equal(semanticSpec.spec.weaponItem, weapon,
            "human kill semantic observer receives actual hit weapon")
        T.equal(semanticSpec.spec.weaponFullType, "Base.Pistol",
            "human kill semantic observer receives actual weapon type")
        T.equal(semanticSpec.spec.partId, "Head",
            "human kill semantic observer receives actual body part")
        T.equal(semanticSpec.spec.woundType, "bullet",
            "human kill semantic observer receives actual wound type")
        T.equal(semanticSpec.spec.hostilityReason, "enemy",
            "human kill semantic observer receives grounded hostility reason")

        local second = Resolution.ApplyNPCDamage(target, targetBody, hit)
        T.falsy(second, "already-dead target rejects duplicate damage")
        T.equal(semanticCalls, 1, "dead target cannot emit a duplicate human-kill bark")
        T.equal(factionCalls, 1, "duplicate rejected hit cannot duplicate faction mutation")
        T.equal(socialCalls, 1, "duplicate rejected hit cannot duplicate social mutation")
        T.equal(removals, 1, "duplicate rejected hit cannot duplicate removal")
    end)

    T.test("semantic_hostile_human_kill_selection", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PNC = { ConvoEngine = {} }
        require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic"
        T.load(
            "ProjectHoomans", "shared",
            "PNC/ConvoEngine/Dialogue/ResponseCatalog.lua"
        )
        local Reactions = T.load(
            "ProjectHoomans", "shared",
            "PNC/ConvoEngine/Social/Reaction.lua"
        )

        local function resolve(style, salt)
            local eventRef = "event:human-kill:" .. style .. ":" .. salt
            return T.truthy(Reactions.Resolve({
                eventType = "hostile_npc_kill_self",
                eventID = eventRef,
                npcID = "npc-killer",
                act = "REACT",
                topic = "combat",
                context = {
                    eventType = "hostile_npc_kill_self",
                    eventRef = eventRef,
                    combatReactionRole = "killer",
                    combatReactionStyle = style,
                    combatReactionMood = style == "shaken" and "shaken" or "steady",
                    combatWeaponFamily = "long_blade",
                    combatHitZone = "head_neck",
                    factRefs = { eventRef },
                    semanticEventFacts = {
                        [eventRef] = {
                            eventRef = eventRef,
                            authoritative = true,
                            disclosure = "player",
                            summary = "the NPC killed a hostile survivor nearby",
                            happened = "the NPC killed a hostile survivor nearby",
                            health = "I'm okay.",
                            nextAction = "Check the area.",
                        },
                    },
                },
            }), "human kill semantic family resolves")
        end

        for _, style in ipairs({
            "aggressive", "supportive", "shaken", "brave",
            "reserved", "cold", "practical",
        }) do
            local result = resolve(style, "one")
            T.equal(result.responsePlanID, "semantic.combat.human_kill." .. style,
                style .. " human kill uses distinct human pool")
            T.contains(result.realizationID,
                "semantic.combat.human_kill." .. style .. ".line_",
                style .. " human kill uses human-only realization")
            T.equal(#(result.offerIDs or {}), 3,
                "human kill exposes happened/health/next only")
            local lower = string.lower(result.fallback)
            T.falsy(string.find(lower, "zombie", 1, true),
                "human kill wording never calls the victim a zombie")
            T.falsy(string.find(lower, "molar", 1, true),
                "human kill wording cannot reuse zombie molar gore")
            T.falsy(string.find(lower, "teeth", 1, true),
                "human kill wording cannot reuse zombie teeth gore")
        end

        local zombieRef = "event:zombie-kill:distinct"
        local zombie = T.truthy(Reactions.Resolve({
            eventType = "zombie_kill_self",
            eventID = zombieRef,
            npcID = "npc-killer",
            act = "REACT",
            topic = "combat",
            context = {
                eventType = "zombie_kill_self",
                eventRef = zombieRef,
                combatReactionRole = "killer",
                combatReactionStyle = "aggressive",
                combatWeaponFamily = "long_blade",
                combatHitZone = "head_neck",
                factRefs = { zombieRef },
                semanticEventFacts = {
                    [zombieRef] = {
                        eventRef = zombieRef,
                        authoritative = true,
                        disclosure = "player",
                        summary = "the NPC killed a zombie nearby",
                    },
                },
            },
        }), "zombie kill still resolves")
        T.equal(zombie.responsePlanID, "semantic.combat.kill.killer.aggressive",
            "zombie kill remains in zombie-specific semantic pool")
        T.truthy(zombie.responsePlanID
            ~= "semantic.combat.human_kill.aggressive",
            "zombie and hostile-human kill families cannot alias")
    end)

    T.test("semantic_identity_choices", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PNC = { Identity = {}, ConvoEngine = {} }
        T.load("ProjectHoomans", "shared", "PNC/Core/Identity/PNC_Identity.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Identity/PNC_IdentityAlias.lua")

        local factoryCalls = 0
        SurvivorFactory = {
            FemaleForenames = { "NativeAda", "NativeBea" },
            MaleForenames = { "NativeCal", "NativeDan" },
            Surnames = { "NativeNorth", "NativeSouth" },
            CreateSurvivor = function()
                factoryCalls = factoryCalls + 1
                error("generated aliases must not create a native survivor")
            end,
        }

        local Provider = T.load(
            "ProjectHoomans", "shared",
            "PNC/ConvoEngine/Suggestions/StaticProvider.lua"
        )
        local context = {
            characterUUID = "char_identity_choices",
            playerGender = "female",
            playerName = "Patrick Patz",
            saveSeed = "identity-save-a",
            semanticContextState = {
                pendingIdentityExchange = { kind = "PLAYER_NAME" },
            },
        }
        local choices = Provider.collect(context)
        T.equal(#choices, 2, "pending identity exposes real name and refusal choices (lie button omitted)")
        T.equal(choices[1].id, "identity.choice.real_name", "real name choice")
        T.equal(choices[2].id, "identity.choice.refuse_name", "refusal choice")
        T.equal(choices[1].frame.socialContext.identityClaim, true,
            "real name uses the identity claim route")
        T.equal(choices[1].frame.extensions.identityClaimMode, "canonical",
            "real name is server-resolved")
        T.equal(choices[2].frame.intent, "REFUSE", "refusal remains an evasion")
        T.equal(choices[2].frame.extensions.identityResponseStyle, "rude",
            "refusal carries the bounded rude presentation style")
        T.equal(factoryCalls, 0, "alias generation never calls CreateSurvivor")
    end)

    T.test("semantic_identity_exchange", function()
        -- uses shared kernel T
        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
        }

        local sent = {}
        local disclosures = 0
        local knowledgeDisclosure
        local relationship = {
            approval = 0,
            respect = 0,
            familiarity = 0,
            revision = 1,
        }
        local effects = {}

        PNC = {
            Core = {},
            Const = {},
            ConvoEngine = {},
            PlayerKnowledgeCommands = {
                Internal = {
                    SafeID = function(value)
                        value = tostring(value or "")
                        return value ~= "" and value or nil
                    end,
                    ContextFor = function()
                        return {
                            characterUUID = "char_patrick",
                            entityKey = "player:sp:char_patrick",
                        }
                    end,
                    IntroductionText = function()
                        return "I'm Mara."
                    end,
                },
            },
            Registry = {
                Get = function(id)
                    return id == "npc_mara" and {
                        id = id,
                        name = "Mara Vale",
                        identity = { displayName = "Mara Vale" },
                    } or nil
                end,
            },
            PlayerCharacters = {
                GetRegistryRecord = function()
                    return {
                        displayName = "SteamAccount",
                        forename = "Patrick",
                        surname = "Patz",
                    }
                end,
            },
            Conversation = {
                Authority = {
                    Internal = {
                        ValidateLease = function(_, _, token)
                            return token == "lease", token == "lease"
                                and "validated" or "invalid_lease", { token = token }
                        end,
                    },
                },
            },
            Relationships = {
                Get = function()
                    return relationship
                end,
                ApplyConversationEffect = function(_, _, effect, context)
                    effects[#effects + 1] = effect
                    relationship.approval = relationship.approval
                        + (tonumber(effect.approval) or 0)
                    relationship.respect = relationship.respect
                        + (tonumber(effect.respect) or 0)
                    relationship.familiarity = relationship.familiarity
                        + (tonumber(effect.familiarity) or 0)
                    relationship.revision = relationship.revision + 1
                    return true, "applied", {
                        eventID = context.eventID,
                        memoryID = context.eventID,
                        memoryType = effect.memoryType,
                    }
                end,
            },
            NPCKnowledgeAPI = {
                DiscloseForPlayer = function(_, options)
                    disclosures = disclosures + 1
                    knowledgeDisclosure = options
                    return { accepted = true, revealed = { "identity.name" } }
                end,
            },
            Network = {
                SendSemanticIdentityResult = function(_, payload)
                    sent[#sent + 1] = payload
                end,
                SendConversationRelationship = function() end,
            },
        }
        PNC.ConvoEngine = PNC.ConvoEngine or {}

        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/IdentityExchange.lua"
        )
        T.load(
            "ProjectHoomans",
            "server",
            "PNC/Knowledge/PlayerKnowledgeCommands/PNC_PlayerKnowledgeCommands_Identity.lua"
        )

        local Commands = PNC.PlayerKnowledgeCommands
        local Identity = PNC.ConvoEngine.IdentityExchange
        local IdentityPolicy = require
            "PNC/Knowledge/PlayerKnowledgeCommands/PNC_PlayerKnowledgeCommands_IdentityPolicy"

        local truthfulEffect, truthfulTrust = IdentityPolicy.EffectFor(
            Identity.EVENT_CLAIM,
            true
        )
        T.equal(truthfulEffect.memoryType, "identity_introduction",
            "truthful claim selects introduction relationship policy")
        T.equal(truthfulEffect.approval, 1,
            "truthful introduction preserves its approval effect")
        T.equal(truthfulEffect.respect, 2,
            "truthful introduction preserves its respect effect")
        T.equal(truthfulEffect.familiarity, 6,
            "truthful introduction preserves its familiarity effect")
        T.equal(truthfulTrust, nil,
            "truthful introduction does not mark the player untrustworthy")

        local falseEffect, falseTrust = IdentityPolicy.EffectFor(
            Identity.EVENT_CLAIM,
            false
        )
        T.equal(falseEffect.memoryType, "identity_deception",
            "false claim selects deception relationship policy")
        T.equal(falseEffect.approval, -4,
            "deception preserves its approval effect")
        T.equal(falseEffect.respect, -6,
            "deception preserves its respect effect")
        T.equal(falseTrust, Identity.TRUST_UNTRUSTWORTHY,
            "deception marks the player untrustworthy")

        local evasionEffect, evasionTrust = IdentityPolicy.EffectFor(
            Identity.EVENT_EVASION
        )
        T.equal(evasionEffect.memoryType, "identity_evasion",
            "evasion selects its relationship policy")
        T.equal(evasionEffect.approval, -2,
            "evasion preserves its approval effect")
        T.equal(evasionEffect.respect, -3,
            "evasion preserves its respect effect")
        T.equal(evasionTrust, Identity.TRUST_UNTRUSTWORTHY,
            "evasion marks the player untrustworthy")

        local missingTruthEffect, _, missingTruthReason = IdentityPolicy.EffectFor(
            Identity.EVENT_CLAIM
        )
        T.equal(missingTruthEffect, nil,
            "unresolved truth cannot produce a reputation effect")
        T.equal(missingTruthReason, "identity_truth_unresolved",
            "unresolved claim policy has an explicit failure reason")

        local invalidEffect, _, invalidEventReason = IdentityPolicy.EffectFor(
            "unknown_identity_event",
            false
        )
        T.equal(invalidEffect, nil,
            "unknown identity event cannot produce a reputation effect")
        T.equal(invalidEventReason, "identity_event_invalid",
            "unknown policy events have an explicit failure reason")

        local invalidLeaseEffectCount = #effects
        local invalidLease, invalidLeaseReason = Commands.HandleSemanticIdentity({}, {
            requestID = "identity:invalid-lease",
            npcID = "npc_mara",
            kind = Identity.EVENT_CLAIM,
            claimedName = "Patrick Patz",
            conversationToken = "stale-lease",
        })
        T.falsy(invalidLease, "stale semantic identity lease is rejected")
        T.equal(invalidLeaseReason, "invalid_lease",
            "stale identity lease keeps its explicit rejection reason")
        T.equal(#effects, invalidLeaseEffectCount,
            "stale identity lease cannot mutate relationship state")
        T.equal(sent[#sent].accepted, false,
            "stale identity lease returns a rejected identity result")

        local originalAuthority = PNC.Conversation.Authority
        PNC.Conversation.Authority = { Internal = {} }
        local missingAuthorityEffectCount = #effects
        local missingAuthority, missingAuthorityReason =
            Commands.HandleSemanticIdentity({}, {
                requestID = "identity:missing-authority",
                npcID = "npc_mara",
                kind = Identity.EVENT_CLAIM,
                claimedName = "Patrick Patz",
                conversationToken = "lease",
            })
        T.falsy(missingAuthority,
            "missing lease validator rejects semantic identity requests")
        T.equal(missingAuthorityReason, "conversation_authority_unavailable",
            "missing validator returns an explicit authority failure")
        T.equal(#effects, missingAuthorityEffectCount,
            "missing lease validator cannot mutate relationship state")
        PNC.Conversation.Authority = originalAuthority

        local originalApplyConversationEffect =
            PNC.Relationships.ApplyConversationEffect
        PNC.Relationships.ApplyConversationEffect = nil
        local missingServiceEffectCount = #effects
        local missingService, missingServiceReason =
            Commands.HandleSemanticIdentity({}, {
                requestID = "identity:missing-service",
                npcID = "npc_mara",
                kind = Identity.EVENT_CLAIM,
                claimedName = "Patrick Patz",
                conversationToken = "lease",
            })
        T.falsy(missingService,
            "missing relationship mutation service rejects the identity exchange")
        T.equal(missingServiceReason, "relationship_service_unavailable",
            "missing mutation service has an explicit rejection reason")
        T.equal(#effects, missingServiceEffectCount,
            "missing mutation service cannot change relationship state")
        PNC.Relationships.ApplyConversationEffect = originalApplyConversationEffect

        local truthful, truthfulPayload = Commands.HandleSemanticIdentity({}, {
            requestID = "identity:truth",
            npcID = "npc_mara",
            kind = "identity_claim",
            claimedName = "Patrick",
            conversationToken = "lease",
        })
        T.truthy(truthful, "player forename claim is accepted")
        T.truthy(truthfulPayload.truthful, "truthful claim is marked truthful")
        T.equal(truthfulPayload.responseText,
            "Okay Patrick, nice to meet you. I'm Mara.",
            "forename claim confirms the player and introduces the NPC nickname")
        T.equal(truthfulPayload.responseKey,
            "UI_PNC_Conversation_Semantic_IdentityExchangeConfirmed",
            "truthful claim carries the localized identity confirmation key")
        T.equal(truthfulPayload.responseArgs[1], "Patrick",
            "truthful claim formats the player's canonical first name")
        T.equal(truthfulPayload.responseArgs[2], "Mara",
            "truthful claim formats the NPC nickname")
        T.equal(disclosures, 1,
            "truthful claim commits the existing NPC identity disclosure fact")
        T.equal(knowledgeDisclosure.topicID, "identity_nickname",
            "truthful claim requests the NPC nickname fact from the knowledge API")
        T.equal(knowledgeDisclosure.origin, "semantic_identity_claim",
            "knowledge disclosure retains its semantic identity provenance")
        T.equal(knowledgeDisclosure.verifiedIdentityClaim, true,
            "knowledge disclosure only follows the server-verified player claim")
        T.truthy(effects[1].respect > 0,
            "truthful introduction improves the relationship")

        relationship.familiarity = 25
        local fullTruthful, fullPayload = Commands.HandleSemanticIdentity({}, {
            requestID = "identity:full-name",
            npcID = "npc_mara",
            kind = "identity_claim",
            claimedName = "Patrick",
            conversationToken = "lease",
        })
        T.truthy(fullTruthful and fullPayload.truthful,
            "relationship threshold permits the full identity exchange")
        T.equal(knowledgeDisclosure.topicID, "identity_full_name",
            "thresholded exchange requests the separate full identity topic")
        T.equal(fullPayload.responseArgs[2], "Mara Vale",
            "thresholded exchange still returns the canonical full name")

        local falseClaim, falsePayload = Commands.HandleSemanticIdentity({}, {
            requestID = "identity:false",
            npcID = "npc_mara",
            kind = "identity_claim",
            claimedName = "Patricia",
            conversationToken = "lease",
        })
        T.truthy(falseClaim, "false name claim is processed authoritatively")
        T.falsy(falsePayload.truthful, "false name claim is rejected as untruthful")
        T.equal(falsePayload.trustLabel, "untrustworthy",
            "false name claim creates the untrustworthy label")
        T.equal(falsePayload.responseKey,
            "UI_PNC_Conversation_Identity_FalseName",
            "false name claim carries a dedicated localized response key")
        T.falsy(string.find(falsePayload.responseText or "", "Mara", 1, true),
            "false name claim never discloses the NPC name")
        T.truthy(effects[3].respect < 0 and effects[3].approval < 0,
            "false name claim causes reputation loss")

        local evasion, evasionPayload = Commands.HandleSemanticIdentity({}, {
            requestID = "identity:evasion",
            npcID = "npc_mara",
            kind = "identity_evasion",
            conversationToken = "lease",
        })
        T.truthy(evasion, "identity evasion is processed authoritatively")
        T.equal(evasionPayload.trustLabel, "untrustworthy",
            "identity evasion also creates the untrustworthy label")
        T.truthy(effects[4].respect < 0 and effects[4].approval < 0,
            "identity evasion causes reputation loss")

        -- Exercise the actual client wire builder and SP/MP dispatch, not a
        -- hand-authored server payload: canonical menu choices omit claimedName.
        PNC.Network.ClientState = {}
        PNC.Const.MODULE = "ProjectHoomans"
        PNC.Const.CMD_SEMANTIC_IDENTITY_REQUEST = "SemanticIdentityRequest"
        PNC.Core.Now = function() return 100 end
        local multiplayer = false
        PNC.Core.IsClientOnly = function() return multiplayer end
        getSpecificPlayer = function() return {} end
        T.load("ProjectHoomans", "client",
            "PNC/Networking/ClientRequests/PNC_ClientRequests_Internal.lua")
        T.load("ProjectHoomans", "client",
            "PNC/Networking/ClientRequests/PNC_ClientRequests_Identity.lua")
        local Requests = T.load("ProjectHoomans", "client",
            "PNC/ConvoEngine/Dialogue/Input_Requests.lua")
        local wire
        sendClientCommand = function(_, _, _, args) wire = args end
        for _, remote in ipairs({ false, true }) do
            multiplayer = remote
            local before = disclosures
            local accepted = Requests.DispatchIdentityRequest({
                npcID = "npc_mara", kind = "identity_claim", claimMode = "canonical",
                conversationToken = "lease",
            })
            T.truthy(accepted, "canonical choice is accepted by transport")
            if remote then
                T.truthy(Commands.HandleSemanticIdentity({}, wire),
                    "MP canonical payload passes server admission")
            end
            T.equal(disclosures, before + 1,
                "canonical name choice reaches authoritative disclosure in SP and MP")
        end
        multiplayer = false
        local rejected = Requests.DispatchIdentityRequest({
            npcID = "npc_mara", kind = "identity_claim", claimMode = "canonical",
            conversationToken = "expired",
        })
        T.falsy(rejected, "SP must report server rejection to the dialogue caller")
        T.equal(PNC.Network.ClientState.pendingSemanticIdentity.npc_mara, nil,
            "SP rejection must release pending identity state")
    end)
end)

return T.finish("semantics_convo_engine.semantics_convo_engine_foxtrot")
