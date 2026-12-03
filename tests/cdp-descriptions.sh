# Tests de cisco/scripts/ios/cdp-descriptions.
. "$(dirname "$0")/outils.sh"
S=cisco/scripts/ios/cdp-descriptions

voisins() {
	scenario <<'IOS'
>>> show cdp neighbors detail
-------------------------
Device ID: sw-etage2.example.net
Entry address(es): 
  IP address: 198.51.100.3
Platform: cisco WS-C2960X-24PS-L,  Capabilities: Switch IGMP 
Interface: GigabitEthernet1/0/49,  Port ID (outgoing port): GigabitEthernet1/0/52
Holdtime : 150 sec
-------------------------
Device ID: SEP00005E005302
Entry address(es): 
  IP address: 198.51.100.40
Platform: Cisco IP Phone 8845,  Capabilities: Host Phone Two-port Mac Relay 
Interface: GigabitEthernet1/0/7,  Port ID (outgoing port): Port 1
>>> show lldp neighbors detail
------------------------------------------------
Local Intf: Gi1/0/3
Chassis id: 0000.5e00.5310
Port id: 0000.5e00.5310
Port Description: eth0
System Name: ap-hall

------------------------------------------------
Local Intf: Gi1/0/49
Chassis id: 0000.5e00.5320
Port id: Gi1/0/52
System Name: sw-etage2
>>> show interfaces description
Interface                      Status         Protocol Description
Gi1/0/3                        up             up       
Gi1/0/7                        up             up       telephone accueil
Gi1/0/49                       up             up       
IOS
}

cas "aperçu : rien n'est modifié"
voisins
lancer $S
reussi
etapes_ok 3
sortie_contient "Gi1/0/49 : sw-etage2:Gi1/0/52"
sortie_contient "Gi1/0/3 : ap-hall:eth0"
sortie_contient "Gi1/0/7: already described"
pas_envoye "configure terminal"

cas "application sans écraser"
voisins
lancer $S RELAIS_PARAM_APPLIQUER=true
reussi
envoye "interface Gi1/0/49"
envoye "description sw-etage2:Gi1/0/52"
envoye "description ap-hall:eth0"
pas_envoye "interface Gi1/0/7"
[ "$(grep -c '^description' "$FAUX_DIR/journal")" -eq 2 ] || faute "nombre de descriptions"

cas "application en écrasant"
voisins
lancer $S RELAIS_PARAM_APPLIQUER=true RELAIS_PARAM_ECRASER=true
reussi
envoye "description SEP00005E005302:Port 1"

termine
