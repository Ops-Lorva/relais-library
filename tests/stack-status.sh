# Tests de cisco/scripts/iosxe/stack-status.
. "$(dirname "$0")/outils.sh"
S=cisco/scripts/iosxe/stack-status

pile() {
	scenario <<'IOS'
>>> show switch
Switch/Stack Mac Address : 0000.5e00.5301 - Local Mac Address
Mac persistency wait time: Indefinite
                                             H/W   Current
Switch#   Role    Mac Address     Priority Version  State 
-------------------------------------------------------------------------------------
*1       Active   0000.5e00.5301     15     V02     Ready                
 2       Standby  0000.5e00.5302     14     V02     Ready                
 3       Member   0000.5e00.5303     1      V02     Version Mismatch     
>>> show switch stack-ports summary
Sw#/Port#  Port Status  Neighbor  Cable Length   Link OK   Link Active   Sync OK   #Changes to LinkOK  In Loopback
-------------------------------------------------------------------------------------------------------------------
1/1        OK           3         50cm           Yes       Yes           Yes        1                   No  
1/2        OK           2         50cm           Yes       Yes           Yes        1                   No  
2/1        OK           1         50cm           Yes       Yes           Yes        1                   No  
2/2        DOWN         None      No cable       No        No            No         0                   No  
3/1        OK           1         50cm           Yes       Yes           Yes        1                   No  
3/2        OK           2         50cm           Yes       Yes           Yes        1                   No  
IOS
}

cas "état : membres et câbles"
pile
lancer $S
reussi
etapes_ok 3
sortie_contient "3 membre(s)"
sortie_contient "membre 3 : Version Mismatch"
sortie_contient "port de pile 2/2 DOWN"
pas_envoye_motif "renumber|priority"

cas "renuméroter"
pile
scenario <<'IOS'
>>> switch 3 renumber 4
WARNING: Changing the switch number may result in a configuration change for that switch.
The interface configuration associated with the old switch number will remain as a provisioned configuration.
New Switch Number will be effective after next reboot. Do you want to continue?[y/n]? [y]: 
@@
IOS
lancer $S RELAIS_PARAM_ACTION=renumeroter RELAIS_PARAM_MEMBRE=3 RELAIS_PARAM_NOUVEAU_NUMERO=4 RELAIS_PARAM_CONFIRMER=true
reussi
envoye "switch 3 renumber 4"
envoye "y"
derniere_ligne "reload slot 3"

cas "renuméroter vers un numéro pris"
pile
lancer $S RELAIS_PARAM_ACTION=renumeroter RELAIS_PARAM_MEMBRE=3 RELAIS_PARAM_NOUVEAU_NUMERO=2 RELAIS_PARAM_CONFIRMER=true
echoue
pas_envoye_motif "renumber"

cas "renuméroter sans confirmation"
pile
lancer $S RELAIS_PARAM_ACTION=renumeroter RELAIS_PARAM_MEMBRE=3 RELAIS_PARAM_NOUVEAU_NUMERO=4
echoue
pas_envoye_motif "renumber"

cas "priorité"
pile
scenario <<'IOS'
>>> switch 2 priority 15
Changing the Switch Priority of Switch Number 2 to 15
Do you want to continue?[y/n]? [y]: 
@@
New Priority has been set successfully
IOS
lancer $S RELAIS_PARAM_ACTION=priorite RELAIS_PARAM_MEMBRE=2 RELAIS_PARAM_PRIORITE=15
reussi
envoye "switch 2 priority 15"
envoye "y"

cas "membre inconnu"
pile
lancer $S RELAIS_PARAM_ACTION=priorite RELAIS_PARAM_MEMBRE=7 RELAIS_PARAM_PRIORITE=15
echoue
pas_envoye_motif "priority"

termine
