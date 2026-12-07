local _, ns = ...
local L = ns.L

local ROW_HEIGHT = 20
local MONEY_WIDTH = 110
local MIN_WIDTH, MIN_HEIGHT = 680, 320
local DEFAULT_WIDTH, DEFAULT_HEIGHT = 840, 500
local INSET = 12
local SCROLLBAR = 26
local TOP = 104 -- title bar + two filter rows + column headers
local BOTTOM = 48 -- space under the list (button)
local GAP = 8

-- Columns: the item column takes the free width, the others have a fixed
-- width and are laid out from the right edge. sort = deal field to sort on.
local COLUMNS = {
  { key = "item", header = "COL_ITEM", sort = "name" },
  { key = "kind", header = "COL_TYPE", sort = "kind", w = 80 },
  { key = "qty", header = "COL_QTY", sort = "count", w = 44, right = true },
  { key = "price", header = "COL_PRICE", sort = "unitPrice", w = MONEY_WIDTH, right = true, hint = "COL_PRICE_HINT" },
  { key = "value", header = "COL_VALUE", sort = "threshold", w = MONEY_WIDTH, right = true, hint = "COL_VALUE_HINT" },
  { key = "profit", header = "COL_PROFIT", sort = "profit", w = MONEY_WIDTH, right = true, hint = "COL_PROFIT_HINT" },
  { key = "roi", header = "COL_ROI", sort = "roi", w = 56, right = true, hint = "COL_ROI_HINT" },
}

-- Range filters: config key -> deal field and bound.
local RANGES = {
  { key = "priceMin", field = "unitPrice", min = true },
  { key = "priceMax", field = "unitPrice" },
  { key = "profitMin", field = "profit", min = true },
  { key = "profitMax", field = "profit" },
}

local frame, scroll, list, emptyText, summaryText
local headers, rows = {}, {}
local view = {}

local function Money(copper)
  return GetMoneyString(math.floor(copper + 0.5), true)
end

-- Deals shown: type filter, price and profit ranges, then the chosen sort.
local function BuildView()
  local cfg = AHDEALS_CONFIG
  view = {}
  for _, deal in ipairs(ns.deals) do
    local show = (deal.kind == "vendor" and cfg.showVendor) or (deal.kind == "disenchant" and cfg.showDisenchant)
    if cfg.ignored[deal.itemID] or (deal.kind == "disenchant" and not ns.IsDisenchantable(deal.itemID)) then
      show = false
    end
    for _, range in ipairs(RANGES) do
      local bound = cfg[range.key]
      if show and bound then
        local value = deal[range.field]
        if (range.min and value < bound) or (not range.min and value > bound) then
          show = false
        end
      end
    end
    if show then
      table.insert(view, deal)
    end
  end
  local key, asc = cfg.sortKey, cfg.sortAsc
  table.sort(view, function(a, b)
    local x, y = a[key], b[key]
    if x == y then
      return a.profit > b.profit
    end
    if type(x) == "string" then
      x, y = x:lower(), y:lower()
    end
    if asc then
      return x < y
    end
    return x > y
  end)
end

-- x offset and width of each column for the current list width.
local function ColumnLayout(width)
  local layout = {}
  local right = width
  for i = #COLUMNS, 2, -1 do
    local col = COLUMNS[i]
    layout[i] = { x = right - col.w, w = col.w }
    right = right - col.w - GAP
  end
  layout[1] = { x = 4, w = math.max(60, right - 4) }
  return layout
end

local function OnRowClick(row, mouseButton)
  local deal = row.deal
  if not deal then
    return
  end
  if mouseButton == "RightButton" then
    if deal.itemID then
      AHDEALS_CONFIG.ignored[deal.itemID] = true
      ns.Print(L.IGNORED:format(deal.display))
      Update()
    end
  elseif IsModifiedClick("CHATLINK") then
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
  local deal = row.deal
  GameTooltip:SetHyperlink(deal.link)
  GameTooltip:AddLine(" ")
  GameTooltip:AddDoubleLine(L.COL_PRICE, Money(deal.unitPrice), 1, 0.82, 0, 1, 1, 1)
  if deal.kind == "disenchant" then
    GameTooltip:AddDoubleLine(L.DE_GROSS, Money(deal.grossValue), 1, 0.82, 0, 1, 1, 1)
    GameTooltip:AddDoubleLine(L.AH_CUT, "-" .. Money(deal.grossValue - deal.threshold), 1, 0.82, 0, 1, 1, 1)
  end
  GameTooltip:AddDoubleLine(L.COL_VALUE, Money(deal.threshold), 1, 0.82, 0, 1, 1, 1)
  GameTooltip:AddDoubleLine(L.PROFIT_PER_UNIT, Money(deal.threshold - deal.unitPrice), 1, 0.82, 0, 0.1, 1, 0.1)
  GameTooltip:AddDoubleLine("ROI", ("%d %%"):format(math.floor(deal.roi + 0.5)), 1, 0.82, 0, 0.1, 1, 0.1)
  GameTooltip:AddLine(" ")
  if deal.partial then
    GameTooltip:AddLine(L.PARTIAL_HINT, 1, 0.82, 0, true)
  end
  GameTooltip:AddLine(L.ROW_HINT, 0.6, 0.6, 0.6)
  GameTooltip:Show()
end

local function CreateRow(index)
  local row = CreateFrame("Button", nil, list)
  row:SetHeight(ROW_HEIGHT)
  row:SetPoint("TOPLEFT", 0, -(index - 1) * ROW_HEIGHT)
  row:SetPoint("RIGHT", list, "RIGHT")
  row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
  row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  row:SetScript("OnClick", OnRowClick)
  row:SetScript("OnEnter", OnRowEnter)
  row:SetScript("OnLeave", function() GameTooltip:Hide() end)

  row.icon = row:CreateTexture(nil, "ARTWORK")
  row.icon:SetSize(ROW_HEIGHT - 4, ROW_HEIGHT - 4)

  row.cells = {}
  for _, col in ipairs(COLUMNS) do
    local fs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetJustifyH(col.right and "RIGHT" or "LEFT")
    fs:SetWordWrap(false)
    row.cells[col.key] = fs
  end
  return row
end

local function LayoutRow(row, layout)
  row.icon:ClearAllPoints()
  row.icon:SetPoint("LEFT", layout[1].x, 0)
  for i, col in ipairs(COLUMNS) do
    local fs = row.cells[col.key]
    local x, w = layout[i].x, layout[i].w
    if i == 1 then
      x, w = x + ROW_HEIGHT, w - ROW_HEIGHT
    end
    fs:ClearAllPoints()
    fs:SetPoint("LEFT", x, 0)
    fs:SetWidth(w)
  end
end

local function VisibleRows()
  return math.max(1, math.floor(list:GetHeight() / ROW_HEIGHT))
end

local function UpdateHeaders()
  for i, col in ipairs(COLUMNS) do
    local text = L[col.header]
    if AHDEALS_CONFIG.sortKey == col.sort then
      text = text .. (AHDEALS_CONFIG.sortAsc and " ^" or " v")
    end
    headers[i].text:SetText(text)
  end
end

local function Update()
  if not frame or not frame:IsShown() then
    return
  end
  BuildView()
  UpdateHeaders()

  local visible = VisibleRows()
  local offset = FauxScrollFrame_GetOffset(scroll)
  if offset > math.max(0, #view - visible) then
    offset = 0
    FauxScrollFrame_SetOffset(scroll, 0)
    scroll:SetVerticalScroll(0)
  end
  local layout = ColumnLayout(list:GetWidth())

  for i = 1, math.max(visible, #rows) do
    local row = rows[i]
    if i <= visible then
      if not row then
        row = CreateRow(i)
        rows[i] = row
      end
      LayoutRow(row, layout)
      local deal = view[i + offset]
      row.deal = deal
      if deal then
        row.icon:SetTexture(deal.texture)
        row.cells.item:SetText(deal.display)
        row.cells.kind:SetText(deal.kind == "vendor" and L.VENDOR or L.DISENCHANT)
        row.cells.qty:SetText(deal.partial and (deal.count .. "+") or deal.count)
        row.cells.price:SetText(Money(deal.unitPrice))
        row.cells.value:SetText(Money(deal.threshold))
        row.cells.profit:SetText(Money(deal.profit))
        row.cells.roi:SetText(("%d %%"):format(math.floor(deal.roi + 0.5)))
        row:Show()
      else
        row:Hide()
      end
    elseif row then
      row:Hide()
      row.deal = nil
    end
  end

  FauxScrollFrame_Update(scroll, #view, visible, ROW_HEIGHT)

  local total = 0
  for _, deal in ipairs(view) do
    total = total + deal.profit
  end
  summaryText:SetText(L.SUMMARY:format(#view, Money(total)))
  emptyText:SetShown(#view == 0)
end

local function LayoutHeaders()
  local layout = ColumnLayout(list:GetWidth())
  for i, h in ipairs(headers) do
    h:ClearAllPoints()
    h:SetPoint("BOTTOMLEFT", list, "TOPLEFT", layout[i].x, 2)
    h:SetSize(layout[i].w, 18)
  end
end

local function SavePosition()
  local cfg = AHDEALS_CONFIG.window
  cfg.w, cfg.h = frame:GetSize()
  local point, _, relativePoint, x, y = frame:GetPoint(1)
  cfg.point, cfg.relativePoint, cfg.x, cfg.y = point, relativePoint, x, y
end

local function CreateFilter(label, configKey, anchor)
  local check = CreateFrame("CheckButton", nil, frame, "UICheckButtonTemplate")
  check:SetSize(24, 24)
  check:SetPoint("LEFT", anchor, "RIGHT", 8, 0)
  check:SetChecked(AHDEALS_CONFIG[configKey])
  check:SetScript("OnClick", function(self)
    AHDEALS_CONFIG[configKey] = self:GetChecked() and true or false
    Update()
  end)
  local text = check:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  text:SetPoint("LEFT", check, "RIGHT", 0, 0)
  text:SetText(label)
  return text
end

-- Money box: accepts "1g20s", "75s", "30c" or a number of copper; empty = no limit.
local function CreateMoneyBox(configKey, anchor, offsetX)
  local box = CreateFrame("EditBox", nil, frame, "InputBoxTemplate")
  box:SetSize(72, 20)
  box:SetAutoFocus(false)
  box:SetPoint("LEFT", anchor, "RIGHT", offsetX or 10, 0)
  box:SetText(ns.FormatMoneyInput(AHDEALS_CONFIG[configKey]))

  local function Apply(self)
    local text = self:GetText()
    if text:match("^%s*$") then
      AHDEALS_CONFIG[configKey] = nil
    else
      local value = ns.ParseMoney(text)
      if value then
        AHDEALS_CONFIG[configKey] = value
      end
    end
    self:SetText(ns.FormatMoneyInput(AHDEALS_CONFIG[configKey]))
    Update()
  end
  box:SetScript("OnEnterPressed", function(self)
    self:ClearFocus()
  end)
  box:SetScript("OnEscapePressed", function(self)
    self:SetText(ns.FormatMoneyInput(AHDEALS_CONFIG[configKey]))
    self:ClearFocus()
  end)
  box:SetScript("OnEditFocusLost", Apply)
  box:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine(L.RANGE_HINT, 1, 1, 1, true)
    GameTooltip:Show()
  end)
  box:SetScript("OnLeave", function() GameTooltip:Hide() end)
  return box
end

local function CreateRange(label, minKey, maxKey, anchor, offsetX)
  local text = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  if anchor then
    text:SetPoint("LEFT", anchor, "RIGHT", offsetX, 0)
  else
    text:SetPoint("TOPLEFT", INSET + 4, -62)
  end
  text:SetText(label)
  local minBox = CreateMoneyBox(minKey, text)
  local dash = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  dash:SetPoint("LEFT", minBox, "RIGHT", 4, 0)
  dash:SetText("-")
  local maxBox = CreateMoneyBox(maxKey, dash, 10)
  return maxBox
end

local function Build()
  local cfg = AHDEALS_CONFIG.window

  frame = CreateFrame("Frame", "AHDealsFrame", UIParent, "BasicFrameTemplateWithInset")
  frame:SetSize(cfg.w or DEFAULT_WIDTH, cfg.h or DEFAULT_HEIGHT)
  if cfg.point then
    frame:SetPoint(cfg.point, UIParent, cfg.relativePoint, cfg.x, cfg.y)
  else
    frame:SetPoint("CENTER")
  end
  frame:SetFrameStrata("HIGH")
  frame:SetClampedToScreen(true)
  frame:SetMovable(true)
  frame:SetResizable(true)
  if frame.SetResizeBounds then
    frame:SetResizeBounds(MIN_WIDTH, MIN_HEIGHT)
  elseif frame.SetMinResize then
    frame:SetMinResize(MIN_WIDTH, MIN_HEIGHT)
  end
  frame:EnableMouse(true)
  frame:RegisterForDrag("LeftButton")
  frame:SetScript("OnDragStart", frame.StartMoving)
  frame:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    SavePosition()
  end)
  frame:Hide()
  tinsert(UISpecialFrames, "AHDealsFrame") -- close with Escape

  frame.TitleText:SetText(L.TITLE)

  -- Filter row 1: deal type
  local showLabel = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  showLabel:SetPoint("TOPLEFT", INSET + 4, -36)
  showLabel:SetText(L.SHOW)
  local vendorText = CreateFilter(L.VENDOR, "showVendor", showLabel)
  CreateFilter(L.DISENCHANT, "showDisenchant", vendorText)

  summaryText = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  summaryText:SetPoint("TOPRIGHT", -INSET - 4, -40)

  -- Filter row 2: unit price and profit ranges
  local priceMax = CreateRange(L.PRICE_RANGE, "priceMin", "priceMax")
  CreateRange(L.PROFIT_RANGE, "profitMin", "profitMax", priceMax, 24)

  -- List area
  list = CreateFrame("Frame", nil, frame)
  list:SetPoint("TOPLEFT", INSET, -TOP)
  list:SetPoint("BOTTOMRIGHT", -(INSET + SCROLLBAR), BOTTOM)

  scroll = CreateFrame("ScrollFrame", "AHDealsScroll", frame, "FauxScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", list, "TOPLEFT")
  scroll:SetPoint("BOTTOMRIGHT", list, "BOTTOMRIGHT")
  scroll:SetScript("OnVerticalScroll", function(self, delta)
    FauxScrollFrame_OnVerticalScroll(self, delta, ROW_HEIGHT, Update)
  end)

  -- Sortable column headers: click to sort, click again to reverse.
  for i, col in ipairs(COLUMNS) do
    local h = CreateFrame("Button", nil, frame)
    h.text = h:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    h.text:SetAllPoints()
    h.text:SetJustifyH(col.right and "RIGHT" or "LEFT")
    h:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    h:SetScript("OnClick", function()
      if AHDEALS_CONFIG.sortKey == col.sort then
        AHDEALS_CONFIG.sortAsc = not AHDEALS_CONFIG.sortAsc
      else
        AHDEALS_CONFIG.sortKey = col.sort
        -- Text columns start A to Z, numbers start with the biggest.
        AHDEALS_CONFIG.sortAsc = (col.sort == "name" or col.sort == "kind")
      end
      Update()
    end)
    if col.hint then
      h:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(L[col.header])
        GameTooltip:AddLine(L[col.hint], 1, 1, 1, true)
        GameTooltip:Show()
      end)
      h:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end
    headers[i] = h
  end

  emptyText = frame:CreateFontString(nil, "OVERLAY", "GameFontDisable")
  emptyText:SetPoint("CENTER", list)
  emptyText:SetText(L.EMPTY)

  local button = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
  button:SetSize(240, 24)
  button:SetPoint("BOTTOM", 0, 14)
  button:SetText(L.SEARCH_ALL)
  button:SetScript("OnClick", function()
    ns.SearchDeals(view)
  end)

  -- Resize grip, bottom-right corner
  local grip = CreateFrame("Button", nil, frame)
  grip:SetSize(16, 16)
  grip:SetPoint("BOTTOMRIGHT", -4, 4)
  grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
  grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
  grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
  grip:SetScript("OnMouseDown", function()
    frame:StartSizing("BOTTOMRIGHT")
  end)
  grip:SetScript("OnMouseUp", function()
    frame:StopMovingOrSizing()
    SavePosition()
  end)

  frame:SetScript("OnSizeChanged", function()
    LayoutHeaders()
    Update()
  end)
  frame:SetScript("OnShow", function()
    LayoutHeaders()
    Update()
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
end

function ns.ToggleUI()
  if frame and frame:IsShown() then
    frame:Hide()
  else
    ns.ShowUI()
  end
end
