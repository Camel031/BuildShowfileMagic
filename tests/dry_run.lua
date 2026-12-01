-- Offline dry run for the grandMA2 plugins in Plugin/.
-- Replaces the gma.* API with stubs, feeds scripted answers to the input
-- dialogs and prints every command the plugin would send to the console.
--
-- Usage (Lua 5.3/5.4):
--   lua tests/dry_run.lua Plugin/BuildShowfileMagic_Views.lua ImportExport/single_artist_example.csv 311 1 1.9 101 1 1 1 40
-- Arguments after the plugin and CSV are the answers to the plugin's text
-- prompts, in order (the CSV name prompt is answered automatically).

local plugin_path, csv_path = arg[1], arg[2]
assert(plugin_path and csv_path, "usage: dry_run.lua <plugin.lua> <file.csv> [answers...]")

local answers = { csv_path:match("[^/\\]+$") }
for i = 3, #arg do answers[#answers + 1] = arg[i] end
local next_answer = 0

local csv_dir = csv_path:match("^(.*)[/\\]") or "."
local real_open = io.open
io.open = function(path, mode)
  -- Redirect reads from the console's importexport folder to the CSV folder.
  local name = path:match("importexport/(.+)$")
  if name then return real_open(csv_dir .. "/" .. name, mode) end
  return real_open(path, mode)
end

gma = {
  cmd = function(c) print(c) end,
  echo = function() end,
  sleep = function() end,
  textinput = function(title, default)
    next_answer = next_answer + 1
    return answers[next_answer] or default
  end,
  gui = {
    msgbox = function(title, text) io.stderr:write(title .. ": " .. text .. "\n") end,
    confirm = function() return true end,
  },
  show = {
    getvar = function(name) if name == "VERSION" then return "3.9.60.65" end end,
    getobj = {
      handle = function() return nil end,  -- empty show: every pool slot is free
      name = function() return nil end,
    },
  },
}

local entry = dofile(plugin_path)
entry()
