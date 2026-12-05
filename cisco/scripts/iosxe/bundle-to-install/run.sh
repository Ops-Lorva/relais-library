#!/bin/sh
# BUNDLE to INSTALL mode (Catalyst 9000, IOS-XE) with the running image.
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

# installer COMMAND ANSWER : install command, answers ANSWER (y or n) to
# « [y/n] », returns the output up to SUCCESS, FAILED or the prompt.
installer() {
	relais_envoyer "$1"
	_tout=
	while :; do
		_m=$(relais_attendre_invite '(\[y/n\]|SUCCESS: install_[a-z_]+.*|FAILED: .*|[>#]) *$' 5400) ||
			fail "no end to « $1 »"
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

# retour : after a reload, closes the dead session (one session per run:
# relais_connect refuses a second one) and reconnects as soon as the device
# answers.
retour() {
	relais_fin 2>/dev/null || true
	_i=0
	while :; do
		sleep "${RETOUR_PAUSE:-30}"
		if relais_connect acces 2>/dev/null; then break; fi
		_i=$((_i + 1))
		[ "$_i" -lt "${RETOUR_ESSAIS:-60}" ] || fail "the device did not come back after the reload: check on the console"
	done
	cmd "terminal length 0" >/dev/null
}

# 1
is_true "${RELAIS_PARAM_CONFIRMER:-}" || fail "confirmation missing: the device will reload"
ok 1

# 2. BUNDLE mode on a Catalyst 9000
relais_connect acces || fail "cannot connect to the device ($RELAIS_CONNEXION)"
cmd "terminal length 0" >/dev/null
version=$(cmd "show version")
actuelle=$(printf '%s\n' "$version" | sed -n 's/^System image file is "\([^"]*\)".*/\1/p' | head -n1)
case $actuelle in
*packages.conf) fail "already in INSTALL mode ($actuelle)" ;;
*.bin) ;;
*) fail "unreadable running image: ${actuelle:-unknown}" ;;
esac
printf '%s\n' "$version" | grep -q '(CAT9K' || fail "Catalyst 9000 only: the procedure differs on this platform"
fs=${actuelle%%:*}:
bin=${actuelle##*[:/]}
ok 2 "$actuelle"

# 3. Space: at least the size of the .bin for the packages
liste=$(cmd "dir $fs")
libre=$(printf '%s\n' "$liste" | sed -n 's/.*(\([0-9][0-9]*\) bytes free).*/\1/p' | tail -n1)
taille=$(printf '%s\n' "$liste" | awk -v n="$bin" '$NF == n {print $3; exit}')
[ -n "$libre" ] && [ -n "$taille" ] || fail "free space or size of $bin unreadable in dir $fs"
[ "$libre" -ge "$taille" ] || fail "not enough space in $fs: $libre bytes free, $taille needed"
ok 3 "$libre bytes free"

# 4
sortie=$(cmd "write memory" 120)
case $sortie in *"[OK]"*) ;; *) fail "write memory not confirmed" ;; esac
ok 4

# 5. Conversion (reload at the end)
sortie=$(installer "install add file $fs$bin activate commit" y)
printf '%s\n' "$sortie"
echoue=$(printf '%s\n' "$sortie" | grep -m1 'FAILED' || true)
[ -z "$echoue" ] || fail "conversion refused: $echoue"
case $sortie in *"SUCCESS: install_add_activate_commit"*) ;; *) fail "conversion not confirmed (no SUCCESS)" ;; esac
ok 5

# 6. Back
retour
apres=$(cmd "show version" | sed -n 's/^System image file is "\([^"]*\)".*/\1/p' | head -n1)
case $apres in
*packages.conf) ok 6 "booted on $apres" ;;
*) fail "still booted on $apres: set boot system $fs""packages.conf, write memory, then reload" ;;
esac
