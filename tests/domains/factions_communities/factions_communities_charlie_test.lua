-- Consolidated ProjectHoomans domain test suite: factions_communities/factions_communities_charlie (2 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("factions_communities.factions_communities_charlie", function()
    T.test("social_faction_attack", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "server" },
            { "ProjectHoomans", "shared" },
        })

        local events = {}
        local presentations = {}
        local logs = {}
        local player = {}
        local victim = {
            id = "diddy-victim",
            alive = true,
            affiliation = { factionID = "diddy-club" },
        }
        local teammate = {
            id = "diddy-teammate",
            alive = true,
            affiliation = { factionID = "diddy-club" },
        }
        local follower = {
            id = "player-follower",
            alive = true,
            affiliation = { factionID = "player-faction" },
        }

        isServer = function() return true end
        isClient = function() return false end

        PNC = {
            Config = {
                Relationships = {
                    EnableSocialEvents = true,
                    DebugCombatCallbacks = true,
                },
            },
            Core = {
                IsAuthority = function() return true end,
                Now = function() return 1000 end,
                LogInfo = function(message) logs[#logs + 1] = message end,
            },
            EntityRef = {
                ForNPC = function(id) return "npc:" .. tostring(id) end,
            },
            SocialEventHooks = {
                ResolvePlayerKey = function() return "player:tester:character" end,
            },
            SocialEventHooksInternal = {
                WorldAgeHours = function() return 10 end,
            },
            Factions = {
                GetFactionID = function(record)
                    return record and record.affiliation
                        and record.affiliation.factionID or nil
                end,
                GetPlayerDiplomacyFaction = function()
                    return { id = "player-faction" }
                end,
                GetMembers = function(factionID)
                    T.equal(factionID, "diddy-club", "victim faction roster lookup")
                    return {
                        {
                            npcID = victim.id,
                            alive = true,
                            affiliation = victim.affiliation,
                        },
                        {
                            npcID = teammate.id,
                            alive = true,
                            affiliation = teammate.affiliation,
                        },
                        {
                            npcID = follower.id,
                            alive = true,
                            affiliation = follower.affiliation,
                        },
                    }
                end,
            },
            Registry = {
                Get = function(id)
                    if id == victim.id then return victim end
                    if id == teammate.id then return teammate end
                    if id == follower.id then return follower end
                    return nil
                end,
            },
            SocialEvents = {
                Emit = function(event)
                    events[#events + 1] = event
                    return {
                        ok = true,
                        eventID = event.id,
                        details = {
                            {
                                relationshipBefore = {
                                    approval = 10,
                                    respect = 10,
                                    familiarity = 0,
                                },
                                relationshipAfter = {
                                    approval = event.type == "faction_member_attacked"
                                        and 8 or 7,
                                    respect = event.type == "faction_member_attacked"
                                        and 7 or 6,
                                    familiarity = 0,
                                },
                            },
                        },
                    }
                end,
            },
            Network = {
                SendConversationRelationshipForNPC = function(
                    targetPlayer, npcID, reason, context
                )
                    presentations[#presentations + 1] = {
                        targetPlayer = targetPlayer,
                        npcID = npcID,
                        reason = reason,
                        context = context,
                    }
                    return true, nil
                end,
            },
        }

        Events = {
            OnBeingHitByZombie = { Add = function() end },
            OnTick = { Add = function() end },
        }

        T.load("ProjectHoomans", "server",
            "PNC/Social/SocialEventHooks/PNC_SocialEventHooks_DamageAdapter.lua")

        local H = PNC.SocialEventHooksInternal
        local applied, reason = H.RecordPlayerDamagedNPC(
            player,
            victim,
            {
                amount = 20,
                attackType = "melee",
                attackKind = "player_weapon_event",
                source = "player_weapon_event",
            }
        )

        T.equal(applied, true, "victim damage event applies")
        T.equal(reason, "presented", "victim damage event is presented")
        T.equal(#events, 2, "victim and faction teammate events are emitted")
        T.equal(events[1].type, "player_damaged_npc", "victim event type")
        T.equal(events[1].targetKey, "npc:diddy-victim", "victim event target")
        T.equal(events[2].type, "faction_member_attacked",
            "faction teammate event type")
        T.equal(events[2].targetKey, "npc:diddy-teammate",
            "faction teammate event target")
        T.equal(events[2].context.victimNPCID, victim.id,
            "faction teammate event preserves victim")
        T.equal(events[2].context.victimFactionID, "diddy-club",
            "faction teammate event preserves victim faction")
        T.equal(events[2].context.attackerFactionID, "player-faction",
            "faction teammate event preserves attacker faction")
        T.equal(events[2].context.relationshipScope, "faction_member",
            "faction teammate relationship scope")
        T.equal(#presentations, 2, "victim and faction teammate arrows are presented")
        T.equal(presentations[1].reason, "player_damaged_npc",
            "victim uses direct relationship presentation")
        T.equal(presentations[2].reason, "faction_member_attacked",
            "teammate uses faction relationship presentation")
        T.truthy(events[1].id ~= events[2].id,
            "victim and teammate events have unique IDs")

        local foundFollowerDispatch = false
        for _, event in ipairs(events) do
            if event.targetKey == "npc:" .. follower.id then
                foundFollowerDispatch = true
            end
        end
        T.falsy(foundFollowerDispatch, "player follower is not penalized")
        T.contains(table.concat(logs, "\n"), "memberNPCID=player-follower",
            "follower exclusion is logged")
        T.contains(table.concat(logs, "\n"), "reason=members_notified",
            "faction propagation summary is logged")
    end)

    T.test("unified_group_navigation_and_preemption", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "PsychopatzCore", "common" },
        })

        local nowMs = 20000
        local squares = {}
        local function sqKey(x, y, z)
            return tostring(math.floor(x)) .. ":" .. tostring(math.floor(y))
                .. ":" .. tostring(math.floor(z or 0))
        end

        local function makeSquare(x, y, z, opts)
            opts = opts or {}
            local sq = {
                x = x, y = y, z = z or 0,
                indoor = opts.indoor == true,
                building = opts.building,
                room = opts.room,
                solid = opts.solid == true,
                getX = function(self) return self.x end,
                getY = function(self) return self.y end,
                getZ = function(self) return self.z end,
                isInARoom = function(self) return self.indoor end,
                getBuilding = function(self) return self.building end,
                getRoom = function(self) return self.room end,
                TreatAsSolidFloor = function() return true end,
                hasFloor = function() return true end,
                isSolid = function(self) return self.solid end,
                isSolidTrans = function() return false end,
                isFree = function() return true end,
            }
            squares[sqKey(x, y, z or 0)] = sq
            return sq
        end

        for x = 0, 55 do
            for y = 0, 55 do
                makeSquare(x, y, 0, {})
            end
        end

        getCell = function()
            return {
                getGridSquare = function(_, x, y, z)
                    return squares[sqKey(x, y, z)]
                end,
            }
        end

        PNC = {
            Core = {
                Now = function() return nowMs end,
                Distance = function(x1, y1, x2, y2)
                    local dx, dy = x2 - x1, y2 - y1
                    return math.sqrt(dx * dx + dy * dy)
                end,
            },
            Const = {
                PRESENCE_LIVE = "live",
                PRESENCE_ABSTRACT = "abstract",
                ENGINE_PATH_REPLAN_MS = 250,
                ENGINE_PATH_REQUEST_BUDGET_WINDOW_MS = 50,
                ENGINE_PATH_REQUEST_BUDGET_PER_WINDOW = 20,
            },
        }

        require "PsychopatzCore/Travel/PsychopatzTravel"
        require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorld"
        T.load("ProjectHoomans", "shared", "PNC/Core/Pathing/PNC_TraversalQuery.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Pathing/PNC_IndoorEgressResolver.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Pathing/PNC_LoadedPortalProjector.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Pathing/PNC_GroupNavigationService.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/ActorControl/PNC_ActorControl.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Pathing/PNC_NavigationRouter.lua")

        local GroupNav = PNC.GroupNavigationService
        local Coordinator = PsychopatzCore.Travel.GroupCorridorCoordinator
        local Router = PNC.NavigationRouter

        GroupNav.Reset()

        local function makeBody(x, y)
            return {
                x = x, y = y, z = 0,
                getX = function(self) return self.x end,
                getY = function(self) return self.y end,
                getZ = function(self) return self.z end,
                getSquare = function(self) return squares[sqKey(self.x, self.y, self.z)] end,
                getForwardDirection = function() return { getX = function() return 1 end, getY = function() return 0 end } end,
            }
        end

        -- 1. Unified clustering keys across AI factions, player colonists, and convoys.
        local raider = { id = "r1", factionID = "raider_clan_1", x = 10, y = 10, z = 0 }
        local colonist = { id = "c1", ownerCharacterUUID = "player-uuid-1", x = 10, y = 10, z = 0 }
        local convoyRec = { id = "v1", travel = { convoyId = "convoy:9", speedProfile = "walk" }, x = 10, y = 10, z = 0 }
        T.equal(GroupNav.BuildAffiliationKey(raider), "fac:raider_clan_1", "AI faction affiliation key")
        T.equal(GroupNav.BuildAffiliationKey(colonist), "owner:player-uuid-1", "colonist/follower affiliation key")
        T.equal(GroupNav.BuildAffiliationKey(convoyRec), "convoy:convoy:9", "convoy affiliation key")

        -- 2. 6-member faction squad solves ONE Tier 2 portal for the subgroup (>= 75% reduction).
        local squad = {}
        local bodies = {}
        local target = { x = 500, y = 10, z = 0, mode = "walk" }
        local sharedRoute = {
            points = {
                { x = 10, y = 10, z = 0, tag = "origin" },
                { x = 150, y = 10, z = 0, tag = "street_node" },
                { x = 300, y = 10, z = 0, tag = "street_node" },
                { x = 500, y = 10, z = 0, tag = "destination" },
            },
            totalDistance = 490,
        }
        for i = 1, 6 do
            squad[i] = {
                id = "sq_" .. i,
                factionID = "fac_alpha",
                x = 10 + i,
                y = 10,
                z = 0,
                travel = { route = sharedRoute, speedProfile = "walk", revision = 1 },
                runtime = {},
            }
            bodies[i] = makeBody(10 + i, 10)
            GroupNav.SyncMember(squad[i], bodies[i], target, nowMs)
        end
        local portalCalls = 0
        local origResolve = PNC.LoadedPortalProjector.Resolve
        PNC.LoadedPortalProjector.Resolve = function(rec, body, tgt, n)
            portalCalls = portalCalls + 1
            return origResolve(rec, body, tgt, n)
        end
        for i = 1, 6 do
            local p, _ = GroupNav.ResolveSubgroupPortal(squad[i], bodies[i], target, nowMs)
            T.truthy(p ~= nil and p.steeringKind == "loaded_portal", "member " .. i .. " got shared portal")
        end
        T.equal(portalCalls, 1, "6-member subgroup ran only 1 Tier 2 portal resolve (83% reduction)")
        PNC.LoadedPortalProjector.Resolve = origResolve

        -- 3. Native request stagger (slotIndex * 100ms) in collective transit, 0 stagger in combat.
        T.equal(GroupNav.GetNativeSubmitDelayMs(squad[1]), 0, "leader slot 0 has 0ms stagger")
        T.equal(GroupNav.GetNativeSubmitDelayMs(squad[3]), 200, "slot 2 has 200ms stagger")
        T.falsy(GroupNav.CanSubmitNativePath(squad[3], nowMs), "slot 2 defers at t=0")
        T.truthy(GroupNav.CanSubmitNativePath(squad[3], nowMs + 200), "slot 2 submits at t+200ms")

        -- 4. Interior-safe formation collapse: building boundary collapses slot onto anchor.
        local bld = {}
        local rm = {}
        local indoorAnchorSq = makeSquare(20, 20, 0, { indoor = true, building = bld, room = rm })
        makeSquare(18, 21, 0, { indoor = false }) -- outside wall relative to indoor anchor
        local sx, sy, _, collapsed = GroupNav.ResolveInteriorSafeSlot(20.5, 20.5, 0, 1, 0, 2, indoorAnchorSq)
        T.truthy(collapsed, "formation slot across interior boundary collapses onto anchor")
        T.near(sx, 20.5, 0.01, "collapsed slot X matches anchor")
        T.near(sy, 20.5, 0.01, "collapsed slot Y matches anchor")

        -- 5. Doorway bottleneck queuing: trailing members hold 1.5-3.0 tiles behind passage, no stacking.
        local passage = { fromX = 25, fromY = 25, fromZ = 0, toX = 26, toY = 25, toZ = 0 }
        local g1, h1 = GroupNav.AcquirePassageSlot(squad[1], bodies[1], passage, nowMs)
        local g2, h2 = GroupNav.AcquirePassageSlot(squad[2], bodies[2], passage, nowMs)
        local g3, h3 = GroupNav.AcquirePassageSlot(squad[3], bodies[3], passage, nowMs)
        T.truthy(g1 and h1 == nil, "squad[1] acquires bottleneck token")
        T.falsy(g2, "squad[2] queued cleanly")
        T.falsy(g3, "squad[3] queued cleanly")
        T.truthy(h2.x < 25.0 and h3.x < h2.x, "queued members hold staggered slots behind doorway")
        GroupNav.ReleasePassageSlot(squad[1], passage)
        local g2After = GroupNav.AcquirePassageSlot(squad[2], bodies[2], passage, nowMs + 50)
        T.truthy(g2After, "squad[2] advances when squad[1] releases doorway token")

        -- 6. Strict Priority 0-4 preemption, O(1) leader failover, combat unthrottled, & clean rejoin.
        local group = Coordinator.Get(squad[1].runtime.groupNavKey)
        local snapBefore = Coordinator.GetPlanSnapshot(group, "main")
        T.equal(snapBefore.leaderId, "sq_1", "sq_1 starts as leader")

        -- Combat policy triggers Priority 1 detachment + O(1) leader failover + 0 stagger.
        Router.Resolve(squad[1], "combat_engage", { navigationPolicy = "combat" }, bodies[1])
        T.falsy(GroupNav.IsCollectiveAllowed(squad[1], "combat"), "combat bypasses collective steering")
        T.truthy(GroupNav.CanSubmitNativePath(squad[1], nowMs), "combat has zero stagger")
        local snapAfterCombat = Coordinator.GetPlanSnapshot(group, "main")
        T.equal(snapAfterCombat.leaderId, "sq_2", "O(1) failover promoted sq_2 when sq_1 entered combat")

        -- Priority 2 (medical) and Priority 0 (choreography/safety) also suspend collective control.
        GroupNav.NotifyPreemption(squad[2], GroupNav.PRIORITY_TASK, "medical_care", nowMs + 100)
        T.falsy(GroupNav.IsCollectiveAllowed(squad[2]), "Priority 2 medical detaches")
        T.equal(Coordinator.GetPlanSnapshot(group, "main").leaderId, "sq_3", "failover promotes sq_3")

        GroupNav.NotifyPreemption(squad[3], GroupNav.PRIORITY_SAFETY, "grounded_recovery", nowMs + 120)
        T.falsy(GroupNav.IsCollectiveAllowed(squad[3]), "Priority 0 safety suspends")

        -- Rejoin from > 24 tiles merges onto cached corridor via PlanOrMergeRoute.
        bodies[1].x = 45
        squad[1].x = 45
        GroupNav.NotifyPreemption(squad[1], GroupNav.PRIORITY_TRANSIT, "combat_clear", nowMs + 200)
        T.truthy(GroupNav.IsCollectiveAllowed(squad[1]), "Priority 4 restores collective eligibility")
        GroupNav.SyncMember(squad[1], bodies[1], target, nowMs + 500)
        T.truthy(GroupNav.GetStats().rejoinsMerged >= 1, "far rejoin merged onto cached corridor")

        -- 7. Adaptive straggler split after 2 local stalls.
        local split, count = GroupNav.ReportLocalStall(squad[4], nowMs + 600)
        T.falsy(split)
        T.equal(count, 1)
        split, count = GroupNav.ReportLocalStall(squad[4], nowMs + 700)
        T.truthy(split, "2 consecutive local stalls split straggler cleanly")
    end)
end)

return T.finish("factions_communities.factions_communities_charlie")
