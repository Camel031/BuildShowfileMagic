---------------------------------------------------------------------------------------------
-- BuildShowfileMagic.lua By Yi-Cian (Camel) Huang
-- v2.3 - Sequences (Headers+Colors), Row Shift, Page/Executor Assign per Artist,
--        Create Empty Effects per Song (always overwrite), English-only comments
--
-- Purpose:
--   1) Create Sequences from CSV (headers + songs), with per-song cue and color.
--   2) Assign ONLY song sequences to Executors (per-artist page, page named by artist).
--   3) Create EMPTY Effect slots for each song (header excluded), from a user-defined
--      start index and step; label them as "S<song_index>-<sanitized_name>".
--
-- CSV columns:
--   artist_name(string), song_index(int), song_name(string), bpm(int), appearance(hex, optional)
--     appearance accepts "0xRRGGBB" or "RRGGBB" (converted to RRGGBB for /color)
--
-- Fixed base dir for csv(Windows onPC):
--   C:/ProgramData/MA Lighting Technologies/grandma/gma2_V_3.9.60/importexport
--
-- Sequence Pool layout rule:
--   Row stride = 16.
--   For each artist:
--     Row 0: +0  = header (Cue 0.5 "NULL", color=FFFFFF),
--            songs fill +1..+14  (ONLY 14 songs on the first row)
--     Row 1+: songs continue with an extra +1 shift on each row:
--            target = base + row_idx*16 + (col_in + 1)   -- col_in = 0..14 on these rows
--   Next artist starts at: base + rows_needed*16,
--     where rows_needed = 1 + ceil(max(n-14,0)/15)
--
-- Song sequence:
--   Label = S<song_index>-<sanitized_song_name>
--   Only Cue 0.5; cue label "STB"
--   Cue 0.5 /cmd = "SpecialMaster 3.<index> At <BPM>"
--   If CSV appearance provided: Appearance Sequence <num> /color=<RRGGBB>
---------------------------------------------------------------------------------------------

local cmd   = gma.cmd
local echo  = gma.echo
local ask   = gma.gui.confirm
local inp   = gma.textinput
local msg   = gma.gui.msgbox

local hnd   = gma.show.getobj.handle
local nme   = gma.show.getobj.name

-- ========================= FIXED BASE DIRECTORY ===========================================
local BASE_DIR = "C:/ProgramData/MA Lighting Technologies/grandma/gma2_V_3.9.60/importexport"
-- ==========================================================================================

local FIRST_ROW_SONGS = 14    -- first row holds header(+0) + 14 songs (+1..+14)
local COLS_PER_ROW    = 15    -- from second row onward, 15 songs per row
local ROW_STRIDE      = 16
local DEFAULT_BPM     = 120

-- ------------------------- Utils -----------------------------------------------------------
local function Trim(s)
  if not s then return "" end
  s = tostring(s)
  s = s:gsub("^%s+", ""):gsub("%s+$", "")
  return s
end

local function join(a,b)
  a = Trim(a or ""); b = Trim(b or "")
  if a == "" then return b end
  if b == "" then return a end
  a = a:gsub("\\","/"):gsub("//+","/")
  if #a > 1 and a:sub(-1) == "/" then a = a:sub(1,-2) end
  if #b > 1 and b:sub(1,1) == "/" then b = b:sub(2) end
  return a .. "/" .. b
end

local function ReadWholeFile(name_in_base)
  local full = join(BASE_DIR, name_in_base)
  echo("SAS: trying " .. full)
  local f = io.open(full, "r")
  if not f then return nil, "Cannot open file: " .. full end
  local t = f:read("*a"); f:close()
  echo("SAS: loaded " .. full)
  return t
end

-- sanitize to MA2-safe ASCII
local function SanitizeName(s_raw)
  local s = Trim(s_raw or "")
  s = s:gsub("[^\032-\126]", "")          -- printable ASCII
  s = s:gsub("&", "and")
  s = s:gsub("[\"']", "")
  s = s:gsub("[/\\:%;%[%]%{%}%(%),%.%+%*=%?!@#%%%^<>|`~]", "-")
  s = s:gsub("%s+", " ")
  s = s:gsub("%-+", "-")
  s = s:gsub("^%s+", ""):gsub("%s+$", "")
  if #s > 80 then s = s:sub(1,80) end
  if s == "" then s = "Name" end
  return s
end

-- normalize to 6-digit hex (RRGGBB) or nil if invalid
local function NormalizeHex6(s)
  s = Trim(s or "")
  if s == "" then return nil end
  s = s:gsub("^0X","0x")
  if s:match("^0x[%da-fA-F][%da-fA-F][%da-fA-F][%da-fA-F][%da-fA-F][%da-fA-F]$") then
    return s:sub(3):upper()
  elseif s:match("^[%da-fA-F][%da-fA-F][%da-fA-F][%da-fA-F][%da-fA-F][%da-fA-F]$") then
    return s:upper()
  end
  return nil
end

-- ------------------------- CSV parsing -----------------------------------------------------
-- columns: artist_name, song_index, song_name, bpm, appearance (optional)
local function ParseArtistCSV(text)
  local rows = {}
  for line in text:gmatch("[^\r\n]+") do
    local raw = Trim(line)
    if raw ~= "" and raw:sub(1,1) ~= "#" then
      local cols = {}
      for col in raw:gmatch("([^,]+)") do cols[#cols+1] = Trim(col) end
      if #cols >= 3 then
        local artist    = cols[1]
        local ix        = tonumber(cols[2])
        local songname  = cols[3]
        local bpm       = tonumber(cols[4] or "")
        local app_raw   = cols[5] or ""
        local app_hex6  = NormalizeHex6(app_raw)

        if artist ~= "" and ix and songname and songname ~= "" then
          rows[#rows+1] = {
            artist=artist, index=ix, name=songname, bpm=bpm,
            appearance=app_hex6, appearance_raw=app_raw
          }
        end
      end
    end
  end
  return rows
end

-- group by artist (keep first-seen order) and sort per-artist by index asc then name
local function GroupByArtist(rows)
  local order, groups, seen = {}, {}, {}
  for _, r in ipairs(rows) do
    local a = r.artist
    if not seen[a] then
      seen[a] = true
      order[#order+1] = a
      groups[a] = {}
    end
    groups[a][#groups[a]+1] = r
  end
  for a, list in pairs(groups) do
    table.sort(list, function(x,y)
      if x.index == y.index then return (x.name or "") < (y.name or "") end
      return x.index < y.index
    end)
  end
  return order, groups
end

-- ------------------------- Sequence helpers -----------------------------------------------
local function HasSequenceAt(num)
  return hnd("Sequence " .. tostring(num)) ~= nil
end

local function LabelOfSequence(num)
  local hh = hnd("Sequence " .. tostring(num))
  if not hh then return "" end
  return nme(hh) or ""
end

-- Apply appearance color directly (MA2): Appearance Sequence <num> /color=<RRGGBB>
local function SetSequenceColor(num, hex6)
  if not hex6 or hex6 == "" then return end
  cmd(("Appearance Sequence %d /color=%s"):format(num, hex6))
end

-- Build song sequence: Cue 0.5 "STB" with /cmd = SpecialMaster 3.<sm> At <bpm>
local function BuildSongSequenceAt(num, seq_label, bpm, sm_index, appearance_hex6)
  bpm = tonumber(bpm) or DEFAULT_BPM
  sm_index = tonumber(sm_index) or 1
  if sm_index < 1 then sm_index = 1 end

  cmd(("Store Sequence %d Cue 0.5 /nc"):format(num))
  if seq_label and seq_label ~= "" then
    cmd(('Label Sequence %d "%s"'):format(num, seq_label))
  end
  cmd(('Label Sequence %d Cue 0.5 "STB"'):format(num))
  cmd(('Assign Sequence %d Cue 0.5 /cmd="SpecialMaster 3.%d At %d"'):format(num, sm_index, bpm))

  if appearance_hex6 then
    SetSequenceColor(num, appearance_hex6)
  end
end

-- Build artist header: only Cue 0.5 "NULL", no cmd; color = FFFFFF
local function BuildArtistHeaderAt(num, artist_name)
  local label = SanitizeName(artist_name or "Artist")
  cmd(("Store Sequence %d Cue 0.5 /nc"):format(num))
  cmd(('Label Sequence %d "%s"'):format(num, label))
  cmd(('Label Sequence %d Cue 0.5 "NULL"'):format(num))
  SetSequenceColor(num, "FFFFFF")
end

-- ------------------------- Effect helpers --------------------------------------------------
local function HasEffectAt(num)
  return hnd("Effect " .. tostring(num)) ~= nil
end

local function BuildEmptyEffectAt(num, label)
  -- always overwrite: delete then store
  if HasEffectAt(num) then
    cmd(("Delete Effect %d /nc"):format(num))
  end
  cmd(("Store Effect %d /nc"):format(num))
  if label and label ~= "" then
    cmd(('Label Effect %d "%s"'):format(num, label))
  end
end

---------------------------------------------------------------------------------------------
-- MAIN ENTRY
---------------------------------------------------------------------------------------------

function BuildShowfileMagic()

  cmd('lock plugin "Songs By Artist Sequencer"')

  local cont = ask("Songs by Artist Sequencer", "Create sequences with headers & colors, assign, then create effects?")
  if cont == nil then return BuildShowfileMagic end

  local csvname = Trim(inp("CSV file name (in fixed base dir)", "performers_songs.csv"))
  if csvname == "" then msg("ERROR","No CSV name"); return BuildShowfileMagic end

  -- default start sequence number is 311
  local start_seq = tonumber(inp("Start SEQUENCE number (default 311)", "311"))
  if not start_seq then msg("ERROR","Invalid start sequence number"); return BuildShowfileMagic end

  -- SpecialMaster index (3.<n>) for per-song cue command
  local sm_index = tonumber(inp("SpecialMaster index (3.<n>)", "1"))
  while not sm_index or sm_index < 1 do
    local again = ask("ERROR: SpecialMaster", "Index must be a positive integer. Try again?")
    if not again then return BuildShowfileMagic end
    sm_index = tonumber(inp("SpecialMaster index (3.<n>)", "1"))
  end

  -- Assign destinations
  local start_page = tonumber(inp("Start PAGE number", "1"))
  if not start_page or start_page < 1 then msg("ERROR","Invalid start PAGE number"); return BuildShowfileMagic end

  local start_exec = tonumber(inp("Start EXECUTOR number", "1"))
  if not start_exec or start_exec < 1 then msg("ERROR","Invalid start EXECUTOR number"); return BuildShowfileMagic end

  local allow_overwrite = ask("Overwrite?", "If a sequence slot is occupied, replace it?")

  -- Load CSV
  local text, err = ReadWholeFile(csvname)
  if not text then msg("ERROR", err); return BuildShowfileMagic end

  local rows = ParseArtistCSV(text)
  if #rows == 0 then msg("ERROR","CSV parsed to zero items"); return BuildShowfileMagic end

  local artist_order, groups = GroupByArtist(rows)

  -- Per-artist song sequence numbers & names for assignment and effect creation (headers excluded)
  local assign_map = {}  -- artist -> { {seq=..., name="S<idx>-<name>"}, ... }

  local made, skipped = 0, 0
  local artist_row_offset = 0  -- in pool slots, step of ROW_STRIDE

  for _, artist in ipairs(artist_order) do
    local list = groups[artist]
    local n = #list

    -- rows needed with "first row = header + 14 songs"
    local extra = (n > FIRST_ROW_SONGS) and (n - FIRST_ROW_SONGS) or 0
    local rows_needed = 1 + math.ceil(extra / COLS_PER_ROW)

    local base_for_artist = start_seq + artist_row_offset

    -- 1) Header at slot +0 (created here; NOT assigned later)
    if HasSequenceAt(base_for_artist) then
      if allow_overwrite then
        cmd(("Delete Sequence %d /nc"):format(base_for_artist))
        BuildArtistHeaderAt(base_for_artist, artist)
        echo(("SAS: header replaced at %d for artist '%s'"):format(base_for_artist, artist))
        made = made + 1
      else
        local old = LabelOfSequence(base_for_artist)
        echo(("SAS: header slot occupied %d (exists: '%s'); skipped header for '%s'"):format(
          base_for_artist, old, artist))
        skipped = skipped + 1
      end
    else
      BuildArtistHeaderAt(base_for_artist, artist)
      echo(("SAS: header created at %d for artist '%s'"):format(base_for_artist, artist))
      made = made + 1
    end

    -- Prepare list for this artist's song sequences
    assign_map[artist] = {}

    -- 2) Songs positioning and creation
    for j = 1, n do
      local r = list[j]
      local clean = SanitizeName(r.name)
      if clean ~= Trim(r.name or "") then
        echo(('SAS: sanitized "%s" -> "%s"'):format(Trim(r.name or ""), clean))
      end
      local seq_name = "S" .. tostring(r.index) .. "-" .. clean

      local target_num
      if j <= FIRST_ROW_SONGS then
        target_num = base_for_artist + j  -- +1..+14
      else
        local k = j - FIRST_ROW_SONGS
        local row_idx = 1 + math.floor((k - 1) / COLS_PER_ROW)
        local col_in  = (k - 1) % COLS_PER_ROW
        target_num = base_for_artist + row_idx * ROW_STRIDE + (col_in + 1) -- shift +1
      end

      local bpm_val = tonumber(r.bpm)
      if not bpm_val then
        echo(("SAS: BPM missing/invalid for '%s' (artist: %s); using %d"):format(seq_name, artist, DEFAULT_BPM))
        bpm_val = DEFAULT_BPM
      end

      local app_hex6 = r.appearance
      if (not app_hex6) and Trim(r.appearance_raw or "") ~= "" then
        echo(("SAS: invalid appearance '%s' for %s; ignored"):format(tostring(r.appearance_raw), seq_name))
      end

      if HasSequenceAt(target_num) then
        if allow_overwrite then
          cmd(("Delete Sequence %d /nc"):format(target_num))
          BuildSongSequenceAt(target_num, seq_name, bpm_val, sm_index, app_hex6)
          echo(("SAS: replaced Sequence %d -> %s  (BPM=%d, SM=3.%d, App=%s, artist: %s)"):format(
            target_num, seq_name, bpm_val, sm_index, tostring(app_hex6 or "-"), artist))
          made = made + 1
        else
          local old = LabelOfSequence(target_num)
          echo(("SAS: keep existing %d (exists: '%s') for %s"):format(target_num, old, seq_name))
          -- keep existing sequence; still collect for assignment/effects
        end
      else
        BuildSongSequenceAt(target_num, seq_name, bpm_val, sm_index, app_hex6)
        echo(("SAS: created Sequence %d -> %s  (BPM=%d, SM=3.%d, App=%s, artist: %s)"):format(
          target_num, seq_name, bpm_val, sm_index, tostring(app_hex6 or "-"), artist))
        made = made + 1
      end

      -- collect for assignment & effects (songs only)
      assign_map[artist][#assign_map[artist]+1] = { seq = target_num, name = seq_name }
    end

    artist_row_offset = artist_row_offset + rows_needed * ROW_STRIDE
  end

  -- ========================= ASSIGN TO EXECUTORS ==========================================
  local artist_page_offset = 0
  local total_assigned = 0

  for _, artist in ipairs(artist_order) do
    local page_no = start_page + artist_page_offset
    local song_list = assign_map[artist] or {}

    -- ensure page exists and label it
    cmd(("Store Page %d /nc"):format(page_no))
    cmd(('Label Page %d "%s"'):format(page_no, SanitizeName(artist)))

    -- assign songs consecutively starting from start_exec
    for i = 1, #song_list do
      local seq_num = song_list[i].seq
      local exec_no = start_exec + (i - 1)
      cmd(("Assign Sequence %d At Page %d Executor %d"):format(seq_num, page_no, exec_no))
      echo(("SAS: assigned Seq %d -> Page %d Exec %d  (artist: %s)"):format(seq_num, page_no, exec_no, artist))
      total_assigned = total_assigned + 1
    end

    artist_page_offset = artist_page_offset + 1
  end

  -- ========================= CREATE EMPTY EFFECTS (ALWAYS OVERWRITE) ======================
  local eff_start = tonumber(inp("Start EFFECT number (pool index)", "1"))
  if not eff_start or eff_start < 1 then msg("ERROR","Invalid start EFFECT number"); return BuildShowfileMagic end

  local eff_step  = tonumber(inp("Effect step (gap between effects)", "40"))
  if not eff_step or eff_step < 1 then msg("ERROR","Invalid effect step"); return BuildShowfileMagic end

  local effect_cursor = eff_start
  local total_effects = 0

  for _, artist in ipairs(artist_order) do
    local song_list = assign_map[artist] or {}
    for i = 1, #song_list do
      local eff_label = song_list[i].name  -- "S<idx>-<name>"
      BuildEmptyEffectAt(effect_cursor, eff_label)  -- always overwrite inside
      echo(("SAS: effect created %d -> %s"):format(effect_cursor, eff_label))
      total_effects = total_effects + 1
      effect_cursor = effect_cursor + eff_step
    end
  end

  msg("Songs by Artist (v2.3: + Effects overwrite, English comments)",
      ("Done. Seqs: %d made / %d skipped; Assigned: %d; Effects created: %d"):format(
        made, skipped, total_assigned, total_effects))

  return BuildShowfileMagic
end

return BuildShowfileMagic
