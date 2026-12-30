-- Hoomans compatibility facade over the shared PsychopatzCore map host.
-- Hoomans layers keep their existing registration API while Core owns the
-- single production ISWorldMap hook.

local PC_Registry = require "PsychopatzCore/Collections/PC_Registry"
local Host = require "PsychopatzCore/UI/Map/PsychopatzMapHost"

PNC = PNC or {}
PNC.MapLayers = PNC.MapLayers or {}

local Layers = PNC.MapLayers
local CoreOverlays = Host.Overlays or PsychopatzCore.MapOverlayRegistry

local function coreID(id)
    return "ProjectHoomans:" .. tostring(id or "")
end

local function _compareSort1(left, right)
    local leftOrder = tonumber(left.order) or 100
    local rightOrder = tonumber(right.order) or 100
    if leftOrder == rightOrder then
        return tostring(left.id) < tostring(right.id)
    end
    return leftOrder < rightOrder
end

local Store = Layers.Store or PC_Registry.New("pnc.map_layers", {
    onDuplicate = "replace",
    orderBy = _compareSort1,
})
Layers.Store = Store
Layers.ByID = Store._entries
Layers.Ordered = Store:List()

function Layers.Register(id, definition)
    id = tostring(id or "")
    if id == "" or type(definition) ~= "table"
        or type(definition.render) ~= "function"
    then
        return false
    end

    definition.id = id
    definition.order = tonumber(definition.order) or 100
    Store:Register(id, definition, {
        owner = tostring(definition.owner or "ProjectHoomans"),
        replace = true,
    })
    Layers.Ordered = Store:List()

    return CoreOverlays.Register(coreID(id), {
        order = definition.order,
        enabled = definition.enabled,
        isVisible = definition.isVisible,
        render = function(map)
            local ok, err = pcall(definition.render, map)
            if not ok then
                if PNC.Core and PNC.Core.LogWarn then
                    PNC.Core.LogWarn(
                        "PNC map layer failed id=" .. tostring(id)
                            .. " error=" .. tostring(err)
                    )
                end
                return false
            end
            return true
        end,
        owner = "ProjectHoomans",
    })
end

function Layers.Unregister(id)
    id = tostring(id or "")
    if id == "" or not Store:Unregister(id) then return false end
    Layers.Ordered = Store:List()
    CoreOverlays.Unregister(coreID(id))
    return true
end

-- Retained for focused Hoomans tests and callers that explicitly ask the
-- facade to render. Production ISWorldMap rendering is owned by Core.
function Layers.Render(map)
    for index = 1, #Layers.Ordered do
        local layer = Layers.Ordered[index]
        local visible = layer.enabled ~= false
        if visible and type(layer.isVisible) == "function" then
            local ok, result = pcall(layer.isVisible, map)
            visible = ok and result ~= false
        end
        if visible then
            local ok, err = pcall(layer.render, map)
            if not ok and PNC.Core and PNC.Core.LogWarn then
                PNC.Core.LogWarn(
                    "PNC map layer failed id=" .. tostring(layer.id)
                        .. " error=" .. tostring(err)
                )
            end
        end
    end
end

return Layers
