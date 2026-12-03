#!/bin/sh
# Ports en err-disabled (Catalyst IOS / IOS-XE) : état, remise en service,
# récupération automatique. « run.sh --lister ports » liste les ports bloqués.
set -eu
exec 3>&1
. "${RELAIS_AIDE:?RELAIS_AIDE absent : bibliothèque d'aide introuvable}"

courante=1
ok() { echo "@etape $1 ok ${2:-}" >&3; courante=$(($1 + 1)); }
echec() { echo "@etape $courante ko $*" >&3; echo "$*" >&2; exit 1; }
vrai() { case ${1:-} in true | 1 | oui | yes | on) return 0 ;; *) return 1 ;; esac; }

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
	printf '%s\n' "$1" | tr ',' '\n' | while read -r _p; do
		[ -n "$_p" ] || continue
		case $_p in *[!A-Za-z0-9/.:-]*) echec "nom de port invalide : $_p" ;; esac
		echo "$_p"
	done
}

# bloques : « port cause » pour chaque port en err-disabled.
bloques() {
	cmd "show interfaces status err-disabled" | awk '
		{ for (i = 2; i <= NF; i++) if ($i == "err-disabled") { print $1, $(i + 1); break } }'
}

if [ "${1:-}" = "--lister" ]; then
	[ "${2:-}" = ports ] || echec "liste inconnue : ${2:-}"
	relais_connect acces || echec "connexion à l'équipement impossible ($RELAIS_CONNEXION)"
	cmd "terminal length 0" >/dev/null
	bloques | while read -r p c; do
		printf '{"valeur":"%s","libelle":"%s — %s"}\n' "$p" "$p" "$c"
	done
	exit 0
fi

action=${RELAIS_PARAM_ACTION:-etat}
intervalle=${RELAIS_PARAM_INTERVALLE:-300}
case $action in etat | reactiver | recuperation_auto) ;; *) echec "action inconnue : $action" ;; esac
case $intervalle in '' | *[!0-9]*) echec "délai invalide : $intervalle" ;; esac

# 1
relais_connect acces || echec "connexion à l'équipement impossible ($RELAIS_CONNEXION)"
cmd "terminal length 0" >/dev/null
ok 1

# 2
liste=$(bloques)
printf '%s\n' "$liste" | sed '/^$/d'
n=$(printf '%s\n' "$liste" | sed '/^$/d' | wc -l | tr -d ' ')
ok 2 "$n port(s) en err-disabled"

# 3
case $action in
etat)
	cmd "show errdisable recovery"
	ok 3 "état affiché"
	ok 4 "rien à enregistrer"
	exit 0
	;;
reactiver)
	ports=$(ports "${RELAIS_PARAM_PORTS:-}")
	[ -n "$ports" ] || echec "aucun port choisi"
	for p in $ports; do
		cause=$(printf '%s\n' "$liste" | awk -v p="$p" '$1 == p {print $2}')
		[ -n "$cause" ] || echec "$p n'est pas en err-disabled"
		echo "$p : cause $cause"
	done
	for p in $ports; do
		conf "configure terminal"
		conf "interface $p"
		conf "shutdown"
		conf "no shutdown"
		conf "end"
	done
	ok 3 "port(s) remis en service ; si la cause persiste, ils retombent"
	;;
recuperation_auto)
	causes=$(printf '%s\n' "${RELAIS_PARAM_CAUSES:-}" | tr ',' ' ')
	[ -n "$causes" ] || echec "aucune cause choisie"
	conf "configure terminal"
	for c in $causes; do
		case $c in *[!a-z0-9-]*) echec "cause invalide : $c" ;; esac
		conf "errdisable recovery cause $c"
	done
	conf "errdisable recovery interval $intervalle"
	conf "end"
	ok 3 "récupération automatique après $intervalle s : $causes"
	;;
esac

# 4
msg=$(enregistrer)
ok 4 "$msg"
