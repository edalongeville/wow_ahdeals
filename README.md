# AH Deals

Addon WoW: Forever qui repère, après un **Full Scan d'Auctionator**, les enchères achetables avec profit :

- **Marchand** : prix unitaire en achat immédiat < prix de rachat du marchand.
- **Désenchantement** : prix unitaire < valeur de désenchantement calculée par Auctionator, moins les 5 % de commission de l'AH à la revente des composants.

Nécessite [Auctionator](https://www.curseforge.com/wow/addons/auctionator).

## Installation

Copier le dossier `AHDeals/` dans le dossier `Interface/AddOns/` de l'installation WoW: Forever.

## Utilisation

1. Ouvrir l'hôtel des ventes, onglet **Auctionator**, puis **Full Scan**.
2. À la fin du scan, AH Deals analyse chaque enchère et ouvre sa fenêtre si des affaires sont trouvées, triées par profit.
3. Clic sur une ligne : recherche de l'objet dans l'onglet Shopping d'Auctionator, avec un prix maximum égal au seuil de rentabilité. **Tout chercher dans Auctionator** fait de même pour toute la liste. L'achat reste manuel.

Commandes :

| Commande | Effet |
|---|---|
| `/ahdeals` | Affiche ou masque la fenêtre |
| `/ahdeals scan` | Réanalyse le dernier scan complet (AH ouvert) |
| `/ahdeals min 50s` | Profit minimum par affaire (`1g20s`, `75s`, `30c` ou un nombre en cuivre ; défaut 1s) |
| `/ahdeals vendor on\|off` | Active ou désactive la détection « marchand » |
| `/ahdeals de on\|off` | Active ou désactive la détection « désenchantement » |

## Fonctionnement et limites

- L'analyse démarre quand Auctionator a fini de traiter son scan (`Auctionator.API.v1.RegisterForDBUpdate`). Elle gère les deux modes de Full Scan d'Auctionator :
  - **mode résumé** (par défaut) : les résultats de la recherche vide (`C_AuctionHouse.GetBrowseResults`) ne donnent que le prix unitaire le plus bas et la quantité totale par objet. Le profit est compté pour **une** unité (quantité affichée « 1+ »), et vos propres enchères ne peuvent pas être exclues. Les variantes à suffixe aléatoire d'un même objet apparaissent sur des lignes séparées, sous le nom de base.
  - **mode réplication** (options d'Auctionator, Avancé, « Changer le mode d'analyse par défaut (plus lent) ») : chaque enchère est lue individuellement (`C_AuctionHouse.GetReplicateItemInfo`), avec quantités exactes ; vos propres enchères sont ignorées. Auctionator signale que ce mode peut provoquer des déconnexions sur les serveurs chargés.
- Les enchères sans achat immédiat sont ignorées.
- Prix marchand : `sellPrice` de `GetItemInfo` (ligne « Vendeur » de l'infobulle). L'API `GetVendorPriceByItemID` d'Auctionator n'est **pas** utilisée : elle renvoie le prix d'*achat* chez un marchand.
- Désenchantement : `Auctionator.API.v1.GetDisenchantPriceByItemLink`, c'est-à-dire une **espérance** (probabilités × prix AH le plus bas de chaque composant). Un composant jamais scanné compte pour 0. Le niveau d'enchantement requis n'est pas vérifié.
- Le scan est une photo : une affaire peut être partie au moment de l'achat.
