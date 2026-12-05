# Tests du validateur provisoire tools/verifier.py, sur des catalogues
# construits à la volée.
. "$(dirname "$0")/outils.sh"

# catalogue : catalogue minimal valide dans $FAUX_DIR/cat.
catalogue() {
	C=$FAUX_DIR/cat
	mkdir -p "$C/cisco/scripts/ios/exemple" "$C/cisco/configs/ios/modele" "$C/tests"
	printf 'format: 1\nnom: Test\ndescription: Catalogue de test.\n' >"$C/relais-library.yaml"
	cat >"$C/cisco/scripts/ios/exemple/relais.yaml" <<'YAML'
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
	cat >"$C/cisco/scripts/ios/exemple/run.sh" <<'SH'
#!/bin/sh
relais_connect "$RELAIS_ACCES_USER"
vlan=$(safe_number vlan "${RELAIS_PARAM_VLAN:-}" 1 4094)
ok 1
ok 2
SH
	chmod +x "$C/cisco/scripts/ios/exemple/run.sh"
	: >"$C/tests/exemple.sh"
	printf 'nom: Modèle\nfichier: modele.cfg\ntype: config\ncompatibilite: [IOS]\nnotes: Note.\n' >"$C/cisco/configs/ios/modele/fichier.yaml"
	echo "hostname X" >"$C/cisco/configs/ios/modele/modele.cfg"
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
sed -i -e '/^nom:/d' -e 's/^public: .*/public: tous/' "$C/cisco/scripts/ios/exemple/relais.yaml"
verifier
echoue
sortie_contient "nom : absent"
sortie_contient "public"

cas "paramètre déclaré mais inutilisé"
catalogue
sed -i 's/RELAIS_PARAM_VLAN:-/RELAIS_PARAM_AUTRE:-/' "$C/cisco/scripts/ios/exemple/run.sh"
verifier
echoue
sortie_contient "vlan : déclaré mais jamais lu"
sortie_contient "RELAIS_PARAM_AUTRE : lu mais non déclaré"

cas "étape déclarée sans @etape"
catalogue
sed -i '/^ok 2$/d' "$C/cisco/scripts/ios/exemple/run.sh"
verifier
echoue
sortie_contient "étape 2"

cas "exécutable absent"
catalogue
mv "$C/cisco/scripts/ios/exemple/run.sh" "$C/cisco/scripts/ios/exemple/autre.sh"
verifier
echoue
sortie_contient "run.sh"

cas "script sans test"
catalogue
mv "$C/tests/exemple.sh" "$C/tests/autre.sh"
verifier
echoue
sortie_contient "tests/exemple.sh"

cas "script d'un autre domaine, hors de cisco/"
catalogue
mkdir -p "$C/network/scripts"
cp -r "$C/cisco/scripts/ios/exemple" "$C/network/scripts/autre"
verifier
echoue
sortie_contient "tests/autre.sh"

cas "tests/ ne fait pas partie du catalogue"
catalogue
mkdir -p "$C/tests/fixture"
printf 'nom: X\n' >"$C/tests/fixture/relais.yaml"
verifier
reussi

cas "configuration : fichier absent"
catalogue
mv "$C/cisco/configs/ios/modele/modele.cfg" "$C/cisco/configs/ios/modele/x.cfg"
verifier
echoue
sortie_contient "modele.cfg"

cas "champ inconnu"
catalogue
echo "dure_max: 5m" >>"$C/cisco/scripts/ios/exemple/relais.yaml"
verifier
echoue
sortie_contient "dure_max"

cas "depose: true et relais_deposer : accepté"
catalogue
echo "depose: true" >>"$C/cisco/scripts/ios/exemple/relais.yaml"
echo 'relais_deposer rapport.md' >>"$C/cisco/scripts/ios/exemple/run.sh"
verifier
reussi

cas "relais_deposer sans depose: true"
catalogue
echo 'relais_deposer rapport.md' >>"$C/cisco/scripts/ios/exemple/run.sh"
verifier
echoue
sortie_contient "depose"

cas "depose: true sans relais_deposer"
catalogue
echo "depose: true" >>"$C/cisco/scripts/ios/exemple/relais.yaml"
verifier
echoue
sortie_contient "relais_deposer"

cas "depose non booléen"
catalogue
echo "depose: oui" >>"$C/cisco/scripts/ios/exemple/relais.yaml"
echo 'relais_deposer rapport.md' >>"$C/cisco/scripts/ios/exemple/run.sh"
verifier
echoue
sortie_contient "depose"

cas "id de plus de 32 caractères"
catalogue
sed -i 's/id: vlan$/id: v123456789012345678901234567890xy/; s/RELAIS_PARAM_VLAN/RELAIS_PARAM_V123456789012345678901234567890XY/' \
	"$C/cisco/scripts/ios/exemple/relais.yaml" "$C/cisco/scripts/ios/exemple/run.sh"
verifier
echoue
sortie_contient "v123456789012345678901234567890xy"

# secret CODE : ajoute un paramètre mot_de_passe « mdp » et CODE au script.
secret() {
	catalogue
	cat >>"$C/cisco/scripts/ios/exemple/relais.yaml" <<'YAML'
YAML
	sed -i 's/^etapes:$/  - id: mdp\n    type: mot_de_passe\n    libelle: Secret\netapes:/' "$C/cisco/scripts/ios/exemple/relais.yaml"
	printf 'mdp=$(safe_text mdp "${RELAIS_PARAM_MDP:-}" 64 secret)\n%s\n' "$1" >>"$C/cisco/scripts/ios/exemple/run.sh"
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

cas "secret dans un fail"
secret 'fail "refused: $mdp"'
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
echo 'printf "%s" "$RELAIS_ACCES_PASS"' >>"$C/cisco/scripts/ios/exemple/run.sh"
verifier
echoue
sortie_contient "secret en clair"

# texte MOTIF LIGNE : ajoute un paramètre texte « nom » et LIGNE au script.
texte() {
	catalogue
	sed -i "s/^etapes:\$/  - id: nom\\n    type: texte\\n    libelle: Nom\\n    motif: '$1'\\netapes:/" "$C/cisco/scripts/ios/exemple/relais.yaml"
	printf '%s\n' "$2" >>"$C/cisco/scripts/ios/exemple/run.sh"
}

cas "texte passé par safe_text : accepté"
texte '^[A-Za-z0-9-]{1,20}$' 'nom=$(safe_text nom "${RELAIS_PARAM_NOM:-}" 20 name)'
verifier
reussi

cas "texte utilisé sans safe_text"
texte '^[A-Za-z0-9-]{1,20}$' 'conf "hostname $RELAIS_PARAM_NOM"'
verifier
echoue
sortie_contient "nom : lu sans safe_text"

cas "nombre utilisé sans safe_number"
catalogue
echo 'conf "vlan $RELAIS_PARAM_VLAN"' >>"$C/cisco/scripts/ios/exemple/run.sh"
verifier
echoue
sortie_contient "vlan : lu sans"

cas "motif qui laisse passer un saut de ligne"
texte '^.{1,20}$' 'nom=$(safe_text nom "${RELAIS_PARAM_NOM:-}" 20 name)'
verifier
echoue
sortie_contient "motif"

cas "motif non ancré"
texte '[A-Za-z]+' 'nom=$(safe_text nom "${RELAIS_PARAM_NOM:-}" 20 name)'
verifier
echoue
sortie_contient "motif"

cas "texte sans motif"
catalogue
sed -i 's/^etapes:$/  - id: nom\n    type: texte\n    libelle: Nom\netapes:/' "$C/cisco/scripts/ios/exemple/relais.yaml"
echo 'nom=$(safe_text nom "${RELAIS_PARAM_NOM:-}" 20 name)' >>"$C/cisco/scripts/ios/exemple/run.sh"
verifier
echoue
sortie_contient "motif absent"

cas "rôles et familles : acceptés"
catalogue
printf 'roles: [inventaire]\nfamilles: [cisco-ios, cisco-iosxe]\n' >>"$C/cisco/scripts/ios/exemple/relais.yaml"
verifier
reussi

cas "rôle inconnu"
catalogue
printf 'roles: [inventory]\nfamilles: [cisco-ios]\n' >>"$C/cisco/scripts/ios/exemple/relais.yaml"
verifier
echoue
sortie_contient "roles"

cas "famille inconnue, ou en double"
catalogue
printf 'roles: [inventaire]\nfamilles: [cisco-nxos]\n' >>"$C/cisco/scripts/ios/exemple/relais.yaml"
verifier
echoue
sortie_contient "cisco-nxos"
catalogue
printf 'roles: [inventaire]\nfamilles: [cisco-ios, cisco-ios]\n' >>"$C/cisco/scripts/ios/exemple/relais.yaml"
verifier
echoue
sortie_contient "double"

cas "rôle sans familles"
catalogue
printf 'roles: [inventaire]\n' >>"$C/cisco/scripts/ios/exemple/relais.yaml"
verifier
echoue
sortie_contient "familles"

cas "inventaire-stockage sans paramètre supprimer"
catalogue
printf 'roles: [inventaire-stockage]\nfamilles: [cisco-ios]\n' >>"$C/cisco/scripts/ios/exemple/relais.yaml"
verifier
echoue
sortie_contient "supprimer"

cas "inventaire-stockage avec supprimer : accepté"
catalogue
sed -i 's/^etapes:$/  - id: supprimer\n    type: texte\n    libelle: Fichiers\n    motif: "^[a-z:. ]*$"\netapes:/' "$C/cisco/scripts/ios/exemple/relais.yaml"
printf 'roles: [inventaire-stockage]\nfamilles: [cisco-ios]\n' >>"$C/cisco/scripts/ios/exemple/relais.yaml"
echo 's=$(safe_text supprimer "${RELAIS_PARAM_SUPPRIMER:-}" 99 phrase)' >>"$C/cisco/scripts/ios/exemple/run.sh"
verifier
reussi

cas "ligne @equipement, ignorée par Relais depuis la 0.7"
catalogue
echo 'echo "@equipement serie=X"' >>"$C/cisco/scripts/ios/exemple/run.sh"
verifier
echoue
sortie_contient "@equipement"

cas "lignes @voisin, @stockage, @fichier : refusées"
catalogue
printf '%s\n' 'echo "@voisin nom=x"' 'echo "@stockage fs=flash:"' "printf '@fichier nom=%s\\n' x" >>"$C/cisco/scripts/ios/exemple/run.sh"
verifier
echoue
sortie_contient "@voisin"
sortie_contient "@stockage"
sortie_contient "@fichier"

cas "@interface et @vlan : acceptées"
catalogue
printf '%s\n' 'echo "@interface nom=Gi1/0/1"' 'echo "@vlan id=10"' >>"$C/cisco/scripts/ios/exemple/run.sh"
verifier
reussi

cas "sauvegarde-config sans dépôt typé"
catalogue
printf 'depose: true\nroles: [sauvegarde-config]\nfamilles: [cisco-ios]\n' >>"$C/cisco/scripts/ios/exemple/relais.yaml"
echo 'relais_deposer running.cfg' >>"$C/cisco/scripts/ios/exemple/run.sh"
verifier
echoue
sortie_contient "--type"
echo 'relais_deposer --type running running.cfg' >>"$C/cisco/scripts/ios/exemple/run.sh"
verifier
reussi

cas "rôle : identifiant obligatoire refusé (relectures sans identifiant)"
catalogue
sed -i 's/^    libelle: Identifiant$/    libelle: Identifiant\n    requis: true/' "$C/cisco/scripts/ios/exemple/relais.yaml"
printf 'roles: [inventaire]\nfamilles: [cisco-ios]\n' >>"$C/cisco/scripts/ios/exemple/relais.yaml"
verifier
echoue
sortie_contient "acces"

termine
