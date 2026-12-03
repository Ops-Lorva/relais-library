# Tests de cisco/scripts/ios/find-mac.
. "$(dirname "$0")/outils.sh"
S=cisco/scripts/ios/find-mac

table() {
	scenario <<IOS
>>> show mac address-table address 0000\.5e00\.5301
          Mac Address Table
-------------------------------------------

Vlan    Mac Address       Type        Ports
----    -----------       --------    -----
  10    0000.5e00.5301    DYNAMIC     $1
Total Mac Addresses for this criterion: 1
IOS
}

cas "deux sauts en suivant CDP"
table Gi1/0/49
scenario <<'IOS'
>>> show cdp neighbors Gi1/0/49 detail
-------------------------
Device ID: sw-etage2.example.net
Entry address(es): 
  IP address: 198.51.100.3
Platform: cisco WS-C2960X-24PS-L,  Capabilities: Switch IGMP 
Interface: GigabitEthernet1/0/49,  Port ID (outgoing port): GigabitEthernet1/0/52
IOS
table Gi1/0/12
scenario <<'IOS'
>>> show cdp neighbors Gi1/0/12 detail
IOS
lancer $S RELAIS_PARAM_MAC=00:00:5E:00:53:01
reussi
etapes_ok 3
grep -q "CONNECT ssh:198.51.100.3" "$FAUX_DIR/evenements" || faute "pas de saut vers 198.51.100.3"
derniere_ligne "Gi1/0/12"
sortie_contient "198.51.100.3"

cas "agrégat : membre suivi"
table Po1
scenario <<'IOS'
>>> show interfaces Po1 \| include Members in this channel
  Members in this channel: Gi1/0/49 Gi1/0/50 
>>> show cdp neighbors Gi1/0/49 detail
-------------------------
Device ID: SEP00005E005302
  IP address: 198.51.100.40
Platform: Cisco IP Phone 8845,  Capabilities: Host Phone Two-port Mac Relay 
Interface: GigabitEthernet1/0/49,  Port ID (outgoing port): Port 1
IOS
lancer $S RELAIS_PARAM_MAC=0000.5e00.5301
reussi
envoye "show cdp neighbors Gi1/0/49 detail"
derniere_ligne "Po1"
grep -q "CONNECT ssh:198.51.100.40" "$FAUX_DIR/evenements" && faute "saut vers un téléphone"
true

cas "adresse inconnue"
scenario <<'IOS'
>>> show mac address-table address .*
          Mac Address Table
-------------------------------------------
Total Mac Addresses for this criterion: 0
IOS
lancer $S RELAIS_PARAM_MAC=0000-5e00-5301
echoue
derniere_ligne "introuvable"

cas "adresse invalide"
lancer $S RELAIS_PARAM_MAC=zz:00
echoue
etape_ko 1

termine
