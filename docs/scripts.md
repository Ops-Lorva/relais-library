# Writing a script for relais-library

This page describes how a script of this catalogue is laid out, what it receives from Relais, and what `tools/verifier.py` and the tests expect. The reference for the Relais format itself is the Relais documentation (`docs/scripts.md` in the Relais repository); this page only adds the catalogue conventions.

## Where it goes

```
<vendor>/scripts/<family>/<slug>/relais.yaml     manifest
<vendor>/scripts/<family>/<slug>/run.sh          POSIX shell script, executable
<vendor>/configs/<family>/<name>/fichier.yaml    configuration template manifest
<vendor>/configs/<family>/<name>/<name>.cfg      the template itself (ASCII only)
network/scripts/<slug>/                          vendor-independent scripts
tests/<slug>.sh                                  one test per script (required)
```

The hub picks up any folder holding `relais.yaml` (a script) or `fichier.yaml` (a template), wherever it sits; `tests/` and `tools/` are ignored. The parent path (`cisco/scripts/ios`) becomes the folder shown in the hub. The slug is the item folder name: English, lower case, words joined by dashes, unique across the whole catalogue.

## Language

Everything a person reads is in English: `nom`, `description`, `libelle`, `aide`, `etapes`, `compatibilite`, `notes`, script messages, comments and generated reports.

These stay as they are, because they belong to the Relais format or to the hub/agent contract:

- the manifest keys (`nom`, `parametres`, `libelle`, `etapes`, `besoin`…) and their fixed values (`technicien`, `equipement`, `texte`, `case`…);
- the parameter identifiers (`acces`, `confirmer`, `enregistrer`…) and therefore the `RELAIS_PARAM_<ID>` variables;
- the choice values in `options` (`etat`, `ajouter`, `remplacer`…), which the script compares against;
- the helper library functions (`relais_connect`, `relais_envoyer`, `relais_envoyer_secret`…) and the `@etape` progress lines.

## Manifest (`relais.yaml`)

Top-level keys: `nom`, `description`, `version`, `public` (`client` or `technicien`), `besoin` (list among `equipement`, `console`, `reseau`, `aucun`), `parametres`, `etapes`, `duree_max` (Go duration, e.g. `15m`), `executable` (defaults to `run.sh`). The catalogue adds two optional keys, `compatibilite` and `notes`: say which platforms and software versions the commands were written for, and what the script will refuse or cannot do.

Parameter keys: `id`, `type`, `libelle`, `aide`, `source`, `filtre`, `dossier`, `visible_si`, `motif`, `requis`, `multiple`, `defaut`, `min`, `max`, `options`. Types: `texte`, `nombre`, `choix`, `case`, `ip`, `reseau`, `vlan`, `interface`, `mot_de_passe`, `identifiant`, `fichier`, `port_console`.

`etapes` lists the step labels in order; step N of the list is announced by `@etape N`.

## What the script receives

- `RELAIS_PARAM_<ID>` for every parameter (ID in upper case). A `fichier` parameter also gives `RELAIS_PARAM_<ID>_MD5` and `RELAIS_PARAM_<ID>_TAILLE` (bytes); the box serves the file over TFTP (port 69) and HTTP (port 8069).
- For an `identifiant` parameter: `RELAIS_<ID>_USER`, `_PASS` and `_ENABLE`, used by the helper library. Never print them.
- `RELAIS_CONNEXION`: `console:<n>` or `ssh:<address>`.
- `RELAIS_AIDE`: path of the shell helper library to source (`relais_connect`, `relais_envoyer`, `relais_envoyer_secret`, `relais_attendre_invite`, `relais_console_login`, `relais_break`, `relais_ip_vers`).

Scripts with `besoin: [reseau]` or `[aucun]` (such as `network/scripts/discovery`) run on the box itself and may also be started by hand, with command-line options; they must work without `RELAIS_AIDE`.

## What the script must do

- Write progress to file descriptor 3 as `@etape N ok|ko message`. Exit 0 on success; otherwise the last line says why.
- Check every free-text parameter against an allow-list **on the line where it is read**, with `safe_text NAME VALUE MAX [SET]` (sets: `name`, `phrase`, `secret`, `list`, `ip`, `hex`, `mac`), `safe_number NAME VALUE MIN MAX`, or the `ports` helper. The checker rejects a `RELAIS_PARAM_*` read that goes through none of them.
- Send secrets only with `relais_envoyer_secret`, never through `echo`, `printf`, `fail`, `dialog` or `relais_envoyer`.
- Do nothing destructive without an explicit confirmation parameter (`case`, unticked by default).
- Stay POSIX `sh` and `awk` (Debian `dash` and `mawk` on the box). Run `shellcheck -s sh`.

Copy the small helpers (`ok`, `fail`, `is_true`, `safe_text`, `safe_number`) from an existing script rather than inventing new ones, so every script reads the same.

## Tests

Each script has `tests/<slug>.sh`. Device scripts run against `tests/aide-factice.sh`, a fake helper library that replays canned device output and records what was sent; box scripts put fake tools (`ip`, `nmap`…) first in `PATH`. Cover at least: the normal run, every refusal of a bad parameter, and the confirmation guard.

```sh
sh tests/lancer.sh               # checker + every test
sh tests/lancer.sh <slug>        # one script
python3 tools/verifier.py .      # checker alone
```

A Relais hub also validates the catalogue with `relais-hub check-library <folder>`.

## Configuration templates

`fichier.yaml` holds `nom`, `fichier`, `type: config`, `compatibilite` and `notes`. The template uses RFC 5737 example addresses, keeps secrets commented out, marks every line to change with `! ADAPT`, and contains ASCII only (`tests/configs.sh` checks it).
