# Gold_Session_Lab — robot or (XAUUSD) aux heures actives

> Laboratoire démo. **Aucun rendement n'est promis.** Ce robot remplace l'idée « haute fréquence », qui a perdu sur deux séances : il trade **peu**, seulement quand l'or bouge vraiment, avec des **gains plus grands que les pertes**.

## Le principe
- **Uniquement pendant deux sessions** (heure du serveur MT5) : **Londres 9h00-11h00** et **New York 14h30-17h00**. Le reste du temps, il attend.
- **Une seule position à la fois**, **4 trades maximum par jour**.
- **Le lot est calculé** pour que la perte au stop fasse **1 % du solde** (réglable). Si le lot minimum risque plus, il est utilisé quand même en démo, et la perte réelle est affichée dans le journal.
- **Sécurisation à +1 fois le risque** : stop déplacé à l'entrée. Plus de « +0,50 $ » qui coupent les gains.
- Arrêt pour la journée à **+2 %**, à **-3 %**, ou après **2 pertes d'affilée**.

## Les deux stratégies (paramètre `InpStrategy`)
### 1. Cassure du range d'ouverture (par défaut)
1. Pendant les **15 premières minutes** de la session, le robot note le **plus haut** et le **plus bas** (deux lignes pointillées sur le graphique).
2. Ensuite, dès qu'une bougie **M1 clôture au-delà** du range (+0,20 $ de marge) : achat si cassure vers le haut, vente si cassure vers le bas.
3. **Stop** de l'autre côté du range (au milieu si le range est très large), **objectif à 1,5 fois le risque**.
4. **Une seule cassure par session**, donc 2 trades par jour au maximum avec cette stratégie.
5. Si le range est trop étroit (marché endormi), pas de trade.

### 2. Retracement OTE (méthode de la vidéo de Kasper)
1. **Tendance** : clôture H1 au-dessus de l'EMA 50 = achats seulement ; en dessous = ventes seulement.
2. **Impulsion** récente en M5 dans le sens de la tendance, d'au moins 2 × l'ATR.
3. **Entrée** quand une bougie M5 revient entre **62 % et 78,6 %** du mouvement (zone OTE) et clôture dans le sens de la tendance.
4. **Stop** juste au-delà du creux (achat) ou du sommet (vente) de l'impulsion, **objectif à 2 fois le risque**.
5. Une seule entrée par impulsion.

## Installation
1. Copier `Gold_Session_Lab.mq5` dans `MQL5/Experts/` et les deux `.set` dans `MQL5/Presets/`.
2. Compiler (F7).
3. Glisser le robot sur un graphique **XAUUSD** (n'importe quelle unité de temps). **Charger** → `Gold_Session_Lab_ORB.set` ou `Gold_Session_Lab_OTE.set`.
4. Vérifier sur le panneau que **l'heure serveur** correspond à votre heure (chez Bullwaves, elle correspondait à l'heure de Paris). Sinon, décaler les heures des sessions.

## Le panneau
Session ouverte ou non, spread, ATR, positions, résultat du jour, **résultat moyen par trade** (le chiffre qui compte : il doit être positif), achats et ventes séparés, et **ce que le robot attend** (construction du range, attente de la cassure, attente du retour en zone OTE...).

## Paramètres principaux
| Paramètre | Défaut | Rôle |
|---|---|---|
| `InpStrategy` | Cassure du range | ou Retracement OTE |
| `InpLondonStart` / `InpLondonEnd` | 09:00 / 11:00 | Session de Londres (heure serveur) |
| `InpNYStart` / `InpNYEnd` | 14:30 / 17:00 | Session de New York |
| `InpNewsTimes` | vide | Heures d'annonces à éviter, ex. `14:30,16:00` (pas d'entrée 15 min avant, 5 min après) |
| `InpORBMinutes` | 15 | Durée du range d'ouverture |
| `InpORBBuffer` | 0.20 | Marge de cassure en $ |
| `InpRR_ORB` / `InpRR_OTE` | 1.5 / 2.0 | Objectif en multiple du risque |
| `InpFibMin` / `InpFibMax` | 0.62 / 0.786 | Zone OTE |
| `InpBE_R` | 1.0 | Sécurisation à +1 fois le risque (0 = désactivé) |
| `InpMaxMinutes` | 120 | Fermeture forcée après 2 heures |
| `InpRiskPercent` | 1.0 | Perte au stop en % du solde (5 % maximum accepté) |
| `InpFixedLots` | 0 | Lot fixe à la place du calcul (0 = calcul par le risque) |
| `InpMaxTradesPerDay` | 4 | |
| `InpDailyTargetPct` / `InpDailyLossPct` | 2 / 3 | Arrêt pour la journée |
| `InpMaxConsecLosses` | 2 | Arrêt après 2 pertes d'affilée |

## Comment comparer les deux stratégies
1. Testeur (Ctrl+R) : XAUUSD, **« Chaque tick basé sur des ticks réels »**, **3 à 6 mois**, dépôt 1 000.
2. Un essai avec `Gold_Session_Lab_ORB.set`, un essai avec `Gold_Session_Lab_OTE.set`, **même période**.
3. Comparer : bénéfice net, **facteur de profit** (> 1,3 souhaitable), **drawdown** (< 10 %), nombre de trades (au moins 100 pour juger).
4. Seule la meilleure passe en démo, pendant au moins 3 à 4 semaines.

## Limites honnêtes
- Avec un objectif à 1,5 ou 2 fois le risque, **le taux de réussite sera plus bas** (souvent 35 à 50 %). C'est normal : un gain rattrape 1,5 à 2 pertes.
- **Cassures** : beaucoup sont de fausses cassures, surtout les jours calmes. Le filtre de range minimum en écarte une partie, pas toutes.
- **OTE** : peu de signaux ; certaines semaines, aucun.
- **Annonces** (NFP, CPI, FOMC) : le robot ne les lit pas tout seul. Les renseigner dans `InpNewsTimes`, ou couper le robot ces jours-là.
- Le stop d'un CFD n'est pas garanti : en cas de mouvement brutal, la perte peut dépasser le risque prévu.
