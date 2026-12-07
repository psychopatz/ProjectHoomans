-- Interruptible physical social staging for InteractionScene turns.
-- RoamArea / idle / camp NPCs pause briefly and face each other during a
-- conversation; FollowOwner companions keep walking while talking.
-- Kahlua2-safe Lua 5.1.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not (PsychopatzCore.RuntimeRole.HasServerAuthority
        and PsychopatzCore.RuntimeRole.HasServerAuthority()
        or PsychopatzCore.RuntimeRole.AllowsServerCode
        and PsychopatzCore.RuntimeRole.AllowsServerCode())
then return end

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Staging = PNC.ConvoEngine.InteractionSceneStaging or {}
PNC.ConvoEngine.InteractionSceneStaging = Staging

Staging.VERSION = 1
Staging.MIN_HOLD_MS = 2200
Staging.MAX_HOLD_MS = 6000

local function resolveBody(record)
    if type(record) ~= "table" then return nil end
    if record.body then return record.body end
    local reg = PNC.Registry
    if reg and type(reg.GetBody) == "function" and record.id then
        local ok, body = pcall(reg.GetBody, record.id)
        if ok and body then return body end
    end
    return nil
end

local function isCalm(record, now)
    if type(record) ~= "table" or record.alive == false then return false end
    local rt = type(record.runtime) == "table" and record.runtime or nil
    if rt then
        if rt.combatTarget ~= nil
            or rt.attackAction ~= nil
            or rt.medicalCare ~= nil
            or rt.treatment ~= nil
            or now < (tonumber(rt.inCombatUntil) or 0)
        then
            return false
        end
    end
    return true
end

-- Only RoamArea / idle / camp NPCs stop to face each other.
-- FollowOwner companions and active work/combat actors keep moving.
function Staging.CanHoldMovement(record, now)
    if not isCalm(record, now) then return false end
    local job = tostring(record.job or (record.orderSpec and record.orderSpec.kind) or "")
    local jLow = string.lower(job)
    if jLow == "followowner" or jLow == "follow" or jLow == "combat" or jLow == "attack" then
        return false
    end
    local rt = type(record.runtime) == "table" and record.runtime or nil
    if rt and rt.playerOrder ~= nil then
        return false
    end
    if jLow == "" or jLow == "idle" or jLow == "roamarea" or jLow == "roam"
        or jLow == "camp" or jLow == "colony_home"
        or (rt and (rt.roamAmbient ~= nil or rt.roamingSeat ~= nil or rt.facilityActivity ~= nil))
    then
        return true
    end
    return false
end

local function faceTarget(record, target)
    if type(record) ~= "table" or type(target) ~= "table" then return false end
    local tx, ty = tonumber(target.x), tonumber(target.y)
    if not tx or not ty then return false end
    local body = resolveBody(record)
    if body and type(body.faceLocation) == "function" then
        pcall(body.faceLocation, body, tx, ty)
        return true
    end
    return false
end

function Staging.StageTurn(speakerRec, addresseeRec, holdMs, now)
    now = tonumber(now) or (PNC.Core and type(PNC.Core.Now) == "function" and tonumber(PNC.Core.Now()) or 0)
    holdMs = math.max(Staging.MIN_HOLD_MS, math.min(Staging.MAX_HOLD_MS, tonumber(holdMs) or 3200))
    local staged = false
    if Staging.CanHoldMovement(speakerRec, now) then
        speakerRec.runtime = type(speakerRec.runtime) == "table" and speakerRec.runtime or {}
        speakerRec.runtime.socialHoldUntil = now + holdMs
        faceTarget(speakerRec, addresseeRec)
        staged = true
    end
    if Staging.CanHoldMovement(addresseeRec, now) then
        addresseeRec.runtime = type(addresseeRec.runtime) == "table" and addresseeRec.runtime or {}
        addresseeRec.runtime.socialHoldUntil = now + holdMs
        faceTarget(addresseeRec, speakerRec)
        staged = true
    end
    return staged
end

function Staging.ReleaseActor(record)
    if type(record) == "table" and type(record.runtime) == "table" then
        record.runtime.socialHoldUntil = nil
    end
end

function Staging.ReleaseScene(scene)
    if type(scene) ~= "table" or type(scene.participants) ~= "table" then return end
    for _, row in pairs(scene.participants) do
        if type(row) == "table" and type(row.actor) == "table" then
            Staging.ReleaseActor(row.actor)
        end
    end
end

return Staging
