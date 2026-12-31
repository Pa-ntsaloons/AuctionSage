-- The Sage Buy tab, laid out like Blizzard's Buy tab: its categories on the
-- left, search box, Filter and Search on top. Below the categories: Browse,
-- Lists, Vendor profit and Disenchant. Picking an item opens its page in
-- place of the list, which they all share; Back returns to the list.
local _, ns = ...
local AS = AuctionSageLib
local W, Q, L, B, D, F = ns.W, ns.Query, ns.Lists, ns.Buy, ns.Disenchant, ns.Flips

local DEAL_PCT = 80

local panel, modes, searchTab, listTab, flipTabs, buy, confirm, dialog = nil, {}, nil, nil, {}, nil, nil, nil
local results, shown = {}, {}  -- search results, and those passing the filters
local sel                      -- what the item page shows
local entryState = {}          -- price checks of list entries, by list key
local pricing                  -- the price check of a whole list in progress

local function status(text) if panel then panel.status:SetText(text or "") end end

local function gray(text) return "|cff999999" .. text .. "|r" end

--------------------------------------------------------------------------------
-- Searching
--------------------------------------------------------------------------------

local CLASSES = { 2, 4, 1, 0, 7, 9, 5, 6, 11, 3, 8, 15, 12 }
ns.CLASSES = CLASSES
local classInfo = C_Item and C_Item.GetItemClassInfo or GetItemClassInfo
function ns.ClassName(id) return classInfo and classInfo(id) end
local subInfo = C_Item and C_Item.GetItemSubClassInfo or GetItemSubClassInfo
local QUALITY_FILTER = { [0] = "PoorQuality", "CommonQuality", "UncommonQuality", "RareQuality", "EpicQuality", "LegendaryQuality", "ArtifactQuality" }
local QUALITY_NAME = { [0] = "Poor", "Common", "Uncommon", "Rare", "Epic", "Legendary" }

local function subclasses(class)
  local f = C_AuctionHouse.GetAuctionItemSubClasses
  return f and f(class) or {}
end

-- Auctionator names categories "Class" or "Class/Subclass".
local function categoryIDs(category)
  if not category or not classInfo then return nil end
  local className, subName = category:match("^([^/]+)/?(.*)$")
  for _, id in ipairs(CLASSES) do
    if classInfo(id) == className then
      for _, sub in ipairs(subclasses(id)) do
        if subName ~= "" and subInfo and subInfo(id, sub) == subName then return id, sub end
      end
      return id
    end
  end
end

-- Blizzard's own categories: { name, filters, subCategories }, up to three
-- levels. Made from the item classes if the client has no such list.
local ownCategories
local function categories()
  if type(AuctionCategories) == "table" and #AuctionCategories > 0 then return AuctionCategories end
  if not ownCategories then
    ownCategories = {}
    for _, id in ipairs(classInfo and CLASSES or {}) do
      local c = { name = classInfo(id), filters = { { classID = id } }, subCategories = {} }
      for _, sub in ipairs(subclasses(id)) do
        local name = subInfo and subInfo(id, sub)
        if name then table.insert(c.subCategories, { name = name, filters = { { classID = id, subClassID = sub } } }) end
      end
      if c.name then table.insert(ownCategories, c) end
    end
  end
  return ownCategories
end

-- path: the names down to a category, like { "Armor", "Plate" }.
local function categoryAt(path)
  local list, found = categories(), nil
  for _, name in ipairs(path or {}) do
    found = nil
    for _, c in ipairs(list or {}) do if c.name == name then found = c; break end end
    if not found then return nil end
    list = found.subCategories
  end
  return found
end

local instant = C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant
local function inCategory(itemID, category)
  local class, sub = select(6, instant(itemID))
  local slot
  for _, x in ipairs(category.filters or {}) do
    if x.classID == class and (x.subClassID == nil or x.subClassID == sub) then
      if x.inventoryType == nil then return true end
      slot = slot or C_Item.GetItemInventoryTypeByID and C_Item.GetItemInventoryTypeByID(itemID)
      if slot == x.inventoryType then return true end
    end
  end
  return false
end

-- f: { text, quality (minimum), hide (rarities left out), usable, path, class, sub, minLevel, maxLevel }
local function makeQuery(f)
  local FL, filters = Enum and Enum.AuctionHouseFilter, {}
  local hide = f.hide or {}
  if FL and (f.quality or next(hide)) then
    for q = f.quality or 0, 6 do
      local v = FL[QUALITY_FILTER[q]]
      if v and not hide[q] then filters[#filters + 1] = v end
    end
  end
  local category = categoryAt(f.path)
  if FL and f.usable and FL.UsableOnly then filters[#filters + 1] = FL.UsableOnly end
  local SO = Enum and Enum.AuctionHouseSortOrder
  return {
    searchString = f.text or "",
    sorts = { { sortOrder = SO and SO.Price or 0, reverseSort = false }, { sortOrder = SO and SO.Name or 1, reverseSort = false } },
    minLevel = f.minLevel or 0, maxLevel = f.maxLevel or 0,
    filters = filters,
    itemClassFilters = category and category.filters or f.class and { { classID = f.class, subClassID = f.sub or nil } } or {},
  }
end

-- nil while market values are turned off, unless always.
local function marketOf(itemID, always)
  if not (always or ns.ShowsMarket()) then return nil end
  local p = AS.GetPrice(itemID)
  return p and p.market
end

-- A share of market value in its color: light blue at 1%, green at half,
-- white at 100%, orange, then red from 150%, blended in between.
local SHARES = { { 1, 90, 200, 255 }, { 50, 64, 255, 64 }, { 100, 255, 255, 255 }, { 125, 255, 180, 60 }, { 150, 255, 64, 64 } }

function ns.ShareText(percent)
  local low, high = SHARES[1], SHARES[1]
  for _, x in ipairs(SHARES) do
    high = x
    if percent <= x[1] then break end
    low = x
  end
  local t = high[1] > low[1] and math.max(0, (percent - low[1]) / (high[1] - low[1])) or 0
  local function mix(i) return math.floor(low[i] + (high[i] - low[i]) * t + 0.5) end
  return ("|cff%02x%02x%02x%d%%|r"):format(mix(2), mix(3), mix(4), math.floor(percent + 0.5))
end

local function nameOf(key)
  local info = Q.KeyInfo(key)
  return info and info.itemName
end

-- The filters the auction house can't apply itself.
-- f: { exact, text, minItemLevel, maxItemLevel, maxPrice, minPrice, deals, dealPct }
function ns.Passes(r, f)
  local ilvl = r.key.itemLevel or 0
  if f.minItemLevel and ilvl < f.minItemLevel then return false end
  if f.maxItemLevel and ilvl > f.maxItemLevel then return false end
  if f.maxPrice and r.min > f.maxPrice then return false end
  if f.minPrice and r.min < f.minPrice then return false end
  if f.deals and ns.ShowsMarket() then
    local market = marketOf(r.itemID)
    if not market or r.min > market * (f.dealPct or DEAL_PCT) / 100 then return false end
  end
  if f.exact and f.text and f.text ~= "" then
    local name = nameOf(r.key)
    if name and name:lower() ~= f.text:lower() then return false end
  end
  return true
end

-- The same for Vendor profit and Disenchant, whose items come from a scan.
-- f: { hide, path, minLevel, maxLevel, minPrice, maxPrice }
function ns.FlipPasses(r, f)
  if f.maxPrice and r.min > f.maxPrice then return false end
  if f.minPrice and r.min < f.minPrice then return false end
  local category = categoryAt(f.path)
  if category and not inCategory(r.itemID, category) then return false end
  local quality, lvl = ns.ItemFacts(r.itemID)
  if not quality then return true end
  if f.hide and f.hide[quality] then return false end
  if f.minLevel and lvl < f.minLevel then return false end
  if f.maxLevel and lvl > f.maxLevel then return false end
  return true
end

local function toResult(b)
  return { key = b.itemKey, itemID = b.itemKey.itemID, qty = b.totalQuantity or 0, min = b.minPrice or 0, own = b.containsOwnerItem }
end

local function refreshResults(keepOffset)
  if not searchTab then return end
  shown = {}
  for _, r in ipairs(results) do
    if ns.Passes(r, ns.db.search) then shown[#shown + 1] = r end
  end
  -- Bags get a table with a Slots column.
  local bags = false
  for _, r in ipairs(shown) do if ns.IsBag(r.itemID) then bags = true; break end end
  local use = bags and searchTab.bagTable or searchTab.plainTable
  if searchTab.table ~= use then
    use.selected = searchTab.table.selected
    searchTab.table:Hide()
    searchTab.table = use
    use:Show()
  end
  use:SetItems(shown, keepOffset)
end

--------------------------------------------------------------------------------
-- The item page
--------------------------------------------------------------------------------

local function wanted() return W.Number(buy.qty) or 1 end

local drawBuy, loadListings, drawList, checkNext

-- Back to the list. False while a purchase is open: that comes first.
local function closeItem()
  if B.Pending() then status("Finish or cancel the purchase first."); return false end
  sel = nil
  drawBuy()
  -- Go on checking the prices of what was found, if that's what's showing.
  C_Timer.After(0, function() if checkNext and flipTabs[ns.db.mode] then checkNext(flipTabs[ns.db.mode]) end end)
  return true
end

-- target: { key, itemID, qty, listKey, entry, listName, below, belowWhat, kind, cap }
-- below: worth this much each some other way (vendor, disenchant); the
-- quantity is then set to what's listed for less, as far as the settings for that
-- kind of search (vendor, disenchant) go.
local function choose(target)
  if B.Pending() then return status("Finish or cancel the purchase first.") end
  sel = target
  sel.autoQty = target.below ~= nil
  buy.qty:SetText(tostring(target.qty or 1))
  for _, t in ipairs({ searchTab, listTab, flipTabs.vendor, flipTabs.disenchant }) do
    if t then
      t.table.selected = nil
      for _, item in ipairs(t.table.items) do
        if item == target.row or item == target.entry then t.table.selected = item end
      end
      t.table:Draw()
    end
  end
  loadListings()
end

-- What an item may cost at most to make the "Least profit each" of its
-- search, for Disenchant with the chance asked for.
local function mostToPay(s) return (s.cap or s.below) - math.max(1, ns.db["flipMin_" .. s.kind] or 1) end

-- Units listed for up to `limit` each, not counting yours. similar: only
-- those up to this many percent over the cheapest.
local function unitsUpTo(rows, limit, similar)
  local n, most = 0, nil
  for _, r in ipairs(rows) do -- cheapest first
    local free = r.qty - r.own
    if free > 0 and r.unit <= limit then
      most = most or similar and r.unit * (100 + similar) / 100
      if not most or r.unit <= most then n = n + free end
    end
  end
  return n
end

-- A Vendor profit or Disenchant row comes from the last scan. Once the live
-- price is known the row shows that, or that the profit is gone. A row whose
-- profit is gone keeps its old numbers for sorting, so it stays put.
local function updateFlipRow(s)
  local r, now = s.row, nil
  if not (r and s.below) then return end
  for _, x in ipairs(s.rows) do
    if x.qty > x.own and (not now or x.unit < now) then now = x.unit end
  end
  F.SetLive(r.itemID, now)
  r.checked = true
  r.seen = r.seen or r.min
  r.now, r.gone = now, not now or now > mostToPay(s)
  if not r.gone then r.min, r.profit = now, s.below - now end
  for _, t in pairs(flipTabs) do t.table:Draw() end
end

-- What Find shows comes from the scan, and good deals go fast: look up the
-- live price of each row, from the top. Waits while an item's page is open.
local LIVE_ROWS = 50

function checkNext(t)
  if t.checking or not ns.isOpen or sel or not t.list:IsVisible() then return end
  local total, done, left, row = 0, 0, 0, nil
  for i, r in ipairs(t.table.items) do
    if i > LIVE_ROWS then break end
    total = total + 1
    if r.checked then done = done + 1 else row = row or r end
    if r.checked and not r.gone then left = left + 1 end
  end
  if not row then
    if t.toldChecked == false then
      t.toldChecked = true
      status(("Live prices checked: %d of %d still make the profit you asked for."):format(left, total) .. (t.missing or ""))
    end
    return
  end
  t.toldChecked = false
  status(gray(("Checking live prices: %d of %d"):format(done + 1, total)))
  local key = Q.KeyFor(row.itemID)
  local info = Q.KeyInfo(key)
  if not info then row.checked = true; return checkNext(t) end
  local mine = {}
  t.checking = mine
  Q.Listings(key, info.isCommodity, 1, function(rows, err)
    if t.checking ~= mine then return end
    t.checking = nil
    if err == Q.CANCELLED then return end -- something you clicked goes first
    row.checked = true
    if rows then updateFlipRow({ row = row, rows = rows, below = row.worth, cap = row.cap, kind = t.kind }) end
    checkNext(t)
  end)
end

-- Every listing of an item: those with a buyout, then those that only take bids.
local function allRows(rows)
  local out = {}
  for _, r in ipairs(rows or {}) do out[#out + 1] = r end
  for _, r in ipairs(rows and rows.bidOnly or {}) do out[#out + 1] = r end
  return out
end

local function bidText(p)
  return ("You bid %s on %s. If someone bids more, your money comes back by mail."):format(ns.Money(p.total), ns.ItemInfo(p.itemID) or "it")
end

function loadListings()
  local s = sel
  if not s then return drawBuy() end
  s.rows, s.err = nil, nil
  local info = Q.KeyInfo(s.key)
  s.info = info
  if not info then s.waitInfo = true; return drawBuy() end
  s.waitInfo, s.loading = false, true
  drawBuy()
  -- Checking a profit reads every listing under the value; buying reads enough.
  -- Of gear, all: the ones that only take bids can be anywhere.
  local need = (s.below or not info.isCommodity) and math.huge or wanted()
  Q.Listings(s.key, info.isCommodity, need, function(rows, err, full)
    if sel ~= s then return end
    s.loading, s.rows, s.err, s.full = false, rows, err ~= Q.CANCELLED and err or nil, full
    if rows then updateFlipRow(s) end
    if rows and s.autoQty then
      s.autoQty = false
      buy.qty:SetText(tostring(math.max(1, unitsUpTo(rows, mostToPay(s), ns.SimilarPercent(s.kind)))))
    end
    if s.verify then -- an item buyout we couldn't confirm: one fewer means bought
      local p, gone = s.verify, true
      s.verify = nil
      for _, r in ipairs(rows or {}) do if r.auctionID == p.auctionID and r.qty >= p.listed then gone = false end end
      if rows and gone then ns.Fire("Bought", p) elseif rows then status("It's still listed, so it wasn't bought.") end
    end
    if s.verifyBid and rows then -- a bid we couldn't confirm: is it ours now?
      local p, text = s.verifyBid, "That auction is gone."
      for _, r in ipairs(allRows(rows)) do
        if r.auctionID == p.auctionID then text = r.mine and bidText(p) or "Your bid didn't go through." end
      end
      status(text)
    end
    s.verifyBid = nil
    drawBuy()
  end)
end

-- The listings to buy from: from the one clicked on up, or all of them.
local function rowsFrom(s)
  for i, r in ipairs(s.from and s.rows or {}) do
    if r.auctionID == s.from then return { unpack(s.rows, i) }, i > 1 end
  end
  return s.rows, false
end

-- The listing that only takes bids, if you clicked one or there's nothing else.
local function bidOnlyFrom(s)
  local list = s.rows and s.rows.bidOnly or {}
  for _, r in ipairs(list) do if r.auctionID == s.from then return r end end
  if s.rows and Q.Available(s.rows) == 0 then
    for _, r in ipairs(list) do if r.own == 0 then return r end end
  end
end

-- Who sells the listings you'd buy, or nil if the game doesn't say.
local MAX_NAMES = 5
function ns.SellerNames(picks)
  local names, seen, more = {}, {}, false
  for _, r in ipairs(picks) do
    local owners = r.owners or {}
    if (r.nOwners or 0) > #owners then more = true end
    for _, name in ipairs(owners) do
      if name ~= "" and name ~= "player" and not seen[name] then -- "player" is you
        seen[name] = true
        if #names < MAX_NAMES then names[#names + 1] = name else more = true end
      end
    end
  end
  if #names == 0 then return nil end
  return table.concat(names, ", ") .. (more and " and others" or ""), #names
end

-- A click on a listing. Things that stack can't be chosen: the game always
-- sells the cheapest first.
local function pickListing(r)
  local s = sel
  if not (s and s.info and s.rows) then return end
  if B.Pending() then return status("Finish or cancel the purchase first.") end
  if s.info.isCommodity then return status("The game always sells you the cheapest of these first. Change the quantity to buy more.") end
  if r.own > 0 then return status("That's your own auction.") end
  s.from = r.auctionID
  status("")
  drawBuy()
end

-- The bid row, for the auction that's marked (the first of them), and what to
-- know about it. The box starts at the least you can bid.
local function drawBid(s, r, note)
  local shows = s.info ~= nil and not s.info.isCommodity
  buy.bidLabel:SetShown(shows)
  buy.bid:SetShown(shows)
  buy.bidButton:SetShown(shows)
  buy.notes:SetPoint("TOPLEFT", buy.notesX, shows and -254 or -224)
  buy.bidButton:Disable()
  s.bidOn = nil
  local id = r and r.minBid and r.auctionID .. ":" .. r.minBid or ""
  if buy.bidFor ~= id then
    buy.bidFor = id
    buy.bid:SetCopper(r and r.minBid)
  end
  if not (shows and r) then return end
  if not r.unit then
    local who = ns.SellerNames({ r })
    if who then note("Seller: " .. who) end
    note("No buyout price: you can only bid on this one.")
  end
  if not r.minBid then return note(gray("The seller doesn't take bids on this one.")) end
  local left = ns.TimeLeft(r.seconds, r.band)
  left = left ~= "" and gray(", time left " .. left) or ""
  if r.mine then return note("|cff40ff40You have the highest bid|r" .. (r.bid and ": " .. ns.Money(r.bid) or "") .. left) end
  note((r.bid and r.bid > 0 and gray("Highest bid ") .. ns.Money(r.bid) or gray("No bids yet")) .. left)
  local amount = buy.bid:GetCopper()
  if not amount or amount < r.minBid then return note("|cffff8040Bid at least |r" .. ns.Money(r.minBid)) end
  if r.unit and amount >= r.unit then return note("|cffff8040That's the buyout price or more. Click Buy instead.|r") end
  s.bidOn = r
  buy.bidButton:SetEnabled(ns.isOpen and not ns.db.buyBlocked and not B.Pending())
end

function drawBuy()
  if not buy then return end
  local s = sel
  panel:ShowItem(s ~= nil)
  if not s then return end
  local info = s.info
  local name, quality, icon = info and info.itemName, info and info.quality, info and info.iconFileID
  buy.icon:SetTexture(icon or "Interface\\Icons\\INV_Misc_QuestionMark")
  buy.name:SetText(name or ("Item " .. s.itemID))
  buy.name:SetTextColor(ns.QualityColor(quality))
  buy.from:SetText(s.listName and gray("From list: " .. s.listName) or "")
  buy.find:SetEnabled(ns.isOpen)
  buy.refresh:SetEnabled(ns.isOpen and not s.loading)
  buy.buy:Disable()
  buy.buy:SetText(ns.db.buyBlocked and "Can't buy here" or "Buy")
  buy.unit:SetText(gray("-"))
  buy.total:SetText(gray("-"))

  local qty = wanted()
  local total, got, top, picks = 0, 0, 0, {}
  local rows, chosen = rowsFrom(s)
  local only = bidOnlyFrom(s)
  if rows and not only then total, got, top, picks = Q.Cost(rows, qty) end
  local avail = Q.Available(allRows(s.rows))
  s.total, s.got, s.picks, s.picked = total, got, picks, {}
  for _, r in ipairs(picks) do s.picked[r] = true end
  if only then s.picked[only] = true end
  buy.table:SetItems(allRows(s.rows), true)
  buy.available:SetText(s.rows and ("%d%s Available"):format(avail, s.full and "" or "+") or "")

  local notes = {}
  local function note(text) notes[#notes + 1] = text end
  if s.waitInfo then note(gray("Loading item..."))
  elseif s.loading then note(gray("Getting prices..."))
  elseif s.err then note(s.err)
  elseif s.rows and got == 0 and not only then note(#s.rows > 0 and "None for sale (except yours)" or "None for sale") end

  local market = marketOf(s.itemID)
  if got > 0 then
    local each = math.ceil(total / got)
    buy.unit:SetText(ns.Money(each) .. (market and market > 0 and "   " .. ns.ShareText(each / market * 100) .. gray(" of market") or ""))
    buy.total:SetText(ns.Money(total))
    local who, several = ns.SellerNames(picks)
    if who then note((several > 1 and "Sellers: " or "Seller: ") .. who) end
    if top > each then note(gray("Unit price is the average. The dearest costs ") .. ns.Money(top) .. gray(".")) end
    if got < qty then
      note((chosen and "|cffff8040Only %d for sale from this price up. The total is for those.|r"
        or s.full and "|cffff8040Only %d for sale. The total is for those.|r" or "|cffff8040The total is for %d. Reading more prices...|r"):format(got))
    end
    if not ns.db.buyBlocked then
      if not info.isCommodity and got > 1 then
        buy.buy:SetText(("Buy 1 of %d"):format(got))
        note("These are bought one at a time: click Buy once for each.")
      elseif got < qty then
        buy.buy:SetText(("Buy %d"):format(got))
      end
      buy.buy:SetEnabled(ns.isOpen and not B.Pending())
    end
    if s.row and s.row.gone and s.below then
      note((s.row.now and s.row.now < s.below and "|cffff8040Nothing left that makes the profit you asked for.|r" or "|cffff8040No profit left.|r")
        .. (" The cheapest was %s in your scan."):format(ns.Money(s.row.seen)))
    elseif s.below then
      local profit = got * s.below - total
      note(("%s: %s%s%s|r"):format(s.belowWhat or "Profit", profit > 0 and "|cff40ff40" or "|cffff4040", profit < 0 and "-" or "", ns.Money(math.abs(profit))))
      if s.kind == "disenchant" then
        local chance = D.Chance(s.itemID, top)
        note(("Chance of a profit on each: %s%d%%|r"):format(chance >= 100 and "|cff40ff40" or "|cffff8040", chance) .. (chance < 100 and " or better" or ""))
      end
      if top >= s.below and got > 1 then note("|cffff4040The dearest of these make no profit. Lower the quantity.|r") end
    end
  end
  drawBid(s, only or picks[1], note)
  if market then note(gray(("Market value %s each"):format(ns.Money(market)))) end
  note(gray(("%d in your bags"):format(ns.BagCount(s.itemID))))
  buy.notes:SetText(table.concat(notes, "\n"))
end

local function buyClicked()
  local s = sel
  if not (s and s.rows and s.got and s.got > 0) then return end
  if s.info.isCommodity then
    B.Commodity(s.itemID, s.got, s.total)
  else
    B.Item(s.itemID, s.picks[1])
  end
  drawBuy()
end

local function bidClicked()
  local s, amount = sel, buy.bid:GetCopper()
  if not (s and s.bidOn and amount) then return end
  B.Bid(s.itemID, s.bidOn, amount)
  drawBuy()
end

-- Shows the item in Blizzard's own Buy tab, to buy it there.
local function findInBuyTab()
  local name = sel and sel.info and sel.info.itemName
  if not name then return end
  ns.LeaveTabs(true)
  local ok = pcall(function()
    AuctionHouseFrame.SearchBar.SearchBox:SetText('"' .. name .. '"')
  end)
  local M = AuctionHouseFrameDisplayMode
  local inBuy = not (M and AuctionHouseFrame.GetDisplayMode) or AuctionHouseFrame:GetDisplayMode() == M.Buy
  if ok and inBuy then
    pcall(function() AuctionHouseFrame.SearchBar:StartSearch() end)
  else
    AS.Print("Click Buy, then Search, to find " .. name .. ".")
  end
end

local function ownLists()
  local out = {}
  for _, list in ipairs(L.All()) do if list.mine then out[#out + 1] = list end end
  return out
end

local function addToList(listKey)
  local s = sel
  local name = s and s.info and s.info.itemName
  if not name then return end
  local list = L.Get(listKey)
  if not (list and list.mine) then return end
  L.Put(list.mine, { text = name, exact = true, itemID = s.itemID, qty = wanted() })
  status(("%d %s on list %s."):format(wanted(), name, list.name))
  if drawList then drawList() end
end

--------------------------------------------------------------------------------
-- Lists
--------------------------------------------------------------------------------

local function currentList()
  local list = ns.db.list and L.Get(ns.db.list)
  if not list then
    list = L.All()[1]
    ns.db.list = list and list.key
  end
  return list
end

local function stateOf(listKey, entry)
  local all = entryState[listKey] or {}
  entryState[listKey] = all
  local st = all[entry]
  if not st then st = {}; all[entry] = st end
  return st
end

-- What buying the rest of a found item costs.
local function priceEntry(list, entry, key, done)
  local st = stateOf(list.key, entry)
  local function go(retry)
    local info = Q.KeyInfo(key)
    if not info and not retry then return C_Timer.After(1, function() go(true) end) end
    if not info then st.note = "try again"; drawList(); return done(true) end
    st.key, st.itemID = key, key.itemID
    local left = L.Left(list.key, entry)
    if left == 0 then st.note = nil; drawList(); return done(true) end
    Q.Listings(key, info.isCommodity, left or 1, function(rows, err)
      if err == Q.CANCELLED then st.note = nil; drawList(); return done(false) end
      if not rows then st.note = "error"; drawList(); return done(true) end
      local total, got = Q.Cost(rows, left or 1)
      st.note = got == 0 and "none for sale" or nil
      st.total, st.got = got > 0 and total or nil, got
      st.each = got > 0 and math.ceil(total / got) or nil
      drawList()
      done(true)
    end)
  end
  go(false)
end

-- Finds the item a list entry means, then what buying the rest costs.
local function resolve(list, entry, done)
  local st = stateOf(list.key, entry)
  st.note, st.total = "...", nil
  drawList()
  -- Lists from other addons name the item exactly: no search needed.
  if entry.itemID then return priceEntry(list, entry, Q.KeyFor(entry.itemID), done) end
  local class, sub = categoryIDs(entry.category)
  local f = { text = entry.text, quality = entry.quality, minLevel = entry.minLevel, maxLevel = entry.maxLevel, class = class, sub = sub }
  Q.Browse(makeQuery(f), function(found, err)
    if err == Q.CANCELLED then st.note = nil; drawList(); return done(false) end
    if not found then st.note = "error"; status(err); drawList(); return done(true) end
    local function pick(retry)
      local best, more, unnamed = nil, 0, false
      for _, b in ipairs(found) do
        local r = toResult(b)
        if ns.Passes(r, { minItemLevel = entry.minItemLevel, maxItemLevel = entry.maxItemLevel, maxPrice = entry.maxPrice, minPrice = entry.minPrice }) then
          local name = nameOf(r.key)
          if not name then unnamed = true end
          if not entry.exact or (name and name:lower() == entry.text:lower()) then
            if best then more = more + 1 end
            if not best or r.min < best.min then best = r end
          end
        end
      end
      -- Names load a moment after the results; give them one second.
      if not best and unnamed and not retry then return C_Timer.After(1, function() pick(true) end) end
      if not best then st.note = "not found"; drawList(); return done(true) end
      st.more = more
      priceEntry(list, entry, best.key, done)
    end
    pick(false)
  end)
end

local function priceAll()
  local list = currentList()
  if not list or #list.entries == 0 or not closeItem() then return end
  if not ns.isOpen then return status("Open the auction house first.") end
  local run, i = {}, 0
  pricing = run
  local function nextEntry(keepGoing)
    if pricing ~= run then return end
    if keepGoing == false then pricing = nil; return status("Stopped checking prices.") end
    i = i + 1
    local e = list.entries[i]
    if not e then
      pricing = nil
      drawList()
      return status("Prices checked. Click an item to buy it, right-click to take it off the list.")
    end
    status(("Checking %d of %d: %s"):format(i, #list.entries, L.Name(e)))
    resolve(list, e, nextEntry)
  end
  nextEntry()
end

local function selectEntry(list, entry)
  local st = stateOf(list.key, entry)
  local function go()
    if not st.key then closeItem(); return status(L.Name(entry) .. ": " .. (st.note or "not found")) end
    choose({ key = st.key, itemID = st.itemID, qty = L.Left(list.key, entry) or 1,
      listKey = list.key, entry = entry, listName = list.name })
  end
  if st.key then return go() end
  if not ns.isOpen then return status("Open the auction house first.") end
  pricing = nil
  resolve(list, entry, function(ok) if ok ~= false then go() end end)
end

-- After buying from a list, move on to the next thing still to buy.
local function nextOnList(list, after)
  -- In the order shown, from the one just bought on and round to the top.
  local order, at = list.entries, 0
  if listTab and listTab.table.listKey == list.key then order = listTab.table.items end
  for i, e in ipairs(order) do if e == after then at = i end end
  for n = 1, #order do
    local e = order[(at + n - 1) % #order + 1]
    if e ~= after and (L.Left(list.key, e) or 0) > 0 then return selectEntry(list, e) end
  end
  closeItem()
  status("Everything on " .. list.name .. " is bought.")
end

function drawList()
  if not listTab then return end
  local list = currentList()
  listTab.picker:SetText(list and (list.name .. (list.mine and "" or gray(" (Auctionator)"))) or gray("No lists yet"))
  local mine = list and list.mine ~= nil
  listTab.delete:SetEnabled(mine)
  listTab.export:SetEnabled(list ~= nil)
  listTab.set:SetEnabled(mine)
  listTab.check:SetEnabled(list ~= nil and #list.entries > 0)
  listTab.reset:SetEnabled(list ~= nil)
  if not list then
    listTab.table:SetItems({})
    listTab.total:SetText(gray("Make a list with New, or send one from Profession Sage."))
    return
  end
  listTab.table.listKey = list.key
  listTab.table:SetItems(list.entries, true)
  local sum, toBuy, missing, unchecked = 0, 0, 0, 0
  for _, e in ipairs(list.entries) do
    local left = L.Left(list.key, e)
    if left ~= 0 then
      local st = stateOf(list.key, e)
      toBuy = toBuy + 1
      if st.total then sum = sum + st.total
      elseif st.note then missing = missing + 1
      else unchecked = unchecked + 1 end
    end
  end
  local text
  if toBuy == 0 then text = "|cff40ff40Everything on this list is bought.|r"
  elseif unchecked == toBuy then text = ("%d to buy. Click Check prices for the total."):format(toBuy)
  else
    text = ("%d to buy, %s in all"):format(toBuy, ns.Money(sum))
    local notes = {}
    if missing > 0 then notes[#notes + 1] = missing .. " not for sale" end
    if unchecked > 0 then notes[#notes + 1] = unchecked .. " not checked" end
    if #notes > 0 then text = text .. gray(" (" .. table.concat(notes, ", ") .. ")") end
  end
  listTab.total:SetText(text)
end

--------------------------------------------------------------------------------
-- Dialogs
--------------------------------------------------------------------------------

local function skinnedFrame(name, w, h)
  local f = CreateFrame("Frame", name, UIParent, "BackdropTemplate")
  f:SetSize(w, h)
  f:SetFrameStrata("DIALOG")
  f:EnableMouse(true)
  f:SetClampedToScreen(true)
  W.Skin(f)
  f:Hide()
  if UISpecialFrames then table.insert(UISpecialFrames, name) end -- Escape closes it
  return f
end

local function buildConfirm()
  confirm = skinnedFrame("AuctionSageConfirm", 330, 200)
  confirm.title = W.Label(confirm, "", "GameFontNormal")
  confirm.title:SetPoint("TOP", 0, -14)
  confirm.title:SetWidth(300)
  confirm.title:SetJustifyH("CENTER")
  confirm.total = W.Label(confirm, "", "GameFontHighlightLarge")
  confirm.total:SetPoint("TOP", 0, -40)
  confirm.each = W.Label(confirm, "", "GameFontHighlightSmall")
  confirm.each:SetPoint("TOP", 0, -64)
  confirm.warn = W.Label(confirm, "", "GameFontHighlightSmall")
  confirm.warn:SetPoint("TOP", 0, -84)
  confirm.warn:SetWidth(300)
  confirm.warn:SetJustifyH("CENTER")
  confirm.money = W.Label(confirm, "", "GameFontDisableSmall")
  confirm.money:SetPoint("BOTTOM", 0, 42)
  confirm.ok = W.Button(confirm, "Buy", 110, function() B.Confirm() end)
  confirm.ok:SetPoint("BOTTOMRIGHT", confirm, "BOTTOM", -4, 12)
  confirm.cancel = W.Button(confirm, "Cancel", 110, function() confirm:Hide() end)
  confirm.cancel:SetPoint("BOTTOMLEFT", confirm, "BOTTOM", 4, 12)
  confirm:SetScript("OnHide", function()
    local p = B.Pending()
    if p and p.stage ~= "buying" then B.Cancel() end
  end)
end

ns.On("BuyConfirm", function(p)
  if not confirm then buildConfirm() end
  local name = ns.ItemInfo(p.itemID) or ("item " .. p.itemID)
  local bid = p.kind == "bid"
  confirm.title:SetText(bid and ("Bid on %s?"):format(name) or ("Buy %d × %s?"):format(p.qty, name))
  confirm.ok:SetText(bid and "Bid" or "Buy")
  confirm.total:SetText(ns.Money(p.total))
  local each = p.qty > 0 and math.ceil(p.total / p.qty) or p.total
  confirm.each:SetText(p.qty > 1 and (ns.Money(each) .. " each") or "")
  local warn = {}
  if bid then
    warn[1] = gray("You pay now. If someone bids more, your money comes back by mail.")
    if p.buyout then warn[2] = gray("Buying it outright costs ") .. ns.Money(p.buyout) .. gray(".") end
  end
  if p.expected and p.total > p.expected then
    warn[#warn + 1] = ("|cffff4040%s more than when you searched.|r"):format(ns.Money(p.total - p.expected))
  end
  local market = marketOf(p.itemID, true)
  if market and each > market * 1.5 then
    warn[#warn + 1] = ("|cffff8040That's %d%% of %s (%s).|r"):format(each / market * 100 + 0.5, ns.ShowsMarket() and "market value" or "the usual price when scanned", ns.Money(market))
  end
  if sel and sel.rows and p.kind == "commodity" and sel.itemID == p.itemID then
    local _, _, top = Q.Cost(sel.rows, p.qty)
    local low = sel.rows[1] and sel.rows[1].unit
    if low and top >= low * 1.5 then
      warn[#warn + 1] = ("|cffff8040Prices range from %s to %s each.|r"):format(ns.Money(low), ns.Money(top))
    end
  end
  if sel and sel.below and sel.itemID == p.itemID and each >= sel.below then
    warn[#warn + 1] = ("|cffff4040No profit: one gets you %s.|r"):format(ns.Money(sel.below))
  end
  confirm.warn:SetText(table.concat(warn, "\n"))
  local afford = p.total <= GetMoney()
  confirm.money:SetText((afford and "You have %s" or "|cffff4040You only have %s|r"):format(ns.Money(GetMoney())))
  confirm.ok:SetEnabled(afford)
  confirm:ClearAllPoints()
  confirm:SetPoint("CENTER", AuctionHouseFrame or UIParent, "CENTER")
  confirm:Show()
end)

ns.On("BuyDone", function(p, ok, msg)
  if confirm and confirm:IsShown() then confirm:Hide() end
  if p.kind == "bid" and ok ~= false then
    if ok then status(bidText(p)) end
    if sel and sel.itemID == p.itemID then
      sel.verifyBid = not ok and p or nil
      return loadListings()
    end
    if not ok then status("Couldn't tell if that went through. Check Blizzard's Auctions tab, under Bids.") end
    return
  end
  if ok == true then
    return ns.Fire("Bought", p)
  elseif ok == nil and p.kind == "item" and sel and sel.itemID == p.itemID then
    sel.verify = p
    loadListings()
    return
  elseif ok == nil then
    status("Couldn't tell if that went through. Check your mailbox.")
  elseif msg then
    status(msg)
  end
  if sel then loadListings() end
end)

ns.On("Bought", function(p)
  local name = ns.ItemInfo(p.itemID) or "items"
  status(("Bought %d %s for %s. It's in your mailbox."):format(p.qty, name, ns.Money(p.total)))
  local s = sel
  if s and s.entry and s.itemID == p.itemID then
    L.AddBought(s.listKey, s.entry, p.qty)
    local st = stateOf(s.listKey, s.entry)
    st.total, st.note = nil, nil
    drawList()
    local list = L.Get(s.listKey)
    if list and L.Left(s.listKey, s.entry) == 0 then return nextOnList(list, s.entry) end
    if list then buy.qty:SetText(tostring(L.Left(s.listKey, s.entry) or 1)) end
  elseif s and s.itemID == p.itemID and p.kind == "item" then
    buy.qty:SetText(tostring(math.max(1, wanted() - 1))) -- the ones still to buy
  end
  if s and s.below then s.autoQty = true end -- the next ones still under value
  if sel then loadListings() end
end)

ns.On("BuyBlocked", function()
  AS.Print("WoW Forever didn't let Auction Sage buy. Use Find in Buy tab: it searches for the item in Blizzard's Buy tab.")
  drawBuy()
end)

-- A box to type a name into, or to paste or copy a list.
local function buildDialog()
  dialog = skinnedFrame("AuctionSageText", 380, 240)
  dialog.title = W.Label(dialog, "", "GameFontNormal")
  dialog.title:SetPoint("TOPLEFT", 12, -12)
  dialog.title:SetPoint("TOPRIGHT", -12, -12)
  local scroll = CreateFrame("ScrollFrame", "AuctionSageTextScroll", dialog, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 14, -36)
  scroll:SetPoint("BOTTOMRIGHT", -32, 44)
  local box = CreateFrame("EditBox", nil, scroll)
  box:SetMultiLine(true)
  box:SetAutoFocus(false)
  box:SetFontObject("ChatFontSmall")
  box:SetWidth(320)
  box:SetScript("OnEscapePressed", function() dialog:Hide() end)
  scroll:SetScrollChild(box)
  dialog.box = box
  dialog.line = W.Edit(dialog, 340, function() dialog.ok:Click() end)
  dialog.line:SetPoint("TOPLEFT", 18, -40)
  dialog.ok = W.Button(dialog, "OK", 100, function()
    local text = dialog.single and W.Text(dialog.line) or dialog.box:GetText()
    dialog:Hide()
    if dialog.onOK then dialog.onOK(text) end
  end)
  dialog.ok:SetPoint("BOTTOMRIGHT", dialog, "BOTTOM", -4, 12)
  dialog.cancel = W.Button(dialog, "Close", 100, function() dialog:Hide() end)
  dialog.cancel:SetPoint("BOTTOMLEFT", dialog, "BOTTOM", 4, 12)
end

local function ask(title, text, single, onOK)
  if not dialog then buildDialog() end
  dialog.single, dialog.onOK = single, onOK
  dialog.title:SetText(title)
  dialog:SetHeight(single and 110 or 240)
  dialog.line:SetShown(single)
  dialog.box:GetParent():SetShown(not single)
  dialog.ok:SetShown(onOK ~= nil)
  dialog:ClearAllPoints()
  dialog:SetPoint("CENTER", AuctionHouseFrame or UIParent, "CENTER")
  dialog:Show()
  local box = single and dialog.line or dialog.box
  box:SetText(text or "")
  box:SetFocus()
  box:HighlightText()
end

--------------------------------------------------------------------------------
-- Search mode
--------------------------------------------------------------------------------

-- The Filter button and the menu under it, like Blizzard's, for Search, Vendor
-- profit and Disenchant. Choices are kept in f. o: { search (has the filters
-- only a search can use), from, to (rarities), onEnter (Enter in a box),
-- onChange (a filter for what's already found), onLater (one the auction house
-- applies at the next search) }.
local MENU_W = 190

local function filterMenu(t, f, o)
  -- As saved by early versions: a lowest rarity, or a single one.
  if f.quality then
    f.hide = {}
    for q = 0, 5 do if q < f.quality or (f.onlyQuality and q > f.quality) then f.hide[q] = true end end
  end
  f.quality, f.onlyQuality, f.class, f.sub = nil, nil, nil, nil

  local m = CreateFrame("Frame", nil, t.top, "BackdropTemplate")
  local shows, y = {}, -10
  m:SetFrameStrata("DIALOG")
  m:EnableMouse(true)
  W.Skin(m)
  m:Hide()
  local button = W.Picker(t.top, 92, function() return {} end)
  button:SetScript("OnClick", function() m:SetShown(not m:IsShown()) end)
  m:SetPoint("TOPLEFT", button, "BOTTOMLEFT", 0, -2)
  -- A click anywhere else closes it.
  pcall(m.RegisterEvent, m, "GLOBAL_MOUSE_DOWN")
  m:SetScript("OnEvent", function()
    if m:IsShown() and not m:IsMouseOver() and not button:IsMouseOver() then m:Hide() end
  end)

  local function count()
    local n = 0
    for _, on in ipairs({ f.minLevel or f.maxLevel or false, f.minItemLevel or f.maxItemLevel or false, f.minPrice or f.maxPrice or false,
      f.exact or false, f.usable or false, o.search and f.deals and ns.ShowsMarket() or false, f.hide and next(f.hide) ~= nil or false }) do
      if on then n = n + 1 end
    end
    button:SetText(n > 0 and ("Filter (%d)"):format(n) or "Filter")
  end
  local function changed() count(); o.onChange() end
  local function later() count(); (o.onLater or o.onChange)() end

  local function put(control, x, h)
    control:SetPoint("TOPLEFT", x, y)
    y = y - h
  end
  local function head(text) put(W.Label(m, text, "GameFontNormal"), 12, 17) end
  -- Two numbers, lowest and highest, kept in f[lowKey] and f[highKey].
  local function range(title, tip, lowKey, highKey, apply)
    head(title)
    for i, key in ipairs({ lowKey, highKey }) do
      local e = W.Edit(m, 36, o.onEnter)
      e:SetPoint("TOPLEFT", i == 1 and 18 or 72, y)
      e:SetNumeric(true)
      e:SetScript("OnTextChanged", function(_, user)
        if not user then return end
        f[key] = W.Number(e)
        apply()
      end)
      W.Tip(e, tip)
      shows[#shows + 1] = function() e:SetText(f[key] or "") end
    end
    local dash = W.Label(m, "-")
    dash:SetPoint("TOPLEFT", 60, y - 5)
    y = y - 26
  end
  local function check(text, key, apply)
    local c = W.Check(m, text, function(on) f[key] = on or nil; apply() end)
    put(c, 10, 21)
    shows[#shows + 1] = function() c:SetChecked(f[key]) end
    return c
  end

  range("Level Range", "Required level, lowest and highest.", "minLevel", "maxLevel", later)
  if o.search then range("Item Level", "Item level, lowest and highest.", "minItemLevel", "maxItemLevel", changed) end
  head("Price Each")
  for _, x in ipairs({ { "minPrice", "Leave out anything cheaper than this for one.", "at least" },
    { "maxPrice", "Leave out anything that costs more than this for one.", "at most" } }) do
    local key, e = x[1], nil
    e = W.MoneyEdit(m, o.onEnter, function() f[key] = e:GetCopper(); changed() end)
    e:Tip(x[2])
    local l = W.Label(m, x[3])
    l:SetPoint("TOPLEFT", 14, y - 5)
    put(e, 58, 23)
    shows[#shows + 1] = function() e:SetCopper(f[key]) end
  end
  y = y - 3
  if o.search then
    check("Exact Name Only", "exact", changed)
    check("Usable Only", "usable", later)
    local deals = check("Deals, under", "deals", changed)
    W.Tip(deals, "Only show items whose lowest price is under this share of the market value from your scans or shared prices. Needs market values turned on in the settings.")
    local pct = W.Edit(m, 24, o.onEnter)
    pct:SetPoint("LEFT", deals.label, "RIGHT", 8, 0)
    pct:SetNumeric(true)
    pct:SetScript("OnTextChanged", function(_, user)
      if not user then return end
      f.dealPct = W.Number(pct)
      changed()
    end)
    W.Label(m, "%"):SetPoint("LEFT", pct, "RIGHT", 2, 0)
    shows[#shows + 1] = function()
      pct:SetText(tostring(f.dealPct or DEAL_PCT))
      local on = ns.ShowsMarket() -- it goes by market value
      deals:SetEnabled(on)
      pct:SetEnabled(on)
      deals.label:SetTextColor(on and 1 or 0.5, on and 1 or 0.5, on and 1 or 0.5)
    end
    y = y - 5
  end
  head("Rarity")
  for q = o.from, o.to do
    local color = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
    local c = W.Check(m, (color and color.hex or "|cffffffff") .. QUALITY_NAME[q] .. "|r", function(on)
      f.hide = f.hide or {}
      f.hide[q] = not on or nil
      later()
    end)
    c.rarity = q
    put(c, 10, 21)
    shows[#shows + 1] = function() c:SetChecked(not (f.hide and f.hide[q])) end
  end
  y = y - 5
  put(W.Button(m, "Clear filters", MENU_W - 24, function()
    for _, k in ipairs({ "minLevel", "maxLevel", "minItemLevel", "maxItemLevel", "minPrice", "maxPrice", "exact", "usable", "deals", "dealPct", "hide" }) do f[k] = nil end
    m:Refresh()
    changed()
  end), 12, 30)
  m:SetSize(MENU_W, -y)

  function m:Refresh()
    for _, show in ipairs(shows) do show() end
    count()
  end
  m:Refresh()
  t.filterMenu = m
  return button
end

local function emptyText()
  local t = searchTab
  t.empty:SetText(#shown > 0 and "" or t.searched and "No items found."
    or "Tip: Pick a category or type a name, then click Search. Click an item to see its price and buy it.")
end

local function showFound()
  emptyText()
  if not searchTab.searched then return end
  local hidden = #results - #shown
  status(("%d found"):format(#shown) .. (hidden > 0 and gray((" (%d more hidden by your filters)"):format(hidden)) or ""))
end

local function refilter()
  refreshResults()
  showFound()
end

local function runSearch()
  if not closeItem() then return end
  ns.db.search.text = W.Text(searchTab.name)
  searchTab.filterMenu:Hide()
  if not ns.isOpen then return status("Open the auction house first.") end
  pricing = nil
  status("Searching...")
  Q.Browse(makeQuery(ns.db.search), function(found, err)
    if not found then return status(err ~= Q.CANCELLED and err or "") end
    results = {}
    for _, b in ipairs(found) do results[#results + 1] = toResult(b) end
    searchTab.searched = true
    refilter()
  end)
end

-- What a list says while it's empty, in the middle like Blizzard's tip.
local function emptyLabel(t)
  local l = W.Label(t.list, "", "GameFontNormal")
  l:SetPoint("TOPLEFT", 50, -64)
  l:SetPoint("TOPRIGHT", -50, -64)
  l:SetJustifyH("CENTER")
  return l
end

-- A mode's own parts: t.top (the bar beside the portrait) and t.list. t
-- itself holds its widgets.

local function buildSearch(t)
  searchTab = t
  local f = ns.db.search

  t.name = W.Edit(t.top, 290, runSearch, "SearchBoxTemplate")
  t.name.takesItems = true
  t.name:SetPoint("LEFT", 92, 0)
  W.Tip(t.name, "Part of an item's name. Shift-click an item to fill it in.")
  t.go = W.Button(t.top, "Search", 128, runSearch)
  t.go:SetPoint("RIGHT", 0, 0)
  t.filter = filterMenu(t, f, { search = true, from = 0, to = 5, onEnter = runSearch, onChange = refilter,
    onLater = function() status(gray("Click Search to use that filter.")) end })
  t.filter:SetPoint("RIGHT", t.go, "LEFT", -8, 0)
  t.empty = emptyLabel(t)

  local function resultTable(bags, sortName, default)
    local columns = {
      { title = "Name", at = 2, width = 0, icon = true, key = "name", value = function(r) return nameOf(r.key) end },
      { title = "Available", at = 5, width = 74, justify = "RIGHT", key = "qty", desc = true, value = function(r) return r.qty end },
      { title = "Price", at = 1, width = 104, justify = "RIGHT", money = true, key = "price", value = function(r) return r.min end },
      { title = "Market", at = 4, width = 62, hidden = function() return not ns.ShowsMarket() end, justify = "RIGHT", key = "pct", value = function(r)
        local market = marketOf(r.itemID)
        return market and market > 0 and r.min / market or nil
      end },
    }
    if bags then
      columns[5] = { title = "Slots", at = 3, width = 48, justify = "RIGHT", key = "slots", desc = true, value = function(r) return ns.BagSlots(r.key) end }
    end
    local made = W.Table(t.list, t.list.size, columns, function(row, r)
      local info = Q.KeyInfo(r.key)
      row.icon:SetTexture(info and info.iconFileID or ns.Icon(r.itemID))
      row.cells[1]:SetText((info and info.itemName or gray("loading...")) .. (r.key.itemLevel and r.key.itemLevel > 0 and info and not info.isCommodity and gray(" " .. r.key.itemLevel) or ""))
      row.cells[1]:SetTextColor(ns.QualityColor(info and info.quality))
      row.cells[2]:SetText(r.qty)
      row:Money(3, r.min)
      local market = marketOf(r.itemID)
      if market then
        row.cells[4]:SetText(ns.ShareText(r.min / market * 100))
      else
        row.cells[4]:SetText(gray("-"))
      end
      if bags then row.cells[5]:SetText(ns.BagSlots(r.key) or gray("-")) end
    end, function(r)
      choose({ key = r.key, itemID = r.itemID, qty = 1, row = r })
    end, sortName, default)
    made:SetPoint("TOPLEFT", 0, 0)
    return made
  end
  t.plainTable = resultTable(false, "search", { key = "price" })
  t.bagTable = resultTable(true, "searchBags", { key = "slots", desc = true })
  t.bagTable:Hide()
  t.table = t.plainTable

  t.name:SetText(f.text or "")
  emptyText()
end

--------------------------------------------------------------------------------
-- Lists mode
--------------------------------------------------------------------------------

local deleteArmed

local function buildLists(t)
  listTab = t

  t.picker = W.Picker(t.top, 200, function()
    local out = {}
    for _, list in ipairs(L.All()) do
      out[#out + 1] = { text = list.name .. (list.mine and "" or gray(" (Auctionator)")), value = list.key }
    end
    return out
  end, function(key)
    if not closeItem() then return end
    ns.db.list = key
    pricing = nil
    drawList()
  end)
  t.picker:SetPoint("LEFT", 2, 0)

  t.new = W.Button(t.top, "New", 58, function()
    ask("Name the new list", "", true, function(name)
      local list, err = L.Create(name)
      if not list then return status(err) end
      if not closeItem() then return end
      ns.db.list = "cw:" .. list.name
      drawList()
    end)
  end)
  t.new:SetPoint("LEFT", t.picker, "RIGHT", 4, 0)
  t.delete = W.Button(t.top, "Delete", 58, function(self)
    local list = currentList()
    if not (list and list.mine) or not closeItem() then return end
    if deleteArmed ~= list.key then
      deleteArmed = list.key
      self:SetText("Sure?")
      C_Timer.After(3, function() deleteArmed = nil; self:SetText("Delete") end)
      return
    end
    deleteArmed = nil
    self:SetText("Delete")
    L.Delete(list.name)
    ns.db.list = nil
    drawList()
  end)
  t.delete:SetPoint("LEFT", t.new, "RIGHT", 2, 0)
  W.Tip(t.delete, "Delete this list. Lists from Auctionator are deleted in Auctionator.")
  t.import = W.Button(t.top, "Import", 58, function()
    ask("Paste lists exported from Auctionator or Auction Sage", "", false, function(text)
      local done = L.Import(text)
      if #done == 0 then return status("Nothing to import. Lists look like Name^item^item.") end
      if not closeItem() then return end
      ns.db.list = "cw:" .. done[1]
      status("Imported " .. table.concat(done, ", ") .. ".")
      drawList()
    end)
  end)
  t.import:SetPoint("LEFT", t.delete, "RIGHT", 2, 0)
  t.export = W.Button(t.top, "Export", 58, function()
    local list = currentList()
    if list then ask("Copy this into Auctionator's or Auction Sage's Import", L.Export(list), false) end
  end)
  t.export:SetPoint("LEFT", t.import, "RIGHT", 2, 0)

  local add = W.Label(t.list, "Add to this list")
  add:SetPoint("BOTTOMLEFT", 8, 33)
  t.item = W.Edit(t.list, 150, function() t.set:Click() end)
  t.item.takesItems = true
  t.item:SetPoint("LEFT", add, "RIGHT", 12, 0)
  W.Tip(t.item, "The exact item name. Shift-click an item to fill it in.")
  local many = W.Label(t.list, "How many")
  many:SetPoint("LEFT", t.item, "RIGHT", 8, 0)
  t.qty = W.Edit(t.list, 34, function() t.set:Click() end)
  t.qty:SetPoint("LEFT", many, "RIGHT", 10, 0)
  W.Tip(t.qty, "How many you want.")
  t.set = W.Button(t.list, "Add", 46, function()
    local list = currentList()
    if not (list and list.mine) then return end
    local entry, err = L.Put(list.mine, { text = W.Text(t.item), exact = true, qty = W.Number(t.qty) })
    if not entry then return status(err) end
    t.item:SetText(""); t.qty:SetText("")
    drawList()
  end)
  t.set:SetPoint("LEFT", t.qty, "RIGHT", 6, 0)
  W.Tip(t.set, "Add the item, or change how many if it's already on the list.")
  t.check = W.Button(t.top, "Check prices", 110, priceAll)
  t.check:SetPoint("RIGHT", 0, 0)
  W.Tip(t.check, "Look up what everything left on the list costs.")

  t.table = W.Table(t.list, { width = t.list.size.width, height = t.list.size.height - 54 }, {
    { title = "Name", width = 0, icon = true, key = "name", value = function(e) return L.Name(e) end },
    { title = "Want", width = 42, justify = "RIGHT", key = "want", desc = true, value = function(e) return e.qty end },
    { title = "Left", width = 42, justify = "RIGHT", key = "left", desc = true, value = function(e) return L.Left(t.table.listKey, e) end },
    { title = "Each", width = 92, justify = "RIGHT", money = true, key = "each", value = function(e) return stateOf(t.table.listKey, e).each end },
    { title = "Cost", width = 98, justify = "RIGHT", money = true, key = "cost", desc = true, value = function(e) return stateOf(t.table.listKey, e).total end },
  }, function(row, e)
    local listKey = t.table.listKey
    local st = stateOf(listKey, e)
    local left = L.Left(listKey, e)
    local name = L.Name(e) .. (e.exact and "" or gray(" (search)"))
    if st.more and st.more > 0 then name = name .. gray((" +%d"):format(st.more)) end
    row.icon:SetTexture(ns.Icon(st.itemID or e.itemID))
    row.cells[1]:SetText(name)
    local _, quality = ns.ItemInfo(st.itemID or e.itemID)
    row.cells[1]:SetTextColor(ns.QualityColor(quality))
    row.cells[2]:SetText(e.qty or gray("any"))
    row.cells[3]:SetText(left == 0 and "|cff40ff40done|r" or left or "")
    row:Money(4, st.each)
    -- Orange: fewer for sale than you need, so this is the cost of those.
    local short = st.total and left and st.got and st.got < left
    if short then row.cells[3]:SetText("|cffff8040" .. st.got .. "/" .. left .. "|r") end
    row:Money(5, not st.note and st.total or nil, short and "|cffff8040" or nil, st.note and gray(st.note))
    row.itemID = st.itemID or e.itemID -- for the tooltip
  end, function(e, button)
    local list = currentList()
    if not list then return end
    if button == "RightButton" then
      if not list.mine then return status("Change Auctionator's lists in Auctionator.") end
      for i, x in ipairs(list.mine.items) do
        if x == e then L.Remove(list.mine, i); break end
      end
      return drawList()
    end
    selectEntry(list, e)
  end, "lists")
  t.table:SetPoint("TOPLEFT", 0, 0)

  t.total = W.Label(t.list, "")
  t.total:SetPoint("BOTTOMLEFT", 8, 6)
  t.total:SetPoint("BOTTOMRIGHT", -80, 6)
  t.reset = W.Button(t.list, "Reset", 70, function()
    local list = currentList()
    if not list then return end
    L.ResetProgress(list.key)
    entryState[list.key] = nil
    drawList()
  end)
  t.reset:SetPoint("BOTTOMRIGHT", -2, 1)
  W.Tip(t.reset, "Forget what you've bought from this list, to buy it all again.")
end

--------------------------------------------------------------------------------
-- Vendor profit and Disenchant modes
--------------------------------------------------------------------------------

local FLIPS = {
  vendor = {
    intro = "Finds items that sell to a vendor for more than their price in your last scan. Click Find to start.",
    rarity = { 0, 5 },
    worthTitle = "Vendor pays", profit = "Profit if sold to a vendor",
  },
  disenchant = {
    intro = "Finds gear whose disenchanting materials sell for more than its price in your last scan, after Blizzard's 5%. At 100% chance even the worst they can give makes a profit. Lower it to see more, with some risk. Click Find to start.",
    rarity = { 2, 4 },
    worthTitle = "Disenchant", profit = "Average profit if disenchanted",
  },
}

local function buildFlip(kind, t)
  local cfg = FLIPS[kind]
  flipTabs[kind] = t
  t.kind = kind
  t.empty = emptyLabel(t)
  t.empty:SetText(cfg.intro)

  local f = ns.db["flipFilter_" .. kind] or {}
  ns.db["flipFilter_" .. kind] = f
  local function refilter()
    if not t.items then return end
    local pass = {}
    for _, r in ipairs(t.items) do if ns.FlipPasses(r, f) then pass[#pass + 1] = r end end
    t.table:SetItems(pass)
    t.empty:SetText(#pass > 0 and "" or kind == "disenchant" and ns.DisenchantChance() > 50
      and ("Nothing has a %d%% chance of that profit now. Lower Chance to see more, with some risk."):format(ns.DisenchantChance()) or "No items found.")
    local key = AS.HomeKey()
    local scan = key and ns.db.scans[key]
    local hidden = #t.items - #pass
    t.progress:SetText(("%d found"):format(#pass) .. gray((hidden > 0 and (" (%d hidden)"):format(hidden) or "")
      .. (scan and (", scan " .. AS.Ago(scan.t)) or "")))
    checkNext(t)
  end
  t.f, t.refilter = f, refilter
  t.filter = filterMenu(t, f, { from = cfg.rarity[1], to = cfg.rarity[2], onEnter = function() t.find:Click() end, onChange = refilter })

  local ml = W.Label(t.top, "Least profit")
  ml:SetPoint("LEFT", 2, 0)
  t.minProfit = W.MoneyEdit(t.top, function() t.find:Click() end)
  t.minProfit:SetPoint("LEFT", ml, "RIGHT", 6, 0)
  local least = ns.db["flipMin_" .. kind]
  if type(least) == "string" then least = ns.ParseMoney(least) end -- as saved before 0.6
  t.minProfit:SetCopper(least or 100)
  t.minProfit:Tip("Leave out smaller profits. For one item.")
  t.progress = W.Label(t.top, "")
  t.progress:SetPoint("LEFT", t.minProfit, "RIGHT", kind == "disenchant" and 118 or 14, 0)
  if kind == "disenchant" then
    local l = W.Label(t.top, "Chance")
    l:SetPoint("LEFT", t.minProfit, "RIGHT", 6, 0)
    t.chance = W.Edit(t.top, 28, function() t.find:Click() end)
    t.chance:SetPoint("LEFT", l, "RIGHT", 9, 0)
    t.chance:SetNumeric(true)
    t.chance:SetMaxLetters(3)
    t.chance:SetText(tostring(ns.DisenchantChance()))
    W.Tip(t.chance, "The least chance of a profit, in percent. What an item turns into is luck: at 100 even the worst result makes a profit, at current material prices.")
    W.Label(t.top, "%"):SetPoint("LEFT", t.chance, "RIGHT", 3, 0)
  end
  t.progress:SetPoint("RIGHT", t.filter, "LEFT", -8, 0)
  t.progress:SetWordWrap(false)

  t.find = W.Button(t.top, "Find", 128, function()
    if not closeItem() then return end
    local minProfit = t.minProfit:GetCopper() or 0
    ns.db["flipMin_" .. kind] = minProfit
    if t.chance then
      ns.db.disenchantChance = W.Number(t.chance) or 100
      t.chance:SetText(tostring(ns.DisenchantChance()))
    end
    if not AS.HasPrices() then return status("No prices yet: click Scan prices at the top first.") end
    status("")
    t.items = nil
    t.table:SetItems({})
    t.empty:SetText("")
    t.filterMenu:Hide()
    F.Find(kind, math.max(1, minProfit), function(done, total, loading)
      t.progress:SetText(gray((loading and "Loading item details %d of %d" or "Checking %d of %d items"):format(done, total)))
    end, function(found, loading)
      t.items = found
      t.missing = loading > 0 and (" %d items didn't load; Find again to include them."):format(loading) or nil
      status(t.missing)
      refilter()
    end)
  end)
  t.find:SetPoint("RIGHT", 0, 0)
  t.filter:SetPoint("RIGHT", t.find, "LEFT", -8, 0)

  local columns = {
    { title = "Name", at = 2, width = 0, icon = true, key = "name", value = function(r) return (ns.ItemInfo(r.itemID)) end },
    { title = "Price", at = 1, width = 94, justify = "RIGHT", money = true, key = "min", value = function(r) return r.min end },
    { title = cfg.worthTitle, width = 94, justify = "RIGHT", money = true, key = "worth", desc = true, value = function(r) return r.worth end },
    { title = "Profit", at = 5, width = 94, justify = "RIGHT", money = true, key = "profit", desc = true, value = function(r) return r.profit end },
  }
  if kind == "disenchant" then
    columns[4].title = "Avg profit"
    columns[5] = { title = "Chance", at = 4, width = 62, justify = "RIGHT", key = "chance", desc = true, value = function(r) return D.Chance(r.itemID, r.min) end }
  end
  t.table = W.Table(t.list, t.list.size, columns, function(row, r)
    local name, quality = ns.ItemInfo(r.itemID)
    row.icon:SetTexture(ns.Icon(r.itemID))
    row.cells[1]:SetText(name or gray("loading..."))
    row.cells[1]:SetTextColor(ns.QualityColor(quality))
    if r.gone then
      row:Money(2, r.now, "|cff999999", gray("none left"))
      row:Money(4, nil, nil, gray("gone"))
    else
      row:Money(2, r.min, not r.checked and "|cff999999" or nil) -- gray: as scanned
      row:Money(4, r.profit, "|cff40ff40")
    end
    row:Money(3, r.worth)
    if kind == "disenchant" then
      local chance = D.Chance(r.itemID, r.min)
      row.cells[5]:SetText(r.gone and "" or (chance >= 100 and "|cff40ff40" or "|cffff8040") .. chance .. "%|r")
    end
  end, function(r)
    choose({ key = Q.KeyFor(r.itemID), itemID = r.itemID, qty = 1, row = r, below = r.worth, cap = r.cap, belowWhat = cfg.profit, kind = kind })
  end, kind, { key = "profit", desc = true })
  t.table:SetPoint("TOPLEFT", 0, 0)
  if kind == "disenchant" then t.table.extraTooltip = function(tip, r) D.Explain(tip, r.itemID) end end
end

--------------------------------------------------------------------------------
-- The item page
--------------------------------------------------------------------------------

local LABEL_W = 112 -- the words before the amounts, like Blizzard's

local function buildBuy(page)
  local b = CreateFrame("Frame", nil, page.main)
  b:SetPoint("TOPLEFT", 4, -4)
  b:SetPoint("BOTTOMRIGHT", -4, 4)
  local width = page.main.inner.width
  buy = b

  b.back = W.Button(page.bar, "Back", 110, closeItem)
  b.back:SetPoint("LEFT", 8, 0)
  b.refresh = W.Refresh(page.bar, function() loadListings() end)
  b.refresh:SetPoint("RIGHT", -4, 0)
  W.Tip(b.refresh, "Get the prices again.")
  b.available = W.Label(page.bar, "", "GameFontNormalSmall")
  b.available:SetPoint("RIGHT", b.refresh, "LEFT", -6, 0)

  local head = CreateFrame("Button", nil, b)
  head:SetPoint("TOPLEFT", 10, -10)
  head:SetSize(width - 20, 72)
  head:SetScript("OnClick", function() if sel then W.TryOn(sel.itemID, sel.link) end end)
  b.head = head
  head:SetScript("OnEnter", function(self)
    if not sel then return end
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetItemByID(sel.itemID)
    GameTooltip:Show()
  end)
  head:SetScript("OnLeave", function() GameTooltip:Hide() end)
  local back = head:CreateTexture(nil, "BACKGROUND")
  back:SetAllPoints()
  if not W.Atlas(back, "auctionhouse-itemheaderframe") then back:SetColorTexture(0, 0, 0, 0.35) end
  b.icon = head:CreateTexture(nil, "ARTWORK")
  b.icon:SetSize(44, 44)
  b.icon:SetPoint("LEFT", 14, 0)
  b.name = W.Label(head, "", "GameFontNormalLarge")
  b.name:SetPoint("LEFT", 70, 0)
  b.name:SetWidth(width - 104)
  b.from = W.Label(head, "")
  b.from:SetPoint("BOTTOMLEFT", 70, 8)

  local function line(text, y)
    local l = W.Label(b, text, "GameFontNormal")
    l:SetPoint("TOPLEFT", 0, y)
    l:SetWidth(LABEL_W)
    l:SetJustifyH("RIGHT")
    local value = W.Label(b, "", "GameFontHighlight")
    value:SetPoint("LEFT", l, "RIGHT", 18, 0)
    return value, l
  end
  local _, ql = line("Quantity", -102)
  b.unit = line("Unit Price", -134)
  b.total = line("Total Price", -164)
  b.qty = W.Edit(b, 130, function() loadListings() end)
  b.qty:SetPoint("LEFT", ql, "RIGHT", 22, 0)
  b.qty:SetNumeric(true)
  b.qty:SetScript("OnTextChanged", function(_, user)
    if not user then return end
    -- More than we've read: read further when typing stops.
    local s = sel
    if s and s.rows and not s.full and Q.Available(s.rows) < wanted() then
      b.reload = (b.reload or 0) + 1
      local mine = b.reload
      C_Timer.After(0.6, function() if b.reload == mine and sel == s then loadListings() end end)
    end
    drawBuy()
  end)

  b.buy = W.Button(b, "Buy", 230, buyClicked)
  b.buy:SetPoint("TOPLEFT", LABEL_W + 18, -190)
  W.Tip(b.buy, "Shows the exact total first. Nothing is bought until you confirm it.")

  -- Bidding, for things that don't stack.
  _, b.bidLabel = line("Bid", -225)
  b.bid = W.MoneyEdit(b, function() bidClicked() end, function() drawBuy() end)
  b.bid:SetPoint("TOPLEFT", LABEL_W + 18, -221)
  b.bid:Tip("What you bid: gold, silver, copper. It starts at the least you can bid.")
  b.bidButton = W.Button(b, "Bid", 100, bidClicked)
  b.bidButton:SetPoint("TOPLEFT", LABEL_W + 148, -220)
  W.Tip(b.bidButton, "Bids on the marked auction. It asks first.")
  b.notes = W.Label(b, "")
  b.notesX = LABEL_W + 18
  b.notes:SetPoint("TOPLEFT", b.notesX, -254)
  b.notes:SetWidth(width - LABEL_W - 28)
  b.notes:SetSpacing(4)

  -- What's listed, cheapest first; the ones you'd buy are marked.
  b.table = W.Table(page.prices, page.prices.inner, {
    { title = "Price", width = 104, justify = "RIGHT", money = true },
    { title = "Available", width = 0, justify = "RIGHT" },
  }, function(row, r)
    row:Money(1, r.unit or r.minBid, not r.unit and "|cff999999" or nil)
    row.cells[2]:SetText(r.own >= r.qty and gray("yours " .. r.qty) or not r.unit and gray("bid only") or r.qty)
    row.itemID = r.link and sel and sel.itemID -- for the tooltip
  end, pickListing)
  b.table:SetPoint("TOPLEFT", 4, -4)
  b.table.isSelected = function(r) return sel ~= nil and sel.picked ~= nil and sel.picked[r] == true end

  local half = math.floor((width - 28) / 2)
  b.add = W.Picker(b, half, function()
    local out = {}
    for _, list in ipairs(ownLists()) do out[#out + 1] = { text = list.name, value = list.key } end
    out[#out + 1] = { text = gray("New list..."), value = false }
    return out
  end, function(key)
    if key then return addToList(key) end
    ask("Name the new list", "", true, function(name)
      local list, err = L.Create(name)
      if not list then return status(err) end
      ns.db.list = "cw:" .. list.name
      addToList(ns.db.list)
    end)
  end)
  b.add:SetText("Add to list")
  b.add:SetPoint("BOTTOMLEFT", 10, 8)
  W.Tip(b.add, "Put this item and quantity on one of your lists.")

  b.find = W.Button(b, "Find in Buy tab", half, findInBuyTab)
  b.find:SetPoint("BOTTOMRIGHT", -10, 8)
  W.Tip(b.find, "Search for this item in Blizzard's own Buy tab.")
end

--------------------------------------------------------------------------------
-- The tab
--------------------------------------------------------------------------------

local MODES = {
  { key = "search", name = "Browse" },
  { key = "lists", name = "Lists" },
  { key = "vendor", name = "Vendor profit" },
  { key = "disenchant", name = "Disenchant" },
}

-- The categories: a click opens one, a second click closes it. They choose
-- what to search for, and narrow down Vendor profit and Disenchant.
local ROW_H = 21
local drawTree

local function treeFilter()
  local flip = flipTabs[ns.db.mode]
  return flip and flip.f or ns.db.search, flip
end

local function buildTree(nav, width, nRows, showSearch)
  local rows, offset, lines = {}, 0, {}
  local function pick(line)
    if not closeItem() then return end
    local f, flip = treeFilter()
    local path = {}
    for i, name in ipairs(line.path) do path[i] = name end
    if line.chosen then table.remove(path) end
    f.path = #path > 0 and path or nil
    if flip then flip.refilter() else showSearch() end
    drawTree()
  end
  for i = 1, nRows do
    rows[i] = W.NavButton(nav, "", width, function(self) pick(self.line) end)
    rows[i]:SetPoint("TOPLEFT", 6, -6 - (i - 1) * ROW_H)
    rows[i]:EnableMouseWheel(true)
    rows[i]:SetScript("OnMouseWheel", function(_, delta) offset = offset - delta * 2; drawTree() end)
  end
  local more = W.Label(nav, "")
  more:SetPoint("TOPRIGHT", nav, "TOPLEFT", width + 2, -6 - nRows * ROW_H)
  more:SetTextColor(0.6, 0.6, 0.6)

  function drawTree()
    lines = {}
    local open = treeFilter().path or {}
    local function add(list, level, parent)
      for _, c in ipairs(list) do
        local first = c.filters and c.filters[1]
        if first and c.name and (ns.db.mode ~= "disenchant" or first.classID == 2 or first.classID == 4) then
          local path = {}
          for i, name in ipairs(parent) do path[i] = name end
          path[level] = c.name
          local onPath = open[level] == c.name
          lines[#lines + 1] = { name = c.name, level = level, path = path, chosen = onPath and #open == level }
          if onPath and c.subCategories then add(c.subCategories, level + 1, path) end
        end
      end
    end
    add(categories(), 1, {})
    offset = math.max(0, math.min(#lines - nRows, offset))
    more:SetText(#lines > nRows and "scroll for more" or "")
    for i, b in ipairs(rows) do
      local line = lines[i + offset]
      b.line = line
      b:SetShown(line ~= nil)
      if line then
        b.text = line.name
        b.label:SetText(line.name)
        b:SetLevel(line.level)
        b:SetSelected(line.chosen)
      end
    end
  end
end

-- Only the page you see is kept up to date; the others are when they're shown.
local function refreshMode(key)
  if key == "lists" then drawList()
  elseif flipTabs[key] then flipTabs[key].table:Resort()
  else refreshResults(true) end
end

local function showMode(key)
  if not modes[key] then key = "search" end
  ns.db.mode = key
  for k, m in pairs(modes) do
    if m.filterMenu then m.filterMenu:Hide() end
    for _, part in ipairs({ m.top, m.list }) do part:SetShown(k == key) end
    m.button:SetSelected(k == key)
  end
  status("")
  refreshMode(key)
  if flipTabs[key] then checkNext(flipTabs[key]) end
  drawTree()
end

ns.AddPanel("shop", function(p)
  panel = p
  ns.Layout(p)
  ns.ItemPage(p)
  local navW = p.nav.inner.width - 4
  local modesY = -(p.nav.inner.height + 2 - #MODES * 22) -- at the bottom
  local line = p.nav:CreateTexture(nil, "ARTWORK")
  line:SetColorTexture(0.6, 0.5, 0.3, 0.5)
  line:SetSize(navW, 1)
  line:SetPoint("TOPLEFT", 6, modesY + 5)
  buildTree(p.nav, navW, math.floor((-modesY - 6 - 18) / ROW_H), function() showMode("search") end)
  for i, m in ipairs(MODES) do
    local b = W.NavButton(p.nav, m.name, navW, function() if closeItem() then showMode(m.key) end end)
    b:SetPoint("TOPLEFT", 6, modesY - (i - 1) * 22)
    local mode = { button = b }
    mode.top = CreateFrame("Frame", nil, p.top)
    mode.top:SetAllPoints()
    mode.list = CreateFrame("Frame", nil, p.list)
    mode.list:SetPoint("TOPLEFT", 4, -4)
    mode.list:SetPoint("BOTTOMRIGHT", -4, 4)
    mode.list.size = p.list.inner
    modes[m.key] = mode
  end
  buildSearch(modes.search)
  buildLists(modes.lists)
  buildFlip("vendor", modes.vendor)
  buildFlip("disenchant", modes.disenchant)

  buildBuy(p.item)

  showMode(ns.db.mode or "search")
  drawBuy()
end)

ns.On("TabShown", function(key)
  if key ~= "shop" then return end
  if ns.db.mode and modes[ns.db.mode] then showMode(ns.db.mode) end
  drawBuy()
end)

ns.On("ShowMarket", function()
  if not panel then return end
  searchTab.filterMenu:Refresh()
  refilter()
  drawBuy()
end)

-- Searches for a name from elsewhere, without the filters set before.
function ns.SearchFor(name)
  ns.SelectTab("shop")
  if not (panel and closeItem()) then return end
  for k in pairs(ns.db.search) do ns.db.search[k] = nil end
  searchTab.filterMenu:Refresh()
  searchTab.name:SetText(name)
  showMode("search")
  runSearch()
end

ns.On("ListsChanged", function()
  entryState = {}
  if modes.lists and modes.lists.list:IsShown() then drawList() end
end)

-- What was searched for, unless the setting keeps it. Emptied, not replaced:
-- the filter menus hold on to these tables. Lists, Least profit and Chance stay.
local function forget(db)
  db.mode = nil
  for _, f in ipairs({ db.search or {}, db.flipFilter_vendor or {}, db.flipFilter_disenchant or {} }) do
    for k in pairs(f) do f[k] = nil end
  end
end

local function startOver()
  forget(ns.db)
  sel, results, entryState = nil, {}, {}
  if not panel then return end
  searchTab.searched = false
  searchTab.name:SetText("")
  searchTab.filterMenu:Refresh()
  refilter()
  for kind, t in pairs(flipTabs) do
    t.items, t.missing = nil, nil
    t.table:SetItems({})
    t.empty:SetText(FLIPS[kind].intro)
    t.progress:SetText("")
    t.filterMenu:Refresh()
  end
  for _, t in ipairs({ searchTab.plainTable, searchTab.bagTable, listTab.table, flipTabs.vendor.table, flipTabs.disenchant.table }) do
    t.selected = nil
  end
  showMode("search")
end

ns.On("Closed", function()
  pricing = nil
  for _, t in pairs(flipTabs) do t.checking = nil end
  F.Stop()
  if confirm then confirm:Hide() end
  if not ns.db.keepBuy then startOver() end
  if panel then drawBuy() end
end)

-- The game may have quit or reloaded with the auction house open.
ns.On("Loaded", function(db) if not db.keepBuy then forget(db) end end)

-- Names and icons arrive a moment after results.
local redraw
ns.On("ItemInfo", function()
  if not (panel and panel:IsVisible()) or redraw then return end
  redraw = true
  C_Timer.After(0.2, function()
    redraw = false
    if sel and sel.waitInfo then loadListings() else drawBuy() end
    refreshMode(ns.db.mode)
  end)
end)

ns.Listen("EXTRA_BROWSE_INFO_RECEIVED", function() ns.Fire("ItemInfo") end) -- bag sizes

-- Lists other addons send to Auctionator appear without a reload.
ns.On("Loaded", function()
  local bus = Auctionator and Auctionator.EventBus
  local events = Auctionator and Auctionator.Shopping and Auctionator.Shopping.Events
  if not (bus and events) then return end
  local listener = { ReceiveEvent = function() if listTab and listTab.list:IsVisible() then drawList() end end }
  pcall(function()
    bus:Register(listener, { events.ListMetaChange, events.ListItemChange, events.ListImportFinished })
  end)
end)
