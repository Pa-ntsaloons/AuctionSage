local _, ns = ...
local AS = AuctionSageLib

-- The lines, in the order they start out. The settings can turn each off
-- (db.tooltip) and move them (db.tooltipOrder: their keys, top to bottom).
ns.TOOLTIP_LINES = {
  { key = "vendor", text = "Vendor price" },
  { key = "lowest", text = "Auction price (the lowest)" },
  { key = "market", text = "Market value" },
  { key = "disenchant", text = "Disenchant value" },
  { key = "listed", text = "Amount listed and age" },
}

ns.On("Loaded", function(db)
  db.tooltip = db.tooltip or {}
  for _, x in ipairs(ns.TOOLTIP_LINES) do
    if db.tooltip[x.key] == nil then db.tooltip[x.key] = true end
  end
  -- Leave out lines that no longer exist, and add new ones at the end.
  local known, order = {}, {}
  for _, x in ipairs(ns.TOOLTIP_LINES) do known[x.key] = true end
  local function add(key)
    if known[key] then known[key] = nil; order[#order + 1] = key end
  end
  for _, key in ipairs(db.tooltipOrder or {}) do add(key) end
  for _, x in ipairs(ns.TOOLTIP_LINES) do add(x.key) end
  db.tooltipOrder = order
end)

-- Swaps a line with the one above (by = -1) or below it (by = 1).
function ns.MoveTooltipLine(i, by)
  local order = ns.db.tooltipOrder
  if order[i] and order[i + by] then order[i], order[i + by] = order[i + by], order[i] end
end

function ns.TooltipShows(key)
  if key == "market" and not ns.ShowsMarket() then return false end
  return ns.db ~= nil and ns.db.tooltip[key]
end

-- Coins within text drift by a pixel from line to line, as the game rounds each
-- one's place. So these are drawn on top of the line instead, always the same
-- distance from its right edge.
local ICONS = { "Copper", "Silver", "Gold" } -- right to left
local GAP, BETWEEN = 2, 5 -- after a number, and after a coin

local function newCoins(holder)
  local m = CreateFrame("Frame", nil, holder)
  m:SetSize(1, 1)
  for i, name in ipairs(ICONS) do
    local icon = m:CreateTexture(nil, "OVERLAY")
    icon:SetTexture("Interface\\MoneyFrame\\UI-" .. name .. "Icon")
    m[i] = { icon = icon, text = m:CreateFontString(nil, "OVERLAY", "GameTooltipText") }
  end
  return m
end

-- Shows money at the right edge of a line's right text, fs. holder: the frame
-- the line is on; n: which line. False when the font can't be measured.
function ns.DrawCoins(holder, n, fs, copper)
  local font, size, flags = fs:GetFont()
  if issecretvalue and (issecretvalue(font) or issecretvalue(size) or issecretvalue(flags)) then return false end
  local pair = font and size and ns.PairWidth(font, size, flags)
  if not pair then return false end
  copper = math.floor(copper + 0.5)
  local numbers = { copper % 100, math.floor(copper / 100) % 100, math.floor(copper / 10000) }
  local last = copper >= 10000 and 3 or copper >= 100 and 2 or 1
  local first = last == 3 and BreakUpLargeNumbers and BreakUpLargeNumbers(numbers[3]) or tostring(numbers[last])
  local firstWidth = ns.TextWidth(first, font, size, flags)
  if not firstWidth then return false end
  holder.asageCoins = holder.asageCoins or {}
  local m = holder.asageCoins[n] or newCoins(holder)
  holder.asageCoins[n] = m
  m:ClearAllPoints()
  m:SetPoint("RIGHT", fs, "RIGHT")
  for i, coin in ipairs(m) do coin.text:SetFont(font, size, flags) end
  size, pair = math.floor(size + 0.5), math.ceil(pair)
  local x = 0
  for i, coin in ipairs(m) do
    coin.icon:SetShown(i <= last)
    coin.text:SetShown(i <= last)
    if i <= last then
      coin.icon:SetSize(size, size)
      coin.icon:ClearAllPoints()
      coin.icon:SetPoint("RIGHT", m, "RIGHT", -x, 0)
      coin.text:SetText(i < last and ("%02d"):format(numbers[i]) or first)
      coin.text:ClearAllPoints()
      coin.text:SetPoint("RIGHT", m, "RIGHT", -x - size - GAP, 0)
      x = x + size + GAP + (i < last and pair + BETWEEN or math.ceil(firstWidth))
    end
  end
  m:Show()
  fs:SetText((" |TInterface\\Common\\spacer:1:%d|t"):format(x)) -- keeps the room free
  return true
end

function ns.HideCoins(holder)
  for _, m in pairs(holder.asageCoins or {}) do m:Hide() end
end

-- What each line says, or nothing when it doesn't apply. Money is a number.
-- d: { price (as from AS.GetPrice), source, vendor, disenchant }.
local SAYS = {
  lowest = function(d)
    if not d.price then return end
    local label = "Auction"
    if d.price.minT and not d.price.looked then label = label .. ", seen " .. AS.Ago(d.price.minT) end
    return label, d.price.min
  end,
  market = function(d) if d.price then return "Market value", d.price.market end end,
  vendor = function(d) if (d.vendor or 0) > 0 then return "Vendor price", d.vendor end end,
  disenchant = function(d) if (d.disenchant or 0) > 0 then return "Disenchant value", d.disenchant end end,
  listed = function(d)
    if d.price then return ("%d listed"):format(d.price.qty), d.source .. ", " .. AS.Ago(d.price.t), true end
  end,
}

-- Calls add(left, right, the colors of both, and the copper if right is money)
-- for each line that's on. The
-- settings draw their example with it too.
function ns.EachTooltipLine(d, add)
  for _, key in ipairs(ns.db and ns.db.tooltipOrder or {}) do
    if ns.TooltipShows(key) then
      local left, right, gray = SAYS[key](d)
      if left and gray then add(left, right, 0.6, 0.6, 0.6, 0.6, 0.6, 0.6)
      elseif left then add(left, ns.TipMoney(right), 1, 0.82, 0, 1, 1, 1, right) end
    end
  end
end

for _, tooltip in ipairs({ GameTooltip, ItemRefTooltip }) do
  tooltip:HookScript("OnTooltipCleared", ns.HideCoins)
  tooltip:HookScript("OnHide", ns.HideCoins)
end

local function addLine(tooltip, left, right, r, g, b, r2, g2, b2, copper)
  tooltip:AddDoubleLine(left, right, r, g, b, r2, g2, b2)
  local name, n = tooltip:GetName(), copper and tooltip:NumLines()
  if issecretvalue and (issecretvalue(name) or issecretvalue(n)) then return end
  local fs = name and n and _G[name .. "TextRight" .. n]
  if fs then ns.DrawCoins(tooltip, n, fs, copper) end -- otherwise the text stays
end

TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
  if tooltip == GameTooltip or tooltip == ItemRefTooltip then
    local id = data and data.id
    if not id or (issecretvalue and issecretvalue(id)) then return end
    local price, source = AS.GetPrice(id)
    ns.EachTooltipLine({
      price = price, source = source,
      vendor = ns.TooltipShows("vendor") and select(3, ns.ItemFacts(id)) or nil,
      disenchant = ns.TooltipShows("disenchant") and ns.Disenchant.Value(id) or nil,
    }, function(...) addLine(tooltip, ...) end)
  end
end)

-- Tells the companion which market's prices to download.
ns.Listen("PLAYER_ENTERING_WORLD", function()
  local key = AS.HomeKey()
  if key then ns.db.seen[key] = GetServerTime() end
end)

-- /asage price ...
function ns.PriceCommand(msg)
  local cmd, arg = msg:lower():match("^(%S*)%s*(%S*)")
  if cmd == "ruleset" then return AS.SetRuleset(ns.db, arg) end
  local key = AS.HomeKey()
  local scan = key and ns.db.scans[key]
  local app = key and AuctionSageAppData and AuctionSageAppData.houses[key]
  AS.Print("Prices for " .. AS.MarketText())
  print("  Your scan: " .. (scan and AS.Ago(scan.t) or "none yet (open the auction house and click Scan)"))
  print("  Shared prices: " .. (app and AS.Ago(app.t) or "none (needs the companion app)"))
  print("  /asage price ruleset normal|pvp|rp|rppvp|hardcore|auto - fix a wrong ruleset")
end
