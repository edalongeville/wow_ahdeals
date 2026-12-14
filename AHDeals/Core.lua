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
  -- Window display (filters only change what is shown, not the analysis)
  showVendor = true,
  showDisenchant = true,
  sortKey = "profit",
  sortAsc = false,
  -- priceMin, priceMax, profitMin, profitMax: copper, nil = no limit
}

ns.deals = {}
ns.lastStats = nil

local function Print(msg)
  print("|cff33ff99" .. L.TITLE .. "|r " .. msg)
end
ns.Print = Print

local GetItemInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo

-- Resale value per unit = highest price at which buying still makes a profit.
-- Disenchant: Auctionator's expected value of the materials (lowest AH prices),
-- minus the AH cut paid when the materials are sold. Returns net, gross.
local function DisenchantValue(itemLink)
  local ok, value = pcall(Auctionator.API.v1.GetDisenchantPriceByItemLink, CALLER_ID, itemLink)
  if ok and value and value > 0 then
    return math.floor(value * (1 - AH_CUT)), value
  end
end

local function ItemID(ref)
  if type(ref) == "number" then
    return ref
  end
  return (C_Item.GetItemInfoInstant(ref))
end

local function IsDisenchantClass(itemID)
  local classID = select(6, C_Item.GetItemInfoInstant(itemID))
  return classID == Enum.ItemClass.Weapon or classID == Enum.ItemClass.Armor
end

-- Item facts we need, from the client cache or from our own saved cache.
-- Sell price, name and quality are kept between sessions (AHDEALS_ITEMS) so later
-- scans can skip loading items that are clearly not deals. Saved values can be
-- stale (Blizzard can change a sell price), so they are never used to list a
-- deal: an item that may be a deal is always loaded and checked with live data.
-- Returns info, full. full = live data from the client.
local function ItemData(ref)
  local itemID = ItemID(ref)
  local info = { GetItemInfo(ref) }
  if #info > 0 then
    if itemID then
      AHDEALS_ITEMS[itemID] = { info[11] or 0, info[3] or 1, info[1] }
    end
    return {
      name = info[1],
      link = type(ref) == "string" and ref or info[2],
      quality = info[3],
      sellPrice = info[11] or 0,
    }, true
  end
  local saved = itemID and AHDEALS_ITEMS[itemID]
  if saved then
    local color = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[saved[2]]
    return {
      name = saved[3],
      link = "item:" .. itemID,
      display = (color and color.hex or "|cffffffff") .. "[" .. saved[3] .. "]|r",
      quality = saved[2],
      sellPrice = saved[1],
    }, false
  end
end

-- Auctionator's Classic disenchant table only looks at item class and quality,
-- so it also prices items flagged as not disenchantable. That flag is not
-- exposed by any API, and the "Cannot be disenchanted" tooltip line only shows
-- for items in your bags, not for AH or hyperlink tooltips. So:
-- * known cases are listed here: enchanter-made wands (Lesser/Greater Magic
--   Wand, Lesser/Greater Mystic Wand);
-- * any item whose tooltip shows the line is remembered (AHDEALS_NO_DISENCHANT).
local NOT_DISENCHANTABLE = {
  [11287] = true,
  [11288] = true,
  [11289] = true,
  [11290] = true,
}

function ns.IsDisenchantable(itemID)
  return not (itemID and (NOT_DISENCHANTABLE[itemID] or AHDEALS_NO_DISENCHANT[itemID]))
end

local function LearnFromTooltip(tooltip, itemID)
  local text = ITEM_DISENCHANT_NOT_DISENCHANTABLE
  if not (text and itemID) or not ns.IsDisenchantable(itemID) then
    return
  end
  local name = tooltip:GetName()
  for i = 1, tooltip:NumLines() do
    local line = name and _G[name .. "TextLeft" .. i]
    if line and line:GetText() == text then
      AHDEALS_NO_DISENCHANT[itemID] = true
      ns.RefreshUI()
      return
    end
  end
end

function ns.HookTooltips()
  if TooltipDataProcessor and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
      if tooltip.GetName and tooltip.NumLines then
        LearnFromTooltip(tooltip, data and data.id)
      end
    end)
  else
    GameTooltip:HookScript("OnTooltipSetItem", function(tooltip)
      local _, link = tooltip:GetItem()
      LearnFromTooltip(tooltip, link and ItemID(link))
    end)
  end
end

-- Returns a deal fragment or nil.
local function Evaluate(data, full, count, buyout)
  local unitPrice = buyout / count
  local best, bestKind, gross

  if AHDEALS_CONFIG.vendor and data.sellPrice > 0 and unitPrice < data.sellPrice then
    -- Selling to a vendor has no fee.
    best, bestKind, gross = data.sellPrice, "vendor", data.sellPrice
  end

  if AHDEALS_CONFIG.disenchant and full then
    local net, value = DisenchantValue(data.link)
    if net and unitPrice < net and (best == nil or net > best) and ns.IsDisenchantable(ItemID(data.link)) then
      best, bestKind, gross = net, "disenchant", value
    end
  end

  if not best then
    return nil
  end

  local itemID = ItemID(data.link)
  return {
    itemID = itemID,
    name = data.name,
    link = data.link,
    display = data.display or data.link,
    texture = itemID and select(5, C_Item.GetItemInfoInstant(itemID)),
    kind = bestKind,
    threshold = best, -- net resale value per unit
    grossValue = gross, -- before the AH cut
    unitPrice = unitPrice,
    count = count,
    profit = math.floor((best - unitPrice) * count),
    roi = (best - unitPrice) / unitPrice * 100,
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
    deal.roi = (deal.threshold - deal.unitPrice) / deal.unitPrice * 100
    deal.partial = deal.partial or fragment.partial
  end
end

-- Two kinds of Auctionator full scan exist on the modern AH:
-- * "replicate" (Auctionator option "alternate scan mode"): every single auction
--   is readable through C_AuctionHouse.GetReplicateItemInfo.
-- * "summary" (default): an empty browse query; each browse result is one item
--   with its lowest unit price and total quantity, not the individual auctions.
-- Each source returns total, read(i).
-- read(i) returns nil to skip, or an entry { key, ref, count, buyout, partial }
-- where key groups entries (nil: group by item name) and ref is a link or itemID.
local function ReplicateSource()
  local total = C_AuctionHouse.GetNumReplicateItems and C_AuctionHouse.GetNumReplicateItems() or 0
  if total == 0 then
    return nil
  end
  local player = UnitName("player")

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

  return total, read
end

local function BrowseSource()
  local results = C_AuctionHouse.GetBrowseResults and C_AuctionHouse.GetBrowseResults() or {}
  local total = #results
  if total == 0 then
    return nil
  end

  local function read(i)
    local r = results[i]
    local key = r.itemKey
    if key.battlePetSpeciesID ~= 0 or not r.minPrice or r.minPrice <= 0 or r.totalQuantity == 0 then
      return nil
    end
    -- Only one unit is known to be at minPrice: profit is counted for 1 unit.
    return {
      key = key.itemID .. ":" .. key.itemSuffix,
      ref = key.itemID,
      suffix = key.itemSuffix,
      count = 1,
      buyout = r.minPrice,
      partial = true,
    }
  end

  return total, read
end

-- Item data loading: a limited number of requests in flight, answered by
-- ITEM_DATA_LOAD_RESULT. Requesting tens of thousands at once makes the server
-- answer only a few per second.
local MAX_IN_FLIGHT = 60
local LOAD_TIMEOUT = 15
local REPORT_INTERVAL = 10

local loader = CreateFrame("Frame")
local loadQueue, loadIndex, inFlight, onLoaded, onDone = {}, 1, {}, nil, nil
local inFlightCount = 0

local function PumpLoads()
  while inFlightCount < MAX_IN_FLIGHT and loadIndex <= #loadQueue do
    local itemID = loadQueue[loadIndex]
    loadIndex = loadIndex + 1
    if GetItemInfo(itemID) then
      onLoaded(itemID, true)
    else
      inFlight[itemID] = GetTime()
      inFlightCount = inFlightCount + 1
      C_Item.RequestLoadItemDataByID(itemID)
    end
  end
  if inFlightCount == 0 and loadIndex > #loadQueue and onDone then
    local done = onDone
    onDone = nil
    loader:UnregisterEvent("ITEM_DATA_LOAD_RESULT")
    loader:SetScript("OnUpdate", nil)
    done()
  end
end

local function Resolve(itemID, success)
  if inFlight[itemID] then
    inFlight[itemID] = nil
    inFlightCount = inFlightCount - 1
    onLoaded(itemID, success)
  end
end

loader:SetScript("OnEvent", function(_, _, itemID, success)
  Resolve(itemID, success)
  PumpLoads()
end)

local elapsed = 0
local function LoaderOnUpdate(_, dt)
  elapsed = elapsed + dt
  if elapsed < 1 then
    return
  end
  elapsed = 0
  local now = GetTime()
  for itemID, started in pairs(inFlight) do
    if GetItemInfo(itemID) then
      Resolve(itemID, true)
    elseif now - started > LOAD_TIMEOUT then
      Resolve(itemID, false)
    end
  end
  PumpLoads()
end

local function LoadItems(itemIDs, loadedCallback, doneCallback)
  loadQueue, loadIndex, inFlight, inFlightCount = itemIDs, 1, {}, 0
  onLoaded, onDone = loadedCallback, doneCallback
  loader:RegisterEvent("ITEM_DATA_LOAD_RESULT")
  loader:SetScript("OnUpdate", LoaderOnUpdate)
  PumpLoads()
end

local processing = false

local function CollectDeals(byKey)
  local deals, totalProfit = {}, 0
  for _, deal in pairs(byKey) do
    if deal.profit >= AHDEALS_CONFIG.minProfit then
      table.insert(deals, deal)
      totalProfit = totalProfit + deal.profit
    end
  end
  table.sort(deals, function(a, b) return a.profit > b.profit end)
  return deals, totalProfit
end

-- mode: "replicate", "browse", or nil to use whichever data is available.
function ns.Analyse(force, mode)
  if processing then
    if force then
      Print(L.BUSY)
    end
    return
  end
  local total, read
  if mode ~= "browse" then
    total, read = ReplicateSource()
  end
  if not total and mode ~= "replicate" then
    total, read = BrowseSource()
  end
  if not total then
    if force then
      Print(L.NO_SCAN)
    end
    return
  end

  processing = true
  Print(L.SCANNING:format(total))

  local byKey = {}
  local waiting = {}      -- itemID -> entries waiting for that item's data
  local waitingIDs = {}   -- itemIDs to load
  local lowestPrice = {}  -- itemID -> lowest unit price, to load the cheapest first
  local skipped = 0

  local function Process(entry, data, full)
    local fragment = Evaluate(data, full, entry.count, entry.buyout)
    if fragment then
      fragment.partial = entry.partial
      fragment.itemSuffix = entry.suffix
      AddToDeals(byKey, entry.key or fragment.name, fragment)
    end
  end

  local function Finish()
    processing = false
    local deals, totalProfit = CollectDeals(byKey)
    ns.deals = deals
    Print(L.DONE:format(#deals, GetMoneyString(totalProfit, true), total, skipped))
    ns.RefreshUI()
    if #deals > 0 then
      ns.ShowUI()
    end
  end

  -- Phase 2: load the missing items, cheapest first, and show deals as they come.
  local loadedCount, lastReport = 0, GetTime()
  local function Load()
    table.sort(waitingIDs, function(a, b) return lowestPrice[a] < lowestPrice[b] end)
    Print(L.LOADING:format(#waitingIDs))
    LoadItems(waitingIDs, function(itemID, success)
      loadedCount = loadedCount + 1
      local entries = waiting[itemID]
      waiting[itemID] = nil
      local data, full = nil, false
      if success then
        data, full = ItemData(itemID)
      end
      for _, entry in ipairs(entries) do
        local entryData, entryFull = data, full
        if data and type(entry.ref) == "string" then
          entryData, entryFull = ItemData(entry.ref)
        end
        if entryData then
          Process(entry, entryData, entryFull)
        else
          skipped = skipped + 1
        end
      end
      if GetTime() - lastReport >= REPORT_INTERVAL then
        lastReport = GetTime()
        Print(L.PROGRESS:format(loadedCount, #waitingIDs))
        ns.deals = CollectDeals(byKey)
        ns.RefreshUI()
      end
    end, Finish)
  end

  -- Phase 1: read the scan, evaluate what is known, queue the rest.
  local index = 1
  local ticker
  ticker = C_Timer.NewTicker(0, function()
    local last = math.min(index + BATCH_SIZE - 1, total)
    for i = index, last do
      local entry = read(i)
      if entry then
        local itemID = ItemID(entry.ref)
        local data, full = ItemData(entry.ref)
        local needsLoad = not data
        if data and not full then
          -- Saved data only rules items out; possible deals are loaded and rechecked.
          local unitPrice = entry.buyout / entry.count
          needsLoad = (AHDEALS_CONFIG.disenchant and IsDisenchantClass(itemID))
            or (AHDEALS_CONFIG.vendor and data.sellPrice > unitPrice)
        end
        if full then
          Process(entry, data, true)
        elseif data and not needsLoad then
          -- Not a deal according to saved data: nothing to do.
        elseif itemID then
          if not waiting[itemID] then
            waiting[itemID] = {}
            table.insert(waitingIDs, itemID)
          end
          table.insert(waiting[itemID], entry)
          local unitPrice = entry.buyout / entry.count
          lowestPrice[itemID] = math.min(lowestPrice[itemID] or unitPrice, unitPrice)
        else
          skipped = skipped + 1
        end
      end
    end
    index = last + 1

    if index > total then
      ticker:Cancel()
      if #waitingIDs == 0 then
        Finish()
      else
        Load()
      end
    end
  end)
end

-- Name sent to the auction house for a deal (base name, without random suffix).
local function SearchName(deal)
  return C_Item.GetItemNameByID(C_Item.GetItemInfoInstant(deal.link)) or deal.name
end

-- Auctionator search term that only lists auctions at or under the break-even price.
function ns.SearchTerm(deal)
  return Auctionator.API.v1.ConvertToSearchString(CALLER_ID, {
    -- Not exact: on Forever the browse name of a random-suffix item may carry the suffix.
    searchString = SearchName(deal),
    isExact = false,
    maxPrice = deal.threshold,
  })
end

-- Row refresh. A click on a row (or "Search all") searches the item through
-- Auctionator, which sends a browse query to the auction house. The browse
-- results of that query hold the current lowest unit price of the item, so the
-- deal is updated from them once all their pages are in:
-- * still below the break-even price: new price, profit and ROI (one unit known);
-- * no auction left, or no longer profitable enough: removed from the list.
-- The resale value (threshold) is kept: vendor prices do not move, and the
-- disenchant value only depends on material prices, which this search does not touch.
-- A new click or "Search all" replaces what was still waiting (Auctionator
-- drops the previous search too), and closing the auction house clears it.
local pending = {}   -- search name -> { deal, ... } waiting for their query
local current = nil  -- deals whose browse query is in flight
local quiet = false  -- "Search all": no chat line per deal

local function RemoveDeal(deal)
  for i, d in ipairs(ns.deals) do
    if d == deal then
      table.remove(ns.deals, i)
      return true
    end
  end
  return false
end

local function IsListed(deal)
  for _, d in ipairs(ns.deals) do
    if d == deal then
      return true
    end
  end
  return false
end

-- Lowest current unit price of a deal's item in the browse results, or nil.
local function LowestPrice(results, deal)
  local lowest
  for _, r in ipairs(results) do
    local key = r.itemKey
    if key and key.itemID == deal.itemID and (deal.itemSuffix == nil or key.itemSuffix == deal.itemSuffix)
      and r.totalQuantity and r.totalQuantity > 0 and r.minPrice and r.minPrice > 0 then
      lowest = math.min(lowest or r.minPrice, r.minPrice)
    end
  end
  return lowest
end

function ns.RefreshDeal(deal, price)
  if not IsListed(deal) then
    return
  end
  local old = deal.unitPrice
  local say = quiet and function() end or Print
  if not price then
    RemoveDeal(deal)
    say(L.REFRESH_GONE:format(deal.display))
  elseif price >= deal.threshold or deal.threshold - price < AHDEALS_CONFIG.minProfit then
    RemoveDeal(deal)
    say(L.REFRESH_NOT_PROFITABLE:format(deal.display, GetMoneyString(price, true)))
  else
    deal.unitPrice = price
    deal.count = 1
    deal.auctions = 1
    deal.partial = true
    deal.profit = math.floor(deal.threshold - price)
    deal.roi = (deal.threshold - price) / price * 100
    if price == old then
      say(L.REFRESH_SAME:format(deal.display, GetMoneyString(price, true)))
    else
      say(L.REFRESH_UPDATED:format(deal.display, GetMoneyString(math.floor(old + 0.5), true),
        GetMoneyString(price, true), GetMoneyString(deal.profit, true)))
    end
  end
  ns.RefreshUI()
end

local function WatchSearch(deal)
  local name = SearchName(deal)
  pending[name] = pending[name] or {}
  table.insert(pending[name], deal)
end

-- Auctionator sends its queries through C_AuctionHouse.SendBrowseQuery: a
-- query for a watched name starts that refresh, any other query ends it.
hooksecurefunc(C_AuctionHouse, "SendBrowseQuery", function(query)
  local name = type(query) == "table" and query.searchString
  current = name and pending[name] or nil
  if name then
    pending[name] = nil
  end
end)

local refresher = CreateFrame("Frame")
refresher:RegisterEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
refresher:RegisterEvent("AUCTION_HOUSE_BROWSE_RESULTS_ADDED")
refresher:RegisterEvent("AUCTION_HOUSE_BROWSE_FAILURE")
refresher:RegisterEvent("AUCTION_HOUSE_CLOSED")
refresher:SetScript("OnEvent", function(_, event)
  if event == "AUCTION_HOUSE_CLOSED" then
    wipe(pending)
    current = nil
    return
  end
  if not current then
    return
  end
  if event == "AUCTION_HOUSE_BROWSE_FAILURE" then
    current = nil
    return
  end
  -- Auctionator asks for the next pages itself; wait until all are in.
  if not C_AuctionHouse.HasFullBrowseResults() then
    return
  end
  local deals = current
  current = nil
  local results = C_AuctionHouse.GetBrowseResults()
  for _, deal in ipairs(deals) do
    ns.RefreshDeal(deal, LowestPrice(results, deal))
  end
end)

function ns.SearchDeals(deals)
  if not (AuctionHouseFrame and AuctionHouseFrame:IsShown()) then
    Print(L.AH_CLOSED)
    return
  end
  wipe(pending)
  current = nil
  quiet = #deals > 1
  local terms, seen = {}, {}
  for _, deal in ipairs(deals) do
    local term = ns.SearchTerm(deal)
    if not seen[term] then
      seen[term] = true
      table.insert(terms, term)
    end
    WatchSearch(deal)
  end
  if #terms > 0 then
    Auctionator.API.v1.MultiSearch(CALLER_ID, terms)
  end
end

-- "1g20s5c", "75s", "30c" or a plain number of copper.
function ns.ParseMoney(text)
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
local ParseMoney = ns.ParseMoney

-- Copper to the text format ParseMoney accepts ("1g20s"), "" for nil.
function ns.FormatMoneyInput(copper)
  if not copper then
    return ""
  end
  local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
  local text = (g > 0 and (g .. "g") or "") .. (s > 0 and (s .. "s") or "") .. (c > 0 and (c .. "c") or "")
  return text ~= "" and text or "0"
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:SetScript("OnEvent", function(_, _, name)
  if name ~= addonName then
    return
  end
  frame:UnregisterEvent("ADDON_LOADED")

  AHDEALS_CONFIG = AHDEALS_CONFIG or {}
  AHDEALS_ITEMS = AHDEALS_ITEMS or {}
  AHDEALS_NO_DISENCHANT = AHDEALS_NO_DISENCHANT or {}
  AHDEALS_CONFIG.ignored = AHDEALS_CONFIG.ignored or {}
  ns.HookTooltips()
  AHDEALS_CONFIG.window = AHDEALS_CONFIG.window or {}
  AHDEALS_CONFIG.minimap = AHDEALS_CONFIG.minimap or { angle = 225, hide = false }
  ns.CreateMinimapButton()
  for k, v in pairs(DEFAULTS) do
    if AHDEALS_CONFIG[k] == nil then
      AHDEALS_CONFIG[k] = v
    end
  end

  -- Analyse only at the end of a full scan (summary or replicate mode). The
  -- public RegisterForDBUpdate also fires after every AH search, so it is only
  -- a fallback if Auctionator's internal scan events ever disappear.
  local events = {}
  if Auctionator.FullScan and Auctionator.FullScan.Events then
    table.insert(events, Auctionator.FullScan.Events.ScanComplete)
  end
  if Auctionator.IncrementalScan and Auctionator.IncrementalScan.Events then
    table.insert(events, Auctionator.IncrementalScan.Events.ScanComplete)
  end
  if Auctionator.EventBus and #events > 0 then
    local replicateComplete = Auctionator.FullScan and Auctionator.FullScan.Events.ScanComplete
    Auctionator.EventBus:Register({
      ReceiveEvent = function(_, eventName)
        ns.Analyse(false, eventName == replicateComplete and "replicate" or "browse")
      end,
    }, events)
  else
    Auctionator.API.v1.RegisterForDBUpdate(CALLER_ID, function()
      ns.Analyse()
    end)
  end
end)

SLASH_AHDEALS1 = "/ahdeals"
SlashCmdList.AHDEALS = function(msg)
  local cmd, arg = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
  cmd = cmd:lower()
  if cmd == "" then
    ns.ToggleUI()
  elseif cmd == "unignore" then
    wipe(AHDEALS_CONFIG.ignored)
    Print(L.UNIGNORED)
    ns.RefreshUI()
  elseif cmd == "minimap" then
    ns.ToggleMinimapButton()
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
