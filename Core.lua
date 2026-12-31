local addonName, ns = ...
local AS = AuctionSageLib

-- One frame for every game event the addon uses.
local frame = CreateFrame("Frame")
local handlers = {}

-- The rest only matter while the auction house is open, and some come many
-- times a second elsewhere (errors in combat, items loading).
local ALWAYS = { ADDON_LOADED = true, PLAYER_ENTERING_WORLD = true, AUCTION_HOUSE_SHOW = true, AUCTION_HOUSE_CLOSED = true }

function ns.Listen(event, fn)
  local list = handlers[event]
  if not list then
    list = {}
    handlers[event] = list
    -- Unknown events are an error, and not every client has every event.
    if ALWAYS[event] or ns.isOpen then pcall(frame.RegisterEvent, frame, event) end
  end
  list[#list + 1] = fn
end

local function listenAll(on)
  for event in pairs(handlers) do
    if not ALWAYS[event] then pcall(on and frame.RegisterEvent or frame.UnregisterEvent, frame, event) end
  end
end

frame:SetScript("OnEvent", function(_, event, ...)
  local list = handlers[event]
  if not list then return end
  for i = 1, #list do list[i](...) end
end)

-- Messages between the files of this addon.
local bus = {}
function ns.On(name, fn)
  bus[name] = bus[name] or {}
  table.insert(bus[name], fn)
end
function ns.Fire(name, ...)
  for _, fn in ipairs(bus[name] or {}) do fn(...) end
end

ns.Listen("ADDON_LOADED", function(name)
  if name ~= addonName then return end
  local db = AuctionSageDB or {}
  AuctionSageDB = db
  db.scans = db.scans or {}       -- your scans, by market
  db.seen = db.seen or {}         -- markets played, so the companion knows what to download
  db.lists = db.lists or {}       -- shopping lists made here
  db.progress = db.progress or {} -- how much of each list entry you've bought
  db.search = db.search or {}     -- the search filters you last used
  -- What item lookups need, kept between sessions: the game only sends an
  -- item's details when asked, a few hundred a second. Cleared each patch.
  local build = GetBuildInfo and select(4, GetBuildInfo())
  if db.factsBuild ~= build then db.facts, db.factsBuild = {}, build end
  db.facts = db.facts or {}
  ns.PackFacts(db.facts)
  db.buyBlocked, db.postBlocked = nil, nil -- try again each session
  ns.db = db
  ns.Fire("Loaded", db)
end)

ns.isOpen = false
ns.Listen("AUCTION_HOUSE_SHOW", function()
  ns.isOpen = true
  listenAll(true)
  -- Blizzard loads its auction window on this same event; let it finish.
  C_Timer.After(0, function() if ns.isOpen then ns.Fire("Open") end end)
end)
ns.Listen("AUCTION_HOUSE_CLOSED", function()
  ns.isOpen = false
  ns.Fire("Closed")
  listenAll(false)
end)

-- "12", "1.5", "1g 50s", "75s", "20c" -> copper. nil if it isn't money.
function ns.ParseMoney(text)
  text = (text or ""):lower():gsub("%s", "")
  if text == "" then return nil end
  local gold = tonumber(text)
  if gold then return gold >= 0 and math.floor(gold * 10000 + 0.5) or nil end
  local total, rest = 0, text
  for n, unit in text:gmatch("(%d+%.?%d*)([gsc])") do
    total = total + tonumber(n) * (unit == "g" and 10000 or unit == "s" and 100 or 1)
  end
  rest = text:gsub("%d+%.?%d*[gsc]", "")
  if rest ~= "" then return nil end
  return math.floor(total + 0.5)
end

local getItemInfo = C_Item and C_Item.GetItemInfo or GetItemInfo

-- Name, quality and icon of an item, or nil while the game is still loading it.
function ns.ItemInfo(itemID)
  if not itemID or not getItemInfo then return nil end
  local name, _, quality, _, _, _, _, _, _, icon = getItemInfo(itemID)
  if not name and C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(itemID) end
  return name, quality, icon
end

-- An item's details are kept as one number each, as there are thousands.
-- From its low end: quality, required level, class, whether it stacks, and
-- what a vendor pays.
local Q, LVL, CLASS, STACK = 16, 128, 32, 2

local function pack(quality, level, sell, class, stack)
  return math.min(quality or 0, Q - 1) + Q * (math.min(level or 0, LVL - 1) + LVL * (math.min(class or 0, CLASS - 1)
    + CLASS * (((stack or 1) > 1 and 1 or 0) + STACK * (sell or 0))))
end

-- Early versions kept a table for each.
function ns.PackFacts(facts)
  for id, f in pairs(facts) do
    if type(f) == "table" then facts[id] = pack(f.q, f.lvl, f.sell, f.class, f.stack) end
  end
end

-- Quality, required level, vendor price, class and whether it stacks; or nil
-- while the game is still loading the item.
function ns.ItemFacts(itemID)
  local facts = ns.db and ns.db.facts
  local f = facts and facts[itemID]
  if not f then
    if not getItemInfo then return nil end
    local name, _, quality, _, minLevel, _, _, stack, _, _, sell, classID = getItemInfo(itemID)
    if not name then return nil end
    f = pack(quality, minLevel, sell, classID, stack)
    if facts then facts[itemID] = f end
  end
  local quality = f % Q; f = (f - quality) / Q
  local level = f % LVL; f = (f - level) / LVL
  local class = f % CLASS; f = (f - class) / CLASS
  local stacks = f % STACK
  return quality, level, (f - stacks) / STACK, class, stacks == 1
end

local instant = C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant
function ns.IsBag(itemID) return itemID and instant and select(6, instant(itemID)) == 1 or false end

-- How many slots a bag has, read from its tooltip ("16 Slot Bag"); nil for
-- other items, and while the game is still loading it.
local slots, slotLine = {}, nil
function ns.BagSlots(itemKey)
  local id = itemKey.itemID
  if slots[id] then return slots[id] end
  if not ns.IsBag(id) then return nil end
  if not slotLine then
    -- The game's own wording, as a pattern: numbers and names may be numbered (%1$d).
    slotLine = "^" .. (CONTAINER_SLOTS or "%d Slot %s"):gsub("%%%d?%$?d", "\1"):gsub("%%%d?%$?s", "\2")
      :gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0"):gsub("\1", "(%%d+)"):gsub("\2", ".+")
  end
  local ok, data = pcall(function() return C_TooltipInfo and C_TooltipInfo.GetItemByID(id) end)
  for _, line in ipairs(ok and data and data.lines or {}) do
    local n = tonumber((line.leftText or ""):match(slotLine))
    if n then slots[id] = n; return n end
  end
  -- What Blizzard's own list shows for bags.
  local extra
  ok, extra = pcall(function() return C_AuctionHouse.GetExtraBrowseInfo(itemKey) end)
  if ok and type(extra) == "number" and extra > 0 then slots[id] = extra; return extra end
end

-- An item's icon; the game knows it without loading the item.
local iconByID = C_Item and C_Item.GetItemIconByID or GetItemIcon
function ns.Icon(itemID)
  return itemID and (iconByID and iconByID(itemID) or select(3, ns.ItemInfo(itemID))) or "Interface\\Icons\\INV_Misc_QuestionMark"
end

function ns.QualityColor(quality)
  local c = ITEM_QUALITY_COLORS and quality and ITEM_QUALITY_COLORS[quality]
  if c then return c.r, c.g, c.b end
  return 1, 1, 1
end

function ns.BagCount(itemID)
  local count = C_Item and C_Item.GetItemCount or GetItemCount
  return itemID and count and count(itemID, false) or 0
end

function ns.Money(copper) return AS.Money(math.floor((copper or 0) + 0.5)) end

local COIN = "%s|TInterface\\MoneyFrame\\UI-%sIcon:0:0:2:0|t"

-- How wide text is in a font, or nil when it can't be told. Measured away from
-- any tooltip: in combat the game can keep sizes on a tooltip secret, and
-- calculating with a secret is an error.
local ruler
function ns.TextWidth(text, font, size, flags)
  if not ruler then
    ruler = UIParent:CreateFontString(nil, "ARTWORK", "GameTooltipText")
    ruler:Hide()
  end
  ruler:SetFont(font, size, flags)
  ruler:SetText(text)
  local width = ruler:GetStringWidth()
  if not width or (issecretvalue and issecretvalue(width)) or width == 0 then return nil end
  return width
end

-- The room any two digits need in a font: digits differ in width (a 1 is narrow).
local pairWidths = {}
function ns.PairWidth(font, size, flags)
  local key = font .. size .. (flags or "")
  if not pairWidths[key] then
    local most = 0
    for d = 0, 9 do
      local width = ns.TextWidth(d .. d, font, size, flags)
      if not width then return nil end
      most = math.max(most, width)
    end
    pairWidths[key] = most
  end
  return pairWidths[key]
end

-- Two digits, with a blank in front of narrow ones so they all take the same room.
local pairText = {}
local function twoDigits(n)
  if pairText[n] then return pairText[n] end
  local text = ("%02d"):format(n)
  local font, size, flags
  if GameTooltipText then font, size, flags = GameTooltipText:GetFont() end
  local most = font and size and ns.PairWidth(font, size, flags)
  local width = most and ns.TextWidth(text, font, size, flags)
  if not width then return text end -- can't tell now: try again next time
  local blank = math.floor(most - width + 0.5)
  if blank > 0 then text = ("|TInterface\\Common\\spacer:1:%d|t"):format(blank) .. text end
  pairText[n] = text
  return text
end

-- Whether to show market values and shares of them (a setting). They still price
-- disenchant materials, and still warn before a very bad deal.
function ns.ShowsMarket() return ns.db ~= nil and ns.db.showMarket ~= false end

-- Money for tooltips: every coin after the first is shown with two digits, so
-- 7 silver is 7s 00c and 1 gold is 1g 00s 00c, and the coins line up.
function ns.TipMoney(copper)
  copper = math.floor((copper or 0) + 0.5)
  local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
  if copper < 100 then return COIN:format(c, "Copper") end
  local text = COIN:format(g > 0 and twoDigits(s) or s, "Silver") .. " " .. COIN:format(twoDigits(c), "Copper")
  if g == 0 then return text end
  return COIN:format(BreakUpLargeNumbers and BreakUpLargeNumbers(g) or g, "Gold") .. " " .. text
end

-- Copper as text you can type back: 12345 -> "1g 23s 45c".
function ns.MoneyText(copper)
  copper = math.floor((copper or 0) + 0.5)
  local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
  local parts = {}
  if g > 0 then parts[#parts + 1] = g .. "g" end
  if s > 0 then parts[#parts + 1] = s .. "s" end
  if c > 0 or #parts == 0 then parts[#parts + 1] = c .. "c" end
  return table.concat(parts, " ")
end

-- Time left on an auction, from its seconds or Blizzard's rough band.
function ns.TimeLeft(seconds, band)
  if seconds then
    if seconds >= 3600 then return math.floor(seconds / 3600) .. "h" end
    return math.max(1, math.floor(seconds / 60)) .. "m"
  end
  return ({ [0] = "< 30m", "< 2h", "< 12h", "> 12h" })[band or -1] or ""
end
