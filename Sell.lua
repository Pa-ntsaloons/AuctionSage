-- The Sage Sell tab: everything in your bags the auction house takes, with
-- what it's worth, and a sell box on the right that checks the live price
-- and posts it.
local _, ns = ...
local AS = AuctionSageLib
local W, Q = ns.W, ns.Query

local POST_WAIT = 10 -- seconds to wait for the server to say a post worked
-- WoW Forever's auctions last 2, 8 or 24 hours; retail's 12, 24 or 48.
local FOREVER = WOW_PROJECT_CAMELOT ~= nil and WOW_PROJECT_ID == WOW_PROJECT_CAMELOT
local DURATIONS = {}
for i, hours in ipairs(FOREVER and { 2, 8, 24 } or { 12, 24, 48 }) do DURATIONS[i] = { text = hours .. " hours", value = i } end

local panel, list, box
local items = {}  -- what's in your bags, grouped
local sel         -- the item in the sell box
local posting     -- the post waiting for the server

local getItemInfo = C_Item and C_Item.GetItemInfo or GetItemInfo
local function gray(text) return "|cff999999" .. text .. "|r" end
local function red(text) return "|cffff5050" .. text .. "|r" end
local function status(text) if panel then panel.status:SetText(text or "") end end

--------------------------------------------------------------------------------
-- Your bags
--------------------------------------------------------------------------------

local function commodityStatus(loc)
  local f = C_AuctionHouse.GetItemCommodityStatus
  local E = Enum and Enum.ItemCommodityStatus
  local ok, st = pcall(f, loc)
  if not (ok and E) then return nil end
  if st == E.Commodity then return true end
  if st == E.Item then return false end
end

local function sellable(loc, info)
  if C_AuctionHouse.IsSellItemValid then
    local ok, valid = pcall(C_AuctionHouse.IsSellItemValid, loc, false)
    return ok and valid
  end
  return not info.isBound
end

local function vendorPrice(e)
  local f = ns.ItemFacts(e.itemID)
  return f and f.sell > 0 and f.sell or nil
end

-- Items this character keeps: hidden from the list, and Post won't take them.
local function blockedItems()
  local all = ns.db.sellBlocked or {}
  ns.db.sellBlocked = all
  local who = UnitGUID and UnitGUID("player") or "me"
  all[who] = all[who] or {}
  return all[who]
end

-- The item and its suffix ("of the Bear"), so enchanting it changes nothing.
local function blockKey(e)
  local suffix = (e.link or ""):match("item:%d+:[^:]*:[^:]*:[^:]*:[^:]*:[^:]*:(%-?%d+)")
  return e.itemID .. ":" .. (suffix or "0")
end

local function isBlocked(e) return blockedItems()[blockKey(e)] ~= nil end

-- Everything you could post, one entry per kind of item: { key, itemID,
-- link, icon, quality, count, commodity, locs, price, vendor, total }.
local function readBags()
  local out, byKey = {}, {}
  local last = NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4
  for bag = 0, last do
    for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
      local info = C_Container.GetContainerItemInfo(bag, slot)
      if info and info.itemID then
        local loc = ItemLocation:CreateFromBagAndSlot(bag, slot)
        if sellable(loc, info) then
          local commodity = commodityStatus(loc)
          if commodity == nil then -- not loaded yet: things that stack are sold by quantity
            commodity = (select(8, getItemInfo(info.itemID)) or 1) > 1
          end
          local key = commodity and ("c" .. info.itemID) or ("i" .. (info.hyperlink or info.itemID))
          local e = byKey[key]
          if not e then
            e = { key = key, itemID = info.itemID, link = info.hyperlink, icon = info.iconFileID,
              quality = info.quality, count = 0, commodity = commodity, locs = {} }
            byKey[key] = e
            out[#out + 1] = e
          end
          e.count = e.count + (info.stackCount or 1)
          e.locs[#e.locs + 1] = loc
        end
      end
    end
  end
  for _, e in ipairs(out) do
    e.price = AS.GetPrice(e.itemID)
    e.vendor = vendorPrice(e)
    e.total = e.count * (e.price and e.price.min or e.vendor or 0)
  end
  return out
end

local drawBox, choose

local function refreshList(keepOffset)
  if not panel then return end
  local all, shown, worth, nBlocked = readBags(), {}, 0, 0
  for _, e in ipairs(all) do
    if isBlocked(e) then
      nBlocked = nBlocked + 1
      if ns.db.sellShowBlocked then shown[#shown + 1] = e end
    elseif ns.db.sellGray or (e.quality or 1) > 0 then
      shown[#shown + 1] = e
      worth = worth + e.total
    end
  end
  items = shown
  -- Keep the sell box on the same item, now with its new count and places.
  if sel then
    local again
    for _, e in ipairs(all) do
      if e.key == sel.key and (ns.db.sellShowBlocked or not isBlocked(e)) then again = e end
    end
    if again then
      again.live = sel.live
      sel = again
    else
      sel = nil
    end
  end
  list.selected = sel
  list:SetItems(shown, keepOffset)
  local n = #shown - (ns.db.sellShowBlocked and nBlocked or 0)
  panel.blockedBox.label:SetText(("Blocked items (%d)"):format(nBlocked))
  panel.count:SetText(("%d item%s you can sell"):format(n, n == 1 and "" or "s")
    .. (worth > 0 and gray(", worth about " .. ns.Money(worth)) or ""))
  drawBox()
end

local function toggleBlock(e)
  if not e then return status("Pick an item first, or right-click it in the list.") end
  local name, set, key = ns.ItemInfo(e.itemID) or "That item", blockedItems(), blockKey(e)
  if set[key] then set[key] = nil else set[key] = e.itemID end
  refreshList(true)
  status(set[key] and (name .. " is blocked. Tick Blocked items to see it again.") or (name .. " is back on the list."))
end

--------------------------------------------------------------------------------
-- The sell box
--------------------------------------------------------------------------------

local function priceTyped() return box.price:GetCopper() end
local function qtyTyped() return W.Number(box.qty) end
local function duration() return ns.db.sellDuration or 2 end

local function maxQty(s)
  if not s then return 0 end
  return s.commodity and s.count or #s.locs
end

-- The price to suggest: just under the cheapest auction that isn't yours,
-- or the same as yours if yours is cheapest; else from your scan.
local function suggested(s)
  local live = s.live
  if live and live.done then
    if live.mine and (not live.lowest or live.mine <= live.lowest) then return live.mine end
    if live.lowest then return math.max(1, live.lowest - (ns.db.undercut or 1)) end
  end
  local p = s.price
  if p and p.min then return math.max(1, p.min - (ns.db.undercut or 1)) end
  if p and p.market then return p.market end
end

-- Whether a vendor pays more than you'd get at this price, after the 5% cut.
local function vendorBeats(s, price) return s.vendor ~= nil and price ~= nil and price * 0.95 < s.vendor end

local function deposit(s, qty)
  if not s or not qty then return nil end
  local ok, d
  if s.commodity and C_AuctionHouse.CalculateCommodityDeposit then
    ok, d = pcall(C_AuctionHouse.CalculateCommodityDeposit, s.itemID, duration(), qty)
  elseif C_AuctionHouse.CalculateItemDeposit then
    ok, d = pcall(C_AuctionHouse.CalculateItemDeposit, s.locs[1], duration(), qty)
  end
  return ok and d or nil
end

function drawBox()
  if not box then return end
  local s = sel
  for _, l in ipairs(box.lines) do l:SetText("") end
  box.icon:SetShown(s ~= nil)
  box.price:SetShown(s ~= nil)
  box.qty:SetShown(s ~= nil)
  box.priceLabel:SetShown(s ~= nil)
  box.qtyLabel:SetShown(s ~= nil)
  box.max:SetShown(s ~= nil)
  box.duration:SetText(DURATIONS[duration()].text)
  panel.block:SetEnabled(s ~= nil)
  panel.block:SetText(s and isBlocked(s) and "Unblock item" or "Block item")
  if not s then
    box.name:SetText(gray("Pick an item from your bags"))
    box.from:SetText("")
    box.post:Disable()
    box.under:Disable()
    box.market:Disable()
    return
  end
  local name, quality = ns.ItemInfo(s.itemID)
  box.icon:SetTexture(s.icon)
  box.name:SetText(s.link or name or "")
  box.name:SetTextColor(ns.QualityColor(quality or s.quality))
  box.from:SetText(("You have %d%s"):format(s.count, s.commodity and "" or (#s.locs > 1 and (" (" .. #s.locs .. " auctions)") or "")))

  local live, p = s.live, s.price
  if not live or live.loading then
    box.lines[1]:SetText(gray("Checking the auction house..."))
  elseif live.err then
    box.lines[1]:SetText(gray("Couldn't check: " .. live.err))
  elseif live.lowest then
    box.lines[1]:SetText("Lowest now: " .. ns.Money(live.lowest)
      .. (live.mine and gray("\nYours: " .. ns.Money(live.mine)) or ""))
  else
    box.lines[1]:SetText(live.mine and ("Only yours, at " .. ns.Money(live.mine)) or "None for sale now")
  end
  if p then
    box.lines[2]:SetText(gray(("Your scan: lowest %s, market %s (%s)"):format(ns.Money(p.min), ns.Money(p.market), AS.Ago(p.t))))
  else
    box.lines[2]:SetText(gray("Not in your last scan"))
  end

  local price, qty = priceTyped(), qtyTyped()
  local warn = {}
  if price and qty then
    local d = deposit(s, qty)
    local get = math.floor(price * qty * 0.95)
    box.lines[3]:SetText(("You get %s when it sells"):format(ns.Money(get))
      .. gray(d and ("\nDeposit " .. ns.Money(d) .. ", back if it sells") or ""))
    if vendorBeats(s, price) then warn[#warn + 1] = "A vendor pays more: " .. ns.Money(s.vendor) .. " each" end
    if qty > maxQty(s) then warn[#warn + 1] = "You only have " .. maxQty(s) end
  elseif s.vendor then
    box.lines[3]:SetText(gray("A vendor pays " .. ns.Money(s.vendor) .. " each"))
  end
  if isBlocked(s) then warn[#warn + 1] = "You blocked this item. Unblock it to sell it." end
  if ns.db.postBlocked then warn[#warn + 1] = "The game blocked posting from an addon; use Blizzard's Sell tab." end
  box.lines[4]:SetText(#warn > 0 and red(table.concat(warn, "\n")) or "")

  box.post:SetText(posting and "Posting..." or "Post")
  box.post:SetEnabled(not posting and not isBlocked(s) and price ~= nil and price > 0 and qty ~= nil and qty <= maxQty(s))
  box.under:SetEnabled(suggested(s) ~= nil)
  box.market:SetEnabled(p ~= nil and p.market ~= nil)
end

local function setPrice(copper)
  box.price:SetCopper(copper)
  drawBox()
end

local function checkLive(s)
  local asked = { loading = true }
  s.live = asked
  local key
  local ok = pcall(function() key = C_AuctionHouse.GetItemKeyFromItem(s.locs[1]) end)
  if not ok or not key then key = Q.KeyFor(s.itemID) end
  Q.Listings(key, s.commodity, 1, function(rows, err)
    if sel and sel.live == asked then s = sel end -- the bags were read again meanwhile
    if err == Q.CANCELLED then
      if sel == s then s.live = nil; drawBox() end
      return
    end
    local live = { done = true, err = err }
    for _, r in ipairs(rows or {}) do
      if r.qty - r.own > 0 and not live.lowest then live.lowest = r.unit end
      if r.own > 0 and not live.mine then live.mine = r.unit end
    end
    s.live = live
    list:Draw()
    if sel ~= s then return end
    -- Fill in the price unless you've typed one since.
    if not box.priceEdited then setPrice(suggested(s)) else drawBox() end
  end)
end

function choose(e)
  sel = e
  list.selected = e
  list:Draw()
  box.priceEdited = false
  box.qty:SetText(tostring(maxQty(e)))
  setPrice(suggested(e))
  checkLive(e)
  drawBox()
end

local function finishPost(text)
  posting = nil
  if text then status(text) end
  drawBox()
end

local function doPost(s, price, qty)
  local loc
  for _, l in ipairs(s.locs) do
    if not C_Item or not C_Item.DoesItemExist or C_Item.DoesItemExist(l) then loc = l; break end
  end
  if not loc then return status("That item isn't in your bags any more.") end
  local args = s.commodity and { loc, duration(), qty, price } or { loc, duration(), qty, nil, price }
  local count = s.commodity and 4 or 5
  local fn = s.commodity and C_AuctionHouse.PostCommodity or C_AuctionHouse.PostItem
  local name = ns.ItemInfo(s.itemID) or "item"
  local mine = { text = ("Posted %d %s at %s each."):format(qty, name, ns.Money(price)) }
  posting = mine
  -- Straight from the click, before the page changes in any way.
  local ok, needsOK = pcall(fn, unpack(args, 1, count))
  if not ok then return finishPost("Couldn't post: " .. tostring(needsOK)) end
  if posting ~= mine then return end -- refused already
  -- Some posts need Blizzard's "are you sure" first; it shows its own box.
  if needsOK then
    local frame = AuctionHouseFrame and (s.commodity and AuctionHouseFrame.CommoditiesSellFrame or AuctionHouseFrame.ItemSellFrame)
    if frame and frame.CachePendingPost then pcall(frame.CachePendingPost, frame, unpack(args, 1, count)) end
  end
  drawBox()
  status(("Posting %d %s..."):format(qty, name))
  C_Timer.After(POST_WAIT, function()
    if posting == mine then finishPost("No answer from the server yet; check your auctions.") end
  end)
end

local function postClicked()
  local s, price, qty = sel, priceTyped(), qtyTyped()
  if not (s and price and qty) or posting or isBlocked(s) then return end
  local name = ns.ItemInfo(s.itemID) or "this"
  local doubts = {}
  if vendorBeats(s, price) then
    doubts[#doubts + 1] = ("A vendor pays %s each; this gets you %s after the cut."):format(ns.Money(s.vendor), ns.Money(price * 0.95))
  end
  local p = s.price
  if p and p.market and price < p.market * 0.5 then
    doubts[#doubts + 1] = ("That's under half its market value (%s)."):format(ns.Money(p.market))
  end
  if #doubts == 0 then return doPost(s, price, qty) end
  W.Confirm(("Post %d %s at %s each?\n\n%s"):format(qty, name, ns.Money(price), table.concat(doubts, "\n")),
    "Post anyway", function() if sel == s then doPost(s, price, qty) end end)
end

local function buildBox(b, width)
  box = b
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetSize(32, 32)
  b.icon:SetPoint("TOPLEFT", 4, -8)
  b.name = W.Label(b, "", "GameFontNormal")
  b.name:SetPoint("TOPLEFT", 42, -8)
  b.name:SetWidth(width - 46)
  b.from = W.Label(b, "")
  b.from:SetPoint("TOPLEFT", 4, -46)
  b.from:SetWidth(width - 8)

  b.priceLabel = W.Label(b, "Price each")
  b.priceLabel:SetPoint("TOPLEFT", 4, -72)
  b.price = W.MoneyEdit(b, function() drawBox() end, function()
    b.priceEdited = true
    drawBox()
  end)
  b.price:SetPoint("TOPLEFT", 66, -68)
  b.price:Tip("What you ask for one: gold, silver, copper. Tab goes to the next box.")

  b.qtyLabel = W.Label(b, "How many")
  b.qtyLabel:SetPoint("TOPLEFT", 4, -98)
  b.qty = W.Edit(b, 56, function() drawBox() end)
  b.qty:SetPoint("TOPLEFT", 74, -94)
  b.qty:SetNumeric(true)
  b.qty:SetScript("OnTextChanged", function() drawBox() end)
  b.max = W.Button(b, "All", 44, function()
    if sel then b.qty:SetText(tostring(maxQty(sel))); drawBox() end
  end)
  b.max:SetPoint("LEFT", b.qty, "RIGHT", 6, 0)

  local dl = W.Label(b, "Duration")
  dl:SetPoint("TOPLEFT", 4, -124)
  b.duration = W.Picker(b, width - 80, function() return DURATIONS end, function(value)
    ns.db.sellDuration = value
    drawBox()
  end)
  b.duration:SetPoint("TOPLEFT", 70, -120)

  b.lines = {}
  local y = -152
  for i = 1, 4 do
    local l = W.Label(b, "", i == 1 and "GameFontHighlight" or "GameFontHighlightSmall")
    l:SetPoint("TOPLEFT", 4, y)
    l:SetWidth(width - 8)
    b.lines[i] = l
    y = y - 38
  end

  local half = math.floor((width - 12) / 2)
  b.under = W.Button(b, "Undercut", half, function() if sel then setPrice(suggested(sel)); b.priceEdited = false end end)
  b.under:SetPoint("BOTTOMLEFT", 4, 38)
  W.Tip(b.under, function()
    return ("Just under the cheapest auction that isn't yours (by %s), or the same as yours if yours is cheapest.")
      :format(ns.Money(ns.db.undercut or 1))
  end)
  b.market = W.Button(b, "Market value", half, function()
    if sel and sel.price and sel.price.market then setPrice(sel.price.market); b.priceEdited = true end
  end)
  b.market:SetPoint("BOTTOMRIGHT", -4, 38)
  W.Tip(b.market, "The market value from your last scan.")

  b.post = W.Button(b, "Post", width - 8, postClicked)
  b.post:SetHeight(26)
  b.post:SetPoint("BOTTOMLEFT", 4, 6)
  W.Tip(b.post, "Puts it up for sale at this price. Blizzard keeps 5% when it sells.")
end

--------------------------------------------------------------------------------
-- The tab
--------------------------------------------------------------------------------

ns.AddPanel("sell", function(p)
  panel = p
  ns.Layout(p, true)
  p.count = W.Label(p.top, "", "GameFontHighlight")
  p.count:SetPoint("LEFT", 2, 0)
  p.count:SetPoint("RIGHT", 0, 0)
  p.count:SetWordWrap(false)

  local grayBox = W.Check(p.nav, "Gray items", function(on)
    ns.db.sellGray = on
    refreshList()
  end)
  grayBox:SetPoint("TOPLEFT", 6, -8)
  grayBox:SetChecked(ns.db.sellGray)
  W.Tip(grayBox, "Show poor quality items too. Most sell better to a vendor.")
  p.blockedBox = W.Check(p.nav, "Blocked items", function(on)
    ns.db.sellShowBlocked = on
    refreshList()
  end)
  p.blockedBox:SetPoint("TOPLEFT", 6, -30)
  p.blockedBox:SetChecked(ns.db.sellShowBlocked)
  W.Tip(p.blockedBox, "Show the items you've blocked, to unblock them.")
  p.block = W.Button(p.nav, "Block item", p.nav.inner.width - 4, function() toggleBlock(sel) end)
  p.block:SetPoint("TOPLEFT", 6, -58)
  W.Tip(p.block, "Keep the item you picked off this list, so you can't sell it by mistake: gear, tools, food. Or right-click it in the list. Each character has their own.")
  local intro = W.Label(p.nav, "What's in your bags that the auction house takes. Prices are from your last scan; picking an item checks the live price.\n\n|cff40ff40Green|r in Vendor: a vendor pays more than you'd get here.\n\nRight-click an item to block it.")
  intro:SetPoint("TOPLEFT", 8, -92)
  intro:SetWidth(p.nav.inner.width - 8)
  intro:SetTextColor(0.75, 0.75, 0.75)

  list = W.Table(p.list, p.list.inner, {
    { title = "Item", width = 0, icon = true, key = "name", value = function(e) return (ns.ItemInfo(e.itemID)) end },
    { title = "Have", width = 42, justify = "RIGHT", key = "count", desc = true, value = function(e) return e.count end },
    { title = "Lowest", width = 90, justify = "RIGHT", money = true, key = "lowest", desc = true, value = function(e) return e.price and e.price.min end },
    { title = "Vendor", width = 86, justify = "RIGHT", money = true, key = "vendor", desc = true, value = function(e) return e.vendor end },
    { title = "Total", width = 92, justify = "RIGHT", money = true, key = "total", desc = true, value = function(e) return e.total end },
  }, function(row, e)
    local name, quality = ns.ItemInfo(e.itemID)
    row.icon:SetTexture(e.icon or ns.Icon(e.itemID))
    row.cells[1]:SetText(isBlocked(e) and gray((name or "") .. " (blocked)") or name or gray("loading..."))
    row.cells[1]:SetTextColor(ns.QualityColor(quality or e.quality))
    row.cells[2]:SetText(e.count)
    row:Money(3, e.price and e.price.min, nil, gray("-"))
    -- Green: worth more at a vendor than at the price we'd suggest.
    row:Money(4, e.vendor, vendorBeats(e, suggested(e)) and "|cff40ff40" or nil, gray("-"))
    row:Money(5, e.total > 0 and e.total or nil, nil, gray("-"))
  end, function(e, button)
    if button == "RightButton" then return toggleBlock(e) end
    choose(e)
  end, "sell", { key = "total", desc = true })
  list:SetPoint("TOPLEFT", 4, -4)
  list.extraTooltip = function(tip, e)
    tip:AddLine(isBlocked(e) and "Right-click to unblock it." or "Right-click to block it: it won't be listed here again.", 0.6, 0.6, 0.6, true)
    if vendorBeats(e, suggested(e)) then
      tip:AddLine(("A vendor pays more: %s each, against %s from the auction house after its cut."):format(
        ns.Money(e.vendor), ns.Money(math.floor(suggested(e) * 0.95))), 0.25, 1, 0.25, true)
    end
  end

  local b = CreateFrame("Frame", nil, p.box)
  b:SetPoint("TOPLEFT", 4, -4)
  b:SetPoint("BOTTOMRIGHT", -4, 4)
  buildBox(b, p.box.inner.width)
  refreshList()
end)

ns.On("TabShown", function(key) if key == "sell" then refreshList(true) end end)

-- Bags change after posting, looting, moving things: redraw a moment later.
local queued
local function soon()
  if queued or not (panel and panel:IsVisible()) then return end
  queued = true
  C_Timer.After(0.2, function() queued = false; refreshList(true) end)
end
ns.Listen("BAG_UPDATE_DELAYED", soon)
ns.On("ItemInfo", function()
  if not (panel and panel:IsVisible()) then return end
  list:Resort()
end)

-- How a post went.
ns.Listen("AUCTION_HOUSE_AUCTION_CREATED", function()
  if posting then finishPost(posting.text) end
  soon()
end)
ns.Listen("AUCTION_MULTISELL_UPDATE", function(done, total)
  if posting then status(("Posting %d of %d..."):format(done or 0, total or 0)) end
end)
ns.Listen("AUCTION_MULTISELL_COMPLETE", function() if posting then finishPost(posting.text) end end)
ns.Listen("AUCTION_MULTISELL_FAILURE", function() if posting then finishPost("Posting stopped part way.") end end)
ns.Listen("UI_ERROR_MESSAGE", function(_, msg)
  if posting and msg then finishPost(msg) end
end)

local function blocked(addon, fn)
  if addon ~= "AuctionSage" or not tostring(fn or ""):find("Post") then return end
  ns.db.postBlocked = true
  finishPost("The game refused to let an addon post this. Use Blizzard's Sell tab.")
end
ns.Listen("ADDON_ACTION_BLOCKED", blocked)
ns.Listen("ADDON_ACTION_FORBIDDEN", blocked)

ns.On("Closed", function()
  posting = nil
  sel = nil
  W.HideConfirm()
end)
