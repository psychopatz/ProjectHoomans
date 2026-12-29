-- Context building, opening, pause-switch, and farewell line realization slice
-- for ConversationSwitchAndFarewell (E7A Boy-Scout <= 220 LOC slice).
-- Kahlua2-safe Lua 5.1.

local ContextSlice = {}

function ContextSlice.attach(Controller, deps)
    local Catalog = deps.Catalog
    local Lex = deps.Lex
    local Patience = deps.Patience
    local SocialBonds = deps.SocialBonds

    local function resolveIdentityAxes(actor, context)
        actor = type(actor) == "table" and actor or {}
        context = type(context) == "table" and context or {}
        local rawRole = string.lower(tostring(context.actorRole or actor.npcType or actor.role or ""))
        local role = "survivor"
        if rawRole == "trader" or actor.isTrader == true then role = "trader"
        elseif rawRole == "bandit" or rawRole == "raider" or actor.isHostile == true then role = "bandit"
        elseif rawRole == "looter" then role = "looter"
        elseif rawRole == "guard" or rawRole == "soldier" then role = "guard"
        elseif actor.colonist == true or rawRole == "colonist" then role = "colonist"
        elseif actor.isCompanion == true or actor.isPlayerCompanion == true or rawRole == "companion" then role = "companion"
        elseif rawRole ~= "" then role = rawRole end

        local rawBond = string.lower(tostring(
            context.relBond or context.familyRole or actor.familyRole or context.relationshipState or ""
        ))
        local bond, kinTitle = "stranger", context["rel.kin_title"]
        if rawBond == "lover" or rawBond == "partner" or rawBond == "romantic" then bond = "lover"
        elseif rawBond == "spouse" or rawBond == "wife" or rawBond == "husband" then bond = "spouse"
        elseif rawBond == "father" or rawBond == "dad" then bond = "parent"; kinTitle = kinTitle or "Dad"
        elseif rawBond == "mother" or rawBond == "mom" then bond = "parent"; kinTitle = kinTitle or "Mom"
        elseif rawBond == "parent" then
            bond = "parent"
            kinTitle = kinTitle or ((actor.isFemale == true or actor.female == true) and "Mom" or "Dad")
        elseif rawBond == "son" or rawBond == "daughter" or rawBond == "child" then bond = "child"
        elseif rawBond == "brother" or rawBond == "sister" or rawBond == "sibling" then bond = "sibling"
        elseif rawBond == "family" or rawBond == "relative" then bond = "family"
        elseif rawBond == "hostile" or rawBond == "enemy" or rawBond == "rival" then bond = "rival"
        elseif rawBond == "ally" or rawBond == "trusted" or rawBond == "friendly" or rawBond == "friend" or rawBond == "member" then
            bond = "friend"
        end

        local age = tonumber(actor.age or context.actorAge)
        local ageBand = string.lower(tostring(context.actorAgeBand or actor.ageBand or ""))
        if ageBand == "" then
            if age ~= nil then
                ageBand = (age < 22 and "youth") or (age >= 55 and "elder") or "adult"
            else
                ageBand = "adult"
            end
        end
        return role, bond, kinTitle, ageBand
    end

    function Controller.BuildContext(actor, partner, baseContext)
        actor = type(actor) == "table" and actor or {}
        partner = type(partner) == "table" and partner or {}
        local raw = type(baseContext) == "table" and baseContext or {}
        local pat = type(Patience) == "table" and Patience.Inspect
            and Patience.Inspect(actor.id, partner.id or raw.characterUUID or "player", raw.now)
            or { level = "calm", annoyed = false, fedUp = false }
        local md = type(Patience) == "table" and Patience.ResolveMood
            and Patience.ResolveMood(actor, pat) or { primary = "calm" }

        local ctx, tokens
        if SocialBonds and type(SocialBonds.BuildDialogueContext) == "function" then
            local bondInput = raw.bond
            if not bondInput and type(raw.relationship) == "table" and type(raw.relationship.bond) == "table" then
                bondInput = raw.relationship.bond
            end
            if not bondInput and (raw.familyRole or actor.familyRole) then
                bondInput = SocialBonds.MakeBondSpec(raw.familyRole or actor.familyRole)
            end
            local built, builtTokens = SocialBonds.BuildDialogueContext({
                actorID = raw.actorID or actor.id, actor = actor, listener = partner,
                relationship = type(raw.relationship) == "table" and raw.relationship or nil,
                relationshipState = type(raw.relationshipState) == "string" and raw.relationshipState or nil,
                bond = bondInput, role = raw.role or raw.roleID or raw.actorRole,
                isColonist = raw.isColonist, isCompanion = raw.isCompanion,
                sameFaction = raw.sameFaction, hostile = raw.hostile,
                traits = raw.traits or actor.traits, liveState = raw.liveState or raw.npcState,
                channel = raw.channel or raw.channelMedium or "in_person",
                timeOfDay = raw.timeOfDay or raw.timeBand, hour = raw.hour,
                stance = raw.stance, mood = raw.mood,
                moodPanicked = raw.moodPanicked == true or md.panicked == true,
                moodInPain = raw.moodInPain == true or md.inPain == true,
                moodStressed = raw.moodStressed == true or md.stressed == true,
                moodTired = raw.moodTired == true or md.tired == true,
                moodHungry = raw.moodHungry == true or md.hungry == true,
                moodCheerful = raw.moodCheerful == true or md.cheerful == true,
                factionName = raw.factionName, tokens = raw.tokens,
            })
            ctx, tokens = built, builtTokens
            for k, v in pairs(raw) do if ctx[k] == nil then ctx[k] = v end end
            if not bondInput and type(raw.relBond) == "string" and raw.relBond ~= "" then ctx.relBond = raw.relBond end
        else
            ctx = {}
            for k, v in pairs(raw) do ctx[k] = v end
            local role, bond, kinTitle, ageBand = resolveIdentityAxes(actor, ctx)
            ctx.actorRole, ctx.role, ctx.relBond, ctx.actorAgeBand = role, role, bond, ageBand
            tokens = type(ctx.tokens) == "table" and ctx.tokens or {}
            if kinTitle then tokens["rel.kin_title"] = kinTitle end
        end

        local _, _, _, ageBand = resolveIdentityAxes(actor, ctx)
        ctx.actorAgeBand = ctx.actorAgeBand or ageBand
        ctx.npcAnnoyance = ctx.npcAnnoyance or pat.level
        ctx.npcAnnoyed = ctx.npcAnnoyed == true or pat.annoyed == true
        ctx.npcFedUp = ctx.npcFedUp == true or pat.fedUp == true
        ctx.moodPrimary = ctx.moodPrimary or md.primary
        ctx.moodPanicked = ctx.moodPanicked == true or md.panicked == true
        ctx.moodInPain = ctx.moodInPain == true or md.inPain == true
        ctx.moodStressed = ctx.moodStressed == true or md.stressed == true
        ctx.moodTired = ctx.moodTired == true or md.tired == true
        ctx.moodUnhappy = ctx.moodUnhappy == true or md.unhappy == true
        ctx.moodBored = ctx.moodBored == true or md.bored == true
        ctx.moodHungry = ctx.moodHungry == true or md.hungry == true
        ctx.moodCheerful = ctx.moodCheerful == true or md.cheerful == true

        if partner.name and not tokens["listener.name"] then tokens["listener.name"] = tostring(partner.name) end
        if actor.name and not tokens["speaker.name"] then tokens["speaker.name"] = tostring(actor.name) end
        if ctx["state.job"] then tokens["state.job"] = ctx["state.job"] end
        if ctx["scene.location"] then tokens["scene.location"] = ctx["scene.location"] end
        ctx.tokens = tokens
        return ctx, tokens
    end

    local function realizePool(poolID, condCtx, tokens, salt)
        local variant = Catalog.Select(poolID, condCtx, salt)
        if not variant then return "", nil end
        return Lex.Expand(variant.fallback or "", condCtx, tokens, { salt = salt }), variant
    end

    function Controller.ResolveOpeningLine(session, actor, partner, baseContext, salt)
        local ctx, tokens = Controller.BuildContext(actor, partner, baseContext)
        local actorID = actor and actor.id and tostring(actor.id) or nil
        local paused = type(session) == "table" and type(session.pausedActors) == "table"
            and actorID ~= nil and session.pausedActors[actorID] == true
        local poolID = paused and "semantic.conversation.resume" or "actor.opening.lead"
        if paused and type(session.pausedActors) == "table" then session.pausedActors[actorID] = nil end
        local text, variant = realizePool(poolID, ctx, tokens, salt or ("open:" .. tostring(actorID or "")))
        return text, poolID, variant
    end

    function Controller.ResolvePauseSwitch(actor, partner, baseContext, salt)
        local ctx, tokens = Controller.BuildContext(actor, partner, baseContext)
        local sayText = realizePool("semantic.conversation.pause_switch.say", ctx, tokens, (salt or "sw") .. ":say")
        local ackText = realizePool("semantic.conversation.pause_switch.ack", ctx, tokens, (salt or "sw") .. ":ack")
        return sayText, ackText
    end

    function Controller.ResolveFarewell(actor, partner, baseContext, salt)
        local ctx, tokens = Controller.BuildContext(actor, partner, baseContext)
        local playerLine = realizePool("actor.farewell.player", ctx, tokens, (salt or "bye") .. ":p")
        if playerLine == "" then playerLine = realizePool("semantic.conversation.farewell.player", ctx, tokens, (salt or "bye") .. ":p") end
        local npcReply = realizePool("actor.farewell.npc", ctx, tokens, (salt or "bye") .. ":r")
        if npcReply == "" then npcReply = realizePool("semantic.conversation.farewell.reply", ctx, tokens, (salt or "bye") .. ":r") end
        return {
            playerLine = playerLine, npcReply = npcReply,
            choiceSpec = {
                id = "goodbye", semanticRole = "farewell", isFarewell = true,
                variant = "danger", text = playerLine, response = npcReply, order = 999,
            },
        }
    end
end

return ContextSlice
