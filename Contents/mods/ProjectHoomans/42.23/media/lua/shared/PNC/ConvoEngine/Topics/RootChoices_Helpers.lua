-- Context predicates and UI/story/farewell helpers for ProjectHoomans root choices.
-- Kahlua2-safe Lua 5.1.

local Helpers = {}

function Helpers.isHostileContext(ctx)
    if type(ctx) ~= "table" then return false end
    if type(ctx.audiences) == "table" and ctx.audiences.hostile == true then return true end
    return ctx.hostile == true
end

function Helpers.isTraderContext(ctx)
    if type(ctx) ~= "table" then return false end
    return ctx.isTrader == true or string.lower(tostring(ctx.role or ctx.npcType or "")) == "trader"
end

function Helpers.isRecruitedContext(ctx)
    if type(ctx) ~= "table" then return false end
    local verifier = PNC and PNC.Identity and PNC.Identity.Verifier or nil
    if verifier and type(verifier.BuildOwnershipSummary) == "function" and ctx.entry then
        local own = verifier.BuildOwnershipSummary(ctx.entry)
        if type(own) == "table" and (own.recruited == true or own.colonyOwned == true) then
            return true
        end
    end
    local rec = type(ctx.npcRecord) == "table" and ctx.npcRecord or nil
    if rec and (rec.recruited == true or rec.colonist == true or rec.isCompanion == true) then
        return true
    end
    return ctx.isCompanion == true or ctx.isColonist == true or ctx.recruited == true
end

function Helpers.composerHandle()
    return PNC and PNC.Conversation and PNC.Conversation.Composer or nil
end

function Helpers.dialoguePayload(source, key, ctx, fallback)
    local comp = Helpers.composerHandle()
    local internal = comp and comp.Internal or nil
    if internal and type(internal.MenuDialoguePayload) == "function" then
        return internal.MenuDialoguePayload(source, key, ctx)
    end
    return { key = key, fallback = fallback or key, text = fallback or key }
end

function Helpers.setPreviewRequirement(ctx, highlighted, requirement)
    local rel = PNC and PNC.Conversation and PNC.Conversation.Relationship or nil
    if rel and type(rel.SetPreviewRequirement) == "function" then
        local ok, reason = rel.SetPreviewRequirement(ctx.npcID, highlighted and requirement or "inspect")
        if not ok and PNC.Core and PNC.Core.LogWarn then
            PNC.Core.LogWarn(
                "Conversation relationship preview unavailable npc="
                    .. tostring(ctx.npcID or "")
                    .. " reason=" .. tostring(reason or "unknown")
            )
        end
    end
end

function Helpers.latestGossipKey()
    local gossip = PsychopatzCore and PsychopatzCore.Gossip or nil
    if gossip and type(gossip.GetRecent) == "function" then
        local recent = gossip.GetRecent({ limit = 1 })
        if type(recent) == "table" and recent[1] then
            return tostring(recent[1].id or recent[1].createdAt or "")
        end
    end
    return nil
end

function Helpers.buildStoryOpener(storyID, ctx, repeatPolicy)
    return function()
        local Stories = PsychopatzCore and PsychopatzCore.ConvoEngine
            and PsychopatzCore.ConvoEngine.DialogueStories or nil
        if not Stories or type(Stories.OpenInSession) ~= "function" then return false end
        local comp = Helpers.composerHandle()
        local internal = comp and comp.Internal or nil
        local view = internal and type(internal.ActiveView) == "function"
            and internal.ActiveView(ctx.npcID) or nil
        local sess = view and view.session or nil
        if not sess then return false end
        if type(repeatPolicy) == "table" then
            local rh = PsychopatzCore and PsychopatzCore.Conversation
                and PsychopatzCore.Conversation.RepeatHistory or nil
            if rh and type(rh.Commit) == "function" then
                rh.Commit(repeatPolicy.subjectID or ("story:" .. tostring(storyID)), repeatPolicy, ctx, "opened")
            end
        end
        local dCtx, tokens
        if internal and type(internal.BuildComposerDialogueContext) == "function" then
            dCtx, tokens = internal.BuildComposerDialogueContext(ctx, { channel = "in_person" })
            dCtx.tokens = tokens
        else
            dCtx = ctx
        end
        return Stories.OpenInSession(sess, storyID, dCtx, {
            actorID = ctx.npcID,
            targetKey = "player:" .. tostring(ctx.characterUUID or "local"),
            returnNode = "menu",
            allowBackout = true,
            onComplete = function(step)
                local diary = PNC.Conversation and PNC.Conversation.Diary or nil
                if diary and type(diary.Append) == "function" and type(step) == "table" then
                    diary.Append(ctx.npcID, {
                        kind = "story",
                        choiceID = step.choiceID,
                        playerText = step.playerSay,
                        npcText = step.reply,
                        delta = step.effects or {},
                    })
                end
                if PNC.Client and type(PNC.Client.RequestConversationRelationship) == "function" then
                    pcall(PNC.Client.RequestConversationRelationship, ctx.npcID)
                end
            end,
        })
    end
end

function Helpers.resolveFarewellRow(ctx)
    local okFw, fwCtrl = pcall(require, "PNC/ConvoEngine/Dialogue/ConversationSwitchAndFarewell")
    local farewellCtrl = (okFw and type(fwCtrl) == "table" and fwCtrl)
        or (PNC and PNC.ConvoEngine and PNC.ConvoEngine.ConversationSwitchAndFarewell)
    local dynamicFw = nil
    if type(farewellCtrl) == "table" and type(farewellCtrl.ResolveFarewell) == "function" then
        local entry = ctx and ctx.entry or nil
        local actor = type(entry) == "table" and entry or {
            id = ctx and ctx.npcID,
            name = ctx and ctx.npcName,
            npcType = ctx and (ctx.role or ctx.npcType),
            isTrader = Helpers.isTraderContext(ctx),
            isHostile = Helpers.isHostileContext(ctx),
            isCompanion = ctx and ctx.isCompanion == true,
            colonist = ctx and ctx.isColonist == true,
        }
        local fwCtx, fwTokens = ctx, ctx and ctx.tokens or {}
        local comp = Helpers.composerHandle()
        local internal = comp and comp.Internal or nil
        if internal and type(internal.BuildComposerDialogueContext) == "function" and ctx.entry then
            fwCtx, fwTokens = internal.BuildComposerDialogueContext(ctx, { channel = "in_person" })
            fwCtx.tokens = fwTokens
        end
        local partner = {
            id = ctx and ctx.characterUUID,
            name = ctx and (ctx.playerAddressName or ctx.playerFirstName or ctx.playerName),
            firstName = ctx and ctx.playerFirstName,
            isFemale = ctx and ctx.playerIsFemale,
        }
        local fwSalt = tostring(ctx and (ctx.phraseSalt or ctx.npcID) or "bye")
        local okRes, res = pcall(farewellCtrl.ResolveFarewell, actor, partner, fwCtx, fwSalt)
        if okRes and type(res) == "table" and tostring(res.playerLine or "") ~= "" then
            dynamicFw = res
        end
    end
    local playerLine = (dynamicFw and dynamicFw.playerLine) or "Stay safe."
    local npcReply = (dynamicFw and tostring(dynamicFw.npcReply or "") ~= "" and dynamicFw.npcReply) or "Stay safe."
    return {
        label = playerLine,
        utterance = playerLine,
        text = { fallback = playerLine, text = playerLine },
        response = { fallback = npcReply, text = npcReply },
    }
end

return Helpers
