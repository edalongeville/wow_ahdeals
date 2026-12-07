local _, ns = ...
local L = ns.L

local ROW_HEIGHT = 20
local VISIBLE_ROWS = 16
local WIDTH = 620

-- x offset and width of each column
local COLUMNS = {
  { key = "item", x = 8, w = 230, header = "COL_ITEM" },
  { key = "kind", x = 240, w = 70, header = "COL_TYPE" },
  { key = "qty", x = 312, w = 40, header = "COL_QTY", right = true },
  { key = "price", x = 356, w = 80, header = "COL_PRICE", right = true },
  { key = "value", x = 440, w = 80, header = "COL_VALUE", right = true },
  { key = "profit", x = 524, w = 80, header = "COL_PROFIT", right = true },
}

local frame, scroll, rows, emptyText

local function Money(copper)
  return GetMoneyString(math.floor(copper + 0.5), true)
end

local function OnRowClick(row)
  local deal = row.deal
  if not deal then
    return
  end
  if IsModifiedClick("CHATLINK") then
    if deal.link:find("^|c") then
      ChatEdit_InsertLink(deal.link)
    end
  else
    ns.SearchDeals({ deal })
  end
end

local function OnRowEnter(row)
  if not row.deal then
    return
  end
  GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
  GameTooltip:SetHyperlink(row.deal.link)
  GameTooltip:AddLine(" ")
  if row.deal.partial then
    GameTooltip:AddLine(L.PARTIAL_HINT, 1, 0.82, 0, true)
  end
  GameTooltip:AddLine(L.ROW_HINT, 0.6, 0.6, 0.6)
  GameTooltip:Show()
end

local function CreateRow(parent, index)
  local row = CreateFrame("Button", nil, parent)
  row:SetSize(WIDTH - 40, ROW_HEIGHT)
  row:SetPoint("TOPLEFT", 0, -(index - 1) * ROW_HEIGHT)
  row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
  row:RegisterForClicks("LeftButtonUp")
  row:SetScript("OnClick", OnRowClick)
  row:SetScript("OnEnter", OnRowEnter)
  row:SetScript("OnLeave", function() GameTooltip:Hide() end)

  row.icon = row:CreateTexture(nil, "ARTWORK")
  row.icon:SetSize(ROW_HEIGHT - 4, ROW_HEIGHT - 4)
  row.icon:SetPoint("LEFT", COLUMNS[1].x, 0)

  row.cells = {}
  for i, col in ipairs(COLUMNS) do
    local fs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    local x, w = col.x, col.w
    if i == 1 then
      x, w = x + ROW_HEIGHT, w - ROW_HEIGHT
    end
    fs:SetPoint("LEFT", x, 0)
    fs:SetWidth(w)
    fs:SetJustifyH(col.right and "RIGHT" or "LEFT")
    fs:SetWordWrap(false)
    row.cells[col.key] = fs
  end
  return row
end

local function Update()
  if not frame then
    return
  end
  local deals = ns.deals
  local offset = FauxScrollFrame_GetOffset(scroll)

  for i = 1, VISIBLE_ROWS do
    local row = rows[i]
    local deal = deals[i + offset]
    row.deal = deal
    if deal then
      row.icon:SetTexture(deal.texture)
      row.cells.item:SetText(deal.display)
      row.cells.kind:SetText(deal.kind == "vendor" and L.VENDOR or L.DISENCHANT)
      row.cells.qty:SetText(deal.partial and (deal.count .. "+") or deal.count)
      row.cells.price:SetText(Money(deal.unitPrice))
      row.cells.value:SetText(Money(deal.threshold))
      row.cells.profit:SetText(Money(deal.profit))
      row:Show()
    else
      row:Hide()
    end
  end

  FauxScrollFrame_Update(scroll, #deals, VISIBLE_ROWS, ROW_HEIGHT)
  emptyText:SetShown(#deals == 0)
end

local function Build()
  frame = CreateFrame("Frame", "AHDealsFrame", UIParent, "BasicFrameTemplateWithInset")
  frame:SetSize(WIDTH, VISIBLE_ROWS * ROW_HEIGHT + 100)
  frame:SetPoint("CENTER")
  frame:SetFrameStrata("HIGH")
  frame:SetMovable(true)
  frame:EnableMouse(true)
  frame:RegisterForDrag("LeftButton")
  frame:SetScript("OnDragStart", frame.StartMoving)
  frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
  frame:Hide()
  tinsert(UISpecialFrames, "AHDealsFrame") -- close with Escape

  frame.TitleText:SetText(L.TITLE)

  for _, col in ipairs(COLUMNS) do
    local h = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    h:SetPoint("TOPLEFT", 12 + col.x, -32)
    h:SetWidth(col.w)
    h:SetJustifyH(col.right and "RIGHT" or "LEFT")
    h:SetText(L[col.header])
  end

  local list = CreateFrame("Frame", nil, frame)
  list:SetPoint("TOPLEFT", 12, -50)
  list:SetSize(WIDTH - 40, VISIBLE_ROWS * ROW_HEIGHT)

  scroll = CreateFrame("ScrollFrame", "AHDealsScroll", frame, "FauxScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", list, "TOPLEFT")
  scroll:SetPoint("BOTTOMRIGHT", list, "BOTTOMRIGHT", 0, 0)
  scroll:SetScript("OnVerticalScroll", function(self, delta)
    FauxScrollFrame_OnVerticalScroll(self, delta, ROW_HEIGHT, Update)
  end)

  rows = {}
  for i = 1, VISIBLE_ROWS do
    rows[i] = CreateRow(list, i)
  end

  emptyText = frame:CreateFontString(nil, "OVERLAY", "GameFontDisable")
  emptyText:SetPoint("CENTER", list)
  emptyText:SetText(L.EMPTY)

  local button = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
  button:SetSize(220, 24)
  button:SetPoint("BOTTOM", 0, 14)
  button:SetText(L.SEARCH_ALL)
  button:SetScript("OnClick", function()
    ns.SearchDeals(ns.deals)
  end)
end

function ns.RefreshUI()
  Update()
end

function ns.ShowUI()
  if not frame then
    Build()
  end
  frame:Show()
  Update()
end

function ns.ToggleUI()
  if frame and frame:IsShown() then
    frame:Hide()
  else
    ns.ShowUI()
  end
end
