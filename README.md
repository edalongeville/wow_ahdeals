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
3. La fenêtre (aussi ouverte par le bouton de la minicarte) est redimensionnable par le coin inférieur droit. Clic sur un en-tête de colonne : tri, nouveau clic : ordre inverse. Colonnes : **Prix AH** (achat immédiat le plus bas, à l'unité), **Revente** (prix de rachat marchand, ou valeur de désenchantement moins 5 % de commission AH), **Profit**, **%** (retour sur investissement : profit / prix AH). L'infobulle d'une ligne détaille le calcul. Filtres : type (Marchand / Désench.) et fourchettes de prix AH et de profit (`1g20s`, `75s`, `30c` ; vide = pas de limite). Taille, position, tri et filtres sont mémorisés.
4. Clic sur une ligne : recherche de l'objet dans l'onglet Shopping d'Auctionator, avec un prix maximum égal au seuil de rentabilité. **Tout chercher dans Auctionator** fait de même pour toute la liste. L'achat reste manuel.
5. Quand la recherche est terminée, la ligne est mise à jour avec le prix actuel : nouveau prix, profit et %, avec une ligne dans le chat. Si l'objet n'est plus en vente, ou plus assez rentable (profit par unité sous le minimum de `/ahdeals min`), la ligne disparaît. Avec **Tout chercher**, toutes les lignes sont mises à jour de la même façon, sans message dans le chat.

Commandes :

| Commande | Effet |
|---|---|
| `/ahdeals` | Affiche ou masque la fenêtre |
| `/ahdeals scan` | Réanalyse le dernier scan complet (AH ouvert) |
| `/ahdeals min 50s` | Profit minimum par affaire (`1g20s`, `75s`, `30c` ou un nombre en cuivre ; défaut 1s) |
| `/ahdeals vendor on\|off` | Active ou désactive la détection « marchand » |
| `/ahdeals de on\|off` | Active ou désactive la détection « désenchantement » |
| `/ahdeals unignore` | Réaffiche les objets ignorés par clic droit |
| `/ahdeals minimap` | Affiche ou masque le bouton de la minicarte (glisser pour le déplacer) |

## Fonctionnement et limites

- L'analyse démarre quand Auctionator a fini de traiter son scan (`Auctionator.API.v1.RegisterForDBUpdate`). Elle gère les deux modes de Full Scan d'Auctionator :
  - **mode résumé** (par défaut) : les résultats de la recherche vide (`C_AuctionHouse.GetBrowseResults`) ne donnent que le prix unitaire le plus bas et la quantité totale par objet. Le profit est compté pour **une** unité (quantité affichée « 1+ »), et vos propres enchères ne peuvent pas être exclues. Les variantes à suffixe aléatoire d'un même objet apparaissent sur des lignes séparées, sous le nom de base.
  - **mode réplication** (options d'Auctionator, Avancé, « Changer le mode d'analyse par défaut (plus lent) ») : chaque enchère est lue individuellement (`C_AuctionHouse.GetReplicateItemInfo`), avec quantités exactes ; vos propres enchères sont ignorées. Auctionator signale que ce mode peut provoquer des déconnexions sur les serveurs chargés.
- Les enchères sans achat immédiat sont ignorées.
- L'analyse ne se lance qu'à la fin d'un Full Scan, pas après chaque recherche à l'AH.
- La plupart des objets ne sont pas dans le cache du client après un scan en mode résumé. Leurs données sont chargées par lots (60 requêtes en parallèle, les objets les moins chers d'abord) ; les affaires apparaissent au fur et à mesure. Le prix de rachat, le nom et la qualité sont gardés dans `AHDEALS_ITEMS` (SavedVariables) et servent seulement à écarter sans chargement les objets qui ne sont clairement pas des affaires. Toute affaire possible est rechargée et vérifiée avec les données à jour du jeu, puisqu'un prix de rachat peut changer.
- Prix marchand : `sellPrice` de `GetItemInfo` (ligne « Vendeur » de l'infobulle). L'API `GetVendorPriceByItemID` d'Auctionator n'est **pas** utilisée : elle renvoie le prix d'*achat* chez un marchand.
- Désenchantement : `Auctionator.API.v1.GetDisenchantPriceByItemLink`, c'est-à-dire une **espérance** (probabilités × prix AH le plus bas de chaque composant). Un composant jamais scanné compte pour 0. Le niveau d'enchantement requis n'est pas vérifié. Auctionator ne tient pas compte des objets marqués « Ne peut pas être désenchanté ». Aucune API n'expose ce drapeau, et la ligne n'apparaît que dans l'infobulle des objets du sac. AH Deals écarte donc les baguettes d'enchanteur connues (Baguette magique inférieure/supérieure, Baguette mystique inférieure/supérieure) et retient tout objet dont l'infobulle affiche cette ligne (`AHDEALS_NO_DISENCHANT`). Clic droit sur une ligne pour ignorer un objet ; `/ahdeals unignore` pour annuler.
- Le scan est une photo : une affaire peut être partie au moment de l'achat.
- Mise à jour d'une ligne : AH Deals repère la requête que l'AH reçoit pour le nom de l'objet (`C_AuctionHouse.SendBrowseQuery`) et lit ses résultats complets (`GetBrowseResults`, une fois `HasFullBrowseResults` vrai). Seul le prix unitaire le plus bas est connu : la ligne passe à « 1+ » et le profit est compté pour une unité. La valeur de revente n'est pas recalculée (le prix de rachat ne bouge pas, et la recherche ne touche pas aux prix des composants). Une ligne issue d'un scan en mode réplication ne connaît pas son suffixe aléatoire : elle prend le prix le plus bas parmi tous les suffixes de l'objet, ce qui ne change pas la rentabilité puisque la valeur de revente est la même pour tous. Toute autre recherche lancée avant la fin annule la mise à jour, et la fermeture de l'AH aussi.
