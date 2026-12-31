-- For other addons: prices, and shopping lists they can send here.
--   if AuctionSageAPI then
--     local lowest = AuctionSageAPI.GetPrice(itemID)
--     AuctionSageAPI.CreateShoppingList("My addon", { { item = 2770, count = 73 } })
--   end
local _, ns = ...
local AS = AuctionSageLib

AuctionSageAPI = {
  VERSION = 1,
}
local API = AuctionSageAPI

-- Lowest buyout of one, from your scan or shared prices (whichever is
-- newer) at your market. nil when there's no price.
function API.GetPrice(itemID)
  local p = itemID and AS.GetPrice(itemID)
  return p and p.min or nil
end

-- The average of the cheapest 15% listed: steadier than the lowest.
function API.GetMarketValue(itemID)
  local p = itemID and AS.GetPrice(itemID)
  return p and p.market or nil
end

-- { min, market, qty, time, source, minTime } or nil. minTime: when min was
-- seen, if an item was looked up after the scan.
function API.GetPriceInfo(itemID)
  local p, source = AS.GetPrice(itemID)
  if not p then return nil end
  return { min = p.min, market = p.market, qty = p.qty, time = p.t, source = source, minTime = p.minT or p.t }
end

-- Whether Auction Sage puts the lowest price in this item's tooltip (it can be
-- turned off), so addons can leave out the same line.
function API.ShowsTooltipPrice(itemID)
  return ns.TooltipShows("lowest") and API.GetPrice(itemID) ~= nil or false
end

-- When your own scan was (server time), or nil.
function API.LastScan()
  local key = AS.HomeKey()
  local scan = key and ns.db and ns.db.scans[key]
  return scan and scan.t
end

-- Makes a list, or replaces the one with that name. items: array of
-- { item = itemID or name, count = how many }. Returns true, or nil and why.
function API.CreateShoppingList(name, items)
  if not ns.db then return nil, "Auction Sage hasn't loaded yet." end
  if type(name) ~= "string" or type(items) ~= "table" then return nil, "Usage: CreateShoppingList(name, items)" end
  local entries = {}
  for _, it in ipairs(items) do
    local id = tonumber(it.item)
    local text = id and ns.ItemInfo(id) or (not id and tostring(it.item)) or ("Item " .. id)
    local count = tonumber(it.count)
    entries[#entries + 1] = { text = text, exact = true, itemID = id, qty = count and count > 0 and math.floor(count) or nil }
  end
  local list = ns.Lists.Replace(name, entries)
  if not list then return nil, "That list name can't be used." end
  ns.db.list = "cw:" .. list.name
  ns.Fire("ListsChanged")
  return true
end

-- Opens the Sage Buy tab on that list, when the auction house is open.
function API.ShowShoppingList(name)
  if not ns.db then return end
  ns.db.list = "cw:" .. name
  ns.db.mode = "lists"
  if ns.isOpen and ns.SelectTab then ns.SelectTab("shop") end
  ns.Fire("ListsChanged")
end
