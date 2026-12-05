#!/bin/sh
# Factory reset (Cisco IOS / IOS-XE, console): write erase, vlan.dat, reload,
# after confirmation by the device name.
set -eu
LC_ALL=C
export LC_ALL
exec 3>&1
. "${RELAIS_AIDE:?RELAIS_AIDE missing: helper library not found}"

current=1
ok() { echo "@etape $1 ok ${2:-}" >&3; current=$(($1 + 1)); }
fail() { echo "@etape $current ko $*" >&3; echo "$*" >&2; exit 1; }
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

# recharger : confirmed reload, without saving the running-config.
recharger() {
	relais_envoyer "reload"
	while :; do
		_m=$(relais_attendre_invite '(\[yes/no\]:?|\[confirm\]|[>#]) *$' 60) || fail "no reload confirmation prompt"
		case $_m in
		*'[yes/no]'*) relais_envoyer "no" ;;
		*'[confirm]'*)
			relais_envoyer ""
			return 0
			;;
		*) fail "reload refused by the device" ;;
		esac
	done
}


# 1
nom=$(safe_text "device name" "${RELAIS_PARAM_HOSTNAME:-}" 63 name)
[ -n "$nom" ] || fail "type the device name again to confirm"
case $RELAIS_CONNEXION in console:*) ;; *) fail "factory reset only through the console" ;; esac
ok 1

# 2. The typed name must be the name of the connected device
relais_connect acces || fail "cannot connect to the device ($RELAIS_CONNEXION)"
cmd "terminal length 0" >/dev/null
actuel=$(cmd "show running-config | include ^hostname" | awk '$1 == "hostname" {print $2; exit}' | tr -cd 'A-Za-z0-9._-')
[ "$actuel" = "$nom" ] || fail "the typed name ($nom) is not the name of the connected device (${actuel:-unknown}): nothing erased"
ok 2 "$actuel"

# 3. write erase
relais_envoyer "write erase"
relais_attendre_invite '\[confirm\] *$' 60 >/dev/null || fail "no write erase confirmation prompt"
relais_envoyer ""
sortie=$(relais_attendre_invite '[>#] *$' 300) || fail "erase did not finish"
case $sortie in
*"%Error"*) fail "erase refused: $(printf '%s\n' "$sortie" | grep -m1 '%Error')" ;;
*complete* | *"[OK]"*) ;;
*) fail "erase not confirmed by the device" ;;
esac
ok 3

# 4. vlan.dat
if is_true "${RELAIS_PARAM_VLAN_DAT:-true}"; then
	case $(cmd "dir flash:vlan.dat") in
	*"No such file"* | *"%Error"* | *"% Invalid"*) ok 4 "no vlan.dat" ;;
	*)
		sortie=$(cmd "delete /force flash:vlan.dat")
		case $sortie in *"%Error"*) fail "deletion of vlan.dat refused" ;; esac
		ok 4 "vlan.dat deleted"
		;;
	esac
else
	ok 4 "vlan.dat kept"
fi

# 5
recharger
ok 5 "reload started, the device comes back without configuration"
