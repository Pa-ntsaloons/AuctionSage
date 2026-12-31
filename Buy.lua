-- Buying, always in two clicks: Buy asks the server for the exact price,
-- and nothing is spent until you confirm the total it shows.
-- Blizzard only allows a purchase from a click or key press.
local _, ns = ...

local B = {}
ns.Buy = B

local ITEM_WAIT = 4 -- seconds to wait before checking an item buyout went through
local TIMEOUT = 20
local pending

-- Fired: "BuyConfirm" (p) when the total is ready to show,
--        "BuyDone" (p, ok, message) when it's over, bought or not.
-- p: { kind, itemID, qty, unit, total, expected, auctionID, listed, stage }
local function finish(p, ok, msg)
  if pending == p then pending = nil end
  ns.Fire("BuyDone", p, ok, msg)
end

function B.Pending() return pending end

-- Commodities: the server picks the cheapest units and quotes a total.
function B.Commodity(itemID, qty, expected)
  if pending then return end
  local p = { kind = "commodity", itemID = itemID, qty = qty, expected = expected, stage = "price" }
  pending = p
  C_AuctionHouse.StartCommoditiesPurchase(itemID, qty)
  C_Timer.After(TIMEOUT, function()
    if pending == p and p.stage == "price" then
      C_AuctionHouse.CancelCommoditiesPurchase()
      finish(p, false, "The server didn't give a price. Nothing was spent.")
    end
  end)
end

ns.Listen("COMMODITY_PRICE_UPDATED", function(unit, total)
  local p = pending
  if not (p and p.kind == "commodity" and p.stage == "price") then return end
  p.stage, p.unit, p.total = "confirm", unit, total
  ns.Fire("BuyConfirm", p)
end)

ns.Listen("COMMODITY_PRICE_UNAVAILABLE", function()
  local p = pending
  if not (p and p.kind == "commodity" and p.stage == "price") then return end
  C_AuctionHouse.CancelCommoditiesPurchase()
  finish(p, false, "Those auctions just sold. Search again.")
end)

ns.Listen("COMMODITY_PURCHASE_SUCCEEDED", function()
  local p = pending
  if p and p.kind == "commodity" and p.stage == "buying" then finish(p, true) end
end)

ns.Listen("COMMODITY_PURCHASE_FAILED", function()
  local p = pending
  if p and p.kind == "commodity" and p.stage == "buying" then finish(p, false, "The purchase failed. Nothing was spent.") end
end)

-- Other items: one of them, at its buyout price. The listing may hold more.
function B.Item(itemID, row)
  if pending then return end
  pending = { kind = "item", itemID = itemID, qty = 1, unit = row.unit, total = row.unit,
    expected = row.unit, auctionID = row.auctionID, listed = row.qty, stage = "confirm" }
  ns.Fire("BuyConfirm", pending)
end

-- A bid on one auction. The money leaves your bags now, and comes back by mail
-- if someone bids more.
function B.Bid(itemID, row, amount)
  if pending then return end
  pending = { kind = "bid", itemID = itemID, qty = 1, unit = amount, total = amount,
    auctionID = row.auctionID, buyout = row.unit, stage = "confirm" }
  ns.Fire("BuyConfirm", pending)
end

ns.Listen("BID_ADDED", function(auctionID)
  local p = pending
  if p and p.kind == "bid" and p.stage == "buying" and p.auctionID == auctionID then finish(p, true) end
end)

-- Called from the confirm button.
function B.Confirm()
  local p = pending
  if not p or p.stage ~= "confirm" then return end
  if p.total > GetMoney() then return finish(p, false, "You don't have enough gold.") end
  p.stage = "buying"
  if p.kind == "commodity" then
    C_AuctionHouse.ConfirmCommoditiesPurchase(p.itemID, p.qty)
    C_Timer.After(TIMEOUT, function()
      if pending == p then finish(p, nil) end
    end)
  else
    C_AuctionHouse.PlaceBid(p.auctionID, p.total)
    -- No event says an item buyout worked, so the caller checks the
    -- auction is gone (ok = nil means "go and look").
    C_Timer.After(ITEM_WAIT, function()
      if pending == p then finish(p, nil) end
    end)
  end
end

ns.Listen("AUCTION_HOUSE_PURCHASE_COMPLETED", function(auctionID)
  local p = pending
  if p and p.kind == "item" and p.stage == "buying" and p.auctionID == auctionID then finish(p, true) end
end)

ns.Listen("AUCTION_HOUSE_SHOW_ERROR", function()
  local p = pending
  if not (p and p.stage == "buying") then return end
  if p.kind == "item" then finish(p, false, "The purchase failed. Nothing was spent.") end
  if p.kind == "bid" then finish(p, false, "The bid failed. Nothing was spent.") end
end)

-- Called when the confirm window closes without buying.
function B.Cancel()
  local p = pending
  if not p or p.stage == "buying" then return end
  if p.kind == "commodity" then C_AuctionHouse.CancelCommoditiesPurchase() end
  finish(p, false)
end

-- If the game won't let an addon buy, say so once and stop trying: the buy
-- box then searches in Blizzard's Buy tab instead.
local function blocked(addon, fn)
  if addon ~= "AuctionSage" then return end
  fn = tostring(fn or "")
  if not (fn:find("Purchase") or fn:find("PlaceBid")) then return end
  ns.db.buyBlocked = true
  local p = pending
  if p then
    pending = nil
    ns.Fire("BuyDone", p, false, "The game doesn't let addons buy. Use Find in Buy tab instead.")
  end
  ns.Fire("BuyBlocked")
end
ns.Listen("ADDON_ACTION_BLOCKED", blocked)
ns.Listen("ADDON_ACTION_FORBIDDEN", blocked)

ns.On("Closed", function()
  if pending then
    local p = pending
    pending = nil
    if p.kind == "commodity" and p.stage ~= "buying" then C_AuctionHouse.CancelCommoditiesPurchase() end
    ns.Fire("BuyDone", p, p.stage == "buying" and nil or false)
  end
end)
