from pathlib import Path
from xml.etree import ElementTree

from lupa import LuaRuntime


ROOT = Path(__file__).resolve().parents[1]
PLUGIN = ROOT / "Plugin" / "EffectViews_Generate.lua"
PLUGIN_XML = ROOT / "Plugin" / "EffectViews_Generate.xml"
FIXTURE = ROOT / "tests" / "fixtures" / "effect_view_template_minimal.xml"


def load_exports():
    assert PLUGIN.exists(), "EffectViews_Generate.lua is not implemented"
    lua = LuaRuntime(unpack_returned_tuples=True)
    lua.execute(
        """
        __EV_AUTO_TEST = true
        gma = {
          cmd = function() end,
          echo = function() end,
          sleep = function() end,
          textinput = function() return nil end,
          gui = {
            msgbox = function() end,
            confirm = function() return false end
          },
          show = {
            getvar = function() return nil end,
            getobj = {
              handle = function() return nil end,
              name = function() return nil end
            }
          }
        }
        """
    )
    return lua.execute(PLUGIN.read_text(encoding="utf-8"))


def test_transform_view_xml_preserves_non_effect_widget():
    exports = load_exports()
    source = FIXTURE.read_text(encoding="utf-8")

    result, error = exports["transform_view_xml"](
        source, 101, "S1-Opening", 2581, "8000FF"
    )

    assert error is None
    assert 'View index="100" name="S1-Opening"' in result
    assert 'Appearance Color="8000FF"' in result
    assert (
        'type="454e4749" display_nr="3" has_scrollfocus="true" '
        'scroll_offset="2580" scroll_index="2658"'
    ) in result
    assert (
        'type="56494557" display_nr="3" '
        'scroll_offset="99" scroll_index="105"'
    ) in result


def test_transform_view_xml_advances_one_effect_step():
    exports = load_exports()
    source = FIXTURE.read_text(encoding="utf-8")

    result, error = exports["transform_view_xml"](
        source, 102, "S2-Second", 2621, "8000FF"
    )

    assert error is None
    assert 'View index="101" name="S2-Second"' in result
    assert 'scroll_offset="2620" scroll_index="2698"' in result


def test_transform_updates_each_scrollable_effect_widget_with_its_own_delta():
    exports = load_exports()
    source = FIXTURE.read_text(encoding="utf-8").replace(
        "  </View>",
        '    <Widget index="4" type="454e4749" '
        'scroll_offset="100" scroll_index="104" />\n'
        "  </View>",
    )

    result, error = exports["transform_view_xml"](
        source, 103, "S3-Third", 201, "8000FF"
    )

    assert error is None
    assert 'scroll_offset="200" scroll_index="278"' in result
    assert 'scroll_offset="200" scroll_index="204"' in result


def test_transform_rejects_template_without_scrollable_effect_widget():
    exports = load_exports()

    result, error = exports["transform_view_xml"](
        '<MA><View index="0" name="X"><Appearance Color="000000" /></View></MA>',
        1,
        "S1-X",
        1,
        "8000FF",
    )

    assert result is None
    assert "scrollable Effect Pool Widget" in error


def test_parse_song_rows_groups_by_artist_then_index():
    exports = load_exports()

    rows, error = exports["parse_song_rows"](
        "Artist A,2,Second,120,FF0000\n"
        "Artist B,1,Other,121,00FF00\n"
        "Artist A,1,First,122,0000FF\n"
    )

    assert error is None
    assert [rows[index]["label"] for index in range(1, 4)] == [
        "S1-First",
        "S2-Second",
        "S1-Other",
    ]


def test_parse_song_rows_formats_decimal_index_and_sanitizes_label():
    exports = load_exports()

    rows, error = exports["parse_song_rows"](
        "Artist,2.5,A&B/Test?,120,FF0000\n"
    )

    assert error is None
    assert rows[1]["label"] == "S2.5-AandB-Test-"


def test_parse_song_rows_rejects_empty_csv():
    exports = load_exports()

    rows, error = exports["parse_song_rows"](
        "artist_name,song_index,song_name,bpm,appearance\n"
    )

    assert rows is None
    assert error == "CSV parsed to zero songs"


def test_commands_use_explicit_path():
    exports = load_exports()
    base = (
        "C:/ProgramData/MA Lighting Technologies/grandma/"
        "gma2_V_3.9.60/importexport"
    )

    assert exports["build_export_command"](101, "template", base) == (
        'Export View 101 "template" /path="' + base + '" /nc'
    )
    assert exports["build_import_command"]("generated", 102, base) == (
        'Import "generated" At View 102 /path="' + base + '" /nc'
    )


def test_source_has_no_relative_ui_navigation():
    assert PLUGIN.exists(), "EffectViews_Generate.lua is not implemented"
    source = PLUGIN.read_text(encoding="utf-8")

    assert "SelectDrive" not in source
    assert 'cmd("Down")' not in source
    assert "ViewButton" not in source


def test_plugin_metadata_points_to_generator():
    assert PLUGIN_XML.exists(), "EffectViews_Generate.xml is not implemented"
    tree = ElementTree.parse(PLUGIN_XML)
    plugin = next(node for node in tree.iter() if node.tag.endswith("Plugin"))

    assert plugin.attrib["name"] == "Effect Views Auto v1.0"
    assert plugin.attrib["luafile"] == "EffectViews_Generate.lua"


def test_runtime_contains_preflight_and_import_verification():
    source = PLUGIN.read_text(encoding="utf-8")

    assert "Runtime workflow is not implemented yet" not in source
    assert "wait_for_file" in source
    assert "occupied_count" in source
    assert 'Delete View %d /nc' in source
    assert "Import failed for View" in source
    assert "remove_owned_file" in source
    assert "write_whole_file" in source
    assert "wait_for_view" in source


def test_runtime_validates_before_target_view_deletion():
    source = PLUGIN.read_text(encoding="utf-8")

    generation_position = source.index("local generated = {}")
    confirmation_position = source.index("local occupied_count = 0")
    deletion_position = source.index('Delete View %d /nc')
    assert generation_position < confirmation_position < deletion_position
