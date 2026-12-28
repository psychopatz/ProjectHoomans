-- Thin ProjectHoomans facade over PsychopatzCore.ConvoEngine.ConversationFloor.
-- Zero duplicated floor scoring, ring buffers, or interjection logic.

local CoreFloor = require "PsychopatzCore/ConvoEngine/ConversationFloor"
local Patience = require "PNC/ConvoEngine/PatienceTracker"

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Floor = PNC.ConvoEngine.GroupFloor or {}
PNC.ConvoEngine.GroupFloor = Floor

Floor.VERSION = CoreFloor.VERSION
Floor.MAX_PARTICIPANTS = CoreFloor.MAX_PARTICIPANTS
Floor.MAX_FLOORS = CoreFloor.MAX_FLOORS
Floor.MAX_HISTORY = CoreFloor.MAX_HISTORY
Floor.MAX_RECENT_SPEAKERS = CoreFloor.MAX_RECENT_SPEAKERS

local function withPHDefaults(opts)
    local out = {}
    if type(opts) == "table" then
        for k, v in pairs(opts) do out[k] = v end
    end
    if out.isRedundantFn == nil then
        out.isRedundantFn = Patience.IsRedundantCommand
    end
    return out
end

function Floor.Get(groupID)
    return CoreFloor.Get(groupID)
end

function Floor.RecordTurn(groupID, turn)
    return CoreFloor.RecordTurn(groupID, turn)
end

function Floor.PickInterjection(groupID, participants, primaryTurn, opts)
    return CoreFloor.PickInterjection(groupID, participants, primaryTurn, withPHDefaults(opts))
end

function Floor.ResolveTurn(groupID, participants, turn, addressing, opts)
    return CoreFloor.ResolveTurn(groupID, participants, turn, addressing, withPHDefaults(opts))
end

function Floor.SelectResponders(groupID, participants, turn, opts)
    return CoreFloor.SelectResponders(groupID, participants, turn, withPHDefaults(opts))
end

function Floor.Reset()
    return CoreFloor.Reset()
end

return Floor
