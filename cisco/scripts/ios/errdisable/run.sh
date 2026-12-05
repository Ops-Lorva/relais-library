#!/bin/sh
# Err-disabled ports (Catalyst IOS / IOS-XE): status, back in service,
# automatic recovery. « run.sh --lister ports » lists the blocked ports.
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

# save_config : write memory if the box is ticked; returns the outcome.
# Call: msg=$(save_config) then ok N "$msg".
save_config() {
	if is_true "${RELAIS_PARAM_ENREGISTRER:-}"; then
		_s=$(cmd "write memory" 120)
		case $_s in *"[OK]"*) ;; *) fail "write memory not confirmed" ;; esac
		echo "saved"
	else
		echo "not saved (write memory still to do)"
	fi
}

# ports LIST : values separated by spaces (several choices, as Relais
# passes them) or commas, one per line, checked.
ports() {
	case $1 in *[!A-Za-z0-9/.:,\ -]*) fail "invalid port list" ;; esac
	printf '%s\n' "$1" | tr ', ' '\n\n' | while read -r _p; do
		[ -n "$_p" ] || continue
		case $_p in *[!A-Za-z0-9/.:-]*) fail "invalid port name" ;; esac
		[ "${#_p}" -le 48 ] || fail "port name too long"
		echo "$_p"
	done
}

# bloques : « port cause » for each err-disabled port.
bloques() {
	cmd "show interfaces status err-disabled" | awk '
		{ for (i = 2; i <= NF; i++) if ($i == "err-disabled") { print $1, $(i + 1); break } }'
}

if [ "${1:-}" = "--lister" ]; then
	[ "${2:-}" = ports ] || fail "unknown list: ${2:-}"
	relais_connect acces || fail "cannot connect to the device ($RELAIS_CONNEXION)"
	cmd "terminal length 0" >/dev/null
	bloques | while read -r p c; do
		printf '{"valeur":"%s","libelle":"%s — %s"}\n' "$p" "$p" "$c"
	done
	exit 0
fi

action=${RELAIS_PARAM_ACTION:-etat}
intervalle=$(safe_number interval "${RELAIS_PARAM_INTERVALLE:-300}" 30 86400)
case $action in etat | reactiver | recuperation_auto) ;; *) fail "unknown action: $action" ;; esac
case $intervalle in '' | *[!0-9]*) fail "invalid interval: $intervalle" ;; esac

# 1
relais_connect acces || fail "cannot connect to the device ($RELAIS_CONNEXION)"
cmd "terminal length 0" >/dev/null
ok 1

# 2
liste=$(bloques)
printf '%s\n' "$liste" | sed '/^$/d'
n=$(printf '%s\n' "$liste" | sed '/^$/d' | wc -l | tr -d ' ')
ok 2 "$n err-disabled port(s)"

# 3
case $action in
etat)
	cmd "show errdisable recovery"
	ok 3 "status shown"
	ok 4 "nothing to save"
	exit 0
	;;
reactiver)
	ports=$(ports "${RELAIS_PARAM_PORTS:-}")
	[ -n "$ports" ] || fail "no port chosen"
	for p in $ports; do
		cause=$(printf '%s\n' "$liste" | awk -v p="$p" '$1 == p {print $2}')
		[ -n "$cause" ] || fail "$p is not err-disabled"
		echo "$p : cause $cause"
	done
	for p in $ports; do
		conf "configure terminal"
		conf "interface $p"
		conf "shutdown"
		conf "no shutdown"
		conf "end"
	done
	ok 3 "port(s) back in service; if the cause persists, they go down again"
	;;
recuperation_auto)
	causes=$(printf '%s\n' "${RELAIS_PARAM_CAUSES:-}" | tr ',' ' ')
	[ -n "$causes" ] || fail "no cause chosen"
	conf "configure terminal"
	for c in $causes; do
		case $c in *[!a-z0-9-]*) fail "invalid cause: $c" ;; esac
		conf "errdisable recovery cause $c"
	done
	conf "errdisable recovery interval $intervalle"
	conf "end"
	ok 3 "automatic recovery after $intervalle s: $causes"
	;;
esac

# 4
msg=$(save_config)
ok 4 "$msg"
