-- Pre-speech codeblock precondition feedback wired directly to Core's 6-field
-- causal SurvivalAffordances_EN.actionPreconditions graph (E8B).
-- Checks missing nails/hammer/planks on "barricade", missing gas can on "refuel",
-- missing electronic scrap/screwdriver on "repair", and produces voice-conditioned
-- causal feedback naming missing items + searchRooms. Kahlua2-safe Lua 5.1; <= 165 LOC.

local AffectScorer = require "PsychopatzCore/ConvoEngine/NLU/AffectiveFallbackScorer"
local MicroPlanner = require "PsychopatzCore/ConvoEngine/MicroPlanner"
local TextFilters = require "PsychopatzCore/ConvoEngine/TextFilters"

local Preconditions = {}

local ITEM_MATCHERS = {
    hammer = { patterns = { "hammer", "ballpeen", "clubhammer" }, label = "a hammer" },
    nails = { patterns = { "nail" }, label = "nails" },
    plank = { patterns = { "plank", "board" }, label = "wooden planks" },
    gas_can = { patterns = { "petrol", "gascan", "gas can", "fuelcan", "fuel can" }, label = "a full gas can" },
    electronic_scrap = { patterns = { "electronicsscrap", "electronic scrap", "scrap electronics" }, label = "electronic scrap" },
    screwdriver = { patterns = { "screwdriver" }, label = "a screwdriver" },
}

local function safeCall(obj, method, ...)
    local fn = obj and obj[method]
    if type(fn) ~= "function" then return nil end
    local ok, v = pcall(fn, obj, ...)
    return ok and v or nil
end

local function collectInventoryLowerStrings(record, body, options)
    local found, hasSource = {}, false
    local function pushName(raw)
        if type(raw) == "string" and raw ~= "" then found[#found + 1] = string.lower(raw) end
    end
    local function scanList(list)
        if not list then return end
        local sz = safeCall(list, "size")
        if sz ~= nil then
            hasSource = true
            for i = 0, math.max(0, math.floor(tonumber(sz) or 0)) - 1 do
                local it = safeCall(list, "get", i)
                if it then
                    pushName(safeCall(it, "getFullType"))
                    pushName(safeCall(it, "getType"))
                    pushName(safeCall(it, "getDisplayName"))
                    pushName(safeCall(it, "getName"))
                end
            end
        elseif type(list) == "table" then
            hasSource = true
            for i = 1, #list do
                local entry = list[i]
                if type(entry) == "string" then pushName(entry)
                elseif type(entry) == "table" then
                    pushName(entry.fullType or entry.type or entry.name or entry.displayName)
                end
            end
        end
    end

    if type(options) == "table" and options.inventory ~= nil then scanList(options.inventory) end
    if not hasSource and body then
        local inv = safeCall(body, "getInventory")
        if inv then scanList(safeCall(inv, "getItems") or inv) end
    end
    if not hasSource and type(record) == "table" and type(record.inventory) == "table" then
        scanList(record.inventory)
    end
    return found, hasSource
end

local function hasRequiredItem(invNames, reqKey)
    local spec = ITEM_MATCHERS[reqKey]
    local pats = spec and spec.patterns or { tostring(reqKey or "") }
    for i = 1, #invNames do
        local name = invNames[i]
        for p = 1, #pats do
            if string.find(name, pats[p], 1, true) ~= nil then return true end
        end
    end
    return false
end

local function composeMissingReply(op, targetLabel, missingLabels, pre, record, ctx)
    local missingStr = TextFilters.FormatListEN(missingLabels, "and", false)
    local rooms = type(pre.searchRooms) == "table" and pre.searchRooms or {}
    local roomHint = (#rooms >= 2) and (rooms[1] .. " or " .. rooms[2]) or (rooms[1] or "garage")
    local tgt = (type(targetLabel) == "string" and targetLabel ~= "") and targetLabel
        or ((op == "refuel" or op == "repair") and "the generator" or "that")
    local body = "Can't " .. tostring(op) .. " " .. tgt .. " without " .. missingStr
        .. ", {listener.vocative} - check a " .. roomHint .. " first."
    local voiceCtx = type(ctx) == "table" and ctx or {}
    if voiceCtx.actor == nil and type(record) == "table" then voiceCtx.actor = record end
    local assembled = MicroPlanner and type(MicroPlanner.AssembleReply) == "function"
        and MicroPlanner.AssembleReply({
            body = body, openerKey = "opener.pad", closerKey = "closer.plan",
            skipCloser = true, echoTarget = tgt, tag = "precond:" .. tostring(op),
        }, voiceCtx, voiceCtx.tokens, { salt = tostring(record and record.id or "npc") .. ":pre:" .. tostring(op) }) or nil
    return (assembled and assembled.text) or ("Can't " .. tostring(op) .. " " .. tgt .. " without " .. missingStr .. " - check a " .. roomHint .. " first.")
end

function Preconditions.Evaluate(record, plan, body, options)
    options = type(options) == "table" and options or {}
    if type(plan) ~= "table" or type(plan.steps) ~= "table" then return { ok = true } end
    local invNames, hasSource = collectInventoryLowerStrings(record, body, options)
    if not hasSource and options.checkPreconditions ~= true then
        return { ok = true, skipped = true }
    end

    for i = 1, #plan.steps do
        local st = plan.steps[i]
        if type(st) == "table" and (st.primitive == "WORLD_OP" or st.kind == "INTERACT") then
            local op = string.lower(tostring(st.op or ""))
            local pre = AffectScorer and type(AffectScorer.GetActionPrecondition) == "function"
                and AffectScorer.GetActionPrecondition(op) or nil
            if type(pre) == "table" and type(pre.requiredItems) == "table" and #pre.requiredItems > 0 then
                local missingKeys, missingLabels = {}, {}
                for r = 1, #pre.requiredItems do
                    local rk = pre.requiredItems[r]
                    if not hasRequiredItem(invNames, rk) then
                        missingKeys[#missingKeys + 1] = rk
                        local m = ITEM_MATCHERS[rk]
                        missingLabels[#missingLabels + 1] = (m and m.label) or rk
                    end
                end
                if #missingKeys > 0 then
                    local tgt = (type(st.target) == "table" and st.target.text)
                        or (type(st.targetRef) == "table" and st.targetRef.text) or nil
                    local reply = composeMissingReply(op, tgt, missingLabels, pre, record, options.complianceContext or options.context)
                    return {
                        ok = false, blocked = true, reason = "missing_precondition_items",
                        op = op, target = tgt, missingItems = missingKeys, missingLabels = missingLabels,
                        condition = pre.condition, risk = pre.risk,
                        remedyItem = pre.remedyItem, remedyAction = pre.remedyAction,
                        searchRooms = pre.searchRooms, skill = pre.skill,
                        reply = reply,
                    }
                end
            end
        end
    end
    return { ok = true }
end

return Preconditions
