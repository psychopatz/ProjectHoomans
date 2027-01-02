-- Server-side bridge between PsychopatzCore portable social acts/gifts and
-- ProjectHoomans authoritative relationship & gift services:
--   1. Plugs PH gift execution into PsychopatzCore.ActorSocialServer
--      ("projecthoomans.gifts", priority = 80) using PNC_ServerInventory_GiftEffects
--      and PNC_GiftRuntimeEvaluator.
--   2. Intertwines PsychopatzCore.ConvoEngine.SocialActRegistry consequences
--      with PNC_RelationshipService (STATE_ENEMY / personal_enemy_intent &
--      reconciliation, respecting Core's unforgivable kin-harm guard).
-- Kahlua2-safe Lua 5.1.

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then
    return
end

local SocialActRegistry = require "PsychopatzCore/ConvoEngine/Social/SocialActRegistry"
local SocialConsequences = require "PsychopatzCore/Actors/PsychopatzSocialConsequences"
local SocialApology = require "PsychopatzCore/Actors/PsychopatzSocialApology"
local Feeling = require "PsychopatzCore/Actors/PsychopatzFeeling"

PNC = PNC or {}
PNC.CoreSocialBridge = PNC.CoreSocialBridge or {}
local Bridge = PNC.CoreSocialBridge

local function worldAgeHours()
    local signals = PsychopatzCore and PsychopatzCore.EngineSignals or nil
    if signals and type(signals.GetWorldAgeHours) == "function" then
        return tonumber(signals.GetWorldAgeHours()) or 0
    end
    local gt = getGameTime and getGameTime() or nil
    if gt and type(gt.getWorldAgeHours) == "function" then
        return tonumber(gt:getWorldAgeHours()) or 0
    end
    return 0
end

local function resolveRecord(actorID)
    if not PNC.Registry or type(PNC.Registry.Get) ~= "function" then return nil end
    local rec = PNC.Registry.Get(tostring(actorID or ""))
    if type(rec) ~= "table" or rec.alive == false then return nil end
    return rec
end

local function resolvePlayerKey(player, fallbackKey)
    if player and PNC.PlayerCharacters and type(PNC.PlayerCharacters.GetEntityKey) == "function" then
        local ok, key = pcall(PNC.PlayerCharacters.GetEntityKey, player, {
            callback = "core_social_bridge",
            worldAgeHours = worldAgeHours(),
        })
        if ok and type(key) == "string" and key ~= "" then
            return key
        end
    end
    local raw = tostring(fallbackKey or "player:user:local")
    if PNC.EntityRef and type(PNC.EntityRef.IsPlayer) == "function" and not PNC.EntityRef.IsPlayer(raw) then
        local bare = string.gsub(raw, "^player:", "")
        if bare ~= "" and not string.find(bare, ":", 1, true) then
            return "player:user:" .. bare
        end
    end
    return raw
end

local function isSpoiledItem(item)
    if not item then return false end
    local function chk(m)
        if type(item[m]) ~= "function" then return nil end
        local ok, v = pcall(item[m], item)
        return ok and v or nil
    end
    if chk("isRotten") == true then return true end
    if chk("isTaintedWater") == true or chk("isTainted") == true then return true end
    if (tonumber(chk("getPoisonPower")) or 0) > 0 or chk("isPoison") == true then return true end
    local cond = tonumber(chk("getCondition"))
    local cmax = tonumber(chk("getConditionMax"))
    if chk("isBroken") == true or (cond ~= nil and cmax ~= nil and cmax > 0 and cond <= 0) then
        return true
    end
    return false
end

local function findExactPlayerItem(player, itemID, itemType)
    if not player or type(player.getInventory) ~= "function" then return nil, nil end
    local okInv, rootInv = pcall(player.getInventory, player)
    if not okInv or not rootInv then return nil, nil end
    local queue = { { c = rootInv, d = 0 } }
    local visited = {}
    local head = 1
    local fallbackItem, fallbackCont = nil, nil
    while head <= #queue do
        local node = queue[head]
        head = head + 1
        local c = node.c
        if c and not visited[c] then
            visited[c] = true
            local okL, list = pcall(c.getItems, c)
            local n = (okL and list and type(list.size) == "function") and tonumber(list:size()) or 0
            for i = 0, n - 1 do
                local it = list:get(i)
                if it then
                    local okSub, sub = pcall(it.getInventory, it)
                    if okSub and sub and node.d < 4 then
                        queue[#queue + 1] = { c = sub, d = node.d + 1 }
                    end
                    local id = type(it.getID) == "function" and it:getID() or nil
                    local ft = type(it.getFullType) == "function" and tostring(it:getFullType() or "") or ""
                    if itemID ~= nil and id ~= nil and tostring(id) == tostring(itemID) then
                        return it, c
                    end
                    if not fallbackItem and itemType ~= "" and ft == itemType then
                        fallbackItem = it
                        fallbackCont = c
                    end
                end
            end
        end
    end
    return fallbackItem, fallbackCont
end

local function syncOpenConversationMood(actorID, resolvedFeeling)
    if type(resolvedFeeling) ~= "table" then return end
    local conv = PsychopatzCore and PsychopatzCore.Conversation or nil
    local view = conv and conv.instance or nil
    if not view or not view.spec or tostring(view.spec.npcID or "") ~= tostring(actorID or "") then
        return
    end
    local vCtx = type(view.spec.context) == "table" and view.spec.context or nil
    local feeling = resolvedFeeling.feeling or resolvedFeeling.current or resolvedFeeling.primary
    local intensity = resolvedFeeling.feelingIntensity or resolvedFeeling.intensity
    local family = resolvedFeeling.feelingFamily or resolvedFeeling.family
    if not family and feeling and Feeling and type(Feeling.FamilyOf) == "function" then
        family = Feeling.FamilyOf(feeling)
    end
    if vCtx then
        if feeling then vCtx.feeling = feeling end
        if intensity then vCtx.feelingIntensity = intensity end
        if family then vCtx.feelingFamily = family end
        if type(vCtx.actorConversationContext) == "table" then
            if feeling then vCtx.actorConversationContext.feeling = feeling end
            if intensity then vCtx.actorConversationContext.feelingIntensity = intensity end
            if family then vCtx.actorConversationContext.feelingFamily = family end
        end
    end
    local overridePart = (view.host and view.host.activePortraitPart) or view.activePortraitPart or nil
    local activePart = (overridePart and overridePart.portrait) and overridePart
        or (view.portraitPart and view.portraitPart.portrait) and view.portraitPart or nil
    if family and activePart and activePart.portrait
        and type(activePart.portrait.setRestingMood) == "function"
    then
        pcall(activePart.portrait.setRestingMood, activePart.portrait, family)
    end
end

local function executePHGift(actorID, player, args, ctx)
    local record = resolveRecord(actorID)
    if not record then return nil end

    local targetKey = resolvePlayerKey(player, ctx and ctx.targetKey)
    local itemType = tostring(args.itemType or "")
    local itemID = args.itemID
    local matchedItem, matchedCont = findExactPlayerItem(player, itemID, itemType)
    if matchedItem and itemType == "" and type(matchedItem.getFullType) == "function" then
        itemType = tostring(matchedItem:getFullType() or "")
    end

    local relBefore = PNC.Relationships and type(PNC.Relationships.Get) == "function"
        and PNC.Relationships.Get(record.id, targetKey) or nil
    local wasEnemy = type(relBefore) == "table" and relBefore.state == "enemy"
    local cutoff = tonumber(SocialConsequences.CUTOFF) or -20
    local wasCutOff = wasEnemy or (type(relBefore) == "table" and (tonumber(relBefore.approval) or 0) <= cutoff)

    -- Anti-cheese: spoiled/tainted/poisoned/broken gifts backfire and never reconcile
    if isSpoiledItem(matchedItem) then
        if PNC.Relationships and type(PNC.Relationships.ApplyConversationEffect) == "function" then
            PNC.Relationships.ApplyConversationEffect(record.id, targetKey, {
                approval = -8,
                respect = -6,
                familiarity = 0,
                memoryType = "social_gift_backfire",
            }, {
                blockID = "projecthoomans:core_gift",
                choiceID = "gift_backfire",
                outcomeID = tostring(args.requestID or "backfire"),
                worldAgeHours = worldAgeHours(),
                sourceSystem = "gift",
            })
        end
        local relAfter = PNC.Relationships and PNC.Relationships.Get
            and PNC.Relationships.Get(record.id, targetKey) or relBefore
        syncOpenConversationMood(record.id, {
            feeling = "disgust",
            feelingIntensity = "strong",
            feelingFamily = "aversive",
        })
        return false, {
            accepted = false,
            status = "backfire",
            disposition = "backfire",
            approval = relAfter and relAfter.approval or -8,
            respect = relAfter and relAfter.respect or -6,
            familiarity = relAfter and relAfter.familiarity or 0,
            state = relAfter and relAfter.state or "rival",
            fedUp = wasCutOff,
            reconciled = false,
            responseText = "Keep that spoiled junk to yourself - that's an insult.",
            emitted = true,
        }
    end

    -- Transfer physical item from player to NPC if matched
    if matchedItem and matchedCont then
        if type(matchedCont.Remove) == "function" then
            pcall(matchedCont.Remove, matchedCont, matchedItem)
        elseif type(matchedCont.DoRemoveItem) == "function" then
            pcall(matchedCont.DoRemoveItem, matchedCont, matchedItem)
        end
        if type(sendRemoveItemFromContainer) == "function" then
            pcall(sendRemoveItemFromContainer, matchedCont, matchedItem)
        end
    end

    local details = {
        itemTypes = itemType ~= "" and { itemType } or {},
        itemIDs = itemID ~= nil and { itemID } or {},
        itemCount = 1,
        itemSummary = itemType,
    }
    local invInternal = PNC.ServerInventory and PNC.ServerInventory.Internal or nil
    if invInternal and type(invInternal.applyGiftEffect) == "function" then
        pcall(invInternal.applyGiftEffect, player, record, { requestId = args.requestID }, details)
    elseif PNC.Relationships and type(PNC.Relationships.ApplyConversationEffect) == "function" then
        PNC.Relationships.ApplyConversationEffect(record.id, targetKey, {
            approval = args.isPeaceOffering and 10 or 6,
            respect = 3,
            familiarity = 2,
            memoryType = "social_gift",
        }, {
            blockID = "projecthoomans:core_gift",
            choiceID = "gift",
            outcomeID = tostring(args.requestID or itemType),
            worldAgeHours = worldAgeHours(),
            sourceSystem = "gift",
        })
    end

    local relAfter = PNC.Relationships and type(PNC.Relationships.Get) == "function"
        and PNC.Relationships.Get(record.id, targetKey) or nil
    local afterApproval = relAfter and (tonumber(relAfter.approval) or 0) or 0
    local afterState = relAfter and tostring(relAfter.state or "neutral") or "neutral"
    local reconciled = wasCutOff and afterApproval > cutoff and afterState ~= "enemy"

    local resolvedFeeling = Feeling.Resolve(record, {
        actorID = record.id,
        targetKey = targetKey,
        approval = afterApproval,
        respect = relAfter and relAfter.respect or 0,
        familiarity = relAfter and relAfter.familiarity or 0,
        relationshipState = afterState,
        worldAgeHours = worldAgeHours(),
    })
    syncOpenConversationMood(record.id, resolvedFeeling)

    local disp = details.giftEffect and details.giftEffect.disposition or "neutral"
    local reply = reconciled
        and "Alright... I appreciate the gesture. Let's put it behind us."
        or (disp == "favorite" or disp == "liked")
            and "Hey, I really appreciate that - thank you."
            or "Thanks, I'll put this to good use."

    return true, {
        accepted = true,
        status = "applied",
        itemType = itemType,
        itemID = itemID,
        disposition = disp,
        approval = afterApproval,
        respect = relAfter and relAfter.respect or 0,
        familiarity = relAfter and relAfter.familiarity or 0,
        state = afterState,
        fedUp = (not reconciled) and (afterApproval <= cutoff or afterState == "enemy"),
        reconciled = reconciled,
        feeling = resolvedFeeling and resolvedFeeling.feeling or "grateful",
        feelingFamily = resolvedFeeling and resolvedFeeling.feelingFamily or "positive",
        feelingIntensity = resolvedFeeling and resolvedFeeling.feelingIntensity or "mild",
        responseText = reply,
        source = "projecthoomans.gifts",
        emitted = true,
    }
end

function Bridge.OnCoreSocialActApplied(event)
    if type(event) ~= "table" then return nil end
    if event.source == "projecthoomans.gifts" then return nil end
    local record = resolveRecord(event.actorID)
    if not record then return nil end
    if not PNC.Relationships or type(PNC.Relationships.ApplyEventMutation) ~= "function" then
        return nil
    end

    local targetKey = resolvePlayerKey(event.player, event.targetKey)
    local delta = type(event.appliedDelta) == "table" and event.appliedDelta or {}
    local appDelta = tonumber(delta.approval) or 0
    local resDelta = tonumber(delta.respect) or 0
    local famDelta = tonumber(delta.familiarity) or 0
    if appDelta == 0 and resDelta == 0 and famDelta == 0 then
        return nil
    end

    -- Respect unforgivable kin-harm guard on any positive reconciliation
    if appDelta > 0 and SocialApology.IsUnforgivable(record.social, targetKey, record) then
        return nil
    end

    local relBefore = PNC.Relationships.Get and PNC.Relationships.Get(record.id, targetKey) or nil
    local beforeState = type(relBefore) == "table" and tostring(relBefore.state or "neutral") or "neutral"
    local nowHours = worldAgeHours()
    local evID = tostring(event.requestID or ("core_social:" .. tostring(event.actID) .. ":" .. tostring(math.floor(nowHours * 1000))))

    local ok, _, res = PNC.Relationships.ApplyEventMutation(record.id, targetKey, {
        eventID = evID,
        worldAgeHours = nowHours,
        interactionType = string.lower(tostring(event.actID or "social")),
        familiarityDelta = famDelta,
        memory = {
            id = evID,
            type = "social_" .. string.lower(tostring(event.actID or "event")),
            aboutKey = targetKey,
            createdAt = nowHours,
            lastEvaluatedAt = nowHours,
            approvalEffect = appDelta,
            respectEffect = resDelta,
            moraleEffect = 0,
            strength = 1,
            decayPerDay = 0.05,
            sourceKey = targetKey,
        },
        sourceSystem = "core_social_act",
    })
    if not ok then return nil end

    local relAfter = (type(res) == "table" and res.relationship)
        or (PNC.Relationships.Get and PNC.Relationships.Get(record.id, targetKey))
        or nil
    local afterState = type(relAfter) == "table" and tostring(relAfter.state or "neutral") or "neutral"
    local resolvedAfter = Feeling.Resolve(record, {
        actorID = record.id,
        targetKey = targetKey,
        approval = relAfter and relAfter.approval or 0,
        respect = relAfter and relAfter.respect or 0,
        familiarity = relAfter and relAfter.familiarity or 0,
        relationshipState = afterState,
        worldAgeHours = nowHours,
    })
    syncOpenConversationMood(record.id, resolvedAfter)

    if afterState == "enemy" and beforeState ~= "enemy" then
        return {
            aggro = true,
            fedUp = true,
            escalationAction = "aggro",
        }
    end
    local depBridge = PNC and PNC.ActorDepartureBridge or nil
    if depBridge and type(depBridge.TryStormOutVisitor) == "function" then
        local stormed = depBridge.TryStormOutVisitor(record, event.player, {
            approval = relAfter and relAfter.approval or 0,
            fedUp = event.fedUp == true,
            hostilityCount = event.hostilityCount,
            actID = event.actID,
            occurredAt = nowHours,
            targetKey = targetKey,
        })
        if stormed == true then
            return {
                fedUp = true,
                escalationAction = "walk_away",
            }
        end
    end
    return nil
end

function Bridge.Install()
    if Bridge._installed then return true end
    Bridge._installed = true

    local socialServer = PsychopatzCore and PsychopatzCore.ActorSocialServer or nil
    if not socialServer then
        local okSrv, loadedSrv = pcall(require, "PsychopatzCore/Actors/PsychopatzActorSocialServer")
        if okSrv and type(loadedSrv) == "table" then
            socialServer = loadedSrv
        else
            socialServer = PsychopatzCore and PsychopatzCore.ActorSocialServer or nil
        end
    end
    if socialServer and type(socialServer.RegisterGiftHandler) == "function" then
        socialServer.RegisterGiftHandler("projecthoomans.gifts", {
            priority = 80,
            matches = function(actorID)
                return resolveRecord(actorID) ~= nil
            end,
            execute = executePHGift,
        })
    end

    if SocialActRegistry and type(SocialActRegistry.RegisterConsequenceHook) == "function" then
        SocialActRegistry.RegisterConsequenceHook("projecthoomans.relationship_sync", Bridge.OnCoreSocialActApplied)
    end
    return true
end

Bridge.Install()
return Bridge
