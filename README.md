# BuildShowfileMagic

A small grandMA2 plugin bundle for building song-based showfile structures from CSV.

This repo currently includes:

- `BuildShowfileMagic v2.3` for sequence creation, executor assignment, and empty effect generation
- `Effect Views By Pairs v0.1` for saving effect views two songs at a time for a single artist

## Features

- **CSV-driven sequence creation** - builds artist headers and per-song sequences from a flat CSV file
- **Automatic BPM command setup** - writes `SpecialMaster 3.<n> At <BPM>` into Cue `0.5`
- **Per-song color assignment** - applies sequence appearance color from CSV hex values
- **Per-artist executor pages** - creates or labels one page per artist and assigns song sequences in order
- **Empty effect pool generation** - creates labeled empty effects for every song with configurable spacing
- **Name sanitization** - converts song and artist names into grandMA2-safe ASCII labels
- **View snapshots by song pairs** - stores effect views in `Song1-2`, `Song3-4`, ... groups for one artist

## Requirements

- grandMA2 `3.9.60` onPC / compatible showfile environment
- CSV files placed in the fixed grandMA2 import/export directory:

```text
C:/ProgramData/MA Lighting Technologies/grandma/gma2_V_3.9.60/importexport
```

## Quick Start

### 1. Import the plugins

Import the XML plugin definitions from the `Plugin/` folder into grandMA2:

- `Plugin/BuildShowfileMagic.xml`
- `Plugin/EffectViews_Save_ByPairs.xml`

Make sure the matching `.lua` files are available alongside them.

### 2. Prepare the CSV

Put your CSV file into the fixed import/export folder above.

A sample file is included in this repo:

- `ImportExport/performers_songs_test.csv`

### 3. Run `BuildShowfileMagic`

The plugin will prompt for:

1. CSV file name
2. Start sequence number
3. SpecialMaster index for `3.<n>`
4. Start page number
5. Start executor number
6. Whether occupied sequence slots should be overwritten
7. Start effect number
8. Effect step

After execution, the plugin will:

- create one header sequence per artist
- create one song sequence per CSV row
- assign song sequences to executors on artist-specific pages
- create empty effect objects for each song

## CSV Format

The expected columns are:

| Column | Type | Description |
|--------|------|-------------|
| `artist_name` | string | Artist / performer name |
| `song_index` | int | Song order within the artist |
| `song_name` | string | Song label source |
| `bpm` | int | BPM written into the cue command |
| `appearance` | hex string, optional | `0xRRGGBB` or `RRGGBB` |

Example:

```csv
artist_name,song_index,song_name,bpm,appearance
Band A,1,Good Life,120,0xFF0000
Band A,2,Hit Song,128,0xFF0000
Singer B,1,Opener,130,0x0000FF
```

## Sequence Layout Rules

`BuildShowfileMagic` uses a fixed 16-slot row stride in the sequence pool:

- Header is stored at `+0`
- First row songs fill `+1` to `+14`
- Later rows store 15 songs per row with an extra `+1` offset
- The next artist starts on the next required 16-slot block

This makes the sequence pool easier to scan while keeping artist headers separated from song sequences.

## Effect View Helper

`EffectViews_Save_ByPairs.lua` is a separate helper for storing views by song pairs for one artist.

It prompts for:

1. ViewButton index, such as `1.1`
2. Target screen number
3. Start view number
4. Artist name
5. Song count

Behavior:

- loads the target view button on the requested screen
- stores views as `<Artist>_S1-2`, `<Artist>_S3-4`, ...
- stores the last page as a single-song label when song count is odd

Before running it, place the selection on the first song's first effect cell for that artist.

## Project Structure

```text
BuildShowfileMagic/
├── ImportExport/
│   └── performers_songs_test.csv
└── Plugin/
    ├── BuildShowfileMagic.lua
    ├── BuildShowfileMagic.xml
    ├── EffectViews_Save_ByPairs.lua
    └── EffectViews_Save_ByPairs.xml
```

## Notes

- Song and artist labels are sanitized to printable ASCII for grandMA2-safe naming.
- Header sequences are created for artists but only song sequences are assigned to executors.
- Empty effects are always overwritten when recreated.
- If `bpm` is missing or invalid, the plugin falls back to `120`.

## License

No license file is included in this repo yet.
