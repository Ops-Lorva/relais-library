# Tests de cisco/scripts/ios/storage-inventory.
. "$(dirname "$0")/outils.sh"
S=cisco/scripts/ios/storage-inventory
E8=c2960x-universalk9-mz.152-7.E8.bin
E9=c2960x-universalk9-mz.152-7.E9.bin
E10=c2960x-universalk9-mz.152-4.E10.bin

# bundle : 2960-X en BUNDLE, E9 en service, E8 en second dans boot system,
# E10 inactive, un dossier d'image extrait.
bundle() {
	scenario <<'IOS'
>>> show version
Cisco IOS Software, C2960X Software (C2960X-UNIVERSALK9-M), Version 15.2(7)E9, RELEASE SOFTWARE (fc3)
sw-accueil uptime is 2 days, 1 hour, 4 minutes
System image file is "flash:/c2960x-universalk9-mz.152-7.E9.bin"
Model number                    : WS-C2960X-24PS-L
System serial number            : FOC1234X567
>>> show running-config \| include \^boot system
boot system flash:c2960x-universalk9-mz.152-7.E9.bin;flash:/c2960x-universalk9-mz.152-7.E8.bin
>>> show boot
BOOT path-list      : flash:c2960x-universalk9-mz.152-7.E9.bin;flash:/c2960x-universalk9-mz.152-7.E8.bin
Config file         : flash:/config.text
>>> dir flash:
Directory of flash:/

    2  -rwx        1048   Mar 1 1993 00:01:23 +00:00  multiple-fs
    3  -rwx    26672128   Mar 1 1993 00:12:40 +00:00  c2960x-universalk9-mz.152-7.E8.bin
    4  -rwx    26843648   Mar 1 1993 01:12:40 +00:00  c2960x-universalk9-mz.152-7.E9.bin
    5  -rwx    25210368   Mar 1 1993 00:02:11 +00:00  c2960x-universalk9-mz.152-4.E10.bin
    6  drwx         512   Mar 1 1993 00:05:00 +00:00  c2960x-universalk9-mz.152-2.E6
    7  -rwx        3150   Mar 1 1993 00:20:11 +00:00  config.text
    8  -rwx         736   Mar 1 1993 00:20:11 +00:00  vlan.dat

122185728 bytes total (18145664 bytes free)
IOS
}

# apres_suppression : dir flash: une fois E10 supprimée.
apres_suppression() {
	scenario <<'IOS'
>>> dir flash:
Directory of flash:/

    2  -rwx        1048   Mar 1 1993 00:01:23 +00:00  multiple-fs
    3  -rwx    26672128   Mar 1 1993 00:12:40 +00:00  c2960x-universalk9-mz.152-7.E8.bin
    4  -rwx    26843648   Mar 1 1993 01:12:40 +00:00  c2960x-universalk9-mz.152-7.E9.bin
    6  drwx         512   Mar 1 1993 00:05:00 +00:00  c2960x-universalk9-mz.152-2.E6
    7  -rwx        3150   Mar 1 1993 00:20:11 +00:00  config.text
    8  -rwx         736   Mar 1 1993 00:20:11 +00:00  vlan.dat

122185728 bytes total (43356032 bytes free)
IOS
}

cas "lecture : place libre et fichiers, en service ou inactifs"
bundle
lancer $S
reussi
etapes_ok 4
lignes_valides
ligne equipement serie=FOC1234X567 nom=sw-accueil plateforme=c2960x mode=bundle
ligne stockage fs=flash: total=122185728 libre=18145664
ligne fichier fs=flash: nom=$E9 taille=26843648 etat=en_service
ligne fichier fs=flash: nom=$E8 taille=26672128 etat=en_service
ligne fichier fs=flash: nom=$E10 taille=25210368 etat=inactif
ligne fichier fs=flash: nom=config.text etat=autre
ligne fichier fs=flash: nom=vlan.dat etat=autre
ligne fichier fs=flash: nom=multiple-fs etat=autre
ligne fichier fs=flash: nom=c2960x-universalk9-mz.152-2.E6 etat=autre
[ "$(lignes_de fichier | wc -l)" -eq 7 ] || faute "7 fichiers attendus"
[ "$(lignes_de stockage | wc -l)" -eq 1 ] || faute "une ligne stockage attendue"
pas_envoye_motif "^delete"
! grep -q '^DEPOSER' "$FAUX_DIR/evenements" || faute "dépôt inattendu"

cas "suppression demandée d'un fichier inactif : supprimé, place relue"
bundle
scenario <<'IOS'
>>> delete /force flash:c2960x-universalk9-mz\.152-4\.E10\.bin
IOS
apres_suppression
lancer $S "RELAIS_PARAM_SUPPRIMER=flash:$E10"
reussi
etapes_ok 4
envoye "delete /force flash:$E10"
[ "$(tail -n1 "$FAUX_DIR/journal")" = "dir flash:" ] || faute "flash non relue après la suppression"
lignes_valides
ligne stockage fs=flash: libre=43356032
[ -z "$(lignes_de fichier | grep -F "$E10")" ] || faute "E10 encore annoncée"
[ "$(lignes_de stockage | wc -l)" -eq 1 ] || faute "une ligne stockage attendue (après suppression)"

for f in "$E9" "$E8"; do
	cas "suppression refusée, rien supprimé : $f en service (en second dans boot system pour E8)"
	bundle
	lancer $S "RELAIS_PARAM_SUPPRIMER=flash:$E10 flash:$f"
	echoue
	etape_ko 4
	pas_envoye_motif "^delete"
	derniere_ligne "not inactive"
done

for f in flash:absent.bin flash:c2960x-universalk9-mz.152-2.E6 flash:config.text flash:vlan.dat; do
	cas "suppression refusée : $f (absent, dossier ou autre fichier)"
	bundle
	lancer $S "RELAIS_PARAM_SUPPRIMER=$f"
	echoue
	pas_envoye_motif "^delete"
done

cas "suppression refusée : autre système de fichiers"
bundle
lancer $S "RELAIS_PARAM_SUPPRIMER=usbflash0:$E10"
echoue
pas_envoye_motif "^delete"

for v in "flash:a.bin;reload" "flash:../a.bin" "flash:/a.bin" "flash:a.bin|x" "a.bin" "flash:a.bin  flash:b.bin" "flash:a?.bin"; do
	cas "supprimer mal formé, refusé avant toute connexion : $v"
	lancer $S "RELAIS_PARAM_SUPPRIMER=$v"
	echoue
	! grep -q '^CONNECT' "$FAUX_DIR/evenements" || faute "connexion malgré « $v »"
done

cas "mode INSTALL : packages.conf en service, paquets laissés à install-cleanup"
scenario <<'IOS'
>>> show version
Cisco IOS XE Software, Version 17.09.04a
Cisco IOS Software [Cupertino], Catalyst L3 Switch Software (CAT9K_IOSXE), Version 17.9.4a, RELEASE SOFTWARE (fc3)
System image file is "flash:packages.conf"
Model Number                       : C9300-48P
System Serial Number               : FOC0000X0AA
>>> dir flash:
Directory of flash:/

 1234  -rw-  1197000000  Jan 10 2026 10:00:00 +00:00  cat9k_iosxe.17.09.04a.SPA.bin
 1235  -rw-        7853  Jan 10 2026 10:05:00 +00:00  packages.conf
 1236  -rw-   450000000  Jan 10 2026 10:05:00 +00:00  cat9k-rpbase.17.09.04a.SPA.pkg

11353194496 bytes total (6234124288 bytes free)
IOS
lancer $S
reussi
lignes_valides
ligne equipement mode=install plateforme=cat9k_iosxe
ligne fichier nom=packages.conf etat=en_service
ligne fichier nom=cat9k-rpbase.17.09.04a.SPA.pkg etat=autre
ligne fichier nom=cat9k_iosxe.17.09.04a.SPA.bin etat=inactif
ligne stockage fs=flash: total=11353194496 libre=6234124288

cas "relecture du hub : sans identifiant, console sans login"
bundle
lancer $S RELAIS_CONNEXION=console:console1 RELAIS_ACCES_USER= RELAIS_ACCES_PASS= RELAIS_ACCES_ENABLE=
reussi
ligne fichier nom=$E10 etat=inactif
! grep -q '^LOGIN' "$FAUX_DIR/evenements" || faute "authentification sans identifiant"

cas "relecture du hub : login demandé, échec net"
scenario <<'IOS'
>>>
@invite Username:
IOS
lancer $S RELAIS_CONNEXION=console:console1 RELAIS_ACCES_USER= RELAIS_ACCES_PASS= RELAIS_ACCES_ENABLE=
echoue
etape_ko 1
derniere_ligne "asks for a login"
[ "$(wc -l <"$FAUX_DIR/journal")" -eq 1 ] || faute "plus d'une ligne envoyée"

cas "place illisible : échec"
scenario <<'IOS'
>>> show version
System image file is "flash:c2960x-universalk9-mz.152-7.E9.bin"
>>> dir flash:
%Error opening flash:/ (No such device)
IOS
lancer $S
echoue
derniere_ligne "unreadable"
pas_de_ligne stockage

cas "connexion impossible"
lancer $S FAUX_CONNECT_KO=1
echoue
etape_ko 1

termine
