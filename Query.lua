-- Talks to the auction house: searches, and the listings of one item.
-- The server drops requests sent too quickly, so they wait in a queue.
local _, ns = ...

local Q = {}
ns.Query = Q

local TIMEOUT = 30
local SO = Enum and Enum.AuctionHouseSortOrder
local BY_PRICE = { { sortOrder = SO and SO.Price or 0, reverseSort = false } }
local BY_BUYOUT = { { sortOrder = SO and SO.Buyout or 4, reverseSort = false } }

local queue = {}

local function ready()
  local f = C_AuctionHouse.IsThrottledMessageSystemReady
  return not f or f()
end

-- One request per call; the next waits for the server to say it's ready.
local function pump()
  if #queue == 0 or not ns.isOpen or not ready() then return end
  table.remove(queue, 1)()
end

function Q.Send(job)
  queue[#queue + 1] = job
  pump()
end

function Q.Busy() return #queue > 0 end

ns.Listen("AUCTION_HOUSE_THROTTLED_SYSTEM_READY", pump)
ns.Listen("AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED", pump)
C_Timer.NewTicker(0.5, pump) -- in case an event was missed

local browse, search

-- Given as the reason when a newer request replaces one.
Q.CANCELLED = "cancelled"

local function cancel(old)
  if old then old.onDone(nil, Q.CANCELLED) end
end

ns.On("Closed", function()
  queue = {}
  browse, search = nil, nil
end)

local function expire(ref, get, clear)
  C_Timer.After(TIMEOUT, function()
    if get() == ref then
      clear()
      ref.onDone(nil, "The auction house didn't answer. Try again.")
    end
  end)
end

-- query: as C_AuctionHouse.SendBrowseQuery takes it.
-- onDone(results) with every browse result, or onDone(nil, why).
function Q.Browse(query, onDone)
  local b = { onDone = onDone }
  local old = browse
  browse = b
  cancel(old)
  Q.Send(function()
    if browse ~= b then return end
    b.sent = true
    C_AuctionHouse.SendBrowseQuery(query)
  end)
  expire(b, function() return browse end, function() browse = nil end)
end

local function browseUpdate()
  local b = browse
  if not (b and b.sent) or b.asking then return end
  if C_AuctionHouse.HasFullBrowseResults() then
    browse = nil
    return b.onDone(C_AuctionHouse.GetBrowseResults() or {})
  end
  b.asking = true
  Q.Send(function()
    if browse ~= b then return end
    b.asking = false
    C_AuctionHouse.RequestMoreBrowseResults()
  end)
end
ns.Listen("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", browseUpdate)
ns.Listen("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", browseUpdate)
ns.Listen("AUCTION_HOUSE_BROWSE_FAILURE", function()
  local b = browse
  if not (b and b.sent) then return end
  browse = nil
  b.onDone(nil, "The auction house couldn't search. Try again.")
end)

function Q.SameKey(a, b)
  return a.itemID == b.itemID and (a.itemLevel or 0) == (b.itemLevel or 0)
    and (a.itemSuffix or 0) == (b.itemSuffix or 0) and (a.battlePetSpeciesID or 0) == (b.battlePetSpeciesID or 0)
end

-- Listings of one item, cheapest first. Stops reading once there are enough
-- for `need` units. Each row: { unit, qty, own, price, auctionID }.
-- Commodities are bought by quantity; other items one auction at a time.
function Q.Listings(itemKey, commodity, need, onDone)
  local s = { key = itemKey, commodity = commodity, need = need or 1, onDone = onDone }
  local old = search
  search = s
  cancel(old)
  Q.Send(function()
    if search ~= s then return end
    s.sent = true
    C_AuctionHouse.SendSearchQuery(itemKey, commodity and BY_PRICE or BY_BUYOUT, not commodity)
  end)
  expire(s, function() return search end, function() search = nil end)
end

function Q.Cancel()
  local old = search
  search = nil
  cancel(old)
end

local function finish(s, rows, full)
  table.sort(rows, function(a, b) return a.unit < b.unit end)
  search = nil
  s.onDone(rows, nil, full)
end

local function enough(s, rows)
  local n = 0
  for _, r in ipairs(rows) do n = n + r.qty - r.own end
  return n >= s.need
end

ns.Listen("COMMODITY_SEARCH_RESULTS_UPDATED", function(itemID)
  local s = search
  if not (s and s.sent and s.commodity and s.key.itemID == itemID) or s.asking then return end
  local rows = {}
  for i = 1, C_AuctionHouse.GetNumCommoditySearchResults(itemID) do
    local r = C_AuctionHouse.GetCommoditySearchResultInfo(itemID, i)
    if r and r.unitPrice and r.quantity then
      local own = math.min(r.quantity, r.numOwnerItems or 0)
      -- Marked as yours without saying how many: all of it, if nobody else sells at this price.
      if own == 0 and r.containsOwnerItem and (r.totalNumberOfOwners or 1) <= 1 then own = r.quantity end
      rows[#rows + 1] = { unit = r.unitPrice, qty = r.quantity, own = own }
    end
  end
  local full = C_AuctionHouse.HasFullCommoditySearchResults(itemID)
  if full or enough(s, rows) then return finish(s, rows, full) end
  s.asking = true
  Q.Send(function()
    if search ~= s then return end
    s.asking = false
    C_AuctionHouse.RequestMoreCommoditySearchResults(itemID)
  end)
end)

ns.Listen("ITEM_SEARCH_RESULTS_UPDATED", function(itemKey)
  local s = search
  if not (s and s.sent and not s.commodity and itemKey and Q.SameKey(s.key, itemKey)) or s.asking then return end
  local rows = {}
  for i = 1, C_AuctionHouse.GetNumItemSearchResults(s.key) do
    local r = C_AuctionHouse.GetItemSearchResultInfo(s.key, i)
    if r and r.buyoutAmount and r.buyoutAmount > 0 then
      local qty = math.max(1, r.quantity or 1)
      local own = (r.containsOwnerItem or r.containsAccountItem) and qty or 0
      rows[#rows + 1] = { unit = math.ceil(r.buyoutAmount / qty), qty = qty, own = own,
        price = r.buyoutAmount, auctionID = r.auctionID, link = r.itemLink }
    end
  end
  local full = C_AuctionHouse.HasFullItemSearchResults(s.key)
  if full or enough(s, rows) then return finish(s, rows, full) end
  s.asking = true
  Q.Send(function()
    if search ~= s then return end
    s.asking = false
    C_AuctionHouse.RequestMoreItemSearchResults(s.key)
  end)
end)

-- What buying qty units costs, cheapest first, never counting your own
-- auctions. Items come in whole auctions, so you may get more than qty.
-- Returns total, units, highest unit price, and the auctions to buy (items).
function Q.Cost(rows, qty, commodity)
  local total, got, top, picks = 0, 0, 0, {}
  for _, r in ipairs(rows) do
    if got >= qty then break end
    local free = r.qty - r.own
    if free > 0 then
      local take = commodity and math.min(free, qty - got) or r.qty
      total = total + (commodity and take * r.unit or r.price)
      got = got + take
      top = r.unit
      if not commodity then picks[#picks + 1] = r end
    end
  end
  return total, got, top, picks
end

function Q.Available(rows)
  local n = 0
  for _, r in ipairs(rows) do n = n + r.qty - r.own end
  return n
end

-- The item key of a plain item (no item level or suffix).
function Q.KeyFor(itemID)
  if C_AuctionHouse.MakeItemKey then return C_AuctionHouse.MakeItemKey(itemID) end
  return { itemID = itemID, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }
end

local keyInfo = C_AuctionHouse.GetItemKeyInfo

-- Name, quality, icon and whether it's a commodity, from an item key.
-- nil while the game loads it; ITEM_KEY_ITEM_INFO_RECEIVED says when ready.
function Q.KeyInfo(itemKey)
  local info = keyInfo and keyInfo(itemKey)
  if info and info.itemName then return info end
  local name, quality, icon = ns.ItemInfo(itemKey.itemID)
  if not name then return nil end
  local commodity
  if info and info.isCommodity ~= nil then
    commodity = info.isCommodity
  else -- a guess: things that stack are sold by quantity
    commodity = (select(8, (C_Item and C_Item.GetItemInfo or GetItemInfo)(itemKey.itemID)) or 1) > 1
  end
  return { itemID = itemKey.itemID, itemName = name, quality = quality, iconFileID = icon, isCommodity = commodity }
end

ns.Listen("ITEM_KEY_ITEM_INFO_RECEIVED", function(itemID) ns.Fire("ItemInfo", itemID) end)
ns.Listen("GET_ITEM_INFO_RECEIVED", function(itemID) ns.Fire("ItemInfo", itemID) end)
