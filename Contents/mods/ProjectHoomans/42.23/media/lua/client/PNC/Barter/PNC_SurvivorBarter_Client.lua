-- Client adapter for ProjectHoomans Universal Survivor Barter.
--
-- Registers `pnc.survivor_barter` (priority 50) in PsychopatzCore.Actors.TradeRegistry
-- and renders directly inside Core's single PsychopatzTradeWindow + PsychopatzTradeEndpoint
-- (zero duplicate trade UI). Kahlua2-safe Lua 5.1.

PNC = PNC or {}
PNC.SurvivorBarterClient = PNC.SurvivorBarterClient or {}

local Client = PNC.SurvivorBarterClient
local TradeRegistry = require "PsychopatzCore/Actors/PsychopatzActorTradeRegistry"
local TradeEndpoint = require "PsychopatzCore/UI/Trading/PsychopatzTradeEndpoint"

Client.CMD_REQUEST = "SurvivorBarterRequest"
Client.CMD_COMMIT = "SurvivorBarterCommit"
Client.CMD_SNAPSHOT = "SurvivorBarterSnapshot"
Client.CMD_RESULT = "SurvivorBarterResult"

Client.ActiveNPCID = nil
Client.ActiveEndpoint = nil
Client.ActiveWindow = nil

local function sendToServer(command, payload)
    local transport = PsychopatzCore and PsychopatzCore.Transport or nil
    if transport and type(transport.SendToAuthority) == "function" then
        local modID = (PNC.Const and PNC.Const.MODULE) or "ProjectHoomans"
        return transport.SendToAuthority(modID, command, payload or {})
    end
    if PNC.Network and type(PNC.Network.SendToServer) == "function" then
        return PNC.Network.SendToServer(command, payload or {})
    end
    return false
end

function Client.Open(npcID, options)
    npcID = tostring(npcID or "")
    if npcID == "" then return false, "npc_required" end
    Client.ActiveNPCID = npcID
    Client.PendingOptions = type(options) == "table" and options or {}
    sendToServer(Client.CMD_REQUEST, { npcID = npcID })
    return true, "barter_requested"
end

local function ensureWindow(snapshot)
    local TradeWindow = PsychopatzCore and PsychopatzCore.UI and PsychopatzCore.UI.TradeWindow or nil
    if not TradeWindow then
        local ok, mod = pcall(require, "PsychopatzCore/UI/Trading/PsychopatzTradeWindow")
        if ok and type(mod) == "table" then TradeWindow = mod end
    end
    if not TradeWindow then return nil end

    local npcID = tostring(snapshot.npcID or Client.ActiveNPCID or "")
    local endpoint = Client.ActiveEndpoint
    if not endpoint or tostring(endpoint.npcID or "") ~= npcID then
        endpoint = TradeEndpoint.New(snapshot.traderID or ("barter:" .. npcID), {
            npcID = npcID,
            snapshot = snapshot,
            requestSnapshot = function()
                sendToServer(Client.CMD_REQUEST, { npcID = npcID })
                return true
            end,
            commit = function(_ep, buyRows, sellRows)
                sendToServer(Client.CMD_COMMIT, {
                    npcID = npcID,
                    buyRows = buyRows,
                    sellRows = sellRows,
                    allowUnevenSwap = true,
                })
                return true, "barter_submitted"
            end,
        })
        Client.ActiveEndpoint = endpoint
    else
        endpoint:setSnapshot(snapshot)
    end

    if type(TradeWindow.Open) == "function" then
        local convo = PsychopatzCore and PsychopatzCore.Conversation or nil
        local convoView = convo and convo.instance or nil
        local convoHost = (convoView and convoView.host)
            or (convo and type(convo.GetActiveHost) == "function"
                and (convo.GetActiveHost(npcID) or convo.GetActiveHost()))
            or nil
        if convo and type(convo.Suspend) == "function" and convoView then
            convo.Suspend({ keepHistory = false })
        end
        Client.ActiveWindow = TradeWindow.Open(endpoint, {
            titleName = tostring(snapshot.displayName or "Survivor"),
            archetypeLabel = "Survivor Barter",
            mode = "barter",
            conversationHost = convoHost,
            portraitSpec = convoView and convoView.spec and convoView.spec.portrait or nil,
            character = convoView and convoView.spec and convoView.spec.character or nil,
            onClose = function(_stats, closeOpts)
                if type(closeOpts) == "table" and closeOpts.suppressResume == true then
                    return
                end
                if convo and type(convo.Resume) == "function" and convo.instance then
                    convo.Resume()
                end
            end,
        })
    end
    return Client.ActiveWindow
end

function Client.OnSnapshot(args)
    if type(args) ~= "table" or args.ok ~= true or type(args.snapshot) ~= "table" then
        return false
    end
    ensureWindow(args.snapshot)
    return true
end

function Client.OnResult(args)
    if type(args) ~= "table" then return false end
    if type(args.snapshot) == "table" and Client.ActiveEndpoint then
        Client.ActiveEndpoint:setSnapshot(args.snapshot)
        if Client.ActiveWindow and type(Client.ActiveWindow.refresh) == "function" then
            pcall(Client.ActiveWindow.refresh, Client.ActiveWindow)
        end
    end
    return args.accepted == true
end

local router = PNC.ClientCommandRouter
if router and type(router.Register) == "function" then
    router.Register(Client.CMD_SNAPSHOT, Client.OnSnapshot)
    router.Register(Client.CMD_RESULT, Client.OnResult)
end

-- Register universal survivor barter at priority 50 (below DT dedicated
-- merchants @100 and caravan guard referrals @90, so role boundaries stay clean).
if TradeRegistry and type(TradeRegistry.Register) == "function" then
    TradeRegistry.Register("pnc.survivor_barter", {
        kind = "barter",
        label = "Want to trade supplies?",
        ownerMod = "ProjectHoomans",
        priority = 50,
        matches = function(ctx)
            if type(ctx) ~= "table" then return false end
            local npcID = ctx.npcID or ctx.actorID
            if not npcID or tostring(npcID) == "" then return false end
            if ctx.hostile == true or ctx.isHostile == true then return false end
            if ctx.recruited == true or ctx.isColonist == true then return false end
            if type(ctx.audiences) == "table"
                and (ctx.audiences.hostile == true or ctx.audiences.colonist == true)
            then
                return false
            end
            return true, { npcID = tostring(npcID) }
        end,
        open = function(ctx, opts, meta)
            local npcID = (meta and meta.npcID) or (ctx and (ctx.npcID or ctx.actorID))
            return Client.Open(npcID, opts)
        end,
    })
end

return Client
