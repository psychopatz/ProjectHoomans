-- Consolidated ProjectHoomans domain test suite: combat_zombies/combat_zombies_charlie (18 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("combat_zombies.combat_zombies_charlie", function()
    T.test("melee_trait_resolution", function()
        -- uses shared kernel T
        local Registry = T.load(
            "ProjectHoomans", "shared", "PNC/Core/Traits/PNC_NPCTraitRegistry.lua")
        local Effects = T.load(
            "ProjectHoomans", "shared", "PNC/Core/Traits/PNC_NPCTraitEffects.lua")
        T.load(
            "ProjectHoomans", "shared", "PNC/Core/Traits/PNC_NPCTraitDefinitions.lua")

        PNC.Core = {
            IsAuthority = function() return true end,
        }
        PNC.Const = { MELEE_RANGE = 1.3 }
        PNC.Skills = {
            GetLevel = function(_, skill)
                return skill == "Strength" and 5 or 4
            end,
        }
        PNC.CombatResolution = PNC.CombatResolution or {}
        T.load(
            "ProjectHoomans", "shared",
            "PNC/Core/Combat/CombatResolution/PNC_CombatResolution_MeleeOutcome.lua")

        local ok, id = Registry.Register({
            id = "testmod:brawler",
            labelKey = "UI_Test_Trait_Brawler",
            descriptionKey = "UI_Test_Trait_Brawler_Description",
            effects = {
                personality = { aggression = 0.10, bravery = 0.05 },
                combat = {
                    melee = {
                        attackRateMultiplier = 1.20,
                        windupTimeMultiplier = 0.80,
                        hitChanceBias = -0.03,
                        pressureAccuracyBias = -0.02,
                    },
                },
            },
        })
        T.truthy(ok, "third-party melee trait registration")
        T.equal(id, "testmod:brawler", "melee trait ID is canonical")

        local record = {
            id = "melee_trait_npc",
            npcTraits = { [id] = true },
            runtime = {},
        }
        local modifiers = Effects.ResolveMeleeModifiers(record)
        T.near(modifiers.attackRateMultiplier, 1.20, 0.0001,
            "melee trait increases attack rate")
        T.near(modifiers.windupTimeMultiplier, 0.80, 0.0001,
            "melee trait shortens wind-up")
        T.near(modifiers.hitChanceBias, -0.026, 0.0001,
            "melee trait compounds aggression with accuracy")
        T.near(modifiers.pressureAccuracyBias, -0.014, 0.0001,
            "melee trait compounds bravery with pressure accuracy")
        T.equal(Effects.ResolveMeleeModifiers(record), modifiers,
            "melee modifiers are cached")

        local cooldown = PNC.CombatResolution.GetMeleeCooldown(
            record, 1200, modifiers, { actionDurationMs = 760 })
        T.near(cooldown, 1000, 0.0001,
            "melee attack rate changes cooldown")
        local hitDelay, duration = PNC.CombatResolution.GetMeleeTiming(
            320, 760, modifiers)
        T.near(hitDelay, 256, 0.0001,
            "melee wind-up multiplier changes hit delay")
        T.near(duration, 760, 0.0001,
            "faster melee wind-up preserves action duration")

        local profile = PNC.CombatResolution.BuildMeleeStrikeProfile(record, {
            distSq = 0.25,
        }, {
            modifiers = modifiers,
            skillID = "Axe",
            skillLevel = 4,
            strengthLevel = 5,
            pressureCount = 2,
        })
        T.truthy(profile.hitChance > 0 and profile.hitChance < 1,
            "melee profile produces a bounded hit chance")
        local hit, reason = PNC.CombatResolution.ResolveMeleeStrike(record, {}, {
            profile = { hitChance = 0.95 },
            roll = 0.96,
        })
        T.falsy(hit, "melee accuracy can miss")
        T.equal(reason, "melee_miss", "melee miss has an explicit reason")
        hit, reason = PNC.CombatResolution.ResolveMeleeStrike(record, {}, {
            profile = { hitChance = 0.95 },
            roll = 0.10,
        })
        T.truthy(hit, "melee accuracy can hit")
        T.equal(reason, "melee_hit", "melee hit has an explicit reason")

        Registry.Set(record, {})
        T.near(Effects.ResolveMeleeModifiers(record).attackRateMultiplier,
            1.0, 0.0001, "changing traits invalidates melee modifier cache")

        local invalid, invalidReason = Registry.Register({
            id = "testmod:invalid_melee",
            labelKey = "UI_Test_Trait_InvalidMelee",
            effects = {
                combat = { melee = { hitChanceBias = "not-a-number" } },
            },
        })
        T.falsy(invalid, "invalid melee effect definitions are rejected")
        T.contains(invalidReason, "invalid_combat_melee_hitChanceBias",
            "invalid melee registration explains the rejected field")
    end)

    T.test("necroa_zombie_flavor", function()
        -- uses shared kernel T
        local ZOMBIE_FLAVOR_FILE = T.path(
            "ProjectHoomans",
            "client",
            "PNC/Compatibility/Mods/Necroa/PNC_Necroa_ZombieCaptionAdapter.lua"
        )

        local now = 5000
        local updateCallback
        local sizeCalls = 0
        local zombies = {}
        local cell = {}

        getTimeInMillis = function() return now end
        ZombRand = function() return 0 end
        instanceof = function(object, className)
            return className == "IsoZombie" and object and object.isZombie == true
        end

        Events = {
            OnZombieUpdate = {
                Add = function(callback) updateCallback = callback end,
            },
            OnWeaponHitCharacter = {
                Add = function() end,
            },
        }

        local function makeZombie(x, hooman)
            local data = {}
            local zombie = {
                hooman = hooman,
                isZombie = true,
                lines = 0,
                isAlive = function() return true end,
                getX = function() return x end,
                getY = function() return 0 end,
                getZ = function() return 0 end,
                getCell = function() return cell end,
                getModData = function() return data end,
                addLineChatElement = function(self) self.lines = self.lines + 1 end,
            }
            zombies[#zombies + 1] = zombie
            return zombie
        end

        cell.getZombieList = function()
            return {
                size = function()
                    sizeCalls = sizeCalls + 1
                    return #zombies
                end,
                get = function(_, index) return zombies[index + 1] end,
            }
        end

        local hooman = makeZombie(1, true)
        local ordinary = makeZombie(3, false)
        makeZombie(100, false)

        PNC = {
            Compatibility = {
                Necroa = {
                    IsActive = function() return true end,
                    IsHoomansOwned = function(zombie)
                        return zombie and zombie.hooman == true
                    end,
                },
            },
        }

        T.load(ZOMBIE_FLAVOR_FILE)
        T.truthy(updateCallback, "Necroa zombie update callback registered")

        updateCallback(ordinary)
        T.equal(ordinary.lines, 1, "nearby Hoomans zombie receives native flavor text")
        T.equal(sizeCalls, 1, "first update performs one shared cell scan")

        now = 5100
        updateCallback(ordinary)
        T.equal(sizeCalls, 1, "updates inside the probe interval do not rescan the cell")

        now = 6000
        updateCallback(ordinary)
        T.equal(sizeCalls, 2, "one later interval performs one additional cell scan")
        T.equal(ordinary.lines, 1, "per-zombie speech cooldown prevents flavor flooding")
        T.equal(hooman.lines, 0, "Hoomans-owned zombies do not speak in the Necroa lane")
    end)

    T.test("npc_attack_commit_boundary", function()
        -- uses shared kernel T
        local detail = {
            outcome = "authorization_rejected",
            reason = "npc_target_not_allowed",
        }
        local applyCalls = 0

        PNC = {
            Core = {
                IsAuthority = function() return true end,
            },
            Const = {
                MELEE_RANGE = 1.3,
            },
            Combat = {
                Internal = {
                    AttackExecution = {},
                },
            },
            CombatResolution = {},
            CombatUnarmed = {},
            Perception = {},
            Skills = {
                AddXP = function() end,
            },
            Stamina = {
                SpendAttack = function() end,
            },
        }

        local records = {
            hostile = {
                id = "hostile",
                alive = true,
                x = 2,
                y = 0,
                z = 0,
            },
        }
        PNC.Registry = {
            Get = function(id) return records[id] end,
        }

        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Combat/AttackExecution/PNC_AttackExecution_Targeting.lua"
        )

        local targetRef = PNC.Combat.Internal.AttackExecution.captureTargetRef({
            kind = "npc",
            id = "hostile",
            x = 2,
            y = 0,
            z = 0,
            groupAlert = true,
            ownerDefense = true,
            alertSequence = 17,
            alertRadius = 8,
            alertOnly = false,
            immediateSelfDefense = true,
        })
        local resolvedTarget =
            PNC.Combat.Internal.AttackExecution.resolveActionTarget(targetRef)

        T.truthy(resolvedTarget, "NPC target resolves from the committed reference")
        T.truthy(resolvedTarget.groupAlert,
            "committed reference keeps group-alert evidence")
        T.truthy(resolvedTarget.ownerDefense,
            "committed reference keeps owner-defense evidence")
        T.equal(resolvedTarget.alertSequence, 17,
            "committed reference keeps the alert sequence")
        T.truthy(resolvedTarget.immediateSelfDefense,
            "committed reference keeps immediate self-defense evidence")

        local Resolution = PNC.CombatResolution
        local Internal = PNC.Combat.Internal
        local AttackExecution = Internal.AttackExecution
        local record = { id = "attacker", runtime = {} }

        Internal.resolveWeaponItem = function() return nil end
        AttackExecution.applyWeaponWear = function() end
        Resolution.ApplyTargetDamage = function()
            applyCalls = applyCalls + 1
            return false, "npc_damage_rejected", detail
        end

        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Combat/AttackExecution/PNC_AttackExecution_HitResolution.lua"
        )

        local applied, reason, returnedDetail =
            Internal.applyAttackActionHit(
                record,
                {},
                {
                    attackType = "melee",
                    attackKind = "melee",
                    damage = 8,
                    skillID = "Axe",
                },
                resolvedTarget
            )
        T.falsy(applied, "rejected NPC melee hit remains rejected")
        T.equal(reason, "npc_damage_rejected",
            "NPC melee hit keeps the stable rejection reason")
        T.equal(returnedDetail, detail,
            "NPC melee hit preserves the detailed damage result")

        Resolution.ApplyTargetDamage = function()
            applyCalls = applyCalls + 1
            return true, "hit_npc", { outcome = "wounded", damage = 12 }
        end
        local rangedApplied, rangedReason, rangedDetail =
            Internal.applyAttackActionHit(
                record,
                {},
                {
                    attackType = "ranged",
                    attackKind = "ranged",
                    ammoConsumed = true,
                    damage = 12,
                    skillID = "Aiming",
                },
                resolvedTarget
            )
        T.truthy(rangedApplied, "NPC ranged hit reaches the damage resolver")
        T.equal(rangedReason, "hit_npc",
            "NPC ranged hit keeps the applied reason")
        T.equal(rangedDetail.outcome, "wounded",
            "NPC ranged hit preserves the detailed damage result")
        T.equal(applyCalls, 2, "both NPC attack lanes call the damage resolver")
    end)

    T.test("npc_combat_audio_presentation", function()
        -- uses shared kernel T
        local emitted = {}
        local voices = {}

        PNC = {
            NPCVoice = {
                PlayLocal = function(_, suffix)
                    voices[#voices + 1] = suffix
                    return 1
                end,
            },
        }

        T.load(
            "ProjectHoomans",
            "client",
            "PNC/Audio/PNC_NPCCombatAudio.lua"
        )

        local body = {
            getEmitter = function()
                return {
                    playSound = function(_, sound)
                        emitted[#emitted + 1] = sound
                        return #emitted
                    end,
                }
            end,
        }

        local snapshot = {
            id = "npc-audio-test",
            liveBodyLease = 1,
            isFemale = false,
            visualState = {
                attackStartedAt = 100,
                attackAudio = {
                    sequence = 7,
                    swingSound = "AxeSwing",
                    voiceSuffix = "MeleeAttack",
                },
            },
        }

        local Audio = PNC.NPCCombatAudio
        T.truthy(Audio.Observe(snapshot, body), "combat audio snapshot is observed")
        T.truthy(Audio.Observe(snapshot, body), "repeated snapshot is safe")
        T.equal(#emitted, 1, "swing sound is played once")
        T.equal(emitted[1], "AxeSwing", "weapon swing sound is presented")
        T.equal(#voices, 1, "attack voice is played once")
        T.equal(voices[1], "MeleeAttack", "attack voice suffix is presented")

        snapshot.visualState.attackAudio.hitSequence = 1
        snapshot.visualState.attackAudio.hitSound = "AxeZombieHit"
        T.truthy(Audio.Observe(snapshot, body), "hit audio snapshot is observed")
        T.truthy(Audio.Observe(snapshot, body), "repeated hit snapshot is safe")
        T.equal(#emitted, 2, "hit sound is played once")
        T.equal(emitted[2], "AxeZombieHit", "weapon zombie hit sound is presented")
    end)

    T.test("npc_melee_builtins", function()
        -- uses shared kernel T
        local Registry = T.load(
            "ProjectHoomans", "shared", "PNC/Core/Traits/PNC_NPCTraitRegistry.lua")
        local Effects = T.load(
            "ProjectHoomans", "shared", "PNC/Core/Traits/PNC_NPCTraitEffects.lua")
        T.load(
            "ProjectHoomans", "shared", "PNC/Core/Traits/PNC_NPCTraitDefinitions.lua")

        local expected = {
            "pnc_brawler",
            "pnc_disciplined_fighter",
            "pnc_reckless",
            "pnc_cautious_fighter",
            "pnc_berserker",
            "pnc_cowardly",
            "pnc_veteran",
            "pnc_nervous_fighter",
            "pnc_patient",
            "pnc_hasty",
            "pnc_scrapper",
            "pnc_peacemaker",
        }

        for _, id in ipairs(expected) do
            local definition = Registry.GetDefinition(id)
            T.truthy(definition, id .. " is registered")
            T.truthy(definition.labelKey, id .. " has a label key")
            T.truthy(definition.descriptionKey, id .. " has a description key")
            T.truthy(definition.iconPath, id .. " has a placeholder icon")
            T.truthy(definition.effects
                and definition.effects.combat
                and definition.effects.combat.melee,
                id .. " exposes melee effects")
            T.truthy(definition.generation
                and definition.generation.group
                and tonumber(definition.generation.weight) > 0,
                id .. " participates in registry-driven generation")
        end

        local selected = Registry.ResolveSet({
            pnc_brawler = true,
            pnc_disciplined_fighter = true,
        })
        T.truthy(selected.pnc_brawler ~= selected.pnc_disciplined_fighter,
            "brawler and disciplined fighter are mutually exclusive")

        local brawler = Effects.ResolveMeleeModifiers({
            npcTraits = { pnc_brawler = true },
            runtime = {},
        })
        T.near(brawler.attackRateMultiplier, 1.12, 0.0001,
            "brawler uses the authored attack-rate multiplier")
        T.near(brawler.windupTimeMultiplier, 0.94, 0.0001,
            "brawler uses the authored wind-up multiplier")
        T.truthy(brawler.hitChanceBias > 0,
            "brawler compounds a positive melee hit bias")
    end)

    T.test("npc_trait_melee_debug", function()
        -- uses shared kernel T
        local Registry = T.load(
            "ProjectHoomans", "shared", "PNC/Core/Traits/PNC_NPCTraitRegistry.lua")
        T.load(
            "ProjectHoomans", "shared", "PNC/Core/Traits/PNC_NPCTraitDefinitions.lua")
        local Model = T.load(
            "ProjectHoomans", "client", "PNC/UI/PNC_NPCTraitDebugModel.lua")

        local ok, id = Registry.Register({
            id = "debugmod:melee_trait",
            labelKey = "UI_DebugMod_Trait_Melee",
            effects = {
                combat = {
                    melee = {
                        attackRateMultiplier = 1.20,
                        windupTimeMultiplier = 0.85,
                        hitChanceBias = -0.04,
                        pressureAccuracyBias = 0.03,
                    },
                },
            },
        })
        T.truthy(ok, "debug melee trait registration succeeds")

        local definition = Registry.GetDefinition(id)
        local rows = {}
        for _, row in ipairs(Model.BuildRows(definition)) do
            rows[#rows + 1] = row.label .. "=" .. row.value
        end
        local detail = table.concat(rows, "\n")
        T.contains(detail, "Combat / Melee / Attack rate=x1.20 (+20%)",
            "debug details format melee cadence")
        T.contains(detail, "Combat / Melee / Wind-up time=x0.85 (-15%)",
            "debug details format melee wind-up")
        T.contains(detail, "Combat / Melee / Hit chance=-4.00 percentage points",
            "debug details format melee accuracy")
        T.contains(detail, "Combat / Melee / Pressure accuracy=+3.00 percentage points",
            "debug details format melee pressure accuracy")
    end)

    T.test("presence_follow_combat", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local SHARED = T.path("ProjectHoomans", "shared", "")
        local nearestDistSq = 400

        PNC = {
            Core = { Now = function() return 100 end },
            Const = {
                ORDER_FOLLOW = "follow",
                PRESENCE_LIVE = "live",
                PRESENCE_ABSTRACT = "abstract",
                ABSTRACT_DISTANCE = 10,
            },
            BehaviorCommon = {},
            Presence = { Internal = {
                FindNearestPlayer = function()
                    return { distSq = nearestDistSq }
                end,
            } },
        }

        T.load(SHARED .. "PNC/Core/Behaviors/PNC_Behavior_Common.lua")
        T.load(SHARED .. "PNC/Core/Presence/PNC_Presence/PNC_Presence_Decisions.lua")

        local Decisions = PNC.Presence
        local followCombat = {
            orderSpec = { kind = "follow" },
            presenceState = "live",
            runtime = {
                target = { kind = "zombie", zombieId = 11 },
                followState = { mode = "combat" },
            },
        }
        local followMoving = {
            orderSpec = { kind = "follow" },
            presenceState = "live",
            runtime = {
                target = { kind = "zombie", zombieId = 11 },
                followState = { mode = "moving" },
            },
        }
        local workCombat = {
            orderSpec = { kind = "work" },
            presenceState = "live",
            runtime = {
                target = { kind = "zombie", zombieId = 11 },
                followState = { mode = "combat" },
            },
        }

        T.equal(
            Decisions.ShouldAbstract(followCombat),
            true,
            "active follow combat may cross the abstract distance boundary"
        )
        T.equal(
            Decisions.ShouldAbstract(followMoving),
            true,
            "stale follow target bypassed the hard live-body envelope"
        )
        T.equal(
            Decisions.ShouldAbstract(workCombat),
            true,
            "non-follow combat bypassed the hard live-body envelope"
        )

        nearestDistSq = 25
        T.equal(
            Decisions.ShouldAbstract(followMoving),
            false,
            "near follow target lost live-body protection"
        )
        T.equal(
            Decisions.ShouldAbstract(workCombat),
            false,
            "near non-follow combat lost live-body protection"
        )
    end)

    T.test("production_skill_specialization", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local function item(fullType)
            return { getFullName = function() return fullType end }
        end

        local function resource(fullType, amount, consumed)
            return {
                getPossibleInputItems = function() return { item(fullType) } end,
                getPossibleResultItems = function() return { item(fullType) } end,
                getIntAmount = function() return amount or 1 end,
                isKeep = function() return consumed == false end,
                isTool = function() return false end,
                isAutomationOnly = function() return false end,
            }
        end

        local weldingPerk = { getId = function() return "MetalWelding" end }
        local recipe = {
            getScriptObjectFullType = function() return "Base.TestForgeRecipe" end,
            getName = function() return "Test Forge Recipe" end,
            getTranslationName = function() return "Test Forge Recipe" end,
            getModuleName = function() return "Base" end,
            getCategory = function() return "Metalwork" end,
            getInputs = function() return { resource("Base.Iron", 1, true) } end,
            getOutputs = function() return { resource("Base.Knife", 1, true) } end,
            getRequiredSkillCount = function() return 0 end,
            getTags = function() return { "forge" } end,
            getXPAwardCount = function() return 1 end,
            getXPAward = function() return {
                getPerk = function() return weldingPerk end,
                getAmount = function() return 5 end,
            } end,
            getTime = function() return 100 end,
            needToBeLearn = function() return true end,
        }

        PNC = { Core = { DeepCopy = function(value) return value end } }
        local Catalog = require "PNC/Core/Production/PNC_RecipeCatalog"
        local ok, diagnostics = Catalog.Commands.Rebuild({ recipe })
        T.truthy(ok, "recipe catalog rebuild")
        T.equal(diagnostics.normalized, 1, "recipe catalog count")
        local descriptor = Catalog.Queries.Get("Base.TestForgeRecipe")
        T.truthy(descriptor, "recipe descriptor")
        T.equal(descriptor.productionSkillId, "Welding",
            "vanilla XP skill is normalized to the crafting skill catalog")
        T.equal(descriptor.xpAwards[1].skillId, "Welding", "XP award skill")

        local Definitions = require "PNC/Core/Production/WorkDefinition/PNC_WorkDefinitions"
        local station = Definitions.GetStationForRecipe(descriptor, "CRAFT")
        T.equal(station.id, "forge", "forge tag routes to direct workstation")
        local profile = Definitions.GetStationSkillProfile("forge")
        T.equal(profile[1], "Welding", "station profile follows recipe XP")

        PNC.Skills = { GetLevel = function(record, skillId)
            return tonumber(record.skills and record.skills[skillId]) or 0
        end }
        PNC.Registry = { Data = {} }
        function PNC.Registry.ForEach(callback)
            for _, record in pairs(PNC.Registry.Data) do callback(record) end
        end
        PNC.WorkService = { ClaimsByWorker = {}, Internal = {} }
        require "PNC/Production/WorkService/PNC_WorkService_WorkLocation"
        require "PNC/Production/WorkService/PNC_WorkService_Core"
        PNC.Registry.Data.low = { id = "low", alive = true,
            affiliation = { factionID = "f1", communityID = "c1" },
            skills = { Welding = 1 }, runtime = {} }
        PNC.Registry.Data.high = { id = "high", alive = true,
            affiliation = { factionID = "f1", communityID = "c1" },
            skills = { Welding = 6 }, runtime = {} }
        local worker = PNC.WorkService.Internal.findWorker({
            operation = "CRAFT", factionId = "f1", colonyId = "c1", baseId = "b1",
            requiredSkills = {}, productionSkillId = "Welding",
        })
        T.equal(worker.id, "high", "worker selection prefers the XP specialization")
    end)

    T.test("profiler_combat_markers", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PsychopatzCore = nil
        local Bootstrap = require "PsychopatzCore/Profiler/PsychopatzProfilerBootstrap"
        Bootstrap.mode = "BASIC"
        local Profiler = require "PsychopatzCore/Profiler/PsychopatzProfiler"
        local now = 0
        local function callback(name)
            return function() return name end
        end

        Profiler.Start("BASIC", {
            nowMs = function() return now end,
            sourceType = function() return "test" end,
        })

        PNC = {
            Core = { Now = function() return now end },
            Server = {
                Internal = { ProcessRecord = callback("process_record") },
                InstallProfilerWrappers = function(wrap)
                    wrap(PNC.Server.Internal, "ProcessRecord", "Server.Update.NPC.ProcessRecord")
                end,
            },
            Registry = { Data = {}, LiveByID = {}, DirtyByID = {} },
            WorldCensus = { OrdinaryZombies = {}, ManagedBodies = {} },
            Scheduler = { PopDue = callback("pop_due"), PumpJobs = callback("pump_jobs"),
                Schedule = callback("schedule"), Buckets = {} },
            SpatialIndex = { Rebuild = callback("rebuild"), QueryZombies = callback("query_zombies"),
                UpdateNPC = callback("update_npc") },
            Perception = {
                GetZombieFrame = callback("zombie_frame"),
                GetVisibleZombieEntries = callback("visible_entries"),
                CountZombiesInFrame = callback("frame_count"),
                FindImmediateZombieThreat = callback("immediate_threat"),
                FindNearestEnemyZombie = callback("nearest_zombie"),
            },
            BehaviorSystem = { Tick = callback("behavior_tick") },
            BehaviorHostile = { Tick = callback("hostile_tick") },
            BehaviorCombat = {
                TickCommittedAction = callback("committed_action"),
                TickEngage = callback("engage"),
            },
            BehaviorTargeting = {
                ResolveImmediateZombieThreat = callback("resolve_immediate"),
                UpdateTargetFromWorld = callback("target_refresh"),
            },
            Combat = {
                PumpAttackAction = callback("attack_pump"),
                Internal = { applyAttackActionHit = callback("attack_hit") },
                InstallProfilerWrappers = function(wrap)
                    wrap(PNC.Combat.Internal, "applyAttackActionHit",
                        "ProjectHoomans.Server.Update.NPC.Combat.AttackHitResolution")
                end,
            },
            CombatEngagement = { Tick = callback("engagement") },
            CombatTactics = {
                PreAttackDecision = callback("pre_attack"),
                Internal = {
                    AssessThreat = callback("assess_threat"),
                    BuildZombieThreatCentroid = callback("threat_centroid"),
                },
                InstallProfilerWrappers = function(wrap)
                    wrap(PNC.CombatTactics.Internal, "AssessThreat",
                        "ProjectHoomans.Server.Update.NPC.Combat.ThreatAssessment")
                    wrap(PNC.CombatTactics.Internal, "BuildZombieThreatCentroid",
                        "ProjectHoomans.Server.Update.NPC.Combat.ThreatCentroid")
                end,
            },
            CombatDefense = { Refresh = callback("defense") },
            Stamina = {
                Update = callback("stamina_update"),
                ApplyMovementDrain = callback("movement_drain"),
                BuildMovementProfile = callback("movement_profile"),
                BuildSnapshot = callback("stamina_snapshot"),
                CanSpendAttack = callback("attack_check"),
                SpendAttack = callback("attack_spend"),
            },
            Equipment = { Describe = callback("equipment") },
            Inventory = { BuildSummaryPayload = callback("inventory") },
            Skills = { BuildSnapshot = callback("skills") },
            Identity = { RollAppearance = callback("appearance") },
            NPCWounds = { BuildSnapshot = callback("wounds") },
            Firearms = { BuildDebugState = callback("firearms") },
            BehaviorTreatment = { BuildSnapshot = callback("treatment") },
            Treatment = { BuildMedicalCareSnapshot = callback("medical") },
            ZombieAggro = {
                Pump = callback("aggro_pump"),
                RefreshActiveSet = callback("aggro_refresh"),
                ActiveSet = { order = {}, holes = 0 },
            },
            Network = {
                BroadcastRecord = callback("broadcast"),
                BuildSnapshot = callback("full_snapshot"),
                BuildPresenceDelta = callback("presence_delta"),
                FlushRosterDeltas = callback("flush_roster"),
                QueuePeriodicRoster = callback("periodic_roster"),
                Internal = {
                    QueueBroadcastRoster = callback("queue_broadcast"),
                    CollectRecordRecipients = callback("recipients"),
                    BuildRecordPayload = callback("build_payload"),
                    SendRecordPayload = callback("send_payload"),
                },
                InstallServerProfilerWrappers = function(wrap)
                    wrap(PNC.Network.Internal, "QueueBroadcastRoster", "Network.BroadcastRecord.QueueRoster")
                    wrap(PNC.Network.Internal, "CollectRecordRecipients", "Network.BroadcastRecord.FindRecipients")
                    wrap(PNC.Network.Internal, "BuildRecordPayload", "Network.BroadcastRecord.BuildPayload")
                    wrap(PNC.Network.Internal, "SendRecordPayload", "Network.BroadcastRecord.SendPayload")
                end,
            },
        }

        local targets = {
            { PNC.Server.Internal, "ProcessRecord", "ProjectHoomans.Server.Update.NPC.ProcessRecord" },
            { PNC.Network, "BuildSnapshot", "ProjectHoomans.Network.Snapshot.Full" },
            { PNC.Network, "BuildPresenceDelta", "ProjectHoomans.Network.Snapshot.PresenceDelta" },
            { PNC.Equipment, "Describe", "ProjectHoomans.Network.Snapshot.Equipment" },
            { PNC.Inventory, "BuildSummaryPayload", "ProjectHoomans.Network.Snapshot.Inventory" },
            { PNC.Skills, "BuildSnapshot", "ProjectHoomans.Network.Snapshot.Skills" },
            { PNC.Identity, "RollAppearance", "ProjectHoomans.Network.Snapshot.Appearance" },
            { PNC.NPCWounds, "BuildSnapshot", "ProjectHoomans.Network.Snapshot.Wounds" },
            { PNC.Firearms, "BuildDebugState", "ProjectHoomans.Network.Snapshot.Firearms" },
            { PNC.BehaviorTreatment, "BuildSnapshot", "ProjectHoomans.Network.Snapshot.Treatment" },
            { PNC.Treatment, "BuildMedicalCareSnapshot", "ProjectHoomans.Network.Snapshot.Medical" },
            { PNC.BehaviorHostile, "Tick", "ProjectHoomans.Server.Update.NPC.Combat.Hostile" },
            { PNC.BehaviorCombat, "TickCommittedAction", "ProjectHoomans.Server.Update.NPC.Combat.CommittedAction" },
            { PNC.BehaviorCombat, "TickEngage", "ProjectHoomans.Server.Update.NPC.Combat.Engage" },
            { PNC.CombatEngagement, "Tick", "ProjectHoomans.Server.Update.NPC.Combat.Engagement" },
            { PNC.CombatTactics, "PreAttackDecision", "ProjectHoomans.Server.Update.NPC.Combat.PreAttackDecision" },
            { PNC.CombatTactics.Internal, "AssessThreat", "ProjectHoomans.Server.Update.NPC.Combat.ThreatAssessment" },
            { PNC.CombatTactics.Internal, "BuildZombieThreatCentroid", "ProjectHoomans.Server.Update.NPC.Combat.ThreatCentroid" },
            { PNC.Combat, "PumpAttackAction", "ProjectHoomans.Server.Update.NPC.Combat.AttackPump" },
            { PNC.Combat.Internal, "applyAttackActionHit", "ProjectHoomans.Server.Update.NPC.Combat.AttackHitResolution" },
            { PNC.CombatDefense, "Refresh", "ProjectHoomans.Server.Update.NPC.Combat.Defense" },
            { PNC.BehaviorTargeting, "ResolveImmediateZombieThreat", "ProjectHoomans.Server.Update.NPC.Combat.ImmediateThreat" },
            { PNC.BehaviorTargeting, "UpdateTargetFromWorld", "ProjectHoomans.Server.Update.NPC.Combat.TargetRefresh" },
            { PNC.Perception, "FindImmediateZombieThreat", "ProjectHoomans.Server.Update.NPC.Combat.ImmediateThreat.Scan" },
            { PNC.Perception, "FindNearestEnemyZombie", "ProjectHoomans.Server.Update.NPC.Combat.TargetSearch" },
            { PNC.Perception, "GetVisibleZombieEntries", "ProjectHoomans.Server.Update.NPC.Combat.VisibilityScan" },
            { PNC.Perception, "CountZombiesInFrame", "ProjectHoomans.Server.Update.NPC.Combat.FrameZombieCount" },
            { PNC.SpatialIndex, "QueryZombies", "ProjectHoomans.Server.Update.NPC.Combat.SpatialZombieQuery" },
            { PNC.ZombieAggro, "RefreshActiveSet", "ProjectHoomans.Server.Update.NPC.Combat.ZombieAggro.RefreshActiveSet" },
            { PNC.Stamina, "ApplyMovementDrain", "ProjectHoomans.Server.Update.NPC.Stamina.MovementDrain" },
            { PNC.Stamina, "BuildMovementProfile", "ProjectHoomans.Server.Update.NPC.Stamina.MovementProfile" },
            { PNC.Stamina, "BuildSnapshot", "ProjectHoomans.Server.Update.NPC.Stamina.Snapshot" },
            { PNC.Stamina, "CanSpendAttack", "ProjectHoomans.Server.Update.NPC.Stamina.AttackCheck" },
            { PNC.Stamina, "SpendAttack", "ProjectHoomans.Server.Update.NPC.Stamina.AttackSpend" },
            { PNC.Network.Internal, "BuildRecordPayload", "ProjectHoomans.Network.BroadcastRecord.BuildPayload" },
        }

        local originals = {}
        local coarseMetrics = {
            ["ProjectHoomans.Network.Snapshot.Full"] = true,
            ["ProjectHoomans.Network.Snapshot.PresenceDelta"] = true,
        }
        local i
        for i = 1, #targets do
            originals[i] = {
                callback = targets[i][1][targets[i][2]],
                returnValue = targets[i][1][targets[i][2]](),
            }
        end

        local Integration = require "PNC/Integrations/PNC_PsychopatzProfiler"
        Integration.InstallServer()

        -- Default coarse mode must not wrap deep combat/stamina/snapshot-detail functions.
        for i = 1, #targets do
            local owner = targets[i][1]
            local key = targets[i][2]
            local metric = targets[i][3]
            if coarseMetrics[metric] then
                T.truthy(owner[key] ~= originals[i].callback, metric .. " coarse target not installed")
            else
                T.equal(owner[key], originals[i].callback, metric .. " wrapped in default coarse mode")
            end
        end
        Profiler.Stop()
        for i = 1, #targets do
            T.equal(targets[i][1][targets[i][2]], originals[i].callback, targets[i][3] .. " coarse stop restore")
        end

        -- Explicit deep mode installs all deep combat markers and restores on expiry and stop.
        now = 0
        Profiler.Start("BASIC", {
            nowMs = function() return now end,
            sourceType = function() return "test" end,
        }, {
            performanceDepth = "deep",
            deepDurationMs = 20000,
            capture = { performance = true },
        })
        Integration.ApplyCaptureConfig({ mode = "BASIC" })
        Integration.InstallServer()

        for i = 1, #targets do
            local owner = targets[i][1]
            local key = targets[i][2]
            local metric = targets[i][3]
            T.truthy(owner[key] ~= originals[i].callback, metric .. " was not installed")
            T.equal(owner[key](), originals[i].returnValue,
                metric .. " changed the wrapped return value")
        end

        now = 1000
        Profiler.Sample(1000)
        local metrics = Profiler.GetMetrics("timer", "ProjectHoomans")
        local seen = {}
        for i = 1, #metrics do seen[metrics[i].name] = true end
        for i = 1, #targets do
            T.truthy(seen[targets[i][3]], targets[i][3] .. " was not recorded")
        end

        now = 20000
        Profiler.Sample(1000)
        for i = 1, #targets do
            local metric = targets[i][3]
            if not coarseMetrics[metric] then
                T.equal(targets[i][1][targets[i][2]], originals[i].callback,
                    metric .. " was not restored on deep expiry")
            end
        end

        Profiler.Stop()
        for i = 1, #targets do
            T.equal(targets[i][1][targets[i][2]], originals[i].callback,
                targets[i][3] .. " was not restored")
        end
    end)

    T.test("ranged_attack_outcome", function()
        -- uses shared kernel T
        local effects = 0
        local damages = 0

        PNC = {
            Core = {
                IsAuthority = function() return true end,
            },
            Const = { RANGED_RANGE = 8.5 },
            Skills = {
                AddXP = function() end,
            },
            Stamina = {
                SpendAttack = function() end,
            },
            Perception = {},
            CombatUnarmed = {},
            Combat = { Internal = { AttackExecution = {} } },
            CombatResolution = {},
            FirearmEffects = {
                Emit = function() effects = effects + 1 end,
            },
        }

        T.load(
            "ProjectHoomans", "shared",
            "PNC/Core/Traits/PNC_NPCTraitRegistry.lua")
        T.load(
            "ProjectHoomans", "shared",
            "PNC/Core/Traits/PNC_NPCTraitEffects.lua")
        T.load(
            "ProjectHoomans", "shared",
            "PNC/Core/Combat/CombatResolution/PNC_CombatResolution_RangedOutcome.lua")

        local Resolution = PNC.CombatResolution
        local Internal = PNC.Combat.Internal
        local AttackExecution = Internal.AttackExecution
        Resolution.ApplyTargetDamage = function()
            damages = damages + 1
            return true, "hit_player"
        end
        Internal.resolveWeaponItem = function() return nil end
        AttackExecution.applyWeaponWear = function() end

        T.load(
            "ProjectHoomans", "shared",
            "PNC/Core/Combat/AttackExecution/PNC_AttackExecution_HitResolution.lua")

        local record = { id = "outcome_test", runtime = {} }
        local target = { kind = "player", player = {} }
        local missAction = {
            attackType = "ranged",
            attackKind = "ranged",
            ammoConsumed = true,
            rangedShotProfile = { hitChance = 0.05 },
        }
        local hitAction = {
            attackType = "ranged",
            attackKind = "ranged",
            ammoConsumed = true,
            rangedShotProfile = { hitChance = 0.95 },
        }

        ZombRandFloat = function() return 1 end
        local missed, missReason = Internal.applyAttackActionHit(
            record, {}, missAction, target)
        T.falsy(missed, "an inaccurate ranged shot does not apply damage")
        T.equal(missReason, "ranged_miss", "ranged misses are reported explicitly")
        T.equal(effects, 1, "a miss still emits the firearm effect")
        T.equal(damages, 0, "a miss never reaches target damage")

        Internal.applyAttackActionHit(record, {}, missAction, target)
        T.equal(effects, 1, "a committed shot is rolled only once")

        ZombRandFloat = function() return 0 end
        local hit, hitReason = Internal.applyAttackActionHit(
            record, {}, hitAction, target)
        T.truthy(hit, "an accurate ranged shot applies damage")
        T.equal(hitReason, "hit_player", "successful ranged damage keeps its reason")
        T.equal(effects, 2, "a successful shot emits the firearm effect")
        T.equal(damages, 1, "a successful shot reaches target damage")
    end)

    T.test("recent_attacker_resolution", function()
        -- uses shared kernel T
        local FILE = T.path("ProjectHoomans", "shared", "PNC/Core/")
            .. "Perception/PNC_Perception.lua"

        local now = 1000
        local enemy = true

        local function body(x, y)
            return {
                isZombie = function() return true end,
                getX = function() return x end,
                getY = function() return y end,
                getZ = function() return 0 end,
                isDead = function() return false end,
                isAlive = function() return true end,
            }
        end

        local npcBody = body(12, 10)
        local playerBody = body(13, 10)
        local zombieBody = body(14, 10)
        local npcRecord = {
            id = "enemy-npc",
            alive = true,
            x = 12,
            y = 10,
            z = 0,
        }

        PNC = {
            Const = {
                TARGET_RECENT_ATTACKER_MS = 5000,
                TARGET_IMMEDIATE_THREAT_RADIUS = 6,
                ZOMBIE_ATTACKER_OBSERVATION_MS = 1500,
                ROAM_TARGET_RADIUS = 12,
                ZOMBIE_TARGET_RADIUS = 12,
            },
            Core = {
                Now = function() return now end,
                DistanceSq = function(ax, ay, bx, by)
                    return ((ax - bx) ^ 2) + ((ay - by) ^ 2)
                end,
                ResolvePlayerByOnlineID = function(id)
                    return id == 42 and playerBody or nil
                end,
                ResolvePlayerByUsername = function(name)
                    return name == "attacker" and playerBody or nil
                end,
            },
            SpatialIndex = {
                FindZombieByID = function(id)
                    return id == "zed-1" and zombieBody or nil
                end,
            },
            Registry = {
                Get = function(id)
                    return id == npcRecord.id and npcRecord or nil
                end,
                GetLiveZombie = function(id)
                    return id == npcRecord.id and npcBody or nil
                end,
            },
            Relationships = {
                AreNPCsEnemies = function()
                    return enemy
                end,
            },
            Stealth = {},
            Perception = {},
        }

        T.load(FILE)

        local record = {
            id = "traveler",
            x = 10,
            y = 10,
            z = 0,
            runtime = {},
        }

        T.truthy(PNC.Perception.RememberAttacker(record, {
            attackerKind = "npc",
            attackerID = "enemy-npc",
        }, now), "NPC attacker was not remembered")
        local target = PNC.Perception.ResolveRecentAttacker(record, now)
        T.truthy(target and target.kind == "npc" and target.id == "enemy-npc", "hostile NPC attacker was not resolved")
        T.truthy(target.distSq == 4 and target.threatening == true, "NPC attacker target metadata was incomplete")

        enemy = false
        T.truthy(PNC.Perception.ResolveRecentAttacker(record, now) == nil, "friendly NPC damage became a combat target")
        enemy = true

        T.truthy(PNC.Perception.RememberAttacker(record, {
            attackerKind = "player",
            attackerOnlineID = 42,
            attackerUsername = "attacker",
        }, now), "player attacker was not remembered")
        target = PNC.Perception.ResolveRecentAttacker(record, now)
        T.truthy(target and target.kind == "player" and target.player == playerBody, "player attacker was not resolved")

        T.truthy(PNC.Perception.RememberAttacker(record, {
            attackerKind = "zombie",
            attackerZombieId = "zed-1",
        }, now), "zombie attacker was not remembered")
        target = PNC.Perception.ResolveRecentAttacker(record, now)
        T.truthy(target and target.kind == "zombie" and target.zombieId == "zed-1", "zombie attacker was not resolved")

        record.hostility = { attackZombies = false, attackNPCs = false }
        target = PNC.Perception.ResolveRoamingTarget(record, 12)
        T.truthy(target and target.zombieId == "zed-1",
            "roaming self-defense ignored a recent zombie attacker")
        target = PNC.Perception.ResolveCompanionTarget(record)
        T.truthy(target and target.zombieId == "zed-1",
            "companion self-defense ignored a recent zombie attacker")
        target = PNC.Perception.ResolveHostileTarget(record)
        T.truthy(target and target.zombieId == "zed-1",
            "hostile resolver ignored a recent zombie attacker")

        now = 7000
        T.truthy(PNC.Perception.ResolveRecentAttacker(record, now) == nil, "expired attacker remained active")
        T.truthy(record.runtime.recentThreat == nil, "expired attacker state was not cleared")

        -- MP coordinate pursuit intentionally leaves zombie:getTarget() unset. The
        -- server-side ZombieAggro observation must still trigger visible self-defense.
        record.runtime.zombieAttacker = {
            zombieId = "zed-1",
            observedAt = now,
            phase = "pursuit",
            distSq = 16,
        }
        PNC.Perception.CanSeeWorldObject = function(_, candidate)
            return candidate == zombieBody, "clear"
        end
        target = PNC.Perception.FindImmediateZombieThreat(record, 6)
        T.truthy(target and target.zombieId == "zed-1",
            "fresh MP zombie pursuit observation was not acquired")
        T.truthy(target.threatening == true,
            "observed MP pursuer was not marked as an active threat")
        target = PNC.Perception.ResolveRoamingTarget(record, 12)
        T.truthy(target and target.zombieId == "zed-1",
            "neutral roamer ignored an authoritative MP zombie pursuer")

        now = now + 1501
        T.truthy(PNC.Perception.FindImmediateZombieThreat(record, 6) == nil,
            "stale MP zombie pursuit observation remained actionable")
    end)

    T.test("server_health_combat_command_handler", function()
        -- uses shared kernel T
        local SERVER_ROOT = T.path("ProjectHoomans", "server", "")
        T.addPackagePaths()

        local player = {
            access = "",
            getAccessLevel = function(self) return self.access end,
        }
        local revived
        local bandaged
        local hit

        PNC = {
            Const = {
                CMD_REVIVE = "Revive",
                CMD_BANDAGE = "Bandage",
                CMD_PLAYER_WEAPON_HIT = "PlayerWeaponHit",
            },
            Revive = {
                Try = function(receivedPlayer, id)
                    revived = { player = receivedPlayer, id = id }
                end,
            },
            Treatment = {
                TryBandage = function(receivedPlayer, id, partId, options)
                    bandaged = {
                        player = receivedPlayer,
                        id = id,
                        partId = partId,
                        options = options,
                    }
                end,
            },
            PlayerDamage = {
                HandleClientReport = function(receivedPlayer, args)
                    hit = { player = receivedPlayer, args = args }
                end,
            },
        }

        isServer = function() return true end

        local Router = require "PNC/Networking/PNC_ServerCommandRouter"
        require "PNC/Networking/Handlers/PNC_ServerHealthCombatCommandHandler"

        T.equal(Router.Handle("Revive", player, { id = "npc-1" }), true,
            "revive handled")
        T.equal(revived.player, player, "revive player")
        T.equal(revived.id, "npc-1", "revive id")

        revived = nil
        T.equal(Router.Handle("Revive", player, nil), true,
            "malformed revive consumed")
        T.equal(revived, nil, "malformed revive invoked service")

        local normalArgs = {
            id = "npc-2",
            partId = 4,
            debugFree = true,
            bandageType = "Base.Bandage",
        }
        T.equal(Router.Handle("Bandage", player, normalArgs), true,
            "bandage handled")
        T.equal(bandaged.options.consumeItem, true,
            "non-admin debug-free bandage consumed no item")
        T.equal(bandaged.options.bandageType, "Base.Bandage",
            "bandage type changed")

        player.access = "AdMiN"
        Router.Handle("Bandage", player, normalArgs)
        T.equal(bandaged.options.consumeItem, false,
            "admin debug-free bandage consumed item")

        bandaged = nil
        Router.Handle("Bandage", player, { id = "npc-2" })
        T.equal(bandaged, nil, "malformed bandage invoked service")

        local hitArgs = { id = "npc-3", damage = 7 }
        T.equal(Router.Handle("PlayerWeaponHit", player, hitArgs), true,
            "player hit handled")
        T.equal(hit.player, player, "player hit player")
        T.equal(hit.args, hitArgs, "player hit payload identity")

        Router.Handle("PlayerWeaponHit", player, nil)
        T.equal(type(hit.args), "table", "nil player hit payload not normalized")

        isServer = function() return false end
        isDebugEnabled = function() return true end
        T.equal(Router.CanUseDebug(player), true, "SP debug flag ignored")
        isDebugEnabled = nil
        getCore = function()
            return { getDebug = function() return true end }
        end
        T.equal(Router.CanUseDebug(player), true, "SP core debug flag ignored")
    end)

    T.test("server_zombie_kill_bridge", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "server" },
            { "ProjectHoomans", "shared" },
            { "PsychopatzCore", "common" },
        })

        local hitCalls = 0
        local deathCalls = 0
        local logs = {}
        local player = {
            kind = "player",
            getOnlineID = function() return 7 end,
            getUsername = function() return "tester" end,
            getZombieKills = function() return 12 end,
        }
        local zombie = {
            kind = "zombie",
            getOnlineID = function() return 42 end,
            getPersistentOutfitID = function() return 99 end,
            isDead = function() return true end,
            getHealth = function() return 0 end,
            getAttackedBy = function() return nil end,
        }

        isClient = function() return false end
        isServer = function() return true end
        instanceof = function(value, className)
            return (className == "IsoPlayer" and value.kind == "player")
                or (className == "IsoZombie" and value.kind == "zombie")
        end

        PNC = {
            Core = { LogInfo = function(message) logs[#logs + 1] = message end },
            Network = {
                GetZombieOnlineID = function() return 42 end,
                FindZombieByOnlineID = function(id) return id == 42 and zombie or nil end,
            },
            SocialEventHooks = {
                ThreatAttributions = {},
                ResolvePlayerKey = function() return "player:tester" end,
                OnPlayerWeaponHitThreat = function()
                    hitCalls = hitCalls + 1
                    return true, "threat_hit_recorded"
                end,
                OnThreatDied = function()
                    deathCalls = deathCalls + 1
                    return true, "neutralized_without_protection"
                end,
            },
            SocialEventHooksInternal = {
                IsPlayer = function(value) return value and value.kind == "player" end,
                IsZombie = function(value) return value and value.kind == "zombie" end,
                ThreatIDFor = function() return "42" end,
                WorldAgeHours = function() return 10 end,
            },
        }

        local Hooks = T.load("ProjectHoomans", "server",
            "PNC/Social/SocialEventHooks/PNC_SocialEventHooks_ClientKill.lua")

        local result, reason = Hooks.HandleClientZombieKill(player, zombie, {
            source = "client_report",
            nativeZombieKills = 12,
        })
        T.equal(result, true, "relationship adapter accepts a validated kill")
        T.equal(reason, "neutralized_without_protection",
            "adapter returns the canonical social outcome")
        T.equal(hitCalls, 1, "adapter creates attribution from the detected kill")
        T.equal(deathCalls, 1, "adapter dispatches the canonical death path")
    end)

    T.test("skills_xp_exercise_mood", function()
        -- uses shared kernel T
        local CORE_DIR = T.path("ProjectHoomans", "shared", "PNC/Core/")

        T.addPackagePaths()

        SandboxVars = {
            XpMultiplier = 1.0,
            XpMultiplierAffectsPassive = true,
        }

        local markDirtyCalls = 0
        PNC = {
            Const = {
                STAMINA_MELEE_COST = 20,
                STAMINA_RANGED_COST = 10,
                STAMINA_DOWNED_SHOVE_COST = 8,
                STAMINA_ATTACK_MIN_RESERVE = 10,
            },
            Core = {
                Now = function() return 1000 end,
            },
            Registry = {
                MarkDirty = function() markDirtyCalls = markDirtyCalls + 1 end,
            },
            Identity = {
                Index = function(_, _, n) return 1 end,
                Range = function(_, _, lo, _) return lo end,
            },
            Types = {
                IsColonist = function(r) return r and r.recruited == true end,
            },
            CombatResolution = {
                IsWeaponDamageEnabled = function() return true end,
            },
        }

        T.load(CORE_DIR .. "Skills/PNC_SkillCatalog.lua")
        T.load(CORE_DIR .. "Skills/PNC_Skills.lua")
        T.load(CORE_DIR .. "Combat/CombatResolution/PNC_CombatResolution_Weapon.lua")
        T.load(CORE_DIR .. "Combat/CombatResolution/PNC_CombatResolution_MeleeOutcome.lua")
        T.load(CORE_DIR .. "Stamina/PNC_Stamina.lua")

        -- 1. Non-player-owned NPC cannot gain XP, exercise, or mood (zero delta bloat)
        local stranger = {
            id = "stranger_1",
            identitySeed = 10,
            recruited = false,
        }
        T.equal(PNC.Skills.GetLevel(stranger, "Carpentry"), 0, "stranger reads level cleanly")
        T.equal(stranger.progression, nil, "reading GetLevel does not allocate progression on stranger")
        T.equal(PNC.Skills.AddXP(stranger, "Carpentry", 500), false, "stranger cannot earn XP")
        T.equal(PNC.Exercise.PerformRep(stranger, "pushups", 10), false, "stranger cannot exercise")
        T.equal(PNC.Mood.Set(stranger, "stress", 0.5), false, "stranger cannot mutate mood")
        T.equal(stranger.progression, nil, "stranger progression stays nil for delta compression")

        -- 2. Player-owned colonist uses Build 42 XP curve & multipliers
        local colonist = {
            id = "colonist_1",
            identitySeed = 11,
            recruited = true,
            skillBaseLevels = { Carpentry = 1, Strength = 2, Fitness = 2, Axe = 0 },
            traits = { "FastLearner" },
            stamina = { current = 100, max = 100 },
            runtime = {},
        }
        T.equal(PNC.Skills.GetNextLevelXP(colonist, "Carpentry"), 150, "Level 1->2 active threshold is 150 (Build 42)")
        T.equal(PNC.Skills.GetNextLevelXP(colonist, "Fitness"), 6000, "Level 2->3 passive threshold is 6000 (Build 42)")

        -- Level 1 Carpentry + FastLearner (1.3x): 100 raw -> 130 XP; +20 raw -> 156 XP -> Level 2 with 6 XP remaining
        T.equal(PNC.Skills.AddXP(colonist, "Carpentry", 100), true, "colonist earns Carpentry XP")
        T.near(PNC.Skills.GetXP(colonist, "Carpentry"), 130, 0.01, "FastLearner 1.3x multiplier applied")
        T.equal(PNC.Skills.GetLevel(colonist, "Carpentry"), 1, "still level 1 before 150")
        T.equal(PNC.Skills.AddXP(colonist, "Carpentry", 20), true, "colonist crosses level threshold")
        T.equal(PNC.Skills.GetLevel(colonist, "Carpentry"), 2, "leveled up to Carpentry 2")
        T.near(PNC.Skills.GetXP(colonist, "Carpentry"), 6, 0.01, "overflow XP preserved")

        -- 3. Native weaponItem:getCategories() resolves modded & vanilla weapons
        local moddedWeapon = {
            getCategories = function() return { "SmallBlunt" } end,
            isRanged = function() return false end,
        }
        T.equal(
            PNC.Skills.ResolveWeaponSkill(colonist, "Mod.CustomPipeWrench", "melee", moddedWeapon),
            "ShortBlunt",
            "native getCategories maps SmallBlunt -> ShortBlunt"
        )

        -- 4. Dirty-mark coalescing on AddXPBatch
        markDirtyCalls = 0
        colonist.runtime.skillDirtyAccum = 0
        colonist.runtime.skillDirtyMarkedAt = 1000
        PNC.Skills.AddXPBatch(colonist, {
            { skillId = "Axe", amount = 4 },       -- 0.25x * 1.3 = 1.3 XP
            { skillId = "Maintenance", amount = 1 }, -- 0.25x * 1.3 = 0.325 XP
        })
        T.equal(markDirtyCalls, 0, "small fractional XP coalesced without immediate MarkDirty")

        -- 5. Exercise grants Fitness/Strength XP, builds regularity, and causes delayed stiffness + pain debuff
        local baseWeapon = {
            getMinDamage = function() return 1.0 end,
            getMaxDamage = function() return 1.0 end,
        }
        local freshDmg = PNC.CombatResolution.GetAttackDamage(colonist, "melee", baseWeapon, 1, 2)
        local freshCd = PNC.CombatResolution.GetMeleeCooldown(colonist, 1000, {}, {})
        local freshDrain = PNC.Stamina.GetAttackDrain(colonist, "melee", "Strength")

        local exOK, exInfo = PNC.Exercise.PerformRep(colonist, "burpees", 100)
        T.equal(exOK, true, "colonist performed burpees")
        T.truthy(PNC.Skills.GetXP(colonist, "Fitness") > 0, "burpees awarded Fitness XP")
        T.truthy(PNC.Skills.GetXP(colonist, "Strength") > 0, "burpees awarded Strength XP")
        T.truthy(exInfo.regularity > 0, "regularity increased")
        T.truthy(exInfo.pendingStiffness > 0, "pending stiffness queued")

        -- Advance 12+ hours so delayed exercise stiffness sets in (just like vanilla Fitness.java)
        PNC.Exercise.Update(colonist, 12, false)
        PNC.Exercise.Update(colonist, 6, false)
        local stiffNow = PNC.Exercise.GetStiffness(colonist)
        T.truthy(stiffNow >= 50, "delayed exercise stiffness peaked after 12h onset")
        T.truthy(PNC.Mood.Get(colonist, "pain") >= 0.50, "exercise stiffness raised mood pain")

        local soreDmg = PNC.CombatResolution.GetAttackDamage(colonist, "melee", baseWeapon, 1, 2)
        local soreCd = PNC.CombatResolution.GetMeleeCooldown(colonist, 1000, {}, {})
        local soreDrain = PNC.Stamina.GetAttackDrain(colonist, "melee", "Strength")
        T.truthy(soreDmg < freshDmg, "over-exercised stiffness/pain lowers melee damage")
        T.truthy(soreCd > freshCd, "over-exercised stiffness/pain slows melee cooldown")
        T.truthy(soreDrain > freshDrain, "over-exercised stiffness/pain increases stamina drain")

        -- 6. Compact serialization roundtrip preserves exercise & mood for colonist, nil for stranger
        local serializedStranger = PNC.Skills.Repository.SerializeRecord(stranger)
        T.equal(serializedStranger, nil, "stranger serializes to nil (zero ModData)")
        local serializedColonist = PNC.Skills.Repository.SerializeRecord(colonist)
        T.truthy(serializedColonist and serializedColonist.exercise and serializedColonist.mood,
            "colonist serializes exercise and mood compactly")
    end)

    T.test("social_combat_damage", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "server" },
            { "ProjectHoomans", "shared" },
        })

        local events = {}
        local presentations = {}
        local logs = {}
        local tickHandlers = {}
        local clock = 1000
        local player = {
            getUsername = function() return "tester" end,
            getX = function() return 0 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
        }
        local attackerBody = {
            getX = function() return 1 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
        }
        local witness = {
            id = "witness",
            alive = true,
            affiliation = { factionID = "team" },
        }
        local attackerRecord = { id = "attacker", alive = true }
        local damagedRecord = {
            id = "damaged",
            alive = true,
            affiliation = { factionID = "team" },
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
                Now = function() return clock end,
                LogInfo = function(message) logs[#logs + 1] = message end,
                ForEachPlayer = function(callback) callback(player) end,
            },
            SocialProfileConstants = {
                ORIENTATION_BISEXUAL = "bisexual",
                ORIENTATION_GAY = "gay",
                SOCIAL_FRIENDLY = "friendly",
                SOCIAL_WITHDRAWN = "withdrawn",
            },
            SocialProfileTypes = {
                NormalizeNPCPersonality = function(value)
                    return value
                end,
                NormalizePlayerSocialProfile = function(value)
                    return value
                end,
            },
            EntityRef = {
                ForNPC = function(id) return "npc:" .. tostring(id) end,
            },
            Registry = {
                ForEachLive = function(callback)
                    callback(witness, attackerBody, witness.id)
                    callback(attackerRecord, attackerBody, attackerRecord.id)
                end,
                GetLiveZombie = function(id)
                    if id == "attacker" then return attackerBody end
                    return nil
                end,
            },
            SocialEventHooks = {
                ResolvePlayerKey = function() return "player:tester:character" end,
            },
            SocialEventHooksInternal = {
                WorldAgeHours = function() return 10 end,
                WitnessRadius = 12,
                LiveNPCIsWitness = function(record)
                    return record.id == witness.id
                end,
                IsPlayer = function(value) return value == player end,
                IsZombie = function(value) return value == attackerBody end,
                ThreatIDFor = function() return "zombie:test" end,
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
                                    approval = event.type == "player_damaged_npc"
                                        and 7 or 8,
                                    respect = event.type == "player_damaged_npc"
                                        and 6 or 7,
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

        local bodyPart = {
            health = 100,
            scratchTime = 0,
            cutTime = 0,
            biteTime = 0,
            getHealth = function(self) return self.health end,
            getScratchTime = function(self) return self.scratchTime end,
            getCutTime = function(self) return self.cutTime end,
            getBiteTime = function(self) return self.biteTime end,
            scratched = function(self) return self.scratchTime > 0 end,
            isCut = function(self) return self.cutTime > 0 end,
            bitten = function(self) return self.biteTime > 0 end,
        }
        local bodyParts = {
            size = function() return 1 end,
            get = function(_, index) return index == 0 and bodyPart or nil end,
        }
        local bodyDamage = {
            getBodyParts = function() return bodyParts end,
            getOverallBodyHealth = function() return bodyPart.health end,
        }
        player.getBodyDamage = function() return bodyDamage end
        player.getAttackedBy = function() return attackerBody end
        Events = {
            OnTick = {
                Add = function(handler) tickHandlers[#tickHandlers + 1] = handler end,
            },
        }

        local H = PNC.SocialEventHooksInternal
        require("tests.dialogue_test_loader").loadAll({ includeCompat = true })
        T.load("ProjectHoomans", "server",
            "PNC/Social/SocialEventHooks/PNC_SocialEventHooks_DamageAdapter.lua")

        local applied, reason = H.RecordPlayerDamagedNPC(
            player,
            damagedRecord,
            { amount = 20, attackType = "melee", source = "player_weapon_event" }
        )
        T.equal(applied, true, "player damage event applies")
        T.equal(reason, "presented", "player damage event is presented")
        T.equal(events[1].type, "player_damaged_npc", "player damage event type")
        T.equal(events[1].actorKey, "player:tester:character",
            "player damage actor key")
        T.equal(events[1].targetKey, "npc:damaged",
            "player damage target key")
        T.equal(events[1].context.damage, 20,
            "player damage preserves accepted amount")
        T.equal(presentations[1].reason, "player_damaged_npc",
            "player damage uses relationship presentation")

        local count, candidates, hurtReason = H.RecordNPCDamagedPlayer(
            player,
            attackerRecord,
            attackerBody,
            { amount = 12, healthLoss = 4.08, woundType = "scratch" }
        )
        T.equal(count, 1, "nearby NPC receives witnessed hurt event")
        T.equal(candidates, 1, "only non-attacker NPC is a hurt witness")
        T.equal(hurtReason, "witnesses_notified",
            "hurt witness dispatch succeeds")
        T.equal(events[2].type, "witnessed_player_hurt",
            "hurt witness event type")
        T.equal(events[2].targetKey, "npc:witness",
            "hurt witness target key")
        T.near(events[2].context.damage, 4.08, 0.001,
            "hurt event uses actual health loss")
        T.equal(presentations[2].reason, "witnessed_player_hurt",
            "hurt event uses relationship presentation")
        T.truthy(events[1].id ~= events[2].id,
            "combat observations receive unique event IDs")
        T.truthy(#logs >= 6, "combat observation stages are logged")

        local throttledCount, throttledCandidates, throttledReason =
            H.RecordNPCDamagedPlayer(
                player,
                attackerRecord,
                attackerBody,
                { amount = 12, healthLoss = 4.08, woundType = "scratch" }
            )
        T.equal(throttledCount, 0,
            "repeated player hurt does not rescan witnesses immediately")
        T.equal(throttledCandidates, 0,
            "repeated player hurt reports no witness scan candidates")
        T.equal(throttledReason, "witness_cooldown",
            "repeated player hurt uses the witness cooldown")
        T.equal(#events, 2,
            "witness cooldown does not create a duplicate social event")

        local teammateBody = {
            getX = function() return 1 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
        }
        local zombie = {
            getX = function() return 2 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
        }
        local teammateCount, teammateCandidates, teammateReason =
            H.RecordNPCDamagedByZombie(
                damagedRecord,
                teammateBody,
                zombie,
                {
                    amount = 7,
                    healthLoss = 7,
                    woundType = "scratch",
                    attackerID = "zombie:test",
                }
            )
        T.equal(teammateCount, 1,
            "same-faction nearby NPC receives teammate hurt flavor")
        T.equal(teammateCandidates, 1,
            "teammate hurt scan finds one visible teammate")
        T.equal(teammateReason, "teammates_notified",
            "teammate hurt flavor dispatch succeeds")
        T.equal(#events, 2,
            "teammate hurt flavor does not mutate relationship state")
        T.equal(#presentations, 3,
            "teammate hurt flavor uses the existing presentation transport")
        T.equal(presentations[3].reason, "witnessed_teammate_hurt",
            "teammate hurt flavor reason is preserved")
        T.truthy(
            presentations[3].context.ambientFlavor.speechEventID == "hk_mdt_def"
                or presentations[3].context.ambientFlavor.speechEventID == "semantic.medical.distress.teammate.default",
            "teammate hurt semantic realization ID is reusable")
        T.equal(
            presentations[3].context.ambientFlavor.context.victimNPCID,
            damagedRecord.id,
            "teammate hurt flavor carries victim identity for client name resolution")
        T.equal(
            presentations[3].context.ambientFlavor.context.woundType,
            "scratch",
            "teammate hurt flavor carries wound type")
        T.truthy(
            presentations[3].context.ambientFlavor.semanticOwned,
            "teammate hurt presentation is semantic-owned")
        T.equal(
            presentations[3].context.ambientFlavor.eventType,
            "witnessed_teammate_hurt",
            "teammate hurt presentation carries the typed medical event")
        T.equal(
            presentations[3].context.ambientFlavor.source.kind,
            "semantic_speech",
            "teammate hurt presentation uses semantic speech")
        T.truthy(
            presentations[3].context.ambientFlavor.semanticEventFacts,
            "teammate hurt presentation carries authoritative event facts")

        clock = 6000
        local banditCount, banditCandidates, banditReason =
            H.DeliverTeammateDamageFlavor(
                damagedRecord,
                teammateBody,
                attackerBody,
                {
                    amount = 9,
                    healthLoss = 9,
                    attackerID = "bandit:test",
                    attackerProvider = "Bandits",
                    woundType = "laceration",
                },
                "bandit",
                nil
            )
        T.equal(banditCount, 1,
            "Bandits hurt commentary reaches the existing presentation transport")
        T.equal(banditCandidates, 1,
            "Bandits hurt commentary uses the bounded teammate witness set")
        T.equal(banditReason, "teammates_notified",
            "Bandits hurt commentary dispatch succeeds")
        T.truthy(presentations[4].context.ambientFlavor.semanticOwned,
            "Bandits hurt commentary is semantic-owned")
        T.equal(
            presentations[4].context.ambientFlavor.eventType,
            "bandit_attack",
            "Bandits hurt commentary carries its typed compatibility event")
        T.equal(
            presentations[4].context.ambientFlavor.source.kind,
            "semantic_speech",
            "Bandits hurt commentary cannot fall through legacy prose")
        T.equal(
            presentations[4].context.ambientFlavor.realizationFamily,
            "semantic.compat.bandits.hooman_hurt",
            "Bandits hurt commentary carries its semantic pool")

        clock = 9000
        local npcAttackerCount, npcAttackerCandidates, npcAttackerReason =
            H.RecordNPCDamagedByNPC(
                damagedRecord,
                teammateBody,
                attackerRecord,
                {
                    amount = 11,
                    attackerID = attackerRecord.id,
                    woundType = "laceration",
                }
            )
        T.equal(npcAttackerCount, 1,
            "same-faction teammate hurt by an NPC is also observed")
        T.equal(npcAttackerCandidates, 1,
            "NPC battle hurt scan finds one visible teammate")
        T.equal(npcAttackerReason, "teammates_notified",
            "NPC battle teammate flavor dispatch succeeds")
        T.equal(#presentations, 5,
            "NPC battle teammate flavor uses the presentation transport")
        T.equal(presentations[5].context.ambientFlavor.context.attackerKind, "npc",
            "NPC battle teammate flavor preserves attacker kind")

        local damagePollPump = PNC.Server
            and PNC.Server.TickRegistry
            and PNC.Server.TickRegistry.Pumps
            and PNC.Server.TickRegistry.Pumps["social_damage_poll"]
            and PNC.Server.TickRegistry.Pumps["social_damage_poll"].pump
            or tickHandlers[1]
        T.truthy(type(damagePollPump) == "function",
            "vanilla damage poll registers once")
        damagePollPump()
        bodyPart.health = 92
        bodyPart.scratchTime = 8
        clock = 10500
        damagePollPump()
        T.equal(events[3].type, "witnessed_player_hurt",
            "vanilla zombie wound is converted to a hurt event")
        T.equal(events[3].context.woundType, "scratch",
            "vanilla wound type is preserved")
        T.near(events[3].context.damage, 8, 0.001,
            "vanilla wound uses observed health loss")

        T.load("ProjectHoomans", "shared",
            "PNC/Core/Relationships/PNC_SocialProfileMath.lua")
        local Math = PNC.SocialProfileMath
        local profile = {
            compassion = 0.5,
            bravery = 0.5,
            loyalty = 0.5,
            forgiveness = 0.5,
            socialStyle = "neutral",
        }
        local light = Math.ModifySocialEvent(
            profile,
            {},
            { type = "player_damaged_npc", context = { damage = 10 } },
            { approvalEffect = -3, respectEffect = -4, moraleEffect = -1, familiarityGain = 0 }
        )
        local heavy = Math.ModifySocialEvent(
            profile,
            {},
            { type = "player_damaged_npc", context = { damage = 40 } },
            { approvalEffect = -3, respectEffect = -4, moraleEffect = -1, familiarityGain = 0 }
        )
        local factionHeavy = Math.ModifySocialEvent(
            profile,
            {},
            { type = "faction_member_attacked", context = { damage = 40 } },
            { approvalEffect = -2, respectEffect = -3, moraleEffect = -1, familiarityGain = 0 }
        )
        T.near(light.approvalEffect, -3, 0.001,
            "baseline damage impact remains unchanged")
        T.near(heavy.approvalEffect, -12, 0.001,
            "heavy damage scales approval penalty")
        T.near(heavy.respectEffect, -16, 0.001,
            "heavy damage scales respect penalty")
        T.near(factionHeavy.approvalEffect, -8, 0.001,
            "faction attack damage scales approval penalty")
        T.near(factionHeavy.respectEffect, -12, 0.001,
            "faction attack damage scales respect penalty")
    end)

    T.test("social_threat_identity", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "server" } })

        T.addPackagePaths({
            { "PsychopatzCore", "common" },
        })

        PNC = {
            EntityRef = {},
        }
        isClient = function() return false end
        isServer = function() return true end

        local Hooks = T.load("ProjectHoomans", "server",
            "PNC/Social/SocialEventHooks/PNC_SocialEventHooks_ThreatAttribution.lua")
        local localZombieA = { getOnlineID = function() return -1 end }
        local localZombieB = { getOnlineID = function() return -1 end }
        local networkZombie = { getOnlineID = function() return 314 end }

        T.equal(PNC.SocialEventHooksInternal.ThreatIDFor(networkZombie), "314",
            "network zombies use their online ID")
        T.truthy(
            PNC.SocialEventHooksInternal.ThreatIDFor(localZombieA)
                ~= PNC.SocialEventHooksInternal.ThreatIDFor(localZombieB),
            "local zombies receive distinct object identities")
    end)

    T.test("squad_attack_indicator", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local screenH = 1080
        local addedToUI = 0

        local FakePanel = {}
        FakePanel.__index = FakePanel
        function FakePanel:derive()
            local cls = {}
            cls.__index = cls
            setmetatable(cls, { __index = self })
            return cls
        end
        function FakePanel:new(x, y, w, h)
            return setmetatable({
                x = x, y = y, width = w, height = h, visible = false,
            }, self)
        end
        function FakePanel:initialise() end
        function FakePanel:instantiate() end
        function FakePanel:setWantMouseEvents(v) self.wantMouse = v end
        function FakePanel:setVisible(v) self.visible = v end
        function FakePanel:addToUIManager() addedToUI = addedToUI + 1 end
        function FakePanel:setX(v) self.x = v end
        function FakePanel:setY(v) self.y = v end
        function FakePanel:setWidth(v) self.width = v end
        function FakePanel:setHeight(v) self.height = v end
        function FakePanel:prerender() end

        ISPanel = FakePanel
        UIFont = { Small = "Small" }
        getCore = function() return { getScreenHeight = function() return screenH end } end
        getTextManager = function()
            return {
                MeasureStringX = function(_, _, text) return #tostring(text or "") * 8 end,
                getFontHeight = function() return 16 end,
            }
        end

        package.preload["ISUI/ISPanel"] = function() return ISPanel end
        package.preload["PNC/Commands/PNC_CompanionTargetResolver"] = function() return {} end

        local records = {
            {
                id = "f1",
                alive = true,
                recruited = true,
                ownerUsername = "alice",
                attackType = "auto",
                orderSpec = { kind = "follow" },
            },
            {
                id = "f2",
                alive = true,
                recruited = true,
                ownerUsername = "alice",
                attackType = "auto",
                orderSpec = { kind = "follow" },
            },
        }

        local player = {
            getUsername = function() return "alice" end,
            isDead = function() return false end,
        }

        PNC = {
            Const = {
                ORDER_FOLLOW = "follow",
                ATTACK_TYPE_NONE = "none",
            },
            Core = { Now = function() return 1000 end },
            CompanionCommands = {
                IsCompanion = function(r) return r and r.recruited == true end,
                IsOwnedByPlayer = function(r, p)
                    return r and p and r.ownerUsername == p:getUsername()
                end,
                GetCurrentAttackType = function(r) return r and r.attackType or "auto" end,
            },
            Registry = {
                ForEach = function(fn)
                    for i = 1, #records do fn(records[i]) end
                end,
            },
        }

        T.load("ProjectHoomans", "client", "PNC/UI/PNC_SquadAttackIndicator.lua")
        local Indicator = PNC.UI.SquadAttackIndicator

        local visible, count = Indicator.Refresh(player)
        T.falsy(visible, "indicator stays hidden when squad attack is enabled")
        T.equal(count, 0, "disabled follower count is zero initially")
        T.equal(addedToUI, 0, "panel is not mounted when hidden")

        records[1].attackType = "none"
        visible, count = Indicator.Refresh(player)
        T.truthy(visible, "indicator shows when a follower has attack disabled")
        T.equal(count, 1, "single disabled follower counted")
        T.truthy(Indicator.panel.visible, "panel is visible")
        T.equal(Indicator.panel.x, 20, "indicator anchored at lower-left x")
        T.truthy(Indicator.panel.y > screenH - 100, "indicator anchored at lower-left y")
        T.equal(Indicator.panel.labelText, "SQUAD: DON'T ATTACK", "single-follower label")

        records[2].attackType = "none"
        visible, count = Indicator.Refresh(player)
        T.truthy(visible, "indicator stays visible for multiple followers")
        T.equal(count, 2, "two disabled followers counted")
        T.equal(Indicator.panel.labelText, "SQUAD: DON'T ATTACK (2)", "multi-follower count label")

        records[1].attackType = "auto"
        records[2].attackType = "auto"
        visible, count = Indicator.Refresh(player)
        T.falsy(visible, "indicator hides once attack is re-enabled")
        T.falsy(Indicator.panel.visible, "panel hidden again")
    end)

    T.test("threat_guard_scene_handoff", function()
        -- uses shared kernel T
        local now = 1000
        local engagements = 0
        local interrupts = 0
        local stops = 0

        local target = {
            kind = "npc",
            id = "attacker",
            x = 1,
            y = 0,
            z = 0,
            visible = true,
            threatening = true,
            immediateSelfDefense = true,
        }

        local function basePNC()
            return {
                Const = {
                    ORDER_CAMP = "camp",
                    ORDER_GUARD = "guard",
                    ORDER_PATROL = "patrol",
                    ORDER_ROAM = "roam",
                    ORDER_LUMBER = "lumber",
                    ORDER_FISHING = "fishing",
                    ORDER_SCAVENGE = "scavenge",
                    ATTACK_TYPE_AUTO = "auto",
                    ATTACK_TYPE_NONE = "none",
                    CAMP_ENGAGE_RADIUS = 3,
                    CAMP_RADIUS = 3,
                    TARGET_IMMEDIATE_THREAT_RADIUS = 6,
                    TARGET_RECENT_ATTACKER_MS = 5000,
                    THREAT_GUARD_SCAN_MS = 350,
                    THREAT_GUARD_VALIDATE_MS = 250,
                    THREAT_GUARD_RELEASE_GRACE_MS = 900,
                },
                Core = {
                    Now = function() return now end,
                },
                BehaviorTargeting = {
                    ResolveImmediateNPCThreat = function() return target end,
                    UpdateTargetFromWorld = function() return target end,
                },
                BehaviorCompanion = {
                    Internal = {
                        ResolveThreatTarget = function() return nil end,
                        EngageResolvedTarget = function(record, _, resolved)
                            engagements = engagements + 1
                            record.runtime.target = resolved
                            return true
                        end,
                    },
                },
                BehaviorCommon = {
                    SetCombatTarget = function(record, resolved)
                        record.runtime.target = resolved
                        return true
                    end,
                    ClearCombatTarget = function(record)
                        record.runtime.target = nil
                    end,
                },
                AnimationScenes = {
                    Interrupt = function(record, _, reason)
                        T.equal(reason, "combat",
                            "threat guard uses the combat scene reason")
                        interrupts = interrupts + 1
                        return false
                    end,
                    Stop = function(record)
                        stops = stops + 1
                        record.runtime.animationScene = nil
                        return true
                    end,
                },
            }
        end

        PNC = basePNC()
        local ThreatGuard = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Behaviors/ThreatGuard/PNC_BehaviorThreatGuard.lua"
        )

        local record = {
            id = "victim",
            alive = true,
            attackType = "auto",
            x = 0,
            y = 0,
            z = 0,
            runtime = {
                animationScene = {
                    id = "social.surrender",
                    blocking = true,
                },
            },
            orderSpec = { kind = "camp", x = 0, y = 0, z = 0, radius = 3 },
        }

        T.truthy(ThreatGuard.Tick(record, {}, now),
            "combat handoff succeeds after forcing a stale blocking scene to stop")
        T.equal(interrupts, 1, "normal scene interruption is attempted first")
        T.equal(stops, 1, "a surviving blocking scene receives a force-stop fallback")
        T.equal(engagements, 1, "combat starts after the blocking scene is released")

        -- A sleep stop starts a native wake transaction. The guard must release this
        -- tick so FacilityJobs can pump the wake instead of advertising Fighting while
        -- the body is still owned by the sleep carrier.
        interrupts = 0
        stops = 0
        engagements = 0
        PNC.AnimationScenes.Interrupt = function(record)
            interrupts = interrupts + 1
            record.runtime.facilityActivity.sleepWakePending = true
            return true
        end
        PNC.AnimationScenes.Stop = function(record)
            stops = stops + 1
            record.runtime.animationScene = nil
            return true
        end
        record = {
            id = "sleeping-victim",
            alive = true,
            attackType = "auto",
            x = 0,
            y = 0,
            z = 0,
            runtime = {
                facilityActivity = {
                    capability = "sleep",
                },
                animationScene = {
                    id = "facility.sleep.bed",
                    blocking = true,
                },
            },
            orderSpec = { kind = "facility_activity", capability = "sleep" },
        }

        T.falsy(ThreatGuard.Tick(record, {}, now),
            "sleep wake releases the threat guard to the facility wake owner")
        T.equal(engagements, 0,
            "sleep wake does not claim combat before the native carrier is released")
        T.falsy(record.runtime.threatGuard,
            "sleep wake does not retain a stale combat guard")

        -- The sleep owner preserves the just-acquired target so a hostile that stops
        -- refreshing its target during the wake animation cannot erase self-defense.
        local facilityInternal = {
            State = function(value) return value.runtime.facilityActivity end,
        }
        PNC.FacilityJobsBehaviorInternal = facilityInternal
        local sleepRecord = {
            id = "sleeping-victim",
            runtime = {
                facilityActivity = {
                    capability = "sleep",
                },
                threatGuard = {
                    target = target,
                },
            },
        }
        facilityInternal.BeginSleepWake = nil
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Facilities/FacilityJobsBehavior/PNC_FacilityJobsBehavior_Lifecycle.lua"
        )
        T.truthy(PNC.FacilityJobsBehaviorInternal.BeginSleepWake(
            sleepRecord,
            {},
            "interrupted:combat"
        ), "sleep wake transaction starts")
        T.equal(sleepRecord.runtime.recentThreat.kind, "npc",
            "sleep combat wake preserves the NPC threat kind")
        T.equal(sleepRecord.runtime.recentThreat.id, "attacker",
            "sleep combat wake preserves the NPC threat identity")
    end)
end)

return T.finish("combat_zombies.combat_zombies_charlie")
