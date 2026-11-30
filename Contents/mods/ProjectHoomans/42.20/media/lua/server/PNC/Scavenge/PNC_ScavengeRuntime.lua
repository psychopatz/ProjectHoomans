-- Server runtime & command handler for world-item scavenge policy.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

require "PNC/Scavenge/PNC_ScavengePolicy"
require "PNC/Scavenge/PNC_WorldLoot_Policy"
require "PNC/Scavenge/PNC_WorldLoot_Scanner"
require "PNC/Scavenge/PNC_WorldLoot_Transfer"
require "PNC/Scavenge/PNC_Behavior_Loot"
require "PNC/Semantics/Beats/PNC_SemanticBeats_WorldLoot"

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
    elseif action == "set_npc_loot_enabled" then
        local npcId = tostring(args.npcId or "")
        local rec = npcId ~= "" and PNC.Registry and PNC.Registry.Get and PNC.Registry.Get(npcId) or nil
        if not rec then return false, "npc_not_found" end
        rec.opportunisticLootEnabled = args.enabled == true
        if PNC.Registry.MarkDirty then
            pcall(PNC.Registry.MarkDirty, npcId, "opportunistic_loot_toggle")
        end
        return true, "npc_loot_toggle_updated", {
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
        local assigned = {}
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
                        if (dx * dx + dy * dy) <= (24 * 24) then
                            local orderId = string.format("%d:%d:%d:%d", math.floor(x), math.floor(y), math.floor(z), math.floor(nowMs))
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
                    end
                end
            end)
        end
        if #assigned == 0 then
            return false, "no_following_companions"
        end
        -- Ack / empty / no-usable dialogue is emitted on the first BehaviorLoot.Tick
        -- (deduplicated per orderId) so companions never cheer before discovering
        -- the container is empty or holds no matching items.
        return true, "squad_loot_dispatched", {
            assignedCount = #assigned,
            containerName = tostring(args.containerName or args.containerType or "container"),
        }
    end
    return false, "scavenge_action_invalid"
end

return Runtime
