#!/bin/sh
# Passer du mode BUNDLE au mode INSTALL (Catalyst 9000, IOS-XE) avec l'image
# en service.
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

# installer COMMANDE RÉPONSE : commande install, répond RÉPONSE (y ou n) à
# « [y/n] », rend la sortie jusqu'à SUCCESS, FAILED ou l'invite.
installer() {
	relais_envoyer "$1"
	_tout=
	while :; do
		_m=$(relais_attendre_invite '(\[y/n\]|SUCCESS: install_[a-z_]+.*|FAILED: .*|[>#]) *$' 5400) ||
			echec "pas de fin de « $1 »"
		_tout="$_tout$_m
"
		_der=$(printf '%s\n' "$_m" | awk 'NF {l = $0} END {print l}')
		case $_der in
		*'[y/n]'*) relais_envoyer "$2" ;;
		*) break ;;
		esac
	done
	printf '%s' "$_tout"
}

# retour : après un redémarrage, se reconnecte dès que l'équipement répond.
retour() {
	_i=0
	while :; do
		sleep "${RETOUR_PAUSE:-30}"
		if relais_connect acces 2>/dev/null; then break; fi
		_i=$((_i + 1))
		[ "$_i" -lt "${RETOUR_ESSAIS:-60}" ] || echec "l'équipement n'est pas revenu après le redémarrage : vérifier en console"
	done
	cmd "terminal length 0" >/dev/null
}

# 1
vrai "${RELAIS_PARAM_CONFIRMER:-}" || echec "confirmation absente : l'équipement va redémarrer"
ok 1

# 2. Mode BUNDLE sur un Catalyst 9000
relais_connect acces || echec "connexion à l'équipement impossible ($RELAIS_CONNEXION)"
cmd "terminal length 0" >/dev/null
version=$(cmd "show version")
actuelle=$(printf '%s\n' "$version" | sed -n 's/^System image file is "\([^"]*\)".*/\1/p' | head -n1)
case $actuelle in
*packages.conf) echec "déjà en mode INSTALL ($actuelle)" ;;
*.bin) ;;
*) echec "image en service illisible : ${actuelle:-inconnue}" ;;
esac
printf '%s\n' "$version" | grep -q '(CAT9K' || echec "réservé aux Catalyst 9000 : procédure différente sur cette plateforme"
fs=${actuelle%%:*}:
bin=${actuelle##*[:/]}
ok 2 "$actuelle"

# 3. Place : au moins la taille du .bin pour les paquets
liste=$(cmd "dir $fs")
libre=$(printf '%s\n' "$liste" | sed -n 's/.*(\([0-9][0-9]*\) bytes free).*/\1/p' | tail -n1)
taille=$(printf '%s\n' "$liste" | awk -v n="$bin" '$NF == n {print $3; exit}')
[ -n "$libre" ] && [ -n "$taille" ] || echec "place libre ou taille de $bin illisible dans dir $fs"
[ "$libre" -ge "$taille" ] || echec "place insuffisante dans $fs : $libre octets libres, $taille nécessaires"
ok 3 "$libre octets libres"

# 4
sortie=$(cmd "write memory" 120)
case $sortie in *"[OK]"*) ;; *) echec "write memory non confirmé" ;; esac
ok 4

# 5. Conversion (redémarrage à la fin)
sortie=$(installer "install add file $fs$bin activate commit" y)
printf '%s\n' "$sortie"
echoue=$(printf '%s\n' "$sortie" | grep -m1 'FAILED' || true)
[ -z "$echoue" ] || echec "conversion refusée : $echoue"
case $sortie in *"SUCCESS: install_add_activate_commit"*) ;; *) echec "conversion non confirmée (pas de SUCCESS)" ;; esac
ok 5

# 6. Retour
retour
apres=$(cmd "show version" | sed -n 's/^System image file is "\([^"]*\)".*/\1/p' | head -n1)
case $apres in
*packages.conf) ok 6 "démarré sur $apres" ;;
*) echec "toujours démarré sur $apres : régler boot system $fs""packages.conf, write memory, puis reload" ;;
esac
