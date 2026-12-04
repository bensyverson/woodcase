"""pen_pages — what pen-oracle and pen-settle share about paged documents (format 2.26).

Pen's `Get` visits pages at depth 0 and their boards (a page's children) at depth 1, and
`ctx.bounds` is parent-relative, so a board's rect is page-relative. Pages are not nodes
Woodcase compares, so no layout holds one. This module writes the JavaScript the two
scripts send to `pen interactive`, reads what it prints back, names each board's files
and writes pen-oracle's outputs. `pen-oracle` calls it as:

    pen_pages.py session --work <dir> --scales <n,...> [--settle] [--no-layout]
    pen_pages.py outputs <transcript> --work <dir> --out <dir> --name <name>
                 --scales <n,...> [--no-layout]

Exits 0, or 5 when the transcript lacks what was asked for. Standard library only.
"""
import json
import os
import re
import shutil
import sys
from collections import Counter

# Each answer is printed on one line behind a mark: an export prints output of its own.
BOARDS_MARK = "@boards@"
LAYOUT_MARK = "@layout@"

# Under 0.3.22 `Get` also lists an imported library's boards, with prefixed ids
# (`V:akv05`); they are not this file's, and `Export` cannot find them.
OWN_JS = "if(n.id.includes(':'))return;"

BOARDS_JS = (
    "boards=Get((n,c)=>{if(c.depth===0)return;c.skipChildren();" + OWN_JS +
    "return {id:n.id,name:n.name,page:c.page}});"
    "Print('" + BOARDS_MARK + "'+JSON.stringify({pages:Pages().map(p=>({id:p.id,name:p.name})),"
    "boards:boards}))"
)
LAYOUT_JS = (
    "Print('" + LAYOUT_MARK + "'+JSON.stringify(Get((n,c)=>{if(c.depth===0)return;"
    "let b=c;while(b.depth>1)b=b.parentCtx;"
    "if(b.node.id.includes(':'))return;"
    "return [b.node.id,n.id,{x:c.bounds.x,y:c.bounds.y,width:c.bounds.width,height:c.bounds.height}]})))"
)
# A `variants` node lays its children out as a frame does.
FRAMES_JS = (
    "frames=Get((n,c)=>(n.type==='frame'||n.type==='variants')&&typeof (n.gap??0)==='number'"
    "?{id:n.id,gap:n.gap??0}:undefined)"
)
NUDGE_JS = "for(const f of frames){Update(f.id,{gap:f.gap+1});Update(f.id,{gap:f.gap});}"


def execute(js):
    """One `pen interactive` line running `js`, which must hold no double quote."""
    return 'execute({input: "%s"})' % js


def export(directory, scale):
    """The line exporting every board as PNG into `directory`."""
    return execute("Export(boards.map(b=>b.id),'png','%s',{scale:%s})" % (directory, scale))


def session_lines(work, scales, settle=False, no_layout=False):
    """pen-oracle's whole session, ending in `save()`.

    The layout is read after an export: Pen loads a document's web fonts
    asynchronously, and a `Get` issued first sometimes measures text in a fallback
    face (IBM Plex Sans 14: 19 pt lines, not 18) while the export, which waits for
    the fonts, draws the real layout.
    """
    lines = [execute(BOARDS_JS)]
    if settle:
        lines.append(export(os.path.join(work, "warm"), 1))
        lines.append(execute(FRAMES_JS))
        lines += [execute(NUDGE_JS)] * 3
    lines += [export(os.path.join(work, "scale-%s" % s), s) for s in scales]
    if not no_layout:
        lines.append(execute(LAYOUT_JS))
    return lines + ["save()", "exit()"]


def marked(transcript, mark):
    """Every JSON answer behind `mark`, in order."""
    return [json.loads(line[len(mark):]) for line in transcript.split("\n") if line.startswith(mark)]


def board_layouts(rows):
    """`[board id, node id, rect]` rows as {board id: {node id: rect}}."""
    layouts = {}
    for board, node, rect in rows:
        layouts.setdefault(board, {})[node] = rect
    return layouts


def flat_layout(rows):
    """The rows as one {node id: rect}: ids are unique across a document."""
    return {node: rect for _, node, rect in rows}


def sanitized(name, fallback):
    return re.sub(r"[^A-Za-z0-9_-]+", "-", name or fallback).strip("-") or fallback


def board_stems(name, document):
    """{board id: file stem}.

    A one-page document names its files as it did before pages: `<name>` for a lone
    board, `<name>-<board>` otherwise. With more pages the page is named too. Stems
    that collide (ignoring case, as the file system may) each take their board's id,
    again if a board's own name spells the result.
    """
    pages = {p["id"]: sanitized(p.get("name"), p["id"]) for p in document["pages"]}
    boards = document["boards"]
    stems = {}
    for board in boards:
        parts = [name]
        if len(pages) > 1:
            parts.append(pages[board["page"]])
        if len(pages) > 1 or len(boards) > 1:
            parts.append(sanitized(board.get("name"), board["id"]))
        stems[board["id"]] = "-".join(parts)
    while True:
        counts = Counter(stem.lower() for stem in stems.values())
        if all(n == 1 for n in counts.values()):
            return stems
        stems = {board: "%s-%s" % (stem, board) if counts[stem.lower()] > 1 else stem
                 for board, stem in stems.items()}


def boards_report(document, rows, pngs=None):
    """The shape of `<name>.boards.json`: pages, their boards, each board's layout."""
    layouts = board_layouts(rows)
    pages = []
    for page in document["pages"]:
        boards = []
        for board in document["boards"]:
            if board["page"] != page["id"]:
                continue
            entry = {"id": board["id"], "name": board.get("name")}
            if pngs is not None:
                entry["png"] = pngs[board["id"]]
            entry["layout"] = layouts.get(board["id"], {})
            boards.append(entry)
        pages.append({"id": page["id"], "name": page.get("name"), "boards": boards})
    return {"pages": pages}


def write_json(path, value, **options):
    with open(path, "w") as f:
        json.dump(value, f, **{"indent": 2, **options})
        f.write("\n")


def write_outputs(transcript, work, out, name, scales, no_layout):
    """pen-oracle's layout, boards file and PNGs. Returns the paths written."""
    documents = marked(transcript, BOARDS_MARK)
    if not documents:
        raise ValueError("the transcript lists no boards")
    document = documents[0]
    if not document["boards"]:
        raise ValueError("the document has no boards to export")
    rows = None
    if not no_layout:
        answers = marked(transcript, LAYOUT_MARK)
        if not answers:
            raise ValueError("the transcript holds no layout")
        rows = answers[-1]

    stems = board_stems(name, document)
    copies, pngs = [], {}
    for board in document["boards"]:
        pngs[board["id"]] = []
        for scale in scales:
            source = os.path.join(work, "scale-%s" % scale, board["id"] + ".png")
            if not os.path.isfile(source) or os.path.getsize(source) == 0:
                raise ValueError("expected export '%s' was not written" % source)
            suffix = "@%sx" % scale if len(scales) > 1 else ""
            file = "%s%s.png" % (stems[board["id"]], suffix)
            pngs[board["id"]].append(file)
            copies.append((source, os.path.join(out, file)))

    written = []
    if rows is not None:
        path = os.path.join(out, name + ".layout.json")
        write_json(path, flat_layout(rows))
        written.append(path)
        boards_path = os.path.join(out, name + ".boards.json")
        if len(document["pages"]) > 1:
            write_json(boards_path, boards_report(document, rows, pngs))
            written.append(boards_path)
        elif os.path.exists(boards_path):
            # Left from a run when the document had more pages.
            os.remove(boards_path)
    for source, destination in copies:
        shutil.copyfile(source, destination)
        written.append(destination)
    return written


def main(argv):
    command, rest = argv[1], argv[2:]
    flags, positional = {}, []
    while rest:
        word = rest.pop(0)
        if word in ("--settle", "--no-layout"):
            flags[word] = True
        elif word.startswith("--"):
            flags[word] = rest.pop(0)
        else:
            positional.append(word)
    scales = flags["--scales"].split(",")
    if command == "session":
        print("\n".join(session_lines(
            flags["--work"], scales, "--settle" in flags, "--no-layout" in flags)))
        return 0
    with open(positional[0], errors="replace") as f:
        transcript = f.read()
    try:
        written = write_outputs(transcript, flags["--work"], flags["--out"], flags["--name"],
                                scales, "--no-layout" in flags)
    except ValueError as error:
        print("pen-oracle: %s; transcript follows\n%s" % (error, transcript), file=sys.stderr)
        return 5
    for path in written:
        print("  " + path)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
