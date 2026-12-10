#!/bin/sh
# "Bundle ZTron data" build phase of DatabaseSearchDemo.
#
# Puts the demo's two inputs into the app, at every build that changes them:
#   - the ZTron dump, as ztron_dump.sqlite3: a SQLite database is copied, and any other
#     file is read as SQL into a new database (the sample, SampleData/ztron_dump.sql, is SQL);
#   - the string catalog, compiled into the "ZombieTron" strings table of each of its languages
#     (en.lproj/ZombieTron.strings, it.lproj/ZombieTron.strings).
#
# Neither source is modified. The build settings ZTRON_DUMP_PATH and ZTRON_STRINGS_CATALOG_PATH say
# where they are; by default they are the sample in SampleData/: SampleData/ztron_dump.sql and
# SampleData/Localizable.xcstrings.
#
# The phase declares the database and the en and it tables as its outputs. It also works in a
# folder of DERIVED_FILE_DIR and writes a table for every language of the catalog, with a
# .stringsdict where the catalog has plural or device variations, so the app target runs it
# outside Xcode's script sandbox (ENABLE_USER_SCRIPT_SANDBOXING = NO).
set -eu

fail() {
    echo "error: $*"
    exit 1
}

table="ZombieTron"
dump="${ZTRON_DUMP_PATH:-}"
catalog="${ZTRON_STRINGS_CATALOG_PATH:-}"
resources="${TARGET_BUILD_DIR}/${UNLOCALIZED_RESOURCES_FOLDER_PATH}"
work="${DERIVED_FILE_DIR}/ZTronData"

[ -n "${dump}" ] || fail "The ZTRON_DUMP_PATH build setting is not set. Set it to a ZTron dump: the sample, SampleData/ztron_dump.sql, or a ztron_dump.sqlite3."
[ -f "${dump}" ] || fail "The ZTron dump is not at ${dump}. Set the ZTRON_DUMP_PATH build setting to a dump: the sample, SampleData/ztron_dump.sql, or a ztron_dump.sqlite3."
[ -n "${catalog}" ] || fail "The ZTRON_STRINGS_CATALOG_PATH build setting is not set. Set it to the sample, SampleData/Localizable.xcstrings, or to ZombieTron's Localizable.xcstrings."
[ -f "${catalog}" ] || fail "The string catalog is not at ${catalog}. Set the ZTRON_STRINGS_CATALOG_PATH build setting to the sample, SampleData/Localizable.xcstrings, or to ZombieTron's Localizable.xcstrings."

rm -rf "${work}"
mkdir -p "${work}" "${resources}"

# The database, made by Python's sqlite3 module, which has none of the sqlite3 shell's dot-commands
# or file functions (.shell, readfile(), fsdir()...).
#   - A SQLite database, whatever its name, is copied through the backup API, which also takes
#     what a write-ahead log still holds.
#   - Any other file is read as SQL, with ATTACH (and so VACUUM INTO) refused, so it can reach
#     nothing but the new database. A dump cut short inside its transaction is no error to SQLite: it is refused.
#   - The copy is left in rollback-journal mode, which a read-only app bundle can open, and must
#     hold the tables the demo searches.
database="${work}/ztron_dump.sqlite3"
/usr/bin/python3 -I - "${dump}" "${database}" <<'PYTHON' || exit 1
import pathlib, sqlite3, sys

dump, database = sys.argv[1], sys.argv[2]

def fail(message):
    print(f"error: {message}")
    sys.exit(1)

def refuse_attach(action, *_):
    return sqlite3.SQLITE_DENY if action in (sqlite3.SQLITE_ATTACH, sqlite3.SQLITE_DETACH) else sqlite3.SQLITE_OK

with open(dump, "rb") as file:
    header = file.read(16)
target = sqlite3.connect(database, isolation_level=None)
try:
    if header == b"SQLite format 3\x00":
        uri = pathlib.Path(dump).resolve().as_uri() + "?mode=ro"
        try:
            source = sqlite3.connect(uri, uri=True)
            source.backup(target)
        except sqlite3.OperationalError:
            # A read-only open of a database in write-ahead-log mode needs its -shm file. With
            # no log to read, the file alone is the whole database.
            if pathlib.Path(dump + "-wal").exists():
                raise
            source = sqlite3.connect(uri + "&immutable=1", uri=True)
            source.backup(target)
        source.close()
    else:
        try:
            text = pathlib.Path(dump).read_text(encoding="utf-8-sig")
        except UnicodeDecodeError:
            fail(f"{dump} is neither a SQLite database nor SQL text in UTF-8.")
        target.set_authorizer(refuse_attach)
        target.executescript(text)
        if target.in_transaction:
            fail(f"{dump} ends inside a transaction: is it cut short before its COMMIT?")
    target.execute("PRAGMA journal_mode = DELETE")
    tables = target.execute(
        "SELECT count(*) FROM sqlite_schema WHERE type = 'table' AND upper(name) IN ('GAME', 'MAP', 'TOOL', 'VISUAL_MEDIA')"
    ).fetchone()[0]
    if tables != 4:
        fail(f"{dump} makes no database with the GAME, MAP, TOOL and VISUAL_MEDIA tables. Is it a whole ZTron dump?")
except sqlite3.Error as error:
    fail(f"{dump} could not be made into a database: {error}")
finally:
    target.close()
PYTHON
cp -f "${database}" "${resources}/ztron_dump.sqlite3"

# The strings. xcstringstool names its products after the catalog: <name>.strings, and
# <name>.stringsdict where the catalog has plural or device variations, in a folder per language.
compiled="${work}/strings"
mkdir -p "${compiled}"
xcrun xcstringstool compile "${catalog}" \
    --output-directory "${compiled}" \
    --serialization-format binary

# What an earlier catalog put in the app goes first: a language or a .stringsdict this catalog
# lacks would stay there. A language folder left empty goes too.
for folder in "${resources}"/*.lproj; do
    [ -d "${folder}" ] || continue
    rm -f "${folder}/${table}".*
    rmdir "${folder}" 2>/dev/null || true
done

name="$(basename "${catalog}")"
name="${name%.*}"
found=0
for language in "${compiled}"/*.lproj; do
    [ -d "${language}" ] || continue
    destination="${resources}/$(basename "${language}")"
    for product in "${language}/${name}".*; do
        [ -f "${product}" ] || continue
        mkdir -p "${destination}"
        cp -f "${product}" "${destination}/${table}.${product##*.}"
        found=1
    done
done
[ "${found}" -eq 1 ] || fail "xcstringstool made no strings table from ${catalog}."
