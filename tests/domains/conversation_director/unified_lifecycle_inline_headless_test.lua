-- Regression suite for Phase 3 ProjectHoomans Unified Lifecycle, Live Idle,
-- Parked-Caravan Eligibility, CoPresence Audience/Provider Dispatch, and
-- Headless InlineChat External Opener Seam.
-- @allow-fault-injection: isolated Phase 3 unit seam stubs for lifecycle, CoPresence, and headless opener verification
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("conversation_director.unified_lifecycle_inline_headless", function()
    T.test("world_clock_stat_schedule_and_parked_caravan_policy", function()
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "server" },
        })
        local CoreClock = require "PsychopatzCore/Runtime/PC_WorldClock"
        local CoreStat = require "PsychopatzCore/Actors/PsychopatzDeterministicStat"
        local PHClock = T.load("ProjectHoomans", "shared", "PNC/Core/Base/PNC_WorldClock.lua")
        local PHStat = T.load("ProjectHoomans", "shared", "PNC/Core/Needs/PNC_DeterministicStat.lua")

        CoreClock.SetTestWorldAgeHours(37.0)
        local h, ok = PHClock.GetWorldAgeHours()
        T.near(h, 37.0, 0.001, "PNC.WorldClock delegates to Core WorldClock")
        T.equal(ok, true)
        T.equal(PHStat, CoreStat, "PNC.DeterministicStat delegates directly to Core")
        CoreClock.Reset()

        PNC = PNC or {}
        PNC.Core = { IsAuthority = function() return true end, Now = function() return 5000 end, Distance = function() return 0.1 end }
        PNC.Const = { PRESENCE_LIVE = "live", ORDER_ROAM = "roam", ORDER_GUARD = "guard", ORDER_CAMP = "camp", GUARD_STOP_DISTANCE = 0.55 }
        PNC.Factions = {
            Get = function(fid)
                if fid == "fac_visit" then
                    return { id = fid, mobile = { visit = { active = true } } }
                elseif fid == "fac_rdv" then
                    return { id = fid, mobile = { destinationKind = "RENDEZVOUS", groupID = "grp_rdv" } }
                end
                return nil
            end,
        }
        PNC.Groups = {
            Get = function(gid)
                if gid == "grp_rdv" then return { id = gid, state = "WAITING" } end
                return nil
            end,
        }
        T.load("ProjectHoomans", "server", "PNC/Tasking/Autonomy/Executors/PNC_AutonomyExecutor_RoamAmbient_Policy.lua")
        T.load("ProjectHoomans", "server", "PNC/Tasking/Autonomy/Executors/PNC_AutonomyExecutor_RoamAmbient_Schedule.lua")
        local Roam = PNC.AutonomyExecutors.RoamAmbient

        local visitRec = {
            id = "caravan_visit_1", alive = true, presenceState = "live",
            orderSpec = { kind = "guard" }, affiliation = { factionID = "fac_visit" },
            runtime = {},
        }
        local rdvRec = {
            id = "caravan_rdv_1", alive = true, presenceState = "live",
            orderSpec = nil, affiliation = { factionID = "fac_rdv", groupID = "grp_rdv" },
            runtime = {},
        }
        local zombie = {}
        T.truthy(Roam.IsParkedMobileHold(visitRec), "settlement visit recognized as parked hold")
        T.truthy(Roam.IsRoamOrder(visitRec), "settlement visit admitted into RoamAmbient")
        T.truthy(Roam.CanAttempt(visitRec, zombie, nil, 5000), "settlement visit passes CanAttempt without roaming table")
        T.truthy(Roam.IsParkedMobileHold(rdvRec), "rendezvous WAITING recognized as parked hold")
        T.truthy(Roam.CanAttempt(rdvRec, zombie, nil, 5000), "rendezvous WAITING passes CanAttempt")

        local plan = Roam.GetActionPlan(visitRec, 24 + 21.0, 21.0)
        T.truthy(plan and plan.action == "sleep", "schedule delegates to Core ActorDailyLifecycle")
    end)

    T.test("eat_drink_secondary_props_and_copresence_audience_and_headless_opener", function()
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "server" },
            { "ProjectHoomans", "client" },
        })
        PNC = PNC or {}
        PNC.AnimationScenes = {
            Registry = {},
            Pools = { idle = {} },
            Internal = {},
            Register = function(id, def)
                PNC.AnimationScenes.Registry[id] = def
                if def.pool then
                    PNC.AnimationScenes.Pools[def.pool] = PNC.AnimationScenes.Pools[def.pool] or {}
                    PNC.AnimationScenes.Pools[def.pool][#PNC.AnimationScenes.Pools[def.pool] + 1] = id
                end
            end,
            Get = function(id) return PNC.AnimationScenes.Registry[id] end,
        }
        T.load("ProjectHoomans", "shared", "PNC/Core/Visuals/PNC_AnimationSceneDefinitions_Base.lua")
        local eatSteps = PNC.AnimationScenes.Internal.EAT_STEPS
        local drinkSteps = PNC.AnimationScenes.Internal.DRINK_STEPS
        T.equal(eatSteps[1].props.secondaryFrom, "action_item", "eat step attaches secondary action_item")
        T.equal(eatSteps[1].props.fallbackSecondary, "Base.TinnedBeans")
        T.equal(eatSteps[4].props, nil, "wipe_brow stays prop-free")
        T.equal(drinkSteps[1].props.fallbackSecondary, "Base.WaterBottle")
        T.equal(drinkSteps[2].props, nil, "drink wipe_brow stays prop-free")
        T.truthy(PNC.AnimationScenes.Get("idle.stretch") and PNC.AnimationScenes.Get("idle.yawn") and PNC.AnimationScenes.Get("idle.shiver"))

        -- CoPresence audience fix (no undefined okCtx/ctxMod)
        local nearPlayer = { getX = function() return 105 end, getY = function() return 102 end, getZ = function() return 0 end }
        local farPlayer = { getX = function() return 500 end, getY = function() return 500 end, getZ = function() return 0 end }
        PsychopatzCore = PsychopatzCore or {}
        PsychopatzCore.Players = { List = function() return { nearPlayer, farPlayer } end }
        PNC.CoPresenceService = { Internal = {}, AMBIENT_BUBBLE_RADIUS = 18, StoryCooldownUntil = {} }
        T.load("ProjectHoomans", "server", "PNC/Tasking/Autonomy/PNC_CoPresenceService_Topics.lua")
        local parts, aud = PNC.CoPresenceService.Internal.buildParticipantsAndAudience(
            { id = "npc_1", x = 100, y = 100, z = 0 },
            { { id = "npc_2", x = 102, y = 100, z = 0 } },
            nil,
            18
        )
        T.equal(#parts, 2)
        T.equal(#aud, 1, "CoPresence audience collects nearby player within radius")
        T.equal(aud[1], nearPlayer)

        -- Headless InlineChat external opener seam
        local Openers = T.load("ProjectHoomans", "client", "PNC/Conversation/PNC_ConversationOpeners.lua")
        Openers.Register({
            id = "test.dtlive.opener",
            priority = 90,
            canOpen = function(entry) return entry and entry.isTrader == true end,
            open = function() return true end,
            buildHeadlessSpec = function(entry, player)
                return {
                    npcID = entry.id,
                    mode = "physical",
                    sceneMode = "single",
                    fullView = false,
                    context = { traderId = entry.id, player = player, customFromOpener = true },
                }
            end,
        })
        local capturedDef = nil
        PsychopatzCore.Conversation = {
            CreateHeadless = function(def)
                capturedDef = def
                return { spec = def, closed = false }
            end,
        }
        PNC.Conversation.BuildDefinition = function()
            error("BuildDefinition must NOT be called when external buildHeadlessSpec handles entry")
        end
        PNC.Conversation.InlineChat = { Internal = { Config = {} }, State = {} }
        PNC.CompanionTargetResolver = { NormalizeMode = function(m) return m end }
        package.preload["PNC/Conversation/PNC_ConversationTime"] = function() return true end
        package.preload["PNC/Conversation/PNC_ConversationGroup"] = function() return true end
        local Hosts = T.load("ProjectHoomans", "client", "PNC/Conversation/InlineChat/PNC_InlineChatHosts.lua")
        local traderEntry = { id = "tr_live_1", isTrader = true, zombie = { kind = "live_body" } }
        local host = Hosts.Build(traderEntry, nearPlayer)
        T.truthy(host ~= nil, "Hosts.Build succeeds via external headless opener")
        T.equal(capturedDef.context.customFromOpener, true)
        T.equal(capturedDef.sceneMode, "single")
        T.equal(capturedDef.fullView, false)
        T.equal(capturedDef.surface, "inline_world")
        T.equal(capturedDef.character, traderEntry.zombie)
        Openers.Unregister("test.dtlive.opener")
    end)
end)

T.finish("conversation_director.unified_lifecycle_inline_headless")
