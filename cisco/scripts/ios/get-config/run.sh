#!/bin/sh
# Get the configuration (Cisco IOS / IOS-XE): running-config, startup-config
# and show version, sent to the hub as files (relais_deposer; the two
# configurations as typed deposits, kept in the history of the device).
# Read-only. Role sauvegarde-config: also launched by the hub, without a
# credential on a console that asks for no login.
set -eu
LC_ALL=C
export LC_ALL
exec 3>&1
. "${RELAIS_AIDE:?RELAIS_AIDE missing: helper library not found}"

current=1
ok() { echo "@etape $1 ok ${2:-}" >&3; current=$(($1 + 1)); }
fail() { echo "@etape $current ko $*" >&3; echo "$*" >&2; exit 1; }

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

# cmd_raw LINE [TIMEOUT] : like cmd, output kept as the device sent it (a
# configuration written to a file); never print it on the standard output.
cmd_raw() {
	relais_envoyer "$1"
	_r=$(relais_attendre_invite '[>#] *$' "${2:-60}") || fail "no answer from the device to « $1 »"
	printf '%s\n' "$_r" | sed 1d
}

# capture COMMAND FILE : writes the output of COMMAND to FILE, without the
# prompt (last line) nor the « Building configuration... » banner; fails if
# the device refuses the command.
capture() {
	_c=$(cmd_raw "$1" 180)
	printf '%s\n' "$_c" | sed -e '$d' -e '/^Building configuration\.\.\./d' >"$2"
	if grep -q -e '^% Invalid input' -e '^% Incomplete command' -e '^% Ambiguous command' "$2"; then
		fail "$1 refused by the device (privileged mode needed: check the enable secret of the credential)"
	fi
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

# 1. Device
connect_device
cmd "terminal length 0" >/dev/null
ok 1

# 2. running-config (the files are written in the run folder)
date=$(date +%Y%m%d-%H%M)
capture "show running-config" running.tmp
grep -q '^end$' running.tmp || fail "running-config incomplete (no « end » line)"
hote=$(awk '$1 == "hostname" {print $2; exit}' running.tmp | tr -cd 'A-Za-z0-9._-')
hote=${hote:-device}
mv running.tmp "$hote-$date-running.cfg"
ok 2 "$hote, $(wc -l <"$hote-$date-running.cfg" | tr -d ' ') lines"

# 3. startup-config (may not exist on a new device)
capture "show startup-config" startup.tmp
if grep -q -e 'not present' -e 'No such file' startup.tmp; then
	startup=
	ok 3 "no startup-config on the device"
else
	startup=$hote-$date-startup.cfg
	mv startup.tmp "$startup"
	ok 3 "$(wc -l <"$startup" | tr -d ' ') lines"
fi

# 4. show version
capture "show version" "$hote-$date-version.txt"
version=$(grep -m1 'Version' "$hote-$date-version.txt" | sed -n 's/.*Version \([^ ,]*\).*/\1/p')
device_line "$hote-$date-version.txt"
ok 4 "${version:-version not found}"

# 5. To the hub
relais_deposer --type running "$hote-$date-running.cfg" || fail "cannot send $hote-$date-running.cfg to the hub"
echo "Sent: $hote-$date-running.cfg"
if [ -n "$startup" ]; then
	relais_deposer --type startup "$startup" || fail "cannot send $startup to the hub"
	echo "Sent: $startup"
fi
relais_deposer "$hote-$date-version.txt" || fail "cannot send $hote-$date-version.txt to the hub"
echo "Sent: $hote-$date-version.txt"
ok 5 "$hote-$date-*"
