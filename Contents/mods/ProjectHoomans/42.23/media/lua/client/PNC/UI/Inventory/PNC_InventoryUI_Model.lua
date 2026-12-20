local CoreModel = require "PsychopatzCore/UI/Inventory/PsychopatzInventoryModel"
local TooltipOptions = require "PNC/UI/Inventory/PNC_InventoryUI_CoreTooltipOptions"

PNC = PNC or {}
PNC.InventoryUIModel = CoreModel

CoreModel.SetItemCreator(function(fullType)
    return PNC.Equipment and PNC.Equipment.CreateItem
        and PNC.Equipment.CreateItem(fullType) or nil
end)
CoreModel.SetGiftValidator(function(fullType, item)
    return PNC.Gifts and PNC.Gifts.IsValidItemType
        and PNC.Gifts.IsValidItemType(fullType, item) == true or false
end)
CoreModel.SetTooltipOptionsBuilder(function(item, metadata)
    return TooltipOptions and TooltipOptions.Build
        and TooltipOptions.Build(item, metadata) or {}
end)

require "PNC/UI/Inventory/PNC_InventoryUI_Model/_NPCRows"

return PNC.InventoryUIModel
