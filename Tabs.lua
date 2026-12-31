-- Auction Sage's tabs in the auction house's own tab row, after Blizzard's
-- and other addons' tabs. Our view is laid over Blizzard's, whose display
-- mode is never set from here: an addon that sets it taints the auction
-- house, and the game then blocks using items from your bags while it's open.
local _, ns = ...
local AS = AuctionSageLib

local TABS = {
  { key = "shop", name = "Sage Buy", title = "Auction Sage: Search and buy" },
  { key = "sell", name = "Sage Sell", title = "Auction Sage: Sell" },
  { key = "auctions", name = "Sage Auctions", title = "Auction Sage: Your auctions" },
  { key = "settings", title = "Auction Sage: Settings", hidden = true }, -- the Settings button opens it
}
local TITLE_H = 22   -- the auction house's title bar stays visible
local BOTTOM = 27    -- the strip along the bottom, where your money shows
local MONEY_W = 200  -- the left end of that strip, with your money, stays visible

-- The parts of a page, like Blizzard's: a bar beside the portrait, a column
-- on the left and the list. Sell has its own: see ns.SellLayout.
local PORTRAIT_W, PORTRAIT_H = 58, 36 -- the corner the portrait needs, from below the title bar
local NAV_W, BOX_W, GAP = 142, 204, 2
local BAGS_W, FORM_W = 240, 270 -- Sell: your bags, then the form, then what's listed

-- Other addons' tabs we know of, so ours go after them.
local OTHER_TABS = { "CheapUpgradesAHTab_upgrades", "CheapUpgradesAHTab_alts" }

local root, host, strip
local buttons, panels, builders = {}, {}, {}
local current

local function part(p, x, y, w, h, atlas)
  local f = ns.W.Inset(p, atlas)
  f:SetPoint("TOPLEFT", x, -y)
  f:SetSize(w, h)
  f.inner = { width = w - 8, height = h - 8 }
  return f
end

local function statusLine(p)
  p.status = ns.W.Label(p, "")
  p.status:SetPoint("LEFT", strip, "LEFT", 10, 0)
  p.status:SetPoint("RIGHT", strip, "RIGHT", -10, 0)
  p.status:SetWordWrap(false)
end

-- Gives a page its parts: p.top, p.nav, p.list and p.status (one line in the
-- bottom strip). p.nav and p.list say how much room is inside them:
-- .inner = { width, height }. wide: no p.nav, the list takes its place.
function ns.Layout(p, wide)
  local width, height = ns.PanelSize()
  local bodyH = height - PORTRAIT_H - GAP
  p.top = CreateFrame("Frame", nil, p)
  p.top:SetPoint("TOPLEFT", PORTRAIT_W + 6, -4)
  p.top:SetPoint("BOTTOMRIGHT", p, "TOPRIGHT", -6, -PORTRAIT_H + 2)

  local x = wide and 0 or NAV_W + GAP
  if not wide then p.nav = part(p, 0, PORTRAIT_H + GAP, NAV_W, bodyH, "auctionhouse-background-categories") end
  p.list = part(p, x, PORTRAIT_H + GAP, width - x, bodyH, "auctionhouse-background-index")
  statusLine(p)
end

-- Sell, from left to right in the order you use it: p.bags (under the portrait,
-- with p.top beside that), p.form from top to bottom, p.list, and p.status.
function ns.SellLayout(p)
  local width, height = ns.PanelSize()
  local formX = BAGS_W + GAP
  p.top = CreateFrame("Frame", nil, p)
  p.top:SetPoint("TOPLEFT", PORTRAIT_W + 8, 0)
  p.top:SetSize(BAGS_W - PORTRAIT_W - 12, PORTRAIT_H)
  p.bags = part(p, 0, PORTRAIT_H + GAP, BAGS_W, height - PORTRAIT_H - GAP, "auctionhouse-background-categories")
  p.form = part(p, formX, GAP, FORM_W, height - GAP, "auctionhouse-background-sell-left")
  p.list = part(p, formX + FORM_W + GAP, GAP, 100, height - GAP, "auctionhouse-background-index")
  -- Without the bags, the form goes in their place, under the portrait, and the
  -- list gets the room.
  function p:ShowBags(on)
    self.top:SetShown(on)
    self.bags:SetShown(on)
    local x, y = on and formX or 0, on and GAP or PORTRAIT_H + GAP
    self.form:ClearAllPoints()
    self.form:SetPoint("TOPLEFT", x, -y)
    self.form:SetHeight(height - y)
    local listX = x + FORM_W + GAP
    self.list:ClearAllPoints()
    self.list:SetPoint("TOPLEFT", listX, -GAP)
    self.list:SetWidth(width - listX)
    self.list.inner.width = width - listX - 8
  end
  p:ShowBags(true)
  statusLine(p)
end

-- The page of one item, like Blizzard's: it takes the place of the list, with
-- a bar on top, the item below it, and what's listed on the right.
-- p.item has .bar, .main and .prices; p:ShowItem(on) swaps it with the list.
local BAR_H = 28

function ns.ItemPage(p)
  local item = CreateFrame("Frame", nil, p)
  item:SetAllPoints(p.list)
  item.bar = CreateFrame("Frame", nil, item)
  item.bar:SetPoint("TOPLEFT")
  item.bar:SetPoint("TOPRIGHT")
  item.bar:SetHeight(BAR_H)
  local width, height = p.list.inner.width + 8, p.list.inner.height + 8 - BAR_H
  local mainW = width - BOX_W - GAP
  item.main = part(item, 0, BAR_H, mainW, height, "auctionhouse-background-buy-commodities")
  item.prices = part(item, mainW + GAP, BAR_H, BOX_W, height, "auctionhouse-background-index")
  item:Hide()
  p.item = item
  function p:ShowItem(on)
    self.item:SetShown(on)
    self.list:SetShown(not on)
  end
end

local function safe(fn, ...) if type(fn) == "function" then pcall(fn, ...) end end

local function blizzTabs()
  return type(AuctionHouseFrame.Tabs) == "table" and AuctionHouseFrame.Tabs or {}
end

local function otherTabs()
  local out = {}
  for _, name in ipairs(OTHER_TABS) do
    if _G[name] then out[#out + 1] = _G[name] end
  end
  local lib = LibStub and LibStub("LibAHTab-1-0", true)
  local state = lib and lib.internalState
  for _, t in ipairs(state and state.Tabs or {}) do out[#out + 1] = t end
  return out
end

-- builders: function(panel), called the first time it shows.
function ns.AddPanel(key, build) builders[key] = build end

function ns.PanelSize()
  return AuctionHouseFrame:GetWidth() - 8, AuctionHouseFrame:GetHeight() - TITLE_H - BOTTOM
end

-- Blizzard's tab for the view it still shows looks selected again. Only
-- the tabs' look and the title text change: nothing Blizzard reads.
local function restoreBlizz()
  local sel = PanelTemplates_GetSelectedTab and PanelTemplates_GetSelectedTab(AuctionHouseFrame) or 1
  for i, t in ipairs(blizzTabs()) do
    safe(i == sel and PanelTemplates_SelectTab or PanelTemplates_DeselectTab, t)
  end
  safe(AuctionHouseFrame.UpdateTitle, AuctionHouseFrame)
end

-- Uncovers Blizzard's view. restore: make its tab look selected (not when
-- another addon's tab was clicked; that one is selected now).
function ns.LeaveTabs(restore)
  current = nil
  if not host or not host:IsShown() then return end
  host:Hide()
  for _, b in pairs(buttons) do safe(PanelTemplates_DeselectTab, b) end
  if restore then restoreBlizz() end
end

function ns.CurrentTab() return current end

function ns.ToggleTabs()
  if current then ns.LeaveTabs(true) else ns.SelectTab(ns.db.tab or "shop") end
end

-- The cog: opens the settings, and again goes back to where you were.
local before
function ns.ToggleSettings()
  if current ~= "settings" then
    before = current
    ns.SelectTab("settings")
  elseif before then
    ns.SelectTab(before)
  else
    ns.LeaveTabs(true)
  end
end

local hooked = {}
local function hookOthers()
  for _, t in ipairs(otherTabs()) do
    if not hooked[t] and t.HookScript then
      hooked[t] = true
      t:HookScript("OnClick", function() ns.LeaveTabs(false) end)
    end
  end
end

local function place()
  local last = blizzTabs()[#blizzTabs()]
  for _, t in ipairs(otherTabs()) do
    local r, lr = t:IsShown() and t:GetRight(), last and last:GetRight()
    if r and (not lr or r > lr) then last = t end
  end
  root:ClearAllPoints()
  if last then
    root:SetPoint("TOPLEFT", last, "TOPRIGHT")
  else
    root:SetPoint("TOPLEFT", AuctionHouseFrame, "BOTTOMLEFT", 300, 2)
  end
  hookOthers()
end

-- Modern tab art (retail and Forever) sits side by side; older overlaps.
local function tabGap()
  local id = WOW_PROJECT_ID
  if id == nil or id == WOW_PROJECT_MAINLINE or (WOW_PROJECT_CAMELOT and id == WOW_PROJECT_CAMELOT) then return 3 end
  return -14
end

-- Right-clicking an item in your bags makes the game open Blizzard's Sell tab.
-- If you were on Sage Sell, or the setting says so (db.bagToSell), show that with
-- the item instead. Within the same moment, so you don't see it.
-- switched, leftSell: when Blizzard's view last changed, and took over from Sage Sell.
local switched, leftSell, handled
local function backToSell(bag, slot, button)
  local now = GetTime()
  if not (bag and slot) or handled == now then return end
  -- Dropping an item on Blizzard's own Sell page isn't a right-click: leave it there.
  local always = ns.db.bagToSell and button == "RightButton"
  if not (always or current == "sell" or leftSell == now) then return end
  leftSell, handled = nil, now
  if current ~= "sell" then ns.SelectTab("sell") end
  ns.SellFromBag(bag, slot)
end

local function hookBagClicks()
  if AuctionHouseFrame.SetPostItem then
    hooksecurefunc(AuctionHouseFrame, "SetPostItem", function(_, loc)
      if loc and loc.GetBagAndSlot then 
        local bag, slot = loc:GetBagAndSlot()
        backToSell(bag, slot, GetMouseButtonClicked and GetMouseButtonClicked())
      end
    end)
  end
  -- In case this client's bags open the Sell tab some other way.
  if ContainerFrameItemButton_OnClick then
    hooksecurefunc("ContainerFrameItemButton_OnClick", function(b, button)
      if button ~= "RightButton" or switched ~= GetTime() then return end
      backToSell(b.GetBagID and b:GetBagID() or b:GetParent():GetID(), b:GetID(), button)
    end)
  end
end

-- While several of an item are being posted, Blizzard's Sell form darkens itself,
-- with a layer above everything of ours: unseen while our pages cover the form.
-- Only its look changes. Hiding it, or the form, would stop the posting.
-- Nor does it hear of our lookups meanwhile: it may still hold an item you've
-- since posted from Sage Sell, and that's an error in it.
local LOOKUPS = { "ITEM_SEARCH_RESULTS_UPDATED", "ITEM_SEARCH_RESULTS_ADDED" }

local function dimSellForm(on)
  local form = AuctionHouseFrame.ItemSellFrame
  local dark = form and form.DisabledOverlay
  if not dark then return end
  dark:SetAlpha(on and 1 or 0)
  dark:EnableMouse(on)
  for _, event in ipairs(LOOKUPS) do
    if not on then
      form:UnregisterEvent(event)
    elseif form:IsVisible() then -- it listens only while it shows
      form:RegisterEvent(event)
    end
  end
end

local function build()
  host = CreateFrame("Frame", "AuctionSageHost", AuctionHouseFrame)
  -- Above everything in Blizzard's views (its Auctions view has parts well
  -- above the window), below the title bar's Scan prices button.
  host:SetFrameLevel((AuctionHouseFrame:GetFrameLevel() or 1) + 400)
  host:SetPoint("TOPLEFT", AuctionHouseFrame, "TOPLEFT", 4, -TITLE_H)
  host:SetPoint("BOTTOMRIGHT", AuctionHouseFrame, "BOTTOMRIGHT", -4, BOTTOM)
  host:EnableMouse(true) -- clicks don't fall through to Blizzard's view underneath
  -- The background, in two pieces that leave the portrait's corner open.
  local function rock(parent)
    local t = parent:CreateTexture(nil, "BACKGROUND", nil, -8)
    t:SetTexture("Interface\\FrameGeneral\\UI-Background-Rock", "REPEAT", "REPEAT")
    t:SetHorizTile(true)
    t:SetVertTile(true)
    return t
  end
  local upper, lower = rock(host), rock(host)
  upper:SetPoint("TOPLEFT", PORTRAIT_W, 0)
  upper:SetPoint("BOTTOMRIGHT", host, "TOPRIGHT", 0, -PORTRAIT_H)
  lower:SetPoint("TOPLEFT", 0, -PORTRAIT_H)
  lower:SetPoint("BOTTOMRIGHT")
  -- The portrait is round: cover what's left of that corner around it, or
  -- Blizzard's view underneath shows there.
  for _, from in ipairs({ { 48, 0 }, { 0, 33 }, { 40, 25 } }) do
    local t = rock(host)
    t:SetPoint("TOPLEFT", from[1], -from[2])
    t:SetPoint("BOTTOMRIGHT", host, "TOPLEFT", PORTRAIT_W, -PORTRAIT_H)
  end
  host:Hide()
  host:SetScript("OnShow", function() dimSellForm(false) end)
  host:SetScript("OnHide", function() dimSellForm(true) end)

  -- The strip along the bottom holds Blizzard's buttons for the view
  -- underneath (Cancel Auction, Buyout...): covered too, all but your money.
  strip = CreateFrame("Frame", nil, host)
  strip:SetPoint("TOPLEFT", host, "BOTTOMLEFT", MONEY_W, 0)
  strip:SetPoint("BOTTOMRIGHT", AuctionHouseFrame, "BOTTOMRIGHT", -4, 3)
  strip:EnableMouse(true)
  rock(strip):SetAllPoints()

  root = CreateFrame("Frame", nil, AuctionHouseFrame)
  root:SetSize(10, 10)
  local gap, prev = tabGap(), nil
  for _, t in ipairs(TABS) do
    if not t.hidden then
      local ok, b = pcall(CreateFrame, "Button", "AuctionSageAHTab_" .. t.key, root, "AuctionHouseFrameDisplayModeTabTemplate")
      if not ok or not b then
        b = CreateFrame("Button", "AuctionSageAHTab_" .. t.key, root, "UIPanelButtonTemplate")
        b:SetSize(90, 24)
      end
      b:SetText(t.name)
      safe(PanelTemplates_TabResize, b, 20, nil, 70)
      safe(PanelTemplates_DeselectTab, b)
      if prev then b:SetPoint("TOPLEFT", prev, "TOPRIGHT", gap, 0) else b:SetPoint("TOPLEFT", root, "TOPLEFT", gap, 0) end
      if b.SetHitRectInsets then b:SetHitRectInsets((math.abs(gap) - 3) / 2, (math.abs(gap) - 3) / 2, 0, 0) end
      b:SetScript("OnClick", function() ns.SelectTab(t.key) end)
      buttons[t.key] = b
      prev = b
    end
  end
  place()

  -- Blizzard's tabs (or anything that changes its view) put ours away.
  hooksecurefunc(AuctionHouseFrame, "SetDisplayMode", function()
    switched = GetTime()
    if current == "sell" then leftSell = switched end
    ns.LeaveTabs(true)
  end)
  hookBagClicks()
end

function ns.SelectTab(key)
  if not AuctionHouseFrame then return end
  if not host then build() end
  local tab
  for _, t in ipairs(TABS) do if t.key == key then tab = t end end
  if not tab then return end
  for _, t in ipairs(blizzTabs()) do safe(PanelTemplates_DeselectTab, t) end
  for _, t in ipairs(otherTabs()) do safe(PanelTemplates_DeselectTab, t) end
  for k, b in pairs(buttons) do safe(k == key and PanelTemplates_SelectTab or PanelTemplates_DeselectTab, b) end
  if not panels[key] then
    local p = CreateFrame("Frame", nil, host)
    p:SetAllPoints()
    p:SetFrameLevel((host:GetFrameLevel() or 1) + 5)
    panels[key] = p
    if builders[key] then builders[key](p) end
  end
  for k, p in pairs(panels) do p:SetShown(k == key) end
  host:Show()
  current = key
  if not tab.hidden then ns.db.tab = key end
  safe(AuctionHouseFrame.SetTitle, AuctionHouseFrame, tab.title)
  ns.Fire("TabShown", key)
end

ns.On("Open", function()
  if not AuctionHouseFrame then return end
  if not host then build() end
  -- Other addons make their tabs on this same event: line up after them.
  C_Timer.After(0.2, function() if ns.isOpen then place() end end)
  -- Settings: Blizzard's Buy tab, one of ours, or wherever you were last time.
  local first, key = ns.db.firstTab or "last", nil
  if first == "last" then key = ns.db.reopen elseif first ~= "blizzard" then key = first end
  if key then
    C_Timer.After(0, function() if ns.isOpen then ns.SelectTab(key) end end)
  end
end)

ns.On("Closed", function()
  -- Back on the same tab next time, as Blizzard does with its own.
  ns.db.reopen = current == "settings" and ns.db.tab or current
  ns.LeaveTabs(false)
end)

SLASH_AUCTIONSAGE1 = "/asage"
SLASH_AUCTIONSAGE2 = "/auctionsage"
SlashCmdList.AUCTIONSAGE = function(msg)
  local cmd, rest = (msg or ""):match("^%s*(%S*)%s*(.*)$")
  if cmd:lower() == "scan" then return ns.ScanCommand(rest) end
  if cmd:lower() == "price" then return ns.PriceCommand(rest) end
  if cmd:lower() == "settings" then return ns.OpenSettings() end
  if cmd:lower() == "lookup" then return ns.Lookup(rest) end
  if cmd ~= "" then return ns.Lookup(cmd .. (rest ~= "" and " " .. rest or "")) end
  if ns.isOpen then ns.ToggleTabs() else ns.ToggleLookup() end
end
