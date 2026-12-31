-- The minimap button. Can be turned off in the settings.
local _, ns = ...
local AS = AuctionSageLib

local START_ANGLE = 215
local button

local function place()
  local angle = math.rad(ns.db.minimapAngle or START_ANGLE)
  button:ClearAllPoints()
  button:SetPoint("CENTER", Minimap, "CENTER",
    math.cos(angle) * (Minimap:GetWidth() / 2 + 5), math.sin(angle) * (Minimap:GetHeight() / 2 + 5))
end

local function followCursor()
  local centerX, centerY = Minimap:GetCenter()
  local scale = Minimap:GetEffectiveScale()
  local x, y = GetCursorPosition()
  ns.db.minimapAngle = math.deg(math.atan2(y / scale - centerY, x / scale - centerX)) % 360
  place()
end

-- Left-click: our tabs at the auction house; elsewhere the Ledger, if you
-- have it, or the item lookup. With Shift always the lookup.
local function leftClick()
  if IsShiftKeyDown and IsShiftKeyDown() then return ns.ToggleLookup() end
  if ns.isOpen then return ns.ToggleTabs() end
  if AuctionSageLedger_Toggle then return AuctionSageLedger_Toggle() end
  ns.ToggleLookup()
end

local function tooltip(self)
  GameTooltip:SetOwner(self, "ANCHOR_LEFT")
  GameTooltip:SetText("Auction Sage")
  local key = AS.HomeKey()
  local scan = key and ns.db.scans[key]
  GameTooltip:AddDoubleLine("Last scan", scan and AS.Ago(scan.t) or "never", 1, 0.82, 0, 1, 1, 1)
  local left = ns.isOpen and "to open or leave Sage Buy" or AuctionSageLedger_Toggle and "for the Ledger" or "to look up an item"
  GameTooltip:AddLine("|cffffff00Left-click|r " .. left, 0.8, 0.8, 0.8)
  if ns.isOpen or AuctionSageLedger_Toggle then
    GameTooltip:AddLine("|cffffff00Shift-click|r to look up an item", 0.8, 0.8, 0.8)
  end
  GameTooltip:AddLine("|cffffff00Right-click|r for settings", 0.8, 0.8, 0.8)
  GameTooltip:AddLine("|cffffff00Drag|r to move this button", 0.8, 0.8, 0.8)
  GameTooltip:Show()
end

local function create()
  button = CreateFrame("Button", "AuctionSageMinimapButton", Minimap)
  button:SetSize(31, 31)
  button:SetFrameStrata("MEDIUM")
  button:SetFrameLevel(8)
  button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  button:RegisterForDrag("LeftButton")
  button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

  local background = button:CreateTexture(nil, "BACKGROUND")
  background:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
  background:SetSize(20, 20)
  background:SetPoint("TOPLEFT", 7, -5)
  local icon = button:CreateTexture(nil, "ARTWORK")
  icon:SetTexture("Interface\\Icons\\INV_Misc_Coin_01")
  icon:SetSize(17, 17)
  icon:SetPoint("TOPLEFT", 7, -6)
  local border = button:CreateTexture(nil, "OVERLAY")
  border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
  border:SetSize(53, 53)
  border:SetPoint("TOPLEFT")

  button:SetScript("OnClick", function(_, which)
    if which == "RightButton" then ns.OpenSettings() else leftClick() end
  end)
  button:SetScript("OnDragStart", function(self)
    self:SetScript("OnUpdate", followCursor)
    GameTooltip:Hide()
  end)
  button:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
  button:SetScript("OnEnter", tooltip)
  button:SetScript("OnLeave", function() GameTooltip:Hide() end)
  place()
end

function ns.ShowMinimapButton(on)
  ns.db.minimap = on
  if on and not button then create() end
  if button then button:SetShown(on) end
end

ns.On("Loaded", function(db) ns.ShowMinimapButton(db.minimap ~= false) end)
