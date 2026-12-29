-- Consolidated item/consumable/need concept registration hydrated from Core LexiconRegistry (S5).
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}
local Internal = PNC.ConvoEngine.Catalog and PNC.ConvoEngine.Catalog.Internal
if type(Internal) ~= "table" then error("semantic catalog item concepts require Catalog.Internal") end
local registerConcept = Internal.RegisterConcept
if type(registerConcept) ~= "function" then error("semantic catalog item concepts require RegisterConcept") end
local cachedLexReg = nil
local builtinsLoaded = false

local function resolveLexiconRegistry()
    if not cachedLexReg then
        cachedLexReg = PsychopatzCore and PsychopatzCore.ConvoEngine
            and PsychopatzCore.ConvoEngine.LexiconRegistry or nil
        if not cachedLexReg then
            local okL, modL = pcall(require, "PsychopatzCore/ConvoEngine/Social/LexiconRegistry")
            if okL and type(modL) == "table" then cachedLexReg = modL end
        end
    end
    if not builtinsLoaded then
        builtinsLoaded = true
        pcall(require, "PsychopatzCore/Definitions/Lexicons/LoadBuiltins")
    end
    return cachedLexReg
end

local function hydrateConcept(registerConcept, domain, canonical, id, fallbackAliases, priority)
    local lexReg = resolveLexiconRegistry()
    local aliases = fallbackAliases
    if lexReg and type(lexReg.ListEntries) == "function" then
        local entries = lexReg.ListEntries(domain, "EN")
        if type(entries) == "table" then
            for i = 1, #entries do
                local e = entries[i]
                if type(e) == "table" and e.canonical == canonical and type(e.aliases) == "table" and #e.aliases > 0 then
                    aliases = e.aliases
                    break
                end
            end
        end
    end
    return registerConcept(id, aliases, priority)
end

function Internal.RegisterItemConcepts()
    hydrateConcept(registerConcept, "consumables_and_food", "water", "WATER", nil)
    hydrateConcept(registerConcept, "consumables_and_food", "beverage", "BEVERAGE", nil, 4)
    hydrateConcept(registerConcept, "consumables_and_food", "food", "FOOD", nil)
    hydrateConcept(registerConcept, "consumables_and_food", "seafood", "SEAFOOD", nil, 4)
    hydrateConcept(registerConcept, "consumables_and_food", "fruit", "FRUIT", nil, 4)
    hydrateConcept(registerConcept, "consumables_and_food", "vegetable", "VEGETABLE", nil, 4)
    hydrateConcept(registerConcept, "consumables_and_food", "meat", "MEAT", nil, 4)
    hydrateConcept(registerConcept, "consumables_and_food", "coffee", "COFFEE", nil, 4)
    hydrateConcept(registerConcept, "consumables_and_food", "tea", "TEA", nil, 4)
    hydrateConcept(registerConcept, "consumables_and_food", "milk", "MILK", nil, 4)
    hydrateConcept(registerConcept, "consumables_and_food", "soda", "SODA", nil, 4)
    hydrateConcept(registerConcept, "consumables_and_food", "beer", "BEER", nil, 4)
    hydrateConcept(registerConcept, "consumables_and_food", "wine", "WINE", nil, 4)
    hydrateConcept(registerConcept, "consumables_and_food", "juice", "JUICE", nil, 4)
    hydrateConcept(registerConcept, "items_and_gear", "seed", "SEED", nil, 4)
    hydrateConcept(registerConcept, "items_and_gear", "fuel", "FUEL", nil, 4)
    hydrateConcept(registerConcept, "items_and_gear", "liquid", "LIQUID", nil, 3)
    hydrateConcept(registerConcept, "items_and_gear", "miscellaneous", "MISCELLANEOUS", nil, 3)
    hydrateConcept(registerConcept, "items_and_gear", "memento", "MEMENTO", nil, 3)
    hydrateConcept(registerConcept, "items_and_gear", "weapon", "WEAPON", nil, 3)
    hydrateConcept(registerConcept, "items_and_gear", "firearm", "FIREARM", nil, 4)
    hydrateConcept(registerConcept, "items_and_gear", "rifle", "RIFLE", nil, 5)
    hydrateConcept(registerConcept, "items_and_gear", "handgun", "HANDGUN", nil, 5)
    hydrateConcept(registerConcept, "items_and_gear", "shotgun", "SHOTGUN", nil, 5)
    hydrateConcept(registerConcept, "items_and_gear", "ammunition", "AMMUNITION", nil, 3)
    hydrateConcept(registerConcept, "items_and_gear", "tool", "TOOL", nil, 3)
    hydrateConcept(registerConcept, "items_and_gear", "container", "CONTAINER", nil, 3)
    hydrateConcept(registerConcept, "items_and_gear", "clothing", "CLOTHING", nil, 3)
    registerConcept("HUNGER", { "hungry", "starving", "famished" }, 5)
    registerConcept("THIRST", { "thirsty", "parched" }, 5)
    registerConcept("FATIGUE", { "tired", "exhausted", "sleepy", "worn out" }, 5)
    hydrateConcept(registerConcept, "items_and_gear", "resource", "RESOURCE", nil, 3)
    hydrateConcept(registerConcept, "items_and_gear", "medicine", "MEDICINE", nil, 3)
    hydrateConcept(registerConcept, "items_and_gear", "bandage", "BANDAGE", nil, 4)
    hydrateConcept(registerConcept, "items_and_gear", "literature", "LITERATURE", nil, 3)
    hydrateConcept(registerConcept, "items_and_gear", "electronics", "ELECTRONICS", nil, 3)
    hydrateConcept(registerConcept, "items_and_gear", "building", "BUILDING", nil, 3)
    hydrateConcept(registerConcept, "items_and_gear", "gardening", "GARDENING", nil, 3)
    hydrateConcept(registerConcept, "items_and_gear", "cooking_supply", "COOKING_SUPPLY", nil, 3)
    hydrateConcept(registerConcept, "consumables_and_food", "smoking_supply", "SMOKING_SUPPLY", nil, 3)
    hydrateConcept(registerConcept, "items_and_gear", "melee_weapon", "MELEE_WEAPON", nil, 4)
    hydrateConcept(registerConcept, "items_and_gear", "explosive", "EXPLOSIVE", nil, 4)
    hydrateConcept(registerConcept, "items_and_gear", "weapon_part", "WEAPON_PART", nil, 3)
    hydrateConcept(registerConcept, "items_and_gear", "protective_gear", "PROTECTIVE_GEAR", nil, 4)
    hydrateConcept(registerConcept, "items_and_gear", "accessory", "ACCESSORY", nil, 3)
    hydrateConcept(registerConcept, "items_and_gear", "gardening_tool", "GARDENING_TOOL", nil, 3)
    hydrateConcept(registerConcept, "items_and_gear", "carpentry_tool", "CARPENTRY_TOOL", nil, 3)
    hydrateConcept(registerConcept, "items_and_gear", "mechanics_tool", "MECHANICS_TOOL", nil, 3)
    hydrateConcept(registerConcept, "items_and_gear", "fishing_tool", "FISHING_TOOL", nil, 3)
    hydrateConcept(registerConcept, "items_and_gear", "building_furniture", "BUILDING_FURNITURE", nil, 3)
    hydrateConcept(registerConcept, "items_and_gear", "radio", "RADIO", nil, 4)
    hydrateConcept(registerConcept, "items_and_gear", "battery", "BATTERY", nil, 4)
    hydrateConcept(registerConcept, "items_and_gear", "generator", "GENERATOR", nil, 4)
    hydrateConcept(registerConcept, "items_and_gear", "flashlight", "FLASHLIGHT", nil, 4)
    hydrateConcept(registerConcept, "items_and_gear", "skill_book", "SKILL_BOOK", nil, 4)
    hydrateConcept(registerConcept, "items_and_gear", "fertilizer", "FERTILIZER", nil, 3)
    hydrateConcept(registerConcept, "items_and_gear", "compost", "COMPOST", nil, 3)
    hydrateConcept(registerConcept, "items_and_gear", "wood", "WOOD", nil, 3)
    hydrateConcept(registerConcept, "items_and_gear", "metal", "METAL", nil, 3)
    hydrateConcept(registerConcept, "items_and_gear", "paper", "PAPER", nil, 3)
    hydrateConcept(registerConcept, "consumables_and_food", "baking_supply", "BAKING_SUPPLY", nil, 3)
    hydrateConcept(registerConcept, "consumables_and_food", "candy", "CANDY", nil, 3)
    hydrateConcept(registerConcept, "consumables_and_food", "cheese", "CHEESE", nil, 3)
    hydrateConcept(registerConcept, "consumables_and_food", "egg", "EGG", nil, 3)
    hydrateConcept(registerConcept, "consumables_and_food", "herb", "HERB", nil, 3)
    hydrateConcept(registerConcept, "consumables_and_food", "mushroom", "MUSHROOM", nil, 3)
    hydrateConcept(registerConcept, "consumables_and_food", "nut", "NUT", nil, 3)
    hydrateConcept(registerConcept, "consumables_and_food", "pet_food", "PET_FOOD", nil, 3)
    hydrateConcept(registerConcept, "consumables_and_food", "preserved_food", "PRESERVED_FOOD", nil, 3)
    hydrateConcept(registerConcept, "consumables_and_food", "snack", "SNACK", nil, 3)
    hydrateConcept(registerConcept, "consumables_and_food", "spice", "SPICE", nil, 3)
end

return Internal
