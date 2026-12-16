//+------------------------------------------------------------------+
//| MAE_Journal.mqh : journal CSV de chaque décision                 |
//| Fichier dans le dossier commun : Fichier > Ouvrir le dossier     |
//| des données > remonter d'un niveau > Common > Files              |
//+------------------------------------------------------------------+
string g_journalName = "";

void JournalInit()
  {
   g_journalName = "MAE_journal_" + IntegerToString(AccountInfoInteger(ACCOUNT_LOGIN)) +
                   (InTester() ? "_testeur" : "") + ".csv";
   if(InTester())
      FileDelete(g_journalName, FILE_COMMON);      // un journal neuf à chaque test
  }

//--- Une ligne : date ; symbole ; module ; événement ; sens ; lots ; prix demandé ; prix obtenu ;
//    glissement (points) ; spread (points) ; stop ; risque ; raison ; résultat
void JournalWrite(const string sym, const int module, const string event, const int dir, const double lots,
                  const double reqPrice, const double fillPrice, const double slipPts, const double spreadPts,
                  const double sl, const double risk, const string reason, const string result)
  {
   int h = FileOpen(g_journalName, FILE_READ | FILE_WRITE | FILE_CSV | FILE_ANSI | FILE_COMMON, ';');
   if(h == INVALID_HANDLE)
     {
      Log("Journal CSV impossible à ouvrir (erreur " + IntegerToString(GetLastError()) + ").");
      return;
     }
   if(FileSize(h) == 0)
      FileWrite(h, "date", "symbole", "module", "evenement", "sens", "lots", "prix_demande", "prix_obtenu",
                "glissement_points", "spread_points", "stop", "risque", "raison", "resultat");
   FileSeek(h, 0, SEEK_END);
   int digits = (sym != "") ? (int)SymbolInfoInteger(sym, SYMBOL_DIGITS) : 5;
   FileWrite(h, TimeToString(TimeCurrent(), TIME_DATE | TIME_SECONDS), sym, ModuleName(module), event,
             (dir > 0 ? "achat" : (dir < 0 ? "vente" : "")), DoubleToString(lots, 2),
             DoubleToString(reqPrice, digits), DoubleToString(fillPrice, digits),
             DoubleToString(slipPts, 1), DoubleToString(spreadPts, 1), DoubleToString(sl, digits),
             DoubleToString(risk, 2), reason, result);
   FileClose(h);
  }
