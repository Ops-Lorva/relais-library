# Tests de cisco/scripts/ios/push-config.
. "$(dirname "$0")/outils.sh"
S=cisco/scripts/ios/push-config

# equipement : réponses communes d'un switch joint en SSH.
equipement() {
	scenario <<'IOS'
>>> show running-config \| include \^hostname
hostname sw-test
>>> copy (startup|running)-config tftp://.*
Address or name of remote host [192.0.2.10]? 
@@
Destination filename [sw-test-avant.cfg]? 
@@
!!
3150 bytes copied in 0.420 secs (7500 bytes/sec)
IOS
}

P="RELAIS_PARAM_CONFIG=sw-acces.cfg RELAIS_PARAM_CONFIG_MD5=0123456789abcdef0123456789abcdef RELAIS_PARAM_CONFIG_TAILLE=2214 RELAIS_PARAM_CONFIRMER=true"

cas "startup-config en TFTP"
equipement
scenario <<'IOS'
>>> copy tftp://192\.0\.2\.10/sw-acces\.cfg startup-config
Destination filename [startup-config]? 
@@
Accessing tftp://192.0.2.10/sw-acces.cfg...
Loading sw-acces.cfg from 192.0.2.10 (via Vlan1): !
[OK - 2214 bytes]
[OK]
2214 bytes copied in 0.311 secs (7119 bytes/sec)
IOS
lancer $S $P RELAIS_PARAM_CIBLE=startup-config RELAIS_PARAM_PROTOCOLE=tftp
reussi
etapes_ok 5
envoye "terminal length 0"
envoye "copy tftp://192.0.2.10/sw-acces.cfg startup-config"
envoye_motif "^copy startup-config tftp://192\.0\.2\.10/sw-test-[0-9]{8}-[0-9]{4}-startup\.cfg$"
avant "show running-config | include ^hostname" "copy tftp://192.0.2.10/sw-acces.cfg startup-config"
pas_envoye "reload"
pas_envoye "write memory"
grep -q "IPVERS 198.51.100.2" "$FAUX_DIR/evenements" || faute "relais_ip_vers non appelé"

cas "refus sans fichier"
equipement
lancer $S RELAIS_PARAM_CONFIRMER=true RELAIS_PARAM_CIBLE=startup-config
echoue
etape_ko 1
derniere_ligne "no configuration file"
[ ! -s "$FAUX_DIR/journal" ] || faute "commande envoyée malgré le refus"

cas "refus sans confirmation"
equipement
lancer $S RELAIS_PARAM_CONFIG=sw-acces.cfg RELAIS_PARAM_CONFIRMER=false
echoue
derniere_ligne "confirmation"
[ ! -s "$FAUX_DIR/journal" ] || faute "commande envoyée malgré le refus"

cas "running-config en HTTP : lignes refusées"
equipement
scenario <<'IOS'
>>> copy http://192\.0\.2\.10:8069/sw-acces\.cfg running-config
Destination filename [running-config]? 
@@
Accessing http://192.0.2.10:8069/sw-acces.cfg...
Loading http://192.0.2.10:8069/sw-acces.cfg 
interface GigabitEthernet1/0/99
            ^
% Invalid input detected at '^' marker.

2214 bytes copied in 0.402 secs (5507 bytes/sec)
IOS
lancer $S $P RELAIS_PARAM_CIBLE=running-config RELAIS_PARAM_PROTOCOLE=http RELAIS_PARAM_ENREGISTRER=true
echoue
etape_ko 4
envoye "copy http://192.0.2.10:8069/sw-acces.cfg running-config"
pas_envoye "write memory"
derniere_ligne "1 line(s) refused"

cas "running-config fusionnée puis enregistrée"
equipement
scenario <<'IOS'
>>> copy tftp://192\.0\.2\.10/sw-acces\.cfg running-config
Destination filename [running-config]? 
@@
Accessing tftp://192.0.2.10/sw-acces.cfg...
Loading sw-acces.cfg from 192.0.2.10 (via Vlan1): !
[OK - 2214 bytes]
2214 bytes copied in 0.311 secs (7119 bytes/sec)
>>> write memory
Building configuration...
[OK]
IOS
lancer $S $P RELAIS_PARAM_CIBLE=running-config RELAIS_PARAM_ENREGISTRER=true
reussi
etapes_ok 5
envoye "write memory"
sortie_contient "merged"

cas "startup-config puis rechargement : pas d'enregistrement de la running"
equipement
scenario <<'IOS'
>>> copy tftp://192\.0\.2\.10/sw-acces\.cfg startup-config
Destination filename [startup-config]? 
@@
[OK - 2214 bytes]
[OK]
2214 bytes copied in 0.311 secs (7119 bytes/sec)
>>> reload
System configuration has been modified. Save? [yes/no]: 
@@
Proceed with reload? [confirm]
@invite
IOS
lancer $S $P RELAIS_PARAM_RECHARGER=true
reussi
etapes_ok 5
envoye "reload"
envoye "no"
pas_envoye "yes"
pas_envoye "write memory"

cas "TFTP injoignable"
equipement
scenario <<'IOS'
>>> copy tftp://.* startup-config
Destination filename [startup-config]? 
@@
Accessing tftp://192.0.2.10/sw-acces.cfg...
%Error opening tftp://192.0.2.10/sw-acces.cfg (Timed out)
IOS
lancer $S $P
echoue
etape_ko 4
derniere_ligne "Timed out"

cas "taille différente de la bibliothèque"
equipement
scenario <<'IOS'
>>> copy tftp://.* startup-config
Destination filename [startup-config]? 
@@
[OK - 1000 bytes]
[OK]
1000 bytes copied in 0.311 secs (3215 bytes/sec)
IOS
lancer $S $P
echoue
etape_ko 4
derniere_ligne "1000 bytes"

cas "rechargement refusé avec la running-config"
equipement
lancer $S $P RELAIS_PARAM_CIBLE=running-config RELAIS_PARAM_RECHARGER=true
echoue
etape_ko 1
[ ! -s "$FAUX_DIR/journal" ] || faute "commande envoyée malgré le refus"

cas "console : adresse lue sur l'équipement"
equipement
scenario <<'IOS'
>>> show ip interface brief
Interface              IP-Address      OK? Method Status                Protocol
Vlan1                  unassigned      YES NVRAM  administratively down down    
Vlan10                 198.51.100.20   YES NVRAM  up                    up      
GigabitEthernet1/0/1   unassigned      YES unset  up                    up      
>>> copy tftp://.* startup-config
Destination filename [startup-config]? 
@@
[OK - 2214 bytes]
[OK]
2214 bytes copied in 0.311 secs (7119 bytes/sec)
IOS
lancer $S $P RELAIS_CONNEXION=console:1
reussi
grep -q "IPVERS 198.51.100.20" "$FAUX_DIR/evenements" || faute "adresse de l'équipement non lue"

cas "console sans adresse IP"
equipement
scenario <<'IOS'
>>> show ip interface brief
Interface              IP-Address      OK? Method Status                Protocol
Vlan1                  unassigned      YES NVRAM  up                    up      
IOS
lancer $S $P RELAIS_CONNEXION=console:1
echoue
etape_ko 2
derniere_ligne "no active IP address"

cas "nom de fichier avec espace ou saut de ligne refusé"
lancer $S RELAIS_PARAM_CONFIG="sw.cfg
reload" RELAIS_PARAM_CONFIRMER=true
echoue
etape_ko 1
[ ! -s "$FAUX_DIR/journal" ] || faute "commande envoyée malgré le refus"

termine
