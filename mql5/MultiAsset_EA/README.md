# MultiAsset_EA — étape 2 : module 1 + gestion du risque

**Aucun rendement promis.** Démo uniquement : un compte réel est refusé tant que `InpAllowReal = false`.

## Ce que fait le robot (version étape 2)
1. Posé sur **un seul graphique**, il surveille EURUSD, GBPUSD, USDJPY, XAUUSD et BTCUSD (toutes les 5 s).
2. À chaque **clôture de bougie H4** (jamais sur une bougie en cours) :
   - **sortie** : une position achat est fermée si la clôture passe sous le plus bas des 10 dernières bougies (inverse pour une vente) ;
   - **entrée** : achat si la clôture dépasse le plus haut des 20 bougies précédentes, vente si elle passe sous le plus bas.
3. Stop = 2 × ATR(20), envoyé **avec** l'ordre. Pas d'objectif fixe : on laisse courir, la sortie Donchian 10 décide.
4. Avant chaque entrée, dans l'ordre : arrêts de risque, actif ouvert au trading, une seule position par actif,
   max 2 positions qui parient dans le même sens sur le dollar, annonces majeures (±30 min), spread ≤ 10 % du stop,
   distance minimale du courtier, lot (0,5 % du capital, total ouvert ≤ 1,5 %, lot minimum), marge. Chaque refus est écrit.

## Gestion du risque (non désactivable : on peut seulement la rendre plus stricte)
| Règle | Valeur |
|---|---|
| Risque par trade | 0,5 % (lot arrondi vers le bas ; si le lot minimum dépasse ce risque → pas de trade) |
| Risque total ouvert | 1,5 % |
| Arrêt du jour | -2 % depuis le début de journée (plus d'entrée jusqu'au lendemain) |
| Arrêt complet | -10 % depuis le plus haut : tout est fermé, plus aucune entrée. Levée manuelle : `InpResetDrawdownHalt = true` puis remettre false |
| Interdits | martingale, grille, moyenne à la baisse (une seule position par actif) |

## Fichiers (tous dans le même dossier `MQL5/Experts/MultiAsset_EA/`)
- `MultiAsset_EA.mq5` : le robot (à compiler).
- `MAE_*.mqh` : ses morceaux (commun, journal, exécution, annonces, risque, portefeuille, module 1).
- `MAE_Export_News.mq5` : script qui exporte les annonces majeures pour le testeur.

Fichiers produits (dossier commun `Terminal/Common/Files`) :
- `MAE_journal_<compte>.csv` : entrées, sorties, refus, erreurs, spread, glissement, résultat.
- `MAE_stats_<compte>.csv` : statistiques par actif et par module à l'arrêt du robot.
- `MAE_etat_<compte>.txt` : plus haut et arrêts, pour la reprise après redémarrage.

## Règles signalées comme incertaines
- Donchian 20/10 et stop 2 ATR : paramètres historiques des « Turtles », non validés sur ces actifs avec vos coûts → à valider hors échantillon.
- Filtre de corrélation « pari sur le dollar » : approximation simple (l'or compte comme XAU/USD, le BTC est à part).
- Annonces dans le testeur : dépendent du fichier exporté ; les heures sont celles du serveur.
