local _, ns = ...
local L = ns.L

-- Minimap button without libraries: drag it around the minimap edge,
-- the angle is saved in AHDEALS_CONFIG.minimap.
local ICON = "Interface\\Icons\\INV_Misc_Coin_02"
local button

local function UpdatePosition()
  local angle = math.rad(AHDEALS_CONFIG.minimap.angle)
  local radius = (Minimap:GetWidth() / 2) + 5
  button:ClearAllPoints()
  button:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * radius, math.sin(angle) * radius)
end

local function OnDragUpdate()
  local mx, my = Minimap:GetCenter()
  local cx, cy = GetCursorPosition()
  local scale = Minimap:GetEffectiveScale()
  cx, cy = cx / scale, cy / scale
  AHDEALS_CONFIG.minimap.angle = math.deg(math.atan2(cy - my, cx - mx)) % 360
  UpdatePosition()
end

function ns.CreateMinimapButton()
  if button then
    return
  end
  button = CreateFrame("Button", "AHDealsMinimapButton", Minimap)
  button:SetSize(31, 31)
  button:SetFrameStrata("MEDIUM")
  button:SetFrameLevel(8)
  button:RegisterForClicks("LeftButtonUp")
  button:RegisterForDrag("LeftButton")
  button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

  local background = button:CreateTexture(nil, "BACKGROUND")
  background:SetSize(20, 20)
  background:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
  background:SetPoint("TOPLEFT", 7, -5)

  local icon = button:CreateTexture(nil, "ARTWORK")
  icon:SetSize(17, 17)
  icon:SetTexture(ICON)
  icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  icon:SetPoint("TOPLEFT", 7, -6)

  local border = button:CreateTexture(nil, "OVERLAY")
  border:SetSize(53, 53)
  border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
  border:SetPoint("TOPLEFT")

  button:SetScript("OnClick", function()
    ns.ToggleUI()
  end)
  button:SetScript("OnDragStart", function(self)
    self:SetScript("OnUpdate", OnDragUpdate)
  end)
  button:SetScript("OnDragStop", function(self)
    self:SetScript("OnUpdate", nil)
  end)
  button:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:AddLine(L.TITLE)
    GameTooltip:AddLine(L.MINIMAP_HINT, 0.8, 0.8, 0.8)
    GameTooltip:Show()
  end)
  button:SetScript("OnLeave", function() GameTooltip:Hide() end)

  UpdatePosition()
  button:SetShown(not AHDEALS_CONFIG.minimap.hide)
end

function ns.ToggleMinimapButton()
  AHDEALS_CONFIG.minimap.hide = not AHDEALS_CONFIG.minimap.hide
  button:SetShown(not AHDEALS_CONFIG.minimap.hide)
  ns.Print(L.TOGGLE:format(L.MINIMAP_BUTTON, AHDEALS_CONFIG.minimap.hide and L.OFF or L.ON))
end
