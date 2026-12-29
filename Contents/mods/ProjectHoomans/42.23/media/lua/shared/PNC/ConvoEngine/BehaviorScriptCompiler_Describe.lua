-- Natural-language verification summary formatting for 12-primitive BehaviorScriptCompiler plans.
-- Kahlua2-safe Lua 5.1; <= 160 LOC.

local GrammarJoin = (PNC and PNC.ConvoEngine and PNC.ConvoEngine.GrammarJoin)
    or require "PNC/ConvoEngine/GrammarJoin"

local Describe = {}

local function describeStep(st)
    if type(st) ~= "table" then return nil end
    local k = tostring(st.kind or st.primitive or "")
    if k == "MOVE_TO" or k == "MOVE" then
        if st.targetKind == "home" or (type(st.target) == "table" and st.target.kind == "home") then
            return "head home"
        end
        local t = st.target and st.target.text and GrammarJoin.FormatTargetWithArticle(st.target.text) or "over there"
        return "head to " .. t
    elseif k == "PICKUP" then
        local what = (st.filter and st.filter ~= "all") and st.filter or "supplies"
        local ex = st.excludeFilter and (" except " .. tostring(st.excludeFilter)) or ""
        if st.target and st.target.text then
            return "grab " .. what .. ex .. " from " .. GrammarJoin.FormatTargetWithArticle(st.target.text)
        end
        if st.areaScope and st.areaScope.kind == "building" then
            return "search this place for " .. what .. ex
        end
        if st.areaScope and st.areaScope.room then
            local r = tostring(st.areaScope.room)
            local rLabel = (r == "room" and "this room")
                or (r == "place" and "this place")
                or (r == "area" and "this area")
                or ("the " .. r)
            return "search " .. rLabel .. " for " .. what .. ex
        end
        return "pick up " .. what .. ex .. " around here"
    elseif k == "STORE" then
        local what = (st.filter and st.filter ~= "all") and st.filter or "the gear"
        local dest = st.target and st.target.text and GrammarJoin.FormatTargetWithArticle(st.target.text) or "storage"
        return "store " .. what .. " in " .. dest
    elseif k == "INTERACT" or k == "WORLD_OP" then
        local opLabel = string.gsub(tostring(st.op or "check"), "_", " ")
        local tLabel = st.target and st.target.text and GrammarJoin.FormatTargetWithArticle(st.target.text) or "that"
        if st.areaScope and st.areaScope.room then
            local rLabel = st.areaScope.room == "room" and "this room" or ("the " .. tostring(st.areaScope.room))
            return opLabel .. " " .. tLabel .. " in " .. rLabel
        end
        return opLabel .. " " .. tLabel
    elseif k == "EQUIP" then
        if st.unequip then return "holster my weapon" end
        return "equip " .. GrammarJoin.FormatTargetWithArticle(st.filter or "weapon")
    elseif k == "USE_ITEM" then
        if st.filter == "medical" and st.targetActor then
            return "patch up " .. tostring(st.targetActor)
        end
        return "use " .. tostring(st.filter or "supplies")
    elseif k == "POSTURE" then
        if st.pose == "sit" then return "sit down" end
        if st.pose == "stand" then return "stand up" end
        if st.pose == "sneak" then return "keep low" end
        if st.pose == "sleep" then return "get some rest" end
    elseif k == "GUARD" then
        local t = st.target and st.target.text and GrammarJoin.FormatTargetWithArticle(st.target.text) or "this spot"
        return "guard " .. t
    elseif k == "ENGAGE" or k == "COMBAT_STANCE" then
        if st.mode == "hold_fire" then return "hold fire" end
        if st.mode == "retreat" then return "fall back" end
        return "engage hostiles"
    elseif k == "FOLLOW" then
        return "follow you"
    elseif k == "WAIT" then
        return "hold position"
    elseif k == "VEHICLE" then
        return st.op == "exit" and "get out of the vehicle" or "hop in the vehicle"
    elseif k == "EMOTE" then
        return tostring(st.emote or st.emoteID or "dance")
    elseif k == "DROP" then
        return "drop " .. tostring(st.filter or "the items")
    elseif k == "GIVE" then
        return "hand over " .. tostring(st.filter or "the items")
    elseif k == "CONTROL" then
        return tostring(st.op or "cancel") .. " the plan"
    end
    return nil
end

local IN_SEAT_TYPES = { armchair = true, recliner = true, booth = true }

local function seatPreposition(seatType)
    local lower = string.lower(tostring(seatType or ""))
    if IN_SEAT_TYPES[lower] then return "in" end
    return "on"
end

function Describe.DescribePlan(plan)
    if type(plan) ~= "table" or type(plan.steps) ~= "table" then return nil end
    local phrases = {}
    local i = 1
    while i <= #plan.steps do
        local st = plan.steps[i]
        local nextSt = plan.steps[i + 1]
        local thirdSt = plan.steps[i + 2]
        if st.kind == "MOVE_TO" and st.autoSeat == true
            and nextSt and nextSt.kind == "POSTURE" and nextSt.pose == "sit"
            and thirdSt and thirdSt.kind == "WAIT"
        then
            local seatType = (nextSt.seat and nextSt.seat.seatType)
                or (st.target and st.target.text) or "chair"
            phrases[#phrases + 1] = "just sit " .. seatPreposition(seatType) .. " "
                .. GrammarJoin.FormatTargetWithArticle(seatType) .. " and wait here"
            i = i + 3
        elseif st.kind == "MOVE_TO" and nextSt and nextSt.kind == "WAIT" then
            local t = st.target and st.target.text and GrammarJoin.FormatTargetWithArticle(st.target.text) or "there"
            phrases[#phrases + 1] = "wait by " .. t
            i = i + 2
        elseif st.kind == "MOVE_TO" and nextSt ~= nil and st.targetKind ~= "home" then
            i = i + 1
        elseif st.kind == "WAIT" and type(st.anchor) == "table" and not st.anchor.text then
            phrases[#phrases + 1] = "wait right here"
            i = i + 1
        else
            local d = describeStep(st)
            if d then phrases[#phrases + 1] = d end
            i = i + 1
        end
    end
    if #phrases == 0 then return nil end
    if #phrases == 1 then return GrammarJoin.CleanSurface(phrases[1]) end
    if #phrases == 2 then return GrammarJoin.CleanSurface(phrases[1] .. ", then " .. phrases[2]) end
    local last = table.remove(phrases)
    return GrammarJoin.CleanSurface(table.concat(phrases, ", ") .. ", then " .. last)
end

return Describe
