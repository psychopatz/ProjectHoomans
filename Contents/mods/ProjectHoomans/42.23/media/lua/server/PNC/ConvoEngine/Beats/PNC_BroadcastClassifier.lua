-- Thin Project Hoomans delegate over PsychopatzCore.BroadcastDigest (E7A).
-- Core owns channel/show/theme classification, Knox place extraction, and the
-- 3 vanilla Build 42 hidden radio story arcs (M1A1 numbers, cannibals, pastor).
-- Kahlua2-safe Lua 5.1; <= 65 LOC.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local CoreDigest = require "PsychopatzCore/WorldKnowledge/PsychopatzBroadcastDigest"

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Classifier = PNC.ConvoEngine.BroadcastClassifier or {}
PNC.ConvoEngine.BroadcastClassifier = Classifier

Classifier.VERSION = 2

local function coreRuleID(id)
    local clean = tostring(id or "")
    if clean == "" then return "" end
    if string.sub(clean, 1, 4) == "pnc." then return clean end
    return "pnc." .. clean
end

function Classifier.RegisterRule(id, fn, priority)
    local key = coreRuleID(id)
    if key == "" or type(fn) ~= "function" then return false end
    return CoreDigest.RegisterClassifier(key, fn, tonumber(priority) or 35)
end

function Classifier.UnregisterRule(id)
    local key = coreRuleID(id)
    if key == "" then return false end
    return CoreDigest.UnregisterClassifier(key)
end

function Classifier.Classify(guid, codes, line, device, opts)
    return CoreDigest.Classify(guid, codes, line, device, opts)
end

function Classifier.QueryAiredBroadcasts()
    return CoreDigest.QueryAiredBroadcasts()
end

function Classifier.HasBroadcastAired(freqOrTheme)
    return CoreDigest.HasBroadcastAired(freqOrTheme)
end

return Classifier
