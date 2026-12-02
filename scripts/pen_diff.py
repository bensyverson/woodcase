"""pen_diff — what Pen's save did to a .pen file, node by node, for pen-validate.

Nodes are matched by id wherever they sit, so wrapping a pre-2.26 file's top-level nodes
into a page is reported as one line rather than as every node changing. A dropped node,
property, list item or `descendants` override key is a loss; a changed or added value, a
default Pen no longer writes, a move and a reorder are listed but are not. An empty list or
object is nothing only on a plain node: in a `descendants` override, or on a `ref`, it
replaces what the component has, so dropping it is a loss. The per-save `fileToken` is
ignored.

    pen_diff.py <before.pen> <after.pen>

Prints one line per difference (`-` dropped, `~` changed, `+` added) and a summary line.
Exits 0 when nothing was dropped, 3 when something was. Standard library only.
"""
import json
import sys
from collections import Counter

LOSS = 3
DOCUMENT = "document"
SHOWN = 200
SIDES = ("top", "right", "bottom", "left")

# Values Pen 0.3.22 leaves out of a save because absence means the same: the schema's
# stated defaults, and those the fixtures showed it omitting. Only on an object that
# names its own `type`: the same key in a `descendants` override sets something. A value
# missing here counts as dropped.
ANY_NODE = {"x": [0], "y": [0], "strokeAlignment": ["center"]}
LAYOUT = {"gap": [0], "padding": [[0, 0]], "justifyContent": ["start"], "alignItems": ["start"]}
FRAME = {**LAYOUT, "layout": ["horizontal"], "width": ["fit_content"], "height": ["fit_content"]}
DEFAULTS = {
    "frame": FRAME,
    "variants": FRAME,
    "group": LAYOUT,
    "text": {"fontWeight": ["400", "normal"], "textGrowth": ["auto"]},
    "ellipse": {"startAngle": [0]},
    "rectangle": {}, "line": {}, "polygon": {}, "path": {}, "icon": {}, "note": {},
    "script": {}, "browser": {}, "ref": {},
}


def is_default(holder, path, key, value):
    """Whether leaving `key` out of `holder` (found at `path`) says the same thing."""
    if path.endswith("/strokeWidth") and key in SIDES:
        return value == 0
    kind = holder.get("type")
    if kind not in DEFAULTS or isinstance(value, bool):
        return False
    return value in DEFAULTS[kind].get(key, []) or value in ANY_NODE.get(key, [])


def shown(value):
    text = json.dumps(value)
    return text if len(text) <= SHOWN else text[:SHOWN] + "..."


class Tree:
    """A document's nodes by key (the id, with its occurrence when an id repeats)."""

    def __init__(self, document, wrappers=()):
        self.nodes, self.parents, self.order = {}, {}, {}
        self.seen = Counter()
        self.walk(document.get("children") or [], DOCUMENT, set(wrappers))

    def walk(self, children, parent, wrappers):
        for index, node in enumerate(children):
            identifier = node.get("id") or "%s[%d]" % (parent, index)
            if parent == DOCUMENT and identifier in wrappers:
                self.walk(node.get("children") or [], DOCUMENT, wrappers)
                continue
            self.seen[identifier] += 1
            key = (identifier, self.seen[identifier])
            self.nodes[key] = {k: v for k, v in node.items() if k != "children"}
            name = parent if parent == DOCUMENT else parent[0]
            self.parents[key] = name
            self.order.setdefault(name, []).append(key)
            self.walk(node.get("children") or [], key, wrappers)

    def describe(self, key):
        node = self.nodes[key]
        facts = [str(node.get("type", "no type"))]
        if node.get("name"):
            facts.append('"%s"' % node["name"])
        text = "#%s node (%s)" % (key[0], ", ".join(facts))
        if key[1] > 1:
            text += ", the %s with this id" % {2: "second", 3: "third"}.get(key[1], "%dth" % key[1])
        return text


class Report:
    def __init__(self):
        self.lines, self.dropped = [], Counter()

    def drop(self, kind, line):
        self.dropped[kind] += 1
        self.lines.append("- " + line)

    def removed(self, owner, path, value, overrides=False):
        """A value present before and gone after. `overrides` says it sat on a `ref`."""
        overrides = overrides or path.startswith("/descendants/")
        if (value == {} or value == []) and (path == "/descendants" or not overrides):
            self.lines.append("~ %s%s: empty %s no longer written" % (owner, path, shown(value)))
        elif path == "/descendants" and isinstance(value, dict):
            for key, override in value.items():
                self.override(owner, key, override)
        else:
            self.drop("property", "%s%s (was %s)" % (owner, path, shown(value)))

    def override(self, owner, key, value):
        self.drop("override key", '%soverride "%s" (was %s)' % (owner, key, shown(value)))

    def values(self, owner, path, a, b):
        if isinstance(a, dict) and isinstance(b, dict):
            for key in sorted(set(a) | set(b)):
                inner = "%s/%s" % (path, key)
                if key not in b:
                    if path == "/descendants":
                        self.override(owner, key, a[key])
                    elif is_default(a, path, key, a[key]):
                        self.lines.append("~ %s%s: default %s no longer written" % (owner, inner, shown(a[key])))
                    else:
                        self.removed(owner, inner, a[key], a.get("type") == "ref")
                elif key not in a:
                    self.lines.append("+ %s%s = %s" % (owner, inner, shown(b[key])))
                else:
                    self.values(owner, inner, a[key], b[key])
        elif isinstance(a, list) and isinstance(b, list):
            for index in range(max(len(a), len(b))):
                inner = "%s/%d" % (path, index)
                if index >= len(b):
                    self.removed(owner, inner, a[index])
                elif index >= len(a):
                    self.lines.append("+ %s%s = %s" % (owner, inner, shown(b[index])))
                else:
                    self.values(owner, inner, a[index], b[index])
        elif a != b or isinstance(a, bool) != isinstance(b, bool):
            self.lines.append("~ %s%s: %s -> %s" % (owner, path, shown(a), shown(b)))

    def summary(self):
        if self.dropped:
            counts = ", ".join(
                "%d %s" % (n, kind if n == 1 else {"property": "properties"}.get(kind, kind + "s"))
                for kind, n in sorted(self.dropped.items()))
            return "Pen's save is not lossless: it dropped %s" % counts
        if self.lines:
            return "nothing dropped"
        return "(byte-for-byte identical besides fileToken)"


def wrapper_pages(before, after):
    """The pages a pre-2.26 file's top-level nodes were put in, or none."""
    was = before.get("children") or []
    now = after.get("children") or []
    if any(node.get("type") == "page" for node in was):
        return []
    return [node for node in now if node.get("type") == "page"]


def compare(before, after):
    report = Report()
    pages = wrapper_pages(before, after)
    old, new = Tree(before), Tree(after, [page.get("id") for page in pages])
    top = ("children", "fileToken")
    report.values("", "", {k: v for k, v in before.items() if k not in top},
                  {k: v for k, v in after.items() if k not in top})
    if pages and before.get("children"):
        report.lines.append("~ top-level nodes moved into page %s" % ", ".join(
            "#%s" % page.get("id") for page in pages))
    for key in old.nodes:
        if key not in new.nodes:
            report.drop("node", old.describe(key))
            continue
        owner = "#%s " % key[0]
        report.values(owner, "", old.nodes[key], new.nodes[key])
        if old.parents[key] != new.parents[key]:
            report.lines.append("~ %smoved from #%s to #%s" % (owner, old.parents[key], new.parents[key]))
    report.lines += ["+ " + new.describe(key) for key in new.nodes if key not in old.nodes]
    for parent, keys in old.order.items():
        kept = set(keys) & set(new.order.get(parent, []))
        if [k for k in keys if k in kept] != [k for k in new.order.get(parent, []) if k in kept]:
            report.lines.append("~ %s children reordered" % (parent if parent == DOCUMENT else "#" + parent))
    return report


def main(argv):
    documents = []
    for path in argv[1:3]:
        with open(path) as f:
            documents.append(json.load(f))
    report = compare(*documents)
    for line in report.lines:
        print("  " + line)
    print("  " + report.summary())
    return LOSS if report.dropped else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
