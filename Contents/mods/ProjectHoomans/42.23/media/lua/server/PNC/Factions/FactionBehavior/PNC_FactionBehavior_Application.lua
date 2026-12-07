if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.FactionBehavior = PNC.FactionBehavior or {}
PNC.FactionBehavior.Internal = PNC.FactionBehavior.Internal or {}

local Behavior = PNC.FactionBehavior
local Internal = Behavior.Internal
local Factions = PNC.Factions
local Archetypes = PNC.FactionArchetypes
local EntityRef = PNC.EntityRef
local Types = PNC.Types
local Const = PNC.Const
local Core = PNC.Core
local same = Internal.same
local ownerIdentity = Internal.ownerIdentity
local factionAtWarWithPlayerFaction = Internal.factionAtWarWithPlayerFaction
local playerEntityKey = Internal.playerEntityKey
local assign = Internal.assign
local clearCombatRuntime = Internal.clearCombatRuntime
local desiredOrder = Internal.desiredOrder

local function apply(record, mode, owner, reason, faction)
    local changed = false
    local tacticalClass
    local hostility
    local order
    local preservePlayerOrder
    local ownerPlayerKey
    if not record or record.alive == false then
        return false, "invalid_record"
    end
    ownerPlayerKey = faction and faction.ownerPlayerKey or nil
    -- The faction owner key is the durable identity.  Username is a display
    -- value and onlineID is intentionally cleared during rehydration, so
    -- neither can decide whether a saved player order survives a reload.
    preservePlayerOrder = mode == "player_owned"
        and record.recruited == true
        and ownerPlayerKey ~= nil
        and ownerPlayerKey ~= ""
    if mode == "player_owned" then
        tacticalClass = Const.TACTICAL_CLASS_COLONIST
        hostility = Types.DefaultHostility(tacticalClass)
        changed = assign(record, "recruited", true) or changed
        changed = assign(
            record,
            "ownerUsername",
            owner.username
        ) or changed
        changed = assign(
            record,
            "ownerOnlineID",
            owner.onlineID
        ) or changed
    elseif mode == "aggressive" then
        tacticalClass = Const.TACTICAL_CLASS_HOSTILE
        hostility = {
            mode = "faction_war",
            attackPlayers = owner.attackPlayers == true,
            attackNPCs = true,
            attackZombies = true,
        }
        changed = assign(record, "recruited", false) or changed
        changed = assign(record, "ownerUsername", nil) or changed
        changed = assign(record, "ownerOnlineID", nil) or changed
        changed = assign(record, "ownerCharacterUUID", nil) or changed
    else
        tacticalClass = Const.TACTICAL_CLASS_NEUTRAL
        hostility = Types.DefaultHostility(tacticalClass)
        changed = assign(record, "recruited", false) or changed
        changed = assign(record, "ownerUsername", nil) or changed
        changed = assign(record, "ownerOnlineID", nil) or changed
        changed = assign(record, "ownerCharacterUUID", nil) or changed
    end
    changed = assign(record, "tacticalClass", tacticalClass) or changed
    if not same(record.hostility, hostility) then
        record.hostility = hostility
        changed = true
    end
    order = desiredOrder(
        record,
        mode,
        owner,
        faction,
        preservePlayerOrder
    )
    if not same(record.orderSpec, order) then
        if PNC.OrderSystem and PNC.OrderSystem.SetOrder then
            PNC.OrderSystem.SetOrder(record, order)
        else
            record.orderSpec = order
        end
        changed = true
    end
    if not changed then return false, "unchanged" end
    local runtimeTarget = record.runtime
        and record.runtime.target or nil
    if not runtimeTarget or runtimeTarget.kind ~= "zombie" then
        clearCombatRuntime(record)
    end
    record.runtime = record.runtime or {}
    record.runtime.factionBehaviorReason =
        tostring(reason or "faction_policy")
    record.runtime.factionBehaviorAt = Core.Now()
    if PNC.Registry and PNC.Registry.MarkDirty then
        PNC.Registry.MarkDirty(record, "faction_behavior")
    end
    if PNC.Network and PNC.Network.BroadcastRecord then
        PNC.Network.BroadcastRecord(
            record,
            tostring(reason or "faction_behavior")
        )
    end
    if PNC.SimulationClock and PNC.SimulationClock.Wake then
        PNC.SimulationClock.Wake(record, nil, Core.Now())
    end
    return true, "applied"
end

local PACIFICATION_REASONS = {
    peace_made = true,
    diplomacy_peace_made = true,
    truce_started = true,
    diplomacy_truce_started = true,
    player_pacified = true,
    faction_pacified = true,
    alliance_formed = true,
    diplomacy_alliance_formed = true,
    treaty_peace = true,
}

function Behavior.ApplyNPC(record, reason)
    local factionID = Factions.GetFactionID(record)
    local faction = factionID
        and Factions.Registry.byID[factionID] or nil
    local parsed
    local livePlayer
    local owner
    local aggressive
    if not faction then
        return Behavior.ApplyUnaffiliated(record, reason)
    end
    -- Organizational membership alone does not assign a personal owner.
    if faction.ownerPlayerKey and record.recruited == true then
        parsed, livePlayer = ownerIdentity(faction)
        owner = {
            -- The faction key is durable, while RuntimeByUUID is populated
            -- only after the player joins.  Keep the saved display username
            -- until a live player can provide the runtime username; the
            -- faction key is used separately for durable ownership checks.
            username = livePlayer and livePlayer.getUsername
                and livePlayer:getUsername()
                or record.ownerUsername
                or (parsed and parsed.accountIdentity or nil),
            onlineID = livePlayer
                and livePlayer.getOnlineID
                and livePlayer:getOnlineID() or nil,
        }
        return apply(record, "player_owned", owner, reason, faction)
    end
    local territorialToll =
        (Factions.IsLooterTollFaction
            and Factions.IsLooterTollFaction(faction))
        or Factions.IsTerritorialTollFaction(faction)
    aggressive = (
        faction.archetypeID == "looter"
            and not territorialToll
        )
        or Archetypes.IsHostileToOutsiders(
            faction.archetypeID
        )
        or Factions.IsFactionAtWar(factionID)
    local isPacification = PACIFICATION_REASONS[tostring(reason or "")] == true
    -- Do not strip active player-provoked retaliation / self-defense back to
    -- neutral when a pre-war faction incident reconciles relation state.
    if not aggressive and type(record) == "table" then
        if isPacification then
            if type(record.runtime) == "table" then
                record.runtime.factionSelfDefenseUntil = nil
            end
        else
            local preserve = PNC.ConflictPolicy
                and type(PNC.ConflictPolicy.ShouldReconciliationPreserveState) == "function"
                and PNC.ConflictPolicy.ShouldReconciliationPreserveState(record, Core.Now()) == true
            local provoked = type(record.hostility) == "table"
                and record.hostility.provokedByPlayer == true
            local selfDefenseActive = type(record.runtime) == "table"
                and (tonumber(record.runtime.factionSelfDefenseUntil) or 0) > Core.Now()
            if preserve or provoked or selfDefenseActive then
                return false, "provoked_retaliation_preserved"
            end
        end
    end
    return apply(
        record,
        aggressive and "aggressive" or "neutral",
        {
            attackPlayers =
                faction.archetypeID == "looter"
                    and not territorialToll
                or Archetypes.IsHostileToOutsiders(
                    faction.archetypeID
                )
                or factionAtWarWithPlayerFaction(factionID),
        },
        reason,
        faction
    )
end

function Behavior.ReconcilePlayerPacification(
    factionID,
    playerKey,
    reason
)
    local faction = Factions.Registry.byID[factionID]
    local cleared = 0
    if not faction or not EntityRef.IsPlayer(playerKey) then
        return 0
    end
    for npcID, _ in pairs(faction.memberIDs or {}) do
        local record = PNC.Registry.Get(npcID)
        local target = record and record.runtime
            and record.runtime.target or nil
        local targetKey = target
            and target.kind == "player"
            and target.player
            and playerEntityKey(target.player) or nil
        if targetKey == playerKey then
            clearCombatRuntime(record)
            record.runtime.factionBehaviorReason =
                tostring(reason or "player_pacified")
            if PNC.SimulationClock
                and PNC.SimulationClock.Wake
            then
                PNC.SimulationClock.Wake(
                    record,
                    nil,
                    Core.Now()
                )
            end
            cleared = cleared + 1
        end
    end
    return cleared
end

function Behavior.ApplyUnaffiliated(record, reason)
    return apply(record, "neutral", {}, reason, nil)
end
