//+------------------------------------------------------------------+
//|                                                    Grid_Lab.mq5  |
//|  LABORATOIRE : reproduction d'une stratégie de grille/martingale |
//|  du type montré sur les réseaux sociaux, POUR LA TESTER.         |
//|                                                                  |
//|  VERROUILLÉ : fonctionne UNIQUEMENT en testeur ou sur compte     |
//|  DÉMO. Aucun paramètre ne permet de l'utiliser sur compte réel.  |
//+------------------------------------------------------------------+
#property copyright   "Outil de test éducatif - ne pas utiliser en réel"
#property version     "1.00"
#property description "Grille d'achats et/ou de ventes, multiplicateur de lot optionnel (martingale),"
#property description "clôture du panier au prix moyen + X ATR. Protections activables pour comparer."
#property description "Démo et testeur uniquement."

#include <Trade\Trade.mqh>

enum ENUM_GRID_DIR
  {
   GRID_BUY_ONLY  = 0,  // Achats seulement
   GRID_SELL_ONLY = 1,  // Ventes seulement
   GRID_BOTH      = 2,  // Les deux (deux paniers indépendants, compte Hedge)
   GRID_TREND     = 3   // Suivre la tendance (EMA) : un seul sens à la fois
  };

//====================================================================
//                         PARAMÈTRES
//====================================================================
input group "=== Général ==="
input ulong           InpMagic          = 777001;      // Numéro magique (différent de l'autre EA)
input ENUM_GRID_DIR   InpDirection      = GRID_TREND;  // Sens des paniers
input ENUM_TIMEFRAMES InpTrendTF        = PERIOD_M15;  // UT de la tendance (mode GRID_TREND)
input int             InpTrendEMA       = 50;          // EMA de tendance : achats au-dessus, ventes en dessous
input ENUM_TIMEFRAMES InpATRTimeframe   = PERIOD_M15;  // UT de l'ATR (espacement de la grille)
input int             InpATRPeriod      = 14;          // Période ATR

input group "=== Grille ==="
input double          InpBaseLot        = 0.01;        // Lot du premier ordre de chaque panier
input double          InpMultiplier     = 1.5;         // Multiplicateur de lot par niveau (1.0 = grille pure, >1 = martingale)
input double          InpStepATR        = 1.0;         // Espacement entre niveaux = X × ATR
input double          InpTP_ATR         = 0.5;         // Clôture du panier au prix moyen + X × ATR
input int             InpMaxLevels      = 10;          // Nombre max d'ordres par panier
input double          InpMinProfitMoney = 0.0;         // Clôturer aussi dès que le panier gagne X (devise du compte, 0 = désactivé)

input group "=== Protections (mettre 0 pour tester 'comme dans les vidéos') ==="
input double          InpEquityStopPct  = 0.0;         // Tout fermer si les fonds propres perdent X % (0 = désactivé)
input double          InpMaxTotalLots   = 0.0;         // Lots cumulés max, tous paniers (0 = illimité)
input bool            InpStopAfterEquityStop = true;   // Arrêter définitivement l'EA après un stop global

//====================================================================
//                      VARIABLES GLOBALES
//====================================================================
CTrade   g_trade;
int      g_hATR = INVALID_HANDLE;
int      g_hEMA = INVALID_HANDLE;
bool     g_halted = false;

//--- Statistiques de laboratoire
double   g_maxFloatingLoss = 0.0;     // pire perte latente observée (devise du compte)
double   g_maxFloatingPct  = 0.0;     // en % du solde
int      g_maxLevelsSeen   = 0;       // niveau le plus profond atteint
double   g_maxLotsSeen     = 0.0;     // exposition max en lots
int      g_basketsWon      = 0;
int      g_equityStops     = 0;

struct Basket
  {
   int    count;
   double lots;
   double avgPrice;      // prix moyen pondéré
   double extremePrice;  // prix du niveau le plus éloigné (plus bas achat / plus haut vente)
   double lastLot;       // lot du dernier ordre ouvert
   double netProfit;     // profit + swap (latent)
  };

//====================================================================
void Log(const string msg) { Print("[GridLab] ", msg); }

//--- Arrondi d'un lot au pas du symbole (vers le bas), borné au minimum/maximum
double NormalizeLot(double lots)
  {
   double minLot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double maxLot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double step   = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   if(step <= 0.0)
      step = 0.01;
   lots = MathFloor(lots / step + 1e-9) * step;
   if(lots < minLot)
      lots = minLot;
   if(lots > maxLot)
      lots = maxLot;
   int digits = (step >= 1.0) ? 0 : (int)MathCeil(-MathLog10(step) - 1e-9);
   return NormalizeDouble(lots, digits);
  }

//--- ATR de la dernière bougie clôturée
double LastATR()
  {
   double atr[];
   ArraySetAsSeries(atr, true);
   if(CopyBuffer(g_hATR, 0, 0, 2, atr) != 2)
      return 0.0;
   return atr[1];
  }

//--- Lit l'état d'un panier (POSITION_TYPE_BUY ou POSITION_TYPE_SELL)
void ReadBasket(const ENUM_POSITION_TYPE type, Basket &b)
  {
   b.count = 0; b.lots = 0.0; b.avgPrice = 0.0; b.extremePrice = 0.0; b.lastLot = 0.0; b.netProfit = 0.0;
   double weighted = 0.0;
   datetime lastTime = 0;

   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong t = PositionGetTicket(i);
      if(t == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagic) continue;
      if((ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE) != type) continue;

      double vol   = PositionGetDouble(POSITION_VOLUME);
      double price = PositionGetDouble(POSITION_PRICE_OPEN);
      datetime tm  = (datetime)PositionGetInteger(POSITION_TIME);

      b.count++;
      b.lots      += vol;
      weighted    += vol * price;
      b.netProfit += PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);

      if(b.extremePrice == 0.0 ||
         (type == POSITION_TYPE_BUY  && price < b.extremePrice) ||
         (type == POSITION_TYPE_SELL && price > b.extremePrice))
         b.extremePrice = price;

      if(tm >= lastTime)
        {
         lastTime  = tm;
         b.lastLot = vol;
        }
     }
   if(b.lots > 0.0)
      b.avgPrice = weighted / b.lots;
  }

//--- Ferme toutes les positions d'un sens (ou toutes si allTypes)
void CloseBasket(const ENUM_POSITION_TYPE type, const bool allTypes)
  {
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong t = PositionGetTicket(i);
      if(t == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagic) continue;
      if(!allTypes && (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE) != type) continue;
      if(!g_trade.PositionClose(t))
         Log(StringFormat("Échec clôture #%s (code %u)", IntegerToString((long)t), g_trade.ResultRetcode()));
     }
  }

//--- Ouvre un ordre de grille après contrôle de marge
bool OpenLevel(const ENUM_POSITION_TYPE type, const double lots, const int level, const double totalLotsNow)
  {
   if(InpMaxTotalLots > 0.0 && totalLotsNow + lots > InpMaxTotalLots)
     {
      Log(StringFormat("Niveau %d non ouvert : exposition %.2f + %.2f > max %.2f lots.",
                       level, totalLotsNow, lots, InpMaxTotalLots));
      return false;
     }
   ENUM_ORDER_TYPE oType = (type == POSITION_TYPE_BUY) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   double price = (type == POSITION_TYPE_BUY) ? SymbolInfoDouble(_Symbol, SYMBOL_ASK)
                                              : SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double margin = 0.0;
   if(!OrderCalcMargin(oType, _Symbol, lots, price, margin) || margin > AccountInfoDouble(ACCOUNT_MARGIN_FREE))
     {
      Log(StringFormat("Niveau %d non ouvert : marge insuffisante (requise %.2f, libre %.2f). "
                       "En réel, c'est ici que le compte s'approche de l'appel de marge.",
                       level, margin, AccountInfoDouble(ACCOUNT_MARGIN_FREE)));
      return false;
     }
   string cmt = StringFormat("GridLab L%d", level);
   bool ok = (type == POSITION_TYPE_BUY) ? g_trade.Buy(lots, _Symbol, 0.0, 0.0, 0.0, cmt)
                                         : g_trade.Sell(lots, _Symbol, 0.0, 0.0, 0.0, cmt);
   if(ok)
      Log(StringFormat("%s niveau %d : %.2f lot(s) à %.2f",
                       (type == POSITION_TYPE_BUY ? "ACHAT" : "VENTE"), level, lots, g_trade.ResultPrice()));
   else
      Log(StringFormat("Ordre refusé (code %u : %s)", g_trade.ResultRetcode(), g_trade.ResultRetcodeDescription()));
   return ok;
  }

//--- +1 si la dernière bougie clôturée est au-dessus de l'EMA, -1 en dessous, 0 si inconnu
int TrendDirection()
  {
   double ema[];
   MqlRates r[];
   ArraySetAsSeries(ema, true);
   ArraySetAsSeries(r, true);
   if(CopyBuffer(g_hEMA, 0, 0, 2, ema) != 2 || CopyRates(_Symbol, InpTrendTF, 0, 2, r) != 2)
      return 0;
   if(r[1].close > ema[1]) return +1;
   if(r[1].close < ema[1]) return -1;
   return 0;
  }

//====================================================================
int OnInit()
  {
   //--- VERROU : démo ou testeur uniquement, sans dérogation possible
   bool inTester = (bool)MQLInfoInteger(MQL_TESTER) || (bool)MQLInfoInteger(MQL_OPTIMIZATION);
   ENUM_ACCOUNT_TRADE_MODE mode = (ENUM_ACCOUNT_TRADE_MODE)AccountInfoInteger(ACCOUNT_TRADE_MODE);
   if(!inTester && mode != ACCOUNT_TRADE_MODE_DEMO)
     {
      Log("ARRÊT : Grid_Lab est un outil de test. Il ne fonctionne qu'en testeur ou sur compte DÉMO.");
      return INIT_FAILED;
     }

   if(InpBaseLot <= 0.0 || InpMultiplier < 1.0 || InpStepATR <= 0.0 || InpTP_ATR <= 0.0 || InpMaxLevels < 1)
     {
      Log("Paramètres invalides (lot > 0, multiplicateur >= 1, espacements > 0, niveaux >= 1).");
      return INIT_PARAMETERS_INCORRECT;
     }

   g_hATR = iATR(_Symbol, InpATRTimeframe, InpATRPeriod);
   g_hEMA = iMA(_Symbol, InpTrendTF, InpTrendEMA, 0, MODE_EMA, PRICE_CLOSE);
   if(g_hATR == INVALID_HANDLE || g_hEMA == INVALID_HANDLE)
     {
      Log("Impossible de créer les indicateurs.");
      return INIT_FAILED;
     }

   g_trade.SetExpertMagicNumber(InpMagic);
   g_trade.SetDeviationInPoints(500);
   g_trade.SetTypeFillingBySymbol(_Symbol);
   g_trade.LogLevel(LOG_LEVEL_ERRORS);

   //--- Exposition théorique au dernier niveau
   double lot = InpBaseLot, total = 0.0;
   for(int i = 0; i < InpMaxLevels; i++)
     {
      total += NormalizeLot(lot);
      lot *= InpMultiplier;
     }
   Log(StringFormat("Démarrage sur %s | multiplicateur %.2f | %d niveaux max | dernier lot %.2f | exposition max par panier %.2f lots | stop global %s",
                    _Symbol, InpMultiplier, InpMaxLevels, NormalizeLot(InpBaseLot * MathPow(InpMultiplier, InpMaxLevels - 1)),
                    total, (InpEquityStopPct > 0.0 ? DoubleToString(InpEquityStopPct, 1) + " %" : "DÉSACTIVÉ")));
   return INIT_SUCCEEDED;
  }

//====================================================================
void OnDeinit(const int reason)
  {
   if(g_hATR != INVALID_HANDLE)
      IndicatorRelease(g_hATR);
   if(g_hEMA != INVALID_HANDLE)
      IndicatorRelease(g_hEMA);
   Log("===== BILAN DE LABORATOIRE =====");
   Log(StringFormat("Paniers clôturés en gain : %d", g_basketsWon));
   Log(StringFormat("Pire perte latente observée : %.2f %s (%.1f %% du solde)",
                    g_maxFloatingLoss, AccountInfoString(ACCOUNT_CURRENCY), g_maxFloatingPct));
   Log(StringFormat("Niveau le plus profond atteint : %d / %d", g_maxLevelsSeen, InpMaxLevels));
   Log(StringFormat("Exposition max : %.2f lots", g_maxLotsSeen));
   Log(StringFormat("Stops globaux déclenchés : %d", g_equityStops));
  }

//====================================================================
void OnTick()
  {
   if(g_halted)
      return;

   double balance = AccountInfoDouble(ACCOUNT_BALANCE);
   double equity  = AccountInfoDouble(ACCOUNT_EQUITY);

   Basket buys, sells;
   ReadBasket(POSITION_TYPE_BUY, buys);
   ReadBasket(POSITION_TYPE_SELL, sells);

   //--- Statistiques
   double floating = buys.netProfit + sells.netProfit;
   if(floating < g_maxFloatingLoss)
     {
      g_maxFloatingLoss = floating;
      if(balance > 0.0)
         g_maxFloatingPct = -100.0 * floating / balance;
     }
   g_maxLevelsSeen = (int)MathMax(g_maxLevelsSeen, MathMax(buys.count, sells.count));
   g_maxLotsSeen   = MathMax(g_maxLotsSeen, buys.lots + sells.lots);

   //--- Protection globale optionnelle
   if(InpEquityStopPct > 0.0 && balance > 0.0 && equity <= balance * (1.0 - InpEquityStopPct / 100.0))
     {
      g_equityStops++;
      Log(StringFormat("STOP GLOBAL : fonds propres %.2f <= solde %.2f - %.1f %%. Fermeture de tout.",
                       equity, balance, InpEquityStopPct));
      CloseBasket(POSITION_TYPE_BUY, true);
      if(InpStopAfterEquityStop)
        {
         g_halted = true;
         Log("EA arrêté après le stop global (InpStopAfterEquityStop = true).");
        }
      return;
     }

   double atr = LastATR();
   if(atr <= 0.0)
      return;
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double step = InpStepATR * atr;
   double tpDist = InpTP_ATR * atr;
   double totalLots = buys.lots + sells.lots;

   //--- Sens autorisé pour OUVRIR un nouveau panier
   bool allowBuy  = (InpDirection == GRID_BUY_ONLY  || InpDirection == GRID_BOTH);
   bool allowSell = (InpDirection == GRID_SELL_ONLY || InpDirection == GRID_BOTH);
   if(InpDirection == GRID_TREND)
     {
      int trend = TrendDirection();
      allowBuy  = (trend > 0);
      allowSell = (trend < 0);
      //--- Un seul sens à la fois : pas de nouveau panier tant que l'autre est ouvert
      if(sells.count > 0) allowBuy  = false;
      if(buys.count  > 0) allowSell = false;
     }

   //--- Panier ACHAT
   if(buys.count == 0)
     {
      if(allowBuy)
         OpenLevel(POSITION_TYPE_BUY, NormalizeLot(InpBaseLot), 1, totalLots);
     }
   else
      if(bid >= buys.avgPrice + tpDist || (InpMinProfitMoney > 0.0 && buys.netProfit >= InpMinProfitMoney))
        {
         Log(StringFormat("Panier ACHAT clôturé en gain : %d ordres, %.2f lots, résultat %.2f", buys.count, buys.lots, buys.netProfit));
         CloseBasket(POSITION_TYPE_BUY, false);
         g_basketsWon++;
        }
      else
         if(buys.count < InpMaxLevels && ask <= buys.extremePrice - step)
            OpenLevel(POSITION_TYPE_BUY, NormalizeLot(buys.lastLot * InpMultiplier), buys.count + 1, totalLots);

   //--- Panier VENTE
   if(sells.count == 0)
     {
      if(allowSell)
         OpenLevel(POSITION_TYPE_SELL, NormalizeLot(InpBaseLot), 1, totalLots);
     }
   else
      if(ask <= sells.avgPrice - tpDist || (InpMinProfitMoney > 0.0 && sells.netProfit >= InpMinProfitMoney))
        {
         Log(StringFormat("Panier VENTE clôturé en gain : %d ordres, %.2f lots, résultat %.2f", sells.count, sells.lots, sells.netProfit));
         CloseBasket(POSITION_TYPE_SELL, false);
         g_basketsWon++;
        }
      else
         if(sells.count < InpMaxLevels && bid >= sells.extremePrice + step)
            OpenLevel(POSITION_TYPE_SELL, NormalizeLot(sells.lastLot * InpMultiplier), sells.count + 1, totalLots);
  }
//+------------------------------------------------------------------+
