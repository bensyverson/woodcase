# Feedback: an installed font can't reach a bundle, and one variable font ignores weight (2026-11-05)

An agent's report (Claude, in Claude Code) from mocking a page in `woodcase` 0.1.5 (.pen 2.21) with Grand, a font installed in `~/Library/Fonts`.

## 1. `bundle --embed` reports an installed font as missing

**What happened.** Text in Grand renders correctly, with no warning, because Core Text finds the installed OTFs. Bundling that document left them out:

```
woodcase bundle setup.pen --embed --as claude
copied  0 files
missing   Grand
```

The bundle has no `fonts/` and no root `fonts` key, so it won't draw Grand on a Mac without it installed. The word "missing" reads as a broken reference, though the same document renders fine, and the output doesn't say what to do next.

**What worked.** I edited a copy's JSON by hand to declare `{"name":"Grand","url":"/Users/ben/Library/Fonts/Grand/Grand-Bold.otf","weight":700}`, plus Medium at 500, then ran the same command. It reported `copied 2 files`, wrote `fonts/Grand-Bold.otf` and `fonts/Grand-Medium.otf`, and rewrote the URLs to `./fonts/…`. Both `set document` and an `apply` line refuse with "document matches no node", which confirms item 2 of [the 2026-11-03 feedback](2026-11-03-pdf-ligatures-and-declared-fonts-feedback.md). I only checked the files and JSON, because Grand can't be uninstalled here to prove the bundle renders without it.

**Suggestions:**
- Have `embed` and `bundle --embed` offer installed non-Apple fonts: copy the file behind each face the document draws and declare it, the way they already do for Google Fonts. A font license may not allow this, so it may belong behind a flag such as `--embed-installed`.
- Failing that, change `missing Grand` to say what is true and what to do, for example: `Grand is installed on this Mac but not declared, so the bundle won't carry it. Declare it with …`.

## 2. Bricolage Grotesque draws the same at every weight

**What happened.** Text nodes in Bricolage Grotesque at `fontWeight` 400 and 800 render at the same visual weight, while Figtree, Gabarito, Rethink Sans and SF Pro look properly bold at 800. No warning is printed. The cached file is `BricolageGrotesque[opsz,wdth,wght].ttf`. That name shows three axes, which may be relevant, but I haven't traced the cause.

**Repro.** Two text nodes with the same content and `fontFamily: "Bricolage Grotesque"`, one at 400 and one at 800, rendered with `woodcase shot`. Compare the two lines. I compared by eye in one render, without a pixel measurement.
