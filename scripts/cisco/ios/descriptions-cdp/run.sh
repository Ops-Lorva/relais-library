#!/bin/sh
# Descriptions depuis CDP et LLDP (Cisco IOS / IOS-XE) : aperçu, puis
# application sur demande.
set -eu
LC_ALL=C
export LC_ALL
exec 3>&1
. "${RELAIS_AIDE:?RELAIS_AIDE absent : bibliothèque d'aide introuvable}"

courante=1
ok() { echo "@etape $1 ok ${2:-}" >&3; courante=$(($1 + 1)); }
echec() { echo "@etape $courante ko $*" >&3; echo "$*" >&2; exit 1; }
vrai() { case ${1:-} in true | 1 | oui | yes | on) return 0 ;; *) return 1 ;; esac; }

# texte_sur NOM VALEUR MAX [JEU] : rend VALEUR si elle ne dépasse pas MAX
# caractères et ne contient que la liste blanche du JEU (jamais de caractère
# de contrôle, de « ? », de « # » ni de « | ») ; sinon échec, sans afficher
# la valeur. Vide accepté (paramètre facultatif).
texte_sur() {
	_v=$2
	case ${4:-nom} in
	nom) _jeu='A-Za-z0-9._-' _quoi="lettres sans accent, chiffres, . _ -" ;;
	phrase) _jeu='A-Za-z0-9 ._:/,()+@=-' _quoi="lettres sans accent, chiffres, espace et . _ : / , ( ) + @ = -" ;;
	secret) _jeu='A-Za-z0-9!$%&*+,./:;<=>@^_{}~-' _quoi="lettres sans accent, chiffres et ! \$ % & * + , . / : ; < = > @ ^ _ { } ~ -" ;;
	liste) _jeu='0-9,-' _quoi="chiffres, virgules et tirets" ;;
	ip) _jeu='0-9.' _quoi="une adresse IPv4" ;;
	hex) _jeu='0-9a-fA-F' _quoi="des chiffres hexadécimaux" ;;
	mac) _jeu='0-9a-fA-F:.-' _quoi="une adresse MAC" ;;
	*) echec "$1 : jeu de caractères inconnu" ;;
	esac
	[ "${#_v}" -le "$3" ] || echec "$1 : plus de $3 caractères"
	case $_v in *[!$_jeu]*) echec "$1 : caractère refusé ($_quoi attendus)" ;; esac
	if [ "${4:-}" = ip ] && [ -n "$_v" ]; then
		printf '%s\n' "$_v" | awk -F. 'NF != 4 {exit 1} {for (i = 1; i <= 4; i++) if ($i == "" || $i > 255) exit 1}' ||
			echec "$1 : adresse IPv4 invalide"
	fi
	printf '%s\n' "$_v"
}

# nombre_sur NOM VALEUR MIN MAX : rend VALEUR si c'est un entier de MIN à
# MAX ; vide accepté (paramètre facultatif).
nombre_sur() {
	[ -n "$2" ] || return 0
	case $2 in *[!0-9]*) echec "$1 : nombre attendu" ;; esac
	[ "${#2}" -le 12 ] && [ "$2" -ge "$3" ] && [ "$2" -le "$4" ] || echec "$1 : hors de $3 à $4"
	printf '%s\n' "$2"
}

# cmd LIGNE [DÉLAI] [AFFICHAGE] : envoie une commande, rend la sortie jusqu'à
# l'invite. Avec AFFICHAGE (ligne qui contient un secret, masqué), la ligne
# part par relais_envoyer_secret et seul AFFICHAGE apparaît dans les messages.
cmd() {
	if [ -n "${3:-}" ]; then
		relais_envoyer_secret "$1"
	else
		relais_envoyer "$1"
	fi
	relais_attendre_invite '[>#] *$' "${2:-60}" || echec "pas de réponse de l'équipement à « ${3:-$1} »"
}

# conf LIGNE : ligne de configuration, refusée → échec.
conf() {
	_s=$(cmd "$1")
	case $_s in
	*"% Invalid input"* | *"% Incomplete command"* | *"% Ambiguous command"*) echec "commande refusée par l'équipement : $1" ;;
	esac
}

# conf_secret LIGNE AFFICHAGE : comme conf, pour une ligne qui contient un
# secret ; la sortie (écho compris) est jetée, seul AFFICHAGE est montré.
conf_secret() {
	_s=$(cmd "$1" 60 "$2")
	case $_s in
	*"% Invalid input"* | *"% Incomplete command"* | *"% Ambiguous command"*) echec "commande refusée par l'équipement : $2" ;;
	esac
}

# dialogue LIGNE [OUI_NON] [DÉLAI] : envoie une commande et répond aux
# questions d'IOS (Entrée pour « […]? » et « [confirm] », jamais pour un
# effacement ; OUI_NON pour « [yes/no] »), jusqu'à l'invite.
dialogue() {
	relais_envoyer "$1"
	_tout=
	while :; do
		_m=$(relais_attendre_invite '(\]\?|\[confirm\]|\[yes/no\]:?|[>#]) *$' "${3:-120}") ||
			echec "pas de réponse de l'équipement à « $1 »"
		_tout="$_tout$_m
"
		_der=$(printf '%s\n' "$_m" | awk 'NF {l = $0} END {print l}')
		case $_der in
		*[Ee]rase*) relais_envoyer n ;;
		*'[yes/no]'*)
			[ -n "${2:-}" ] || echec "question inattendue : $_der"
			relais_envoyer "$2"
			;;
		*'[confirm]'* | *']?'*) relais_envoyer "" ;;
		*) break ;;
		esac
	done
	printf '%s' "$_tout"
}

# enregistrer : write memory si la case est cochée ; rend le compte rendu.
# Appel : msg=$(enregistrer) puis ok N "$msg".
enregistrer() {
	if vrai "${RELAIS_PARAM_ENREGISTRER:-}"; then
		_s=$(cmd "write memory" 120)
		case $_s in *"[OK]"*) ;; *) echec "write memory non confirmé" ;; esac
		echo "enregistré"
	else
		echo "non enregistré (write memory à faire)"
	fi
}

# ports LISTE : valeurs séparées par des virgules, une par ligne, vérifiées.
ports() {
	case $1 in *[!A-Za-z0-9/.:,-]*) echec "liste de ports invalide" ;; esac
	printf '%s\n' "$1" | tr ',' '\n' | while read -r _p; do
		[ -n "$_p" ] || continue
		case $_p in *[!A-Za-z0-9/.:-]*) echec "nom de port invalide" ;; esac
		[ "${#_p}" -le 48 ] || echec "nom de port trop long"
		echo "$_p"
	done
}

# abrege : noms d'interface abrégés, sur l'entrée standard.
abrege() {
	sed -e 's/TwentyFiveGigE/Twe/g' -e 's/HundredGigE/Hu/g' -e 's/FortyGigabitEthernet/Fo/g' \
		-e 's/TenGigabitEthernet/Te/g' -e 's/TwoGigabitEthernet/Tw/g' -e 's/AppGigabitEthernet/Ap/g' \
		-e 's/GigabitEthernet/Gi/g' -e 's/FastEthernet/Fa/g'
}

# 1
relais_connect acces || echec "connexion à l'équipement impossible ($RELAIS_CONNEXION)"
cmd "terminal length 0" >/dev/null
ok 1

# 2. Voisins : « port local|description proposée »
cdp=$(cmd "show cdp neighbors detail" | awk '
	/^Device ID:/ { d = $0; sub(/^Device ID: */, "", d); sub(/\(.*/, "", d); sub(/\..*/, "", d) }
	/^Interface:/ {
		l = $2; sub(/,$/, "", l)
		p = $0; sub(/.*Port ID \(outgoing port\): */, "", p)
		print l "|" d ":" p
	}' | abrege)
lldp=$(cmd "show lldp neighbors detail" | awk '
	function sortie() { if (l != "" && n != "") print l "|" n ":" (pd != "" ? pd : pi); l = n = pd = pi = "" }
	/^-----/ { sortie() }
	/^Local Intf:/ { l = $3 }
	/^Port id:/ { pi = $0; sub(/^Port id: */, "", pi) }
	/^Port Description:/ { pd = $0; sub(/^Port Description: */, "", pd) }
	/^System Name:/ { n = $0; sub(/^System Name: */, "", n); sub(/\..*/, "", n) }
	END { sortie() }' | abrege)
# CDP d'abord, LLDP pour les ports restants ; noms filtrés avant la config.
propositions=$(printf '%s\n%s\n' "$cdp" "$lldp" | awk -F'|' 'NF == 2 && !vu[$1]++ {
	d = $2; gsub(/[^A-Za-z0-9._:\/ -]/, "", d); d = substr(d, 1, 60); print $1 "|" d }')
existantes=$(cmd "show interfaces description" | awk '
	/^Interface +Status/ { c = index($0, "Description"); next }
	c { d = substr($0, c); sub(/[ \r]+$/, "", d); if (d != "") print $1 "|" d }')
n=$(printf '%s\n' "$propositions" | grep -c '|' || true)
ok 2 "$n port(s) avec un voisin"

# 3. Aperçu ou application
a_faire=
while IFS='|' read -r port d; do
	[ -n "$port" ] || continue
	actuelle=$(printf '%s\n' "$existantes" | awk -F'|' -v p="$port" '$1 == p {print $2; exit}')
	if [ -n "$actuelle" ] && ! vrai "${RELAIS_PARAM_ECRASER:-}"; then
		echo "$port : déjà décrit (« $actuelle »), laissé"
	else
		echo "$port : $d"
		a_faire="$a_faire$port|$d
"
	fi
done <<FIN
$propositions
FIN
if ! vrai "${RELAIS_PARAM_APPLIQUER:-}"; then
	ok 3 "aperçu seulement, rien n'est modifié"
	exit 0
fi
conf "configure terminal"
printf '%s' "$a_faire" | while IFS='|' read -r port d; do
	[ -n "$port" ] || continue
	port=$(ports "$port")
	conf "interface $port"
	conf "description $d"
	conf "exit"
done
conf "end"
msg=$(enregistrer)
ok 3 "descriptions appliquées, $msg"
