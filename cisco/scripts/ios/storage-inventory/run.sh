#!/bin/sh
# Storage inventory (Cisco IOS / IOS-XE): free space and files of the flash
# holding the running image, for the hub (@stockage, @fichier), each file in
# service, inactive or other; deletes the inactive files the hub names
# (supprimer), never another one. Role inventaire-stockage: launched by the
# hub without a credential, on a console that asks for no login.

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

# last_line TEXT : last non-empty line of TEXT.
last_line() { printf '%s\n' "$1" | awk 'NF {l = $0} END {print l}'; }

# connect_device : opens the session and reaches the privileged prompt.
# With the credential « acces »: relais_connect acces. Without it (automatic
# reads from the hub carry no credential): console or telnet only, on a line
# that asks for no login; a login or enable password prompt fails at once,
# with no retry.
connect_device() {
	if [ -n "${RELAIS_ACCES_USER:-}${RELAIS_ACCES_PASS:-}" ]; then
		relais_connect acces || fail "cannot connect to the device ($RELAIS_CONNEXION)"
		return
	fi
	case $RELAIS_CONNEXION in
	ssh:*) fail "no credential: SSH needs one (choose a credential, or read the device on its console)" ;;
	esac
	relais_connect || fail "cannot connect to the device ($RELAIS_CONNEXION)"
	relais_envoyer ""
	_p=$(relais_attendre_invite '([Uu]sername|[Pp]assword|[Ll]ogin): *$|[>#] *$' 30) ||
		fail "no prompt from the device on $RELAIS_CONNEXION"
	case $(last_line "$_p") in
	*[Uu]sername:* | *[Pp]assword:* | *[Ll]ogin:*)
		fail "the device asks for a login on $RELAIS_CONNEXION: run again with a credential (automatic reads carry none)"
		;;
	*'(config'*'#'*) cmd "end" >/dev/null ;;
	*'>'*)
		relais_envoyer "enable"
		_p=$(relais_attendre_invite '[Pp]assword: *$|[>#] *$' 30) || fail "no answer from the device to « enable »"
		case $(last_line "$_p") in
		*'#'*) ;;
		*[Pp]assword:*) fail "enable asks for a password on $RELAIS_CONNEXION: run again with a credential (automatic reads carry none)" ;;
		*) fail "enable refused by the device" ;;
		esac
		;;
	esac
}

# device_line FILE : the @equipement line (structured line read by the hub)
# from the show version in FILE: serial number, host name, model, version,
# platform (prefix of the running image: c2960x, cat9k_iosxe), ROMMON,
# address (SSH or telnet) and mode (install: packages.conf).
device_line() {
	case $RELAIS_CONNEXION in
	ssh:* | telnet:*) _a=${RELAIS_CONNEXION#*:} ;;
	*) _a= ;;
	esac
	awk -v adresse="$_a" '
		function q(v) { gsub(/\\/, "\\\\", v); gsub(/"/, "\\\"", v); return "\"" v "\"" }
		function champ(k, v) { if (v != "") l = l " " k "=" q(v) }
		/ uptime is / && nom == "" { nom = $1 }
		/^Cisco IOS XE Software, Version / && version == "" { version = $NF }
		/^Cisco IOS Software/ {
			if (version == "" && match($0, /Version [^ ,]+/)) version = substr($0, RSTART + 8, RLENGTH - 8)
			if (match($0, /\([A-Z0-9_]+\), Version/)) logiciel = tolower(substr($0, RSTART + 1, RLENGTH - 11))
		}
		/^Model [Nn]umber *:/ { m = $0; sub(/^[^:]*: */, "", m); modele = m }
		/^[Cc]isco [^ ]+ .*([Pp]rocessor|bytes of memory)/ && proc == "" { proc = $2 }
		/^System [Ss]erial [Nn]umber *:/ { s = $0; sub(/^[^:]*: */, "", s); serie = s }
		/^Processor board ID / && carte == "" { carte = $4 }
		/^System image file is "/ { i = $0; sub(/^[^"]*"/, "", i); sub(/".*/, "", i); image = i }
		/^Installation mode is INSTALL/ || /[ \t]INSTALL[ \t]*$/ { install = 1 }
		/^BOOTLDR:/ && match($0, /Version [^ ,]+/) { rommon = substr($0, RSTART + 8, RLENGTH - 8) }
		/^ROM: / && rom == "" && match($0, /[0-9]+\.[0-9]+[0-9A-Za-z.()]*/) { rom = substr($0, RSTART, RLENGTH) }
		END {
			if (image ~ /packages\.conf$/) install = 1
			base = image; sub(/.*[:\/]/, "", base); sub(/[-.].*/, "", base)
			plateforme = install ? logiciel : tolower(base)
			mode = image == "" && !install ? "" : (install ? "install" : "bundle")
			l = "@equipement"
			champ("serie", serie != "" ? serie : carte)
			champ("nom", nom)
			champ("modele", modele != "" ? modele : proc)
			champ("version", version)
			champ("plateforme", plateforme)
			champ("rommon", rommon != "" ? rommon : rom)
			champ("adresse", adresse)
			champ("mode", mode)
			print l
		}
	' "$1"
}

# classify : « name size state » of every entry of the dir listing on the
# standard input. en_service: the running image, the images named by boot
# system or the BOOT variable ($PROTEGES), packages.conf; inactif: any other
# .bin or .tar file (an image that does not boot); autre: everything else
# (configuration, vlan.dat, folders, INSTALL packages left to
# install-cleanup).
classify() {
	awk '
		BEGIN { n = split(ENVIRON["PROTEGES"], a, "\n"); for (i = 1; i <= n; i++) if (a[i] != "") p[a[i]] = 1 }
		$1 ~ /^[0-9]+$/ && NF >= 4 && $3 ~ /^[0-9]+$/ {
			nom = $NF
			if (nom in p || nom == "packages.conf") etat = "en_service"
			else if ($2 !~ /^d/ && nom ~ /\.(bin|tar)$/) etat = "inactif"
			else etat = "autre"
			print nom, ($2 ~ /^d/ ? 0 : $3), etat
		}'
}

# read_flash : lists $fs into $liste (classify) and $total, $libre.
read_flash() {
	_dir=$(cmd "dir $fs" 120)
	total=$(printf '%s\n' "$_dir" | sed -n 's/^ *\([0-9][0-9]*\) bytes total.*/\1/p' | tail -n1)
	libre=$(printf '%s\n' "$_dir" | sed -n 's/.*(\([0-9][0-9]*\) bytes free).*/\1/p' | tail -n1)
	[ -n "$total" ] && [ -n "$libre" ] || fail "free space unreadable in dir $fs"
	liste=$(printf '%s\n' "$_dir" | classify)
}

# 1. Parameters and device. supprimer: paths « fs:name » separated by one
# space, as the hub sends them (only after an explicit agreement).
supprimer=$(safe_text "files to delete" "${RELAIS_PARAM_SUPPRIMER:-}" 2048 phrase)
for f in $supprimer; do
	case $f in
	[a-z0-9]*:?*) ;;
	*) fail "files to delete: « $f » is not a fs:name path" ;;
	esac
	_n=${f#*:}
	case ${f%%:*}$_n in *[!A-Za-z0-9._-]*) fail "files to delete: « $f » refused (letters, digits, . _ - only, no folder)" ;; esac
	case $_n in .* | *..*) fail "files to delete: « $f » refused" ;; esac
done
case $supprimer in *"  "* | " "* | *" ") fail "files to delete: one space between paths" ;; esac
connect_device
cmd "terminal length 0" >/dev/null
ok 1

# 2. Running image and boot list
cmd "show version" >version.txt
device_line version.txt
image=$(sed -n 's/^System image file is "\([^"]*\)".*/\1/p' version.txt | head -n1)
[ -n "$image" ] || fail "running image not found in show version"
fs=${image%%:*}:
case $image in
*packages.conf) boot= ;;
*) boot=$(cmd "show running-config | include ^boot system"; cmd "show boot" | grep -i '^BOOT' || true) ;;
esac
PROTEGES=$(printf '%s\n%s\n' "$image" "$boot" | tr ';:/ ,' '\n\n\n\n\n')
export PROTEGES
ok 2 "$image"

# 3. Files
read_flash
ok 3 "$(printf '%s\n' "$liste" | grep -c . || true) item(s) in $fs, $libre bytes free"

# 4. Deletion of inactive files, all checked before the first one goes.
if [ -n "$supprimer" ]; then
	for f in $supprimer; do
		[ "${f%%:*}:" = "$fs" ] || fail "$f: not in $fs, nothing deleted"
		printf '%s\n' "$liste" | awk -v n="${f#*:}" '$1 == n && $3 == "inactif" {t = 1} END {exit !t}' ||
			fail "$f: not inactive (in service, in the boot list, not an image or absent), nothing deleted"
	done
	for f in $supprimer; do
		sortie=$(cmd "delete /force $f" 300)
		erreur=$(printf '%s\n' "$sortie" | grep -m1 '%Error' || true)
		[ -z "$erreur" ] || fail "deletion of $f refused: $erreur"
		echo "deleted: $f"
	done
	read_flash
	ok 4 "$(echo $supprimer | wc -w) file(s) deleted, $libre bytes free"
else
	ok 4 "nothing to delete"
fi

# For the hub: @stockage and @fichier, as the flash is now.
echo "@stockage fs=$fs total=$total libre=$libre"
printf '%s\n' "$liste" | awk -v fs="$fs" 'NF == 3 {
	n = $1; gsub(/\\/, "\\\\", n); gsub(/"/, "\\\"", n)
	print "@fichier fs=" fs " nom=\"" n "\" taille=" $2 " etat=" $3 }'
