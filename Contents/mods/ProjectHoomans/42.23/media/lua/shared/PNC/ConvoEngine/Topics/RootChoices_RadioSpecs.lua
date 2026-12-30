-- Radio-channel root choices registered into PsychopatzCore.ConvoEngine.TopicRegistry.
-- Consumed natively by BuildDefinition(..., { mode = "radio" }) with zero ad-hoc
-- choicePresentation wrappers. Kahlua2-safe Lua 5.1.

local RadioSpecs = {}

local function isRadioCompanion(ctx, H)
    if type(ctx) ~= "table" then return false end
    if ctx.isRadioCompanion == true then return true end
    return H.isRecruitedContext(ctx)
end

local function isGruffEntry(entry)
    return type(entry) == "table"
        and type(entry.personality) == "table"
        and (tonumber(entry.personality.aggression) or 0) >= 55
end

function RadioSpecs.Build(owner, H)
    return {
        {
            id = "ph.root.radio.nearby_testing",
            owner = owner,
            intent = "SOCIAL",
            speechAct = "SOCIAL",
            topic = "radio_nearby_check",
            band = "urgent",
            modes = { "radio" },
            suggest = false,
            when = function(ctx)
                return type(ctx) == "table" and ctx.channelNearbyLive == true
            end,
            choice = {
                id = "pnc.radio.nearby_testing",
                kind = "utterance",
                band = "urgent",
                label = "Just testing the radio.",
                utterance = "Relax, just doing a radio check.",
                order = 2,
                noDefaultResponse = true,
                semantic = {
                    route = "conversation_root_choice",
                    actionID = "pnc.radio.nearby_testing",
                    groupID = "conversation_actions",
                },
                resolve = function(ctx)
                    local gruff = isGruffEntry(ctx and ctx.entry)
                    return {
                        response = gruff
                            and "Loud and clear. Now shut it off before you draw company."
                            or "Haha, loud and clear. Save the battery next time, alright?",
                    }
                end,
            },
        },
        {
            id = "ph.root.radio.nearby_face_to_face",
            owner = owner,
            intent = "NAVIGATE",
            speechAct = "NAVIGATE",
            topic = "radio_handoff_in_person",
            band = "urgent",
            modes = { "radio" },
            suggest = false,
            when = function(ctx)
                return type(ctx) == "table" and ctx.channelNearbyLive == true
            end,
            choice = {
                id = "pnc.radio.nearby_face_to_face",
                kind = "action",
                band = "urgent",
                label = "Habit - let's talk face-to-face.",
                utterance = "Force of habit - let's just talk in person.",
                order = 3,
                log = false,
                noDefaultResponse = true,
                semantic = {
                    route = "conversation_root_choice",
                    actionID = "pnc.radio.nearby_face_to_face",
                    groupID = "conversation_actions",
                },
                resolve = function(ctx)
                    local entry = ctx and ctx.entry or nil
                    local player = ctx and ctx.player or nil
                    return {
                        action = function()
                            local coreConv = PsychopatzCore and PsychopatzCore.Conversation or nil
                            if coreConv and type(coreConv.CloseInline) == "function" then
                                coreConv.CloseInline("handoff_in_person")
                            end
                            local conv = PNC and PNC.Conversation or nil
                            if conv and type(conv.Open) == "function" and entry then
                                return conv.Open(entry, player)
                            end
                            return false
                        end,
                    }
                end,
            },
        },
        {
            id = "ph.root.radio.follow_me",
            owner = owner,
            intent = "COMMAND",
            speechAct = "COMMAND",
            topic = "radio_follow",
            band = "action",
            excludeRoles = { "hostile" },
            modes = { "radio" },
            suggest = false,
            when = function(ctx)
                return isRadioCompanion(ctx, H)
                    and not (type(ctx) == "table" and ctx.channelNearbyLive == true)
            end,
            choice = {
                id = "pnc.radio.follow_me",
                kind = "action",
                band = "action",
                label = "Head toward my position.",
                utterance = "Move out and head toward my position.",
                order = 5,
                noDefaultResponse = true,
                semantic = {
                    route = "conversation_root_choice",
                    actionID = "pnc.radio.follow_me",
                    groupID = "conversation_actions",
                },
                resolve = function(ctx)
                    local npcID = tostring(ctx and ctx.npcID or "")
                    return {
                        response = function()
                            if PNC.Client and type(PNC.Client.RequestColonyAction) == "function" then
                                local ok, reason = PNC.Client.RequestColonyAction("colonist_follow", { npcID = npcID })
                                if ok then
                                    return "Copy that - heading toward your coordinates now."
                                end
                                if tostring(reason or "") == "WORK_ORDER_IN_PROGRESS" then
                                    return "Hands are full finishing a build here - call back once I'm clear."
                                end
                                return "Can't break away right now (" .. tostring(reason or "busy") .. ")."
                            end
                            return "Can't lock onto your channel right now."
                        end,
                    }
                end,
            },
        },
        {
            id = "ph.root.radio.return_home",
            owner = owner,
            intent = "COMMAND",
            speechAct = "COMMAND",
            topic = "radio_return_home",
            band = "action",
            excludeRoles = { "hostile" },
            modes = { "radio" },
            suggest = false,
            when = function(ctx)
                return isRadioCompanion(ctx, H)
            end,
            choice = {
                id = "pnc.radio.return_home",
                kind = "action",
                band = "action",
                label = "Head back to base",
                utterance = "Fall back to base when you can.",
                order = 6,
                noDefaultResponse = true,
                semantic = {
                    route = "conversation_root_choice",
                    actionID = "pnc.radio.return_home",
                    groupID = "conversation_actions",
                },
                resolve = function(ctx)
                    local npcID = tostring(ctx and ctx.npcID or "")
                    return {
                        response = function()
                            if PNC.Client and type(PNC.Client.RequestColonyAction) == "function" then
                                local ok, reason = PNC.Client.RequestColonyAction("colonist_home", { npcID = npcID })
                                if ok then
                                    return "Roger - heading back to base now."
                                end
                                return "Can't head back right now (" .. tostring(reason or "no_base") .. ")."
                            end
                            return "Radio relay unavailable right now."
                        end,
                    }
                end,
            },
        },
        {
            id = "ph.root.radio.check_in",
            owner = owner,
            intent = "QUESTION",
            speechAct = "QUESTION",
            topic = "radio_check_in",
            band = "social",
            excludeRoles = { "hostile" },
            modes = { "radio" },
            suggest = false,
            when = function(ctx)
                return isRadioCompanion(ctx, H)
            end,
            choice = {
                id = "pnc.radio.check_in",
                kind = "utterance",
                band = "social",
                label = "Report in (status & location)",
                utterance = "Status check - where are you and how are you holding up?",
                order = 7,
                noDefaultResponse = true,
                semantic = {
                    route = "conversation_root_choice",
                    actionID = "pnc.radio.check_in",
                    groupID = "conversation_social",
                },
                resolve = function(ctx)
                    local entry = type(ctx and ctx.entry) == "table" and ctx.entry or {}
                    local sig = type(ctx and ctx.signalInfo) == "table" and ctx.signalInfo or nil
                    return {
                        response = function()
                            local statusLabel = tostring(entry.activity or entry.job or entry.presenceState or "holding steady")
                            local healthLabel = type(entry.health) == "string" and entry.health
                                or (type(entry.health) == "table" and entry.health.state) or "alright"
                            local locHint = (sig and sig.bearing and sig.distBand and sig.bearing ~= "HERE")
                                and ("about " .. tostring(sig.distBand) .. " " .. tostring(sig.bearing) .. " of you")
                                or "not far from your grid"
                            return "Copy - I'm " .. locHint .. ", " .. statusLabel .. ". Feeling " .. tostring(healthLabel) .. "."
                        end,
                    }
                end,
            },
        },
    }
end

return RadioSpecs
