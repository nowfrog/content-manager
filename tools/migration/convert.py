#!/usr/bin/env python3
"""One-time conversion of the old catalog apps' backups into a Content Manager import zip."""
import argparse
import contextlib
import csv
import difflib
import hashlib
import io
import json
import os
import re
import sqlite3
import sys
import time
import unicodedata
import urllib.error
import urllib.parse
import urllib.request
import uuid
import zipfile
from collections import Counter
from datetime import datetime, timedelta, timezone
from pathlib import Path

USER_AGENT = "content-manager-migration"
TMDB = "https://api.themoviedb.org/3"
TVMAZE = "https://api.tvmaze.com"
MAX_COVER_BYTES = 30_000_000  # the app refuses larger cover entries
HEIC_BRANDS = (b"heic", b"heix", b"hevc", b"heim", b"heis", b"mif1", b"msf1")
CORE_DATA_EPOCH = datetime(2001, 1, 1, tzinfo=timezone.utc)

SOURCES = ("bookbuddy", "moviebuddy", "inventory")
BOOK_SECTIONS = {"Books": "books", "Comics": "comics", "Mangas": "mangas"}
BOOK_STATUSES = {1: "read", 0: "unread"}
MOVIE_SECTIONS = {0: "movies", 1: "tvShows"}
MOVIE_STATUSES = {1: "watched", 0: "didntWatch"}
GAME_STATUSES = {"wishlist": "upcoming", "backlog": "backlog", "playing": "playing", "completed": "played"}
GAME_REGIONS = {"PAL": "pal", "NTSC": "ntsc", "JAPAN": "japan", "ASIA": None, "": None}
PLATFORMS = {
    "pc": "PC", "ds": "Nintendo DS", "3ds": "Nintendo 3DS", "switch": "Nintendo Switch",
    "switch2": "Nintendo Switch 2", "ios": "iOS", "wii": "Wii", "wiiu": "Wii U", "gamecube": "GameCube",
    "gba": "Game Boy Advance", "gbc": "Game Boy Color", "gb": "Game Boy", "snes": "Super Nintendo",
    "nes": "NES", "n64": "Nintendo 64", "psp": "PSP", "ps2": "PlayStation 2", "ps3": "PlayStation 3",
    "ps5": "PlayStation 5",
}
CSV_COLUMNS = ("uuid", "name", "platformName", "status", "coverImageName", "releaseDate",
               "addedToCollectionDate", "region")


class ConversionError(Exception):
    """A problem that stops the conversion; nothing is written."""


class Conversion:
    """Everything collected while reading the sources."""

    def __init__(self):
        self.items = []
        self.covers = {}  # zip path -> bytes
        self.issues = []
        self.unknown = []
        self.before = {source: Counter() for source in SOURCES}
        self.after = {source: [] for source in SOURCES}
        self._ids = set()
        self._dates = {source: set() for source in SOURCES}

    def lookup(self, table, value, what, where):
        """The mapped value; an unmapped one is recorded and fails the run at the end."""
        if value in table:
            return table[value]
        self.unknown.append(f"{where}: unknown {what} {value!r}")
        return None

    def add_issue(self, kind, title, detail):
        self.issues.append({"kind": kind, "title": title, "detail": detail})

    def add_item(self, source, source_id, section, title, date_added, cover=None, has_cover=False, **fields):
        title = title or ""
        if not source_id:
            self.unknown.append(f"{source} '{title}': missing unique id")
        elif (source, source_id) in self._ids:
            self.unknown.append(f"{source} '{title}': duplicate unique id {source_id!r}")
        self._ids.add((source, source_id))
        item_id = str(uuid.uuid5(uuid.NAMESPACE_URL, f"{source}:{source_id}")).upper()

        # Rows sharing a timestamp step forward a second each, so the app's ordering is stable.
        date = (date_added or CORE_DATA_EPOCH).replace(microsecond=0)
        while date in self._dates[source]:
            date += timedelta(seconds=1)
        self._dates[source].add(date)

        item = {
            "id": item_id, "section": section, "title": title, "year": None, "status": None, "notes": "",
            "dateAdded": iso(date), "cover": None, "authors": [], "series": "", "volume": "", "language": "",
            "directors": [], "actors": [], "platform": "", "region": None, "externalIDs": {},
        }
        item.update(fields)
        if has_cover:
            extension = image_extension(cover)
            if extension and len(cover) > MAX_COVER_BYTES:
                self.add_issue("import", title, f"The cover of '{title}' is over 30 MB.")
            elif extension:
                item["cover"] = f"covers/{item_id}.{extension}"
                self.covers[item["cover"]] = bytes(cover)
            else:
                self.add_issue("import", title, f"Couldn't read the cover of '{title}'.")
        self.items.append(item)
        self.after[source].append(item)
        return item


def iso(date):
    return date.strftime("%Y-%m-%dT%H:%M:%SZ")


def image_extension(data):
    if not isinstance(data, bytes):
        return None
    if data.startswith(b"\xff\xd8\xff"):
        return "jpg"
    if data.startswith(b"\x89PNG\r\n\x1a\n"):
        return "png"
    if data[:4] == b"RIFF" and data[8:12] == b"WEBP":
        return "webp"
    if data[4:8] == b"ftyp" and data[8:12] in HEIC_BRANDS:
        return "heic"
    if data.startswith((b"GIF87a", b"GIF89a")):
        return "gif"
    return None


# --- Core Data sources ---------------------------------------------------------------------------

@contextlib.contextmanager
def database(path):
    # Read-only, and without creating side files next to a backup unless it already has a journal.
    immutable = "" if Path(f"{path}-wal").exists() else "&immutable=1"
    with contextlib.closing(sqlite3.connect(f"{path.resolve().as_uri()}?mode=ro{immutable}", uri=True)) as db:
        db.row_factory = sqlite3.Row
        yield db


def grouped(db, query):
    """{owner primary key: [names in query order, without duplicates]}."""
    result = {}
    for owner, name in db.execute(query):
        names = result.setdefault(owner, [])
        if name and name not in names:
            names.append(name)
    return result


def core_data_date(seconds, where, conversion):
    if isinstance(seconds, (int, float)):
        return CORE_DATA_EPOCH + timedelta(seconds=seconds)
    conversion.unknown.append(f"{where}: unknown date added {seconds!r}")
    return None


def volume_text(value):
    if not value:
        return ""
    return str(int(value)) if float(value).is_integer() else str(value)


def read_books(path, conversion):
    with database(path) as db:
        categories = dict(db.execute("SELECT Z_PK, ZNAME FROM ZCATEGORY").fetchall())
        primary = dict(db.execute("SELECT Z_PK, ZDISPLAYNAME FROM ZAUTHOR").fetchall())
        additional = grouped(db, """
            SELECT j.Z_3ADDITIONALAUTHORBOOKS, a.ZDISPLAYNAME FROM Z_2ADDITIONALAUTHORBOOKS j
            JOIN ZAUTHOR a ON a.Z_PK = j.Z_2ADDITIONALAUTHORS ORDER BY a.Z_PK""")
        books = db.execute("""
            SELECT b.*, i.ZIMAGE AS COVER FROM ZBOOK b LEFT JOIN ZIMAGE i ON i.Z_PK = b.ZIMAGE
            ORDER BY b.Z_PK""").fetchall()
    for row in books:
        where = f"BookBuddy '{row['ZTITLE']}'"
        conversion.before["bookbuddy"][str(row["ZSTATUS"])] += 1
        category = categories.get(row["ZCATEGORY"], row["ZCATEGORY"])
        authors = []
        for name in [primary.get(row["ZAUTHORINFO"]), *additional.get(row["Z_PK"], [])]:
            if name and name not in authors:
                authors.append(name)
        conversion.add_item(
            "bookbuddy", row["ZGLOBALUNIQUEID"],
            conversion.lookup(BOOK_SECTIONS, category, "category", where),
            row["ZTITLE"], core_data_date(row["ZADDEDDATE"], where, conversion),
            cover=row["COVER"], has_cover=row["ZIMAGE"] is not None,
            status=conversion.lookup(BOOK_STATUSES, row["ZSTATUS"], "status", where),
            year=row["ZPUBLISHYEAR"] or None, authors=authors, series=row["ZSERIESNAME"] or "",
            volume=volume_text(row["ZSERIESVOLUME"]), language=row["ZLANGUAGE"] or "",
            notes=row["ZNOTES"] or "", externalIDs={"isbn": row["ZISBN"]} if row["ZISBN"] else {})


def external_ids(tmdb, imdb):
    ids = {}
    tmdb = str(tmdb or "").strip()
    if re.fullmatch(r"[0-9]+", tmdb) and int(tmdb):
        ids["tmdb"] = int(tmdb)
    if imdb and imdb.strip():
        ids["imdb"] = imdb.strip()
    return ids


def read_movies(path, conversion):
    with database(path) as db:
        directors = grouped(db, """
            SELECT j.Z_14MOVIES3, d.ZNAME FROM Z_8MOVIES j
            JOIN ZDIRECTOR d ON d.Z_PK = j.Z_8DIRECTORS1 ORDER BY d.Z_PK""")
        actors = grouped(db, """
            SELECT c.ZMOVIE, a.ZNAME FROM ZSINGLECAST c
            JOIN ZACTOR a ON a.Z_PK = c.ZACTOR ORDER BY c.ZORDER, c.Z_PK""")
        movies = db.execute("""
            SELECT m.*, i.ZIMAGE AS COVER FROM ZMOVIE m LEFT JOIN ZIMAGE i ON i.Z_PK = m.ZIMAGE
            ORDER BY m.Z_PK""").fetchall()
    for row in movies:
        where = f"MovieBuddy '{row['ZTITLE']}'"
        loaned = row["ZLOANEDTO"] or ""
        conversion.before["moviebuddy"][loaned or str(row["ZSTATUS"])] += 1
        section = conversion.lookup(MOVIE_SECTIONS, row["ZCONTENTTYPE"], "content type", where)
        status = conversion.lookup(MOVIE_STATUSES, row["ZSTATUS"], "status", where)
        if loaned == "Watching" and section == "tvShows":
            status = "watching"
        elif loaned:
            # Films have no Watching state in the app, so that is unknown too.
            conversion.unknown.append(f"{where}: unknown 'loaned to' value {loaned!r}")
        year = row["ZTVSHOWFIRSTAIRYEAR" if section == "tvShows" else "ZRELEASEYEAR"]
        conversion.add_item(
            "moviebuddy", row["ZGLOBALUNIQUEID"], section, row["ZTITLE"],
            core_data_date(row["ZADDEDDATE"], where, conversion),
            cover=row["COVER"], has_cover=row["ZIMAGE"] is not None,
            status=status, year=year or None, notes=row["ZNOTES"] or "",
            directors=directors.get(row["Z_PK"], []), actors=actors.get(row["Z_PK"], []),
            externalIDs=external_ids(row["ZTMDBID"], row["ZIMDBID"]))


# --- Inventory -----------------------------------------------------------------------------------

def parse_day(text):
    """A 'YYYY-MM-DD' string as midnight UTC, or None."""
    if not re.fullmatch(r"[0-9]{4}-[0-9]{2}-[0-9]{2}", text):
        return None
    try:
        return datetime.strptime(text, "%Y-%m-%d").replace(tzinfo=timezone.utc)
    except ValueError:
        return None


def game_id(row, index):
    """The export leaves `uuid` empty; the cover file is named after the app's own id."""
    named = re.match(r"([0-9A-Fa-f-]{36})_cover\.", row["coverImageName"])
    if row["uuid"] or named:
        return row["uuid"] or named[1]
    # Neither: stable as long as the file doesn't change.
    key = f"{row['name']}|{row['platformName']}|{row['addedToCollectionDate']}|{index}"
    return hashlib.sha1(key.encode("utf-8")).hexdigest()


def read_games(path, conversion):
    try:
        text = path.read_bytes().decode("utf-8-sig")
    except UnicodeDecodeError as error:
        raise ConversionError(f"{path.name} is not valid UTF-8: {error}") from None
    reader = csv.DictReader(io.StringIO(text, newline=""))
    missing = [c for c in CSV_COLUMNS if c not in (reader.fieldnames or [])]
    if missing:
        raise ConversionError(f"{path.name} lacks the column(s): {', '.join(missing)}")
    for index, row in enumerate(reader):
        row = {column: row[column] or "" for column in CSV_COLUMNS}
        where = f"Inventory '{row['name']}'"
        conversion.before["inventory"][row["status"]] += 1
        status = conversion.lookup(GAME_STATUSES, row["status"], "status", where)

        release = row["releaseDate"]
        if not release:
            year = "TBA" if status == "upcoming" else None
        elif parse_day(release):
            year = int(release[:4])
        else:
            year = None
            conversion.unknown.append(f"{where}: unknown release date {release!r}")

        added = parse_day(row["addedToCollectionDate"])
        if not added:
            conversion.unknown.append(f"{where}: unknown date added {row['addedToCollectionDate']!r}")

        cover_name, cover = row["coverImageName"], None
        # Only a plain file name beside the CSV is ever read.
        if cover_name and Path(cover_name).name == cover_name and (path.parent / cover_name).is_file():
            cover = (path.parent / cover_name).read_bytes()

        conversion.add_item(
            "inventory", game_id(row, index), "videogames", row["name"], added,
            cover=cover, has_cover=bool(cover_name), status=status, year=year,
            platform=conversion.lookup(PLATFORMS, row["platformName"], "platform", where),
            region=conversion.lookup(GAME_REGIONS, row["region"], "region", where))


# --- TV shows ------------------------------------------------------------------------------------

def normalize(title):
    decomposed = unicodedata.normalize("NFKD", title or "")
    plain = "".join(c for c in decomposed if not unicodedata.combining(c)).casefold()
    plain = plain.replace("&", " and ").replace("'", "").replace("\u2019", "")
    return " ".join("".join(c if c.isalnum() else " " for c in plain).split())


def names_match(first, second):
    a, b = normalize(first), normalize(second)
    if not a or not b:
        return False
    # One title inside the other, on word boundaries: "Andor" / "Star Wars: Andor". Only good enough
    # because the show was already found by its id, never by title.
    if f" {a} " in f" {b} " or f" {b} " in f" {a} ":
        return True
    return difflib.SequenceMatcher(None, a, b).ratio() >= 0.85


def apply_tvfrog(data, conversion):
    shows = [i for i in conversion.after["moviebuddy"] if i["section"] == "tvShows"]
    for show in shows:
        show["tv"] = {"nextEpisode": None, "allAiredWatched": show["status"] == "watched"}

    watching = {}
    for show in shows:
        if show["status"] == "watching":
            watching.setdefault(normalize(show["title"]), []).append(show)

    def find(key):
        """(show, exact): the one Watching show a normalized TVfrog title stands for, or (None, False)."""
        if key in watching:
            candidates, exact = watching[key], True
        else:
            # Anthologies: TVfrog follows the season ("Show: The Subtitle"), MovieBuddy has "Show".
            candidates = [show for title, group in watching.items()
                          if title and key.startswith(title + " ") for show in group]
            exact = False
        return (candidates[0], exact) if len(candidates) == 1 else (None, False)

    reported = set()

    def unmatched(title, detail):
        if normalize(title) not in reported:
            reported.add(normalize(title))
            conversion.add_issue("unmatched", title, detail)

    found = {normalize(entry["title"]): find(normalize(entry["title"])) for entry in data["following"]}
    claims = {}  # show id -> {normalized TVfrog title: exact}
    for key, (show, exact) in found.items():
        if show:
            claims.setdefault(show["id"], {})[key] = exact

    matched, contested = {}, set()  # normalized TVfrog title -> show; ids claimed by several titles
    for entry in data["following"]:
        key = normalize(entry["title"])
        show, exact = found[key]
        # An exact title beats any prefix; several prefix titles for one show can't be told apart.
        if show and (exact or len(claims[show["id"]]) == 1):
            matched[key] = show
            continue
        if show and not any(claims[show["id"]].values()):
            contested.add(show["id"])
        unmatched(entry["title"], f"TVfrog follows '{entry['title']}', but it doesn't match exactly one "
                                  "TV show being watched in MovieBuddy.")

    followed = {show["id"] for show in matched.values()}
    waiting = {}  # show id -> (TVfrog title, next episode)
    for entry in data["watchlist"]:
        key, episode = normalize(entry["title"]), entry.get("next")
        # A followed title keeps that entry's result; any other must be a show's exact title.
        if key in found:
            show = matched.get(key)
        else:
            show = watching[key][0] if len(watching.get(key, [])) == 1 else None
        if not isinstance(episode, str) or not re.fullmatch(r"S[0-9]{2,}E[0-9]{2,}", episode):
            conversion.unknown.append(f"TVfrog '{entry['title']}': unknown next episode {episode!r}")
        elif not show:
            unmatched(entry["title"], f"TVfrog has a next episode for '{entry['title']}', "
                                      "but no matched TV show.")
        elif show["id"] in waiting:
            first = waiting[show["id"]][0]
            unmatched(entry["title"], f"TVfrog's next episodes for '{first}' and '{entry['title']}' are for "
                                      f"the same TV show: only the one for '{first}' was kept.")
        else:
            waiting[show["id"]] = (entry["title"], episode)
            followed.add(show["id"])

    for show in shows:
        if show["status"] == "watching" and show["id"] not in followed | contested:
            unmatched(show["title"], f"'{show['title']}' is Watching but TVfrog doesn't follow it "
                                     "\u2014 episodes not marked.")

    for show in shows:
        if show["id"] not in followed:
            continue
        next_episode = waiting.get(show["id"], (None, None))[1]
        show["tv"] = {"nextEpisode": next_episode, "allAiredWatched": next_episode is None}


class Fetcher:
    """GET a JSON document, at most one request a second (redirects included that stays under 2/s).

    Returns None for "not found"; every other failure raises.
    """

    INTERVAL = 1.0

    def __init__(self, clock=time.monotonic, sleep=time.sleep):
        self.clock, self.sleep, self.last = clock, sleep, None

    def __call__(self, url, headers):
        request = urllib.request.Request(url)
        for name, value in headers.items():
            # Unredirected, so a token never follows a redirect to another host.
            add = request.add_unredirected_header if name == "Authorization" else request.add_header
            add(name, value)
        for attempt in range(4):
            if self.last is not None:
                wait = self.last + self.INTERVAL - self.clock()
                if wait > 0:
                    self.sleep(wait)
            self.last = self.clock()
            try:
                with urllib.request.urlopen(request, timeout=30) as response:
                    return json.load(response)
            except urllib.error.HTTPError as error:
                error.close()
                if error.code == 404:
                    return None
                if error.code != 429 or attempt == 3:
                    raise
                self.sleep(10)


def read_token(path):
    for line in Path(path).read_text(encoding="utf-8-sig").splitlines():
        name, _, value = line.partition("=")
        if name.strip() == "TMDB_READ_ACCESS_TOKEN" and value.strip():
            return value.strip()
    raise ConversionError("The token file has no TMDB_READ_ACCESS_TOKEN= line.")


def link_shows(conversion, token_file, fetch_json):
    shows = [i for i in conversion.after["moviebuddy"] if i["section"] == "tvShows"]
    needs_tmdb = [s for s in shows if "imdb" not in s["externalIDs"] and "tmdb" in s["externalIDs"]]
    if needs_tmdb and not token_file:
        raise ConversionError(f"{len(needs_tmdb)} TV shows need TMDB to be linked: "
                              "pass --tmdb-token-file or --offline.")
    token = read_token(token_file) if needs_tmdb else None
    fetch = fetch_json or Fetcher()

    def get(url, **extra):
        try:
            return fetch(url, {"User-Agent": USER_AGENT, **extra})
        except Exception as error:
            # The message of an unexpected error could quote the request headers: report only its kind.
            reason = f"HTTP {error.code}" if isinstance(error, urllib.error.HTTPError) else type(error).__name__
            raise ConversionError(f"Request to {url} failed ({reason}). Run again, or use --offline.") from None

    for number, show in enumerate(shows, 1):
        print(f"Linking TV show {number}/{len(shows)}", file=sys.stderr)
        ids, title = show["externalIDs"], show["title"]
        imdb, tvdb = ids.get("imdb"), None
        if not imdb and "tmdb" in ids:
            found = get(f"{TMDB}/tv/{ids['tmdb']}/external_ids", Authorization=f"Bearer {token}") or {}
            imdb, tvdb = found.get("imdb_id"), found.get("tvdb_id")
        match = None
        for key, value in (("imdb", imdb), ("thetvdb", tvdb)):
            if value and not match:
                match = get(f"{TVMAZE}/lookup/shows?{key}={urllib.parse.quote(str(value))}")
        accepted = bool(match) and names_match(match.get("name"), title)
        if match and not accepted:
            # TVmaze often names a show in its original language; its other names are a second call.
            try:
                akas = get(f"{TVMAZE}/shows/{match['id']}/akas") or []
            except ConversionError as error:
                print(error, file=sys.stderr)
                akas = []
            accepted = any(names_match(aka.get("name"), title) for aka in akas)
        if accepted:
            ids["tvmaze"] = match["id"]
            if imdb:
                ids["imdb"] = imdb
        else:
            reason = f"TVmaze has '{match.get('name')}' for it" if match else "TVmaze didn't find it"
            conversion.add_issue("unmatched", title, f"'{title}' isn't linked to TVmaze: {reason}.")


# --- Run -----------------------------------------------------------------------------------------

def find_sources(folder):
    patterns = ("BOOKBUDDY_*.backup", "MOVIEBUDDY_*.backup", "INVENTORY_*/games.csv", "TVFROG_*.json")
    found, problems = [], []
    for pattern in patterns:
        matches = sorted(folder.glob(pattern))
        if len(matches) != 1:
            problems.append(f"expected exactly one {pattern} in {folder}, found {len(matches)}")
        found.extend(matches[:1])
    if problems:
        raise ConversionError("\n".join(problems))
    return found


def write_zip(path, conversion):
    catalog = {
        "format": "content-manager-catalog", "version": 1, "exportedAt": iso(datetime.now(timezone.utc)),
        "items": conversion.items, "issues": conversion.issues,
    }
    partial = path.with_name(path.name + ".partial")
    try:
        with zipfile.ZipFile(partial, "w") as archive:
            archive.writestr("catalog.json", json.dumps(catalog, ensure_ascii=False, indent=1),
                             compress_type=zipfile.ZIP_DEFLATED)
            for name, data in conversion.covers.items():
                archive.writestr(name, data)  # stored: images are already compressed
        os.replace(partial, path)
    finally:
        partial.unlink(missing_ok=True)


def counts(counter):
    return ", ".join(f"{key}={counter[key]}" for key in sorted(counter))


def print_report(conversion):
    for source in SOURCES:
        items = conversion.after[source]
        print(f"{source}: {sum(conversion.before[source].values())} in, {len(items)} out")
        print(f"  before: {counts(conversion.before[source])}")
        print(f"  after: {counts(Counter(i['status'] for i in items))}")
        print(f"  sections: {counts(Counter(i['section'] for i in items))}")
    print(f"Covers written: {len(conversion.covers)}")
    for kind, heading in (("import", "Import problems"), ("unmatched", "Unmatched")):
        issues = [i for i in conversion.issues if i["kind"] == kind]
        print(f"{heading}: {len(issues)}")
        for issue in issues:
            print(f"  {issue['detail']}")


def convert(backups, out, token_file=None, offline=False, fetch_json=None):
    books, movies, games, frog = find_sources(backups)
    conversion = Conversion()
    read_books(books, conversion)
    read_movies(movies, conversion)
    read_games(games, conversion)
    apply_tvfrog(json.loads(frog.read_text(encoding="utf-8-sig")), conversion)
    if conversion.unknown:
        raise ConversionError("Unknown source values, nothing written:\n  " + "\n  ".join(conversion.unknown))
    if not offline:
        link_shows(conversion, token_file, fetch_json)
    write_zip(out, conversion)
    print_report(conversion)


def main(argv=None, fetch_json=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--backups", type=Path, required=True, help="folder with the four source exports")
    parser.add_argument("--out", type=Path, required=True, help="zip to write")
    parser.add_argument("--tmdb-token-file", type=Path, help="file with a TMDB_READ_ACCESS_TOKEN= line")
    parser.add_argument("--offline", action="store_true", help="don't link TV shows online")
    args = parser.parse_args(argv)
    try:
        convert(args.backups, args.out, args.tmdb_token_file, args.offline, fetch_json)
    except (ConversionError, OSError, sqlite3.Error, csv.Error, KeyError, TypeError,
            ValueError) as error:  # ValueError covers bad JSON and bad encodings
        message = f"missing key {error}" if isinstance(error, KeyError) else error
        print(f"Error: {message}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    # Titles must print whatever the console's code page is.
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    sys.stderr.reconfigure(encoding="utf-8", errors="replace")
    sys.exit(main())
