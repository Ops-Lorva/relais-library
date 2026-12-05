#!/bin/sh
# Flash cleanup (Cisco IOS / IOS-XE in BUNDLE mode): inactive images, deleted
# on confirmation. Without names, lists the candidates and deletes nothing.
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

# inactifs : « type name size » (type f or d) of the deletable images.
# Also sets fs (file system of the running image).
inactifs() {
	_v=$(cmd "show version")
	_img=$(printf '%s\n' "$_v" | sed -n 's/^System image file is "\([^"]*\)".*/\1/p' | head -n1)
	[ -n "$_img" ] || fail "running image not found in show version"
	case $_img in *.conf) fail "device in INSTALL mode ($_img): use install-cleanup (cisco/scripts/iosxe)" ;; esac
	fs=${_img%%:*}:
	_boot=$(cmd "show running-config | include ^boot system")
	_sboot=$(cmd "show boot" | grep -i '^BOOT' || true)
	PROTEGES=$(printf '%s\n%s\n%s\n' "$_img" "$_boot" "$_sboot" | tr ';:/ ,' '\n\n\n\n\n')
	export PROTEGES
	cmd "dir $fs" | awk '
		BEGIN { n = split(ENVIRON["PROTEGES"], a, "\n"); for (i = 1; i <= n; i++) if (a[i] != "") p[a[i]] = 1 }
		$1 ~ /^[0-9]+$/ && NF >= 4 {
			nom = $NF
			if (nom in p) next
			if ($2 ~ /^d/) { if (nom ~ /(-mz\.|universalk9|lanbase|ipbase|ipservices)/) print "d", nom, $3 }
			else if (nom ~ /\.(bin|tar|pkg)$/) print "f", nom, $3
		}'
}

[ "${1:-}" != "--lister" ] || fail "no list: run without names to see the candidates"

fichiers=$(safe_text "images to delete" "${RELAIS_PARAM_FICHIERS:-}" 512 phrase)
choisis=$(ports "$fichiers")

# 1
relais_connect acces || fail "cannot connect to the device ($RELAIS_CONNEXION)"
cmd "terminal length 0" >/dev/null
ok 1

# 2
fs=
liste=$(inactifs)
fs=$(cmd "show version" | sed -n 's/^System image file is "\([^:"]*:\).*/\1/p' | head -n1)
for f in $choisis; do
	printf '%s\n' "$liste" | awk -v f="$f" '$2 == f {t = 1} END {exit !t}' ||
		fail "$f: protected file or not in the list of inactive images, nothing deleted"
done
ok 2 "$(printf '%s\n' "$liste" | grep -c . || true) inactive image(s) in $fs"

# 3. Without names: the candidates, nothing deleted
if [ -z "$choisis" ]; then
	printf '%s\n' "$liste" | awk 'NF == 3 {print "candidate: " $2 " (" $3 " bytes)"}'
	ok 3 "nothing named, nothing deleted: run again with the names to delete"
	exit 0
fi

# 3
if ! is_true "${RELAIS_PARAM_CONFIRMER:-}"; then
	for f in $choisis; do echo "would be deleted: $fs$f"; done
	ok 3 "preview only: tick the confirmation to delete"
	exit 0
fi
for f in $choisis; do
	t=$(printf '%s\n' "$liste" | awk -v f="$f" '$2 == f {print $1; exit}')
	if [ "$t" = d ]; then
		sortie=$(cmd "delete /force /recursive $fs$f" 300)
	else
		sortie=$(cmd "delete /force $fs$f" 300)
	fi
	erreur=$(printf '%s\n' "$sortie" | grep -m1 '%Error' || true)
	[ -z "$erreur" ] || fail "deletion of $f refused: $erreur"
	echo "deleted: $fs$f"
done
libre=$(cmd "dir $fs" | sed -n 's/.*(\([0-9][0-9]*\) bytes free).*/\1/p' | tail -n1)
ok 3 "$(echo $choisis | wc -w) item(s) deleted, ${libre:-?} bytes free"
