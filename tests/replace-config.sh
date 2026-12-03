# Tests de cisco/scripts/ios/replace-config.
. "$(dirname "$0")/outils.sh"
S=cisco/scripts/ios/replace-config
P="RELAIS_PARAM_CONFIG=sw-complet.cfg RELAIS_PARAM_CONFIRMER=true"

commun() {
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
IOS
}

cas "remplacement confirmé, archive créée"
commun
scenario <<'IOS'
>>> show running-config \| include \^archive\|\^ path 
>>> configure replace tftp://192\.0\.2\.10/sw-complet\.cfg force time 5
Total number of passes: 1
Rollback Done

>>> write memory
Building configuration...
[OK]
IOS
lancer $S $P RELAIS_PARAM_ENREGISTRER=true
reussi
etapes_ok 5
envoye "archive"
envoye "path flash:relais-archive"
envoye "configure replace tftp://192.0.2.10/sw-complet.cfg force time 5"
envoye "configure confirm"
avant "configure replace tftp://192.0.2.10/sw-complet.cfg force time 5" "configure confirm"
envoye "write memory"

cas "archive déjà configurée : laissée telle quelle"
commun
scenario <<'IOS'
>>> show running-config \| include \^archive\|\^ path 
archive
 path flash:archive-
>>> configure replace .*
Total number of passes: 1
Rollback Done
IOS
lancer $S $P RELAIS_PARAM_DELAI=10
reussi
pas_envoye "path flash:relais-archive"
envoye "configure replace tftp://192.0.2.10/sw-complet.cfg force time 10"
pas_envoye "write memory"

cas "remplacement abandonné : pas de confirmation"
commun
scenario <<'IOS'
>>> configure replace .*
%Error opening tftp://192.0.2.10/sw-complet.cfg (Timed out)
Rollback aborted after 0 passes
IOS
lancer $S $P
echoue
etape_ko 4
pas_envoye "configure confirm"

cas "refus sans confirmation"
lancer $S RELAIS_PARAM_CONFIG=sw-complet.cfg
echoue
[ ! -s "$FAUX_DIR/journal" ] || faute "commande envoyée malgré le refus"

termine
