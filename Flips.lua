-- Finds items listed for less than they're worth some other way: sold to a
-- vendor, or disenchanted. Works from the prices of the last full scan (or
-- shared prices), since the auction house can't search by profit itself.
local _, ns = ...
local AS = AuctionSageLib

local F = {}
ns.Flips = F

local PER_FRAME = 400   -- items looked at each frame
local LOAD_BATCH = 300  -- item details asked for each round; asking for thousands at once loses most
local LOAD_ROUND = 0.5  -- seconds between rounds
local LOAD_STALLS = 8   -- rounds with nothing new loaded before giving up

local instant = C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant
local requestLoad = C_Item and C_Item.RequestLoadItemDataByID

-- What one is worth another way, or nil (and "loading" while unknown). Third:
-- what to count on when that's an average, for the chance the player wants.
local WORTH = {
  vendor = function(id)
    local _, _, sell = ns.ItemFacts(id)
    if not sell then return nil, true end
    return sell > 0 and sell or nil
  end,
  disenchant = function(id)
    local classID = instant and select(6, instant(id))
    if classID and classID ~= 2 and classID ~= 4 then return nil end -- only gear
    if not ns.ItemFacts(id) then return nil, true end
    -- What you're left with: the materials are sold here, for Blizzard's 5%.
    local value = ns.Disenchant.Value(id)
    if not value then return nil end
    value = math.floor(value * 0.95)
    return value, false, math.min(value, ns.Disenchant.AtLeast(id, ns.DisenchantChance()))
  end,
}

-- The least chance of a profit to look for, in percent.
function ns.DisenchantChance() return math.max(1, math.min(100, ns.db.disenchantChance or 100)) end

-- Lowest prices seen live since the auction house opened, leaving out your own
-- auctions, and which items had none:
-- [itemID] = { min (nil: none for sale), t }.
local live = {}
function F.SetLive(itemID, min) live[itemID] = { min = min, t = GetServerTime() } end
ns.On("Closed", function() live = {} end)

local run = 0

function F.Stop() run = run + 1 end

-- kind: "vendor" or "disenchant". minProfit: copper per item.
-- onProgress(done, total, loading): loading is true while the game sends
-- item details. onDone(results, loadingLeft). Each result:
-- { itemID, min, qty, worth, cap, profit, t }. cap: what to count on, if less than worth.
function F.Find(kind, minProfit, onProgress, onDone)
  run = run + 1
  local mine, worth = run, WORTH[kind]
  local lowest = AS.LowestPrices()
  local ids = {}
  for id in pairs(lowest) do ids[#ids + 1] = id end
  table.sort(ids)
  local results, waiting, i = {}, {}, 1

  local function check(id)
    local value, loading, cap = worth(id)
    if loading then return false end
    if not value then return true end
    local seen, min = live[id], lowest[id]
    if not seen and (cap or value) - min < (minProfit or 1) then return true end
    local p = AS.GetPrice(id)
    if not p then return true end
    if seen and seen.t >= (p.minT or p.t) then min = seen.min end
    if min and (cap or value) - min >= (minProfit or 1) then
      results[#results + 1] = { itemID = id, min = min, qty = p.qty, worth = value, cap = cap, profit = value - min, t = p.t }
    end
    return true
  end

  local function finish()
    table.sort(results, function(a, b) return a.profit > b.profit end)
    onDone(results, #waiting, #ids)
  end

  -- Items the game hadn't loaded: ask for a batch at a time, and look at
  -- each again once it's there, until nothing new arrives for a while.
  local requested, stalls, total = {}, 0, 0
  local function ask()
    local n = 0
    for _, id in ipairs(waiting) do
      if n >= LOAD_BATCH then return false end
      if not requested[id] then
        requested[id] = true
        n = n + 1
        if requestLoad then requestLoad(id) end
      end
    end
    return n == 0 -- everything has been asked for
  end
  local function load()
    if run ~= mine then return end
    local left = {}
    for _, id in ipairs(waiting) do
      if not check(id) then left[#left + 1] = id end
    end
    local loaded = #waiting - #left
    waiting = left
    if #waiting == 0 then return finish() end
    local allAsked = ask()
    stalls = (loaded > 0 or not allAsked) and 0 or stalls + 1
    if stalls >= LOAD_STALLS then return finish() end
    onProgress(total - #waiting, total, true)
    C_Timer.After(LOAD_ROUND, load)
  end

  local step
  step = function()
    if run ~= mine then return end
    for n = i, math.min(i + PER_FRAME - 1, #ids) do
      if not check(ids[n]) then waiting[#waiting + 1] = ids[n] end
    end
    i = i + PER_FRAME
    onProgress(math.min(i - 1, #ids), #ids)
    if i <= #ids then return C_Timer.After(0, step) end
    if #waiting == 0 then return finish() end
    total = #waiting
    ask()
    onProgress(0, total, true)
    C_Timer.After(LOAD_ROUND, load)
  end
  if #ids == 0 then return onDone({}, 0, 0) end
  step()
end
