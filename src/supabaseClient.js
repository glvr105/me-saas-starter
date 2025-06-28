import { createClient } from '@supabase/supabase-js';

const supabaseUrl = 'https://jfbdhmdkidudbidjgspk.supabase.co'; // remplace bien ici
const supabaseAnonKey = 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImpmYmRobWRraWR1ZGJpZGpnc3BrIiwicm9sZSI6ImFub24iLCJpYXQiOjE3NTEwNzI3NDYsImV4cCI6MjA2NjY0ODc0Nn0.5yvfqLCntNe_Nm22WZgIJTqBKhkC7_R2i-LtBj64idg'; // ta clé publique ici

const supabase = createClient(supabaseUrl, supabaseAnonKey);

export default supabase; // ✅ Export par défaut


