-- Common code, the same file in Auction Sage, Auction Sage Ledger and Auction
-- Sage Share so that each works alone. If several are installed, the newest
-- copy is used by all. Change it in all three and raise VERSION.
local VERSION = 6
if AuctionSageLib and AuctionSageLib.VERSION >= VERSION then return end
AuctionSageLib = AuctionSageLib or {}
local AS = AuctionSageLib
AS.VERSION = VERSION

-- Scans and settings live in Auction Sage.
function AS.ScanDB() return AuctionSageDB end

-- Auction house IDs used by Blizzard's API, by ruleset and side.
AS.HOUSES = {
  PvP      = { Alliance = 110, Horde = 113, Blackwater = 116 },
  Normal   = { Alliance = 111, Horde = 114, Blackwater = 117 },
  Hardcore = { Alliance = 112, Horde = 115, Blackwater = 118 },
  RP       = { Alliance = 119, Horde = 120, Blackwater = 121 },
  RPPvP    = { Alliance = 123, Horde = 124, Blackwater = 125 },
}

function AS.Print(msg) print("|cffd98e4aAuction Sage|r: " .. msg) end

local function ruleActive(name)
  local rule = Enum and Enum.GameRule and Enum.GameRule[name]
  if not rule then return nil end
  local ok, active = pcall(C_GameRules.IsGameRuleActive, rule)
  if not ok then return nil end
  return active and true or false
end

-- Forever has no realms: the ruleset plays that part. Returns nil when it
-- can't be read, because guessing would file prices under the wrong market.
function AS.GetRuleset()
  local db = AS.ScanDB()
  local override = db and db.ruleset
  if override then return override end
  if not (C_GameRules and C_GameRules.IsGameRuleActive) then return nil end
  local hc, pvp, rp = ruleActive("HardcoreRuleset"), ruleActive("PvPRuleset"), ruleActive("RPRuleset")
  if pvp == nil or rp == nil then return nil end
  if hc then return "Hardcore" end
  if pvp and rp then return "RPPvP" end
  return pvp and "PvP" or rp and "RP" or "Normal"
end

local REGION_BY_ID = { "us", "kr", "eu", "tw" }
local VALID_REGION = { us = true, eu = true, kr = true, tw = true }

-- "xx" means unknown; the companion fills in the region it was set up with.
function AS.GetRegion()
  local id = GetCurrentRegion and GetCurrentRegion()
  if id and REGION_BY_ID[id] then return REGION_BY_ID[id] end
  local getCVar = C_CVar and C_CVar.GetCVar or GetCVar
  local portal = getCVar and getCVar("portal")
  portal = portal and portal:lower()
  if VALID_REGION[portal] then return portal end
  local app = AuctionSageAppData
  return app and VALID_REGION[app.region] and app.region or "xx"
end

function AS.HouseID(side)
  local rules = AS.HOUSES[AS.GetRuleset() or ""]
  return rules and rules[side]
end

function AS.HouseKey(id) return id and (AS.GetRegion() .. ":" .. id) end

-- The market a character normally uses.
function AS.HomeKey() return AS.HouseKey(AS.HouseID(UnitFactionGroup("player"))) end

-- Prices stay in the text they're saved as, and are read from it one item at a
-- time: unpacked, a scan takes several megabytes. Your scans are
-- "id,min,market,qty;" by rising id; app data adds ",ageMinutes,sources".
-- AS.pricesAt goes up whenever a price may have changed.
AS.pricesAt = AS.pricesAt or 0

local function entryAt(text, id, at)
  local min, market, qty, extra = text:match("^" .. id .. ",(%d+),(%d+),(%d+)([^;]*);", at)
  if min then return tonumber(min), tonumber(market), tonumber(qty), extra end
end

-- Halves the text until little is left, then reads on from there.
local NEAR = 256
local function findEntry(text, id)
  local from, to = 1, #text -- from is always where an item starts
  while to - from > NEAR do
    local middle = math.floor((from + to) / 2)
    local stop = text:find(";", middle, true)
    local other = stop and stop < to and tonumber(text:match("^%d+", stop + 1))
    if not other then break end
    if other == id then return entryAt(text, id, stop + 1) end
    if other < id then from = stop + 1 else to = middle end
  end
  while true do
    local other, nextOne = text:match("^(%d+)[^;]*;()", from)
    other = tonumber(other)
    if not other or other > id then break end
    if other == id then return entryAt(text, id, from) end
    from = nextOne
  end
  -- In case the text isn't in order.
  if entryAt(text, id, 1) then return entryAt(text, id, 1) end
  local at = text:find(";" .. id .. ",", 1, true)
  if at then return entryAt(text, id, at + 1) end
end

-- The items looked at lately, for each market's text; false: not in it.
local KEEP = 300
local cache = { mine = {}, app = {} }

function AS.ForgetCache(key)
  cache.mine[key] = nil
  AS.pricesAt = AS.pricesAt + 1
end

local function readPrice(kind, key, record, id)
  if not record then return nil end
  local c = cache[kind][key]
  if not c or c.text ~= record.items or c.n >= KEEP then
    c = { text = record.items, n = 0, prices = {} }
    cache[kind][key] = c
  end
  local p = c.prices[id]
  if p == nil then
    local min, market, qty, extra = findEntry(record.items, id)
    if min then
      local age, sources = extra:match("^,(%d+),(%d+)$")
      p = { min = min, market = market, qty = qty, t = record.t - (tonumber(age) or 0) * 60, sources = tonumber(sources) }
    else
      p = false
    end
    c.prices[id] = p
    c.n = c.n + 1
  end
  return p or nil
end

local function records(key)
  local db = AS.ScanDB()
  return db and db.scans and db.scans[key], AuctionSageAppData and AuctionSageAppData.houses[key]
end

-- Lowest prices seen when looking items up, kept apart from the scan so that
-- shared scans stay whole: db.live[key][itemID] = { min, t, market, qty }.
-- market and qty only for items the scan didn't have.
local function liveAt(key)
  local db = AS.ScanDB()
  return db and db.live and db.live[key]
end

-- partial: only one version of the item was looked at (a random suffix), so
-- it can lower the price but not raise it.
function AS.SetLive(key, itemID, min, partial, market, qty)
  local db = AS.ScanDB()
  if not (db and key and itemID and min and min > 0) then return end
  local p = AS.GetPrice(itemID, key)
  if not p and (partial or not market) then return end
  if p and partial and min >= p.min then return end
  db.live = db.live or {}
  db.live[key] = db.live[key] or {}
  local own = not p or p.looked -- not in any scan
  db.live[key][itemID] = { min = min, t = GetServerTime(),
    market = own and (market or p.market) or nil, qty = own and (qty or p.qty) or nil }
  AS.pricesAt = AS.pricesAt + 1
end

-- A new scan has newer prices.
function AS.ForgetLive(key)
  local db = AS.ScanDB()
  if db and db.live then db.live[key] = nil end
  AS.pricesAt = AS.pricesAt + 1
end

-- p with the lowest price seen since. minT: when that was.
local function withLive(p, seen)
  if not seen or (p and p.t > seen.t) then return p end
  if p then
    return { min = seen.min, minT = seen.t, market = p.market, qty = p.qty, t = p.t, sources = p.sources }
  end
  if not seen.market then return nil end
  return { min = seen.min, minT = seen.t, market = seen.market, qty = seen.qty or 0, t = seen.t, looked = true }
end

-- Newest price wins, whether it came from your own scan, the server, or
-- looking the item up.
function AS.GetPrice(itemID, key)
  key = key or AS.HomeKey()
  if not key then return nil end
  local scan, shared = records(key)
  local mine, app = readPrice("mine", key, scan, itemID), readPrice("app", key, shared, itemID)
  local p, source = app, "shared"
  if mine and (not app or mine.t >= app.t) then p, source = mine, "your scan" end
  local live = liveAt(key)
  local out = withLive(p, live and live[itemID])
  if out then return out, p and source or "looked up" end
end

-- The lowest price of every item known at a market: { [itemID] = copper }, from
-- the same place AS.GetPrice takes it.
function AS.LowestPrices(key)
  key = key or AS.HomeKey()
  if not key then return {} end
  local scan, shared = records(key)
  local out = {}
  if scan then
    for id, min in scan.items:gmatch("(%d+),(%d+)[^;]*;") do out[tonumber(id)] = tonumber(min) end
  end
  if shared then
    for id, min, age in shared.items:gmatch("(%d+),(%d+),%d+,%d+,?(%d*)[^;]*;") do
      id = tonumber(id)
      if not out[id] or shared.t - (tonumber(age) or 0) * 60 > scan.t then out[id] = tonumber(min) end
    end
  end
  for id in pairs(liveAt(key) or {}) do
    local p = AS.GetPrice(id, key)
    out[id] = p and p.min
  end
  return out
end

function AS.HasPrices(key)
  key = key or AS.HomeKey()
  if not key then return false end
  local scan, shared = records(key)
  return (scan and scan.items ~= "") or (shared and shared.items ~= "") or next(liveAt(key) or {}) ~= nil
end

function AS.Ago(t)
  local m = math.max(0, math.floor((GetServerTime() - t) / 60))
  if m < 1 then return "just now" end
  if m < 60 then return m .. "m ago" end
  if m < 1440 then return math.floor(m / 60) .. "h ago" end
  return math.floor(m / 1440) .. "d ago"
end

function AS.Money(copper)
  local f = C_CurrencyInfo and C_CurrencyInfo.GetCoinTextureString or GetCoinTextureString
  if f then return f(copper) end
  return ("%dg %ds %dc"):format(copper / 10000, copper / 100 % 100, copper % 100)
end


-- Shared by the addons that need to know the market.
local RULESETS = { pvp = "PvP", normal = "Normal", hardcore = "Hardcore", rp = "RP", rppvp = "RPPvP" }
function AS.SetRuleset(db, name)
  db.ruleset = RULESETS[name]
  AS.Print("Ruleset: " .. (RULESETS[name] or "detect automatically"))
end

function AS.MarketText()
  return ("%s %s"):format(AS.GetRegion():upper(), AS.GetRuleset() or "unknown ruleset")
end

-- Lets the addons react to each other without depending on each other.
AS.listeners = AS.listeners or {}
function AS.On(event, fn)
  local list = AS.listeners[event] or {}
  AS.listeners[event] = list
  list[#list + 1] = fn
end
function AS.Fire(event, ...)
  for _, fn in ipairs(AS.listeners[event] or {}) do fn(...) end
end

function AS.Skin(frame)
  frame:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
  frame:SetBackdropColor(0.07, 0.06, 0.05, 0.95)
  frame:SetBackdropBorderColor(0.45, 0.30, 0.16, 1)
end
