# Grid_Lab — laboratoire de test d'une stratégie de grille / martingale

Reproduction **générique** du type de robot vu sur les réseaux sociaux (empilement d'ordres sans stop-loss, lot qui grossit à chaque niveau), **pour le tester** et non pour l'utiliser.

**Verrou :** fonctionne uniquement dans le testeur de stratégie ou sur un compte **démo**. Aucun paramètre ne le débloque en réel.

## Fonctionnement
- Ouvre un premier ordre de `InpBaseLot`. Par défaut (`GRID_TREND`) : achat seulement si le prix M15 est au-dessus de l'EMA 50, vente seulement en dessous, un seul sens à la fois.
- `InpMinProfitMoney` > 0 : ferme aussi le panier dès qu'il gagne ce montant.
- Si le prix va contre le panier de `InpStepATR × ATR`, ouvre un nouvel ordre de lot `dernier lot × InpMultiplier`.
- Ferme tout le panier quand le prix revient au **prix moyen + `InpTP_ATR × ATR`**.
- Aucun stop-loss par ordre (comme dans les vidéos).
- Protections **optionnelles** : `InpEquityStopPct` (stop global sur les fonds propres) et `InpMaxTotalLots`.
- À l'arrêt, le journal Experts affiche un **bilan** : pire perte latente, niveau le plus profond, exposition max.

## Protocole de test conseillé (testeur MT5)
Symbole : XAUUSD puis BTCUSD · « Chaque tick basé sur des ticks réels » · dépôt 1 000 · période **au moins 12 mois** incluant une forte tendance (ex. krach BTC de décembre 2026).

| Test | Multiplicateur | Stop global | Ce qu'on observe |
|---|---|---|---|
| A — « comme dans les vidéos » | 1.5 | 0 (désactivé) | courbe très régulière… jusqu'à l'appel de marge |
| B — grille pure | 1.0 | 0 | pertes latentes plus lentes mais longues |
| C — protégé | 1.5 | 20 % | pertes plafonnées, mais le stop efface souvent des semaines de gains |

Dans le rapport, comparer **le solde ET les fonds propres** (courbe verte vs bleue) : une grille affiche un solde qui monte pendant que les fonds propres plongent. Le chiffre qui compte est le **drawdown sur fonds propres**, pas le taux de réussite.

Utiliser le numéro magique par défaut (777001), différent de BTC_Scalper_Safe, et ne pas faire tourner les deux EA sur le même compte démo pendant un test.
