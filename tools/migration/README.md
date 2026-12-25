# Migration tool

One-time conversion of the old catalog apps' exports into a `.zip` that Content Manager imports
(Settings › Import). Python 3, standard library only. The inputs and the output are personal data:
keep them outside the repository.

## Input folder

Exactly one of each:

| File | From |
| --- | --- |
| `BOOKBUDDY_*.backup` | BookBuddy backup |
| `MOVIEBUDDY_*.backup` | MovieBuddy backup |
| `INVENTORY_*/games.csv` | Inventory export, with the cover files beside the CSV |
| `TVFROG_*.json` | TVfrog export |

## Run

```
python3 tools/migration/convert.py --backups DIR --out ZIP --tmdb-token-file PATH
python3 tools/migration/convert.py --backups DIR --out ZIP --offline
```

- `--tmdb-token-file`: a text file with a `TMDB_READ_ACCESS_TOKEN=...` line. Only needed for TV shows
  without an IMDb id. The token is never printed.
- `--offline`: skips linking TV shows to TVmaze.

Linking makes about one request a second, so it takes a few minutes.

## Result

The report on standard output shows items in and out per source, statuses before and after, sections,
covers written, import problems and unmatched items. The last two also become Issues in the app.

The tool exits with code 1 and writes nothing when it finds a value it doesn't know (all of them are
listed), a missing or duplicate source file, or a failed request.

Running it again gives items the same ids, so importing with Merge adds no duplicates. The exception is
an Inventory row with neither a uuid nor a cover file named `<uuid>_cover.<ext>`: its id depends on the
row's position in `games.csv`.
