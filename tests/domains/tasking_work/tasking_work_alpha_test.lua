-- Consolidated ProjectHoomans domain test suite: tasking_work/tasking_work_alpha (18 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("tasking_work.tasking_work_alpha", function()
    T.test("ai_building_autonomy_and_loot_move", function()
        -- uses shared kernel T
        T.load("tests/support/npc_foundation_fixture.lua")
        local Core = require "PsychopatzCore/Actors/PsychopatzActors"

        -- 1. Verify FindRecordByZombie safely rejects non-zombie values (no nil call).
        T.load("ProjectHoomans", "shared", "PNC/Core/Registry/PNC_Registry/PNC_Registry_Records.lua")
        PNC.Registry.EnsureLoaded = PNC.Registry.EnsureLoaded or function() end
        PNC.Registry.Data = PNC.Registry.Data or {}
        PNC.Registry.RuntimeViews = PNC.Registry.RuntimeViews or {}
        PNC.Registry.LiveByID = PNC.Registry.LiveByID or {}
        PNC.Registry.SavedSnapshots = PNC.Registry.SavedSnapshots or {}
        PNC.Registry.MarkDirty = PNC.Registry.MarkDirty or function() return true end
        T.equal(PNC.Registry.FindRecordByZombie(nil), nil)
        T.equal(PNC.Registry.FindRecordByZombie(10612), nil)
        T.equal(PNC.Registry.FindRecordByZombie({}), nil)

        -- 2. Verify BehaviorLoot passes live zombie as 2nd argument to MoveRecord.
        T.load("ProjectHoomans", "server", "PNC/Scavenge/PNC_Behavior_Loot.lua")
        local BehaviorLoot = PNC.BehaviorLoot
        local fakeZombie = {
            tag = "live_zombie",
            getModData = function() return { PNC_UUID = "npc_loot_1" } end,
        }
        local lootRecord = {
            id = "npc_loot_1",
            x = 100,
            y = 100,
            z = 0,
            runtime = {
                lootTarget = {
                    x = 105,
                    y = 108,
                    z = 0,
                    startedAt = 1000,
                },
            },
        }
        local origGetLiveZombie = PNC.Registry.GetLiveZombie
        local origMoveRecord = PNC.BehaviorCommon and PNC.BehaviorCommon.MoveRecord
        PNC.Registry.GetLiveZombie = function(id)
            return id == "npc_loot_1" and fakeZombie or nil
        end
        PNC.BehaviorCommon = PNC.BehaviorCommon or {}
        local capturedMove = nil
        PNC.BehaviorCommon.MoveRecord = function(rec, zom, tx, ty, tz, mode, stopDist, reason)
            capturedMove = {
                record = rec,
                zombie = zom,
                tx = tx,
                ty = ty,
                tz = tz,
                mode = mode,
                stopDist = stopDist,
                reason = reason,
            }
        end
        local okLoot, lootStatus = BehaviorLoot.Tick(lootRecord, 1500, {})
        T.truthy(okLoot)
        T.equal(lootStatus, "moving")
        T.truthy(capturedMove, "MoveRecord was invoked")
        T.equal(capturedMove.zombie, fakeZombie, "live zombie passed as 2nd arg")
        T.equal(capturedMove.tx, 105.5)
        T.equal(capturedMove.ty, 108.5)
        T.equal(capturedMove.reason, "opportunistic_loot")

        -- Verify solid container targets resolve to a walkable, wall-clear adjacent tile
        local mockRoom = { name = "kitchen" }
        local fridgeSq = {
            isSolid = function() return true end,
            isSolidTrans = function() return false end,
            isFree = function() return false end,
            isOutside = function() return false end,
            getRoom = function() return mockRoom end,
            isBlockedTo = function(_, other) return other and other._wallBlocked == true end,
        }
        local outsideWallSq = {
            _wallBlocked = true,
            isSolid = function() return false end,
            isSolidTrans = function() return false end,
            isFree = function() return true end,
            isOutside = function() return true end,
            getRoom = function() return nil end,
            isBlockedTo = function() return true end,
        }
        local kitchenFloorSq = {
            isSolid = function() return false end,
            isSolidTrans = function() return false end,
            isFree = function() return true end,
            isOutside = function() return false end,
            getRoom = function() return mockRoom end,
            isBlockedTo = function() return false end,
        }
        local mockCell = {
            getGridSquare = function(_, x, y, z)
                if x == 10692 and y == 9383 and z == 0 then return fridgeSq end
                if x == 10692 and y == 9382 and z == 0 then return outsideWallSq end
                if x == 10693 and y == 9383 and z == 0 then return kitchenFloorSq end
                return nil
            end,
        }
        local ax, ay, az = PNC.WorldLoot.ResolveApproachPosition({
            kind = "container", x = 10692, y = 9383, z = 0, square = fridgeSq,
        }, 10692.5, 9381.0, { cell = mockCell })
        T.equal(ax, 10693.5, "container approach resolves to walkable kitchen tile, not solid fridge or outside wall")
        T.equal(ay, 9383.5)
        T.equal(az, 0)
        PNC.Registry.GetLiveZombie = origGetLiveZombie
        PNC.BehaviorCommon.MoveRecord = origMoveRecord

        -- 3. Verify CommunitySiteResolver MetaGrid discovery works while unloaded/abstract.
        T.load("ProjectHoomans", "shared", "PNC/Core/Relationships/PNC_EntityRef.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Communities/PNC_CommunityConstants.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Communities/PNC_CommunityProfiles.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Communities/PNC_CommunityMath.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Communities/PNC_CommunityTypes.lua")
        PNC.Communities = PNC.Communities or {
            BuildSiteID = function(site)
                return (PNC.CommunityConstants.SITE_ID_PREFIX or "site_")
                    .. tostring(math.floor(site.home.x)) .. "_"
                    .. tostring(math.floor(site.home.y))
            end,
            GetSite = function() return nil end,
            FindSiteOverlap = function() return nil end,
        }
        T.load("ProjectHoomans", "server", "PNC/Communities/CommunitySiteResolver/PNC_CommunitySiteResolver_Core.lua")
        T.load("ProjectHoomans", "server", "PNC/Communities/CommunitySiteResolver/PNC_CommunitySiteResolver_Description.lua")
        T.load("ProjectHoomans", "server", "PNC/Communities/CommunitySiteResolver/PNC_CommunitySiteResolver_Candidates.lua")
        T.load("ProjectHoomans", "server", "PNC/Communities/CommunitySiteResolver/PNC_CommunitySiteResolver_Finders.lua")

        local function makeDef(x, y, x2, y2)
            return {
                getX = function() return x end,
                getY = function() return y end,
                getX2 = function() return x2 end,
                getY2 = function() return y2 end,
            }
        end

        local nearDef = makeDef(10585, 10300, 10595, 10310)
        local farDef = makeDef(10620, 10340, 10630, 10350)

        _G.ArrayList = {
            new = function()
                local items = {}
                return {
                    add = function(_, v) items[#items + 1] = v end,
                    size = function() return #items end,
                    get = function(_, idx) return items[idx + 1] end,
                }
            end,
        }
        _G.getCell = function()
            return {
                getGridSquare = function() return nil end,
            }
        end
        _G.getWorld = function()
            return {
                getMetaGrid = function()
                    return {
                        getBuildingAt = function(_, gx, gy)
                            if gx >= 10585 and gx <= 10595 and gy >= 10300 and gy <= 10310 then
                                return nearDef
                            end
                            return nil
                        end,
                        getBuildingsIntersecting = function(_, _, _, _, _, out)
                            out:add(farDef)
                            out:add(nearDef)
                        end,
                    }
                end,
            }
        end

        local metaAt, metaAtReason = PNC.CommunitySiteResolver.DescribeAt(10590, 10305, 0)
        T.truthy(metaAt, metaAtReason)
        T.equal(metaAt.kind, "building", "DescribeAt falls back to MetaGrid when unloaded")

        local nearestSite, nearestReason = PNC.CommunitySiteResolver.FindAvailableNear(10580, 10305, 0, {
            searchRadius = 64,
        })
        T.truthy(nearestSite, nearestReason)
        T.equal(nearestReason, "nearby_meta_building_found")
        T.near(nearestSite.home.x, 10590, 0.5, "picks closest MetaGrid building")
        T.near(nearestSite.home.y, 10305, 0.5)

        -- 4. Verify CoreProvider assigns cached shelter order to promoted AI community actors.
        T.load("ProjectHoomans", "shared", "PNC/Core/Persistence/PNC_Persistence_CoreProvider.lua")
        local Adapter = PNC.Persistence.CoreProvider
        Adapter._aiBuildingOrderCache = {}
        local findCalls = 0
        local origFindNear = PNC.CommunitySiteResolver.FindAvailableNear
        PNC.CommunitySiteResolver.FindAvailableNear = function(...)
            findCalls = findCalls + 1
            return origFindNear(...)
        end

        local coreReg = Core.NewRegistry()
        local a1 = coreReg:Create({
            actorId = "npc_ai_res_1",
            identitySeed = "ai-res-1",
            world = { location = { position = { x = 10580, y = 10305, z = 0 } } },
            extensions = {
                ["PsychopatzCore.SurvivorWorld"] = {
                    communityID = "community_test_ai",
                    factionID = "faction_test_ai",
                    role = "resident",
                },
            },
        })
        local a2 = coreReg:Create({
            actorId = "npc_ai_res_2",
            identitySeed = "ai-res-2",
            world = { location = { position = { x = 10580, y = 10305, z = 0 } } },
            extensions = {
                ["PsychopatzCore.SurvivorWorld"] = {
                    communityID = "community_test_ai",
                    factionID = "faction_test_ai",
                    role = "resident",
                },
            },
        })
        local coreEnv = {
            Actors = {
                DefaultRegistry = coreReg,
                Provider = Core.Provider,
            },
        }

        local r1 = Adapter.PromoteCoreActor(a1, coreEnv, { reason = "presence_interest" })
        local r2 = Adapter.PromoteCoreActor(a2, coreEnv, { reason = "presence_interest" })
        T.truthy(r1 and r1.orderSpec, "first promoted AI actor gets default orderSpec")
        T.equal(r1.orderSpec.kind, PNC.Const.ORDER_ROAM)
        T.equal(r1.orderSpec.roamMode, PNC.Const.ROAM_MODE_SHELTER)
        T.equal(r1.orderSpec.ambientObjective, "shelter")
        T.near(r1.orderSpec.x, 10590, 0.5)
        T.truthy(r2 and r2.orderSpec, "second promoted AI actor gets default orderSpec")
        T.equal(r2.orderSpec.roamMode, PNC.Const.ROAM_MODE_SHELTER)
        T.equal(findCalls, 1, "community building lookup is cached across residents")
        PNC.CommunitySiteResolver.FindAvailableNear = origFindNear

        -- 5. Verify RoamingSeat allows sheltered and ambientVisit camp AI NPCs to sit.
        PNC.AutonomyExecutors = PNC.AutonomyExecutors or {}
        PNC.AutonomyExecutors.RoamingSeat = PNC.AutonomyExecutors.RoamingSeat or {
            MIN_IDLE_MS = 1200,
            Internal = {},
        }
        PNC.AmbientVisitService = {
            CanUseAmbient = function() return true end,
        }
        T.load("ProjectHoomans", "server", "PNC/Tasking/Autonomy/Executors/PNC_AutonomyExecutor_RoamingSeat_Policy.lua")
        local seatPolicy = PNC.AutonomyExecutors.RoamingSeat
        local campVisitRec = {
            id = "npc_ai_res_1",
            alive = true,
            orderSpec = { kind = PNC.Const.ORDER_CAMP or "camp", ambientVisit = true },
            runtime = {},
        }
        T.truthy(
            seatPolicy.CanAttempt(campVisitRec, fakeZombie, nil, 5000),
            "ambientVisit camp AI NPC can sit on indoor objects"
        )
        local shelteredRec = {
            id = "npc_ai_res_2",
            alive = true,
            orderSpec = { kind = PNC.Const.ORDER_ROAM or "roam", roamMode = "shelter" },
            runtime = {},
        }
        T.truthy(
            seatPolicy.CanAttempt(shelteredRec, fakeZombie, { phase = "sheltered", idleSince = 0 }, 5000),
            "sheltered AI NPC can sit on indoor objects"
        )
    end)

    T.test("ambient_visit_lease", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "server" },
            { "ProjectHoomans", "shared" },
            { "PsychopatzCore", "common" },
        })

        local worldAge = 10
        local records = {}

        local function copy(value)
            local output
            if type(value) ~= "table" then return value end
            output = {}
            for key, child in pairs(value) do output[key] = copy(child) end
            return output
        end

        local function body()
            return {
                isDead = function() return false end,
            }
        end

        function getGameTime()
            return {
                getWorldAgeHours = function() return worldAge end,
            }
        end

        PNC = {
            Const = {
                ORDER_ROAM = "roam",
                ORDER_CAMP = "camp",
                ORDER_GUARD = "guard",
                PRESENCE_LIVE = "live",
            },
            Core = {
                IsAuthority = function() return true end,
                Now = function() return 1000 end,
            },
            Registry = {
                Get = function(id) return records[tostring(id)] end,
                GetLiveZombie = function(id)
                    local record = records[tostring(id)]
                    return record and record.body or nil
                end,
                MarkDirty = function() end,
            },
            Factions = {
                GetPlayerFaction = function()
                    return { id = "faction:player" }
                end,
            },
            Communities = {
                GetForFaction = function()
                    return { { id = "colony:player", status = "active" } }
                end,
            },
            BaseService = {
                GetForColony = function()
                    return { id = "base:player", baseZoneId = "zone:player" }
                end,
            },
            RelationshipStates = {
                ResolveState = function(relationship)
                    return relationship and relationship.state or "unknown"
                end,
            },
            OrderSystem = {
                SetOrder = function(record, order)
                    record.orderSpec = copy(order)
                end,
            },
        }

        local Service = T.load("ProjectHoomans", "server",
            "PNC/World/PNC_AmbientVisitService.lua")
        local Zones = require "PsychopatzCore/World/PC_ZoneRegistry"
        Zones.register({
            id = "zone:player",
            ownerType = "projecthoomans.base",
            ownerId = "base:player",
            type = "base",
            geometry = {
                levels = {
                    [0] = {
                        rows = {
                            [20] = { 10, 20 },
                            [21] = { 10, 20 },
                            [22] = { 10, 20 },
                            [23] = { 10, 20 },
                            [24] = { 10, 20 },
                        },
                    },
                },
            },
        })

        local function newRecord(id)
            local record = {
                id = id,
                alive = true,
                presenceState = "live",
                body = body(),
                hostility = { attackPlayers = false, attackNPCs = false },
                runtime = {},
                orderSpec = { kind = "roam", roamMode = "area", x = 10, y = 20, z = 0 },
            }
            records[id] = record
            return record
        end

        local site = {
            scope = "room",
            siteID = "room:living:1",
            roomID = "room:living:1",
            buildingID = "building:1",
            roomName = "living room",
            x = 12,
            y = 22,
            z = 0,
            roomBounds = { minX = 10, minY = 20, maxX = 14, maxY = 24, z = 0 },
        }

        local visitor = newRecord("visitor_one")
        local started, reason, summary = Service.Begin(visitor, site, {
            authorized = true,
            accessClass = "player_visitor",
            purpose = "invited_visit",
            at = 10,
            durationHours = 2,
        })

        T.truthy(started, reason)
        T.equal(summary.kind, "ambient_visit",
            "ambient visit did not return its lease kind")
        T.equal(visitor.orderSpec.kind, "camp",
            "ambient visit did not install the camp movement boundary")
        T.truthy(visitor.orderSpec.ambientVisit,
            "ambient visit marker was not preserved on the order")
        T.truthy(visitor.orderSpec.ambientNoNeeds,
            "ambient visit did not mark itself as no-needs")
        T.truthy(Service.IsActive(visitor, 11),
            "ambient visit was not active before expiry")
        T.truthy(Service.IsOrderProtected(visitor, 11),
            "ambient visit order was not protected")
        T.truthy(Service.CanUseAmbient(visitor, 11),
            "ambient visitor was not granted item-free ambient capability")
        T.falsy(visitor.needs,
            "ambient visit created a needs container")

        local released = Service.Release(visitor, "test_release", 11)
        T.truthy(released, "ambient visit did not release")
        T.equal(visitor.orderSpec.kind, "roam",
            "ambient visit did not restore the previous roam order")
        T.falsy(Service.IsActive(visitor, 11),
            "released ambient visit remained active")

        local expiring = newRecord("visitor_expiring")
        T.truthy(Service.Begin(expiring, site, {
            authorized = true,
            at = 20,
            durationHours = 0.1,
        }))
        worldAge = 20.2
        T.equal(Service.Pump(worldAge, 4), 1,
            "expired ambient visit was not reclaimed by the bounded pump")
        T.equal(expiring.orderSpec.kind, "roam",
            "expired ambient visit did not restore its previous order")

        local resolveCalls = 0
        PNC.ConvoEngine = {
            CampSiteResolver = {
                Resolve = function()
                    resolveCalls = resolveCalls + 1
                    return {
                        kind = "camp_site",
                        scope = "room",
                        siteID = "room:mobile:1",
                        roomID = "mobile_room_1",
                        buildingID = "mobile_building_1",
                        roomName = "living room",
                        roomBounds = {
                            minX = 90, minY = 90, maxX = 94, maxY = 94, z = 0,
                        },
                        x = 92, y = 92, z = 0,
                        label = "living room",
                    }, "resolved"
                end,
            },
        }

        local mobileOrder = {
            kind = "roam",
            roamMode = "shelter",
            ambientMobile = true,
            ambientObjective = "shelter",
            ambientSourceID = "mobile:faction:1",
            shelterSiteID = "building:mobile:1",
            shelterBounds = { minX = 88, minY = 88, maxX = 100, maxY = 100 },
            x = 92, y = 92, z = 0,
        }
        local mobileOne = newRecord("mobile_one")
        mobileOne.orderSpec = copy(mobileOrder)
        local mobileTwo = newRecord("mobile_two")
        mobileTwo.orderSpec = copy(mobileOrder)
        T.truthy(Service.TryStartMobileShelter(
            mobileOne, mobileOne.body, mobileOne.orderSpec, 40
        ), "mobile shelter did not start after arrival")
        T.truthy(Service.TryStartMobileShelter(
            mobileTwo, mobileTwo.body, mobileTwo.orderSpec, 40
        ), "second mobile shelter lease did not start")
        T.equal(resolveCalls, 1,
            "mobile shelter resolved the same loaded target more than once")
        T.equal(mobileOne.orderSpec.kind, "camp",
            "mobile shelter did not install the ambient camp order")
        T.equal(mobileOne.orderSpec.ambientAccessClass, "ai_faction_ambient",
            "mobile shelter used the player visitor access class")
        T.truthy(Service.CanUseAmbient(mobileOne, 40),
            "mobile shelter did not remain item-free ambient")
        T.truthy(Service.ReleaseMobileShelter(mobileOne,
            "mobile_shelter_day_started", 41),
            "mobile shelter did not release at the day boundary")
        T.equal(mobileOne.orderSpec.kind, "roam",
            "mobile shelter release did not restore shelter roaming")

        local invited = newRecord("visitor_invited")
        local invitedOK, invitedReason = Service.BeginAtTarget(
            invited,
            { kind = "camp_site", scope = "room" },
            { record = invited },
            {
                authorized = true,
                accessClass = "player_visitor",
                purpose = "invited_visit",
                at = 42,
            }
        )
        T.truthy(invitedOK, invitedReason)
        T.equal(invited.orderSpec.kind, "camp",
            "resolved invitation did not install a camp movement order")
        T.equal(invited.orderSpec.ambientPurpose, "invited_visit",
            "resolved invitation lost its temporary purpose")

        local hostile = newRecord("visitor_hostile")
        hostile.hostility.attackPlayers = true
        local hostileOK, hostileReason = Service.Begin(hostile, site, {
            authorized = true,
            at = 30,
        })
        T.falsy(hostileOK, "hostile NPC was admitted as an ambient visitor")
        T.equal(hostileReason, "visitor_hostile",
            "hostile visitor rejection used the wrong reason")

        local busy = newRecord("visitor_busy")
        busy.runtime.taskLeaseId = "task:busy"
        local busyOK, busyReason = Service.Begin(busy, site, {
            authorized = true,
            at = 30,
        })
        T.falsy(busyOK, "busy NPC was admitted as an ambient visitor")
        T.equal(busyReason, "visitor_busy",
            "busy visitor rejection used the wrong reason")

        PNC.ConvoEngine.CampSiteResolver.Resolve = function()
            return {
                kind = "camp_site",
                scope = "room",
                siteID = "room:player:1",
                roomID = "player_room_1",
                buildingID = "player_building_1",
                roomName = "living room",
                roomBounds = {
                    minX = 10, minY = 20, maxX = 14, maxY = 24, z = 0,
                },
                x = 12, y = 22, z = 0,
                label = "living room",
            }, "resolved"
        end

        local invitedPreviewRecord = newRecord("visitor_preview")
        local invitationPreview = Service.GetInvitationPreview(
            invitedPreviewRecord,
            { id = "player_one" },
            { state = "friend" }
        )
        T.truthy(invitationPreview.eligible,
            "friendly live visitor did not receive an invitation preview")
        T.equal(invitationPreview.baseID, "base:player",
            "invitation preview did not identify the player's base")

        local invitedFriend = newRecord("visitor_friend")
        local invitedFriendOK, invitedFriendReason, invitedFriendSummary =
            Service.Invite(
                invitedFriend,
                { id = "player_one" },
                { state = "friend" },
                { authorized = true, requestID = "invite:1", at = 50 }
            )
        T.truthy(invitedFriendOK, invitedFriendReason)
        T.equal(invitedFriendSummary.siteLabel, "living room",
            "invitation did not retain the resolved room label")
        T.equal(invitedFriend.orderSpec.ambientPurpose, "invited_visit",
            "friendly invitation did not create a temporary visit lease")

        PNC.ConvoEngine.CampSiteResolver.Resolve = function(target)
            if target and target.scope == "room" then
                return {
                    kind = "camp_site",
                    scope = "room",
                    siteID = "room:outside:1",
                    roomID = "outside_room_1",
                    roomBounds = {
                        minX = 90, minY = 90, maxX = 94, maxY = 94, z = 0,
                    },
                    x = 92, y = 92, z = 0,
                    label = "outside room",
                }, "resolved"
            end
            return {
                kind = "camp_site",
                scope = "campfire",
                siteID = "campfire:player:1",
                campfireID = "campfire:player:1",
                x = 16, y = 22, z = 0,
                label = "campfire",
            }, "resolved"
        end

        local campfireFriend = newRecord("visitor_campfire_friend")
        local campfireOK, campfireReason, campfireSummary = Service.Invite(
            campfireFriend,
            { id = "player_one" },
            { state = "friend" },
            { authorized = true, requestID = "invite:campfire", at = 51 }
        )
        T.truthy(campfireOK, campfireReason)
        T.equal(campfireSummary.site.scope, "campfire",
            "invitation did not fall back to a campfire inside the base")

        -- Neutral visitors waiting outside a player base ARE eligible for invitation;
        -- hostile/enemy NPCs are still rejected.
        local hostile = newRecord("visitor_enemy")
        local enemyOK, enemyReason = Service.Invite(
            hostile,
            { id = "player_one" },
            { state = "enemy" },
            { authorized = true, requestID = "invite:enemy", at = 50 }
        )
        T.falsy(enemyOK, "enemy NPC was offered a temporary invitation")
        T.equal(enemyReason, "visitor_relationship_hostile",
            "enemy invitation rejection used the wrong reason")

        -- Uninvited neutral visitors are blocked from entering a player-owned Base Zone
        -- and staged at the perimeter; inviting them grants base entry permission.
        Zones.register({
            id = "zone:ai",
            ownerType = "projecthoomans.base",
            ownerId = "base:ai",
            type = "base",
            geometry = { levels = { [0] = { rows = { [305] = { 300, 310 } } } } },
        })
        PNC.SettlementRepository = {
            State = {
                bases = {
                    ["base:player"] = { id = "base:player", factionId = "faction_player", baseZoneId = "zone:player" },
                    ["base:ai"] = { id = "base:ai", factionId = "faction_ai", baseZoneId = "zone:ai" },
                },
            },
        }
        local origFactionsGet = PNC.Factions.Get
        PNC.Factions.Get = function(fid)
            if fid == "faction_player" then
                return { id = "faction_player", ownerPlayerKey = "player:one" }
            end
            if fid == "faction_ai" then
                return { id = "faction_ai", archetypeID = "traders" }
            end
            return origFactionsGet and origFactionsGet(fid) or nil
        end
        local pZone = Zones.get("zone:player")
        local pb = pZone and pZone.cachedBounds or { minX = 100, maxX = 110, minY = 200, maxY = 210, minZ = 0 }
        local insideX = math.floor((pb.minX + pb.maxX) / 2)
        local insideY = math.floor((pb.minY + pb.maxY) / 2)

        local neutral = newRecord("visitor_neutral")
        local blockedBase = Service.FindBlockingPlayerBase(neutral, insideX, insideY, 0)
        T.truthy(blockedBase ~= nil and blockedBase.id == "base:player",
            "uninvited neutral visitor is blocked from entering player-owned base zone")
        T.falsy(Service.FindBlockingPlayerBase(neutral, 305, 305, 0),
            "AI-owned settlement zone is never blocked for neutral visitors")
        local perim = Service.ResolvePerimeterPoint(blockedBase, insideX, pb.maxY + 10, 4)
        T.truthy(perim ~= nil and Service.FindBlockingPlayerBase(neutral, perim.x, perim.y, perim.z) == nil,
            "resolved perimeter staging point lies outside player base zone")

        local neutralOK, neutralReason = Service.Invite(
            neutral,
            { id = "player_one" },
            { state = "neutral" },
            { authorized = true, requestID = "invite:neutral", at = 50 }
        )
        T.truthy(neutralOK, neutralReason or "neutral visitor invitation should succeed")
        T.truthy(Service.HasBaseEntryPermission(neutral, blockedBase),
            "invited neutral visitor gains base entry permission")
        T.falsy(Service.FindBlockingPlayerBase(neutral, insideX, insideY, 0),
            "invited neutral visitor is no longer blocked from player base zone")
    end)

    T.test("body_release_retry", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local SHARED = T.path("ProjectHoomans", "shared", "")
        local BODY_ROOT = SHARED .. "PNC/Core/Presence/PNC_BodyLifecycle/"

        local nowMs = 2000
        local records = {}
        local auditBodies = {}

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
                BODY_TAG_VERSION = 1,
                BODY_AUDIT_INTERVAL_MS = 250,
                CORPSE_AUDIT_INTERVAL_MS = 1000,
                CORPSE_AUDIT_BATCH_SIZE = 4,
                HUSK_LEDGER_MATCH_RADIUS = 2.0,
            },
            Presence = {
                Internal = {
                    ResolveNetwork = function() return nil end,
                },
            },
            PathService = {
                Commands = {
                    Reset = function() end,
                },
                Reset = function() end,
            },
            Registry = {
                LiveByID = {},
                MarkDirty = function() end,
                GetLiveZombie = function(id)
                    return PNC.Registry.LiveByID[tostring(id)]
                end,
                Get = function(id) return records[tostring(id)] end,
                EnsureLoaded = function() end,
                ForEach = function(callback)
                    local _, record
                    for _, record in pairs(records) do
                        callback(record)
                    end
                end,
            },
        }

        getGameTime = function()
            return {
                getWorldAgeHours = function() return 100 end,
            }
        end

        getCell = function()
            return {
                getGridSquare = function() return nil end,
                getZombieList = function()
                    return {
                        size = function() return #auditBodies end,
                        get = function(_, index) return auditBodies[index + 1] end,
                    }
                end,
            }
        end

        local function makeBody(id, blockRemoval)
            local body
            body = {
                current = { x = 12, y = 34, z = 0 },
                blockRemoval = blockRemoval == true,
                modData = {
                    PNC_NPC = true,
                    PNC_UUID = id,
                    PNC_BodyKind = "live",
                    PNC_BodyLease = "body_1",
                    PNC_TagVersion = 1,
                },
                getModData = function() return body.modData end,
                getPersistentOutfitID = function() return 42 end,
                getX = function() return 12 end,
                getY = function() return 34 end,
                getZ = function() return 0 end,
                getCurrentSquare = function() return body.current end,
                removeFromWorld = function(self)
                    self.removedFromWorld = true
                end,
                removeFromSquare = function(self)
                    self.removedFromSquare = true
                    if not self.blockRemoval then
                        self.current = nil
                    end
                end,
            }
            return body
        end

        local function makeRecord(id)
            local record = {
                id = id,
                alive = true,
                presenceState = "live",
                x = 12,
                y = 34,
                z = 0,
                runtime = { bodyLease = "body_1" },
            }
            records[id] = record
            return record
        end

        T.load(BODY_ROOT .. "PNC_BodyLifecycle_State.lua")
        T.load(BODY_ROOT .. "PNC_BodyLifecycle_World.lua")
        T.load(BODY_ROOT .. "PNC_BodyLifecycle_HuskLedger.lua")
        T.load(BODY_ROOT .. "PNC_BodyLifecycle_LiveBodies.lua")
        T.load(BODY_ROOT .. "PNC_BodyLifecycle_Audit.lua")
        T.load(SHARED .. "PNC/Core/Presence/PNC_Presence/PNC_Presence_Abstract.lua")

        local Lifecycle = PNC.BodyLifecycle
        local Presence = PNC.Presence
        local Internal = Lifecycle.Internal
        Internal.pumpPendingCorpses = function() end
        Internal.auditCorpseBatch = function() end

        -- A failed engine removal must not become an abstract, ownerless marked body.
        local record = makeRecord("npc_release_retry")
        local body = makeBody(record.id, true)
        PNC.Registry.LiveByID[record.id] = body

        T.falsy(
            Lifecycle.RemoveLiveBody(record, body, "range_exit"),
            "unverified attached removal was reported as successful"
        )
        T.equal(record.presenceState, "live",
            "failed removal abstracted the record prematurely")
        T.equal(record.runtime.bodyLease, "body_1",
            "failed removal discarded the body lease")
        T.equal(PNC.Registry.LiveByID[record.id], body,
            "failed removal discarded the live registry handle")
        T.truthy(record.runtime.bodyReleasePending,
            "failed removal did not arm a retry")
        T.truthy(body.getCurrentSquare(),
            "failed removal unexpectedly detached the body")

        -- The same release becomes idempotent once the engine accepts removal.
        body.blockRemoval = false
        T.truthy(
            Lifecycle.RemoveLiveBody(record, body, "release_retry"),
            "verified retry did not release the body"
        )
        T.equal(record.presenceState, "abstract",
            "verified retry did not abstract the record")
        T.equal(record.runtime.bodyLease, nil,
            "verified retry kept the body lease")
        T.equal(PNC.Registry.LiveByID[record.id], nil,
            "verified retry kept the live registry handle")
        T.equal(body.getCurrentSquare(), nil,
            "verified retry left the body in a square")
        T.equal(record.runtime.bodyReleasePending, nil,
            "verified retry left the retry marker armed")
        T.equal(Lifecycle.HuskLedgerCount(), 0,
            "verified attached release incorrectly armed the husk ledger")

        -- The periodic loaded-body audit must use the same retry lane. It must not
        -- clear the registry/lease merely because a direct engine removal failed.
        local auditRecord = makeRecord("npc_audit_release_retry")
        local auditBody = makeBody(auditRecord.id, true)
        PNC.Registry.LiveByID[auditRecord.id] = auditBody
        auditBodies = { auditBody }
        T.falsy(
            Lifecycle.RemoveLiveBody(auditRecord, auditBody, "range_exit"),
            "audit setup did not produce a pending release"
        )
        local firstAudit = Lifecycle.AuditLoadedBodies(nowMs, true)
        T.equal(firstAudit.deferred, 1,
            "audit did not report the unverified release as deferred")
        T.equal(auditRecord.presenceState, "live",
            "audit abstracted a body it failed to remove")
        T.equal(PNC.Registry.LiveByID[auditRecord.id], auditBody,
            "audit discarded the retry handle")

        auditBody.blockRemoval = false
        local secondAudit = Lifecycle.AuditLoadedBodies(nowMs + 500, true)
        T.truthy(secondAudit.removed >= 1,
            "audit retry did not remove the body after the engine recovered")
        T.equal(auditRecord.presenceState, "abstract",
            "audit retry did not finalize abstraction")
        T.equal(PNC.Registry.LiveByID[auditRecord.id], nil,
            "audit retry left the body registered")

        -- Presence.Abstract must also preserve LIVE state while direct cleanup is
        -- unverified; callers must not broadcast a completed abstraction early.
        local abstractRecord = makeRecord("npc_abstract_retry")
        local abstractBody = makeBody(abstractRecord.id, true)
        PNC.Registry.LiveByID[abstractRecord.id] = abstractBody
        T.falsy(Presence.Abstract(abstractRecord, "range_exit"),
            "abstract reported success before body cleanup was verified")
        T.equal(abstractRecord.presenceState, "live",
            "abstract transition discarded a failed body release")
        T.equal(PNC.Registry.LiveByID[abstractRecord.id], abstractBody,
            "abstract transition discarded the retry handle")

        abstractBody.blockRemoval = false
        T.truthy(Presence.Abstract(abstractRecord, "range_exit"),
            "abstract retry did not complete after body removal succeeded")
        T.equal(abstractRecord.presenceState, "abstract",
            "abstract retry left the record live")
        T.equal(PNC.Registry.LiveByID[abstractRecord.id], nil,
            "abstract retry left the body registered")
    end)

    T.test("bump_action_lease", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "shared" } })

        local LIVE_BODY =
            T.path("ProjectHoomans", "shared", "PNC/Core/Pathing/")
            .. "PNC_LiveBodyControl.lua"
        local ANIMATION =
            T.path("ProjectHoomans", "shared", "PNC/Core/Visuals/")
            .. "PNC_Animation.lua"

        local now = 1000
        local authority = true
        local gameMode = "Sandbox"

        getWorld = function()
            return {
                getGameMode = function() return gameMode end,
            }
        end

        PNC = {
            Core = {
                Now = function() return now end,
                IsAuthority = function() return authority end,
            },
        }

        T.load(LIVE_BODY)
        T.load(ANIMATION)

        local modData = {}
        local variables = {}
        variables.AttackVariationX = "0.0"
        variables.AttackVariationY = "0.0"
        local bumpType = ""
        local bumpDone = true
        local useless = true
        local actionState = "idle"
        local actionContextState = "idle"
        local legacyState = "idle_state"
        local pathFindState = "pathfind_state"
        ZombieIdleState = {
            instance = function() return "idle_state" end,
        }
        PathFindState = {
            instance = function() return pathFindState end,
        }
        local actionContext = {
            getCurrentStateName = function()
                return actionContextState
            end,
            getGroup = function()
                return {
                    getInitialState = function() return "idle" end,
                }
            end,
            clearActionContextEvents = function() end,
            setCurrentState = function(_, value)
                T.equal(value, "idle", "native passage context reset state")
                actionContextState = value
                actionState = value
            end,
        }
        local body = {
            getModData = function()
                return modData
            end,
            getActionStateName = function()
                return actionState
            end,
            getActionContext = function()
                return actionContext
            end,
            isCurrentState = function(_, state)
                return legacyState == state
            end,
            getBumpType = function()
                return bumpType
            end,
            setVariable = function(_, key, value)
                variables[key] = value
            end,
            clearVariable = function(_, key)
                variables[key] = nil
            end,
            setBumpType = function(_, value)
                bumpType = value
            end,
            setBumpDone = function(_, value)
                bumpDone = value == true
            end,
            setBumpFall = function() end,
            changeState = function(_, value)
                T.equal(value, "idle_state", "forced bump recovery state")
                legacyState = value
                actionState = "idle"
            end,
            setRunning = function() end,
            setMoving = function() end,
            setSneaking = function() end,
            setWalkType = function() end,
            setSpeedMod = function() end,
            setAnimatingBackwards = function() end,
            setUseless = function(_, value)
                useless = value
            end,
            isUseless = function()
                return useless
            end,
        }
        local record = {
            runtime = {
                attackAction = {
                    finishAt = 1800,
                },
            },
        }

        T.equal(
            PNC.Animation.ResolveBumpType("PNC_Attack1H1"),
            "PNC_Attack1H1",
            "one-handed engine contract"
        )
        T.equal(
            PNC.Animation.ResolveBumpType("PNC_Attack2HStamp"),
            "PNC_Attack2HStamp",
            "ground-stomp engine contract"
        )
        T.equal(
            PNC.Animation.ResolveBumpType("PNC_AttackRifle"),
            "PNC_AttackRifle",
            "firearm engine contract"
        )
        T.equal(
            PNC.Animation.ResolveBumpType("PNC_ClimbWindow"),
            "PNC_ClimbWindow",
            "non-combat bump remains namespaced"
        )
        T.equal(
            PNC.Animation.ResolveBumpType("BandageUpperBody"),
            "PNC_BandageUpperBody",
            "unnamespaced action is isolated for PNC"
        )

        local started, reason =
            PNC.Animation.PlayBump(body, record, "PNC_Attack1H1")
        T.equal(started, true, "bump started")
        T.equal(reason, "bump_type_setter", "bump start mode")
        T.equal(bumpType, "PNC_Attack1H1", "engine bump type written")
        T.equal(bumpDone, false, "stale Java bump completion latch reset")
        T.equal(
            variables.BumpAnimFinished,
            false,
            "stale XML completion latch reset"
        )
        T.equal(
            variables.PNCAttackVariationX,
            "1.0",
            "private melee blend scalar initialized"
        )
        T.equal(
            variables.PNCAttackVariationY,
            "0.0",
            "private melee blend scalar direction initialized"
        )
        T.equal(
            variables.AttackVariationX,
            nil,
            "stale melee X blend scalar cleared"
        )
        T.equal(
            variables.AttackVariationY,
            nil,
            "stale melee Y blend scalar cleared"
        )
        T.equal(
            useless,
            true,
            "SP combat bump preserves Bandits-style useless shell"
        )
        T.equal(
            modData.PNC_BumpActionLease,
            true,
            "body action lease recorded"
        )
        T.equal(
            PNC.Animation.IsBumpActionActive(body, now),
            true,
            "animation adapter exposes active body lease"
        )
        T.equal(
            PNC.Animation.IsCombatBumpActionActive(body, now),
            true,
            "combat bump was not recognized"
        )
        local attackAnimState = variables.PNCAnim
        T.equal(
            PNC.Animation.Apply(body, record, "Run"),
            false,
            "generic locomotion rejected during bump action"
        )
        T.equal(
            variables.PNCAnim,
            attackAnimState,
            "generic locomotion overwrote active attack variables"
        )
        T.equal(
            PNC.LiveBodyControl.ShouldKeepEngineMovementActive(record, body),
            false,
            "SP attack does not reactivate the engine zombie controller"
        )
        legacyState = pathFindState
        T.equal(
            PNC.LiveBodyControl.ResetNativeMovementState(body),
            true,
            "legacy movement state was not reset before custom traversal"
        )
        T.equal(
            legacyState,
            "idle_state",
            "legacy movement state did not return to idle"
        )
        authority = false
        T.equal(
            PNC.LiveBodyControl.ShouldKeepEngineMovementActive(record, body),
            false,
            "SP local action lease retains useless shell"
        )

        PNC.Animation.FinishBump(body, true)
        T.equal(
            modData.PNC_BumpReleasePending,
            true,
            "bump release scheduled"
        )
        now = 1100
        T.equal(
            PNC.Animation.PumpBumpRelease(body, now),
            false,
            "idle action releases completed bump"
        )
        T.equal(bumpType, "", "completed bump type cleared")
        T.equal(
            modData.PNC_BumpActionLease,
            nil,
            "completed action lease cleared"
        )

        gameMode = "Multiplayer"
        started = PNC.Animation.PlayBump(
            body,
            record,
            "PNC_Attack1H1"
        )
        T.equal(started, true, "MP combat bump started")
        T.equal(
            useless,
            false,
            "MP combat bump keeps replicated ActionContext useful"
        )
        PNC.Animation.FinishBump(body, true)
        now = 1150
        PNC.Animation.PumpBumpRelease(body, now)

        started = PNC.Animation.PlayBump(
            body,
            record,
            "PNC_ClimbFence",
            { keepManagedUseless = true }
        )
        T.equal(started, true, "scripted traversal bump started")
        T.equal(useless, true, "scripted traversal retained safe fake-body mode")
        T.equal(
            PNC.Animation.IsCombatBumpActionActive(body, now),
            false,
            "traversal bump was incorrectly classified as combat"
        )
        actionState = "climbwindow"
        actionContextState = "climbwindow"
        local drinkStarted, drinkReason = PNC.Animation.PlayBump(
            body,
            record,
            "Drink"
        )
        T.equal(drinkStarted, false,
            "drink replaced an active native passage owner")
        T.equal(drinkReason, "traversal_owner",
            "passage ownership rejection reason")
        T.equal(
            modData.PNC_BumpKeepUseless,
            true,
            "scripted traversal body-mode lease"
        )
        T.equal(
            PNC.LiveBodyControl.ShouldKeepEngineMovementActive(record, body),
            false,
            "safety audit does not reactivate unsafe native traversal"
        )
        PNC.Animation.FinishBump(body, true)
        now = 1200
        T.equal(
            PNC.Animation.PumpBumpRelease(body, now),
            false,
            "scripted traversal bump released"
        )
        T.equal(
            actionContextState,
            "idle",
            "stuck native passage ActionContext was not reset on release"
        )
        T.equal(
            modData.PNC_BumpKeepUseless,
            nil,
            "scripted traversal body-mode lease cleared"
        )

        -- A replicated passage can outlive the local traversal lease. Non-traversal
        -- scenes must still be rejected until the ActionContext is back at idle.
        actionState = "climbwindow"
        actionContextState = "climbwindow"
        bumpType = ""
        local staleDrinkStarted, staleDrinkReason = PNC.Animation.PlayBump(
            body,
            record,
            "Drink"
        )
        T.equal(staleDrinkStarted, false,
            "stale native passage allowed a drink scene to claim the body")
        T.equal(staleDrinkReason, "native_passage_owner",
            "stale native passage rejection reason")
        T.equal(actionContextState, "idle",
            "stale native passage ActionContext was not recovered")

        -- The engine performs IsoZombie.tryThump after OnZombieUpdate, so clearing
        -- only thumpTarget is too late. Verify the feeler-tile guard hands a window
        -- collision back to the managed idle/retry lane.
        local guardObject = {}
        local guardActionState = "pathfind"
        local guardSquare = {
            testCollideSpecialObjects = function()
                return guardObject
            end,
        }
        local previousInstanceof = instanceof
        instanceof = function(object, className)
            return object == guardObject and className == "IsoWindow"
        end
        local guardBody = {
            getCurrentSquare = function() return guardSquare end,
            getFeelerTile = function() return {} end,
            getFeelersize = function() return 0.5 end,
            getActionStateName = function() return guardActionState end,
            getModData = function() return {} end,
            getPathFindBehavior2 = function()
                return {
                    cancel = function() end,
                    reset = function() end,
                }
            end,
            setPath2 = function() end,
            setUseless = function() end,
            setVariable = function() end,
            changeState = function(_, value)
                T.equal(value, "idle_state", "vanilla passage guard idle state")
                guardActionState = "idle"
            end,
        }
        local guarded, guardedKind = PNC.LiveBodyControl.BlockVanillaPassage(
            guardBody,
            nil,
            now
        )
        T.equal(guarded, true, "vanilla window passage was not guarded")
        T.equal(guardedKind, "window", "vanilla passage guard classified window")
        instanceof = previousInstanceof

        now = 1300
        started = PNC.Animation.PlayBump(
            body,
            record,
            "PNC_Attack1H1"
        )
        T.equal(started, true, "stale-lease scenario started")
        bumpType = ""
        actionState = "idle"
        now = 1651
        T.equal(
            PNC.Animation.IsBumpActionActive(body, now),
            false,
            "cleared engine action retained a sliding idle lease"
        )
        T.equal(
            modData.PNC_BumpActionLease,
            nil,
            "stale action lease was not removed"
        )
        T.equal(
            PNC.Animation.Apply(body, record, "Walk"),
            true,
            "locomotion did not recover after a cancelled bump"
        )
        T.equal(variables.bMoving, true, "recovered body did not animate its legs")

        now = 2000
        actionState = "bumped"
        started = PNC.Animation.PlayBump(
            body,
            record,
            "PNC_Attack1H1"
        )
        T.equal(started, true, "stuck bump scenario started")
        PNC.Animation.FinishBump(body, true)
        now = 2400
        T.equal(
            PNC.Animation.PumpBumpRelease(body, now),
            true,
            "bumped state was force-cleared before its recovery grace"
        )
        now = 2800
        T.equal(
            PNC.Animation.PumpBumpRelease(body, now),
            false,
            "stuck bumped state survived the hard recovery timeout"
        )
        T.equal(bumpType, "", "stuck bump selector was not cleared")
        T.equal(actionState, "idle", "stuck bump did not return to idle")
        T.equal(
            modData.PNC_BumpActionLease,
            nil,
            "stuck bump retained its body action lease"
        )
    end)

    T.test("camp_work_exclusion", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local function deepCopy(value)
            if type(value) ~= "table" then return value end
            local output = {}
            for key, entry in pairs(value) do output[key] = deepCopy(entry) end
            return output
        end

        local sentHome = 0
        local camped = {
            id = "camped", alive = true,
            affiliation = { factionID = "f1", communityID = "c1" },
            x = 10, y = 10, z = 0,
            runtime = {}, orderSpec = { kind = "camp" },
        }

        PNC = {
            Core = { Now = function() return 1000 end, DeepCopy = deepCopy },
            Skills = { GetLevel = function() return 5 end },
            Registry = { Data = { camped = camped },
                Get = function(id) return PNC.Registry.Data[tostring(id)] end,
                GetLiveZombie = function() return nil end,
            },
            HomeDutyService = {
                IsCamped = function(record)
                    return record and record.orderSpec
                        and record.orderSpec.kind == "camp"
                end,
                IsAtHome = function() return true end,
                IsReturningHome = function() return false end,
                SendHome = function() sentHome = sentHome + 1; return true end,
            },
            OrderSystem = {
                SetOrder = function(record, order) record.orderSpec = order end,
            },
        }

        function PNC.Registry.ForEach(callback)
            for _, record in pairs(PNC.Registry.Data) do callback(record) end
        end

        local Definitions = require "PNC/Core/Production/WorkDefinition/PNC_WorkDefinitions"
        local Repository = require "PNC/Production/PNC_WorkRepository"
        Repository.Import(nil)
        local Work = require "PNC/Production/PNC_WorkService"
        Work.ClaimsByStation, Work.ClaimsByWorker = {}, {}

        local function queue(operation, locationPolicy)
            return T.truthy(Work.Commands.Queue({
                operation = operation, colonyId = "c1", factionId = "f1",
                baseId = "b1", requiredWorkerId = camped.id, manual = true,
                requiredWork = 1, locationPolicy = locationPolicy,
            }), operation .. " queued")
        end

        local lumber = queue("LUMBER", {
            start = "ANYWHERE", execution = "REMOTE", returnHome = "STAY",
        })
        local corpse = queue("CORPSE_HAUL", {
            start = "HOME", execution = "REMOTE", returnHome = "HOME",
        })

        local ok, reason = Work.Queries.CanAssign(lumber.id, camped.id)
        T.equal(ok, false, "camped lumber is not assignable")
        T.equal(reason, "WORKER_CAMPED", "camped lumber reason")

        ok, reason = Work.Commands.Assign(corpse.id, camped.id)
        T.equal(ok, false, "camped corpse haul is not assignable")
        T.equal(reason, "WORKER_CAMPED", "camped corpse haul reason")

        local assignable = Work.Queries.ListAssignableForWorker(camped.id)
        T.equal(#assignable, 0, "camped worker has no queued work candidates")

        local selected, findReason = Work.Internal.findWorker(corpse)
        T.equal(selected, nil, "camped worker is not selected for home work")
        T.equal(findReason, "NO_QUALIFIED_WORKER", "camped worker search reason")
        T.equal(sentHome, 0, "camped worker is not sent home for work")

        camped.orderSpec = { kind = "guard" }
        T.truthy(Work.Queries.CanAssign(lumber.id, camped.id),
            "non-camped worker remains eligible")
    end)

    T.test("camp_work_release", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
        })

        local function deepCopy(value)
            if type(value) ~= "table" then return value end
            local output = {}
            for key, entry in pairs(value) do output[key] = deepCopy(entry) end
            return output
        end

        local clock = 1000
        local lease = {
            leaseId = "lease:1", npcId = "camped", sourceDomain = "work",
        }
        local cancelCalls = 0
        local cancelReason
        local fallbackCalls = 0
        local emitted = {}
        local changes = {}

        local record = {
            id = "camped", alive = true, anchorX = 10, anchorY = 10, anchorZ = 0,
            runtime = { workOrderId = "work:1" },
            orderSpec = { kind = "production_work", workOrderId = "work:1" },
        }

        PNC = {
            Const = {
                ORDER_CAMP = "camp", ORDER_GUARD = "guard",
                ORDER_FOLLOW = "follow", ORDER_PATROL = "patrol",
                ORDER_HOSTILE_HUNT = "hostile_hunt",
            },
            Core = {
                Now = function() return clock end,
                DeepCopy = deepCopy,
                LogWarn = function() end,
            },
            Registry = {
                GetLiveZombie = function() return nil end,
                MarkDirty = function() end,
            },
            Scheduler = { SLOT_MS = 50, Schedule = function() end },
            PathService = { Commands = { Reset = function() end } },
            TaskLeaseService = {
                ForNPC = function() return lease end,
            },
            Tasking = {
                Commands = {},
                Events = { Emit = function(eventType, payload)
                    emitted[#emitted + 1] = { eventType = eventType, payload = payload }
                end },
            },
            CampResourceService = {
                OnOrderChanged = function(_, previous, current)
                    changes[#changes + 1] = { previous = previous, current = current }
                end,
            },
        }

        require "PNC/Core/Orders/PNC_OrderSystem"
        local OrderSystem = PNC.OrderSystem
        OrderSystem.RegisterNormalizer("camp", function(_, spec)
            return { kind = "camp", campId = spec.campId }
        end)

        PNC.Tasking.Commands.CancelLease = function(leaseId, reason)
            cancelCalls = cancelCalls + 1
            cancelReason = reason
            T.equal(leaseId, "lease:1", "work lease id")
            -- Simulate the real release path restoring the previous durable order.
            record.runtime.workOrderId = nil
            OrderSystem.SetOrder(record, { kind = "guard" })
            return true
        end

        OrderSystem.SetOrder(record, { kind = "camp", campId = "camp:1" })
        T.equal(cancelCalls, 1, "active work lease cancelled on camp entry")
        T.equal(cancelReason, "camp_entered", "camp cancellation reason")
        T.equal(record.orderSpec.kind, "camp", "camp remains the durable order")
        T.equal(record.runtime.workOrderId, nil, "work assignment cleared")
        T.equal(#emitted, 1, "camp entry emits one needs refresh")
        T.equal(emitted[1].eventType, "NPC_NEEDS_CHANGED", "camp refresh event")
        T.equal(emitted[1].payload.cause, "CAMP_ENTERED", "camp refresh cause")
        T.equal(#changes, 2, "restore and camp order changes observed")
        T.equal(changes[2].previous.kind, "guard",
            "camp order is installed after work restoration")

        for _, domain in ipairs({ "farming", "fishing", "scavenge" }) do
            lease.sourceDomain = domain
            record.orderSpec = { kind = "guard" }
            record.runtime.workOrderId = nil
            OrderSystem.SetOrder(record, { kind = "camp", campId = "camp:" .. domain })
        end
        T.equal(cancelCalls, 4, "camp cancels blocked non-work task domains")

        lease = nil
        record.orderSpec = { kind = "production_work", workOrderId = "work:2" }
        record.runtime.workOrderId = "work:2"
        PNC.WorkService = { Commands = {
            ReleaseWorker = function(workerId, reason)
                fallbackCalls = fallbackCalls + 1
                T.equal(workerId, "camped", "fallback worker id")
                T.equal(reason, "camp_entered", "fallback release reason")
                record.runtime.workOrderId = nil
                return true
            end,
        } }

        OrderSystem.SetOrder(record, { kind = "camp", campId = "camp:2" })
        T.equal(fallbackCalls, 1, "legacy work assignment released on camp entry")
        T.equal(record.orderSpec.kind, "camp", "fallback still installs camp")
    end)

    T.test("choreography_actor_control", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
        })

        PNC = {
            Core = {
                Now = function() return 1000 end,
            },
        }

        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/ActorControl/PNC_ActorControl.lua"
        )

        local Control = PNC.ActorControl
        local record = {
            runtime = {
                choreographyLease = {
                    sessionId = "scene-1",
                },
                choreographyMovement = {
                    sessionId = "scene-1",
                },
                moveIntent = {
                    kind = "move",
                    reason = "choreography:scene-1",
                    choreographySessionId = "scene-1",
                },
            },
        }

        local allowed, allowedReason = Control.CanWrite(
            record,
            nil,
            "ordinary_idle",
            { reason = "facility_work" }
        )
        T.falsy(allowed,
            "ordinary writer bypassed the active Puppet Opera lease")
        T.contains(allowedReason, "choreography_writer_blocked",
            "blocked writer did not expose an ownership reason")

        T.truthy(Control.CanPump(record),
            "owned movement was not recognized as the active pump lane")
        T.truthy(Control.CanWrite(
            record,
            Control.MakeOwner("scene-1"),
            "puppet_movement",
            { reason = "choreography:scene-1" }
        ), "matching Puppet Opera writer was rejected")
        T.truthy(Control.CanWrite(
            record,
            nil,
            "combat_safety",
            { reason = "combat_attack" }
        ), "combat safety writer did not retain priority")
        T.truthy(Control.CanWrite(
            record,
            nil,
            "vehicle_safety",
            { reason = "vehicle_boarding" }
        ), "vehicle safety writer did not retain priority")

        record.runtime.moveIntent.reason = "facility_work"
        T.falsy(Control.CanPump(record),
            "movement pump remained allowed after its owner marker was replaced")
    end)

    T.test("choreography_all_blueprints_e2e", function()
        -- Dynamic end-to-end lifecycle test for EVERY registered Puppet Opera blueprint.
        --
        -- Automatically discovers all blueprints from `PNC.Choreography.Blueprints.List()`
        -- and runs each one through:
        --   1. Preflight (verifies no crashes and ready == true)
        --   2. Start -> MOVING -> tick-1 activeSafety/puppetMovementIsSafe
        --   3. Arrival -> FACING -> READY -> PLAYING (beat 1 + beat 2 transition)
        --   4. AnimationDriver verification on anim_vars tracks + locomotive sustained check
        --   5. Mid-session preflight snapshot + Client.Stop() cleanup verification
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "server" },
            { "ProjectHoomans", "client" },
        })

        local clock = 10000
        local npcRecords = {}
        local npcBodies = {}
        local playerBody

        local function makeActor(x, y, fx, fy)
            local a = {
                x = x,
                y = y,
                z = 0,
                forwardX = fx or 0,
                forwardY = fy or 1,
                modData = {},
                vars = {},
                actionState = "idle",
                collidable = true,
                solid = true,
                useless = false,
                moving = false,
                bumpFinished = false,
            }
            function a:getX() return self.x end
            function a:getY() return self.y end
            function a:getZ() return self.z end
            function a:setX(v) self.x = v end
            function a:setY(v) self.y = v end
            function a:setZ(v) self.z = v end
            function a:setLx(v) self.x = v end
            function a:setLy(v) self.y = v end
            function a:setLz(v) self.z = v end
            function a:getForwardDirectionX() return self.forwardX end
            function a:getForwardDirectionY() return self.forwardY end
            function a:getModData() return self.modData end
            function a:getActionStateName() return self.actionState or "idle" end
            function a:getCurrentActionContextStateName() return self.actionState or "idle" end
            function a:setVariable(name, val) self.vars[tostring(name)] = val end
            function a:clearVariable(name) self.vars[tostring(name)] = nil end
            function a:getVariableBoolean(name)
                if name == "BumpAnimFinished" then return self.bumpFinished == true end
                return self.vars[tostring(name)] == true
            end
            function a:getVariableString(name)
                return tostring(self.vars[tostring(name)] or "")
            end
            function a:isDead() return false end
            function a:getVehicle() return nil end
            function a:isSeatedInVehicle() return false end
            function a:setCollidable(v) self.collidable = v == true end
            function a:isCollidable() return self.collidable == true end
            function a:setSolid(v) self.solid = v == true end
            function a:isSolid() return self.solid == true end
            function a:setUseless(v) self.useless = v == true end
            function a:isUseless() return self.useless == true end
            function a:setMoving(v) self.moving = v == true end
            function a:isMoving() return self.moving == true end
            function a:isPlayerMoving() return self.moving == true end
            function a:setPath2() end
            function a:getPath2() return nil end
            function a:setTarget() end
            function a:setBlockMovement(v) self.blockMovement = v == true end
            function a:isBlockMovement() return self.blockMovement == true end
            function a:setIgnoreAutoVault(v) self.ignoreVault = v == true end
            function a:isIgnoreAutoVault() return self.ignoreVault == true end
            function a:getCurrentSquare()
                return {
                    getX = function() return math.floor(a.x) end,
                    getY = function() return math.floor(a.y) end,
                    getZ = function() return math.floor(a.z) end,
                    isFree = function() return true end,
                    isSolid = function() return false end,
                    isSolidTrans = function() return false end,
                    isInARoom = function() return false end,
                }
            end
            function a:faceLocation(tx, ty)
                local dx = tx - self.x
                local dy = ty - self.y
                if math.abs(dx) >= math.abs(dy) then
                    self.forwardX = dx >= 0 and 1 or -1
                    self.forwardY = 0
                else
                    self.forwardX = 0
                    self.forwardY = dy >= 0 and 1 or -1
                end
            end
            return a
        end

        playerBody = makeActor(100.5, 200.5, 0, 1)
        function playerBody:getUsername() return "E2ETester" end
        function playerBody:getOnlineID() return 7 end

        for i = 1, 4 do
            local id = "npc_" .. tostring(i)
            npcBodies[id] = makeActor(100.5 + i * 1.5, 200.5, 0, -1)
            npcRecords[id] = { id = id, name = "NPC " .. tostring(i), x = 100.5 + i * 1.5, y = 200.5, z = 0, runtime = {} }
        end

        local function makeSquare(x, y, z)
            return {
                x = x, y = y, z = z,
                getX = function() return x end,
                getY = function() return y end,
                getZ = function() return z end,
                isFree = function() return true end,
                isSolid = function() return false end,
                isSolidTrans = function() return false end,
                isInARoom = function() return false end,
                isBlockedTo = function() return false end,
            }
        end

        function getCell()
            return {
                getGridSquare = function(_, x, y, z) return makeSquare(x, y, z) end,
            }
        end

        function getSpecificPlayer() return playerBody end

        ISTimedActionQueue = {
            _queues = {},
            getTimedActionQueue = function(body)
                ISTimedActionQueue._queues[body] = ISTimedActionQueue._queues[body] or { queue = {} }
                return ISTimedActionQueue._queues[body]
            end,
            add = function(action)
                local q = ISTimedActionQueue.getTimedActionQueue(action.character)
                q.current = action
                q.queue[#q.queue + 1] = action
            end,
        }

        ISWalkToTimedAction = {}
        function ISWalkToTimedAction:new(character, square)
            local act = {
                character = character,
                square = square,
                stopped = false,
            }
            function act:setOnComplete(fn, ctx) self.onComplete = fn; self.ctx = ctx end
            function act:forceStop()
                self.stopped = true
                local q = ISTimedActionQueue.getTimedActionQueue(self.character)
                q.current = nil
                q.queue = {}
            end
            return act
        end

        PsychopatzCore = {
            Animation = {
                Player = {
                    _runtime = { active = false },
                    ResolveLocalPlayer = function() return playerBody end,
                    Validate = function() return true end,
                    Play = function(_, entry, opts)
                        if not (entry.playerAction or entry.action or entry.emote or entry.anim) then
                            return false, "selected_entry_has_no_player_action"
                        end
                        PsychopatzCore.Animation.Player._runtime = {
                            active = true,
                            owner = opts and opts.owner or "",
                        }
                        return true, "started", { owner = opts and opts.owner or "" }
                    end,
                    Stop = function()
                        PsychopatzCore.Animation.Player._runtime = {
                            active = false,
                            result = { ok = true, at = clock },
                        }
                        return true
                    end,
                    Runtime = function() return PsychopatzCore.Animation.Player._runtime end,
                },
            },
        }

        Events = {
            OnTick = { Add = function() end },
        }

        PNC = {
            Core = {
                Now = function() return clock end,
                IsClientOnly = function() return false end,
            },
            Const = {
                MODULE = "ProjectHoomans",
                CMD_CHOREOGRAPHY_REQUEST = "ChoreographyRequest",
                CMD_CHOREOGRAPHY_STATE = "ChoreographyState",
                CMD_CHOREOGRAPHY_TRACE = "ChoreographyTrace",
            },
            Registry = {
                Get = function(id) return npcRecords[id] end,
                GetLiveZombie = function(id) return npcBodies[id] end,
            },
            ServerCommandRouter = {
                CanUseDebug = function() return true end,
                Register = function() return true end,
            },
            Client = {
                RegisterServerCommand = function() end,
            },
            BehaviorMoveIntent = {
                RequestMove = function(targetRecord, x, y, z, _, _, reason)
                    targetRecord.runtime = targetRecord.runtime or {}
                    targetRecord.runtime.moveIntent = {
                        kind = "move",
                        x = x, y = y, z = z,
                        reason = reason,
                    }
                    return true
                end,
                Hold = function(targetRecord, reason)
                    targetRecord.runtime = targetRecord.runtime or {}
                    targetRecord.runtime.moveIntent = { kind = "hold", reason = reason }
                    return true
                end,
            },
            Animation = {
                PlayBump = function(targetBody, _, bumpType)
                    local md = targetBody:getModData()
                    md.PNC_BumpRequestedType = bumpType
                    md.PNC_BumpActionLease = true
                    targetBody.bumpFinished = true
                    return true, "started"
                end,
                ResolveBumpType = function(v) return v end,
                IsBumpActionActive = function() return false end,
                MaintainBump = function() return true, "maintained" end,
                FinishBump = function() return true end,
            },
        }

        -- Load Choreography stack (shared + server + client)
        local Opera = T.load("ProjectHoomans", "shared", "PNC/Core/Choreography/PNC_Choreography.lua")
        local Blueprints = T.load("ProjectHoomans", "shared", "PNC/Core/Choreography/PNC_Choreography_Blueprints.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Choreography/PNC_Choreography_Anchors.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Visuals/PNC_AnimationDriver.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Choreography/PNC_Choreography_Tether.lua")
        local Telemetry = T.load("ProjectHoomans", "shared", "PNC/Core/Choreography/PNC_Choreography_Telemetry.lua")
        Telemetry.Enabled = false

        T.load("ProjectHoomans", "server", "PNC/Choreography/PNC_Choreography_NPCMovementAdapter.lua")
        T.load("ProjectHoomans", "server", "PNC/Choreography/PNC_Choreography_NPCAnimationAdapter.lua")
        local Authority = T.load("ProjectHoomans", "server", "PNC/Choreography/PNC_Choreography_Authority.lua")

        -- Stub TimedActions require before loading Client adapters
        package.loaded["TimedActions/WalkToTimedAction"] = true
        package.loaded["TimedActions/ISTimedActionQueue"] = true
        package.loaded["PNC/Debug/PNC_AnimationDebugPlayer"] = true
        package.loaded["PsychopatzCore/Animation/PsychopatzPlayerAnimationController"] = true

        local Client = T.load("ProjectHoomans", "client", "PNC/Choreography/PNC_Choreography_Client.lua")

        local origClientPump = Client.Pump
        function Client.Pump(...)
            if PsychopatzCore and PsychopatzCore.Transport
                and type(PsychopatzCore.Transport.FlushLoopback) == "function"
            then
                PsychopatzCore.Transport.FlushLoopback()
            end
            return origClientPump(...)
        end

        function sendServerCommand(_, _, command, payload)
            if command == PNC.Const.CMD_CHOREOGRAPHY_STATE then
                Client.ReceiveState(payload)
            end
        end

        function triggerEvent(eventName, _, command, payload)
            if eventName == "OnServerCommand" and command == PNC.Const.CMD_CHOREOGRAPHY_STATE then
                Client.ReceiveState(payload)
            end
        end

        local allBlueprints = Blueprints.List()
        T.truthy(#allBlueprints >= 12, "Expected at least 12 registered blueprints, got " .. tostring(#allBlueprints))

        local tested = 0
        for _, bp in ipairs(allBlueprints) do
            -- Reset world positions and queues cleanly before each blueprint
            playerBody.x, playerBody.y, playerBody.z = 100.5, 200.5, 0
            playerBody.forwardX, playerBody.forwardY = 0, 1
            playerBody.vars = {}
            playerBody.moving = false
            ISTimedActionQueue._queues = {}
            for i = 1, 4 do
                local id = "npc_" .. tostring(i)
                npcBodies[id].x = 100.5 + i * 1.5
                npcBodies[id].y = 200.5
                npcBodies[id].z = 0
                npcBodies[id].forwardX, npcBodies[id].forwardY = 0, -1
                npcBodies[id].vars = {}
                npcBodies[id].modData = {}
                npcBodies[id].actionState = "idle"
                npcRecords[id].runtime = {}
            end

            -- Build dynamic actor bindings matching this blueprint's actor kinds
            local bindings = {}
            local npcIdx = 1
            local hasPlayer = false
            local actorIDs = {}
            for actorID in pairs(bp.actors or {}) do actorIDs[#actorIDs + 1] = actorID end
            table.sort(actorIDs, function(a, b) return a < b end)
            for _, actorID in ipairs(actorIDs) do
                local def = bp.actors[actorID]
                if def.kind == "local_player" then
                    bindings[actorID] = "__local_player__"
                    hasPlayer = true
                else
                    bindings[actorID] = "npc_" .. tostring(npcIdx)
                    npcIdx = npcIdx + 1
                end
            end

            -- 1. Preflight must succeed without error
            local preOk, preRes = Authority.HandleRequest(playerBody, {
                action = "preflight",
                blueprintId = bp.id,
                actors = bindings,
            })
            T.equal(preOk, true, bp.id .. " preflight request accepted")
            T.equal(preRes.preflight and preRes.preflight.ready, true,
                bp.id .. " preflight ready (got reason=" .. tostring(preRes.preflight and preRes.preflight.reason) .. ")")

            -- 2. Start session -> MOVING
            local startOk, startRes = Client.Start(bp.id, nil, false, nil, bindings)
            T.equal(startOk, true, bp.id .. " start accepted: " .. tostring(startRes))
            local session = Authority.GetSessionForOwner(playerBody)
            T.truthy(session, bp.id .. " active session created")
            T.equal(session.phase, Opera.Phases.MOVING, bp.id .. " starts in MOVING")

            -- 3. Tick-1 PumpSession during MOVING (must NOT abort with npc_movement_ownership_lost!)
            clock = clock + 50
            local pumpOk1 = Authority.PumpSession(session, clock)
            T.equal(pumpOk1, true, bp.id .. " survives tick-1 MOVING safety (err=" .. tostring(session.lastError) .. ")")
            Client.Pump()

            -- 4. Move all non-stationary actors to their target anchors
            for _, actor in pairs(session.actors) do
                local pt = Opera.Anchors.WorldPoint(actor.target)
                if pt and actor.body then
                    actor.body.x = pt.x
                    actor.body.y = pt.y
                end
            end
            -- 5. Advance through MOVING -> FACING -> READY -> PLAYING
            for _ = 1, 15 do
                if session.phase == Opera.Phases.PLAYING then break end
                clock = clock + 100
                local okPump = Authority.PumpSession(session, clock)
                T.equal(okPump, true, bp.id .. " pump toward PLAYING (phase=" .. tostring(session.phase) .. " err=" .. tostring(session.lastError) .. ")")
                Client.Pump()
            end
            T.equal(session.phase, Opera.Phases.PLAYING, bp.id .. " reached PLAYING (got " .. tostring(session.phase) .. ")")

            -- Advance past beatStartAt so beat 1 actually starts
            clock = tonumber(session.beatStartAt or clock) + 20
            Client.Pump()
            T.equal(Authority.PumpSession(session, clock), true, bp.id .. " beat 1 started cleanly (err=" .. tostring(session.lastError) .. ")")
            Client.Pump()

            -- Verify anim_vars applied on beat 1 if beat 1 uses anim_vars
            local beat1 = bp.beats[1]
            for actorID, actor in pairs(session.actors) do
                local track = Blueprints.GetTrack(beat1, actorID, actor.kind)
                if type(track) == "table" and track.route == "anim_vars" then
                    T.equal(actor.body.vars.PNC_AnimActive, true,
                        bp.id .. " beat 1 sets PNC_AnimActive on " .. actorID)
                    T.equal(actor.body.vars.PNC_AnimStyle, track.style,
                        bp.id .. " beat 1 sets PNC_AnimStyle on " .. actorID)
                end
            end

            -- If multi-beat with beat 2 locomotive/sustained, advance beat 1 -> beat 2!
            if #bp.beats >= 2 and (beat1.mode == "timed" or not beat1.mode) then
                clock = clock + (tonumber(beat1.durationMs) or 900) + 50
                Client.Pump()
                T.equal(Authority.PumpSession(session, clock), true, bp.id .. " beat 1 completes cleanly")
                -- Advance through READY -> PLAYING for beat 2
                clock = tonumber(session.beatStartAt or clock) + 50
                T.equal(Authority.PumpSession(session, clock), true, bp.id .. " beat 2 READY -> PLAYING")
                clock = tonumber(session.beatStartAt or clock) + 50
                Client.Pump()
                T.equal(Authority.PumpSession(session, clock), true, bp.id .. " beat 2 starts cleanly")
                T.equal(session.beatIndex, 2, bp.id .. " transitioned to beat 2")

                local beat2 = bp.beats[2]
                if beat2.mode == "locomotive" or beat2.mode == "sustained" then
                    -- Verify beat 2 stays alive well past durationMs
                    clock = clock + (tonumber(beat2.durationMs) or 3000) + 5000
                    Client.Pump()
                    T.equal(Authority.PumpSession(session, clock), true, bp.id .. " sustained/locomotive beat 2 stays alive past durationMs")
                    T.equal(session.phase, Opera.Phases.PLAYING, bp.id .. " stays in PLAYING during locomotive beat 2")
                end
            end

            -- 6. If still active (e.g. locomotive/sustained/loop), inject a sessionless
            -- preflight snapshot mid-session and verify Stop / Restore STILL exits cleanly!
            if not session.closed then
                Client.ReceiveState({
                    preflight = { ready = false, reason = "npc_owned_by_other_puppet_override" },
                })
                local stopOk, stopReason = Client.Stop()
                T.equal(stopOk, true, bp.id .. " Client.Stop() succeeds even after preflight snapshot: " .. tostring(stopReason))
            end
            T.equal(Authority.GetSessionForOwner(playerBody), nil, bp.id .. " server session closed")
            for actorID, actor in pairs(session.actors) do
                T.equal(actor.body.vars.PNC_AnimActive, nil,
                    bp.id .. " PNC_AnimActive cleared on " .. actorID .. " after Stop/Complete")
            end

            tested = tested + 1
        end

        print("PASS pnc_choreography_all_blueprints_e2e_smoke (" .. tostring(tested) .. " blueprints verified end-to-end)")
    end)

    T.test("choreography_anchor_grid_modules", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "client" },
        })

        -- Load the PZ UI entry point against only the engine surfaces used by this
        -- contract test.  The production class and all four spokes still load as one
        -- public module, which keeps this test useful for load-order regressions.
        package.loaded["ISUI/ISPanel"] = true
        package.loaded["PsychopatzCore/UI/PsychopatzUI"] = true

        ISPanel = {
            derive = function(_, name)
                local class = { Type = name }
                class.__index = class
                return class
            end,
            initialise = function() end,
            render = function() end,
        }
        PsychopatzCore = {
            UI = {
                Layout = {
                    Ellipsize = function(value) return value end,
                },
            },
        }
        UIFont = { Small = "small" }
        PNC = {
            Translation = {
                GetKey = function(_, fallback) return fallback end,
            },
        }

        local Grid = T.load(
            "ProjectHoomans",
            "client",
            "PNC/UI/Choreography/PNC_ChoreographyAnchorGrid.lua"
        )

        T.equal(Grid, ISPNCChoreographyAnchorGrid,
            "anchor grid hub did not preserve its public class identity")
        local presentation = PNC.ChoreographyAnchorGridInternal
        T.truthy(presentation and type(presentation.drawGridFrame) == "function"
            and type(presentation.drawActors) == "function"
            and type(presentation.drawOverlays) == "function",
            "anchor grid presentation spokes did not install their render contracts")
        for _, method in ipairs({
            "initialise",
            "setModel",
            "geometry",
            "graphBounds",
            "containsGraphPoint",
            "cellAt",
            "cellPoint",
            "render",
            "onMouseDown",
            "updateDrag",
            "onMouseMove",
            "onMouseMoveOutside",
            "onMouseUp",
            "onMouseUpOutside",
        }) do
            T.truthy(type(Grid[method]) == "function",
                "anchor grid spoke did not install method: " .. method)
        end

        local function makeGrid(model, ownerWindow)
            local value = {
                width = 720,
                height = 480,
                model = model,
                ownerWindow = ownerWindow,
                capture = nil,
                drawCalls = 0,
            }
            function value:getWidth() return self.width end
            function value:getHeight() return self.height end
            function value:setCapture(captured) self.capture = captured end
            function value:getMouseX() return 0 end
            function value:getMouseY() return 0 end
            function value:drawRect() self.drawCalls = self.drawCalls + 1 end
            function value:drawRectBorder() self.drawCalls = self.drawCalls + 1 end
            function value:drawText() self.drawCalls = self.drawCalls + 1 end
            function value:drawTextCentre() self.drawCalls = self.drawCalls + 1 end
            return setmetatable(value, { __index = Grid })
        end

        local actorAtOffset
        local pendingActorID
        local calls = {}
        local model = {
            GetActorAtOffset = function(right, forward)
                calls.lookup = { right = right, forward = forward }
                return actorAtOffset
            end,
            GetPendingLiveActorID = function() return pendingActorID end,
            AddLiveActorToScene = function(actorID, right, forward, z)
                calls.add = {
                    actorID = actorID,
                    right = right,
                    forward = forward,
                    z = z,
                }
                return calls.addAccepted, calls.addReason
            end,
            SelectActor = function(actorID) calls.selected = actorID end,
            GetGridActors = function()
                return {{
                    id = "actor-1",
                    label = "Actor 1",
                    right = 1,
                    forward = 1,
                    z = 3,
                }}
            end,
            SetActorAnchorOffset = function(actorID, right, forward, z)
                calls.anchor = {
                    actorID = actorID,
                    right = right,
                    forward = forward,
                    z = z,
                }
                return calls.anchorAccepted
            end,
        }

        local ownerCalls = {}
        local ownerWindow = {
            setEditorStatus = function(_, reason, failed)
                ownerCalls.status = { reason = reason, failed = failed }
            end,
            refreshViews = function() ownerCalls.refreshes = (ownerCalls.refreshes or 0) + 1 end,
            requestPlacementPreview = function()
                ownerCalls.previews = (ownerCalls.previews or 0) + 1
            end,
        }

        local grid = makeGrid(model, ownerWindow)
        grid:initialise()
        T.truthy(grid.background, "grid lifecycle did not enable its background")
        T.equal(grid.backgroundColor.a, 1,
            "grid lifecycle did not install its background color")
        grid:setModel(model)

        local presentationCalls = {}
        local drawGridFrame = presentation.drawGridFrame
        local drawActors = presentation.drawActors
        local drawOverlays = presentation.drawOverlays
        presentation.drawGridFrame = function(...)
            presentationCalls.frame = true
            return drawGridFrame(...)
        end
        presentation.drawActors = function(...)
            presentationCalls.actors = true
            return drawActors(...)
        end
        presentation.drawOverlays = function(...)
            presentationCalls.overlays = true
            return drawOverlays(...)
        end

        local cell, centerX, centerY = grid:geometry()
        T.equal(cell, 25, "grid geometry changed its baseline cell size")
        T.equal(centerX, 360, "grid geometry changed its horizontal origin")
        T.equal(centerY, 250, "grid geometry changed its vertical origin")
        local left, top, right, bottom = grid:graphBounds()
        T.near(left, 147.5, 0.001, "grid bounds left edge changed")
        T.near(top, 37.5, 0.001, "grid bounds top edge changed")
        T.near(right, 572.5, 0.001, "grid bounds right edge changed")
        T.near(bottom, 462.5, 0.001, "grid bounds bottom edge changed")
        T.truthy(grid:containsGraphPoint(left, top),
            "grid rejected its inclusive graph origin")
        T.falsy(grid:containsGraphPoint(right, top),
            "grid accepted its exclusive right edge")
        T.falsy(grid:containsGraphPoint("not-a-number", top),
            "grid accepted malformed graph input")
        local originX, originY = grid:cellPoint(0, 0)
        T.equal(originX, centerX, "grid origin cell changed horizontally")
        T.equal(originY, centerY, "grid origin cell changed vertically")
        local maxX, maxY = grid:cellPoint(8, -8)
        local maxRight, maxForward = grid:cellAt(maxX, maxY)
        T.equal(maxRight, 8, "grid lost its positive right clamp")
        T.equal(maxForward, -8, "grid lost its negative forward clamp")

        grid:render()
        T.truthy(grid.drawCalls > 0, "grid presentation did not render any surface")
        T.truthy(presentationCalls.frame,
            "render coordinator did not dispatch the grid frame spoke")
        T.truthy(presentationCalls.actors,
            "render coordinator did not dispatch the actor spoke")
        T.truthy(presentationCalls.overlays,
            "render coordinator did not dispatch the overlay spoke")

        -- Empty-cell placement is routed through the model and preserves the stable
        -- status and refresh/preview callbacks used by the layout tab.
        pendingActorID = "live-1"
        calls.addAccepted = true
        calls.addReason = "live_actor_added_to_scene"
        local placeX, placeY = grid:cellPoint(2, -1)
        T.truthy(grid:onMouseDown(placeX, placeY),
            "accepted pending live actor was not placed")
        T.equal(calls.add.actorID, "live-1",
            "pending placement lost its actor identifier")
        T.equal(calls.add.right, 2, "pending placement lost its right offset")
        T.equal(calls.add.forward, -1, "pending placement lost its forward offset")
        T.equal(ownerCalls.status.reason, "live_actor_added_to_scene",
            "accepted placement changed its stable status")
        T.falsy(ownerCalls.status.failed, "accepted placement was marked as failed")
        T.falsy(ownerCalls.previews,
            "accepted placement must not auto-start preview before Play")

        -- Rejected/duplicate placement must remain bounded and user-readable.
        ownerCalls.status = nil
        ownerCalls.previews = 0
        calls.addAccepted = false
        calls.addReason = "live_actor_already_present"
        T.falsy(grid:onMouseDown(placeX, placeY),
            "rejected pending placement was reported as accepted")
        T.equal(ownerCalls.status.reason, "live_actor_already_present",
            "rejected placement lost its model reason")
        T.truthy(ownerCalls.status.failed,
            "rejected placement was not marked as failed")
        T.equal(ownerCalls.previews, 0,
            "rejected placement triggered a preview refresh")

        -- Selecting a resident actor starts capture; a successful drag routes the
        -- authoritative anchor mutation and releases capture on mouse-up-outside.
        pendingActorID = nil
        actorAtOffset = { id = "actor-1" }
        local selectX, selectY = grid:cellPoint(1, 1)
        T.truthy(grid:onMouseDown(selectX, selectY),
            "resident actor was not selected for dragging")
        T.equal(calls.selected, "actor-1", "selection lost the actor identifier")
        T.truthy(grid.capture, "resident selection did not capture the pointer")
        calls.anchorAccepted = true
        T.truthy(grid:onMouseMoveOutside(cell, 0),
            "drag outside callback did not remain consumed")
        T.equal(calls.anchor.actorID, "actor-1",
            "drag lost the selected actor identifier")
        T.equal(calls.anchor.right, 2, "drag lost its right offset")
        T.equal(calls.anchor.forward, 1, "drag lost its forward offset")
        T.equal(calls.anchor.z, 3, "drag lost the actor height")
        T.truthy(grid:onMouseUpOutside(), "mouse-up-outside did not complete cleanup")
        T.falsy(grid.capture, "mouse-up-outside did not release pointer capture")
        T.equal(ownerCalls.previews, 0,
            "successful drag must not auto-start preview before Play")

        -- Outside clicks and stale/missing model contracts must fail safely without
        -- invoking authoritative mutation.
        local addBefore = calls.add
        T.falsy(grid:onMouseDown(left - 1, top),
            "outside click was accepted by the grid")
        local stale = makeGrid({ GetActorAtOffset = function() return nil end }, ownerWindow)
        stale.dragActorID = "actor-stale"
        T.truthy(stale:updateDrag(originX, originY),
            "stale drag did not remain safely consumed")
        T.equal(calls.add, addBefore,
            "stale drag unexpectedly changed placement state")
        local empty = makeGrid(nil, ownerWindow)
        T.falsy(empty:onMouseDown(originX, originY),
            "missing model was not rejected safely")
    end)

    T.test("choreography_animation_tab_modules", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "client" },
        })

        for _, moduleName in ipairs({
            "ISUI/ISPanel",
            "ISUI/ISComboBox",
            "PsychopatzCore/UI/PsychopatzUI",
        }) do
            package.loaded[moduleName] = true
        end

        local function widget()
            local value = {
                children = {},
                width = 720,
                height = 480,
            }
            function value:initialise() end
            function value:instantiate() end
            function value:setVisible(visible) self.visible = visible end
            function value:setTitle(title) self.title = title end
            function value:setScrollHeight(height) self.scrollHeight = height end
            function value:getWidth() return self.width end
            function value:getHeight() return self.height end
            function value:addChild(child) self.children[#self.children + 1] = child end
            return value
        end

        ISPanel = {
            derive = function(base, name)
                local class = { Type = name }
                class.__index = class
                setmetatable(class, { __index = base })
                return class
            end,
            initialise = function() end,
            createChildren = function() end,
            noBackground = function() end,
        }

        ISComboBox = {
            new = function(_, _, _, _, target)
                local combo = widget()
                combo.target = target
                combo.options = {}
                combo.selected = 1
                function combo:clear() self.options = {} end
                function combo:addOption(option)
                    self.options[#self.options + 1] = option
                end
                return combo
            end,
        }

        local function createTextEntry(parent, options)
            local entry = widget()
            entry.text = ""
            function entry:getText() return self.text end
            function entry:setText(text)
                self.text = tostring(text or "")
                if options.onTextChange then options.onTextChange() end
            end
            parent:addChild(entry)
            return entry
        end

        local function createList(parent, options)
            local list = widget()
            list.items = {}
            list.selected = 0
            list.itemheight = options.itemHeight
            list.doDrawItem = options.doDrawItem
            function list:clear() self.items = {}; self.selected = 0 end
            function list:addItem(label, item)
                self.items[#self.items + 1] = {
                    text = label,
                    item = item,
                    index = #self.items + 1,
                    height = self.itemheight,
                }
            end
            function list:getItem() return self.items[self.selected] end
            function list:drawRect() end
            function list:drawText() end
            function list:drawTextRight() end
            parent:addChild(list)
            return list
        end

        local function createDetails(parent)
            local details = widget()
            details.items = {}
            function details:clear() self.items = {} end
            parent:addChild(details)
            return details
        end

        local function createButton(parent, options)
            local button = widget()
            button.internal = options.id
            button.title = options.title
            parent:addChild(button)
            return button
        end

        PsychopatzCore = {
            UI = {
                Layout = {
                    Pixels = function(value) return value end,
                    SetBounds = function(widgetValue, x, y, width, height)
                        if widgetValue then
                            widgetValue.x = x
                            widgetValue.y = y
                            widgetValue.width = width
                            widgetValue.height = height
                        end
                    end,
                    Ellipsize = function(value) return value end,
                },
                AddKeyValue = function(list, label, value, warning)
                    list.items[#list.items + 1] = {
                        label = label,
                        value = value,
                        warning = warning,
                    }
                end,
                ButtonCallback = function(callback) return callback end,
                CreateTextEntry = createTextEntry,
                CreateSearchEntry = createTextEntry,
                CreateList = createList,
                CreateKeyValueList = createDetails,
                CreateButton = createButton,
            },
        }

        local entry = {
            node = "wavehi",
            anim = "Bob_WaveHi",
            path = "media/PNC_WaveHi.xml",
            source = "player",
            mode = "action",
            action = "Wave",
            state = "idle",
            playable = true,
            choreographyCapability = {
                id = "player.action",
                scenePolicy = "scene_approved",
            },
        }
        local modelCalls = {}
        local model = {
            GetPlayerSource = function() return "player" end,
            SetPlayerSource = function(source)
                modelCalls.playerSource = source
                return true
            end,
            GetNPCStates = function() return { "bumped" } end,
            GetNPCState = function() return nil end,
            SetNPCState = function(state) modelCalls.npcState = state end,
            SetPlayerQuery = function(query) modelCalls.playerQuery = query end,
            SetNPCQuery = function(query) modelCalls.npcQuery = query end,
            GetPlayerCatalogEntries = function() return { entry } end,
            GetNPCCatalogEntries = function() return { entry } end,
            PlayerEntryID = function() return "player.entry.wavehi" end,
            NPCEntryID = function() return "npc.entry.wavehi" end,
            IsPlayerEntryServerApproved = function() return true end,
            IsNPCEntryServerApproved = function() return true end,
            GetActorForCatalog = function() return "actor_1" end,
            GetActorRows = function()
                return {{
                    id = "actor_1",
                    label = "Actor 1",
                    kind = "local_player",
                    bindingID = "player",
                    liveID = "player",
                }}
            end,
            GetSnapshot = function() return {} end,
            GetSelectionSummary = function() return "Wave / Bob_WaveHi" end,
            EntryBumpType = function() return nil end,
            GetPreviewTarget = function() return { liveID = "player" } end,
            AssignAnimation = function(actorID)
                modelCalls.assignedActorID = actorID
                return true
            end,
        }

        local previewState = { loop = false }
        local clientCalls = {}
        PNC = {
            Choreography = {
                Client = {
                    GetPreviewLoopEnabled = function() return previewState.loop end,
                    SetPreviewLoopEnabled = function(enabled)
                        previewState.loop = enabled == true
                        clientCalls.loop = previewState.loop
                    end,
                    PreviewPlayer = function(value)
                        clientCalls.previewEntry = value
                        return true
                    end,
                    PreviewNPC = function() return true end,
                    StopPreview = function() clientCalls.stopped = true end,
                },
            },
            Translation = {
                GetKey = function(key) return key end,
            },
        }

        local AnimationTab = T.load(
            "ProjectHoomans",
            "client",
            "PNC/UI/Choreography/PNC_ChoreographyAnimationTab.lua"
        )

        T.equal(AnimationTab, ISPNCChoreographyAnimationTab,
            "animation tab hub did not preserve its public class identity")
        T.truthy(PNC.ChoreographyAnimationTabInternal,
            "animation tab spokes did not receive a shared private contract table")

        for _, method in ipairs({
            "initialise",
            "createChildren",
            "setContext",
            "updateQuery",
            "rebuildFilter",
            "onFilterChanged",
            "refreshTargets",
            "onTargetChanged",
            "getSelectedEntry",
            "refreshCatalog",
            "refreshDetails",
            "onAction",
            "onResponsiveLayout",
        }) do
            T.truthy(type(AnimationTab[method]) == "function",
                "animation tab public method was not installed: " .. method)
        end

        local statuses = {}
        local refreshCount = 0
        local owner = {
            model = model,
            uiScale = 1,
            setEditorStatus = function(_, reason, failed)
                statuses[#statuses + 1] = { reason = reason, failed = failed }
            end,
            refreshViews = function() refreshCount = refreshCount + 1 end,
        }

        local instance = setmetatable({
            addChild = function(self, child)
                self.children = self.children or {}
                self.children[#self.children + 1] = child
            end,
        }, { __index = AnimationTab })
        instance:initialise()
        instance:createChildren()
        instance:setContext(owner, "player")

        T.equal(#instance.list.items, 1,
            "catalog spoke did not project the model entry into the list")
        T.equal(instance:getSelectedEntry(), entry,
            "catalog selection did not retain the selected entry")
        T.equal(instance.visibleCount, 1,
            "catalog spoke did not publish its bounded visible count")
        T.equal(#instance.details.items > 0, true,
            "details spoke did not project selection metadata")

        instance.search:setText("wave")
        T.equal(modelCalls.playerQuery, "wave",
            "search input did not route through the model query contract")

        T.truthy(instance:onAction(instance.loopPreviewButton),
            "loop action did not complete")
        T.truthy(previewState.loop, "loop action did not update client preview state")
        T.equal(statuses[#statuses].reason, "preview_loop_enabled",
            "loop action lost its status signature")

        T.truthy(instance:onAction(instance.previewButton),
            "player preview action did not complete")
        T.equal(clientCalls.previewEntry, entry,
            "player preview action did not route the selected entry")
        T.equal(statuses[#statuses].reason, "preview_started",
            "player preview action lost its status signature")

        T.truthy(instance:onAction(instance.assignButton),
            "assignment action did not complete")
        T.equal(modelCalls.assignedActorID, "actor_1",
            "assignment action did not use the selected scene actor")
        T.equal(statuses[#statuses].reason, "assigned:actor_1",
            "assignment action lost its status signature")
        T.equal(refreshCount, 2,
            "preview and assignment actions did not refresh the parent window")

        T.truthy(instance:onAction(instance.stopPreviewButton),
            "stop preview action did not complete")
        T.truthy(clientCalls.stopped,
            "stop preview action did not route through the client adapter")

        local badEntry = "malformed"
        model.GetPlayerCatalogEntries = function() return { badEntry, entry } end
        instance:refreshCatalog()
        T.equal(#instance.list.items, 1,
            "malformed catalog data was not safely bounded out of the UI list")
    end)

    T.test("choreography_builder", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "client" },
        })

        PNC = {
            Core = {
                Now = function() return 1000 end,
            },
            Choreography = {
                Client = {
                    GetNearbyNPCs = function() return {} end,
                    GetSnapshot = function() return nil end,
                    GetTrace = function() return {} end,
                    GetStatus = function() return "idle", nil end,
                },
            },
        }

        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Choreography/PNC_Choreography_Blueprints.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Choreography/PNC_Choreography_Anchors.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Choreography/PNC_Choreography_Trace.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Choreography/PNC_Choreography.lua"
        )
        T.load(
            "ProjectHoomans",
            "client",
            "PNC/UI/Choreography/PNC_ChoreographyDebugModel.lua"
        )

        local Model = PNC.ChoreographyDebugModel
        local draft = Model.GetDraft()
        T.truthy(draft, "builder did not load the default draft")
        T.falsy(Model.GetSelectedActorID(),
            "builder should open without an implicitly selected actor")
        T.equal(draft.actors.actor_1.kind, nil,
            "default actor-agnostic scene should keep actor 1 kind=nil")
        T.equal(draft.actors.actor_2.kind, nil,
            "default actor-agnostic scene should keep actor 2 kind=nil")

        Model.SetPlayerSource("player")
        Model.SetPlayerQuery("RemoveBush")
        local playerEntry
        for _, entry in ipairs(Model.GetPlayerCatalogEntries()) do
            if entry.action == "RemoveBush" then
                playerEntry = entry
                break
            end
        end
        T.truthy(playerEntry, "player catalog did not expose RemoveBush")

        Model.SetNPCState("bumped")
        Model.SetNPCQuery("PNC_WaveHi")
        local npcEntry
        for _, entry in ipairs(Model.GetNPCCatalogEntries()) do
            if entry.node == "PNC_Anim_WaveHi" and entry.choreographyDirect == true then
                npcEntry = entry
                break
            end
        end
        T.truthy(npcEntry, "NPC catalog did not expose direct PNC_WaveHi")

        local liveNPCs = {
            {
                id = "npc-one",
                name = "NPC One",
                distSq = 1,
                zombie = {},
                record = {},
            },
            {
                id = "npc-two",
                name = "NPC Two",
                distSq = 4,
                zombie = {},
                record = {},
            },
        }
        PNC.Choreography.Client.GetNearbyNPCs = function() return liveNPCs end
        PNC.Choreography.Client.GetLocalPlayer = function()
            return {
                getX = function() return 10 end,
                getY = function() return 10 end,
                getUsername = function() return "Builder" end,
            }
        end
        local boundPlayer, boundPlayerReason = Model.BindLiveActor(
            "actor_1", "__local_player__")
        T.truthy(boundPlayer, "builder could not bind the local player slot: "
            .. tostring(boundPlayerReason))
        local bound, bindReason = Model.BindLiveActor("actor_2", "npc-one")
        T.truthy(bound, "builder could not explicitly bind the first NPC: "
            .. tostring(bindReason))
        T.truthy(Model.AssignAnimation("actor_1", playerEntry),
            "builder could not assign the native player action")
        T.truthy(Model.AssignAnimation("actor_2", npcEntry),
            "builder could not assign the NPC bump route")

        local moved, moveReason = Model.SetActorAnchorOffset("actor_2", 2, 0, 0)
        T.truthy(moved, "builder could not move an anchor: " .. tostring(moveReason))
        T.equal(draft.anchorFrame.anchors.right.right, 2,
            "anchor edit did not update the draft")

        local schemaOK, runtimeReason, normalized = Model.GetValidation()
        T.truthy(schemaOK, "builder draft failed schema validation: " .. tostring(runtimeReason))
        T.falsy(runtimeReason, "default builder choices lost runtime approval")
        local normTrack1 = PNC.Choreography.Blueprints.GetTrack(normalized.beats[1], "actor_1", "local_player")
        local normTrack2 = PNC.Choreography.Blueprints.GetTrack(normalized.beats[1], "actor_2", "nearby_live_npc")
        T.equal(normTrack1 and normTrack1.action,
            "RemoveBush", "normalized player route changed")
        T.equal(normTrack2 and normTrack2.bump,
            "PNC_WaveHi", "normalized NPC route changed")
        local sceneRows = Model.GetActorRows()
        local boundSceneRow
        for _, row in ipairs(sceneRows) do
            if row.id == "actor_2" then boundSceneRow = row break end
        end
        T.truthy(boundSceneRow and boundSceneRow.liveID == "npc-one",
            "scene actor row did not expose its bound live actor ID")
        T.equal(boundSceneRow.liveName, "NPC One",
            "scene actor row did not expose its bound live actor name")
        local flowRows = Model.GetActorRows({
            phase = "playing",
            actors = {
                actor_1 = {
                    state = "moving",
                    movementOwned = true,
                    arrived = false,
                    facing = false,
                    lastReason = "npc_moving",
                },
                actor_2 = {
                    state = "animating",
                    animationOwned = true,
                    arrived = true,
                    facing = true,
                    lastReason = "npc_animation_started",
                },
            },
        })
        local playerFlow
        local npcFlow
        for _, row in ipairs(flowRows) do
            if row.id == "actor_1" then playerFlow = row end
            if row.id == "actor_2" then npcFlow = row end
        end
        T.equal(playerFlow.flow, "Position / moving",
            "actor position flow was not projected into the builder")
        T.equal(npcFlow.flow, "Animation / playing",
            "actor animation flow was not projected into the builder")
        T.truthy(npcFlow.owned,
            "animation ownership was not exposed to the builder")
        T.truthy(playerFlow.controlled and npcFlow.controlled,
            "active Opera snapshot did not expose its control lock")
        local animationTargets = Model.GetAnimationTargetRows("npc")
        local sceneTarget
        local previewTarget
        for _, target in ipairs(animationTargets) do
            if target.key == "scene:actor_2" then sceneTarget = target end
            if target.key == "live:npc-two" then previewTarget = target end
        end
        T.truthy(sceneTarget and string.find(sceneTarget.label, "NPC One", 1, true),
            "NPC animation target did not name the bound scene actor")
        T.truthy(previewTarget and previewTarget.previewOnly == true,
            "unbound live NPC was not exposed as a preview-only target")
        T.truthy(Model.SetAnimationTarget("npc", "live:npc-two"),
            "builder could not select the explicit second NPC preview target")
        T.falsy(Model.GetActorForCatalog("npc"),
            "preview-only NPC target was incorrectly treated as assignable")
        T.equal(Model.GetPreviewTarget("npc").liveID, "npc-two",
            "NPC preview target resolved to the wrong live actor")
        T.truthy(Model.SetAnimationTarget("npc", "scene:actor_2"),
            "builder could not restore the named scene target")
        T.equal(Model.GetActorForCatalog("npc"), "actor_2",
            "named scene target was not restored as the assignment target")
        Model.SelectActor("actor_1")
        T.equal(Model.GetAnimationTarget("player").key, "scene:actor_1",
            "grid actor selection did not target the matching player scene slot")
        Model.SelectLiveActor("npc-two")
        T.falsy(Model.GetSelectedActorID(),
            "free live actor selection retained an implicit scene slot")
        T.equal(Model.GetAnimationTarget("npc").key, "live:npc-two",
            "free live actor selection did not target its preview row")
        local liveRows = Model.GetLiveActorRows(8)
        T.equal(#liveRows, 3, "live actor list did not include player and both NPCs")
        T.equal(liveRows[1].id, "__local_player__",
            "local player was not exposed as a draggable live actor")
        local containerAdded, containerID = Model.AddActorContainer()
        T.truthy(containerAdded, "builder could not add an empty actor container")
        local added, addedID = Model.AddLiveActorToScene(
            "npc-two", 3, 0, 0, containerID)
        T.truthy(added, "builder could not drop a second live NPC on the grid")
        T.equal(Model.GetActorKind(addedID), "nearby_live_npc",
            "dropped live actor did not create an NPC slot")
        T.truthy(Model.AssignAnimation(addedID, npcEntry),
            "builder could not assign an explicit track to the added NPC slot")
        local timelineRows = Model.GetTimelineRows(nil)
        local actorTwoTimeline
        for _, row in ipairs(timelineRows) do
            if row.id == "actor_2" then actorTwoTimeline = row break end
        end
        T.truthy(actorTwoTimeline and actorTwoTimeline.nodes[1],
            "timeline projection did not expose the assigned NPC clip")
        local timelineNodeID = actorTwoTimeline.nodes[1].id
        T.truthy(Model.SetTimelineNodeDuration("actor_2", timelineNodeID, 400),
            "timeline clip duration could not be resized")
        T.truthy(Model.SetTimelineNodeOffset("actor_2", timelineNodeID, 120),
            "timeline clip could not be dragged to a new offset")
        local movedTimeline = Model.GetTimelineRows(nil)
        for _, row in ipairs(movedTimeline) do
            if row.id == "actor_2" then
                T.equal(row.nodes[1].startMs, 120,
                    "timeline drag did not persist the new clip offset")
                T.equal(row.nodes[1].durationMs, 400,
                    "timeline resize did not persist the new clip duration")
            end
        end
        local bindings, bindingReason = Model.GetRuntimeActorBindings()
        T.truthy(bindings, "multi-NPC bindings were not collected: " .. tostring(bindingReason))
        T.equal(bindings.actor_1, "__local_player__", "player binding changed")
        T.equal(bindings.actor_2, "npc-one", "original NPC binding changed")
        T.equal(bindings[addedID], "npc-two", "second NPC binding was not retained")
        Model.SetSelectedNPC("npc-two")
        local preservedBindings = Model.GetRuntimeActorBindings()
        T.equal(preservedBindings.actor_2, "npc-one",
            "NPC selector refresh overwrote the original scene binding")
        T.equal(preservedBindings[addedID], "npc-two",
            "NPC selector refresh lost the second scene binding")

        local removedPlayer, removeReason = Model.RemoveActor("actor_1")
        T.truthy(removedPlayer, "builder could not convert the draft to two NPCs: "
            .. tostring(removeReason))
        T.falsy(Model.GetActorKind("actor_1"), "player slot was not removable")
        local npcOnlySchema, npcOnlyRuntime, npcOnlyDefinition = Model.GetValidation()
        T.truthy(npcOnlySchema, "two-NPC draft failed schema validation: "
            .. tostring(npcOnlyRuntime))
        T.falsy(npcOnlyRuntime, "two-NPC draft was incorrectly runtime-rejected")
        T.equal(npcOnlyDefinition.actors[addedID].kind, "nearby_live_npc",
            "bound dynamic slot did not retain its resolved NPC kind")

        local oldID = Model.GetBlueprintID()
        local duplicated, duplicate = Model.DuplicateBlueprint()
        T.truthy(duplicated, "builder could not duplicate a blueprint")
        T.truthy(duplicate and duplicate.id ~= oldID,
            "duplicate did not receive a new blueprint identity")
        local duplicateID = Model.GetBlueprintID()
        T.truthy(Model.SaveDraft(), "builder could not save duplicated draft")
        T.truthy(Model.ResetDraft(), "builder could not reset duplicated draft")
        T.equal(Model.GetDraft().id, duplicateID,
            "reset returned to the original blueprint baseline")

        local newAccepted, newDraft = Model.CreateNew()
        T.truthy(newAccepted and newDraft, "builder could not create a new scene")
        local firstAdded, firstID = Model.AddLiveActorToScene(
            "npc-two", 3, 0, 0)
        local secondAdded, secondID = Model.AddLiveActorToScene(
            "npc-one", -3, 0, 0)
        T.truthy(firstAdded and secondAdded,
            "new scene could not auto-create actor containers from drops")
        T.truthy(firstID and secondID and firstID ~= secondID,
            "new scene drops did not receive distinct actor containers")
        local newAnchors = newDraft.anchorFrame.anchors
        T.equal(newAnchors[newDraft.actors[firstID].anchor].faceTarget, secondID,
            "first new actor anchor did not face the second actor")
        T.equal(newAnchors[newDraft.actors[secondID].anchor].faceTarget, firstID,
            "second new actor anchor did not face the first actor")
    end)

    T.test("choreography_debug_window_modules", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "client" },
        })

        -- Load the window hub against the smallest deterministic engine surface. The
        -- individual tabs and model are contract dependencies here; their behavior
        -- is covered by their own smoke suites.
        for _, moduleName in ipairs({
            "ISUI/ISTabPanel",
            "ISUI/ISComboBox",
            "PsychopatzCore/UI/PsychopatzUI",
            "PNC/Choreography/PNC_Choreography_Client",
            "PNC/UI/Choreography/PNC_ChoreographyDebugModel",
            "PNC/UI/Choreography/PNC_ChoreographyLayoutTab",
            "PNC/UI/Choreography/PNC_ChoreographyAnimationTab",
            "PNC/UI/Choreography/PNC_ChoreographyBeatsTab",
            "PNC/UI/Choreography/PNC_ChoreographyTriggersTab",
            "PNC/UI/Choreography/PNC_ChoreographyTraceTab",
        }) do
            package.loaded[moduleName] = true
        end

        PsychopatzWindow = {
            derive = function(_, name)
                local class = { Type = name }
                class.__index = class
                return class
            end,
            initialise = function() end,
            createChildren = function() end,
            prerender = function() end,
            render = function() end,
        }
        local function widget()
            return {
                initialise = function() end,
                instantiate = function() end,
                setContext = function() end,
                setVisible = function() end,
                setTitle = function() end,
            }
        end

        local function tabClass()
            return {
                new = function() return widget() end,
            }
        end

        ISTabPanel = {
            new = function()
                local panel = widget()
                panel.tabHeight = 0
                panel.views = {}
                panel.addView = function(self, name, view)
                    self.views[#self.views + 1] = { name = name, view = view }
                end
                return panel
            end,
        }
        ISComboBox = {
            new = function() return widget() end,
        }
        ISPNCChoreographyLayoutTab = tabClass()
        ISPNCChoreographyAnimationTab = tabClass()
        ISPNCChoreographyBeatsTab = tabClass()
        ISPNCChoreographyTriggersTab = tabClass()
        ISPNCChoreographyTraceTab = tabClass()

        PsychopatzCore = {
            UI = {
                Layout = {
                    Pixels = function(value) return value end,
                    SetBounds = function() end,
                    Ellipsize = function(value) return value end,
                },
                ButtonCallback = function(callback) return callback end,
                CreateButton = function(_, options)
                    local button = widget()
                    button.internal = options.id
                    return button
                end,
                NewWindow = function() return widget() end,
            },
        }
        PNC = {
            Client = {
                CanUseDebug = function() return false end,
            },
            Choreography = {
                Client = {},
            },
            ChoreographyDebugModel = {
                State = {},
            },
            Translation = {
                GetKey = function(key) return key end,
            },
        }

        local WindowAPI = T.load(
            "ProjectHoomans",
            "client",
            "PNC/UI/Choreography/PNC_ChoreographyDebugWindow.lua"
        )
        local Class = ISPNCChoreographyDebugWindow

        T.equal(WindowAPI, PNC.ChoreographyDebugWindow,
            "debug window hub did not preserve namespace identity")
        T.truthy(type(WindowAPI.Open) == "function",
            "debug window public Open API was not preserved")
        T.truthy(WindowAPI.Internal and WindowAPI.Internal.createTabs,
            "debug window tab contract was not installed")
        T.truthy(type(WindowAPI.Internal.tr) == "function"
            and WindowAPI.Internal.TEXT_TITLE
            and WindowAPI.Internal.TEXT_DESCRIPTION
            and WindowAPI.Internal.TEXT_NO_ACTOR,
            "debug window presentation contracts were not installed")
        T.equal(WindowAPI.Internal.Model, PNC.ChoreographyDebugModel,
            "debug window did not retain model ownership")
        T.equal(WindowAPI.Internal.Client, PNC.Choreography.Client,
            "debug window did not retain client adapter ownership")

        for _, method in ipairs({
            "initialise",
            "createChildren",
            "onResponsiveLayout",
            "refreshBlueprints",
            "refreshAnimationTabs",
            "refreshActorSlots",
            "refreshViews",
            "setEditorStatus",
            "clearEditorStatus",
            "onBlueprintChanged",
            "onActorChanged",
            "onTopAction",
            "prepareRuntime",
            "setPreflightBlockedStatus",
            "syncPreflightStatus",
            "checkRuntimeReadiness",
            "requestPlacementPreview",
            "onControl",
            "prerender",
            "render",
            "close",
        }) do
            T.truthy(type(Class[method]) == "function",
                "debug window method was not installed: " .. method)
        end

        local window = setmetatable({
            addChild = function() end,
            requestResponsiveLayout = function() end,
        }, { __index = Class })
        window:createChildren()
        T.equal(#window.topButtons, 6,
            "debug window lifecycle did not create the top action controls")
        T.equal(#window.controls, 6,
            "debug window lifecycle did not create the runtime controls")
        T.equal(#window.tabPanel.views, 6,
            "debug window tab spoke did not create all tabs")
        T.equal(#window.tabDefinitions, 6,
            "debug window tab definitions were not preserved")

        local instance = setmetatable({}, { __index = Class })
        instance:setEditorStatus("contract_failure", true)
        T.equal(instance.editorStatus, "contract_failure",
            "debug window status setter lost its public state")
        T.equal(PNC.ChoreographyDebugModel.State.editorError, "contract_failure",
            "debug window status setter lost model error ownership")
        instance:clearEditorStatus()
        T.falsy(instance.editorStatus, "debug window status was not cleared")
        T.falsy(PNC.ChoreographyDebugModel.State.editorError,
            "model error state was not cleared")

        T.equal(WindowAPI.Open(), nil,
            "debug window opened without the existing debug-authority check")
    end)

    T.test("choreography_drafts_modules", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "client" },
        })

        PNC = {
            Core = {
                Now = function() return 1000 end,
            },
            Choreography = {
                Client = {
                    GetNearbyNPCs = function() return {} end,
                    GetSnapshot = function() return nil end,
                    GetTrace = function() return {} end,
                    GetStatus = function() return "idle", nil end,
                },
            },
        }

        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Choreography/PNC_Choreography_Blueprints.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Choreography/PNC_Choreography_Anchors.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Choreography/PNC_Choreography_Trace.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Choreography/PNC_Choreography.lua"
        )
        T.load(
            "ProjectHoomans",
            "client",
            "PNC/UI/Choreography/PNC_ChoreographyDebugModel.lua"
        )

        local Model = PNC.ChoreographyDebugModel
        T.truthy(Model.GetBlueprints and Model.SetBlueprintID
            and Model.CreateNew and Model.DuplicateBlueprint,
            "draft catalog and creation spokes were not attached")
        T.truthy(Model.SaveDraft and Model.ResetDraft and Model.GetValidation,
            "draft persistence and validation spokes were not attached")
        T.truthy(Model.ClearActorBindings,
            "draft catalog spoke did not preserve binding cleanup")

        local initialID = Model.GetBlueprintID()
        local initialSerial = Model.GetChangeSerial()
        local accepted, reason = Model.SetBlueprintID("")
        T.falsy(accepted, "empty blueprint selection was accepted")
        T.equal(reason, "blueprint_not_found",
            "empty blueprint selection returned an unstable reason")
        T.equal(Model.GetChangeSerial(), initialSerial,
            "rejected selection changed editor state")

        local created, draft = Model.CreateNew()
        T.truthy(created and draft, "new draft construction failed")
        local newID = Model.GetBlueprintID()
        T.equal(newID, draft.id, "new draft was not selected")
        T.truthy(Model.IsDirty(newID), "new draft was not marked dirty")

        local schemaOK, schemaReason = Model.GetValidation()
        T.falsy(schemaOK, "empty new draft passed schema validation")
        T.equal(schemaReason, "at_least_two_actors_required",
            "empty new draft returned the wrong schema reason")

        Model.State.actorBindings[newID] = { actor_1 = "npc-one" }
        Model.State.selectedActorID = "actor_1"
        Model.State.selectedNPCID = "npc-one"
        Model.State.pendingLiveActorID = "npc-one"
        Model.State.animationTargets = { npc = "live:npc-one" }
        Model.ClearActorBindings()
        local hasBinding = false
        for _ in pairs(Model.State.actorBindings[newID]) do hasBinding = true end
        T.falsy(hasBinding, "binding cleanup retained stale actor bindings")
        T.falsy(Model.State.selectedActorID,
            "binding cleanup retained a stale actor selection")
        T.falsy(Model.State.selectedNPCID,
            "binding cleanup retained a stale NPC selection")
        T.falsy(Model.State.pendingLiveActorID,
            "binding cleanup retained a pending live actor")

        local duplicateAccepted, duplicate = Model.DuplicateBlueprint()
        T.truthy(duplicateAccepted and duplicate, "draft duplication failed")
        T.equal(Model.GetBlueprintID(), newID .. "_copy",
            "duplicate did not use the stable copy suffix")

        T.truthy(Model.SetBlueprintID(newID),
            "created draft could not be reselected")
        local collisionAccepted, collision = Model.DuplicateBlueprint()
        T.truthy(collisionAccepted and collision, "duplicate collision handling failed")
        T.equal(Model.GetBlueprintID(), newID .. "_copy2",
            "duplicate collision did not advance its bounded suffix")

        local saved, saveReason = Model.SaveDraft()
        T.falsy(saved, "invalid duplicate was saved")
        T.equal(saveReason, "at_least_two_actors_required",
            "invalid save returned the wrong schema reason")
        T.equal(Model.State.editorError, "at_least_two_actors_required",
            "invalid save did not expose its editor error")

        T.truthy(Model.SetBlueprintID(initialID),
            "original blueprint could not be restored")
        local original = Model.GetDraft()
        T.truthy(original, "original blueprint draft was not available")
        original.description = "saved description"
        Model.Internal.markChanged()
        local savedOriginal, savedDraft = Model.SaveDraft()
        T.truthy(savedOriginal and savedDraft, "valid draft save failed")
        T.falsy(Model.IsDirty(initialID), "saved draft remained dirty")
        original.description = "unsaved description"
        Model.Internal.markChanged()
        T.truthy(Model.ResetDraft(), "saved draft reset failed")
        T.equal(Model.GetDraft().description, "saved description",
            "reset did not restore the saved draft baseline")
    end)

    T.test("choreography_layout_failure", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "client" },
        })

        PNC = {
            Core = {
                Now = function() return 1000 end,
            },
            Choreography = {
                Client = {
                    GetNearbyNPCs = function() return {} end,
                    GetSnapshot = function() return nil end,
                    GetTrace = function() return {} end,
                    GetStatus = function() return "idle", nil end,
                },
            },
        }

        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Choreography/PNC_Choreography_Blueprints.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Choreography/PNC_Choreography_Anchors.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Choreography/PNC_Choreography_Trace.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Choreography/PNC_Choreography.lua"
        )
        T.load(
            "ProjectHoomans",
            "client",
            "PNC/UI/Choreography/PNC_ChoreographyDebugModel.lua"
        )

        local Model = PNC.ChoreographyDebugModel
        local draft = Model.GetDraft()
        local definition = draft and draft.actors and draft.actors.actor_2
        local anchor = definition and draft.anchorFrame
            and draft.anchorFrame.anchors[definition.anchor] or nil
        T.truthy(anchor, "failure test could not resolve the NPC anchor")

        local freeLiveNPC = {
            id = "npc-bind-failure",
            name = "NPC Bind Failure",
            distSq = 1,
            zombie = {},
            record = {},
        }
        PNC.Choreography.Client.GetNearbyNPCs = function()
            return { freeLiveNPC }
        end

        local targetRight
        for candidate = -8, 8 do
            if not Model.GetActorAtOffset(candidate, anchor.forward) then
                targetRight = candidate
                break
            end
        end
        T.truthy(targetRight ~= nil,
            "failure test could not find a free anchor coordinate")

        local oldRight = anchor.right
        local oldForward = anchor.forward
        local oldZ = anchor.z
        local beforeSerial = Model.GetChangeSerial()
        local originalBind = Model.BindLiveActor
        Model.BindLiveActor = function()
            return false, "simulated_bind_failure"
        end
        local accepted, reason = Model.AddLiveActorToScene(
            freeLiveNPC.id,
            targetRight,
            anchor.forward,
            anchor.z,
            "actor_2"
        )
        Model.BindLiveActor = originalBind

        T.falsy(accepted, "a rejected bind was reported as accepted")
        T.equal(reason, "simulated_bind_failure",
            "the bind failure reason was not preserved")
        T.equal(anchor.right, oldRight,
            "a failed bind left the actor anchor partially moved")
        T.equal(anchor.forward, oldForward,
            "a failed bind changed the actor forward offset")
        T.equal(anchor.z, oldZ,
            "a failed bind changed the actor height offset")
        T.falsy(Model.GetActorBinding("actor_2"),
            "a failed bind left a scene binding behind")
        T.equal(Model.GetChangeSerial(), beforeSerial,
            "a failed bind changed the draft serial")
    end)

    T.test("choreography_layout_tab_modules", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "client" },
        })

        -- The layout tab is a Project Zomboid UI module.  Keep this contract test
        -- deterministic by supplying only the engine surfaces needed while loading
        -- the hub and its spokes.
        package.loaded["ISUI/ISPanel"] = true
        package.loaded["PsychopatzCore/UI/PsychopatzUI"] = true
        package.loaded["PNC/UI/Choreography/PNC_ChoreographyAnchorGrid"] = true

        ISPanel = {
            derive = function(_, name)
                local class = { Type = name }
                class.__index = class
                return class
            end,
            initialise = function() end,
            createChildren = function() end,
            render = function() end,
        }
        PsychopatzCore = {
            UI = {
                Layout = {
                    Pixels = function(value) return value end,
                    SetBounds = function(widget, x, y, width, height)
                        if not widget then return end
                        widget.bounds = {
                            x = x,
                            y = y,
                            width = width,
                            height = height,
                        }
                    end,
                },
                AddKeyValue = function() end,
            },
        }
        ISPNCChoreographyAnchorGrid = {}

        PNC = {}
        local LayoutTab = T.load(
            "ProjectHoomans",
            "client",
            "PNC/UI/Choreography/PNC_ChoreographyLayoutTab.lua"
        )

        T.equal(LayoutTab, ISPNCChoreographyLayoutTab,
            "layout tab hub did not preserve its public class identity")
        T.truthy(ISPNCChoreographyTimelinePanel,
            "layout tab did not load the animation flow panel")
        T.truthy(type(ISPNCChoreographyTimelinePanel.render) == "function"
            and type(ISPNCChoreographyTimelinePanel.onMouseDown) == "function",
            "animation flow panel did not install its interaction contract")
        T.truthy(PNC.ChoreographyLayoutTabInternal,
            "layout tab spokes did not receive a shared private contract table")
        T.truthy(type(PNC.ChoreographyLayoutTabInternal.resizeRows) == "function"
            and type(PNC.ChoreographyLayoutTabInternal.drawActorRow) == "function"
            and type(PNC.ChoreographyLayoutTabInternal.drawLiveRow) == "function",
            "layout presentation row contracts were not installed")
        T.truthy(type(PNC.ChoreographyLayoutTabInternal.setLivePointerFromEvent)
            == "function"
            and type(PNC.ChoreographyLayoutTabInternal.updateLiveDropPreview)
            == "function"
            and type(PNC.ChoreographyLayoutTabInternal.finishLiveDrag)
            == "function",
            "live drag spokes did not install their private contracts")
        T.truthy(type(PNC.ChoreographyLayoutTabInternal.applyStackedLayout)
            == "function"
            and type(PNC.ChoreographyLayoutTabInternal.applyWideLayout)
            == "function",
            "responsive geometry spokes did not install their private contracts")

        local methods = {
            "initialise",
            "createChildren",
            "setContext",
            "refresh",
            "onAction",
            "render",
            "onResponsiveLayout",
            "setLivePointerFromEvent",
            "updateLiveDropPreview",
            "updateLiveDrag",
            "finishLiveDrag",
        }
        for _, method in ipairs(methods) do
            T.truthy(type(LayoutTab[method]) == "function",
                "layout tab public method was not installed: " .. method)
        end

        local dimensions = { width = 640, height = 600 }
        local function responsiveWidget()
            return { items = {} }
        end
        local responsive = setmetatable({
            ownerWindow = { uiScale = 1 },
            actorList = responsiveWidget(),
            liveList = responsiveWidget(),
            details = responsiveWidget(),
            grid = responsiveWidget(),
            addButton = responsiveWidget(),
            removeButton = responsiveWidget(),
            getWidth = function() return dimensions.width end,
            getHeight = function() return dimensions.height end,
        }, { __index = LayoutTab })

        responsive:onResponsiveLayout()
        T.truthy(responsive.stackedLayout,
            "narrow responsive layout did not select stacked geometry")
        T.equal(responsive.actorList.bounds.x, 8,
            "stacked layout did not preserve the scaled left padding")
        T.truthy(responsive.grid.bounds.height >= 100,
            "stacked layout did not enforce the minimum grid height")

        dimensions.width = 1000
        responsive:onResponsiveLayout()
        T.falsy(responsive.stackedLayout,
            "wide responsive layout incorrectly selected stacked geometry")
        T.truthy(responsive.grid.bounds.x > responsive.actorList.bounds.x,
            "wide layout did not place the grid after the actor column")
        T.truthy(responsive.details.bounds.x > responsive.grid.bounds.x,
            "wide layout did not place details after the grid")

        local status
        local captureState
        local instance = setmetatable({
            liveDragPending = true,
            liveDragging = true,
            liveDragActorID = "npc-malformed-drop",
            liveList = {
                setCapture = function(_, value)
                    captureState = value
                end,
            },
            ownerWindow = {
                setEditorStatus = function(_, reason, failed)
                    status = { reason = reason, failed = failed }
                end,
                refreshViews = function() end,
            },
        }, { __index = LayoutTab })

        T.truthy(instance:finishLiveDrag(nil, nil, nil),
            "malformed live drop did not terminate cleanly")
        T.equal(status.reason, "live_actor_drop_outside_grid",
            "malformed live drop did not expose the stable failure reason")
        T.truthy(status.failed, "malformed live drop was not marked as failed")
        T.falsy(instance.liveDragPending,
            "malformed live drop left drag state pending")
        T.falsy(captureState, "malformed live drop did not release list capture")

        local unavailableStatus
        local unavailable = setmetatable({
            liveDragPending = true,
            liveDragging = true,
            liveDragActorID = "npc-missing-model",
            liveList = {
                setCapture = function() end,
                getAbsoluteX = function() return 100 end,
                getAbsoluteY = function() return 200 end,
            },
            grid = {
                getAbsoluteX = function() return 100 end,
                getAbsoluteY = function() return 200 end,
                containsGraphPoint = function() return true end,
                cellAt = function() return 1, 1 end,
            },
            ownerWindow = {
                setEditorStatus = function(_, reason, failed)
                    unavailableStatus = { reason = reason, failed = failed }
                end,
            },
        }, { __index = LayoutTab })

        T.truthy(unavailable:finishLiveDrag(unavailable.liveList, 10, 10),
            "missing model drop did not terminate cleanly")
        T.equal(unavailableStatus.reason, "live_actor_model_unavailable",
            "missing model drop did not expose a bounded failure reason")
        T.truthy(unavailableStatus.failed,
            "missing model drop was not marked as failed")

        local routed
        local validStatus
        local valid = setmetatable({
            liveDragPending = true,
            liveDragging = true,
            liveDragActorID = "npc-valid-drop",
            liveList = {
                setCapture = function() end,
                getAbsoluteX = function() return 100 end,
                getAbsoluteY = function() return 200 end,
            },
            grid = {
                getAbsoluteX = function() return 100 end,
                getAbsoluteY = function() return 200 end,
                containsGraphPoint = function(_, x, y)
                    return x >= 0 and y >= 0 and x < 100 and y < 100
                end,
                cellAt = function() return 2, 3 end,
            },
            model = {
                GetActorAtOffset = function() return nil end,
                GetSelectedActorID = function() return "actor-selected" end,
                AddLiveActorToScene = function(actorID, right, forward, z, targetID)
                    routed = {
                        actorID = actorID,
                        right = right,
                        forward = forward,
                        z = z,
                        targetID = targetID,
                    }
                    return true, "live_actor_added_to_scene"
                end,
            },
            ownerWindow = {
                setEditorStatus = function(_, reason, failed)
                    validStatus = { reason = reason, failed = failed }
                end,
                refreshViews = function() end,
            },
        }, { __index = LayoutTab })

        T.truthy(valid:finishLiveDrag(valid.liveList, 10, 10),
            "valid live drop did not complete")
        T.equal(routed.actorID, "npc-valid-drop",
            "valid live drop did not route its actor identifier")
        T.equal(routed.right, 2, "valid live drop lost its right offset")
        T.equal(routed.forward, 3, "valid live drop lost its forward offset")
        T.falsy(routed.targetID,
            "empty-tile live drop should use automatic slot assignment")
        T.equal(validStatus.reason, "live_actor_added_to_scene",
            "valid live drop did not preserve success status")
        T.falsy(validStatus.failed, "valid live drop was marked as failed")
    end)

    T.test("choreography_model_modules", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "client" },
        })

        PNC = {
            Core = {
                Now = function() return 1000 end,
            },
            Choreography = {
                Client = {
                    GetNearbyNPCs = function() return {} end,
                    GetSnapshot = function() return nil end,
                    GetTrace = function() return {} end,
                    GetStatus = function() return "idle", nil end,
                },
            },
        }

        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Choreography/PNC_Choreography_Blueprints.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Choreography/PNC_Choreography_Anchors.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Choreography/PNC_Choreography_Trace.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Choreography/PNC_Choreography.lua"
        )
        T.load(
            "ProjectHoomans",
            "client",
            "PNC/UI/Choreography/PNC_ChoreographyDebugModel.lua"
        )

        local Model = PNC.ChoreographyDebugModel
        T.equal(Model, PNC.ChoreographyDebugModel,
            "debug model entry did not preserve namespace identity")
        T.truthy(Model.Internal and Model.Internal.State,
            "state provider was not loaded through the entry hub")
        T.truthy(Model.Internal.currentDraft and Model.Internal.touch,
            "shared state contracts were not installed")
        T.truthy(Model.Internal.actorDefinition and Model.Internal.actorBinding
            and Model.Internal.findLiveActorRow,
            "live actor contract provider was not loaded")
        T.truthy(Model.GetDraft(), "draft provider was not loaded")
        T.truthy(Model.GetNearbyNPCs and Model.GetActorDiscoveryRadius,
            "live actor discovery provider was not loaded")
        T.truthy(Model.GetLiveActorRows, "live actor provider was not loaded")
        T.truthy(Model.BindLiveActor and Model.UnbindLiveActor,
            "live actor binding provider was not loaded")
        T.truthy(Model.SelectLiveActor and Model.GetSelectedNPCID,
            "live actor selection provider was not loaded")
        T.truthy(Model.GetActorRows and Model.GetGridActors
            and Model.GetGridPreview and Model.GetActorAtOffset,
            "layout projection provider was not loaded")
        T.truthy(Model.SetActorAnchorOffset,
            "layout anchor provider was not loaded")
        T.truthy(Model.Internal.validateAnchorOffset
            and Model.Internal.commitAnchorOffset,
            "layout anchor contracts were not installed")
        T.truthy(Model.AddActorContainer and Model.RemoveActor,
            "layout actor-slot provider was not loaded")
        T.truthy(Model.AddLiveActorToScene,
            "layout live-placement provider was not loaded")
        T.truthy(Model.GetBeatRows, "beat provider was not loaded")
        T.truthy(Model.Internal.trackForBeat and Model.Internal.beatTrackSummary
            and Model.Internal.ensureTracks and Model.Internal.uniqueID
            and Model.Internal.beatAt,
            "beat shared contracts were not installed before downstream spokes")
        T.truthy(Model.GetPlayerCatalogEntries,
            "catalog provider was not loaded")
        T.truthy(Model.GetPlayerSource and Model.SetPlayerSource
            and Model.GetNPCState and Model.SetNPCState
            and Model.Internal.entryID and Model.Internal.bumpType
            and Model.Internal.directNPCEntry,
            "catalog state and authority contracts were not loaded")
        T.truthy(Model.GetAnimationTargetRows,
            "animation target provider was not loaded")
        T.truthy(Model.GetAnimationTarget and Model.SetAnimationTarget
            and Model.GetPreviewTarget and Model.GetActorForCatalog,
            "animation target selection spokes were not loaded")
        T.truthy(Model.AssignAnimation,
            "animation assignment provider was not loaded")

        local before = Model.GetChangeSerial()
        local accepted, reason = Model.SetBlueprintID("missing.debug.blueprint")
        T.falsy(accepted, "missing blueprint was accepted")
        T.equal(reason, "blueprint_not_found",
            "missing blueprint returned an unstable reason")
        T.equal(Model.GetChangeSerial(), before,
            "rejected blueprint selection changed editor state")

        local beatRows = Model.GetBeatRows()
        T.truthy(beatRows[1] and beatRows[1].summary,
            "beat catalog did not project the selected draft")
        local invalidDuration, durationReason = Model.SetBeatDuration(99)
        T.falsy(invalidDuration, "invalid beat duration was accepted")
        T.equal(durationReason, "duration_must_be_100_to_10000_ms",
            "invalid beat duration returned an unstable reason")
        T.truthy(Model.SetBeatDuration(1000),
            "valid beat duration was rejected")
        T.truthy(Model.AddBeat(), "beat insertion failed")
        T.truthy(Model.DuplicateBeat(), "beat duplication alias failed")
        T.falsy(Model.MoveBeat(1), "out-of-range beat move was accepted")
        T.equal(Model.MoveBeat(-1), true, "valid beat move failed")
        T.truthy(Model.RemoveBeat(), "beat removal failed")
        local invalidBeat, invalidBeatReason = Model.SelectBeat(999)
        T.falsy(invalidBeat, "missing beat selection was accepted")
        T.equal(invalidBeatReason, "beat_not_found",
            "missing beat selection returned an unstable reason")
        T.truthy(Model.RemoveBeat(), "last removable beat could not be removed")
        local lastBeat, lastBeatReason = Model.RemoveBeat()
        T.falsy(lastBeat, "last beat removal violated the minimum invariant")
        T.equal(lastBeatReason, "at_least_one_beat_required",
            "last beat removal returned an unstable reason")
    end)

    T.test("choreography_multi_actor", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "server" },
        })

        local clock = 1000
        local sent = {}
        local player
        local npcA
        local npcB
        local recordA
        local recordB

        PNC = {
            Core = {
                Now = function() return clock end,
            },
            Const = {
                MODULE = "ProjectHoomans",
                CMD_CHOREOGRAPHY_REQUEST = "ChoreographyRequest",
                CMD_CHOREOGRAPHY_STATE = "ChoreographyState",
                CMD_CHOREOGRAPHY_TRACE = "ChoreographyTrace",
            },
            Registry = {},
            ServerCommandRouter = {
                CanUseDebug = function() return true end,
                Register = function() return true end,
            },
            BehaviorMoveIntent = {
                RequestMove = function(targetRecord, x, y, z, _, _, reason)
                    targetRecord.runtime = targetRecord.runtime or {}
                    targetRecord.runtime.moveIntent = {
                        kind = "move",
                        x = x,
                        y = y,
                        z = z,
                        reason = reason,
                    }
                    return true, "requested"
                end,
                Hold = function(targetRecord, reason)
                    targetRecord.runtime.moveIntent = {
                        kind = "hold",
                        reason = reason,
                    }
                    return true
                end,
            },
            Animation = {
                PlayBump = function(targetBody, _, bumpType)
                    local modData = targetBody:getModData()
                    modData.PNC_BumpRequestedType = bumpType
                    targetBody.bumpFinished = true
                    return true, "started"
                end,
                ResolveBumpType = function(value) return value end,
                IsBumpActionActive = function() return false end,
                MaintainBump = function() return true, "maintained" end,
                FinishBump = function() return true end,
            },
            Choreography = {},
        }

        Events = {
            OnTick = { Add = function(callback) Events.tick = callback end },
        }

        function isServer() return true end

        function sendServerCommand(target, module, command, payload)
            sent[#sent + 1] = {
                target = target,
                module = module,
                command = command,
                payload = payload,
            }
        end

        local function actor(x, y, forwardX, forwardY)
            local value = {
                x = x,
                y = y,
                z = 0,
                forwardX = forwardX,
                forwardY = forwardY,
                modData = {},
                bumpFinished = false,
            }
            function value:getX() return self.x end
            function value:getY() return self.y end
            function value:getZ() return self.z end
            function value:getForwardDirectionX() return self.forwardX end
            function value:getForwardDirectionY() return self.forwardY end
            function value:getModData() return self.modData end
            function value:getVariableBoolean(name)
                return name == "BumpAnimFinished" and self.bumpFinished == true
            end
            function value:isDead() return false end
            function value:getVehicle() return nil end
            function value:isSeatedInVehicle() return false end
            function value:faceLocation(targetX, targetY)
                local dx = targetX - self.x
                local dy = targetY - self.y
                if math.abs(dx) >= math.abs(dy) then
                    self.forwardX = dx >= 0 and 1 or -1
                    self.forwardY = 0
                else
                    self.forwardX = 0
                    self.forwardY = dy >= 0 and 1 or -1
                end
            end
            return value
        end

        player = actor(100.5, 200.5, 0, 1)
        function player:getUsername() return "PuppetTester" end
        function player:getOnlineID() return 99 end

        npcA = actor(100.5, 200.5, 0, 1)
        npcB = actor(100.5, 200.5, 0, 1)
        recordA = { id = "npc-a", runtime = {} }
        recordB = { id = "npc-b", runtime = {} }

        PNC.Registry.Get = function(id)
            id = tostring(id)
            if id == "npc-a" then return recordA end
            if id == "npc-b" then return recordB end
            return nil
        end
        PNC.Registry.GetLiveZombie = function(id)
            id = tostring(id)
            if id == "npc-a" then return npcA end
            if id == "npc-b" then return npcB end
            return nil
        end

        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Choreography/PNC_Choreography_Blueprints.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Choreography/PNC_Choreography_Anchors.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Choreography/PNC_Choreography_Trace.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Choreography/PNC_Choreography.lua"
        )

        local Opera = PNC.Choreography
        local registered, blueprint = Opera.Blueprints.Register("rumors.dual_npc", {
            id = "rumors.dual_npc",
            version = 1,
            actors = {
                npc_a = { kind = "nearby_live_npc", anchor = "left" },
                npc_b = { kind = "nearby_live_npc", anchor = "right" },
            },
            anchorFrame = {
                tolerance = 0.75,
                anchors = {
                    left = {
                        right = -1,
                        forward = 0,
                        z = 0,
                        faceTarget = "npc_b",
                    },
                    right = {
                        right = 1,
                        forward = 0,
                        z = 0,
                        faceTarget = "npc_a",
                    },
                },
            },
            beats = {
                {
                    id = "exchange",
                    durationMs = 900,
                    tracks = {
                        npc_a = {
                            bump = "PNC_WaveHi",
                            animation = "Bob_EmoteWaveHi",
                            nonCombat = true,
                        },
                        npc_b = {
                            bump = "PNC_WaveHi",
                            animation = "Bob_EmoteWaveHi",
                            nonCombat = true,
                        },
                    },
                },
            },
            playback = { defaultMode = "once", allowLoop = true, gapMs = 0 },
        })
        T.truthy(registered, "two-NPC blueprint could not be registered")
        T.truthy(blueprint, "two-NPC blueprint normalization returned no value")
        T.equal(blueprint.beats[1].tracks.npc_a.bump, "PNC_WaveHi",
            "first NPC track was not normalized")
        T.equal(blueprint.beats[1].tracks.npc_b.bump, "PNC_WaveHi",
            "second NPC track was not normalized")
        T.truthy(Opera.Blueprints.ValidateRuntime(blueprint),
            "two-NPC blueprint failed the runtime policy")

        local timelineRegistered, timelineBlueprint =
            Opera.Blueprints.Register("rumors.timeline_npc", {
                id = "rumors.timeline_npc",
                version = 1,
                actors = {
                    npc_a = { kind = "nearby_live_npc", anchor = "left" },
                    npc_b = { kind = "nearby_live_npc", anchor = "right" },
                },
                anchorFrame = {
                    tolerance = 0.75,
                    anchors = {
                        left = {
                            right = -1, forward = 0, z = 0, faceTarget = "npc_b",
                        },
                        right = {
                            right = 1, forward = 0, z = 0, faceTarget = "npc_a",
                        },
                    },
                },
                beats = {
                    {
                        id = "timeline_exchange",
                        durationMs = 900,
                        tracks = {
                            npc_a = {
                                bump = "PNC_WaveHi",
                                animation = "Bob_EmoteWaveHi",
                                nonCombat = true,
                                timeline = {
                                    {
                                        id = "pause",
                                        type = "delay",
                                        startMs = 0,
                                        durationMs = 200,
                                    },
                                    {
                                        id = "wave",
                                        type = "animation",
                                        startMs = 200,
                                        durationMs = 400,
                                        track = {
                                            bump = "PNC_WaveHi",
                                            animation = "Bob_EmoteWaveHi",
                                            nonCombat = true,
                                        },
                                    },
                                },
                            },
                            npc_b = {
                                bump = "PNC_WaveHi",
                                animation = "Bob_EmoteWaveHi",
                                nonCombat = true,
                            },
                        },
                    },
                },
                playback = { defaultMode = "once", allowLoop = false, gapMs = 0 },
            })
        T.truthy(timelineRegistered and timelineBlueprint,
            "timeline blueprint could not be normalized")
        local timelineNodes = Opera.Blueprints.GetTimeline(
            timelineBlueprint.beats[1],
            "npc_a",
            "nearby_live_npc"
        )
        T.equal(timelineNodes[1].type, "delay",
            "timeline delay node was not preserved by normalization")
        T.equal(timelineNodes[2].track.bump, "PNC_WaveHi",
            "timeline animation node did not normalize its track")
        local groupedRegistered, groupedReason = Opera.Blueprints.Register(
            "rumors.grouped_timeline",
            {
                id = "rumors.grouped_timeline",
                version = 1,
                actors = {
                    npc_a = { kind = "nearby_live_npc", anchor = "left" },
                    npc_b = { kind = "nearby_live_npc", anchor = "right" },
                },
                anchorFrame = {
                    anchors = {
                        left = { right = -1, forward = 0, z = 0, faceTarget = "npc_b" },
                        right = { right = 1, forward = 0, z = 0, faceTarget = "npc_a" },
                    },
                },
                beats = {
                    {
                        id = "grouped",
                        durationMs = 900,
                        tracks = {
                            npc_a = {
                                bump = "PNC_WaveHi",
                                animation = "Bob_EmoteWaveHi",
                                timeline = {
                                    {
                                        id = "sequence",
                                        type = "sequence",
                                        children = {},
                                    },
                                },
                            },
                            npc_b = {
                                bump = "PNC_WaveHi",
                                animation = "Bob_EmoteWaveHi",
                            },
                        },
                    },
                },
            }
        )
        T.falsy(groupedRegistered,
            "unsupported timeline groups were accepted without a runtime compiler")
        T.contains(groupedReason, "timeline_group_requires_compiler",
            "unsupported timeline group did not expose its bounded failure reason")

        T.load(
            "ProjectHoomans",
            "server",
            "PNC/Choreography/PNC_Choreography_NPCMovementAdapter.lua"
        )
        T.load(
            "ProjectHoomans",
            "server",
            "PNC/Choreography/PNC_Choreography_NPCAnimationAdapter.lua"
        )
        T.load(
            "ProjectHoomans",
            "server",
            "PNC/Choreography/PNC_Choreography_Authority.lua"
        )

        local Authority = Opera.Authority
        local accepted, session = Authority.HandleRequest(player, {
            action = "start",
            blueprintId = "rumors.dual_npc",
            actors = {
                npc_a = "npc-a",
                npc_b = "npc-b",
            },
            loop = false,
        })
        T.truthy(accepted, "authority rejected a valid two-NPC scene")
        T.truthy(session.actors.npc_a and session.actors.npc_b,
            "authority did not create both NPC actor slots")
        T.truthy(recordA.runtime.choreographyLease,
            "first NPC did not receive a session lease")
        T.truthy(recordB.runtime.choreographyLease,
            "second NPC did not receive a session lease")
        T.equal(Authority.ByActor["npc-a"], session,
            "first NPC was not indexed as session-owned")
        T.equal(Authority.ByActor["npc-b"], session,
            "second NPC was not indexed as session-owned")

        npcA.x = session.actors.npc_a.target.worldX
        npcA.y = session.actors.npc_a.target.worldY
        npcB.x = session.actors.npc_b.target.worldX
        npcB.y = session.actors.npc_b.target.worldY
        Authority.PumpSession(session, clock)
        T.equal(session.phase, Opera.Phases.FACING,
            "two-NPC arrival barrier did not advance to facing")

        Authority.PumpSession(session, clock)
        T.equal(session.phase, Opera.Phases.READY,
            "two-NPC facing barrier did not schedule the beat")

        clock = session.beatStartAt + 1
        Authority.PumpSession(session, clock)
        T.equal(session.phase, Opera.Phases.PLAYING,
            "two-NPC beat did not enter playing")
        clock = session.beatStartAt + 1
        Authority.PumpSession(session, clock)
        T.truthy(session.closed, "two-NPC one-shot scene did not close")
        T.equal(Authority.LastSnapshots[session.ownerId].phase,
            Opera.Phases.COMPLETED,
            "two-NPC completed snapshot was not retained")
        T.falsy(recordA.runtime.choreographyLease,
            "first NPC lease was not released")
        T.falsy(recordB.runtime.choreographyLease,
            "second NPC lease was not released")
        T.falsy(Authority.ByActor["npc-a"],
            "first NPC session index was not released")
        T.falsy(Authority.ByActor["npc-b"],
            "second NPC session index was not released")
        T.truthy(#sent > 0, "two-NPC transport emitted no state")

        local timelineAccepted, timelineSession = Authority.HandleRequest(player, {
            action = "start",
            blueprintId = "rumors.timeline_npc",
            actors = {
                npc_a = "npc-a",
                npc_b = "npc-b",
            },
            loop = false,
        })
        T.truthy(timelineAccepted, "authority rejected the timeline blueprint")
        npcA.x = timelineSession.actors.npc_a.target.worldX
        npcA.y = timelineSession.actors.npc_a.target.worldY
        npcB.x = timelineSession.actors.npc_b.target.worldX
        npcB.y = timelineSession.actors.npc_b.target.worldY
        Authority.PumpSession(timelineSession, clock)
        Authority.PumpSession(timelineSession, clock)
        T.equal(timelineSession.phase, Opera.Phases.READY,
            "timeline blueprint did not pass the movement/facing barriers")
        clock = timelineSession.beatStartAt + 1
        Authority.PumpSession(timelineSession, clock)
        Authority.PumpSession(timelineSession, clock)
        T.equal(timelineSession.actors.npc_a.state, "animation_delay",
            "timeline delay did not hold the first NPC animation")
        T.equal(timelineSession.actors.npc_a.timelineNodeID, "pause",
            "timeline delay did not expose its active node")
        clock = timelineSession.beatStartAt + 201
        Authority.PumpSession(timelineSession, clock)
        T.equal(timelineSession.actors.npc_a.timelineNodeID, "wave",
            "timeline cursor did not advance to the NPC animation node")
        T.truthy(timelineSession.closed,
            "timeline NPC scene did not finish after its delayed animation")

        -- The scene-builder blueprint is deliberately kind-neutral. Exercise the
        -- same normalized definition with two NPC bindings so the server cannot
        -- accidentally rely on a fixed player slot while the editor supports the
        -- rumors/NPC-to-NPC use case.
        Opera.Blueprints.Register("social.kiss_test", {
            id = "social.kiss_test",
            version = 2,
            hiddenFromPicker = true,
            actors = {
                actor_1 = { allowedKinds = { "local_player", "nearby_live_npc" }, required = true, anchor = "left", label = "Actor 1" },
                actor_2 = { allowedKinds = { "local_player", "nearby_live_npc" }, required = true, anchor = "right", label = "Actor 2" },
            },
            anchorFrame = {
                origin = "server_player_relative",
                orientation = "player_facing",
                tolerance = 0.75,
                anchors = {
                    left = { right = -1, forward = 0, z = 0, faceTarget = "actor_2" },
                    right = { right = 1, forward = 0, z = 0, faceTarget = "actor_1" },
                },
            },
            beats = {
                {
                    id = "kiss",
                    durationMs = 900,
                    disableCollision = true,
                    synchronization = "arrival_and_start_barrier",
                    tracks = {
                        actor_1 = {
                            byKind = {
                                local_player = { route = "player_action", catalog = "player", entryId = "player.player_native.RemoveBush.RemoveBush", action = "RemoveBush", animation = "Bob_Shove" },
                                nearby_live_npc = { route = "zombie_bump", catalog = "npc", entryId = "npc.bumped.PNC_Anim_WaveHi.PNC_Anim_WaveHi", bump = "PNC_WaveHi", animation = "Bob_EmoteWaveHi", nonCombat = true },
                            },
                        },
                        actor_2 = {
                            byKind = {
                                local_player = { route = "player_action", catalog = "player", entryId = "player.player_native.RemoveBush.RemoveBush", action = "RemoveBush", animation = "Bob_Shove" },
                                nearby_live_npc = { route = "zombie_bump", catalog = "npc", entryId = "npc.bumped.PNC_Anim_WaveHi.PNC_Anim_WaveHi", bump = "PNC_WaveHi", animation = "Bob_EmoteWaveHi", nonCombat = true },
                            },
                        },
                    },
                },
            },
            playback = { defaultMode = "once", allowLoop = true, gapMs = 250 },
        })
        local neutralAccepted, neutralSession = Authority.HandleRequest(player, {
            action = "start",
            blueprintId = "social.kiss_test",
            actors = {
                actor_1 = "npc-a",
                actor_2 = "npc-b",
            },
            loop = false,
        })
        T.truthy(neutralAccepted, "authority rejected a neutral two-NPC scene")
        T.equal(neutralSession.actors.actor_1.kind, "nearby_live_npc",
            "neutral actor 1 did not resolve to the NPC route")
        T.equal(neutralSession.actors.actor_2.kind, "nearby_live_npc",
            "neutral actor 2 did not resolve to the NPC route")
        npcA.x = neutralSession.actors.actor_1.target.worldX
        npcA.y = neutralSession.actors.actor_1.target.worldY
        npcB.x = neutralSession.actors.actor_2.target.worldX
        npcB.y = neutralSession.actors.actor_2.target.worldY
        Authority.PumpSession(neutralSession, clock)
        T.equal(neutralSession.phase, Opera.Phases.FACING,
            "neutral two-NPC scene did not pass the arrival barrier")
        Authority.PumpSession(neutralSession, clock)
        T.equal(neutralSession.phase, Opera.Phases.READY,
            "neutral two-NPC scene did not pass the facing barrier")
        clock = neutralSession.beatStartAt + 1
        Authority.PumpSession(neutralSession, clock)
        T.equal(neutralSession.phase, Opera.Phases.PLAYING,
            "neutral two-NPC scene did not enter its beat")
        clock = neutralSession.beatStartAt + 1
        Authority.PumpSession(neutralSession, clock)
        T.truthy(neutralSession.closed,
            "neutral two-NPC one-shot scene did not close")
    end)

    T.test("choreography_noncombat_bump", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "server" },
        })

        local now = 1000
        local finishCalls = 0

        PNC = {
            Core = {
                Now = function() return now end,
            },
            Animation = {
                IsCombatBumpActionActive = function(body)
                    return body:getModData().combat == true
                end,
                FinishBump = function()
                    finishCalls = finishCalls + 1
                end,
            },
        }

        local Override = T.load(
            "ProjectHoomans",
            "server",
            "PNC/Choreography/PNC_Choreography_OverrideAdapter.lua"
        )

        local body = {
            actionState = "bumped",
            modData = {
                PNC_BumpActionLease = true,
                PNC_BumpRequestedType = "PNC_WaveHi",
            },
        }
        function body:getActionStateName() return self.actionState end
        function body:getModData() return self.modData end
        function body:isDead() return false end
        function body:getVehicle() return nil end
        function body:isSeatedInVehicle() return false end

        local record = { id = "noncombat-bump", runtime = {} }
        local ready, info = Override.GetReadiness(record, body, {
            sessionId = "opera-1",
        })
        T.truthy(ready, "managed non-combat bump was still rejected")
        T.truthy(info and info.bumpReplaceable,
            "readiness did not identify the replaceable bump")

        local acquired, reason = Override.Acquire(
            { sessionId = "opera-1", ownerId = "tester" },
            { record = record, body = body }
        )
        T.truthy(acquired, reason or "Opera could not acquire a non-combat bump")
        T.equal(finishCalls, 1,
            "Opera did not finish the previous non-combat bump before acquiring")

        record.runtime.choreographyOverride = nil
        body.modData.combat = true
        local blocked, blockedReason = Override.GetReadiness(record, body, {
            sessionId = "opera-2",
        })
        T.truthy(blocked,
            "managed Puppet bump was still blocked by the combat classifier")
        T.truthy(blockedReason and blockedReason.bumpReplaceable,
            "managed Puppet bump did not remain replaceable when combat metadata was present")
    end)
end)

return T.finish("tasking_work.tasking_work_alpha")
