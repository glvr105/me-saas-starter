//+------------------------------------------------------------------+
//| MAE_ModTurtle.mqh : MODULE 1 - tendance                            |
//| Inspiré des « Turtles » de Richard Dennis et des principes        |
//| d'Ed Seykota (interprétation, pas leur système exact) :           |
//| - ACHAT si la bougie H4 clôture au-dessus du plus haut des 20      |
//|   bougies précédentes ; VENTE si elle clôture sous leur plus bas.  |
//| - Stop à 2 × ATR(20) dès l'ouverture.                              |
//| - SORTIE si une bougie clôture sous le plus bas des 10 bougies     |
//|   précédentes (achat) ou au-dessus de leur plus haut (vente).      |
//| - Pas d'objectif fixe : on laisse courir les gains.               |
//| Différences avec l'original (signalées) : unité H4 au lieu du      |
//| journalier ; décision sur bougie CLÔTURÉE au lieu de la cassure en |
//| cours de séance ; pas d'ajout de positions ; pas de filtre « signal|
//| sauté après un gain ».                                             |
//+------------------------------------------------------------------+

//--- Plus haut / plus bas des bougies 2 à len+1 (la bougie 1 est celle qui vient de clôturer)
bool DonchianPrev(const MqlRates &r[], const int len, double &hi, double &lo)
  {
   if(ArraySize(r) < len + 2)
      return false;
   hi = r[2].high;
   lo = r[2].low;
   for(int i = 3; i <= len + 1; i++)
     {
      hi = MathMax(hi, r[i].high);
      lo = MathMin(lo, r[i].low);
     }
   return true;
  }

//--- Signal d'entrée sur la bougie qui vient de clôturer : +1, -1 ou 0. slDist = 2 × ATR.
int TurtleSignal(const int idx, double &slDist, string &why)
  {
   string sym = g_sym[idx].name;
   MqlRates r[];
   ArraySetAsSeries(r, true);
   int need = InpEntryLen + 2;
   if(CopyRates(sym, InpTurtleTF, 0, need, r) != need)
     {
      why = "historique H4 pas encore chargé";
      return 0;
     }
   double atr[];
   ArraySetAsSeries(atr, true);
   if(CopyBuffer(g_sym[idx].hATR, 0, 1, 1, atr) != 1 || atr[0] <= 0.0)
     {
      why = "ATR pas encore disponible";
      return 0;
     }
   double hi, lo;
   if(!DonchianPrev(r, InpEntryLen, hi, lo))
      return 0;
   int digits = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);
   slDist = InpStopATR * atr[0];
   if(r[1].close > hi)
     {
      why = StringFormat("cassure haussière : clôture H4 %s au-dessus du plus haut des %d bougies (%s), ATR %s",
                         DoubleToString(r[1].close, digits), InpEntryLen, DoubleToString(hi, digits), DoubleToString(atr[0], digits));
      return +1;
     }
   if(r[1].close < lo)
     {
      why = StringFormat("cassure baissière : clôture H4 %s sous le plus bas des %d bougies (%s), ATR %s",
                         DoubleToString(r[1].close, digits), InpEntryLen, DoubleToString(lo, digits), DoubleToString(atr[0], digits));
      return -1;
     }
   why = StringFormat("pas de cassure (canal %d bougies : %s - %s)", InpEntryLen, DoubleToString(lo, digits), DoubleToString(hi, digits));
   return 0;
  }

//--- Sorties Donchian 10, vérifiées à chaque clôture de bougie H4 (y compris après un redémarrage)
void TurtleManageExits(const int idx)
  {
   string sym = g_sym[idx].name;
   long magic = MagicFor(MAE_MOD_TURTLE);
   MqlRates r[];
   ArraySetAsSeries(r, true);
   int need = InpExitLen + 2;
   if(CopyRates(sym, InpTurtleTF, 0, need, r) != need)
      return;
   double hi, lo;
   if(!DonchianPrev(r, InpExitLen, hi, lo))
      return;
   int digits = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong t = PositionGetTicket(i);
      if(t == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != sym || PositionGetInteger(POSITION_MAGIC) != magic) continue;
      bool isBuy = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
      if(isBuy && r[1].close < lo)
        {
         string why = StringFormat("sortie Donchian %d : clôture %s sous le plus bas %s", InpExitLen,
                                   DoubleToString(r[1].close, digits), DoubleToString(lo, digits));
         if(ClosePositionTicket(t, why))
            SetStatus(idx, "ACHAT fermé : " + why);
        }
      if(!isBuy && r[1].close > hi)
        {
         string why = StringFormat("sortie Donchian %d : clôture %s au-dessus du plus haut %s", InpExitLen,
                                   DoubleToString(r[1].close, digits), DoubleToString(hi, digits));
         if(ClosePositionTicket(t, why))
            SetStatus(idx, "VENTE fermée : " + why);
        }
     }
  }
