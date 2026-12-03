#!/bin/sh
# État de la pile (Catalyst IOS-XE / IOS) : membres, câbles, priorité et
# renumérotation.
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

# oui CMD : commande qui demande « [y/n] », répond y.
oui() {
	relais_envoyer "$1"
	_m=$(relais_attendre_invite '(\[y/n\]\??( \[[yn]\]:)?|[>#]) *$' 60) || echec "pas de réponse à « $1 »"
	case $_m in
	*'[y/n]'*)
		relais_envoyer "y"
		_m=$(relais_attendre_invite '[>#] *$' 60) || echec "pas de retour après « $1 »"
		;;
	esac
	case $_m in *"% "* | *"%Error"*) echec "refusé par l'équipement : $(printf '%s\n' "$_m" | grep -m1 '%')" ;; esac
}

action=${RELAIS_PARAM_ACTION:-etat}
membre=$(nombre_sur membre "${RELAIS_PARAM_MEMBRE:-}" 1 16)
priorite=$(nombre_sur priorité "${RELAIS_PARAM_PRIORITE:-}" 1 15)
numero=$(nombre_sur "nouveau numéro" "${RELAIS_PARAM_NOUVEAU_NUMERO:-}" 1 16)
case $action in
etat) ;;
priorite) [ -n "$membre" ] && [ -n "$priorite" ] || echec "membre et priorité à choisir" ;;
renumeroter)
	[ -n "$membre" ] && [ -n "$numero" ] || echec "membre et nouveau numéro à choisir"
	vrai "${RELAIS_PARAM_CONFIRMER:-}" || echec "confirmation absente pour la renumérotation"
	;;
*) echec "action inconnue : $action" ;;
esac

# 1
relais_connect acces || echec "connexion à l'équipement impossible ($RELAIS_CONNEXION)"
cmd "terminal length 0" >/dev/null
ok 1

# 2. Membres et câbles
pile=$(cmd "show switch")
case $pile in *"% Invalid"*) echec "pas de pile sur cet équipement (show switch absent)" ;; esac
printf '%s\n' "$pile"
liste=$(printf '%s\n' "$pile" | awk '
	/^ ?\*?[0-9]+ +[A-Za-z]+ +[0-9a-fA-F]{4}\.[0-9a-fA-F]{4}\.[0-9a-fA-F]{4}/ {
		sub(/^ ?\*?/, ""); e = ""
		for (i = 6; i <= NF; i++) e = e (e == "" ? "" : " ") $i
		print $1 "|" $2 "|" $4 "|" e
	}')
n=$(printf '%s\n' "$liste" | grep -c '|' || true)
echo "$n membre(s)"
printf '%s\n' "$liste" | awk -F'|' '$4 != "Ready" && $1 != "" {print "membre " $1 " : " $4}'
ports=$(cmd "show switch stack-ports summary")
case $ports in *"% Invalid"* | *"% Incomplete"*) ports=$(cmd "show switch stack-ports") ;; esac
printf '%s\n' "$ports"
printf '%s\n' "$ports" | awk '$1 ~ /^[0-9]+\/[0-9]+$/ && $2 != "OK" {print "port de pile " $1 " " $2}'
ok 2 "$n membre(s)"

# 3
existe() { printf '%s\n' "$liste" | awk -F'|' -v m="$1" '$1 == m {t = 1} END {exit !t}'; }
case $action in
etat) ok 3 "état affiché" ;;
priorite)
	existe "$membre" || echec "membre $membre absent de la pile"
	oui "switch $membre priority $priorite"
	ok 3 "membre $membre en priorité $priorite (prise en compte à la prochaine élection)"
	;;
renumeroter)
	existe "$membre" || echec "membre $membre absent de la pile"
	! existe "$numero" || echec "le numéro $numero est déjà pris dans la pile"
	oui "switch $membre renumber $numero"
	ok 3 "membre $membre renuméroté $numero au prochain démarrage : reload slot $membre pour l'appliquer"
	;;
esac
