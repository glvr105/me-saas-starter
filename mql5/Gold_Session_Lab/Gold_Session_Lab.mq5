//+------------------------------------------------------------------+
//|                                             Gold_Session_Lab.mq5 |
//|   Robot or (XAUUSD) : 1 à 4 trades par jour, uniquement aux       |
//|   heures actives (Londres, New York). Deux stratégies au choix :  |
//|   - cassure du range d'ouverture de la session (ORB)              |
//|   - retracement OTE (Fibonacci 62-78,6 %) dans la tendance H1     |
//|   Laboratoire démo : aucun rendement n'est promis.                |
//+------------------------------------------------------------------+
#property copyright   "Laboratoire démo"
#property version     "1.00"
#property description "Or : cassure du range d'ouverture ou retracement OTE, aux heures de Londres et New York."
#property description "Refuse un compte réel sauf InpAllowReal = true."

#include <Trade\Trade.mqh>

enum ENUM_GS_STRAT
  {
   GS_ORB = 0,   // Cassure du range d'ouverture de la session
   GS_OTE = 1    // Retracement OTE (Fibonacci 62-78,6 %) dans la tendance
  };

//====================================================================
//                         PARAMÈTRES
//====================================================================
input group "=== Sécurité ==="
input bool          InpAllowReal        = false;    // Autoriser un compte RÉEL (false = démo/testeur uniquement)
input ulong         InpMagic            = 919001;   // Numéro magique
input bool          InpVerboseLog       = true;     // Écrire les refus dans le Journal (sans répétition)

input group "=== Stratégie ==="
input ENUM_GS_STRAT InpStrategy         = GS_ORB;   // Stratégie d'entrée

input group "=== Sessions (heure du SERVEUR MT5, affichée sur le panneau) ==="
input bool          InpUseLondon        = true;     // Session de Londres
input string        InpLondonStart      = "09:00";  // Début
input string        InpLondonEnd        = "11:00";  // Fin des entrées
input bool          InpUseNY            = true;     // Session de New York
input string        InpNYStart          = "14:30";  // Début
input string        InpNYEnd            = "17:00";  // Fin des entrées
input string        InpNewsTimes        = "";       // Annonces à éviter, ex. "14:30,16:00" (heure serveur)
input int           InpNewsBeforeMin    = 15;       // Pas d'entrée X min avant une annonce
input int           InpNewsAfterMin     = 5;        // ...ni X min après

input group "=== Cassure du range d'ouverture (ORB) ==="
input int           InpORBMinutes       = 15;       // Durée du range d'ouverture (minutes depuis le début de session)
input double        InpORBBuffer        = 0.20;     // La bougie M1 doit clôturer X $ au-delà du range
input double        InpORBMinRangeATR   = 0.5;      // Range trop étroit (< X × ATR M5) : pas de trade
input double        InpORBMaxRangeATR   = 4.0;      // Range trop large (> X × ATR M5) : stop au milieu du range
input double        InpRR_ORB           = 1.5;      // Objectif = X fois le risque

input group "=== Retracement OTE ==="
input ENUM_TIMEFRAMES InpTrendTF        = PERIOD_H1; // Unité de temps de la tendance
input int           InpTrendEMA         = 50;       // EMA de tendance
input int           InpSwingLookback    = 30;       // Bougies M5 pour trouver l'impulsion
input int           InpMaxBarsSinceExt  = 12;       // L'extrémité de l'impulsion doit dater de moins de X bougies
input double        InpMinImpulseATR    = 2.0;      // Taille minimum de l'impulsion (× ATR M5)
input double        InpFibMin           = 0.62;     // Zone d'entrée : retracement minimum
input double        InpFibMax           = 0.786;    // Zone d'entrée : retracement maximum
input double        InpSLBufferATR      = 0.2;      // Stop au-delà du creux / sommet + X × ATR
input double        InpRR_OTE           = 2.0;      // Objectif = X fois le risque

input group "=== Gestion de la position ==="
input int           InpATRPeriod        = 14;       // ATR M5
input double        InpMinSL_ATR        = 0.5;      // Stop minimum (× ATR)
input double        InpMaxSL_ATR        = 3.0;      // Stop maximum (× ATR) : au-delà, pas de trade
input double        InpBE_R             = 1.0;      // Sécurisation : à +X fois le risque, stop à l'entrée (0 = désactivé)
input double        InpBELockR          = 0.1;      // ...plus X fois le risque pour couvrir les frais
input int           InpMaxMinutes       = 120;      // Fermeture forcée après X minutes (0 = désactivé)
input double        InpMaxSpreadPctSL   = 20.0;     // Spread maximum en % du stop

input group "=== Risque ==="
input double        InpRiskPercent      = 1.0;      // Risque par trade en % du solde
input double        InpFixedLots        = 0.0;      // Lot fixe (0 = calculé avec le risque)
input bool          InpAllowMinLot      = true;     // Si le lot calculé < lot minimum : prendre le minimum (risque réel affiché)

input group "=== Limites journalières ==="
input int           InpMaxTradesPerDay  = 4;        // Trades max par jour
input double        InpDailyTargetPct   = 2.0;      // Arrêt pour la journée à +X % (0 = désactivé)
input double        InpDailyLossPct     = 3.0;      // Arrêt pour la journée à -X % (0 = désactivé)
input int           InpMaxConsecLosses  = 2;        // Arrêt pour la journée après N pertes d'affilée (0 = désactivé)

//====================================================================
//                      VARIABLES GLOBALES
//====================================================================
CTrade   g_trade;
int      g_hATR = INVALID_HANDLE, g_hEMA = INVALID_HANDLE;
string   g_status = "démarrage...", g_lastRefusal = "";
datetime g_statusTime = 0;
datetime g_lastM1Bar = 0;
datetime g_lastOTEImpulse = 0;     // impulsion déjà tradée (une seule entrée par impulsion)

//--- État des deux sessions (0 = Londres, 1 = New York)
datetime g_sessDay[2];
double   g_rangeHigh[2], g_rangeLow[2];
bool     g_rangeDone[2], g_sessTraded[2];
string   g_sessName[2] = {"Londres", "New York"};

struct DayStats
  {
   double pnl;
   int    trades, wins, losses, consecLosses;
   double sumWin, sumLoss;
   int    buys, buyWins, sells, sellWins;
   double buyNet, sellNet;
  };

//====================================================================
void Log(const string msg) { Print("[GoldSession] ", msg); }

void SetStatus(const string msg)
  {
   g_status = msg;
   g_statusTime = TimeCurrent();
  }

void Refuse(const string msg)
  {
   SetStatus("PAS D'ENTRÉE : " + msg);
   if(!InpVerboseLog || msg == g_lastRefusal)
      return;
   g_lastRefusal = msg;
   Print("[GoldSession] PAS D'ENTRÉE : ", msg);
  }

datetime DayStart(const datetime t) { return (datetime)((long)t - ((long)t % 86400)); }

int ParseHM(const string txt)
  {
   string s = txt;
   StringTrimLeft(s);
   StringTrimRight(s);
   string parts[];
   if(StringSplit(s, (ushort)':', parts) != 2)
      return -1;
   int h = (int)StringToInteger(parts[0]), m = (int)StringToInteger(parts[1]);
   if(h < 0 || h > 23 || m < 0 || m > 59)
      return -1;
   return h * 60 + m;
  }

double NormalizePrice(const double p)
  {
   double ts = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   if(ts <= 0.0)
      return NormalizeDouble(p, _Digits);
   return NormalizeDouble(MathRound(p / ts) * ts, _Digits);
  }

bool Buf(const int handle, const int buffer, const int count, double &arr[])
  {
   ArraySetAsSeries(arr, true);
   return (CopyBuffer(handle, buffer, 0, count, arr) == count);
  }

double ATR()
  {
   double a[];
   if(!Buf(g_hATR, 0, 2, a))
      return 0.0;
   return a[1];
  }

//--- Session en cours (index) ou -1. Remplit start / end (datetime du jour).
int CurrentSession(datetime &start, datetime &end)
  {
   datetime now = TimeCurrent(), d0 = DayStart(now);
   for(int s = 0; s < 2; s++)
     {
      if((s == 0 && !InpUseLondon) || (s == 1 && !InpUseNY))
         continue;
      int a = ParseHM(s == 0 ? InpLondonStart : InpNYStart);
      int b = ParseHM(s == 0 ? InpLondonEnd : InpNYEnd);
      if(a < 0 || b <= a)
         continue;
      start = d0 + a * 60;
      end   = d0 + b * 60;
      if(now >= start && now < end)
         return s;
     }
   return -1;
  }

//--- Annonce proche ?
bool NewsBlocked(string &which)
  {
   if(StringLen(InpNewsTimes) == 0)
      return false;
   string list[];
   int n = StringSplit(InpNewsTimes, (ushort)',', list);
   datetime now = TimeCurrent(), d0 = DayStart(now);
   for(int i = 0; i < n; i++)
     {
      int m = ParseHM(list[i]);
      if(m < 0)
         continue;
      datetime t = d0 + m * 60;
      if(now >= t - InpNewsBeforeMin * 60 && now <= t + InpNewsAfterMin * 60)
        {
         which = list[i];
         return true;
        }
     }
   return false;
  }

//--- Statistiques du jour pour ce robot et ce symbole
void GetDayStats(DayStats &s)
  {
   ZeroMemory(s);
   datetime now = TimeCurrent();
   if(!HistorySelect(DayStart(now), now + 60))
      return;
   bool streakOpen = true;
   for(int i = HistoryDealsTotal() - 1; i >= 0; i--)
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
      bool wasBuy = (HistoryDealGetInteger(d, DEAL_TYPE) == DEAL_TYPE_SELL);
      if(wasBuy) { s.buys++;  s.buyNet  += res; if(res >= 0.0) s.buyWins++; }
      else       { s.sells++; s.sellNet += res; if(res >= 0.0) s.sellWins++; }
      if(res >= 0.0) { s.wins++; s.sumWin += res; streakOpen = false; }
      else           { s.losses++; s.sumLoss += res; if(streakOpen) s.consecLosses++; }
     }
  }

int MyPositions(double &floating)
  {
   int n = 0;
   floating = 0.0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong t = PositionGetTicket(i);
      if(t == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagic) continue;
      n++;
      floating += PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
     }
   return n;
  }

void CloseAll(const string why)
  {
   bool any = false;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong t = PositionGetTicket(i);
      if(t == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagic) continue;
      g_trade.PositionClose(t);
      any = true;
     }
   if(any)
      Log("Fermeture : " + why);
  }

//--- Lot à partir du risque (perte au stop = InpRiskPercent du solde)
double CalcLots(const ENUM_ORDER_TYPE type, const double entry, const double sl, string &note)
  {
   double mn = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double mx = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double st = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   if(st <= 0.0) st = 0.01;
   double lossPerLot = 0.0, pr = 0.0;
   if(OrderCalcProfit(type, _Symbol, 1.0, entry, sl, pr))
      lossPerLot = MathAbs(pr);
   if(lossPerLot <= 0.0)
     {
      double tv = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE), ts = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
      if(ts > 0.0) lossPerLot = MathAbs(entry - sl) / ts * tv;
     }
   if(lossPerLot <= 0.0)
     {
      note = "calcul de la valeur du lot impossible";
      return 0.0;
     }
   double lots;
   if(InpFixedLots > 0.0)
      lots = InpFixedLots;
   else
     {
      double riskMoney = AccountInfoDouble(ACCOUNT_BALANCE) * InpRiskPercent / 100.0;
      lots = MathFloor(riskMoney / lossPerLot / st + 1e-9) * st;
      if(lots < mn)
        {
         if(!InpAllowMinLot)
           {
            note = StringFormat("le lot minimum (%.2f) risquerait %.2f, plus que %.2f autorisés", mn, mn * lossPerLot, riskMoney);
            return 0.0;
           }
         lots = mn;
        }
     }
   lots = MathMax(mn, MathMin(mx, lots));
   lots = NormalizeDouble(MathFloor(lots / st + 1e-9) * st, 2);
   note = StringFormat("perte au stop ≈ %.2f %s (%.2f %% du solde)", lots * lossPerLot, AccountInfoString(ACCOUNT_CURRENCY),
                       100.0 * lots * lossPerLot / MathMax(AccountInfoDouble(ACCOUNT_BALANCE), 1.0));
   return lots;
  }

//====================================================================
//                         STRATÉGIES
//====================================================================
//--- 1. Cassure du range d'ouverture. Retourne +1 / -1 / 0 et le stop.
int SignalORB(const int sess, const datetime sStart, double &sl, string &why)
  {
   datetime now = TimeCurrent();
   datetime rEnd = sStart + InpORBMinutes * 60;
   if(now < rEnd)
     {
      SetStatus(StringFormat("%s : construction du range d'ouverture jusqu'à %s", g_sessName[sess], TimeToString(rEnd, TIME_MINUTES)));
      return 0;
     }
   if(!g_rangeDone[sess])
     {
      MqlRates r[];
      int n = CopyRates(_Symbol, PERIOD_M1, sStart, rEnd - 1, r);
      if(n < InpORBMinutes / 2)
        {
         Refuse(StringFormat("%s : pas assez de bougies M1 pour le range (%d).", g_sessName[sess], n));
         return 0;
        }
      double hi = r[0].high, lo = r[0].low;
      for(int i = 1; i < n; i++)
        {
         hi = MathMax(hi, r[i].high);
         lo = MathMin(lo, r[i].low);
        }
      g_rangeHigh[sess] = hi;
      g_rangeLow[sess]  = lo;
      g_rangeDone[sess] = true;
      string nh = "GSL_ORB_HIGH", nl = "GSL_ORB_LOW";
      ObjectDelete(0, nh);
      ObjectDelete(0, nl);
      ObjectCreate(0, nh, OBJ_HLINE, 0, 0, hi);
      ObjectCreate(0, nl, OBJ_HLINE, 0, 0, lo);
      ObjectSetInteger(0, nh, OBJPROP_COLOR, clrDodgerBlue);
      ObjectSetInteger(0, nl, OBJPROP_COLOR, clrOrangeRed);
      ObjectSetInteger(0, nh, OBJPROP_STYLE, STYLE_DASH);
      ObjectSetInteger(0, nl, OBJPROP_STYLE, STYLE_DASH);
      Log(StringFormat("%s : range d'ouverture %.2f - %.2f (%.2f $)", g_sessName[sess], lo, hi, hi - lo));
     }
   double hi = g_rangeHigh[sess], lo = g_rangeLow[sess], range = hi - lo;
   double atr = ATR();
   if(atr <= 0.0)
      return 0;
   if(range < InpORBMinRangeATR * atr)
     {
      Refuse(StringFormat("%s : range trop étroit (%.2f $ < %.1f × ATR %.2f) : marché endormi.", g_sessName[sess], range, InpORBMinRangeATR, atr));
      return 0;
     }
   double c = iClose(_Symbol, PERIOD_M1, 1);
   datetime cT = iTime(_Symbol, PERIOD_M1, 1);
   if(cT < rEnd)
      return 0;
   int dir = 0;
   if(c > hi + InpORBBuffer) dir = +1;
   if(c < lo - InpORBBuffer) dir = -1;
   if(dir == 0)
     {
      SetStatus(StringFormat("%s : attente de la cassure du range %.2f - %.2f", g_sessName[sess], lo, hi));
      return 0;
     }
   bool wide = range > InpORBMaxRangeATR * atr;
   double mid = (hi + lo) / 2.0;
   sl = (dir > 0) ? (wide ? mid : lo) : (wide ? mid : hi);
   why = StringFormat("cassure %s du range %s (%.2f - %.2f), clôture M1 %.2f%s", (dir > 0 ? "haussière" : "baissière"),
                      g_sessName[sess], lo, hi, c, (wide ? ", range large : stop au milieu" : ""));
   return dir;
  }

//--- 2. Retracement OTE dans la tendance. Retourne +1 / -1 / 0 et le stop.
int SignalOTE(double &sl, string &why, datetime &impulse)
  {
   double ema[];
   MqlRates rt[];
   ArraySetAsSeries(rt, true);
   if(!Buf(g_hEMA, 0, 2, ema) || CopyRates(_Symbol, InpTrendTF, 0, 2, rt) != 2)
      return 0;
   int trend = (rt[1].close > ema[1]) ? +1 : (rt[1].close < ema[1] ? -1 : 0);
   if(trend == 0)
      return 0;
   int need = InpSwingLookback + 2;
   MqlRates r[];
   ArraySetAsSeries(r, true);
   if(CopyRates(_Symbol, PERIOD_M5, 0, need, r) != need)
      return 0;
   double atr = ATR();
   if(atr <= 0.0)
      return 0;
   int iH = 2, iL = 2;
   for(int i = 2; i < need; i++)
     {
      if(r[i].high > r[iH].high) iH = i;
      if(r[i].low  < r[iL].low)  iL = i;
     }
   double H = r[iH].high, L = r[iL].low, imp = H - L;
   string tName = (trend > 0) ? "haussière" : "baissière";
   if(trend > 0)
     {
      //--- impulsion montante : creux plus ancien que le sommet, sommet récent
      if(!(iL > iH && iH <= InpMaxBarsSinceExt + 1))
        {
         SetStatus("OTE : tendance " + tName + ", pas d'impulsion montante récente");
         return 0;
        }
     }
   else
     {
      if(!(iH > iL && iL <= InpMaxBarsSinceExt + 1))
        {
         SetStatus("OTE : tendance " + tName + ", pas d'impulsion descendante récente");
         return 0;
        }
     }
   if(imp < InpMinImpulseATR * atr)
     {
      SetStatus(StringFormat("OTE : impulsion trop petite (%.2f $ < %.1f × ATR)", imp, InpMinImpulseATR));
      return 0;
     }
   impulse = (trend > 0) ? r[iH].time : r[iL].time;
   if(impulse == g_lastOTEImpulse)
     {
      SetStatus("OTE : impulsion déjà tradée, attente de la suivante");
      return 0;
     }
   if(trend > 0)
     {
      double zTop = H - InpFibMin * imp, zBot = H - InpFibMax * imp;
      bool inZone = r[1].low <= zTop && r[1].close >= zBot && r[1].high < H;
      bool reject = r[1].close > r[1].open;
      if(!inZone || !reject)
        {
         SetStatus(StringFormat("OTE achat : attente d'un retour dans la zone %.2f - %.2f avec bougie de reprise", zBot, zTop));
         return 0;
        }
      sl = L - InpSLBufferATR * atr;
      why = StringFormat("OTE achat : tendance %s, impulsion %.2f → %.2f, retour en zone %.2f - %.2f, bougie de reprise",
                         tName, L, H, zBot, zTop);
      return +1;
     }
   double zBot = L + InpFibMin * imp, zTop = L + InpFibMax * imp;
   bool inZone = r[1].high >= zBot && r[1].close <= zTop && r[1].low > L;
   bool reject = r[1].close < r[1].open;
   if(!inZone || !reject)
     {
      SetStatus(StringFormat("OTE vente : attente d'un retour dans la zone %.2f - %.2f avec bougie de rejet", zBot, zTop));
      return 0;
     }
   sl = H + InpSLBufferATR * atr;
   why = StringFormat("OTE vente : tendance %s, impulsion %.2f → %.2f, retour en zone %.2f - %.2f, bougie de rejet",
                      tName, H, L, zBot, zTop);
   return -1;
  }

//====================================================================
//                    GESTION DES POSITIONS
//====================================================================
void ManagePositions()
  {
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID), ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double minDist = (double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) * _Point;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong t = PositionGetTicket(i);
      if(t == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagic) continue;
      bool   isBuy = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
      double open = PositionGetDouble(POSITION_PRICE_OPEN);
      double sl = PositionGetDouble(POSITION_SL), tp = PositionGetDouble(POSITION_TP);
      long   ageMin = (long)(TimeCurrent() - (datetime)PositionGetInteger(POSITION_TIME)) / 60;

      if(InpMaxMinutes > 0 && ageMin >= InpMaxMinutes)
        {
         if(g_trade.PositionClose(t))
            Log(StringFormat("Durée max (%d min) : position fermée.", InpMaxMinutes));
         continue;
        }
      //--- Sécurisation à +InpBE_R fois le risque (seulement tant que le stop est encore du côté perdant)
      if(InpBE_R > 0.0 && sl > 0.0 && ((isBuy && sl < open) || (!isBuy && sl > open)))
        {
         double risk = MathAbs(open - sl);
         double gain = isBuy ? bid - open : open - ask;
         if(risk > 0.0 && gain >= InpBE_R * risk)
           {
            double be = NormalizePrice(isBuy ? open + InpBELockR * risk : open - InpBELockR * risk);
            bool legal = isBuy ? (bid - be > minDist) : (be - ask > minDist);
            if(legal && g_trade.PositionModify(t, be, tp))
               Log(StringFormat("Position sécurisée à +%.1f R : stop déplacé à %.2f (entrée %.2f).", InpBE_R, be, open));
           }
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
   double floating;
   int n = MyPositions(floating);
   datetime a, b;
   int sess = CurrentSession(a, b);
   string sessTxt = (sess >= 0) ? StringFormat("%s OUVERTE (%s - %s)", g_sessName[sess], TimeToString(a, TIME_MINUTES), TimeToString(b, TIME_MINUTES))
                                : StringFormat("hors session (Londres %s-%s, New York %s-%s)", InpLondonStart, InpLondonEnd, InpNYStart, InpNYEnd);
   string cur = AccountInfoString(ACCOUNT_CURRENCY);
   bool algo = (bool)TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) && (bool)MQLInfoInteger(MQL_TRADE_ALLOWED);
   Comment(StringFormat("GoldSession | %s | stratégie : %s | risque %.1f %% par trade\n"
                        "Trading algo autorisé : %s | heure serveur %s | %s\n"
                        "Spread : %.2f $ | ATR M5 : %.2f $ | positions : %d, en cours %.2f %s\n"
                        "Jour : %.2f %s | %d trades (%d/%d max), %.0f %% gagnants | gain moyen %.2f, perte moyenne %.2f | résultat moyen par trade %+.2f\n"
                        "Achats : %d (net %.2f) | Ventes : %d (net %.2f)\n"
                        "Dernière décision (%s) : %s",
                        _Symbol, (InpStrategy == GS_ORB ? "Cassure du range d'ouverture" : "Retracement OTE"), InpRiskPercent,
                        (algo ? "OUI" : "NON (bouton Algo Trading !)"), TimeToString(TimeCurrent(), TIME_MINUTES | TIME_SECONDS), sessTxt,
                        SymbolInfoDouble(_Symbol, SYMBOL_ASK) - SymbolInfoDouble(_Symbol, SYMBOL_BID), ATR(), n, floating, cur,
                        s.pnl, cur, s.trades, s.trades, InpMaxTradesPerDay, (s.trades > 0 ? 100.0 * s.wins / s.trades : 0.0),
                        (s.wins > 0 ? s.sumWin / s.wins : 0.0), (s.losses > 0 ? s.sumLoss / s.losses : 0.0), (s.trades > 0 ? s.pnl / s.trades : 0.0),
                        s.buys, s.buyNet, s.sells, s.sellNet,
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
   if(InpRiskPercent <= 0.0 || InpRiskPercent > 5.0)
     {
      Log("InpRiskPercent doit être entre 0 et 5 %.");
      return INIT_PARAMETERS_INCORRECT;
     }
   if(InpRR_ORB < 1.0 || InpRR_OTE < 1.0 || InpORBMinutes < 5 || InpFibMin <= 0.0 || InpFibMax <= InpFibMin || InpFibMax >= 1.0 ||
      InpMinSL_ATR <= 0.0 || InpMaxSL_ATR <= InpMinSL_ATR || InpSwingLookback < 10)
     {
      Log("Paramètres invalides (objectif >= 1 fois le risque, zone de Fibonacci cohérente, etc.).");
      return INIT_PARAMETERS_INCORRECT;
     }
   if((InpUseLondon && (ParseHM(InpLondonStart) < 0 || ParseHM(InpLondonEnd) <= ParseHM(InpLondonStart))) ||
      (InpUseNY && (ParseHM(InpNYStart) < 0 || ParseHM(InpNYEnd) <= ParseHM(InpNYStart))))
     {
      Log("Heures de session invalides : format HH:MM, fin après début.");
      return INIT_PARAMETERS_INCORRECT;
     }
   string sym = _Symbol;
   StringToUpper(sym);
   if(StringFind(sym, "XAU") < 0 && StringFind(sym, "GOLD") < 0)
      Log("ATTENTION : robot réglé pour l'or (XAUUSD). Sur " + _Symbol + ", vérifiez les réglages en $.");

   g_hATR = iATR(_Symbol, PERIOD_M5, InpATRPeriod);
   g_hEMA = iMA(_Symbol, InpTrendTF, InpTrendEMA, 0, MODE_EMA, PRICE_CLOSE);
   if(g_hATR == INVALID_HANDLE || g_hEMA == INVALID_HANDLE)
     {
      Log("Impossible de créer les indicateurs.");
      return INIT_FAILED;
     }
   for(int i = 0; i < 2; i++)
     {
      g_sessDay[i] = 0;
      g_rangeDone[i] = false;
      g_sessTraded[i] = false;
      g_rangeHigh[i] = 0.0;
      g_rangeLow[i] = 0.0;
     }
   g_trade.SetExpertMagicNumber(InpMagic);
   g_trade.SetDeviationInPoints(50);
   g_trade.SetTypeFillingBySymbol(_Symbol);
   g_trade.LogLevel(LOG_LEVEL_ERRORS);

   Log(StringFormat("Démarrage sur %s | stratégie %s | risque %.1f %% par trade | heure serveur %s (vérifiez qu'elle correspond aux sessions voulues)",
                    _Symbol, (InpStrategy == GS_ORB ? "cassure du range d'ouverture" : "retracement OTE"), InpRiskPercent,
                    TimeToString(TimeCurrent(), TIME_MINUTES)));
   EventSetTimer(1);
   ShowStatus();
   return INIT_SUCCEEDED;
  }

void OnDeinit(const int reason)
  {
   EventKillTimer();
   Comment("");
   ObjectDelete(0, "GSL_ORB_HIGH");
   ObjectDelete(0, "GSL_ORB_LOW");
   if(g_hATR != INVALID_HANDLE) IndicatorRelease(g_hATR);
   if(g_hEMA != INVALID_HANDLE) IndicatorRelease(g_hEMA);
   Log("EA arrêté.");
  }

//====================================================================
void OnTick()
  {
   ManagePositions();

   double floating;
   int count = MyPositions(floating);
   DayStats s;
   GetDayStats(s);
   double startBal = AccountInfoDouble(ACCOUNT_BALANCE) - s.pnl;

   //--- Limites du jour (clôturé + en cours)
   if(InpDailyTargetPct > 0.0 && s.pnl + floating >= InpDailyTargetPct / 100.0 * startBal)
     {
      CloseAll("objectif du jour atteint");
      Refuse(StringFormat("objectif du jour atteint (+%.2f, %.1f %%) : reprise demain.", s.pnl + floating, InpDailyTargetPct));
      return;
     }
   if(InpDailyLossPct > 0.0 && s.pnl + floating <= -InpDailyLossPct / 100.0 * startBal)
     {
      CloseAll("stop du jour atteint");
      Refuse(StringFormat("stop du jour atteint (%.2f, -%.1f %%) : reprise demain.", s.pnl + floating, InpDailyLossPct));
      return;
     }

   //--- Décision uniquement à la clôture d'une bougie M1
   datetime m1 = iTime(_Symbol, PERIOD_M1, 0);
   if(m1 == 0 || m1 == g_lastM1Bar)
      return;
   g_lastM1Bar = m1;

   if(count > 0)
     {
      SetStatus("position ouverte : gestion en cours (une seule position à la fois)");
      return;
     }
   if(InpMaxConsecLosses > 0 && s.consecLosses >= InpMaxConsecLosses)
     {
      Refuse(StringFormat("%d pertes d'affilée : arrêt pour aujourd'hui.", s.consecLosses));
      return;
     }
   if(InpMaxTradesPerDay > 0 && s.trades >= InpMaxTradesPerDay)
     {
      Refuse("nombre maximum de trades du jour atteint.");
      return;
     }
   datetime sStart, sEnd;
   int sess = CurrentSession(sStart, sEnd);
   if(sess < 0)
     {
      SetStatus("hors session : le robot attend Londres ou New York");
      return;
     }
   datetime today = DayStart(TimeCurrent());
   if(g_sessDay[sess] != today)
     {
      g_sessDay[sess] = today;
      g_rangeDone[sess] = false;
      g_sessTraded[sess] = false;
     }
   string news;
   if(NewsBlocked(news))
     {
      Refuse("annonce économique de " + news + " : on attend.");
      return;
     }

   //--- Signal
   double sl = 0.0;
   string why = "";
   datetime impulse = 0;
   int dir = 0;
   if(InpStrategy == GS_ORB)
     {
      if(g_sessTraded[sess])
        {
         SetStatus(g_sessName[sess] + " : cassure déjà tradée pour cette session");
         return;
        }
      dir = SignalORB(sess, sStart, sl, why);
     }
   else
     {
      datetime m5 = iTime(_Symbol, PERIOD_M5, 0);
      if(TimeCurrent() - m5 > 60)        // OTE : évalué juste après la clôture d'une bougie M5
         return;
      dir = SignalOTE(sl, why, impulse);
     }
   if(dir == 0)
      return;

   //--- Contrôles du stop, du spread et de l'objectif
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID), ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double entry = (dir > 0) ? ask : bid, spread = ask - bid, atr = ATR();
   double slDist = (dir > 0) ? entry - sl : sl - entry;
   if(slDist <= 0.0)
     {
      Refuse("le prix est déjà au-delà du stop prévu : signal abandonné.");
      if(InpStrategy == GS_ORB) g_sessTraded[sess] = true;
      return;
     }
   if(slDist < InpMinSL_ATR * atr)
     {
      slDist = InpMinSL_ATR * atr;
      sl = (dir > 0) ? entry - slDist : entry + slDist;
     }
   if(slDist > InpMaxSL_ATR * atr)
     {
      Refuse(StringFormat("stop trop large (%.2f $ > %.1f × ATR) : risque mal placé, trade ignoré.", slDist, InpMaxSL_ATR));
      if(InpStrategy == GS_ORB) g_sessTraded[sess] = true;
      if(InpStrategy == GS_OTE) g_lastOTEImpulse = impulse;
      return;
     }
   if(spread > InpMaxSpreadPctSL / 100.0 * slDist)
     {
      Refuse(StringFormat("spread %.2f $ trop grand face au stop %.2f $.", spread, slDist));
      return;
     }
   double minDist = MathMax((double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL),
                            (double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_FREEZE_LEVEL)) * _Point;
   if(slDist <= minDist)
     {
      Refuse("stop plus proche que la distance minimale du courtier.");
      return;
     }
   double rr = (InpStrategy == GS_ORB) ? InpRR_ORB : InpRR_OTE;
   double tp = (dir > 0) ? entry + rr * slDist : entry - rr * slDist;
   sl = NormalizePrice(sl);
   tp = NormalizePrice(tp);

   //--- Lot et marge
   ENUM_ORDER_TYPE type = (dir > 0) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   string note;
   double lots = CalcLots(type, entry, sl, note);
   if(lots <= 0.0)
     {
      Refuse("lot impossible : " + note + ".");
      return;
     }
   double margin = 0.0;
   if(!OrderCalcMargin(type, _Symbol, lots, entry, margin) || margin > 0.5 * AccountInfoDouble(ACCOUNT_MARGIN_FREE))
     {
      Refuse(StringFormat("marge insuffisante (%.2f demandés, marge libre %.2f).", margin, AccountInfoDouble(ACCOUNT_MARGIN_FREE)));
      return;
     }

   //--- Envoi
   bool ok = (dir > 0) ? g_trade.Buy(lots, _Symbol, 0.0, sl, tp, "GoldSession")
                       : g_trade.Sell(lots, _Symbol, 0.0, sl, tp, "GoldSession");
   if(!ok)
     {
      Log(StringFormat("Ordre refusé (code %u : %s)", g_trade.ResultRetcode(), g_trade.ResultRetcodeDescription()));
      return;
     }
   if(InpStrategy == GS_ORB) g_sessTraded[sess] = true;
   if(InpStrategy == GS_OTE) g_lastOTEImpulse = impulse;
   SetStatus(StringFormat("%s %.2f lot : %s", (dir > 0 ? "ACHAT" : "VENTE"), lots, why));
   Log(StringFormat("%s %.2f lot à %.2f | SL %.2f (%.2f $) | TP %.2f (%.1f × le risque) | %s",
                    (dir > 0 ? "ACHAT" : "VENTE"), lots, entry, sl, slDist, tp, rr, note));
   Log("   Raison : " + why);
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
