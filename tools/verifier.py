#!/usr/bin/env python3
"""Validateur du catalogue relais-library.

Complète `relais-hub check-library <dossier>` (format et listes fermées du
moteur) par les règles de la maison ; vérifie :
- relais-library.yaml (format: 1, nom, description) ;
- chaque **/relais.yaml (hors tests/ et tools/) : mêmes règles que scripts.LireManifeste
  (Relais, jalon 1), plus version, description et étapes obligatoires,
  aucun champ inconnu, exécutable présent et exécutable ;
- chaque paramètre déclaré est lu par l'exécutable (RELAIS_PARAM_<ID>, ou
  RELAIS_<ID>_USER|_PASS|_ENABLE ou relais_connect <id> pour un
  identifiant), et chaque
  RELAIS_PARAM_<ID> lu est déclaré ;
- `depose: true` (booléen) si et seulement si l'exécutable appelle
  relais_deposer ;
- `roles` et `familles` (jalon 6) : listes fermées, familles exigées par un
  rôle ; inventaire-stockage déclare le paramètre supprimer ;
  sauvegarde-config dépose avec relais_deposer --type ; l'identifiant d'un
  script à rôle n'est pas obligatoire (les relectures du hub partent sans) ;
- aucune ligne @equipement, @voisin, @stockage ni @fichier (ignorées par
  Relais depuis la 0.7) ;
- chaque étape déclarée est annoncée (`@etape N` ou `ok N`) ;
- `source: script` → l'exécutable répond à --lister ;
- chaque script a son test tests/<slug>.sh ;
- chaque **/fichier.yaml (nom, fichier, type, compatibilite, notes)
  et son fichier ;
- aucun fichier de plus de 16 Mio.

Usage : python3 tools/verifier.py [dossier]   (code 1 et liste si erreur)
"""

import os
import re
import sys

import yaml

PUBLICS = {"client", "technicien"}
BESOINS = {"equipement", "console", "reseau", "aucun"}
TYPES = {"texte", "nombre", "choix", "case", "ip", "reseau", "vlan", "interface",
         "mot_de_passe", "identifiant", "fichier", "port_console"}
SOURCES = {"interfaces", "vlans", "script"}
CHAMPS_MANIFESTE = {"nom", "description", "version", "public", "besoin", "parametres",
                    "etapes", "duree_max", "executable", "depose",
                    # facultatifs, lus par le hub depuis le jalon 5
                    "compatibilite", "notes",
                    # jalon 6 : usages automatiques (docs/scripts.md de Relais)
                    "roles", "familles"}
ROLES = {"inventaire", "inventaire-stockage", "sauvegarde-config"}
FAMILLES = {"cisco-ios", "cisco-iosxe"}
CHAMPS_PARAMETRE = {"id", "type", "libelle", "aide", "source", "filtre", "dossier",
                    "visible_si", "motif", "requis", "multiple", "defaut", "min", "max",
                    "options"}
CHAMPS_FICHIER = {"nom", "fichier", "type", "compatibilite", "notes"}
TAILLE_MAX = 16 * 1024 * 1024
DUREE = re.compile(r"^([0-9]+(\.[0-9]+)?(ns|us|µs|ms|s|m|h))+$")


def chemin_sur(p):
    if not p or "\\" in p or "\x00" in p or p.startswith("/") or (len(p) >= 2 and p[1] == ":"):
        return False
    return ".." not in p.split("/")


def lire_yaml(chemin, fautes):
    try:
        with open(chemin, encoding="utf-8") as f:
            d = yaml.safe_load(f)
    except (OSError, yaml.YAMLError) as e:
        fautes.append(f"illisible : {e}")
        return None
    if not isinstance(d, dict):
        fautes.append("pas un dictionnaire YAML")
        return None
    return d


def verifier_manifeste(racine, dossier, fautes):
    m = lire_yaml(os.path.join(dossier, "relais.yaml"), fautes)
    if m is None:
        return
    for k in m:
        if k not in CHAMPS_MANIFESTE:
            fautes.append(f"champ inconnu : {k}")
    for k in ("nom", "description", "version"):
        if not str(m.get(k) or "").strip():
            fautes.append(f"{k} : absent")
    if m.get("public") not in PUBLICS:
        fautes.append(f"public : {m.get('public')!r}, client ou technicien attendu")
    for b in m.get("besoin") or []:
        if b not in BESOINS:
            fautes.append(f"besoin : {b!r} inconnu")
    etapes = m.get("etapes") or []
    if not etapes:
        fautes.append("etapes : absentes")
    depose = m.get("depose", False)
    if not isinstance(depose, bool):
        fautes.append(f"depose : {depose!r}, true ou false attendu")
    duree = m.get("duree_max")
    if duree is not None and not DUREE.match(str(duree)):
        fautes.append(f"duree_max : {duree!r} n'est pas une durée")

    roles = verifier_liste("roles", m.get("roles"), ROLES, fautes)
    familles = verifier_liste("familles", m.get("familles"), FAMILLES, fautes)
    if roles and not familles:
        fautes.append("familles : absentes, exigées par roles")

    exe = m.get("executable") or ""
    code = ""
    if not exe:
        fautes.append("executable : absent")
    elif not chemin_sur(exe):
        fautes.append(f"executable : chemin {exe!r} refusé")
    else:
        chemin = os.path.join(dossier, exe)
        if not os.path.isfile(chemin):
            fautes.append(f"executable : {exe} absent du dossier")
        else:
            if not os.access(chemin, os.X_OK):
                fautes.append(f"executable : {exe} sans droit d'exécution")
            with open(chemin, encoding="utf-8") as f:
                code = f.read()

    declares = {}
    for i, p in enumerate(m.get("parametres") or []):
        if not isinstance(p, dict):
            fautes.append(f"paramètre n°{i + 1} : pas un dictionnaire")
            continue
        pid = p.get("id") or ""
        nom = pid or f"n°{i + 1}"
        for k in p:
            if k not in CHAMPS_PARAMETRE:
                fautes.append(f"paramètre {nom} : champ inconnu {k}")
        if not pid:
            fautes.append(f"paramètre {nom} : id absent")
        elif not re.match(r"^[a-z][a-z0-9_]{0,31}$", pid):
            fautes.append(f"paramètre {nom} : id en minuscules, chiffres et _, une lettre d'abord, 32 au plus")
        elif pid in declares:
            fautes.append(f"paramètre {nom} : id en double")
        if not str(p.get("libelle") or "").strip():
            fautes.append(f"paramètre {nom} : libelle absent")
        t = p.get("type")
        if t not in TYPES:
            fautes.append(f"paramètre {nom} : type inconnu {t!r}")
        s = p.get("source")
        if s and s not in SOURCES:
            fautes.append(f"paramètre {nom} : source {s!r} inconnue")
        if t == "choix" and not p.get("options") and not s:
            fautes.append(f"paramètre {nom} : choix sans options ni source")
        if p.get("min") is not None and p.get("max") is not None and p["min"] > p["max"]:
            fautes.append(f"paramètre {nom} : min supérieur à max")
        if t == "choix" and p.get("options") and "defaut" in p and p["defaut"] not in p["options"]:
            fautes.append(f"paramètre {nom} : defaut hors des options")
        if pid:
            declares[pid] = p

    if "inventaire-stockage" in roles and declares.get("supprimer", {}).get("type") != "texte":
        fautes.append("roles : inventaire-stockage déclare le paramètre supprimer (texte)")
    for pid, p in declares.items():
        if roles and p.get("type") == "identifiant" and p.get("requis"):
            fautes.append(f"paramètre {pid} : requis, mais les relectures du hub partent sans identifiant (roles)")
    if not code:
        return
    # Relais 0.7 a retiré l'inventaire des équipements : ces lignes sont
    # reçues et ignorées (docs/en/scripts.md de Relais).
    for t in ("equipement", "voisin", "stockage", "fichier"):
        if re.search(rf"^[^#\n]*[\"'(]@{t}\b", code, re.M):
            fautes.append(f"ligne @{t} : ignorée par Relais depuis la 0.7, ne plus l'écrire")
    if "sauvegarde-config" in roles and not re.search(r"^[^#\n]*\brelais_deposer --type (running|startup)\b", code, re.M):
        fautes.append("roles : sauvegarde-config dépose avec relais_deposer --type running|startup")
    # depose: true ⇔ le script dépose (relais_deposer) : le formulaire
    # propose alors « Ranger le résultat dans ».
    appelle = re.search(r"^[^#\n]*\brelais_deposer\b", code, re.M) is not None
    if depose is True and not appelle:
        fautes.append("depose: true, mais relais_deposer n'est jamais appelé")
    if appelle and depose is not True:
        fautes.append("relais_deposer appelé : déclarer depose: true")
    for pid, p in declares.items():
        if p.get("type") == "identifiant":
            lu = re.search(rf"RELAIS_{pid.upper()}_(USER|PASS|ENABLE)\b", code) or \
                re.search(rf"relais_(connect|console_login) {pid}\b", code)
        else:
            lu = re.search(rf"RELAIS_PARAM_{pid.upper()}\b", code)
        if not lu:
            fautes.append(f"paramètre {pid} : déclaré mais jamais lu par {exe}")
        if p.get("source") == "script" and "--lister" not in code:
            fautes.append(f"paramètre {pid} : source script sans --lister dans {exe}")
    connus = {pid.upper() for pid in declares}
    fichiers = {pid.upper() for pid, p in declares.items() if p.get("type") == "fichier"}
    for v in sorted(set(re.findall(r"RELAIS_PARAM_([A-Z0-9_]+)", code))):
        base = v
        for suffixe in ("_MD5", "_TAILLE"):
            if v.endswith(suffixe) and v[: -len(suffixe)] in fichiers:
                base = v[: -len(suffixe)]
        if base not in connus:
            fautes.append(f"RELAIS_PARAM_{v} : lu mais non déclaré")
    for n in range(1, len(etapes) + 1):
        if not re.search(rf"(@etape|\bok) {n}\b", code):
            fautes.append(f"étape {n} ({etapes[n - 1]}) jamais annoncée")
    for n in re.findall(r"(?:@etape|\bok) ([0-9]+)\b", code):
        if int(n) > len(etapes):
            fautes.append(f"étape {n} annoncée mais non déclarée")

    verifier_secrets(declares, code, exe, fautes)
    verifier_entrees(declares, code, exe, fautes)

    slug = os.path.basename(dossier)
    if not os.path.isfile(os.path.join(racine, "tests", slug + ".sh")):
        fautes.append(f"aucun test tests/{slug}.sh")


def verifier_liste(nom, valeur, connus, fautes):
    """Liste fermée (roles, familles) : rend ses valeurs."""
    if valeur is None:
        return []
    if not isinstance(valeur, list):
        fautes.append(f"{nom} : liste attendue")
        return []
    vus = set()
    for v in valeur:
        if v not in connus:
            fautes.append(f"{nom} : {v!r} inconnu")
        elif v in vus:
            fautes.append(f"{nom} : {v!r} en double")
        vus.add(v)
    return list(valeur)


def verifier_secrets(declares, code, exe, fautes):
    """Un secret (paramètre mot_de_passe, _PASS ou _ENABLE d'un identifiant,
    et toute variable shell qui en est tirée) ne passe jamais par echo,
    printf, fail, ni par cmd, conf, dialog ou relais_envoyer : seulement
    par conf_secret ou relais_envoyer_secret."""
    secrets = set()
    for pid, p in declares.items():
        if p.get("type") == "mot_de_passe":
            secrets.add(f"RELAIS_PARAM_{pid.upper()}")
        if p.get("type") == "identifiant":
            secrets.update({f"RELAIS_{pid.upper()}_PASS", f"RELAIS_{pid.upper()}_ENABLE"})
    if not secrets:
        return
    lignes = [l for l in code.splitlines() if not l.lstrip().startswith("#")]
    while True:
        avant = len(secrets)
        for l in lignes:
            m = re.match(r"^\s*([A-Za-z_][A-Za-z0-9_]*)=(.*)$", l)
            if m and any(re.search(rf"\$\{{?{v}\b", m.group(2)) for v in secrets):
                secrets.add(m.group(1))
        if len(secrets) == avant:
            break
    interdit = re.compile(r"\b(echo|printf|fail|cmd|conf|dialog|relais_envoyer)\b(?!_secret)")
    for n, l in enumerate(code.splitlines(), 1):
        if l.lstrip().startswith("#"):
            continue
        for v in sorted(secrets):
            if re.search(rf"\$\{{?{v}\b", l) and interdit.search(l):
                fautes.append(f"{exe}:{n} : {v} : secret en clair "
                              "(passer par conf_secret ou relais_envoyer_secret)")


# Chaînes qu'aucun motif ne doit accepter : caractères de contrôle, « ? »
# (aide de la CLI IOS), « | » (filtre de sortie).
INJECTIONS = ["a\nb", "a\rb", "a\x00b", "a\tb", "a\x1bb", "a?b", "a|b", "a\n"]
# Paramètres pris tels quels par l'exécutable : validés par une aide.
VALIDES_PAR = {
    "nombre": r"safe_number", "vlan": r"safe_number",
    "texte": r"safe_text", "mot_de_passe": r"safe_text", "ip": r"safe_text",
    "reseau": r"safe_text", "fichier": r"safe_text",
    "interface": r"ports\b|safe_text",
}


def verifier_motif(nom, p, fautes):
    motif = p.get("motif")
    if motif is None:
        if p.get("type") == "texte":
            fautes.append(f"paramètre {nom} : motif absent (liste blanche obligatoire pour un texte)")
        return
    motif = str(motif)
    if not (motif.startswith("^") and motif.endswith("$")):
        fautes.append(f"paramètre {nom} : motif non ancré par ^ et $")
    try:
        r = re.compile(motif)
    except re.error as e:
        fautes.append(f"paramètre {nom} : motif invalide ({e})")
        return
    for s in INJECTIONS:
        if r.fullmatch(s):
            fautes.append(f"paramètre {nom} : le motif accepte {s!r}")


def verifier_entrees(declares, code, exe, fautes):
    """Chaque lecture d'un paramètre libre passe par safe_text, safe_number
    ou ports (listes de ports), sur la même ligne."""
    lignes = [l for l in code.splitlines() if not l.lstrip().startswith("#")]
    for pid, p in declares.items():
        verifier_motif(pid, p, fautes)
        t = p.get("type")
        if t == "choix":
            aide = r"ports\b|safe_text" if p.get("source") else None
        else:
            aide = VALIDES_PAR.get(t)
        if aide is None:
            continue
        noms = [f"RELAIS_PARAM_{pid.upper()}"]
        if t == "fichier":
            noms += [f"RELAIS_PARAM_{pid.upper()}_MD5", f"RELAIS_PARAM_{pid.upper()}_TAILLE"]
        for v in noms:
            aide_v = r"safe_number" if v.endswith("_TAILLE") else aide
            for l in lignes:
                if re.search(rf"\b{v}\b", l) and not re.search(aide_v, l):
                    fautes.append(f"paramètre {pid} : lu sans {aide_v.replace(chr(92) + 'b', '')} ({v}) : {l.strip()}")
                    break


def verifier_fichier(dossier, fautes):
    d = lire_yaml(os.path.join(dossier, "fichier.yaml"), fautes)
    if d is None:
        return
    for k in d:
        if k not in CHAMPS_FICHIER:
            fautes.append(f"champ inconnu : {k}")
    for k in sorted(CHAMPS_FICHIER):
        if not d.get(k):
            fautes.append(f"{k} : absent")
    f = d.get("fichier") or ""
    if f and (not chemin_sur(f) or "/" in f):
        fautes.append(f"fichier : nom {f!r} refusé")
    elif f and not os.path.isfile(os.path.join(dossier, f)):
        fautes.append(f"fichier : {f} absent du dossier")


def verifier(racine):
    erreurs = []

    def ajouter(ou, fautes):
        rel = os.path.relpath(ou, racine)
        erreurs.extend(f"{rel} : {f}" for f in fautes)

    fautes = []
    tete = os.path.join(racine, "relais-library.yaml")
    if not os.path.isfile(tete):
        fautes.append("absent")
    else:
        d = lire_yaml(tete, fautes)
        if d is not None:
            if d.get("format") != 1:
                fautes.append(f"format : {d.get('format')!r}, 1 attendu")
            for k in ("nom", "description"):
                if not d.get(k):
                    fautes.append(f"{k} : absent")
    ajouter(tete, fautes)

    # Comme le hub : un dossier qui contient relais.yaml est un script, un
    # dossier qui contient fichier.yaml une configuration, où qu'il soit
    # (<constructeur>/scripts/…, <constructeur>/configs/…) ; rien n'est
    # cherché plus bas. tests/ et tools/ ne font pas partie du catalogue.
    slugs = {}
    for base, sous, noms in os.walk(racine):
        sous[:] = sorted(s for s in sous if s != ".git")
        for n in noms:
            chemin = os.path.join(base, n)
            if os.path.isfile(chemin) and os.path.getsize(chemin) > TAILLE_MAX:
                ajouter(chemin, ["plus de 16 Mio"])
        if base == racine or os.path.relpath(base, racine).split(os.sep)[0] in ("tests", "tools"):
            continue
        if "relais.yaml" in noms:
            sous[:] = []
            fautes = []
            verifier_manifeste(racine, base, fautes)
            slug = os.path.basename(base)
            if slug in slugs:
                fautes.append(f"slug en double avec {slugs[slug]}")
            slugs[slug] = os.path.relpath(base, racine)
            ajouter(os.path.join(base, "relais.yaml"), fautes)
        elif "fichier.yaml" in noms:
            sous[:] = []
            fautes = []
            verifier_fichier(base, fautes)
            ajouter(os.path.join(base, "fichier.yaml"), fautes)
    return erreurs


def main():
    racine = sys.argv[1] if len(sys.argv) > 1 else "."
    erreurs = verifier(racine)
    for e in erreurs:
        print(e)
    if erreurs:
        print(f"{len(erreurs)} erreur(s)")
        return 1
    print("catalogue valide")
    return 0


if __name__ == "__main__":
    sys.exit(main())
