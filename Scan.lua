local _, ns = ...
local AS = AuctionSageLib

local COOLDOWN = 15 * 60   -- Blizzard allows one full scan per account per 15 min
local TIMEOUT = 90         -- seconds to wait for an answer; a later one is still picked up
local SETTLED = 3          -- seconds without new auctions: that's all of them
local MAX_RECEIVE = 180    -- seconds to wait for that
local WORK = 6             -- milliseconds of each frame to read and price in, so the game stays smooth
local SHOW_EVERY = 0.1     -- seconds between updates of the progress shown

local state = "idle"       -- idle, waiting, receiving, reading
local run = 0              -- bumped to cancel callbacks from an older scan
local known                -- how many auctions the game held when we last asked or read

local function rowCount() return C_AuctionHouse.GetNumReplicateItems() or 0 end

-- What the scan is doing, for the progress panel: { step, done, total,
-- auctions, began, ended }. step: waiting, receiving, reading, pricing or ended.
ns.scanInfo = nil

local function commas(n) return BreakUpLargeNumbers and BreakUpLargeNumbers(n) or tostring(n) end
local pickUp

local function status(text) ns.Fire("ScanStatus", text) end

function ns.ScanState() return state end

-- One time for the whole account: the server refuses a scan on another ruleset
-- within the 15 minutes too (tried in December 2026).
ns.On("Loaded", function(db)
  for _, t in pairs(db.lastScans or {}) do db.lastScan = math.max(db.lastScan or t, t) end
  db.lastScans = nil -- one version kept a time for each ruleset
end)

function ns.CooldownLeft()
  return math.max(0, (ns.db.lastScan or 0) + COOLDOWN - GetServerTime())
end

local function stop(text)
  run = run + 1
  state = "idle"
  if ns.scanInfo then ns.scanInfo.step, ns.scanInfo.ended, ns.scanInfo.result = "ended", GetTime(), text end
  status(text)
end

-- Neutral auctioneers belong to no faction.
local function openSide()
  local side = UnitFactionGroup("npc")
  if side == "Alliance" or side == "Horde" then return side end
  return "Blackwater"
end

-- One listing as one number, its unit price first: a scan has a hundred
-- thousand, and numbers are small and quick to sort.
local COUNT = 2 ^ 20
function ns.PackListing(unit, count) return unit * COUNT + math.min(count, COUNT - 1) end

-- listings: array of packed listings. Returns lowest, market value, quantity.
-- Market value = average price of the cheapest 15% of units, so one silly
-- lowball or a wall of overpriced listings doesn't move it much.
-- internal/market/market.go has the same calculation; keep them in step.
function ns.Summarise(listings)
  table.sort(listings)
  local qty = 0
  for i = 1, #listings do qty = qty + listings[i] % COUNT end
  local want = math.max(1, math.ceil(qty * 15 / 100))
  local left, sum = want, 0
  for i = 1, #listings do
    local count = listings[i] % COUNT
    local take = math.min(left, count)
    sum = sum + take * ((listings[i] - count) / COUNT)
    left = left - take
    if left == 0 then break end
  end
  return math.floor(listings[1] / COUNT), math.floor(sum / want), qty
end

-- Calls work(i) for 0 to total - 1, over as many frames as it needs. shown(i)
-- now and then; done() at the end. Stops when the scan does.
local clock = debugprofilestop or function() return GetTime() * 1000 end
local BATCH = 50 -- between looks at the clock

local function overFrames(total, work, shown, done)
  local i, mine, last = 0, run, 0
  local function step()
    if run ~= mine then return end
    local began, batches = clock(), 0
    repeat
      local stop = math.min(i + BATCH, total)
      for n = i, stop - 1 do work(n) end
      i, batches = stop, batches + 1
    until i >= total or batches >= 200 or clock() - began >= WORK
    if i >= total or GetTime() - last >= SHOW_EVERY then
      last = GetTime()
      shown(i)
      ns.Fire("ScanProgress")
    end
    if i < total then return C_Timer.After(0, step) end
    done()
  end
  step()
end

local function save(items, house, region)
  local ids = {}
  for id in pairs(items) do ids[#ids + 1] = id end
  table.sort(ids)
  local parts, info = {}, ns.scanInfo
  overFrames(#ids, function(n)
    local id = ids[n + 1]
    parts[n + 1] = ("%d,%.0f,%.0f,%.0f;"):format(id, ns.Summarise(items[id]))
    items[id] = nil
  end, function(n)
    info.step, info.done, info.total = "pricing", n, #ids
  end, function()
    local key = region .. ":" .. house
    local scan = { t = GetServerTime(), region = region, house = house, items = table.concat(parts) }
    ns.db.scans[key] = scan
    AS.ForgetCache(key)
    AS.ForgetLive(key)
    -- For /asage scan check.
    ns.db.scanStats = { t = scan.t, auctions = info.auctions, noBuyout = info.noBuyout, unreadable = info.unreadable,
      seconds = math.floor(GetTime() - info.began) }
    stop(("%s different items priced, from %s auctions"):format(commas(#ids), commas(info.auctions)))
    AS.Fire("ScanDone", scan)
    pickUp() -- if more came while reading
  end)
end

local function read(house, region)
  local total = rowCount()
  state, known = "reading", total
  local items, info = {}, ns.scanInfo
  info.auctions, info.noBuyout, info.unreadable = total, 0, 0
  overFrames(total, function(n)
    local _, _, count, _, _, _, _, _, _, buyout, _, _, _, _, _, _, itemID = C_AuctionHouse.GetReplicateItemInfo(n)
    if not itemID or not count or count < 1 then
      info.unreadable = info.unreadable + 1
    elseif not buyout or buyout <= 0 then
      info.noBuyout = info.noBuyout + 1 -- only bids
    else
      local list = items[itemID]
      if not list then list = {}; items[itemID] = list end
      list[#list + 1] = ns.PackListing(math.max(1, math.floor(buyout / count)), count)
    end
  end, function(n)
    info.step, info.done, info.total = "reading", n, total
    if n < total then status(("Reading %d%%"):format(n / total * 100)) end
  end, function()
    if not next(items) then return stop("No buyouts found.") end
    save(items, house, region)
  end)
end

-- Auctions are coming in, for tens of seconds: read them once their number has
-- stood still a few seconds. Reading at the first sign gives less than half.
local function receive(house, region)
  -- More of a scan already read isn't a new one: no new 15 minutes.
  if state == "waiting" or ns.CooldownLeft() == 0 then ns.db.lastScan = GetServerTime() end
  run = run + 1
  state = "receiving"
  ns.scanInfo = { step = "receiving", done = rowCount(), began = ns.scanInfo and not ns.scanInfo.ended and ns.scanInfo.began or GetTime() }
  status("Receiving auctions...")
  local mine, last, same, looks = run, -1, 0, 0
  local function look()
    if run ~= mine then return end
    local n = rowCount()
    same = n > 0 and n == last and same + 1 or 0
    last, looks = n, looks + 1
    if same >= SETTLED or (looks >= MAX_RECEIVE and n > 0) then return read(house, region) end
    if looks >= MAX_RECEIVE then return stop("The server stopped sending auctions. Try later.") end
    ns.scanInfo.done = n
    ns.Fire("ScanProgress")
    C_Timer.After(1, look)
  end
  look()
end

function ns.StartScan()
  if not ns.isOpen then return AS.Print("Open the auction house first.") end
  if state ~= "idle" then return end
  local left = ns.CooldownLeft()
  if left > 0 then return status(("Next scan in %dm"):format(math.ceil(left / 60))) end
  local house = AS.HouseID(openSide())
  if not house then
    return AS.Print("Can't tell which ruleset you're on. Set it with /asage scan ruleset normal|pvp|rp|rppvp|hardcore")
  end
  run = run + 1
  state = "waiting"
  local mine, region, waited = run, AS.GetRegion(), 0
  ns.scanInfo = { step = "waiting", began = GetTime() }
  status("Waiting for server...")
  -- In the queue: the server drops what's sent while it isn't ready.
  local asked
  ns.Query.Send(function()
    if run ~= mine then return end
    asked, known = true, rowCount()
    -- Counted from the asking: it's used up even if you leave before the answer.
    ns.db.lastScan = GetServerTime()
    C_AuctionHouse.ReplicateItems()
  end)
  -- The number of auctions held changes when the answer comes; a refusal says nothing.
  local function look()
    if run ~= mine then return end
    local n = rowCount()
    if asked and n > 0 and n ~= known then return receive(house, region) end
    waited = waited + 1
    if waited > TIMEOUT then
      return stop(asked and "The server didn't answer. It allows one scan every 15 minutes, for all addons and rulesets together."
        or "The server is busy. Try again.")
    end
    C_Timer.After(1, look)
  end
  C_Timer.After(1, look)
end

-- Auctions that come without us waiting: a late answer, the rest of one, or
-- another addon's scan. They're as good as our own.
function pickUp()
  if state ~= "idle" or not ns.isOpen or not known then return end
  local n = rowCount()
  if n == 0 or n == known then return end
  local house = AS.HouseID(openSide())
  if house then receive(house, AS.GetRegion()) end
end
ns.Listen("REPLICATE_ITEM_LIST_UPDATE", pickUp)

local openHouse
ns.On("Open", function()
  local house = AS.HouseID(openSide())
  -- What the game holds may be from another auction house, or from before a reload.
  if not known or house ~= openHouse then known = rowCount() end
  openHouse = house
  pickUp()
end)

ns.On("Closed", function()
  if state ~= "idle" then stop("Scan cancelled") end
end)

-- The market of the auction house that's open, or nil.
local here
ns.On("Open", function() here = AS.HouseKey(AS.HouseID(openSide())) end)
ns.On("Closed", function() here = nil end)
function ns.MarketHere() return here end

-- When this auction house was last scanned, by you (nil if never).
function ns.LastScanHere()
  local house = AS.HouseID(openSide())
  local scan = house and ns.db.scans[AS.GetRegion() .. ":" .. house]
  return scan and scan.t
end

-- The setting "Scan prices when the auction house opens", unless this one
-- was scanned in the last so many minutes.
ns.On("Open", function()
  if not ns.db.autoScan then return end
  C_Timer.After(1, function()
    if not ns.isOpen or state ~= "idle" or ns.CooldownLeft() > 0 then return end
    local last = ns.LastScanHere()
    if last and GetServerTime() - last < ns.AutoScanMinutes() * 60 then return end
    ns.StartScan()
  end)
end)

-- /asage scan ...
function ns.ScanCommand(msg)
  local cmd, arg = msg:match("^(%S*)%s*(.*)")
  local itemID = tonumber(msg:match("item:(%d+)") or cmd)
  if itemID then
    local price, source = AS.GetPrice(itemID)
    if not price then return AS.Print("No price for that item yet.") end
    AS.Print(("Lowest %s, market value %s, %d listed (%s, %s)"):format(
      AS.Money(price.min), AS.Money(price.market), price.qty, source, AS.Ago(price.t)))
  elseif cmd:lower() == "check" then
    ns.CheckScan()
  elseif cmd:lower() == "ruleset" then
    AS.SetRuleset(ns.db, arg:lower())
  elseif ns.isOpen then
    ns.StartScan()
  else
    AS.Print("Scan: " .. AS.MarketText() .. ". Open the auction house to scan.")
    print("  /asage scan [item link] - price of one item")
    print("  /asage scan check - compare the last scan with the auction house now")
    print("  /asage scan ruleset normal|pvp|rp|rppvp|hardcore|auto - fix a wrong ruleset")
    print("  /asage - show or hide the search and lists window")
  end
end
