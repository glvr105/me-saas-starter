//+------------------------------------------------------------------+
//|                                            BTC_Scalper_Safe.mq5  |
//|  Scalper BTCUSD (CFD) achat/vente - priorité absolue au risque   |
//|                                                                  |
//|  AVERTISSEMENT : outil éducatif. Aucun rendement n'est promis.   |
//|  À utiliser d'abord en backtest, puis en compte DÉMO.            |
//+------------------------------------------------------------------+
#property copyright   "Usage éducatif - aucune garantie de résultat"
#property version     "1.00"
#property description "Scalper BTCUSD : tendance EMA50 M15, pullback EMA 9/21, filtre ADX,"
#property description "divergence RSI, cassure N bougies, SL/TP en ATR, gestion du risque stricte."
#property description "Refuse de démarrer sur un compte réel sauf si InpAllowReal = true."

#include <Trade\Trade.mqh>

//--- Unités de temps autorisées pour les entrées (M1 ou M5 uniquement)
enum ENUM_ENTRY_TF
  {
   ENTRY_M1 = 1,   // M1
   ENTRY_M5 = 5    // M5
  };

//====================================================================
//                         PARAMÈTRES
//====================================================================
input group "=== Sécurité ==="
input bool          InpAllowReal          = false;      // Autoriser un compte RÉEL (false = démo uniquement)
input ulong         InpMagic              = 20261205;   // Numéro magique
input bool          InpVerboseLog         = true;       // Journaliser chaque refus d'entrée

input group "=== Unités de temps ==="
input ENUM_ENTRY_TF   InpEntryTF          = ENTRY_M5;   // UT d'entrée (M1 ou M5)
input ENUM_TIMEFRAMES InpTrendTF          = PERIOD_M15; // UT de tendance de fond

input group "=== Tendance & pullback ==="
input int           InpTrendEMA           = 50;         // Période EMA de tendance (UT tendance)
input int           InpFastEMA            = 9;          // EMA rapide (UT entrée)
input int           InpSlowEMA            = 21;         // EMA lente (UT entrée)
input int           InpPullbackBars       = 3;          // Le pullback doit avoir touché la zone EMA dans les N dernières bougies

input group "=== Filtre de force (ADX) ==="
input int           InpADXPeriod          = 14;         // Période ADX
input double        InpADXMin             = 20.0;       // ADX minimum

input group "=== Anticipation ==="
input bool          InpUseRSIDivergence   = true;       // Bloquer l'entrée si divergence RSI contraire
input int           InpRSIPeriod          = 14;         // Période RSI
input int           InpDivLookback        = 20;         // Fenêtre de recherche de divergence (bougies)
input bool          InpUseBreakout        = true;       // Exiger la cassure du plus haut/bas de N bougies
input int           InpBreakoutBars       = 3;          // N bougies pour la cassure

input group "=== Volatilité (ATR) ==="
input int           InpATRPeriod          = 14;         // Période ATR
input int           InpATRAvgPeriod       = 100;        // Bougies pour la moyenne de l'ATR
input double        InpATRMinRatio        = 0.5;        // Pas de trade si ATR < X × moyenne (marché mort)
input double        InpATRMaxRatio        = 3.0;        // Pas de trade si ATR > X × moyenne (marché en panique)
input double        InpSL_ATR             = 1.5;        // Stop-loss = X × ATR
input double        InpTP_ATR             = 1.5;        // Take-profit = X × ATR (doit être >= SL)

input group "=== Gestion du risque ==="
input double        InpRiskPercent        = 0.5;        // Risque par trade en % du solde (max autorisé 2 %)
input double        InpCommissionPerLot   = 0.0;        // Commission aller-retour par lot (devise du compte)
input double        InpMaxSpreadPctATR    = 15.0;       // Spread max en % de l'ATR
input int           InpMaxSlippagePoints  = 300;        // Glissement max accepté à l'ouverture (points)
input double        InpBE_R               = 0.8;        // Break-even déclenché à X R de gain
input double        InpBE_LockR           = 0.1;        // Au break-even, SL placé à entrée + X R (couvre les frais)
input bool          InpUseTrailing        = false;      // Trailing stop en ATR (après le break-even)
input double        InpTrail_ATR          = 1.0;        // Distance du trailing = X × ATR
input int           InpMaxBarsInTrade     = 12;         // Sortie forcée après N bougies (0 = désactivé)

input group "=== Limites journalières ==="
input double        InpDailyLossPct       = 2.0;        // Stop du jour après -X % (résultat clôturé du jour)
input int           InpMaxConsecLosses    = 3;          // Stop du jour après N pertes consécutives
input int           InpMaxTradesPerDay    = 10;         // Nombre max de trades par jour

//====================================================================
//                      VARIABLES GLOBALES
//====================================================================
CTrade          g_trade;
ENUM_TIMEFRAMES g_tf;                 // UT d'entrée convertie
int             g_hTrendEMA = INVALID_HANDLE;
int             g_hFastEMA  = INVALID_HANDLE;
int             g_hSlowEMA  = INVALID_HANDLE;
int             g_hADX      = INVALID_HANDLE;
int             g_hRSI      = INVALID_HANDLE;
int             g_hATR      = INVALID_HANDLE;
datetime        g_lastBarTime = 0;
string          g_gvPrefix  = "";     // préfixe des variables globales du terminal

const double    HARD_MAX_RISK_PCT = 2.0;   // plafond de sécurité codé en dur

//--- Statistiques du jour (calculées depuis l'historique)
struct DayStats
  {
   double closedPnL;      // résultat net clôturé du jour
   int    trades;         // nombre d'entrées du jour
   int    consecLosses;   // pertes consécutives en cours (aujourd'hui)
  };

//====================================================================
//                       JOURNALISATION
//====================================================================
void Log(const string msg)
  {
   Print("[BTCScalper] ", msg);
  }

void Refuse(const string msg)
  {
   if(InpVerboseLog)
      Print("[BTCScalper] ENTRÉE REFUSÉE : ", msg);
  }

//====================================================================
//                       OUTILS DIVERS
//====================================================================
//--- Copie d'un buffer d'indicateur en mode "série" (index 0 = bougie en cours)
bool CopyBuf(const int handle, const int buffer, const int count, double &arr[])
  {
   ArraySetAsSeries(arr, true);
   return (CopyBuffer(handle, buffer, 0, count, arr) == count);
  }

//--- Arrondit un prix au pas de cotation du symbole
double NormalizePrice(const double price)
  {
   double tickSize = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   if(tickSize <= 0.0)
      return NormalizeDouble(price, _Digits);
   return NormalizeDouble(MathRound(price / tickSize) * tickSize, _Digits);
  }

//--- Distance minimale imposée par le courtier (stops level / freeze level), en prix
double BrokerMinDistance()
  {
   long stops  = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL);
   long freeze = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_FREEZE_LEVEL);
   return MathMax((double)stops, (double)freeze) * _Point;
  }

//--- Nombre de décimales du pas de volume (0.01 -> 2)
int VolumeDigits(const double step)
  {
   if(step <= 0.0 || step >= 1.0)
      return 0;
   return (int)MathCeil(-MathLog10(step) - 1e-9);
  }

//--- Sélectionne la position de cet EA (symbole + magique). Renvoie false si aucune.
bool SelectMyPosition(ulong &ticket)
  {
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong t = PositionGetTicket(i);       // sélectionne aussi la position
      if(t == 0)
         continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol)
         continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagic)
         continue;
      ticket = t;
      return true;
     }
   return false;
  }

//--- ATR de la dernière bougie clôturée
double LastClosedATR()
  {
   double atr[];
   if(!CopyBuf(g_hATR, 0, 2, atr))
      return 0.0;
   return atr[1];
  }

//--- Nom de la variable globale qui mémorise le SL initial d'une position
string RiskGVName(const ulong ticket)
  {
   return g_gvPrefix + "R_" + IntegerToString((long)ticket);
  }

//--- Distance de risque initial (1R) d'une position, en prix
double GetInitialRisk(const ulong ticket, const double openPrice, const double tp)
  {
   string name = RiskGVName(ticket);
   if(GlobalVariableCheck(name))
     {
      double initialSL = GlobalVariableGet(name);
      double r = MathAbs(openPrice - initialSL);
      if(r > 0.0)
         return r;
     }
   //--- Secours (ex. redémarrage sans variable globale) : déduit du TP, jamais modifié par l'EA
   if(tp > 0.0 && InpTP_ATR > 0.0)
      return MathAbs(tp - openPrice) * InpSL_ATR / InpTP_ATR;
   return 0.0;
  }

//====================================================================
//                  STATISTIQUES JOURNALIÈRES
//====================================================================
bool GetDayStats(DayStats &s)
  {
   s.closedPnL    = 0.0;
   s.trades       = 0;
   s.consecLosses = 0;

   datetime now      = TimeCurrent();
   datetime dayStart = (datetime)((long)now - ((long)now % 86400));   // minuit, heure serveur
   if(!HistorySelect(dayStart, now + 60))
      return false;

   int total = HistoryDealsTotal();
   for(int i = 0; i < total; i++)                  // ordre chronologique
     {
      ulong d = HistoryDealGetTicket(i);
      if(d == 0)
         continue;
      if(HistoryDealGetString(d, DEAL_SYMBOL) != _Symbol)
         continue;
      if((ulong)HistoryDealGetInteger(d, DEAL_MAGIC) != InpMagic)
         continue;

      double net = HistoryDealGetDouble(d, DEAL_PROFIT)
                   + HistoryDealGetDouble(d, DEAL_SWAP)
                   + HistoryDealGetDouble(d, DEAL_COMMISSION)
                   + HistoryDealGetDouble(d, DEAL_FEE);
      s.closedPnL += net;

      long entry = HistoryDealGetInteger(d, DEAL_ENTRY);
      if(entry == DEAL_ENTRY_IN)
         s.trades++;
      else
         if(entry == DEAL_ENTRY_OUT || entry == DEAL_ENTRY_OUT_BY)
           {
            if(net < 0.0)
               s.consecLosses++;
            else
               s.consecLosses = 0;
           }
     }
   return true;
  }

//====================================================================
//                    CALCUL DE LA TAILLE DE LOT
//====================================================================
//--- Renvoie 0 (et la raison) si le trade ne peut pas respecter le risque prévu.
double CalcLots(const int dir, const double entry, const double sl, string &why)
  {
   double tickSize  = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   double tickValue = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   double tickValueLoss = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE_LOSS);
   double minLot    = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double maxLot    = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double step      = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);

   if(tickSize <= 0.0 || tickValue <= 0.0 || step <= 0.0 || minLot <= 0.0)
     {
      why = "propriétés du symbole invalides (tick size / tick value / pas de volume)";
      return 0.0;
     }

   double dist = MathAbs(entry - sl);
   if(dist <= 0.0)
     {
      why = "distance de stop nulle";
      return 0.0;
     }

   //--- Perte pour 1 lot si le SL est touché (on prend la valeur la plus prudente)
   double tv = MathMax(tickValue, tickValueLoss);
   double lossPerLot = dist / tickSize * tv;

   //--- Contrôle croisé avec le calcul du serveur (conversion de devise incluse)
   double p = 0.0;
   ENUM_ORDER_TYPE type = (dir > 0) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   if(OrderCalcProfit(type, _Symbol, 1.0, entry, sl, p) && p < 0.0)
      lossPerLot = MathMax(lossPerLot, -p);

   lossPerLot += InpCommissionPerLot;   // frais aller-retour
   if(lossPerLot <= 0.0)
     {
      why = "perte par lot incalculable";
      return 0.0;
     }

   //--- Base la plus prudente : min(solde, fonds propres)
   double base      = MathMin(AccountInfoDouble(ACCOUNT_BALANCE), AccountInfoDouble(ACCOUNT_EQUITY));
   double riskMoney = base * InpRiskPercent / 100.0;
   double rawLots   = riskMoney / lossPerLot;

   //--- Arrondi TOUJOURS vers le bas au pas de volume
   double lots = MathFloor(rawLots / step) * step;

   if(lots < minLot)
     {
      why = StringFormat("le lot minimum (%.2f) risquerait %.2f %s > risque prévu %.2f %s -> pas de trade (jamais d'arrondi au-dessus)",
                         minLot, minLot * lossPerLot, AccountInfoString(ACCOUNT_CURRENCY),
                         riskMoney, AccountInfoString(ACCOUNT_CURRENCY));
      return 0.0;
     }
   if(lots > maxLot)
      lots = MathFloor(maxLot / step) * step;

   lots = NormalizeDouble(lots, VolumeDigits(step));
   why  = StringFormat("risque %.2f %s (%.2f %%), perte/lot %.2f, lot %.2f",
                       lots * lossPerLot, AccountInfoString(ACCOUNT_CURRENCY),
                       InpRiskPercent, lossPerLot, lots);
   return lots;
  }

//====================================================================
//                     DIVERGENCE RSI
//====================================================================
//--- dir > 0 : cherche une divergence BAISSIÈRE (bloque les achats)
//--- dir < 0 : cherche une divergence HAUSSIÈRE (bloque les ventes)
//--- Méthode simple : on compare l'extrême de prix de la moitié récente
//--- de la fenêtre à celui de la moitié ancienne, et le RSI à ces deux points.
bool HasOpposingDivergence(const int dir, const MqlRates &r[], const double &rsi[], const int lookback)
  {
   int half = lookback / 2;
   if(half < 2)
      return false;

   int iRecent = 1, iOld = half + 1;
   for(int i = 1; i <= half; i++)
     {
      if(dir > 0 && r[i].high > r[iRecent].high)
         iRecent = i;
      if(dir < 0 && r[i].low < r[iRecent].low)
         iRecent = i;
     }
   for(int i = half + 1; i <= lookback; i++)
     {
      if(dir > 0 && r[i].high > r[iOld].high)
         iOld = i;
      if(dir < 0 && r[i].low < r[iOld].low)
         iOld = i;
     }

   if(dir > 0)   // prix : plus haut plus haut, RSI : plus haut plus bas
      return (r[iRecent].high > r[iOld].high && rsi[iRecent] < rsi[iOld]);
   // prix : plus bas plus bas, RSI : plus bas plus haut
   return (r[iRecent].low < r[iOld].low && rsi[iRecent] > rsi[iOld]);
  }

//====================================================================
//                     INITIALISATION
//====================================================================
int OnInit()
  {
   g_tf       = (ENUM_TIMEFRAMES)InpEntryTF;
   g_gvPrefix = "BTCSc_" + IntegerToString((long)InpMagic) + "_";

   //--- 1. Sécurité : refus du compte réel (hors testeur)
   bool inTester = (bool)MQLInfoInteger(MQL_TESTER);
   ENUM_ACCOUNT_TRADE_MODE accMode = (ENUM_ACCOUNT_TRADE_MODE)AccountInfoInteger(ACCOUNT_TRADE_MODE);
   if(!inTester && accMode == ACCOUNT_TRADE_MODE_REAL && !InpAllowReal)
     {
      Log("ARRÊT : compte RÉEL détecté et InpAllowReal = false. L'EA ne démarre pas.");
      return INIT_FAILED;
     }
   if(!inTester && accMode == ACCOUNT_TRADE_MODE_REAL)
      Log("ATTENTION : fonctionnement sur compte RÉEL autorisé par InpAllowReal.");

   //--- 2. Contrôle des paramètres (le risque n'est pas négociable)
   if(InpRiskPercent <= 0.0 || InpRiskPercent > HARD_MAX_RISK_PCT)
     {
      Log(StringFormat("Paramètre refusé : risque %.2f %% (autorisé : >0 et <= %.1f %%).", InpRiskPercent, HARD_MAX_RISK_PCT));
      return INIT_PARAMETERS_INCORRECT;
     }
   if(InpSL_ATR <= 0.0 || InpTP_ATR < InpSL_ATR)
     {
      Log("Paramètre refusé : il faut SL_ATR > 0 et TP_ATR >= SL_ATR (ratio gain/risque >= 1:1).");
      return INIT_PARAMETERS_INCORRECT;
     }
   if(InpFastEMA <= 0 || InpSlowEMA <= InpFastEMA || InpTrendEMA <= 0)
     {
      Log("Paramètre refusé : périodes EMA incohérentes (il faut 0 < rapide < lente).");
      return INIT_PARAMETERS_INCORRECT;
     }
   if(PeriodSeconds(InpTrendTF) <= PeriodSeconds(g_tf))
     {
      Log("Paramètre refusé : l'UT de tendance doit être supérieure à l'UT d'entrée.");
      return INIT_PARAMETERS_INCORRECT;
     }
   if(InpBE_R <= 0.0 || InpBE_LockR < 0.0 || InpBE_LockR >= InpBE_R)
     {
      Log("Paramètre refusé : il faut BE_R > 0 et 0 <= BE_LockR < BE_R.");
      return INIT_PARAMETERS_INCORRECT;
     }
   if(InpDailyLossPct <= 0.0 || InpMaxConsecLosses <= 0 || InpMaxTradesPerDay <= 0)
     {
      Log("Paramètre refusé : les limites journalières doivent être > 0.");
      return INIT_PARAMETERS_INCORRECT;
     }
   if(InpATRMinRatio <= 0.0 || InpATRMaxRatio <= InpATRMinRatio || InpATRAvgPeriod < 10)
     {
      Log("Paramètre refusé : filtres ATR incohérents.");
      return INIT_PARAMETERS_INCORRECT;
     }
   if(InpPullbackBars < 1 || InpBreakoutBars < 1 || InpDivLookback < 4 || InpMaxSpreadPctATR <= 0.0)
     {
      Log("Paramètre refusé : pullback/cassure/divergence/spread incohérents.");
      return INIT_PARAMETERS_INCORRECT;
     }

   //--- 3. Avertissements d'environnement
   if((ENUM_ACCOUNT_MARGIN_MODE)AccountInfoInteger(ACCOUNT_MARGIN_MODE) != ACCOUNT_MARGIN_MODE_RETAIL_HEDGING)
      Log("Avertissement : le compte n'est pas en mode Hedge. L'EA reste limité à une position.");
   if(StringFind(_Symbol, "BTC") < 0)
      Log("Avertissement : symbole " + _Symbol + " — cet EA est conçu et réglé pour BTCUSD.");

   //--- 4. Indicateurs
   g_hTrendEMA = iMA(_Symbol, InpTrendTF, InpTrendEMA, 0, MODE_EMA, PRICE_CLOSE);
   g_hFastEMA  = iMA(_Symbol, g_tf, InpFastEMA, 0, MODE_EMA, PRICE_CLOSE);
   g_hSlowEMA  = iMA(_Symbol, g_tf, InpSlowEMA, 0, MODE_EMA, PRICE_CLOSE);
   g_hADX      = iADX(_Symbol, g_tf, InpADXPeriod);
   g_hRSI      = iRSI(_Symbol, g_tf, InpRSIPeriod, PRICE_CLOSE);
   g_hATR      = iATR(_Symbol, g_tf, InpATRPeriod);
   if(g_hTrendEMA == INVALID_HANDLE || g_hFastEMA == INVALID_HANDLE || g_hSlowEMA == INVALID_HANDLE ||
      g_hADX == INVALID_HANDLE || g_hRSI == INVALID_HANDLE || g_hATR == INVALID_HANDLE)
     {
      Log("Erreur : impossible de créer les indicateurs.");
      return INIT_FAILED;
     }

   //--- 5. Objet de trading
   g_trade.SetExpertMagicNumber(InpMagic);
   g_trade.SetDeviationInPoints(InpMaxSlippagePoints);
   g_trade.SetTypeFillingBySymbol(_Symbol);
   g_trade.LogLevel(LOG_LEVEL_ERRORS);

   //--- On attend la prochaine nouvelle bougie : pas d'entrée sur un signal déjà "vieux"
   g_lastBarTime = iTime(_Symbol, g_tf, 0);

   Log(StringFormat("Démarrage OK sur %s | entrée %s | tendance %s | risque %.2f %% | magique %s | compte %s",
                    _Symbol, EnumToString(g_tf), EnumToString(InpTrendTF), InpRiskPercent, IntegerToString((long)InpMagic),
                    (accMode == ACCOUNT_TRADE_MODE_REAL ? "RÉEL" : "démo/concours")));
   return INIT_SUCCEEDED;
  }

//====================================================================
//                     DÉSINITIALISATION
//====================================================================
void OnDeinit(const int reason)
  {
   if(g_hTrendEMA != INVALID_HANDLE) IndicatorRelease(g_hTrendEMA);
   if(g_hFastEMA  != INVALID_HANDLE) IndicatorRelease(g_hFastEMA);
   if(g_hSlowEMA  != INVALID_HANDLE) IndicatorRelease(g_hSlowEMA);
   if(g_hADX      != INVALID_HANDLE) IndicatorRelease(g_hADX);
   if(g_hRSI      != INVALID_HANDLE) IndicatorRelease(g_hRSI);
   if(g_hATR      != INVALID_HANDLE) IndicatorRelease(g_hATR);
   Log("EA arrêté (raison " + IntegerToString(reason) + ").");
  }

//====================================================================
//                        BOUCLE PRINCIPALE
//====================================================================
void OnTick()
  {
   //--- À chaque tick : protection de la position (SL de secours, BE, trailing)
   ManageOpenPosition();

   //--- Le reste uniquement à l'ouverture d'une nouvelle bougie d'entrée
   datetime barTime = iTime(_Symbol, g_tf, 0);
   if(barTime == 0 || barTime == g_lastBarTime)
      return;
   g_lastBarTime = barTime;

   if(CheckTimeExit())
      return;               // pas de ré-entrée sur la même bougie qu'une sortie forcée

   TryEntry();
  }

//====================================================================
//               GESTION DE LA POSITION OUVERTE
//====================================================================
void ManageOpenPosition()
  {
   ulong ticket = 0;
   if(!SelectMyPosition(ticket))
      return;

   bool   isBuy = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
   double open  = PositionGetDouble(POSITION_PRICE_OPEN);
   double sl    = PositionGetDouble(POSITION_SL);
   double tp    = PositionGetDouble(POSITION_TP);
   double bid   = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double ask   = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double price = isBuy ? bid : ask;            // prix auquel on clôturerait
   double minDist = BrokerMinDistance();
   double atr   = LastClosedATR();

   //--- 1. Filet de sécurité : une position SANS stop-loss n'est jamais tolérée
   if(sl == 0.0)
     {
      double dist = (atr > 0.0) ? InpSL_ATR * atr : MathAbs(tp - open) * InpSL_ATR / MathMax(InpTP_ATR, 1e-9);
      double emergencySL = NormalizePrice(isBuy ? open - dist : open + dist);
      bool valid = isBuy ? (price - emergencySL > minDist) : (emergencySL - price > minDist);
      if(dist > 0.0 && valid && g_trade.PositionModify(ticket, emergencySL, tp))
        {
         Log(StringFormat("SL manquant détecté -> SL de secours posé à %.2f", emergencySL));
         GlobalVariableSet(RiskGVName(ticket), emergencySL);
        }
      else
        {
         Log("SL manquant et impossible à poser -> clôture immédiate de la position.");
         g_trade.PositionClose(ticket);
        }
      return;
     }

   double R = GetInitialRisk(ticket, open, tp);
   if(R <= 0.0)
      return;

   double profitDist = isBuy ? (price - open) : (open - price);
   if(profitDist < InpBE_R * R)
      return;                                    // pas encore 0,8 R de gain

   //--- 2. Break-even : SL à entrée + petite marge (couvre spread/commission)
   double newSL   = sl;
   double beLevel = isBuy ? open + InpBE_LockR * R : open - InpBE_LockR * R;
   if(isBuy && sl < beLevel)
      newSL = beLevel;
   if(!isBuy && sl > beLevel)
      newSL = beLevel;

   //--- 3. Trailing optionnel (uniquement une fois le break-even atteint)
   if(InpUseTrailing && atr > 0.0)
     {
      double trail = isBuy ? price - InpTrail_ATR * atr : price + InpTrail_ATR * atr;
      if(isBuy && trail > newSL)
         newSL = trail;
      if(!isBuy && trail < newSL)
         newSL = trail;
     }

   newSL = NormalizePrice(newSL);

   //--- On ne déplace le SL que dans le sens favorable et d'un pas significatif
   double tickSize = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   double minStep  = MathMax(tickSize, (atr > 0.0 ? 0.05 * atr : tickSize));
   bool improves   = isBuy ? (newSL >= sl + minStep) : (newSL <= sl - minStep);
   if(!improves)
      return;

   //--- Respect des distances minimales du courtier
   if(isBuy && price - newSL <= minDist)
      return;
   if(!isBuy && newSL - price <= minDist)
      return;

   if(g_trade.PositionModify(ticket, newSL, tp))
      Log(StringFormat("SL déplacé %.2f -> %.2f (gain actuel %.2f R)", sl, newSL, profitDist / R));
   else
      Log(StringFormat("Échec modification SL (code %u : %s)", g_trade.ResultRetcode(), g_trade.ResultRetcodeDescription()));
  }

//--- Sortie forcée après N bougies. Renvoie true si une position a été clôturée.
bool CheckTimeExit()
  {
   if(InpMaxBarsInTrade <= 0)
      return false;
   ulong ticket = 0;
   if(!SelectMyPosition(ticket))
      return false;

   datetime openTime = (datetime)PositionGetInteger(POSITION_TIME);
   int barsOpen = iBarShift(_Symbol, g_tf, openTime, false);
   if(barsOpen < InpMaxBarsInTrade)
      return false;

   if(g_trade.PositionClose(ticket))
      Log(StringFormat("Sortie forcée : position ouverte depuis %d bougies (max %d).", barsOpen, InpMaxBarsInTrade));
   else
      Log(StringFormat("Échec de la sortie forcée (code %u : %s)", g_trade.ResultRetcode(), g_trade.ResultRetcodeDescription()));
   return true;
  }

//====================================================================
//                   RECHERCHE D'UNE ENTRÉE
//====================================================================
void TryEntry()
  {
   //--- Une seule position à la fois
   ulong existing = 0;
   if(SelectMyPosition(existing))
     {
      Refuse("une position est déjà ouverte (une seule à la fois).");
      return;
     }
   GlobalVariablesDeleteAll(g_gvPrefix + "R_");   // nettoyage des anciennes positions

   //--- Autorisations de trading
   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) || !MQLInfoInteger(MQL_TRADE_ALLOWED))
     {
      Refuse("le trading automatique est désactivé dans le terminal.");
      return;
     }
   ENUM_SYMBOL_TRADE_MODE symMode = (ENUM_SYMBOL_TRADE_MODE)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_MODE);
   if(symMode == SYMBOL_TRADE_MODE_DISABLED || symMode == SYMBOL_TRADE_MODE_CLOSEONLY)
     {
      Refuse("le symbole n'accepte pas de nouvelles positions.");
      return;
     }

   //--- Limites journalières
   DayStats ds;
   if(!GetDayStats(ds))
     {
      Refuse("historique des transactions indisponible.");
      return;
     }
   double balance     = AccountInfoDouble(ACCOUNT_BALANCE);
   double dayStartBal = balance - ds.closedPnL;
   if(dayStartBal > 0.0 && ds.closedPnL <= -InpDailyLossPct / 100.0 * dayStartBal)
     {
      Refuse(StringFormat("STOP DU JOUR : perte du jour %.2f (%.2f %%) >= %.2f %%.",
                          ds.closedPnL, 100.0 * ds.closedPnL / dayStartBal, InpDailyLossPct));
      return;
     }
   if(ds.consecLosses >= InpMaxConsecLosses)
     {
      Refuse(StringFormat("STOP DU JOUR : %d pertes consécutives.", ds.consecLosses));
      return;
     }
   if(ds.trades >= InpMaxTradesPerDay)
     {
      Refuse(StringFormat("STOP DU JOUR : %d trades déjà pris (max %d).", ds.trades, InpMaxTradesPerDay));
      return;
     }

   //--- Données de marché
   int need = (int)MathMax(InpATRAvgPeriod, MathMax(InpDivLookback, MathMax(InpPullbackBars, InpBreakoutBars + 1))) + 2;
   MqlRates rates[];
   ArraySetAsSeries(rates, true);
   double emaFast[], emaSlow[], adx[], pdi[], mdi[], rsi[], atr[], emaTrend[];
   MqlRates trendRates[];
   ArraySetAsSeries(trendRates, true);

   if(CopyRates(_Symbol, g_tf, 0, need, rates) != need ||
      !CopyBuf(g_hFastEMA, 0, need, emaFast) || !CopyBuf(g_hSlowEMA, 0, need, emaSlow) ||
      !CopyBuf(g_hADX, 0, need, adx) || !CopyBuf(g_hADX, 1, need, pdi) || !CopyBuf(g_hADX, 2, need, mdi) ||
      !CopyBuf(g_hRSI, 0, need, rsi) || !CopyBuf(g_hATR, 0, need, atr) ||
      CopyRates(_Symbol, InpTrendTF, 0, 3, trendRates) != 3 || !CopyBuf(g_hTrendEMA, 0, 3, emaTrend))
     {
      Refuse("données/indicateurs pas encore prêts (historique insuffisant).");
      return;
     }

   //--- 1. Tendance de fond (bougie M15 clôturée vs EMA 50)
   int dir = 0;
   if(trendRates[1].close > emaTrend[1])
      dir = +1;
   else
      if(trendRates[1].close < emaTrend[1])
         dir = -1;
   if(dir == 0)
     {
      Refuse("prix exactement sur l'EMA de tendance : pas de sens défini.");
      return;
     }
   string side = (dir > 0) ? "ACHAT" : "VENTE";
   if(symMode == SYMBOL_TRADE_MODE_LONGONLY && dir < 0) { Refuse("symbole en achat seulement."); return; }
   if(symMode == SYMBOL_TRADE_MODE_SHORTONLY && dir > 0) { Refuse("symbole en vente seulement."); return; }

   //--- 2. Volatilité : ATR ni trop bas ni trop haut
   double atr1 = atr[1];
   double atrSum = 0.0;
   for(int i = 1; i <= InpATRAvgPeriod; i++)
      atrSum += atr[i];
   double atrAvg = atrSum / InpATRAvgPeriod;
   if(atrAvg <= 0.0 || atr1 <= 0.0)
     {
      Refuse("ATR invalide.");
      return;
     }
   double atrRatio = atr1 / atrAvg;
   if(atrRatio < InpATRMinRatio)
     {
      Refuse(StringFormat("%s : marché mort (ATR = %.2f × moyenne < %.2f).", side, atrRatio, InpATRMinRatio));
      return;
     }
   if(atrRatio > InpATRMaxRatio)
     {
      Refuse(StringFormat("%s : volatilité anormale (ATR = %.2f × moyenne > %.2f).", side, atrRatio, InpATRMaxRatio));
      return;
     }

   //--- 3. Spread
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double spread = ask - bid;
   if(bid <= 0.0 || ask <= 0.0 || spread > InpMaxSpreadPctATR / 100.0 * atr1)
     {
      Refuse(StringFormat("%s : spread %.2f = %.1f %% de l'ATR (max %.1f %%).",
                          side, spread, 100.0 * spread / atr1, InpMaxSpreadPctATR));
      return;
     }

   //--- 4. Alignement des EMA 9/21 dans le sens de la tendance
   if((dir > 0 && emaFast[1] <= emaSlow[1]) || (dir < 0 && emaFast[1] >= emaSlow[1]))
     {
      Refuse(StringFormat("%s : EMA %d/%d non alignées avec la tendance.", side, InpFastEMA, InpSlowEMA));
      return;
     }

   //--- 5. Pullback : une des N dernières bougies a touché la zone EMA 9/21
   bool touched = false;
   for(int i = 1; i <= InpPullbackBars; i++)
     {
      double zoneTop = MathMax(emaFast[i], emaSlow[i]);
      double zoneBot = MathMin(emaFast[i], emaSlow[i]);
      if(dir > 0 && rates[i].low <= zoneTop)
         touched = true;
      if(dir < 0 && rates[i].high >= zoneBot)
         touched = true;
     }
   if(!touched)
     {
      Refuse(StringFormat("%s : pas de pullback sur la zone EMA %d/%d dans les %d dernières bougies.",
                          side, InpFastEMA, InpSlowEMA, InpPullbackBars));
      return;
     }

   //--- 6. Bougie de confirmation clôturée dans le sens du trade, au-delà de l'EMA rapide
   bool confirm = (dir > 0) ? (rates[1].close > rates[1].open && rates[1].close > emaFast[1])
                            : (rates[1].close < rates[1].open && rates[1].close < emaFast[1]);
   if(!confirm)
     {
      Refuse(StringFormat("%s : pas de bougie de confirmation.", side));
      return;
     }

   //--- 7. Force : ADX et +DI/-DI
   bool diOk = (dir > 0) ? (pdi[1] > mdi[1]) : (mdi[1] > pdi[1]);
   if(adx[1] < InpADXMin || !diOk)
     {
      Refuse(StringFormat("%s : force insuffisante (ADX %.1f, +DI %.1f, -DI %.1f, seuil %.1f).",
                          side, adx[1], pdi[1], mdi[1], InpADXMin));
      return;
     }

   //--- 8. Divergence RSI contraire = risque de fin de mouvement
   if(InpUseRSIDivergence && HasOpposingDivergence(dir, rates, rsi, InpDivLookback))
     {
      Refuse(StringFormat("%s : divergence RSI %s détectée (fin de mouvement possible).",
                          side, (dir > 0 ? "baissière" : "haussière")));
      return;
     }

   //--- 9. Cassure du plus haut/plus bas des N bougies précédentes
   if(InpUseBreakout)
     {
      double level = (dir > 0) ? rates[2].high : rates[2].low;
      for(int i = 2; i <= InpBreakoutBars + 1; i++)
        {
         if(dir > 0)
            level = MathMax(level, rates[i].high);
         else
            level = MathMin(level, rates[i].low);
        }
      bool broke = (dir > 0) ? (rates[1].close > level) : (rates[1].close < level);
      if(!broke)
        {
         Refuse(StringFormat("%s : pas de cassure du %s des %d bougies précédentes (%.2f).",
                             side, (dir > 0 ? "plus haut" : "plus bas"), InpBreakoutBars, level));
         return;
        }
     }

   //--- 10. Calcul SL / TP (multiples d'ATR, ratio >= 1:1 conservé)
   double slDist = InpSL_ATR * atr1;
   double minDist = BrokerMinDistance() + spread;
   if(slDist < minDist)
      slDist = minDist;                         // élargi -> le lot sera réduit d'autant
   double tpDist = slDist * (InpTP_ATR / InpSL_ATR);

   double entry = (dir > 0) ? ask : bid;
   double sl = NormalizePrice((dir > 0) ? entry - slDist : entry + slDist);
   double tp = NormalizePrice((dir > 0) ? entry + tpDist : entry - tpDist);

   //--- 11. Taille de position
   string why = "";
   double lots = CalcLots(dir, entry, sl, why);
   if(lots <= 0.0)
     {
      Refuse(side + " : " + why);
      return;
     }

   //--- 12. Marge disponible
   double margin = 0.0;
   ENUM_ORDER_TYPE oType = (dir > 0) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   if(!OrderCalcMargin(oType, _Symbol, lots, entry, margin) ||
      margin > 0.9 * AccountInfoDouble(ACCOUNT_MARGIN_FREE))
     {
      Refuse(StringFormat("%s : marge insuffisante (requise %.2f, libre %.2f).",
                          side, margin, AccountInfoDouble(ACCOUNT_MARGIN_FREE)));
      return;
     }

   //--- 13. Envoi de l'ordre, TOUJOURS avec SL et TP
   Log(StringFormat("SIGNAL %s | prix %.2f | SL %.2f | TP %.2f | ATR %.2f (%.2f× moy.) | ADX %.1f | spread %.2f | %s",
                    side, entry, sl, tp, atr1, atrRatio, adx[1], spread, why));
   bool sent = (dir > 0) ? g_trade.Buy(lots, _Symbol, 0.0, sl, tp, "BTCScalper")
                         : g_trade.Sell(lots, _Symbol, 0.0, sl, tp, "BTCScalper");
   uint rc = g_trade.ResultRetcode();
   if(!sent || (rc != TRADE_RETCODE_DONE && rc != TRADE_RETCODE_PLACED))
     {
      Log(StringFormat("Ordre %s REJETÉ (code %u : %s).", side, rc, g_trade.ResultRetcodeDescription()));
      return;
     }

   //--- Mémorise le SL initial pour calculer R (break-even / trailing), même après redémarrage
   ulong ticket = 0;
   if(SelectMyPosition(ticket))
     {
      double realSL = PositionGetDouble(POSITION_SL);
      GlobalVariableSet(RiskGVName(ticket), (realSL > 0.0 ? realSL : sl));
     }
   Log(StringFormat("Position %s ouverte : %.2f lot(s) à %.2f.", side, g_trade.ResultVolume(), g_trade.ResultPrice()));
  }

//====================================================================
//         JOURNAL DES CLÔTURES (résultat de chaque trade)
//====================================================================
void OnTradeTransaction(const MqlTradeTransaction &trans,
                        const MqlTradeRequest &request,
                        const MqlTradeResult &result)
  {
   if(trans.type != TRADE_TRANSACTION_DEAL_ADD)
      return;
   if(!HistoryDealSelect(trans.deal))
      return;
   if((ulong)HistoryDealGetInteger(trans.deal, DEAL_MAGIC) != InpMagic)
      return;
   if(HistoryDealGetString(trans.deal, DEAL_SYMBOL) != _Symbol)
      return;

   long entry = HistoryDealGetInteger(trans.deal, DEAL_ENTRY);
   if(entry != DEAL_ENTRY_OUT && entry != DEAL_ENTRY_OUT_BY)
      return;

   double net = HistoryDealGetDouble(trans.deal, DEAL_PROFIT)
                + HistoryDealGetDouble(trans.deal, DEAL_SWAP)
                + HistoryDealGetDouble(trans.deal, DEAL_COMMISSION)
                + HistoryDealGetDouble(trans.deal, DEAL_FEE);
   ENUM_DEAL_REASON reason = (ENUM_DEAL_REASON)HistoryDealGetInteger(trans.deal, DEAL_REASON);
   Log(StringFormat("Position clôturée : résultat net %.2f %s (%s).",
                    net, AccountInfoString(ACCOUNT_CURRENCY), EnumToString(reason)));
  }
//+------------------------------------------------------------------+
