# Tests des configurations types (<constructeur>/configs/) : ASCII seul, fin par « end »,
# adresses d'exemple RFC 5737 (ou masques), aucun secret actif.
. "$(dirname "$0")/outils.sh"

for nom in cisco/configs/ios/access-switch-base cisco/configs/ios/core-switch-base cisco/configs/router/isr-router-base; do
	[ -f "$RACINE/$nom/fichier.yaml" ] || { echo "ÉCHEC configuration type absente : $nom"; ECHECS=$((ECHECS + 1)); }
done

for y in $(find "$RACINE" -path "$RACINE/.git" -prune -o -name fichier.yaml -print | sort); do
	d=$(dirname "$y")
	f=$d/$(sed -n 's/^fichier: *//p' "$y")
	cas "${d#"$RACINE"/}"
	: >"$FAUX_DIR/sortie"
	[ -f "$f" ] || { faute "fichier absent : $f"; continue; }
	! LC_ALL=C grep -q '[^ -~]' "$f" || faute "caractère hors ASCII ou tabulation : $(LC_ALL=C grep -n '[^ -~]' "$f" | head -n1)"
	[ "$(awk 'NF {l = $0} END {print l}' "$f")" = end ] || faute "dernière ligne autre que « end »"
	ips=$(grep -v '^ *!' "$f" | grep -oE '([0-9]{1,3}\.){3}[0-9]{1,3}' | sort -u)
	for ip in $ips; do
		case $ip in
		192.0.2.* | 198.51.100.* | 203.0.113.*) ;;
		255.* | 0.0.0.* | 0.0.0.0) ;;
		*) faute "adresse hors RFC 5737 : $ip" ;;
		esac
	done
	! grep -qE '^ *(enable (secret|password)|username .* (secret|password)) ' "$f" || faute "secret actif dans le modèle"
	! grep -q '^ *snmp-server community' "$f" || faute "community SNMP dans le modèle"
done

termine
