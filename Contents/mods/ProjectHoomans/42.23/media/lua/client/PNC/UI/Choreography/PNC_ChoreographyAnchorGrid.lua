-- Compatibility and load-order hub for the Puppet Opera anchor grid.
--
-- Keep this public module path and class name stable.  The implementation is
-- split into cohesive UI spokes so callers can continue to use the original
-- Project Zomboid UI class without depending on the internal file layout.

require "ISUI/ISPanel"
require "PsychopatzCore/UI/PsychopatzUI"

PNC = PNC or {}

ISPNCChoreographyAnchorGrid = ISPanel:derive("ISPNCChoreographyAnchorGrid")

-- Load state first, then the pure coordinate contract, then the two runtime
-- surfaces which consume it.  The explicit order keeps PZ's Lua load order
-- deterministic while preserving the original single-module entry point.
do -- [folded from PNC_ChoreographyAnchorGrid_Lifecycle]
-- PZ lifecycle and model binding for the Puppet Opera anchor grid.

local Class = ISPNCChoreographyAnchorGrid

function Class:initialise()
    ISPanel.initialise(self)
    self.background = true
    self.backgroundColor = {
        r = 0.055,
        g = 0.070,
        b = 0.080,
        a = 1,
    }
    self.borderColor = {
        r = 0.22,
        g = 0.30,
        b = 0.34,
        a = 1,
    }
end

function Class:setModel(model)
    self.model = model
end
end
do -- [folded from PNC_ChoreographyAnchorGrid_Geometry]
-- Pure coordinate mapping for the Puppet Opera anchor grid.

local Class = ISPNCChoreographyAnchorGrid

function Class:geometry()
    local width = self:getWidth()
    local height = self:getHeight()
    local cell = math.floor(math.min((width - 24) / 17, (height - 44) / 17))
    cell = math.max(8, math.min(42, cell))
    return cell, math.floor(width / 2), math.floor(height / 2) + 10
end

function Class:graphBounds()
    local cell, centerX, centerY = self:geometry()
    -- Offsets -8..8 are tile centers, so the visible graph has 17 tiles in
    -- each direction and a half-cell border around the outer centers.  The
    -- old 16-cell bounds made the +8 row fall outside the drop target.
    local left = centerX - 8.5 * cell
    local top = centerY - 8.5 * cell
    local size = 17 * cell
    return left, top, left + size, top + size, cell
end

function Class:containsGraphPoint(x, y)
    local left, top, right, bottom = self:graphBounds()
    x = tonumber(x)
    y = tonumber(y)
    return x ~= nil and y ~= nil
        and x >= left and y >= top
        and x < right and y < bottom
end

function Class:cellAt(x, y)
    local cell, centerX, centerY = self:geometry()
    local right = math.floor(((x - centerX) / cell) + 0.5)
    local forward = math.floor(((centerY - y) / cell) + 0.5)
    right = math.max(-8, math.min(8, right))
    forward = math.max(-8, math.min(8, forward))
    return right, forward
end

function Class:cellPoint(right, forward)
    local cell, centerX, centerY = self:geometry()
    return centerX + right * cell, centerY - forward * cell
end
end
require "PNC/UI/Choreography/PNC_ChoreographyAnchorGrid_Presentation"
do -- [folded from PNC_ChoreographyAnchorGrid_Interaction]
-- Pointer selection, live placement, and anchor dragging for the grid.

local Class = ISPNCChoreographyAnchorGrid

local function hasMethod(target, name)
    local targetType = type(target)
    return (targetType == "table" or targetType == "userdata")
        and type(target[name]) == "function"
end

function Class:onMouseDown(x, y)
    if not hasMethod(self.model, "GetActorAtOffset") then return false end
    if not self:containsGraphPoint(x, y) then return false end
    local right, forward = self:cellAt(x, y)
    local actor = self.model.GetActorAtOffset(right, forward)
    if not actor then
        local pending = hasMethod(self.model, "GetPendingLiveActorID")
            and self.model.GetPendingLiveActorID() or nil
        if pending then
            local accepted, reason
            if hasMethod(self.model, "AddLiveActorToScene") then
                accepted, reason = self.model.AddLiveActorToScene(
                    pending,
                    right,
                    forward,
                    0
                )
            else
                reason = "live_actor_model_unavailable"
            end
            if self.ownerWindow then
                if hasMethod(self.ownerWindow, "setEditorStatus") then
                    self.ownerWindow:setEditorStatus(
                        accepted and "live_actor_added_to_scene" or reason,
                        not accepted
                    )
                end
                if hasMethod(self.ownerWindow, "refreshViews") then
                    self.ownerWindow:refreshViews()
                end
                -- Do not auto-move participants before the user clicks Play.
            end
            return accepted == true
        end
        return false
    end
    local actorType = type(actor)
    if actorType ~= "table" and actorType ~= "userdata" then return false end
    if actor.id == nil then return false end
    if not hasMethod(self.model, "SelectActor") then return false end
    self.model.SelectActor(actor.id)
    if self.ownerWindow and hasMethod(self.ownerWindow, "refreshViews") then
        self.ownerWindow:refreshViews()
    end
    self.dragActorID = actor.id
    self.dragX = x
    self.dragY = y
    self.dragChanged = false
    self:setCapture(true)
    return true
end

function Class:updateDrag(x, y)
    if not self.dragActorID then return false end
    if not self:containsGraphPoint(x, y) then return true end
    if not hasMethod(self.model, "GetGridActors")
        or not hasMethod(self.model, "SetActorAnchorOffset")
    then
        return true
    end
    local right, forward = self:cellAt(x, y)
    local rows = self.model.GetGridActors() or {}
    if type(rows) ~= "table" then return true end
    local z = 0
    for _, row in ipairs(rows) do
        if row.id == self.dragActorID then
            z = tonumber(row.z) or 0
            break
        end
    end
    local accepted = self.model.SetActorAnchorOffset(
        self.dragActorID,
        right,
        forward,
        z
    )
    if accepted then self.dragChanged = true end
    return true
end

function Class:onMouseMove(dx, dy)
    if not self.dragActorID then return false end
    self.dragX = (self.dragX or self:getMouseX()) + (tonumber(dx) or 0)
    self.dragY = (self.dragY or self:getMouseY()) + (tonumber(dy) or 0)
    return self:updateDrag(self.dragX, self.dragY)
end

function Class:onMouseMoveOutside(dx, dy)
    return self:onMouseMove(dx, dy)
end

function Class:onMouseUp()
    local changed = self.dragChanged == true
    self.dragActorID = nil
    self.dragX = nil
    self.dragY = nil
    self.dragChanged = nil
    self:setCapture(false)
    if changed and self.ownerWindow then
        if hasMethod(self.ownerWindow, "refreshViews") then
            self.ownerWindow:refreshViews()
        end
        -- Do not auto-move participants before the user clicks Play.
    end
    return true
end

function Class:onMouseUpOutside(x, y)
    return self:onMouseUp(x, y)
end
end
return ISPNCChoreographyAnchorGrid
