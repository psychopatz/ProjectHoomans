-- Project Hoomans thin adapter over PsychopatzCore VoiceProfileRegistry & SocialBonds.
-- Single source of truth for role, 5-register voiceRegister, socialStyle, and
-- directed bond/kinship terms (delegated to Core SocialBonds / EpistemicReference_KinRoles;
-- duplicate KINSHIP_TERMS retired in E7A). Kahlua2-safe Lua 5.1; <= 180 LOC.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local CoreVPR = PsychopatzCore and PsychopatzCore.ConvoEngine
    and PsychopatzCore.ConvoEngine.VoiceProfileRegistry
    or require "PsychopatzCore/ConvoEngine/VoiceProfileRegistry"
local SocialBonds = PsychopatzCore and PsychopatzCore.Actors
    and PsychopatzCore.Actors.SocialBonds
    or require "PsychopatzCore/Actors/PsychopatzSocialBonds"
local KinRoles = require "PsychopatzCore/ConvoEngine/EpistemicReference_KinRoles"

local Profile = PNC.ConvoEngine.ActorDialogueProfile or {}
PNC.ConvoEngine.ActorDialogueProfile = Profile

Profile.VERSION = 2
Profile.Registry = CoreVPR

local function firstNameOf(rec)
    local full = tostring(rec and (rec.name or rec.displayName) or "hey")
    local first = string.match(full, "^([^%s]+)")
    return (first and first ~= "") and first or full
end

function Profile.ResolveRole(record)
    if type(record) ~= "table" then return "neutral" end
    if record.role and tostring(record.role) ~= "" then return CoreVPR.ResolveRole(record.role) end
    if record.trader == true or type(record.traderProfile) == "table" then return "trader" end
    if record.archetypeID and tostring(record.archetypeID) ~= "" then return CoreVPR.ResolveRole(record.archetypeID) end
    local tc = string.lower(tostring(record.tacticalClass or ""))
    if tc == "hostile" or tc == "raider" or tc == "bandit" or tc == "looter" then return "looter" end
    if string.lower(tostring(record.hostility and record.hostility.mode or "")) == "hostile" then return "looter" end
    if record.ownerOnlineID ~= nil or record.ownerUsername ~= nil
        or (record.orderSpec and string.lower(tostring(record.orderSpec.kind or "")) == "follow")
    then return "companion" end
    local sk = type(record.skills) == "table" and record.skills or nil
    if sk and ((tonumber(sk.FirstAid) or 0) >= 4 or (tonumber(sk.Doctor) or 0) >= 4) then return "medic" end
    if record.colonyID ~= nil or (record.orderSpec and string.lower(tostring(record.orderSpec.kind or "")) == "colony_home") then
        return "colonist"
    end
    local job = string.lower(tostring(record.job or record.activeJob or ""))
    if job == "roamarea" or job == "roam" or job == "scavenge" then return "scavenger" end
    return "neutral"
end

function Profile.ResolveSocialStyle(record)
    if type(record) ~= "table" then return "neutral" end
    local style = record.socialStyle
        or (type(record.social) == "table" and type(record.social.personality) == "table" and record.social.personality.socialStyle)
        or "neutral"
    return string.lower(tostring(style))
end

function Profile.ResolveBond(speaker, addressee)
    local fallbackName = firstNameOf(addressee)
    if type(speaker) ~= "table" or type(addressee) ~= "table" or not speaker.id or not addressee.id then
        return {
            bondClass = "none", bondKind = "", bondTier = "default", bondScore = 15,
            bondVocative = fallbackName, bondNoun = fallbackName,
            approval = 0, trust = 0, relState = "",
        }
    end
    local rels = PNC.Relationships
    local rawTargetKey = addressee.targetKey or addressee.entityKey
    local key = rawTargetKey or (
        addressee.isPlayer == true and ("player:" .. tostring(addressee.id))
        or ("npc:" .. tostring(addressee.id))
    )
    local row = nil
    if rels and type(rels.Get) == "function" then
        row = rels.Get(speaker.id, key) or rels.Get(speaker.id, tostring(addressee.id))
    end
    if type(row) ~= "table" and type(speaker.social) == "table"
        and type(speaker.social.relationships) == "table"
    then
        row = speaker.social.relationships[key] or speaker.social.relationships[tostring(addressee.id)]
    end

    local bond = type(row) == "table" and type(row.bond) == "table" and row.bond or nil
    local desc = (SocialBonds and type(SocialBonds.Describe) == "function")
        and SocialBonds.Describe(bond, addressee, row) or nil
    local bondClass = (desc and desc.bondClass) or (bond and string.lower(tostring(bond.class or "none"))) or "none"
    local bondKind = (desc and desc.bondKind) or (bond and string.lower(tostring(bond.kind or ""))) or ""
    local relState = type(row) == "table" and string.lower(tostring(row.state or row.category or "")) or ""
    local approval = type(row) == "table" and (tonumber(row.approval) or 0) or 0
    local trust = type(row) == "table" and (tonumber(row.trust) or 0) or 0

    if bondClass == "" or bondClass == "none" then
        if relState == "family" or relState == "lover" or relState == "friend" then bondClass = relState end
    end

    local tier, score = "default", 15
    if bondClass == "family" then tier, score = "family", 100
    elseif bondClass == "lover" then tier, score = "lover", 95
    elseif bondClass == "enmity" then tier, score = "enmity", 85
    elseif bondClass == "friend" or approval >= 35 then tier, score = "friend", 75
    else
        local fS = speaker.affiliation and speaker.affiliation.factionID or speaker.factionID
        local fA = addressee.affiliation and addressee.affiliation.factionID or addressee.factionID
        if (fS and fA and tostring(fS) == tostring(fA))
            or (speaker.ownerOnlineID ~= nil and speaker.ownerOnlineID == addressee.ownerOnlineID)
        then tier, score = "squad", 45 end
    end

    local vocative = (desc and desc.vocative and desc.vocative ~= "" and desc.vocative) or fallbackName
    local noun = (desc and desc.kinNoun and desc.kinNoun ~= "" and desc.kinNoun) or fallbackName
    local speakerKinRole = (KinRoles and type(KinRoles.ResolveSpeakerKinRole) == "function")
        and KinRoles.ResolveSpeakerKinRole(bond, speaker, { bondKind = bondKind, bondClass = bondClass }) or nil

    return {
        bondClass = bondClass, bondKind = bondKind,
        relBond = desc and desc.relBond or nil,
        isEstranged = desc and desc.isEstranged == true or false,
        bondTier = tier, bondScore = score,
        bondVocative = vocative, bondNoun = noun,
        speakerKinRole = speakerKinRole,
        approval = approval, trust = trust, relState = relState,
    }
end

function Profile.Build(speaker, addressee)
    local role = Profile.ResolveRole(speaker)
    local socialStyle = Profile.ResolveSocialStyle(speaker)
    local bond = Profile.ResolveBond(speaker, addressee)
    local voiceRegister = CoreVPR.ResolveVoiceRegister(role, socialStyle, bond.bondClass)
    return {
        role = role, voiceRegister = voiceRegister, socialStyle = socialStyle,
        bondClass = bond.bondClass, bondKind = bond.bondKind,
        bondTier = bond.bondTier, bondScore = bond.bondScore,
        bondVocative = bond.bondVocative, bondNoun = bond.bondNoun,
        speakerKinRole = bond.speakerKinRole,
    }
end

return Profile
