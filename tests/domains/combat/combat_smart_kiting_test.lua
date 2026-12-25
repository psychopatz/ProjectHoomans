-- @allow-fault-injection: isolated unit seam stubs for smart kiting, pacifist toggle, and tactical callout smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("combat.combat_smart_kiting", function()
    local function setupEnv()
        local now = 10000
        local moves = {}
        local holds = {}
        local zombieEntries = {}
        local nearbyNPCs = {}

        PNC = {
            Core = {
                Now = function() return now end,
                IsAuthority = function() return true end,
                DistanceSq = function(ax, ay, bx, by)
                    local dx = (tonumber(ax) or 0) - (tonumber(bx) or 0)
                    local dy = (tonumber(ay) or 0) - (tonumber(by) or 0)
                    return (dx * dx) + (dy * dy)
                end,
                IsManagedNPCBody = function() return false end,
                Clamp = function(v, lo, hi)
                    if v < lo then return lo end
                    if v > hi then return hi end
                    return v
                end,
            },
            Skills = {
                GetLevel = function() return 2 end,
                GetAverage = function() return 2 end,
                ResolveWeaponSkill = function() return "LongBlunt" end,
            },
            Stamina = {
                GetRatio = function(record)
                    local cur = tonumber(record.stamina and record.stamina.current) or 100
                    local max = math.max(1, tonumber(record.stamina and record.stamina.max) or 100)
                    return cur / max
                end,
                CanSpendAttack = function(record)
                    return (tonumber(record.stamina and record.stamina.current) or 0) >= 10
                end,
            },
            Sandbox = {
                NPCZombieDamageModelEnabled = function() return true end,
                NPCZombieDamageStaminaStartRatio = function() return 0.30 end,
            },
            Perception = {
                GetZombieFrame = function()
                    return { entries = zombieEntries }
                end,
                GetVisibleZombieEntries = function()
                    return zombieEntries
                end,
                GetZombieCandidatesAt = function()
                    return {}
                end,
                CountEnemyZombies = function()
                    return #zombieEntries
                end,
            },
            SpatialIndex = {
                QueryNPCs = function()
                    return nearbyNPCs
                end,
            },
            ConflictPolicy = {
                CanAttack = function(observer, other)
                    return other and other.isEnemy == true
                end,
            },
            TraversalQuery = {
                CanOccupy = function() return true end,
                CanStep = function() return true end,
            },
            BehaviorMoveIntent = {
                RequestMove = function(record, x, y, z, mode, stopDist, reason)
                    moves[#moves + 1] = {
                        id = record.id,
                        x = x,
                        y = y,
                        z = z,
                        mode = mode,
                        stopDist = stopDist,
                        reason = reason,
                    }
                    return true
                end,
                Hold = function(record, reason)
                    holds[#holds + 1] = { id = record.id, reason = reason }
                    return true
                end,
                ReleaseLock = function() return true end,
            },
        }

        T.load("ProjectHoomans", "shared", "PNC/Core/Base/PNC_Constants.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Combat/CombatTactics/PNC_Combat_Tactics.lua")

        local function makeRecord(id, staminaCur, hpCur)
            return {
                id = id,
                x = 0,
                y = 0,
                z = 0,
                alive = true,
                presenceState = PNC.Const.PRESENCE_LIVE,
                stamina = { current = staminaCur or 130, max = 130 },
                health = { current = hpCur or 100, max = 100, state = "alive" },
                runtime = {},
            }
        end

        return {
            getNow = function() return now end,
            advance = function(ms) now = now + ms end,
            moves = moves,
            holds = holds,
            setZombies = function(list) zombieEntries = list end,
            setNearbyNPCs = function(list) nearbyNPCs = list end,
            makeRecord = makeRecord,
        }
    end

    T.test("stamina_35_percent_kiting_across_zombies_npcs_and_players", function()
        local env = setupEnv()
        local Tactics = PNC.CombatTactics

        -- 1. Zombie target at 35% stamina (45/130) immediately kites to recover
        local zRec = env.makeRecord("z_stam", 45, 100)
        local zTarget = { kind = "zombie", zombieId = 1, x = 1.0, y = 0, z = 0, distSq = 1.0 }
        env.setZombies({ { x = 1.0, y = 0, distSq = 1.0 } })
        local moved, reason = Tactics.PreAttackDecision(zRec, {}, zTarget, "melee", { hasWeapon = true })
        T.equal(moved, true, "zombie melee should kite at 35% stamina")
        T.equal(reason, "recovering_stamina", "zombie stamina kite reason")

        -- 2. Hostile NPC target at 35% stamina also kites to recover
        local nRec = env.makeRecord("npc_stam", 45, 100)
        local nTarget = { kind = "npc", id = "enemy_1", x = 1.0, y = 0, z = 0, distSq = 1.0 }
        env.setZombies({})
        env.setNearbyNPCs({ { id = "enemy_1", x = 1.0, y = 0, z = 0, alive = true, isEnemy = true } })
        moved, reason = Tactics.PreAttackDecision(nRec, {}, nTarget, "melee", { hasWeapon = true })
        T.equal(moved, true, "NPC-vs-NPC melee should kite at 35% stamina")
        T.equal(reason, "recovering_stamina", "NPC stamina kite reason")

        -- 3. Hostile Player target at 35% stamina also kites to recover
        local pRec = env.makeRecord("player_stam", 45, 100)
        local pTarget = { kind = "player", onlineID = 1, x = 1.0, y = 0, z = 0, distSq = 1.0 }
        env.setNearbyNPCs({})
        moved, reason = Tactics.PreAttackDecision(pRec, {}, pTarget, "melee", { hasWeapon = true })
        T.equal(moved, true, "Player-vs-NPC melee should kite at 35% stamina")
        T.equal(reason, "recovering_stamina", "Player stamina kite reason")
    end)

    T.test("proactive_swarm_surround_peel_and_threat_aware_escape", function()
        local env = setupEnv()
        local Tactics = PNC.CombatTactics

        -- 3 zombies within surround radius (1.8), plus a flanking pack straight behind at (-3, 0)
        local rec = env.makeRecord("swarm_npc", 120, 100)
        local target = { kind = "zombie", zombieId = 1, x = 1.2, y = 0, z = 0, distSq = 1.44 }
        env.setZombies({
            { x = 1.2, y = 0, distSq = 1.44 },
            { x = 1.0, y = 1.0, distSq = 2.0 },
            { x = 1.0, y = -1.0, distSq = 2.0 },
            { x = -3.0, y = 0, distSq = 9.0 },
        })
        local moved, reason = Tactics.PreAttackDecision(rec, {}, target, "melee", { hasWeapon = true })
        T.equal(moved, true, "surrounded NPC should proactively peel before taking damage")
        T.equal(reason, "swarm_surround_kite", "swarm surround kite reason")
        local lastMove = env.moves[#env.moves]
        T.truthy(lastMove ~= nil, "swarm kite emitted a move request")
        -- Threat-aware ray scoring should deflect off the (-3, 0) flanker instead of backing straight into (-x, 0)
        T.truthy(math.abs(lastMove.y) > 0.5, "escape vector deflected around rear flanker")
    end)

    T.test("melee_1v1_footwork_between_swings_all_targets", function()
        local env = setupEnv()
        local Tactics = PNC.CombatTactics

        local targets = {
            { kind = "zombie", zombieId = 7, x = 1.1, y = 0, z = 0, distSq = 1.21 },
            { kind = "npc", id = "bandit_1", x = 1.1, y = 0, z = 0, distSq = 1.21 },
            { kind = "player", onlineID = 2, x = 1.1, y = 0, z = 0, distSq = 1.21 },
        }
        for i = 1, #targets do
            local rec = env.makeRecord("footwork_" .. i, 120, 100)
            local moved, reason = Tactics.TryReposition(rec, {}, targets[i], "melee", "cooldown_active", { hasWeapon = true })
            T.equal(moved, true, "1v1 melee cooldown should trigger footwork kite for " .. targets[i].kind)
            T.equal(reason, "melee_footwork_kite", "footwork kite reason for " .. targets[i].kind)
        end
    end)

    T.test("npc_and_player_damage_kite_ranged_strafe_and_low_hp_fallback", function()
        local env = setupEnv()
        local Tactics = PNC.CombatTactics

        -- 1. Melee damage from Player -> tactical damage kite
        local meleeRec = env.makeRecord("dmg_melee", 110, 85)
        local playerMelee = { kind = "player", onlineID = 3, x = 1.2, y = 0, z = 0, distSq = 1.44 }
        Tactics.MarkCombatDamage(meleeRec, "player", 1.2, 0, 0, 15, env.getNow(), "melee")
        local moved, reason = Tactics.PreAttackDecision(meleeRec, {}, playerMelee, "melee", { hasWeapon = true })
        T.equal(moved, true, "player melee damage triggers tactical kite")
        T.equal(reason, "combat_damage_kite", "player melee damage kite reason")

        -- 2. Ranged damage from Player at healthy HP -> lateral evasive strafe
        local strafeRec = env.makeRecord("dmg_ranged_ok", 110, 90)
        local playerRanged = { kind = "player", onlineID = 4, x = 6.0, y = 0, z = 0, distSq = 36.0 }
        Tactics.MarkCombatDamage(strafeRec, "player", 6.0, 0, 0, 10, env.getNow(), "ranged")
        moved, reason = Tactics.PreAttackDecision(strafeRec, {}, playerRanged, "ranged", { hasWeapon = true })
        T.equal(moved, true, "healthy NPC under gunfire should strafe laterally")
        T.equal(reason, "ranged_evasive_strafe", "ranged evasive strafe reason")
        local strafeMove = env.moves[#env.moves]
        T.truthy(math.abs(strafeMove.y) > 1.5, "lateral strafe moved perpendicular to shooter")

        -- 3. Ranged damage from NPC at low HP (<= 45%) -> low-HP fallback
        local lowHpRec = env.makeRecord("dmg_ranged_low", 110, 40)
        local npcRanged = { kind = "npc", id = "sniper_1", x = 6.0, y = 0, z = 0, distSq = 36.0 }
        Tactics.MarkCombatDamage(lowHpRec, "npc", 6.0, 0, 0, 20, env.getNow(), "ranged")
        moved, reason = Tactics.PreAttackDecision(lowHpRec, {}, npcRanged, "ranged", { hasWeapon = true })
        T.equal(moved, true, "low-HP NPC under gunfire should fall back")
        T.equal(reason, "ranged_low_hp_fallback", "ranged low-HP fallback reason")

        -- 4. Ranged duel cooldown vs human -> lateral duel strafe
        local duelRec = env.makeRecord("duel_strafe", 110, 100)
        moved, reason = Tactics.TryReposition(duelRec, {}, playerRanged, "ranged", "cooldown_active", { hasWeapon = true })
        T.equal(moved, true, "ranged duel cooldown should strafe laterally")
        T.equal(reason, "ranged_duel_strafe", "ranged duel strafe reason")
    end)

    T.test("organic_tactical_convo_hooks_and_convo_blocks", function()
        local env = setupEnv()
        local Tactics = PNC.CombatTactics
        local emittedCalls = {}
        local queuedReplies = {}

        T.load("ProjectHoomans", "server", "PNC/ConvoEngine/PNC_SemanticCombatTargetCallouts_Tactics.lua")
        local callouts = PNC.ConvoEngine.CombatTargetCallouts
        local calloutsInternal = PNC.ConvoEngine.CombatTargetCalloutsInternal
        callouts.ResetTacticalManeuverCallouts()
        callouts.EnqueueCustomReply = function(req)
            queuedReplies[#queuedReplies + 1] = req
        end
        calloutsInternal.SituationNow = function(v) return tonumber(v) or env.getNow() end
        calloutsInternal.FindSquadmates = function()
            return { { id = "ally_1", name = "Alex", attackType = "auto", x = 2, y = 0, z = 0, alive = true } }
        end
        calloutsInternal.FindNearbyPlayerAddressee = function() return nil end
        calloutsInternal.EmitSituationCallout = function(speaker, addr, desc, role, at, ref)
            emittedCalls[#emittedCalls + 1] = {
                speakerId = speaker.id,
                addrId = addr and addr.id or nil,
                semanticClass = desc and desc.semanticClass or nil,
                role = role,
                at = at,
                ref = ref,
            }
            return true
        end

        -- 1. Swarm peel emits swarm_peel + squadmate tactical_cover_reply
        local swarmRec = env.makeRecord("convo_swarm", 120, 100)
        local zTarget = { kind = "zombie", zombieId = 10, x = 1.1, y = 0, z = 0, distSq = 1.21 }
        env.setZombies({
            { x = 1.1, y = 0, distSq = 1.21 },
            { x = 1.0, y = 1.0, distSq = 2.0 },
            { x = 1.0, y = -1.0, distSq = 2.0 },
        })
        local moved = Tactics.PreAttackDecision(swarmRec, {}, zTarget, "melee", { hasWeapon = true })
        T.equal(moved, true, "swarm peel triggers maneuver")
        T.equal(#emittedCalls, 1, "swarm peel emitted tactical callout")
        T.equal(emittedCalls[1].role, "swarm_peel", "swarm peel role")
        T.equal(emittedCalls[1].semanticClass, "zombie", "zombie semanticClass")
        T.equal(#queuedReplies, 1, "squadmate cover reply queued")
        T.equal(queuedReplies[1].role, "tactical_cover_reply", "squadmate cover reply role")

        -- 2. Cooldown prevents immediate spam on same NPC
        local blocked = PNC.ConvoEngine.CombatTargetCallouts.OnTacticalManeuver(
            swarmRec, "damage_disengage", zTarget, env.getNow() + 1000, { enemyCount = 1 }
        )
        T.equal(blocked, false, "per-NPC cooldown blocks tactical callout spam")

        -- 3. Low-HP ranged fallback against human shooter emits ranged_low_hp_fallback + tactical_fallback_reply
        env.advance(15000)
        local hurtRec = env.makeRecord("convo_hurt", 110, 35)
        local humanShooter = { kind = "player", onlineID = 9, x = 6.5, y = 0, z = 0, distSq = 42.25 }
        Tactics.MarkCombatDamage(hurtRec, "player", 6.5, 0, 0, 20, env.getNow(), "ranged")
        moved = Tactics.PreAttackDecision(hurtRec, {}, humanShooter, "ranged", { hasWeapon = true })
        T.equal(moved, true, "low-HP fallback triggers maneuver")
        T.equal(#emittedCalls, 2, "low-HP fallback emitted tactical callout")
        T.equal(emittedCalls[2].role, "ranged_low_hp_fallback", "low-HP fallback role")
        T.equal(emittedCalls[2].semanticClass, "human_hostile", "human_hostile semanticClass")
        T.equal(queuedReplies[2].role, "tactical_fallback_reply", "squadmate fallback reply role")

        -- 4. Verify Dialogue callouts pack contains all new tactical roles & replies
        local convoText = T.read("ProjectHoomans", "common", "lua/shared/PNC/Dialogue/Combat/callouts_and_horde.lua")
        T.contains(convoText, "swarm_peel", "dialogue has swarm_peel")
        T.contains(convoText, "damage_disengage", "dialogue has damage_disengage")
        T.contains(convoText, "ranged_strafe", "dialogue has ranged_strafe")
        T.contains(convoText, "ranged_low_hp_fallback", "dialogue has ranged_low_hp_fallback")
        T.contains(convoText, "tactical_cover_reply", "dialogue has tactical_cover_reply")
        T.contains(convoText, "tactical_fallback_reply", "dialogue has tactical_fallback_reply")
    end)

    T.test("anti_swarm_avoid_and_toggleable_dont_attack_mode", function()
        local env = setupEnv()
        local Tactics = PNC.CombatTactics

        -- 1. forceAvoid lets AvoidThreat proactively evade a swarm BEFORE taking damage
        local rec = env.makeRecord("avoid_swarm", 120, 100)
        local swarmTarget = { kind = "zombie", zombieId = 99, x = 2.0, y = 0, z = 0, distSq = 4.0 }
        env.setZombies({
            { x = 2.0, y = 0, distSq = 4.0 },
            { x = 2.4, y = 0.8, distSq = 6.4 },
            { x = 2.4, y = -0.8, distSq = 6.4 },
            { x = 2.8, y = 0, distSq = 7.84 },
        })
        local avoided, avoidReason = Tactics.AvoidThreat(rec, {}, swarmTarget, {
            forceAvoid = true,
            reason = "encounter_avoiding_horde",
        })
        T.equal(avoided, true, "forceAvoid should proactively evade swarm before damage")
        T.equal(avoidReason, "encounter_avoiding_horde", "forceAvoid reason preserved")

        -- 2. BehaviorCombat.TickEngage strictly blocks ATTACK_TYPE_NONE (pacifist mode)
        local clearedTargets = 0
        PNC.BehaviorCommon = {
            ClearCombatTarget = function() clearedTargets = clearedTargets + 1 end,
        }
        T.load("ProjectHoomans", "shared", "PNC/Core/Behaviors/PNC_Behavior_Combat.lua")
        local pacifist = env.makeRecord("pacifist_npc", 120, 100)
        pacifist.attackType = PNC.Const.ATTACK_TYPE_NONE or "none"
        local engaged = PNC.BehaviorCombat.TickEngage(pacifist, {}, swarmTarget)
        T.equal(engaged, false, "TickEngage must refuse to attack in ATTACK_TYPE_NONE mode")
        T.truthy(clearedTargets >= 1, "TickEngage cleared combat target when attack disabled")

        -- 3. Toggleable attack_none command: melee -> none -> restores melee
        PNC.Registry = {
            GetLiveZombie = function() return nil end,
            MarkDirty = function() end,
        }
        PNC.Network = { BroadcastRecord = function() end }
        PNC.OrderSystem = { SetOrder = function() end }
        T.load("ProjectHoomans", "shared", "PNC/Core/Commands/PNC_CompanionCommandRelayGate.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Commands/PNC_CompanionCommandRegistry.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Commands/PNC_CompanionCommandDefinitions.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Commands/PNC_VanillaEmoteInteractions.lua")
        PNC.CompanionCommands.CanPlayerCommand = function() return true, "ok" end
        PNC.CompanionCommands.CanApply = function() return true, "ok" end
        local comp = env.makeRecord("toggle_comp", 120, 100)
        comp.attackType = "melee"
        local player = { getUsername = function() return "tester" end, getOnlineID = function() return 1 end }
        local ok1 = PNC.CompanionCommands.Apply(comp, player, "attack_none", 20, {})
        T.equal(ok1, true, "first attack_none command succeeded")
        T.equal(comp.attackType, "none", "first toggle switched companion to none")
        T.equal(comp.previousAttackType, "melee", "previous attackType remembered")
        local ok2 = PNC.CompanionCommands.Apply(comp, player, "attack_enable", 20, {})
        T.equal(ok2, true, "attack_enable command succeeded")
        T.equal(comp.attackType, "melee", "attack_enable restored previous melee attackType")
        -- Legacy toggle via attack_none also works cleanly through the same SetAttackEnabled pipeline
        PNC.CompanionCommands.Apply(comp, player, "attack_none", 20, {})
        T.equal(comp.attackType, "none", "attack_none disabled attacks again")
        PNC.CompanionCommands.Apply(comp, player, "attack_none", 20, {})
        T.equal(comp.attackType, "melee", "second attack_none toggled back to melee")
    end)
end)

T.finish()
