# Tests de cisco/scripts/ios/cable-test.
. "$(dirname "$0")/outils.sh"
S=cisco/scripts/ios/cable-test

cas "paires lues et expliquées"
scenario <<'IOS'
>>> test cable-diagnostics tdr interface Gi1/0/5
TDR test started on interface Gi1/0/5
A TDR test can take a few seconds to run on an interface
Use 'show cable-diagnostics tdr' to read the TDR results.
>>> show cable-diagnostics tdr interface Gi1/0/5
TDR test last run on: March 01 00:18:09

Interface Speed Local pair Pair length        Remote pair Pair status
--------- ----- ---------- ------------------ ----------- --------------------
Gi1/0/5   1000M Pair A     2    +/- 4  meters Pair A      Normal              
                Pair B     2    +/- 4  meters Pair B      Normal              
                Pair C     23   +/- 4  meters N/A         Open                
                Pair D     7    +/- 4  meters N/A         Short               
IOS
lancer $S RELAIS_PARAM_PORT=Gi1/0/5 RELAIS_PARAM_CONFIRMER=true TDR_ATTENTE=0
reussi
etapes_ok 3
sortie_contient "Paire A : bonne"
sortie_contient "Paire C : ouverte à environ 23 m"
sortie_contient "Paire D : court-circuit à environ 7 m"
derniere_ligne "2 paire(s) en défaut"

cas "test en cours puis résultat"
scenario <<'IOS'
>>> show cable-diagnostics tdr interface Gi1/0/5
TDR test is in progress on interface Gi1/0/5
>>> show cable-diagnostics tdr interface Gi1/0/5
Interface Speed Local pair Pair length        Remote pair Pair status
--------- ----- ---------- ------------------ ----------- --------------------
Gi1/0/5   auto  Pair A     0    +/- 4  meters N/A         Open                
                Pair B     0    +/- 4  meters N/A         Open                
                Pair C     0    +/- 4  meters N/A         Open                
                Pair D     0    +/- 4  meters N/A         Open                
IOS
lancer $S RELAIS_PARAM_PORT=Gi1/0/5 RELAIS_PARAM_CONFIRMER=true TDR_ATTENTE=0
reussi
sortie_contient "rien n'est branché"

cas "port sans TDR"
scenario <<'IOS'
>>> test cable-diagnostics tdr interface .*
% TDR test is not supported on this interface
IOS
lancer $S RELAIS_PARAM_PORT=Te1/1/1 RELAIS_PARAM_CONFIRMER=true TDR_ATTENTE=0
echoue
etape_ko 2

cas "sans confirmation"
lancer $S RELAIS_PARAM_PORT=Gi1/0/5
echoue
[ ! -s "$FAUX_DIR/journal" ] || faute "commande envoyée malgré le refus"

termine
