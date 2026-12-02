if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local H = PNC.PlayerCharacterLifecycle.Internal

function H.WorldAgeHours()
    if getGameTime and getGameTime() and getGameTime().getWorldAgeHours then
        return math.max(0,
            tonumber(getGameTime():getWorldAgeHours()) or 0)
    end
    return 0
end

function H.Service()
    return PNC.PlayerCharacters
end

function H.EnsureIdentityAndProfile(player, callback, at, options)
    local identity = H.Service()
    local uuid
    local reason
    if not identity then return nil, "service_unavailable" end
    local context
    context, reason = PNC.PlayerContext.Resolve(player, callback)
    uuid = context and context.characterUUID or nil
    if uuid and PNC.SocialProfiles
        and PNC.SocialProfiles.EnsurePlayerProfile
    then
        PNC.SocialProfiles.EnsurePlayerProfile(player, at)
    end
    if uuid and PNC.Factions
        and PNC.Factions.EnsurePlayerDiplomacyFaction
    then
        PNC.Factions.EnsurePlayerDiplomacyFaction(
            player, { worldAgeHours = at })
    end
    local isUnchangedHeartbeat = type(options) == "table"
        and options.heartbeatRefresh == true
        and uuid ~= nil
        and options.previousUUID ~= nil
        and tostring(options.previousUUID) == tostring(uuid)
    -- Skip full faction/ownership/starting-companion reconciliation on routine
    -- 30s heartbeat refreshes when the player's resolved UUID did not change.
    if isUnchangedHeartbeat then
        return uuid, reason
    end
    if uuid and PNC.Factions and PNC.Factions.GetPlayerDiplomacyFaction
        and PNC.FactionBehavior and PNC.FactionBehavior.ReconcileFaction
    then
        local faction = PNC.Factions.GetPlayerDiplomacyFaction(player)
        if faction then
            PNC.FactionBehavior.ReconcileFaction(
                faction.id, "player_identity_bound")
        end
    end
    if uuid and PNC.Recruitment
        and PNC.Recruitment.ReconcileCharacterOwnership
    then
        -- A replacement survivor can reuse the same MP username/account. Clear
        -- stale personal follow ownership from dead/retired character UUIDs
        -- before evaluating this character's starting-companion traits.
        PNC.Recruitment.ReconcileCharacterOwnership(player, uuid)
    end
    if uuid and PNC.StartingCompanionCustomizationService
        and PNC.StartingCompanionCustomizationService.Ensure
    then
        PNC.StartingCompanionCustomizationService.Ensure(
            player, uuid, at)
    elseif uuid and PNC.StartingCompanions and PNC.StartingCompanions.Ensure then
        local granted = PNC.StartingCompanions.Ensure(player, uuid, at)
        if granted == true and PNC.Network
            and PNC.Network.SendColonyManagement and PNC.ColonyManagement
        then
            local builder = PNC.ColonyManagement.BuildBaseSnapshot
                or PNC.ColonyManagement.BuildSnapshot
            if not builder then return uuid, reason end
            PNC.Network.SendColonyManagement(player,
                builder(player),
                PNC.ColonyManagement.BuildBaseSnapshot and "base" or nil)
        end
    end
    return uuid, reason
end

function H.CallbackPlayer(first, second)
    if first and first.getModData then return first end
    if second and second.getModData then return second end
    if type(first) == "number" and getSpecificPlayer then
        return getSpecificPlayer(first)
    end
    return nil
end

return H
