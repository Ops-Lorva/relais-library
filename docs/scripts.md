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

Top-level keys: `nom`, `description`, `version`, `public` (`client` or `technicien`), `besoin` (list among `equipement`, `console`, `reseau`, `aucun`), `parametres`, `etapes`, `duree_max` (Go duration, e.g. `15m`, 4 h at most), `executable` (defaults to `run.sh`), and `depose: true` for a script that sends files to the hub with `relais_deposer` (the launch form then offers « file the result in »; the checker requires it exactly when the script calls `relais_deposer`), and `roles` with `familles` for a script the hub launches by itself (below). The catalogue adds two optional keys, `compatibilite` and `notes`: say which platforms and software versions the commands were written for, and what the script will refuse or cannot do.

Parameter identifiers: lower case, digits and `_`, a letter first, 32 characters at most (`_connexion`, `_destination` are reserved to Relais). Parameter keys: `id`, `type`, `libelle`, `aide`, `source`, `filtre`, `dossier`, `visible_si`, `motif`, `requis`, `multiple`, `defaut`, `min`, `max`, `options`. Types: `texte`, `nombre`, `choix`, `case`, `ip`, `reseau`, `vlan`, `interface`, `mot_de_passe`, `identifiant`, `fichier`, `port_console`.

`etapes` lists the step labels in order; step N of the list is announced by `@etape N`.

## What the script receives

- `RELAIS_PARAM_<ID>` for every parameter (ID in upper case). A `fichier` parameter also gives `RELAIS_PARAM_<ID>_MD5` and `RELAIS_PARAM_<ID>_TAILLE` (bytes); the box serves the file over TFTP (port 69) and HTTP (port 8069).
- For an `identifiant` parameter: `RELAIS_<ID>_USER`, `_PASS` and `_ENABLE`, used by the helper library. Never print them.
- `RELAIS_CONNEXION`: `console:<port>`, `ssh:<address>` or `telnet:<address>`.
- `RELAIS_AIDE`: path of the shell helper library to source (`relais_connect`, `relais_envoyer`, `relais_envoyer_secret`, `relais_attendre_invite`, `relais_console_login`, `relais_break`, `relais_ip_vers`, `relais_deposer`, `relais_fin`). Each returns 0 on success, 1 on an expected failure (timeout, credential refused, connection impossible), 2 on a usage error, 3 outside a run.

The helper library holds **one session per run**, towards `RELAIS_CONNEXION`, set by Relais: changing the variable does not move the session. `relais_connect ID` logs in and goes to the privileged prompt; over SSH the credential is mandatory. A second `relais_connect` is refused until `relais_fin` (after a reload, call `relais_fin` before reconnecting). To reach another device, open a session from the device itself (`ssh -l …`, as `find-mac` does). `relais_attendre_invite` returns what the device sent, starting with the echo of the command: the `cmd` helper drops that first line.

Scripts with `besoin: [reseau]` or `[aucun]` (such as `network/scripts/discovery`) run on the box itself and may also be started by hand, with command-line options; they must work without `RELAIS_AIDE`.

## What the script must do

- Write progress to file descriptor 3 as `@etape N ok|ko message` (`exec 3>&1` first: Relais reads the steps on the standard output).
- Write a produced file (report, saved configuration) in the current folder (the run folder, the only writable place) and send it with `relais_deposer FILE [NAME]`; Relais files it where the run asked (`RELAIS_DESTINATION`), the script never chooses. Exit 0 on success; otherwise the last line says why.
- Check every free-text parameter against an allow-list **on the line where it is read**, with `safe_text NAME VALUE MAX [SET]` (sets: `name`, `phrase`, `secret`, `list`, `ip`, `hex`, `mac`), `safe_number NAME VALUE MIN MAX`, or the `ports` helper. The checker rejects a `RELAIS_PARAM_*` read that goes through none of them.
- Send secrets only with `relais_envoyer_secret`, never through `echo`, `printf`, `fail`, `dialog` or `relais_envoyer`.
- Do nothing destructive without an explicit confirmation parameter (`case`, unticked by default).
- Stay POSIX `sh` and `awk` (Debian `dash` and `mawk` on the box). Run `shellcheck -s sh`.

Copy the small helpers (`ok`, `fail`, `is_true`, `safe_text`, `safe_number`) from an existing script rather than inventing new ones, so every script reads the same.

## Structured lines, typed deposits and roles

A device script describes the device to the hub with structured lines on its standard output (`@equipement`, `@interface`, `@vlan`, `@voisin`, `@stockage`, `@fichier`, `@alerte`; grammar in the Relais `docs/scripts.md`): Relais removes them from the readable output. Quote every free value (`nom="…"`, with `\"` and `\\` escaped), as the `device_line` helper does; `mode` is `install` or `bundle`, a file `etat` is `en_service`, `inactif` or `autre`, sizes are bytes. `@alerte` is only for a device that does not come back (the hub turns any `@alerte` into `equipement.non_revenu`).

`relais_deposer --type running|startup|autre FILE [NAME]` files a configuration in the history of the device of the run.

`roles` (closed list: `inventaire`, `inventaire-stockage`, `sauvegarde-config`) and `familles` (`cisco-ios`, `cisco-iosxe`, required with a role) mark the scripts the hub launches by itself: `inventory`, `storage-inventory` and `get-config`. The hub launches them without parameters and without a credential from the vault: the credential parameter is never `requis`, and the script then works on a console or telnet line that asks for no login, failing at once, with a clear message and without retrying, on a login or enable password prompt (`connect_device` helper). `inventaire-stockage` takes `supprimer` (paths `fs:name` separated by one space) and deletes nothing unless every one of them is inactive; `sauvegarde-config` deposits with `--type`. The checker enforces these rules, the hub (`relais-hub check-library`) the closed lists.

Copy `connect_device`, `device_line` and `last_line` from `get-config` like the other helpers.

## Tests

Each script has `tests/<slug>.sh`. Device scripts run against `tests/aide-factice.sh`, a fake helper library with the same functions, arguments and return codes as the real one, that replays canned device output (echo of the command included) and records what was sent and what was deposited (`depose_type TYPE NAME` checks a typed deposit); box scripts put fake tools (`ip`, `nmap`…) first in `PATH`. `lignes_valides`, `ligne TYPE key=value…` and `pas_de_ligne TYPE` (`tests/outils.sh`) read the structured lines of the output as the agent does; `FAUX_DEPOSER_KO` and `FAUX_CONNECT_KO_APRES=N` make a deposit fail, or the connections after the N-th (a device that does not come back). Cover at least: the normal run, every refusal of a bad parameter, and the confirmation guard. `tests/aide.sh` checks the fake against the Relais contract.

```sh
sh tests/lancer.sh               # checker + every test
sh tests/lancer.sh <slug>        # one script
python3 tools/verifier.py .      # checker alone
RELAIS_AIDE=reelle sh tests/lancer.sh   # same tests, real relais.sh
```

With `RELAIS_AIDE=reelle`, the scripts source the real `deploy/aide/relais.sh` of the Relais repository (`RELAIS_DEPOT`, `../Relais` by default), which calls a fake `relais-agent` (`tests/faux-agent/`) playing the same scenarios: this checks every call goes through the real library with the right arguments, and that a secret never appears in the arguments of `relais-agent`.

A Relais hub also validates the catalogue with `relais-hub check-library <folder>`.

## Configuration templates

`fichier.yaml` holds `nom`, `fichier`, `type: config`, `compatibilite` and `notes`. The template uses RFC 5737 example addresses, keeps secrets commented out, marks every line to change with `! ADAPT`, and contains ASCII only (`tests/configs.sh` checks it).
