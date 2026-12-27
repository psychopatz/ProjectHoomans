-- Single semantic-turn submission orchestration.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}
local Input = PNC.ConvoEngine.DialogueInput
local Internal = Input.Internal

require "PNC/ConvoEngine/Dialogue/Input_Lifecycle_Submission_Single_Preflight"
require "PNC/ConvoEngine/Dialogue/Input_Lifecycle_Submission_Single_Interpretation"
require "PNC/ConvoEngine/Dialogue/Input_Lifecycle_Submission_Single_Commit"

local function tryDispatchPresentedChoiceFromInput(view, prepared)
    if prepared.semanticFrame ~= nil then return false end
    local session = view and view.session or nil
    if not session or type(session.matchPresentedInput) ~= "function" then
        return false
    end
    local inBranch = type(session.isExclusiveBranchActive) == "function"
        and session:isExclusiveBranchActive() == true
    local matched, matchReason = session:matchPresentedInput(prepared.value)
    if matched ~= nil then
        if inBranch or matchReason == "presented_text" then
            if type(session.selectChoice) == "function" then
                local ok = session:selectChoice(matched)
                if ok == true then
                    return true, true, inBranch and "branch_choice_matched" or "root_choice_matched"
                end
            end
        end
    end
    if inBranch then
        local activeBranch = type(session.getActiveBranch) == "function"
            and session:getActiveBranch() or nil
        if activeBranch and activeBranch.mandatory == true then
            if type(session.append) == "function" then
                session:append("player", prepared.value)
            end
            return true, true, "mandatory_branch_locked"
        end
    end
    return false
end

function Internal.SubmitSingle(view, value, part)
    local prepared, prepareReason = Internal.PrepareSingleSubmission(
        view, value, part)
    if not prepared then return false, prepareReason end
    if prepared.compoundParts then
        return Internal.SubmitCompound(
            view, prepared.value, prepared.compoundParts, prepared.part)
    end

    local handledBySurface, surfaceOk, surfaceReason =
        tryDispatchPresentedChoiceFromInput(view, prepared)
    if handledBySurface then
        return surfaceOk, surfaceReason
    end

    local interpretation, interpretationReason =
        Internal.InterpretSingleSubmission(view, prepared)
    if not interpretation then return false, interpretationReason end
    return Internal.CommitSingleSubmission(view, prepared, interpretation)
end

return Input
