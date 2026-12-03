#!/bin/sh
# Lance le validateur du catalogue puis tous les tests des scripts.
# Usage : sh tests/lancer.sh [slug…]
set -u
cd "$(dirname "$0")/.."
rate=0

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
