# Momentum_M5_Lab — robot de scalping par rafales (MT5)

> Robot de **test**, à utiliser en testeur et sur compte **démo**. Il refuse un compte réel tant que `InpAllowReal = false`. Aucun rendement n'est promis.

## Contenu du dossier
| Fichier | Rôle |
|---|---|
| `Momentum_M5_Lab.mq5` | Le code du robot, commenté en français |
| `Momentum_M5_Lab_BTC_demo.set` | Réglages prêts à charger pour le BTC en démo (rafales complètes) |
| `Momentum_M5_Lab_BTC_actif.set` | Mode actif : stratégie Élan, sans contrôle d'espace -> beaucoup plus de trades, moins sélectifs |
| `README.md` | Ce guide |

## Ce que fait le robot, simplement
1. **Il cherche un signal avec la stratégie choisie** (`InpStrategy`) :
   - **Pullback EMA** (par défaut) : tendance donnée par l'EMA 50 en M15, retour du prix sur la zone EMA 9/21 en M5, puis bougie de reprise dans le sens de la tendance ;
   - **VWAP** : au-dessus du VWAP du jour on achète, en dessous on vend, sur un retour au VWAP ou à l'EMA 20 ;
   - **Bollinger + RSI** : retournement après une sortie des bandes avec RSI extrême (< 30 ou > 70), quand le prix revient dans les bandes ;
   - **Sniper** : en tendance baissière, le prix remonte toucher l'EMA 21 puis est rejeté (longue mèche haute ou englobante baissière) → vente, stop juste au-dessus de la mèche. Inverse pour l'achat ; `InpSniperShortOnly` pour ne faire que des shorts ;
   - **Consensus** : au moins 2 des 3 stratégies ci-dessus d'accord ;
   - **Élan** : la version d'origine (la bougie en cours bouge d'au moins 5 pips).
   **Option : étude de la dernière bougie** (`InpUseCandleConfirm`, désactivée par défaut car le pullback exige déjà une bougie de reprise) : il faut une englobante, une pin bar ou une bougie de force dans le sens du trade. Une seule rafale par bougie M5.
   **Filtre RSI :** pas d'achat si le RSI M5 est au-dessus de 70 (déjà trop monté), pas de vente s'il est sous 30 (déjà trop baissé).
   **Il attend la clôture de la bougie** (`InpWaitBarClose`) : aucune décision en cours de bougie.
   **Il analyse le marché comme un trader :**
   - **pics et liquidations** : une bougie anormale (amplitude > 2,5 × ATR ou volume > 2,5 × la moyenne) est classée — liquidation des acheteurs (longue mèche basse), liquidation des vendeurs (longue mèche haute), rehausse brutale, chute brutale — puis le robot fait une pause de 3 bougies ;
   - **volume** : la bougie de signal doit avoir au moins le volume moyen (participation réelle) ;
   - **niveaux** : pas d'achat juste sous le plus haut des 30 dernières bougies (résistance), pas de vente juste au-dessus du plus bas (support), sauf s'il est déjà cassé.
2. **Il ouvre une rafale de 5 positions d'un coup**, toutes dans le même sens. Jamais d'achat et de vente en même temps.
3. **Si l'élan continue**, il ajoute des positions (jusqu'à 10), seulement si le prix a encore avancé de 5 pips en sa faveur. **Il ne rajoute jamais sur une position perdante.**
4. **Chaque position a son stop-loss** dès l'ouverture : 1,5 × l'ATR M5 (il s'adapte à l'agitation du marché).
5. **Il encaisse :**
   - chaque position est fermée dès qu'elle gagne **10 $** ;
   - **toutes** les positions sont fermées dès que leur gain **total** atteint **30 $**.
6. **Le lot grossit avec le solde** : 0,10 lot à 1 000 $, 0,20 à 2 000 $… et rétrécit si le compte baisse.
7. **Objectif du jour :** dès que le résultat du jour atteint **+100** (gains clôturés + positions en cours), il ferme tout et s'arrête jusqu'au lendemain.
8. **Garde-fous :** perte totale possible plafonnée à un % du solde (le robot ouvre moins de positions si besoin), spread maximal, 30 s entre deux entrées, stop du jour à −3 %.

## Installation
1. MT5 : **Fichier → Ouvrir le dossier des données** → `MQL5/Experts/` → y copier `Momentum_M5_Lab.mq5`.
2. Copier les fichiers `.set` dans `MQL5/Presets/`.
3. Navigateur → clic droit sur « Expert Consultants » → **Actualiser**, puis ouvrir le fichier dans MetaEditor et compiler (**F7**).
4. Glisser le robot sur un graphique **BTCUSD** (ou XAUUSD). Dans la fenêtre des paramètres : **Charger** → `Momentum_M5_Lab_BTC_demo.set` (ou **Réinitialiser** pour les valeurs par défaut).
5. Activer **Trading Algo**. L'onglet **Experts** doit afficher `[MomentumLab] Démarrage sur ...`.
6. Fermer les positions des anciennes versions et ne pas faire tourner d'autre robot sur le même compte démo pendant le test.

## Paramètres
| Paramètre | Défaut | Fichier .set | Rôle |
|---|---|---|---|
| `InpAllowReal` | false | false | Autoriser un compte réel |
| `InpMagic` | 555001 | 555001 | Numéro qui identifie les positions du robot |
| `InpVerboseLog` | true | true | Écrit dans le journal pourquoi il n'entre pas (une fois par bougie, sans répétition) |
| `InpPipSize` | 0 (auto) | 0 | Taille d'un pip : or 0,10, BTC 1,00 |
| `InpTF` | M5 | M5 | Bougie suivie |
| `InpStrategy` | Pullback EMA | Pullback EMA | Stratégie d'entrée (Élan, Pullback EMA, VWAP, Bollinger + RSI, Consensus, Sniper) |
| `InpSniperShortOnly` | false | false | Sniper : shorts uniquement |
| `InpSniperStructSL` | true | true | Sniper : stop au-dessus de la mèche de rejet (0,5 à 2 ATR) |
| `InpUseCandleConfirm` | false | false | Bougie de confirmation exigée (true = beaucoup moins de trades) |
| `InpBBPeriod` / `InpBBDeviation` | 20 / 2 | 20 / 2 | Réglages des bandes de Bollinger |
| `InpWaitBarClose` | true | true | Décider seulement à la clôture d'une bougie |
| `InpUseSpikeFilter` | true | true | Détection des pics / liquidations + pause |
| `InpSpikeATR` / `InpSpikeVolMult` | 2,5 / 2,5 | 2,5 / 2,5 | Seuils d'une bougie anormale (amplitude en ATR, volume en × moyenne) |
| `InpSpikePauseBars` | 3 | 3 | Bougies de pause après un pic |
| `InpUseVolumeConfirm` | false | false | Volume de la bougie de signal >= moyenne (true = environ moitié moins de trades) |
| `InpUseRoomCheck` / `InpSRLookback` / `InpMinRoomATR` | true / 30 / 1,0 | true / 30 / 1,0 | Espace minimum avant la résistance ou le support |
| `InpMomentumPips` | 5 | 5 | Mouvement minimum de la bougie pour entrer |
| `InpUseRSIFilter` | true | true | Filtre d'entrée RSI activé |
| `InpRSIPeriod` | 14 | 14 | Période du RSI |
| `InpRSIOverbought` | 70 | 70 | Pas d'achat au-dessus |
| `InpRSIOversold` | 30 | 30 | Pas de vente en dessous |
| `InpMaxSpreadPips` | 0 (auto) | 0 (auto) | Spread maximum accepté. 0 = auto : 25 % de la distance du stop, s'adapte à l'actif |
| `InpCooldownSeconds` | 30 | 30 | Délai entre deux entrées |
| `InpMaxPositions` | 10 | 10 | Positions ouvertes maximum |
| `InpBurstCount` | 5 | 5 | Positions ouvertes d'un coup sur un signal |
| `InpMaxRiskPct` | 10 | **30** | Perte maximale si tous les stops sont touchés, en % du solde |
| `InpAddStepPips` | 5 | 5 | Avance minimale avant un ajout |
| `InpLots` | 0,10 | 0,10 | Lot par position au solde de référence |
| `InpCompound` | true | true | Lot proportionnel au solde |
| `InpCompoundBase` | 1 000 | 1 000 | Solde de référence |
| `InpSLMode` | ATR | ATR | Stop en ATR ou en pips fixes |
| `InpSL_ATR` | 1,5 | 1,5 | Stop = X × ATR |
| `InpATRPeriod` | 14 | 14 | Période de l'ATR |
| `InpStopLossPips` | 30 | 30 | Stop en pips (mode fixe) |
| `InpTakeProfitMoney` | 10 | 10 | Gain qui ferme une position (0 = désactivé) |
| `InpBasketProfitMoney` | 30 | 30 | Gain total qui ferme tout (0 = désactivé) |
| `InpDailyTargetMoney` | 100 | 100 | Objectif du jour : à +100, tout fermer et reprendre le lendemain |
| `InpDailyLossPct` | 3 | 3 | Stop du jour en % du solde |
| `InpMaxTradesPerDay` | 0 | 0 | Trades par jour (0 = illimité) |

## Ordres de grandeur (BTC, 0,10 lot, compte de 1 000 $)
- 100 $ de mouvement du BTC = **10 $** de gain ou de perte par position.
- Stop à ~500 $ du prix d'entrée = **~50 $ de perte** par position (5 % du compte).
- Rafale de 5 positions, tous les stops touchés = **~250 $** (25 %). Avec `InpMaxRiskPct = 10`, le robot n'en ouvre que 2.

## Lire le journal (onglet Experts)
- `ACHAT : 5 position(s) ...` : une rafale, avec le gain si tout gagne et la perte si tout perd.
- `Gain encaissé` / `Gain total ... fermeture` : clôtures en gain.
- `STOP-LOSS touché` : une position perdante.
- `PAS D'ENTRÉE : ...` (avec `InpVerboseLog = true`) : la raison d'un refus.

## Si le robot ne trade pas : lire le panneau en haut à gauche du graphique
Le robot affiche en permanence :
- **Trading algo autorisé** : s'il indique NON, cliquez sur le bouton « Algo Trading » de MT5 (il doit être vert) et cochez « Autoriser le trading algorithmique » dans l'onglet Commun du robot.
- **Dernier prix** : s'il ne bouge plus depuis 10 minutes, le marché est fermé (week-end selon le courtier) ou la connexion est coupée.
- **Dernière décision** : la raison exacte du dernier refus, mise à jour à chaque clôture de bougie M5.
  - « aucun signal ... » : normal, la stratégie attend son scénario ; avec Pullback EMA, comptez souvent **quelques signaux par jour seulement**. Pour plus de trades : `InpStrategy = Élan`.
  - « marge insuffisante » : baissez `InpLots` (ex. 0.01).
  - « spread ... > max » : le spread est trop large en ce moment (souvent la nuit et le week-end).
- Au démarrage, l'onglet Experts affiche un **Diagnostic** : spread, marge d'une position et marge libre.

Autres causes : Stop du jour atteint · plafond de risque · spread trop large · maximum de positions atteint · pas assez d'élan · élan opposé aux positions ouvertes · Trading Algo désactivé · ordinateur en veille ou MT5 fermé · connexion perdue · marge insuffisante.

## Protocole de test
1. **Testeur** (Ctrl+R) : BTCUSD, M5, « Chaque tick basé sur des ticks réels », 3 à 6 mois, dépôt 1 000.
2. Noter : bénéfice net, **drawdown maximal sur fonds propres**, % de trades gagnants, gain moyen et perte moyenne, facteur de profit.
3. **Démo** : plusieurs semaines, au moins 50 à 100 rafales. Regarder la **pire journée**.
4. Changer **un seul réglage à la fois** et noter chaque essai.

## D'où viennent ces stratégies
Ce sont les approches les plus souvent présentées pour le scalping M5 (pullback sur EMA, VWAP, Bollinger + RSI, figures de bougies). Aucune n'a de résultats vérifiés de façon indépendante : les chiffres publiés sur TradingView, MQL5 ou YouTube sont auto-déclarés. Seuls vos propres tests comptent.

## Ce que l'analyse ne voit pas
MT5 ne donne pas les vraies liquidations des plateformes crypto ni le vrai volume échangé : sur un CFD, le « volume » est un nombre de ticks (de variations de prix). Le robot **déduit** une liquidation probable de la forme de la bougie et de l'activité ; ce n'est pas une certitude.

## Limites honnêtes
- Ouvrir 5 positions de 0,10 lot revient à ouvrir **une position de 0,50 lot** : gains et pertes sont multipliés de la même façon.
- Une position fermée à +10 $ avec un stop à −50 $ demande de gagner **plus de 80 %** des trades pour ne pas perdre (avant frais).
- Le spread est payé sur **chaque** position.
- L'élan d'une bougie M5 se retourne souvent : sur un marché sans direction, les rafales touchent leurs stops.
- Les stops ne sont pas garantis : sur un mouvement brutal, ils peuvent être exécutés plus loin.
- Une démo est plus clémente que le réel (exécution, glissement). Un résultat juste positif en démo sera souvent négatif en réel.
