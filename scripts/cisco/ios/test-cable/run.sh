#!/bin/sh
# Test de câble TDR (Catalyst IOS / IOS-XE) : lance le test et explique l'état
# de chaque paire.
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

# 1
port=$(ports "${RELAIS_PARAM_PORT:-}")
[ -n "$port" ] || echec "aucun port choisi"
[ "$(printf '%s\n' "$port" | wc -l)" -eq 1 ] || echec "un seul port à la fois"
vrai "${RELAIS_PARAM_CONFIRMER:-}" || echec "confirmation absente : le lien du port peut tomber pendant le test"
ok 1 "$port"

# 2
relais_connect acces || echec "connexion à l'équipement impossible ($RELAIS_CONNEXION)"
cmd "terminal length 0" >/dev/null
sortie=$(cmd "test cable-diagnostics tdr interface $port")
erreur=$(printf '%s\n' "$sortie" | grep -m1 '^%' || true)
[ -z "$erreur" ] || echec "test refusé : $erreur"
ok 2

# 3. Lecture (le test prend quelques secondes)
essai=0
while :; do
	sleep "${TDR_ATTENTE:-8}"
	res=$(cmd "show cable-diagnostics tdr interface $port")
	case $res in
	*"in progress"* | *"Not Completed"* | *"Not completed"*)
		essai=$((essai + 1))
		[ "$essai" -lt 5 ] || echec "test TDR toujours en cours après 5 lectures"
		;;
	*) break ;;
	esac
done
printf '%s\n' "$res"
paires=$(printf '%s\n' "$res" | awk '{
	for (i = 1; i < NF; i++) if ($i == "Pair" && $(i + 1) ~ /^[A-D]$/) {
		p = $(i + 1); l = $(i + 2); j = i + 3
		while (j <= NF && $j != "meters") j++
		j++
		if ($j == "Pair") j += 2; else j++
		s = ""
		for (; j <= NF; j++) s = s (s == "" ? "" : " ") $j
		print p, l, s
		break
	}
}')
[ -n "$paires" ] || echec "résultat TDR illisible"
defauts=0
ouvertes0=0
while read -r p l s; do
	case $s in
	Normal*) echo "Paire $p : bonne" ;;
	Open*)
		echo "Paire $p : ouverte à environ $l m (coupure, ou rien de branché au bout)"
		defauts=$((defauts + 1))
		[ "$l" != 0 ] || ouvertes0=$((ouvertes0 + 1))
		;;
	Short*)
		echo "Paire $p : court-circuit à environ $l m"
		defauts=$((defauts + 1))
		;;
	Imped*)
		echo "Paire $p : défaut d'impédance à environ $l m (connecteur ou câble abîmé)"
		defauts=$((defauts + 1))
		;;
	*)
		echo "Paire $p : état « $s »"
		defauts=$((defauts + 1))
		;;
	esac
done <<FIN
$paires
FIN
if [ "$ouvertes0" -eq 4 ]; then
	ok 3 "4 paires ouvertes tout près du port : rien n'est branché au bout, ou câble coupé au ras du port"
else
	ok 3 "$defauts paire(s) en défaut"
fi
