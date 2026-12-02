local T = require "tests/support/test"

local ROOT = T.path("ProjectHoomans", "shared", "PNC/Core/")
local SHARED_ROOT = T.path("ProjectHoomans", "shared", "")
local CORE_ROOT = T.path("PsychopatzCore", "common", "")
T.addPackagePaths()

local now = 1000
local records = {}
local bodies = {}
local broadcasts = 0

ZombRand = function() return 0 end

PNC = {
    Const = {
        TACTICAL_CLASS_COLONIST = "colonist",
        PRESENCE_LIVE = "live",
        PRESENCE_ABSTRACT = "abstract",
        PRESENCE_CORPSE = "corpse",
        DEFAULT_HP_MAX = 100,
        DEFAULT_ENGINE_BUFFER = 1000,
        INCAPACITATED_ENGINE_BUFFER = 1000,
        INCAPACITATED_HP = 1,
        INCAPACITATED_GRACE_MS = 1500,
        RECENT_DAMAGE_SHOW_MS = 4000,
        DEBUG_COMBAT_HOLD_MS = 2500,
        PLAYER_HIT_DAMAGE_SCALE = 10,
        PLAYER_HIT_DAMAGE_MAX = 50,
        PLAYER_HIT_MELEE_RANGE = 3,
        PLAYER_HIT_RANGED_RANGE = 20,
        PLAYER_HIT_REPORT_COOLDOWN_MS = 80,
    },
    Core = {
        Now = function() return now end,
        IsAuthority = function() return true end,
        Clamp = function(value, minimum, maximum)
            return math.max(minimum, math.min(maximum, value))
        end,
        Distance = function(x1, y1, x2, y2)
            local dx = x2 - x1
            local dy = y2 - y1
            return math.sqrt((dx * dx) + (dy * dy))
        end,
        DeepCopy = function(value)
            if type(value) ~= "table" then return value end
            local output = {}
            for key, item in pairs(value) do output[key] = PNC.Core.DeepCopy(item) end
            return output
        end,
    },
    Identity = {
        NormalizeSeed = function(seed) return tonumber(seed) or 1 end,
    },
    Registry = {
        Get = function(id) return records[tostring(id)] end,
        GetLiveZombie = function(id) return bodies[tostring(id)] end,
        MarkDirty = function() end,
    },
    Sandbox = {
        CanZombieTargetRecord = function() return true end,
    },
    BodyLifecycle = {
        CreateVanillaCorpse = function() end,
    },
    Network = {
        GetZombieOnlineID = function() return 77 end,
        BroadcastRecord = function() broadcasts = broadcasts + 1 end,
    },
}

T.load(ROOT .. "Base/PNC_Types.lua")
T.load(ROOT .. "Health/PNC_Health.lua")
T.load(ROOT .. "Health/PNC_NPCWounds.lua")
require "PNC/Core/Combat/CombatResolution/PNC_CombatResolution"
T.load(ROOT .. "Health/PNC_PlayerDamage.lua")

T.equal(PNC.Types.NormalizeTacticalClass("colonist"), "colonist", "colonist tactical class")
T.equal(PNC.Types.NormalizeTacticalClass("companion"), "colonist", "legacy companion migration")
T.equal(PNC.Types.NormalizeTacticalClass("friendly"), "colonist", "legacy friendly migration")
T.equal(PNC.Types.NormalizeTacticalClass("neutral"), "neutral", "neutral tactical class")
T.equal(PNC.Types.NormalizeTacticalClass("bandit"), "hostile", "hostile alias")
T.equal(PNC.Types.NormalizeDefinition({ faction = "companion" }).tacticalClass, "colonist", "legacy definition migration")

local function makeRecord(id, tacticalClass)
    return {
        id = id,
        tacticalClass = tacticalClass,
        presenceState = "live",
        alive = true,
        health = {
            current = 100,
            max = 100,
            state = "normal",
            lastDamageAt = 0,
            recentDamageUntil = 0,
            reviveProtectionUntil = 0,
        },
        runtime = {},
    }
end

local engineHealth = 1000
local bodyModData = {
    PNC_NPC = true,
    PNC_UUID = "neutral_1",
    PNC_BodyLease = "lease_1",
}
local body = {
    getModData = function() return bodyModData end,
    getPersistentOutfitID = function() return 991 end,
    getX = function() return 1 end,
    getY = function() return 0 end,
    getZ = function() return 0 end,
    setHealth = function(_, value) engineHealth = value end,
}
local weapon = {
    getFullType = function() return "Base.Axe" end,
    getMaxDamage = function() return 2 end,
    isRanged = function() return false end,
}
local player = {
    getOnlineID = function() return 12 end,
    getUsername = function() return "tester" end,
    getPrimaryHandItem = function() return weapon end,
    getSecondaryHandItem = function() return nil end,
    getX = function() return 0 end,
    getY = function() return 0 end,
    getZ = function() return 0 end,
}

records.neutral_1 = makeRecord("neutral_1", "neutral")
bodies.neutral_1 = body
local applied, reason = PNC.PlayerDamage.HandleClientReport(player, {
    id = "neutral_1",
    attackerOnlineID = 12,
    bodyOnlineID = 77,
    bodyInstanceID = 991,
    bodyLease = "lease_1",
    weaponFullType = "Base.Axe",
    damage = 1.5,
})
T.equal(applied, true, "neutral damage applied")
T.equal(reason, "damaged", "neutral damage reason")
T.equal(records.neutral_1.health.current, 85, "scaled neutral custom HP")
T.equal(records.neutral_1.health.body.openWoundCount, 1, "player hit creates NPC body-part wound")
T.equal(records.neutral_1.health.body.wounds.Head.type, "laceration", "player melee wound type")
T.equal(engineHealth, 1000, "engine buffer restored")
T.equal(broadcasts, 0,
    "player damage does not build a snapshot inline")
T.equal(records.neutral_1.runtime.forceSyncEvent, "combat_damage",
    "player damage queues the coalesced combat snapshot")

local colonist = makeRecord("colonist_1", "colonist")
local legacyCompanion = makeRecord("legacy_1", "companion")
local hostile = makeRecord("hostile_1", "hostile")
records.hostile_1 = hostile
bodies.hostile_1 = body
T.equal(PNC.PlayerDamage.CanDamageRecord(colonist), false, "colonist protection")
T.equal(PNC.PlayerDamage.CanDamageRecord(legacyCompanion), false, "legacy colonist protection")
T.equal(PNC.PlayerDamage.CanDamageRecord(hostile), true, "hostile damage enabled")

bodyModData.PNC_UUID = "hostile_1"
T.equal(PNC.PlayerDamage.Apply(hostile, body, player, weapon, 1, "test"), true, "hostile hit applied")
T.equal(hostile.health.current, 90, "hostile custom HP")

bodyModData.PNC_UUID = "colonist_1"
T.equal(PNC.PlayerDamage.Apply(colonist, body, player, weapon, 2, "test"), false, "colonist hit rejected")
T.equal(colonist.health.current, 100, "colonist HP unchanged")

now = 1200
bodyModData.PNC_UUID = "neutral_1"
local rejected, rejectedReason = PNC.PlayerDamage.HandleClientReport(player, {
    id = "neutral_1",
    attackerOnlineID = 999,
    weaponFullType = "Base.Axe",
    damage = 2,
})
T.equal(rejected, false, "spoofed attacker rejected")
T.equal(rejectedReason, "attacker_mismatch", "spoofed attacker reason")

now = 1300
local staleOnlineBody, staleOnlineBodyReason =
    PNC.PlayerDamage.HandleClientReport(player, {
        id = "neutral_1",
        attackerOnlineID = 12,
        bodyOnlineID = 78,
        bodyInstanceID = 991,
        bodyLease = "lease_1",
        weaponFullType = "Base.Axe",
        damage = 1,
    })
T.equal(staleOnlineBody, false, "stale online body ID rejected")
T.equal(staleOnlineBodyReason, "online_id_mismatch",
    "stale online body reason")
local staleBody, staleBodyReason = PNC.PlayerDamage.HandleClientReport(player, {
    id = "neutral_1",
    attackerOnlineID = 12,
    bodyOnlineID = 77,
    bodyInstanceID = 991,
    bodyLease = "stale_lease",
    weaponFullType = "Base.Axe",
    damage = 1,
})
T.equal(staleBody, false, "stale managed-body lease rejected")
T.equal(staleBodyReason, "body_lease_mismatch", "stale lease reason")

isServer = function() return true end
records.neutral_1.runtime.bodyLease = "lease_1"
local missingLease, missingLeaseReason = PNC.PlayerDamage.HandleClientReport(player, {
    id="neutral_1", attackerOnlineID=12, bodyOnlineID=77, weaponFullType="Base.Axe", damage=1,
})
T.equal(missingLease, false, "MP hit cannot identify a shell from online ID alone")
T.equal(missingLeaseReason, "body_lease_mismatch")
isServer = nil
local validReport = {
    id = "neutral_1",
    attackerOnlineID = 12,
    bodyOnlineID = 77,
    bodyInstanceID = 991,
    bodyLease = "lease_1",
    weaponFullType = "Base.Axe",
    damage = 1,
}
isServer = function() return true end
local afterLease, afterLeaseReason =
    PNC.PlayerDamage.HandleClientReport(player, validReport)
T.equal(afterLease, true, "valid report after stale lease accepted")
T.equal(afterLeaseReason, "damaged", "accepted report reason")
isServer = nil
T.equal(records.neutral_1.health.current, 75,
    "valid report applies server-scaled damage")
local duplicate, duplicateReason =
    PNC.PlayerDamage.HandleClientReport(player, validReport)
T.equal(duplicate, false, "duplicate report is rejected")
T.equal(duplicateReason, "rate_limited", "duplicate report reason")

local previousAuthority = PNC.Core.IsAuthority
local healthBeforeClientRequest = records.neutral_1.health.current
PNC.Core.IsAuthority = function() return false end
local clientReport, clientReportReason =
    PNC.PlayerDamage.HandleClientReport(player, validReport)
T.equal(clientReport, false, "client cannot admit a server hit report")
T.equal(clientReportReason, "not_authority", "client report authority reason")
local clientApply, clientApplyReason = PNC.PlayerDamage.Apply(
    records.neutral_1, body, player, weapon, 1, "client_call")
T.equal(clientApply, false, "client cannot apply managed-body damage")
T.equal(clientApplyReason, "not_authority", "client apply authority reason")
T.equal(records.neutral_1.health.current, healthBeforeClientRequest,
    "client authority rejection leaves HP unchanged")
PNC.Core.IsAuthority = nil
local unavailableAuthority, unavailableAuthorityReason =
    PNC.PlayerDamage.HandleClientReport(player, validReport)
T.equal(unavailableAuthority, false,
    "report admission fails closed without an authority service")
T.equal(unavailableAuthorityReason, "not_authority",
    "missing report authority has an explicit reason")
local applyWithoutAuthority, applyWithoutAuthorityReason =
    PNC.PlayerDamage.Apply(records.neutral_1, body, player, weapon,
        1, "missing_authority")
T.equal(applyWithoutAuthority, false,
    "damage application fails closed without an authority service")
T.equal(applyWithoutAuthorityReason, "not_authority",
    "missing application authority has an explicit reason")
T.equal(records.neutral_1.health.current, healthBeforeClientRequest,
    "missing authority leaves HP unchanged")
PNC.Core.IsAuthority = previousAuthority

-- MP shove & unarmed BareHands + Z-float/range latency regressions
do
    local prevServer = isServer
    isServer = function() return true end
    local bareHands = {
        getFullType = function() return "Base.BareHands" end,
        getMaxDamage = function() return 0.2 end,
        isRanged = function() return false end,
    }
    local unarmedPlayer = {
        getOnlineID = function() return 12 end,
        getUsername = function() return "tester" end,
        getPrimaryHandItem = function() return nil end,
        getSecondaryHandItem = function() return nil end,
        getUseHandWeapon = function() return bareHands end,
        getX = function() return 0 end,
        getY = function() return 0 end,
        getZ = function() return 0 end,
    }
    records.neutral_1.runtime.bodyLease = "lease_1"
    bodyModData.PNC_UUID = "neutral_1"
    bodyModData.PNC_BodyLease = "lease_1"

    -- 1. Unarmed standing shove (Base.BareHands, damage=0, isShove=true) must NOT fail weapon_mismatch
    now = 3000
    local shoveOK, shoveReason = PNC.PlayerDamage.HandleClientReport(unarmedPlayer, {
        id = "neutral_1",
        attackerOnlineID = 12,
        bodyOnlineID = 77,
        bodyInstanceID = 991,
        bodyLease = "lease_1",
        weaponFullType = "Base.BareHands",
        damage = 0,
        isShove = true,
    })
    T.equal(shoveOK, true, "MP unarmed shove admitted: " .. tostring(shoveReason))
    T.equal(shoveReason, "shoved", "MP unarmed shove returns shoved reason")
    T.truthy((tonumber(bodyModData.PNC_PlayerHitReactionUntil) or 0) > now,
        "MP shove grants bounded hit-reaction grace lease")

    -- 2. Unarmed stomp (Base.BareHands, damage > 0) applies damage cleanly
    now = 3200
    local hpBeforeStomp = records.neutral_1.health.current
    local stompOK, stompReason = PNC.PlayerDamage.HandleClientReport(unarmedPlayer, {
        id = "neutral_1",
        attackerOnlineID = 12,
        bodyOnlineID = 77,
        bodyInstanceID = 991,
        bodyLease = "lease_1",
        weaponFullType = "Base.BareHands",
        damage = 1.0,
        isShove = true,
    })
    T.equal(stompOK, true, "MP unarmed stomp admitted: " .. tostring(stompReason))
    T.truthy(records.neutral_1.health.current < hpBeforeStomp, "MP unarmed stomp deals damage")

    -- 3. Slight MP Z float offset (0.25) and melee interpolation lag (3.5 tiles) are tolerated,
    --    while cross-floor (1.0) and excessive distance (5.0) remain rejected.
    local savedBodyX, savedBodyZ = body.getX, body.getZ
    body.getX = function() return 3.5 end
    body.getZ = function() return 0.25 end
    now = 3400
    local lagOK, lagReason = PNC.PlayerDamage.HandleClientReport(player, {
        id = "neutral_1",
        attackerOnlineID = 12,
        bodyOnlineID = 77,
        bodyInstanceID = 991,
        bodyLease = "lease_1",
        weaponFullType = "Base.Axe",
        damage = 1.0,
    })
    T.equal(lagOK, true, "MP melee lag tolerance admits 3.5-tile / 0.25-Z hit: " .. tostring(lagReason))

    body.getZ = function() return 1.0 end
    now = 3600
    local zReject, zRejectReason = PNC.PlayerDamage.HandleClientReport(player, {
        id = "neutral_1",
        attackerOnlineID = 12,
        bodyOnlineID = 77,
        bodyInstanceID = 991,
        bodyLease = "lease_1",
        weaponFullType = "Base.Axe",
        damage = 1.0,
    })
    T.equal(zReject, false, "cross-floor attack rejected")
    T.equal(zRejectReason, "out_of_range", "cross-floor reason is out_of_range")

    body.getX, body.getZ = savedBodyX, savedBodyZ
    isServer = prevServer
end

T.finish("pnc_player_damage_smoke")
