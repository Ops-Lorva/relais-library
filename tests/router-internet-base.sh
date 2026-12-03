# Tests de cisco/scripts/router/router-internet-base.
. "$(dirname "$0")/outils.sh"
S=cisco/scripts/router/router-internet-base
P="RELAIS_PARAM_WAN=Gi0/0/0 RELAIS_PARAM_LAN=Gi0/0/1 RELAIS_PARAM_LAN_IP=192.0.2.1 RELAIS_PARAM_LAN_MASQUE=255.255.255.0 RELAIS_PARAM_DNS1=198.51.100.53 RELAIS_PARAM_CONFIRMER=true"

cas "WAN en DHCP, NAT, DHCP LAN, gestion limitée au LAN"
lancer $S $P RELAIS_PARAM_WAN_MODE=dhcp RELAIS_PARAM_DHCP=true RELAIS_PARAM_DNS2=203.0.113.53 RELAIS_PARAM_ENREGISTRER=false
reussi
etapes_ok 6
envoye "interface Gi0/0/0"
envoye "ip address dhcp"
envoye "ip nat outside"
envoye "interface Gi0/0/1"
envoye "ip address 192.0.2.1 255.255.255.0"
envoye "ip nat inside"
envoye "no shutdown"
envoye "ip access-list standard RELAIS-NAT"
envoye "permit 192.0.2.0 0.0.0.255"
envoye "ip nat inside source list RELAIS-NAT interface Gi0/0/0 overload"
envoye "ip dhcp excluded-address 192.0.2.1"
envoye "ip dhcp pool RELAIS-LAN"
envoye "network 192.0.2.0 255.255.255.0"
envoye "default-router 192.0.2.1"
envoye "dns-server 198.51.100.53 203.0.113.53"
envoye "ip name-server 198.51.100.53 203.0.113.53"
envoye "ip access-list standard RELAIS-GESTION"
envoye "access-class RELAIS-GESTION in"
envoye "no ip http server"
pas_envoye_motif "^ip route 0\.0\.0\.0"
pas_envoye "write memory"

cas "WAN fixe avec passerelle, sans DHCP LAN"
lancer $S $P RELAIS_PARAM_WAN_MODE=fixe RELAIS_PARAM_WAN_IP=203.0.113.10 RELAIS_PARAM_WAN_MASQUE=255.255.255.248 RELAIS_PARAM_PASSERELLE=203.0.113.9 RELAIS_PARAM_DHCP=false
reussi
envoye "ip address 203.0.113.10 255.255.255.248"
envoye "ip route 0.0.0.0 0.0.0.0 203.0.113.9"
pas_envoye "ip dhcp pool RELAIS-LAN"

cas "réseau /26 : masque inverse"
lancer $S RELAIS_PARAM_WAN=Gi0/0/0 RELAIS_PARAM_LAN=Gi0/0/1 RELAIS_PARAM_LAN_IP=192.0.2.65 RELAIS_PARAM_LAN_MASQUE=255.255.255.192 RELAIS_PARAM_DNS1=198.51.100.53 RELAIS_PARAM_CONFIRMER=true
reussi
envoye "permit 192.0.2.64 0.0.0.63"
envoye "network 192.0.2.64 255.255.255.192"

cas "masque invalide"
lancer $S $P RELAIS_PARAM_LAN_MASQUE=255.0.255.0
echoue
etape_ko 1
[ ! -s "$FAUX_DIR/journal" ] || faute "envoi malgré le refus"

cas "WAN fixe sans passerelle"
lancer $S $P RELAIS_PARAM_WAN_MODE=fixe RELAIS_PARAM_WAN_IP=203.0.113.10 RELAIS_PARAM_WAN_MASQUE=255.255.255.248
echoue
etape_ko 1

cas "même interface WAN et LAN"
lancer $S $P RELAIS_PARAM_LAN=Gi0/0/0
echoue
etape_ko 1

cas "sans confirmation"
lancer $S RELAIS_PARAM_WAN=Gi0/0/0 RELAIS_PARAM_LAN=Gi0/0/1 RELAIS_PARAM_LAN_IP=192.0.2.1 RELAIS_PARAM_LAN_MASQUE=255.255.255.0 RELAIS_PARAM_DNS1=198.51.100.53
echoue
[ ! -s "$FAUX_DIR/journal" ] || faute "envoi malgré le refus"

cas "commande refusée"
scenario <<'IOS'
>>> ip nat outside
                 ^
% Invalid input detected at '^' marker.
IOS
lancer $S $P
echoue
etape_ko 2
derniere_ligne "ip nat outside"

termine
