# Tests du validateur provisoire tools/verifier.py, sur des catalogues
# construits à la volée.
. "$(dirname "$0")/outils.sh"

# catalogue : catalogue minimal valide dans $FAUX_DIR/cat.
catalogue() {
	C=$FAUX_DIR/cat
	mkdir -p "$C/scripts/cisco/ios/exemple" "$C/configs/cisco/ios/modele" "$C/tests"
	printf 'format: 1\nnom: Test\ndescription: Catalogue de test.\n' >"$C/relais-library.yaml"
	cat >"$C/scripts/cisco/ios/exemple/relais.yaml" <<'YAML'
nom: Exemple
description: Exemple.
version: 1.0.0
public: technicien
besoin: [equipement]
parametres:
  - id: acces
    type: identifiant
    libelle: Identifiant
  - id: vlan
    type: vlan
    libelle: VLAN
etapes:
  - Une
  - Deux
duree_max: 5m
executable: run.sh
YAML
	cat >"$C/scripts/cisco/ios/exemple/run.sh" <<'SH'
#!/bin/sh
relais_connect "$RELAIS_ACCES_USER"
echo "$RELAIS_PARAM_VLAN"
ok 1
ok 2
SH
	chmod +x "$C/scripts/cisco/ios/exemple/run.sh"
	: >"$C/tests/exemple.sh"
	printf 'nom: Modèle\nfichier: modele.cfg\ntype: config\ncompatibilite: [IOS]\nnotes: Note.\n' >"$C/configs/cisco/ios/modele/fichier.yaml"
	echo "hostname X" >"$C/configs/cisco/ios/modele/modele.cfg"
}

verifier() {
	CODE=0
	python3 "$RACINE/tools/verifier.py" "$FAUX_DIR/cat" >"$FAUX_DIR/sortie" 2>&1 || CODE=$?
}

cas "catalogue valide"
catalogue
verifier
reussi

cas "racine sans relais-library.yaml"
catalogue
mv "$C/relais-library.yaml" "$C/ancien.yaml"
verifier
echoue
sortie_contient "relais-library.yaml"

cas "manifeste : champs obligatoires"
catalogue
sed -i -e '/^nom:/d' -e 's/^public: .*/public: tous/' "$C/scripts/cisco/ios/exemple/relais.yaml"
verifier
echoue
sortie_contient "nom : absent"
sortie_contient "public"

cas "paramètre déclaré mais inutilisé"
catalogue
sed -i 's/RELAIS_PARAM_VLAN/RELAIS_PARAM_AUTRE/' "$C/scripts/cisco/ios/exemple/run.sh"
verifier
echoue
sortie_contient "vlan : déclaré mais jamais lu"
sortie_contient "RELAIS_PARAM_AUTRE : lu mais non déclaré"

cas "étape déclarée sans @etape"
catalogue
sed -i '/^ok 2$/d' "$C/scripts/cisco/ios/exemple/run.sh"
verifier
echoue
sortie_contient "étape 2"

cas "exécutable absent"
catalogue
mv "$C/scripts/cisco/ios/exemple/run.sh" "$C/scripts/cisco/ios/exemple/autre.sh"
verifier
echoue
sortie_contient "run.sh"

cas "script sans test"
catalogue
mv "$C/tests/exemple.sh" "$C/tests/autre.sh"
verifier
echoue
sortie_contient "tests/exemple.sh"

cas "configuration : fichier absent"
catalogue
mv "$C/configs/cisco/ios/modele/modele.cfg" "$C/configs/cisco/ios/modele/x.cfg"
verifier
echoue
sortie_contient "modele.cfg"

cas "champ inconnu"
catalogue
echo "dure_max: 5m" >>"$C/scripts/cisco/ios/exemple/relais.yaml"
verifier
echoue
sortie_contient "dure_max"

# secret CODE : ajoute un paramètre mot_de_passe « mdp » et CODE au script.
secret() {
	catalogue
	cat >>"$C/scripts/cisco/ios/exemple/relais.yaml" <<'YAML'
YAML
	sed -i 's/^etapes:$/  - id: mdp\n    type: mot_de_passe\n    libelle: Secret\netapes:/' "$C/scripts/cisco/ios/exemple/relais.yaml"
	printf 'mdp=${RELAIS_PARAM_MDP:-}\n%s\n' "$1" >>"$C/scripts/cisco/ios/exemple/run.sh"
}

cas "secret passé à conf_secret : accepté"
secret 'conf_secret "enable secret $mdp" "enable secret ●●●●"'
verifier
reussi

cas "secret affiché par echo"
secret 'echo "mot de passe : $mdp"'
verifier
echoue
sortie_contient "mdp : secret en clair"

cas "secret dans un echec"
secret 'echec "refusé : ${RELAIS_PARAM_MDP}"'
verifier
echoue
sortie_contient "secret en clair"

cas "secret envoyé par conf"
secret 'conf "enable secret $mdp"'
verifier
echoue
sortie_contient "secret en clair"

cas "mot de passe d'un identifiant affiché"
catalogue
echo 'printf "%s" "$RELAIS_ACCES_PASS"' >>"$C/scripts/cisco/ios/exemple/run.sh"
verifier
echoue
sortie_contient "secret en clair"

termine
