#!/usr/bin/env python3
"""Fetches the crafting order of wow-professions.com's Forever levelling guides
for the Leveling Guide's Static mode.

    python tools/fetch_guides.py            # uses the pages already downloaded
    python tools/fetch_guides.py --refresh  # downloads them again

Output: SilkRoad/Data/Forever/GuideRoutes.lua.

Only facts are kept: for each skill range, which recipe (spell ID) and how many
crafts. None of the site's text goes into the addon. Downloaded pages are
cached in tools/.cache/guides/ (git-ignored).

How a page is read:
  * each "route step" (a skill range) holds lines such as "28x <recipe>";
    several lines in a row are crafted one after another;
  * list or table rows offered as "one of these" are interchangeable: all are
    kept, and the addon picks the cheapest;
  * alternatives ("... instead", the "Alternative recipe" blocks) are left out;
  * where a page has tabs with different paths, the one shown first is taken;
  * the few ranges whose layout can't be read this way are in OVERRIDES.
"""
import argparse
import pathlib
import re
import urllib.request
from html.parser import HTMLParser

ROOT = pathlib.Path(__file__).resolve().parent.parent
CACHE = ROOT / "tools" / ".cache" / "guides"
DATA = ROOT / "SilkRoad" / "Data" / "Forever"
URL = "https://www.wow-professions.com/forever/%s-leveling-guide"

# (page, skill line)
GUIDES = [
    ("alchemy", 171), ("blacksmithing", 164), ("cooking", 185), ("enchanting", 333),
    ("engineering", 202), ("first-aid", 129), ("leatherworking", 165), ("tailoring", 197),
]

# (page, from, to): the steps to use instead of what the page's layout gives,
# as (from, to, ((spell, crafts), ...)).
OVERRIDES = {
    # Tables of patterns to choose from by price; the guide's fallback needs none.
    ("leatherworking", 265, 300): [(265, 300, ((19082, 49),))],
    # Three paths by which plans you have; the first one (Thorium Leggings).
    ("blacksmithing", 270, 300): [(270, 275, ((16649, 11),)), (275, 300, ((16662, 27),))],
}

LINE = re.compile(r"^\s*(\d+)x\s*\[spell=(\d+)\]")
RANGE = re.compile(r"(\d+)\s*-\s*(\d+)")
VOID = {"area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "source", "wbr"}
BLOCKS = {"p", "li", "td", "th", "h2", "h3", "h4", "div", "tr"}


class Step:
    def __init__(self, start=None, end=None):
        self.start, self.end = start, end
        self.lines = []  # (tag, spell, crafts)
        self.one_of = False
        self.closed = False  # what follows is an alternative

    def steps(self):
        """(from, to, ((spell, crafts), ...)) in crafting order."""
        kept = [line for line in self.lines if line[0] == "p"] or self.lines
        if not kept:
            return []
        choice = kept[0][0] != "p" and (self.one_of or kept[0][0] == "td")
        groups = [kept] if choice else [[line] for line in kept]
        return [(self.start, self.end, tuple((spell, crafts) for _, spell, crafts in group)) for group in groups]


class Guide(HTMLParser):
    def __init__(self):
        super().__init__()
        self.stack = []  # (tag, classes)
        self.text = []
        self.step = None
        self.found = []

    def inside(self, name):
        return any(name in classes for _, classes in self.stack)

    def hidden(self):
        return any("tab-content" in classes and "active" not in classes for _, classes in self.stack)

    def finish_step(self):
        if self.step and self.step.start is not None:
            self.found.append(self.step)
        self.step = None

    def flush(self):
        """Reads the text of the block that just ended (or was interrupted)."""
        text, self.text = "".join(self.text).strip(), []
        if not text or self.hidden() or not self.stack:
            return
        tag = next((tag for tag, _ in reversed(self.stack) if tag in BLOCKS), None)
        classes = self.stack[-1][1]
        if tag == "h2":
            self.finish_step()
            title = re.search(r"\((\d+)-(\d+)\)", text)
            if title:  # a section whose recipes aren't in a route step (Cooking 1-50)
                self.step = Step(int(title[1]), int(title[2]))
                self.step.section = True
        elif "route-range" in classes:
            self.finish_step()
            limits = RANGE.search(text)
            if limits:
                self.step = Step(int(limits[1]), int(limits[2]))
        elif not self.step or self.step.closed:
            return
        elif tag == "h4":
            self.step.closed = True
        else:
            line = LINE.match(text)
            if line:
                self.step.lines.append((tag, int(line[2]), int(line[1])))
            elif tag == "p" and "instead" in text.lower():
                self.step.closed = True
            elif tag == "p" and "one of" in text.lower():
                self.step.one_of = True

    def handle_starttag(self, tag, attrs):
        attrs = dict(attrs)
        if tag == "br":
            self.flush()
        elif tag == "a":
            spell = re.search(r"/spell=(\d+)", attrs.get("href") or "")
            if spell:
                self.text.append("[spell=%s]" % spell[1])
        if tag in VOID:
            return
        if tag in BLOCKS:
            self.flush()
        classes = (attrs.get("class") or "").split()
        self.stack.append((tag, classes))

    def handle_endtag(self, tag):
        for index in range(len(self.stack) - 1, -1, -1):
            if self.stack[index][0] == tag:
                if tag in BLOCKS:
                    self.flush()
                leaving_step = "route-step" in self.stack[index][1]
                del self.stack[index:]
                if leaving_step:
                    self.finish_step()
                return

    def handle_data(self, data):
        self.text.append(re.sub(r"\s+", " ", data))


def page(name, refresh):
    path = CACHE / (name + ".html")
    if refresh or not path.exists():
        CACHE.mkdir(parents=True, exist_ok=True)
        request = urllib.request.Request(URL % name, headers={"User-Agent": "SilkRoad-guide-tool"})
        with urllib.request.urlopen(request, timeout=60) as response:
            path.write_bytes(response.read())
    return path.read_text(encoding="utf-8")


def route(name, html):
    guide = Guide()
    guide.feed(html)
    guide.finish_step()
    steps = []
    for found in guide.found:
        override = OVERRIDES.get((name, found.start, found.end))
        steps.extend(override or found.steps())
    steps.sort(key=lambda step: step[0])  # stable: same range keeps the page's order
    return steps


def check(name, steps, recipes):
    """Prints what a person should look at after the pages change."""
    reached = 1
    for start, end, options in steps:
        if start > reached:
            print("  %s: no recipe for %d-%d" % (name, reached, start))
        elif start < reached and end != reached:
            print("  %s: %d-%d overlaps the range before it" % (name, start, end))
        reached = max(reached, end)
        for spell, _ in options:
            if spell not in recipes:
                print("  %s: spell %d (%d-%d) isn't in Recipes.lua" % (name, spell, start, end))
    if reached < 300:
        print("  %s: ends at %d" % (name, reached))


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--refresh", action="store_true", help="download the pages again")
    args = parser.parse_args()
    recipes = {int(spell) for spell in re.findall(r"^\t\t\[(\d+)\] = \{ \d+, \"", (DATA / "Recipes.lua").read_text(encoding="utf-8"), re.M)}

    out = [
        "-- SilkRoad levelling routes for Forever: the crafting order of wow-professions.com's",
        "-- guides (%s), for the Leveling Guide's Static mode." % (URL % "<profession>"),
        "-- GENERATED by tools/fetch_guides.py. Do not edit by hand; regenerate instead.",
        "--   [skillLine] = { page = guide, { from, to, spell, crafts[, spell, crafts...] }, ... }",
        "-- A step with several spells offers a choice between them.",
        "local _, SR = ...",
        'if SR.flavor ~= "forever" then return end',
        "",
        "SR.GuideRoutes = {",
    ]
    for name, skill_line in GUIDES:
        steps = route(name, page(name, args.refresh))
        print("%s: %d steps" % (name, len(steps)))
        check(name, steps, recipes)
        out.append('\t[%d] = {\n\t\tpage = "%s",' % (skill_line, name))
        for start, end, options in steps:
            fields = [start, end] + [value for option in options for value in option]
            out.append("\t\t{ %s }," % ", ".join(str(value) for value in fields))
        out.append("\t},")
    out.append("}")
    (DATA / "GuideRoutes.lua").write_text("\n".join(out) + "\n", encoding="utf-8", newline="\n")


if __name__ == "__main__":
    main()
