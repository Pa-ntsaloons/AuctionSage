-- Settings, in the game's own Options > AddOns, and the same page in the
-- auction house (the cog in the title bar). /asage settings opens either.
local _, ns = ...
local AS = AuctionSageLib
local W = ns.W

local MIN_GAP = 15 -- Blizzard allows one whole scan every 15 minutes

ns.FIRST_TABS = {
  { value = "last", text = "The page I had open last time" },
  { value = "blizzard", text = "Blizzard's Buy tab" },
  { value = "shop", text = "Sage Buy" },
  { value = "sell", text = "Sage Sell" },
  { value = "auctions", text = "Sage Auctions" },
}

ns.On("Loaded", function(db)
  db.firstTab = db.firstTab or "last"
  if db.autoScan == nil then db.autoScan = false end
  db.autoScanMinutes = math.max(MIN_GAP, tonumber(db.autoScanMinutes) or 30)
end)

-- Minutes since the last scan of this auction house before opening it scans again.
function ns.AutoScanMinutes() return math.max(MIN_GAP, ns.db.autoScanMinutes or 30) end

-- Picking an item in Disenchant or Vendor profit selects the auctions priced
-- up to this many percent over the cheapest. false: all with a profit.
local SIMILAR = { { key = "disenchant", text = "Disenchant", start = 5 }, { key = "vendor", text = "Vendor profit", start = false } }

ns.On("Loaded", function(db)
  db.similar = db.similar or {}
  for _, x in ipairs(SIMILAR) do
    if db.similar[x.key] == nil then db.similar[x.key] = x.start end
  end
end)

function ns.SimilarPercent(kind) return ns.db.similar[kind] or nil end

local views = {} -- the page in Options, and the one in the auction house

local function show(view)
  for _, r in ipairs(view.radios) do r:SetChecked(r.value == ns.db.firstTab) end
  for _, e in ipairs(view.similar) do
    if not e:HasFocus() then e:SetText(tostring(ns.SimilarPercent(e.kind) or "")) end
  end
  view.auto:SetChecked(ns.db.autoScan)
  view.keep:SetChecked(ns.db.keepBuy or false)
  view.bagToSell:SetChecked(ns.db.bagToSell or false)
  view.sellBags:SetChecked(ns.db.sellBags ~= false)
  view.sellMax:SetChecked(ns.db.sellMax or false)
  view.market:SetChecked(ns.ShowsMarket())
  for i, c in ipairs(view.tips) do
    c.key = ns.db.tooltipOrder[i]
    for _, x in ipairs(ns.TOOLTIP_LINES) do if x.key == c.key then c.label:SetText(x.text) end end
    c:SetChecked(ns.db.tooltip[c.key])
    local can = c.key ~= "market" or ns.ShowsMarket()
    c:SetEnabled(can)
    c.label:SetTextColor(can and 1 or 0.5, can and 1 or 0.5, can and 1 or 0.5)
    c.up:SetEnabled(i > 1)
    c.down:SetEnabled(i < #view.tips)
  end
  view.example:Refresh()
  view.minimap:SetChecked(ns.db.minimap)
  if not view.minutes:HasFocus() then view.minutes:SetText(tostring(ns.AutoScanMinutes())) end
  local on = ns.db.autoScan
  view.minutes:SetEnabled(on)
  view.minutesLabel:SetTextColor(on and 1 or 0.5, on and 1 or 0.5, on and 1 or 0.5)
  view.after:SetTextColor(on and 1 or 0.5, on and 1 or 0.5, on and 1 or 0.5)
end

local function refresh() for _, view in ipairs(views) do show(view) end end

local function saveMinutes(box)
  local n = W.Number(box)
  if n then ns.db.autoScanMinutes = math.max(MIN_GAP, n) end
  box:SetText(tostring(ns.AutoScanMinutes()))
end

-- A made-up item's tooltip, with the lines that are on. :Refresh() redraws it.
local EXAMPLE_W = 230

local function exampleTooltip(p)
  local f = CreateFrame("Frame", nil, p, "BackdropTemplate")
  f:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 16, insets = { left = 4, right = 4, top = 4, bottom = 4 } })
  f:SetBackdropColor(0.04, 0.04, 0.08, 0.95)
  f:SetBackdropBorderColor(0.6, 0.6, 0.6, 1)
  f.rows = {}
  local function row(i)
    local r = f.rows[i]
    if not r then
      local font, y = i == 1 and "GameTooltipHeaderText" or "GameTooltipText", i == 1 and -10 or -14 - (i - 1) * 16
      r = { left = W.Label(f, "", font), right = W.Label(f, "", font) }
      r.left:SetPoint("TOPLEFT", 10, y)
      r.right:SetPoint("TOPRIGHT", -10, y)
      f.rows[i] = r
    end
    return r
  end
  function f:Refresh()
    local n = 0
    ns.HideCoins(self)
    local function add(left, right, r, g, b, r2, g2, b2, copper)
      n = n + 1
      local line = row(n)
      line.left:SetText(left)
      line.left:SetTextColor(r, g, b)
      line.right:SetText(right)
      line.right:SetTextColor(r2 or 1, g2 or 1, b2 or 1)
      if copper then ns.DrawCoins(self, n, line.right, copper) end
    end
    add("Example Bracers", "", ns.QualityColor(2))
    ns.EachTooltipLine({
      price = { min = 10898, market = 13250, qty = 36, t = GetServerTime() - 12 * 60 },
      source = "your scan", vendor = 2315, disenchant = 11640,
    }, add)
    if n == 1 then add("Auction Sage adds nothing", "", 0.6, 0.6, 0.6) end
    for i = n + 1, #self.rows do self.rows[i].left:SetText(""); self.rows[i].right:SetText("") end
    self:SetSize(EXAMPLE_W, 24 + n * 16)
  end
  return f
end

-- A small arrow that moves a tooltip line. dir: "Up" or "Down".
local function arrow(p, dir, onClick)
  local b = CreateFrame("Button", nil, p)
  local art = "Interface\\Buttons\\UI-ScrollBar-Scroll" .. dir .. "Button-"
  b:SetSize(20, 20)
  b:SetNormalTexture(art .. "Up")
  b:SetPushedTexture(art .. "Down")
  b:SetDisabledTexture(art .. "Disabled")
  b:SetHighlightTexture(art .. "Highlight", "ADD")
  b:SetScript("OnClick", onClick)
  W.Tip(b, dir == "Up" and "Move this line up" or "Move this line down")
  return b
end

-- p: the frame to fill; p.inner.width: its room. X: where the second column is.
-- exampleX: how far right of that the example tooltip goes; nil: under the boxes.
local function build(p, X, exampleX)
  views[#views + 1] = p
  local w = X - 40    -- room in the first

  local head = W.Label(p, "When the auction house opens, show", "GameFontNormal")
  head:SetPoint("TOPLEFT", 18, -18)

  p.radios = {}
  local prev = head
  for i, opt in ipairs(ns.FIRST_TABS) do
    local r = W.Check(p, opt.text, function()
      ns.db.firstTab = opt.value
      refresh()
    end)
    r.value = opt.value
    r:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", i == 1 and 4 or 0, i == 1 and -6 or -2)
    p.radios[i] = r
    prev = r
  end
  local why = W.Label(p, "Blizzard's Sell and Auctions tabs can't be picked: switching to them "
    .. "from an addon stops you using items from your bags until you /reload.")
  why:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, -6)
  why:SetWidth(w)
  why:SetTextColor(0.6, 0.6, 0.6)

  -- The second column.
  local simHead = W.Label(p, "Picking an item to resell selects auctions", "GameFontNormal")
  simHead:SetPoint("TOPLEFT", X, -18)
  p.similar = {}
  for i, x in ipairs(SIMILAR) do
    local y = -42 - (i - 1) * 26
    local l = W.Label(p, x.text .. ": up to")
    l:SetPoint("TOPLEFT", X + 4, y)
    local e = W.Edit(p, 36)
    e.kind = x.key
    e:SetNumeric(true)
    e:SetMaxLetters(3)
    e:SetPoint("TOPLEFT", X + 114, y + 4)
    e:SetScript("OnTextChanged", function(self, user)
      if user then ns.db.similar[x.key] = tonumber(W.Text(self)) or false end
    end)
    W.Label(p, "% over the cheapest"):SetPoint("LEFT", e, "RIGHT", 6, 0)
    p.similar[i] = e
  end
  local simNote = W.Label(p, "0 selects only the cheapest price. Empty selects every auction. Always only those that make your least profit each. You can still change the quantity yourself.")
  simNote:SetPoint("TOPLEFT", X + 4, -96)
  simNote:SetWidth(p.inner.width - X - 16)
  simNote:SetTextColor(0.6, 0.6, 0.6)

  local buyHead = W.Label(p, "Sage Buy and Sage Sell", "GameFontNormal")
  buyHead:SetPoint("TOPLEFT", simNote, "BOTTOMLEFT", -4, -16)
  p.keep = W.Check(p, "Keep my search after closing", function(on) ns.db.keepBuy = on end)
  p.keep:SetPoint("TOPLEFT", buyHead, "BOTTOMLEFT", 4, -4)
  W.Tip(p.keep, "Off: Sage Buy starts fresh each time you open the auction house. On: your search, filters, results and open item are still there.")
  p.bagToSell = W.Check(p, "Right-clicking a bag item opens Sage Sell", function(on) ns.db.bagToSell = on end)
  p.bagToSell:SetPoint("TOPLEFT", p.keep, "BOTTOMLEFT", 0, 0)
  W.Tip(p.bagToSell, "At the auction house. Off: it opens Blizzard's Sell tab, unless you're already on Sage Sell. On: it always opens Sage Sell with that item.")

  p.sellMax = W.Check(p, "Sell all you have, not one stack", function(on) ns.db.sellMax = on end)
  p.sellMax:SetPoint("TOPLEFT", p.bagToSell, "BOTTOMLEFT", 0, 0)
  W.Tip(p.sellMax, "The quantity Sage Sell fills in when you pick an item. Off: one stack, or one of an item that doesn't stack. On: all of them, as if you clicked Max.")

  p.sellBags = W.Check(p, "Show my bags in Sage Sell", function(on)
    ns.db.sellBags = on
    ns.Fire("SellBags")
  end)
  p.sellBags:SetPoint("TOPLEFT", p.sellMax, "BOTTOMLEFT", 0, 0)
  W.Tip(p.sellBags, "Off: the list of what you can sell is gone, and what's listed gets the room. Right-click an item in your own bags to sell it, or drop it on the form.")

  p.market = W.Check(p, "Show market values", function(on)
    ns.db.showMarket = on
    ns.Fire("ShowMarket")
    refresh()
  end)
  p.market:SetPoint("TOPLEFT", p.sellBags, "BOTTOMLEFT", 0, 0)
  W.Tip(p.market, "The average of the cheapest auctions in your last scan, and prices as a share of it. Off: they're gone from Sage Buy, Sage Sell, the item lookup and tooltips. You're still warned before a very bad deal.")

  local tipHead = W.Label(p, "Show on item tooltips", "GameFontNormal")
  tipHead:SetPoint("TOPLEFT", p.market, "BOTTOMLEFT", -4, -14)
  p.tips = {}
  local ARROWS = 38 -- room for them before each box
  for i = 1, #ns.TOOLTIP_LINES do
    local c
    c = W.Check(p, "", function(on) ns.db.tooltip[c.key] = on; refresh() end) -- show() says which line it is
    c:SetPoint("TOPLEFT", i == 1 and tipHead or p.tips[i - 1], "BOTTOMLEFT", i == 1 and ARROWS or 0, i == 1 and -4 or 0)
    c.up = arrow(p, "Up", function() ns.MoveTooltipLine(i, -1); refresh() end)
    c.up:SetPoint("RIGHT", c, "LEFT", -18, 0)
    c.down = arrow(p, "Down", function() ns.MoveTooltipLine(i, 1); refresh() end)
    c.down:SetPoint("RIGHT", c, "LEFT", 0, 0)
    p.tips[i] = c
  end

  p.example = exampleTooltip(p)
  if exampleX then
    p.example:SetPoint("TOPLEFT", tipHead, "TOPLEFT", exampleX, -14)
  else
    p.example:SetPoint("TOPLEFT", p.tips[#p.tips], "BOTTOMLEFT", 4 - ARROWS, -8)
  end

  -- The first column again.
  local scanHead = W.Label(p, "Scanning", "GameFontNormal")
  scanHead:SetPoint("TOPLEFT", why, "BOTTOMLEFT", -4, -16)

  p.auto = W.Check(p, "Scan prices when the auction house opens", function(on)
    ns.db.autoScan = on
    refresh()
  end)
  p.auto:SetPoint("TOPLEFT", scanHead, "BOTTOMLEFT", 4, -6)

  p.minutesLabel = W.Label(p, "unless scanned in the last")
  p.minutesLabel:SetPoint("TOPLEFT", p.auto, "BOTTOMLEFT", 26, -8)
  p.minutes = W.Edit(p, 40, saveMinutes)
  p.minutes:SetNumeric(true)
  p.minutes:SetMaxLetters(4)
  p.minutes:SetPoint("LEFT", p.minutesLabel, "RIGHT", 10, 0)
  p.minutes:SetScript("OnEditFocusLost", saveMinutes)
  p.after = W.Label(p, "minutes")
  p.after:SetPoint("LEFT", p.minutes, "RIGHT", 6, 0)

  local note = W.Label(p, ("At least %d, Blizzard's limit. Scans you started yourself count too."):format(MIN_GAP))
  note:SetPoint("TOPLEFT", p.minutesLabel, "BOTTOMLEFT", 0, -10)
  note:SetWidth(w - 26)
  note:SetTextColor(0.6, 0.6, 0.6)

  -- AuctionSage_Share puts its "Share scans" box here.
  local last, lastX = note, -30
  if AS.listeners.ScanPanel then
    local shareHead = W.Label(p, "Sharing", "GameFontNormal")
    shareHead:SetPoint("TOPLEFT", note, "BOTTOMLEFT", -30, -16)
    local share = CreateFrame("Frame", nil, p)
    share:SetSize(300, 50)
    share:SetPoint("TOPLEFT", shareHead, "BOTTOMLEFT", 4, -6)
    AS.Fire("ScanPanel", share)
    last, lastX = share, -4
  end

  -- Where there's room: beside the Sage Buy and Sage Sell boxes, or at the end of
  -- the first column.
  local miniHead = W.Label(p, "Minimap", "GameFontNormal")
  if exampleX then
    miniHead:SetPoint("TOPLEFT", buyHead, "TOPLEFT", 300, 0)
  else
    miniHead:SetPoint("TOPLEFT", last, "BOTTOMLEFT", lastX, -14)
  end
  p.minimap = W.Check(p, "Minimap button", function(on) ns.ShowMinimapButton(on) end)
  p.minimap:SetPoint("TOPLEFT", miniHead, "BOTTOMLEFT", 4, -4)

  p:SetScript("OnShow", refresh)
  refresh()
end

ns.AddPanel("settings", function(page)
  ns.Layout(page, true)
  build(page.list, 330, 205)
end)

local category
ns.On("Loaded", function()
  if not (Settings and Settings.RegisterCanvasLayoutCategory) then return end
  local p = CreateFrame("Frame")
  p:Hide()
  p.inner = { width = 620 }
  p:SetScript("OnShow", function() build(p, 315) end) -- made when first opened
  category = Settings.RegisterCanvasLayoutCategory(p, "Auction Sage")
  Settings.RegisterAddOnCategory(category)
end)

-- In the auction house its own page: the game's Options could close it.
function ns.OpenSettings()
  if ns.isOpen then return ns.SelectTab("settings") end
  if not category then return AS.Print("Open the auction house and click the cog.") end
  if InCombatLockdown and InCombatLockdown() then return AS.Print("The settings can't be opened in combat.") end
  Settings.OpenToCategory(category:GetID())
end
