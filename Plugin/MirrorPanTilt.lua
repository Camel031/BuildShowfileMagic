---------------------------------------------------------------------------------------------
-- MirrorPanTilt.lua  By Yi-Cian (Camel) Huang
-- v0.2 - Mirror Pan/Tilt of current selection by selection-order pairing.
--
-- Algorithm:
--   For a selection of N fixtures captured in selection order S[1..N]:
--     For each i in 1..N, partner = N+1-i
--       newTilt[S[i]] = oldTilt[S[partner]]
--       newPan [S[i]] = -oldPan [S[partner]]   -- simple negate (values are degrees)
--   Result: live mirrored values written back to programmer.
--
-- How values are read/written:
--   grandMA2 Lua API has no reliable way to read a fixture's current Pan/Tilt from
--   the programmer. Standard workaround: Store -> Export XML -> Parse.
--   Since MA2 stores Pan/Tilt in degrees in the preset XML, mirroring the value is
--   simply (-pan) / (tilt unchanged), and writing back is plain `Fixture X At Pan Y`.
--   No XML re-import is needed.
--
-- Pipeline:
--   1) Store Group 9999 (captures Selection IDs in selection order)
--   2) Export Group 9999 to xml; parse fixture-id list S[]
--   3) Store Preset 2.9999 /All (captures Position values from programmer)
--   4) Export Preset 2.9999 to xml; parse Pan/Tilt degrees per fixture
--   5) Compute mirror values per fixture
--   6) Apply via per-fixture `Fixture X Attribute "Pan"/"Tilt" At Y`
--   7) Re-select Group 9999 (restore original selection)
--   8) Delete Group 9999, Preset 2.9999, temp xml files
--
-- Assumptions:
--   - Rig is symmetric: same model, same mounting orientation, Pan home (0 degree)
--     faces stage front. Inverted-mounted fixtures should already have their
--     Pan-invert set in the MA2 fixture sheet before running this plugin.
--   - Only Pan and Tilt are touched. Color / Gobo / Dimmer / etc. untouched.
--   - Only main subfixture (sub_index=0) is mirrored. Pixel subfixtures skipped.
---------------------------------------------------------------------------------------------

local cmd  = gma.cmd
local echo = gma.echo

-- ========================= AUTO-DETECT BASE DIRECTORY =====================================
local MA_ROOT = "C:/ProgramData/MA Lighting Technologies/grandma"

local function DetectBaseDir()
  local ver = gma.show.getvar("VERSION")
  if ver and ver ~= "" then
    local short = ver:match("^(%d+%.%d+%.%d+)") or ver
    return MA_ROOT .. "/gma2_V_" .. short .. "/importexport"
  end
  local h = io.popen('dir /b "' .. MA_ROOT:gsub("/", "\\") .. '" 2>nul')
  if not h then return nil end
  local cands = {}
  for line in h:lines() do
    if line:match("^gma2_V_") then cands[#cands + 1] = line end
  end
  h:close()
  table.sort(cands, function(a, b) return a > b end)
  if #cands > 0 then return MA_ROOT .. "/" .. cands[1] .. "/importexport" end
  return nil
end

local BASE_DIR = DetectBaseDir()

-- ========================= CONSTANTS ======================================================
local TEMP_GROUP_NUM = 9999
local TEMP_PRESET    = "2.9999"          -- Position pool, slot 9999
local GROUP_FILE     = "_mirror_grp.xml"
local PRESET_FILE    = "_mirror_pre.xml"

-- ========================= FILE I/O =======================================================
local function ReadFile(path)
  local f = io.open(path, "r")
  if not f then return nil end
  local s = f:read("*a"); f:close()
  return s
end

local function SafeRemove(path)
  if path then pcall(os.remove, path) end
end

-- ========================= XML PARSING ====================================================
-- Pull fixture-id list out of a Group XML, in document order.
-- Group format:
--   <Subfixtures>
--     <Subfixture fix_id="N" />
--     ...
--   </Subfixtures>
local function ParseGroupOrder(xml)
  local ids = {}
  for tag in xml:gmatch("<Subfixture[^>]*/?>") do
    local id  = tag:match('fix_id="(%d+)"')
    local sub = tag:match('sub_index="(%d+)"') or "0"
    if id and sub == "0" then
      ids[#ids + 1] = tonumber(id)
    end
  end
  return ids
end

-- Walk PresetValue blocks in a Position Preset XML, return { [fix_id] = {pan=..., tilt=...} }.
-- Preset format (MA2 3.9.x):
--   <PresetValue Value="-72.900002">
--     <Channel fixture_id="1" attribute_name="PAN" />
--   </PresetValue>
local function ParsePresetValues(xml)
  local vals = {}
  for block in xml:gmatch("<PresetValue.-</PresetValue>") do
    local v    = block:match('Value="([^"]+)"')
    local fid  = block:match('fixture_id="(%d+)"')
    local attr = block:match('attribute_name="(%w+)"')
    if v and fid and attr then
      v = tonumber(v)
      fid = tonumber(fid)
      vals[fid] = vals[fid] or {}
      local nlow = attr:lower()
      if nlow == "pan" then
        vals[fid].pan = v
      elseif nlow == "tilt" then
        vals[fid].tilt = v
      end
    end
  end
  return vals
end

-- ========================= MAIN ==========================================================
local function MirrorPanTilt()
  if not BASE_DIR then
    echo("MirrorPanTilt: cannot detect grandMA2 importexport directory. Aborted.")
    return
  end

  local groupPath  = BASE_DIR .. "/" .. GROUP_FILE
  local presetPath = BASE_DIR .. "/" .. PRESET_FILE

  -- Stale temp from a previously aborted run.
  SafeRemove(groupPath)
  SafeRemove(presetPath)

  -- 1) Capture selection order.
  cmd("Store Group " .. TEMP_GROUP_NUM .. " /Overwrite /NoConfirm")
  cmd('Export Group ' .. TEMP_GROUP_NUM .. ' "' .. GROUP_FILE .. '" /NoConfirm')

  local groupXml = ReadFile(groupPath)
  if not groupXml then
    echo("MirrorPanTilt: failed to read " .. groupPath .. ". Selection empty?")
    cmd("Delete Group " .. TEMP_GROUP_NUM .. " /NoConfirm")
    return
  end

  local selection = ParseGroupOrder(groupXml)
  local N = #selection
  if N < 2 then
    echo("MirrorPanTilt: selection has " .. N .. " fixtures (need >= 2). Aborted.")
    cmd("Delete Group " .. TEMP_GROUP_NUM .. " /NoConfirm")
    SafeRemove(groupPath)
    return
  end
  echo("MirrorPanTilt: selection size = " .. N)

  -- 2) Capture programmer Position values.
  cmd("Store Preset " .. TEMP_PRESET .. " /Overwrite /NoConfirm /All")
  cmd('Export Preset ' .. TEMP_PRESET .. ' "' .. PRESET_FILE .. '" /NoConfirm')

  local presetXml = ReadFile(presetPath)
  if not presetXml then
    echo("MirrorPanTilt: failed to read " .. presetPath .. ". No Pan/Tilt in programmer?")
    cmd("Delete Group "  .. TEMP_GROUP_NUM .. " /NoConfirm")
    cmd("Delete Preset " .. TEMP_PRESET    .. " /NoConfirm")
    SafeRemove(groupPath)
    return
  end

  local oldVals = ParsePresetValues(presetXml)

  -- 3) Compute mirror values for each selection slot.
  local newVals = {}
  for i = 1, N do
    local self_id    = selection[i]
    local partner_id = selection[N + 1 - i]
    local pv = oldVals[partner_id] or {}
    newVals[self_id] = {
      pan  = (pv.pan  ~= nil) and (-pv.pan) or nil,
      tilt = pv.tilt,
    }
  end

  -- 4) Apply mirrored values via per-fixture At commands.
  local applied = 0
  for i = 1, N do
    local fid = selection[i]
    local nv  = newVals[fid]
    if nv then
      if nv.pan ~= nil then
        cmd(string.format('Fixture %d Attribute "Pan" At %.4f', fid, nv.pan))
        applied = applied + 1
      end
      if nv.tilt ~= nil then
        cmd(string.format('Fixture %d Attribute "Tilt" At %.4f', fid, nv.tilt))
        applied = applied + 1
      end
    end
  end

  -- 5) Restore selection to original group.
  cmd("Group " .. TEMP_GROUP_NUM)

  -- 6) Cleanup.
  cmd("Delete Group "  .. TEMP_GROUP_NUM .. " /NoConfirm")
  cmd("Delete Preset " .. TEMP_PRESET    .. " /NoConfirm")
  SafeRemove(groupPath)
  SafeRemove(presetPath)

  echo("MirrorPanTilt: done. " .. N .. " fixtures, " .. applied .. " values applied.")
end

return MirrorPanTilt
