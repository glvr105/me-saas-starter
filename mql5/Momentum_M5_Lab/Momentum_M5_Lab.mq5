//+------------------------------------------------------------------+
//|                                             Momentum_M5_Lab.mq5  |
//|  Scalper d'élan M5 (achat ET vente), d'après la description des  |
//|  vidéos : suit le mouvement de la bougie M5 en cours, SL fixe de |
//|  10 pips, clôture dès qu'un gain en $ est atteint, plusieurs     |
//|  positions possibles mais uniquement dans le MÊME sens.          |
//|                                                                  |
//|  Outil de test : démo/testeur par défaut. Aucun rendement promis.|
//+------------------------------------------------------------------+
#property copyright   "Outil de test éducatif - aucune garantie de résultat"
#property version     "1.00"
#property description "Élan de la bougie M5 : achat si elle monte de X pips, vente si elle baisse de X pips."
#property description "SL fixe en pips, clôture au gain en $, ajouts uniquement en gain et dans le même sens."
#property description "Refuse un compte réel sauf InpAllowReal = true."

#include <Trade\Trade.mqh>

enum ENUM_ENTRY_STRAT
  {
   STRAT_MOMENTUM     = 0,  // Élan de la bougie en cours (d'origine)
   STRAT_EMA_PULLBACK = 1,  // Tendance EMA 50 M15 + retour sur EMA 9/21 + bougie de reprise
   STRAT_VWAP         = 2,  // Retour sur le VWAP du jour / EMA 20 dans le sens du VWAP
   STRAT_BB_RSI       = 3,  // Retournement : sortie des bandes de Bollinger + RSI extrême, puis réintégration
   STRAT_CONSENSUS    = 4,  // Au moins 2 des 3 stratégies ci-dessus d'accord
   STRAT_SNIPER       = 5   // Sniper : rejet sur résistance (short) / support (long) dans le sens de la tendance
  };

enum ENUM_SL_MODE
  {
   SL_ATR        = 0,   // Adapté à la volatilité (multiple de l'ATR)
   SL_FIXED_PIPS = 1    // Fixe en pips
  };

//====================================================================
//                         PARAMÈTRES
//====================================================================
input group "=== Sécurité ==="
input bool            InpAllowReal         = false;     // Autoriser un compte RÉEL (false = démo/testeur uniquement)
input ulong           InpMagic             = 555001;    // Numéro magique
input bool            InpVerboseLog        = true;      // Écrire chaque refus dans le Journal (1 fois par bougie, sans répétition)

input group "=== Pips ==="
input double          InpPipSize           = 0.0;       // Taille d'un pip en prix (0 = auto : or 0.10, BTC 1.00, forex 10 points)

input group "=== Entrée (élan de la bougie) ==="
input ENUM_TIMEFRAMES InpTF                = PERIOD_M5; // Unité de temps de la bougie suivie
input ENUM_ENTRY_STRAT InpStrategy        = STRAT_EMA_PULLBACK; // Stratégie d'entrée
input bool            InpSniperShortOnly   = false;     // Sniper : ventes (shorts) uniquement
input bool            InpSniperStructSL    = true;      // Sniper : stop juste au-dessus de la mèche de rejet (au lieu de l'ATR)
input bool            InpUseCandleConfirm  = false;     // Exiger une bougie de confirmation (englobante ou pin bar) dans le sens du trade
input int             InpBBPeriod          = 20;        // Bollinger : période
input double          InpBBDeviation       = 2.0;       // Bollinger : écart-type
input double          InpMomentumPips      = 5.0;       // Mode Élan : la bougie a bougé d'au moins X pips (clôturée si InpWaitBarClose)

input group "=== Analyse du marché (comme un trader) ==="
input bool            InpWaitBarClose      = true;      // Décider uniquement à la CLÔTURE d'une bougie (jamais en cours de bougie)
input bool            InpUseSpikeFilter    = true;      // Détecter rehausses/chutes brutales et liquidations, puis faire une pause
input double          InpSpikeATR          = 2.5;       // Bougie anormale si son amplitude dépasse X × ATR
input double          InpSpikeVolMult      = 2.5;       // ...ou si son volume (ticks) dépasse X × la moyenne de 20 bougies
input int             InpSpikePauseBars    = 3;         // Pause de N bougies après une bougie anormale
input bool            InpUseVolumeConfirm  = false;     // La bougie de signal doit avoir un volume >= la moyenne
input bool            InpUseRoomCheck      = true;      // Vérifier l'espace jusqu'à la résistance (achat) / au support (vente)
input int             InpSRLookback        = 30;        // Bougies pour le plus haut / plus bas récent
input double          InpMinRoomATR        = 1.0;       // Espace minimum en ATR avant résistance / support
input bool            InpUseRSIFilter      = true;      // Filtre RSI : pas d'achat si RSI trop haut, pas de vente si RSI trop bas
input int             InpRSIPeriod         = 14;        // Période du RSI (UT suivie)
input double          InpRSIOverbought     = 70.0;      // Pas d'ACHAT si le RSI est au-dessus (déjà trop monté)
input double          InpRSIOversold       = 30.0;      // Pas de VENTE si le RSI est en dessous (déjà trop baissé)
input double          InpMaxSpreadPips     = 0.0;       // Pas d'entrée si le spread dépasse X pips (0 = auto : spread <= 25 % du stop)
input int             InpCooldownSeconds   = 30;        // Délai minimum entre deux entrées (secondes)

input group "=== Positions multiples (même sens uniquement) ==="
input int             InpMaxPositions      = 10;        // Positions ouvertes max (toutes dans le même sens)
input int             InpBurstCount        = 5;         // Positions ouvertes D'UN COUP sur un nouveau signal
input double          InpMaxRiskPct        = 10.0;      // Perte max si TOUS les SL sont touchés, en % du solde (réduit le nombre de positions)
input double          InpAddStepPips       = 5.0;       // Ajout seulement si le prix a encore avancé de X pips en notre faveur

input group "=== Sorties ==="
input double          InpLots              = 0.10;      // Taille de chaque position (lots) pour le solde de référence
input bool            InpCompound          = true;      // Faire grossir le lot avec le solde (intérêts composés)
input double          InpCompoundBase      = 1000.0;    // Solde de référence : InpLots à ce solde, 2× le lot à 2× ce solde, etc.
input ENUM_SL_MODE    InpSLMode            = SL_ATR;    // Mode du stop-loss
input double          InpSL_ATR            = 1.5;       // Mode ATR : stop = X × ATR (bougie clôturée de l'UT suivie)
input int             InpATRPeriod         = 14;        // Mode ATR : période de l'ATR
input double          InpStopLossPips      = 30.0;      // Mode fixe : stop-loss en pips
input double          InpTakeProfitMoney   = 10.0;      // Clôturer UNE position dès qu'elle gagne X (devise du compte, 0 = désactivé)
input double          InpBasketProfitMoney = 30.0;      // Clôturer TOUTES les positions dès que leur gain TOTAL atteint X (0 = désactivé)

input group "=== Limites journalières ==="
input double          InpDailyTargetMoney  = 100.0;     // Objectif du jour : dès +X (clôturé + en cours), tout fermer et arrêter jusqu'au lendemain (0 = désactivé)
input double          InpDailyLossPct      = 3.0;       // Stop du jour après -X % du solde (0 = désactivé)
input int             InpMaxTradesPerDay   = 0;         // Trades max par jour (0 = illimité)

//====================================================================
//                      VARIABLES GLOBALES
//====================================================================
CTrade   g_trade;
double   g_pip = 0.0;
int      g_hATR = INVALID_HANDLE;
int      g_hRSI = INVALID_HANDLE;
int      g_hEMA9 = INVALID_HANDLE, g_hEMA20 = INVALID_HANDLE, g_hEMA21 = INVALID_HANDLE;
int      g_hEMA50M15 = INVALID_HANDLE, g_hBB = INVALID_HANDLE;
datetime g_lastEvalBar = 0;        // dernière bougie clôturée analysée pour une entrée
datetime g_lastAnalyzedBar = 0;    // dernière bougie passée à l'analyse des pics
datetime g_spikePauseUntil = 0;    // pas d'entrée avant cette heure (après un pic / une liquidation)
datetime g_lastSignalBar = 0;
double   g_sniperLevel = 0.0;      // extrémité de la mèche de rejet (pour le stop « sniper »)      // une seule rafale par bougie pour les stratégies sur bougie clôturée
datetime g_lastEntry = 0;
string   g_lastRefusal = "";
string   g_status = "démarrage...";   // dernière décision, affichée sur le graphique
datetime g_statusTime = 0;
datetime g_lastTick = 0;
datetime g_targetDay = 0;          // jour où l'objectif a été atteint

//====================================================================
void Log(const string msg) { Print("[MomentumLab] ", msg); }

//--- Évite de répéter le même refus à chaque tick
void Refuse(const string msg)
  {
   g_status = "PAS D'ENTRÉE : " + msg;
   g_statusTime = TimeCurrent();
   if(!InpVerboseLog || msg == g_lastRefusal)
      return;
   g_lastRefusal = msg;
   Print("[MomentumLab] PAS D'ENTRÉE : ", msg);
  }

string StratName()
  {
   switch(InpStrategy)
     {
      case STRAT_MOMENTUM:     return "Élan";
      case STRAT_EMA_PULLBACK: return "Pullback EMA";
      case STRAT_VWAP:         return "VWAP";
      case STRAT_BB_RSI:       return "Bollinger + RSI";
      case STRAT_CONSENSUS:    return "Consensus";
      case STRAT_SNIPER:       return InpSniperShortOnly ? "Sniper (ventes)" : "Sniper";
     }
   return "?";
  }



//--- Taille d'un pip selon le symbole
double DetectPip()
  {
   if(InpPipSize > 0.0)
      return InpPipSize;
   string s = _Symbol;
   StringToUpper(s);
   if(StringFind(s, "XAU") >= 0 || StringFind(s, "GOLD") >= 0)
      return 0.10;
   if(StringFind(s, "BTC") >= 0)
      return 1.00;
   if(_Digits == 3 || _Digits == 5)
      return 10.0 * _Point;
   return _Point;
  }

double NormalizePrice(const double price)
  {
   double tickSize = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   if(tickSize <= 0.0)
      return NormalizeDouble(price, _Digits);
   return NormalizeDouble(MathRound(price / tickSize) * tickSize, _Digits);
  }

double NormalizeLot(double lots)
  {
   double minLot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double maxLot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double step   = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   if(step <= 0.0)
      step = 0.01;
   lots = MathFloor(lots / step + 1e-9) * step;
   lots = MathMax(minLot, MathMin(maxLot, lots));
   int digits = (step >= 1.0) ? 0 : (int)MathCeil(-MathLog10(step) - 1e-9);
   return NormalizeDouble(lots, digits);
  }

//--- Lot actuel : fixe, ou proportionnel au solde (grossit quand le compte gagne, rétrécit quand il perd)
double CurrentLots()
  {
   if(!InpCompound || InpCompoundBase <= 0.0)
      return NormalizeLot(InpLots);
   double ratio = AccountInfoDouble(ACCOUNT_BALANCE) / InpCompoundBase;
   double minLot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double raw = InpLots * ratio;
   if(raw < minLot)
      raw = minLot;            // jamais en dessous du minimum ; le plafond de risque reste actif
   return NormalizeLot(raw);
  }

//--- Distance du stop-loss en prix (0 si l'ATR n'est pas encore disponible)
double StopDistance()
  {
   if(InpSLMode == SL_FIXED_PIPS)
      return InpStopLossPips * g_pip;
   double atr[];
   ArraySetAsSeries(atr, true);
   if(CopyBuffer(g_hATR, 0, 0, 2, atr) != 2 || atr[1] <= 0.0)
      return 0.0;
   return InpSL_ATR * atr[1];
  }

//--- Perte en devise du compte si le SL est touché, pour une distance et un lot donnés
double LossAtSL(const double dist, const double lots)
  {
   double tickSize  = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   double tickValue = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   if(tickSize <= 0.0)
      return 0.0;
   return dist / tickSize * tickValue * lots;
  }

//--- Résultat clôturé du jour et nombre d'entrées du jour (cet EA uniquement)
void GetDayStats(double &pnl, int &trades)
  {
   pnl = 0.0;
   trades = 0;
   datetime now = TimeCurrent();
   datetime dayStart = (datetime)((long)now - ((long)now % 86400));
   if(!HistorySelect(dayStart, now + 60))
      return;
   for(int i = 0; i < HistoryDealsTotal(); i++)
     {
      ulong d = HistoryDealGetTicket(i);
      if(d == 0) continue;
      if(HistoryDealGetString(d, DEAL_SYMBOL) != _Symbol) continue;
      if((ulong)HistoryDealGetInteger(d, DEAL_MAGIC) != InpMagic) continue;
      pnl += HistoryDealGetDouble(d, DEAL_PROFIT) + HistoryDealGetDouble(d, DEAL_SWAP)
             + HistoryDealGetDouble(d, DEAL_COMMISSION) + HistoryDealGetDouble(d, DEAL_FEE);
      if(HistoryDealGetInteger(d, DEAL_ENTRY) == DEAL_ENTRY_IN)
         trades++;
     }
  }

//====================================================================
//                 STRATÉGIES D'ENTRÉE (bougies clôturées)
//====================================================================
//--- Lecture d'une valeur d'indicateur (index en série : 1 = dernière bougie clôturée)
bool Buf(const int handle, const int buffer, const int count, double &arr[])
  {
   ArraySetAsSeries(arr, true);
   return (CopyBuffer(handle, buffer, 0, count, arr) == count);
  }

//--- 1. Tendance EMA 50 M15 + pullback sur la zone EMA 9/21 (3 dernières bougies) + reprise
int SignalEmaPullback(string &why)
  {
   double e9[], e21[], e50[];
   MqlRates r[], rt[];
   ArraySetAsSeries(r, true);
   ArraySetAsSeries(rt, true);
   if(!Buf(g_hEMA9, 0, 5, e9) || !Buf(g_hEMA21, 0, 5, e21) || !Buf(g_hEMA50M15, 0, 2, e50) ||
      CopyRates(_Symbol, InpTF, 0, 5, r) != 5 || CopyRates(_Symbol, PERIOD_M15, 0, 2, rt) != 2)
      return 0;
   int trend = (rt[1].close > e50[1]) ? +1 : (rt[1].close < e50[1] ? -1 : 0);
   if(trend == 0)
      return 0;
   if((trend > 0 && e9[1] <= e21[1]) || (trend < 0 && e9[1] >= e21[1]))
      return 0;
   bool touched = false;
   for(int i = 1; i <= 3; i++)
     {
      double top = MathMax(e9[i], e21[i]), bot = MathMin(e9[i], e21[i]);
      if(trend > 0 && r[i].low <= top)  touched = true;
      if(trend < 0 && r[i].high >= bot) touched = true;
     }
   if(!touched)
      return 0;
   bool resume = (trend > 0) ? (r[1].close > r[1].open && r[1].close > e9[1])
                             : (r[1].close < r[1].open && r[1].close < e9[1]);
   if(!resume)
      return 0;
   why = "pullback EMA";
   return trend;
  }

//--- 2. VWAP du jour : au-dessus = achats, en dessous = ventes ; entrée sur retour au VWAP ou à l'EMA 20
int SignalVWAP(string &why)
  {
   datetime now = TimeCurrent();
   datetime dayStart = (datetime)((long)now - ((long)now % 86400));
   MqlRates d[];
   ArraySetAsSeries(d, false);
   int n = CopyRates(_Symbol, InpTF, dayStart, now, d);
   if(n < 4)
      return 0;                                    // pas assez de bougies depuis minuit
   double pv = 0.0, vol = 0.0;
   for(int i = 0; i < n - 1; i++)                  // bougies clôturées seulement
     {
      double typical = (d[i].high + d[i].low + d[i].close) / 3.0;
      double v = (d[i].tick_volume > 0) ? (double)d[i].tick_volume : 1.0;
      pv  += typical * v;
      vol += v;
     }
   if(vol <= 0.0)
      return 0;
   double vwap = pv / vol;
   MqlRates last = d[n - 2];                       // dernière bougie clôturée
   double e20[];
   if(!Buf(g_hEMA20, 0, 2, e20))
      return 0;
   int side = (last.close > vwap) ? +1 : (last.close < vwap ? -1 : 0);
   if(side == 0)
      return 0;
   double zoneTop = MathMax(vwap, e20[1]), zoneBot = MathMin(vwap, e20[1]);
   bool pulled = (side > 0) ? (last.low <= zoneTop) : (last.high >= zoneBot);
   bool resume = (side > 0) ? (last.close > last.open) : (last.close < last.open);
   if(!pulled || !resume)
      return 0;
   why = StringFormat("VWAP %.2f", vwap);
   return side;
  }

//--- 3. Retournement : bougie précédente hors des bandes avec RSI extrême, dernière bougie de retour dedans
int SignalBBRSI(string &why)
  {
   double up[], lo[], rsi[];
   MqlRates r[];
   ArraySetAsSeries(r, true);
   if(!Buf(g_hBB, 1, 3, up) || !Buf(g_hBB, 2, 3, lo) || !Buf(g_hRSI, 0, 3, rsi) || CopyRates(_Symbol, InpTF, 0, 3, r) != 3)
      return 0;
   if(r[2].close < lo[2] && rsi[2] <= InpRSIOversold && r[1].close > lo[1] && r[1].close > r[1].open)
     {
      why = "rebond bande basse";
      return +1;
     }
   if(r[2].close > up[2] && rsi[2] >= InpRSIOverbought && r[1].close < up[1] && r[1].close < r[1].open)
     {
      why = "rejet bande haute";
      return -1;
     }
   return 0;
  }

//--- 4. Sniper : en tendance baissière, le prix remonte toucher l'EMA 21 (résistance) puis est REJETÉ
//---    (longue mèche haute ou englobante baissière, clôture sous l'EMA 21) -> vente. Inverse pour l'achat.
int SignalSniper(string &why)
  {
   g_sniperLevel = 0.0;
   double e21[], e50[], atr[];
   MqlRates r[], rt[];
   ArraySetAsSeries(r, true);
   ArraySetAsSeries(rt, true);
   if(!Buf(g_hEMA21, 0, 3, e21) || !Buf(g_hEMA50M15, 0, 2, e50) || !Buf(g_hATR, 0, 2, atr) ||
      CopyRates(_Symbol, InpTF, 0, 3, r) != 3 || CopyRates(_Symbol, PERIOD_M15, 0, 2, rt) != 2 || atr[1] <= 0.0)
      return 0;
   int trend = (rt[1].close > e50[1]) ? +1 : (rt[1].close < e50[1] ? -1 : 0);
   double range = r[1].high - r[1].low;
   if(trend == 0 || range <= 0.0)
      return 0;
   double upWick = r[1].high - MathMax(r[1].open, r[1].close);
   double loWick = MathMin(r[1].open, r[1].close) - r[1].low;

   if(trend < 0)
     {
      bool touched  = r[1].high >= e21[1];                      // remontée jusqu'à la résistance
      bool pin      = upWick >= 0.5 * range;                    // rejet par le haut
      bool engulf   = r[1].close < r[1].open && r[2].close > r[2].open && r[1].close <= r[2].open;
      if(touched && (pin || engulf) && r[1].close < e21[1])
        {
         g_sniperLevel = r[1].high;
         why = StringFormat("SNIPER SHORT : rejet sous l'EMA 21 (%.2f), mèche haute %.2f", e21[1], r[1].high);
         return -1;
        }
     }
   else
      if(!InpSniperShortOnly)
        {
         bool touched = r[1].low <= e21[1];
         bool pin     = loWick >= 0.5 * range;
         bool engulf  = r[1].close > r[1].open && r[2].close < r[2].open && r[1].close >= r[2].open;
         if(touched && (pin || engulf) && r[1].close > e21[1])
           {
            g_sniperLevel = r[1].low;
            why = StringFormat("SNIPER LONG : rebond au-dessus de l'EMA 21 (%.2f), mèche basse %.2f", e21[1], r[1].low);
            return +1;
           }
        }
   return 0;
  }

//--- Signal de la stratégie choisie (0 = rien)
int StrategySignal(string &why)
  {
   switch(InpStrategy)
     {
      case STRAT_EMA_PULLBACK: return SignalEmaPullback(why);
      case STRAT_VWAP:         return SignalVWAP(why);
      case STRAT_BB_RSI:       return SignalBBRSI(why);
      case STRAT_SNIPER:       return SignalSniper(why);
      case STRAT_CONSENSUS:
        {
         string w1 = "", w2 = "", w3 = "";
         int s1 = SignalEmaPullback(w1), s2 = SignalVWAP(w2), s3 = SignalBBRSI(w3);
         int sum = s1 + s2 + s3;
         if(sum >= 2 || sum <= -2)
           {
            why = "consensus (" + w1 + " " + w2 + " " + w3 + ")";
            return (sum > 0) ? +1 : -1;
           }
         return 0;
        }
      default: return 0;
     }
  }

//--- Lecture de la dernière bougie clôturée : englobante ou pin bar dans le sens du trade
//====================================================================
//              ANALYSE DU CONTEXTE (pics, liquidations, volume, niveaux)
//====================================================================
//--- Moyenne du volume (ticks) des bougies 2..21
double AvgVolume(const MqlRates &r[], const int from, const int count)
  {
   double sum = 0.0;
   int n = 0;
   for(int i = from; i < from + count && i < ArraySize(r); i++)
     {
      sum += (double)r[i].tick_volume;
      n++;
     }
   return (n > 0) ? sum / n : 0.0;
  }

//--- Analyse la dernière bougie clôturée : pic de prix, chute, liquidation. Lance une pause si anormale.
void AnalyzeLastBar()
  {
   datetime bar0 = iTime(_Symbol, InpTF, 0);
   if(bar0 == 0 || bar0 == g_lastAnalyzedBar)
      return;
   g_lastAnalyzedBar = bar0;
   if(!InpUseSpikeFilter)
      return;

   MqlRates r[];
   ArraySetAsSeries(r, true);
   double atr[];
   if(CopyRates(_Symbol, InpTF, 0, 23, r) != 23 || !Buf(g_hATR, 0, 3, atr) || atr[2] <= 0.0)
      return;

   double range  = r[1].high - r[1].low;
   double body   = MathAbs(r[1].close - r[1].open);
   double upWick = r[1].high - MathMax(r[1].open, r[1].close);
   double loWick = MathMin(r[1].open, r[1].close) - r[1].low;
   double avgVol = AvgVolume(r, 2, 20);
   double volX   = (avgVol > 0.0) ? (double)r[1].tick_volume / avgVol : 0.0;
   double rangeX = range / atr[2];                 // comparée à l'ATR AVANT cette bougie

   bool bigRange = rangeX >= InpSpikeATR;
   bool bigVol   = volX >= InpSpikeVolMult && rangeX >= 1.5;
   if(!bigRange && !bigVol)
      return;

   string kind;
   if(range > 0.0 && loWick >= 0.5 * range)
      kind = "LIQUIDATION PROBABLE DES ACHETEURS (longue mèche basse : chute brutale puis rachat)";
   else
      if(range > 0.0 && upWick >= 0.5 * range)
         kind = "LIQUIDATION PROBABLE DES VENDEURS (longue mèche haute : envolée puis rejet)";
      else
         if(r[1].close > r[1].open && body >= 0.6 * range)
            kind = "REHAUSSE BRUTALE (grande bougie haussière)";
         else
            if(r[1].close < r[1].open && body >= 0.6 * range)
               kind = "CHUTE BRUTALE (grande bougie baissière)";
            else
               kind = "BOUGIE ANORMALE (forte volatilité sans direction claire)";

   g_spikePauseUntil = bar0 + (datetime)(InpSpikePauseBars * PeriodSeconds(InpTF));
   Log(StringFormat("ANALYSE : %s | amplitude %.1f × ATR, volume %.1f × moyenne. Pause de %d bougie(s), reprise à %s.",
                    kind, rangeX, volX, InpSpikePauseBars, TimeToString(g_spikePauseUntil, TIME_MINUTES)));
  }

//--- Volume de la bougie de signal suffisant ? Espace suffisant jusqu'au niveau opposé ?
bool ContextConfirms(const int dir, const double entry, string &why, string &reason)
  {
   MqlRates r[];
   ArraySetAsSeries(r, true);
   double atr[];
   int need = MathMax(InpSRLookback, 21) + 2;
   if(CopyRates(_Symbol, InpTF, 0, need, r) != need || !Buf(g_hATR, 0, 2, atr) || atr[1] <= 0.0)
     {
      reason = "données insuffisantes pour l'analyse.";
      return false;
     }

   if(InpUseVolumeConfirm)
     {
      double avgVol = AvgVolume(r, 2, 20);
      if(avgVol > 0.0 && (double)r[1].tick_volume < avgVol)
        {
         reason = StringFormat("volume de la bougie de signal faible (%.0f < moyenne %.0f) : peu de participation.",
                               (double)r[1].tick_volume, avgVol);
         return false;
        }
      why += ", volume ok";
     }

   if(InpUseRoomCheck)
     {
      double level = (dir > 0) ? r[2].high : r[2].low;
      for(int i = 2; i <= InpSRLookback + 1 && i < need; i++)
         level = (dir > 0) ? MathMax(level, r[i].high) : MathMin(level, r[i].low);
      double room = (dir > 0) ? level - entry : entry - level;
      //--- room <= 0 : le prix a déjà cassé le niveau (cassure) -> autorisé
      if(room > 0.0 && room < InpMinRoomATR * atr[1])
        {
         reason = StringFormat("%s trop proche (%.2f, à %.1f × ATR) : peu de place pour gagner.",
                               (dir > 0 ? "résistance" : "support"), level, room / atr[1]);
         return false;
        }
      why += (room <= 0.0) ? ", cassure du niveau" : ", espace ok";
     }
   return true;
  }

bool CandleConfirms(const int dir, string &pattern)
  {
   MqlRates r[];
   ArraySetAsSeries(r, true);
   if(CopyRates(_Symbol, InpTF, 0, 3, r) != 3)
      return false;
   double body1 = MathAbs(r[1].close - r[1].open);
   double range1 = r[1].high - r[1].low;
   if(range1 <= 0.0)
      return false;
   double upperWick = r[1].high - MathMax(r[1].open, r[1].close);
   double lowerWick = MathMin(r[1].open, r[1].close) - r[1].low;

   //--- Englobante : la bougie 1 couvre le corps de la bougie 2, en sens inverse
   bool bullEngulf = r[1].close > r[1].open && r[2].close < r[2].open &&
                     r[1].close >= r[2].open && r[1].open <= r[2].close;
   bool bearEngulf = r[1].close < r[1].open && r[2].close > r[2].open &&
                     r[1].close <= r[2].open && r[1].open >= r[2].close;
   //--- Pin bar : longue mèche (>= 2× le corps et >= 60 % de la bougie) du côté rejeté
   bool bullPin = lowerWick >= 2.0 * body1 && lowerWick >= 0.6 * range1;
   bool bearPin = upperWick >= 2.0 * body1 && upperWick >= 0.6 * range1;
   //--- Bougie de force : corps >= 60 % de la bougie, dans le sens du trade
   bool bullStrong = r[1].close > r[1].open && body1 >= 0.6 * range1;
   bool bearStrong = r[1].close < r[1].open && body1 >= 0.6 * range1;

   if(dir > 0)
     {
      if(bullEngulf) { pattern = "englobante haussière"; return true; }
      if(bullPin)    { pattern = "pin bar haussière";    return true; }
      if(bullStrong) { pattern = "bougie de force haussière"; return true; }
     }
   else
     {
      if(bearEngulf) { pattern = "englobante baissière"; return true; }
      if(bearPin)    { pattern = "pin bar baissière";    return true; }
      if(bearStrong) { pattern = "bougie de force baissière"; return true; }
     }
   return false;
  }

//--- Panneau d'état en haut à gauche du graphique : ce que le robot fait et pourquoi
void ShowStatus()
  {
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID), ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double pnl; int trades;
   GetDayStats(pnl, trades);
   int open = 0;
   double floating = 0.0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong t = PositionGetTicket(i);
      if(t == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagic) continue;
      open++;
      floating += PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
     }
   string tick = (g_lastTick == 0) ? "aucun tick reçu (marché fermé ?)"
                 : TimeToString(g_lastTick, TIME_DATE | TIME_SECONDS);
   if(g_lastTick > 0 && TimeLocal() - g_lastTick > 600 && TimeTradeServer() - g_lastTick > 600)
      tick += "  <- plus de 10 min sans prix : marché fermé ou connexion coupée";
   string cur = AccountInfoString(ACCOUNT_CURRENCY);
   Comment(StringFormat("MomentumLab | %s %s | stratégie : %s\n"
                        "Trading algo autorisé : %s | dernier prix : %s\n"
                        "Spread : %.1f pips (max %s) | lot : %.2f\n"
                        "Positions : %d/%d, en cours %.2f %s | jour : %.2f %s, %d trade(s)\n"
                        "Dernière décision (%s) : %s",
                        _Symbol, EnumToString(InpTF), StratName(),
                        ((bool)TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) && (bool)MQLInfoInteger(MQL_TRADE_ALLOWED)) ? "OUI" : "NON (bouton Algo Trading !)",
                        tick,
                        (ask - bid) / g_pip, (InpMaxSpreadPips > 0.0 ? DoubleToString(InpMaxSpreadPips, 1) : "auto"), CurrentLots(),
                        open, InpMaxPositions, floating, cur, pnl, cur, trades,
                        (g_statusTime > 0 ? TimeToString(g_statusTime, TIME_MINUTES) : "-"), g_status));
  }

void OnTimer() { ShowStatus(); }

//====================================================================
int OnInit()
  {
   bool inTester = (bool)MQLInfoInteger(MQL_TESTER);
   ENUM_ACCOUNT_TRADE_MODE mode = (ENUM_ACCOUNT_TRADE_MODE)AccountInfoInteger(ACCOUNT_TRADE_MODE);
   if(!inTester && mode == ACCOUNT_TRADE_MODE_REAL && !InpAllowReal)
     {
      Log("ARRÊT : compte RÉEL détecté et InpAllowReal = false.");
      return INIT_FAILED;
     }
   if(InpLots <= 0.0 || InpStopLossPips <= 0.0 || InpSL_ATR <= 0.0 || InpATRPeriod < 1 || InpTakeProfitMoney < 0.0 || InpBasketProfitMoney < 0.0 ||
      (InpTakeProfitMoney == 0.0 && InpBasketProfitMoney == 0.0) ||
      InpMomentumPips <= 0.0 || InpMaxPositions < 1 || InpAddStepPips <= 0.0 ||
      InpBurstCount < 1 || InpMaxRiskPct <= 0.0)
     {
      Log("Paramètres invalides (valeurs strictement positives attendues).");
      return INIT_PARAMETERS_INCORRECT;
     }

   g_pip = DetectPip();
   g_hATR = iATR(_Symbol, InpTF, InpATRPeriod);
   g_hRSI = iRSI(_Symbol, InpTF, InpRSIPeriod, PRICE_CLOSE);
   g_hEMA9     = iMA(_Symbol, InpTF, 9, 0, MODE_EMA, PRICE_CLOSE);
   g_hEMA20    = iMA(_Symbol, InpTF, 20, 0, MODE_EMA, PRICE_CLOSE);
   g_hEMA21    = iMA(_Symbol, InpTF, 21, 0, MODE_EMA, PRICE_CLOSE);
   g_hEMA50M15 = iMA(_Symbol, PERIOD_M15, 50, 0, MODE_EMA, PRICE_CLOSE);
   g_hBB       = iBands(_Symbol, InpTF, InpBBPeriod, 0, InpBBDeviation, PRICE_CLOSE);
   if(g_hEMA9 == INVALID_HANDLE || g_hEMA20 == INVALID_HANDLE || g_hEMA21 == INVALID_HANDLE ||
      g_hEMA50M15 == INVALID_HANDLE || g_hBB == INVALID_HANDLE)
     {
      Log("Impossible de créer les indicateurs de stratégie.");
      return INIT_FAILED;
     }
   if(g_hRSI == INVALID_HANDLE || InpRSIPeriod < 2 || InpRSIOversold >= InpRSIOverbought)
     {
      Log("RSI invalide (période >= 2 et seuil bas < seuil haut).");
      return INIT_PARAMETERS_INCORRECT;
     }
   if(g_hATR == INVALID_HANDLE)
     {
      Log("Impossible de créer l'ATR.");
      return INIT_FAILED;
     }
   g_trade.SetExpertMagicNumber(InpMagic);
   g_trade.SetDeviationInPoints(100);
   g_trade.SetTypeFillingBySymbol(_Symbol);
   g_trade.LogLevel(LOG_LEVEL_ERRORS);

   double lots   = CurrentLots();
   string cur    = AccountInfoString(ACCOUNT_CURRENCY);
   if(InpSLMode == SL_FIXED_PIPS)
      Log(StringFormat("Démarrage sur %s | 1 pip = %.5f | SL fixe %.1f pips ≈ perte %.2f %s par position de %.2f lot | gain visé %.2f %s",
                       _Symbol, g_pip, InpStopLossPips, LossAtSL(InpStopLossPips * g_pip, lots), cur, lots, InpTakeProfitMoney, cur));
   else
      Log(StringFormat("Démarrage sur %s | 1 pip = %.5f | SL = %.1f × ATR(%d) %s, variable selon la volatilité | gain visé %.2f %s",
                       _Symbol, g_pip, InpSL_ATR, InpATRPeriod, EnumToString(InpTF), InpTakeProfitMoney, cur));

   //--- Diagnostic immédiat : une position est-elle seulement possible ?
   double ask0 = SymbolInfoDouble(_Symbol, SYMBOL_ASK), bid0 = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double m1 = 0.0;
   if(ask0 > 0.0 && OrderCalcMargin(ORDER_TYPE_BUY, _Symbol, lots, ask0, m1))
      Log(StringFormat("Diagnostic : spread actuel %.1f pips | marge pour 1 position de %.2f lot = %.2f %s | marge libre %.2f %s",
                       (ask0 - bid0) / g_pip, lots, m1, cur, AccountInfoDouble(ACCOUNT_MARGIN_FREE), cur));
   if(m1 > 0.5 * AccountInfoDouble(ACCOUNT_MARGIN_FREE))
      Log("ATTENTION : la marge d'UNE seule position dépasse la moitié de la marge libre -> aucun trade possible. Baissez InpLots (ex. 0.01).");
   if(!(bool)TerminalInfoInteger(TERMINAL_TRADE_ALLOWED))
      Log("ATTENTION : le bouton « Trading algorithmique » de MT5 est désactivé -> aucun ordre ne partira.");
   EventSetTimer(2);
   g_status = "en attente de la clôture de la prochaine bougie";
   ShowStatus();
   return INIT_SUCCEEDED;
  }

void OnDeinit(const int reason)
  {
   EventKillTimer();
   Comment("");
   if(g_hATR != INVALID_HANDLE)
      IndicatorRelease(g_hATR);
   if(g_hRSI != INVALID_HANDLE)
      IndicatorRelease(g_hRSI);
   if(g_hEMA9 != INVALID_HANDLE)     IndicatorRelease(g_hEMA9);
   if(g_hEMA20 != INVALID_HANDLE)    IndicatorRelease(g_hEMA20);
   if(g_hEMA21 != INVALID_HANDLE)    IndicatorRelease(g_hEMA21);
   if(g_hEMA50M15 != INVALID_HANDLE) IndicatorRelease(g_hEMA50M15);
   if(g_hBB != INVALID_HANDLE)       IndicatorRelease(g_hBB);
   Log("EA arrêté.");
  }

//====================================================================
void OnTick()
  {
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   if(bid <= 0.0 || ask <= 0.0)
      return;
   g_lastTick = TimeCurrent();

   //--- 1. Gestion : fermer chaque position dès qu'elle atteint le gain visé
   int    count = 0;
   int    dir = 0;                 // +1 achats ouverts, -1 ventes ouvertes
   double bestEntry = 0.0;         // entrée la plus avancée (pour les ajouts)
   double basketProfit = 0.0;      // gain latent total des positions restantes
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong t = PositionGetTicket(i);
      if(t == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagic) continue;

      double profit = PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
      bool   isBuy  = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
      if(InpTakeProfitMoney > 0.0 && profit >= InpTakeProfitMoney)
        {
         if(g_trade.PositionClose(t))
            Log(StringFormat("Gain encaissé : %s fermé à +%.2f", (isBuy ? "achat" : "vente"), profit));
         continue;
        }
      double open = PositionGetDouble(POSITION_PRICE_OPEN);
      basketProfit += profit;
      count++;
      dir = isBuy ? +1 : -1;
      if(bestEntry == 0.0 || (isBuy && open > bestEntry) || (!isBuy && open < bestEntry))
         bestEntry = open;
     }

   //--- Objectif du jour : résultat clôturé du jour + gain en cours >= objectif -> tout fermer, pause jusqu'à demain
   if(InpDailyTargetMoney > 0.0)
     {
      datetime now = TimeCurrent();
      datetime today = (datetime)((long)now - ((long)now % 86400));
      if(g_targetDay == today && count == 0)
        {
         Refuse(StringFormat("objectif du jour (%.2f) atteint : reprise demain.", InpDailyTargetMoney));
         return;                                   // objectif déjà atteint aujourd'hui
        }
      double dayPnl; int dayTrades;
      GetDayStats(dayPnl, dayTrades);
      if(dayPnl + basketProfit >= InpDailyTargetMoney)
        {
         if(count > 0)
           {
            for(int i = PositionsTotal() - 1; i >= 0; i--)
              {
               ulong t = PositionGetTicket(i);
               if(t == 0) continue;
               if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
               if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagic) continue;
               g_trade.PositionClose(t);
              }
           }
         if(g_targetDay != today)
            Log(StringFormat("OBJECTIF DU JOUR ATTEINT : %.2f >= %.2f %s. Positions fermées, reprise demain.",
                             dayPnl + basketProfit, InpDailyTargetMoney, AccountInfoString(ACCOUNT_CURRENCY)));
         g_targetDay = today;
         return;
        }
     }

   //--- Gain TOTAL atteint : on ferme tout le panier
   if(count > 0 && InpBasketProfitMoney > 0.0 && basketProfit >= InpBasketProfitMoney)
     {
      Log(StringFormat("Gain total %.2f >= %.2f : fermeture des %d positions.", basketProfit, InpBasketProfitMoney, count));
      for(int i = PositionsTotal() - 1; i >= 0; i--)
        {
         ulong t = PositionGetTicket(i);
         if(t == 0) continue;
         if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
         if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagic) continue;
         g_trade.PositionClose(t);
        }
      g_lastEntry = TimeCurrent();
      return;
     }

   //--- 2. Analyse de la bougie qui vient de se clôturer (pics, liquidations)
   AnalyzeLastBar();

   //--- Décision uniquement à la clôture d'une bougie
   if(InpWaitBarClose)
     {
      datetime bar0 = iTime(_Symbol, InpTF, 0);
      if(bar0 == g_lastEvalBar)
         return;
      g_lastEvalBar = bar0;
     }

   //--- Pause après une bougie anormale
   if(TimeCurrent() < g_spikePauseUntil)
     {
      Refuse("pause après une bougie anormale (pic / liquidation) : on laisse le marché se calmer.");
      return;
     }

   //--- Conditions d'entrée
   if(count >= InpMaxPositions)
     {
      Refuse(StringFormat("%d positions ouvertes = maximum : on attend leur clôture.", count));
      return;
     }
   if(!InpWaitBarClose && TimeCurrent() - g_lastEntry < InpCooldownSeconds)
      return;

   double pnl; int trades;
   GetDayStats(pnl, trades);
   double balance = AccountInfoDouble(ACCOUNT_BALANCE);
   if(InpDailyLossPct > 0.0 && pnl <= -InpDailyLossPct / 100.0 * (balance - pnl))
     {
      Refuse(StringFormat("stop du jour atteint (%.2f).", pnl));
      return;
     }
   if(InpMaxTradesPerDay > 0 && trades >= InpMaxTradesPerDay)
     {
      Refuse("nombre max de trades du jour atteint.");
      return;
     }

   double spread = ask - bid;
   //--- Le SL doit être plus large que le spread et la distance minimale du courtier
   double slDist  = StopDistance();
   if(slDist <= 0.0)
     {
      Refuse("ATR pas encore disponible.");
      return;
     }
   double minDist = MathMax((double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL),
                            (double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_FREEZE_LEVEL)) * _Point;
   if(slDist <= spread + minDist)
     {
      Refuse(StringFormat("SL de %.1f pips (%.2f) trop petit face au spread (%.2f) : il serait touché immédiatement. Augmentez le stop.",
                          slDist / g_pip, slDist, spread));
      return;
     }
   double maxSpread = (InpMaxSpreadPips > 0.0) ? InpMaxSpreadPips * g_pip : 0.25 * slDist;
   if(spread > maxSpread)
     {
      Refuse(StringFormat("spread %.1f pips > max %.1f pips%s.", spread / g_pip, maxSpread / g_pip,
                          (InpMaxSpreadPips > 0.0 ? " (augmentez InpMaxSpreadPips ou mettez 0 = auto)" : " (25 % du stop)")));
      return;
     }

   //--- Élan de la bougie en cours
   int    sh = InpWaitBarClose ? 1 : 0;           // bougie clôturée ou bougie en cours
   double barOpen = iOpen(_Symbol, InpTF, sh);
   if(barOpen <= 0.0)
      return;
   double move = (InpWaitBarClose ? iClose(_Symbol, InpTF, 1) : bid) - barOpen;
   int momentum = 0;
   if(move >= InpMomentumPips * g_pip)
      momentum = +1;
   else
      if(move <= -InpMomentumPips * g_pip)
         momentum = -1;

   int    signal = 0;
   string why = "élan";
   if(count > 0)
      signal = momentum;                           // ajouts : l'élan doit continuer dans notre sens
   else
      if(InpStrategy == STRAT_MOMENTUM)
         signal = momentum;
      else
        {
         if(iTime(_Symbol, InpTF, 0) == g_lastSignalBar)
            return;                                // une seule rafale par bougie
         signal = StrategySignal(why);
        }
   if(signal == 0)
     {
      if(count > 0)
         Refuse(StringFormat("ajout : la bougie n'a pas bougé d'au moins %.1f pips dans notre sens.", InpMomentumPips));
      else
         Refuse(StringFormat("aucun signal « %s » sur la bougie clôturée de %s (normal : la stratégie attend son scénario).",
                             StratName(), TimeToString(iTime(_Symbol, InpTF, 1), TIME_MINUTES)));
      return;
     }

   //--- Étude de la dernière bougie : confirmation exigée pour une nouvelle rafale
   string pattern = "";
   if(InpUseCandleConfirm && count == 0)
     {
      if(!CandleConfirms(signal, pattern))
        {
         Refuse(StringFormat("%s (%s) sans bougie de confirmation.", (signal > 0 ? "ACHAT" : "VENTE"), why));
         if(InpStrategy != STRAT_MOMENTUM)
            g_lastSignalBar = iTime(_Symbol, InpTF, 0);
         return;
        }
      why += ", " + pattern;
     }

   //--- Analyse du contexte : volume et espace jusqu'à la résistance / au support
   if(count == 0 && (InpUseVolumeConfirm || InpUseRoomCheck))
     {
      string reason = "";
      if(!ContextConfirms(signal, (signal > 0 ? ask : bid), why, reason))
        {
         Refuse(StringFormat("%s (%s) : %s", (signal > 0 ? "ACHAT" : "VENTE"), why, reason));
         g_lastSignalBar = iTime(_Symbol, InpTF, 0);
         return;
        }
     }

   //--- Filtre RSI : ne pas acheter un marché déjà trop monté, ni vendre un marché déjà trop baissé
   if(InpUseRSIFilter)
     {
      double rsi[];
      ArraySetAsSeries(rsi, true);
      if(CopyBuffer(g_hRSI, 0, 0, 2, rsi) != 2)
        {
         Refuse("RSI pas encore disponible.");
         return;
        }
      double rv = rsi[InpWaitBarClose ? 1 : 0];
      if(signal > 0 && rv >= InpRSIOverbought)
        {
         Refuse(StringFormat("ACHAT refusé : RSI %.1f >= %.1f (zone de surachat, fin de mouvement possible).", rv, InpRSIOverbought));
         return;
        }
      if(signal < 0 && rv <= InpRSIOversold)
        {
         Refuse(StringFormat("VENTE refusée : RSI %.1f <= %.1f (zone de survente, fin de mouvement possible).", rv, InpRSIOversold));
         return;
        }
     }

   //--- Positions multiples : même sens, et seulement si le prix a encore avancé (jamais d'ajout en perte)
   if(count > 0)
     {
      if(signal != dir)
        {
         Refuse("élan opposé aux positions ouvertes : pas d'entrée contraire.");
         return;
        }
      double progressed = (dir > 0) ? (ask - bestEntry) : (bestEntry - bid);
      if(progressed < InpAddStepPips * g_pip)
        {
         Refuse(StringFormat("ajout : le prix n'a avancé que de %.1f pips (il en faut %.1f).", progressed / g_pip, InpAddStepPips));
         return;
        }
     }

   //--- Stop « sniper » : juste au-delà de la mèche de rejet (+ 0,2 ATR), borné entre 0,5 et 2 ATR
   if(InpStrategy == STRAT_SNIPER && InpSniperStructSL && count == 0 && g_sniperLevel > 0.0)
     {
      double atrS[];
      if(Buf(g_hATR, 0, 2, atrS) && atrS[1] > 0.0)
        {
         double ref = (signal > 0) ? ask : bid;
         double d = MathAbs(ref - g_sniperLevel) + 0.2 * atrS[1];
         d = MathMax(d, 0.5 * atrS[1]);
         d = MathMin(d, 2.0 * atrS[1]);
         if(d > spread + minDist)
            slDist = d;
        }
     }

   //--- 3. Combien de positions ouvrir maintenant ?
   //---    Nouveau signal : une rafale de InpBurstCount positions ; sinon un ajout à la fois.
   double lots = CurrentLots();
   int n = (count == 0) ? InpBurstCount : 1;
   n = (int)MathMin(n, InpMaxPositions - count);

   //--- Plafond de risque : perte totale si tous les SL sont touchés <= InpMaxRiskPct du solde
   double lossOne = LossAtSL(slDist, lots);
   double maxLoss = InpMaxRiskPct / 100.0 * balance;
   if(lossOne > 0.0)
     {
      int allowed = (int)MathFloor(maxLoss / lossOne) - count;
      if(allowed < n)
        {
         Refuse(StringFormat("plafond de risque : %d position(s) possibles au lieu de %d (%.2f par SL, max %.2f au total).",
                             (int)MathMax(allowed, 0), n, lossOne, maxLoss));
         n = allowed;
        }
     }
   if(n <= 0)
      return;

   //--- Marge pour toute la rafale
   ENUM_ORDER_TYPE oType = (signal > 0) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   double entry = (signal > 0) ? ask : bid;
   double sl = NormalizePrice((signal > 0) ? entry - slDist : entry + slDist);
   double margin1 = 0.0;
   double freeM = AccountInfoDouble(ACCOUNT_MARGIN_FREE);
   if(!OrderCalcMargin(oType, _Symbol, lots, entry, margin1) || margin1 <= 0.0)
     {
      Refuse("calcul de marge impossible (symbole non tradable en ce moment ?).");
      return;
     }
   int byMargin = (int)MathFloor(0.5 * freeM / margin1);
   if(byMargin < 1)
     {
      Refuse(StringFormat("marge insuffisante : 1 position de %.2f lot demande %.2f, marge libre %.2f. Baissez InpLots.",
                          lots, margin1, freeM));
      return;
     }
   if(byMargin < n)
     {
      Log(StringFormat("Marge : %d position(s) au lieu de %d (%.2f chacune, marge libre %.2f).", byMargin, n, margin1, freeM));
      n = byMargin;
     }

   //--- 4. Envoi, chaque position avec son SL
   int opened = 0;
   for(int k = 0; k < n; k++)
     {
      bool ok = (signal > 0) ? g_trade.Buy(lots, _Symbol, 0.0, sl, 0.0, "MomentumLab")
                             : g_trade.Sell(lots, _Symbol, 0.0, sl, 0.0, "MomentumLab");
      if(ok)
         opened++;
      else
        {
         Log(StringFormat("Ordre refusé (code %u : %s)", g_trade.ResultRetcode(), g_trade.ResultRetcodeDescription()));
         break;
        }
     }
   g_lastEntry = TimeCurrent();
   if(count == 0)
      g_lastSignalBar = iTime(_Symbol, InpTF, 0);
   if(opened > 0)
     {
      g_status = StringFormat("%s de %d position(s) : %s", (signal > 0 ? "ACHAT" : "VENTE"), opened, why);
      g_statusTime = TimeCurrent();
      Log("   Raison de l'entrée : " + why);
      Log(StringFormat("%s : %d position(s) de %.2f lot vers %.2f | SL %.2f (%.1f pips) | gain visé %.2f chacune -> %.2f si toutes gagnent | perte %.2f si tous les SL sont touchés | total ouvert %d/%d",
                       (signal > 0 ? "ACHAT" : "VENTE"), opened, lots, entry, sl, slDist / g_pip,
                       InpTakeProfitMoney, InpTakeProfitMoney * opened, lossOne * opened, count + opened, InpMaxPositions));
      if(InpTakeProfitMoney > 0.0 && InpTakeProfitMoney < lossOne)
         Log(StringFormat("   Rappel : perte possible par position (%.2f) > gain visé (%.2f) -> il faut gagner plus de %.0f %% des trades (hors frais).",
                          lossOne, InpTakeProfitMoney, 100.0 * lossOne / (lossOne + InpTakeProfitMoney)));
     }
  }

//--- Journal du résultat de chaque clôture (y compris par SL)
void OnTradeTransaction(const MqlTradeTransaction &trans, const MqlTradeRequest &request, const MqlTradeResult &result)
  {
   if(trans.type != TRADE_TRANSACTION_DEAL_ADD || !HistoryDealSelect(trans.deal))
      return;
   if((ulong)HistoryDealGetInteger(trans.deal, DEAL_MAGIC) != InpMagic)
      return;
   long entry = HistoryDealGetInteger(trans.deal, DEAL_ENTRY);
   if(entry != DEAL_ENTRY_OUT && entry != DEAL_ENTRY_OUT_BY)
      return;
   if((ENUM_DEAL_REASON)HistoryDealGetInteger(trans.deal, DEAL_REASON) == DEAL_REASON_SL)
      Log(StringFormat("STOP-LOSS touché : %.2f", HistoryDealGetDouble(trans.deal, DEAL_PROFIT)));
  }
//+------------------------------------------------------------------+
