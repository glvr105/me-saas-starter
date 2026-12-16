//+------------------------------------------------------------------+
//| MAE_Execution.mqh : envoi et fermeture des ordres, avec toutes   |
//| les vérifications du courtier                                     |
//+------------------------------------------------------------------+
#include <Trade\Trade.mqh>
CTrade g_trade;
string g_closeReason = "";   // raison de la dernière fermeture demandée par le robot (pour le journal)

//--- Le symbole accepte-t-il un ordre dans ce sens ?
bool SymbolTradable(const string sym, const int dir, string &why)
  {
   ENUM_SYMBOL_TRADE_MODE m = (ENUM_SYMBOL_TRADE_MODE)SymbolInfoInteger(sym, SYMBOL_TRADE_MODE);
   if(m == SYMBOL_TRADE_MODE_DISABLED || m == SYMBOL_TRADE_MODE_CLOSEONLY)
     {
      why = "le courtier n'autorise pas de nouvelle position sur ce symbole";
      return false;
     }
   if((m == SYMBOL_TRADE_MODE_LONGONLY && dir < 0) || (m == SYMBOL_TRADE_MODE_SHORTONLY && dir > 0))
     {
      why = "le courtier n'autorise que l'autre sens sur ce symbole";
      return false;
     }
   if(!(bool)TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) || !(bool)MQLInfoInteger(MQL_TRADE_ALLOWED))
     {
      why = "le trading algorithmique est désactivé (bouton Algo Trading)";
      return false;
     }
   return true;
  }

//--- Le stop respecte-t-il la distance minimale du courtier (stops level / freeze level) ?
bool StopsLevelOk(const string sym, const int dir, const double sl, string &why)
  {
   double pt   = SymbolInfoDouble(sym, SYMBOL_POINT);
   double minD = MathMax((double)SymbolInfoInteger(sym, SYMBOL_TRADE_STOPS_LEVEL),
                         (double)SymbolInfoInteger(sym, SYMBOL_TRADE_FREEZE_LEVEL)) * pt;
   double bid = SymbolInfoDouble(sym, SYMBOL_BID), ask = SymbolInfoDouble(sym, SYMBOL_ASK);
   double dist = (dir > 0) ? bid - sl : sl - ask;
   if(dist <= minD)
     {
      why = StringFormat("stop trop proche pour le courtier (%.1f points, minimum %.1f)", dist / pt, minD / pt);
      return false;
     }
   return true;
  }

//--- Marge suffisante ? On garde au moins 20 % de la marge libre.
bool MarginOk(const string sym, const ENUM_ORDER_TYPE type, const double lots, const double price, string &why)
  {
   double margin = 0.0;
   if(!OrderCalcMargin(type, sym, lots, price, margin))
     {
      why = "calcul de marge impossible (erreur " + IntegerToString(GetLastError()) + ")";
      return false;
     }
   double freeM = AccountInfoDouble(ACCOUNT_MARGIN_FREE);
   if(margin > 0.8 * freeM)
     {
      why = StringFormat("marge insuffisante (%.2f demandés, marge libre %.2f)", margin, freeM);
      return false;
     }
   return true;
  }

//--- Vérifie qu'une position vient bien d'être ouverte avec son stop ; sinon pose le stop ou ferme.
void EnsureStop(const string sym, const long magic, const double sl)
  {
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong t = PositionGetTicket(i);
      if(t == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != sym || PositionGetInteger(POSITION_MAGIC) != magic) continue;
      if(PositionGetDouble(POSITION_SL) > 0.0)
         continue;
      g_trade.SetExpertMagicNumber((ulong)magic);
      if(g_trade.PositionModify(t, sl, 0.0))
         Log(sym + " : stop absent après ouverture, posé à " + DoubleToString(sl, (int)SymbolInfoInteger(sym, SYMBOL_DIGITS)));
      else
        {
         Log(sym + " : stop impossible à poser, position fermée par sécurité.");
         g_trade.PositionClose(t);
        }
     }
  }

//--- Ouverture au marché avec stop. Réessaie 2 fois en cas de requote ou de prix changé.
bool OpenMarket(const string sym, const int module, const int dir, const double lots, const double sl,
                const string reason, const double riskMoney)
  {
   long   magic = MagicFor(module);
   double pt    = SymbolInfoDouble(sym, SYMBOL_POINT);
   g_trade.SetExpertMagicNumber((ulong)magic);
   g_trade.SetTypeFillingBySymbol(sym);
   g_trade.SetDeviationInPoints(30);
   g_trade.LogLevel(LOG_LEVEL_ERRORS);
   string comment = "MAE " + ModuleName(module);

   for(int attempt = 0; attempt < 3; attempt++)
     {
      MqlTick tk;
      if(!SymbolInfoTick(sym, tk))
         return false;
      double req       = (dir > 0) ? tk.ask : tk.bid;
      double spreadPts = (tk.ask - tk.bid) / pt;
      bool ok = (dir > 0) ? g_trade.Buy(lots, sym, 0.0, sl, 0.0, comment)
                          : g_trade.Sell(lots, sym, 0.0, sl, 0.0, comment);
      uint rc = g_trade.ResultRetcode();
      if(ok && (rc == TRADE_RETCODE_DONE || rc == TRADE_RETCODE_PLACED || rc == TRADE_RETCODE_DONE_PARTIAL))
        {
         double fill = g_trade.ResultPrice();
         if(fill <= 0.0) fill = req;
         double slip = (dir > 0 ? fill - req : req - fill) / pt;     // positif = prix moins bon que demandé
         EnsureStop(sym, magic, sl);
         Log(StringFormat("%s %s %s %.2f lot à %s (demandé %s, glissement %.1f points) | stop %s | risque %.2f %s | %s",
                          sym, ModuleName(module), (dir > 0 ? "ACHAT" : "VENTE"), lots,
                          DoubleToString(fill, (int)SymbolInfoInteger(sym, SYMBOL_DIGITS)),
                          DoubleToString(req, (int)SymbolInfoInteger(sym, SYMBOL_DIGITS)), slip,
                          DoubleToString(sl, (int)SymbolInfoInteger(sym, SYMBOL_DIGITS)), riskMoney,
                          AccountInfoString(ACCOUNT_CURRENCY), reason));
         JournalWrite(sym, module, "ENTREE", dir, lots, req, fill, slip, spreadPts, sl, riskMoney, reason, "");
         return true;
        }
      bool retry = (rc == TRADE_RETCODE_REQUOTE || rc == TRADE_RETCODE_PRICE_CHANGED || rc == TRADE_RETCODE_PRICE_OFF);
      Log(StringFormat("%s : ordre refusé par le serveur (code %u : %s)%s", sym, rc, g_trade.ResultRetcodeDescription(),
                       (retry && attempt < 2 ? ", nouvel essai" : "")));
      if(!retry)
        {
         JournalWrite(sym, module, "ERREUR", dir, lots, req, 0.0, 0.0, spreadPts, sl, riskMoney, reason,
                      "code " + IntegerToString((int)rc) + " " + g_trade.ResultRetcodeDescription());
         return false;
        }
      Sleep(300);
     }
   return false;
  }

bool ClosePositionTicket(const ulong ticket, const string reason)
  {
   if(!PositionSelectByTicket(ticket))
      return false;
   string sym = PositionGetString(POSITION_SYMBOL);
   g_trade.SetExpertMagicNumber((ulong)PositionGetInteger(POSITION_MAGIC));
   g_trade.SetTypeFillingBySymbol(sym);
   g_closeReason = reason;
   if(g_trade.PositionClose(ticket))
     {
      Log(sym + " : position fermée (" + reason + ").");
      return true;
     }
   Log(StringFormat("%s : fermeture refusée (code %u : %s)", sym, g_trade.ResultRetcode(), g_trade.ResultRetcodeDescription()));
   return false;
  }

void CloseAllOurs(const string reason)
  {
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong t = PositionGetTicket(i);
      if(t == 0) continue;
      if(!IsOurMagic(PositionGetInteger(POSITION_MAGIC))) continue;
      ClosePositionTicket(t, reason);
     }
  }
