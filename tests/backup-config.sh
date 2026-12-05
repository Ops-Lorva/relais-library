# Tests de cisco/scripts/ios/backup-config.
. "$(dirname "$0")/outils.sh"
S=cisco/scripts/ios/backup-config

cas "running et startup vers le boîtier"
scenario <<'IOS'
>>> show running-config \| include \^hostname
hostname sw-test
>>> copy (running|startup)-config tftp://.*
Address or name of remote host [192.0.2.10]? 
@@
Destination filename [x.cfg]? 
@@
!!
3150 bytes copied in 0.420 secs (7500 bytes/sec)
IOS
lancer $S
reussi
etapes_ok 3
envoye_motif "^copy running-config tftp://192\.0\.2\.10/sw-test-[0-9]{8}-[0-9]{4}-running\.cfg$"
envoye_motif "^copy startup-config tftp://192\.0\.2\.10/sw-test-[0-9]{8}-[0-9]{4}-startup\.cfg$"

cas "startup absente : signalée sans échec"
scenario <<'IOS'
>>> show running-config \| include \^hostname
hostname sw-test
>>> copy running-config tftp://.*
Address or name of remote host [192.0.2.10]? 
@@
Destination filename [x.cfg]? 
@@
!!
3150 bytes copied in 0.420 secs (7500 bytes/sec)
>>> copy startup-config tftp://.*
%Error opening nvram:/startup-config (No such file or directory)
IOS
lancer $S
reussi
sortie_contient "no startup-config"

cas "boîtier injoignable"
scenario <<'IOS'
>>> copy running-config tftp://.*
Address or name of remote host [192.0.2.10]? 
@@
Destination filename [x.cfg]? 
@@
%Error opening tftp://192.0.2.10/x.cfg (Timed out)
IOS
lancer $S
echoue
etape_ko 2
derniere_ligne "Timed out"

cas "adresse du boîtier donnée : la fenêtre TFTP reçoit quand même l'adresse de l'équipement (SSH)"
scenario <<'IOS'
>>> show running-config \| include \^hostname
hostname sw-test
>>> copy (running|startup)-config tftp://.*
!!
3150 bytes copied in 0.420 secs (7500 bytes/sec)
IOS
lancer $S RELAIS_PARAM_IP_BOITIER=192.0.2.99
reussi
grep -q "IPVERS 198.51.100.2" "$FAUX_DIR/evenements" || faute "fenêtre TFTP sans l'adresse de l'équipement"
envoye_motif "^copy running-config tftp://192\.0\.2\.99/"

cas "console, adresse donnée : chaque adresse active de l'équipement est annoncée"
scenario <<'IOS'
>>> show ip interface brief
Interface              IP-Address      OK? Method Status                Protocol
Vlan1                  unassigned      YES unset  administratively down down
Vlan10                 192.168.10.2    YES NVRAM  up                    up
Vlan20                 192.168.20.2    YES NVRAM  up                    up
>>> show running-config \| include \^hostname
hostname sw-test
>>> copy (running|startup)-config tftp://.*
!!
3150 bytes copied in 0.420 secs (7500 bytes/sec)
IOS
lancer $S RELAIS_CONNEXION=console:console1 RELAIS_PARAM_IP_BOITIER=192.0.2.99
reussi
grep -q "IPVERS 192.168.10.2" "$FAUX_DIR/evenements" || faute "Vlan10 non annoncée"
grep -q "IPVERS 192.168.20.2" "$FAUX_DIR/evenements" || faute "Vlan20 non annoncée"
envoye_motif "^copy running-config tftp://192\.0\.2\.99/"

cas "nom d'hôte hors format : nom de fichier neutre"
scenario <<'IOS'
>>> show running-config \| include \^hostname
hostname ../../etc;x
>>> copy (running|startup)-config tftp://.*
!!
3150 bytes copied in 0.420 secs (7500 bytes/sec)
IOS
lancer $S
reussi
envoye_motif "^copy running-config tftp://192\.0\.2\.10/etcx-[0-9]{8}-[0-9]{4}-running\.cfg$"

termine
