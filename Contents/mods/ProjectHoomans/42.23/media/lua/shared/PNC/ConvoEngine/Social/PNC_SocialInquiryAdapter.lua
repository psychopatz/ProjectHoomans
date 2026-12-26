-- Thin ProjectHoomans adapter for PsychopatzCore.SocialInquiry.
-- Supplies community/settlement/squad/companion peer rosters and location labels
-- without duplicating any gate, personality, or knowledge-sync logic.
-- Kahlua2-safe Lua 5.1.

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Adapter = PNC.ConvoEngine.SocialInquiryAdapter or {}
PNC.ConvoEngine.SocialInquiryAdapter = Adapter

local function getSocialInquiry()
    local mod = PsychopatzCore and PsychopatzCore.SocialInquiry or nil
    if type(mod) == "table" then return mod end
    local ok, loaded = pcall(require, "PsychopatzCore/Actors/PsychopatzSocialInquiry")
    return (ok and type(loaded) == "table") and loaded or nil
end

local function extractID(rec)
    if type(rec) ~= "table" then return "" end
    return tostring(rec.actorId or rec.actorID or rec.npcID or rec.id or "")
end

local function resolveRegistryNPCs()
    local reg = PNC and PNC.Registry or nil
    if type(reg) ~= "table" then return nil end
    if type(reg.GetAll) == "function" then
        local ok, all = pcall(reg.GetAll)
        if ok and type(all) == "table" then return all end
    end
    if type(reg.npcs) == "table" then return reg.npcs end
    if type(reg.records) == "table" then return reg.records end
    return nil
end

function Adapter.ResolveContext(speakerActor)
    if type(speakerActor) ~= "table" then return nil end
    local speakerID = extractID(speakerActor)
    if speakerID == "" then return nil end

    local allNPCs = resolveRegistryNPCs()
    if type(allNPCs) ~= "table" then return nil end

    local speakerRec = allNPCs[speakerID] or speakerActor
    local commID = speakerRec.communityID or speakerRec.settlementID or speakerRec.groupID
    local squadID = speakerRec.squadID
    local facID = speakerRec.factionID
        or (type(speakerRec.identity) == "table" and speakerRec.identity.factionID)
    local isCompanion = speakerRec.isCompanion == true or speakerRec.role == "companion"

    local peers = {}
    local locationByActorID = {}

    for id, rec in pairs(allNPCs) do
        if type(rec) == "table" then
            local aid = extractID(rec)
            if aid == "" then aid = tostring(id) end
            if aid ~= "" and aid ~= speakerID and rec.isDead ~= true and rec.dead ~= true then
                local rComm = rec.communityID or rec.settlementID or rec.groupID
                local rSquad = rec.squadID
                local rFac = rec.factionID or (type(rec.identity) == "table" and rec.identity.factionID)
                local rComp = rec.isCompanion == true or rec.role == "companion"
                local matched = (squadID and squadID ~= "" and rSquad == squadID)
                    or (commID and commID ~= "" and rComm == commID)
                    or (isCompanion and rComp)
                    or (facID and facID ~= "" and rFac == facID)
                if matched then
                    peers[#peers + 1] = rec
                    local loc = rec.settlementName or rec.locationLabel or rec.zoneName
                    if type(loc) == "string" and loc ~= "" then
                        locationByActorID[aid] = loc
                    end
                end
            end
        end
    end

    if #peers == 0 then return nil end
    return {
        peers = peers,
        locationByActorID = locationByActorID,
    }
end

function Adapter.Register()
    local Inquiry = getSocialInquiry()
    if not Inquiry or type(Inquiry.RegisterContextProvider) ~= "function" then
        return false
    end
    return Inquiry.RegisterContextProvider("ProjectHoomans", Adapter.ResolveContext)
end

Adapter.Register()

return Adapter
