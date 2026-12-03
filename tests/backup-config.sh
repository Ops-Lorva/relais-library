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
sortie_contient "pas de startup-config"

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

termine
