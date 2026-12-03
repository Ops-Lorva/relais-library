# Tests de cisco/scripts/iosxe/bundle-to-install.
. "$(dirname "$0")/outils.sh"
S=cisco/scripts/iosxe/bundle-to-install
P="RELAIS_PARAM_CONFIRMER=true RETOUR_PAUSE=0 RETOUR_ESSAIS=2"
BIN=cat9k_iosxe.17.09.04a.SPA.bin

version() {
	scenario <<IOS
>>> show version
Cisco IOS XE Software, Version 17.09.04a
Cisco IOS Software [Cupertino], Catalyst L3 Switch Software (CAT9K_IOSXE), Version 17.9.4a, RELEASE SOFTWARE (fc3)
System image file is "$1"

Switch Ports Model              SW Version        SW Image              Mode   
------ ----- -----              ----------        ----------            ----   
*    1 64    C9300-48P          17.09.04a         CAT9K_IOSXE           $2
IOS
}
flash() {
	scenario <<IOS
>>> dir flash:
Directory of flash:/

 1234  -rw-  1197000000  Jan 10 2026 10:00:00 +00:00  cat9k_iosxe.17.09.04a.SPA.bin

11353194496 bytes total ($1 bytes free)
>>> write memory
Building configuration...
[OK]
IOS
}
install_ok() {
	scenario <<'IOS'
>>> install add file flash:cat9k_iosxe\.17\.09\.04a\.SPA\.bin activate commit
install_add_activate_commit: START Fri Dec  3 10:00:00 UTC 2026
This operation may require a reload of the system. Do you want to proceed? [y/n]
@@
SUCCESS: install_add_activate_commit Fri Dec  3 10:25:00 UTC 2026
@invite
IOS
}

cas "conversion réussie"
version "flash:$BIN" BUNDLE
flash 6234124288
install_ok
version "flash:packages.conf" INSTALL
lancer $S $P
reussi
etapes_ok 6
envoye "write memory"
envoye "install add file flash:$BIN activate commit"
envoye "y"
avant "write memory" "install add file flash:$BIN activate commit"
pas_envoye_motif "^boot system"

cas "toujours en BUNDLE au retour"
version "flash:$BIN" BUNDLE
flash 6234124288
install_ok
version "flash:$BIN" BUNDLE
lancer $S $P
echoue
etape_ko 6
derniere_ligne "packages.conf"

cas "déjà en INSTALL"
version "flash:packages.conf" INSTALL
lancer $S $P
echoue
etape_ko 2
pas_envoye_motif "^install"

cas "place insuffisante"
version "flash:$BIN" BUNDLE
flash 500000000
lancer $S $P
echoue
etape_ko 3
pas_envoye_motif "^install"

cas "pas un Catalyst 9000"
scenario <<'IOS'
>>> show version
Cisco IOS XE Software, Version 16.03.08
Cisco IOS Software [Denali], Catalyst L3 Switch Software (CAT3K_CAA-UNIVERSALK9-M), Version 16.3.8, RELEASE SOFTWARE (fc1)
System image file is "flash:cat3k_caa-universalk9.16.03.08.SPA.bin"
IOS
lancer $S $P
echoue
etape_ko 2

termine
