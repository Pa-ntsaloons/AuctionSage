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
function CreateFrame(_, name, parent) local w = widget(parent or UIParent); frames[#frames+1] = w; if name then _G[name] = w end; return w end
function fire(ev, ...) for _, f in ipairs(frames) do if f.scripts.OnEvent then f.scripts.OnEvent(f, ev, ...) end end end
GetTime = function() return now end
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
C_Timer = { After = function(d, f) n = n + 1; timers[#timers+1] = { at = now + d, f = f, n = n } end, NewTicker = function(d, f) local function again() f(); C_Timer.After(d, again) end; C_Timer.After(d, again) end }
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
  GetNumCommoditySearchResults = function(id) return #listings[id] end,
  GetCommoditySearchResultInfo = function(id, i) local r = listings[id][i]; return { unitPrice = r.unit, quantity = r.qty, numOwnerItems = r.own or 0, containsOwnerItem = r.mine, totalNumberOfOwners = 1 } end,
  HasFullCommoditySearchResults = function() return true end,
  GetNumItemSearchResults = function(k) return #listings[k.itemID] end,
  GetItemSearchResultInfo = function(k, i) local r = listings[k.itemID][i]; return { auctionID = r.id, buyoutAmount = r.price, quantity = r.qty } end,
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
    for k, r in ipairs(listings[6256]) do if r.id == id then table.remove(listings[6256], k) end end
  end,
}
TooltipDataProcessor = { AddTooltipPostCall = function() end }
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
assert ns.Query.Cost(rows, 73, True)[:3] == (50 * 10 + 23 * 12, 73, 12)
assert ns.Query.Cost(rows, 500, True)[:2] == (50 * 10 + 40 * 12 + 5 * 99, 95), "own auctions aren't for sale to you"
items = L.eval("{ {unit=100, qty=1, own=0, price=100}, {unit=120, qty=1, own=1, price=120}, {unit=150, qty=2, own=0, price=300} }")
total, got, top, picks = ns.Query.Cost(items, 2, False)
assert (total, got, len(picks)) == (400, 3, 2), "whole auctions, never your own"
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
  AuctionHouseFrame.SetDisplayMode = function(self, mode) self.mode = mode end
""")
g.fire("AUCTION_HOUSE_SHOW"); g.advance(1)
tab = g.AuctionSageAHTab_shop
assert tab and g.AuctionSageAHTab_sell and g.AuctionSageAHTab_auctions, "three tabs"
tab.Click(tab); g.advance(0)
win = g.AuctionSageHost
assert win.shown and tab.selected and not g.AuctionHouseFrame.Tabs[1].selected, "our tab shows over Blizzard's view"
assert g.AuctionHouseFrame.mode is None, "never changes Blizzard's view (that taints it)"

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
assert g.label(win, "^73 for 77600"), "cost shown before buying"
buy = g.button(win, "Buy 73"); buy.Click(buy)
g.advance(0)
c = g.AuctionSageConfirm
assert c.shown and g.label(c, "Buy 73 × Copper Ore") and g.label(c, "^77600$"), "confirm shows the total"
log = calls(); assert log[-1] == "start 2770 73" and not any(x.startswith("confirm") for x in log), log
g.button(c, "Buy").Click(g.button(c, "Buy")); g.advance(1)
log = calls()
assert log[0] == "confirm 2770 73" and not c.shown, log
assert g.label(win, "Bought 73 Copper Ore for 77600"), "says what it bought"
assert "done" in g.row(win, "Copper Ore").cells[3].text, "list shows it bought"

# 5. Then it moves on to Linen Cloth by itself, with 20 filled in.
assert g.label(win, "^20 for 10000"), "next item on the list is ready to buy"
g.priceBump = 2500
buy = g.button(win, "Buy 20"); buy.Click(buy); g.advance(0)
assert g.label(c, "2500 more than when you searched"), "warns when the price went up"
g.button(c, "Cancel").Click(g.button(c, "Cancel")); g.advance(1)
assert "cancel" in calls() and not c.shown, "cancel tells the server"
g.priceBump = 0
g.money = 5000
buy = g.button(win, "Buy 20"); buy.Click(buy); g.advance(0)
ok = g.find(c, lambda w: w.text == "Buy" and w.scripts.OnClick)
assert ok.enabled is False and g.label(c, "You only have 5000"), "can't confirm without the gold"
ok.Click(ok); g.advance(1)
assert not any(x.startswith("confirm") for x in calls()), "nothing bought without the gold"
c.Hide(c); g.money = 1000000; calls()
print("lists: Profession Sage's list priced by item ID, bought with a confirmed total, moved to the next item")

def nav_box(): return L.eval("function(b) return b.parent.parent end")(g.find(win, lambda w: w.text == "Find in Buy tab"))
assert nav_box().shown, "picking an item opened the buy box"
# Its X closes it, and the list gets the room.
g.button(win, "Browse").Click(g.button(win, "Browse"))
closer = g.find(nav_box(), lambda w: bool(w.scripts.OnClick and w.scripts.OnEnter and not w.text))
closer.scripts.OnClick(closer)

# 6. Searching with filters, and a deal from your own scan's market value.
g.AuctionSageDB.scans["us:111"] = L.eval('{ t = 0, items = "2770,1000,2000,500;2772,4000,4000,30;9999,1000,1000,2;6256,500,500,2;11083,1000,1000,50;11082,3000,3000,20;11084,8000,8000,5;" }')
g.AuctionSageLib.ForgetCache("us:111")
assert not nav_box().shown, "no buy box until you pick something"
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
assert g.label(win, "Cheapest: 1 for 500"), "cheapest auction shown"
calls()
buy = g.button(win, "Buy"); buy.Click(buy); g.advance(0)
assert g.label(c, "^500$"), "item confirm shows its buyout"
g.button(c, "Buy").Click(g.button(c, "Buy")); g.advance(6)
log = calls()
assert log[0] == "bid 1 500", log
assert g.label(win, "Bought 1 Fishing Pole for 500"), "buyout confirmed by the auction being gone"
assert g.label(win, "Cheapest: 1 for 900"), "next cheapest shown"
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
iron.Click(iron); g.advance(1)
assert g.label(win, "No profit left") and seen.gone and g.row(win, "Iron Ore").amounts[4] is None, "no old profit beside a live price"
assert g.row(win, "Iron Ore").cells[4].text.find("gone") > 0
seen.worth = 5000
iron.Click(iron); g.advance(1)
assert not seen.gone and seen.profit == 1000 and g.label(win, "Profit if sold to a vendor"), "profit back when it's cheap again"
print("vendor profit: found from the scan, quantity is everything under the vendor price")

# 9. Disenchant: level 22 green bracers (armor). From the table: 75% 1.5 Soul Dust,
# 20% 1.5 Greater Astral Essence, 5% one Large Glimmering Shard.
value = 0.75 * 1.5 * 1000 + 0.20 * 1.5 * 3000 + 0.05 * 8000
assert ns.Disenchant.Value(9999)[0] == int(value), (ns.Disenchant.Value(9999)[0], value)
assert ns.Disenchant.Yield(2, 22, 2)[1][2] == 0.20, "weapons give mostly essences"
assert ns.Disenchant.Yield(3, 22, 4)[1][1] == 11084 and ns.Disenchant.Yield(4, 55, 4)[1][1] == 20725, "rare: shard; high epic: crystal"
assert ns.Disenchant.Yield(2, 22, 7) is None, "only weapons and armor"
g.button(win, "Disenchant").Click(g.button(win, "Disenchant"))
g.button(win, "Find").Click(g.button(win, "Find")); g.advance(10)
bracers = g.row(win, "Bracers of Testing")
assert bracers and bracers.amounts[3] == int(value), [x.text for x in bracers.cells.values()]
bracers.Click(bracers); g.advance(1)
assert g.find(win, lambda w: w.text == "1" and w.scripts.OnEnterPressed), "only the auction under its disenchant value"
assert g.label(win, "Profit if disenchanted: .*%d" % (int(value) - 1000)), g.label(win, "Profit")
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
assert not g.row(win, "Bracers of Testing") and g.label(win, "1 hidden by filters"), "rarity hides it"
click(g.button(win, "Clear filters"))
assert g.row(win, "Bracers of Testing"), "and back"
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
footer = g.AuctionSageFooter
assert L.eval("AuctionSageFooter.parent == AuctionSageHost")
box = g.find(footer, L.eval("function(w) return w.text == nil and w.scripts.OnClick and w.GetChecked end"))
assert len(list(footer.children.values())) >= 2, "Share's box isn't in the Sage tabs"
# A scan says what it's doing in a panel beside the window.
L.execute("""
  seenSteps, savedReplicate = {}, C_AuctionHouse.ReplicateItems
  local A = C_AuctionHouse
  local oldNum, oldInfo, oldLast, oldScan = A.GetNumReplicateItems, A.GetReplicateItemInfo, AuctionSageDB.lastScan, AuctionSageDB.scans["us:111"]
  A.ReplicateItems = function() C_Timer.After(3, function() fire("REPLICATE_ITEM_LIST_UPDATE") end) end
  A.GetNumReplicateItems = function() return 1200 end
  A.GetReplicateItemInfo = function(n) return "", 1, 1, 1, 1, 1, "", 1, 1, 100, 1, "", "", "", "", 0, 2770 + n % 600 end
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
g.advance(2)
assert ("2 of 3: Reading auctions", "500 of 1200") in steps and ("3 of 3: Working out prices", "600 of 600 items") in steps, steps
assert "600 items priced" in sp.detail.text and "1200 auctions, took" in sp.detail.text, sp.detail.text
g.advance(12)
assert not sp.shown, "gone a little after it's done"
g.restoreScan()
print("scan button, scan progress, Share scans in the tabs: ok")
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
assert g.AuctionSageDB.facts[7777].sell == 900, "kept for next time"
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
    GetContainerNumSlots = function(b) return b == 0 and 6 or 0 end,
    GetContainerItemInfo = function(b, s)
      local i = bags[b] and bags[b][s]
      if i then i.iconFileID = 134; i.quality = i.quality or 1 end
      return i
    end,
  }
  ItemLocation = { CreateFromBagAndSlot = function(_, b, s) return { bag = b, slot = s } end }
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
iron = g.row(win, "Iron Ore")
assert iron and iron.cells[2].text == "25", "both stacks in one row"
assert g.row(win, "Fishing Pole") and not g.row(win, "Broken Junk") and not g.row(win, "Soulbound Ring"), "no gray, no bound"
gray_box = g.find(win, lambda w: w.label and w.label.text == "Gray items")
gray_box.SetChecked(gray_box, True); gray_box.Click(gray_box); g.advance(1)
assert g.row(win, "Broken Junk"), "gray items when you ask"
iron = g.row(win, "Iron Ore")
iron.Click(iron); g.advance(1)
price_box = g.find(win, lambda w: w.boxes and w.IsVisible(w))
assert price_box and price_box.GetCopper(price_box) == 3999 and [price_box.boxes[i].text for i in (1, 2, 3)] == ["", "39", "99"], "a copper under the cheapest Iron Ore (40s)"
assert g.find(win, lambda w: w.text == "25" and w.scripts.OnTextChanged and w.IsVisible(w)), "all of it"
assert g.label(win, "A vendor pays more"), "warns that a vendor pays 50s"
post = g.button(win, "Post")
post.Click(post); g.advance(0)
ask = g.AuctionSageAsk
assert ask.shown and "vendor pays" in ask.text.text and not [c for c in calls() if c.startswith("post")], "asks before posting under vendor price"
g.button(ask, "Post anyway").Click(g.button(ask, "Post anyway")); g.advance(1)
assert "post commodity 1 2 25 3999" in calls(), "posted 25 for 24 hours at 39s 99c each"
assert g.label(win, "Posted 25 Iron Ore"), g.label(win, "Post")
pole = g.row(win, "Fishing Pole")
pole.Click(pole); g.advance(1)
post = g.button(win, "Post"); post.Click(post); g.advance(1)
assert "post item 3 2 1 nil 899" in calls(), "an item: buyout only, under the 9s one left (the 5s one was bought above)"
def vendor_green(name): return any("40ff40" in (x.text or "") for x in g.row(win, name).coins[4].values())
assert vendor_green("Iron Ore") and not vendor_green("Fishing Pole"), "marks what a vendor pays more for"
# Blocking keeps an item off the list, and Post won't take it.
def right(w): w.scripts.OnClick(w, "RightButton")
right(g.row(win, "Iron Ore")); g.advance(1)
assert not g.row(win, "Iron Ore") and g.row(win, "Fishing Pole") and g.label(win, "is blocked")
g.fire("BAG_UPDATE_DELAYED"); g.advance(1)
assert not g.row(win, "Iron Ore"), "still blocked when bags change"
show_box = g.find(win, lambda w: bool(w.label and w.label.text == "Blocked items (1)"))
show_box.SetChecked(show_box, True); show_box.Click(show_box); g.advance(1)
iron = g.find(win, lambda w: bool(w.cells and w.item and w.item.itemID == 2772 and w.IsVisible(w)))
assert "(blocked)" in iron.cells[1].text
iron.scripts.OnClick(iron, "LeftButton"); g.advance(1)
assert g.button(win, "Post") is None and g.label(win, "You blocked this item"), "can't be posted"
ub = g.button(win, "Unblock item"); ub.Click(ub); g.advance(1)
assert g.row(win, "Iron Ore") and g.button(win, "Block item"), "and back"
show_box.SetChecked(show_box, False); show_box.Click(show_box); g.advance(1); calls()
print("sell: blocking, bags grouped and priced, live undercut, warns under vendor price, posts")

# 17. Sage Auctions: yours, which are undercut, and cancelling.
L.execute("""
  local function keyOf(id) return { itemID = id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 } end
  owned = {
    { auctionID = 11, itemKey = keyOf(2772), quantity = 10, buyoutAmount = 4500, timeLeftSeconds = 7200, status = 0 },
    { auctionID = 12, itemKey = keyOf(6256), quantity = 1, buyoutAmount = 400, timeLeft = 2, status = 0 },
    { auctionID = 13, itemKey = keyOf(2589), quantity = 5, buyoutAmount = 300, status = 1 },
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
assert g.row(win, "Iron Ore") and g.row(win, "Fishing Pole") and g.row(win, "Linen Cloth"), "all three"
assert g.row(win, "Linen Cloth").amounts[2] == 60, "a sold stack's price is for all of it: 300 for 5"
assert g.row(win, "Iron Ore (10)").amounts[2] == 4500, "one still up gives the price of one"
head = g.label(win, "^3 auctions").text
assert "1 sold for 285" in head and "43130 if the rest sell" in head, head
tip = g.find(win, lambda w: bool(w.scripts.OnEnter and w.text and "before Blizzard's 5% cut" in w.text))
assert tip and "Sold for 300 before" in tip.text and "45400 before the cut" in tip.text
tip.scripts.OnEnter(tip)
assert g.row(win, "Iron Ore (10)").cells[4].text == "2h" and g.row(win, "Linen Cloth").cells[5].text == "Sold"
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
r = g.row(win, "Linen Cloth"); r.scripts.OnClick(r, "LeftButton"); g.advance(1)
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
st = g.button(win, "Settings"); st.Click(st); g.advance(0)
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
db.autoScan, db.autoScanMinutes, db.lastScan = True, 30, -100000  # the 15 minute wait is long over
db.scans["us:111"].t = g.now - 10 * 60
calls(); reopen()
assert "replicate" not in calls(), "scanned 10 minutes ago: not again"
db.scans["us:111"].t = g.now - 31 * 60
reopen(); assert "replicate" in calls(), "31 minutes ago: scans"
L.execute("AuctionSageDB.lastScan = -100000; AuctionSageDB.scans[\"us:111\"].t = now - 31 * 60")
db.autoScan = False; db.scans["us:111"].t = 0
reopen(); assert "replicate" not in calls(), "off: never"
st = g.button(win, "Settings"); st.Click(st); g.advance(0)
mins = g.find(win, lambda w: w.scripts.OnEditFocusLost and w.IsVisible(w))
mins.SetText(mins, "5"); mins.scripts.OnEditFocusLost(mins)
assert db.autoScanMinutes == 15 and mins.text == "15", "Blizzard's 15 minutes is the least"
print("autoscan: on open, not within the time you set, never under 15 minutes")
print("ALL PASSED")
