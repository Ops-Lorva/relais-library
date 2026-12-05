#!/bin/sh
# Stack status (Catalyst IOS-XE / IOS): members, cables, priority and
# renumbering.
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

# oui CMD : command that asks « [y/n] », answers y.
oui() {
	relais_envoyer "$1"
	_m=$(relais_attendre_invite '(\[y/n\]\??( \[[yn]\]:)?|[>#]) *$' 60) || fail "no answer to « $1 »"
	case $_m in
	*'[y/n]'*)
		relais_envoyer "y"
		_m=$(relais_attendre_invite '[>#] *$' 60) || fail "no prompt after « $1 »"
		;;
	esac
	case $_m in *"% "* | *"%Error"*) fail "refused by the device: $(printf '%s\n' "$_m" | grep -m1 '%')" ;; esac
}

action=${RELAIS_PARAM_ACTION:-etat}
membre=$(safe_number member "${RELAIS_PARAM_MEMBRE:-}" 1 16)
priorite=$(safe_number priority "${RELAIS_PARAM_PRIORITE:-}" 1 15)
numero=$(safe_number "new number" "${RELAIS_PARAM_NOUVEAU_NUMERO:-}" 1 16)
case $action in
etat) ;;
priorite) [ -n "$membre" ] && [ -n "$priorite" ] || fail "member and priority must be chosen" ;;
renumeroter)
	[ -n "$membre" ] && [ -n "$numero" ] || fail "member and new number must be chosen"
	is_true "${RELAIS_PARAM_CONFIRMER:-}" || fail "confirmation missing for the renumbering"
	;;
*) fail "unknown action: $action" ;;
esac

# 1
relais_connect acces || fail "cannot connect to the device ($RELAIS_CONNEXION)"
cmd "terminal length 0" >/dev/null
ok 1

# 2. Members and cables
pile=$(cmd "show switch")
case $pile in *"% Invalid"*) fail "no stack on this device (show switch not available)" ;; esac
printf '%s\n' "$pile"
liste=$(printf '%s\n' "$pile" | awk '
	/^ ?\*?[0-9]+ +[A-Za-z]+ +[0-9a-fA-F]{4}\.[0-9a-fA-F]{4}\.[0-9a-fA-F]{4}/ {
		sub(/^ ?\*?/, ""); e = ""
		for (i = 6; i <= NF; i++) e = e (e == "" ? "" : " ") $i
		print $1 "|" $2 "|" $4 "|" e
	}')
n=$(printf '%s\n' "$liste" | grep -c '|' || true)
echo "$n member(s)"
printf '%s\n' "$liste" | awk -F'|' '$4 != "Ready" && $1 != "" {print "member " $1 ": " $4}'
ports=$(cmd "show switch stack-ports summary")
case $ports in *"% Invalid"* | *"% Incomplete"*) ports=$(cmd "show switch stack-ports") ;; esac
printf '%s\n' "$ports"
printf '%s\n' "$ports" | awk '$1 ~ /^[0-9]+\/[0-9]+$/ && $2 != "OK" {print "stack port " $1 " " $2}'
ok 2 "$n member(s)"

# 3
existe() { printf '%s\n' "$liste" | awk -F'|' -v m="$1" '$1 == m {t = 1} END {exit !t}'; }
case $action in
etat) ok 3 "status shown" ;;
priorite)
	existe "$membre" || fail "member $membre not in the stack"
	oui "switch $membre priority $priorite"
	ok 3 "member $membre at priority $priorite (applied at the next election)"
	;;
renumeroter)
	existe "$membre" || fail "member $membre not in the stack"
	! existe "$numero" || fail "number $numero is already taken in the stack"
	oui "switch $membre renumber $numero"
	ok 3 "member $membre renumbered $numero at the next boot: reload slot $membre to apply it"
	;;
esac
