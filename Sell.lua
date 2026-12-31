-- The Sage Sell tab, like Auctionator's: what you're selling on top, your bags
-- below it on the left, and what's listed for that item on the right.
local _, ns = ...
local AS = AuctionSageLib
local W, Q = ns.W, ns.Query

local POST_WAIT = 10 -- seconds to wait for the server to say a post worked
-- WoW Forever's auctions last 2, 8 or 24 hours; retail's 12, 24 or 48.
local FOREVER = WOW_PROJECT_CAMELOT ~= nil and WOW_PROJECT_ID == WOW_PROJECT_CAMELOT
local DURATIONS = {}
for i, hours in ipairs(FOREVER and { 2, 8, 24 } or { 12, 24, 48 }) do DURATIONS[i] = hours end

local panel, list, box -- list: your bags; box: the form on top
local items = {}  -- what's in your bags, grouped
local sel         -- the item in the sell box
local posting     -- the post waiting for the server

local getItemInfo = C_Item and C_Item.GetItemInfo or GetItemInfo
local instant = C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant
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
  local _, _, sell = ns.ItemFacts(e.itemID)
  return sell and sell > 0 and sell or nil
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
-- link, icon, quality, count, stack (the largest), commodity, locs, price,
-- vendor, total }.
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
              quality = info.quality, count = 0, stack = 1, commodity = commodity, locs = {} }
            byKey[key] = e
            out[#out + 1] = e
          end
          e.count = e.count + (info.stackCount or 1)
          e.stack = math.max(e.stack, info.stackCount or 1)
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

local drawBox, choose, maxQty, qtyTyped

-- The setting. With your bags off this page, blocked items can still be put in
-- the form, as there's nowhere else to unblock them.
local function showsBags() return ns.db.sellBags ~= false end
local function showsBlocked() return ns.db.sellShowBlocked or not showsBags() end
local FIELD_W = 134 -- the form's fields

local function refreshList()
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
      if e.key == sel.key and (showsBlocked() or not isBlocked(e)) then again = e end
    end
    if again then
      again.live = sel.live
      -- Fewer left than you were selling: all that's left.
      local most = maxQty(again)
      if most < maxQty(sel) and (qtyTyped() or 0) > most then box.qty:SetText(tostring(most)) end
      sel = again
    else
      sel = nil
    end
  end
  list:SetItems(shown)
  local n = #shown - (ns.db.sellShowBlocked and nBlocked or 0)
  panel.blockedBox.label:SetText(("Blocked items (%d)"):format(nBlocked))
  panel.count:SetText(("%d item%s you can sell"):format(n, n == 1 and "" or "s")
    .. (worth > 0 and gray("\nworth about " .. ns.Money(worth)) or ""))
  drawBox()
end

local function toggleBlock(e)
  if not e then return status("Pick an item first, or shift-click it in your bags.") end
  local name, set, key = ns.ItemInfo(e.itemID) or "That item", blockedItems(), blockKey(e)
  if set[key] then set[key] = nil else set[key] = e.itemID end
  refreshList()
  status(set[key] and (name .. (showsBags() and " is blocked. Tick Blocked items to see it again." or " is blocked.")) or (name .. " is back on the list."))
end

--------------------------------------------------------------------------------
-- The form
--------------------------------------------------------------------------------

local function priceTyped() return box.price:GetCopper() end
function qtyTyped() return W.Number(box.qty) end
local function duration() return ns.db.sellDuration or 2 end

function maxQty(s)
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
  if not (box and box.prices) then return end
  local s = sel
  box.icon:SetShown(s ~= nil)
  box.noItem:SetShown(s == nil)
  for i, r in ipairs(box.durations) do r:SetChecked(i == duration()) end
  box.max:SetEnabled(s ~= nil)
  box.block:SetEnabled(s ~= nil)
  box.block:SetText(s and isBlocked(s) and "Unblock item" or "Block item")
  local live, p = s and s.live, s and s.price
  local rows = live and live.rows or nil
  if box.prices.raw ~= rows then box.prices:SetItems(rows or {}); box.prices.raw = rows end
  for _, v in ipairs({ box.deposit, box.total, box.get }) do v:SetText(gray("-")) end
  box.market:SetShown(ns.ShowsMarket())
  box.refresh:SetEnabled(s ~= nil and not (live and live.loading))
  local n = 0
  for _, r in ipairs(rows or {}) do n = n + r.qty end
  -- A + when there are more, which weren't read.
  box.available:SetText(n > 0 and ("%d%s available"):format(n, live.full and "" or "+") or "")
  box.under:SetWidth(ns.ShowsMarket() and 74 or FIELD_W)
  if not s then
    box.name:SetText(gray(showsBags() and "Pick an item, or drop one here" or "Right-click an item in your bags, or drop one here"))
    box.notes:SetText("")
    box.empty:SetText("")
    box.price:SetCopper(nil)
    if W.Text(box.qty) ~= "" then box.qty:SetText("") end
    box.post:Disable()
    box.under:Disable()
    box.market:Disable()
    return
  end
  local name, quality = ns.ItemInfo(s.itemID)
  box.icon:SetTexture(s.icon)
  box.name:SetText(name or s.link or "")
  box.name:SetTextColor(ns.QualityColor(quality or s.quality))
  box.empty:SetText((not live or live.loading) and gray("Checking the auction house...")
    or live.err and gray("Couldn't check: " .. live.err) or #(rows or {}) == 0 and "None for sale now" or "")

  local price, qty = priceTyped(), qtyTyped()
  local facts, warn = {}, {}
  if p and not ns.ShowsMarket() then
    facts[1] = gray("Scanned " .. AS.Ago(p.t))
  elseif p and p.market and p.market > 0 then
    facts[1] = (price and ns.ShareText(price / p.market * 100) .. gray(" of ") or "") .. gray(("market value %s, scanned %s"):format(ns.Money(p.market), AS.Ago(p.t)))
  else
    facts[1] = gray("Not in your last scan")
  end
  if s.vendor then facts[2] = gray("A vendor pays " .. ns.Money(s.vendor) .. " each") end
  if price and qty then
    local d = deposit(s, qty)
    box.deposit:SetText(d and ns.Money(d) or gray("-"))
    box.total:SetText(ns.Money(price * qty))
    box.get:SetText(ns.Money(math.floor(price * qty * 0.95)))
    if vendorBeats(s, price) then warn[#warn + 1] = "A vendor pays more than you'd get" end
    if qty > maxQty(s) and not posting then warn[#warn + 1] = "You only have " .. maxQty(s) end
  end
  if isBlocked(s) then warn[#warn + 1] = "You blocked this item. Unblock it to sell it" end
  if ns.db.postBlocked then warn[#warn + 1] = "The game blocked posting from an addon; use Blizzard's Sell tab" end
  box.notes:SetText((#warn > 0 and red(table.concat(warn, ".\n") .. ".") .. "\n" or "") .. table.concat(facts, "\n"))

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
  Q.Listings(key, s.commodity, 100, function(rows, err, full)
    if sel and sel.live == asked then s = sel end -- the bags were read again meanwhile
    if err == Q.CANCELLED then
      if sel == s then s.live = nil; drawBox() end
      return
    end
    local live = { done = true, err = err, rows = rows, full = full }
    for _, r in ipairs(rows or {}) do
      if r.qty - r.own > 0 and not live.lowest then live.lowest = r.unit end
      if r.own > 0 and not live.mine then live.mine = r.unit end
    end
    s.live = live
    list:Draw() -- a vendor may pay more now
    if sel ~= s then return end
    -- Fill in the price unless you've typed one since.
    if not box.priceEdited then setPrice(suggested(s)) else drawBox() end
  end)
end

-- stack: how many are in the one you picked; without it, the largest you have.
-- Like Blizzard's page, that's how many to sell, unless the setting says all.
function choose(e, stack)
  sel = e
  box.prices.selected = nil
  list:Draw()
  box.priceEdited = false
  local most = maxQty(e)
  box.qty:SetText(tostring(ns.db.sellMax and most or e.commodity and math.min(stack or e.stack, most) or 1))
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
  mine.heard = GetTime()
  local function check()
    if posting ~= mine then return end
    local left = mine.heard + POST_WAIT - GetTime()
    if left > 0 then return C_Timer.After(left, check) end
    finishPost("No answer from the server yet; check your auctions.")
  end
  C_Timer.After(POST_WAIT, check)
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
    doubts[#doubts + 1] = ("That's under half %s (%s)."):format(ns.ShowsMarket() and "its market value" or "the usual price when scanned", ns.Money(p.market))
  end
  if #doubts == 0 then return doPost(s, price, qty) end
  W.Confirm(("Post %d %s at %s each?\n\n%s"):format(qty, name, ns.Money(price), table.concat(doubts, "\n")),
    "Post anyway", function() if sel == s then doPost(s, price, qty) end end)
end

-- A click on a listing: just under it, or the same as it if it's yours.
local function matchListing(r)
  if not sel then return end
  box.prices.selected = r
  box.prices:Draw()
  box.priceEdited = true
  setPrice(r.own >= r.qty and r.unit or math.max(1, r.unit - (ns.db.undercut or 1)))
end

-- Puts an item from your bags in the frame.
local function pick(itemID, link, stack)
  local found
  for _, e in ipairs(readBags()) do
    if e.itemID == itemID and (not found or e.link == link) then found = e end
  end
  if not found then return status("You can't sell that at the auction house.") end
  if isBlocked(found) and showsBags() then return status("You blocked that item. Show blocked items to unblock it.") end
  status("")
  choose(found, stack)
end

-- The frame works like Blizzard's: drop an item on it, or right-click to empty it.
local function dropItem(_, button)
  local kind, itemID, link = GetCursorInfo()
  if not kind and sel and W.TryOn(sel.itemID, sel.link) then return end
  if kind == "item" then
    local loc = C_Cursor and C_Cursor.GetCursorItem and C_Cursor.GetCursorItem()
    local info = loc and loc.GetBagAndSlot and loc:GetBagAndSlot() and C_Container.GetContainerItemInfo(loc:GetBagAndSlot())
    ClearCursor() -- puts it back in your bags
    pick(itemID, link, info and info.itemID == itemID and info.stackCount or nil)
  elseif button == "RightButton" and sel then
    sel = nil
    box.prices.selected = nil
    GameTooltip:Hide()
    list:Draw()
    drawBox()
  end
end

-- Emptying our frame empties Blizzard's Sell form too: right-clicking an item in
-- your bags puts it in both. Addon code mustn't clear that form (using items from
-- your bags would be blocked afterwards), but your own click may press its item
-- button, through the game's secure buttons. A left-click there lifts the item
-- out, onto the cursor. Our button lies over the frame only while your mouse is
-- there and Blizzard's form holds something. It isn't attached to our page, as
-- the game would then stop the page from closing in combat.
local cover

local function blizzItem()
  for _, name in ipairs({ "ItemSellFrame", "CommoditiesSellFrame", "WoWTokenSellFrame" }) do
    local form = AuctionHouseFrame and AuctionHouseFrame[name]
    local display = form and form.ItemDisplay
    if display and display.GetItemLocation and display:GetItemLocation() then return display end
  end
end

local function hideCover()
  if cover and cover:IsShown() and not InCombatLockdown() then cover:Hide() end
end

local function buildCover(head)
  local press = CreateFrame("Button", "AuctionSageLiftItem", UIParent, "SecureActionButtonTemplate")
  press:Hide()
  press:SetAttribute("useOnKeyDown", false)
  press:SetAttribute("*type1", "click")
  cover = CreateFrame("Button", "AuctionSageEmptyItem", UIParent, "SecureActionButtonTemplate")
  cover:Hide()
  cover:SetFrameStrata("HIGH")
  cover:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  cover:SetAttribute("useOnKeyDown", false)
  cover:SetAttribute("*type2", "macro")
  cover:SetScript("PreClick", function(self, button)
    if InCombatLockdown() then return end
    local display = button == "RightButton" and not GetCursorInfo() and not IsModifiedClick() and blizzItem() or nil
    self.lifts = display ~= nil
    press:SetAttribute("*clickbutton1", display)
    self:SetAttribute("*macrotext2", display and "/click AuctionSageLiftItem LeftButton" or "")
  end)
  cover:SetScript("PostClick", function(self, button)
    if self.lifts then
      self.lifts = false
      ClearCursor() -- the item goes back to your bags
    end
    dropItem(self, button)
    if not blizzItem() then hideCover() end
  end)
  cover:SetScript("OnReceiveDrag", dropItem)
  cover:SetScript("OnEnter", function(self) if sel then list:Tooltip(self, sel) end end)
  cover:SetScript("OnLeave", function() GameTooltip:Hide(); hideCover() end)
  head:HookScript("OnHide", hideCover)
end

local function showCover(head)
  if InCombatLockdown() or not blizzItem() then return end
  if not cover then buildCover(head) end
  local left, bottom = head:GetLeft(), head:GetBottom()
  if not (left and bottom) then return end
  local scale = head:GetEffectiveScale() / UIParent:GetEffectiveScale()
  cover:ClearAllPoints()
  cover:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", left * scale, bottom * scale)
  cover:SetSize(head:GetWidth() * scale, head:GetHeight() * scale)
  cover:Show()
end

ns.Listen("PLAYER_REGEN_DISABLED", hideCover) -- comes just before combat locks it

-- An item right-clicked in your real bags: see Tabs.lua.
function ns.SellFromBag(bag, slot)
  local info = C_Container.GetContainerItemInfo(bag, slot)
  if info and info.itemID then pick(info.itemID, info.hyperlink, info.stackCount) end
end

-- One column, read from top to bottom like Blizzard's: the item, how many, the
-- price, how long, what you get, Post.
local FIELD_X, EDGE = 88, 8
local Y = { qty = -84, price = -116, buttons = -141, duration = -177, deposit = -211, total = -233, get = -255, post = -286, notes = -326 }

local function buildForm(b)
  box = b
  local width = b.inner.width + 8
  -- The item, framed like on Blizzard's pages, with the emblem while it's empty.
  local head = CreateFrame("Button", nil, b)
  head:SetPoint("TOPLEFT", EDGE, -EDGE)
  head:SetSize(width - 2 * EDGE, 60)
  local back = head:CreateTexture(nil, "BACKGROUND")
  back:SetAllPoints()
  if not W.Atlas(back, "auctionhouse-itemheaderframe") then back:SetColorTexture(0, 0, 0, 0.35) end
  b.noItem = head:CreateTexture(nil, "ARTWORK")
  b.noItem:SetSize(44, 44)
  b.noItem:SetPoint("LEFT", 10, 0)
  if not W.Atlas(b.noItem, "auctionhouse-itemicon-empty") then b.noItem:SetColorTexture(0, 0, 0, 0.5) end
  b.icon = head:CreateTexture(nil, "ARTWORK")
  b.icon:SetAllPoints(b.noItem)
  b.name = W.Label(head, "", "GameFontNormal")
  b.name:SetPoint("LEFT", 62, 0)
  b.name:SetSize(width - 2 * EDGE - 62 - 8, 44) -- long names take a second line
  b.name:SetJustifyV("MIDDLE")
  head:SetScript("OnEnter", function(self)
    if sel then list:Tooltip(self, sel) end
    showCover(self)
  end)
  head:SetScript("OnLeave", function() GameTooltip:Hide() end)
  head:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  head:SetScript("OnReceiveDrag", dropItem)
  head:SetScript("OnClick", dropItem)
  b.head = head

  local function caption(text, y)
    local l = W.Label(b, text, "GameFontNormalSmall")
    l:SetPoint("TOPRIGHT", b, "TOPLEFT", FIELD_X - 8, y)
  end
  caption("Quantity", Y.qty - 5)
  b.qty = W.Edit(b, 56, function() drawBox() end)
  b.qty:SetPoint("TOPLEFT", FIELD_X + 5, Y.qty)
  b.qty:SetNumeric(true)
  b.qty:SetScript("OnTextChanged", function() drawBox() end)
  b.max = W.Button(b, "Max", 62, function()
    if sel then b.qty:SetText(tostring(maxQty(sel))); drawBox() end
  end)
  b.max:SetPoint("TOPLEFT", FIELD_X + FIELD_W - 62, Y.qty + 1)

  caption("Unit price", Y.price - 5)
  b.price = W.MoneyEdit(b, function() drawBox() end, function()
    b.priceEdited = true
    drawBox()
  end)
  b.price:SetPoint("TOPLEFT", FIELD_X, Y.price)
  b.price:Tip("What you ask for one: gold, silver, copper. Tab goes to the next box.")
  b.under = W.Button(b, "Undercut", FIELD_W, function()
    if not sel then return end
    b.prices.selected = nil
    b.prices:Draw()
    b.priceEdited = false
    setPrice(suggested(sel))
  end)
  b.under:SetPoint("TOPLEFT", FIELD_X, Y.buttons)
  W.Tip(b.under, function()
    return ("Just under the cheapest auction that isn't yours (by %s), or the same as yours if yours is cheapest.")
      :format(ns.Money(ns.db.undercut or 1))
  end)
  b.market = W.Button(b, "Market value", 94, function()
    if sel and sel.price and sel.price.market then b.priceEdited = true; setPrice(sel.price.market) end
  end)
  b.market:SetPoint("LEFT", b.under, "RIGHT", 2, 0)
  W.Tip(b.market, "The market value from your last scan.")

  caption("Duration", Y.duration - 3)
  b.durations = {}
  for i, hours in ipairs(DURATIONS) do
    local r = W.Radio(b, hours .. "h", function()
      ns.db.sellDuration = i
      drawBox()
    end)
    r:SetPoint("TOPLEFT", FIELD_X + 2 + (i - 1) * 52, Y.duration)
    b.durations[i] = r
  end

  local function sum(text, y, tip)
    caption(text, y)
    local value = W.Label(b, "")
    value:SetPoint("TOPLEFT", FIELD_X + 4, y)
    local over = CreateFrame("Frame", nil, b)
    over:SetPoint("TOPLEFT", 16, y + 3)
    over:SetSize(width - 32, 20)
    over:EnableMouse(true)
    W.Tip(over, tip)
    return value
  end
  b.deposit = sum("Deposit", Y.deposit, "You get this back if it sells.")
  b.total = sum("Total", Y.total, "What buyers pay for all of it.")
  b.get = sum("You get", Y.get, "What's left after Blizzard's 5%.")

  b.post = W.Button(b, "Post", width - 60, postClicked)
  b.post:SetHeight(26)
  b.post:SetPoint("TOP", 0, Y.post)
  W.Tip(b.post, "Puts it up for sale at this price. Blizzard keeps 5% when it sells.")
  b.notes = W.Label(b, "")
  b.notes:SetPoint("TOP", 0, Y.notes)
  b.notes:SetWidth(width - 32)
  b.notes:SetJustifyH("CENTER")
  b.notes:SetSpacing(3)

  -- Only words, at the bottom: it's seldom needed, and not part of selling.
  b.block = CreateFrame("Button", nil, b)
  b.block:SetSize(100, 20)
  b.block:SetPoint("BOTTOM", 0, 8)
  b.block:SetNormalFontObject("GameFontNormalSmall")
  b.block:SetHighlightFontObject("GameFontHighlightSmall")
  b.block:SetDisabledFontObject("GameFontDisableSmall")
  b.block:SetText("Block item")
  b.block:SetScript("OnClick", function() toggleBlock(sel) end)
  W.Tip(b.block, "Keep this item out of your bags here, so you can't sell it by mistake: gear, tools, food. Or shift-click it in your bags. Each character has their own.")
end

-- What's listed for the item, cheapest first.
local PRICES_BAR = 26 -- above the list: how many there are, and the refresh button

local function buildPrices(p)
  box.refresh = W.Refresh(p.list, function()
    if not sel or sel.live and sel.live.loading then return end
    box.prices.selected = nil
    checkLive(sel)
    drawBox()
  end)
  box.refresh:SetPoint("TOPRIGHT", -5, -4)
  W.Tip(box.refresh, "Get the listings again. A price you typed yourself stays.")
  box.available = W.Label(p.list, "")
  box.available:SetPoint("RIGHT", box.refresh, "LEFT", -6, 0)
  local t = W.Table(p.list, { width = p.list.inner.width, height = p.list.inner.height - PRICES_BAR }, {
    { title = "Price", width = 100, justify = "RIGHT", money = true },
    { title = "Market", width = 54, justify = "RIGHT", hidden = function() return not ns.ShowsMarket() end },
    { title = "Available", width = 66, justify = "RIGHT" },
    { title = "Seller", width = 0 },
  }, function(row, r)
    row:Money(1, r.unit)
    local market = sel and sel.price and sel.price.market
    row.cells[2]:SetText(market and market > 0 and ns.ShareText(r.unit / market * 100) or gray("-"))
    row.cells[3]:SetText(r.qty)
    local yours = r.own >= r.qty
    row.cells[4]:SetText(yours and "|cff40ff40You|r" or gray(ns.SellerNames({ r }) or "-"))
    row.itemID = r.link and sel and sel.itemID -- for the tooltip
  end, matchListing)
  t:SetPoint("TOPLEFT", 4, -4 - PRICES_BAR)
  box.prices = t
  box.empty = W.Label(p.list, "", "GameFontNormal")
  box.empty:SetPoint("TOP", 0, -64 - PRICES_BAR)
  box.empty:SetWidth(p.list.inner.width - 20)
  box.empty:SetJustifyH("CENTER")
end

--------------------------------------------------------------------------------
-- Your bags, as icons under their category
--------------------------------------------------------------------------------

local ICON, STEP, HEAD_H = 36, 39, 22

local function buildBags(p)
  local inner = p.bags.inner
  local scroll = CreateFrame("ScrollFrame", "AuctionSageSellBags", p.bags, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 6, -8)
  scroll:SetPoint("BOTTOMRIGHT", -28, 32)
  scroll.scrollBarHideable = true -- no bar while everything fits
  if type(scroll.ScrollBar) == "table" then scroll.ScrollBar:Hide() end
  local child = CreateFrame("Frame", nil, scroll)
  local width = inner.width - 26
  child:SetSize(width, 10)
  scroll:SetScrollChild(child)
  local perRow = math.floor((width + STEP - ICON) / STEP)
  local grid, heads, icons = { items = {} }, {}, {}

  local function head(n)
    local h = heads[n]
    if not h then
      h = CreateFrame("Frame", nil, child)
      h:SetSize(width, HEAD_H - 3)
      local back = h:CreateTexture(nil, "BACKGROUND")
      back:SetAllPoints()
      if not W.Atlas(back, "auctionhouse-nav-button") then back:SetColorTexture(0.2, 0.16, 0.12, 1) end
      h.label = W.Label(h, "", "GameFontNormalSmall")
      h.label:SetPoint("LEFT", 8, 0)
      heads[n] = h
    end
    return h
  end

  function grid:Tooltip(owner, e)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    if e.link then GameTooltip:SetHyperlink(e.link) else GameTooltip:SetItemByID(e.itemID) end
    if e.total > 0 then GameTooltip:AddLine(("All %d: about %s"):format(e.count, ns.Money(e.total)), 1, 1, 1) end
    if vendorBeats(e, suggested(e)) then
      GameTooltip:AddLine(("A vendor pays more: %s each, against %s from the auction house after its cut."):format(
        ns.Money(e.vendor), ns.Money(math.floor(suggested(e) * 0.95))), 0.25, 1, 0.25, true)
    end
    GameTooltip:AddLine(isBlocked(e) and "Shift-click to unblock it." or "Shift-click to block it: it won't be shown here again.", 0.6, 0.6, 0.6, true)
    GameTooltip:Show()
  end

  local function icon(n)
    local b = icons[n]
    if b then return b end
    b = CreateFrame("Button", nil, child)
    b:SetSize(ICON, ICON)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints()
    b.border = b:CreateTexture(nil, "OVERLAY")
    b.border:SetAllPoints()
    b.border:SetTexture("Interface\\Common\\WhiteIconFrame")
    b.chosen = b:CreateTexture(nil, "OVERLAY", nil, 1)
    b.chosen:SetAllPoints()
    b.chosen:SetTexture("Interface\\Buttons\\CheckButtonHilight")
    b.chosen:SetBlendMode("ADD")
    b.vendor = b:CreateTexture(nil, "OVERLAY", nil, 2) -- a vendor pays more
    b.vendor:SetSize(13, 13)
    b.vendor:SetPoint("TOPLEFT", 2, -2)
    b.vendor:SetTexture("Interface\\MoneyFrame\\UI-GoldIcon")
    b.count = W.Label(b, "", "NumberFontNormal")
    b.count:SetPoint("BOTTOMRIGHT", -3, 3)
    local over = b:CreateTexture(nil, "HIGHLIGHT")
    over:SetAllPoints()
    over:SetTexture("Interface\\Buttons\\ButtonHilight-Square")
    over:SetBlendMode("ADD")
    -- As in your bags: a right-click puts it in the frame, dragging lifts it.
    b:SetScript("OnClick", function(self)
      if W.TryOn(self.entry.itemID, self.entry.link) then return end
      if IsShiftKeyDown() then return toggleBlock(self.entry) end
      if GetCursorInfo() then return ClearCursor() end -- dropped back on the bags
      choose(self.entry)
    end)
    b:RegisterForDrag("LeftButton")
    b:SetScript("OnDragStart", function(self)
      local loc = self.entry.locs[1]
      if loc then C_Container.PickupContainerItem(loc:GetBagAndSlot()) end
    end)
    b:SetScript("OnReceiveDrag", ClearCursor)
    b:SetScript("OnEnter", function(self) grid:Tooltip(self, self.entry) end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    icons[n] = b
    return b
  end

  function grid:SetItems(entries)
    self.items = entries
    self:Draw()
  end

  function grid:Draw()
    if not showsBags() then return end
    local rank, groups, order = {}, {}, {}
    for i, class in ipairs(ns.CLASSES) do rank[class] = i end
    for _, e in ipairs(self.items) do
      local class = select(6, instant(e.itemID)) or -1
      if not groups[class] then groups[class] = {}; order[#order + 1] = class end
      table.insert(groups[class], e)
    end
    table.sort(order, function(a, b) return (rank[a] or 100 + a) < (rank[b] or 100 + b) end)
    local y, n = 0, 0
    for h, class in ipairs(order) do
      local title = head(h)
      title:SetPoint("TOPLEFT", 0, -y)
      title.label:SetText(ns.ClassName(class) or "Other")
      title:Show()
      y = y + HEAD_H
      local group = groups[class]
      -- Worth most first.
      table.sort(group, function(a, b) if a.total ~= b.total then return a.total > b.total end; return a.key < b.key end)
      for i, e in ipairs(group) do
        n = n + 1
        local b = icon(n)
        b.entry = e
        b:SetPoint("TOPLEFT", ((i - 1) % perRow) * STEP, -y - math.floor((i - 1) / perRow) * STEP)
        b.icon:SetTexture(e.icon or ns.Icon(e.itemID))
        local _, quality = ns.ItemInfo(e.itemID)
        b.border:SetVertexColor(ns.QualityColor(quality or e.quality))
        b.icon:SetDesaturated(isBlocked(e))
        b.icon:SetAlpha(isBlocked(e) and 0.45 or 1)
        b.count:SetText(e.count)
        b.chosen:SetShown(sel ~= nil and sel.key == e.key)
        b.vendor:SetShown(vendorBeats(e, suggested(e)))
        b:Show()
      end
      y = y + math.ceil(#group / perRow) * STEP + 4
    end
    for i = #order + 1, #heads do heads[i]:Hide() end
    for i = n + 1, #icons do icons[i]:Hide() end
    child:SetHeight(math.max(10, y))
  end
  list = grid

  p.count = W.Label(p.top, "") -- two lines, beside the portrait
  p.count:SetPoint("LEFT")
  local grayBox = W.Check(p.bags, "Gray items", function(on)
    ns.db.sellGray = on
    refreshList()
  end)
  grayBox:SetPoint("BOTTOMLEFT", 6, 6)
  grayBox:SetChecked(ns.db.sellGray)
  W.Tip(grayBox, "Show poor quality items too. Most sell better to a vendor.")
  p.blockedBox = W.Check(p.bags, "Blocked items", function(on)
    ns.db.sellShowBlocked = on
    refreshList()
  end)
  p.blockedBox:SetPoint("BOTTOMLEFT", 104, 6)
  p.blockedBox:SetChecked(ns.db.sellShowBlocked)
  W.Tip(p.blockedBox, "Show the items you've blocked, to unblock them.")
end

--------------------------------------------------------------------------------
-- The tab
--------------------------------------------------------------------------------

ns.AddPanel("sell", function(p)
  panel = p
  ns.SellLayout(p)
  buildForm(p.form)
  buildPrices(p)
  buildBags(p)
  local function layout()
    p:ShowBags(showsBags())
    box.prices:SetTableWidth(p.list.inner.width)
    box.empty:SetWidth(p.list.inner.width - 20)
    refreshList()
  end
  ns.On("SellBags", layout)
  layout()
end)

ns.On("TabShown", function(key) if key == "sell" then refreshList() end end)

-- Bags change after posting, looting, moving things: redraw a moment later.
local queued
local function soon()
  if queued or not (panel and panel:IsVisible()) then return end
  queued = true
  C_Timer.After(0.2, function() queued = false; refreshList() end)
end
ns.Listen("BAG_UPDATE_DELAYED", soon)
ns.On("ItemInfo", function()
  soon()
end)

-- How a post went. Several of an item that doesn't stack go up one at a time
-- (a "multisell"): that's done at the last one, not the first.
ns.Listen("AUCTION_HOUSE_AUCTION_CREATED", function()
  if posting and posting.several then
    posting.heard = GetTime()
  elseif posting then
    finishPost(posting.text)
  end
  soon()
end)
ns.Listen("AUCTION_MULTISELL_START", function()
  if posting then posting.several, posting.heard = true, GetTime() end
end)
ns.Listen("AUCTION_MULTISELL_UPDATE", function(done, total)
  if not posting then return end
  if done and done == total then return finishPost(posting.text) end
  posting.several, posting.heard = true, GetTime()
  status(("Posting %d of %d..."):format(done or 0, total or 0))
end)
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
