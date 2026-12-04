# Tests de cisco/scripts/iosxe/ios-upgrade-install : mise à jour IOS-XE
# assistée en mode INSTALL (mode client), garde-fous de la décision 7.
. "$(dirname "$0")/outils.sh"
S=cisco/scripts/iosxe/ios-upgrade-install
IMG=cat9k_iosxe.17.09.05.SPA.bin
VIEILLE=cat9k_iosxe.17.06.05.SPA.bin
MD5=9a8b7c6d5e4f30211203f4e5d6c7b8a9
P="RELAIS_PARAM_IMAGE=$IMG RELAIS_PARAM_IMAGE_MD5=$MD5 RELAIS_PARAM_IMAGE_TAILLE=1200000000 RELAIS_PARAM_DELAI_RETOUR=30 RETOUR_PAUSE=0 RETOUR_ESSAIS=2"
SANS_ID="RELAIS_ACCES_USER= RELAIS_ACCES_PASS= RELAIS_ACCES_ENABLE="

# version VERSION [MEMBRES] [IMAGE] : show version d'un 9300 (pile de
# MEMBRES), en INSTALL (IMAGE : packages.conf par défaut).
version() {
	scenario <<IOS
>>> show version
Cisco IOS XE Software, Version $1
Cisco IOS Software [Cupertino], Catalyst L3 Switch Software (CAT9K_IOSXE), Version 17.9.4a, RELEASE SOFTWARE (fc3)
BOOTLDR: System Bootstrap, Version 17.6.1r[FC2], RELEASE SOFTWARE (P)
sw-coeur uptime is 1 year, 3 weeks
System image file is "flash:${3:-packages.conf}"
Model Number                       : C9300-48P
System Serial Number               : FOC0000X0AA

Switch Ports Model              SW Version        SW Image              Mode
------ ----- -----              ----------        ----------            ----
*    1 64    C9300-48P          $1         CAT9K_IOSXE           INSTALL
IOS
	[ "${2:-1}" -le 1 ] ||
		echo "     2 64    C9300-48P          $1         CAT9K_IOSXE           INSTALL" | scenario
}

# config : redondance absente, running-config.
config() {
	scenario <<'IOS'
>>> show redundancy states
>>> show running-config
Building configuration...
!
hostname sw-coeur
!
end
IOS
}

# flash LIBRE : dir flash: avec LIBRE octets libres (une vieille image .bin
# inactive de 1 Go).
flash() {
	scenario <<IOS
>>> dir flash:
Directory of flash:/

 1233  -rw-  1000000000  Jan 10 2025 10:00:00 +00:00  $VIEILLE
 1235  -rw-        7853  Jan 10 2026 10:05:00 +00:00  packages.conf
 1236  -rw-   450000000  Jan 10 2026 10:05:00 +00:00  cat9k-rpbase.17.09.04a.SPA.pkg

11353194496 bytes total ($1 bytes free)
IOS
}

copie_ok() {
	scenario <<'IOS'
>>> copy http://192\.0\.2\.10:8069/cat9k_iosxe\.17\.09\.05\.SPA\.bin flash:cat9k_iosxe\.17\.09\.05\.SPA\.bin
Destination filename [cat9k_iosxe.17.09.05.SPA.bin]?
@@
1200000000 bytes copied in 412.312 secs (2910415 bytes/sec)
IOS
}

verify_ok() {
	scenario <<'IOS'
>>> verify /md5 flash:cat9k_iosxe\.17\.09\.05\.SPA\.bin 9a8b7c6d5e4f30211203f4e5d6c7b8a9
Verified (flash:cat9k_iosxe.17.09.05.SPA.bin) = 9a8b7c6d5e4f30211203f4e5d6c7b8a9
IOS
}

install_ok() {
	scenario <<'IOS'
>>> install add file flash:cat9k_iosxe\.17\.09\.05\.SPA\.bin activate commit
install_add_activate_commit: START Fri Dec  3 10:00:00 UTC 2026
This operation may require a reload of the system. Do you want to proceed? [y/n]
@@
SUCCESS: install_add_activate_commit Fri Dec  3 10:25:00 UTC 2026
@invite
IOS
}

complet() {
	version 17.09.04a
	config
	flash 6234124288
	copie_ok
	verify_ok
	install_ok
}

rien_change() {
	pas_envoye_motif "^(delete|copy|install|reload)"
}

cas "retour-ok : installation, retour et version vérifiée"
complet
version 17.09.05
lancer $S $P
reussi
etapes_ok 8
lignes_valides
envoye "install add file flash:$IMG activate commit"
avant "verify /md5 flash:$IMG $MD5" "install add file flash:$IMG activate commit"
grep -Eq '^TYPE running sw-coeur-[0-9]{8}-[0-9]{4}-before-upgrade-running\.cfg$' "$FAUX_DIR/evenements" ||
	faute "configuration non déposée comme running"
ligne equipement serie=FOC0000X0AA mode=install plateforme=cat9k_iosxe version=17.09.04a
ligne equipement serie=FOC0000X0AA version=17.09.05
pas_de_ligne alerte
derniere_ligne "17.09.05"

cas "pile-detectee : refus"
version 17.09.04a 2
config
flash 6234124288
lancer $S $P
echoue
etape_ko 2
derniere_ligne "stack"
rien_change

cas "double-superviseur : refus"
version 17.09.04a
scenario <<'IOS'
>>> show redundancy states
     peer state = 8  -STANDBY HOT
IOS
config
lancer $S $P
echoue
etape_ko 2
derniere_ligne "supervisor"
rien_change

cas "mode BUNDLE : refus (ios-upgrade)"
version 17.09.04a 1 cat9k_iosxe.17.09.04a.SPA.bin
config
lancer $S $P
echoue
etape_ko 2
derniere_ligne "ios-upgrade"
rien_change

cas "plateforme-inconnue-client : autre logiciel, refus"
complet
lancer $S RELAIS_PARAM_IMAGE=cat9k_lite_iosxe.17.09.05.SPA.bin RELAIS_PARAM_IMAGE_MD5=$MD5 RELAIS_PARAM_IMAGE_TAILLE=1000
echoue
etape_ko 2
derniere_ligne "platform"
rien_change

cas "modele-hors-liste : refus"
complet
lancer $S $P RELAIS_PARAM_MODELES=C9300-24P
echoue
etape_ko 2
derniere_ligne "C9300-48P"
rien_change

cas "rommon-trop-ancien : refus"
complet
lancer $S $P 'RELAIS_PARAM_ROMMON_MIN=17.9.1r'
echoue
etape_ko 2
derniere_ligne "ROMMON"
rien_change

cas "config-non-sauvegardee : refus avant toute action"
complet
lancer $S $P FAUX_DEPOSER_KO=1
echoue
etape_ko 3
rien_change

cas "place-insuffisante-sans-accord : refus, rien supprimé"
complet
lancer $S RELAIS_PARAM_IMAGE=$IMG RELAIS_PARAM_IMAGE_MD5=$MD5 RELAIS_PARAM_IMAGE_TAILLE=3500000000
echoue
etape_ko 4
derniere_ligne "liberer_flash"
rien_change

cas "place libérée avec accord : seule la vieille image .bin"
version 17.09.04a
config
flash 1500000000
scenario <<'IOS'
>>> delete /force flash:cat9k_iosxe\.17\.06\.05\.SPA\.bin
IOS
flash 2500000000
copie_ok
verify_ok
install_ok
version 17.09.05
lancer $S $P RELAIS_PARAM_LIBERER_FLASH=true
reussi
envoye "delete /force flash:$VIEILLE"
pas_envoye_motif "^delete .*(packages\.conf|\.pkg)"

cas "md5-faux : refus avant l'installation"
version 17.09.04a
config
flash 6234124288
copie_ok
scenario <<'IOS'
>>> verify /md5 flash:cat9k.*
%Error verifying flash:cat9k_iosxe.17.09.05.SPA.bin
Computed signature  = 0f0e0d0c0b0a09080706050403020100
IOS
lancer $S $P
echoue
etape_ko 5
pas_envoye_motif "^install"

cas "installation refusée : échec, pas d'attente"
version 17.09.04a
config
flash 6234124288
copie_ok
verify_ok
scenario <<'IOS'
>>> install add file .*
FAILED: install_add_activate_commit : Super package already added
IOS
lancer $S $P
echoue
etape_ko 6
pas_de_ligne alerte

cas "non-revenu : @alerte puis échec"
complet
lancer $S $P FAUX_CONNECT_KO_APRES=1
echoue
etape_ko 7
ligne alerte niveau=critique
derniere_ligne "not back"

cas "retour sur l'ancienne version : échec, sans alerte"
complet
version 17.09.04a
lancer $S $P
echoue
etape_ko 8
derniere_ligne "17.09.04a"
pas_de_ligne alerte

cas "sans identifiant en SSH : échec net"
lancer $S $P $SANS_ID
echoue
derniere_ligne "SSH needs one"
rien_change

termine
