if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end

local Tolls = PNC.FactionTolls
local H = PNC.FactionTollServiceInternal
local E = H.Encounters
local Core, Factions = PNC.Core, PNC.Factions
local MOBILE_TOLL_RANGE = 14
local MOBILE_TOLL_RANGE_SQ = MOBILE_TOLL_RANGE * MOBILE_TOLL_RANGE
local PLAYER_MOBILE_TOLL_RANGE = 10
local PLAYER_MOBILE_TOLL_RANGE_SQ = PLAYER_MOBILE_TOLL_RANGE * PLAYER_MOBILE_TOLL_RANGE
local MAX_LIVE_LOOTER_SCANS, MAX_NEARBY_VICTIMS, PAID_PACIFICATION_HOURS = 16, 12, 24
local nowMs, pairKey, factionOf, isPlayerOwnedCompanion, demandRoleForTribute, countNearbySquadMembers =
    E.nowMs, E.pairKey, E.factionOf, E.isPlayerOwnedCompanion, E.demandRoleForTribute, E.countNearbySquadMembers

local SNEAK_TOLL_RANGE_SQ = 6 * 6
local BUDGETED_LOS_OPTS = { budgeted = true }

local function canLooterPerceiveTarget(looter, target, maxRangeSqOverride)
    local lx = looter and (looter.getX and tonumber(looter:getX()) or tonumber(looter.x)) or nil
    local ly = looter and (looter.getY and tonumber(looter:getY()) or tonumber(looter.y)) or nil
    local lz = looter and (looter.getZ and tonumber(looter:getZ()) or tonumber(looter.z)) or 0
    local tx = target and (target.getX and tonumber(target:getX()) or tonumber(target.x)) or nil
    local ty = target and (target.getY and tonumber(target:getY()) or tonumber(target.y)) or nil
    local tz = target and (target.getZ and tonumber(target:getZ()) or tonumber(target.z)) or 0
    if not lx or not ly or not tx or not ty then return false, math.huge end
    if math.abs(lz - tz) >= 1 then return false, math.huge end
    local dx = lx - tx
    local dy = ly - ty
    local dSq = dx * dx + dy * dy
    local isSneaking = target.isSneaking and target:isSneaking() == true
    local baseSq = tonumber(maxRangeSqOverride) or MOBILE_TOLL_RANGE_SQ
    local maxSq = isSneaking and math.min(SNEAK_TOLL_RANGE_SQ, baseSq) or baseSq
    if dSq > maxSq then return false, dSq end

    -- Respect PNC.Perception shared budgeted LOS cache so players hiding
    -- behind walls, fences, or inside houses are never spotted through walls.
    if PNC.Perception and type(PNC.Perception.CheckTileLOS) == "function" then
        local clear = PNC.Perception.CheckTileLOS(lx, ly, lz, tx, ty, tz, BUDGETED_LOS_OPTS)
        if clear ~= true then
            return false, dSq
        end
    end
    return true, dSq
end

Tolls.CanLooterPerceiveTarget = canLooterPerceiveTarget

---Bounded 1s encounter pump for mobile looter groups (players + neutral NPCs)
---and settled looters encountering neutral NPCs/teams.
---Uses perception/LOS and picks the NEAREST perceived target (player or neutral
---NPC) so looters never short-circuit to a hidden player over a visible neutral.
function Tolls.PumpMobileAndNPCEncounters(now, at, insideByPlayer)
    now = nowMs(now)
    at = tonumber(at) or H.WorldAgeHours()
    local registry = PNC.Registry
    if not registry then return 0 end

    local repsByGroup = {}
    local repList = {}
    local scanned = 0
    local function considerRecord(rec)
        if scanned >= MAX_LIVE_LOOTER_SCANS then return end
        if type(rec) ~= "table" or rec.alive == false then return end
        if rec.health and rec.health.state == "incapacitated" then return end
        if not Tolls.IsLooterRecord(rec) then return end
        local fac = factionOf(rec)
        local gKey = Tolls.LooterGroupKey(rec, fac)
        if not gKey or repsByGroup[gKey] then return end
        scanned = scanned + 1
        repsByGroup[gKey] = { record = rec, faction = fac, groupKey = gKey }
        repList[#repList + 1] = repsByGroup[gKey]
    end

    if type(registry.ForEachLive) == "function" then
        registry.ForEachLive(function(rec) considerRecord(rec) end)
    elseif type(registry.Data) == "table" then
        for _, rec in pairs(registry.Data) do
            if rec.presenceState == (PNC.Const and PNC.Const.PRESENCE_LIVE or "live") then
                considerRecord(rec)
            end
        end
    end

    local triggered = 0
    for i = 1, #repList do
        local entry = repList[i]
        local looter = entry.record
        local fac = entry.faction
        local zombieDanger = PNC.Perception
            and type(PNC.Perception.FindImmediateZombieThreat) == "function"
            and PNC.Perception.FindImmediateZombieThreat(looter, 5.0) ~= nil
        local isMobileLooter = (not zombieDanger) and fac ~= nil
            and Factions and type(Factions.IsMobileTollFaction) == "function"
            and Factions.IsMobileTollFaction(fac) == true

        -- Find the NEAREST perceived eligible target (player OR neutral NPC/team)
        -- so looters naturally confront whoever they actually see closest first.
        local bestTarget = nil
        local bestKind = nil
        local bestDistSq = math.huge
        local bestPlayerKey = nil

        if isMobileLooter and Core and type(Core.ForEachPlayer) == "function" then
            Core.ForEachPlayer(function(player)
                local key = H.PlayerKey(player, at)
                if not key then return end
                local playerFaction = Factions
                    and Factions.GetDiplomacyFactionForPlayerKey
                    and Factions.GetDiplomacyFactionForPlayerKey(key) or nil
                if H.Eligible(fac, playerFaction, key, at) then
                    local previous = Tolls.InsideByPlayerKey[key] or {}
                    local alreadyEngaged = previous[fac.id] == true or Tolls.PendingByPlayerKey[key] ~= nil
                    if alreadyEngaged then
                        -- Cheap distance check only when already inside/engaged (skip Java LOS raycast).
                        local lx = tonumber(looter.x)
                        local ly = tonumber(looter.y)
                        local px = player and player.getX and tonumber(player:getX()) or nil
                        local py = player and player.getY and tonumber(player:getY()) or nil
                        if lx and ly and px and py then
                            local dx, dy = lx - px, ly - py
                            if (dx * dx + dy * dy) <= MOBILE_TOLL_RANGE_SQ and type(insideByPlayer) == "table" then
                                insideByPlayer[key] = insideByPlayer[key] or {}
                                insideByPlayer[key][fac.id] = true
                            end
                        end
                    else
                        local perceived, dSq = canLooterPerceiveTarget(looter, player, PLAYER_MOBILE_TOLL_RANGE_SQ)
                        if perceived then
                            if type(insideByPlayer) == "table" then
                                insideByPlayer[key] = insideByPlayer[key] or {}
                                insideByPlayer[key][fac.id] = true
                            end
                            if dSq < bestDistSq then
                                bestDistSq = dSq
                                bestTarget = player
                                bestKind = "player"
                                bestPlayerKey = key
                            end
                        end
                    end
                end
            end)
        end

        local lx = tonumber(looter.x)
        local ly = tonumber(looter.y)
        if lx and ly then
            local nearby
            if PNC.SpatialIndex and type(PNC.SpatialIndex.QueryNPCs) == "function" then
                nearby = PNC.SpatialIndex.QueryNPCs(lx, ly, MOBILE_TOLL_RANGE) or {}
            else
                nearby = {}
                for _, rec in pairs(registry.Data or {}) do
                    if type(rec) == "table" and rec.alive ~= false then
                        nearby[#nearby + 1] = rec
                    end
                end
            end
            local limit = math.min(#nearby, MAX_NEARBY_VICTIMS)
            for j = 1, limit do
                local victim = nearby[j]
                if victim and victim.id ~= looter.id
                    and victim.alive ~= false
                    and (not victim.health or victim.health.state ~= "incapacitated")
                    and not isPlayerOwnedCompanion(victim)
                    and not Tolls.IsLooterRecord(victim)
                then
                    -- Cheap O(1) eligibility & distance gates BEFORE Java LOS raycast!
                    local vx = tonumber(victim.x)
                    local vy = tonumber(victim.y)
                    local dSqPre = (vx and vy) and ((lx - vx) * (lx - vx) + (ly - vy) * (ly - vy)) or math.huge
                    if dSqPre < bestDistSq and dSqPre <= MOBILE_TOLL_RANGE_SQ then
                        local vKey = Tolls.VictimGroupKey(victim)
                        local key = vKey and pairKey(entry.groupKey, vKey) or nil
                        local _, vFid = factionOf(victim)
                        local alreadyAtWar = fac and vFid and Factions and Factions.AreAtWar
                            and Factions.AreAtWar(fac.id, vFid) == true
                        if key and not alreadyAtWar
                            and not Tolls.ActiveStandoffs[key]
                            and not Tolls.IsTargetPacified(entry.groupKey, vKey, at)
                            and (tonumber(Tolls.EncounterCooldownByPair[key]) or 0) <= now
                        then
                            local perceived, dSq = canLooterPerceiveTarget(looter, victim)
                            if perceived and dSq < bestDistSq then
                                bestDistSq = dSq
                                bestTarget = victim
                                bestKind = "npc"
                                bestPlayerKey = nil
                            end
                        end
                    end
                end
            end
        end

        if bestKind == "player" and bestTarget and bestPlayerKey then
            -- If the player previously spared this faction freely, recognize their mercy and waive the toll!
            if PNC.CeasefireService and type(PNC.CeasefireService.WasSparedFreely) == "function"
                and PNC.CeasefireService.WasSparedFreely(bestPlayerKey, fac.id) == true
            then
                Factions.PacifyForPlayer(fac.id, bestPlayerKey, {
                    worldAgeHours = at,
                    durationHours = PAID_PACIFICATION_HOURS,
                    reason = "mercy_recognized_free_pass",
                })
                Tolls.EmitTollConvoBeat(looter, bestTarget, "toll_recognized_mercy_open", {}, now)
            else
                local squadCount, squadMembers = countNearbySquadMembers(
                    looter,
                    function(r) return Tolls.LooterGroupKey(r, factionOf(r)) end,
                    16
                )
                local mobileSite = {
                    id = "mobile:" .. tostring(fac.id),
                    name = tostring(fac.name or "Looters") .. " Patrol",
                    currentPopulation = squadCount,
                    leaderId = looter.id,
                    mobile = true,
                }
                if H.CreateDemand(bestTarget, bestPlayerKey, fac, mobileSite, at) then
                    local demand = Tolls.PendingByPlayerKey[bestPlayerKey]
                    local sceneKey = "scene:looter_toll:" .. tostring(demand and demand.id or bestPlayerKey)
                    if type(demand) == "table" then demand.sceneKey = sceneKey end
                    Tolls.AcquireTollSceneLock(sceneKey, looter, squadMembers, 125000, now)
                    -- Raise weapons on leader + up to 2 squadmates for visible hold-up choreography.
                    if PNC.Equipment and type(PNC.Equipment.ApplyCombatState) == "function" then
                        local raised = 0
                        for m = 1, #(squadMembers or {}) do
                            local mem = squadMembers[m]
                            local zBody = mem and PNC.Registry and PNC.Registry.GetLiveZombie
                                and PNC.Registry.GetLiveZombie(mem.id) or nil
                            if zBody then
                                pcall(PNC.Equipment.ApplyCombatState, zBody, mem, true)
                                raised = raised + 1
                                if raised >= 3 then break end
                            end
                        end
                    end
                    Tolls.EmitTollConvoBeat(
                        looter,
                        bestTarget,
                        demandRoleForTribute(demand),
                        demand,
                        now
                    )
                    triggered = triggered + 1
                end
            end
        elseif not zombieDanger and bestKind == "npc" and bestTarget then
            local ok = Tolls.ResolveNPCTollEncounter(
                looter,
                fac,
                bestTarget,
                { now = now, worldAgeHours = at }
            )
            if ok then
                triggered = triggered + 1
            end
        end
    end
    return triggered
end

