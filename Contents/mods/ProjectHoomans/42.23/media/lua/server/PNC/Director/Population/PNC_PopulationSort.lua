-- Kahlua2-safe non-recursive sort delegating to PsychopatzCore.Util.sort
-- (with iterative heapsort fallback for isolated headless mocks).
-- Kahlua2-safe Lua 5.1.

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not (PsychopatzCore.RuntimeRole.HasServerAuthority
        and PsychopatzCore.RuntimeRole.HasServerAuthority()
        or PsychopatzCore.RuntimeRole.AllowsServerCode
        and PsychopatzCore.RuntimeRole.AllowsServerCode())
then return end

local function defaultLess(a, b)
    if type(a) == "number" and type(b) == "number" then
        return a < b
    end
    return tostring(a) < tostring(b)
end

local function sortList(list, comp)
    local util = PsychopatzCore and PsychopatzCore.Util or nil
    if util and type(util.sort) == "function" then
        return util.sort(list, comp or defaultLess)
    end
    if type(list) ~= "table" then return list end
    local n = #list
    if n <= 1 then return list end
    local lt = comp or defaultLess
    for startIdx = math.floor(n / 2), 1, -1 do
        local root = startIdx
        while root * 2 <= n do
            local child = root * 2
            local swap = root
            if lt(list[swap], list[child]) then swap = child end
            if child + 1 <= n and lt(list[swap], list[child + 1]) then swap = child + 1 end
            if swap == root then break end
            list[root], list[swap] = list[swap], list[root]
            root = swap
        end
    end
    for endIdx = n, 2, -1 do
        list[endIdx], list[1] = list[1], list[endIdx]
        local root = 1
        local limit = endIdx - 1
        while root * 2 <= limit do
            local child = root * 2
            local swap = root
            if lt(list[swap], list[child]) then swap = child end
            if child + 1 <= limit and lt(list[swap], list[child + 1]) then swap = child + 1 end
            if swap == root then break end
            list[root], list[swap] = list[swap], list[root]
            root = swap
        end
    end
    return list
end

return sortList
