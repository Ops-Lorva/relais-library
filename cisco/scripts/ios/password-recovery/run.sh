#!/bin/sh
# Password recovery (Cisco IOS / IOS-XE, console): ROMMON, boot without the
# config, new secret, back to a normal boot.
set -eu
LC_ALL=C
export LC_ALL
exec 3>&1
. "${RELAIS_AIDE:?RELAIS_AIDE missing: helper library not found}"

current=1
ok() { echo "@etape $1 ok ${2:-}" >&3; current=$(($1 + 1)); }
# quitter_rommon : the command that leaves ROMMON or the switch: prompt
# (reset, boot), set while the device sits there; a failure sends it first,
# so that the device is never left in ROMMON.
quitter_rommon=
fail() {
	if [ -n "$quitter_rommon" ]; then
		_q=$quitter_rommon
		quitter_rommon=
		relais_envoyer "$_q" || true
		echo "the device was told to « $_q » to leave ROMMON: check it on the console" >&2
	fi
	echo "@etape $current ko $*" >&3
	echo "$*" >&2
	exit 1
}
is_true() { case ${1:-} in true | 1 | oui | yes | on) return 0 ;; *) return 1 ;; esac; }

# safe_text NAME VALUE MAX [SET] : returns VALUE if it is at most MAX
# characters long and only uses the SET allow-list (never a control
# character, « ? », « # » or « | »); otherwise fails, without showing the
# value. Empty is accepted (optional parameter).
safe_text() {
	_v=$2
	case ${4:-name} in
	name) _set='A-Za-z0-9._-' _what="letters without accents, digits, . _ -" ;;
	phrase) _set='A-Za-z0-9 ._:/,()+@=-' _what="letters without accents, digits, space and . _ : / , ( ) + @ = -" ;;
	secret) _set='A-Za-z0-9!$%&*+,./:;<=>@^_{}~-' _what="letters without accents, digits and ! \$ % & * + , . / : ; < = > @ ^ _ { } ~ -" ;;
	list) _set='0-9,-' _what="digits, commas and dashes" ;;
	ip) _set='0-9.' _what="an IPv4 address" ;;
	hex) _set='0-9a-fA-F' _what="hexadecimal digits" ;;
	mac) _set='0-9a-fA-F:.-' _what="a MAC address" ;;
	*) fail "$1: unknown character set" ;;
	esac
	[ "${#_v}" -le "$3" ] || fail "$1: more than $3 characters"
	case $_v in *[!$_set]*) fail "$1: character refused ($_what expected)" ;; esac
	if [ "${4:-}" = ip ] && [ -n "$_v" ]; then
		printf '%s\n' "$_v" | awk -F. 'NF != 4 {exit 1} {for (i = 1; i <= 4; i++) if ($i == "" || $i > 255) exit 1}' ||
			fail "$1: invalid IPv4 address"
	fi
	printf '%s\n' "$_v"
}

# safe_number NAME VALUE MIN MAX : returns VALUE if it is an integer from
# MIN to MAX; empty is accepted (optional parameter).
safe_number() {
	[ -n "$2" ] || return 0
	case $2 in *[!0-9]*) fail "$1: number expected" ;; esac
	[ "${#2}" -le 12 ] && [ "$2" -ge "$3" ] && [ "$2" -le "$4" ] || fail "$1: outside $3 to $4"
	printf '%s\n' "$2"
}

# cmd LINE [TIMEOUT] [DISPLAY] : sends a command, returns the output up to
# the prompt, without the echo of the command (its first line); a line of
# the device that starts with « @ » is shifted by a space, so that it never
# reads as a step or a structured line of the script. With DISPLAY
# (the line holds a secret, masked), the line goes through
# relais_envoyer_secret and only DISPLAY appears in the messages.
cmd() {
	if [ -n "${3:-}" ]; then
		relais_envoyer_secret "$1"
	else
		relais_envoyer "$1"
	fi
	_r=$(relais_attendre_invite '[>#] *$' "${2:-60}") || fail "no answer from the device to « ${3:-$1} »"
	printf '%s\n' "$_r" | sed '1d; s/^@/ @/'
}

# conf LINE : configuration line; refused → failure.
conf() {
	_s=$(cmd "$1")
	case $_s in
	*"% Invalid input"* | *"% Incomplete command"* | *"% Ambiguous command"*) fail "command refused by the device: $1" ;;
	esac
}

# conf_secret LINE DISPLAY : like conf, for a line that holds a secret; the
# output (echo included) is dropped, only DISPLAY is shown.
conf_secret() {
	_s=$(cmd "$1" 60 "$2")
	case $_s in
	*"% Invalid input"* | *"% Incomplete command"* | *"% Ambiguous command"*) fail "command refused by the device: $2" ;;
	esac
}

# dialog LINE [YES_NO] [TIMEOUT] : sends a command and answers the IOS
# questions (Enter for « […]? » and « [confirm] », never for an erase;
# YES_NO for « [yes/no] »), up to the prompt.
dialog() {
	relais_envoyer "$1"
	_tout=
	while :; do
		_m=$(relais_attendre_invite '(\]\?|\[confirm\]|\[yes/no\]:?|[>#]) *$' "${3:-120}") ||
			fail "no answer from the device to « $1 »"
		_tout="$_tout$_m
"
		_der=$(printf '%s\n' "$_m" | awk 'NF {l = $0} END {print l}')
		case $_der in
		*[Ee]rase*) relais_envoyer n ;;
		*'[yes/no]'*)
			[ -n "${2:-}" ] || fail "unexpected question: $_der"
			relais_envoyer "$2"
			;;
		*'[confirm]'* | *']?'*) relais_envoyer "" ;;
		*) break ;;
		esac
	done
	printf '%s' "$_tout" | sed 's/^@/ @/'
}

# ports LIST : values separated by spaces (several choices, as Relais
# passes them) or commas, one per line, checked.
ports() {
	case $1 in *[!A-Za-z0-9/.:,\ -]*) fail "invalid port list" ;; esac
	printf '%s\n' "$1" | tr ',' ' ' | tr ' ' '\n' | while read -r _p; do
		[ -n "$_p" ] || continue
		case $_p in *[!A-Za-z0-9/.:-]*) fail "invalid port name" ;; esac
		[ "${#_p}" -le 48 ] || fail "port name too long"
		echo "$_p"
	done
}

# demarrage : from boot up to the privileged prompt, without the config.
demarrage() {
	while :; do
		_m=$(relais_attendre_invite '(\[yes/no\]:?|\[yes\]:?|RETURN to get started!?|[>#]) *$' 900) ||
			fail "the device did not finish booting"
		_der=$(printf '%s\n' "$_m" | awk 'NF {l = $0} END {print l}')
		case $_der in
		*'[yes/no]'*) relais_envoyer "no" ;;
		*'[yes]'*) relais_envoyer "" ;;
		*'RETURN to get started'*) relais_envoyer "" ;;
		*'>' | *'> ')
			relais_envoyer "enable"
			relais_attendre_invite '# *$' 60 >/dev/null || fail "privileged mode refused after booting without the config"
			return 0
			;;
		*) return 0 ;;
		esac
	done
}

# rommon COMMAND : command at the ROMMON or boot loader prompt.
rommon() {
	relais_envoyer "$1"
	relais_attendre_invite '(rommon [0-9]+ ?>|switch:) *$' 120 >/dev/null || fail "no prompt after « $1 »"
}

# 1. Parameters
plateforme=${RELAIS_PARAM_PLATEFORME:-}
secret=$(safe_text "nouvel enable secret" "${RELAIS_PARAM_NOUVEAU_SECRET:-}" 64 secret)
utilisateur=$(safe_text utilisateur "${RELAIS_PARAM_UTILISATEUR:-}" 32 name)
mdp=$(safe_text "user password" "${RELAIS_PARAM_MOT_DE_PASSE_UTILISATEUR:-}" 64 secret)
essais=${RECUP_ESSAIS:-180}
case $plateforme in routeur | catalyst-9000 | catalyst-classique) ;; *) fail "device type must be chosen" ;; esac
longueur=${#secret}
[ "$longueur" -gt 0 ] || fail "new enable secret missing"
longueur=${#mdp}
[ -z "$utilisateur" ] || [ "$longueur" -gt 0 ] || fail "user password missing"
case $RELAIS_CONNEXION in console:*) ;; *) fail "recovery only possible through the console" ;; esac
is_true "${RELAIS_PARAM_CONFIRMER:-}" || fail "confirmation missing: the device will be reloaded"
ok 1 "$plateforme"

# 2. Interrupt the boot
relais_connect || fail "console injoignable ($RELAIS_CONNEXION)"
if [ "$plateforme" = routeur ]; then
	echo "Power the device off and on now: the box sends Break during the boot."
else
	echo "Power the device off, hold the MODE button while powering it on, and release it at the switch: prompt."
fi
i=0
while :; do
	if [ "$plateforme" = routeur ]; then relais_break; else relais_envoyer ""; fi
	if m=$(relais_attendre_invite '(rommon [0-9]+ ?>|switch:) *$' 2); then break; fi
	case $m in
	*"password-recovery mechanism is disabled"* | *"PASSWORD RECOVERY FUNCTIONALITY IS DISABLED"*)
		fail "password recovery disabled on the device (no service password-recovery): not handled, the procedure would erase the config"
		;;
	esac
	i=$((i + 1))
	[ "$i" -lt "$essais" ] || fail "ROMMON or switch: prompt never reached: run again following the instructions"
	sleep "${RECUP_PAUSE:-1}"
done
if [ "$plateforme" = routeur ]; then quitter_rommon=reset; else quitter_rommon=boot; fi
ok 2

# 3. Boot without the config
case $plateforme in
routeur)
	rommon "confreg 0x2142"
	quitter_rommon=
	relais_envoyer "reset"
	;;
catalyst-9000)
	rommon "SWITCH_IGNORE_STARTUP_CFG=1"
	quitter_rommon=
	relais_envoyer "boot"
	;;
catalyst-classique)
	rommon "flash_init"
	rommon "rename flash:config.text flash:config.text.old"
	quitter_rommon=
	relais_envoyer "boot"
	;;
esac
demarrage
ok 3

# 4. Original config into the running-config
cmd "terminal length 0" >/dev/null
if [ "$plateforme" = catalyst-classique ]; then
	dialog "rename flash:config.text.old flash:config.text" >/dev/null
	sortie=$(dialog "copy flash:config.text system:running-config" "" 300)
else
	sortie=$(dialog "copy startup-config running-config" "" 300)
fi
case $sortie in *"bytes copied"*) ;; *) fail "original config not reloaded: do not save, start again" ;; esac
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
ok 4 "config reloaded, $(echo $actives | wc -w) interface(s) brought up"

# 5. New secrets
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
case $sortie in *"[OK]"*) ;; *) fail "write memory not confirmed" ;; esac
ok 5 "enable secret${utilisateur:+ and user $utilisateur} saved"

# 6. Normal boot
case $plateforme in
routeur)
	case $(cmd "show version | include register") in
	*0x2102*) ok 6 "config-register 0x2102 at the next boot" ;;
	*) fail "config-register not back to 0x2102: fix it before any reload" ;;
	esac
	;;
catalyst-9000) ok 6 "boot on the startup-config restored" ;;
catalyst-classique) ok 6 "config.text put back" ;;
esac
