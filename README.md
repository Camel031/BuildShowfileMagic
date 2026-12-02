# BuildShowfileMagic

Lua plugins for grandMA2 that build the song-based skeleton of a concert showfile from a CSV setlist: one sequence per song with its BPM and color, executor pages per artist, labeled empty effects, and one Effect View per song. I wrote them to cut the hours of pool housekeeping at the start of every show programming session; they are meant for grandMA2 programmers who build a new showfile for each tour or festival.

All plugins target grandMA2 3.9.6x (the plugin XML files use the 3.9.60 and 3.9.61 schemas). They use the grandMA2 `gma.*` Lua API and grandMA2 XML plugin definitions, so they won't run on grandMA3.

## Example

![grandMA2 onPC 3.9.60 sequence pool after running BuildShowfileMagic on the sample setlist with start sequence 1: an artist header followed by its songs, colored per artist](docs/images/sequence-pool.png)

The screenshot is from grandMA2 onPC 3.9.60 with an empty show, after running the plugin on the sample setlist with start sequence 1 (other answers left at their defaults). Band A's header sits at 1 and its 20 songs fill the rest of the row and the next, Singer B starts at 33, and each song carries its CSV color.

The repo ships with a sample setlist, [`ImportExport/performers_songs_test.csv`](ImportExport/performers_songs_test.csv) (four made-up artists, 48 songs). Running `BuildShowfileMagic` on it with the default answers (start sequence 311, page 1, executor 1, effect 1, step 40) produces this sequence pool. Header sequences are shown in brackets, songs as their `S<index>` prefix:

| Row | +0 | +1 | +2 | +3 | +4 | +5 | +6 | +7 | +8 | +9 | +10 | +11 | +12 | +13 | +14 | +15 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 311 | [Band A] | S1 | S2 | S3 | S4 | S5 | S6 | S7 | S8 | S9 | S10 | S11 | S12 | S13 | S14 | |
| 327 | | S15 | S16 | S17 | S18 | S19 | S20 | | | | | | | | | |
| 343 | [Singer B] | S1 | S2 | S3 | S4 | S5 | S6 | S7 | S8 | | | | | | | |
| 359 | [DJ C] | S1 | S2 | S3 | S4 | S5 | S6 | S7 | S8 | S9 | S10 | S11 | S12 | S13 | S14 | |
| 375 | | S15 | S16 | S17 | | | | | | | | | | | | |
| 391 | [Duo D] | S1 | S2 | S3 | | | | | | | | | | | | |

Each artist also gets an executor page labeled with its name (Band A on page 1, Singer B on page 2, and so on) with its songs on executors 1, 2, 3..., and every song gets an empty, labeled effect at 1, 41, 81, ...

The table was built from the commands the plugin issued during a dry run: [`tests/dry_run.lua`](tests/dry_run.lua) runs a plugin outside the console with the `gma.*` calls stubbed and prints every command line.

```text
lua tests/dry_run.lua Plugin/BuildShowfileMagic.lua ImportExport/performers_songs_test.csv
```

## Plugins

| Plugin | Files | What it does |
|---|---|---|
| BuildShowfileMagic v2.3 | `Plugin/BuildShowfileMagic.*` | Sequences, executor pages and empty effects from a multi-artist CSV |
| BuildShowfileMagic Views v2.4 | `Plugin/BuildShowfileMagic_Views.*` | Same, plus each song's Cue 0.5 loads that song's Effect View |
| Effect Views Auto v1.0 | `Plugin/EffectViews_Generate.*` | Generates one Effect View per song from a template View |
| Effects Create v0.1 | `Plugin/Effects_Create.*` | Re-creates only the labeled empty effects |
| Patch Cue CMD v0.1 | `Plugin/PatchCueCmd.*` | Rewrites the Cue 0.5 command on sequences that already exist |
| Mirror Pan Tilt v0.2 | `Plugin/MirrorPanTilt.*` | Mirrors pan/tilt across the current selection |
| Effect Views By Pairs v0.1 | `Plugin/EffectViews_Save_ByPairs.*` | Stores Effect Views two songs at a time for one artist |

### Installing

Copy the `.xml` and `.lua` files of a plugin into the grandMA2 plugins folder (on onPC: `C:\ProgramData\MA Lighting Technologies\grandma\gma2_V_<version>\plugins`, on a console: the `gma2/plugins` folder of a USB stick), then import the `.xml` into the Plugin pool. Put your CSV in the matching `importexport` folder.

`BuildShowfileMagic` v2.3 reads the CSV from the fixed 3.9.60 folder (`gma2_V_3.9.60/importexport`). The other plugins detect the folder from the running software version and fall back to the newest `gma2_V_*` folder.

### CSV format

```csv
artist_name,song_index,song_name,bpm,appearance
Band A,1,Good Life,120,0xFF0000
Band A,2,Hit Song,128,0xFF0000
Singer B,1,Opener,130,0x0000FF
```

| Column | Type | Notes |
|---|---|---|
| `artist_name` | text | Songs are grouped by artist in first-seen order |
| `song_index` | number | Order within the artist; decimals such as `8.5` work for inserted songs |
| `song_name` | text | Cleaned to printable ASCII for labels (`&` becomes `and`, punctuation becomes `-`) |
| `bpm` | number | Written into the cue command; defaults to 120 if missing |
| `appearance` | `0xRRGGBB` or `RRGGBB`, optional | Sequence color |

Lines starting with `#` are skipped. The parser splits on every comma (quoted fields aren't supported), so keep commas out of song names.

### BuildShowfileMagic (v2.3)

Prompts for the CSV name, start sequence, SpecialMaster index, start page, start executor, whether to overwrite occupied slots, start effect and effect step. Then it:

- stores a header sequence per artist (white, Cue 0.5 labeled `NULL`);
- stores one sequence per song, labeled `S<index>-<name>`, with a single Cue 0.5 labeled `STB` whose command is `SpecialMaster 3.<n> At <BPM>`, so firing the song sets the speed master;
- labels one page per artist and assigns that artist's songs to consecutive executors;
- stores an empty, labeled effect per song at `start, start+step, ...` (existing effects in those slots are replaced).

Sequence layout: each artist owns blocks of 16 slots. The header is at `+0`, the first 14 songs at `+1` to `+14`, and later rows hold 15 songs each at `+1` to `+15`, which keeps every header in the first column when the pool is 16 wide.

### BuildShowfileMagic Views (v2.4)

For shows where the effect page on screen should follow the song. It additionally asks for a list of ViewButtons (for example `1.9,1.19`) and a start View number, gives each song its own View number in setlist order, and chains a View assignment onto Cue 0.5:

```text
SpecialMaster 3.1 At 96 ; Assign View 101 ViewButton 1.9
```

It also stores the ViewButton list and start View in the user variables `sfm_vb` and `sfm_view_start`; Effect Views Auto uses `sfm_view_start` as its default start View. Dry run on [`ImportExport/single_artist_example.csv`](ImportExport/single_artist_example.csv) (start sequence 311, ViewButton 1.9, start View 101):

| Sequence | Label | Executor | Cue 0.5 command | Effect |
|---|---|---|---|---|
| 312 | S1-Overture | 1.1 | `SpecialMaster 3.1 At 96 ; Assign View 101 ViewButton 1.9` | 1 |
| 313 | S2-City Lights | 1.2 | `SpecialMaster 3.1 At 124 ; Assign View 102 ViewButton 1.9` | 41 |
| 320 | S8.5-Interlude | 1.9 | `SpecialMaster 3.1 At 100 ; Assign View 109 ViewButton 1.9` | 321 |
| 323 | S11-Ember and Ash | 1.12 | `SpecialMaster 3.1 At 126 ; Assign View 112 ViewButton 1.9` | 441 |
| 325 | S13-Daybreak | 1.14 | `SpecialMaster 3.1 At 122 ; Assign View 114 ViewButton 1.9` | 521 |
| 328 | S14-Homecoming | 1.15 | `SpecialMaster 3.1 At 90 ; Assign View 115 ViewButton 1.9` | 561 |
| 329 | S15-Curtain Call | 1.16 | `SpecialMaster 3.1 At 128 ; Assign View 116 ViewButton 1.9` | 601 |

grandMA2 only runs the second command when the separator is ` ; ` with spaces on both sides.

### Effect Views Auto (v1.0)

Builds the Views that v2.4 refers to. Set up one View by hand (an Effect pool window plus whatever else you want on that screen), then run the plugin with the CSV, that template View, the start View, start effect and effect step. For each song it exports the template, rewrites the View name, color and the Effect pool window's scroll position so the song's first effect is at the top, and imports it at the next View number. It checks all inputs before touching the pool and asks before replacing existing Views.

### Effects Create (v0.1)

Only the effect step of BuildShowfileMagic, for re-spacing or re-creating the empty effects without touching sequences and executors.

### Patch Cue CMD (v0.1)

Recomputes the sequence numbers from the CSV and start sequence (same layout as above) and rewrites Cue 0.5's command on each existing song sequence. Use it when the ViewButton list, View numbering or SpecialMaster index changes after the showfile was built.

### Mirror Pan Tilt (v0.2)

Mirrors pan/tilt across the current selection: the first selected fixture takes the last one's tilt and negated pan, the second takes the second-to-last, and so on. The plugin stores the selection into Group 9999 and the programmer into Position preset 9999, exports both to XML to read the values, applies the mirrored values, and deletes the temporary objects. It assumes a symmetric rig (same model and mounting, pan 0 facing downstage, inverted fixtures already set to invert pan in the patch) and only touches main fixtures, not pixel subfixtures. Anything already stored in Group 9999 or Position preset 9999 is overwritten and then deleted.

### Effect Views By Pairs (v0.1)

The older way to store Effect Views: it recalls a ViewButton and stores one View per two songs of one artist (`<Artist>_Song1-2`, `<Artist>_Song3-4`, ...), moving through the Effect pool with simulated Down key presses. Place the selection on the first song's first effect before running it. Effect Views Auto is the newer approach: one View per song, built from exported XML instead of cursor moves.

## Tests

The pure functions of Effect Views Auto (CSV parsing, label formatting, View XML rewriting, export/import commands) are tested from Python through [lupa](https://github.com/scoder/lupa):

```text
pip install pytest lupa
pytest tests
```

## Limitations

- grandMA2 only; a grandMA3 port would need the MA3 Lua API and plugin format.
- The plugins send console commands with `/nc` (no confirm) and replace existing effects, and existing sequences or Views when you confirm overwrite. Run them on a copy of the showfile first.
- Effect Views By Pairs depends on cursor position and key timing, so it can drift on a slow machine.

## License

MIT. See [LICENSE](LICENSE).
