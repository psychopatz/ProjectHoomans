-- Scavenge policy request transport and client category helpers.
PNC = PNC or {}
PNC.Client = PNC.Client or {}

local Client = PNC.Client
local Const = PNC.Const
local Core = PNC.Core

local function defaultLocalCategories()
    local cats = PNC.WorldItemCategories
    local out = cats and cats.Defaults and cats.Defaults(false) or {}
    out.food = true
    return out
end

local function ensureLocalPolicy()
    local state = PNC.Network and PNC.Network.ClientState
    if not state then
        return {
            enabled = true,
            categories = defaultLocalCategories(),
            preferences = { containers = true, floorItems = true, corpses = true, allowStealing = false },
        }
    end
    if not state.scavengePolicy then
        state.scavengePolicy = {
            enabled = true,
            categories = defaultLocalCategories(),
            preferences = { containers = true, floorItems = true, corpses = true, allowStealing = false },
        }
    end
    return state.scavengePolicy
end

function Client.SendScavengeRequest(action, payload)
    local player = getSpecificPlayer and getSpecificPlayer(0) or nil
    if not player then return false, "player_unavailable" end
    local args = Core.DeepCopy(payload or {})
    args.action = tostring(action or "")
    if Core.IsClientOnly and Core.IsClientOnly() then
        if not sendClientCommand then return false, "network_unavailable" end
        sendClientCommand(player, Const.MODULE, Const.CMD_SCAVENGE_REQUEST, args)
        return true, "request_sent"
    end
    local runtime = PNC.ScavengeRuntime
    if not runtime or type(runtime.HandleRequest) ~= "function" then
        return false, "scavenge_runtime_unavailable"
    end
    local ok, reason, snapshot = runtime.HandleRequest(player, args)
    if ok and snapshot and Client.Internal and Client.Internal.ApplyScavengeSnapshot then
        Client.Internal.ApplyScavengeSnapshot(snapshot)
    end
    return ok == true, reason, snapshot
end

function Client.GetScavengePolicy()
    local policy = ensureLocalPolicy()
    local state = PNC.Network and PNC.Network.ClientState
    if state and state.scavengePolicySynced ~= true and state.scavengePolicyRequested ~= true then
        state.scavengePolicyRequested = true
        pcall(Client.SendScavengeRequest, "request_policy", {})
    end
    return policy
end

function Client.SetScavengeEnabled(enabled)
    local policy = ensureLocalPolicy()
    policy.enabled = enabled == true
    return Client.SendScavengeRequest("set_enabled", { enabled = enabled == true })
end

function Client.SetNpcOpportunisticLoot(npcId, enabled)
    if npcId == nil or tostring(npcId) == "" then
        return false, "npc_id_required"
    end
    return Client.SendScavengeRequest("set_npc_loot_enabled", {
        npcId = tostring(npcId),
        enabled = enabled == true,
    })
end

function Client.SetScavengeCategory(categoryId, enabled)
    local policy = ensureLocalPolicy()
    local cats = PNC.WorldItemCategories
    local resolved = cats and cats.ResolveID and cats.ResolveID(categoryId)
        or string.lower(tostring(categoryId or ""))
    if resolved ~= "" then
        policy.categories = policy.categories or {}
        policy.categories[resolved] = enabled == true
    end
    return Client.SendScavengeRequest("set_category", {
        categoryId = resolved,
        enabled = enabled == true,
    })
end

function Client.SetScavengeCategories(categories)
    local policy = ensureLocalPolicy()
    local cats = PNC.WorldItemCategories
    policy.categories = cats and cats.NormalizeCategories
        and cats.NormalizeCategories(categories) or (type(categories) == "table" and categories or {})
    return Client.SendScavengeRequest("set_categories", { categories = policy.categories })
end

function Client.SetScavengePreferences(preferences)
    local policy = ensureLocalPolicy()
    if type(preferences) == "table" then
        policy.preferences = {
            containers = preferences.containers ~= false,
            floorItems = preferences.floorItems ~= false,
            corpses = preferences.corpses ~= false,
        }
    end
    return Client.SendScavengeRequest("set_preferences", { sourcePolicy = policy.preferences })
end

local function activeCategorySummary(policy)
    local cats = type(policy) == "table" and policy.categories or nil
    local wic = PNC.WorldItemCategories
    if wic and type(wic.FormatSummary) == "function" then
        local summary = wic.FormatSummary(cats)
        return summary
    end
    if type(cats) ~= "table" then return nil end
    local enabled = {}
    for _, key in ipairs({ "food", "water", "medical", "weapons", "ammo", "tools", "materials", "clothing" }) do
        if cats[key] == true then enabled[#enabled + 1] = key end
    end
    if #enabled == 0 or #enabled >= 8 then return nil end
    if #enabled == 1 then return enabled[1] end
    if #enabled == 2 then return enabled[1] .. " and " .. enabled[2] end
    local head = {}
    for i = 1, #enabled - 1 do head[i] = enabled[i] end
    return table.concat(head, ", ") .. ", and " .. enabled[#enabled]
end

local function resolveSquadLootPlayerLine(containerLabel, categorySummary, salt)
    local role = categorySummary and "loot_order_player_filtered" or "loot_order_player_all"
    local template = nil
    local catalog = PNC.ConvoEngine and PNC.ConvoEngine.ResponseCatalog or nil
    if catalog and type(catalog.Select) == "function" then
        local okSel, selected = pcall(catalog.Select, "semantic.social.world_loot", {
            role = role,
            combatReactionRole = role,
        }, tostring(salt or containerLabel))
        if okSel and type(selected) == "table" and type(selected.fallback) == "string" and selected.fallback ~= "" then
            template = selected.fallback
        end
    end
    if not template then
        template = categorySummary
            and "Squad, grab the {slot.categories} from this {slot.container}!"
            or "Squad, loot this {slot.container}!"
    end
    local out = string.gsub(template, "{slot%.container}", tostring(containerLabel or "container"))
    out = string.gsub(out, "{slot%.categories}", tostring(categorySummary or "supplies"))
    return out
end

function Client.RequestSquadLootContainer(spec)
    if type(spec) ~= "table" then return false, "container_spec_required" end
    local ok, reason, payload = Client.SendScavengeRequest("loot_container", {
        x = tonumber(spec.x),
        y = tonumber(spec.y),
        z = tonumber(spec.z) or 0,
        objectIndex = tonumber(spec.objectIndex),
        containerType = spec.containerType and tostring(spec.containerType) or nil,
        containerName = spec.containerName and tostring(spec.containerName) or nil,
        filter = spec.filter,
    })
    if ok then
        local player = getSpecificPlayer and getSpecificPlayer(0) or nil
        local speech = PNC.PlayerSpeech
        if player and speech and type(speech.Speak) == "function" then
            local label = string.gsub(string.lower(tostring(spec.containerName or spec.containerType or "container")), "_", " ")
            local summary = activeCategorySummary(Client.GetScavengePolicy())
            local salt = tostring(spec.x or 0) .. ":" .. tostring(spec.y or 0) .. ":" .. tostring(PNC.Core and PNC.Core.Now and PNC.Core.Now() or 0)
            local line = resolveSquadLootPlayerLine(label, summary, salt)
            pcall(speech.Speak, player, line, {
                commandID = "squad_loot_container",
            })
        end
    end
    return ok, reason, payload
end

return PNC.Client
