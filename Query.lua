-- Talks to the auction house: searches, and the listings of one item.
-- The server drops requests sent too quickly, so they wait in a queue.
local _, ns = ...
local AS = AuctionSageLib

local Q = {}
ns.Query = Q

local TIMEOUT = 30
local AGAIN = 5 -- seconds without an answer before asking for listings once more
local SO = Enum and Enum.AuctionHouseSortOrder
local BY_PRICE = { { sortOrder = SO and SO.Price or 0, reverseSort = false } }
local BY_BUYOUT = { { sortOrder = SO and SO.Buyout or 4, reverseSort = false } }

local queue = {}

local function ready()
  local f = C_AuctionHouse.IsThrottledMessageSystemReady
  return not f or f()
end

local ticker -- looks again, in case an event was missed; only while something waits

-- One request per call; the next waits for the server to say it's ready.
local function pump()
  if #queue > 0 and ns.isOpen and ready() then table.remove(queue, 1)() end
  if #queue == 0 and ticker then
    ticker:Cancel()
    ticker = nil
  end
end

function Q.Send(job)
  queue[#queue + 1] = job
  pump()
  if #queue > 0 and not ticker then ticker = C_Timer.NewTicker(0.5, pump) end
end

function Q.Busy() return #queue > 0 end

ns.Listen("AUCTION_HOUSE_THROTTLED_SYSTEM_READY", pump)
ns.Listen("AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED", pump)

local browse, search

-- Given as the reason when a newer request replaces one.
Q.CANCELLED = "cancelled"

local function cancel(old)
  if old then old.onDone(nil, Q.CANCELLED) end
end

ns.On("Closed", function()
  queue = {}
  pump() -- stops the ticker
  browse, search = nil, nil
end)

local function expire(ref, get, clear, wait)
  C_Timer.After(wait or TIMEOUT, function()
    if get() == ref then
      clear()
      ref.onDone(nil, "The auction house didn't answer. Try again.")
    end
  end)
end

-- Everything looked up here updates the saved lowest price. Your own auctions
-- count, as they do in a scan.
local function varies(key) return (key.itemSuffix or 0) ~= 0 end

local function keepBrowse(results)
  local market, min, partial = ns.MarketHere(), {}, {}
  if not market then return end
  for _, r in ipairs(results) do
    local id, price = r.itemKey.itemID, r.minPrice or 0
    if price > 0 and (r.totalQuantity or 0) > 0 then
      if not min[id] or price < min[id] then min[id] = price end
      if varies(r.itemKey) then partial[id] = true end
    end
  end
  for id, price in pairs(min) do AS.SetLive(market, id, price, partial[id]) end
end

-- rows: cheapest first. full: they're all there is.
local function keepListings(key, rows, full)
  local market = ns.MarketHere()
  if not (market and rows[1]) then return end
  local average, qty
  if full then
    local list = {}
    for i, r in ipairs(rows) do list[i] = ns.PackListing(r.unit, r.qty) end
    average, qty = select(2, ns.Summarise(list))
  end
  AS.SetLive(market, key.itemID, rows[1].unit, varies(key), average, qty)
end

-- query: as C_AuctionHouse.SendBrowseQuery takes it.
-- onDone(results) with every browse result, or onDone(nil, why).
-- opts (may be left out): wait, the seconds it may take; forget, to leave the
-- saved prices as they are.
function Q.Browse(query, onDone, opts)
  local b = { onDone = onDone, forget = opts and opts.forget }
  local old = browse
  browse = b
  cancel(old)
  Q.Send(function()
    if browse ~= b then return end
    b.sent = true
    C_AuctionHouse.SendBrowseQuery(query)
  end)
  expire(b, function() return browse end, function() browse = nil end, opts and opts.wait)
end

local function browseUpdate()
  local b = browse
  if not (b and b.sent) or b.asking then return end
  if C_AuctionHouse.HasFullBrowseResults() then
    browse = nil
    local results = C_AuctionHouse.GetBrowseResults() or {}
    if not b.forget then keepBrowse(results) end
    return b.onDone(results)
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
-- for `need` units. Each row: { unit, qty, own, auctionID, owners, nOwners }:
-- qty of them at unit each; owners has the sellers' names, maybe not all. Commodities are bought by quantity; other items one at a time,
-- also when a row holds several. Those also have: minBid (the least you can bid,
-- nil when bids aren't taken), bid (the highest so far), mine (it's yours), seconds
-- and band (time left). rows.bidOnly: the ones without a buyout, which have no unit.
local look

local function ask(s)
  Q.Send(function()
    if search ~= s then return end
    s.sent, s.answered = true, false
    C_AuctionHouse.SendSearchQuery(s.key, s.commodity and BY_PRICE or BY_BUYOUT, not s.commodity)
    C_Timer.After(AGAIN, function()
      if search ~= s then return end
      look(s)
      if search ~= s or s.asking then return end
      if not s.again then -- lost, perhaps
        s.again = true
        s.answeredOnce = s.answered
        return ask(s)
      end
      look(s, true, s.answered and s.answeredOnce)
    end)
  end)
end

function Q.Listings(itemKey, commodity, need, onDone)
  local s = { key = itemKey, commodity = commodity, need = need or 1, onDone = onDone }
  local old = search
  search = s
  cancel(old)
  ask(s)
  expire(s, function() return search end, function() search = nil end)
end

function Q.Cancel()
  local old = search
  search = nil
  cancel(old)
end

local function finish(s, rows, full)
  table.sort(rows, function(a, b) return a.unit < b.unit end)
  if rows.bidOnly then table.sort(rows.bidOnly, function(a, b) return a.minBid < b.minBid end) end
  search = nil
  keepListings(s.key, rows, full)
  s.onDone(rows, nil, full)
end

local function enough(s, rows)
  local n = 0
  for _, r in ipairs(rows) do n = n + r.qty - r.own end
  return n >= s.need
end

-- Read what has arrived. sure: it's the answer to what we asked; without that,
-- only the full list counts.
local function readCommodity(s, sure)
  local itemID = s.key.itemID
  local rows = {}
  for i = 1, C_AuctionHouse.GetNumCommoditySearchResults(itemID) do
    local r = C_AuctionHouse.GetCommoditySearchResultInfo(itemID, i)
    if r and r.unitPrice and r.quantity then
      local own = math.min(r.quantity, r.numOwnerItems or 0)
      -- Marked as yours without saying how many: all of it, if nobody else sells at this price.
      if own == 0 and r.containsOwnerItem and (r.totalNumberOfOwners or 1) <= 1 then own = r.quantity end
      rows[#rows + 1] = { unit = r.unitPrice, qty = r.quantity, own = own, owners = r.owners, nOwners = r.totalNumberOfOwners }
    end
  end
  local full = C_AuctionHouse.HasFullCommoditySearchResults(itemID)
  if not (full or sure) then return end
  if full or enough(s, rows) then return finish(s, rows, full) end
  s.asking = true
  Q.Send(function()
    if search ~= s then return end
    s.asking = false
    C_AuctionHouse.RequestMoreCommoditySearchResults(itemID)
  end)
end

local function readItem(s, sure)
  local rows = { bidOnly = {} }
  local me = UnitGUID and UnitGUID("player")
  for i = 1, C_AuctionHouse.GetNumItemSearchResults(s.key) do
    local r = C_AuctionHouse.GetItemSearchResultInfo(s.key, i)
    local buyout = r and (r.buyoutAmount or 0) > 0 and r.buyoutAmount or nil
    local minBid = r and (r.minBid or 0) > 0 and math.max(r.minBid, (r.bidAmount or 0) + 1) or nil
    if buyout or minBid then
      local qty = math.max(1, r.quantity or 1)
      local own = (r.containsOwnerItem or r.containsAccountItem) and qty or 0
      local to = buyout and rows or rows.bidOnly
      to[#to + 1] = { unit = buyout, qty = qty, own = own, auctionID = r.auctionID, link = r.itemLink,
        owners = r.owners, nOwners = r.totalNumberOfOwners, minBid = minBid, bid = r.bidAmount,
        mine = me ~= nil and r.bidder == me, seconds = r.timeLeftSeconds, band = r.timeLeft }
    end
  end
  local full = C_AuctionHouse.HasFullItemSearchResults(s.key)
  if not (full or sure) then return end
  if full or enough(s, rows) then return finish(s, rows, full) end
  s.asking = true
  Q.Send(function()
    if search ~= s then return end
    s.asking = false
    C_AuctionHouse.RequestMoreItemSearchResults(s.key)
  end)
end

-- last: take what's there, even if it isn't marked as all of it. none: finish
-- without any, as we were answered twice and there's nothing to show.
function look(s, last, none)
  if s.asking then return end
  local read = s.commodity and readCommodity or readItem
  read(s)
  if last and search == s and not s.asking then
    local n = s.commodity and C_AuctionHouse.GetNumCommoditySearchResults(s.key.itemID) or C_AuctionHouse.GetNumItemSearchResults(s.key)
    if (n or 0) > 0 then
      read(s, true)
    elseif none then
      finish(s, { bidOnly = not s.commodity and {} or nil }, true)
    end
  end
end

local function commodityCame(itemID)
  local s = search
  if s and s.sent and s.commodity and s.key.itemID == itemID and not s.asking then readCommodity(s, true) end
end
ns.Listen("COMMODITY_SEARCH_RESULTS_UPDATED", commodityCame)
ns.Listen("COMMODITY_SEARCH_RESULTS_ADDED", commodityCame)

local function itemCame(itemKey)
  local s = search
  if s and s.sent and not s.commodity and itemKey and Q.SameKey(s.key, itemKey) and not s.asking then readItem(s, true) end
end
ns.Listen("ITEM_SEARCH_RESULTS_UPDATED", itemCame)
ns.Listen("ITEM_SEARCH_RESULTS_ADDED", itemCame)

-- When there's nothing for sale the events above may not come, only word that
-- there was an answer. It doesn't say to what, so give them a moment, then look.
local function answered()
  local s = search
  if not (s and s.sent) or s.answered then return end
  s.answered = true
  C_Timer.After(0.5, function() if search == s then look(s) end end)
end
ns.Listen("COMMODITY_SEARCH_RESULTS_RECEIVED", answered)
ns.Listen("AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED", answered)

-- What buying qty units costs, cheapest first, never counting your own
-- auctions. Returns total, units, highest unit price, and the rows they're from.
function Q.Cost(rows, qty)
  local total, got, top, picks = 0, 0, 0, {}
  for _, r in ipairs(rows) do
    if got >= qty then break end
    local free = r.qty - r.own
    if free > 0 then
      local take = math.min(free, qty - got)
      total = total + take * r.unit
      got = got + take
      top = r.unit
      picks[#picks + 1] = r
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
