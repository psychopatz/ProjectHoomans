-- Consolidated ProjectHoomans domain test suite: semantics_convo_engine/semantics_convo_engine_kilo (7 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("semantics_convo_engine.semantics_convo_engine_kilo", function()
    T.test("semantic_whereabouts_request", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "client" },
        })

        local clientState = {
            pendingSemanticCognition = {},
            semanticCognitionDialogueRequests = {},
        }
        PNC = {
            Network = { ClientState = clientState },
            Client = {},
        }

        PNC.Client.RequestSemanticCognition = function(npcID, options)
            clientState.pendingSemanticCognition[npcID] = {
                requestID = "fact:1",
                subject = options.subject,
                targetID = options.targetID,
            }
            return true, "queued", "fact:1"
        end

        local Requests = T.load(
            "ProjectHoomans", "client",
            "PNC/ConvoEngine/Dialogue/Input_Requests.lua"
        )
        local session = {
            conversationID = "conversation:whereabouts",
        }
        local view = {
            spec = {
                npcID = "npc-speaker",
                context = {
                    conversationLifecycleState = { token = "lease:whereabouts" },
                },
            },
            session = session,
        }

        local accepted, reason, requestID, waiting = Requests.RequestCognitionForIR(
            view,
            {
                intent = "QUESTION",
                subject = "COMMUNITY_ROLE_WHEREABOUTS",
                target = {
                    kind = "community_role",
                    id = "trader",
                    role = "trader",
                    unresolved = false,
                },
                extensions = {
                    facts = {
                        COMMUNITY_ROLE_WHEREABOUTS = { status = "known" },
                    },
                },
            }
        )
        T.equal(accepted, true,
            "live whereabouts facts refresh even when a prior fact is known")
        T.equal(reason, "queued", "live fact request keeps the transport reason")
        T.equal(requestID, "fact:1", "live fact request preserves correlation")
        T.equal(waiting, true, "live fact request enters the deferred dialogue lane")
        T.equal(session.semanticFactRequestID, "fact:1",
            "live fact request binds the dialogue session")
        T.equal(
            clientState.semanticCognitionDialogueRequests["fact:1"].kind,
            "fact",
            "live fact request is typed separately from gossip")
    end)

    T.test("semantic_world_context", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PNC = {}

        local now = 1000
        local precipitation = 0.40
        local climateCalls = 0
        local player = {}
        function player:getX() return 101.5 end
        function player:getY() return 202.5 end
        function player:getZ() return 0 end
        function player:isInARoom() return false end

        local gameTime = {}
        function gameTime:getWorldAgeHours() return 49.5 end
        function gameTime:getYear() return 1993 end
        -- GameTime's month/day accessors are zero-based in the engine.
        function gameTime:getMonth() return 6 end
        function gameTime:getDay() return 13 end
        function gameTime:getTimeOfDay() return 13.5 end
        function gameTime:getHour() return 13 end
        function gameTime:getMinutes() return 30 end

        local climate = {}
        function climate:getPrecipitationIntensity()
            climateCalls = climateCalls + 1
            return precipitation
        end
        function climate:isRaining() return precipitation > 0 end
        function climate:getFogIntensity() return 0.25 end
        function climate:getAirTemperatureForCharacter(value)
            if value ~= player then error("non-character weather argument") end
            return 18.5
        end

        getTimeInMillis = function() return now end
        getGameTime = function() return gameTime end
        getClimateManager = function() return climate end
        getSpecificPlayer = function() return player end

        local World = T.load(
            "ProjectHoomans",
            "client",
            "PNC/ConvoEngine/PNC_SemanticWorldContext.lua"
        )
        World.Clear()
        local resolvedTimeOfDay
        World.SetTimeBandResolver(function(timeOfDay)
            resolvedTimeOfDay = timeOfDay
            return "sunset"
        end)

        local first = World.Get({ player = player, force = true })
        T.equal(first.kind, "world_context", "world context kind")
        T.equal(first.gameDay, 2, "world age produces compact game day")
        T.equal(first.time.hour, 13, "calendar hour is captured")
        T.equal(first.time.minute, 30, "calendar minute is captured")
        T.equal(first.time.band, "sunset", "time band uses its injected resolver")
        T.equal(resolvedTimeOfDay, 13.5,
            "time band resolver receives the world time snapshot")
        T.equal(first.calendar.year, 1993, "calendar year is captured")
        T.equal(first.calendar.month, 7, "calendar month is normalized to one-based")
        T.equal(first.calendar.day, 14, "calendar day is normalized to one-based")
        T.equal(first.weather.raining, true, "rain state is captured")
        T.equal(first.weather.foggy, true, "fog state is derived")
        T.near(first.weather.temperatureC, 18.5, 0.001,
            "temperature is captured when the API is available")
        T.equal(first.environment.indoors, false, "local indoor state is captured")
        T.near(first.environment.position.x, 101.5, 0.001,
            "local position is captured")

        local identityOnly = World.Get({
            player = "Friend",
            cacheKey = "identity_only",
            force = true,
        })
        T.near(identityOnly.weather.temperatureC, 18.5, 0.001,
            "display identity is not passed to character weather APIs")

        now = 1500
        precipitation = 0
        local cached = World.Get({ player = player })
        T.equal(cached, first, "world context is cached within the sampling window")
        T.equal(cached.weather.raining, true, "cached weather remains internally consistent")

        now = 2201
        local refreshed = World.Get({ player = player })
        T.falsy(refreshed == first, "expired world context is resampled")
        T.equal(refreshed.weather.raining, false, "resampled rain state updates")
        T.truthy(climateCalls >= 2, "weather provider was sampled again")

        getGameTime = nil
        getClimateManager = nil
        getSpecificPlayer = nil
        local unavailable = World.Sample({ now = 4000 })
        T.equal(unavailable.time.available, false,
            "missing game time is represented as unavailable")
        T.equal(unavailable.weather.source, "unavailable",
            "missing climate state is represented as unavailable")
    end)

    T.test("semantic_world_target_hint_authority", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PsychopatzCore = {}
        local objectName = "IsoObject"
        local object = {
            getObjectName = function() return "IsoObject" end,
            getName = function() return objectName end,
            getSpriteName = function()
                return objectName == "chair" and nil or "trashcontainers_01_16"
            end,
            getSprite = function()
                return {
                    getName = function()
                        return objectName == "chair" and nil
                            or "trashcontainers_01_16"
                    end,
                }
            end,
            getID = function() return 88 end,
        }
        local calls = 0
        PNC = {
            NearbyResourceLocator = {
                FindObject = function(_, options)
                    calls = calls + 1
                    local candidate = {
                        object = object,
                        key = "trashcontainers_01_16@12:14:0#88",
                        x = 12.5,
                        y = 14.5,
                        z = 0,
                    }
                    return options.accept(candidate) and candidate or nil
                end,
            },
            ConvoEngine = {},
        }

        local Semantic = T.load(
            "PsychopatzCore",
            "common",
            "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/PNC_SemanticWorldTargetCatalog.lua"
        )
        local Contract = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/PNC_SemanticTaskRequest.lua"
        )
        T.load(
            "ProjectHoomans",
            "server",
            "PNC/ConvoEngine/PNC_SemanticWorldTargetResolver.lua"
        )
        local Resolver = PNC.ConvoEngine.WorldTargetResolver

        local ir = Semantic.IR.New({
            rawText = "wait at the recycel bin",
            normalizedText = "wait at the recycel bin",
            intent = "REQUEST",
            speechAct = "REQUEST",
            action = "WAIT_AT",
            target = {
                kind = "phrase",
                text = "recycel bin",
                unresolved = true,
                clientHint = {
                    version = 1,
                    source = "client_loaded_world",
                    kind = "recycle_bin",
                    x = 12.5,
                    y = 14.5,
                    z = 0,
                    score = 0.93,
                },
            },
            confidence = 0.94,
        })
        local request = Contract.FromIR(ir, {
            requestID = "dialogue:hint:1",
            rawText = ir.rawText,
            recipient = { id = "npc:alice" },
        })
        T.truthy(request and request.target and request.target.clientHint,
            "the task contract preserves a primitive client hint")
        T.falsy(request.target.clientHint.object,
            "request normalization strips any live object from the hint")

        local target, reason = Resolver.Resolve(request.target, {
            record = { x = 10, y = 10, z = 0 },
        })
        T.truthy(target, "the server resolves a hinted object through its own locator")
        T.equal(reason, nil, "a valid client hint has no resolution error")
        T.equal(target.kind, "recycle_bin", "the server keeps the canonical target kind")
        T.equal(target.targetID, "trashcontainers_01_16@12:14:0#88",
            "the server, not the client, supplies the authoritative object identity")
        T.equal(target.clientHintAccepted, true,
            "the server reports that the hint matched an authoritative object")
        T.falsy(target.object, "the final assignment remains primitive")
        T.equal(calls, 1, "a valid hint needs one bounded authoritative lookup")

        local rejected = Resolver.Resolve({
            kind = "phrase",
            text = "bin",
            unresolved = true,
            clientHint = {
                kind = "campfire",
                x = 99999,
                y = 99999,
                z = 0,
                score = 1,
            },
        }, { record = { x = 10, y = 10, z = 0 } })
        T.truthy(rejected, "a bad hint falls back to server-side target discovery")
        T.equal(rejected.clientHintAccepted, false,
            "a mismatched or stale hint is never treated as authoritative")
        T.equal(rejected.clientHintRejected, true,
            "hint rejection remains visible to semantic diagnostics")

        objectName = "chair"
        local chairTarget, chairReason = Resolver.Resolve({
            kind = "phrase",
            text = "chair",
        }, { record = { x = 10, y = 10, z = 0 } })
        T.truthy(chairTarget, "catalog profiles support ordinary world objects")
        T.equal(chairReason, nil, "a generic catalog object resolves without an LLM")
        T.equal(chairTarget.kind, "chair",
            "the generic provider preserves the registered profile kind")
        objectName = "IsoObject"
    end)

    T.test("semantic_world_target", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local acceptedCalls = 0
        local campfire = {
            getID = function() return 77 end,
            isCampfire = function() return true end,
        }
        local globalCampfire = {
            getX = function() return 30 end,
            getY = function() return 31 end,
            getZ = function() return 0 end,
        }
        local globalCampfireSquare = {
            getX = function() return 30 end,
            getY = function() return 31 end,
            getZ = function() return 0 end,
            getCampfire = function() return globalCampfire end,
        }

        PNC = {
            NearbyResourceLocator = {
                FindObject = function(_, options)
                    acceptedCalls = acceptedCalls + 1
                    if tostring(options.cacheKey or "")
                        == "semantic_campfire:campfire@30:31:0"
                    then
                        T.truthy(options.specialObject,
                            "campfire lookup provides the special-object hook")
                        local special = options.specialObject
                            and options.specialObject(globalCampfireSquare)
                        T.truthy(special, "special-object hook finds the global campfire")
                        local candidate = special and {
                            object = special.object,
                            key = special.key,
                            source = special.source,
                            x = 30.5, y = 31.5, z = 0,
                        } or nil
                        return candidate and options.accept(candidate) and candidate
                            or nil
                    end
                    local candidate = {
                        object = campfire,
                        key = "campfire@12:14:0#77",
                        x = 12.5, y = 14.5, z = 0,
                    }
                    return options.accept(candidate) and candidate or nil
                end,
            },
            FacilityInteractionTargets = {
                ResolveResource = function(resource)
                    return {
                        {
                            kind = "seat",
                            targetID = resource.resourceKey,
                            x = 20.5, y = 21.5, z = 0,
                            validSpot = true,
                        },
                    }
                end,
            },
            ConvoEngine = {},
        }

        T.load(
            "ProjectHoomans",
            "server",
            "PNC/ConvoEngine/PNC_SemanticWorldTargetResolver.lua"
        )
        local Resolver = PNC.ConvoEngine.WorldTargetResolver

        local direct = Resolver.Resolve({ kind = "world_point", x = 1, y = 2, z = 0,
            stopDistance = 1.2 })
        T.equal(direct.x, 1, "direct target remains primitive")
        T.equal(direct.stopDistance, 1.2, "direct stop distance is retained")

        local campTarget, campReason = Resolver.Resolve({
            kind = "campfire", radius = 16,
        }, {
            record = { x = 10, y = 10, z = 0 },
        })
        T.truthy(campTarget, "nearest campfire resolves")
        T.equal(campReason, nil, "campfire has no resolution error")
        T.equal(campTarget.targetID, "campfire@12:14:0#77",
            "campfire uses a stable locator key")
        T.equal(campTarget.objectKind, "campfire", "campfire kind is explicit")
        T.equal(campTarget.x, 12.5, "campfire coordinate is copied")
        T.falsy(campTarget.object, "Java object does not cross the boundary")
        T.equal(acceptedCalls, 1, "campfire lookup is bounded to one locator call")

        local globalCampTarget, globalCampReason = Resolver.Resolve({
            kind = "campfire",
            targetID = "campfire@30:31:0",
        }, {
            record = { x = 28, y = 29, z = 0 },
        })
        T.truthy(globalCampTarget,
            "global campfire resolves through the square hook: "
                .. tostring(globalCampReason))
        T.equal(globalCampReason, nil, "global campfire has no resolution error")
        T.equal(globalCampTarget.targetID, "campfire@30:31:0",
            "global campfire receives a stable coordinate identity")
        T.equal(globalCampTarget.x, 30.5,
            "global campfire uses the square center as its approach point")
        T.equal(acceptedCalls, 2, "global campfire lookup is bounded")

        local resourceTarget = Resolver.Resolve({
            kind = "facility_resource",
            resource = { resourceKey = "seat:1" },
        })
        T.equal(resourceTarget.kind, "seat", "facility target is normalized")
        T.equal(resourceTarget.targetID, "seat:1",
            "facility target keeps its primitive identity")
        T.equal(resourceTarget.x, 20.5, "facility target keeps its approach point")

        local _, missingReason = Resolver.Resolve({ kind = "campfire" }, {
            record = nil,
        })
        T.equal(missingReason, "world_origin_unavailable",
            "world lookup fails safely without an origin")
    end)

    T.test("server_inventory_semantic", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local leaseChecks = 0
        local revisionChecks = 0
        local transferCalls = 0
        local syncCalls = 0
        local player = {}
        local record = { id = "npc:alice" }

        PsychopatzCore = {
            RuntimeRole = {
                AllowsServerCode = function() return true end,
            },
        }
        PNC = {
            Registry = {},
            Network = {
                SendCharacterPayload = function() syncCalls = syncCalls + 1 end,
            },
            Conversation = {
                Authority = {
                    Internal = {
                        ValidateLease = function(owner, npc, token)
                            leaseChecks = leaseChecks + 1
                            return owner == player and npc == record
                                and token == "lease:1", "invalid_lease"
                        end,
                    },
                },
            },
            ServerInventory = {
                Internal = {
                    checkRevision = function(_, args)
                        revisionChecks = revisionChecks + 1
                        if args.inventoryRevision ~= 7 then
                            return false, "revision_conflict", {
                                currentInventoryRevision = 7,
                            }
                        end
                        return true, 7
                    end,
                    transferNPCToPlayer = function(owner, npc, args, revision)
                        transferCalls = transferCalls + 1
                        T.equal(owner, player, "transfer receives the player")
                        T.equal(npc, record, "transfer receives the NPC record")
                        T.equal(revision, 7,
                            "transfer receives the checked revision")
                        T.equal(args.direction, "npc_to_player",
                            "semantic transfer preserves direction")
                        return true, "transferred_to_player"
                    end,
                },
            },
        }

        local Service = T.load(
            "ProjectHoomans",
            "server",
            "PNC/Server/ServerInventory/PNC_ServerInventory_Semantic.lua"
        )

        local invalidDirection, invalidDirectionReason =
            Service.SemanticTransferNPCToPlayer(player, record, {
                direction = "player_to_npc",
                conversationToken = "lease:1",
                inventoryRevision = 7,
            })
        T.falsy(invalidDirection, "semantic transfer rejects wrong direction")
        T.equal(invalidDirectionReason, "semantic_direction_invalid",
            "wrong direction is diagnosable")

        local invalidLease, invalidLeaseReason =
            Service.SemanticTransferNPCToPlayer(player, record, {
                direction = "npc_to_player",
                conversationToken = "lease:bad",
                inventoryRevision = 7,
            })
        T.falsy(invalidLease, "semantic transfer rejects an invalid lease")
        T.equal(invalidLeaseReason, "invalid_lease",
            "invalid lease is returned from conversation authority")

        local conflict, conflictReason =
            Service.SemanticTransferNPCToPlayer(player, record, {
                direction = "npc_to_player",
                conversationToken = "lease:1",
                inventoryRevision = 6,
            })
        T.falsy(conflict, "semantic transfer rejects stale inventory state")
        T.equal(conflictReason, "revision_conflict",
            "stale inventory reason is preserved")
        T.equal(syncCalls, 1, "revision conflicts trigger an authoritative resync")

        local accepted, acceptedReason =
            Service.SemanticTransferNPCToPlayer(player, record, {
                direction = "npc_to_player",
                conversationToken = "lease:1",
                inventoryRevision = 7,
                itemIDs = { "item:apple:1" },
            })
        T.equal(accepted, true, "valid semantic transfer delegates successfully")
        T.equal(acceptedReason, "transferred_to_player",
            "transfer result is preserved")
        T.equal(leaseChecks, 3, "each transfer validates the conversation lease")
        T.equal(revisionChecks, 2,
            "revision check runs only after authority validation")
        T.equal(transferCalls, 1,
            "only a fully authorized current transfer reaches mutation")
    end)

    T.test("travel_convoy_compression", function()
        -- Regression coverage for unified PNC.Travel.Convoys compression,
        -- O(1) route planning, unison abstract progression, arrival boundary tolerance,
        -- and PsychopatzCore corridor detour pruning.
        -- uses shared kernel T
        T.addPackagePaths()

        local CoreInventory = require "PsychopatzCore/Inventory/PsychopatzInventory"
        local C = require "PsychopatzCore/Inventory/PsychopatzInventoryConstants"

        local nowMs = 1000
        local worldHour = 0
        local records = {}
        local planCalls = 0
        local routeBroadcasts = 0

        getGameTime = function()
            return { getWorldAgeHours = function() return worldHour end }
        end

        local function deepCopy(v)
            if type(v) ~= "table" then return v end
            local out = {}
            for k, val in pairs(v) do out[k] = deepCopy(val) end
            return out
        end

        local baseRecord = {
            id = "base:1",
            communityID = "colony:1",
            baseZoneId = "zone:1",
            x = 500, y = 500, z = 0, radius = 6,
        }

        PNC = {
            Const = {
                PRESENCE_LIVE = "live",
                PRESENCE_ABSTRACT = "abstract",
                PRESENCE_CORPSE = "corpse",
                ORDER_TRAVEL = "travel",
                ORDER_FOLLOW = "follow",
                ORDER_ROAM = "roam",
                ORDER_GUARD = "guard",
                ROAM_MODE_AREA = "area",
                ROAM_DEFAULT_RADIUS = 6,
                TRAVEL_SCHEMA_VERSION = 2,
                TRAVEL_DEFAULT_ARRIVAL_ACTION = "roam",
                TRAVEL_ROUTE_MAX_POINTS = 128,
                TRAVEL_METADATA_MAX_DEPTH = 3,
                TRAVEL_METADATA_MAX_ENTRIES = 64,
                TRAVEL_SPEED_WALK_TILES_PER_HOUR = 300,
                TRAVEL_SPEED_RUN_TILES_PER_HOUR = 480,
                TRAVEL_ARRIVAL_RADIUS = 2,
                TRAVEL_POSITION_REFRESH_MS = 250,
                TRAVEL_LIVE_MAX_DISTANCE = 64,
                MATERIALIZE_DISTANCE = 28,
                ABSTRACT_DISTANCE = 40,
            },
            Core = {
                Now = function() return nowMs end,
                IsAuthority = function() return true end,
                GenerateID = function(prefix)
                    nowMs = nowMs + 1
                    return tostring(prefix) .. ":" .. tostring(nowMs)
                end,
                DeepCopy = deepCopy,
                LogWarn = function() end,
                LogInfo = function() end,
                ResolvePlayerByUsername = function() return nil end,
            },
            Registry = {
                Get = function(id) return records[tostring(id)] end,
                ForEach = function(cb)
                    for id, rec in pairs(records) do cb(rec, id) end
                end,
                MarkDirty = function() end,
                GetLiveZombie = function() return nil end,
            },
            Network = {
                QueueRosterDelta = function(_, _, _, includeRoute)
                    if includeRoute == true then
                        routeBroadcasts = routeBroadcasts + 1
                    end
                end,
                BroadcastRecord = function() end,
                SendCharacterPayload = function() end,
            },
            Scheduler = { SLOT_MS = 50, Schedule = function() end },
            SimulationClock = { Wake = function() end },
            SpatialIndex = { UpdateNPC = function() end },
            OrderSystem = {
                Normalizers = { travel = true },
                SetOrder = function(rec, order)
                    rec.orderSpec = order
                    rec.runtime = rec.runtime or {}
                    rec.runtime.followOrderActive = (order and order.kind == "follow") or nil
                end,
            },
            CompanionCommands = { IsOwnedByPlayer = function() return true end },
            BaseService = {
                Get = function(id) return tostring(id) == "base:1" and baseRecord or nil end,
                GetByCommunity = function() return baseRecord end,
                GetForColony = function() return baseRecord end,
                GetForFaction = function() return baseRecord end,
                GetForPlayer = function() return baseRecord end,
            },
            StockpileAccessService = {
                FindNearest = function(baseId)
                    if tostring(baseId) == "base:1" then
                        return { id = "stockpile:1", x = 500, y = 500, z = 0, radius = 3 }
                    end
                end,
            },
            Inventory = {
                EnsureRecordInventory = function(rec) return rec.inventory end,
                RemoveItems = function(rec, ids)
                    for _, id in ipairs(ids) do rec.inventory.items[id] = nil end
                    rec.inventory.revision = (tonumber(rec.inventory.revision) or 0) + 1
                    return true
                end,
                ApplyDelta = function() return true end,
                RestoreSnapshot = function(rec, snap) rec.inventory = deepCopy(snap) end,
            },
        }

        -- Mock SurvivorWorld RoutePlanner to count exact A* PlanRoute calls
        PsychopatzCore = PsychopatzCore or {}
        PsychopatzCore.SurvivorWorld = {
            RoutePlanner = {
                PlanRoute = function(origin, dest)
                    planCalls = planCalls + 1
                    return {
                        { x = origin.x, y = origin.y, z = 0 },
                        { x = (origin.x + dest.x) * 0.5, y = (origin.y + dest.y) * 0.5, z = 0 },
                        { x = dest.x, y = dest.y, z = 0 },
                    }, "corridor_planned"
                end,
            },
        }

        package.preload["PsychopatzCore/World/PC_ZoneRegistry"] = function()
            return {
                get = function(id)
                    if tostring(id) == "zone:1" then
                        return {
                            geometry = {
                                levels = { [0] = { rows = { [500] = { 498, 502 } } } },
                                minX = 498, maxX = 502, minY = 498, maxY = 502,
                            },
                        }
                    end
                end,
            }
        end
        package.preload["PsychopatzCore/World/PC_GridRegion"] = function()
            return {
                containsXY = function(region, x, y)
                    return x >= region.minX and x <= region.maxX
                        and y >= region.minY and y <= region.maxY
                end,
            }
        end

        local SHARED = T.path("ProjectHoomans", "shared", "PNC/Core/")
        local SERVER = T.path("ProjectHoomans", "server", "PNC/")

        T.load(SHARED .. "Travel/PNC_Travel.lua")
        T.load(SERVER .. "Production/PNC_HomeDutyService.lua")

        local storageObj = {
            id = "storage:1", tier = 1, revision = 1, ownerFactionId = "faction:1",
            inventory = CoreInventory.createVirtualInventory({ maxWeight = 500 }),
        }
        PNC.ColonyStorageDefinitions = { GetCapacity = function() return 500 end }
        PNC.ColonyStorageRepository = {
            Get = function(id) return tostring(id) == "storage:1" and storageObj or nil end,
            MarkDirty = function() end,
        }
        package.preload["PNC/Core/Colony/Storage/PNC_ColonyStorageDefinitions"] = function()
            return PNC.ColonyStorageDefinitions
        end
        package.preload["PNC/Colony/Storage/PNC_ColonyStorageRepository"] = function()
            return PNC.ColonyStorageRepository
        end
        package.preload["PNC/Core/Inventory/PNC_InventoryItemState"] = function()
            return {
                Encode = function(item, qty)
                    local rec = {}
                    rec[C.TYPE_ID] = CoreInventory.getItemTypeId(item.type, true)
                    rec[C.QUANTITY] = qty or 1
                    rec[C.UNIT_WEIGHT] = tonumber(item.weight) or 1.0
                    return rec
                end,
            }
        end

        PNC.ColonyStorageService = { Internal = {} }
        T.load(SERVER .. "Colony/Storage/ColonyStorageService/PNC_ColonyStorageService_Internal.lua")
        T.load(SERVER .. "Colony/Storage/ColonyStorageService/PNC_ColonyStorageService_SourceAdapters.lua")
        T.load(SERVER .. "Colony/Storage/ColonyStorageService/PNC_ColonyStorageService_Deposits.lua")

        local StorageService = PNC.ColonyStorageService
        StorageService.Metrics = { deposits = 0, transferFailures = 0, capacityRejects = 0 }
        StorageService.ProcessedRequests = {}
        StorageService.ResolveForPlayer = function() return storageObj end
        StorageService.BuildPlayerAccess = function()
            return { hasStockpile = true, baseId = "base:1" }
        end

        local player = { getUsername = function() return "psychopatz" end }

        -- =========================================================================
        -- TEST 1: 6 companions ordered to deposit_storage coalesce into 1 convoy,
        --         plan route ONCE (O(1)), broadcast full route ONCE, move in unison,
        --         and all 6 complete CompleteNPCCourier on arrival
        -- =========================================================================
        local squad = {}
        for i = 1, 6 do
            local rec = {
                id = "npc:convoy_" .. tostring(i),
                name = "Member " .. tostring(i),
                alive = true,
                x = 100 + i, y = 100, z = 0,
                presenceState = "abstract",
                affiliation = { communityID = "colony:1" },
                orderSpec = { kind = "follow", ownerUsername = "psychopatz" },
                runtime = { followOrderActive = true },
                inventory = {
                    revision = 1,
                    items = {
                        loot = { id = "loot", type = "Base.TinnedBeans", stack = 1, weight = 0.8, container = "root" },
                    },
                    containers = { root = { id = "root", items = { "loot" } } },
                },
            }
            records[rec.id] = rec
            squad[i] = rec
            local ok, reason = StorageService.RequestNPCCourierDeposit(player, {
                requestId = "convoy_req:" .. tostring(i),
                npcId = rec.id,
                storageId = "storage:1",
            })
            T.equal(ok, true, "member " .. i .. " courier accepted")
            T.equal(reason, "courier_returning_home", "member " .. i .. " returning home")
        end

        T.equal(planCalls, 1, "6-NPC batch called RoutePlanner.PlanRoute exactly ONCE")
        T.equal(routeBroadcasts, 1, "6-NPC batch sent includeRoute=true delta only ONCE (leader)")
        local sharedConvoyId = squad[1].travel.convoyId
        T.truthy(sharedConvoyId, "leader assigned a convoyId")
        for i = 2, 6 do
            T.equal(squad[i].travel.convoyId, sharedConvoyId, "member " .. i .. " joined same convoy")
            T.equal(squad[i].travel.route, squad[1].travel.route, "member " .. i .. " shares exact immutable route table")
        end

        -- Advance mid-way: all 6 advance in unison within tight formation
        worldHour = worldHour + 0.5
        local midAdv = PNC.Travel.Service.RefreshAbstractPositions(nowMs + 1000, true)
        T.equal(midAdv, 6, "RefreshAbstractPositions advanced all 6 convoy members")
        for i = 2, 6 do
            local dx = math.abs(squad[i].x - squad[1].x)
            local dy = math.abs(squad[i].y - squad[1].y)
            T.truthy(dx <= 3.0 and dy <= 3.0, "member " .. i .. " moving in tight unison with leader")
        end

        -- Advance to arrival: all 6 arrive and complete courier deposit
        worldHour = worldHour + 5.0
        PNC.Travel.Service.RefreshAbstractPositions(nowMs + 2000, true)
        for i = 1, 6 do
            T.equal(squad[i].travel.state, "arrived", "member " .. i .. " arrived")
            T.equal(squad[i].runtime.storageCourier.state, "COMPLETED",
                "member " .. i .. " completed courier deposit")
            T.equal(squad[i].inventory.items.loot, nil, "member " .. i .. " deposited loot")
        end

        -- =========================================================================
        -- TEST 2: Edge-of-base arrival (1.5 tiles outside polygon) completes cleanly
        --         without courier_not_home loop
        -- =========================================================================
        local edgeNPC = {
            id = "npc:edge",
            name = "Edge Arrival",
            alive = true,
            x = 503.5, y = 500, z = 0, -- 1.5 tiles outside maxX=502 polygon
            presenceState = "live",
            affiliation = { communityID = "colony:1" },
            runtime = {
                storageCourier = {
                    id = "c:edge", state = "RETURNING_HOME",
                    storageId = "storage:1", baseId = "base:1",
                    requestedBy = "psychopatz", revision = 1,
                },
            },
            inventory = {
                revision = 1,
                items = {
                    loot = { id = "loot", type = "Base.Apple", stack = 1, weight = 0.2, container = "root" },
                },
                containers = { root = { id = "root", items = { "loot" } } },
            },
        }
        records[edgeNPC.id] = edgeNPC
        local edgeOk, edgeReason = StorageService.CompleteNPCCourier(edgeNPC, {
            arrivedAtHome = true,
            homePoint = { x = 500, y = 500, z = 0, radius = 3 },
        })
        T.equal(edgeOk, true, "edge-of-base arrival completes without courier_not_home")
        T.equal(edgeReason, "deposited", "edge arrival deposited cleanly")
        T.equal(edgeNPC.runtime.storageCourier.state, "COMPLETED", "edge courier COMPLETED")
    end)

    T.test("zombie_observation_semantic", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
        })

        local now = 1000
        local countCalls = 0
        local hordeCalls = 0

        PNC = {
            Const = {
                ZOMBIE_TARGET_RADIUS = 12,
                COMBAT_HORDE_RADIUS = 5.5,
                COMBAT_HORDE_COUNT = 4,
                ZOMBIE_OBSERVATION_CACHE_MS = 750,
            },
            Core = {
                Now = function() return now end,
            },
            Perception = {
                CountZombiesInFrame = function(_, radius)
                    countCalls = countCalls + 1
                    if radius <= 5.5 then return 8 end
                    return 11
                end,
            },
            SocialEventHooks = {
                ObserveZombieHorde = function(_, count, threshold, observedAt, source)
                    hordeCalls = hordeCalls + 1
                    T.equal(count, 8, "ambient horde count")
                    T.equal(threshold, 4, "ambient horde threshold")
                    T.equal(observedAt, now, "ambient horde timestamp")
                    T.equal(source, "zombie_observation",
                        "canonical semantic horde observation source")
                    return true, "event"
                end,
            },
        }

        local Observation = T.load(
            "ProjectHoomans", "shared",
            "PNC/Core/Perception/PNC_ZombieObservation.lua"
        )

        T.equal(Observation.Classify(0).band, "none", "zero band")
        T.equal(Observation.Classify(2).band, "few", "few band")
        T.equal(Observation.Classify(5).band, "several", "several band")
        T.equal(Observation.Classify(8).band, "horde", "horde band")
        T.equal(Observation.Classify(14).band, "massive_horde", "massive horde band")

        local record = {
            id = "npc:test",
            alive = true,
            presenceState = "live",
            x = 10, y = 20, z = 0,
            runtime = {},
        }
        local first = Observation.ObserveRecord(record, now)
        T.equal(first.nearbyCount, 11, "nearby count")
        T.equal(first.hordeCount, 8, "horde count")
        T.equal(first.band, "horde", "runtime band")
        T.truthy(first.tacticalHorde, "tactical horde")
        T.equal(countCalls, 2, "one frame supports two bounded radius counts")
        T.equal(hordeCalls, 1, "horde episode emitted once")

        local second = Observation.ObserveRecord(record, now + 100)
        T.equal(second, first, "cache returns same runtime observation")
        T.equal(countCalls, 2, "cache avoids new perception counts")
        T.equal(hordeCalls, 1, "cache avoids repeated horde event")

        now = 2000
        local third = Observation.ObserveRecord(record, now)
        T.truthy(third ~= first, "expired observation refreshed")
        T.equal(countCalls, 4, "refresh performs bounded counts only")
        T.equal(hordeCalls, 2, "new ambient observation may re-enter hook")
    end)
end)

return T.finish("semantics_convo_engine.semantics_convo_engine_kilo")
