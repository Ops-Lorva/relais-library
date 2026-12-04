# Tests de la bibliothèque d'aide utilisée par les autres tests : le
# contrat de docs/scripts.md (Relais), fonctions, arguments et codes de
# retour (0 succès, 1 échec attendu, 2 usage, 3 jeton refusé ou exécution
# finie). Avec RELAIS_AIDE=reelle, ce sont ceux de la vraie relais.sh.
. "$(dirname "$0")/outils.sh"

cas "fonctions du contrat, et seulement elles"
attendu="relais_attendre_invite relais_break relais_connect relais_console_login relais_deposer relais_envoyer relais_envoyer_secret relais_fin relais_ip_vers"
vues=$(grep -oE '^relais_[a-z_]+\(\)' "$RELAIS_AIDE" | tr -d '()' | sort | tr '\n' ' ')
[ "$vues" = "$attendu " ] || faute "fonctions : $vues"

cas "chaque fonction appelée par un script existe"
for f in $(cat "$RACINE"/*/scripts/*/*/run.sh "$RACINE"/network/scripts/*/run.sh |
	grep -oE '\brelais_[a-z_]+' | sort -u); do
	case " $attendu " in *" $f "*) ;; *) faute "$f appelée, absente du contrat" ;; esac
done

if [ -f "$RELAIS_DEPOT/deploy/aide/relais.sh" ]; then
	cas "mêmes fonctions que la vraie relais.sh"
	reelles=$(grep -oE '^relais_[a-z_]+\(\)' "$RELAIS_DEPOT/deploy/aide/relais.sh" | tr -d '()' | sort | tr '\n' ' ')
	[ "$reelles" = "$attendu " ] || faute "relais.sh : $reelles"
else
	echo "saut  vraie relais.sh absente ($RELAIS_DEPOT)"
fi

cas "envoyer sans session : échec"
essai 'relais_envoyer "show clock"'
code_attendu 1
derniere_ligne "relais_connect"

cas "SSH sans identifiant : refusé"
essai 'relais_connect'
code_attendu 1
derniere_ligne "identifiant requis"

cas "identifiant mal écrit ou en trop : usage"
essai 'relais_connect "pas bon"'
code_attendu 2
essai 'relais_connect acces autre'
code_attendu 2

cas "identifiant absent de l'environnement : refusé"
essai 'relais_connect inconnu'
code_attendu 1

cas "identifiant refusé par l'équipement"
essai 'relais_connect acces' FAUX_LOGIN_KO=1
code_attendu 1
derniere_ligne "identifiant refusé par l'équipement"

cas "session déjà ouverte"
essai 'relais_connect acces && relais_connect acces'
code_attendu 1

cas "commande, écho et invite"
scenario <<'IOS'
>>> show clock
*10:00:00.000 UTC Mon Dec 1 2026
IOS
essai 'relais_connect acces && relais_envoyer "show clock" && relais_attendre_invite'
reussi
[ "$(sed -n 1p "$FAUX_DIR/sortie")" = "show clock" ] || faute "écho absent : $(sed -n 1p "$FAUX_DIR/sortie")"
sortie_contient "10:00:00"
derniere_ligne "Switch#"
envoye "show clock"

cas "envoyer : une ligne, un argument"
essai 'relais_connect acces; relais_envoyer'
code_attendu 2
essai 'relais_connect acces; relais_envoyer a b'
code_attendu 2
essai 'relais_connect acces; relais_envoyer "$(printf "a\nb")"'
code_attendu 2

cas "secret : envoyé, jamais montré, écho masqué"
essai 'relais_connect acces && relais_envoyer_secret "username x secret $RELAIS_ACCES_PASS" && relais_attendre_invite'
reussi
envoye "username x secret secret-42"
sortie_sans "secret-42"
sortie_contient "●●●●"
if [ "$MODE_AIDE" = reelle ]; then
	grep -qx "aide envoyer-secret" "$FAUX_DIR/arguments" || faute "envoyer-secret non appelé sans argument"
	! grep -q "secret-42" "$FAUX_DIR/arguments" || faute "secret en argument de relais-agent"
fi

cas "secret : exactement un argument"
essai 'relais_connect acces; relais_envoyer_secret'
code_attendu 2
essai 'relais_connect acces; relais_envoyer_secret a b'
code_attendu 2

cas "attendre l'invite : délai dépassé"
essai 'relais_connect acces && relais_attendre_invite "[>#] *\$" 1'
code_attendu 1

cas "attendre l'invite : motif d'un autre prompt, délai dépassé"
essai 'relais_connect acces && relais_envoyer "show clock" && relais_attendre_invite "rommon [0-9]+ >" 1'
code_attendu 1

cas "attendre l'invite : motif ou délai invalides"
essai 'relais_connect acces; relais_attendre_invite "("'
code_attendu 2
essai 'relais_connect acces; relais_attendre_invite "#" 0'
code_attendu 2
essai 'relais_connect acces; relais_attendre_invite "#" abc'
code_attendu 2
essai 'relais_connect acces; relais_attendre_invite "#" 5 x'
code_attendu 2

cas "break et console_login : console seulement"
essai 'relais_connect acces; relais_break'
code_attendu 1
essai 'relais_connect acces; relais_console_login'
code_attendu 1
essai 'relais_connect && relais_break && relais_console_login' RELAIS_CONNEXION=console:console1
reussi
grep -q '^LOGIN acces$' "$FAUX_DIR/evenements" || faute "console_login sans l'identifiant acces par défaut"
essai 'relais_connect; relais_break x' RELAIS_CONNEXION=console:console1
code_attendu 2

cas "ip_vers : une adresse"
essai 'relais_ip_vers 198.51.100.2'
reussi
sortie_contient "192.0.2.10"
essai 'relais_ip_vers'
code_attendu 2

cas "déposer : fichier du dossier de l'exécution, nom facultatif"
essai 'printf "rapport\n" >r.md && relais_deposer r.md "Rapport final.md" && relais_deposer r.md'
reussi
depose "Rapport final.md"
depose "r.md"
[ "$(cat "$FAUX_DIR/depots/r.md")" = rapport ] || faute "contenu déposé"

cas "déposer : absent, nom invalide, arguments"
essai 'relais_deposer absent.txt'
code_attendu 1
essai 'printf x >r.md; relais_deposer r.md ../r.md'
code_attendu 2
essai 'printf x >r.md; relais_deposer r.md .cache'
code_attendu 2
essai 'relais_deposer'
code_attendu 2
essai 'printf x >r.md; relais_deposer r.md a b'
code_attendu 2

cas "fin : la session est fermée"
essai 'relais_connect acces && relais_fin && relais_envoyer "show clock"'
code_attendu 1
essai 'relais_fin x'
code_attendu 2

cas "hors d'une exécution : jeton refusé"
essai 'relais_connect acces' RELAIS_JETON=
code_attendu 3
essai 'printf x >r.md; relais_deposer r.md' RELAIS_SOCKET=
code_attendu 3

termine
