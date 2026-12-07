local addonName, ns = ...
local L = ns.L

local CALLER_ID = "AHDeals"
-- The auction house keeps 5% of the sale when the disenchant materials are resold.
local AH_CUT = 0.05
local BATCH_SIZE = 500

local DEFAULTS = {
  minProfit = 100, -- copper, per deal (all matching auctions of one item together)
  vendor = true,
  disenchant = true,
}

ns.deals = {}
ns.lastStats = nil

local function Print(msg)
  print("|cff33ff99" .. L.TITLE .. "|r " .. msg)
end
ns.Print = Print

local GetItemInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo

-- Threshold = highest price per unit at which buying still makes a profit.
local function VendorThreshold(itemInfo)
  local sellPrice = itemInfo[11]
  if sellPrice and sellPrice > 0 then
    return sellPrice
  end
end

local function DisenchantThreshold(itemLink)
  local ok, value = pcall(Auctionator.API.v1.GetDisenchantPriceByItemLink, CALLER_ID, itemLink)
  if ok and value and value > 0 then
    return math.floor(value * (1 - AH_CUT))
  end
end

-- Evaluates one auction. Returns a deal fragment or nil.
local function Evaluate(itemLink, count, buyout)
  local itemInfo = { GetItemInfo(itemLink) }
  if #itemInfo == 0 then
    return nil, true -- item data not loaded
  end

  local unitPrice = buyout / count
  local best, bestKind

  if AHDEALS_CONFIG.vendor then
    local t = VendorThreshold(itemInfo)
    if t and unitPrice < t then
      best, bestKind = t, "vendor"
    end
  end

  if AHDEALS_CONFIG.disenchant then
    local t = DisenchantThreshold(itemLink)
    if t and unitPrice < t and (best == nil or t > best) then
      best, bestKind = t, "disenchant"
    end
  end

  if not best then
    return nil
  end

  return {
    name = itemInfo[1],
    link = itemLink,
    texture = itemInfo[10],
    kind = bestKind,
    threshold = best,
    unitPrice = unitPrice,
    count = count,
    profit = math.floor((best - unitPrice) * count),
  }
end

local function AddToDeals(byKey, fragment)
  -- Group every cheap auction of the same item (same name, so same random suffix).
  local key = fragment.name .. "|" .. fragment.kind
  local deal = byKey[key]
  if not deal then
    deal = fragment
    deal.auctions = 1
    byKey[key] = deal
  else
    deal.count = deal.count + fragment.count
    deal.profit = deal.profit + fragment.profit
    deal.auctions = deal.auctions + 1
    deal.unitPrice = math.min(deal.unitPrice, fragment.unitPrice)
  end
end

local processing = false
local lastSignature

-- Auctionator also fires its DB update after incremental scans, while the
-- replicate list still holds the previous full scan: skip already analysed data.
local function Signature(total)
  return total .. "|" .. tostring(C_AuctionHouse.GetReplicateItemLink(0)) .. "|" .. tostring(C_AuctionHouse.GetReplicateItemLink(total - 1))
end

function ns.Analyse(force)
  if force then
    lastSignature = nil
  end
  if processing then
    return
  end

  local total = C_AuctionHouse.GetNumReplicateItems()
  if not total or total == 0 then
    if force then
      Print(L.NO_SCAN)
    end
    return
  end

  local signature = Signature(total)
  if signature == lastSignature then
    return
  end
  lastSignature = signature

  processing = true
  Print(L.SCANNING:format(total))

  local player = UnitName("player")
  local byKey = {}
  local skipped = 0
  local index = 0

  local ticker
  ticker = C_Timer.NewTicker(0, function()
    local last = math.min(index + BATCH_SIZE, total)
    for i = index, last - 1 do
      -- count = 3, buyout = 10, owner = 14, itemID = 17 (same indexes as Auctionator's full scan)
      local info = { C_AuctionHouse.GetReplicateItemInfo(i) }
      local count, buyout, owner = info[3], info[10], info[14]
      if count and count > 0 and buyout and buyout > 0 and owner ~= player then
        local link = C_AuctionHouse.GetReplicateItemLink(i)
        if link then
          local fragment, missing = Evaluate(link, count, buyout)
          if fragment then
            AddToDeals(byKey, fragment)
          elseif missing then
            skipped = skipped + 1
          end
        else
          skipped = skipped + 1
        end
      end
    end
    index = last

    if index >= total then
      ticker:Cancel()
      processing = false

      local deals, totalProfit = {}, 0
      for _, deal in pairs(byKey) do
        if deal.profit >= AHDEALS_CONFIG.minProfit then
          table.insert(deals, deal)
          totalProfit = totalProfit + deal.profit
        end
      end
      table.sort(deals, function(a, b) return a.profit > b.profit end)

      ns.deals = deals
      ns.lastStats = { total = total, skipped = skipped }
      Print(L.DONE:format(#deals, GetMoneyString(totalProfit, true), total, skipped))
      ns.RefreshUI()
      if #deals > 0 then
        ns.ShowUI()
      end
    end
  end)
end

-- Auctionator search term that only lists auctions at or under the break-even price.
function ns.SearchTerm(deal)
  local baseName = C_Item.GetItemNameByID(C_Item.GetItemInfoInstant(deal.link)) or deal.name
  return Auctionator.API.v1.ConvertToSearchString(CALLER_ID, {
    -- Not exact: on Forever the browse name of a random-suffix item may carry the suffix.
    searchString = baseName,
    isExact = false,
    maxPrice = deal.threshold,
  })
end

function ns.SearchDeals(deals)
  if not (AuctionHouseFrame and AuctionHouseFrame:IsShown()) then
    Print(L.AH_CLOSED)
    return
  end
  local terms, seen = {}, {}
  for _, deal in ipairs(deals) do
    local term = ns.SearchTerm(deal)
    if not seen[term] then
      seen[term] = true
      table.insert(terms, term)
    end
  end
  if #terms > 0 then
    Auctionator.API.v1.MultiSearch(CALLER_ID, terms)
  end
end

-- "1g20s5c", "75s", "30c" or a plain number of copper.
local function ParseMoney(text)
  text = (text or ""):lower():gsub("%s", "")
  if text:match("^%d+$") then
    return tonumber(text)
  end
  local g = tonumber(text:match("(%d+)g")) or 0
  local s = tonumber(text:match("(%d+)s")) or 0
  local c = tonumber(text:match("(%d+)c")) or 0
  if g + s + c == 0 and not text:match("^0") then
    return nil
  end
  return g * 10000 + s * 100 + c
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:SetScript("OnEvent", function(_, _, name)
  if name ~= addonName then
    return
  end
  frame:UnregisterEvent("ADDON_LOADED")

  AHDEALS_CONFIG = AHDEALS_CONFIG or {}
  for k, v in pairs(DEFAULTS) do
    if AHDEALS_CONFIG[k] == nil then
      AHDEALS_CONFIG[k] = v
    end
  end

  -- Public Auctionator API: fires after a full scan and after incremental scans.
  -- The replicate list Auctionator just processed is still readable at that point.
  Auctionator.API.v1.RegisterForDBUpdate(CALLER_ID, function()
    ns.Analyse()
  end)
end)

SLASH_AHDEALS1 = "/ahdeals"
SlashCmdList.AHDEALS = function(msg)
  local cmd, arg = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
  cmd = cmd:lower()
  if cmd == "" then
    ns.ToggleUI()
  elseif cmd == "scan" then
    ns.Analyse(true)
  elseif cmd == "min" then
    local value = ParseMoney(arg)
    if value then
      AHDEALS_CONFIG.minProfit = value
      Print(L.MIN_SET:format(GetMoneyString(value, true)))
    else
      Print(L.HELP)
    end
  elseif cmd == "vendor" or cmd == "de" then
    local key = cmd == "vendor" and "vendor" or "disenchant"
    AHDEALS_CONFIG[key] = arg:lower() ~= "off"
    Print(L.TOGGLE:format(cmd == "vendor" and L.VENDOR or L.DISENCHANT, AHDEALS_CONFIG[key] and L.ON or L.OFF))
  else
    Print(L.HELP)
  end
end
