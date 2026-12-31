-- The "Scan prices" button and the settings cog in the auction house's title bar.
-- Profession Sage, Farming Sage and Bobber Buddy share a scanner (LibAHPrices)
-- with a button in the same place. On Automatic they use Auction Sage's prices
-- and don't ask for that button.
local _, ns = ...
local AS = AuctionSageLib

local button, cog, ticker
local note -- the last thing the scan said, for the percentage

local function lastScanText()
  local key = AS.HomeKey()
  local mine = key and ns.db.scans[key]
  return mine and AS.Ago(mine.t) or "never"
end

local function refresh()
  if not button then return end
  local state, left = ns.ScanState(), ns.CooldownLeft()
  if state ~= "idle" then
    local percent = note and note:match("^Reading (%d+%%)")
    button:SetText(percent and ("Scanning " .. percent) or "Scanning...")
  elseif left > 0 then
    button:SetText(("Scan in %d:%02d"):format(left / 60, left % 60))
  else
    button:SetText("Scan prices")
  end
  button:SetEnabled(state == "idle" and left == 0)
end

-- The shared scanner only shows its button when one of its addons is set to
-- the built-in scanner. Then it's wanted: move it beside ours, not under it.
local function moveLibButton()
  local lib = _G.LibAHPrices
  local other = lib and lib.button
  if not other or other == button then return end
  other:ClearAllPoints()
  other:SetPoint("RIGHT", cog, "LEFT", -4, 0)
end

-- A small panel off the window's right side: what the scan is doing, and
-- for a few seconds after, how it went.
local SHOW_RESULT = 10
local progress

local function commas(n) return BreakUpLargeNumbers and BreakUpLargeNumbers(n) or tostring(n) end
local function took(s) return s < 60 and ("%ds"):format(s) or ("%dm %ds"):format(math.floor(s / 60), s % 60) end

local function buildProgress()
  local W = ns.W
  local p = CreateFrame("Frame", "AuctionSageScanProgress", AuctionHouseFrame, "BackdropTemplate")
  p:SetSize(210, 84)
  p:SetPoint("TOPLEFT", AuctionHouseFrame, "TOPRIGHT", 4, 0)
  p:SetClampedToScreen(true)
  p:SetFrameLevel((AuctionHouseFrame:GetFrameLevel() or 1) + 530)
  W.Skin(p)
  p.title = W.Label(p, "", "GameFontNormal")
  p.title:SetPoint("TOPLEFT", 12, -11)
  p.detail = W.Label(p, "")
  p.detail:SetPoint("TOPLEFT", 12, -30)
  p.detail:SetWidth(186)
  p.bar = CreateFrame("StatusBar", nil, p)
  p.bar:SetPoint("BOTTOMLEFT", 12, 12)
  p.bar:SetSize(186, 12)
  p.bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
  p.bar:SetStatusBarColor(0.85, 0.56, 0.29)
  p.bar:SetMinMaxValues(0, 1)
  local back = p.bar:CreateTexture(nil, "BACKGROUND")
  back:SetAllPoints()
  back:SetColorTexture(0, 0, 0, 0.6)
  p:Hide()
  return p
end

local function showProgress()
  local s = ns.scanInfo
  if not s or (s.ended and GetTime() - s.ended > SHOW_RESULT) then
    if progress then progress:Hide() end
    return
  end
  progress = progress or buildProgress()
  local title, detail, share
  if s.step == "waiting" then
    title = "1 of 3: Waiting for the server"
    detail = ("Asked for every auction %s ago. It usually answers within half a minute."):format(took(math.floor(GetTime() - s.began)))
  elseif s.step == "receiving" then
    title = "1 of 3: Receiving auctions"
    detail = ("%s so far. This takes about a minute."):format(commas(s.done))
  elseif s.step == "reading" then
    title, share = "2 of 3: Reading auctions", s.done / s.total
    detail = ("%s of %s"):format(commas(s.done), commas(s.total))
  elseif s.step == "pricing" then
    title, share = "3 of 3: Working out prices", s.done / s.total
    detail = ("%s of %s items"):format(commas(s.done), commas(s.total))
  else
    title = "Scan ended"
    detail = s.result .. (s.auctions and ("\nTook %s"):format(took(math.floor(s.ended - s.began))) or "")
  end
  progress.title:SetText(title)
  progress.detail:SetText(detail)
  progress.bar:SetShown(share ~= nil)
  progress.bar:SetValue(share or 0)
  progress:Show()
end
ns.On("ScanProgress", showProgress)

local function showTip(self)
  GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
  GameTooltip:SetText("Last scan: " .. lastScanText(), 1, 1, 1)
  GameTooltip:Show()
end

local function build()
  button = CreateFrame("Button", "AuctionSageScanButton", AuctionHouseFrame, "UIPanelButtonTemplate")
  button:SetSize(120, 20)
  button:SetPoint("TOPRIGHT", AuctionHouseFrame, "TOPRIGHT", -28, -1)
  button:SetFrameLevel((AuctionHouseFrame:GetFrameLevel() or 1) + 520) -- above the title bar
  if button.SetMotionScriptsWhileDisabled then
    button:SetMotionScriptsWhileDisabled(true) -- the tooltip still shows while waiting
  end
  button:SetScript("OnClick", ns.StartScan)
  button:SetScript("OnEnter", showTip)
  button:SetScript("OnLeave", GameTooltip_Hide)

  cog = CreateFrame("Button", "AuctionSageSettingsButton", AuctionHouseFrame)
  cog:SetSize(18, 18)
  cog:SetPoint("RIGHT", button, "LEFT", -5, 0)
  cog:SetFrameLevel((AuctionHouseFrame:GetFrameLevel() or 1) + 520)
  for _, layer in ipairs({ "ARTWORK", "HIGHLIGHT" }) do
    local t = cog:CreateTexture(nil, layer)
    t:SetAllPoints()
    if not ns.W.Atlas(t, "QuestLog-icon-setting") then t:SetTexture("Interface\\Buttons\\UI-OptionsButton") end
    if layer == "HIGHLIGHT" then t:SetBlendMode("ADD") end
  end
  cog:SetScript("OnClick", ns.ToggleSettings)
  ns.W.Tip(cog, "Auction Sage settings")
end

ns.On("Open", function()
  if not AuctionHouseFrame then return end
  if not button then build() end
  if ns.ScanState() == "idle" then ns.scanInfo = nil end
  showProgress()
  moveLibButton()
  C_Timer.After(0.1, moveLibButton) -- the shared scanner makes its button a moment after opening
  refresh()
  -- Counts down to the next scan.
  ticker = ticker or C_Timer.NewTicker(1, function() if button:IsVisible() then refresh(); showProgress() end end)
end)

ns.On("Closed", function()
  if ticker then ticker:Cancel() end
  ticker = nil
end)

ns.On("ScanStatus", function(text)
  note = text
  if button then
    refresh()
    showProgress()
    if GameTooltip:IsOwned(button) then showTip(button) end
  end
  -- Progress shows on the button; how a scan ended goes to chat too.
  if ns.ScanState() == "idle" then AS.Print(text) end
end)
