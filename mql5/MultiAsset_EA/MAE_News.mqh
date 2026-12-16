//+------------------------------------------------------------------+
//| MAE_News.mqh : pas d'entrée 30 min avant ni après une annonce     |
//| économique majeure.                                               |
//| - Démo / réel : calendrier économique intégré à MT5.              |
//| - Testeur : le calendrier n'y fonctionne pas -> fichier CSV       |
//|   MAE_news.csv (dossier commun), créé par le script              |
//|   MAE_Export_News.mq5.                                            |
//+------------------------------------------------------------------+
datetime g_newsTime[];
string   g_newsCur[];
bool     g_newsWarned = false;
string   g_newsMode = "";

bool LoadNewsCSV()
  {
   ArrayResize(g_newsTime, 0);
   ArrayResize(g_newsCur, 0);
   int h = FileOpen(InpNewsFile, FILE_READ | FILE_CSV | FILE_ANSI | FILE_COMMON, ';');
   if(h == INVALID_HANDLE)
      return false;
   while(!FileIsEnding(h))
     {
      string a = FileReadString(h);
      string b = "";
      if(!FileIsLineEnding(h) && !FileIsEnding(h))
         b = FileReadString(h);
      while(!FileIsLineEnding(h) && !FileIsEnding(h))
         FileReadString(h);                       // reste de la ligne (nom de l'annonce)
      datetime t = StringToTime(a);
      if(t <= 0 || StringLen(b) != 3)
         continue;                                // en-tête ou ligne illisible
      int n = ArraySize(g_newsTime);
      ArrayResize(g_newsTime, n + 1);
      ArrayResize(g_newsCur, n + 1);
      g_newsTime[n] = t;
      g_newsCur[n]  = b;
     }
   FileClose(h);
   return ArraySize(g_newsTime) > 0;
  }

void NewsInit()
  {
   if(InTester())
     {
      if(LoadNewsCSV())
        {
         g_newsMode = StringFormat("fichier CSV (%d annonces)", ArraySize(g_newsTime));
         Log("Annonces : " + g_newsMode + " chargé depuis le dossier commun.");
        }
      else
        {
         g_newsMode = "AUCUN (fichier CSV absent)";
         Log("ATTENTION : " + InpNewsFile + " introuvable dans le dossier commun. Ce test tourne SANS filtre d'annonces : à noter dans vos résultats.");
        }
     }
   else
      g_newsMode = "calendrier MT5";
  }

//--- Devises concernées par un symbole (les métaux et cryptos n'ont pas d'annonces : seule la devise de cotation compte)
int SymbolCurrencies(const string sym, string &cur[])
  {
   ArrayResize(cur, 0);
   string list[2];
   list[0] = SymbolInfoString(sym, SYMBOL_CURRENCY_BASE);
   list[1] = SymbolInfoString(sym, SYMBOL_CURRENCY_PROFIT);
   for(int i = 0; i < 2; i++)
     {
      string c = list[i];
      if(StringLen(c) != 3 || c == "XAU" || c == "XAG" || c == "BTC" || c == "ETH")
         continue;
      bool dup = false;
      for(int k = 0; k < ArraySize(cur); k++)
         if(cur[k] == c) dup = true;
      if(dup) continue;
      int n = ArraySize(cur);
      ArrayResize(cur, n + 1);
      cur[n] = c;
     }
   return ArraySize(cur);
  }

bool NewsBlocked(const string sym, string &what)
  {
   string cur[];
   if(SymbolCurrencies(sym, cur) == 0)
      return false;
   datetime now = TimeCurrent();
   int win = InpNewsMinutes * 60;

   if(InTester())
     {
      for(int i = 0; i < ArraySize(g_newsTime); i++)
        {
         if(MathAbs((double)(g_newsTime[i] - now)) > win)
            continue;
         for(int k = 0; k < ArraySize(cur); k++)
            if(g_newsCur[i] == cur[k])
              {
               what = StringFormat("annonce majeure %s à %s", cur[k], TimeToString(g_newsTime[i], TIME_MINUTES));
               return true;
              }
        }
      return false;
     }

   for(int k = 0; k < ArraySize(cur); k++)
     {
      MqlCalendarValue vals[];
      ResetLastError();
      if(!CalendarValueHistory(vals, now - win, now + win, NULL, cur[k]))
        {
         if(!g_newsWarned && GetLastError() != 0)
           {
            g_newsWarned = true;
            Log("ATTENTION : calendrier économique illisible (erreur " + IntegerToString(GetLastError()) +
                "). Vérifiez Outils > Options > Serveur : « Activer les nouvelles ».");
           }
         continue;
        }
      for(int i = 0; i < ArraySize(vals); i++)
        {
         MqlCalendarEvent ev;
         if(CalendarEventById(vals[i].event_id, ev) && ev.importance == CALENDAR_IMPORTANCE_HIGH)
           {
            what = StringFormat("annonce majeure %s « %s » à %s", cur[k], ev.name, TimeToString(vals[i].time, TIME_MINUTES));
            return true;
           }
        }
     }
   return false;
  }
