-- Look an item up by name to see what it roughly goes for, anywhere: it uses
-- the prices you have, not the auction house. /asage lookup opens it.
local _, ns = ...
local AS = AuctionSageLib
local W = ns.W

local WIDTH, HEIGHT = 560, 460
local MOST = 200         -- items shown at once
local LOAD_BATCH = 300   -- names asked for each round; asking for thousands at once loses most
local LOOK_BATCH = 600   -- names looked at each round
local LOAD_ROUND = 0.5   -- seconds the game gets to send them
local LOAD_TRIES = 6     -- times to ask again for those that didn't come

local getItemInfo = C_Item and C_Item.GetItemInfo or GetItemInfo
local requestLoad = C_Item and C_Item.RequestLoadItemDataByID

local win
local lowest, pricesAt   -- the items with a price; only while the window is open
local lower              -- db.names.text in lower case; the same
local loading            -- { done, total } while names come in
local run = 0            -- bumped to stop loading

-- Prices are saved by item number, so finding one by name needs the names. The
-- game only sends them when asked. Kept as one text, "\nid:Name\nid:Name\n",
-- until the next patch: thousands of small ones would take far more memory.
ns.On("Loaded", function(db)
  local stamp = tostring(db.factsBuild) .. (GetLocale and GetLocale() or "")
  if not db.names or db.names.stamp ~= stamp then db.names = { stamp = stamp, text = "\n" } end
end)

-- The priced items whose name has every word, best match first, and how many
-- there are in all. Each: { itemID, name, min, market, qty }.
function ns.FindByName(search)
  search = search:lower():gsub("^%s+", ""):gsub("%s+$", "")
  local words = {}
  for word in search:gmatch("%S+") do words[#words + 1] = word end
  if #words == 0 then return {}, 0 end
  local prices = lowest or AS.LowestPrices()
  local text = ns.db.names.text
  local low = lower or text:lower()
  local found, from = {}, 1
  while true do
    local at = low:find(words[1], from, true)
    if not at then break end
    local start = at
    while low:byte(start - 1) ~= 10 do start = start - 1 end
    local stop = low:find("\n", at, true)
    local id, name = low:sub(start, stop - 1):match("^(%d+):(.*)$")
    id = tonumber(id)
    local fits = prices[id] ~= nil
    for _, word in ipairs(words) do fits = fits and name:find(word, 1, true) ~= nil end
    if fits then
      local rank = name == search and 1 or name:sub(1, #search) == search and 2 or 3
      local shown = text:sub(stop - #name, stop - 1)
      found[#found + 1] = { itemID = id, name = shown, order = W.NameOrder(shown), rank = rank }
    end
    from = stop
  end
  table.sort(found, function(a, b)
    if a.rank ~= b.rank then return a.rank < b.rank end
    if a.order ~= b.order then return a.order < b.order end
    return a.itemID < b.itemID
  end)
  local all = #found
  for i = all, 1, -1 do
    local r = found[i]
    local p = i <= MOST and AS.GetPrice(r.itemID)
    if p then r.min, r.market, r.qty = p.min, p.market, p.qty else table.remove(found, i) end
  end
  return found, all
end

local function age()
  local key = AS.HomeKey()
  local scan = key and ns.db.scans[key]
  local app = key and AuctionSageAppData and AuctionSageAppData.houses[key]
  if scan and not (app and app.t > scan.t) then return "Your scan, " .. AS.Ago(scan.t) end
  return app and "Shared prices, " .. AS.Ago(app.t) or ""
end

local function draw(keepOffset)
  local text = W.Text(win.box)
  local found, all = ns.FindByName(text)
  win.table:SetItems(found, keepOffset)
  local empty = ""
  if not next(lowest) then empty = "No prices yet. Open the auction house and click Scan prices."
  elseif text == "" then empty = "Type part of an item's name, or shift-click an item to fill it in."
  elseif #found == 0 then
    empty = loading and "Not found yet. Still loading item names..."
      or "Nothing by that name was for sale when prices were last scanned."
  end
  win.empty:SetText(empty)
  if loading then
    win.status:SetText(("Loading item names: %d of %d (kept for next time)"):format(loading.done, loading.total))
  else
    win.status:SetText(all > #found and ("The best %d of %d. Type more to narrow it down."):format(#found, all)
      or all > 0 and ("%d found"):format(all) or "")
  end
  win.age:SetText(age())
end

-- Gets the names that are missing, a batch at a time.
local function learn()
  run = run + 1
  local mine, known = run, {}
  for id in ns.db.names.text:gmatch("\n(%d+):") do known[tonumber(id)] = true end
  local queue = {}
  for id in pairs(lowest) do if not known[id] then queue[#queue + 1] = id end end
  loading = nil
  if #queue == 0 then return end
  table.sort(queue)
  loading = { done = 0, total = #queue }
  local at, tries, asked, late = 1, 0, {}, {}
  local function round()
    if run ~= mine then return end
    local lines = {}
    local function add(id)
      local name = getItemInfo(id)
      if not name then return false end
      lines[#lines + 1] = id .. ":" .. name .. "\n"
      return true
    end
    for _, id in ipairs(asked) do if not add(id) then late[#late + 1] = id end end
    asked = {}
    local stop = math.min(#queue, at + LOOK_BATCH - 1)
    while at <= stop and #asked < LOAD_BATCH do
      local id = queue[at]
      if not add(id) then
        asked[#asked + 1] = id
        if requestLoad then requestLoad(id) end
      end
      at = at + 1
    end
    if #lines > 0 then
      local new = table.concat(lines)
      ns.db.names.text = ns.db.names.text .. new
      lower = lower .. new:lower()
      loading.done = loading.done + #lines
    end
    if #asked == 0 and at > #queue then
      if #late == 0 or tries >= LOAD_TRIES then
        loading = nil
        return draw(true)
      end
      queue, late, at, tries = late, {}, 1, tries + 1
    end
    draw(true)
    C_Timer.After(#asked > 0 and LOAD_ROUND or 0, round)
  end
  round()
end

local function start()
  lowest, pricesAt = AS.LowestPrices(), AS.pricesAt
  lower = ns.db.names.text:lower()
  learn()
  draw()
end

local function buildFrame()
  local ok, f = pcall(CreateFrame, "Frame", "AuctionSageLookupFrame", UIParent, "PortraitFrameTemplate")
  if ok and f then
    if f.SetTitle then f:SetTitle("Auction Sage: Item lookup") end
    if f.SetPortraitToAsset then f:SetPortraitToAsset("Interface\\Icons\\INV_Misc_Spyglass_03") end
    return f
  end
  f = CreateFrame("Frame", "AuctionSageLookupFrame", UIParent, "BackdropTemplate")
  AS.Skin(f)
  local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", 0, 0)
  close:SetScript("OnClick", function() f:Hide() end)
  return f
end

local function build()
  win = buildFrame()
  win:Hide()
  win:SetSize(WIDTH, HEIGHT)
  win:SetPoint("CENTER")
  win:SetFrameStrata("HIGH")
  win:SetToplevel(true)
  win:SetMovable(true)
  win:SetClampedToScreen(true)
  win:EnableMouse(true)
  win:RegisterForDrag("LeftButton")
  win:SetScript("OnDragStart", win.StartMoving)
  win:SetScript("OnDragStop", win.StopMovingOrSizing)
  if UISpecialFrames then table.insert(UISpecialFrames, "AuctionSageLookupFrame") end -- Escape closes it

  win.box = W.Edit(win, 300, nil, "SearchBoxTemplate")
  win.box.takesItems = true
  win.box:SetPoint("TOPLEFT", 74, -34)
  win.box:HookScript("OnTextChanged", function() if win:IsShown() then draw() end end)

  local inset = W.Inset(win)
  inset:SetPoint("TOPLEFT", 8, -64)
  inset:SetPoint("BOTTOMRIGHT", -8, 28)
  win.table = W.Table(inset, { width = WIDTH - 22, height = HEIGHT - 98 }, {
    { title = "Item", width = 0, icon = true, key = "name", value = function(r) return r.name end },
    { title = "Auction", width = 112, justify = "RIGHT", money = true, key = "min", value = function(r) return r.min end },
    { title = "Market value", width = 112, hidden = function() return not ns.ShowsMarket() end, justify = "RIGHT", money = true, key = "market", value = function(r) return r.market end },
    { title = "Listed", width = 66, justify = "RIGHT", key = "qty", desc = true, value = function(r) return r.qty end },
  }, function(row, r)
    row.icon:SetTexture(ns.Icon(r.itemID))
    row.cells[1]:SetText(r.name)
    row.cells[1]:SetTextColor(ns.QualityColor((ns.ItemFacts(r.itemID))))
    row:Money(2, r.min)
    row:Money(3, r.market)
    row.cells[4]:SetText(r.qty)
  end, function(r)
    if IsModifiedClick and IsModifiedClick() then
      local link = select(2, getItemInfo(r.itemID))
      if link and HandleModifiedItemClick then HandleModifiedItemClick(link) end
    elseif ns.isOpen then
      ns.SearchFor(r.name)
    end
  end, "lookup")
  win.table:SetPoint("TOPLEFT", 3, -3)
  win.table.extraTooltip = function(tooltip)
    if ns.isOpen then tooltip:AddLine("Click to search for it in Sage Buy", 0.6, 0.6, 0.6) end
  end

  win.empty = W.Label(inset, "", "GameFontNormal")
  win.empty:SetPoint("TOPLEFT", 50, -90)
  win.empty:SetPoint("TOPRIGHT", -50, -90)
  win.empty:SetJustifyH("CENTER")
  win.status = W.Label(win, "")
  win.status:SetPoint("BOTTOMLEFT", 14, 10)
  win.age = W.Label(win, "")
  win.age:SetPoint("BOTTOMRIGHT", -14, 10)
  win.age:SetTextColor(0.6, 0.6, 0.6)

  win:SetScript("OnShow", start)
  win:SetScript("OnHide", function()
    run = run + 1
    lowest, lower, loading = nil, nil, nil
    win.table:SetItems({})
  end)
end

-- Opens the window, on that name if there is one.
function ns.Lookup(name)
  if not win then build() end
  win:Show()
  if name and name ~= "" then
    win.box:SetText(name:match("|h%[(.-)%]|h") or name)
    draw()
  end
  win.box:SetFocus()
end

function ns.ToggleLookup()
  if win and win:IsShown() then win:Hide() else ns.Lookup() end
end

AS.On("ScanDone", function()
  if win and win:IsShown() and pricesAt ~= AS.pricesAt then start() end
end)
