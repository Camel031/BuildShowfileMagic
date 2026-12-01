-- PatchCueCmd.lua  By Yi-Cian (Camel) Huang
-- Rewrites Cue 0.5 /cmd on existing song Sequences WITHOUT rebuilding anything
-- else. Use this on sequences already created by BuildShowfileMagic_Views when the
-- ViewButton list, View numbering or SpecialMaster index changes.
--
-- What it does per song sequence:
--   Assign Sequence <num> Cue 0.5 /cmd="SpecialMaster 3.<sm> At <bpm>
--     ; Assign View <view_n> ViewButton <vb1>
--     ; Assign View <view_n> ViewButton <vb2> ; ..."
--
-- It recalculates sequence pool positions from the CSV + start_seq using the
-- same row-stride layout as the main plugin, so no manual slot lookup needed.

local cmd   = gma.cmd
local echo  = gma.echo
local ask   = gma.gui.confirm
local inp   = gma.textinput
local msg   = gma.gui.msgbox
local hnd   = gma.show.getobj.handle

local MA_ROOT = "C:/ProgramData/MA Lighting Technologies/grandma"

local function DetectBaseDir()
  local ver = gma.show.getvar("VERSION")
  if ver and ver ~= "" then
    local short = ver:match("^(%d+%.%d+%.%d+)") or ver
    return MA_ROOT .. "/gma2_V_" .. short .. "/importexport"
  end
  local h = io.popen('dir /b "' .. MA_ROOT:gsub("/","\\") .. '" 2>nul')
  if not h then return nil end
  local candidates = {}
  for line in h:lines() do
    if line:match("^gma2_V_") then candidates[#candidates+1] = line end
  end
  h:close()
  table.sort(candidates, function(a,b) return a > b end)
  if #candidates > 0 then return MA_ROOT .. "/" .. candidates[1] .. "/importexport" end
  return nil
end

local BASE_DIR = DetectBaseDir()

local FIRST_ROW_SONGS = 14
local COLS_PER_ROW    = 15
local ROW_STRIDE      = 16
local DEFAULT_BPM     = 120

local function Trim(s)
  if not s then return "" end
  return (tostring(s):gsub("^%s+",""):gsub("%s+$",""))
end

local function FormatIndex(n)
  if type(n) ~= "number" then return tostring(n or "") end
  if n == math.floor(n) then return string.format("%d", n) end
  local s = tostring(n)
  s = s:gsub("0+$", ""):gsub("%.$", ".0")
  return s
end

local function FormatNumber(value)
  local number = tonumber(value)
  if not number then return tostring(value or "") end
  if number == math.floor(number) then return string.format("%d", number) end
  return tostring(number)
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

local function ReadWholeFile(name)
  local full = join(BASE_DIR, name)
  local f = io.open(full, "r")
  if not f then return nil, "Cannot open: " .. full end
  local t = f:read("*a"); f:close()
  return t
end

local function ParseVBList(s)
  local out = {}
  for tok in tostring(s or ""):gmatch("[^,%s]+") do
    local t = Trim(tok)
    if t:match("^%d+%.%d+$") then out[#out+1] = t end
  end
  return out
end

-- Parse all songs from CSV, grouped by artist (same logic as main plugin).
local function ParseAndGroup(text)
  local order, groups, seen = {}, {}, {}
  for line in text:gmatch("[^\r\n]+") do
    local raw = Trim(line)
    if raw ~= "" and raw:sub(1,1) ~= "#" then
      local cols = {}
      for col in raw:gmatch("([^,]+)") do cols[#cols+1] = Trim(col) end
      if #cols >= 3 then
        local artist   = cols[1]
        local ix       = tonumber(cols[2])
        local songname = cols[3]
        local bpm      = tonumber(cols[4] or "")
        if artist ~= "" and ix and songname and songname ~= "" then
          if not seen[artist] then
            seen[artist] = true
            order[#order+1] = artist
            groups[artist] = {}
          end
          groups[artist][#groups[artist]+1] = { index=ix, name=songname, bpm=bpm }
        end
      end
    end
  end
  for _, list in pairs(groups) do
    table.sort(list, function(x,y)
      if x.index == y.index then return (x.name or "") < (y.name or "") end
      return x.index < y.index
    end)
  end
  return order, groups
end

local function BuildCueCmd(sm_index, bpm, view_num, vb_list)
  local parts = { ("SpecialMaster 3.%d At %s"):format(sm_index, FormatNumber(bpm)) }
  for _, vb in ipairs(vb_list) do
    parts[#parts+1] = ("Assign View %d ViewButton %s"):format(view_num, vb)
  end
  return table.concat(parts, " ; ")
end

---------------------------------------------------------------------------------------------
function PatchCueCmd()

  if not BASE_DIR then
    msg("ERROR", "Cannot find gma2_V_* folder under\n" .. MA_ROOT)
    return PatchCueCmd
  end

  local cont = ask("Patch Cue CMD",
    "Rewrite Cue 0.5 /cmd on existing sequences to fix Assign View syntax?")
  if cont == nil then return PatchCueCmd end

  local csvname = Trim(inp("CSV file name", "performers_songs.csv"))
  if csvname == "" then msg("ERROR","No CSV name"); return PatchCueCmd end

  local start_seq = tonumber(inp("Start SEQUENCE number (must match original run)", "311"))
  if not start_seq then msg("ERROR","Invalid"); return PatchCueCmd end

  local sm_index = tonumber(inp("SpecialMaster index (3.<n>)", "1"))
  if not sm_index or sm_index < 1 then msg("ERROR","Invalid"); return PatchCueCmd end

  local vb_list = ParseVBList(inp("Effect ViewButton addresses (comma list)", "1.9,1.19,1.29,1.39,1.49"))
  if #vb_list == 0 then msg("ERROR","No valid ViewButton addresses"); return PatchCueCmd end

  local start_view = tonumber(inp("Start VIEW number", "101"))
  if not start_view or start_view < 1 then msg("ERROR","Invalid"); return PatchCueCmd end

  local text, err = ReadWholeFile(csvname)
  if not text then msg("ERROR", err); return PatchCueCmd end

  local artist_order, groups = ParseAndGroup(text)
  if #artist_order == 0 then msg("ERROR","No data in CSV"); return PatchCueCmd end

  local patched = 0
  local view_cursor = start_view
  local artist_row_offset = 0

  for _, artist in ipairs(artist_order) do
    local list = groups[artist]
    local n = #list
    local extra = (n > FIRST_ROW_SONGS) and (n - FIRST_ROW_SONGS) or 0
    local rows_needed = 1 + math.ceil(extra / COLS_PER_ROW)
    local base = start_seq + artist_row_offset

    for j = 1, n do
      local r = list[j]
      local target_num
      if j <= FIRST_ROW_SONGS then
        target_num = base + j
      else
        local k = j - FIRST_ROW_SONGS
        local row_idx = 1 + math.floor((k - 1) / COLS_PER_ROW)
        local col_in  = (k - 1) % COLS_PER_ROW
        target_num = base + row_idx * ROW_STRIDE + (col_in + 1)
      end

      local bpm = tonumber(r.bpm) or DEFAULT_BPM
      local new_cmd = BuildCueCmd(sm_index, bpm, view_cursor, vb_list)

      if hnd("Sequence " .. tostring(target_num)) then
        cmd(('Assign Sequence %d Cue 0.5 /cmd="%s"'):format(target_num, new_cmd))
        echo(("PATCH: Seq %d Cue 0.5 /cmd updated (View=%d, BPM=%s)"):format(
          target_num, view_cursor, FormatNumber(bpm)))
        patched = patched + 1
      else
        echo(("PATCH: Seq %d not found, skipped"):format(target_num))
      end

      view_cursor = view_cursor + 1
    end

    artist_row_offset = artist_row_offset + rows_needed * ROW_STRIDE
  end

  msg("Patch Cue CMD", ("Done. %d sequences patched."):format(patched))
  return PatchCueCmd
end

return PatchCueCmd
