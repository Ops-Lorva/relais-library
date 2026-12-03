# Tests de cisco/scripts/ios/dhcp-snooping.
. "$(dirname "$0")/outils.sh"
S=cisco/scripts/ios/dhcp-snooping

cas "activation : confiance avant l'activation globale"
lancer $S RELAIS_PARAM_VLANS=10,20 "RELAIS_PARAM_CONFIANCE=Gi1/0/49,Gi1/0/50" RELAIS_PARAM_CONFIRMER=true
reussi
etapes_ok 4
envoye "interface Gi1/0/49"
envoye "interface Gi1/0/50"
envoye "ip dhcp snooping trust"
envoye "ip dhcp snooping vlan 10,20"
envoye "no ip dhcp snooping information option"
envoye "ip dhcp snooping"
avant "ip dhcp snooping trust" "ip dhcp snooping"
avant "ip dhcp snooping vlan 10,20" "ip dhcp snooping"

cas "option 82 gardée"
lancer $S RELAIS_PARAM_VLANS=10 RELAIS_PARAM_CONFIANCE=Gi1/0/49 RELAIS_PARAM_CONFIRMER=true RELAIS_PARAM_OPTION82=true
reussi
pas_envoye "no ip dhcp snooping information option"

cas "sans port de confiance refusé"
lancer $S RELAIS_PARAM_VLANS=10 RELAIS_PARAM_CONFIRMER=true
echoue
etape_ko 1
[ ! -s "$FAUX_DIR/journal" ] || faute "commande envoyée malgré le refus"

cas "sans confirmation refusé"
lancer $S RELAIS_PARAM_VLANS=10 RELAIS_PARAM_CONFIANCE=Gi1/0/49
echoue
[ ! -s "$FAUX_DIR/journal" ] || faute "commande envoyée malgré le refus"

termine
