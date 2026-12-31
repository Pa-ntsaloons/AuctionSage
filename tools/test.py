"""Clicks through Auction Sage's search, lists and buying against a fake
auction house, in Lua 5.1. Needs: pip install lupa. Run from the project root."""
import pathlib
from lupa import lua51

ROOT = pathlib.Path(__file__).resolve().parent.parent.parent # the addon folders
STUBS = r'''
now, timers, frames, printed, calls = 0, {}, {}, {}, {}
print = function(...) printed[#printed+1] = table.concat({...}, " ") end
function log(...) calls[#calls+1] = table.concat({...}, " ") end
local methods = {
  SetScript = function(s, n, f) s.scripts[n] = f end,
  GetScript = function(s, n) return s.scripts[n] end,
  CreateFontString = function(s) return widget(s) end,
  CreateTexture = function(s) return widget(s) end,
  SetText = function(s, t) s.text = t ~= nil and tostring(t) or nil end,
  GetText = function(s) return s.text end,
  -- The game refuses missing colors.
  SetTextColor = function(_, r, g, b) assert(type(r) == "number" and type(g) == "number" and type(b) == "number", "bad argument to SetTextColor") end,
  SetBackdropColor = function(_, r, g, b) assert(type(r) == "number" and type(g) == "number" and type(b) == "number", "bad argument to SetBackdropColor") end,
  SetEnabled = function(s, v) s.enabled = v and true or false end,
  Enable = function(s) s.enabled = true end,
  Disable = function(s) s.enabled = false end,
  IsEnabled = function(s) return s.enabled ~= false end,
  SetChecked = function(s, v) s.checked = v and true or false end,
  GetChecked = function(s) return s.checked end,
  Show = function(s) local was = s.shown; s.shown = true; if not was and s.scripts.OnShow then s.scripts.OnShow(s) end end,
  Hide = function(s) local was = s.shown; s.shown = false; if was and s.scripts.OnHide then s.scripts.OnHide(s) end end,
  SetShown = function(s, v) if v then s:Show() else s:Hide() end end,
  IsShown = function(s) return s.shown end,
  IsVisible = function(s) local w = s; while w do if not w.shown then return false end; w = w.parent end; return true end,
  GetWidth = function() return 400 end, GetHeight = function() return 500 end,
  HasFocus = function(s) return focus == s end,
  SetFocus = function(s) focus = s end, ClearFocus = function(s) if focus == s then focus = nil end end,
  Click = function(s, button) if s.enabled ~= false and s.scripts.OnClick then s.scripts.OnClick(s, button or "LeftButton") end end,
  GetParent = function(s) return s.parent end,
  HookScript = function(s, k, f) local old = s.scripts[k]; s.scripts[k] = function(...) if old then old(...) end; f(...) end end,
  IsMouseOver = function() return true end,
  SetAttribute = function(s, k, v) s.attrs = rawget(s, "attrs") or {}; s.attrs[k] = v end,
}
function widget(parent)
  local w = { scripts = {}, shown = true, parent = parent, children = {} }
  if parent then table.insert(parent.children, w) end
  return setmetatable(w, { __index = function(_, k)
    if methods[k] then return methods[k] end
    if type(k) == "string" and k:match("^%u") then return function() end end
  end })
end
UIParent = widget()
Minimap = widget()
Minimap.GetCenter = function() return 100, 100 end; Minimap.GetEffectiveScale = function() return 1 end
GetCursorPosition = function() return 100, 200 end
function CreateFrame(_, name, parent) local w = widget(parent or UIParent); frames[#frames+1] = w; if name then _G[name] = w end; return w end
ms, slow = 0, 0 -- slow: milliseconds that pass between looks at the clock
debugprofilestop = function() ms = ms + slow; return ms end
-- Only events a frame asked for reach it, as in the game.
methods.RegisterEvent = function(s, ev) s.events = rawget(s, "events") or {}; s.events[ev] = true end
methods.UnregisterEvent = function(s, ev) if rawget(s, "events") then s.events[ev] = nil end end
function fire(ev, ...) for _, f in ipairs(frames) do if f.scripts.OnEvent and rawget(f, "events") and f.events[ev] then f.scripts.OnEvent(f, ev, ...) end end end
GetTime = function() return now end
IsShiftKeyDown = function() return shiftDown == true end
IsModifiedClick = function(what) return ctrlDown == true and (what == nil or what == "DRESSUP") end
DressUpLink = function(link) log("try on", link) end
GetCursorInfo = function() if onCursor then return "item", onCursor, "|Hitem:" .. onCursor .. "|h[x]|h" end end
ClearCursor = function() onCursor = nil end
-- Timers run in time order; advance(s) moves the clock on.
function advance(s)
  local stop = now + (s or 0)
  while true do
    table.sort(timers, function(a, b) return a.at < b.at or a.at == b.at and a.n < b.n end)
    local t = timers[1]
    if not t or t.at > stop then break end
    table.remove(timers, 1); now = math.max(now, t.at); t.f()
  end
  now = stop
end
local n = 0
C_Timer = { After = function(d, f) n = n + 1; timers[#timers+1] = { at = now + d, f = f, n = n } end, NewTicker = function(d, f)
  local t = { Cancel = function(s) if not s.off then s.off = true; tickers = tickers - 1 end end }
  local function again() if t.off then return end f(); C_Timer.After(d, again) end
  tickers = (tickers or 0) + 1; C_Timer.After(d, again); return t end }
Enum = { GameRule = { PvPRuleset = 1, RPRuleset = 2, HardcoreRuleset = 3 }, TooltipDataType = { Item = 0 },
  AuctionHouseFilter = { PoorQuality = 1, CommonQuality = 2, UncommonQuality = 3, RareQuality = 4, EpicQuality = 5, LegendaryQuality = 6, ArtifactQuality = 7, UsableOnly = 9 },
  AuctionHouseSortOrder = { Price = 0, Name = 1, Buyout = 4 } }
C_GameRules = { IsGameRuleActive = function() return false end }
C_CVar = { GetCVar = function(n) return n == "portal" and "US" or nil end }
UnitFactionGroup = function() return "Alliance" end
GetServerTime = function() return now end
GetCoinTextureString = function(c) return tostring(c) end
money = 1000000
GetMoney = function() return money end
-- The fake auction house.
names = { [2770] = "Copper Ore", [2772] = "Iron Ore", [2589] = "Linen Cloth", [6256] = "Fishing Pole", [9999] = "Bracers of Testing",
  [11083] = "Soul Dust", [11082] = "Greater Astral Essence", [11084] = "Large Glimmering Shard" }
commodity = { [2770] = true, [2772] = true, [2589] = true }
-- quality, required level, vendor price, class (2 weapon, 4 armor, 7 trade goods)
details = { [2772] = { 1, 0, 5000, 7 }, [6256] = { 1, 1, 10, 2 }, [9999] = { 2, 22, 300, 4 } }
listings = {
  [2770] = { { unit = 1000, qty = 50 }, { unit = 1200, qty = 40 }, { unit = 3000, qty = 100 } },
  [2772] = { { unit = 4000, qty = 30 } },
  [2589] = { { unit = 500, qty = 20 } },
  [6256] = { { id = 1, price = 500, qty = 1 }, { id = 2, price = 900, qty = 1 } },
  [9999] = { { id = 5, price = 1000, qty = 1 }, { id = 6, price = 5000, qty = 1 } },
}
priceBump = 0
local function cheapest(id) return listings[id][1] and (listings[id][1].unit or listings[id][1].price) or 0 end
local function total(id, qty)
  local t, left = 0, qty
  for _, r in ipairs(listings[id]) do local take = math.min(left, r.qty); t = t + take * r.unit; left = left - take end
  return t
end
local function key(id) return { itemID = id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 } end
C_Item = {
  GetItemInfoInstant = function(id) local d = details[id] or { 1, 0, 0, 7 }; return id, "", "", "", 134, d[4] end,
  GetItemInfo = function(id)
    if not names[id] then return nil end
    local d = details[id] or { 1, 0, 0, 7 }
    return names[id], "", d[1], 1, d[2], "", "", commodity[id] and 20 or 1, "", 134, d[3], d[4]
  end,
  GetItemCount = function() return 0 end,
  RequestLoadItemDataByID = function(id) requestItem(id) end,
}
function requestItem() end
C_AuctionHouse = {
  IsThrottledMessageSystemReady = function() return true end,
  GetNumReplicateItems = function() return 0 end,
  SendBrowseQuery = function(q)
    log("browse", q.searchString)
    C_Timer.After(0, function()
      browse = {}
      for id, name in pairs(names) do
        if name:lower():find(q.searchString:lower(), 1, true) then
          browse[#browse+1] = { itemKey = key(id), totalQuantity = 1, minPrice = cheapest(id) }
        end
      end
      table.sort(browse, function(a, b) return a.itemKey.itemID < b.itemKey.itemID end)
      fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
    end)
  end,
  HasFullBrowseResults = function() return true end,
  GetBrowseResults = function() return browse end,
  GetItemKeyInfo = function(k) return { itemID = k.itemID, itemName = names[k.itemID], quality = 1, isCommodity = commodity[k.itemID] or false } end,
  SendSearchQuery = function(k)
    log("search", k.itemID)
    C_Timer.After(0, function()
      if commodity[k.itemID] then fire("COMMODITY_SEARCH_RESULTS_UPDATED", k.itemID) else fire("ITEM_SEARCH_RESULTS_UPDATED", k) end
    end)
  end,
  GetNumCommoditySearchResults = function(id) return #(listings[id] or {}) end,
  GetCommoditySearchResultInfo = function(id, i) local r = listings[id][i]; return { unitPrice = r.unit, quantity = r.qty, numOwnerItems = r.own or 0, containsOwnerItem = r.mine, totalNumberOfOwners = 1 } end,
  HasFullCommoditySearchResults = function() return true end,
  GetNumItemSearchResults = function(k) return #(listings[k.itemID] or {}) end,
  GetItemSearchResultInfo = function(k, i) local r = listings[k.itemID][i]; return { auctionID = r.id, buyoutAmount = r.price, quantity = r.qty, owners = r.owners or {}, totalNumberOfOwners = r.nOwners or 1, minBid = r.minBid, bidAmount = r.bid, bidder = r.bidder, timeLeftSeconds = r.left } end,
  HasFullItemSearchResults = function() return true end,
  StartCommoditiesPurchase = function(id, qty)
    log("start", id, qty)
    C_Timer.After(0, function() local t = total(id, qty) + priceBump; fire("COMMODITY_PRICE_UPDATED", math.ceil(t / qty), t) end)
  end,
  ConfirmCommoditiesPurchase = function(id, qty)
    log("confirm", id, qty)
    local left = qty
    for _, r in ipairs(listings[id]) do local take = math.min(left, r.qty); r.qty = r.qty - take; left = left - take end
    for i = #listings[id], 1, -1 do if listings[id][i].qty == 0 then table.remove(listings[id], i) end end
    C_Timer.After(0, function() fire("COMMODITY_PURCHASE_SUCCEEDED") end)
  end,
  CancelCommoditiesPurchase = function() log("cancel") end,
  -- Like the real one, says nothing when it works.
  PlaceBid = function(id, amount)
    log("bid", id, amount)
    for k, r in ipairs(listings[6256]) do
      if r.id == id and amount < (r.price or math.huge) then
        if not refuseBid then r.bid, r.bidder, r.minBid = amount, UnitGUID("player"), amount + 5 end
        break
      end
      if r.id == id then r.qty = r.qty - 1; if r.qty == 0 then table.remove(listings[6256], k) end; break end
    end
  end,
}
Settings = {
  RegisterCanvasLayoutCategory = function(f) optionsPage = f; return { GetID = function() return 77 end } end,
  RegisterAddOnCategory = function() end,
  OpenToCategory = function(id) log("options", id) end,
}
TooltipDataProcessor = { AddTooltipPostCall = function(_, fn) tooltipCall = fn end }
function hooksecurefunc(a, b, c)
  if type(a) == "table" then local old = a[b]; a[b] = function(...) local r = old and old(...); c(...); return r end end
end
function PanelTemplates_SelectTab(t) t.selected = true end
function PanelTemplates_DeselectTab(t) t.selected = false end
GameTooltip, ItemRefTooltip, SlashCmdList = widget(), widget(), {}
-- An Auctionator with a list another addon sent it, as ProfessionSage does.
local function list(name, items, temp)
  return { GetName = function() return name end, GetAllItems = function() return items end, IsTemporary = function() return temp end }
end
atrLists = { list("ProfessionSage", { '"Copper Ore";;;;;;;;;;;#;;73', '"Linen Cloth";;;;;;;;;;;#;;20' }),
             list("Recent", { "ore" }, true) }
Auctionator = { Shopping = { ListManager = {
  GetCount = function() return #atrLists end,
  GetByIndex = function(_, i) return atrLists[i] end,
} } }
-- Finding things in the window.
function find(root, pred)
  if pred(root) then return root end
  for _, c in ipairs(root.children) do local r = find(c, pred); if r then return r end end
end
function button(root, text) return find(root, function(w) return w.scripts.OnClick and w.text == text and w:IsVisible() and w.enabled ~= false end) end
function label(root, pattern) return find(root, function(w) return w.text and w.text:find(pattern) and w:IsVisible() end) end
function row(root, text)
  return find(root, function(w) return w.cells and w.item and w:IsVisible() and w.cells[1].text and w.cells[1].text:find(text, 1, true) == 1 end)
end
function pick(picker, text)
  picker:Click()
  for _, r in ipairs(AuctionSageMenu.rows) do if r.option and r.option.text:find(text, 1, true) then return r:Click() end end
  error("no menu option " .. text)
end
'''

L = lua51.LuaRuntime(unpack_returned_tuples=True)
L.execute(STUBS)
g = L.globals()
spaces = {}
for a in ("Auction", "Share"):
    folder = "AuctionSage" if a == "Auction" else "AuctionSage_" + a
    d = ROOT / folder
    spaces[a] = L.eval("{}")
    for line in (d / (folder + ".toc")).read_text(encoding="utf-8").splitlines():
        if line.endswith(".lua"):
            path = d / line
            r = g.loadstring(path.read_text(encoding="utf-8"), "@" + a + "/" + line)
            assert not isinstance(r, tuple), r
            r(folder, spaces[a])
    g.fire("ADDON_LOADED", folder)
ns = spaces["Auction"]
g.fire("PLAYER_ENTERING_WORLD")

def calls():
    out = list(g.calls.values()); L.execute("calls = {}"); return out

# 1. The pieces on their own.
pm = ns.ParseMoney
assert (pm("12"), pm("1.5"), pm("1g 50s"), pm("75s"), pm("20c"), pm("2g5c"), pm(""), pm("lots")) == (120000, 15000, 15000, 7500, 20, 20005, None, None)
e = ns.Lists.Parse('"Copper Ore";;;;;;;;;;;#;;73')
assert (e.text, e.exact, e.qty, e.tier) == ("Copper Ore", True, 73, None), dict(e)
e = ns.Lists.Parse('Bracers;Armor/Cloth;10;20;5;30;;;1.5;2;3;;;')
assert (e.text, e.exact, e.category, e.minItemLevel, e.maxItemLevel, e.minLevel, e.maxLevel, e.minPrice, e.maxPrice, e.quality, e.qty) == \
    ("Bracers", False, "Armor/Cloth", 10, 20, 5, 30, 15000, 20000, 3, None)
assert ns.Lists.Compose(e) == "Bracers;Armor/Cloth;10;20;5;30;;;1.5;2;3;;;"
rows = L.eval("{ {unit=10, qty=50, own=0}, {unit=12, qty=50, own=10}, {unit=99, qty=5, own=0} }")
assert ns.Query.Cost(rows, 73)[:3] == (50 * 10 + 23 * 12, 73, 12)
assert ns.Query.Cost(rows, 500)[:2] == (50 * 10 + 40 * 12 + 5 * 99, 95), "own auctions aren't for sale to you"
items = L.eval("{ {unit=100, qty=1, own=0}, {unit=120, qty=1, own=1}, {unit=150, qty=2, own=0} }")
total, got, top, picks = ns.Query.Cost(items, 2)
assert (total, got, top, len(picks)) == (250, 2, 150, 2), "only as many as you want, never your own"
import re
# A font with a narrow 1 and a wide 0: numbers take the same room on every line.
L.execute("""UIParent.CreateFontString = function()
  return { SetText = function(s, t) s.t = t end, Hide = function() end, SetFont = function() end, GetStringWidth = function(s)
    if secretWidths then return secret end
    local w = 0
    for d in s.t:gmatch("%d") do w = w + (d == "1" and 4 or d == "0" and 8 or 7) end
    return w
  end }
end
GameTooltipText = { GetFont = function() return "font", 12, "" end }
secret = setmetatable({}, {}) -- calculating with it is an error, as in the game
issecretvalue = function(v) return rawequal(v, secret) end""")
def room(c):
    text = ns.TipMoney(c)
    pads = [int(n) for n in re.findall(r"spacer:1:(\d+)\|t", text)]
    digits = re.sub(r"\|T.*?\|t", "", text)
    return sum(pads) + sum({"1": 4, "0": 8, " ": 0}.get(x, 7) for x in digits)
assert room(200) == room(225) == room(211) == 7 + 16, "coins line up"
assert room(20000) == room(21125) == 7 + 16 + 16, "silver too, after gold"
L.execute("UIParent.CreateFontString = nil")
tip_money = lambda c: re.sub(r"\|T.*?UI-(.).*?\|t", r"\1", re.sub(r"\|T[^|]*spacer[^|]*\|t", "", ns.TipMoney(c)))
assert [tip_money(c) for c in (0, 7, 700, 1205, 10000, 1020305, 699.6)] == ["0C", "7C", "7S 00C", "12S 05C", "1G 00S 00C", "102G 03S 05C", "7S 00C"], [tip_money(c) for c in (0, 7, 700, 1205, 10000, 1020305, 699.6)]
print("parsing, money and costs: ok")

L.execute("""
  AuctionCategories = {
    { name = "Armor", filters = { { classID = 4 } }, subCategories = {
      { name = "Cloth", filters = { { classID = 4, subClassID = 1 } } }, { name = "Plate", filters = { { classID = 4, subClassID = 4 } } } } },
    { name = "Weapons", filters = { { classID = 2 } } },
    { name = "Trade Goods", filters = { { classID = 7 } } },
    { name = "WoW Token" },
  }
""")
# 2. Open the auction house: our tabs are in its tab row.
L.execute("""
  AuctionHouseFrame = widget(UIParent)
  AuctionHouseFrame.GetWidth = function() return 800 end
  AuctionHouseFrame.GetHeight = function() return 540 end
  AuctionHouseFrame.Tabs = { widget(AuctionHouseFrame), widget(AuctionHouseFrame), widget(AuctionHouseFrame) }
  AuctionHouseFrame.ItemSellFrame = widget(AuctionHouseFrame)
  local form = AuctionHouseFrame.ItemSellFrame
  form.hears = { ITEM_SEARCH_RESULTS_UPDATED = true, ITEM_SEARCH_RESULTS_ADDED = true, AUCTION_MULTISELL_UPDATE = true }
  form.RegisterEvent = function(s, e) s.hears[e] = true end
  form.UnregisterEvent = function(s, e) s.hears[e] = nil end
  local dark = widget(AuctionHouseFrame.ItemSellFrame)
  dark.SetAlpha = function(s, a) s.alpha = a end
  dark.EnableMouse = function(s, on) s.mouse = on end
  AuctionHouseFrame.ItemSellFrame.DisabledOverlay = dark
  AuctionHouseFrame.ItemSellFrame.ItemDisplay = false
  AuctionHouseFrame.CommoditiesSellFrame, AuctionHouseFrame.WoWTokenSellFrame = false, false
  AuctionHouseFrame.SetDisplayMode = function(self, mode) self.mode = mode end
  AuctionHouseFrame.SetPostItem = function(self, loc) self:SetDisplayMode({ "sell" }); self.posting = loc end
""")
g.fire("AUCTION_HOUSE_SHOW"); g.advance(1)
tab = g.AuctionSageAHTab_shop
assert tab and g.AuctionSageAHTab_sell and g.AuctionSageAHTab_auctions, "three tabs"
tab.Click(tab); g.advance(0)
win = g.AuctionSageHost
assert win.shown and tab.selected and not g.AuctionHouseFrame.Tabs[1].selected, "our tab shows over Blizzard's view"
assert g.AuctionHouseFrame.mode is None, "never changes Blizzard's view (that taints it)"

# What the item page says: the total, and going back to the list.
total_price = L.eval("""function()
  local label = find(AuctionSageHost, function(w) return w.text == "Total Price" and w:IsVisible() end)
  for i, w in ipairs(label and label.parent.children or {}) do if w == label then return label.parent.children[i + 1].text end end
end""")
def back():
    b = g.button(win, "Back")
    if b: b.Click(b)

# 3. A list from Profession Sage, through Auction Sage's API, by item ID.
assert g.AuctionSageAPI.CreateShoppingList("Profession Sage", L.eval("{ { item = 2770, count = 73 }, { item = 2589, count = 20 } }"))
g.button(win, "Lists").Click(g.button(win, "Lists"))
names = [l.name for l in ns.Lists.All().values()]
assert names == ["Profession Sage", "ProfessionSage"], f"ours, then Auctionator's (not its temporary ones): {names}"
total_label = g.label(win, "to buy")
assert "2 to buy" in total_label.text, total_label.text
chk = g.button(win, "Check prices"); chk.Click(chk); g.advance(5)
assert total_label.text.startswith("2 to buy, %d in all" % (50 * 1000 + 23 * 1200 + 20 * 500)), total_label.text
assert not any(c.startswith("browse") for c in calls()), "items from an addon are looked up by ID, not searched"
copper = g.row(win, "Copper Ore")
assert copper.amounts[5] == 50 * 1000 + 23 * 1200 and copper.cells[3].text == "73", [c.text for c in copper.cells.values()]

# 4. Click Copper Ore: 73 is filled in, Buy asks for the price, confirm shows the total.
copper.Click(copper); g.advance(1)
assert g.find(win, lambda w: w.text == "73" and w.scripts.OnEnterPressed), "quantity filled in from the list"
assert total_price() == "77600", "cost shown before buying"
# Ctrl-click tries an item on instead, on its page and in lists.
g.ctrlDown = True; calls()
page = g.find(win, lambda w: w.head and w.IsVisible(w)); page.head.Click(page.head)
assert any(c.startswith("try on") for c in calls()), "from the item's page"
g.ctrlDown = False; page.head.Click(page.head); assert not calls(), "a plain click does nothing"
assert g.label(win, "^190 Available") and not g.row(win, "Copper Ore"), "the item's page, in place of the list"
marked = [r.selected.shown for r in g.find(win, lambda w: w.isSelected and w.IsVisible(w)).rows.values() if r.item]
assert marked == [True, True, False], ("the prices you would pay are marked", marked)
buy = g.button(win, "Buy"); buy.Click(buy)
g.advance(0)
c = g.AuctionSageConfirm
assert c.shown and g.label(c, "Buy 73 × Copper Ore") and g.label(c, "^77600$"), "confirm shows the total"
log = calls(); assert log[-1] == "start 2770 73" and not any(x.startswith("confirm") for x in log), log
g.button(c, "Buy").Click(g.button(c, "Buy")); g.advance(1)
log = calls()
assert log[0] == "confirm 2770 73" and not c.shown, log
assert g.label(win, "Bought 73 Copper Ore for 77600"), "says what it bought"

# 5. Then it moves on to Linen Cloth by itself, with 20 filled in.
assert total_price() == "10000", "next item on the list is ready to buy"
g.priceBump = 2500
buy = g.button(win, "Buy"); buy.Click(buy); g.advance(0)
assert g.label(c, "2500 more than when you searched"), "warns when the price went up"
g.button(c, "Cancel").Click(g.button(c, "Cancel")); g.advance(1)
assert "cancel" in calls() and not c.shown, "cancel tells the server"
g.priceBump = 0
g.money = 5000
buy = g.button(win, "Buy"); buy.Click(buy); g.advance(0)
ok = g.find(c, lambda w: w.text == "Buy" and w.scripts.OnClick)
assert ok.enabled is False and g.label(c, "You only have 5000"), "can't confirm without the gold"
ok.Click(ok); g.advance(1)
assert not any(x.startswith("confirm") for x in calls()), "nothing bought without the gold"
c.Hide(c); g.money = 1000000; calls()
print("lists: Profession Sage's list priced by item ID, bought with a confirmed total, moved to the next item")

# Back returns to the list, and so does picking another page.
back()
assert g.button(win, "Back") is None and "done" in g.row(win, "Copper Ore").cells[3].text, "list shows it bought"
g.button(win, "Browse").Click(g.button(win, "Browse"))

# 6. Searching with filters, and a deal from your own scan's market value.
g.AuctionSageDB.scans["us:111"] = L.eval('{ t = 0, items = "2770,1000,2000,500;2772,4000,4000,30;9999,1000,1000,2;6256,500,500,2;11083,1000,1000,50;11082,3000,3000,20;11084,8000,8000,5;" }')
g.AuctionSageLib.ForgetCache("us:111")
name_box = g.find(win, lambda w: w.takesItems and w.IsVisible(w))
go = g.button(name_box.parent, "Search")
name_box.SetText(name_box, "ore"); go.Click(go); g.advance(1)
assert g.label(win, "^2 found"), g.label(win, "found")
def open_filter():
    b = g.find(win, lambda w: bool(w.scripts.OnClick and w.IsVisible(w) and type(w.text) is str and w.text.startswith("Filter")))
    b.scripts.OnClick(b); return b
fb = open_filter()
deals = g.find(win, lambda w: w.label and w.label.text == "Deals, under")
deals.SetChecked(deals, True); deals.scripts.OnClick(deals)
assert fb.text == "Filter (1)", fb.text
assert g.row(win, "Copper Ore") and not g.row(win, "Iron Ore"), "deals hide what isn't cheap"
deals.SetChecked(deals, False); deals.scripts.OnClick(deals)
exact = g.find(win, lambda w: w.label and w.label.text == "Exact Name Only")
name_box.SetText(name_box, "iron ore"); exact.SetChecked(exact, True); exact.scripts.OnClick(exact)
go.Click(go); g.advance(1)
assert g.row(win, "Iron Ore") and not g.row(win, "Copper Ore"), "exact name"
exact.SetChecked(exact, False); exact.scripts.OnClick(exact)

# Headings sort; again reverses. The coins of an amount are split up.
def heading(title): return g.find(win, lambda w: w.key and w.label and w.label.text == title and w.IsVisible(w))
def order():
    t = heading("Name").parent
    return [r.cells[1].text for r in t.rows.values() if r.item and r.IsVisible(r)]
def click(w): w.scripts.OnClick(w)
name_box.SetText(name_box, "ore"); go.Click(go); g.advance(1)
assert order() == ["Copper Ore", "Iron Ore"], order()
click(heading("Price")); assert order() == ["Iron Ore", "Copper Ore"], "clicking the sorted heading reverses it"
click(heading("Name")); assert order() == ["Copper Ore", "Iron Ore"], order()
click(heading("Name")); assert order() == ["Iron Ore", "Copper Ore"], order()
click(heading("Price")); assert order() == ["Copper Ore", "Iron Ore"], order()
import re
shown_coins = [re.sub(r"\|c\w{8}|\|r|\|T.*?\|t", "", x.text) for x in g.row(win, "Iron Ore").coins[3].values()]
assert g.row(win, "Iron Ore").amounts[3] == 4000 and shown_coins == ["", "40", "0"], shown_coins

# Coin boxes: gold, silver and copper add up, and typing filters at once.
open_filter()
prices = []
g.find(win, lambda w: (prices.append(w) if w.boxes and w.IsVisible(w) else None) and False)
low, high = prices
def type_in(e, text): e.SetText(e, text); e.scripts.OnTextChanged(e, True)
high.SetCopper(high, 1020305)
assert [high.boxes[i].text for i in (1, 2, 3)] == ["102", "3", "5"] and high.GetCopper(high) == 1020305
high.SetCopper(high, None)
assert high.GetCopper(high) is None, "empty is no limit, not 0"
type_in(low.boxes[2], "20")
assert order() == ["Iron Ore"] and g.label(win, "1 more hidden"), "lowest price"
type_in(low.boxes[2], ""); type_in(high.boxes[2], "20")
assert order() == ["Copper Ore"], "highest price"
clear = g.button(win, "Clear filters"); click(clear)
assert high.GetCopper(high) is None and g.AuctionSageDB.search.maxPrice is None and len(order()) == 2, "cleared"
L.execute("""
  local AH, send = C_AuctionHouse, C_AuctionHouse.SendBrowseQuery
  AH.SendBrowseQuery = function(q) lastQuery = q; return send(q) end
""")
L.execute("""
  local E = {}
  for i, q in ipairs({ "Poor", "Common", "Uncommon", "Rare", "Epic", "Legendary", "Artifact" }) do E[q .. "Quality"] = 100 + i - 1 end
  Enum.AuctionHouseFilter = E
""")
def rarity(q): return g.find(win, lambda w: bool(w.rarity == q and w.IsVisible(w)))
def untick(q): r = rarity(q); r.SetChecked(r, False); r.scripts.OnClick(r)
untick(0); untick(3)
name_box.SetText(name_box, "ore"); go.Click(go); g.advance(1)
assert list(g.lastQuery.filters.values()) == [101, 102, 104, 105, 106], "every rarity still ticked"
assert not clear.IsVisible(clear), "searching closes the menu"
open_filter(); click(clear)
assert rarity(3).GetChecked(rarity(3)) and fb.text == "Filter", "rarity cleared"
# Categories like Blizzard's: open one, then one inside it; a second click closes.
def cat(name): return g.find(win, lambda w: bool(w.line and w.IsVisible(w) and w.text == name))
assert cat("Trade Goods") and not cat("Cloth")
click(cat("Armor")); click(cat("Cloth"))
go.Click(go); g.advance(1)
assert g.lastQuery.itemClassFilters[1].subClassID == 1 and g.lastQuery.itemClassFilters[1].classID == 4
click(cat("Cloth")); assert cat("Cloth") and list(g.AuctionSageDB.search.path.values()) == ["Armor"]
click(cat("Armor")); assert not cat("Cloth") and g.AuctionSageDB.search.path is None
open_filter()
L.execute("""
  for id, n in pairs({ [4496] = 6, [4500] = 16, [4498] = 8 }) do
    names[id] = "Test Pouch " .. id; details[id] = { 1, 0, 0, 1 }; listings[id] = { { id = id, price = id, qty = 1 } }
  end
  C_TooltipInfo = { GetItemByID = function(id) return id ~= 4498 and { lines = { { leftText = names[id] }, { leftText = (id == 4500 and 16 or 6) .. " Slot Bag" } } } or nil end }
  C_AuctionHouse.GetExtraBrowseInfo = function(k) return k.itemID == 4498 and 8 or nil end
""")
name_box.SetText(name_box, "pouch"); go.Click(go); g.advance(1)
assert order() == ["Test Pouch 4500", "Test Pouch 4498", "Test Pouch 4496"], ("biggest bag first", order())
assert g.row(win, "Test Pouch 4500").cells[5].text in (16, "16")
click(heading("Slots")); assert order()[0] == "Test Pouch 4496", "smallest first"
name_box.SetText(name_box, "ore"); go.Click(go); g.advance(1)
assert heading("Slots") is None and len(order()) == 2, "no Slots column for other things"
L.execute("for _, id in ipairs({ 4496, 4500, 4498 }) do names[id] = nil end"); click(clear)
print("search: bags by slots, name, exact name, deals, price and rarity filters, sorting and coin boxes work")

# 7. Gear isn't a commodity: one auction at a time, and the buy is checked.
name_box.SetText(name_box, "fishing"); go.Click(go); g.advance(1)
pole = g.row(win, "Fishing Pole"); pole.Click(pole); g.advance(1)
assert total_price() == "500", "cheapest auction shown"
calls()
buy = g.button(win, "Buy"); buy.Click(buy); g.advance(0)
assert g.label(c, "^500$"), "item confirm shows its buyout"
go.Click(go)
assert g.button(win, "Back") and g.label(win, "Finish or cancel the purchase"), "no leaving in the middle of a purchase"
g.button(c, "Buy").Click(g.button(c, "Buy")); g.advance(6)
log = calls()
assert log[0] == "bid 1 500", log
assert g.label(win, "Bought 1 Fishing Pole for 500"), "buyout confirmed by the auction being gone"
assert total_price() == "900", "next cheapest shown"
# Several at one price are listed together: the price is for one, and one is bought.
L.execute("listings[6256] = { { id = 3, price = 700, qty = 3, owners = { 'Thrall', 'Jaina' }, nOwners = 3 }, { id = 4, price = 900, qty = 1, owners = { 'Rexxar' } } }")
back(); pole = g.row(win, "Fishing Pole"); pole.Click(pole); g.advance(1)
assert total_price() == "700" and g.label(win, "^4 Available"), total_price()
assert g.label(win, "Sellers: Thrall, Jaina and others"), "who sells it"
assert g.label(win, "^700   |c%x+140%%|r"), "share of the 500 market value beside the unit price"
share = ns.ShareText
assert [share(x) for x in (1, 50, 100, 150, 400)] == ["|cff5ac8ff1%|r", "|cff40ff4050%|r", "|cffffffff100%|r", "|cffff4040150%|r", "|cffff4040400%|r"]
assert share(0.2) == "|cff5ac8ff0%|r" and share(75) == "|cffa0ffa075%|r", (share(0.2), share(75))
buy = g.button(win, "Buy")
assert buy, "one selected: not Buy 3"
qty = g.find(win, lambda w: bool(w.text == "1" and w.scripts.OnEnterPressed and w.IsVisible(w)))
qty.SetText(qty, "2"); qty.scripts.OnTextChanged(qty, True)
assert total_price() == "1400" and buy.text == "Buy 1 of 2", (total_price(), buy.text)
calls(); buy.Click(buy); g.advance(0)
assert g.label(c, "Buy 1 × Fishing Pole") and g.label(c, "^700$")
g.button(c, "Buy").Click(g.button(c, "Buy")); g.advance(6)
assert calls()[0] == "bid 3 700" and g.label(win, "Bought 1 Fishing Pole for 700"), "one fewer in the listing means bought"
assert qty.text == "1" and buy.text == "Buy" and g.label(win, "^3 Available"), "one left to buy"
# Clicking a listing buys that one instead of the cheapest.
def listing(n): return list(g.find(win, lambda w: w.isSelected and w.IsVisible(w)).rows.values())[n]
r = listing(1); r.Click(r)
assert g.label(win, "Seller: Rexxar")
assert total_price() == "900" and listing(1).selected.shown and not listing(0).selected.shown
calls(); buy.Click(buy); g.advance(0)
assert g.label(c, "^900$")
r = listing(0); r.Click(r)
assert total_price() == "900", "no switching in the middle of a purchase"
g.button(c, "Buy").Click(g.button(c, "Buy")); g.advance(6)
assert calls()[0] == "bid 4 900" and total_price() == "700", "bought that one, then back to the cheapest"
go.Click(go); g.advance(1)
assert g.button(win, "Back") is None and g.row(win, "Fishing Pole"), "searching returns to the results"
L.execute("listings[6256] = { { id = 2, price = 900, qty = 1 } }")
# Bidding: on the marked auction, from the least the game takes.
L.execute("""
  UnitGUID = function() return "Player-1" end
  listings[6256] = { { id = 20, price = 900, qty = 1, minBid = 300, left = 7200 }, { id = 21, qty = 1, minBid = 200, bid = 190, bidder = "Player-2" },
    { id = 22, price = 950, qty = 1 } }
""")
go.Click(go); g.advance(1); pole = g.row(win, "Fishing Pole"); pole.Click(pole); g.advance(1)
page = g.find(win, lambda w: w.bidButton and w.IsVisible(w))
assert g.label(win, "^3 Available") and total_price() == "900" and page.bid.GetCopper(page.bid) == 300, (total_price(), page.bid.GetCopper(page.bid))
assert page.bidButton.enabled and "No bids yet" in page.notes.text and "2h" in page.notes.text, page.notes.text
def type_bid(copper): page.bid.SetCopper(page.bid, copper); e = page.bid.boxes[3]; e.scripts.OnTextChanged(e, True)
type_bid(299); assert not page.bidButton.enabled and "Bid at least" in page.notes.text
type_bid(900); assert not page.bidButton.enabled and "buyout price or more" in page.notes.text
type_bid(350); assert page.bidButton.enabled
calls(); page.bidButton.Click(page.bidButton); g.advance(0)
assert g.label(c, "Bid on Fishing Pole") and g.label(c, "^350$") and not any(x.startswith("bid") for x in calls()), "asks first"
g.button(c, "Bid").Click(g.button(c, "Bid")); g.advance(6)
assert calls()[0] == "bid 20 350" and g.label(win, "You bid 350 on Fishing Pole"), "checked it's ours"
assert "You have the highest bid" in page.notes.text and not page.bidButton.enabled and total_price() == "900", page.notes.text
# One without a buyout: only the bid works.
r = listing(2); assert "bid only" in r.cells[2].text and r.amounts[1] == 200; r.Click(r)
assert not page.buy.enabled and page.bid.GetCopper(page.bid) == 200 and "No buyout price" in page.notes.text and r.selected.shown
L.execute("refuseBid = true"); page.bidButton.Click(page.bidButton); g.button(c, "Bid").Click(g.button(c, "Bid")); g.advance(6)
assert g.label(win, "Your bid didn't go through"); L.execute("refuseBid = nil")
page.bidButton.Click(page.bidButton); g.button(c, "Bid").Click(g.button(c, "Bid")); calls(); g.fire("BID_ADDED", 21); g.advance(1)
assert g.label(win, "You bid 200 on"), "the game says so"
r = listing(1); r.Click(r); assert "doesn't take bids" in page.notes.text and page.buy.enabled and not page.bidButton.enabled
g.advance(10); go.Click(go); g.advance(1)
L.execute("UnitGUID = nil; listings[6256] = { { id = 2, price = 900, qty = 1 } }"); calls()
print("bids: from the least allowed, asked first, checked after; bid-only auctions listed")
print("items: bought one auction at a time, checked it went through")

# 8. Vendor profit: Iron Ore at 4000, a vendor pays 5000.
g.button(win, "Vendor profit").Click(g.button(win, "Vendor profit"))
g.button(win, "Find").Click(g.button(win, "Find")); g.advance(10)
iron = g.row(win, "Iron Ore")
assert iron and iron.amounts[3] == 5000 and iron.amounts[4] == 1000, [x.text for x in iron.cells.values()]
assert not g.row(win, "Copper Ore"), "no vendor profit, not listed"
iron.Click(iron); g.advance(1)
assert g.find(win, lambda w: w.text == "30" and w.scripts.OnEnterPressed), "buys every one listed under the vendor price"
assert g.label(win, "Profit if sold to a vendor: .*30000"), g.label(win, "Profit")
# Sold since the scan: the row and the buy box say the same thing.
seen = iron.item
fresh = seen.min
seen.worth, seen.profit = fresh, 89
back(); iron.Click(iron); g.advance(1)
assert g.label(win, "No profit left") and seen.gone
back()
assert g.row(win, "Iron Ore").amounts[4] is None, "no old profit beside a live price"
assert g.row(win, "Iron Ore").cells[4].text.find("gone") > 0
seen.worth = 5000
iron.Click(iron); g.advance(1)
assert not seen.gone and seen.profit == 1000 and g.label(win, "Profit if sold to a vendor"), "profit back when it's cheap again"
# Find looks up live prices by itself, and remembers them until the next scan.
back()
g.AuctionSageDB.keepBuy = True # until its own test, 20
def find_again():
    b = g.button(win, "Find"); b.Click(b); g.advance(10)
L.execute("listings[2772][1].unit = 4600"); g.fire("AUCTION_HOUSE_CLOSED"); g.advance(1); g.fire("AUCTION_HOUSE_SHOW"); g.advance(1)
tab.Click(tab); g.advance(1); find_again()
iron = g.row(win, "Iron Ore")
assert iron.amounts[2] == 4600 and iron.amounts[4] == 400 and iron.item.checked, "4000 in the scan, 4600 now"
assert g.label(win, "Live prices checked: 1 of 1"), g.label(win, "Live prices")
L.execute("listings[2772][1].unit = 6000"); iron.Click(iron); g.advance(1); back(); find_again()
assert not g.row(win, "Iron Ore"), "gone, and the scan's old price doesn't bring it back"
# Looking it up saved the new lowest price, for tooltips too; market value and the scan itself stay.
lib = g.AuctionSageLib
p = lib.GetPrice(2772)[0]
assert (p.min, p.market, p.qty) == (6000, 4000, 30) and p.minT, (p.min, p.market, p.qty)
assert lib.LowestPrices()[2772] == 6000 and g.AuctionSageAPI.GetPrice(2772) == 6000
assert "2772,4000,4000,30;" in g.AuctionSageDB.scans["us:111"]["items"], "the scan is left whole"
g.fire("AUCTION_HOUSE_CLOSED"); g.advance(1)
assert lib.GetPrice(2772)[0].min == 6000, "kept after closing"
lib.SetLive("us:111", 2772, 7000, True); assert lib.GetPrice(2772)[0].min == 6000, "one suffix can't raise it"
lib.SetLive("us:111", 2772, 3000, True); assert lib.GetPrice(2772)[0].min == 3000, "but can lower it"
lib.SetLive("us:111", 424242, 50); assert lib.GetPrice(424242) is None, "no market value known"
lib.SetLive("us:111", 424242, 50, False, 60, 7); q = lib.GetPrice(424242)
assert (q[0].min, q[0].market, q[0].qty, q[1]) == (50, 60, 7, "looked up")
lib.ForgetLive("us:111"); assert lib.GetPrice(2772)[0].min == 4000 and lib.GetPrice(424242) is None, "a new scan replaces them"
g.fire("AUCTION_HOUSE_SHOW"); g.advance(1); tab.Click(tab); g.advance(1)
L.execute("listings[2772][1].unit = 5500")
ns.Query.Browse(L.eval('{ searchString = "Iron Ore", sorts = {}, filters = {} }'), L.eval("function() end")); g.advance(2)
assert lib.GetPrice(2772)[0].min == 5500, "search results count as looking it up"
lib.ForgetLive("us:111")
L.execute("listings[2772][1].unit = 4000"); g.fire("AUCTION_HOUSE_CLOSED"); g.advance(1); g.fire("AUCTION_HOUSE_SHOW"); g.advance(1)
tab.Click(tab); g.advance(1); find_again(); calls()
print("vendor profit: found from the scan, live prices checked, quantity is everything under the vendor price")

# 9. Disenchant: level 22 green bracers (armor). From the table: 75% 1.5 Soul Dust,
# 20% 1.5 Greater Astral Essence, 5% one Large Glimmering Shard.
value = 0.75 * 1.5 * 1000 + 0.20 * 1.5 * 3000 + 0.05 * 8000
assert ns.Disenchant.Value(9999)[0] == int(value), (ns.Disenchant.Value(9999)[0], value)
assert ns.Disenchant.Yield(2, 22, 2)[1][2] == 0.20, "weapons give mostly essences"
assert ns.Disenchant.Yield(3, 22, 4)[1][1] == 11084 and ns.Disenchant.Yield(4, 55, 4)[1][1] == 20725, "rare: shard; high epic: crystal"
assert ns.Disenchant.Yield(2, 22, 7) is None, "only weapons and armor"
value = int(value) * 0.95 # what you keep of it
g.button(win, "Disenchant").Click(g.button(win, "Disenchant"))
# Dust 75% (1 or 2, 950 each), essence 20% (2850 each), shard 5% (7600).
D = ns.Disenchant
assert [D.Chance(9999, p) for p in (900, 1000, 1900, 2849, 2850, 7600)] == [100, 63, 25, 25, 15, 0], [D.Chance(9999, p) for p in (900, 1000, 1900, 2849, 2850, 7600)]
assert [D.AtLeast(9999, c) for c in (100, 62, 25, 5)] == [950, 1900, 2850, 7600]
g.button(win, "Find").Click(g.button(win, "Find")); g.advance(10)
assert not g.row(win, "Bracers of Testing") and g.label(win, "100%% chance"), "at 1000 the worst, one dust, loses"
chance = g.find(win, lambda w: w.text == "100" and w.scripts.OnEnterPressed and w.IsVisible(w))
chance.SetText(chance, "20")
g.button(win, "Find").Click(g.button(win, "Find")); g.advance(10)
assert g.row(win, "Bracers of Testing").cells[5].text == "|cffff804063%|r", g.row(win, "Bracers of Testing").cells[5].text
bracers = g.row(win, "Bracers of Testing")
assert bracers and bracers.amounts[3] == int(value), [x.text for x in bracers.cells.values()]
bracers.Click(bracers); g.advance(1)
assert g.find(win, lambda w: w.text == "1" and w.scripts.OnEnterPressed), "only the auction under its disenchant value"
assert g.label(win, "Average profit if disenchanted: .*%d" % (int(value) - 1000)), g.label(win, "Profit")
back()
# Of several with a profit, only those priced about like the cheapest.
L.execute("keep = listings[9999]; listings[9999] = { { id = 5, price = 1000, qty = 1 }, { id = 7, price = 1001, qty = 2 }, { id = 8, price = 1160, qty = 4 } }")
bracers = g.row(win, "Bracers of Testing"); bracers.Click(bracers); g.advance(1)
assert int(value) > 1160 and g.button(win, "Buy 1 of 3") and total_price() == "3002", total_price()
def picks(kind, percent):
    g.AuctionSageDB.similar[kind] = percent
    back(); r = g.row(win, "Bracers of Testing"); r.Click(r); g.advance(1)
    return total_price()
assert picks("disenchant", 0) == "1000", "0: only the cheapest price"
assert picks("disenchant", 16) == str(1000 + 2 * 1001 + 4 * 1160), "a wider choice"
assert picks("disenchant", False) == str(1000 + 2 * 1001 + 4 * 1160), "empty: all with a profit"
# The least profit each holds for what's selected, whatever the percentage.
g.AuctionSageDB.flipMin_disenchant = int(value) - 1100
assert picks("disenchant", False) == str(1000 + 2 * 1001), "1160 makes less than the least profit"
qty = g.find(win, lambda w: bool(w.text == "3" and w.scripts.OnEnterPressed and w.IsVisible(w)))
L.execute("listings[9999][3].price = 2400")
assert picks("disenchant", False) == str(1000 + 2 * 1001)
type_in(qty, "4"); assert g.label(win, "dearest of these make no profit"), "says so if you ask for more"
g.AuctionSageDB.flipMin_disenchant = 1
assert picks("disenchant", False) == str(1000 + 2 * 1001), "2400 is under the 2425 of materials, but not after the cut"
g.AuctionSageDB.similar.disenchant = 5
L.execute("listings[9999][3].price = 1160"); back(); row = g.row(win, "Bracers of Testing").item; cap = row.cap; row.cap = 1500 # as with a higher chance
g.AuctionSageDB.similar.disenchant = False
assert picks("disenchant", False) == str(1000 + 2 * 1001 + 4 * 1160)
row.cap = 1100
assert picks("disenchant", 5) == str(1000 + 2 * 1001) and g.label(win, "Chance of a profit on each: .*63%%"), "never above what the chance allows"
row.cap = cap
L.execute("listings[9999] = keep"); back()
# Filters on what was found.
def flip(**kw): return L.table_from(kw)
r = flip(itemID=9999, min=1000)
F = ns.FlipPasses
assert F(r, flip()) and F(r, flip(hide=L.eval("{[3]=true}"))) and not F(r, flip(hide=L.eval("{[2]=true}")))
assert F(r, flip(minPrice=1000, maxPrice=1000)) and not F(r, flip(minPrice=1001)) and not F(r, flip(maxPrice=999))
assert not F(r, flip(maxLevel=21)) and F(r, flip(minLevel=22, maxLevel=22)) and not F(r, flip(minLevel=23))
assert F(r, flip(path=L.eval("{'Armor'}"))) and not F(r, flip(path=L.eval("{'Trade Goods'}")))
assert cat("Armor") and not cat("Trade Goods"), "only gear can be disenchanted"
open_filter()
untick(2)
assert not g.row(win, "Bracers of Testing") and g.label(win, "1 hidden"), "rarity hides it"
click(g.button(win, "Clear filters"))
bracers = g.row(win, "Bracers of Testing")
assert bracers, "and back"
bracers.Click(bracers); g.advance(1)
print("disenchant: filters, value from the table, found from the scan, only auctions under it")

# 10. If the game blocks buying, Auction Sage stops trying and offers the Buy tab.
g.fire("ADDON_ACTION_FORBIDDEN", "AuctionSage", "C_AuctionHouse.PlaceBid()")
assert g.AuctionSageDB.buyBlocked and g.button(win, "Can't buy here") is None and g.find(win, lambda w: w.text == "Can't buy here")
g.AuctionSageDB.buyBlocked = None
find_btn = g.button(win, "Find in Buy tab")
L.execute("AuctionHouseFrame.SearchBar = { SearchBox = widget(), StartSearch = function() log('blizzard search') end }")
find_btn.Click(find_btn)
assert not win.shown and g.AuctionHouseFrame.SearchBar.SearchBox.text == '"Bracers of Testing"' and "blizzard search" in calls()
print("blocked buying: noticed, and Find in Buy tab searches in Blizzard's view")

# 11. Your own lists: make one, add from the box, export, import.
tab.Click(tab); g.button(win, "Lists").Click(g.button(win, "Lists"))
g.button(win, "New").Click(g.button(win, "New"))
d = g.AuctionSageText
d.line.SetText(d.line, "Mats"); g.button(d, "OK").Click(g.button(d, "OK"))
assert ns.Lists.Get("cw:Mats")
item_box = g.find(win, lambda w: w.takesItems and w.IsVisible(w))
qty_box = L.eval("function(item) return find(item.parent, function(w) return w.scripts.OnEnterPressed and w ~= item and not w.takesItems and w:IsVisible() end) end")(item_box)
item_box.SetText(item_box, "Iron Ore"); qty_box.SetText(qty_box, "12")
g.button(win, "Add").Click(g.button(win, "Add"))
item_box.SetText(item_box, "iron ore"); qty_box.SetText(qty_box, "15")
g.button(win, "Add").Click(g.button(win, "Add"))
mats = ns.Lists.Get("cw:Mats").mine
assert len(mats["items"]) == 1 and mats["items"][1].qty == 15 and mats["items"][1].text == "Iron Ore", "adding again changes how many"
g.button(win, "Export").Click(g.button(win, "Export"))
assert d.box.text == 'Mats^"Iron Ore";;;;;;;;;;;;;15', d.box.text
g.button(win, "Import").Click(g.button(win, "Import"))
d.box.SetText(d.box, 'Herbs^"Peacebloom";;;;;;;;;;;;;5^Silverleaf\n')
g.button(d, "OK").Click(g.button(d, "OK"))
herbs = ns.Lists.Get("cw:Herbs")
assert herbs and [(x.text, x.exact, x.qty) for x in herbs.entries.values()] == [("Peacebloom", True, 5), ("Silverleaf", False, None)]
r = g.row(win, "Silverleaf"); r.Click(r, "RightButton")
assert len(herbs.entries) == 1, "right-click takes it off"
print("own lists: new, add, change quantity, export and import in Auctionator's format")

# 12. Blizzard's tabs put ours away; closing mid-purchase cancels.
g.AuctionHouseFrame.SetDisplayMode(g.AuctionHouseFrame, L.eval("{ 1 }"))
assert not win.shown and not tab.selected
calls()
ns.Buy.Commodity(2772, 5, 20000); g.advance(0)
assert c.shown
g.fire("AUCTION_HOUSE_CLOSED"); g.advance(1)
assert "cancel" in calls() and not c.shown and ns.Buy.Pending() is None
print("Blizzard's tabs and closing the auction house: ok")

# 13. Share still finds the scans.
g.SlashCmdList.SAGESHARE("on")
assert g.AuctionSageShareDB.on
g.SlashCmdList.SAGESHARE("off")
assert g.AuctionSageDB.scans["us:111"].share is None
# 14. Our scan button is in the title bar; the shared scanner's, when an addon
# is set to use it, goes beside it.
L.execute("""
  LibAHPrices = { version = 1 }
  lib_frame = CreateFrame("Frame")
  lib_frame:RegisterEvent("AUCTION_HOUSE_SHOW")
  lib_frame:SetScript("OnEvent", function(_, ev)
    if ev == "AUCTION_HOUSE_SHOW" then C_Timer.After(0, function()
      LibAHPrices.button = LibAHPrices.button or CreateFrame("Button", nil, AuctionHouseFrame)
      LibAHPrices.button:SetText("Scan prices"); LibAHPrices.button:Show()
    end) end
  end)
""")
g.fire("AUCTION_HOUSE_CLOSED"); g.advance(1)
g.fire("AUCTION_HOUSE_SHOW"); g.advance(1)
other, mine = g.LibAHPrices.button, g.AuctionSageScanButton
assert other and other.shown, "someone chose the built-in scanner: leave its button usable"
assert mine.shown and L.eval("AuctionSageScanButton.parent == AuctionHouseFrame")
assert mine.text == "Scan prices" or mine.text.startswith("Scan in"), mine.text
assert g.AuctionSageScanPanel is None, "old scan bar is back"
# The cog opens the settings, with Share's box, and closes them again.
cog, was = g.AuctionSageSettingsButton, ns.CurrentTab()
cog.Click(cog)
assert ns.CurrentTab() == "settings" and g.label(g.AuctionSageHost, "^Share scans$")
cog.Click(cog)
assert ns.CurrentTab() == was, ns.CurrentTab()
# A scan says what it's doing in a panel beside the window.
L.execute("""
  seenSteps, savedReplicate = {}, C_AuctionHouse.ReplicateItems
  local A = C_AuctionHouse
  local oldNum, oldInfo, oldLast, oldScan = A.GetNumReplicateItems, A.GetReplicateItemInfo, AuctionSageDB.lastScan, AuctionSageDB.scans["us:111"]
  -- Like the real one: the auctions come in parts.
  held = 0
  A.ReplicateItems = function()
    log("replicate")
    for i, n in ipairs(refuse and {} or { 500, 900, 1200 }) do C_Timer.After(1.5 + i, function() held = n; fire("REPLICATE_ITEM_LIST_UPDATE") end) end
  end
  A.GetNumReplicateItems = function() return held end
  A.GetReplicateItemInfo = function(n) if n == 1300 then return "", 1, 1, 1, 1, 1, "", 1, 1, 0, 1, "", "", "", "", 0, 2770 elseif n == 1301 then return "", 1, 0 end return "", 1, 1, 1, 1, 1, "", 1, 1, 100, 1, "", "", "", "", 0, 2770 + n % 600 end
  AuctionSageDB.lastScan = -1000
  function restoreScan()
    A.ReplicateItems, A.GetNumReplicateItems, A.GetReplicateItemInfo = savedReplicate, oldNum, oldInfo
    AuctionSageDB.lastScan, AuctionSageDB.scans["us:111"] = oldLast, oldScan
    AuctionSageLib.ForgetCache("us:111")
  end
""")
steps = []
ns.On("ScanProgress", lambda *a: steps.append((g.AuctionSageScanProgress.title.text, g.AuctionSageScanProgress.detail.text)))
ns.StartScan(); g.advance(2)
sp = g.AuctionSageScanProgress
assert sp.shown and "Waiting for the server" in sp.title.text and "2s ago" in sp.detail.text, (sp.title.text, sp.detail.text)
g.advance(1)
assert "Receiving" in sp.title.text and ns.ScanState() == "receiving", (sp.title.text, sp.detail.text)
g.advance(6)
assert ("2 of 3: Reading auctions", "1200 of 1200") in steps and ("3 of 3: Working out prices", "600 of 600 items") in steps, steps
assert "600 different items priced, from 1200 auctions" in sp.detail.text and "Took " in sp.detail.text, sp.detail.text
st = g.AuctionSageDB.scanStats; assert (st.auctions, st.noBuyout, st.unreadable) == (1200, 0, 0), dict(st)
g.advance(12)
assert not sp.shown, "gone a little after it's done"
# More of the same scan later on is read too, without a new 15 minutes.
asked = g.AuctionSageDB.lastScan
L.execute('held = 1300; fire("REPLICATE_ITEM_LIST_UPDATE")'); g.advance(6)
assert "1300 auctions" in sp.detail.text and g.AuctionSageDB.lastScan == asked, sp.detail.text
L.execute('fire("REPLICATE_ITEM_LIST_UPDATE")'); g.advance(1)
assert ns.ScanState() == "idle", "item details loading isn't a new scan"
# Refused: says so, keeps the prices, and counts down.
g.AuctionSageLib.SetLive("us:111", 2772, 1234)
L.execute("refuse = true; AuctionSageDB.lastScan = -1000; before = AuctionSageDB.scans['us:111']")
ns.StartScan(); g.advance(92)
assert "one scan every 15 minutes" in sp.detail.text and ns.ScanState() == "idle", sp.detail.text
assert L.eval("before == AuctionSageDB.scans['us:111']") and ns.CooldownLeft() > 700
# The 15 minutes are for every ruleset together.
g.AuctionSageDB.ruleset = "PvP"; assert ns.CooldownLeft() > 700; g.AuctionSageDB.ruleset = None
# Its answer comes late after all.
# On a slow computer it's read over many frames.
L.execute("slow, frames0, oldAfter = 4, 0, C_Timer.After; C_Timer.After = function(d, f) if d == 0 then frames0 = frames0 + 1 end; return oldAfter(d, f) end")
L.execute('held = 1400; fire("REPLICATE_ITEM_LIST_UPDATE")'); g.advance(6)
L.execute("C_Timer.After, slow = oldAfter, 0")
assert g.frames0 >= 18, g.frames0
assert "1400 auctions" in sp.detail.text, sp.detail.text
st = g.AuctionSageDB.scanStats; assert (st.noBuyout, st.unreadable) == (1, 1), "skipped ones are counted"
# Leaving while waiting: the 15 minutes count, and the answer is read when you're back.
L.execute("AuctionSageDB.lastScan = -1000"); ns.StartScan(); g.advance(1)
g.fire("AUCTION_HOUSE_CLOSED"); g.advance(1)
assert ns.CooldownLeft() > 800 and ns.ScanState() == "idle", (ns.CooldownLeft(), ns.ScanState(), g.now, g.AuctionSageDB.lastScan)
L.execute("held = 1500"); g.fire("AUCTION_HOUSE_SHOW"); g.advance(7)
assert L.eval("AuctionSageDB.live['us:111'] == nil"), "a new scan replaces looked-up prices"
assert L.eval("before ~= AuctionSageDB.scans['us:111']") and "1500 auctions" in sp.detail.text, sp.detail.text
g.advance(12); L.execute("refuse = nil"); calls()
g.restoreScan()
print("scan button, scan progress, settings cog with Share scans: ok")
# 15. Vendor search loads item details a batch at a time, until they stop coming.
L.execute("""
  later, asked, roundAsks = {}, {}, {}
  local parts = {}
  for id = 20000, 20699 do later[id] = "Thing " .. id; parts[#parts+1] = id .. ",100,100,1;" end
  later[7777] = "Old Lamp"; details[7777] = { 1, 10, 900, 15 }; parts[#parts+1] = "7777,100,100,3;"
  for id = 30000, 30004 do parts[#parts+1] = id .. ",100,100,1;" end -- never load
  AuctionSageDB.scans["us:111"].items = AuctionSageDB.scans["us:111"].items .. table.concat(parts)
  AuctionSageLib.ForgetCache("us:111")
  function requestItem(id)
    asked[id] = (asked[id] or 0) + 1
    roundAsks[now] = (roundAsks[now] or 0) + 1
    if later[id] then C_Timer.After(0.3, function() names[id] = later[id]; fire("GET_ITEM_INFO_RECEIVED", id) end) end
  end
""")
tab.Click(tab); g.advance(0)
g.button(win, "Vendor profit").Click(g.button(win, "Vendor profit"))
g.button(win, "Find").Click(g.button(win, "Find")); g.advance(60)
assert g.row(win, "Old Lamp"), "an item the game hadn't loaded was found once it loaded"
assert max(g.roundAsks.values()) <= 300, "asks a batch at a time"
assert max(g.asked.values()) == 1, "asks for each item once"
assert g.label(win, "5 items didn't load"), "gives up on the ones that never come"
assert ns.ItemFacts(7777)[2] == 900 and L.eval("type(AuctionSageDB.facts[7777]) == 'number'"), "kept for next time"
print("vendor search: loads details in batches, keeps them, gives up on the missing")

# 16. Sage Sell: what's in your bags, priced, and posted.
L.execute("""
  names[8888] = "Broken Junk"; details[8888] = { 0, 0, 3, 15 }
  names[5555] = "Soulbound Ring"
  bags = { [0] = {
    { itemID = 2772, stackCount = 20, hyperlink = "|Hitem:2772|h[Iron Ore]|h" },
    { itemID = 2772, stackCount = 5, hyperlink = "|Hitem:2772|h[Iron Ore]|h" },
    { itemID = 6256, stackCount = 1, hyperlink = "|Hitem:6256|h[Fishing Pole]|h" },
    { itemID = 8888, stackCount = 2, quality = 0, hyperlink = "|Hitem:8888|h[Broken Junk]|h" },
    { itemID = 5555, stackCount = 1, isBound = true, hyperlink = "|Hitem:5555|h[Soulbound Ring]|h" },
  } }
  local function at(loc) return bags[loc.bag] and bags[loc.bag][loc.slot] end
  local function keyOf(id) return { itemID = id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 } end
  C_Container = {
    PickupContainerItem = function(b, s) onCursor = bags[b][s].itemID end,
    GetContainerNumSlots = function(b) return b == 0 and 6 or 0 end,
    GetContainerItemInfo = function(b, s)
      local i = bags[b] and bags[b][s]
      if i then i.iconFileID = 134; i.quality = i.quality or 1 end
      return i
    end,
  }
  ItemLocation = { CreateFromBagAndSlot = function(_, b, s) return { bag = b, slot = s, GetBagAndSlot = function() return b, s end } end }
  Enum.ItemCommodityStatus = { Unknown = 0, Item = 1, Commodity = 2 }
  C_Item.DoesItemExist = function(loc) return at(loc) ~= nil end
  local A = C_AuctionHouse
  A.IsSellItemValid = function(loc) local i = at(loc); return i ~= nil and not i.isBound end
  A.GetItemCommodityStatus = function(loc) return commodity[at(loc).itemID] and 2 or 1 end
  A.GetItemKeyFromItem = function(loc) return keyOf(at(loc).itemID) end
  A.CalculateCommodityDeposit = function(_, d, q) return 15 * q * d end
  A.CalculateItemDeposit = function(_, d, q) return 20 * q * d end
  A.PostCommodity = function(loc, d, q, unit)
    log("post commodity", loc.slot, d, q, unit)
    C_Timer.After(0, function() fire("AUCTION_HOUSE_AUCTION_CREATED", 77) end)
  end
  A.PostItem = function(loc, d, q, bid, buyout)
    log("post item", loc.slot, d, q, tostring(bid), buyout)
    C_Timer.After(0, function() fire("AUCTION_HOUSE_AUCTION_CREATED", 78) end)
  end
""")
calls()
sell = g.AuctionSageAHTab_sell
sell.Click(sell); g.advance(1)
def bag(item): return g.find(win, lambda w: bool(w.entry and w.entry.itemID == item and w.IsVisible(w)))
IRON, POLE = 2772, 6256
iron = bag(IRON)
assert iron and iron.count.text == "25", "both stacks in one icon"
assert bag(POLE) and not bag(8888) and not bag(5555), "no gray, no bound"
gray_box = g.find(win, lambda w: w.label and w.label.text == "Gray items")
gray_box.SetChecked(gray_box, True); gray_box.Click(gray_box); g.advance(1)
assert bag(8888), "gray items when you ask"
iron = bag(IRON)
iron.Click(iron); g.advance(1)
price_box = g.find(win, lambda w: w.boxes and w.IsVisible(w))
assert price_box and price_box.GetCopper(price_box) == 3999 and [price_box.boxes[i].text for i in (1, 2, 3)] == ["", "39", "99"], "a copper under the cheapest Iron Ore (40s)"
form = g.find(win, lambda w: w.noItem and w.head and w.IsVisible(w))
assert form.qty.text == "20", "one stack, the largest, like Blizzard's page"
L.execute("C_Cursor = { GetCursorItem = function() return ItemLocation:CreateFromBagAndSlot(0, 2) end }; onCursor = 2772")
form.head.scripts.OnReceiveDrag(form.head); g.advance(1); assert form.qty.text == "5", "the very stack you drop"
L.execute("C_Cursor = nil"); ns.SellFromBag(0, 1); g.advance(1); assert form.qty.text == "20", "or right-click"
L.execute("bags[0][1].stackCount = 4"); g.fire("BAG_UPDATE_DELAYED"); g.advance(1); assert form.qty.text == "9", "only what's left"
L.execute("bags[0][1].stackCount = 20"); g.fire("BAG_UPDATE_DELAYED"); g.advance(1); assert form.qty.text == "9", "never up by itself"
g.AuctionSageDB.sellMax = True; iron = bag(IRON); iron.Click(iron); g.advance(1); assert form.qty.text == "25", "the setting: all"
g.AuctionSageDB.sellMax = None; iron = bag(IRON); iron.Click(iron); g.advance(1); assert form.qty.text == "20"
form.max.Click(form.max); assert form.qty.text == "25", "Max: all of it"
# Refresh: new listings, a new price unless you typed one, and the quantity stays.
assert form.available.text == "30 available", form.available.text
L.execute("was = listings[2772]; listings[2772] = { { unit = 3000, qty = 7 } }")
form.refresh.Click(form.refresh); assert not form.refresh.enabled, "not twice at once"
g.advance(1); assert form.refresh.enabled and form.available.text == "7 available" and form.price.GetCopper(form.price) == 2999 and form.qty.text == "25"
form.price.SetCopper(form.price, 1234); form.priceEdited = True
L.execute("listings[2772] = was"); form.refresh.Click(form.refresh); g.advance(1)
assert form.available.text == "30 available" and form.price.GetCopper(form.price) == 1234, "a typed price stays"
iron = bag(IRON); iron.Click(iron); g.advance(1); form.max.Click(form.max)
def listing(n): return list(g.find(win, lambda w: bool(w.raw and w.rows and w.IsVisible(w))).rows.values())[n]
assert listing(0).amounts[1] == 4000 and listing(0).cells[3].text in (30, "30"), "what's listed, beside your bags"
r = listing(0); r.Click(r)
assert price_box.GetCopper(price_box) == 3999 and r.selected.shown, "clicking a listing goes just under it"
assert g.label(win, "^%d$" % (3999 * 25)) and g.label(win, "^%d$" % int(3999 * 25 * 0.95)), "total, and after the cut"
assert g.label(win, "A vendor pays more"), "warns that a vendor pays 50s"
post = g.button(win, "Post")
post.Click(post); g.advance(0)
ask = g.AuctionSageAsk
assert ask.shown and "vendor pays" in ask.text.text and not [c for c in calls() if c.startswith("post")], "asks before posting under vendor price"
g.button(ask, "Post anyway").Click(g.button(ask, "Post anyway")); g.advance(1)
assert "post commodity 1 2 25 3999" in calls(), "posted 25 for 24 hours at 39s 99c each"
assert g.label(win, "Posted 25 Iron Ore"), g.label(win, "Post")
pole = bag(POLE)
pole.Click(pole); g.advance(1)
post = g.button(win, "Post"); post.Click(post); g.advance(1)
assert "post item 3 2 1 nil 899" in calls(), "an item: buyout only, under the 9s one left (the 5s one was bought above)"
assert bag(IRON).vendor.shown and not bag(POLE).vendor.shown, "marks what a vendor pays more for"
L.execute("function hold(id) onCursor = id end")
# Several go up one at a time: done at the last, and slow ones aren't given up on.
dark = g.AuctionHouseFrame.ItemSellFrame.DisabledOverlay
assert dark.alpha == 0 and dark.mouse is False, "Blizzard's dark layer isn't over our page"
hears = lambda: sorted(g.AuctionHouseFrame.ItemSellFrame.hears.keys())
assert hears() == ["AUCTION_MULTISELL_UPDATE"], "its form doesn't hear our lookups"
L.execute("realPost = C_AuctionHouse.PostItem; C_AuctionHouse.PostItem = function() end")
def start():
    p = g.button(win, "Post"); p.Click(p); g.fire("AUCTION_MULTISELL_START", 3)
start(); g.fire("AUCTION_MULTISELL_UPDATE", 1, 3); g.fire("AUCTION_HOUSE_AUCTION_CREATED", 1); g.advance(8)
assert g.label(win, "Posting 1 of 3") and not g.label(win, "^Posted") and not g.label(win, "You only have"), "not done after the first"
g.fire("AUCTION_MULTISELL_UPDATE", 2, 3); g.advance(8); assert g.label(win, "Posting 2 of 3"), "still waiting"
g.fire("AUCTION_MULTISELL_UPDATE", 3, 3); assert g.label(win, "^Posted 1 Fishing Pole") and g.button(win, "Post"), "done"
start(); g.advance(11); assert g.label(win, "No answer from the server"), "gives up when nothing comes"
start(); g.fire("AUCTION_MULTISELL_FAILURE"); assert g.label(win, "stopped part way")
g.AuctionSageHost.Hide(g.AuctionSageHost); assert dark.alpha == 1 and dark.mouse is True, "as it was on Blizzard's own page"
assert len(hears()) == 3, "and hears lookups again"
g.AuctionSageHost.Show(g.AuctionSageHost); assert dark.alpha == 0
L.execute("C_AuctionHouse.PostItem = realPost"); g.advance(1); calls()
# Emptying our frame presses Blizzard's item button too, by way of secure buttons.
L.execute("""
inCombat, blizzHolds = false, {}
InCombatLockdown = function() return inCombat end
IsModifiedClick = IsModifiedClick or function() return false end
AuctionHouseFrame.CommoditiesSellFrame = { ItemDisplay = { GetItemLocation = function() return blizzHolds end } }
""")
form = g.find(win, lambda w: w.noItem and w.head and w.IsVisible(w))
for f in ("GetLeft", "GetBottom", "GetEffectiveScale"): form.head[f] = L.eval("function() return 1 end")
L.execute("UIParent.GetEffectiveScale = function() return 1 end")
pole = bag(POLE); pole.Click(pole); g.advance(1); assert form.name.text == "Fishing Pole"
g.inCombat = True; form.head.scripts.OnEnter(form.head); assert g.AuctionSageEmptyItem is None, "not in combat"
g.inCombat = False; form.head.scripts.OnEnter(form.head); cover = g.AuctionSageEmptyItem
assert cover.shown and cover.attrs["*type2"] == "macro"
cover.scripts.PreClick(cover, "LeftButton"); assert cover.attrs["*macrotext2"] == "", "a left-click leaves it"
cover.scripts.PostClick(cover, "LeftButton"); assert form.name.text == "Fishing Pole"
cover.scripts.PreClick(cover, "RightButton")
assert "AuctionSageLiftItem LeftButton" in cover.attrs["*macrotext2"] and g.AuctionSageLiftItem.attrs["*clickbutton1"] is not None
g.hold(POLE); g.blizzHolds = None # what Blizzard's button does: the item is on the cursor
cover.scripts.PostClick(cover, "RightButton")
assert g.onCursor is None and form.noItem.shown and not cover.shown, "both empty, nothing held"
g.blizzHolds = L.eval("{}"); form.head.scripts.OnEnter(form.head); assert cover.shown
g.fire("PLAYER_REGEN_DISABLED"); assert not cover.shown, "gone before combat"
L.execute("AuctionHouseFrame.CommoditiesSellFrame = false"); pole = bag(POLE); pole.Click(pole); g.advance(1); calls()
# Blocking keeps an item off the list, and Post won't take it.
def right(w): g.shiftDown = True; w.scripts.OnClick(w, "LeftButton"); g.shiftDown = False
right(bag(IRON)); g.advance(1)
assert not bag(IRON) and bag(POLE) and g.label(win, "is blocked")
g.fire("BAG_UPDATE_DELAYED"); g.advance(1)
assert not bag(IRON), "still blocked when bags change"
show_box = g.find(win, lambda w: bool(w.label and w.label.text == "Blocked items (1)"))
show_box.SetChecked(show_box, True); show_box.Click(show_box); g.advance(1)
iron = bag(IRON)
iron.scripts.OnClick(iron, "LeftButton"); g.advance(1)
assert g.button(win, "Post") is None and g.label(win, "You blocked this item"), "can't be posted"
ub = g.button(win, "Unblock item"); ub.Click(ub); g.advance(1)
assert bag(IRON) and g.button(win, "Block item"), "and back"
show_box.SetChecked(show_box, False); show_box.Click(show_box); g.advance(1); calls()
iron = bag(IRON); iron.Click(iron); g.advance(1)
assert price_box.GetCopper(price_box) == 3999
right(bag(IRON)); g.advance(1)
assert price_box.GetCopper(price_box) is None and g.label(win, "Pick an item"), "nothing picked: no old price left"
# Dropping an item on the form picks it; the empty emblem shows until then.
form = g.find(win, lambda w: w.noItem and w.head and w.IsVisible(w))
assert form.noItem.shown and not form.icon.shown, "empty slot"
form.head.Click(form.head); assert form.noItem.shown, "nothing held"
g.hold(5555); form.head.scripts.OnReceiveDrag(form.head)
assert g.onCursor is None and form.noItem.shown and g.label(win, "can't sell that"), "bound"
g.hold(IRON); form.head.scripts.OnReceiveDrag(form.head)
assert form.noItem.shown and g.label(win, "You blocked that item"), "blocked"
g.hold(POLE); form.head.scripts.OnReceiveDrag(form.head); g.advance(1)
assert g.onCursor is None and form.icon.shown and not form.noItem.shown and form.name.text == "Fishing Pole", "dropped"
calls(); g.ctrlDown = True; form.head.Click(form.head); pole = bag(POLE); pole.Click(pole); g.ctrlDown = False
assert [c for c in calls()] == ["try on |Hitem:6256|h[Fishing Pole]|h"] * 2 and form.name.text == "Fishing Pole", "tried on from the frame and the list"
form.head.Click(form.head, "RightButton")
assert form.noItem.shown and not form.icon.shown, "right-click empties it"
pole = bag(POLE); pole.Click(pole, "RightButton"); assert form.name.text == "Fishing Pole" and bag(POLE), "right-click picks, never blocks"
form.head.Click(form.head, "RightButton")
pole.scripts.OnDragStart(pole); assert g.onCursor == POLE
form.head.scripts.OnReceiveDrag(form.head); assert form.name.text == "Fishing Pole" and g.onCursor is None, "dragged from the list"
form.head.Click(form.head, "RightButton")
# Right-clicking your real bags opens Blizzard's Sell tab: back to ours with the item.
g.advance(1); L.execute("AuctionHouseFrame:SetPostItem(ItemLocation:CreateFromBagAndSlot(0, 3))")
assert ns.CurrentTab() == "sell" and form.name.text == "Fishing Pole" and form.icon.shown, "real bags"
buy = g.AuctionSageAHTab_shop; buy.Click(buy); g.advance(1)
L.execute("AuctionHouseFrame:SetPostItem(ItemLocation:CreateFromBagAndSlot(0, 3))")
assert ns.CurrentTab() is None, "only from Sage Sell"
# Unless the setting is on.
cog.Click(cog); g.advance(1)
bs = g.find(win, lambda w: w.label and w.label.text == "Right-clicking a bag item opens Sage Sell" and w.IsVisible(w))
assert not bs.checked, "off to start with"
bs.SetChecked(bs, True); bs.Click(bs); assert g.AuctionSageDB.bagToSell
mx = g.find(win, lambda w: w.label and w.label.text == "Sell all you have, not one stack" and w.IsVisible(w))
sb = g.find(win, lambda w: w.label and w.label.text == "Show my bags in Sage Sell" and w.IsVisible(w))
assert sb.checked, "on to start with"
sb.SetChecked(sb, False); sb.Click(sb); sell.Click(sell); g.advance(1)
wide = form.prices.total
assert not bag(IRON) and not bag(POLE) and form.head.IsVisible(form.head), "only the form and the listings"
ns.SellFromBag(0, 1); g.advance(1); assert form.name.text == "Iron Ore" and form.qty.text == "20", "from your own bags"
assert form.block.text == "Unblock item" and not form.post.enabled, "blocked further up: can be picked here, to unblock it"
form.block.Click(form.block); g.advance(1); assert form.block.text == "Block item" and form.post.enabled
form.block.Click(form.block); g.advance(1); assert form.name.text == "Iron Ore" and form.block.text == "Unblock item", "blocking it here doesn't lose it"
form.head.Click(form.head, "RightButton"); assert "Right-click an item in your bags" in form.name.text
cog.Click(cog); g.advance(1); sb.SetChecked(sb, True); sb.Click(sb); sell.Click(sell); g.advance(1)
assert bag(POLE) and not bag(IRON) and form.prices.total == wide - 242, "back"
cog.Click(cog); g.advance(1); calls()
assert not mx.checked; mx.SetChecked(mx, True); mx.Click(mx); assert g.AuctionSageDB.sellMax; mx.SetChecked(mx, False); mx.Click(mx)
for start in ("shop", None):
    if start: buy.Click(buy)
    else: ns.LeaveTabs(True)
    form.head.Click(form.head, "RightButton"); g.advance(1)
    L.execute('GetMouseButtonClicked = function() return "RightButton" end; AuctionHouseFrame:SetPostItem(ItemLocation:CreateFromBagAndSlot(0, 3))')
    assert ns.CurrentTab() == "sell" and form.name.text == "Fishing Pole", start
buy.Click(buy); g.advance(1)
L.execute('GetMouseButtonClicked = function() return "LeftButton" end; AuctionHouseFrame:SetPostItem(ItemLocation:CreateFromBagAndSlot(0, 3)); GetMouseButtonClicked = nil')
assert ns.CurrentTab() is None, "dropped on Blizzard's own page: stays there"
g.AuctionSageDB.bagToSell = None
sell.Click(sell); g.advance(1); L.execute("AuctionHouseFrame:SetDisplayMode({ 'buy' })")
assert ns.CurrentTab() is None, "Blizzard's own tabs still work"
sell.Click(sell); g.advance(1); calls()
L.execute("AuctionSageDB.sellBlocked = nil"); g.fire("BAG_UPDATE_DELAYED"); g.advance(1); calls()
print("sell: blocking, bags grouped and priced, live undercut, warns under vendor price, posts")

# 17. Sage Auctions: yours, which are undercut, and cancelling.
L.execute("""
  local function keyOf(id) return { itemID = id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 } end
  owned = {
    { auctionID = 11, itemKey = keyOf(2772), quantity = 10, buyoutAmount = 4500, timeLeftSeconds = 7200, status = 0 },
    { auctionID = 12, itemKey = keyOf(6256), quantity = 2, buyoutAmount = 400, timeLeft = 2, status = 0 },
    { auctionID = 13, itemKey = keyOf(2589), quantity = 5, buyoutAmount = 300, timeLeftSeconds = 2820, status = 1 },
  }
  local A = C_AuctionHouse
  A.QueryOwnedAuctions = function() log("owned"); C_Timer.After(0, function() fire("OWNED_AUCTIONS_UPDATED") end) end
  A.GetNumOwnedAuctions = function() return #owned end
  A.GetOwnedAuctionInfo = function(i) return owned[i] end
  A.GetCancelCost = function() return 0 end
  A.CanCancelAuction = function() return true end
  A.CancelAuction = function(id)
    log("cancel auction", id)
    for i, a in ipairs(owned) do if a.auctionID == id then table.remove(owned, i) end end
    C_Timer.After(0, function() fire("AUCTION_CANCELED", id) end)
  end
""")
auc = g.AuctionSageAHTab_auctions
auc.Click(auc); g.advance(1)
assert "owned" in calls()
def sold_row(): return g.find(win, lambda w: bool(w.cells and w.item and w.item.auctionID == 13 and w.IsVisible(w)))
assert g.row(win, "Iron Ore") and g.row(win, "Fishing Pole") and sold_row(), "all three"
r = sold_row()
assert r.cells[1].text == "|cff40ff40Sold:|r Linen Cloth (5)" and r.amounts[2] is None and "Incoming" in r.cells[2].text and r.amounts[3] == 285, "all of it, after the cut"
assert r.cells[4].text == "|cff99999947m|r", "until the money comes"
names = lambda: [x.item.auctionID for x in g.find(win, lambda w: w.isFirst and w.IsVisible(w)).rows.values() if x.item]
assert names() == [13, 12, 11], names()
h = g.find(win, lambda w: bool(w.label and w.label.text == "Item" and w.IsVisible(w))); h.Click(h)
assert names() == [13, 11, 12], ("sold ones stay on top", names())
h.Click(h)
assert g.row(win, "Iron Ore (10)").amounts[2] == 4500, "one still up gives the price of one"
assert g.row(win, "Fishing Pole").amounts[2] == 400, "gear too"
head = g.label(win, "^3 auctions").text
assert "1 sold for 285" in head and "43510 if the rest sell" in head, head
tip = g.find(win, lambda w: bool(w.scripts.OnEnter and w.text and "before Blizzard's 5% cut" in w.text))
assert tip and "Sold for 300 before" in tip.text and "45800 before the cut" in tip.text
tip.scripts.OnEnter(tip)
assert g.row(win, "Iron Ore (10)").cells[4].text == "2h" and sold_row().cells[5].text == ""
g.button(win, "Check prices").Click(g.button(win, "Check prices")); g.advance(2)
assert g.row(win, "Iron Ore").cells[5].text == "Undercut", "40s listed under your 45s"
assert g.row(win, "Fishing Pole").cells[5].text == "Lowest", "your 4s is under the 5s one"
# Old prices: the button checks again before it cancels anything.
calls(); g.advance(301)
cu = g.button(win, "Cancel undercut")
assert cu, "not offering to cancel on old prices"
cu.Click(cu); g.advance(2)
assert not any("cancel" in c for c in calls()), "the first click only checks"
assert g.label(win, "1 undercut. Click Cancel next")
cu = g.button(win, "Cancel next (1)"); cu.Click(cu)
assert not ask.shown and g.row(win, "Iron Ore").cells[5].text == "Cancelling..."
cu.Click(cu); g.advance(1)
assert calls().count("cancel auction 11") == 1 and not g.row(win, "Iron Ore"), "cancelled and gone"
# Shift-click cancels straight away, but asks if it would cost money.
L.execute("""
  IsShiftKeyDown = function() return true end
  table.insert(owned, { auctionID = 14, itemKey = owned[1].itemKey, quantity = 1, buyoutAmount = 700, timeLeft = 2, status = 0 })
  table.insert(owned, { auctionID = 15, itemKey = owned[1].itemKey, quantity = 1, buyoutAmount = 800, timeLeft = 2, status = 0, bidder = "x" })
  C_AuctionHouse.GetCancelCost = function(id) return id == 15 and 40 or 0 end
""")
g.fire("OWNED_AUCTIONS_UPDATED")
def auction(i): return g.find(win, lambda w: bool(w.cells and w.item and w.item.auctionID == i))
r = auction(14); r.scripts.OnClick(r, "LeftButton"); g.advance(1)
assert "cancel auction 14" in calls() and not ask.shown and not auction(14)
r = auction(15); r.scripts.OnClick(r, "LeftButton"); g.advance(1)
assert ask.shown and "costs" in ask.text.text and not any("cancel" in c for c in calls())
ask.Hide(ask)
r = sold_row(); r.scripts.OnClick(r, "LeftButton"); g.advance(1)
assert not any("cancel" in c for c in calls()), "sold ones can't be"
L.execute("IsShiftKeyDown = function() return false end; table.remove(owned)")
g.fire("OWNED_AUCTIONS_UPDATED")
# The game can refuse: say so, and lead to Blizzard's list from then on.
L.execute("""
  local A = C_AuctionHouse
  realCancel = A.CancelAuction
  A.CancelAuction = function(id) log("refused", id, tostring(AuctionSageAsk.shown)); fire("ADDON_ACTION_BLOCKED", "AuctionSage", "CancelAuction()") end
""")
pole = g.row(win, "Fishing Pole"); pole.Click(pole)
cb = g.button(win, "Cancel auction"); cb.Click(cb); g.advance(0)
g.button(ask, "Cancel auction").Click(g.button(ask, "Cancel auction")); g.advance(1)
assert "refused 12 true" in calls(), "called first thing in the click, before the box closes"
assert g.label(win, "The game refused the cancel"), "said so, not 'Cancelling'"
mode = g.AuctionHouseFrame.mode
bl = g.button(win, "Blizzard's list"); bl.Click(bl)
assert not win.shown and L.eval("function(a) return a == AuctionHouseFrame.mode end")(mode), "uncovers Blizzard's view without switching it"
L.execute("C_AuctionHouse.CancelAuction = realCancel")
auc.Click(auc); g.advance(1)
L.execute("keep = listings[2589]; listings[2589] = { { unit = 10, qty = 5, mine = true }, { unit = 12, qty = 5 } }")
got = []
ns.Query.Listings(ns.Query.KeyFor(2589), True, 1, lambda rows, *a: got.append([(r.unit, r.own) for r in rows.values()])); g.advance(2)
assert got == [[(10, 5), (12, 0)]], f"marked yours without a count: still yours ({got})"
L.execute("listings[2589] = keep"); calls()
print("auctions: listed, undercut found with a live check, cancelled after asking")

# 18. Settings: which page opens first.
cog.Click(cog); g.advance(0)
assert ns.CurrentTab() == "settings" and not g.AuctionSageAHTab_auctions.selected
radio = g.find(win, lambda w: w.label and w.label.text == "Sage Sell" and w.IsVisible(w))
radio.Click(radio)
assert g.AuctionSageDB.firstTab == "sell"
def reopen():
    g.fire("AUCTION_HOUSE_CLOSED"); g.advance(1); g.fire("AUCTION_HOUSE_SHOW"); g.advance(1)
reopen(); assert ns.CurrentTab() == "sell", ns.CurrentTab()
g.AuctionSageDB.firstTab = "blizzard"; reopen(); assert ns.CurrentTab() is None, "Blizzard's own view"
g.AuctionSageDB.firstTab = "last"
g.AuctionSageAHTab_auctions.Click(g.AuctionSageAHTab_auctions); g.advance(0)
reopen(); assert ns.CurrentTab() == "auctions", "the one you left on"
print("settings: first page is Blizzard's, one of ours, or the last one")

# 19. Settings: scanning when the auction house opens, unless scanned lately.
L.execute("C_AuctionHouse.ReplicateItems = function() log('replicate') end")
db = g.AuctionSageDB
db.autoScan, db.autoScanMinutes = True, 30; db.lastScan = -100000  # the 15 minute wait is long over
db.scans["us:111"].t = g.now - 10 * 60
calls(); reopen()
assert "replicate" not in calls(), "scanned 10 minutes ago: not again"
db.scans["us:111"].t = g.now - 31 * 60
reopen(); assert "replicate" in calls(), "31 minutes ago: scans"
L.execute("AuctionSageDB.lastScan = -100000; AuctionSageDB.scans[\"us:111\"].t = now - 31 * 60")
db.autoScan = False; db.scans["us:111"].t = 0
reopen(); assert "replicate" not in calls(), "off: never"
cog.Click(cog); g.advance(0)
mins = g.find(win, lambda w: w.scripts.OnEditFocusLost and w.IsVisible(w))
mins.SetText(mins, "5"); mins.scripts.OnEditFocusLost(mins)
sim = g.find(win, lambda w: w.kind == "disenchant" and w.IsVisible(w))
assert sim.text == "5" and g.find(win, lambda w: w.kind == "vendor" and w.IsVisible(w)).text == ""
type_in(sim, "12"); assert db.similar.disenchant == 12
type_in(sim, ""); assert db.similar.disenchant is False, "empty stays empty after a reload"
assert db.autoScanMinutes == 15 and mins.text == "15", "Blizzard's 15 minutes is the least"

# 20. Sage Buy starts over after closing, unless the setting keeps it.
def use_buy():
    tab.Click(tab); g.advance(1)
    b = g.button(win, "Browse"); b.Click(b)
    box = L.eval("function(w) return w.takesItems and w:IsVisible() end")
    e = g.find(win, box); e.SetText(e, "Ore")
    db.search.minPrice = 5; db.search.path = L.table_from(["Weapons"])
    b = g.button(win, "Search"); b.Click(b); g.advance(2)
    r = g.row(win, "Iron Ore"); assert r, "found"
    r.Click(r); g.advance(1); assert g.button(win, "Back").IsVisible(g.button(win, "Back"))
    return e
db.firstTab, db.keepBuy = "shop", None
least = db.flipMin_vendor
e = use_buy(); lists = len(db.lists)
db.flipFilter_vendor.maxPrice = 7
reopen()
assert ns.CurrentTab() == "shop" and e.IsVisible(e) and e.text == "", "back on an empty Browse"
assert not g.row(win, "Iron Ore") and db.search.minPrice is None and db.search.path is None and db.flipFilter_vendor.maxPrice is None
assert g.label(win, "Tip: Pick a category") and db.flipMin_vendor == least and len(db.lists) == lists
use_buy();
cog.Click(cog); g.advance(0)
keep = g.find(win, lambda w: w.label and w.label.text == "Keep my search after closing" and w.IsVisible(w))
keep.parent.scripts.OnShow(keep.parent) # the game does this when the page shows
assert not keep.GetChecked(keep), "off to begin with"
keep.SetChecked(keep, True); keep.scripts.OnClick(keep); assert db.keepBuy is True
use_buy(); reopen()
b = g.button(win, "Back"); assert b and b.IsVisible(b), "the open item is still there"
b.Click(b); g.advance(0)
assert g.row(win, "Iron Ore") and e.text == "Ore" and db.search.minPrice == 5, "and the search"
print("Sage Buy: starts over after closing, or keeps the search if set")

# 21. Settings: which lines the tooltip has.
def tip(item):
    L.execute("""tipLines = {}; GameTooltip.AddDoubleLine = function(_, l) tipLines[#tipLines + 1] = l end""")
    g.tooltipCall(g.GameTooltip, L.eval("{ id = %d }" % item))
    return [x for x in g.tipLines.values()]
full = tip(9999)
L.execute("""
  spots, line = {}, widget()
  line.GetFont = function() return "font", 12, "" end
  GameTooltip.GetName = function() return "GameTooltip" end
  GameTooltip.NumLines = function() return #tipLines end
  for i = 1, 5 do _G["GameTooltipTextRight" .. i] = line end
  realCreate = CreateFrame
  CreateFrame = function(...)
    local f = realCreate(...)
    local make = function(s)
      local w = widget(s)
      w.SetPoint = function(s, _, _, _, x) s.x = x end
      w.GetStringWidth = function() return secret end -- as on a tooltip in combat
      return w
    end
    f.CreateFontString, f.CreateTexture = make, make
    return f
  end
""")
assert tip(9999) == full
coins = [m for m in g.GameTooltip.asageCoins.values()]
assert len(coins) == 4 and all(m.shown for m in coins)
assert {m[1].icon.x for m in coins} == {0} and {m[1].text.x for m in coins} == {-14}, "copper in one place on every line"
assert {m[2].icon.x for m in coins if m[2].icon.shown} == {-35}, "and silver"
L.execute('line.GetFont = function() return "other font", 12, "" end; secretWidths = true')
g.GameTooltip.Hide(g.GameTooltip); g.GameTooltip.Show(g.GameTooltip)
assert tip(9999) == full and not any(m.shown for m in coins), "can't measure: plain text stays"
L.execute('line.GetFont = function() return "font", 12, "" end; secretWidths = nil'); tip(9999); assert all(m.shown for m in coins)
g.GameTooltip.Hide(g.GameTooltip); assert not any(m.shown for m in coins), "gone with the tooltip"
L.execute("CreateFrame, GameTooltip.GetName, GameTooltip.NumLines = realCreate, nil, nil; for i = 1, 5 do _G['GameTooltipTextRight' .. i] = nil end")
assert len(full) == 5 and full[0] == "Vendor price" and full[1].startswith("Auction") and full[2:4] == ["Market value", "Disenchant value"] and "listed" in full[4], full
def example(top):
    f = g.find(top, L.eval("function(w) return w.rows ~= nil and w.Refresh ~= nil and w.rows[1] ~= nil and w.rows[1].left ~= nil end"))
    return [r.left.text for r in f.rows.values() if r.left.text]
cog.Click(cog); g.advance(0)
# The arrows move a line, on the tooltip and in the example.
def boxes(top): return g.find(top, L.eval("function(w) return w.up ~= nil and w.down ~= nil and w.key == AuctionSageDB.tooltipOrder[1] end"))
c = boxes(win); assert c.label.text == "Vendor price" and not c.up.enabled and c.down.enabled
c.down.Click(c.down)
assert tip(9999)[:3] == [full[1], "Vendor price", "Market value"] and example(win)[2] == "Vendor price", tip(9999)
assert boxes(win).label.text.startswith("Auction price")
c = g.find(win, L.eval("function(w) return w.key == 'vendor' and w.up ~= nil end")); c.up.Click(c.up)
assert tip(9999) == full, "and back"
db.tooltipOrder = L.table_from(["listed", "nonsense", "vendor"]); g.fire("ADDON_LOADED", "AuctionSage")
assert list(db.tooltipOrder.values()) == ["listed", "vendor", "lowest", "market", "disenchant"], "saved order kept, new lines added"
db.tooltipOrder = None; g.fire("ADDON_LOADED", "AuctionSage"); assert tip(9999) == full
for i, line in enumerate(ns.TOOLTIP_LINES.values()):
    c = g.find(win, L.eval("function(w) return w.key == '%s' and w.label and w:IsVisible() end" % line.key))
    c.SetChecked(c, False); c.scripts.OnClick(c)
    assert tip(9999) == full[i + 1:], line.key
    want = full[i + 1:]
    got = example(win)[1:]
    assert [x.split(" listed")[-1] for x in got] == ([x.split(" listed")[-1] for x in want] or ["Auction Sage adds nothing"]), (got, want)
assert not g.AuctionSageAPI.ShowsTooltipPrice(9999) and g.AuctionSageAPI.GetPrice(9999), "other addons may show it then"
c = g.find(win, L.eval("function(w) return w.key == 'market' and w.label and w:IsVisible() end"))
c.SetChecked(c, True); c.scripts.OnClick(c); assert tip(9999) == ["Market value"]
# Market values turned off: everywhere at once.
mv = g.find(win, lambda w: w.label and w.label.text == "Show market values" and w.IsVisible(w))
assert mv.checked, "on to start with"
mv.SetChecked(mv, False); mv.Click(mv)
assert tip(9999) == [] and not c.enabled and db.tooltip.market, "gone from tooltips, its own box kept for later"
def heads(): return [h.label.text for h in g.find(win, lambda w: w.heads and w.IsVisible(w)).heads.values() if h.shown]
shop = g.AuctionSageAHTab_shop; shop.Click(shop); g.advance(1)
g.button(win, "Browse").Click(g.button(win, "Browse")); g.advance(1)
assert "Market" not in heads() and "Price" in heads(), heads()
r = L.eval("{ key = { itemID = 2772 }, itemID = 2772, min = 99999999 }")
assert ns.Passes(r, L.eval("{ deals = true }")), "an old Deals filter hides nothing"
sell.Click(sell); g.advance(1)
assert "Market" not in heads() and not g.button(win, "Market value"), heads()
cog.Click(cog); g.advance(0); mv.SetChecked(mv, True); mv.Click(mv)
assert tip(9999) == ["Market value"] and not ns.Passes(r, L.eval("{ deals = true }"))
sell.Click(sell); g.advance(1); assert "Market" in heads(), "and back"
cog.Click(cog); g.advance(0)
print("tooltip: each line can be turned off; market values too, everywhere")

# 22. The same settings in the game's Options, without the auction house.
g.fire("AUCTION_HOUSE_CLOSED"); g.advance(1); calls()
g.SlashCmdList.AUCTIONSAGE("settings"); assert "options 77" in calls()
page = L.eval("optionsPage"); assert not page.shown
page.Show(page)
def opt(key): return g.find(page, L.eval("function(w) return w.key == '%s' and w.label ~= nil end" % key))
c = opt("lowest"); assert c and not c.checked, "as set in the auction house"
c.SetChecked(c, True); c.scripts.OnClick(c); assert db.tooltip.lowest is True
assert example(page) == example(win) == ["Example Bracers", "Auction", "Market value"], (example(page), example(win))
shares = [g.find(x, L.eval("function(w) return w.text == 'Share scans' end")) for x in (page, win)]
assert all(shares), "Share's box is on both"
page.Hide(page); n = len(page.children); page.Show(page); assert len(page.children) == n, "made once"
mins = g.find(page, L.eval("function(w) return w.scripts.OnEditFocusLost ~= nil end"))
mins.SetText(mins, "45"); mins.scripts.OnEditFocusLost(mins); assert db.autoScanMinutes == 45
print("settings: also in the game's Options, and /asage settings opens them anywhere")

# 23. The minimap button.
mb = g.AuctionSageMinimapButton
assert mb and mb.shown and db.minimap is True, "on to begin with"
page.Hide(page); calls()
g.AuctionSageLedger_Toggle = None
mb.Click(mb); assert g.AuctionSageLookupFrame.shown and not calls(), "away from the auction house: the lookup"
mb.Click(mb); assert not g.AuctionSageLookupFrame.shown
L.execute("AuctionSageLedger_Toggle = function() log('ledger') end")
mb.Click(mb); assert calls() == ["ledger"]
mb.Click(mb, "RightButton"); assert "options 77" in calls()
mb.scripts.OnEnter(mb)
mb.scripts.OnDragStart(mb); mb.scripts.OnUpdate(mb); mb.scripts.OnDragStop(mb)
assert abs(db.minimapAngle - 90) < 1e-6 and not mb.scripts.OnUpdate, "dragged to the top"
db.firstTab = "blizzard"; g.fire("AUCTION_HOUSE_SHOW"); g.advance(1)
mb.Click(mb); g.advance(0); assert ns.CurrentTab() is not None; mb.scripts.OnEnter(mb)
mb.Click(mb); g.advance(0); assert ns.CurrentTab() is None
g.fire("AUCTION_HOUSE_CLOSED"); g.advance(1); page.Show(page)
c = g.find(page, L.eval("function(w) return w.label ~= nil and w.label.text == 'Minimap button' end"))
assert c.checked; c.SetChecked(c, False); c.scripts.OnClick(c)
assert not mb.shown and db.minimap is False
c.SetChecked(c, True); c.scripts.OnClick(c); assert mb.shown
print("minimap button: opens what fits, drags, turns off")

# 24. Away from the auction house nothing runs, and only four events are listened to.
page.Hide(page); g.fire("AUCTION_HOUSE_CLOSED"); g.advance(1)
assert g.tickers == 0, g.tickers
L.execute("""heard = {}; for _, f in ipairs(frames) do for ev in pairs(rawget(f, "events") or {}) do heard[ev] = true end end""")
ours = set(g.heard.keys()) - {"GLOBAL_MOUSE_DOWN"}
assert ours == {"ADDON_LOADED", "PLAYER_ENTERING_WORLD", "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED"}, ours
g.fire("AUCTION_HOUSE_SHOW"); g.advance(1); assert g.tickers == 1
g.fire("AUCTION_HOUSE_CLOSED"); g.advance(1); assert g.tickers == 0

# 25. Prices read straight from the saved text: every item, in order or not, and shared ones.
L.execute("""
function checkText(ids, extra)
  local parts, want = {}, {}
  for i, id in ipairs(ids) do want[id] = id * 7 + 1; parts[i] = ("%d,%d,%d,3%s;"):format(id, want[id], id * 9, extra or "") end
  AuctionSageDB.scans["us:111"].items = table.concat(parts); AuctionSageLib.ForgetLive("us:111")
  for id = 0, 4000 do
    local p = AuctionSageLib.GetPrice(id)
    assert((p and p.min) == want[id], id); if p then assert(p.market == id * 9 and p.qty == 3) end
  end
  for id, min in pairs(AuctionSageLib.LowestPrices()) do assert(want[id] == min, id) end
end
local up, one, mixed = {}, { 17 }, {}
for id = 1, 3999, 3 do up[#up + 1] = id end
for i, id in ipairs(up) do mixed[(i * 7) % #up + 1] = id end
checkText(up); checkText(one); checkText(mixed); checkText({}); assert(not AuctionSageLib.HasPrices())
-- Shared prices, 10 minutes older for one item and newer for the other.
local s = AuctionSageDB.scans["us:111"]
s.t, s.items = 1000, "5,50,50,1;6,60,60,1;"
AuctionSageAppData = { houses = { ["us:111"] = { t = 1600, items = "5,55,55,1,20,3;6,66,66,1,0,2;7,77,77,1,0,1;" } } }
local L = AuctionSageLib
assert(L.GetPrice(5).min == 50 and L.GetPrice(6).min == 66 and L.GetPrice(6).sources == 2 and select(2, L.GetPrice(7)) == "shared")
local low = L.LowestPrices(); assert(low[5] == 50 and low[6] == 66 and low[7] == 77)
AuctionSageAppData = nil
""")
print("idle: no timers, four events; prices read from the saved text")

# 26. Looking an item up by name, away from the auction house.
L.execute("""
AuctionSageDB.scans["us:111"].items = "2589,500,510,20;2770,1000,2000,500;2772,4000,4000,30;4444,7,8,9;6256,500,500,2;"
AuctionSageLib.ForgetLive("us:111")
AuctionSageDB.names.text = "\\n"
-- Only sent when asked for, and one never comes.
have = { [2770] = true }; realInfo = C_Item.GetItemInfo
""")
L.execute("asked = 0; requestItem = function(id) asked = asked + 1; C_Timer.After(0.1, function() have[id] = true end) end")
src = (ROOT / "AuctionSage" / "Lookup.lua").read_text(encoding="utf-8")
L.execute("C_Item.GetItemInfo = function(id) if have[id] then return realInfo(id) end end")
g.loadstring(src, "@Lookup.lua")("AuctionSage", ns) # again, with that GetItemInfo
def found(): return [(r.cells[1].text, r.amounts[2], r.amounts[3], r.cells[4].text) for r in lw.table.rows.values() if r.shown]
def look(text): lw.box.SetText(lw.box, text); lw.box.scripts.OnTextChanged(lw.box, True); return found()
g.SlashCmdList.AUCTIONSAGE("Ore"); lw = g.AuctionSageLookupFrame
assert lw.shown and found() == [("Copper Ore", 1000, 2000, "500")] and "Loading item names: 1 of 5" in lw.status.text, (found(), lw.status.text)
g.advance(0.6); assert [x[0] for x in found()] == ["Copper Ore", "Iron Ore"], "appears as names come in"
g.advance(60); assert lw.status.text == "2 found" and g.asked < 20, (lw.status.text, g.asked)
assert db.names.text.count(":") == 4, db.names.text
assert look("ore iron") == [("Iron Ore", 4000, 4000, "30")] == look("  IRON  ")
assert look("2770") == [] and "Nothing by that name" in lw.empty.text, "item numbers aren't names"
assert look("") == [] and "Type part" in lw.empty.text
assert look("%") == [] and [x[0] for x in look("i")][0] == "Iron Ore", "starting with it comes first"
g.SlashCmdList.AUCTIONSAGE("lookup |cffffffff|Hitem:6256|h[Fishing Pole]|h|r"); assert [x[0] for x in found()] == ["Fishing Pole"]
g.SlashCmdList.AUCTIONSAGE(""); assert not lw.shown; g.advance(5)
g.asked = 0; g.SlashCmdList.AUCTIONSAGE("lookup iron"); assert len(found()) == 1 and g.asked == 1, "names are kept: only the unknown one is asked for"
lw.Hide(lw)
# At the auction house a click searches Sage Buy, without old filters.
g.fire("AUCTION_HOUSE_SHOW"); g.advance(1); db.search.minPrice = 99999999
g.SlashCmdList.AUCTIONSAGE("lookup iron"); calls()
r = lw.table.rows[1]; r.scripts.OnClick(r, "LeftButton"); g.advance(1)
assert "browse Iron Ore" in calls() and ns.CurrentTab() == "shop" and db.search.minPrice is None and g.row(win, "Iron Ore")
lw.Hide(lw); g.fire("AUCTION_HOUSE_CLOSED"); g.advance(1)
print("item lookup: by part of a name, anywhere; names load once; a click searches Sage Buy")

# 27. Checking a scan against the live auction house.
g.SlashCmdList.AUCTIONSAGE("scan check"); assert "Open the auction house first" in list(g.printed.values())[-1]
g.fire("AUCTION_HOUSE_SHOW"); g.advance(1)
L.execute("""
liveIds = {}
C_AuctionHouse.SendBrowseQuery = function(q) log("browse", q.searchString); C_Timer.After(40, function()
  local function r(id, lvl, min, qty) return { itemKey = { itemID = id, itemLevel = lvl, itemSuffix = 0 }, minPrice = min, totalQuantity = qty } end
  browse = { r(1, 0, 100, 10), r(2, 5, 300, 1), r(2, 9, 200, 2), r(3, 0, 1000, 5), r(2770, 0, 50, 4), r(5, 0, 0, 0), r(1, 0, 100, 10) }
  fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED") end) end
AuctionSageDB.scans["us:111"] = { t = GetServerTime() - 60, items = "1,99,100,10;2,200,250,3;3,1050,1100,6;4,70,70,1;" }
AuctionSageLib.ForgetLive("us:111"); printed = {}
""")
g.SlashCmdList.AUCTIONSAGE("scan check"); g.advance(35); assert db.scanCheck is None, "a long search isn't given up on"
g.SlashCmdList.AUCTIONSAGE("scan check"); g.advance(10); g.advance(40)
c, said = db.scanCheck, "\n".join(g.printed.values())
assert (c.live, c.scanned, c.both, c.same, c.near, c.scanQty, c.liveQty) == (4, 4, 3, 2, 3, 20, 22), dict(c)
assert c.twice == 1 and (c.amounts[1].id, c.amounts[1].scan, c.amounts[1].live) == (3, 6, 5) and len(c.amounts) == 1, "one that comes twice counts once"
assert "item 3: 6 in the scan, 5 now" in said
assert list(c.missing.values()) == [2770] and list(c.different.values()) == ["3,1050,1000"]
assert "has 3 of them (75.0%)" in said and "Copper Ore" in said and "Already checking" in said and db.live["us:111"] is None, said
g.SlashCmdList.AUCTIONSAGE("scan check"); g.advance(1); g.fire("AUCTION_HOUSE_CLOSED"); g.advance(400)
assert "the auction house closed" in list(g.printed.values())[-1]
db.lastScans = L.eval("{ ['us:Normal'] = 50, ['us:PvP'] = 99999 }"); g.fire("ADDON_LOADED", "AuctionSage")
assert db.lastScan == 99999 and db.lastScans is None, "the latest of the times kept for each ruleset"
print("scan check: compares a scan with a search of everything")
print("autoscan: on open, not within the time you set, never under 15 minutes")
# 28. Names with numbers in them.
g.testW = ns.W
L.execute("""
function sortedNames(desc)
  local out = {}
  local x = testW.Table(UIParent, { width = 300, height = 200 }, { { title = "Name", width = 0, key = "name", value = function(r) return r.n end } },
    function() end, nil, "numbers" .. tostring(desc), { key = "name", desc = desc })
  x:SetItems({ { n = "Page 12" }, { n = "Page 2" }, { n = "Apple" }, {}, { n = "Page 1" }, { n = "Page 10" } })
  for i, r in ipairs(x.items) do out[i] = r.n or "-" end
  return table.concat(out, ",")
end
""")
assert g.sortedNames(False) == "Apple,Page 1,Page 2,Page 10,Page 12,-", g.sortedNames(False)
assert g.sortedNames(True) == "Page 12,Page 10,Page 2,Page 1,Apple,-", g.sortedNames(True)
print("names with numbers: 2 before 12")
# 29. Nothing for sale: no results event, only word of an answer. And lost requests.
g.fire("AUCTION_HOUSE_SHOW"); g.advance(1); g.fire("AUCTION_HOUSE_CLOSED"); g.fire("AUCTION_HOUSE_SHOW"); g.advance(1)
L.execute("""
local A = C_AuctionHouse
local keep = {}
for _, k in ipairs({ "SendSearchQuery", "HasFullCommoditySearchResults", "HasFullItemSearchResults", "GetNumCommoditySearchResults",
  "GetNumItemSearchResults", "GetCommoditySearchResultInfo", "RequestMoreCommoditySearchResults" }) do keep[k] = A[k] end
sent, full, num, got = 0, false, 0, nil
A.SendSearchQuery = function() sent = sent + 1; if onSend then onSend() end end
A.HasFullCommoditySearchResults = function() return full end
A.HasFullItemSearchResults = function() return full end
A.GetNumCommoditySearchResults = function() return num end
A.GetNumItemSearchResults = function() return 0 end
A.GetCommoditySearchResultInfo = function(_, i) return { unitPrice = 10 * i, quantity = 1 } end
A.RequestMoreCommoditySearchResults = function() C_Timer.After(1, function() num, full = 2, true; fire("COMMODITY_SEARCH_RESULTS_ADDED", 2772) end) end
function ask(commodity, isFull, n, f)
  sent, full, num, got, onSend = 0, isFull, n, nil, f
  testQ.Listings({ itemID = 2772, itemLevel = 0, itemSuffix = 0 }, commodity, 100, function(rows, err) got = err or #rows end)
end
function later(event) return function() C_Timer.After(0.2, function() fire(event) end) end end
function restore() for k, v in pairs(keep) do A[k] = v end end
""")
g.testQ = ns.Query
RESP = "AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED"
for commodity, event in ((True, "COMMODITY_SEARCH_RESULTS_RECEIVED"), (True, RESP), (False, RESP)):
    g.ask(commodity, True, 0, g.later(event)); g.advance(1)
    assert g.got == 0 and g.sent == 1, (commodity, event, g.got, "none, at once")
g.ask(True, False, 0, g.later(RESP)); g.advance(4); assert g.got is None, "not sure yet"
g.advance(8); assert g.got == 0 and g.sent == 2, "answered twice with nothing"
g.ask(True, False, 0, None); g.advance(6); assert g.sent == 2 and g.got is None, "lost: asked again"
g.advance(30); assert g.sent == 2 and "didn't answer" in str(g.got), "no answer at all is still said"
g.ask(True, False, 1, L.eval("function() fire('COMMODITY_SEARCH_RESULTS_UPDATED', 2772) end")); g.advance(3)
assert g.got == 2 and g.sent == 1, "the rest arrives as added results"
g.ask(True, False, 1, None); g.advance(12)
assert g.got == 2 and g.sent == 2, "no event at all, but it's there: use it"
g.restore(); g.fire("AUCTION_HOUSE_CLOSED"); g.advance(40)
print("nothing for sale: said at once; lost requests asked again once")
print("ALL PASSED")
