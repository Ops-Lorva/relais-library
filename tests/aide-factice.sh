# Bibliothèque d'aide factice : mêmes fonctions, mêmes arguments et mêmes
# codes de retour que la bibliothèque du boîtier (docs/scripts.md de Relais :
# relais_connect, relais_envoyer, relais_envoyer_secret,
# relais_attendre_invite, relais_console_login, relais_break, relais_ip_vers,
# relais_deposer, relais_fin ; 0 succès, 1 échec attendu, 2 usage, 3 jeton
# refusé ou exécution finie), mais l'équipement est un scénario enregistré
# dans $FAUX_DIR/scenario :
#
#   >>> show version            expression régulière (ERE) de la commande
#   Cisco IOS Software, …       sortie renvoyée
#   @@                          coupure : la suite ne vient qu'après la
#   …                           réponse du script (questions d'IOS)
#   @invite rommon 1 >          invite de ce bloc ; « @invite » seul : aucune
#
# La k-ième commande qui correspond à une même expression reçoit le k-ième
# bloc de cette expression (le dernier se répète). Une commande sans bloc ne
# rend que l'invite. Comme un équipement, la sortie commence par l'écho de
# la commande (masqué pour un secret). Les lignes envoyées sont notées dans
# $FAUX_DIR/journal, les autres appels dans $FAUX_DIR/evenements, les
# fichiers déposés dans $FAUX_DIR/depots/.
#
# Variables du faux : FAUX_CONNECT_KO (connexion impossible), FAUX_LOGIN_KO
# (identifiant refusé), FAUX_INVITE (Switch# par défaut), FAUX_IP_BOITIER.
#
# Avec RELAIS_AIDE=reelle (tests/outils.sh), ces fonctions servent de faux
# agent derrière la vraie relais.sh (tests/faux-agent/relais-agent).

: "${FAUX_DIR:?FAUX_DIR absent}"

# _faux_usage MESSAGE : erreur d'usage (code 2).
_faux_usage() {
	echo "relais-agent aide : $*" >&2
	return 2
}

# _faux_echec MESSAGE : échec attendu (code 1).
_faux_echec() {
	echo "relais-agent aide : $*" >&2
	return 1
}

# _faux_jeton : hors d'une exécution (socket ou jeton absents) : code 3.
_faux_jeton() {
	[ -n "${RELAIS_SOCKET:-}" ] && [ -n "${RELAIS_JETON:-}" ] && return 0
	echo "relais-agent aide : hors d'une exécution Relais (RELAIS_SOCKET ou RELAIS_JETON absent)" >&2
	return 3
}

# _faux_session : la nature de la session ouverte (console, ssh, telnet).
_faux_session() {
	_nature=$(cat "$FAUX_DIR/session" 2>/dev/null || true)
	[ -n "$_nature" ] || _faux_echec "pas de session : relais_connect d'abord"
}

# _faux_id ID : un identifiant RELAIS_<ID>_* bien écrit.
_faux_id() {
	printf '%s\n' "$1" | grep -Eqx '[A-Za-z][A-Za-z0-9_]{0,31}' || _faux_usage "identifiant « $1 » invalide"
}

# _faux_login ID : authentification avec RELAIS_<ID>_*.
_faux_login() {
	_u=$(eval "printf '%s' \"\${RELAIS_$(printf '%s' "$1" | tr '[:lower:]' '[:upper:]')_USER:-}\"")
	_p=$(eval "printf '%s' \"\${RELAIS_$(printf '%s' "$1" | tr '[:lower:]' '[:upper:]')_PASS:-}\"")
	if [ -z "$_u$_p" ] || [ -n "${FAUX_LOGIN_KO:-}" ]; then
		_faux_echec "identifiant refusé par l'équipement"
		return 1
	fi
	echo "LOGIN $1" >>"$FAUX_DIR/evenements"
}

# relais_connect [ID] : ouvre la session ; avec ID, s'authentifie. En SSH,
# l'identifiant est obligatoire.
relais_connect() {
	[ $# -le 1 ] || { _faux_usage "connect [ID]"; return; }
	[ $# -eq 0 ] || _faux_id "$1" || return
	_faux_jeton || return
	echo "CONNECT ${RELAIS_CONNEXION:-} $*" >>"$FAUX_DIR/evenements"
	[ ! -s "$FAUX_DIR/session" ] || { _faux_echec "session déjà ouverte (relais_fin d'abord)"; return; }
	_nature=${RELAIS_CONNEXION%%:*}
	case ${RELAIS_CONNEXION:-} in
	console:?* | ssh:?* | telnet:?*) ;;
	*) _faux_echec "aucune connexion choisie pour cette exécution"; return ;;
	esac
	if [ "$_nature" = ssh ] && [ $# -eq 0 ]; then
		_faux_echec "SSH : identifiant requis (relais_connect ID)"
		return
	fi
	if [ -n "${FAUX_CONNECT_KO:-}" ]; then
		_faux_echec "connexion à l'équipement impossible"
		return
	fi
	[ $# -eq 0 ] || _faux_login "$1" || return
	echo "$_nature" >"$FAUX_DIR/session"
}

# relais_console_login [ID] : Username:, Password:, enable (ID : acces).
relais_console_login() {
	[ $# -le 1 ] || { _faux_usage "console-login [ID]"; return; }
	_faux_id "${1:-acces}" || return
	_faux_jeton || return
	_faux_session || return
	[ "$_nature" = console ] || { _faux_echec "console-login : la connexion n'est pas une console"; return; }
	_faux_login "${1:-acces}"
}

# relais_break : noté « <BREAK> » dans le journal, comme une ligne envoyée
# (un bloc « >>> <BREAK> » donne la réponse de l'équipement).
relais_break() {
	[ $# -eq 0 ] || { _faux_usage "break sans argument"; return; }
	_faux_jeton || return
	_faux_session || return
	[ "$_nature" = console ] || { _faux_echec "break : la connexion n'est pas une console"; return; }
	echo "BREAK" >>"$FAUX_DIR/evenements"
	_faux_envoyer "<BREAK>" ""
}

relais_ip_vers() {
	[ $# -eq 1 ] || { _faux_usage "ip-vers ADRESSE"; return; }
	case $1 in "" | *[" /	"]*) _faux_usage "ip-vers : adresse « $1 » invalide"; return ;; esac
	_faux_jeton || return
	echo "IPVERS $1" >>"$FAUX_DIR/evenements"
	echo "${FAUX_IP_BOITIER:-192.0.2.10}"
}

# relais_envoyer LIGNE : une ligne, sans retour chariot.
relais_envoyer() {
	[ $# -eq 1 ] || { _faux_usage "envoyer LIGNE"; return; }
	case $1 in *"
"*) _faux_usage "envoyer : une seule ligne"; return ;; esac
	_faux_jeton || return
	_faux_session || return
	_faux_envoyer "$1" "$1"
}

# _faux_envoyer LIGNE ÉCHO : la ligne reçue par l'équipement, et son écho.
_faux_envoyer() {
	printf '%s\n' "$1" >>"$FAUX_DIR/journal"
	# Une question d'IOS attend sa réponse : la ligne n'est pas une commande.
	[ -s "$FAUX_DIR/segments" ] && return 0
	awk -v ligne="$1" -v echo="$2" -v invite="${FAUX_INVITE:-Switch#}" '
		FNR == NR {
			if ($0 ~ /^>>> /) { n++; re[n] = substr($0, 5); corps[n] = ""; inv[n] = invite; next }
			if (n == 0) next
			if ($0 ~ /^@invite/) { inv[n] = substr($0, 9); next }
			corps[n] = corps[n] $0 "\n"
			next
		}
		{ journal[++j] = $0 }
		END {
			if (echo != "") print echo
			for (i = 1; i <= n; i++) if (ligne ~ ("^(" re[i] ")$")) break
			if (i > n) { print invite; exit }
			r = re[i]
			deja = 0
			for (k = 1; k < j; k++) if (journal[k] ~ ("^(" r ")$")) deja++
			m = 0
			for (i = 1; i <= n; i++) if (re[i] == r) { m++; choisi = i; if (m == deja + 1) break }
			printf "%s", corps[choisi]
			if (inv[choisi] != "") print inv[choisi]
		}
	' "$FAUX_DIR/scenario" "$FAUX_DIR/journal" >"$FAUX_DIR/segments"
}

# relais_attendre_invite [MOTIF] [DÉLAI] : rend le segment suivant ; échoue
# (délai dépassé) si sa dernière ligne ne correspond pas au motif.
relais_attendre_invite() {
	[ $# -le 2 ] || { _faux_usage "attendre-invite [MOTIF] [DÉLAI]"; return; }
	if [ $# -eq 2 ]; then
		case $2 in "" | *[!0-9]*) _faux_usage "délai « $2 » invalide (secondes, 1 à 14400)"; return ;; esac
		[ "${#2}" -le 5 ] && [ "$2" -ge 1 ] && [ "$2" -le 14400 ] ||
			{ _faux_usage "délai « $2 » invalide (secondes, 1 à 14400)"; return; }
	fi
	_motif=${1:-'[>#] *$'}
	_r=0
	printf '' | grep -Eq -- "$_motif" 2>/dev/null || _r=$?
	[ "$_r" -le 1 ] || { _faux_usage "motif « $_motif » invalide"; return; }
	_faux_jeton || return
	_faux_session || return
	if [ ! -s "$FAUX_DIR/segments" ]; then
		_faux_echec "délai dépassé sans l'invite attendue"
		return
	fi
	awk -v sortie="$FAUX_DIR/segment" -v reste="$FAUX_DIR/reste" '
		!coupe && /^@@$/ { coupe = 1; next }
		!coupe { print > sortie; next }
		{ print > reste }
	' "$FAUX_DIR/segments"
	touch "$FAUX_DIR/segment" "$FAUX_DIR/reste"
	mv "$FAUX_DIR/reste" "$FAUX_DIR/segments"
	cat "$FAUX_DIR/segment"
	_der=$(awk 'NF {l = $0} END {print l}' "$FAUX_DIR/segment")
	mv "$FAUX_DIR/segment" "$FAUX_DIR/segment.lu"
	printf '%s\n' "$_der" | grep -Eq -- "$_motif" || _faux_echec "délai dépassé sans l'invite attendue"
}

# relais_envoyer_secret LIGNE : comme relais_envoyer, pour une ligne qui
# contient un secret. La vraie aide la passe à relais-agent sur son entrée
# standard, jamais en argument, et masque son écho (la ligne entière
# devient ●●●●) ; la fausse la note dans le journal (ce
# que l'équipement reçoit), jamais dans la sortie.
relais_envoyer_secret() {
	[ $# -eq 1 ] || { _faux_usage "relais_envoyer_secret LIGNE"; return; }
	case $1 in *"
"*) _faux_usage "envoyer-secret : une seule ligne"; return ;; esac
	_faux_jeton || return
	_faux_session || return
	echo "SECRET" >>"$FAUX_DIR/evenements"
	_faux_envoyer "$1" ●●●●
}

# relais_deposer FICHIER [NOM] : copie FICHIER dans $FAUX_DIR/depots/NOM.
relais_deposer() {
	[ $# -ge 1 ] && [ $# -le 2 ] || { _faux_usage "deposer FICHIER [NOM]"; return; }
	_nom=${2:-${1##*/}}
	case $_nom in
	"" | .* | */* | *\\*) _faux_usage "deposer : nom « $_nom » invalide (ni chemin, ni point initial)"; return ;;
	esac
	[ -f "$1" ] || { _faux_echec "deposer : $1 n'est pas un fichier"; return; }
	_faux_jeton || return
	mkdir -p "$FAUX_DIR/depots"
	cp -- "$1" "$FAUX_DIR/depots/$_nom"
	echo "DEPOSER $_nom" >>"$FAUX_DIR/evenements"
}

# relais_fin : ferme la session.
relais_fin() {
	[ $# -eq 0 ] || { _faux_usage "fin sans argument"; return; }
	_faux_jeton || return
	echo "FIN" >>"$FAUX_DIR/evenements"
	: >"$FAUX_DIR/session"
}
