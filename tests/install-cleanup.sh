# Tests de cisco/scripts/iosxe/install-cleanup.
. "$(dirname "$0")/outils.sh"
S=cisco/scripts/iosxe/install-cleanup

install() {
	scenario <<'IOS'
>>> show version
System image file is "flash:packages.conf"
>>> dir flash:
11353194496 bytes total (2234124288 bytes free)
>>> dir flash:
11353194496 bytes total (5234124288 bytes free)
>>> install remove inactive
install_remove: START Fri Dec  3 10:00:00 UTC 2026
install_remove: Removing IMG
Cleaning up unnecessary package files
  Scanning boot directory for packages ... done.
  Preparing packages list to delete ...
    cat9k-cc_srdriver.17.06.04.SPA.pkg
      File is in use, will not delete.
    cat9k-rpbase.17.03.05.SPA.pkg
The following files will be deleted:
[switch 1]:
/flash/cat9k-rpbase.17.03.05.SPA.pkg
/flash/cat9k_iosxe.17.03.05.SPA.bin

Do you want to remove the above files? [y/n]
@@
Deleting file flash:cat9k-rpbase.17.03.05.SPA.pkg ... done.
SUCCESS: install_remove Fri Dec  3 10:01:00 UTC 2026
IOS
}

cas "suppression confirmée"
install
lancer $S RELAIS_PARAM_CONFIRMER=true
reussi
etapes_ok 3
envoye "install remove inactive"
envoye "y"
pas_envoye "n"
sortie_contient "/flash/cat9k-rpbase.17.03.05.SPA.pkg"
derniere_ligne "5234124288"

cas "aperçu : réponse non"
install
lancer $S
reussi
envoye "n"
pas_envoye "y"
derniere_ligne "preview"

cas "rien à supprimer"
scenario <<'IOS'
>>> show version
System image file is "flash:packages.conf"
>>> install remove inactive
install_remove: START Fri Dec  3 10:00:00 UTC 2026
Cleaning up unnecessary package files
No path specified, will use booted path flash:packages.conf
  Scanning boot directory for packages ... done.
  Preparing packages list to delete ...
    done.
SUCCESS: install_remove Fri Dec  3 10:00:10 UTC 2026
IOS
lancer $S RELAIS_PARAM_CONFIRMER=true
reussi
derniere_ligne "nothing to delete"

cas "mode BUNDLE refusé"
scenario <<'IOS'
>>> show version
System image file is "flash:cat9k_iosxe.17.09.04a.SPA.bin"
IOS
lancer $S RELAIS_PARAM_CONFIRMER=true
echoue
etape_ko 2
pas_envoye "install remove inactive"

termine
