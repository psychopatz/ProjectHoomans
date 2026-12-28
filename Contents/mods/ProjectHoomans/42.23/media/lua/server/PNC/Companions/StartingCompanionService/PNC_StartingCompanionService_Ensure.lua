if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.StartingCompanions = PNC.StartingCompanions or {}
PNC.StartingCompanionServiceInternal =
    PNC.StartingCompanionServiceInternal or {}

local Starting = PNC.StartingCompanions
local H = PNC.StartingCompanionServiceInternal
local Traits = PNC.StartingCompanionTraits
local Budget = PNC.StartingCompanionBudget
local Identity = PNC.Identity
local Registry = PNC.Registry

local function addPlayerMoneyItems(player, amount)
    amount = math.floor(tonumber(amount) or 0)
    if amount <= 0 or not player then return 0 end
    local inv = player.getInventory and player:getInventory() or nil
    if not inv or type(inv.AddItem) ~= "function" then return 0 end
    local hasBundle = ScriptManager and ScriptManager.instance
        and ScriptManager.instance.FindItem
        and ScriptManager.instance:FindItem("Base.MoneyBundle") ~= nil
    local added = 0
    if hasBundle then
        local bundles = math.floor(amount / 100)
        for _ = 1, bundles do
            inv:AddItem("Base.MoneyBundle")
            added = added + 100
        end
        amount = amount - (bundles * 100)
    end
    for _ = 1, amount do
        inv:AddItem("Base.Money")
        added = added + 1
    end
    return added
end

local function ensurePlayerUnspentCash(player, characterUUID, state, selections, options)
    if state.unspentCashGranted == true then return false end
    local amount = options and tonumber(options.unspentPlayerCash) or nil
    if amount == nil and Budget and type(Budget.EvaluateRoster) == "function" then
        local traitIDs = {}
        for i = 1, #(selections or {}) do traitIDs[i] = selections[i].id end
        local eval = Budget.EvaluateRoster(options and options.blueprints or {}, traitIDs, { player = player })
        amount = tonumber(eval and eval.unspentPlayerCash) or 0
    end
    amount = math.max(0, math.floor(tonumber(amount) or 0))
    state.unspentCashGranted = true
    if amount > 0 then
        addPlayerMoneyItems(player, amount)
        H.UpdateState(characterUUID, state, "starting_companion_unspent_cash")
    end
    return amount > 0
end

function H.DefinitionsForState(state)
    local output = {}
    for index = 1, #Traits.DEFINITIONS do
        local spec = Traits.DEFINITIONS[index]
        if state.grants[spec.id] then output[#output + 1] = spec end
    end
    return output
end

Starting.INTER_COMPANION_BONDS_VERSION = 1

-- Seeds reciprocal inter-companion family/friend bonds (Mom <-> Dad = spouse,
-- Parents <-> Siblings, Siblings <-> Siblings, Player Lover <-> Player Kin).
-- Idempotent so existing saves get repaired cleanly without respawning anyone.
function H.SeedInterCompanionFamilyBonds(player, characterUUID, state, selections, at)
    local rels = PNC and PNC.Relationships or nil
    if not rels or type(rels.SeedReciprocalBond) ~= "function" then
        return false, "relationships_unavailable"
    end
    local byKind = {}
    local records = {}
    local reg = PNC.Registry or Registry
    for i = 1, #(selections or {}) do
        local spec = selections[i]
        local grant = state.grants[spec.id]
        local rec = grant and grant.npcID and reg and type(reg.Get) == "function"
            and reg.Get(grant.npcID) or nil
        if rec and rec.alive ~= false then
            local k = string.lower(tostring(spec.relationshipKind or ""))
            byKind[k] = byKind[k] or {}
            byKind[k][#byKind[k] + 1] = rec
            records[#records + 1] = { rec = rec, kind = k }
        end
    end
    if #records < 2 then
        state.interCompanionBondsVersion = Starting.INTER_COMPANION_BONDS_VERSION
        return false, "insufficient_companions"
    end

    local familyId = "fam:" .. tostring(characterUUID or "local")
    local seeded = 0

    local function seedPair(recA, recB, kindAB, opts)
        if not recA or not recB or tostring(recA.id) == tostring(recB.id) then return end
        local ok = rels.SeedReciprocalBond(recA.id, recB.id, kindAB, opts)
        if ok then seeded = seeded + 1 end
    end

    local moms = byKind.mother or {}
    local dads = byKind.father or {}
    local bros = byKind.brother or {}
    local siss = byKind.sister or {}
    local lovers = byKind.lover or {}

    -- 1. Mom <-> Dad as spouse (class = "lover", kind = "spouse")
    for i = 1, #moms do
        for j = 1, #dads do
            seedPair(moms[i], dads[j], "spouse", {
                worldAgeHours = at,
                source = "starting_companion_family_graph",
                skipAgeCheck = true,
                standingAB = { approval = 90, respect = 80, familiarity = 100 },
                standingBA = { approval = 90, respect = 80, familiarity = 100 },
            })
        end
    end

    -- 2. Parents <-> Siblings (son/daughter <-> mother/father) with shared familyId
    local parents = {}
    for i = 1, #moms do parents[#parents + 1] = { rec = moms[i], kind = "mother" } end
    for i = 1, #dads do parents[#parents + 1] = { rec = dads[i], kind = "father" } end

    local siblings = {}
    for i = 1, #bros do siblings[#siblings + 1] = { rec = bros[i], kind = "brother", childKind = "son" } end
    for i = 1, #siss do siblings[#siblings + 1] = { rec = siss[i], kind = "sister", childKind = "daughter" } end

    for i = 1, #parents do
        for j = 1, #siblings do
            seedPair(parents[i].rec, siblings[j].rec, siblings[j].childKind, {
                worldAgeHours = at,
                source = "starting_companion_family_graph",
                reciprocalKind = parents[i].kind,
                familyId = familyId,
                skipAgeCheck = true,
                standingAB = { approval = 85, respect = 70, familiarity = 100 },
                standingBA = { approval = 85, respect = 75, familiarity = 100 },
            })
        end
    end

    -- 3. Siblings <-> Siblings (brother/sister) with shared familyId
    for i = 1, #siblings - 1 do
        for j = i + 1, #siblings do
            seedPair(siblings[i].rec, siblings[j].rec, siblings[j].kind, {
                worldAgeHours = at,
                source = "starting_companion_family_graph",
                reciprocalKind = siblings[i].kind,
                familyId = familyId,
                skipAgeCheck = true,
                standingAB = { approval = 80, respect = 65, familiarity = 100 },
                standingBA = { approval = 80, respect = 65, familiarity = 100 },
            })
        end
    end

    -- 4. Player lover/spouse <-> player parents & siblings as warm friends
    local kin = {}
    for i = 1, #parents do kin[#kin + 1] = parents[i].rec end
    for i = 1, #siblings do kin[#kin + 1] = siblings[i].rec end
    for i = 1, #lovers do
        for j = 1, #kin do
            seedPair(lovers[i], kin[j], "friend", {
                worldAgeHours = at,
                source = "starting_companion_family_graph",
                skipAgeCheck = true,
                standingAB = { approval = 65, respect = 60, familiarity = 75 },
                standingBA = { approval = 65, respect = 60, familiarity = 75 },
            })
        end
    end

    state.interCompanionBondsVersion = Starting.INTER_COMPANION_BONDS_VERSION
    H.UpdateState(characterUUID, state, "starting_companion_family_bonds")
    return seeded > 0, seeded
end

function Starting.Ensure(player, characterUUID, at, options)
    if not player or not characterUUID then return false, "invalid_player" end
    local now = H.NowMs()
    if (Starting.NextRetryAt[characterUUID] or 0) > now then
        return false, "retry_throttled"
    end
    local character = PNC.PlayerCharacters.GetRegistryRecord(characterUUID)
    if not character then return false, "character_not_found" end
    local state = PNC.PlayerCharacterTypes.NormalizeStartingCompanionState(
        character.startingCompanions
    )
    local selections
    local reason
    if not state.resolved then
        selections, reason = Traits.ResolveSelections(player)
        if not selections then return false, reason or "traits_not_ready" end
        state.resolved = true
        for index = 1, #selections do
            local spec = selections[index]
            state.grants[spec.id] = {
                status = "pending",
                traitID = spec.id,
                relationshipKind = spec.relationshipKind,
                npcID = H.MakeNPCID(characterUUID, spec.id),
                selectedAt = at,
                grantedAt = 0,
                enrichmentVersion = 0,
            }
        end
        local recorded
        recorded, reason = H.UpdateState(
            characterUUID, state, "starting_companion_selection"
        )
        if not recorded then
            Starting.NextRetryAt[characterUUID] =
                now + Starting.RETRY_DELAY_MS
            return false, reason
        end
    else
        selections = H.DefinitionsForState(state)
    end
    if #selections == 0 then
        ensurePlayerUnspentCash(player, characterUUID, state, selections, options)
        return false, "none"
    end

    local needsWork = false
    local coreProvider = PNC.Persistence and PNC.Persistence.CoreProvider or nil
    for index = 1, #selections do
        local grant = state.grants[selections[index].id]
        local existing = grant and grant.npcID
            and Registry.Get(grant.npcID) or nil
        if not existing
            and grant and grant.npcID
            and coreProvider
            and type(coreProvider.IsAliveCoreActor) == "function"
            and type(coreProvider.PromoteCoreActor) == "function"
            and coreProvider.IsAliveCoreActor(grant.npcID, PsychopatzCore)
        then
            existing = coreProvider.PromoteCoreActor(
                grant.npcID,
                PsychopatzCore,
                { reason = "starting_companion_ensure" }
            )
        end
        local retired = not existing
            and grant and grant.status == "granted"
            and grant.npcID
            and coreProvider
            and type(coreProvider.IsRetiredCoreActor) == "function"
            and coreProvider.IsRetiredCoreActor(grant.npcID, PsychopatzCore) == true
        local departed = existing
            and existing.colonistDeparture
            and existing.colonistDeparture.state == "completed"
        if retired or departed then
            -- Permanently dead/retired or departed companions must not be respawned.
        elseif not grant or grant.status ~= "granted"
            or (tonumber(grant.enrichmentVersion) or 0)
                < Starting.ENRICHMENT_VERSION
            or (grant.status == "granted"
                and (not existing
                    or not H.HasCanonicalAssignment(player, existing)))
        then
            needsWork = true
            break
        end
    end
    if not needsWork then
        if (tonumber(state.interCompanionBondsVersion) or 0) < Starting.INTER_COMPANION_BONDS_VERSION then
            H.SeedInterCompanionFamilyBonds(player, characterUUID, state, selections, at)
        end
        ensurePlayerUnspentCash(player, characterUUID, state, selections, options)
        return false, "granted"
    end

    local granted = {}
    local firstFailure
    options = type(options) == "table" and options or {}
    local maxPerCall = tonumber(options.maxPerCall)
    local spawnedThisCall = 0
    local remainingPending = false
    for index = 1, #selections do
        local spec = selections[index]
        local grant = state.grants[spec.id]
        local alreadyGranted = grant and grant.status == "granted"
            and (tonumber(grant.enrichmentVersion) or 0) >= Starting.ENRICHMENT_VERSION
            and grant.npcID and Registry.Get(grant.npcID)
            and H.HasCanonicalAssignment(player, Registry.Get(grant.npcID))
        if alreadyGranted then
            granted[#granted + 1] = grant.npcID
        elseif maxPerCall and maxPerCall > 0 and spawnedThisCall >= maxPerCall then
            remainingPending = true
        else
            local ok
            ok, reason = H.EnsureOne(
                player, character, state, spec, index, at, options
            )
            if ok then
                granted[#granted + 1] = state.grants[spec.id].npcID
                spawnedThisCall = spawnedThisCall + 1
            else
                firstFailure = firstFailure or reason
            end
        end
    end
    if firstFailure then
        Starting.NextRetryAt[characterUUID] = now + Starting.RETRY_DELAY_MS
        return false, firstFailure, { npcIDs = granted }
    end
    if remainingPending then
        Starting.NextRetryAt[characterUUID] = nil
        return false, "staggered_pending", { npcIDs = granted, staggered = true }
    end
    Starting.NextRetryAt[characterUUID] = nil
    H.SeedInterCompanionFamilyBonds(player, characterUUID, state, selections, at)
    ensurePlayerUnspentCash(player, characterUUID, state, selections, options)
    if PNC.Core and PNC.Core.LogInfo then
        PNC.Core.LogInfo("PNC starting companions ready character="
            .. tostring(characterUUID) .. " count=" .. tostring(#granted))
    end
    return true, "granted", { npcIDs = granted }
end

return Starting
