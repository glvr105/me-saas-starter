//+------------------------------------------------------------------+
//|                                               MultiAsset_EA.mq5  |
//|  Robot multi-actifs (EURUSD, GBPUSD, USDJPY, XAUUSD, BTCUSD).     |
//|  Priorité 1 : protéger le capital. Priorité 2 : un gain moyen par |
//|  trade positif après frais. Aucun rendement n'est promis.         |
//|                                                                    |
//|  ÉTAPE 2 : module 1 (tendance Donchian) + gestion du risque.      |
//|  Un seul robot, posé sur UN graphique, surveille tous les actifs.  |
//+------------------------------------------------------------------+
#property copyright   "Laboratoire démo"
#property version     "0.20"
#property description "Multi-actifs : module 1 (cassure Donchian 20/10, stop 2 ATR, H4) + gestion du risque non désactivable."
#property description "Refuse un compte réel sauf InpAllowReal = true."

//====================================================================
//                         PARAMÈTRES
//====================================================================
input group "=== Sécurité ==="
input bool            InpAllowReal          = false;  // Autoriser un compte RÉEL (false = démo/testeur uniquement)
input int             InpMagicBase          = 7100;   // Base des numéros magiques (module 1 = 710001)
input bool            InpResetDrawdownHalt  = false;  // Lever l'ARRÊT COMPLET -10 % (à remettre sur false ensuite)

input group "=== Actifs (noms exacts chez votre courtier, séparés par des virgules) ==="
input string          InpSymbols            = "EURUSD,GBPUSD,USDJPY,XAUUSD,BTCUSD";

input group "=== Module 1 : tendance (Dennis / Seykota) ==="
input bool            InpUseTurtle          = true;      // Activer le module 1
input ENUM_TIMEFRAMES InpTurtleTF           = PERIOD_H4; // Unité de temps
input int             InpEntryLen           = 20;        // Entrée : cassure du canal de N bougies
input int             InpExitLen            = 10;        // Sortie : cassure inverse du canal de N bougies
input int             InpATRLen             = 20;        // Période de l'ATR
input double          InpStopATR            = 2.0;       // Stop = X × ATR
input int             InpSignalMaxAgeMin    = 30;        // Ignorer un signal si la bougie a clôturé il y a plus de X min (après un redémarrage)

input group "=== Gestion du risque (NON désactivable : valeurs plus prudentes seulement) ==="
input double          InpRiskPct            = 0.5;    // Risque par trade, % du capital (maximum 0,5)
input double          InpMaxOpenRiskPct     = 1.5;    // Risque total ouvert, % du capital (maximum 1,5)
input double          InpDailyStopPct       = 2.0;    // Arrêt pour la journée à -X % (maximum 2)
input double          InpMaxDrawdownPct     = 10.0;   // Arrêt complet à -X % depuis le plus haut (maximum 10)
input bool            InpCloseOnDailyStop   = false;  // À -2 % sur la journée : fermer aussi les positions ouvertes (sinon elles gardent leur stop)
input double          InpCommissionPerLot   = 0.0;    // Commission aller-retour par lot (devise du compte), comptée dans le risque
input double          InpMaxSpreadPctStop   = 10.0;   // Pas d'entrée si le spread dépasse X % de la distance du stop

input group "=== Discipline : positions corrélées ==="
input int             InpMaxSameUsdBet      = 2;      // Positions max qui parient dans le même sens sur le dollar
input string          InpCorrExclude        = "BTC";  // Actif compté à part (texte contenu dans le nom)

input group "=== Annonces économiques ==="
input int             InpNewsMinutes        = 30;     // Pas d'entrée X min avant ni après une annonce majeure (minimum 30)
input string          InpNewsFile           = "MAE_news.csv"; // Fichier des annonces pour le TESTEUR (dossier commun)

#include "MAE_Common.mqh"
#include "MAE_Journal.mqh"
#include "MAE_Execution.mqh"
#include "MAE_News.mqh"
#include "MAE_Risk.mqh"
#include "MAE_Portfolio.mqh"
#include "MAE_ModTurtle.mqh"

//====================================================================
//                 TENTATIVE D'ENTRÉE (MODULE 1)
//====================================================================
void Refuse(const int idx, const int module, const int dir, const string reason)
  {
   string sym = g_sym[idx].name;
   string msg = StringFormat("%s refusé : %s", (dir > 0 ? "ACHAT" : "VENTE"), reason);
   SetStatus(idx, msg);
   Log(sym + " " + ModuleName(module) + " : " + msg);
   double pt = SymbolInfoDouble(sym, SYMBOL_POINT);
   double spr = (pt > 0.0) ? (SymbolInfoDouble(sym, SYMBOL_ASK) - SymbolInfoDouble(sym, SYMBOL_BID)) / pt : 0.0;
   JournalWrite(sym, module, "REFUS", dir, 0, 0, 0, 0, spr, 0, 0, reason, "");
  }

void TryTurtleEntry(const int idx)
  {
   string sym = g_sym[idx].name;
   double slDist = 0.0;
   string why = "";
   int dir = TurtleSignal(idx, slDist, why);
   if(dir == 0)
     {
      SetStatus(idx, why);
      return;
     }
   string reason;
   //--- 1. Arrêts du jour et arrêt complet
   if(!RiskAllowsEntries(reason))              { Refuse(idx, MAE_MOD_TURTLE, dir, reason); return; }
   //--- 2. Le courtier accepte-t-il un ordre ?
   if(!SymbolTradable(sym, dir, reason))       { Refuse(idx, MAE_MOD_TURTLE, dir, reason); return; }
   //--- 3. Discipline : une position par actif, positions corrélées limitées
   if(HasOurPosition(sym))                     { Refuse(idx, MAE_MOD_TURTLE, dir, "une position du robot est déjà ouverte sur cet actif"); return; }
   if(!CorrelationAllows(sym, dir, reason))    { Refuse(idx, MAE_MOD_TURTLE, dir, reason); return; }
   //--- 4. Annonces économiques
   if(NewsBlocked(sym, reason))                { Refuse(idx, MAE_MOD_TURTLE, dir, reason + StringFormat(" (pas d'entrée %d min avant/après)", InpNewsMinutes)); return; }
   //--- 5. Spread
   MqlTick tk;
   if(!SymbolInfoTick(sym, tk))                { Refuse(idx, MAE_MOD_TURTLE, dir, "pas de prix"); return; }
   double spread = tk.ask - tk.bid;
   if(spread > InpMaxSpreadPctStop / 100.0 * slDist)
     {
      Refuse(idx, MAE_MOD_TURTLE, dir, StringFormat("spread trop élevé (%.1f %% du stop, maximum %.0f %%)", 100.0 * spread / slDist, InpMaxSpreadPctStop));
      return;
     }
   //--- 6. Stop, distance minimale du courtier
   double entry = (dir > 0) ? tk.ask : tk.bid;
   double sl = NormalizePriceSym(sym, entry - dir * slDist);
   if(!StopsLevelOk(sym, dir, sl, reason))     { Refuse(idx, MAE_MOD_TURTLE, dir, reason); return; }
   //--- 7. Lot (0,5 % par trade, 1,5 % au total, lot minimum)
   ENUM_ORDER_TYPE type = (dir > 0) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   double risk = 0.0;
   double lots = CalcLots(sym, type, entry, sl, risk, reason);
   if(lots <= 0.0)                             { Refuse(idx, MAE_MOD_TURTLE, dir, reason); return; }
   //--- 8. Marge
   if(!MarginOk(sym, type, lots, entry, reason)) { Refuse(idx, MAE_MOD_TURTLE, dir, reason); return; }
   //--- 9. Envoi, avec le stop
   if(OpenMarket(sym, MAE_MOD_TURTLE, dir, lots, sl, why, risk))
      SetStatus(idx, StringFormat("%s %.2f lot ouvert (risque %.2f) : %s", (dir > 0 ? "ACHAT" : "VENTE"), lots, risk, why));
   else
      SetStatus(idx, "ordre refusé par le serveur (voir Journal)");
  }

//====================================================================
//                 BOUCLE PRINCIPALE (toutes les 5 s)
//====================================================================
void Process()
  {
   RiskUpdate();
   for(int i = 0; i < ArraySize(g_sym); i++)
     {
      if(!g_sym[i].ok || !InpUseTurtle)
         continue;
      datetime b0 = iTime(g_sym[i].name, InpTurtleTF, 0);
      if(b0 == 0)
        {
         SetStatus(i, "historique en cours de chargement");
         continue;
        }
      if(b0 == g_sym[i].lastBar)
         continue;
      g_sym[i].lastBar = b0;                       // nouvelle bougie H4 : la précédente vient de clôturer
      TurtleManageExits(i);
      long age = (long)(TimeCurrent() - b0);
      if(age > (long)InpSignalMaxAgeMin * 60)
        {
         SetStatus(i, "bougie H4 clôturée depuis trop longtemps (redémarrage) : signal ignoré, attente de la suivante");
         continue;
        }
      TryTurtleEntry(i);
     }
   ShowPanel();
  }

//====================================================================
//                          PANNEAU
//====================================================================
void ShowPanel()
  {
   double eq   = AccountInfoDouble(ACCOUNT_EQUITY);
   double cap  = Capital();
   double ddPk = (g_peakEquity > 0.0) ? 100.0 * (g_peakEquity - eq) / g_peakEquity : 0.0;
   double dayP = (g_dayStartEquity > 0.0) ? 100.0 * (eq - g_dayStartEquity) / g_dayStartEquity : 0.0;
   double orisk = (cap > 0.0) ? 100.0 * OpenRiskMoney() / cap : 0.0;
   string why;
   bool allowed = RiskAllowsEntries(why);
   string txt = StringFormat("MultiAsset_EA (étape 2 : module 1) | fonds propres %.2f %s | plus haut %.2f (-%.2f %%) | jour %+.2f %% | risque ouvert %.2f %% / %.1f %%\n"
                             "Entrées : %s | annonces : %s\n",
                             eq, AccountInfoString(ACCOUNT_CURRENCY), g_peakEquity, ddPk, dayP, orisk, g_maxOpenPct,
                             (allowed ? "autorisées" : why), g_newsMode);
   for(int i = 0; i < ArraySize(g_sym); i++)
     {
      string pos = "";
      for(int k = PositionsTotal() - 1; k >= 0; k--)
        {
         ulong t = PositionGetTicket(k);
         if(t == 0) continue;
         if(PositionGetString(POSITION_SYMBOL) != g_sym[i].name || !IsOurMagic(PositionGetInteger(POSITION_MAGIC))) continue;
         pos = StringFormat(" [%s %.2f, %+.2f]", (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY ? "achat" : "vente"),
                            PositionGetDouble(POSITION_VOLUME), PositionGetDouble(POSITION_PROFIT));
        }
      txt += StringFormat("%s%s : %s\n", g_sym[i].name, pos,
                          (g_sym[i].ok ? (g_sym[i].statusTime > 0 ? TimeToString(g_sym[i].statusTime, TIME_DATE | TIME_MINUTES) + " " : "") + g_sym[i].status
                                       : "SYMBOLE INTROUVABLE : vérifiez son nom exact"));
     }
   Comment(txt);
  }

//====================================================================
int OnInit()
  {
   //--- Blocage du compte réel
   ENUM_ACCOUNT_TRADE_MODE mode = (ENUM_ACCOUNT_TRADE_MODE)AccountInfoInteger(ACCOUNT_TRADE_MODE);
   if(!InTester() && mode == ACCOUNT_TRADE_MODE_REAL && !InpAllowReal)
     {
      Log("ARRÊT : compte RÉEL détecté et InpAllowReal = false.");
      return INIT_FAILED;
     }
   //--- Gestion du risque : on refuse toute valeur moins prudente que les règles
   if(InpRiskPct <= 0.0 || InpRiskPct > 0.5 || InpMaxOpenRiskPct <= 0.0 || InpMaxOpenRiskPct > 1.5 ||
      InpDailyStopPct <= 0.0 || InpDailyStopPct > 2.0 || InpMaxDrawdownPct <= 0.0 || InpMaxDrawdownPct > 10.0 ||
      InpNewsMinutes < 30 || InpMaxSpreadPctStop <= 0.0 || InpCommissionPerLot < 0.0 || InpMaxSameUsdBet < 1)
     {
      Log("REFUS DE DÉMARRER : gestion du risque non négociable. Maximums : 0,5 % par trade, 1,5 % ouvert, "
          "-2 % par jour, -10 % depuis le plus haut ; annonces : 30 min minimum.");
      return INIT_PARAMETERS_INCORRECT;
     }
   if(InpEntryLen < 2 || InpExitLen < 2 || InpATRLen < 2 || InpStopATR <= 0.0 || InpSignalMaxAgeMin < 1)
     {
      Log("Paramètres du module 1 invalides.");
      return INIT_PARAMETERS_INCORRECT;
     }
   g_riskPct = InpRiskPct; g_maxOpenPct = InpMaxOpenRiskPct; g_dayStopPct = InpDailyStopPct; g_maxDDPct = InpMaxDrawdownPct;

   //--- Actifs
   string list[];
   int n = StringSplit(InpSymbols, (ushort)',', list);
   ArrayResize(g_sym, 0);
   for(int i = 0; i < n; i++)
     {
      string s = list[i];
      StringTrimLeft(s);
      StringTrimRight(s);
      if(s == "") continue;
      int k = ArraySize(g_sym);
      ArrayResize(g_sym, k + 1);
      g_sym[k].name = s;
      g_sym[k].lastBar = 0;
      g_sym[k].status = "en attente de la prochaine clôture H4";
      g_sym[k].statusTime = 0;
      g_sym[k].hATR = INVALID_HANDLE;
      g_sym[k].ok = SymbolSelect(s, true);
      if(!g_sym[k].ok)
        {
         Log("ATTENTION : symbole « " + s + " » introuvable chez ce courtier. Corrigez InpSymbols.");
         continue;
        }
      g_sym[k].hATR = iATR(s, InpTurtleTF, InpATRLen);
      if(g_sym[k].hATR == INVALID_HANDLE)
        {
         Log("ATTENTION : ATR impossible sur " + s + ".");
         g_sym[k].ok = false;
        }
     }
   if(ArraySize(g_sym) == 0)
     {
      Log("Aucun actif valide dans InpSymbols.");
      return INIT_PARAMETERS_INCORRECT;
     }

   JournalInit();
   NewsInit();
   StateLoad();
   if(InpResetDrawdownHalt)
     {
      g_ddHalt = false;
      g_peakEquity = AccountInfoDouble(ACCOUNT_EQUITY);
      Log("Arrêt complet levé MANUELLEMENT, nouveau plus haut = fonds propres actuels. Remettez InpResetDrawdownHalt sur false.");
      JournalWrite("", 0, "REPRISE_MANUELLE", 0, 0, 0, 0, 0, 0, 0, 0, "arrêt complet levé par l'utilisateur", "");
     }
   if(g_peakEquity <= 0.0)
      g_peakEquity = AccountInfoDouble(ACCOUNT_EQUITY);
   RiskUpdate();
   StateSave();

   Log(StringFormat("Démarrage : %d actif(s) | capital %.2f %s | risque %.2f %% par trade, %.2f %% ouvert max | arrêts -%.1f %% jour, -%.1f %% depuis le plus haut | annonces : %s",
                    ArraySize(g_sym), Capital(), AccountInfoString(ACCOUNT_CURRENCY), g_riskPct, g_maxOpenPct, g_dayStopPct, g_maxDDPct, g_newsMode));
   int found = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong t = PositionGetTicket(i);
      if(t != 0 && IsOurMagic(PositionGetInteger(POSITION_MAGIC))) found++;
     }
   if(found > 0)
      Log(StringFormat("Reprise : %d position(s) du robot retrouvée(s) grâce aux numéros magiques ; elles restent gérées.", found));

   EventSetTimer(5);
   ShowPanel();
   return INIT_SUCCEEDED;
  }

void OnDeinit(const int reason)
  {
   EventKillTimer();
   StateSave();
   PrintStats();
   for(int i = 0; i < ArraySize(g_sym); i++)
      if(g_sym[i].hATR != INVALID_HANDLE)
         IndicatorRelease(g_sym[i].hATR);
   Comment("");
   Log("Robot arrêté.");
  }

void OnTimer() { Process(); }
void OnTick()  { Process(); }

//--- Journal de chaque clôture : résultat net de la position (frais compris)
void OnTradeTransaction(const MqlTradeTransaction &trans, const MqlTradeRequest &request, const MqlTradeResult &result)
  {
   if(trans.type != TRADE_TRANSACTION_DEAL_ADD || !HistoryDealSelect(trans.deal))
      return;
   long magic = HistoryDealGetInteger(trans.deal, DEAL_MAGIC);
   if(!IsOurMagic(magic))
      return;
   long entry = HistoryDealGetInteger(trans.deal, DEAL_ENTRY);
   if(entry != DEAL_ENTRY_OUT && entry != DEAL_ENTRY_OUT_BY)
      return;
   string sym   = HistoryDealGetString(trans.deal, DEAL_SYMBOL);
   double price = HistoryDealGetDouble(trans.deal, DEAL_PRICE);
   double vol   = HistoryDealGetDouble(trans.deal, DEAL_VOLUME);
   long   posId = HistoryDealGetInteger(trans.deal, DEAL_POSITION_ID);
   ENUM_DEAL_REASON r = (ENUM_DEAL_REASON)HistoryDealGetInteger(trans.deal, DEAL_REASON);
   int dir = (HistoryDealGetInteger(trans.deal, DEAL_TYPE) == DEAL_TYPE_SELL) ? +1 : -1;   // sens de la position fermée
   string how = (r == DEAL_REASON_SL) ? "stop touché" : (r == DEAL_REASON_TP) ? "objectif touché" :
                (r == DEAL_REASON_SO) ? "stop out du courtier" : (g_closeReason != "" ? g_closeReason : "fermeture");
   g_closeReason = "";
   double net = 0.0;
   if(HistorySelectByPosition(posId))
      for(int i = 0; i < HistoryDealsTotal(); i++)
        {
         ulong d = HistoryDealGetTicket(i);
         if(d == 0) continue;
         net += HistoryDealGetDouble(d, DEAL_PROFIT) + HistoryDealGetDouble(d, DEAL_SWAP) +
                HistoryDealGetDouble(d, DEAL_COMMISSION) + HistoryDealGetDouble(d, DEAL_FEE);
        }
   Log(StringFormat("%s %s : clôture (%s), résultat net %+.2f %s", sym, ModuleName(ModuleFromMagic(magic)), how, net, AccountInfoString(ACCOUNT_CURRENCY)));
   JournalWrite(sym, ModuleFromMagic(magic), "SORTIE", dir, vol, 0, price, 0, 0, 0, 0, how, DoubleToString(net, 2));
  }
//+------------------------------------------------------------------+
