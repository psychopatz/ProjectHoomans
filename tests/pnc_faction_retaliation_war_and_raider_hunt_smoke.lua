local T = require "tests/support/test"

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
T.load(SHARED .. "Factions/PNC_FactionEmblems.lua")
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
function PNC.Registry.MarkDirty(record)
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

T.finish("pnc_faction_retaliation_war_and_raider_hunt_smoke")
