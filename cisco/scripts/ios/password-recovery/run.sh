#!/bin/sh
# Mot de passe perdu (Cisco IOS / IOS-XE, console) : ROMMON, démarrage sans
# config, nouveau secret, retour au démarrage normal.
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

# demarrage : du démarrage jusqu'à l'invite privilégiée, sans config.
demarrage() {
	while :; do
		_m=$(relais_attendre_invite '(\[yes/no\]:?|\[yes\]:?|RETURN to get started!?|[>#]) *$' 900) ||
			echec "l'équipement n'a pas fini de démarrer"
		_der=$(printf '%s\n' "$_m" | awk 'NF {l = $0} END {print l}')
		case $_der in
		*'[yes/no]'*) relais_envoyer "no" ;;
		*'[yes]'*) relais_envoyer "" ;;
		*'RETURN to get started'*) relais_envoyer "" ;;
		*'>' | *'> ')
			relais_envoyer "enable"
			relais_attendre_invite '# *$' 60 >/dev/null || echec "mode privilégié refusé après démarrage sans config"
			return 0
			;;
		*) return 0 ;;
		esac
	done
}

# rommon COMMANDE : commande à l'invite du ROMMON ou du boot loader.
rommon() {
	relais_envoyer "$1"
	relais_attendre_invite '(rommon [0-9]+ ?>|switch:) *$' 120 >/dev/null || echec "pas de retour à l'invite après « $1 »"
}

# 1. Paramètres
plateforme=${RELAIS_PARAM_PLATEFORME:-}
secret=$(texte_sur "nouvel enable secret" "${RELAIS_PARAM_NOUVEAU_SECRET:-}" 64 secret)
utilisateur=$(texte_sur utilisateur "${RELAIS_PARAM_UTILISATEUR:-}" 32 nom)
mdp=$(texte_sur "mot de passe de l'utilisateur" "${RELAIS_PARAM_MOT_DE_PASSE_UTILISATEUR:-}" 64 secret)
essais=${RECUP_ESSAIS:-180}
case $plateforme in routeur | catalyst-9000 | catalyst-classique) ;; *) echec "type d'équipement à choisir" ;; esac
longueur=${#secret}
[ "$longueur" -gt 0 ] || echec "nouvel enable secret absent"
longueur=${#mdp}
[ -z "$utilisateur" ] || [ "$longueur" -gt 0 ] || echec "mot de passe de l'utilisateur absent"
case $RELAIS_CONNEXION in console:*) ;; *) echec "récupération possible seulement par la console" ;; esac
vrai "${RELAIS_PARAM_CONFIRMER:-}" || echec "confirmation absente : l'équipement va être redémarré"
ok 1 "$plateforme"

# 2. Interrompre le démarrage
relais_connect || echec "console injoignable ($RELAIS_CONNEXION)"
if [ "$plateforme" = routeur ]; then
	echo "Éteindre puis rallumer l'équipement maintenant : le boîtier envoie Break pendant le démarrage."
else
	echo "Éteindre l'équipement, maintenir le bouton MODE en le rallumant, et le relâcher à l'invite switch:."
fi
i=0
while :; do
	if [ "$plateforme" = routeur ]; then relais_break; else relais_envoyer ""; fi
	if m=$(relais_attendre_invite '(rommon [0-9]+ ?>|switch:) *$' 2); then break; fi
	case $m in
	*"password-recovery mechanism is disabled"* | *"PASSWORD RECOVERY FUNCTIONALITY IS DISABLED"*)
		echec "récupération de mot de passe désactivée sur l'équipement (no service password-recovery) : non gérée, la procédure effacerait la config"
		;;
	esac
	i=$((i + 1))
	[ "$i" -lt "$essais" ] || echec "invite ROMMON ou switch: jamais atteinte : relancer en suivant la consigne"
	sleep "${RECUP_PAUSE:-1}"
done
ok 2

# 3. Démarrer sans la config
case $plateforme in
routeur)
	rommon "confreg 0x2142"
	relais_envoyer "reset"
	;;
catalyst-9000)
	rommon "SWITCH_IGNORE_STARTUP_CFG=1"
	relais_envoyer "boot"
	;;
catalyst-classique)
	rommon "flash_init"
	rommon "rename flash:config.text flash:config.text.old"
	relais_envoyer "boot"
	;;
esac
demarrage
ok 3

# 4. Config d'origine dans la running-config
cmd "terminal length 0" >/dev/null
if [ "$plateforme" = catalyst-classique ]; then
	dialogue "rename flash:config.text.old flash:config.text" >/dev/null
	sortie=$(dialogue "copy flash:config.text system:running-config" "" 300)
else
	sortie=$(dialogue "copy startup-config running-config" "" 300)
fi
case $sortie in *"bytes copied"*) ;; *) echec "config d'origine non rechargée : ne pas enregistrer, recommencer" ;; esac
actives=$(cmd "show startup-config" 120 | awk '
	/^interface / { if (i != "" && !s) print i; i = $2; s = 0; next }
	i != "" && /^ shutdown/ { s = 1 }
	/^!/ { if (i != "" && !s) print i; i = "" }
	END { if (i != "" && !s) print i }')
conf "configure terminal"
for itf in $actives; do
	itf=$(ports "$itf")
	conf "interface $itf"
	conf "no shutdown"
	conf "exit"
done
ok 4 "config rechargée, $(echo $actives | wc -w) interface(s) relevée(s)"

# 5. Nouveaux secrets
conf_secret "enable secret $secret" "enable secret ●●●●"
if [ -n "$utilisateur" ]; then
	conf_secret "username $utilisateur privilege 15 secret $mdp" "username $utilisateur privilege 15 secret ●●●●"
fi
case $plateforme in
routeur) conf "config-register 0x2102" ;;
catalyst-9000) conf "no system ignore startupconfig switch all" ;;
esac
conf "end"
sortie=$(cmd "write memory" 120)
case $sortie in *"[OK]"*) ;; *) echec "write memory non confirmé" ;; esac
ok 5 "enable secret${utilisateur:+ et utilisateur $utilisateur} enregistrés"

# 6. Démarrage normal
case $plateforme in
routeur)
	case $(cmd "show version | include register") in
	*0x2102*) ok 6 "config-register 0x2102 au prochain démarrage" ;;
	*) echec "config-register pas revenu à 0x2102 : le corriger avant tout redémarrage" ;;
	esac
	;;
catalyst-9000) ok 6 "démarrage sur la startup-config rétabli" ;;
catalyst-classique) ok 6 "config.text remise en place" ;;
esac
