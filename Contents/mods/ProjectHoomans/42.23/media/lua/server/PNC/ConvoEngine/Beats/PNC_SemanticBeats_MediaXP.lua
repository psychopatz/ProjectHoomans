-- Companion Media XP awards for Life & Living / skill VHS broadcasts (E7A).
-- Cohesive <= 150 LOC Boy-Scout slice extracted from PNC_SemanticBeats_Television.lua.
-- Uses PC_RingCache for seenMediaLines dedup and caller-owned outBuffer for SpatialIndex.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local RingCache = require "PsychopatzCore/Collections/PC_RingCache"

local MediaXP = {}

local MEDIA_CODE_TO_SKILL = {
    CRP = "Carpentry", COO = "Cooking", FRM = "Agriculture", DOC = "FirstAid",
    ELC = "Electrical", MTL = "Welding", FKN = "Knapping", CRV = "Carving",
    AIM = "Aiming", REL = "Reloading", FIS = "Fishing", TAI = "Tailoring",
    MEC = "Mechanics", SPR = "Sprinting", LFT = "Lightfooted", NIM = "Nimble",
    SNE = "Sneaking", BAA = "Axe", BUA = "LongBlunt", SPE = "Spear",
    SBU = "ShortBlunt", LBA = "LongBlade", SBA = "ShortBlade", MAS = "Masonry",
    POT = "Pottery", BLA = "Blacksmithing", GLA = "Glassmaking",
    HUS = "AnimalCare", BUT = "Butchering",
}
local MEDIA_XP_RANGE = 5
local MEDIA_XP_PER_POINT = 50
local MAX_SEEN_MEDIA_GUIDS = 128
local _xpNearbyScratch = {}

local function parseMediaSkillAwards(codes)
    if type(codes) ~= "string" or codes == "" then return nil end
    local awards = nil
    for token in string.gmatch(codes, "([^,]+)") do
        if #token > 4 then
            local skillID = MEDIA_CODE_TO_SKILL[string.sub(token, 1, 3)]
            if skillID and string.sub(token, 4, 4) == "+" then
                local amt = tonumber(string.sub(token, 5))
                if amt and amt > 0 then
                    awards = awards or {}
                    awards[#awards + 1] = { skillID = skillID, amount = amt * MEDIA_XP_PER_POINT }
                end
            end
        end
    end
    return awards
end

local function hasSeenMediaLine(rec, guid)
    if not guid or guid == "" then return false end
    local rt = type(rec.runtime) == "table" and rec.runtime or nil
    local cache = rt and rt._seenMediaCache or nil
    if cache and type(cache.Has) == "function" then return cache:Has(guid) end
    return type(rt and rt.seenMediaLines) == "table" and rt.seenMediaLines[guid] == true
end

local function markSeenMediaLine(rec, guid)
    if not guid or guid == "" then return end
    rec.runtime = type(rec.runtime) == "table" and rec.runtime or {}
    local cache = rec.runtime._seenMediaCache
    if not cache then
        cache = RingCache.NewMap(MAX_SEEN_MEDIA_GUIDS)
        rec.runtime._seenMediaCache = cache
        rec.runtime.seenMediaLines = cache.map
    end
    cache:Put(guid, true)
end

function MediaXP.attach(Beats, Classifier)
    function Beats.AwardNearbyCompanionMediaXP(guid, codes, nx, ny, nz, device, line)
        local skills = PNC and PNC.Skills or nil
        local sp = PNC and PNC.SpatialIndex or nil
        if not skills or type(skills.AddXP) ~= "function"
            or not sp or type(sp.QueryNPCs) ~= "function"
        then
            return 0
        end
        local awards = parseMediaSkillAwards(codes)
        if not awards or #awards == 0 then return 0 end

        local cutoff = 10
        if SandboxVars and tonumber(SandboxVars.LevelForMediaXPCutoff) then
            cutoff = tonumber(SandboxVars.LevelForMediaXPCutoff)
        end
        local info = Classifier and type(Classifier.Classify) == "function"
            and Classifier.Classify(guid, codes, line, device) or nil
        local showName = (info and info.showName) or "Life and Living"
        local floorZ = math.floor(tonumber(nz) or 0)
        local nearby = sp.QueryNPCs(nx, ny, MEDIA_XP_RANGE, _xpNearbyScratch) or _xpNearbyScratch
        local rewarded = 0
        local cleanGuid = (type(guid) == "string" and guid ~= "") and guid or nil

        for i = 1, #nearby do
            local rec = nearby[i]
            if type(rec) == "table" and rec.alive ~= false
                and math.floor(tonumber(rec.z) or 0) == floorZ
                and math.abs((tonumber(rec.x) or 0) - nx) <= MEDIA_XP_RANGE
                and math.abs((tonumber(rec.y) or 0) - ny) <= MEDIA_XP_RANGE
                and (type(skills.CanLearn) ~= "function" or skills.CanLearn(rec) == true)
                and not hasSeenMediaLine(rec, cleanGuid)
            then
                local anyForRec = false
                for j = 1, #awards do
                    local a = awards[j]
                    local curLvl = type(skills.GetLevel) == "function"
                        and (tonumber(skills.GetLevel(rec, a.skillID)) or 0) or 0
                    if curLvl < cutoff then
                        if skills.AddXP(rec, a.skillID, a.amount, {
                            source = "tv_broadcast", showName = showName,
                        }) then
                            anyForRec = true
                        end
                    end
                end
                if anyForRec then
                    markSeenMediaLine(rec, cleanGuid)
                    rewarded = rewarded + 1
                end
            end
        end
        return rewarded
    end
end

return MediaXP
