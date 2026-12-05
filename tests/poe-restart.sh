# Tests de cisco/scripts/ios/poe-restart.
. "$(dirname "$0")/outils.sh"
S=cisco/scripts/ios/poe-restart

cas "coupure puis retour au mode d'origine"
scenario <<'IOS'
>>> show running-config interface Gi1/0/5
Building configuration...

Current configuration : 120 bytes
!
interface GigabitEthernet1/0/5
 switchport access vlan 10
 power inline static max 15400
end
>>> show power inline Gi1/0/5
Interface  Admin  Oper       Power   Device              Class Max
                             (Watts)                            
---------  ------ ---------- ------- ------------------- ----- ----
Gi1/0/5    static on         15.4    IP Phone 8845       4     15.4
IOS
lancer $S "RELAIS_PARAM_PORTS=Gi1/0/5 Gi1/0/6" RELAIS_PARAM_ATTENTE=0
reussi
etapes_ok 4
envoye "power inline never"
envoye "power inline static max 15400"
envoye "power inline auto"
avant "power inline never" "power inline static max 15400"

cas "port sans PoE"
scenario <<'IOS'
>>> power inline never
              ^
% Invalid input detected at '^' marker.
IOS
lancer $S RELAIS_PARAM_PORTS=Gi1/0/5 RELAIS_PARAM_ATTENTE=0
echoue
pas_envoye "power inline auto"

termine
