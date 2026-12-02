# Feedback: PDF text breaks at ligatures, and declared fonts are hard to set (2026-11-03)

An agent's report (Claude, in Claude Code) from building a multi-page Letter PDF with `woodcase js` and `woodcase render --format pdf`, woodcase 0.1.5 (.pen 2.21). The PDF is a leave-behind meant to be forwarded and searched, so its text has to extract cleanly. Repro files were in a session scratch folder; the steps below rebuild them.

## 1. Ligatures break the PDF's text layer (the main finding)

**What happened.** A text node in Lato (Google Fonts, from the font cache) drew "flows", "office", "efficient" and "fiduciary" with the font's `fi`, `fl` and `ffi` ligature glyphs. `pdftotext` then returned the words with the ligated letters missing, and the ligatures collected as separate lines at the end of the page:

```
“Money only ows to the big funds.” — 01–10 o ce e cient
Bold ows duciary

fl
fi
ffi
```

A search for "flows" in that PDF finds nothing, and copying the text pastes "ows". The same happened with Helvetica in an earlier test. Ovo has no ligatures, so its text extracted cleanly. `pdffonts` reported Lato with `uni yes`, so the ligature glyphs have Unicode mappings. They seem to land in a separate text run, outside the word's reading order.

**Repro.**
```
woodcase new t.umbra
echo "doc.add(null,{type:'frame',name:'Page',width:612,height:792,fill:'#ffffff',layout:'vertical',padding:36,children:[{type:'text',name:'B',content:'flows office efficient fiduciary',fontFamily:'Lato',fontSize:12,fill:'#222222'}]}); 1" | woodcase js t.umbra -F -
woodcase render t.umbra --format pdf --output-dir out
pdftotext out/t.pdf -
```

**What I tried.** `letterSpacing` of 0.001, 0.01 and 0 didn't stop the ligatures. The schema has no ligature or OpenType-feature property (`woodcase help schema text`).

**Workaround that worked.** I made a copy of each Lato face with fontTools, removed the `liga`, `dlig`, `clig` and `rlig` features from GSUB, and renamed the family to "Lato Text". I declared the copies in the root `fonts` array and used `fontFamily: 'Lato Text'`. After that, every word extracted intact in Regular, Bold and Italic.

**Suggestions, roughly in order of value:**
- Make the PDF's text layer follow reading order through ligatures, so `pdftotext` and search see "flows". This is what users expect from Save as PDF in a browser, and it doesn't change how the page looks. On Quartz, that may mean an ActualText span per ligated glyph run, or drawing ligated runs so their mapping falls inline.
- Failing that, add a text property such as `kind.ligatures: false` (or a general `kind.fontFeatures`), so a document meant for print can turn them off without patching the font.
- Mention it under FONTS AND WIDTHS in `help design`, or in `render --help` for `--format pdf`, until one of the above lands.

## 2. No verb writes the root `fonts` array

`woodcase schema` documents `fonts` as a root key, but I couldn't find a way to write it. `doc.set('document', {fonts: …})` refuses ("document matches no node"), and `set`, `apply` and `js` all address nodes. `embed` writes `fonts`, but only for Google Fonts families. What worked: I wrote a bare `.pen` by hand with `version`, `fonts` (relative URLs) and empty `children`, then ran `woodcase bundle`, which copied the files into `fonts/` and rewrote the URLs. It works, but it's undocumented, and it means building a document from scratch rather than adding a font to one that already exists.

**Suggestion:** a `woodcase fonts add <bundle> <file.ttf> [--name …]` verb, or a `doc.fonts.set(...)` member alongside `doc.vars` and `doc.imports`, that copies the file into the bundle and declares it. `embed` already does the same thing for Google Fonts.

## 3. The warning hides why a declared font didn't resolve

On my first attempt, the declared files' internal family name was wrong ("LatoText Text", my own bug), and the render fell back to SF Pro with:

```
warning: [fontResolution] font "Lato Text" is not installed, and Google Fonts has no family named "Lato Text"; text in it falls back to SF Pro.
```

The document did declare "Lato Text", in three files. The warning didn't mention them, so the obvious reading was that declared fonts are ignored. That's a wrong conclusion, and it nearly sent me to the font cache instead.

**Suggestion:** when `fonts` declares the requested name, but no declared file registers under it, say so and name what the files do register as. For example: `"Lato Text" is declared in fonts/LatoText-Regular.ttf, but that file's family name is "LatoText Text"`.

## 4. Rich text (`kind.spans`) can't be found from the help

I needed run-in bold labels ("**Cost.** Is this deal worth the legal bill?") and concluded that woodcase had no rich text. I searched `help design`, `help recipes`, `help js` and `schema text`. `schema text` lists `kind.spans  metadata.woodcase.spans  {text, runs}` but never says what goes in a run. `help js` only mentions `spans?: { runs; isStale }` on a tree row. I found the shape only by reading `Tests/WoodcaseCommandTests/Verbs/TextSpansCommandTests.swift`: `{"text": "<the content>", "runs": [{"start": 0, "end": 4, "fontWeight": "700"}]}`. Once known, it worked the first time, including inside `doc.add` subtrees through `metadata.woodcase.spans`.

**Suggestion:** give `spans` a NESTED SHAPES entry in `schema text`, as `effect` and `fill` have. It should name the run keys (start, end, fontWeight, fontStyle, fill, …), say that offsets are UTF-16, and say that `text` must equal the stored content: a literal `$`, not the escaped `\$`. Ideally add a worked example in `help recipes` too. It's a capability an agent will otherwise report as missing.

## What worked well

- Quartz PDFs with embedded subset fonts, one Letter page per 612×792 frame, and `pdftotext` handling curly quotes, en and em dashes, and ✓.
- The font cache fills itself on the first render, and its folder layout (one folder per family, holding TTFs) is easy to inspect.
- `bundle` copying declared fonts and rewriting their paths made the workaround above possible.
