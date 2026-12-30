-- Client-side semantic root projection & choice resolution for live conversations.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}
PNC.Conversation = PNC.Conversation or {}

local Conversation = PNC.Conversation
local Composer = Conversation.Composer or {}
Conversation.Composer = Composer
Composer.Internal = Composer.Internal or {}
local Internal = Composer.Internal

local function resolveProjectionText(value)
    if type(value) == "table" then
        local text = PsychopatzCore
            and PsychopatzCore.Conversation
            and PsychopatzCore.Conversation.Text
        if text and type(text.Resolve) == "function" then
            local ok, resolved = pcall(text.Resolve, value)
            if ok and resolved ~= nil then return tostring(resolved) end
        end
        return tostring(value.text or value.fallback or "")
    end
    return tostring(value or "")
end

local function semanticProjection(choice)
    local semantic = type(choice) == "table" and choice.semantic or nil
    if type(semantic) ~= "table" then return nil end
    local output = {}
    for _, key in ipairs({
        "route", "categoryID", "topic", "choiceID", "actionID", "groupID",
    }) do
        if semantic[key] ~= nil then output[key] = semantic[key] end
    end
    return output
end

local function rootNodeFor(view)
    local spec = view and view.spec or nil
    local nodes = spec and spec.nodes or nil
    if type(nodes) ~= "table" then return nil, nil end
    for _, nodeID in ipairs({ "menu", "greeting" }) do
        local node = nodes[nodeID]
        if type(node) == "table" then return node, nodeID end
    end
    return nil, nil
end

-- Read-only semantic projection of the dynamic production root choices.
function Composer.BuildSemanticRootProjection(view)
    local node, nodeID = rootNodeFor(view)
    if type(node) ~= "table" then return nil end
    local choices = {}
    for _, entry in ipairs(node.choices or {}) do
        local semantic = semanticProjection(entry)
        if type(entry) == "table"
            and tostring(entry.id or "") ~= ""
            and semantic ~= nil
        then
            choices[#choices + 1] = {
                id = entry.id,
                textKey = entry.textKey,
                text = resolveProjectionText(entry.text),
                enabled = entry.enabled ~= false,
                tooltip = entry.tooltip,
                kind = entry.kind,
                variant = entry.variant,
                semanticRole = entry.semanticRole,
                isFarewell = entry.isFarewell == true
                    or entry.close == true
                    or entry.semanticRole == "farewell"
                    or entry.id == "goodbye",
                close = entry.close == true,
                semantic = semantic,
            }
        end
    end
    return { nodeID = nodeID, choices = choices }
end

-- Resolve a semantic root frame back to the exact production choice entry.
-- Fail-closed: never executes a projected function directly.
function Composer.ResolveSemanticRootChoice(view, frame)
    local extensions = type(frame) == "table"
        and type(frame.extensions) == "table" and frame.extensions or nil
    if not extensions or extensions.origin ~= "conversation_root" then
        return nil, "conversation_root_origin_invalid"
    end
    local node, nodeID = rootNodeFor(view)
    if not node or tostring(extensions.rootNodeID or "") ~= nodeID then
        return nil, "conversation_root_stale"
    end
    local requestedID = tostring(
        extensions.rootChoiceID or extensions.actionID
            or extensions.choiceID or ""
    )
    if requestedID == "" then return nil, "conversation_root_choice_invalid" end
    for _, entry in ipairs(node.choices or {}) do
        local semantic = semanticProjection(entry)
        if type(entry) == "table" and tostring(entry.id or "") == requestedID
            and type(semantic) == "table"
            and semantic.route == extensions.route
            and (extensions.categoryID == nil
                or semantic.categoryID == extensions.categoryID)
            and (extensions.actionID == nil
                or semantic.actionID == extensions.actionID)
        then
            if entry.enabled == false then
                return nil, "conversation_root_choice_disabled"
            end
            return entry
        end
    end
    return nil, "conversation_root_choice_unknown"
end

Internal.ResolveProjectionText = resolveProjectionText

return Composer
