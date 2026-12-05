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
input bool            InpVerboseLog        = false;     // Journaliser chaque refus (très bavard : évalué à chaque tick)

input group "=== Pips ==="
input double          InpPipSize           = 0.0;       // Taille d'un pip en prix (0 = auto : or 0.10, BTC 1.00, forex 10 points)

input group "=== Entrée (élan de la bougie) ==="
input ENUM_TIMEFRAMES InpTF                = PERIOD_M5; // Unité de temps de la bougie suivie
input double          InpMomentumPips      = 5.0;       // Entrée si la bougie en cours a bougé d'au moins X pips depuis son ouverture
input double          InpMaxSpreadPips     = 5.0;       // Pas d'entrée si le spread dépasse X pips
input int             InpCooldownSeconds   = 30;        // Délai minimum entre deux entrées (secondes)

input group "=== Positions multiples (même sens uniquement) ==="
input int             InpMaxPositions      = 3;         // Positions ouvertes max (toutes dans le même sens)
input double          InpAddStepPips       = 5.0;       // Ajout seulement si le prix a encore avancé de X pips en notre faveur

input group "=== Sorties ==="
input double          InpLots              = 0.01;      // Taille de chaque position (lots)
input ENUM_SL_MODE    InpSLMode            = SL_ATR;    // Mode du stop-loss
input double          InpSL_ATR            = 1.5;       // Mode ATR : stop = X × ATR (bougie clôturée de l'UT suivie)
input int             InpATRPeriod         = 14;        // Mode ATR : période de l'ATR
input double          InpStopLossPips      = 30.0;      // Mode fixe : stop-loss en pips
input double          InpTakeProfitMoney   = 1.0;       // Clôturer une position dès qu'elle gagne X (devise du compte)

input group "=== Limites journalières ==="
input double          InpDailyLossPct      = 3.0;       // Stop du jour après -X % du solde (0 = désactivé)
input int             InpMaxTradesPerDay   = 100;       // Trades max par jour (0 = illimité)

//====================================================================
//                      VARIABLES GLOBALES
//====================================================================
CTrade   g_trade;
double   g_pip = 0.0;
int      g_hATR = INVALID_HANDLE;
datetime g_lastEntry = 0;
string   g_lastRefusal = "";

//====================================================================
void Log(const string msg) { Print("[MomentumLab] ", msg); }

//--- Évite de répéter le même refus à chaque tick
void Refuse(const string msg)
  {
   if(!InpVerboseLog || msg == g_lastRefusal)
      return;
   g_lastRefusal = msg;
   Print("[MomentumLab] PAS D'ENTRÉE : ", msg);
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
int OnInit()
  {
   bool inTester = (bool)MQLInfoInteger(MQL_TESTER);
   ENUM_ACCOUNT_TRADE_MODE mode = (ENUM_ACCOUNT_TRADE_MODE)AccountInfoInteger(ACCOUNT_TRADE_MODE);
   if(!inTester && mode == ACCOUNT_TRADE_MODE_REAL && !InpAllowReal)
     {
      Log("ARRÊT : compte RÉEL détecté et InpAllowReal = false.");
      return INIT_FAILED;
     }
   if(InpLots <= 0.0 || InpStopLossPips <= 0.0 || InpSL_ATR <= 0.0 || InpATRPeriod < 1 || InpTakeProfitMoney <= 0.0 ||
      InpMomentumPips <= 0.0 || InpMaxPositions < 1 || InpAddStepPips <= 0.0)
     {
      Log("Paramètres invalides (valeurs strictement positives attendues).");
      return INIT_PARAMETERS_INCORRECT;
     }

   g_pip = DetectPip();
   g_hATR = iATR(_Symbol, InpTF, InpATRPeriod);
   if(g_hATR == INVALID_HANDLE)
     {
      Log("Impossible de créer l'ATR.");
      return INIT_FAILED;
     }
   g_trade.SetExpertMagicNumber(InpMagic);
   g_trade.SetDeviationInPoints(100);
   g_trade.SetTypeFillingBySymbol(_Symbol);
   g_trade.LogLevel(LOG_LEVEL_ERRORS);

   double lots   = NormalizeLot(InpLots);
   string cur    = AccountInfoString(ACCOUNT_CURRENCY);
   if(InpSLMode == SL_FIXED_PIPS)
      Log(StringFormat("Démarrage sur %s | 1 pip = %.5f | SL fixe %.1f pips ≈ perte %.2f %s par position de %.2f lot | gain visé %.2f %s",
                       _Symbol, g_pip, InpStopLossPips, LossAtSL(InpStopLossPips * g_pip, lots), cur, lots, InpTakeProfitMoney, cur));
   else
      Log(StringFormat("Démarrage sur %s | 1 pip = %.5f | SL = %.1f × ATR(%d) %s, variable selon la volatilité | gain visé %.2f %s",
                       _Symbol, g_pip, InpSL_ATR, InpATRPeriod, EnumToString(InpTF), InpTakeProfitMoney, cur));
   return INIT_SUCCEEDED;
  }

void OnDeinit(const int reason)
  {
   if(g_hATR != INVALID_HANDLE)
      IndicatorRelease(g_hATR);
   Log("EA arrêté.");
  }

//====================================================================
void OnTick()
  {
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   if(bid <= 0.0 || ask <= 0.0)
      return;

   //--- 1. Gestion : fermer chaque position dès qu'elle atteint le gain visé
   int    count = 0;
   int    dir = 0;                 // +1 achats ouverts, -1 ventes ouvertes
   double bestEntry = 0.0;         // entrée la plus avancée (pour les ajouts)
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong t = PositionGetTicket(i);
      if(t == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagic) continue;

      double profit = PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
      bool   isBuy  = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
      if(profit >= InpTakeProfitMoney)
        {
         if(g_trade.PositionClose(t))
            Log(StringFormat("Gain encaissé : %s fermé à +%.2f", (isBuy ? "achat" : "vente"), profit));
         continue;
        }
      double open = PositionGetDouble(POSITION_PRICE_OPEN);
      count++;
      dir = isBuy ? +1 : -1;
      if(bestEntry == 0.0 || (isBuy && open > bestEntry) || (!isBuy && open < bestEntry))
         bestEntry = open;
     }

   //--- 2. Conditions d'entrée
   if(count >= InpMaxPositions)
      return;
   if(TimeCurrent() - g_lastEntry < InpCooldownSeconds)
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
   if(spread > InpMaxSpreadPips * g_pip)
     {
      Refuse(StringFormat("spread %.1f pips > max %.1f.", spread / g_pip, InpMaxSpreadPips));
      return;
     }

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

   //--- Élan de la bougie en cours
   double barOpen = iOpen(_Symbol, InpTF, 0);
   if(barOpen <= 0.0)
      return;
   double move = bid - barOpen;
   int signal = 0;
   if(move >= InpMomentumPips * g_pip)
      signal = +1;
   else
      if(move <= -InpMomentumPips * g_pip)
         signal = -1;
   if(signal == 0)
      return;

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
         return;
     }

   //--- 3. Envoi avec SL obligatoire
   double lots = NormalizeLot(InpLots);
   ENUM_ORDER_TYPE oType = (signal > 0) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   double entry = (signal > 0) ? ask : bid;
   double sl = NormalizePrice((signal > 0) ? entry - slDist : entry + slDist);

   double margin = 0.0;
   if(!OrderCalcMargin(oType, _Symbol, lots, entry, margin) || margin > 0.5 * AccountInfoDouble(ACCOUNT_MARGIN_FREE))
     {
      Refuse("marge insuffisante.");
      return;
     }

   bool ok = (signal > 0) ? g_trade.Buy(lots, _Symbol, 0.0, sl, 0.0, "MomentumLab")
                          : g_trade.Sell(lots, _Symbol, 0.0, sl, 0.0, "MomentumLab");
   g_lastEntry = TimeCurrent();
   if(ok)
     {
      double loss = LossAtSL(slDist, lots);
      Log(StringFormat("%s %.2f lot à %.2f | SL %.2f (%.1f pips, perte possible %.2f) | gain visé %.2f | élan %.1f pips | position %d/%d",
                       (signal > 0 ? "ACHAT" : "VENTE"), lots, g_trade.ResultPrice(), sl, slDist / g_pip, loss,
                       InpTakeProfitMoney, move / g_pip, count + 1, InpMaxPositions));
      if(InpTakeProfitMoney < loss)
         Log(StringFormat("   Rappel : perte possible (%.2f) > gain visé (%.2f) -> il faut gagner plus de %.0f %% des trades (hors frais).",
                          loss, InpTakeProfitMoney, 100.0 * loss / (loss + InpTakeProfitMoney)));
     }
   else
      Log(StringFormat("Ordre refusé (code %u : %s)", g_trade.ResultRetcode(), g_trade.ResultRetcodeDescription()));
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
