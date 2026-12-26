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
-- on the left, the list, and (Buy, Sell) a box on the right.
local PORTRAIT_W, PORTRAIT_H = 58, 36 -- the corner the portrait needs, from below the title bar
local NAV_W, BOX_W, GAP = 142, 204, 2
local FOOTER_H = 84

-- Other addons' tabs we know of, so ours go after them.
local OTHER_TABS = { "CheapUpgradesAHTab_upgrades", "CheapUpgradesAHTab_alts" }

local root, host, strip
local buttons, panels, builders = {}, {}, {}
local current

-- Gives a page its parts: p.top, p.nav, p.list, p.box (if boxed) and
-- p.status (one line in the bottom strip). p.nav, p.list and p.box say how
-- much room is inside them: .inner = { width, height }.
function ns.Layout(p, boxed)
  local W = ns.W
  local width, height = ns.PanelSize()
  local bodyH = height - PORTRAIT_H - GAP
  p.top = CreateFrame("Frame", nil, p)
  p.top:SetPoint("TOPLEFT", PORTRAIT_W + 6, -4)
  p.top:SetPoint("BOTTOMRIGHT", p, "TOPRIGHT", -6, -PORTRAIT_H + 2)

  local function part(x, w, atlas)
    local f = W.Inset(p, atlas)
    f:SetPoint("TOPLEFT", x, -PORTRAIT_H - GAP)
    f:SetSize(w, bodyH)
    f.inner = { width = w - 8, height = bodyH - 8 }
    return f
  end
  p.nav = part(0, NAV_W, "auctionhouse-background-categories")
  local listX = NAV_W + GAP
  local listW = width - listX - (boxed and BOX_W + GAP or 0)
  p.list = part(listX, listW, "auctionhouse-background-index")
  if boxed then
    p.box = part(listX + listW + GAP, BOX_W, "auctionhouse-background-sell-right")
    -- Without the box the list takes its room. p.onResize(width inside the list).
    function p:SetBoxShown(on)
      if self.boxShown == on then return end
      self.boxShown = on
      self.box:SetShown(on)
      self.list:SetWidth(on and listW or width - listX)
      self.list.inner.width = (on and listW or width - listX) - 8
      if self.onResize then self.onResize(self.list.inner.width) end
    end
  end

  p.status = W.Label(p, "")
  p.status:SetPoint("LEFT", strip, "LEFT", 10, 0)
  p.status:SetPoint("RIGHT", strip, "RIGHT", -10, 0)
  p.status:SetWordWrap(false)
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
  host:Hide()

  -- The strip along the bottom holds Blizzard's buttons for the view
  -- underneath (Cancel Auction, Buyout...): covered too, all but your money.
  strip = CreateFrame("Frame", nil, host)
  strip:SetPoint("TOPLEFT", host, "BOTTOMLEFT", MONEY_W, 0)
  strip:SetPoint("BOTTOMRIGHT", AuctionHouseFrame, "BOTTOMRIGHT", -4, 3)
  strip:EnableMouse(true)
  rock(strip):SetAllPoints()

  -- Bottom of the left column, the same on every tab: AuctionSage_Share puts
  -- its "Share scans" box here.
  local footer = CreateFrame("Frame", "AuctionSageFooter", host)
  footer:SetFrameLevel((host:GetFrameLevel() or 1) + 20)
  footer:SetPoint("BOTTOMLEFT", 6, 6)
  footer:SetSize(NAV_W - 12, FOOTER_H - 8)
  local settings = ns.W.Button(footer, "Settings", NAV_W - 12, function()
    if current == "settings" then ns.SelectTab(ns.db.tab or "shop") else ns.SelectTab("settings") end
  end)
  settings:SetPoint("TOPLEFT")
  ns.W.Tip(settings, "Which page opens first, and scanning when the auction house opens.")
  AS.Fire("ScanPanel", footer)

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
  hooksecurefunc(AuctionHouseFrame, "SetDisplayMode", function() ns.LeaveTabs(true) end)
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
  if not ns.isOpen then return AuctionSageLib.Print("Open the auction house first.") end
  if (msg or ""):lower():match("^%s*settings") then return ns.SelectTab("settings") end
  if current then ns.LeaveTabs(true) else ns.SelectTab(ns.db.tab or "shop") end
end
