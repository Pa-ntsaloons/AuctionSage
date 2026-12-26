-- Settings, shown in the auction house like a tab (the Settings button at the
-- bottom left of Auction Sage's tabs, or /asage settings).
local _, ns = ...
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

local view

local function refresh()
  if not view then return end
  for _, r in ipairs(view.radios) do r:SetChecked(r.value == ns.db.firstTab) end
  view.auto:SetChecked(ns.db.autoScan)
  if not view.minutes:HasFocus() then view.minutes:SetText(tostring(ns.AutoScanMinutes())) end
  local on = ns.db.autoScan
  view.minutes:SetEnabled(on)
  view.minutesLabel:SetTextColor(on and 1 or 0.5, on and 1 or 0.5, on and 1 or 0.5)
  view.after:SetTextColor(on and 1 or 0.5, on and 1 or 0.5, on and 1 or 0.5)
end

local function saveMinutes()
  local n = W.Number(view.minutes)
  if n then ns.db.autoScanMinutes = math.max(MIN_GAP, n) end
  view.minutes:SetText(tostring(ns.AutoScanMinutes()))
end

ns.AddPanel("settings", function(page)
  ns.Layout(page, false)
  local p = page.list
  view = p
  local w = p.inner.width - 40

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
  local why = W.Label(p, "Blizzard's own Sell and Auctions tabs can't be picked here: an addon that "
    .. "switches Blizzard's tabs stops you using items from your bags until you /reload.")
  why:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, -6)
  why:SetWidth(w)
  why:SetTextColor(0.6, 0.6, 0.6)

  local scanHead = W.Label(p, "Scanning", "GameFontNormal")
  scanHead:SetPoint("TOPLEFT", why, "BOTTOMLEFT", -4, -24)

  p.auto = W.Check(p, "Scan prices when the auction house opens", function(on)
    ns.db.autoScan = on
    refresh()
  end)
  p.auto:SetPoint("TOPLEFT", scanHead, "BOTTOMLEFT", 4, -6)

  p.minutesLabel = W.Label(p, "but not if this auction house was scanned in the last")
  p.minutesLabel:SetPoint("TOPLEFT", p.auto, "BOTTOMLEFT", 26, -8)
  p.minutes = W.Edit(p, 40, saveMinutes)
  p.minutes:SetNumeric(true)
  p.minutes:SetMaxLetters(4)
  p.minutes:SetPoint("LEFT", p.minutesLabel, "RIGHT", 10, 0)
  p.minutes:SetScript("OnEditFocusLost", saveMinutes)
  p.after = W.Label(p, "minutes")
  p.after:SetPoint("LEFT", p.minutes, "RIGHT", 6, 0)

  local note = W.Label(p, ("Blizzard allows one scan every %d minutes, so anything less counts as %d. "
    .. "A scan you started yourself counts too."):format(MIN_GAP, MIN_GAP))
  note:SetPoint("TOPLEFT", p.minutesLabel, "BOTTOMLEFT", 0, -10)
  note:SetWidth(w - 26)
  note:SetTextColor(0.6, 0.6, 0.6)

  p:SetScript("OnShow", refresh)
  refresh()
end)
