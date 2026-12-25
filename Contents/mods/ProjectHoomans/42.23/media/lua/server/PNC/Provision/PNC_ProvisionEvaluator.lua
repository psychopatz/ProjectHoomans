-- Stable provision evaluation and diagnostics entry point.

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.ProvisionEvaluator = PNC.ProvisionEvaluator or {}
PNC.ProvisionEvaluator.Internal = PNC.ProvisionEvaluator.Internal or {}

-- [folded from PNC_ProvisionEvaluator_Core.lua]
local H = PNC.ProvisionEvaluator.Internal
local SupplyInventory = PNC.SupplyInventory
local SupplyCommands = SupplyInventory.Commands or SupplyInventory

function H.EnsurePersonalInventory(record)
    if SupplyCommands.EnsurePersonalInventory then
        SupplyCommands.EnsurePersonalInventory(record)
    end
end

function H.ProvisionRuntime(record)
    record.runtime = record.runtime or {}
    record.runtime.provision = record.runtime.provision or {
        incoming = {}, incomingProjection = {}, refilling = {},
        evaluations = {}, dirtyRules = {}, quarantined = {},
    }
    local runtime = record.runtime.provision
    runtime.incoming = runtime.incoming or {}
    runtime.incomingProjection = runtime.incomingProjection or {}
    runtime.refilling = runtime.refilling or {}
    runtime.evaluations = runtime.evaluations or {}
    runtime.dirtyRules = runtime.dirtyRules or {}
    runtime.quarantined = runtime.quarantined or {}
    return runtime
end

function H.RequestFor(definition)
    return {
        resourceKind = definition.resourceKind or definition.selector,
        treatment = definition.treatment,
        required = {},
    }
end
require "PNC/Provision/ProvisionEvaluator/PNC_ProvisionEvaluator_Evaluation"
require "PNC/Provision/ProvisionEvaluator/PNC_ProvisionEvaluator_Storage"
require "PNC/Provision/ProvisionEvaluator/PNC_ProvisionEvaluator_Inspection"

return PNC.ProvisionEvaluator
