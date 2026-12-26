local _, ns = ...
local AS = AuctionSageLib

local function addPrice(tooltip, itemID)
  if not itemID or (issecretvalue and issecretvalue(itemID)) then return end
  local price, source = AS.GetPrice(itemID)
  if not price then return end
  -- Prices aren't split by random suffix yet, so gear says so.
  local equipLoc = select(4, C_Item.GetItemInfoInstant(itemID))
  local gear = equipLoc and equipLoc ~= "" and equipLoc ~= "INVTYPE_NON_EQUIP_IGNORE" and equipLoc ~= "INVTYPE_BAG"
  tooltip:AddDoubleLine(gear and "Lowest (any suffix)" or "Lowest", AS.Money(price.min), 0.85, 0.56, 0.29, 1, 1, 1)
  tooltip:AddDoubleLine("Market value", AS.Money(price.market), 0.85, 0.56, 0.29, 1, 1, 1)
  tooltip:AddDoubleLine(("%d listed"):format(price.qty), source .. ", " .. AS.Ago(price.t), 0.6, 0.6, 0.6, 0.6, 0.6, 0.6)
end

local function addDisenchant(tooltip, itemID)
  local value = ns.Disenchant and ns.Disenchant.Value(itemID)
  if value and value > 0 then
    tooltip:AddDoubleLine("Disenchant value", AS.Money(value), 0.85, 0.56, 0.29, 1, 1, 1)
  end
end

TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
  if tooltip == GameTooltip or tooltip == ItemRefTooltip then
    local id = data and data.id
    if not id or (issecretvalue and issecretvalue(id)) then return end
    addPrice(tooltip, id)
    addDisenchant(tooltip, id)
  end
end)

-- Tells the companion which market's prices to download.
ns.Listen("PLAYER_ENTERING_WORLD", function()
  local key = AS.HomeKey()
  if key then ns.db.seen[key] = GetServerTime() end
end)

-- /asage price ...
function ns.PriceCommand(msg)
  local cmd, arg = msg:lower():match("^(%S*)%s*(%S*)")
  if cmd == "ruleset" then return AS.SetRuleset(ns.db, arg) end
  local key = AS.HomeKey()
  local scan = key and ns.db.scans[key]
  local app = key and AuctionSageAppData and AuctionSageAppData.houses[key]
  AS.Print("Prices for " .. AS.MarketText())
  print("  Your scan: " .. (scan and AS.Ago(scan.t) or "none yet (open the auction house and click Scan)"))
  print("  Shared prices: " .. (app and AS.Ago(app.t) or "none (needs the companion app)"))
  print("  /asage price ruleset normal|pvp|rp|rppvp|hardcore|auto - fix a wrong ruleset")
end
