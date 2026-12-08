# BTC_Scalper_Safe — EA MQL5 de scalping BTCUSD (CFD)

> Outil éducatif. **Aucun rendement n'est promis.** Backtest → démo pendant au moins 1 à 3 mois → seulement ensuite, éventuellement, un compte réel avec une petite somme.

## Installation
1. Copier `BTC_Scalper_Safe.mq5` dans `MQL5/Experts/` (Fichier → Ouvrir le dossier des données).
2. L'ouvrir dans MetaEditor et compiler (F7).
3. Glisser l'EA sur un graphique **BTCUSD** (n'importe quelle UT : l'EA utilise ses propres UT) et activer le « Trading algorithmique ».

## Logique
| Étape | Règle |
|---|---|
| Tendance | Clôture M15 au-dessus de l'EMA 50 → achats seulement ; en dessous → ventes seulement |
| Pullback | EMA 9 > EMA 21 (achat) et une des 3 dernières bougies a touché la zone EMA 9/21 |
| Confirmation | Dernière bougie clôturée dans le sens du trade et au-delà de l'EMA 9 |
| Force | ADX ≥ seuil et +DI > −DI (achat) / −DI > +DI (vente) |
| Anticipation | Pas d'entrée si divergence RSI contraire ; clôture au-delà du plus haut/bas des N bougies précédentes |
| Volatilité | 0,5 × moyenne ≤ ATR ≤ 3 × moyenne (100 bougies) |
| Coûts | Spread ≤ 15 % de l'ATR |
| Sorties | SL = 1,5 ATR, TP = 1,5 ATR, break-even à 0,8 R, trailing optionnel, sortie forcée après 12 bougies |

## Paramètres et valeurs par défaut
| Paramètre | Défaut | Justification |
|---|---|---|
| `InpAllowReal` | false | Démarrage impossible sur compte réel tant que vous ne l'avez pas décidé explicitement. |
| `InpMagic` | 20261205 | Identifie les ordres de l'EA, ne touche jamais vos positions manuelles. |
| `InpVerboseLog` | true | Chaque refus est journalisé. Mettre false pendant une optimisation (logs énormes). |
| `InpEntryTF` | M5 | Sur M1 le spread BTC représente souvent 30–60 % de l'ATR : le filtre de spread bloquerait presque tout, et le bruit est maximal. M5 est le compromis réaliste. |
| `InpTrendTF` | M15 | Demandé ; filtre de fond 3× l'UT d'entrée. |
| `InpTrendEMA` | 50 | Standard, demandé. |
| `InpFastEMA` / `InpSlowEMA` | 9 / 21 | Demandé ; zone de pullback classique. |
| `InpPullbackBars` | 3 | Le pullback doit être récent (15 min en M5), sinon le signal est périmé. |
| `InpADXPeriod` / `InpADXMin` | 14 / 20 | 20 = seuil usuel « tendance présente ». 25 = moins de trades, plus sélectif. |
| `InpUseRSIDivergence` / `InpRSIPeriod` / `InpDivLookback` | true / 14 / 20 | Fenêtre de 20 bougies coupée en deux moitiés : assez pour voir deux sommets sans remonter trop loin. |
| `InpUseBreakout` / `InpBreakoutBars` | true / 3 | 3 bougies : avec un pullback de 1–3 bougies, une valeur plus grande rendrait le signal quasi impossible. |
| `InpATRPeriod` / `InpATRAvgPeriod` | 14 / 100 | Standard / demandé. |
| `InpATRMinRatio` | 0.5 | En dessous de la moitié de la volatilité habituelle, le TP est rarement atteint avant la sortie forcée et le spread pèse trop. |
| `InpATRMaxRatio` | 3.0 | Demandé : au-delà, annonces/liquidations, glissements importants. |
| `InpSL_ATR` / `InpTP_ATR` | 1.5 / 1.5 | 1,5 ATR évite d'être sorti par le simple bruit ; ratio 1:1 = minimum demandé. L'EA refuse TP < SL. |
| `InpRiskPercent` | 0.5 | Demandé. 10 pertes d'affilée ≈ −4,9 %. **Plafond codé en dur : 2 %.** |
| `InpCommissionPerLot` | 0 | À renseigner si Bullwaves facture une commission sur votre type de compte : elle est ajoutée à la perte par lot. |
| `InpMaxSpreadPctATR` | 15 | Au-delà de 15 % de l'ATR, le coût d'entrée mange une part trop grande d'un objectif à 1,5 ATR. |
| `InpMaxSlippagePoints` | 300 | Tolérance de glissement à l'ouverture ; vérifier la taille du « point » chez le courtier (souvent 0,01 $ sur BTC → 3 $). |
| `InpBE_R` / `InpBE_LockR` | 0.8 / 0.1 | Demandé ; le SL est placé à entrée + 0,1 R pour couvrir les frais (un BE « pile » finit souvent légèrement négatif). |
| `InpUseTrailing` / `InpTrail_ATR` | false / 1.0 | Désactivé par défaut : avec un TP à 1,5 ATR il apporte peu ; à tester séparément. |
| `InpMaxBarsInTrade` | 12 | 1 h en M5 : un scalp qui n'avance pas est sorti. |
| `InpDailyLossPct` | 2.0 | Demandé (calculé sur le résultat clôturé du jour, heure serveur). |
| `InpMaxConsecLosses` | 3 | Demandé (remis à zéro chaque jour). |
| `InpMaxTradesPerDay` | 10 | Limite le surtrading et les frais. |

## Garde-fous codés
- Refus de démarrage sur compte réel sauf `InpAllowReal = true` (sauf dans le testeur).
- Paramètres dangereux refusés au démarrage (risque > 2 %, TP < SL, etc.).
- Lot = risque / perte par lot (via `SYMBOL_TRADE_TICK_VALUE` / `SYMBOL_TRADE_TICK_SIZE`, recoupé avec `OrderCalcProfit`, valeur la plus prudente retenue), arrondi **vers le bas** ; si le lot minimum dépasse le risque → pas de trade.
- Base du risque = min(solde, fonds propres).
- SL et TP envoyés avec l'ordre. Si une position se retrouve sans SL, l'EA en pose un immédiatement, ou la clôture.
- Une seule position (par magique et symbole), aucune martingale, grille ni moyenne à la baisse.
- Contrôle de marge, de stops level et freeze level.

## Protocole de backtest (testeur de stratégie MT5)
1. **Données** : connecté au serveur démo Bullwaves, ouvrir BTCUSD et laisser le terminal télécharger l'historique. Vérifier dans le testeur que les ticks réels existent pour toute la période (sinon le rapport indique « qualité de l'historique » < 100 %).
2. **Réglages** : Expert = BTC_Scalper_Safe ; Symbole = BTCUSD ; Modélisation = **« Chaque tick basé sur des ticks réels »** ; Retard = « Délai aléatoire » ; dépôt = celui prévu en démo (ex. 1 000 ou 10 000 USD) ; levier = celui du compte.
3. **Période** : au moins **24 mois**, couvrant hausse, baisse et range. Découpage :
   - In-sample (réglage) : les 18 premiers mois.
   - Out-of-sample (validation) : les 6 derniers mois, **sans retoucher les paramètres**.
4. **Critères d'acceptation** (sur l'out-of-sample comme sur l'in-sample) :
   - Facteur de profit > 1,3
   - Drawdown relatif max (fonds propres) < 10 %
   - Au moins 100 trades (sinon le résultat n'est pas exploitable statistiquement)
   - Ajouts recommandés : pas plus de 30 % du profit total sur un seul mois ; espérance par trade > 2 × le coût moyen (spread + commission).
5. **Robustesse** : faire varier un paramètre à la fois (ADX 18/20/25, SL 1,2/1,5/2,0 ATR, M1 vs M5). Si le résultat s'effondre avec un petit changement, la stratégie est sur-optimisée : ne pas la retenir. Éviter l'optimisation génétique massive (elle trouve toujours un réglage « parfait » sur le passé).
6. **Stress** : relancer avec un spread fixe plus large (ex. 1,5 × le spread moyen) pour simuler de moins bonnes conditions.
7. **Démo** : au moins 1 à 3 mois / 100 trades. Comparer facteur de profit, spread et glissement réels au backtest. Un écart important = arrêter et analyser.

## Limites honnêtes — quand la stratégie perdra
- **Coûts** : avec un ratio 1:1, il faut gagner nettement plus de 50 % des trades **après** spread et commission. Les spreads CFD BTC sont élevés ; c'est la cause d'échec n°1 des scalpers BTC.
- **Range / marché sans direction** : l'EMA 50 M15 change de côté sans cesse, les pullbacks deviennent des retournements → série de petites pertes (limitée à 3 par jour).
- **Retournements brutaux et mèches** (liquidations, annonces macro, ETF, actualité crypto) : le SL peut être exécuté **plus loin** que prévu (glissement). Le stop-loss d'un CFD n'est pas garanti : la perte réelle peut dépasser 0,5 %.
- **Week-end et maintenance** : liquidité faible, spreads élargis, éventuelles coupures de cotation chez le courtier → écarts de prix à la réouverture.
- **Tendance très forte sans pullback** : l'EA ne trouve pas d'entrée et rate le mouvement (par conception).
- **Filtre de divergence** : indicateur approximatif ; il bloque parfois de bons trades et laisse passer des fins de mouvement.
- **Indicateurs retardés** : EMA, ADX et ATR décrivent le passé. Tous les filtres réunis ne sont que des **indices**.
- **Backtest ≠ réel** : le testeur ne reproduit pas parfaitement le glissement, les requotes ni les spreads réels aux moments de stress. Les frais de financement (swap) ne s'appliquent que si une position passe l'heure de rollover (rare grâce à la sortie forcée, mais possible).
- **Limite journalière** : basée sur le résultat clôturé ; une perte exceptionnelle (glissement) peut la dépasser sur un seul trade.

## Points de la demande à nuancer
- **« Ne jamais perdre gros »** : l'EA limite fortement le risque, mais ne peut pas le garantir (glissement, gap, panne de connexion/VPS). Le vrai plafond est le capital que vous acceptez de perdre.
- **« Beaucoup de petits gains » + ratio 1:1** : ce profil est fragile face aux coûts. Si les tests montrent un taux de réussite insuffisant, préférer un TP plus grand (ex. 2 ATR) avec moins de trades plutôt que d'augmenter la fréquence.
- **M1** : déconseillé sur BTC CFD à cause du spread ; garder M5 sauf si vos mesures montrent un spread très faible.
- **Facteur de profit > 1,3 sur 100 trades** : c'est un minimum, pas une preuve. Seule la validation hors échantillon puis en démo a de la valeur.
