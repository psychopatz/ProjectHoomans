-- Consolidated ProjectHoomans domain test suite: factions_communities/factions_communities_bravo (18 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("factions_communities.factions_communities_bravo", function()
    T.test("faction_banners", function()
        -- uses shared kernel T
        T.addPackagePaths({ "PsychopatzCore", "ProjectHoomans" })
        local ROOT =
            T.path("ProjectHoomans", "shared", "PNC/Core/")

        local function trueValue(value, label)
            T.equal(value == true, true, label)
        end

        local function deepEqual(left, right, seen)
            if type(left) ~= type(right) then return false end
            if type(left) ~= "table" then return left == right end
            seen = seen or {}
            if seen[left] == right then return true end
            seen[left] = right
            for key, value in pairs(left) do
                if not deepEqual(value, right[key], seen) then
                    return false
                end
            end
            for key, _ in pairs(right) do
                if left[key] == nil then return false end
            end
            return true
        end

        local function saveSafe(value, seen)
            local valueType = type(value)
            if valueType == "nil" or valueType == "boolean"
                or valueType == "number" or valueType == "string"
            then
                return true
            end
            if valueType ~= "table" or getmetatable(value) ~= nil then
                return false
            end
            seen = seen or {}
            if seen[value] then return false end
            seen[value] = true
            for key, item in pairs(value) do
                if type(key) ~= "number" and type(key) ~= "string" then
                    return false
                end
                if not saveSafe(item, seen) then return false end
            end
            seen[value] = nil
            return true
        end

        PNC = {}
        require "PsychopatzCore/Actors/PsychopatzFactionBanners"

        local Banners = require "PsychopatzCore/Actors/PsychopatzFactionBanners"
        local first = Banners.Generate("looter", "faction_alpha")
        local second = Banners.Generate("looter", "faction_alpha")
        trueValue(deepEqual(first, second), "generator deterministic")
        T.equal(first.schemaVersion, 1, "banner schema")
        trueValue(#first.layers >= 1 and #first.layers <= 3,
            "generated layer bounds")
        trueValue(saveSafe(first), "generated banner save safe")

        local normalized = Banners.Normalize({
            backgroundColorID = "invalid",
            layers = {
                {
                    symbolID = "Skull",
                    colorID = "red",
                    scale = 99,
                    offsetX = -99,
                    offsetY = 99,
                },
                { symbolID = "not_a_symbol" },
                { symbolID = "Star", colorID = "gold" },
                { symbolID = "Heart", colorID = "green" },
            },
            revision = -10,
        }, "looter", "faction_test")

        T.equal(normalized.backgroundColorID,
            Banners.Generate("looter", "faction_test").backgroundColorID,
            "invalid background repaired")
        T.equal(#normalized.layers, 2, "invalid and overflow layers removed")
        T.equal(normalized.layers[1].scale, 1, "scale clamped")
        T.equal(normalized.layers[1].offsetX, -0.35, "x clamped")
        T.equal(normalized.layers[1].offsetY, 0.35, "y clamped")
        T.equal(normalized.revision, 0, "revision clamped")
        trueValue(
            deepEqual(
                normalized,
                Banners.Normalize(
                    normalized,
                    "looter",
                    "faction_test"
                )
            ),
            "normalization idempotent"
        )

        local fallback = Banners.Normalize(
            { layers = { { symbolID = "invalid" } } },
            "trader",
            "faction_fallback"
        )
        trueValue(#fallback.layers > 0, "empty banner gets failsafe")
        trueValue(saveSafe(fallback), "normalized banner save safe")
    end)

    T.test("faction_member_ui", function()
        -- uses shared kernel T
        local CLIENT =
            T.path("ProjectHoomans", "client", "PNC/")

        local function derive(base)
            local child = {}
            child.__index = child
            setmetatable(child, { __index = base })
            return child
        end

        PsychopatzWindow = {
            derive = function(self)
                return derive(self)
            end,
            initialise = function() end,
            createChildren = function() end,
            prerender = function() end,
            render = function() end,
            new = function(self)
                return setmetatable({}, { __index = self })
            end,
        }

        local modalOptions
        PNC = {
            Network = {
                ClientState = {},
            },
            Core = {
                Now = function() return 100 end,
            },
            FactionMemberModal = {
                Open = function(options)
                    modalOptions = options
                    return options
                end,
            },
        }
        PsychopatzCore = {
            FactionBannerRenderer = {
                DrawBanner = function() return true end,
            },
            UI = {
                Theme = {
                    colors = {
                        text = { r = 1, g = 1, b = 1, a = 1 },
                        textMuted = {
                            r = 0.5, g = 0.5, b = 0.5, a = 1,
                        },
                    },
                },
                Layout = {
                    Pixels = function(value) return value end,
                    Ellipsize = function(value) return value end,
                },
            },
        }
        UIFont = {
            Small = "small",
            Medium = "medium",
        }
        getText = function(key) return key end

        package.preload["PsychopatzCore/UI/PsychopatzUI"] =
            function() return PsychopatzCore.UI end
        package.preload[
            "PsychopatzCore/UI/Components/PsychopatzFactionBannerRenderer"
        ] = function() return PsychopatzCore.FactionBannerRenderer end
        package.preload[
            "PNC/UI/Factions/PNC_FactionMemberModal"
        ] = function() return PNC.FactionMemberModal end

        T.load(T.path("ProjectHoomans", "client", "PNC/Knowledge/PNC_NPCIdentityPresentation.lua"))
        package.preload["PNC/Knowledge/PNC_NPCIdentityPresentation"] =
            function() return PNC.NPCIdentityPresentation end
        T.load(
            CLIENT
                .. "UI/Factions/PNC_FactionMemberWindow.lua"
        )

        local memberAction
        local companionCommand
        PNC.Client = {
            SendFactionMemberAction = function(action, playerKey)
                memberAction = {
                    action = action,
                    playerKey = playerKey,
                }
                return true
            end,
            SendCompanionCommand = function(command, npcID, scope)
                companionCommand = {
                    command = command,
                    npcID = npcID,
                    scope = scope,
                }
                return true
            end,
        }

        local available = {
            item = {
                id = "player:Alex:char_alex",
                key = "player:Alex:char_alex",
                label = "Alex",
            },
        }
        local npc = {
            item = {
                id = "npc_1",
                label = "Morgan",
            },
        }
        local window = {
            availablePlayers = {
                getItem = function() return available end,
            },
            playerMembers = {
                getItem = function() return nil end,
            },
            npcMembers = {
                getItem = function() return npc end,
            },
        }
        setmetatable(
            window,
            { __index = ISPNCFactionMemberWindow }
        )

        window:onAction({ internal = "add_player" })
        T.equal(modalOptions ~= nil, true, "add opens confirmation modal")
        T.equal(
            modalOptions.context.playerKey,
            "player:Alex:char_alex",
            "modal keeps stable player key"
        )
        modalOptions.onConfirm(modalOptions.context)
        T.equal(memberAction.action, "add_player",
            "confirmed add uses membership channel")
        T.equal(memberAction.playerKey,
            "player:Alex:char_alex",
            "confirmed add target")

        window:onAction({ internal = "follow" })
        T.equal(companionCommand.command, "follow",
            "selected NPC quick follow")
        T.equal(companionCommand.npcID, "npc_1",
            "selected NPC command target")

        window:onAction({ internal = "all_stay" })
        T.equal(companionCommand.command, "stay",
            "group quick stay")
        T.equal(companionCommand.npcID, nil,
            "group command has no single target")
        T.equal(companionCommand.scope, "group",
            "group command scope")
    end)

    T.test("faction_name_generator", function()
        -- uses shared kernel T
        local FILE =
            T.path("ProjectHoomans", "shared", "")
                .. "PNC/Core/Factions/PNC_FactionNameGenerator.lua"

        PNC = {}
        T.load(FILE)

        local Generator = PNC.FactionNameGenerator
        local settler = Generator.GenerateFactionName(
            "settler",
            "stable-seed"
        )
        T.equal(
            Generator.GenerateFactionName("settler", "stable-seed"),
            settler,
            "same seed is deterministic"
        )
        local looter = Generator.GenerateFactionName(
            "looter",
            "stable-seed"
        )
        T.truthy(settler ~= looter,
            "archetypes should have distinct naming styles")
        T.truthy(string.find(settler, "Debug", 1, true) == nil,
            "generated name is not a debug timestamp")
        T.truthy(string.find(looter, "The ", 1, true) == 1,
            "looter name uses gang-style article")

        local siteName = Generator.GenerateCommunityName(
            "trader",
            "Crossroads Exchange",
            "community-seed"
        )
        T.truthy(string.find(siteName, "Crossroads Exchange", 1, true),
            "community name retains faction identity")
    end)

    T.test("faction_retaliation_war_and_raider_hunt", function()
        -- uses shared kernel T
        local SHARED = T.path("ProjectHoomans", "shared", "PNC/Core/")
        local SERVER = T.path("ProjectHoomans", "server", "PNC/")

        local hour = 50
        local nowMs = 500000
        local globalData = {}

        function isClient() return false end
        function isServer() return true end
        function getTimeInMillis() return nowMs end
        local zrandSeq = 0
        function ZombRand(n)
            zrandSeq = zrandSeq + 1
            n = tonumber(n) or 1
            if n <= 1 then return 0 end
            return zrandSeq % n
        end
        function getGameTime()
            return {
                getWorldAgeHours = function() return hour end,
            }
        end

        Events = {
            OnInitGlobalModData = { Add = function() end },
            OnSave = { Add = function() end },
        }
        ModData = {
            getOrCreate = function(key)
                globalData[key] = globalData[key] or {}
                return globalData[key]
            end,
        }

        PNC = {}
        T.load(SHARED .. "Base/PNC_Core.lua")
        T.load(SHARED .. "Base/PNC_Constants.lua")
        PNC.BehaviorCommon = {
            SetCombatTarget = function(record, target)
                record.runtime = record.runtime or {}
                record.runtime.target = target
                return true
            end,
        }
        T.load(SHARED .. "Relationships/PNC_EntityRef.lua")
        T.load(SHARED .. "Factions/PNC_FactionConstants.lua")
        T.load(SHARED .. "Factions/PNC_FactionBalance.lua")
        T.load(SHARED .. "Factions/PNC_FactionArchetypes.lua")
        require "PsychopatzCore/Actors/PsychopatzFactionBanners"
        T.load(SHARED .. "Factions/PNC_FactionDiplomacyMath.lua")
        T.load(SHARED .. "Factions/PNC_FactionIncidentDefinitions.lua")
        T.load(SHARED .. "Factions/PNC_FactionIntent.lua")
        T.load(SHARED .. "Factions/PNC_FactionTypes.lua")

        PNC.Types = {
            NormalizeTacticalClass = function(value)
                value = tostring(value or "neutral")
                if value == "colonist" or value == "neutral" or value == "hostile" then
                    return value
                end
                return "neutral"
            end,
            DefaultHostility = function(value)
                if value == "hostile" then
                    return {
                        mode = "hostile",
                        attackPlayers = true,
                        attackNPCs = true,
                        attackZombies = true,
                    }
                end
                if value == "colonist" then
                    return {
                        mode = "defend_owner",
                        attackPlayers = false,
                        attackNPCs = true,
                        attackZombies = true,
                    }
                end
                return {
                    mode = "neutral",
                    attackPlayers = false,
                    attackNPCs = true,
                    attackZombies = false,
                }
            end,
        }
        PNC.Types.ResolveTacticalClass = function(value)
            if type(value) == "table" then
                value = value.tacticalClass or value.faction
            end
            return PNC.Types.NormalizeTacticalClass(value)
        end

        PNC.Registry = { Data = {} }
        function PNC.Registry.Get(id) return PNC.Registry.Data[id] end
        function PNC.Registry.EnsureLoaded() return true end
        function PNC.Registry.MarkDirty(record, _domain)
            record.recordRevision = (tonumber(record.recordRevision) or 0) + 1
            return true
        end
        PNC.OrderSystem = {
            SetOrder = function(record, order)
                record.orderSpec = PNC.Core.DeepCopy(order)
            end,
        }
        PNC.SimulationClock = { Wake = function() end }
        local broadcasts = {}
        PNC.Network = {
            BroadcastRecord = function(record, reason)
                broadcasts[#broadcasts + 1] = { id = record.id, tacticalClass = record.tacticalClass, reason = reason }
            end,
        }

        local playerKey = "player:Patrick:char_p1"
        local player = {
            uuid = "char_p1",
            getUsername = function() return "Patrick" end,
            getDisplayName = function() return "Patrick" end,
            getOnlineID = function() return 1 end,
            getX = function() return 1050 end,
            getY = function() return 2050 end,
            getZ = function() return 0 end,
            isDead = function() return false end,
        }
        PNC.PlayerCharacters = {
            Registry = {
                byUUID = {
                    char_p1 = {
                        uuid = "char_p1",
                        accountIdentity = "Patrick",
                        displayName = "Patrick",
                        status = "active",
                    },
                },
            },
            RuntimeByUUID = { char_p1 = player },
            EnsureLoaded = function() return true end,
            GetCharacterUUID = function(value)
                return value and value.uuid
            end,
            GetEntityKey = function(value)
                local uuid = value and value.uuid
                local account = value and value.getUsername and value:getUsername() or nil
                return uuid and PNC.EntityRef.ForPlayerIdentity(account, uuid) or playerKey, "resolved"
            end,
        }
        PNC.PlayerContext = {
            Resolve = function()
                return { characterUUID = "char_p1", accountIdentity = "Patrick" }
            end,
        }

        T.load(SHARED .. "Relationships/PNC_Relationships.lua")
        T.load(SERVER .. "Factions/PNC_FactionService.lua")
        T.load(SERVER .. "Factions/PNC_FactionBehavior.lua")
        T.load(SERVER .. "Factions/PNC_FactionIncidentService.lua")

        -- 1. Create a neutral settler faction with 2 members and a provisional player diplomacy faction
        local okF, _, settlerFaction = PNC.Factions.Create({
            name = "River Settlers",
            archetypeID = "settler",
            createdAt = hour,
        })
        T.truthy(okF, "created neutral settler faction")
        local okP, _, playerDipFaction = PNC.Factions.EnsurePlayerDiplomacyFaction(player, {
            worldAgeHours = hour,
        })
        T.truthy(okP, "created provisional player diplomacy faction")

        local memberA = {
            id = "npc_chloe",
            alive = true,
            tacticalClass = "neutral",
            hostility = PNC.Types.DefaultHostility("neutral"),
            x = 100, y = 100, z = 0,
            runtime = {},
        }
        local memberB = {
            id = "npc_ally",
            alive = true,
            tacticalClass = "neutral",
            hostility = PNC.Types.DefaultHostility("neutral"),
            x = 104, y = 100, z = 0,
            runtime = {},
        }
        PNC.Registry.Data[memberA.id] = memberA
        PNC.Registry.Data[memberB.id] = memberB
        T.truthy(PNC.Factions.AddNPC(settlerFaction.id, memberA.id, { rank = "member", worldAgeHours = hour }))
        T.truthy(PNC.Factions.AddNPC(settlerFaction.id, memberB.id, { rank = "member", worldAgeHours = hour }))

        -- Hit #1: Provoke memberA then record minor faction attack (triggers CommitDirectedRelation -> ApplyNPC!)
        local provoked = PNC.Relationships.ProvokeNeutralByPlayer(memberA)
        T.equal(provoked, true, "neutral NPC turns hostile on first player attack")
        T.equal(memberA.tacticalClass, "hostile", "memberA is hostile")
        T.equal(memberA.hostility.provokedByPlayer, true, "memberA records provokedByPlayer")
        T.truthy((memberA.runtime.factionSelfDefenseUntil or 0) > nowMs, "memberA arms self-defense window")

        PNC.Factions.OnPlayerAggression(player, memberA, hour, {
            damage = 12,
            severe = false,
            killed = false,
            callback = "player_weapon_hit",
        })
        -- Regression guard: ApplyNPC from pre-war incident reconciliation must NOT reset memberA back to neutral!
        T.equal(memberA.tacticalClass, "hostile", "memberA remains hostile after pre-war incident reconciliation")
        T.equal(memberA.hostility.attackPlayers, true, "memberA retains attackPlayers=true")
        T.equal(memberA.hostility.provokedByPlayer, true, "memberA retains provokedByPlayer=true")

        -- Sustained hits #2..#6 escalate past attack_aggregated into full faction war!
        for hit = 2, 6 do
            PNC.Factions.OnPlayerAggression(player, memberA, hour, {
                damage = 18,
                severe = false,
                killed = false,
                callback = "player_weapon_hit",
            })
        end
        T.equal(
            PNC.Factions.AreAtWar(playerDipFaction.id, settlerFaction.id),
            true,
            "sustained player assault escalates neutral faction to faction war"
        )
        T.equal(memberA.tacticalClass, "hostile", "memberA is hostile in faction war")
        T.equal(memberB.tacticalClass, "hostile", "uninjured factionmate memberB also turns hostile (red on map) in faction war")
        T.equal(memberB.hostility.mode, "faction_war", "memberB hostility mode is faction_war")
        T.equal(memberB.hostility.attackPlayers, true, "memberB attacks player in faction war")

        -- Explicit peace/pacification still cleanly restores neutral
        PNC.Factions.MakePeace(settlerFaction.id, playerDipFaction.id, { worldAgeHours = hour + 1 })
        T.equal(PNC.Factions.AreAtWar(playerDipFaction.id, settlerFaction.id), false, "peace ends faction war")
        T.equal(memberA.tacticalClass, "neutral", "explicit peace restores provoked memberA to neutral")
        T.equal(memberB.tacticalClass, "neutral", "explicit peace restores memberB to neutral")

        -- 2. Strategic Looter Raid finds player base even under provisional diplomacy faction,
        --    and falls back to live player position when no BaseZone exists.
        PNC.MobileGroupDirector = {}
        PNC.MobileGroupDirectorInternal = {
            Internal = {
                AmbientTargets = {
                    beginDiagnosticTiming = function() return nil, nil end,
                    endDiagnosticTiming = function() end,
                    finite = function(v, fb) return tonumber(v) or fb end,
                    shelterTargetIsLocal = function() return false end,
                },
                memberRecords = function() return {} end,
            },
            Copy = PNC.Core.DeepCopy,
        }
        T.load(SERVER .. "Director/MobileGroupDirector/PNC_MobileGroupDirector_Ambient_Objective.lua")
        T.load(SERVER .. "Director/MobileGroupDirector/PNC_MobileGroupDirector_Ambient_Runtime.lua")

        local H = PNC.MobileGroupDirectorInternal
        PNC.Core.ForEachPlayer = function(cb) cb(player) end
        PNC.BaseService = {
            GetForFaction = function(fid)
                if fid == playerDipFaction.id then
                    return { id = "base_provisional", factionId = fid, baseZoneId = "zone_prov" }
                end
                return nil
            end,
            BuildSnapshot = function(base)
                if base and base.id == "base_provisional" then
                    return { geometry = { bounds = { minX = 500, minY = 600, maxX = 520, maxY = 620, minZ = 0 } } }
                end
                return nil
            end,
        }

        local strategicLooters = {
            id = "faction_looter_raid",
            archetypeID = "looter",
            mobile = {
                controlMode = PNC.FactionConstants.MOBILE_CONTROL_STRATEGIC,
                pathMode = PNC.FactionConstants.MOBILE_PATH_PLAYER,
                site = { home = { x = 100, y = 100, z = 0, radius = 6 } },
            },
        }
        -- Verify GetPlayerFaction returns nil ("provisional_only"), yet FindPlayerBaseTarget succeeds!
        local formalFaction = PNC.Factions.GetPlayerFaction(player)
        T.equal(formalFaction, nil, "player has provisional diplomacy faction only")
        local baseTarget = H.FindPlayerBaseTarget(strategicLooters)
        T.truthy(baseTarget, "FindPlayerBaseTarget resolves base under provisional diplomacy faction")
        T.equal(baseTarget.kind, "player_base", "target kind is player_base")
        T.equal(baseTarget.baseID, "base_provisional", "target baseID matches provisional faction base")
        strategicLooters.mobile.strategicTarget = baseTarget
        local order = H.AmbientOrder(strategicLooters, strategicLooters.mobile, strategicLooters.mobile.site)
        T.equal(order.kind, PNC.Const.ORDER_HOSTILE_HUNT, "strategic looter raid receives ORDER_HOSTILE_HUNT")
        T.near(order.x, 510, 0.1, "hunt x targets player base center")
        T.near(order.y, 610, 0.1, "hunt y targets player base center")

        -- Fallback when player has NO base at all: hunt live player position!
        PNC.BaseService.GetForFaction = function() return nil end
        strategicLooters.mobile.strategicTarget = nil
        local playerFallbackTarget = H.FindPlayerBaseTarget(strategicLooters)
        T.truthy(playerFallbackTarget, "strategic looter raid falls back to live player position when no base exists")
        T.equal(playerFallbackTarget.kind, "player", "fallback target kind is player")
        T.equal(playerFallbackTarget.x, 1050, "fallback x targets player x")
        T.equal(playerFallbackTarget.y, 2050, "fallback y targets player y")
    end)

    T.test("faction_target_gate", function()
        -- uses shared kernel T
        local FILE =
            T.path("ProjectHoomans", "shared", "PNC/Core/")
            .. "Perception/PNC_Perception.lua"

        PNC = {
            Const = {
                TARGET_IMMEDIATE_THREAT_RADIUS = 6,
                ZOMBIE_TARGET_RADIUS = 12,
                ROAM_TARGET_RADIUS = 12,
            },
            Core = {},
            SpatialIndex = {},
            Registry = {},
            Relationships = {},
            Stealth = {},
            EntityRef = {
                IsPlayer = function(value)
                    return string.sub(tostring(value), 1, 7) == "player:"
                end,
            },
            Factions = {
                GetFactionID = function(record)
                    return record
                        and record.affiliation
                        and record.affiliation.factionID
                        or nil
                end,
            },
        }

        T.load(FILE)

        local calls = 0
        local playerTarget = {
            kind = "player",
            distSq = 4,
        }
        PNC.Perception.FindNearestEnemyPlayer = function()
            calls = calls + 1
            return playerTarget
        end
        PNC.Perception.FindNearestEnemyNPC = function() return nil end
        PNC.Perception.FindBestEnemyZombie = function() return nil end

        local affiliated = {
            affiliation = {
                factionID = "faction_enemy",
            },
            hostility = {
                attackPlayers = false,
                attackNPCs = false,
                attackZombies = false,
            },
        }

        T.truthy(
            PNC.Perception.ResolveHostileTarget(affiliated)
                == playerTarget,
            "affiliated hostile target skipped authoritative player check"
        )
        T.truthy(calls == 1,
            "affiliated hostile target did not evaluate players")

        T.truthy(
            PNC.Perception.ResolveRoamingTarget(affiliated, 12)
                == playerTarget,
            "affiliated roaming target skipped authoritative player check"
        )
        T.truthy(calls == 2,
            "affiliated roaming target did not evaluate players")

        local unaffiliated = {
            hostility = {
                attackPlayers = false,
                attackNPCs = false,
                attackZombies = false,
            },
        }
        T.truthy(
            PNC.Perception.ResolveHostileTarget(unaffiliated) == nil,
            "unaffiliated cached-neutral NPC evaluated players"
        )
        T.truthy(calls == 2,
            "legacy player hostility gate changed for unaffiliated NPC")

        local personallyHostile = {
            hostility = {
                attackPlayers = false,
                attackNPCs = false,
                attackZombies = false,
            },
            social = {
                relationships = {
                    ["player:tester:character"] = {
                        state = "enemy",
                    },
                },
            },
        }
        T.truthy(
            PNC.Perception.ResolveHostileTarget(personallyHostile)
                == playerTarget,
            "personal enemy enables unaffiliated player search"
        )
        T.truthy(calls == 3,
            "personal enemy was evaluated for hostile targeting")
        T.truthy(
            PNC.Perception.ResolveRoamingTarget(personallyHostile, 12)
                == playerTarget,
            "personal enemy enables unaffiliated roaming search"
        )
        T.truthy(calls == 4,
            "personal enemy was evaluated for roaming targeting")
    end)

    T.test("faction_toll", function()
        -- uses shared kernel T
        local SERVER =
            T.path("ProjectHoomans", "server", "PNC/")

        local at = 20
        local now = 1000
        local sent = {}
        local pacification
        local war
        local relationshipEvents = {}
        local playerKey = "player:Patrick:char_toll"

        function isClient() return false end
        function isServer() return true end
        function getGameTime()
            return {
                getWorldAgeHours = function() return at end,
            }
        end

        local inventory = { items = {} }
        for index = 1, 15 do
            inventory.items[index] = {
                type = "Base.Money",
                getContainer = function() return inventory end,
            }
        end
        function inventory:getItemsFromType(fullType)
            local matches = {}
            for _, item in ipairs(self.items) do
                if item.type == fullType then
                    matches[#matches + 1] = item
                end
            end
            return {
                size = function() return #matches end,
                get = function(_, index)
                    return matches[index + 1]
                end,
            }
        end
        function inventory:Remove(target)
            for index, item in ipairs(self.items) do
                if item == target then
                    table.remove(self.items, index)
                    return
                end
            end
        end
        function inventory:AddItem(fullType)
            self.items[#self.items + 1] = {
                type = fullType,
                getContainer = function() return inventory end,
            }
        end

        local player = {
            getX = function() return 10 end,
            getY = function() return 10 end,
            getZ = function() return 0 end,
            getInventory = function() return inventory end,
        }

        PNC = {
            Core = {
                Now = function() return now end,
                ForEachPlayer = function(callback)
                    callback(player)
                end,
            },
            Const = {
                MODULE = "PNC",
                CMD_FACTION_TOLL = "FactionToll",
            },
            EntityRef = {},
            PlayerCharacters = {
                GetEntityKey = function()
                    return playerKey, "resolved"
                end,
            },
            Network = {
                SendToPlayer = function(_, command, payload)
                    sent[#sent + 1] = {
                        command = command,
                        payload = payload,
                    }
                    return true
                end,
            },
            CommunityMath = {
                IsInsideHomeArea = function()
                    return true
                end,
            },
            Registry = {
                Get = function(id)
                    if id == "npc_toll_leader" then
                        return {
                            id = id,
                            alive = true,
                        }
                    end
                    return nil
                end,
            },
            Relationships = {
                ApplyEventMutation = function(
                    observerNPCID,
                    targetKey,
                    mutation
                )
                    relationshipEvents[#relationshipEvents + 1] = {
                        observerNPCID = observerNPCID,
                        targetKey = targetKey,
                        mutation = mutation,
                    }
                    return true
                end,
            },
            Communities = {
                List = function()
                    return {
                        {
                            id = "community_toll",
                            factionID = "faction_toll",
                            name = "Bridge Camp",
                            status = "active",
                            currentPopulation = 2,
                        },
                        {
                            id = "community_roaming",
                            factionID = "faction_roaming",
                            name = "Not Territorial",
                            status = "active",
                            currentPopulation = 20,
                        },
                    }
                end,
            },
            Factions = {
                Registry = {
                    byID = {
                        faction_toll = {
                            id = "faction_toll",
                            name = "Bridge Crew",
                            archetypeID = "looter",
                            status = "active",
                            tags = { territorialToll = true },
                            leaderNPCID = "npc_toll_leader",
                            memberIDs = {
                                npc_toll_leader = true,
                            },
                        },
                        faction_roaming = {
                            id = "faction_roaming",
                            name = "Road Wolves",
                            archetypeID = "looter",
                            status = "active",
                            tags = {},
                        },
                    },
                },
                IsTerritorialTollFaction = function(faction)
                    return faction
                        and faction.tags
                        and faction.tags.territorialToll == true
                end,
                GetDiplomacyFactionForPlayerKey = function()
                    return { id = "faction_player" }
                end,
                GetPlayerPacification = function()
                    return nil
                end,
                AreAtWar = function() return false end,
                AreAllied = function() return false end,
                PacifyForPlayer = function(factionID, key, spec)
                    pacification = {
                        factionID = factionID,
                        key = key,
                        spec = spec,
                    }
                    return true
                end,
                DeclareWar = function(firstID, secondID, spec)
                    war = {
                        firstID = firstID,
                        secondID = secondID,
                        spec = spec,
                    }
                    return true
                end,
            },
        }

        T.load(SERVER .. "Factions/PNC_FactionTollService.lua")

        T.equal(PNC.FactionTolls.Pump(now), 1,
            "entry creates one territorial demand")
        T.equal(#sent, 1, "one demand sent")
        T.equal(sent[1].payload.kind, "demand",
            "demand payload kind")
        T.equal(sent[1].payload.amount, 12,
            "population-scaled toll")
        local demandID = sent[1].payload.demandID
        T.equal(PNC.FactionTolls.HandleResponse(player, {
            demandID = demandID,
            response = "pay",
        }), true, "server accepts payment")
        T.equal(#inventory.items, 3, "cash removed on server")
        T.equal(pacification.factionID, "faction_toll",
            "payment pacifies demanding faction")
        T.equal(pacification.key, playerKey,
            "pacification is character-specific")
        T.equal(pacification.spec.durationHours, 24,
            "payment grants one day")
        T.equal(
            relationshipEvents[#relationshipEvents]
                .mutation.memory.type,
            "extortion_complied",
            "payment reports directed relationship memory"
        )

        PNC.FactionTolls.PendingByPlayerKey[playerKey] = {
            id = "leave_grace",
            playerKey = playerKey,
            factionID = "faction_toll",
            factionName = "Bridge Crew",
            communityID = "community_toll",
            communityName = "Bridge Camp",
            amount = 12,
            createdAt = at,
            expiresAt = at + 1,
        }
        T.equal(PNC.FactionTolls.HandleResponse(player, {
            demandID = "leave_grace",
            response = "leave",
        }), true, "leave response starts grace period")
        at = at + 0.03
        now = now + 2000
        PNC.FactionTolls.Pump(now)
        T.equal(war.firstID, "faction_toll",
            "remaining inside after grace starts war")
        war = nil

        PNC.FactionTolls.PendingByPlayerKey[playerKey] = {
            id = "refusal",
            playerKey = playerKey,
            factionID = "faction_toll",
            factionName = "Bridge Crew",
            communityID = "community_toll",
            communityName = "Bridge Camp",
            amount = 12,
            createdAt = at,
            expiresAt = at + 1,
        }
        T.equal(PNC.FactionTolls.HandleResponse(player, {
            demandID = "refusal",
            response = "refuse",
        }), true, "server accepts refusal")
        T.equal(war.firstID, "faction_toll",
            "looter faction starts refusal war")
        T.equal(war.secondID, "faction_player",
            "war targets player's diplomacy faction")
        T.equal(
            relationshipEvents[#relationshipEvents]
                .mutation.memory.type,
            "defied_extortion",
            "refusal reports directed relationship memory"
        )
    end)

    T.test("faction_treaty_fact_event", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PNC = {}
        local FactionEvents = require "PNC/Core/Factions/PNC_FactionEvents"
        T.falsy(PNC.Factions, "event vocabulary loaded authoritative faction state")
        local EventBus = require "PsychopatzCore/Events/PC_EventBus"
        local function copy(value)
            if type(value) ~= "table" then return value end
            local out = {}
            for key, child in pairs(value) do out[key] = copy(child) end
            return out
        end
        local first = { id = "first", status = "active", revision = 1, relations = {} }
        local second = { id = "second", status = "active", revision = 1, relations = {} }
        first.relations.second = { state = "neutral", revision = 1 }
        second.relations.first = { state = "neutral", revision = 1 }
        local authority, registryRevision, phase = true, 0, "initial"
        local Internal = {
            authority = function() return authority end,
            copy = copy,
            relationPair = function() return first, second end,
            currentRelation = function(faction, id) return faction.relations[id] end,
            appendAudit = function() end,
            touchFaction = function(faction) faction.revision = faction.revision + 1 end,
            touchRegistry = function() registryRevision = registryRevision + 1 end,
            reconcilePair = function() phase = "reconciled" end,
        }
        local Factions = { Internal = Internal, EnsureLoaded = function() end }
        PNC.Factions = Factions
        PNC.Core = {}
        PNC.FactionTypes = {
            AreEqual = function(a, b) return a.state == b.state and a.revision == b.revision end,
        }
        PNC.FactionDiplomacyMath = { ResolveState = function(relation) return relation.state end }
        T.load("ProjectHoomans", "server",
            "PNC/Factions/FactionService/PNC_FactionService_TreatyMutation.lua")
        local mutateTreaty = Internal.mutateTreaty

        local publications, loads = {}, 0
        local Adapter = {
            Load = function() loads = loads + 1 end,
            Save = function() end,
            PublishIncident = function(a, b, kind, result, at)
                T.equal(phase, "reconciled", "fact arrived before faction commit")
                T.truthy(registryRevision > 0, "fact arrived before registry revision")
                publications[#publications + 1] = {
                    first = a, second = b, kind = kind, relation = result.relation, at = at,
                }
            end,
        }
        PNC.WorldKnowledge = Adapter
        -- The bridge may use public faction methods, but cannot inspect private state.
        PNC.Factions = setmetatable({}, { __index = function(_, key)
            T.falsy(key == "Internal", "Knowledge accessed faction internals")
            return Factions[key]
        end })
        T.load("ProjectHoomans", "server", "PNC/WorldKnowledge/PNC_WorldKnowledge_Server.lua")
        PNC.Factions = Factions
        T.equal(Internal.mutateTreaty, mutateTreaty, "Knowledge replaced the owner mutation")
        T.equal(EventBus.getListenerCount(FactionEvents.TREATY_CHANGED), 1)

        local options = { worldAgeHours = 200 }
        local function war(forward, reverse)
            forward.state, reverse.state = "hostile", "hostile"
            return true
        end
        local ok, reason, relation = mutateTreaty("first", "second", "war", options, war)
        T.truthy(ok)
        T.equal(reason, "war")
        T.equal(relation.state, "hostile")
        T.equal(#publications, 1)
        T.equal(publications[1].first, "first")
        T.equal(publications[1].second, "second")
        T.equal(publications[1].kind, "war")
        T.equal(publications[1].at, 200)
        T.falsy(publications[1].relation == first.relations.second,
            "fact exposed canonical mutable relation")
        ok, reason = mutateTreaty("first", "second", "war", options, war)
        T.falsy(ok)
        T.equal(reason, "unchanged")
        T.equal(#publications, 1, "unchanged treaty announced a fact")
        ok, reason = mutateTreaty("first", "second", "rejected", options,
            function() return false, "rejected" end)
        T.falsy(ok)
        T.equal(reason, "rejected")
        authority = false
        ok, reason = mutateTreaty("first", "second", "war", options, war)
        T.falsy(ok)
        T.equal(reason, "not_authority")
        T.equal(#publications, 1, "rejected mutation announced a fact")

        authority = true
        local errors = 0
        EventBus.onListenerError = function() errors = errors + 1 end
        EventBus.subscribe(FactionEvents.TREATY_CHANGED,
            function() error("observer unavailable") end, "failure-test")
        ok, reason, relation = mutateTreaty("first", "second", "peace", options,
            function(forward, reverse)
                forward.state, reverse.state = "friendly", "friendly"
                return true
            end)
        T.truthy(ok, "observer failure changed committed mutation")
        T.equal(reason, "peace")
        T.equal(relation.state, "friendly")
        T.equal(errors, 1)
        T.equal(#publications, 2)
        T.load("ProjectHoomans", "server", "PNC/WorldKnowledge/PNC_WorldKnowledge_Server.lua")
        T.equal(loads, 1)
        T.equal(EventBus.getListenerCount(FactionEvents.TREATY_CHANGED), 2,
            "bridge reinitialization duplicated its subscription")
    end)

    T.test("faction_warfare", function()
        -- uses shared kernel T
        local SHARED =
            T.path("ProjectHoomans", "shared", "PNC/Core/")
        local SERVER =
            T.path("ProjectHoomans", "server", "PNC/")

        local function saveSafe(value, seen)
            local kind = type(value)
            if kind == "nil" or kind == "string"
                or kind == "number" or kind == "boolean"
            then
                return
            end
            if kind ~= "table" or getmetatable(value) ~= nil then
                error("unsafe faction warfare value: " .. kind)
            end
            seen = seen or {}
            if seen[value] then error("cycle in faction warfare value") end
            seen[value] = true
            for key, item in pairs(value) do
                if type(key) ~= "string" and type(key) ~= "number" then
                    error("unsafe faction warfare key")
                end
                saveSafe(item, seen)
            end
            seen[value] = nil
        end

        local hour = 50
        local globalData = {}

        -- Project Zomboid's Kahlua runtime does not expose Lua's global next().
        -- Keep it absent across the complete faction service/behavior path.
        next = nil

        function isClient() return false end
        function isServer() return true end
        function getTimeInMillis() return hour * 3600000 end
        function getGameTime()
            return {
                getWorldAgeHours = function() return hour end,
            }
        end

        Events = {
            OnInitGlobalModData = { Add = function() end },
            OnSave = { Add = function() end },
        }
        ModData = {
            getOrCreate = function(key)
                globalData[key] = globalData[key] or {}
                return globalData[key]
            end,
        }

        PNC = {}
        T.load(SHARED .. "Base/PNC_Core.lua")
        T.load(SHARED .. "Base/PNC_Constants.lua")
        PNC.BehaviorCommon = {
            SetCombatTarget = function(record, target)
                record.runtime.target = target
                return true
            end,
        }
        T.load(SHARED .. "Relationships/PNC_EntityRef.lua")
        T.load(SHARED .. "Factions/PNC_FactionConstants.lua")
        T.load(SHARED .. "Factions/PNC_FactionBalance.lua")
        T.load(SHARED .. "Factions/PNC_FactionArchetypes.lua")
        require "PsychopatzCore/Actors/PsychopatzFactionBanners"
        T.load(SHARED .. "Factions/PNC_FactionDiplomacyMath.lua")
        T.load(SHARED .. "Factions/PNC_FactionIncidentDefinitions.lua")
        T.load(SHARED .. "Factions/PNC_FactionIntent.lua")
        T.load(SHARED .. "Factions/PNC_FactionTypes.lua")

        PNC.Types = {
            NormalizeTacticalClass = function(value)
                value = tostring(value or "neutral")
                if value == "colonist" or value == "neutral"
                    or value == "hostile"
                then
                    return value
                end
                return "neutral"
            end,
            DefaultHostility = function(value)
                if value == "colonist" then
                    return {
                        mode = "defend_owner",
                        attackPlayers = false,
                        attackNPCs = true,
                        attackZombies = true,
                    }
                end
                return {
                    mode = "neutral",
                    attackPlayers = false,
                    attackNPCs = true,
                    attackZombies = false,
                }
            end,
        }
        PNC.Types.ResolveTacticalClass = function(value)
            if type(value) == "table" then
                value = value.tacticalClass or value.faction
            end
            return PNC.Types.NormalizeTacticalClass(value)
        end

        local dirty = {}
        PNC.Registry = { Data = {} }
        function PNC.Registry.Get(id) return PNC.Registry.Data[id] end
        function PNC.Registry.EnsureLoaded() return true end
        function PNC.Registry.MarkDirty(record, _domain)
            if not dirty[record.id] then
                record.recordRevision =
                    (tonumber(record.recordRevision) or 0) + 1
            end
            dirty[record.id] = true
            return true
        end

        PNC.OrderSystem = {
            SetOrder = function(record, order)
                record.orderSpec = PNC.Core.DeepCopy(order)
            end,
        }
        PNC.SimulationClock = { Wake = function() end }
        local broadcasts = {}
        PNC.Network = {
            BroadcastRecord = function(record, reason)
                broadcasts[#broadcasts + 1] = {
                    id = record.id,
                    reason = reason,
                }
            end,
        }

        local playerKey = "player:Patrick:char_player"
        local memberKey = "player:Alex:char_member"
        local player = {
            uuid = "char_player",
            getUsername = function() return "Patrick" end,
            getDisplayName = function() return "Patrick" end,
            getOnlineID = function() return 7 end,
        }
        PNC.PlayerCharacters = {
            Registry = {
                byUUID = {
                    char_player = {
                        uuid = "char_player",
                        accountIdentity = "Patrick",
                        displayName = "Patrick",
                        status = "active",
                    },
                    char_member = {
                        uuid = "char_member",
                        accountIdentity = "Alex",
                        displayName = "Alex",
                        status = "active",
                    },
                    char_join = {
                        uuid = "char_join",
                        accountIdentity = "Morgan",
                        displayName = "Morgan",
                        status = "active",
                    },
                },
            },
            RuntimeByUUID = {
                char_player = player,
                char_member = {
                    uuid = "char_member",
                    getUsername = function() return "Alex" end,
                },
                char_join = {
                    uuid = "char_join",
                    getUsername = function() return "Morgan" end,
                },
            },
            EnsureLoaded = function() return true end,
            GetCharacterUUID = function(value)
                return value and value.uuid
            end,
            GetEntityKey = function(value)
                local uuid = value and value.uuid
                local account = value and value.getUsername
                    and value:getUsername() or nil
                return uuid and PNC.EntityRef.ForPlayerIdentity(
                    account,
                    uuid
                ) or playerKey, "resolved"
            end,
        }

        local function npc(id)
            local record = {
                id = id,
                name = id,
                alive = true,
                tacticalClass = "colonist",
                recruited = true,
                ownerUsername = "Patrick",
                ownerOnlineID = 7,
                hostility = {
                    attackPlayers = false,
                    attackNPCs = true,
                    attackZombies = true,
                },
                affiliation = PNC.FactionTypes.NewAffiliation(),
                recordRevision = 0,
                presenceRevision = 9,
                runtime = {},
                x = 10,
                y = 20,
                z = 0,
            }
            PNC.Registry.Data[id] = record
            return record
        end

        local looterNPC = npc("npc_looter")
        local playerNPC = npc("npc_player_member")
        local transferredNPC = npc("npc_transferred_member")
        local traderNPC = npc("npc_trader")
        local tollLooterNPC = npc("npc_toll_looter")
        local settlerNPC = npc("npc_settler")

        T.load(SERVER .. "Factions/PNC_FactionService.lua")
        T.load(SERVER .. "Factions/PNC_FactionIncidentService.lua")
        T.load(SERVER .. "Factions/PNC_FactionBehavior.lua")
        T.load(SERVER .. "Factions/PNC_FactionMembershipService.lua")
        T.load(SHARED .. "Relationships/PNC_Relationships.lua")
        T.load(SHARED .. "Commands/PNC_CompanionCommandRegistry.lua")

        local Factions = PNC.Factions
        Factions.Load()
        local ids = {
            "faction_player",
            "faction_looter",
            "faction_trader",
            "faction_toll_looter",
            "faction_settler",
            "faction_provisional_promote",
            "faction_provisional_join",
            "faction_provisional_death",
        }
        local idIndex = 0
        Factions.IDGenerator = function()
            idIndex = idIndex + 1
            return ids[idIndex]
        end

        -- Stable player-character identity owns a persistent faction.
        local ok, reason, playerFaction =
            Factions.CreatePlayerFaction(player, {
                name = "Patrick Survivors",
                createdAt = hour,
            })
        T.truthy(ok, "player faction created")
        T.equal(playerFaction.ownerPlayerKey, playerKey,
            "stable player owner key")
        T.equal(Factions.GetPlayerFaction(player).id,
            playerFaction.id, "player faction lookup")
        T.truthy(Factions.AddPlayerMember(
            playerFaction.id,
            memberKey,
            { actorKey = playerKey }
        ), "owner adds second player member")
        T.equal(Factions.Registry.byPlayerKey[memberKey],
            playerFaction.id, "second player indexed")
        T.truthy(Factions.TransferPlayerLeadership(
            playerFaction.id,
            memberKey,
            { actorKey = playerKey }
        ), "leadership transfers to player member")
        T.equal(Factions.Get(playerFaction.id).ownerPlayerKey,
            memberKey, "one transferred player leader")
        T.truthy(Factions.TransferPlayerLeadership(
            playerFaction.id,
            playerKey,
            { actorKey = memberKey }
        ), "leadership transfers back")

        local _, _, looterFaction = Factions.Create({
            name = "Mill Looters",
            archetypeID = "looter",
            createdAt = hour,
            tags = { noToll = true },
        })
        local _, _, traderFaction = Factions.Create({
            name = "Knox Traders",
            archetypeID = "settler",
            createdAt = hour,
        })
        local _, _, tollLooterFaction = Factions.Create({
            name = "Bridge Toll",
            archetypeID = "looter",
            createdAt = hour,
            tags = {
                settlementType = "looter_toll",
                territorialToll = true,
            },
        })
        local _, _, settlerFaction = Factions.Create({
            name = "Oakridge Enclave",
            archetypeID = "settler",
            createdAt = hour,
        })

        -- Looter assignment strips companion ownership and immediately applies
        -- its default outsider hostility.
        T.truthy(Factions.AddNPC(
            looterFaction.id,
            looterNPC.id,
            { joinedAt = hour }
        ), "assign looter")
        T.equal(looterNPC.tacticalClass, "hostile", "looter tactical class")
        T.equal(looterNPC.recruited, false, "looter not companion")
        T.equal(looterNPC.ownerUsername, nil, "looter owner cleared")
        T.equal(looterNPC.hostility.attackPlayers, true,
            "looter attacks outsiders by default")
        T.equal(looterNPC.orderSpec.kind, PNC.Const.ORDER_HOSTILE_HUNT,
            "looter follows hostile hunt policy")
        T.truthy(Factions.CanNPCTargetPlayer(looterNPC, player),
            "looter can target player by default")

        -- Mobile-group state changes only path/order selection. It must preserve the
        -- looter's hostile outsider policy while offering both debug-selectable modes.
        Factions.Registry.byID[looterFaction.id].mobile = {
            active = true,
            pathMode = "random",
            site = { home = { x = 300, y = 400, z = 0, radius = 12 } },
        }
        PNC.FactionBehavior.ApplyNPC(looterNPC, "mobile_random_test")
        T.equal(looterNPC.orderSpec.kind, PNC.Const.ORDER_HOSTILE_ROAM,
            "mobile random looters roam locally")
        T.equal(looterNPC.hostility.attackPlayers, true,
            "mobile random looters remain aggressive")
        Factions.Registry.byID[looterFaction.id].mobile.pathMode = "player"
        PNC.FactionBehavior.ApplyNPC(looterNPC, "mobile_player_test")
        T.equal(looterNPC.orderSpec.kind, PNC.Const.ORDER_HOSTILE_HUNT,
            "mobile player looters use hostile hunt")
        Factions.Registry.byID[looterFaction.id].mobile = nil
        PNC.FactionBehavior.ApplyNPC(looterNPC, "mobile_reset_test")

        -- A base-owning looter settlement starts in a toll posture. It remains
        -- distinct from roaming looter gangs, which retain proactive hostility.
        T.truthy(Factions.AddNPC(
            tollLooterFaction.id,
            tollLooterNPC.id,
            { joinedAt = hour }
        ), "assign territorial toll looter")
        T.equal(tollLooterNPC.tacticalClass, "neutral",
            "toll settlement does not start shoot-on-sight")
        T.equal(Factions.CanNPCTargetPlayer(tollLooterNPC, player),
            false, "toll settlement awaits escalation")
        local tollIntent = PNC.FactionIntent.Resolve({
            archetypeID = "looter",
            policy = tollLooterFaction.policy,
            territorialToll = true,
            targetInsideTerritory = true,
        })
        T.equal(tollIntent.intent, "threaten",
            "territorial looter requests toll inside base")
        T.equal(tollIntent.attackAllowed, false,
            "unrefused toll is nonlethal")
        looterNPC.runtime.target = {
            kind = "player",
            player = player,
        }
        T.truthy(Factions.PacifyForPlayer(
            looterFaction.id,
            playerKey,
            {
                worldAgeHours = hour,
                durationHours = 24,
                reason = "test_bribe",
                sourceNPCID = looterNPC.id,
            }
        ), "specific player pacified")
        T.equal(looterNPC.runtime.target, nil,
            "pacification clears current player target")
        T.equal(Factions.CanNPCTargetPlayer(looterNPC, player),
            false, "pacified player is ignored")
        local sameAccountOtherCharacter = {
            uuid = "char_other",
            getUsername = function() return "Patrick" end,
            getDisplayName = function() return "Patrick II" end,
            getOnlineID = function() return 8 end,
        }
        T.truthy(Factions.CanNPCTargetPlayer(
            looterNPC,
            sameAccountOtherCharacter
        ), "pacification does not transfer to another character UUID")
        T.truthy(PNC.FactionBehavior.ResolveIntent(
            looterNPC,
            player,
            { immediateSelfDefense = true }
        ).attackAllowed, "self-defense remains available")
        hour = hour + 25
        T.truthy(Factions.CanNPCTargetPlayer(looterNPC, player),
            "expired pacification restores hostility")
        hour = hour - 25

        -- Player-owned faction membership derives companion ownership.
        T.truthy(Factions.AddNPC(
            playerFaction.id,
            playerNPC.id,
            { joinedAt = hour }
        ), "assign player faction NPC")
        T.equal(playerNPC.tacticalClass, "colonist",
            "player member tactical class")
        T.equal(playerNPC.recruited, true,
            "player member companion")
        T.equal(playerNPC.ownerUsername, "Patrick",
            "player member stable owner")
        T.equal(playerNPC.orderSpec.kind, PNC.Const.ORDER_FOLLOW,
            "player member follows owner")
        T.truthy(PNC.CompanionCommands.IsOwnedByPlayer(
            playerNPC,
            player
        ), "owner character can command member")
        T.truthy(Factions.AddNPC(
            playerFaction.id,
            transferredNPC.id,
            { joinedAt = hour }
        ), "assign transfer test companion")
        T.equal(transferredNPC.recruited, true,
            "transfer test starts as companion")
        local replacementSurvivor = {
            uuid = "char_replacement",
            getUsername = function() return "Patrick" end,
            getOnlineID = function() return 8 end,
        }
        T.equal(PNC.CompanionCommands.IsOwnedByPlayer(
            playerNPC,
            replacementSurvivor
        ), false, "same account replacement cannot inherit faction")

        -- Non-hostile external factions are neutral until war.
        T.truthy(Factions.AddNPC(
            traderFaction.id,
            traderNPC.id,
            { joinedAt = hour }
        ), "assign trader")
        T.equal(traderNPC.tacticalClass, "neutral",
            "trader initially neutral")
        T.equal(traderNPC.recruited, false,
            "trader not companion")
        T.equal(Factions.CanNPCTargetPlayer(traderNPC, player),
            false, "neutral trader ignores player")

        -- A directed personal enemy overrides the faction's neutral outsider policy
        -- for this player only; it must not require a faction-wide declaration of war.
        traderNPC.social = {
            relationships = {
                [playerKey] = { state = "enemy" },
            },
        }
        local personalEnemyIntent = PNC.FactionBehavior.ResolveIntent(
            traderNPC,
            player,
            {}
        )
        T.equal(personalEnemyIntent.reason, "personal_enemy",
            "personal enemy intent reason")
        T.truthy(personalEnemyIntent.attackAllowed,
            "personal enemy overrides neutral outsider policy")
        T.truthy(Factions.CanNPCTargetPlayer(traderNPC, player),
            "personal enemy enables directed player targeting")
        traderNPC.social = nil

        -- Settlements use neutral outsider policy unless diplomacy or immediate
        -- self-defense explicitly escalates them.
        T.truthy(Factions.AddNPC(
            settlerFaction.id,
            settlerNPC.id,
            { joinedAt = hour }
        ), "assign peaceful settler")
        T.equal(settlerNPC.tacticalClass, "neutral",
            "settler is not colored hostile without war")
        T.equal(settlerNPC.hostility.attackPlayers, false,
            "settler does not attack neutral outsider")
        T.equal(settlerNPC.orderSpec.kind, PNC.Const.ORDER_ROAM,
            "settler receives neutral roam order")

        -- War is symmetric, revisioned once, and updates every member's behavior.
        local beforeWarRevision = Factions.Registry.revision
        T.truthy(Factions.DeclareWar(
            playerFaction.id,
            traderFaction.id,
            {
                worldAgeHours = hour,
                reason = "manual_debug",
                instigatorFactionID = playerFaction.id,
            }
        ), "declare war")
        T.truthy(Factions.AreAtWar(
            playerFaction.id,
            traderFaction.id
        ), "forward war")
        T.truthy(Factions.AreAtWar(
            traderFaction.id,
            playerFaction.id
        ), "reverse war")
        T.equal(traderNPC.tacticalClass, "hostile",
            "war activates aggressive behavior")
        T.equal(traderNPC.hostility.attackPlayers, true,
            "war attacks enemy player faction")
        T.truthy(PNC.Relationships.AreNPCsEnemies(
            traderNPC,
            playerNPC
        ), "war NPC targeting")
        T.truthy(Factions.CanNPCTargetPlayer(traderNPC, player),
            "war player targeting")
        T.equal(Factions.DeclareWar(
            playerFaction.id,
            traderFaction.id,
            { worldAgeHours = hour }
        ), false, "duplicate war unchanged")
        T.equal(Factions.Registry.revision,
            beforeWarRevision + 1, "duplicate war no revision")

        -- Moving an existing companion into a faction whose war is already active
        -- must immediately replace companion behavior with faction-war behavior.
        local broadcastsBeforeTransfer = #broadcasts
        T.truthy(Factions.TransferNPC(
            transferredNPC.id,
            traderFaction.id,
            { worldAgeHours = hour }
        ), "transfer companion into active enemy faction")
        T.equal(transferredNPC.tacticalClass, "hostile",
            "transferred member tactical class")
        T.equal(transferredNPC.recruited, false,
            "transferred member no longer companion")
        T.equal(transferredNPC.ownerUsername, nil,
            "transferred member owner cleared")
        T.equal(transferredNPC.hostility.attackPlayers, true,
            "transferred member attacks enemy player faction")
        T.equal(transferredNPC.orderSpec.kind,
            PNC.Const.ORDER_HOSTILE_HUNT,
            "transferred member receives hostile hunt order")
        T.truthy(Factions.CanNPCTargetPlayer(transferredNPC, player),
            "transferred member can target player immediately")
        T.equal(#broadcasts, broadcastsBeforeTransfer + 1,
            "transfer broadcasts live behavior immediately")
        T.equal(broadcasts[#broadcasts].reason,
            "faction_transferred",
            "transfer broadcast reason")
        traderNPC.runtime.target = {
            kind = "player",
            player = player,
        }
        traderNPC.runtime.attackAction = { active = true }

        -- Peace restores external factions to nonlethal policy.
        T.truthy(Factions.MakePeace(
            playerFaction.id,
            traderFaction.id,
            {
                worldAgeHours = hour + 1,
                reason = "manual_debug",
            }
        ), "make peace")
        T.equal(traderNPC.tacticalClass, "neutral",
            "peace restores neutral behavior")
        T.equal(Factions.CanNPCTargetPlayer(traderNPC, player),
            false, "peace stops player targeting")
        T.equal(traderNPC.runtime.target, nil,
            "peace clears stale faction-war player target")
        T.equal(PNC.Relationships.AreNPCsEnemies(
            looterNPC,
            playerNPC
        ), true, "looter policy is hostile to outsider NPCs")

        -- Treaty behavior changes preserve unrelated higher-priority zombie combat.
        T.truthy(Factions.DeclareWar(
            playerFaction.id,
            traderFaction.id,
            {
                worldAgeHours = hour + 1.1,
                reason = "manual_debug",
                instigatorFactionID = playerFaction.id,
            }
        ), "declare second war")
        local zombieTarget = {
            kind = "zombie",
            zombieId = 99,
        }
        traderNPC.runtime.target = zombieTarget
        T.truthy(Factions.MakePeace(
            playerFaction.id,
            traderFaction.id,
            {
                worldAgeHours = hour + 1.2,
                reason = "manual_debug",
            }
        ), "second peace")
        T.equal(traderNPC.runtime.target, zombieTarget,
            "peace preserves unrelated zombie target")
        T.equal(#PNC.FactionBehavior.ReconciliationQueue, 0,
            "small treaty reconciliation completes immediately")

        T.truthy(Factions.DeclareWar(
            playerFaction.id,
            traderFaction.id,
            {
                worldAgeHours = hour + 1.3,
                reason = "manual_debug",
                instigatorFactionID = playerFaction.id,
            }
        ), "declare self-defense test war")
        local activeAttackerTarget = {
            kind = "player",
            player = player,
            targetAggression = true,
        }
        traderNPC.runtime.target = activeAttackerTarget
        T.truthy(Factions.MakePeace(
            playerFaction.id,
            traderFaction.id,
            {
                worldAgeHours = hour + 1.4,
                reason = "manual_debug",
            }
        ), "self-defense test peace")
        T.equal(traderNPC.runtime.target, activeAttackerTarget,
            "peace preserves immediate self-defense target")
        traderNPC.runtime.target = {
            kind = "player",
            player = player,
        }
        T.truthy(Factions.FormAlliance(
            playerFaction.id,
            traderFaction.id,
            {
                worldAgeHours = hour + 1.5,
                instigatorFactionID = playerFaction.id,
                override = true,
            }
        ), "form alliance for stale target test")
        T.equal(traderNPC.runtime.target, nil,
            "alliance clears stale allied target")
        T.truthy(Factions.BreakAlliance(
            playerFaction.id,
            traderFaction.id,
            {
                worldAgeHours = hour + 1.6,
                instigatorFactionID = playerFaction.id,
            }
        ), "break alliance after target test")
        T.equal(Factions.AreAtWar(
            playerFaction.id,
            traderFaction.id
        ), false, "breaking alliance does not declare war")

        -- Personal enemy state is reported only by faction authority and does not
        -- immediately declare war under the safe default.
        T.truthy(Factions.SetLeader(
            traderFaction.id,
            traderNPC.id,
            hour + 1
        ), "set faction leader")
        T.truthy(Factions.OnRelationshipChanged(
            traderNPC,
            playerKey,
            {
                state = "enemy",
                lastEvaluatedAt = hour + 1,
                revision = 1,
            }
        ), "leader reports personal grievance")
        T.equal(Factions.AreAtWar(
            playerFaction.id,
            traderFaction.id
        ), false, "personal enemy does not force war")

        hour = hour + 2
        T.truthy(Factions.OnPlayerAggression(
            player,
            traderNPC,
            hour
        ), "first attack records incident")
        T.equal(Factions.AreAtWar(
            playerFaction.id,
            traderFaction.id
        ), false, "minor attack does not force war")
        T.truthy(Factions.OnPlayerAggression(
            player,
            traderNPC,
            hour + 0.001,
            { killed = true }
        ), "death upgrades attack episode")
        T.truthy(Factions.AreAtWar(
            playerFaction.id,
            traderFaction.id
        ), "member death escalates to war")
        T.truthy(Factions.Archive(
            traderFaction.id,
            "test_archive",
            hour + 1
        ), "archive warring faction")
        T.equal(Factions.AreAtWar(
            playerFaction.id,
            traderFaction.id
        ), false, "archive ends active war")
        T.equal(traderNPC.affiliation.factionID, nil,
            "archive removes membership")
        T.equal(traderNPC.tacticalClass, "neutral",
            "archived member becomes neutral")
        T.equal(looterNPC.presenceRevision, 9,
            "looter behavior leaves presence revision")
        T.equal(playerNPC.presenceRevision, 9,
            "player faction behavior leaves presence revision")
        T.equal(traderNPC.presenceRevision, 9,
            "war behavior leaves presence revision")

        -- Large-pair reconciliation is runtime-only, bounded, and deduplicated.
        for index = 1, 20 do
            local record = npc("npc_queue_" .. tostring(index))
            T.truthy(Factions.AddNPC(
                looterFaction.id,
                record.id,
                { joinedAt = hour + 2 }
            ), "queue test member")
        end
        T.truthy(PNC.FactionBehavior.QueueTreatyReconciliation(
            playerFaction.id,
            looterFaction.id,
            "queue_test",
            hour + 2
        ), "reconciliation queued")
        T.equal(PNC.FactionBehavior.QueueTreatyReconciliation(
            playerFaction.id,
            looterFaction.id,
            "queue_test_duplicate",
            hour + 2
        ), false, "reconciliation request deduplicated")
        T.equal(#PNC.FactionBehavior.ReconciliationQueue, 1,
            "one runtime reconciliation job")
        T.equal(PNC.FactionBehavior.PumpReconciliation(5), 5,
            "reconciliation bounded per pump")
        T.equal(PNC.FactionBehavior.ReconciliationQueue[1]
            .processedCount, 5, "reconciliation cursor retained")
        while #PNC.FactionBehavior.ReconciliationQueue > 0 do
            PNC.FactionBehavior.PumpReconciliation(5)
        end
        T.equal(#PNC.FactionBehavior.ReconciliationQueue, 0,
            "reconciliation completes")

        -- Existing looter factions that already own a settled community are
        -- deterministically upgraded to territorial toll behavior on load.
        PNC.Communities = {
            GetForFaction = function(factionID)
                if factionID == looterFaction.id then
                    return {
                        {
                            id = "community_legacy_looter_base",
                            status = "active",
                            mode = "settled",
                        },
                    }
                end
                return {}
            end,
        }
        T.equal(Factions.ReconcileTerritorialLooterFactions(), 1,
            "legacy looter settlement reconciled")
        T.truthy(Factions.IsTerritorialTollFaction(
            looterFaction.id
        ), "legacy looter settlement receives toll tag")
        T.equal(looterNPC.tacticalClass, "neutral",
            "legacy looter base stops shoot-on-sight behavior")

        -- The removed V2 migration must not synthesize relations. Current-version
        -- inputs still normalize normally.
        local current = PNC.FactionTypes.NormalizeFactionRegistry({
            schemaVersion = 6,
            revision = 3,
            byID = {
                [playerFaction.id] = playerFaction,
            },
        })
        T.equal(current.schemaVersion, 6, "current registry remains V6")
        T.truthy(type(current.byPlayerKey) == "table",
            "current player index remains available")
        T.truthy(current.byID[playerFaction.id],
            "current faction remains available")
        T.equal(current.byID[playerFaction.id].relations[playerFaction.id], nil,
            "current normalization does not create self-relations")

        local memberSnapshot = PNC.FactionMembership.BuildSnapshot(player)
        T.equal(memberSnapshot.faction.id, playerFaction.id,
            "membership snapshot is scoped to actor faction")
        T.equal(memberSnapshot.canManage, true,
            "faction owner can manage players")
        T.equal(#memberSnapshot.playerMembers, 2,
            "membership snapshot lists player members")
        T.equal(#memberSnapshot.availablePlayers, 1,
            "membership snapshot lists eligible online player")
        memberSnapshot = PNC.FactionMembership.PerformAction(player, {
            memberAction = "add_player",
            playerKey = "player:Morgan:char_join",
        })
        T.equal(memberSnapshot.actionResult.ok, true,
            "membership channel adds selected player")
        T.equal(#memberSnapshot.playerMembers, 3,
            "added player appears in snapshot")
        memberSnapshot = PNC.FactionMembership.PerformAction(player, {
            memberAction = "banish_player",
            playerKey = "player:Morgan:char_join",
        })
        T.equal(memberSnapshot.actionResult.ok, true,
            "membership channel banishes selected player")
        T.equal(Factions.Registry.byPlayerKey[
            "player:Morgan:char_join"
        ], nil, "banished player index removed")
        saveSafe(memberSnapshot)

        -- Player-character death removes the dead UUID. A living player member
        -- succeeds first; when no player successor remains, the organization becomes
        -- a neutral refugee faction instead of lingering as a duplicate player
        -- faction.
        PNC.PlayerCharacters.Registry.byUUID.char_player.status = "dead"
        T.truthy(Factions.HandlePlayerCharacterDeath(
            playerKey,
            hour + 3
        ), "dead owner reconciled")
        T.equal(Factions.Get(playerFaction.id).ownerPlayerKey,
            memberKey, "living player member succeeds")
        T.equal(Factions.Registry.byPlayerKey[playerKey], nil,
            "dead player faction index removed")
        PNC.PlayerCharacters.Registry.byUUID.char_member.status = "dead"
        T.truthy(Factions.HandlePlayerCharacterDeath(
            memberKey,
            hour + 4
        ), "last player leader reconciled")
        local refugeeFaction = Factions.Get(playerFaction.id)
        T.equal(refugeeFaction.ownerPlayerKey, nil,
            "refugee faction has no player owner")
        T.equal(refugeeFaction.archetypeID, "refugee",
            "orphaned player faction becomes refugees")
        T.equal(refugeeFaction.name, "Patrick Refugees",
            "orphaned faction receives distinct refugee name")
        T.equal(Factions.Registry.byPlayerKey[memberKey], nil,
            "last dead player faction index removed")
        T.equal(playerNPC.affiliation.factionID, playerFaction.id,
            "surviving NPC remains with refugee faction")
        T.equal(playerNPC.tacticalClass, "neutral",
            "former companion becomes neutral refugee")
        T.equal(playerNPC.recruited, false,
            "former companion is no longer recruited")
        T.equal(playerNPC.presenceRevision, 9,
            "player death reconciliation leaves presence revision")
        local reconciledRevision = Factions.Registry.revision
        T.equal(Factions.ReconcilePlayerMemberships(hour + 5), 0,
            "repeat player membership reconciliation is idempotent")
        T.equal(Factions.Registry.revision, reconciledRevision,
            "idempotent reconciliation leaves registry revision")

        -- Every active character can own a hidden diplomacy container without
        -- appearing to have founded a playable faction. Founding promotes that same
        -- record so accumulated diplomacy is not discarded.
        local provisionalPlayer = {
            uuid = "char_provisional",
            getUsername = function() return "Taylor" end,
            getDisplayName = function() return "Taylor" end,
        }
        PNC.PlayerCharacters.Registry.byUUID.char_provisional = {
            uuid = "char_provisional",
            accountIdentity = "Taylor",
            displayName = "Taylor",
            status = "active",
        }
        T.truthy(Factions.EnsurePlayerDiplomacyFaction(
            provisionalPlayer,
            { worldAgeHours = hour + 6 }
        ), "provisional diplomacy faction created")
        local provisionalKey =
            "player:Taylor:char_provisional"
        local provisional =
            Factions.GetDiplomacyFactionForPlayerKey(provisionalKey)
        T.truthy(Factions.IsProvisionalPlayerFaction(provisional),
            "diplomacy container is provisional")
        T.equal(Factions.GetFactionForPlayerKey(provisionalKey), nil,
            "provisional container is not a playable faction")
        local visibleBeforePromotion = #Factions.List()
        local promotedOK, promotedReason, promoted =
            Factions.CreatePlayerFaction(provisionalPlayer, {
                name = "Taylor Union",
                createdAt = hour + 7,
            })
        T.truthy(promotedOK, "provisional faction promoted")
        T.equal(promotedReason, "promoted_provisional",
            "promotion result is explicit")
        T.equal(promoted.id, provisional.id,
            "promotion preserves diplomacy faction identity")
        T.equal(#Factions.List(), visibleBeforePromotion + 1,
            "promoted faction becomes visible")

        local joiningPlayer = {
            uuid = "char_provisional_join",
            getUsername = function() return "Casey" end,
            getDisplayName = function() return "Casey" end,
        }
        PNC.PlayerCharacters.Registry.byUUID.char_provisional_join = {
            uuid = "char_provisional_join",
            accountIdentity = "Casey",
            displayName = "Casey",
            status = "active",
        }
        T.truthy(Factions.EnsurePlayerDiplomacyFaction(
            joiningPlayer,
            { worldAgeHours = hour + 7.2 }
        ), "joining player provisional container created")
        local joiningKey = "player:Casey:char_provisional_join"
        local joiningProvisional =
            Factions.GetDiplomacyFactionForPlayerKey(joiningKey)
        T.truthy(Factions.AddPlayerMember(
            promoted.id,
            joiningKey,
            {
                actorKey = provisionalKey,
                worldAgeHours = hour + 7.3,
            }
        ), "provisional player joins founded faction")
        T.equal(Factions.GetFactionForPlayerKey(joiningKey).id,
            promoted.id, "joining player receives actual membership")
        T.equal(Factions.Get(joiningProvisional.id).status,
            "archived", "joining retires provisional container")

        local doomedPlayer = {
            uuid = "char_provisional_dead",
            getUsername = function() return "Robin" end,
            getDisplayName = function() return "Robin" end,
        }
        PNC.PlayerCharacters.Registry.byUUID.char_provisional_dead = {
            uuid = "char_provisional_dead",
            accountIdentity = "Robin",
            displayName = "Robin",
            status = "active",
        }
        T.truthy(Factions.EnsurePlayerDiplomacyFaction(
            doomedPlayer,
            { worldAgeHours = hour + 8 }
        ), "second provisional container created")
        local doomedKey = "player:Robin:char_provisional_dead"
        local doomed = Factions.GetDiplomacyFactionForPlayerKey(
            doomedKey
        )
        PNC.PlayerCharacters.Registry.byUUID
            .char_provisional_dead.status = "dead"
        local retiredOK, retiredReason =
            Factions.HandlePlayerCharacterDeath(
                doomedKey,
                hour + 9
            )
        T.truthy(retiredOK, "dead provisional player reconciled")
        T.equal(retiredReason, "provisional_retired",
            "provisional death does not create refugees")
        T.equal(Factions.Registry.byPlayerKey[doomedKey], nil,
            "dead provisional identity index removed")
        T.equal(Factions.Get(doomed.id).status, "archived",
            "dead provisional container archived")
        saveSafe(Factions.Registry)
    end)

    T.test("factions_foundation", function()
        -- uses shared kernel T
        local SHARED =
            T.path("ProjectHoomans", "shared", "PNC/Core/")
        local SERVER =
            T.path("ProjectHoomans", "server", "PNC/")

        local function validatePersistedValue(value, seen)
            local kind = type(value)
            if kind == "nil" or kind == "string"
                or kind == "number" or kind == "boolean"
            then
                return
            end
            if kind ~= "table" or getmetatable(value) ~= nil then
                error("unsafe persisted faction value: " .. kind)
            end
            seen = seen or {}
            if seen[value] then error("cycle in faction data") end
            seen[value] = true
            for key, item in pairs(value) do
                if type(key) ~= "string" and type(key) ~= "number" then
                    error("unsafe faction key")
                end
                validatePersistedValue(item, seen)
            end
            seen[value] = nil
        end

        local worldHour = 100
        local globalData = {}

        function isClient() return false end
        function isServer() return true end
        function getTimeInMillis() return worldHour * 3600000 end
        function ZombRand() return 7 end
        function getGameTime()
            return {
                getWorldAgeHours = function() return worldHour end,
            }
        end

        Events = {
            OnInitGlobalModData = { Add = function() end },
            OnSave = { Add = function() end },
        }

        ModData = {
            getOrCreate = function(key)
                globalData[key] = globalData[key] or {}
                return globalData[key]
            end,
        }

        PNC = {}
        T.load(SHARED .. "Base/PNC_Core.lua")
        T.load(SHARED .. "Relationships/PNC_EntityRef.lua")
        T.load(SHARED .. "Factions/PNC_FactionConstants.lua")
        T.load(SHARED .. "Factions/PNC_FactionArchetypes.lua")
        require "PsychopatzCore/Actors/PsychopatzFactionBanners"
        T.load(SHARED .. "Factions/PNC_FactionDiplomacyMath.lua")
        T.load(SHARED .. "Factions/PNC_FactionIncidentDefinitions.lua")
        T.load(SHARED .. "Factions/PNC_FactionTypes.lua")

        local Types = PNC.FactionTypes
        local Archetypes = PNC.FactionArchetypes
        local Constants = PNC.FactionConstants

        local dirty = {}
        PNC.Registry = {
            Data = {},
            DirtyByID = dirty,
        }
        local dogTagRefreshes = {}
        PNC.Inventory = {
            RefreshFactionDogTag = function(record, faction)
                dogTagRefreshes[#dogTagRefreshes + 1] = {
                    record = record,
                    faction = faction,
                }
                return {}, true
            end,
        }
        PNC.Network = {
            BroadcastRecord = function() end,
        }
        function PNC.Registry.Get(id)
            return PNC.Registry.Data[tostring(id)]
        end
        function PNC.Registry.EnsureLoaded() return true end
        function PNC.Registry.MarkDirty(record, domain)
            if not dirty[record.id] then
                record.recordRevision =
                    (tonumber(record.recordRevision) or 0) + 1
            end
            dirty[record.id] = true
            return domain ~= nil
        end

        local function resetDirty()
            dirty = {}
            PNC.Registry.DirtyByID = dirty
        end

        local function newNPC(id, tacticalClass)
            local record = {
                id = id,
                name = id,
                alive = true,
                tacticalClass = tacticalClass or "neutral",
                hostility = {
                    attackPlayers = tacticalClass == "hostile",
                    attackNPCs = true,
                },
                recruited = tacticalClass == "colonist",
                affiliation = Types.NewAffiliation(),
                recordRevision = 0,
                presenceRevision = 3,
                social = {
                    revision = 4,
                    relationships = {
                        ["npc:history"] = { revision = 5 },
                    },
                    conduct = { revision = 6 },
                    personality = { compassion = 50 },
                },
            }
            PNC.Registry.Data[id] = record
            return record
        end

        -- 1-4. Pure defaults and all four data-only archetypes.
        local registryDefault = Types.NewFactionRegistry()
        T.equal(registryDefault.schemaVersion, 6, "registry schema")
        T.equal(registryDefault.revision, 0, "registry revision")
        T.equal(next(registryDefault.byID), nil, "registry starts empty")
        local affiliationDefault = Types.NewAffiliation()
        T.equal(affiliationDefault.schemaVersion, 2, "affiliation schema")
        T.equal(affiliationDefault.membershipStatus,
            "unaffiliated", "default status")
        T.equal(affiliationDefault.role, "civilian", "default role")
        T.equal(affiliationDefault.rank, "member", "default rank")
        for _, id in ipairs({ "settler", "looter", "refugee" }) do
            local definition = Archetypes.Get(id)
            T.truthy(definition ~= nil, "archetype " .. id)
            T.truthy(definition.allowedRoles[definition.defaultRole],
                "valid default role " .. id)
            T.equal(definition.attackPlayers, nil,
                "archetype has no hostility " .. id)
        end

        T.load(SERVER .. "Factions/PNC_FactionService.lua")
        T.load(SERVER .. "Factions/PNC_FactionLeadership.lua")
        local Factions = PNC.Factions
        Factions.Load()

        -- 5-10. IDs are generated, collision checked, and indexed.
        local generated = {
            "faction_collision",
            "faction_collision",
            "faction_settlement",
            "faction_looters",
            "faction_traders",
            "faction_refugees",
        }
        local generatedIndex = 0
        Factions.IDGenerator = function()
            generatedIndex = generatedIndex + 1
            return generated[generatedIndex] or "faction_extra_"
                .. tostring(generatedIndex)
        end
        local ok, reason, settlement = Factions.Create({
            name = "Riverside Cooperative",
            archetypeID = "settler",
            createdAt = 100,
        })
        T.truthy(ok, "settlement creation")
        T.equal(settlement.id, "faction_collision", "first generated ID")
        ok, reason, settlement = Factions.Create({
            name = "Second Settlement",
            archetypeID = "settler",
            createdAt = 100,
        })
        T.truthy(ok, "collision retry creation")
        T.equal(settlement.id, "faction_settlement",
            "collision skipped")
        local settlementID = settlement.id
        local _, _, looters = Factions.Create({
            name = "Old Mill Crew",
            archetypeID = "looter",
            createdAt = 100,
        })
        local looterID = looters.id
        local _, _, traders = Factions.Create({
            name = "Knox Exchange",
            archetypeID = "settler",
            createdAt = 100,
        })
        local traderID = traders.id
        local _, _, refugees = Factions.Create({
            name = "Crossroads Group",
            archetypeID = "refugee",
            createdAt = 100,
        })
        local refugeeID = refugees.id
        T.truthy(Factions.Registry.byArchetype.settler[settlementID],
            "settler secondary index")
        local beforeBadCreate = Factions.Registry.revision
        T.falsy(Factions.Create({
            name = "",
            archetypeID = "settler",
        }), "empty name rejected")
        T.falsy(Factions.Create({
            name = "Unknown",
            archetypeID = "military",
        }), "unknown archetype rejected")
        T.equal(Factions.Registry.revision, beforeBadCreate,
            "rejected creates do not revise")

        -- Bounded collision failure.
        local originalGenerator = Factions.IDGenerator
        Factions.IDGenerator = function() return settlementID end
        T.equal(Factions.GenerateID(), nil, "bounded collisions fail")
        Factions.IDGenerator = originalGenerator

        -- 11-12. Reads are copies and revision-neutral.
        local readRevision = Factions.Registry.revision
        local copiedFaction = Factions.Get(settlementID)
        copiedFaction.name = "mutated copy"
        T.equal(Factions.Get(settlementID).name,
            "Second Settlement", "faction read copy")
        Factions.List()
        Factions.GetByArchetype("settler")
        T.equal(Factions.Registry.revision, readRevision,
            "pure faction reads")

        -- Persistent banner edits are normalized and revision-aware.
        local bannerFactionBefore = Factions.Get(settlementID)
        local bannerRegistryBefore = Factions.Registry.revision
        ok, reason = Factions.SetBanner(settlementID, {
            backgroundColorID = "red",
            layers = {
                {
                    symbolID = "Skull",
                    colorID = "white",
                    scale = 0.95,
                },
            },
        })
        T.truthy(ok, "banner mutation")
        local bannerFactionAfter = Factions.Get(settlementID)
        T.equal(bannerFactionAfter.banner.backgroundColorID,
            "red", "banner persisted")
        T.equal(bannerFactionAfter.revision,
            bannerFactionBefore.revision + 1,
            "banner touches faction")
        T.equal(Factions.Registry.revision,
            bannerRegistryBefore + 1,
            "banner touches registry")
        local unchangedRegistry = Factions.Registry.revision
        ok, reason = Factions.SetBanner(
            settlementID,
            bannerFactionAfter.banner
        )
        T.truthy(ok, "identical banner accepted")
        T.equal(reason, "unchanged",
            "identical banner is revision-neutral")
        T.equal(Factions.Registry.revision,
            unchangedRegistry,
            "identical banner does not touch registry")

        -- 13-18. Membership is separate from every tactical behavior field.
        local alice = newNPC("npc_alice", "hostile")
        local bob = newNPC("npc_bob", "neutral")
        local cara = newNPC("npc_cara", "neutral")
        local dana = newNPC("npc_dana", "neutral")
        local leader = newNPC("npc_leader", "neutral")
        local refreshBeforeLeaderCreate = #dogTagRefreshes
        local leaderCreateOK, _, leaderFaction = Factions.Create({
            name = "Leader Watch",
            archetypeID = "settler",
            leaderNPCID = leader.id,
            createdAt = 100,
        })
        T.truthy(leaderCreateOK, "faction creation with a leader")
        T.equal(#dogTagRefreshes, refreshBeforeLeaderCreate + 1,
            "faction creation refreshes the existing leader dogtag")
        T.equal(dogTagRefreshes[#dogTagRefreshes].record, leader,
            "leader dogtag refresh targets the leader record")
        local refreshBeforeRename = #dogTagRefreshes
        local renameOK = Factions.SetName(leaderFaction.id, "Leader Watch Renamed")
        T.truthy(renameOK, "generic faction rename")
        T.equal(#dogTagRefreshes, refreshBeforeRename + 1,
            "generic faction rename refreshes NPC dogtags")
        T.equal(dogTagRefreshes[#dogTagRefreshes].faction.name,
            "Leader Watch Renamed", "renamed faction reaches dogtag refresh")
        local aliceBaseline = {
            faction = alice.faction,
            attackPlayers = alice.hostility.attackPlayers,
            attackNPCs = alice.hostility.attackNPCs,
            recruited = alice.recruited,
            presenceRevision = alice.presenceRevision,
            socialRevision = alice.social.revision,
            relationshipRevision =
                alice.social.relationships["npc:history"].revision,
            conductRevision = alice.social.conduct.revision,
        }
        resetDirty()
        ok, reason = Factions.AddNPC(settlementID, alice.id, {
            membershipStatus = "member",
            role = "guard",
            rank = "officer",
            joinedAt = 101,
        })
        T.truthy(ok, "add NPC")
        T.equal(alice.affiliation.factionID, settlementID,
            "assigned faction")
        T.equal(alice.affiliation.membershipStatus, "member",
            "assigned status")
        T.equal(alice.affiliation.role, "guard", "assigned role")
        T.equal(alice.affiliation.rank, "officer", "assigned rank")
        T.truthy(Factions.Registry.byID[settlementID]
            .memberIDs[alice.id], "member index")
        T.equal(alice.faction, aliceBaseline.faction,
            "tactical class unchanged")
        T.equal(alice.hostility.attackPlayers,
            aliceBaseline.attackPlayers, "attackPlayers unchanged")
        T.equal(alice.hostility.attackNPCs,
            aliceBaseline.attackNPCs, "attackNPCs unchanged")
        T.equal(alice.recruited, aliceBaseline.recruited,
            "recruitment unchanged")
        T.equal(alice.presenceRevision,
            aliceBaseline.presenceRevision, "presence unchanged")
        T.equal(alice.social.revision,
            aliceBaseline.socialRevision, "social unchanged")
        T.equal(alice.social.relationships["npc:history"].revision,
            aliceBaseline.relationshipRevision, "relationship unchanged")
        T.equal(alice.social.conduct.revision,
            aliceBaseline.conductRevision, "conduct unchanged")

        local rejectedRevision = Factions.Registry.revision
        local rejectedRecordRevision = alice.recordRevision
        T.falsy(Factions.AddNPC(looterID, alice.id, {}),
            "dual membership rejected")
        T.equal(Factions.Registry.revision, rejectedRevision,
            "dual membership registry revision")
        T.equal(alice.recordRevision, rejectedRecordRevision,
            "dual membership record revision")

        -- 19-25. Transfer is atomic, historical, and role-aware.
        resetDirty()
        ok, reason = Factions.TransferNPC(
            alice.id,
            traderID,
            {
                role = "guard",
                rank = "senior",
                worldAgeHours = 120,
            }
        )
        T.truthy(ok, "transfer")
        T.equal(alice.affiliation.factionID, traderID,
            "transfer destination")
        T.equal(alice.affiliation.role, "guard",
            "trader permits guard")
        T.equal(#alice.affiliation.formerFactionIDs, 1,
            "transfer history")
        T.equal(alice.affiliation.formerFactionIDs[1].factionID,
            settlementID, "former faction")
        T.equal(alice.affiliation.formerFactionIDs[1].reason,
            "transferred", "transfer reason")
        T.falsy(Factions.Registry.byID[settlementID]
            .memberIDs[alice.id] == true, "source index removed")
        T.truthy(Factions.Registry.byID[traderID]
            .memberIDs[alice.id], "destination index added")
        T.truthy(Factions.AddNPC(refugeeID, cara.id, {
            role = "medic",
        }), "refugee permits medic")
        T.falsy(Factions.SetNPCRole(cara.id, "raider"),
            "invalid archetype role rejected")

        -- Bounded former history keeps the newest deterministic entries.
        local history = {}
        for index = 1, 12 do
            history[#history + 1] = {
                factionID = "faction_history_" .. tostring(index),
                joinedAt = index,
                leftAt = index + 1,
                reason = "left",
            }
        end
        local bounded = Types.NormalizeAffiliation({
            formerFactionIDs = history,
        })
        T.equal(#bounded.formerFactionIDs,
            Constants.FORMER_FACTION_LIMIT, "history bound")
        T.equal(bounded.formerFactionIDs[1].factionID,
            "faction_history_5", "oldest history removed")

        -- 32-37. Leadership requires membership and demotes/reconciles safely.
        T.falsy(Factions.SetLeader(traderID, bob.id, 121),
            "leader must be member")
        T.truthy(Factions.AddNPC(traderID, bob.id, {
            role = "trader",
        }), "add first leader candidate")
        T.truthy(Factions.SetLeader(traderID, bob.id, 121),
            "set leader")
        T.equal(Factions.Get(traderID).leaderNPCID,
            bob.id, "leader ID")
        T.equal(bob.affiliation.role, "leader", "leader role")
        T.equal(bob.affiliation.rank, "leader", "leader rank")
        T.truthy(Factions.AddNPC(traderID, dana.id, {
            role = "mechanic",
        }), "add second leader candidate")
        T.truthy(Factions.SetLeader(traderID, dana.id, 122),
            "replace leader")
        T.equal(bob.affiliation.rank, "member",
            "old leader demoted")
        T.equal(bob.affiliation.role, "civilian",
            "old leader safe role")
        T.truthy(Factions.RemoveNPC(
            traderID,
            dana.id,
            "removed",
            123
        ), "remove leader")
        T.equal(Factions.Get(traderID).leaderNPCID,
            alice.id, "AI factions select the highest-ranked successor")
        alice.alive = false
        T.truthy(Factions.OnNPCDeath(alice.id),
            "death reconciliation")
        T.equal(Factions.Get(traderID).leaderNPCID,
            bob.id, "death promotes the next eligible AI leader")
        T.truthy(Factions.Get(traderID).memberIDs[alice.id],
            "death hook only changes leadership")
        T.equal(Factions.Get(traderID).status,
            "active", "death does not archive")
        alice.alive = true
        T.truthy(Factions.TransferNPC(bob.id, refugeeID, {
            role = "guard",
            membershipStatus = "member",
            worldAgeHours = 124,
        }), "recruitment-style transfer succeeds")
        T.equal(Factions.Get(traderID).leaderNPCID,
            alice.id, "transferred AI leader is replaced")

        -- 38-40. Archive preserves identity and removes affiliations.
        T.truthy(Factions.SetLeader(
            refugeeID,
            cara.id,
            125
        ), "refugee leader")
        local archivedID = refugeeID
        T.truthy(Factions.Archive(
            archivedID,
            "test_archive",
            130
        ), "archive")
        local archived = Factions.Get(archivedID)
        T.equal(archived.status, "archived", "archived status")
        T.equal(archived.leaderNPCID, nil, "archived leader")
        T.equal(next(archived.memberIDs), nil, "archived members")
        T.equal(cara.affiliation.factionID, nil,
            "archival removes affiliation")
        T.equal(cara.affiliation.formerFactionIDs[
            #cara.affiliation.formerFactionIDs
        ].reason, "faction_archived", "archive history")
        Factions.IDGenerator = function() return archivedID end
        T.equal(Factions.GenerateID(), nil,
            "archived ID never reused")
        Factions.IDGenerator = originalGenerator

        -- 41-47. Repair and migration are deterministic and invent no membership.
        local malformedAffiliation = Types.NormalizeAffiliation({
            factionID = "invalid",
            membershipStatus = "member",
            role = "raider",
            rank = "chief",
            joinedAt = 0 / 0,
        })
        T.equal(malformedAffiliation.factionID, nil,
            "invalid affiliation reference")
        T.equal(malformedAffiliation.membershipStatus,
            "unaffiliated", "invalid affiliation status")
        local normalizedOnce = Types.NormalizeFactionRegistry({
            schemaVersion = 99,
            revision = 3,
            byID = {
                [settlementID] = {
                    id = "faction_wrong",
                    name = "Repaired",
                    archetypeID = "settler",
                    status = "active",
                    memberIDs = { ghost = true },
                },
            },
            byArchetype = { wrong = { ghost = true } },
        })
        local normalizedTwice =
            Types.NormalizeFactionRegistry(normalizedOnce)
        T.truthy(Types.AreEqual(normalizedOnce, normalizedTwice),
            "registry normalization idempotent")
        T.truthy(normalizedOnce.byArchetype.settler[settlementID],
            "archetype rebuilt")

        Factions.Registry.byID[settlementID].memberIDs = {
            ghost = true,
        }
        Factions.Registry.byArchetype = {}
        local orphan = newNPC("npc_orphan", "neutral")
        orphan.affiliation = Types.NormalizeAffiliation({
            factionID = "faction_missing",
            membershipStatus = "member",
            role = "civilian",
            rank = "member",
            joinedAt = 90,
        })
        local rebuildRevision = Factions.Registry.revision
        T.truthy(Factions.RebuildIndexes(), "index repair")
        T.equal(Factions.Registry.byID[settlementID]
            .memberIDs.ghost, nil, "ghost member removed")
        T.truthy(Factions.Registry.byArchetype.settler[
            settlementID], "archetype index repaired")
        T.equal(orphan.affiliation.factionID, nil,
            "missing faction reference cleared")
        T.equal(#orphan.affiliation.formerFactionIDs, 1,
            "missing faction reference quarantined in history")
        T.equal(Factions.Registry.revision, rebuildRevision,
            "repair does not revise")
        T.falsy(Factions.RebuildIndexes(),
            "correct index rebuild unchanged")

        -- 51-55. Mutations advance only faction/affiliation record domains.
        local beforeAffiliation = alice.affiliation.revision
        local beforePresence = alice.presenceRevision
        local beforeSocial = alice.social.revision
        resetDirty()
        T.truthy(Factions.SetNPCRank(alice.id, "officer"),
            "rank mutation")
        T.equal(alice.affiliation.revision,
            beforeAffiliation + 1, "affiliation revision")
        T.equal(alice.recordRevision,
            rejectedRecordRevision + 2,
            "record revision logical mutation")
        T.equal(alice.presenceRevision, beforePresence,
            "rank presence unchanged")
        T.equal(alice.social.revision, beforeSocial,
            "rank social unchanged")
        local unchangedRegistry = Factions.Registry.revision
        local unchangedRecord = alice.recordRevision
        T.falsy(Factions.SetNPCRank(alice.id, "officer"),
            "identical rank unchanged")
        T.equal(Factions.Registry.revision, unchangedRegistry,
            "identical rank registry revision")
        T.equal(alice.recordRevision, unchangedRecord,
            "identical rank record revision")

        -- Automatically founded player factions use the character surname, retain a
        -- flavor suffix, and keep the one-time naming prompt pending until confirmed.
        local automaticPlayerKey = "player:MorganAccount:char_default_name"
        local automaticPlayer = {
            getDisplayName = function() return "Alex Morgan" end,
            getDescriptor = function()
                return { getSurname = function() return "Morgan" end }
            end,
        }
        PNC.PlayerCharacters = {
            GetEntityKey = function() return automaticPlayerKey, "resolved" end,
        }
        local automaticOK, _, automaticFaction = Factions.EnsurePlayerFaction(
            automaticPlayer, { worldAgeHours = worldHour }
        )
        T.truthy(automaticOK, "automatic player faction creation")
        T.equal(automaticFaction.name, "Morgan Kin",
            "automatic faction surname and flavor")
        T.equal(automaticFaction.tags.factionNamePending, true,
            "automatic faction name pending")
        local renameOK, _, renamedFaction = Factions.SetPlayerFactionName(
            automaticPlayer, "Morgan Wardens"
        )
        T.truthy(renameOK, "player faction rename")
        T.equal(renamedFaction.name, "Morgan Wardens", "renamed faction")
        T.equal(renamedFaction.tags.factionNamePending, nil,
            "rename clears faction prompt")
        T.equal(renamedFaction.tags.factionNameConfirmed, true,
            "rename records faction name confirmation")
        local existingOK, _, existingFaction = Factions.EnsurePlayerFaction(
            automaticPlayer, { worldAgeHours = worldHour }
        )
        T.truthy(existingOK, "confirmed player faction remains available")
        T.equal(existingFaction.tags.factionNamePending, nil,
            "confirmed faction does not prompt again")

        -- Dismissing the first-faction prompt persists without requiring rename.
        local dismissPlayerKey = "player:Patrick:char_dismiss"
        local dismissPlayer = {
            getDisplayName = function() return "Taylor Reed" end,
            getDescriptor = function()
                return { getSurname = function() return "Reed" end }
            end,
        }
        PNC.PlayerCharacters = {
            GetEntityKey = function() return dismissPlayerKey, "resolved" end,
        }
        local dCreated, _, dFaction = Factions.EnsurePlayerFaction(
            dismissPlayer, { worldAgeHours = worldHour }
        )
        T.truthy(dCreated, "dismiss test faction created")
        T.equal(dFaction.tags.factionNamePending, true,
            "dismiss test faction starts pending")
        local dOK, dReason, dismissedFaction = Factions.DismissPlayerFactionNamePrompt(
            dismissPlayer
        )
        T.truthy(dOK, "dismiss player faction name prompt succeeds")
        T.equal(dReason, "dismissed", "dismiss reason")
        T.equal(dismissedFaction.tags.factionNamePending, nil,
            "dismiss clears factionNamePending")
        T.equal(dismissedFaction.tags.factionNamePromptDismissed, true,
            "dismiss records factionNamePromptDismissed")
        local dAgainOK, _, dAgainFaction = Factions.EnsurePlayerFaction(
            dismissPlayer, { worldAgeHours = worldHour }
        )
        T.truthy(dAgainOK, "dismissed faction remains available")
        T.equal(dAgainFaction.tags.factionNamePending, nil,
            "dismissed faction does not re-arm prompt")
        local dRenameOK, _, dRenamed = Factions.SetPlayerFactionName(
            dismissPlayer, "Reed Watch"
        )
        T.truthy(dRenameOK, "renaming a previously dismissed faction succeeds")
        T.equal(dRenamed.tags.factionNameConfirmed, true,
            "rename confirms dismissed faction")
        T.equal(dRenamed.tags.factionNamePromptDismissed, nil,
            "rename clears dismissed tag once confirmed")

        -- 56-60. Debug formatting/snapshots are primitive-only.
        local debugPlayerKey = "player:Patrick:char_debug"
        Factions.GetFactionForPlayerKey = function()
            return nil
        end
        PNC.PlayerCharacters = {
            GetEntityKey = function()
                return debugPlayerKey
            end,
        }
        PNC.Relationships = {
            Get = function(npcID, targetKey)
                if npcID == alice.id
                    and targetKey == debugPlayerKey
                then
                    return {
                        approval = 9,
                        respect = 6,
                        familiarity = 4,
                        state = "unknown",
                        previousState = "unknown",
                        revision = 2,
                        lastInteractionAt = 100,
                    }
                end
                return nil
            end,
        }
        alice.runtime = alice.runtime or {}
        alice.runtime.relationshipDebugChanges = {
            {
                sequence = 1,
                targetKey = debugPlayerKey,
                kind = "social_event",
                memoryType = "treated_wound",
                approvalDelta = 4,
                respectDelta = 2,
                familiarityDelta = 2,
                moraleDelta = 2,
                stateBefore = "unknown",
                stateAfter = "unknown",
            },
        }
        T.load(SERVER .. "Factions/PNC_FactionDebug.lua")
        T.truthy(string.find(
            PNC.FactionDebug.FormatList(),
            "Second Settlement",
            1, true
        ) ~= nil, "debug list formatting")
        T.truthy(string.find(
            PNC.FactionDebug.FormatFaction(traderID),
            "Knox Exchange",
            1, true
        ) ~= nil, "debug detail formatting")
        T.truthy(string.find(
            PNC.FactionDebug.FormatMembers(traderID),
            "npc_alice",
            1, true
        ) ~= nil, "debug member formatting")
        local debugSnapshot =
            PNC.FactionDebug.BuildSnapshot(
                traderID,
                alice.id,
                nil,
                {}
            )
        validatePersistedValue(debugSnapshot)
        T.equal(debugSnapshot.roster[1].inventory,
            nil, "debug excludes inventory")
        T.equal(
            #debugSnapshot.npcDiagnostics,
            #debugSnapshot.roster,
            "debug includes one primitive diagnostic per living NPC"
        )
        T.equal(
            debugSnapshot.npcDiagnostics[1].presenceRevision
                ~= nil,
            true,
            "debug diagnostic includes revision evidence"
        )
        local aliceDiagnostic
        for _, diagnostic in ipairs(
            debugSnapshot.npcDiagnostics
        ) do
            if diagnostic.npcID == alice.id then
                aliceDiagnostic = diagnostic
                break
            end
        end
        T.equal(aliceDiagnostic.relationship.approval, 9,
            "debug diagnostic includes player relationship")
        T.equal(
            aliceDiagnostic.relationshipChanges[1].memoryType,
            "treated_wound",
            "debug diagnostic includes relationship change type"
        )

        -- Guarded GUI diagnostics toggle changes runtime config only.
        PNC.FactionTelemetry = {
            BuildSnapshot = function()
                return {
                    enabled = PNC.Config.Factions
                        .EnableValidationTelemetry == true,
                    count = 0,
                    maximum = 512,
                    entries = {},
                }
            end,
        }
        PNC.Config.Factions.EnableValidationTelemetry = false
        local enabledDiagnostics =
            PNC.FactionDebug.PerformAction(nil, {
                factionAction = "telemetry_toggle",
                factionID = traderID,
                npcID = alice.id,
            })
        T.truthy(
            PNC.Config.Factions.EnableValidationTelemetry,
            "debug GUI enables runtime telemetry"
        )
        T.truthy(
            enabledDiagnostics.actionResult.ok,
            "enable telemetry action succeeds"
        )
        local disabledDiagnostics =
            PNC.FactionDebug.PerformAction(nil, {
                factionAction = "telemetry_toggle",
                factionID = traderID,
                npcID = alice.id,
            })
        T.falsy(
            PNC.Config.Factions.EnableValidationTelemetry,
            "debug GUI disables runtime telemetry"
        )
        T.equal(
            disabledDiagnostics.actionResult.reason,
            "telemetry_disabled",
            "disable telemetry result"
        )

        -- The compatibility registry remains serialization-safe and can be rebuilt
        -- from a detached snapshot without owning a legacy ModData save path.
        local factionSnapshot = Types.NormalizeFactionRegistry(
            PNC.Core.DeepCopy(Factions.Registry)
        )
        validatePersistedValue(factionSnapshot)
        Factions.Registry = Types.NewFactionRegistry()
        Factions.Loaded = false
        T.truthy(Factions.LoadRaw(factionSnapshot), "faction snapshot reload")
        T.truthy(Factions.Get(traderID) ~= nil,
            "faction compatibility view rebuilds")
        T.equal(Factions.GetNPCAffiliation(alice.id).factionID,
            traderID, "membership survives compatibility rebuild")
    end)

    T.test("group_item_share", function()
        -- Dynamic Group Item Sharing smoke test:
        -- Verifies need-driven teammate sharing, relationship/trait/kinship willingness,
        -- canonical inventory transfer, AnimationScenes + ActionProps hand visuals,
        -- kinship terms of address (Father -> "son"/"sweetheart", Child -> "Dad"),
        -- multi-turn convo beats, and bidirectional relationship improvement.
        T.addPackagePaths({ "PsychopatzCore", "ProjectHoomans" })

        -- uses shared kernel T

        local simNow = 100000
        local spoken = {}
        local scenesPlayed = {}
        local relEffects = {}
        local removedItems = {}
        local addedItems = {}

        local father = {
            id = "npc_father", name = "Rick", alive = true, presenceState = "live",
            isFemale = false, factionId = "fam_1",
            x = 10, y = 10, z = 0,
            needs = { hunger = 0.1, thirst = 0.1, fatigue = 0.1 },
            inventory = {
                items = {
                    { id = "item_beans_1", fullType = "Base.CannedBeans", displayName = "Canned Beans", isFood = true },
                },
            },
            social = {
                personality = { compassion = 0.85, materialism = 0.2, loyalty = 0.9 },
                relationships = {
                    ["npc:npc_son"] = { approval = 80, respect = 60, state = "family", bond = { kind = "child" } },
                    ["npc:npc_daughter"] = { approval = 85, respect = 60, state = "family", bond = { kind = "daughter" } },
                    ["npc:npc_rival"] = { approval = -50, respect = -30, state = "rival" },
                },
            },
            runtime = {},
        }

        local son = {
            id = "npc_son", name = "Carl", alive = true, presenceState = "live",
            isFemale = false, factionId = "fam_1",
            x = 12, y = 10, z = 0,
            needs = { hunger = 0.92, thirst = 0.1, fatigue = 0.1 },
            health = { state = "injured", body = { wholeBodyAilments = { starvation = { severity = 0.8 } } } },
            inventory = { items = {} },
            social = {
                relationships = {
                    ["npc:npc_father"] = { approval = 85, respect = 80, state = "family", bond = { kind = "father" } },
                },
            },
            runtime = {},
        }

        local daughter = {
            id = "npc_daughter", name = "Judith", alive = true, presenceState = "live",
            isFemale = true, factionId = "fam_1",
            x = 13, y = 10, z = 0,
            needs = { hunger = 0.1, thirst = 0.1, fatigue = 0.1 },
            inventory = { items = {} },
            social = {
                relationships = {
                    ["npc:npc_father"] = { approval = 90, respect = 85, state = "family", bond = { kind = "father" } },
                },
            },
            runtime = {},
        }

        local rival = {
            id = "npc_rival", name = "Shane", alive = true, presenceState = "live",
            isFemale = false, factionId = "fam_1",
            x = 14, y = 10, z = 0,
            needs = { hunger = 0.95, thirst = 0.1, fatigue = 0.1 },
            inventory = { items = {} },
            runtime = {},
        }

        local selfishPeer = {
            id = "npc_selfish", name = "Merle", alive = true, presenceState = "live",
            isFemale = false, factionId = "fam_1",
            social = { personality = { compassion = 0.1, materialism = 0.9, loyalty = 0.2 } },
            traits = { Selfish = true },
            needs = { hunger = 0.2 },
            runtime = {},
        }

        local generousPeer = {
            id = "npc_generous", name = "Glenn", alive = true, presenceState = "live",
            isFemale = false, factionId = "fam_1",
            social = { personality = { compassion = 0.9, materialism = 0.1, loyalty = 0.8 } },
            traits = { Generous = true },
            needs = { hunger = 0.2 },
            runtime = {},
        }

        local allRecords = { father, son, daughter, rival }

        _G.PNC = {
            Core = {
                Now = function() return simNow end,
                NowWorldAgeHours = function() return 24.0 end,
                ForEachPlayer = function(fn) fn({ getX = function() return 10 end, getY = function() return 10 end }) end,
            },
            Const = { PRESENCE_LIVE = "live" },
            SpatialIndex = {
                QueryNPCs = function() return allRecords end,
            },
            Registry = {
                Get = function(id)
                    for _, r in ipairs(allRecords) do
                        if tostring(r.id) == tostring(id) then return r end
                    end
                    return nil
                end,
                GetLiveZombie = function(id) return { id = id } end,
                ForEach = function(fn)
                    for _, r in ipairs(allRecords) do fn(r) end
                end,
            },
            Inventory = {
                EnsureRecordInventory = function(rec) return rec.inventory end,
                RemoveItems = function(rec, ids)
                    removedItems[#removedItems + 1] = { recId = rec.id, ids = ids }
                    for i = #rec.inventory.items, 1, -1 do
                        if rec.inventory.items[i].id == ids[1] then
                            table.remove(rec.inventory.items, i)
                        end
                    end
                    return true
                end,
                AddItemsAndSync = function(rec, _, specs)
                    addedItems[#addedItems + 1] = { recId = rec.id, fullType = specs[1].fullType }
                    rec.inventory.items[#rec.inventory.items + 1] = specs[1]
                    return true
                end,
            },
            AnimationScenes = {
                Request = function(rec, _, sceneId, opts)
                    scenesPlayed[#scenesPlayed + 1] = {
                        recId = rec.id,
                        sceneId = sceneId,
                        propPrimary = opts and opts.propPrimary or (rec.runtime and rec.runtime.sceneActionProps and rec.runtime.sceneActionProps.primary),
                    }
                    return true
                end,
            },
            Relationships = {
                ApplyConversationEffect = function(actorId, targetKey, eff)
                    relEffects[#relEffects + 1] = {
                        actorId = actorId,
                        targetKey = targetKey,
                        approval = eff.approval,
                        respect = eff.respect,
                        memoryType = eff.memoryType,
                    }
                    return true
                end,
            },
            ConvoEngine = {
                DialogueBeats = {},
                ConversationDirector = {
                    RegisterTopicAxis = function() return true end,
                },
                SpeechTransport = {
                    ResolveLine = function(speaker, spec)
                        return tostring(speaker.id) .. ":" .. tostring(spec.role)
                            .. ":addr=" .. tostring(spec.tokens["listener.name"])
                            .. ":giver=" .. tostring(spec.tokens["slot.giver_address"])
                            .. ":item=" .. tostring(spec.tokens["slot.item"]),
                            { poolID = spec.poolID }
                    end,
                    Deliver = function(_, _, opts)
                        spoken[#spoken + 1] = opts.text
                        return 1
                    end,
                },
            },
        }

        require "PNC/ConvoEngine/Beats/PNC_SemanticBeats_GroupItemShare"
        local Beats = PNC.ConvoEngine.DialogueBeats

        -- 1) Kinship pronoun & term-of-address resolution
        local fToSon, fToSonKind = Beats.ResolveKinshipAddress(father, son)
        T.equal(fToSon, "son", "father addresses male child as 'son'")
        T.equal(fToSonKind, "parent_to_child", "father -> son kinship role identified")

        local fToDaughter = Beats.ResolveKinshipAddress(father, daughter)
        T.equal(fToDaughter, "sweetheart", "father addresses female child as 'sweetheart'")

        local sonToFather, sToFKind = Beats.ResolveKinshipAddress(son, father)
        T.equal(sonToFather, "Dad", "son addresses male parent as 'Dad'")
        T.equal(sToFKind, "child_to_parent", "son -> father kinship role identified")

        -- 2) Willingness scoring (rival veto + trait scaling)
        local rivalProb = Beats.EvaluateShareWillingness(father, rival, "eat", "critical", 2)
        T.equal(rivalProb, 0.0, "rival/hostile teammate receives 0 share probability")

        local selfishProb = Beats.EvaluateShareWillingness(selfishPeer, son, "eat", "medium", 1)
        local generousProb = Beats.EvaluateShareWillingness(generousPeer, son, "eat", "medium", 1)
        T.truthy(generousProb > selfishProb + 0.4, "generous/compassionate peer is much more willing to share than selfish peer")

        -- 3) End-to-end group share: Father shares Canned Beans with starving Son
        local ok, res = Beats.CheckGroupItemShare(simNow, { force = true, forceRoll = 0.05 })
        T.equal(ok, true, "father shares food with starving son in same group")
        T.equal(res.donorId, "npc_father", "donor is father")
        T.equal(res.recipientId, "npc_son", "recipient is son")
        T.equal(res.donorAddress, "son", "father calls recipient 'son'")
        T.equal(res.recipAddress, "Dad", "son calls donor 'Dad'")

        -- Inventory transferred
        T.equal(#father.inventory.items, 0, "item removed from father inventory")
        T.equal(#son.inventory.items, 1, "item added to son inventory")
        T.equal(son.inventory.items[1].fullType, "Base.CannedBeans", "transferred exact item fullType")

        -- Handover animations + held-item props played on BOTH NPCs
        T.equal(#scenesPlayed, 2, "played give and receive handover scenes")
        T.equal(scenesPlayed[1].sceneId, "social.item_share_give", "donor plays social.item_share_give")
        T.equal(scenesPlayed[1].propPrimary, "Base.CannedBeans", "donor holds Base.CannedBeans in hand")
        T.equal(scenesPlayed[2].sceneId, "social.item_share_receive", "recipient plays social.item_share_receive")
        T.equal(scenesPlayed[2].propPrimary, "Base.CannedBeans", "recipient receives Base.CannedBeans in hand")

        -- Multi-turn convo beats delivered with kinship terms & item name
        T.equal(#spoken, 2, "delivered donor offer + recipient thanks turns")
        T.truthy(string.find(spoken[1], "npc_father:share_give_eat:addr=son:", 1, true) ~= nil, "father spoke share_give_eat calling Carl 'son'")
        T.truthy(string.find(spoken[2], "npc_son:share_thanks_eat:", 1, true) ~= nil and string.find(spoken[2], ":giver=Dad:", 1, true) ~= nil,
            "son spoke share_thanks_eat calling Rick 'Dad'")

        -- Bidirectional relationship improved
        T.equal(#relEffects, 2, "applied bidirectional relationship improvements")
        T.equal(relEffects[1].actorId, "npc_son", "son's relationship toward father improved")
        T.truthy(relEffects[1].approval >= 6 and relEffects[1].respect >= 4, "critical food share grants strong approval & respect gain")
        T.equal(relEffects[2].actorId, "npc_father", "father's relationship toward son also improved")

        -- 4) Provision integration: TryProvisionFromTeammate works for food rule & emits LogInfo
        local logs = {}
        PNC.Core.LogInfo = function(msg) logs[#logs + 1] = tostring(msg) end
        father.inventory.items[#father.inventory.items + 1] = {
            id = "item_apple_2", type = "Base.Apple", displayName = "Apple", isFood = true,
        }
        daughter.needs.hunger = 0.85
        local provOk, provRes = Beats.TryProvisionFromTeammate(daughter, "food", simNow + 20000, { forceRoll = 0.05 })
        T.equal(provOk, true, "TryProvisionFromTeammate fulfills food provision rule from father")
        T.equal(provRes.source, "provision", "share payload records source=provision")
        T.equal(provRes.donorAddress, "sweetheart", "father calls daughter 'sweetheart' during provision share")
        T.equal(provRes.recipAddress, "Dad", "daughter calls father 'Dad' during provision share")
        T.equal(#daughter.inventory.items, 1, "daughter received Base.Apple in canonical inventory")
        T.equal(daughter.inventory.items[1].type, "Base.Apple", "transferred item spec uses canonical .type field")
        T.truthy(#logs >= 1 and string.find(logs[#logs], "[Provision][ItemShare]", 1, true) ~= nil, "emits [Provision][ItemShare] info log")

        print("pnc_group_item_share_smoke: OK")
    end)

    T.test("husk_population_identity", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local store = {}
        local worldHours = 100

        PNC = {
            Core = {
                Now = function() return 1000 end,
                LogDebug = function() end,
                LogInfo = function() end,
                LogWarn = function() end,
                IsAuthority = function() return true end,
            },
            Const = {
                HUSK_LEDGER_MODDATA_KEY = "Test_HuskPopulationLedger",
                HUSK_LEDGER_LAYOUT_VERSION = 1,
                HUSK_LEDGER_MAX_ENTRIES = 8,
                HUSK_LEDGER_MAX_PER_RECORD = 2,
                HUSK_LEDGER_TTL_HOURS = 72,
                HUSK_LEDGER_MATCH_RADIUS = 2.0,
            },
        }

        ModData = {
            getOrCreate = function()
                return store
            end,
        }

        getGameTime = function()
            return {
                getWorldAgeHours = function()
                    return worldHours
                end,
            }
        end

        local function makeZombie(x, y, z, populationId)
            return {
                getX = function() return x end,
                getY = function() return y end,
                getZ = function() return z end,
                persistentId = populationId,
            }
        end

        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Presence/PNC_BodyLifecycle/PNC_BodyLifecycle_State.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Presence/PNC_BodyLifecycle/PNC_BodyLifecycle_HuskLedger.lua"
        )

        local Lifecycle = PNC.BodyLifecycle
        local record = {
            id = "npc_population_only",
            x = 100,
            y = 200,
            z = 0,
            runtime = {},
        }
        local lost = makeZombie(100.5, 200.5, 0, 901)
        local entry = Lifecycle.NoteLostBody(record, lost, "population_only_loss")

        T.truthy(entry, "population-only body loss was discarded")
        T.falsy(entry.outfitId, "population-only entry gained a weak outfit identity")
        T.equal(entry.populationId, "901", "population identity was not retained")

        local returned = makeZombie(9000, 9000, 0, 901)
        T.equal(
            Lifecycle.FindHuskEntry(returned),
            entry,
            "exact population identity did not match after movement"
        )
        T.truthy(
            Lifecycle.HuskLedgerMatchesEntry(returned, entry),
            "exact population identity failed revalidation"
        )
        T.falsy(
            Lifecycle.FindHuskEntry(makeZombie(9000, 9000, 0, 902)),
            "wrong population identity matched the husk entry"
        )

        worldHours = worldHours + 200
        Lifecycle.PumpHuskLedger(2000)
        T.equal(Lifecycle.HuskLedgerCount(), 0,
            "population-only husk entry did not expire normally")
    end)

    T.test("inventory_faction_dogtag", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = T.path(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Inventory/PNC_Inventory/Model/PNC_Inventory_Items/"
        )
        local inventory = { Internal = {} }
        local factions = {
            faction_1 = { id = "faction_1", name = "North Watch" },
            faction_2 = { id = "faction_2", name = "River Guard" },
        }
        local deltaCount = 0
        local generatedID = 0

        local function cloneState(value)
            local output = {}
            if type(value) ~= "table" then return output end
            for key, entry in pairs(value) do
                if key == "modData" and type(entry) == "table" then
                    output.modData = {}
                    for dataKey, dataValue in pairs(entry) do
                        output.modData[dataKey] = dataValue
                    end
                else
                    output[key] = entry
                end
            end
            return output
        end

        inventory.Internal.sanitizeItemState = cloneState
        inventory.Internal.normalizeString = function(value)
            if value == nil or tostring(value) == "" then return nil end
            return tostring(value)
        end
        inventory.Internal.findItemByTemplateKey = function(inv, templateKey)
            for _, item in pairs(inv and inv.items or {}) do
                if item and item.templateKey == templateKey then return item end
            end
            return nil
        end
        inventory.Internal.removeItemByID = function(inv, itemID)
            if not inv or not inv.items or not inv.items[itemID] then return false end
            inv.items[itemID] = nil
            for _, container in pairs(inv.containers or {}) do
                for index = #container.itemIDs, 1, -1 do
                    if container.itemIDs[index] == itemID then
                        table.remove(container.itemIDs, index)
                    end
                end
            end
            return true
        end
        inventory.EnsureRecordInventory = function(record)
            return record and record.inventory or nil
        end
        inventory.ApplyDelta = function(record, operations)
            local inv = record.inventory
            for _, operation in ipairs(operations) do
                if operation.op == "remove" then
                    inv.items[operation.itemID] = nil
                elseif operation.op == "add" then
                    local item = {}
                    for key, value in pairs(operation.item) do
                        item[key] = value
                    end
                    if not item.id then
                        generatedID = generatedID + 1
                        item.id = "generated_" .. generatedID
                    end
                    inv.items[item.id] = item
                else
                    return false, "unexpected_operation"
                end
            end
            deltaCount = deltaCount + 1
            return true, {}
        end

        PNC = {
            Inventory = inventory,
            Factions = {
                Get = function(id) return factions[tostring(id)] end,
            },
        }
        local Inventory = PNC.Inventory

        T.load(ROOT .. "PNC_Inventory_Items_Construction.lua")

        local record = {
            id = "npc_17",
            name = "Ash Marlowe",
            affiliation = { factionID = "faction_1" },
            inventory = {
                items = {
                    card_1 = {
                        id = "card_1",
                        type = "Base.IDcard",
                        templateKey = "tmpl:identity_card:0",
                        customName = "ID Card: Ash Marlowe",
                        identityNPCId = "npc_17",
                        identityNPCName = "Ash Marlowe",
                        interactionLocked = true,
                        interactionLockReason = "identity_card",
                    },
                    foreign_card = {
                        id = "foreign_card",
                        type = "Base.IDcard",
                        customName = "ID Card: Tawanda Tang",
                    },
                },
                containers = { root = { itemIDs = { "card_1", "foreign_card" } } },
                worn = {},
                attached = {},
                equipped = {},
            },
        }

        local tag, changed, reason = Inventory.RefreshFactionDogTag(record)
        T.truthy(changed, "faction membership changes virtual dogtag metadata")
        T.equal(reason, "metadata_only", "first dogtag refresh result")
        T.equal(tag, nil, "live dogtag has no physical inventory item")
        local virtualTag = record.runtime.virtualFactionDogTagMetadata
        T.equal(virtualTag.PNC_FactionDogTagFactionName, "North Watch",
            "virtual dogtag metadata stores the faction name")
        T.equal(virtualTag.PNC_FactionDogTagFactionId, "faction_1",
            "virtual dogtag metadata stores the stable faction ID")
        T.equal(virtualTag.PNC_FactionDogTagNPCId, "npc_17",
            "virtual dogtag metadata binds it to the NPC")
        T.equal(deltaCount, 0, "virtual dogtag refresh writes no inventory delta")

        local unchangedTag, unchanged, unchangedReason =
            Inventory.RefreshFactionDogTag(record)
        T.equal(unchanged, false, "unchanged metadata does not write another delta")
        T.equal(unchangedReason, "unchanged", "idempotent refresh result")
        T.equal(unchangedTag, nil, "idempotent refresh keeps the live item virtual")
        T.equal(deltaCount, 0, "idempotent refresh does not bump inventory again")

        factions.faction_1.name = "North Watch Reformed"
        tag, changed = Inventory.RefreshFactionDogTag(record)
        T.truthy(changed, "faction rename updates virtual dogtag metadata")
        T.equal(tag, nil, "faction rename does not materialize a live dogtag")
        T.equal(record.runtime.virtualFactionDogTagMetadata.PNC_FactionDogTagFactionName,
            "North Watch Reformed", "metadata is updated to the renamed faction")

        record.affiliation.factionID = "faction_2"
        tag, changed = Inventory.RefreshFactionDogTag(record)
        T.truthy(changed, "recruitment transfer updates virtual dogtag metadata")
        T.equal(tag, nil, "transfer does not materialize a live dogtag")
        T.equal(record.runtime.virtualFactionDogTagMetadata.PNC_FactionDogTagFactionId, "faction_2",
            "transfer changes the stable faction ID")
        T.equal(record.runtime.virtualFactionDogTagMetadata.PNC_FactionDogTagFactionName, "River Guard",
            "transfer changes the faction name")
        T.equal(deltaCount, 0, "faction metadata changes write no inventory delta")

        record.name = "Ash Marlowe Recruited"
        local card, cardChanged = Inventory.Internal.ensureIdentityCard(
            record,
            record.inventory
        )
        T.truthy(cardChanged, "identity card is refreshed after a rename")
        T.equal(card.customName, "ID Card: Ash Marlowe Recruited",
            "renamed NPC is shown on their ID card")
        T.equal(card.identityNPCName, "Ash Marlowe Recruited",
            "ID card name metadata follows the NPC")
        T.equal(record.inventory.items.foreign_card, nil,
            "foreign named identity cards are removed during canonical repair")

        Inventory.EnsureRecordInventory = function(record)
            if not record.inventory then
                local faction = factions[record.affiliation.factionID]
                local metadata = {
                    PNC_FactionDogTag = true,
                    PNC_FactionDogTagVersion = 1,
                    PNC_FactionDogTagNPCId = record.id,
                    PNC_FactionDogTagFactionId = faction.id,
                    PNC_FactionDogTagFactionName = faction.name,
                }
                record.inventory = {
                    items = {
                        generated_tag = {
                            id = "generated_tag",
                            type = "Base.Necklace_DogTag",
                            templateKey = "tmpl:faction_dogtag:0",
                            customName = "Dog Tags: " .. faction.name,
                            interactionLocked = true,
                            interactionLockReason = "faction_dogtag",
                            itemState = { modData = metadata },
                        },
                    },
                }
            end
            return record.inventory
        end
        local generatedRecord = {
            id = "npc_template_generated",
            affiliation = { factionID = "faction_1" },
        }
        local generatedTag, generatedChanged, generatedReason =
            Inventory.RefreshFactionDogTag(generatedRecord)
        T.truthy(generatedChanged,
            "newly hydrated faction metadata triggers the caller's broadcast")
        T.equal(generatedReason, "metadata_only", "template-generated metadata refresh result")
        T.equal(generatedTag, nil,
            "template-generated metadata does not create a physical dogtag")
        T.equal(deltaCount, 0,
            "template-generated metadata does not write an inventory delta")
    end)

    T.test("mobile_group", function()
        -- uses shared kernel T
        local SHARED =
            T.path("ProjectHoomans", "shared", "PNC/Core/")
        local SERVER =
            T.path("ProjectHoomans", "server", "PNC/")

        local function tableCount(value)
            local count = 0
            for _, _ in pairs(value or {}) do count = count + 1 end
            return count
        end

        local function deepEqual(left, right)
            if type(left) ~= type(right) then return false end
            if type(left) ~= "table" then return left == right end
            for key, value in pairs(left) do
                if not deepEqual(value, right[key]) then return false end
            end
            for key, _ in pairs(right) do
                if left[key] == nil then return false end
            end
            return true
        end

        local worldHour = 100
        local globalData = {}
        local sequence = 0

        function isClient() return false end
        function isServer() return true end
        function getTimeInMillis() return worldHour * 3600000 end
        function getGameTime()
            return {
                getWorldAgeHours = function() return worldHour end,
            }
        end

        Events = {
            OnInitGlobalModData = { Add = function() end },
            OnSave = { Add = function() end },
        }
        ModData = {
            getOrCreate = function(key)
                globalData[key] = globalData[key] or {}
                return globalData[key]
            end,
        }

        PNC = {}
        T.load(SHARED .. "Base/PNC_Core.lua")
        T.load(SHARED .. "Base/PNC_Constants.lua")
        T.load(SHARED .. "Relationships/PNC_EntityRef.lua")
        T.load(SHARED .. "Factions/PNC_FactionConstants.lua")
        T.load(SHARED .. "Factions/PNC_FactionArchetypes.lua")
        T.load(SHARED .. "Factions/PNC_FactionNameGenerator.lua")
        require "PsychopatzCore/Actors/PsychopatzFactionBanners"
        T.load(SHARED .. "Factions/PNC_FactionDiplomacyMath.lua")
        T.load(SHARED .. "Factions/PNC_FactionIncidentDefinitions.lua")
        T.load(SHARED .. "Communities/PNC_CommunityConstants.lua")
        T.load(SHARED .. "Communities/PNC_CommunityProfiles.lua")
        T.load(SHARED .. "Communities/PNC_CommunityMath.lua")
        T.load(SHARED .. "Communities/PNC_CommunityTypes.lua")
        T.load(SHARED .. "Factions/PNC_FactionTypes.lua")

        PNC.Registry = { Data = {} }
        function PNC.Registry.Get(id) return PNC.Registry.Data[tostring(id)] end
        function PNC.Registry.GetLiveZombie(_id) return nil end
        function PNC.Registry.EnsureLoaded() return true end
        function PNC.Registry.MarkDirty(record, _domain)
            record.recordRevision = (tonumber(record.recordRevision) or 0) + 1
            return true
        end

        PNC.OrderSystem = {
            SetOrder = function(record, order)
                record.orderSpec = PNC.Core.DeepCopy(order)
            end,
        }
        PNC.Network = { BroadcastRecord = function() end }
        PNC.Presence = {
            Abstract = function(record)
                record.presenceState = "abstract"
                return true
            end,
        }
        PNC.API = {}
        function PNC.API.Spawn(spec, _prepare)
            sequence = sequence + 1
            local id = "npc_mobile_" .. tostring(sequence)
            local record = {
                id = id,
                alive = true,
                faction = spec.faction,
                x = spec.x,
                y = spec.y,
                z = spec.z,
                anchorX = spec.anchorX,
                anchorY = spec.anchorY,
                anchorZ = spec.anchorZ,
                presenceState = "abstract",
                presenceRevision = 0,
                recordRevision = 0,
                affiliation = PNC.FactionTypes.NewAffiliation(),
                runtime = {},
                orderSpec = PNC.Core.DeepCopy(spec.orderSpec),
            }
            PNC.Registry.Data[id] = record
            local added = PNC.Factions.AddNPC(
                spec.factionID,
                id,
                {
                    membershipStatus = spec.membershipStatus,
                    role = spec.factionRole,
                    joinedAt = spec.factionJoinedAt,
                }
            )
            if not added then
                PNC.Registry.Data[id] = nil
                return nil
            end
            return record
        end
        function PNC.API.Despawn(id, _options)
            PNC.Registry.Data[id] = nil
            return true
        end

        T.load(SERVER .. "Factions/PNC_FactionService.lua")
        T.load(SERVER .. "Communities/PNC_CommunitySiteResolver.lua")

        local siteOne = T.truthy(PNC.CommunityTypes.NormalizeSite({
            id = "community_site_building_a",
            kind = "building",
            home = { x = 100, y = 200, z = 0, radius = 10 },
            bounds = {
                minX = 92, minY = 192, maxX = 108, maxY = 208,
                minZ = 0, maxZ = 0,
            },
        }, "community_site_building_a"))
        local siteTwo = T.truthy(PNC.CommunityTypes.NormalizeSite({
            id = "community_site_building_b",
            kind = "building",
            home = { x = 500, y = 700, z = 0, radius = 10 },
            bounds = {
                minX = 492, minY = 692, maxX = 508, maxY = 708,
                minZ = 0, maxZ = 0,
            },
        }, "community_site_building_b"))
        PNC.CommunitySiteResolver.FindRandomHouse = function(options)
            if (tonumber(options and options.randomIndex) or 0) >= 2 then
                return PNC.Core.DeepCopy(siteTwo), "deterministic_second_house"
            end
            return PNC.Core.DeepCopy(siteOne), "deterministic_first_house"
        end
        PNC.CommunitySiteResolver.FindSpawnPoints = function(site, count)
            local points = {}
            for index = 1, count do
                points[index] = {
                    x = site.home.x + index,
                    y = site.home.y,
                    z = site.home.z,
                }
            end
            return points
        end
        PNC.CommunitySiteResolver.IsSiteLoaded = function() return false end

        T.load(SERVER .. "Communities/PNC_CommunityDirector.lua")
        T.load(SERVER .. "Director/PNC_MobileGroupDirector.lua")
        PNC.Factions.Load()

        PNC.Factions.IDGenerator = function() return "faction_mobile_looters" end
        local ok, _, faction = PNC.Factions.Create({
            name = "Mobile Looters",
            archetypeID = "looter",
            createdAt = worldHour,
        })
        T.truthy(ok, "mobile looter faction created")

        local generated
        ok, _, generated = PNC.MobileGroupDirector.GenerateForFaction(
            faction.id,
            {
                groupSize = 3,
                presenceMode = "abstract",
                worldAgeHours = worldHour,
                mobilePathMode = "random",
            }
        )
        T.truthy(ok, "mobile looter group generated")
        T.equal(generated.createdCount, 3, "mobile group population")
        T.equal(generated.siteID, siteOne.id, "initial random staging house")
        T.equal(PNC.Factions.Get(faction.id).mobile.pathMode, "random",
            "persistent random path mode")
        T.equal(tableCount(PNC.Factions.Get(faction.id).memberIDs), 3,
            "members belong to faction only")
        for _, npcID in ipairs(generated.npcIDs) do
            local record = PNC.Registry.Get(npcID)
            T.equal(record.affiliation.communityID, nil,
                "mobile member has no community affiliation")
            T.equal(record.orderSpec.kind, PNC.Const.ORDER_HOSTILE_ROAM,
                "random looter group roams rather than making a settlement")
        end

        local communityOK, communityReason =
            PNC.CommunityDirector.GenerateForFaction(faction.id, {})
        T.equal(communityOK, false, "mobile faction cannot create a community")
        T.equal(communityReason, "mobile_faction_cannot_create_community",
            "community rejection is explicit")

        local changed = PNC.MobileGroupDirector.SetPathMode(
            faction.id, "player"
        )
        T.truthy(changed, "debug path mode changes mobile group")
        T.equal(PNC.Factions.Get(faction.id).mobile.pathMode, "player",
            "player path mode is persisted")

        local firstMember = PNC.Registry.Get(generated.npcIDs[1])
        firstMember.presenceState = "live"
        local moved, moveReason = PNC.MobileGroupDirector.RelocateFaction(
            faction.id, worldHour + 24, true
        )
        T.equal(moved, false, "live mobile group does not relocate")
        T.equal(moveReason, "mobile_group_live",
            "relocation waits for abstract group")
        firstMember.presenceState = "abstract"

        worldHour = worldHour + 24
        moved, _, generated = PNC.MobileGroupDirector.RelocateFaction(
            faction.id, worldHour, true
        )
        T.truthy(moved, "abstract mobile group relocates")
        T.equal(generated.site.id, siteTwo.id, "group moves to next building")
        T.equal(generated.relocationCount, 1, "relocation count increments")
        T.equal(generated.nextMoveAt, worldHour + 24,
            "relocation schedules next abstract move")
        for npcID, _ in pairs(PNC.Factions.Get(faction.id).memberIDs) do
            local record = PNC.Registry.Get(npcID)
            T.equal(record.anchorX, siteTwo.home.x,
                "member anchor updates with mobile staging site")
            T.equal(record.orderSpec.kind, PNC.Const.ORDER_HOSTILE_HUNT,
                "player mode looters hunt toward players")
        end

        local normalized = PNC.FactionTypes.NormalizeFaction(
            PNC.Factions.Get(faction.id), faction.id
        )
        T.equal(normalized.mobile.site.id, siteTwo.id,
            "mobile persistence normalizes staging site")
        T.equal(normalized.mobile.activity,
            PNC.FactionConstants.MOBILE_ACTIVITY_STREET_ROAMING,
            "mobile groups begin in the street-roaming activity")
        T.equal(deepEqual(
            normalized,
            PNC.FactionTypes.NormalizeFaction(normalized, faction.id)
        ), true, "mobile normalization is idempotent")

        PNC.Factions.IDGenerator = function() return "faction_trading_caravan" end
        T.truthy(PNC.FactionArchetypes.Register("fixture:commercial_mobile", {
            label = "Trading Caravan",
            description = "Provider-neutral non-hostile mobile fixture.",
            allowedRoles = { leader = true, guard = true, scavenger = true },
            defaultRole = "guard",
            policyDefaults = { outsiderPolicy = "commercial" },
            capabilities = { commercial = true },
            mobile = {
                enabled = true,
                roleOrder = { "leader", "guard", "scavenger" },
                npcArchetype = "General",
                hostile = false,
            },
        }), "registered commercial mobile fixture")
        local caravanOK, _, caravan = PNC.Factions.Create({
            name = "Frontier Trading Caravan",
            archetypeID = "fixture:commercial_mobile",
            createdAt = worldHour,
        })
        T.truthy(caravanOK, "trading caravan faction created")
        local caravanGenerated
        caravanOK, _, caravanGenerated =
            PNC.MobileGroupDirector.GenerateForFaction(
                caravan.id,
                {
                    groupSize = 3,
                    presenceMode = "abstract",
                    worldAgeHours = worldHour,
                    mobilePathMode = "random",
                }
            )
        T.truthy(caravanOK, "trading caravan group generated")
        T.equal(caravanGenerated.createdCount, 3,
            "trading caravan population")
        T.equal(PNC.Factions.Get(caravan.id).mobile.active, true,
            "trading caravan is mobile")
        for _, npcID in ipairs(caravanGenerated.npcIDs) do
            local record = PNC.Registry.Get(npcID)
            T.equal(record.affiliation.communityID, nil,
                "trading caravan member has no settlement affiliation")
            T.equal(record.orderSpec.kind, PNC.Const.ORDER_ROAM,
                "commercial mobile group roams across the map without hostility")
        end

        T.truthy(PNC.FactionArchetypes.Register("fixture:expansion_mobile", {
            label = "Expansion Mobile Group",
            description = "Test-only expansion materialization profile.",
            allowedRoles = {
                leader = true,
                guard = true,
                scavenger = true,
            },
            defaultRole = "guard",
            policyDefaults = {
                aggression = 0.35,
                retaliation = 0.45,
                caution = 0.55,
                hospitality = 0.40,
                opportunism = 0.35,
                outsiderPolicy = "neutral",
                warThreshold = 72,
                peaceThreshold = 25,
            },
            mobile = {
                enabled = true,
                roleOrder = { "leader", "guard", "scavenger" },
                npcArchetype = "General",
                hostile = false,
            },
        }), "registered expansion-shaped materializer profile")
        PNC.Factions.IDGenerator = function()
            return "faction_fixture_expansion_mobile"
        end
        local expansionOK, _, expansionFaction = PNC.Factions.Create({
            name = "Expansion Mobile Fixture",
            archetypeID = "fixture:expansion_mobile",
            createdAt = worldHour,
        })
        T.truthy(expansionOK, "expansion-shaped faction created")
        local expansionGenerated
        expansionOK, _, expansionGenerated =
            PNC.MobileGroupDirector.GenerateForFaction(
                expansionFaction.id,
                {
                    groupSize = 2,
                    presenceMode = "abstract",
                    worldAgeHours = worldHour,
                    mobilePathMode = "random",
                }
            )
        T.truthy(expansionOK, "registered expansion profile materialized")
        T.equal(expansionGenerated.createdCount, 2,
            "registered expansion population")
        T.equal(PNC.Factions.Get(expansionFaction.id).mobile.active, true,
            "registered expansion became a mobile faction")
        for _, npcID in ipairs(expansionGenerated.npcIDs) do
            local record = PNC.Registry.Get(npcID)
            T.equal(record.orderSpec.kind, PNC.Const.ORDER_ROAM,
                "registered expansion uses generic mobile roaming")
        end

        local caravanPathChanged = PNC.MobileGroupDirector.SetPathMode(
            caravan.id, "player"
        )
        T.truthy(caravanPathChanged, "trading caravan enters player path mode")
        local caravanMember = PNC.Registry.Get(caravanGenerated.npcIDs[1])
        local enteredArea, areaReason =
            PNC.MobileGroupDirectorInternal.EnterPlayerRoamArea(
                caravanMember,
                {
                    x = caravanMember.x,
                    y = caravanMember.y,
                    z = caravanMember.z,
                },
                worldHour
            )
        T.truthy(enteredArea, areaReason)
        local caravanMobile = PNC.Factions.Get(caravan.id).mobile
        T.equal(caravanMobile.playerRoam.phase, "area",
            "visible player arrival enters persistent area phase")
        T.equal(caravanMobile.playerRoam.untilAt, worldHour + 24,
            "area phase uses a 24-hour world-age timer")
        T.equal(caravanMobile.controlMode, "ambient",
            "area phase leaves strategic player control")
        for _, npcID in ipairs(caravanGenerated.npcIDs) do
            local record = PNC.Registry.Get(npcID)
            T.equal(record.orderSpec.roamMode, PNC.Const.ROAM_MODE_AREA,
                "all mobile members receive the area-roam order")
        end

        worldHour = worldHour + 26
        local expired, expireReason =
            PNC.MobileGroupDirectorInternal.ExpirePlayerRoamArea(
                PNC.Factions.Get(caravan.id),
                worldHour
            )
        T.truthy(expired, expireReason)
        caravanMobile = PNC.Factions.Get(caravan.id).mobile
        T.equal(caravanMobile.playerRoam.phase, "street_pool",
            "area phase expires into the street pool")

        PNC.MobileGroupDirector.DailyDepartureRoll = function() return 0 end
        local startedAgain, rollReason =
            PNC.MobileGroupDirectorInternal.RollPlayerRoam(
                PNC.Factions.Get(caravan.id),
                worldHour
            )
        T.truthy(startedAgain, rollReason)
        caravanMobile = PNC.Factions.Get(caravan.id).mobile
        T.equal(caravanMobile.playerRoam.phase, "approach",
            "successful daily roll starts a new player approach")
        T.equal(caravanMobile.controlMode, "strategic",
            "new approach restores strategic player control")
        for _, npcID in ipairs(caravanGenerated.npcIDs) do
            local record = PNC.Registry.Get(npcID)
            T.equal(record.orderSpec.roamMode, PNC.Const.ROAM_MODE_PLAYER,
                "new approach restores player-roam orders")
        end
        PNC.MobileGroupDirector.DailyDepartureRoll = nil

        T.load(SERVER .. "Factions/PNC_FactionDebug.lua")
        local debugSnapshot = PNC.FactionDebug.BuildSnapshot(
            caravan.id,
            nil,
            nil,
            nil,
            nil
        )
        local labels = {}
        for _, summary in ipairs(debugSnapshot.factions) do
            labels[summary.id] = summary.archetypeLabel
        end
        T.equal(labels[faction.id], "Mobile Looter Group",
            "inspector distinguishes mobile looters from settlements")
        T.equal(labels[caravan.id], "Trading Caravan",
            "inspector identifies traders as mobile caravans")

        PNC.Factions.IDGenerator = function() return "faction_debug_mobile" end
        PNC.MobileGroupDirectorInternal.FindRoadTarget = function()
            return {
                kind = "nav",
                x = 650, y = 750, z = 0, radius = 20,
                bounds = { minX = 640, minY = 740, maxX = 660, maxY = 760 },
            }, "debug_test_nav"
        end
        local spawned = PNC.FactionDebug.PerformAction(nil, {
            factionAction = "create_mobile_road_group",
            archetypeID = "looter",
            groupSize = 2,
            presenceMode = "abstract",
        })
        T.truthy(spawned.actionResult.ok,
            "debug inspector can spawn a road mobile group")
        T.equal(spawned.selectedFaction.mobile.debugState, "road_roaming",
            "spawned debug group enters the road lobby")
    end)

    T.test("mobile_group_track_model_core", function()
        -- uses shared kernel T
        PNC = {}
        local Model = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/UI/Mobile/PNC_MobileGroupTrackModel.lua"
        )
        local Journey = require
            "PsychopatzCore/World/SurvivorWorld/Traversal/PsychopatzSurvivorWorldGroupJourney"

        local journey = assert(Journey.New(
            "agroup_track_core",
            {
                origin = { x = 0, y = 0, z = 0 },
                destination = { x = 100, y = 100, z = 0 },
                route = {
                    { x = 0, y = 0, z = 0 },
                    { x = 0, y = 100, z = 0 },
                    { x = 100, y = 100, z = 0 },
                },
                speed = 20,
                startAt = 10,
            },
            10
        ))

        local group = {
            id = "agroup_track_core",
            state = "TRAVELING",
            mobile = { presence = "abstract" },
            journey = journey,
            location = { x = 0, y = 0, z = 0 },
            targetLocation = { x = 100, y = 100, z = 0 },
        }

        T.truthy(Model.ShouldTrack(group),
            "Core journey should be eligible for tracking")
        local track = Model.Begin(group, 10)
        T.truthy(track and track.coreJourney,
            "track should retain normalized Core journey")

        local firstLeg = assert(Model.Position(track, 12.5))
        T.near(firstLeg.x, 0, 0.0001,
            "Core route projection must follow first route segment")
        T.near(firstLeg.y, 50, 0.0001,
            "Core route first-leg y")
        T.near(firstLeg.progress, 0.25, 0.0001,
            "Core route first-leg progress")

        local corner = assert(Model.Position(track, 15))
        T.near(corner.x, 0, 0.0001, "route corner x")
        T.near(corner.y, 100, 0.0001, "route corner y")
        T.near(corner.progress, 0.5, 0.0001,
            "route corner progress")

        local secondLeg = assert(Model.Position(track, 17.5))
        T.near(secondLeg.x, 50, 0.0001,
            "Core route projection must follow second route segment")
        T.near(secondLeg.y, 100, 0.0001,
            "Core route second-leg y")
        T.near(secondLeg.progress, 0.75, 0.0001,
            "Core route second-leg progress")

        local arrived = assert(Model.Position(track, 20))
        T.near(arrived.x, 100, 0.0001, "Core route arrival x")
        T.near(arrived.y, 100, 0.0001, "Core route arrival y")
        T.near(arrived.progress, 1, 0.0001,
            "Core route arrival progress")

        T.falsy(Model.ShouldTrack({
            id = group.id,
            state = "TRAVELING",
            mobile = { presence = "live" },
            journey = journey,
        }), "live group must still defer to physical authority")
    end)

    T.test("mobile_group_track_model", function()
        -- uses shared kernel T
        local FILE = T.path("ProjectHoomans", "shared",
            "PNC/UI/Mobile/PNC_MobileGroupTrackModel.lua")

        PNC = {}
        local Model = T.load(FILE)

        -- Marks a field as absent, since a pairs() override cannot set nil.
        local ABSENT = {}
        local function traveling(overrides)
            local group = {
                id = "agroup_track",
                state = "TRAVELING",
                groupStateStartedAt = 100,
                groupStateEndsAt = 110,
                location = { x = 0, y = 0, z = 0 },
                targetLocation = { x = 100, y = 200, z = 0 },
                mobile = { presence = "abstract" },
            }
            for key, value in pairs(overrides or {}) do
                group[key] = value == ABSENT and nil or value
            end
            return group
        end

        -- Eligibility ---------------------------------------------------------------

        T.falsy(Model.ShouldTrack(nil), "nil group must not track")
        T.falsy(Model.ShouldTrack({ state = "TRAVELING" }),
            "group without endpoints must not track")
        T.falsy(Model.ShouldTrack(traveling({ state = "IDLE" })),
            "non-traveling group must not track")
        T.falsy(Model.ShouldTrack(traveling({ mobile = { presence = "live" } })),
            "live groups are authoritative elsewhere and must not be interpolated")
        T.falsy(Model.ShouldTrack(traveling({ targetLocation = ABSENT })),
            "missing target must not track")
        T.truthy(Model.ShouldTrack(traveling()),
            "abstract traveling group should track")

        -- Degenerate / malformed spans ----------------------------------------------

        T.falsy(Model.Begin(traveling({ groupStateEndsAt = 100 }), 100),
            "zero-length span must not produce a track")
        T.falsy(Model.Begin(traveling({ groupStateEndsAt = 90 }), 100),
            "inverted span must not produce a track")
        T.falsy(Model.Begin(traveling({ groupStateStartedAt = ABSENT }), 100),
            "missing start must not produce a track")
        T.falsy(Model.Begin(traveling({
            location = { x = "nan", y = 0 },
        }), 100), "non-finite origin must not produce a track")

        -- Position is clamped and monotonic -----------------------------------------

        -- Confirmed for the whole leg, so the marker is free to glide end to end.
        local track = Model.Begin(traveling(), 110)
        T.truthy(track, "track was not built")
        T.near(track.fromX, 0, 1e-9, "track origin x")
        T.near(track.toX, 100, 1e-9, "track target x")
        T.near(track.receivedAt, 110, 1e-9, "receive stamp should be the build hour")

        local atStart = Model.Position(track, 100)
        T.near(atStart.x, 0, 1e-9, "marker must begin at the origin")
        T.near(atStart.y, 0, 1e-9, "marker must begin at the origin")
        T.near(atStart.progress, 0, 1e-9, "progress at start")

        local mid = Model.Position(track, 105)
        T.near(mid.x, 50, 1e-9, "mid-leg x should be eased midpoint")
        T.near(mid.progress, 0.5, 1e-9, "ease must be symmetric at mid-leg")

        local atEnd = Model.Position(track, 110)
        T.near(atEnd.x, 100, 1e-9, "marker must finish at the target")
        T.near(atEnd.y, 200, 1e-9, "marker must finish at the target")
        T.near(atEnd.progress, 1, 1e-9, "progress at end")

        local past = Model.Position(track, 999)
        T.near(past.progress, 1, 1e-9, "past the span must stay clamped at target")
        local before = Model.Position(track, -50)
        T.near(before.progress, 0, 1e-9, "before the span must stay clamped at origin")

        -- Monotonic walk: never step backwards and never overshoot.
        local previous = -1
        for hour = 100, 110 do
            local point = Model.Position(track, hour)
            T.truthy(point.progress >= previous,
                "progress must not regress at hour " .. tostring(hour))
            T.truthy(point.progress >= 0 and point.progress <= 1,
                "progress must stay in range at hour " .. tostring(hour))
            previous = point.progress
        end

        -- Receive clamp: a leg confirmed only up to hour 102 must not glide further
        -- even though real time has moved on, or the marker would snap backwards when
        -- the next snapshot arrives.
        local clamped = Model.Begin(traveling(), 102)
        local frozen = Model.Position(clamped, 110)
        T.near(frozen.progress, Model.Ease(0.2), 1e-9,
            "position must not run ahead of the last confirmed observation")
        T.near(frozen.x, 100 * Model.Ease(0.2), 1e-9,
            "clamped marker x must match the confirmed fraction")
        T.near(Model.Position(clamped, 120).progress, Model.Ease(0.2), 1e-9,
            "receive clamp must hold for any later hour")
        -- And the clamp must still be monotonic with respect to the confirmed hour.
        T.truthy(Model.Position(clamped, 101).progress
            < Model.Position(clamped, 102).progress,
            "clamped track must still advance within the confirmed window")

        -- Table reuse ---------------------------------------------------------------

        local scratch = { x = -1, y = -1, progress = -1 }
        local reused = Model.Position(track, 105, scratch)
        T.truthy(reused == scratch, "Position must write into the supplied table")
        T.near(scratch.x, 50, 1e-9, "supplied table should receive the projection")

        local existing = {}
        T.truthy(Model.Begin(traveling(), 100, existing) == existing,
            "Begin must reuse the supplied track table")
    end)

    T.test("multiparty_group_floor", function()
        -- Smoke test for multi-party GroupAddressing, shared GroupFloor, responder bidding,
        -- 1-hop NPC-to-NPC interjections, and group.interjection .convo realization.
        -- uses shared kernel T
        T.addPackagePaths()

        local Addressing = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticGroupAddressing"
        require "PNC/ConvoEngine/PatienceTracker"
        require "PNC/ConvoEngine/TokenFormatter"
        require "PNC/ConvoEngine/Lexicon"
        require "PNC/ConvoEngine/Dialogue/ResponseCatalog"
        require("tests.dialogue_test_loader").loadAll()
        local GroupFloor = require "PNC/ConvoEngine/GroupFloor"

        local Catalog = PNC.ConvoEngine.ResponseCatalog
        local Lex = PNC.ConvoEngine.Lexicon

        local participants = {
            { id = "npc_marcus", name = "Marcus Hale", isFemale = false, orderKind = "follow", socialStyle = "aggressive" },
            { id = "npc_sarah", name = "Sarah Lin", isFemale = true, orderKind = "none", socialStyle = "friendly" },
            { id = "npc_cole", name = "Cole Mercer", isFemale = false, orderKind = "none", socialStyle = "neutral" },
        }

        -- 1. Vocative addressing targets only Marcus and strips the vocative cleanly
        local voc = Addressing.Resolve("Hey Marcus, stay here", participants)
        T.equal(voc.scope, "single", "vocative sets single scope")
        T.equal(voc.vocative, true, "vocative flag set")
        T.equal(voc.targetID, "npc_marcus", "vocative targets Marcus")
        T.equal(voc.cleanedText, "stay here", "vocative stripped cleanly")

        -- 2. Group broadcast ("everyone follow me") sets group scope and strips prefix
        local bc = Addressing.Resolve("everyone, follow me", participants)
        T.equal(bc.scope, "group", "broadcast sets group scope")
        T.equal(bc.broadcast, true, "broadcast flag set")
        T.equal(bc.cleanedText, "follow me", "broadcast prefix stripped cleanly")

        -- 3. Responder bidding on broadcast FOLLOW:
        --    - non-following companions execute (Sarah & Cole, NOT Marcus who is already following)
        --    - Sarah speaks primary, Cole chimes in (no 3-way bubble spam)
        GroupFloor.Reset()
        local res = GroupFloor.SelectResponders("grp_1", participants, {
            action = "FOLLOW",
            intent = "REQUEST",
            addressing = bc,
        })
        T.equal(res.scope, "group", "responder scope is group")
        T.equal(res.primaryID, "npc_sarah", "non-following friendly NPC bids highest as primary")
        T.equal(#res.executors, 2, "only non-following companions execute FOLLOW")
        T.truthy(res.interjection ~= nil and res.interjection.kind == "chime_in", "1 secondary NPC chimes in")
        T.truthy(res.interjection.actorID ~= res.primaryID, "interjector is different from primary")

        -- Realize chime_in line via .convo
        local vChime = Catalog.Select("group.interjection", res.interjection.context, "ch1")
        T.equal(vChime and vChime.id, "gi_chime", "chime_in_broadcast selected")
        local chimeLine = Lex.Expand(vChime.fallback, res.interjection.context, res.interjection.tokens, { salt = "ch1" })
        T.truthy(string.find(chimeLine, "Sarah Lin", 1, true) ~= nil, "chime_in names primary speaker: " .. chimeLine)

        -- 4. 3rd-party pronoun resolution ("is she okay?") resolves to Sarah via floor recency/gender
        GroupFloor.RecordTurn("grp_1", {
            speakerID = "npc_sarah",
            speakerName = "Sarah Lin",
            speakerIsPlayer = false,
            intent = "INFORM",
            speakerInjured = true,
        })
        local floor = GroupFloor.Get("grp_1")
        local pron = Addressing.Resolve("is she okay?", participants, floor, { speakerID = "player:pat" })
        T.equal(pron.referencedActorID, "npc_sarah", "3rd-party 'she' resolves to Sarah")
        T.equal(pron.implicitTargetID, "npc_sarah", "implicit target binds to last floor speaker")

        -- 5. Cross-NPC 1-hop interjection when Marcus snaps (fed_up): friendly Sarah calms him down
        local calmInterj = GroupFloor.PickInterjection("grp_1", participants, {
            speakerID = "npc_marcus",
            speakerName = "Marcus Hale",
            speakerIsPlayer = false,
            npcAnnoyed = true,
            npcFedUp = true,
        })
        T.truthy(calmInterj ~= nil, "interjection picked when Marcus snaps")
        T.equal(calmInterj.actorID, "npc_sarah", "friendly Sarah steps in to calm Marcus")
        T.equal(calmInterj.kind, "calm_down", "interjection kind is calm_down")
        local vCalm = Catalog.Select("group.interjection", calmInterj.context, "calm1")
        T.equal(vCalm and vCalm.id, "gi_calm", "calm_down variant selected")
        local calmLine = Lex.Expand(vCalm.fallback, calmInterj.context, calmInterj.tokens, { salt = "calm1" })
        T.truthy(string.find(calmLine, "Marcus Hale", 1, true) ~= nil, "calm_down addresses Marcus: " .. calmLine)

        -- 6. Strict 1-hop anti-loop guard: interjection never triggers another interjection
        local noLoop = GroupFloor.PickInterjection("grp_1", participants, {
            speakerID = "npc_sarah",
            speakerName = "Sarah Lin",
            isInterjection = true,
            npcAnnoyed = true,
        })
        T.equal(noLoop, nil, "interjection never chains into a second interjection")

        print("pnc_multiparty_group_floor_smoke: ok")
    end)

    T.test("npc_group_alert", function()
        -- uses shared kernel T
        local now = 1000
        local authority = true
        local queryCount = 0
        local visible = true
        local ownerBody
        local followerA
        local followerB
        local unowned
        local hostile
        local records
        local broadcastRecordCount = 0

        local function body(x, y)
            return {
                getX = function() return x end,
                getY = function() return y end,
                getZ = function() return 0 end,
                isDead = function() return false end,
                isAlive = function() return true end,
            }
        end

        ownerBody = body(0, 0)
        ownerBody.getOnlineID = function() return 42 end
        ownerBody.getUsername = function() return "owner" end
        ownerBody.isAlive = function() return true end

        followerA = {
            id = "follower_a",
            alive = true,
            presenceState = "live",
            ownerOnlineID = 42,
            ownerUsername = "owner",
            tacticalClass = "neutral",
            hostility = { attackNPCs = false },
            x = 2,
            y = 0,
            z = 0,
            runtime = {},
        }
        followerB = {
            id = "follower_b",
            alive = true,
            presenceState = "live",
            -- Exercise the durable follow-order fallback used after a rehydrate.
            ownerOnlineID = nil,
            ownerUsername = nil,
            orderSpec = { kind = "follow", ownerUsername = "owner" },
            tacticalClass = "neutral",
            hostility = { attackNPCs = false },
            x = 4,
            y = 0,
            z = 0,
            runtime = {},
        }
        unowned = {
            id = "unowned",
            alive = true,
            presenceState = "live",
            tacticalClass = "neutral",
            hostility = { attackNPCs = false },
            x = 3,
            y = 0,
            z = 0,
            runtime = {},
        }
        hostile = {
            id = "hostile",
            alive = true,
            presenceState = "live",
            tacticalClass = "hostile",
            hostility = { attackNPCs = true },
            x = 1,
            y = 0,
            z = 0,
            runtime = {},
        }

        records = {
            follower_a = followerA,
            follower_b = followerB,
            unowned = unowned,
            hostile = hostile,
        }

        PNC = {
            Const = {
                PRESENCE_LIVE = "live",
                NPC_GROUP_ALERT_RADIUS = 8,
                NPC_ALERT_TTL_MS = 1800,
                NPC_ALERT_REPUBLISH_MS = 500,
                NPC_ALERT_LOS_RECHECK_MS = 250,
                ZOMBIE_TARGET_RADIUS = 12,
                TARGET_IMMEDIATE_THREAT_RADIUS = 6,
                ROAM_TARGET_RADIUS = 12,
            },
            Core = {
                Now = function() return now end,
                IsAuthority = function() return authority end,
                DistanceSq = function(x1, y1, x2, y2)
                    local dx = x2 - x1
                    local dy = y2 - y1
                    return dx * dx + dy * dy
                end,
            },
            Combat = { Internal = { AttackExecution = {} } },
            SpatialIndex = {
                QueryNPCs = function()
                    queryCount = queryCount + 1
                    return { followerA, followerB, unowned, hostile }
                end,
            },
            Registry = {
                Get = function(id) return records[id] end,
                GetLiveZombie = function(id)
                    if id == "follower_a" then return body(2, 0) end
                    if id == "follower_b" then return body(4, 0) end
                    if id == "unowned" then return body(3, 0) end
                    if id == "hostile" then return body(1, 0) end
                    return nil
                end,
            },
            Relationships = {
                AreNPCsEnemies = function(source, target)
                    -- Model the real directed relationship contract: the attacker
                    -- considers the owner target hostile, while the owner follower
                    -- does not necessarily classify the attacker in the same way.
                    return source == hostile and target ~= source
                end,
            },
            Stealth = {},
            PerformanceScalingDiagnostics = {
                Enabled = true,
                NPCThreatAuditEnabled = false,
                Increment = function() end,
            },
            Network = {
                BroadcastRecord = function()
                    broadcastRecordCount = broadcastRecordCount + 1
                end,
                BroadcastRemoval = function() end,
            },
        }

        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Perception/PNC_Perception.lua"
        )
        PNC.Perception.CanSeeWorldObject = function()
            return visible, "clear"
        end

        local playerTarget = {
            kind = "player",
            player = ownerBody,
            onlineID = 42,
            username = "owner",
            x = 0,
            y = 0,
            z = 0,
        }

        T.truthy(
            PNC.Perception.PublishNPCGroupAlert(hostile, playerTarget, now),
            "hostile targeting the owner publishes one group alert"
        )
        T.equal(queryCount, 1, "group alert performs one bounded spatial fan-out")
        T.truthy(followerA.runtime.npcThreatAlert,
            "first live follower receives the alert")
        T.truthy(followerB.runtime.npcThreatAlert,
            "second live follower receives the alert")
        T.equal(unowned.runtime.npcThreatAlert, nil,
            "unowned NPC is not included in the owner group")

        local alert = PNC.Perception.FindNPCGroupAlert(followerA, 6, true)
        T.truthy(alert and alert.kind == "npc" and alert.id == "hostile",
            "recipient resolves the hostile source from its alert")
        T.equal(alert.groupAlert, true, "resolved target retains group-alert provenance")
        T.equal(alert.ownerDefense, true, "group alert is marked as owner defense")
        T.equal(alert.alertOnly, false, "visible hostile becomes an actionable target")

        PNC.BehaviorThreatGuard = { Internal = {} }
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Behaviors/ThreatGuard/PNC_BehaviorThreatGuard_TargetEligibility.lua"
        )
        local distantCandidate = PNC.Perception.FindNPCGroupAlert(followerB, 6, true)
        T.truthy(
            PNC.BehaviorThreatGuard.Internal.IsThreat(distantCandidate, {
                x = followerB.x,
                y = followerB.y,
                z = followerB.z,
                radius = 2.2,
            }),
            "group alert keeps a follower eligible beyond the ordinary defense radius"
        )

        visible = false
        now = now + 300
        alert = PNC.Perception.FindNPCGroupAlert(followerB, 6, true)
        T.truthy(alert and alert.alertOnly == true,
            "unseen group threat still wakes a follower without attacking blindly")

        local beforeThrottle = queryCount
        T.falsy(
            PNC.Perception.PublishNPCGroupAlert(hostile, playerTarget, now),
            "same source and owner alert is throttled"
        )
        T.equal(queryCount, beforeThrottle, "throttle avoids a second spatial query")

        now = now + 600
        visible = true
        T.truthy(
            PNC.Perception.PublishNPCGroupAlert(hostile, {
                kind = "npc",
                id = "follower_a",
                x = followerA.x,
                y = followerA.y,
                z = followerA.z,
            }, now),
            "NPC target identity also resolves the owner group"
        )

        hostile.hostility.attackNPCs = false
        hostile.hostility.attackZombies = false
        PNC.Perception.ResolveRecentAttacker = function() return nil end
        PNC.Perception.FindImmediateZombieThreat = function() return nil end
        PNC.Perception.FindNearestEnemyNPC = function() return nil end
        PNC.Perception.FindNearestEnemyPlayer = function() return playerTarget end
        PNC.Perception.FindBestEnemyZombie = function() return nil end
        local resolvedHostileTarget = PNC.Perception.ResolveHostileTarget(hostile)
        T.equal(resolvedHostileTarget, playerTarget,
            "hostile target resolution publishes the owner attack incident")

        PNC.CombatResolution = {}
        PNC.NPCWounds = {
            ApplyCombatDamage = function()
                return false, { outcome = "damage_rejected", partId = "Hand_L" }
            end,
        }
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Combat/CombatResolution/PNC_CombatResolution_NPC.lua"
        )
        now = now + 600
        local ownerDefenseTarget = PNC.Perception.FindNPCGroupAlert(
            followerA,
            6,
            true
        )
        T.truthy(ownerDefenseTarget,
            "owner-defense alert remains available at damage time")
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Combat/AttackExecution/PNC_AttackExecution_Targeting.lua"
        )
        local committedTarget = PNC.Combat.Internal.AttackExecution.resolveActionTarget(
            PNC.Combat.Internal.AttackExecution.captureTargetRef({
                kind = "npc",
                id = ownerDefenseTarget.id,
                x = ownerDefenseTarget.x,
                y = ownerDefenseTarget.y,
                z = ownerDefenseTarget.z,
                groupAlert = ownerDefenseTarget.groupAlert,
                ownerDefense = ownerDefenseTarget.ownerDefense,
                alertSequence = ownerDefenseTarget.alertSequence,
                alertRadius = ownerDefenseTarget.alertRadius,
                alertOnly = ownerDefenseTarget.alertOnly,
                immediateSelfDefense = ownerDefenseTarget.immediateSelfDefense,
            })
        )
        T.truthy(committedTarget.groupAlert,
            "committed NPC target preserves group-alert provenance")
        T.truthy(committedTarget.ownerDefense,
            "committed NPC target preserves owner-defense provenance")
        T.equal(committedTarget.alertSequence, ownerDefenseTarget.alertSequence,
            "committed NPC target preserves alert sequence")
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Combat/CombatResolution/PNC_CombatResolution_HitEvent.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Combat/CombatResolution/PNC_CombatResolution_Target.lua"
        )
        local provenanceHit = PNC.CombatResolution.BuildHitEvent(
            followerA,
            committedTarget,
            { damage = 4, attackType = "melee" }
        )
        T.truthy(provenanceHit.groupAlert,
            "hit events preserve group-alert provenance")
        T.truthy(provenanceHit.ownerDefense,
            "hit events preserve owner-defense provenance")
        T.equal(provenanceHit.alertSequence, ownerDefenseTarget.alertSequence,
            "hit events preserve alert sequence")
        PNC.NPCWounds.ApplyCombatDamage = function()
            return true, { outcome = "wounded", partId = "Hand_L" }
        end
        local ownerDamageApplied, ownerDamageReason, ownerDamageDetail =
            PNC.CombatResolution.ApplyTargetDamage(
                followerA,
                body(2, 0),
                committedTarget,
                { damage = 4, attackType = "melee" }
            )
        T.truthy(ownerDamageApplied,
            "validated owner-defense alert authorizes the complete follower hit path")
        T.equal(ownerDamageReason, "hit_npc",
            "owner-defense damage returns the normal NPC hit reason")
        T.equal(ownerDamageDetail.outcome, "wounded",
            "authorized follower damage reaches the wound service")
        T.equal(broadcastRecordCount, 0,
            "accepted NPC damage does not build a snapshot inline")
        T.equal(records[committedTarget.id].runtime.forceSyncEvent,
            "combat_damage",
            "accepted NPC damage queues one coalesced combat snapshot")

        -- A companion attack commits against the short-lived owner-defense alert.
        -- The alert may expire before the animation hit frame, but the captured,
        -- actionable proof must remain valid for that already-committed strike.
        followerA.recruited = true
        followerA.ownerOnlineID = 42
        now = now + 2000
        T.equal(PNC.Perception.FindNPCGroupAlert(followerA, 6, true), nil,
            "owner-defense alert expires before delayed hit")
        local committedAfterExpiry, committedAfterExpiryReason =
            PNC.CombatResolution.ApplyNPCDamage(
                hostile,
                body(1, 0),
                {
                    attackerKind = "npc",
                    attackerID = "follower_a",
                    amount = 4,
                    groupAlert = true,
                    ownerDefense = true,
                    alertOnly = false,
                    alertSequence = ownerDefenseTarget.alertSequence,
                }
            )
        T.truthy(committedAfterExpiry,
            "committed companion owner-defense hit survives alert expiry")
        T.equal(committedAfterExpiryReason, "hit_npc",
            "expired-alert companion hit uses normal NPC damage result")
        local peacefulRejected, peacefulReason =
            PNC.CombatResolution.ApplyNPCDamage(
                hostile,
                body(1, 0),
                {
                    attackerKind = "npc",
                    attackerID = "follower_a",
                    amount = 4,
                    groupAlert = false,
                    ownerDefense = false,
                }
            )
        T.falsy(peacefulRejected,
            "companion cannot damage an NPC without hostile/defense authorization")
        T.equal(peacefulReason, "npc_target_not_allowed",
            "unauthorized companion hit remains blocked")

        local secondDamageApplied = PNC.CombatResolution.ApplyNPCDamage(
            records[committedTarget.id],
            body(2, 0),
            { attackerKind = "player", amount = 2 }
        )
        T.truthy(secondDamageApplied,
            "a second accepted hit still commits through the health writer")
        T.equal(broadcastRecordCount, 0,
            "multiple same-tick NPC hits remain coalesced before record processing")

        authority = false
        local clientDamageApplied, clientDamageReason =
            PNC.CombatResolution.ApplyTargetDamage(
                followerA,
                body(2, 0),
                committedTarget,
                { damage = 4, attackType = "melee" }
            )
        T.falsy(clientDamageApplied,
            "a multiplayer client cannot commit NPC damage")
        T.equal(clientDamageReason, "not_authority",
            "the client boundary rejects the damage before mutation")
        authority = true

        PNC.NPCWounds.ApplyCombatDamage = function()
            return false, { outcome = "damage_rejected", partId = "Hand_L" }
        end
        local damageApplied, damageReason = PNC.CombatResolution.ApplyNPCDamage(
            followerA,
            body(2, 0),
            {
                attackerKind = "npc",
                attackerID = "hostile",
                amount = 4,
            }
        )
        T.falsy(damageApplied, "rejected NPC damage remains rejected")
        T.equal(damageReason, "npc_damage_rejected",
            "NPC damage rejection keeps its stable reason")
        T.truthy(followerB.runtime.npcThreatAlert,
            "NPC damage path publishes the owner alert before wound resolution")

        authority = false
        now = now + 600
        beforeThrottle = queryCount
        T.falsy(
            PNC.Perception.PublishNPCGroupAlert(hostile, playerTarget, now),
            "non-authority cannot publish group alerts"
        )
        T.equal(queryCount, beforeThrottle,
            "non-authority path does not query or mutate the fan-out")
        authority = true

        now = now + 2000
        T.equal(PNC.Perception.FindNPCGroupAlert(followerA, 6, true), nil,
            "expired group alert is discarded")
    end)

    T.test("population_director", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "server" },
            { "PsychopatzCore", "shared" },
            { "PsychopatzCore", "common" },
        })
        PsychopatzCore = PsychopatzCore or {}
        PsychopatzCore.RuntimeRole = PsychopatzCore.RuntimeRole or {
            AllowsServerCode = function() return true end,
        }
        local PopReg = require "PsychopatzCore/World/SurvivorWorld/Generation/PsychopatzPopulationRegistry"
        PsychopatzCore.SurvivorWorld = PsychopatzCore.SurvivorWorld or {}
        PsychopatzCore.SurvivorWorld.PopulationRegistry = PopReg
        require "PsychopatzCore/Definitions/PopulationEntries/LooterBand"
        require "PsychopatzCore/Definitions/PopulationEntries/RefugeeGroup"
        require "PsychopatzCore/Definitions/PopulationEntries/ScavengerCrew"
        require "PsychopatzCore/Definitions/PopulationEntries/SettlerCommunity"

        local SHARED = T.path("ProjectHoomans", "shared", "PNC/Core/")
        local DIRECTOR = T.path("ProjectHoomans", "server", "PNC/Director/")
        local POP = DIRECTOR .. "Population/"

        local worldHour = 100
        local modData = {}
        local players = {}
        local directorLogLines = {}
        function isClient() return false end
        function isServer() return true end
        function getCell() return nil end
        WorldGenParams = { INSTANCE = {
            getSeedString = function() return "PNC-TEST-WORLD-SEED" end,
        } }
        function getGameTime()
            return { getWorldAgeHours = function() return worldHour end }
        end
        Events = { OnInitGlobalModData = { Add = function() end },
            OnSave = { Add = function() end } }
        ModData = { getOrCreate = function(key)
            modData[key] = modData[key] or {}
            return modData[key]
        end }
        SandboxVars = { ProjectHoomans = {
            NPCPopulation = 4, SettlementDensity = 4, RoamingGroupDensity = 4,
            PopulationRegeneration = 4, SettlementRegeneration = 4,
            MultiplayerPopulationScaling = 4, PopulationGenerationDistance = 4,
        } }

        PNC = {
            Core = {
                IsAuthority = function() return true end,
                DeepCopy = function(value)
                    if type(value) ~= "table" then return value end
                    local output = {}
                    for key, item in pairs(value) do output[key] = PNC.Core.DeepCopy(item) end
                    return output
                end,
                Distance = function(x1, y1, x2, y2)
                    local dx, dy = x2 - x1, y2 - y1
                    return math.sqrt(dx * dx + dy * dy)
                end,
                ForEachPlayer = function(callback)
                    for _, player in ipairs(players) do callback(player) end
                end,
                LogInfo = function(message)
                    directorLogLines[#directorLogLines + 1] = tostring(message)
                end,
                LogWarn = function(message)
                    directorLogLines[#directorLogLines + 1] = tostring(message)
                end,
            },
            Const = { PRESENCE_LIVE = "live", PRESENCE_ABSTRACT = "abstract" },
            Registry = { Data = {} },
            SpatialIndex = { UpdateNPC = function() end },
            GroupNeeds = { Ensure = function()
                return { hunger = 80, hydration = 80, fatigue = 80 }
            end },
        }
        function PNC.Registry.Get(id) return PNC.Registry.Data[id] end
        function PNC.Registry.GetLiveZombie(_id) return nil end
        function PNC.Registry.MarkDirty(_recordOrID, _domain) return true end

        local factionSerial, communitySerial, npcSerial = 0, 0, 0
        local lastMobileSpec, lastCommunitySpec
        local factions, communities = {}, {}
        PNC.FactionArchetypes = { Get = function(id)
            return ({ settler = true, trader = true, refugee = true, looter = true })[id]
                and { id = id } or nil
        end, GetDefaultRole = function() return "resident" end }
        PNC.Factions = {}
        function PNC.Factions.EnsureLoaded() return true end
        function PNC.Factions.Create(spec)
            factionSerial = factionSerial + 1
            local id = spec.id
                or ("faction_population_" .. factionSerial)
            factions[id] = { id = id, name = spec.name, archetypeID = spec.archetypeID,
                status = "active", memberIDs = {}, tags = spec.tags or {} }
            return true, "created", PNC.Core.DeepCopy(factions[id])
        end
        function PNC.Factions.Get(id)
            return factions[id] and PNC.Core.DeepCopy(factions[id]) or nil
        end
        function PNC.Factions.List(_options)
            local output = {}
            for _, faction in pairs(factions) do output[#output + 1] = PNC.Core.DeepCopy(faction) end
            return output
        end
        function PNC.Factions.IsMobileGroup(value)
            local faction = type(value) == "table" and value or factions[value]
            return faction and faction.mobile and faction.mobile.active == true or false
        end
        function PNC.Factions.ClearMobileGroup(id, _reason)
            if factions[id] then factions[id].mobile = nil end
            return true
        end
        function PNC.Factions.RemoveNPC(id, npcID)
            if factions[id] then factions[id].memberIDs[npcID] = nil end
            return true
        end
        function PNC.Factions.Destroy(id, _reason, _worldAgeHours) factions[id] = nil return true end
        function PNC.Factions.GetByArchetype(_archetypeID) return {} end

        PNC.Communities = {}
        function PNC.Communities.EnsureLoaded() return true end
        function PNC.Communities.List()
            local output = {}
            for _, value in pairs(communities) do output[#output + 1] = PNC.Core.DeepCopy(value) end
            return output
        end
        function PNC.Communities.Get(id)
            return communities[id] and PNC.Core.DeepCopy(communities[id]) or nil
        end
        function PNC.Communities.GetForFaction(id)
            local output = {}
            for _, value in pairs(communities) do
                if value.factionID == id then output[#output + 1] = PNC.Core.DeepCopy(value) end
            end
            return output
        end
        function PNC.Communities.GetSite(_siteID) return nil end
        function PNC.Communities.ListSites()
            local output = {}
            for _, value in pairs(communities) do output[#output + 1] = value.site end
            return output
        end
        function PNC.Communities.BuildSiteID(site)
            return site.id or "site_meta_" .. tostring(math.floor(site.home.x))
                .. "_" .. tostring(math.floor(site.home.y))
        end

        T.load(SHARED .. "Factions/PNC_FactionNameGenerator.lua")
        T.load(SHARED .. "Director/PNC_DirectorConfig.lua")
        T.load(SHARED .. "Director/PNC_AbstractWorldTypes.lua")
        T.load(SHARED .. "Scheduling/PNC_Scheduler.lua")
        T.load(SHARED .. "Base/PNC_Sandbox.lua")
        T.load(DIRECTOR .. "PNC_HoomansWorldView.lua")
        T.load(DIRECTOR .. "PNC_AbstractLocationManager.lua")
        T.load(DIRECTOR .. "PNC_AbstractGroupManager.lua")
        T.load(POP .. "PNC_PopulationSandbox.lua")
        T.load(POP .. "PNC_PopulationLog.lua")
        T.load(POP .. "PNC_PopulationHoomansPolicy.lua")
        T.load(POP .. "PNC_PopulationSectorManager.lua")
        T.load(POP .. "PNC_PopulationBudget.lua")
        T.load(POP .. "PNC_GenerationQueue.lua")
        T.load(POP .. "PNC_SettlementCandidateManager.lua")
        T.load(POP .. "PNC_StarterPopulation.lua")

        PNC.MobileGroupDirector = {}
        function PNC.MobileGroupDirector.GenerateForFaction(factionID, spec)
            lastMobileSpec = PNC.Core.DeepCopy(spec)
            local faction = factions[factionID]
            faction.mobile = { active = true, site = PNC.Core.DeepCopy(spec.siteSpec) }
            for index = 1, spec.groupSize do
                npcSerial = npcSerial + 1
                local id = spec.actorIDs and spec.actorIDs[index]
                    or ("npc_population_" .. npcSerial)
                PNC.Registry.Data[id] = { id = id, alive = true,
                    presenceState = "abstract", x = spec.siteSpec.home.x,
                    y = spec.siteSpec.home.y, z = spec.siteSpec.home.z,
                    health = { current = 100, max = 100 },
                    affiliation = { role = index == 1 and "leader" or "scavenger" },
                    generation = PNC.Core.DeepCopy(spec.generation) }
                faction.memberIDs[id] = true
                if index == 1 then faction.leaderNPCID = id end
            end
            return true, "mobile_group_generated", { createdCount = spec.groupSize }
        end

        PNC.CommunityDirector = {}
        function PNC.CommunityDirector.GenerateForFaction(factionID, spec)
            lastCommunitySpec = PNC.Core.DeepCopy(spec)
            communitySerial = communitySerial + 1
            local id = spec.communityID
                or ("community_population_" .. communitySerial)
            local members = {}
            for index = 1, spec.groupSize do
                npcSerial = npcSerial + 1
                local npcID = spec.actorIDs and spec.actorIDs[index]
                    or ("npc_population_" .. npcSerial)
                PNC.Registry.Data[npcID] = { id = npcID, alive = true,
                    presenceState = "abstract", generation = PNC.Core.DeepCopy(spec.generation) }
                factions[factionID].memberIDs[npcID] = true
                members[npcID] = true
            end
            communities[id] = { id = id, factionID = factionID, status = "active",
                mode = "settled", home = PNC.Core.DeepCopy(spec.siteSpec.home),
                siteID = spec.siteSpec.id, site = PNC.Core.DeepCopy(spec.siteSpec),
                memberIDs = members }
            return true, "group_generated", { communityID = id,
                createdCount = spec.groupSize }
        end

        PNC.CoreSurvivorWorldAdapter = {
            CanCommitGeneratedPlans = function() return true end,
            CommitGeneratedCommunityPlan = function(plan)
                local okF, _, fac = PNC.Factions.Create({
                    id = plan.factionID,
                    name = plan.factionName or plan.communityName or "Settlers",
                    archetypeID = plan.factionArchetypeID or "settler",
                    tags = { settlement = true, populationGenerated = true },
                })
                if not okF or not fac then return nil, "faction_failed" end
                local gen = {
                    source = plan.source,
                    generationID = plan.generationID,
                    sectorID = plan.sectorID,
                    seed = plan.seed,
                }
                local loc = PNC.AbstractLocations.Get(plan.locationID)
                local siteID = plan.siteID
                    or (loc and (loc.siteID or loc.sourceSiteID or (loc.site and loc.site.id)))
                    or string.gsub(tostring(plan.locationID or ""), "^aloc_", "")
                local okC, reason, res = PNC.CommunityDirector.GenerateForFaction(fac.id, {
                    communityID = plan.communityID,
                    groupSize = #(plan.memberActorIDs or {}) > 0 and #plan.memberActorIDs
                        or (tonumber(plan.initialPopulation) or 4),
                    actorIDs = plan.memberActorIDs,
                    siteSpec = plan.siteSpec or plan.site or {
                        id = siteID,
                        home = plan.home or (loc and { x = loc.x, y = loc.y, z = loc.z or 0 })
                            or { x = 0, y = 0, z = 0 },
                    },
                    generation = gen,
                    presenceMode = "auto",
                    allowLive = true,
                })
                if not okC then return nil, reason or "community_failed" end
                if communities[res.communityID] then
                    communities[res.communityID].generation = PNC.Core.DeepCopy(gen)
                end
                return PNC.Communities.Get(res.communityID), "committed"
            end,
            CommitGeneratedGroupPlan = function(plan)
                local okF, _, fac = PNC.Factions.Create({
                    id = plan.factionID,
                    name = plan.factionName or "Roamers",
                    archetypeID = plan.factionArchetypeID or "refugee",
                    tags = { mobileGroup = true, populationGenerated = true },
                })
                if not okF or not fac then return nil, "faction_failed" end
                local loc = PNC.AbstractLocations.Get(plan.locationID)
                local home = plan.home or (loc and { x = loc.x, y = loc.y, z = loc.z or 0 })
                    or { x = 0, y = 0, z = 0 }
                local groupSize = #(plan.memberActorIDs or {}) > 0 and #plan.memberActorIDs
                    or (tonumber(plan.memberCount) or 3)
                local gen = {
                    source = plan.source,
                    generationID = plan.generationID,
                    sectorID = plan.sectorID,
                    seed = plan.seed,
                }
                local okM, reason = PNC.MobileGroupDirector.GenerateForFaction(fac.id, {
                    groupSize = groupSize,
                    actorIDs = plan.memberActorIDs,
                    siteSpec = { id = plan.locationID, home = home },
                    generation = gen,
                    presenceMode = "auto",
                    allowLive = true,
                })
                if not okM then return nil, reason or "group_failed" end
                local grp = PNC.AbstractGroups.ImportMobileFaction(fac.id, {
                    groupID = plan.groupID,
                    groupType = plan.groupType,
                    locationID = plan.locationID,
                })
                if not grp then return nil, "group_import_failed" end
                grp.generation = PNC.Core.DeepCopy(gen)
                return grp, "committed"
            end,
        }
        PNC.API = { Despawn = function(id) PNC.Registry.Data[id] = nil return true end }
        T.load(POP .. "PNC_GroupGenerator.lua")
        T.load(POP .. "PNC_SettlementGenerator.lua")
        T.load(POP .. "PNC_CommunityGroupFormation.lua")
        T.load(POP .. "PNC_PopulationReconciler.lua")
        T.load(POP .. "PNC_PopulationDirector.lua")

        PNC.HoomansWorldView.Load()
        players = { { getX = function() return 0 end, getY = function() return 0 end,
            getZ = function() return 0 end } }
        PNC.PopulationSectors.RefreshPlayers()
        local sectorID = PNC.PopulationSectors.IDForPosition(0, 0)
        local sector = PNC.PopulationSectors.Get(sectorID)
        T.equal(PNC.PopulationSectors.ListRelevant()[1].id, sectorID,
            "active sector receives reconciliation priority")
        local resolved = PNC.PopulationSandbox.Resolve()
        local onePlayer = { worldAge = worldHour, resolved = resolved,
            playerCount = 1, activeSectorCount = 1 }
        local normal = PNC.PopulationBudget.Calculate(sector, onePlayer)
        T.equal(normal.groups.desired, 5, "normal group target")
        T.equal(normal.settlements.desired, 1, "normal settlement target")

        ArrayList = { new = function()
            local value = { items = {} }
            function value:add(item) self.items[#self.items + 1] = item end
            function value:size() return #self.items end
            function value:get(index) return self.items[index + 1] end
            return value
        end }
        local starterDefinition = {
            -- A building in the outer relevant footprint exercises the bootstrap's
            -- anti-pop-in-aware sector ordering.
            getX = function() return 1580 end,
            getY = function() return 1380 end,
            getX2 = function() return 1621 end,
            getY2 = function() return 1421 end,
            containsRoom = function(_, name)
                return name == "bedroom" or name == "kitchen"
            end,
        }
        local metaDefinitions = { starterDefinition }
        function getWorld()
            return { getMetaGrid = function()
                return { getBuildingsIntersecting = function(_, minX, minY, width, height,
                    output)
                    local maxX, maxY = minX + width, minY + height
                    for _, definition in ipairs(metaDefinitions) do
                        local x, y = definition:getX(), definition:getY()
                        if x >= minX and x <= maxX and y >= minY and y <= maxY then
                            output:add(definition)
                        end
                    end
                end }
            end }
        end
        PNC.CommunitySiteResolver = {
            IsResidentialDefinition = function() return true end,
            DescribeBuildingDefinition = function(definition, z)
                local minX, minY = definition:getX(), definition:getY()
                local maxX, maxY = definition:getX2() - 1, definition:getY2() - 1
                local site = { kind = "building", home = {
                    x = (minX + maxX) / 2, y = (minY + maxY) / 2,
                    z = z, radius = 12 }, bounds = { minX = minX, minY = minY,
                    maxX = maxX, maxY = maxY, minZ = z, maxZ = z } }
                site.id = PNC.Communities.BuildSiteID(site)
                return site
            end,
        }
        local populationSeed, engineSeed = PNC.PopulationSectors.WorldSeed()
        T.truthy(populationSeed > 0, "population seed resolves")
        T.equal(engineSeed, "PNC-TEST-WORLD-SEED", "engine world seed retained")
        local starterQueued, starterReason, starterDebug = PNC.StarterPopulation.Run(
            worldHour)
        T.truthy(starterQueued, "starter settlement queues on an empty world: "
            .. tostring(starterReason) .. "/" .. tostring(starterDebug
                and starterDebug.discovered) .. "/" .. tostring(starterDebug
                and starterDebug.diagnostics and starterDebug.diagnostics[1]
                and starterDebug.diagnostics[1].reason))
        T.equal(starterReason, "queued", "starter queue reason")
        T.truthy(starterDebug.discovered > 0, "bounded meta discovery finds starter site")
        T.equal(PNC.GenerationQueue.Snapshot(worldHour)[1].source,
            "WORLD_POPULATION_BOOTSTRAP", "starter queue provenance")
        T.equal(PNC.GenerationQueue.Count("GROUP"), 1,
            "starter package queues one seeded roaming group")
        PNC.GenerationQueue.Clear()
        local groupFallbackDefinition = {
            getX = function() return -820 end,
            getY = function() return 1380 end,
            getX2 = function() return -779 end,
            getY2 = function() return 1421 end,
            containsRoom = starterDefinition.containsRoom,
        }
        metaDefinitions[#metaDefinitions + 1] = groupFallbackDefinition
        local groupFallbackSector = PNC.PopulationSectors.IDForPosition(
            groupFallbackDefinition:getX(), groupFallbackDefinition:getY())
        local fallbackGroupPlan, fallbackGroupReason = PNC.GroupGenerator.BuildPlan({
            sectorId = groupFallbackSector,
            source = "WORLD_POPULATION_DIRECTOR",
        }, onePlayer)
        T.truthy(fallbackGroupPlan ~= nil,
            "roaming group uses bounded meta fallback: " .. tostring(fallbackGroupReason))
        T.equal(PNC.PopulationSectors.IDForPosition(
            PNC.AbstractLocations.Get(fallbackGroupPlan.locationID).x,
            PNC.AbstractLocations.Get(fallbackGroupPlan.locationID).y),
            groupFallbackSector, "fallback group site belongs to sector")
        T.equal(PNC.SettlementCandidates.LastMetaDiscovery[groupFallbackSector].purpose,
            "GROUP_FALLBACK", "group fallback discovery is diagnosed")
        local sawMetaTrace = false
        for _, line in ipairs(directorLogLines) do
            if string.find(line, "event=META_SITE_DISCOVERY", 1, true)
                and string.find(line, "purpose=GROUP_FALLBACK", 1, true)
            then sawMetaTrace = true break end
        end
        T.truthy(sawMetaTrace, "bounded group discovery writes a structured trace")

        PNC.GenerationQueue.Clear()
        PNC.PopulationDirector.StartupGraceUntil = worldHour + 1
        local startupProcessed = PNC.PopulationDirector.ProcessStarterPopulation(
            worldHour)
        T.truthy(startupProcessed >= 2,
            "immediate starter pump commits settlement and roaming group")
        T.equal(#PNC.Communities.List(), 1,
            "new world immediately receives one canonical settlement")
        T.truthy(#PNC.AbstractGroups.List() >= 1,
            "new world immediately receives a seeded abstract roaming group")
        T.truthy(PNC.StarterPopulation.GetDebugSnapshot().completed,
            "starter completion is recorded by the immediate pump")

        -- Return to a clean world for the remaining focused transaction tests.
        factions, communities = {}, {}
        PNC.Registry.Data = {}
        PNC.HoomansWorldView.Registry = PNC.AbstractWorldTypes.NewRegistry()
        PNC.HoomansWorldView.Loaded = true
        PNC.HoomansWorldView.Dirty = false
        PNC.AbstractLocations.Cells, PNC.AbstractLocations.Membership = {}, {}
        PNC.AbstractLocations.IndexedRevision = -1
        PNC.AbstractLocations.RebuildIndex()
        PNC.PopulationSectors.Runtime, PNC.PopulationSectors.GroupIDs = {}, {}
        PNC.PopulationSectors.CommunityIDs, PNC.PopulationSectors.GroupSector = {}, {}
        PNC.PopulationSectors.CommunitySector = {}
        PNC.PopulationSectors.PlayerPositions = {}
        PNC.SettlementCandidates.Pools = {}
        PNC.SettlementCandidates.Reservations = {}
        PNC.GenerationQueue.Clear()
        PNC.PopulationDirector.Initialized = false
        PNC.StarterPopulation.LastRun = nil
        PNC.PopulationSectors.RefreshPlayers()
        sectorID = PNC.PopulationSectors.IDForPosition(0, 0)
        sector = PNC.PopulationSectors.Get(sectorID)
        local resetSeed = PNC.PopulationSectors.WorldSeed()
        T.equal(resetSeed, populationSeed, "reset retains deterministic engine seed")
        T.truthy(PNC.StarterPopulation.Run(worldHour),
            "clean test world can queue its starter package")
        PNC.GenerationQueue.Clear()

        T.equal(PNC.GroupGenerator.ChooseArchetype(sectorID, worldHour, 4567),
            PNC.GroupGenerator.ChooseArchetype(sectorID, worldHour, 4567),
            "archetype selection is seed deterministic")
        local seededGroupTypes, seededSettlementTypes = {}, {}
        for seed = 1, 64 do
            seededGroupTypes[PNC.GroupGenerator.ChooseArchetype(
                sectorID, worldHour, seed)] = true
            local _, factionType = PNC.SettlementGenerator.ChooseFaction(seed)
            seededSettlementTypes[factionType] = true
        end
        local groupTypeCount, settlementTypeCount = 0, 0
        for _ in pairs(seededGroupTypes) do groupTypeCount = groupTypeCount + 1 end
        for _ in pairs(seededSettlementTypes) do
            settlementTypeCount = settlementTypeCount + 1
        end
        T.truthy(groupTypeCount > 1, "world seeds vary roaming archetypes")
        T.truthy(settlementTypeCount > 1, "world seeds vary settlement archetypes")

        for index = 1, normal.groups.lowerThreshold do
            local id = "agroup_hysteresis_" .. index
            PNC.HoomansWorldView.Registry.groupsByID[id] =
                PNC.AbstractWorldTypes.NormalizeGroup({ id = id, groupType = "SCAVENGER",
                    memberIds = {}, state = "IDLE", mission = "SCAVENGE",
                    location = PNC.AbstractLocations.Ref({ id = "aloc_hysteresis",
                        type = "TEMPORARY", x = 10, y = 10, z = 0 }) }, id)
            -- Normalization requires the location record only as a stable reference;
            -- the population index remains the tested source of counts here.
            PNC.PopulationSectors.RegisterGroup(PNC.HoomansWorldView.Registry.groupsByID[id])
        end
        local healthyBand = PNC.PopulationBudget.Calculate(
            PNC.PopulationSectors.Get(sectorID), onePlayer)
        T.equal(healthyBand.groups.deficit, 0, "healthy lower band suppresses generation")
        local removedHysteresis = "agroup_hysteresis_" .. normal.groups.lowerThreshold
        PNC.HoomansWorldView.Registry.groupsByID[removedHysteresis] = nil
        PNC.PopulationSectors.UnregisterGroup(removedHysteresis)
        local belowBand = PNC.PopulationBudget.Calculate(
            PNC.PopulationSectors.Get(sectorID), onePlayer)
        T.truthy(belowBand.groups.deficit > 0, "below healthy band generates pressure")
        for index = 1, normal.groups.lowerThreshold - 1 do
            local id = "agroup_hysteresis_" .. index
            PNC.HoomansWorldView.Registry.groupsByID[id] = nil
            PNC.PopulationSectors.UnregisterGroup(id)
        end

        SandboxVars.ProjectHoomans.NPCPopulation = 5
        local high = PNC.PopulationBudget.Calculate(sector, {
            worldAge = worldHour, resolved = PNC.PopulationSandbox.Resolve(),
            playerCount = 1, activeSectorCount = 1 })
        T.truthy(high.groups.desired > normal.groups.desired, "high target increases")
        SandboxVars.ProjectHoomans.NPCPopulation = 1
        local disabled = PNC.PopulationBudget.Calculate(sector, {
            worldAge = worldHour, resolved = PNC.PopulationSandbox.Resolve(),
            playerCount = 1, activeSectorCount = 1 })
        T.equal(disabled.groups.desired, 0, "disabled group target")
        T.equal(disabled.settlements.desired, 0, "disabled settlement target")
        SandboxVars.ProjectHoomans.NPCPopulation = 4

        local scaleOne = PNC.PopulationBudget.MultiplayerFactor(1, 1, resolved)
        local scaleFourTogether = PNC.PopulationBudget.MultiplayerFactor(4, 1, resolved)
        local scaleFourSpread = PNC.PopulationBudget.MultiplayerFactor(4, 4, resolved)
        T.truthy(scaleFourTogether > scaleOne, "multiplayer grows")
        T.truthy(scaleFourTogether < 4, "multiplayer is sublinear")
        T.truthy(scaleFourSpread > scaleFourTogether, "spread footprint grows more")

        local location = T.truthy(PNC.AbstractLocations.RegisterSite({
            id = "site_population_valid", kind = "building",
            home = { x = 700, y = 100, z = 0, radius = 12 },
            bounds = { minX = 690, minY = 90, maxX = 710, maxY = 110,
                minZ = 0, maxZ = 0 } }, { tags = { HOUSE = true, RURAL = true },
                resourcePotential = { food = 60, water = 60 } }))
        PNC.SettlementCandidates.RegisterLocation(location)

        local queued = PNC.GenerationQueue.Enqueue("GROUP", { sectorId = sectorID }, worldHour)
        T.truthy(queued, "group queued")
        local duplicate, duplicateReason = PNC.GenerationQueue.Enqueue("GROUP",
            { sectorId = sectorID }, worldHour)
        T.falsy(duplicate, "queue duplicate rejected")
        T.equal(duplicateReason, "queue_duplicate", "queue duplicate reason")
        PNC.GenerationQueue.Clear()
        PNC.GenerationQueue.Enqueue("GROUP", { sectorId = sectorID,
            qualifier = "retry_bound" }, worldHour)
        local retryItem = PNC.GenerationQueue.Pop("GROUP", worldHour)
        T.truthy(PNC.GenerationQueue.Retry(retryItem, worldHour), "first retry accepted")
        retryItem = PNC.GenerationQueue.Pop("GROUP", worldHour)
        T.truthy(PNC.GenerationQueue.Retry(retryItem, worldHour), "second retry accepted")
        retryItem = PNC.GenerationQueue.Pop("GROUP", worldHour)
        local retryAllowed, retryReason = PNC.GenerationQueue.Retry(retryItem, worldHour)
        T.falsy(retryAllowed, "retry attempt bound")
        T.equal(retryReason, "attempt_limit", "retry bound reason")
        PNC.GenerationQueue.Clear()
        for index = 1, PNC.DirectorConfig.Population.HARD_MAX_GENERATION_QUEUE + 10 do
            PNC.GenerationQueue.Enqueue("GROUP", { sectorId = sectorID,
                qualifier = tostring(index) }, worldHour)
        end
        T.equal(PNC.GenerationQueue.Count("GROUP"),
            PNC.DirectorConfig.Population.HARD_MAX_GENERATION_QUEUE,
            "queue hard bound")
        PNC.GenerationQueue.Clear()

        local oldLooter = PNC.DirectorConfig.Population.GROUP_ARCHETYPE_WEIGHTS.LOOTER
        local oldScavenger = PNC.DirectorConfig.Population.GROUP_ARCHETYPE_WEIGHTS.SCAVENGER
        local oldShareLooters = SandboxVars.ProjectHoomans.WorldNPCShareLooters
        local oldShareScavengers = SandboxVars.ProjectHoomans.WorldNPCShareScavengers
        local oldShareRefugees = SandboxVars.ProjectHoomans.WorldNPCShareRefugees
        local oldShareTraders = SandboxVars.ProjectHoomans.WorldNPCShareTraders
        PNC.DirectorConfig.Population.GROUP_ARCHETYPE_WEIGHTS.LOOTER = 0.80
        PNC.DirectorConfig.Population.GROUP_ARCHETYPE_WEIGHTS.SCAVENGER = 0.20
        SandboxVars.ProjectHoomans.WorldNPCShareLooters = 0.90
        SandboxVars.ProjectHoomans.WorldNPCShareScavengers = 0.05
        SandboxVars.ProjectHoomans.WorldNPCShareRefugees = 0.05
        SandboxVars.ProjectHoomans.WorldNPCShareTraders = 0.0
        T.equal(PNC.GroupGenerator.ChooseArchetype(sectorID, worldHour, 123), "LOOTER",
            "underrepresented weighted archetype wins")
        PNC.DirectorConfig.Population.GROUP_ARCHETYPE_WEIGHTS.LOOTER = oldLooter
        PNC.DirectorConfig.Population.GROUP_ARCHETYPE_WEIGHTS.SCAVENGER = oldScavenger
        SandboxVars.ProjectHoomans.WorldNPCShareLooters = oldShareLooters
        SandboxVars.ProjectHoomans.WorldNPCShareScavengers = oldShareScavengers
        SandboxVars.ProjectHoomans.WorldNPCShareRefugees = oldShareRefugees
        SandboxVars.ProjectHoomans.WorldNPCShareTraders = oldShareTraders

        local groupPlan = T.truthy(PNC.GroupGenerator.BuildPlan({ sectorId = sectorID }, onePlayer))
        T.truthy(PNC.GroupGenerator.Validate(groupPlan, onePlayer), "group plan validates")
        local groupResult = PNC.GroupGenerator.Commit(groupPlan, onePlayer)
        T.truthy(groupResult.ok, "group transaction commits")
        T.equal(lastMobileSpec.presenceMode, "auto",
            "director mobile group uses canonical auto presence")
        T.truthy(lastMobileSpec.allowLive,
            "director mobile group remains eligible for live materialization")
        T.truthy(PNC.Factions.Get(groupResult.group.factionId).tags.mobileGroup,
            "director mobile faction receives canonical metadata tags")
        T.falsy(string.find(PNC.Factions.Get(groupResult.group.factionId).name,
            "Population ", 1, true) == 1,
            "director mobile faction uses canonical generated naming")
        T.truthy(PNC.AbstractGroups.Get(groupResult.group.id) ~= nil,
            "canonical abstract group registered")
        T.equal(#groupResult.group.memberIds, groupPlan.memberCount, "canonical NPC membership")
        T.equal(groupResult.group.generation.generationID, groupPlan.generationID,
            "group provenance")
        local duplicateCommit = PNC.GroupGenerator.Commit(groupPlan, onePlayer)
        T.falsy(duplicateCommit.ok, "generation idempotency")
        T.equal(duplicateCommit.reason, "GENERATION_ID_DUPLICATE", "idempotency reason")

        local nearPlan = PNC.Core.DeepCopy(groupPlan)
        nearPlan.generationID = "POP_GROUP_9999999"
        nearPlan.locationID = location.id
        PNC.PopulationSectors.Ensure(sectorID).groupGenerationCooldownUntil = 0
        players = { { getX = function() return 700 end, getY = function() return 100 end,
            getZ = function() return 0 end } }
        PNC.PopulationSectors.RefreshPlayers()
        local nearValid, nearReason = PNC.GroupGenerator.Validate(nearPlan, onePlayer)
        T.falsy(nearValid, "player proximity race rejects")
        T.equal(nearReason, "PLAYER_TOO_CLOSE", "player proximity reason")
        players = { { getX = function() return 0 end, getY = function() return 0 end,
            getZ = function() return 0 end } }
        PNC.PopulationSectors.RefreshPlayers()

        local candidate = PNC.SettlementCandidates.Evaluate(location, "settler", resolved, worldHour)
        T.truthy(candidate.eligible, "valid settlement candidate")
        T.truthy(candidate.score > 0, "candidate score exposed")
        local commercialLocation = T.truthy(PNC.AbstractLocations.RegisterSite({
            id = "site_population_commercial", kind = "building",
            home = { x = 700, y = 220, z = 0, radius = 12 },
            bounds = { minX = 690, minY = 210, maxX = 710, maxY = 230,
                minZ = 0, maxZ = 0 } }, { tags = { COMMERCIAL = true },
                resourcePotential = { food = 60, water = 60 } }))
        PNC.SettlementCandidates.RegisterLocation(commercialLocation)
        local commercialScore = PNC.SettlementCandidates.Evaluate(
            commercialLocation, "settler", resolved, worldHour)
        T.truthy(candidate.score > commercialScore.score,
            "faction-preferred rural location scores higher")
        PNC.HoomansWorldView.Registry.population.siteHistory[location.id] = {
            formerSettlement = true, destroyedAt = worldHour,
            regenerationBlockedUntil = worldHour + 24 }
        local blocked = PNC.SettlementCandidates.Evaluate(location, "settler", resolved, worldHour)
        T.falsy(blocked.eligible, "destroyed site blocked")
        T.equal(blocked.reason, "DESTROYED_SITE_COOLDOWN", "site cooldown reason")
        PNC.HoomansWorldView.Registry.population.siteHistory[location.id] = nil

        local racePlan = T.truthy(PNC.SettlementGenerator.BuildPlan(
            { sectorId = sectorID }, onePlayer))
        players = { { getX = function() return 700 end, getY = function() return 100 end,
            getZ = function() return 0 end } }
        PNC.PopulationSectors.RefreshPlayers()
        local communitiesBeforeRace = #PNC.Communities.List()
        local raceResult = PNC.SettlementGenerator.Commit(racePlan, onePlayer)
        T.falsy(raceResult.ok, "settlement player race rejected")
        T.equal(raceResult.reason, "PLAYER_TOO_CLOSE", "settlement race reason")
        T.equal(#PNC.Communities.List(), communitiesBeforeRace,
            "failed settlement creates no community")
        T.falsy(PNC.SettlementCandidates.HasReservation(
            racePlan.locationID, racePlan.generationID, worldHour),
            "failed settlement releases reservation")
        players = { { getX = function() return 0 end, getY = function() return 0 end,
            getZ = function() return 0 end } }
        PNC.PopulationSectors.RefreshPlayers()

        local settlementPlan = T.truthy(PNC.SettlementGenerator.BuildPlan(
            { sectorId = sectorID }, onePlayer))
        T.truthy(PNC.SettlementGenerator.Validate(settlementPlan, onePlayer),
            "settlement plan validates")
        local settlementResult = PNC.SettlementGenerator.Commit(settlementPlan, onePlayer)
        T.truthy(settlementResult.ok, "settlement transaction commits")
        T.equal(lastCommunitySpec.presenceMode, "auto",
            "director settlement uses canonical auto presence")
        T.truthy(lastCommunitySpec.allowLive,
            "director settlement remains eligible for live materialization")
        T.falsy(string.find(PNC.Factions.Get(settlementResult.community.factionID).name,
            "Population ", 1, true) == 1,
            "director settlement faction uses canonical generated naming")
        T.truthy(PNC.Communities.Get(settlementResult.community.id) ~= nil,
            "canonical community registered")
        local settlementLocation = PNC.AbstractLocations.Get(settlementPlan.locationID)
        T.equal(settlementResult.community.siteID, settlementLocation.sourceSite.id,
            "canonical site reserved")
        T.equal(PNC.PopulationSectors.CountSettlements(sectorID), 1,
            "settlement index updated")
        local settlementDuplicate = PNC.SettlementGenerator.Commit(settlementPlan, onePlayer)
        T.falsy(settlementDuplicate.ok, "settlement idempotency")

        local populationConfig = PNC.DirectorConfig.Population
        local oldHistoryLimit = populationConfig.GENERATION_HISTORY_LIMIT
        local oldHistory = PNC.PopulationSectors.History
        local historyProbe = {}
        PNC.PopulationSectors.History = historyProbe
        populationConfig.GENERATION_HISTORY_LIMIT = 2
        for index = 1, 3 do
            local historyCallOK = pcall(PNC.PopulationSectors.AddHistory,
                "RETENTION_TEST_" .. tostring(index), {}, worldHour)
            T.truthy(historyCallOK, "history retention remains callable")
        end
        T.equal(#historyProbe, 2, "history retention removes oldest entries")
        T.equal(historyProbe[1].event, "RETENTION_TEST_2",
            "history retention preserves newest entries")
        PNC.PopulationSectors.History = oldHistory
        populationConfig.GENERATION_HISTORY_LIMIT = oldHistoryLimit

        local populationData = PNC.HoomansWorldView.Registry.population
        local oldCommittedLimit = populationConfig.COMMITTED_GENERATION_HISTORY_LIMIT
        local oldCommittedIDs = populationData.committedGenerationIds
        local oldCommittedOrder = populationData.committedOrder
        populationData.committedGenerationIds = {}
        populationData.committedOrder = {}
        populationConfig.COMMITTED_GENERATION_HISTORY_LIMIT = 2
        for index = 1, 3 do
            local committedCallOK = pcall(PNC.PopulationSectors.MarkCommitted,
                "POP_RETENTION_TEST_" .. tostring(index))
            T.truthy(committedCallOK, "committed retention remains callable")
        end
        T.equal(#populationData.committedOrder, 2,
            "committed retention removes oldest IDs")
        T.falsy(populationData.committedGenerationIds["POP_RETENTION_TEST_1"],
            "committed retention drops expired ID")
        T.truthy(populationData.committedGenerationIds["POP_RETENTION_TEST_3"],
            "committed retention keeps newest ID")
        populationData.committedGenerationIds = oldCommittedIDs
        populationData.committedOrder = oldCommittedOrder
        populationConfig.COMMITTED_GENERATION_HISTORY_LIMIT = oldCommittedLimit

        local closeLocation = T.truthy(PNC.AbstractLocations.RegisterSite({
            id = "site_population_close", kind = "building",
            home = { x = 780, y = 100, z = 0, radius = 10 },
            bounds = { minX = 775, minY = 95, maxX = 785, maxY = 105,
                minZ = 0, maxZ = 0 } }))
        local closeCandidate = PNC.SettlementCandidates.Evaluate(
            closeLocation, "settler", resolved, worldHour)
        T.falsy(closeCandidate.eligible, "settlement spacing rejects candidate")
        T.equal(closeCandidate.reason, "TOO_CLOSE_TO_EXISTING_SETTLEMENT",
            "settlement spacing reason")

        local npcCountBeforeParty = 0
        for _ in pairs(PNC.Registry.Data) do npcCountBeforeParty = npcCountBeforeParty + 1 end
        local oldCommunityMinimum = PNC.DirectorConfig.Population.COMMUNITY_GROUP_MIN_POPULATION
        PNC.DirectorConfig.Population.COMMUNITY_GROUP_MIN_POPULATION = 4
        local formed, formedReason, party = PNC.CommunityGroupFormation.Try(
            settlementResult.community, worldHour)
        T.truthy(formed, "community party formed from reusable members")
        T.equal(formedReason, "COMMUNITY_GROUP_CREATED", "community formation reason")
        T.equal(party.homeCommunityId, settlementResult.community.id,
            "community party ownership")
        T.equal(#party.memberIds, PNC.DirectorConfig.Population.COMMUNITY_GROUP_SIZE,
            "community party reuses bounded membership")
        local npcCountAfterParty = 0
        for _ in pairs(PNC.Registry.Data) do npcCountAfterParty = npcCountAfterParty + 1 end
        T.equal(npcCountAfterParty, npcCountBeforeParty,
            "community group formation creates no NPC records")
        PNC.DirectorConfig.Population.COMMUNITY_GROUP_MIN_POPULATION = oldCommunityMinimum

        PNC.PopulationDirector.LastResolved = resolved
        PNC.PopulationDirector.OnSettlementDestroyed(
            settlementResult.community, "test_destroyed", worldHour)
        T.truthy(PNC.PopulationSectors.Ensure(sectorID)
            .settlementGenerationCooldownUntil > worldHour,
            "settlement regeneration cooldown")
        T.truthy(PNC.HoomansWorldView.Registry.population.siteHistory[settlementLocation.id]
            .regenerationBlockedUntil > worldHour, "destroyed site history")

        local existingGroups = #PNC.AbstractGroups.List()
        SandboxVars.ProjectHoomans.NPCPopulation = 1
        local lowered = PNC.PopulationBudget.Calculate(PNC.PopulationSectors.Get(sectorID), {
            worldAge = worldHour, resolved = PNC.PopulationSandbox.Resolve(),
            playerCount = 1, activeSectorCount = 1 })
        T.equal(lowered.groups.deficit, 0, "lowered population suppresses generation")
        T.equal(#PNC.AbstractGroups.List(), existingGroups, "lowered population deletes nothing")
        SandboxVars.ProjectHoomans.NPCPopulation = 4

        local populationSnapshot = PNC.AbstractWorldTypes.NormalizeRegistry(
            PNC.Core.DeepCopy(PNC.HoomansWorldView.Registry)
        )
        PNC.HoomansWorldView.Registry = populationSnapshot
        PNC.HoomansWorldView.Loaded = true
        PNC.HoomansWorldView.Dirty = false
        T.truthy(PNC.HoomansWorldView.Registry.population.committedGenerationIds[
            groupPlan.generationID] == true, "committed id survives compatibility snapshot")
        T.equal(PNC.HoomansWorldView.Registry.population.worldSeedString,
            "PNC-TEST-WORLD-SEED", "engine world seed string persists")
        T.equal(PNC.HoomansWorldView.Registry.population.worldSeed, populationSeed,
            "hashed population seed persists")
        T.truthy((PNC.HoomansWorldView.Registry.population.starterAttempts or 0) > 0,
            "starter attempt diagnostics persist")

        players = { { getX = function() return 0 end, getY = function() return 0 end,
            getZ = function() return 0 end } }
        PNC.Registry.Data.npc_legacy_population = {
            id = "npc_legacy_population", alive = true, presenceState = "abstract",
            generation = { source = "WORLD_POPULATION_DIRECTOR" },
            runtime = { forceAbstract = true }, x = 10, y = 10, z = 0,
        }
        T.truthy(PNC.PopulationDirector.Initialize(true), "population director initializes")
        T.falsy(PNC.Registry.Data.npc_legacy_population.runtime.forceAbstract == true,
            "legacy director NPC is released to normal presence materialization")
        T.equal(PNC.PopulationDirector.BootstrapPhase, "WAITING_DRY",
            "bootstrap begins with grace")
        PNC.Scheduler.PumpJobs(PNC.PopulationDirector.StartupGraceUntil - 0.01)
        T.equal(PNC.PopulationDirector.BootstrapPhase, "WAITING_DRY",
            "startup grace prevents reconciliation")
        PNC.Scheduler.PumpJobs(PNC.PopulationDirector.StartupGraceUntil)
        T.equal(PNC.PopulationDirector.BootstrapPhase, "WAITING_GENERATION",
            "first post-grace reconciliation is dry")
        T.equal(PNC.GenerationQueue.Count("GROUP"), 0,
            "dry bootstrap does not queue groups")
        T.equal(PNC.GenerationQueue.Count("SETTLEMENT"), 0,
            "dry bootstrap does not queue settlements")
        PNC.Scheduler.PumpJobs(PNC.PopulationDirector.StartupGraceUntil
            + PNC.DirectorConfig.Population.BOOTSTRAP_RECONCILE_DELAY_HOURS)
        T.equal(PNC.PopulationDirector.BootstrapPhase, "COMPLETE",
            "live bootstrap follows dry reconciliation")
        T.truthy(#PNC.PopulationLog.GetEntries() > 0, "director log keeps entries")
        T.truthy(string.find(directorLogLines[1] or "", "%[PopulationDirector%]") ~= nil,
            "director log uses searchable prefix")

        local stressStarted = os.clock()
        PNC.GenerationQueue.Clear()
        PNC.PopulationSectors.RebuildIndexes()
        for sectorIndex = 1, 40 do
            local stressSectorID = "psector_" .. tostring(sectorIndex) .. "_10"
            PNC.PopulationSectors.MarkRelevant(stressSectorID, true)
            for groupIndex = 1, 3 do
                local id = "agroup_stress_" .. tostring(sectorIndex) .. "_"
                    .. tostring(groupIndex)
                local x, y = sectorIndex * 1000 + groupIndex * 10, 10100
                local group = PNC.AbstractWorldTypes.NormalizeGroup({ id = id,
                    groupType = groupIndex == 1 and "LOOTER" or "SCAVENGER",
                    memberIds = {}, state = "IDLE", mission = "SCAVENGE",
                    location = { id = "aloc_stress_" .. sectorIndex .. "_" .. groupIndex,
                        type = "TEMPORARY", x = x, y = y, z = 0 } }, id)
                PNC.HoomansWorldView.Registry.groupsByID[id] = group
                PNC.PopulationSectors.RegisterGroup(group)
            end
        end
        players = {
            { getX = function() return 1000 end, getY = function() return 10000 end,
                getZ = function() return 0 end },
            { getX = function() return 10000 end, getY = function() return 10000 end,
                getZ = function() return 0 end },
            { getX = function() return 20000 end, getY = function() return 10000 end,
                getZ = function() return 0 end },
            { getX = function() return 40000 end, getY = function() return 10000 end,
                getZ = function() return 0 end },
        }
        PNC.PopulationSectors.RefreshPlayers()
        local stressContext = { worldAge = worldHour, resolved = resolved,
            playerCount = 4, activeSectorCount = 4 }
        for _ = 1, 20 do
            PNC.PopulationReconciler.Run("GROUP", worldHour,
                PNC.DirectorConfig.Population.RECONCILE_SECTOR_BUDGET,
                stressContext, false)
        end
        T.truthy(PNC.GenerationQueue.Count("GROUP")
            <= PNC.DirectorConfig.Population.HARD_MAX_GENERATION_QUEUE,
            "stress queue stays bounded")
        T.truthy(PNC.PopulationSectors.Repair(16) <= 16,
            "stress index repair stays budgeted")
        T.truthy(os.clock() - stressStarted < 5, "stress accounting remains inexpensive")
    end)
end)

return T.finish("factions_communities.factions_communities_bravo")
