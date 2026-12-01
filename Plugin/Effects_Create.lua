-- Effects_Create.lua  By Yi-Cian (Camel) Huang
-- Standalone plugin: create empty Effect pool slots from CSV.
-- Extracted from BuildShowfileMagic_Views so you can re-run effect creation
-- independently (e.g. to fix spacing) without rebuilding sequences/executors.
--
-- Prompts: CSV file name, start Effect number, effect step (gap).
-- Always overwrites existing Effect slots (Delete then Store).
-- Labels: "S<song_index>-<sanitized_song_name>" matching sequence/view naming.
--
-- CSV columns used: artist_name(ignored), song_index, song_name (cols 1-3 minimum).

local cmd   = gma.cmd
local echo  = gma.echo
local ask   = gma.gui.confirm
local inp   = gma.textinput
local msg   = gma.gui.msgbox
local hnd   = gma.show.getobj.handle

-- ========================= AUTO-DETECT BASE DIRECTORY =====================================
local MA_ROOT = "C:/ProgramData/MA Lighting Technologies/grandma"

local function DetectBaseDir()
  local ver = gma.show.getvar("VERSION")
  if ver and ver ~= "" then
    local short = ver:match("^(%d+%.%d+%.%d+)") or ver
    local dir_name = "gma2_V_" .. short
    return MA_ROOT .. "/" .. dir_name .. "/importexport", dir_name
  end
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
    return MA_ROOT .. "/" .. candidates[1] .. "/importexport", candidates[1]
  end
  return nil
end

local BASE_DIR, BASE_VER = DetectBaseDir()
-- ==========================================================================================

local function Trim(s)
  if not s then return "" end
  return (tostring(s):gsub("^%s+",""):gsub("%s+$",""))
end

local function FormatIndex(n)
  if type(n) ~= "number" then return tostring(n or "") end
  if n == math.floor(n) then
    return string.format("%d", n)
  end
  local s = tostring(n)
  s = s:gsub("0+$", ""):gsub("%.$", ".0")
  return s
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
  echo("EFF-C: trying " .. full)
  local f = io.open(full, "r")
  if not f then return nil, "Cannot open file: " .. full end
  local t = f:read("*a"); f:close()
  echo("EFF-C: loaded " .. full)
  return t
end

-- Parse all songs from CSV regardless of artist, sorted by index.
local function ParseSongs(text)
  local rows = {}
  for line in text:gmatch("[^\r\n]+") do
    local raw = Trim(line)
    if raw ~= "" and raw:sub(1,1) ~= "#" then
      local cols = {}
      for col in raw:gmatch("([^,]+)") do cols[#cols+1] = Trim(col) end
      if #cols >= 3 then
        local ix       = tonumber(cols[2])
        local songname = cols[3]
        if ix and songname and songname ~= "" then
          rows[#rows+1] = { index = ix, name = songname }
        end
      end
    end
  end
  table.sort(rows, function(x,y)
    if x.index == y.index then return (x.name or "") < (y.name or "") end
    return x.index < y.index
  end)
  return rows
end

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

function Effects_Create()

  if not BASE_DIR then
    msg("ERROR", "Cannot find gma2_V_* folder under\n" .. MA_ROOT ..
        "\nPlease check your grandMA2 installation.")
    return Effects_Create
  end
  echo("EFF-C: detected " .. (BASE_VER or "?") .. " -> " .. BASE_DIR)

  local cont = ask("Effects Create",
                    "Create empty Effect slots from CSV? (always overwrites)")
  if cont == nil then return Effects_Create end

  local csvname = Trim(inp("CSV file name (in fixed base dir)", "performers_songs.csv"))
  if csvname == "" then msg("ERROR","No CSV name"); return Effects_Create end

  local eff_start = tonumber(inp("Start EFFECT number (pool index)", "1"))
  if not eff_start or eff_start < 1 then
    msg("ERROR","Invalid start EFFECT number"); return Effects_Create
  end

  local eff_step = tonumber(inp("Effect step (gap between effects)", "40"))
  if not eff_step or eff_step < 1 then
    msg("ERROR","Invalid effect step"); return Effects_Create
  end

  local text, err = ReadWholeFile(csvname)
  if not text then msg("ERROR", err); return Effects_Create end

  local songs = ParseSongs(text)
  if #songs == 0 then msg("ERROR","No songs found in CSV"); return Effects_Create end

  local effect_cursor = eff_start
  local total = 0

  for i = 1, #songs do
    local s = songs[i]
    local clean = SanitizeName(s.name)
    local label = "S" .. FormatIndex(s.index) .. "-" .. clean
    BuildEmptyEffectAt(effect_cursor, label)
    echo(("EFF-C: effect created %d -> %s"):format(effect_cursor, label))
    total = total + 1
    effect_cursor = effect_cursor + eff_step
  end

  msg("Effects Create",
      ("Done. %d effects created at pool %d..%d (step %d)"):format(
        total, eff_start, effect_cursor - eff_step, eff_step))

  return Effects_Create
end

return Effects_Create
