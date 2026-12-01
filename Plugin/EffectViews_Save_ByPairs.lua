-- EffectViews_SingleArtist_ByPairs_UsingViewButton.lua (no BOM)
-- By Yi-Cian (Camel) Huang
-- Single-artist version (no CSV):
--   Inputs: ViewButton x.y, /screen=z, start View number, artist name, song count.
--   Behavior: two songs per view (last single if odd), using Down navigation with small delays.
--   Naming: <Artist>_Song1-2, <Artist>_Song3-4, ..., last page <Artist>_SongN when odd.

local cmd   = gma.cmd
local inp   = gma.textinput
local msgbx = gma.gui.msgbox
local echo  = gma.echo
local sleep = gma.sleep

-- key delay (ms) for Down to let UI keep up; tweak if needed
local DEFAULT_KEY_DELAY_MS = 80

local function trim(s)
  if not s then return "" end
  return (tostring(s):gsub("^%s+",""):gsub("%s+$",""))
end

local function sanitize_name(s_raw)
  local s = trim(s_raw or "")
  s = s:gsub("[^\032-\126]","")      -- printable ASCII only
  s = s:gsub("&","and")
  s = s:gsub("[\"']","")
  s = s:gsub("[/\\:%;%[%]%{%}%(%),%.%+%*=%?!@#%%%^<>|`~]","-")
  s = s:gsub("%s+"," "):gsub("%-+","-"):gsub("^%s+",""):gsub("%s+$","")
  if s == "" then s = "Name" end
  return s
end

local function press_down(times, ms)
  times = tonumber(times) or 1
  ms = tonumber(ms) or DEFAULT_KEY_DELAY_MS
  for i = 1, times do
    cmd("Down")
    sleep(ms / 1000.0)
  end
end

function EffectViews_SingleArtist_ByPairs_UsingViewButton()
  -- inputs (fatal error dialogs only)
  local vb = trim(inp("ViewButton index (x.y)", "1.1"))
  if vb == "" or not vb:match("^%d+%.%d+$") then
    msgbx("ERROR","Invalid ViewButton index (use format x.y)")
    return EffectViews_SingleArtist_ByPairs_UsingViewButton
  end

  local screen = tonumber(inp("Target screen number for /screen", "2"))
  if not screen or screen < 1 then
    msgbx("ERROR","Invalid screen number")
    return EffectViews_SingleArtist_ByPairs_UsingViewButton
  end

  local view_cursor = tonumber(inp("Start View number to store", "101"))
  if not view_cursor or view_cursor < 1 then
    msgbx("ERROR","Invalid start view number")
    return EffectViews_SingleArtist_ByPairs_UsingViewButton
  end

  local artist_name = sanitize_name(inp("Artist name", "Artist"))
  if artist_name == "" then artist_name = "Artist" end

  local songs = tonumber(inp("Song count for this artist", "6"))
  if not songs or songs < 1 then
    msgbx("ERROR","Invalid song count")
    return EffectViews_SingleArtist_ByPairs_UsingViewButton
  end

  -- load layout
  cmd(string.format("ViewButton %s /screen=%d", vb, screen))
  sleep(0.12)

  echo(string.format("EV-SA: VB %s (/screen=%d), StartView=%d, Artist=%s, Songs=%d",
        vb, screen, view_cursor, artist_name, songs))
  echo("EV-SA: Ensure selection is on this artist's FIRST song FIRST effect cell.")

  -- main loop: two songs per view
  local i = 1
  while i <= songs do
    local has_pair = (i + 1) <= songs
    local label = has_pair
      and string.format("%s_S%d-%d", artist_name, i, i+1)
      or  string.format("%s_S%d",   artist_name, i)

    -- store & label current viewport
    sleep(0.08)
    cmd(string.format("Store View %d /screen=%d /o", view_cursor, screen))
    sleep(0.06)
    cmd(string.format('Label View %d "%s"', view_cursor, label))
    sleep(0.06)

    echo(string.format("EV-SA: stored View %d -> %s", view_cursor, label))
    view_cursor = view_cursor + 1

    -- navigation within this artist:
    if i == 1 then
      -- after first page: align to song 3 if exists
      if songs >= 3 then press_down(2, 90) end
    else
      -- subsequent pages: if more pages remain, Down x1 (each Down "jumps two songs" by selection)
      local next_i = i + (has_pair and 2 or 1)
      if next_i <= songs then press_down(1, 90) end
    end

    -- advance index by 2 when paired; by 1 when last single
    i = i + (has_pair and 2 or 1)
  end

  echo("EV-SA: Done creating two-songs-per-view snapshots (single artist).")
  return EffectViews_SingleArtist_ByPairs_UsingViewButton
end

return EffectViews_SingleArtist_ByPairs_UsingViewButton
