# Fonctions communes aux tests : chargées par chaque tests/<slug>.sh.
# Chaque cas tourne dans un dossier temporaire neuf (jamais effacé par les
# tests) ; run.sh y lit la bibliothèque d'aide factice et un scénario de
# sorties IOS enregistrées.

RACINE=$(cd "$(dirname "$0")/.." && pwd)
ECHECS=0
CAS=
FAUTE=

# cas NOM : commence un cas de test.
cas() {
	fin_cas
	CAS=$1
	FAUTE=
	FAUX_DIR=$(mktemp -d "${TMPDIR:-/tmp}/relais-test.XXXXXX")
	: >"$FAUX_DIR/journal"
	: >"$FAUX_DIR/evenements"
	: >"$FAUX_DIR/scenario"
	export FAUX_DIR
	export RELAIS_AIDE="$RACINE/tests/aide-factice.sh"
	export RELAIS_CONNEXION=ssh:198.51.100.2
	export RELAIS_ACCES_USER=admin RELAIS_ACCES_PASS=secret RELAIS_ACCES_ENABLE=enable
}

# fin_cas : affiche le résultat du cas en cours.
fin_cas() {
	[ -n "$CAS" ] || return 0
	if [ -n "$FAUTE" ]; then
		echo "ÉCHEC $CAS : $FAUTE"
		echo "  --- sortie ---"
		sed 's/^/  | /' "$FAUX_DIR/sortie" 2>/dev/null || true
		echo "  --- envoyé ---"
		sed 's/^/  > /' "$FAUX_DIR/journal"
		ECHECS=$((ECHECS + 1))
	else
		echo "ok    $CAS"
	fi
	CAS=
}

# scenario : lit sur l'entrée standard les réponses de l'équipement
# (format décrit dans aide-factice.sh).
scenario() { cat >>"$FAUX_DIR/scenario"; }

# lancer SCRIPT [VAR=VALEUR…] : lance SCRIPT/run.sh (chemin depuis la racine).
lancer() {
	_script=$1
	shift
	CODE=0
	env "$@" sh "$RACINE/$_script/run.sh" >"$FAUX_DIR/sortie" 2>&1 || CODE=$?
}

# lister SCRIPT ID [VAR=VALEUR…] : lance run.sh --lister ID.
lister() {
	_script=$1
	_id=$2
	shift 2
	CODE=0
	env "$@" sh "$RACINE/$_script/run.sh" --lister "$_id" >"$FAUX_DIR/sortie" 2>&1 || CODE=$?
}

faute() { [ -n "$FAUTE" ] || FAUTE=$*; }

code_attendu() { [ "$CODE" -eq "$1" ] || faute "code $CODE, $1 attendu"; }
reussi() { code_attendu 0; }
echoue() { [ "$CODE" -ne 0 ] || faute "réussi, échec attendu"; }

# envoye LIGNE : la ligne exacte a été envoyée à l'équipement.
envoye() { grep -qxF -- "$1" "$FAUX_DIR/journal" || faute "non envoyé : $1"; }
pas_envoye() { ! grep -qxF -- "$1" "$FAUX_DIR/journal" || faute "envoyé à tort : $1"; }
# envoye_motif ERE / pas_envoye_motif ERE
envoye_motif() { grep -qE -- "$1" "$FAUX_DIR/journal" || faute "aucun envoi ne correspond à : $1"; }
pas_envoye_motif() { ! grep -qE -- "$1" "$FAUX_DIR/journal" || faute "envoyé à tort : $(grep -E -- "$1" "$FAUX_DIR/journal" | head -n1)"; }
# avant A B : la ligne A a été envoyée avant la ligne B.
avant() {
	_a=$(grep -nxF -- "$1" "$FAUX_DIR/journal" | head -n1 | cut -d: -f1)
	_b=$(grep -nxF -- "$2" "$FAUX_DIR/journal" | head -n1 | cut -d: -f1)
	[ -n "$_a" ] && [ -n "$_b" ] && [ "$_a" -lt "$_b" ] || faute "« $1 » pas envoyé avant « $2 »"
}

sortie_contient() { grep -qF -- "$1" "$FAUX_DIR/sortie" || faute "sortie sans : $1"; }
sortie_sans() { ! grep -qF -- "$1" "$FAUX_DIR/sortie" || faute "sortie avec : $1"; }
derniere_ligne() {
	_d=$(awk 'NF {l=$0} END {print l}' "$FAUX_DIR/sortie")
	case $_d in *"$1"*) ;; *) faute "dernière ligne « $_d », « $1 » attendu" ;; esac
}
# etapes_ok N : les étapes 1 à N sont toutes annoncées « ok ».
etapes_ok() {
	_i=1
	while [ "$_i" -le "$1" ]; do
		grep -q "^@etape $_i ok" "$FAUX_DIR/sortie" || faute "étape $_i non ok"
		_i=$((_i + 1))
	done
}
etape_ko() { grep -q "^@etape $1 ko" "$FAUX_DIR/sortie" || faute "étape $1 non ko"; }

# termine : à appeler en fin de fichier de test.
termine() {
	fin_cas
	[ "$ECHECS" -eq 0 ]
}
