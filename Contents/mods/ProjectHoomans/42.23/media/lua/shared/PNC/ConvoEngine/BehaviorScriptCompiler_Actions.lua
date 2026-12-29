-- Built-in 12-primitive action compilers for BehaviorScriptCompiler.
-- Data-driven via PNC_SemanticWorldTargetCatalog, PsychopatzSemanticQuantity,
-- and Core LexiconRegistry (zero hardcoded CONTAINER_WORDS / ALL_ITEM_WORDS).
-- Kahlua2-safe Lua 5.1; <= 335 LOC.

local Actions = {}

local LEAD_WORDS = {
    the = true, a = true, an = true, nearby = true, nearest = true,
    this = true, that = true, these = true, those = true, all = true,
}

local function trim(s)
    return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

local function stripLeadingWords(raw)
    local s = string.lower(trim(raw))
    local w1, rest = string.match(s, "^(%a+)%s+(.+)$")
    while w1 and LEAD_WORDS[w1] do
        s = trim(rest)
        w1, rest = string.match(s, "^(%a+)%s+(.+)$")
    end
    return s
end

local function getQuantity()
    local nlu = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.NLU or nil
    if nlu and nlu.Quantity then return nlu.Quantity end
    local ok, mod = pcall(require, "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticQuantity")
    return ok and mod or nil
end

local function getLexicon()
    local ce = PsychopatzCore and PsychopatzCore.ConvoEngine or nil
    local lex = ce and ce.LexiconRegistry or nil
    if not lex then
        local ok, mod = pcall(require, "PsychopatzCore/ConvoEngine/Social/LexiconRegistry")
        if ok and type(mod) == "table" then lex = mod end
    end
    if lex and type(lex.LookupToken) == "function" and lex.LookupToken("needs_and_actions", "item", "EN") == nil then
        pcall(require, "PsychopatzCore/Definitions/Lexicons/LoadBuiltins")
    end
    return lex
end

local function getWorldCatalog()
    local ce = PNC and PNC.ConvoEngine or nil
    if ce and ce.WorldTargetCatalog then return ce.WorldTargetCatalog end
    local ok, mod = pcall(require, "PNC/ConvoEngine/PNC_SemanticWorldTargetCatalog")
    return ok and mod or nil
end

local function isGenericAllWord(word)
    if word == "" or word == "all" or word == "everything" or word == "loot" or word == "supplies" then return true end
    local lex = getLexicon()
    local hit = lex and type(lex.LookupToken) == "function" and lex.LookupToken("needs_and_actions", word, "EN") or nil
    return type(hit) == "table" and hit.canonical == "any_item"
end

local function parseFilterAndQuantity(raw, extQty)
    if type(raw) == "table" then raw = raw.text or raw.value or raw.rawText or "" end
    if type(raw) ~= "string" then return "all", extQty or "all" end
    local cleaned = string.lower(trim(raw))
    if cleaned == "" then return "all", extQty or "all" end
    local qtyMod = getQuantity()
    if qtyMod and type(qtyMod.Parse) == "function" then
        local parsed = qtyMod.Parse(cleaned)
        local qty = extQty or parsed.quantity or "all"
        local item = parsed.item or ""
        local singular = parsed.singular ~= "" and parsed.singular or item
        if item == "" or isGenericAllWord(item) or isGenericAllWord(singular) then
            return "all", parsed.isAll and "all" or qty
        end
        return singular, qty
    end
    if isGenericAllWord(cleaned) then return "all", extQty or "all" end
    return cleaned, extQty or "all"
end

local function isContainerTarget(word)
    if type(word) ~= "string" or word == "" then return false end
    local cat = getWorldCatalog()
    return cat ~= nil and type(cat.IsContainerTarget) == "function" and cat.IsContainerTarget(word) == true
end

local HOME_WORDS = { home = true, base = true, safehouse = true, camp = true }

local function buildTargetSpec(rawTarget)
    if type(rawTarget) == "table" then
        local copy = {}
        for k, v in pairs(rawTarget) do copy[k] = v end
        local fields = { copy.kind, copy.concept, copy.id, copy.value, copy.text, copy.label }
        for i = 1, #fields do
            local fv = string.lower(tostring(fields[i] or ""))
            if HOME_WORDS[fv] then
                copy.kind = "home"
                copy.text = copy.text or fv
                return copy
            end
        end
        local txt = copy.text or copy.label or copy.id
        if txt and not copy.kind then
            local cat = getWorldCatalog()
            copy.kind = (cat and type(cat.ResolveKind) == "function" and cat.ResolveKind(txt)) or "object"
        end
        return copy
    end
    local s = stripLeadingWords(rawTarget)
    if s == "" then return nil end
    if s == "home" or s == "base" or s == "safehouse" or s == "camp" then
        return { kind = "home", text = s }
    end
    local cat = getWorldCatalog()
    local resolvedKind = cat and type(cat.ResolveKind) == "function" and cat.ResolveKind(s) or nil
    return { kind = resolvedKind or "object", text = s }
end

local function moveStepFor(targetSpec, targetKind)
    local tk = targetKind or (type(targetSpec) == "table" and targetSpec.kind == "home" and "home")
        or (type(targetSpec) == "table" and targetSpec.actor and "actor")
        or (type(targetSpec) == "table" and targetSpec.room and "room")
        or (type(targetSpec) == "table" and targetSpec.x and "coords") or "object"
    return { primitive = "MOVE", kind = "MOVE_TO", targetKind = tk, target = targetSpec, speed = "walk" }
end

local function extractExcludeFilter(ir)
    local ext = type(ir.extensions) == "table" and ir.extensions or nil
    local ex = (ext and ext.excludeFilter) or ir.excludeFilter
    return (type(ex) == "string" and trim(ex) ~= "") and string.lower(trim(ex)) or nil
end

local function compilePickup(ir)
    local ext = type(ir.extensions) == "table" and ir.extensions or {}
    local filter, qty = parseFilterAndQuantity(ir.object, ext.quantity)
    local excludeFilter = extractExcludeFilter(ir)
    local container = ir.source or ir.destination or (type(ir.target) == "string" and ir.target or nil)
    if type(container) == "string" then
        container = stripLeadingWords(container)
        if container == "" then container = nil end
    end
    if not container and isContainerTarget(filter) then
        container, filter = filter, "all"
    end
    if container then
        local targetSpec = buildTargetSpec(container)
        return {
            moveStepFor(targetSpec, "object"),
            {
                primitive = "TRANSFER", kind = "PICKUP", direction = "take",
                source = targetSpec and targetSpec.kind ~= "object" and targetSpec.kind or container,
                sourceText = container, target = targetSpec,
                itemFilter = filter, filter = filter, excludeFilter = excludeFilter,
                quantity = qty, includeGround = false, includeContainers = true,
            },
        }
    end
    return {
        {
            primitive = "TRANSFER", kind = "PICKUP", direction = "take",
            itemFilter = filter, filter = filter, excludeFilter = excludeFilter,
            quantity = qty, areaScope = ext.areaScope, includeGround = true, includeContainers = true,
        },
    }
end

local function compileUseItem(ir, defaultFilter, modeOverride)
    local filter = ir.object and select(1, parseFilterAndQuantity(ir.object)) or defaultFilter or "all"
    local targetActor = type(ir.target) == "string" and ir.target or nil
    local steps = {}
    if targetActor and targetActor ~= "" and targetActor ~= "self" and targetActor ~= "yourself" then
        steps[#steps + 1] = moveStepFor({ actor = targetActor, text = targetActor }, "actor")
    end
    steps[#steps + 1] = {
        primitive = "USE_ITEM", kind = "USE_ITEM",
        mode = modeOverride or (filter == "medical" and "heal" or "consume"),
        itemFilter = filter, filter = filter, targetActor = targetActor,
    }
    return steps
end

local function compileMove(ir)
    local rawTarget = ir.target or ir.destination
    if rawTarget == nil then
        local act = string.upper(tostring(ir.action or ""))
        local pat = type(ir.provenance) == "table" and tostring(ir.provenance.pattern or "") or ""
        local raw = string.lower(tostring(ir.normalizedText or ir.rawText or ""))
        if act == "GO_HOME" or act == "RETURN_HOME" or pat == "pnc.command.go_home"
            or string.find(raw, "%f[%a]home%f[%A]") ~= nil
            or string.find(raw, "%f[%a]safehouse%f[%A]") ~= nil
            or string.find(raw, "%f[%a]base%f[%A]") ~= nil
        then
            rawTarget = "home"
        end
    end
    local targetSpec = buildTargetSpec(rawTarget)
    return targetSpec and { moveStepFor(targetSpec) } or {}
end

local function compileStore(ir)
    local ext = type(ir.extensions) == "table" and ir.extensions or {}
    local filter, qty = parseFilterAndQuantity(ir.object, ext.quantity)
    local dest = ir.destination or (type(ir.target) == "string" and ir.target or nil)
    if not dest then return {} end
    local targetSpec = buildTargetSpec(dest)
    return {
        moveStepFor(targetSpec, "object"),
        {
            primitive = "TRANSFER", kind = "STORE", direction = "store",
            dest = targetSpec and targetSpec.text or stripLeadingWords(dest),
            target = targetSpec, itemFilter = filter, filter = filter,
            excludeFilter = extractExcludeFilter(ir), quantity = qty,
        },
    }
end

local function compileInteract(ir)
    local ext = type(ir.extensions) == "table" and ir.extensions or {}
    local raw = string.lower(tostring(ir.normalizedText or ir.rawText or ""))
    local op = "toggle"
    if string.find(raw, "%f[%a]close%f[%A]") or string.find(raw, "%f[%a]shut%f[%A]") then op = "close"
    elseif string.find(raw, "%f[%a]open%f[%A]") then op = "open"
    elseif string.find(raw, "%f[%a]unbarricade%f[%A]") then op = "unbarricade"
    elseif string.find(raw, "%f[%a]barricade%f[%A]") or string.find(raw, "board%s+up") then op = "barricade"
    elseif string.find(raw, "%f[%a]unlock%f[%A]") then op = "unlock"
    elseif string.find(raw, "%f[%a]lock%f[%A]") then op = "lock"
    elseif string.find(raw, "%f[%a]refuel%f[%A]") then op = "refuel"
    elseif string.find(raw, "%f[%a]repair%f[%A]") or string.find(raw, "%f[%a]fix%f[%A]") then op = "repair"
    elseif string.find(raw, "%f[%a]off%f[%A]") or string.find(raw, "%f[%a]extinguish%f[%A]") then op = "turn_off"
    elseif string.find(raw, "%f[%a]on%f[%A]") then op = "turn_on" end
    local rawTarget = type(ir.target) == "string" and ir.target or (type(ir.object) == "string" and ir.object or nil)
    local targetSpec = rawTarget and buildTargetSpec(rawTarget) or nil
    local steps = {}
    if targetSpec and not ext.areaScope then steps[#steps + 1] = moveStepFor(targetSpec) end
    steps[#steps + 1] = {
        primitive = "WORLD_OP", kind = "INTERACT", op = op,
        target = targetSpec, targetRef = targetSpec, areaScope = ext.areaScope,
    }
    return steps
end

function Actions.RegisterDefaults(Compiler)
    Compiler.RegisterActionCompiler("MOVE_TO", compileMove)
    Compiler.RegisterActionCompiler("MOVE", compileMove)
    Compiler.RegisterActionCompiler("GO", compileMove)
    Compiler.RegisterActionCompiler("GO_HOME", compileMove)
    Compiler.RegisterActionCompiler("RETURN_HOME", compileMove)
    Compiler.RegisterActionCompiler("FETCH", compilePickup)
    Compiler.RegisterActionCompiler("PICKUP", compilePickup)
    Compiler.RegisterActionCompiler("SCAVENGE", compilePickup)
    Compiler.RegisterActionCompiler("STORE", compileStore)
    Compiler.RegisterActionCompiler("INTERACT", compileInteract)

    Compiler.RegisterActionCompiler("WAIT_AT", function(ir)
        local t = buildTargetSpec(ir.target or (ir.extensions and ir.extensions.anchor))
        if not t then return { { primitive = "HOLD", kind = "WAIT", mode = "wait" } } end
        return { moveStepFor(t), { primitive = "HOLD", kind = "WAIT", mode = "wait", anchor = t } }
    end)
    Compiler.RegisterActionCompiler("STAY", function(ir)
        local a = ir and (ir.target or (ir.extensions and ir.extensions.anchor)) or nil
        return { { primitive = "HOLD", kind = "WAIT", mode = "wait", anchor = a and buildTargetSpec(a) or nil } }
    end)
    Compiler.RegisterActionCompiler("FOLLOW", function() return { { primitive = "HOLD", kind = "FOLLOW", mode = "follow" } } end)
    Compiler.RegisterActionCompiler("CAMP", function() return { { primitive = "HOLD", kind = "CAMP", mode = "camp" } } end)
    Compiler.RegisterActionCompiler("GUARD", function(ir)
        if type(ir.target) == "string" and trim(ir.target) ~= "" then
            local t = buildTargetSpec(ir.target)
            return { moveStepFor(t), { primitive = "HOLD", kind = "GUARD", mode = "guard", target = t, anchor = t } }
        end
        return { { primitive = "HOLD", kind = "GUARD", mode = "guard" } }
    end)

    Compiler.RegisterActionCompiler("SIT", function() return { { primitive = "POSTURE", kind = "POSTURE", pose = "sit" } } end)
    Compiler.RegisterActionCompiler("STAND", function() return { { primitive = "POSTURE", kind = "POSTURE", pose = "stand" } } end)
    Compiler.RegisterActionCompiler("POSTURE", function(ir)
        local raw = string.lower(tostring(ir.normalizedText or ir.rawText or "sit"))
        local pose = string.find(raw, "%f[%a]stand%f[%A]") and "stand"
            or ((string.find(raw, "%f[%a]crouch%f[%A]") or string.find(raw, "%f[%a]sneak%f[%A]")) and "sneak")
            or (string.find(raw, "%f[%a]sleep%f[%A]") and "sleep") or "sit"
        return { { primitive = "POSTURE", kind = "POSTURE", pose = pose } }
    end)

    Compiler.RegisterActionCompiler("EQUIP", function(ir)
        local filter = select(1, parseFilterAndQuantity(ir.object))
        local raw = string.lower(tostring(ir.normalizedText or ir.rawText or ""))
        local unequip = string.find(raw, "%f[%a]holster%f[%A]") ~= nil or string.find(raw, "%f[%a]unequip%f[%A]") ~= nil
        return { { primitive = "USE_ITEM", kind = "EQUIP", mode = unequip and "unequip" or "equip", itemFilter = filter, filter = filter, unequip = unequip } }
    end)
    Compiler.RegisterActionCompiler("GIVE", function(ir)
        local ext = type(ir.extensions) == "table" and ir.extensions or {}
        local filter, qty = parseFilterAndQuantity(ir.object, ext.quantity or "one")
        local recipient = ir.recipient or ir.target
        local steps = {}
        if recipient then steps[#steps + 1] = moveStepFor({ actor = recipient, text = tostring(recipient) }, "actor") end
        steps[#steps + 1] = { primitive = "TRANSFER", kind = "GIVE", direction = "give", dest = recipient, recipient = recipient, itemFilter = filter, filter = filter, quantity = qty }
        return steps
    end)
    Compiler.RegisterActionCompiler("DROP", function(ir)
        local ext = type(ir.extensions) == "table" and ir.extensions or {}
        local filter, qty = parseFilterAndQuantity(ir.object, ext.quantity or "all")
        return { { primitive = "TRANSFER", kind = "DROP", direction = "drop", itemFilter = filter, filter = filter, quantity = qty } }
    end)

    Compiler.RegisterActionCompiler("USE_ITEM", function(ir)
        local raw = string.lower(tostring(ir.normalizedText or ir.rawText or ""))
        local def, mode = "all", "consume"
        if string.find(raw, "%f[%a]eat%f[%A]") then def = "food"
        elseif string.find(raw, "%f[%a]drink%f[%A]") then def = "water"
        elseif string.find(raw, "%f[%a]reload%f[%A]") or string.find(raw, "%f[%a]refill%f[%A]") then def, mode = "ammo", "refill"
        elseif string.find(raw, "%f[%a]read%f[%A]") then def, mode = "book", "read" end
        return compileUseItem(ir, def, mode)
    end)
    Compiler.RegisterActionCompiler("EAT", function(ir) return compileUseItem(ir, "food", "consume") end)
    Compiler.RegisterActionCompiler("DRINK", function(ir) return compileUseItem(ir, "water", "consume") end)
    Compiler.RegisterActionCompiler("HEAL", function(ir) return compileUseItem(ir, "medical", "heal") end)

    Compiler.RegisterActionCompiler("VEHICLE", function(ir)
        local raw = string.lower(tostring(ir.normalizedText or ir.rawText or ""))
        local op = (string.find(raw, "%f[%a]exit%f[%A]") or string.find(raw, "get%s+out")) and "exit" or "board"
        local ref = buildTargetSpec(ir.target or "vehicle")
        return { { primitive = "VEHICLE", kind = "VEHICLE", op = op, vehicleRef = ref, target = ref } }
    end)
    Compiler.RegisterActionCompiler("BOARD_VEHICLE", function(ir)
        local ref = buildTargetSpec(ir.target or "vehicle")
        return { { primitive = "VEHICLE", kind = "VEHICLE", op = "board", vehicleRef = ref, target = ref } }
    end)
    Compiler.RegisterActionCompiler("EXIT_VEHICLE", function(ir)
        local ref = buildTargetSpec(ir.target or "vehicle")
        return { { primitive = "VEHICLE", kind = "VEHICLE", op = "exit", vehicleRef = ref, target = ref } }
    end)
    Compiler.RegisterActionCompiler("HOLD_FIRE", function() return { { primitive = "COMBAT_STANCE", kind = "ENGAGE", mode = "hold_fire" } } end)
    Compiler.RegisterActionCompiler("ATTACK", function(ir) return { { primitive = "COMBAT_STANCE", kind = "ENGAGE", mode = "engage", target = ir.target, targetRef = ir.target } } end)
    Compiler.RegisterActionCompiler("RETREAT", function() return { { primitive = "COMBAT_STANCE", kind = "ENGAGE", mode = "retreat" } } end)
    Compiler.RegisterActionCompiler("EMOTE", function(ir)
        local emote = string.match(string.lower(tostring(ir.normalizedText or ir.rawText or "dance")), "%f[%a](dance|wave|salute|clap|cheer)%f[%A]") or "dance"
        return { { primitive = "EMOTE", kind = "EMOTE", emoteID = emote, emote = emote, targetActor = ir.target } }
    end)
    Compiler.RegisterActionCompiler("SOCIAL_ACT", function(ir) return { { primitive = "SOCIAL_ACT", kind = "SOCIAL_ACT", actID = tostring(ir.subject or "greet"), targetActor = ir.target, topic = ir.topic } } end)
    Compiler.RegisterActionCompiler("TRADE_OP", function(ir) return { { primitive = "TRADE_OP", kind = "TRADE_OP", op = tostring(ir.subject or "open"), category = ir.object } } end)
    Compiler.RegisterActionCompiler("CONTROL", function(ir)
        local raw = string.lower(tostring(ir.normalizedText or ir.rawText or ""))
        local op = string.find(raw, "pause") and "pause" or (string.find(raw, "resume") and "resume" or "cancel")
        return { { primitive = "CONTROL", kind = "CONTROL", op = op } }
    end)
end

return Actions
