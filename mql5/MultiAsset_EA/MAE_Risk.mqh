//+------------------------------------------------------------------+
//| MAE_Risk.mqh : gestion du risque. NON DÉSACTIVABLE.               |
//| - 0,5 % du capital par trade (lot calculé avec le stop)           |
//| - 1,5 % de risque ouvert au total                                  |
//| - arrêt pour la journée à -2 %, arrêt complet à -10 % du plus haut |
//| Les paramètres peuvent seulement être rendus PLUS prudents.       |
//+------------------------------------------------------------------+
double   g_riskPct = 0.5, g_maxOpenPct = 1.5, g_dayStopPct = 2.0, g_maxDDPct = 10.0;
double   g_peakEquity = 0.0;     // plus haut des fonds propres
double   g_dayStartEquity = 0.0; // fonds propres au début de la journée (heure serveur)
datetime g_day = 0;
datetime g_dayHalt = 0;          // jour où l'arrêt -2 % s'est déclenché
bool     g_ddHalt = false;       // arrêt complet -10 % (redémarrage manuel uniquement)
datetime g_lastSave = 0;
bool     g_stateDirty = false;

string StateFile() { return "MAE_etat_" + IntegerToString(AccountInfoInteger(ACCOUNT_LOGIN)) + ".txt"; }

void StateSave()
  {
   if(InTester())
      return;
   int h = FileOpen(StateFile(), FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_COMMON);
   if(h == INVALID_HANDLE)
      return;
   FileWriteString(h, "peak=" + DoubleToString(g_peakEquity, 2) + "\n");
   FileWriteString(h, "day=" + IntegerToString((long)g_day) + "\n");
   FileWriteString(h, "dayEquity=" + DoubleToString(g_dayStartEquity, 2) + "\n");
   FileWriteString(h, "dayHalt=" + IntegerToString((long)g_dayHalt) + "\n");
   FileWriteString(h, "ddHalt=" + (g_ddHalt ? "1" : "0") + "\n");
   FileClose(h);
   g_lastSave = TimeCurrent();
   g_stateDirty = false;
  }

void StateLoad()
  {
   if(InTester())
      return;                                     // chaque test part de zéro
   int h = FileOpen(StateFile(), FILE_READ | FILE_TXT | FILE_ANSI | FILE_COMMON);
   if(h == INVALID_HANDLE)
      return;
   while(!FileIsEnding(h))
     {
      string line = FileReadString(h);
      string kv[];
      if(StringSplit(line, (ushort)'=', kv) != 2)
         continue;
      if(kv[0] == "peak")      g_peakEquity     = StringToDouble(kv[1]);
      if(kv[0] == "day")       g_day            = (datetime)StringToInteger(kv[1]);
      if(kv[0] == "dayEquity") g_dayStartEquity = StringToDouble(kv[1]);
      if(kv[0] == "dayHalt")   g_dayHalt        = (datetime)StringToInteger(kv[1]);
      if(kv[0] == "ddHalt")    g_ddHalt         = (kv[1] == "1");
     }
   FileClose(h);
   Log(StringFormat("État repris après redémarrage : plus haut %.2f | début de journée %.2f | arrêt complet %s",
                    g_peakEquity, g_dayStartEquity, (g_ddHalt ? "OUI" : "non")));
  }

//--- Capital de référence : le plus prudent entre solde et fonds propres
double Capital() { return MathMin(AccountInfoDouble(ACCOUNT_BALANCE), AccountInfoDouble(ACCOUNT_EQUITY)); }

//--- Perte (devise du compte) pour 1 lot si le stop est touché, commission comprise
double LossPerLot(const string sym, const ENUM_ORDER_TYPE type, const double entry, const double sl)
  {
   double p = 0.0;
   double loss = 0.0;
   if(OrderCalcProfit(type, sym, 1.0, entry, sl, p))
      loss = -p;
   if(loss <= 0.0)
     {
      double tv = SymbolInfoDouble(sym, SYMBOL_TRADE_TICK_VALUE_LOSS);
      if(tv <= 0.0) tv = SymbolInfoDouble(sym, SYMBOL_TRADE_TICK_VALUE);
      double ts = SymbolInfoDouble(sym, SYMBOL_TRADE_TICK_SIZE);
      if(ts > 0.0) loss = MathAbs(entry - sl) / ts * tv;
     }
   if(loss <= 0.0)
      return 0.0;
   return loss + InpCommissionPerLot;
  }

//--- Risque total des positions ouvertes du robot (perte si tous les stops sont touchés)
double OpenRiskMoney()
  {
   double total = 0.0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong t = PositionGetTicket(i);
      if(t == 0) continue;
      if(!IsOurMagic(PositionGetInteger(POSITION_MAGIC))) continue;
      string sym  = PositionGetString(POSITION_SYMBOL);
      double vol  = PositionGetDouble(POSITION_VOLUME);
      double open = PositionGetDouble(POSITION_PRICE_OPEN);
      double sl   = PositionGetDouble(POSITION_SL);
      ENUM_ORDER_TYPE type = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
      if(sl <= 0.0)
        {
         total += Capital() * g_riskPct / 100.0;  // sans stop : on compte le risque maximum par prudence
         continue;
        }
      double p = 0.0;
      if(OrderCalcProfit(type, sym, vol, open, sl, p) && p < 0.0)
         total += -p + InpCommissionPerLot * vol;
     }
   return total;
  }

//--- Lot : risque <= 0,5 % du capital ET risque ouvert total <= 1,5 %. 0 = pas de trade (why dit pourquoi).
double CalcLots(const string sym, const ENUM_ORDER_TYPE type, const double entry, const double sl,
                double &riskMoney, string &why)
  {
   riskMoney = 0.0;
   double lossPerLot = LossPerLot(sym, type, entry, sl);
   if(lossPerLot <= 0.0)
     {
      why = "valeur du tick introuvable pour calculer le lot";
      return 0.0;
     }
   double cap      = Capital();
   double perTrade = cap * g_riskPct / 100.0;
   double room     = cap * g_maxOpenPct / 100.0 - OpenRiskMoney();
   double allowed  = MathMin(perTrade, room);
   if(allowed <= 0.0)
     {
      why = StringFormat("risque ouvert déjà au maximum (%.1f %% du capital)", g_maxOpenPct);
      return 0.0;
     }
   double mn = SymbolInfoDouble(sym, SYMBOL_VOLUME_MIN);
   double mx = SymbolInfoDouble(sym, SYMBOL_VOLUME_MAX);
   double st = SymbolInfoDouble(sym, SYMBOL_VOLUME_STEP);
   if(st <= 0.0) st = mn;
   if(st <= 0.0) st = 0.01;
   double lots = MathFloor(allowed / lossPerLot / st + 1e-9) * st;   // toujours arrondi VERS LE BAS
   if(lots < mn)
     {
      why = StringFormat("le lot minimum (%.2f) risquerait %.2f, plus que les %.2f autorisés : pas de trade",
                         mn, mn * lossPerLot, allowed);
      return 0.0;
     }
   lots = MathMin(lots, mx);
   int volDigits = (int)MathMax(0.0, MathCeil(-MathLog10(st) - 1e-9));
   lots = NormalizeDouble(lots, volDigits);
   riskMoney = lots * lossPerLot;
   return lots;
  }

//--- Mise à jour à chaque passage : nouvelle journée, plus haut, arrêts
void RiskUpdate()
  {
   double eq = AccountInfoDouble(ACCOUNT_EQUITY);
   datetime today = DayStart(TimeCurrent());
   if(g_day != today)
     {
      g_day = today;
      g_dayStartEquity = eq;
      g_stateDirty = true;
     }
   if(eq > g_peakEquity)
     {
      g_peakEquity = eq;
      g_stateDirty = true;
     }
   if(!g_ddHalt && g_peakEquity > 0.0 && eq <= g_peakEquity * (1.0 - g_maxDDPct / 100.0))
     {
      g_ddHalt = true;
      Log(StringFormat("ARRÊT COMPLET : fonds propres %.2f, soit -%.1f %% depuis le plus haut %.2f. Toutes les positions sont fermées. "
                       "Redémarrage uniquement manuel (InpResetDrawdownHalt = true).", eq, g_maxDDPct, g_peakEquity));
      JournalWrite("", 0, "ARRET_COMPLET", 0, 0, 0, 0, 0, 0, 0, 0, StringFormat("-%.1f %% depuis le plus haut", g_maxDDPct), "");
      CloseAllOurs("arrêt complet -10 %");
      g_stateDirty = true;
     }
   if(g_dayHalt != today && g_dayStartEquity > 0.0 && eq <= g_dayStartEquity * (1.0 - g_dayStopPct / 100.0))
     {
      g_dayHalt = today;
      Log(StringFormat("ARRÊT POUR LA JOURNÉE : fonds propres %.2f, soit -%.1f %% depuis le début de journée (%.2f). Plus aucune entrée aujourd'hui.",
                       eq, g_dayStopPct, g_dayStartEquity));
      JournalWrite("", 0, "ARRET_JOUR", 0, 0, 0, 0, 0, 0, 0, 0, StringFormat("-%.1f %% sur la journée", g_dayStopPct), "");
      if(InpCloseOnDailyStop)
         CloseAllOurs("arrêt pour la journée -2 %");
      g_stateDirty = true;
     }
   if(g_stateDirty && TimeCurrent() - g_lastSave >= 60)
      StateSave();
  }

bool RiskAllowsEntries(string &why)
  {
   if(g_ddHalt)
     {
      why = StringFormat("ARRÊT COMPLET (-%.0f %% depuis le plus haut) : redémarrage manuel requis", g_maxDDPct);
      return false;
     }
   if(g_dayHalt == DayStart(TimeCurrent()))
     {
      why = StringFormat("arrêt pour la journée (-%.0f %%) : reprise demain", g_dayStopPct);
      return false;
     }
   return true;
  }
