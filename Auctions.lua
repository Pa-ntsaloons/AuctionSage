-- The Sage Auctions tab: your auctions, whether someone has listed the same
-- thing for less, and cancelling.
local _, ns = ...
local AS = AuctionSageLib
local W, Q = ns.W, ns.Query

local FRESH = 300 -- seconds a live price check counts before Cancel undercut checks again
local SOLD = 1 -- Enum.AuctionStatus.Sold: waiting for the mail

local panel, list
local auctions = {}   -- yours, as the server last said
local checks = {}     -- live lowest price by item: [keyString] = { lowest, done }
local going = {}      -- cancels sent, by auction ID, until the list says they are gone
local checking        -- the price check going through your auctions
local sel
local refused         -- the game refused a cancel this session

local function gray(text) return "|cff999999" .. text .. "|r" end
local function status(text) if panel then panel.status:SetText(text or "") end end

local function keyString(k)
  return ("%d:%d:%d:%d"):format(k.itemID or 0, k.itemLevel or 0, k.itemSuffix or 0, k.battlePetSpeciesID or 0)
end

local function isCommodity(a)
  local info = Q.KeyInfo(a.itemKey)
  if info then return info.isCommodity end
  return select(5, ns.ItemFacts(a.itemID)) or false
end

-- What an auction's row says about its price, and its color.
local function standing(a)
  if a.status == SOLD then return "Sold", 0.25, 1, 0.25 end
  if going[a.auctionID] then return "Cancelling...", 0.6, 0.6, 0.6 end
  if a.bidder then return "Has a bid", 1, 0.82, 0 end
  local c = checks[a.key]
  if c and c.failed then return "Couldn't check", 0.6, 0.6, 0.6 end
  if c and c.done then
    if not c.lowest or not a.unit or a.unit <= c.lowest then return "Lowest", 0.25, 1, 0.25 end
    return "Undercut", 1, 0.3, 0.3
  end
  if c then return "Checking...", 0.6, 0.6, 0.6 end
  -- Before a live check: your last scan, which includes your own auction.
  local p = AS.GetPrice(a.itemID)
  if p and a.unit and p.min < a.unit then return "Maybe undercut", 1, 0.6, 0.3 end
  return "", 1, 1, 1
end

-- For sorting: what needs you first.
local RANK = { Undercut = 1, ["Maybe undercut"] = 2, ["Checking..."] = 3, ["Cancelling..."] = 3, ["Couldn't check"] = 4, [""] = 4, Lowest = 5, ["Has a bid"] = 6, Sold = 7 }
local BAND = { [0] = 900, 5400, 25200, 90000 } -- Blizzard's rough time left, in seconds

-- Whether every auction still up has had a live price check lately.
local function fresh()
  for _, a in ipairs(auctions) do
    local c = checks[a.key]
    if a.status ~= SOLD and not (c and c.done and GetTime() - c.t < FRESH) then return false end
  end
  return true
end

local function afterCut(copper) return math.floor(copper * 0.95) end

local function draw(keepOffset)
  if not panel then return end
  local under, total, nSold, sold = 0, 0, 0, 0
  for _, a in ipairs(auctions) do
    if standing(a) == "Undercut" then under = under + 1 end
    if a.status == SOLD then
      nSold, sold = nSold + 1, sold + (a.soldFor or 0)
    elseif a.unit then
      total = total + a.unit * a.qty
    end
  end
  if sel then
    local still
    for _, a in ipairs(auctions) do if a.auctionID == sel.auctionID then still = a end end
    sel = still
  end
  list.selected = sel
  list:SetItems(auctions, keepOffset)
  panel.count:SetText(("%d auction%s"):format(#auctions, #auctions == 1 and "" or "s")
    .. (nSold > 0 and ("  |cff40ff40%d sold for %s|r"):format(nSold, ns.Money(afterCut(sold))) or "")
    .. (total > 0 and gray(("  %s if %s"):format(ns.Money(afterCut(total)), nSold > 0 and "the rest sell" or "they all sell")) or "")
    .. (under > 0 and ("|cffff5050, %d undercut|r"):format(under) or ""))
  local tip = {}
  if nSold > 0 then tip[#tip + 1] = ("Sold for %s before Blizzard's 5%% cut."):format(ns.Money(sold)) end
  if total > 0 then tip[#tip + 1] = ("Still up for %s before the cut."):format(ns.Money(total)) end
  panel.countTip.text = table.concat(tip, "\n")
  panel.cancel:SetEnabled(refused or (sel ~= nil and sel.status ~= SOLD))
  panel.cancel:SetText(refused and "Blizzard's list" or "Cancel auction")
  panel.cancelUnder:SetEnabled(#auctions > nSold and not checking and not refused)
  panel.cancelUnder:SetText(checking and "Checking..." or under > 0 and fresh() and ("Cancel next (%d)"):format(under) or "Cancel undercut")
end

local function read()
  auctions = {}
  for i = 1, C_AuctionHouse.GetNumOwnedAuctions() or 0 do
    local info = C_AuctionHouse.GetOwnedAuctionInfo(i)
    if info and info.itemKey then
      local qty = math.max(1, info.quantity or 1)
      local a = {
        auctionID = info.auctionID, itemKey = info.itemKey, itemID = info.itemKey.itemID,
        key = keyString(info.itemKey), link = info.itemLink, qty = qty, status = info.status,
        seconds = info.timeLeftSeconds, band = info.timeLeft, bidder = info.bidder, bid = info.bidAmount,
        buyout = info.buyoutAmount,
      }
      -- The price is for one, except for what has sold: that's for all of it.
      if a.status == SOLD then
        a.soldFor = info.buyoutAmount or info.bidAmount
        a.unit = a.soldFor and math.ceil(a.soldFor / qty)
      elseif info.buyoutAmount then
        a.unit = info.buyoutAmount
      end
      auctions[#auctions + 1] = a
    end
  end
  draw(true)
end

local function query()
  status("Asking for your auctions...")
  Q.Send(function()
    C_AuctionHouse.QueryOwnedAuctions({})
  end)
end

-- Looks up the cheapest auction that isn't yours, one item at a time.
local function checkPrices()
  local todo, seen = {}, {}
  for _, a in ipairs(auctions) do
    if a.status ~= SOLD and not seen[a.key] then
      seen[a.key] = true
      todo[#todo + 1] = a
      checks[a.key] = { done = false }
    end
  end
  local mine = {}
  checking = mine
  local i = 0
  local function nextOne()
    if checking ~= mine then return end
    i = i + 1
    local a = todo[i]
    if not a then
      checking = nil
      draw(true)
      C_Timer.After(FRESH + 1, function() if panel:IsVisible() then draw(true) end end)
      local under = 0
      for _, x in ipairs(auctions) do if standing(x) == "Undercut" then under = under + 1 end end
      return status(("Checked %d item%s: %s"):format(#todo, #todo == 1 and "" or "s", under == 0 and "none undercut."
        or refused and under .. " undercut." or under .. " undercut. Click Cancel next once for each."))
    end
    status(("Checking prices: %d of %d"):format(i, #todo))
    draw(true)
    Q.Listings(a.itemKey, isCommodity(a), 1, function(rows, err)
      if checking ~= mine then return end
      local c = { done = true, t = GetTime(), failed = not rows }
      if err == Q.CANCELLED then
        checks[a.key] = nil
        checking = nil
        draw(true)
        return status("Price check stopped by another search.")
      end
      for _, r in ipairs(rows or {}) do
        if r.qty - r.own > 0 then c.lowest = r.unit; break end
      end
      checks[a.key] = c
      nextOne()
    end)
  end
  if #todo == 0 then checking = nil; return draw(true) end
  nextOne()
end

-- Straight from a click, and one for each click: the game wants that.
local function sendCancel(a)
  C_AuctionHouse.CancelAuction(a.auctionID) -- first thing, or the game may refuse
  if refused then return end
  local id = a.auctionID
  going[id] = true
  draw(true)
  status("Cancelling " .. (ns.ItemInfo(a.itemID) or "it") .. "...")
  C_Timer.After(10, function() -- still there: it didn't work
    if not going[id] then return end
    going[id] = nil
    if panel:IsVisible() then draw(true) end
  end)
end

-- atOnce: without asking, unless cancelling costs money.
local function cancel(a, atOnce)
  if not a or a.status == SOLD or going[a.auctionID] then return end
  if C_AuctionHouse.CanCancelAuction and not C_AuctionHouse.CanCancelAuction(a.auctionID) then
    return status("That auction can't be cancelled.")
  end
  if C_AuctionHouse.IsThrottledMessageSystemReady and not C_AuctionHouse.IsThrottledMessageSystemReady() then
    return status("The auction house is still busy. Click again in a moment.")
  end
  local cost = C_AuctionHouse.GetCancelCost and C_AuctionHouse.GetCancelCost(a.auctionID) or 0
  if atOnce and cost == 0 then return sendCancel(a) end
  local text = ("Cancel your %d %s?\n\nYou don't get the deposit back."):format(a.qty, ns.ItemInfo(a.itemID) or "this")
  if cost > 0 then text = text .. "\nSomeone has bid on it: cancelling costs " .. ns.Money(cost) .. "." end
  W.Confirm(text, "Cancel auction", function() sendCancel(a) end)
end

-- Uncovers Blizzard's view. Its tab has to be clicked by you: an addon
-- switching it would stop you using items from your bags.
local function blizzardList()
  ns.LeaveTabs(true)
  AS.Print("Click Blizzard's Auctions tab, pick the auction and click Cancel Auction.")
end

-- The first click checks live prices; each one after cancels an auction.
local function cancelNextUndercut()
  if checking then return end
  if not fresh() then return checkPrices() end
  for _, a in ipairs(list.items) do -- from the top, as shown
    if standing(a) == "Undercut" then return cancel(a, true) end
  end
  checkPrices()
end

ns.AddPanel("auctions", function(p)
  panel = p
  ns.Layout(p)
  p.count = W.Label(p.top, "", "GameFontHighlight")
  p.count:SetPoint("LEFT", 2, 0)
  p.count:SetPoint("RIGHT", -146, 0)
  p.count:SetWordWrap(false)
  p.countTip = CreateFrame("Frame", nil, p.top)
  p.countTip:SetAllPoints(p.count)
  p.countTip:EnableMouse(true)
  p.countTip:SetScript("OnEnter", function(self)
    if (self.text or "") == "" then return end
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT", 160, 0)
    GameTooltip:SetText(self.text, 1, 1, 1, 1, true)
    GameTooltip:Show()
  end)
  p.countTip:SetScript("OnLeave", function() GameTooltip:Hide() end)

  local function sideButton(text, y, fn, tip)
    local b = W.Button(p.nav, text, p.nav.inner.width - 4, fn)
    b:SetPoint("TOPLEFT", 6, y)
    W.Tip(b, tip)
    return b
  end
  p.refresh = W.Button(p.top, "Refresh", 120, query)
  p.refresh:SetPoint("RIGHT", -18, 0) -- right under the scan button
  W.Tip(p.refresh, "Ask the server for your auctions again.")
  sideButton("Check prices", -8, checkPrices,
    "Looks up the cheapest auction that isn't yours for each item, to see which are undercut.")
  p.cancel = sideButton("Cancel auction", -46, function()
    if refused then blizzardList() else cancel(sel) end
  end, "Cancel the auction you picked.")
  p.cancelUnder = sideButton("Cancel undercut", -72, cancelNextUndercut,
    "The first click checks live prices. After that, each click cancels one undercut auction, without asking. You don't get deposits back.")

  list = W.Table(p.list, p.list.inner, {
    { title = "Item", width = 0, icon = true, key = "name", value = function(a) return (ns.ItemInfo(a.itemID)) end },
    { title = "Your price each", width = 116, justify = "RIGHT", money = true, key = "price", desc = true, value = function(a) return a.unit end },
    { title = "Lowest now", width = 104, justify = "RIGHT", money = true, key = "lowest", desc = true, value = function(a)
      return checks[a.key] and checks[a.key].lowest
    end },
    { title = "Time left", width = 78, justify = "RIGHT", key = "time", value = function(a)
      return a.status ~= SOLD and (a.seconds or BAND[a.band or -1]) or nil
    end },
    { title = "Status", width = 116, key = "status", value = function(a) return RANK[(standing(a))] end },
  }, function(row, a)
    local name, quality = ns.ItemInfo(a.itemID)
    row.icon:SetTexture(ns.Icon(a.itemID))
    row.cells[1]:SetText(name and ("%s (%d)"):format(name, a.qty) or gray("loading..."))
    row.cells[1]:SetTextColor(ns.QualityColor(quality))
    row.icon:SetDesaturated(a.status == SOLD)
    row.icon:SetAlpha(a.status == SOLD and 0.6 or 1)
    if a.status == SOLD then -- as in Blizzard's list
      row.cells[1]:SetText(("|cff40ff40Sold:|r %s (%d)"):format(name or "loading...", a.qty))
      row.cells[1]:SetTextColor(0.6, 0.6, 0.6)
      row:Money(2, nil, nil, gray("Incoming:"))
      row:Money(3, a.soldFor and afterCut(a.soldFor), nil, gray("-"))
      row.cells[4]:SetText(a.seconds and gray(ns.TimeLeft(a.seconds)) or "")
      row.cells[5]:SetText("") -- the name says it
      return
    end
    row:Money(2, a.unit, nil, gray("bid only"))
    local c = checks[a.key]
    row:Money(3, c and c.done and c.lowest or nil, nil, gray(c and c.done and "only yours" or "-"))
    row.cells[4]:SetText(ns.TimeLeft(a.seconds, a.band))
    local text, r, g, b = standing(a)
    row.cells[5]:SetText(text)
    row.cells[5]:SetTextColor(r, g, b)
  end, function(a)
    if IsShiftKeyDown() then
      if refused then return blizzardList() end
      return cancel(a, true)
    end
    sel = a
    draw(true)
  end, "auctions", { key = "name" })
  list.isFirst = function(a) return a.status == SOLD end
  list.extraTooltip = function(tip, a)
    if a.status == SOLD then
      if a.soldFor then tip:AddLine(("Sold for %s. You get %s after Blizzard's 5%% cut."):format(ns.Money(a.soldFor), ns.Money(afterCut(a.soldFor))), 0.25, 1, 0.25, true) end
      if a.seconds then tip:AddLine(("The money is in your mailbox in about %s."):format(ns.TimeLeft(a.seconds)), 0.25, 1, 0.25, true) end
      return
    end
    if not refused then tip:AddLine("Shift-click to cancel this auction, without asking.", 0.25, 1, 0.25, true) end
  end
  list:SetPoint("TOPLEFT", 4, -4)
  draw()
end)

ns.On("TabShown", function(key) if key == "auctions" then query() end end)

ns.Listen("OWNED_AUCTIONS_UPDATED", function()
  if not panel then return end
  read()
  if not checking then status("") end
end)
ns.Listen("AUCTION_CANCELED", function()
  status("Cancelled.")
  if panel and panel:IsVisible() then query() end
end)
ns.Listen("AUCTION_HOUSE_AUCTION_CREATED", function()
  if panel and panel:IsVisible() then query() end
end)
ns.On("ItemInfo", function() if panel and panel:IsVisible() then list:Resort() end end)

-- The game can refuse a cancel that comes from an addon. Blizzard's own
-- list still works, so the button leads there for the rest of the session.
local function blocked(addon, fn)
  if addon ~= "AuctionSage" or not tostring(fn or ""):find("CancelAuction") then return end
  refused = true
  going = {}
  if not panel then return end
  draw(true)
  status("The game refused the cancel. Click Blizzard's list, then its Auctions tab, to cancel there.")
end
ns.Listen("ADDON_ACTION_BLOCKED", blocked)
ns.Listen("ADDON_ACTION_FORBIDDEN", blocked)

ns.On("Closed", function()
  checking = nil
  checks, going = {}, {}
  sel = nil
end)
