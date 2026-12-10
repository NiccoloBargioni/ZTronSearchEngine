#!/usr/bin/env python3
"""Cuts the sample in SampleData/ out of the ZTron dump and ZombieTron's string catalog.

    python3 Scripts/make-sample-data.py [--dump PATH] [--catalog PATH] [--out DIR]

Both inputs are opened read-only. By default they are read from where they sit when
ZTronSearchEngine, ZTronDataModel and ZombieTron are checked out side by side, and the sample is
written to SampleData/ next to this script's folder: ztron_dump.sql and Localizable.xcstrings.

The dump's sample keeps:
  - the tools in TOOLS, a tenth of the dump's;
  - the visual media rows of those tools: every row of a tool that has MEDIA_PER_TOOL or fewer,
    and otherwise the rows of REQUIRED_MEDIA it has (TEDDY_BEARS of them for TOOL#27), topped up
    to MEDIA_PER_TOOL with an even spread of the others;
  - every row above a kept row: the gallery of a visual media row and the galleries it is a
    subgallery of, the visual media row it is a variant of, its tool, the tab, the map and the
    maps it is a submap of, the game and the studio, with the HAS_SUBGALLERY, IMAGE_VARIANT and
    HAS_SUBMAP rows that link them. The rows a kept variant is a variant of and the required
    rows can take a tool past MEDIA_PER_TOOL: TOOL#11 and TOOL#157 keep 16 rows, TOOL#27 15.
Nothing else. The tables in DROPPED (outlines, bounding circles and gallery search tokens) are
left out, with their triggers; LABEL, empty in the dump, keeps its table and no row. A kept row
keeps its rowid and every value, so an ID such as TOOL#62 names the same row in the sample and in
the dump.

The catalog's sample keeps the entries whose key is a value the demo reads in a kept row (the
columns of CatalogTable.columns), as they are, and no other entry. Every value the demo looks up
therefore resolves in the sample as it does in the whole catalog.

The dump's sample is SQL text, which the "Bundle ZTron data" build phase turns into the database
the app opens.

Before it writes either file, the script checks that the sample holds every row above a kept row
and nothing else, and loads the SQL as the build phase does (Python's sqlite3 module, ATTACH
refused) to check that it makes the dump's schema, less DROPPED, and the kept rows, value for value. SQLite's own
tables (sqlite_stat1 and the like) are left out: they describe the whole dump.
"""
import argparse
import json
import math
import pathlib
import re
import sqlite3
import sys

HERE = pathlib.Path(__file__).resolve().parent
DOCUMENTS = HERE.parents[3]

# The tools the sample keeps, by rowid.
TOOLS = [
    # Named by the tests, the README or the app's comments.
    11, 36, 62, 96, 118, 124, 181, 201, 226, 245, 246, 247,
    # The tools of the visual media rows the tests and the README name.
    1, 24, 27, 66, 157, 197, 258, 304,
    # The other tools with a caption that mentions Kino der Toten.
    199, 200, 203, 204, 205,
    # A tool on each of die maschine, moon and citadelle des morts, maps named with an m-word.
    108, 121, 277,
    # A few more on maps already kept.
    13, 23, 156, 183, 241, 259, 305,
]

# The visual media rows the sample keeps whatever MEDIA_PER_TOOL, by rowid.
REQUIRED_MEDIA = [
    # Named by the tests and the README.
    1, 212, 257, 635, 1418, 1446, 1787, 2205, 2525,
    # The other captions that mention Kino der Toten.
    1777, 1795, 1807, 1814, 1815, 1835, 1838, 1844,
]

# Of the 40 rows of TOOL#27 labelled "teddy bear" (39 say "orsacchiotto" in Italian), this many, evenly spread: the
# intro's search-label example.
TEDDY_BEARS = 14

# The most visual media rows a kept tool keeps.
MEDIA_PER_TOOL = 12

# The columns the demo reads (CatalogTable.columns): their values are the catalog's keys it looks up.
DEMO_COLUMNS = {
    "GAME": ["name", "studio"],
    "MAP": ["name", "game"],
    "TOOL": ["name", "tab", "map", "game"],
    "VISUAL_MEDIA": ["name", "description", "searchLabel", "gallery", "tab", "tool", "map", "game"],
}

# The columns that name the row above, per table, and the columns of that row they match.
PARENT = {
    "GAME": ("STUDIO", [("studio", "name")]),
    "MAP": ("GAME", [("game", "name")]),
    "TAB": ("MAP", [("map", "name"), ("game", "game")]),
    "TOOL": ("TAB", [("tab", "name"), ("map", "map"), ("game", "game")]),
    "GALLERY": ("TOOL", [("tool", "name"), ("tab", "tab"), ("map", "map"), ("game", "game")]),
    "VISUAL_MEDIA": ("GALLERY", [("gallery", "name"), ("tool", "tool"), ("tab", "tab"), ("map", "map"), ("game", "game")]),
}

# The tables that link a row (slave) to the row of the same table it is below (master), and the
# columns that place both.
LINKS = {
    "IMAGE_VARIANT": ("VISUAL_MEDIA", ["gallery", "tool", "tab", "map", "game"]),
    "HAS_SUBGALLERY": ("GALLERY", ["tool", "tab", "map", "game"]),
    "HAS_SUBMAP": ("MAP", ["game"]),
}


# The tables the sample leaves out, schema and all: what they hold is below a visual media row,
# or searched by ZombieTron and not by the demo.
DROPPED = ("OUTLINE", "BOUNDING_CIRCLE", "GALLERY_SEARCH_TOKEN")

# The dump's schema, without SQLite's own tables and their indexes.
SCHEMA = "SELECT type, name, tbl_name, sql FROM sqlite_schema WHERE sql IS NOT NULL AND name NOT LIKE 'sqlite\\_%' ESCAPE '\\'"


class SampleError(Exception):
    pass


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--dump", type=pathlib.Path,
                        default=DOCUMENTS / "ZTronDataModel/Tests/Dump/ztron_dump.sqlite3")
    parser.add_argument("--catalog", type=pathlib.Path,
                        default=DOCUMENTS / "ZombieTron/ZombieTron/ZombieTron/Localizable.xcstrings")
    parser.add_argument("--out", type=pathlib.Path, default=HERE.parent / "SampleData")
    arguments = parser.parse_args()

    source = sqlite3.connect(arguments.dump.resolve().as_uri() + "?mode=ro", uri=True)
    schema = [entry for entry in source.execute(SCHEMA + " ORDER BY rowid") if entry[2].upper() not in DROPPED]
    dropped = re.compile(r"\b(?:" + "|".join(DROPPED) + r")\b", re.IGNORECASE)
    for kind, name, _, sql in schema:
        if dropped.search(sql):
            raise SampleError(f"the {kind} {name} names a table the sample leaves out")
    tables = [name for kind, name, _, _ in schema if kind == "table"]
    columns = {table: [row[1] for row in source.execute(f"PRAGMA table_info({quote_identifier(table)})")] for table in tables}
    rows = {}
    for table in tables:
        rows[table] = {}
        names = ", ".join(quote_identifier(column) for column in columns[table])
        for row in source.execute(f"SELECT rowid, {names} FROM {quote_identifier(table)} ORDER BY rowid"):
            rows[table][row[0]] = dict(zip(columns[table], row[1:]))

    catalog = json.loads(arguments.catalog.read_text(encoding="utf-8"))

    def english(key):
        unit = catalog["strings"].get(key, {}).get("localizations", {}).get("en", {}).get("stringUnit", {})
        return unit.get("value")

    kept, chosen = select(rows, english)
    check_closure(rows, kept)
    check_nothing_else(rows, kept, chosen)
    sql = dump_sql(schema, columns, rows, kept)
    check_loaded(sql, schema, columns, rows, kept)

    keys = {row[column] for table, names in DEMO_COLUMNS.items() for rowid in kept[table]
            for column in names if isinstance((row := rows[table][rowid])[column], str)}
    sample = {name: value for name, value in catalog.items() if name != "strings"}
    sample["strings"] = {key: entry for key, entry in catalog["strings"].items() if key in keys}
    sample = {name: sample[name] for name in catalog}  # the catalog's order of fields

    arguments.out.mkdir(parents=True, exist_ok=True)
    (arguments.out / "ztron_dump.sql").write_text(sql, encoding="utf-8")
    (arguments.out / "Localizable.xcstrings").write_text(xcode_json(sample), encoding="utf-8")

    for table in tables:
        print(f"{table:22} {len(kept[table]):5} of {len(rows[table]):5}")
    print(f"{'catalog entries':22} {len(sample['strings']):5} of {len(catalog['strings']):5}")


def select(rows, english):
    """The rowids the sample keeps, per table, and the visual media rows chosen for the kept tools
    (the rest are above them). `english` is a key's English string."""
    kept = {table: set() for table in rows}
    by_tool = {}
    for rowid, media in rows["VISUAL_MEDIA"].items():
        by_tool.setdefault((media["tool"], media["tab"], media["map"], media["game"]), []).append(rowid)

    teddy = [rowid for rowid in sorted(by_tool[path(rows["TOOL"][27], "name", "tab", "map", "game")])
             if "teddy bear" in (english(rows["VISUAL_MEDIA"][rowid]["searchLabel"]) or "").lower()]
    if len(teddy) < TEDDY_BEARS:
        raise SampleError(f"only {len(teddy)} rows of TOOL#27 are labelled teddy bear")
    required = set(REQUIRED_MEDIA) | set(spread(teddy, TEDDY_BEARS))

    for rowid in TOOLS:
        tool = rows["TOOL"][rowid]
        kept["TOOL"].add(rowid)
        media = sorted(by_tool.get(path(tool, "name", "tab", "map", "game"), []))
        if len(media) <= MEDIA_PER_TOOL:
            kept["VISUAL_MEDIA"].update(media)
            continue
        must = [m for m in media if m in required]
        others = [m for m in media if m not in required]
        kept["VISUAL_MEDIA"].update(must)
        kept["VISUAL_MEDIA"].update(spread(others, MEDIA_PER_TOOL - len(must)))
    missing = set(REQUIRED_MEDIA) - kept["VISUAL_MEDIA"]
    if missing:
        raise SampleError(f"REQUIRED_MEDIA {sorted(missing)} lie under no tool of TOOLS")
    chosen = set(kept["VISUAL_MEDIA"])

    # Up the hierarchy until nothing changes.
    changed = True
    while changed:
        changed = False
        def keep(table, rowid):
            nonlocal changed
            if rowid not in kept[table]:
                kept[table].add(rowid)
                changed = True
        # A variant is below the visual media row it is a variant of, a subgallery below the
        # gallery it is a subgallery of, a submap below the map it is a submap of.
        for link, (table, ends) in LINKS.items():
            for rowid in rows[link]:
                slave, master = linked(rows, link, rowid)
                if slave in kept[table]:
                    keep(link, rowid)
                    keep(table, master)
        for table, (parent, pairs) in PARENT.items():
            for rowid in list(kept[table]):
                keep(parent, above(rows, table, rowid))
    return kept, chosen


def check_closure(rows, kept):
    """Fails unless every kept row has the rows above it: the row its columns name, and the link
    and the master of a variant, a subgallery or a submap. A kept link must have both its rows."""
    for table, (parent, _) in PARENT.items():
        for rowid in kept[table]:
            parent_rowid = above(rows, table, rowid)
            if parent_rowid not in kept[parent]:
                raise SampleError(f"{table}#{rowid} is kept without {parent}#{parent_rowid}")
    for link, (table, _) in LINKS.items():
        for rowid in rows[link]:
            slave, master = linked(rows, link, rowid)
            if slave in kept[table] and rowid not in kept[link]:
                raise SampleError(f"{table}#{slave} is kept without {link}#{rowid}")
            if rowid in kept[link] and not {slave, master} <= kept[table]:
                raise SampleError(f"{link}#{rowid} is kept without {table}#{slave} and #{master}")


def check_nothing_else(rows, kept, chosen):
    """Fails unless every kept row is a chosen tool or visual media row, or a row above one."""
    if kept["TOOL"] != set(TOOLS):
        raise SampleError(f"TOOL keeps {sorted(kept['TOOL'] ^ set(TOOLS))} against TOOLS")
    needed = {table: set() for table in rows}
    needed["TOOL"] = set(TOOLS)
    needed["VISUAL_MEDIA"] = set(chosen)
    for table, (parent, _) in PARENT.items():
        for rowid in kept[table]:
            needed[parent].add(above(rows, table, rowid))
    for link, (table, _) in LINKS.items():
        for rowid in kept[link]:
            slave, master = linked(rows, link, rowid)
            needed[link].add(rowid)
            needed[table].add(master)
    for table in rows:
        extra = kept[table] - needed[table]
        if extra:
            raise SampleError(f"{table} keeps {sorted(extra)[:10]}, above no chosen row")
    for rowid in TOOLS:
        if not any(above(rows, "GALLERY", gallery) == rowid for gallery in kept["GALLERY"]):
            raise SampleError(f"TOOL#{rowid} keeps no visual media row")


def check_loaded(sql, schema, columns, rows, kept):
    """Fails unless `sql`, loaded as the build phase loads it, makes `schema` and exactly
    the kept rows, each value of the same type and value as in the dump."""
    def refuse_attach(action, *_):
        return sqlite3.SQLITE_DENY if action in (sqlite3.SQLITE_ATTACH, sqlite3.SQLITE_DETACH) else sqlite3.SQLITE_OK

    loaded = sqlite3.connect(":memory:", isolation_level=None)
    try:
        loaded.set_authorizer(refuse_attach)
        try:
            loaded.executescript(sql)
        except sqlite3.Error as error:
            raise SampleError(f"SQLite refused the SQL: {error}")
        if loaded.in_transaction:
            raise SampleError("the SQL ends inside a transaction")
        if sorted(loaded.execute(SCHEMA)) != sorted(schema):
            raise SampleError("the SQL makes another schema than the dump's, less DROPPED")
        for table in columns:
            names = ", ".join(quote_identifier(column) for column in columns[table])
            found = [typed(row) for row in loaded.execute(f"SELECT rowid, {names} FROM {quote_identifier(table)} ORDER BY rowid")]
            wanted = [typed((rowid, *(rows[table][rowid][column] for column in columns[table]))) for rowid in sorted(kept[table])]
            if found != wanted:
                raise SampleError(f"the SQL makes other {table} rows than the kept ones")
    finally:
        loaded.close()


def typed(row):
    return [(type(value).__name__, value) for value in row]


def above(rows, table, rowid):
    """The rowid of the row that `table`'s columns name above row `rowid`."""
    parent, pairs = PARENT[table]
    row = rows[table][rowid]
    return find(rows, parent, **{theirs: row[mine] for mine, theirs in pairs})


def linked(rows, link, rowid):
    """The rowids of the slave and the master of link row `rowid`."""
    table, ends = LINKS[link]
    row = rows[link][rowid]
    return (find(rows, table, name=row["slave"], **context(row, *ends)),
            find(rows, table, name=row["master"], **context(row, *ends)))


def find(rows, table, **values):
    """The rowid of the one row of `table` with `values`."""
    found = [rowid for rowid, row in rows[table].items() if all(row[k] == v for k, v in values.items())]
    if len(found) != 1:
        raise SampleError(f"{len(found)} rows of {table} with {values}")
    return found[0]


def path(row, *names):
    return tuple(row[name] for name in names)


def context(row, *names):
    return {name: row[name] for name in names}


def spread(items, count):
    """`count` of `items`, evenly spread, in their order."""
    if count <= 0:
        return []
    if count >= len(items):
        return list(items)
    return [items[math.floor(i * len(items) / count)] for i in range(count)]


def dump_sql(schema, columns, rows, kept):
    """The sample as SQL text: each table with its kept rows, then the triggers."""
    lines = [
        "-- A sample of the ZTron dump (ZTronDataModel, Tests/Dump/ztron_dump.sqlite3), cut by",
        "-- Scripts/make-sample-data.py. Rows keep their rowids. The \"Bundle ZTron data\" build",
        "-- phase turns this file into the database the app opens.",
        "PRAGMA foreign_keys=OFF;",
        "BEGIN TRANSACTION;",
    ]
    for kind, name, _, sql in schema:
        if kind != "table":
            continue
        lines.append(sql + ";")
        names = ",".join(quote_identifier(column) for column in columns[name])
        for rowid in sorted(kept[name]):
            values = ",".join(literal(rows[name][rowid][column]) for column in columns[name])
            lines.append(f"INSERT INTO {quote_identifier(name)}(rowid,{names}) VALUES({rowid},{values});")
    for kind, name, _, sql in schema:
        if kind in ("index", "trigger", "view"):
            lines.append(sql + ";")
    lines.append("COMMIT;")
    return "\n".join(lines) + "\n"


def quote_identifier(name):
    return '"' + name.replace('"', '""') + '"'


CONTROL = re.compile(r"[\x00-\x08\x0b-\x1f\x7f]")


def literal(value):
    if value is None:
        return "NULL"
    if isinstance(value, bool):
        raise TypeError("unexpected bool")
    if isinstance(value, int):
        return str(value)
    if isinstance(value, float):
        if not math.isfinite(value):
            raise SampleError(f"no SQL literal for {value}")
        return repr(value)
    if isinstance(value, str):
        # A string with a control character other than a line break or a tab goes as UTF-8
        # bytes, so that the file also loads unchanged through the sqlite3 shell, which drops a
        # carriage return before a line feed.
        if CONTROL.search(value):
            return "CAST(X'" + value.encode("utf-8").hex().upper() + "' AS TEXT)"
        return "'" + value.replace("'", "''") + "'"
    if isinstance(value, bytes):
        return "X'" + value.hex().upper() + "'"
    raise TypeError(type(value))


def xcode_json(value):
    """JSON as Xcode writes a string catalog: two-space indents, " : ", an empty object on two lines."""
    text = json.dumps(value, indent=2, ensure_ascii=False, separators=(",", " : "))
    return re.sub(r"^( *)(.*)\{\}(,?)$", lambda m: m.group(1) + m.group(2) + "{\n\n" + m.group(1) + "}" + m.group(3), text, flags=re.M)


if __name__ == "__main__":
    try:
        main()
    except SampleError as error:
        sys.exit(f"make-sample-data: {error}")
