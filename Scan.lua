local _, ns = ...
local AS = AuctionSageLib

local COOLDOWN = 15 * 60   -- Blizzard allows one full scan per account per 15 min
local TIMEOUT = 240        -- a throttled reply can take minutes
local ROWS_PER_FRAME = 500
local ITEMS_PER_FRAME = 250

local state = "idle"       -- idle, waiting, reading
local run = 0              -- bumped to cancel callbacks from an older scan
local pending

-- What the scan is doing, for the progress panel: { step, done, total,
-- auctions, began, ended }. step: waiting, reading, pricing or ended.
ns.scanInfo = nil

local function status(text) ns.Fire("ScanStatus", text) end

function ns.ScanState() return state end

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

local function save(items, house, region)
  local ids = {}
  for id in pairs(items) do ids[#ids + 1] = id end
  table.sort(ids)
  local parts, i, mine = {}, 1, run

  local function step()
    if run ~= mine then return end
    for n = i, math.min(i + ITEMS_PER_FRAME - 1, #ids) do
      parts[n] = ("%d,%.0f,%.0f,%.0f;"):format(ids[n], AS.Summarise(items[ids[n]]))
    end
    i = i + ITEMS_PER_FRAME
    ns.scanInfo.step, ns.scanInfo.done, ns.scanInfo.total = "pricing", math.min(i - 1, #ids), #ids
    ns.Fire("ScanProgress")
    if i <= #ids then return C_Timer.After(0, step) end

    local key = region .. ":" .. house
    local scan = { t = GetServerTime(), region = region, house = house, items = table.concat(parts) }
    ns.db.scans[key] = scan
    AS.ForgetCache(key)
    stop(("%d items priced"):format(#ids))
    AS.Fire("ScanDone", scan)
  end
  step()
end

local function read(house, region)
  local total = C_AuctionHouse.GetNumReplicateItems()
  if total == 0 then
    -- Seen when throttled. Never let it wipe out good data.
    return stop("Server sent no auctions. Try later.")
  end
  state = "reading"
  ns.db.lastScan = GetServerTime()
  ns.scanInfo.auctions = total
  local items, i, mine = {}, 0, run

  local function step()
    if run ~= mine then return end
    for n = i, math.min(i + ROWS_PER_FRAME, total) - 1 do
      local _, _, count, _, _, _, _, _, _, buyout, _, _, _, _, _, _, itemID = C_AuctionHouse.GetReplicateItemInfo(n)
      if itemID and count and count > 0 and buyout and buyout > 0 then
        local list = items[itemID]
        if not list then list = {}; items[itemID] = list end
        list[#list + 1] = { math.max(1, math.floor(buyout / count)), count }
      end
    end
    i = i + ROWS_PER_FRAME
    ns.scanInfo.step, ns.scanInfo.done, ns.scanInfo.total = "reading", math.min(i, total), total
    ns.Fire("ScanProgress")
    if i < total then
      status(("Reading %d%%"):format(i / total * 100))
      return C_Timer.After(0, step)
    end
    if not next(items) then return stop("No buyouts found.") end
    save(items, house, region)
  end
  step()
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
  pending = { house = house, region = AS.GetRegion() }
  local mine = run
  ns.scanInfo = { step = "waiting", began = GetTime() }
  status("Waiting for server...")
  C_AuctionHouse.ReplicateItems()
  C_Timer.After(TIMEOUT, function()
    if run == mine and state == "waiting" then stop("No answer. Try later.") end
  end)
end

ns.On("Closed", function()
  if state ~= "idle" then stop("Scan cancelled") end
end)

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

-- Fires again for every item that loads; the first one starts the read.
ns.Listen("REPLICATE_ITEM_LIST_UPDATE", function()
  if state == "waiting" then read(pending.house, pending.region) end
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
  elseif cmd:lower() == "ruleset" then
    AS.SetRuleset(ns.db, arg:lower())
  elseif ns.isOpen then
    ns.StartScan()
  else
    AS.Print("Scan: " .. AS.MarketText() .. ". Open the auction house to scan.")
    print("  /asage scan [item link] - price of one item")
    print("  /asage scan ruleset normal|pvp|rp|rppvp|hardcore|auto - fix a wrong ruleset")
    print("  /asage - show or hide the search and lists window")
  end
end
