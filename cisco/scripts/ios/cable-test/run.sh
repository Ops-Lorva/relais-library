#!/bin/sh
# TDR cable test (Catalyst IOS / IOS-XE): runs the test and explains the
# state of each pair.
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

# 1
port=$(ports "${RELAIS_PARAM_PORT:-}")
[ -n "$port" ] || fail "no port chosen"
[ "$(printf '%s\n' "$port" | wc -l)" -eq 1 ] || fail "one port at a time"
is_true "${RELAIS_PARAM_CONFIRMER:-}" || fail "confirmation missing: the port link may drop during the test"
ok 1 "$port"

# 2
relais_connect acces || fail "cannot connect to the device ($RELAIS_CONNEXION)"
cmd "terminal length 0" >/dev/null
sortie=$(cmd "test cable-diagnostics tdr interface $port")
erreur=$(printf '%s\n' "$sortie" | grep -m1 '^%' || true)
[ -z "$erreur" ] || fail "test refused: $erreur"
ok 2

# 3. Reading (the test takes a few seconds)
essai=0
while :; do
	sleep "${TDR_ATTENTE:-8}"
	res=$(cmd "show cable-diagnostics tdr interface $port")
	case $res in
	*"in progress"* | *"Not Completed"* | *"Not completed"*)
		essai=$((essai + 1))
		[ "$essai" -lt 5 ] || fail "TDR test still running after 5 readings"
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
[ -n "$paires" ] || fail "unreadable TDR result"
defauts=0
ouvertes0=0
while read -r p l s; do
	case $s in
	Normal*) echo "Paire $p : bonne" ;;
	Open*)
		echo "Pair $p: open at about $l m (cut, or nothing plugged at the far end)"
		defauts=$((defauts + 1))
		[ "$l" != 0 ] || ouvertes0=$((ouvertes0 + 1))
		;;
	Short*)
		echo "Pair $p: short circuit at about $l m"
		defauts=$((defauts + 1))
		;;
	Imped*)
		echo "Pair $p: impedance mismatch at about $l m (damaged connector or cable)"
		defauts=$((defauts + 1))
		;;
	*)
		echo "Pair $p: state « $s »"
		defauts=$((defauts + 1))
		;;
	esac
done <<FIN
$paires
FIN
if [ "$ouvertes0" -eq 4 ]; then
	ok 3 "4 pairs open right next to the port: nothing plugged at the far end, or cable cut at the port"
else
	ok 3 "$defauts faulty pair(s)"
fi
