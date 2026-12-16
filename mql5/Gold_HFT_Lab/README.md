# Gold_HFT_Lab — scalper « haute fréquence » sur l'or (XAUUSD)

> **Laboratoire à risque élevé, pour compte démo uniquement.** Aucun rendement n'est promis.

## Ce que fait le robot, simplement
1. **À chaque tick**, il mesure de combien le prix de l'or a bougé sur les **5 dernières secondes**.
2. Si le prix a bougé d'au moins **0,50 $** avec au moins **6 ticks** (vraie activité), c'est une accélération :
   - mode **Élan** (par défaut) : il entre **dans le sens** de la poussée, à l'achat comme à la vente (filtre de tendance EMA 20 M1 désactivé par défaut) ;
   - mode **Contre-tendance** : il entre **à l'inverse**, en pariant sur un retour du prix.
3. Chaque position a dès l'ouverture un **objectif à 1,20 $** et un **stop à 0,80 $** sur le prix de l'or.
4. **Sécurisation** : dès **+0,40 $**, le stop est déplacé au **prix d'entrée + 0,10 $** : la position ne peut plus perdre (sauf glissement).
   Puis dès **+0,80 $**, un **stop suiveur** à 0,40 $ suit le prix pour garder une partie du gain.
5. Une position n'est jamais gardée plus de **2 minutes**.
6. Jusqu'à **3 positions** en même temps, toujours dans le même sens, avec **5 secondes** minimum entre deux entrées.
7. Le robot s'arrête jusqu'au lendemain à **+100** (objectif du jour) ou à **-10 %** (stop du jour). Il fait une pause de 30 minutes après **5 pertes d'affilée**.

**Ordres de grandeur avec 0,10 lot :** 1 $ de mouvement sur le prix de l'or = 10 $ de gain ou de perte.
Objectif 1,20 $ ≈ **+12 $**, stop 0,80 $ ≈ **-8 $** (avant spread et commission).

**Heures** : seulement de 9h à 18h (heure du serveur MT5, la même que l'heure de Paris chez Bullwaves d'après le panneau). La nuit, l'or bouge peu : les petites poussées se retournent et finissent au stop.

**Le chiffre qui compte : le résultat moyen par trade** (affiché sur le panneau). Exemple réel du premier essai de nuit : 69 % de gagnants, mais gain moyen 6,18 et perte moyenne 14,90, soit **-0,36 par trade**. Un fort pourcentage de gagnants ne suffit pas si les pertes sont 2,4 fois plus grosses que les gains.

## Installation
1. Copier `Gold_HFT_Lab.mq5` dans `MQL5/Experts/` et les fichiers `.set` dans `MQL5/Presets/` (Fichier → Ouvrir le dossier des données).
2. Ouvrir le `.mq5` dans MetaEditor, compiler (F7).
3. Glisser le robot sur un graphique **XAUUSD** (n'importe quelle unité de temps). Onglet Paramètres → **Charger** → `Gold_HFT_Lab_XAU_demo.set`.
4. Bouton **Algo Trading** vert.

## Mode Retournement (`InpMode = Retournement`, fichier `Gold_HFT_Lab_XAU_retournement.set`)
1. Le robot suit la **bougie M1 en cours** : dès qu'elle a baissé de **0,30 $** depuis son ouverture, il **vend** ; dès qu'elle a monté de 0,30 $, il **achète**.
2. **Si la bougie change de sens** (par exemple, il a acheté et elle part en baisse de 0,30 $), il **ferme toutes les positions** et **ouvre aussitôt dans l'autre sens**. Au moins 10 secondes entre deux retournements, pour ne pas faire des allers-retours sur un seul tick.
3. **Plusieurs positions** : il ajoute une position (jusqu'à 3) toutes les 10 secondes tant que la bougie continue dans le même sens, **seulement si toutes les positions ouvertes sont déjà en gain**. Jamais d'ajout sur une position perdante.
4. Sorties : objectif 1,00 $, stop suiveur dès +0,60 $, fermeture après 5 minutes au plus.

## Perte maximum par position (`InpMaxLossMoney = 1`, tous les modes)
- Le stop de chaque position est placé pour que la perte ne dépasse pas **1 $** (devise du compte), et le robot ferme aussi lui-même toute position qui atteint -1 $.
- **Conséquence importante :** sur l'or, 1 $ de perte avec 0,02 lot = un stop à 0,50 $ du prix ; avec 0,05 lot = un stop à 0,20 $, **plus petit que le spread** (0,15 à 0,40 $). Le robot **réduit donc le lot automatiquement** pour garder un stop d'au moins 2 spreads. Si même le lot minimum ne suffit pas, il n'entre pas et le dit.
- En cas de mouvement très brutal, le stop peut être exécuté un peu plus loin : la perte peut alors dépasser légèrement 1 $.

## Lot qui grandit avec les gains (`InpWinStreakMult = 1.5`, `InpMaxLotMult = 3`)
- Après chaque trade gagnant, le lot suivant est multiplié par 1,5 (plafonné à 3 fois le lot de base). **Après une perte, retour au lot de base.** C'est l'inverse d'une martingale : on mise plus seulement quand on gagne.
- Avec la perte max à 1 $, un lot plus gros oblige à un stop plus serré : la limite de 1 $ reste prioritaire et peut réduire le lot.

## Le panneau en haut à gauche
- Spread actuel, et le **mouvement mesuré sur les 5 dernières secondes** comparé au seuil : vous voyez en direct à quel point il est proche d'entrer.
- Positions, résultat du jour, **nombre de trades, % gagnants, gain moyen et perte moyenne**.
- **Achats et ventes séparés** : nombre, % gagnants, résultat net de chaque côté.
- **Poussées vues** : combien de poussées haussières et baissières le robot a détectées, et combien il en a ignorées (contre la tendance, ou RSI emballé). Si les ventes sont rares, c'est visible ici : il voit les baisses, mais le filtre de tendance les écarte quand l'or monte.
- **Dernière décision** et sa raison.

## Paramètres principaux
| Paramètre | Défaut | Rôle |
|---|---|---|
| `InpMode` | Élan | Élan = suivre la poussée ; Contre-tendance = parier sur le retour ; Retournement = suivre la bougie et se retourner avec elle |
| `InpWindowSec` | 5 | Fenêtre d'observation en secondes |
| `InpTriggerPrice` | 0.50 | Mouvement minimum du prix dans la fenêtre. Plus bas = beaucoup plus de trades, plus de faux signaux |
| `InpMinTicks` | 6 | Activité minimum (évite les mouvements « vides » sans échanges) |
| `InpUseTrendFilter` | false | true = seulement dans le sens de l'EMA 20 M1 (refuse les ventes quand l'or monte, et inversement) |
| `InpUseRSIFilter` / `InpRSIMax` / `InpRSIMin` | true / 75 / 25 | Mode Élan : pas d'achat si le RSI M1 est déjà au-dessus de 75 (emballement), pas de vente sous 25 |
| `InpMaxSpreadPrice` | 0.40 | Pas d'entrée si le spread dépasse 0,40 $ |
| `InpTPPrice` / `InpSLPrice` | 1.20 / 0.80 | Objectif / stop en $ sur le prix de l'or |
| `InpBEStart` / `InpBELock` | 0.40 / 0.10 | Sécurisation : dès +0,40 $, stop à l'entrée + 0,10 $ (0 = désactivé) |
| `InpTrailStart` / `InpTrailDist` | 0.80 / 0.40 | Stop suiveur |
| `InpMaxHoldSec` | 120 | Fermeture forcée après 2 minutes |
| `InpCloseMoney` | 0 | Fermer dès +X devise (0 = laisser faire l'objectif) |
| `InpLots` | 0.10 | Lot par position |
| `InpMaxPositions` | 3 | Positions simultanées max |
| `InpCooldownSec` | 5 | Délai entre deux entrées |
| `InpDailyTargetMoney` | 100 | Objectif du jour |
| `InpDailyLossPct` | 10 | Stop du jour (risque élevé : à baisser hors démo) |
| `InpMaxConsecLosses` / `InpPauseMinutes` | 5 / 30 | Pause après une série de pertes |
| `InpUseHours` / `InpStartHour` / `InpEndHour` | true / 9 / 18 | Limiter aux heures actives (heure du serveur MT5) |

## Ce qu'il faut savoir avant de juger les résultats
- **Ce n'est pas de la vraie haute fréquence.** Les vrais robots HFT des banques passent des ordres en microsecondes, depuis des serveurs installés chez la bourse. Depuis MT5 et un ordinateur personnel, un ordre met de **50 à 300 millisecondes**. Ce robot est un **scalper de ticks rapide**, le plus proche possible de la HFT avec MT5.
- **Le spread est l'adversaire n°1.** Sur l'or, il fait souvent 0,15 à 0,40 $. Avec un objectif de 1 $, il mange **15 à 40 % du gain** à chaque trade.
- **La démo est trop gentille.** Exécution parfaite et sans glissement. En réel, à haute fréquence, quelques centimes de glissement par trade suffisent à rendre perdante une stratégie gagnante en démo. Le journal affiche le **glissement** de chaque entrée : surveillez-le.
- **Stop (0,80 $) plus petit que l'objectif (1,20 $)** : à résultat brut égal, il suffit de gagner 40 % des trades. Mais la sécurisation et le stop suiveur ferment beaucoup de gains plus tôt : seul le **résultat moyen par trade** dit la vérité.
- **Règles du courtier** : certains courtiers interdisent ou limitent le scalping très rapide. Vérifier les conditions de Bullwaves avant tout passage en réel.
- **Testeur** : utiliser obligatoirement « Chaque tick basé sur des ticks réels », sinon le résultat n'a aucun sens pour un robot qui décide à chaque tick.

## Protocole de test
1. Testeur : XAUUSD, ticks réels, 1 à 3 mois, dépôt identique à la démo. Noter : bénéfice net, drawdown, % gagnants, gain moyen / perte moyenne, nombre de trades.
2. Comparer **Élan** et **Contre-tendance** sur la même période.
3. Démo : au moins 2 semaines et 200 trades. Regarder la **pire journée** et le glissement moyen.
4. Changer **un seul réglage à la fois**.
