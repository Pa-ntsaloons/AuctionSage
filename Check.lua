-- /asage scan check: is the last scan right? Goes through everything for sale
-- with the auction house's search, which has nothing to do with how a scan
-- gets its auctions, and compares each item.
local _, ns = ...
local AS = AuctionSageLib

local WAIT = 300        -- seconds the whole search may take: it comes 500 at a time
local EXAMPLES = 5
local AMOUNTS = 20      -- items whose amount differs most, saved with what the scan got
local LOOK_UP = 3       -- of those, how many to look up one by one
local KEEP = 200        -- items that differ, saved to look into
local FRESH = 5 * 60    -- a scan older than this differs by what was sold and posted since

local checking

local function commas(n) return BreakUpLargeNumbers and BreakUpLargeNumbers(n) or tostring(n) end
local function share(n, of) return of > 0 and ("%.1f%%"):format(math.floor(n / of * 1000) / 10) or "-" end

local function compare(scan, results)
  -- The search lists gear by item level and suffix; a scan by item.
  -- It comes in pages, so one that moved can come twice.
  local live, had, twice = {}, {}, 0
  for _, r in ipairs(results) do
    local k = r.itemKey
    local id, min, qty = k.itemID, r.minPrice or 0, r.totalQuantity or 0
    local name = ("%d:%d:%d:%d"):format(id, k.itemLevel or 0, k.itemSuffix or 0, k.battlePetSpeciesID or 0)
    if had[name] then
      twice = twice + 1
    elseif qty > 0 and min > 0 then
      had[name] = true
      local x = live[id]
      if not x then live[id] = { min = min, qty = qty }
      else x.min, x.qty = math.min(x.min, min), x.qty + qty end
    end
  end
  local c = { t = GetServerTime(), scan = scan.t, live = 0, scanned = 0, both = 0, same = 0, near = 0,
    liveQty = 0, scanQty = 0, twice = twice, missing = {}, different = {} }
  local seen, amounts = {}, {}
  for id, min, _, qty in scan.items:gmatch("(%d+),(%d+),(%d+),(%d+)[^;]*;") do
    id, min, qty = tonumber(id), tonumber(min), tonumber(qty)
    seen[id] = true
    c.scanned, c.scanQty = c.scanned + 1, c.scanQty + qty
    local x = live[id]
    if x then
      amounts[#amounts + 1] = { id = id, scan = qty, live = x.qty }
      c.both = c.both + 1
      -- Stacks round down to a whole copper each.
      if math.abs(x.min - min) <= 1 then c.same = c.same + 1
      elseif #c.different < KEEP then c.different[#c.different + 1] = ("%d,%d,%d"):format(id, min, x.min) end
      if math.abs(x.min - min) <= math.max(1, x.min * 0.1) then c.near = c.near + 1 end
    end
  end
  for id, x in pairs(live) do
    c.live, c.liveQty = c.live + 1, c.liveQty + x.qty
    if not seen[id] and #c.missing < KEEP then c.missing[#c.missing + 1] = id end
  end
  table.sort(c.missing)
  table.sort(amounts, function(a, b)
    local x, y = math.abs(a.live - a.scan), math.abs(b.live - b.scan)
    if x ~= y then return x > y end
    return a.id < b.id
  end)
  c.amounts = {}
  for i = 1, math.min(AMOUNTS, #amounts) do
    if amounts[i].live ~= amounts[i].scan then c.amounts[i] = amounts[i] end
  end
  return c
end

-- "price x amount" by rising price, from { [price] = amount }.
local function listText(at)
  local prices, parts = {}, {}
  for price in pairs(at) do prices[#prices + 1] = price end
  table.sort(prices)
  for i = 1, math.min(60, #prices) do parts[i] = prices[i] .. "x" .. at[prices[i]] end
  return table.concat(parts, " ")
end

-- For the items whose amount differs most: how many auctions the scan had, the
-- biggest, and all by price. The game still holds the scan's auctions.
local function addAuctions(c)
  local by = {}
  for _, a in ipairs(c.amounts) do
    a.auctions, a.biggest, a.at = 0, 0, {}
    by[a.id] = a
  end
  if not next(by) then return end
  for n = 0, (C_AuctionHouse.GetNumReplicateItems() or 0) - 1 do
    local _, _, count, _, _, _, _, _, _, buyout, _, _, _, _, _, _, id = C_AuctionHouse.GetReplicateItemInfo(n)
    local a = by[id]
    if a and count and count > 0 then
      local unit = math.floor((buyout or 0) / count)
      a.auctions, a.biggest, a.at[unit] = a.auctions + 1, math.max(a.biggest, count), (a.at[unit] or 0) + count
    end
  end
  for i, a in ipairs(c.amounts) do
    a.scanList, a.at = i <= LOOK_UP and listText(a.at) or nil, nil
  end
end

-- What's listed now for the first few, one after the other; then done().
local function lookUp(c, i, done)
  local a = c.amounts[i]
  if not a or i > LOOK_UP or not ns.isOpen then return done() end
  local key = ns.Query.KeyFor(a.id)
  local info = ns.Query.KeyInfo(key)
  ns.Query.Listings(key, info and info.isCommodity or false, math.huge, function(rows)
    if rows then
      local at = {}
      for _, r in ipairs(rows) do at[r.unit] = (at[r.unit] or 0) + r.qty end
      a.liveList = listText(at)
    end
    lookUp(c, i + 1, done)
  end)
end

local function report(c)
  AS.Print(("Your scan from %s, against the auction house now:"):format(AS.Ago(c.scan)))
  print(("  Items for sale now: %s. The scan has %s of them (%s)."):format(commas(c.live), commas(c.both), share(c.both, c.live)))
  print(("  Lowest price: the same for %s, within 10%% for %s."):format(share(c.same, c.both), share(c.near, c.both)))
  print(("  Amount for sale: %s in the scan, %s now."):format(commas(c.scanQty), commas(c.liveQty)))
  for i = 1, math.min(LOOK_UP, #c.amounts) do
    local a = c.amounts[i]
    print(("    %s: %s in the scan, %s now."):format(ns.ItemInfo(a.id) or ("item " .. a.id), commas(a.scan), commas(a.live)))
  end
  if #c.missing > 0 then
    local names = {}
    for i = 1, math.min(EXAMPLES, #c.missing) do names[i] = ns.ItemInfo(c.missing[i]) or ("item " .. c.missing[i]) end
    print("  For sale now but not in the scan, for example: " .. table.concat(names, ", ") .. ".")
  end
  local s = ns.db.scanStats
  if s and s.t == c.scan then
    print(("  It read %s auctions in %ds: %s without a buyout and %s the game gave no details for were left out."):format(
      commas(s.auctions), s.seconds, commas(s.noBuyout), commas(s.unreadable)))
  end
  if c.t - c.scan > FRESH then print("  What was sold and posted since the scan counts as a difference: check right after scanning.") end
end

function ns.CheckScan()
  if not ns.isOpen then return AS.Print("Open the auction house first.") end
  if ns.ScanState() ~= "idle" then return AS.Print("Wait for the scan to finish.") end
  if checking then return AS.Print("Already checking.") end
  local key = ns.MarketHere()
  local scan = key and ns.db.scans[key]
  if not scan then return AS.Print("No scan of this auction house yet: click Scan prices first.") end
  checking = true
  AS.Print("Checking your scan against the auction house. This can take a minute or two; searching for something else stops it.")
  ns.Query.Browse({ searchString = "", sorts = {}, filters = {}, itemClassFilters = {} }, function(results, err)
    if not results then
      checking = false
      return AS.Print("The check stopped: " .. (err == ns.Query.CANCELLED and "something else was searched for." or err))
    end
    local c = compare(scan, results)
    ns.db.scanCheck = c -- to look into later
    addAuctions(c)
    for i = 1, math.min(EXAMPLES, #c.missing) do ns.ItemInfo(c.missing[i]) end -- asks for their names
    lookUp(c, 1, function()
      C_Timer.After(1, function()
        if not checking then return end
        checking = false
        report(c)
      end)
    end)
  end, { wait = WAIT, forget = true })
end

ns.On("Closed", function()
  if checking then AS.Print("The check stopped: the auction house closed.") end
  checking = false
end)
