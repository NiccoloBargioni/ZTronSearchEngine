# DatabaseSearchDemo

A SwiftUI app that searches a sample of the ZTron dump with ZTronSearchEngine. Every searched field is read as a localization key of ZombieTron's string catalog. The query runs against the `GAME`, `MAP`, `TOOL` and `VISUAL_MEDIA` tables, and a table filter includes or excludes each table. The filter's Passthrough option lets every table through.

## Running it

1. Open `DatabaseSearchDemo.xcodeproj` in Xcode.
2. Pick the `DatabaseSearchDemo` scheme and an iPhone or iPad simulator (iOS 17 or later).
3. Run.

It needs Xcode 16.3 or later. The project uses folder-synchronized groups, Swift 6 and Swift Testing, which take Xcode 16. SQLite.swift declares Swift tools 6.1 from version 0.15.5, and the project and the adapter require 0.16.0 or later, which takes Xcode 16.3. It was built with Xcode 27. The first open needs a network connection to fetch SQLite.swift.

The data comes with the app: a sample of the ZTron dump and of ZombieTron's string catalog, in `SampleData` (see [The sample](#the-sample)). The app target's "Bundle ZTron data" build phase (`Scripts/bundle-ztron-data.sh`) puts both into the app at build time:

- It runs the dump, `SampleData/ztron_dump.sql`, into a new database with Python's `sqlite3` module (`/usr/bin/python3`), and puts that in the app as `ztron_dump.sqlite3`.
- It compiles the catalog, `SampleData/Localizable.xcstrings`, with `xcstringstool` into the app's `ZombieTron` strings table, one per language (`en.lproj/ZombieTron.strings`, `it.lproj/ZombieTron.strings`).

Two build settings of the project name the two files:

| Build setting | Default |
| --- | --- |
| `ZTRON_DUMP_PATH` | `$(SRCROOT)/SampleData/ztron_dump.sql` |
| `ZTRON_STRINGS_CATALOG_PATH` | `$(SRCROOT)/SampleData/Localizable.xcstrings` |

A SQLite database, such as ZTronDataModel's `ztron_dump.sqlite3`, is copied whatever its name, with the rows its write-ahead log still holds. Any other file is read as SQL. Python's `sqlite3` module has none of the `sqlite3` shell's dot-commands or file functions (`.shell`, `readfile()`, `fsdir()`), and the phase refuses `ATTACH`, so the SQL can write nothing but the new database. The database goes into the app in rollback-journal mode, which a read-only app bundle can open. Neither file is modified. The build stops with an error that says why if a setting is not set, if a file is not where it points, or if the dump makes no database with the four tables the demo searches, as an empty dump does, or if the SQL ends inside its transaction, as a dump cut short does.

The app target runs the phase outside Xcode's script sandbox (`ENABLE_USER_SCRIPT_SANDBOXING = NO`). The phase works in a folder of the build's derived files and writes a strings table for each language of the catalog, so it writes more files than it can declare as its outputs.

To search the whole dump instead, point the two settings at it and at ZombieTron's catalog: with ZTronSearchEngine, ZTronDataModel and ZombieTron side by side, `$(SRCROOT)/../../../ZTronDataModel/Tests/Dump/ztron_dump.sqlite3` and `$(SRCROOT)/../../../ZombieTron/ZombieTron/ZombieTron/Localizable.xcstrings`. The dump is not part of ZTronDataModel's git history: its `.gitignore` lists it, and nothing in that repository generates it. The numbers in this README are the sample's, and so are the counts the tests expect: against the whole dump, the three tests that count rows fail and the others pass.

`ZTronSearchEngine` and `ZTronSearchEngineUI` come from this repository's package at `../..`, and `ZTronSearchEngineSQLite` from `../../Adapters/ZTronSearchEngineSQLite`. The one package from outside the repository is SQLite.swift, from 0.16.0 up to the next major version. The adapter depends on it, and the app links its `SQLite` product as well, because `CatalogSearch` registers `ztron_is_translated` through SQLite.swift's `Connection`.

## The sample

The whole dump stays out of this repository, so the app comes with a sample of it: a tenth of its tools and visual media, with every row above them. `Scripts/make-sample-data.py` cuts it from the dump and the catalog, which it opens read-only; its docstring gives the rules. Before it writes the sample, it checks that the sample holds every row above a kept row and nothing else, and that the SQL, loaded as the build phase loads it, gives back the kept rows, value for value.

- **Tools.** 35 of the dump's 351: the ones the tests, this README and the app's comments name, the tools of the visual media rows they name, the other tools with a caption about Kino der Toten, a tool on each of die maschine, moon and citadelle des morts, maps named with a word that starts with m, and a few more on maps already kept.
- **Visual media.** 283 of 2,833: every row of a kept tool that has 12 or fewer, and otherwise 12 of them, evenly spread, with the rows the tests and this README name among them. A few tools keep more: TOOL#27 keeps 14 of its 40 rows labelled teddy bear, for the intro's example, and a kept variant brings the row it is a variant of.
- **Every row above them**: the gallery of a visual media row and the galleries it is a subgallery of, the row a variant is a variant of, the tool, the tab, the map and the map it is a submap of, the game and the studio, with the `HAS_SUBGALLERY`, `IMAGE_VARIANT` and `HAS_SUBMAP` rows that link them.
- **Nothing else.** `OUTLINE`, `BOUNDING_CIRCLE` and `GALLERY_SEARCH_TOKEN` are left out, tables and triggers. `LABEL`, empty in the dump, keeps its table and no row.

| Table | Sample | Dump |
| --- | --- | --- |
| `GAME` | 10 | 13 |
| `MAP` | 20 | 67 |
| `TOOL` | 35 | 351 |
| `VISUAL_MEDIA` | 283 | 2,833 |
| the four the demo searches | 348 | 3,264 |
| `STUDIO` | 3 | 3 |
| `TAB` | 25 | 156 |
| `GALLERY` | 73 | 662 |
| `HAS_SUBGALLERY` | 14 | 109 |
| `IMAGE_VARIANT` | 21 | 141 |
| `HAS_SUBMAP` | 1 | 8 |
| `OUTLINE`, `BOUNDING_CIRCLE` | left out | 2,128 each |

A kept row keeps its rowid and every value, so an ID such as TOOL#62 names the same row in the sample and in the dump, and the sample's rowids have gaps. The dump's sample is SQL text, `SampleData/ztron_dump.sql`: the dump's schema, its triggers included, less the three tables left out, and one `INSERT` per kept row.

The catalog's sample, `SampleData/Localizable.xcstrings`, keeps 383 of the catalog's entries (5,675 when the sample was cut, on 2026-11-22): those whose key is a value the demo reads in a kept row, as they are. Every value the demo looks up resolves in the sample as it does in the whole catalog.

## What it shows

- **Search field.** Type to search. Results update as snapshots arrive. The matched words are highlighted in the field that matched. A matched line that fits its lines in the row (three for the headline, two for a snippet) is shown whole. A longer one, such as a long caption, is shown from a lead before its first match: 32 characters, 8 at the first two accessibility sizes, and 0 from the third. When the match lies within the lead of the line's start, the line is shown from its start and cut at its end; otherwise it is shown after an ellipsis, from the first word that starts at most the lead before the match, or, when no word starts there, from the match itself, which may be the end of a word such as "Pack-a-Punch". A word joiner keeps the ellipsis on the line of the word after it, so at the largest sizes a long matched word is broken across the lines rather than pushed past them. The last line of each row names the table, the field, the language and the channels. It names no language for a name matched as written, nor, because of an engine issue, for a tool found through its English name while Italian is active (`meat is murder`). Under Italian, a word of the query that corrects to an Italian keyword is credited to it instead: `side quests` reads `keywords · it`, since "side" is a typo correction of "sfide" (Sfide Secondarie), while `quests` alone reads `localizedAlt`, with no language.
- **Table filter.** A Passthrough chip and one chip per table. The line under the chips spells out the constraint the engine receives. At the accessibility sizes the chips and that line keep one line each and scroll sideways together, so the results keep room above the keyboard.
- **Row detail.** Tap a result to see:
  - the columns of its row the demo reads, each read as a key, with its string in each language; long-press a value to copy it as stored;
  - what the engine made of each column;
  - the match;
  - the document the engine indexed.
- **Language menu** (globe, top left). Rebuilds the index with English or Italian as the active language.
- **About sheet** (ⓘ). Summarizes the table sources and the filter.

The intro screen suggests a few queries:

| Query | Finds |
| --- | --- |
| `kino der toten` | the two maps of that name, found as written since the catalog does not translate it; TOOL#201, whose name key reads Kino der Toten Reel; the two tools found on those maps; and the captions that mention them |
| `carne infetta` | TOOL#62, through the Italian string of its key |
| `meat is murder` | TOOL#62, through the English string of the same key |
| `teddy bear` | visual media, through their English search labels. The Italian labels say `orsacchiotto`, which the intro suggests instead while Italian is active: under Italian, `teddy bear` finds the English labels only through the low-weight field of the other language, and a caption about Bear Lake comes third. |
| `treyarch` | games, through their studio |

## Fields as localization keys

The four tables become four `SearchTableSource`s of one database source. The catalog is the resolver's `ZombieTron` table, and each indexed column uses one of two encodings.

**Key** (`.localizedKey`). The value is always read as a key. Nearly all values are dotted keys ending in `.tool.name`, `.caption`, `.searchLabel` or `.search.label`, or the dotted names of visual media. In the sample, the names of two tools take other forms: TOOL#36's `skull locations` and TOOL#96's `wwii.tfr.side.quests.classic.ppsh`. The engine indexes the key's strings in every language and never the key itself. A key the catalog lacks indexes nothing. TOOL#36 (`skull locations`) is one; its detail view shows the gap.

ZombieTron's image search reads all three columns of a visual media row the same way: name, description and search label. Most names are not in the catalog, though. Here is how many values of `VISUAL_MEDIA`'s 283 rows resolve:

| Column | Resolves |
| --- | --- |
| `name` | 5 rows |
| `description` | 278 rows |
| `searchLabel` | 50 of the 58 rows that have one |

So a visual media row is mostly found through its caption, which is also its headline. 50 rows can also be found through their search label, and one of them, VISUAL_MEDIA#2205, has nothing else: its label is its headline. 4 rows resolve none of the three and index nothing. Such a row, like any row whose name key is missing and that has no other string, is headed by the key itself, in monospace, the way `String(localized:)` shows a missing key.

**Key or text** (`.perRow`). The value is a key when the catalog translates it, and text otherwise: what `String(localized:)` makes of a value.

- Game, studio and map names, and every tab name but one, are stored as plain names. ZombieTron never looks these values up: its tools picker shows tab names capitalized, and games and maps appear as artwork. The demo reads them as keys because it reads every field as one.
- Nearly all of them are not in the catalog. `kino der toten` is searched as written.
- Two are. The tab `side quests` is a key: Side Quests in English, Sfide Secondarie in Italian, where ZombieTron's picker shows Side Quests. The tab of TOOL#245 to #247 is stored as a key, `bo3.de.wonder.weapons`: Wonder Weapons in both languages.
- The row-by-row test is a SQL function the app registers on the read-only connection, `ztron_is_translated(column)`. It returns 1 when some language of the catalog has a string for the value other than the value itself. ZombieTron's `String.isTranslated()` asks only the language the app runs in; asking every language keeps the index the same in any language, and on the dump's key-or-text values the two agree.

| Table | Column | Field | Encoding |
| --- | --- | --- | --- |
| GAME | name | title | key or text |
| GAME | studio | keywords | key or text |
| MAP | name | title | key or text |
| MAP | game | keywords | key or text |
| TOOL | name | title | key |
| TOOL | tab | keywords | key or text |
| TOOL | map, game | text | key or text |
| VISUAL_MEDIA | name | title | key |
| VISUAL_MEDIA | description | caption | key |
| VISUAL_MEDIA | searchLabel | keywords | key |

`VISUAL_MEDIA.gallery`, `.tab`, `.tool`, `.map` and `.game` are shown in the row detail for context and not indexed. ZombieTron shows a search result's gallery when the catalog translates it, as it does for 110 rows; 98 rows have a translated tab. The dump's other columns (positions, file types and extensions, asset names, `TOOL.isSolver`) are not read.

Opening a dump that lacks one of the columns above fails with an error that names it. SQLite reads a double-quoted name that matches no column as a string, so without the check every row would hold the missing column's name. The check finds a column as SQLite does: whatever the case of its name, and generated columns too. Opening also fails if the index ends up without a row of the dump.

## The table filter

Every row of a table source has the table's kind, so the filter is the query's `kinds`:

| Filter | `SearchQuery.kinds` | Searches |
| --- | --- | --- |
| Passthrough (the default) | `nil` | every table, unfiltered |
| Some tables included | those tables | those tables only |
| Every table excluded | `[]` | nothing |

Passthrough is not the same as including every table:

- `nil` puts no constraint on the query.
- A set of tables is a constraint every hit must meet. Even a set of all four tables is a constraint.

The difference shows with an empty search field. With Passthrough on, the query matches nothing. With a set of tables, the query lists every row of those tables. The same happens with text that has no word to match, such as `-`.

In a listing every row has the same lexical score. The engine breaks the tie by the bytes of the IDs, so rows come in the order of their IDs as text: `GAME#1`, `GAME#10`, …, `GAME#13`, `GAME#4`, …, then `MAP#…`, `TOOL#…` and `VISUAL_MEDIA#…`. The score the row detail shows is fused from that rank, 1/(60 + rank), so it falls down the list: 0.0164, 0.0161, 0.0159, … under Only Games. The header counts the rows listed against the rows of the included tables, for example "30 of 348 rows", and scrolling pages through the rest.

By default the engine keeps a query's best 200 hits, so a listing would stop at 200 rows: under Only Visual Media, at 200 of the 283. The engine also matches the last word of a query to the words it starts, but by default only to its 32 most frequent completions across every table, whatever the table filter. `s` under Only Games would then find no game: `sledgehammer`, of `sledgehammer games`, the studio of GAME#4 to #6, is only the 64th most frequent word that s completes.

`CatalogSearch` raises `lexicalCandidates`, `fusionEntriesPerChannel`, `retainedHits` and `prefixExpansions` to the number of rows wherever the default is lower: here all but `lexicalCandidates`, 2,000 by default, become 348. The most completions any prefix has in the sample is 184, for `s`. So every row that has a word of the query, or a word its last word starts, can be reached: `the`, a word of 289 rows, finds all 289, where the defaults would keep 200. Typo corrections keep the engine's limit of 8 words per query word, for words of 3 letters or more: `stanza`, a word of 94 rows, finds 96 with them. (92 rows have the word in their Italian caption; VISUAL_MEDIA#1418 and #1446 have it only in their Italian search label.)

The engine also skips a query shorter than its `minimumQueryLength`, 2 by default, unless the query carries a constraint. With the default, a one-letter query would find nothing through Passthrough and hits through a table filter. The demo sets the minimum to 1, so `6` finds `black ops 6` both ways.

Tapping a table chip turns Passthrough off and toggles that table. Long-press a chip for "Only …" and "Include every table"; VoiceOver offers both as actions. Turning Passthrough back on keeps the table choice: the chips stay dimmed and dashed until it is off again. When a query has no results and the filter excludes tables, the screen names them and offers to search every table.

## Languages

Keys resolve in every language of the catalog, because the configuration sets `secondaryLanguages: .all`.

- The active language feeds the main fields, and its strings are the ones shown.
- The other language feeds the low-weight `localizedAlt` field.

So `carne infetta` finds TOOL#62 in English, and `meat is murder` finds it in Italian. The language menu switches the active language with `SearchService.setLocale(_:)`, which rebuilds the index. A pick that resolves to the language already active, such as English after System on an English device, rebuilds nothing. The menu is disabled until the rebuild ends, so only one runs at a time. Rows that answer the query stay until the rebuild ends, with their count and where the list is scrolled; the next page waits for the search that follows the rebuild, which starts the list over from the top. Rows still waiting for the answer to a newer query go at once, since they answer an older one, and so do the rows when a query is typed or a filter changed during the rebuild: the screen waits, and the query is searched as soon as the rebuild ends. Meanwhile the overlay and VoiceOver name the language being indexed, and the intro suggests that language's examples.

The app owns the active language: the configuration sets `followsSystemLocale: false`, so a change of the system's language or region does not rebuild the index behind the screen. "System" means `Locale.current` at launch or when it is picked. The catalog has only English and Italian, and changing the device's language relaunches the app.

## Ranking

The service uses the engine's default ranking profile with one change: BM25F's length normalization is almost off for titles and keywords (`b` = 0.05 instead of 0.5 and 0.3). See `CatalogSearch.profile`.

BM25F compares the length of a field with its average over every document, and most documents of the dump have neither field. Only 5 of the sample's 283 visual media rows resolve a title, and 50 a search label. The average title is therefore under a word. Under the default profile, every real title counts as about 5 times as long, and every keyword about 3 times as long, as it would against the average of the documents that have the field, and captions that mention a name can rank above the row with that name: the map named `mob of the dead` comes 7th in English and 5th in Italian.

The effect was measured by searching every distinct game, map and tool name in English and recording whether the row with that name ranked first:

| Names | Default profile | The demo's profile |
| --- | --- | --- |
| games | 10 of 10 | 10 of 10 |
| maps | 17 of 19 | 18 of 19, all 19 in the top 3 |
| tools | 30 of 31 | 31 of 31 |

The measurement used the demo's limits. Italian gives the same figures, and every caption of the sample, each searched by its full text, ranks the same under both profiles in both languages. The whole dump, where the profile was chosen, shows more: under the default profile 5 of 13 games, 50 of 62 maps and 267 of 280 tools rank first, against 13, 59 and 280 under the demo's. In the engine, averaging a field's length over the documents that have that field would fix this for every host.

## Tests

The `DatabaseSearchDemoTests` target runs inside the app, which carries the sample's database and compiled catalog. The tests are written for the sample. They cover:

- the filter and passthrough semantics, against the real index;
- a listing that reaches every row of the included tables, also for text with no word to match, and the screen paging through one;
- a word too common for the engine's default limits, `the`, reaching every row that has it, and one-letter prefixes that reach the rows of the words they start, down to `strings`, the 175th of the 184 words that `s` completes;
- one-letter queries, through the passthrough and through a filter;
- exact game and map names ranking first;
- keys found through either language, every language being indexed, and the search-label example of each language;
- translated and untranslated names;
- a missing key, and the headline of a row with a missing key, only a search label, or two strings, and of a caption that ends with a line break;
- matched lines, whole and from a word at most their lead before the match (which of the two a row shows depends on the row's width, so it is checked by eye);
- what a row says of where it sits and how it matched;
- that no document holds a key stored in its row;
- a dump that lacks a column the demo reads, refused when opened, and a column found whatever the case of its name, generated columns too;
- switching the active language, one rebuild at a time: the rows shown, their count and the list kept during it, even when the next page is asked for; a query typed or a filter changed during it, and a pick made before the query is answered, each clearing the rows until the new index answers; and a pick that resolves to the active language rebuilding nothing;
- a system locale change leaving the index alone;
- keys and identifiers wrapped after their separators and where a camel-case word starts.

```bash
xcodebuild test -project DatabaseSearchDemo.xcodeproj -scheme DatabaseSearchDemo -destination 'platform=iOS Simulator,name=iPhone 16 Pro'
```
