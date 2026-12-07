local _, ns = ...

local L = {
  TITLE = "AH Deals",
  VENDOR = "Vendor",
  DISENCHANT = "Disenchant",
  COL_ITEM = "Item",
  COL_TYPE = "Type",
  COL_QTY = "Qty",
  COL_PRICE = "Unit price",
  COL_VALUE = "Value",
  COL_PROFIT = "Profit",
  SEARCH_ALL = "Search all in Auctionator",
  EMPTY = "No deal found. Run a Full Scan from the Auctionator tab.",
  SCANNING = "Analysing %d scan entries...",
  DONE = "%d deal(s) found, %s potential profit (%d entries analysed, %d skipped: item data could not be loaded).",
  PARTIAL_HINT = "Summary scan: only the lowest price is known, so profit is counted for one unit. For exact quantities: Auctionator options, Advanced, \"Use alternate slower scan mode by default\".",
  AH_CLOSED = "Open the auction house first.",
  MIN_SET = "Minimum profit per deal: %s",
  LOADING = "Loading data for %d items (cheapest first)...",
  PROGRESS = "Items loaded: %d / %d",
  BUSY = "Analysis already running.",
  NO_SCAN = "No full scan data available: run a Full Scan from the Auctionator tab (auction house open).",
  HELP = "/ahdeals: show window | /ahdeals scan: re-analyse the last full scan | /ahdeals min 50s: minimum profit per deal | /ahdeals vendor on|off | /ahdeals de on|off | /ahdeals minimap: show/hide the minimap button | /ahdeals unignore: show ignored items again",
  SHOW = "Show:",
  PRICE_RANGE = "Unit price:",
  PROFIT_RANGE = "Profit:",
  RANGE_HINT = "Examples: 1g20s, 75s, 30c. Leave empty for no limit. Enter to apply.",
  SUMMARY = "%d deal(s) shown, %s profit",
  MINIMAP_HINT = "Click: open/close. Drag: move.",
  MINIMAP_BUTTON = "Minimap button",
  TOGGLE = "%s: %s",
  ON = "on",
  OFF = "off",
  ROW_HINT = "Click: search in Auctionator. Shift-click: link in chat. Right-click: ignore this item.",
  IGNORED = "%s ignored. /ahdeals unignore to show ignored items again.",
  UNIGNORED = "Ignored items cleared.",
}

if GetLocale() == "frFR" then
  L.VENDOR = "Marchand"
  L.DISENCHANT = "Désench."
  L.COL_ITEM = "Objet"
  L.COL_QTY = "Qté"
  L.COL_PRICE = "Prix unit."
  L.COL_VALUE = "Valeur"
  L.SEARCH_ALL = "Tout chercher dans Auctionator"
  L.EMPTY = "Aucune affaire. Lance un Full Scan depuis l'onglet Auctionator."
  L.SCANNING = "Analyse de %d entrées du scan..."
  L.DONE = "%d affaire(s), %s de profit potentiel (%d entrées analysées, %d ignorées : données d'objet impossibles à charger)."
  L.PARTIAL_HINT = "Scan en mode résumé : seul le prix le plus bas est connu, le profit est compté pour une unité. Pour des quantités exactes : options d'Auctionator, Avancé, « Changer le mode d'analyse par défaut (plus lent) »."
  L.AH_CLOSED = "Ouvre d'abord l'hôtel des ventes."
  L.MIN_SET = "Profit minimum par affaire : %s"
  L.LOADING = "Chargement des données de %d objets (les moins chers d'abord)..."
  L.PROGRESS = "Objets chargés : %d / %d"
  L.BUSY = "Analyse déjà en cours."
  L.NO_SCAN = "Pas de données de scan complet : lance un Full Scan depuis l'onglet Auctionator (hôtel des ventes ouvert)."
  L.HELP = "/ahdeals : fenêtre | /ahdeals scan : réanalyser le dernier scan complet | /ahdeals min 50s : profit minimum par affaire | /ahdeals vendor on|off | /ahdeals de on|off | /ahdeals minimap : afficher/masquer le bouton de la minicarte | /ahdeals unignore : réafficher les objets ignorés"
  L.SHOW = "Afficher :"
  L.PRICE_RANGE = "Prix unit. :"
  L.PROFIT_RANGE = "Profit :"
  L.RANGE_HINT = "Exemples : 1g20s, 75s, 30c. Vide = pas de limite. Entrée pour appliquer."
  L.SUMMARY = "%d affaire(s) affichée(s), %s de profit"
  L.MINIMAP_HINT = "Clic : ouvrir/fermer. Glisser : déplacer."
  L.MINIMAP_BUTTON = "Bouton de la minicarte"
  L.ON = "activé"
  L.OFF = "désactivé"
  L.ROW_HINT = "Clic : chercher dans Auctionator. Maj-clic : lien dans le chat. Clic droit : ignorer cet objet."
  L.IGNORED = "%s ignoré. /ahdeals unignore pour réafficher les objets ignorés."
  L.UNIGNORED = "Liste des objets ignorés vidée."
end

ns.L = L
