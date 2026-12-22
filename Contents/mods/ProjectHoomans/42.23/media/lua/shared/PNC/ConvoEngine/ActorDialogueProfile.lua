-- Project Hoomans thin adapter over PsychopatzCore.ConvoEngine.VoiceProfileRegistry.
-- Single source of truth for resolving an NPC's role, 5-register voiceRegister
-- (rough | mercantile | tactical | warm | guarded), socialStyle, and directed
-- bond/kinship terms (Mom, Dad, bro, sis, lover, friend) across all dialogue lanes.
-- Kahlua2-safe Lua 5.1.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local CoreVPR = PsychopatzCore and PsychopatzCore.ConvoEngine
    and PsychopatzCore.ConvoEngine.VoiceProfileRegistry or nil
if not CoreVPR and type(require) == "function" then
    local ok, mod = pcall(require, "PsychopatzCore/ConvoEngine/VoiceProfileRegistry")
    if ok and type(mod) == "table" then
        CoreVPR = mod
    end
end
if not CoreVPR then
    local FALLBACK_REGISTERS = {
        looter = "rough", bandit = "rough", raider = "rough",
        trader = "mercantile", merchant = "mercantile",
        guard = "tactical", scout = "tactical", soldier = "tactical",
        companion = "warm", colonist = "warm", medic = "warm",
    }
    CoreVPR = {
        ResolveRole = function(r)
            local s = string.lower(tostring(r or "neutral"))
            return s ~= "" and s or "neutral"
        end,
        GetVoiceRegister = function(r)
            return FALLBACK_REGISTERS[string.lower(tostring(r or ""))] or "guarded"
        end,
        GetChoiceBias = function() return 0 end,
        GetTopicSeeds = function() return {} end,
    }
end

local Profile = PNC.ConvoEngine.ActorDialogueProfile or {}
PNC.ConvoEngine.ActorDialogueProfile = Profile

Profile.VERSION = 1
Profile.Registry = CoreVPR

local KINSHIP_TERMS = {
    mother        = { vocative = "Mom",     noun = "my mom" },
    mom           = { vocative = "Mom",     noun = "my mom" },
    father        = { vocative = "Dad",     noun = "my dad" },
    dad           = { vocative = "Dad",     noun = "my dad" },
    sister        = { vocative = "sis",     noun = "my sister" },
    brother       = { vocative = "bro",     noun = "my brother" },
    son           = { vocative = "son",     noun = "my son" },
    daughter      = { vocative = nil,       noun = "my daughter" },
    husband       = { vocative = nil,       noun = "my husband" },
    wife          = { vocative = nil,       noun = "my wife" },
    spouse        = { vocative = nil,       noun = "my spouse" },
    partner       = { vocative = nil,       noun = "my partner" },
    lover         = { vocative = nil,       noun = "my love" },
    grandmother   = { vocative = "Grandma", noun = "my grandma" },
    grandma       = { vocative = "Grandma", noun = "my grandma" },
    grandfather   = { vocative = "Grandpa", noun = "my grandpa" },
    grandpa       = { vocative = "Grandpa", noun = "my grandpa" },
    grandson      = { vocative = nil,       noun = "my grandson" },
    granddaughter = { vocative = nil,       noun = "my granddaughter" },
    uncle         = { vocative = nil,       noun = "my uncle" },
    aunt          = { vocative = nil,       noun = "my aunt" },
    cousin        = { vocative = "cuz",     noun = "my cousin" },
    niece         = { vocative = nil,       noun = "my niece" },
    nephew        = { vocative = nil,       noun = "my nephew" },
    sibling       = { vocative = nil,       noun = "my sibling" },
    parent        = { vocative = nil,       noun = "my parent" },
    child         = { vocative = nil,       noun = "my kid" },
}

local function firstNameOf(rec)
    local full = tostring(rec and (rec.name or rec.displayName) or "hey")
    local first = string.match(full, "^([^%s]+)")
    return (first and first ~= "") and first or full
end

function Profile.ResolveRole(record)
    if type(record) ~= "table" then return "neutral" end
    if record.role and tostring(record.role) ~= "" then
        return CoreVPR.ResolveRole(record.role)
    end
    if record.trader == true or type(record.traderProfile) == "table" then
        return "trader"
    end
    if record.archetypeID and tostring(record.archetypeID) ~= "" then
        return CoreVPR.ResolveRole(record.archetypeID)
    end
    local tc = string.lower(tostring(record.tacticalClass or ""))
    if tc == "hostile" or tc == "raider" or tc == "bandit" or tc == "looter" then
        return "looter"
    end
    local hostMode = string.lower(tostring(record.hostility and record.hostility.mode or ""))
    if hostMode == "hostile" then
        return "looter"
    end
    if record.ownerOnlineID ~= nil or record.ownerUsername ~= nil
        or (record.orderSpec and string.lower(tostring(record.orderSpec.kind or "")) == "follow")
    then
        return "companion"
    end
    local sk = type(record.skills) == "table" and record.skills or nil
    if sk and ((tonumber(sk.FirstAid) or 0) >= 4 or (tonumber(sk.Doctor) or 0) >= 4) then
        return "medic"
    end
    if record.colonyID ~= nil or (record.orderSpec and string.lower(tostring(record.orderSpec.kind or "")) == "colony_home") then
        return "colonist"
    end
    local job = string.lower(tostring(record.job or record.activeJob or ""))
    if job == "roamarea" or job == "roam" or job == "scavenge" then
        return "scavenger"
    end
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
            bondClass = "none",
            bondKind = "",
            bondTier = "default",
            bondScore = 15,
            bondVocative = fallbackName,
            bondNoun = fallbackName,
            approval = 0,
            trust = 0,
            relState = "",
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

    local SocialBonds = PsychopatzCore and PsychopatzCore.Actors and PsychopatzCore.Actors.SocialBonds
    local bond = type(row) == "table" and type(row.bond) == "table" and row.bond or nil
    local desc = (SocialBonds and type(SocialBonds.Describe) == "function")
        and SocialBonds.Describe(bond, addressee, row) or nil
    local bondClass = (desc and desc.bondClass) or (bond and string.lower(tostring(bond.class or "none"))) or "none"
    local bondKind = (desc and desc.bondKind) or (bond and string.lower(tostring(bond.kind or ""))) or ""
    local relState = type(row) == "table" and string.lower(tostring(row.state or row.category or "")) or ""
    local approval = type(row) == "table" and (tonumber(row.approval) or 0) or 0
    local trust = type(row) == "table" and (tonumber(row.trust) or 0) or 0

    if bondClass == "" or bondClass == "none" then
        if relState == "family" or relState == "lover" or relState == "friend" then
            bondClass = relState
        end
    end

    local tier, score = "default", 15
    if bondClass == "family" then
        tier, score = "family", 100
    elseif bondClass == "lover" then
        tier, score = "lover", 95
    elseif bondClass == "enmity" then
        tier, score = "enmity", 85
    elseif bondClass == "friend" or approval >= 35 then
        tier, score = "friend", 75
    else
        local fS = speaker.affiliation and speaker.affiliation.factionID or speaker.factionID
        local fA = addressee.affiliation and addressee.affiliation.factionID or addressee.factionID
        if (fS and fA and tostring(fS) == tostring(fA))
            or (speaker.ownerOnlineID ~= nil and speaker.ownerOnlineID == addressee.ownerOnlineID)
        then
            tier, score = "squad", 45
        end
    end

    local vocative = (desc and desc.vocative) or fallbackName
    local noun = (desc and desc.kinNoun) or fallbackName
    if not desc then
        local kin = KINSHIP_TERMS[bondKind]
        if kin then
            vocative = kin.vocative or fallbackName
            noun = kin.noun or fallbackName
        elseif bondClass == "lover" then
            vocative = fallbackName
            noun = "the one I love"
        elseif bondClass == "friend" then
            vocative = fallbackName
            noun = "my friend"
        end
    end

    return {
        bondClass = bondClass,
        bondKind = bondKind,
        relBond = desc and desc.relBond or nil,
        isEstranged = desc and desc.isEstranged == true or false,
        bondTier = tier,
        bondScore = score,
        bondVocative = vocative,
        bondNoun = noun,
        approval = approval,
        trust = trust,
        relState = relState,
    }
end

function Profile.Build(speaker, addressee)
    local role = Profile.ResolveRole(speaker)
    local socialStyle = Profile.ResolveSocialStyle(speaker)
    local bond = Profile.ResolveBond(speaker, addressee)
    local voiceRegister = CoreVPR.ResolveVoiceRegister(role, socialStyle, bond.bondClass)
    return {
        role = role,
        voiceRegister = voiceRegister,
        socialStyle = socialStyle,
        bondClass = bond.bondClass,
        bondKind = bond.bondKind,
        bondTier = bond.bondTier,
        bondScore = bond.bondScore,
        bondVocative = bond.bondVocative,
        bondNoun = bond.bondNoun,
    }
end

return Profile
