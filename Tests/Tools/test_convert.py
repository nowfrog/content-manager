import contextlib
import hashlib
import importlib.util
import io
import json
import sqlite3
import subprocess
import sys
import tempfile
import unittest
import urllib.error
import uuid
import zipfile
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / "tools" / "migration" / "convert.py"

JPG = b"\xff\xd8\xff\xe0synthetic"
PNG = b"\x89PNG\r\n\x1a\nsynthetic"
WEBP = b"RIFF\x04\x00\x00\x00WEBPsynthetic"
HEIC = b"\x00\x00\x00\x18ftypheicsynthetic"
GIF = b"GIF89asynthetic"

CSV_HEADER = ("uuid,name,platformName,isDigital,rating,status,coverImageName,backCoverImageName,releaseDate,"
              "addedToCollectionDate,startedPlayingDate,completedDate,developerName,publisherName,region,tags,"
              "tagColors,ean")
ITEM_KEYS = {"id", "section", "title", "year", "status", "notes", "dateAdded", "cover", "authors", "series",
             "volume", "language", "directors", "actors", "platform", "region", "externalIDs", "tv"}
T0 = 800_000_000.5  # 2026-05-09T06:13:20Z


def load():
    spec = importlib.util.spec_from_file_location("convert", SCRIPT)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def insert(db, table, rows):
    for row in rows:
        db.execute(f"INSERT INTO {table} ({','.join(row)}) VALUES ({','.join('?' * len(row))})", list(row.values()))


def make_books(path, books=None):
    with contextlib.closing(sqlite3.connect(path)) as db, db:
        db.executescript("""
            CREATE TABLE ZBOOK (Z_PK INTEGER PRIMARY KEY, ZSTATUS, ZPUBLISHYEAR, ZAUTHORINFO, ZCATEGORY, ZIMAGE,
                ZADDEDDATE, ZSERIESVOLUME, ZGLOBALUNIQUEID, ZISBN, ZLANGUAGE, ZNOTES, ZSERIESNAME, ZTITLE);
            CREATE TABLE ZAUTHOR (Z_PK INTEGER PRIMARY KEY, ZDISPLAYNAME);
            CREATE TABLE Z_2ADDITIONALAUTHORBOOKS (Z_2ADDITIONALAUTHORS, Z_3ADDITIONALAUTHORBOOKS);
            CREATE TABLE ZIMAGE (Z_PK INTEGER PRIMARY KEY, ZIMAGE BLOB);
            CREATE TABLE ZCATEGORY (Z_PK INTEGER PRIMARY KEY, ZNAME);
        """)
        insert(db, "ZCATEGORY", [{"Z_PK": 1, "ZNAME": "Books"}, {"Z_PK": 2, "ZNAME": "Comics"},
                                 {"Z_PK": 3, "ZNAME": "Mangas"}, {"Z_PK": 4, "ZNAME": "Posters"}])
        insert(db, "ZAUTHOR", [{"Z_PK": 1, "ZDISPLAYNAME": "Extra One"}, {"Z_PK": 2, "ZDISPLAYNAME": "Main Writer"},
                               {"Z_PK": 3, "ZDISPLAYNAME": "Extra Two"}])
        insert(db, "ZIMAGE", [{"Z_PK": 1, "ZIMAGE": HEIC}, {"Z_PK": 2, "ZIMAGE": b"nonsense"},
                              {"Z_PK": 3, "ZIMAGE": GIF}])
        insert(db, "ZBOOK", books if books is not None else [
            {"Z_PK": 1, "ZSTATUS": 1, "ZPUBLISHYEAR": 1999, "ZAUTHORINFO": 2, "ZCATEGORY": 1, "ZIMAGE": 1,
             "ZADDEDDATE": T0, "ZSERIESVOLUME": 3.0, "ZGLOBALUNIQUEID": "B-1", "ZISBN": "9780000000000",
             "ZLANGUAGE": "English", "ZNOTES": "A note", "ZSERIESNAME": "Saga", "ZTITLE": "Test Book"},
            {"Z_PK": 2, "ZSTATUS": 0, "ZPUBLISHYEAR": 0, "ZCATEGORY": 2, "ZIMAGE": 2, "ZADDEDDATE": T0,
             "ZSERIESVOLUME": 3.5, "ZGLOBALUNIQUEID": "B-2", "ZTITLE": "Test Comic"},
            {"Z_PK": 3, "ZSTATUS": 0, "ZCATEGORY": 3, "ZIMAGE": 3, "ZADDEDDATE": T0 + 1, "ZSERIESVOLUME": 0,
             "ZGLOBALUNIQUEID": "B-3", "ZTITLE": "Test Manga"},
        ])
        insert(db, "Z_2ADDITIONALAUTHORBOOKS", [
            {"Z_2ADDITIONALAUTHORS": a, "Z_3ADDITIONALAUTHORBOOKS": 1} for a in (3, 2, 1)])


def show(pk, title, status=0, loaned=None, imdb=None, tmdb=None, kind=1, **extra):
    return {"Z_PK": pk, "ZCONTENTTYPE": kind, "ZSTATUS": status, "ZLOANEDTO": loaned, "ZIMDBID": imdb,
            "ZTMDBID": tmdb, "ZTVSHOWFIRSTAIRYEAR": 2010, "ZADDEDDATE": T0 + pk * 10,
            "ZGLOBALUNIQUEID": f"M-{pk}", "ZTITLE": title, **extra}


def make_movies(path, movies=None):
    with contextlib.closing(sqlite3.connect(path)) as db, db:
        db.executescript("""
            CREATE TABLE ZMOVIE (Z_PK INTEGER PRIMARY KEY, ZCONTENTTYPE, ZSTATUS, ZRELEASEYEAR, ZTVSHOWFIRSTAIRYEAR,
                ZIMAGE, ZADDEDDATE, ZGLOBALUNIQUEID, ZIMDBID, ZLOANEDTO, ZNOTES, ZTITLE, ZTMDBID);
            CREATE TABLE ZIMAGE (Z_PK INTEGER PRIMARY KEY, ZIMAGE BLOB);
            CREATE TABLE ZDIRECTOR (Z_PK INTEGER PRIMARY KEY, ZNAME);
            CREATE TABLE Z_8MOVIES (Z_8DIRECTORS1, Z_14MOVIES3);
            CREATE TABLE ZACTOR (Z_PK INTEGER PRIMARY KEY, ZNAME);
            CREATE TABLE ZSINGLECAST (Z_PK INTEGER PRIMARY KEY, ZORDER, ZACTOR, ZMOVIE);
        """)
        insert(db, "ZIMAGE", [{"Z_PK": 1, "ZIMAGE": JPG}])
        insert(db, "ZMOVIE", movies if movies is not None else [
            show(1, "Test Film", status=1, kind=0, ZRELEASEYEAR=1984, ZIMAGE=1, imdb="tt0000001", tmdb="11",
                 ZNOTES="Seen twice"),
            show(2, "Sample Show", loaned="Watching", imdb="tt0000002", tmdb="22"),
            show(3, "Fish & Chips: Café", loaned="Watching", tmdb="33"),
            show(4, "Done Show", status=1, imdb="", tmdb="not-a-number"),
            show(5, "Idle Show", loaned=""),
        ])
        insert(db, "ZDIRECTOR", [{"Z_PK": 1, "ZNAME": "First Director"}, {"Z_PK": 2, "ZNAME": "Second Director"}])
        insert(db, "Z_8MOVIES", [{"Z_8DIRECTORS1": 2, "Z_14MOVIES3": 1}, {"Z_8DIRECTORS1": 1, "Z_14MOVIES3": 1}])
        insert(db, "ZACTOR", [{"Z_PK": 1, "ZNAME": "Actor B"}, {"Z_PK": 2, "ZNAME": "Actor A"}])
        insert(db, "ZSINGLECAST", [{"ZORDER": 1, "ZACTOR": 1, "ZMOVIE": 1}, {"ZORDER": 0, "ZACTOR": 2, "ZMOVIE": 1},
                                   {"ZORDER": 2, "ZACTOR": 2, "ZMOVIE": 1}])


def game(uuid, name, platform="pc", status="completed", cover="", release="2001-02-03",
         added="2026-01-02", region=""):
    return f"{uuid},{name},{platform},0,,{status},{cover},,{release},{added},,,,,{region},,,"


GAMES = [
    game("G-1", "Test Game", "3ds", "completed", "one.png", region="PAL"),
    game("G-2", "Future Game", "switch2", "wishlist", "two.webp", release="", region="NTSC"),
    game("G-3", "Old Game", "snes", "backlog", "gone.jpg", release="", region="JAPAN"),
    game("G-4", "Now Game", "pc", "playing", added="2026-01-03"),
]

FROG = {
    "source": "s", "episodeDataProvider": "p", "note": "n",
    "watchlist": [{"title": "sample show", "next": "S01E18", "left": 2, "nextTitle": "x"},
                  {"title": "Ghost Show", "next": "S02E01", "left": 1, "nextTitle": "y"}],
    "following": [{"title": "Sample Show", "premiered": 2010, "status": "Running"},
                  {"title": "Fish and Chips - Cafe", "premiered": 2011, "status": "Ended"},
                  {"title": "Ghost Show", "premiered": 2012, "status": "Ended"},
                  {"title": "Done Show", "premiered": 2013, "status": "Ended"}],
}


class Fixture(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        root = Path(self.tmp.name)
        self.dir = root / "backups"
        self.inventory = self.dir / "INVENTORY_1"
        self.inventory.mkdir(parents=True)
        self.out = root / "out.zip"
        self.token = root / "keys.txt"
        self.token.write_text("OTHER=1\nTMDB_READ_ACCESS_TOKEN=secret-token\n", encoding="utf-8")
        make_books(self.dir / "BOOKBUDDY_1.backup")
        make_movies(self.dir / "MOVIEBUDDY_1.backup")
        self.write_games(GAMES)
        (self.inventory / "one.png").write_bytes(PNG)
        (self.inventory / "two.webp").write_bytes(WEBP)
        self.write_frog(FROG)
        self.convert = load()

    def write_games(self, rows):
        (self.inventory / "games.csv").write_text("\n".join([CSV_HEADER, *rows]) + "\n", encoding="utf-8")

    def write_frog(self, data):
        (self.dir / "TVFROG_1.json").write_text(json.dumps(data), encoding="utf-8")

    def run_tool(self, *args, fetch=None):
        out, err = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            code = self.convert.main(["--backups", str(self.dir), "--out", str(self.out), *args], fetch_json=fetch)
        return code, out.getvalue(), err.getvalue()

    def catalog(self):
        with zipfile.ZipFile(self.out) as z:
            return json.loads(z.read("catalog.json"))

    def items(self):
        return {i["title"]: i for i in self.catalog()["items"]}

    def offline(self):
        code, out, err = self.run_tool("--offline")
        self.assertEqual(code, 0, err)
        return out


class MappingTests(Fixture):
    def test_books(self):
        self.offline()
        book, comic, manga = (self.items()[t] for t in ("Test Book", "Test Comic", "Test Manga"))
        self.assertEqual((book["section"], book["status"], book["year"]), ("books", "read", 1999))
        self.assertEqual((comic["section"], comic["status"], comic["year"]), ("comics", "unread", None))
        self.assertEqual((manga["section"], manga["year"]), ("mangas", None))
        self.assertEqual(book["authors"], ["Main Writer", "Extra One", "Extra Two"])
        self.assertEqual(comic["authors"], [])
        self.assertEqual([book["volume"], comic["volume"], manga["volume"]], ["3", "3.5", ""])
        self.assertEqual((book["series"], book["language"], book["notes"]), ("Saga", "English", "A note"))
        self.assertEqual(book["externalIDs"], {"isbn": "9780000000000"})
        self.assertNotIn("tv", book)

    def test_movies_and_shows(self):
        self.offline()
        film = self.items()["Test Film"]
        self.assertEqual((film["section"], film["status"], film["year"]), ("movies", "watched", 1984))
        self.assertEqual(film["directors"], ["First Director", "Second Director"])
        self.assertEqual(film["actors"], ["Actor A", "Actor B"])
        self.assertEqual(film["externalIDs"], {"tmdb": 11, "imdb": "tt0000001"})
        self.assertEqual(film["notes"], "Seen twice")
        self.assertNotIn("tv", film)
        items = self.items()
        self.assertEqual((items["Sample Show"]["section"], items["Sample Show"]["status"],
                          items["Sample Show"]["year"]), ("tvShows", "watching", 2010))
        self.assertEqual((items["Done Show"]["status"], items["Idle Show"]["status"]), ("watched", "didntWatch"))
        self.assertEqual(items["Done Show"]["externalIDs"], {})

    def test_games(self):
        self.offline()
        items = self.items()
        rows = [(items[t]["section"], items[t]["status"], items[t]["platform"], items[t]["region"], items[t]["year"])
                for t in ("Test Game", "Future Game", "Old Game", "Now Game")]
        self.assertEqual(rows, [
            ("videogames", "played", "Nintendo 3DS", "pal", 2001),
            ("videogames", "upcoming", "Nintendo Switch 2", "ntsc", "TBA"),
            ("videogames", "backlog", "Super Nintendo", "japan", None),
            ("videogames", "playing", "PC", None, 2001),
        ])
        self.assertEqual(items["Now Game"]["dateAdded"], "2026-01-03T00:00:00Z")

    def test_ids_are_uuid5_and_stable(self):
        self.offline()
        first = {t: i["id"] for t, i in self.items().items()}
        self.offline()
        self.assertEqual(first, {t: i["id"] for t, i in self.items().items()})
        for title, key in (("Test Book", "bookbuddy:B-1"), ("Test Film", "moviebuddy:M-1"),
                           ("Test Game", "inventory:G-1")):
            self.assertEqual(first[title], str(uuid.uuid5(uuid.NAMESPACE_URL, key)).upper())

    def test_date_added_is_distinct_in_source_order(self):
        self.offline()
        items = self.items()
        self.assertEqual([items[t]["dateAdded"] for t in ("Test Book", "Test Comic", "Test Manga")],
                         ["2026-05-09T06:13:20Z", "2026-05-09T06:13:21Z", "2026-05-09T06:13:22Z"])
        self.assertEqual([items[t]["dateAdded"] for t in ("Test Game", "Future Game", "Old Game")],
                         ["2026-01-02T00:00:00Z", "2026-01-02T00:00:01Z", "2026-01-02T00:00:02Z"])

    def test_zip_layout_covers_and_cover_issues(self):
        out = self.offline()
        catalog = self.catalog()
        self.assertEqual(set(catalog), {"format", "version", "exportedAt", "items", "issues"})
        self.assertEqual((catalog["format"], catalog["version"]), ("content-manager-catalog", 1))
        self.assertRegex(catalog["exportedAt"], r"^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ$")
        for item in catalog["items"]:
            self.assertEqual(set(item) | {"tv"}, ITEM_KEYS)
        items = self.items()
        expected = {"Test Book": ("heic", HEIC), "Test Manga": ("gif", GIF), "Test Film": ("jpg", JPG),
                    "Test Game": ("png", PNG), "Future Game": ("webp", WEBP)}
        with zipfile.ZipFile(self.out) as z:
            self.assertEqual(len(z.namelist()), 1 + len(expected))
            for title, (ext, data) in expected.items():
                path = f"covers/{items[title]['id']}.{ext}"
                self.assertEqual(items[title]["cover"], path)
                self.assertEqual(z.read(path), data)
        self.assertIsNone(items["Test Comic"]["cover"])
        self.assertIsNone(items["Old Game"]["cover"])
        details = [(i["kind"], i["detail"]) for i in catalog["issues"] if i["kind"] == "import"]
        self.assertEqual(details, [("import", "Couldn't read the cover of 'Test Comic'."),
                                   ("import", "Couldn't read the cover of 'Old Game'.")])
        self.assertIn("Covers written: 5", out)

    def test_cover_name_cannot_leave_the_inventory_folder(self):
        (self.dir / "outside.png").write_bytes(PNG)
        self.write_games([game("G-1", "Sneaky", cover="../outside.png")])
        self.offline()
        self.assertIsNone(self.items()["Sneaky"]["cover"])

    def test_report_counts_before_and_after(self):
        out = self.offline()
        for text in ("bookbuddy: 3 in, 3 out", "moviebuddy: 5 in, 5 out", "inventory: 4 in, 4 out",
                     "before: 0=2, 1=1", "after: read=1, unread=2", "before: 0=1, 1=2, Watching=2",
                     "before: backlog=1, completed=1, playing=1, wishlist=1",
                     "sections: books=1, comics=1, mangas=1"):
            self.assertIn(text, out)


    def test_asia_region_becomes_no_region_without_an_issue(self):
        self.write_games([game("G-1", "Test Game", region="ASIA")])
        code, _, err = self.run_tool("--offline")
        self.assertEqual(code, 0, err)
        catalog = self.catalog()
        self.assertEqual([i["region"] for i in catalog["items"] if i["section"] == "videogames"], [None])
        self.assertEqual([i for i in catalog["issues"] if i["title"] == "Test Game"
                          and i["kind"] != "cover"], [])


class FailureTests(Fixture):
    def test_unknown_values_exit_1_listing_every_one(self):
        (self.dir / "BOOKBUDDY_1.backup").unlink()
        make_books(self.dir / "BOOKBUDDY_1.backup", [
            {"Z_PK": 1, "ZSTATUS": 2, "ZCATEGORY": 4, "ZADDEDDATE": T0, "ZGLOBALUNIQUEID": "B-1", "ZTITLE": "A"}])
        (self.dir / "MOVIEBUDDY_1.backup").unlink()
        make_movies(self.dir / "MOVIEBUDDY_1.backup", [show(1, "B", loaned="Somebody"), show(2, "C", kind=7)])
        self.write_games([game("G-1", "D", "vectrex", "dropped", region="SECAM", release="soon")])
        self.write_frog({**FROG, "watchlist": [{"title": "E", "next": "episode 3"}]})
        r = subprocess.run([sys.executable, str(SCRIPT), "--backups", str(self.dir), "--out", str(self.out),
                            "--offline"], capture_output=True, text=True, encoding="utf-8")
        self.assertEqual(r.returncode, 1, r.stdout)
        for value in ("'Posters'", "status 2", "'Somebody'", "content type 7", "'vectrex'", "'dropped'",
                      "'SECAM'", "'soon'", "'episode 3'"):
            self.assertIn(value, r.stderr)
        self.assertFalse(self.out.exists())

    def test_missing_or_ambiguous_source_fails(self):
        make_books(self.dir / "BOOKBUDDY_2.backup")
        (self.dir / "TVFROG_1.json").unlink()
        code, _, err = self.run_tool("--offline")
        self.assertEqual(code, 1)
        self.assertIn("BOOKBUDDY_*.backup", err)
        self.assertIn("TVFROG_*.json", err)
        self.assertFalse(self.out.exists())

    def test_missing_csv_column_fails(self):
        (self.inventory / "games.csv").write_text("uuid,name\nG-1,A\n", encoding="utf-8")
        code, _, err = self.run_tool("--offline")
        self.assertEqual(code, 1)
        self.assertIn("platformName", err)

    def test_invalid_utf8_csv_fails(self):
        (self.inventory / "games.csv").write_bytes(CSV_HEADER.encode() + b"\nG-1,Pok\xe9,pc\n")
        code, _, err = self.run_tool("--offline")
        self.assertEqual(code, 1)
        self.assertIn("UTF-8", err)

    def test_duplicate_source_id_fails(self):
        self.write_games([game("G-1", "A"), game("G-1", "B")])
        code, _, err = self.run_tool("--offline")
        self.assertEqual(code, 1)
        self.assertIn("'G-1'", err)


class InventoryIdTests(Fixture):
    COVER_ID = "0A1B2C3D-1111-2222-3333-444455556666"

    def ids(self):
        self.offline()
        return {t: i["id"] for t, i in self.items().items() if i["section"] == "videogames"}

    def expected(self, source_id):
        return str(uuid.uuid5(uuid.NAMESPACE_URL, f"inventory:{source_id}")).upper()

    def test_empty_uuid_uses_the_cover_name_then_a_row_hash(self):
        cover = f"{self.COVER_ID}_cover.png"
        (self.inventory / cover).write_bytes(PNG)
        self.write_games([game("", "Covered", cover=cover), game("", "Bare"), game("", "Bare"),
                          game("", "Odd Cover", cover="one.png"), game("G-9", "Has Uuid", cover="x_cover.png")])
        first = self.ids()
        self.assertEqual(first["Covered"], self.expected(self.COVER_ID))
        self.assertEqual(first["Has Uuid"], self.expected("G-9"))
        digest = hashlib.sha1(b"Odd Cover|pc|2026-01-02|3").hexdigest()
        self.assertEqual(first["Odd Cover"], self.expected(digest))
        self.assertEqual(first, self.ids())
        self.assertEqual(len({i["id"] for i in self.catalog()["items"]}), len(self.catalog()["items"]))

    def test_identical_rows_without_uuid_or_cover_stay_distinct(self):
        self.write_games([game("", "Bare"), game("", "Bare")])
        self.offline()
        ids = [i["id"] for i in self.catalog()["items"] if i["title"] == "Bare"]
        self.assertEqual(ids, [self.expected(hashlib.sha1(f"Bare|pc|2026-01-02|{n}".encode()).hexdigest())
                               for n in (0, 1)])

    def test_two_rows_with_the_same_cover_id_are_fatal(self):
        cover = f"{self.COVER_ID}_cover.png"
        self.write_games([game("", "A", cover=cover), game("", "B", cover=cover)])
        code, _, err = self.run_tool("--offline")
        self.assertEqual(code, 1)
        self.assertIn(self.COVER_ID, err)


class TVfrogTests(Fixture):
    def test_watching_show_tvfrog_does_not_follow_is_unmatched(self):
        self.write_frog({**FROG, "watchlist": [], "following": []})
        self.offline()
        details = [i["detail"] for i in self.catalog()["issues"] if i["kind"] == "unmatched"]
        self.assertEqual(details, [
            f"'{t}' is Watching but TVfrog doesn't follow it — episodes not marked."
            for t in ("Sample Show", "Fish & Chips: Caf\u00e9")])
        self.assertEqual(self.items()["Sample Show"]["tv"], {"nextEpisode": None, "allAiredWatched": False})

    def test_next_episode_all_aired_and_unmatched(self):
        out = self.offline()
        items = self.items()
        self.assertEqual(items["Sample Show"]["tv"], {"nextEpisode": "S01E18", "allAiredWatched": False})
        self.assertEqual(items["Fish & Chips: Café"]["tv"], {"nextEpisode": None, "allAiredWatched": True})
        self.assertEqual(items["Done Show"]["tv"], {"nextEpisode": None, "allAiredWatched": True})
        self.assertEqual(items["Idle Show"]["tv"], {"nextEpisode": None, "allAiredWatched": False})
        unmatched = [i["title"] for i in self.catalog()["issues"] if i["kind"] == "unmatched"]
        # Ghost Show is not in MovieBuddy; Done Show is there but not being watched.
        self.assertEqual(unmatched, ["Ghost Show", "Done Show"])
        self.assertNotIn("Ghost Show", items)
        self.assertIn("Ghost Show", out)


class TVfrogPrefixTests(Fixture):
    def convert_frog(self, shows, following, watchlist=()):
        (self.dir / "MOVIEBUDDY_1.backup").unlink()
        make_movies(self.dir / "MOVIEBUDDY_1.backup",
                    [show(n, title, loaned="Watching") for n, title in enumerate(shows, 1)])
        self.write_frog({"following": [{"title": t} for t in following],
                         "watchlist": [{"title": t, "next": e} for t, e in watchlist]})
        self.offline()
        unmatched = [(i["title"], "doesn't follow" in i["detail"])
                     for i in self.catalog()["issues"] if i["kind"] == "unmatched"]
        return [i["tv"] for i in self.catalog()["items"] if i["section"] == "tvShows"], unmatched

    def test_base_title_matches_a_season_title(self):
        for season in ("Sample: The Subtitle Story", "Sample and the Something"):
            tv, unmatched = self.convert_frog(["Sample"], [season], [(season, "S02E03")])
            self.assertEqual(tv, [{"nextEpisode": "S02E03", "allAiredWatched": False}])
            self.assertEqual(unmatched, [])

    def test_prefix_match_without_a_watchlist_entry_is_all_aired(self):
        tv, unmatched = self.convert_frog(["Sample"], ["Sample: The Subtitle"])
        self.assertEqual(tv, [{"nextEpisode": None, "allAiredWatched": True}])
        self.assertEqual(unmatched, [])

    def test_exact_match_wins_over_prefix(self):
        tv, unmatched = self.convert_frog(["Sample", "Sample the Thing"], ["Sample the Thing"])
        self.assertEqual([t["allAiredWatched"] for t in tv], [False, True])
        self.assertEqual(unmatched, [("Sample", True)])

    def test_two_qualifying_shows_stay_unmatched(self):
        tv, unmatched = self.convert_frog(["Sample", "Sample the"], ["Sample the Thing"],
                                          [("Sample the Thing", "S01E02")])
        self.assertEqual(tv, [{"nextEpisode": None, "allAiredWatched": False}] * 2)
        self.assertEqual(unmatched, [("Sample the Thing", False), ("Sample", True), ("Sample the", True)])

    def test_no_prefix_match_when_the_word_continues(self):
        tv, unmatched = self.convert_frog(["Show"], ["Showcase"])
        self.assertEqual(tv, [{"nextEpisode": None, "allAiredWatched": False}])
        self.assertEqual(unmatched, [("Showcase", False), ("Show", True)])

    def test_a_spin_off_never_overrides_the_exactly_followed_show(self):
        tv, unmatched = self.convert_frog(["Sample"], ["Sample", "Sample: Spin-off"],
                                          [("Sample: Spin-off", "S05E05")])
        self.assertEqual(tv, [{"nextEpisode": None, "allAiredWatched": True}])
        self.assertEqual(unmatched, [("Sample: Spin-off", False)])

    def test_two_season_titles_for_one_show_stay_unmatched(self):
        tv, unmatched = self.convert_frog(["Sample"], ["Sample: One", "Sample: Two"])
        self.assertEqual(tv, [{"nextEpisode": None, "allAiredWatched": False}])
        self.assertEqual(unmatched, [("Sample: One", False), ("Sample: Two", False)])


class WatchlistTests(Fixture):
    convert_frog = TVfrogPrefixTests.convert_frog

    def issues(self):
        return [i["detail"] for i in self.catalog()["issues"] if i["kind"] == "unmatched"]

    def test_unfollowed_title_is_never_prefix_matched(self):
        tv, unmatched = self.convert_frog(["Sample"], ["Sample"],
                                          [("Sample", "S01E01"), ("Sample: Spin-off", "S05E05")])
        self.assertEqual(tv, [{"nextEpisode": "S01E01", "allAiredWatched": False}])
        self.assertEqual(unmatched, [("Sample: Spin-off", False)])

    def test_unfollowed_title_matches_exactly(self):
        tv, unmatched = self.convert_frog(["Sample"], ["Sample: The Subtitle"], [("sample", "S02E02")])
        self.assertEqual(tv, [{"nextEpisode": "S02E02", "allAiredWatched": False}])
        self.assertEqual(unmatched, [])

    def test_second_entry_for_a_show_never_overwrites_the_first(self):
        tv, unmatched = self.convert_frog(["Sample"], ["Sample: The Subtitle"],
                                          [("Sample", "S01E01"), ("Sample: The Subtitle", "S05E05")])
        self.assertEqual(tv, [{"nextEpisode": "S01E01", "allAiredWatched": False}])
        self.assertEqual(unmatched, [("Sample: The Subtitle", False)])
        self.assertIn("'Sample'", self.issues()[0])
        self.assertIn("'Sample: The Subtitle'", self.issues()[0])


class CoverAndErrorTests(Fixture):
    def cover_of(self, data):
        (self.inventory / "one.png").write_bytes(data)
        self.offline()
        details = [i["detail"] for i in self.catalog()["issues"] if "'Test Game'" in i["detail"]]
        return self.items()["Test Game"]["cover"], details

    def test_cover_over_30_mb_is_left_out(self):
        cover, details = self.cover_of(PNG + bytes(30_000_000))
        self.assertIsNone(cover)
        self.assertEqual(details, ["The cover of 'Test Game' is over 30 MB."])

    def test_only_heic_brands_are_heic(self):
        for brand in (b"heic", b"heix", b"hevc", b"heim", b"heis", b"mif1", b"msf1"):
            self.assertEqual(self.convert.image_extension(b"\0\0\0\x18ftyp" + brand), "heic", brand)
        for brand in (b"avif", b"mp42", b"isom"):
            cover, details = self.cover_of(b"\0\0\0\x18ftyp" + brand)
            self.assertIsNone(cover, brand)
            self.assertEqual(details, ["Couldn't read the cover of 'Test Game'."])

    def test_malformed_input_is_a_one_line_error(self):
        broken = [
            lambda: self.write_frog([1, 2]),  # TypeError
            lambda: (self.dir / "TVFROG_1.json").write_bytes(b"\xff\xfe{"),  # UnicodeDecodeError
            lambda: self.write_games([game("G-1", "A") + "\n" + "x" * 200_000]),  # csv.Error
            lambda: make_books_year(self.dir / "BOOKBUDDY_1.backup"),  # ValueError
        ]
        for number, damage in enumerate(broken):
            self.write_frog(FROG)
            self.write_games(GAMES)
            damage()
            code, _, err = self.run_tool("--offline")
            self.assertEqual(code, 1, number)
            self.assertRegex(err, r"\AError: [^\n]+\n\Z", number)
            self.assertFalse(self.out.exists())


def make_books_year(path):
    path.unlink()
    make_books(path, [{"Z_PK": 1, "ZSTATUS": 1, "ZCATEGORY": 1, "ZADDEDDATE": T0, "ZSERIESVOLUME": "three",
                       "ZGLOBALUNIQUEID": "B-1", "ZTITLE": "A"}])


class LinkingTests(Fixture):
    def fake(self, responses):
        self.calls = []

        def fetch(url, headers):
            self.calls.append((url, headers))
            return responses.get(url)
        return fetch

    def test_accepts_matching_names_and_rejects_others(self):
        maze = "https://api.tvmaze.com/lookup/shows?"
        fetch = self.fake({
            maze + "imdb=tt0000002": {"id": 100, "name": "Sample Show!"},
            "https://api.themoviedb.org/3/tv/33/external_ids": {"imdb_id": "tt0000003", "tvdb_id": 555},
            maze + "thetvdb=555": {"id": 200, "name": "Fish and Chips Cafe"},
        })
        code, _, err = self.run_tool("--tmdb-token-file", str(self.token), fetch=fetch)
        self.assertEqual(code, 0, err)
        items = self.items()
        self.assertEqual(items["Sample Show"]["externalIDs"], {"tmdb": 22, "imdb": "tt0000002", "tvmaze": 100})
        self.assertEqual(items["Fish & Chips: Café"]["externalIDs"],
                         {"tmdb": 33, "imdb": "tt0000003", "tvmaze": 200})
        # A show with its own IMDb id never needs TMDB; movies are never looked up.
        self.assertEqual([u for u, _ in self.calls], [
            maze + "imdb=tt0000002", "https://api.themoviedb.org/3/tv/33/external_ids",
            maze + "imdb=tt0000003", maze + "thetvdb=555"])
        for url, headers in self.calls:
            self.assertEqual(headers["User-Agent"], "content-manager-migration")
            self.assertEqual(headers.get("Authorization"),
                             "Bearer secret-token" if "themoviedb" in url else None)
        unlinked = [i["title"] for i in self.catalog()["issues"] if "TVmaze" in i["detail"]]
        self.assertEqual(unlinked, ["Done Show", "Idle Show"])

    def test_different_name_is_not_linked(self):
        fetch = self.fake({"https://api.tvmaze.com/lookup/shows?imdb=tt0000002":
                           {"id": 100, "name": "Something Else Entirely"}})
        code, out, err = self.run_tool("--tmdb-token-file", str(self.token), fetch=fetch)
        self.assertEqual(code, 0, err)
        self.assertNotIn("tvmaze", self.items()["Sample Show"]["externalIDs"])
        self.assertIn("Sample Show", [i["title"] for i in self.catalog()["issues"] if i["kind"] == "unmatched"])
        self.assertNotIn("secret-token", out + err)

    def test_close_name_is_accepted(self):
        self.assertTrue(self.convert.names_match("The Sample Shows", "The Sample Show"))
        self.assertFalse(self.convert.names_match("", ""))
        self.assertFalse(self.convert.names_match("Sample Show", "Another Thing"))

    def test_offline_makes_no_network_calls(self):
        def fail(*_):
            self.fail("network used")
        with mock.patch("urllib.request.urlopen", fail):
            code, _, err = self.run_tool("--offline", fetch=fail)
        self.assertEqual(code, 0, err)

    def test_token_is_required_when_tmdb_is_needed(self):
        code, _, err = self.run_tool(fetch=self.fake({}))
        self.assertEqual(code, 1)
        self.assertIn("--tmdb-token-file", err)
        self.assertEqual(self.calls, [])

    def test_network_failure_stops_without_leaking_the_token(self):
        def boom(url, headers):
            raise OSError(f"bad header {headers.get('Authorization')}")
        code, out, err = self.run_tool("--tmdb-token-file", str(self.token), fetch=boom)
        self.assertEqual(code, 1)
        self.assertNotIn("secret-token", out + err)
        self.assertFalse(self.out.exists())


class AkaTests(Fixture):
    LOOKUP = "https://api.tvmaze.com/lookup/shows?imdb=tt0000002"
    AKAS = "https://api.tvmaze.com/shows/100/akas"

    def link(self, title, name, akas=None, akas_error=None):
        (self.dir / "MOVIEBUDDY_1.backup").unlink()
        make_movies(self.dir / "MOVIEBUDDY_1.backup", [show(1, title, imdb="tt0000002")])
        self.write_frog({"following": [], "watchlist": []})
        calls = []

        def fetch(url, headers):
            calls.append(url)
            self.assertEqual(headers, {"User-Agent": "content-manager-migration"})
            if url == self.AKAS:
                if akas_error:
                    raise akas_error
                return akas
            return {"id": 100, "name": name} if url == self.LOOKUP else None

        code, _, err = self.run_tool(fetch=fetch)
        self.assertEqual(code, 0, err)
        linked = self.items()[title]["externalIDs"].get("tvmaze") == 100
        unmatched = [i["detail"] for i in self.catalog()["issues"] if i["kind"] == "unmatched"]
        self.assertEqual(unmatched, [] if linked else [
            f"'{title}' isn't linked to TVmaze: TVmaze has '{name}' for it."])
        return linked, calls

    def test_whole_word_part_is_accepted_both_ways_without_akas(self):
        for title, name in (("Daredevil", "Marvel's Daredevil"), ("Star Wars: Andor", "Andor"),
                            ("Star Trek: The Original Series", "Star Trek"),
                            ("Jeen-yuhs: A Trilogy", "jeen-yuhs")):
            self.assertEqual(self.link(title, name), (True, [self.LOOKUP]), title)

    def test_aka_is_accepted(self):
        for aka in ("Money Heist", "Netflix's Money Heist"):
            self.assertEqual(self.link("Money Heist", "La Casa de Papel", [{"name": "Otro"}, {"name": aka}]),
                             (True, [self.LOOKUP, self.AKAS]), aka)

    def test_part_of_a_word_is_not_enough(self):
        for title, name in (("Monster", "Monsters Inc"), ("Monsters Inc", "Monster")):
            self.assertEqual(self.link(title, name, [{"name": "Monsterland"}]),
                             (False, [self.LOOKUP, self.AKAS]), title)

    def test_missing_akas_or_a_failed_request_is_unmatched(self):
        for akas, error in ((None, None), ([], None), (None, OSError("down"))):
            self.assertEqual(self.link("Money Heist", "La Casa de Papel", akas, error),
                             (False, [self.LOOKUP, self.AKAS]), error)


class FetcherTests(unittest.TestCase):
    def setUp(self):
        self.convert = load()
        self.now = 0.0
        self.slept = []

    def sleep(self, seconds):
        self.slept.append(seconds)
        self.now += seconds

    def fetcher(self):
        return self.convert.Fetcher(clock=lambda: self.now, sleep=self.sleep)

    def test_throttles_to_under_two_requests_per_second(self):
        with mock.patch("urllib.request.urlopen", lambda *a, **k: io.BytesIO(b'{"id": 1}')):
            fetch = self.fetcher()
            self.assertEqual(fetch("https://example.invalid/a", {}), {"id": 1})
            fetch("https://example.invalid/b", {})
        self.assertEqual(len(self.slept), 1)
        self.assertGreaterEqual(self.slept[0], 0.5)

    def test_404_is_none_429_is_retried_other_errors_raise(self):
        def error(code):
            return urllib.error.HTTPError("u", code, "m", {}, None)
        with mock.patch("urllib.request.urlopen", side_effect=error(404)):
            self.assertIsNone(self.fetcher()("https://example.invalid/a", {}))
        with mock.patch("urllib.request.urlopen", side_effect=[error(429), io.BytesIO(b"{}")]):
            self.assertEqual(self.fetcher()("https://example.invalid/a", {}), {})
        with mock.patch("urllib.request.urlopen", side_effect=error(401)):
            with self.assertRaises(urllib.error.HTTPError):
                self.fetcher()("https://example.invalid/a", {})


if __name__ == "__main__":
    unittest.main()
