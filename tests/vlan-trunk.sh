# Tests de cisco/scripts/ios/vlan-trunk.
. "$(dirname "$0")/outils.sh"
S=cisco/scripts/ios/vlan-trunk

vtp() {
	scenario <<IOS
>>> show vtp status
VTP Version capable             : 1 to 3
VTP version running             : 1
VTP Domain Name                 : 
VTP Operating Mode              : $1
IOS
}

cas "VLAN créé et ajouté aux trunks"
vtp Transparent
scenario <<'IOS'
>>> switchport trunk encapsulation dot1q
                       ^
% Invalid input detected at '^' marker.
IOS
lancer $S RELAIS_PARAM_VLAN=30 RELAIS_PARAM_NOM_VLAN=VOIX "RELAIS_PARAM_TRUNKS=Gi1/0/49,Gi1/0/50" RELAIS_PARAM_VLAN_NATIF=999
reussi
etapes_ok 4
envoye "vlan 30"
envoye "name VOIX"
envoye "interface Gi1/0/49"
envoye "interface Gi1/0/50"
envoye "switchport mode trunk"
envoye "switchport trunk allowed vlan add 30"
envoye "switchport trunk native vlan 999"
pas_envoye_motif "^switchport trunk allowed vlan [0-9]"
avant "vlan 30" "interface Gi1/0/49"

cas "liste remplacée"
vtp Server
lancer $S RELAIS_PARAM_VLAN=30 RELAIS_PARAM_TRUNKS=Gi1/0/49 RELAIS_PARAM_AUTORISES=remplacer RELAIS_PARAM_VLANS_AUTORISES=10,20,30-40
reussi
envoye "switchport trunk allowed vlan 10,20,30-40"

cas "remplacer sans liste refusé"
lancer $S RELAIS_PARAM_VLAN=30 RELAIS_PARAM_TRUNKS=Gi1/0/49 RELAIS_PARAM_AUTORISES=remplacer
echoue
etape_ko 1

cas "VTP client refusé"
vtp Client
lancer $S RELAIS_PARAM_VLAN=30
echoue
etape_ko 2
pas_envoye "vlan 30"

cas "VLAN seul, sans trunk"
vtp Transparent
lancer $S RELAIS_PARAM_VLAN=30
reussi
envoye "vlan 30"
pas_envoye "switchport mode trunk"

cas "nom de VLAN avec saut de ligne refusé"
lancer $S RELAIS_PARAM_VLAN=30 "RELAIS_PARAM_NOM_VLAN=VOIX
no vlan 1"
echoue
etape_ko 1
[ ! -s "$FAUX_DIR/journal" ] || faute "commande envoyée malgré le refus"

termine
