-- Consolidated ProjectHoomans domain test suite: companion_orders/companion_orders_alpha (18 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("companion_orders.companion_orders_alpha", function()
    T.test("abstract_follow_catchup", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
        })

        -- Exercises the REAL abstract motion pipeline (MoveRecord -> AdvanceAbstract)
        -- instead of a mocked mover, so catch-up tuning cannot silently regress.
        PNC = {
            Const = {
                ORDER_FOLLOW = "follow",
                FOLLOW_DISTANCE = 1.8,
                FOLLOW_RUN_DISTANCE = 10.0,
                PRESENCE_LIVE = "live",
                PRESENCE_ABSTRACT = "abstract",
                TICK_ABSTRACT_MS = 3000,
                ABSTRACT_TRAVEL_SPEED = 1.6666667,
                ABSTRACT_FOLLOW_CATCHUP_SPEED = 5.0,
                ABSTRACT_FOLLOW_LONG_RANGE_DISTANCE = 64,
                ABSTRACT_FOLLOW_LONG_RANGE_CLOSE = 0.35,
                ABSTRACT_FOLLOW_LONG_RANGE_SPEED = 80,
            },
            Core = {
                Now = function() return 0 end,
                Distance = function(x1, y1, x2, y2)
                    local dx = x2 - x1
                    local dy = y2 - y1
                    return math.sqrt(dx * dx + dy * dy)
                end,
            },
            BehaviorCommon = {},
            BehaviorCompanion = { Internal = {} },
            PathService = {
                Internal = {
                    Core = {
                        Now = function() return 0 end,
                        Distance = function(x1, y1, x2, y2)
                            local dx = x2 - x1
                            local dy = y2 - y1
                            return math.sqrt(dx * dx + dy * dy)
                        end,
                    },
                },
            },
            PerformanceScalingDiagnostics = nil,
        }

        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Pathing/PNC_PathService/Motion/PNC_PathService_MotionApi.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Behaviors/PNC_Behavior_Common.lua"
        )

        PNC.BehaviorCompanion.Internal.GetFollowState = function(record)
            record.runtime = record.runtime or {}
            record.runtime.followState = record.runtime.followState or {}
            return record.runtime.followState
        end

        local ownerX = 1000
        local owner = {
            getX = function() return ownerX end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
            getUsername = function() return "owner" end,
            getOnlineID = function() return 1 end,
        }
        PNC.BehaviorCommon.GetOwner = function() return owner end

        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Behaviors/BehaviorCompanion/PNC_BehaviorCompanion_FollowOwner.lua"
        )

        local follow = PNC.BehaviorCompanion.Internal.TickAbstractFollowOwner

        local function follower()
            return {
                id = "abstract_follower", x = 0, y = 0, z = 0,
                presenceState = "abstract",
                orderSpec = { kind = "follow" },
                runtime = { abstractStepElapsedMs = 3000 },
                ownerUsername = "owner",
                ownerOnlineID = 1,
            }
        end

        -- A teleport-sized gap must close by a large, bounded step per tick instead
        -- of crawling at the flat catch-up speed for minutes.
        local far = follower()
        follow(far, 3000)
        T.truthy(far.x > 200, "far abstract follower did not close a long-range gap")
        T.truthy(far.x <= ownerX - PNC.Const.FOLLOW_DISTANCE,
            "long-range abstract catch-up overshot the owner")
        T.equal(far.activeBehavior, "FollowOwner:abstract",
            "far abstract follower behavior label")

        -- Ordinary separations keep the gentle catch-up and never overshoot.
        ownerX = 20
        local near = follower()
        follow(near, 3000)
        T.truthy(near.x > 0, "near abstract follower did not move toward owner")
        T.truthy(near.x < ownerX, "near abstract follower overshot the owner")
        T.truthy(near.x < 15, "near abstract follower used long-range speed")

        -- The durable follow order owns the owner identity; the abstract tick must
        -- recover it when the record fields were cleared (rehydration/radio orders).
        ownerX = 500
        PNC.BehaviorCommon.GetOwner = function(record)
            if record.ownerUsername == "owner" then return owner end
            return nil
        end
        local recovered = follower()
        recovered.ownerUsername = nil
        recovered.ownerOnlineID = nil
        recovered.orderSpec = {
            kind = "follow", ownerUsername = "owner", ownerOnlineID = 1,
        }
        follow(recovered, 3000)
        T.equal(recovered.ownerUsername, "owner",
            "abstract follower did not recover owner identity from its order")
        T.truthy(recovered.x > 0,
            "ownerless-looking abstract follower walked to its anchor")
    end)

    T.test("abstract_follow_formation", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
        })

        local owner = {
            x = 100,
            y = 100,
            z = 0,
            getX = function(self) return self.x end,
            getY = function(self) return self.y end,
            getZ = function(self) return self.z end,
            getUsername = function() return "owner" end,
            getOnlineID = function() return 1 end,
        }

        local followers = {}

        PNC = {
            Const = {
                ORDER_FOLLOW = "follow",
                FOLLOW_DISTANCE = 1.8,
                FOLLOW_SLOT_DISTANCE = 2.25,
                FOLLOW_SLOT_LATERAL = 1.15,
                FOLLOW_SLOT_ROW_LATERAL = 0.25,
                FOLLOW_SLOT_ROW_DISTANCE = 0.85,
                FOLLOW_SLOT_STOP_DISTANCE = 0.35,
                FOLLOW_RETARGET_MAX_MS = 650,
                ABSTRACT_TRAVEL_STEP = 5,
                ABSTRACT_TRAVEL_SPEED = 1.6666667,
                ABSTRACT_FOLLOW_CATCHUP_SPEED = 5,
                ABSTRACT_FOLLOW_LONG_RANGE_DISTANCE = 64,
                ABSTRACT_FOLLOW_LONG_RANGE_CLOSE = 0.35,
                ABSTRACT_FOLLOW_LONG_RANGE_SPEED = 80,
                TICK_ABSTRACT_MS = 3000,
            },
            Core = {
                Now = function() return 3000 end,
                Distance = function(x1, y1, x2, y2)
                    local dx = x2 - x1
                    local dy = y2 - y1
                    return math.sqrt(dx * dx + dy * dy)
                end,
            },
            BehaviorCommon = {},
            BehaviorCompanion = { Internal = {} },
            Registry = {
                ForEach = function(callback)
                    for i = 1, #followers do callback(followers[i]) end
                end,
            },
            TraversalQuery = {},
            PerformanceScalingDiagnostics = nil,
        }

        PNC.BehaviorCompanion.Internal.GetFollowState = function(record)
            record.runtime = record.runtime or {}
            record.runtime.followState = record.runtime.followState or {}
            return record.runtime.followState
        end
        PNC.BehaviorCompanion.Internal.ResolveOwnerForward = function()
            return 0, 1
        end
        PNC.BehaviorCompanion.Internal.GetFollowOwnerKey = function()
            return "id:1"
        end
        PNC.BehaviorCommon.GetOwner = function() return owner end
        PNC.BehaviorCommon.MoveRecord = function(
            record, _, targetX, targetY, targetZ
        )
            local dx = targetX - record.x
            local dy = targetY - record.y
            local length = math.sqrt(dx * dx + dy * dy)
            local step = math.min(5, length)
            if length > 0 then
                record.x = record.x + (dx / length) * step
                record.y = record.y + (dy / length) * step
            end
            record.z = targetZ
            return true, "abstract_move"
        end

        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Behaviors/BehaviorCompanion/PNC_BehaviorCompanion_FollowFormation.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Behaviors/BehaviorCompanion/PNC_BehaviorCompanion_FollowOwner.lua"
        )

        followers[1] = {
            id = "follower_a",
            x = 0,
            y = 0,
            z = 0,
            ownerUsername = "owner",
            ownerOnlineID = 1,
            orderSpec = { kind = "follow" },
            runtime = {},
        }
        followers[2] = {
            id = "follower_b",
            x = 0,
            y = 0,
            z = 0,
            ownerUsername = "owner",
            ownerOnlineID = 1,
            orderSpec = { kind = "follow" },
            runtime = {},
        }

        local tick = PNC.BehaviorCompanion.Internal.TickAbstractFollowOwner
        tick(followers[1], 3000)
        tick(followers[2], 3000)

        T.near(followers[1].x, followers[2].x, 0.0001,
            "abstract followers must use the same authoritative owner target")
        T.near(followers[1].y, followers[2].y, 0.0001,
            "abstract followers must use the same authoritative owner target")
        T.truthy(followers[1].x > 0 and followers[1].y > 0,
            "abstract follower did not chase the owner coordinates")

        local handoff = {
            id = "follower_handoff",
            x = 80,
            y = 100,
            z = 0,
            ownerUsername = "owner",
            ownerOnlineID = 1,
            orderSpec = { kind = "follow" },
            runtime = {},
        }
        tick(handoff, 3000)
        T.truthy(handoff.runtime.forceLive == true,
            "abstract follower did not request live handoff inside owner radius")
        T.truthy(handoff.runtime.forcePresenceCheck == true,
            "abstract follower did not wake presence at owner radius")
    end)

    T.test("abstract_follow", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
        })

        local loggedEvents = {}

        PNC = {
            Const = {
                ORDER_FOLLOW = "follow",
                FOLLOW_DISTANCE = 1.8,
                FOLLOW_OWNER_RESOLVE_MAX_ATTEMPTS = 5,
            },
            Core = {},
            BehaviorCommon = {},
            BehaviorCompanion = { Internal = {} },
            PerformanceScalingDiagnostics = {
                IsFollowerPresenceAuditEnabled = function() return true end,
                LogFollowerPresence = function(eventName, fields)
                    loggedEvents[#loggedEvents + 1] = {
                        event = tostring(eventName),
                        fields = fields or {},
                    }
                end,
            },
        }

        local function loggedField(fragment)
            local index
            local field
            local entry
            for index = 1, #loggedEvents do
                entry = loggedEvents[index]
                for _, field in ipairs(entry.fields) do
                    if tostring(field) == fragment then return entry.event end
                end
            end
            return nil
        end

        local function loggedEvent(name)
            local index
            for index = 1, #loggedEvents do
                if loggedEvents[index].event == name then return true end
            end
            return false
        end

        local now = 0
        local owner = {
            x = 30,
            y = 0,
            z = 0,
            getX = function(self) return self.x end,
            getY = function(self) return self.y end,
            getZ = function(self) return self.z end,
            getUsername = function() return "owner" end,
            getOnlineID = function() return 42 end,
        }

        PNC.Core.Now = function() return now end
        PNC.Core.Distance = function(x1, y1, x2, y2)
            local dx = x2 - x1
            local dy = y2 - y1
            return math.sqrt(dx * dx + dy * dy)
        end
        PNC.BehaviorCompanion.Internal.GetFollowState = function(record)
            record.runtime = record.runtime or {}
            record.runtime.followState = record.runtime.followState or {}
            return record.runtime.followState
        end
        PNC.BehaviorCommon.GetOwner = function(record)
            return record.testOwner
        end
        local moveRefusalReason = nil
        PNC.BehaviorCommon.MoveRecord = function(
            record, _, targetX, targetY, targetZ
        )
            if moveRefusalReason ~= nil then
                return false, moveRefusalReason
            end
            local dx = targetX - record.x
            local dy = targetY - record.y
            local length = math.sqrt(dx * dx + dy * dy)
            local step = math.min(5, length)
            if length > 0 then
                record.x = record.x + (dx / length) * step
                record.y = record.y + (dy / length) * step
            end
            record.z = targetZ
            return true, "abstract_move"
        end

        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Behaviors/BehaviorCompanion/PNC_BehaviorCompanion_FollowOwner.lua"
        )

        local record = {
            id = "abstract_follower",
            x = 0,
            y = 0,
            z = 0,
            anchorX = -20,
            anchorY = 0,
            anchorZ = 0,
            ownerUsername = "owner",
            ownerOnlineID = 42,
            orderSpec = { kind = "follow" },
            runtime = {
                target = { kind = "zombie" },
                attackAction = { finishAt = 9000 },
            },
            testOwner = owner,
        }

        now = 3000
        PNC.BehaviorCompanion.Internal.TickAbstractFollowOwner(record, now)
        T.truthy(record.x > 0, "abstract follower did not move toward its owner")
        T.equal(record.activeJob, "FollowOwner", "abstract follower job")
        T.equal(
            record.activeBehavior,
            "FollowOwner:abstract",
            "abstract follower behavior"
        )
        T.equal(record.runtime.followState.mode, "abstract_follow",
            "abstract follower mode")
        T.falsy(record.runtime.target, "abstract follower clears stale combat target")
        T.falsy(record.runtime.attackAction,
            "abstract follower clears stale attack action")

        -- A stationary facility lease halts the move inside MoveRecord. The follower
        -- must report the refusal instead of pretending it moved.
        moveRefusalReason = "sleep_hold"
        record.runtime.facilityActivity = { capability = "sleep", phase = "SLEEPING" }
        loggedEvents = {}
        now = 5000
        local heldX = record.x
        local heldY = record.y
        PNC.BehaviorCompanion.Internal.TickAbstractFollowOwner(record, now)
        T.near(record.x, heldX, 0.0001, "held follower must not move on refusal")
        T.near(record.y, heldY, 0.0001, "held follower must not move on refusal")
        T.truthy(loggedEvent("abstract_follow_move_held"),
            "a refused abstract follow move must be reported")
        T.equal(loggedField("moved=false"), "abstract_follow_tick",
            "the follower audit must report the real displacement")
        moveRefusalReason = nil
        record.runtime.facilityActivity = nil

        -- Even if the resolver provider is unavailable for one abstract tick, the
        -- follow lane must hold position rather than falling back to the home anchor.
        local savedResolution = PNC.BehaviorCompanion.Internal.AbstractFollowOwnerResolution
        local savedResolve = savedResolution.Resolve
        savedResolution.Resolve = nil
        record.testOwner = nil
        local unresolvedX = record.x
        local unresolvedY = record.y
        now = now + 3000
        PNC.BehaviorCompanion.Internal.TickAbstractFollowOwner(record, now)
        T.near(record.x, unresolvedX, 0.0001,
            "fallback abstract follow must not walk to the home anchor")
        T.near(record.y, unresolvedY, 0.0001,
            "fallback abstract follow must hold its current position")
        savedResolution.Resolve = savedResolve

        -- An unresolved owner must not silently walk to the anchor: for a colonist the
        -- anchor is the base it already occupies, which looks like "following" while
        -- nothing moves. Keep retrying on the abstract cadence and recover when the
        -- owner becomes resolvable.
        record.testOwner = nil
        record.runtime.followOwnerResolveAttempts = nil
        local anchorStartX = record.x
        local attempts
        for attempts = 1, 6 do
            now = now + 3000
            local attemptX = record.x
            PNC.BehaviorCompanion.Internal.TickAbstractFollowOwner(record, now)
            T.near(record.x, attemptX, 0.0001,
                "unresolved owner must not anchor-walk during the retry budget")
            T.equal(record.activeBehavior, "FollowOwner:owner_unresolved",
                "unresolved owner behavior")
            T.equal(record.runtime.followState.mode, "owner_unresolved",
                "unresolved owner follow mode")
            T.falsy(record.runtime.forcePresenceCheck,
                "unresolved owner must not force a hot presence loop")
        end
        -- The owner becomes available later; the follower must resume toward the owner
        -- rather than remaining at or returning to its anchor.
        record.testOwner = owner
        now = now + 3000
        PNC.BehaviorCompanion.Internal.TickAbstractFollowOwner(record, now)
        T.truthy(record.x > anchorStartX,
            "abstract follower did not resume toward its owner")
        T.equal(record.runtime.followState.mode, "abstract_follow",
            "abstract follower mode after owner recovery")
    end)

    T.test("client_companion_authority", function()
        --[[
            Client companion authority.

            `PNC.CompanionCommands.IsOwnedByPlayer` needs the faction registry and the
            player-character identity service. Both live under `server/` and return
            early through the RuntimeRole guard, so on a multiplayer client ownership
            always resolves to `factions_unavailable`. Every client-side gate that asked
            "is this NPC mine?" therefore answered no, which is why the companion
            command and inventory context options appeared in single player and vanished
            in multiplayer.

            These assertions pin the replacement: the authoritative check is always
            preferred where it can work, and the replicated faction projection answers
            the same question on a pure client, failing closed when the client has not
            synced a faction yet.
        ]]
        -- uses shared kernel T
        T.addPackagePaths()

        local SHARED = T.path("ProjectHoomans", "shared", "")
        local CLIENT = T.path("ProjectHoomans", "client", "")

        local PRESENCE_LIVE = "live"
        local FACTION = "faction_mp"

        PNC = {
            Const = {
                PRESENCE_LIVE = PRESENCE_LIVE,
                COMPANION_COMMAND_RADIUS = 20,
            },
            Core = {
                DistanceSq = function(x1, y1, x2, y2)
                    local dx = (tonumber(x1) or 0) - (tonumber(x2) or 0)
                    local dy = (tonumber(y1) or 0) - (tonumber(y2) or 0)
                    return (dx * dx) + (dy * dy)
                end,
            },
            Network = { ClientState = {} },
            -- No PNC.Factions and no PNC.PlayerCharacters: this is a pure multiplayer
            -- client, where both services are server-only.
        }

        local function playerAt(x, y, z)
            return {
                getX = function() return x end,
                getY = function() return y end,
                getZ = function() return z end,
                isDead = function() return false end,
                getUsername = function() return "mp-user" end,
                getOnlineID = function() return 17 end,
            }
        end

        local function companion(overrides)
            local record = {
                id = "npc_one",
                alive = true,
                recruited = true,
                factionID = FACTION,
                presenceState = PRESENCE_LIVE,
                x = 10,
                y = 10,
                z = 0,
            }
            for key, value in pairs(overrides or {}) do record[key] = value end
            return record
        end

        T.load(SHARED .. "PNC/Core/Identity/PNC_Identity_Verifier.lua")
        T.load(SHARED .. "PNC/Core/Commands/PNC_CompanionCommandRegistry.lua")
        local Authority = T.load("ProjectHoomans", "client",
            "PNC/Commands/PNC_ClientCompanionAuthority.lua")

        T.truthy(Authority, "client authority module loaded")
        PNC.CompanionCommands.Register({
            id = "follow",
            radioRelay = true,
            buildOrder = function() return { kind = "follow" } end,
        })

        -- ---------------------------------------------------------------------------
        -- The authoritative gate is genuinely unavailable on this client.
        -- ---------------------------------------------------------------------------
        local nearPlayer = playerAt(10.5, 10.5, 0)
        T.equal(PNC.CompanionCommands.IsOwnedByPlayer(companion(), nearPlayer), false,
            "authoritative ownership cannot resolve without the server services")
        T.equal(PNC.CompanionCommands.CanPlayerCommand(companion(), nearPlayer, 20),
            false, "authoritative commandability is unavailable on a pure client")

        -- ---------------------------------------------------------------------------
        -- The replicated faction projection answers it instead.
        -- ---------------------------------------------------------------------------
        PNC.Network.ClientState.colonyManagement = { faction = { id = FACTION } }

        T.equal(Authority.LocalFactionID(), FACTION, "local faction comes from the sync")
        T.equal(Authority.IsOwnedByPlayer(companion(), nearPlayer), true,
            "replicated ownership authorizes a same-faction colonist")
        T.equal(Authority.CanPlayerCommand(companion(), nearPlayer, 20), true,
            "nearby live colonist is commandable on a multiplayer client")

        -- A different faction is never owned, even when otherwise commandable.
        T.equal(Authority.IsOwnedByPlayer(companion({ factionID = "faction_other" }),
            nearPlayer), false, "a foreign faction is not owned")
        T.equal(Authority.CanPlayerCommand(companion({ factionID = "faction_other" }),
            nearPlayer, 20), false, "a foreign faction is not commandable")

        -- Fails closed before the client has synced any faction.
        PNC.Network.ClientState.colonyManagement = nil
        T.equal(Authority.LocalFactionID(), nil, "no synced faction yet")
        T.equal(Authority.CanPlayerCommand(companion(), nearPlayer, 20), false,
            "un-synced client offers nothing rather than everything")
        PNC.Network.ClientState.colonyManagement = { faction = { id = FACTION } }

        -- The base bootstrap carries the same faction, so ownership works before the
        -- colony snapshot arrives.
        PNC.Network.ClientState.colonyManagement = nil
        PNC.Network.ClientState.colonyBase = { faction = { id = FACTION } }
        T.equal(Authority.IsOwnedByPlayer(companion(), nearPlayer), true,
            "base bootstrap faction authorizes ownership too")
        PNC.Network.ClientState.colonyBase = nil
        PNC.Network.ClientState.colonyManagement = { faction = { id = FACTION } }

        -- ---------------------------------------------------------------------------
        -- Every server rule is still reproduced, not just ownership.
        -- ---------------------------------------------------------------------------
        T.equal(Authority.CanPlayerCommand(companion({ recruited = false }),
            nearPlayer, 20), false, "an unrecruited NPC is not commandable")
        T.equal(Authority.CanPlayerCommand(companion({ alive = false }),
            nearPlayer, 20), false, "a dead NPC is not commandable")
        T.equal(Authority.CanPlayerCommand(
            companion({ presenceState = "abstract" }), nearPlayer, 20), false,
            "an abstracted NPC is not commandable")
        T.equal(Authority.CanRelayCommand(
            companion({ presenceState = "abstract" }), nearPlayer, "follow"), false,
            "abstract Follow Me bypassed the unavailable relay gate")
        PNC.CommandRelayGate = {
            PlayerRadioActive = function() return true end,
            IsWithinRadioRange = function() return true end,
            Evaluate = function(facts)
                return facts.playerRadio == true and facts.npcRadio == true,
                    facts.playerRadio == true and facts.npcRadio == true
                        and "radio_relay" or "npc_radio_missing"
            end,
        }
        PsychopatzCore = {
            RadioDeviceState = {
                FindActivePlayerDevice = function() return {} end,
            },
        }
        local abstractWithRadio = companion({
            presenceState = "abstract",
            radioGear = { equipped = true },
        })
        T.equal(Authority.CanRelayCommand(
            abstractWithRadio, nearPlayer, "follow"), true,
            "abstract Follow Me with two radios was not relay-commandable")
        PNC.CommandRelayGate = nil
        PsychopatzCore = nil
        T.equal(Authority.CanPlayerCommand(companion({ z = 2 }), playerAt(10.5, 10.5, 0),
            20), false, "a colonist on another floor is not commandable")
        T.equal(Authority.CanPlayerCommand(companion({ x = 400, y = 400 }), nearPlayer,
            20), false, "a distant colonist is not commandable")

        local reason = select(2, Authority.CanPlayerCommand(
            companion({ x = 400, y = 400 }), nearPlayer, 20))
        T.equal(reason, "too_far", "distance refusal keeps the server's reason")

        local notOwnerReason = select(2, Authority.CanPlayerCommand(
            companion({ factionID = "faction_other" }), nearPlayer, 20))
        T.equal(notOwnerReason, "not_owner", "foreign faction refusal reason")

        -- ---------------------------------------------------------------------------
        -- Where the authoritative services do exist, they win.
        -- ---------------------------------------------------------------------------
        PNC.Factions = {
            Get = function(id)
                return {
                    id = id,
                    ownerPlayerKey = "player:mp",
                    playerMemberKeys = { ["player:mp"] = true },
                }
            end,
        }
        PNC.PlayerCharacters = {
            GetCharacterUUID = function() return "uuid" end,
        }
        PNC.PlayerContext = {
            Peek = function() return { entityKey = "player:mp" } end,
        }

        T.equal(PNC.CompanionCommands.IsOwnedByPlayer(companion(), nearPlayer), true,
            "authoritative ownership resolves once the services exist")
        T.equal(Authority.IsOwnedByPlayer(
            companion({ factionID = "faction_other" }), nearPlayer), true,
            "the authoritative answer is preferred over the replicated projection")

        PNC.Factions = nil
        PNC.PlayerCharacters = nil
        PNC.PlayerContext = nil

        T.equal(Authority.IsOwnedByPlayer(
            companion({ factionID = "faction_other" }), nearPlayer), false,
            "without the services the replicated projection decides again")
    end)

    T.test("command_hub_child_controller", function()
        -- uses shared kernel T
        package.preload["PsychopatzCore/UI/PsychopatzUI"] = function()
            PsychopatzCore = {
                Layout = {
                    ScreenSize = function() return 1280, 720 end,
                    Clamp = function(value, minimum, maximum)
                        if value < minimum then return minimum end
                        if value > maximum then return maximum end
                        return value
                    end,
                },
            }
            PsychopatzCore.UI = PsychopatzCore
            return PsychopatzCore.UI
        end

        local function fakeWindow(x, y, width, height)
            local window = {
                visible = false, x = x, y = y,
                width = width, height = height,
            }
            function window:getIsVisible() return self.visible end
            function window:getX() return self.x end
            function window:getY() return self.y end
            function window:getWidth() return self.width end
            function window:getHeight() return self.height end
            function window:setX(value) self.x = value end
            function window:setY(value) self.y = value end
            function window:setVisible(value) self.visible = value end
            function window:close() self.visible = false end
            return window
        end

        local hub = fakeWindow(100, 80, 260, 390)
        hub.visible = true
        local actionsWindow = fakeWindow(0, 0, 190, 150)
        local workWindow = fakeWindow(0, 0, 760, 560)
        local workshopWindow = fakeWindow(0, 0, 1080, 700)
        local settingsWindow = fakeWindow(0, 0, 420, 340)
        local journalWindow = fakeWindow(0, 0, 640, 540)
        local colonistWindow = fakeWindow(0, 0, 920, 620)
        local storageWindow = fakeWindow(0, 0, 980, 700)
        local inventoryWindow = fakeWindow(0, 0, 760, 520)
        local provisionWindow = fakeWindow(0, 0, 680, 680)
        local namePromptWindow = fakeWindow(0, 0, 430, 170)
        local bannerEditorWindow = fakeWindow(0, 0, 720, 360)
        workWindow.psychopatzWidgetEnabled = true
        workshopWindow.psychopatzWidgetEnabled = true
        settingsWindow.psychopatzWidgetEnabled = true
        journalWindow.psychopatzWidgetEnabled = true
        colonistWindow.psychopatzWidgetEnabled = true
        storageWindow.psychopatzWidgetEnabled = true
        provisionWindow.psychopatzWidgetEnabled = true

        local actionsUI = { instance = actionsWindow }
        function actionsUI.Open(parentID, owner)
            actionsWindow.parentID = parentID
            actionsWindow.owner = owner
            actionsWindow.visible = true
            return actionsWindow
        end
        function actionsUI.Close() actionsWindow.visible = false end
        function actionsUI.SyncPosition() end

        local coreOptions = {
            GetOpacity = function() return 0.92 end,
            GetBranch = function() return "right" end,
            ApplyOpacity = function(window, value)
                if window then window.opacity = value end
                return value
            end,
        }
        coreOptions.ApplyWindowOpacity = coreOptions.ApplyOpacity
        package.preload["PsychopatzCore/UI/PsychopatzCommandHub"] = function()
            return { Actions = actionsUI, Options = coreOptions }
        end

        local zoneUI = { instances = {} }
        function zoneUI.CloseAll() end
        function zoneUI.SyncPositions() end

        local workUI = { instance = workWindow }
        function workUI.Open() workWindow.visible = true return workWindow end
        function workUI.Close() workWindow.visible = false end

        local workshopUI = { instance = workshopWindow }
        function workshopUI.Open(owner)
            workshopWindow.owner = owner
            workshopWindow.visible = true
            return workshopWindow
        end
        function workshopUI.Close() workshopWindow.visible = false end

        local settingsUI = { instance = settingsWindow }
        function settingsUI.Open() settingsWindow.visible = true return settingsWindow end
        function settingsUI.Close() settingsWindow.visible = false end

        local journalUI = { instance = journalWindow }
        function journalUI.Open(owner)
            journalWindow.owner = owner
            journalWindow.visible = true
            return journalWindow
        end
        function journalUI.Close() journalWindow.visible = false end

        local colonistUI = { instance = colonistWindow }
        function colonistUI.Open(owner)
            colonistWindow.owner = owner
            colonistWindow.visible = true
            return colonistWindow
        end
        function colonistUI.Close() colonistWindow.visible = false end

        local storageUI = { instance = storageWindow }
        function storageUI.Open(owner)
            storageWindow.owner = owner
            storageWindow.visible = true
            return storageWindow
        end
        function storageUI.Close() storageWindow.visible = false end

        local provisionUI = { instance = provisionWindow }
        function provisionUI.Open(owner)
            provisionWindow.owner = owner
            provisionWindow.visible = true
            return provisionWindow
        end
        function provisionUI.Close() provisionWindow.visible = false end

        local namePromptUI = { instance = namePromptWindow }
        function namePromptUI.Close() namePromptWindow.visible = false end

        local bannerEditorUI = { instance = bannerEditorWindow }
        function bannerEditorUI.Close() bannerEditorWindow.visible = false end

        PNC = {
            CommandHub = {
                instance = hub,
                ZoneUI = zoneUI,
                WorkUI = workUI,
                WorkshopUI = workshopUI,
                SettingsUI = settingsUI,
                ProvisionUI = provisionUI,
            },
            ColonyJournalUI = journalUI,
            ColonistUI = colonistUI,
            ColonyStorageUI = storageUI,
            InventoryWindow = { instance = inventoryWindow },
            ProvisionSettingsUI = provisionUI,
            ColonyNamePrompt = namePromptUI,
            FactionBannerEditor = bannerEditorUI,
            WorkshopUI = workshopUI,
        }

        local Controller = T.load("ProjectHoomans", "client",
            "PNC/UI/CommandHub/PNC_CommandHub_ChildController.lua")

        T.truthy(Controller.Toggle("zone", hub),
            "zone did not open its detached action panel")
        T.truthy(actionsWindow.visible, "zone action panel is not visible")
        T.falsy(Controller.Toggle("zone", hub),
            "second zone click did not close the complete zone branch")
        T.falsy(actionsWindow.visible, "zone action panel remained visible")

        T.truthy(Controller.Toggle("zone", hub), "zone did not reopen")
        T.truthy(Controller.Toggle("work", hub),
            "work did not replace the zone branch")
        T.falsy(actionsWindow.visible, "zone branch survived the work switch")
        T.truthy(workWindow.visible, "work window is not visible")
        T.truthy(hub.visible, "switching branches closed the parent hub")

        T.truthy(Controller.Toggle("workshop", hub),
            "workshop did not replace the work branch")
        T.falsy(workWindow.visible, "work branch survived the workshop switch")
        T.truthy(workshopWindow.visible, "workshop window is not visible")

        T.truthy(Controller.Toggle("settings", hub),
            "settings did not replace the work branch")
        T.falsy(workWindow.visible, "work branch survived the settings switch")
        T.truthy(settingsWindow.visible, "settings window is not visible")

        T.truthy(Controller.Toggle("colonist", hub),
            "colonist did not replace the settings branch")
        T.falsy(settingsWindow.visible, "settings branch survived colonist switch")
        T.truthy(colonistWindow.visible, "colonist window is not visible")

        T.truthy(Controller.Toggle("storage", hub),
            "storage did not replace the colonist branch")
        T.falsy(colonistWindow.visible, "colonist branch survived the storage switch")
        T.truthy(storageWindow.visible, "storage window is not visible")

        T.truthy(Controller.Toggle("events", hub),
            "events did not open the colony journal child")
        T.falsy(settingsWindow.visible, "settings branch survived the events switch")
        T.truthy(journalWindow.visible, "colony journal child is not visible")
        T.truthy(journalWindow.owner == hub,
            "colony journal child did not receive the hub owner")
        T.truthy(Controller.Toggle("work", hub),
            "work did not replace the attached events branch")
        T.falsy(journalWindow.visible,
            "attached events branch survived the work switch")

        T.truthy(Controller.Toggle("colony", hub),
            "colony did not open its command-hub action panel")
        T.truthy(actionsWindow.visible, "colony action panel is not visible")
        T.equal(actionsWindow.parentID, "colony",
            "colony branch opened the wrong action panel")
        T.truthy(provisionUI.Open(hub), "provision settings fixture did not open")
        namePromptWindow.visible = true
        bannerEditorWindow.visible = true
        T.truthy(Controller.IsOpen("colony"),
            "colony branch does not include identity editors")
        provisionWindow.psychopatzWidgetDetached = true
        T.truthy(Controller.Toggle("work", hub),
            "work did not replace the colony action panel")
        T.falsy(actionsWindow.visible,
            "colony action panel survived the work switch")
        T.falsy(namePromptWindow.visible,
            "rename modal survived the colony branch switch")
        T.falsy(bannerEditorWindow.visible,
            "banner editor survived the colony branch switch")
        T.truthy(provisionWindow.visible,
            "detached provision settings was closed by a sibling switch")

        T.truthy(Controller.Toggle("events", hub),
            "events did not reopen after a sibling switch")
        journalWindow.psychopatzWidgetDetached = true
        T.truthy(Controller.Toggle("zone", hub),
            "zone did not open beside a detached events widget")
        T.truthy(journalWindow.visible,
            "detached events widget was closed by a sibling branch switch")
        T.truthy(Controller.Toggle("events", hub),
            "detached events widget could not be focused")
        T.falsy(Controller.Toggle("events", hub),
            "second events click did not close the detached journal")
        T.falsy(journalWindow.visible,
            "detached journal remained visible after its parent was re-clicked")

        T.truthy(Controller.Toggle("work", hub), "work did not reopen")
        workWindow.psychopatzWidgetDetached = true
        T.truthy(Controller.Toggle("zone", hub),
            "zone did not open beside a detached work widget")
        T.truthy(workWindow.visible,
            "detached work widget was closed by a sibling branch switch")
        T.truthy(actionsWindow.visible, "zone action panel did not open")
        T.truthy(Controller.Toggle("work", hub),
            "detached work widget could not be focused")
        T.truthy(workWindow.visible, "focusing detached work widget hid it")
        T.falsy(actionsWindow.visible,
            "focusing a widget left the attached zone branch open")
        T.falsy(Controller.Toggle("work", hub),
            "second click did not close the detached work widget")
        T.falsy(workWindow.visible,
            "detached work widget remained visible after its parent was re-clicked")

        T.truthy(Controller.Toggle("workshop", hub), "workshop did not reopen")
        workshopWindow.psychopatzWidgetDetached = true
        T.truthy(Controller.Toggle("zone", hub),
            "zone did not open beside a detached workshop widget")
        T.truthy(workshopWindow.visible,
            "detached workshop widget was closed by a sibling branch switch")
        T.truthy(Controller.Toggle("workshop", hub),
            "detached workshop widget could not be focused")
        T.falsy(Controller.Toggle("workshop", hub),
            "second click did not close the detached workshop widget")
        T.falsy(workshopWindow.visible,
            "detached workshop widget remained visible after its parent was re-clicked")

        Controller.ApplyOpacity(0.4)
        T.equal(hub.opacity, 0.4, "parent opacity was not propagated")
        T.equal(settingsWindow.opacity, 0.4,
            "child opacity was not propagated")
        T.equal(journalWindow.opacity, 0.4,
            "journal opacity was not propagated")
        T.equal(colonistWindow.opacity, 0.4,
            "colonist opacity was not propagated")
        T.equal(storageWindow.opacity, 0.4,
            "storage opacity was not propagated")
        T.equal(inventoryWindow.opacity, 0.4,
            "inventory opacity was not propagated")
        T.equal(workshopWindow.opacity, 0.4,
            "workshop opacity was not propagated")
        T.equal(provisionWindow.opacity, 0.4,
            "provision opacity was not propagated")
        T.equal(namePromptWindow.opacity, 0.4,
            "rename modal opacity was not propagated")
        T.equal(bannerEditorWindow.opacity, 0.4,
            "banner editor opacity was not propagated")
        Controller.CloseAll()
        T.truthy(hub.visible, "closing children closed the parent hub")
        T.falsy(settingsWindow.visible, "settings child was not closed")
        T.falsy(workWindow.visible, "parent close did not close detached widget")
        T.falsy(storageWindow.visible, "storage child was not closed")
        T.falsy(provisionWindow.visible, "provision child was not closed")
    end)

    T.test("command_hub_registry", function()
        -- uses shared kernel T
        PsychopatzCore = { UI = {} }
        local CoreRegistry = T.load("PsychopatzCore", "client",
            "PsychopatzCore/UI/PsychopatzCommandHubRegistry.lua")
        package.preload["PsychopatzCore/UI/PsychopatzCommandHub"] = function()
            return { Registry = CoreRegistry }
        end

        local carriedMoney = 0
        local playerInventory = {
            getItemsFromType = function(_, fullType)
                if fullType ~= "Base.Money" then
                    return { size = function() return 0 end }
                end
                return { size = function() return carriedMoney end }
            end,
        }
        local player = {
            getInventory = function() return playerInventory end,
        }
        function getSpecificPlayer()
            return player
        end

        PNC = {
            CommandHub = {},
            FacilityDefinitions = {
                Get = function(id)
                    if id ~= "stockpile" then return nil end
                    return {
                        buildCosts = {
                            { fullType = "Base.Money", amount = 1 },
                        },
                    }
                end,
            },
        }

        local Registry = T.load("ProjectHoomans", "client",
            "PNC/UI/CommandHub/PNC_CommandHub_Registry.lua")
        local Colony = T.load("ProjectHoomans", "client",
            "PNC/UI/CommandHub/PNC_CommandHub_Colony.lua")
        local Workshop = T.load("ProjectHoomans", "client",
            "PNC/UI/CommandHub/PNC_CommandHub_Workshop.lua")

        T.falsy(Registry.Get("orders"),
            "obsolete Orders category was registered")
        local zone = Registry.Get("zone")
        T.truthy(zone, "zone category was not registered")
        local categories = Registry.All()
        T.equal(categories[1].id, "work", "work is not first in the manual hierarchy")
        T.equal(categories[2].id, "workshop",
            "workshop is not second in the manual hierarchy")
        T.equal(categories[3].id, "zone", "zone is not third in the manual hierarchy")
        T.equal(categories[4].id, "colony",
            "colony is not fourth in the manual hierarchy")
        T.equal(categories[5].id, "events",
            "events is not fifth in the manual hierarchy")
        T.equal(categories[6].id, "colonist",
            "colonist is not sixth in the manual hierarchy")
        T.equal(categories[7].id, "storage",
            "storage is not seventh in the manual hierarchy")
        T.equal(categories[8].id, "research",
            "research is not eighth in the manual hierarchy")
        T.equal(categories[9].id, "stockpile",
            "stockpile bootstrap is not ninth in the manual hierarchy")
        T.equal(categories[10].id, "base",
            "base is not tenth in the manual hierarchy")
        for _, id in ipairs({
            "structure", "production", "furniture", "external_furniture",
            "genetics", "power", "pipe_networks", "security", "misc", "floors",
            "recreation", "ship", "temperature", "ideology", "biotech",
        }) do
            T.falsy(Registry.Get(id), "placeholder category survived: " .. id)
        end
        T.equal(#zone.actions, 6, "zone action count changed")
        T.equal(zone.actions[1].id, "base_zone", "base zone is not first")
        T.equal(zone.actions[2].id, "lumber", "chop wood is not second")
        T.equal(zone.actions[3].id, "living_room", "living room is not third")
        T.equal(zone.actions[4].id, "dining_room", "dining room is not fourth")
        T.equal(zone.actions[5].id, "corpse_haul", "grab corpse is not fifth")
        T.equal(zone.actions[6].id, "fishing", "fishing is not sixth")
        T.falsy(Registry.Get("settings"),
            "settings remains registered as a root category")
        local colony = Registry.Get("colony")
        T.truthy(colony, "colony category was not registered")
        T.equal(colony.childID, "colony",
            "colony category is not managed as a command-hub child")
        T.equal(#colony.actions, 3, "colony action count changed")
        T.equal(colony.actions[1].id, "provision_settings",
            "provision settings is not the first colony action")
        T.equal(colony.actions[2].id, "change_name",
            "change name is not the second colony action")
        T.equal(colony.actions[3].id, "change_banner",
            "change banner is not the third colony action")
        T.truthy(Colony.Register, "colony provider does not expose action registration")
        local workshop = Registry.Get("workshop")
        T.truthy(workshop, "workshop category was not registered")
        T.equal(workshop.childID, "workshop",
            "workshop category is not managed as a command-hub child")
        T.truthy(Workshop, "workshop provider did not load")
        T.truthy(Registry.Get("work").onClick,
            "work category does not expose its authorization workflow")
        T.equal(Registry.Get("events").childID, "events",
            "events category is not managed as a command-hub child")
        T.truthy(Registry.IsEnabled(Registry.Get("events")),
            "events category is unexpectedly gated by radio availability")
        T.truthy(PNC.CommandHub.Gates
            and PNC.CommandHub.Gates.HasBaseAndStockpile,
            "command hub does not expose the base and stockpile gate")
        T.truthy(PNC.CommandHub.Gates.HasColony,
            "command hub does not expose the colony gate for Base")
        T.truthy(PNC.CommandHub.Gates.HasBase,
            "command hub does not expose the base gate for Base Zone")
        T.truthy(Registry.Get("storage").onClick,
            "storage category does not expose its standalone workflow")
        T.truthy(Registry.Get("research").onClick,
            "research category does not expose its standalone workflow")
        T.truthy(Registry.Get("stockpile").onClick,
            "stockpile category does not expose its bootstrap workflow")
        T.truthy(Registry.Get("base").onClick,
            "base category does not expose its standalone workflow")

        PNC.ColonyManagementClient = {
            ReadSnapshot = function()
                return { snapshot = {} }
            end,
        }
        local disabledTooltip = colony.actions[2].disabledTooltip(colony.actions[2])
        T.falsy(Registry.IsEnabled(colony.actions[2]),
            "change name enabled without faction data")
        T.equal(disabledTooltip.key, "UI_PNC_CommandHub_Disabled_ColonyName",
            "missing faction reason is not exposed for change name")
        disabledTooltip = colony.actions[3].disabledTooltip(colony.actions[3])
        T.equal(disabledTooltip.key, "UI_PNC_CommandHub_Disabled_ColonyBanner",
            "missing faction reason is not exposed for change banner")
        local gateStatus = PNC.CommandHub.Gates.GetBaseAndStockpileStatus()
        T.falsy(gateStatus.hasBase, "empty snapshot incorrectly reports a base")
        T.falsy(gateStatus.hasStockpile,
            "empty snapshot incorrectly reports a stockpile")
        disabledTooltip = Registry.Get("work").disabledTooltip(
            Registry.Get("work"))
        T.equal(disabledTooltip.key,
            "UI_PNC_CommandHub_Disabled_NoBaseOrStockpile",
            "missing base and stockpile reason is not exposed")
        T.equal(disabledTooltip.fallback,
            "Requires a colony base and a completed stockpile.",
            "missing base and stockpile tooltip fallback changed")
        T.falsy(Registry.IsEnabled(Registry.Get("work")),
            "work remains enabled without a base and stockpile")
        T.falsy(Registry.IsEnabled(Registry.Get("zone")),
            "zone remains enabled without a base and stockpile")
        T.falsy(Registry.IsEnabled(Registry.Get("stockpile")),
            "stockpile bootstrap remains enabled without a base")
        T.falsy(Registry.IsEnabled(Registry.Get("base")),
            "base remains enabled without a colony")
        PNC.Network = { ClientState = {} }
        T.falsy(Registry.IsEnabled(Registry.Get("base")),
            "Base remains enabled while the multiplayer snapshot is pending")
        PNC.Network = nil
        PNC.ColonyManagementClient.ReadSnapshot = function()
            return { snapshot = {
                colony = { id = "colony-1" },
                settlement = { facilities = {} },
            } }
        end
        disabledTooltip = Registry.Get("work").disabledTooltip(Registry.Get("work"))
        T.equal(disabledTooltip.key, "UI_PNC_CommandHub_Disabled_NoStockpile",
            "missing stockpile reason is not exposed")
        T.equal(disabledTooltip.fallback,
            "Requires a completed stockpile in your colony base.",
            "missing stockpile tooltip fallback changed")
        T.falsy(Registry.IsEnabled(Registry.Get("work")),
            "work enabled without a stockpile")
        T.falsy(Registry.IsEnabled(Registry.Get("stockpile")),
            "stockpile bootstrap enabled without its required material")
        disabledTooltip = Registry.Get("stockpile").disabledTooltip(
            Registry.Get("stockpile"))
        T.equal(disabledTooltip.key,
            "UI_PNC_CommandHub_Disabled_NoStockpileMaterials",
            "missing stockpile material reason is not exposed")
        carriedMoney = 1
        T.truthy(Registry.IsEnabled(Registry.Get("stockpile")),
            "stockpile bootstrap did not enable with its required material")
        T.truthy(Registry.IsEnabled(Registry.Get("base")),
            "Base remained blocked before a stockpile existed")
        PNC.ColonyManagementClient.ReadSnapshot = function()
            return {
                snapshot = {
                    colony = { id = "colony-1" },
                    settlement = {
                        facilities = { { definitionId = "stockpile", constructionState = "BUILT" } },
                    },
                },
            }
        end
        gateStatus = PNC.CommandHub.Gates.GetBaseAndStockpileStatus()
        T.truthy(gateStatus.hasBase, "settlement incorrectly reports no base")
        T.truthy(gateStatus.hasStockpile, "built stockpile was not detected")
        T.truthy(Registry.IsEnabled(Registry.Get("work")),
            "work did not enable after a base and stockpile became available")
        T.truthy(Registry.IsEnabled(Registry.Get("zone")),
            "zone did not enable after a base and stockpile became available")

        local openedWork = false
        local openedWorkshop = false
        local openedColony = false
        local openedProvision = false
        local provisionOwner
        local openedChangeName = false
        local changeNameOptions
        local openedChangeBanner = false
        local bannerOptions
        local savedBanner
        local openedEvents = false
        local openedColonist = false
        local openedStorage = false
        local openedResearch = false
        local openedBase = false
        local openedScavenge = false
        PNC.CommandHub.WorkUI = {
            Open = function()
                openedWork = true
                return true
            end,
        }
        PNC.CommandHub.ChildController = {
            Toggle = function(id, owner)
                if id == "colony" then openedColony = true end
                if id == "work" and PNC.CommandHub.WorkUI
                    and PNC.CommandHub.WorkUI.Open
                then
                    PNC.CommandHub.WorkUI.Open(owner)
                end
                if id == "workshop" then openedWorkshop = true end
                if id == "events" and PNC.ColonyJournalUI
                    and PNC.ColonyJournalUI.Toggle
                then
                    PNC.ColonyJournalUI.Toggle(owner)
                end
                if id == "colonist" and PNC.ColonistUI
                    and PNC.ColonistUI.Open
                then
                    PNC.ColonistUI.Open(owner)
                end
                if id == "storage" and PNC.ColonyStorageUI
                    and PNC.ColonyStorageUI.Open
                then
                    PNC.ColonyStorageUI.Open(owner)
                end
                if id == "research" and PNC.ResearchUI
                    and PNC.ResearchUI.Open
                then
                    PNC.ResearchUI.Open(owner)
                end
                if id == "base" and PNC.BaseUI
                    and PNC.BaseUI.Open
                then
                    openedBase = true
                    PNC.BaseUI.Open(owner)
                end
                return true
            end,
            IsOpen = function() return false end,
        }
        PNC.ProvisionSettingsUI = {
            Open = function(owner)
                openedProvision = true
                provisionOwner = owner
                return true
            end,
        }
        PNC.ColonyNamePrompt = {
            Open = function(options)
                openedChangeName = true
                changeNameOptions = options
                return true
            end,
        }
        PNC.FactionBannerEditor = {
            Open = function(options)
                openedChangeBanner = true
                bannerOptions = options
                return true
            end,
        }
        PNC.Client = {
            SetFactionBanner = function(banner)
                savedBanner = banner
                return true
            end,
        }
        local openedZones = {}
        PNC.CommandHub.ZoneUI = {
            Open = function(actionID)
                openedZones[#openedZones + 1] = actionID
                return true
            end,
        }
        PNC.ColonyJournalButton = {
            HasRadio = function() return false end,
        }
        PNC.ColonyJournalUI = {
            Toggle = function()
                openedEvents = true
                return true
            end,
        }
        PNC.ColonistUI = {
            Open = function()
                openedColonist = true
                return true
            end,
        }
        PNC.ColonyStorageUI = {
            Open = function()
                openedStorage = true
                return true
            end,
        }
        PNC.ResearchUI = {
            Open = function()
                openedResearch = true
                return true
            end,
        }
        PNC.BaseUI = {
            Open = function()
                openedBuilding = true
                return true
            end,
        }
        PNC.ScavengeController = {
            TeamIDs = function() return { "npc-1" } end,
            Open = function() openedScavenge = true return true end,
        }
        Registry.Get("work").onClick()
        T.truthy(openedWork, "work category is not wired to its window")
        Registry.Get("workshop").onClick()
        T.truthy(openedWorkshop, "workshop category is not wired to its window")
        Registry.Get("colony").onClick(nil, {})
        T.truthy(openedColony, "colony category is not wired to its child branch")
        Registry.Get("colony").actions[1].onClick(nil, {})
        T.truthy(openedProvision, "provision settings action is not wired")
        T.truthy(provisionOwner, "provision settings did not receive its hub owner")
        PNC.ColonyManagementClient.ReadSnapshot = function()
            return { snapshot = {
                faction = {
                    id = "faction-player", name = "Morgan Clan",
                    archetypeID = "settler", banner = { backgroundColorID = "blue" },
                },
            } }
        end
        T.truthy(Registry.IsEnabled(Registry.Get("colony").actions[2]),
            "change name remains disabled with an established faction")
        Registry.Get("colony").actions[2].onClick(nil, {})
        T.truthy(openedChangeName, "change name action is not wired")
        T.equal(changeNameOptions.mode, "rename",
            "change name action did not request rename mode")
        T.equal(changeNameOptions.snapshot.faction.name, "Morgan Clan",
            "change name action did not pass the current faction snapshot")
        Registry.Get("colony").actions[3].onClick(nil, {})
        T.truthy(openedChangeBanner, "change banner action is not wired")
        T.equal(bannerOptions.archetypeID, "settler",
            "change banner action did not pass the faction archetype")
        T.equal(bannerOptions.seed, "faction-player",
            "change banner action did not pass the faction seed")
        T.equal(bannerOptions.banner.backgroundColorID, "blue",
            "change banner action did not pass the current banner")
        bannerOptions.onSave({ backgroundColorID = "red" })
        T.equal(savedBanner.backgroundColorID, "red",
            "change banner action did not preserve the authoritative save callback")
        T.truthy(Registry.IsEnabled(Registry.Get("events")),
            "events category is disabled without a radio")
        Registry.Get("events").onClick()
        T.truthy(openedEvents, "events category is not wired to the colony journal")
        Registry.Get("colonist").onClick()
        T.truthy(openedColonist, "colonist category is not wired to its window")
        Registry.Get("storage").onClick()
        T.truthy(openedStorage, "storage category is not wired to its window")
        Registry.Get("research").onClick()
        T.truthy(openedResearch, "research category is not wired to its window")
        Registry.Get("base").onClick()
        T.truthy(openedBase, "base category is not wired to its window")
        T.falsy(Registry.Get("scavenge"), "retired scavenge category survived")
        zone.actions[1].onClick()
        zone.actions[2].onClick()
        zone.actions[3].onClick()
        zone.actions[4].onClick()
        zone.actions[5].onClick()
        zone.actions[6].onClick()
        T.equal(openedZones[1], "base_zone", "base zone workflow is not wired")
        T.equal(openedZones[2], "lumber", "chop wood workflow is not wired")
        T.equal(openedZones[3], "living_room", "living room workflow is not wired")
        T.equal(openedZones[4], "dining_room", "dining room workflow is not wired")
        T.equal(openedZones[5], "corpse_haul", "grab corpse workflow is not wired")
        T.equal(openedZones[6], "fishing", "fishing workflow is not wired")
        PNC.CommandHub.ZoneUI.activeDefinitionID = "fishing"
        PNC.CommandHub.ZoneUI.instances = {
            fishing = { getIsVisible = function() return true end },
        }
        T.truthy(Registry.IsSelected(zone.actions[6]),
            "active fishing zone action is not selected")
        T.falsy(Registry.IsSelected(zone.actions[1]),
            "inactive zone action is selected")

        local workRegistry = T.load("ProjectHoomans", "client",
            "PNC/UI/CommandHub/PNC_CommandHub_WorkRegistry.lua")
        T.equal(workRegistry.Get("Lumber").titleFallback, "LUMBER",
            "work registry does not expose lumber authorization")
        T.truthy(workRegistry.Get("Provisioner"),
            "work registry does not expose provisioner authorization")
        T.truthy(workRegistry.Get("MedicalCare"),
            "work registry does not expose medical-care authorization")
        local workWindowSource = T.read("ProjectHoomans", "client",
            "PNC/UI/CommandHub/PNC_CommandHub_WorkWindow.lua")
        local settingsWindowSource = T.read("ProjectHoomans", "client",
            "PNC/UI/CommandHub/PNC_CommandHub_SettingsWindow.lua")
        local settingsActionsSource = T.read("ProjectHoomans", "client",
            "PNC/UI/CommandHub/PNC_CommandHub_SettingsWindow_Actions.lua")
        local displaySettingsSource = T.read("ProjectHoomans", "client",
            "PNC/UI/Nameplates/PNC_NameplateDisplaySettings.lua")
        T.contains(settingsWindowSource, "GetSurfaceOpacityLift",
            "settings does not expose surface opacity lift")
        T.contains(settingsWindowSource, "GetDetailOpacityLift",
            "settings does not expose detail opacity lift")
        T.contains(settingsWindowSource, "GetTitlebarControlScale",
            "settings does not expose title-bar control scale")
        T.contains(settingsWindowSource, "PNC_NameplateDisplaySettings",
            "settings does not expose the Hoomans relationship display adapter")
        T.contains(settingsWindowSource, "relationshipFeedbackScale",
            "settings does not expose relationship feedback size")
        T.contains(settingsWindowSource, "nameplateTextScale",
            "settings does not expose nameplate text size")
        T.contains(settingsWindowSource, "nameplateBarScale",
            "settings does not expose nameplate bar size")
        T.contains(displaySettingsSource, "PNC.SettingsStore",
            "relationship display settings do not use the Hoomans settings store")
        T.falsy(string.find(displaySettingsSource, "PsychopatzCore_CommandHub", 1, true),
            "relationship display settings leaked into the Core command-hub store")
        T.contains(settingsWindowSource, "slider = row.control",
            "settings lift fields do not expose their slider contract")
        T.contains(settingsActionsSource, "ApplyRegisteredToolbarScale",
            "settings does not refresh title-bar controls")
        T.contains(settingsActionsSource, "Theme.GetPresetIDs",
            "settings does not expose theme presets")
        T.contains(workWindowSource, "UI.CreateCheckbox",
            "work window does not create authorization checkboxes")
        T.contains(workWindowSource, "authorizationPanel",
            "work window does not provide a readable authorization surface")
        T.contains(workWindowSource, "job_permission_set",
            "work window does not use the server permission action")
        T.contains(workWindowSource, "pendingPermissions",
            "work window does not reconcile asynchronous permission changes")
        T.contains(workWindowSource, "onPriorityChanged",
            "work window does not expose numeric work priorities")
        T.contains(workWindowSource, "GetContentOpacitySignature",
            "work content styling does not track appearance changes")
        T.falsy(string.find(workWindowSource, "ApplySurfaceOpacity(self.peopleList, 0.04",
            1, true), "work list keeps a hardcoded opacity lift")
        for _, subject in ipairs({
            "PNC/UI/Colonist/PNC_ColonistController.lua",
            "PNC/UI/Storage/PNC_StorageController.lua",
            "PNC/UI/Communities/PNC_ColonyJournalWindow.lua",
        }) do
            local source = T.read("ProjectHoomans", "client", subject)
            T.contains(source, "GetContentOpacitySignature",
                subject .. " does not track appearance changes")
            T.falsy(string.find(source, "0.04", 1, true),
                subject .. " keeps a hardcoded opacity lift")
        end
        local workLayoutSource = T.read("ProjectHoomans", "client",
            "PNC/UI/CommandHub/PNC_CommandHub_WorkWindow_Layout.lua")
        T.contains(workLayoutSource, "Layout.SetBounds(self.authorizationPanel",
            "authorization surface is not responsive")
        T.contains(workLayoutSource, "getContentRect({ top = 30",
            "work section headers are not padded below the title bar")
        local corpseHaulSource = T.read("ProjectHoomans", "client",
            "PNC/UI/CommandHub/PNC_CommandHub_CorpseHaulUI.lua")
        T.contains(corpseHaulSource, "SELECT CORPSE SOURCE AREA",
            "corpse haul source selector is missing")
        T.contains(corpseHaulSource, "SELECT CORPSE DESTINATION AREA",
            "corpse haul destination selector is missing")
        T.contains(corpseHaulSource, "corpse_haul_zones_set",
            "corpse haul selectors do not save their regions")
        local zoneWindowSource = T.read("ProjectHoomans", "client",
            "PNC/UI/CommandHub/PNC_CommandHub_ZoneWindow.lua")
        T.contains(zoneWindowSource, "ZoneUI.SyncPositions",
            "zone subwindows are not positioned as detached panels")
        T.contains(zoneWindowSource, "CREATE ZONE",
            "zone subwindows do not expose create controls")
        T.contains(zoneWindowSource, "DELETE ZONE",
            "zone subwindows do not expose delete controls")
        T.contains(zoneWindowSource, "ZoneUI.CloseAll()",
            "zone subwindows do not close with the hidden parent")
        T.contains(zoneWindowSource, "PsychopatzAttachedWindow",
            "zone subwindows do not use the shared attached-panel variant")
        T.contains(zoneWindowSource, "activeDefinitionID",
            "zone subwindows do not track one active third-level child")
        T.contains(zoneWindowSource, "ZoneOverlay.SetActive",
            "zone subwindows do not synchronize their world overlay")
        T.contains(zoneWindowSource, "geometryTrace = true",
            "zone geometry tracing is not available")
        local zoneLayoutSource = T.read("ProjectHoomans", "client",
            "PNC/UI/CommandHub/PNC_CommandHub_ZoneWindow_Layout.lua")
        T.contains(zoneLayoutSource, "getContentRect({ padding = 12 })",
            "zone layout is not using the shared attached content bounds")
        T.contains(zoneLayoutSource, "self:footerHeight()",
            "zone layout does not reserve the shared resize footer")
        local actionSource = T.read("PsychopatzCore", "client",
            "PsychopatzCore/UI/PsychopatzCommandHubActionsWindow.lua")
        T.contains(actionSource, "persistenceKey = \"PsychopatzCore.CommandHub.Actions\"",
            "action panel geometry is not persisted")
        T.contains(actionSource, "Registry.IsSelected(action",
            "zone action buttons do not expose selected state")

        local future = Registry.RegisterCategory({
            id = "future_category", order = 900,
            titleKey = "UI_PNC_Test_FutureCategory",
        })
        local action = Registry.RegisterAction("future_category", {
            id = "future_action", order = 10,
            titleKey = "UI_PNC_Test_FutureAction",
        })
        T.truthy(future, "future category registration failed")
        T.truthy(action, "future action registration failed")
        T.equal(Registry.GetAction("future_category", "future_action"), action,
            "future action could not be retrieved")

        local composition = T.read("ProjectHoomans", "client",
            "PNC/Composition/PNC_ClientComposition.lua")
        local workshopWindowSource = T.read("ProjectHoomans", "client",
            "PNC/UI/Workshop/PNC_WorkshopWindow.lua")
        local workshopControllerSource = T.read("ProjectHoomans", "client",
            "PNC/UI/Workshop/PNC_WorkshopController.lua")
        T.contains(workshopWindowSource, "WidgetWindow.Install",
            "workshop window does not support detachable widgets")
        T.contains(workshopWindowSource, "pnc-command-hub-workshop-widget",
            "workshop window does not have a stable widget control id")
        T.contains(workshopWindowSource, "PNC.CommandHub.Workshop",
            "workshop window does not persist its geometry independently")
        T.contains(workshopWindowSource, "PNC.ColonyManagementClient.HasUpdate",
            "workshop window does not consume colony-management updates")
        T.contains(workshopControllerSource, "Workshop.Rebuild",
            "workshop controller does not delegate its production surface")
        T.contains(workshopControllerSource, "ApplyResponsiveLayout",
            "workshop controller does not expose responsive layout")
        local legacyWorkshopSource = T.read("ProjectHoomans", "client",
            "PNC/UI/Workshop/PNC_WorkshopCatalog.lua")
        T.contains(legacyWorkshopSource, "onclick = window.onWorkshopControl",
            "workshop controls are not compatible with the standalone window")
        local workshopCommandSource = T.read("ProjectHoomans", "client",
            "PNC/UI/CommandHub/PNC_CommandHub_Workshop.lua")
        T.contains(workshopCommandSource, 'childID = "workshop"',
            "workshop command provider does not identify its child branch")
        T.contains(workshopCommandSource, "HasBaseAndStockpile",
            "workshop command provider lost its production gate")
        T.contains(workshopCommandSource, "UI_PNC_CommandHub_WorkshopHelp",
            "workshop command provider lost its tooltip key")
        T.contains(composition, "PNC/UI/CommandHub/PNC_CommandHub",
            "command hub is not in the client composition")
        T.contains(composition, "PNC/UI/Research/PNC_ResearchWindow",
            "research widget is not in the client composition")
        T.contains(composition, "PNC/UI/Workshop/PNC_WorkshopWindow",
            "workshop widget is not in the client composition")
        T.falsy(string.find(composition, "PNC/UI/Building/PNC_Building", 1, true),
            "retired Building widget remains in the client composition")
        T.falsy(string.find(composition, "PNC/UI/Orders/", 1, true),
            "legacy Orders UI is still in the client composition")

        local windowSource = T.read("ProjectHoomans", "client",
            "PNC/UI/CommandHub/PNC_CommandHub_Window.lua")
        T.contains(windowSource, "ChildController.Toggle",
            "command hub categories are not routed through the child controller")
        local coreWindowSource = T.read("PsychopatzCore", "client",
            "PsychopatzCore/UI/PsychopatzCommandHubWindow.lua")
        T.contains(coreWindowSource, "syncButtonStates()",
            "command hub does not refresh disabled tooltip state")
        local tooltipSource = T.read("PsychopatzCore", "client",
            "PsychopatzCore/UI/PsychopatzCommandHubTooltip.lua")
        T.contains(tooltipSource, "disabledTooltip",
            "command hub does not resolve disabled tooltip reasons")
        local Tooltip = T.load("PsychopatzCore", "client",
            "PsychopatzCore/UI/PsychopatzCommandHubTooltip.lua")
        T.equal(Tooltip.For({ tooltipFallback = "Normal help",
            disabledTooltip = { fallback = "Disabled reason" } }, nil, false),
            "Disabled reason", "shared tooltip resolver ignores disabled reason")
        T.contains(windowSource, "persistenceKey = \"PNC.CommandHub\"",
            "command hub geometry is not persisted")
        T.falsy(string.find(windowSource, "PNC_CommandHub_Window_Layout", 1, true),
            "legacy command hub layout is still referenced")
        T.falsy(string.find(composition, "PNC_CommandHub_ActionsWindow", 1, true),
            "legacy command hub action window is still composed")
        local commandHubSource = T.read("ProjectHoomans", "client",
            "PNC/UI/CommandHub/PNC_CommandHub.lua")
        local colonySource = T.read("ProjectHoomans", "client",
            "PNC/UI/CommandHub/PNC_CommandHub_Colony.lua")
        T.contains(commandHubSource, "pnc-command-hub-settings-toolbar",
            "colony settings were not moved to the title toolbar")
        T.contains(commandHubSource, "media/ui/MP/mp_ui_mods.png",
            "colony settings toolbar does not use the gear icon")
        T.contains(commandHubSource, "Toolbar.Sync(window)",
            "colony settings toolbar is not synchronized after installation")
        T.contains(commandHubSource, "PNC_CommandHub_Colony",
            "colony command provider is not in the command-hub composition")
        T.contains(colonySource, 'id = "colony"',
            "colony command provider does not register its root category")
        T.contains(colonySource, 'id = "provision_settings"',
            "colony command provider does not register provision settings")
        T.contains(colonySource, 'id = "change_name"',
            "colony command provider does not register change name")
        T.contains(colonySource, "PNC_ColonyNamePrompt",
            "change name does not use the shared colony name prompt")
        T.contains(colonySource, 'mode = "rename"',
            "change name does not open the prompt in rename mode")
        T.contains(colonySource, 'id = "change_banner"',
            "colony command provider does not register change banner")
        T.contains(colonySource, "PNC_FactionBannerEditor",
            "change banner does not use the shared faction banner editor")
        T.contains(colonySource, "SetFactionBanner",
            "change banner does not preserve the authoritative save request")
        T.contains(colonySource, "function Colony.Register",
            "colony command provider has no extension point for future settings")
        local childControllerSource = T.read("ProjectHoomans", "client",
            "PNC/UI/CommandHub/PNC_CommandHub_ChildController.lua")
        local childControllerBranchesSource = T.read("ProjectHoomans", "client",
            "PNC/UI/CommandHub/PNC_CommandHub_ChildController_Branches.lua")
        T.contains(childControllerSource, "CoreHub.Actions",
            "zone actions are not using the Core action window")
        T.falsy(string.find(childControllerSource, "Hub.ActionsUI", 1, true),
            "child controller still depends on the removed PNC action window")
        T.contains(childControllerBranchesSource, 'Controller.Register("events"',
            "colony journal is not managed by the child controller")
        T.contains(childControllerBranchesSource, "PNC.ColonyJournalUI",
            "child controller does not manage the colony journal instance")
        T.contains(childControllerBranchesSource, 'Controller.Register("colonist"',
            "colonist window is not managed by the child controller")
        T.contains(childControllerBranchesSource, "PNC.ColonistUI",
            "child controller does not manage the colonist instance")
        T.contains(childControllerBranchesSource, 'Controller.Register("storage"',
            "storage window is not managed by the child controller")
        T.contains(childControllerBranchesSource, "PNC.ColonyStorageUI",
            "child controller does not manage the storage instance")
        T.contains(childControllerBranchesSource, 'Controller.Register("base"',
            "base window is not managed by the child controller")
        T.contains(childControllerBranchesSource, "PNC.BaseUI",
            "child controller does not manage the Base instance")
        T.contains(childControllerBranchesSource, 'Controller.Register("colony"',
            "colony branch is not managed by the child controller")
        T.contains(childControllerBranchesSource, "PNC.ProvisionSettingsUI",
            "colony branch does not manage provision settings")
        local zoneSource = T.read("ProjectHoomans", "client",
            "PNC/UI/CommandHub/PNC_CommandHub_ZoneWindow.lua")
        T.contains(zoneSource, "CoreHub.Actions",
            "zone panels are not anchored to the Core action window")
        local workSource = T.read("ProjectHoomans", "client",
            "PNC/UI/CommandHub/PNC_CommandHub_WorkWindow.lua")
        local buildingWindowSource = T.read("ProjectHoomans", "client",
            "PNC/UI/Base/PNC_BaseWindow.lua")
        T.contains(buildingWindowSource, "WidgetWindow.Install",
            "Base window does not support detached widgets")
        T.contains(buildingWindowSource, "pnc-command-hub-base-widget",
            "Base window does not have a stable widget control id")
        T.contains(buildingWindowSource, "PNC.CommandHub.Base",
            "Base window does not persist its geometry independently")
        local buildingTabSource = T.read("ProjectHoomans", "client",
            "PNC/UI/Base/PNC_BaseBuildingCatalog.lua")
        T.contains(buildingTabSource, "building_debug_get_items",
            "building surface dropped its debug material action")
        T.contains(buildingTabSource, "CanUseDebug",
            "building surface dropped its debug availability gate")
        local registrySource = T.read("ProjectHoomans", "client",
            "PNC/UI/CommandHub/PNC_CommandHub_Registry.lua")
        local registryActionsSource = T.read("ProjectHoomans", "client",
            "PNC/UI/CommandHub/PNC_CommandHub_Registry_Actions.lua")
        local registryCategoriesSource = T.read("ProjectHoomans", "client",
            "PNC/UI/CommandHub/PNC_CommandHub_Registry_Categories.lua")
        local debugIntegrationSource = T.read("ProjectHoomans", "client",
            "PNC/Integrations/PNC_PsychopatzCoreDebug.lua")
        T.falsy(string.find(buildingTabSource, '"build_stockpile"', 1, true),
            "stockpile bootstrap leaked into the Building child UI")
        T.contains(registryCategoriesSource, 'id = "stockpile"',
            "stockpile bootstrap is not registered on the root hub")
        T.contains(registryActionsSource, 'Facility.BeginBuild(owner, "stockpile")',
            "root stockpile bootstrap bypasses the facility build protocol")
        T.contains(registryActionsSource, "stockpileBootstrapVisible",
            "root stockpile bootstrap does not own one-time visibility")
        T.falsy(string.find(registryCategoriesSource, 'id = "ai_debug"', 1, true),
            "AI Director audit remained in the Command Hub")
        T.falsy(string.find(registryActionsSource, "SocialDirectorDebug", 1, true),
            "Command Hub still owns Social Director debug routing")
        T.contains(debugIntegrationSource, 'id = "pnc.socialDirectorAudit"',
            "Social Director audit is missing from the Debug Hub integration")
        T.contains(debugIntegrationSource, 'surface = "global"',
            "Social Director audit is not explicitly scoped to the global Debug Hub")
        T.contains(workSource, "PsychopatzCore/UI/PsychopatzCommandHubOptions",
            "work window does not consume Core options")
        local settingsSource = T.read("ProjectHoomans", "client",
            "PNC/UI/CommandHub/PNC_CommandHub_SettingsWindow.lua")
        T.contains(settingsSource, "PsychopatzCore/UI/PsychopatzCommandHub",
            "settings window does not consume Core services")
        T.falsy(string.find(settingsSource, "PNC_CommandHub_Options", 1, true),
            "settings window still uses the removed options shim")
        T.falsy(string.find(settingsSource, "UI.CreateTextEntry", 1, true),
            "settings window still exposes redundant geometry fields")
        T.contains(settingsSource, "UI.CreateSlider",
            "settings window opacity is not using the shared slider")
        T.contains(settingsSource, "UI.SetLabelText",
            "settings labels can move when their dynamic text changes")
        T.contains(settingsSource, "SettingsUI.Open",
            "settings window is not reachable")
        T.contains(settingsSource, "onBranchToggle",
            "settings window cannot toggle action panel side")
        T.contains(settingsSource, "setStatus",
            "settings feedback is not routed through the status area")
        T.falsy(string.find(settingsSource, "ApplyGeometry", 1, true),
            "settings window still owns geometry application")
        T.falsy(string.find(settingsSource, "ResetGeometry", 1, true),
            "settings reset still owns geometry reset")
        local settingsLayoutSource = T.read("ProjectHoomans", "client",
            "PNC/UI/CommandHub/PNC_CommandHub_SettingsWindow_Layout.lua")
        T.contains(settingsLayoutSource, "onResponsiveLayout",
            "settings controls do not have responsive layout")
        T.contains(settingsLayoutSource, "Layout.SetBounds(self.statusLabel",
            "settings feedback is not positioned in the footer")
        local animationSource = T.read("ProjectHoomans", "client",
            "PNC/UI/AnimationStudio/PNC_AnimationStudio.lua")
        local animationTabSource = T.read("ProjectHoomans", "client",
            "PNC/UI/AnimationStudio/PNC_AnimationStudio_NPCClipsPanel.lua")
        T.contains(animationSource, "AnimationStudio",
            "Animation Studio does not expose its canonical root")
        T.contains(animationSource, "ISPNCAnimationStudioWindow",
            "Animation Studio does not expose its canonical window class")
        T.contains(animationSource, "ISTabPanel",
            "Animation Studio hub is missing its tab container")
        T.contains(animationSource, "self.clipsTab",
            "Animation Studio hub does not expose its Clips tab")
        T.contains(animationTabSource, "ISPNCNPCPresentationDebugAnimationTab",
            "Animation Studio does not expose its NPC clips panel")
        T.contains(animationTabSource, "Layout.SetBounds(self.search",
            "animation search field bypasses shared bounds")
        T.falsy(string.find(animationTabSource, "self.search:setX", 1, true),
            "animation search field still uses manual geometry")
        local animationSceneSource = T.read("ProjectHoomans", "client",
            "PNC/UI/AnimationStudio/PNC_AnimationStudio_ScenesTab.lua")
        T.contains(animationSceneSource, "Layout.SetBounds(p.gapEntry",
            "animation scene field bypasses shared bounds")
        T.falsy(string.find(animationSceneSource, "p.gapEntry:setX", 1, true),
            "animation scene field still uses manual geometry")
        local provisionSettingsSource = T.read("ProjectHoomans", "client",
            "PNC/UI/Provision/PNC_ProvisionSettingsWindow.lua")
        local provisionSettingsLayoutSource = T.read("ProjectHoomans", "client",
            "PNC/UI/Provision/PNC_ProvisionSettingsWindow_Layout.lua")
        T.contains(provisionSettingsSource, "WidgetWindow.Install",
            "provision settings does not support detachable widgets")
        T.contains(provisionSettingsSource, "owner = owner or window.owner",
            "provision settings does not retain its command-hub owner")
        T.contains(provisionSettingsLayoutSource, "Layout.Pixels",
            "provision settings layout is not scale-aware")
        T.contains(provisionSettingsSource, "UI.SetLabelText(self.statusLabel",
            "provision status label can jump after text changes")
        T.contains(provisionSettingsLayoutSource, "Layout.SetBounds(self.statusLabel",
            "provision status label bypasses shared bounds")
        T.falsy(string.find(provisionSettingsSource, "statusLabel:setName",
            1, true), "provision settings still mutates labels unsafely")
        local provisionRuleSource = T.read("ProjectHoomans", "client",
            "PNC/UI/Provision/PNC_ProvisionRulePanel.lua")
        T.contains(provisionRuleSource, "UI.SetLabelText(widget",
            "provision description labels can jump after wrapping")
        T.contains(provisionRuleSource, "Layout.SetBounds(row.panel",
            "provision rule panels bypass shared bounds")
        T.falsy(string.find(provisionRuleSource, "widget:setName",
            1, true), "provision rules still mutate labels unsafely")
        T.falsy(string.find(composition,
            "PNC/UI/Communities/ColonyManagement", 1, true),
            "legacy Colony Management remains in the client composition")
        T.contains(childControllerSource, "function Controller.Toggle",
            "command hub child toggling is not centralized")
        T.contains(childControllerSource, "function Controller.CloseAll",
            "command hub child cleanup is not centralized")
    end)

    T.test("command_hub_zone_actions", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "server" },
        })

        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
        }

        local player = {
            getUsername = function() return "Tester" end,
        }
        local region = {
            levels = { [0] = { rows = { [12] = { 12, 14 } } } },
        }

        local function newWorkService(prefix)
            local service = { Data = { zones = {} } }
            function service.CreateZone(args)
                local zone = {
                    id = prefix .. ":one", ownerType = args.ownerType,
                    ownerId = args.ownerId, enabled = true,
                }
                service.Data.zones[zone.id] = zone
                service.created = args
                return zone
            end
            function service.GetSnapshot(id) return { id = id } end
            function service.DeleteZone(id, reason)
                service.deleted = { id = id, reason = reason }
                service.Data.zones[id] = nil
                return true, "deleted"
            end
            return service
        end

        local lumber = newWorkService("lumber")
        local fishing = newWorkService("fishing")
        local corpseClear

        PNC = {
            CompanionCommands = {
                IsOwnedByPlayer = function(record, currentPlayer)
                    return record.ownerUsername == currentPlayer:getUsername()
                end,
            },
            Registry = {
                Data = {
                    lumberWorker = {
                        id = "lumberWorker", alive = true,
                        ownerUsername = "Tester",
                        allowedJobs = { Lumber = true, Fishing = true },
                    },
                    optedOut = {
                        id = "optedOut", alive = true,
                        ownerUsername = "Tester",
                        allowedJobs = { Lumber = false, Fishing = false },
                    },
                },
            },
            LumberService = lumber,
            FishingService = fishing,
            CorpseHaulService = {
                ClearConfiguration = function(currentPlayer, args)
                    corpseClear = { player = currentPlayer, args = args }
                    return true, "CORPSE_HAUL_ZONES_CLEARED"
                end,
            },
        }

        T.load("ProjectHoomans", "server",
            "PNC/Colony/ColonyManagement/PNC_ColonyManagement_ActionTasking.lua")
        local handle = PNC.ColonyManagement.Internal.handleTaskingAction

        local result = handle(player, { region = region }, "lumber_zone_set")
        T.truthy(result and result.ok, "lumber create action failed")
        T.equal(lumber.created.ownerId, "Tester", "lumber zone owner was not server-side")
        T.equal(lumber.created.npcIds[1], "lumberWorker",
            "authorized lumber worker was not assigned")
        T.equal(#lumber.created.npcIds, 1,
            "opted-out colonist was assigned to the lumber zone")

        result = handle(player, { region = region }, "lumber_zone_set")
        T.falsy(result and result.ok, "duplicate lumber zone was allowed")
        T.equal(result.reason, "ZONE_EXISTS", "wrong duplicate lumber reason")

        result = handle(player, {}, "lumber_zone_clear")
        T.truthy(result and result.ok, "lumber delete action failed")
        T.equal(lumber.deleted.id, "lumber:one", "wrong lumber zone was deleted")

        result = handle(player, { region = region }, "fishing_zone_set")
        T.truthy(result and result.ok, "fishing create action failed")
        T.equal(fishing.created.npcIds[1], "lumberWorker",
            "authorized fishing worker was not assigned")
        result = handle(player, {}, "fishing_zone_clear")
        T.truthy(result and result.ok, "fishing delete action failed")
        T.equal(fishing.deleted.id, "fishing:one", "wrong fishing zone was deleted")

        result = handle(player, { baseId = "base:one" },
            "corpse_haul_zones_clear")
        T.truthy(result and result.ok, "corpse clear action failed")
        T.equal(corpseClear.args.baseId, "base:one",
            "corpse clear did not preserve the active base")
    end)

    T.test("command_hub_zone_overlay", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local highlights = {}
        addAreaHighlightForPlayer = function(...)
            highlights[#highlights + 1] = { ... }
        end
        getSpecificPlayer = function()
            return { getPlayerNum = function() return 0 end }
        end

        local fishingCalls = {}
        PNC = {
            FishingZoneOverlay = {
                SetZone = function(zone, owner)
                    fishingCalls[#fishingCalls + 1] = { "set", zone, owner }
                    return true
                end,
                Clear = function(owner)
                    fishingCalls[#fishingCalls + 1] = { "clear", owner }
                    return true
                end,
            },
        }

        local Overlay = T.load("ProjectHoomans", "client",
            "PNC/UI/CommandHub/PNC_CommandHub_ZoneOverlay.lua")
        local region = { levels = { [0] = { rows = { [10] = { 10, 11 } } } } }

        T.truthy(Overlay.SetActive("lumber", { geometry = region }),
            "lumber overlay did not activate")
        Overlay.Render()
        T.equal(#highlights, 1, "lumber overlay did not render its region")
        T.equal(#fishingCalls, 1, "lumber activation did not clean fishing ownership")
        T.equal(fishingCalls[1][1], "clear", "wrong fishing cleanup operation")

        highlights = {}
        T.truthy(Overlay.SetActive("corpse_haul", {
            sourceRegion = region,
            destinationRegion = { levels = { [0] = { rows = { [10] = { 11, 12 } } } } },
        }), "corpse overlay did not activate")
        Overlay.Render()
        T.equal(#highlights, 3,
            "corpse overlay did not split source, destination, and overlap tiles")
        T.equal(highlights[1][2], 10,
            "corpse source-only tile was not rendered first")
        T.equal(highlights[2][2], 12,
            "corpse destination-only tile was not rendered separately")
        T.equal(highlights[3][2], 11,
            "corpse overlap tile was not rendered separately")
        T.near(highlights[3][7], 1.0,
            "corpse overlap tile did not use the conflict color")
        T.near(highlights[3][8], 0.12,
            "corpse overlap tile did not use the conflict color")

        highlights = {}
        PsychopatzCore = { UI = { GridRegionSelector = {
            IsWorldInputOwned = function() return true end,
        } } }
        Overlay.Render()
        T.equal(#highlights, 0,
            "zone overlay rendered while the region selector owned world input")
        PsychopatzCore = nil

        T.truthy(Overlay.SetActive("fishing", {
            valid = true, geometry = region,
        }), "fishing overlay did not activate")
        T.equal(fishingCalls[#fishingCalls][1], "set",
            "fishing activation did not delegate to fishing renderer")
        T.equal(fishingCalls[#fishingCalls][3], Overlay.OWNER,
            "fishing overlay owner was not scoped to the command hub")

        Overlay.Clear()
        T.equal(fishingCalls[#fishingCalls][1], "clear",
            "zone overlay did not clear its fishing renderer")
    end)

    T.test("companion_character_ownership", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local currentUUID = "char_new"
        local username = "Psychopatz"
        local records = {}
        local dirty = {}
        local broadcasts = 0

        local replacementPlayer = {
            getUsername = function() return username end,
            getOnlineID = function() return 55 end,
        }

        local oldCompanion = {
            id = "old_companion",
            alive = true,
            recruited = true,
            tacticalClass = "colonist",
            ownerUsername = username,
            ownerOnlineID = 55,
            ownerCharacterUUID = "char_dead",
            generation = {
                source = "starting_companion_trait",
                playerCharacterUUID = "char_dead",
            },
            orderSpec = {
                kind = "follow",
                ownerUsername = username,
                ownerOnlineID = 55,
                ownerCharacterUUID = "char_dead",
            },
            x = 10, y = 20, z = 0,
            runtime = { followOrderActive = true },
        }
        local currentCompanion = {
            id = "current_companion",
            alive = true,
            recruited = true,
            tacticalClass = "colonist",
            ownerUsername = username,
            ownerOnlineID = 55,
            ownerCharacterUUID = currentUUID,
            orderSpec = {
                kind = "follow",
                ownerUsername = username,
                ownerOnlineID = 55,
                ownerCharacterUUID = currentUUID,
            },
            x = 11, y = 20, z = 0,
            runtime = {},
        }
        records[oldCompanion.id] = oldCompanion
        records[currentCompanion.id] = currentCompanion

        PNC = {
            Const = {
                TACTICAL_CLASS_COLONIST = "colonist",
                ORDER_FOLLOW = "follow",
                ORDER_GUARD = "guard",
            },
            Core = {
                ResolvePlayerByOnlineID = function()
                    return replacementPlayer
                end,
                ResolvePlayerByUsername = function()
                    return replacementPlayer
                end,
            },
            Registry = {
                ForEach = function(callback)
                    for _, record in pairs(records) do callback(record) end
                end,
                GetLiveZombie = function() return nil end,
                MarkDirty = function(record, reason)
                    dirty[record.id] = reason
                end,
            },
            PlayerCharacters = {
                GetCharacterUUID = function(player)
                    return player == replacementPlayer and currentUUID or nil
                end,
                GetRegistryRecord = function(uuid)
                    if tostring(uuid) == "char_dead" then
                        return { uuid = "char_dead", status = "dead" }
                    end
                    if tostring(uuid) == currentUUID then
                        return { uuid = currentUUID, status = "active" }
                    end
                    return nil
                end,
            },
            OrderSystem = {
                SetOrder = function(record, order)
                    record.orderSpec = order
                end,
            },
            Network = {
                BroadcastRecord = function()
                    broadcasts = broadcasts + 1
                end,
            },
            BehaviorCommon = {},
        }

        -- The shared owner resolver must reject a replacement survivor even when
        -- username and online ID are identical to the dead character's session.
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Behaviors/PNC_Behavior_Common.lua"
        )
        T.equal(PNC.BehaviorCommon.GetOwner(oldCompanion), nil,
            "replacement character inherited old companion by username/online id")
        T.equal(PNC.BehaviorCommon.GetOwner(currentCompanion), replacementPlayer,
            "current character could not resolve its own companion")

        -- Singleplayer IsoPlayer:updateUsername() mutates player:getUsername() from
        -- "Bob" to Forename+Surname on IngameState.enter(). A durable character UUID
        -- match must still resolve the live owner even when username drifted.
        local spDriftedCompanion = {
            id = "npc_sp_drifted",
            alive = true,
            recruited = true,
            ownerUsername = "Bob",
            ownerOnlineID = 7,
            ownerCharacterUUID = currentUUID,
            orderSpec = {
                kind = "follow",
                ownerUsername = "Bob",
                ownerOnlineID = 7,
                ownerCharacterUUID = currentUUID,
            },
            runtime = {},
        }
        PNC.PlayerCharacters.RuntimeByUUID = { [currentUUID] = replacementPlayer }
        T.equal(PNC.BehaviorCommon.GetOwner(spDriftedCompanion), replacementPlayer,
            "durable character UUID match must resolve owner despite SP username drift")
        local spNoOnlineIdCompanion = {
            id = "npc_sp_no_online_id",
            alive = true,
            recruited = true,
            ownerUsername = "Bob",
            ownerOnlineID = nil,
            ownerCharacterUUID = currentUUID,
            orderSpec = {
                kind = "follow",
                ownerUsername = "Bob",
                ownerCharacterUUID = currentUUID,
            },
            runtime = {},
        }
        T.equal(PNC.BehaviorCommon.GetOwner(spNoOnlineIdCompanion), replacementPlayer,
            "RuntimeByUUID fallback must resolve owner when onlineID is nil and username drifted")

        -- Migration for an already-affected save: once the replacement character is
        -- bound, personal ownership attached to a dead/retired character UUID is
        -- released without deleting the NPC. The old survivor remains a world/faction
        -- NPC but no longer follows the new character.
        T.load(
            "ProjectHoomans",
            "server",
            "PNC/Companions/DebugCompanionRecruit/PNC_DebugCompanionRecruit_Ownership.lua"
        )
        local released = PNC.Recruitment.ReconcileCharacterOwnership(
            replacementPlayer,
            currentUUID
        )
        T.equal(released, 1,
            "stale dead-character companion ownership was not reconciled")
        T.equal(oldCompanion.recruited, false,
            "old companion remained personally recruited to replacement survivor")
        T.equal(oldCompanion.ownerUsername, nil,
            "old companion retained username ownership")
        T.equal(oldCompanion.ownerOnlineID, nil,
            "old companion retained session online-id ownership")
        T.equal(oldCompanion.ownerCharacterUUID, nil,
            "old companion retained dead character UUID ownership")
        T.equal(oldCompanion.orderSpec.kind, "guard",
            "old companion kept following the replacement survivor")
        T.equal(currentCompanion.recruited, true,
            "current character companion was incorrectly released")
        T.equal(currentCompanion.ownerCharacterUUID, currentUUID,
            "current character companion ownership changed")
        T.equal(broadcasts, 1,
            "ownership migration did not publish the changed old companion")
        T.truthy(dirty[oldCompanion.id] ~= nil,
            "ownership migration was not persisted")
    end)

    T.test("companion_command_interaction", function()
        -- uses shared kernel T
        local SHARED = T.path("ProjectHoomans", "shared", "")
        local CLIENT = T.path("ProjectHoomans", "client", "")
        local CORE_CLIENT = T.path(
            "PsychopatzCore", "common_client", ""
        )
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "client" },
            { "ProjectHoomans", "common_lua" },
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "common_client" },
        })

        local now = 1000
        local messages = {}
        local playerSpeech = {}
        local npcSpeech = {}
        local player = {
            getUsername = function() return "alice" end,
            isDead = function() return false end,
            Say = function(_, text) playerSpeech[#playerSpeech + 1] = text end,
        }
        local target = { id = "npc-one", name = "Morgan" }
        local body = {
            isDead = function() return false end,
            Say = function(_, text) npcSpeech[#npcSpeech + 1] = text end,
        }

        getTimeInMillis = function() return now end
        getText = function(key) return key end
        getSpecificPlayer = function() return player end
        Events = {
            OnTick = { Add = function() end },
        }

        PNC = {
            Core = {
                Now = function() return now end,
            },
            Registry = {
                GetLiveZombie = function(id)
                    return id == target.id and body or nil
                end,
            },
            NPCIdentityPresentation = {
                GetName = function(value) return value.name or value.id end,
            },
            Network = { ClientState = {} },
        }

        package.preload["PNC/Knowledge/PNC_NPCIdentityPresentation"] = function()
            return PNC.NPCIdentityPresentation
        end
        package.preload["PNC/Audio/PNC_PlayerSpeech"] = function()
            PNC.PlayerSpeech = {
                Speak = function(actor, text)
                    actor:Say(text)
                    return true
                end,
            }
            return PNC.PlayerSpeech
        end

        local EventBus = require "PsychopatzCore/Events/PC_EventBus"
        local Message = require "PsychopatzCore/Conversation/PsychopatzConversationMessage"
        local Client = require "PsychopatzCore/Conversation/PsychopatzSocialFlavorClient"
        EventBus.subscribe(Message.EVENT_TYPE, function(message)
            messages[#messages + 1] = message
        end, "companion-command-interaction-message")

        T.load(SHARED .. "PNC/ConvoEngine/Dialogue/ResponseCatalog.lua")
        require("tests.dialogue_test_loader").loadAll()
        T.load(SHARED .. "PNC/ConvoEngine/Dialogue/RealizationAuthority.lua")
        T.load(SHARED .. "PNC/ConvoEngine/CompanionSpeech.lua")
        T.load(CLIENT .. "PNC/Commands/PNC_CompanionCommandPresentation.lua")

        Client.Reset()
        T.truthy(Client.Enqueue({
            eventID = "ambient-before-command",
            text = "ambient chatter",
            family = "ambient",
            speakerID = "npc-ambient",
            priority = 35,
            weight = 9999,
        }), "ambient control line was not queued")
        local accepted = PNC.CompanionCommandPresentation.ShowCommandInteraction(
            player,
            "camp",
            target,
            { target },
            "valid",
            {
                origin = "companion_emote",
                commandID = "camp",
                requestID = "camp-exchange-1",
                playerActor = player,
                target = target,
                targets = { target },
            }
        )
        T.equal(accepted, true, "interactive command was not queued")
        local queue = Client.GetQueueSnapshot()
        T.equal(#queue, 3, "player and NPC lines did not share the queue")
        T.equal(queue[2].priority, 100, "interaction did not use top priority")
        T.equal(queue[2].weight, 100, "interaction did not use interaction weight")
        T.equal(queue[3].priority, 100, "NPC response lost interaction priority")
        T.equal(#playerSpeech, 0, "player spoke before queue delivery")
        T.equal(#npcSpeech, 0, "NPC spoke before queue delivery")

        T.truthy(Client.Pump(now), "player line was not delivered")
        T.truthy(Client.Pump(now), "NPC line was not delivered")
        T.equal(#messages, 2, "queue did not publish both interaction messages")
        T.equal(messages[1].speakerKind, "player", "player line speaker kind")
        T.equal(messages[2].speakerKind, "npc", "NPC line speaker kind")
        T.equal(messages[2].presentationState.tts, true,
            "queued NPC canned reply remains eligible for shared TTS")
        T.equal(#playerSpeech, 1, "queued player line was not spoken")
        T.equal(#npcSpeech, 1, "queued NPC line was not spoken")

        EventBus.clearOwner("companion-command-interaction-message")
    end)

    T.test("companion_commands", function()
        -- uses shared kernel T
        local SHARED_ROOT =
            T.path("ProjectHoomans", "shared", "PNC/Core/Commands/")
        local CLIENT_ROOT =
            T.path("ProjectHoomans", "client", "PNC/")

        local records = {}
        local broadcasts = {}
        local marked = {}
        local liveBodies = {}
        local sentHome = {}
        local releasedWorkers = {}
        local activeLease
        local fishingJob
        local cancelledTaskCount = 0
        local cancelledFishingCount = 0
        local manualProvisionRequests = 0
        local manualCorpseHaulRequests = 0
        local encounterIntentCalls = {}
        local validatedCampOrigin
        local validatedCampRadius

        local roomHint = {
            version = 1,
            source = "client_loaded_rooms",
            kind = "camp_site",
            scope = "room",
            siteScope = "room",
            siteID = "room:test-building:test-room",
            roomID = "test-room",
            buildingID = "test-building",
            roomType = "BEDROOM",
            roomBounds = { minX = 0, minY = 0, maxX = 10, maxY = 10, z = 0 },
            x = 4.5,
            y = 2.5,
            z = 0,
            radius = 32,
            score = 1,
        }
        local campfireHint = {
            version = 1,
            source = "client_loaded_campfire",
            kind = "campfire",
            scope = "campfire",
            siteScope = "campfire",
            campfireID = "campfire@test",
            x = 4.5,
            y = 2.5,
            z = 0,
            radius = 32,
            score = 1,
        }

        local function companion(id, owner, x)
            return {
                id = id,
                alive = true,
                tacticalClass = "colonist",
                recruited = true,
                ownerUsername = owner,
                ownerOnlineID = owner == "alice" and 7 or 8,
                affiliation = {
                    factionID = owner == "alice"
                        and "faction_alice" or "faction_bob",
                },
                presenceState = "live",
                x = x or 0,
                y = 0,
                z = 0,
                runtime = {},
            }
        end

        records.owned = companion("owned", "alice", 2)
        records.owned_second = companion("owned_second", "alice", 6)
        records.other_owner = companion("other_owner", "bob", 2)
        records.far = companion("far", "alice", 40)
        records.abstract = companion("abstract", "alice", 2)
        records.abstract.presenceState = "abstract"
        records.neutral = companion("neutral", "alice", 2)
        records.neutral.tacticalClass = "neutral"
        records.neutral.recruited = false

        PNC = {
            Const = {
                TACTICAL_CLASS_COLONIST = "colonist",
                PRESENCE_LIVE = "live",
                ORDER_FOLLOW = "follow",
                ORDER_CAMP = "camp",
                ORDER_GUARD = "guard",
                CAMP_RADIUS = 3,
                COMPANION_COMMAND_RADIUS = 20,
                ATTACK_TYPE_AUTO = "auto",
                ATTACK_TYPE_MELEE = "melee",
                ATTACK_TYPE_RANGED = "ranged",
                ATTACK_TYPE_NONE = "none",
            },
            Core = {
                IsAuthority = function() return true end,
                Now = function() return 1234 end,
                DistanceSq = function(x1, y1, x2, y2)
                    local dx = x2 - x1
                    local dy = y2 - y1
                    return dx * dx + dy * dy
                end,
            },
            ConvoEngine = {
                CombatEncounterIntent = {
                    Resolve = function(record, intent, eventRef, source, now)
                        encounterIntentCalls[#encounterIntentCalls + 1] = {
                            id = record and record.id,
                            intent = intent,
                            eventRef = eventRef,
                            source = source,
                            now = now,
                        }
                        return eventRef == "horde:active", intent
                    end,
                },
                CampSiteResolver = {
                    ValidateClientSite = function(target, context)
                        validatedCampOrigin = context and context.selectionOrigin
                        validatedCampRadius = target and target.radius
                        local hint = target and target.clientHint
                        if type(hint) ~= "table" then
                            return nil, "camp_site_hint_required"
                        end
                        return {
                            kind = "camp_site",
                            scope = hint.scope or hint.siteScope or "room",
                            siteScope = hint.siteScope or hint.scope or "room",
                            siteID = hint.siteID,
                            roomID = hint.roomID,
                            buildingID = hint.buildingID,
                            roomType = hint.roomType,
                            roomBounds = hint.roomBounds,
                            campfireID = hint.campfireID,
                            x = hint.x,
                            y = hint.y,
                            z = hint.z,
                            label = hint.scope == "campfire"
                                and "campfire" or "bedroom",
                            risk = hint.scope == "campfire"
                                and "exposed" or "sheltered",
                            radius = 3,
                            resourceRadius = 12,
                            stopDistance = hint.scope == "campfire"
                                and 1.25 or 0.7,
                        }
                    end,
                },
            },
            Registry = {
                Get = function(id) return records[tostring(id)] end,
                GetLiveZombie = function(id) return liveBodies[tostring(id)] end,
                ForEach = function(callback)
                    local id
                    local record
                    for id, record in pairs(records) do callback(record, id) end
                end,
                MarkDirty = function(record, domain)
                    marked[#marked + 1] = { id = record.id, domain = domain }
                end,
            },
            OrderSystem = {
                SetOrder = function(record, orderSpec)
                    record.orderSpec = orderSpec
                end,
            },
            Network = {
                BroadcastRecord = function(record, reason)
                    broadcasts[#broadcasts + 1] = {
                        id = record.id,
                        reason = reason,
                    }
                end,
            },
            Equipment = {
                Describe = function(record)
                    return {
                        combatModeResolved = record.weaponMode,
                        weaponStatus = tostring(record.weaponMode) .. "_ready",
                    }
                end,
            },
            HomeDutyService = {
                SendHome = function(record, _, reason, options)
                    sentHome[#sentHome + 1] = {
                        id = record.id,
                        reason = reason,
                        options = options,
                    }
                    return true, "RETURNING_HOME"
                end,
            },
            WorkService = {
                Commands = {
                    ReleaseWorker = function(id, reason)
                        releasedWorkers[#releasedWorkers + 1] = {
                            id = id,
                            reason = reason,
                        }
                        records[tostring(id)].runtime.workOrderId = nil
                        return true
                    end,
                },
            },
            ProvisionScheduler = {
                RequestManual = function(record)
                    manualProvisionRequests = manualProvisionRequests + 1
                    record.manualProvisionRequested = true
                    return true, "provision_grabbed"
                end,
            },
            CorpseHaulService = {
                RequestManual = function(record)
                    manualCorpseHaulRequests = manualCorpseHaulRequests + 1
                    record.manualCorpseHaulRequested = true
                    return true, "CORPSE_HAUL_ORDER_FORCED"
                end,
            },
        }
        PNC.ConvoEngine = PNC.ConvoEngine or {}

        T.load(SHARED_ROOT .. "PNC_CompanionCommandRegistry.lua")
        T.load(SHARED_ROOT .. "PNC_CompanionCommandDefinitions.lua")
        T.load("ProjectHoomans", "shared",
            "PNC/ConvoEngine/Dialogue/ResponseCatalog.lua")
        T.load("ProjectHoomans", "shared",
            "PNC/ConvoEngine/Dialogue/RealizationAuthority.lua")
        T.load("ProjectHoomans", "shared",
            "PNC/ConvoEngine/CompanionSpeech.lua")
        T.truthy(PNC.CompanionCommands.Get("manual_eat"),
            "manual eat command is registered")
        T.truthy(PNC.CompanionCommands.Get("manual_drink"),
            "manual drink command is registered")
        T.truthy(PNC.CompanionCommands.Get("manual_refill"),
            "manual water refill command is registered")
        T.truthy(PNC.CompanionCommands.Get("manual_sleep"),
            "manual sleep command is registered")
        T.truthy(PNC.CompanionCommands.Get("manual_provision"),
            "manual provision command is registered")
        T.truthy(PNC.CompanionCommands.Get("manual_corpse_haul"),
            "manual corpse haul command is registered")
        T.truthy(string.find(
            PNC.CompanionCommands.Get("camp").llmDescription,
            "stay here for now",
            1,
            true
        ), "camp command intent metadata is registered")
        T.truthy(string.find(
            PNC.CompanionCommands.Get("camp").llmDescription,
            "room or campfire",
            1,
            true
        ), "camp command site metadata is registered")
        T.equal(PNC.CompanionCommands.Get("manual_sleep").contextOnly, true,
            "manual sleep stays out of the radial command list")
        require("tests.dialogue_test_loader").loadAll()
        local playerCommand = PNC.ConvoEngine.CompanionSpeech.ResolvePlayerCommand(
            "follow",
            "valid",
            {
                requestID = "command-semantic-1",
                renderTokens = { name = "Walker Sage", names = "Walker Sage" },
            }
        )
        T.truthy(playerCommand, "built-in player semantic realization missing")
        T.equal(playerCommand.realizationID, "co_pl_fol_n",
            "player command meaning is selected by the semantic pool")
        T.equal(playerCommand.responsePlanID, "semantic.command.player",
            "player command carries its semantic response plan")
        T.equal(playerCommand.contentOwner,
            "projecthoomans.dialogue_content.commands_emotes",
            "player command wording has canonical Dialogue Content ownership")
        T.truthy(string.find(playerCommand.fallback, "Walker Sage", 1, true),
            "player command realization omitted companion name")

        local campNone = PNC.ConvoEngine.CompanionSpeech.ResolvePlayerCommand(
            "camp", "none", { requestID = "command-semantic-2" }
        )
        T.equal(campNone.realizationID, "co_pl_cmp_none",
            "camp without a site keeps the semantic none outcome")
        T.equal(campNone.fallback, "...",
            "camp without an NPC retains the accepted ellipsis wording")

        local npcReply = PNC.ConvoEngine.CompanionSpeech.ResolveNPCCommand(
            "camp", "invalid", { requestID = "command-semantic-3" }
        )
        T.equal(npcReply.realizationID, "co_rp_cmp_inv",
            "NPC command rejection uses the semantic rejection variant")
        local campReplyText = string.lower(tostring(npcReply.fallback or ""))
        T.truthy(
            string.find(campReplyText, "safe", 1, true)
                or string.find(campReplyText, "shelter", 1, true)
                or string.find(campReplyText, "campfire", 1, true)
                or string.find(campReplyText, "exposed", 1, true)
                or string.find(campReplyText, "open", 1, true)
                or string.find(campReplyText, "danger", 1, true),
            "camp rejection realization explains why the selected site is unsafe")

        local player = {
            getUsername = function() return "alice" end,
            getOnlineID = function() return 7 end,
            getX = function() return 0 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
            isDead = function() return false end,
        }

        liveBodies.owned = {
            isDead = function() return false end,
            getX = function() return 3.5 end,
            getY = function() return 1.5 end,
            getZ = function() return 0 end,
        }
        liveBodies.owned_second = {
            isDead = function() return false end,
            getX = function() return 6 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
        }

        -- Single-player factions use the slot account key, not the display username.
        PNC.PlayerCharacters = {
            GetCharacterUUID = function() return "char_alice" end,
            Registry = {
                byUUID = {
                    char_alice = {
                        accountKey = "sp_slot_0",
                        accountIdentity = "alice",
                    },
                },
            },
        }
        PNC.TaskLeaseService = {
            ForNPC = function(id)
                return activeLease and activeLease.npcId == id
                    and activeLease or nil
            end,
        }
        PNC.Tasking = {
            Commands = {
                CancelForNPC = function(id)
                    cancelledTaskCount = cancelledTaskCount + 1
                    activeLease = nil
                    return true, "LEASE_RELEASED"
                end,
            },
        }
        PNC.FishingService = {
            GetJob = function(id)
                return fishingJob and fishingJob.npcId == id and fishingJob or nil
            end,
            CancelJob = function(id)
                cancelledFishingCount = cancelledFishingCount + 1
                fishingJob.active = false
                return true, "fishing_task_cancelled"
            end,
        }
        PNC.EntityRef = {
            ForPlayerIdentity = function(account, uuid)
                return "player:" .. tostring(account) .. ":" .. tostring(uuid)
            end,
        }
        PNC.Factions = {
            Registry = {
                byID = {
                    faction_alice = {
                        ownerPlayerKey = "player:sp_slot_0:char_alice",
                        playerMemberKeys = {
                            ["player:sp_slot_0:char_alice"] = true,
                        },
                    },
                },
            },
            Get = function(id)
                return PNC.Factions.Registry.byID[id]
            end,
        }
        records.owned.affiliation = { factionID = "faction_alice" }
        T.equal(PNC.CompanionCommands.IsOwnedByPlayer(records.owned, player),
            true, "single-player faction ownership uses canonical account key")

        local combatAffected, combatReason = PNC.CompanionCommands.Execute(player, {
            id = "owned",
            commandID = "combat_engage",
            encounterEpisodeID = "horde:active",
        })
        T.equal(combatAffected, 1,
            "valid transient combat intent affects exactly one owned companion")
        T.equal(combatReason, "commanded",
            "successful transient intent uses the normal companion command receipt")
        T.equal(encounterIntentCalls[1].eventRef, "horde:active",
            "server command forwards active encounter identity")
        T.equal(encounterIntentCalls[1].source, "semantic_command",
            "server command records semantic source")
        T.equal(records.owned.attackType, nil,
            "transient combat command never mutates permanent attackType")

        local staleAffected, staleReason = PNC.CompanionCommands.Execute(player, {
            id = "owned",
            commandID = "combat_hold",
            encounterEpisodeID = "horde:stale",
        })
        T.equal(staleAffected, 0, "stale tactical command is rejected")
        T.equal(staleReason, "hold",
            "stubbed encounter owner surfaces rejected stale result without order mutation")

        PNC.FacilityJobs = {
            ToggleManual = function()
                return false, "WATER_CONTAINER_FULL"
            end,
        }
        local manualRefillAffected, manualRefillReason = PNC.CompanionCommands.Execute(
            player, { id = "owned", commandID = "manual_refill" })
        T.equal(manualRefillAffected, 0,
            "manual refill rejection reports no affected companion")
        T.equal(manualRefillReason, "WATER_CONTAINER_FULL",
            "manual refill preserves the facility rejection reason")
        PNC.FacilityJobs = nil

        T.equal(#PNC.CompanionCommands.List(), 22, "registered command count")
        T.equal(PNC.CompanionCommands.Get("scavenge_nearby").clientOnly, true,
            "scavenge command opens its client setup UI")
        T.equal(#PNC.CompanionCommands.ListGroups(), 3,
            "registered command group count")

        local provisionAffected, provisionReason = PNC.CompanionCommands.Execute(player, {
            id = "owned",
            commandID = "manual_provision",
        })
        T.equal(provisionAffected, 1, "manual provision command target count")
        T.equal(provisionReason, "commanded", "manual provision command result")
        T.equal(manualProvisionRequests, 1,
            "manual provision uses the provision scheduler")
        T.equal(records.owned.manualProvisionRequested, true,
            "manual provision targets the selected companion")

        local corpseAffected, corpseReason = PNC.CompanionCommands.Execute(player, {
            id = "owned",
            commandID = "manual_corpse_haul",
        })
        T.equal(corpseAffected, 1, "manual corpse haul command target count")
        T.equal(corpseReason, "commanded", "manual corpse haul command result")
        T.equal(manualCorpseHaulRequests, 1,
            "manual corpse haul uses the corpse haul service")
        T.equal(records.owned.manualCorpseHaulRequested, true,
            "manual corpse haul targets the selected companion")

        local requestManual = PNC.CorpseHaulService.RequestManual
        PNC.CorpseHaulService.RequestManual = function()
            return false, "NPC_NOT_AT_HOME"
        end
        local rejectedCorpseAffected, rejectedCorpseReason =
            PNC.CompanionCommands.Execute(player, {
                id = "owned", commandID = "manual_corpse_haul",
            })
        T.equal(rejectedCorpseAffected, 0,
            "manual corpse rejection reports no affected companion")
        T.equal(rejectedCorpseReason, "NPC_NOT_AT_HOME",
            "manual corpse rejection preserves the service reason")
        PNC.CorpseHaulService.RequestManual = requestManual
        T.equal(
            PNC.CompanionCommands.GetAttackTypeDefinition("auto").icon,
            "media/ui/Emotes/PNC_EmoteAttackAuto.png",
            "auto attack icon"
        )
        T.equal(
            PNC.CompanionCommands.GetAttackTypeDefinition("melee").icon,
            "media/ui/Emotes/PNC_EmoteAttackMelee.png",
            "melee attack icon"
        )
        T.equal(
            PNC.CompanionCommands.GetAttackTypeDefinition("ranged").icon,
            "media/ui/Emotes/PNC_EmoteAttackRanged.png",
            "ranged attack icon"
        )
        local affected, reason = PNC.CompanionCommands.Execute(player, {
            id = "owned",
            commandID = "stay",
        })
        T.equal(affected, 1, "targeted companion command")
        T.equal(reason, "commanded", "targeted companion result")
        T.equal(records.owned.orderSpec.kind, "guard", "stay order")
        T.equal(records.owned.orderSpec.x, 3.5, "stay live-body anchor x")
        T.equal(records.owned.orderSpec.y, 1.5, "stay live-body anchor y")

        affected, reason = PNC.CompanionCommands.Execute(player, {
            id = "owned",
            commandID = "camp",
            campSiteHint = roomHint,
        })
        T.equal(affected, 1, "room camp command target count")
        T.equal(reason, "commanded", "room camp command result")
        T.equal(records.owned.orderSpec.kind, "camp", "room camp order")
        T.equal(records.owned.orderSpec.x, roomHint.x, "room camp hint anchor x")
        T.equal(records.owned.orderSpec.y, roomHint.y, "room camp hint anchor y")
        T.equal(records.owned.orderSpec.radius, 3, "indoor camp order radius")
        T.equal(records.owned.orderSpec.scope, "room", "room camp scope")
        T.equal(records.owned.orderSpec.siteID, roomHint.siteID,
            "room camp keeps authoritative site identity")
        T.equal(validatedCampOrigin, player,
            "server camp validation incorrectly used the companion as origin")
        T.equal(validatedCampRadius, 32,
            "camp validation confused command range with site discovery range")

        affected, reason = PNC.CompanionCommands.Execute(player, {
            id = "owned",
            commandID = "camp",
            campSiteHint = campfireHint,
        })
        T.equal(affected, 1, "campfire player camp command target count")
        T.equal(reason, "commanded", "campfire player camp command result")
        T.equal(records.owned.orderSpec.scope, "campfire", "campfire camp scope")
        T.equal(records.owned.orderSpec.campfireID, campfireHint.campfireID,
            "campfire camp keeps the authoritative fire identity")

        local priorCampOrder = records.owned.orderSpec
        affected, reason = PNC.CompanionCommands.Execute(player, {
            id = "owned",
            commandID = "camp",
        })
        T.equal(affected, 0, "camp without a client site hint is rejected")
        T.equal(reason, "camp_site_hint_required",
            "camp without a hint reports the bounded admission reason")
        T.equal(records.owned.orderSpec, priorCampOrder,
            "missing camp hint does not replace the existing order")

        -- Faction behavior is a server-owned order producer, not a player command.
        -- It remains able to create an outdoor camp order when its policy requires it.
        PNC.OrderSystem.SetOrder(records.neutral, {
            kind = "camp", x = 2, y = 2, z = 0,
        })
        T.equal(records.neutral.orderSpec.kind, "camp",
            "faction-owned order path can override the player camp restriction")

        affected, reason = PNC.CompanionCommands.Execute(player, {
            id = "owned",
            commandID = "camp",
            campSiteHint = roomHint,
        })
        T.equal(affected, 1, "camp command target count")
        T.equal(reason, "commanded", "camp command result")
        T.equal(records.owned.orderSpec.kind, "camp", "camp order")
        T.equal(records.owned.orderSpec.x, roomHint.x, "camp room anchor x")
        T.equal(records.owned.orderSpec.y, roomHint.y, "camp room anchor y")
        T.equal(records.owned.orderSpec.radius, 3, "camp order radius")

        -- Server-owned negative permission controls: rejected requests must not
        -- replace orders or broadcast a dirty authoritative state.
        local neutralOrderBeforeDenied = records.neutral.orderSpec
        local otherOwnerOrderBeforeDenied = records.other_owner.orderSpec
        local markedBeforeDenied = #marked
        local broadcastsBeforeDenied = #broadcasts
        affected, reason = PNC.CompanionCommands.Execute(player, {
            id = "neutral",
            commandID = "follow",
        })
        T.equal(affected, 0, "neutral NPC command rejected")
        T.equal(reason, "not_companion", "neutral rejection reason")

        affected, reason = PNC.CompanionCommands.Execute(player, {
            id = "other_owner",
            commandID = "follow",
        })
        T.equal(affected, 0, "other player's companion rejected")
        T.equal(reason, "not_owner", "ownership rejection reason")

        for _, rejected in ipairs({
            { id = "neutral", reason = "not_companion" },
            { id = "other_owner", reason = "not_owner" },
        }) do
            affected, reason = PNC.CompanionCommands.Execute(player, {
                id = rejected.id,
                commandID = "stay",
            })
            T.equal(affected, 0, "unauthorized stay rejected by production server")
            T.equal(reason, rejected.reason, "unauthorized stay reason is preserved")
        end
        T.equal(records.neutral.orderSpec, neutralOrderBeforeDenied,
            "server rejection does not replace neutral NPC order")
        T.equal(records.other_owner.orderSpec, otherOwnerOrderBeforeDenied,
            "server rejection does not replace other owner's order")
        T.equal(#marked, markedBeforeDenied,
            "server rejection produces no authoritative dirty writes")
        T.equal(#broadcasts, broadcastsBeforeDenied,
            "server rejection produces no record broadcasts")

        affected, reason = PNC.CompanionCommands.Execute(player, {
            commandID = "attack_ranged",
            scope = "closest",
            radius = 200,
        })
        T.equal(affected, 1, "closest command affects one nearby companion")
        T.equal(records.owned.orderSpec.kind, "camp",
            "attack type changed movement order")
        T.equal(records.owned.weaponMode, "ranged", "ranged attack mode")
        T.equal(records.owned.attackType, "ranged", "ranged attack type")
        T.equal(records.owned_second.attackType, nil,
            "closest attack type changed a second companion")
        T.equal(records.owned.runtime.combatModeResolved, "ranged",
            "attack type equipment state refresh")
        T.equal(records.far.attackType, nil, "bulk radius bypassed server maximum")
        T.equal(records.abstract.attackType, nil, "abstract companion was commanded")
        affected, reason = PNC.CompanionCommands.Execute(player, {
            commandID = "attack_auto",
            scope = "group",
        })
        T.equal(affected, 0, "group attack type was accepted")
        T.equal(reason, "personalized_command",
            "group attack type rejection reason")
        affected, reason = PNC.CompanionCommands.Execute(player, {
            commandID = "attack_none",
            scope = "group",
        })
        T.equal(affected, 2, "group attack_none applies to all nearby companions")
        T.equal(records.owned.attackType, "none", "group attack_none updated closest companion")
        T.equal(records.owned_second.attackType, "none", "group attack_none updated second companion")
        records.owned.attackType = "auto"
        records.owned_second.attackType = "auto"
        records.owned.orderSpec = { kind = "follow" }
        records.owned_second.orderSpec = { kind = "follow" }
        affected, reason = PNC.CompanionCommands.Execute(player, {
            commandID = "attack_none",
            scope = "closest",
        })
        T.equal(affected, 2, "closest attack_none cascades to whole following squad")
        T.equal(records.owned.attackType, "none", "squad follower effect updated primary follower")
        T.equal(records.owned_second.attackType, "none", "squad follower effect updated second follower")
        affected, reason = PNC.CompanionCommands.Execute(player, {
            id = "owned",
            commandID = "scavenge_nearby",
        })
        T.equal(affected, 0, "server executed client-only scavenge command")
        T.equal(reason, "client_action_required",
            "client-only scavenge rejection reason")
        affected, reason = PNC.CompanionCommands.Execute(player, {
            commandID = "follow",
            scope = "group",
        })
        T.equal(affected, 2, "group movement command target count")
        T.equal(records.owned.orderSpec.kind, "follow",
            "group follow did not update closest companion")
        T.equal(records.owned_second.orderSpec.kind, "follow",
            "group follow did not update second companion")
        -- Abstract Follow Me remains radio-gated for immersion. Without the relay the
        -- order is rejected; with both radios active it is accepted while the NPC is
        -- still abstract, so the abstract movement tick can chase the player.
        affected, reason = PNC.CompanionCommands.Execute(player, {
            id = "abstract",
            commandID = "follow",
        })
        T.equal(affected, 0, "abstract Follow Me bypassed the radio relay")
        T.equal(reason, "not_live", "abstract Follow Me radio rejection reason")

        PNC.CommandRelayGate = {
            RELAY = "radio_relay",
            PlayerRadioActive = function() return true end,
            IsWithinRadioRange = function() return true end,
            Evaluate = function() return true, "radio_relay" end,
        }
        local savedRadioDeviceState = PsychopatzCore and PsychopatzCore.RadioDeviceState or nil
        PsychopatzCore = PsychopatzCore or {}
        PsychopatzCore.RadioDeviceState = {
            FindActivePlayerDevice = function() return {} end,
        }
        Equipment = {
            RadioGear = {
                HasEquipped = function(record)
                    return record == records.abstract
                end,
            },
        }
        affected, reason = PNC.CompanionCommands.Execute(player, {
            id = "abstract",
            commandID = "follow",
        })
        T.equal(affected, 1, "radio-relayed abstract Follow Me was rejected: "
            .. tostring(reason))
        T.equal(reason, "commanded", "radio-relayed abstract Follow Me result")
        T.equal(records.abstract.orderSpec.kind, "follow",
            "radio-relayed abstract Follow Me did not install a follow order")
        PNC.CommandRelayGate = nil
        PsychopatzCore.RadioDeviceState = savedRadioDeviceState
        Equipment = nil

        -- Group camp consumes the client-discovered candidate ids, then applies the
        -- server's live/materialized/radius gate. Abstract and far followers remain
        -- on their existing follow order instead of receiving a camp they cannot
        -- physically execute.
        records.far.orderSpec = {
            kind = "follow", ownerUsername = "alice", ownerOnlineID = 7,
        }
        records.abstract.orderSpec = {
            kind = "follow", ownerUsername = "alice", ownerOnlineID = 7,
        }
        PNC.CampZoneService = {
            BuildGroup = function(_, recipients, options)
                T.equal(#recipients, 2,
                    "group camp passed a non-materialized recipient to allocation")
                T.equal(options.rootOnly, true,
                    "group camp allocation is bounded to the validated root zone")
                return {
                    revision = 9,
                    assignments = {
                        owned = {
                            zoneID = roomHint.siteID,
                            zoneLabel = "bedroom",
                            needKind = "social",
                            reason = "social_rotation",
                            score = 10,
                            assignmentRevision = 9,
                            zone = roomHint,
                        },
                        owned_second = {
                            zoneID = "room:test-building:kitchen",
                            zoneLabel = "kitchen",
                            needKind = "food",
                            reason = "need_food",
                            score = 20,
                            assignmentRevision = 9,
                            zone = {
                                kind = "camp_site", scope = "room", siteScope = "room",
                                siteID = "room:test-building:kitchen",
                                roomID = "kitchen", buildingID = "test-building",
                                roomType = "KITCHEN", roomName = "kitchen",
                                roomBounds = { minX = 5, minY = 0, maxX = 10, maxY = 10, z = 0 },
                                x = 7.5, y = 2.5, z = 0, label = "kitchen",
                                radius = 3, resourceRadius = 12,
                            },
                        },
                    },
                }
            end,
        }
        affected, reason = PNC.CompanionCommands.Execute(player, {
            commandID = "camp", scope = "group", campSiteHint = roomHint,
            targetIDs = { "owned", "owned_second", "far", "abstract" },
        })
        T.equal(affected, 2, "group camp affects nearby materialized followers")
        T.equal(reason, "commanded", "group camp result")
        T.equal(records.owned.orderSpec.kind, "camp",
            "group camp stopped the nearby follower")
        T.equal(records.owned_second.orderSpec.kind, "camp",
            "group camp stopped the second nearby follower")
        T.equal(records.owned_second.orderSpec.campId, records.owned.orderSpec.campId,
            "group camp uses one shared group identity")
        T.equal(records.owned_second.orderSpec.siteID,
            "room:test-building:kitchen",
            "group camp did not apply the per-NPC zone")
        T.equal(records.owned_second.orderSpec.zoneLabel, "kitchen",
            "group camp did not preserve the assigned zone label")
        T.equal(records.owned_second.orderSpec.campRootSiteID, roomHint.siteID,
            "group camp lost the validated root site")
        T.equal(records.far.orderSpec.kind, "follow",
            "group camp rejected the distant follower")
        T.equal(records.abstract.orderSpec.kind, "follow",
            "group camp rejected the abstract follower")
        records.owned.runtime.workOrderId = "work-1"
        affected, reason = PNC.CompanionCommands.Execute(player, {
            id = "owned",
            commandID = "return_home",
        })
        T.equal(affected, 1, "single go-home command target count")
        T.equal(sentHome[#sentHome].id, "owned", "single go-home target")
        T.equal(sentHome[#sentHome].reason, "companion_command",
            "single go-home source")
        T.truthy(sentHome[#sentHome].options
            and sentHome[#sentHome].options.allowFollowOverride == true,
            "player go-home explicitly overrides the follower owner")
        T.equal(releasedWorkers[#releasedWorkers].id, "owned",
            "go-home command released active work")

        activeLease = { npcId = "owned", sourceDomain = "fishing" }
        fishingJob = { npcId = "owned", active = true }
        local taskAffected, taskReason = PNC.CompanionCommands.Execute(player, {
            id = "owned",
            commandID = "return_home",
        })
        T.equal(taskAffected, 1, "go-home can preempt an active fishing task")
        T.equal(taskReason, "commanded", "go-home after fishing task result")
        T.equal(cancelledTaskCount, 1,
            "go-home cancels the tasking lease before travel")
        T.equal(cancelledFishingCount, 1,
            "go-home cancels a persisted fishing job fallback")
        affected, reason = PNC.CompanionCommands.Execute(player, {
            commandID = "return_home",
            scope = "group",
        })
        T.equal(affected, 2, "all-nearby go-home target count")
        T.equal(reason, "commanded", "all-nearby go-home result")
        records.owned.attackType = "auto"
        records.owned.runtime.attackAction = { finishAt = 9999 }
        affected, reason = PNC.CompanionCommands.Execute(player, {
            id = "owned",
            commandID = "attack_none",
        })
        T.equal(affected, 1, "don't attack command")
        T.equal(records.owned.attackType, "none", "don't attack preference")
        T.equal(records.owned.orderSpec.kind, "camp",
            "don't attack preserved movement order")
        T.equal(records.owned.runtime.attackAction, nil,
            "don't attack cancelled committed attack")
        T.equal(PNC.CompanionCommands.IsCurrent(records.owned, "attack_none"),
            true, "current attack type")
        affected, reason = PNC.CompanionCommands.Execute(player, {
            id = "owned",
            commandID = "attack_none",
        })
        T.equal(affected, 1, "second don't attack command toggles back")
        T.equal(records.owned.attackType, "auto", "second toggle restored auto attack")
        T.truthy(#broadcasts >= 2, "companion changes were not broadcast")

        local spoken = {}
        player.Say = function(_, text)
            spoken[#spoken + 1] = text
        end
        player.playEmote = function() end
        PNC.CompanionCommandPresentation = nil
        T.load(T.path("ProjectHoomans", "client", "PNC/Knowledge/PNC_NPCIdentityPresentation.lua"))
        package.preload["PNC/Knowledge/PNC_NPCIdentityPresentation"] =
            function() return PNC.NPCIdentityPresentation end
        local Json = require "PsychopatzCore/Serialization/PsychopatzJson"
        local commandCatalog = Json.Decode(T.read(
            "ProjectHoomans",
            "common_mod",
            "media/translation/EN/Conversation/Text/convo/ConvoEngine_command.json"
        )) or {}
        PNC.Translation = PNC.Translation or {}
        PNC.Translation.GetKey = function(key, fallback)
            local val = commandCatalog[key]
            if type(val) == "string" and val ~= "" then return val end
            return fallback or key or ""
        end

        T.load(CLIENT_ROOT .. "Commands/PNC_CompanionCommandPresentation.lua")
        for i = 1, 8 do
            PNC.CompanionCommandPresentation.ShowPlayerSpeech(
                player,
                "follow",
                {
                    eventID = "command-player-" .. tostring(i),
                    target = { displayName = "Walker Sage" },
                }
            )
        end
        local spokenVariants = {}
        for i = 1, #spoken do
            T.truthy(string.find(spoken[i], "Walker Sage", 1, true),
                "presented player flavor omitted target name")
            spokenVariants[spoken[i]] = true
        end
        local spokenVariantCount = 0
        for _ in pairs(spokenVariants) do
            spokenVariantCount = spokenVariantCount + 1
        end
        T.truthy(spokenVariantCount >= 2,
            "presented player flavor remained repetitive")

        local npcSpeech = {}
        local spokenBeforeRejection = #spoken
        liveBodies.owned.Say = function(_, text)
            npcSpeech[#npcSpeech + 1] = text
        end
        T.equal(PNC.CompanionCommandPresentation.ShowCommandRejection(
            player,
            liveBodies.owned,
            "camp",
            "camp_requires_building",
            { target = records.owned, seed = "camp-rejection" }
        ), true, "camp rejection flavor was not presented")
        T.truthy(#spoken > spokenBeforeRejection,
            "camp rejection did not make the player speak")
        T.truthy(string.find(spoken[#spoken], "safe", 1, true)
            or string.find(spoken[#spoken], "shelter", 1, true)
            or string.find(spoken[#spoken], "campfire", 1, true)
            or string.find(spoken[#spoken], "site", 1, true),
            "camp rejection player speech did not explain the missing site")
        T.truthy(string.find(npcSpeech[#npcSpeech], "safe", 1, true)
            or string.find(npcSpeech[#npcSpeech], "shelter", 1, true)
            or string.find(npcSpeech[#npcSpeech], "campfire", 1, true)
            or string.find(npcSpeech[#npcSpeech], "site", 1, true)
            or string.find(npcSpeech[#npcSpeech], "exposed", 1, true)
            or string.find(npcSpeech[#npcSpeech], "open", 1, true)
            or string.find(npcSpeech[#npcSpeech], "danger", 1, true),
            "camp rejection speech did not explain the missing site")

        local campExchangePlayerSpeech = #spoken
        local campExchangeNPCSpeech = #npcSpeech
        T.equal(PNC.CompanionCommandPresentation.ShowCampInteraction(
            player,
            records.owned,
            { records.owned },
            "invalid",
            { seed = "camp-invalid-exchange" }
        ), true, "invalid camp exchange was not presented")
        T.truthy(#spoken > campExchangePlayerSpeech,
            "invalid camp exchange omitted the player proposal")
        T.truthy(#npcSpeech > campExchangeNPCSpeech,
            "invalid camp exchange omitted the NPC response")

        local validExchangePlayerSpeech = #spoken
        local validExchangeNPCSpeech = #npcSpeech
        T.equal(PNC.CompanionCommandPresentation.ShowCampInteraction(
            player,
            records.owned,
            { records.owned },
            "valid",
            { seed = "camp-valid-exchange" }
        ), true, "valid camp exchange was not presented")
        T.truthy(#spoken > validExchangePlayerSpeech,
            "valid camp exchange omitted the player proposal")
        T.truthy(#npcSpeech > validExchangeNPCSpeech,
            "valid camp exchange omitted the NPC response")

        T.equal(PNC.CompanionCommandPresentation.ShowCampInteraction(
            player,
            nil,
            {},
            "none",
            { seed = "camp-no-npc" }
        ), true, "empty camp exchange was not presented")
        T.equal(spoken[#spoken], "...",
            "empty camp exchange did not use the ellipsis flavor")

        local registeredProvider
        local sent = {}
        local played = {}

        local function newMenu()
            local menu = { options = {} }
            function menu:addOption(name, target, callback)
                local option = { name = name, target = target, callback = callback }
                self.options[#self.options + 1] = option
                return option
            end
            function menu:addSubMenu(option, submenu)
                option.submenu = submenu
            end
            return menu
        end

        PNC.ContextHub = {
            RegisterProvider = function(provider) registeredProvider = provider end,
            ApplyOptionPresentation = function(option, state)
                option.notAvailable = state.disabled == true
                    and state.color == "bad"
                return option
            end,
        }
        PNC.Client = {
            SendCompanionCommand = function(commandID, npcId)
                sent[#sent + 1] = { commandID = commandID, npcId = npcId }
                return true
            end,
        }
        PNC.CompanionCommandPresentation = {
            PlayCommand = function(_, commandID, target)
                played[#played + 1] = {
                    commandID = commandID,
                    target = target,
                }
                return true
            end,
        }
        ISContextMenu = { getNew = function() return newMenu() end }
        getText = function(key) return key end
        getTexture = function(path) return path end

        T.load(CLIENT_ROOT
            .. "UI/Context/Providers/PNC_ContextProvider_Commands.lua")

        local ownedSnapshot = {
            id = "client_owned",
            alive = true,
            tacticalClass = "colonist",
            recruited = true,
            presenceState = "live",
            x = 1,
            y = 0,
            z = 0,
            displayName = "Walker Sage",
            attackType = "none",
            affiliation = { factionID = "faction_alice" },
            characterWindow = { ownerUsername = "alice" },
        }

        local selectedZombie = {
            getX = function() return 2 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
            getModData = function() return { PNC_UUID = "client_owned" } end,
        }
        local movingObjects = {
            size = function() return 1 end,
            get = function() return selectedZombie end,
        }
        local selectedSquare = {
            getX = function() return 2 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
            getMovingObjects = function() return movingObjects end,
        }
        PNC.Network.ClientState = {
            snapshots = { client_owned = ownedSnapshot },
        }
        PNC.Registry.FindRecordByZombie = function() return nil end
        instanceof = function() return true end
        getCell = function()
            return { getGridSquare = function() return nil end }
        end
        T.stubClientUI()
        package.loaded["ISUI/ISContextMenu"] = package.loaded["ISUI/ISContextMenu"] or {}
        T.load(CLIENT_ROOT .. "UI/Context/PNC_ContextSurfaces.lua")
        local selectedEntries = PNC.NPCSelection.CollectNearbyNPCs(
            player,
            { { getSquare = function() return selectedSquare end } },
            3
        )
        T.equal(#selectedEntries, 1, "multiplayer snapshot NPC selection")
        T.equal(selectedEntries[1].snapshot, ownedSnapshot,
            "live body selection discarded authoritative client snapshot")

        T.equal(registeredProvider.isEnabled(
            selectedEntries[1],
            player
        ), true, "owned companion context provider")
        T.equal(registeredProvider.isEnabled(
            { id = "neutral", snapshot = records.neutral },
            player
        ), false, "neutral context provider hidden")

        local context = newMenu()
        registeredProvider.addOptions(
            context,
            selectedEntries[1],
            player
        )
        T.equal(context.options[1].name, "Companion Commands",
            "context command root")
        T.equal(#context.options[1].submenu.options, 7,
            "movement/storage commands and nested attack root (semantic camp is chat-only)")
        T.equal(context.options[1].submenu.options[3].name, "Go Home",
            "context go-home command")
        local scavengeOpt, attackOpt
        for _, opt in ipairs(context.options[1].submenu.options) do
            if opt.name == "Scavenge Nearby" then scavengeOpt = opt end
            if opt.name == "Attack Type" then attackOpt = opt end
        end
        T.truthy(scavengeOpt, "context scavenge command")
        T.truthy(attackOpt, "nested attack type root")
        local attackOptions = attackOpt.submenu.options
        T.equal(#attackOptions, 4, "attack type definitions")
        T.equal(attackOptions[4].name, "Enable Attack",
            "context menu swaps don't attack to enable attack when disabled")
        T.equal(attackOptions[4].notAvailable, nil,
            "enable attack option is clickable when attack is disabled")
        T.equal(
            attackOpt.iconTexture,
            "media/ui/Emotes/PNC_EmoteAttackNone.png",
            "context attack type icon did not reflect current setting"
        )
        attackOptions[3].callback()
        T.equal(sent[1].commandID, "attack_ranged",
            "context command dispatch")
        T.equal(sent[1].npcId, "client_owned",
            "context targeted companion")
        T.equal(played[1].commandID, "attack_ranged",
            "context command visual emote")
        T.equal(played[1].target.id, "client_owned",
            "context flavor target")

        local radialSent = {}
        local originalVisual
        local displayed = 0
        local radialSlices = {}
        local radialFlavor
        ISEmoteRadialMenu = {
            menu = {},
            icons = {},
            init = function()
                ISEmoteRadialMenu.menu = {}
                ISEmoteRadialMenu.icons = {}
            end,
            emote = function(_, emote)
                originalVisual = emote
                return emote
            end,
            fillMenu = function(self, submenu)
                local menu = getPlayerRadialMenu(self.playerNum or 0)
                local key
                local label
                menu:clear()
                for key, label in pairs(
                    ISEmoteRadialMenu.menu[submenu].subMenu
                ) do
                    menu:addSlice(
                        label,
                        ISEmoteRadialMenu.icons[key],
                        self.emote,
                        self,
                        key
                    )
                end
                menu:addSlice(
                    "Back",
                    ISEmoteRadialMenu.icons.back,
                    self.fillMenu,
                    self,
                    nil
                )
                originalVisual = submenu
            end,
            display = function()
                displayed = displayed + 1
            end,
        }
        getSpecificPlayer = function() return player end
        getPlayerRadialMenu = function()
            return {
                clear = function()
                    radialSlices = {}
                end,
                addSlice = function(_, label, icon, callback, target, value)
                    radialSlices[#radialSlices + 1] = {
                        label = label,
                        icon = icon,
                        callback = callback,
                        target = target,
                        value = value,
                    }
                end,
            }
        end
        package.preload["ISUI/ISEmoteRadialMenu"] = function()
            return ISEmoteRadialMenu
        end
        PNC.CompanionCommandEmotes = nil
        PNC.Client.SendCompanionCommand = function(commandID, npcId, scope)
            radialSent[#radialSent + 1] = {
                commandID = commandID,
                npcId = npcId,
                scope = scope,
            }
            return true
        end
        PNC.CompanionCommandPresentation.ShowPlayerSpeech =
            function(_, commandID, contextData)
                radialFlavor = {
                    commandID = commandID,
                    context = contextData,
                }
                return true
            end

        T.load(CLIENT_ROOT .. "Commands/PNC_CompanionCommandEmotes.lua")

        PNC.Network.ClientState.snapshots.roster_owned = {
            id = "roster_owned",
            displayName = "Roster Companion",
            alive = true,
            tacticalClass = "colonist",
            recruited = true,
            presenceState = "live",
            x = 0.5,
            y = 0,
            z = 0,
            attackType = "auto",
        }
        local rosterCandidates =
            PNC.CompanionCommandEmotes.CollectNearbyCompanions(player)
        local foundRosterCandidate = false
        for i = 1, #rosterCandidates do
            if rosterCandidates[i].id == "roster_owned" then
                foundRosterCandidate = true
            end
        end
        T.equal(foundRosterCandidate, true,
            "roster snapshot without owner detail hid closest commands")
        PNC.Network.ClientState.snapshots.roster_owned = nil

        local radial = {}
        setmetatable(radial, { __index = ISEmoteRadialMenu })
        radial:init()
        T.equal(
            ISEmoteRadialMenu.menu.PNC_ClosestCompanionCommands.name,
            "Closest Companion: Walker Sage",
            "closest radial command root"
        )
        T.equal(
            ISEmoteRadialMenu.menu.PNC_ClosestCompanionCommands
                .subMenu.PNC_ClosestCommand_follow,
            "Follow Me",
            "closest radial follow slice"
        )
        T.equal(
            ISEmoteRadialMenu.menu.PNC_ClosestCompanionCommands
                .subMenu.PNC_ClosestCommand_return_home,
            "Go Home",
            "closest radial go-home slice"
        )
        T.equal(
            ISEmoteRadialMenu.menu.PNC_GroupCompanionCommands
                .subMenu.PNC_GroupCommand_return_home,
            "Go Home",
            "all-nearby radial go-home slice"
        )
        T.equal(
            ISEmoteRadialMenu.menu.PNC_GroupCompanionCommands
                .subMenu.PNC_GroupCommand_camp,
            nil,
            "semantic camp is not exposed on the all-nearby radial"
        )
        T.equal(
            ISEmoteRadialMenu.menu.PNC_ClosestCompanionCommands
                .subMenu.PNC_ClosestCommandGroup_attack_type,
            "Attack Type",
            "radial nested attack type slice"
        )
        T.equal(
            ISEmoteRadialMenu.menu.PNC_GroupCompanionCommands
                .subMenu.PNC_GroupCommand_attack_auto,
            nil,
            "attack type leaked into group wheel"
        )
        T.equal(
            ISEmoteRadialMenu.menu.PNC_ClosestCommandGroup_attack_type,
            nil,
            "private attack subgroup leaked into vanilla radial roots"
        )
        T.equal(
            radial.PNCCommandNestedMenus.PNC_ClosestCommandGroup_attack_type
                .subMenu.PNC_ClosestCommand_attack_enable,
            "Enable Attack",
            "radial nested enable attack slice replaces don't attack when disabled"
        )
        T.equal(
            radial.PNCCommandNestedMenus.PNC_ClosestCommandGroup_attack_type
                .subMenu.PNC_ClosestCommand_attack_none,
            nil,
            "radial nested don't attack slice hidden when already disabled"
        )
        T.equal(
            ISEmoteRadialMenu.icons.PNC_ClosestCommand_attack_enable,
            "media/ui/Emotes/PNC_EmoteProtect.png",
            "radial enable attack slice uses swapped protect icon"
        )
        T.equal(
            ISEmoteRadialMenu.icons.PNC_GroupCompanionCommands,
            "media/ui/Emotes/PNC_EmoteMenu.png",
            "framework group radial icon"
        )
        T.equal(
            ISEmoteRadialMenu.icons.PNC_ClosestCompanionCommands,
            "media/ui/Emotes/PNC_EmoteAttackNone.png",
            "closest root icon did not reflect target attack type"
        )
        T.equal(
            ISEmoteRadialMenu.icons.PNC_ClosestCommandGroup_attack_type,
            "media/ui/Emotes/PNC_EmoteAttackNone.png",
            "attack subgroup icon did not reflect target attack type"
        )
        T.equal(
            ISEmoteRadialMenu.icons.PNC_GroupCommand_follow,
            "media/ui/Emotes/PNC_EmoteFollow.png",
            "framework group follow radial icon"
        )
        radial:fillMenu("PNC_ClosestCompanionCommands")
        local foundAttackTypeSlice = false
        for i = 1, #radialSlices do
            if radialSlices[i].value
                == "PNC_ClosestCommandGroup_attack_type"
            then
                foundAttackTypeSlice = true
            end
        end
        T.equal(foundAttackTypeSlice, true,
            "vanilla closest submenu omitted attack type slice")
        radial:emote("PNC_ClosestCommandGroup_attack_type")
        T.equal(#radialSlices, 5,
            "nested radial attack commands plus back")
        T.equal(radialSlices[1].value, "PNC_ClosestCommand_attack_auto",
            "nested radial stable auto order")
        T.equal(radialSlices[4].value, "PNC_ClosestCommand_attack_enable",
            "nested radial stable enable-attack swap order")
        T.equal(radialSlices[5].value, "PNC_ClosestCompanionCommands",
            "nested radial back target")
        T.equal(displayed, 1, "nested radial displayed")
        radial:emote("PNC_ClosestCommand_attack_ranged")
        T.equal(radialSent[1].commandID, "attack_ranged",
            "closest radial command dispatch")
        T.equal(radialSent[1].npcId, "client_owned",
            "closest radial target")
        T.equal(radialSent[1].scope, "closest",
            "closest radial scope")
        T.equal(radialFlavor.context.targets[1].name, "Walker Sage",
            "closest radial flavor target name")
        radial:emote("PNC_GroupCommand_follow")
        T.equal(radialSent[2].commandID, "follow",
            "group radial command dispatch")
        T.equal(radialSent[2].npcId, nil, "group radial target should be nil")
        T.equal(radialSent[2].scope, "group", "group radial scope")
        T.truthy(#radialFlavor.context.targets >= 1,
            "group radial flavor omitted nearby companions")
        T.equal(originalVisual, "followme", "radial visual emote")
        radial:emote("PNC_GroupCommand_return_home")
        T.equal(radialSent[3].commandID, "return_home",
            "group radial go-home dispatch")
        T.equal(radialSent[3].npcId, nil,
            "group radial go-home target should be nil")
        T.equal(radialSent[3].scope, "group",
            "group radial go-home scope")
        radial:emote("PNC_GroupCommand_camp")
        T.equal(radialSent[4].commandID, "camp",
            "group radial camp dispatch")
        T.equal(radialSent[4].npcId, nil,
            "group radial camp target should be nil")
        T.equal(radialSent[4].scope, "group", "group radial camp scope")
        T.equal(originalVisual, "freeze", "camp radial visual emote")
        T.equal(radialFlavor.commandID, "camp", "camp radial flavor command")
        radial:emote("wavehi")
        T.equal(originalVisual, "wavehi", "ordinary emote delegation")

        local savedForEach = PNC.Registry.ForEach
        local savedSnapshots = PNC.Network.ClientState.snapshots
        PNC.Registry.ForEach = function() end
        PNC.Network.ClientState.snapshots = {}
        local syncingRadial = {}
        setmetatable(syncingRadial, { __index = ISEmoteRadialMenu })
        syncingRadial:init()
        T.equal(
            ISEmoteRadialMenu.menu.PNC_ClosestCompanionCommands
                .subMenu.PNC_ClosestCommandGroup_attack_type,
            "Attack Type",
            "sync gap hid personalized attack type"
        )
        syncingRadial:emote("PNC_ClosestCommand_attack_auto")
        T.equal(radialSent[#radialSent].scope, "closest",
            "sync-gap closest command scope")
        T.equal(radialSent[#radialSent].npcId, nil,
            "sync-gap closest command trusted a stale target")
        PNC.Registry.ForEach = savedForEach
        PNC.Network.ClientState.snapshots = savedSnapshots
    end)

    T.test("companion_dogs_compatibility", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "shared" } })

        local adapterFile = T.path(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Compatibility/Mods/CompanionDogs/PNC_CompanionDogs_Adapter.lua"
        )

        local adapterModules = {
            "PNC/Core/Compatibility/Mods/CompanionDogs/PNC_CompanionDogs_Adapter",
            "PNC/Core/Compatibility/Mods/CompanionDogs/PNC_CompanionDogs_Access",
            "PNC/Core/Compatibility/Mods/CompanionDogs/PNC_CompanionDogs_Presentation",
            "PNC/Core/Compatibility/Mods/CompanionDogs/PNC_CompanionDogs_Feed",
            "PNC/Core/Compatibility/Mods/CompanionDogs/PNC_CompanionDogs_Interaction",
            "PNC/Core/Compatibility/Mods/CompanionDogs/PNC_CompanionDogs_Runtime",
        }

        local function loadAdapter()
            for index = 1, #adapterModules do
                package.loaded[adapterModules[index]] = nil
            end
            return T.load(adapterFile)
        end

        local function makeEvent()
            local event = { callbacks = {} }
            function event.Add(callback)
                event.callbacks[#event.callbacks + 1] = callback
            end
            function event.Remove(callback)
                local i
                for i = #event.callbacks, 1, -1 do
                    if event.callbacks[i] == callback then
                        table.remove(event.callbacks, i)
                    end
                end
            end
            function event.Fire()
                local callbacks = {}
                local i
                for i = 1, #event.callbacks do
                    callbacks[i] = event.callbacks[i]
                end
                for i = 1, #callbacks do
                    callbacks[i]()
                end
            end
            return event
        end

        local function makeBody(managed, friendly)
            return {
                managed = managed == true,
                friendly = friendly == true,
            }
        end

        PNC = {
            Core = {
                IsManagedNPCBody = function(body)
                    return body and body.managed == true
                end,
            },
            Compatibility = {},
        }
        CompanionDogs = {
            isFriendlyNPC = function(body)
                return body and body.friendly == true
            end,
        }
        loadAdapter()

        local Bridge = PNC.Compatibility.CompanionDogs
        local managedBody = makeBody(true, false)
        local vanillaBody = makeBody(false, false)
        local friendlyBody = makeBody(false, true)

        T.truthy(Bridge.IsInstalled(), "installs when Companion Dogs is ready")
        T.truthy(CompanionDogs.isFriendlyNPC(managedBody), "Hoomans body is friendly")
        T.falsy(CompanionDogs.isFriendlyNPC(vanillaBody), "vanilla body stays hostile")
        T.truthy(CompanionDogs.isFriendlyNPC(friendlyBody), "native friendly body stays friendly")
        T.truthy(Bridge.TryInstall(), "installation is idempotent")

        Events = {
            OnGameBoot = makeEvent(),
            OnGameStart = makeEvent(),
            OnTick = makeEvent(),
        }
        PNC = {
            Core = {
                IsManagedNPCBody = function(body)
                    return body and body.managed == true
                end,
            },
            Compatibility = {},
        }
        CompanionDogs = nil
        loadAdapter()
        local delayedBridge = PNC.Compatibility.CompanionDogs
        T.falsy(delayedBridge.IsInstalled(), "waits for late Companion Dogs load")

        CompanionDogs = {
            isFriendlyNPC = function()
                return false
            end,
        }
        Events.OnGameStart.Fire()
        T.truthy(delayedBridge.IsInstalled(), "installs after Companion Dogs load")
        T.truthy(
            CompanionDogs.isFriendlyNPC(makeBody(true, false)),
            "late-installed wrapper recognizes Hoomans body"
        )

        -- The interaction remains adapter-owned: gender is exposed as a fact, hunger
        -- gates feeding, and the bark is emitted once for the throttled event.
        Events = nil
        CharacterStat = { HUNGER = "hunger", THIRST = "thirst" }
        local consumed = 0
        local barked = 0
        local ate = 0
        local sent = 0
        local lastPayload
        local npcHunger = 0.05
        local dogHunger = 0.80
        local nativeFood = {
            getHungerChange = function() return -20 end,
            isRotten = function() return false end,
        }
        local stats = {
            set = function(_, stat, value)
                if stat == CharacterStat.HUNGER then dogHunger = value end
            end,
        }
        local dog = {
            getAnimalType = function() return "dogmale" end,
            getHunger = function() return dogHunger end,
            getThirst = function() return 0 end,
            getStats = function() return stats end,
            getX = function() return 10 end,
            getY = function() return 10 end,
            getZ = function() return 0 end,
            getOnlineID = function() return 44 end,
            isDead = function() return false end,
        }
        local body = {
            getX = function() return 10 end,
            getY = function() return 10 end,
            getZ = function() return 0 end,
        }
        local player = {
            getX = function() return 10 end,
            getY = function() return 10 end,
            getZ = function() return 0 end,
        }
        local record = { id = "npc-one", alive = true }

        PNC = {
            Core = {
                IsManagedNPCBody = function() return true end,
                IsAuthority = function() return true end,
                Now = function() return 1000 end,
                ForEachPlayer = function(callback) callback(player) end,
            },
            Compatibility = {},
            IndividualNeeds = {
                Get = function() return npcHunger end,
            },
            Registry = {
                ForEachLive = function(callback)
                    callback(record, body, record.id)
                end,
            },
            SupplyInventory = {
                Queries = {
                    NativeCandidates = function() return { { item = nativeFood } } end,
                    FindPersonal = function()
                        return { {
                            itemID = "food-one",
                            item = { type = "Base.Apple", stack = 1 },
                        } }
                    end,
                },
                Commands = {
                    Consume = function()
                        consumed = consumed + 1
                        return true, "consumed", { undo = function() return true end }
                    end,
                },
            },
            Network = {
                SendSocialGreeting = function(_, payload)
                    sent = sent + 1
                    lastPayload = payload
                    return true
                end,
            },
        }
        CompanionDogs = {
            isFriendlyNPC = function() return false end,
            isDog = function() return true end,
            isCompanion = function() return true end,
            animalSex = function() return "male" end,
            ensureUid = function() return "dog-one" end,
            regDogs = function() return { dog } end,
            HUNGER_WARN = 0.60,
            isBadDogFood = function() return false end,
            computeBite = function() return { hunger = -0.20, thirst = 0 } end,
            pulseEatAnim = function() ate = ate + 1 end,
            barkOnce = function() barked = barked + 1 end,
            transmit = function() end,
        }
        loadAdapter()
        local interactionBridge = PNC.Compatibility.CompanionDogs

        T.equal(interactionBridge.GetDogSex(dog), "male", "reads male dog sex")
        CompanionDogs.animalSex = function() return "female" end
        T.equal(
            interactionBridge.GetDogSex(dog),
            "female",
            "exposes female dog fact"
        )
        CompanionDogs.animalSex = function() return nil end
        T.falsy(interactionBridge.GetDogSex(dog),
            "missing dog sex remains an unknown fact for semantic normalization")
        CompanionDogs.animalSex = function() return "male" end
        T.truthy(interactionBridge.IsDogHungry(dog), "detects hungry dog")
        T.truthy(interactionBridge.IsNPCNotHungry(record), "detects fed NPC")
        local fed, feedReason = interactionBridge.FeedDog(record, body, dog)
        T.truthy(fed, "feeds dog: " .. tostring(feedReason))
        T.equal(consumed, 1, "feeding consumes one NPC food item")
        T.equal(ate, 1, "feeding starts dog eat animation")
        T.near(dogHunger, 0.60, 0.0001, "feeding reduces dog hunger")
        T.near(npcHunger, 0.05, 0.0001, "feeding does not reduce NPC hunger")

        dogHunger = 0.20
        T.falsy(interactionBridge.FeedDog(record, body, dog), "does not feed a satisfied dog")
        npcHunger = 0.25
        dogHunger = 0.80
        T.falsy(interactionBridge.FeedDog(record, body, dog), "does not feed a hungry NPC")
        npcHunger = 0.05
        interactionBridge.RollFeedChance = function() return true end
        interactionBridge._lastInteractionAt = {}
        T.truthy(PNC.Core.IsAuthority(), "pump authority")
        T.truthy(interactionBridge.IsDogEligible(dog), "pump dog is eligible")
        T.truthy(interactionBridge.IsDogHungry(dog), "pump dog is hungry")
        T.truthy(interactionBridge.IsNPCNotHungry(record), "pump NPC is fed")
        T.equal(interactionBridge.GetDogKey(dog), "dog-one", "pump dog key")
        require("tests.dialogue_test_loader").loadAll({ includeCompat = true })
        T.equal(interactionBridge.Pump(true), 1, "pumps one dog interaction")
        T.equal(sent, 1, "sends one semantic speech event")
        T.equal(barked, 1, "barks once for the interaction")
        T.equal(
            lastPayload.realizationID,
            "cmb_dog_fm",
            "feed event uses the semantic male realization"
        )
        T.truthy(lastPayload.semanticOwned,
            "Companion Dogs speech is selected before compatibility presentation")
        T.equal(lastPayload.eventType, "companion_dog_feed",
            "Companion Dogs preserves the typed semantic event")
        T.equal(lastPayload.poolID, "semantic.compat.companion_dogs.feed",
            "Companion Dogs carries its semantic response pool")
        T.truthy(lastPayload.text and lastPayload.text ~= "",
            "Companion Dogs carries selected semantic wording")
        T.equal(interactionBridge.Pump(true), 0, "pair cooldown prevents flooding")
        T.equal(barked, 1, "pair cooldown prevents repeated bark")

        interactionBridge._lastInteractionAt = {}
        record.runtime = { target = {} }
        T.equal(interactionBridge.Pump(true), 0,
            "combat-busy NPC does not scan or interact with the dog")
        record.runtime = nil

        local originalSend = PNC.Network.SendSocialGreeting
        PNC.Network.SendSocialGreeting = function() return false end
        dogHunger = 0.20
        interactionBridge._lastInteractionAt = {}
        T.equal(interactionBridge.Pump(true), 0,
            "undelivered flavor is not counted as an interaction")
        T.falsy(interactionBridge._lastInteractionAt["npc-one:dog-one"],
            "undelivered flavor remains retryable")
        PNC.Network.SendSocialGreeting = originalSend
    end)

    T.test("companion_target_scope", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local records = {
            {
                id = "colonist-owned",
                name = "Owned Colonist",
                recruited = true,
                ownerUsername = "player-one",
                x = 105,
                y = 100,
                z = 0,
            },
            {
                id = "colonist-foreign",
                name = "Foreign Colonist",
                recruited = true,
                ownerUsername = "someone-else",
                x = 103,
                y = 100,
                z = 0,
            },
            {
                id = "other-npc",
                name = "Unrecruited NPC",
                recruited = false,
                x = 102,
                y = 100,
                z = 0,
            },
            {
                id = "far-npc",
                name = "Far NPC",
                recruited = false,
                x = 130,
                y = 100,
                z = 0,
            },
            {
                id = "far-colonist",
                name = "Far Colonist",
                recruited = true,
                ownerUsername = "player-one",
                x = 1000,
                y = 1000,
                z = 0,
            },
        }

        local snapshotOnly = {
            id = "snapshot-npc",
            name = "Snapshot NPC",
            recruited = false,
            x = 110,
            y = 100,
            z = 0,
        }

        local identity = {
            GetName = function(source)
                return source and source.name or "Unknown NPC"
            end,
        }

        local player = {
            username = "player-one",
            getX = function() return 100 end,
            getY = function() return 100 end,
            getZ = function() return 0 end,
            isDead = function() return false end,
        }

        PNC = {
            Const = {
                PRESENCE_LIVE = "live",
                COMPANION_COMMAND_RADIUS = 20,
            },
            CompanionCommands = {
                IsCompanion = function(source)
                    return source and source.recruited == true
                end,
                IsOwnedByPlayer = function(source, targetPlayer)
                    return source.ownerUsername == targetPlayer.username
                end,
                GetCurrentAttackType = function(source)
                    return source and source.attackType
                end,
            },
            Registry = {
                ForEach = function(callback)
                    for _, record in ipairs(records) do callback(record) end
                end,
                Get = function(id)
                    for _, record in ipairs(records) do
                        if tostring(record.id) == tostring(id) then return record end
                    end
                    return nil
                end,
            },
            Network = {
                ClientState = {
                    snapshots = {
                        [snapshotOnly.id] = snapshotOnly,
                        ["other-npc"] = snapshotOnly,
                    },
                },
            },
            NPCIdentityPresentation = identity,
        }

        package.preload["PNC/Knowledge/PNC_NPCIdentityPresentation"] =
            function() return identity end

        local Resolver = T.load(
            "ProjectHoomans",
            "client",
            "PNC/Commands/PNC_CompanionTargetResolver.lua"
        )

        local colonists = Resolver.CollectNearbyCompanions(player)
        T.equal(#colonists, 1,
            "the existing companion collection remains owner-scoped")
        T.equal(colonists[1].id, "colonist-owned",
            "colonist scope keeps the player-owned companion")

        local speechRecipients = Resolver.CollectOwnedCompanions(player)
        T.equal(#speechRecipients, 2,
            "player speech includes owned colonists outside interaction radius")
        T.equal(speechRecipients[2].id, "far-colonist",
            "player speech retains the distant owned colonist")

        local other = Resolver.CollectNearbyTargets(
            player,
            nil,
            Resolver.SCOPE_OTHER
        )
        T.equal(#other, 2,
            "other scope includes nearby non-colonist records and snapshots")
        T.equal(other[1].id, "other-npc",
            "other scope sorts the nearest non-colonist first")
        T.equal(other[2].id, "snapshot-npc",
            "other scope includes snapshot-only NPCs")

        local resolved = Resolver.ResolveRecipients(
            player,
            "nearby",
            nil,
            "other"
        )
        T.equal(resolved.scope, Resolver.SCOPE_OTHER,
            "recipient resolution preserves the selected scope")
        T.equal(#resolved.targets, 2,
            "nearby recipient resolution uses the selected non-colonist scope")

        local cycleFirst = Resolver.ResolveNearestCycle(
            player, nil, nil, Resolver.SCOPE_OTHER
        )
        T.equal(cycleFirst.target.id, "other-npc",
            "nearest cycle starts with the closest target")
        local cycleSecond = Resolver.ResolveNearestCycle(
            player, cycleFirst.target.id, nil, Resolver.SCOPE_OTHER
        )
        T.equal(cycleSecond.target.id, "snapshot-npc",
            "nearest cycle advances to the next sorted target")
        local cycleWrapped = Resolver.ResolveNearestCycle(
            player, cycleSecond.target.id, nil, Resolver.SCOPE_OTHER
        )
        T.equal(cycleWrapped.target.id, "other-npc",
            "nearest cycle wraps back to the closest target")

        -- A conversation handoff may carry the selected live body directly when the
        -- registry snapshot is one tick behind. Preserve that body and its entry
        -- metadata rather than rebuilding an unrelated target.
        local liveBody = { marker = "selected-live-body" }
        local selectedEntry = {
            id = "selected-npc",
            name = "Selected NPC",
            record = { id = "selected-npc", name = "Selected NPC" },
            snapshot = { id = "selected-npc", name = "Selected NPC" },
            zombie = liveBody,
        }
        local selected = Resolver.BuildConversationEntry({
            id = selectedEntry.id,
            source = selectedEntry,
            zombie = liveBody,
        })
        T.equal(selected.zombie, liveBody,
            "conversation entry preserves the directly selected live body")
        T.equal(selected.record, selectedEntry.record,
            "conversation entry preserves selected record metadata")
        T.equal(selected.snapshot, selectedEntry.snapshot,
            "conversation entry preserves selected snapshot metadata")
    end)

    T.test("companion_vehicle", function()
        -- uses shared kernel T
        local FILE = T.path("ProjectHoomans", "shared", "PNC/Core/Vehicles/PNC_CompanionVehicle.lua")

        local now = 1000
        local records = {}
        local abstracted = {}
        local materialized = {}
        local dirty = {}
        local occupied = {}
        local syncedAdds = 0
        local syncedRemoves = 0
        local loadedVehicles = {}
        local owner

        local function makeList(values)
            return {
                size = function() return #values end,
                get = function(_, index) return values[index + 1] end,
            }
        end

        local function makeItem(fullType)
            local modData = {}
            local weight = 0.1
            local name = fullType
            return {
                getFullType = function() return fullType end,
                getModData = function() return modData end,
                setWeight = function(_, value) weight = value end,
                setActualWeight = function(_, value) weight = value end,
                getActualWeight = function() return weight end,
                setName = function(_, value) name = value end,
                getName = function() return name end,
            }
        end

        InventoryItemFactory = {
            CreateItem = function(fullType) return makeItem(fullType) end,
        }

        isServer = function() return true end
        isClient = function() return false end

        sendAddItemToContainer = function()
            syncedAdds = syncedAdds + 1
        end

        sendRemoveItemFromContainer = function()
            syncedRemoves = syncedRemoves + 1
        end

        local function makeContainer(capacity)
            local values = {}
            local container = {}
            container.getItems = function() return makeList(values) end
            container.getCapacity = function() return capacity end
            container.getCapacityWeight = function()
                local total = 0
                for _, item in ipairs(values) do total = total + item:getActualWeight() end
                return total
            end
            container.getContentsWeight = container.getCapacityWeight
            container.AddItem = function(_, item)
                values[#values + 1] = item
                return item
            end
            container.Remove = function(_, item)
                for i = #values, 1, -1 do
                    if values[i] == item then table.remove(values, i) end
                end
            end
            return container
        end

        local function makeVehicle(id, seats, occupants, x, y)
            local parts = {}
            local vehicle = {}
            for seat = 0, seats - 1 do
                local seatNumber = seat
                local container = makeContainer(20)
                parts[seat + 1] = {
                    getContainerSeatNumber = function() return seatNumber end,
                    getItemContainer = function() return container end,
                }
            end
            vehicle.getId = function() return id end
            vehicle.getX = function() return x end
            vehicle.getY = function() return y end
            vehicle.getZ = function() return 0 end
            vehicle.getMaxPassengers = function() return seats end
            vehicle.isSeatInstalled = function(_, seat) return seat >= 0 and seat < seats end
            vehicle.getCharacter = function(_, seat)
                if seat == 0 then return owner end
                return occupants[seat]
            end
            vehicle.getPartForSeatContainer = function(_, seat) return parts[seat + 1] end
            vehicle.getPartCount = function() return #parts end
            vehicle.getPartByIndex = function(_, index) return parts[index + 1] end
            vehicle.isSeatOccupied = function(_, seat)
                if seat == 0 or occupants[seat] ~= nil then return true end
                local container = parts[seat + 1]:getItemContainer()
                return container:getCapacityWeight() > container:getCapacity() * 0.25
            end
            return vehicle, parts
        end

        getCell = function()
            return {
                getVehicles = function() return makeList(loadedVehicles) end,
            }
        end

        local ownerVehicle
        owner = {
            getX = function() return 10 end,
            getY = function() return 20 end,
            getZ = function() return 0 end,
            getOnlineID = function() return 42 end,
            getVehicle = function() return ownerVehicle end,
        }
        local vehicle, vehicleParts = makeVehicle(7, 3, occupied, 10.5, 20.5)
        loadedVehicles = { vehicle }
        ownerVehicle = vehicle

        PNC = {
            Const = {
                PRESENCE_LIVE = "live",
                PRESENCE_ABSTRACT = "abstract",
                FOLLOW_VEHICLE_BOARD_DISTANCE = 3.2,
            },
            Core = {
                Now = function() return now end,
                IsAuthority = function() return true end,
                Distance = function(x1, y1, x2, y2)
                    local dx = x2 - x1
                    local dy = y2 - y1
                    return math.sqrt((dx * dx) + (dy * dy))
                end,
                LogDebug = function() end,
                LogRecordDebug = function() end,
            },
            Registry = {
                ForEach = function(callback)
                    for _, record in ipairs(records) do callback(record) end
                end,
                MarkDirty = function(record, domain)
                    dirty[record.id] = domain
                end,
            },
            BehaviorCommon = {
                ClearCombatTarget = function(record)
                    record.runtime.target = nil
                end,
            },
            Presence = {
                Abstract = function(record, reason)
                    abstracted[record.id] = reason
                    record.presenceState = "abstract"
                    return true
                end,
                Materialize = function(record, reason)
                    materialized[record.id] = reason
                    record.presenceState = "live"
                    return { id = record.id }
                end,
                ShouldMaterialize = function() return false end,
            },
        }

        T.load(FILE)

        local first = {
            id = "companion_1",
            alive = true,
            presenceState = "live",
            x = 9,
            y = 20,
            z = 0,
            runtime = {},
        }
        local second = {
            id = "companion_2",
            alive = true,
            presenceState = "live",
            x = 9.5,
            y = 20,
            z = 0,
            runtime = {},
        }
        local third = {
            id = "companion_3",
            alive = true,
            presenceState = "live",
            x = 9.75,
            y = 20,
            z = 0,
            runtime = {},
        }
        records = { first, second, third }

        local handled, reason = PNC.CompanionVehicle.Tick(first, {}, owner)
        T.equal(handled, true, "first companion boards")
        T.equal(reason, "boarded", "first board reason")
        T.equal(first.runtime.vehiclePassenger.seat, 1, "first free seat")
        T.equal(first.presenceState, "abstract", "first body abstracted")
        T.equal(vehicle:isSeatOccupied(1), true, "first reservation occupies vanilla seat")
        local reserved, reservedName = PNC.CompanionVehicle.GetSeatReservation(vehicle, 1)
        T.equal(reserved, true, "first reservation is visible")
        T.equal(reservedName, first.id, "first reservation identifies npc")
        T.equal(abstracted[first.id], "vehicle_board", "first abstract reason")
        T.equal(first.x, 10.5, "passenger follows vehicle x")
        T.equal(first.activeBehavior, "FollowOwner:vehicle_passenger", "passenger behavior")

        handled, reason = PNC.CompanionVehicle.Tick(second, {}, owner)
        T.equal(handled, true, "second companion boards")
        T.equal(second.runtime.vehiclePassenger.seat, 2, "second reservation avoids first")
        T.equal(vehicle:isSeatOccupied(2), true, "second reservation occupies vanilla seat")

        handled, reason = PNC.CompanionVehicle.Tick(third, {}, owner)
        T.equal(handled, false, "full vehicle rejects third companion")
        T.equal(reason, "vehicle_full", "full vehicle reason")
        T.equal(third.runtime.vehiclePassenger, nil, "full vehicle did not abstract third")

        occupied[1] = { id = "real_player" }
        handled, reason = PNC.CompanionVehicle.Tick(first, nil, owner)
        T.equal(handled, true, "lost reserved seat remains safe")
        T.equal(reason, "vehicle_passenger_waiting_seat", "lost seat wait reason")
        T.equal(first.runtime.vehiclePassenger.seat, nil, "lost seat reservation cleared")
        T.equal(first.presenceState, "abstract", "lost seat did not materialize by moving car")
        T.equal(PNC.CompanionVehicle.GetSeatReservation(vehicle, 1), false,
            "lost reservation token removed")

        occupied[1] = nil
        now = 1200
        handled, reason = PNC.CompanionVehicle.Tick(first, nil, owner)
        T.equal(handled, true, "passenger reacquires seat")
        T.equal(reason, "vehicle_passenger", "reacquired passenger reason")
        T.equal(first.runtime.vehiclePassenger.seat, 1, "seat reacquired")

        local secondOccupied = {}
        local secondVehicle, secondVehicleParts = makeVehicle(8, 2, secondOccupied, 30.5, 40.5)
        loadedVehicles[#loadedVehicles + 1] = secondVehicle
        ownerVehicle = secondVehicle
        handled, reason = PNC.CompanionVehicle.Tick(first, nil, owner)
        T.equal(handled, true, "vehicle change stays abstract")
        T.equal(reason, "vehicle_passenger", "vehicle change passenger reason")
        T.equal(first.runtime.vehiclePassenger.vehicleId, "vehicle:8", "vehicle reservation transferred")
        T.equal(first.runtime.vehiclePassenger.seat, 1, "new vehicle seat reserved")
        T.equal(first.presenceState, "abstract", "vehicle change did not materialize")
        T.equal(PNC.CompanionVehicle.GetSeatReservation(vehicle, 1), false,
            "old vehicle token removed")
        T.equal(PNC.CompanionVehicle.GetSeatReservation(secondVehicle, 1), true,
            "new vehicle token installed")
        local currentMarker = secondVehicleParts[2]:getItemContainer()
        local currentReservation
        local vehicleInternal = PNC.CompanionVehicle.Internal
        vehicleInternal.ForEachContainerItem(currentMarker, function(item)
            if vehicleInternal.ReservationData(item) then currentReservation = item end
        end)
        T.equal(currentReservation:getModData().PNC_VehicleSeatReservationVersion, 1,
            "reservation marker carries its current schema")

        ownerVehicle = nil
        handled, reason = PNC.CompanionVehicle.Tick(first, nil, owner)
        T.equal(handled, true, "owner exit handled")
        T.equal(reason, "disembarked_live", "owner exit materializes companion")
        T.equal(first.runtime.vehiclePassenger, nil, "passenger state cleared")
        T.equal(first.presenceState, "live", "companion rematerialized")
        T.equal(materialized[first.id], "owner_exited_vehicle", "disembark materialize reason")
        T.equal(dirty[first.id], "vehicle_disembark", "disembark marked dirty")
        T.equal(PNC.CompanionVehicle.GetSeatReservation(secondVehicle, 1), false,
            "disembark releases vanilla seat")
        T.equal(syncedAdds >= 4, true, "reservation additions synchronized")
        T.equal(syncedRemoves >= 3, true, "reservation removals synchronized")

        local savedPassenger = {
            id = "saved_vehicle_passenger",
            name = "Saved Vehicle Passenger",
            alive = true,
            presenceState = "abstract",
            ownerOnlineID = 42,
            runtime = {},
        }
        local removed
        records[#records + 1] = savedPassenger
        local savedMarker = makeItem("PNC.VehicleSeatReservation")
        local savedData = savedMarker:getModData()
        savedData.PNC_VehicleSeatReservation = true
        savedData.PNC_VehicleSeatReservationVersion = 1
        savedData.PNC_NPC_ID = savedPassenger.id
        savedData.PNC_NPC_NAME = savedPassenger.name
        savedData.PNC_VEHICLE_ID = "vehicle:8"
        savedData.PNC_SEAT = 1
        secondVehicleParts[2]:getItemContainer():AddItem(savedMarker)
        removed = PNC.CompanionVehicle.AuditLoadedReservations(now + 10000, true)
        T.equal(removed, 0, "relog passenger reservation was not discarded")
        T.truthy(
            savedPassenger.runtime.vehiclePassenger
                and savedPassenger.runtime.vehiclePassenger.active == true,
            "relog passenger runtime reservation was not restored"
        )
        T.equal(savedPassenger.runtime.vehiclePassenger.vehicleId, "vehicle:8",
            "relog passenger vehicle identity restored")
        T.equal(savedPassenger.runtime.vehiclePassenger.seat, 1,
            "relog passenger seat restored")

        local stale = makeItem("PNC.VehicleSeatReservation")
        local staleData = stale:getModData()
        staleData.PNC_VehicleSeatReservation = true
        staleData.PNC_NPC_ID = "missing_npc"
        staleData.PNC_NPC_NAME = "Missing NPC"
        staleData.PNC_VEHICLE_ID = "vehicle:8"
        staleData.PNC_SEAT = 1
        secondVehicleParts[2]:getItemContainer():AddItem(stale)
        removed = PNC.CompanionVehicle.AuditLoadedReservations(now, true)
        T.equal(removed, 1, "audit removes stale persisted token")
        T.equal(PNC.CompanionVehicle.GetSeatReservation(secondVehicle, 1), true,
            "valid relog reservation remains after stale token cleanup")
    end)

    T.test("debug_companion_recruit", function()
        -- uses shared kernel T
        local ROOT = T.path("ProjectHoomans", "server", "PNC/")

        local records = {
            hostile = { id = "hostile", tacticalClass = "hostile", alive = true },
            neutral = { id = "neutral", tacticalClass = "neutral", alive = true },
            audit = {
                id = "audit",
                tacticalClass = "neutral",
                alive = true,
                social = { personality = { loyalty = 0.5, bravery = 0.4 } },
            },
            companion = { id = "companion", tacticalClass = "colonist", recruited = true },
            stale = {
                id = "stale",
                tacticalClass = "colonist",
                recruited = true,
                alive = true,
            },
            orphaned = {
                id = "orphaned", tacticalClass = "colonist", recruited = true,
                alive = true, ownerUsername = "Tester",
                orderSpec = { kind = "guard" },
            },
        }
        local affiliations = {
            hostile = { factionID = "raiders" },
            stale = { factionID = "player-faction" },
        }
        local transferCalls = 0
        local addCalls = 0
        local needsCalls = 0
        local endedCalls = 0
        local orderCalls = 0
        local communityCreates = 0
        local communityAdds = 0
        local deferredCommits = 0
        local actorCommits = 0
        local playerCommunities = {}
        local communityByNPC = {}

        local function copy(value)
            if type(value) ~= "table" then return value end
            local result = {}
            for k, v in pairs(value) do result[k] = copy(v) end
            return result
        end

        PNC = {
            Persistence = { CoreProvider = {
                EnsureActor = function(record)
                    record.coreBacked = true
                    record.coreActorID = record.id
                    return true
                end,
                SyncPromotedCoreActorToCore = function(record)
                    T.equal(record.recruited, true, "owner is ready for the Core commit")
                    actorCommits = actorCommits + 1
                    return true
                end,
            } },
            PersistenceCoordinator = {
                Commit = function(reason)
                    T.equal(reason, "recruitment")
                    deferredCommits = deferredCommits + 1
                end,
            },
            Const = {
                TACTICAL_CLASS_NEUTRAL = "neutral",
                TACTICAL_CLASS_HOSTILE = "hostile",
                TACTICAL_CLASS_COLONIST = "colonist",
                ORDER_FOLLOW = "follow",
            },
            Core = { LogInfo = function() end, DeepCopy = copy },
            Types = {
                NormalizeTacticalClass = function(value) return tostring(value or "") end,
                ResolveTacticalClass = function(value)
                    return tostring(value and value.tacticalClass or "")
                end,
            },
            Registry = {
                Get = function(id) return records[id] end,
                GetLiveZombie = function() return nil end,
                MarkDirty = function() end,
            },
            Factions = {
                EnsurePlayerFaction = function()
                    return true, "existing", { id = "player-faction" }
                end,
                GetNPCAffiliation = function(id) return affiliations[id] end,
                GetPlayerFaction = function() return { id = "player-faction" } end,
                GetNPCFaction = function(id)
                    return affiliations[id]
                        and { id = affiliations[id].factionID } or nil
                end,
                TransferNPC = function(id, factionID)
                    transferCalls = transferCalls + 1
                    records[id].tacticalClass = "colonist"
                    records[id].recruited = true
                    affiliations[id] = { factionID = factionID }
                    return true, "transferred"
                end,
                AddNPC = function(factionID, id)
                    addCalls = addCalls + 1
                    records[id].tacticalClass = "colonist"
                    records[id].recruited = true
                    affiliations[id] = { factionID = factionID }
                    return true, "added"
                end,
            },
            IndividualNeeds = {
                Ensure = function() needsCalls = needsCalls + 1 end,
            },
            OrderSystem = {
                SetOrder = function(record, order)
                    orderCalls = orderCalls + 1
                    record.orderSpec = order
                end,
            },
            Communities = {
                GetForFaction = function() return playerCommunities end,
                Create = function()
                    communityCreates = communityCreates + 1
                    local community = {
                        id = "community_player",
                        factionID = "player-faction",
                        status = "active",
                        renamePending = true,
                    }
                    playerCommunities[#playerCommunities + 1] = community
                    return true, "created", community
                end,
                AddNPC = function(_, npcID)
                    communityAdds = communityAdds + 1
                    communityByNPC[npcID] = playerCommunities[1]
                    records[npcID].affiliation = {
                        factionID = affiliations[npcID].factionID,
                        communityID = playerCommunities[1].id,
                        membershipStatus = "member",
                    }
                    return true, "added"
                end,
                GetNPCCommunity = function(npcID)
                    return communityByNPC[npcID]
                end,
            },
            ConversationScene = {
                End = function() endedCalls = endedCalls + 1 end,
            },
            RelationshipGraph = {},
            CompanionCommands = {
                IsOwnedByPlayer = function(record, owner)
                    return record.recruited == true
                        and record.ownerUsername == owner:getUsername()
                end,
            },
        }

        T.load("ProjectHoomans", "shared",
            "PNC/Core/Relationships/PNC_RecruitmentPersonalityPolicy.lua")
        T.load("ProjectHoomans", "shared",
            "PNC/Core/Relationships/PNC_RelationshipGraph.lua")
        local Recruit = T.load(ROOT .. "Companions/PNC_DebugCompanionRecruit.lua")
        local player = { getUsername = function() return "Tester" end }

        local recruitRequirement = PNC.RelationshipGraph.GetRequirement("recruit")
        T.near(recruitRequirement.approvalWeight, 0.45,
            "recruit approval weight")
        T.near(recruitRequirement.respectWeight, 0.55,
            "recruit respect weight")
        T.near(recruitRequirement.threshold, 70, "recruit score threshold")
        T.near(recruitRequirement.minimumApproval, 25,
            "recruit approval minimum")
        T.near(recruitRequirement.minimumRespect, 35,
            "recruit respect minimum")
        local auditEligible = Recruit.EvaluateConversation(records.audit, {
            approval = 85,
            respect = 85,
        })
        T.equal(auditEligible.eligible, true,
            "nested social personality can qualify recruitment")
        T.equal(auditEligible.route, "admire", "high relationship uses admire route")
        T.near(auditEligible.loyaltyPenalty, 10,
            "recruitment applies persisted loyalty penalty")
        T.near(auditEligible.braveryPenalty, 10,
            "recruitment reports fear bravery penalty")
        T.near(auditEligible.personalityBreakdown.admire.scoreModifier, -10,
            "admire route exposes loyalty modifier")
        T.near(auditEligible.personalityBreakdown.fear.scoreModifier, -20,
            "fear route exposes personality modifiers")
        T.near(auditEligible.score, 75, "authoritative recruit score")
        local auditRejected = Recruit.EvaluateConversation(records.audit, {
            approval = 65,
            respect = 65,
        })
        T.equal(auditRejected.eligible, false,
            "raised recruit threshold rejects insufficient relationship")
        T.equal(auditRejected.reason, "relationship_threshold",
            "threshold rejection remains explicit")
        T.near(auditRejected.score, 55, "rejected recruit score")

        T.equal(Recruit.IsEligible(records.hostile), true, "hostile eligible")
        T.equal(Recruit.IsEligible(records.neutral), true, "neutral eligible")
        T.equal(Recruit.IsEligible(records.companion), false, "companion not eligible")

        local ok, reason = Recruit.Try(player, { npcID = "hostile" })
        T.equal(ok, true, "hostile recruit succeeds")
        T.equal(reason, "recruited", "hostile recruit result")
        T.equal(transferCalls, 1, "hostile uses canonical transfer")
        T.equal(records.hostile.recruited, true, "hostile becomes companion")
        T.equal(records.hostile.orderSpec.kind, "follow", "hostile follows recruiter")

        ok, reason = Recruit.Try(player, { npcID = "neutral" })
        T.equal(ok, true, "neutral recruit succeeds")
        T.equal(addCalls, 1, "unaffiliated neutral uses canonical add")
        T.equal(records.neutral.recruited, true, "neutral becomes companion")
        T.equal(needsCalls, 2, "companion needs initialized")
        T.equal(endedCalls, 2, "conversation lease ended after recruitment")
        T.equal(orderCalls, 2, "every recruit receives a follow order")
        T.equal(communityCreates, 1, "first companion creates a player community")
        T.equal(communityAdds, 2, "recruits populate the player community")
        T.equal(actorCommits, 2, "each recruit publishes canonical actor ownership")
        T.equal(deferredCommits, 2, "each recruit requests deferred persistence")

        ok, reason = Recruit.Try(player, { npcID = "companion" })
        T.equal(ok, false, "existing companion rejected")
        T.equal(reason, "npc_not_debug_recruitable", "existing companion reason")

        ok, reason = Recruit.Assign(player, records.stale, {
            source = "starting_companion_repair",
            endConversation = false,
        })
        T.equal(ok, true, "existing faction member can repair enrollment")
        T.equal(reason, "recruited", "existing membership repair result")
        T.equal(transferCalls, 1,
            "same-faction repair does not attempt an invalid transfer")
        T.equal(addCalls, 2,
            "same-faction repair uses idempotent faction add")

        local ordersBeforeRepair = orderCalls
        ok, reason = Recruit.ReconcileOwned(player, records.orphaned)
        T.equal(ok, true, "owned orphan membership repaired")
        T.equal(reason, "recruited", "owned orphan repair result")
        T.equal(affiliations.orphaned.factionID, "player-faction",
            "owned orphan joined player faction")
        T.equal(records.orphaned.orderSpec.kind, "guard",
            "membership repair preserves current companion order")
        T.equal(orderCalls, ordersBeforeRepair,
            "membership repair did not force follow")

        records.canonical = {
            id = "canonical", tacticalClass = "colonist", recruited = true,
            alive = true, ownerUsername = "Tester",
        }
        affiliations.canonical = { factionID = "player-faction" }
        communityByNPC.canonical = playerCommunities[1]
        ok, reason = Recruit.ReconcileOwned(player, records.canonical)
        T.equal(ok, true, "canonical membership remains valid")
        T.equal(reason, "unchanged", "canonical membership is not rebuilt")
        T.equal(records.canonical.affiliation.communityID, "community_player",
            "canonical community is mirrored onto the NPC record")
        T.equal(records.canonical.communityId, nil,
            "legacy scheduler community field is not reintroduced")

        records.faction_candidate = {
            id = "faction_candidate", tacticalClass = "colonist",
            recruited = true, alive = true, ownerUsername = "another-player",
        }
        affiliations.faction_candidate = { factionID = "player-faction" }
        communityByNPC.faction_candidate = playerCommunities[1]
        T.equal(PNC.Factions.GetNPCFaction("faction_candidate").id,
            "player-faction", "candidate faction is available to reconciliation")
        T.equal(PNC.Communities.GetNPCCommunity("faction_candidate").factionID,
            "player-faction", "candidate community is available to reconciliation")
        ok, reason = Recruit.ReconcileOwned(player, records.faction_candidate, {
            playerFaction = { id = "player-faction" },
            ownershipContext = { playerKey = "player:canonical:character" },
        })
        T.equal(reason, "unchanged", "candidate repair reason")
        T.equal(ok, true,
            "canonical faction membership can repair a stale ownership projection")
        T.equal(reason, "unchanged",
            "faction candidate repair does not require username ownership")
    end)

    T.test("follow_formation_cache", function()
        -- uses shared kernel T
        local LUA_ROOT =
            T.path("ProjectHoomans", "shared", "")
        T.addPackagePaths()

        local FILE =
            LUA_ROOT .. "PNC/Core/"
            .. "Behaviors/BehaviorCompanion/PNC_BehaviorCompanion.lua"

        local now = 1000
        local scans = 0
        local targetScans = 0
        local records = {}
        local moves = {}
        local ownerMoving = true
        local owner = {
            getForwardDirection = function()
                return {
                    getX = function() return 0 end,
                    getY = function() return 1 end,
                }
            end,
            getOnlineID = function() return 7 end,
            getUsername = function() return "alice" end,
            getVehicle = function() return nil end,
            getX = function() return 0 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
            isPlayerMoving = function() return ownerMoving end,
            isRunning = function() return false end,
            isSprinting = function() return false end,
        }

        for index = 1, 5 do
            records[index] = {
                id = "follower_" .. tostring(index),
                alive = true,
                attackType = "auto",
                orderSpec = { kind = "follow" },
                ownerOnlineID = 7,
                ownerUsername = "alice",
                presenceState = "live",
                runtime = {},
                x = 2 + (index * 0.2),
                y = 0,
                z = 0,
            }
        end

        PNC = {
            Const = {
                ATTACK_TYPE_AUTO = "auto",
                ATTACK_TYPE_NONE = "none",
                FOLLOW_DISTANCE = 1.8,
                FOLLOW_FORMATION_CACHE_MS = 250,
                FOLLOW_FORMATION_MOVING_CACHE_MS = 200,
                FOLLOW_FORMATION_IDLE_CACHE_MS = 1000,
                FOLLOW_THREAT_ACTIVE_SCAN_MS = 150,
                FOLLOW_THREAT_IDLE_SCAN_MS = 350,
                FOLLOW_IDLE_ENTER_DISTANCE = 2.4,
                FOLLOW_IDLE_EXIT_DISTANCE = 3.2,
                FOLLOW_RUN_DISTANCE = 8,
                FOLLOW_SLOT_DISTANCE = 2.25,
                FOLLOW_SLOT_LATERAL = 1.15,
                FOLLOW_SLOT_ROW_DISTANCE = 0.85,
                FOLLOW_SLOT_ROW_LATERAL = 0.25,
                FOLLOW_SLOT_STOP_DISTANCE = 0.35,
                FOLLOW_INDOOR_APPROACH_DISTANCE = 1.6,
                FOLLOW_PERSONAL_SPACE_MIN = 1.25,
                ORDER_FOLLOW = "follow",
            },
            Core = {
                Distance = function(x1, y1, x2, y2)
                    local dx = x2 - x1
                    local dy = y2 - y1
                    return math.sqrt((dx * dx) + (dy * dy))
                end,
                Now = function() return now end,
            },
            Animation = {},
            BehaviorCommon = {
                ClearCombatTarget = function() end,
                GetOwner = function() return owner end,
                HaltMovement = function() end,
                MoveRecord = function(record, _, x, y, z, mode, stopDistance)
                    moves[tostring(record.id)] = {
                        x = x,
                        y = y,
                        z = z,
                        mode = mode,
                        stopDistance = stopDistance,
                    }
                    return true
                end,
            },
            BehaviorTargeting = {
                ResolveCompanionEngageTarget = function()
                    targetScans = targetScans + 1
                    return nil
                end,
            },
            BehaviorCombat = {},
            Perception = {},
            Registry = {
                ForEach = function(callback)
                    scans = scans + 1
                    for index = 1, #records do
                        callback(records[index])
                    end
                end,
            },
        }

        T.load(FILE)

        for index = 1, #records do
            T.truthy(PNC.BehaviorCompanion.Tick(records[index], {}, "FollowOwner"))
        end
        T.truthy(scans == 1, "each follower rebuilt the same formation")
        T.truthy(targetScans == 5,
            "initial follower safety scans did not run")
        local firstTarget = records[1].runtime.followSlotTarget

        now = 1100
        for index = 1, #records do
            PNC.BehaviorCompanion.Tick(records[index], {}, "FollowOwner")
        end
        T.truthy(scans == 1, "formation cache expired too early")
        T.truthy(targetScans == 5,
            "active follower threat scans ignored their negative cache")
        T.truthy(
            records[1].runtime.followSlotTarget == firstTarget,
            "follow steering target was reallocated"
        )

        -- Being close to the owner is not itself a valid formation hold. A lone
        -- follower inside personal space must move back to its assigned rear slot.
        now = 1251
        ownerMoving = false
        records = {
            {
                id = "solo",
                alive = true,
                attackType = "auto",
                orderSpec = { kind = "follow" },
                ownerOnlineID = 7,
                ownerUsername = "alice",
                presenceState = "live",
                runtime = {},
                x = 0.25,
                y = 0,
                z = 0,
            },
        }
        PNC.BehaviorCompanion.Tick(records[1], {}, "FollowOwner")
        T.truthy(targetScans == 6,
            "new follower did not perform an initial safety scan")
        local soloMove = moves.solo
        T.truthy(soloMove ~= nil,
            "close follower accepted a player-blocking hold position")
        T.truthy(
            math.sqrt((soloMove.x * soloMove.x)
                + (soloMove.y * soloMove.y)) >= 2.2,
            "solo follow slot remained inside player personal space"
        )
        T.truthy(soloMove.stopDistance <= 0.35,
            "follow slot tolerance erased the configured spacing")

        now = 1300
        PNC.BehaviorCompanion.Tick(records[1], {}, "FollowOwner")
        T.truthy(scans == 2, "formation cache did not refresh after its window")
        T.truthy(targetScans == 6,
            "idle follower repeated a cached threat scan")

        local building = {}
        local room = {}
        owner.getSquare = function()
            return {
                getBuilding = function() return building end,
                getRoom = function() return room end,
            }
        end
        getCell = function()
            return {
                getGridSquare = function()
                    return {
                        getBuilding = function() return nil end,
                        getRoom = function() return nil end,
                    }
                end,
            }
        end
        records[1].x = 4
        records[1].runtime.followState.sampledTargetExpiresAt = 0
        now = 1600
        PNC.BehaviorCompanion.Tick(records[1], {}, "FollowOwner")
        T.truthy(targetScans == 6,
            "stationary follower threat cache expired too early")
        T.truthy(
            records[1].runtime.followSlotTarget.x == owner:getX()
                and records[1].runtime.followSlotTarget.y == owner:getY(),
            "indoor formation slot remained across a building wall"
        )
        T.truthy(
            records[1].runtime.followSlotTarget.stopDistance == 1.6,
            "indoor doorway approach collapsed into the player's body"
        )

        now = 2150
        PNC.BehaviorCompanion.Tick(records[1], {}, "FollowOwner")
        T.truthy(targetScans == 6,
            "stationary follower threat cache expired too early")

        now = 2151
        PNC.BehaviorCompanion.Tick(records[1], {}, "FollowOwner")
        T.truthy(targetScans == 7,
            "stationary follower safety scan did not refresh on schedule")
    end)

    T.test("follow_formation_stop_cache", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local now = 1000
        local scans = 0
        local owner = {
            getX = function() return 10 end,
            getY = function() return 10 end,
            getZ = function() return 0 end,
            getOnlineID = function() return 7 end,
            getForwardDirection = function()
                return {
                    getX = function() return 0 end,
                    getY = function() return 1 end,
                }
            end,
        }
        local record = {
            id = "stop-cache-follower",
            ownerOnlineID = 7,
            ownerUsername = "alice",
            orderSpec = { kind = "follow" },
            runtime = {},
        }

        PNC = {
            Core = { Now = function() return now end },
            Const = {
                ORDER_FOLLOW = "follow",
                FOLLOW_SLOT_DISTANCE = 2.25,
                FOLLOW_SLOT_LATERAL = 1.15,
                FOLLOW_SLOT_ROW_DISTANCE = 0.85,
                FOLLOW_SLOT_ROW_LATERAL = 0.25,
                FOLLOW_SLOT_STOP_DISTANCE = 0.35,
                FOLLOW_INDOOR_APPROACH_DISTANCE = 1.6,
                FOLLOW_RETARGET_OWNER_DISTANCE = 0.75,
                FOLLOW_RETARGET_MAX_MS = 650,
            },
            BehaviorCompanion = { Internal = {} },
            Registry = {
                ForEach = function(callback)
                    scans = scans + 1
                    callback(record)
                end,
            },
            TraversalQuery = {},
        }

        local Internal = PNC.BehaviorCompanion.Internal
        Internal.GetFollowState = function(value)
            value.runtime.followState = value.runtime.followState or {}
            return value.runtime.followState
        end
        Internal.GetFollowOwnerKey = function()
            return "id:7"
        end
        Internal.ResolveOwnerForward = function()
            return 0, 1
        end

        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Behaviors/BehaviorCompanion/PNC_BehaviorCompanion_FollowFormation.lua"
        )

        local target = Internal.ResolveSampledFollowSlot(record, owner, true, now)
        T.truthy(target, "moving follower did not receive a formation target")
        T.equal(scans, 1, "initial formation target did not build one cache")

        now = 1100
        local stoppedTarget = Internal.ResolveSampledFollowSlot(
            record,
            owner,
            false,
            now
        )
        T.equal(stoppedTarget, target,
            "owner stop replaced a still-fresh formation target")
        T.equal(scans, 1,
            "owner stop rebuilt the formation cache for the same follower")
        T.falsy(record.runtime.followState.sampledOwnerMoving,
            "owner stop did not update the sampled motion state")
    end)

    T.test("follow_hazard_cache", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "shared" } })

        local now = 1000
        local queryCalls = 0
        local zombie = {
            getX = function() return 1 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
            isDead = function() return false end,
        }

        PNC = {
            Core = {
                Now = function() return now end,
                DistanceSq = function(x1, y1, x2, y2)
                    local dx = x2 - x1
                    local dy = y2 - y1
                    return (dx * dx) + (dy * dy)
                end,
                IsManagedNPCBody = function() return false end,
            },
            Const = {
                FOLLOW_HORDE_AVOID_RADIUS = 6.5,
                FOLLOW_HORDE_NEAR_DISTANCE = 2.4,
                FOLLOW_HORDE_AVOID_COUNT = 3,
                FOLLOW_HORDE_SCAN_MS = 150,
                COMBAT_HORDE_RADIUS = 5.5,
                ORDER_FOLLOW = "follow",
            },
            SpatialIndex = {
                QueryZombies = function()
                    queryCalls = queryCalls + 1
                    return { zombie }
                end,
            },
            Perception = {},
            PerformanceScalingDiagnostics = {
                Enabled = true,
                Increment = function() end,
            },
            BehaviorCompanion = { Internal = {} },
        }

        T.load("ProjectHoomans", "shared",
            "PNC/Core/Perception/PNC_Perception.lua")
        T.load("ProjectHoomans", "shared",
            "PNC/Core/Behaviors/BehaviorCompanion/PNC_BehaviorCompanion_Internal.lua")
        T.load("ProjectHoomans", "shared",
            "PNC/Core/Behaviors/BehaviorCompanion/PNC_BehaviorCompanion_FollowHazards.lua")

        local firstRecord = {
            ownerOnlineID = 7,
            ownerUsername = "alice",
            x = 0,
            y = 0,
            z = 0,
            runtime = {},
        }
        local secondRecord = {
            ownerOnlineID = 7,
            ownerUsername = "alice",
            x = 2,
            y = 0,
            z = 0,
            runtime = {},
        }
        local firstBody = {
            getX = function() return 0 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
        }
        local secondBody = {
            getX = function() return 2 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
        }

        local first = PNC.BehaviorCompanion.Internal.AssessFollowHazards(
            firstRecord,
            firstBody,
            now
        )
        local second = PNC.BehaviorCompanion.Internal.AssessFollowHazards(
            secondRecord,
            secondBody,
            now + 1
        )

        T.equal(queryCalls, 1,
            "nearby followers did not share the short-lived candidate query")
        T.equal(first.count, 1,
            "first follower lost its exact hazard-distance result")
        T.equal(second.count, 1,
            "second follower lost its exact hazard-distance result")
        T.equal(first.combatCount, 1,
            "hazard scan did not produce the combat horde count")
        T.equal(second.combatCount, 1,
            "shared candidate scan did not preserve per-follower combat count")
    end)
end)

return T.finish("companion_orders.companion_orders_alpha")
