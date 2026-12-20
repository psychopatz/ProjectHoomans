local CoreTradeEndpoint = require "PsychopatzCore/UI/Inventory/PsychopatzTradeEndpoint"
local Endpoint = PNC.InventoryTransferEndpoint

function Endpoint.Trade(traderID, options)
    return CoreTradeEndpoint.New(traderID, options)
end

return Endpoint
