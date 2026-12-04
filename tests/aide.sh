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

cas "déposer typé : running, startup, autre"
essai 'printf "hostname sw\n" >r.cfg && relais_deposer --type running r.cfg sw-running.cfg && relais_deposer --type startup r.cfg && relais_deposer --type autre r.cfg x.txt'
reussi
depose "sw-running.cfg"
depose_type running "sw-running.cfg"
depose_type startup "r.cfg"
depose_type autre "x.txt"

cas "déposer typé : type inconnu ou absent, usage"
essai 'printf x >r.cfg; relais_deposer --type config r.cfg'
code_attendu 2
essai 'printf x >r.cfg; relais_deposer --type'
code_attendu 2
essai 'printf x >r.cfg; relais_deposer --type running'
code_attendu 2
essai 'printf x >r.cfg; relais_deposer --type running r.cfg a b'
code_attendu 2
! grep -q '^DEPOSER' "$FAUX_DIR/evenements" || faute "déposé malgré l'usage"

cas "déposer sans type : pas de configuration"
essai 'printf x >r.md && relais_deposer r.md'
reussi
! grep -q '^TYPE' "$FAUX_DIR/evenements" || faute "type noté sans --type"

if [ "$MODE_AIDE" = factice ]; then
	cas "faux : dépôt refusé (FAUX_DEPOSER_KO)"
	essai 'printf x >r.cfg; relais_deposer --type running r.cfg' FAUX_DEPOSER_KO=1
	code_attendu 1
	! grep -q '^DEPOSER' "$FAUX_DIR/evenements" || faute "déposé malgré le refus"

	cas "faux : connexion perdue après N ouvertures (FAUX_CONNECT_KO_APRES)"
	essai 'relais_connect acces && relais_fin && relais_connect acces' FAUX_CONNECT_KO_APRES=1
	code_attendu 1
	derniere_ligne "connexion à l'équipement impossible"
fi

cas "lignes structurées : bien formées, lues comme l'agent"
cat >"$FAUX_DIR/sortie" <<'L'
texte ordinaire
@equipement serie=FOC1234X567 nom=sw-accueil modele=WS-C2960X-24PS-L version=15.2(7)E9 mode=bundle
@interface nom=Gi1/0/1 etat=up mode=acces vlan=10 poe=oui description="Bureau 12, prise \"B\""
@stockage fs=flash: total=122185728 libre=61437952
@fichier fs=flash: nom=c2960x-universalk9-mz.152-7.E9.bin taille=26476544 etat=en_service
@alerte niveau=critique message="équipement non revenu après 20 min"
@vlan id=10 nom=
@etape 1 ok
@ 10:00
L
lignes_valides
ligne equipement serie=FOC1234X567 mode=bundle 'version=15.2(7)E9'
ligne interface nom=Gi1/0/1 'description=Bureau 12, prise "B"'
ligne stockage fs=flash: libre=61437952
ligne fichier etat=en_service taille=26476544
ligne alerte niveau=critique
ligne vlan id=10 nom=
[ "$(lignes_de equipement | wc -l)" -eq 1 ] || faute "une ligne equipement attendue"
[ "$(lignes_de etape | wc -l)" -eq 0 ] || faute "@etape lue comme une ligne structurée"

cas "lignes structurées : mal formées, comptées"
for l in '@equipement serie="FOC' '@equipement serie=a serie=b' '@equipement mode=autre' \
	'@fichier taille=12k' '@fichier etat=supprime' '@vlan id=4095' '@vlan id=0' '@stockage libre=-1' \
	'@interface description="a\nb"' '@interface Nom=x' '@interface nom' '@interface nom=a"b'; do
	printf '%s\n' "$l" >"$FAUX_DIR/sortie"
	[ "$(lignes_ko)" -eq 1 ] || faute "acceptée : $l"
done
printf '@interface description=%s\n' "$(printf '%01025d' 0)" >"$FAUX_DIR/sortie"
[ "$(lignes_ko)" -eq 1 ] || faute "valeur de plus de 1 Kio acceptée"
printf '@interface' >"$FAUX_DIR/sortie"
i=0
while [ "$i" -lt 33 ]; do printf ' k%d=v' "$i" >>"$FAUX_DIR/sortie"; i=$((i + 1)); done
echo >>"$FAUX_DIR/sortie"
[ "$(lignes_ko)" -eq 1 ] || faute "33 champs acceptés"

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
