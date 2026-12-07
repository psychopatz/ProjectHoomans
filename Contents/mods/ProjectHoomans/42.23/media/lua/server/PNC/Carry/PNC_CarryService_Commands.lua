-- Server-authoritative non-debug transport handler for CMD_CARRY_REQUEST.
--
-- Handles player self-carry, companion carry orders, player Put Down, and
-- companion Put Down identically across SP loopback and Dedicated MP.

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end

PNC = PNC or {}
PNC.CarryService = PNC.CarryService or {}

local CarryService = PNC.CarryService
local Policy = CarryService.Policy
    or require "PNC/Carry/PNC_CarryService_Policy"
local Runtime = CarryService.Runtime
    or require "PNC/Carry/PNC_CarryService_Runtime"
local Commands = CarryService.CommandHandler or {}
CarryService.CommandHandler = Commands

function Commands.HandleRequest(player, args)
    if not player then return false, "player_missing" end
    args = type(args) == "table" and args or {}
    local action = tostring(args.action or "")

    if action == "start_player_carry" then
        return Runtime.StartPlayerCarry(player, args.targetNpcId, {
            style = args.style,
        })
    end

    if action == "order_companion_carry" then
        return Runtime.StartNPCCarry(args.carrierNpcId, args.targetNpcId, {
            forced = true,
            source = "player_order",
            player = player,
            style = args.style,
        })
    end

    if action == "request_drop" then
        local mode = tostring(args.mode or "graceful")
        return Runtime.RequestDrop(player, mode, {
            reason = args.reason or "player_drop_request",
        })
    end

    if action == "order_companion_drop" then
        local carrierId = tostring(args.carrierNpcId or "")
        if carrierId == "" then return false, "carrier_id_missing" end
        local carrierRecord = PNC.Registry and PNC.Registry.Get
            and PNC.Registry.Get(carrierId) or nil
        if not Policy.IsCommandableCompanion(player, carrierRecord) then
            return false, "carrier_not_commandable_companion"
        end
        local mode = tostring(args.mode or "graceful")
        return Runtime.RequestDrop(carrierId, mode, {
            reason = args.reason or "player_ordered_companion_drop",
        })
    end

    return false, "carry_action_unknown"
end

return Commands
