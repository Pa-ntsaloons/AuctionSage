-- What disenchanting an item is worth: the materials it gives, by its
-- required level, quality and type, priced at their market value.
local _, ns = ...
local AS = AuctionSageLib

local D = {}
ns.Disenchant = D

local M = {
  STRANGE_DUST = 10940, SOUL_DUST = 11083, VISION_DUST = 11137, DREAM_DUST = 11176, ILLUSION_DUST = 16204,
  LESSER_MAGIC = 10938, GREATER_MAGIC = 10939, LESSER_ASTRAL = 10998, GREATER_ASTRAL = 11082,
  LESSER_MYSTIC = 11134, GREATER_MYSTIC = 11135, LESSER_NETHER = 11174, GREATER_NETHER = 11175,
  LESSER_ETERNAL = 16202, GREATER_ETERNAL = 16203,
  SMALL_GLIMMERING = 10978, LARGE_GLIMMERING = 11084, SMALL_GLOWING = 11138, LARGE_GLOWING = 11139,
  SMALL_RADIANT = 11177, LARGE_RADIANT = 11178, SMALL_BRILLIANT = 14343, LARGE_BRILLIANT = 14344,
  NEXUS_CRYSTAL = 20725,
}
D.MATERIALS = M

-- By required level ("Requires Level" on the tooltip, not item level).
-- Counts are the middle of the range: 1-2 is 1.5, 2-5 is 3.5. The table
-- doesn't say how many shards or crystals drop, so that's taken as one.
D.ROWS = {
  { max = 10, dust = { M.STRANGE_DUST, 1.5 }, essence = { M.LESSER_MAGIC, 1.5 } },
  { max = 15, dust = { M.STRANGE_DUST, 2.5 }, essence = { M.GREATER_MAGIC, 1.5 }, shard = M.SMALL_GLIMMERING },
  { max = 20, dust = { M.STRANGE_DUST, 5 }, essence = { M.LESSER_ASTRAL, 1.5 }, shard = M.SMALL_GLIMMERING },
  { max = 25, dust = { M.SOUL_DUST, 1.5 }, essence = { M.GREATER_ASTRAL, 1.5 }, shard = M.LARGE_GLIMMERING },
  { max = 30, dust = { M.SOUL_DUST, 3.5 }, essence = { M.LESSER_MYSTIC, 1.5 }, shard = M.SMALL_GLOWING },
  { max = 35, dust = { M.VISION_DUST, 1.5 }, essence = { M.GREATER_MYSTIC, 1.5 }, shard = M.LARGE_GLOWING },
  { max = 40, dust = { M.VISION_DUST, 3.5 }, essence = { M.LESSER_NETHER, 1.5 }, shard = M.SMALL_RADIANT },
  { max = 45, dust = { M.DREAM_DUST, 1.5 }, essence = { M.GREATER_NETHER, 1.5 }, shard = M.LARGE_RADIANT },
  { max = 50, dust = { M.DREAM_DUST, 3.5 }, essence = { M.LESSER_ETERNAL, 1.5 }, shard = M.SMALL_BRILLIANT },
  { max = 55, dust = { M.ILLUSION_DUST, 1.5 }, essence = { M.GREATER_ETERNAL, 1.5 }, shard = M.LARGE_BRILLIANT, crystal = M.NEXUS_CRYSTAL },
  { max = 60, dust = { M.ILLUSION_DUST, 3.5 }, essence = { M.GREATER_ETERNAL, 2 }, shard = M.LARGE_BRILLIANT, crystal = M.NEXUS_CRYSTAL },
}

local WEAPON, ARMOR = 2, 4
local UNCOMMON, RARE, EPIC = 2, 3, 4
local SHARD_CHANCE = 0.05 -- uncommon gear: "rarely" a shard, 3-5%

local function rowFor(level)
  for _, row in ipairs(D.ROWS) do
    if level <= row.max then return row end
  end
end

-- What an item gives: array of { itemID, chance, count }, or nil when it
-- can't be disenchanted (or the table doesn't cover it).
function D.Yield(quality, level, classID)
  if classID ~= WEAPON and classID ~= ARMOR then return nil end
  local row = rowFor(math.max(1, level or 1))
  if not row then return nil end
  if quality == UNCOMMON then
    local dust, essence = 0.75, 0.20 -- armor gives mostly dust
    if classID == WEAPON then dust, essence = 0.20, 0.75 end -- weapons mostly essences
    local out = { { row.dust[1], dust, row.dust[2] }, { row.essence[1], essence, row.essence[2] } }
    if row.shard then out[3] = { row.shard, SHARD_CHANCE, 1 } end
    return out
  elseif quality == RARE then
    return row.shard and { { row.shard, 1, 1 } } or nil
  elseif quality == EPIC then
    -- Epics up to level 50 give a shard, higher ones a crystal.
    if (level or 1) <= 50 then return row.shard and { { row.shard, 1, 1 } } or nil end
    return row.crystal and { { row.crystal, 1, 1 } } or nil
  end
end

-- What one material sells for: its market value, else the lowest listed.
function D.MaterialPrice(itemID)
  local p = AS.GetPrice(itemID)
  if not p then return nil end
  return p.market > 0 and p.market or p.min
end

-- Value of disenchanting one, the yield, and whether any material had no
-- price (counted as nothing). nil if it can't be disenchanted or isn't loaded.
function D.Value(itemID)
  local f = ns.ItemFacts(itemID)
  if not f then return nil end
  local yield = D.Yield(f.q, f.lvl, f.class)
  if not yield then return nil end
  local value, missing = 0, false
  for _, y in ipairs(yield) do
    local price = D.MaterialPrice(y[1])
    if price then value = value + y[2] * y[3] * price else missing = true end
  end
  return math.floor(value), yield, missing
end

-- What Auctionator thinks, when it's turned on, to compare.
function D.AuctionatorValue(itemID)
  local v1 = Auctionator and Auctionator.API and Auctionator.API.v1
  if not (v1 and v1.GetDisenchantPriceByItemID) then return nil end
  local ok, value = pcall(v1.GetDisenchantPriceByItemID, "Auction Sage", itemID)
  return ok and type(value) == "number" and value or nil
end

-- Tooltip lines explaining a value.
function D.Explain(tooltip, itemID)
  local value, yield, missing = D.Value(itemID)
  if not value then return end
  tooltip:AddLine(" ")
  tooltip:AddDoubleLine("Disenchants into", ns.Money(value), 0.85, 0.56, 0.29, 1, 1, 1)
  for _, y in ipairs(yield) do
    local name = ns.ItemInfo(y[1]) or ("item " .. y[1])
    local price = D.MaterialPrice(y[1])
    local count = y[3] == math.floor(y[3]) and tostring(y[3]) or ("%.1f"):format(y[3])
    tooltip:AddDoubleLine(("%d%%  %sx %s"):format(y[2] * 100 + 0.5, count, name),
      price and ns.Money(price) .. " each" or "|cffff8040no price|r", 0.8, 0.8, 0.8, 0.8, 0.8, 0.8)
  end
  if missing then tooltip:AddLine("Materials without a price count as nothing. Scan to price them.", 1, 0.5, 0.25, true) end
  local theirs = D.AuctionatorValue(itemID)
  if theirs then tooltip:AddDoubleLine("Auctionator says", ns.Money(theirs), 0.6, 0.6, 0.6, 0.6, 0.6, 0.6) end
end
