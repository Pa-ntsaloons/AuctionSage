-- Small building blocks for our pages, made of the same art as Blizzard's
-- auction house. Whatever a client lacks falls back to something plain.
local _, ns = ...
local AS = AuctionSageLib

local W = {}
ns.W = W

W.ROW = 20    -- height of a table row
W.HEADER = 19 -- height of its headings

-- Creates a frame from a template, or the fallback one if there's no such template.
local function create(kind, parent, template, fallback)
  local ok, f = pcall(CreateFrame, kind, nil, parent, template)
  if ok and f then return f end
  return CreateFrame(kind, nil, parent, fallback)
end

-- Shows Blizzard art on a texture. False when this client doesn't have it.
function W.Atlas(texture, name)
  if not (C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(name)) then return false end
  texture:SetAtlas(name)
  return true
end

-- A sunken panel like those in Blizzard's auction house.
function W.Inset(parent, atlas)
  local f = create("Frame", parent, "InsetFrameTemplate")
  local bg = f:CreateTexture(nil, "BACKGROUND", nil, 1)
  bg:SetPoint("TOPLEFT", 3, -3)
  bg:SetPoint("BOTTOMRIGHT", -3, 3)
  if not W.Atlas(bg, atlas or "auctionhouse-background-index") then bg:SetColorTexture(0.06, 0.055, 0.05, 1) end
  return f
end

-- The look of Blizzard's tooltips and menus, for our own menu and dialogs.
function W.Skin(frame)
  frame:SetBackdrop({
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 16, insets = { left = 4, right = 4, top = 4, bottom = 4 },
  })
  frame:SetBackdropColor(0.05, 0.05, 0.05, 0.97)
  frame:SetBackdropBorderColor(0.6, 0.55, 0.45, 1)
end

-- A Ctrl-click (or what the game's key bindings say) shows an item in the
-- dressing room, as everywhere else in the game. True when it was one.
function W.TryOn(itemID, link)
  if not itemID or not IsModifiedClick("DRESSUP") then return false end
  link = link or select(2, (C_Item and C_Item.GetItemInfo or GetItemInfo)(itemID))
  local show = DressUpLink or DressUpItemLink
  if link and show then show(link) end
  return true
end

function W.Label(parent, text, font)
  local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
  fs:SetText(text or "")
  fs:SetJustifyH("LEFT")
  return fs
end

function W.Button(parent, text, width, onClick)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(width or 80, 22)
  b:SetText(text)
  if onClick then b:SetScript("OnClick", onClick) end
  return b
end

-- The round arrow Blizzard has beside "Available", or a plain button.
function W.Refresh(parent, onClick)
  local ok, b = pcall(CreateFrame, "Button", nil, parent, "RefreshButtonTemplate")
  if not (ok and b and b.Icon) then
    if ok and b then b:Hide() end
    return W.Button(parent, "Refresh", 70, onClick)
  end
  b:SetScript("OnClick", onClick)
  return b
end

-- A button like the categories on the left of Blizzard's Buy tab.
-- b:SetSelected(on) marks the page that's showing.
function W.NavButton(parent, text, width, onClick)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(width, 21)
  local normal = b:CreateTexture(nil, "BACKGROUND")
  normal:SetAllPoints()
  -- level 1: a category; 2 and 3: what's inside one, like Blizzard's.
  function b:SetLevel(level)
    normal:SetAlpha(level == 3 and 0 or 1)
    if not (level == 2 and W.Atlas(normal, "auctionhouse-nav-button-secondary")) and not W.Atlas(normal, "auctionhouse-nav-button") then
      normal:SetColorTexture(0.2, 0.16, 0.12, level == 1 and 1 or 0.5)
    end
    self.label:ClearAllPoints()
    self.label:SetPoint("LEFT", 8 + (level - 1) * 9, 0)
    self.label:SetPoint("RIGHT", -4, 0)
  end
  b.chosen = b:CreateTexture(nil, "BORDER")
  b.chosen:SetAllPoints()
  if not W.Atlas(b.chosen, "auctionhouse-nav-button-select") then b.chosen:SetColorTexture(0.6, 0.45, 0.1, 0.6) end
  b.chosen:Hide()
  local over = b:CreateTexture(nil, "HIGHLIGHT")
  over:SetAllPoints()
  if not W.Atlas(over, "auctionhouse-nav-button-highlight") then over:SetColorTexture(1, 1, 1, 0.1) end
  b.label = W.Label(b, text, "GameFontNormalSmall")
  b.label:SetWordWrap(false)
  b.text = text
  b:SetLevel(1)
  b:SetScript("OnClick", onClick)
  function b:SetSelected(on)
    self.chosen:SetShown(on)
    self.label:SetFontObject(on and "GameFontHighlightSmall" or "GameFontNormalSmall")
  end
  return b
end

function W.Tip(frame, text)
  frame:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText(type(text) == "function" and text() or text, 1, 1, 1, 1, true)
    GameTooltip:Show()
  end)
  frame:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local edits = {}

function W.Edit(parent, width, onEnter, template)
  local e = create("EditBox", parent, template or "InputBoxTemplate", "InputBoxTemplate")
  e:SetSize(width, 20)
  e:SetAutoFocus(false)
  e:SetFontObject("ChatFontSmall")
  e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  e:SetScript("OnEnterPressed", function(self)
    self:ClearFocus()
    if onEnter then onEnter(self) end
  end)
  edits[#edits + 1] = e
  return e
end

function W.Text(e) return ((e:GetText() or ""):gsub("^%s+", ""):gsub("%s+$", "")) end

function W.Number(e)
  local n = tonumber(W.Text(e))
  if n and n > 0 then return math.floor(n) end
end

-- Three boxes for an amount of money: gold, silver, copper.
-- m:GetCopper() is nil while they're all empty. onChange runs as you type.
local COINS = { "Gold", "Silver", "Copper" }
local COIN_WORTH = { 10000, 100, 1 }

function W.Coin(n, size) return ("|TInterface\\MoneyFrame\\UI-%sIcon:%d:%d|t"):format(COINS[n], size or 11, size or 11) end

function W.MoneyEdit(parent, onEnter, onChange)
  local m = CreateFrame("Frame", nil, parent)
  m:SetSize(122, 20)
  m.boxes = {}
  local x = 5
  for n = 1, 3 do
    local w = n == 1 and 30 or 20
    local e = W.Edit(m, w, onEnter)
    e:SetPoint("LEFT", x, 0)
    e:SetNumeric(true)
    e:SetMaxLetters(n == 1 and 6 or 2)
    e:SetScript("OnTextChanged", function(_, user) if user and onChange then onChange() end end)
    e:SetScript("OnTabPressed", function() m.boxes[n % 3 + 1]:SetFocus() end)
    local coin = W.Label(m, W.Coin(n, 12))
    coin:SetPoint("LEFT", e, "RIGHT", 1, 0)
    m.boxes[n] = e
    x = x + w + 20
  end
  function m:GetCopper()
    local total, any = 0, false
    for n, e in ipairs(self.boxes) do
      local v = tonumber(W.Text(e))
      if v then total, any = total + math.floor(v) * COIN_WORTH[n], true end
    end
    return any and total or nil
  end
  -- Leading empty units stay blank: 5s is " 5 0", not "0 5 0".
  function m:SetCopper(copper)
    local left, started = copper, false
    for n, e in ipairs(self.boxes) do
      local v = left and math.floor(left / COIN_WORTH[n]) or 0
      if left then left = left - v * COIN_WORTH[n] end
      started = started or v > 0
      e:SetText(copper and (started or n == 3) and tostring(v) or "")
    end
  end
  function m:Tip(text) for _, e in ipairs(self.boxes) do W.Tip(e, text) end end
  return m
end

-- Shift-clicking an item while typing in one of our boxes puts its name in.
if hooksecurefunc and ChatEdit_InsertLink then
  hooksecurefunc("ChatEdit_InsertLink", function(link)
    if type(link) ~= "string" then return end
    for _, e in ipairs(edits) do
      if e:HasFocus() and e.takesItems then
        local name = link:match("|h%[(.-)%]|h")
        if name then e:SetText(name); e:SetCursorPosition(#name) end
        return
      end
    end
  end)
end

function W.Check(parent, text, onClick)
  local c = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
  c:SetSize(22, 22)
  c.label = W.Label(c, text)
  c.label:SetPoint("LEFT", c, "RIGHT", 0, 1)
  if onClick then c:SetScript("OnClick", function(self) onClick(self:GetChecked() and true or false) end) end
  return c
end

-- One of several choices, of which the page marks the chosen one.
function W.Radio(parent, text, onClick)
  local r = create("CheckButton", parent, "UIRadioButtonTemplate", "UICheckButtonTemplate")
  r:SetSize(16, 16)
  r.label = W.Label(r, text)
  r.label:SetPoint("LEFT", r, "RIGHT", 3, 0)
  r:SetScript("OnClick", onClick)
  return r
end

-- A button that opens a list of choices below it.
-- options(): array of { text, value }; onPick(value, text).
local menu
local MENU_ROWS = 18

local function menuFrame()
  if menu then return menu end
  menu = CreateFrame("Frame", "AuctionSageMenu", UIParent, "BackdropTemplate")
  menu:SetFrameStrata("FULLSCREEN_DIALOG")
  menu:SetClampedToScreen(true)
  menu:EnableMouse(true)
  menu:EnableMouseWheel(true)
  W.Skin(menu)
  menu.rows = {}
  for i = 1, MENU_ROWS do
    local r = CreateFrame("Button", nil, menu)
    r:SetHeight(16)
    r:SetPoint("TOPLEFT", 4, -4 - (i - 1) * 16)
    r:SetPoint("TOPRIGHT", -4, -4 - (i - 1) * 16)
    r:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    r.text = W.Label(r, "")
    r.text:SetPoint("LEFT", 4, 0)
    r.text:SetPoint("RIGHT", -4, 0)
    r.text:SetWordWrap(false)
    r:SetScript("OnClick", function(self)
      menu:Hide()
      menu.onPick(self.option.value, self.option.text)
    end)
    menu.rows[i] = r
  end
  menu:SetScript("OnMouseWheel", function(self, delta)
    self.offset = math.max(0, math.min(#self.options - MENU_ROWS, self.offset - delta * 3))
    self:Draw()
  end)
  function menu:Draw()
    for i, r in ipairs(self.rows) do
      local o = self.options[i + self.offset]
      r.option = o
      r.text:SetText(o and o.text or "")
      r:SetShown(o ~= nil)
    end
  end
  -- Close when the mouse wanders off for a moment.
  menu:SetScript("OnUpdate", function(self, elapsed)
    if self:IsMouseOver(8, -8, -8, 8) or (self.owner and self.owner:IsMouseOver()) then
      self.away = 0
    else
      self.away = (self.away or 0) + elapsed
      if self.away > 1 then self:Hide() end
    end
  end)
  return menu
end

function W.Picker(parent, width, options, onPick)
  local b = create("Button", parent, "UIMenuButtonStretchTemplate", "UIPanelButtonTemplate")
  b:SetSize(width, 22)
  local arrow = b:CreateTexture(nil, "OVERLAY")
  arrow:SetTexture("Interface\\ChatFrame\\ChatFrameExpandArrow")
  arrow:SetSize(12, 12)
  arrow:SetPoint("RIGHT", -4, 0)
  b:SetScript("OnClick", function(self)
    local m = menuFrame()
    if m:IsShown() and m.owner == self then return m:Hide() end
    m.owner, m.onPick, m.offset, m.away = self, onPick, 0, 0
    m.options = options()
    if #m.options == 0 then return end
    m:SetSize(math.max(width, 160), 8 + math.min(#m.options, MENU_ROWS) * 16)
    m:ClearAllPoints()
    m:SetPoint("TOPLEFT", self, "BOTTOMLEFT", 0, -2)
    m:Draw()
    m:Show()
  end)
  return b
end

-- A table that looks like Blizzard's auction lists: headings, striped rows,
-- a scroll bar. Fills `parent` (an inset) from `top` down to `bottom`.
-- columns: array of { title, width, justify, money, key, value, desc }.
--   The first may have icon = true; one may have width 0 to take the rest.
--   money: the amount is shown in lined-up gold, silver and copper.
--   key, value(item): clicking the heading sorts by that; again reverses it.
--   desc: biggest first on the first click.
-- draw(row, item) fills row.cells[i] or calls row:Money(i, copper, color,
-- text) (text: shown when copper is nil), and may set row.itemID for the
-- tooltip. onClick(item, button). size: the { width, height } it fills.
-- A column with hidden = function() takes no room while that returns true.
-- at: where the column stands from the left, when that isn't its number.
-- t.selected: the item marked, or t.isSelected(item) to mark several.
-- sortName: where the player's choice is kept. default: { key, desc } to
-- start with; without one a third click goes back to the list's own order.
local BAR = 14

function W.Table(parent, size, columns, draw, onClick, sortName, default)
  local ROW, HEADER = W.ROW, W.HEADER
  local nRows = math.max(5, math.floor((size.height - HEADER) / ROW))
  local t = CreateFrame("Frame", nil, parent)
  t:SetSize(size.width, HEADER + nRows * ROW)
  t.items, t.offset, t.rows, t.heads, t.raw = {}, 0, {}, {}, {}
  ns.db.sorts = ns.db.sorts or {}
  local sorts = ns.db.sorts
  t:EnableMouseWheel(true)
  local order = {}
  local function isHidden(c) return c.hidden ~= nil and c.hidden() end
  for i, c in ipairs(columns) do
    order[i] = c
    c.at = c.at or i
  end
  table.sort(order, function(a, b) return a.at < b.at end)

  for i, c in ipairs(columns) do
    local h = create("Button", t, "ColumnDisplayButtonShortTemplate")
    h.label = W.Label(h, c.title, "GameFontHighlightSmall")
    h.label:SetPoint("LEFT", 8, 0)
    h.label:SetPoint("RIGHT", -8, 0)
    h.label:SetJustifyH(c.justify or "LEFT")
    h.arrow = h:CreateTexture(nil, "OVERLAY")
    h.arrow:SetSize(9, 8)
    if c.justify == "RIGHT" and not c.money then
      h.arrow:SetPoint("LEFT", 5, 0)
    else -- right after the words, like Blizzard's
      h.label:SetJustifyH("LEFT")
      h.arrow:SetPoint("LEFT", 8 + (h.label:GetStringWidth() or 40) + 4, 0)
    end
    h.hasArrow = W.Atlas(h.arrow, "auctionhouse-ui-sortarrow")
    h.arrow:Hide()
    h.key = c.key
    if c.key then
      h:SetScript("OnClick", function() t:SortBy(c) end)
      W.Tip(h, "Click to sort by this. Click again to reverse it.")
    end
    t.heads[i] = h
  end

  local function current()
    local by = sorts[sortName] or default
    for _, c in ipairs(columns) do
      if by and c.key == by.key and isHidden(c) then return default end
    end
    return by
  end

  function t:SortBy(c)
    local now = current()
    local first = c.desc or false
    if not now or now.key ~= c.key then
      sorts[sortName] = { key = c.key, desc = first }
    elseif now.desc == first or default then
      sorts[sortName] = { key = c.key, desc = not now.desc }
    else
      sorts[sortName] = nil
    end
    self:SetItems(self.raw)
  end

  -- The items in the order chosen; ones without a value go last either way.
  local function sorted(items)
    local by, column = current(), nil
    for i, c in ipairs(columns) do
      local h, on = t.heads[i], by ~= nil and c.key ~= nil and c.key == by.key
      if on then column = c end
      h.arrow:SetShown(h.hasArrow and on)
      if on and h.hasArrow then h.arrow:SetTexCoord(0, 1, by.desc and 0 or 1, by.desc and 1 or 0) end
      h.label:SetFontObject(on and "GameFontNormalSmall" or "GameFontHighlightSmall")
    end
    local list, place, values = {}, {}, {}
    for i, item in ipairs(items) do
      list[i] = item
      if column then
        local v = column.value(item)
        place[item], values[item] = i, type(v) == "string" and W.NameOrder(v) or v
      end
    end
    if column then
      table.sort(list, function(a, b)
        local x, y = values[a], values[b]
        if x == y then return place[a] < place[b] end
        if x == nil then return false end
        if y == nil then return true end
        if by.desc then return x > y end
        return x < y
      end)
    end
    return list
  end

  for i = 1, nRows do
    local r = CreateFrame("Button", nil, t)
    r:SetHeight(ROW)
    r:SetPoint("TOPLEFT", 0, -HEADER - (i - 1) * ROW)
    r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    if i % 2 == 1 then
      local stripe = r:CreateTexture(nil, "BACKGROUND")
      stripe:SetAllPoints()
      if not W.Atlas(stripe, "auctionhouse-rowstripe-1") then stripe:SetColorTexture(1, 1, 1, 0.04) end
    end
    r.selected = r:CreateTexture(nil, "BORDER")
    r.selected:SetAllPoints()
    r.selected:SetBlendMode("ADD")
    if not W.Atlas(r.selected, "auctionhouse-ui-row-select") then r.selected:SetColorTexture(0.85, 0.6, 0.2, 0.25) end
    r.selected:Hide()
    local over = r:CreateTexture(nil, "HIGHLIGHT")
    over:SetAllPoints()
    over:SetBlendMode("ADD")
    if not W.Atlas(over, "auctionhouse-ui-row-highlight") then over:SetColorTexture(1, 1, 1, 0.08) end
    r.cells, r.coins, r.amounts = {}, {}, {}
    for n, c in ipairs(columns) do
      if c.icon then
        r.icon = r:CreateTexture(nil, "ARTWORK")
        r.icon:SetSize(16, 16)
      end
      local fs = W.Label(r, "", n == 1 and "GameFontHighlight" or nil)
      fs:SetJustifyH(c.justify or "LEFT")
      fs:SetWordWrap(false)
      r.cells[n] = fs
      if c.money then
        local parts = {}
        for coin = 1, 3 do
          local part = W.Label(r, "")
          part:SetJustifyH("RIGHT")
          part:SetWordWrap(false)
          parts[coin] = part
        end
        r.coins[n] = parts
      end
    end
    -- An amount in its three columns, from its biggest coin down.
    function r:Money(n, copper, color, text)
      self.amounts[n] = copper
      self.cells[n]:SetText(copper and "" or text or "")
      local left, started = math.floor((copper or 0) + 0.5), false
      for coin, part in ipairs(self.coins[n]) do
        local v = math.floor(left / COIN_WORTH[coin])
        left = left - v * COIN_WORTH[coin]
        started = started or v > 0
        local show = copper and (started or coin == 3)
        part:SetText(show and ((color or "|cffffffff") .. v .. "|r" .. W.Coin(coin, 10)) or "")
      end
    end
    r:SetScript("OnClick", function(self, button)
      if not self.item or W.TryOn(self.itemID or self.item.itemID, self.item.link) then return end
      onClick(self.item, button)
    end)
    r:SetScript("OnEnter", function(self)
      local id = self.itemID or (self.item and self.item.itemID)
      if not id then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      if self.item.link then GameTooltip:SetHyperlink(self.item.link) else GameTooltip:SetItemByID(id) end
      if t.extraTooltip then t.extraTooltip(GameTooltip, self.item) end
      GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function() GameTooltip:Hide() end)
    t.rows[i] = r
  end

  function t:SetTableWidth(total)
    local width, x = total - BAR, 0
    self.total = total
    self:SetWidth(total)
    local fixed = 0
    for _, c in ipairs(columns) do fixed = fixed + (isHidden(c) and 0 or c.width) end
    for _, c in ipairs(order) do
      c.x, c.w = x, isHidden(c) and 0 or c.width > 0 and c.width or (width - fixed)
      x = x + c.w
    end
    for i, c in ipairs(columns) do
      self.heads[i]:ClearAllPoints()
      self.heads[i]:SetPoint("TOPLEFT", c.x, 0)
      self.heads[i]:SetSize(math.max(1, c.w), HEADER)
      self.heads[i]:SetShown(not isHidden(c))
    end
    for _, r in ipairs(self.rows) do
      r:SetWidth(width)
      for n, c in ipairs(columns) do
        local left = c.icon and 27 or 8
        if c.icon then
          r.icon:ClearAllPoints()
          r.icon:SetPoint("LEFT", c.x + 6, 0)
        end
        r.cells[n]:ClearAllPoints()
        r.cells[n]:SetPoint("LEFT", c.x + left, 0)
        r.cells[n]:SetWidth(math.max(1, c.w - left - 8))
        r.cells[n]:SetShown(not isHidden(c))
        for coin, part in ipairs(r.coins[n] or {}) do
          part:ClearAllPoints()
          part:SetShown(not isHidden(c))
          part:SetPoint("RIGHT", r, "LEFT", c.x + c.w - 5 - (3 - coin) * 27, 0)
        end
      end
    end
  end
  t:SetTableWidth(size.width)

  -- The scroll bar, only there when there's more than fits.
  local bar = CreateFrame("Slider", nil, t)
  bar:SetOrientation("VERTICAL")
  bar:SetWidth(BAR - 4)
  bar:SetPoint("TOPRIGHT", 0, -HEADER)
  bar:SetPoint("BOTTOMRIGHT", 0, 0)
  local track = bar:CreateTexture(nil, "BACKGROUND")
  track:SetAllPoints()
  track:SetColorTexture(0, 0, 0, 0.4)
  local thumb = bar:CreateTexture(nil, "ARTWORK")
  thumb:SetSize(BAR - 6, 36)
  thumb:SetColorTexture(0.5, 0.43, 0.33, 0.9)
  bar:SetThumbTexture(thumb)
  bar:SetValueStep(1)
  local moving
  bar:SetScript("OnValueChanged", function(_, value)
    if moving then return end
    t.offset = math.floor((value or 0) + 0.5)
    t:Draw()
  end)

  t:SetScript("OnMouseWheel", function(self, delta)
    self.offset = self.offset - delta * 3
    self:Draw()
  end)

  function t:SetItems(items, keepOffset)
    self.raw = items
    self.items = sorted(items)
    if self.isFirst then -- some stay on top, whatever it's sorted by
      local top, rest = {}, {}
      for _, x in ipairs(self.items) do table.insert(self.isFirst(x) and top or rest, x) end
      for _, x in ipairs(rest) do top[#top + 1] = x end
      self.items = top
    end
    if not keepOffset then self.offset = 0 end
    self:Draw()
  end

  function t:Draw()
    local most = math.max(0, #self.items - nRows)
    self.offset = math.max(0, math.min(most, self.offset))
    moving = true
    bar:SetShown(most > 0)
    bar:SetMinMaxValues(0, most)
    bar:SetValue(self.offset)
    moving = false
    for i, r in ipairs(self.rows) do
      local item = self.items[i + self.offset]
      r.item, r.itemID = item, nil
      r:SetShown(item ~= nil)
      if item then
        draw(r, item)
        if self.isSelected then r.selected:SetShown(self.isSelected(item))
        else r.selected:SetShown(item == self.selected) end
      end
    end
  end

  -- Again in order, when what it sorts by has changed (names load late).
  function t:Resort() self:SetItems(self.raw or {}, true) end

  t:SetItems({})
  for _, c in ipairs(columns) do
    if c.hidden then
      ns.On("ShowMarket", function() t:SetTableWidth(t.total); t:Resort() end)
      break
    end
  end
  return t
end

-- A name to sort by, so that Page 2 comes before Page 12: every number in it
-- gets the same length.
function W.NameOrder(name)
  return (name:gsub("%d+", function(n) return ("0"):rep(10 - #n) .. n end))
end

-- A yes/no box in the middle of the screen. text may hold several lines.
-- The game only lets addons post, buy or cancel from a click, so onOK runs
-- first thing in the click, before the box is hidden or anything else.
local ask
function W.Confirm(text, okText, onOK)
  if not ask then
    ask = CreateFrame("Frame", "AuctionSageAsk", UIParent, "BackdropTemplate")
    ask:SetSize(340, 150)
    ask:SetPoint("CENTER", 0, 120)
    ask:SetFrameStrata("DIALOG")
    ask:EnableMouse(true)
    ask:SetClampedToScreen(true)
    W.Skin(ask)
    ask.text = W.Label(ask, "", "GameFontHighlight")
    ask.text:SetPoint("TOPLEFT", 16, -16)
    ask.text:SetPoint("TOPRIGHT", -16, -16)
    ask.text:SetJustifyH("CENTER")
    ask.ok = W.Button(ask, "OK", 130, function()
      if ask.onOK then ask.onOK() end
      ask:Hide()
    end)
    ask.ok:SetPoint("BOTTOMRIGHT", ask, "BOTTOM", -4, 12)
    ask.cancel = W.Button(ask, "Cancel", 130, function() ask:Hide() end)
    ask.cancel:SetPoint("BOTTOMLEFT", ask, "BOTTOM", 4, 12)
    if UISpecialFrames then table.insert(UISpecialFrames, "AuctionSageAsk") end -- Escape closes it
  end
  ask.text:SetText(text)
  ask.ok:SetText(okText or "OK")
  ask.onOK = onOK
  ask:SetHeight(math.max(110, (ask.text:GetStringHeight() or 40) + 64))
  ask:Show()
  return ask
end

function W.HideConfirm() if ask then ask:Hide() end end
