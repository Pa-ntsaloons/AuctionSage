-- Common code, the same file in Auction Sage, Auction Sage Ledger and Auction
-- Sage Share so that each works alone. If several are installed, the newest
-- copy is used by all. Change it in all three and raise VERSION.
local VERSION = 4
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

-- listings: array of { unitPrice, count }.
-- Market value = average price of the cheapest 15% of units, so one silly
-- lowball or a wall of overpriced listings doesn't move it much.
-- internal/market/market.go has the same calculation; keep them in step.
function AS.Summarise(listings)
  table.sort(listings, function(a, b) return a[1] < b[1] end)
  local qty = 0
  for i = 1, #listings do qty = qty + listings[i][2] end
  local want = math.max(1, math.ceil(qty * 15 / 100))
  local left, sum = want, 0
  for i = 1, #listings do
    local take = math.min(left, listings[i][2])
    sum = sum + take * listings[i][1]
    left = left - take
    if left == 0 then break end
  end
  return listings[1][1], math.floor(sum / want), qty
end

-- Local scans are "id,min,market,qty;". App data adds ",ageMinutes,sources".
function AS.Decode(blob, time)
  local out = {}
  for id, min, market, qty, extra in blob:gmatch("(%d+),(%d+),(%d+),(%d+)([^;]*);") do
    local age, sources = extra:match("^,(%d+),(%d+)$")
    out[tonumber(id)] = {
      min = tonumber(min), market = tonumber(market), qty = tonumber(qty),
      t = time - (tonumber(age) or 0) * 60, sources = tonumber(sources),
    }
  end
  return out
end

local cache = { mine = {}, app = {} }

function AS.ForgetCache(key) cache.mine[key] = nil end

local function load(kind, key, record)
  if not record then return nil end
  local c = cache[kind][key]
  if not c then
    c = AS.Decode(record.items, record.t)
    cache[kind][key] = c
  end
  return c
end

-- Newest price wins, whether it came from your own scan or the server.
function AS.GetPrice(itemID, key)
  key = key or AS.HomeKey()
  if not key then return nil end
  local db = AS.ScanDB()
  local mine = load("mine", key, db and db.scans and db.scans[key])
  local app = load("app", key, AuctionSageAppData and AuctionSageAppData.houses[key])
  mine, app = mine and mine[itemID], app and app[itemID]
  if mine and (not app or mine.t >= app.t) then return mine, "your scan" end
  if app then return app, "shared" end
end

-- Every price known at a market: { [itemID] = price }, the newer of your
-- scan and the shared prices for each item.
function AS.AllPrices(key)
  key = key or AS.HomeKey()
  if not key then return {} end
  local db = AS.ScanDB()
  local mine = load("mine", key, db and db.scans and db.scans[key])
  local app = load("app", key, AuctionSageAppData and AuctionSageAppData.houses[key])
  local out = {}
  for id, p in pairs(app or {}) do out[id] = p end
  for id, p in pairs(mine or {}) do
    if not out[id] or p.t >= out[id].t then out[id] = p end
  end
  return out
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
