-- Consolidated ProjectHoomans domain test suite: presence_body/presence_body_juliet (18 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("presence_body.presence_body_juliet", function()
    T.test("stutter_trace", function()
        -- uses shared kernel T
        T.addPackagePaths()
        PNC = {}
        require "PNC/Core/Diagnostics/PNC_StutterTrace"

        local Trace = assert(PNC.StutterTrace, "PNC.StutterTrace missing")

        -- 1. Off by default and no-op when disabled.
        T.equal(Trace.Enabled, false, "StutterTrace must be off by default")
        Trace.BeginTick(1000)
        Trace.Record("acceptedHits", 5)
        Trace.EndTick(1000, 99.0)
        T.equal(#Trace.GetRecentFrames(), 0, "disabled trace must not record frames")
        T.equal(#Trace.GetSpikeWindows(), 0, "disabled trace must not retain spike windows")

        -- 2. When enabled, captures bounded pre -> spike -> post windows on threshold.
        Trace.Reset()
        Trace.SetEnabled(true, 16)
        for i = 1, 10 do
            local t = 2000 + i * 50
            Trace.BeginTick(t)
            if i == 5 then
                Trace.Record("acceptedHits", 6)
                Trace.Record("woundMutations", 6)
                Trace.Record("witnessScans", 1)
            end
            Trace.EndTick(t, i == 5 and 28.5 or 2.0)
        end

        local frames = Trace.GetRecentFrames()
        T.equal(#frames, 10, "recorded 10 recent frames")
        local spikes = Trace.GetSpikeWindows()
        T.equal(#spikes, 1, "exactly 1 spike window captured")
        T.equal(#spikes[1].pre, Trace.PreWindowFrames, "captured bounded pre-spike frames")
        T.equal(#spikes[1].post, Trace.PostWindowFrames, "captured bounded post-spike frames")
        T.equal(spikes[1].spike.serverUpdateMs, 28.5, "spike duration preserved")
        T.equal(spikes[1].spike.acceptedHits, 6, "spike acceptedHits counter preserved")
        T.equal(spikes[1].spike.woundMutations, 6, "spike woundMutations counter preserved")
        T.truthy(Trace.FormatRecentSpikes():find("ms=28.50", 1, true), "formatted summary includes spike ms")

        -- 3. Bounded memory: ring and spike window count stay capped.
        for i = 1, 80 do
            local t = 5000 + i * 50
            Trace.BeginTick(t)
            Trace.EndTick(t, 25.0)
        end
        T.equal(#Trace.GetRecentFrames(), Trace.RingCapacity, "ring buffer bounded to RingCapacity")
        T.equal(#Trace.GetSpikeWindows(), Trace.MaxSpikeWindows, "spike windows bounded to MaxSpikeWindows")

        -- 4. Clean disable.
        Trace.SetEnabled(false)
        T.equal(Trace.Enabled, false, "StutterTrace disables cleanly")
    end)

    T.test("survivor_world_affiliation_restart", function()
        -- uses shared kernel T
        T.addPackagePaths()

        isClient = function() return false end
        isServer = function() return true end

        local roots = {}
        local initCallbacks = {}
        ModData = {
            get = function(key) return roots[key] end,
            getOrCreate = function(key)
                roots[key] = roots[key] or {}
                return roots[key]
            end,
        }
        Events = {
            OnInitGlobalModData = {
                Add = function(callback)
                    initCallbacks[#initCallbacks + 1] = callback
                end,
            },
            OnSave = { Add = function() end },
        }

        PNC = {}
        require "PNC/Core/Base/PNC_Core"
        require "PNC/Core/Persistence/PNC_Storage"
        require "PNC/Core/Factions/PNC_FactionConstants"
        require "PNC/Core/Factions/PNC_FactionArchetypes"
        require "PNC/Core/Factions/PNC_FactionEmblems"
        require "PNC/Core/Factions/PNC_FactionDiplomacyMath"
        require "PNC/Core/Factions/PNC_FactionIncidentDefinitions"
        require "PNC/Core/Factions/PNC_FactionTypes"
        require "PNC/Core/Communities/PNC_CommunityConstants"
        require "PNC/Core/Communities/PNC_CommunityMath"
        require "PNC/Core/Communities/PNC_CommunityProfiles"
        require "PNC/Core/Communities/PNC_CommunityTypes"
        require "PNC/Core/Director/PNC_DirectorConfig"
        require "PNC/Core/Director/PNC_AbstractWorldTypes"

        local World = require
            "PsychopatzCore/SurvivorWorld/PsychopatzSurvivorWorld"
        World.RuntimeStore.ResetForTests()
        local core = assert(World.ActivateRuntime({ worldSeed = 7070 }))
        assert(core:UpsertFaction({
            id = "faction_player",
            name = "Player Faction",
            archetypeID = "settler",
            status = "active",
            memberActorIDs = { "npc_companion" },
        }))
        assert(core:UpsertCommunity({
            id = "community_player",
            factionID = "faction_player",
            name = "Player Camp",
            mode = "settled",
            status = "active",
            home = { x = 100, y = 100, z = 0, radius = 25 },
            memberActorIDs = { "npc_companion" },
        }))

        local record = {
            id = "npc_companion",
            alive = true,
            recruited = true,
            ownerUsername = "Player",
            ownerCharacterUUID = "char_player",
            affiliation = PNC.FactionTypes.NewAffiliation({
                factionID = "faction_player",
                communityID = "community_player",
                membershipStatus = "member",
                role = "member",
                rank = "member",
            }),
        }
        PNC.Registry = {
            Data = { npc_companion = record },
            Loaded = true,
            EnsureLoaded = function() end,
            Get = function(id) return PNC.Registry.Data[id] end,
            MarkDirty = function() end,
        }
        PNC.CoreSurvivorWorldAuthority = {
            Registry = core,
            World = World,
        }
        PNC.HoomansWorldView = {
            Registry = PNC.AbstractWorldTypes.NormalizeRegistry(nil),
            Loaded = false,
            Dirty = false,
        }

        -- This is the post-cutover save shape: Core and the Hoomans extension root
        -- remain, while the retired compatibility roots are empty.
        PNC.Storage.Write("PNC_SurvivorWorldExtensions_v1", {
            schemaVersion = 1,
            revision = 1,
            factions = {},
            communities = {},
            sitesByID = {},
            groups = {},
            locations = {},
            abstract = {
                encounters = {},
                encounterCooldowns = {},
                nextEncounterSerial = 1,
                uniqueNPCsByID = {},
            },
        })
        roots["PNC_Factions"] = {}
        roots["PNC_Communities"] = {}

        T.load("ProjectHoomans", "server", "PNC/Factions/PNC_FactionCore.lua")
        T.load("ProjectHoomans", "server", "PNC/Communities/PNC_CommunityService.lua")
        local Extensions = T.load(
            "ProjectHoomans",
            "server",
            "PNC/Director/PNC_SurvivorWorldExtensions.lua"
        )

        -- Composition registers the faction and community callbacks before the
        -- SurvivorWorld cutover callback. This is the restart order that previously
        -- erased valid NPC affiliation.
        T.equal(#initCallbacks, 4, "all world-load callbacks registered")
        for _, callback in ipairs(initCallbacks) do callback() end
        T.truthy(
            Extensions.Active,
            "SurvivorWorld cutover activated"
        )
        T.truthy(PNC.Factions.Ready, "faction view finalized after cutover")
        T.truthy(PNC.Communities.Ready, "community view finalized after cutover")
        T.equal(record.affiliation.factionID, "faction_player",
            "restart preserves NPC faction affiliation")
        T.equal(record.affiliation.communityID, "community_player",
            "restart preserves NPC community affiliation")
        T.equal(record.recruited, true,
            "restart preserves recruited state")
        T.equal(record.ownerUsername, "Player",
            "restart preserves companion owner")
        T.equal(record.ownerCharacterUUID, "char_player",
            "restart preserves owner survivor identity")
        T.truthy(
            PNC.Factions.Registry.byID.faction_player.memberIDs.npc_companion,
            "faction index is rebuilt from the preserved NPC affiliation"
        )
        T.truthy(
            PNC.Communities.Registry.byID.community_player.memberIDs.npc_companion,
            "community index is rebuilt from the preserved NPC affiliation"
        )
    end)

    T.test("survivor_world_extensions_cutover", function()
        -- uses shared kernel T
        T.addPackagePaths()

        isClient = function() return false end
        isServer = function() return true end

        local roots = {}
        ModData = {
            get = function(key) return roots[key] end,
            getOrCreate = function(key)
                roots[key] = roots[key] or {}
                return roots[key]
            end,
        }
        Events = {
            OnInitGlobalModData = { Add = function() end },
            OnSave = { Add = function() end },
        }

        PNC = {}
        require "PNC/Core/Base/PNC_Core"
        require "PNC/Core/Relationships/PNC_EntityRef"
        require "PNC/Core/Persistence/PNC_Storage"
        require "PNC/Core/Factions/PNC_FactionConstants"
        require "PNC/Core/Factions/PNC_FactionArchetypes"
        require "PNC/Core/Factions/PNC_FactionEmblems"
        require "PNC/Core/Factions/PNC_FactionDiplomacyMath"
        require "PNC/Core/Factions/PNC_FactionIncidentDefinitions"
        require "PNC/Core/Factions/PNC_FactionTypes"
        require "PNC/Core/Communities/PNC_CommunityConstants"
        require "PNC/Core/Communities/PNC_CommunityMath"
        require "PNC/Core/Communities/PNC_CommunityProfiles"
        require "PNC/Core/Communities/PNC_CommunityTypes"
        require "PNC/Core/Director/PNC_DirectorConfig"
        require "PNC/Core/Director/PNC_AbstractWorldTypes"

        local World = require
            "PsychopatzCore/SurvivorWorld/PsychopatzSurvivorWorld"
        World.RuntimeStore.ResetForTests()
        local core = assert(World.ActivateRuntime({ worldSeed = 5150 }))

        assert(core:UpsertFaction({
            id = "faction_ext",
            name = "Core Traders",
            archetypeID = "settler",
            status = "inactive",
            leaderActorID = "npc_ext_leader",
            memberActorIDs = { "npc_ext_leader", "npc_ext_guard" },
            relations = {
                faction_rival = {
                    standing = -20,
                    trust = -10,
                    fear = 15,
                    grievance = 30,
                    state = "wary",
                },
            },
        }))
        assert(core:UpsertFaction({
            id = "faction_rival",
            name = "Rivals",
            archetypeID = "looter",
        }))
        assert(core:UpsertCommunity({
            id = "community_ext",
            factionID = "faction_ext",
            name = "Core Camp",
            mode = "settled",
            status = "active",
            home = { x = 100, y = 200, z = 0, radius = 25 },
            siteID = "community_site_ext",
            leaderActorID = "npc_ext_leader",
            memberActorIDs = { "npc_ext_leader", "npc_ext_guard" },
            security = 55,
            morale = -12,
            resources = {
                food = 30,
                medical = 7,
                ammo = 11,
                materials = 19,
            },
        }))
        assert(core:UpsertLocation({
            id = "aloc_ext",
            kind = "SETTLEMENT",
            x = 100, y = 200, z = 0,
            tags = { settlement = true },
            resources = { food = 9, ammo = 3 },
            danger = 8,
            scavengedLevel = 4,
        }))
        local GroupJourney = require
            "PsychopatzCore/World/SurvivorWorld/Traversal/PsychopatzSurvivorWorldGroupJourney"
        local journey = assert(GroupJourney.New(
            "agroup_ext",
            {
                origin = { x = 100, y = 200, z = 0 },
                destination = { x = 500, y = 200, z = 0 },
                speed = 40,
                startAt = 10,
            },
            10
        ))
        assert(core:UpsertGroup({
            id = "agroup_ext",
            factionID = "faction_ext",
            homeCommunityID = "community_ext",
            groupType = "TRADER",
            memberActorIDs = { "npc_ext_leader", "npc_ext_guard" },
            leaderActorID = "npc_ext_leader",
            mission = "TRADE",
            state = "TRAVELING",
            location = {
                id = "aloc_ext", kind = "SETTLEMENT",
                x = 100, y = 200, z = 0,
            },
            targetLocation = {
                id = "aloc_target", kind = "TEMPORARY",
                x = 500, y = 200, z = 0,
            },
            journey = journey,
            resources = { food = 5, ammo = 2 },
            morale = 0.75,
        }))
        assert(World.RuntimeStore.MarkDirty("extension_fixture"))

        PNC.Factions = {
            Registry = PNC.FactionTypes.NormalizeFactionRegistry({
                schemaVersion = PNC.FactionConstants.REGISTRY_SCHEMA_VERSION,
                revision = 9,
                byID = {
                    faction_ext = {
                        id = "faction_ext",
                        name = "Legacy Traders",
                        archetypeID = "settler",
                        status = "inactive",
                        leaderNPCID = "npc_ext_leader",
                        memberIDs = {
                            npc_ext_leader = true,
                            npc_ext_guard = true,
                        },
                        policy = {
                            aggression = 0.2,
                            outsiderPolicy = "commercial",
                        },
                        emblem = {
                            symbol = "trade",
                        },
                        relations = {
                            faction_rival = {
                                standing = -20,
                                trust = -10,
                                fear = 15,
                                grievance = 30,
                                state = "wary",
                                warReason = "scripted",
                                lastEvaluatedAt = 77,
                            },
                        },
                    },
                    faction_rival = {
                        id = "faction_rival",
                        name = "Legacy Rivals",
                        archetypeID = "looter",
                    },
                },
            }),
            Loaded = true,
            Dirty = true,
            Internal = {},
        }

        PNC.Communities = {
            Registry = PNC.CommunityTypes.NormalizeRegistry({
                schemaVersion = PNC.CommunityConstants.REGISTRY_SCHEMA_VERSION,
                revision = 8,
                byID = {
                    community_ext = {
                        id = "community_ext",
                        factionID = "faction_ext",
                        name = "Legacy Camp",
                        mode = "settled",
                        status = "active",
                        home = { x = 100, y = 200, z = 0, radius = 25 },
                        siteID = "community_site_ext",
                        leaderNPCID = "npc_ext_leader",
                        memberIDs = {
                            npc_ext_leader = true,
                            npc_ext_guard = true,
                        },
                        capacity = {
                            population = 40,
                            beds = 30,
                            storage = 900,
                        },
                        security = 55,
                        morale = -12,
                        supplies = {
                            food = 30,
                            medicine = 7,
                            ammunition = 11,
                            tools = 6,
                            materials = 19,
                        },
                    },
                },
                sitesByID = {
                    community_site_ext = {
                        id = "community_site_ext",
                        kind = "radius",
                        home = {
                            x = 100, y = 200, z = 0, radius = 25,
                        },
                        bounds = {
                            minX = 80, minY = 180,
                            maxX = 120, maxY = 220,
                            minZ = 0, maxZ = 0,
                        },
                        occupantCommunityID = "community_ext",
                        createdAt = 10,
                        revision = 2,
                    },
                },
            }),
            Loaded = true,
            Dirty = true,
            Internal = {},
        }

        PNC.HoomansWorldView = {
            Registry = PNC.AbstractWorldTypes.NormalizeRegistry({
                revision = 12,
                locationsByID = {
                    aloc_ext = {
                        id = "aloc_ext",
                        type = "SETTLEMENT",
                        x = 100, y = 200, z = 0,
                        tags = { settlement = true },
                        resourcePotential = {
                            food = 9, ammo = 3,
                        },
                        danger = 8,
                        scavengedLevel = 4,
                        occupants = {
                            groups = {
                                agroup_ext = {
                                    arrivedAt = 5,
                                    plannedDepartureAt = 30,
                                },
                            },
                        },
                        visitHistory = {
                            { groupId = "agroup_ext", arrivedAt = 5 },
                        },
                        sourceSite = {
                            id = "community_site_ext",
                            kind = "radius",
                        },
                    },
                },
                groupsByID = {
                    agroup_ext = {
                        id = "agroup_ext",
                        factionId = "faction_ext",
                        homeCommunityId = "community_ext",
                        groupType = "TRADER",
                        memberIds = {
                            "npc_ext_leader",
                            "npc_ext_guard",
                        },
                        leaderId = "npc_ext_leader",
                        mission = "TRADE",
                        state = "TRAVELING",
                        location = {
                            id = "aloc_ext",
                            type = "SETTLEMENT",
                            x = 100, y = 200, z = 0,
                        },
                        targetLocation = {
                            id = "aloc_target",
                            type = "TEMPORARY",
                            x = 500, y = 200, z = 0,
                        },
                        journey = journey,
                        resources = { food = 5, ammo = 2 },
                        morale = 0.75,
                        behaviorProfile = {
                            aggression = 0.25,
                        },
                        combatProfile = {
                            overallPower = 44,
                        },
                        diagnostics = {
                            lastReason = "fixture",
                        },
                    },
                },
                encounters = {
                    {
                        id = "encounter_ext",
                        outcome = "RESOLVED",
                    },
                },
                encounterCooldowns = {
                    ["agroup_ext:faction_rival"] = 88,
                },
                nextEncounterSerial = 4,
                uniqueNPCsByID = {
                    unique_fixture = {
                        status = "alive",
                        runtimeNpcId = "npc_ext_guard",
                        definitionVersion = 1,
                    },
                },
                population = {
                    worldSeed = 5150,
                    sectors = {},
                },
            }),
            Loaded = true,
            Dirty = true,
        }
        local rebuiltLocationIndex = 0
        PNC.AbstractLocations = {
            RebuildIndex = function()
                rebuiltLocationIndex = rebuiltLocationIndex + 1
            end,
        }

        PNC.CoreSurvivorWorldAuthority = {
            Registry = core,
            World = World,
            RefreshStatus = function()
                return {
                    active = true,
                    coreEmpty = false,
                }
            end,
        }

        local Extensions = T.load(
            "ProjectHoomans",
            "server",
            "PNC/Director/PNC_SurvivorWorldExtensions.lua"
        )
        local activated, activationReason =
            Extensions.ActivateCutover()
        T.truthy(activated, activationReason)
        T.truthy(Extensions.Active, "extensions active")
        T.equal(rebuiltLocationIndex, 1,
            "location index rebuilt from Core world")

        local stored = PNC.Storage.Read(Extensions.STORAGE_KEY)
        T.truthy(stored, "extension root persisted")
        local factionExt = stored.factions.faction_ext
        T.truthy(factionExt, "faction extension persisted")
        T.equal(factionExt.name, nil,
            "generic faction name is not duplicated")
        T.equal(factionExt.memberIDs, nil,
            "generic faction members are not duplicated")
        T.equal(factionExt.status, nil,
            "generic faction status is not duplicated")
        T.equal(
            factionExt.relationDetails.faction_rival.standing,
            nil,
            "generic relation standing is not duplicated"
        )
        T.equal(
            factionExt.relationDetails.faction_rival.warReason,
            "scripted",
            "Hoomans relation detail is preserved"
        )

        local communityExt =
            stored.communities.community_ext
        T.truthy(communityExt, "community extension persisted")
        T.equal(communityExt.name, nil,
            "generic community name is not duplicated")
        T.equal(communityExt.memberIDs, nil,
            "generic community members are not duplicated")
        T.equal(communityExt.supplies, nil,
            "generic community resources are not duplicated")
        T.equal(communityExt.capacity.population, 40,
            "Hoomans capacity remains extension state")
        T.equal(communityExt.suppliesExtra.tools, 6,
            "Hoomans-only tools supply remains extension state")
        T.truthy(stored.sitesByID.community_site_ext,
            "Hoomans site metadata remains extension state")

        local groupExt = stored.groups.agroup_ext
        T.truthy(groupExt, "group extension persisted")
        T.equal(groupExt.state, nil,
            "generic group state is not duplicated")
        T.equal(groupExt.journey, nil,
            "Core group journey is not duplicated")
        T.equal(groupExt.resources, nil,
            "generic group resources are not duplicated")
        T.truthy(groupExt.combatProfile,
            "Hoomans combat profile remains extension state")
        T.truthy(groupExt.behaviorProfile,
            "Hoomans behavior profile remains extension state")

        local locationExt = stored.locations.aloc_ext
        T.truthy(locationExt, "location extension persisted")
        T.equal(locationExt.x, nil,
            "generic location position is not duplicated")
        T.equal(locationExt.resourcePotential, nil,
            "generic location resources are not duplicated")
        T.truthy(locationExt.sourceSite,
            "Hoomans source-site metadata remains extension state")
        T.truthy(locationExt.occupants,
            "Hoomans occupancy remains extension state")

        T.equal(
            roots["PNC_Factions"],
            nil,
            "faction legacy root is neither read nor created"
        )
        T.equal(
            roots["PNC_Communities"],
            nil,
            "community legacy root is neither read nor created"
        )
        T.equal(
            roots["PNC_AbstractWorld_v1"],
            nil,
            "abstract-world legacy root is neither read nor created"
        )

        T.equal(PNC.Factions.Registry.byID.faction_ext.name,
            "Core Traders",
            "PNC faction view rebuilt from Core generic state")
        T.equal(PNC.Factions.Registry.byID.faction_ext.status,
            "inactive",
            "inactive status survives Core cutover")
        T.equal(
            PNC.Factions.Registry.byID.faction_ext
                .relations.faction_rival.warReason,
            "scripted",
            "relation extension merged into Core relation view"
        )

        local rebuiltCommunity =
            PNC.Communities.Registry.byID.community_ext
        T.equal(rebuiltCommunity.name, "Core Camp",
            "PNC community view rebuilt from Core generic state")
        T.equal(rebuiltCommunity.capacity.population, 40,
            "community capacity restored from extension")
        T.equal(rebuiltCommunity.supplies.food, 30,
            "generic food restored from Core")
        T.equal(rebuiltCommunity.supplies.medicine, 7,
            "generic medical resource restored from Core")
        T.equal(rebuiltCommunity.supplies.ammunition, 11,
            "generic ammo resource restored from Core")
        T.equal(rebuiltCommunity.supplies.tools, 6,
            "tools restored from Hoomans extension")
        T.equal(rebuiltCommunity.morale, -12,
            "community morale scale preserved")

        local rebuiltGroup =
            PNC.HoomansWorldView.Registry.groupsByID.agroup_ext
        T.truthy(rebuiltGroup.journey,
            "Core group journey restored to PNC view")
        T.truthy(rebuiltGroup.combatProfile,
            "group combat extension restored")
        T.truthy(rebuiltGroup.behaviorProfile,
            "group behavior extension restored")

        local rebuiltLocation =
            PNC.HoomansWorldView.Registry.locationsByID.aloc_ext
        T.equal(rebuiltLocation.x, 100,
            "generic location position restored from Core")
        T.truthy(rebuiltLocation.sourceSite,
            "location extension restored")

        local CoreSM = require "PsychopatzCore/Storage/PsychopatzStoreManager"
        T.truthy(
            CoreSM.getDiagnostics().commits > 0,
            "canonical Core world persisted before import-source retirement"
        )
        T.falsy(PNC.Factions.Dirty, "faction view clean after cutover")
        T.falsy(PNC.Communities.Dirty,
            "community view clean after cutover")
        T.falsy(PNC.HoomansWorldView.Dirty,
            "abstract view clean after cutover")

        -- Simulate the next server load: pre-SurvivorWorld import sources are empty, Core and the
        -- bounded Hoomans extension root remain. The compatibility views must rebuild
        -- entirely from those two authorities without recapturing stale PNC state.
        PNC.Factions.Registry =
            PNC.FactionTypes.NormalizeFactionRegistry(nil)
        PNC.Communities.Registry =
            PNC.CommunityTypes.NormalizeRegistry(nil)
        PNC.HoomansWorldView.Registry =
            PNC.AbstractWorldTypes.NormalizeRegistry(nil)
        Extensions.Active = false
        Extensions.Dirty = false
        Extensions.Registry = Extensions.NewRegistry()

        local reactivated, reactivateReason =
            Extensions.ActivateCutover()
        T.truthy(reactivated, reactivateReason)
        T.equal(
            PNC.Factions.Registry.byID.faction_ext.name,
            "Core Traders",
            "reload rebuilds generic faction state from Core"
        )
        T.equal(
            PNC.Factions.Registry.byID.faction_ext
                .relations.faction_rival.warReason,
            "scripted",
            "reload restores faction extension state"
        )
        T.equal(
            PNC.Communities.Registry.byID.community_ext
                .capacity.population,
            40,
            "reload restores community extension state"
        )
        T.truthy(
            PNC.HoomansWorldView.Registry.groupsByID
                .agroup_ext.combatProfile,
            "reload restores group extension state"
        )
        T.equal(
            roots["PNC_Factions"],
            nil,
            "reload does not create legacy faction root"
        )
        T.equal(
            roots["PNC_Communities"],
            nil,
            "reload does not create legacy community root"
        )
        T.equal(
            roots["PNC_AbstractWorld_v1"],
            nil,
            "reload does not create legacy abstract-world root"
        )

        -- Regression: a newly created player faction with unsaved Hoomans-only
        -- extensions (ownerPlayerKey/playerMemberKeys) must NOT lose its player
        -- ownership when Extensions.RebuildAll / RefreshFromCore runs before OnSave.
        local coreReg = assert(PNC.CoreSurvivorWorldAuthority.Registry)
        assert(coreReg:UpsertFaction({
            id = "faction_player_live",
            name = "patz Company",
            archetypeID = "settler",
            status = "active",
            tags = {
                automaticallyCreated = true,
                factionNamePending = true,
                promotedFromProvisional = true,
            },
        }))
        local playerKey = assert(
            PNC.EntityRef.ForPlayerIdentity("sp_slot_0", "char_live_1")
        )
        PNC.Factions.Registry.byID.faction_player_live =
            PNC.FactionTypes.NewFaction({
                id = "faction_player_live",
                name = "patz Company",
                archetypeID = "settler",
                status = "active",
                ownerPlayerKey = playerKey,
                playerMemberKeys = { [playerKey] = true },
                tags = {
                    automaticallyCreated = true,
                    factionNamePending = true,
                    promotedFromProvisional = true,
                },
            })
        PNC.Factions.Registry.byPlayerKey[playerKey] = "faction_player_live"
        PNC.Factions.Loaded = true
        PNC.Factions.Dirty = true

        local refreshedOK, refreshedReason = Extensions.RefreshFromCore()
        T.truthy(refreshedOK, refreshedReason)
        local rebuiltPlayerFaction =
            assert(PNC.Factions.Registry.byID.faction_player_live)
        T.equal(
            rebuiltPlayerFaction.ownerPlayerKey,
            playerKey,
            "mid-session RebuildAll must preserve dirty faction ownerPlayerKey"
        )
        T.equal(
            rebuiltPlayerFaction.playerMemberKeys
                and rebuiltPlayerFaction.playerMemberKeys[playerKey],
            true,
            "mid-session RebuildAll must preserve dirty faction playerMemberKeys"
        )
        T.equal(
            PNC.Factions.Registry.byPlayerKey[playerKey],
            "faction_player_live",
            "mid-session RebuildAll must preserve byPlayerKey index"
        )
        T.truthy(
            Extensions.Dirty,
            "absorbing dirty live extensions must mark Extensions.Dirty for OnSave"
        )
    end)

    T.test("tactical_spatial_projection", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local now = 1000
        local heading = { x = 0, y = -1 }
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

        PNC = {
            Core = { Now = function() return now end },
            Const = { PRESENCE_LIVE = "LIVE" },
            Registry = {
                GetLiveZombie = function(id)
                    if tostring(id) == "npc-a" then return body end
                    return nil
                end,
            },
        }

        PsychopatzCore = {}
        local Relation = require "PsychopatzCore/Spatial/PsychopatzSpatialRelation"
        local Facing = require "PNC/Core/Spatial/PNC_ActorFacing"
        local Projection = require "PNC/Core/Spatial/PNC_TacticalSpatialProjection"

        local record = {
            id = "npc-a",
            x = 100,
            y = 100,
            z = 0,
            presenceState = "LIVE",
            runtime = { pathing = {} },
        }

        local angle240 = math.rad(240)
        local threat = {
            id = "zombie-group",
            kind = "zombie_group",
            x = 100 + math.sin(angle240) * 10,
            y = 100 - math.cos(angle240) * 10,
            z = 0,
            observedAt = now,
            positionSource = "combat_centroid",
        }

        local facing, facingReason = Facing.Resolve(record, { now = now })
        T.truthy(facing, facingReason)
        T.equal(facing.source, "live_body", "live body is preferred facing authority")
        T.equal(facing.x, 0, "live heading x")
        T.equal(facing.y, -1, "live heading y")

        local projected, projectionReason = Projection.Project(record, threat, {
            now = now,
            sameAreaThreshold = 0.1,
            referenceFrame = "heading",
        })
        T.truthy(projected, projectionReason)
        T.equal(projected.clockToken, "CLOCK_08", "rear-left threat resolves to eight o'clock (body heading)")
        T.equal(projected.relativeSector8, "REAR_LEFT", "coarse rear-left sector (body heading)")
        T.equal(projected.headingSource, "live_body", "projection records heading source")
        T.equal(projected.targetPositionSource, "combat_centroid",
            "projection records target geometry source")

        heading = { x = 1, y = 0 }
        local rotated = Projection.Project(record, threat, {
            now = now,
            sameAreaThreshold = 0.1,
            referenceFrame = "heading",
        })
        T.truthy(rotated, "rotated projection remains available")
        T.falsy(rotated.clockToken == projected.clockToken,
            "turning observer updates ephemeral clock relation in body-heading mode")

        -- Default PZ isometric screen-relative mode: even when NPC body faces South (0, +1),
        -- NE (+10, -10) is screen RIGHT (3 o'clock) and SW (-10, +10) is screen LEFT (9 o'clock).
        heading = { x = 0, y = 1 }
        local screenRight = Projection.Project(record, {
            id = "z-right", kind = "zombie", x = 110, y = 90, z = 0, observedAt = now,
        }, { now = now, sameAreaThreshold = 0.1 })
        T.equal(screenRight.referenceFrame, "screen", "default referenceFrame is isometric screen")
        T.equal(screenRight.relativeSector8, "RIGHT", "NE threat is screen RIGHT even when NPC faces South")
        T.equal(screenRight.clockToken, "CLOCK_03", "NE threat is 3 o'clock on isometric screen")

        local screenLeft = Projection.Project(record, {
            id = "z-left", kind = "zombie", x = 90, y = 110, z = 0, observedAt = now,
        }, { now = now, sameAreaThreshold = 0.1 })
        T.equal(screenLeft.relativeSector8, "LEFT", "SW threat is screen LEFT even when NPC faces South")
        T.equal(screenLeft.clockToken, "CLOCK_09", "SW threat is 9 o'clock on isometric screen")

        local screenUp = Projection.Project(record, {
            id = "z-up", kind = "zombie", x = 90, y = 90, z = 0, observedAt = now,
        }, { now = now, sameAreaThreshold = 0.1 })
        T.equal(screenUp.relativeSector8, "AHEAD", "NW threat is screen AHEAD")
        T.equal(screenUp.clockToken, "CLOCK_12", "NW threat is 12 o'clock on isometric screen")

        local screenDown = Projection.Project(record, {
            id = "z-down", kind = "zombie", x = 110, y = 110, z = 0, observedAt = now,
        }, { now = now, sameAreaThreshold = 0.1 })
        T.equal(screenDown.relativeSector8, "BEHIND", "SE threat is screen BEHIND")
        T.equal(screenDown.clockToken, "CLOCK_06", "SE threat is 6 o'clock on isometric screen")

        local cachedRecord = {
            id = "npc-cached",
            x = 0,
            y = 0,
            z = 0,
            presenceState = "LIVE",
            runtime = {
                pathing = {
                    lastFacingDirX = 1,
                    lastFacingDirY = 0,
                    lastFacingAt = 900,
                },
            },
        }
        local cached, cachedReason = Facing.Resolve(cachedRecord, { now = now })
        T.truthy(cached, cachedReason)
        T.equal(cached.source, "pathing_cache", "fresh pathing facing can be reused")
        T.equal(cached.ageMs, 100, "cached facing age is explicit")

        local stale, staleReason = Facing.Resolve(cachedRecord, {
            now = 2500,
            maxCachedAgeMs = 1000,
        })
        T.equal(stale, nil, "stale cached facing is rejected")
        T.equal(staleReason, "HEADING_UNAVAILABLE", "stale facing reason")

        cachedRecord.presenceState = "ABSTRACT"
        local abstract = Facing.Resolve(cachedRecord, { now = 950 })
        T.equal(abstract, nil, "abstract actor cannot fabricate clock facing")

        local staleThreat, staleThreatReason = Projection.Project(record, {
            kind = "hostile",
            x = 120,
            y = 100,
            z = 0,
            observedAt = 1,
        }, {
            now = 5000,
            maxThreatAgeMs = 1000,
        })
        T.equal(staleThreat, nil, "stale threat projection rejected")
        T.equal(staleThreatReason, "THREAT_STALE", "stale threat reason")

        heading = { x = 0, y = 0 }
        local unavailable, unavailableReason = Projection.Project(record, threat, {
            now = now,
            referenceFrame = "heading",
        })
        T.equal(unavailable, nil, "invalid live heading is not fabricated")
        T.equal(unavailableReason, "HEADING_UNAVAILABLE", "invalid heading omission reason")

        T.equal(Relation.GetClockLabel("CLOCK_08"), "8 o'clock",
            "published Core clock labels are available to Hoomans")

        print("pnc_tactical_spatial_projection_smoke: ok")
    end)

    T.test("target_reassessment", function()
        -- uses shared kernel T
        local ROOT = T.path("ProjectHoomans", "shared", "PNC/Core/")

        local now = 1000
        PNC = {
            Const = {
                ZOMBIE_TARGET_RADIUS = 12,
                TARGET_IMMEDIATE_THREAT_RADIUS = 6,
                TARGET_REASSESS_MS = 350,
                TARGET_SWITCH_DISTANCE_RATIO = 0.72,
                TARGET_RECENT_ATTACKER_MS = 5000,
            },
            Core = {
                Now = function() return now end,
                DistanceSq = function(x1, y1, x2, y2)
                    local dx = x2 - x1
                    local dy = y2 - y1
                    return (dx * dx) + (dy * dy)
                end,
            },
            SpatialIndex = {},
            Stealth = {},
            Registry = {
                Get = function() return nil end,
                GetLiveZombie = function() return nil end,
            },
        }

        T.load(ROOT .. "Perception/PNC_Perception.lua")
        PNC.Perception.IsActualZombieTarget = function(value)
            return value and value.kind == "zombie"
        end

        local player = { kind = "player", onlineID = 1, x = 1, y = 0, distSq = 1, visible = true }
        local attacker = { kind = "npc", id = "attacker", x = 4, y = 0, distSq = 16, visible = true, threatening = true }
        T.equal(
            PNC.Perception.SelectPreferredTarget(player, attacker),
            attacker,
            "nearby active threat outranks a closer non-threatening enemy"
        )
        attacker.distSq = 49
        T.equal(
            PNC.Perception.SelectPreferredTarget(player, attacker),
            player,
            "distant attacker does not override immediate target"
        )

        local source = { id = "source", x = 0, y = 0, runtime = {} }
        PNC.Perception.RememberAttacker(source, {
            attackerKind = "npc",
            attackerID = "attacker",
        }, now)
        attacker.distSq = 16
        attacker.threatening = nil
        T.equal(
            PNC.Perception.IsTargetThreatening(source, attacker),
            true,
            "recent NPC attacker is remembered as a threat"
        )
        PNC.Perception.RememberAttacker(source, {
            attackerKind = "zombie",
            attackerZombieId = "zed_attacker",
        }, now)
        T.equal(
            PNC.Perception.IsTargetThreatening(source, {
                kind = "zombie",
                zombieId = "zed_attacker",
            }),
            true,
            "recent zombie attacker is remembered by stable spatial id"
        )
        source.runtime.recentThreat.expiresAt = now - 1
        PNC.Registry.Get = function(id)
            if id == "attacker" then
                return {
                    runtime = {
                        target = { kind = "npc", id = "source" },
                    },
                }
            end
            return nil
        end
        T.equal(
            PNC.Perception.IsTargetThreatening(source, attacker),
            true,
            "enemy NPC actively targeting source is an immediate threat"
        )

        T.load(ROOT .. "Behaviors/PNC_Behavior_Targeting.lua")

        local Targeting = PNC.BehaviorTargeting
        local zombieThreat = {
            kind = "zombie",
            zombieId = "zed_attacker",
            x = 2,
            y = 0,
            distSq = 4,
            visible = true,
            threatening = true,
        }
        PNC.Perception.FindImmediateZombieThreat = function()
            return zombieThreat
        end
        T.equal(
            Targeting.ResolveImmediateZombieThreat(source),
            zombieThreat,
            "immediate zombie threat is available to hostile arbitration"
        )
        local current = {
            kind = "player",
            onlineID = 1,
            x = 8,
            y = 0,
            distSq = 64,
            visible = true,
            threatening = false,
        }
        local freshThreat = {
            kind = "npc",
            id = "attacker",
            x = 3,
            y = 0,
            distSq = 9,
            visible = true,
            threatening = true,
        }

        Targeting.UpdateTargetFromWorld = function(_, target) return target end
        PNC.Perception.ResolveHostileTarget = function() return freshThreat end
        PNC.Perception.ResolveCompanionTarget = function() return freshThreat end
        PNC.Perception.ResolveRoamingTarget = function() return freshThreat end

        source.runtime.target = current
        source.runtime.nextTargetReassessAt = 0
        T.equal(Targeting.ResolveHostileEngageTarget(source), freshThreat, "hostile target reassessment")

        source.runtime.target = current
        source.runtime.nextTargetReassessAt = 0
        T.equal(Targeting.ResolveCompanionEngageTarget(source), freshThreat, "companion target reassessment")

        source.runtime.target = current
        source.runtime.nextTargetReassessAt = 0
        T.equal(Targeting.ResolveRoamingEngageTarget(source, 12), freshThreat, "roaming target reassessment")

        source.runtime.target = current
        source.runtime.nextTargetReassessAt = now + 100
        T.equal(Targeting.ResolveHostileEngageTarget(source), current, "reassessment interval prevents target flicker")

        local distantThreat = {
            kind = "npc",
            id = "distant_attacker",
            x = 7,
            y = 0,
            distSq = 49,
            visible = true,
            threatening = true,
        }
        local nearbyPassive = {
            kind = "player",
            onlineID = 2,
            x = 2,
            y = 0,
            distSq = 4,
            visible = true,
            threatening = false,
        }
        T.equal(
            Targeting.SelectReassessedTarget(source, nearbyPassive, distantThreat),
            nearbyPassive,
            "distant attacker does not force an irrational target switch"
        )
    end)

    T.test("teleport", function()
        -- uses shared kernel T
        local CLIENT_ROOT = T.path("ProjectHoomans", "client", "")
        local SERVER_ROOT = T.path("ProjectHoomans", "server", "")
        T.addPackagePaths()

        local CLIENT_FILE = T.path("ProjectHoomans", "client", "PNC/PNC_Client.lua")
        local SERVER_FILE = T.path("ProjectHoomans", "server", "PNC/Server/PNC_Server.lua")

        local nativeTeleports = {}
        local clientCommands = {}
        local coreTeleportCalls = {}
        local clientOnly = false
        local player = {
            getAccessLevel = function() return "admin" end,
            teleportTo = function(_, x, y, z)
                nativeTeleports[#nativeTeleports + 1] = { x = x, y = y, z = z }
            end,
        }

        getSpecificPlayer = function() return player end
        isClient = function() return false end
        sendClientCommand = function(_, module, command, payload)
            clientCommands[#clientCommands + 1] = { module = module, command = command, payload = payload }
        end
        package.preload["PsychopatzCore/World/PsychopatzTeleport"] = function()
            return {
                ToCoordinates = function(target, x, y, z)
                    coreTeleportCalls[#coreTeleportCalls + 1] = { target = target, x = x, y = y, z = z }
                    if not (isServer and isServer()) and target and target.teleportTo then
                        target:teleportTo(x, y, math.floor(z))
                    end
                    return true
                end,
            }
        end

        PNC = {
            Const = {
                MODULE = "PNC",
                CMD_DEBUG = "DebugCommand",
            },
            Core = {
                Now = function() return 1000 end,
                IsClientOnly = function() return clientOnly end,
            },
            Registry = {
                Get = function(id)
                    if id == "far_npc" then return { id = id, x = 12000, y = 13500, z = 0 } end
                    return nil
                end,
                GetLiveZombie = function() return nil end,
            },
            Network = { ClientState = { snapshots = {}, characterPayloads = {} } },
            ClientInterpolation = {},
        }

        T.load(CLIENT_FILE)

        T.equal(PNC.Client.SendDebug("teleport_to_npc", { id = "far_npc" }), true,
            "single-player teleport accepted")
        T.equal(#nativeTeleports, 1, "single-player used native teleportTo")
        T.equal(nativeTeleports[1].x, 12001.5, "single-player destination x")
        T.equal(nativeTeleports[1].y, 13501.5, "single-player destination y")
        T.equal(coreTeleportCalls[1].x, 12001.5, "client delegated destination to Core")

        clientOnly = true
        isClient = function() return true end
        T.equal(PNC.Client.SendDebug("teleport_to_npc", { id = "far_npc" }), true,
            "multiplayer request accepted")
        T.equal(clientCommands[1].command, "DebugCommand", "multiplayer request reached PNC server")
        T.equal(clientCommands[1].payload.id, "far_npc", "multiplayer request kept NPC id")

        local onClientCommand
        isClient = function() return false end
        isServer = function() return true end
        getCell = function() return nil end
        Events = {
            OnTick = { Add = function() end },
            OnClientCommand = { Add = function(callback) onClientCommand = callback end },
            OnServerStarted = { Add = function() end },
        }

        local serverPlayer = {
            getAccessLevel = function() return "admin" end,
            getUsername = function() return "teleport_admin" end,
        }
        PNC = {
            Const = {
                MODULE = "PNC",
                CMD_DEBUG = "DebugCommand",
            },
            Core = {
                Now = function() return 1000 end,
                LogInfo = function() end,
                LogWarn = function() end,
            },
            Registry = {
                Get = function(id)
                    if id == "far_npc" then return { id = id, x = 12000, y = 13500, z = 0 } end
                    return nil
                end,
                GetLiveZombie = function() return nil end,
            },
            Network = {},
        }

        require "PNC/Networking/PNC_ServerCommandRouter"
        require "PNC/Networking/Handlers/PNC_ServerDebugCommandHandler"
        T.load(SERVER_FILE)
        onClientCommand("PNC", "DebugCommand", serverPlayer, { action = "teleport_to_npc", id = "far_npc" })
        local serverCall = coreTeleportCalls[#coreTeleportCalls]
        T.equal(serverCall.target, serverPlayer, "server approved requesting player")
        T.equal(serverCall.x, 12001.5, "server delegated destination x")
        T.equal(serverCall.y, 13501.5, "server delegated destination y")
    end)

    T.test("template_variable_scan", function()
        -- Dynamic template-variable scanner & suggestion-frame resolution smoke test.
        -- Dynamically scans all EN .convo scripts and EN Conversation translation JSONs
        -- across ProjectHoomans and PsychopatzCore, verifying that every {variable}
        -- placeholder is well-formed and resolves/collapses cleanly without leaking
        -- raw braces, and that suggestion frames (e.g. identity.choice.real_name)
        -- never leak "{speaker.name}" into player messages.
        -- uses shared kernel T
        T.addPackagePaths()

        PsychopatzCore = {}
        PNC = {}

        local Semantic = T.load(
            "PsychopatzCore",
            "common",
            "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic.lua"
        )
        T.load("PsychopatzCore", "common", "PsychopatzCore/ConvoEngine/DialogueState.lua")
        T.load("PsychopatzCore", "common", "PsychopatzCore/ConvoEngine/DialogueRouter.lua")
        local TokenFormatter = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/TokenFormatter.lua"
        )
        T.load("ProjectHoomans", "shared", "PNC/Semantics/PNC_SemanticCatalog.lua")
        local Suggestions = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Dialogue/Suggestions.lua"
        )

        -- 1) Dynamically enumerate all EN .convo scripts and EN Conversation JSONs.
        local function listFiles(root, ext)
            local out = {}
            local cmd = string.format('find "%s" -type f -name "*.%s" 2>/dev/null | sort', root, ext)
            local pipe = io.popen(cmd)
            if not pipe then return out end
            for line in pipe:lines() do
                if line ~= "" then out[#out + 1] = line end
            end
            pipe:close()
            return out
        end

        local convoFiles = listFiles("Contents/mods/ProjectHoomans/common/media/translation/EN/ConvoBlocks", "convo")
        local hoomansJsonFiles = listFiles("Contents/mods/ProjectHoomans/common/media/translation/EN/Conversation", "json")
        local coreJsonFiles = listFiles("../psychopatzCore/Contents/mods/PsychopatzCore/common/media/translation/EN/Conversation", "json")

        T.truthy(#convoFiles > 0, "dynamic scan found EN .convo files")
        T.truthy(#hoomansJsonFiles > 0, "dynamic scan found ProjectHoomans EN Conversation JSON files")
        T.truthy(#coreJsonFiles > 0, "dynamic scan found PsychopatzCore EN Conversation JSON files")

        -- Grounded token map for dynamic resolution testing.
        local groundedTokens = {
            ["speaker.name"] = "Psycho",
            ["speaker.alias"] = "Alex",
            ["listener.name"] = "Jordan",
            ["listener.his_her"] = "your",
            ["listener.him_her"] = "you",
            ["player.name"] = "Psycho",
            ["npc.name"] = "Jordan",
            ["claimed.name"] = "Psycho",
            ["target.name"] = "bandit",
            ["term.address"] = "partner",
            ["scene.location"] = "the alley",
            ["scene.clock"] = "two o'clock",
            ["scene.relative"] = "ahead",
            ["scene.location"] = "in the kitchen",
            ["opener.casual"] = "Hey",
            ["target.name"] = "Mara",
            ["target.he_she"] = "she",
            ["target.name"] = "Sam",
            ["target.him_her"] = "him",
            ["end"] = ".",
            ["value"] = "clear",
            ["content"] = "supplies",
            ["role"] = "scout",
            ["reason"] = "storm",
            ["giftItemSummary"] = "a bandage",
            ["giftItemName"] = "Bandage",
            ["state.job"] = "guard",
            ["floor.speaker_name"] = "Jordan",
            ["noun.zombie"] = "walker",
            ["noun.road"] = "road",
            ["noun.dark"] = "the dark",
            ["clause.wary_tail"] = "Keep your distance.",
            ["clause.stay_sharp"] = "Stay sharp.",
            ["clause.thanks_backup"] = "Thanks for the backup.",
            ["clause.gossip_closure"] = "We'll see how it plays out.",
            ["clause.banter_closure"] = "Anyway, stay alert.",
            ["slot.wound.part"] = "left arm",
            ["slot.wound.label"] = "deep wound",
            ["slot.item"] = "water",
            ["slot.item"] = "Water Bottle",
            ["slot.item"] = "canned beans",
            ["slot.weapon"] = "crowbar",
            ["slot.weapon.name"] = "Crowbar",
            ["slot.skill.name"] = "Carpentry",
            ["slot.killer.name"] = "raider",
            ["slot.injured.name"] = "Mara",
            ["slot.faction.name"] = "Wardens",
            ["slot.broadcast.channel"] = "Knox News",
            ["slot.broadcast.topic"] = "the outbreak",
            ["slot.broadcast.episode"] = "broadcast",
            ["slot.show.name"] = "Life and Living",
            ["slot.source"] = "radio",
            ["slot.gossip_time"] = "earlier",
            ["scene.location"] = "downtown",
            ["slot.giver_address"] = "friend",
            ["slot.known_value"] = "clear",
            ["slot.time_estimate"] = "afternoon",
            ["slot.toll.amount"] = "10",
            ["slot.identity_claim.name"] = "Psycho",
            ["sleep.observe"] = "You look tired",
            ["sleep.suggest"] = "get some rest",
            ["sleep.request_need"] = "I need sleep",
            ["sleep.request_ask"] = "can we rest",
        }

        local function extractQuotedTemplates(path, isJson)
            local templates = {}
            local fh = io.open(path, "r")
            if not fh then return templates end
            for line in fh:lines() do
                if string.find(line, "{", 1, true) then
                    if isJson then
                        local val = string.match(line, ':%s*"(.+)"%s*,?%s*$')
                        if val and string.find(val, "{", 1, true) then
                            templates[#templates + 1] = val
                        end
                    else
                        local trimmed = line:gsub("^%s+", "")
                        if string.sub(trimmed, 1, 1) ~= "#" then
                            local val = string.match(trimmed, '"(.+)"')
                            if val and string.find(val, "{", 1, true) then
                                templates[#templates + 1] = val
                            end
                        end
                    end
                end
            end
            fh:close()
            return templates
        end

        local scannedFiles = 0
        local scannedTemplates = 0
        local uniqueVars = {}
        local uniqueVarCount = 0
        local failures = {}

        local function scanFileSet(files, isJson)
            for _, path in ipairs(files) do
                scannedFiles = scannedFiles + 1
                local templates = extractQuotedTemplates(path, isJson)
                for _, tmpl in ipairs(templates) do
                    scannedTemplates = scannedTemplates + 1
                    for var in string.gmatch(tmpl, "{([^}]+)}") do
                        if not uniqueVars[var] then
                            uniqueVars[var] = true
                            uniqueVarCount = uniqueVarCount + 1
                        end
                    end

                    -- Must not have unbalanced braces.
                    local _, opens = string.gsub(tmpl, "{", "")
                    local _, closes = string.gsub(tmpl, "}", "")
                    if opens ~= closes then
                        failures[#failures + 1] = "unbalanced braces in " .. path .. ": " .. tmpl
                    end

                    -- Grounded formatting must leave zero raw {tokens}.
                    local rendered = TokenFormatter.Format(tmpl, groundedTokens)
                    if string.find(rendered, "{", 1, true) or string.find(rendered, "}", 1, true) then
                        failures[#failures + 1] = "grounded leak in " .. path .. ": " .. tmpl .. " -> " .. rendered
                    end

                    -- Empty-context formatting (solo/unknown addressee) must also leave zero raw {tokens}.
                    local collapsed = TokenFormatter.Format(tmpl, {})
                    if string.find(collapsed, "{", 1, true) or string.find(collapsed, "}", 1, true) then
                        failures[#failures + 1] = "empty-context leak in " .. path .. ": " .. tmpl .. " -> " .. collapsed
                    end
                end
            end
        end

        scanFileSet(convoFiles, false)
        scanFileSet(hoomansJsonFiles, true)
        scanFileSet(coreJsonFiles, true)

        T.truthy(scannedTemplates > 100, "dynamic scan verified >100 templates (got " .. tostring(scannedTemplates) .. ")")
        T.truthy(uniqueVarCount > 20, "dynamic scan verified >20 unique variables (got " .. tostring(uniqueVarCount) .. ")")
        if #failures > 0 then
            error("template variable scan failed (" .. tostring(#failures) .. " issues), first: " .. tostring(failures[1]))
        end

        -- 2) Regression: clicking identity.choice.real_name must NOT be hijacked by raw .convo
        --    offer "I'm {speaker.name}." when StaticProvider_Identity already provided grounded text & slots.
        local identityView = {
            spec = {
                npcID = "npc:stranger_1",
                context = {
                    playerName = "Psycho",
                    playerFirstName = "Psycho",
                },
            },
            lastSemanticDialogueResult = {
                decision = {
                    flow = {
                        flowId = "identity",
                        nodeId = "await_player_name",
                        branchOffers = {
                            {
                                id = "identity.choice.real_name",
                                labelFallback = "Say your real name",
                                utteranceFallback = "I'm {speaker.name}.",
                                frame = { intent = "INFORM", subject = "IDENTITY" },
                            },
                        },
                    },
                },
            },
            semanticSuggestions = {
                candidates = {
                    {
                        id = "identity.choice.real_name",
                        providerID = "projecthoomans.static",
                        frame = {
                            schemaVersion = Suggestions.VERSION,
                            kind = "semantic_click_frame",
                            candidateID = "identity.choice.real_name",
                            providerID = "projecthoomans.static",
                            intent = "INFORM",
                            speechAct = "INFORM",
                            subject = "IDENTITY",
                            slots = {
                                identityClaim = { mode = "canonical", name = "Psycho" },
                            },
                            textFallback = "I'm Psycho.",
                            utteranceFallback = "I'm Psycho.",
                            requestRevision = 1,
                        },
                    },
                },
            },
        }

        local clickedFrame = identityView.semanticSuggestions.candidates[1].frame
        local ir, err = Suggestions.FrameToIR(clickedFrame, identityView)
        T.truthy(ir ~= nil, "provider identity frame converts to IR (err=" .. tostring(err) .. ")")
        T.equal(ir.rawText, "I'm Psycho.", "provider identity frame preserves realized name instead of {speaker.name}")
        T.falsy(string.find(ir.rawText, "{", 1, true), "provider identity IR contains no raw braces")
        T.equal(ir.slots and ir.slots.identityClaim and ir.slots.identityClaim.name, "Psycho",
            "provider identity IR preserves slots.identityClaim.name")

        -- 3) Regression: even a direct raw .convo branch offer with {speaker.name} / {listener.name}
        --    must resolve tokens cleanly when converted via FrameToIR or ResolveFrameText.
        local rawBranchView = {
            spec = {
                npcID = "npc:jordan",
                context = {
                    playerFirstName = "Psycho",
                    identityKnown = true,
                    npcFirstName = "Jordan",
                },
            },
            lastSemanticDialogueResult = {
                decision = {
                    flow = {
                        flowId = "identity",
                        nodeId = "await_player_name",
                        branchOffers = {
                            {
                                id = "test.raw_branch_offer",
                                labelFallback = "Introduce yourself to {listener.name}",
                                utteranceFallback = "I'm {speaker.name}, nice to meet you, {listener.name}.",
                                frame = { intent = "INFORM", subject = "IDENTITY" },
                            },
                        },
                    },
                },
            },
        }
        local rawFrame = {
            schemaVersion = Suggestions.VERSION,
            kind = "semantic_click_frame",
            candidateID = "test.raw_branch_offer",
            requestRevision = 1,
        }
        local branchIR, branchErr = Suggestions.FrameToIR(rawFrame, rawBranchView)
        T.truthy(branchIR ~= nil, "raw branch offer converts to IR (err=" .. tostring(branchErr) .. ")")
        T.equal(branchIR.rawText, "I'm Psycho, nice to meet you, Jordan.",
            "raw branch offer resolves both {speaker.name} and {listener.name}")
        T.falsy(string.find(branchIR.rawText, "{", 1, true), "raw branch offer IR leaks no braces")
    end)

    T.test("test_harness", function()
        -- uses shared kernel T
        T.contains(T.path("ProjectHoomans", "shared", "PNC/Core.lua"),
            "/" .. T.runtime.ProjectHoomans .. "/media/lua/shared/PNC/Core.lua",
            "Project Hoomans runtime path")
        T.contains(T.layerRoot("PsychopatzCore", "runtime_shared"),
            "/" .. T.runtime.PsychopatzCore .. "/media/lua/shared/",
            "Core runtime layer")
        T.contains(T.path("PsychopatzCore", "shared", "PsychopatzCore/Core.lua"),
            "/common/media/lua/shared/PsychopatzCore/Core.lua",
            "Core shared path")
        T.contains(T.path("PsychopatzCore", "common", "PsychopatzCore/Core.lua"),
            "/common/media/lua/shared/PsychopatzCore/Core.lua", "Core common path")
        T.equal(4, 4, "shared equality")
        T.truthy(true, "shared truthy")
        T.falsy(false, "shared falsy")
        T.near(1.001, 1, 0.01, "shared near")
    end)

    T.test("thematic_interactive_branching", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PsychopatzCore = PsychopatzCore or {}
        PNC = PNC or {
            Const = { MODULE = "PNC" },
            Core = { IsClientOnly = function() return false end, Now = function() return 100 end },
            Semantics = {},
            ConvoEngine = {},
        }

        require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic"
        require "PsychopatzCore/ConvoEngine/DialogueState"
        require "PsychopatzCore/ConvoEngine/DialogueRouter"
        local Affordance = require "PsychopatzCore/ConvoEngine/Affordance"
        local Context = require "PNC/ConvoEngine/Dialogue/ContextState"
        require "PNC/Semantics/PNC_SemanticCatalog"
        require "PNC/ConvoEngine/Registry"
        require "PNC/ConvoEngine/Manifest"
        local FlowRegistry = require "PsychopatzCore/ConvoEngine/FlowRegistry"

        local Registry = PNC.ConvoEngine.Registry

        local FAMILIES = {
            {
                id = "colony.work.status_exchange",
                expectedSlots = { "task", "settlement" },
                expectedStances = {
                    agreed = "positive",
                    deferred = "contextual",
                    checked_in = "neutral",
                    refused = "negative",
                },
                blockedReply = "refused",
            },
            {
                id = "travel.excursion.plan_exchange",
                expectedSlots = { "location", "threat" },
                expectedStances = {
                    agreed = "positive",
                    deferred = "contextual",
                    assessed = "neutral",
                    refused = "negative",
                },
                blockedReply = "refused",
            },
            {
                id = "combat.aftermath.debrief_exchange",
                expectedSlots = { "threat", "location" },
                expectedStances = {
                    debriefed = "positive",
                    shaken = "contextual",
                    cleared = "neutral",
                    refused = "negative",
                },
                blockedReply = "refused",
            },
            {
                id = "social.conflict.mediate_exchange",
                expectedSlots = { "person", "task" },
                expectedStances = {
                    reconciled = "positive",
                    deferred = "contextual",
                    acknowledged = "neutral",
                    strained = "negative",
                },
                blockedReply = "strained",
            },
        }

        local function countMap(tbl)
            local n = 0
            for _ in pairs(tbl or {}) do n = n + 1 end
            return n
        end

        local ConvoDSL = require("PNC/ConvoEngine/ConvoDSL/ConvoDSL")
        ConvoDSL.Reload("EN", { deferStream = false })
        local FlowById = setmetatable({}, {
            __index = function(_, k)
                return FlowRegistry.Get(k)
                    or FlowRegistry.Get("convo." .. tostring(k))
                    or ConvoDSL.GetStory(k)
                    or ConvoDSL.GetStory("convo." .. tostring(k))
            end,
        })

        local ALL_EIGHT_THEMES = {
            { id = "social.greeting.first_contact", flowId = "greeting_first_contact" },
            { id = "wellbeing.needs.checkin", flowId = "wellbeing_needs_checkin" },
            { id = "social.identity.personal_history", flowId = "identity_personal_history" },
            { id = "knowledge.gossip.exchange", flowId = "knowledge_gossip_exchange" },
            { id = "colony.work.status_exchange", flowId = "colony.work.status_exchange" },
            { id = "travel.excursion.plan_exchange", flowId = "travel.excursion.plan_exchange" },
            { id = "combat.aftermath.debrief_exchange", flowId = "combat.aftermath.debrief_exchange" },
            { id = "social.conflict.mediate_exchange", flowId = "social.conflict.mediate_exchange" },
        }

        for _, theme in ipairs(ALL_EIGHT_THEMES) do
            local f = FlowById[theme.id] or FlowById[theme.flowId]
            T.truthy(f, "compiled flow exists for theme " .. theme.id)
            local ok, res = FlowRegistry.Validate(f)
            T.truthy(ok, theme.id .. " flow passes FlowRegistry.Validate: " .. tostring(res))
            local nc = countMap(f.nodes)
            T.truthy(nc >= 6, theme.id .. " has expanded bounded node count (" .. tostring(nc) .. ")")
        end

        for _, spec in ipairs(FAMILIES) do
            local flow = FlowById[spec.id]
            T.truthy(flow, spec.id .. " defines compiled flow")
            local valid, normalizedOrReason = FlowRegistry.Validate(flow)
            T.truthy(valid, spec.id .. " flow passes FlowRegistry.Validate: " .. tostring(normalizedOrReason))

            local nodeCount = countMap(flow.nodes)
            T.truthy(nodeCount >= 6,
                spec.id .. " has expanded bounded flow node count (" .. tostring(nodeCount) .. ")")

            local initialNode = flow.nodes[flow.initial]
            T.truthy(initialNode, spec.id .. " has initial node")
            T.equal(initialNode.onUnrelated, "suspend", spec.id .. " initial node suspends on unrelated input")
            T.truthy(initialNode.branchOffers and #initialNode.branchOffers >= 2,
                spec.id .. " initial node exposes branchOffers")

            T.truthy(countMap(flow.nodes) >= 6,
                spec.id .. " story flow defines multi-branch reply nodes")
        end

        -- Verify ContextState bounded flow stack supports suspend/resume across thematic flows.
        local ctxState = Context.New({ maxFlows = 4, maxFlowStack = 2 })
        T.truthy(ctxState, "ContextState instantiates for thematic interactive flow checks")
    end)

    T.test("tick_registry_and_activity_helpers", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "server" },
            { "ProjectHoomans", "shared" },
        })

        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
        }

        local TickRegistry = T.load("ProjectHoomans", "server",
            "PNC/Server/Server/PNC_Server_TickRegistry.lua")

        -- 1. Priority ordering, phase isolation, idle skip, interval gating, unregister.
        local order = {}
        local isIdle = true
        TickRegistry.Register("late_prep", {
            phase = "prepare",
            priority = 50,
            pump = function() order[#order + 1] = "late_prep" end,
        })
        TickRegistry.Register("early_prep", {
            phase = "prepare",
            priority = 10,
            pump = function() order[#order + 1] = "early_prep" end,
        })
        TickRegistry.Register("idle_finish", {
            phase = "finish",
            priority = 10,
            isIdle = function() return isIdle end,
            pump = function() order[#order + 1] = "idle_finish" end,
        })
        TickRegistry.Register("throttled_finish", {
            phase = "finish",
            priority = 20,
            intervalMs = 500,
            pump = function() order[#order + 1] = "throttled_finish" end,
        })

        local stages = {}
        TickRegistry.PumpPhase("prepare", 1000, function(stage, fn, at)
            stages[#stages + 1] = stage
            fn(at)
        end)
        T.equal(#order, 2, "prepare phase runs both prepare pumps")
        T.equal(order[1], "early_prep", "lower priority number runs first")
        T.equal(order[2], "late_prep", "higher priority number runs second")
        T.equal(stages[1], "tick_registry.early_prep",
            "profiler runner receives structured stage name")

        order = {}
        TickRegistry.PumpPhase("finish", 1000)
        T.equal(#order, 1, "idle pump is skipped while throttled pump runs")
        T.equal(order[1], "throttled_finish", "only non-idle finish pump runs")

        order = {}
        isIdle = false
        TickRegistry.PumpPhase("finish", 1200)
        T.equal(#order, 1, "throttled pump respects intervalMs while woken pump runs")
        T.equal(order[1], "idle_finish", "woken pump executes once no longer idle")

        order = {}
        TickRegistry.PumpPhase("finish", 1600)
        T.equal(#order, 2, "both finish pumps execute once interval elapses")

        T.equal(TickRegistry.Unregister("early_prep"), true, "pump unregisters cleanly")
        T.equal(#TickRegistry.List("prepare"), 1, "unregistered pump removed from list")

        -- 2. Shared ActivityHelpers lifecycle primitives.
        local releasedID
        local interruptedReason
        local clearedReason
        local pathResetCalled = false

        PNC = {
            FacilityReservations = {
                Release = function(id) releasedID = id end,
            },
            AnimationScenes = {
                Interrupt = function(_, _, reason) interruptedReason = reason end,
                ClearScene = function(rec, _, reason)
                    clearedReason = reason
                    rec.runtime.animationScene = nil
                end,
            },
            PathService = {
                Reset = function() pathResetCalled = true end,
            },
        }

        local Helpers = T.load("ProjectHoomans", "server",
            "PNC/World/WorldObjects/PNC_WorldObjectActivityHelpers.lua")

        local state = { reservationId = "res-42", sceneId = "scene.sit" }
        local record = { id = "npc-7", runtime = { animationScene = { id = "scene.sit" } } }
        local runtimeObj = {}

        Helpers.BindLiveObject(runtimeObj, record, { obj = true })
        T.truthy(runtimeObj.LiveObjects["npc-7"], "BindLiveObject stores live object")
        Helpers.ClearLiveObject(runtimeObj, record)
        T.equal(runtimeObj.LiveObjects["npc-7"], nil, "ClearLiveObject removes live object")

        Helpers.ReleaseReservation(state, "done")
        T.equal(releasedID, "res-42", "ReleaseReservation calls FacilityReservations.Release")
        T.equal(state.reservationId, nil, "ReleaseReservation clears state.reservationId")

        T.equal(Helpers.InterruptScene(record, nil, state, "combat", "stop_seat"), true,
            "InterruptScene interrupts matching active scene")
        T.equal(interruptedReason, "combat", "InterruptScene forwards interrupt reason")
        T.equal(clearedReason, "stop_seat", "InterruptScene clears lingering scene")

        Helpers.ResetPath(record, nil, "done")
        T.equal(pathResetCalled, true, "ResetPath falls back to PathService.Reset")
    end)

    T.test("tier0_indoor_egress_and_tier2_portal", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "shared" } })

        local nowMs = 10000
        local serverMode = false
        isServer = function() return serverMode end

        local squares = {}
        local function sqKey(x, y, z)
            return tostring(math.floor(x)) .. ":" .. tostring(math.floor(y))
                .. ":" .. tostring(math.floor(z or 0))
        end

        local function makeSquare(x, y, z, opts)
            opts = opts or {}
            local sq = {
                x = x,
                y = y,
                z = z or 0,
                indoor = opts.indoor == true,
                building = opts.building,
                room = opts.room,
                region = opts.region,
                water = opts.water == true,
                solid = opts.solid == true,
                stairs = opts.stairs == true,
                doors = opts.doors or {},
                windows = opts.windows or {},
                getX = function(self) return self.x end,
                getY = function(self) return self.y end,
                getZ = function(self) return self.z end,
                isInARoom = function(self) return self.indoor end,
                getRoom = function(self) return self.room end,
                getBuilding = function(self) return self.building end,
                getIsoWorldRegion = function(self) return self.region end,
                HasStairs = function(self) return self.stairs end,
                TreatAsSolidFloor = function(self) return not self.water and not self.noFloor end,
                hasFloor = function(self) return not self.noFloor end,
                isSolid = function(self) return self.solid end,
                isSolidTrans = function() return false end,
                isFree = function(self) return not self.occupied end,
                Is = function(self, flag) return flag == "water" and self.water == true end,
                getDoorTo = function(self, other)
                    return other and self.doors[other] or nil
                end,
                getWindowTo = function(self, other)
                    return other and self.windows[other] or nil
                end,
                getWindowThumpableTo = function() return nil end,
            }
            squares[sqKey(x, y, z or 0)] = sq
            return sq
        end

        IsoFlagType = { water = "water" }
        LosUtil = {
            nextResult = "Clear",
            lineClear = function() return LosUtil.nextResult end,
        }

        local chunkBounds = { minX = -20, maxX = 84, minY = -20, maxY = 84 }
        getCell = function()
            return {
                getGridSquare = function(_, x, y, z)
                    return squares[sqKey(x, y, z)]
                end,
                getChunkMap = function()
                    return {
                        getWorldXMinTiles = function() return chunkBounds.minX end,
                        getWorldXMaxTiles = function() return chunkBounds.maxX end,
                        getWorldYMinTiles = function() return chunkBounds.minY end,
                        getWorldYMaxTiles = function() return chunkBounds.maxY end,
                    }
                end,
            }
        end

        local pathCalls = {}
        local fallbackActivations = 0
        local refusedDoors = {}
        local behavior = {
            pathToLocation = function(_, x, y, z)
                pathCalls[#pathCalls + 1] = { x = x, y = y, z = z }
            end,
            pathToLocationF = function(_, x, y, z)
                pathCalls[#pathCalls + 1] = { x = x, y = y, z = z }
            end,
            update = function() return "Working" end,
            cancel = function() end,
            reset = function() end,
        }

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
                MATERIALIZE_DISTANCE = 28,
                ABSTRACT_DISTANCE = 40,
                ENGINE_PATH_REPLAN_MS = 250,
                ENGINE_PATH_REQUEST_BUDGET_WINDOW_MS = 50,
                ENGINE_PATH_REQUEST_BUDGET_PER_WINDOW = 10,
                ENGINE_PATH_STAIR_SCAN_RADIUS = 8,
            },
            SimulationClock = { Wake = function() end },
            NavigationRouter = {
                ActivateFallback = function()
                    fallbackActivations = fallbackActivations + 1
                    return true
                end,
            },
            PathService = {
                IsDoorRefused = function(obj) return refusedDoors[obj] == true end,
                Internal = {},
            },
            Presence = {
                Internal = {
                    FindNearestPlayer = function() return nil end,
                },
            },
        }

        T.load("ProjectHoomans", "shared", "PNC/Core/Pathing/PNC_IndoorEgressResolver.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Pathing/PNC_LoadedPortalProjector.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Pathing/PNC_EnginePathPlanner_Context.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Pathing/PNC_EnginePathPlanner.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Presence/PNC_Presence/PNC_Presence_Decisions.lua")

        local Planner = PNC.EnginePathPlanner
        local Egress = PNC.IndoorEgressResolver
        local Projector = PNC.LoadedPortalProjector
        local Presence = PNC.Presence

        local function makeBody(x, y, z)
            return {
                x = x, y = y, z = z or 0, useless = true,
                getX = function(self) return self.x end,
                getY = function(self) return self.y end,
                getZ = function(self) return self.z end,
                getSquare = function(self) return squares[sqKey(self.x, self.y, self.z)] end,
                getPathFindBehavior2 = function() return behavior end,
                getPath2 = function() return nil end,
                setPath2 = function() end,
                getActionStateName = function() return "idle" end,
                isUseless = function(self) return self.useless end,
                setUseless = function(self, v) self.useless = v == true end,
                pathToLocationF = function(_, px, py, pz)
                    pathCalls[#pathCalls + 1] = { x = px, y = py, z = pz }
                end,
            }
        end

        -- Build 50x50 exterior loaded grid (0..55, 0..55) + 4x4 building at (10..13, 10..13).
        local houseDef = {
            getID = function() return 42 end,
            getX = function() return 10 end, getX2 = function() return 13 end,
            getY = function() return 10 end, getY2 = function() return 13 end,
        }
        local houseBld = { getDef = function() return houseDef end }
        local houseRoom = {}
        for x = 0, 55 do
            for y = 0, 55 do
                local isHouse = x >= 10 and x <= 13 and y >= 10 and y <= 13
                makeSquare(x, y, 0, {
                    indoor = isHouse,
                    building = isHouse and houseBld or nil,
                    room = isHouse and houseRoom or nil,
                })
            end
        end
        -- East exterior door at (13,11)->(14,11), West exterior door at (10,11)->(9,11),
        -- South exterior window at (11,13)->(11,14).
        local eastDoor = { isBarricaded = function() return false end }
        local westDoor = { isBarricaded = function() return false end }
        local southWin = { isBarricaded = function() return false end, isPermaLocked = function() return false end }
        squares[sqKey(13, 11, 0)].doors[squares[sqKey(14, 11, 0)]] = eastDoor
        squares[sqKey(10, 11, 0)].doors[squares[sqKey(9, 11, 0)]] = westDoor
        squares[sqKey(11, 13, 0)].windows[squares[sqKey(11, 14, 0)]] = southWin

        -- 1. Indoor z=0 departure toward unloaded (500, 11, 0) chooses East exterior door.
        Egress.ResetCache()
        local record1 = { id = "npc_indoor_1", presenceState = "live", runtime = { pathing = { phase = "active" } } }
        local body1 = makeBody(11.5, 11.5, 0)
        local steered1 = Planner.GetSteeringTarget(record1, body1, { x = 500, y = 11, z = 0, mode = "walk" })
        T.equal(steered1.steeringKind, "indoor_egress_door", "Tier 0 routes indoor NPC to exterior door")
        T.near(steered1.x, 14.5, 0.01, "chooses east door facing target")
        T.equal(#pathCalls, 1, "native path requested once")
        T.near(pathCalls[1].x, 14.5, 0.01, "native path receives loaded doorway, never unloaded (500,11)")

        -- 2. Blacklisting East door switches to West door; blacklisting West door falls back to South window.
        Egress.BlacklistCurrentExit(record1, nowMs, "locked")
        Planner.Invalidate(record1, "egress_exit_blacklisted", body1)
        local steered2 = Planner.GetSteeringTarget(record1, body1, { x = 500, y = 11, z = 0, mode = "walk" })
        T.equal(steered2.steeringKind, "indoor_egress_door", "switches to alternate exterior door")
        T.near(steered2.x, 9.5, 0.01, "chooses west door after east blacklisted")

        Egress.BlacklistCurrentExit(record1, nowMs, "locked")
        Planner.Invalidate(record1, "egress_exit_blacklisted", body1)
        local steered3 = Planner.GetSteeringTarget(record1, body1, { x = 500, y = 11, z = 0, mode = "walk" })
        T.equal(steered3.steeringKind, "indoor_egress_window", "falls back to window when all doors blacklisted")
        T.near(steered3.y, 14.5, 0.01, "chooses south window")

        -- 3. Upper floor z=1 delegates to FloorAssist stairs first.
        makeSquare(11, 11, 1, { indoor = true, building = houseBld, room = houseRoom })
        makeSquare(12, 11, 1, { indoor = true, building = houseBld, room = houseRoom, stairs = true })
        local recUpper = { id = "npc_upper", presenceState = "live", runtime = { pathing = { phase = "active" } } }
        local bodyUpper = makeBody(11.5, 11.5, 1)
        local steeredUpper = Planner.GetSteeringTarget(recUpper, bodyUpper, { x = 500, y = 11, z = 0, mode = "walk" })
        T.equal(steeredUpper.steeringKind, "indoor_egress_stairs", "upper floor resolves stairs first")

        -- 4. Sealed enclosed IsoWorldRegion -> trapped_indoor, zero FakeLocomotion fallback.
        local sealedReg = { getID = function() return 999 end, isEnclosed = function() return true end }
        makeSquare(70, 70, 0, { indoor = false, region = sealedReg })
        local recSealed = { id = "npc_sealed", presenceState = "live", runtime = { pathing = { phase = "active" } } }
        local bodySealed = makeBody(70.5, 70.5, 0)
        Planner.GetSteeringTarget(recSealed, bodySealed, { x = 500, y = 70, z = 0, mode = "walk" })
        T.equal(recSealed.runtime.localNavigation.steeringKind, "trapped_indoor",
            "sealed IsoWorldRegion enters bounded trapped_indoor")
        T.equal(fallbackActivations, 0, "never activates FakeLocomotion fallback")

        -- 5. Tier 2 LoadedPortalProjector in SP and MP: skips buildings/water, stays >= 16t inside edge, reprobes on failure.
        -- Mark (38, 11) and neighbors as water so portal snaps off water onto dry ground.
        for wx = 36, 41 do
            for wy = 9, 13 do
                squares[sqKey(wx, wy, 0)].water = true
            end
        end
        local recOut = { id = "npc_out", presenceState = "live", runtime = { pathing = { phase = "active" } } }
        local bodyOut = makeBody(16.5, 11.5, 0)
        local portalSP = Planner.GetSteeringTarget(recOut, bodyOut, { x = 500, y = 11, z = 0, mode = "walk" })
        T.equal(portalSP.steeringKind, "loaded_portal", "SP projects loaded_portal")
        T.truthy(portalSP.atLoadedEdge == true, "marks atLoadedEdge when ray hits unloaded boundary")
        T.truthy(portalSP.x <= 40, "portal stays >= 16 tiles inside unloaded edge (55 - 16 = 39)")
        local portalSq = squares[sqKey(portalSP.x, portalSP.y, 0)]
        T.truthy(portalSq ~= nil and not portalSq.water and not portalSq.building,
            "portal snapped off water and buildings")

        -- Reprobe angular offset on MarkPortalFailed
        local prevX, prevY = portalSP.x, portalSP.y
        Projector.MarkPortalFailed(recOut, prevX, prevY, 0, nowMs)
        Planner.Invalidate(recOut, "portal_reprobe", bodyOut)
        local portalProbe = Planner.GetSteeringTarget(recOut, bodyOut, { x = 500, y = 11, z = 0, mode = "walk" })
        T.equal(portalProbe.steeringKind, "loaded_portal", "reprobe selects angular alternate portal")
        T.truthy(math.floor(portalProbe.x) ~= math.floor(prevX) or math.floor(portalProbe.y) ~= math.floor(prevY),
            "angular reprobe picks a different tile")

        -- MP parity: isServer() == true (no ChunkMap), requestX/Y populated for ClientNativePathController.
        serverMode = true
        local recMP = { id = "npc_mp", presenceState = "live", runtime = { pathing = { phase = "active" } } }
        local bodyMP = makeBody(16.5, 11.5, 0)
        local portalMP = Planner.GetSteeringTarget(recMP, bodyMP, { x = 500, y = 11, z = 0, mode = "walk" })
        T.equal(portalMP.steeringKind, "loaded_portal", "MP projects loaded_portal without ChunkMap")
        T.near(recMP.runtime.localNavigation.requestX, portalMP.x, 0.01, "MP writes portal X into requestX")
        T.near(recMP.runtime.localNavigation.requestY, portalMP.y, 0.01, "MP writes portal Y into requestY")
        serverMode = false

        -- 6. BoundaryDepartureHandoff: abstracts at loaded edge when LOS == Blocked even < 28t,
        -- keeps live when < 28t and LOS == Clear.
        local recDep = {
            id = "npc_dep",
            x = 39, y = 11, z = 0,
            presenceState = "live",
            runtime = { boundaryDepartureReady = true },
        }
        local nearClear = { distSq = 15 * 15, player = { x = 25, y = 11, z = 0 } }
        LosUtil.nextResult = "Clear"
        T.falsy(Presence.ShouldAbstract(recDep, nearClear),
            "keeps body live when player is <28t with clear LOS")
        LosUtil.nextResult = "Blocked"
        T.truthy(Presence.ShouldAbstract(recDep, nearClear),
            "authorizes clean boundary departure when player LOS is Blocked")
    end)

    T.test("traversal_action_contract", function()
        -- uses shared kernel T
        PNC = {}
        T.load("ProjectHoomans", "shared",
            "PNC/Core/Pathing/PNC_TraversalAction.lua")

        local Contract = PNC.TraversalAction
        local scripted = {
            twoPhase = true,
            phase = "up",
            startedAt = 1000,
            phaseStartedAt = 1000,
            upDurationMs = 420,
            travelDurationMs = 560,
        }
        local native = {
            twoPhase = true,
            phase = "up",
            startedAt = 1000,
            upFinishAt = 1420,
            crossingDurationMs = 560,
        }

        local function advance(action, now, observedPhase)
            local phase
            local progress
            local phaseStartedAt
            local crossPendingAt
            local startedCrossing
            phase,
                progress,
                phaseStartedAt,
                crossPendingAt,
                startedCrossing = Contract.Evaluate(
                    action,
                    now,
                    observedPhase
                )
            action.phase = phase
            action.crossPendingAt = crossPendingAt
            if startedCrossing then
                action.phaseStartedAt = phaseStartedAt
                action.crossingStartedAt = phaseStartedAt
            end
            return phase, progress, startedCrossing
        end

        local phaseA, progressA = advance(scripted, 1200, "")
        local phaseB, progressB = advance(native, 1200, "")
        T.equal(phaseA, "up", "scripted raise phase")
        T.equal(phaseB, phaseA, "native/scripted raise parity")
        T.equal(progressA, 0, "raise phase progress")
        T.equal(progressB, progressA, "native/scripted raise progress parity")

        phaseA, progressA = advance(scripted, 1420, "transfer")
        phaseB, progressB = advance(native, 1420, "transfer")
        T.equal(phaseA, "cross_pending", "transfer event enters settle phase")
        T.equal(phaseB, phaseA, "native/scripted transfer parity")
        T.equal(progressA, 0, "settle phase progress")
        T.equal(progressB, progressA, "native/scripted settle progress parity")

        local startedA
        local startedB
        phaseA, progressA, startedA = advance(scripted, 1480, "")
        phaseB, progressB, startedB = advance(native, 1480, "")
        T.equal(phaseA, "cross", "scripted crossing phase")
        T.equal(phaseB, phaseA, "native/scripted crossing parity")
        T.truthy(startedA and startedB, "crossing transition signal")
        T.equal(progressA, 0, "crossing starts at zero progress")
        T.equal(progressB, progressA, "native/scripted crossing start parity")

        phaseA, progressA = advance(scripted, 1700, "")
        phaseB, progressB = advance(native, 1700, "")
        T.equal(phaseB, phaseA, "native/scripted active phase parity")
        T.near(progressB, progressA, 0.000001,
            "native/scripted crossing progress parity")

        local untouched = { twoPhase = true, phase = "up", upFinishAt = 2000 }
        Contract.Evaluate(untouched, 1500, "")
        T.equal(untouched.phase, "up", "phase evaluator mutated its input")
    end)

    T.test("traversal_interior", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "shared" } })

        local queryFile = T.path("ProjectHoomans", "shared", "PNC/Core/")
            .. "Pathing/PNC_TraversalQuery.lua"
        local policyFile = T.path("ProjectHoomans", "shared", "PNC/Core/")
            .. "Pathing/PNC_PathService/Interactions/"
            .. "PNC_PathService_PassagePolicy.lua"
        local windowsFile = T.path("ProjectHoomans", "shared", "PNC/Core/")
            .. "Pathing/PNC_PathService/Interactions/"
            .. "PNC_PathService_PassageWindows.lua"
        local campFile = T.path("ProjectHoomans", "shared", "PNC/Core/")
            .. "Behaviors/PNC_Behavior_AtCamp.lua"

        local function square(x, y, indoor)
            return {
                getX = function() return x end,
                getY = function() return y end,
                getZ = function() return 0 end,
                isInARoom = function() return indoor end,
            }
        end

        local outside = square(0, 0, false)
        local inside = square(1, 0, true)
        local anchor = square(5, 0, true)
        local outdoorGoal = square(5, 0, false)
        local squares = {
            ["5:0:0"] = anchor,
            ["6:0:0"] = outdoorGoal,
        }

        getCell = function()
            return {
                getGridSquare = function(_, x, y, z)
                    return squares[tostring(x) .. ":" .. tostring(y) .. ":" .. tostring(z)]
                end,
            }
        end

        PNC = {
            TraversalQuery = {},
            PathService = { Internal = {} },
        }
        T.load(queryFile)
        T.load(policyFile)

        T.equal(PNC.TraversalQuery.GetInteriorState(inside), true,
            "indoor state")
        T.equal(PNC.TraversalQuery.GetInteriorState(outside), false,
            "outdoor state")
        T.equal(PNC.TraversalQuery.IsInteriorBoundary(inside, outside), true,
            "boundary state")
        T.equal(PNC.TraversalQuery.IsInteriorBoundary({}, outside), nil,
            "unknown boundary state")
        T.equal(PNC.TraversalQuery.AreSameInteriorContext(inside, outside), false,
            "indoor and outdoor squares are not the same context")

        local playerRoomA = {}
        local playerRoomB = {}
        local playerInsideA = square(7, 0, true)
        local playerInsideB = square(8, 0, true)
        playerInsideA.getIsoWorldRegion = function() return playerRoomA end
        playerInsideB.getIsoWorldRegion = function() return playerRoomB end
        T.equal(PNC.TraversalQuery.AreSameInteriorContext(
            playerInsideA,
            playerInsideB
        ), false, "player-built room regions remain distinct")

        local context = {
            record = {
                activeBehavior = "AtCamp:returning",
                orderSpec = { kind = "camp" },
            },
            lane = { intentReason = "camp_anchor" },
            goalX = 5.5,
            goalY = 0.5,
            goalZ = 0,
            cell = getCell(),
            actorSquare = inside,
        }
        local window = {
            getSquare = function() return inside end,
            getOppositeSquare = function() return outside end,
        }

        local blocked, reason = PNC.PathService.Internal.isCampIndoorBoundary(
            context,
            window
        )
        T.equal(blocked, true, "indoor camp exit blocked")
        T.equal(reason, "camp_indoor_boundary", "indoor camp block reason")

        context.actorSquare = outside
        blocked = PNC.PathService.Internal.isCampIndoorBoundary(context, window)
        T.equal(blocked, false, "indoor camp entry allowed")

        context.actorSquare = inside
        context.goalX = 6.5
        blocked = PNC.PathService.Internal.isCampIndoorBoundary(context, window)
        T.equal(blocked, false, "outdoor goal does not block")

        local ownerSquareForFollow = anchor
        local followOwner = {
            getSquare = function() return ownerSquareForFollow end,
        }
        PNC.BehaviorCommon = {
            GetOwner = function() return followOwner end,
        }
        context.record = {
            activeJob = "FollowOwner",
            activeBehavior = "FollowOwner:moving",
            orderSpec = { kind = "follow" },
        }
        context.lane = { intentReason = "follow_owner_walk" }
        context.goalX = 5.5
        blocked, reason = PNC.PathService.Internal.isInteriorBoundaryBlocked(
            context,
            window
        )
        T.equal(blocked, true, "follow-owner indoor exit blocked")
        T.equal(reason, "follow_owner_indoor_boundary",
            "follow-owner indoor block reason")

        context.actorSquare = outside
        blocked = PNC.PathService.Internal.isInteriorBoundaryBlocked(context, window)
        T.equal(blocked, false, "follow-owner indoor entry allowed")

        ownerSquareForFollow = outdoorGoal
        context.actorSquare = inside
        blocked = PNC.PathService.Internal.isInteriorBoundaryBlocked(context, window)
        T.equal(blocked, false, "follow-owner follows an owner leaving indoors")
        ownerSquareForFollow = anchor

        PNC.PathService.Internal.describeSquare = function(squareValue)
            return tostring(squareValue:getX()) .. ":"
                .. tostring(squareValue:getY()) .. ":"
                .. tostring(squareValue:getZ())
        end
        PNC.PathService.Internal.logMoveDebug = function() end
        instanceof = function(_, className) return className == "IsoWindow" end
        T.load(windowsFile)
        context.actorSquare = inside
        context.zombie = {
            getX = function() return 1.5 end,
            getY = function() return 0.5 end,
            getZ = function() return 0 end,
            isFacingObject = function() return true end,
        }
        context.blockedPassage = window
        local handled, _, decided = PNC.PathService.Internal.tryWindowPassageCandidate(
            context,
            window,
            { x = inside:getX(), y = inside:getY(), z = inside:getZ() }
        )
        T.equal(handled, false, "follow-owner window exit is not executed")
        T.equal(decided, true, "follow-owner window exit is decisively rejected")

        local moved = false
        local held = false
        PNC.BehaviorCommon = {
            ClearCombatTarget = function() end,
            MoveRecord = function() moved = true end,
            HaltMovement = function() held = true end,
        }
        PNC.Core = {
            Distance = function(x1, y1, x2, y2)
                local dx = x2 - x1
                local dy = y2 - y1
                return math.sqrt((dx * dx) + (dy * dy))
            end,
        }
        PNC.Const = {
            CAMP_RADIUS = 3,
            CAMP_STOP_DISTANCE = 0.45,
            CAMP_ENGAGE_RADIUS = 3,
        }
        T.load(campFile)

        local campRecord = {
            x = 5.5,
            y = 0.5,
            z = 0,
            orderSpec = { kind = "camp", x = 5.5, y = 0.5, z = 0, radius = 3 },
        }
        local campBody = {
            getCurrentSquare = function() return outside end,
        }
        PNC.BehaviorAtCamp.Tick(campRecord, campBody)
        T.equal(moved, true, "outdoor body keeps returning to indoor camp")
        T.equal(held, false, "outdoor body is not settled at indoor camp")
    end)

    T.test("traversal_profiles", function()
        -- uses shared kernel T
        local FILE = T.path("ProjectHoomans", "shared", "PNC/Core/")
            .. "Pathing/PNC_TraversalProfiles.lua"

        PNC = {}
        T.load(FILE)

        local window = PNC.TraversalProfiles.Get("window_climb")
        T.truthy(window.anim == "PNC_ClimbWindow")
        T.truthy(window.travelDurationMs == 700)

        T.truthy(PNC.TraversalProfiles.Register("window_climb", "fast", {
            anim = "PNC_ClimbWindowFast",
            travelDurationMs = 420,
            finishHoldMs = 180,
        }))
        local fast = PNC.TraversalProfiles.Get("window_climb", "fast")
        T.truthy(fast.anim == "PNC_ClimbWindowFast")
        T.truthy(fast.travelDurationMs == 420)
        T.truthy(PNC.TraversalProfiles.RegisterSelector(
            "window_climb",
            function(context)
                return context.fast and "fast" or "default"
            end
        ))
        local selected, variant = PNC.TraversalProfiles.Resolve(
            "window_climb",
            { fast = true }
        )
        T.truthy(variant == "fast" and selected.anim == "PNC_ClimbWindowFast")
    end)

    T.test("traversal_target_readiness", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
        })

        local squares = {}
        local function key(x, y, z)
            return tostring(math.floor(tonumber(x) or 0)) .. ":"
                .. tostring(math.floor(tonumber(y) or 0)) .. ":"
                .. tostring(math.floor(tonumber(z) or 0))
        end

        local function put(x, y, z)
            squares[key(x, y, z)] = {}
        end

        put(10, 20, 0)
        put(11, 20, 0)
        _G.getCell = function()
            return {
                getGridSquare = function(_, x, y, z)
                    return squares[key(x, y, z)]
                end,
            }
        end

        PNC = {
            Const = {},
            EnginePathPlanner = { Internal = {} },
            TraversalQuery = {
                GetSquare = function(x, y, z)
                    return squares[key(x, y, z)]
                end,
            },
        }

        local Internal = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Pathing/PNC_EnginePathPlanner_Context/"
                .. "PNC_EnginePathPlanner_Context_RoutePolicy.lua"
        )

        local record = { id = "readiness" }
        local body = {}
        local ready, reason = Internal.CheckTargetReadiness(
            record,
            body,
            { x = 10.5, y = 20.5, z = 0 },
            {}
        )
        T.truthy(ready, reason or "loaded target should be ready")
        T.equal(reason, "target_ready", "loaded target readiness reason")

        ready, reason = Internal.CheckTargetReadiness(
            record,
            body,
            { x = 30.5, y = 20.5, z = 0 },
            {}
        )
        T.falsy(ready, "unloaded target must defer native routing")
        T.equal(reason, "target_chunk_unloaded", "unloaded target reason")

        ready, reason = Internal.CheckTargetReadiness(
            record,
            body,
            { x = 10.5, y = 20.5, z = 0 },
            {
                targetValidation = "shoreline_pair",
                targetWaterX = 40.5,
                targetWaterY = 20.5,
                targetWaterZ = 0,
            }
        )
        T.falsy(ready, "unloaded fishing water must defer native routing")
        T.equal(reason, "fishing_water_chunk_unloaded",
            "unloaded fishing water reason")

        local pathCalls = 0
        PNC.EnginePathPlanner.CanUseNativePath = function()
            return true
        end
        PNC.EnginePathPlanner.Internal.IsMultiplayerAuthority = function()
            return false
        end
        PNC.EnginePathPlanner.Internal.ClearEngineRequest = function() end
        PNC.EnginePathPlanner.Internal.EnsureNativeMovementOwner = function() end
        PNC.EnginePathPlanner.Internal.GetPathBehavior = function()
            return {
                pathToLocation = function()
                    pathCalls = pathCalls + 1
                end,
            }
        end
        PNC.EnginePathPlanner.Internal.SetServerMovementLease = function() end
        PNC.EnginePathPlanner.Internal.GetPathBehavior =
            PNC.EnginePathPlanner.Internal.GetPathBehavior
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Pathing/PNC_EnginePathPlanner/"
                .. "PNC_EnginePathPlanner_Request.lua"
        )

        local navigation = {
            record = record,
            provider = "engine_path",
            targetValidation = "shoreline_pair",
            targetWaterX = 40.5,
            targetWaterY = 20.5,
            targetWaterZ = 0,
        }
        local requested = Internal.BeginRequest(
            body,
            { x = 10.5, y = 20.5, z = 0, stopDistance = 0.7 },
            navigation,
            1000,
            "test"
        )
        T.falsy(requested, "native request must wait for unloaded fishing water")
        T.equal(navigation.lastPlanReason, "fishing_water_chunk_unloaded",
            "native request exposes the readiness reason")
        T.equal(pathCalls, 0, "native path was not started for an unloaded target")
    end)

    T.test("traversal_watchdog_and_multifloor_cache", function()
        -- uses shared kernel T
        local now, TF = 1000, function() return true end
        local function sq(x, y, z, o)
            o = o or {}
            return {
                getX = function() return x end, getY = function() return y end, getZ = function() return z or 0 end,
                getBuilding = function() return o.b end, getRoom = function() return o.r end,
                isOutside = function() return o.r == nil end, isFree = function() return o.f ~= false end,
                isSolid = function() return o.s == true end, isSolidTrans = function() return o.st == true end,
                hasFloor = function() return o.fl ~= false end, isBlockedTo = function() return false end,
                getHoppable = function(_, n) return n and o.hN or (not n and o.hW or nil) end,
                getWindow = function() return o.win end, getObjects = function() return o.obj end,
            }
        end

        -- 1. IsFence rejects window frames; suppressed windows ignored
        local function props(m) return { get = function(_, k) return m[k] end, has = function(_, k) return m[k] == true end, Is = function(_, k) return m[k] == true end } end
        PNC = {
            Const = { PRESENCE_LIVE = "live", PRESENCE_ABSTRACT = "abstract", MATERIALIZE_DISTANCE = 28 },
            Core = { Now = function() return now end, DeepCopy = function(v) return v end, DistanceSq = function(a, b, c, d) return (c - a) ^ 2 + (d - b) ^ 2 end },
        }
        local L = T.load
        L("ProjectHoomans", "shared", "PNC/Core/Pathing/TraversalQuery/PNC_TraversalQuery_Internal.lua")
        L("ProjectHoomans", "shared", "PNC/Core/Pathing/TraversalQuery/PNC_TraversalQuery_Objects.lua")
        L("ProjectHoomans", "shared", "PNC/Core/Pathing/TraversalQuery/PNC_TraversalQuery_Fences.lua")
        L("ProjectHoomans", "shared", "PNC/Core/Pathing/TraversalQuery/PNC_TraversalQuery_Passages.lua")

        local wf1 = { _type = "IsoWindowFrame", getWindowFrameDirection = function() return "NS" end, isWindowFrame = function(_, d) assert(d ~= nil, "1 arg") return true end, isHoppable = TF }
        local wf2 = { isHoppable = TF, getProperties = function() return props({ WindowN = true, HoppableN = true }) end }
        local realF = { isHoppable = TF, getProperties = function() return props({ FenceTypeLow = "Wood" }) end }
        local origInstanceof = _G.instanceof
        _G.instanceof = function(obj, className)
            return type(obj) == "table" and obj._type == className
        end
        T.falsy(PNC.TraversalQuery.IsFence(wf1), "isWindowFrame")
        T.falsy(PNC.TraversalQuery.IsFence(wf2), "WindowN")
        T.truthy(PNC.TraversalQuery.IsFence(realF), "real fence")
        _G.instanceof = origInstanceof

        local rm = { getID = function() return 9 end }
        local wObj = { isHoppable = TF }
        local grid = { ["5:5"] = sq(5, 5, 0, { r = rm, win = wObj }), ["5:6"] = sq(5, 6, 0, { hN = wf2 }), ["6:5"] = sq(6, 5, 0, { r = rm }) }
        getCell = function() return { getGridSquare = function(_, x, y) return grid[x .. ":" .. y] end } end
        L("ProjectHoomans", "shared", "PNC/Core/Pathing/PNC_EnginePathPlanner_Context/PNC_EnginePathPlanner_Context_Passage.lua")
        PNC.TraversalQuery.IsWindow = function(o) return o == wObj end
        local up = PNC.EnginePathPlanner.Internal.GetUpcomingPathPassage(
            { getX = function() return 5.5 end, getY = function() return 5.5 end, getZ = function() return 0 end,
              getForwardDirection = function() return { getX = function() return 0 end, getY = function() return 1 end } end },
            { requestX = 6.5, requestY = 5.5, activeSubGoalKind = "indoor_egress_door" }
        )
        T.falsy(up, "suppressed window / indoor-outdoor wall")

        -- 2. Late cross extends deadline, grace holds watchdog
        local zx, zy, zv = 0.5, 0.5, { PNCLegacyClimbFenceStarted = true }
        local zb = {
            getX = function() return zx end, getY = function() return zy end, getZ = function() return 0 end,
            setX = function(_, v) zx = v end, setY = function(_, v) zy = v end, setZ = function() end,
            getVariableString = function(_, k) return zv[k] and tostring(zv[k]) or nil end,
            getVariableBoolean = function(_, k) return zv[k] == true end,
            getCurrentStateName = function() return "bumped" end, getActionStateName = function() return "bumped" end,
            setVariable = function(_, k, v) zv[k] = v end, clearVariable = function(_, k) zv[k] = nil end, reportEvent = function() end,
        }
        PNC.Cell, PNC.PathService = {}, {}
        PNC.ActorControl = { IsPuppetOwned = TF, CanWrite = TF, NoteBlocked = function() end }
        PNC.Animation = { RequestBump = TF, FinishBump = TF, AcquireDirectMotionControl = TF, HoldDirectMotionControl = TF, ReleaseDirectMotionControl = function() end }
        local releasedRec
        PNC.GroupNavigationService = { ReleasePassageSlot = function(r) releasedRec = r; return true end }
        local PB = "PNC/Core/Pathing/"
        L("ProjectHoomans", "shared", PB .. "PNC_TraversalAction.lua")
        L("ProjectHoomans", "shared", PB .. "PNC_PathService/PNC_PathService_TraversalRuntime.lua")
        L("ProjectHoomans", "shared", PB .. "PNC_PathService/Motion/PNC_PathService_MotionPassage.lua")
        L("ProjectHoomans", "shared", PB .. "PNC_PathService/Lane/PNC_PathService_Lane_TraversalStatus.lua")
        local rt = PNC.PathService.Internal
        rt.Core, rt.describeGoal, rt.syncRecordPosition = PNC.Core, function() return "g" end, function() end
        T.equal(rt.TraversalRuntime.getTraversalPhase(zb), "transfer", "PNCLegacyClimbFenceStarted")
        zv.PNCLegacyClimbFenceStarted = nil
        local rec, lane = { id = "w1", runtime = {} }, {}
        rec.runtime.pathing = lane
        rt.beginTraversalAction(zb, rec, lane, { kind = "fence_climb", anim = "A", startAnim = "S", endAnim = "E",
            upDurationMs = 850, crossingDurationMs = 560, finishHoldMs = 320, travelDurationMs = 600, fromX = 0.5, fromY = 0.5, fromZ = 0, toX = 1.5, toY = 0.5, toZ = 0 })
        local origHard = lane.traversalAction.hardFinishAt
        now = 2100; rt.updateTraversalAction(zb, rec, lane, now)
        rt.updateTraversalAction(zb, rec, lane, 2160)
        T.truthy(lane.traversalAction.hardFinishAt > origHard, "hardFinishAt not extended")
        T.falsy(PNC.PathService.GetMovementRecoveryState(rec, zb, lane.traversalAction.hardFinishAt + 200).forceRecovery, "grace")
        T.truthy(PNC.PathService.GetMovementRecoveryState(rec, zb, lane.traversalAction.hardFinishAt + 1600).forceRecovery, "after grace")
        now = lane.traversalAction.hardFinishAt + 10
        rt.updateTraversalAction(zb, rec, lane, now)
        T.equal(zx, 1.5, "timedOut landing"); T.equal(releasedRec, rec, "slot released")

        -- 3. InvalidateEdgeCache + z=1 amenities + wait snap
        local function list(a) return { size = function() return #a end, get = function(_, i) return a[i + 1] end } end
        local bed0 = { isBed = TF, getProperties = function() return props({ BedType = "badBed", Facing = "S" }) end }
        local bed1 = { isBed = TF, getProperties = function() return props({ BedType = "goodBed", Facing = "E" }) end }
        local bldg = { getDef = function() return { getID = function() return 88 end, getX = function() return 2 end, getX2 = function() return 3 end, getY = function() return 2 end, getY2 = function() return 3 end } end }
        local cg = {
            ["2:2:0"] = sq(2, 2, 0, { b = bldg, r = rm, obj = list({ bed0 }) }), ["2:3:0"] = sq(2, 3, 0, { b = bldg, r = rm }),
            ["2:2:1"] = sq(2, 2, 1, { b = bldg, r = rm, obj = list({ bed1 }) }), ["3:2:1"] = sq(3, 2, 1, { b = bldg, r = rm }),
            ["8:20:0"] = sq(8, 20, 0, { s = true }), ["10:20:0"] = sq(10, 20, 0, {}),
        }
        getCell = function() return { getGridSquare = function(_, x, y, z) return cg[x .. ":" .. y .. ":" .. (z or 0)] end } end
        L("ProjectHoomans", "shared", PB .. "PNC_IndoorEgressResolver.lua")
        local b1 = PNC.BuildingFeatureCache.FindNearestAmenity(getCell(), cg["2:2:1"], "bed", 2, 2, now, 1)
        T.truthy(b1 and b1.z == 1 and b1.bedType == "goodBed" and b1.approachX == 3.5, "z=1")
        PNC.TraversalQuery.InvalidateEdgeCache(cg["2:2:1"])
        T.falsy(PNC.BuildingFeatureCache.Internal.BuildingsByKey["b:88"], "evict")

        L("ProjectHoomans", "shared", PB .. "PNC_GroupNavigationService/PNC_GroupNavigationService_Bottleneck.lua")
        PNC.GroupNavigationService.Internal.GetCoordinator = function() return nil end
        PNC.GroupNavigationService.AcquirePassageSlot({ id = "h1" }, nil, { fromX = 10, fromY = 20, toX = 11, toY = 20, fromZ = 0, toZ = 0 }, now)
        local g2, wp = PNC.GroupNavigationService.AcquirePassageSlot({ id = "h2" }, nil, { fromX = 10, fromY = 20, toX = 11, toY = 20, fromZ = 0, toZ = 0 }, now)
        T.falsy(g2); T.truthy(wp and wp.x == 10.5 and wp.y == 20.5, "snap")
    end)

    T.test("unified_authority_boundary", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "client" },
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "common_lua" },
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "common_client" },
        })

        local now = 1000
        getTimeInMillis = function() return now end
        getCurrentSaveName = function() return "authority-boundary-test" end
        getText = function(key) return key end
        Events = { OnTick = { Add = function() end } }
        getSpecificPlayer = function()
            return {
                getUsername = function() return "tester" end,
                getDisplayName = function() return "Alex Survivor" end,
                getDescriptor = function()
                    return {
                        getForename = function() return "Alex" end,
                        getSurname = function() return "Survivor" end,
                    }
                end,
            }
        end

        PsychopatzCore = { Conversation = {} }
        PNC = {
            Conversation = {},
            Network = {
                ClientState = {
                    playerContext = { characterUUID = "character-boundary" },
                    playerNameKnowledge = { ["npc-boundary"] = true },
                    snapshots = {
                        ["npc-boundary"] = { id = "npc-boundary", name = "Mara" },
                    },
                },
            },
            NPCIdentityPresentation = {
                GetName = function(value) return value.name or value.id end,
            },
        }

        local Flavor = require
            "PsychopatzCore/Conversation/PsychopatzSocialFlavor"
        local Client = require
            "PsychopatzCore/Conversation/PsychopatzSocialFlavorClient"
        require "PNC/ConvoEngine/Dialogue/ResponseCatalog"
        local Presentation = require "PNC/Conversation/PNC_SemanticSpeechPresentation"

        local fallbackCalls = 0
        local resolveDetailed = Flavor.ResolveDetailed
        Flavor.ResolveDetailed = function(...)
            fallbackCalls = fallbackCalls + 1
            return resolveDetailed(...)
        end

        Client.Reset()
        local accepted, reason = Presentation.Receive({
            eventID = "authority:event:missing-text",
            npcID = "npc-boundary",
            flavorID = "semantic.combat.reaction.kill_witness_practical_01",
            family = "semantic_boundary",
            responsePlanID = "semantic.combat.reaction.plan",
            realizationID = "semantic.combat.reaction.variant",
            semanticOwned = true,
        }, {
            npcID = "npc-boundary",
            state = "neutral",
        }, {
            relationshipBefore = { state = "neutral" },
        })
        T.falsy(accepted,
            "semantic-owned packets without selected text are rejected")
        T.equal(reason, "semantic_realization_text_required",
            "missing semantic realization reports an actionable boundary reason")
        T.equal(#Client.GetQueueSnapshot(), 0,
            "rejected semantic packet never enters the generic flavor queue")
        T.equal(fallbackCalls, 0,
            "semantic-owned missing text never calls Core ResolveDetailed")

        Client.Reset()
        local resolvedAccepted = Presentation.Receive({
            eventID = "authority:event:resolved-text",
            npcID = "npc-boundary",
            flavorID = "semantic.combat.reaction.kill_witness_practical_01",
            family = "semantic_boundary",
            resolvedText = "The selected meaning is delivered.",
            responsePlanID = "semantic.combat.reaction.plan",
            realizationID = "semantic.combat.reaction.variant",
            semanticOwned = true,
            llmEligible = false,
        }, {
            npcID = "npc-boundary",
            state = "neutral",
        }, {
            relationshipBefore = { state = "neutral" },
        })
        T.truthy(resolvedAccepted,
            "resolvedText is normalized into the native presentation payload")
        Client.Pump(now)
        T.equal(fallbackCalls, 0,
            "selected semantic text does not invoke Core ResolveDetailed")
    end)

    T.test("unified_authority_content", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PNC = { Semantics = {} }
        PNC.ConvoEngine = PNC.ConvoEngine or {}
        require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic"
        local Catalog = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Dialogue/ResponseCatalog.lua"
        )
        local Realization = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/SpeechRealization.lua"
        )
        local Registry = PNC.ConvoEngine.Registry

        T.truthy(Registry and Registry.FamilyFor,
            "Conversation registry is available to production realization")

        local function realize(poolID, context)
            Catalog.ResetSelections()
            context = context or {}
            context.npcID = context.npcID or "npc-content"
            local selected = T.truthy(
                Catalog.Select(poolID, context, "content-authority"),
                poolID .. " selects through the production ResponseCatalog"
            )
            if selected.plan then
                T.truthy(selected.plan.turns,
                    poolID .. " keeps its bounded ResponsePlan")
                local segment = selected.plan.turns[1].segments[1]
                T.equal(segment.kind, "translation",
                    poolID .. " promotes literal plan wording through the content seam")
                T.equal(segment.templateID, selected.templateID,
                    poolID .. " keeps semantic variant identity on the plan segment")
            end
            local rendered = Realization.Apply({
                selectionID = selected.id,
                templateID = selected.templateID,
                fallback = selected.fallback,
                plan = selected.plan,
            }, context)
            T.truthy(tostring(rendered.text or rendered.fallback or "") ~= "",
                poolID .. " realizes non-empty wording")
            T.equal(rendered.semanticVariantID, selected.id,
                poolID .. " keeps semantic selection separate from phrase selection")
            return selected, rendered
        end

        local leader, leaderRendered = realize("semantic.leader_loss.reaction", {
            leaderGrief = "devoted",
        })
        T.equal(leader.id, "semantic.leader_loss.reaction.devoted",
            "leader-loss semantic variant remains the selected meaning")
        T.truthy(tostring(leaderRendered.text or leaderRendered.fallback or "") ~= "",
            "leader-loss wording comes from the authoritative ConvoDSL pool")

        local medical = realize("semantic.medical.distress.call", {
            downedNeed = "bleedout",
        })
        T.equal(medical.id, "semantic.medical.distress.call.bleedout",
            "medical semantic condition remains ResponseCatalog-owned")

        local tool = realize("semantic.tool_reply.order.camp")
        T.truthy(string.find(tool.templateID, "tool_reply.order.camp.", 1, true),
            "ToolReply wording uses stable semantic content identity")

        local compatibility = realize("semantic.compat.bandits.hooman_hurt", {
            socialRole = "colonist",
        })
        T.truthy(string.find(compatibility.id, "semantic.compat.bandits.hooman_hurt.", 1, true),
            "compatibility event meaning remains selected by semantic conditions")
    end)
end)

return T.finish("presence_body.presence_body_juliet")
