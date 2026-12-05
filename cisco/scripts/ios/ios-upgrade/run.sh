#!/bin/sh
# Assisted IOS upgrade (Cisco IOS / IOS-XE in BUNDLE mode), for a client
# operation prepared on the hub: every guard is checked again here, then the
# configuration is saved to the hub, the image copied from the box and
# checked (verify /md5), boot system set (new image first, running one
# second), the device reloaded and its version checked on return. A device
# that does not come back in time raises an @alerte line.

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

# cmd_raw LINE [TIMEOUT] : like cmd, output kept as the device sent it (a
# configuration written to a file); never print it on the standard output.
cmd_raw() {
	relais_envoyer "$1"
	_r=$(relais_attendre_invite '[>#] *$' "${2:-60}") || fail "no answer from the device to « $1 »"
	printf '%s\n' "$_r" | sed 1d
}

# conf LINE : configuration line; refused → failure.
conf() {
	_s=$(cmd "$1")
	case $_s in
	*"% Invalid input"* | *"% Incomplete command"* | *"% Ambiguous command"*) fail "command refused by the device: $1" ;;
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

# box_address : address of the box as seen from the device (given, or found
# by relais_ip_vers). Every address of the device is announced with
# relais_ip_vers, even when the box address is given: the box only accepts a
# TFTP upload during the run, and from an announced address (on the console,
# without one, a single upload within 5 minutes).
box_address() {
	_ip=$(safe_text "box address" "${RELAIS_PARAM_IP_BOITIER:-}" 15 ip)
	case $RELAIS_CONNEXION in
	console:*)
		_eq=$(cmd "show ip interface brief" |
			awk '$2 ~ /^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$/ && $5 == "up" && $6 == "up" {print $2}' | head -n 8)
		if [ -z "$_eq" ]; then
			[ -n "$_ip" ] || fail "no active IP address on the device: TFTP/HTTP copy from the box impossible"
			echo "$_ip"
			return
		fi
		;;
	*) _eq=${RELAIS_CONNEXION#*:} ;;
	esac
	_vu=
	for _a in $_eq; do
		_b=$(relais_ip_vers "$_a") || continue
		[ -n "$_vu" ] || _vu=$_b
	done
	[ -n "$_ip$_vu" ] || fail "no route from the box to the device: TFTP/HTTP copy from the box impossible"
	echo "${_ip:-$_vu}"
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

# prefixe NAME : platform of an image (c2960x, isr4300, cat4500e…).
prefixe() { printf '%s\n' "${1##*[:/]}" | sed 's/[-.].*//' | tr 'A-Z' 'a-z'; }

# version_ge A B : version A is at least B. The numbers are compared in
# order (« 15.2(7r)E1 » → 15 2 7 1), a bracketed tail (« [FC2] ») ignored.
version_ge() {
	printf '%s\n%s\n' "$1" "$2" | sed 's/\[.*//' | tr -c '0-9\n' ' ' | awk '
		NR == 1 { na = split($0, a, " ") }
		NR == 2 { nb = split($0, b, " ") }
		END {
			for (i = 1; i <= (na > nb ? na : nb); i++) if (a[i] + 0 != b[i] + 0) exit !(a[i] + 0 > b[i] + 0)
			exit 0
		}'
}

# rommon_table IMAGE : minimum ROMMON for IMAGE from rommon-min.txt, next to
# this script (« <ERE of the image name> <minimum ROMMON> » per line, the
# last matching line wins); nothing if no line matches.
rommon_table() {
	_t=$(dirname "$0")/rommon-min.txt
	[ -f "$_t" ] || return 0
	awk -v i="$1" '!/^#/ && NF >= 2 && i ~ $1 { m = $2 } END { if (m != "") print m }' "$_t"
}

# classify : « name size state » of every entry of the dir listing on the
# standard input. en_service: the running image, the images named by boot
# system or the BOOT variable ($PROTEGES), packages.conf; inactif: any other
# .bin or .tar file; autre: everything else.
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

# free_space LISTING : bytes free in a dir listing.
free_space() { printf '%s\n' "$1" | sed -n 's/.*(\([0-9][0-9]*\) bytes free).*/\1/p' | tail -n1; }

# not_back : the device did not come back in time: @alerte for the hub,
# then failure. Nothing else can be done from here.
not_back() {
	echo "@alerte niveau=critique message=\"device not back $delai min after the reload on $image: check it on the console\""
	fail "device not back $delai min after the reload on $image: check it on the console"
}

# 1. Parameters (prepared on the hub: image, hash and size from the library)
image=$(safe_text "image name" "${RELAIS_PARAM_IMAGE:-}" 128 name)
md5=$(safe_text "empreinte MD5" "${RELAIS_PARAM_IMAGE_MD5:-}" 32 hex)
taille=$(safe_number size "${RELAIS_PARAM_IMAGE_TAILLE:-}" 1 999999999999)
protocole=${RELAIS_PARAM_PROTOCOLE:-http}
delai=$(safe_number "return delay" "${RELAIS_PARAM_DELAI_RETOUR:-}" 5 120)
delai=${delai:-20}
modeles=$(safe_text "models" "${RELAIS_PARAM_MODELES:-}" 512 phrase)
rommon_min=$(safe_text "minimum ROMMON" "${RELAIS_PARAM_ROMMON_MIN:-}" 32 phrase)
[ -n "$image" ] || fail "no image chosen"
[ "${#md5}" -eq 32 ] || fail "MD5 hash of the image missing: the copy cannot be checked"
[ -n "$taille" ] || fail "image size unknown"
case $protocole in tftp | http) ;; *) fail "unknown protocol: $protocole" ;; esac
[ -n "$rommon_min" ] || rommon_min=$(rommon_table "$image")
ok 1 "$image ($taille bytes)"

# 2. Device and guards: BUNDLE mode, single switch, single supervisor,
# platform and model of the image, ROMMON. Any doubt is a refusal.
connect_device
cmd "terminal length 0" >/dev/null
cmd "show version" >version.txt
device_line version.txt
actuelle=$(sed -n 's/^System image file is "\([^"]*\)".*/\1/p' version.txt | head -n1)
case $actuelle in
*.conf) fail "device in INSTALL mode ($actuelle): use ios-upgrade-install (cisco/scripts/iosxe)" ;;
esac
if grep -Eq '(Installation mode is INSTALL|[[:space:]]INSTALL[[:space:]]*$)' version.txt; then
	fail "device in INSTALL mode: use ios-upgrade-install (cisco/scripts/iosxe)"
fi
[ -n "$actuelle" ] || fail "running image not found in show version: platform unknown, upgrade refused"
membres=$(awk '
	/^Switch +Ports +Model/ { t = 1; next }
	t && /^\*? *[0-9]+ +[0-9]+ +[A-Za-z]/ { n++ }
	END { print n + 0 }' version.txt)
catalyst=non
[ "$membres" -eq 0 ] || catalyst=oui
[ "$membres" -le 1 ] || fail "stack of $membres switches: not handled by the assisted upgrade, a technician upgrades it"
redondance=$(cmd "show redundancy states" | grep -i 'peer state' || true)
case $redondance in
'' | *DISABLED*) ;;
*) fail "dual supervisor detected ($redondance): not handled by the assisted upgrade" ;;
esac
fs=${actuelle%%:*}:
nom_actuel=${actuelle##*[:/]}
[ "$image" != "$nom_actuel" ] || fail "$image is already the running image: nothing to do"
plateforme=$(prefixe "$nom_actuel")
if [ -z "$plateforme" ] || [ "$(prefixe "$image")" != "$plateforme" ]; then
	fail "image $image ($(prefixe "$image")) is not made for this platform (${plateforme:-unknown}): upgrade refused"
fi
modele=$(sed -n 's/^Model [Nn]umber *: *//p' version.txt | head -n1)
[ -n "$modele" ] || modele=$(awk '/^[Cc]isco [^ ]+ .*([Pp]rocessor|bytes of memory)/ {print $2; exit}' version.txt)
if [ -n "$modeles" ]; then
	[ -n "$modele" ] || fail "model unreadable in show version: cannot check it against the models of the image"
	printf '%s\n' "$modeles" | tr ',' '\n' | sed 's/^ *//; s/ *$//' | grep -qxF -- "$modele" ||
		fail "model $modele is not among the models of the image ($modeles): upgrade refused"
fi
rommon=$(awk '/^BOOTLDR:/ && match($0, /Version [^ ,]+/) { print substr($0, RSTART + 8, RLENGTH - 8); exit }' version.txt)
[ -n "$rommon" ] ||
	rommon=$(awk '/^ROM: / && match($0, /[0-9]+\.[0-9]+[0-9A-Za-z.()]*/) { print substr($0, RSTART, RLENGTH); exit }' version.txt)
if [ -n "$rommon_min" ]; then
	[ -n "$rommon" ] || fail "ROMMON version unreadable, $rommon_min needed by $image: upgrade refused"
	version_ge "$rommon" "$rommon_min" ||
		fail "ROMMON $rommon too old, $rommon_min needed by $image: upgrade refused (the ROMMON is never upgraded here)"
fi
ok 2 "${modele:-model not read}, $actuelle"

# 3. Configuration saved to the hub before any change
hote=$(awk '/ uptime is / {print $1; exit}' version.txt | tr -cd 'A-Za-z0-9._-')
sauvegarde="${hote:-device}-$(date +%Y%m%d-%H%M)-before-upgrade-running.cfg"
cmd_raw "show running-config" 180 | sed -e '$d' -e '/^Building configuration\.\.\./d' >"$sauvegarde"
if grep -q -e '^% Invalid input' -e '^% Incomplete command' "$sauvegarde" || ! grep -q '^end$' "$sauvegarde"; then
	fail "running-config unreadable: configuration not saved, nothing changed"
fi
relais_deposer --type running "$sauvegarde" || fail "configuration not saved to the hub: nothing changed"
ok 3 "$sauvegarde"

# 4. Space in flash; inactive images deleted only with the agreement of the
# operation (liberer_flash), never the running image nor the boot list.
boot=$(cmd "show running-config | include ^boot system"; cmd "show boot" | grep -i '^BOOT' || true)
PROTEGES=$(printf '%s\n%s\n%s\n' "$actuelle" "$image" "$boot" | tr ';:/ ,' '\n\n\n\n\n')
export PROTEGES
liste=$(cmd "dir $fs" 120)
libre=$(free_space "$liste")
[ -n "$libre" ] || fail "free space unreadable in dir $fs"
present=non
if printf '%s\n' "$liste" | awk -v n="$image" '$NF == n {t = 1} END {exit !t}'; then
	present=oui
	ok 4 "$image already in $fs, checking the hash"
elif [ "$libre" -ge "$taille" ]; then
	ok 4 "$libre bytes free in $fs"
else
	inactifs=$(printf '%s\n' "$liste" | classify | awk '$3 == "inactif" {print $2, $1}' | sort -rn)
	possible=$(printf '%s\n' "$inactifs" | awk -v l="$libre" '{l += $1} END {print l + 0}')
	is_true "${RELAIS_PARAM_LIBERER_FLASH:-}" ||
		fail "not enough space in $fs: $libre bytes free, $taille needed; deleting inactive images is not allowed by this operation (liberer_flash)"
	[ "$possible" -ge "$taille" ] ||
		fail "not enough space in $fs even without the inactive images: $possible bytes, $taille needed; nothing deleted"
	n=0
	while read -r o f; do
		[ -n "$f" ] || continue
		[ "$libre" -lt "$taille" ] || break
		sortie=$(cmd "delete /force $fs$f" 300)
		erreur=$(printf '%s\n' "$sortie" | grep -m1 '%Error' || true)
		[ -z "$erreur" ] || fail "deletion of $f refused: $erreur"
		echo "deleted: $fs$f"
		libre=$((libre + o))
		n=$((n + 1))
	done <<FIN
$inactifs
FIN
	libre=$(free_space "$(cmd "dir $fs" 120)")
	[ -n "$libre" ] && [ "$libre" -ge "$taille" ] || fail "not enough space in $fs after deleting $n inactive image(s): ${libre:-?} bytes free"
	ok 4 "$n inactive image(s) deleted, $libre bytes free"
fi

# 5. Copy and hash: verify /md5 must give the hash of the library
if [ "$present" = non ]; then
	ip=$(box_address)
	case $protocole in
	tftp) url="tftp://$ip/$image" ;;
	http) url="http://$ip:8069/$image" ;;
	esac
	sortie=$(dialog "copy $url $fs$image" "" 5400)
	erreur=$(printf '%s\n' "$sortie" | grep -m1 '%Error' || true)
	[ -z "$erreur" ] || fail "copy refused: $erreur"
	case $sortie in *"bytes copied"*) ;; *) fail "copy not confirmed by the device" ;; esac
fi
sortie=$(cmd "verify /md5 $fs$image $md5" 1800)
case $sortie in
*"%Error"* | *"Computed signature"*) fail "MD5 hash differs from the library: corrupted image, boot unchanged" ;;
*Verified*) ;;
*) fail "MD5 hash not confirmed by the device, boot unchanged" ;;
esac
ok 5 "$fs$image, MD5 $md5"

# 6. boot system: new image first, running image second
conf "configure terminal"
conf "no boot system"
if [ "$catalyst" = oui ]; then
	conf "boot system $fs$image;$actuelle"
else
	conf "boot system $fs$image"
	conf "boot system $actuelle"
fi
conf "end"
sortie=$(cmd "write memory" 120)
case $sortie in *"[OK]"*) ;; *) fail "write memory not confirmed: boot system to check before any reload" ;; esac
ok 6 "boot on $fs$image, then $actuelle"

# 7. Reload
relais_envoyer "reload"
while :; do
	_m=$(relais_attendre_invite '(\[yes/no\]:?|\[confirm\]|[>#]) *$' 60) || fail "no reload confirmation prompt"
	case $_m in
	*'[yes/no]'*) relais_envoyer "no" ;;
	*'[confirm]'*)
		relais_envoyer ""
		break
		;;
	*) fail "reload refused by the device" ;;
	esac
done
ok 7 "reload started, waiting up to $delai min"

# 8. Return: on the console, the boot is followed up to the prompt; over SSH
# or telnet, a new session is tried until the delay runs out.
case $RELAIS_CONNEXION in
console:*)
	_m=$(relais_attendre_invite 'RETURN to get started!? *$|([Uu]sername|[Pp]assword): *$|^[A-Za-z0-9._-]+[>#] *$' $((delai * 60))) || not_back
	case $(last_line "$_m") in
	*RETURN*)
		relais_envoyer ""
		_m=$(relais_attendre_invite '([Uu]sername|[Pp]assword): *$|^[A-Za-z0-9._-]+[>#] *$' 120) || not_back
		;;
	esac
	case $(last_line "$_m") in
	*[Uu]sername:* | *[Pp]assword:*)
		[ -n "${RELAIS_ACCES_USER:-}${RELAIS_ACCES_PASS:-}" ] ||
			fail "device back, but it asks for a login: version not checked (run again with a credential)"
		relais_console_login acces || fail "device back, but the credential is refused: version not checked"
		;;
	esac
	;;
*)
	relais_fin 2>/dev/null || true
	pause=${RETOUR_PAUSE:-30}
	essais=${RETOUR_ESSAIS:-$((delai * 60 / (pause > 0 ? pause : 1)))}
	i=0
	while :; do
		sleep "$pause"
		if [ -n "${RELAIS_ACCES_USER:-}${RELAIS_ACCES_PASS:-}" ]; then
			relais_connect acces 2>/dev/null && break
		else
			relais_connect 2>/dev/null && break
		fi
		i=$((i + 1))
		[ "$i" -lt "$essais" ] || not_back
	done
	;;
esac
cmd "terminal length 0" >/dev/null
cmd "show version" >retour.txt
device_line retour.txt
nouvelle=$(sed -n 's/^System image file is "\([^"]*\)".*/\1/p' retour.txt | head -n1)
case $nouvelle in
*[:/]"$image") ;;
*) fail "device back on ${nouvelle:-an unknown image}, not on $image: check boot system" ;;
esac
version=$(awk '/^Cisco IOS XE Software, Version / {print $NF; exit} /^Cisco IOS Software/ && match($0, /Version [^ ,]+/) {print substr($0, RSTART + 8, RLENGTH - 8); exit}' retour.txt)
ok 8 "back on $image, version ${version:-unknown}"
