-- Durable social-history bond transitions on the existing directed record.

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end

PNC = PNC or {}
PNC.Relationships = PNC.Relationships or {}
PNC.Relationships.Internal = PNC.Relationships.Internal or {}

local Relationships = PNC.Relationships
local Internal = Relationships.Internal
local Types = PNC.RelationshipTypes
local Constants = PNC.RelationshipConstants
local Core = PNC.Core
local EntityRef = PNC.EntityRef
local SocialBonds = PsychopatzCore and PsychopatzCore.Actors and PsychopatzCore.Actors.SocialBonds
if not SocialBonds then
    local okB, modB = pcall(require, "PsychopatzCore/Actors/PsychopatzSocialBonds")
    if okB and type(modB) == "table" then SocialBonds = modB end
end

local function now(worldAgeHours)
    return math.max(0, tonumber(worldAgeHours)
        or Core and Core.Now and Core.Now() or 0)
end

local function friendshipEventID(record, targetKey, revision)
    return "social:friendship_established:"
        .. tostring(record and record.id or "npc") .. ":"
        .. tostring(targetKey or "target") .. ":"
        .. tostring(revision or 0)
end

local function meetsFriendGate(relationship)
    local state = tostring(relationship.state or Constants.STATE_UNKNOWN)
    return tonumber(relationship.approval) >= Constants.FRIEND_BOND_APPROVAL_ENTER
        and tonumber(relationship.respect) >= Constants.FRIEND_BOND_RESPECT_ENTER
        and tonumber(relationship.familiarity) >= Constants.FRIEND_BOND_FAMILIARITY_ENTER
        and state ~= Constants.STATE_RIVAL
        and state ~= Constants.STATE_ENEMY
end

---Player-bubble-gated overheard milestone scene (zero cost for off-screen NPCs).
function Internal.EmitOverheardMilestoneScene(recA, recB, milestoneKind)
    if type(recA) ~= "table" or type(recB) ~= "table"
        or recA.alive == false or recB.alive == false
    then
        return false, "participants_unavailable"
    end
    local ax, ay = tonumber(recA.x), tonumber(recA.y)
    if not ax or not ay then return false, "position_missing" end
    local beats = PNC.ConvoEngine and PNC.ConvoEngine.DialogueBeats or nil
    if beats and type(beats.IsNearAnyPlayer) == "function"
        and not beats.IsNearAnyPlayer(ax, ay, 22)
    then
        return false, "not_near_player"
    end
    local sessionSvc = PNC.ConvoEngine and PNC.ConvoEngine.ConvoSessionService or nil
    if not sessionSvc or type(sessionSvc.StartCircle) ~= "function" then
        return false, "session_service_unavailable"
    end
    local stories = PsychopatzCore and PsychopatzCore.ConvoEngine
        and PsychopatzCore.ConvoEngine.DialogueStories or nil
    local storyID = "core.social.bond_checkin"
    if not stories or type(stories.Get) ~= "function" or not stories.Get(storyID) then
        return false, "milestone_story_unavailable"
    end
    local rel = nil
    if type(Relationships.Get) == "function" then
        rel = Relationships.Get(recA.id, "npc:" .. tostring(recB.id))
    end
    local ctx, tokens = nil, nil
    if SocialBonds and type(SocialBonds.BuildDialogueContext) == "function" then
        ctx, tokens = SocialBonds.BuildDialogueContext({
            actorID = recA.id,
            actor = recA,
            listener = recB,
            relationship = rel,
            bond = rel and rel.bond or nil,
            channel = "in_person",
        })
    end
    local ok, sid = pcall(sessionSvc.StartCircle, {
        id = "milestone:" .. tostring(milestoneKind or "bond") .. ":" .. tostring(recA.id) .. ":" .. tostring(recB.id),
        storyID = storyID,
        topic = tostring(milestoneKind or "bond_milestone"),
        subject = "WELLBEING",
        urgent = true,
        maxTurns = 2,
        participants = { recA, recB },
        context = ctx,
        tokens = tokens,
        now = Core and Core.Now and Core.Now() or 0,
    })
    return ok and sid ~= false, sid
end

function Internal.EvaluateDurableBond(record, targetKey, worldAgeHours)
    local relationship
    local social
    local bond
    local memory
    local eventID
    local at
    if not record or not targetKey or not Internal.isAuthority()
        or not Internal.getRelationship or not Internal.commit
    then
        return false, "not_authority"
    end
    relationship = Internal.getRelationship(record, targetKey)
    if not relationship then return false, "relationship_not_found" end
    local rawBondClass = type(relationship.bond) == "table"
        and tostring(relationship.bond.class or "none") or "none"
    if rawBondClass ~= "none" and Types.NormalizeBond(relationship.bond).class ~= "none" then
        return false, "bond_already_established"
    end
    if not meetsFriendGate(relationship) then
        return false, "friend_gate_not_met"
    end
    relationship = Types.NormalizeRelationship(relationship, targetKey)
    bond = Types.NormalizeBond(relationship.bond)
    if bond.class ~= "none" then return false, "bond_already_established" end
    if not meetsFriendGate(relationship) then
        return false, "friend_gate_not_met"
    end
    at = now(worldAgeHours)
    eventID = friendshipEventID(record, targetKey, relationship.revision + 1)
    social = Types.NormalizeSocialState(
        record.social, record.identitySeed, record.archetypeID
    )
    if Internal.hasRecentEvent(social, eventID) then
        return false, "already_recorded"
    end
    memory = Types.NewMemory({
        id = eventID,
        type = "friendship_established",
        aboutKey = targetKey,
        createdAt = at,
        lastEvaluatedAt = at,
        approvalEffect = 0,
        respectEffect = 0,
        moraleEffect = 0,
        strength = 1,
        decayPerDay = 0,
        permanent = true,
        shareable = true,
        knowledgeSource = Constants.KNOWLEDGE_EXPERIENCED,
        tags = { social_history = true, friendship_established = true },
    })
    if not memory then return false, "friendship_memory_invalid" end
    relationship.bond = {
        schemaVersion = Constants.DURABLE_BOND_SCHEMA_VERSION,
        class = "friend",
        kind = "friend",
        establishedAt = at,
        source = "relationship_milestone",
    }
    relationship.memories[#relationship.memories + 1] = memory
    while #relationship.memories > Constants.MEMORY_LIMIT do
        table.remove(relationship.memories, 1)
    end
    Internal.appendRecentEvent(social, eventID)
    social.relationships[targetKey] = relationship
    Internal.commit(
        record,
        social,
        targetKey,
        relationship,
        true,
        at,
        { kind = "friendship_established", eventID = eventID, memoryID = eventID }
    )
    if EntityRef and type(EntityRef.IsNPC) == "function" and EntityRef.IsNPC(targetKey) then
        local otherID = string.match(tostring(targetKey), "^npc:(.+)$")
        local otherRec = otherID and PNC.Registry and PNC.Registry.Get and PNC.Registry.Get(otherID) or nil
        if otherRec then
            pcall(Internal.EmitOverheardMilestoneScene, record, otherRec, "friendship_established")
        end
    end
    return true, "friendship_established", Types.NormalizeRelationship(
        record.social.relationships[targetKey], targetKey
    )
end

function Relationships.SetDurableBond(
    observerNPCID, targetKey, bondSpec, worldAgeHours, source
)
    local record
    local reason
    local social
    local socialChanged
    local relationship
    local desired
    if not Internal.isAuthority() then return false, "not_authority" end
    record, reason = Internal.resolveObserver(observerNPCID)
    if not record then return false, reason end
    targetKey, reason = Internal.validateTarget(targetKey)
    if not targetKey then return false, reason end
    desired = Types.NormalizeBond(bondSpec)
    if desired.class == "none" then return false, "invalid_bond" end
    social, socialChanged = Internal.prepareSocial(record)
    relationship = Internal.getRelationship(record, targetKey)
    relationship = relationship
        and Types.NormalizeRelationship(relationship, targetKey)
        or Types.NewRelationship(targetKey)
    if not relationship then return false, "relationship_unavailable" end
    if relationship.bond.class ~= "none" then
        if SocialBonds and type(SocialBonds.CanTransition) == "function" then
            local canMove, transitionReason = SocialBonds.CanTransition(relationship.bond, desired)
            if not canMove then
                return false, transitionReason or "bond_already_established"
            end
        else
            return false, "bond_already_established"
        end
    end
    desired.establishedAt = now(worldAgeHours)
    desired.source = source or desired.source or "authored_relationship"
    relationship.bond = desired
    relationship.knowsName = true
    social.relationships[targetKey] = relationship
    Internal.commit(
        record,
        social,
        targetKey,
        relationship,
        true,
        desired.establishedAt,
        { kind = "durable_bond_seeded", bondClass = desired.class, bondKind = desired.kind }
    )
    return true, "bond_seeded", Types.NormalizeRelationship(
        record.social.relationships[targetKey], targetKey
    )
end

function Relationships.GetDurableBond(observerNPCID, targetKey)
    local relationship, reason = Relationships.Get(observerNPCID, targetKey)
    if not relationship then return nil, reason end
    return Types.NormalizeBond(relationship.bond)
end

local function isFemaleRecord(rec)
    if type(rec) ~= "table" then return false end
    if type(rec.isFemale) == "boolean" then return rec.isFemale end
    if type(rec.identity) == "table" then
        if type(rec.identity.isFemale) == "boolean" then return rec.identity.isFemale end
        if string.lower(tostring(rec.identity.gender or "")) == "female" then return true end
    end
    return false
end

local function defaultStandingForBond(bondSpec)
    if SocialBonds and type(SocialBonds.GetDefaultStanding) == "function" then
        return SocialBonds.GetDefaultStanding(bondSpec)
    end
    return { approval = 0, respect = 0, familiarity = 10 }
end

---Seeds a directional reciprocal bond between two NPC records (A -> B gets
---kindAtoB, B -> A automatically receives its gender-aware reciprocal).
function Relationships.SeedReciprocalBond(npcAID, npcBID, kindAtoB, options)
    if not Internal.isAuthority() then return false, "not_authority" end
    if not SocialBonds then return false, "social_bonds_unavailable" end
    local recA, reasonA = Internal.resolveObserver(npcAID)
    if not recA then return false, reasonA or "observer_a_not_found" end
    local recB, reasonB = Internal.resolveObserver(npcBID)
    if not recB then return false, reasonB or "observer_b_not_found" end
    if tostring(recA.id) == tostring(recB.id) then
        return false, "same_actor_forbidden"
    end
    options = type(options) == "table" and options or {}
    local at = now(options.worldAgeHours)
    local source = tostring(options.source or "world_group_seed")
    local specAB = SocialBonds.MakeBondSpec(kindAtoB, at, source)
    if not specAB or specAB.class == "none" then
        return false, "invalid_bond_kind"
    end
    local kindBtoA = options.reciprocalKind
        or SocialBonds.ResolveReciprocal(SocialBonds.EffectiveKind(specAB), isFemaleRecord(recA))
    if not kindBtoA then
        return false, "reciprocal_kind_unavailable"
    end
    local specBA = SocialBonds.MakeBondSpec(kindBtoA, at, source)
    if not specBA or specBA.class == "none" then
        return false, "invalid_reciprocal_bond"
    end
    if options.skipAgeCheck ~= true and specAB.class == "family" then
        local ageOk, ageReason = SocialBonds.ValidateAgeGap(
            specAB.kind,
            recA.age or (recA.identity and recA.identity.age),
            recB.age or (recB.identity and recB.identity.age)
        )
        if not ageOk then return false, ageReason end
    end
    if specAB.class == "family" then
        local fid = options.familyId
            or recA.familyId or (recA.identity and recA.identity.familyId)
            or recB.familyId or (recB.identity and recB.identity.familyId)
            or ("fam:" .. tostring(recA.id) .. ":" .. tostring(recB.id))
        recA.familyId = fid
        recB.familyId = fid
        if type(recA.identity) == "table" then recA.identity.familyId = fid end
        if type(recB.identity) == "table" then recB.identity.familyId = fid end
    end
    local keyA = EntityRef and EntityRef.ForNPC and EntityRef.ForNPC(recA.id)
        or ("npc:" .. tostring(recA.id))
    local keyB = EntityRef and EntityRef.ForNPC and EntityRef.ForNPC(recB.id)
        or ("npc:" .. tostring(recB.id))
    -- Seed durable bonds BEFORE applying high initial baselines so SetInitialBaseline
    -- does not auto-promote the pair to "friend" and block immutable family bonds.
    local okAB, resAB, relAB = Relationships.SetDurableBond(recA.id, keyB, specAB, at, source)
    if not okAB then return false, resAB end
    local okBA, resBA, relBA = Relationships.SetDurableBond(recB.id, keyA, specBA, at, source)
    if not okBA then return false, resBA end
    if options.setBaselines ~= false and type(Relationships.SetInitialBaseline) == "function" then
        local standingAB = type(options.standingAB) == "table"
            and options.standingAB or defaultStandingForBond(specAB)
        local standingBA = type(options.standingBA) == "table"
            and options.standingBA or defaultStandingForBond(specBA)
        Relationships.SetInitialBaseline(recA.id, keyB, standingAB, at)
        Relationships.SetInitialBaseline(recB.id, keyA, standingBA, at)
    end
    return true, "reciprocal_bond_seeded", {
        ab = relAB,
        ba = relBA,
        kindAB = specAB.kind or specAB.class,
        kindBA = specBA.kind or specBA.class,
    }
end

return Relationships
