-- Registry for colonist-specific tabs exposed by the unified Colony menu.
--
-- Other client modules can register a tab through
-- PNC.ColonistUI.RegisterTab(definition).  The window observes Revision so a
-- tab injected after the window was opened is added on the next layout pass.

local PC_Registry = require "PsychopatzCore/Collections/PC_Registry"
PNC = PNC or {}
PNC.ColonistUI = PNC.ColonistUI or {}

local function _compareSort1(left, right)
    local leftOrder = tonumber(left.order) or 1000
    local rightOrder = tonumber(right.order) or 1000
    if leftOrder == rightOrder then
        return (tonumber(left._sequence) or 0)
            < (tonumber(right._sequence) or 0)
    end
    return leftOrder < rightOrder
end

local ColonistUI = PNC.ColonistUI
local Registry = ColonistUI.TabRegistry or {
    nextSequence = 0,
    Revision = 0,
}
ColonistUI.TabRegistry = Registry
local Store = Registry.Store or PC_Registry.New("pnc.colonist_ui.tabs", {
    onDuplicate = "reject",
    orderBy = _compareSort1,
})
Registry.Store = Store
Registry.byID = Store._entries
Registry.ordered = Store:List()
Registry.nextSequence = Registry.nextSequence or 0
Registry.Revision = tonumber(Registry.Revision) or 0

function Registry.Register(definition)
    if type(definition) ~= "table" then return false end
    local id = tostring(definition.id or "")
    if id == "" or Store:Has(id) then return false end
    Registry.nextSequence = Registry.nextSequence + 1
    definition.id = id
    definition._sequence = Registry.nextSequence
    local ok = Store:Register(id, definition, {
        owner = tostring(definition.owner or "ProjectHoomans"),
    })
    if not ok then return false end
    Registry.ordered = Store:List()
    Registry.Revision = Registry.Revision + 1
    return true
end

function Registry.Get(id)
    return Store:Get(tostring(id or ""))
end

function Registry.All()
    Registry.ordered = Store:List()
    return Registry.ordered
end

function ColonistUI.RegisterTab(definition)
    return Registry.Register(definition)
end

return Registry
