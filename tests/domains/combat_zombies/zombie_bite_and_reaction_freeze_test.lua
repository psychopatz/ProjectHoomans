-- Unified SP/MP zombie bite parity and gun/shove freeze regression tests.

local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

local function makeMockZombie(opts)
    opts = opts or {}
    local z = {
        x = opts.x or 0,
        y = opts.y or 0,
        z = opts.z or 0,
        onlineID = opts.onlineID or 100,
        health = opts.health or 1.0,
        dead = opts.dead == true,
        onFloor = opts.onFloor == true,
        crawling = opts.crawling == true,
        prone = opts.prone == true,
        knockedDown = opts.knockedDown == true,
        staggerBack = opts.staggerBack == true,
        hitReaction = opts.hitReaction or "",
        hitForce = 0,
        staggerTimeMod = 1.0,
        playerAttackPosition = "",
        hitFromBehind = false,
        usePhysicHitReaction = opts.usePhysicHitReaction == true,
        bumpType = opts.bumpType or "",
        bumpDone = false,
        bumpFall = false,
        bumpedChr = nil,
        actionState = opts.actionState or "idle",
        stateEventDelayTimer = 0,
        modData = {},
        vars = { bPathfind = opts.bPathfind == true, bMoving = opts.bMoving == true },
        events = {},
        stateChanges = {},
        bumpHistory = {},
        pfbCancelCount = 0,
        sounds = {},
        target = nil,
        attackedBy = nil,
    }
    function z:getX() return self.x end
    function z:getY() return self.y end
    function z:getZ() return self.z end
    function z:setX(v) self.x = v end
    function z:setY(v) self.y = v end
    function z:getOnlineID() return self.onlineID end
    function z:getHealth() return self.health end
    function z:setHealth(v) self.health = v end
    function z:isDead() return self.dead end
    function z:isOnFloor() return self.onFloor end
    function z:setOnFloor(v) self.onFloor = v == true end
    function z:isCrawling() return self.crawling end
    function z:isProne() return self.prone end
    function z:isKnockedDown() return self.knockedDown end
    function z:setKnockedDown(v) self.knockedDown = v == true end
    function z:isStaggerBack() return self.staggerBack end
    function z:setStaggerBack(v) self.staggerBack = v == true end
    function z:getHitReaction() return self.hitReaction end
    function z:setHitReaction(v) self.hitReaction = tostring(v or "") end
    function z:setHitForce(v) self.hitForce = v end
    function z:setStaggerTimeMod(v) self.staggerTimeMod = v end
    function z:setPlayerAttackPosition(v) self.playerAttackPosition = tostring(v or "") end
    function z:setHitFromBehind(v) self.hitFromBehind = v == true end
    function z:setUsePhysicHitReaction(v) self.usePhysicHitReaction = v == true end
    function z:getBumpType() return self.bumpType end
    function z:setBumpType(v)
        self.bumpType = tostring(v or "")
        self.bumpHistory[#self.bumpHistory + 1] = self.bumpType
    end
    function z:setBumpDone(v) self.bumpDone = v == true end
    function z:setBumpFall(v) self.bumpFall = v == true end
    function z:setBumpedChr(v) self.bumpedChr = v end
    function z:getActionStateName() return self.actionState end
    function z:setStateEventDelayTimer(v) self.stateEventDelayTimer = v end
    function z:getModData() return self.modData end
    function z:setVariable(k, v) self.vars[k] = v end
    function z:getVariableBoolean(k) return self.vars[k] == true end
    function z:getVariableString(k) return tostring(self.vars[k] or "") end
    function z:clearVariable(k) self.vars[k] = nil end
    function z:reportEvent(ev) self.events[#self.events + 1] = ev end
    function z:changeState(st)
        self.stateChanges[#self.stateChanges + 1] = st
        if st == "idle" then self.actionState = "idle" end
        if st == "staggerback" then self.actionState = "staggerback" end
    end
    function z:getPathFindBehavior2()
        return { cancel = function() z.pfbCancelCount = z.pfbCancelCount + 1 end }
    end
    function z:setPath2() end
    function z:faceThisObject() end
    function z:setZombiesDontAttack() end
    function z:setNoTeeth() end
    function z:isNoTeeth() return false end
    function z:playSound(s) self.sounds[#self.sounds + 1] = s end
    function z:getTarget() return self.target end
    function z:setTarget(v) self.target = v end
    function z:setAttackedBy(v) self.attackedBy = v end
    function z:setCriticalHit() end
    function z:testDotSide() return opts.dotSide or "FRONT" end
    function z:isBehind() return opts.behind == true end
    function z:Hit(weapon, wielder, dmg)
        -- Simulate Build 42 CombatManager.processHit setting usePhysicHitReaction
        -- to true on ranged hits.
        if weapon and weapon.isRanged and weapon:isRanged() then
            self.usePhysicHitReaction = true
        end
        self.health = self.health - dmg
        self.actionState = "hitreaction"
        self.hitReaction = wielder and wielder:getVariableString("ZombieHitReaction") or ""
        return dmg
    end
    return z
end

T.suite("combat_zombies.zombie_bite_and_reaction_freeze", function()
    T.test("ranged_and_shove_freeze_invariants", function()
        local now = 1000
        ZombieIdleState = { instance = function() return "idle" end }
        StaggerBackState = { instance = function() return "staggerback" end }
        getCell = function()
            return {
                getGridSquare = function()
                    return {
                        isFree = function() return true end,
                        isSolid = function() return false end,
                        isSolidTrans = function() return false end,
                    }
                end,
            }
        end

        PNC = {
            Core = {
                Now = function() return now end,
                IsAuthority = function() return true end,
                IsManagedNPCBody = function() return false end,
            },
            Const = {},
            Skills = { GetLevel = function() return 5 end },
            ZombieAggro = { OnZombieProvoked = function() end },
        }

        T.load("ProjectHoomans", "shared", "PNC/Core/Combat/PNC_Combat_ZombieReaction.lua")
        local ZR = PNC.CombatZombieReaction

        local attacker = makeMockZombie({ x = 0, y = 0, onlineID = 10 })
        local rifle = {
            getFullType = function() return "Base.AssaultRifle" end,
            getSubCategory = function() return "Firearm" end,
            getCategory = function() return "Weapon" end,
            getDamageCategory = function() return "" end,
            isRanged = function() return true end,
            isTwoHandWeapon = function() return true end,
            getPushBackMod = function() return 0.5 end,
            getKnockdownMod = function() return 1.0 end,
            isAlwaysKnockdown = function() return false end,
            getCriticalChance = function() return 25 end,
        }

        -- 1. Prone/crawling zombie shot by firearm MUST resolve to "Floor" (never Shot*)
        local crawler = makeMockZombie({ x = 2, y = 0, onFloor = true, crawling = true, onlineID = 21 })
        local floorShot = ZR.ResolveReactionProfile(
            { id = "npc-1", traits = {} }, attacker, crawler,
            { attackType = "ranged", attackKind = "ranged", weaponItem = rifle },
            { roll = 0.2 }
        )
        T.equal(floorShot.hitReaction, "Floor", "ranged hit on floored zombie must resolve Floor")
        T.equal(floorShot.knockdown, false, "floored zombie hit must not re-set knockdown")

        -- 2. Standing ranged knockdown MUST promote non-knockdown Shot* strings to
        --    Build 42 to_knockeddown-* strings AND clear usePhysicHitReaction after Hit()
        local standing = makeMockZombie({ x = 2, y = 0, onlineID = 22 })
        local kdProfile = ZR.ResolveReactionProfile(
            { id = "npc-1", traits = {} }, attacker, standing,
            { attackType = "ranged", attackKind = "ranged", weaponItem = rifle },
            { playerAttackPosition = "FRONT", hitFromBehind = false, roll = 0.01 }
        )
        T.truthy(kdProfile.hitReaction ~= nil, "standing ranged hit resolves reaction")
        local applied = ZR.ApplyWeaponHit(attacker, standing, rifle, 0.3, {
            kind = "ranged",
            hitReaction = "ShotBelly",
            hitForce = 0.72,
            knockdown = true,
            playerAttackPosition = "FRONT",
            settleMs = 450,
        })
        T.equal(applied, true, "ApplyWeaponHit succeeded")
        T.equal(standing.hitReaction, "ShotChestStepL",
            "knockdown ShotBelly must promote to Build 42 to_knockeddown-shotChestL key ShotChestStepL")
        T.equal(standing.usePhysicHitReaction, false,
            "ApplyWeaponHit must clear CombatManager usePhysicHitReaction=true after Hit()")

        -- 3. Normal settleMs expiry MUST NOT clear HitReaction("") while zombie is
        --    still inside hitreaction (prevents empty ShotDefault.xml freeze)
        now = 1500
        local stillWatching = ZR.Pump(standing, now)
        T.equal(stillWatching, true, "Pump keeps watching while still inside hitreaction before watchdog")
        T.equal(standing.hitReaction, "ShotChestStepL",
            "normal settleMs expiry must never wipe HitReaction('') mid-state")
        T.equal(#standing.stateChanges, 0, "must not force idle during normal clip playback")

        -- 4. Hard stuck-state watchdog recovers wedged hitreaction cleanly to ZombieIdleState
        now = 3500
        local afterWatchdog = ZR.Pump(standing, now)
        T.equal(afterWatchdog, false, "watchdog clears reaction tracking after recovery")
        T.equal(standing.actionState, "idle", "watchdog returns wedged hitreaction zombie to ZombieIdleState")
        T.equal(standing.knockedDown, false, "watchdog clears stale knockedDown")
        T.equal(standing.staggerBack, false, "watchdog clears stale staggerBack")
        T.equal(standing.hitReaction, "", "watchdog clears HitReaction only when forcing exit")

        -- 5. Shove on previously shot zombie clears usePhysicHitReaction (no staggerback-ragdoll)
        --    and maps BEHIND -> BACK for knockdown shoves, avoiding 0.4 hitForce gap
        local shoveTarget = makeMockZombie({
            x = 0.8, y = 0, onlineID = 23,
            usePhysicHitReaction = true,
            dotSide = "BEHIND",
            behind = true,
        })
        local shoveOk = ZR.Start(attacker, shoveTarget, {
            kind = "shove",
            hitForce = 0.40,
            knockdown = true,
            hitFromBehind = true,
            playerAttackPosition = "BEHIND",
            durationMs = 240,
            settleMs = 500,
        })
        T.equal(shoveOk, true, "shove started")
        T.equal(shoveTarget.usePhysicHitReaction, false,
            "shove must clear usePhysicHitReaction so staggerback-ragdoll cannot trap zombie")
        T.equal(shoveTarget.playerAttackPosition, "BACK",
            "knockdown shove from BEHIND must map to BACK for to_staggerback-knockeddown-fromBehind.xml")
        T.truthy(shoveTarget.hitForce ~= 0.40,
            "hitForce must avoid exact 0.4 AnimSet gap")
        T.equal(shoveTarget.staggerBack, true, "shove sets staggerBack")
        T.equal(shoveTarget.knockedDown, true, "knockdown shove sets knockedDown")

        -- 6. Listen-host / SP loopback deduplication on ApplyReplicatedHit
        local seq = shoveTarget.modData.PNC_CombatReaction.lastAppliedSeq
        T.truthy(seq ~= nil, "shove stamps lastAppliedSeq")
        local dupApplied = ZR.ApplyReplicatedHit(attacker, shoveTarget, {
            kind = "shove",
            stagger = true,
            knockdown = true,
            reactionSeq = seq,
        })
        T.equal(dupApplied, false, "duplicate loopback reactionSeq must be ignored")

        -- 7. PumpAll pumps tracked zombies even outside ZombieAggro.ActiveSet
        shoveTarget.actionState = "staggerback"
        now = 6500
        local pumpedCount = ZR.PumpAll(now)
        T.truthy(pumpedCount >= 1, "PumpAll sweeps active reaction zombies")
        T.equal(shoveTarget.actionState, "idle", "PumpAll watchdog recovers wedged staggerback zombie")
        T.equal(shoveTarget.knockedDown, false, "PumpAll watchdog clears stale knockedDown")
    end)

    T.test("unified_sp_and_mp_bite_phases_and_dedup", function()
        local now = 2000
        local sentPackets = {}
        local npcBumps = {}
        local remoteClients = false
        local localClient = true

        PsychopatzCore = {
            RuntimeRole = {
                HasLocalClient = function() return localClient end,
                HasRemoteClients = function() return remoteClients end,
            },
        }
        ZombieIdleState = { instance = function() return "idle" end }
        local cellZombies = {}
        local function makeJavaList(items)
            return {
                size = function() return #items end,
                get = function(_, idx) return items[idx + 1] end,
            }
        end
        getCell = function()
            return {
                getZombieList = function() return makeJavaList(cellZombies) end,
            }
        end

        local wildZombie = makeMockZombie({
            x = 0, y = 0, onlineID = 55,
            bPathfind = true, bMoving = true,
        })
        local npcBody = makeMockZombie({
            x = 0.7, y = 0, onlineID = 66,
            dotSide = "LEFT",
        })
        cellZombies = { wildZombie, npcBody }
        local record = { id = "npc-bite-1", runtime = {} }

        local handlers = {}
        PNC = {
            Const = {
                CMD_ZOMBIE_BITE = "ZombieBite",
                CMD_ZOMBIE_REACTION = "ZombieReaction",
                CMD_FIREARM_SHOT = "FirearmShot",
                ZOMBIE_BITE_APPLY_DELAY_MS = 450,
                BITE_RELEASE_TIMEOUT_MS = 650,
            },
            Core = {
                Now = function() return now end,
                IsAuthority = function() return true end,
            },
            Network = {
                ClientState = { snapshots = { ["npc-bite-1"] = record } },
                Internal = {
                    SendToInterestedNPC = function(npcId, cmd, payload)
                        sentPackets[#sentPackets + 1] = {
                            npcId = npcId, cmd = cmd, payload = payload,
                        }
                        return 1
                    end,
                },
            },
            Animation = {
                PlayBump = function(body, _, bumpType)
                    npcBumps[#npcBumps + 1] = { body = body, bumpType = bumpType }
                    return true, "played"
                end,
            },
            ZombieAggro = {
                State = { bites = {} },
                BiteInternal = {},
            },
            Client = {
                Internal = {
                    RegisterServerCommand = function(cmd, fn) handlers[cmd] = fn end,
                },
            },
        }

        T.load("ProjectHoomans", "shared", "PNC/Core/Zombies/PNC_ZombieAggro_Bite/PNC_ZombieAggro_Bite_Presentation.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Networking/PNC_Network_CombatEvents.lua")
        T.load("ProjectHoomans", "client", "PNC/Networking/PNC_ClientCombatCommands.lua")

        -- SP mode: HasLocalClient=true, HasRemoteClients=false -> local presenter runs directly, 0 packets
        local okSP = PNC.Network.BroadcastZombieBite(
            wildZombie, npcBody, "npc-bite-1", "start",
            "PNC_ZombieBiteStart", nil, "PNC_NPCBiteReactLeft",
            { record = record, attackSide = "left", now = now }
        )
        T.equal(okSP, true, "SP BroadcastZombieBite runs shared presenter directly")
        T.equal(#sentPackets, 0, "SP sends zero network packets")
        T.equal(wildZombie.bumpType, "PNC_ZombieBiteStart", "SP wild zombie enters bite start")
        T.equal(wildZombie.vars.bPathfind, false, "SP wild zombie clears bPathfind")
        T.equal(wildZombie.vars.bMovingNetwork, nil,
            "SP wild zombie must never write read-only bMovingNetwork")
        T.equal(wildZombie.vars.PNCActor, nil, "SP wild zombie never receives PNCActor")
        T.equal(npcBumps[1].bumpType, "PNC_NPCBiteReactLeft", "SP NPC plays side-matched reaction")

        -- Listen-Host mode: HasLocalClient=true, HasRemoteClients=true -> runs locally + sends packet;
        -- loopback packet with same eventSeq is deduplicated by client handler!
        remoteClients = true
        local prevBumpCount = #wildZombie.bumpHistory
        local okHost = PNC.Network.BroadcastZombieBite(
            wildZombie, npcBody, "npc-bite-1", "impact",
            "PNC_Bite", "bite", "PNC_NPCBiteReactLeft",
            { record = record, attackSide = "left", soundName = "ZombieBite", now = now + 450 }
        )
        T.equal(okHost, true, "Listen-Host BroadcastZombieBite succeeds")
        T.equal(#sentPackets, 1, "Listen-Host replicates 1 packet to interested clients")
        T.equal(sentPackets[1].payload.soundName, "ZombieBite",
            "MP bite payload must replicate soundName for dedicated-server audio parity")
        T.equal(#wildZombie.bumpHistory, prevBumpCount + 1, "Listen-Host applied impact once locally")
        T.equal(wildZombie.sounds[1], "ZombieBite",
            "Listen-Host plays impact sound once via shared presenter")

        -- Feed the exact packet back to the local client handler (simulating host loopback)
        handlers.ZombieBite(sentPackets[1].payload)
        T.equal(#wildZombie.bumpHistory, prevBumpCount + 1,
            "Listen-Host loopback must not double-apply the same eventSeq")
        T.equal(#wildZombie.sounds, 1,
            "Listen-Host loopback must not double-play impact sound")

        -- Remote MP client (fresh replica zombie with no PNC_LastBiteEventSeq) applies the exact same packet!
        local remoteWild = makeMockZombie({ x = 0, y = 0, onlineID = 55, bPathfind = true })
        local remoteNpc = makeMockZombie({ x = 0.7, y = 0, onlineID = 66 })
        cellZombies = { remoteWild, remoteNpc }
        handlers.ZombieBite(sentPackets[1].payload)
        T.equal(remoteWild.bumpType, "PNC_Bite", "Remote MP client applies impact bite animation")
        T.equal(remoteWild.vars.bPathfind, false, "Remote MP client clears bPathfind before bumped")
        T.equal(remoteWild.sounds[1], "ZombieBite",
            "Remote MP client plays replicated impact sound")
        T.equal(npcBumps[#npcBumps].body, remoteNpc, "Remote MP client animates victim NPC replica")

        -- Fail phase plays Zombie_Bite_Fail on both SP and MP
        handlers.ZombieBite({
            attackerOnlineID = 55,
            targetOnlineID = 66,
            npcId = "npc-bite-1",
            phase = "fail",
            bumpType = "PNC_ZombieBiteFail",
            npcBumpType = "PNC_NPCBiteDefended",
            eventSeq = sentPackets[1].payload.eventSeq + 1,
        })
        T.equal(remoteWild.bumpType, "PNC_ZombieBiteFail", "Remote MP client plays fail clip on miss")
    end)

    T.test("bite_pursuit_lock_and_no_double_shove_on_parry", function()
        local now = 3000
        local reactionStarts = 0
        local reactionBroadcasts = 0
        local shoveCalls = 0

        PsychopatzCore = {
            RuntimeRole = {
                HasLocalClient = function() return true end,
                HasRemoteClients = function() return false end,
            },
        }
        getCell = function() return {} end

        local wildZombie = makeMockZombie({ x = 0, y = 0, onlineID = 77 })
        local npcBody = makeMockZombie({ x = 0.7, y = 0, onlineID = 88 })
        local record = {
            id = "npc-parry-1",
            alive = true,
            presenceState = "live",
            health = { state = "normal" },
            runtime = {},
        }

        PNC = {
            Const = {
                PRESENCE_LIVE = "live",
                ZOMBIE_BITE_APPLY_DELAY_MS = 450,
                BITE_RELEASE_TIMEOUT_MS = 650,
                NPC_ZOMBIE_DEFENSE_PUSH_CHANCE = 1.0,
            },
            Core = {
                Now = function() return now end,
                IsAuthority = function() return true end,
                DistanceSq = function(x1, y1, x2, y2)
                    local dx, dy = x2 - x1, y2 - y1
                    return dx * dx + dy * dy
                end,
                LogRecordDebug = function() end,
            },
            Registry = {
                Get = function(id) return id == record.id and record or nil end,
            },
            Sandbox = {
                CanZombieTargetRecord = function() return true end,
            },
            Animation = {
                PlayBump = function() return true, "played" end,
            },
            CombatZombieReaction = {
                Start = function(_, zombie)
                    reactionStarts = reactionStarts + 1
                    -- Confirm NearMiss released PNCZombieBitingNPC before starting parry stagger.
                    T.equal(zombie.vars.PNCZombieBitingNPC, false,
                        "NearMiss parry must release PNCZombieBitingNPC before starting stagger")
                    return true
                end,
                IsDamageReactionStateName = function() return false end,
            },
            CombatUnarmed = {
                ApplyZombieShove = function()
                    shoveCalls = shoveCalls + 1
                    return true
                end,
            },
            CombatDefense = {
                ResolveZombieAttack = function(rec, body, z, ts)
                    local pushRoll, pushed =
                        PNC.CombatDefense.Internal.ResolveNearMiss(rec, body, z, ts, 1.0)
                    return true, { outcome = "avoided_push", pushed = pushed, roll = pushRoll }
                end,
                Internal = {
                    RandomUnit = function() return 0.0 end,
                    SettingNumber = function(_, default) return default end,
                },
            },
            Network = {
                BroadcastZombieReaction = function()
                    reactionBroadcasts = reactionBroadcasts + 1
                    return true
                end,
            },
            ZombieAggro = {
                State = { bites = {} },
                Internal = {
                    isManagedNPCBody = function() return false end,
                    rememberZombieAttacker = function() end,
                },
                BiteInternal = {},
            },
        }

        T.load("ProjectHoomans", "shared", "PNC/Core/Zombies/PNC_ZombieAggro_Update_Core.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Zombies/PNC_ZombieAggro_Bite/PNC_ZombieAggro_Bite_Lane.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Zombies/PNC_ZombieAggro_Bite/PNC_ZombieAggro_Bite_Diagnostics.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Zombies/PNC_ZombieAggro_Bite/PNC_ZombieAggro_Bite_Presentation.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Zombies/PNC_ZombieAggro_Bite/PNC_ZombieAggro_Bite_Grapple.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Zombies/PNC_ZombieAggro_Bite/PNC_ZombieAggro_Bite_Damage.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Combat/PNC_Combat_Defense/PNC_Combat_Defense_NearMiss.lua")

        -- 1. PNCZombieBitingNPC locks pursuit so RequestCoordinatePath cannot cancel bumped on frame 1.
        wildZombie.vars.PNCZombieBitingNPC = true
        wildZombie.actionState = "idle"
        T.equal(PNC.ZombieAggro.IsPursuitActionLocked(wildZombie), true,
            "PNCZombieBitingNPC must lock pursuit even while actionState transitions into bumped")

        -- 2. Defended near-miss parry triggers exactly one push reaction (no double-shove).
        local entry = {
            zombieId = "z77",
            npcId = record.id,
            zombie = wildZombie,
            npcBody = npcBody,
            bumpType = "Bite",
            phase = "windup",
            attackSide = "front",
        }
        PNC.ZombieAggro.BiteInternal.ApplyBiteDamage(entry, record, wildZombie, npcBody, now)
        T.equal(reactionStarts, 1, "NearMiss parry starts stagger reaction exactly once")
        T.equal(shoveCalls, 0, "ResolveGrappleOutcome must not double-shove when NearMiss already pushed")
        T.equal(wildZombie.sounds[#wildZombie.sounds], "ZombieThumpGeneric",
            "Defended parry plays ZombieThumpGeneric via shared presenter")
    end)

    T.test("indoor_stair_recovery_time_budget_and_log_hygiene", function()
        local now = 10000
        local wallMs = 10000
        local warns = {}
        local stairTiles = { ["10:20:0"] = true, ["10:21:0"] = true }
        local function makeSquare(x, y, z)
            local key = tostring(x) .. ":" .. tostring(y) .. ":" .. tostring(z)
            return {
                HasStairs = function() return stairTiles[key] == true end,
                isOutside = function() return false end,
                getRoom = function() return "hallway" end,
                isBlockedTo = function() return false end,
                isFree = function() return true end,
            }
        end
        getCell = function()
            return {
                getGridSquare = function(_, x, y, z) return makeSquare(x, y, z) end,
            }
        end
        getTimestampMs = function() return wallMs end

        PNC = {
            Const = {
                ZOMBIE_AGGRO_MAX_PER_TICK = 24,
                ZOMBIE_AGGRO_MAX_TICK_MS = 8,
                ZOMBIE_BITE_DISTANCE = 1.2,
                ZOMBIE_AGGRO_ACTIVE_TTL_MS = 5000,
            },
            Core = {
                Now = function() return now end,
                LogWarn = function(msg) warns[#warns + 1] = msg end,
                Log = function() end,
                DistanceSq = function(x1, y1, x2, y2)
                    local dx, dy = x2 - x1, y2 - y1
                    return dx * dx + dy * dy
                end,
            },
            TraversalQuery = {
                GetOccupancyReason = function() return "free" end,
                FindNearestOccupable = function(x, y, z) return math.floor(x) + 0.5, math.floor(y) + 0.5, z end,
            },
            PathService = {
                Internal = {
                    POSITION_RECOVERY_LOG_INTERVAL_MS = 5000,
                    syncRecordPosition = function() end,
                    clearBlockedStep = function() end,
                    getActionStateName = function() return "idle" end,
                    hasPath2 = function() return false end,
                    describeGoal = function() return "0,0,0" end,
                    describeZombieTarget = function() return "nil" end,
                    isMovementDebugEnabled = function() return false end,
                },
            },
            LiveBodyControl = {
                IsTraversalBumpType = function(bt) return bt == "PNC_LegacyClimbFenceEnd" end,
                IsNativePassageState = function(st) return st == "climbfence" end,
                GetActionContextStateName = function(z) return z:getActionStateName() end,
            },
            Animation = {
                PlayBump = function()
                    warns[#warns + 1] = "unexpected_play_bump"
                    return true
                end,
            },
            ZombieAggro = {
                State = { bites = {} },
                Internal = {
                    ensureZombieID = function(z) return tostring(z.onlineID) end,
                },
                BiteInternal = {},
            },
        }
        PNC.PathService.Internal.Core = PNC.Core

        T.load("ProjectHoomans", "shared", "PNC/Core/Pathing/PNC_PathService/Context/PNC_PathService_Context_PositionRecovery.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Pathing/PNC_PathService/PNC_PathService_Logging.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Zombies/PNC_ZombieAggro_ActiveSet.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Zombies/PNC_ZombieAggro_Bite/PNC_ZombieAggro_Bite_Presentation.lua")

        -- 1. NPC on indoor staircase with fractional Z must NOT be yanked by fractional_furniture_z
        local stairNpc = makeMockZombie({ x = 10.5, y = 20.5, z = 0.44, onlineID = 201 })
        local rec = { id = "npc-stairs", name = "Stair NPC", runtime = {} }
        local lane = {}
        local recovered, reason = PNC.PathService.Internal.repairInvalidBodyPosition(rec, stairNpc, lane, now)
        T.equal(recovered, false, "NPC on stairs must not be teleported by fractional_furniture_z")
        T.equal(reason, "on_stairs", "stair guard returns on_stairs reason")
        T.equal(#warns, 0, "stair guard emits zero position recovery warnings")

        -- Non-stair fractional Z (e.g. stuck on bed mattress) still recovers cleanly off stairs
        local bedNpc = makeMockZombie({ x = 30.5, y = 40.5, z = 0.44, onlineID = 202 })
        local bedLane = {}
        local bedRecovered, bedReason = PNC.PathService.Internal.repairInvalidBodyPosition(rec, bedNpc, bedLane, now)
        T.equal(bedRecovered, true, "non-stair fractional Z still recovers")
        T.equal(bedReason, "fractional_furniture_z", "non-stair fractional Z keeps fractional_furniture_z reason")

        -- 2. logMoveWarning throttles per-NPC across recreated combat kiting lanes
        local warnsBefore = #warns
        PNC.PathService.Internal.logMoveWarning(rec, stairNpc, { phase = "active", ownerMode = "engine_path" }, "suppress_state", "walktoward", "")
        PNC.PathService.Internal.logMoveWarning(rec, stairNpc, { phase = "active", ownerMode = "engine_path" }, "suppress_state", "walktoward", "")
        T.equal(#warns, warnsBefore + 1, "per-NPC warning throttle suppresses duplicate warnings across fresh lanes")

        -- 3. PlayNPCVictimVisual skips PlayBump cleanly during active traversal bump
        local climbingNpc = makeMockZombie({ x = 5, y = 5, onlineID = 203 })
        climbingNpc.modData.PNC_BumpActionLease = true
        climbingNpc.modData.PNC_BumpRequestedType = "PNC_LegacyClimbFenceEnd"
        local played, playReason = PNC.ZombieAggro.BiteInternal.PlayNPCVictimVisual(
            climbingNpc, rec, "PNC_NPCBiteDefended", nil, 900, now, "front"
        )
        T.equal(played, false, "victim bite visual yields while NPC holds traversal bump")
        T.equal(playReason, "traversal_owner", "returns traversal_owner without calling PlayBump")

        -- 4. ZombieAggro.PumpActiveSet respects ZOMBIE_AGGRO_MAX_TICK_MS wall-clock budget
        for i = 1, 10 do
            local z = makeMockZombie({ x = i, y = 0, onlineID = 300 + i })
            PNC.ZombieAggro.Activate(z, now, "near_npc", 5000, true)
        end
        local processed = PNC.ZombieAggro.PumpActiveSet(now, function()
            wallMs = wallMs + 5
            return 150, nil, false
        end)
        T.equal(processed, 2, "PumpActiveSet yields once 8ms wall-clock budget is reached (2 x 5ms = 10ms)")
    end)
end)
