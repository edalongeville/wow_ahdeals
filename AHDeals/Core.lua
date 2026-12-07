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

-- Evaluates one auction. ref is an item link or an item ID.
-- Returns a deal fragment, or nil (and true when the item data is not loaded yet).
local function Evaluate(ref, count, buyout)
  local itemInfo = { GetItemInfo(ref) }
  if #itemInfo == 0 then
    return nil, true
  end
  local itemLink = type(ref) == "string" and ref or itemInfo[2]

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

local function AddToDeals(byKey, key, fragment)
  key = key .. "|" .. fragment.kind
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
    deal.partial = deal.partial or fragment.partial
  end
end

-- Two kinds of Auctionator full scan exist on the modern AH:
-- * "replicate" (Auctionator option "alternate scan mode"): every single auction
--   is readable through C_AuctionHouse.GetReplicateItemInfo.
-- * "summary" (default): an empty browse query; each browse result is one item
--   with its lowest unit price and total quantity, not the individual auctions.
-- Each source returns total, read(i), signature.
-- read(i) returns nil to skip, or an entry { key, ref, count, buyout, partial }
-- where key groups entries (nil: group by item name) and ref is a link or itemID.
local function ReplicateSource()
  local total = C_AuctionHouse.GetNumReplicateItems and C_AuctionHouse.GetNumReplicateItems() or 0
  if total == 0 then
    return nil
  end
  local player = UnitName("player")
  local signature = "r|" .. total .. "|" .. tostring(C_AuctionHouse.GetReplicateItemLink(0))
    .. "|" .. tostring(C_AuctionHouse.GetReplicateItemLink(total - 1))

  local function read(i)
    -- count = 3, buyout = 10, owner = 14 (same indexes as Auctionator's full scan)
    local info = { C_AuctionHouse.GetReplicateItemInfo(i - 1) }
    local count, buyout, owner = info[3], info[10], info[14]
    if not (count and count > 0 and buyout and buyout > 0) or owner == player then
      return nil
    end
    local link = C_AuctionHouse.GetReplicateItemLink(i - 1)
    if not link then
      return nil
    end
    -- Grouped by name: same name means same item and same random suffix.
    return { ref = link, count = count, buyout = buyout, partial = false }
  end

  return total, read, signature
end

local function BrowseSource()
  local results = C_AuctionHouse.GetBrowseResults and C_AuctionHouse.GetBrowseResults() or {}
  local total = #results
  if total == 0 then
    return nil
  end
  local first, last = results[1].itemKey, results[total].itemKey
  local signature = "b|" .. total .. "|" .. first.itemID .. ":" .. first.itemSuffix
    .. "|" .. last.itemID .. ":" .. last.itemSuffix

  local function read(i)
    local r = results[i]
    local key = r.itemKey
    if key.battlePetSpeciesID ~= 0 or not r.minPrice or r.minPrice <= 0 or r.totalQuantity == 0 then
      return nil
    end
    -- Only one unit is known to be at minPrice: profit is counted for 1 unit.
    return { key = key.itemID .. ":" .. key.itemSuffix, ref = key.itemID, count = 1, buyout = r.minPrice, partial = true }
  end

  return total, read, signature
end

local function ItemID(ref)
  if type(ref) == "number" then
    return ref
  end
  return (C_Item.GetItemInfoInstant(ref))
end

-- Stop waiting for item data after this many passes without any progress.
local MAX_IDLE_PASSES = 4
local RETRY_INTERVAL = 1

local processing = false
local lastSignature

function ns.Analyse(force)
  if force then
    lastSignature = nil
  end
  if processing then
    return
  end

  local total, read, signature = ReplicateSource()
  if not total then
    total, read, signature = BrowseSource()
  end
  if not total then
    if force then
      Print(L.NO_SCAN)
    end
    return
  end

  -- Auctionator also fires its DB update after incremental scans and searches:
  -- skip data that was already analysed.
  if signature == lastSignature then
    return
  end
  lastSignature = signature

  processing = true
  Print(L.SCANNING:format(total))

  local byKey = {}
  local pending = {}

  -- Returns true when the entry is done (evaluated), false when its item data is missing.
  local function Process(entry)
    local fragment, missing = Evaluate(entry.ref, entry.count, entry.buyout)
    if missing then
      return false
    end
    if fragment then
      fragment.partial = entry.partial
      AddToDeals(byKey, entry.key or fragment.name, fragment)
    end
    return true
  end

  local Finish

  local lastReport = 0
  local function ReportLoading()
    if GetTime() - lastReport >= 10 then
      lastReport = GetTime()
      Print(L.LOADING:format(#pending))
    end
  end

  -- Phase 2: most items are not in the client cache (the summary scan never
  -- loads them). Request them and retry until no more data arrives.
  local idlePasses = 0
  local function RetryPass()
    local stillMissing = {}
    local index = 1
    local ticker
    ticker = C_Timer.NewTicker(0, function()
      local last = math.min(index + BATCH_SIZE * 4 - 1, #pending)
      for i = index, last do
        local entry = pending[i]
        if not Process(entry) then
          table.insert(stillMissing, entry)
          C_Item.RequestLoadItemDataByID(ItemID(entry.ref))
        end
      end
      index = last + 1
      if index > #pending then
        ticker:Cancel()
        if #stillMissing == #pending then
          idlePasses = idlePasses + 1
        else
          idlePasses = 0
        end
        pending = stillMissing
        if #pending == 0 or idlePasses >= MAX_IDLE_PASSES then
          Finish(#pending)
        else
          ReportLoading()
          C_Timer.After(RETRY_INTERVAL, RetryPass)
        end
      end
    end)
  end

  -- Phase 1: read the scan, evaluate what is cached, queue the rest.
  local index = 1
  local ticker
  ticker = C_Timer.NewTicker(0, function()
    local last = math.min(index + BATCH_SIZE - 1, total)
    for i = index, last do
      local entry = read(i)
      if entry and not Process(entry) then
        table.insert(pending, entry)
        C_Item.RequestLoadItemDataByID(ItemID(entry.ref))
      end
    end
    index = last + 1

    if index > total then
      ticker:Cancel()
      if #pending == 0 then
        Finish(0)
      else
        ReportLoading()
        C_Timer.After(RETRY_INTERVAL, RetryPass)
      end
    end
  end)

  Finish = function(skipped)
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
