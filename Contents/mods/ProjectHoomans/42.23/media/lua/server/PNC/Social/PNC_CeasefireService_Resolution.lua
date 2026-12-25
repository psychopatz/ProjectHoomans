if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end

local Ceasefire = PNC.CeasefireService
local I = Ceasefire.Internal
local ACCEPT_CHANCE, CEASEFIRE_DURATION_HOURS = 0.80, 4
local conflictStates, conflictOrder, sparedFreelyByPair, executedByPlayer =
    I.conflictStates, I.conflictOrder, I.sparedFreelyByPair, I.executedByPlayer
local hasImmediateZombieDanger, enterSurrenderPose, evaluateAIMercyDecision, emitCompanionMercyChime =
    I.hasImmediateZombieDanger, I.enterSurrenderPose, I.evaluateAIMercyDecision, I.emitCompanionMercyChime
local nowMs, worldAgeHours, conflictKey, getOrCreateConflict, clearCombatTargets =
    I.nowMs, I.worldAgeHours, I.conflictKey, I.getOrCreateConflict, I.clearCombatTargets
local ensureSurrenderBeatHookRegistered, mapSurrenderRole, pickSurrenderDemand, emitSurrenderBeat =
    I.ensureSurrenderBeatHookRegistered, I.mapSurrenderRole, I.pickSurrenderDemand, I.emitSurrenderBeat
local dropSurrendererGear

function Ceasefire.AttemptSurrender(surrenderer, opponents, opts)
    opts = type(opts) == "table" and opts or {}
    if type(surrenderer) ~= "table" then return false, "invalid_surrenderer" end
    local now = nowMs(opts.now)
    local hours = worldAgeHours(opts.worldAgeHours)

    -- Filter strictly to eligible human NPCs / players (never zombies).
    local validOpponents = {}
    for i = 1, #(opponents or {}) do
        if Ceasefire.IsEligibleHumanTarget(opponents[i]) then
            validOpponents[#validOpponents + 1] = opponents[i]
        end
    end
    if #validOpponents == 0 then
        return false, "no_human_opponents"
    end

    local primaryOpp = validOpponents[1]
    local surrKey = tostring(surrenderer.key or surrenderer.id or "actor")
    local primaryFid = (PNC.Factions and type(PNC.Factions.GetFactionID) == "function"
        and PNC.Factions.GetFactionID(primaryOpp))
        or primaryOpp.factionId or primaryOpp.factionID
    local oppKey = tostring(primaryFid or primaryOpp.key or primaryOpp.id or "opp")
    local key = conflictKey(surrKey, oppKey)
    local st = getOrCreateConflict(key)

    if st.revoked then
        emitSurrenderBeat(primaryOpp, surrenderer, "surrender_revoked", now)
        return false, "ceasefire_revoked"
    end
    if st.attempted then
        emitSurrenderBeat(primaryOpp, surrenderer, "surrender_reject", now)
        return false, "ceasefire_already_used"
    end

    -- If an AI NPC surrenders to a human player, hold fire, enter surrender pose, plead, and open InlineChat mercy chips!
    if surrenderer.isPlayer ~= true and primaryOpp.isPlayer == true and opts.autoResolve ~= true then
        if hasImmediateZombieDanger(surrenderer, 4.0) then
            return false, "zombie_danger_nearby"
        end
        st.attempted = true
        st.pendingMercy = true
        clearCombatTargets(surrenderer)
        surrenderer.activeBehavior = "surrender"
        surrenderer.isHostile = false
        surrenderer.runtime = surrenderer.runtime or {}
        surrenderer.runtime.surrenderingUntil = now + 30000
        enterSurrenderPose(surrenderer)
        local demandItemName, demandItemFullType, demandCash = pickSurrenderDemand(surrenderer)
        st.demandedItemName = demandItemName
        st.demandedItemFullType = demandItemFullType
        st.demandedCash = demandCash
        emitSurrenderBeat(surrenderer, primaryOpp, "surrender_plea", now, {
            ["slot.item"] = demandItemName or "gear",
        })
        emitCompanionMercyChime(primaryOpp.actor or primaryOpp, surrenderer, now)
        local targetPlayer = primaryOpp.actor
        if not targetPlayer and primaryOpp.id and PNC.Core and type(PNC.Core.ResolvePlayerByUsername) == "function" then
            targetPlayer = PNC.Core.ResolvePlayerByUsername(primaryOpp.id)
        end
        if targetPlayer and PNC.Network and type(PNC.Network.SendToPlayer) == "function"
            and PNC.Const and PNC.Const.CMD_FACTION_TOLL
        then
            PNC.Network.SendToPlayer(targetPlayer, PNC.Const.CMD_FACTION_TOLL, {
                kind = "surrender_mercy",
                demandID = "surrender:" .. tostring(surrenderer.id or ""),
                surrendererID = tostring(surrenderer.id or ""),
                leaderNPCID = tostring(surrenderer.id or ""),
                npcName = tostring(surrenderer.name or "Survivor"),
                demandItemName = demandItemName,
                demandItemFullType = demandItemFullType,
                demandCash = demandCash,
                conflictKey = key,
                storyID = "convo.combat.surrender_mercy",
            })
        end
        return true, "pending_player_mercy", {
            storyID = "convo.combat.surrender_mercy",
            surrendererID = surrenderer.id,
            conflictKey = key,
        }
    end

    st.attempted = true
    if surrenderer.isPlayer ~= true then
        enterSurrenderPose(surrenderer)
    end
    local aiDecision = surrenderer.isPlayer == true
        and ((tonumber(opts.roll) or ((type(ZombRand) == "function" and (ZombRand(1000) / 1000)) or math.random())) <= ACCEPT_CHANCE and "spare" or "no_mercy")
        or evaluateAIMercyDecision(primaryOpp, surrenderer, opts)

    if aiDecision == "spare" or aiDecision == "drop_gear" then
        if aiDecision == "drop_gear" and surrenderer.isPlayer ~= true then
            local droppedName = pickSurrenderDemand(surrenderer)
            dropSurrendererGear(surrenderer)
            if PNC.FactionTolls and type(PNC.FactionTolls.EmitTollConvoBeat) == "function" then
                PNC.FactionTolls.EmitTollConvoBeat(primaryOpp, surrenderer, "toll_loot_score_open", {
                    itemName = droppedName or "gear",
                }, now)
            end
        end
        st.activeUntil = hours + CEASEFIRE_DURATION_HOURS
        clearCombatTargets(surrenderer)
        local pacifiedFactions = {}
        for i = 1, #validOpponents do
            local opp = validOpponents[i]
            clearCombatTargets(opp)
            -- Record per-faction and per-NPC active ceasefire so ConflictPolicy
            -- immediately holds fire for every opponent in this engagement.
            local fid = (PNC.Factions and type(PNC.Factions.GetFactionID) == "function"
                and PNC.Factions.GetFactionID(opp))
                or opp.factionId or opp.factionID
            if fid then
                local fst = getOrCreateConflict(conflictKey(surrKey, tostring(fid)))
                if fst.revoked ~= true then
                    fst.attempted = true
                    fst.activeUntil = math.max(tonumber(fst.activeUntil) or 0, hours + CEASEFIRE_DURATION_HOURS)
                end
                if surrenderer.isPlayer == true and not pacifiedFactions[tostring(fid)]
                    and PNC.Factions and type(PNC.Factions.PacifyForPlayer) == "function"
                then
                    pacifiedFactions[tostring(fid)] = true
                    PNC.Factions.PacifyForPlayer(fid, surrKey, {
                        worldAgeHours = hours,
                        durationHours = CEASEFIRE_DURATION_HOURS,
                        reason = "surrender_ceasefire",
                    })
                end
            end
            if opp.id then
                local nst = getOrCreateConflict(conflictKey(surrKey, tostring(opp.id)))
                if nst.revoked ~= true then
                    nst.attempted = true
                    nst.activeUntil = math.max(tonumber(nst.activeUntil) or 0, hours + CEASEFIRE_DURATION_HOURS)
                end
            end
        end
        if surrenderer.isPlayer ~= true and PNC.BehaviorFlee and type(PNC.BehaviorFlee.StartFlee) == "function" then
            PNC.BehaviorFlee.StartFlee(surrenderer, {
                threatX = primaryOpp.x,
                threatY = primaryOpp.y,
                reason = "spared",
                sparedRescue = true,
            }, now)
        end
        local acceptRole = aiDecision == "drop_gear" and "surrender_accept_loot" or "surrender_accept"
        emitSurrenderBeat(primaryOpp, surrenderer, acceptRole, now)
        return true, aiDecision == "drop_gear" and "ceasefire_accepted_loot" or "ceasefire_accepted"
    end

    local rejectRole = (PNC.FactionTolls and type(PNC.FactionTolls.IsLooterRecord) == "function"
        and PNC.FactionTolls.IsLooterRecord(primaryOpp) == true)
        and "surrender_looter_no_mercy" or "surrender_reject"
    emitSurrenderBeat(primaryOpp, surrenderer, rejectRole, now)
    return false, "ceasefire_rejected_roll"
end

dropSurrendererGear = function(npcRecord)
    if type(npcRecord) ~= "table" then return 0 end
    local dropped = 0
    local cell = getCell and getCell() or nil
    local sq = cell and cell.getGridSquare
        and cell:getGridSquare(math.floor(tonumber(npcRecord.x) or 0), math.floor(tonumber(npcRecord.y) or 0), math.floor(tonumber(npcRecord.z) or 0))
        or nil
    local inv = npcRecord.inventory
    if type(inv) == "table" and type(inv.items) == "table" then
        local kept = {}
        for i = 1, #inv.items do
            local item = inv.items[i]
            local ft = type(item) == "table" and (item.fullType or item.type) or (type(item) == "string" and item or nil)
            local isWorn = type(item) == "table" and item.equipped == true
            if ft and not isWorn then
                if sq and sq.AddWorldInventoryItem then
                    pcall(sq.AddWorldInventoryItem, sq, tostring(ft), 0.3, 0.3, 0)
                end
                dropped = dropped + 1
            else
                kept[#kept + 1] = item
            end
        end
        inv.items = kept
    end
    local cash = math.floor(tonumber(npcRecord.cash) or 0)
    if cash > 0 then
        npcRecord.cash = 0
        if sq and sq.AddWorldInventoryItem then
            local bills = math.min(20, cash)
            for _ = 1, bills do
                pcall(sq.AddWorldInventoryItem, sq, "Base.Money", 0.4, 0.4, 0)
            end
        end
        dropped = dropped + 1
    end
    return dropped
end

-- Resolves the player's Spare / Drop Gear / No Mercy decision when an AI NPC surrenders.
function Ceasefire.ResolveMercyDecision(npcRecord, playerRef, decision, opts)
    opts = type(opts) == "table" and opts or {}
    if type(npcRecord) ~= "table" or type(playerRef) ~= "table" then
        return false, "invalid_args"
    end
    local now = nowMs(opts.now)
    local hours = worldAgeHours(opts.worldAgeHours)
    local surrKey = tostring(npcRecord.key or npcRecord.id or "npc")
    local oppKey = tostring(playerRef.key or playerRef.id or "player")
    local st = getOrCreateConflict(conflictKey(surrKey, oppKey))
    st.pendingMercy = false
    local transport = PNC.ConvoEngine and PNC.ConvoEngine.SpeechTransport or nil
    if transport and type(transport.ReleaseSceneLock) == "function" then
        transport.ReleaseSceneLock("scene:surrender:" .. tostring(npcRecord.id or "npc"))
    end
    if type(npcRecord.runtime) == "table" then
        npcRecord.runtime.surrenderingUntil = 0
    end
    if PNC.AnimationScenes and type(PNC.AnimationScenes.Stop) == "function" then
        local zBody = PNC.Registry and PNC.Registry.GetLiveZombie
            and PNC.Registry.GetLiveZombie(npcRecord.id) or nil
        if zBody then
            pcall(PNC.AnimationScenes.Stop, npcRecord, zBody, "surrender_released")
        end
    end

    local choice = tostring(decision or "")
    if choice == "spare" or choice == "drop_gear" then
        local droppedCount = choice == "drop_gear" and dropSurrendererGear(npcRecord) or 0
        st.activeUntil = hours + CEASEFIRE_DURATION_HOURS
        -- Record active ceasefire under (playerKey, npcFaction) and (playerKey, npcId)
        -- so BOTH player companions and the spared NPC's squad hold fire until re-provoked.
        local npcFid = (PNC.Factions and type(PNC.Factions.GetFactionID) == "function"
            and PNC.Factions.GetFactionID(npcRecord))
            or npcRecord.factionID or npcRecord.factionId
        if oppKey and npcFid then
            local fst = getOrCreateConflict(conflictKey(oppKey, tostring(npcFid)))
            if fst.revoked ~= true then
                fst.attempted = true
                fst.activeUntil = math.max(tonumber(fst.activeUntil) or 0, hours + CEASEFIRE_DURATION_HOURS)
            end
            if choice == "spare" then
                sparedFreelyByPair[tostring(oppKey) .. "|" .. tostring(npcFid)] = true
            end
        end
        if oppKey and npcRecord.id then
            local nst = getOrCreateConflict(conflictKey(oppKey, tostring(npcRecord.id)))
            if nst.revoked ~= true then
                nst.attempted = true
                nst.activeUntil = math.max(tonumber(nst.activeUntil) or 0, hours + CEASEFIRE_DURATION_HOURS)
            end
        end
        clearCombatTargets(npcRecord)
        local isDowned = npcRecord.health and npcRecord.health.state == "incapacitated"
        if not isDowned and PNC.BehaviorFlee and type(PNC.BehaviorFlee.StartFlee) == "function" then
            PNC.BehaviorFlee.StartFlee(npcRecord, {
                threatX = playerRef.x,
                threatY = playerRef.y,
                reason = "spared",
                sparedRescue = true,
            }, now)
        end
        emitSurrenderBeat(npcRecord, playerRef, "surrender_accept", now)
        return true, choice == "drop_gear" and "dropped_gear_and_fleeing" or "spared_and_fleeing", { dropped = droppedCount }
    end

    -- No mercy -> revoke ceasefire, record execution reputation, and resume hostility!
    st.revoked = true
    st.revokeReason = "no_mercy"
    st.activeUntil = 0
    if oppKey then
        executedByPlayer[tostring(oppKey)] = (tonumber(executedByPlayer[tostring(oppKey)]) or 0) + 1
        local npcFid = (PNC.Factions and type(PNC.Factions.GetFactionID) == "function"
            and PNC.Factions.GetFactionID(npcRecord))
            or npcRecord.factionID or npcRecord.factionId
        if npcFid then
            sparedFreelyByPair[tostring(oppKey) .. "|" .. tostring(npcFid)] = nil
        end
    end
    npcRecord.activeBehavior = "hostile"
    npcRecord.isHostile = true
    if type(npcRecord.runtime) == "table" then
        npcRecord.runtime.target = playerRef.actor or playerRef
    end
    emitSurrenderBeat(npcRecord, playerRef, "surrender_no_mercy", now)
    return false, "no_mercy_hostile_resumed"
end

-- AI last-man-standing trigger: when an NPC's teammates are all dead and they
-- are the only one left, they surrender to human opponents (never zombies).
