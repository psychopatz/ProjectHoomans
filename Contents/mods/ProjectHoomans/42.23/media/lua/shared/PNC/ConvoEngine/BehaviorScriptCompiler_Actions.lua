-- Built-in action compilers for BehaviorScriptCompiler.
-- Kahlua2-safe Lua 5.1.

local Actions = {}

local ALL_ITEM_WORDS = {
    all = true,
    everything = true,
    items = true,
    ["all items"] = true,
    ["the items"] = true,
    stuff = true,
    ["all stuff"] = true,
    loot = true,
    ["all loot"] = true,
    anything = true,
}

local function trim(s)
    return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

local function normalizeItemFilter(raw)
    if type(raw) ~= "string" then return "all" end
    local s = string.lower(trim(raw))
    s = string.gsub(s, "^all%s+the%s+", "")
    s = string.gsub(s, "^all%s+", "")
    s = string.gsub(s, "^every%s+", "")
    s = string.gsub(s, "^the%s+", "")
    s = string.gsub(s, "^that%s+", "")
    s = string.gsub(s, "^those%s+", "")
    s = string.gsub(s, "^this%s+", "")
    s = string.gsub(s, "^these%s+", "")
    s = string.gsub(s, "^some%s+", "")
    s = trim(s)
    if s == "" or ALL_ITEM_WORDS[s] then return "all" end
    return s
end

local CONTAINER_WORDS = {
    fridge = true, refrigerator = true, freezer = true,
    pantry = true, cupboard = true, cabinet = true, cabinets = true,
    counter = true, counters = true, shelf = true, shelves = true,
    crate = true, crates = true, box = true, boxes = true,
    locker = true, lockers = true, desk = true, dresser = true,
    wardrobe = true, closet = true, trunk = true, glovebox = true,
    corpse = true, body = true, bag = true, backpack = true,
    stove = true, oven = true, microwave = true, bin = true, dumpster = true,
}

local function compilePickup(ir)
    local ext = type(ir.extensions) == "table" and ir.extensions or {}
    local filter = normalizeItemFilter(ir.object)
    local qty = ext.quantity or "all"
    local container = ir.source or ir.destination or (type(ir.target) == "string" and ir.target or nil)
    if type(container) == "string" then
        container = trim(string.gsub(string.lower(container), "^nearby%s+", ""))
        if container == "" then container = nil end
    end
    if not container and CONTAINER_WORDS[filter] then
        container = filter
        filter = "all"
    end
    if container then
        return {
            { kind = "MOVE_TO", target = { text = container } },
            {
                kind = "PICKUP",
                target = { text = container },
                filter = filter,
                quantity = qty,
                includeGround = false,
                includeContainers = true,
            },
        }
    end
    return {
        {
            kind = "PICKUP",
            filter = filter,
            quantity = qty,
            areaScope = ext.areaScope,
            includeGround = true,
            includeContainers = true,
        },
    }
end

local function compileUseItem(ir, defaultFilter)
    local filter = ir.object and normalizeItemFilter(ir.object) or defaultFilter or "all"
    local targetActor = type(ir.target) == "string" and ir.target or nil
    local steps = {}
    if targetActor and targetActor ~= "" and targetActor ~= "self" and targetActor ~= "yourself" then
        steps[#steps + 1] = { kind = "MOVE_TO", target = { actor = targetActor } }
    end
    steps[#steps + 1] = {
        kind = "USE_ITEM",
        filter = filter,
        targetActor = targetActor,
    }
    return steps
end

function Actions.RegisterDefaults(Compiler)
    Compiler.RegisterActionCompiler("FETCH", compilePickup)
    Compiler.RegisterActionCompiler("PICKUP", compilePickup)
    Compiler.RegisterActionCompiler("SCAVENGE", compilePickup)

    Compiler.RegisterActionCompiler("STORE", function(ir)
        local ext = type(ir.extensions) == "table" and ir.extensions or {}
        local filter = normalizeItemFilter(ir.object)
        local dest = ir.destination or (type(ir.target) == "string" and ir.target or nil)
        if not dest then return {} end
        dest = trim(string.gsub(string.lower(dest), "^nearby%s+", ""))
        return {
            { kind = "MOVE_TO", target = { text = dest } },
            { kind = "STORE", target = { text = dest }, filter = filter, quantity = ext.quantity or "all" },
        }
    end)

    Compiler.RegisterActionCompiler("WAIT_AT", function(ir)
        local target = type(ir.target) == "table" and ir.target or { text = tostring(ir.target or "") }
        return {
            { kind = "MOVE_TO", target = target },
            { kind = "WAIT" },
        }
    end)

    Compiler.RegisterActionCompiler("STAY", function()
        return { { kind = "WAIT" } }
    end)

    Compiler.RegisterActionCompiler("FOLLOW", function()
        return { { kind = "FOLLOW" } }
    end)

    Compiler.RegisterActionCompiler("GUARD", function(ir)
        if type(ir.target) == "string" and ir.target ~= "" then
            return {
                { kind = "MOVE_TO", target = { text = ir.target } },
                { kind = "GUARD", target = { text = ir.target } },
            }
        end
        return { { kind = "GUARD" } }
    end)

    Compiler.RegisterActionCompiler("SIT", function()
        return { { kind = "POSTURE", pose = "sit" } }
    end)

    Compiler.RegisterActionCompiler("STAND", function()
        return { { kind = "POSTURE", pose = "stand" } }
    end)

    Compiler.RegisterActionCompiler("POSTURE", function(ir)
        local raw = string.lower(tostring(ir.normalizedText or ir.rawText or "sit"))
        local pose = "sit"
        if string.find(raw, "%f[%a]stand%f[%A]") then pose = "stand"
        elseif string.find(raw, "%f[%a]crouch%f[%A]") or string.find(raw, "%f[%a]sneak%f[%A]") then pose = "sneak"
        elseif string.find(raw, "%f[%a]sleep%f[%A]") then pose = "sleep"
        end
        return { { kind = "POSTURE", pose = pose } }
    end)

    Compiler.RegisterActionCompiler("INTERACT", function(ir)
        local ext = type(ir.extensions) == "table" and ir.extensions or {}
        local raw = string.lower(tostring(ir.normalizedText or ir.rawText or ""))
        local op = "toggle"
        if string.find(raw, "%f[%a]close%f[%A]") or string.find(raw, "%f[%a]shut%f[%A]") then op = "close"
        elseif string.find(raw, "%f[%a]open%f[%A]") then op = "open"
        elseif string.find(raw, "%f[%a]unbarricade%f[%A]") then op = "unbarricade"
        elseif string.find(raw, "%f[%a]barricade%f[%A]") then op = "barricade"
        elseif string.find(raw, "%f[%a]unlock%f[%A]") then op = "unlock"
        elseif string.find(raw, "%f[%a]lock%f[%A]") then op = "lock"
        elseif string.find(raw, "%f[%a]off%f[%A]") or string.find(raw, "%f[%a]extinguish%f[%A]") then op = "turn_off"
        elseif string.find(raw, "%f[%a]on%f[%A]") then op = "turn_on"
        end
        local targetText = type(ir.target) == "string" and ir.target or (type(ir.object) == "string" and ir.object or nil)
        if targetText then
            targetText = trim(string.gsub(string.lower(targetText), "^(the|a|an|all|this|that)%s+", ""))
        end
        local steps = {}
        if targetText and targetText ~= "" and not ext.areaScope then
            steps[#steps + 1] = { kind = "MOVE_TO", target = { text = targetText } }
        end
        steps[#steps + 1] = {
            kind = "INTERACT",
            op = op,
            target = targetText and { text = targetText } or nil,
            areaScope = ext.areaScope,
        }
        return steps
    end)

    Compiler.RegisterActionCompiler("EQUIP", function(ir)
        local filter = normalizeItemFilter(ir.object)
        local raw = string.lower(tostring(ir.normalizedText or ir.rawText or ""))
        local unequip = string.find(raw, "%f[%a]holster%f[%A]") ~= nil
            or string.find(raw, "%f[%a]unequip%f[%A]") ~= nil
        return { { kind = "EQUIP", filter = filter, unequip = unequip } }
    end)

    Compiler.RegisterActionCompiler("GIVE", function(ir)
        local ext = type(ir.extensions) == "table" and ir.extensions or {}
        local filter = normalizeItemFilter(ir.object)
        local recipient = ir.recipient or ir.target
        local steps = {}
        if recipient then
            steps[#steps + 1] = { kind = "MOVE_TO", target = { actor = recipient } }
        end
        steps[#steps + 1] = {
            kind = "GIVE",
            filter = filter,
            quantity = ext.quantity or "one",
            recipient = recipient,
        }
        return steps
    end)

    Compiler.RegisterActionCompiler("USE_ITEM", function(ir)
        local raw = string.lower(tostring(ir.normalizedText or ir.rawText or ""))
        local def = "all"
        if string.find(raw, "%f[%a]eat%f[%A]") then def = "food"
        elseif string.find(raw, "%f[%a]drink%f[%A]") then def = "water"
        elseif string.find(raw, "%f[%a]reload%f[%A]") then def = "ammo"
        elseif string.find(raw, "%f[%a]read%f[%A]") then def = "book"
        end
        return compileUseItem(ir, def)
    end)
    Compiler.RegisterActionCompiler("EAT", function(ir) return compileUseItem(ir, "food") end)
    Compiler.RegisterActionCompiler("DRINK", function(ir) return compileUseItem(ir, "water") end)
    Compiler.RegisterActionCompiler("HEAL", function(ir) return compileUseItem(ir, "medical") end)

    Compiler.RegisterActionCompiler("HOLD_FIRE", function()
        return { { kind = "ENGAGE", mode = "hold_fire" } }
    end)

    Compiler.RegisterActionCompiler("ATTACK", function(ir)
        return { { kind = "ENGAGE", mode = "attack", target = ir.target } }
    end)

    Compiler.RegisterActionCompiler("CAMP", function()
        return { { kind = "CAMP" } }
    end)

    Compiler.RegisterActionCompiler("DROP", function(ir)
        return { { kind = "DROP", filter = normalizeItemFilter(ir.object) } }
    end)

    Compiler.RegisterActionCompiler("EMOTE", function(ir)
        local raw = string.lower(tostring(ir.normalizedText or ir.rawText or "dance"))
        local emote = string.match(raw, "%f[%a](dance|wave|salute|clap|cheer)%f[%A]") or "dance"
        return { { kind = "EMOTE", emote = emote } }
    end)
end

return Actions
