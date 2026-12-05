"""pen_roundtrip_kinds — sorts every difference a `pen-roundtrip` run found into a kind.

    pen_roundtrip_kinds.py <out-dir> [--unexplained]

Reads each `<label>/woodcase.diff` (what Woodcase's save changed) and `<label>/pen.diff`
(what Pen's save of Woodcase's output changed) under `<out-dir>`, and prints, per side, how
many lines of each kind there were and in how many files. A line no rule explains is counted
as `unexplained`; `--unexplained` prints each one with its file. The kinds, and why each is
expected, are the record's (project/2026-12-05-pen-2.0-real-file-pass.md). Exits 1 when a
line is unexplained. Standard library only.
"""
import os
import re
import sys
from collections import Counter, defaultdict

# (kind, pattern) in order; the first match wins. Patterns see one diff line with its
# leading mark and spaces kept as `- `, `~ ` or `+ `.
WOODCASE = [
    ("version stamped 2.26", r'^~ /version: '),
    ("top-level nodes wrapped in a page", r"^~ top-level nodes moved into page"),
    ("malformed pages repaired", r"^[-~+] #(Pg00\d|Lse0\d|Cmp01|Dup01|Nst01|Use01|Ins01)(-2)? "),
    ("connection stored as a path", r'^~ #\S+ /type: "connection" -> "path"$'),
    ("connection stored as a path", r"^- #\S+ /(source|target) \(was \{"),
    ("connection stored as a path", r"^\+ #\S+ /(geometry|width|height|x|y) = "),
    ("connection stored as a path", r"^[+~] #\S+ /metadata(/woodcase/connector)? = .*connector"),
    ("connection stored as a path", r"^\+ #\S+ /metadata/woodcase/connector = "),
    ("connection stored as a path", r"^~ #\S+ /(geometry|metadata/woodcase/connector)"),
    ("prompt or context became a note", r'^~ #\S+ /type: "(prompt|context)" -> "note"$'),
    ("prompt or context became a note", r"^- #\S+ /model \(was "),
    ("prompt or context became a note", r'^- #\S+ /metadata/woodcase \(was \{"(state|requestedBy)"'),
    ("note tint became native color", r"^- #\S+ /metadata(/woodcase)?/tint \(was "),
    ("note tint became native color", r'^- #\S+ /metadata \(was \{"type": "woodcase", "woodcase": \{"tint"'),
    ("note tint became native color", r"^\+ #\S+ /color = "),
    ("old-style Woodcase metadata moved under metadata.woodcase",
     r"^- #\S+ /metadata/(_props|_role|_states|_action|_scroll|author|state|leaf|stage|copiedFrom) \(was "),
    ("old-style Woodcase metadata moved under metadata.woodcase", r'^~ #\S+ /metadata/type: "postit" -> "woodcase"'),
    ("old-style Woodcase metadata moved under metadata.woodcase", r"^\+ #\S+ /metadata/woodcase = "),
    ("Woodcase dash became native strokeDash", r"^- #\S+ /metadata(/woodcase)?(/strokeDash)? \(was .*strokeDash"),
    ("Woodcase dash became native strokeDash", r"^- #\S+ /metadata/woodcase/strokeDash \(was "),
    ("Woodcase dash became native strokeDash", r"^\+ #\S+ /strokeDash = "),
    ("node blend mode kept in metadata.woodcase", r"^- #\S+ /blendMode \(was "),
    ("node blend mode kept in metadata.woodcase", r'^\+ #\S+ /metadata = .*"blendMode"'),
    ("layoutIncludeStroke dropped (2.26)", r"^- #\S+ /layoutIncludeStroke \(was "),
    ("shadow migrated (2.19)", r"^- #\S+ /effect(/\d+)?/spread \(was "),
    ("shadow migrated (2.19)", r'^\+ #\S+ /metadata = .*"shadowSpread"'),
    ("shadow migrated (2.19)", r'^~ #\S+ /effect(/\d+)?/shadowType: "inner" -> "outer"'),
    ("image mode renamed (2.20)", r'^~ #\S+ /(descendants/\S+/)?(fill|stroke)(/\d+)?/mode: "(fill|fit)" -> "(cover|contain)"'),
    ("browser address completed (2.24)", r'^~ #\S+ /url: "'),
    ("text decoration kept in step", r"^\+ #\S+ /(underline|strikethrough) = "),
    ("text decoration kept in step", r"^~ #\S+ /metadata/woodcase/textDecoration/"),
    ("text decoration kept in step", r'^\+ #\S+ /metadata = .*"textDecoration"'),
]

DEFAULT_VALUES = (
    r"\(was (0|\"\"|false|\"left\"|\"butt\"|\"normal\"|400|true|\{\"x\": 0, \"y\": 0\}|\"fit_content\")\)$"
)
PEN = [
    ("Pen strips what Woodcase keeps", r"^- #\S+ /metadata \(was "),
    ("Pen strips what Woodcase keeps", r"^- #\S+ /(underline|strikethrough) \(was true\)$"),
    ("Pen strips what Woodcase keeps", r"^- (#\S+ )?/(rootFuture|futureKey) \(was "),
    ("default left out", r"^~ .*: (default|empty) .* no longer written$"),
    ("default left out", r"^- (#\S+ )?/(cornerRadius|textAlign|strokeLinecap|strikethrough|content|enabled|scrollX"
                         r"|padding|blur|fonts/\d+/(style|weight)|effect/(blur|offset)|width|height) " + DEFAULT_VALUES),
    ("default written out", r"^\+ #\S+ /(x|y|width|height|fontSize|startAngle) = 0$|^\+ #\S+ /fontSize = 14$"),
    ("default written out", r'^\+ #\S+ /(fontFamily = "Inter"|fontWeight = "normal")$'),
    ("default written out", r'^\+ #\S+ /(descendants/\S+/)?(fill|stroke|effect)(/\d+)?/(enabled = true|shadowType = "outer"'
                            r'|rotation = 0|size = \{("width": 1, )?"height": 1\})$'),
    ("default written out", r'^\+ #\S+ /(width|height) = "fit_content\(0\)"$'),
    ("default written out", r'^\+ #\S+ /fill/mode = "cover"$'),
    ("default written out", r"^\+ #\S+ /fill/points = \[\["),
    ("default written out", r'^~ #\S+ /(width|height): "(fit_content|fill_container)" -> "(fit_content|fill_container)\(0\)"$'),
    ("default written out", r"^\+ #\S+ /descendants/\S+ = (0|\"normal\")$"),
    ("same value, another spelling", r"^~ (#\S+ )?/(descendants/\S+/)?(fill|stroke)(/\d+)?/url: \"\./"),
    ("same value, another spelling", r"^~ (#\S+ )?/(fonts/\d+/url|scriptUri|imports/\S+|effect(/\d+)?/url|fill/uniforms/\S+): \"\./"),
    ("same value, another spelling", r"^~ #\S+ /geometry: "),
    ("same value, another spelling", r"^~ #\S+ /rotation: -?\d+ -> -?\d+\.\d{8,}$"),
    ("same value, another spelling", r"^~ #\S+ /(fill|stroke|effect)(/\d+)?: [\[{]"),
    ("same value, another spelling", r"^- #\S+ /padding/[23] \(was "),
    ("same value, another spelling", r"^~ #\S+ /strokeWidth: \{.*\} -> \d+$"),
    ("same value, another spelling", r"^~ #\S+ /descendants/\S+/fill: null -> \[\]$"),
    ("same value, another spelling", r'^~ #\S+ /descendants/\S+/fill/mode: "fill" -> "cover"$'),
    ("unresolvable variable written as black", r'^~ #\S+ /fill: "\$[^"]+" -> "#000000"$'),
    ("no effect where it stands", r"^- #\S+ /(x|y) \(was -?[\d.]+\)$"),
    ("no effect where it stands", r"^- #\S+ /(gap|padding) \(was "),
    ("no effect where it stands", r"^- #\S+ /(strokeWidth|strokeDash) \(was "),
    ("no effect where it stands", r'^- #\S+ /(width|height) \(was ("fit_content\(\d+\)"|"fill_container"|[\d.]+)\)$'),
    ("no effect where it stands", r"^- #\S+ /fill/size/width \(was "),
    ("no effect where it stands", r'^~ #\S+ /(width|height): "(fit_content|fill_container)\(\d+\)" -> "(fit_content|fill_container)"$'),
    ("no effect where it stands", r"^- #\S+ /(descendants/\S+/children/\d+/)?(width|height) \(was [\d.]+\)$"),
    ("override key dropped or re-keyed", r"^- #\S+ override \""),
    ("override key dropped or re-keyed", r"^\+ #\S+ /descendants/\S+ = "),
    ("override key dropped or re-keyed", r"^- #\S+ /descendants/\S+/children \(was \[\]\)$"),
    ("variant normalized", r"^[-~+] #\S+ /(variant|reusable)"),
    ("variant normalized", r'^~ #\S+ /ref: "'),
    ("ref to a plain node inlined", r'^~ #\S+ /type: "ref" -> "frame"$|^- #\S+ /ref \(was "frame1"\)$'),
    ("ref to a plain node inlined", r"^\+ #\S+ /(fill|height|name|width) = .*$"),
    ("mesh point repaired", r"^[-~+] #\S+ /fill/points/"),
]


def classify(rules, line):
    for kind, pattern in rules:
        if re.search(pattern, line):
            return kind
    return "unexplained"


def main():
    root = sys.argv[1]
    show = "--unexplained" in sys.argv
    unexplained = 0
    for side, rules in (("woodcase", WOODCASE), ("pen", PEN)):
        lines, files = Counter(), defaultdict(set)
        for label in sorted(os.listdir(root)):
            path = os.path.join(root, label, side + ".diff")
            if not os.path.exists(path):
                continue
            for raw in open(path):
                line = raw.strip()
                if not line[:2] in ("- ", "~ ", "+ "):
                    continue
                kind = classify(rules, line)
                lines[kind] += 1
                files[kind].add(label)
                if kind == "unexplained":
                    unexplained += 1
                    if show:
                        print("unexplained %s %s: %s" % (side, label, line[:300]))
        print("%s save:" % side)
        for kind, count in lines.most_common():
            print("  %6d lines in %3d files  %s" % (count, len(files[kind]), kind))
    sys.exit(1 if unexplained else 0)


if __name__ == "__main__":
    main()
