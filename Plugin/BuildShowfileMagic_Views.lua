---------------------------------------------------------------------------------------------
-- BuildShowfileMagic_Views.lua  By Yi-Cian (Camel) Huang
-- v2.4 - BuildShowfileMagic v2.3 plus per-song Effect View binding on Cue 0.5
--
-- Differences vs. v2.3:
--   1) Per-song Cue 0.5 /cmd now chains two commands separated by " ; " :
--        SpecialMaster 3.<sm> At <BPM> ; Assign View <view_n> ViewButton <vb1> ; ...
--      The second command loads the song-specific Effect View onto a fixed ViewButton,
--      so the on-stage effect area follows the running song automatically.
--   2) User is asked for the target ViewButton (x.y format) and the start View number.
--      View numbers are allocated sequentially: one View per song, +1 per song.
--   3) The ViewButton address is additionally stored as a grandMA2 user variable
--      ($sfm_vb) via SetVar, for later macros / manual reference. The cue /cmd itself
--      uses the literal address (not $sfm_vb) to guarantee runtime execution works
--      regardless of whether variable expansion happens at cue-trigger time.
--
-- Reminder: In grandMA2, the multi-command separator in cue /cmd is " ; " (space,
-- semicolon, space). Without the surrounding spaces the second command is dropped.
--
-- CSV columns (same as v2.3):
--   artist_name(string), song_index(int), song_name(string), bpm(int), appearance(hex, optional)
--
-- Fixed base dir for csv (Windows onPC):
--   C:/ProgramData/MA Lighting Technologies/grandma/gma2_V_3.9.60/importexport
---------------------------------------------------------------------------------------------

local cmd   = gma.cmd
local echo  = gma.echo
local ask   = gma.gui.confirm
local inp   = gma.textinput
local msg   = gma.gui.msgbox

local hnd   = gma.show.getobj.handle
local nme   = gma.show.getobj.name

-- ========================= AUTO-DETECT BASE DIRECTORY =====================================
-- Use the running grandMA2 software version (gma.show.getvar("VERSION")) to build the
-- exact importexport path. Falls back to a filesystem scan if the Lua API returns nil.
local MA_ROOT = "C:/ProgramData/MA Lighting Technologies/grandma"

local function DetectBaseDir()
  -- Primary: ask the running console for its version string (e.g. "3.9.61")
  local ver = gma.show.getvar("VERSION")
  if ver and ver ~= "" then
    -- VERSION returns full build (e.g. "3.9.61.5") but the folder uses only
    -- the first three segments (e.g. "gma2_V_3.9.61"). Strip the 4th if present.
    local short = ver:match("^(%d+%.%d+%.%d+)") or ver
    local dir_name = "gma2_V_" .. short
    local ie = MA_ROOT .. "/" .. dir_name .. "/importexport"
    return ie, dir_name
  end
  -- Fallback: scan filesystem for gma2_V_* folders, pick the newest
  local h = io.popen('dir /b "' .. MA_ROOT:gsub("/","\\") .. '" 2>nul')
  if not h then return nil end
  local candidates = {}
  for line in h:lines() do
    if line:match("^gma2_V_") then
      candidates[#candidates+1] = line
    end
  end
  h:close()
  table.sort(candidates, function(a,b) return a > b end)
  if #candidates > 0 then
    local dir_name = candidates[1]
    return MA_ROOT .. "/" .. dir_name .. "/importexport", dir_name
  end
  return nil
end

local BASE_DIR, BASE_VER = DetectBaseDir()
-- ==========================================================================================

local FIRST_ROW_SONGS = 14
local COLS_PER_ROW    = 15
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
  echo("SAS-C: trying " .. full)
  local f = io.open(full, "r")
  if not f then return nil, "Cannot open file: " .. full end
  local t = f:read("*a"); f:close()
  echo("SAS-C: loaded " .. full)
  return t
end

local function SanitizeName(s_raw)
  local s = Trim(s_raw or "")
  s = s:gsub("[^\032-\126]", "")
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

-- Format a song index for labels: integer as "1", float as "1.5" (no trailing zeros).
-- Needed because song_index in CSV may be a decimal (e.g. an encore slotted as 2.5
-- to align with the rundown's cue list numbering).
local function FormatIndex(n)
  if type(n) ~= "number" then return tostring(n or "") end
  if n == math.floor(n) then
    return string.format("%d", n)
  end
  -- trim trailing zeros from the decimal part for cleaner labels
  local s = tostring(n)
  s = s:gsub("0+$", ""):gsub("%.$", ".0")
  return s
end

local function FormatNumber(value)
  local number = tonumber(value)
  if not number then return tostring(value or "") end
  if number == math.floor(number) then
    return string.format("%d", number)
  end
  return tostring(number)
end
-- Parse a comma-separated list of ViewButton addresses (e.g. "1.9,1.19,1.29").
-- Each token must match the x.y pattern (e.g. "1.9"). Invalid tokens are skipped.
local function ParseVBList(s)
  local out = {}
  for tok in tostring(s or ""):gmatch("[^,%s]+") do
    local t = Trim(tok)
    if t:match("^%d+%.%d+$") then
      out[#out+1] = t
    end
  end
  return out
end

-- Join a list into a comma string for SetVar / logging.
local function JoinList(list)
  return table.concat(list, ",")
end

-- ------------------------- CSV parsing -----------------------------------------------------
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

local function SetSequenceColor(num, hex6)
  if not hex6 or hex6 == "" then return end
  cmd(("Appearance Sequence %d /color=%s"):format(num, hex6))
end

-- Build the chained /cmd string for a song's Cue 0.5:
--   SpecialMaster 3.<sm> At <bpm> ; Assign View <n> ViewButton <vb1>
--                                 ; Assign View <n> ViewButton <vb2> ; ...
-- ViewButton takes x.y address (e.g. 1.9, 1.19). No "At" keyword.
-- Spaces around each semicolon are REQUIRED by grandMA2 command line parser.
-- Build the chained /cmd string. ViewButton addresses are "x.y" strings (e.g. "1.9").
local function BuildCueCmd(sm_index, bpm, view_num, vb_list)
  local bpm_text = FormatNumber(bpm)
  local parts = { ("SpecialMaster 3.%d At %s"):format(sm_index, bpm_text) }
  for _, vb in ipairs(vb_list) do
    parts[#parts+1] = ("Assign View %d ViewButton %s"):format(view_num, vb)
  end
  return table.concat(parts, " ; ")
end

local function BuildSongSequenceAt(num, seq_label, bpm, sm_index, view_num, vb_list, appearance_hex6)
  bpm = tonumber(bpm) or DEFAULT_BPM
  sm_index = tonumber(sm_index) or 1
  if sm_index < 1 then sm_index = 1 end

  cmd(("Store Sequence %d Cue 0.5 /nc"):format(num))
  if seq_label and seq_label ~= "" then
    cmd(('Label Sequence %d "%s"'):format(num, seq_label))
  end
  cmd(('Label Sequence %d Cue 0.5 "STB"'):format(num))

  local chained_cmd = BuildCueCmd(sm_index, bpm, view_num, vb_list)
  cmd(('Assign Sequence %d Cue 0.5 /cmd="%s"'):format(num, chained_cmd))

  if appearance_hex6 then
    SetSequenceColor(num, appearance_hex6)
  end
end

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

function BuildShowfileMagic_Views()

  cmd('lock plugin "Build Showfile Magic (Views)"')

  if not BASE_DIR then
    msg("ERROR", "Cannot find gma2_V_* folder under\n" .. MA_ROOT ..
        "\nPlease check your grandMA2 installation.")
    return BuildShowfileMagic_Views
  end
  echo("SAS-C: detected " .. (BASE_VER or "?") .. " -> " .. BASE_DIR)

  local cont = ask("Build Showfile Magic - Views",
                   "Create sequences with per-song Effect View binding on Cue 0.5?")
  if cont == nil then return BuildShowfileMagic_Views end

  local csvname = Trim(inp("CSV file name (in fixed base dir)", "performers_songs.csv"))
  if csvname == "" then msg("ERROR","No CSV name"); return BuildShowfileMagic_Views end

  local start_seq = tonumber(inp("Start SEQUENCE number (default 311)", "311"))
  if not start_seq then msg("ERROR","Invalid start sequence number"); return BuildShowfileMagic_Views end

  local sm_index = tonumber(inp("SpecialMaster index (3.<n>)", "1"))
  while not sm_index or sm_index < 1 do
    local again = ask("ERROR: SpecialMaster", "Index must be a positive integer. Try again?")
    if not again then return BuildShowfileMagic_Views end
    sm_index = tonumber(inp("SpecialMaster index (3.<n>)", "1"))
  end

  -- ViewButton addresses to assign the Effect View to (x.y format, comma-separated).
  -- e.g. "1.9,1.19,1.29,1.39,1.49" assigns the View to those ViewButtons.
  local vb_list = ParseVBList(inp("Effect ViewButton addresses (comma list)", "1.9,1.19,1.29,1.39,1.49"))
  while #vb_list == 0 do
    local again = ask("ERROR: ViewButton", "Enter at least one address (x.y format). Try again?")
    if not again then return BuildShowfileMagic_Views end
    vb_list = ParseVBList(inp("Effect ViewButton addresses (comma list)", "1.9,1.19,1.29,1.39,1.49"))
  end

  local vb_joined = "VB " .. JoinList(vb_list)

  local start_view = tonumber(inp("Start VIEW number (one View per song)", "101"))
  if not start_view or start_view < 1 then
    msg("ERROR","Invalid start VIEW number"); return BuildShowfileMagic_Views
  end

  local start_page = tonumber(inp("Start PAGE number", "1"))
  if not start_page or start_page < 1 then msg("ERROR","Invalid start PAGE number"); return BuildShowfileMagic_Views end

  local start_exec = tonumber(inp("Start EXECUTOR number", "1"))
  if not start_exec or start_exec < 1 then msg("ERROR","Invalid start EXECUTOR number"); return BuildShowfileMagic_Views end

  local allow_overwrite = ask("Overwrite?", "If a sequence slot is occupied, replace it?")

  -- Store ViewButton list as a grandMA2 user variable for later reference.
  cmd(('SetVar "sfm_vb"="%s"'):format(JoinList(vb_list)))
  cmd(('SetVar "sfm_view_start"="%d"'):format(start_view))
  echo(("SAS-C: SetVar sfm_vb=%s, sfm_view_start=%d"):format(vb_joined, start_view))

  local text, err = ReadWholeFile(csvname)
  if not text then msg("ERROR", err); return BuildShowfileMagic_Views end

  local rows = ParseArtistCSV(text)
  if #rows == 0 then msg("ERROR","CSV parsed to zero items"); return BuildShowfileMagic_Views end

  local artist_order, groups = GroupByArtist(rows)

  local assign_map = {}

  local made, skipped = 0, 0
  local artist_row_offset = 0

  -- Global song cursor for per-song View number allocation (+1 per song across all artists)
  local view_cursor = start_view

  for _, artist in ipairs(artist_order) do
    local list = groups[artist]
    local n = #list

    local extra = (n > FIRST_ROW_SONGS) and (n - FIRST_ROW_SONGS) or 0
    local rows_needed = 1 + math.ceil(extra / COLS_PER_ROW)

    local base_for_artist = start_seq + artist_row_offset

    if HasSequenceAt(base_for_artist) then
      if allow_overwrite then
        cmd(("Delete Sequence %d /nc"):format(base_for_artist))
        BuildArtistHeaderAt(base_for_artist, artist)
        echo(("SAS-C: header replaced at %d for artist '%s'"):format(base_for_artist, artist))
        made = made + 1
      else
        local old = LabelOfSequence(base_for_artist)
        echo(("SAS-C: header slot occupied %d (exists: '%s'); skipped header for '%s'"):format(
          base_for_artist, old, artist))
        skipped = skipped + 1
      end
    else
      BuildArtistHeaderAt(base_for_artist, artist)
      echo(("SAS-C: header created at %d for artist '%s'"):format(base_for_artist, artist))
      made = made + 1
    end

    assign_map[artist] = {}

    for j = 1, n do
      local r = list[j]
      local clean = SanitizeName(r.name)
      if clean ~= Trim(r.name or "") then
        echo(('SAS-C: sanitized "%s" -> "%s"'):format(Trim(r.name or ""), clean))
      end
      local seq_name = "S" .. FormatIndex(r.index) .. "-" .. clean

      local target_num
      if j <= FIRST_ROW_SONGS then
        target_num = base_for_artist + j
      else
        local k = j - FIRST_ROW_SONGS
        local row_idx = 1 + math.floor((k - 1) / COLS_PER_ROW)
        local col_in  = (k - 1) % COLS_PER_ROW
        target_num = base_for_artist + row_idx * ROW_STRIDE + (col_in + 1)
      end

      local bpm_val = tonumber(r.bpm)
      if not bpm_val then
        echo(("SAS-C: BPM missing/invalid for '%s' (artist: %s); using %d"):format(seq_name, artist, DEFAULT_BPM))
        bpm_val = DEFAULT_BPM
      end

      local app_hex6 = r.appearance
      if (not app_hex6) and Trim(r.appearance_raw or "") ~= "" then
        echo(("SAS-C: invalid appearance '%s' for %s; ignored"):format(tostring(r.appearance_raw), seq_name))
      end

      local this_view = view_cursor

      if HasSequenceAt(target_num) then
        if allow_overwrite then
          cmd(("Delete Sequence %d /nc"):format(target_num))
          BuildSongSequenceAt(target_num, seq_name, bpm_val, sm_index, this_view, vb_list, app_hex6)
          echo(("SAS-C: replaced Seq %d -> %s (BPM=%s, SM=3.%d, View=%d->VB %s, App=%s)"):format(
            target_num, seq_name, FormatNumber(bpm_val), sm_index, this_view, vb_joined, tostring(app_hex6 or "-")))
          made = made + 1
        else
          local old = LabelOfSequence(target_num)
          echo(("SAS-C: keep existing %d (exists: '%s') for %s"):format(target_num, old, seq_name))
        end
      else
        BuildSongSequenceAt(target_num, seq_name, bpm_val, sm_index, this_view, vb_list, app_hex6)
        echo(("SAS-C: created Seq %d -> %s (BPM=%s, SM=3.%d, View=%d->VB %s, App=%s)"):format(
          target_num, seq_name, FormatNumber(bpm_val), sm_index, this_view, vb_joined, tostring(app_hex6 or "-")))
        made = made + 1
      end

      assign_map[artist][#assign_map[artist]+1] = {
        seq = target_num, name = seq_name, view = this_view
      }

      view_cursor = view_cursor + 1
    end

    artist_row_offset = artist_row_offset + rows_needed * ROW_STRIDE
  end

  -- ========================= ASSIGN TO EXECUTORS ==========================================
  local artist_page_offset = 0
  local total_assigned = 0

  for _, artist in ipairs(artist_order) do
    local page_no = start_page + artist_page_offset
    local song_list = assign_map[artist] or {}

    cmd(("Store Page %d /nc"):format(page_no))
    cmd(('Label Page %d "%s"'):format(page_no, SanitizeName(artist)))

    for i = 1, #song_list do
      local seq_num = song_list[i].seq
      local exec_no = start_exec + (i - 1)
      cmd(("Assign Sequence %d At Page %d Executor %d"):format(seq_num, page_no, exec_no))
      echo(("SAS-C: assigned Seq %d -> Page %d Exec %d (artist: %s)"):format(seq_num, page_no, exec_no, artist))
      total_assigned = total_assigned + 1
    end

    artist_page_offset = artist_page_offset + 1
  end

  -- ========================= CREATE EMPTY EFFECTS (ALWAYS OVERWRITE) ======================
  local eff_start = tonumber(inp("Start EFFECT number (pool index)", "1"))
  if not eff_start or eff_start < 1 then msg("ERROR","Invalid start EFFECT number"); return BuildShowfileMagic_Views end

  local eff_step  = tonumber(inp("Effect step (gap between effects)", "40"))
  if not eff_step or eff_step < 1 then msg("ERROR","Invalid effect step"); return BuildShowfileMagic_Views end

  local effect_cursor = eff_start
  local total_effects = 0

  for _, artist in ipairs(artist_order) do
    local song_list = assign_map[artist] or {}
    for i = 1, #song_list do
      local eff_label = song_list[i].name
      BuildEmptyEffectAt(effect_cursor, eff_label)
      echo(("SAS-C: effect created %d -> %s"):format(effect_cursor, eff_label))
      total_effects = total_effects + 1
      effect_cursor = effect_cursor + eff_step
    end
  end

  msg("Build Showfile Magic - Views (v2.4)",
      ("Done. Seqs: %d made / %d skipped; Assigned: %d; Effects: %d; Views bound: %d..%d -> VB [%s]"):format(
        made, skipped, total_assigned, total_effects,
        start_view, view_cursor - 1, vb_joined))

  return BuildShowfileMagic_Views
end

return BuildShowfileMagic_Views
