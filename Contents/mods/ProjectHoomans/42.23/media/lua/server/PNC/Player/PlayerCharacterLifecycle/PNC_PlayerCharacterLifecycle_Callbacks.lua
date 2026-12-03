if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local Lifecycle = PNC.PlayerCharacterLifecycle
local H = Lifecycle.Internal

function Lifecycle.OnCreatePlayer(first, second)
    local role = PsychopatzCore and PsychopatzCore.RuntimeRole or nil
    local readiness = PsychopatzCore and PsychopatzCore.WorldReadiness or nil
    if role and type(role.IsSinglePlayer) == "function" and role.IsSinglePlayer()
        and readiness and readiness._hooksInstalled == true
        and type(readiness.GetStage) == "function"
        and readiness.GetStage() == "BOOTING"
        and PNC.Server and PNC.Server.Internal
        and PNC.Server.Internal._readinessBound == true
    then
        -- In Singleplayer, GameLoadingState.exit() fires OnCreatePlayer BEFORE
        -- IngameState.enter() runs IsoPlayer:updateUsername() and OnGameStart.
        -- PNC_Server_Lifecycle.ActivateSimulation() runs OnServerStarted right
        -- after OnGameStart once username & startup body cleanup are finalized.
        return nil, "deferred_until_game_start"
    end
    local player = H.CallbackPlayer(first, second)
    if player and H.Service() then
        return H.EnsureIdentityAndProfile(
            player, "OnCreatePlayer", H.WorldAgeHours())
    end
    return nil, "player_unavailable"
end

function Lifecycle.OnPlayerDeath(first, second)
    local player = H.CallbackPlayer(first, second)
    if player and H.Service() then
        local at = H.WorldAgeHours()
        local entityKey = H.Service().GetEntityKey
            and H.Service().GetEntityKey(player, {
                callback = "OnPlayerDeath",
                worldAgeHours = at,
            }) or nil
        local faction = PNC.Factions
            and PNC.Factions.GetPlayerDiplomacyFaction
            and PNC.Factions.GetPlayerDiplomacyFaction(player) or nil
        local changed, result, deadUUID = H.Service().MarkDead(
            player, at, "OnPlayerDeath")
        local deadCharacterUUID = changed == true and deadUUID or nil
        if deadCharacterUUID and PNC.Recruitment
            and PNC.Recruitment.ReleaseCharacterOwnership
        then
            PNC.Recruitment.ReleaseCharacterOwnership(
                deadCharacterUUID,
                "player_character_died"
            )
        end
        if entityKey and PNC.Factions
            and PNC.Factions.HandlePlayerCharacterDeath
        then
            PNC.Factions.HandlePlayerCharacterDeath(entityKey, at)
        end
        if PNC.FactionTelemetry then
            PNC.FactionTelemetry.RecordCallback({
                operation = "player_death",
                worldAgeHours = at,
                actorKey = entityKey,
                sourceFactionID = faction and faction.id or nil,
                result = changed and "accepted" or "rejected",
                reason = result,
            })
        end
        if faction and PNC.FactionBehavior
            and PNC.FactionBehavior.ReconcileFaction
        then
            PNC.FactionBehavior.ReconcileFaction(
                faction.id, "player_character_died")
        end
        return changed, result, deadUUID
    end
    return false, "player_unavailable"
end

return Lifecycle
