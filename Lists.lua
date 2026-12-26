-- Shopping lists: your own, and Auctionator's (read only), so lists that
-- other addons send to Auctionator show up here with their quantities.
local _, ns = ...

local L = {}
ns.Lists = L

-- An entry is a saved search with a quantity:
-- { text, exact, qty, itemID, category, minLevel, maxLevel, minItemLevel,
--   maxItemLevel, minPrice, maxPrice, quality, (rest kept for Auctionator) }
-- With an itemID (lists from other addons) the item is looked up directly.

-- Auctionator's search string, fields split by ";":
-- name;category;minIlvl;maxIlvl;minLvl;maxLvl;minCrafted;maxCrafted;
-- minGold;maxGold;quality;tier;expansion;quantity. An exact name is in quotes.
function L.Parse(s)
  local f = {}
  for part in ((s or "") .. ";"):gmatch("([^;]*);") do f[#f + 1] = part end
  local function num(i)
    local n = tonumber(f[i])
    if n and n ~= 0 then return n end
  end
  local function copper(i)
    local n = num(i)
    return n and math.floor(n * 10000 + 0.5)
  end
  local text = f[1] or ""
  local exact = text:match('^"(.*)"$')
  return {
    text = exact or text, exact = exact ~= nil,
    category = (f[2] or "") ~= "" and f[2] or nil,
    minItemLevel = num(3), maxItemLevel = num(4), minLevel = num(5), maxLevel = num(6),
    minCraftedLevel = num(7), maxCraftedLevel = num(8),
    minPrice = copper(9), maxPrice = copper(10),
    quality = tonumber(f[11]), tier = tonumber(f[12]), expansion = tonumber(f[13]),
    qty = num(14),
  }
end

function L.Compose(e)
  local function s(v) return v and tostring(v) or "" end
  local function gold(c) return c and tostring(c / 10000) or "" end
  return table.concat({
    e.exact and ('"' .. e.text .. '"') or e.text, e.category or "",
    s(e.minItemLevel), s(e.maxItemLevel), s(e.minLevel), s(e.maxLevel),
    s(e.minCraftedLevel), s(e.maxCraftedLevel), gold(e.minPrice), gold(e.maxPrice),
    s(e.quality), s(e.tier), s(e.expansion), s(e.qty),
  }, ";")
end

-- Parsed once, so each entry stays the same table between redraws.
local parsed = {}

local function auctionatorLists()
  local mgr = Auctionator and Auctionator.Shopping and Auctionator.Shopping.ListManager
  if not mgr then return {} end
  -- Not part of Auctionator's published API, so a change there mustn't break us.
  local ok, out = pcall(function()
    local lists = {}
    for i = 1, mgr:GetCount() do
      local list = mgr:GetByIndex(i)
      if not (list.IsTemporary and list:IsTemporary()) then
        local entries = {}
        for _, s in ipairs(list:GetAllItems()) do
          local key = list:GetName() .. "\0" .. s
          parsed[key] = parsed[key] or L.Parse(s)
          entries[#entries + 1] = parsed[key]
        end
        lists[#lists + 1] = { name = list:GetName(), entries = entries }
      end
    end
    return lists
  end)
  return ok and out or {}
end

function L.HasAuctionator()
  return Auctionator and Auctionator.Shopping and Auctionator.Shopping.ListManager ~= nil
end

-- Every list: { key, name, source, entries, mine (the saved table, if ours) }.
function L.All()
  local out = {}
  for _, list in ipairs(ns.db.lists) do
    out[#out + 1] = { key = "cw:" .. list.name, name = list.name, source = "Auction Sage", entries = list.items, mine = list }
  end
  for _, list in ipairs(auctionatorLists()) do
    out[#out + 1] = { key = "atr:" .. list.name, name = list.name, source = "Auctionator", entries = list.entries }
  end
  return out
end

function L.Get(key)
  for _, list in ipairs(L.All()) do
    if list.key == key then return list end
  end
end

local function find(name)
  for i, list in ipairs(ns.db.lists) do
    if list.name:lower() == name:lower() then return list, i end
  end
end

function L.Create(name)
  name = (name or ""):gsub("^%s+", ""):gsub("%s+$", ""):gsub("%^", "")
  if name == "" then return nil, "Give the list a name." end
  if find(name) then return nil, "There's already a list called " .. name .. "." end
  local list = { name = name, items = {} }
  table.insert(ns.db.lists, list)
  return list
end

function L.Delete(name)
  local list, i = find(name)
  if not list then return end
  table.remove(ns.db.lists, i)
  ns.db.progress["cw:" .. list.name] = nil
end

-- Adds an entry, or sets the quantity if the list already has that search.
function L.Put(list, entry)
  entry.text = (entry.text or ""):gsub("^%s+", ""):gsub("%s+$", ""):gsub("[;%^]", "")
  if entry.text == "" then return nil, "Type an item name, or shift-click an item." end
  for _, e in ipairs(list.items) do
    local same = e.itemID and entry.itemID and e.itemID == entry.itemID
      or e.text:lower() == entry.text:lower() and e.exact == entry.exact
    if same then
      for k, v in pairs(entry) do
        if k ~= "text" then e[k] = v end -- keep the name as first written
      end
      return e
    end
  end
  table.insert(list.items, entry)
  return entry
end

-- Makes or replaces a whole list, as other addons do through AuctionSageAPI.
function L.Replace(name, entries)
  local list = find(name) or L.Create(name)
  if not list then return nil end
  list.items = {}
  for _, e in ipairs(entries) do L.Put(list, e) end
  ns.db.progress["cw:" .. list.name] = nil
  return list
end

-- The name to show: the game's name for the item when it's known.
function L.Name(entry)
  return entry.itemID and ns.ItemInfo(entry.itemID) or entry.text
end

function L.Remove(list, index)
  table.remove(list.items, index)
end

-- How much of an entry you've bought. Forgotten when the wanted quantity
-- changes, as it does when another addon sends a fresh list.
local function progressKey(entry) return (entry.exact and "=" or "~") .. entry.text:lower() end

function L.Bought(listKey, entry)
  local all = ns.db.progress[listKey]
  local p = all and all[progressKey(entry)]
  if not p or p.qty ~= (entry.qty or 0) then return 0 end
  return p.bought
end

function L.AddBought(listKey, entry, n)
  local all = ns.db.progress[listKey] or {}
  ns.db.progress[listKey] = all
  local key = progressKey(entry)
  all[key] = { qty = entry.qty or 0, bought = L.Bought(listKey, entry) + n }
end

function L.ResetProgress(listKey) ns.db.progress[listKey] = nil end

-- Units still to buy, or nil when the entry has no quantity.
function L.Left(listKey, entry)
  if not entry.qty then return nil end
  return math.max(0, entry.qty - L.Bought(listKey, entry))
end

-- Auctionator's export: one list per line, "Name^search^search...".
function L.Export(list)
  local parts = { list.name }
  for _, e in ipairs(list.entries) do parts[#parts + 1] = L.Compose(e) end
  return table.concat(parts, "^")
end

-- Returns the names of the lists made or updated.
function L.Import(text)
  local done = {}
  for line in ((text or "") .. "\n"):gmatch("([^\r\n]*)\r?\n") do
    local name, rest = line:match("^([^%^]+)%^(.*)$")
    if name then
      name = name:gsub("^%s+", ""):gsub("%s+$", "")
      local list = find(name) or L.Create(name)
      if list then
        for s in (rest .. "^"):gmatch("([^%^]*)%^") do
          if s:match("%S") then L.Put(list, L.Parse(s)) end
        end
        done[#done + 1] = list.name
      end
    end
  end
  return done
end
