-- EffectViews_Generate.lua  By Yi-Cian (Camel) Huang
-- v1.0 - Generate one Effect View per song from an exported View template.

local cmd = gma.cmd
local inp = gma.textinput
local msgbx = gma.gui.msgbox
local ask = gma.gui.confirm
local echo = gma.echo
local sleep = gma.sleep
local hnd = gma.show.getobj.handle

local EFFECT_WIDGET_TYPE = "454e4749"
local VIEW_COLOR = "8000FF"
local MA_ROOT = "C:/ProgramData/MA Lighting Technologies/grandma"

local function trim(value)
  if value == nil then return "" end
  return tostring(value):gsub("^%s+", ""):gsub("%s+$", "")
end

local function join(left, right)
  left = trim(left)
  right = trim(right)
  if left == "" then return right end
  if right == "" then return left end
  left = left:gsub("\\", "/"):gsub("//+", "/")
  right = right:gsub("\\", "/"):gsub("//+", "/")
  if #left > 1 and left:sub(-1) == "/" then
    left = left:sub(1, -2)
  end
  if right:sub(1, 1) == "/" then
    right = right:sub(2)
  end
  return left .. "/" .. right
end

local function detect_base_dir()
  local version = gma.show.getvar("VERSION")
  if version and version ~= "" then
    local short_version = version:match("^(%d+%.%d+%.%d+)") or version
    local directory_name = "gma2_V_" .. short_version
    return join(join(MA_ROOT, directory_name), "importexport"), directory_name
  end

  local process = io.popen('dir /b "' .. MA_ROOT:gsub("/", "\\") .. '" 2>nul')
  if not process then return nil, nil end
  local candidates = {}
  for line in process:lines() do
    if line:match("^gma2_V_") then
      candidates[#candidates + 1] = line
    end
  end
  local closed, close_error = process:close()
  if closed == nil then
    echo("EV-AUTO WARNING: version directory scan close failed: " .. tostring(close_error))
  end
  table.sort(candidates, function(left, right) return left > right end)
  if #candidates == 0 then return nil, nil end
  return join(join(MA_ROOT, candidates[1]), "importexport"), candidates[1]
end

local function sanitize_name(raw_value)
  local value = trim(raw_value)
  value = value:gsub("[^\032-\126]", "")
  value = value:gsub("&", "and")
  value = value:gsub("[\"']", "")
  value = value:gsub("[/\\:%;%[%]%{%}%(%),%.%+%*=%?!@#%%%^<>|`~]", "-")
  value = value:gsub("%s+", " "):gsub("%-+", "-")
  value = value:gsub("^%s+", ""):gsub("%s+$", "")
  if #value > 80 then value = value:sub(1, 80) end
  if value == "" then value = "Name" end
  return value
end

local function format_index(value)
  if type(value) ~= "number" then return tostring(value or "") end
  if value == math.floor(value) then
    return string.format("%d", value)
  end
  local formatted = tostring(value)
  return formatted:gsub("0+$", ""):gsub("%.$", ".0")
end

local function parse_song_rows(text)
  local artist_order = {}
  local groups = {}
  local seen = {}

  for line in tostring(text or ""):gmatch("[^\r\n]+") do
    local raw = trim(line)
    if raw ~= "" and raw:sub(1, 1) ~= "#" then
      local columns = {}
      for column in raw:gmatch("([^,]+)") do
        columns[#columns + 1] = trim(column)
      end

      local artist = columns[1] or ""
      local index = tonumber(columns[2] or "")
      local name = columns[3] or ""
      if artist ~= "" and index and name ~= "" then
        if not seen[artist] then
          seen[artist] = true
          artist_order[#artist_order + 1] = artist
          groups[artist] = {}
        end
        groups[artist][#groups[artist] + 1] = {
          artist = artist,
          index = index,
          name = name,
          label = "S" .. format_index(index) .. "-" .. sanitize_name(name),
        }
      end
    end
  end

  local rows = {}
  for _, artist in ipairs(artist_order) do
    table.sort(groups[artist], function(left, right)
      if left.index == right.index then
        return left.name < right.name
      end
      return left.index < right.index
    end)
    for _, row in ipairs(groups[artist]) do
      rows[#rows + 1] = row
    end
  end

  if #rows == 0 then
    return nil, "CSV parsed to zero songs"
  end
  return rows, nil
end

local function build_export_command(view_number, filename, base_dir)
  return string.format(
    'Export View %d "%s" /path="%s" /nc',
    view_number,
    filename,
    base_dir
  )
end

local function build_import_command(filename, view_number, base_dir)
  return string.format(
    'Import "%s" At View %d /path="%s" /nc',
    filename,
    view_number,
    base_dir
  )
end

local function attribute_value(tag, attribute)
  return tag:match(attribute .. '%s*=%s*"([^\"]*)"')
end

local function replace_attribute(tag, attribute, value)
  local pattern = '(' .. attribute .. '%s*=%s*")[^\"]*(")'
  local replaced, count = tag:gsub(pattern, function(prefix, suffix)
    return prefix .. tostring(value) .. suffix
  end, 1)
  if count > 0 then return replaced end

  return tag:gsub("(%s*/?>)$", function(suffix)
    return ' ' .. attribute .. '="' .. tostring(value) .. '"' .. suffix
  end, 1)
end

local function replace_first_literal(text, old_value, new_value)
  local start_position, end_position = text:find(old_value, 1, true)
  if not start_position then return nil end
  return text:sub(1, start_position - 1)
    .. new_value
    .. text:sub(end_position + 1)
end

local function transform_view_xml(xml, view_number, label, effect_number, color)
  if type(xml) ~= "string" or xml == "" then
    return nil, "Template XML is empty"
  end
  if not view_number or view_number < 1 or view_number ~= math.floor(view_number) then
    return nil, "View number must be a positive integer"
  end
  if not effect_number or effect_number < 1 or effect_number ~= math.floor(effect_number) then
    return nil, "Effect number must be a positive integer"
  end

  local view_tag = xml:match("<View%s+[^>]*>")
  if not view_tag then
    return nil, "Template XML has no View element"
  end

  local new_view_tag = replace_attribute(view_tag, "index", view_number - 1)
  new_view_tag = replace_attribute(new_view_tag, "name", label)
  xml = replace_first_literal(xml, view_tag, new_view_tag)

  local appearance_tag = xml:match("<Appearance%s+[^>]*>")
  if appearance_tag then
    local new_appearance_tag = replace_attribute(appearance_tag, "Color", color)
    xml = replace_first_literal(xml, appearance_tag, new_appearance_tag)
  else
    local insertion = new_view_tag
      .. "\n\t\t<Appearance Color=\""
      .. color
      .. "\" />"
    xml = replace_first_literal(xml, new_view_tag, insertion)
  end

  local updated = 0
  local new_offset = effect_number - 1
  xml = xml:gsub("<Widget%s+[^>]*>", function(tag)
    if attribute_value(tag, "type") ~= EFFECT_WIDGET_TYPE then
      return tag
    end

    local old_offset = tonumber(attribute_value(tag, "scroll_offset") or "")
    local old_index = tonumber(attribute_value(tag, "scroll_index") or "")
    if not old_offset or not old_index then
      return tag
    end

    local relative_index = old_index - old_offset
    updated = updated + 1
    tag = replace_attribute(tag, "scroll_offset", new_offset)
    tag = replace_attribute(tag, "scroll_index", new_offset + relative_index)
    return tag
  end)

  if updated == 0 then
    return nil, "Template XML has no scrollable Effect Pool Widget"
  end
  return xml, nil
end

local function read_whole_file(path)
  local file, open_error = io.open(path, "rb")
  if not file then
    return nil, "Cannot open file: " .. path .. " (" .. tostring(open_error) .. ")"
  end

  local content, read_error = file:read("*a")
  local closed, close_error = file:close()
  if not content then
    return nil, "Cannot read file: " .. path .. " (" .. tostring(read_error) .. ")"
  end
  if closed == nil then
    return nil, "Cannot close file after read: " .. path .. " (" .. tostring(close_error) .. ")"
  end
  return content, nil
end

local function write_whole_file(path, content)
  local file, open_error = io.open(path, "wb")
  if not file then
    return nil, "Cannot create file: " .. path .. " (" .. tostring(open_error) .. ")"
  end

  local wrote, write_error = file:write(content)
  if not wrote then
    local closed, close_error = file:close()
    if closed == nil then
      echo("EV-AUTO WARNING: close after write failure also failed: " .. tostring(close_error))
    end
    return nil, "Cannot write file: " .. path .. " (" .. tostring(write_error) .. ")"
  end

  local closed, close_error = file:close()
  if closed == nil then
    return nil, "Cannot close file after write: " .. path .. " (" .. tostring(close_error) .. ")"
  end
  return true, nil
end

local function file_exists(path)
  local file = io.open(path, "rb")
  if not file then return false end
  local closed, close_error = file:close()
  if closed == nil then
    echo("EV-AUTO WARNING: existence check close failed: " .. tostring(close_error))
  end
  return true
end

local function wait_for_file(path, attempts, delay_seconds)
  for _ = 1, attempts do
    if file_exists(path) then return true end
    sleep(delay_seconds)
  end
  return false
end

local function wait_for_view(view_number, attempts, delay_seconds)
  for _ = 1, attempts do
    local handle = hnd("View " .. tostring(view_number))
    if handle then return handle end
    sleep(delay_seconds)
  end
  return nil
end

local function remove_owned_file(path)
  if not path or path == "" or not file_exists(path) then return true end
  local removed, remove_error = os.remove(path)
  if not removed then
    echo("EV-AUTO WARNING: cannot remove temporary file "
      .. path
      .. " ("
      .. tostring(remove_error)
      .. ")")
    return false
  end
  return true
end

local function positive_integer(value)
  local number = tonumber(value)
  if not number or number < 1 or number ~= math.floor(number) then
    return nil
  end
  return number
end

local function get_default(variable_name, fallback)
  local value = gma.show.getvar(variable_name)
  if value == nil or trim(value) == "" then return tostring(fallback) end
  return tostring(value)
end

local function show_error(message)
  echo("EV-AUTO ERROR: " .. tostring(message))
  msgbx("Effect Views Auto - ERROR", tostring(message))
end

if rawget(_G, "__EV_AUTO_TEST") then
  return {
    parse_song_rows = parse_song_rows,
    transform_view_xml = transform_view_xml,
    build_export_command = build_export_command,
    build_import_command = build_import_command,
  }
end

local function EffectViews_Generate()
  local base_dir, base_version = detect_base_dir()
  if not base_dir then
    show_error("Cannot find the grandMA2 importexport directory under " .. MA_ROOT)
    return EffectViews_Generate
  end
  echo("EV-AUTO: detected " .. tostring(base_version or "?") .. " -> " .. base_dir)

  if not ask("Effect Views Auto", "Generate all one-song Effect Views now?") then
    return EffectViews_Generate
  end

  local csv_name = trim(inp(
    "CSV file name",
    get_default("sfm_csv", "performers_songs.csv")
  ))
  local template_view = positive_integer(inp("Template View number", "101"))
  local start_view = positive_integer(inp(
    "Start View number",
    get_default("sfm_view_start", "101")
  ))
  local start_effect = positive_integer(inp("Start Effect number", "1"))
  local effect_step = positive_integer(inp("Effect step", "40"))

  if csv_name == ""
    or csv_name:find("/", 1, true)
    or csv_name:find("\\", 1, true)
  then
    show_error("CSV file name must be a file name inside importexport")
    return EffectViews_Generate
  end
  if not template_view or not start_view or not start_effect or not effect_step then
    show_error("View and Effect inputs must be positive integers")
    return EffectViews_Generate
  end
  if not hnd("View " .. tostring(template_view)) then
    show_error("Template View does not exist: " .. tostring(template_view))
    return EffectViews_Generate
  end

  local csv_path = join(base_dir, csv_name)
  local csv_text, csv_error = read_whole_file(csv_path)
  if not csv_text then
    show_error(csv_error)
    return EffectViews_Generate
  end

  local songs, parse_error = parse_song_rows(csv_text)
  if not songs then
    show_error(parse_error)
    return EffectViews_Generate
  end

  local run_id = tostring(os.time())
    .. "_"
    .. tostring(template_view)
    .. "_"
    .. tostring(start_view)
  local template_name = "__ev_auto_template_" .. run_id
  local generated_name = "__ev_auto_generated_" .. run_id
  local template_path = join(base_dir, template_name .. ".xml")
  local generated_path = join(base_dir, generated_name .. ".xml")

  if not remove_owned_file(template_path) or not remove_owned_file(generated_path) then
    show_error("Cannot clear a stale temporary file for this run")
    return EffectViews_Generate
  end

  cmd(build_export_command(template_view, template_name, base_dir))
  if not wait_for_file(template_path, 40, 0.05) then
    show_error("Template export did not create: " .. template_path)
    remove_owned_file(template_path)
    remove_owned_file(generated_path)
    return EffectViews_Generate
  end

  local template_xml, template_error = read_whole_file(template_path)
  if not template_xml then
    show_error(template_error)
    remove_owned_file(template_path)
    remove_owned_file(generated_path)
    return EffectViews_Generate
  end

  local generated = {}
  for index, song in ipairs(songs) do
    local view_number = start_view + index - 1
    local effect_number = start_effect + (index - 1) * effect_step
    local xml, transform_error = transform_view_xml(
      template_xml,
      view_number,
      song.label,
      effect_number,
      VIEW_COLOR
    )
    if not xml then
      show_error(transform_error)
      remove_owned_file(template_path)
      remove_owned_file(generated_path)
      return EffectViews_Generate
    end
    generated[index] = {
      view = view_number,
      effect = effect_number,
      label = song.label,
      xml = xml,
    }
  end

  local occupied_count = 0
  for _, item in ipairs(generated) do
    if hnd("View " .. tostring(item.view)) then
      occupied_count = occupied_count + 1
    end
  end

  if occupied_count > 0 then
    local last_view = start_view + #generated - 1
    local confirmed = ask(
      "Overwrite Views?",
      string.format(
        "View %d thru %d contains %d existing Views.\n"
          .. "They will be deleted and replaced.",
        start_view,
        last_view,
        occupied_count
      )
    )
    if not confirmed then
      remove_owned_file(template_path)
      remove_owned_file(generated_path)
      return EffectViews_Generate
    end
  end

  for index, item in ipairs(generated) do
    if hnd("View " .. tostring(item.view)) then
      cmd(string.format("Delete View %d /nc", item.view))
      sleep(0.02)
    end

    local wrote, write_error = write_whole_file(generated_path, item.xml)
    if not wrote then
      show_error(write_error)
      remove_owned_file(template_path)
      remove_owned_file(generated_path)
      return EffectViews_Generate
    end

    cmd(build_import_command(generated_name, item.view, base_dir))
    if not wait_for_view(item.view, 20, 0.05) then
      show_error(string.format(
        "Import failed for View %d after %d completed Views",
        item.view,
        index - 1
      ))
      remove_owned_file(template_path)
      remove_owned_file(generated_path)
      return EffectViews_Generate
    end

    cmd(string.format('Label View %d "%s"', item.view, item.label))
    cmd(string.format("Appearance View %d /color=%s", item.view, VIEW_COLOR))
    echo(string.format(
      "EV-AUTO: View %d -> %s, Effect %d, scroll_offset %d",
      item.view,
      item.label,
      item.effect,
      item.effect - 1
    ))
  end

  remove_owned_file(template_path)
  remove_owned_file(generated_path)
  msgbx(
    "Effect Views Auto",
    string.format(
      "Generated %d Views.\nView %d thru %d.",
      #generated,
      start_view,
      start_view + #generated - 1
    )
  )
  return EffectViews_Generate
end

return EffectViews_Generate
