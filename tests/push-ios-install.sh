# Tests de cisco/scripts/iosxe/push-ios-install.
. "$(dirname "$0")/outils.sh"
S=cisco/scripts/iosxe/push-ios-install
IMG=cat9k_iosxe.17.09.05.SPA.bin
MD5=9a8b7c6d5e4f30211203f4e5d6c7b8a9
P="RELAIS_PARAM_IMAGE=$IMG RELAIS_PARAM_IMAGE_MD5=$MD5 RELAIS_PARAM_IMAGE_TAILLE=1200000000 RELAIS_PARAM_CONFIRMER=true RETOUR_PAUSE=0 RETOUR_ESSAIS=2"

# version VERSION1 VERSION2 [MODE] : show version d'une pile de deux 9300.
version() {
	scenario <<IOS
>>> show version
Cisco IOS XE Software, Version $1
Cisco IOS Software [Cupertino], Catalyst L3 Switch Software (CAT9K_IOSXE), Version 17.9.4a, RELEASE SOFTWARE (fc3)
System image file is "flash:${4:-packages.conf}"

Switch Ports Model              SW Version        SW Image              Mode   
------ ----- -----              ----------        ----------            ----   
*    1 64    C9300-48P          $1         CAT9K_IOSXE           ${3:-INSTALL}
     2 64    C9300-48P          $2         CAT9K_IOSXE           ${3:-INSTALL}
IOS
}

commun() {
	scenario <<'IOS'
>>> dir flash:
Directory of flash:/

 1234  -rw-  1197000000  Jan 10 2026 10:00:00 +00:00  cat9k_iosxe.17.09.04a.SPA.bin
 1235  -rw-        7853  Jan 10 2026 10:05:00 +00:00  packages.conf

11353194496 bytes total (6234124288 bytes free)
>>> show running-config \| include \^hostname
hostname sw-pile
>>> copy running-config tftp://.*
Address or name of remote host [192.0.2.10]? 
@@
Destination filename [x.cfg]? 
@@
!!
9150 bytes copied in 0.420 secs (21785 bytes/sec)
>>> copy http://192\.0\.2\.10:8069/cat9k_iosxe\.17\.09\.05\.SPA\.bin flash:cat9k_iosxe\.17\.09\.05\.SPA\.bin
Destination filename [cat9k_iosxe.17.09.05.SPA.bin]? 
@@
Accessing http://192.0.2.10:8069/cat9k_iosxe.17.09.05.SPA.bin...
Loading http://192.0.2.10:8069/cat9k_iosxe.17.09.05.SPA.bin !!!!!!!!!!!!!!!
1200000000 bytes copied in 412.312 secs (2910415 bytes/sec)
IOS
}

verify_ok() {
	scenario <<'IOS'
>>> verify /md5 flash:cat9k_iosxe\.17\.09\.05\.SPA\.bin 9a8b7c6d5e4f30211203f4e5d6c7b8a9
.......Done!
Verified (flash:cat9k_iosxe.17.09.05.SPA.bin) = 9a8b7c6d5e4f30211203f4e5d6c7b8a9
IOS
}

install_ok() {
	scenario <<'IOS'
>>> install add file flash:cat9k_iosxe\.17\.09\.05\.SPA\.bin activate commit
install_add_activate_commit: START Fri Dec  3 10:00:00 UTC 2026
install_add_activate_commit: Adding PACKAGE
install_add_activate_commit: Checking whether new add is allowed ....

This operation may require a reload of the system. Do you want to proceed? [y/n]
@@
--- Starting Activate ---
Performing Activate on all members
--- Starting Commit ---
Performing Commit on all members
SUCCESS: install_add_activate_commit Fri Dec  3 10:25:00 UTC 2026
@invite
IOS
}

cas "pile de deux : mise à jour et versions contrôlées"
version 17.09.04a 17.09.04a
commun
verify_ok
install_ok
version 17.09.05 17.09.05
lancer $S $P
reussi
etapes_ok 8
envoye "install add file flash:$IMG activate commit"
envoye "y"
avant "verify /md5 flash:$IMG $MD5" "install add file flash:$IMG activate commit"
[ "$(grep -c CONNECT "$FAUX_DIR/evenements")" -ge 2 ] || faute "pas de reconnexion après le redémarrage"
derniere_ligne "2 membre(s) en 17.09.05"

cas "un membre resté en arrière"
version 17.09.04a 17.09.04a
commun
verify_ok
install_ok
version 17.09.05 17.09.04a
lancer $S $P
echoue
etape_ko 8
derniere_ligne "membre 2"

cas "mode BUNDLE refusé"
version 17.09.04a 17.09.04a BUNDLE cat9k_iosxe.17.09.04a.SPA.bin
lancer $S $P
echoue
etape_ko 2
pas_envoye_motif "^copy "
derniere_ligne "bundle-vers-install"

cas "image d'une autre plateforme"
version 17.09.04a 17.09.04a
lancer $S RELAIS_PARAM_IMAGE=cat9k_lite_iosxe.17.09.05.SPA.bin RELAIS_PARAM_IMAGE_MD5=$MD5 RELAIS_PARAM_IMAGE_TAILLE=1000 RELAIS_PARAM_CONFIRMER=true
echoue
etape_ko 2
derniere_ligne "cat9k_lite_iosxe"

cas "place insuffisante"
version 17.09.04a 17.09.04a
commun
lancer $S RELAIS_PARAM_IMAGE=$IMG RELAIS_PARAM_IMAGE_MD5=$MD5 RELAIS_PARAM_IMAGE_TAILLE=4000000000 RELAIS_PARAM_CONFIRMER=true
echoue
etape_ko 3
pas_envoye_motif "^copy http"

cas "MD5 faux : pas d'install"
version 17.09.04a 17.09.04a
commun
scenario <<'IOS'
>>> verify /md5 .*
.......Done!
%Error verifying flash:cat9k_iosxe.17.09.05.SPA.bin
Computed signature  = 00000000000000000000000000000000
Submitted signature = 9a8b7c6d5e4f30211203f4e5d6c7b8a9
IOS
lancer $S $P
echoue
etape_ko 5
pas_envoye_motif "^install "

cas "install refusé"
version 17.09.04a 17.09.04a
commun
verify_ok
scenario <<'IOS'
>>> install add file .*
install_add_activate_commit: START Fri Dec  3 10:00:00 UTC 2026
FAILED: install_add_activate_commit : Super package already added. Add operation not allowed.
IOS
lancer $S $P
echoue
etape_ko 6
derniere_ligne "already added"

cas "sans confirmation"
lancer $S RELAIS_PARAM_IMAGE=$IMG RELAIS_PARAM_IMAGE_MD5=$MD5 RELAIS_PARAM_IMAGE_TAILLE=1000
echoue
etape_ko 1
[ ! -s "$FAUX_DIR/journal" ] || faute "envoi malgré le refus"

termine
