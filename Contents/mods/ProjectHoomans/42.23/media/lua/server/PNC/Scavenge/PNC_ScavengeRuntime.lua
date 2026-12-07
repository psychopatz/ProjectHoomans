-- Server runtime & command handler for world-item scavenge policy.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

require "PNC/Scavenge/PNC_ScavengePolicy"
require "PNC/Scavenge/PNC_WorldLoot_Policy"
require "PNC/Scavenge/PNC_WorldLoot_Scanner"
require "PNC/Scavenge/PNC_WorldLoot_Transfer"
require "PNC/Scavenge/PNC_Behavior_Loot"
require "PNC/ConvoEngine/Beats/PNC_SemanticBeats_WorldLoot"

PNC = PNC or {}
PNC.ScavengeRuntime = PNC.ScavengeRuntime or {}

local Runtime = PNC.ScavengeRuntime
local Policy = PNC.ScavengePolicy

function Runtime.HandleRequest(player, args)
    args = type(args) == "table" and args or {}
    if not player then return false, "player_required" end
    local action = tostring(args.action or "request_policy")

    if action == "request_policy" then
        return true, "policy_snapshot", Policy.Snapshot(player)
    elseif action == "set_enabled" then
        local ok, reason = Policy.SetEnabled(player, args.enabled == true)
        if not ok then return false, reason end
        return true, "scavenge_enabled_updated", Policy.Snapshot(player)
    elseif action == "set_category" then
        local ok, reason = Policy.SetCategory(player, args.categoryId, args.enabled == true)
        if not ok then return false, reason end
        return true, "scavenge_category_updated", Policy.Snapshot(player)
    elseif action == "set_categories" then
        local ok, reason = Policy.SetCategories(player, args.categories)
        if not ok then return false, reason end
        return true, "scavenge_categories_updated", Policy.Snapshot(player)
    elseif action == "set_preferences" then
        local ok, reason = Policy.SetPreferences(player, args.sourcePolicy or args.preferences)
        if not ok then return false, reason end
        return true, "preferences_updated", Policy.Snapshot(player)
    elseif action == "set_auto_grab" or action == "remove_auto_grab" then
        local ok, reason = Policy.SetAutoGrab(player, args.fullType,
            action == "set_auto_grab" and args.enabled == true)
        if not ok then return false, reason end
        return true, "auto_grab_updated", Policy.Snapshot(player)
    elseif action == "request_npc_policy" then
        local npcId = tostring(args.npcId or "")
        if npcId == "" then return false, "npc_id_required" end
        local snap, reason = Policy.GetNpcSnapshot(npcId)
        if not snap then return false, reason end
        return true, "npc_policy_snapshot", snap
    elseif action == "set_npc_category" then
        local ok, result = Policy.SetNpcCategory(args.npcId, args.categoryId, args.enabled == true)
        if not ok then return false, result end
        return true, "npc_scavenge_category_updated", result
    elseif action == "set_npc_categories" then
        local ok, result = Policy.SetNpcCategories(args.npcId, args.categories)
        if not ok then return false, result end
        return true, "npc_scavenge_categories_updated", result
    elseif action == "set_npc_preferences" then
        local ok, result = Policy.SetNpcPreferences(args.npcId, args.sourcePolicy or args.preferences)
        if not ok then return false, result end
        local npcId = tostring(args.npcId or "")
        local rec = npcId ~= "" and PNC.Registry and PNC.Registry.Get and PNC.Registry.Get(npcId) or nil
        if rec and type(result) == "table" and type(result.preferences) == "table" then
            rec.opportunisticLootEnabled = result.preferences.opportunisticScavenge == true
            if PNC.Registry.MarkDirty then
                pcall(PNC.Registry.MarkDirty, npcId, "opportunistic_loot_toggle")
            end
        end
        return true, "npc_preferences_updated", result
    elseif action == "apply_npc_policy_to_all" then
        local ok, result = Policy.ApplyNpcPolicyToAll(args.npcId, args.targetNpcIds)
        if not ok then return false, result end
        if type(result) == "table" and type(result.npcs) == "table"
            and PNC.Registry and PNC.Registry.Get
        then
            for id, snap in pairs(result.npcs) do
                local rec = PNC.Registry.Get(id)
                if rec and type(snap) == "table" and type(snap.preferences) == "table" then
                    rec.opportunisticLootEnabled = snap.preferences.opportunisticScavenge == true
                end
            end
        end
        return true, "npc_policy_applied_to_all", result
    elseif action == "set_npc_loot_enabled" then
        local npcId = tostring(args.npcId or "")
        local rec = npcId ~= "" and PNC.Registry and PNC.Registry.Get and PNC.Registry.Get(npcId) or nil
        if not rec then return false, "npc_not_found" end
        local enabled = args.enabled == true
        rec.opportunisticLootEnabled = enabled
        local snap = Policy.GetNpcSnapshot(npcId)
        if type(snap) == "table" then
            local prefs = type(snap.preferences) == "table" and snap.preferences or {}
            prefs.opportunisticScavenge = enabled
            local okP, updated = Policy.SetNpcPreferences(npcId, prefs)
            if okP and type(updated) == "table" then
                updated.opportunisticLootEnabled = enabled
                snap = updated
            end
        end
        if PNC.Registry.MarkDirty then
            pcall(PNC.Registry.MarkDirty, npcId, "opportunistic_loot_toggle")
        end
        return true, "npc_loot_toggle_updated", snap or {
            npcId = npcId,
            opportunisticLootEnabled = rec.opportunisticLootEnabled,
        }
    elseif action == "loot_container" then
        local x = tonumber(args.x)
        local y = tonumber(args.y)
        local z = tonumber(args.z) or 0
        if not x or not y then return false, "container_coords_required" end
        local nowMs = PNC.Core and PNC.Core.Now and PNC.Core.Now() or 0
        local ownerUsername = player.getUsername and tostring(player:getUsername() or "") or ""
        local ownerOnlineID = player.getOnlineID and tonumber(player:getOnlineID()) or nil
        local candidates = {}
        local fullCandidates = {}
        local wl = PNC.WorldLoot
        local registry = PNC.Registry
        if registry and type(registry.ForEach) == "function" then
            registry.ForEach(function(rec)
                if type(rec) == "table" and rec.alive ~= false
                    and rec.presenceState == (PNC.Const and PNC.Const.PRESENCE_LIVE or "live")
                then
                    local order = type(rec.orderSpec) == "table" and rec.orderSpec or nil
                    local isFollow = order and tostring(order.kind or "")
                        == tostring(PNC.Const and PNC.Const.ORDER_FOLLOW or "follow")
                    local owned = false
                    if ownerOnlineID ~= nil
                        and tonumber(rec.ownerOnlineID or (order and order.ownerOnlineID)) == ownerOnlineID
                    then
                        owned = true
                    elseif ownerUsername ~= ""
                        and tostring(rec.ownerUsername or (order and order.ownerUsername) or "") == ownerUsername
                    then
                        owned = true
                    elseif rec.recruited == true then
                        owned = true
                    end
                    if isFollow and owned then
                        local dx = (tonumber(rec.x) or 0) - x
                        local dy = (tonumber(rec.y) or 0) - y
                        local distSq = dx * dx + dy * dy
                        if distSq <= (24 * 24) then
                            local remCap = (wl and type(wl.GetRemainingCapacity) == "function")
                                and wl.GetRemainingCapacity(rec) or 10
                            if remCap > 0.1 then
                                candidates[#candidates + 1] = { rec = rec, cap = remCap, distSq = distSq }
                            else
                                fullCandidates[#fullCandidates + 1] = { rec = rec, distSq = distSq }
                            end
                        end
                    end
                end
            end)
        end
        if #candidates == 0 then
            if #fullCandidates > 0 then
                local closest = fullCandidates[1]
                for i = 2, #fullCandidates do
                    if fullCandidates[i].distSq < closest.distSq then
                        closest = fullCandidates[i]
                    end
                end
                local beats = PNC.ConvoEngine and PNC.ConvoEngine.DialogueBeats or nil
                if beats and type(beats.EmitWorldLootPackFull) == "function" then
                    pcall(beats.EmitWorldLootPackFull, closest.rec, player, nowMs)
                end
                return false, "squad_inventory_full"
            end
            return false, "no_following_companions"
        end
        -- Insertion-sort by highest remaining capacity first (O(N) for small squads, zero recursion)
        for i = 2, #candidates do
            local cur = candidates[i]
            local j = i - 1
            while j >= 1 and (candidates[j].cap < cur.cap
                or (candidates[j].cap == cur.cap and candidates[j].distSq > cur.distSq))
            do
                candidates[j + 1] = candidates[j]
                j = j - 1
            end
            candidates[j + 1] = cur
        end
        local orderId = string.format("%d:%d:%d:%d", math.floor(x), math.floor(y), math.floor(z), math.floor(nowMs))
        local assigned = {}
        for i = 1, #candidates do
            local rec = candidates[i].rec
            PNC.BehaviorLoot.AssignContainerOrder(rec, {
                orderId = orderId,
                x = x,
                y = y,
                z = z,
                objectIndex = tonumber(args.objectIndex),
                containerType = args.containerType,
                containerName = args.containerName,
                filter = args.filter,
                requestedBy = ownerUsername,
            }, nowMs)
            assigned[#assigned + 1] = rec
        end
        -- Ack / empty / no-usable dialogue is emitted on the first BehaviorLoot.Tick
        -- (deduplicated per orderId) so companions never cheer before discovering
        -- the container is empty or holds no matching items.
        local mergedCategories = {}
        local enabledCatCount = 0
        for i = 1, #assigned do
            local rec = assigned[i]
            local snap = Policy and type(Policy.GetNpcSnapshot) == "function"
                and Policy.GetNpcSnapshot(rec.id) or nil
            local cats = snap and snap.categories or nil
            if type(cats) == "table" then
                for k, v in pairs(cats) do
                    if v == true and not mergedCategories[k] then
                        mergedCategories[k] = true
                        enabledCatCount = enabledCatCount + 1
                    end
                end
            end
        end
        return true, "squad_loot_dispatched", {
            assignedCount = #assigned,
            containerName = tostring(args.containerName or args.containerType or "container"),
            categories = mergedCategories,
            enabledCategoryCount = enabledCatCount,
        }
    end
    return false, "scavenge_action_invalid"
end

return Runtime
