-- Consolidated ProjectHoomans domain test suite: social_relationships/social_relationships_alpha (18 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("social_relationships.social_relationships_alpha", function()
    T.test("about_you_knowledge_hub", function()
        -- Verifies the "Tell me about yourself" (about_you) knowledge subcategory hub,
        -- familiarity/relationship gating, hiding of already-known facets, and
        -- escalating repeat-ask annoyance branching when re-asked via text input.
        -- uses shared kernel T
        T.addPackagePaths()

        local coreRepository = os.getenv("PZ_TEST_CORE_REPOSITORY")
            or "../psychopatzCore"
        package.path = coreRepository
            .. "/Contents/mods/PsychopatzCore/common/media/lua/shared/?.lua;"
            .. package.path

        local AboutYou = require "PNC/ConvoEngine/Suggestions/AboutYouCatalog"
        local RepeatAsk = require "PNC/ConvoEngine/Dialogue/LocalResponse_RepeatAsk"
        local StaticProvider = require "PNC/ConvoEngine/Suggestions/StaticProvider"

        local function findByID(list, id)
            for _, item in ipairs(list or {}) do
                if item.id == id then return item end
            end
            return nil
        end

        -- 1. Unknown NPC: root shows "question.identity", hides "question.about_you"
        --    and hides individual identity facets from root clutter.
        local unknownCtx = {
            identityState = "unknown",
            npcKnowledge = {},
            familiarity = 0,
        }
        local unknownRoot = StaticProvider.collect(unknownCtx)
        T.truthy(findByID(unknownRoot, "question.identity"),
            "unknown NPC root exposes ask-name")
        T.falsy(findByID(unknownRoot, "question.about_you"),
            "unknown NPC root hides Tell me about yourself")
        T.falsy(findByID(unknownRoot, "question.identity_faction"),
            "identity_faction is not cluttered on root")

        -- 2. Known-name NPC: root hides "question.identity" and shows "question.about_you"
        local knownCtx = {
            identityState = "known",
            npcName = "Elena Parker",
            npcKnowledge = {
                nameKnown = true,
                knownName = "Elena Parker",
                factionKnown = false,
                identity = { displayName = "Elena Parker" },
            },
            familiarity = 5,
            semanticContextState = {},
        }
        local knownRoot = StaticProvider.collect(knownCtx)
        T.falsy(findByID(knownRoot, "question.identity"),
            "known-name NPC root hides ask-name")
        T.truthy(findByID(knownRoot, "question.about_you"),
            "known-name NPC root exposes Tell me about yourself")

        -- 3. Opening about_you hub: NPC prompts with tone-aware variant; submenu
        --    shows familiarity-appropriate facets and hides deep 75-tier facets at fam=5.
        local prompt = RepeatAsk.ResolveAboutYou({}, {}, knownCtx)
        T.equal(prompt.topic, "about_you", "about_you prompt sets topic")
        T.equal(prompt.tone, "guarded", "low familiarity uses guarded prompt tone")

        knownCtx.activeHubID = "about_you"
        local hubLow = StaticProvider.collect(knownCtx)
        T.truthy(findByID(hubLow, "question.identity_nickname"),
            "hub exposes nickname at fam=5")
        T.truthy(findByID(hubLow, "question.identity_faction"),
            "hub exposes faction (next-tier preview) at fam=5")
        T.falsy(findByID(hubLow, "question.backstory.tragedy"),
            "hub hides sensitive 75-tier tragedy facet at fam=5")

        -- 4. Relationship gate refusal when asking faction below minFamiliarity=10
        local gated = RepeatAsk.ResolveRelationshipGate("faction", 10, knownCtx)
        T.equal(gated.uncertainty, "gated", "below-gate faction returns gated refusal")
        T.equal(gated.tone, "guarded", "gated refusal is guarded")

        -- 5. Once faction & nickname are known, they disappear from the submenu
        knownCtx.npcKnowledge.factionKnown = true
        knownCtx.npcKnowledge.factionName = "Maple Enclave"
        knownCtx.npcKnowledge.nicknameKnown = true
        knownCtx.npcKnowledge.knownNickname = "Ellie"
        knownCtx.familiarity = 60
        local hubMid = StaticProvider.collect(knownCtx)
        T.falsy(findByID(hubMid, "question.identity_faction"),
            "known faction is hidden from about_you submenu")
        T.falsy(findByID(hubMid, "question.identity_nickname"),
            "known nickname is hidden from about_you submenu")
        T.truthy(findByID(hubMid, "question.backstory.former_job"),
            "unknown 25-tier former_job is visible at fam=60")
        T.truthy(findByID(hubMid, "question.backstory.tragedy"),
            "75-tier tragedy is visible as next-tier at fam=60")

        -- 6. Repeat-ask escalation when player keeps asking via text input box
        local r1 = RepeatAsk.BuildKnownRepeatResponse("identity", "Elena Parker", knownCtx)
        local r2 = RepeatAsk.BuildKnownRepeatResponse("identity", "Elena Parker", knownCtx)
        local r3 = RepeatAsk.BuildKnownRepeatResponse("identity", "Elena Parker", knownCtx)
        T.equal(r1.tone, "direct", "1st repeat is a mild reminder")
        T.equal(r2.tone, "pointed", "2nd repeat is pointed/skeptical")
        T.equal(r3.tone, "annoyed", "3rd repeat is annoyed")
        T.contains(r3.fallback, "Elena Parker", "annoyed reply still states name")

        print("pnc_about_you_knowledge_hub_smoke: PASS")
    end)

    T.test("actor_reference_knowledge", function()
        -- Smoke test for PNC.ActorReference knowledge-gated name & pronoun resolution
        -- and anti-bleed integration with AudienceContext and BehaviorSuicide.
        -- uses shared kernel T
        T.addPackagePaths()

        PNC = PNC or {}
        PNC.Const = { PRESENCE_LIVE = "live" }
        PNC.Semantics = PNC.Semantics or {}
        PNC.Core = {
            Now = function() return 10000 end,
            IsAuthority = function() return true end,
        }

        T.load(T.path("ProjectHoomans", "shared", "PNC/Semantics/PNC_ActorReference.lua"))
        T.load(T.path("ProjectHoomans", "server", "PNC/Semantics/PNC_SemanticAudienceContext.lua"))
        T.load(T.path("ProjectHoomans", "shared", "PNC/Core/Behaviors/PNC_Behavior_Suicide.lua"))

        local Ref = PNC.ActorReference
        local Audience = PNC.Semantics.AudienceContext
        local Suicide = PNC.BehaviorSuicide

        local colonist = {
            id = "npc_colonist",
            name = "Marcus Reed",
            isFemale = false,
            colonyOwned = true,
            recruited = true,
            factionID = "player_colony",
            groupId = "grp_colony",
        }

        local fellowColonist = {
            id = "npc_fellow",
            name = "Elena Vance",
            isFemale = true,
            colonyOwned = true,
            recruited = true,
            factionID = "player_colony",
            groupId = "grp_colony",
        }

        local stranger = {
            id = "npc_stranger",
            name = "Catalina Morales",
            isFemale = true,
            colonyOwned = false,
            recruited = false,
            factionID = "roaming_strangers",
        }

        local player = {
            id = "player",
            isPlayer = true,
            name = "Jordan",
            key = "player:jordan",
            characterUUID = "uuid_jordan",
        }

        -- 1. Colonist <-> Stranger: NO name bleed in either direction, accurate pronouns
        T.equal(Ref.KnowsName(colonist, stranger), false, "colonist must not know stranger's name")
        T.equal(Ref.KnowsName(stranger, colonist), false, "stranger must not know colonist's name")
        T.equal(Ref.NameFor(colonist, stranger, { role = "reference" }), "stranger",
            "colonist referring to unknown stranger must use 'stranger'")
        T.equal(Ref.NameFor(stranger, colonist, { role = "vocative", unknownAddress = "friend" }), "friend",
            "stranger addressing unknown colonist must use fallback")

        local strangerTokens = Ref.BuildTokens(colonist, stranger, "victim", { role = "reference" })
        T.equal(strangerTokens["victim.name"], "stranger", "victim.name must not leak 'Catalina'")
        T.equal(strangerTokens["victim.known"], "false", "victim.known must be false")
        T.equal(strangerTokens["victim.subj"], "she", "pronouns must remain visually accurate")
        T.equal(strangerTokens["victim.poss"], "her", "possessive pronoun must remain visually accurate")

        -- 2. Colonist <-> Fellow Colonist: knows proper first name
        T.equal(Ref.KnowsName(colonist, fellowColonist), true, "colonists in same colony must know each other")
        T.equal(Ref.NameFor(colonist, fellowColonist, { role = "reference" }), "Elena",
            "colonist must use fellow colonist's first name")

        -- 3. Relationship familiarity unlocks name knowledge
        PNC.Relationships = {
            GetPair = function(a, b)
                if (a == "npc:npc_colonist" and b == "npc:npc_stranger")
                    or (a == "npc:npc_stranger" and b == "npc:npc_colonist")
                then
                    return { familiarity = 8 }
                end
                return nil
            end,
        }
        T.equal(Ref.KnowsName(colonist, stranger), true, "familiarity >= 5 must unlock name knowledge")
        T.equal(Ref.NameFor(colonist, stranger, { role = "reference" }), "Catalina",
            "familiar NPC must use known first name")
        PNC.Relationships = nil

        -- 4. AudienceContext prevents NPC -> Player & NPC -> Stranger name bleed
        local strangerToPlayer = Audience.Resolve(stranger, { player }, { includeNearbyPlayer = false })
        T.equal(strangerToPlayer.label, "friend", "unfamiliar stranger must not know player's name")

        local colonistToPlayer = Audience.Resolve(colonist, { player }, { includeNearbyPlayer = false })
        T.equal(colonistToPlayer.label, "Jordan", "recruited colonist must know player's name")

        local colonistToStranger = Audience.Resolve(colonist, { stranger }, { includeNearbyPlayer = false })
        T.equal(colonistToStranger.label, "stranger", "colonist must address unfamiliar stranger as 'stranger'")

        -- 5. BehaviorSuicide end-to-end: Colonist witness does NOT leak Stranger's name
        local delivered = {}
        stranger.alive = true
        stranger.presenceState = "live"
        stranger.x, stranger.y, stranger.z = 10, 10, 0
        stranger.equipment = { primary = { fullType = "Base.Pistol", isRanged = true, currentAmmoCount = 3 } }
        stranger.health = { state = "normal", body = { infection = { active = true, progress = 0.95 } } }

        colonist.alive = true
        colonist.presenceState = "live"
        colonist.x, colonist.y, colonist.z = 12, 10, 0

        PNC.Registry = {
            ForEach = function(fn) fn(stranger); fn(colonist) end,
            Get = function(id)
                if id == stranger.id then return stranger end
                if id == colonist.id then return colonist end
                return nil
            end,
        }
        PNC.Semantics.SpeechTransport = {
            ResolveLine = function(_, req)
                local t = req.tokens or {}
                if req.role == "suicide_resolve" then
                    return "Goodbye, " .. tostring(t["addressee.name"]), { poolID = req.poolID }
                elseif req.role == "suicide_intervene" then
                    return "Stop, " .. tostring(t["victim.name"]) .. "!", { poolID = req.poolID }
                elseif req.role == "suicide_mourn" then
                    return "Rest in peace, " .. tostring(t["victim.name"]) .. "... " .. tostring(t["victim.subj"]) .. " went out human.", { poolID = req.poolID }
                end
                return "ok", { poolID = req.poolID }
            end,
            Deliver = function(speaker, _, payload)
                delivered[#delivered + 1] = { speaker = speaker.id, role = payload.context.beatRole, text = payload.text }
                return 1
            end,
        }
        PNC.Health = {
            Kill = function(rec) rec.alive = false; return true end,
        }

        T.truthy(Suicide.TryTrigger(stranger, nil, "knox_critical", { now = 10000, force = true }),
            "stranger suicide must trigger")
        T.equal(delivered[1].text, "Goodbye, friend", "stranger must not know colonist's name 'Marcus'")

        Suicide.Tick(stranger, nil, 12300) -- intervene
        T.equal(delivered[2].text, "Stop, stranger!", "colonist must not know stranger's name 'Catalina'")

        Suicide.Tick(stranger, nil, 14600) -- insist
        Suicide.Tick(stranger, nil, 16700) -- comply
        Suicide.Tick(stranger, nil, 18600) -- execute
        Suicide.Tick(stranger, nil, 19500) -- shot_kill
        Suicide.Tick(colonist, nil, 21400) -- witness mourn
        local mournLine = delivered[#delivered].text
        T.equal(mournLine, "Rest in peace, stranger... she went out human.",
            "colonist mourning stranger must use 'stranger' + proper pronoun 'she', got: " .. tostring(mournLine))

        -- 6. Autonomous NPC-to-NPC cross-faction introduction via unified GroupBanter + ConversationDirector
        local ConvoDSL = require "PNC/ConvoEngine/ConvoDSL/ConvoDSL"
        local Catalog = require "PNC/ConvoEngine/Dialogue/ResponseCatalog"
        local diag = ConvoDSL.Reload("EN")
        T.equal(#(diag.errors or {}), 0,
            "EN ConvoBlocks (including social_identity_exchange.convo) must load cleanly: "
                .. table.concat(diag.errors or {}, "; "))
        local introPool = Catalog.Get("semantic.social.identity.ask_name_proactive")
        T.truthy(introPool and type(introPool.variants) == "table" and #introPool.variants >= 10,
            "semantic.social.identity.ask_name_proactive must contain stranger meeting variants")

        PNC.Semantics.DialogueBeats = PNC.Semantics.DialogueBeats or {}
        local Beats = PNC.Semantics.DialogueBeats
        local emittedIntro = {}
        Beats.RegisterHook = function() end
        Beats.Emit = function(eventName, payload)
            emittedIntro[#emittedIntro + 1] = { eventName = eventName, payload = payload }
            return true, "thread_intro_1"
        end
        T.load(T.path("ProjectHoomans", "server", "PNC/Semantics/Beats/PNC_SemanticBeats_GroupBanter.lua"))

        local pairFamiliarity = {}
        local function famKey(a, b) return tostring(a) .. "->" .. tostring(b) end
        PNC.Relationships = {
            GetFamiliarity = function(obsId, targetKey)
                return pairFamiliarity[famKey(obsId, targetKey)] or 0
            end,
            ApplyConversationEffect = function(obsId, targetKey, spec)
                local k = famKey(obsId, targetKey)
                pairFamiliarity[k] = (pairFamiliarity[k] or 0) + (tonumber(spec.familiarityDelta) or 0)
                return true
            end,
        }

        local npcA = { id = "npc_alpha", name = "Lucas Grant", factionID = "colony_a", x = 20, y = 20, z = 0 }
        local npcB = { id = "npc_beta",  name = "Nora Hayes",  factionID = "faction_b", x = 23, y = 20, z = 0 }
        T.equal(Ref.KnowsName(npcA, npcB), false, "different-faction NPCs must start as strangers")

        -- Case A: REFUSE keeps them as strangers (familiarity < 5)
        PNC.Semantics.ConversationDirector = {
            EvaluateCandidate = function() return true end,
            SelectSuggestionForNPC = function() return { speechAct = "REFUSE" } end,
            MarkSpoken = function() end,
            GetDensityProfile = function() return { cooldownScale = 1.0 } end,
        }
        Beats.ResetGroupBanterRuntime()
        local okRefuse = Beats.CheckGroupBanter(50000, {
            getGroups = function()
                return {
                    { teamKey = "colony_a", members = { npcA } },
                    { teamKey = "faction_b", members = { npcB } },
                }
            end,
        })
        T.truthy(okRefuse and #emittedIntro == 1, "cross-faction introduction must emit")
        T.equal(emittedIntro[1].payload.replyRole, "answer_meet_refuse", "REFUSE stance must use answer_meet_refuse")
        T.equal(Ref.KnowsName(npcA, npcB), false, "REFUSE must keep both NPCs as strangers")

        -- Case B: ACCEPT exchanges names and unlocks KnowsName in BOTH directions
        PNC.Semantics.ConversationDirector.SelectSuggestionForNPC = function()
            return { speechAct = "ACCEPT" }
        end
        Beats.ResetGroupBanterRuntime()
        local okAccept = Beats.CheckGroupBanter(300000, {
            getGroups = function()
                return {
                    { teamKey = "colony_a", members = { npcA } },
                    { teamKey = "faction_b", members = { npcB } },
                }
            end,
        })
        T.truthy(okAccept and #emittedIntro == 2, "second introduction after cooldown must emit")
        T.equal(emittedIntro[2].payload.replyRole, "answer_meet_real_name", "ACCEPT stance must use answer_meet_real_name")
        T.equal(Ref.KnowsName(npcA, npcB), true, "ACCEPT must unlock A -> B name knowledge")
        T.equal(Ref.KnowsName(npcB, npcA), true, "ACCEPT must unlock B -> A name knowledge")
        T.equal(Ref.NameFor(npcA, npcB, { role = "reference" }), "Nora", "A must now know B's first name")
        T.equal(Ref.NameFor(npcB, npcA, { role = "reference" }), "Lucas", "B must now know A's first name")
    end)

    T.test("backstory_knowledge_disclosure", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local SHARED = T.path("ProjectHoomans", "shared", "PNC/Core/")
        local SERVER = T.path("ProjectHoomans", "server", "PNC/")

        PsychopatzCore = {}
        PNC = {
            Core = {
                IsAuthority = function() return true end,
                GenerateID = (function()
                    local sequence = 0
                    return function(prefix)
                        sequence = sequence + 1
                        return tostring(prefix) .. ":" .. tostring(sequence)
                    end
                end)(),
                DeepCopy = function(value)
                    if type(value) ~= "table" then return value end
                    local output = {}
                    for key, item in pairs(value) do
                        output[key] = PNC.Core.DeepCopy(item)
                    end
                    return output
                end,
            },
        }

        ModData = {
            store = {},
            getOrCreate = function(key)
                ModData.store[key] = ModData.store[key] or {}
                return ModData.store[key]
            end,
        }

        T.load(SHARED .. "Relationships/PNC_EntityRef.lua")
        T.load(SHARED .. "Knowledge/PNC_KnowledgeRegistry.lua")
        T.load(SHARED .. "Knowledge/PNC_KnowledgeBuiltins.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Identity/PNC_Identity.lua")
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Conversation/Memory/PNC_ConversationMemory.lua"
        )

        local Memory = PNC.Conversation.Memory
        T.truthy(Memory.RegisterBackstory({
            id = "backstory.colonist.former_job.smoke_doctor",
            kind = "former_job", class = "colonist", value = "doctor", weight = 1,
        }), "former-job fixture registration")
        T.truthy(Memory.RegisterBackstory({
            id = "backstory.colonist.hometown.smoke_rosewood",
            kind = "hometown", class = "colonist", value = "Rosewood", weight = 1,
        }), "hometown fixture registration")

        local npc = {
            id = "npc:backstory:privacy",
            identitySeed = 77,
            identity = { seed = 77 },
            tacticalClass = "colonist",
        }
        local familiarityByCharacter = { char_a = 20, char_b = 80 }
        PNC.Registry = {
            Get = function(id)
                return tostring(id) == npc.id and npc or nil
            end,
            MarkDirty = function() end,
        }
        PNC.PlayerCharacters = {
            GetRegistryRecord = function(characterUUID)
                return { accountKey = "test-account", characterUUID = characterUUID }
            end,
        }
        PNC.Relationships = {
            Get = function(_, key)
                local parsed = PNC.EntityRef.Parse(key)
                local characterUUID = parsed and parsed.characterUUID or ""
                return {
                    familiarity = familiarityByCharacter[characterUUID] or 0,
                    approval = 0,
                }
            end,
        }

        T.load(SERVER .. "Knowledge/PNC_NPCKnowledgeService.lua")
        local Knowledge = PNC.NPCKnowledge

        local formerJobDescriptor = PNC.KnowledgeDescriptors.Get(
            "history.backstory.former_job"
        )
        local hometownDescriptor = PNC.KnowledgeDescriptors.Get(
            "history.backstory.hometown"
        )
        local hobbyDescriptor = PNC.KnowledgeDescriptors.Get(
            "history.backstory.hobby"
        )
        local fearDescriptor = PNC.KnowledgeDescriptors.Get(
            "history.backstory.fear"
        )
        T.equal(formerJobDescriptor.discovery.minimumFamiliarity, 25,
            "public former work uses the established familiarity milestone")
        T.equal(hometownDescriptor.discovery.minimumFamiliarity, 25,
            "public hometown uses the established familiarity milestone")
        T.equal(hobbyDescriptor.discovery.minimumFamiliarity, 50,
            "personal hobby uses the established familiarity milestone")
        T.equal(fearDescriptor.discovery.minimumFamiliarity, 75,
            "sensitive fear uses the established familiarity milestone")
        T.equal(fearDescriptor.privacy, "private",
            "sensitive backstory remains private")
        T.equal(fearDescriptor.discovery.allowInference, false,
            "sensitive backstory cannot be inferred")
        T.equal(fearDescriptor.discovery.allowObservation, false,
            "sensitive backstory cannot be observed")

        local preview = Knowledge.PreviewBackstory(
            "char_a", npc.id, "former_job"
        )
        T.equal(preview.allowed, false,
            "familiarity does not automatically authorize a private backstory fact")
        T.equal(preview.reason, "insufficient_familiarity",
            "private backstory gate lost its familiarity reason")
        T.equal(Knowledge.GetDescriptor(
            "char_a", npc.id, "history.backstory.former_job"
        ), nil, "familiarity did not auto-reveal former work")

        familiarityByCharacter.char_a = 25
        T.truthy(Knowledge.PreviewBackstory(
            "char_a", npc.id, "former_job"
        ).allowed, "public former work becomes eligible at familiarity 25")
        T.equal(Knowledge.GetDescriptor(
            "char_a", npc.id, "history.backstory.former_job"
        ), nil, "eligibility did not automatically discover former work")

        familiarityByCharacter.char_a = 50
        T.truthy(Knowledge.PreviewBackstory(
            "char_a", npc.id, "hobby"
        ).allowed, "personal hobby becomes eligible at familiarity 50")
        T.equal(Knowledge.PreviewBackstory(
            "char_a", npc.id, "fear"
        ).allowed, false, "sensitive fear is not eligible at familiarity 50")

        familiarityByCharacter.char_a = 75
        T.truthy(Knowledge.PreviewBackstory(
            "char_a", npc.id, "fear"
        ).allowed, "sensitive fear becomes eligible at familiarity 75")

        familiarityByCharacter.char_c = 40
        npc.social = { personality = { socialStyle = "friendly" } }
        T.truthy(Knowledge.PreviewBackstory(
            "char_c", npc.id, "former_job",
            { topicID = "backstory.former_job" }
        ).allowed, "friendly personality did not permit an eligible topic")
        npc.social.personality.socialStyle = "withdrawn"
        local guardedPreview = Knowledge.PreviewBackstory(
            "char_c", npc.id, "former_job",
            { topicID = "backstory.former_job" }
        )
        T.equal(guardedPreview.allowed, false,
            "withdrawn personality disclosed a private fact at the friendly threshold")
        T.equal(guardedPreview.reason, "personality_guarded",
            "withdrawn personality did not report its disclosure gate")
        familiarityByCharacter.char_c = 80
        local wrongTopicPreview = Knowledge.PreviewBackstory(
            "char_c", npc.id, "former_job",
            { topicID = "backstory.hobby" }
        )
        T.equal(wrongTopicPreview.allowed, false,
            "private disclosure ignored the conversation topic")
        T.equal(wrongTopicPreview.reason, "topic_mismatch",
            "private disclosure returned the wrong topic gate reason")
        npc.social = nil

        familiarityByCharacter.char_a = 80
        local disclosure = Knowledge.DiscloseBackstory(
            "char_a", npc.id, "job", { sourceEventID = "smoke:direct" }
        )
        T.truthy(disclosure, "authorized backstory disclosure failed")
        T.equal(disclosure.discovered.status, "confirmed",
            "direct backstory disclosure did not confirm evidence")
        T.equal(disclosure.discovered.value, "doctor",
            "backstory disclosure copied the wrong stable value")
        T.equal(disclosure.evidence.sourceType, "direct_disclosure",
            "backstory disclosure bypassed the ordinary evidence source")

        local snapshotA = Knowledge.BuildPlayerSnapshot("char_a", npc.id)
        local snapshotB = Knowledge.BuildPlayerSnapshot("char_b", npc.id)
        local foundFormerJob = false
        local foundHometown = false
        for _, category in ipairs(snapshotA.categories) do
            for _, descriptor in ipairs(category.descriptors) do
                T.equal(descriptor.identitySeed, nil,
                    "dossier descriptor leaked identity seed")
                T.equal(descriptor.facts, nil,
                    "dossier descriptor leaked generated biography")
                if descriptor.presentation.backstoryKind == "former_job" then
                    foundFormerJob = descriptor.value == "doctor"
                end
            end
        end
        T.truthy(foundFormerJob, "confirmed former work missing from player A dossier")
        T.equal(#snapshotB.categories, 0,
            "player B received player A's private backstory fact")

        local Facts = T.load(
            "ProjectHoomans", "shared", "PNC/ConvoEngine/Dialogue/Facts.lua"
        )
        T.load(
            "ProjectHoomans", "shared",
            "PNC/ConvoEngine/Dialogue/BackstoryFactSource.lua"
        )
        local hidden = Facts.Resolve({
            subject = "NPC_BACKSTORY", slots = { kind = "hometown" },
        }, nil, { npcRecord = npc, language = "EN" })
        T.equal(hidden.status, "unknown",
            "raw NPC record exposed an undisclosed backstory fact")
        T.equal(hidden.reason, "backstory_not_disclosed",
            "undisclosed backstory did not return an explicit uncertainty reason")

        local known = Facts.Resolve({
            subject = "NPC_BACKSTORY", slots = { kind = "former_job" },
        }, nil, { npcRecord = npc, npcKnowledge = snapshotA, language = "EN" })
        T.equal(known.status, "known",
            "authorized player snapshot was not usable by semantic dialogue")
        T.equal(known.content, "doctor",
            "semantic dialogue returned the wrong authorized backstory content")

        local llmFacts = Memory.BuildAuthorizedBackstoryFacts(
            npc, snapshotA, 10, "EN"
        )
        T.equal(#llmFacts, 1,
            "PBrainZ did not receive the player's authorized backstory projection")
        T.equal(llmFacts[1].content, "doctor",
            "PBrainZ received the wrong authorized backstory content")
        T.equal(llmFacts[1].authorized, true,
            "PBrainZ backstory fact was not marked as authorized")
        T.equal(Memory.BuildAuthorizedBackstoryFacts(npc, snapshotB, 10, "EN")[1], nil,
            "PBrainZ received undisclosed facts from the raw NPC record")

        familiarityByCharacter.char_b = 80
        local secondDisclosure = Knowledge.DiscloseBackstory(
            "char_b", npc.id, "hometown", { sourceEventID = "smoke:hometown" }
        )
        T.truthy(secondDisclosure, "player B could not disclose a separate fact")
        snapshotB = Knowledge.BuildPlayerSnapshot("char_b", npc.id)
        T.truthy(#snapshotB.categories > 0,
            "player B dossier did not receive its own disclosed fact")
        T.equal(Knowledge.GetDescriptor(
            "char_a", npc.id, "history.backstory.hometown"
        ), nil, "player B disclosure contaminated player A knowledge")

        local translation = {
            UI_PNC_KnowledgeFact_BackstoryFormerJob = "Former work",
            UI_PNC_KnowledgeFact_BackstoryHometown = "Dating trabaho",
        }
        getText = function(key)
            return translation[key] or key
        end
        T.load(
            "ProjectHoomans", "client", "PNC/UI/Knowledge/PNC_KnowledgePresentation.lua"
        )
        local Presentation = PNC.KnowledgePresentation
        local rows = Presentation.BuildDossierRows(snapshotA)
        local formerRow
        for _, section in ipairs(rows) do
            for _, row in ipairs(section.rows) do
                if row.descriptorID == "history.backstory.former_job" then
                    formerRow = row
                end
            end
        end
        T.truthy(formerRow, "confirmed backstory fact missing from dossier rows")
        T.equal(formerRow.label, "Former work",
            "EN backstory dossier label was not translated")
        T.equal(formerRow.value, "Doctor",
            "confirmed backstory dossier should display the value alone")

        local suspectedSnapshot = {
            categories = {{
                id = "history",
                descriptors = {{
                    descriptorID = "history.backstory.hometown",
                    valueType = "text_enum",
                    value = "Muldraugh",
                    content = "Muldraugh",
                    status = "suspected",
                    confidence = .45,
                    primarySource = "trusted_gossip",
                    presentation = {
                        backstoryKind = "hometown",
                        labelKey = "UI_PNC_KnowledgeFact_BackstoryHometown",
                    },
                }},
            }},
        }
        local suspectedFact = Facts.Resolve({
            subject = "NPC_BACKSTORY", slots = { kind = "hometown" },
        }, nil, {
            npcRecord = npc,
            npcKnowledge = suspectedSnapshot,
            language = "EN",
        })
        T.equal(suspectedFact.status, "suspected",
            "suspected backstory evidence did not remain uncertain")
        T.equal(suspectedFact.content, "Muldraugh",
            "suspected player observation was replaced by canonical private truth")
        local suspectedRows = Presentation.BuildDossierRows(suspectedSnapshot)
        T.equal(suspectedRows[1].rows[1].label, "Dating trabaho",
            "TL backstory dossier label was not translated")
        T.equal(suspectedRows[1].rows[1].value, "Possibly Muldraugh",
            "suspected backstory dossier status was not rendered as uncertain")

        local familyDescriptor = "history.backstory.family_background"
        for _, entry in ipairs({
            { id = "backstory.shared.family_background.only_child", value = "only_child" },
            { id = "backstory.shared.family_background.siblings", value = "grew_up_with_siblings" },
        }) do
            entry.kind = "family_background"
            entry.class = "shared"
            Memory.RegisterBackstory(entry)
        end
        local metadata = Memory.EnsureBackstoryMetadata(npc)
        metadata.selections.family_background = "backstory.shared.family_background.only_child"
        T.equal(Memory.GetBackstory(npc, "family_background").value, "only_child",
            "only-child stories remain valid without starting sibling metadata")
        T.truthy(Knowledge.Disclose("char_a", npc.id, familyDescriptor, {}),
            "seed a previously learned only-child fact")
        for _, kind in ipairs({ "brother", "sister" }) do
            npc.generation = { source = "starting_companion_trait", relationshipKind = kind }
            T.equal(Memory.GetBackstory(npc, "family_background").value, "grew_up_with_siblings",
                "starting sibling overrides the contradictory background")
            T.equal(Memory.GetBackstoryProfile(npc).facts.family_background.value,
                "grew_up_with_siblings", "full backstory profile agrees with the family fact")
            local learned = Knowledge.BuildPlayerSnapshot("char_a", npc.id)
            T.equal(Presentation.GetKnownValue(learned, familyDescriptor), "grew_up_with_siblings",
                "previously learned only-child fact displays the corrected background")
            local unlearned = Knowledge.BuildPlayerSnapshot("char_b", npc.id)
            T.equal(Presentation.GetFact(unlearned, familyDescriptor), nil,
                "family correction does not discover facts for another player")
        end

        local relativeDead = false
        PNC.PlayerContext = {
            Resolve = function(player) return { characterUUID = player.characterUUID } end,
        }
        PNC.PlayerCharacters.GetRegistryRecord = function(uuid)
            if uuid == "char_a" then return { forename = "Robin", surname = "Sage" } end
        end
        PNC.PlayerCharacters.IsCharacterDead = function(uuid)
            return uuid == "char_a" and relativeDead
        end
        npc.generation.playerCharacterUUID = "char_a"
        local originalRelative = { characterUUID = "char_a" }
        local stranger = { characterUUID = "char_b" }
        local livingProfile = Knowledge.BuildPlayerSnapshotForPlayer(originalRelative, npc.id)
        T.equal(livingProfile.startingFamily.kind, "Sibling", "reciprocal starting relationship")
        T.equal(livingProfile.startingFamily.name, "Robin Sage", "family uses the original character's name")
        T.equal(livingProfile.startingFamily.deceased, false, "living relative shown without death status")
        T.equal(Knowledge.BuildPlayerSnapshotForPlayer(stranger, npc.id).startingFamily, nil,
            "an undiscovered relationship does not expose the relative")
        T.truthy(Knowledge.RecordEvidence({ characterUUID = "char_b", npcID = npc.id,
            descriptorID = "history.relationship", sourceType = "direct_disclosure",
            strength = 1, reliability = 1, payload = { observedValue = "sister" },
        }), "second character learns the starting relationship")
        relativeDead = true
        local bereaved = Knowledge.BuildPlayerSnapshotForPlayer(stranger, npc.id)
        T.equal(bereaved.startingFamily.name, "Robin Sage", "relative stays named after death")
        T.equal(bereaved.startingFamily.deceased, true, "saved death updates the family row")
    end)

    T.test("conduct_saturation_baseline", function()
        -- C0A characterization of the production conduct evidence boundary.
        -- All records live in this disposable in-memory registry only.
        -- uses shared kernel T
        local ROOT = T.path("ProjectHoomans", "shared", "PNC/Core/")

        PNC = {}
        T.load(ROOT .. "Relationships/PNC_EntityRef.lua")
        T.load(ROOT .. "Conduct/PNC_ConductConstants.lua")
        T.load(ROOT .. "Conduct/PNC_ConductTypes.lua")
        T.load(ROOT .. "Conduct/PNC_ConductMath.lua")

        local Types = PNC.ConductTypes
        local Math = PNC.ConductMath
        local Constants = PNC.ConductConstants
        local entityKey = "npc:c0a_saturation"
        local subjectKey = "player:Patrick:char_c0a"

        PNC.Core = {
            IsAuthority = function() return true end,
        }
        PNC.Registry = {
            records = {},
            Get = function(id) return PNC.Registry.records[id] end,
            MarkDirty = function() end,
        }

        local record = {
            id = "c0a_saturation",
            social = { conduct = Types.NewConductRecord() },
        }
        PNC.Registry.records[record.id] = record

        local function makeEvidence(id, strength, permanent, ownerKey)
            return Types.NewConductEvidence({
                id = "conduct:c0a:" .. tostring(id),
                eventID = "social:c0a_saturation",
                eventType = "c0a_saturation_baseline",
                actorKey = ownerKey or entityKey,
                subjectKey = subjectKey,
                createdAt = tonumber(id) or 0,
                effects = { compassion = 1 },
                strength = strength,
                decayPerDay = 0,
                permanent = permanent == true,
                visibility = "direct",
            })
        end

        -- One permanent plus 63 strong temporary records fills the current limit.
        record.social.conduct.evidence[1] = makeEvidence(1, 1, true)
        for index = 2, Constants.EVIDENCE_LIMIT do
            record.social.conduct.evidence[index] = makeEvidence(index, 1, false)
        end

        T.equal(#record.social.conduct.evidence, Constants.EVIDENCE_LIMIT,
            "saturation fixture reaches current evidence limit")

        T.load(
            T.path("ProjectHoomans", "server", "PNC/Social/PNC_ConductService.lua")
        )
        local accepted, reason = PNC.Conduct.AddEvidence(entityKey, {
            id = "conduct:c0a:new_weak",
            eventID = "social:c0a_saturation",
            eventType = "c0a_saturation_baseline",
            actorKey = entityKey,
            subjectKey = subjectKey,
            createdAt = 100,
            effects = { compassion = 1 },
            strength = 0.01,
            decayPerDay = 0,
            visibility = "direct",
        })
        T.equal(accepted, false, "weak new evidence is not accepted at capacity")
        T.equal(reason, "evidence_pruned_by_limit",
            "current worker reports evidence_pruned_by_limit")
        T.equal(#record.social.conduct.evidence, Constants.EVIDENCE_LIMIT,
            "rejected evidence does not mutate disposable owner")

        local pruned, removed, withinLimit = Math.PruneEvidence(
            record.social.conduct, 100, Constants.EVIDENCE_LIMIT
        )
        T.equal(removed, 0, "already bounded record has no additional removals")
        T.equal(withinLimit, true, "bounded record remains within limit")
        T.truthy(pruned.evidence[1].permanent,
            "permanent evidence is retained by pruning")

        local permanentEntityKey = "npc:c0a_permanent"
        local permanentRecord = {
            id = "c0a_permanent",
            social = { conduct = Types.NewConductRecord() },
        }
        PNC.Registry.records[permanentRecord.id] = permanentRecord
        for index = 1, Constants.EVIDENCE_LIMIT do
            permanentRecord.social.conduct.evidence[index] =
                makeEvidence(index, 1, true, permanentEntityKey)
        end

        local permanentAccepted, permanentReason = PNC.Conduct.AddEvidence(permanentEntityKey, {
            id = "conduct:c0a:new_permanent",
            eventID = "social:c0a_saturation",
            eventType = "c0a_saturation_baseline",
            actorKey = permanentEntityKey,
            subjectKey = subjectKey,
            createdAt = 101,
            effects = { compassion = 1 },
            strength = 1,
            decayPerDay = 0,
            permanent = true,
            visibility = "direct",
        })
        T.equal(permanentAccepted, false, "permanent overflow is not accepted")
        T.equal(permanentReason, "permanent_evidence_limit",
            "permanent overflow has a distinct current rejection")
    end)

    T.test("conduct", function()
        -- uses shared kernel T
        local ROOT =
            T.path("ProjectHoomans", "shared", "PNC/Core/")

        PNC = {}
        T.load(ROOT .. "Relationships/PNC_EntityRef.lua")
        T.load(ROOT .. "Conduct/PNC_ConductConstants.lua")
        T.load(ROOT .. "Conduct/PNC_ConductTypes.lua")
        T.load(ROOT .. "Conduct/PNC_ConductMath.lua")
        T.load(ROOT .. "Conduct/PNC_ConductDefinitions.lua")

        local Types = PNC.ConductTypes
        local Math = PNC.ConductMath
        local Constants = PNC.ConductConstants
        local actor = "player:Patrick:char_test"
        local subject = "npc:npc_test"

        local neutral = Types.NewConductRecord()
        T.equal(neutral.schemaVersion, 1, "conduct schema")
        for _, dimension in ipairs(Constants.DIMENSIONS) do
            T.equal(neutral.scores[dimension], 0, "neutral " .. dimension)
        end

        local repaired = Types.NormalizeConductRecord({
            scores = {
                reliability = 500,
                generosity = -500,
                compassion = 0 / 0,
                courage = math.huge,
            },
            baseline = {
                reliability = 500,
                generosity = -500,
                compassion = 0 / 0,
                courage = math.huge,
            },
        })
        T.equal(repaired.scores.reliability, 100, "upper clamp")
        T.equal(repaired.scores.generosity, -100, "lower clamp")
        T.equal(repaired.scores.compassion, 0, "NaN repair")
        T.equal(repaired.scores.courage, 0, "infinity repair")

        local evidence = Types.NewConductEvidence({
            id = "conduct:social:test:" .. actor,
            eventID = "social:test",
            eventType = "saved_from_incapacitation",
            actorKey = actor,
            subjectKey = subject,
            createdAt = 0,
            effects = { compassion = 8, courage = 5, ignored = 99 },
            strength = 1,
            decayPerDay = 0.25,
            visibility = "direct",
            shareable = true,
            tags = { rescue = true, invalid = false },
        })
        T.truthy(evidence, "valid evidence")
        T.equal(evidence.effects.ignored, nil, "unknown effect ignored")
        T.equal(evidence.tags.rescue, true, "map tag")
        T.equal(Types.NewConductEvidence({
            id = "bad",
            eventID = "not_social",
            actorKey = actor,
            subjectKey = subject,
            effects = { courage = 1 },
        }), nil, "invalid evidence rejected")
        T.near(Math.CalculateEvidenceStrengthAtTime(evidence, 48), 0.5, 0.00001, "deterministic decay")
        evidence.permanent = true
        T.near(Math.CalculateEvidenceStrengthAtTime(evidence, 480), 1, 0.00001, "permanent evidence")

        local many = Types.NewConductRecord()
        for index = 1, 66 do
            many.evidence[#many.evidence + 1] =
                Types.NewConductEvidence({
                    id = "conduct:social:limit:" .. index .. ":" .. actor,
                    eventID = "social:limit:" .. index,
                    eventType = "test",
                    actorKey = actor,
                    subjectKey = subject,
                    createdAt = index,
                    effects = { reliability = 1 },
                    strength = index == 1 and 1 or index / 100,
                    decayPerDay = 0,
                    permanent = index == 1,
                    visibility = "private",
                })
        end
        many, _, within = Math.PruneEvidence(many, 66, 64)
        T.equal(within, true, "evidence limit")
        T.equal(#many.evidence, 64, "evidence count")
        local permanentFound = false
        local weakestFound = false
        for _, item in ipairs(many.evidence) do
            permanentFound = permanentFound or item.permanent
            weakestFound = weakestFound
                or item.id == "conduct:social:limit:2:" .. actor
        end
        T.equal(permanentFound, true, "permanent preserved")
        T.equal(weakestFound, false, "weakest temporary removed")

        local calculated = Types.NewConductRecord({
            evidence = {
                Types.NewConductEvidence({
                    id = "conduct:social:score:" .. actor,
                    eventID = "social:score",
                    eventType = "test",
                    actorKey = actor,
                    subjectKey = subject,
                    createdAt = 0,
                    effects = { compassion = 8 },
                    strength = 1,
                    decayPerDay = 0.25,
                    visibility = "direct",
                }),
            },
        })
        calculated = Math.Recalculate(calculated, 48)
        T.near(calculated.scores.compassion, 4, 0.00001, "derived score")

        T.equal(PNC.ConductDefinitions.treated_wound.effects.compassion,
            2, "treatment mapping")
        T.equal(PNC.ConductDefinitions.abandoned_in_combat
            .effects.groupLoyalty, -8, "abandonment mapping")
    end)

    T.test("core_social_convergence", function()
        -- uses shared kernel T
        T.load("tests/support/npc_foundation_fixture.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Travel/PNC_Travel.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Relationships/PNC_RelationshipTypes.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Relationships/PNC_RelationshipConstants.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Persistence/PNC_Persistence_CoreSocial.lua")
        T.load("ProjectHoomans", "server", "PNC/Social/RelationshipService/PNC_RelationshipService_Context.lua")
        T.load("ProjectHoomans", "server", "PNC/Social/RelationshipService/PNC_RelationshipService_Commit.lua")
        T.load("ProjectHoomans", "server", "PNC/Social/RelationshipService/PNC_RelationshipService_Queries.lua")

        local CoreActors = require "PsychopatzCore/Actors/PsychopatzActors"
        local Social = CoreActors.Social
        local Adapter = PNC.Persistence.CoreSocial

        -- Set up isolated Core registry
        local registry = CoreActors.NewRegistry()
        PsychopatzCore = PsychopatzCore or {}
        PsychopatzCore.Actors = CoreActors
        PsychopatzCore.Actors.DefaultRegistry = registry

        -- 1. Create a Core actor representing an NPC
        local actor, createErr = registry:Create({
            actorId = "actor:converged:trader",
            identitySeed = "seed-converged-trader",
            archetypeID = "trader.resident",
            providerLease = { leaseID = "lease:converged:1", provider = "DTAbstract", owner = "DynamicTrading" },
        })
        T.truthy(actor, createErr)

        local playerKey = "player:online:42"

        -- 2. Populate initial Core social state with both Hoomans and DT extensions
        local committedSocial, commitErr = registry:Commit(actor.actorId, {
            social = {
                relationships = {
                    [playerKey] = {
                        approval = 20,
                        respect = 15,
                        familiarity = 10,
                        extensions = {
                            ["ProjectHoomans"] = {
                                baselineApproval = 5,
                                baselineRespect = 5,
                                state = "neutral",
                                bond = { schemaVersion = 1, class = "friend", stage = "candidate" },
                            },
                            ["DynamicTrading"] = {
                                commercialReliability = 90,
                                totalTrades = 3,
                            },
                        },
                    },
                },
            },
        })
        T.truthy(committedSocial, commitErr)

        -- 3. Mock PNC Registry record pointing to this Core actor
        local mockRecord = {
            id = "npc:converged:trader",
            coreActorID = "actor:converged:trader",
            alive = true,
            social = Adapter.FromCoreSocial(committedSocial.social),
        }
        PNC.Registry = PNC.Registry or {}
        PNC.Registry.Get = function(id)
            if id == mockRecord.id then return mockRecord end
            return nil
        end
        PNC.Registry.MarkDirty = function() end

        -- 4. Hoomans queries relationship through RelationshipService.Get
        local hoomansRel, getReason = PNC.Relationships.Get("npc:converged:trader", playerKey)
        T.truthy(hoomansRel, getReason)
        T.equal(hoomansRel.approval, 20, "Hoomans reads Core approval")
        T.equal(hoomansRel.respect, 15, "Hoomans reads Core respect")
        T.equal(hoomansRel.familiarity, 10, "Hoomans reads Core familiarity")
        T.equal(hoomansRel.bond.class, "friend", "Hoomans reads bond from extension")

        -- 5. Dynamic Trading executes a trade with this trader
        package.path = "../DynamicTrading/Contents/mods/DTCommon/" .. T.runtime("ProjectHoomans") .. "/media/lua/shared/?.lua;" .. package.path
        T.load("../DynamicTrading/Contents/mods/DTCommon/" .. T.runtime("ProjectHoomans") .. "/media/lua/shared/DTCommon/DTCommon_CoreActorPolicy.lua")
        local DTPolicy = DTCommon.CoreActorPolicy

        local playerObj = {
            getOnlineID = function() return 42 end,
        }
        local traderDTRecord = {
            ca = {
                actorID = "actor:converged:trader",
                relationshipPricing = true,
                priceBias = 0.0,
            },
        }

        -- DT records trade event
        local dtUpdatedSocial, tradeErr = DTPolicy.RecordTradeEvent(traderDTRecord, playerObj, {
            requestID = "req-converged-trade",
            approvalDelta = 8,
            familiarityDelta = 6,
            totalValue = 200,
        })
        T.truthy(dtUpdatedSocial, tradeErr)

        -- 6. Hoomans queries relationship again: observes updated Core approval & familiarity!
        local hoomansRelAfterTrade, getReason2 = PNC.Relationships.Get("npc:converged:trader", playerKey)
        T.truthy(hoomansRelAfterTrade, getReason2)
        T.equal(hoomansRelAfterTrade.approval, 28, "Hoomans immediately observes DT trade approval boost")
        T.equal(hoomansRelAfterTrade.familiarity, 16, "Hoomans immediately observes DT trade familiarity boost")
        T.equal(hoomansRelAfterTrade.bond.class, "friend", "Hoomans bond preserved after DT trade")

        -- 7. Check Core extensions: both Hoomans and DT extensions are intact!
        local updatedActor = registry:Get("actor:converged:trader")
        local coreRel = updatedActor.social.relationships[playerKey]
        T.equal(coreRel.approval, 28, "canonical Core approval is 28")
        T.equal(coreRel.extensions.ProjectHoomans.bond.class, "friend", "Hoomans bond intact in Core")
        T.equal(coreRel.extensions.DynamicTrading.totalTrades, 4, "DT total trades incremented in Core")
    end)

    T.test("injury_witness_observation", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local observer = { id = "neutral", name = "Casey", x = 0, y = 0, factionID = "neutral" }
        local injured = { id = "injured", name = "Riley", x = 2, y = 0, factionID = "other",
            health = { body = { openWoundCount = 1 } } }
        local liveBody = {}
        local los, sent, delivery = true, 0, 1
        local profile = {
            injuryRevision = 1, totalWoundCount = 1, woundCountBand = "single",
            woundLabel = "laceration", partToken = "arm", partId = "UpperArm_L", bodyRegion = "arm",
            selectedWound = { bodyPart = "UpperArm_L", woundType = "laceration", bleedingBand = "heavy" },
        }
        PNC = {
            Registry = { GetLiveZombie = function(id) if id == injured.id then return liveBody end end },
            Perception = { CanSeeWorldObject = function(_, target)
                T.equal(target, liveBody, "visibility accepts a live target, not a record")
                return los
            end },
            SpatialIndex = { QueryNPCs = function() return { observer, injured } end },
            Semantics = { CombatTargetCallouts = {
                ClassifyActorWoundProfile = function() return profile end,
            } },
        }

        local S = require "PNC/Semantics/PNC_SemanticCombatTargetCallouts_SituationQuery"
        require "PNC/Semantics/PNC_SemanticCombatTargetCallouts_VisibleObservation"
        S.ValidateInjuryLine = function(text) return text end
        S.ResolveSemanticLine = function(_, _, _, _, _, _, _, options) return options.replyRole end
        S.DeliverBark = function()
            sent = sent + delivery
            return delivery
        end
        los = false
        T.falsy(S.OnVisibleConditionObserved(observer, injured, 1), "obstructed witness stays silent")
        los, delivery = true, 0
        T.falsy(S.OnVisibleConditionObserved(observer, injured, 2), "rejected delivery does not advance history")
        delivery = 1
        T.truthy(S.OnInjuryEncounterCellChanged(observer, 3), "neutral NPC notices an injury on encounter")
        T.equal(sent, 1, "an encounter delivers one Beat")
        T.falsy(S.OnInjuryEncounterCellChanged(observer, 4), "unchanged injury stays silent")
        profile.injuryRevision, profile.totalWoundCount, profile.woundCountBand = 2, 2, "multiple"
        T.truthy(S.OnInjuryEncounterCellChanged(observer, 5), "new wounds can be noticed")
        T.truthy(S.OnInjuryEncounterCellChanged(observer, 86400005), "an unchanged injury is eligible the next day")

        profile.selectedWound = { bandaged = true, bandageDirty = true, woundType = "bite", ordinaryInfection = true }
        profile.injuryRevision = 3
        local ok, variant = S.OnVisibleConditionObserved(observer, injured, 86400006)
        T.truthy(ok, "dirty dressing transition is visible")
        T.equal(variant, "dirty_bandage", "a dressing does not reveal the bite or infection underneath")
        T.falsy(S.ResolveObserverEpistemicPolicy({ skills = { FirstAid = 5 } }, injured, {}).canStatePreciseDiagnosis,
            "medical skill alone does not establish a diagnosis")

        profile.selectedWound.bandageDirty = false
        profile.selectedWound.bandageType = "Base.Bandage"
        profile.selectedWound.treatmentState = "bandaged"
        local clean, _, cleanBeat = S.OnVisibleConditionObserved(observer, injured, 86400007)
        T.truthy(clean)
        T.contains(cleanBeat.text, "a bandage")
        profile.selectedWound.bandageType = "Base.DenimStrips"
        local changed, _, changedBeat = S.OnVisibleConditionObserved(observer, injured, 86400008)
        T.truthy(changed, "a visibly different dressing makes observation eligible")
        T.equal(changedBeat.changeReason, "treatment_changed")
        T.contains(changedBeat.text, "a strip of denim")
        T.falsy(S.OnVisibleConditionObserved(observer, injured, 86400009), "unchanged material stays silent")

        for i = 1, 12 do
            S.RecordWitnessObservation(observer, { id = "other-" .. i }, profile, 86400007)
        end
        T.truthy(S.EvaluateWitnessObservationGate(observer, injured, profile, 86400008), "oldest observation is evicted")
    end)

    T.test("kinsey_social_profile", function()
        -- uses shared kernel T
        T.addPackagePaths()

        T.load(T.path("ProjectHoomans", "shared", "PNC/Core/Identity/PNC_Identity.lua"))
        T.load(T.path("ProjectHoomans", "shared", "PNC/Core/Relationships/PNC_RelationshipConstants.lua"))
        T.load(T.path("ProjectHoomans", "shared", "PNC/Core/Relationships/PNC_SocialProfileConstants.lua"))
        T.load(T.path("ProjectHoomans", "shared", "PNC/Core/Relationships/PNC_SocialProfileGenerator.lua"))
        T.load(T.path("ProjectHoomans", "shared", "PNC/Core/Relationships/PNC_SocialProfileTypes.lua"))
        T.load(T.path("ProjectHoomans", "shared", "PNC/Core/Relationships/PNC_SocialProfileMath.lua"))
        T.load(T.path("ProjectHoomans", "shared", "PNC/Core/Relationships/PNC_RelationshipProposalPolicy.lua"))

        local Types = PNC.SocialProfileTypes
        local Generator = PNC.SocialProfileGenerator
        local Math = PNC.SocialProfileMath
        local Policy = PNC.RelationshipProposalPolicy

        -- Backward-compatible default mapping from legacy orientation without kinsey.
        local straightProfile = Types.NormalizePlayerSocialProfile({ orientation = "straight" })
        T.equal(straightProfile.kinsey, 0, "legacy straight normalizes to Kinsey 0")
        local biProfile = Types.NormalizePlayerSocialProfile({ orientation = "bisexual" })
        T.equal(biProfile.kinsey, 3, "legacy bisexual normalizes to Kinsey 3")
        local gayProfile = Types.NormalizePlayerSocialProfile({ orientation = "gay" })
        T.equal(gayProfile.kinsey, 6, "legacy gay normalizes to Kinsey 6")

        -- Explicit Kinsey override derives matching coarse orientation.
        local kinsey1 = Types.NormalizePlayerSocialProfile({ kinsey = 1 })
        T.equal(kinsey1.kinsey, 1, "explicit Kinsey 1 preserved")
        T.equal(kinsey1.orientation, "straight", "Kinsey 1 maps to straight coarse label")
        local kinsey5 = Types.NormalizePlayerSocialProfile({ kinsey = 5 })
        T.equal(kinsey5.kinsey, 5, "explicit Kinsey 5 preserved")
        T.equal(kinsey5.orientation, "gay", "Kinsey 5 maps to gay coarse label")

        -- Continuous attraction weights: 0 blocks same-gender, 6 blocks opposite-gender, 1..5 scale smoothly.
        T.equal(Math.AttractionWeight(straightProfile, "female", "female"), 0,
            "Kinsey 0 has zero same-gender attraction")
        T.equal(Math.AttractionWeight(straightProfile, "female", "male"), 1,
            "Kinsey 0 has full opposite-gender attraction")
        T.equal(Math.AttractionWeight(gayProfile, "male", "male"), 1,
            "Kinsey 6 has full same-gender attraction")
        T.equal(Math.AttractionWeight(gayProfile, "male", "female"), 0,
            "Kinsey 6 has zero opposite-gender attraction")
        T.truthy(Math.AttractionWeight(kinsey1, "female", "female") > 0,
            "Kinsey 1 allows incidental same-gender attraction")
        T.truthy(Math.AttractionWeight(kinsey1, "female", "female")
            < Math.AttractionWeight(biProfile, "female", "female"),
            "Kinsey 1 same-gender attraction is lower than Kinsey 3")
        T.truthy(Math.AttractionWeight(kinsey5, "male", "female") > 0,
            "Kinsey 5 allows incidental opposite-gender attraction")

        -- Mutual attraction weight requires both sides > 0.
        T.equal(Math.MutualAttractionWeight(straightProfile, "female", gayProfile, "female"), 0,
            "mutual attraction is 0 when one side has 0 attraction")
        T.truthy(Math.MutualAttractionWeight(kinsey1, "female", kinsey5, "female") > 0,
            "Kinsey 1 and Kinsey 5 have non-zero mutual same-gender attraction")

        -- AcceptanceProbability scales smoothly with attractionWeight.
        local rel = { approval = 80, respect = 70, familiarity = 60 }
        local npcProf = { romanceStyle = "neutral", socialStyle = "neutral" }
        local pLow = Policy.AcceptanceProbability(rel, npcProf, 0.17)
        local pHigh = Policy.AcceptanceProbability(rel, npcProf, 1.0)
        T.equal(Policy.AcceptanceProbability(rel, npcProf, 0), 0,
            "zero attraction weight yields zero acceptance probability")
        T.truthy(pLow > 0 and pLow < pHigh,
            "lower Kinsey attraction yields lower acceptance probability than full attraction")

        -- Generator deterministically rolls Kinsey within 0..6 and respects overrides.
        local gen = Generator.Generate(4242, "General")
        T.truthy(gen.kinsey >= 0 and gen.kinsey <= 6, "generated Kinsey is bounded 0..6")
        local genOverride = Generator.Generate(4242, "General", { kinsey = 4 })
        T.equal(genOverride.kinsey, 4, "generator respects Kinsey override")
        T.equal(genOverride.orientation, "bisexual", "generator syncs orientation from Kinsey override")

        -- PersonalityChemistry returns bounded [-1, 1] and rewards compatible sociable pairs.
        local warmA = { compassion = 0.8, sociability = 0.8, aggression = 0.2, loyalty = 0.8, socialStyle = "friendly" }
        local warmB = { compassion = 0.75, sociability = 0.8, aggression = 0.2, loyalty = 0.75, socialStyle = "friendly" }
        local harsh = { compassion = 0.1, sociability = 0.2, aggression = 0.9, loyalty = 0.2, socialStyle = "withdrawn" }
        local chemGood = Math.PersonalityChemistry(warmA, warmB)
        local chemBad = Math.PersonalityChemistry(warmA, harsh)
        T.truthy(chemGood > chemBad, "compatible friendly personalities have higher chemistry than mismatched aggressive ones")
    end)

    T.test("knowledge", function()
        -- uses shared kernel T
        local SHARED = T.path("ProjectHoomans", "shared", "PNC/Core/")
        local SERVER = T.path("ProjectHoomans", "server", "PNC/")

        local function safe(value, seen)
            if type(value) ~= "table" then return end
            if getmetatable(value) then error("metatable persisted") end
            seen = seen or {}; if seen[value] then error("cycle persisted") end; seen[value] = true
            for key, item in pairs(value) do
                if type(key) ~= "string" and type(key) ~= "number" then error("unsafe key") end
                safe(item, seen)
            end
            seen[value] = nil
        end

        PNC = { Core = {
            GenerateID = (function() local id = 0; return function(prefix) id = id + 1; return prefix .. ":" .. id end end)(),
            DeepCopy = function(value) if type(value) ~= "table" then return value end local out = {}; for key, item in pairs(value) do out[key] = PNC.Core.DeepCopy(item) end; return out end,
        } }
        ModData = { store = {}, getOrCreate = function(key) ModData.store[key] = ModData.store[key] or {}; return ModData.store[key] end }
        T.load(SHARED .. "Relationships/PNC_EntityRef.lua")
        T.load(SHARED .. "Knowledge/PNC_KnowledgeRegistry.lua")
        T.load(SHARED .. "Knowledge/PNC_KnowledgeBuiltins.lua")

        local npc = { id = "npc_russell", name = "Burton Gilmore",
            generation = { relationshipKind = "brother" }, social = { personality = {
            orientation = "gay", foodPreference = "spicy", romanceStyle = "reserved", jealousyStyle = "normal", socialStyle = "friendly",
            compassion = .82, sociability = .31, forgiveness = .60, bravery = .91, materialism = .20, aggression = .15, loyalty = .88,
        } } }
        PNC.Registry = { Get = function(id) return tostring(id) == npc.id and npc or nil end }
        PNC.Identity = {
            GetCharacterSummary = function(record)
                return { displayName = record and record.name }
            end,
        }
        local characterUUID
        local identityEnsureCalls = 0
        local identitySaveCalls = 0
        PNC.PlayerCharacters = {
            GetRegistryRecord = function(uuid)
                return (uuid == "char_a" or uuid == "char_recovered")
                    and { accountKey = "Patrick", accountIdentity = "Patrick" } or nil
            end,
            GetCharacterUUID = function() return characterUUID end,
            EnsureIdentity = function(_, context)
                identityEnsureCalls = identityEnsureCalls + 1
                T.equal(context.callback, "knowledge_disclosure",
                    "disclosure owns identity recovery callback")
                characterUUID = "char_a"
                return characterUUID, "new_identity"
            end,
            Save = function()
                identitySaveCalls = identitySaveCalls + 1
                return true
            end,
        }
        PNC.PlayerContext = {
            Resolve = function(_, reason)
                if not characterUUID then
                    identityEnsureCalls = identityEnsureCalls + 1
                    T.equal(reason, "knowledge_disclosure",
                        "disclosure owns identity recovery callback")
                    characterUUID = "char_a"
                end
                return {
                    accountKey = "Patrick",
                    characterUUID = characterUUID,
                    entityKey = "player:Patrick:" .. characterUUID,
                    bindingRevision = 1,
                }
            end,
        }
        PNC.Relationships = { Get = function() return { familiarity = 50, approval = 25 } end }
        T.load(SERVER .. "Knowledge/PNC_NPCKnowledgeService.lua")
        local Knowledge = PNC.NPCKnowledge
        PNC.PersistenceCoordinator = {
            Commit = function()
                PNC.PlayerCharacters.Save(false)
                local saved, reason = Knowledge.Save(false)
                return saved == true or reason == "not_dirty", reason or "committed"
            end,
        }

        -- Asking a stranger's name must be a real persisted disclosure even at zero
        -- familiarity. This is the restart regression that previously showed the raw
        -- dialogue answer while silently rejecting the learned fact.
        PNC.Relationships.Get = function()
            return { familiarity = 0, approval = 0 }
        end
        local introduction = Knowledge.DiscoverTopicForPlayer(
            {}, npc.id, "identity_name", 5, "direct_disclosure"
        )
        T.truthy(introduction and introduction.revealed[1] == "identity.name",
            "stranger introduction reveals identity name")
        T.equal(identityEnsureCalls, 1,
            "disclosure recovers identity when lifecycle has not bound it")
        T.truthy(identitySaveCalls >= 1,
            "recovered identity commits before learned knowledge")
        T.equal(Knowledge.GetDescriptor("char_a", npc.id, "identity.name").value,
            "Burton Gilmore", "introduced name is recorded")
        T.equal(Knowledge.Dirty, false, "introduction commits immediately")

        local repeatedIntroduction = Knowledge.DiscoverTopicForPlayer(
            {}, npc.id, "identity_name", 5, "direct_disclosure"
        )
        T.equal(#repeatedIntroduction.revealed, 0,
            "repeating a disclosure does not append duplicate evidence")
        T.equal(repeatedIntroduction.known[1], "identity.name",
            "repeating a disclosure reports the already-known fact")
        local blockedTraits, blockedReason = Knowledge.DiscoverTopicForPlayer(
            {}, npc.id, "social", 5, "direct_disclosure"
        )
        T.equal(blockedTraits, nil,
            "personal knowledge disclosure remains gated by familiarity")
        T.equal(blockedReason, "insufficient_familiarity",
            "blocked topic exposes the gate reason")
        PNC.Relationships.Get = function()
            return { familiarity = 50, approval = 25 }
        end

        local lifelong = Knowledge.DiscoverAllForPlayer(
            {}, npc.id, 6, "lifelong_relationship"
        )
        T.truthy(lifelong and #lifelong.revealed >= 13,
            "lifelong companion initializes every available dossier fact")
        T.equal(Knowledge.GetDescriptor(
            "char_a", npc.id, "history.relationship"
        ).value, "brother", "dossier identifies the family relationship")
        T.equal(Knowledge.GetDescriptor(
            "char_a", npc.id, "personality.orientation"
        ).value, "gay", "lifelong dossier includes private facts")

        -- Registration is generic and duplicate IDs reject safely.
        T.truthy(PNC.KnowledgeProviders.Register("test_provider", { GetValue = function() return "blue" end }), "provider registration")
        T.truthy(PNC.KnowledgeResolvers.Register("test_direct", { Resolve = function(_, evidence) return evidence[1] and { value = evidence[1].payload.observedValue, confidence = 1, status = "confirmed" } or nil end }), "resolver registration")
        T.truthy(PNC.KnowledgeDescriptors.Register({ id = "test.favorite_color", category = "misc", providerID = "test_provider", resolverID = "test_direct", valueType = "categorical", privacy = "personal", discovery = { allowDisclosure = true } }), "descriptor registration")
        T.equal(PNC.KnowledgeDescriptors.Register({ id = "test.favorite_color", category = "misc", providerID = "test_provider", resolverID = "test_direct", valueType = "categorical", privacy = "personal" }), false, "duplicate descriptor rejected")

        local forced = Knowledge.ForceRevealForPlayer({}, npc.id, "test.favorite_color", 10)
        T.truthy(forced ~= nil, "fake descriptor reveals through provider")
        T.equal(Knowledge.GetDescriptor("char_a", npc.id, "test.favorite_color").value, "blue", "fake descriptor resolved")

        -- Private orientation cannot be inferred by observations; it becomes known only by disclosure.
        T.equal(Knowledge.RecordEvidence({ characterUUID = "char_a", npcID = npc.id, descriptorID = "personality.orientation", sourceType = "observed_behavior", strength = 1 }), nil, "private descriptor rejects observation")
        local disclosed = Knowledge.Disclose("char_a", npc.id, "personality.orientation", { worldAgeHours = 20 })
        T.truthy(disclosed ~= nil, "orientation disclosure")
        T.equal(Knowledge.GetDescriptor("char_a", npc.id, "personality.orientation").value, "gay", "orientation truth only copied on disclosure")

        -- Observable personality takes generic evidence and normal snapshots never leak truth.
        for index = 1, 5 do
            Knowledge.RecordEvidence({ characterUUID = "char_a", npcID = npc.id, descriptorID = "personality.compassion", sourceType = "observed_behavior", direction = 1, strength = .8, worldAgeHours = 30 + index })
        end
        T.truthy(Knowledge.GetDescriptor("char_a", npc.id, "personality.compassion") ~= nil, "personality inferred")
        local normal = Knowledge.BuildPlayerSnapshot("char_a", npc.id)
        safe(normal)
        T.equal(normal.truth, nil, "normal snapshot contains no truth")
        -- Presentation consumes generic descriptor rows; no descriptor-specific UI code.
        T.load(T.path("ProjectHoomans", "client", "PNC/UI/Knowledge/PNC_KnowledgePresentation.lua"))
        local dossierRows = PNC.KnowledgePresentation.BuildDossierRows(normal)
        T.truthy(#dossierRows > 0, "generic dossier model displays discovered descriptors")
        local dossierWithoutSkills = PNC.KnowledgePresentation.BuildDossierRows({
            categories = {
                {
                    id = "capabilities",
                    descriptors = {
                        { descriptorID = "skill.Aiming", value = 4 },
                    },
                },
                {
                    id = "identity",
                    descriptors = {
                        { descriptorID = "identity.name", value = "Burton" },
                    },
                },
            },
        })
        T.equal(#dossierWithoutSkills, 1,
            "dossier omits capabilities already represented by Skills tab")
        T.equal(dossierWithoutSkills[1].id, "identity",
            "non-skill dossier knowledge remains visible")
        local compactIdentity = PNC.KnowledgePresentation.BuildDossierRows({
            categories = { { id = "identity", descriptors = {
                { descriptorID = "identity.name", value = "Burton", status = "confirmed" },
                { descriptorID = "identity.full_name", value = "Burton Sage", status = "confirmed" },
                { descriptorID = "identity.archetype", value = "survivor", status = "confirmed" },
            } } },
        })
        T.equal(#compactIdentity[1].rows, 1, "profile consolidates identity rows")
        T.equal(compactIdentity[1].rows[1].value, "Burton Sage", "profile shows the full name without status")
        local fullProfile = PNC.KnowledgePresentation.BuildFullProfileRows({ rows = {
            { descriptorID = "skill.Aiming", category = "capabilities", truth = 0 },
            { descriptorID = "trait.lighteater", category = "personality", truth = false },
            { descriptorID = "personality.orientation", category = "personality",
                known = { value = "gay" } },
        } })
        T.equal(#fullProfile, 2, "debug profile includes skill and trait categories")
        T.equal(fullProfile[1].rows[1].value, "0.00", "debug profile keeps zero values")
        T.equal(fullProfile[2].rows[1].value, "No", "debug profile keeps false values")
        T.equal(#fullProfile[2].rows, 1, "debug profile displays authoritative data only")
        local personalityBars = PNC.KnowledgePresentation.BuildDossierRows({
            categories = { { id = "personality", descriptors = {
                { descriptorID = "personality.aggression", category = "personality",
                    valueType = "band", value = "low", status = "suspected", confidence = .4 },
                { descriptorID = "personality.bravery", category = "personality",
                    valueType = "band", value = "high", status = "confirmed" },
                { descriptorID = "personality.social_style", category = "personality",
                    valueType = "categorical", value = "friendly" },
            } } },
        })[1].rows
        T.equal(personalityBars[1].bar, .25, "low personality band maps to a short bar")
        T.truthy(personalityBars[1].qualifier, "suspected bar preserves uncertainty")
        T.equal(personalityBars[2].bar, .75, "high personality band maps to a longer bar")
        T.equal(personalityBars[3].bar, nil, "categorical personality stays textual")
        local exactBar = PNC.KnowledgePresentation.BuildFullProfileRows({ rows = {
            { descriptorID = "personality.aggression", category = "personality",
                valueType = "band", truth = .38 },
        } })[1].rows[1]
        T.equal(exactBar.bar, .38, "debug personality bar uses the authoritative scalar")
        local learned = PNC.KnowledgePresentation.GetNewFacts(
            { categories = {} },
            { categories = { {
                id = "identity",
                descriptors = { { descriptorID = "identity.name" } },
            } } }
        )
        T.equal(#learned, 1, "new dossier facts produce visual-feedback candidates")
        T.equal(PNC.KnowledgePresentation.GetFactLabel(learned[1]), "Name",
            "learned feedback has a readable fact label")
        local haloMessages = {}
        getSpecificPlayer = function() return {} end
        getText = function(key, value)
            if key == "UI_PNC_KnowledgeLearned" then
                return "Learned: " .. tostring(value)
            end
            return key
        end
        HaloTextHelper = {
            getColorGreen = function() return {} end,
            addTextWithArrow = function(_, message, positive)
                haloMessages[#haloMessages + 1] = {
                    message = message,
                    positive = positive,
                }
            end,
        }
        T.equal(PNC.KnowledgePresentation.ShowLearnedFacts(
            { categories = {} },
            { categories = { {
                id = "identity",
                descriptors = { { descriptorID = "identity.name" } },
            } } }
        ), 1, "one learned fact produces one halo notification")
        T.equal(haloMessages[1].message, "Learned: Name",
            "learned halo uses translated formatting")
        T.equal(haloMessages[1].positive, true,
            "learned halo uses the positive level-up arrow")
        local dossierModel = PNC.KnowledgePresentation.BuildDossierModel(normal)
        T.truthy(#dossierModel.tabs > 1 and dossierModel.tabs[1].id == "overview",
            "dossier tabs are generated from safe descriptor categories")
        local debug = Knowledge.BuildDebugSnapshot("char_a", npc.id, true)
        local found = false
        for _, row in ipairs(debug.rows) do if row.descriptorID == "personality.compassion" then found = row.truth == .82 end end
        T.truthy(found, "debug snapshot is descriptor driven and can show truth")
        T.truthy(#PNC.KnowledgePresentation.BuildDebugRows(debug, { showTruth = true }) >= 13,
            "generic debug model displays registered descriptors")
        for _, row in ipairs(debug.rows) do
            T.equal(row.evidence, nil, "debug summary defers raw evidence")
        end
        local debugDetail = Knowledge.BuildDebugSnapshot("char_a", npc.id, true, "personality.compassion")
        local detailedEvidence = nil
        for _, row in ipairs(debugDetail.rows) do
            if row.descriptorID == "personality.compassion" then detailedEvidence = row.evidence end
        end
        T.truthy(type(detailedEvidence) == "table", "debug detail request includes selected evidence only")
        local debugAction = Knowledge.ExecuteDebugForPlayer({}, {
            knowledgeAction = "add_evidence", npcID = npc.id,
            descriptorID = "personality.bravery", direction = 1, strength = 1,
        })
        T.truthy(debugAction and debugAction.actionResult ~= nil,
            "generic debug action uses separate outer and inner action identifiers")
        local topicDiscovery = Knowledge.ExecuteDebugForPlayer({}, {
            knowledgeAction = "discover_topic", npcID = npc.id, topicID = "personality", showTruth = false,
        })
        T.truthy(topicDiscovery and topicDiscovery.actionResult and #topicDiscovery.actionResult.revealed == 10,
            "debug discovery reveals only the selected conversational topic")
        T.equal(Knowledge.Dirty, false,
            "topic disclosure commits learned facts immediately")
        local debugCompassion = Knowledge.GetDescriptor("char_a", npc.id, "personality.compassion")
        T.equal(debugCompassion.status, "confirmed", "debug discovery confirms numeric trait bands")
        T.equal(debugCompassion.value, "high", "debug discovery resolves numeric trait direction")
        for index = 1, 20 do
            Knowledge.RecordEvidence({ characterUUID = "char_a", npcID = npc.id, descriptorID = "personality.loyalty",
                sourceType = "observed_behavior", direction = 1, strength = .4, worldAgeHours = 40 + index })
        end
        local loyaltyEvidence = 0
        for _, evidence in ipairs(Knowledge.Get("char_a", npc.id).evidence) do
            if evidence.descriptorID == "personality.loyalty" then loyaltyEvidence = loyaltyEvidence + 1 end
        end
        T.equal(loyaltyEvidence, 16, "evidence per descriptor limit")

        -- Unknown/orphaned descriptors survive normalization but are absent from normal UI.
        local normalized = Knowledge.NormalizeRegistry({ byCharacter = { char_a = { byNPC = { npc_russell = { discovered = { ["removed.mod.fact"] = { status = "known", value = "x", confidence = .8 } }, evidence = { { id = "old", descriptorID = "removed.mod.fact", sourceType = "old", payload = {} } } } } } } })
        T.truthy(normalized.byCharacter.char_a.byNPC.npc_russell.discovered["removed.mod.fact"] ~= nil, "orphaned fact preserved")

        -- New characters remain isolated; no all-character matrix is created.
        T.equal(Knowledge.Get("char_b", npc.id), nil, "new survivor has no inherited notes")

        -- Sparse scale proxy: 100 NPCs x 4 survivors x 50 registered descriptors,
        -- while each survivor learns only five descriptors for each encountered NPC.
        for descriptorIndex = 1, 50 do
            PNC.KnowledgeDescriptors.Register({
                id = "test.scale_" .. descriptorIndex, category = "misc", providerID = "test_provider",
                resolverID = "test_direct", valueType = "categorical", privacy = "personal",
                discovery = { allowDisclosure = true },
            })
        end
        local learned = 0
        for npcIndex = 1, 100 do
            for characterIndex = 1, 4 do
                for descriptorIndex = 1, 5 do
                    local stored = Knowledge.RecordEvidence({
                        characterUUID = "scale_char_" .. characterIndex, npcID = "scale_npc_" .. npcIndex,
                        descriptorID = "test.scale_" .. descriptorIndex, sourceType = "debug",
                        payload = { observedValue = "v" .. descriptorIndex }, strength = 1,
                    })
                    if stored then learned = learned + 1 end
                end
            end
        end
        T.equal(learned, 2000, "sparse scale evidence count")
        T.equal(#PNC.KnowledgeDescriptors.List(), 81, "scale descriptors registered without schema migration")
        safe(Knowledge.Registry)

        -- Learned facts are world ModData, keyed by persistent character UUID. A
        -- reload must retain them for single-player and multiplayer server startup.
        T.truthy(Knowledge.Save(), "knowledge writes through the normal world-save path")
        Knowledge.Registry = { schemaVersion = 1, revision = 0, byCharacter = {} }
        Knowledge.Loaded = false
        Knowledge.Dirty = false
        T.truthy(Knowledge.Load(), "knowledge reloads from world ModData")
        T.equal(Knowledge.GetDescriptor("char_a", npc.id, "identity.name").value,
            "Burton Gilmore", "introduced identity survives reload")
        T.equal(Knowledge.GetDescriptor("char_a", npc.id, "test.favorite_color").value,
            "blue", "learned fact survives reload")
        local restored = Knowledge.BuildKnownSnapshotsForPlayer({})
        T.truthy(#restored > 0, "known snapshots hydrate a reconnecting client")
        safe(Knowledge.Registry)
    end)

    T.test("lightweight_lazy_promotion_demotion", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local function makeEnv()
            for name, _ in pairs(package.loaded) do
                if string.sub(name, 1, 4) == "PNC/"
                    or string.sub(name, 1, 15) == "PsychopatzCore/"
                    or name == "PsychopatzCore"
                then
                    package.loaded[name] = nil
                end
            end
            PNC = {}
            PsychopatzCore = {}
            PSYCHOPATZ_PROFILER_MODE = nil

            local stores = {}
            local events = {}
            local nowMs = 10000
            local zombies = {}
            local nextOid = 500
            local squares = {}

            local function makeList(items)
                return {
                    size = function() return #items end,
                    get = function(_, i) return items[i + 1] end,
                    add = function(_, v) items[#items + 1] = v end,
                }
            end

            local function makeItem(fullType)
                local md = {}
                local cond = 10
                return {
                    getFullType = function() return tostring(fullType or "Base.Axe") end,
                    getType = function()
                        local dot = string.find(tostring(fullType or ""), ".", 1, true)
                        return dot and string.sub(fullType, dot + 1) or tostring(fullType)
                    end,
                    getModData = function() return md end,
                    getCondition = function() return cond end,
                    getConditionMax = function() return 10 end,
                    setCondition = function(_, v) cond = tonumber(v) or cond end,
                    getWeight = function() return 1.0 end,
                    getActualWeight = function() return 1.0 end,
                    getDisplayName = function() return tostring(fullType) end,
                    IsClothing = function() return false end,
                    IsWeapon = function() return false end,
                    IsInventoryContainer = function() return false end,
                    isFavourite = function() return false end,
                    setFavorite = function() end,
                    getBodyLocation = function() return nil end,
                    getAttachmentType = function() return nil end,
                    getAmmoType = function() return nil end,
                    getCurrentAmmoCount = function() return 0 end,
                    getMaxAmmo = function() return 0 end,
                    getVisual = function() return nil end,
                    setName = function() end,
                }
            end

            local function makeInv()
                local items = {}
                return {
                    getItems = function() return makeList(items) end,
                    clear = function() items = {} end,
                    AddItem = function(_, ft) local it = makeItem(ft); items[#items + 1] = it; return it end,
                    Remove = function(_, t)
                        for i = #items, 1, -1 do if items[i] == t then table.remove(items, i) end end
                    end,
                    FindAndReturn = function(_, ft)
                        for i = 1, #items do if items[i]:getFullType() == ft then return items[i] end end
                        return nil
                    end,
                }
            end

            local function getSquare(x, y, z)
                local sx, sy, sz = math.floor(x or 0), math.floor(y or 0), math.floor(z or 0)
                local key = sx .. ":" .. sy .. ":" .. sz
                if not squares[key] then
                    squares[key] = {
                        getX = function() return sx end,
                        getY = function() return sy end,
                        getZ = function() return sz end,
                        isFree = function() return true end,
                        isSolidTrans = function() return false end,
                        isSolid = function() return false end,
                        HasStairs = function() return false end,
                        getObjects = function() return makeList({}) end,
                        getMovingObjects = function() return makeList({}) end,
                        getDeadBodys = function() return makeList({}) end,
                        TreatAsSolidFloor = function() return true end,
                    }
                end
                return squares[key]
            end

            local function makeZombie(x, y, z)
                nextOid = nextOid + 1
                local oid = nextOid
                local zx, zy, zz = x or 0, y or 0, z or 0
                local md, vars, inv = {}, {}, makeInv()
                local vis = {
                    setSkinTextureIndex = function() end, setSkinTextureName = function() end,
                    setHairModel = function() end, setBeardModel = function() end,
                    setHairColor = function() end, setBeardColor = function() end,
                    getSkinTexture = function() return "MaleBody01" end,
                    getHairModel = function() return "Short" end,
                    getBeardModel = function() return "" end,
                }
                local pfb = {
                    cancel = function() end,
                    setTarget = function() end,
                    reset = function() end,
                    clearTarget = function() end,
                }
                local removed = false
                local obj
                obj = {
                    __class = "IsoZombie",
                    getX = function() return zx end, setX = function(_, v) zx = v end,
                    getY = function() return zy end, setY = function(_, v) zy = v end,
                    getZ = function() return zz end, setZ = function(_, v) zz = v end,
                    getOnlineID = function() return oid end,
                    getPersistentOutfitID = function() return oid + 10000 end,
                    isDead = function() return false end,
                    isFakeDead = function() return false end,
                    getModData = function() return md end,
                    getVariableBoolean = function(_, k) return vars[k] == true end,
                    getVariableString = function(_, k) return vars[k] or "" end,
                    setVariable = function(_, k, v) vars[k] = v end,
                    clearVariable = function(_, k) vars[k] = nil end,
                    getCurrentSquare = function()
                        if removed then return nil end
                        return getSquare(zx, zy, zz)
                    end,
                    getSquare = function()
                        if removed then return nil end
                        return getSquare(zx, zy, zz)
                    end,
                    isExistInTheWorld = function() return not removed end,
                    getInventory = function() return inv end,
                    getHumanVisual = function() return vis end,
                    getItemVisuals = function() return makeList({}) end,
                    DoZombieStats = function() end, resetModelNextFrame = function() end, resetModel = function() end,
                    setUseless = function() end, setFakeDead = function() end, setNoTeeth = function() end,
                    setCrawler = function() end, setCanCrawlUnderVehicle = function() end,
                    setSkeleton = function() end, setOnFire = function() end,
                    setTarget = function() end, getTarget = function() return nil end,
                    setPath2 = function() end, clearAggroList = function() end, setRunning = function() end,
                    getPathFindBehavior2 = function() return pfb end,
                    getHealth = function() return 1.0 end, setHealth = function() end,
                    setAvoidDamage = function() end, setImmortal = function() end, setInvulnerable = function() end,
                    setDir = function() end, facePosition = function() end,
                    faceLocation = function() end, faceLocationF = function() end,
                    setForwardDirection = function() end, setForceEatingAnimation = function() end,
                    setAttackOutcome = function() end,
                    removeFromWorld = function()
                        removed = true
                        for i = #zombies, 1, -1 do
                            if zombies[i] == obj then table.remove(zombies, i) end
                        end
                    end,
                    removeFromSquare = function()
                        removed = true
                    end,
                    getWornItems = function() return makeList({}) end, clearWornItems = function() end,
                    setPrimaryHandItem = function() end, setSecondaryHandItem = function() end,
                    getPrimaryHandItem = function() return nil end, getSecondaryHandItem = function() return nil end,
                    getAttachedItems = function() return makeList({}) end, clearAttachedItems = function() end,
                    getLastKnownLocation = function() return nil end, isMoving = function() return false end,
                }
                zombies[#zombies + 1] = obj
                return obj
            end

            local playerModData = {}
            local player = {
                __class = "IsoPlayer",
                getUsername = function() return "TestOwner" end,
                getDisplayName = function() return "TestOwner" end,
                getOnlineID = function() return 1 end,
                getX = function() return 100 end,
                getY = function() return 100 end,
                getZ = function() return 0 end,
                getAccessLevel = function() return "admin" end,
                isDead = function() return false end,
                isSneaking = function() return false end,
                isRunning = function() return false end,
                isSprinting = function() return false end,
                isAiming = function() return false end,
                getModData = function() return playerModData end,
                getCurrentSquare = function() return getSquare(100, 100, 0) end,
                getInventory = function() return makeInv() end,
            }

            local function installGlobals(savedStores)
                stores = savedStores or {}
                events = {}
                zombies = {}
                Events = setmetatable({}, {
                    __index = function(tbl, key)
                        local list = {}
                        events[key] = list
                        tbl[key] = {
                            Add = function(fn) list[#list + 1] = fn end,
                            Remove = function(fn)
                                for i = #list, 1, -1 do if list[i] == fn then table.remove(list, i) end end
                            end,
                        }
                        return tbl[key]
                    end,
                })
                ModData = {
                    get = function(k) return stores[k] end,
                    getOrCreate = function(k) stores[k] = stores[k] or {}; return stores[k] end,
                    remove = function(k) stores[k] = nil end,
                    getTableNames = function()
                        local out = {}
                        for k, _ in pairs(stores) do out[#out + 1] = k end
                        table.sort(out, function(a, b) return a < b end)
                        return out
                    end,
                    transmit = function() end,
                }
                GlobalModData = { save = function() end }
                do
                    local Backend = require "PsychopatzCore/Storage/PsychopatzStorageBackend"
                    local MemoryBackend = require "PsychopatzCore/Storage/PsychopatzStorageMemoryBackend"
                    local StoreManager = require "PsychopatzCore/Storage/PsychopatzStoreManager"
                    local WorldAnchor = require "PsychopatzCore/Storage/PsychopatzWorldAnchor"
                    stores.__memoryBackend = stores.__memoryBackend or MemoryBackend.new()
                    StoreManager.reset()
                    WorldAnchor._activeUuid = nil
                    WorldAnchor._clientUuid = nil
                    Backend.setOverride(stores.__memoryBackend)
                end
                SandboxVars = { ProjectHoomans = {} }
                isServer = function() return true end
                isClient = function() return false end
                getTimeInMillis = function() return nowMs end
                getTimestampMs = function() return nowMs end
                getText = function(k) return k end
                ZombRand = function(a, b) if b then return a end return 0 end
                getGameTime = function()
                    return {
                        getWorldAgeHours = function() return 50 + (nowMs / 3600000) end,
                        getServerTimeMills = function() return nowMs end,
                        getYear = function() return 1993 end, getMonth = function() return 7 end,
                        getDay = function() return 9 end, getHour = function() return 12 end,
                        getMinutes = function() return 0 end, getTimeOfDay = function() return 12.0 end,
                        getDawn = function() return 6 end, getDusk = function() return 20 end,
                    }
                end
                getCore = function() return { getOptionFontSize = function() return 1 end } end
                instanceItem = function(ft) return makeItem(ft) end
                InventoryItemFactory = { CreateItem = function(ft) return makeItem(ft) end }
                instanceof = function(o, c) return type(o) == "table" and o.__class == c end
                getCell = function()
                    return {
                        getZombieList = function() return makeList(zombies) end,
                        getGridSquare = function(_, x, y, z) return getSquare(x, y, z) end,
                    }
                end
                getWorld = function() return { getCell = getCell } end
                addZombiesInOutfit = function(x, y, z) return makeList({ makeZombie(x, y, z) }) end
                getOnlinePlayers = function() return makeList({ player }) end
                getNumActivePlayers = function() return 1 end
                getSpecificPlayer = function() return nil end
                getPlayer = function() return player end
                sendServerCommand = function() end
                triggerEvent = function() end
                getFileReader = nil
                getFileWriter = nil
            end

            local function resetModuleCache()
                for name, _ in pairs(package.loaded) do
                    if string.sub(name, 1, 4) == "PNC/"
                        or string.sub(name, 1, 15) == "PsychopatzCore/"
                        or name == "PsychopatzCore"
                    then
                        package.loaded[name] = nil
                    end
                end
                PNC = {}
                PsychopatzCore = {}
            end

            return {
                installGlobals = installGlobals,
                resetModuleCache = resetModuleCache,
                advanceMs = function(dt) nowMs = nowMs + dt end,
                getEvents = function() return events end,
                getStores = function() return stores end,
                getPlayer = function() return player end,
                getZombies = function() return zombies end,
            }
        end

        local function countMap(tbl)
            local c = 0
            for _ in pairs(tbl or {}) do c = c + 1 end
            return c
        end

        local env = makeEnv()
        env.installGlobals(nil)

        local Bootstrap = require "PsychopatzCore/Profiler/PsychopatzProfilerBootstrap"
        Bootstrap.Initialize()
        require "PsychopatzCore/Runtime/PC_RuntimeRole"
        local SW = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorld"
        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
        local actorReg = Actors.DefaultRegistry

        local ABSTRACT_LEASE = {
            provider = "ProjectHoomans",
            owner = "ProjectHoomans:test",
            state = "abstract",
        }

        -- Create 120 distant Core actors (> 1000 tiles away), 1 recruited companion, 1 unique NPC,
        -- 1 starter companion actor, and 1 unmodified bystander + 1 debug handoff actor.
        for i = 1, 116 do
            assert(actorReg:Create({
                actorId = "core:distant:" .. tostring(i),
                identitySeed = "distant:" .. tostring(i),
                archetypeID = "core.survivor",
                providerLease = ABSTRACT_LEASE,
                world = { position = { x = 5000 + i * 20, y = 5000, z = 0 } },
                extensions = {
                    ["PsychopatzCore.SurvivorWorld"] = {
                        factionID = "fac_sw_1",
                        communityID = "com_sw_1",
                        groupID = "grp_sw_1",
                        role = "member",
                    },
                },
            }))
        end

        -- Unmodified far bystander (id = core:bystander:clean)
        assert(actorReg:Create({
            actorId = "core:bystander:clean",
            identitySeed = "bystander-clean",
            archetypeID = "core.survivor",
            providerLease = ABSTRACT_LEASE,
            world = { position = { x = 3000, y = 3000, z = 0 } },
            extensions = {
                ["PsychopatzCore.SurvivorWorld"] = { factionID = "fac_sw_1", role = "member" },
            },
        }))

        -- Far bystander that will be mutated and demoted
        assert(actorReg:Create({
            actorId = "core:bystander:mutated",
            identitySeed = "bystander-mutated",
            archetypeID = "core.survivor",
            providerLease = ABSTRACT_LEASE,
            world = { position = { x = 3100, y = 3000, z = 0 } },
            extensions = {
                ["PsychopatzCore.SurvivorWorld"] = { factionID = "fac_sw_1", role = "member" },
            },
        }))

        -- Unique NPC actor (with persisted Hoomans extension identifying uniqueDefinitionId)
        assert(actorReg:Create({
            actorId = "core:unique:1",
            identitySeed = "unique-1",
            archetypeID = "core.survivor",
            providerLease = ABSTRACT_LEASE,
            world = { position = { x = 3200, y = 3000, z = 0 } },
            extensions = {
                ["PsychopatzCore.SurvivorWorld"] = { factionID = "fac_sw_1", role = "member" },
            },
        }))

        -- Starting companion Core actor
        assert(actorReg:Create({
            actorId = "core:starter:1",
            identitySeed = "starter-1",
            archetypeID = "core.survivor",
            providerLease = ABSTRACT_LEASE,
            world = { position = { x = 3300, y = 3000, z = 0 } },
            extensions = {
                ["PsychopatzCore.SurvivorWorld"] = { factionID = "fac_sw_1", role = "member" },
            },
        }))

        require "PNC/00_PNC_Init"
        require "PNC/Composition/PNC_ServerComposition"

        for _, fn in ipairs(env.getEvents().OnInitGlobalModData or {}) do fn() end
        for _, fn in ipairs(env.getEvents().OnServerStarted or {}) do fn() end

        -- 1. Startup with 120 Core actors has ZERO promoted Hoomans records, while map/portrait projection sees all 120.
        T.equal(countMap(PNC.Registry.Data), 0, "startup must promote 0 idle Core actors")
        local worldReg = assert(PNC.CoreSurvivorWorldAuthority.Registry)
        local projected = SW.Presentation.BuildActorEntries(worldReg, actorReg, 10000)
        T.equal(#projected, 120, "Core map/portrait projection must cover all 120 actors without promoting them")
        T.equal(countMap(PNC.Registry.Data), 0, "BuildActorEntries must promote 0 actors")

        local CoreProvider = assert(PNC.Persistence.CoreProvider)
        local CoreExtension = assert(PNC.Persistence.CoreActorExtension)

        -- 2. Unmodified bystander promote -> demote writes ZERO extension bytes.
        local cleanRec, cleanStatus = assert(CoreProvider.PromoteCoreActor(
            "core:bystander:clean", PsychopatzCore, { reason = "test_clean" }
        ))
        T.equal(cleanStatus, "created")
        T.equal(cleanRec.coreBacked, true)
        local cleanDemoteOk, cleanDemoteInfo = assert(CoreProvider.DemoteCoreActor(
            "core:bystander:clean", PsychopatzCore, { force = true }
        ))
        T.truthy(cleanDemoteOk)
        T.equal(cleanDemoteInfo.extensionPersisted, false,
            "unmodified bystander demotion must not persist empty ProjectHoomans.ActorExtension")
        T.equal(actorReg:GetExtension("core:bystander:clean", CoreExtension.EXTENSION_ID), nil,
            "unmodified Core actor extension must remain nil")

        -- 3. Mutated bystander promote -> modify health/wounds/skills/inventory/position -> demote.
        local mutRec = assert(CoreProvider.PromoteCoreActor(
            "core:bystander:mutated", PsychopatzCore, { reason = "test_mutated" }
        ))
        mutRec.x = 3150
        mutRec.y = 3075
        mutRec.health.current = 55
        mutRec.progression = {
            skillLevelDeltas = { Axe = 1 },
            skillXP = { Axe = 40 },
        }
        mutRec.skillBaseLevels = { Axe = 3 }
        assert(PNC.Inventory.AddItems(mutRec, {
            { type = "Base.Hammer", count = 1 },
        }, "root", "test"))
        assert(CoreProvider.DemoteCoreActor(mutRec, PsychopatzCore, { force = true }))

        T.equal(countMap(PNC.Registry.Data), 0, "demoted actor must leave Registry.Data")
        T.equal(countMap(PNC.Scheduler.SlotByID), 0, "demoted actor must leave Scheduler.SlotByID")
        T.equal(countMap(PNC.SpatialIndex.NPCMembership), 0, "demoted actor must leave SpatialIndex")
        T.equal(env.getStores()["PNC_npc_core:bystander:mutated"], nil,
            "Core-backed actor must never create duplicate PNC_npc_<id> ModData")

        local coreMut = assert(actorReg:Get("core:bystander:mutated"))
        T.equal(coreMut.actorId, "core:bystander:mutated", "canonical Core ID preserved across demotion")
        T.equal(coreMut.world.location.position.x, 3150, "position flushed to Core on demotion")
        T.equal(coreMut.world.location.position.y, 3075, "y position flushed to Core on demotion")

        local mutExt = assert(actorReg:GetExtension("core:bystander:mutated", CoreExtension.EXTENSION_ID))
        T.equal(mutExt.health.current, 55, "HP delta persisted in Hoomans extension")
        T.equal(mutExt.progression.skillXP.Axe, 40, "skill XP delta persisted in Hoomans extension")
        -- Ensure forbidden Core-owned domains are never duplicated inside extension:
        for _, forbiddenKey in ipairs({
            "identity", "displayName", "appearance", "personalInventory", "inventory",
            "social", "persona", "knowledge", "affiliation", "factionID", "providerLease", "runtime",
        }) do
            T.equal(mutExt[forbiddenKey], nil,
                "Core-owned field must not exist inside ProjectHoomans.ActorExtension: " .. forbiddenKey)
        end

        -- 4. Unique NPC survives demotion + Reconcile + BuildDebugSnapshot without losing status.
        local uqRec = assert(CoreProvider.PromoteCoreActor("core:unique:1", PsychopatzCore, { reason = "test_unique" }))
        uqRec.uniqueDefinitionId = "uq_test_sentinel"
        uqRec.uniqueDefinitionVersion = 1
        local states = PNC.UniqueNPCRegistry.Internal.Ensure()
        states["uq_test_sentinel"] = {
            definitionId = "uq_test_sentinel",
            status = "alive",
            runtimeNpcId = "core:unique:1",
            identitySeed = uqRec.identitySeed,
            definitionVersion = 1,
        }
        assert(CoreProvider.DemoteCoreActor(uqRec, PsychopatzCore, { force = true }))
        local recOk = PNC.UniqueNPCRegistry.Reconcile()
        T.truthy(recOk)
        T.equal(states["uq_test_sentinel"].status, "alive",
            "UniqueNPCRegistry.Reconcile must preserve demoted Core-backed unique NPC")
        local diag = assert(PNC.UniqueNPCRegistry.BuildDebugSnapshot())
        local foundUq = false
        for _, row in ipairs(diag.entries or {}) do
            if row.definitionId == "uq_test_sentinel" then
                foundUq = true
                T.equal(row.status, "alive")
                T.truthy(row.integrity ~= "alive_record_missing",
                    "demoted unique NPC must not be reported as alive_record_missing")
            end
        end
        T.truthy(foundUq, "unique diagnostic entry present")

        -- 5. Recruited companion + active responsibility resists demotion; dismissal allows demotion.
        local compRec = assert(CoreProvider.PromoteCoreActor("core:distant:1", PsychopatzCore, { reason = "test_recruit" }))
        compRec.recruited = true
        compRec.ownerUsername = "TestOwner"
        compRec.ownerCharacterUUID = "char_test_1"
        compRec.orderSpec = { kind = "follow", ownerUsername = "TestOwner", ownerCharacterUUID = "char_test_1" }
        local activeOk, activeReason = CoreProvider.HasActiveHoomansResponsibility(compRec, 15000, { ignoreGrace = true })
        T.equal(activeOk, true, "recruited companion must keep active Hoomans responsibility")
        local demoteCompOk, demoteCompErr = CoreProvider.DemoteCoreActor(compRec, PsychopatzCore, { now = 15000 })
        T.equal(demoteCompOk, false, "recruited companion must not demote via normal path")
        T.equal(demoteCompErr, activeReason)
        -- Flush companion state + starter state + mutated state to Core & ModData before restart test.
        PNC.Registry.MarkDirty(compRec, "recruited")
        PNC.Registry.Save()
        env.advanceMs(5000)

        -- 6. Save & Reload:
        --    * core:distant:1 (recruited companion) restores promoted at startup!
        --    * core:bystander:mutated (demoted wounded bystander) stays unpromoted at startup, then re-promotes with exact HP/XP/Hammer/pos!
        --    * starting companion grant promotes existing core:starter:1 without duplicating!
        local persistedStores = env.getStores()
        env.resetModuleCache()
        env.installGlobals(persistedStores)

        local Bootstrap2 = require "PsychopatzCore/Profiler/PsychopatzProfilerBootstrap"
        Bootstrap2.Initialize()
        require "PsychopatzCore/Runtime/PC_RuntimeRole"
        require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorld"
        local Actors2 = require "PsychopatzCore/Actors/PsychopatzActors"
        local reg2 = Actors2.DefaultRegistry
        require "PNC/00_PNC_Init"
        require "PNC/Composition/PNC_ServerComposition"

        for _, fn in ipairs(env.getEvents().OnInitGlobalModData or {}) do fn() end
        for _, fn in ipairs(env.getEvents().OnServerStarted or {}) do fn() end

        T.equal(countMap(PNC.Registry.Data), 1,
            "reload must restore only the 1 recruited companion, keeping 119 bystanders unpromoted")
        local reloadedComp = assert(PNC.Registry.Get("core:distant:1"), "recruited companion restored")
        T.equal(reloadedComp.ownerCharacterUUID, "char_test_1", "companion ownerCharacterUUID preserved")
        T.equal(reloadedComp.orderSpec.kind, "follow", "companion follow order preserved")
        T.equal(PNC.Registry.Get("core:bystander:mutated"), nil,
            "demoted wounded bystander stays Core-only until needed again")

        -- Now re-promote wounded bystander on demand -> verify exact state restored!
        local repromotedMut = assert(PNC.Persistence.CoreProvider.PromoteCoreActor(
            "core:bystander:mutated", PsychopatzCore, { reason = "test_repromote" }
        ))
        T.equal(repromotedMut.health.current, 55, "re-promoted HP restored from Core extension")
        T.equal(repromotedMut.progression.skillXP.Axe, 40, "re-promoted XP restored from Core extension")
        T.equal(repromotedMut.skillBaseLevels.Axe, 3, "re-promoted skillBaseLevels restored from Core extension")
        T.equal(repromotedMut.x, 3150, "re-promoted X restored from Core")
        local foundHammer = false
        for _, item in pairs(repromotedMut.inventory and repromotedMut.inventory.items or {}) do
            if item.type == "Base.Hammer" then foundHammer = true end
        end
        T.truthy(foundHammer, "re-promoted compacted Core inventory preserved Base.Hammer")

        -- StartingCompanion Ensure finds & promotes core:starter:1 instead of spawning a duplicate.
        local player = env.getPlayer()
        local charUUID, charErr = PNC.PlayerCharacters.EnsureIdentity(
            player, { callback = "test_starter", worldAgeHours = 50 }
        )
        T.truthy(charUUID, charErr)
        local appliedOk, appliedReason = PNC.PlayerCharacters.ApplyStartingCompanionState(charUUID, {
            resolved = true,
            grants = {
                PNC_HasFriend = {
                    status = "granted",
                    traitID = "PNC_HasFriend",
                    relationshipKind = "friend",
                    npcID = "core:starter:1",
                    selectedAt = 50,
                    grantedAt = 50,
                    enrichmentVersion = PNC.StartingCompanions.ENRICHMENT_VERSION or 1,
                    relationshipKeyVersion = PNC.StartingCompanions.RELATIONSHIP_KEY_VERSION or 1,
                },
            },
        })
        T.truthy(appliedOk, appliedReason)
        local beforeActorCount = reg2:Count()
        local existingStarter = PNC.Registry.Get("core:starter:1")
        T.equal(existingStarter, nil)
        -- StartingCompanions.Ensure checks Registry.Get -> CoreProvider.PromoteCoreActor
        PNC.StartingCompanions.Ensure(player, charUUID, 50)
        T.truthy(PNC.Registry.Get("core:starter:1"),
            "StartingCompanionService promoted canonical Core actor")
        T.equal(reg2:Count(), beforeActorCount,
            "StartingCompanionService must not create a duplicate Core actor")

        -- Dismiss companion -> verify reversible demotion cleanly removes from Registry while preserving Core actor.
        reloadedComp.recruited = false
        reloadedComp.ownerUsername = nil
        reloadedComp.ownerCharacterUUID = nil
        reloadedComp.orderSpec = nil
        env.advanceMs(5000)
        local dismissedOk = assert(PNC.Persistence.CoreProvider.DemoteCoreActor(
            reloadedComp, PsychopatzCore, { now = 20000 }
        ))
        T.truthy(dismissedOk)
        T.equal(PNC.Registry.Get("core:distant:1"), nil, "dismissed companion demoted cleanly")
        T.truthy(reg2:HasActiveActor("core:distant:1"), "dismissed companion retained in Core")

        -- 7. Provider handoff via PsychopatzSurvivorWorldPresence.DebugForceLive & DebugRelease on UNPROMOTED Core actor.
        local PresenceSW = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldPresence"
        local DebugSettings = require "PsychopatzCore/Debug/PsychopatzDebugSettings"
        local DebugCore = require "PsychopatzCore/Debug/PsychopatzDebug"
        local prevCanUse = DebugCore.CanUse
        DebugCore.CanUse = function() return true end
        DebugSettings.Set(PresenceSW.SETTING_ID, true, false)
        DebugSettings.ApplyConfigured()

        local handoffActor = assert(reg2:Get("core:distant:2"))
        T.equal(PNC.Registry.Get("core:distant:2"), nil, "target actor starts unpromoted")
        local liveActor, liveErr = PresenceSW.DebugForceLive(player, "core:distant:2", { reason = "test_handoff" })
        T.truthy(liveActor, liveErr)
        T.equal(liveActor.actorId, "core:distant:2", "DebugForceLive preserved canonical ID")
        T.equal(liveActor.providerLease and liveActor.providerLease.state, "materialized", "DebugForceLive materialized Core lease")
        local promotedHandoff = assert(PNC.Registry.Get("core:distant:2"))
        T.equal(promotedHandoff.id, "core:distant:2", "DebugForceLive promoted canonical ID")
        T.equal(promotedHandoff.presenceState, PNC.Const.PRESENCE_LIVE, "DebugForceLive materialized body")
        local relRes, relErr = PresenceSW.DebugRelease(player, "core:distant:2", { reason = "test_release" })
        T.truthy(relRes, relErr)
        T.equal(PNC.Registry.Get("core:distant:2"), nil,
            "DebugRelease demoted temporary handoff Core actor outside range")
        T.truthy(reg2:HasActiveActor("core:distant:2"), "DebugRelease retained canonical Core actor")
        DebugCore.CanUse = prevCanUse

        -- 8. Mass interest entry (40 unpromoted Core actors placed at (100,100)):
        --    Single refresh promotes <= CORE_PROMOTE_MAX_PER_REFRESH (4).
        for i = 1, 40 do
            assert(reg2:Create({
                actorId = "core:crowd:" .. tostring(i),
                identitySeed = "crowd:" .. tostring(i),
                archetypeID = "core.survivor",
                world = { position = { x = 100 + (i % 6), y = 100 + math.floor(i / 6), z = 0 } },
                extensions = {
                    ["PsychopatzCore.SurvivorWorld"] = { factionID = "fac_sw_1", role = "member" },
                },
            }))
        end
        PNC.Presence.RefreshMaterializationCandidates(25000, true)
        T.truthy((tonumber(PNC.Presence.Internal.lastRefreshPromotions) or 0) <= 4,
            "single interest refresh must promote <= CORE_PROMOTE_MAX_PER_REFRESH=4")
    end)

    T.test("llm_social_policy", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "server" },
        })

        local npcProfile = {
            romanceStyle = "flirty",
            orientation = "bisexual",
        }
        local playerProfile = { orientation = "bisexual" }
        local orientationAllowed = true
        local record = {
            id = "npc-policy",
            isFemale = false,
            social = { personality = npcProfile },
        }
        local player = {
            isFemale = function() return false end,
            socialProfile = playerProfile,
        }

        PNC = {
            Conversation = {},
            SocialProfiles = {
                GetNPCProfile = function() return npcProfile end,
                GetPlayerProfileForPlayer = function() return playerProfile end,
                AreMutuallyOrientationCompatible = function()
                    return orientationAllowed
                end,
            },
        }

        T.load("ProjectHoomans", "shared", "PNC/Conversation/PNC_ConversationLLMTools.lua")
        T.load("ProjectHoomans", "server", "PNC/Conversation/PNC_LLMSocialReactionPolicy.lua")

        local Policy = PNC.Conversation.LLMSocialReactionPolicy
        local relationship = {
            state = "friend",
            approval = 75,
            respect = 70,
            familiarity = 70,
            cooldowns = {},
        }

        local allowed, reason = Policy.Evaluate(
            "admire", record, player, relationship, 10
        )
        T.truthy(allowed, "admire is an exposed positive social intent")
        T.equal(reason, "available", "admire has a normal policy result")

        local cooldownType, cooldownUntil = Policy.CooldownMutation("admire", 10)
        T.equal(cooldownType, "llm_positive_social",
            "positive reactions share one cooldown bucket")
        T.equal(cooldownUntil, 34, "positive cooldown lasts one in-game day")
        relationship.cooldowns[cooldownType] = cooldownUntil

        local blocked, blockedReason, blockedDetails = Policy.Evaluate(
            "praise", record, player, relationship, 10
        )
        T.falsy(blocked, "praise cannot farm a second positive action that day")
        T.equal(blockedReason, "positive_cooldown_active",
            "positive cooldown has a stable rejection reason")
        T.equal(blockedDetails.retryAfterWorldHours, 24,
            "positive cooldown exposes remaining time")

        local insultAllowed, insultReason = Policy.Evaluate(
            "insult", record, player, relationship, 10
        )
        T.truthy(insultAllowed, "insults remain unlimited during positive cooldown")
        T.equal(insultReason, "available", "insult is not in the positive bucket")

        local capabilities = Policy.BuildCapabilities(record, player, relationship, 10)
        T.equal(#capabilities.available_reactions, 1,
            "cooldown capability list contains only the available insult")
        T.equal(capabilities.available_reactions[1], "insult",
            "capability list keeps insult available")
        T.equal(capabilities.flirt_reason, "positive_cooldown_active",
            "capabilities explain flirt cooldown state")

        relationship.cooldowns[cooldownType] = nil
        npcProfile.romanceStyle = "reserved"
        local reserved, reservedReason = Policy.Evaluate(
            "flirt", record, player, relationship, 40
        )
        T.falsy(reserved, "reserved NPCs reject flirt")
        T.equal(reservedReason, "personality_gate",
            "reserved personality is a deterministic flirt gate")

        npcProfile.romanceStyle = "neutral"
        relationship.approval = 65
        relationship.familiarity = 50
        local neutral, neutralReason = Policy.Evaluate(
            "flirt", record, player, relationship, 40
        )
        T.falsy(neutral, "neutral NPCs require a stronger romantic relationship")
        T.equal(neutralReason, "personality_gate",
            "neutral personality uses the stronger relationship threshold")

        npcProfile.romanceStyle = "flirty"
        relationship.approval = 75
        relationship.familiarity = 70
        orientationAllowed = false
        local incompatible, incompatibleReason = Policy.Evaluate(
            "flirt", record, player, relationship, 40
        )
        T.falsy(incompatible, "orientation-incompatible NPCs reject flirt")
        T.equal(incompatibleReason, "orientation_gate",
            "flirt reports an orientation rejection")

        orientationAllowed = true
        local flirt, flirtReason = Policy.Evaluate(
            "flirt", record, player, relationship, 40
        )
        T.truthy(flirt, "flirty compatible NPCs accept a qualified flirt")
        T.equal(flirtReason, "available", "qualified flirt is available")

        local lowRelation = {
            approval = 20,
            familiarity = 10,
            cooldowns = {},
        }
        local lowFlirt, lowFlirtReason = Policy.Evaluate(
            "flirt", record, player, lowRelation, 40
        )
        T.falsy(lowFlirt, "flirt remains relationship-gated")
        T.equal(lowFlirtReason, "relationship_gate",
            "flirt checks live directed relationship scores")
    end)

    T.test("llm_social_result_diary", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local handlers = {}
        local receivedRelationship

        PNC = {
            Const = {
                CMD_CONVERSATION_RELATIONSHIP = "ConversationRelationship",
                CMD_LLM_SOCIAL_REACTION_RESULT = "LLMSocialReactionResult",
                CMD_PLAYER_EMOTE_INTERACTION_RESULT = "PlayerEmoteInteractionResult",
                CMD_MAP_COMMAND_RESULT = "MapCommandResult",
                CMD_FACTION_TOLL = "FactionToll",
                CMD_CONVERSATION_CEASEFIRE_RESULT = "CeasefireResult",
                CMD_CONVERSATION_BLOCK = "ConversationBlock",
                CMD_CONVERSATION_OUTCOME = "ConversationOutcome",
                CMD_CONVERSATION_RECRUIT_RESULT = "RecruitResult",
                CMD_CONVERSATION_SETTLEMENT_ADMISSION_RESULT =
                    "SettlementAdmissionResult",
            },
            Network = { ClientState = {} },
            Client = {
                Internal = {
                    RegisterServerCommand = function(command, callback)
                        handlers[command] = callback
                    end,
                },
            },
            Conversation = {
                Relationship = {
                    ReceivePresentation = function(summary)
                        receivedRelationship = summary
                    end,
                },
            },
            Core = { Now = function() return 1234 end },
        }
        PsychopatzCore = {
            DebugTrace = {
                IsEnabled = function() return false end,
            },
        }

        T.load("ProjectHoomans", "client", "PNC/Conversation/PNC_ConversationDiary.lua")
        T.load("ProjectHoomans", "client",
            "PNC/Networking/ClientCommandRouter/PNC_ClientCommandRouter_InteractionResults.lua")

        local result = {
            requestID = "request-1",
            callID = "call-1",
            npcID = "npc-1",
            tool = "social_react",
            accepted = true,
            reaction = "insult",
            intensity = "normal",
            relationshipBefore = { npcID = "npc-1", approval = 10, respect = 8, familiarity = 4 },
            relationshipAfter = { npcID = "npc-1", approval = 6, respect = 5, familiarity = 4 },
            relationship = { npcID = "npc-1", approval = 6, respect = 5, familiarity = 4 },
            relationshipDelta = { approval = -4, respect = -3, familiarity = 0 },
            memoryID = "memory-1",
            memoryType = "player_insulted",
            interactionType = "player_insulted",
            eventID = "event-1",
            capabilities = {
                available_reactions = { "insult" },
                positive_action_cooldown_active = true,
                positive_action_cooldown_remaining_hours = 24,
            },
        }
        handlers[PNC.Const.CMD_LLM_SOCIAL_REACTION_RESULT](result)

        local clientState = PNC.Network.ClientState
        local entries = PNC.Conversation.Diary.Get("npc-1")
        T.equal(receivedRelationship.approval, 6,
            "relationship presentation reaches the client")
        T.equal(clientState.lastConversationDelta.source, "llm_tool",
            "LLM result is exposed to relationship diagnostics")
        T.equal(clientState.lastConversationDelta.delta.respect, -3,
            "LLM result preserves the authoritative delta")
        T.equal(clientState.lastConversationDelta.before.approval, 10,
            "LLM result preserves the before snapshot")
        T.equal(clientState.lastConversationDelta.after.approval, 6,
            "LLM result preserves the after snapshot")
        T.equal(clientState.llmReactionCapabilities["npc-1"]
            .available_reactions[1], "insult",
            "LLM result stores safe server reaction capabilities")
        T.equal(#entries, 1,
            "accepted LLM reaction appears in the interaction diary")
        T.equal(entries[1].kind, "llm_social_reaction",
            "diary identifies the LLM reaction")
        T.equal(entries[1].choiceID, "insult",
            "diary identifies the reaction kind")
        T.equal(entries[1].interactionType, "player_insulted",
            "diary preserves the semantic interaction trigger")
        T.equal(entries[1].delta.approval, -4,
            "diary renders the authoritative approval delta")

        -- Network retries/idempotent server responses must not duplicate the UI row.
        handlers[PNC.Const.CMD_LLM_SOCIAL_REACTION_RESULT](result)
        T.equal(#PNC.Conversation.Diary.Get("npc-1"), 1,
            "duplicate result does not duplicate the interaction diary")
    end)

    T.test("map_hover_portrait", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local providers = {}
        local requests = 0
        local knownName

        PNC = {
            Network = {
                ClientState = {
                    npcKnowledge = {},
                    npcPresentations = {
                        ["npc:map:one"] = {
                            state = "unknown",
                            knowledgePending = false,
                        },
                    },
                },
            },
            Client = {
                RequestNPCKnowledge = function(actorID)
                    requests = requests + 1
                    return true, actorID
                end,
            },
            NPCIdentityPresentation = {
                GetKnownName = function()
                    return knownName
                end,
                GetFaction = function()
                    return {
                        id = "faction:map",
                        name = "Map Faction",
                        role = "trader",
                    }
                end,
                GetFactionName = function()
                    return "Map Faction"
                end,
            },
        }

        package.preload[
            "PNC/Knowledge/PNC_NPCIdentityPresentation"
        ] = function()
            return PNC.NPCIdentityPresentation
        end
        package.preload[
            "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldClient"
        ] = function()
            return {
                GetPortraitSpec = function(entry)
                    return { isFemale = entry.portrait.gender == "female", canonical = true }
                end,
                RegisterActorKnowledgeProvider = function(id, adapter)
                    providers[id] = adapter
                    return true, id
                end,
            }
        end
        package.preload[
            "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldMapHover"
        ] = function()
            return {
                RegisterProvider = function(id, adapter)
                    providers["hover:" .. id] = adapter
                    return true, id
                end,
            }
        end

        local Adapter = T.load(
            "ProjectHoomans",
            "client",
            "PNC/UI/Map/PNC_MapCoreActorKnowledge.lua"
        )
        T.truthy(Adapter and providers.ProjectHoomans,
            "Project Hoomans did not register the Core knowledge adapter")
        T.truthy(providers.DTHoomans,
            "DTHoomans did not reuse the Project Hoomans knowledge adapter")
        T.truthy(providers["hover:ProjectHoomans"],
            "Project Hoomans did not register the shared Core hover adapter")

        local entry = {
            id = "npc:map:one",
            portrait = {
                identitySeed = 7,
                isFemale = true,
                appearance = { hairModel = "Long" },
                equipment = { worn = { Hat = "Base.Hat_HardHat" } },
            },
        }
        local unknown = providers.ProjectHoomans.get(entry)
        T.falsy(unknown.nameKnown,
            "Project Hoomans exposed an unknown actor as known to Core")
        T.truthy(providers.ProjectHoomans.request(entry.id),
            "Project Hoomans knowledge request did not reach its client transport")
        T.equal(requests, 1,
            "Project Hoomans knowledge request was not issued exactly once")

        PNC.Network.ClientState.npcPresentations[entry.id].knowledgePending = true
        knownName = "Mara Voss"
        local known = providers.ProjectHoomans.get(entry)
        T.truthy(known.nameKnown and known.knownName == knownName,
            "Core adapter did not consume the learned Hoomans identity")
        T.equal(known.state, "known",
            "learned Hoomans identity did not override stale unknown presentation")
        T.falsy(known.pending, "stale loading state must not hide a learned name")
        local portrait = providers.ProjectHoomans.getPortraitSpec(entry)
        T.truthy(portrait and portrait.preferDescriptor
            and portrait.includeCurrentClothing
            and portrait.equipment.worn.Hat == "Base.Hat_HardHat",
            "Core hover adapter lost the Hoomans portrait/equipment projection")

        local canonical = Adapter.getPortraitSpec({ actorID = "abstract:npc", portrait = {
            gender = "female", face = { hairModel = "Long" },
        } })
        T.truthy(canonical.canonical and canonical.isFemale,
            "canonical non-colonist portrait was interpreted as legacy male appearance")
    end)

    T.test("memory_world_state_context", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local nowMs = 50000
        isClient = function() return false end
        isServer = function() return true end
        getGameTime = function()
            return {
                getWorldAgeDaysSinceBegin = function() return 20 end,
                getWorldAgeHours = function() return 480 end,
                getTimeOfDay = function() return 14 end,
            }
        end
        getClimateManager = function()
            return {
                isRaining = function() return false end,
                getRainIntensity = function() return 0 end,
                getFogIntensity = function() return 0 end,
                isSnowing = function() return false end,
                getTemperature = function() return 20 end,
            }
        end
        getSandboxOptions = function()
            return {
                doesPowerGridExist = function() return false end,
                getElecShutModifier = function() return 14 end,
                getWaterShutModifier = function() return 14 end,
            }
        end
        getWorld = function()
            return { isHydroPowerOn = function() return false end }
        end

        PsychopatzCore = PsychopatzCore or {}
        PsychopatzCore.RuntimeRole = { AllowsServerCode = function() return true end }
        PsychopatzCore.ScopedWorldEvents = {
            AggregateEffects = function()
                return {
                    effects = { foodScarcity = true },
                    events = { { eventID = "ev_food_1", type = "food_crisis" } },
                }
            end,
        }

        PNC = {
            Core = { Now = function() return nowMs end },
            Relationships = {
                Get = function(npcID, targetKey)
                    if npcID == "npc_farmer" and targetKey == "player:Pat" then
                        return {
                            state = "friendly",
                            approval = 25,
                            trust = 20,
                            identityTrust = "trusted",
                            memories = {
                                { type = "protected_from_attacker" },
                                { type = "treated_wound" },
                            },
                        }
                    end
                    return nil
                end,
            },
        }

        local BC = require "PNC/Semantics/PNC_SemanticBeatContext"
        local Catalog = require "PNC/ConvoEngine/Dialogue/ResponseCatalog"
        local Lexicon = require "PNC/ConvoEngine/Lexicon"
        require("PNC/ConvoEngine/ConvoDSL/ConvoDSL").EnsureActiveLanguage()

        -- 1. Working farmer NPC in a settlement with food crisis, power out, and rescue memory
        local farmer = {
            id = "npc_farmer",
            name = "Clara Vance",
            alive = true,
            factionID = "fac_1",
            settlementID = "set_1",
            settlementName = "Riverside Camp",
            currentJob = "farming",
            knowledge = { latestGossipTopic = "raiders_north" },
        }
        local player = { isPlayer = true, getUsername = function() return "Pat" end }

        local ctx = BC.Build(farmer, player, { now = nowMs, partnerKey = "player:Pat", addresseeIsPlayer = true })
        local flat = BC.FlattenForSpeech(ctx)

        T.equal(flat.memSavedMe, true, "protected_from_attacker memory plumbed")
        T.equal(flat.memTreatedMe, true, "treated_wound memory plumbed")
        T.equal(flat.memBetrayed, false, "no betrayal memory")
        T.equal(flat.worldPowerOff, true, "power shutoff plumbed")
        T.equal(flat.worldWaterOff, true, "water shutoff plumbed")
        T.equal(flat.worldFoodCrisis, true, "scoped world event food_crisis plumbed")
        T.equal(flat.worldHasEvent, true, "worldHasEvent plumbed")
        T.equal(flat.knowHasGossip, true, "NPC gossip flag plumbed")
        T.equal(flat.placeInSettlement, true, "settlement flag plumbed")
        T.equal(flat.stateWorking, true, "working state plumbed")
        T.equal(flat.stateJob, "farming", "farming job ID plumbed")
        T.equal(ctx.tokens["state.job"], "tending the crops", "human-readable job label token")
        T.equal(ctx.tokens["place.name"], "Riverside Camp", "settlement name token")

        -- 2. Selecting semantic.question.activity for working farmer produces grounded answer mentioning job + settlement + food crisis!
        local sel = Catalog.Select("semantic.question.activity", flat, "s1")
        T.truthy(sel ~= nil, "activity variant selected")
        local spoken = Lexicon.Expand(sel.fallback, flat, ctx.tokens, { salt = "s1" })
        T.truthy(string.find(spoken, "tending the crops", 1, true) ~= nil, "NPC mentions specific job: " .. spoken)
        T.truthy(string.find(spoken, "Riverside Camp", 1, true) ~= nil, "NPC mentions settlement: " .. spoken)
        T.truthy(string.find(spoken, "food", 1, true) ~= nil or string.find(spoken, "Supplies", 1, true) ~= nil,
            "NPC weaves active food_crisis world event into answer: " .. spoken)

        -- 3. Sitting NPC answers specifically that they are sitting down
        local sitter = {
            id = "npc_sitter",
            name = "Marcus Hale",
            alive = true,
            posture = "sitting",
        }
        local ctxSit = BC.Build(sitter, player, { now = nowMs + 100, partnerKey = "player:Pat", addresseeIsPlayer = true })
        local flatSit = BC.FlattenForSpeech(ctxSit)
        T.equal(flatSit.stateSitting, true, "sitting posture plumbed")
        local selSit = Catalog.Select("semantic.question.activity", flatSit, "s2")
        local spokenSit = Lexicon.Expand(selSit.fallback, flatSit, ctxSit.tokens, { salt = "s2" })
        T.truthy(string.find(string.lower(spokenSit), "sitting", 1, true) ~= nil, "sitting NPC says they are sitting: " .. spokenSit)

        print("pnc_memory_world_state_context_smoke: ok")
    end)

    T.test("nameplate_relationship_feedback", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "client" },
            { "ProjectHoomans", "shared" },
        })

        local clock = 1000
        getTimeInMillis = function() return clock end
        UIFont = { Small = "Small", Medium = "Medium", Large = "Large" }
        getTextManager = function()
            return {
                MeasureStringX = function(_, _, value) return #tostring(value) * 7 end,
                getFontHeight = function() return 12 end,
            }
        end
        getCore = function()
            return { getZoom = function() return 1 end }
        end

        PNC = {
            Core = { Now = function() return clock end },
            Network = { ClientState = {} },
            Conversation = {},
            Nameplates = {
                Settings = {
                    relationshipFeedbackScale = 1.0,
                    nameplateTextScale = 1.0,
                    nameplateBarScale = 1.0,
                },
            },
        }
        PNC.SettingsStore = {
            Set = function(_, key, value)
                PNC.Nameplates.Settings[key] = value
                return value
            end,
        }

        T.load("ProjectHoomans", "client",
            "PNC/UI/Nameplates/PNC_NameplateDisplaySettings.lua")
        T.load("ProjectHoomans", "client",
            "PNC/UI/Nameplates/PNC_NameplateRelationshipFeedback.lua")
        T.load("ProjectHoomans", "client",
            "PNC/UI/Nameplates/PNC_NameplatePresentation.lua")
        local defaultMetrics = PNC.NameplatePresentation.ScaleFor(0)
        PNC.NameplateDisplaySettings.SetNameplateBarScale(1.5, false)
        local largeMetrics = PNC.NameplatePresentation.ScaleFor(0)
        T.equal(largeMetrics.barWidth, defaultMetrics.barWidth * 1.5,
            "nameplate bar setting scales health and stamina width")
        T.equal(largeMetrics.barHeight, defaultMetrics.barHeight * 1.5,
            "nameplate bar setting scales health and stamina height")
        T.equal(largeMetrics.barGap, defaultMetrics.barGap * 1.5,
            "nameplate bar setting scales the health-stamina gap")
        PNC.NameplateDisplaySettings.SetNameplateBarScale(1.0, false)
        T.load("ProjectHoomans", "client",
            "PNC/UI/Nameplates/PNC_NameplateRelationshipFeedbackRenderer.lua")
        T.load("ProjectHoomans", "client",
            "PNC/Conversation/ConversationRelationship/PNC_ConversationRelationship.lua")

        local Feedback = PNC.NameplateRelationshipFeedback
        Feedback.Reset()
        T.falsy(Feedback.Observe("npc-initial", nil, {
            approval = 8,
            respect = 4,
        }, { approval = 0, respect = 0 }, {
            source = "initial_presentation",
        }, clock), "initial relationship presentation has no delta")

        T.truthy(Feedback.Push("npc-up", {
            approval = 3,
            respect = 1,
        }, { source = "gift", revision = 2 }, clock),
            "positive relationship delta publishes feedback")
        local up = Feedback.Get("npc-up", clock + 120)
        T.equal(up.direction, "up", "positive relationship uses an up arrow")
        T.equal(up.score, 4, "positive feedback preserves the signed score")
        T.truthy(up.alpha > 0, "positive feedback starts visible")
        T.falsy(Feedback.Push("npc-up", {
            approval = 3,
            respect = 1,
        }, { source = "duplicate", revision = 2 }, clock + 130),
            "same relationship revision is deduplicated")

        T.truthy(Feedback.Push("npc-down", {
            approval = -4,
            familiarity = -1,
        }, { source = "llm_tool", revision = 3 }, clock + 140),
            "negative relationship delta publishes feedback")
        local down = Feedback.Get("npc-down", clock + 240)
        T.equal(down.direction, "down", "negative relationship uses a down arrow")
        T.equal(down.score, -5, "negative feedback preserves the signed score")

        clock = clock + Feedback.DURATION_MS + 1
        T.falsy(Feedback.Get("npc-up", clock), "expired feedback is removed")

        Feedback.Reset()
        local relationship = PNC.Conversation.Relationship
        relationship.ReceivePresentation({
            npcID = "npc-observe",
            approval = 10,
            respect = 5,
            familiarity = 2,
            revision = 1,
        })
        relationship.ReceivePresentation({
            npcID = "npc-observe",
            approval = 14,
            respect = 7,
            familiarity = 2,
            revision = 2,
        })
        local observed = Feedback.Get("npc-observe", clock + 100)
        T.equal(observed.direction, "up",
            "relationship presentation changes enter the feedback pipe")

        local missingHandlerPanelUpdates = 0
        local missingHandlerPanelSummary
        PsychopatzCore = { Conversation = { instance = {
            spec = { npcID = "npc-no-conversation-handler" },
            extensionParts = { relationship = {
                setRelationship = function(_, summary)
                    missingHandlerPanelUpdates = missingHandlerPanelUpdates + 1
                    missingHandlerPanelSummary = summary
                end,
            } },
        } } }
        T.truthy(relationship.ReceivePresentation({
            npcID = "npc-no-conversation-handler",
            revision = 9,
            settlementVisit = {
                active = true,
                visitID = "visit-without-handler",
                revision = 1,
            },
        }), "relationship presentation is accepted without a refresh handler")
        T.equal(missingHandlerPanelUpdates, 1,
            "missing refresh handler falls back to the relationship panel")
        T.equal(missingHandlerPanelSummary.revision, 9,
            "missing-handler fallback keeps the newest presentation")
        PsychopatzCore.Conversation.instance = nil

        local calls = { lines = {}, rects = {}, texts = {}, fonts = {} }
        local manager = {
            drawLine2 = function(_, x1, y1, x2, y2, alpha, r, g, b)
                calls.lines[#calls.lines + 1] = {
                    x1, y1, x2, y2, alpha, r, g, b,
                }
            end,
            drawRect = function(_, x, y, width, height, alpha, r, g, b)
                calls.rects[#calls.rects + 1] = {
                    x, y, width, height, alpha, r, g, b,
                }
            end,
            drawText = function(_, value, _, _, _, _, _, _, font)
                calls.texts[#calls.texts + 1] = value
                calls.fonts[#calls.fonts + 1] = font
            end,
        }
        local rendered = PNC.NameplateRelationshipFeedbackRenderer.Draw(
            manager,
            "npc-observe",
            100,
            80,
            { currentTime = clock + 100, nameWidth = 30, zoom = 1 }
        )
        T.truthy(rendered, "relationship feedback renderer draws an active record")
        T.truthy(#calls.lines > 0, "renderer emits arrow strokes")
        T.truthy(#calls.rects > 0, "renderer emits the arrow stem")
        local defaultArrowHeight = calls.rects[1][4]
        T.truthy(defaultArrowHeight > 0,
            "renderer uses a readable relationship arrow size")
        T.equal(PNC.NameplateDisplaySettings.GetRelationshipFeedbackFont(), UIFont.Small,
            "relationship feedback defaults to the nameplate text font")
        T.equal(PNC.NameplateDisplaySettings.GetNameplateFont(), UIFont.Small,
            "nameplate text defaults to the small nameplate font")
        PNC.NameplateDisplaySettings.SetNameplateTextScale(1.25, false)
        T.equal(PNC.NameplateDisplaySettings.GetNameplateFont(), UIFont.Medium,
            "nameplate text size selects a larger readable font tier")
        PNC.NameplateDisplaySettings.SetNameplateTextScale(1.0, false)
        T.equal(calls.texts[1], "Approval +4",
            "renderer labels the approval relationship amount")
        T.equal(calls.texts[6], "Respect +2",
            "renderer labels the respect relationship amount")
        T.equal(PNC.NameplateRelationshipFeedbackRenderer.Colors.up.g, 1.0,
            "positive arrow uses green")
        T.equal(PNC.NameplateRelationshipFeedbackRenderer.Colors.down.r, 1.0,
            "negative arrow uses red")

        PNC.NameplateDisplaySettings.SetRelationshipFeedbackScale(0.5, false)
        calls.lines = {}
        calls.rects = {}
        calls.texts = {}
        calls.fonts = {}
        rendered = PNC.NameplateRelationshipFeedbackRenderer.Draw(
            manager,
            "npc-observe",
            100,
            80,
            { currentTime = clock + 100, nameWidth = 30, zoom = 1 }
        )
        T.truthy(rendered, "relationship feedback remains drawable at minimum size")
        T.truthy(calls.rects[1][4] < defaultArrowHeight,
            "relationship feedback setting scales the arrow geometry")
        T.equal(calls.fonts[1], UIFont.Small,
            "relationship feedback setting selects smaller detail text")

        local handlers = {}
        PNC.Const = {
            CMD_CONVERSATION_RELATIONSHIP = "ConversationRelationship",
            CMD_LLM_SOCIAL_REACTION_RESULT = "LLMSocialReactionResult",
        }
        setmetatable(PNC.Const, {
            __index = function(_, key) return key end,
        })
        PNC.Client = {
            Internal = {
                RegisterServerCommand = function(command, callback)
                    handlers[command] = callback
                end,
            },
        }
        PNC.Conversation.Diary = { Append = function() return true end }
        PsychopatzCore = {
            DebugTrace = { IsEnabled = function() return false end },
        }
        T.load("ProjectHoomans", "client",
            "PNC/Networking/ClientCommandRouter/PNC_ClientCommandRouter_InteractionResults.lua")
        Feedback.Reset()
        handlers[PNC.Const.CMD_LLM_SOCIAL_REACTION_RESULT]({
            requestID = "request-feedback",
            callID = "call-feedback",
            npcID = "npc-llm",
            accepted = true,
            relationship = {
                npcID = "npc-llm",
                approval = 7,
                respect = 4,
                familiarity = 1,
                revision = 8,
            },
            relationshipDelta = {
                approval = -3,
                respect = -1,
                familiarity = 0,
            },
            relationshipBefore = {
                approval = 10,
                respect = 5,
                familiarity = 1,
            },
            relationshipRevision = 8,
            eventID = "event-feedback",
        })
        local llmFeedback = Feedback.Get("npc-llm", clock + 100)
        T.equal(llmFeedback.direction, "down",
            "LLM relationship results publish negative nameplate feedback")

        handlers[PNC.Const.CMD_CONVERSATION_RELATIONSHIP]({
            source = "treated_wound",
            eventID = "event-treatment",
            summary = {
                npcID = "npc-treatment",
                approval = 14,
                respect = 12,
                familiarity = 3,
                revision = 9,
            },
            relationshipBefore = {
                npcID = "npc-treatment",
                approval = 10,
                respect = 10,
                familiarity = 2,
                revision = 8,
            },
            relationshipDelta = {
                approval = 4,
                respect = 2,
                familiarity = 1,
            },
        })
        T.equal(PNC.Network.ClientState.lastConversationDelta.source,
            "treated_wound", "central relationship transport preserves source")
        T.equal(PNC.Network.ClientState.lastConversationDelta.delta.approval, 4,
            "central relationship transport preserves delta")
        T.equal(PNC.Network.ClientState.lastConversationDeltas["npc-treatment"]
            .after.approval, 14, "central relationship transport stores after state")
    end)

    T.test("non_destructive_social_mutation", function()
        -- uses shared kernel T
        T.load("tests/support/npc_foundation_fixture.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Travel/PNC_Travel.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Relationships/PNC_RelationshipTypes.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Relationships/PNC_RelationshipConstants.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Persistence/PNC_Persistence_CoreSocial.lua")
        T.load("ProjectHoomans", "server", "PNC/Social/RelationshipService/PNC_RelationshipService_Context.lua")
        T.load("ProjectHoomans", "server", "PNC/Social/RelationshipService/PNC_RelationshipService_Commit.lua")
        T.load("ProjectHoomans", "server", "PNC/Social/RelationshipService/PNC_RelationshipService_Queries.lua")

        local CoreActors = require "PsychopatzCore/Actors/PsychopatzActors"
        local Social = CoreActors.Social
        local Adapter = PNC.Persistence.CoreSocial

        -- Isolated Core registry
        local registry = CoreActors.NewRegistry()
        PsychopatzCore = PsychopatzCore or {}
        PsychopatzCore.Actors = CoreActors
        PsychopatzCore.Actors.DefaultRegistry = registry

        -- 1. Create a Core actor representing an NPC
        local actor, createErr = registry:Create({
            actorId = "actor:adversarial:trader",
            identitySeed = "seed-adversarial-trader",
            archetypeID = "trader.resident",
            providerLease = { leaseID = "lease:adversarial:1", provider = "DTAbstract", owner = "DynamicTrading" },
        })
        T.truthy(actor, createErr)

        local playerKey = "player:online:101"

        -- Initial Core social state
        local committedSocial, commitErr = registry:Commit(actor.actorId, {
            social = {
                relationships = {
                    [playerKey] = {
                        approval = 20,
                        respect = 15,
                        familiarity = 10,
                        revision = 1,
                        memories = {
                            { id = "mem_initial_meet", type = "meet", approvalEffect = 5 },
                        },
                        extensions = {
                            ["ProjectHoomans"] = {
                                baselineApproval = 5,
                                baselineRespect = 5,
                                state = "neutral",
                                bond = { schemaVersion = 1, class = "acquaintance", stage = "established" },
                            },
                        },
                    },
                },
            },
        })
        T.truthy(committedSocial, commitErr)

        -- Hoomans takes an early snapshot of this social state
        local staleHoomansRecord = {
            id = "npc:adversarial:trader",
            coreActorID = "actor:adversarial:trader",
            alive = true,
            social = Adapter.FromCoreSocial(committedSocial.social),
        }
        PNC.Registry = PNC.Registry or {}
        PNC.Registry.Get = function(id)
            if id == staleHoomansRecord.id then return staleHoomansRecord end
            return nil
        end
        PNC.Registry.MarkDirty = function() end

        -- Verify stale snapshot values
        T.equal(staleHoomansRecord.social.relationships[playerKey].approval, 20)
        T.equal(staleHoomansRecord.social.relationships[playerKey].revision, 1)

        -- 2. Dynamic Trading executes a trade in Core while Hoomans is dormant
        package.path = "../DynamicTrading/Contents/mods/DTCommon/" .. T.runtime("ProjectHoomans") .. "/media/lua/shared/?.lua;" .. package.path
        T.load("../DynamicTrading/Contents/mods/DTCommon/" .. T.runtime("ProjectHoomans") .. "/media/lua/shared/DTCommon/DTCommon_CoreActorPolicy.lua")
        local DTPolicy = DTCommon.CoreActorPolicy

        local playerObj = {
            getOnlineID = function() return 101 end,
        }
        local traderDTRecord = {
            ca = {
                actorID = "actor:adversarial:trader",
                relationshipPricing = true,
                priceBias = 0.0,
            },
        }

        local dtUpdatedSocial, tradeErr = DTPolicy.RecordTradeEvent(traderDTRecord, playerObj, {
            requestID = "trade_evt_101",
            approvalDelta = 8,
            familiarityDelta = 6,
            totalValue = 500,
        })
        T.truthy(dtUpdatedSocial, tradeErr)

        -- Check Core truth: approval is 28, revision is 2, DT extension and memory are present
        local coreActorAfterTrade = registry:Get("actor:adversarial:trader")
        local coreRelAfterTrade = Social.Get(coreActorAfterTrade.social, playerKey)
        T.truthy(coreRelAfterTrade, "Social.Get resolves playerKey (via alias or direct)")
        T.equal(coreRelAfterTrade.approval, 28, "Core approval after trade is 28")
        T.truthy(coreRelAfterTrade.extensions.DynamicTrading, "DT extension present in Core")
        T.equal(coreRelAfterTrade.extensions.DynamicTrading.totalTrades, 1)
        local hasTradeMem = false
        for _, m in ipairs(coreRelAfterTrade.memories) do
            if m.eventID == "dt:trade:trade_evt_101" or m.id == "dt:trade:trade_evt_101" then
                hasTradeMem = true
            end
        end
        T.truthy(hasTradeMem, "DT trade memory exists in Core")

        -- 3. ADVERSARIAL TEST: Stale Hoomans calls SyncToCore
        -- Stale record has approval 20, revision 1, NO DynamicTrading extension, NO trade memory.
        local syncOk, syncReason = Adapter.SyncToCore(staleHoomansRecord, PsychopatzCore)
        T.truthy(syncOk, syncReason)

        -- Inspect Core state after stale SyncToCore:
        local coreActorAfterStaleSync = registry:Get("actor:adversarial:trader")
        local coreRelAfterStaleSync = Social.Get(coreActorAfterStaleSync.social, playerKey)

        -- CRITICAL ASSERTIONS:
        -- A. DynamicTrading extension MUST NOT be wiped out
        T.truthy(coreRelAfterStaleSync.extensions.DynamicTrading ~= nil, "DT extension SURVIVED stale SyncToCore")
        T.equal(coreRelAfterStaleSync.extensions.DynamicTrading.totalTrades, 1, "DT totalTrades preserved")

        -- B. DT trade memory MUST NOT be wiped out
        local tradeMemSurvives = false
        for _, m in ipairs(coreRelAfterStaleSync.memories) do
            if m.eventID == "dt:trade:trade_evt_101" or m.id == "dt:trade:trade_evt_101" then
                tradeMemSurvives = true
            end
        end
        T.truthy(tradeMemSurvives, "DT trade memory SURVIVED stale SyncToCore")

        -- C. Stale Hoomans approval (20) MUST NOT overwrite newer Core approval (28)
        T.equal(coreRelAfterStaleSync.approval, 28, "Newer Core approval preserved against stale Hoomans snapshot")

        -- D. Hoomans record.social was refreshed with Core data
        local hoomansRefreshedRel = staleHoomansRecord.social.relationships[playerKey]
            or (coreRelAfterStaleSync.targetKey and staleHoomansRecord.social.relationships[coreRelAfterStaleSync.targetKey])
        T.truthy(hoomansRefreshedRel, "Hoomans record refreshed relationship exists")
        T.equal(hoomansRefreshedRel.approval, 28, "Hoomans record refreshed to Core approval")
        T.truthy(hoomansRefreshedRel.extensions.DynamicTrading, "Hoomans record received DT extension")

        -- 4. Hoomans now performs an authorized social mutation (e.g. +7 approval, updated bond, hoomans memory)
        local hoomansRel = PNC.Relationships.Get("npc:adversarial:trader", playerKey)
        T.truthy(hoomansRel)
        T.equal(hoomansRel.approval, 28, "Hoomans reads latest Core approval")

        -- Apply Hoomans mutation
        local hoomRelTarget = hoomansRefreshedRel.targetKey or playerKey
        staleHoomansRecord.social.relationships[hoomRelTarget].approval = 35
        staleHoomansRecord.social.relationships[hoomRelTarget].revision = coreRelAfterStaleSync.revision + 1
        staleHoomansRecord.social.relationships[hoomRelTarget].bond = {
            schemaVersion = 1,
            class = "friend",
            stage = "candidate",
        }
        table.insert(staleHoomansRecord.social.relationships[hoomRelTarget].memories, {
            id = "mem_hoomans_gift",
            type = "gift",
            approvalEffect = 7,
        })

        local hoomansSyncOk, hoomansSyncErr = Adapter.SyncToCore(staleHoomansRecord, PsychopatzCore)
        T.truthy(hoomansSyncOk, hoomansSyncErr)

        -- Inspect Core state after Hoomans mutation:
        local coreActorAfterHoomans = registry:Get("actor:adversarial:trader")
        local coreRelAfterHoomans = Social.Get(coreActorAfterHoomans.social, playerKey)

        T.equal(coreRelAfterHoomans.approval, 35, "Core approval reflects Hoomans +7 update")
        T.equal(coreRelAfterHoomans.extensions.ProjectHoomans.bond.class, "friend", "Core has updated Hoomans bond")
        T.truthy(coreRelAfterHoomans.extensions.DynamicTrading, "DT extension STILL intact after Hoomans update")
        T.equal(coreRelAfterHoomans.extensions.DynamicTrading.totalTrades, 1)

        -- Both memories (initial, DT trade, and Hoomans gift) must coexist!
        local foundMemIDs = {}
        for _, m in ipairs(coreRelAfterHoomans.memories) do
            local mid = m.id or m.eventID
            if mid then foundMemIDs[mid] = true end
        end
        T.truthy(foundMemIDs["mem_initial_meet"], "Initial meet memory exists")
        T.truthy(foundMemIDs["dt:trade:trade_evt_101"], "DT trade memory exists")
        T.truthy(foundMemIDs["mem_hoomans_gift"], "Hoomans gift memory exists")

        -- 5. DT executes second trade:
        local dtUpdatedSocial2, tradeErr2 = DTPolicy.RecordTradeEvent(traderDTRecord, playerObj, {
            requestID = "trade_evt_102",
            approvalDelta = 4,
            familiarityDelta = 5,
            totalValue = 250,
        })
        T.truthy(dtUpdatedSocial2, tradeErr2)

        local finalCoreActor = registry:Get("actor:adversarial:trader")
        local finalCoreRel = Social.Get(finalCoreActor.social, playerKey)
        T.near(finalCoreRel.approval, 39.04944, 0.001, "Final approval reflects 35 + personality-modulated 4")
        T.equal(finalCoreRel.extensions.DynamicTrading.totalTrades, 2, "DT totalTrades is now 2")
        T.equal(finalCoreRel.extensions.ProjectHoomans.bond.class, "friend", "Hoomans bond preserved after second trade")
    end)

    T.test("npc_authoring_portrait_framing", function()
        -- uses shared kernel T
        local F = require('tests/support/pnc_authoring_ui')()
        local function copy(v) if type(v) ~= 'table' then return v end; local out = {}; for k, child in pairs(v) do out[k] = copy(child) end; return out end
        PNC.NPCAuthoring = { Registry = { Copy = copy } }
        T.load('ProjectHoomans', 'client', 'PNC/UI/NPCAuthoring/PNC_NPCAuthoringPortraitView.lua')
        local e = F.Class:new(0, 0, 1060, 700, { mode = 'debug', uiScale = 1 })
        e:initialise(); e:instantiate()
        function e:refreshLoadoutPage() end -- this test isolates framing; slot navigation has its own fixture
        local targets = {}
        function e.portraitPanel:setTarget(_, spec) targets[#targets + 1] = spec; return true end
        e.portraitSourceSpec = { key = 'stable-look', appearance = { hairModel = 'Long', outfitItems = { 'Base.Hat' } }, equipment = { primaryFullType = 'Base.Axe' } }
        e:syncPageVisibility()
        T.equal(e.portraitMode, 'body', 'Bio starts with full body framing')
        T.equal(e.portraitPanel.zoom, -3)
        e.portraitPanel.zoom = 1
        e.tabPanel:activateView(e.appearanceTabName); e:syncPageVisibility()
        T.equal(e.portraitMode, 'face', 'Appearance activates face framing')
        T.equal(e.portraitPanel.zoom, 14)
        T.equal(e.portraitPanel.yOffset, -.85)
        T.truthy(targets[#targets].faceOnly, 'descriptor projection is face-specific')
        T.equal(#targets[#targets].appearance.outfitItems, 0, 'headgear does not obscure hair editing')
        T.equal(e.portraitSourceSpec.appearance.outfitItems[1], 'Base.Hat', 'framing does not mutate NPC clothing')
        e.tabPanel:activateView(e.generalTabName); e:syncPageVisibility()
        T.equal(e.portraitMode, 'body', 'leaving Appearance restores full body')
        T.equal(e.portraitPanel.zoom, 1, 'body zoom preference survives the face view')
        T.equal(targets[#targets].equipment.primaryFullType, 'Base.Axe', 'body equipment reappears')
        e.tabPanel:activateView(PNC.Translation.GetKey('UI_PNC_Authoring_Loadout', 'Loadout')); e:syncPageVisibility()
        T.equal(e.loadoutPart, nil, 'loadout opens without a selected region')
        T.equal(e.portraitPanel:getViewRegion(), 'body', 'loadout opens on the full actor')
        e:selectLoadoutPart('head')
        T.equal(e.portraitPanel:getViewRegion(), 'head', 'head selection uses the reusable Core camera API')
        T.equal(targets[#targets].faceOnly, false, 'loadout head framing keeps the equipped headgear visible')
        e:selectLoadoutPart('torso', 'left_arm')
        T.equal(e.portraitPanel:getViewRegion(), 'left_arm', 'clicked arm frames the arm while retaining torso slot navigation')
        e:selectLoadoutPart('legs')
        T.equal(e.portraitPanel:getViewRegion(), 'legs', 'leg selection activates lower-body framing')
        e.tabPanel:activateView(e.generalTabName); e:syncPageVisibility()
        T.equal(e.portraitPanel:getViewRegion(), 'body', 'leaving loadout restores the default body view')
        T.equal(e.portraitPanel.zoom, 1, 'region views preserve the existing body camera preference')
        e.tabPanel:activateView(PNC.Translation.GetKey('UI_PNC_Authoring_Loadout', 'Loadout')); e:syncPageVisibility()
        e.itemExplorer:setVisible(true)
        T.falsy(e.slotContent:onMouseUp(), 'a visible picker retains the current slot focus')
        T.equal(e.loadoutPart, 'legs')
        e.itemExplorer:setVisible(false)
        T.truthy(e.slotContent:onMouseUp(), 'clicking empty grid space clears the selection')
        T.equal(e.loadoutPart, nil)
        T.equal(e.loadoutViewRegion, nil)
        T.equal(e.portraitPanel:getViewRegion(), 'body')
        T.equal(e.portraitPanel.zoom, -3, 'deselection restores the default full-body zoom')
        e:selectLoadoutPart('torso')
        local model = {
            onMouseDown = function(view) view.mouseDown = true; return true end,
            onMouseUp = function(view) view.mouseDown = false; return true end,
        }
        e.portraitPanel.modelView = model
        e:syncPortraitView()
        model:onMouseDown(10, 10); model:onMouseUp(60, 10)
        T.equal(e.loadoutPart, 'torso', 'dragging to rotate the actor keeps the selected region')
        model:onMouseDown(10, 10); model:onMouseUp(10, 10)
        T.equal(e.loadoutPart, nil, 'a click on the preview clears the selected region')
        local updated = 0
        e.appearanceTab.voicePreview = { Update = function() updated = updated + 1 end }
        e:update(); T.equal(updated, 1, 'editor update releases completed menu audio')
        local now, waves = 1000, 0
        getTimeInMillis = function() return now end
        ZombRand = function() return 0 end
        function e.portraitPanel:playAnimation(id, duration)
            T.equal(id, 'greeting.wavehi')
            T.equal(duration, 2200)
            waves = waves + 1
        end
        e.tabPanel:activateView(e.appearanceTabName); e:syncPageVisibility()
        e.appearanceTab.voicePreview.handle = 1
        e:update()
        now = 9000
        e:update()
        T.equal(waves, 0, 'voice playback defers a due wave')
        e.appearanceTab.voicePreview.handle = 0
        e:update()
        T.equal(waves, 1, 'appearance preview waves after the initial idle')
        e:update()
        T.equal(waves, 1, 'wave cooldown prevents repeated triggers')
        e.portraitPanel:setVisible(false)
        now = 30000
        e:update()
        T.equal(waves, 1, 'hidden preview does not wave')
        T.equal(e.nextPreviewWaveAt, nil, 'hidden preview drops its pending wave')
        local axe = { type = 'Base.Axe' }
        instanceof = function(item, class) return item == axe and class == 'HandWeapon' end
        WeaponType = { getWeaponType = function() return { getType = function() return '2handed' end } end }
        PNC.Equipment = { CreateItem = function() return axe end }
        local attacks = {}
        function e.portraitPanel:setWeaponPreviewAttacking(value) attacks[#attacks + 1] = value end
        e.portraitPanel:setVisible(true)
        e.stowedPortraitKey = nil
        e.tabPanel:activateView(PNC.Translation.GetKey('UI_PNC_Authoring_Loadout', 'Loadout'))
        e:syncPageVisibility()
        T.equal(targets[#targets].previewHandItems.primary, axe, 'main Loadout portrait holds its primary weapon')
        T.equal(targets[#targets].previewWeaponPose, '2handed', 'primary item determines the native pose')
        e:update()
        now = now + 700
        e:update()
        T.equal(attacks[1], true, 'main portrait starts a preview attack')
        now = now + 900
        e:update()
        T.equal(attacks[2], false, 'portrait returns to its weapon-ready pose')
        e.width = 1560
        e:onResponsiveLayout()
        T.truthy(e.portraitPanel.width > 260, 'large editors give the Loadout portrait more width')
    end)

    T.test("npc_foundation_core_knowledge_adapter", function()
        -- uses shared kernel T
        T.load("tests/support/npc_foundation_fixture.lua")
        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
        local CoreKnowledge = PNC.Persistence.CoreKnowledge
        T.truthy(CoreKnowledge, "Core Knowledge adapter was not loaded")

        local notes = {
            ["char:alice"] = {
                revision = 4,
                discovered = {
                    ["history.backstory.hometown"] = {
                        status = "confirmed",
                        value = "backstory.shared.hometown.rosewood",
                        confidence = 1,
                        discoveredAt = 10,
                        lastUpdatedAt = 12,
                        primarySource = "direct_disclosure",
                        revision = 2,
                    },
                },
                evidence = {
                    {
                        id = "evidence:alice:hometown",
                        descriptorID = "history.backstory.hometown",
                        sourceType = "direct_disclosure",
                        direction = 1,
                        strength = 1,
                        reliability = 1,
                        createdAt = 12,
                        sourceEventID = "conversation:alice:one",
                        payload = { observedValue = "backstory.shared.hometown.rosewood" },
                        tags = { disclosure = true },
                    },
                },
            },
            ["char:bob"] = {
                revision = 2,
                discovered = {
                    ["history.backstory.hometown"] = {
                        status = "suspected",
                        value = "backstory.shared.hometown.muldraugh",
                        confidence = 0.3,
                        discoveredAt = 13,
                        lastUpdatedAt = 13,
                        primarySource = "rumor",
                        revision = 1,
                    },
                },
                evidence = {
                    {
                        id = "evidence:bob:hometown",
                        descriptorID = "history.backstory.hometown",
                        sourceType = "rumor",
                        direction = -1,
                        strength = 0.3,
                        reliability = 0.3,
                        createdAt = 13,
                        payload = { observedValue = "backstory.shared.hometown.muldraugh" },
                    },
                },
            },
        }

        PNC.NPCKnowledge = {
            Registry = {
                revision = 8,
                byCharacter = {
                    ["char:alice"] = { byNPC = { ["npc:portable:one"] = true } },
                    ["char:bob"] = { byNPC = { ["npc:portable:one"] = true } },
                },
            },
            EnsureLoaded = function() return true end,
            Get = function(characterUUID, npcID)
                if npcID ~= "npc:portable:one" then return nil end
                return notes[characterUUID]
            end,
        }

        local all, allReason = CoreKnowledge.BuildForNPC(
            PsychopatzCore, "npc:portable:one")
        T.truthy(all, allReason)
        T.equal(all.byPlayer["player:char:alice"].facts
            ["history.backstory.hometown"].status,
            "confirmed", "Alice status imported")
        T.equal(all.byPlayer["player:char:bob"].facts
            ["history.backstory.hometown"].status,
            "suspected", "Bob status imported")
        T.equal(all.byPlayer["player:char:alice"].facts
            ["history.backstory.hometown"].evidence[1].sourceEventID,
            "conversation:alice:one", "evidence identity imported")
        T.equal(all.byPlayer["player:char:alice"].facts
            ["history.backstory.hometown"].evidence[1].tags.disclosure,
            true, "evidence tags imported")

        local one, oneReason = CoreKnowledge.BuildForPlayer(
            PsychopatzCore, "char:alice", "npc:portable:one")
        T.truthy(one, oneReason)
        T.falsy(one.byPlayer["player:char:bob"],
            "player-scoped bridge leaked another character's facts")

        local registry = Actors.NewRegistry()
        local actor, actorReason = registry:Create({
            actorId = "npc:portable:one",
            identitySeed = "portable-hoomans-seed",
            starterItems = {},
            knowledge = all,
        })
        T.truthy(actor, actorReason)
        T.equal(actor.knowledge.byPlayer["player:char:alice"].facts
            ["history.backstory.hometown"].value,
            "backstory.shared.hometown.rosewood", "Core actor Knowledge value")
        T.falsy(actor.knowledge.biography,
            "portable bridge stored a biography paragraph")

        local unauthorized, unauthorizedReason = CoreKnowledge.CommitForPlayer(
            PsychopatzCore, registry, actor.actorId, "char:alice",
            "npc:portable:one", "client", actor.revision)
        T.equal(unauthorized, nil, "client Core Knowledge import rejected")
        T.equal(unauthorizedReason, "server_authority_required",
            "Core Knowledge import authority")

        local imported, importReason = CoreKnowledge.CommitForPlayer(
            PsychopatzCore, registry, actor.actorId, "char:alice",
            "npc:portable:one", "server", actor.revision)
        T.truthy(imported, importReason)
        T.truthy(imported.knowledge.byPlayer["player:char:alice"],
            "server Core Knowledge import missing player")
        T.falsy(imported.knowledge.byPlayer["player:char:bob"],
            "single-player Core Knowledge import leaked another player")

        local previousDescriptors = PNC.KnowledgeDescriptors
        PNC.KnowledgeDescriptors = {
            Get = function(id)
                if id == "history.backstory.hometown" then
                    return {
                        category = "history",
                        valueType = "text_enum",
                        presentation = { backstoryKind = "hometown" },
                    }
                end
                return nil
            end,
        }
        local dossier, dossierReason = CoreKnowledge.BuildDossierSnapshot(
            PsychopatzCore, imported, "char:alice")
        T.truthy(dossier, dossierReason)
        T.equal(dossier.npcID, actor.actorId, "Core dossier actor identity")
        T.equal(dossier.categories[1].id, "history", "Core dossier category")
        T.equal(dossier.categories[1].descriptors[1].value,
            "backstory.shared.hometown.rosewood", "Core dossier value")
        T.equal(dossier.categories[1].descriptors[1].evidenceCount, 1,
            "Core dossier evidence count")
        PNC.KnowledgeDescriptors = previousDescriptors

        local saved = registry:Save()
        T.truthy(saved, "Core Knowledge import save")
        local fresh = Actors.NewRegistry()
        T.truthy(fresh:Load(saved), "Core Knowledge import reload")
        local restored = fresh:Get(actor.actorId)
        T.equal(restored.knowledge.byPlayer["player:char:alice"].facts
            ["history.backstory.hometown"].value,
            "backstory.shared.hometown.rosewood",
            "server-imported Core Knowledge value did not reload")

        local valid, validReason = Actors.Knowledge.Validate(actor.knowledge)
        T.truthy(valid, validReason)
    end)
end)

return T.finish("social_relationships.social_relationships_alpha")
