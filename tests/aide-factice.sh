# Bibliothèque d'aide factice : même interface que la bibliothèque du boîtier
# (relais_connect, relais_envoyer, relais_envoyer_secret, relais_attendre_invite,
# relais_console_login, relais_break, relais_ip_vers), mais l'équipement est
# un scénario enregistré dans $FAUX_DIR/scenario :
#
#   >>> show version            expression régulière (ERE) de la commande
#   Cisco IOS Software, …       sortie renvoyée
#   @@                          coupure : la suite ne vient qu'après la
#   …                           réponse du script (questions d'IOS)
#   @invite rommon 1 >          invite de ce bloc ; « @invite » seul : aucune
#
# La k-ième commande qui correspond à une même expression reçoit le k-ième
# bloc de cette expression (le dernier se répète). Une commande sans bloc ne
# rend que l'invite. Les lignes envoyées sont notées dans $FAUX_DIR/journal,
# les autres appels dans $FAUX_DIR/evenements.

: "${FAUX_DIR:?FAUX_DIR absent}"

relais_connect() {
	echo "CONNECT ${RELAIS_CONNEXION:-} $*" >>"$FAUX_DIR/evenements"
	if [ -n "${FAUX_CONNECT_KO:-}" ]; then
		echo "connexion à l'équipement impossible" >&2
		return 1
	fi
}

relais_console_login() { echo "LOGIN $*" >>"$FAUX_DIR/evenements"; }
# relais_break : noté « <BREAK> » dans le journal, comme une ligne envoyée
# (un bloc « >>> <BREAK> » donne la réponse de l'équipement).
relais_break() {
	echo "BREAK" >>"$FAUX_DIR/evenements"
	relais_envoyer "<BREAK>"
}

relais_ip_vers() {
	echo "IPVERS $1" >>"$FAUX_DIR/evenements"
	echo "${FAUX_IP_BOITIER:-192.0.2.10}"
}

relais_envoyer() {
	printf '%s\n' "$1" >>"$FAUX_DIR/journal"
	# Une question d'IOS attend sa réponse : la ligne n'est pas une commande.
	[ -s "$FAUX_DIR/segments" ] && return 0
	awk -v ligne="$1" -v invite="${FAUX_INVITE:-Switch#}" '
		FNR == NR {
			if ($0 ~ /^>>> /) { n++; re[n] = substr($0, 5); corps[n] = ""; inv[n] = invite; next }
			if (n == 0) next
			if ($0 ~ /^@invite/) { inv[n] = substr($0, 9); next }
			corps[n] = corps[n] $0 "\n"
			next
		}
		{ journal[++j] = $0 }
		END {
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
	_motif=${1:-'[>#] *$'}
	if [ ! -s "$FAUX_DIR/segments" ]; then
		return 1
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
	printf '%s\n' "$_der" | grep -Eq -- "$_motif"
}

# relais_envoyer_secret LIGNE : comme relais_envoyer, pour une ligne qui
# contient un secret. La vraie aide ne l'écrit nulle part et masque son écho ;
# la fausse la note dans le journal (ce que l'équipement reçoit), jamais
# dans la sortie.
relais_envoyer_secret() {
	echo "SECRET" >>"$FAUX_DIR/evenements"
	relais_envoyer "$1"
}
