local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("animation_choreography.social_affection_policy_and_nlu", function()
    T.test("compositional_affection_nlu_and_warm_local_response_with_cadence", function()
        T.addPackagePaths()
        local Semantic = require("PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic")
        local SocialNLU = require("PsychopatzCore/ConvoEngine/NLU/Social/PsychopatzSocialNLU")
        require("PNC/ConvoEngine/PNC_SemanticCatalog")
        local LocalResponse = require("PNC/ConvoEngine/Dialogue/LocalResponse")
        local Cadence = require("PsychopatzCore/ConvoEngine/Social/SocialCadence")
        require("PNC/Definitions/Social/SocialAffectionInteractions")

        SocialNLU.Register(true)
        Cadence.Reset()

        -- 1. Compositional NLU: no misparse on bare "hug" or "I love you"
        local pLove = Semantic.Parse("I love you")
        T.equal(pLove and pLove.speechAct, "EXPRESS_LOVE", "'I love you' -> EXPRESS_LOVE")

        local pHugBare = Semantic.Parse("hug")
        T.equal(pHugBare and pHugBare.action, "SOCIAL_HUG", "bare 'hug' -> SOCIAL_HUG (not health_state QUESTION)")

        local pForehead = Semantic.Parse("forehead kiss")
        T.equal(pForehead and pForehead.action, "SOCIAL_KISS_FOREHEAD", "'forehead kiss' -> SOCIAL_KISS_FOREHEAD")

        local pKiss = Semantic.Parse("lets kiss")
        T.equal(pKiss and pKiss.action, "SOCIAL_KISS", "'lets kiss' -> SOCIAL_KISS")

        local pBoth = Semantic.Parse("lets kiss and hug")
        T.equal(pBoth and pBoth.action, "SOCIAL_KISS", "'lets kiss and hug' -> SOCIAL_KISS")

        local pCanHug = Semantic.Parse("can i hug you")
        T.equal(pCanHug and pCanHug.action, "SOCIAL_HUG", "'can i hug you' -> SOCIAL_HUG")

        local pGiveFk = Semantic.Parse("give me a forehead kiss")
        T.equal(pGiveFk and pGiveFk.action, "SOCIAL_KISS_FOREHEAD", "'give me a forehead kiss' -> SOCIAL_KISS_FOREHEAD")

        local pOnFk = Semantic.Parse("kiss me on the forehead")
        T.equal(pOnFk and pOnFk.action, "SOCIAL_KISS_FOREHEAD", "'kiss me on the forehead' -> SOCIAL_KISS_FOREHEAD")

        -- Negation guards: negated kiss/hug MUST NEVER emit SOCIAL_KISS / SOCIAL_HUG
        local pNegKiss = Semantic.Parse("dont kiss me")
        T.truthy(pNegKiss and pNegKiss.action ~= "SOCIAL_KISS", "'dont kiss me' must NOT emit SOCIAL_KISS")
        local pNegHug = Semantic.Parse("i don't want a hug")
        T.truthy(pNegHug and pNegHug.action ~= "SOCIAL_HUG", "'i don't want a hug' must NOT emit SOCIAL_HUG")

        -- 2. Warm pre-act lines (replacing robotic "Okay.") & family boundary refusal
        local spouseCtx = {
            npcID = "npc_spouse",
            playerKey = "player:uuid-1",
            worldAgeHours = 10.0,
            actorConversationContext = {
                npcID = "npc_spouse",
                relationship = { approval = 90, state = "friend" },
                bond = { class = "lover", kind = "spouse" },
            },
        }
        local hugResp = LocalResponse.Resolve(pHugBare, {}, spouseCtx, "COMMAND_ACCEPTED")
        T.truthy(type(hugResp) == "table", "Spouse SOCIAL_HUG resolves LocalResponse")
        T.truthy(hugResp.fallback ~= "Okay." and hugResp.text ~= "Okay.", "SOCIAL_HUG never returns robotic 'Okay.'")

        local momCtx = {
            npcID = "npc_mom",
            playerKey = "player:uuid-1",
            worldAgeHours = 10.0,
            actorConversationContext = {
                npcID = "npc_mom",
                relationship = { approval = 95, state = "friend" },
                bond = { class = "family", kind = "mother" },
            },
        }
        local momKissResp = LocalResponse.Resolve(pKiss, {}, momCtx, "COMMAND_ACCEPTED")
        T.truthy(type(momKissResp) == "table" and momKissResp.affectionBlocked == true, "Family romantic kiss blocked in LocalResponse")
        T.equal(momKissResp.affectionRedirectTo, "social.kiss_forehead", "Family kiss suggests forehead kiss redirect")

        -- 3. Rapid "I love you" spam escalates genuine -> amused -> weirded_out -> annoyed
        local loveCtx = {
            npcID = "npc_friend",
            playerKey = "player:uuid-1",
            worldAgeHours = 12.0,
            actorConversationContext = {
                npcID = "npc_friend",
                relationship = { approval = 75, state = "friend" },
                bond = { class = "friend" },
            },
        }
        local r1 = LocalResponse.Resolve(pLove, {}, loveCtx, "SOCIAL_ACKNOWLEDGED")
        T.truthy(r1 and r1.cadenceStage == nil, "1st 'I love you' is genuine")
        T.equal(Cadence.GetCount("player:uuid-1", "npc_friend", "love", 12.0), 0,
            "LocalResponse.Resolve is strictly read-only (never records cadence on Preview/ProcessIR)")
        Cadence.Record("player:uuid-1", "npc_friend", "love", 12.0, 2.0)
        loveCtx.worldAgeHours = 12.01
        local r2 = LocalResponse.Resolve(pLove, {}, loveCtx, "SOCIAL_ACKNOWLEDGED")
        T.equal(r2 and r2.cadenceStage, "amused", "2nd rapid 'I love you' is amused")
        Cadence.Record("player:uuid-1", "npc_friend", "love", 12.01, 2.0)
        loveCtx.worldAgeHours = 12.02
        local r3 = LocalResponse.Resolve(pLove, {}, loveCtx, "SOCIAL_ACKNOWLEDGED")
        T.equal(r3 and r3.cadenceStage, "weirded_out", "3rd rapid 'I love you' is weirded_out")
        Cadence.Record("player:uuid-1", "npc_friend", "love", 12.02, 2.0)
        Cadence.Record("player:uuid-1", "npc_friend", "love", 12.03, 2.0)
        loveCtx.worldAgeHours = 12.04
        local r5 = LocalResponse.Resolve(pLove, {}, loveCtx, "SOCIAL_ACKNOWLEDGED")
        T.equal(r5 and r5.cadenceStage, "annoyed", "5th rapid 'I love you' reaches annoyed")

        Cadence.Reset()
    end)

    T.test("social_provider_1st_person_pills_and_bond_gates", function()
        T.addPackagePaths()
        local SocialProvider = require("PNC/ConvoEngine/Suggestions/SocialProvider")
        require("PNC/Definitions/Social/SocialAffectionInteractions")

        local function collectIdsAndLabels(bond, approval, state, worldAgeHours)
            local ctx = {
                npcID = "npc_1",
                currentTopic = "greeting",
                worldAgeHours = worldAgeHours,
                actorAuthority = { owned = true, eligible = true },
                actorConversationContext = {
                    npcID = "npc_1",
                    roles = { companion = true, owned = true, authorityEligible = true },
                    relationship = { approval = approval, familiarity = 80, state = state or "friend" },
                    bond = bond,
                    situation = { healthState = "healthy", activeBehavior = "idle" },
                },
            }
            local items = SocialProvider.collect(ctx)
            local byId = {}
            for _, it in ipairs(items) do byId[it.id] = it end
            return byId, items
        end

        -- Spouse: hug + kiss + express_love, all 1st-person spoken voice
        local spouseById, spouseItems = collectIdsAndLabels({ class = "lover", kind = "spouse" }, 90)
        T.truthy(spouseById["social.choreography.hug"] ~= nil, "Spouse has hug pill")
        T.truthy(spouseById["social.choreography.kiss"] ~= nil, "Spouse has kiss pill")
        T.truthy(spouseById["social.affection.express_love"] ~= nil, "Spouse has 'I love you.' pill")
        for _, it in ipairs(spouseItems) do
            local lbl = tostring(it.display and it.display.labelFallback or "")
            T.truthy(lbl ~= "Give a hug" and lbl ~= "Comfort with a hug" and lbl ~= "Kiss",
                "Zero 3rd-person meta labels (got: " .. lbl .. ")")
        end

        -- Family (Mom): hug + forehead kiss + express_love, NEVER romantic kiss
        local momById = collectIdsAndLabels({ class = "family", kind = "mother" }, 95)
        T.truthy(momById["social.choreography.hug"] ~= nil, "Mom has hug pill")
        T.truthy(momById["social.choreography.kiss_forehead"] ~= nil, "Mom has forehead kiss pill")
        T.equal(momById["social.choreography.kiss"], nil, "Mom NEVER gets romantic kiss pill")

        -- Platonic friend (approval 75): gets hug, NEVER romantic kiss
        local friendById = collectIdsAndLabels({ class = "friend" }, 75)
        T.truthy(friendById["social.choreography.hug"] ~= nil, "Platonic friend has hug pill")
        T.equal(friendById["social.choreography.kiss"], nil, "Platonic friend at 75 NEVER gets romantic kiss pill")

        -- Despised spouse (approval <= -20): zero affection pills
        local despisedById = collectIdsAndLabels({ class = "lover", kind = "spouse" }, -25)
        T.equal(despisedById["social.choreography.hug"], nil, "Despised spouse has no hug pill")
        T.equal(despisedById["social.choreography.kiss"], nil, "Despised spouse has no kiss pill")
        T.equal(despisedById["social.affection.express_love"], nil, "Despised spouse has no express_love pill")

        -- Stage 4 annoyed hides physical Hug/Kiss pills until cooled down
        local Cadence = require("PsychopatzCore/ConvoEngine/Social/SocialCadence")
        Cadence.Reset()
        for k = 1, 5 do
            Cadence.Record("player:local", "npc_1", "hug", 10.0 + k * 0.01, 2.0)
            Cadence.Record("player:local", "npc_1", "kiss", 10.0 + k * 0.01, 2.0)
        end
        local annoyedSpouseById = collectIdsAndLabels({ class = "lover", kind = "spouse" }, 90, nil, 10.1)
        T.equal(annoyedSpouseById["social.choreography.hug"], nil, "Stage 4 annoyed hides physical hug pill")
        T.equal(annoyedSpouseById["social.choreography.kiss"], nil, "Stage 4 annoyed hides physical kiss pill")
        Cadence.Reset()
    end)

    T.test("real_production_uuid_inlinechat_family_graph_and_ambient_memory", function()
        T.addPackagePaths()
        require("PNC/Core/Base/PNC_Constants")
        require("PNC/Core/Base/PNC_Core")
        require("PNC/Core/Relationships/PNC_EntityRef")
        require("PNC/Core/Relationships/PNC_RelationshipConstants")
        require("PNC/Core/Relationships/PNC_RelationshipTypes")
        require("PNC/Core/Relationships/PNC_RelationshipStates")
        require("PNC/Core/Relationships/PNC_RelationshipMath")
        require("PNC/Core/Registry/PNC_Registry")
        require("PNC/Social/PNC_RelationshipService")
        local Bridge = require("PNC/Choreography/PNC_Choreography_ConversationBridge")
        local TriggerRegistry = require("PNC/Core/Choreography/PNC_Choreography_TriggerRegistry")
        local SessionMemory = require("PsychopatzCore/ConvoEngine/ConvoSessionMemory")
        local DeliveryMod = require("PNC/ConvoEngine/PNC_ConvoSessionService_Delivery")
        require("PNC/Conversation/InlineChat/PNC_InlineChatConfig")
        require("PNC/Companions/StartingCompanionService/PNC_StartingCompanionService_Ensure")
        require("PNC/Definitions/Social/SocialAffectionInteractions")

        -- Register real NPC records in production PNC.Registry
        PNC.Registry.Data = PNC.Registry.Data or {}
        PNC.Registry.Loaded = true
        local function addRealNPC(id, female, age)
            PNC.Registry.Data[id] = {
                id = id,
                alive = true,
                female = female,
                age = age,
                identity = { female = female, age = age },
                social = { relationships = {} },
            }
        end
        addRealNPC("sa2_mom", true, 48)
        addRealNPC("sa2_dad", false, 50)
        addRealNPC("sa2_sis", true, 22)
        addRealNPC("sa2_lover", true, 26)

        -- 1. Real production Relationships + canonical UUID key + InlineChat hide/restore
        local canonicalKey = "player:acc1:char-uuid-999"
        PNC.Relationships.SetInitialBaseline("sa2_mom", canonicalKey, { approval = 85, respect = 70, familiarity = 100 }, 1.0)
        PNC.Relationships.SetDurableBond("sa2_mom", canonicalKey, { class = "family", kind = "mother" }, 1.0, "test")

        Bridge.Reset()
        TriggerRegistry.IndexBlueprint({
            id = "social.hug",
            triggers = { { event = "social_hug", priority = 60, filters = { minAffinity = 35 } } },
        })
        local inlineVisible = true
        PNC.Conversation.InlineChat.State = PNC.Conversation.InlineChat.State or {}
        local inlineState = PNC.Conversation.InlineChat.State
        local prevPart = inlineState.part
        local panelStub = {
            isVisible = function() return inlineVisible end,
            setVisible = function(_, v) inlineVisible = v end,
        }
        inlineState.part = panelStub

        local startedBp = nil
        local okPerf = Bridge.Perform("sa2_mom", nil, {
            choreographyEvent = "social_hug",
            choreographyContext = { hasPlayer = true },
        }, {
            player = { isDead = function() return false end },
            playerKey = canonicalKey,
            bypassDebounce = true,
            startChoreography = function(id)
                startedBp = id
                return true, "started"
            end,
        })
        T.equal(okPerf, true, "Bridge.Perform resolves canonical UUID key via real Relationships and starts hug")
        T.equal(startedBp, "social.hug", "Started social.hug blueprint")
        T.equal(inlineVisible, false, "InlineChat hidden during paired choreography")
        T.equal(PNC.Conversation.InlineChat.State._choreographyHidden, true, "InlineChat marked choreography-hidden")

        Bridge.OnSessionFinished({ phase = "completed" })
        T.equal(inlineVisible, true, "InlineChat cleanly restored after choreography completes")
        T.equal(PNC.Conversation.InlineChat.State._choreographyHidden, nil, "InlineChat hidden flag cleared")
        PNC.Conversation.InlineChat.State.part = prevPart

        -- 2. Real production SeedReciprocalBond via StartingCompanions family graph
        local H = PNC.StartingCompanionServiceInternal
        local prevUpdateState = H.UpdateState
        H.UpdateState = function() return true end
        local state = {
            grants = {
                mom_trait = { npcID = "sa2_mom", relationshipKind = "mother", status = "granted" },
                dad_trait = { npcID = "sa2_dad", relationshipKind = "father", status = "granted" },
                sis_trait = { npcID = "sa2_sis", relationshipKind = "sister", status = "granted" },
                lover_trait = { npcID = "sa2_lover", relationshipKind = "lover", status = "granted" },
            },
        }
        local selections = {
            { id = "mom_trait", relationshipKind = "mother" },
            { id = "dad_trait", relationshipKind = "father" },
            { id = "sis_trait", relationshipKind = "sister" },
            { id = "lover_trait", relationshipKind = "lover" },
        }
        local okSeed, countSeed = H.SeedInterCompanionFamilyBonds({}, "char-uuid-999", state, selections, 1.0)
        H.UpdateState = prevUpdateState
        T.equal(okSeed, true, "Real production SeedInterCompanionFamilyBonds succeeded")
        T.truthy(countSeed >= 5, "Seeded >= 5 reciprocal bonds (got " .. tostring(countSeed) .. ")")

        local momToDad = PNC.Relationships.GetDurableBond("sa2_mom", "npc:sa2_dad")
        local dadToMom = PNC.Relationships.GetDurableBond("sa2_dad", "npc:sa2_mom")
        T.equal(momToDad and momToDad.class, "lover", "Mom -> Dad bond class is lover")
        T.equal(momToDad and momToDad.kind, "spouse", "Mom -> Dad bond kind is spouse")
        T.equal(dadToMom and dadToMom.kind, "spouse", "Dad -> Mom reciprocal bond kind is spouse")

        local momToSis = PNC.Relationships.GetDurableBond("sa2_mom", "npc:sa2_sis")
        local sisToMom = PNC.Relationships.GetDurableBond("sa2_sis", "npc:sa2_mom")
        T.equal(momToSis and momToSis.class, "family", "Mom -> Sis bond class is family")
        T.equal(sisToMom and sisToMom.kind, "mother", "Sis -> Mom reciprocal bond kind is mother")

        local loverToMom = PNC.Relationships.GetDurableBond("sa2_lover", "npc:sa2_mom")
        T.equal(loverToMom and loverToMom.class, "friend", "Player Lover -> Mom seeded as friend")

        -- 2b. NormalizeStartingCompanionState preserves interCompanionBondsVersion across reload
        require("PNC/Core/Identity/PNC_PlayerCharacterConstants")
        local PCTypes = require("PNC/Core/Identity/PNC_PlayerCharacterTypes")
        local normState = PCTypes.NormalizeStartingCompanionState(state)
        T.equal(normState.interCompanionBondsVersion, 1, "interCompanionBondsVersion persists across normalization")

        -- 3. Ambient NPC<->NPC session records discussed topic in SessionMemory (fixes camp_rest_break repeat)
        SessionMemory.ResetAll()
        local fakeService = {
            TURN_PACE_MIN_MS = 3200,
            TURN_PACE_MAX_MS = 4800,
            STEP_TAG = "convo_session_step",
            _sessions = {},
            _sessionByActor = {},
        }
        local delivery = DeliveryMod.Create(fakeService)
        fakeService._sessions["sess_amb_1"] = {
            session = {
                id = "sess_amb_1",
                storyID = "convo.camp_rest_break",
                topic = "convo.camp_rest_break",
                participants = {
                    sa2_mom = { isPlayer = false },
                    sa2_dad = { isPlayer = false },
                },
            },
        }
        delivery.cleanupSession("sess_amb_1")
        T.equal(SessionMemory.HasRecentlyDiscussed("sa2_mom", "convo.camp_rest_break", 0, 4), true,
            "NPC<->NPC session records topic in SessionMemory without requiring a player")
        T.equal(SessionMemory.HasRecentlyDiscussed("sa2_dad", "convo.camp_rest_break", 0, 4), true,
            "Partner NPC also records topic in SessionMemory")
        SessionMemory.ResetAll()
    end)
end)

T.finish()
