-- Domain test suite: Toll contextual player speech + silent farewell close,
-- abstract fleeing rendezvous/regroup before far migration, and resource-gated
-- multi-day abstract recovery for injured non-player NPCs.
-- @allow-fault-injection: isolated unit harness stubs
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

local function resetPNCModules()
    for k in pairs(package.loaded) do
        if type(k) == "string" and string.sub(k, 1, 4) == "PNC/" then
            package.loaded[k] = nil
        end
    end
    T.addPackagePaths({
        { "ProjectHoomans", "shared" },
        { "ProjectHoomans", "server" },
        { "ProjectHoomans", "client" },
        { "PsychopatzCore", "shared" },
    })
end

T.test("toll_decision_speaks_contextual_reply_and_closes_without_farewell", function()
    resetPNCModules()
    local spoken = {}
    local sentCommands = {}
    local hostCloseReasons = {}

    PsychopatzCore = {
        RuntimeRole = { AllowsServerCode = function() return true end },
    }
    getSpecificPlayer = function() return { Say = function() end } end
    getTimestampMs = function() return 1234 end
    sendClientCommand = function(_, mod, cmd, args)
        sentCommands[#sentCommands + 1] = { mod = mod, cmd = cmd, args = args }
    end

    PNC = {
        Const = { MODULE = "PNC", CMD_FACTION_TOLL_RESPONSE = "FactionTollResponse" },
        PlayerSpeech = {
            Speak = function(_, text, opts)
                spoken[#spoken + 1] = { text = text, opts = opts }
            end,
        },
        Conversation = {
            InlineChat = {
                State = {},
                Internal = {
                    Config = {},
                    Diagnostics = {},
                    Targets = { ClearHighlights = function() end },
                },
            },
        },
    }

    local TollConvo = require("PNC/Conversation/PNC_FactionTollConversation")
    local Session = require("PNC/Conversation/InlineChat/PNC_InlineChatSession")
    T.truthy(Session ~= nil, "InlineChatSession should load")

    -- Set up an active toll demand and submit 'pay' with Dialogue packs loaded
    T.addPackagePaths({ { "ProjectHoomans", "common" }, { "PsychopatzCore", "common" } })
    require("PsychopatzCore/ConvoEngine/ConvoSessionNLP")
    require("tests.dialogue_test_loader").loadAll()
    TollConvo.ActiveDemand = { demandID = "toll_1", kind = "demand", amount = 50 }
    local ok = TollConvo.SubmitDecision("pay")
    T.truthy(ok, "SubmitDecision('pay') should succeed")
    T.equal(#sentCommands, 1, "should send client command")
    T.equal(#spoken, 1, "should speak a contextual player line")
    T.truthy(string.find(string.lower(spoken[1].text), "take it", 1, true) ~= nil
        or string.find(string.lower(spoken[1].text), "take what", 1, true) ~= nil,
        "pay reply should be contextual, not a friendly farewell")
    T.truthy(spoken[1].opts and spoken[1].opts.suppressSocialReaction == true,
        "player toll reply should suppress unrelated social reaction")

    -- Verify InlineChat.Close("toll_response") passes silent reason to host
    local InlineChat = PNC.Conversation.InlineChat
    InlineChat.State.hasUserSubmitted = true
    InlineChat.State.host = {
        close = function(_, reason)
            hostCloseReasons[#hostCloseReasons + 1] = reason
        end,
    }
    InlineChat.State.hosts = { InlineChat.State.host }
    InlineChat.Close("toll_response")
    T.equal(hostCloseReasons[1], "toll_response",
        "toll_response must be treated as a silent close reason")
end)

T.test("fleeing_group_rendezvous_regroups_before_far_migration", function()
    resetPNCModules()
    local worldAge = 20.0
    local emitted = {}
    local migrations = {}
    local records = {
        npc_a = { id = "npc_a", alive = true, presenceState = "ABSTRACT", x = 140, y = 100, z = 0 },
        npc_b = { id = "npc_b", alive = true, presenceState = "LIVE", x = 115, y = 102, z = 0 },
    }
    local liveBodies = { npc_b = {} }

    PsychopatzCore = {
        RuntimeRole = {
            AllowsServerCode = function() return true end,
            HasServerAuthority = function() return true end,
        },
    }

    PNC = {
        Const = { PRESENCE_LIVE = "LIVE", PRESENCE_ABSTRACT = "ABSTRACT" },
        Core = { Now = function() return 10000 end },
        Registry = {
            Get = function(id) return records[id] end,
            GetLiveZombie = function(id) return liveBodies[id] end,
            MarkDirty = function() end,
        },
        HoomansWorldView = {
            WorldAgeHours = function() return worldAge end,
            Emit = function(evt, payload) emitted[#emitted + 1] = { evt = evt, payload = payload } end,
            Touch = function() end,
            Registry = { groupsByID = {} },
        },
        DirectorConfig = {
            MISSIONS = { FLEE = true, REGROUP = true, SCAVENGE = true },
            STATES = { IDLE = true, WAITING = true, TRAVELING = true, ACTIVE = true, ARRIVED = true },
            MIN_MISSION_DURATION_HOURS = 0,
            TRAVEL_SPEED_TILES_PER_HOUR = 60,
            MIN_TRAVEL_HOURS = 0.5,
            MAX_TRAVEL_HOURS = 8,
        },
        AbstractGroups = {},
        AbstractGroupManagerInternal = {
            Authority = function() return true end,
            Touch = function() end,
        },
        AbstractLocations = {
            Get = function() return nil end,
            Depart = function() end,
        },
        AbstractEncounters = {},
        AbstractActions = {},
        AbstractResourceNeeds = {},
        AbstractTraversal = { Internal = {} },
    }

    local Groups = require("PNC/Director/AbstractGroupManager/PNC_AbstractGroupManager_State")
    Groups.Get = function(id) return PNC.HoomansWorldView.Registry.groupsByID[id] end
    Groups.HasLiveMembers = function(group)
        for _, id in ipairs(group.memberIds or {}) do
            if liveBodies[id] or (records[id] and records[id].presenceState == "LIVE") then
                return true
            end
        end
        return false
    end
    Groups.RefreshLOD = function(group)
        return Groups.HasLiveMembers(group) and "ACTIVE" or "ABSTRACT"
    end

    require("PNC/Director/AbstractTraversal/PNC_AbstractTraversal_Travel")
    local Traversal = PNC.AbstractTraversal
    Traversal.BeginFarMigration = function(group, opts, at)
        migrations[#migrations + 1] = { groupId = group.id, opts = opts, at = at }
        group.mission = "FLEE_MIGRATE"
        group.state = "TRAVELING"
        return true, "far_migration_started"
    end

    local group = {
        id = "grp_1",
        state = "ACTIVE",
        mission = "SCAVENGE",
        simulation = { lod = "ACTIVE" },
        memberIds = { "npc_a", "npc_b" },
        location = { id = "loc_1", x = 100, y = 100, z = 0 },
    }
    PNC.HoomansWorldView.Registry.groupsByID[group.id] = group

    -- Member A abstracts first while Member B is still LIVE
    local ok1, reason1 = Traversal.BeginRendezvousRegroup(group, {
        memberId = "npc_a",
        memberX = 140,
        memberY = 100,
        threatX = 100,
        threatY = 100,
    }, worldAge)
    T.truthy(ok1, "first abstracting member should establish rendezvous")
    T.equal(reason1, "rendezvous_waiting", "should wait while squadmate is still live")
    T.equal(group.mission, "REGROUP", "group mission should be REGROUP")
    T.equal(#migrations, 0, "must NOT begin far migration before squad regroups")

    -- Traversal.Advance while B is still live and before timeout holds at rendezvous
    local advOk, advReason = Traversal.Advance(group, worldAge + 0.5)
    T.falsy(advOk, "should hold during regroup")
    T.equal(advReason, "rendezvous_regrouping", "Advance should report rendezvous_regrouping")

    -- Now Member B abstracts and joins rendezvous -> triggers regroup + far migration
    liveBodies.npc_b = nil
    records.npc_b.presenceState = "ABSTRACT"
    local ok2, reason2 = Traversal.BeginRendezvousRegroup(group, {
        memberId = "npc_b",
        memberX = 135,
        memberY = 110,
        threatX = 100,
        threatY = 100,
    }, worldAge + 0.6)
    T.truthy(ok2, "second abstracting member should complete regroup")
    T.equal(reason2, "rendezvous_regrouped_migrating", "should transition to far migration once all abstract")
    T.equal(#migrations, 1, "should start exactly one far migration after regrouping")
    T.truthy(group.rendezvous == nil, "rendezvous state should clear once regrouped")
end)

T.test("abstract_recovery_heals_over_days_and_stalls_without_medical_or_food", function()
    resetPNCModules()
    local worldAge = 100.0
    local woundsCleared = {}
    local recoveredCalls = {}

    local records = {
        neutral_1 = {
            id = "neutral_1",
            alive = true,
            presenceState = "ABSTRACT",
            health = { current = 30, max = 100, state = "incapacitated" },
            wounds = { parts = { Torso_Upper = { damage = 40, cut = true } } },
        },
        companion_1 = {
            id = "companion_1",
            alive = true,
            isCompanion = true,
            presenceState = "ABSTRACT",
            health = { current = 40, max = 100, state = "normal" },
        },
    }

    PsychopatzCore = {
        RuntimeRole = {
            AllowsServerCode = function() return true end,
            HasServerAuthority = function() return true end,
        },
    }

    PNC = {
        Const = { PRESENCE_LIVE = "LIVE", PRESENCE_ABSTRACT = "ABSTRACT" },
        Core = { Now = function() return 10000 end },
        Registry = {
            Get = function(id) return records[id] end,
            GetLiveZombie = function() return nil end,
            MarkDirty = function() end,
        },
        NPCWounds = {
            Clear = function(rec)
                woundsCleared[rec.id] = true
                rec.wounds = { parts = {} }
            end,
            SetOverallHealth = function(rec, hp) rec.health.current = hp end,
        },
        Health = {
            Recover = function(rec)
                recoveredCalls[rec.id] = true
                rec.health.current = rec.health.max
                rec.health.state = "normal"
            end,
        },
        HoomansWorldView = {
            WorldAgeHours = function() return worldAge end,
            Emit = function() end,
            Touch = function() end,
            Registry = { groupsByID = {} },
        },
        DirectorConfig = { MISSIONS = {}, STATES = {} },
        AbstractGroups = {},
        AbstractGroupManagerInternal = {
            Authority = function() return true end,
            Touch = function() end,
        },
        AbstractLocations = { Depart = function() end },
    }

    local Groups = require("PNC/Director/AbstractGroupManager/PNC_AbstractGroupManager_State")

    local group = {
        id = "grp_neutral",
        memberIds = { "neutral_1", "companion_1" },
        resources = { medical = 0, food = 20 },
    }

    -- Initialize timer at t = 100
    Groups.TickAbstractRecovery(group, 100.0)
    T.equal(records.neutral_1.health.abstractRecoveryTargetHours, 72,
        "incapacitated NPC should require 3 days (72h)")

    -- Advance 24h with 0 medical -> should stall!
    local healed0 = Groups.TickAbstractRecovery(group, 124.0)
    T.equal(healed0, 0, "should not heal when medical == 0")
    T.equal(records.neutral_1.health.abstractRecoveryStalled, "no_medical",
        "should record no_medical stall reason")
    T.equal(records.neutral_1.health.current, 30, "HP must remain unchanged while stalled")

    -- Resupply medical and advance 24h -> partial progress + resource consumption
    group.resources.medical = 10
    local healed1 = Groups.TickAbstractRecovery(group, 148.0)
    T.equal(healed1, 1, "should heal injured neutral member once medical > 0 and food > 0")
    T.truthy(records.neutral_1.health.current > 30, "HP should rise after 1 day of curing")
    T.truthy(group.resources.medical < 10 and group.resources.food < 20,
        "should consume medical and food points")
    T.equal(records.companion_1.health.current, 40,
        "player-owned companion must not be modified by neutral abstract recovery")

    -- Advance another 48h (total 72h = 3 days) -> full recovery
    local healed2 = Groups.TickAbstractRecovery(group, 196.0)
    T.equal(healed2, 1, "should complete recovery on day 3")
    T.truthy(woundsCleared.neutral_1 == true, "should clear wounds on completion")
    T.truthy(recoveredCalls.neutral_1 == true, "should recover from incapacitated on completion")
    T.equal(records.neutral_1.health.state, "normal", "state should return to normal")
    T.equal(records.neutral_1.health.current, 100, "HP should be full")
end)

T.test("scene_speech_lock_blocks_unrelated_beats_and_releases_cleanly", function()
    resetPNCModules()
    local delivered = {}
    local nowVal = 5000

    PsychopatzCore = {
        RuntimeRole = { AllowsServerCode = function() return true end },
    }
    PNC = {
        Core = {
            Now = function() return nowVal end,
            ForEachPlayer = function(fn)
                fn({
                    _username = "p1",
                    getUsername = function() return "p1" end,
                    getX = function() return 100 end,
                    getY = function() return 100 end,
                    getZ = function() return 0 end,
                })
            end,
        },
        Network = {
            SendConversationRelationshipForNPC = function(_, payload)
                delivered[#delivered + 1] = payload
                return true
            end,
        },        ConvoEngine = {},
    }

    local Transport = require("PNC/ConvoEngine/PNC_SemanticSpeechTransport")
    Transport.ResetSceneLocks()
    Transport.CanHear = function() return true end
    Transport.ReserveNeutralCooldown = function() return true end

    local npc = { id = "looter_scene_1", alive = true, x = 101, y = 100, z = 0 }

    -- Acquire a scene lock for looter hold-up
    local locked = Transport.AcquireSceneLock("scene:looter:1", { "looter_scene_1" }, {
        ownerFamily = "world_looter_toll",
        ownerTopic = "looter_toll",
        minPriority = 95,
        ttlMs = 10000,
        now = nowVal,
    })
    T.truthy(locked, "AcquireSceneLock should succeed")

    local allowAll = function() return true end

    -- 1. Unrelated ambient/loot beat MUST be dropped while locked
    local sentLoot = Transport.Deliver(npc, nowVal + 500, {
        eventRef = "loot_1",
        eventType = "world_loot",
        family = "world_loot",
        topic = "loot",
        lane = "beat",
        priority = 45,
        text = "Got something!",
        audienceFilter = allowAll,
    })
    T.equal(sentLoot, 0, "unrelated loot beat must be dropped while scene lock is active")

    -- 2. Scene-owned line MUST pass through
    local sentScene = Transport.Deliver(npc, nowVal + 600, {
        eventRef = "toll_1",
        eventType = "world_looter_toll",
        family = "world_looter_toll",
        topic = "looter_toll",
        lane = "scene",
        priority = 80,
        text = "Hand over the cash!",
        audienceFilter = allowAll,
    })
    T.equal(sentScene, 1, "scene-owned line must pass through active scene lock")

    -- 3. Urgent crisis (>= minPriority) MUST still break through
    local sentCrisis = Transport.Deliver(npc, nowVal + 700, {
        eventRef = "bite_1",
        eventType = "combat_bite",
        family = "combat_wound",
        topic = "combat_wound",
        lane = "beat",
        priority = 98,
        text = "Agh, I'm bitten!",
        audienceFilter = allowAll,
    })
    T.equal(sentCrisis, 1, "urgent crisis >= minPriority must break through scene lock")

    -- 4. After releasing the lock, normal beats flow again
    Transport.ReleaseSceneLock("scene:looter:1")
    local sentAfter = Transport.Deliver(npc, nowVal + 800, {
        eventRef = "loot_2",
        eventType = "world_loot",
        family = "world_loot",
        topic = "loot",
        lane = "beat",
        priority = 45,
        text = "Got something!",
        audienceFilter = allowAll,
    })
    T.equal(sentAfter, 1, "normal beats must resume after ReleaseSceneLock")
end)

T.finish()
