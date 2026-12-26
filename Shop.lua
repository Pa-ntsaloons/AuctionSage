-- The Sage Buy tab, laid out like Blizzard's Buy tab: its categories on the
-- left, search box, Filter and Search on top. Below the categories: Browse,
-- Lists, Vendor profit and Disenchant. Picking an item opens the buy box,
-- which they all share, on the right.
local _, ns = ...
local AS = AuctionSageLib
local W, Q, L, B, D, F = ns.W, ns.Query, ns.Lists, ns.Buy, ns.Disenchant, ns.Flips

local DEAL_PCT = 80

local panel, modes, searchTab, listTab, flipTabs, buy, confirm, dialog = nil, {}, nil, nil, {}, nil, nil, nil
local results, shown = {}, {}  -- search results, and those passing the filters
local sel                      -- what the buy box shows
local entryState = {}          -- price checks of list entries, by list key
local pricing                  -- the price check of a whole list in progress

local function status(text) if panel then panel.status:SetText(text or "") end end

local function gray(text) return "|cff999999" .. text .. "|r" end

--------------------------------------------------------------------------------
-- Searching
--------------------------------------------------------------------------------

local CLASSES = { 2, 4, 1, 0, 7, 9, 5, 6, 11, 3, 8, 15, 12 }
local classInfo = C_Item and C_Item.GetItemClassInfo or GetItemClassInfo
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

local function marketOf(itemID)
  local p = AS.GetPrice(itemID)
  return p and p.market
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
  if f.deals then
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
  local facts = ns.ItemFacts(r.itemID)
  if not facts then return true end
  local lvl = facts.lvl or 0
  if f.hide and f.hide[facts.q or 0] then return false end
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
-- The buy box
--------------------------------------------------------------------------------

local function wanted() return W.Number(buy.qty) or 1 end

local drawBuy, loadListings, drawList

-- target: { key, itemID, qty, listKey, entry, listName, below, belowWhat }
-- below: worth this much each some other way (vendor, disenchant); the
-- quantity is then set to what's listed for less.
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

-- Units listed for less than `below` each, not counting yours.
local function unitsUnder(rows, below)
  local n = 0
  for _, r in ipairs(rows) do
    if r.unit < below then n = n + r.qty - r.own end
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
  r.seen = r.seen or r.min
  r.now, r.gone = now, not now or now >= s.below
  if not r.gone then r.min, r.profit = now, s.below - now end
  for _, t in pairs(flipTabs) do t.table:Draw() end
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
  local need = s.below and math.huge or wanted()
  Q.Listings(s.key, info.isCommodity, need, function(rows, err, full)
    if sel ~= s then return end
    s.loading, s.rows, s.err, s.full = false, rows, err ~= Q.CANCELLED and err or nil, full
    if rows then updateFlipRow(s) end
    if rows and s.autoQty then
      s.autoQty = false
      buy.qty:SetText(tostring(math.max(1, unitsUnder(rows, s.below))))
    end
    if s.verify then -- an item buyout we couldn't confirm: gone means bought
      local p, gone = s.verify, true
      s.verify = nil
      for _, r in ipairs(rows or {}) do if r.auctionID == p.auctionID then gone = false end end
      if rows and gone then ns.Fire("Bought", p) elseif rows then status("That auction is still there, so it wasn't bought.") end
    end
    drawBuy()
  end)
end

function drawBuy()
  if not buy then return end
  local s = sel
  panel:SetBoxShown(s ~= nil)
  buy.buy:Disable()
  buy.find:SetEnabled(s ~= nil and ns.isOpen)
  buy.add:SetEnabled(s ~= nil)
  for _, l in ipairs(buy.lines) do l:SetText("") end
  if not s then
    buy.icon:SetTexture(nil)
    buy.name:SetText(gray("Pick an item from a search or a list"))
    buy.from:SetText("")
    return
  end
  local info = s.info
  local name, quality, icon = info and info.itemName, info and info.quality, info and info.iconFileID
  buy.icon:SetTexture(icon or "Interface\\Icons\\INV_Misc_QuestionMark")
  buy.name:SetText(name or ("Item " .. s.itemID))
  buy.name:SetTextColor(ns.QualityColor(quality))
  buy.from:SetText(s.listName and gray("From list: " .. s.listName) or s.belowWhat and gray(s.belowWhat) or "")
  local market = marketOf(s.itemID)
  buy.lines[4]:SetText(gray(("Market value %s each\n%d in your bags"):format(market and ns.Money(market) or "unknown", ns.BagCount(s.itemID))))
  if s.waitInfo then return buy.lines[1]:SetText(gray("Loading item...")) end
  if s.loading then return buy.lines[1]:SetText(gray("Getting prices...")) end
  if s.err then return buy.lines[1]:SetText(s.err) end
  if not s.rows then return end

  local qty = wanted()
  local commodity = info.isCommodity
  local total, got, top, picks = Q.Cost(s.rows, qty, commodity)
  local avail = Q.Available(s.rows)
  s.total, s.got, s.picks = total, got, picks
  if got == 0 then
    return buy.lines[1]:SetText(avail == 0 and "None for sale (except yours)" or "None for sale")
  end
  if commodity then
    local short = got < qty and ((s.full and "\n|cffff8040Only %d for sale|r" or "\n|cffff8040%d+ for sale|r"):format(got)) or ""
    buy.lines[1]:SetText(("%d for %s"):format(got, ns.Money(total)) .. short)
    local each = math.ceil(total / got)
    local pct = market and ("\n%d%% of market value"):format(each / market * 100 + 0.5) or ""
    buy.lines[2]:SetText(("%s each on average, up to %s"):format(ns.Money(each), ns.Money(top)) .. pct)
    buy.buy:SetText(("Buy %d"):format(got))
  else
    local first = picks[1]
    buy.lines[1]:SetText(("Cheapest: %d for %s"):format(first.qty, ns.Money(first.price)))
    buy.lines[2]:SetText(#picks > 1 and ("%d auctions for %d: %s in all, one click each"):format(#picks, got, ns.Money(total))
      or (avail > first.qty and ("%d for sale"):format(avail) or ""))
    buy.buy:SetText(first.qty > 1 and ("Buy %d"):format(first.qty) or "Buy")
  end
  if s.below and s.row and s.row.gone then
    buy.lines[3]:SetText(("|cffff8040No profit left.|r The cheapest was %s in your scan."):format(ns.Money(s.row.seen)))
  elseif s.below then
    local profit = got * s.below - total
    local color = profit > 0 and "|cff40ff40" or "|cffff4040"
    buy.lines[3]:SetText(("%s: %s%s%s|r"):format(s.belowWhat or "Profit", color, profit < 0 and "-" or "", ns.Money(math.abs(profit))))
  end
  buy.buy:SetEnabled(ns.isOpen and not B.Pending() and not ns.db.buyBlocked)
  if ns.db.buyBlocked then buy.buy:SetText("Can't buy here") end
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
      local total, got = Q.Cost(rows, left or 1, info.isCommodity)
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
  if not list or #list.entries == 0 then return end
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
    if not st.key then return status(L.Name(entry) .. ": " .. (st.note or "not found")) end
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
  confirm.title:SetText(("Buy %d × %s?"):format(p.qty, name))
  confirm.total:SetText(ns.Money(p.total))
  local each = p.qty > 0 and math.ceil(p.total / p.qty) or p.total
  confirm.each:SetText(p.qty > 1 and (ns.Money(each) .. " each") or "")
  local warn = {}
  if p.expected and p.total > p.expected then
    warn[#warn + 1] = ("|cffff4040%s more than when you searched.|r"):format(ns.Money(p.total - p.expected))
  end
  local market = marketOf(p.itemID)
  if market and each > market * 1.5 then
    warn[#warn + 1] = ("|cffff8040That's %d%% of market value (%s).|r"):format(each / market * 100 + 0.5, ns.Money(market))
  end
  if sel and sel.rows and p.kind == "commodity" and sel.itemID == p.itemID then
    local _, _, top = Q.Cost(sel.rows, p.qty, true)
    local low = sel.rows[1] and sel.rows[1].unit
    if low and top >= low * 1.5 then
      warn[#warn + 1] = ("|cffff8040Prices range from %s to %s each.|r"):format(ns.Money(low), ns.Money(top))
    end
  end
  if sel and sel.below and sel.itemID == p.itemID and each >= sel.below then
    warn[#warn + 1] = ("|cffff4040No profit: %s is worth %s each.|r"):format(sel.belowWhat or "it", ns.Money(sel.below))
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
      f.exact or false, f.usable or false, f.deals or false, f.hide and next(f.hide) ~= nil or false }) do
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
    W.Tip(deals, "Only show items whose lowest price is under this share of the market value from your scans or shared prices.")
    local pct = W.Edit(m, 24, o.onEnter)
    pct:SetPoint("LEFT", deals.label, "RIGHT", 8, 0)
    pct:SetNumeric(true)
    pct:SetScript("OnTextChanged", function(_, user)
      if not user then return end
      f.dealPct = W.Number(pct)
      changed()
    end)
    W.Label(m, "%"):SetPoint("LEFT", pct, "RIGHT", 2, 0)
    shows[#shows + 1] = function() pct:SetText(tostring(f.dealPct or DEAL_PCT)) end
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
      { title = "Market", at = 4, width = 62, justify = "RIGHT", key = "pct", value = function(r)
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
        local p = r.min / market * 100
        local color = p <= DEAL_PCT and "|cff40ff40" or p >= 150 and "|cffff6040" or "|cffffffff"
        row.cells[4]:SetText(color .. ("%d%%"):format(p + 0.5) .. "|r")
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

  t.tables = { t.plainTable, t.bagTable }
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
    ns.db.list = key
    pricing = nil
    drawList()
  end)
  t.picker:SetPoint("LEFT", 2, 0)

  t.new = W.Button(t.top, "New", 58, function()
    ask("Name the new list", "", true, function(name)
      local list, err = L.Create(name)
      if not list then return status(err) end
      ns.db.list = "cw:" .. list.name
      drawList()
    end)
  end)
  t.new:SetPoint("LEFT", t.picker, "RIGHT", 4, 0)
  t.delete = W.Button(t.top, "Delete", 58, function(self)
    local list = currentList()
    if not (list and list.mine) then return end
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
  t.tables = { t.table }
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
    intro = "Finds gear whose disenchanting materials are worth more than its price in your last scan. Click Find to start.",
    rarity = { 2, 4 },
    worthTitle = "Disenchant", profit = "Profit if disenchanted",
  },
}

local function buildFlip(kind, t)
  local cfg = FLIPS[kind]
  flipTabs[kind] = t
  t.empty = emptyLabel(t)
  t.empty:SetText(cfg.intro)

  local f = ns.db["flipFilter_" .. kind] or {}
  ns.db["flipFilter_" .. kind] = f
  local function refilter()
    if not t.items then return end
    local pass = {}
    for _, r in ipairs(t.items) do if ns.FlipPasses(r, f) then pass[#pass + 1] = r end end
    t.table:SetItems(pass)
    t.empty:SetText(#pass > 0 and "" or "No items found.")
    local key = AS.HomeKey()
    local scan = key and ns.db.scans[key]
    local hidden = #t.items - #pass
    t.progress:SetText(("%d found"):format(#pass) .. gray((hidden > 0 and (" (%d hidden by filters)"):format(hidden) or "")
      .. (scan and (", scan " .. AS.Ago(scan.t)) or "")))
  end
  t.f, t.refilter = f, refilter
  t.filter = filterMenu(t, f, { from = cfg.rarity[1], to = cfg.rarity[2], onEnter = function() t.find:Click() end, onChange = refilter })

  local ml = W.Label(t.top, "Least profit each")
  ml:SetPoint("LEFT", 2, 0)
  t.minProfit = W.MoneyEdit(t.top, function() t.find:Click() end)
  t.minProfit:SetPoint("LEFT", ml, "RIGHT", 6, 0)
  local least = ns.db["flipMin_" .. kind]
  if type(least) == "string" then least = ns.ParseMoney(least) end -- as saved before 0.6
  t.minProfit:SetCopper(least or 100)
  t.minProfit:Tip("Leave out smaller profits.")
  t.progress = W.Label(t.top, "")
  t.progress:SetPoint("LEFT", t.minProfit, "RIGHT", 14, 0)
  t.progress:SetPoint("RIGHT", t.filter, "LEFT", -8, 0)
  t.progress:SetWordWrap(false)

  t.find = W.Button(t.top, "Find", 128, function()
    local minProfit = t.minProfit:GetCopper() or 0
    ns.db["flipMin_" .. kind] = minProfit
    if not F.HasPrices() then return status("No prices yet: click Scan prices at the top first.") end
    status("")
    t.items = nil
    t.table:SetItems({})
    t.empty:SetText("")
    t.filterMenu:Hide()
    F.Find(kind, math.max(1, minProfit), function(done, total, loading)
      t.progress:SetText(gray((loading and "Loading item details %d of %d" or "Checking %d of %d items"):format(done, total)))
    end, function(found, loading)
      t.items = found
      refilter()
      if loading > 0 then status(("%d items didn't load; Find again to include them."):format(loading)) end
    end)
  end)
  t.find:SetPoint("RIGHT", 0, 0)
  t.filter:SetPoint("RIGHT", t.find, "LEFT", -8, 0)

  t.table = W.Table(t.list, t.list.size, {
    { title = "Name", at = 2, width = 0, icon = true, key = "name", value = function(r) return (ns.ItemInfo(r.itemID)) end },
    { title = "Price", at = 1, width = 94, justify = "RIGHT", money = true, key = "min", value = function(r) return r.min end },
    { title = cfg.worthTitle, width = 94, justify = "RIGHT", money = true, key = "worth", desc = true, value = function(r) return r.worth end },
    { title = "Profit", width = 94, justify = "RIGHT", money = true, key = "profit", desc = true, value = function(r) return r.profit end },
  }, function(row, r)
    local name, quality = ns.ItemInfo(r.itemID)
    row.icon:SetTexture(ns.Icon(r.itemID))
    row.cells[1]:SetText(name or gray("loading..."))
    row.cells[1]:SetTextColor(ns.QualityColor(quality))
    if r.gone then
      row:Money(2, r.now, "|cff999999", gray("none left"))
      row:Money(4, nil, nil, gray("gone"))
    else
      row:Money(2, r.min)
      row:Money(4, r.profit, "|cff40ff40")
    end
    row:Money(3, r.worth)
  end, function(r)
    choose({ key = Q.KeyFor(r.itemID), itemID = r.itemID, qty = 1, row = r, below = r.worth, belowWhat = cfg.profit })
  end, kind, { key = "profit", desc = true })
  t.tables = { t.table }
  t.table:SetPoint("TOPLEFT", 0, 0)
  if kind == "disenchant" then t.table.extraTooltip = function(tip, r) D.Explain(tip, r.itemID) end end
end

--------------------------------------------------------------------------------
-- The buy box
--------------------------------------------------------------------------------

local function buildBuy(b, width)
  buy = b
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetSize(32, 32)
  b.icon:SetPoint("TOPLEFT", 4, -8)
  b.name = W.Label(b, "", "GameFontNormal")
  b.name:SetPoint("TOPLEFT", 42, -8)
  b.name:SetWidth(width - 66)
  local close = CreateFrame("Button", nil, b, "UIPanelCloseButton")
  close:SetSize(22, 22)
  close:SetPoint("TOPRIGHT", 3, 3)
  close:SetScript("OnClick", function()
    if B.Pending() then return status("Finish or cancel the purchase first.") end
    sel = nil
    for _, m in pairs(modes) do
      for _, x in ipairs(m.tables) do x.selected = nil; x:Draw() end
    end
    drawBuy()
  end)
  W.Tip(close, "Close this and show the whole list.")
  b.from = W.Label(b, "")
  b.from:SetPoint("TOPLEFT", 4, -46)
  b.from:SetWidth(width - 8)

  local ql = W.Label(b, "How many")
  ql:SetPoint("TOPLEFT", 4, -72)
  b.qty = W.Edit(b, 56, function() loadListings() end)
  b.qty:SetPoint("LEFT", ql, "RIGHT", 10, 0)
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

  b.lines = {}
  local y = -98
  for i, font in ipairs({ "GameFontHighlight", "GameFontHighlightSmall", "GameFontHighlightSmall", "GameFontHighlightSmall" }) do
    local l = W.Label(b, "", font)
    l:SetPoint("TOPLEFT", 4, y)
    l:SetWidth(width - 8)
    b.lines[i] = l
    y = y - (i == 1 and 40 or 34)
  end

  b.add = W.Picker(b, width - 8, function()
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
  b.add:SetPoint("BOTTOMLEFT", 4, 64)
  W.Tip(b.add, "Put this item and quantity on one of your lists.")

  b.find = W.Button(b, "Find in Buy tab", width - 8, findInBuyTab)
  b.find:SetPoint("BOTTOMLEFT", 4, 36)
  W.Tip(b.find, "Search for this item in Blizzard's own Buy tab.")

  b.buy = W.Button(b, "Buy", width - 8, buyClicked)
  b.buy:SetHeight(26)
  b.buy:SetPoint("BOTTOMLEFT", 4, 6)
  W.Tip(b.buy, "Asks the server for the exact price. Nothing is bought until you confirm the total.")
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

local function showMode(key)
  if not modes[key] then key = "search" end
  ns.db.mode = key
  for k, m in pairs(modes) do
    if m.filterMenu then m.filterMenu:Hide() end
    for _, part in ipairs({ m.top, m.list }) do part:SetShown(k == key) end
    m.button:SetSelected(k == key)
  end
  status("")
  if key == "lists" then drawList() end
  drawTree()
end

ns.AddPanel("shop", function(p)
  panel = p
  ns.Layout(p, true)
  local navW = p.nav.inner.width - 4
  local modesY = -(p.nav.inner.height - 80 - #MODES * 22) -- just above Settings
  local line = p.nav:CreateTexture(nil, "ARTWORK")
  line:SetColorTexture(0.6, 0.5, 0.3, 0.5)
  line:SetSize(navW, 1)
  line:SetPoint("TOPLEFT", 6, modesY + 5)
  buildTree(p.nav, navW, math.floor((-modesY - 6 - 18) / ROW_H), function() showMode("search") end)
  for i, m in ipairs(MODES) do
    local b = W.NavButton(p.nav, m.name, navW, function() showMode(m.key) end)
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

  local box = CreateFrame("Frame", nil, p.box)
  box:SetPoint("TOPLEFT", 4, -4)
  box:SetPoint("BOTTOMRIGHT", -4, 4)
  buildBuy(box, p.box.inner.width)

  p.onResize = function(width)
    for _, m in pairs(modes) do
      for _, x in ipairs(m.tables) do x:SetTableWidth(width) end
    end
  end
  p.boxShown = true
  showMode(ns.db.mode or "search")
  drawBuy()
end)

ns.On("TabShown", function(key)
  if key ~= "shop" then return end
  if ns.db.mode and modes[ns.db.mode] then showMode(ns.db.mode) end
  drawBuy()
end)

ns.On("ListsChanged", function()
  entryState = {}
  if modes.lists and modes.lists.list:IsShown() then drawList() end
end)

ns.On("Closed", function()
  pricing = nil
  F.Stop()
  if confirm then confirm:Hide() end
  if panel then drawBuy() end
end)

-- Names and icons arrive a moment after results.
local redraw
ns.On("ItemInfo", function()
  if not (panel and panel:IsVisible()) or redraw then return end
  redraw = true
  C_Timer.After(0.2, function()
    redraw = false
    refreshResults(true)
    if sel and sel.waitInfo then loadListings() else drawBuy() end
    drawList()
    for _, t in pairs(flipTabs) do t.table:Resort() end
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
