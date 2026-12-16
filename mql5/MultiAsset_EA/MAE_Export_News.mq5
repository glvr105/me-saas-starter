//+------------------------------------------------------------------+
//|                                             MAE_Export_News.mq5  |
//|  SCRIPT : exporte les annonces économiques majeures du calendrier |
//|  MT5 dans MAE_news.csv (dossier commun), pour que le robot puisse |
//|  les éviter dans le TESTEUR (où le calendrier ne fonctionne pas). |
//|  À lancer une fois, puis avant chaque nouveau backtest.          |
//+------------------------------------------------------------------+
#property copyright "Laboratoire démo"
#property version   "1.00"
#property script_show_inputs

input datetime InpFrom       = D'2018.01.01';      // Depuis cette date
input string   InpCurrencies = "USD,EUR,GBP,JPY";  // Devises
input string   InpFile       = "MAE_news.csv";     // Nom du fichier (dossier commun)

void OnStart()
  {
   int h = FileOpen(InpFile, FILE_WRITE | FILE_CSV | FILE_ANSI | FILE_COMMON, ';');
   if(h == INVALID_HANDLE)
     {
      Print("Impossible de créer ", InpFile, " (erreur ", GetLastError(), ")");
      return;
     }
   FileWrite(h, "date_serveur", "devise", "annonce");
   string cur[];
   int nc = StringSplit(InpCurrencies, (ushort)',', cur);
   int count = 0;
   for(int c = 0; c < nc; c++)
     {
      string cc = cur[c];
      StringTrimLeft(cc);
      StringTrimRight(cc);
      MqlCalendarValue vals[];
      if(!CalendarValueHistory(vals, InpFrom, TimeTradeServer() + 30 * 86400, NULL, cc))
        {
         Print(cc, " : calendrier illisible (erreur ", GetLastError(), "). Outils > Options > Serveur : activer les nouvelles.");
         continue;
        }
      for(int i = 0; i < ArraySize(vals); i++)
        {
         MqlCalendarEvent ev;
         if(!CalendarEventById(vals[i].event_id, ev) || ev.importance != CALENDAR_IMPORTANCE_HIGH)
            continue;
         string name = ev.name;
         StringReplace(name, ";", ",");
         FileWrite(h, TimeToString(vals[i].time, TIME_DATE | TIME_MINUTES), cc, name);
         count++;
        }
     }
   FileClose(h);
   Print("Terminé : ", count, " annonces majeures écrites dans ", InpFile, " (dossier commun).");
  }
