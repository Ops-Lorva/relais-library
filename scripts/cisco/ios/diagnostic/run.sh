#!/bin/sh
# Diagnostic (Cisco IOS / IOS-XE) : relevé en lecture seule et résumé de
# l'état des ports.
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

# releve COMMANDE : affiche la sortie sous un titre ; commande inconnue = sautée.
releve() {
	_s=$(cmd "$1" 120)
	echo "===== $1"
	case $_s in
	*"% Invalid input"* | *"% Incomplete command"*)
		echo "(commande absente sur cette plateforme)"
		return 1
		;;
	esac
	printf '%s\n' "$_s"
}

# 1
relais_connect acces || echec "connexion à l'équipement impossible ($RELAIS_CONNEXION)"
cmd "terminal length 0" >/dev/null
ok 1

# 2. Système
version=$(cmd "show version" | grep -m1 -i 'Version' || true)
releve "show version" || true
releve "show inventory" || true
releve "show environment all" || releve "show environment" || true
ok 2 "$version"

# 3. Interfaces
etat=$(cmd "show interfaces status")
releve "show interfaces status" || true
releve "show ip interface brief" || true
resume=$(printf '%s\n' "$etat" | awk '
	/ connected / { c++ } / notconnect / { n++ } / err-disabled / { e++ } / disabled / { d++ }
	END { printf "%d connecté(s), %d déconnecté(s), %d en err-disabled, %d désactivé(s)", c, n, e, d }')
ok 3 "$resume"

# 4. Voisins
releve "show cdp neighbors detail" || true
releve "show lldp neighbors detail" || true
ok 4

# 5. Commutation et journal
releve "show vlan brief" || true
releve "show spanning-tree summary" || true
releve "show power inline" || true
releve "show logging" || true
ok 5
