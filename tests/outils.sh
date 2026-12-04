# Fonctions communes aux tests : chargées par chaque tests/<slug>.sh.
# Chaque cas tourne dans un dossier temporaire neuf (jamais effacé par les
# tests) ; run.sh y lit la bibliothèque d'aide factice et un scénario de
# sorties IOS enregistrées.
#
# RELAIS_AIDE=reelle : run.sh lit la vraie relais.sh du dépôt Relais
# ($RELAIS_DEPOT, ../Relais par défaut), qui appelle un faux relais-agent
# (tests/faux-agent) jouant le même scénario.

RACINE=$(cd "$(dirname "$0")/.." && pwd)
RELAIS_DEPOT=${RELAIS_DEPOT:-$RACINE/../Relais}
case ${RELAIS_AIDE:-} in
reelle)
	MODE_AIDE=reelle
	[ -f "$RELAIS_DEPOT/deploy/aide/relais.sh" ] || {
		echo "RELAIS_AIDE=reelle : $RELAIS_DEPOT/deploy/aide/relais.sh absent (RELAIS_DEPOT)" >&2
		exit 1
	}
	PATH=$RACINE/tests/faux-agent:$PATH
	export PATH
	;;
*) MODE_AIDE=factice ;;
esac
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
	: >"$FAUX_DIR/session"
	export FAUX_DIR
	if [ "$MODE_AIDE" = reelle ]; then
		export RELAIS_AIDE="$RELAIS_DEPOT/deploy/aide/relais.sh"
	else
		export RELAIS_AIDE="$RACINE/tests/aide-factice.sh"
	fi
	export RELAIS_CONNEXION=ssh:198.51.100.2
	export RELAIS_ACCES_USER=admin RELAIS_ACCES_PASS=secret-42 RELAIS_ACCES_ENABLE=enable-42
	export RELAIS_EXECUTION=x-1 RELAIS_JETON=jeton-de-test RELAIS_DESTINATION=site
	export RELAIS_SOCKET="$FAUX_DIR/agent.sock"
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

# lancer SCRIPT [VAR=VALEUR…] : lance SCRIPT/run.sh (chemin depuis la racine)
# dans le dossier du cas, comme Relais dans le dossier de l'exécution : les
# fichiers que le script écrit y restent.
lancer() {
	_script=$1
	shift
	CODE=0
	(cd "$FAUX_DIR" && env "$@" sh "$RACINE/$_script/run.sh") >"$FAUX_DIR/sortie" 2>&1 || CODE=$?
}

# lister SCRIPT ID [VAR=VALEUR…] : lance run.sh --lister ID.
lister() {
	_script=$1
	_id=$2
	shift 2
	CODE=0
	(cd "$FAUX_DIR" && env "$@" sh "$RACINE/$_script/run.sh" --lister "$_id") >"$FAUX_DIR/sortie" 2>&1 || CODE=$?
}

# essai CODE [VAR=VALEUR…] : lance CODE (shell) après avoir sourcé la
# bibliothèque d'aide, dans le dossier du cas, comme une nouvelle exécution
# (aucune session ouverte).
essai() {
	_code=$1
	shift
	CODE=0
	: >"$FAUX_DIR/session"
	(cd "$FAUX_DIR" && env "$@" sh -c '. "$RELAIS_AIDE"; '"$_code") >"$FAUX_DIR/sortie" 2>&1 || CODE=$?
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
# depose NOM : un fichier a été déposé au hub sous NOM (relais_deposer).
depose() {
	grep -qxF -- "DEPOSER $1" "$FAUX_DIR/evenements" && [ -f "$FAUX_DIR/depots/$1" ] || faute "non déposé : $1"
}
etape_ko() { grep -q "^@etape $1 ko" "$FAUX_DIR/sortie" || faute "étape $1 non ko"; }

# termine : à appeler en fin de fichier de test.
termine() {
	fin_cas
	[ "$ECHECS" -eq 0 ]
}
