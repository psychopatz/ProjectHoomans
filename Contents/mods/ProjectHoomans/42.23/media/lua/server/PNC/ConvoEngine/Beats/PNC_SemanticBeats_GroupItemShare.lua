-- Dynamic Group Item Sharing / Gifting between teammates in need.
-- Reuses canonical PNC.Inventory, PNC.AnimationScenes + PNC.ActionProps (hand visuals),
-- PNC.Relationships (willingness + approval/respect gain + kinship address terms),
-- and DialogueBeats (Beats.BuildWorldThread / Beats.Emit).
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Beats = PNC.ConvoEngine.DialogueBeats or {}
PNC.ConvoEngine.DialogueBeats = Beats

local SHARE_CHECK_INTERVAL_MS = 12000
local SHARE_PAIR_COOLDOWN_MS = 180000
local SHARE_RADIUS, SHARE_RADIUS_SQ = 10, 100
local MAX_TRACKED_KEYS = 32

local lastCheckAt = 0
local pairCooldowns, pairOrder = {}, {}

local function nowMs(at)
    if at ~= nil then return tonumber(at) or 0 end
    return PNC.Core and type(PNC.Core.Now) == "function" and tonumber(PNC.Core.Now()) or 0
end

local function lruPut(map, order, key, val)
    if map[key] == nil then
        while #order >= MAX_TRACKED_KEYS do
            local oldest = table.remove(order, 1)
            map[oldest] = nil
        end
        order[#order + 1] = key
    end
    map[key] = val
end

local Match = require "PNC/ConvoEngine/Beats/PNC_SemanticBeats_GroupItemShare_Match"
local Transfer = require "PNC/ConvoEngine/Beats/PNC_SemanticBeats_GroupItemShare_Transfer"

local distSq = Match.distSq
local isEligibleNPC = Match.isEligibleNPC
local isSameGroup = Match.isSameGroup
local detectShareableNeed = Match.detectShareableNeed
local findMatchingItems = Match.findMatchingItems
local friendlyItemName = Match.friendlyItemName
local transferSharedItem = Transfer.transferSharedItem
local playHandoverScenes = Transfer.playHandoverScenes
local applyShareRelationshipGain = Transfer.applyShareRelationshipGain

Beats.ResolveKinshipAddress = Match.ResolveKinshipAddress
Beats.EvaluateShareWillingness = Transfer.EvaluateShareWillingness

if type(Beats.RegisterHook) == "function" then
    Beats.RegisterHook("npc.group_item_share", {
        eventTypes = { "npc.group_item_share" },
        priority = 58,
        cooldownMs = 0,
        evaluate = function(_, payload)
            if type(Beats.BuildWorldThread) ~= "function" then return nil end
            local donor = payload and payload.donor or nil
            local recipient = payload and payload.recipient or nil
            if type(donor) ~= "table" or type(recipient) ~= "table" then return nil end
            local needKind = tostring(payload.needKind or "eat")
            local intensity = tostring(payload.intensity or "medium")
            return Beats.BuildWorldThread(donor, recipient, {
                refPrefix = "item_share:" .. needKind,
                family = "group_item_share_" .. needKind,
                poolID = "semantic.social.item_share",
                eventType = "group_item_share_beat",
                domain = "social",
                channel = "social",
                topic = "group_item_share",
                openAct = "OFFER",
                openRole = "share_give_" .. needKind,
                replyAct = "THANK",
                replyRole = "share_thanks_" .. needKind,
                delayMs = 1400,
                priority = intensity == "critical" and 62 or 54,
                tokens = {
                    ["listener.name"] = tostring(payload.donorAddress or recipient.name or "friend"),
                    ["term.address"] = tostring(payload.donorAddress or recipient.name or "friend"),
                    ["slot.giver_address"] = tostring(payload.recipAddress or donor.name or "friend"),
                    ["slot.item"] = tostring(payload.itemName or "supplies"),
                },
                context = {
                    needType = needKind,
                    needUrgency = intensity,
                    kinshipRole = payload.kinshipRole,
                },
            })
        end,
    })
end

function Beats.TryShareItem(donor, recipient, needKind, intensity, opts)
    opts = type(opts) == "table" and opts or {}
    local now = nowMs(opts.now)
    local donorMatches = findMatchingItems(donor, needKind)
    if #donorMatches == 0 then return false, "donor_no_item" end
    local recipMatches = findMatchingItems(recipient, needKind)
    if #recipMatches > 0 and opts.ignoreRecipientStock ~= true then
        return false, "recipient_has_item"
    end

    local prob = Beats.EvaluateShareWillingness(donor, recipient, needKind, intensity, #donorMatches)
    local roll = opts.forceRoll ~= nil and tonumber(opts.forceRoll)
        or (type(ZombRandFloat) == "function" and ZombRandFloat(0.0, 1.0) or math.random())
    if roll > prob then
        return false, "unwilling"
    end

    local entry = donorMatches[1]
    local item = entry.item
    local fullType = tostring(item.type or item.fullType or item.itemType or "")
    local itemName = friendlyItemName(item)
    local okTx, txReason = transferSharedItem(donor, recipient, entry, opts.reason or "provision_teammate_share")
    if not okTx then
        return false, txReason or "transfer_failed"
    end

    playHandoverScenes(donor, recipient, fullType)
    applyShareRelationshipGain(donor, recipient, intensity, now)

    local donorAddress, donorKin = Beats.ResolveKinshipAddress(donor, recipient)
    local recipAddress = Beats.ResolveKinshipAddress(recipient, donor)

    local emitted = false
    if type(Beats.Emit) == "function" and type(Beats.BuildWorldThread) == "function" then
        emitted = Beats.Emit("npc.group_item_share", {
            donor = donor,
            recipient = recipient,
            needKind = needKind,
            intensity = intensity,
            itemFullType = fullType,
            itemName = itemName,
            donorAddress = donorAddress,
            recipAddress = recipAddress,
            kinshipRole = donorKin,
        }, now) == true
    else
        local Transport = PNC.ConvoEngine and PNC.ConvoEngine.SpeechTransport or nil
        if Transport and type(Transport.ResolveLine) == "function" and type(Transport.Deliver) == "function" then
            local function sayTurn(spk, addr, role, act, addrLabel, atMs)
                local text, res = Transport.ResolveLine(spk, {
                    eventType = "group_item_share_beat",
                    eventID = "item_share:" .. tostring(spk.id) .. ":" .. tostring(math.floor(atMs)),
                    act = act,
                    topic = "group_item_share",
                    poolID = "semantic.social.item_share",
                    role = role,
                    tokens = {
                        ["listener.name"] = addrLabel,
                        ["term.address"] = addrLabel,
                        ["slot.giver_address"] = recipAddress,
                        ["slot.item"] = itemName,
                    },
                    context = {
                        beatRole = role,
                        needType = needKind,
                        needUrgency = intensity,
                        kinshipRole = donorKin,
                        inCombat = false,
                    },
                })
                if text then
                    Transport.Deliver(spk, atMs, {
                        eventType = "group_item_share_beat",
                        poolID = res and res.poolID or "semantic.social.item_share",
                        act = act,
                        domain = "social",
                        topic = "group_item_share",
                        family = "group_item_share",
                        priority = 58,
                        text = text,
                        addressee = addr,
                    })
                    return true
                end
                return false
            end
            emitted = sayTurn(donor, recipient, "share_give_" .. needKind, "OFFER", donorAddress, now)
            if emitted then
                sayTurn(recipient, donor, "share_thanks_" .. needKind, "THANK", recipAddress, now + 1400)
            end
        end
    end

    local sharePayload = {
        donorId = donor.id,
        donorName = tostring(donor.name or donor.fullName or donor.id),
        recipientId = recipient.id,
        recipientName = tostring(recipient.name or recipient.fullName or recipient.id),
        needKind = needKind,
        intensity = intensity,
        itemFullType = fullType,
        itemName = itemName,
        donorAddress = donorAddress,
        recipAddress = recipAddress,
        source = tostring(opts.source or "group_item_share"),
        emitted = emitted,
        at = now,
    }
    local EventBus = PsychopatzCore and PsychopatzCore.Events or nil
    if not EventBus then
        local okBus, modBus = pcall(require, "PsychopatzCore/Events/PC_EventBus")
        if okBus and type(modBus) == "table" then EventBus = modBus end
    end
    local evType = PNC.EventTypes and PNC.EventTypes.NPC_ITEM_SHARED or "projecthoomans.npc.provision.itemShared"
    if type(EventBus) == "table" and type(EventBus.emit) == "function" then
        pcall(EventBus.emit, evType, sharePayload)
    end
    if PNC.Core and type(PNC.Core.LogInfo) == "function" then
        PNC.Core.LogInfo(string.format(
            "[Provision][ItemShare] event=%s donor=%s(%s) -> recipient=%s(%s) item=%s need=%s intensity=%s addr=%s/%s source=%s",
            tostring(evType),
            tostring(donor.id), sharePayload.donorName,
            tostring(recipient.id), sharePayload.recipientName,
            fullType, tostring(needKind), tostring(intensity),
            donorAddress, recipAddress, sharePayload.source
        ))
    end
    if type(Beats.AuditLog) == "function" then
        Beats.AuditLog("group_item_share", {
            "donor=" .. tostring(donor.id),
            "recipient=" .. tostring(recipient.id),
            "need=" .. tostring(needKind),
            "intensity=" .. tostring(intensity),
            "item=" .. fullType,
            "donorAddr=" .. donorAddress,
            "recipAddr=" .. recipAddress,
            "source=" .. sharePayload.source,
        })
    end
    return true, sharePayload
end

local RULE_TO_NEED_KIND = {
    food = "eat",
    hydration = "drink",
    bandage = "bleed",
}

-- Canonical Provision integration point: called by PNC.ProvisionScheduler when
-- a colonist needs food/hydration/bandage (while following, away from home, or
-- when colony storage is empty).
function Beats.TryProvisionFromTeammate(recipient, ruleID, at, opts)
    local needKind = RULE_TO_NEED_KIND[tostring(ruleID or "")]
    if not needKind or type(recipient) ~= "table" then return false, "unsupported_rule" end
    local now = nowMs(at)
    if not isEligibleNPC(recipient, now) then return false, "recipient_ineligible" end
    if #findMatchingItems(recipient, needKind) > 0 then
        return false, "recipient_has_item"
    end
    local sp = PNC.SpatialIndex
    if not sp or type(sp.QueryNPCs) ~= "function" then return false, "spatial_index_unavailable" end
    local rx, ry = tonumber(recipient.x), tonumber(recipient.y)
    if not rx or not ry then return false, "invalid_recipient_coords" end

    local need = detectShareableNeed(recipient)
    local intensity = (need and need.kind == needKind and need.intensity) or "medium"
    local rz = tonumber(recipient.z) or 0
    local shared, result = false, nil
    if Match.isPoseLocked(recipient) and needKind ~= "bleed" then
        return false, "recipient_pose_locked"
    end
    local near = sp.QueryNPCs(rx, ry, SHARE_RADIUS) or {}
    for i = 1, #near do
        if shared then break end
        local donor = near[i]
        if type(donor) == "table" and donor.id ~= recipient.id
            and isEligibleNPC(donor, now)
            and not Match.isPoseLocked(donor)
            and isSameGroup(donor, recipient)
            and math.abs((tonumber(donor.z) or 0) - rz) < 1
            and distSq(donor, recipient) <= SHARE_RADIUS_SQ
        then
            local dId = tostring(donor.id or "")
            local rId = tostring(recipient.id or "")
            local lo, hi = dId < rId and dId or rId, dId < rId and rId or dId
            local cdKey = lo .. ":" .. hi .. ":" .. needKind
            local recipCdKey = "recip:" .. rId .. ":" .. needKind
            if now >= (tonumber(pairCooldowns[cdKey]) or 0)
                and now >= (tonumber(pairCooldowns[recipCdKey]) or 0)
            then
                local ok, res = Beats.TryShareItem(donor, recipient, needKind, intensity, {
                    now = now,
                    source = "provision",
                    reason = "provision_teammate_share",
                    forceRoll = opts and opts.forceRoll,
                })
                if ok then
                    lruPut(pairCooldowns, pairOrder, cdKey, now + SHARE_PAIR_COOLDOWN_MS)
                    lruPut(pairCooldowns, pairOrder, recipCdKey, now + 30000)
                    shared = true
                    result = res
                end
            end
        end
    end
    if shared then return true, result end
    return false, "no_willing_teammate_donor"
end

-- Debug trigger: forces `donor` to hand over a carried item (or a debug Apple
-- if empty) to the nearest live NPC within 14 tiles, bypassing cooldown & roll.
function Beats.ForceShareItemFromDonor(donor, opts)
    opts = type(opts) == "table" and opts or {}
    if type(donor) ~= "table" or donor.id == nil or donor.alive == false then
        return false, "invalid_donor"
    end
    local now = nowMs(opts.now)
    local sp = PNC.SpatialIndex
    if not sp or type(sp.QueryNPCs) ~= "function" then
        return false, "spatial_index_unavailable"
    end
    local dx0, dy0, dz = tonumber(donor.x), tonumber(donor.y), tonumber(donor.z) or 0
    if not dx0 or not dy0 then return false, "invalid_donor_coords" end
    local bestRecipient, bestScore = nil, -math.huge
    local near = sp.QueryNPCs(dx0, dy0, 14) or {}
    for i = 1, #near do
        local other = near[i]
        if type(other) == "table" and other.id ~= nil and tostring(other.id) ~= tostring(donor.id)
            and isEligibleNPC(other, now)
            and math.abs((tonumber(other.z) or 0) - dz) < 1
        then
            local dSq = distSq(donor, other)
            if dSq <= (14 * 14) then
                local need = detectShareableNeed(other)
                local score = (isSameGroup(donor, other) and 1000 or 100) + (need and 200 or 0) - dSq
                if score > bestScore then
                    bestRecipient, bestScore = other, score
                end
            end
        end
    end
    if not bestRecipient then
        if PNC.Core and type(PNC.Core.LogInfo) == "function" then
            PNC.Core.LogInfo("[Provision][ItemShare][Debug] force_share_item skipped: no nearby NPC for donor=" .. tostring(donor.id))
        end
        return false, "no_nearby_recipient"
    end

    local need = detectShareableNeed(bestRecipient)
    local preferredKind = need and need.kind or "eat"
    local order = { preferredKind, "eat", "drink", "bleed" }
    local chosenKind = nil
    for i = 1, #order do
        local k = order[i]
        if #findMatchingItems(donor, k) > 0 then
            chosenKind = k
            break
        end
    end

    if not chosenKind and opts.spawnFallback ~= false then
        chosenKind = preferredKind
        local fallbackType = chosenKind == "drink" and "Base.WaterBottleFull"
            or (chosenKind == "bleed" and "Base.Bandage" or "Base.Apple")
        local fallbackSpec = {
            type = fallbackType,
            fullType = fallbackType,
            stack = 1,
            isFood = chosenKind == "eat" or nil,
            isWater = chosenKind == "drink" or nil,
        }
        if PNC.Inventory and type(PNC.Inventory.AddItems) == "function" then
            pcall(PNC.Inventory.AddItems, donor, { fallbackSpec }, "root", "debug_force_share_seed")
        else
            donor.inventory = donor.inventory or { items = {} }
            local list = type(donor.inventory.items) == "table" and donor.inventory.items or donor.inventory
            list[#list + 1] = fallbackSpec
        end
    end
    if not chosenKind then return false, "donor_no_item" end

    local intensity = (need and need.intensity) or "critical"
    local ok, res = Beats.TryShareItem(donor, bestRecipient, chosenKind, intensity, {
        now = now,
        forceRoll = -1,
        ignoreRecipientStock = true,
        source = "debug_force_share",
        reason = "debug_force_share",
    })
    if ok and PNC.Network and type(PNC.Network.BroadcastRecord) == "function" then
        pcall(PNC.Network.BroadcastRecord, donor, "debug_force_share")
        pcall(PNC.Network.BroadcastRecord, bestRecipient, "debug_force_share")
    end
    return ok, res
end

local function queryLocalBubbleNPCs(radius, cap)
    if type(Beats.QueryLocalBubbleNPCs) == "function" then
        return Beats.QueryLocalBubbleNPCs(radius, cap)
    end
    local sp, core = PNC.SpatialIndex, PNC.Core
    if not sp or type(sp.QueryNPCs) ~= "function" then return {} end
    local out, seen, limit = {}, {}, tonumber(cap) or 24
    if core and type(core.ForEachPlayer) == "function" then
        core.ForEachPlayer(function(p)
            if #out >= limit then return end
            local px = p and type(p.getX) == "function" and tonumber(p:getX()) or nil
            local py = p and type(p.getY) == "function" and tonumber(p:getY()) or nil
            if not px or not py then return end
            local near = sp.QueryNPCs(px, py, radius or 22) or {}
            for i = 1, #near do
                if #out >= limit then break end
                local r = near[i]
                if type(r) == "table" and r.id ~= nil and not seen[r.id] then
                    seen[r.id] = true
                    out[#out + 1] = r
                end
            end
        end)
    else
        local near = sp.QueryNPCs(0, 0, radius or 22) or {}
        for i = 1, math.min(limit, #near) do out[i] = near[i] end
    end
    return out
end

function Beats.CheckGroupItemShare(at, opts)
    local now = nowMs(at)
    if not (opts and opts.force) and now < (lastCheckAt + SHARE_CHECK_INTERVAL_MS) then
        return false
    end
    lastCheckAt = now

    local localNPCs = queryLocalBubbleNPCs(22, 24)
    if #localNPCs == 0 then return false end

    local liveList = {}
    for i = 1, #localNPCs do
        local rec = localNPCs[i]
        if isEligibleNPC(rec, now) and not Match.isPoseLocked(rec) then
            liveList[#liveList + 1] = rec
        end
    end

    for i = 1, #liveList do
        local recipient = liveList[i]
        local need = detectShareableNeed(recipient)
        if need and #findMatchingItems(recipient, need.kind) == 0 then
            local rz = tonumber(recipient.z) or 0
            for j = 1, #liveList do
                local donor = liveList[j]
                if donor.id ~= recipient.id
                    and isSameGroup(donor, recipient)
                    and math.abs((tonumber(donor.z) or 0) - rz) < 1
                    and distSq(donor, recipient) <= SHARE_RADIUS_SQ
                then
                    local cdKey = tostring(donor.id) .. ":" .. tostring(recipient.id) .. ":" .. need.kind
                    if now >= (tonumber(pairCooldowns[cdKey]) or 0) then
                        local ok, res = Beats.TryShareItem(donor, recipient, need.kind, need.intensity, {
                            now = now,
                            forceRoll = opts and opts.forceRoll,
                        })
                        if ok then
                            lruPut(pairCooldowns, pairOrder, cdKey, now + SHARE_PAIR_COOLDOWN_MS)
                            return true, res
                        end
                    end
                end
            end
        end
    end
    return false
end

function Beats.ResetGroupItemShareRuntime()
    lastCheckAt = 0
    pairCooldowns, pairOrder = {}, {}
end

local Dir = PNC.ConvoEngine and PNC.ConvoEngine.ConversationDirector or nil
if Dir and type(Dir.RegisterTopicAxis) == "function" then
    Dir.RegisterTopicAxis("group_item_share", "compassion")
end

return Beats
