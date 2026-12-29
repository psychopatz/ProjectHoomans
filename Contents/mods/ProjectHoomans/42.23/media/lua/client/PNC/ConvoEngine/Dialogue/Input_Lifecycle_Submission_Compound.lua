-- Compound semantic-turn submission and atomic BehaviorScript routing.
-- Chained executable action clauses (2+ action clauses) route as ONE atomic
-- BEHAVIOR_SCRIPT plan instead of overwriting the active order in a loop.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}
local Input = PNC.ConvoEngine.DialogueInput
local Internal = Input.Internal

local ACTION_INTENTS = {
    REQUEST = true,
    COMMAND = true,
    ORDER = true,
}

local function countExecutableActionParts(parts, view)
    local sem = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.NLU or nil
    local parser = sem and sem.Parser or nil
    if not parser or type(parser.Parse) ~= "function" then return 0 end
    local compiler = PNC.ConvoEngine and PNC.ConvoEngine.BehaviorScriptCompiler or nil
    if not compiler or type(compiler.ActionCompilers) ~= "table" then return 0 end
    local opts = nil
    if type(Internal.ShallowContext) == "function" then
        local ctx = Internal.ShallowContext(view)
        if type(ctx) == "table" and type(ctx.groupParticipants) == "table" then
            opts = { groupParticipants = ctx.groupParticipants }
        end
    end
    local count = 0
    for i = 1, #parts do
        local text = type(parts[i]) == "table" and parts[i].text or nil
        if type(text) == "string" and text ~= "" then
            local ir = parser.Parse(text, opts)
            local act = type(ir) == "table" and string.upper(tostring(ir.action or "")) or ""
            local intent = type(ir) == "table" and string.upper(tostring(ir.intent or "")) or ""
            if ACTION_INTENTS[intent] and compiler.ActionCompilers[act] ~= nil then
                count = count + 1
            end
        end
    end
    return count
end

function Internal.SubmitCompound(view, value, parts, sourcePart)
    if type(parts) ~= "table" or #parts < 2 then
        return false, "compound_turn_invalid"
    end
    if countExecutableActionParts(parts, view) >= 2 then
        view.lastSemanticCompound = {
            schemaVersion = 2,
            rawText = value,
            atomicBehaviorScript = true,
            parts = {},
        }
        return Internal.SubmitSingle(view, value, {
            atomicBehaviorScript = true,
            compoundRoot = value,
            sourcePart = sourcePart,
        })
    end

    local submitted, reason = true, nil
    local receipts = {}
    view.lastSemanticCompound = {
        schemaVersion = 1,
        rawText = value,
        parts = receipts,
    }
    for index = 1, #parts do
        local part = parts[index]
        submitted, reason = Internal.SubmitSingle(view, part.text, {
            compoundPart = true,
            compoundRoot = value,
            compoundIndex = index,
            compoundCount = #parts,
            sourcePart = sourcePart,
        })
        receipts[index] = {
            index = index,
            text = part.text,
            accepted = submitted == true,
            reason = reason,
            pattern = view.lastSemanticDialogueResult
                and view.lastSemanticDialogueResult.ir
                and view.lastSemanticDialogueResult.ir.provenance
                and view.lastSemanticDialogueResult.ir.provenance.pattern,
            intent = view.lastSemanticDialogueResult
                and view.lastSemanticDialogueResult.ir
                and view.lastSemanticDialogueResult.ir.intent,
            subject = view.lastSemanticDialogueResult
                and view.lastSemanticDialogueResult.ir
                and view.lastSemanticDialogueResult.ir.subject,
            flow = view.lastSemanticDialogueResult
                and view.lastSemanticDialogueResult.decision
                and view.lastSemanticDialogueResult.decision.flow
                and view.lastSemanticDialogueResult.decision.flow.transition,
        }
        if not submitted then return false, reason end
    end
    return true
end
