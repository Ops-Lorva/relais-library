#!/bin/sh
# Lance le validateur du catalogue puis tous les tests des scripts.
# Usage : sh tests/lancer.sh [slug…]
#         RELAIS_AIDE=reelle [RELAIS_DEPOT=../Relais] sh tests/lancer.sh [slug…]
# Par défaut, les scripts lisent la bibliothèque d'aide factice
# (tests/aide-factice.sh) ; avec RELAIS_AIDE=reelle, la vraie relais.sh du
# dépôt Relais, qui appelle un faux relais-agent (tests/faux-agent).
set -u
cd "$(dirname "$0")/.."
rate=0

if [ "${RELAIS_AIDE:-}" = reelle ]; then
	depot=${RELAIS_DEPOT:-../Relais}
	RELAIS_DEPOT=$(cd "$depot" 2>/dev/null && pwd) || {
		echo "RELAIS_AIDE=reelle : dépôt Relais introuvable (RELAIS_DEPOT=$depot)" >&2
		exit 1
	}
	export RELAIS_DEPOT
	echo "== bibliothèque d'aide : $RELAIS_DEPOT/deploy/aide/relais.sh (réelle)"
else
	echo "== bibliothèque d'aide : tests/aide-factice.sh (factice)"
fi

echo "== validateur"
python3 tools/verifier.py . || rate=$((rate + 1))

if [ $# -gt 0 ]; then
	liste=
	for s in "$@"; do liste="$liste tests/$s.sh"; done
else
	liste=$(ls tests/*.sh | grep -v -e '/aide-factice.sh$' -e '/outils.sh$' -e '/lancer.sh$')
fi
for t in $liste; do
	echo "== $(basename "$t" .sh)"
	sh "$t" || rate=$((rate + 1))
done

if [ "$rate" -ne 0 ]; then
	echo "ÉCHEC : $rate fichier(s) de test en erreur"
	exit 1
fi
echo "Tout est vert."
