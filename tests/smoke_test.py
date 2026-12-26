#!/usr/bin/env python3
"""Runs SilkRoad outside the game, against the mock client in wow_mock.lua.

    pip install lupa
    python tests/smoke_test.py --api <path to BlizzardInterfaceResources/Resources>

The addon is compiled with real Lua 5.1 (the game's Lua version), loaded in
TOC order, and driven through tests/scenario.lua.

--api (or the WOW_API_RESOURCES environment variable) points at the Resources
folder of https://github.com/Ketho/BlizzardInterfaceResources, branch
"forever". With it, every widget method, frame template and game global the
addon touches is checked against the real Forever client API. Without it the
mock is permissive and only the addon's own logic is exercised.
"""
import argparse
import locale as c_locale
import os
import pathlib
import re
import sys

from lupa import lua51
from lupa.lua51 import LuaError

ROOT = pathlib.Path(__file__).resolve().parent.parent
ADDON_NAME = "SilkRoad"
ADDON_DIR = ROOT / ADDON_NAME
TESTS_DIR = ROOT / "tests"

# Checked by hand in the Forever UI source (github.com/Gethe/wow-ui-source,
# branch "forever") but absent from the generated API lists.
VERIFIED_BY_SOURCE = {
    "Settings.RegisterCanvasLayoutCategory",
    "Settings.RegisterAddOnCategory",
    "Settings.OpenToCategory",
    "ScrollBoxConstants",
    "UISpecialFrames",
    "SlashCmdList",
    "SOUNDKIT",
    "StaticPopupDialogs",
    "Enum",  # generated enum tables (LuaEnum.lua)
    "TooltipDataProcessor.AddTooltipPostCall",  # Blizzard_SharedXMLGame/Tooltip/TooltipDataHandler.lua  # Blizzard_StaticPopup/StaticPopup.lua
    "time",
    "UiMapPoint.CreateFromCoordinates",  # Blizzard_ObjectAPI/Mainline/UiMapPoint.lua
    "Minimap",  # nested <Minimap name="Minimap"> in Blizzard_Minimap/Mainline/Minimap.xml
    # Client constants (not in the generated lists) read by the vendored LibAHTab.
    "WOW_PROJECT_ID",
    "WOW_PROJECT_MAINLINE",
    "WOW_PROJECT_CAMELOT",
}
# Numbered names the client creates: a tooltip's line font strings
# ($parentTextLeftN / $parentTextRightN of SharedTooltipTemplate, more added
# as lines are), e.g. GameTooltipTextRight1.
VERIFIED_PATTERN = re.compile(r"GameTooltipText(Left|Right)\d+")

GUARD = """
local M = MOCK
setmetatable(_G, {
    __index = function(_, key)
        if M.allowedNilGlobals[key] then return nil end
        if M.knownAPI and M.knownAPI[key] then
            error("game API used but not mocked: " .. tostring(key), 2)
        end
        error("unknown global read: " .. tostring(key), 2)
    end,
    __newindex = function(t, key, value)
        if not M.allowedNewGlobals[key] then
            error("unexpected global write: " .. tostring(key), 2)
        end
        rawset(t, key, value)
    end,
})
"""

RUN_CHUNK = """
return function(source, chunkName, ...)
    local chunk, err = loadstring(source, chunkName)
    if not chunk then error(err, 0) end
    return chunk(...)
end
"""


def read_toc():
    fields, files = {}, []
    for line in (ADDON_DIR / f"{ADDON_NAME}.toc").read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if line.startswith("## "):
            key, _, value = line[3:].partition(":")
            fields[key.strip()] = value.strip()
        elif line and not line.startswith("#"):
            files.append(line.replace("\\", "/"))
    return fields, files


def quoted_strings(path):
    return set(re.findall(r'"([^"\n]+)"', path.read_text(encoding="utf-8")))


def load_api(resources):
    widget_methods = quoted_strings(resources / "WidgetAPI.lua")
    api = set()
    for name in ("GlobalAPI.lua", "FrameXML.lua", "Frames.lua", "Mixins.lua"):
        api |= quoted_strings(resources / name)
    strings_file = (resources / "GlobalStrings" / "enUS.lua").read_text(encoding="utf-8")
    api |= set(re.findall(r"^([A-Za-z_][A-Za-z0-9_]*)\s*=", strings_file, re.M))
    templates = dict(re.findall(
        r'\["([^"]+)"\]\s*=\s*\{type\s*=\s*"([^"]+)"',
        (resources / "Templates.lua").read_text(encoding="utf-8"),
    ))
    atlas_file = (resources / "AtlasInfo.lua").read_text(encoding="utf-8")
    atlases = set(re.findall(r'\["([^"]+)"\]\s*=\s*\{\d', atlas_file))
    return widget_methods, api, (templates, atlases)


def find_unverified_mocks(lua, api):
    """Names the mock defines that don't exist in the real client API."""
    lua_type = lua.eval("type")
    known = api | VERIFIED_BY_SOURCE
    g = lua.globals()
    problems = []
    for name in g.MOCK.defined.values():
        if name in known or VERIFIED_PATTERN.fullmatch(name):
            continue
        value = g[name]
        if lua_type(value) == "table":
            members = [f"{name}.{key}" for key in value.keys() if lua_type(value[key]) == "function"]
            problems += [member for member in members if member not in known]
            if not members:
                problems.append(name)
        else:
            problems.append(name)
    return problems


def mock_method_names(lua):
    return [key for key in lua.globals().MOCK.Widget.keys() if not key.startswith("__")]


LOCALE_SCENARIO = """
-- A Spanish client: SilkRoad's text in Spanish, game names from the game.
local M, SR = MOCK, SilkRoad
assert(SR.locale == "esES", "client locale")
M.professions[1][1] = "Sastrería" -- the game names learned professions in the client's language
M.FireEvent("ADDON_LOADED", "SilkRoad")
M.FireEvent("PLAYER_LOGIN")
assert(SR.L["Recipes"] == "Recetas", "translated text key")
assert(SR.L.RECIPES_DESC:find("Todas las recetas", 1, true), "translated symbolic key")
assert(SR.L["Some text nobody translated"] == "Some text nobody translated", "untranslated text falls back to English")
for _, page in ipairs(SR.UI:GetPages()) do
    SR.UI:OpenPage(page.id)
end
assert(SilkRoadMainFrame.PageTitle:GetText() == "Ajustes", "page titles translated")
local bolt = SR.Recipes:GetRecipe(2963)
assert(bolt.name == "Paño de lino", "recipe names come from the game in the client's language")
assert(SR.Util.GetItemDisplay(2589).name == "Tela de lino", "item names come from the game when cached")
assert(SR.Util.GetItemDisplay(2996).name == "Bolt of Linen Cloth", "English data name until the client has the item")
local names = {}
for _, profession in ipairs(SR.Recipes:GetProfessions()) do
    names[profession.id] = profession.name
end
assert(names[197] == "Sastrería", "learned profession names in the client's language")
assert(names[171] == "Alquimia", "unlearned profession names from the game too")
assert(SR.L.TRANSLATION_NOTICE:find("|cffffd100" .. SR.L["About"] .. "|r", 1, true), "the notice names the About page")
-- Gold and loot are read from the client's own messages.
M.UseSpanishMessages()
M.FireEvent("PLAYER_ENTERING_WORLD", true, false)
SR.FarmSession:Start()
M.lootFrom = "Creature-0-5251-0-12-1-0"
M.loot = { { 2589, 3 } }
M.FireEvent("LOOT_READY")
M.FireEvent("CHAT_MSG_LOOT", "Recibes botín: |cffffffff|Hitem:2589::::::::60:::::|h[Tela de lino]|h|r x3")
M.FireEvent("CHAT_MSG_LOOT", "Otro recibe el botín: |cffffffff|Hitem:2589::::::::60:::::|h[Tela de lino]|h|rx5.")
M.money = M.money + 320
M.FireEvent("PLAYER_MONEY")
M.FireEvent("CHAT_MSG_MONEY", "Despojas 3 Plata, 20 Cobre")
M.RunTimers()
local result = SR.FarmSession:Evaluate()
assert(result.itemCount == 3, "Spanish loot messages are read, other players' ignored")
assert(result.gold == 320, "Spanish money messages are read")
SR.FarmWindow:Show()
assert(SilkRoadFarmFrame.StartButton:GetText() == "Pausar", "the farming window is translated")
assert(SilkRoadAdviceFrame.Text:GetText() == SR.L.TRANSLATION_NOTICE, "the notice of untested languages")
return 13
"""


# Every other translation: it's in the TOC, loads on its client and every page opens with it.
OTHER_LOCALE_SCENARIO = """
local M, SR = MOCK, SilkRoad
M.FireEvent("ADDON_LOADED", "SilkRoad")
M.FireEvent("PLAYER_LOGIN")
for _, page in ipairs(SR.UI:GetPages()) do
    SR.UI:OpenPage(page.id)
end
-- The login notice: only tested in English. The Auctionator one waits for it to close.
M.FireEvent("PLAYER_ENTERING_WORLD", true, false)
M.RunTimers()
local advice = SilkRoadAdviceFrame
assert(advice:IsShown() and advice.Text:GetText() == SR.L.TRANSLATION_NOTICE, "the translation notice is shown")
assert(not SR.L.TRANSLATION_NOTICE:find("only been tested in English", 1, true), "in the client's language")
assert(SR.L.TRANSLATION_NOTICE:find("|cffffd100" .. SR.L["About"] .. "|r", 1, true), "with the About page's name")
M.Click(advice.Okay)
M.RunTimers()
assert(advice:IsShown() and advice.Text:GetText() == SR.L.SCANNER_ALPHA_NOTICE, "then the Auctionator one")
M.Click(advice.Okay)
SR.TranslationNotice:Show()
M.Click(advice.DontShow)
M.Click(advice.Okay)
assert(SR.TranslationNotice:Show() == nil and not advice:IsShown(), "turned off for the account")
SR.FarmWindow:Show()
local translated = 0
for key, text in pairs(SR.L) do
    assert(type(text) == "string" and text ~= "", "empty translation: " .. tostring(key))
    translated = translated + 1
end
return translated
"""


# The languages of the game, and the global strings gear is read with.
GAME_LOCALES = ("enUS", "deDE", "esES", "esMX", "frFR", "koKR", "ptBR", "ruRU", "zhCN", "zhTW")
GEAR_STRING = re.compile(r"^((?:ITEM_MOD_\w+|RESISTANCE0_NAME|ITEM_CLASSES_ALLOWED|ITEM_SUFFIX_TEMPLATE"
                         r"|ITEM_SPELL_TRIGGER_ONEQUIP|LIST_DELIMITER|PLAYER_LIST_DELIMITER) = \".*\";)", re.M)


def gear_strings(resources, locale):
    """Blizzard's own strings about gear in one language: { name: text }."""
    source = (resources / "GlobalStrings" / f"{locale}.lua").read_text(encoding="utf-8")
    lines = GEAR_STRING.findall(source)
    strings = lua51.LuaRuntime().execute("local strings = {}\nsetfenv(1, strings)\n" + "\n".join(lines) + "\nreturn strings")
    return dict(strings.items())


def load_runtime(locale, api, strings=None):
    """A fresh Lua 5.1 runtime with the mock client (in `locale`, with those global strings) and the addon loaded."""
    lua = lua51.LuaRuntime(unpack_returned_tuples=True)
    lua.execute((TESTS_DIR / "wow_mock.lua").read_text(encoding="utf-8"))
    mock = lua.globals().MOCK
    mock.locale = locale
    for name, text in (strings or {}).items():
        lua.globals()[name] = text
    toc_fields, toc_files = read_toc()
    mock.tocFields = lua.table_from(toc_fields)
    if api:
        widget_methods, known, templates = api
        mock.widgetMethods = lua.table_from({name: True for name in widget_methods})
        mock.knownAPI = lua.table_from({name: True for name in known})
        templates, atlases = templates
        mock.templates = lua.table_from(templates)
        mock.knownAtlases = lua.table_from({name: True for name in atlases})
    lua.execute(GUARD)
    run_chunk = lua.execute(RUN_CHUNK)
    namespace = lua.table()
    for relative in toc_files:
        source = (ADDON_DIR / relative).read_text(encoding="utf-8")
        run_chunk(source, f"@{ADDON_NAME}/{relative}", ADDON_NAME, namespace)
    return lua, mock, run_chunk, len(toc_files)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--api", default=os.environ.get("WOW_API_RESOURCES"),
                        help="BlizzardInterfaceResources/Resources folder (forever branch)")
    args = parser.parse_args()

    # Translations: no undefined keys, stale translations or broken placeholders.
    sys.path.insert(0, str(ROOT / "tools"))
    import locales
    if locales.report() != 0:
        print("FAILED: translation problems (see above)")
        return 1

    api = None
    if args.api:
        widget_methods, known, templates = load_api(pathlib.Path(args.api))
        probe = lua51.LuaRuntime(unpack_returned_tuples=True)
        probe.execute((TESTS_DIR / "wow_mock.lua").read_text(encoding="utf-8"))
        fake_methods = [name for name in mock_method_names(probe) if name not in widget_methods]
        fake_globals = find_unverified_mocks(probe, known)
        if fake_methods or fake_globals:
            print("The mock defines names that don't exist in the Forever API:")
            for name in fake_methods + fake_globals:
                print("  -", name)
            return 1
        api = (widget_methods, known, templates)
        print(f"API check on: {len(widget_methods)} widget names, {len(known)} globals, {len(templates[0])} templates, {len(templates[1])} atlases")
    else:
        print("API check off (pass --api to validate names against the Forever client API)")

    # As in the game, Lua's lower() and character classes must only know ASCII; Windows'
    # own code page would change single bytes of UTF-8 letters.
    c_locale.setlocale(c_locale.LC_CTYPE, "C")
    sys.stdout.reconfigure(errors="backslashreplace")
    mock = None
    try:
        lua, mock, run_chunk, file_count = load_runtime("enUS", api)
        print(f"Loaded {file_count} addon files")

        scenario = (TESTS_DIR / "scenario.lua").read_text(encoding="utf-8")
        checks = run_chunk(scenario, "@tests/scenario.lua")

        # Key bindings: run the code each <Binding> in Bindings.xml executes.
        bindings = (ADDON_DIR / "Bindings.xml").read_text(encoding="utf-8")
        for name, body in re.findall(r'<Binding name="([^"]+)"[^>]*>(.*?)</Binding>', bindings, re.S):
            run_chunk(body, f"@Bindings.xml:{name}")
            checks += 1

        # The themes.
        themes = (TESTS_DIR / "themes.lua").read_text(encoding="utf-8")
        for part in ("switch", "saved"):
            lua, mock, run_chunk, _ = load_runtime("enUS", api)
            checks += run_chunk(themes, "@tests/themes.lua", part)

        # The same addon on a Spanish client.
        lua, mock, run_chunk, _ = load_runtime("esES", api)
        checks += run_chunk(LOCALE_SCENARIO, "@locale-scenario")

        # And on a client of each other language.
        for path in sorted((ADDON_DIR / "Locales").glob("*.lua")):
            if path.stem in ("enUS", "esES"):
                continue
            lua, mock, run_chunk, _ = load_runtime(path.stem, api)
            texts = run_chunk(OTHER_LOCALE_SCENARIO, f"@locale-{path.stem}")
            if texts < len(locales.defined_keys(path)):
                print(f"FAILED: {path.stem} translates more texts than its client loads; is it in the TOC?")
                return 1
            checks += 1

        # Gear tooltips, with Blizzard's strings for each language of the game.
        if api:
            gear_text = (TESTS_DIR / "gear_text.lua").read_text(encoding="utf-8")
            for locale in GAME_LOCALES:
                lua, mock, run_chunk, _ = load_runtime(locale, api, gear_strings(pathlib.Path(args.api), locale))
                checks += run_chunk(gear_text, "@tests/gear_text.lua")
    except LuaError as error:
        print("FAILED:", error)
        print("Last output:")
        for line in list(mock.output.values())[-15:] if mock else []:
            print("  ", line)
        return 1

    print(f"PASSED: {checks} checks")
    return 0


if __name__ == "__main__":
    sys.exit(main())
