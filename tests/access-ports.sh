# Tests de cisco/scripts/ios/access-ports.
. "$(dirname "$0")/outils.sh"
S=cisco/scripts/ios/access-ports

mode() {
	scenario <<IOS
>>> show interfaces $1 switchport
Name: $1
Switchport: Enabled
Administrative Mode: $2
Operational Mode: $2
IOS
}
vlans() {
	scenario <<'IOS'
>>> show vlan id (10|20)
VLAN Name                             Status    Ports
---- -------------------------------- --------- -------------------------------
10   DONNEES                          active    Gi1/0/1
IOS
}

cas "deux ports, voix, portfast et bpduguard"
vlans
mode Gi1/0/1 "static access"
mode Gi1/0/2 "dynamic auto"
lancer $S "RELAIS_PARAM_PORTS=Gi1/0/1,Gi1/0/2" RELAIS_PARAM_VLAN=10 RELAIS_PARAM_VLAN_VOIX=20 RELAIS_PARAM_DESCRIPTION=poste RELAIS_PARAM_PORTFAST=true RELAIS_PARAM_BPDUGUARD=true
reussi
etapes_ok 4
envoye "interface Gi1/0/1"
envoye "interface Gi1/0/2"
envoye "description poste"
envoye "switchport mode access"
envoye "switchport access vlan 10"
envoye "switchport voice vlan 20"
envoye "spanning-tree portfast"
envoye "spanning-tree bpduguard enable"

cas "port en trunk refusé"
vlans
mode Gi1/0/49 trunk
lancer $S RELAIS_PARAM_PORTS=Gi1/0/49 RELAIS_PARAM_VLAN=10
echoue
etape_ko 2
pas_envoye "switchport mode access"
derniere_ligne "trunk"

cas "port en trunk forcé"
vlans
mode Gi1/0/49 trunk
lancer $S RELAIS_PARAM_PORTS=Gi1/0/49 RELAIS_PARAM_VLAN=10 RELAIS_PARAM_FORCER=true RELAIS_PARAM_PORTFAST=false RELAIS_PARAM_BPDUGUARD=false
reussi
envoye "switchport mode access"
pas_envoye "spanning-tree portfast"

cas "VLAN absent refusé"
scenario <<'IOS'
>>> show vlan id 10
VLAN id 10 not found in current VLAN database
IOS
lancer $S RELAIS_PARAM_PORTS=Gi1/0/1 RELAIS_PARAM_VLAN=10
echoue
derniere_ligne "VLAN 10"
pas_envoye "configure terminal"

cas "description avec saut de ligne : injection refusée"
vlans
mode Gi1/0/1 "static access"
lancer $S RELAIS_PARAM_PORTS=Gi1/0/1 RELAIS_PARAM_VLAN=10 "RELAIS_PARAM_DESCRIPTION=poste
end
write erase"
echoue
etape_ko 1
[ ! -s "$FAUX_DIR/journal" ] || faute "commande envoyée malgré le refus"
sortie_sans "write erase"

cas "port avec saut de ligne : injection refusée"
lancer $S "RELAIS_PARAM_PORTS=Gi1/0/1
reload" RELAIS_PARAM_VLAN=10
echoue
[ ! -s "$FAUX_DIR/journal" ] || faute "commande envoyée malgré le refus"

cas "VLAN hors plage"
lancer $S RELAIS_PARAM_PORTS=Gi1/0/1 RELAIS_PARAM_VLAN=4095
echoue
etape_ko 1

termine
