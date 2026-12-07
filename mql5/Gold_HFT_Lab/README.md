# Gold_HFT_Lab — scalper « haute fréquence » sur l'or (XAUUSD)

> **Laboratoire à risque élevé, pour compte démo uniquement.** Aucun rendement n'est promis.

## Ce que fait le robot, simplement
1. **À chaque tick**, il mesure de combien le prix de l'or a bougé sur les **5 dernières secondes**.
2. Si le prix a bougé d'au moins **0,50 $** avec au moins **6 ticks** (vraie activité), c'est une accélération :
   - mode **Élan** (par défaut) : il entre **dans le sens** de la poussée, à l'achat comme à la vente (filtre de tendance EMA 20 M1 désactivé par défaut) ;
   - mode **Contre-tendance** : il entre **à l'inverse**, en pariant sur un retour du prix.
3. Chaque position a dès l'ouverture un **objectif à 1,00 $** et un **stop à 1,50 $** sur le prix de l'or.
4. **Sécurisation** : dès **+0,30 $**, le stop est déplacé au **prix d'entrée + 0,05 $** : la position ne peut plus perdre (sauf glissement).
   Puis dès **+0,50 $**, un **stop suiveur** à 0,40 $ suit le prix pour garder une partie du gain.
5. Une position n'est jamais gardée plus de **2 minutes**.
6. Jusqu'à **3 positions** en même temps, toujours dans le même sens, avec **5 secondes** minimum entre deux entrées.
7. Le robot s'arrête jusqu'au lendemain à **+100** (objectif du jour) ou à **-10 %** (stop du jour). Il fait une pause de 30 minutes après **5 pertes d'affilée**.

**Ordres de grandeur avec 0,10 lot :** 1 $ de mouvement sur le prix de l'or = 10 $ de gain ou de perte.
Objectif 1,00 $ ≈ **+10 $**, stop 1,50 $ ≈ **-15 $** (avant spread et commission).

## Installation
1. Copier `Gold_HFT_Lab.mq5` dans `MQL5/Experts/` et `Gold_HFT_Lab_XAU_demo.set` dans `MQL5/Presets/` (Fichier → Ouvrir le dossier des données).
2. Ouvrir le `.mq5` dans MetaEditor, compiler (F7).
3. Glisser le robot sur un graphique **XAUUSD** (n'importe quelle unité de temps). Onglet Paramètres → **Charger** → `Gold_HFT_Lab_XAU_demo.set`.
4. Bouton **Algo Trading** vert.

## Le panneau en haut à gauche
- Spread actuel, et le **mouvement mesuré sur les 5 dernières secondes** comparé au seuil : vous voyez en direct à quel point il est proche d'entrer.
- Positions, résultat du jour, **nombre de trades, % gagnants, gain moyen et perte moyenne**.
- **Achats et ventes séparés** : nombre, % gagnants, résultat net de chaque côté.
- **Poussées vues** : combien de poussées haussières et baissières le robot a détectées, et combien il en a ignorées (contre la tendance, ou RSI emballé). Si les ventes sont rares, c'est visible ici : il voit les baisses, mais le filtre de tendance les écarte quand l'or monte.
- **Dernière décision** et sa raison.

## Paramètres principaux
| Paramètre | Défaut | Rôle |
|---|---|---|
| `InpMode` | Élan | Élan = suivre la poussée ; Contre-tendance = parier sur le retour |
| `InpWindowSec` | 5 | Fenêtre d'observation en secondes |
| `InpTriggerPrice` | 0.50 | Mouvement minimum du prix dans la fenêtre. Plus bas = beaucoup plus de trades, plus de faux signaux |
| `InpMinTicks` | 6 | Activité minimum (évite les mouvements « vides » sans échanges) |
| `InpUseTrendFilter` | false | true = seulement dans le sens de l'EMA 20 M1 (refuse les ventes quand l'or monte, et inversement) |
| `InpUseRSIFilter` / `InpRSIMax` / `InpRSIMin` | true / 75 / 25 | Mode Élan : pas d'achat si le RSI M1 est déjà au-dessus de 75 (emballement), pas de vente sous 25 |
| `InpMaxSpreadPrice` | 0.40 | Pas d'entrée si le spread dépasse 0,40 $ |
| `InpTPPrice` / `InpSLPrice` | 1.00 / 1.50 | Objectif / stop en $ sur le prix de l'or |
| `InpBEStart` / `InpBELock` | 0.30 / 0.05 | Sécurisation : dès +0,30 $, stop à l'entrée + 0,05 $ (0 = désactivé) |
| `InpTrailStart` / `InpTrailDist` | 0.50 / 0.40 | Stop suiveur |
| `InpMaxHoldSec` | 120 | Fermeture forcée après 2 minutes |
| `InpCloseMoney` | 0 | Fermer dès +X devise (0 = laisser faire l'objectif) |
| `InpLots` | 0.10 | Lot par position |
| `InpMaxPositions` | 3 | Positions simultanées max |
| `InpCooldownSec` | 5 | Délai entre deux entrées |
| `InpDailyTargetMoney` | 100 | Objectif du jour |
| `InpDailyLossPct` | 10 | Stop du jour (risque élevé : à baisser hors démo) |
| `InpMaxConsecLosses` / `InpPauseMinutes` | 5 / 30 | Pause après une série de pertes |
| `InpUseHours` / `InpStartHour` / `InpEndHour` | false / 9 / 21 | Limiter aux heures actives (heure du serveur MT5) |

## Ce qu'il faut savoir avant de juger les résultats
- **Ce n'est pas de la vraie haute fréquence.** Les vrais robots HFT des banques passent des ordres en microsecondes, depuis des serveurs installés chez la bourse. Depuis MT5 et un ordinateur personnel, un ordre met de **50 à 300 millisecondes**. Ce robot est un **scalper de ticks rapide**, le plus proche possible de la HFT avec MT5.
- **Le spread est l'adversaire n°1.** Sur l'or, il fait souvent 0,15 à 0,40 $. Avec un objectif de 1 $, il mange **15 à 40 % du gain** à chaque trade.
- **La démo est trop gentille.** Exécution parfaite et sans glissement. En réel, à haute fréquence, quelques centimes de glissement par trade suffisent à rendre perdante une stratégie gagnante en démo. Le journal affiche le **glissement** de chaque entrée : surveillez-le.
- **Stop (1,50 $) plus grand que l'objectif (1,00 $)** : il faut gagner **plus de 60 % des trades** pour ne pas perdre, avant frais.
- **Règles du courtier** : certains courtiers interdisent ou limitent le scalping très rapide. Vérifier les conditions de Bullwaves avant tout passage en réel.
- **Testeur** : utiliser obligatoirement « Chaque tick basé sur des ticks réels », sinon le résultat n'a aucun sens pour un robot qui décide à chaque tick.

## Protocole de test
1. Testeur : XAUUSD, ticks réels, 1 à 3 mois, dépôt identique à la démo. Noter : bénéfice net, drawdown, % gagnants, gain moyen / perte moyenne, nombre de trades.
2. Comparer **Élan** et **Contre-tendance** sur la même période.
3. Démo : au moins 2 semaines et 200 trades. Regarder la **pire journée** et le glissement moyen.
4. Changer **un seul réglage à la fois**.
