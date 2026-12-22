-- Actor-agnostic Surrender & Ceasefire Authority (Human NPCs Only).
-- Supports:
--   1. Player using vanilla `surrender` emote -> 80% one-shot ceasefire roll
--      (permanently locked out if the perpetrator provoked/refused toll).
--   2. AI NPC last-man-standing surrender -> player gets unified Conversation
--      UI choice (Spare vs No Mercy) or 80% roll for AI-vs-AI.
-- Never applies to zombie-typed hostiles.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.CeasefireService = PNC.CeasefireService or {}

local Ceasefire = PNC.CeasefireService

local ACCEPT_CHANCE = 0.80
local MAX_CONFLICT_KEYS = 64
local CEASEFIRE_DURATION_HOURS = 4

local conflictStates = {}
local conflictOrder = {}
local sparedFreelyByPair = {}
local executedByPlayer = {}
local dropSurrendererGear
local emitSurrenderBeat

function Ceasefire.WasSparedFreely(playerKey, factionID)
    if not playerKey or not factionID then return false end
    return sparedFreelyByPair[tostring(playerKey) .. "|" .. tostring(factionID)] == true
end

function Ceasefire.GetExecutedSurrendererCount(playerKey)
    if not playerKey then return 0 end
    return tonumber(executedByPlayer[tostring(playerKey)]) or 0
end

local function hasImmediateZombieDanger(record, radius)
    if type(record) ~= "table" then return false end
    if PNC.Perception and type(PNC.Perception.FindImmediateZombieThreat) == "function" then
        return PNC.Perception.FindImmediateZombieThreat(record, tonumber(radius) or 4.0) ~= nil
    end
    return false
end

local function enterSurrenderPose(record)
    if type(record) ~= "table" or record.alive == false then return end
    if record.health and record.health.state == "incapacitated" then return end
    if hasImmediateZombieDanger(record, 4.0) then return end
    local zBody = PNC.Registry and PNC.Registry.GetLiveZombie
        and PNC.Registry.GetLiveZombie(record.id) or nil
    if not zBody then return end
    if PNC.Equipment and type(PNC.Equipment.ApplyCombatState) == "function" then
        pcall(PNC.Equipment.ApplyCombatState, zBody, record, false)
    end
    if PNC.AnimationScenes and type(PNC.AnimationScenes.Request) == "function" then
        pcall(PNC.AnimationScenes.Request, record, zBody, "social.surrender", {
            source = "ceasefire_surrender",
        })
    end
end

local function evaluateAIMercyDecision(victor, surrenderer, opts)
    if opts and tonumber(opts.roll) ~= nil then
        return (tonumber(opts.roll) <= ACCEPT_CHANCE) and "spare" or "no_mercy"
    end
    local p = type(victor) == "table" and (victor.personality or victor.traits) or {}
    local compassion = tonumber(p.compassion) or 0.5
    local aggression = tonumber(p.aggression) or 0.5
    local isLooter = PNC.FactionTolls and type(PNC.FactionTolls.IsLooterRecord) == "function"
        and PNC.FactionTolls.IsLooterRecord(victor) == true
    if isLooter then
        if aggression >= 0.80 or compassion <= 0.15 then
            return "no_mercy"
        end
        return "drop_gear"
    end
    if compassion >= 0.55 then
        return "spare"
    end
    if aggression >= 0.85 and compassion <= 0.25 then
        return "no_mercy"
    end
    local roll = (type(ZombRand) == "function" and (ZombRand(1000) / 1000)) or math.random()
    if roll <= 0.75 then return "spare" end
    return "drop_gear"
end

local function emitCompanionMercyChime(player, surrenderer, now)
    local px = player and (player.getX and tonumber(player:getX()) or tonumber(player.x)) or nil
    local py = player and (player.getY and tonumber(player:getY()) or tonumber(player.y)) or nil
    if not px or not py then return end
    local candidates = nil
    if PNC.SpatialIndex and type(PNC.SpatialIndex.QueryNPCs) == "function" then
        candidates = PNC.SpatialIndex.QueryNPCs(px, py, 14)
    elseif PNC.Registry and type(PNC.Registry.ForEachLive) == "function" then
        candidates = {}
        PNC.Registry.ForEachLive(function(r) candidates[#candidates + 1] = r end)
    end
    if type(candidates) ~= "table" then return end
    for i = 1, #candidates do
        local r = candidates[i]
        if type(r) == "table" and r.alive ~= false
            and (not r.health or r.health.state ~= "incapacitated")
            and (r.recruited == true or (r.ownerUsername ~= nil and tostring(r.ownerUsername) ~= ""))
        then
            local comp = type(r.personality) == "table" and tonumber(r.personality.compassion) or 0.5
            local role = comp < 0.40 and "surrender_companion_ruthless_chime" or "surrender_companion_merciful_chime"
            emitSurrenderBeat(r, surrenderer, role, now)
            return
        end
    end
end

local function nowMs(at)
    if at ~= nil then return tonumber(at) or 0 end
    if PNC.Core and type(PNC.Core.Now) == "function" then
        return tonumber(PNC.Core.Now()) or 0
    end
    return 0
end

local function worldAgeHours(at)
    if at ~= nil then return tonumber(at) or 0 end
    if PNC.Core and type(PNC.Core.NowWorldAgeHours) == "function" then
        return tonumber(PNC.Core.NowWorldAgeHours()) or 0
    end
    local gt = getGameTime and getGameTime() or nil
    if gt and type(gt.getWorldAgeHours) == "function" then
        return tonumber(gt:getWorldAgeHours()) or 0
    end
    return 0
end

local function conflictKey(actorKey, opponentKey)
    return tostring(actorKey or "") .. "|" .. tostring(opponentKey or "")
end

local function getOrCreateConflict(key)
    local st = conflictStates[key]
    if st then return st end
    while #conflictOrder >= MAX_CONFLICT_KEYS do
        local oldest = table.remove(conflictOrder, 1)
        conflictStates[oldest] = nil
    end
    conflictOrder[#conflictOrder + 1] = key
    st = { attempted = false, revoked = false, revokeReason = nil, activeUntil = 0 }
    conflictStates[key] = st
    return st
end

function Ceasefire.IsEligibleHumanTarget(target)
    if type(target) ~= "table" then return false end
    if target.kind == "zombie" or target.isZombie == true then return false end
    if target.alive == false then return false end
    local Perc = PNC.Perception
    if Perc and type(Perc.IsActualZombieBody) == "function" then
        local body = target.zombie or target.body
        if body and Perc.IsActualZombieBody(body) == true then
            return false
        end
    end
    return target.id ~= nil or target.factionId ~= nil or target.factionID ~= nil or target.isPlayer == true
end

function Ceasefire.RevokeCeasefire(actorKey, opponentKey, reason)
    if not actorKey or not opponentKey then return false end
    local key = conflictKey(actorKey, opponentKey)
    local st = getOrCreateConflict(key)
    st.revoked = true
    st.revokeReason = tostring(reason or "provoked")
    st.activeUntil = 0
    return true
end

function Ceasefire.GetConflictState(actorKey, opponentKey)
    return conflictStates[conflictKey(actorKey, opponentKey)]
end

function Ceasefire.IsCeasefireActive(actorKey, opponentKey, atHours)
    if not actorKey or not opponentKey then return false end
    local st = conflictStates[conflictKey(actorKey, opponentKey)]
    if type(st) ~= "table" or st.revoked == true then return false end
    local hours = worldAgeHours(atHours)
    return (tonumber(st.activeUntil) or 0) > hours
end

local function clearCombatTargets(record)
    if type(record) ~= "table" then return end
    if type(record.runtime) == "table" then
        record.runtime.target = nil
        record.runtime.combatTarget = nil
        record.runtime.attackAction = nil
        record.runtime.inCombatUntil = 0
    end
end

local surrenderBeatHookRegistered = false

local function ensureSurrenderBeatHookRegistered(Beats)
    if surrenderBeatHookRegistered or type(Beats) ~= "table"
        or type(Beats.RegisterHook) ~= "function"
    then
        return
    end
    surrenderBeatHookRegistered = true
    Beats.RegisterHook("combat.surrender", {
        eventTypes = { "combat.surrender" },
        priority = 100,
        cooldownMs = 0,
        evaluate = function(_, payload)
            if type(Beats.BuildWorldThread) ~= "function" then return nil end
            local speaker = payload and (payload.speaker or payload.anchor)
            if type(speaker) ~= "table" then return nil end
            return Beats.BuildWorldThread(speaker, payload and payload.partner or nil, {
                refPrefix = "combat_surrender:" .. tostring(speaker.id or "npc"),
                lane = "scene",
                sceneKey = "scene:surrender:" .. tostring(speaker.id or "npc"),
                sceneLockMs = payload and payload.sceneLockMs or nil,
                sceneMinPriority = 95,
                family = "combat_surrender",
                poolID = "semantic.combat.surrender",
                eventType = "combat_surrender",
                domain = "combat",
                channel = "combat",
                topic = "combat_surrender",
                openAct = "INFORM",
                openRole = tostring(payload.role or "surrender_plea_open"),
                priority = 100,
                pumpImmediately = true,
                interruptAmbient = true,
                cooldowns = { ambientMs = 0, familyMs = 0, speakerMs = 0 },
                tokens = payload.tokens,
                allowInCombat = true,
                context = { topic = "combat_surrender" },
            })
        end,
    })
end

local function mapSurrenderRole(speaker, role)
    local isLooter = PNC.FactionTolls and type(PNC.FactionTolls.IsLooterRecord) == "function"
        and PNC.FactionTolls.IsLooterRecord(speaker) == true
    if role == "surrender_plea" then
        if type(speaker) == "table" and speaker.health and speaker.health.state == "incapacitated" then
            return "surrender_plea_grounded_open"
        end
        if isLooter then
            return "surrender_plea_looter_open"
        end
        return "surrender_plea_open"
    end
    if role == "surrender_accept" then
        return isLooter and "surrender_accept_looter_reply" or "surrender_accept_reply"
    end
    if role == "surrender_accept_loot" then
        return "surrender_accept_looter_loot_reply"
    end
    if role == "surrender_reject" then
        return isLooter and "surrender_reject_looter_reply" or "surrender_reject_reply"
    end
    if role == "surrender_revoked" then
        return isLooter and "surrender_revoked_looter_reply" or "surrender_revoked_reply"
    end
    if role == "surrender_looter_no_mercy" then
        return "surrender_looter_no_mercy_execute"
    end
    if role == "surrender_no_mercy" then return "surrender_no_mercy_reply" end
    return tostring(role or "surrender_plea_open")
end

local function pickSurrenderDemand(npcRecord)
    if type(npcRecord) ~= "table" then return nil, nil, 0 end
    local candidates = {}
    local inv = npcRecord.inventory
    if type(inv) == "table" and type(inv.items) == "table" then
        for i = 1, #inv.items do
            local item = inv.items[i]
            local isWorn = type(item) == "table" and item.equipped == true
            local ft = type(item) == "table" and (item.fullType or item.type) or (type(item) == "string" and item or nil)
            if ft and tostring(ft) ~= "" and not isWorn then
                local label = (type(item) == "table" and (item.name or item.displayName))
                    or tostring(ft):gsub("^[^%.]+%.", "")
                candidates[#candidates + 1] = { fullType = tostring(ft), name = tostring(label) }
            end
        end
    end
    local cash = math.floor(tonumber(npcRecord.cash) or 0)
    if #candidates > 0 then
        local idx = (type(ZombRand) == "function" and (ZombRand(#candidates) + 1)) or math.random(1, #candidates)
        local pick = candidates[idx] or candidates[1]
        return pick.name, pick.fullType, cash
    end
    return nil, nil, cash
end

emitSurrenderBeat = function(speaker, responder, role, now, extraTokens)
    local Beats = PNC.ConvoEngine and PNC.ConvoEngine.DialogueBeats or nil
    local mappedRole = mapSurrenderRole(speaker, role)
    if Beats and type(Beats.Emit) == "function" then
        ensureSurrenderBeatHookRegistered(Beats)
        local addrName = "stranger"
        if responder and PNC.ActorReference and type(PNC.ActorReference.NameFor) == "function" then
            addrName = PNC.ActorReference.NameFor(speaker, responder, {
                role = "vocative",
                unknownAddress = "stranger",
            }) or "stranger"
        end
        local tokens = {
            ["listener.name"] = addrName,
            ["slot.item"] = tostring(extraTokens and extraTokens["slot.item"] or "gear"),
        }
        Beats.Emit("combat.surrender", {
            anchor = speaker,
            speaker = speaker,
            partner = responder,
            role = mappedRole,
            poolID = "semantic.combat.surrender",
            sceneLockMs = role == "surrender_plea" and 125000 or nil,
            tokens = tokens,
            anim = role == "surrender_plea" and "surrender" or nil,
            animDurationMs = 5000,
            voice = role == "surrender_plea" and "surrender" or nil,
            allowInCombat = true,
        }, now)
    end
    local Perf = PNC.ConvoEngine and PNC.ConvoEngine.SpeechPerformance or nil
    if Perf and speaker and speaker.isPlayer ~= true then
        if role == "surrender_plea" then
            Perf.Perform(speaker, {
                anim = "surrender",
                animDurationMs = 5000,
                voice = "surrender",
                allowInCombat = true,
                reason = "surrender_ceasefire",
            }, now)
        elseif role == "surrender_no_mercy" or role == "surrender_accept" then
            Perf.Interrupt(speaker, role, now)
        end
    end
end

-- Core actor-agnostic surrender resolution.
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
function Ceasefire.CheckLastManStandingSurrender(npcRecord, aliveSquadmates, opponents, opts)
    if type(npcRecord) ~= "table" or npcRecord.alive == false then return false, "invalid_npc" end
    if (tonumber(aliveSquadmates) or 0) > 1 then return false, "squad_still_alive" end
    return Ceasefire.AttemptSurrender(npcRecord, opponents, opts)
end

function Ceasefire.ResetRuntime()
    conflictStates = {}
    conflictOrder = {}
    sparedFreelyByPair = {}
    executedByPlayer = {}
end

return Ceasefire
