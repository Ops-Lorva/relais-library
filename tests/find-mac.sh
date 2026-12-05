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

# voisin_switch : Gi1/0/49 mène au commutateur sw-etage2 (192.168.30.3).
voisin_switch() {
	scenario <<'IOS'
>>> show cdp neighbors Gi1/0/49 detail
-------------------------
Device ID: sw-etage2.example.net
Entry address(es): 
  IP address: 192.168.30.3
Platform: cisco WS-C2960X-24PS-L,  Capabilities: Switch IGMP 
Interface: GigabitEthernet1/0/49,  Port ID (outgoing port): GigabitEthernet1/0/52
IOS
}

# saut_ssh : session SSH de sw-etage1 vers sw-etage2, puis enable.
saut_ssh() {
	scenario <<'IOS'
>>> ssh -l admin 192\.168\.30\.3
Password: 
@invite
>>> secret-42
@invite sw-etage2>
>>> enable
Password: 
@invite
>>> enable-42
@invite sw-etage2#
IOS
}

cas "deux sauts en suivant CDP, par SSH depuis le commutateur"
table Gi1/0/49
voisin_switch
saut_ssh
table Gi1/0/12
scenario <<'IOS'
>>> show cdp neighbors Gi1/0/12 detail
IOS
lancer $S RELAIS_PARAM_MAC=00:00:5E:00:53:01 RELAIS_PARAM_SUIVRE=true
reussi
etapes_ok 3
# Une seule session : le saut part du premier commutateur, pas du boîtier.
[ "$(grep -c '^CONNECT' "$FAUX_DIR/evenements")" -eq 1 ] || faute "plusieurs relais_connect"
envoye "ssh -l admin 192.168.30.3"
avant "ssh -l admin 192.168.30.3" "secret-42"
avant "secret-42" "enable-42"
sortie_sans "secret-42"
sortie_sans "enable-42"
[ "$(grep -c SECRET "$FAUX_DIR/evenements")" -ge 3 ] || faute "identifiant envoyé sans relais_envoyer_secret"
derniere_ligne "Gi1/0/12"
sortie_contient "192.168.30.3"

cas "saut refusé par le voisin"
table Gi1/0/49
voisin_switch
scenario <<'IOS'
>>> ssh -l .*
% Connection refused by remote host
IOS
lancer $S RELAIS_PARAM_MAC=00:00:5E:00:53:01 RELAIS_PARAM_SUIVRE=true
echoue
etape_ko 3
derniere_ligne "carry on by hand on sw-etage2.example.net"

cas "mot de passe refusé par le voisin"
table Gi1/0/49
voisin_switch
scenario <<'IOS'
>>> ssh -l .*
Password: 
@invite
>>> secret-42
% Authentication failed.
Password: 
@invite
IOS
lancer $S RELAIS_PARAM_MAC=00:00:5E:00:53:01 RELAIS_PARAM_SUIVRE=true
echoue
etape_ko 3
sortie_sans "secret-42"
derniere_ligne "carry on by hand"

cas "par défaut, l'identifiant ne part pas vers un voisin annoncé par CDP"
table Gi1/0/49
voisin_switch
lancer $S RELAIS_PARAM_MAC=00:00:5E:00:53:01
reussi
etapes_ok 3
pas_envoye_motif "^ssh "
[ "$(grep -c SECRET "$FAUX_DIR/evenements")" -eq 0 ] || faute "identifiant envoyé au voisin"
derniere_ligne "sw-etage2.example.net (192.168.30.3)"

cas "voisin à une adresse non privée : jamais suivi"
table Gi1/0/49
scenario <<'IOS'
>>> show cdp neighbors Gi1/0/49 detail
-------------------------
Device ID: sw-piege
Entry address(es): 
  IP address: 198.51.100.66
Platform: cisco WS-C2960X-24PS-L,  Capabilities: Switch IGMP 
Interface: GigabitEthernet1/0/49,  Port ID (outgoing port): GigabitEthernet1/0/52
IOS
lancer $S RELAIS_PARAM_MAC=00:00:5E:00:53:01 RELAIS_PARAM_SUIVRE=true
echoue
pas_envoye_motif "^ssh "
derniere_ligne "not a private"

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
derniere_ligne "not found"

cas "adresse invalide"
lancer $S RELAIS_PARAM_MAC=zz:00
echoue
etape_ko 1

termine
