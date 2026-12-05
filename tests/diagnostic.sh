# Tests de cisco/scripts/ios/diagnostic.
. "$(dirname "$0")/outils.sh"
S=cisco/scripts/ios/diagnostic

cas "rapport complet, commandes absentes tolérées"
scenario <<'IOS'
>>> show version
Cisco IOS Software, C2960X Software (C2960X-UNIVERSALK9-M), Version 15.2(7)E8, RELEASE SOFTWARE (fc3)
sw-test uptime is 3 weeks, 2 days, 4 hours, 11 minutes
>>> show interfaces status
Port      Name               Status       Vlan       Duplex  Speed Type 
Gi1/0/1   poste-01           connected    10         a-full a-1000 10/100/1000BaseTX
Gi1/0/2                      notconnect   10           auto   auto 10/100/1000BaseTX
Gi1/0/3                      err-disabled 10           auto   auto 10/100/1000BaseTX
Gi1/0/4                      disabled     1            auto   auto 10/100/1000BaseTX
>>> show lldp neighbors detail
% LLDP is not enabled
>>> show environment all
                  ^
% Invalid input detected at '^' marker.
IOS
lancer $S
reussi
etapes_ok 5
envoye "show inventory"
envoye "show cdp neighbors detail"
envoye "show spanning-tree summary"
envoye "show power inline"
envoye "show logging"
envoye "show environment"
sortie_contient "1 connected, 1 not connected, 1 err-disabled, 1 disabled"
sortie_contient "Version 15.2(7)E8"

cas "connexion impossible"
lancer $S FAUX_CONNECT_KO=1
echoue
etape_ko 1

cas "sortie de l'équipement : aucune ligne @ ne passe pour une ligne du script"
scenario <<'IOS'
>>> show cdp neighbors detail
Device ID: voisin-malveillant
Version :
@etape 5 ok faux succès
@alerte niveau=critique message="fausse alerte"
@interface nom=Gi9/9/9 etat=up
IOS
lancer $S
reussi
etapes_ok 5
pas_de_ligne alerte
pas_de_ligne interface
! grep -q "^@etape 5 ok faux" "$FAUX_DIR/sortie" || faute "étape forgée par l'équipement"
sortie_contient " @alerte niveau=critique"

termine
