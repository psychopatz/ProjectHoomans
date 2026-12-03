local T = require "tests/support/test"

T.addPackagePaths()

local now = 1000
local strengthLevel = 5
local sentServerCommands = {}

local function makeZombie(opts)
    opts = opts or {}
    local modData = opts.modData or {}
    local vars = {}
    local z = {
        x = opts.x or 1,
        y = opts.y or 0,
        z = opts.z or 0,
        health = opts.health or 1.5,
        dead = opts.dead == true,
        onFloor = opts.onFloor == true,
        knockedDown = opts.knockedDown == true,
        crawling = opts.crawling == true,
        prone = opts.prone == true,
        onlineID = opts.onlineID or 42,
        actionState = opts.actionState or "idle",
        hitReaction = "",
        hitForce = 0,
        staggerTimeMod = nil,
        staggerBack = false,
        bumpType = "",
        bumpDone = true,
        attackedBy = nil,
        hitFromBehind = false,
        playerAttackPosition = nil,
        criticalHit = false,
        target = nil,
        events = {},
        stateChanges = {},
        hitCalls = {},
        pathRequests = 0,
        vars = vars,
    }
    function z:isDead() return self.dead or self.health <= 0 end
    function z:getX() return self.x end
    function z:setX(v) self.x = v end
    function z:getY() return self.y end
    function z:setY(v) self.y = v end
    function z:getZ() return self.z end
    function z:setZ(v) self.z = v end
    function z:getHealth() return self.health end
    function z:setHealth(v) self.health = v end
    function z:Kill() self.dead = true; self.health = 0 end
    function z:getOnlineID() return self.onlineID end
    function z:getModData() return modData end
    function z:getActionStateName() return self.actionState end
    function z:isOnFloor() return self.onFloor end
    function z:isKnockedDown() return self.knockedDown end
    function z:isCrawling() return self.crawling end
    function z:isProne() return self.prone end
    function z:isUseless() return false end
    function z:setUseless() end
    function z:setAttackedBy(v) self.attackedBy = v end
    function z:getAttackedBy() return self.attackedBy end
    function z:setTarget(v) self.target = v end
    function z:getTarget() return self.target end
    function z:clearAggroList() end
    function z:setTargetSeenTime() end
    function z:setHitForce(v) self.hitForce = v end
    function z:setStaggerTimeMod(v) self.staggerTimeMod = v end
    function z:setHitReaction(v) self.hitReaction = v end
    function z:setStaggerBack(v) self.staggerBack = v end
    function z:setKnockedDown(v) self.knockedDown = v end
    function z:setHitFromBehind(v) self.hitFromBehind = v end
    function z:setPlayerAttackPosition(v) self.playerAttackPosition = v end
    function z:setBumpType(v) self.bumpType = v end
    function z:getBumpType() return self.bumpType end
    function z:setBumpDone(v) self.bumpDone = v end
    function z:setStateEventDelayTimer(v) self.delayTimer = v end
    function z:reportEvent(ev) self.events[#self.events + 1] = ev end
    function z:setVariable(k, v) self.vars[k] = v end
    function z:getVariableString(k) return tostring(self.vars[k] or "") end
    function z:clearVariable(k) self.vars[k] = nil end
    function z:setCriticalHit(v) self.criticalHit = v == true end
    function z:isCriticalHit() return self.criticalHit == true end
    function z:isBehind() return opts.isBehind == true end
    function z:testDotSide() return opts.dotSide or "FRONT" end
    function z:changeState(st)
        self.stateChanges[#self.stateChanges + 1] = st and st.name or tostring(st)
    end
    function z:getCurrentState() return nil end
    function z:getPathFindBehavior2()
        return {
            cancel = function() end,
            reset = function() end,
            pathToLocationF = function() z.pathRequests = z.pathRequests + 1 end,
        }
    end
    function z:pathToLocationF() self.pathRequests = self.pathRequests + 1 end
    function z:setPath2() end
    function z:faceLocation() end
    function z:faceThisObject() end
    function z:Hit(weapon, wielder, dmg)
        self.hitCalls[#self.hitCalls + 1] = {
            weapon = weapon,
            wielder = wielder,
            dmg = dmg,
            zombieHitReaction = wielder and wielder.vars and wielder.vars.ZombieHitReaction or nil,
            wielderCrit = wielder and wielder.criticalHit == true or false,
        }
        if opts.hitFails ~= true then
            self.health = self.health - (tonumber(dmg) or 0)
            -- Mirror IsoZombie.java:4275 installing wielder as native target.
            self.target = wielder
        end
    end
    return z
end

local function makeWeapon(spec)
    return {
        getFullType = function() return spec.fullType or "" end,
        getSubCategory = function() return spec.subCategory or "" end,
        getCategory = function() return spec.category or "Weapon" end,
        getDamageCategory = function() return spec.damageCategory or "" end,
        isRanged = function() return spec.isRanged == true end,
        isTwoHandWeapon = function() return spec.twoHanded == true end,
        getPushBackMod = function() return spec.pushBackMod end,
        getKnockdownMod = function() return spec.knockdownMod end,
        isAlwaysKnockdown = function() return spec.alwaysKnockdown == true end,
        isKnockBackOnNoDeath = function() return spec.knockBackOnNoDeath end,
        getCriticalChance = function() return spec.critChance or 15 end,
        getStaggerBackTimeMod = function() return spec.staggerTimeMod end,
    }
end

StaggerBackState = {
    instance = function() return { name = "staggerback" } end,
}
PathFindState = {
    instance = function() return { name = "pathfind" } end,
}
isServer = function() return true end
isClient = function() return false end
sendServerCommand = function(player, mod, cmd, payload)
    sentServerCommands[#sentServerCommands + 1] = {
        player = player,
        mod = mod,
        cmd = cmd,
        payload = payload,
    }
end
getCell = function()
    return {
        getFakeZombieForHit = function() return makeZombie({ onlineID = -1 }) end,
    }
end

PNC = {
    Core = {
        Now = function() return now end,
        IsAuthority = function() return true end,
        DistanceSq = function(x1, y1, x2, y2)
            local dx = x1 - x2
            local dy = y1 - y2
            return dx * dx + dy * dy
        end,
        IsManagedNPCBody = function() return false end,
    },
    Const = {
        CMD_ZOMBIE_REACTION = "ZombieReaction",
        ZOMBIE_BITE_DISTANCE = 1.2,
        ZOMBIE_NPC_AGGRO_LEASE_MS = 1100,
    },
    Skills = {
        GetLevel = function(_, skill)
            if skill == "Strength" then return strengthLevel end
            return 0
        end,
    },
    Network = {
        Internal = {
            SendToInterestedNPC = function(_, cmd, payload)
                sentServerCommands[#sentServerCommands + 1] = {
                    cmd = cmd,
                    payload = payload,
                }
                return 1
            end,
            SendToPlayer = function() end,
        },
    },
    Combat = { Internal = { AttackExecution = {} } },
    CombatResolution = {},
}

T.load("ProjectHoomans", "shared", "PNC/Core/Combat/PNC_Combat_ZombieReaction.lua")
T.load("ProjectHoomans", "shared", "PNC/Core/Combat/PNC_Combat_Unarmed.lua")
T.load("ProjectHoomans", "shared", "PNC/Core/Networking/PNC_Network_CombatEvents.lua")
T.load("ProjectHoomans", "shared", "PNC/Core/Combat/CombatResolution/PNC_CombatResolution_Zombie.lua")
T.load("ProjectHoomans", "shared", "PNC/Core/Combat/AttackExecution/PNC_AttackExecution_Damage.lua")

local ZR = PNC.CombatZombieReaction
local Unarmed = PNC.CombatUnarmed
local Resolution = PNC.CombatResolution

local attackerRecord = { id = "npc-1", traits = {}, x = 0, y = 0, z = 0 }
local attacker = makeZombie({ x = 0, y = 0, onlineID = 101 })
local victim = makeZombie({ x = 0.8, y = 0, onlineID = 202 })

-- 1. Heavy 2H vs 1H Blunt vs Short Blade vs Spear vs Barehand profiles
local sledge = makeWeapon({
    fullType = "Base.Sledgehammer",
    subCategory = "TwoHanded",
    twoHanded = true,
    pushBackMod = 1.0,
    knockdownMod = 2.0,
})
local heavyProfile = ZR.ResolveReactionProfile(
    attackerRecord, attacker, victim,
    { attackType = "melee", attackKind = "melee", weaponItem = sledge },
    { roll = 0.05 }
)
T.equal(heavyProfile.weaponFamily, "heavy_2h", "sledgehammer should classify as heavy_2h")
T.equal(heavyProfile.mode, "hitreaction", "heavy_2h uses hitreaction mode")
T.truthy(heavyProfile.hitReaction ~= nil and heavyProfile.hitReaction ~= "HitReaction",
    "heavy_2h must resolve a valid vanilla HitReaction")
T.truthy(heavyProfile.hitForce >= 0.90, "heavy_2h hitForce should be high")
T.equal(heavyProfile.knockdown, true, "heavy_2h low roll should roll knockdown")

local hammer = makeWeapon({
    fullType = "Base.Hammer",
    subCategory = "Swinging",
    twoHanded = false,
    pushBackMod = 0.5,
    knockdownMod = 1.0,
})
local oneHandProfile = ZR.ResolveReactionProfile(
    attackerRecord, attacker, victim,
    { attackType = "melee", attackKind = "melee", weaponItem = hammer },
    { roll = 0.80 }
)
T.equal(oneHandProfile.weaponFamily, "onehanded", "hammer should classify as onehanded")
T.truthy(oneHandProfile.hitForce > 0.40 and oneHandProfile.hitForce < heavyProfile.hitForce,
    "1H blunt hitForce should exceed 0.4 stagger threshold and stay below heavy 2H")

local knife = makeWeapon({
    fullType = "Base.HuntingKnife",
    subCategory = "SmallBlade",
    twoHanded = false,
    pushBackMod = 0.3,
    staggerTimeMod = 0.0,
})
local knifeProfile = ZR.ResolveReactionProfile(
    attackerRecord, attacker, victim,
    { attackType = "melee", attackKind = "melee", weaponItem = knife },
    { roll = 0.50 }
)
T.equal(knifeProfile.weaponFamily, "small_blade", "knife should classify as small_blade")
T.equal(knifeProfile.hitReaction, "Uppercut", "non-lethal knife uses Uppercut")
T.equal(knifeProfile.staggerTimeMod, 0.0, "knife preserves Build 42 0.0 staggerTimeMod")
T.truthy(knifeProfile.hitForce < 0.45, "knife hitForce stays in short flinch range")

local knifeKillProfile = ZR.ResolveReactionProfile(
    attackerRecord, attacker, victim,
    { attackType = "melee", attackKind = "melee", weaponItem = knife, lethal = true },
    { roll = 0.50 }
)
T.equal(knifeKillProfile.hitReaction, "KnifeDeath", "lethal knife uses KnifeDeath")

local spear = makeWeapon({
    fullType = "Base.SpearCrafted",
    subCategory = "Spear",
    twoHanded = true,
    pushBackMod = 0.55,
})
local spearProfile = ZR.ResolveReactionProfile(
    attackerRecord, attacker, victim,
    { attackType = "melee", attackKind = "melee", weaponItem = spear },
    { roll = 0.60 }
)
T.equal(spearProfile.weaponFamily, "spear", "spear should classify as spear")
T.equal(spearProfile.hitReaction, "HeadRight", "non-lethal spear uses HeadRight")

local spearKillProfile = ZR.ResolveReactionProfile(
    attackerRecord, attacker, victim,
    { attackType = "melee", attackKind = "melee", weaponItem = spear, lethal = true },
    { roll = 0.10 }
)
T.equal(spearKillProfile.hitReaction, "HitSpearDeath1", "lethal spear uses HitSpearDeath1/2")

local barehandProfile = ZR.ResolveReactionProfile(
    attackerRecord, attacker, victim,
    { attackType = "melee", attackKind = "melee" },
    { roll = 0.80 }
)
T.equal(barehandProfile.weaponFamily, "barehand", "unarmed melee classifies as barehand")
T.equal(barehandProfile.mode, "stagger", "barehand uses stagger mode")
T.equal(barehandProfile.hitReaction, nil, "barehand does not write HitReaction")
T.equal(barehandProfile.stagger, true, "barehand latches stagger")

-- 2. Shove scaling by strength/traits + no invalid "HitReaction" or BumpType("stagger")
local weakRecord = { id = "npc-weak", traits = { "Weak" } }
local strongRecord = { id = "npc-strong", traits = { "Strong" } }
strengthLevel = 2
local weakShove = ZR.ResolveReactionProfile(
    weakRecord, attacker, victim,
    { attackType = "melee", attackKind = "shove" },
    { attackKind = "shove", roll = 0.90 }
)
strengthLevel = 9
local strongShove = ZR.ResolveReactionProfile(
    strongRecord, attacker, victim,
    { attackType = "melee", attackKind = "shove" },
    { attackKind = "shove", hitFromBehind = true, roll = 0.10 }
)
strengthLevel = 5
T.equal(weakShove.hitReaction, nil, "shove must not emit HitReaction")
T.equal(weakShove.stagger, true, "shove uses staggerback")
T.truthy(strongShove.hitForce > weakShove.hitForce, "strong shove exceeds weak shove force")
T.equal(strongShove.knockdown, true, "strong shove from behind rolls knockdown")

local shoveVictim = makeZombie({ x = 0.7, y = 0, onlineID = 203 })
T.truthy(Unarmed.ApplyZombieShove(attacker, shoveVictim, { attackerRecord = strongRecord, heavy = true }))
T.equal(shoveVictim.hitReaction, "", "ApplyZombieShove must not set invalid HitReaction")
T.equal(shoveVictim.staggerBack, true, "ApplyZombieShove must set staggerBack")
T.equal(shoveVictim.bumpType, "", "ApplyZombieShove must not set BumpType('stagger')")
T.equal(shoveVictim.knockedDown, true, "heavy shove sets knockedDown")

-- 3. Ground finisher preserves attackKind="ground" -> "Floor"
local capturedTargetDamage = nil
Resolution.ApplyTargetDamage = function(rec, atkZ, tgt, opts)
    capturedTargetDamage = opts
    return Resolution.ApplyZombieDamage(rec, atkZ, tgt, {
        amount = opts.damage,
        attackType = opts.attackType,
        attackKind = opts.attackKind,
        weaponItem = opts.weaponItem,
        weaponFullType = opts.weaponFullType,
    })
end
local floorVictim = makeZombie({ x = 0.5, y = 0, onFloor = true, onlineID = 204 })
local okGround = PNC.Combat.Internal.applyDamageToZombie(
    attackerRecord, attacker, { worldObject = floorVictim, zombieId = 204 },
    10, "melee", hammer, "Base.Hammer", "ground"
)
T.truthy(okGround, "ground finisher damage applied")
T.equal(capturedTargetDamage.attackKind, "ground", "applyDamageToZombie preserved ground attackKind")
T.equal(floorVictim.hitCalls[#floorVictim.hitCalls].zombieHitReaction, "Floor",
    "ground finisher passed Floor into IsoZombie:Hit")

-- 4. Firearms never emit bare "Shot"
local shotgun = makeWeapon({ fullType = "Base.Shotgun", isRanged = true, twoHanded = true, pushBackMod = 0.8 })
local rifle = makeWeapon({ fullType = "Base.AssaultRifle", isRanged = true, twoHanded = true, pushBackMod = 0.5 })
local pistol = makeWeapon({ fullType = "Base.Pistol", isRanged = true, twoHanded = false, pushBackMod = 0.3 })
local gunTests = {
    { weapon = shotgun, pos = "FRONT", behind = false, crit = false, family = "shotgun" },
    { weapon = rifle, pos = "LEFT", behind = false, crit = false, family = "rifle" },
    { weapon = pistol, pos = "RIGHT", behind = true, crit = false, family = "handgun" },
    { weapon = pistol, pos = "FRONT", behind = false, crit = true, family = "handgun" },
    { weapon = rifle, pos = "FRONT", behind = true, crit = true, family = "rifle" },
}
for i = 1, #gunTests do
    local g = gunTests[i]
    local p = ZR.ResolveReactionProfile(
        attackerRecord, attacker, victim,
        { attackType = "ranged", attackKind = "ranged", weaponItem = g.weapon, critical = g.crit },
        { playerAttackPosition = g.pos, hitFromBehind = g.behind, roll = 0.4 }
    )
    T.equal(p.weaponFamily, g.family, "ranged family match #" .. tostring(i))
    T.truthy(p.hitReaction ~= nil and p.hitReaction ~= "Shot",
        "firearm must never emit bare 'Shot'")
    T.truthy(string.find(p.hitReaction, "Shot", 1, true) == 1,
        "firearm must emit specific Shot* reaction, got " .. tostring(p.hitReaction))
end
T.equal(ZR.NormalizeHitReaction("Shot", nil), nil, "NormalizeHitReaction rejects bare 'Shot'")
T.equal(ZR.NormalizeHitReaction("HitReaction", nil), nil, "NormalizeHitReaction rejects 'HitReaction'")

-- 5. ApplyWeaponHit: attackerZombie passed, ZombieHitReaction transiently set & cleared,
--    close lunge interrupt, and fallback behavior
local lungeVictim = makeZombie({ x = 0.6, y = 0, actionState = "lunge", onlineID = 205 })
local appliedHit = ZR.ApplyWeaponHit(attacker, lungeVictim, sledge, 0.5, {
    kind = "melee",
    hitReaction = "HeadTop",
    hitForce = 1.25,
    staggerTimeMod = 1.2,
    knockdown = true,
    critical = true,
    settleMs = 800,
})
T.truthy(appliedHit, "ApplyWeaponHit succeeded")
T.equal(lungeVictim.hitCalls[1].wielder, attacker, "ApplyWeaponHit passes attackerZombie to Hit()")
T.equal(lungeVictim.hitCalls[1].zombieHitReaction, "HeadTop", "transient ZombieHitReaction set before Hit()")
T.equal(lungeVictim.hitCalls[1].wielderCrit, true, "transient critical flag set before Hit()")
T.equal(attacker.vars.ZombieHitReaction, nil, "transient ZombieHitReaction cleared after Hit()")
T.equal(attacker.criticalHit, false, "transient critical flag cleared after Hit()")
T.equal(lungeVictim.hitForce, 1.25, "post-Hit hitForce restored")
T.equal(lungeVictim.staggerTimeMod, 1.2, "post-Hit staggerTimeMod restored")
T.equal(lungeVictim.knockedDown, true, "post-Hit knockdown applied")
T.equal(lungeVictim.stateChanges[#lungeVictim.stateChanges], "staggerback",
    "close-range lunge victim interrupted into StaggerBackState")
T.equal(lungeVictim.target, nil,
    "ApplyWeaponHit must clear IsoZombie shell from native target after Hit()")

local knifeLungeVictim = makeZombie({ x = 0.6, y = 0, actionState = "attack", onlineID = 207 })
T.truthy(ZR.ApplyWeaponHit(attacker, knifeLungeVictim, knife, 0.3, {
    kind = "melee",
    hitReaction = "Uppercut",
    hitForce = 0.35,
    staggerTimeMod = 0.0,
}))
T.equal(knifeLungeVictim.hitForce, 0.5,
    "close-range lunge interrupt enforces 0.5F hitForce floor (IsoZombie.java:1405)")
T.equal(knifeLungeVictim.stateChanges[#knifeLungeVictim.stateChanges], "staggerback",
    "close-range attack interrupt enters StaggerBackState")

local fallbackVictim = makeZombie({ x = 0.8, y = 0, hitFails = true, onlineID = 206 })
local fallbackOk = ZR.ApplyWeaponHit(attacker, fallbackVictim, hammer, 0.4, {
    kind = "melee",
    hitReaction = "HeadLeft",
    hitForce = 0.72,
    stagger = false,
})
T.equal(fallbackOk, false, "failed Hit() reports false")
T.equal(fallbackVictim.hitReaction, "HeadLeft", "fallback applies valid HitReaction")
T.equal(fallbackVictim.staggerBack, false, "fallback HitReaction does not force staggerBack")
T.equal(fallbackVictim.events[#fallbackVictim.events], "wasHit", "fallback signals wasHit")

-- 6. MP BroadcastZombieReaction -> ApplyReplicatedHit payload fidelity
sentServerCommands = {}
local broadcastVictim = makeZombie({ x = 0.9, y = 0, onlineID = 301 })
T.truthy(PNC.Network.BroadcastZombieReaction(broadcastVictim, attacker, heavyProfile))
T.equal(#sentServerCommands, 1, "BroadcastZombieReaction emitted 1 command")
local payload = sentServerCommands[1].payload
T.equal(payload.weaponFamily, "heavy_2h", "payload includes weaponFamily")
T.equal(payload.hitReaction, heavyProfile.hitReaction, "payload includes valid hitReaction")
T.equal(payload.hitForce, heavyProfile.hitForce, "payload includes hitForce")
T.equal(payload.knockdown, true, "payload includes knockdown")
T.equal(payload.settleMs, heavyProfile.settleMs, "payload includes settleMs")

local replicaVictim = makeZombie({ x = 0.9, y = 0, onlineID = 301 })
T.truthy(ZR.ApplyReplicatedHit(attacker, replicaVictim, payload))
T.equal(replicaVictim.hitReaction, heavyProfile.hitReaction, "replica applied hitReaction")
T.equal(replicaVictim.hitForce, heavyProfile.hitForce, "replica applied hitForce")
T.equal(replicaVictim.knockedDown, true, "replica applied knockdown")
T.equal(replicaVictim.bumpType, "", "replica never wrote BumpType('stagger')")

-- 7. Shared & Client ZombieAggro damage-reaction locks
T.load("ProjectHoomans", "shared", "PNC/Core/Zombies/PNC_ZombieAggro_Update_Core.lua")
local lockedStates = {
    "hitreaction",
    "hitreaction-knockeddown",
    "hitwhilestaggered",
    "staggerback",
    "staggerback-knockeddown",
    "falldown",
    "falldown-front",
    "knockeddown",
    "onground",
    "lunge-network",
}
for i = 1, #lockedStates do
    local lockedZombie = makeZombie({ actionState = lockedStates[i] })
    local requested, reason = PNC.ZombieAggro.RequestCoordinatePath(lockedZombie, 5, 5, 0)
    T.equal(requested, false, "RequestCoordinatePath must lock state: " .. lockedStates[i])
    T.truthy(string.find(tostring(reason), "action_state_locked:", 1, true) == 1,
        "RequestCoordinatePath lock reason for " .. lockedStates[i])
end
local freeZombie = makeZombie({ actionState = "idle" })
local freeOk = PNC.ZombieAggro.RequestCoordinatePath(freeZombie, 5, 5, 0)
T.equal(freeOk, true, "RequestCoordinatePath allows idle zombie")

-- Shared pursuit must not repath while hitSettling == true
local pursuitRepathCalls = 0
local aggroInternal = PNC.ZombieAggro.Internal
aggroInternal.getZombieModData = function(z) return z:getModData() end
aggroInternal.CanWriteNativeControl = function() return true, "ProjectHoomans" end
aggroInternal.AcquirePursuitLease = function() return true end
aggroInternal.refreshPursuitPath = function()
    pursuitRepathCalls = pursuitRepathCalls + 1
    return true
end
aggroInternal.Multiplayer.publish = function() end
aggroInternal.Multiplayer.clear = function() end
isServer = function() return false end
isClient = function() return false end
T.load("ProjectHoomans", "shared", "PNC/Core/Zombies/PNC_ZombieAggro_Update_Pursuit.lua")
local settlingZombie = makeZombie({ x = 0, y = 0, actionState = "hitreaction" })
local npcSquare = { isSomethingTo = function() return false end }
settlingZombie.getSquare = function() return npcSquare end
settlingZombie.isFacingObject = function() return true end
local npcBody = makeZombie({ x = 0.8, y = 0 })
npcBody.getSquare = function() return npcSquare end
aggroInternal.pursueForcedTarget(settlingZombie, npcBody, attackerRecord, now, true, settlingZombie:getModData())
T.equal(pursuitRepathCalls, 0,
    "shared pursueForcedTarget must not repath while hitSettling is true")

-- Client ApplyCoordinateDirective must NOT repath while in staggerback / hitreaction / falldown
isServer = function() return false end
isClient = function() return true end
PNC.ClientPresenceSync = { Internal = {} }
PNC.ZombieAggroEffects = {
    Internal = {
        IsMultiplayerMode = function() return true end,
        IsManagedBody = function() return false end,
        LogPursuitDiagnostic = function() end,
        HasActivePNCBite = function() return false end,
    },
}
T.load("ProjectHoomans", "client", "PNC/PresenceSync/PNC_ClientZombieAggroController_BodyEffects_Pursuit.lua")
local Effects = PNC.ZombieAggroEffects
Effects.ClearHeldItems = function() end
Effects.ClearNativeCombatTarget = function() end
Effects.ShouldRefreshPath = function() return true end

for i = 1, #lockedStates do
    local mpZombie = makeZombie({ x = 0, y = 0, actionState = lockedStates[i] })
    Effects.ApplyCoordinateDirective(mpZombie, 0.9, 0, 0, now, "npc-1", true)
    T.equal(mpZombie.pathRequests, 0,
        "MP ApplyCoordinateDirective must not repath during " .. lockedStates[i])
end

-- Client UpdateClientZombieAggro skips all damage-reaction states
PNC.ClientPresenceSync.Internal.TargetIndex = { Reset = function() end, FindNearestBody = function() return nil end }
PNC.ClientPresenceSync.Internal.Effects = {
    EnforceManagedSafetyGuard = function() return false end,
    ApplyCoordinateDirective = function() error("must not apply directive during damage reaction") end,
}
PNC.ClientPresenceSync.Internal.AggroTierMS = 50
PNC.ClientPresenceSync.Internal.AggroTierCount = 4
PNC.Network.ClientState = {
    zombiePursuitDirectives = {
        ["42"] = { active = true, npcId = "npc-1", x = 5, y = 0, z = 0, expiresAt = now + 5000, revision = 1 },
    },
}
T.load("ProjectHoomans", "client", "PNC/PresenceSync/PNC_ClientZombieAggroController_Targeting.lua")
T.load("ProjectHoomans", "client", "PNC/PresenceSync/PNC_ClientZombieAggroController_Update.lua")
for i = 1, #lockedStates do
    local mpZombie = makeZombie({ x = 0, y = 0, onlineID = 42, actionState = lockedStates[i] })
    local ran = PNC.ClientPresenceSync.Internal.UpdateClientZombieAggro(mpZombie, now)
    T.equal(ran, false, "UpdateClientZombieAggro must skip " .. lockedStates[i])
end

-- 8. Attacker NPC unfreeze: BeginClientAttackBump passes bounded leaseUntil,
--    FinishBump caps stale 10s lease, and FinishAttackAction clears attack moveIntent hold.
local capturedPlayOpts = nil
PNC.Animation = {
    PlayBump = function(_, _, _, opts) capturedPlayOpts = opts end,
    ResolveBumpType = function(anim) return anim end,
}
PNC.ClientPresenceSync.Internal.LogClientMotionDebug = function() end
T.load("ProjectHoomans", "client", "PNC/PresenceSync/PresenceVisuals/PNC_ClientPresenceVisuals_Attack.lua")
local atkBody = makeZombie({ x = 0, y = 0 })
PNC.ClientPresenceSync.Internal.BeginClientAttackBump(
    { id = "npc-1", visualState = { attackFinishAt = now + 760 } },
    atkBody,
    { id = "npc-1" },
    atkBody:getModData(),
    "atk-1",
    "PNC_Attack1H1",
    now
)
T.truthy(capturedPlayOpts and capturedPlayOpts.leaseUntil == (now + 760),
    "BeginClientAttackBump must pass bounded attackFinishAt leaseUntil")

T.load("ProjectHoomans", "shared", "PNC/Core/Visuals/PNC_Animation/PNC_Animation_BumpState.lua")
T.load("ProjectHoomans", "shared", "PNC/Core/Visuals/PNC_Animation/PNC_Animation_BumpLifecycle.lua")
local staleBody = makeZombie({ x = 0, y = 0 })
staleBody:getModData().PNC_BumpActionLease = true
staleBody:getModData().PNC_BumpActionLeaseUntil = now + 10000
PNC.Animation.FinishBump(staleBody, true)
T.truthy(staleBody:getModData().PNC_BumpActionLeaseUntil <= (now + 1000),
    "FinishBump must cap stale 10s bump lease to bounded release window")

T.load("ProjectHoomans", "shared", "PNC/Core/Combat/AttackExecution/PNC_AttackExecution_Lifecycle.lua")
local holdRecord = {
    id = "npc-hold",
    runtime = {
        attackAction = { attackKind = "melee", finishAt = now + 760 },
        moveIntent = { kind = "hold", reason = "melee_windup" },
    },
}
PNC.Combat.FinishAttackAction(holdRecord, atkBody)
T.equal(holdRecord.runtime.attackAction, nil, "FinishAttackAction clears attackAction")
T.equal(holdRecord.runtime.moveIntent, nil, "FinishAttackAction releases attack-owned moveIntent hold")

local keepHoldRecord = {
    id = "npc-other-hold",
    runtime = {
        attackAction = { attackKind = "melee", finishAt = now + 760 },
        moveIntent = { kind = "hold", reason = "recovering_stamina_safe" },
    },
}
PNC.Combat.FinishAttackAction(keepHoldRecord, atkBody)
T.truthy(keepHoldRecord.runtime.moveIntent ~= nil,
    "FinishAttackAction preserves non-attack moveIntent holds")

T.finish("pnc_combat_zombie_reaction_weapon_parity_smoke")
