//+------------------------------------------------------------------+
//|                                                 Gold_HFT_Lab.mq5 |
//|   Scalper « haute fréquence » sur l'or (XAUUSD) : décision à     |
//|   chaque tick, positions de quelques secondes à 2 minutes.        |
//|   LABORATOIRE À RISQUE ÉLEVÉ : compte démo / testeur uniquement. |
//+------------------------------------------------------------------+
#property copyright   "Laboratoire démo"
#property version     "1.00"
#property description "Scalper haute fréquence sur l'or : entre sur les accélérations de quelques secondes."
#property description "Risque élevé. Refuse un compte réel sauf InpAllowReal = true."

#include <Trade\Trade.mqh>

enum ENUM_HFT_MODE
  {
   HFT_MOMENTUM = 0,   // Élan : suivre l'accélération (acheter une poussée haussière)
   HFT_FADE     = 1,   // Contre-tendance : parier sur le retour (vendre une poussée haussière)
   HFT_FLIP     = 2    // Retournement : suit la bougie (vend si elle baisse, achète si elle monte) et se retourne avec elle
  };

//====================================================================
//                         PARAMÈTRES
//====================================================================
input group "=== Sécurité ==="
input bool          InpAllowReal          = false;   // Autoriser un compte RÉEL (false = démo/testeur uniquement)
input ulong         InpMagic              = 909001;  // Numéro magique
input bool          InpVerboseLog         = true;    // Écrire les refus dans le Journal (sans répétition)

input group "=== Détection, à chaque tick ==="
input ENUM_HFT_MODE InpMode               = HFT_MOMENTUM; // Mode d'entrée
input int           InpWindowSec          = 5;       // Fenêtre d'observation (secondes)
input double        InpTriggerPrice       = 0.50;    // Mouvement minimum du cours dans la fenêtre (en $ sur le prix de l'or)
input int           InpMinTicks           = 6;       // Nombre minimum de ticks dans la fenêtre (activité réelle)
input bool          InpUseTrendFilter     = false;    // Mode Élan : seulement dans le sens de l'EMA M1
input int           InpTrendEMA           = 20;      // Période de l'EMA M1
input bool          InpUseRSIFilter       = true;    // Mode Élan : pas d'achat en haut d'un emballement (RSI M1 trop haut), ni de vente en bas
input double        InpRSIMax             = 75.0;    // Pas d'ACHAT si le RSI M1 (14) est au-dessus
input double        InpRSIMin             = 25.0;    // Pas de VENTE si le RSI M1 (14) est en dessous
input double        InpMaxSpreadPrice     = 0.40;    // Spread maximum (en $ sur le prix de l'or)

input group "=== Mode Retournement (suivre la bougie en cours) ==="
input ENUM_TIMEFRAMES InpFlipTF           = PERIOD_M1; // Bougie suivie
input double        InpFlipTrigger        = 0.30;    // La bougie doit avoir bougé de X $ depuis son ouverture pour donner un sens
input int           InpFlipMinSec         = 10;      // Délai minimum entre deux retournements (évite les allers-retours sur un tick)

input group "=== Perte maximum par position ==="
input double        InpMaxLossMoney       = 1.0;     // Perte max par position, en devise du compte (0 = désactivé). Le lot est réduit si besoin.

input group "=== Sorties (en $ sur le prix de l'or : 1 $ = 10 $ de gain/perte pour 0,10 lot) ==="
input double        InpTPPrice            = 1.20;    // Objectif (take profit)
input double        InpSLPrice            = 0.80;    // Stop-loss
input double        InpBEStart            = 0.40;    // Sécurisation : dès +X $ sur le prix, stop déplacé au prix d'entrée (0 = désactivé)
input double        InpBELock             = 0.10;    // ...plus X $ au-delà de l'entrée, pour couvrir les frais
input double        InpTrailStart         = 0.80;    // Stop suiveur activé dès +X $ sur le prix
input double        InpTrailDist          = 0.40;    // Distance du stop suiveur
input int           InpMaxHoldSec         = 120;     // Fermeture forcée après X secondes
input double        InpCloseMoney         = 0.0;     // Fermer une position dès +X devise du compte (0 = désactivé)

input group "=== Positions ==="
input double        InpLots               = 0.10;    // Lot par position
input bool          InpCompound           = false;   // Faire grossir le lot avec le solde
input double        InpCompoundBase       = 1000.0;  // Solde de référence pour InpLots
input int           InpMaxPositions       = 3;       // Positions ouvertes max (toutes dans le même sens)
input int           InpCooldownSec        = 5;       // Délai minimum entre deux entrées (secondes)
input double        InpWinStreakMult      = 1.5;     // Après chaque trade gagnant : lot × X (1 = désactivé). Retour au lot de base après une perte.
input double        InpMaxLotMult         = 3.0;     // Plafond : jamais plus de X fois le lot de base

input group "=== Limites ==="
input double        InpDailyTargetMoney   = 100.0;   // Objectif du jour : tout fermer et arrêter jusqu'au lendemain (0 = désactivé)
input double        InpDailyLossPct       = 10.0;    // Stop du jour à -X % du solde de début de journée (0 = désactivé)
input int           InpMaxTradesPerDay    = 0;       // Trades max par jour (0 = illimité)
input int           InpMaxConsecLosses    = 5;       // Pause après N pertes d'affilée (0 = désactivé)
input int           InpPauseMinutes       = 30;      // Durée de cette pause (minutes)
input bool          InpUseHours           = true;   // Trader seulement entre deux heures (heure du SERVEUR)
input int           InpStartHour          = 9;       // Heure serveur de début
input int           InpEndHour            = 18;      // Heure serveur de fin

//====================================================================
//                      VARIABLES GLOBALES
//====================================================================
CTrade   g_trade;
int      g_hEMA = INVALID_HANDLE;
int      g_hRSI = INVALID_HANDLE;
int      g_consecWins = 0;          // gains d'affilée (pour augmenter le lot)
datetime g_lastFlip = 0;
//--- Compteurs du jour : ce que le robot a VU, pas seulement ce qu'il a tradé
datetime g_cntDay = 0;
int      g_prevPush = 0;
int      g_seenUp = 0, g_seenDn = 0;          // poussées haussières / baissières détectées
int      g_skipTrendBuy = 0, g_skipTrendSell = 0;   // ignorées car contre la tendance
int      g_skipRSIBuy = 0, g_skipRSISell = 0;       // ignorées car marché déjà emballé
datetime g_lastEntry = 0;
datetime g_stopDay = 0;            // jour où l'objectif / le stop du jour a été atteint
string   g_stopWhy = "";
string   g_lastRefusal = "";
string   g_status = "démarrage...";
datetime g_statusTime = 0;
double   g_lastMove = 0.0;         // mouvement mesuré dans la fenêtre
int      g_lastTicks = 0;

struct DayStats
  {
   double pnl;        // résultat clôturé du jour (commissions et swaps inclus)
   int    trades;
   int    wins;
   int    losses;
   double sumWin;
   double sumLoss;
   int    consecLosses;
   int    consecWins;
   datetime lastLoss;
   int    buys, buyWins;  double buyNet;     // positions ACHAT clôturées
   int    sells, sellWins; double sellNet;   // positions VENTE clôturées
  };

//====================================================================
void Log(const string msg) { Print("[GoldHFT] ", msg); }

void Refuse(const string msg)
  {
   g_status = "PAS D'ENTRÉE : " + msg;
   g_statusTime = TimeCurrent();
   if(!InpVerboseLog || msg == g_lastRefusal)
      return;
   g_lastRefusal = msg;
   Print("[GoldHFT] PAS D'ENTRÉE : ", msg);
  }

datetime DayStart(const datetime t) { return (datetime)((long)t - ((long)t % 86400)); }

double NormalizePrice(const double p)
  {
   double ts = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   if(ts <= 0.0)
      return NormalizeDouble(p, _Digits);
   return NormalizeDouble(MathRound(p / ts) * ts, _Digits);
  }

double NormalizeLot(double lots)
  {
   double mn = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double mx = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double st = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   if(st <= 0.0) st = 0.01;
   lots = MathFloor(lots / st + 1e-9) * st;
   if(lots < mn) lots = mn;
   if(lots > mx) lots = mx;
   return NormalizeDouble(lots, 2);
  }

double CurrentLots()
  {
   double lots = InpLots;
   if(InpCompound && InpCompoundBase > 0.0)
      lots = InpLots * AccountInfoDouble(ACCOUNT_BALANCE) / InpCompoundBase;
   //--- Lot qui grandit avec les gains d'affilée (jamais après une perte : ce n'est pas une martingale)
   if(InpWinStreakMult > 1.0 && g_consecWins > 0)
      lots *= MathMin(MathPow(InpWinStreakMult, g_consecWins), MathMax(InpMaxLotMult, 1.0));
   return NormalizeLot(lots);
  }

//--- Gain/perte (devise du compte) pour un mouvement de « move » $ sur le prix, pour « lots »
double MoneyForMove(const double move, const double lots)
  {
   double p = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double profit = 0.0;
   if(p > 0.0 && OrderCalcProfit(ORDER_TYPE_BUY, _Symbol, lots, p, p + move, profit))
      return MathAbs(profit);
   double tv = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   double ts = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   return (ts > 0.0) ? move / ts * tv * lots : 0.0;
  }

//--- Statistiques du jour (heure serveur), uniquement pour ce robot et ce symbole
void GetDayStats(DayStats &s)
  {
   s.pnl = 0.0; s.trades = 0; s.wins = 0; s.losses = 0;
   s.sumWin = 0.0; s.sumLoss = 0.0; s.consecLosses = 0; s.consecWins = 0; s.lastLoss = 0;
   s.buys = 0; s.buyWins = 0; s.buyNet = 0.0; s.sells = 0; s.sellWins = 0; s.sellNet = 0.0;
   datetime now = TimeCurrent();
   if(!HistorySelect(DayStart(now), now + 60))
      return;
   int total = HistoryDealsTotal();
   bool streakOpen = true, winStreakOpen = true;
   for(int i = total - 1; i >= 0; i--)          // du plus récent au plus ancien
     {
      ulong d = HistoryDealGetTicket(i);
      if(d == 0) continue;
      if((ulong)HistoryDealGetInteger(d, DEAL_MAGIC) != InpMagic) continue;
      if(HistoryDealGetString(d, DEAL_SYMBOL) != _Symbol) continue;
      double res = HistoryDealGetDouble(d, DEAL_PROFIT) + HistoryDealGetDouble(d, DEAL_SWAP) +
                   HistoryDealGetDouble(d, DEAL_COMMISSION);
      s.pnl += res;
      long entry = HistoryDealGetInteger(d, DEAL_ENTRY);
      if(entry != DEAL_ENTRY_OUT && entry != DEAL_ENTRY_OUT_BY)
         continue;
      s.trades++;
      //--- une sortie de type VENTE ferme un ACHAT, et inversement
      if(HistoryDealGetInteger(d, DEAL_TYPE) == DEAL_TYPE_SELL)
        { s.buys++;  s.buyNet  += res; if(res >= 0.0) s.buyWins++; }
      else
        { s.sells++; s.sellNet += res; if(res >= 0.0) s.sellWins++; }
      if(res >= 0.0)
        {
         s.wins++;
         s.sumWin += res;
         streakOpen = false;
         if(winStreakOpen)
            s.consecWins++;
        }
      else
        {
         s.losses++;
         s.sumLoss += res;
         winStreakOpen = false;
         if(s.lastLoss == 0)
            s.lastLoss = (datetime)HistoryDealGetInteger(d, DEAL_TIME);
         if(streakOpen)
            s.consecLosses++;
        }
     }
  }

//--- Positions de ce robot : nombre, sens, gain latent total
int MyPositions(int &dir, double &floating)
  {
   int n = 0;
   dir = 0;
   floating = 0.0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong t = PositionGetTicket(i);
      if(t == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagic) continue;
      n++;
      dir = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) ? +1 : -1;
      floating += PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
     }
   return n;
  }

void CloseAll(const string why)
  {
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong t = PositionGetTicket(i);
      if(t == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagic) continue;
      g_trade.PositionClose(t);
     }
   Log("Fermeture de toutes les positions : " + why);
  }

//--- Gestion de chaque position : gain en devise, durée max, stop suiveur
void ManagePositions()
  {
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double minDist = (double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) * _Point;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong t = PositionGetTicket(i);
      if(t == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagic) continue;

      bool   isBuy  = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
      double open   = PositionGetDouble(POSITION_PRICE_OPEN);
      double sl     = PositionGetDouble(POSITION_SL);
      double tp     = PositionGetDouble(POSITION_TP);
      double profit = PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
      long   age    = (long)(TimeCurrent() - (datetime)PositionGetInteger(POSITION_TIME));

      if(InpMaxLossMoney > 0.0 && profit <= -InpMaxLossMoney)
        {
         if(g_trade.PositionClose(t))
            Log(StringFormat("Perte max atteinte : position fermée à %.2f (limite -%.2f).", profit, InpMaxLossMoney));
         continue;
        }
      if(InpCloseMoney > 0.0 && profit >= InpCloseMoney)
        {
         if(g_trade.PositionClose(t))
            Log(StringFormat("Gain encaissé : +%.2f", profit));
         continue;
        }
      if(InpMaxHoldSec > 0 && age >= InpMaxHoldSec)
        {
         if(g_trade.PositionClose(t))
            Log(StringFormat("Durée max (%d s) : position fermée à %.2f", InpMaxHoldSec, profit));
         continue;
        }
      double gain = isBuy ? bid - open : open - ask;

      //--- Sécurisation (break-even) : une fois en gain, le stop passe au prix d'entrée + InpBELock
      if(InpBEStart > 0.0 && gain >= InpBEStart)
        {
         double beSL  = NormalizePrice(isBuy ? open + InpBELock : open - InpBELock);
         bool   needs = isBuy ? (sl == 0.0 || sl < beSL - _Point / 2.0) : (sl == 0.0 || sl > beSL + _Point / 2.0);
         bool   okBE  = isBuy ? (bid - beSL > minDist) : (beSL - ask > minDist);
         if(needs && okBE && g_trade.PositionModify(t, beSL, tp))
           {
            Log(StringFormat("Position sécurisée : stop déplacé à %.2f (entrée %.2f %+.2f $). Elle ne peut plus perdre, sauf glissement.",
                             beSL, open, InpBELock));
            sl = beSL;
           }
        }
      if(InpTrailStart > 0.0 && gain >= InpTrailStart)
        {
         double newSL = NormalizePrice(isBuy ? bid - InpTrailDist : ask + InpTrailDist);
         bool better = isBuy ? (sl == 0.0 || newSL > sl + _Point) : (sl == 0.0 || newSL < sl - _Point);
         bool legal  = isBuy ? (bid - newSL > minDist) : (newSL - ask > minDist);
         if(better && legal)
            g_trade.PositionModify(t, newSL, tp);
        }
     }
  }

//====================================================================
//                        PANNEAU D'ÉTAT
//====================================================================
void ShowStatus()
  {
   DayStats s;
   GetDayStats(s);
   int dir; double floating;
   int n = MyPositions(dir, floating);
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID), ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   string cur = AccountInfoString(ACCOUNT_CURRENCY);
   double winRate = (s.trades > 0) ? 100.0 * s.wins / s.trades : 0.0;
   double avgWin  = (s.wins > 0) ? s.sumWin / s.wins : 0.0;
   double avgLoss = (s.losses > 0) ? s.sumLoss / s.losses : 0.0;
   bool algo = (bool)TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) && (bool)MQLInfoInteger(MQL_TRADE_ALLOWED);
   Comment(StringFormat("GoldHFT | %s | mode : %s | lot %.2f\n"
                        "Trading algo autorisé : %s | heure serveur %s\n"
                        "Spread : %.2f $ (max %.2f) | mouvement sur %d s : %+.2f $ en %d ticks (seuil %.2f)\n"
                        "Positions : %d/%d, en cours %.2f %s\n"
                        "Jour : %.2f %s | %d trades, %.0f %% gagnants | gain moyen %.2f, perte moyenne %.2f | RÉSULTAT MOYEN PAR TRADE : %+.2f\n"
                        "Achats : %d (%.0f %% gagnants, net %.2f) | Ventes : %d (%.0f %% gagnants, net %.2f)\n"
                        "Poussées vues : %d haussières, %d baissières | ignorées contre la tendance : %d achats, %d ventes | ignorées (RSI emballé) : %d achats, %d ventes\n"
                        "Dernière décision (%s) : %s",
                        _Symbol, (InpMode == HFT_MOMENTUM ? "Élan" : (InpMode == HFT_FADE ? "Contre-tendance" : "Retournement (suit la bougie)")), CurrentLots(),
                        (algo ? "OUI" : "NON (bouton Algo Trading !)"), TimeToString(TimeCurrent(), TIME_SECONDS),
                        ask - bid, InpMaxSpreadPrice, InpWindowSec, g_lastMove, g_lastTicks, InpTriggerPrice,
                        n, InpMaxPositions, floating, cur,
                        s.pnl, cur, s.trades, winRate, avgWin, avgLoss, (s.trades > 0 ? s.pnl / s.trades : 0.0),
                        s.buys, (s.buys > 0 ? 100.0 * s.buyWins / s.buys : 0.0), s.buyNet,
                        s.sells, (s.sells > 0 ? 100.0 * s.sellWins / s.sells : 0.0), s.sellNet,
                        g_seenUp, g_seenDn, g_skipTrendBuy, g_skipTrendSell, g_skipRSIBuy, g_skipRSISell,
                        (g_statusTime > 0 ? TimeToString(g_statusTime, TIME_SECONDS) : "-"), g_status));
  }

void OnTimer() { ShowStatus(); }

//====================================================================
int OnInit()
  {
   bool inTester = (bool)MQLInfoInteger(MQL_TESTER);
   ENUM_ACCOUNT_TRADE_MODE mode = (ENUM_ACCOUNT_TRADE_MODE)AccountInfoInteger(ACCOUNT_TRADE_MODE);
   if(!inTester && mode == ACCOUNT_TRADE_MODE_REAL && !InpAllowReal)
     {
      Log("ARRÊT : compte RÉEL détecté et InpAllowReal = false. Ce robot est un laboratoire à risque élevé.");
      return INIT_FAILED;
     }
   if(InpWindowSec < 1 || InpTriggerPrice <= 0.0 || InpMinTicks < 1 || InpTPPrice <= 0.0 || InpSLPrice <= 0.0 ||
      InpLots <= 0.0 || InpMaxPositions < 1 || InpTrailDist <= 0.0 || InpMaxSpreadPrice <= 0.0 ||
      InpBEStart < 0.0 || InpBELock < 0.0 || (InpBEStart > 0.0 && InpBELock >= InpBEStart))
     {
      Log("Paramètres invalides (valeurs strictement positives attendues).");
      return INIT_PARAMETERS_INCORRECT;
     }
   string s = _Symbol;
   StringToUpper(s);
   if(StringFind(s, "XAU") < 0 && StringFind(s, "GOLD") < 0)
      Log("ATTENTION : ce robot est réglé pour l'or (XAUUSD). Sur " + _Symbol + ", les distances en $ ne conviennent probablement pas.");

   g_hEMA = iMA(_Symbol, PERIOD_M1, InpTrendEMA, 0, MODE_EMA, PRICE_CLOSE);
   g_hRSI = iRSI(_Symbol, PERIOD_M1, 14, PRICE_CLOSE);
   if(g_hEMA == INVALID_HANDLE || g_hRSI == INVALID_HANDLE)
     {
      Log("Impossible de créer l'EMA M1.");
      return INIT_FAILED;
     }
   g_trade.SetExpertMagicNumber(InpMagic);
   g_trade.SetDeviationInPoints(30);
   g_trade.SetTypeFillingBySymbol(_Symbol);
   g_trade.LogLevel(LOG_LEVEL_ERRORS);

   double lots = CurrentLots();
   string cur  = AccountInfoString(ACCOUNT_CURRENCY);
   double ask  = SymbolInfoDouble(_Symbol, SYMBOL_ASK), bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double m1 = 0.0;
   if(ask > 0.0)
      OrderCalcMargin(ORDER_TYPE_BUY, _Symbol, lots, ask, m1);
   Log(StringFormat("Démarrage sur %s | lot %.2f | 1 $ de mouvement = %.2f %s | objectif %.2f $ (≈ +%.2f %s), stop %.2f $ (≈ -%.2f %s)",
                    _Symbol, lots, MoneyForMove(1.0, lots), cur, InpTPPrice, MoneyForMove(InpTPPrice, lots), cur,
                    InpSLPrice, MoneyForMove(InpSLPrice, lots), cur));
   Log(StringFormat("Diagnostic : spread actuel %.2f $ | marge pour 1 position = %.2f %s | marge libre %.2f %s",
                    ask - bid, m1, cur, AccountInfoDouble(ACCOUNT_MARGIN_FREE), cur));
   if(InpTPPrice < 3.0 * (ask - bid))
      Log("ATTENTION : l'objectif fait moins de 3 fois le spread actuel : le coût d'entrée mange une grande part du gain.");
   if(InpSLPrice > InpTPPrice)
      Log(StringFormat("Rappel : stop (%.2f) > objectif (%.2f) -> il faut gagner plus de %.0f %% des trades pour ne pas perdre (hors frais).",
                       InpSLPrice, InpTPPrice, 100.0 * InpSLPrice / (InpSLPrice + InpTPPrice)));
   if(InpBEStart > 0.0)
      Log(StringFormat("Sécurisation active : dès +%.2f $ sur le prix, le stop passe à l'entrée +%.2f $.", InpBEStart, InpBELock));
   EventSetTimer(1);
   ShowStatus();
   return INIT_SUCCEEDED;
  }

void OnDeinit(const int reason)
  {
   EventKillTimer();
   Comment("");
   if(g_hEMA != INVALID_HANDLE)
      IndicatorRelease(g_hEMA);
   if(g_hRSI != INVALID_HANDLE)
      IndicatorRelease(g_hRSI);
   Log("EA arrêté.");
  }

//====================================================================
//              OUVERTURE D'UNE POSITION (tous les modes)
//====================================================================
//--- Stop et lot pour que la perte au stop ne dépasse pas InpMaxLossMoney
bool StopAndLots(const double spread, double &slDist, double &lots, string &note)
  {
   double minDist = MathMax((double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL),
                            (double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_FREEZE_LEVEL)) * _Point;
   lots   = CurrentLots();
   slDist = InpSLPrice;
   note   = "";
   if(InpMaxLossMoney > 0.0)
     {
      double perUnit = MoneyForMove(1.0, 1.0);     // gain/perte pour 1 $ de mouvement et 1 lot
      if(perUnit <= 0.0)
        {
         note = "valeur du lot inconnue";
         return false;
        }
      double room = 2.0 * spread + minDist;        // le stop doit laisser au moins 2 spreads de marge
      double d = InpMaxLossMoney / (lots * perUnit);
      if(d < room)
        {
         double st = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP), mn = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
         if(st <= 0.0) st = 0.01;
         double fit = MathFloor(InpMaxLossMoney / (room * perUnit) / st + 1e-9) * st;
         if(fit < mn)
           {
            note = StringFormat("même au lot minimum (%.2f), une perte de %.2f max laisse un stop de %.2f $, plus petit que 2 spreads (%.2f $). Augmentez InpMaxLossMoney.",
                                mn, InpMaxLossMoney, InpMaxLossMoney / (mn * perUnit), 2.0 * spread);
            return false;
           }
         note = StringFormat("lot réduit de %.2f à %.2f pour ne pas perdre plus de %.2f", lots, fit, InpMaxLossMoney);
         lots = NormalizeDouble(fit, 2);
         d = InpMaxLossMoney / (lots * perUnit);
        }
      slDist = MathMin(InpSLPrice, d);
     }
   if(slDist <= minDist + spread || InpTPPrice <= minDist)
     {
      note = StringFormat("stop/objectif trop proches pour le courtier (distance minimale %.2f $ + spread %.2f $)", minDist, spread);
      return false;
     }
   return true;
  }

bool OpenTrade(const int signal, const string why)
  {
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID), ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double slDist, lots;
   string note;
   if(!StopAndLots(ask - bid, slDist, lots, note))
     {
      Refuse(note + ".");
      return false;
     }
   double entry = (signal > 0) ? ask : bid;
   double sl = NormalizePrice(signal > 0 ? entry - slDist : entry + slDist);
   double tp = NormalizePrice(signal > 0 ? entry + InpTPPrice : entry - InpTPPrice);

   //--- Marge (on garde au moins la moitié de la marge libre)
   double margin = 0.0;
   if(!OrderCalcMargin(signal > 0 ? ORDER_TYPE_BUY : ORDER_TYPE_SELL, _Symbol, lots, entry, margin) ||
      margin > 0.5 * AccountInfoDouble(ACCOUNT_MARGIN_FREE))
     {
      Refuse(StringFormat("marge insuffisante : %.2f demandés, marge libre %.2f. Baissez InpLots.",
                          margin, AccountInfoDouble(ACCOUNT_MARGIN_FREE)));
      return false;
     }
   bool ok = (signal > 0) ? g_trade.Buy(lots, _Symbol, 0.0, sl, tp, "GoldHFT")
                          : g_trade.Sell(lots, _Symbol, 0.0, sl, tp, "GoldHFT");
   g_lastEntry = TimeCurrent();
   if(!ok)
     {
      Log(StringFormat("Ordre refusé (code %u : %s)", g_trade.ResultRetcode(), g_trade.ResultRetcodeDescription()));
      return false;
     }
   double fill = g_trade.ResultPrice();
   g_status = StringFormat("%s %.2f lot : %s", (signal > 0 ? "ACHAT" : "VENTE"), lots, why);
   g_statusTime = TimeCurrent();
   Log(StringFormat("%s %.2f lot à %.2f (demandé %.2f, glissement %+.2f $) | SL %.2f (perte max ≈ %.2f) | TP %.2f | %s%s",
                    (signal > 0 ? "ACHAT" : "VENTE"), lots, fill, entry, (fill > 0.0 ? (signal > 0 ? fill - entry : entry - fill) : 0.0),
                    sl, MoneyForMove(slDist, lots), tp, why, (note != "" ? " | " + note : "")));
   return true;
  }

//====================================================================
//     MODE RETOURNEMENT : suivre la bougie en cours et se retourner avec elle
//====================================================================
void FlipTick(const int count, const int dir, const DayStats &s)
  {
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID), ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double o = iOpen(_Symbol, InpFlipTF, 0);
   if(o <= 0.0)
      return;
   double move = bid - o;
   g_lastMove  = move;
   int cdir = (move >= InpFlipTrigger) ? +1 : (move <= -InpFlipTrigger ? -1 : 0);
   string sens = (cdir > 0) ? "en HAUSSE" : "en BAISSE";
   if(cdir == 0)
     {
      g_status = StringFormat("bougie %s sans direction nette (%+.2f $, seuil %.2f) : on garde ce qu'on a",
                              EnumToString(InpFlipTF), move, InpFlipTrigger);
      g_statusTime = TimeCurrent();
      return;
     }

   //--- La bougie part dans l'autre sens : on coupe tout et on se retourne
   int n = count;
   if(n > 0 && cdir != dir)
     {
      if(TimeCurrent() - g_lastFlip < InpFlipMinSec)
         return;
      CloseAll(StringFormat("RETOURNEMENT : la bougie part %s (%+.2f $), on coupe les %s pour limiter la perte",
                            sens, move, (dir > 0 ? "achats" : "ventes")));
      g_lastFlip = TimeCurrent();
      n = 0;
     }

   //--- Conditions communes
   if(ask - bid > InpMaxSpreadPrice)
     {
      Refuse(StringFormat("spread %.2f $ > max %.2f $.", ask - bid, InpMaxSpreadPrice));
      return;
     }
   if(InpUseHours)
     {
      MqlDateTime dt;
      TimeToStruct(TimeCurrent(), dt);
      if(dt.hour < InpStartHour || dt.hour >= InpEndHour)
        {
         Refuse(StringFormat("hors des heures choisies (%dh-%dh serveur).", InpStartHour, InpEndHour));
         return;
        }
     }
   if(InpMaxTradesPerDay > 0 && s.trades >= InpMaxTradesPerDay)
     {
      Refuse("nombre max de trades du jour atteint.");
      return;
     }
   if(InpMaxConsecLosses > 0 && s.consecLosses >= InpMaxConsecLosses &&
      TimeCurrent() - s.lastLoss < (long)InpPauseMinutes * 60)
     {
      Refuse(StringFormat("%d pertes d'affilée : pause jusqu'à %s.", s.consecLosses,
                          TimeToString(s.lastLoss + InpPauseMinutes * 60, TIME_MINUTES)));
      return;
     }

   string why = StringFormat("bougie %s %s de %+.2f $ depuis son ouverture", EnumToString(InpFlipTF), sens, move);
   if(n == 0)
     {
      if(OpenTrade(cdir, why))
         g_lastFlip = TimeCurrent();
      return;
     }

   //--- Même sens : ajouter une position seulement si TOUTES les positions ouvertes sont en gain
   if(n >= InpMaxPositions || TimeCurrent() - g_lastEntry < InpCooldownSec)
      return;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong t = PositionGetTicket(i);
      if(t == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagic) continue;
      if(PositionGetDouble(POSITION_PROFIT) <= 0.0)
        {
         g_status = "ajout refusé : une position n'est pas encore en gain (jamais d'ajout en perte)";
         g_statusTime = TimeCurrent();
         return;
        }
     }
   OpenTrade(cdir, why + StringFormat(", ajout n°%d (positions précédentes en gain)", n + 1));
  }

//====================================================================
void OnTick()
  {
   MqlTick tk;
   if(!SymbolInfoTick(_Symbol, tk) || tk.bid <= 0.0 || tk.ask <= 0.0)
      return;
   double bid = tk.bid, ask = tk.ask;

   //--- 1. Gestion des positions ouvertes (à chaque tick)
   ManagePositions();

   int dir; double floating;
   int count = MyPositions(dir, floating);
   DayStats s;
   GetDayStats(s);
   g_consecWins = s.consecWins;
   datetime today = DayStart(TimeCurrent());

   //--- 2. Objectif et stop du jour (résultat clôturé + en cours)
   if(g_stopDay == today)
     {
      if(count > 0)
         CloseAll(g_stopWhy);
      Refuse(g_stopWhy + " Reprise demain.");
      return;
     }
   double startBalance = AccountInfoDouble(ACCOUNT_BALANCE) - s.pnl;
   if(InpDailyTargetMoney > 0.0 && s.pnl + floating >= InpDailyTargetMoney)
     {
      g_stopDay = today;
      g_stopWhy = StringFormat("OBJECTIF DU JOUR ATTEINT (%.2f >= %.2f).", s.pnl + floating, InpDailyTargetMoney);
      Log(g_stopWhy);
      CloseAll(g_stopWhy);
      return;
     }
   if(InpDailyLossPct > 0.0 && s.pnl + floating <= -InpDailyLossPct / 100.0 * startBalance)
     {
      g_stopDay = today;
      g_stopWhy = StringFormat("STOP DU JOUR (%.2f, limite -%.1f %%).", s.pnl + floating, InpDailyLossPct);
      Log(g_stopWhy);
      CloseAll(g_stopWhy);
      return;
     }

   //--- Mode Retournement : logique dédiée
   if(InpMode == HFT_FLIP)
     {
      FlipTick(count, dir, s);
      return;
     }

   //--- 3. Mesure de l'accélération sur les dernières secondes
   MqlTick ticks[];
   ulong to   = (ulong)tk.time_msc;
   ulong from = to - (ulong)InpWindowSec * 1000;
   int nt = CopyTicksRange(_Symbol, ticks, COPY_TICKS_INFO, from, to);
   if(nt < 2)
     {
      g_lastTicks = (nt > 0) ? nt : 0;
      return;
     }
   g_lastMove  = ticks[nt - 1].bid - ticks[0].bid;
   g_lastTicks = nt;

   //--- Compte chaque nouvelle poussée détectée (une fois, pas à chaque tick)
   if(g_cntDay != today)
     {
      g_cntDay = today;
      g_seenUp = 0; g_seenDn = 0; g_skipTrendBuy = 0; g_skipTrendSell = 0; g_skipRSIBuy = 0; g_skipRSISell = 0;
     }
   int pushNow = 0;
   if(nt >= InpMinTicks && g_lastMove >= InpTriggerPrice)   pushNow = +1;
   if(nt >= InpMinTicks && g_lastMove <= -InpTriggerPrice)  pushNow = -1;
   bool newPush = (pushNow != 0 && pushNow != g_prevPush);
   if(newPush)
     {
      if(pushNow > 0) g_seenUp++; else g_seenDn++;
     }
   g_prevPush = pushNow;

   //--- 4. Conditions d'entrée
   if(count >= InpMaxPositions)
     {
      Refuse(StringFormat("%d positions ouvertes = maximum.", count));
      return;
     }
   if(TimeCurrent() - g_lastEntry < InpCooldownSec)
      return;
   if(InpUseHours)
     {
      MqlDateTime dt;
      TimeToStruct(TimeCurrent(), dt);
      if(dt.hour < InpStartHour || dt.hour >= InpEndHour)
        {
         Refuse(StringFormat("hors des heures choisies (%dh-%dh serveur).", InpStartHour, InpEndHour));
         return;
        }
     }
   if(InpMaxTradesPerDay > 0 && s.trades >= InpMaxTradesPerDay)
     {
      Refuse("nombre max de trades du jour atteint.");
      return;
     }
   if(InpMaxConsecLosses > 0 && s.consecLosses >= InpMaxConsecLosses &&
      TimeCurrent() - s.lastLoss < (long)InpPauseMinutes * 60)
     {
      Refuse(StringFormat("%d pertes d'affilée : pause jusqu'à %s.", s.consecLosses,
                          TimeToString(s.lastLoss + InpPauseMinutes * 60, TIME_MINUTES)));
      return;
     }
   double spread = ask - bid;
   if(spread > InpMaxSpreadPrice)
     {
      Refuse(StringFormat("spread %.2f $ > max %.2f $.", spread, InpMaxSpreadPrice));
      return;
     }
   if(MathAbs(g_lastMove) < InpTriggerPrice || nt < InpMinTicks)
     {
      g_status = "en observation : pas d'accélération suffisante";
      g_statusTime = TimeCurrent();
      return;
     }

   //--- 5. Sens de l'entrée
   int push   = (g_lastMove > 0.0) ? +1 : -1;
   int signal = (InpMode == HFT_MOMENTUM) ? push : -push;
   string why = StringFormat("%s de %+.2f $ en %d s (%d ticks)", (push > 0 ? "poussée haussière" : "poussée baissière"),
                             g_lastMove, InpWindowSec, nt);
   if(InpMode == HFT_MOMENTUM && InpUseTrendFilter)
     {
      double ema[];
      ArraySetAsSeries(ema, true);
      if(CopyBuffer(g_hEMA, 0, 0, 3, ema) != 3)
        {
         Refuse("EMA M1 pas encore disponible.");
         return;
        }
      bool up = bid > ema[0] && ema[0] > ema[2];
      bool dn = bid < ema[0] && ema[0] < ema[2];
      if((signal > 0 && !up) || (signal < 0 && !dn))
        {
         if(newPush)
           {
            if(signal > 0) g_skipTrendBuy++; else g_skipTrendSell++;
           }
         Refuse(StringFormat("%s contre la tendance M1 (EMA %d) : ignorée.", (signal > 0 ? "ACHAT" : "VENTE"), InpTrendEMA));
         return;
        }
      why += ", dans le sens de l'EMA M1";
     }
   if(InpMode == HFT_MOMENTUM && InpUseRSIFilter)
     {
      double rsi[];
      ArraySetAsSeries(rsi, true);
      if(CopyBuffer(g_hRSI, 0, 0, 1, rsi) == 1)
        {
         if((signal > 0 && rsi[0] >= InpRSIMax) || (signal < 0 && rsi[0] <= InpRSIMin))
           {
            if(newPush)
              {
               if(signal > 0) g_skipRSIBuy++; else g_skipRSISell++;
              }
            Refuse(StringFormat("%s ignorée : RSI M1 %.0f, mouvement déjà emballé (risque d'acheter le sommet / vendre le creux).",
                                (signal > 0 ? "ACHAT" : "VENTE"), rsi[0]));
            return;
           }
         why += StringFormat(", RSI M1 %.0f", rsi[0]);
        }
     }
   if(count > 0 && signal != dir)
     {
      Refuse("signal opposé aux positions ouvertes : pas d'entrée contraire.");
      return;
     }

   OpenTrade(signal, why);
  }

//--- Journal du résultat de chaque clôture
void OnTradeTransaction(const MqlTradeTransaction &trans, const MqlTradeRequest &request, const MqlTradeResult &result)
  {
   if(trans.type != TRADE_TRANSACTION_DEAL_ADD || !HistoryDealSelect(trans.deal))
      return;
   if((ulong)HistoryDealGetInteger(trans.deal, DEAL_MAGIC) != InpMagic)
      return;
   long entry = HistoryDealGetInteger(trans.deal, DEAL_ENTRY);
   if(entry != DEAL_ENTRY_OUT && entry != DEAL_ENTRY_OUT_BY)
      return;
   double res = HistoryDealGetDouble(trans.deal, DEAL_PROFIT) + HistoryDealGetDouble(trans.deal, DEAL_COMMISSION) +
                HistoryDealGetDouble(trans.deal, DEAL_SWAP);
   ENUM_DEAL_REASON r = (ENUM_DEAL_REASON)HistoryDealGetInteger(trans.deal, DEAL_REASON);
   string how = (r == DEAL_REASON_TP) ? "objectif atteint" : (r == DEAL_REASON_SL) ? "stop touché" : "fermeture par le robot";
   Log(StringFormat("Clôture (%s) : %+.2f %s", how, res, AccountInfoString(ACCOUNT_CURRENCY)));
  }
//+------------------------------------------------------------------+
