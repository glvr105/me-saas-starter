//+------------------------------------------------------------------+
//| MAE_Common.mqh : outils partagés par tous les fichiers du robot  |
//+------------------------------------------------------------------+
//--- Numéros des modules (le numéro magique = InpMagicBase × 100 + module)
#define MAE_MOD_TURTLE    1   // Module 1 : tendance, cassure Donchian
#define MAE_MOD_PULLBACK  3   // Module 3 : repli en tendance (étape 3)
#define MAE_MOD_VOLBREAK  4   // Module 4 : cassure de volatilité (étape 3)

//--- État de chaque actif suivi
struct SymState
  {
   string   name;        // nom exact du symbole chez le courtier
   bool     ok;          // symbole trouvé et utilisable
   int      hATR;        // indicateur ATR du module 1
   datetime lastBar;     // dernière bougie H4 traitée par le module 1
   string   status;      // dernière décision, affichée sur le panneau
   datetime statusTime;
  };
SymState g_sym[];

void Log(const string msg) { Print("[MAE] ", msg); }

datetime DayStart(const datetime t) { return (datetime)((long)t - ((long)t % 86400)); }

bool InTester() { return (bool)MQLInfoInteger(MQL_TESTER); }

string ModuleName(const int m)
  {
   switch(m)
     {
      case MAE_MOD_TURTLE:   return "M1-Tendance";
      case MAE_MOD_PULLBACK: return "M3-Repli";
      case MAE_MOD_VOLBREAK: return "M4-CassureVol";
     }
   return "M?";
  }

long MagicFor(const int module) { return (long)InpMagicBase * 100 + module; }

//--- Module d'une position à partir de son numéro magique (0 = pas une position du robot)
int ModuleFromMagic(const long magic)
  {
   long base = (long)InpMagicBase * 100;
   if(magic > base && magic < base + 100)
      return (int)(magic - base);
   return 0;
  }

bool IsOurMagic(const long magic) { return ModuleFromMagic(magic) > 0; }

//--- Arrondi d'un prix au pas de cotation du symbole
double NormalizePriceSym(const string sym, const double p)
  {
   double ts  = SymbolInfoDouble(sym, SYMBOL_TRADE_TICK_SIZE);
   int digits = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);
   if(ts <= 0.0)
      return NormalizeDouble(p, digits);
   return NormalizeDouble(MathRound(p / ts) * ts, digits);
  }

void SetStatus(const int i, const string msg)
  {
   g_sym[i].status = msg;
   g_sym[i].statusTime = TimeCurrent();
  }
