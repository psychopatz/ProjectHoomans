-- Consolidated ProjectHoomans domain test suite: semantics_convo_engine/semantics_convo_engine_alpha (18 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("semantics_convo_engine.semantics_convo_engine_alpha", function()
    T.test("pbrainz_world_knowledge", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "client" },
            { "ProjectHoomans", "common_lua" },
            { "PsychopatzCore", "common" },
        })

        PNC = PNC or {}
        PNC.PBrainZ = PNC.PBrainZ or {}
        local Facts = require
            "PNC/Integrations/PBrainZ/PNC_PBrainZ_ContextPayload_DialogueFacts"
        local result = Facts.Build(
            { id = "npc:alice", name = "Alice" },
            {
                language = "EN",
                npcGossip = {
                    source = "world_knowledge",
                    statements = { "I heard there is heavy zombie pressure nearby." },
                    factRefs = { "fact:pressure:1" },
                    candidates = {
                        {
                            factID = "fact:pressure:1",
                            provenance = "told",
                            confidence = 0.85,
                        },
                    },
                },
            },
            nil,
            nil
        )
        T.truthy(result, "PBrainZ fact projection")
        T.equal(#result, 1, "same authorized fact count")
        T.equal(result[1].factID, "fact:pressure:1", "same fact ID")
        T.equal(result[1].provenance, "told", "same provenance")
        T.equal(result[1].source, "world_knowledge", "same source")
        T.equal(result[1].content,
            "I heard there is heavy zombie pressure nearby.",
            "same realized statement")

        print("pbrainz_world_knowledge_smoke: PASS")
    end)

    T.test("conversation_semantic_runtime", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local previousPNC = PNC
        local previousRequire = require
        local receivedTimeResolver
        local receivedGroupOptions
        local expectedGroup = { created = true }
        local expectedInputPart = { created = true }
        local bounds = { x = 1, y = 2, width = 3, height = 4 }
        local options = { mode = "nearby" }
        local input = {
            Internal = {},
            CreatePart = function(actualBounds, actualOptions)
                T.equal(actualBounds, bounds,
                    "input factory preserves its bounds")
                T.equal(actualOptions, options,
                    "input factory preserves its options")
                return expectedInputPart
            end,
        }
        local diagnostics = { enabled = true }
        local entityResolver = { NormalizeName = function(value) return value end }
        local worldContext = {
            SetTimeBandResolver = function(resolver)
                receivedTimeResolver = resolver
            end,
        }

        PNC = {
            ConvoEngine = {
                DialogueInput = input,
                SemanticDiagnostics = diagnostics,
                EntityResolver = entityResolver,
                WorldContext = worldContext,
            },
        }

        require = function(moduleName)
            if moduleName == "PNC/ConvoEngine/Dialogue/Input"
                or moduleName == "PNC/ConvoEngine/PNC_SemanticWorldContext"
            then
                return true
            end
            return previousRequire(moduleName)
        end

        local Runtime = T.load(
            "ProjectHoomans", "client",
            "PNC/ConvoEngine/RuntimeFacade.lua")
        require = previousRequire

        T.equal(Runtime, PNC.Conversation.Semantic,
            "Conversation owns the semantic runtime façade")
        T.falsy(PNC.ConversationSemantics,
            "legacy semantic namespace is not recreated")
        T.truthy(Runtime.HasDialogueInput(),
            "Conversation façade exposes semantic input availability")
        T.equal(Runtime.CreateInput(bounds, options), expectedInputPart,
            "Conversation façade delegates input creation")

        local conversation = {}
        local group = {
            Create = function(primaryHost, hosts, entries, player, groupOptions)
                receivedGroupOptions = groupOptions
                return expectedGroup
            end,
        }
        local time = { Resolve = function() return "sunset" end }
        T.truthy(Runtime.Register(conversation, group, time),
            "Conversation façade registers the runtime")
        T.equal(conversation.CreateSemanticDialogueInput, Runtime.CreateInput,
            "Conversation receives the canonical input factory")
        T.equal(receivedTimeResolver, time.Resolve,
            "Conversation registers the time resolver")
        local created = Runtime.CreateGroup({}, {}, {}, {}, options)
        T.equal(created, expectedGroup, "Conversation creates the group coordinator")
        T.equal(receivedGroupOptions.mode, "nearby",
            "Conversation preserves the caller's group mode")
        T.equal(receivedGroupOptions.dialogueInput, input,
            "Conversation injects the dialogue input contract")
        T.equal(receivedGroupOptions.semanticDiagnostics, diagnostics,
            "Conversation injects semantic diagnostics")
        T.equal(receivedGroupOptions.entityResolver, entityResolver,
            "Conversation injects the entity resolver")
        T.equal(options.dialogueInput, nil,
            "Conversation does not mutate the caller's group options")

        PNC = previousPNC
    end)

    T.test("convo_core_response_offer", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local Offers = require "PNC/ConvoEngine/Dialogue/BranchOffers"
        local ResponsePlan = require "PNC/ConvoEngine/Dialogue/ResponsePlan"
        local TextBinding = require "PsychopatzCore/ConvoEngine/TextBinding"

        local function truthy(value, label)
            if not value then error(label or "expected truthy") end
        end

        local offer = {
            id = "ask.direction",
            labelKey = "convo.social.location.ask.offer.label",
            labelFallback = "Ask for directions",
            utteranceKey = "convo.social.location.ask.offer.utterance",
            utteranceFallback = "Which way?",
            frame = {intent = "QUESTION", subject = "LOCATION_DIRECTION"},
            consumers = {"participant", "player", "npc"},
            constraints = {
                path = "speaker.traits",
                op = "contains",
                value = "brave",
            },
        }
        local normalizedOffer, offerReason = Offers.Normalize(offer)
        truthy(normalizedOffer, offerReason)
        truthy(normalizedOffer.consumers[3] == "npc", "NPC offer consumer")

        local built, planOrReason = ResponsePlan.Build({
            dialogueAct = "ANSWER_LOCATION",
            sourcePoolID = "social.location.ask",
            turns = {
                {
                    id = "answer",
                    segments = {
                        {
                            kind = "translation",
                            templateID = "convo.social.location.ask.answer",
                            fallback = "{target.name} is north of here.",
                            args = {},
                        },
                    },
                    offers = {offer},
                },
                {
                    id = "detail",
                    segments = {
                        {
                            kind = "translation",
                            templateID = "convo.social.location.ask.detail",
                            fallback = "Ask me if you need the route.",
                            args = {},
                        },
                    },
                },
            },
        })
        local plan = built and planOrReason or nil
        local planReason = built and nil or planOrReason
        truthy(plan, planReason)
        truthy(ResponsePlan.Validate(plan), "Core-compatible ResponsePlan")
        truthy(plan.turns[1].offers[1].frame.intent == "QUESTION",
            "semantic offer frame preserved without text reparsing")

        local rendered, renderReason = TextBinding.Render(
            "{speaker.name} tells {listener.name} about {target.name}.",
            {
                speaker = {name = "Alice"},
                listener = {name = "One"},
                target = {name = "the old mill"},
            }
        )
        truthy(rendered, renderReason)
        truthy(rendered == "Alice tells One about the old mill.",
            "actor-neutral presentation bindings")

        print("pnc_convo_core_response_offer_smoke: PASS")
    end)

    T.test("convo_deposit_storage", function()
        -- Regression coverage for dedicated deposit_storage.convo + semantic command wiring.
        -- uses shared kernel T
        T.addPackagePaths()

        local ConvoParser = require "PsychopatzCore/ConvoEngine/ConvoDSL/ConvoDSL_Parser"

        -- 1. Parse deposit_storage.convo directly via ConvoDSL_Parser (zero syntax errors)
        local convoPath = "Contents/mods/ProjectHoomans/common/media/translation/EN/ConvoBlocks/exchanges/deposit_storage.convo"
        local handle = assert(io.open(convoPath, "r"), "deposit_storage.convo must exist")
        local rawText = handle:read("*a")
        handle:close()

        local parsed, parseErr = ConvoParser.ParseText(rawText, convoPath, "EN")
        T.truthy(parsed, "deposit_storage.convo parses cleanly: " .. tostring(parseErr))
        T.equal(#(parsed.errors or {}), 0, "deposit_storage.convo has zero parser errors")

        local foundExchange = false
        local foundDialogues = {}
        local foundExtends = {}
        for _, plan in ipairs(parsed.plans or {}) do
            if plan.id == "command.deposit_storage" then
                foundExchange = true
                T.truthy(plan.replies and plan.replies.queued and plan.replies.rejected and plan.replies.failed, "command.deposit_storage defines queued/rejected/failed replies")
            end
        end
        T.equal(foundExchange, true, "exchange command.deposit_storage present in deposit_storage.convo")

        for _, pool in ipairs(parsed.pools or {}) do
            local pid = tostring(pool.id or pool.poolID or pool.name or "")
            if pool.kind == "extend" or pool.extend == true then
                foundExtends[pid] = true
            else
                foundDialogues[pid] = true
            end
        end
        T.equal(foundDialogues["command.companion.deposit_storage"], true, "dialogue command.companion.deposit_storage present")
        T.equal(foundDialogues["command.player.deposit_storage"], true, "dialogue command.player.deposit_storage present")
        T.equal(foundDialogues["command.reply.deposit_storage"], true, "dialogue command.reply.deposit_storage present")
        T.equal(foundExtends["semantic.command.player"], true, "extend semantic.command.player present")
        T.equal(foundExtends["semantic.command.reply"], true, "extend semantic.command.reply present")

        -- 2. Verify IntentDataset_EN contains deposit_storage with natural-language variants
        local ds = require "PNC/ConvoEngine/Intents/IntentDataset_EN"
        local depositIntent = nil
        for _, entry in ipairs(ds.intents or ds.entries or {}) do
            if entry.id == "deposit_storage" then
                depositIntent = entry
                break
            end
        end
        T.truthy(depositIntent, "IntentDataset_EN registers deposit_storage intent")
        T.equal(depositIntent.action, "DEPOSIT_STORAGE", "deposit_storage maps to DEPOSIT_STORAGE action")
        local hasTargetPhrase = false
        for _, ex in ipairs(depositIntent.examples or {}) do
            if ex == "deposit your loot at the base" then
                hasTargetPhrase = true
                break
            end
        end
        T.equal(hasTargetPhrase, true, "IntentDataset_EN includes 'deposit your loot at the base'")
        T.truthy(#(depositIntent.examples or {}) >= 15, "IntentDataset_EN includes rich phrasing variants")

        -- 3. Verify SemanticCommandAdapter resolves DEPOSIT_STORAGE -> deposit_storage with contextual replies
        PNC = PNC or {}
        PNC.ConvoEngine = PNC.ConvoEngine or {}
        PNC.Client = PNC.Client or {}
        T.load("ProjectHoomans", "client", "PNC/ConvoEngine/PNC_SemanticCommandAdapter_Registry.lua")
        T.load("ProjectHoomans", "client", "PNC/ConvoEngine/PNC_SemanticCommandAdapter_CompanionActions.lua")
        T.load("ProjectHoomans", "client", "PNC/ConvoEngine/PNC_SemanticCommandAdapter_ContextualResponses.lua")
        T.load("ProjectHoomans", "client", "PNC/ConvoEngine/PNC_SemanticCommandAdapter_Dispatch.lua")

        local Adapter = PNC.ConvoEngine.CommandAdapter
        local cmdId, resolveErr = Adapter.Resolve({ action = "DEPOSIT_STORAGE" }, {})
        T.equal(cmdId, "deposit_storage", "DEPOSIT_STORAGE resolves to companion command deposit_storage (" .. tostring(resolveErr) .. ")")
        local def = Adapter.Actions.DEPOSIT_STORAGE
        T.truthy(def and def.responsePools and def.responsePools.queued, "DEPOSIT_STORAGE has queued response pool")
        T.equal(def.responsePools.queued.templateID, "command.deposit_storage.queued", "queued templateID matches exchange")
        T.truthy(#(def.responsePools.queued.variants or {}) >= 5, "contextual queued variants attached")

        -- 4. Verify CompanionCommandDefinitions.deposit_storage delegates to RequestNPCCourierDeposit
        local capturedCall = nil
        PNC.Const = PNC.Const or { ORDER_FOLLOW = "follow", ORDER_GUARD = "guard", ORDER_CAMP = "camp", ORDER_ROAM = "roam" }
        PNC.Core = PNC.Core or { Now = function() return 1000 end }
        PNC.CompanionCommands = {
            Registered = {},
            RegisterGroup = function() end,
            Register = function(spec)
                PNC.CompanionCommands.Registered[spec.id] = spec
            end,
        }
        PNC.ColonyStorageService = {
            RequestNPCCourierDeposit = function(player, args, opts)
                capturedCall = { player = player, args = args, opts = opts }
                return true, "courier_returning_home"
            end,
        }
        T.load("ProjectHoomans", "shared", "PNC/Core/Commands/PNC_CompanionCommandDefinitions.lua")

        local depositCmd = PNC.CompanionCommands.Registered.deposit_storage
        T.truthy(depositCmd, "deposit_storage registered in CompanionCommandDefinitions")
        T.equal(depositCmd.radioRelay, true, "deposit_storage supports radio relay")
        local mockPlayer = { getUsername = function() return "psychopatz" end }
        local mockRecord = { id = "npc:alta" }
        local ok, reason = depositCmd.apply(mockRecord, mockPlayer)
        T.equal(ok, true, "deposit_storage apply succeeds")
        T.equal(reason, "courier_returning_home", "deposit_storage returns courier_returning_home")
        T.truthy(capturedCall, "deposit_storage delegated to RequestNPCCourierDeposit")
        T.equal(capturedCall.args.npcId, "npc:alta", "delegated npcId matches record.id")
        T.equal(capturedCall.opts.allowFollowOverride, true, "delegated with allowFollowOverride=true")


        -- 5. Verify reason-specific replies and round-trip exchange in deposit_storage.convo
        local foundReturnExchange = false
        for _, plan in ipairs(parsed.plans or {}) do
            if plan.id == "command.deposit_storage" then
                T.truthy(plan.replies.rejected_no_items, "deposit_storage has rejected_no_items reply")
                T.truthy(plan.replies.rejected_no_stockpile, "deposit_storage has rejected_no_stockpile reply")
                T.truthy(plan.replies.rejected_storage_full, "deposit_storage has rejected_storage_full reply")
                T.truthy(plan.replies.completed_partial, "deposit_storage has completed_partial reply")
            elseif plan.id == "command.deposit_storage_return" then
                foundReturnExchange = true
                T.truthy(plan.replies and plan.replies.queued and plan.replies.rejected and plan.replies.failed,
                    "deposit_storage_return has queued/rejected/failed replies")
            end
        end
        T.equal(foundReturnExchange, true, "exchange command.deposit_storage_return present")

        -- 6. Verify proactive branching story_pack_full_deposit.convo parses cleanly
        local storyPath = "Contents/mods/ProjectHoomans/common/media/translation/EN/ConvoBlocks/branches/story_pack_full_deposit.convo"
        local sh = assert(io.open(storyPath, "r"), "story_pack_full_deposit.convo must exist")
        local storyText = sh:read("*a")
        sh:close()
        local parsedStory, storyErr = ConvoParser.ParseText(storyText, storyPath, "EN")
        T.truthy(parsedStory, "story_pack_full_deposit.convo parses cleanly: " .. tostring(storyErr))
        T.equal(#(parsedStory.errors or {}), 0, "story_pack_full_deposit.convo has zero parser errors")
        T.truthy(#(parsedStory.stories or {}) >= 1, "story_pack_full_deposit.convo defines convo.pack_full_deposit")

        -- 7. Verify DEPOSIT_STORAGE_RETURN adapter + command delegation
        local retCmdId = Adapter.Resolve({ action = "DEPOSIT_STORAGE_RETURN" }, {})
        T.equal(retCmdId, "deposit_storage_return", "DEPOSIT_STORAGE_RETURN resolves to deposit_storage_return")
        local retCmd = PNC.CompanionCommands.Registered.deposit_storage_return
        T.truthy(retCmd, "deposit_storage_return registered in CompanionCommandDefinitions")
        capturedCall = nil
        local retOk = retCmd.apply(mockRecord, mockPlayer)
        T.equal(retOk, true, "deposit_storage_return apply succeeds")
        T.equal(capturedCall and capturedCall.args and capturedCall.args.returnAfterDeposit, true,
            "deposit_storage_return passes returnAfterDeposit=true")


        -- 8. Verify real Semantic.Parser + DialoguePolicy.Process resolves all phrasing variants
        local Catalog = require "PNC/ConvoEngine/PNC_SemanticCatalog"
        local Policy = require "PNC/ConvoEngine/Dialogue/Policy"
        Catalog.Register()

        local expectedPhrases = {
            { text = "store your loot at the base", action = "DEPOSIT_STORAGE" },
            { text = "deposit your loot at the base", action = "DEPOSIT_STORAGE" },
            { text = "deposit your loot", action = "DEPOSIT_STORAGE" },
            { text = "drop off your loot at base", action = "DEPOSIT_STORAGE" },
            { text = "stash your gear in storage", action = "DEPOSIT_STORAGE" },
            { text = "unload at base", action = "DEPOSIT_STORAGE" },
            { text = "drop your loot at home", action = "DEPOSIT_STORAGE" },
            { text = "drop your loot at base and come back", action = "DEPOSIT_STORAGE_RETURN" },
            { text = "deposit your loot and come back", action = "DEPOSIT_STORAGE_RETURN" },
            { text = "store your loot at the base and return", action = "DEPOSIT_STORAGE_RETURN" },
            { text = "camp at the kitchen", action = "CAMP" },
            { text = "go home", action = "GO" },
        }
        for _, row in ipairs(expectedPhrases) do
            local ir, dec = Policy.Process(row.text, nil, {}, {})
            T.equal(ir and ir.action, row.action,
                "Policy.Process action for '" .. row.text .. "'")
            T.equal(dec and dec.branch, "COMMAND_ACCEPTED",
                "Policy.Process branch for '" .. row.text .. "'")
        end
    end)

    T.test("convo_dsl_branching_story", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local Catalog = require "PNC/ConvoEngine/Dialogue/ResponseCatalog"
        local FlowRegistry = require "PsychopatzCore/ConvoEngine/FlowRegistry"
        local ConvoDSL = require "PNC/ConvoEngine/ConvoDSL/ConvoDSL"

        local diag = ConvoDSL.Reload("EN")
        T.equal(#diag.errors, 0, "zero errors loading EN ConvoBlocks + stories: " .. table.concat(diag.errors, "; "))
        T.truthy((diag.storyCount or 0) >= 2, "registered at least 2 pilot .convo stories")

        -- 1. Gate-based branching story: convo.weather_context
        local weatherFlow = FlowRegistry.Get("convo.weather_context")
        T.truthy(weatherFlow ~= nil, "convo.weather_context registered in FlowRegistry")
        T.equal(weatherFlow.initial, "weather_gate", "initial node is weather_gate")
        local gateNode = weatherFlow.nodes.weather_gate
        T.truthy(gateNode and gateNode.gate, "weather_gate has compiled gate")
        T.equal(gateNode.gate.type, "pnc:weather", "env.raining compiled to pnc:weather gate")
        T.equal(gateNode.gate.field, "raining", "gate field is raining")
        T.equal(gateNode.onPass, "raining", "onPass -> raining")
        T.equal(gateNode.onFail, "clear", "onFail -> clear")
        T.equal(gateNode.onUnknown, "unknown", "onUnknown -> unknown")
        T.equal(weatherFlow.nodes.raining.responsePool, "semantic.flow.weather.raining", "explicit pool preserved")

        -- 2. Multi-step choice story + multi-line `say` variants: convo.travel_excursion
        local excFlow = FlowRegistry.Get("convo.travel_excursion")
        T.truthy(excFlow ~= nil, "convo.travel_excursion registered in FlowRegistry")
        T.equal(excFlow.initial, "propose_route", "initial node is propose_route")
        local propNode = excFlow.nodes.propose_route
        T.equal(propNode.responsePool, "story.convo.travel_excursion.propose_route", "node pool auto-registered")
        local propPool = Catalog.Get(propNode.responsePool)
        T.truthy(propPool and #propPool.variants == 2, "multi-line say block produced 2 variants")
        T.equal(#propNode.branchOffers, 3, "3 branchOffers compiled from choices")
        T.equal(#propNode.accepts, 3, "3 accepts frames auto-derived from choices")
        T.equal(propNode.onMatch, "assess_risk", "onMatch wired to assess_risk")
        T.equal(propNode.onClarify, "assess_hazard_intel", "onClarify wired to assess_hazard_intel")
        T.equal(propNode.onRefuse, "called_off", "onRefuse wired to called_off")
        T.equal(propNode.onUnrelated, "suspend", "onUnrelated wired to suspend")

        local meta = ConvoDSL.StoryMetadata["convo.travel_excursion"]
        T.truthy(meta ~= nil, "story metadata recorded")
        T.equal(meta.guards[1], "safe_to_talk", "guard preset recorded")
        T.equal(meta.recommends.assess_risk[1], "combat.aftermath.debrief_exchange", "terminal recommend recorded")

        -- 3. `extend story` non-destructively adds a community choice + node
        local extScript, extErr = ConvoDSL.ParseText([[
lang EN
namespace hoomans
pack community_weather_hold

extend story convo.travel_excursion
  node propose_route
    choice warn_storm -> postponed:
      label: "Propose weather hold"
      say: "Visibility is zero. Wait until it clears?"
      intent: DEFER
      subject: ROUTE

  node postponed terminal
    say [default]:
      "Good idea, {term.address}. We'll wait out the storm."
      "Better to wait for clear skies, {term.address}."
    recommend wellbeing.needs.checkin
]], "community_weather_hold.convo", "EN")
        T.truthy(extScript ~= nil, "extend story parsed cleanly: " .. tostring(extErr))
        ConvoDSL.ApplyScripts({ extScript }, "EN")

        local updatedFlow = FlowRegistry.Get("convo.travel_excursion")
        T.equal(#updatedFlow.nodes.propose_route.branchOffers, 4, "extend story appended 4th choice")
        T.truthy(updatedFlow.nodes.postponed and updatedFlow.nodes.postponed.terminal == true, "extend story added terminal node")
        local postPool = Catalog.Get("story.convo.travel_excursion.postponed")
        T.truthy(postPool and #postPool.variants == 2, "extended node multi-line say registered 2 variants")

        -- 4. Nested scripting story: convo.camp_rest_break (`say` -> `choice 1` -> nested `choice 1a`/`1b` + `do`)
        local campFlow = FlowRegistry.Get("convo.camp_rest_break")
        T.truthy(campFlow ~= nil, "convo.camp_rest_break registered in FlowRegistry")
        T.equal(campFlow.initial, "start", "direct say under story auto-created start node")
        T.equal(#campFlow.nodes.start.branchOffers, 3, "start node compiled 3 top-level choices")
        T.truthy(campFlow.nodes.c1 ~= nil and campFlow.nodes.c1.terminal == false, "choice 1 auto-created non-terminal child node c1")
        T.equal(#campFlow.nodes.c1.branchOffers, 2, "nested choice 1a and 1b compiled under c1")
        T.truthy(campFlow.nodes.c1_c1a ~= nil and campFlow.nodes.c1_c1a.terminal == true, "nested choice 1a auto-created terminal node c1_c1a")
        T.truthy(campFlow.nodes.c1_c1b ~= nil and campFlow.nodes.c1_c1b.terminal == true, "nested choice 1b auto-created terminal node c1_c1b")

        local campMeta = ConvoDSL.StoryMetadata["convo.camp_rest_break"]
        T.truthy(campMeta and type(campMeta.actions.c1) == "table" and #campMeta.actions.c1 == 2, "do camp + do relationship.trust +1 recorded on c1")
        T.equal(campMeta.actions.c1[1].capability, "camp", "first action is camp")
        T.equal(campMeta.actions.c1[2].capability, "relationship.trust", "second effect is relationship.trust")
        T.equal(campMeta.actions.c1[2].delta, 1, "trust delta parsed as +1")
        T.equal(campMeta.actions.c1_c1a[1].capability, "medical.check_wounds", "nested choice 1a recorded medical.check_wounds")

        -- 5. Interactive branching gossip stories (media, radio, world) + autonomous NPC choice reuse
        local OfferRealizer = require "PNC/ConvoEngine/OfferRealizer"
        local mediaFlow = FlowRegistry.Get("convo.gossip.media")
        local radioFlow = FlowRegistry.Get("convo.gossip.radio")
        local worldFlow = FlowRegistry.Get("convo.gossip.world")
        T.truthy(mediaFlow ~= nil and #mediaFlow.nodes.start.branchOffers == 4, "convo.gossip.media has 4 choices (pos/neu/neg/tactical)")
        local warmPosReaction = ConvoDSL.ResolveReaction("convo.gossip.media", "cpositive", { socialStyle = "warm" })
        T.truthy(warmPosReaction ~= nil and warmPosReaction.followUpOffers ~= nil and #warmPosReaction.followUpOffers == 2,
            "media positive warm reaction nests 2 bonding follow-up choices")
        local coldPosReaction = ConvoDSL.ResolveReaction("convo.gossip.media", "cpositive", { speakerStyle = "cold" })
        T.truthy(coldPosReaction ~= nil and coldPosReaction.terminal == true,
            "media positive cold reaction stays restrained and terminal")
        T.truthy(radioFlow ~= nil and #radioFlow.nodes.start.branchOffers == 5, "convo.gossip.radio has 5 choices (pos/neu/neg/tactical/trader)")
        T.truthy(worldFlow ~= nil and #worldFlow.nodes.start.branchOffers == 4, "convo.gossip.world has 4 choices (pos/neu/neg/protective)")

        -- 7. Asymmetric personality reactions on the SAME choice (`convo.gossip.media` -> `cnegative`)
        local tacReaction = ConvoDSL.ResolveReaction("convo.gossip.media", "cnegative", { speakerStyle = "tactical" })
        T.truthy(tacReaction ~= nil and string.find(tacReaction.line, "Power's too precious", 1, true) ~= nil,
            "tactical NPC respects pragmatic pushback")
        T.equal(tacReaction.actions[1].capability, "relationship.respect", "tactical NPC gains respect on negative pushback")
        T.equal(tacReaction.actions[1].delta, 3, "tactical NPC respect delta is +3")
        T.equal(tacReaction.actions[4].capability, "guard_perimeter", "tactical NPC shifts to guard_perimeter")

        local warmReaction = ConvoDSL.ResolveReaction("convo.gossip.media", "cnegative", { socialStyle = "warm" })
        T.truthy(warmReaction ~= nil and string.find(warmReaction.line, "pretty cold", 1, true) ~= nil,
            "warm NPC feels stung by the exact same negative pushback")
        T.equal(warmReaction.actions[1].capability, "relationship.approval", "warm NPC loses approval")
        T.equal(warmReaction.actions[1].delta, -3, "warm NPC approval delta is -3")

        local stressedAggReaction = ConvoDSL.ResolveReaction("convo.gossip.media", "cnegative", {
            speakerStyle = "aggressive",
            moodStressed = true,
        })
        T.truthy(stressedAggReaction ~= nil and string.find(stressedAggReaction.line, "Nobody asked", 1, true) ~= nil,
            "stressed aggressive NPC snaps back and opens conflict escalation branch")
        T.equal(stressedAggReaction.actions[1].delta, -4, "stressed aggressive NPC approval delta is -4")
        T.truthy(stressedAggReaction.followUpOffers ~= nil and #stressedAggReaction.followUpOffers == 2,
            "conflict reaction unlocks 2 follow-up choices (deescalate vs double_down)")

        -- 8. NPC<->NPC autonomous conflict vs de-escalation on the exact same follow-up choices
        local forgivingPick = OfferRealizer.PickAutonomous(stressedAggReaction.followUpOffers, {
            forgiveness = 0.95, compassion = 0.9, aggression = 0.1, bravery = 0.3,
        }, {}, { deterministic = true })
        T.equal(forgivingPick.id, "convo.gossip.media.deescalate", "forgiving NPC autonomously de-escalates conflict")

        local hotheadPick = OfferRealizer.PickAutonomous(stressedAggReaction.followUpOffers, {
            forgiveness = 0.1, compassion = 0.1, aggression = 0.95, bravery = 0.9,
        }, { relationshipState = "rival" }, { deterministic = true })
        T.equal(hotheadPick.id, "convo.gossip.media.double_down", "aggressive rival NPC autonomously doubles down into conflict")

        -- 9. Banded personality context projection + trader materialism reaction
        local traderCtx = ConvoDSL.ProjectPersonalityContext({ materialism = 0.85, sociability = 0.7 }, {})
        T.equal(traderCtx.personalityMaterialism, "high", "ProjectPersonalityContext bands 0.85 materialism to high")
        local traderReaction = ConvoDSL.ResolveReaction("convo.gossip.radio", "ctrader", traderCtx)
        T.truthy(traderReaction ~= nil and string.find(traderReaction.line, "Now you're talking", 1, true) ~= nil,
            "high-materialism listener responds enthusiastically to trader radio angle")
        T.equal(traderReaction.actions[3].capability, "trade", "trader reaction triggers trade action")

        -- 10. Autonomous NPCs reuse the exact same gossip blueprints & traits!
        local tacticalOffers = OfferRealizer.BuildForPool("semantic.gossip.world.opening", { speakerStyle = "tactical" }, {}, { maxOffers = 10 })
        local hasTactical = false
        for i = 1, #tacticalOffers do
            if tacticalOffers[i].id == "gossip.stance.tactical" then hasTactical = true end
        end
        T.truthy(hasTactical, "tactical NPC unlocks specialized gossip.stance.tactical choice")

        local warmNPC = OfferRealizer.PickAutonomous(tacticalOffers, {
            compassion = 0.95, sociability = 0.9, bravery = 0.2, aggression = 0.1,
        }, { socialStyle = "warm", relationshipState = "friend" }, { deterministic = true })
        T.equal(warmNPC.id, "gossip.stance.positive", "compassionate friend NPC autonomously picks positive gossip stance")

        local aggressiveNPC = OfferRealizer.PickAutonomous(tacticalOffers, {
            compassion = 0.1, sociability = 0.2, bravery = 0.9, aggression = 0.95,
        }, { moodStressed = true, relationshipState = "rival" }, { deterministic = true })
        T.equal(aggressiveNPC.id, "gossip.stance.negative_dismiss", "stressed aggressive rival NPC autonomously picks negative dismiss stance")

        -- Seeded weighted roll (CK3-style) returns a valid eligible offer deterministically for a given seed
        local seeded1 = OfferRealizer.PickAutonomous(tacticalOffers, {
            compassion = 0.9, sociability = 0.85, bravery = 0.3, aggression = 0.1,
        }, { socialStyle = "warm" }, { seed = "npc_a:npc_b:day3" })
        local seeded2 = OfferRealizer.PickAutonomous(tacticalOffers, {
            compassion = 0.9, sociability = 0.85, bravery = 0.3, aggression = 0.1,
        }, { socialStyle = "warm" }, { seed = "npc_a:npc_b:day3" })
        T.truthy(seeded1 ~= nil and seeded1.id == seeded2.id, "seeded weighted pick is deterministic for the same seed")

        print("pnc_convo_dsl_branching_story_smoke: ok")
    end)

    T.test("convo_dsl_runtime_loader", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local Catalog = require "PNC/ConvoEngine/Dialogue/ResponseCatalog"
        local Lexicon = require "PNC/ConvoEngine/Lexicon"
        local ConvoDSL = require "PNC/ConvoEngine/ConvoDSL/ConvoDSL"

        -- 1. Deferred streaming (Tier 0 sync + Tier 1 incremental + Tier 2 on-demand flush).
        local deferredDiag = ConvoDSL.Reload("EN", { deferStream = true })
        T.equal(deferredDiag.language, "EN", "loaded language is EN")
        T.truthy(deferredDiag.lexCount >= 20, "Tier 0 loaded EN lexicons synchronously")
        T.truthy(deferredDiag.blueprintCount >= 2, "Tier 0 loaded EN blueprints synchronously")
        T.truthy(ConvoDSL.PendingCount() >= 20, "Tier 1 queued remaining .convo files for incremental streaming")

        local stepped = ConvoDSL.StepStream(2, 0)
        T.equal(stepped, 2, "StepStream(2) processes exactly 2 files")
        T.truthy(ConvoDSL.PendingCount() >= 18, "remaining files stay queued after 1 tick step")

        -- Tier 2 on-demand flush via Catalog.Select drains pending queue automatically.
        local alarmPick = Catalog.Select("semantic.world.alarm.react", { npcID = "npc_1" }, "en_salt")
        T.truthy(alarmPick ~= nil, "Tier 2 on-demand flush loaded semantic.world.alarm.react")
        T.equal(ConvoDSL.PendingCount(), 0, "queue drained cleanly after on-demand flush")

        local fullDiag = ConvoDSL.GetDiagnostics()
        T.equal(#fullDiag.errors, 0, "zero parse errors across all EN .convo packs: " .. table.concat(fullDiag.errors, "; "))
        T.truthy(#fullDiag.filesLoaded >= 100, "loaded all modular EN .convo files (got " .. tostring(#fullDiag.filesLoaded) .. ")")

        -- 1b. Composable sleep dialogue in needs/needs_sleep.convo expands cleanly with zero raw tokens.
        local sleepPick = Catalog.Select("semantic.companion.moodle_suggest", {
            npcID = "npc_1",
            combatReactionRole = "suggest_sleep",
            socialStyle = "warm",
            isNightOrDusk = true,
        }, "sleep_salt")
        T.truthy(sleepPick ~= nil, "composable sleep suggestion selected")
        local sleepLine = Lexicon.Expand(sleepPick.fallback, {
            npcID = "npc_1",
            socialStyle = "warm",
            isNightOrDusk = true,
        }, { ["listener.name"] = "Pat" }, { salt = "sleep_salt" })
        T.truthy(type(sleepLine) == "string" and #sleepLine > 15 and not string.find(sleepLine, "{", 1, true),
            "composable sleep line expanded cleanly: " .. tostring(sleepLine))

        -- 1c. `extend lex` and `extend blueprint` merge non-destructively.
        local extScript, extErr = ConvoDSL.ParseText([[
lang EN
namespace hoomans
pack community_sleep_plus

extend lex sleep.observe
  [actor.style=tactical] (pri 11): "Your reaction time is tanking"

extend blueprint offer.social_repair
  offer repair.fistbump:
    label: "Offer a truce"
    say: "We're good—let's keep moving."
    intent: INFORM
    subject: SOCIAL
]], "community_sleep_plus.convo", "EN")
        T.truthy(extScript ~= nil, "extend lex/blueprint parsed cleanly: " .. tostring(extErr))
        ConvoDSL.ApplyScripts({ extScript }, "EN")
        local tacticalSleep = Lexicon.Pick("sleep.observe", { npcID = "npc_1", speakerStyle = "tactical" }, "s1", "EN")
        T.equal(tacticalSleep, "Your reaction time is tanking", "extend lex appended high-priority tactical entry")
        local defaultSleep = Lexicon.Pick("sleep.observe", { npcID = "npc_1", speakerStyle = "neutral" }, "s1", "EN")
        T.truthy(type(defaultSleep) == "string" and defaultSleep ~= "Your reaction time is tanking",
            "extend lex preserved base EN entries")
        local repairBp = PNC.ConvoEngine.OfferBlueprints["offer.social_repair"]
        T.truthy(type(repairBp) == "table" and #repairBp >= 2, "extend blueprint appended offer without clobbering base")

        -- 2. Community language pack + theme `extend` + broken pack error containment.
        local origGetMods = rawget(_G, "getActivatedMods")
        local origList = rawget(_G, "listFilesInModDirectory")
        local origReader = rawget(_G, "getModFileReader")

        local function javaList(items)
            return {
                size = function() return #items end,
                get = function(_, idx) return items[idx + 1] end,
            }
        end

        local function stringReader(content)
            local lines = {}
            for line in string.gmatch(content .. "\n", "(.-)\n") do
                lines[#lines + 1] = line
            end
            local pos = 0
            return {
                readLine = function()
                    pos = pos + 1
                    return lines[pos]
                end,
                close = function() end,
            }
        end

        local fakeCommunityTLLex = [[
# Community Tagalog lexicon
lang TL
namespace hoomans

lex noun.zombie
  [default]: "zombi" | "patay"
]]

        local fakeCommunityTLTheme = [[
# Community Tagalog theme extension
lang TL
namespace hoomans
theme winter_survival

extend semantic.world.alarm.react
  say [env.snowing] (pri 12):
    "Narinig mo yun? Parating na yung mga {noun.zombie} sa gitna ng niyebe!"
]]

        local fakeBrokenPack = [[
beat semantic.broken.demo
  say [typo.predicate=true]:
    "Should fail gracefully."
]]

        rawset(_G, "getActivatedMods", function()
            return javaList({ "ProjectHoomans", "CommunityTagalogPack", "BrokenPackMod" })
        end)

        rawset(_G, "listFilesInModDirectory", function(modID, relDir)
            if modID == "CommunityTagalogPack" and relDir == "media/translation/TL/ConvoBlocks/lexicons" then
                return javaList({ "tl_lexicon.convo" })
            end
            if modID == "CommunityTagalogPack" and relDir == "media/translation/TL/ConvoBlocks/themes" then
                return javaList({ "winter_theme.convo", "README.txt" })
            end
            if modID == "BrokenPackMod" and relDir == "media/translation/TL/ConvoBlocks" then
                return javaList({ "broken.convo" })
            end
            return origList(modID, relDir)
        end)

        rawset(_G, "getModFileReader", function(modID, relPath, createIfNull)
            if modID == "CommunityTagalogPack" and relPath == "media/translation/TL/ConvoBlocks/lexicons/tl_lexicon.convo" then
                return stringReader(fakeCommunityTLLex)
            end
            if modID == "CommunityTagalogPack" and relPath == "media/translation/TL/ConvoBlocks/themes/winter_theme.convo" then
                return stringReader(fakeCommunityTLTheme)
            end
            if modID == "BrokenPackMod" and relPath == "media/translation/TL/ConvoBlocks/broken.convo" then
                return stringReader(fakeBrokenPack)
            end
            return origReader(modID, relPath, createIfNull)
        end)

        local origManager = rawget(_G, "CustomTranslationManager")
        rawset(_G, "CustomTranslationManager", {
            getLanguage = function() return "TL" end,
        })

        -- Snowing context hits the `extend` themed variant with auto-namespaced ID `winter_survival.v1`.
        local snowPick = Catalog.Select("semantic.world.alarm.react", { npcID = "npc_1", worldContext = { weather = { snowing = true } } }, "tl_salt")
        T.truthy(snowPick ~= nil, "TL extended theme variant selected")
        T.equal(snowPick.id, "semantic.world.alarm.react.winter_survival.v1", "extend auto-namespaced variant ID by theme")

        local expanded = Lexicon.Expand(snowPick.fallback, { npcID = "npc_1" }, {}, { salt = "tl_salt" })
        T.truthy(
            string.find(expanded, "zombi", 1, true) ~= nil or string.find(expanded, "patay", 1, true) ~= nil,
            "TL lexicon expanded in active language: " .. tostring(expanded)
        )

        -- Non-snowing context still falls back to the preserved base EN variants (extend is non-destructive!).
        local clearPick = Catalog.Select("semantic.world.alarm.react", { npcID = "npc_1", worldContext = { weather = { snowing = false } } }, "tl_salt")
        T.truthy(clearPick ~= nil and clearPick.id ~= snowPick.id, "extend preserved base pool variants")

        -- Untranslated lex keys fall back to EN automatically.
        T.truthy(Lexicon.Has("noun.road", "TL"), "untranslated lex key falls back to EN")

        -- Broken community pack recorded a diagnostic error without crashing.
        local tlDiag = ConvoDSL.GetDiagnostics()
        T.equal(tlDiag.language, "TL", "active diagnostics reflect TL")
        T.truthy(tlDiag.extendedCount >= 3, "tracked production + community pool extensions (got " .. tostring(tlDiag.extendedCount) .. ")")
        T.equal(#tlDiag.errors, 1, "broken community .convo recorded 1 non-fatal error")
        T.contains(tlDiag.errors[1], "unknown context predicate 'typo.predicate'", "error reports exact predicate typo")

        -- Switching back to EN evicts unused TL lexicon pack from memory.
        rawset(_G, "CustomTranslationManager", origManager)
        rawset(_G, "getActivatedMods", origGetMods)
        rawset(_G, "listFilesInModDirectory", origList)
        rawset(_G, "getModFileReader", origReader)
        ConvoDSL.Reload("EN")
        T.equal(Lexicon.Packs.TL, nil, "switching away from TL evicted unused TL lexicon pack")

        print("pnc_convo_dsl_runtime_loader_smoke: ok")
    end)

    T.test("convo_engine_camp_action", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local submittedRequests = {}
        local sentCommands = {}
        local clientOnlyFlag = false
        local player = {
            getX = function() return 10 end,
            getY = function() return 10 end,
            getZ = function() return 0 end,
        }

        PsychopatzCore = {}
        PNC = {
            Const = {
                MODULE = "PNC",
                CMD_SEMANTIC_TASK_REQUEST = "semantic_task_request",
            },
            Core = {
                IsClientOnly = function() return clientOnlyFlag end,
                Now = function() return 500 end,
            },
            Network = { ClientState = {} },
            KnowledgeInterest = {},
            ConvoEngine = {},
        }

        getSpecificPlayer = function() return player end
        sendClientCommand = function(_, module, command, args)
            sentCommands[#sentCommands + 1] = {
                module = module,
                command = command,
                args = args,
            }
        end

        local Affordance = require "PsychopatzCore/ConvoEngine/Affordance"
        local ActionContract = require "PsychopatzCore/ConvoEngine/ActionContract"

        require "PNC/ConvoEngine/Registry"
        require "PNC/ConvoEngine/Manifest"
        T.load("ProjectHoomans", "client", "PNC/Networking/PNC_ClientRequests.lua")

        local CampAction = T.load("ProjectHoomans", "shared",
            "PNC/ConvoEngine/CampActionContract.lua")

        -- @auditClaims command.camp: ["camp_state_policy_parity"]
        local Registry = PNC.ConvoEngine.Registry
        local Client = PNC.Client
        local campPlan = Registry.ConvoPlan("command.camp")
        T.truthy(campPlan and campPlan.exchangeFamily,
            "compiled command.camp exchangeFamily loaded from Registry")
        T.equal(campPlan.exchangeFamily.execute.use, "pnc.companion.camp",
            "command.camp binds execute to pnc.companion.camp")
        T.equal(campPlan.exchangeFamily.bindings["camp.locationPhrase"].from,
            "result.data.site", "command.camp binds locationPhrase from result.data.site")

        -- Discovery never executes the action.
        local discoverCtx = {
            capability = { ["companion.camp"] = true },
            addressee = { id = "npc:camp_companion" },
            slot = { camp_site = { kind = "camp_site", label = "Kitchen", scope = "room" } },
        }
        local blockedDisc = Affordance.ExecuteExchange(campPlan, discoverCtx, {
            registry = Registry,
            discoveryOnly = true,
        })
        T.falsy(blockedDisc.accepted, "discoveryOnly prevents action execution")
        T.equal(#sentCommands, 0, "discoveryOnly sends no commands")
        T.equal(#submittedRequests, 0, "discoveryOnly submits no server tasks")

        -- 1. Client-only missing hint rejects locally with no network packet.
        clientOnlyFlag = true
        local noHintCtx = {
            npcID = "npc:camp_companion",
            addressee = { id = "npc:camp_companion" },
            capability = { ["companion.camp"] = true },
            slot = {
                camp_site = {
                    kind = "camp_site",
                    scope = "here",
                },
            },
        }
        local noHintExec = Affordance.ExecuteExchange(campPlan, noHintCtx, {
            registry = Registry,
            exchangeID = "camp_ex_no_hint",
        })
        T.falsy(noHintExec.accepted, "missing clientHint is rejected")
        T.equal(noHintExec.outcome, "rejected_no_site",
            "camp_no_visible_site reasonClass routes to rejected_no_site")
        T.equal(noHintExec.reply.text,
            "I don't see a safe place to camp nearby.",
            "rejected_no_site renders bounded reply")
        T.equal(#sentCommands, 0, "missing clientHint never sends client command")

        -- 2. Singleplayer / authoritative server path via TaskRequestService.Submit + async completion.
        clientOnlyFlag = false
        PNC.ConvoEngine.TaskRequestService = {
            Submit = function(request, _subCtx)
                submittedRequests[#submittedRequests + 1] = request
                if request.target and request.target.clientHint
                    and request.target.clientHint.tooFar == true
                then
                    return {
                        accepted = false,
                        status = "rejected",
                        action = "CAMP",
                        reason = "camp_site_hint_out_of_range",
                    }
                end
                return {
                    accepted = true,
                    status = "accepted",
                    action = "CAMP",
                    npcID = request.npcID,
                    planID = "semantic:camp:" .. tostring(request.requestID),
                    request = request,
                    details = {
                        site = {
                            kind = "camp_site",
                            label = "Kitchen",
                            scope = "room",
                            siteID = "room:kitchen",
                        },
                        siteLabel = "Kitchen",
                        siteScope = "room",
                        siteID = "room:kitchen",
                    },
                }
            end,
        }

        local spCtx = {
            npcID = "npc:camp_companion",
            addressee = { id = "npc:camp_companion" },
            conversationID = "conv:1",
            conversationToken = "tok:1",
            capability = { ["companion.camp"] = true },
            slot = {
                camp_site = {
                    kind = "camp_site",
                    scope = "room",
                    clientHint = {
                        kind = "camp_site",
                        scope = "room",
                        label = "Kitchen",
                        siteID = "room:kitchen",
                    },
                },
            },
        }

        local exOk = Affordance.ExecuteExchange(campPlan, spCtx, {
            registry = Registry,
            exchangeID = "camp_ex_kitchen",
            seed = "seed_1",
            index = 1,
        })
        T.truthy(exOk.accepted, "authoritative CAMP admission accepted")
        T.equal(exOk.outcome, "queued", "admission maps to queued outcome")
        T.equal(exOk.spokenAction, "Let's camp here.",
            "initiating spoken_action separated from button_label")
        T.equal(#submittedRequests, 1, "TaskRequestService.Submit called once")
        T.equal(submittedRequests[1].action, "CAMP", "submitted action is CAMP")
        T.equal(submittedRequests[1].npcID, "npc:camp_companion", "npcID forwarded")

        -- Duplicate exchangeID must not re-submit or re-emit speech.
        local exDup = Affordance.ExecuteExchange(campPlan, spCtx, {
            registry = Registry,
            exchangeID = "camp_ex_kitchen",
        })
        T.equal(#submittedRequests, 1, "duplicate exchange does not re-submit task")
        T.truthy(exDup.duplicate, "duplicate exchange flagged")
        T.falsy(exDup.emittedReply, "duplicate exchange emits no duplicate reply")

        -- Server async completion arrives over CMD_SEMANTIC_TASK_RESULT.
        local completedPayload = CampAction.FromTaskResultPayload({
            requestID = exOk.requestID,
            npcID = "npc:camp_companion",
            action = "CAMP",
            accepted = true,
            status = "completed",
            siteLabel = "campfire",
            siteScope = "campfire",
            siteID = "fire:1",
        })
        local completedRes = Affordance.ApplyActionResult(campPlan, completedPayload, spCtx, {
            registry = Registry,
            requestID = exOk.requestID,
            completeAsync = true,
        })
        T.truthy(completedRes.accepted, "async CAMP completion accepted")
        T.equal(completedRes.outcome, "completed", "completion selects completed branch")
        T.equal(completedRes.reply.text, "We're set up by the campfire.",
            "completed branch resolves {camp.locationPhrase} from authoritative site")

        -- Duplicate async completion must be ignored without extra speech.
        local dupCompleted = Affordance.ApplyActionResult(campPlan, completedPayload, spCtx, {
            registry = Registry,
            requestID = exOk.requestID,
            completeAsync = true,
        })
        T.falsy(dupCompleted.accepted, "duplicate completion suppressed")
        T.truthy(dupCompleted.stale, "duplicate completion marked stale")
        T.falsy(dupCompleted.emittedReply, "duplicate completion emits no duplicate reply")

        -- 3. Authoritative server out_of_range rejection routes via result.reasonClass.
        local farCtx = {
            npcID = "npc:camp_companion",
            addressee = { id = "npc:camp_companion" },
            capability = { ["companion.camp"] = true },
            slot = {
                camp_site = {
                    kind = "camp_site",
                    scope = "room",
                    clientHint = {
                        kind = "camp_site",
                        scope = "room",
                        label = "Distant Barn",
                        tooFar = true,
                    },
                },
            },
        }
        local exFar = Affordance.ExecuteExchange(campPlan, farCtx, {
            registry = Registry,
            exchangeID = "camp_ex_far",
        })
        T.falsy(exFar.accepted, "out_of_range server rejection preserved")
        T.equal(exFar.outcome, "rejected_out_of_range",
            "out_of_range maps to rejected_out_of_range branch")
        T.equal(exFar.reply.text, "That camp location is too far away right now.",
            "rejected_out_of_range renders exact wording")

        -- Client transport wrapping RequestSemanticTask remains intact if toggled back.
        clientOnlyFlag = true
        local netEx = Affordance.ExecuteExchange(campPlan, spCtx, {
            registry = Registry,
            exchangeID = "camp_ex_mp_net",
        })
        T.truthy(netEx.accepted, "clientOnly hinted CAMP dispatches through sendClientCommand")
        T.equal(#sentCommands, 1, "exactly one CMD_SEMANTIC_TASK_REQUEST packet sent")
        T.equal(sentCommands[1].args.action, "CAMP", "MP payload preserves CAMP contract")
    end)

    T.test("convo_engine_sp_mp_parity", function()
        -- Dual-topology SP / Listen-Host / Dedicated MP ConvoEngine Parity Smoke.
        -- Proves SP provenance recording, emote loopback, EngineSignals house-alarm &
        -- ambient parity, Listen-Host NPCVoice admission, dialogue_beats SP fairness,
        -- structured BeatsAudit drop/delivery telemetry, and safeBoundary isolation.
        -- uses shared kernel T
        for k in pairs(package.loaded) do
            if string.find(k, "^PsychopatzCore/") or string.find(k, "^PNC/") then
                package.loaded[k] = nil
            end
        end

        local CORE_COMMON = T.path("PsychopatzCore", "common", "")
        local CORE_SHARED = T.path("PsychopatzCore", "shared", "")
        local PNC_SHARED = T.path("ProjectHoomans", "shared", "")
        local PNC_SERVER = T.path("ProjectHoomans", "server", "")
        local PNC_CLIENT = T.path("ProjectHoomans", "client", "")
        package.path = table.concat({
            CORE_COMMON .. "?.lua",
            CORE_SHARED .. "?.lua",
            PNC_SHARED .. "?.lua",
            PNC_SERVER .. "?.lua",
            PNC_CLIENT .. "?.lua",
            package.path,
        }, ";")

        local eventCallbacks = {}
        local function makeEvent(name)
            eventCallbacks[name] = {}
            return {
                Add = function(fn) eventCallbacks[name][#eventCallbacks[name] + 1] = fn end,
                Remove = function(fn)
                    local list = eventCallbacks[name]
                    for i = #list, 1, -1 do
                        if list[i] == fn then table.remove(list, i) end
                    end
                end,
                Fire = function(...)
                    local copy = {}
                    for i = 1, #eventCallbacks[name] do copy[i] = eventCallbacks[name][i] end
                    for i = 1, #copy do copy[i](...) end
                end,
            }
        end

        Events = {
            OnClientCommand = makeEvent("OnClientCommand"),
            OnServerCommand = makeEvent("OnServerCommand"),
            OnTick = makeEvent("OnTick"),
            OnPreUIDraw = makeEvent("OnPreUIDraw"),
            OnWorldSound = makeEvent("OnWorldSound"),
            OnAmbientSound = makeEvent("OnAmbientSound"),
            OnDeviceText = makeEvent("OnDeviceText"),
            OnThunderEvent = makeEvent("OnThunderEvent"),
            OnResetLua = makeEvent("OnResetLua"),
        }

        local socketSent = {}
        sendServerCommand = function(player, mod, cmd, payload)
            socketSent[#socketSent + 1] = { player = player, module = mod, command = cmd, payload = payload }
        end
        triggerEvent = function(evName, mod, cmd, payload)
            if Events[evName] then Events[evName].Fire(mod, cmd, payload) end
        end

        local mockClient, mockServer = false, false
        isClient = function() return mockClient end
        isServer = function() return mockServer end

        local hostPlayer = {
            id = "host_p",
            getX = function() return 100 end,
            getY = function() return 200 end,
            getZ = function() return 0 end,
            getOnlineID = function() return 0 end,
            getUsername = function() return "HostHero" end,
        }
        local remotePlayer = {
            id = "remote_p",
            getX = function() return 102 end,
            getY = function() return 200 end,
            getZ = function() return 0 end,
            getOnlineID = function() return 7 end,
            getUsername = function() return "RemotePal" end,
        }
        local localPlayers = { [0] = hostPlayer }
        local onlinePlayers = {}
        getNumActivePlayers = function() return 1 end
        getSpecificPlayer = function(idx) return localPlayers[idx or 0] end
        getOnlinePlayers = function()
            return {
                size = function() return #onlinePlayers end,
                get = function(_, i) return onlinePlayers[i + 1] end,
            }
        end
        getGameTime = function() return { getWorldAgeHours = function() return 24.5 end } end

        PsychopatzCore = nil
        require "PsychopatzCore/00_PsychopatzCore_Init"
        local Transport = PsychopatzCore.Transport
        local TickBus = PsychopatzCore.TickBus
        local EngineSignals = PsychopatzCore.EngineSignals

        local recordedSpeeches = {}
        local receivedServerCommands = {}
        local auditEntries = {}

        Events.OnServerCommand.Add(function(mod, cmd, payload)
            receivedServerCommands[#receivedServerCommands + 1] = { module = mod, command = cmd, payload = payload }
        end)

        PNC = {
            Const = {
                MODULE = "PNC",
                CMD_PLAYER_EMOTE_INTERACTION_RESULT = "PlayerEmoteInteractionResult",
                CMD_SOCIAL_GREETING = "SocialGreeting",
                CMD_COMBAT_ENCOUNTER_INTENT_STATE = "CombatEncounterIntentState",
                CMD_CONVERSATION_RELATIONSHIP = "ConversationRelationship",
            },
            Core = {
                Now = function() return 50000 end,
                IsAuthority = function() return true end,
                ForEachPlayer = function(cb) PsychopatzCore.Players.ForEachAuthorityPlayer(cb) end,
            },
            Network = {
                ServerState = { interests = {} },
                Internal = {
                    SendChunked = function(p, mod, cmd, payload)
                        sendServerCommand(p, mod, cmd, payload)
                        return true
                    end,
                },
            },
            RelationshipPresentation = {
                BuildForConversation = function(_, npcID)
                    return { npcID = tostring(npcID), name = "Maya", state = "friendly" }
                end,
            },
            PlayerCharacters = {
                GetEntityKey = function(player)
                    return player and player.getUsername and ("player:" .. player:getUsername()) or nil
                end,
            },
            Conversation = {
                InteractionLifecyclePersistence = {
                    RecordNPCSpeech = function(entry)
                        recordedSpeeches[#recordedSpeeches + 1] = entry
                        return true
                    end,
                },
            },
            ConvoEngine = {
                InteractionLifecycle = {
                    Envelope = {
                        NPCSpeech = function(spec)
                            return {
                                id = "env:" .. tostring(spec.eventRef),
                                npcID = spec.npcID,
                                beatID = spec.beatID,
                                offerIDs = spec.offerIDs,
                                factRefs = spec.factRefs,
                            }
                        end,
                    },
                },
                TokenFormatter = {
                    FirstTokenName = function(s) return tostring(s or "") end,
                    Format = function(t) return tostring(t or "") end,
                },
                Lexicon = {},
                GrammarJoin = { CleanSurface = function(v) return tostring(v or "") end },
            },
            Perception = {
                _canSee = true,
                CanSeeWorldObject = function() return PNC.Perception._canSee end,
            },
            PerformanceScalingDiagnostics = {
                BeatsAuditEnabled = true,
                LogBeatsAudit = function(tag, fields)
                    auditEntries[#auditEntries + 1] = { tag = tag, fields = table.concat(fields or {}, " ") }
                end,
            },
            ConvoEngine = {
                DialogueBeats = {
                    RegisterHook = function() end,
                    EmitForNearbyGroups = function(kind, spec)
                        PNC.ConvoEngine.DialogueBeats._emitted = PNC.ConvoEngine.DialogueBeats._emitted or {}
                        PNC.ConvoEngine.DialogueBeats._emitted[#PNC.ConvoEngine.DialogueBeats._emitted + 1] = {
                            kind = kind, x = spec.x, y = spec.y,
                        }
                        return true, "emitted", 1
                    end,
                },
            },
        }

        require "PNC/Core/Networking/PNC_Network_Server/PNC_Network_Server_Transport"
        require "PNC/Core/Networking/PNC_Network_Server/PNC_Network_Server_DebugPayloads"
        require "PNC/Core/Networking/PNC_Network_Server/PNC_Network_Server_Social"
        require "PNC/ConvoEngine/PNC_SemanticSpeechTransport"
        require "PNC/ConvoEngine/Beats/PNC_SemanticBeats_HouseAlarm"

        -- 1. SINGLEPLAYER: provenance recorded + emote loopback non-reentrant + exact-once delivery
        mockClient, mockServer = false, false
        localPlayers = { [0] = hostPlayer }
        onlinePlayers = {}
        Transport.ResetForTests()
        receivedServerCommands = {}
        recordedSpeeches = {}
        socketSent = {}

        local okSent, errSent = PNC.Network.SendConversationRelationshipForNPC(hostPlayer, "npc_maya", "social_beat", {
            eventID = "ev_sp_1",
            eventType = "social_beat",
            factRefs = { "fact:alarm" },
            offerIDs = { "offer:reply_yes" },
            ambientFlavor = { text = "Did you hear that?" },
        })
        T.equal(okSent, true, "SP SendConversationRelationshipForNPC succeeded: " .. tostring(errSent))
        T.equal(#recordedSpeeches, 1, "SP MUST record InteractionLifecyclePersistence envelope")
        T.equal(#receivedServerCommands, 0, "SP loopback must not re-enter synchronously mid-tick")

        local emoteOk = PNC.Network.SendPlayerEmoteInteractionResult(hostPlayer, { emote = "wave", accepted = true })
        T.equal(emoteOk, true, "SP emote interaction result succeeds via loopback")
        TickBus.Pump()
        T.equal(#receivedServerCommands, 2, "SP loopback delivered relationship + emote result exactly once")
        T.truthy(receivedServerCommands[1].payload.ambientFlavor.interaction ~= nil,
            "SP delivered ambientFlavor carries server interaction envelope")
        T.equal(receivedServerCommands[2].command, PNC.Const.CMD_PLAYER_EMOTE_INTERACTION_RESULT,
            "SP delivered emote interaction result")
        T.equal(#socketSent, 0, "Zero socket calls in SP")
        local spStats = Transport.GetStats()
        T.equal(spStats.clientLoopbackDelivered, 2,
            "SP Transport.GetStats().clientLoopbackDelivered tracks relationship + emote loopback")
        T.equal(spStats.socketSentToClient, 0, "SP Transport.GetStats().socketSentToClient stays 0")

        -- 1b. SINGLEPLAYER full SpeechTransport.Deliver -> SendConversationRelationship -> PC_Transport
        PNC.ConvoEngine.SpeechTransport.ResetRuntime()
        local spNpcRec = { id = "npc_maya", alive = true, x = 101, y = 200, z = 0 }
        local spDelivered = PNC.ConvoEngine.SpeechTransport.Deliver(spNpcRec, 55000, {
            eventRef = "ev_sp_deliver_1",
            eventType = "social_beat",
            text = "All clear here.",
            lightweightBark = true,
        })
        T.equal(spDelivered, 1, "SP SpeechTransport.Deliver queued 1 local delivery")
        TickBus.Pump()
        T.equal(Transport.GetStats().clientLoopbackDelivered, 3,
            "SP SpeechTransport.Deliver -> SendConversationRelationship increments clientLoopbackDelivered")

        -- 2. LISTEN-HOST: host gets loopback ONLY, remote gets socket ONLY
        mockClient, mockServer = true, true
        localPlayers = { [0] = hostPlayer }
        onlinePlayers = { hostPlayer, remotePlayer }
        Transport.ResetForTests()
        PNC.ConvoEngine.SpeechTransport.ResetRuntime()
        receivedServerCommands = {}
        socketSent = {}

        local npcRec = { id = "npc_maya", alive = true, x = 101, y = 200, z = 0 }
        auditEntries = {}
        local deliveredCount = PNC.ConvoEngine.SpeechTransport.Deliver(npcRec, 60000, {
            eventRef = "ev_lh_1",
            eventType = "social_beat",
            text = "Watch your step.",
            lightweightBark = true,
        })
        T.equal(deliveredCount, 2, "Listen-Host speech delivered to both host and remote player")
        T.equal(#socketSent, 1, "Listen-Host sent exactly 1 socket packet (remote only)")
        T.equal(socketSent[1].player, remotePlayer, "Socket targeted remote player only")
        TickBus.Pump()
        T.equal(#receivedServerCommands, 1, "Listen-Host host player received loopback exactly once")
        local lhStats = Transport.GetStats()
        T.equal(lhStats.clientLoopbackDelivered, 1,
            "Listen-Host Transport.GetStats().clientLoopbackDelivered == 1")
        T.equal(lhStats.socketSentToClient, 1,
            "Listen-Host Transport.GetStats().socketSentToClient == 1")

        -- 2b. DEDICATED MP: SpeechTransport.Deliver -> SendConversationRelationship -> socketSentToClient
        mockClient, mockServer = false, true
        localPlayers = {}
        onlinePlayers = { remotePlayer }
        Transport.ResetForTests()
        PNC.ConvoEngine.SpeechTransport.ResetRuntime()
        receivedServerCommands = {}
        socketSent = {}
        local mpDelivered = PNC.ConvoEngine.SpeechTransport.Deliver(npcRec, 60500, {
            eventRef = "ev_mp_1",
            eventType = "social_beat",
            text = "Dedicated MP beat.",
            lightweightBark = true,
        })
        T.equal(mpDelivered, 1, "Dedicated MP speech delivered to remote player")
        local mpStats = Transport.GetStats()
        T.equal(mpStats.socketSentToClient, 1,
            "Dedicated MP Transport.GetStats().socketSentToClient == 1")
        T.equal(mpStats.clientLoopbackDelivered, 0,
            "Dedicated MP Transport.GetStats().clientLoopbackDelivered == 0")

        -- Restore Listen-Host for subsequent BeatsAudit checks
        mockClient, mockServer = true, true
        localPlayers = { [0] = hostPlayer }
        onlinePlayers = { hostPlayer, remotePlayer }
        PNC.ConvoEngine.SpeechTransport.ResetRuntime()
        auditEntries = {}
        PNC.ConvoEngine.SpeechTransport.Deliver(npcRec, 60000, {
            eventRef = "ev_lh_audit",
            eventType = "social_beat",
            text = "Audit check.",
            lightweightBark = true,
        })
        TickBus.Pump()

        -- Verify BeatsAudit recorded LOOPBACK_QUEUED and SOCKET_SENT
        local sawLoopbackAudit, sawSocketAudit = false, false
        for i = 1, #auditEntries do
            if string.find(auditEntries[i].fields, "delivery=LOOPBACK_QUEUED", 1, true) then sawLoopbackAudit = true end
            if string.find(auditEntries[i].fields, "delivery=SOCKET_SENT", 1, true) then sawSocketAudit = true end
        end
        T.equal(sawLoopbackAudit, true, "BeatsAudit logged LOOPBACK_QUEUED for local player")
        T.equal(sawSocketAudit, true, "BeatsAudit logged SOCKET_SENT for remote player")

        -- 3. BeatsAudit structured drop reasons: COOLDOWN, CAN_HEAR_LOS, CAN_HEAR_Z, CAN_HEAR_RANGE
        auditEntries = {}
        PNC.ConvoEngine.SpeechTransport.Deliver(npcRec, 60100, {
            eventRef = "ev_cd_1", eventType = "social_beat", text = "Repeat", lightweightBark = true,
        })
        local sawCooldown = false
        for i = 1, #auditEntries do
            if string.find(auditEntries[i].fields, "reason=COOLDOWN", 1, true) then sawCooldown = true end
        end
        T.equal(sawCooldown, true, "BeatsAudit logged structured COOLDOWN drop")

        PNC.ConvoEngine.SpeechTransport.ResetRuntime()
        local origNpcX = npcRec.x
        npcRec.x = origNpcX + 50
        auditEntries = {}
        PNC.ConvoEngine.SpeechTransport.Deliver(npcRec, 62000, {
            eventRef = "ev_range_1", eventType = "social_beat", text = "TooFar", lightweightBark = true,
        })
        npcRec.x = origNpcX
        local sawRangeDrop = false
        for i = 1, #auditEntries do
            if string.find(auditEntries[i].fields, "dropCode=CAN_HEAR_RANGE", 1, true) then sawRangeDrop = true end
        end
        T.equal(sawRangeDrop, true, "BeatsAudit logged structured CAN_HEAR_RANGE drop")

        -- 4. EngineSignals SP OnWorldSound(Alarm) vs MP OnAmbientSound("burglar2") house-alarm parity
        PNC.ConvoEngine.DialogueBeats._emitted = {}
        PNC.ConvoEngine.DialogueBeats.ResetHouseAlarmRuntime()
        EngineSignals.Reset()
        Events.OnWorldSound.Fire(100, 200, 0, 80, 100, { __class = "zombie.iso.Alarm" })
        Events.OnAmbientSound.Fire("burglar2", 500, 600)
        T.equal(#PNC.ConvoEngine.DialogueBeats._emitted, 2,
            "Both SP OnWorldSound(Alarm) and MP OnAmbientSound('burglar2') trigger environment.house_alarm")

        -- 5. Listen-Host NPCVoice check: HasLocalClient() is true on Listen-Host, false ONLY on Dedicated Server
        mockClient, mockServer = true, true
        T.equal(PsychopatzCore.RuntimeRole.HasLocalClient(), true,
            "Listen-Host keeps HasLocalClient=true so NPCVoice plays for host")
        mockClient, mockServer = false, true
        T.equal(PsychopatzCore.RuntimeRole.HasLocalClient(), false,
            "Dedicated server has HasLocalClient=false so NPCVoice stays silent")
    end)

    T.test("convo_grammar_and_retired_companion", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local function resetAll()
            PNC = nil
            PsychopatzCore = nil
            for _, name in ipairs({
                "PNC/ConvoEngine/TokenFormatter_Grammar",
                "PNC/Core/Persistence/PNC_Persistence_CoreProvider",
                "PNC/Companions/StartingCompanionService/PNC_StartingCompanionService_Ensure",
                "PNC/Companions/StartingCompanionService/PNC_StartingCompanionService_Grant",
                "PNC/Tasking/Autonomy/Executors/PNC_AutonomyExecutor_RoamingSeat_Tick",
            }) do
                package.loaded[name] = nil
            end
        end

        -- 1. TokenFormatter_Grammar.CleanPunctuation under Kahlua2 1-capture string.gsub semantics
        do
            resetAll()
            local Formatter = require("PNC/ConvoEngine/TokenFormatter_Grammar")

            local origGsub = string.gsub
            string.gsub = function(str, pat, repl, n)
                if type(repl) == "function" then
                    return origGsub(str, pat, function(firstCapture)
                        return repl(firstCapture)
                    end, n)
                end
                return origGsub(str, pat, repl, n)
            end

            local ok, out1 = pcall(
                Formatter.CleanPunctuation,
                "Thank god, Carmela... don't let me bleed out here."
            )
            local ok2, out2 = pcall(
                Formatter.CleanPunctuation,
                "Hold still! i am tying it off. stay awake? yes."
            )
            string.gsub = origGsub

            assert(ok, "CleanPunctuation must not crash under Kahlua2 1-capture gsub: " .. tostring(out1))
            assert(out1 == "Thank god, Carmela... Don't let me bleed out here.",
                "unexpected out1: " .. tostring(out1))
            assert(ok2, "CleanPunctuation must handle ! . ? under Kahlua2 gsub: " .. tostring(out2))
            assert(out2 == "Hold still! I am tying it off. Stay awake? Yes.",
                "unexpected out2: " .. tostring(out2))
        end

        -- 2. Retired/tombstoned starting companions must not be respawned
        do
            resetAll()
            local spawnCalls = 0
            local retiredID = "npcTodpatz_21MI"
            local tombstones = { [retiredID] = { actorId = retiredID, reason = "dead" } }

            PsychopatzCore = {
                RuntimeRole = { AllowsServerCode = function() return true end },
                Actors = {
                    DefaultRegistry = {
                        HasActiveActor = function(_, id) return false end,
                        GetTombstone = function(_, id) return tombstones[id] end,
                    },
                },
            }

            local CoreProvider = require("PNC/Core/Persistence/PNC_Persistence_CoreProvider")
            assert(CoreProvider.IsRetiredCoreActor(retiredID, PsychopatzCore) == true,
                "tombstoned actor must be detected as retired")
            assert(CoreProvider.IsRetiredCoreActor("npcOther_1", PsychopatzCore) == false,
                "unknown actor must not be detected as retired")

            PNC.StartingCompanionTraits = {
                DEFINITIONS = {
                    { id = "sibling", relationshipKind = "sibling" },
                },
            }
            PNC.Identity = {}
            PNC.Registry = {
                Get = function() return nil end,
            }
            PNC.Persistence = { CoreProvider = CoreProvider }
            PNC.StartingCompanions = {
                ENRICHMENT_VERSION = 2,
                RELATIONSHIP_KEY_VERSION = 1,
                RETRY_DELAY_MS = 2000,
                NextRetryAt = {},
            }
            PNC.StartingCompanionServiceInternal = {
                NowMs = function() return 1000 end,
                HasCanonicalAssignment = function() return false end,
            }
            PNC.PlayerCharacters = {
                GetRegistryRecord = function()
                    return {
                        uuid = "char_test",
                        startingCompanions = {
                            resolved = true,
                            grants = {
                                sibling = {
                                    status = "granted",
                                    traitID = "sibling",
                                    relationshipKind = "sibling",
                                    npcID = retiredID,
                                    enrichmentVersion = 2,
                                },
                            },
                        },
                    }
                end,
            }
            PNC.PlayerCharacterTypes = {
                NormalizeStartingCompanionState = function(s) return s end,
            }
            PNC.API = {
                Spawn = function()
                    spawnCalls = spawnCalls + 1
                    return nil, "should_not_spawn"
                end,
            }

            local Starting = require("PNC/Companions/StartingCompanionService/PNC_StartingCompanionService_Ensure")
            require("PNC/Companions/StartingCompanionService/PNC_StartingCompanionService_Grant")

            local ok, reason = Starting.Ensure({ id = "player1" }, "char_test", 1000, {})
            assert(ok == false and reason == "granted",
                "Ensure should report no work needed for retired companion, got: " .. tostring(ok) .. "," .. tostring(reason))
            assert(spawnCalls == 0, "Ensure must not attempt to respawn a retired companion")

            local state = PNC.PlayerCharacters.GetRegistryRecord("char_test").startingCompanions
            local oneOk, oneReason = PNC.StartingCompanionServiceInternal.EnsureOne(
                { id = "player1" },
                { uuid = "char_test" },
                state,
                { id = "sibling", relationshipKind = "sibling" },
                1,
                1000,
                {}
            )
            assert(oneOk == true and oneReason == "companion_retired",
                "EnsureOne must return true, companion_retired for retired companion, got: "
                .. tostring(oneOk) .. "," .. tostring(oneReason))
            assert(spawnCalls == 0, "EnsureOne must not attempt to respawn a retired companion")
        end

        -- 3. RoamingSeat_Tick must preempt when NPC is incapacitated
        do
            resetAll()
            local stoppedReason = nil
            PsychopatzCore = {
                RuntimeRole = { AllowsServerCode = function() return true end },
            }
            PNC = {
                ActorControl = { IsPuppetOwned = function() return false end },
                Health = { IsIncapacitated = function(rec) return rec.health and rec.health.incapacitated == true end },
                AutonomyExecutors = {
                    RoamingSeat = {
                        Internal = {
                            facilityJobs = function() return {} end,
                            currentTime = function(v) return v or 1000 end,
                            distanceTo = function() return 5 end,
                            isSeatOrder = function() return true end,
                            stop = function(_, _, reason) stoppedReason = reason end,
                        },
                    },
                },
            }
            require("PNC/Tasking/Autonomy/Executors/PNC_AutonomyExecutor_RoamingSeat_Tick")
            local RoamingSeat = PNC.AutonomyExecutors.RoamingSeat
            local rec = {
                id = "npc_incap",
                alive = true,
                health = { incapacitated = true },
                runtime = { roamingSeat = { seatUntil = 99999 } },
            }
            local zombie = { isOnFire = function() return false end }
            local handled = RoamingSeat.Tick(rec, zombie, 1000)
            assert(handled == true, "RoamingSeat.Tick should preempt incapacitated NPC")
            assert(stoppedReason == "roaming_seat_preempted",
                "expected roaming_seat_preempted, got: " .. tostring(stoppedReason))
        end

        print("pnc_convo_grammar_and_retired_companion_smoke OK")
    end)

    T.test("convo_ui_projection", function()
        -- uses shared kernel T
        local suggestions = dofile(
            T.path("ProjectHoomans", "common_lua", "PNC/")
                .. "ConvoEngine/UI/Dialogue/"
                .. "CompanionCheckIn.lua"
        )

        local expected = {
            "question.needs",
            "question.health",
            "question.gossip",
        }

        assert(type(suggestions) == "table", "Hoomans ConvoEngine UI projection did not return a table")
        assert(#suggestions == #expected, "Hoomans companion check-in offer count changed")
        for index, expectedID in ipairs(expected) do
            local row = suggestions[index]
            assert(row.id == expectedID, "Hoomans ConvoEngine UI projection reordered " .. expectedID)
            assert(row.patternID and row.patternID ~= "", "ConvoEngine offer lost its semantic pattern reference")
            assert(row.labelKey and row.utteranceKey, "Core did not generate UI translation keys")
            assert(row.labelFallback and row.utteranceFallback, "ConvoEngine offer lost EN fallback data")
            assert(row.display == nil, "ConvoEngine offer must not embed multi-locale display data")
        end

        local needs = suggestions[1]
        assert(needs.dialogueFollowUp == "NEEDS_QUANTITY", "Needs follow-up metadata changed")
        assert(needs.hubID == "whats_up", "Needs hub metadata changed")

        local health = suggestions[2]
        assert(health.target == "SELF", "Health target lost its typed semantic target")
        assert(health.slots and health.slots.attribute == "health_state", "Health slot binding changed")
        assert(health.extensions and health.extensions.topic == "medical", "Health extension metadata changed")

        local gossip = suggestions[3]
        assert(gossip.hubOnly == true, "Gossip hub-only constraint changed")
        assert(gossip.hubRequiresSafeGossip == true, "Gossip safety constraint changed")

        print("pnc_convo_ui_projection_smoke: PASS")
    end)

    T.test("core_semantic_adopter", function()
        -- Smoke test for Project Hoomans additive semantic pack and action provider adoption.
        -- Verifies:
        -- 1. pack.projecthoomans.social_core registers into PsychopatzCore Semantics.
        -- 2. Capability isolation: DT-only actor never receives Hoomans actions (Follow, Camp, Guard, etc.).
        -- 3. Hoomans companion actor receives Hoomans actions according to its capabilities.
        -- 4. Dialogue block resolution through Core Semantics fallback.
        -- uses shared kernel T
        T.addPackagePaths()

        -- Set up minimal Lua environment
        local CORE_ROOT = "/home/psychopatz/Zomboid/Workshop/psychopatzCore/Contents/mods/PsychopatzCore/common/media/lua/shared/"
        package.path = CORE_ROOT .. "?.lua;" .. package.path

        local DT_ROOT = "/home/psychopatz/Zomboid/Workshop/DynamicTrading/Contents/mods/DTCommon/" .. T.runtime("ProjectHoomans") .. "/media/lua/shared/"
        package.path = DT_ROOT .. "?.lua;" .. package.path

        local HOOMANS_ROOT = "/home/psychopatz/Zomboid/Workshop/ProjectHoomans/Contents/mods/ProjectHoomans/" .. T.runtime("ProjectHoomans") .. "/media/lua/shared/"
        package.path = HOOMANS_ROOT .. "?.lua;" .. package.path

        -- Load Core Semantics
        require "PsychopatzCore/Actors/PsychopatzSocial"
        require "PsychopatzCore/ConvoEngine/DialogueFlow"
        require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticPackRegistry"
        require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic"

        -- Load DT Semantic Pack
        require "DTCommon/DTCommon_SemanticPack"

        -- Load Hoomans Conversation Selector and Pack
        PNC = PNC or {}
        PNC.Conversation = PNC.Conversation or {}
        PsychopatzCore = PsychopatzCore or {}
        PsychopatzCore.Conversation = PsychopatzCore.Conversation or {}
        PsychopatzCore.Conversation.Registry = {
            SCHEMA_VERSION = 1,
            ListBlocks = function(filter) return {} end,
            GetCategory = function(id) return nil end,
        }
        PNC.Conversation.Rules = {
            MatchesAudience = function() return true end,
            CheckRepeat = function() return true end,
            EvaluateAll = function() return true end,
        }

        require "PNC/Conversation/Blocks/PNC_ConversationSelector"
        require "PNC/ConvoEngine/PNC_CoreSemanticPack"

        local CoreSemantics = PsychopatzCore.ConvoEngine.NLU
        local HoomansPack = PNC.ConvoEngine.CoreSemanticPack

        -- 1. Verify pack registration
        T.truthy(HoomansPack, "Hoomans semantic pack module loaded")
        local ok, err = HoomansPack.Register(PsychopatzCore)
        T.truthy(ok, "Hoomans pack registered: " .. tostring(err))

        local pack = CoreSemantics.GetPack("pack.projecthoomans.social_core")
        T.truthy(pack, "pack.projecthoomans.social_core retrieved from Core")
        T.equal(pack.id, "pack.projecthoomans.social_core", "id matches")

        -- 2. Capability Isolation: DT-Only Actor
        -- A trader with only dynamictrading capabilities
        local dtContext = {
            actorID = "dt_trader_bob",
            capabilities = {
                ["DT.trade"] = true,
                ["DT.merchant"] = true,
            },
            traderRole = "merchant",
            isCompanion = false,
            relationship = { approval = 50, familiarity = 40 },
        }

        local dtActions = CoreSemantics.CollectActions(dtContext)
        T.truthy(#dtActions > 0, "DT actor has collected actions")

        -- Check that ZERO Hoomans actions leaked into DT actor
        for _, action in ipairs(dtActions) do
            T.falsy(string.find(action.id, "hoomans.", 1, true),
                "DT actor must not receive Hoomans action: " .. tostring(action.id))
            T.falsy(action.id == "hoomans.command.follow", "DT cannot follow")
            T.falsy(action.id == "hoomans.command.camp", "DT cannot camp")
            T.falsy(action.id == "hoomans.inventory.inspect", "DT cannot inspect inventory")
        end

        -- Verify DT trade action is present
        local hasTrade = false
        for _, action in ipairs(dtActions) do
            if action.id == "DT.trade" then
                hasTrade = true
                break
            end
        end
        T.truthy(hasTrade, "DT actor has trade action")

        -- 3. Hoomans Companion Actor
        local companionContext = {
            actorID = "hoomans_npc_alice",
            capabilities = {
                ["hoomans.companion"] = true,
                ["hoomans.command"] = true,
                ["hoomans.inventory"] = true,
                ["hoomans.social"] = true,
            },
            isCompanion = true,
            relationship = { approval = 60, familiarity = 70 },
        }

        local companionActions = CoreSemantics.CollectActions(companionContext)
        T.truthy(#companionActions > 0, "Companion actor has collected actions")

        local hasFollow = false
        local hasCamp = false
        local hasInspect = false
        local hasTradeOnCompanion = false

        for _, action in ipairs(companionActions) do
            if action.id == "hoomans.command.follow" then hasFollow = true end
            if action.id == "hoomans.command.camp" then hasCamp = true end
            if action.id == "hoomans.inventory.inspect" then hasInspect = true end
            if action.id == "DT.trade" then
                hasTradeOnCompanion = true
            end
        end

        T.truthy(hasFollow, "Companion has follow action")
        T.truthy(hasCamp, "Companion has camp action")
        T.truthy(hasInspect, "Companion has inventory inspect action")
        T.falsy(hasTradeOnCompanion, "Companion without DT capability does not have trade action")

        -- 4. Dialogue Block Selection through Selector fallback to Core
        local selectorContext = {
            relationship = { approval = 40 },
        }
        local selectedBlock, meta = PNC.Conversation.Selector.SelectBlock("WELLBEING", selectorContext)
        T.truthy(selectedBlock, "Dialogue block selected for WELLBEING via Core fallback")
        T.equal(selectedBlock.id, "hoomans_block_wellbeing_good", "Correct block chosen based on approval >= 20")
        T.equal(meta.source, "PsychopatzCore.ConvoEngine.NLU", "Source provenance is PsychopatzCore.ConvoEngine.NLU")

        -- Verify gate enforcement: negative approval cannot select wellbeing_good
        local hostileContext = {
            relationship = { approval = -50 },
        }
        local hostileBlock = PNC.Conversation.Selector.SelectBlock("WELLBEING", hostileContext)
        T.falsy(hostileBlock, "Approval -50 is rejected by gates (no block eligible)")

        local neutralContext = {
            relationship = { approval = 0 },
        }
        local neutralBlock = PNC.Conversation.Selector.SelectBlock("WELLBEING", neutralContext)
        T.truthy(neutralBlock, "Approval 0 selects wellbeing_neutral")
        T.equal(neutralBlock.id, "hoomans_block_wellbeing_neutral")

        -- 5. Concept & Parser verification
        T.truthy(CoreSemantics.Registry.GetConcept("hoomans.concept.companion"), "Concept companion registered")
        T.truthy(CoreSemantics.Registry.GetConcept("hoomans.concept.wellbeing"), "Concept wellbeing registered")

        local parseFollow = CoreSemantics.Parse("follow me", { capabilities = { ["hoomans.social"] = true } })
        T.truthy(parseFollow, "Parses 'follow me'")
        T.equal(parseFollow.intent, "COMMAND", "Follow me intent is COMMAND")

        local parseRecruit = CoreSemantics.Parse("join me", { capabilities = { ["hoomans.social"] = true } })
        T.truthy(parseRecruit, "Parses 'join me'")
        T.equal(parseRecruit.intent, "RECRUIT", "Join me intent is RECRUIT")

        local parseWellbeing = CoreSemantics.Parse("how are you", { capabilities = { ["hoomans.social"] = true } })
        T.truthy(parseWellbeing, "Parses 'how are you'")
        T.equal(parseWellbeing.intent, "ASK_WELLBEING", "How are you intent is ASK_WELLBEING")

        -- The world composition loads both the action catalog and the shared pack.
        require "PNC/ConvoEngine/PNC_SemanticCatalog"
        T.truthy(HoomansPack.Register(PsychopatzCore), "Shared pack can reload after the catalog")
        local commandContext = { capabilities = { ["hoomans.social"] = true } }
        for _, text in ipairs({ "lets camp here", "Let's camp here.", "make camp", "rest here" }) do
            local parsed = CoreSemantics.Parser.ParseCandidates(text, commandContext)
            local ir = parsed.selected and parsed.selected.ir
            T.equal(ir and ir.action, "CAMP", text .. " resolves to the camp command")
            T.equal(ir and ir.target and ir.target.scope, "here", text .. " keeps local camp scope")
        end
    end)

    T.test("indoor_camp_window_and_room_intent", function()
        -- uses shared kernel T
        local SHARED = T.path("ProjectHoomans", "shared", "PNC/Core/Pathing/")
        local SERVER = T.path("ProjectHoomans", "server", "PNC/World/")

        function isClient() return false end
        function isServer() return true end

        PNC = {
            Const = {},
            Core = {
                Now = function() return 10000 end,
                LogInfo = function() end,
                LogWarn = function() end,
            },
        }

        T.load(SHARED .. "PNC_TraversalQuery.lua")

        -- 1. Indoor NPC moving to an indoor goal MUST NOT climb out an exterior window
        local extWindow = { id = "ext_win", smashWindow = function() end, isGlassRemoved = function() return false end }
        local function mkSq(x, y, z, outside, winTo)
            return {
                getX = function() return x end,
                getY = function() return y end,
                getZ = function() return z end,
                isOutside = function() return outside == true end,
                isSolid = function() return false end,
                isSolidTrans = function() return false end,
                isFree = function() return true end,
                getDoorTo = function() return nil end,
                getWindowTo = function(_, other) return winTo and winTo(other) or nil end,
            }
        end

        local sqIndoorFrom = mkSq(10, 10, 0, false, function(o) return o:getX() == 11 and extWindow or nil end)
        local sqOutsideLawn = mkSq(11, 10, 0, true)
        local sqIndoorGoal = mkSq(14, 10, 0, false)
        local sqOutsideGoal = mkSq(14, 12, 0, true)

        local cell = {
            getGridSquare = function(_, x, y)
                if x == 10 and y == 10 then return sqIndoorFrom end
                if x == 11 and y == 10 then return sqOutsideLawn end
                if x == 14 and y == 10 then return sqIndoorGoal end
                if x == 14 and y == 12 then return sqOutsideGoal end
                return nil
            end,
        }
        local actor = { getX = function() return 10.5 end, getY = function() return 10.5 end, getZ = function() return 0 end }

        local blockedExit = PNC.TraversalQuery.FindPassageToward(actor, 14.5, 10.5, 0, cell)
        T.equal(blockedExit, nil, "indoor actor with indoor goal never climbs out an exterior window")

        local allowedExit = PNC.TraversalQuery.FindPassageToward(actor, 14.5, 12.5, 0, cell)
        T.truthy(allowedExit and allowedExit.object.id == "ext_win", "indoor actor with outdoor goal can still exit through window")

        -- 2. Unified CampZoneService.ResolveActivityRoom (eat->kitchen, sleep->bedroom, chitchat->living, drink->water)
        PNC.CampZoneService = {
            Internal = {
                number = function(v, fb) return tonumber(v) or fb end,
                siteDistanceSq = function(a, b)
                    local dx = (a.x or 0) - (b.x or 0)
                    local dy = (a.y or 0) - (b.y or 0)
                    return dx * dx + dy * dy
                end,
            },
        }
        T.load(SERVER .. "PNC_CampZoneService_Assignment.lua")

        local buildingDir = {
            rootSite = { siteID = "hall", x = 10, y = 10, z = 0 },
            zones = {
                { siteID = "room_kitchen", roomType = "KITCHEN", x = 12, y = 10, z = 0, capabilities = { food = true, water = true, social = true } },
                { siteID = "room_bedroom", roomType = "BEDROOM", x = 14, y = 10, z = 0, capabilities = { sleep = true } },
                { siteID = "room_living", roomType = "LIVING_ROOM", x = 11, y = 12, z = 0, capabilities = { social = true, seating = true } },
            },
        }

        -- Preserves one-by-one camp entry loop: does not trigger while queued/moving
        local queuedNpc = { id = "c1", orderSpec = { placementState = "queued" } }
        local qRoom, qReason = PNC.CampZoneService.ResolveActivityRoom(queuedNpc, "eat", { directory = buildingDir })
        T.equal(qRoom, nil, "does not interrupt queued camp room entry")
        T.equal(qReason, "camp_entry_in_progress", "reports camp_entry_in_progress")

        -- Settled neutral or camping colonist routes by activity intent inside the same building
        local settledNpc = { id = "n1", orderSpec = { placementState = "arrived" } }
        local eatRoom = PNC.CampZoneService.ResolveActivityRoom(settledNpc, "eat", { directory = buildingDir })
        local sleepRoom = PNC.CampZoneService.ResolveActivityRoom(settledNpc, "sleep", { directory = buildingDir })
        local chatRoom = PNC.CampZoneService.ResolveActivityRoom(settledNpc, "chitchat", { directory = buildingDir })
        local drinkRoom = PNC.CampZoneService.ResolveActivityRoom(settledNpc, "drink", { directory = buildingDir })

        T.equal(eatRoom.siteID, "room_kitchen", "eating routes to kitchen")
        T.equal(sleepRoom.siteID, "room_bedroom", "sleeping routes to bedroom")
        T.equal(chatRoom.siteID, "room_living", "chitchat/relax routes to living room")
        T.equal(drinkRoom.siteID, "room_kitchen", "drinking routes to room with live clean water faucet")

        -- After water shutoff (no room has capabilities.water == true), drinking cleanly returns nil
        buildingDir.zones[1].capabilities.water = false
        local dryRoom, dryReason = PNC.CampZoneService.ResolveActivityRoom(settledNpc, "drink", { directory = buildingDir })
        T.equal(dryRoom, nil, "does not send NPC to dry faucet when building has no water")
        T.equal(dryReason, "no_water_in_building", "reports no_water_in_building")
    end)

    T.test("injury_clause_realization", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local coreRepository = os.getenv("PZ_TEST_CORE_REPOSITORY") or "../psychopatzCore"
        package.path = coreRepository .. "/tools/semantic_harness/lua/?.lua;" .. package.path
        local Protocol = require "Protocol"

        local relativeCatalog = "media/translation/TL/Conversation/Text/convo/ConvoEngine_realization.json"
        local localizations = {
            PsychopatzCore = Protocol.decode(T.read("PsychopatzCore", "common_mod", relativeCatalog)),
            ProjectHoomans = Protocol.decode(T.read("ProjectHoomans", "common_mod", relativeCatalog)),
        }
        CustomTranslationManager = {
            get = function(owner, _, key) return localizations[owner] and localizations[owner][key] end,
        }

        local Composition = require "PNC/ConvoEngine/PNC_SemanticCombatTargetCallouts_WoundComposition"
        local profile = {
            totalWoundCount = 1,
            selectedWound = {
                bodyPart = "UpperLeg_R", bodyRegion = "lower_limb", bandaged = true,
                locomotionImpaired = true, functionalImpairment = "limb_mobility",
            },
        }

        local en = assert(Composition.Realize(profile, { locale = "EN" }))
        T.equal(en.text, "My thigh is bandaged, but it's slowing me down.", "EN composition uses truthful clauses")
        T.equal(en.relations[1].relation, "CONTRAST")
        T.equal(en.clauses[2].referenceMode, "reference")
        T.equal(en.clauses[2].refersTo.id, "UpperLeg_R")

        local tl = assert(Composition.Realize(profile, { locale = "TL" }))
        T.equal(tl.text, "May benda ang hita ko, pero bumabagal pa rin ang kilos ko dahil dito.", "TL uses its own grammar and lexemes")

        profile.selectedWound.bandageDirty = true
        profile.totalWoundCount = 2
        local multiple = assert(Composition.Realize(profile, { locale = "EN" }))
        T.contains(multiple.text, "the injury on my thigh", "ambiguous reference uses an explicit noun")
        T.equal(multiple.clauses[1].modifiers[1], "DRESSING_DIRTY")
        T.equal(multiple.clauses[2].diagnostic, "REFERENCE_AMBIGUOUS")
        T.equal(multiple.clauses[2].referenceMode, "explicit")

        profile.selectedWound.functionalImpairment = "none"
        T.falsy(Composition.Realize(profile, { locale = "EN" }), "the plan cannot claim mobility loss based on severity alone")
        profile.selectedWound.functionalImpairment = "limb_mobility"
        profile.selectedWound.bandaged = false
        T.falsy(Composition.Realize(profile, { locale = "EN" }), "other wound treatment cannot authorize a dressing claim")

        local treatmentWound = {
            bodyPart = "ForeArm_L", bandaged = true, bandageType = "Base.AlcoholRippedSheets",
            sterileDressing = true,
        }
        local treated = { totalWoundCount = 1, selectedWound = treatmentWound }
        local self = assert(Composition.Realize(treated, { locale = "EN" }))
        T.contains(self.text, "a sterilized strip of cloth")
        T.equal(self.clauses[1].claims[2], "COMBAT_TREATMENT_STERILE_RAG")
        local observed = assert(Composition.Realize(treated, { locale = "TL", observed = true }))
        T.contains(observed.text, "piraso ng tela")
        T.falsy(string.find(observed.text, "isterilisado", 1, true), "sterility is not visible")
        local disclosed = assert(Composition.Realize(treated, { locale = "TL", observed = true, treatmentKnown = true }))
        T.contains(disclosed.text, "isterilisadong piraso ng tela")
        T.contains(disclosed.text, "tinakpan mo", "observer perspective survives disclosure")

        PNC.NPCWounds = {}
        require "PNC/Core/Health/PNC_NPCWounds/PNC_NPCWounds_TruthValidation"
        local check = PNC.NPCWounds.ValidateInjuryClaims
        T.truthy(check(self, treated, "experienced"))
        local accepted, mismatch = check(self, treated, "inferred")
        T.falsy(accepted)
        T.equal(mismatch, "TREATMENT_REALIZATION_MISMATCH")
        T.truthy(check(observed, treated, "inferred"))

        treatmentWound.bandageDirty = true
        treatmentWound.spentBandageType = "Base.RippedSheetsDirty"
        local dirty = assert(Composition.Realize(treated, { locale = "EN", observed = true }))
        T.contains(dirty.text, "looks dirty")
        T.equal(dirty.clauses[1].claims[2], "COMBAT_TREATMENT_RAG")
        T.falsy(check(self, treated, "experienced"), "a spent dressing cannot be described as sterile")
        T.truthy(check(dirty, treated, "inferred"))

        treatmentWound.bandaged, treatmentWound.splinted, treatmentWound.splintItem = false, true, "Base.Plank"
        local splint = assert(Composition.Realize(treated, { locale = "EN", observed = true }))
        T.contains(splint.text, "a plank for a splint")
        T.truthy(check(splint, treated, "inferred"))
        treatmentWound.splinted = false
        T.falsy(check(splint, treated, "inferred"), "a stored item does not imply an applied splint")
        treatmentWound.bandaged, treatmentWound.bandageDirty, treatmentWound.virtualDressing = true, false, true
        T.falsy(Composition.Realize(treated, { locale = "EN" }), "a virtual dressing contributes no material")

        local ClausePlan = require "PsychopatzCore/ConvoEngine/ClausePlan"
        local plan, reason = ClausePlan.Normalize({ clauses = {
            { strategy = "FIRST" }, { strategy = "SECOND", relation = "but" },
        } })
        T.falsy(plan)
        T.equal(reason, "relation_invalid", "logical relations must be semantic IDs")
    end)

    T.test("injury_realization_truth", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PNC = { NPCWounds = {} }
        local Wounds = require "PNC/Core/Health/PNC_NPCWounds/PNC_NPCWounds_TruthValidation"
        local profile = {
            treatmentState = "splinted",
            selectedWound = {
                bodyPart = "UpperLeg_R", bandaged = true, splinted = false,
                stitched = false, haveGlass = false, haveBullet = false,
                functionalImpairment = "none", knoxExposure = "possible",
            },
            physiology = { feverBand = "none" },
        }

        for _, row in ipairs({
            { "My thigh is splinted.", "TREATMENT_REALIZATION_MISMATCH" },
            { "My thigh was stitched.", "TREATMENT_REALIZATION_MISMATCH" },
            { "There's glass in my thigh.", "TREATMENT_REALIZATION_MISMATCH" },
            { "There's a bullet lodged in my thigh.", "TREATMENT_REALIZATION_MISMATCH" },
            { "I can't run.", "FUNCTION_REALIZATION_MISMATCH" },
            { "I'm feverish.", "INFECTION_REALIZATION_MISMATCH" },
            { "I'm turning.", "INFECTION_REALIZATION_MISMATCH" },
        }) do
            local ok, violations = Wounds.ValidateRealizationAgainstSelectedWound(row[1], profile)
            T.falsy(ok, row[1])
            T.equal(violations[1].code, row[2], row[1])
        end
        T.truthy(Wounds.ValidateRealizationAgainstSelectedWound("My thigh is bandaged.", profile))
        profile.selectedWound.bandaged = false
        T.falsy(Wounds.ValidateRealizationAgainstSelectedWound("My thigh is wrapped.", profile))
        T.truthy(Wounds.ValidateRealizationAgainstSelectedWound("Help me wrap it.", profile), "a request does not claim treatment completed")

        local ok, reason = Wounds.ValidateInjuryClaims({ clauses = { { claims = { "splinted" } } } }, profile)
        T.falsy(ok, "typed treatment claim cannot borrow whole-body splint summary")
        T.equal(reason, "TREATMENT_REALIZATION_MISMATCH")
        ok, reason = Wounds.ValidateInjuryClaims({ clauses = {
            { diagnostic = "REFERENCE_AMBIGUOUS", referenceMode = "reference", claims = {} },
        } }, profile)
        T.falsy(ok)
        T.equal(reason, "REFERENCE_AMBIGUOUS")
        T.truthy(Wounds.ValidateInjuryClaims({ clauses = {
            { diagnostic = "REFERENCE_AMBIGUOUS", referenceMode = "explicit", claims = {} },
        } }, profile), "explicit fallback resolves the reference")
        ok, reason = Wounds.ValidateInjuryClaims({ relations = {
            { relation = "CONTRAST", realizedRelation = "ADD" },
        } }, profile)
        T.falsy(ok)
        T.equal(reason, "CONNECTOR_RELATION_MISMATCH")
    end)

    T.test("leader_loss_semantic", function()
        -- Semantic leader-loss speech and load-order regression.
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "client" },
            { "ProjectHoomans", "common_lua" },
            { "PsychopatzCore", "common" },
        })

        -- ---------------------------------------------------------------------------
        -- Runtime surface for the server-only leader-loss module.
        -- ---------------------------------------------------------------------------

        PsychopatzCore = PsychopatzCore or {}
        PsychopatzCore.RuntimeRole = { AllowsServerCode = function() return true end }
        PsychopatzCore.Conversation = PsychopatzCore.Conversation or {}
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
        local Resolver = require "PNC/Core/Social/PNC_SemanticSocialContext"
        local Const = PNC.ConvoEngine.SocialContextConstants

        local now = 9000

        PNC = PNC or {}
        PNC.Const = { ZOMBIE_TARGET_RADIUS = 12 }
        PNC.Core = {
            Now = function() return now end,
        }
        PNC.Perception = { CanSeeWorldObject = function() return true end }

        local sent = {}
        local function clearSent()
            local i
            for i = #sent, 1, -1 do sent[i] = nil end
        end
        PNC.Network = {
            SendConversationRelationshipForNPC = function(player, npcID, reason, ctx)
                sent[#sent + 1] = {
                    player = player,
                    npcID = npcID,
                    reason = reason,
                    context = ctx.ambientFlavor and ctx.ambientFlavor.context or {},
                    packet = ctx.ambientFlavor,
                }
                return true
            end,
        }

        local players = {}
        local function setPlayers(list)
            local i
            for i = #players, 1, -1 do players[i] = nil end
            for i = 1, #(list or {}) do players[i] = list[i] end
        end
        PNC.Core.ForEachPlayer = function(callback)
            local i
            for i = 1, #players do callback(players[i]) end
        end

        local records = {}
        PNC.Registry = {
            Get = function(id) return records[tostring(id)] end,
        }

        PNC.SocialEventHooks = PNC.SocialEventHooks or {}
        PNC.SocialEventHooksInternal = PNC.SocialEventHooksInternal or {}
        PNC.SocialEventHooks.ResolvePlayerKey = function(player)
            return player and player.key or nil
        end

        -- Visibility gate: mirrors the real signature so the emitter's reuse path is
        -- exercised rather than the raw-distance fallback.
        local hidden = {}
        PNC.SocialMeeting = {
            CanPlayerMeetNPC = function(player, record)
                return hidden[record] ~= true, "visible"
            end,
        }

        local Hooks = dofile("Contents/mods/ProjectHoomans/" .. T.runtime("ProjectHoomans") .. "/media/lua/server/"
            .. "PNC/Social/SocialEventHooks/PNC_SocialEventHooks_LeaderLoss.lua")

        local function semanticResult(eventID, context)
            context = context or {}
            context.eventType = "witnessed_leader_death"
            context.eventRef = eventID
            context.eventID = eventID
            return Reactions.Resolve({
                eventType = "witnessed_leader_death",
                eventID = eventID,
                npcID = "npc-leader-test",
                act = "REACT",
                context = context,
            })
        end

        local function reset()
            clearSent()
            setPlayers({})
            records = {}
            hidden = {}
            now = 9000
            PNC.SocialEventHooksInternal.LeaderLossDebugReset()
        end

        local function player(key, x, y)
            return {
                key = key,
                getX = function() return x or 0 end,
                getY = function() return y or 0 end,
                getZ = function() return 0 end,
                getUsername = function() return key end,
            }
        end

        local function npc(id, x, y, relationship)
            local record = {
                id = id,
                alive = true,
                x = x or 0,
                y = y or 0,
                z = 0,
                social = { relationships = relationship or {} },
            }
            records[id] = record
            return record
        end

        -- A faction double shaped like the real one.
        local function faction(id, memberIDs, name, leaderNPCID)
            return {
                id = id,
                name = name or "the group",
                memberIDs = memberIDs or {},
                leaderNPCID = leaderNPCID,
            }
        end

        -- ---------------------------------------------------------------------------
        -- 1. Devoted follower, an NPC is promoted to lead the mobile group.
        -- ---------------------------------------------------------------------------

        reset()
        local leaderKey = "player-owner"
        records[leaderKey] = { id = leaderKey, displayName = "Mara" }
        local mate = npc("npc-mate", 1, 1, {
            [leaderKey] = { state = "lover", category = "lover", approval = 60 },
        })
        local other = npc("npc-other", 2, 2, {
            [leaderKey] = { state = "neutral", category = "neutral", approval = 2 },
        })
        setPlayers({ player("listener", 1, 1) })
        local f1 = faction("F1", {
            ["npc-mate"] = true, ["npc-other"] = true,
        }, "Mara's people", "npc-mate")

        local ok, reason = Hooks.OnLeaderLost(
            f1, leaderKey, Const.Succession.PROMOTED, "npc-mate")
        T.truthy(ok, "the leader loss emits for the survivors")
        T.equal(reason, "emitted", "the emit reports delivery")
        T.truthy(#sent >= 1 and #sent <= 3, "a bounded number of mourners speaks")
        T.equal(sent[1].npcID, "npc-mate",
            "the most affected NPC speaks first")
        T.equal(sent[1].context.leaderGrief, Const.Grief.DEVOTED,
            "a lover's death is classed as devoted grief")
        T.equal(sent[1].context.leaderSuccession, Const.Succession.PROMOTED,
            "the promoted succession is carried into the context")
        T.equal(sent[1].context.leaderName, "Mara",
            "the dead leader's name is resolved for the line")
        T.equal(sent[1].context.successorName, "npc-mate",
            "the successor's name is resolved for the line")
        T.equal(sent[1].packet.family, Const.LEADER_DEATH_FAMILY,
            "the line uses the leader-loss family")
        T.equal(sent[1].packet.realizationFamily, "semantic.leader_loss.reaction",
            "the line carries the selected semantic leader-loss pool")
        T.truthy(sent[1].packet.semanticOwned,
            "leader-loss speech is explicitly semantic-owned")
        T.equal(sent[1].packet.eventType, "witnessed_leader_death",
            "leader-loss semantic event type is not the legacy Flavor selector")
        T.truthy(sent[1].packet.text,
            "leader-loss packet carries selected semantic text")
        T.truthy(sent[1].packet.responsePlanID,
            "leader-loss packet carries response-plan provenance")
        T.truthy(sent[1].packet.semanticEventFacts,
            "leader-loss packet carries bounded authoritative event facts")

        -- The several mourners share one flavor family, so the family cooldown must
        -- be open or the client queue would admit only the first voice.
        T.equal(sent[1].packet.cooldowns.familyMs, 0,
            "the leader-loss family cooldown is open so every mourner can be admitted")
        T.equal(sent[1].packet.cooldowns.ambientMs, 0,
            "the ambient cadence is open so sibling mourners are not discarded")
        T.truthy((sent[1].packet.cooldowns.speakerMs or 0) > 0,
            "a per-speaker cooldown still stops one NPC repeating")

        local text = semanticResult("leader-loss:s1", sent[1].context).fallback
        T.truthy(text and text ~= "", "the devoted lane resolves to authored text")
        T.falsy(string.find(text, "{leaderName}", 1, true),
            "the leader name token is substituted")
        T.falsy(string.find(text, "{successorName}", 1, true),
            "the successor name token is substituted")

        -- ---------------------------------------------------------------------------
        -- 2. Bounded speakers: many survivors, only a few voices.
        -- ---------------------------------------------------------------------------

        reset()
        records["player-owner"] = { id = "player-owner", displayName = "Mara" }
        local ids = {}
        local i
        for i = 1, 10 do
            local id = "npc-" .. tostring(i)
            ids[id] = true
            npc(id, i, 0, {
                ["player-owner"] = { state = "neutral", category = "neutral", approval = 1 },
            })
        end
        setPlayers({ player("listener", 0, 0) })
        Hooks.OnLeaderLost(
            faction("F2", ids), "player-owner", Const.Succession.PROMOTED, "npc-1")
        T.truthy(#sent <= 3,
            "at most three mourners speak, got " .. tostring(#sent))
        T.truthy(#sent >= 1, "at least one mourner speaks")

        -- ---------------------------------------------------------------------------
        -- 3. Debounce: the same faction cannot replay the death scene.
        -- ---------------------------------------------------------------------------

        local before = #sent
        local okRepeat = Hooks.OnLeaderLost(
            faction("F2", ids), "player-owner", Const.Succession.PROMOTED, "npc-1")
        T.falsy(okRepeat, "a second leader loss for the same faction is suppressed")
        T.equal(#sent, before, "the debounce prevented duplicate lines")

        -- ---------------------------------------------------------------------------
        -- 4. A rival does not mourn; a colonist sounds functional.
        -- ---------------------------------------------------------------------------

        reset()
        records["player-owner"] = { id = "player-owner", displayName = "Mara" }
        local rival = npc("npc-rival", 1, 1, {
            ["player-owner"] = { state = "enemy", category = "enemy", approval = -50 },
        })
        setPlayers({ player("listener", 1, 1) })
        Hooks.OnLeaderLost(
            faction("F3", { ["npc-rival"] = true }),
            "player-owner", Const.Succession.PLAYER, nil)
        T.equal(#sent, 1, "the rival still speaks")
        T.equal(sent[1].context.leaderGrief, Const.Grief.DISSENT,
            "an enemy is classed as dissent, not mourning")
        local rivalText = semanticResult("leader-loss:s2", sent[1].context).fallback
        T.truthy(rivalText ~= nil, "the dissent lane resolves to text")

        reset()
        records["player-owner"] = { id = "player-owner", displayName = "Mara" }
        npc("npc-colonist", 1, 1, {
            ["player-owner"] = { state = "neutral", category = "neutral", approval = 1 },
        })
        setPlayers({ player("listener", 1, 1) })
        Hooks.OnLeaderLost(
            faction("F4", { ["npc-colonist"] = true }),
            "player-owner", Const.Succession.PLAYER, nil)
        T.equal(sent[1].context.leaderGrief, Const.Grief.COLONIST,
            "a plain faction member is classed as colonist grief")
        T.equal(sent[1].context.leaderSuccession, Const.Succession.PLAYER,
            "the surviving-player succession is carried into the context")

        -- ---------------------------------------------------------------------------
        -- 5. Guards and degradation.
        -- ---------------------------------------------------------------------------

        reset()
        T.falsy(Hooks.OnLeaderLost(nil, "p", "player"), "a nil faction is rejected")
        T.falsy(Hooks.OnLeaderLost(faction("F5", {}), nil, "player"),
            "a nil leader is rejected")
        T.equal(#sent, 0, "nothing is sent for invalid input")

        reset()
        records["player-owner"] = { id = "player-owner", displayName = "Mara" }
        npc("npc-alone", 1, 1, {})
        T.falsy(Hooks.OnLeaderLost(
            faction("F6", { ["npc-alone"] = true }), "player-owner", "player"),
            "an out-of-range listener hears nothing")
        T.equal(#sent, 0, "no packet without an audience")

        reset()
        records["player-owner"] = { id = "player-owner", displayName = "Mara" }
        for i = 1, 3 do npc("npc-x" .. tostring(i), i, 0, {}) end
        setPlayers({ player("listener", 0, 0) })
        local savedNetwork = PNC.Network.SendConversationRelationshipForNPC
        PNC.Network.SendConversationRelationshipForNPC = nil
        local degraded, degradedReason = Hooks.OnLeaderLost(
            faction("F7", { ["npc-x1"] = true, ["npc-x2"] = true, ["npc-x3"] = true }),
            "player-owner", "player")
        T.falsy(degraded, "a missing transport degrades gracefully")
        T.equal(degradedReason, "transport_unavailable",
            "the reason names the missing transport")
        PNC.Network.SendConversationRelationshipForNPC = savedNetwork

        -- ---------------------------------------------------------------------------
        -- 6. Every grief x succession lane resolves to authored text.
        -- ---------------------------------------------------------------------------

        local griefs = Const.AllGrief
        local successions = {
            Const.Succession.PROMOTED,
            Const.Succession.PLAYER,
            Const.Succession.NONE,
        }
        local gaps = {}
        local g
        local s
        local checked = 0
        for g = 1, #griefs do
            for s = 1, #successions do
                local context = Resolver.BuildLeaderDeathContext({
                    relationshipState = "neutral",
                    sameFaction = true,
                    succession = successions[s],
                    successorName = "Rook",
                })
                -- Force the grief axis under test.
                context.leaderGrief = griefs[g]
                context.leaderName = "Mara"
                context.successorName = "Rook"
                local result = semanticResult(
                    "leader-loss:matrix:" .. tostring(g) .. ":" .. tostring(s),
                    context)
                checked = checked + 1
                if not result or not result.fallback or result.fallback == "" then
                    gaps[#gaps + 1] = griefs[g] .. "/" .. successions[s]
                else
                    T.falsy(string.find(result.fallback, "{leader", 1, true),
                        "no unresolved leader token in " .. griefs[g] .. "/"
                            .. successions[s])
                end
            end
        end
        T.equal(#gaps, 0, "every grief/succession lane resolves: "
            .. table.concat(gaps, ", "))
        T.equal(checked, #griefs * #successions,
            "the whole grief/succession matrix was exercised")

        -- ---------------------------------------------------------------------------
        -- 7. Grief classification matrix.
        -- ---------------------------------------------------------------------------

        T.equal(Resolver.ClassifyGrief({ relationshipState = "lover" }),
            Const.Grief.DEVOTED, "a lover is devoted")
        T.equal(Resolver.ClassifyGrief({ relationshipKind = "family" }),
            Const.Grief.DEVOTED, "family is devoted")
        T.equal(Resolver.ClassifyGrief({ relationshipState = "enemy" }),
            Const.Grief.DISSENT, "an enemy is dissent")
        T.equal(Resolver.ClassifyGrief({ relationshipTier = "warm" }),
            Const.Grief.CLOSE, "a warm relationship is close")
        T.equal(Resolver.ClassifyGrief({ sameFaction = true }),
            Const.Grief.COLONIST, "a faction member with no bond is colonist")
        T.equal(Resolver.ClassifyGrief({}),
            Const.Grief.DISTANT, "an unknown relationship is distant")

        -- ---------------------------------------------------------------------------
        -- 8. Load-order independence.
        --
        -- Both server modules must be loadable before the shared composition has
        -- populated PNC.ConvoEngine.SocialContext / SocialContextConstants. Reading those at module
        -- load time was a real bug: it broke any consumer that required the social
        -- hooks barrel earlier than the flavor resolver.
        -- ---------------------------------------------------------------------------

        local savedResolver = PNC.ConvoEngine.SocialContext
        local savedConstants = PNC.ConvoEngine.SocialContextConstants
        PNC.ConvoEngine.SocialContext = nil
        PNC.ConvoEngine.SocialContextConstants = nil

        local loadedEarly = pcall(dofile,
            "Contents/mods/ProjectHoomans/" .. T.runtime("ProjectHoomans") .. "/media/lua/server/PNC/Social/"
                .. "SocialEventHooks/PNC_SocialEventHooks_LeaderLoss.lua")
        T.truthy(loadedEarly, "the leader-loss module loads without the flavor layer")

        local loadedDownedEarly = pcall(dofile,
            "Contents/mods/ProjectHoomans/" .. T.runtime("ProjectHoomans") .. "/media/lua/server/PNC/Social/"
                .. "SocialEventHooks/PNC_SocialEventHooks_DownedDistress.lua")
        T.truthy(loadedDownedEarly, "the downed module loads without the flavor layer")

        -- With the flavor layer absent, the hooks must degrade, not error.
        records["player-owner"] = { id = "player-owner", displayName = "Mara" }
        npc("npc-early", 1, 1, {})
        setPlayers({ player("listener", 1, 1) })
        ok, reason = Hooks.OnLeaderLost(
            faction("F8", { ["npc-early"] = true }), "player-owner", "player")
        T.falsy(ok, "the leader-loss hook degrades without the flavor layer")
        T.equal(reason, "resolver_unavailable",
            "the degraded reason names the missing resolver")

        local earlyDowned = Hooks.OnIncapacitated(
            (function()
                local r = npc("npc-early-downed", 1, 1, {})
                r.health = { state = "incapacitated", current = 3, max = 30 }
                return r
            end)(), "damage")
        T.falsy(earlyDowned, "the downed hook degrades without the flavor layer")

        -- Restore so nothing else in the process sees a mutilated PNC.
        PNC.ConvoEngine.SocialContext = savedResolver
        PNC.ConvoEngine.SocialContextConstants = savedConstants
        PNC.SocialEventHooksInternal.LeaderLossDebugReset()
        PNC.SocialEventHooksInternal.IncapacitatedSpeechDebugReset()

        -- And the hooks work again once the layer is present.
        records["player-owner"] = { id = "player-owner", displayName = "Mara" }
        npc("npc-restored", 1, 1, {})
        setPlayers({ player("listener", 1, 1) })
        local restored, restoredReason = Hooks.OnLeaderLost(
            faction("F9", { ["npc-restored"] = true }), "player-owner", "player")
        T.truthy(restored, "the leader-loss hook recovers when the layer returns")
        T.equal(restoredReason, "emitted", "the recovered hook emits normally")

        return true
    end)

    T.test("lifecycle_semantic_projection", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local CoreActors = require "PsychopatzCore/Actors/PsychopatzActors"
        local Social = CoreActors.Social
        local SocialQuery = CoreActors.SocialQuery
        local GC = CoreActors.GC

        local worldHours = 300
        local nowMs = 5000
        getGameTime = function()
            return { getWorldAgeHours = function() return worldHours end }
        end
        Events = {
            OnInitGlobalModData = { Add = function() end },
            OnServerStarted = { Add = function() end },
            OnSave = { Add = function() end },
            EveryDays = { Add = function() end },
        }
        local modDataStore = {}
        ModData = {
            getOrCreate = function(k)
                modDataStore[k] = modDataStore[k] or {}
                return modDataStore[k]
            end,
            transmit = function() end,
        }
        isServer = function() return true end
        isClient = function() return false end

        local reg = CoreActors.NewRegistry()
        PsychopatzCore = PsychopatzCore or {}
        PsychopatzCore.Actors = CoreActors
        PsychopatzCore.Actors.DefaultRegistry = reg
        PsychopatzCore.RuntimeRole = { AllowsServerCode = function() return true end }

        local liveRecords = {}
        local deathMarkers = {}
        PNC = {
            Core = {
                Now = function() return nowMs end,
                IsAuthority = function() return true end,
                DeepCopy = function(v)
                    if type(v) ~= "table" then return v end
                    local out = {}
                    for k, val in pairs(v) do out[k] = PNC.Core.DeepCopy(val) end
                    return out
                end,
                Log = function() end,
                LogInfo = function() end,
                LogWarn = function() end,
            },
            Registry = {
                Data = liveRecords,
                DeathMarkers = deathMarkers,
                Get = function(id) return liveRecords[tostring(id or "")] end,
                List = function()
                    local out = {}
                    for _, v in pairs(liveRecords) do out[#out + 1] = v end
                    return out
                end,
            },
            PlayerContext = {
                Resolve = function()
                    return { characterUUID = "char_h4_hero" }
                end,
            },
            PlayerCharacters = {
                EnsureLoaded = function() end,
                Get = function(uuid) return PNC.PlayerCharacters.Registry.byUUID[uuid] end,
                Registry = {
                    byUUID = {
                        ["char_h4_hero"] = {
                            uuid = "char_h4_hero",
                            accountKey = "acc_h4",
                            status = "active",
                        },
                    },
                },
                GetEntityKey = function()
                    return "player:acc_h4:char_h4_hero"
                end,
                GetCharacterUUID = function()
                    return "char_h4_hero"
                end,
            },
            Relationships = {
                Get = function(npcID, targetKey)
                    local rec = liveRecords[tostring(npcID)]
                    return rec and rec.social and rec.social.relationships
                        and rec.social.relationships[targetKey] or nil
                end,
            },
            KnowledgeDescriptors = {
                Get = function(id) return { id = id, category = "identity", valueType = "string" } end,
            },
            KnowledgeRegistry = {
                EnsureLoaded = function() return { records = {} } end,
                Get = function() return nil end,
                GetState = function() return { schemaVersion = 1, byPlayer = {} } end,
            },
            KnowledgeProviders = {},
            KnowledgeResolvers = {},
            KnowledgeEvidenceSources = {},
        }

        local SHARED = T.path("ProjectHoomans", "shared", "PNC/Core/")
        T.load(SHARED .. "Relationships/PNC_RecruitmentPersonalityPolicy.lua")
        T.load(SHARED .. "Relationships/PNC_RelationshipGraph.lua")
        T.load(SHARED .. "Relationships/PNC_RelationshipPresentation.lua")
        T.load(SHARED .. "Persistence/PNC_Persistence_CoreSocial.lua")
        T.load(SHARED .. "Persistence/PNC_Persistence_CoreLifecycle.lua")
        require "PNC/Knowledge/NPCKnowledgeService/PNC_NPCKnowledgeService_Core"
        require "PNC/Knowledge/NPCKnowledgeService/PNC_NPCKnowledgeService_Normalization"
        require "PNC/Knowledge/NPCKnowledgeService/PNC_NPCKnowledgeService_Persistence"
        require "PNC/Knowledge/NPCKnowledgeService/PNC_NPCKnowledgeService_Resolution"
        require "PNC/Knowledge/NPCKnowledgeService/PNC_NPCKnowledgeService_PlayerSnapshots"

        PNC.Persistence.CoreLifecycle.EnsureGCProvider({ Actors = CoreActors })
        CoreActors.PlayerIdentity.RegisterIssuedIdentity("char_h4_hero", "acc_h4", {
            authority = "server",
            displayName = "Hero",
        })

        -- Create actors: Speaker Elena (LIVE), Deceased Named Owen (RETIRED), Purged Companion Quinn (FORGOTTEN)
        local elenaActor = assert(reg:Create({
            actorId = "npc:hoom:elena",
            ownerMod = "ProjectHoomans",
            identitySeed = "elena",
            identity = { displayName = "Elena Vance", role = "medic" },
        }))
        assert(reg:Create({
            actorId = "npc:hoom:owen",
            ownerMod = "ProjectHoomans",
            identitySeed = "owen",
            identity = { displayName = "Owen Marsh", role = "guard" },
        }))
        assert(reg:Create({
            actorId = "npc:hoom:quinn",
            ownerMod = "ProjectHoomans",
            identitySeed = "quinn",
            identity = { displayName = "Quinn Frost", role = "companion" },
        }))

        -- Verify H3: ToCoreSocial persists exclusively to memoryBank (zero rel.memories)
        local elenaHoomans = {
            id = "npc:hoom:elena",
            coreActorID = "npc:hoom:elena",
            displayName = "Elena Vance",
            alive = true,
            social = {
                revision = 2,
                personality = { sociability = 0.8 },
                relationships = {
                    ["player:acc_h4:char_h4_hero"] = {
                        target = "player:acc_h4:char_h4_hero",
                        approval = 45,
                        respect = 30,
                        familiarity = 50,
                        revision = 3,
                        memories = {
                            {
                                id = "mem:hoom:hero_heal",
                                type = "treated_wound",
                                retentionClass = "LONG",
                                refStrength = "WEAK",
                                salience = 70,
                                createdAt = worldHours - 2,
                            },
                        },
                    },
                    ["npc:hoom:owen"] = {
                        target = "npc:hoom:owen",
                        approval = 55,
                        respect = 40,
                        familiarity = 60,
                        revision = 2,
                        memories = {
                            {
                                id = "mem:hoom:owen_saved",
                                type = "saved_from_incapacitation",
                                retentionClass = "ANCHOR",
                                refStrength = "STRONG",
                                salience = 95,
                                createdAt = worldHours - 10,
                            },
                        },
                    },
                    ["npc:hoom:quinn"] = {
                        target = "npc:hoom:quinn",
                        approval = 20,
                        respect = 15,
                        familiarity = 25,
                        historicalLabel = "former_companion",
                        degradedLabel = "former_companion",
                        revision = 1,
                        memories = {
                            {
                                id = "mem:hoom:quinn_patrol",
                                type = "shared_ration",
                                retentionClass = "LONG",
                                refStrength = "LABEL_ONLY",
                                degradedLabel = "former_companion",
                                salience = 50,
                                createdAt = worldHours - 120,
                            },
                        },
                    },
                },
            },
        }
        liveRecords[elenaHoomans.id] = elenaHoomans

        local coreSocial = assert(PNC.Persistence.CoreSocial.ToCoreSocial(elenaHoomans.social, PsychopatzCore))
        for _, rel in pairs(coreSocial.relationships) do
            T.equal(rel.memories, nil, "H3Core memoryBank migration removes persisted rel.memories")
        end
        assert(reg:Commit(elenaActor.actorId, { social = coreSocial }, elenaActor.revision))

        -- Verify H4 (Presentation): O(1) lifecycle projection without GC
        local genBefore = (reg.gcMeta and reg.gcMeta.generation) or 0
        local convSummary = assert(PNC.RelationshipPresentation.BuildForConversation(
            { getUsername = function() return "acc_h4" end },
            elenaHoomans.id
        ))
        T.equal(convSummary.lifecycleStatus, "LIVE", "Presentation attaches speaker lifecycleStatus")
        T.equal(convSummary.lifecycleRevision, 1, "Presentation attaches speaker lifecycleRevision")
        T.equal(convSummary.targetLifecycleStatus, "LIVE", "Presentation attaches live player lifecycleStatus")
        T.equal((reg.gcMeta and reg.gcMeta.generation) or 0, genBefore,
            "Presentation build never runs GC")

        -- Retire Owen (ANCHOR STRONG -> stays RETIRED) & Quinn (WEAK -> purges FORGOTTEN)
        assert(reg:Retire("npc:hoom:owen", {
            authority = "server",
            reason = "death",
            retiredAt = worldHours - 10,
            graceHours = 12,
            label = "Owen Marsh",
            role = "guard",
        }))
        deathMarkers["npc:hoom:owen"] = {
            id = "npc:hoom:owen",
            name = "Owen Marsh",
            reason = "bitten",
            hoursAt = worldHours - 10,
        }
        assert(reg:Retire("npc:hoom:quinn", {
            authority = "server",
            reason = "death",
            retiredAt = worldHours - 100,
            graceHours = 12,
            label = "Quinn Frost",
            role = "companion",
        }))

        GC.RunFull(reg, { authority = "server", now = worldHours })
        T.equal(reg:GetLifecycleState("npc:hoom:owen"), "RETIRED", "strong bond keeps Owen named RETIRED")
        T.equal(reg:GetLifecycleState("npc:hoom:quinn"), "FORGOTTEN", "weak unpinned Quinn purges FORGOTTEN")

        -- Verify Core SocialQuery & historical knowledge snapshots across LIVE / RETIRED / FORGOTTEN
        local ctxOwen = assert(SocialQuery.OpenInteractionHotContext(reg, "npc:hoom:elena", "npc:hoom:owen", {
            now = worldHours,
        }))
        T.equal(ctxOwen.targetIdentity.referenceMode, "HISTORICAL_NAMED")
        T.equal(ctxOwen.targetIdentity.displayName, "Owen Marsh")
        T.equal(ctxOwen.targetIdentity.recentlyDead, true)

        local ctxQuinn = assert(SocialQuery.OpenInteractionHotContext(reg, "npc:hoom:elena", "npc:hoom:quinn", {
            now = worldHours,
            degradedLabel = "former_companion",
        }))
        T.equal(ctxQuinn.targetIdentity.referenceMode, "LABEL_ONLY")
        T.equal(ctxQuinn.targetIdentity.displayName, nil)
        T.equal(ctxQuinn.targetIdentity.degradedLabel, "former_companion")

        local quinnPlan = assert(SocialQuery.ExecutePlan(reg, "npc:hoom:elena", {
            eventTypes = { "shared_ration" },
            maxMemories = 4,
        }, { now = worldHours }))
        T.equal(#quinnPlan.memories, 1, "LABEL_ONLY companion memory survives GC purge")
        T.equal(quinnPlan.memories[1].targetReference.referenceMode, "LABEL_ONLY")
        T.equal(quinnPlan.memories[1].targetReference.degradedLabel, "former_companion")

        -- Stale lifecycle revision check
        local staleToken = ctxOwen.decisionToken
        staleToken.actorLifecycleRevision = 99
        local tokOK, tokReason = SocialQuery.ValidateDecisionToken(reg, staleToken)
        T.falsy(tokOK, "stale actorLifecycleRevision token must reject")
        T.equal(tokReason, "lifecycle_revision_conflict")

        -- PlayerSnapshots historical identity degradation
        local playerObj = { getUsername = function() return "acc_h4" end }
        local snapOwen = assert(PNC.NPCKnowledge.BuildPlayerSnapshotForPlayer(playerObj, "npc:hoom:owen"))
        T.equal(snapOwen.historical, true, "knowledge snapshot marked historical")
        T.equal(snapOwen.lifecycleStatus, "RETIRED", "knowledge snapshot preserves RETIRED status")
        T.equal(snapOwen.identity.displayName, "Owen Marsh", "knowledge snapshot preserves retired displayName")
        local snapQuinn, snapQuinnErr = PNC.NPCKnowledge.BuildPlayerSnapshotForPlayer(playerObj, "npc:hoom:quinn")
        T.equal(snapQuinn, nil, "purged unknown npc returns clean forgotten/not_found error")
        T.truthy(snapQuinnErr == "npc_forgotten" or snapQuinnErr == "npc_not_found")
    end)

    T.test("m10h_horde_semantic_integration", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local now = 1000
        local sceneSpec
        local ambientResult
        local ambientContext
        local reserveCount = 0
        local heading = { x = 0, y = -1 }

        local player = {
            getX = function() return 100 end,
            getY = function() return 100 end,
            getZ = function() return 0 end,
        }

        local body = {
            getX = function() return 100 end,
            getY = function() return 100 end,
            getZ = function() return 0 end,
            getForwardDirection = function()
                return {
                    getX = function() return heading.x end,
                    getY = function() return heading.y end,
                }
            end,
        }

        -- On Project Zomboid's fixed isometric camera (screen-UP = NW = 315 deg),
        -- 8 o'clock (240 deg clockwise from screen-UP) is compass 195 deg (SSW / screen bottom-left).
        local angleScreen8 = math.rad(195)
        local centroidX = 100 + math.sin(angleScreen8) * 10
        local centroidY = 100 - math.cos(angleScreen8) * 10

        PNC = {
            SocialEventHooks = {
                ResolvePlayerKey = function() return "player-one" end,
            },
            SocialEventHooksInternal = {
                WorldAgeHours = function() return 1 end,
            },
            Core = {
                Now = function() return now end,
                ForEachPlayer = function(fn) fn(player) end,
                DistanceSq = function(x1, y1, x2, y2)
                    local dx, dy = x2 - x1, y2 - y1
                    return dx * dx + dy * dy
                end,
            },
            Const = {
                ZOMBIE_TARGET_RADIUS = 12,
                PRESENCE_LIVE = "LIVE",
            },
            Registry = {
                GetLiveZombie = function(id)
                    if tostring(id) == "npc-horde" then return body end
                    return nil
                end,
                Get = function() return nil end,
            },
            Perception = {
                CanSeeWorldObject = function() return true end,
            },
            Network = {
                SendConversationRelationshipForNPC = function(
                    _player, _npcID, _eventType, result
                )
                    ambientResult = result
                    ambientContext = result and result.ambientFlavor
                        and result.ambientFlavor.context or nil
                    return true
                end,
            },
            Relationships = {
                AddMemory = function() return true end,
            },
            CombatTactics = {
                BuildZombieThreatCentroid = function()
                    return centroidX, centroidY, 8
                end,
            },
            ConvoEngine = {
                CombatEncounterIntent = {
                    SetNotifier = function() end,
                    OnHordeTransition = function() return true end,
                    IsPromptSpeaker = function() return false end,
                    MatchesOwner = function() return true end,
                    Snapshot = function() return { intent = "undecided" } end,
                },
                CombatReactionProfile = {
                    Build = function()
                        return {
                            combatReactionStyle = "brave",
                            combatReactionMood = "steady",
                            traits = { pnc_veteran = true },
                        }
                    end,
                },
                CombatMoment = {
                    Build = function(spec)
                        return {
                            priority = 80,
                            kind = spec.kind,
                            presentationClass = spec.presentationClass,
                        }
                    end,
                    Snapshot = function(value) return value end,
                },
                SocialContext = {
                    ResolveNPCType = function() return "companion" end,
                },
            },
            ConvoEngine = {
                CombatBanterArbiter = {
                    Reserve = function()
                        reserveCount = reserveCount + 1
                        return true
                    end,
                    RecordPresentation = function() end,
                },
                SocialReactions = {
                    Resolve = function(spec)
                        return {
                            fallback = "Horde nearby. Keep your eyes up.",
                            realizationID = "semantic.test.horde",
                            responsePlanID = "semantic.combat.horde",
                            realizationFamily = "semantic.combat.horde",
                            semanticAct = "REACT",
                            topic = "combat",
                            groundedFactRefs = spec.context.factRefs,
                            offerIDs = {},
                        }
                    end,
                },
                ConvoSessionService = {
                    OnHordeTransition = function(_record, spec)
                        sceneSpec = spec
                        return true
                    end,
                },
            },
            Translation = {
                GetKey = function(_, fallback) return fallback end,
            },
        }
        PsychopatzCore = {}

        require "PsychopatzCore/Spatial/PsychopatzSpatialRelation"
        PNC.ActorFacing = require "PNC/Core/Spatial/PNC_ActorFacing"
        PNC.TacticalSpatialProjection =
            require "PNC/Core/Spatial/PNC_TacticalSpatialProjection"
        PNC.ConvoEngine.TacticalSpatialLanguage =
            require "PNC/ConvoEngine/PNC_SemanticTacticalSpatialLanguage"

        T.load(
            "ProjectHoomans",
            "server",
            "PNC/Social/SocialEventHooks/PNC_SocialEventHooks_CombatAdapter_Awareness.lua"
        )

        local record = {
            id = "npc-horde",
            alive = true,
            x = 100,
            y = 100,
            z = 0,
            presenceState = "LIVE",
            affiliation = { role = "guard" },
            runtime = {
                zombieObservation = {
                    band = "horde",
                    nearbyCount = 8,
                    hordeCount = 8,
                },
            },
            social = {
                relationships = {
                    ["player-one"] = {
                        state = "friend",
                        approval = 20,
                        familiarity = 10,
                        memories = {},
                    },
                },
            },
        }

        local emitted, eventID, phase = PNC.SocialEventHooks.ObserveZombieHorde(
            record, 8, 4, now, "zombie_observation"
        )
        T.truthy(emitted, "production horde observation emits")
        T.equal(phase, "started", "production horde transition starts episode")
        T.truthy(eventID, "production horde event has stable ID")
        T.truthy(sceneSpec, "existing Scene adopter receives authoritative transition")
        T.truthy(sceneSpec.spatial, "Scene transition receives tactical spatial snapshot")
        T.equal(sceneSpec.spatial.clockToken, "CLOCK_08",
            "Scene transition receives rear-left clock token")
        T.equal(sceneSpec.spatial.relativeSector8, "REAR_LEFT",
            "Scene transition receives coarse relative sector")
        T.equal(sceneSpec.spatial.presentationMode, "clock",
            "guard/veteran policy selects tactical clock mode")
        T.truthy(ambientResult, "existing ambient semantic path still delivers")
        T.truthy(ambientContext and ambientContext.tacticalSpatial,
            "ambient semantic context receives tactical spatial snapshot")
        T.equal(ambientContext.tacticalSpatial.clockToken,
            sceneSpec.spatial.clockToken,
            "Scene and ambient semantic surfaces share the same canonical clock fact")
        T.equal(ambientContext.tacticalSpatial.relativeSector8,
            sceneSpec.spatial.relativeSector8,
            "Scene and ambient semantic surfaces share coarse relation")
        T.contains(ambientResult.ambientFlavor.text, "Zombies, 8 o'clock!",
            "ambient semantic realization consumes same clock fact")
        T.truthy(reserveCount >= 1,
            "existing banter arbiter remains the presentation admission authority")

        local stable, stableReason = PNC.SocialEventHooks.ObserveZombieHorde(
            record, 8, 4, now + 20000, "zombie_observation"
        )
        T.falsy(stable, "stable horde does not create per-tick tactical chatter")
        T.equal(stableReason, "horde_episode_stable",
            "existing episode anti-spam remains authoritative")
    end)

    T.test("movement_intent_arbitration", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "shared" } })

        local now = 1000

        PNC = {
            Core = {
                Now = function() return now end,
            },
            Const = {
                PRESENCE_LIVE = "LIVE",
            },
            ActorControl = {
                CanWrite = function() return true end,
            },
        }

        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Behaviors/PNC_Behavior_MoveIntent.lua"
        )

        local record = {
            id = "movement-intent-a",
            presenceState = "LIVE",
            x = 0,
            y = 0,
            z = 0,
            runtime = {},
        }
        local combatNavigation = {
            navigationPolicy = "combat",
            navigationProvider = "engine_path",
        }
        local retreatOptions = {
            source = "combat_retreat",
            priority = 100,
            lockKey = "combat_retreat",
            lockUntil = 2000,
        }

        local accepted, reason = PNC.BehaviorMoveIntent.RequestMove(
            record,
            -4,
            0,
            0,
            "walk",
            0.8,
            "recovering_stamina",
            combatNavigation,
            nil,
            retreatOptions
        )
        T.truthy(accepted, "retreat intent was rejected")
        T.equal(reason, nil, "initial intent changed its return contract")
        local firstRevision = record.runtime.moveIntent.revision

        accepted = PNC.BehaviorMoveIntent.RequestMove(
            record,
            -4,
            0,
            0,
            "walk",
            0.8,
            "recovering_stamina",
            combatNavigation,
            nil,
            retreatOptions
        )
        T.truthy(accepted, "same retreat owner could not refresh its intent")
        T.equal(record.runtime.moveIntent.revision, firstRevision,
            "same retreat intent created a duplicate revision")

        accepted, reason = PNC.BehaviorMoveIntent.RequestMove(
            record,
            5,
            5,
            0,
            "walk",
            0.8,
            "follow_owner_walk"
        )
        T.falsy(accepted, "lower-priority movement replaced a locked retreat")
        T.equal(reason, "movement_intent_locked",
            "locked movement exposed the wrong rejection reason")
        T.equal(record.runtime.moveIntent.reason, "recovering_stamina",
            "locked retreat intent was overwritten")

        T.truthy(
            PNC.BehaviorMoveIntent.ReleaseLock(record, "combat_retreat"),
            "retreat movement lock could not be released"
        )
        accepted = PNC.BehaviorMoveIntent.RequestMove(
            record,
            5,
            5,
            0,
            "walk",
            0.8,
            "follow_owner_walk"
        )
        T.truthy(accepted, "movement could not resume after retreat release")
        T.equal(record.runtime.moveIntent.source, "behavior",
            "released movement did not return to the shared behavior source")

        PNC.PathService = {
            Internal = {
                Core = PNC.Core,
                isAtGoal = function() return false end,
                buildGoal = function(x, y, z, mode, stopDistance)
                    return {
                        x = x,
                        y = y,
                        z = z,
                        mode = mode,
                        stopDistance = stopDistance,
                    }
                end,
            },
        }
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Pathing/PNC_PathService/Motion/PNC_PathService_MotionApi.lua"
        )

        local directRevision = record.runtime.moveIntent.revision
        accepted = PNC.PathService.MoveToward(
            record,
            nil,
            7,
            7,
            0,
            "walk",
            0.8,
            "follow_owner_walk"
        )
        T.truthy(accepted, "direct live path movement was not accepted")
        T.equal(record.runtime.moveIntent.x, 7,
            "direct live path movement bypassed the shared intent destination")
        T.equal(record.runtime.moveIntent.revision, directRevision + 1,
            "direct live path movement did not create one shared revision")

        local deduplicatedRevision = record.runtime.moveIntent.revision
        PNC.PathService.MoveToward(
            record,
            nil,
            7,
            7,
            0,
            "walk",
            0.8,
            "follow_owner_walk"
        )
        T.equal(record.runtime.moveIntent.revision, deduplicatedRevision,
            "direct live path movement reintroduced duplicate revisions")
    end)
end)

return T.finish("semantics_convo_engine.semantics_convo_engine_alpha")
