//+------------------------------------------------------------------+
//| MAE_Portfolio.mqh : module 5 (discipline) appliqué à tous les     |
//| modules : une position par actif, positions corrélées limitées.   |
//| Et module 6 (rigueur) : statistiques par actif et par module.     |
//+------------------------------------------------------------------+
bool HasOurPosition(const string sym)
  {
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong t = PositionGetTicket(i);
      if(t == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) == sym && IsOurMagic(PositionGetInteger(POSITION_MAGIC)))
         return true;
     }
   return false;
  }

//--- Sens du pari sur le dollar : +1 = dollar à la hausse, -1 = dollar à la baisse, 0 = non compté
int UsdBet(const string sym, const int dir)
  {
   string up = sym;
   StringToUpper(up);
   if(StringLen(InpCorrExclude) > 0)
     {
      string ex = InpCorrExclude;
      StringToUpper(ex);
      if(StringFind(up, ex) >= 0)
         return 0;                                // BTC compté à part
     }
   string base  = SymbolInfoString(sym, SYMBOL_CURRENCY_BASE);
   string quote = SymbolInfoString(sym, SYMBOL_CURRENCY_PROFIT);
   if(base == "USD")  return dir;                 // acheter USDJPY = parier sur le dollar
   if(quote == "USD") return -dir;                // acheter EURUSD ou l'or = parier contre le dollar
   return 0;
  }

bool CorrelationAllows(const string sym, const int dir, string &why)
  {
   int bet = UsdBet(sym, dir);
   if(bet == 0)
      return true;
   int same = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong t = PositionGetTicket(i);
      if(t == 0) continue;
      if(!IsOurMagic(PositionGetInteger(POSITION_MAGIC))) continue;
      int pdir = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) ? +1 : -1;
      if(UsdBet(PositionGetString(POSITION_SYMBOL), pdir) == bet)
         same++;
     }
   if(same >= InpMaxSameUsdBet)
     {
      why = StringFormat("déjà %d position(s) qui parient sur le dollar %s : positions corrélées limitées à %d",
                         same, (bet > 0 ? "en hausse" : "en baisse"), InpMaxSameUsdBet);
      return false;
     }
   return true;
  }

//====================================================================
//   Statistiques par actif et par module (affichées à l'arrêt du robot
//   et à la fin d'un test, et écrites dans MAE_stats_*.csv)
//====================================================================
void PrintStats()
  {
   if(!HistorySelect(0, TimeCurrent() + 60))
      return;
   //--- 1. résultat net de chaque position (toutes ses transactions, frais compris)
   long   pid[];
   string pkey[];
   double pnet[];
   int total = HistoryDealsTotal();
   for(int i = 0; i < total; i++)
     {
      ulong d = HistoryDealGetTicket(i);
      if(d == 0) continue;
      long magic = HistoryDealGetInteger(d, DEAL_MAGIC);
      if(!IsOurMagic(magic)) continue;
      long id = HistoryDealGetInteger(d, DEAL_POSITION_ID);
      double net = HistoryDealGetDouble(d, DEAL_PROFIT) + HistoryDealGetDouble(d, DEAL_SWAP) +
                   HistoryDealGetDouble(d, DEAL_COMMISSION) + HistoryDealGetDouble(d, DEAL_FEE);
      int k = -1;
      for(int j = ArraySize(pid) - 1; j >= 0; j--)
         if(pid[j] == id) { k = j; break; }
      if(k < 0)
        {
         k = ArraySize(pid);
         ArrayResize(pid, k + 1);
         ArrayResize(pkey, k + 1);
         ArrayResize(pnet, k + 1);
         pid[k] = id;
         pkey[k] = HistoryDealGetString(d, DEAL_SYMBOL) + " | " + ModuleName(ModuleFromMagic(magic));
         pnet[k] = 0.0;
        }
      pnet[k] += net;
     }
   if(ArraySize(pid) == 0)
     {
      Log("Statistiques : aucun trade du robot dans l'historique.");
      return;
     }
   //--- 2. regroupement par « actif | module », dans l'ordre chronologique
   string key[];
   int    n[], wins[];
   double gp[], gl[], cum[], peak[], dd[];
   for(int k = 0; k < ArraySize(pid); k++)
     {
      int g = -1;
      for(int j = 0; j < ArraySize(key); j++)
         if(key[j] == pkey[k]) { g = j; break; }
      if(g < 0)
        {
         g = ArraySize(key);
         ArrayResize(key, g + 1); ArrayResize(n, g + 1); ArrayResize(wins, g + 1);
         ArrayResize(gp, g + 1); ArrayResize(gl, g + 1); ArrayResize(cum, g + 1);
         ArrayResize(peak, g + 1); ArrayResize(dd, g + 1);
         key[g] = pkey[k]; n[g] = 0; wins[g] = 0; gp[g] = 0; gl[g] = 0; cum[g] = 0; peak[g] = 0; dd[g] = 0;
        }
      n[g]++;
      if(pnet[k] >= 0.0) { wins[g]++; gp[g] += pnet[k]; }
      else               gl[g] += pnet[k];
      cum[g] += pnet[k];
      if(cum[g] > peak[g]) peak[g] = cum[g];
      if(peak[g] - cum[g] > dd[g]) dd[g] = peak[g] - cum[g];
     }
   string cur = AccountInfoString(ACCOUNT_CURRENCY);
   string file = "MAE_stats_" + IntegerToString(AccountInfoInteger(ACCOUNT_LOGIN)) + (InTester() ? "_testeur" : "") + ".csv";
   int h = FileOpen(file, FILE_WRITE | FILE_CSV | FILE_ANSI | FILE_COMMON, ';');
   if(h != INVALID_HANDLE)
      FileWrite(h, "actif_module", "trades", "gagnants_pct", "profit_factor", "resultat_net", "gain_moyen_par_trade", "drawdown_max_trades_clotures");
   Log("===== STATISTIQUES PAR ACTIF ET PAR MODULE (trades clôturés, frais compris) =====");
   for(int g = 0; g < ArraySize(key); g++)
     {
      double pf  = (gl[g] < 0.0) ? gp[g] / -gl[g] : 0.0;
      double avg = cum[g] / n[g];
      Log(StringFormat("%s : %d trades | %.0f %% gagnants | facteur de profit %s | net %.2f %s | moyenne par trade %+.2f | drawdown max %.2f",
                       key[g], n[g], 100.0 * wins[g] / n[g], (gl[g] < 0.0 ? DoubleToString(pf, 2) : "n/a (aucune perte)"),
                       cum[g], cur, avg, dd[g]));
      if(h != INVALID_HANDLE)
         FileWrite(h, key[g], n[g], DoubleToString(100.0 * wins[g] / n[g], 1), DoubleToString(pf, 2),
                   DoubleToString(cum[g], 2), DoubleToString(avg, 2), DoubleToString(dd[g], 2));
     }
   if(h != INVALID_HANDLE)
     {
      FileClose(h);
      Log("Statistiques écrites dans " + file + " (dossier commun).");
     }
  }
