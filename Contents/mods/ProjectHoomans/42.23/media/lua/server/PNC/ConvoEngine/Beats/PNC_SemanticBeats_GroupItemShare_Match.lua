-- Eligibility, need detection, inventory matching, and kinship address helpers for GroupItemShare.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local Match = {}

function Match.distSq(a, b)
    local dx = (tonumber(a.x) or 0) - (tonumber(b.x) or 0)
    local dy = (tonumber(a.y) or 0) - (tonumber(b.y) or 0)
    return dx * dx + dy * dy
end

function Match.isPoseLocked(rec)
    local rt = type(rec) == "table" and type(rec.runtime) == "table" and rec.runtime or nil
    if not rt then return false end
    local act = rt.facilityActivity
    if type(act) == "table" and (
        act.sleepSceneActive == true
        or act.sleepWakePending == true
        or act.sleepSurfaceEntered == true
        or act.seatEntered == true
        or act.phase == "SLEEPING"
        or act.phase == "WAKING"
        or act.phase == "WAKING_EXIT_WAIT"
        or act.phase == "SEATED"
        or act.phase == "STARTING"
    ) then
        return true
    end
    local rseat = rt.roamingSeat
    if type(rseat) == "table" and (
        rseat.seatEntered == true
        or rseat.phase == "SEATED"
        or rseat.phase == "STARTING"
    ) then
        return true
    end
    local ramb = rt.roamAmbient
    if type(ramb) == "table" and (
        ramb.phase == "SLEEPING"
        or ramb.phase == "STARTING"
    ) then
        return true
    end
    return false
end

function Match.isEligibleNPC(rec, now)
    if type(rec) ~= "table" or rec.id == nil or rec.alive == false then return false end
    local live = tostring(PNC and PNC.Const and PNC.Const.PRESENCE_LIVE or "live")
    if rec.presenceState ~= nil and tostring(rec.presenceState) ~= live then return false end
    local hState = rec.health and string.lower(tostring(rec.health.state or "normal")) or "normal"
    if hState == "downed" or hState == "unconscious" or hState == "dead" or hState == "incapacitated" then
        return false
    end
    local rt = type(rec.runtime) == "table" and rec.runtime or nil
    if rt and (rt.target ~= nil or rt.attackAction ~= nil or rt.combatTarget ~= nil
        or now < (tonumber(rt.inCombatUntil) or 0))
    then
        return false
    end
    return true
end

function Match.isSameGroup(a, b)
    if type(a) ~= "table" or type(b) ~= "table" then return false end
    if a.factionId ~= nil and b.factionId ~= nil and tostring(a.factionId) == tostring(b.factionId) then
        return true
    end
    if a.groupId ~= nil and b.groupId ~= nil and tostring(a.groupId) == tostring(b.groupId) then
        return true
    end
    if a.settlementId ~= nil and b.settlementId ~= nil and tostring(a.settlementId) == tostring(b.settlementId) then
        return true
    end
    if a.recruited == true and b.recruited == true then
        return true
    end
    return false
end

local function readNeed(rec, key)
    if type(rec) ~= "table" then return 0 end
    if PNC and PNC.IndividualNeeds and type(PNC.IndividualNeeds.Get) == "function" then
        local v = tonumber(PNC.IndividualNeeds.Get(rec, key))
        if v ~= nil then return v end
    end
    local needs = type(rec.needs) == "table" and rec.needs or nil
    return needs and tonumber(needs[key]) or 0
end
Match.readNeed = readNeed

local function readAilment(rec, id)
    local ailments = rec and rec.health and rec.health.body and rec.health.body.wholeBodyAilments
        or (rec and rec.bodyHealth and rec.bodyHealth.wholeBodyAilments) or nil
    if type(ailments) ~= "table" then return 0 end
    local e = ailments[id]
    if type(e) == "table" then return tonumber(e.severity) or (e.active == true and 1 or 0) end
    return tonumber(e) or 0
end

function Match.detectShareableNeed(rec)
    local hunger = readNeed(rec, "hunger")
    local thirst = readNeed(rec, "thirst")
    local starv = readAilment(rec, "starvation")
    local dehyd = readAilment(rec, "dehydration")
    local health = type(rec.health) == "table" and rec.health or {}
    local bleeding = health.bleeding == true or (tonumber(health.bleedingRate) or 0) > 0

    local best = nil
    local function consider(kind, intensity, score)
        if not intensity then return end
        if not best or score > best.score then
            best = { kind = kind, intensity = intensity, score = score }
        end
    end
    if bleeding then
        local rate = tonumber(health.bleedingRate) or 0.5
        consider("bleed", rate >= 0.65 and "critical" or "medium", rate >= 0.65 and 4.0 or 2.8)
    end
    if thirst >= 0.55 or dehyd >= 0.01 then
        local tier = (thirst >= 0.84 or dehyd >= 0.01) and "critical" or "medium"
        consider("drink", tier, (tier == "critical" and 3.6 or 2.4) + thirst)
    end
    if hunger >= 0.45 or starv >= 0.01 then
        local tier = (hunger >= 0.70 or starv >= 0.01) and "critical" or "medium"
        consider("eat", tier, (tier == "critical" and 3.5 or 2.3) + hunger)
    end
    return best
end

local function inventoryItems(rec)
    if type(rec) ~= "table" then return {} end
    local inv = type(rec.inventory) == "table" and rec.inventory or nil
    if not inv and PNC and PNC.Inventory and type(PNC.Inventory.EnsureRecordInventory) == "function" then
        inv = PNC.Inventory.EnsureRecordInventory(rec, { reconcileWaterContainer = false })
    end
    if type(inv) ~= "table" then return {} end
    local list = type(inv.items) == "table" and inv.items or inv
    local out = {}
    for key, item in pairs(list) do
        if type(item) == "table" then
            out[#out + 1] = {
                item = item,
                itemID = item.id or item.itemID or (type(key) == "string" and key or nil),
                mapKey = key,
            }
        end
    end
    return out
end

local function itemMatchesNeed(item, needKind)
    if type(item) ~= "table" then return false end
    local ft = tostring(item.type or item.fullType or item.itemType or "")
    local lo = string.lower(ft)
    local util = PNC and PNC.ItemUtility
    if util and type(util.Supports) == "function" then
        if needKind == "eat" and util.Supports(item, "food.access") == true then return true end
        if needKind == "drink" and util.Supports(item, "survival.drink.inventory") == true then return true end
        if needKind == "bleed" and (util.Supports(item, "medical.bandage") == true or util.Supports(item, "firstaid.bandage") == true) then
            return true
        end
    end
    if needKind == "eat" then
        if item.isFood == true or (tonumber(item.hungerChange) or 0) < 0 then return true end
        return string.find(lo, "food", 1, true) ~= nil
            or string.find(lo, "canned", 1, true) ~= nil
            or string.find(lo, "beans", 1, true) ~= nil
            or string.find(lo, "chips", 1, true) ~= nil
            or string.find(lo, "bread", 1, true) ~= nil
            or string.find(lo, "apple", 1, true) ~= nil
            or string.find(lo, "jerky", 1, true) ~= nil
            or string.find(lo, "ration", 1, true) ~= nil
    elseif needKind == "drink" then
        if item.isWater == true or (tonumber(item.thirstChange) or 0) < 0 then return true end
        return (string.find(lo, "water", 1, true) ~= nil and string.find(lo, "empty", 1, true) == nil)
            or string.find(lo, "soda", 1, true) ~= nil
            or string.find(lo, "pop", 1, true) ~= nil
            or string.find(lo, "juice", 1, true) ~= nil
    elseif needKind == "bleed" then
        return (string.find(lo, "bandage", 1, true) ~= nil or string.find(lo, "rippedsheets", 1, true) ~= nil)
            and string.find(lo, "dirty", 1, true) == nil
    end
    return false
end

function Match.findMatchingItems(rec, needKind)
    local entries = inventoryItems(rec)
    local matches = {}
    for i = 1, #entries do
        if itemMatchesNeed(entries[i].item, needKind) then
            matches[#matches + 1] = entries[i]
        end
    end
    return matches
end

function Match.friendlyItemName(item)
    if type(item) ~= "table" then return "supplies" end
    local name = tostring(item.displayName or item.name or "")
    if name ~= "" then return name end
    local ft = tostring(item.type or item.fullType or "supplies")
    local stripped = string.match(ft, "%.([^%.]+)$") or ft
    stripped = string.gsub(stripped, "(%l)(%u)", "%1 %2")
    return string.lower(stripped)
end

local function getPairRelationship(speaker, addressee)
    if type(speaker) ~= "table" or type(addressee) ~= "table" or addressee.id == nil then
        return nil
    end
    local targetKey = "npc:" .. tostring(addressee.id)
    local relSvc = PNC and PNC.Relationships
    if relSvc and type(relSvc.GetRelationship) == "function" then
        local ok, rel = pcall(relSvc.GetRelationship, speaker, targetKey)
        if ok and type(rel) == "table" then return rel end
    end
    local rels = speaker.social and speaker.social.relationships or speaker.relationships or nil
    if type(rels) == "table" then
        return rels[targetKey] or rels[tostring(addressee.id)]
    end
    return nil
end
Match.getPairRelationship = getPairRelationship

local function isFemaleActor(rec)
    if type(rec) ~= "table" then return false end
    if rec.isFemale == true then return true end
    local g = string.lower(tostring(rec.gender or rec.sex or ""))
    return g == "female" or g == "woman"
end

function Match.ResolveKinshipAddress(speaker, addressee, rel)
    local firstName = tostring((addressee and (addressee.name or addressee.fullName)) or "friend")
    firstName = string.match(firstName, "^(%S+)") or firstName
    rel = rel or getPairRelationship(speaker, addressee)
    local bond = type(rel) == "table" and type(rel.bond) == "table" and rel.bond or nil
    local kind = string.lower(tostring(
        (bond and (bond.kind or bond.role or bond.class))
        or (type(rel) == "table" and (rel.relationshipKind or rel.kinship))
        or ""
    ))
    local addrFemale = isFemaleActor(addressee)

    if kind == "child" or kind == "son" or kind == "daughter" or kind == "offspring" then
        if kind == "son" or (kind ~= "daughter" and not addrFemale and (addressee and (addressee.isFemale == false or string.lower(tostring(addressee.gender or "")) == "male"))) then
            return "son", "parent_to_child"
        elseif kind == "daughter" or addrFemale then
            return "sweetheart", "parent_to_child"
        end
        return "kiddo", "parent_to_child"
    end
    if kind == "parent" or kind == "father" or kind == "mother" or kind == "dad" or kind == "mom" then
        if kind == "mother" or kind == "mom" or (kind ~= "father" and kind ~= "dad" and addrFemale) then
            return "Mom", "child_to_parent"
        end
        return "Dad", "child_to_parent"
    end
    if kind == "spouse" or kind == "partner" or kind == "lover" then
        return "hon", "spouse"
    end
    if kind == "sibling" or kind == "brother" or kind == "sister" then
        if kind == "sister" or (kind ~= "brother" and addrFemale) then
            return "sis", "sibling"
        end
        return "bro", "sibling"
    end
    return firstName, kind ~= "" and kind or "teammate"
end

return Match
