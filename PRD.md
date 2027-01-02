# Fanfold: design

**Status:** agreed to start, 2026-12-22; M0 to M5 and M7a are done, and of M7b backgrounds, shapes and panels. The user chose "Fanfold" as the name for now
(2026-12-23). It was checked with light web searches only, not as a trademark.

## 1. What it is

A Mac app that makes things to print, in the spirit of the 8-bit Print Shop: pick a project, pick a design, change the
words, print. Three project types first: **greeting cards, calendars, banners**. Signs come free with them (a sign is a
one-panel project). It opens the old Print Shop 2 projects in `TWPM/` and uses the old clip art.

**Not in scope:** labels, envelopes, CD cases, newsletters, mail merge, photo editing, iPad, Windows `.psf` variants.

## 2. How it feels

- **Start window.** Big project tiles (Card, Calendar, Banner, Sign), recent documents, "Open an old Print Shop
  project". Then format, then a starting layout or blank. Three steps at most, all skippable.
- **Editor.** One window per document: sidebar (Art, Photos, Text, Backgrounds, Borders; searchable, drag to place),
  the canvas, an inspector for the selected object. Standard toolbar, menus, undo, autosave, versions, dark mode.
- **Panels.** Cards show Front / Inside / Back tabs, plus a Fold preview showing the sheet as it will print.
- **Direct editing.** Type in place, double-click a calendar day to write in it, snap to guides, arrow keys nudge. Shift-click or a dragged
  box chooses several; a double click chooses one object of a group. Guides of one's own come from the Arrange menu and go by dragging them off the page.
- **Retro look** (optional, for a whole project): every dot is ribbon ink or bare paper, on screen and on paper. Dots of 1/144, 1/72 or 1/36 inch; a ribbon
  of one color, or yellow, red, blue and black bands printed over each other; shades as 4 by 4 patterns. Words and lines are solid ink, and lighter words
  on something dark are left out of it as paper.

## 3. Project types

| Type | Formats | Particular needs |
|---|---|---|
| Greeting card | half-fold, quarter-fold; tall or wide | imposition: panels rotated and placed so the fold works; duplex or two-pass |
| Calendar | year, month, week, day by the hour; tall or wide | grid from the date, notes and art per day, neighboring days, red Sundays, change month and keep the design, import from Calendar |
| Banner | horizontal or vertical, any length | length follows the text; prints as tiled sheets with overlap and trim marks, or continuous fanfold |
| Sign | tall or wide | none |

**How cards fold** (`Imposition.swift`; a test folds a sheet in steps and reads each panel). Seen from the printed side, the front is always the
sheet's bottom right corner, upright. Quarter-fold, one side: a tall card has the back at its left and the inside above, upside down; a wide one
has the back above, upside down, and the inside at the left, upside down. Half-fold, two sides turned on the short edge: tall, back left and front
right; wide, back above, upside down, and front below. The inside is one page across the fold.

**How banners are tiled** (`Banner.swift`; a test cuts and tapes the drawn sheets and compares them with the banner). The banner is one page, 1 to 20
sheets long, along the paper's long side. Each sheet leaves 1/4 inch blank and repeats the last 1/2 inch of the one before. From the second on, cut at the
marks, which removes the strip with the small print, and tape over the sheet before, at its marks. A banner's headline stretches with its length.

Paper: US Letter first, then Legal, A4 and Tabloid.

Objects: text box, headline (text shaped along a curve or wave, with outline, shadow, gradient), art, photo, shape, line,
border, background, calendar grid. All have position, size, rotation, opacity, shadow and order.

## 4. How it is built

- Swift 6 and SwiftPM, macOS 15 or later (the 2018 MacBook Pro's last), for the Mac it is built on by default. SwiftUI for windows and inspectors; an AppKit view for the
  canvas and AppKit printing, where SwiftUI falls short. No third-party packages.
- **Build:** mac-build-kit. `build.sh` copied by its `sync.sh`, our own `build-config.sh` (ad hoc signing), and a line in
  its `projects.txt`. Warnings are errors.

```
Sources/FanfoldApp/   (app)      windows, canvas, inspectors
Sources/FanfoldKit/   (library)  no UI, so all of it is testable
  Model               document, panels, objects, undo-friendly value types
  Render              draws a panel into a CGContext: the ONLY drawing code (screen, thumbnail, PDF, printer)
  Imposition          panels to sheets: folds, tiles, overlap, trim marks
  CalendarGrid        dates to cells
  LegacyImport        .psf reader, collection reader, clip-art decoder
  ArtLibrary          index and search
  Retro               pages as dots in ribbon colors
  DotMatrix           ESC/P output (to come)
Sources/fanfold-tool/ (CLI)      dump, render to PDF/PNG, index art: for tests and diagnosis
```

- **Document:** a `.fanfold` package: `document.json` (versioned), `media/` (only what the document uses, so it opens on
  a Mac without the art library), `preview.png`.
- **Diagnostics:** `Trace` topics, off by default, to stderr: `FANFOLD_TRACE=document` (or `all`). Add topics as the
  parts arrive (import, art, render, print).

## 5. Old projects and art: what the research found

Checked against the files here with the scripts in `research/`. "Known" was tested; "open" was not solved.

**`.psf` projects (45 files).** Solved for what these files use; `PrintShopFile.swift` reads it, `PrintShopImport.swift` converts it.
- Container: a record is a 56-byte big-endian header (`0000a679 MMMM .... PSD5RDOC`, 0, child count, payload size, pad, data offset or
  ffffffff, data length), the payload, and a directory with 32 bytes per child (name, index, 0200, offset, length, MMMM). Contents are
  little-endian.
- `TMBN`: JPEG preview of the printable area, about 200 pixels wide. `PSD5`: the page; paper and printable area 110 bytes before its end.
  `COMP`: an object, back to front, starting with the name of its kind.
- `VIEW`: width, height and a 2x3 matrix, in twips (1/20 point) from the printable area's corner; outline at 32. `CBKD`: color or texture
  (opacity at 20, scale at 22, a 16-bit bitmap at 50, rows top down).
- Text sizes print at 0.75 of their number, times the object's scale. `FONT`: 282 bytes a font. `Ston`: styles with four-letter tags
  (reversed), then paragraphs with 4 bytes a character; `paln` 0 is centered, absent is left.
- Calendar: `Calb` has the month at 0x1bb, the year at 0x1bd, line width at 0x27, twelve font uses at 0x26b. `CeLL`: a square (0 to 41) with
  RTF text; squares before the 1st and after the last day can have text too, and one can hold a picture.
- Headline (`Head`): font, bold, color, text, and at 40 after the font its shape: 1 straight, 64 arch, 71 wave are the ones used, with their
  measures taken from the October 2008 PDF. The ink fills the frame. The old app's 43 horizontal shapes are the PICT 14102 of
  `HeadlineResource.rsrc`; for the numbers, see below.

**The original app.** Known: its installer payload unpacks completely (1,976 files, 736 MB, into `research/original/app`).

| Source | Contents | State |
|---|---|---|
| `GR04`, `GR08` collections | 6,372 vector pictures with names, categories, keywords | in the art library |
| `PHOTOS2/` | 10,851 JPEGs in category folders; most 400 to 999 px wide | in the art library; good to about 2 to 3 inches in print |
| `PH*` collections | names, categories and keywords of the 10,802 photos, with 200-pixel previews and each photo's path in `PHOTOS2/` | in the art library |
| Borders and lines | `BR*.brc`, `LN*.lnc`: 246 and 151 | in the art library |
| QuickStart designs | `.rmc`: 5,051 whole projects with previews | open, but lack backgrounds, panels and more (see below) |
| Backgrounds, layouts | `.bkc .lyc` | same container; contents not decoded |
| Fonts | 243 `.dfont` files | to check: that macOS 27 still loads them |
| `COLLEXNS2/` | **empty**, on the original art CD too | nothing to recover: the CD and this copy match by file name and size |

**Clip-art drawing format.** Solved; `PrintShopArt.swift` reads it. In projects it starts 14 bytes into the art record, in collections 36.
- Header, 16 bytes: method, 1, width, height, number of commands, size of the block table. The table (packed and unpacked size per block) only
  marks places in one LZSS stream: flag bytes, lowest bit first, 1 for a plain byte; pairs are big-endian, length less 3 in the top `method`
  bits, the rest a place in a ring of 2^(16 - method) bytes that starts being filled 2^method + 2 before its end. Method 0 is not packed.
- Commands: 0c line width in 1/1200 inch on paper, whatever the scale; 0e fill color; 0f line color; 01 line, 08 polygon, 02 rectangle,
  0b path (letters M, L, B, C with counts, then the points); 10 00 end of a block; 12 gradient colors, 13 gradient places as in Adobe
  Illustrator, 11 which gradient. Shape flags: 1 fill, 2 outline, 4 points in 16 bits, 8 in half-bytes, 10 (hex) gradient.
- Points are steps **subtracted** from the point before, across shapes too, or places after an escape (80, or f0 in half-bytes). y goes up.
- Checked against the October 2008 PDF: same shapes, color values and line widths, stroke for stroke. That PDF looks paler because of an old
  monitor profile.

**Truth to test against:** `TWPM Calendar October 2008` and `March 2006` exist as both `.psf` and PDF.

**Import promise:** an old project opens as an editable document with its text, dates and art in place. It is never
written back. Anything not understood is listed in an import report, not dropped silently.

**Collections (`.grc`), solved 2026-12-23.** `CONT` holds `GRHD` (its children are the items), `CTGR`, `NAMS` and `GKWC`. An item, little-endian:
number (4 bytes), form (2; 0 square, 1 wide, 2 tall, 11 photo, 23 cut-out photo), category (2), offset of its name in `NAMS` (4), offset of its
keywords in `GKWC` (4; a length, then zero-terminated words). A drawing starts at byte 36. A photo has its preview's length at 24 and the JPEG
preview at 28; after that, four `ff` bytes and the full photo's path within `PHOTOS2`. `CTGR` is a count, then per category its id twice (2 bytes
each) and its name; ids that are multiples of 100 are groups, and the ones after them belong to them.

**Borders and lines (`.brc`, `.lnc`, and record 02160006 or 02160005 in projects), solved 2026-12-23.** Items as in `.grc` (`BRHD`/`LNHD`, `CTBR`/`CTLN`).
From 28 in a collection and from 6 in a project: four masks (which pieces there are, a second one nearly always the same, which are turned over
on the opposite side, which are stretched and not repeated), the size of each of 11 pieces, 12 bytes, and the pieces, each a drawing as in `.grc`.
- A border's pieces: 0 corner; 1, 2, 3 for the top: beside the corner, in the middle, repeated; 4, 5, 6 the same for the side; 7, 8 take turns
  along the top and 9, 10 along the side. A line's: left end, right end, middle.
- Measured in the two 2006 banner PDFs: the corner is 1/11 of the shorter side, 1/13 for a "mini" border. The repeated pieces are fitted to the
  nearest even number, or odd when two take turns or one is in the middle, and overlap by 0.24 points.

**Ready-made designs (`.rmc`), opened 2026-12-23.** An item (`RMPF`) has its name's offset in `NAMS`, a number, a kind of project and a category, and a
child `PROJ`: a whole `.psf` file, usually with `ZPD5` in place of `PSD5`: size, packed size, and a file in zlib's format that holds the `PSD5`.
`fanfold-tool check-designs` imports them all and compares them with their previews; all 5,805 but one open. Median difference of those
the chooser offers (`ours`): 0.056, mostly fonts that aren't here. Missing: soft edges, glows, shadows of pictures, some textures, the size of labels.

**Pages, panels and shapes, solved 2026-12-24** (`PrintShopShape.swift`, `PrintShopImport.swift`; scripts `research/rmc*.py`).
- `PSD5`: the name of the kind of project at 0xf8, its length before it ("Greeting Card Quarter Fold Tall"); 56 bytes after its end a card's panel size
  in inches (front, then inside), sometimes height first.
- `PANL`: one per panel; a card's are front, back, inside. The two numbers 19 bytes before its end are scales: size times scale is the area objects are
  placed in, from its corner. `VWDT` lists the panel's objects back to front, which is not their order in the file. `CBKD` is the background.
- A fill (`CBKD`, and in shapes and one-color drawings): 0 none (4 bytes); 1 color (10 bytes, color at 4); 2 blend (kind at 4: 3 straight, 1 and 2 round;
  angle at 14, counterclockwise; number of colors at 80, then 14 bytes each: color, middle, place); `GT` texture (length less 12 at 8; 16 or 24 bits).
- `PATH`: steps from 4, two bytes each (0 move, 2 lines and 3 curves with a count, 1 close, 4 end), points in twips, 60 bytes (bounds and unknown), a
  fill, a fill for the line, and its width in points. The outline touches the object's frame. `PathLine`s are the same.
- Photos (`03160001`): the part that shows at 6 (four floats: left, top, width, height), the file's length at 22, and the file (JPEG, TIFF, PNG). With
  length 0, `03160003` has the photo's path on the art CD; all 8,889 of these are there. `03160004` is the outline it is cut out along: steps and
  points as in `PATH`, in pixels of the part that shows, then the size in pixels they were measured on.
  The points count from the bottom, and holes in the outline are open (even-odd).
- Headlines (`Head`), all 9,113 read to their end. After the font, from there: kind at 0 (4 is written downward), bold at 2, shadow at 10 (1 or 2),
  the shape's number at 40, whether it is stretched to its frame at 54, the letters' fill at 64 (0: they don't show). Then the outline: kind (1 none,
  2 a line, 4 and 7 double, others soft or carved), width at 2, color at 4; three more fills 36, 24 and 28 bytes after the one before: the shadow's,
  one unknown, and what is behind the words, which shows if the number right after it isn't 0. The text's length is 26 bytes after that fill.
- Shape numbers: 1 straight; on a line, with the letters turned: 4 and 6 arches, 5 and 7 valleys, 23 and 24 half circles, 25 and 26 ripples; stretched:
  32 to 39, 42, 43, 48, 64, 67, 68, 70, 71, 74, 75; 83 to 98 downward (`headlineShapes`). A few letters on a curve stand in the middle of a longer line.
- `CDOC`: opacity in percent at 23, and as a fraction in its child `ACAT`, which is the one the designs use; 0 hides an object. Clip art: with a 1 at
  byte 5 it is in one color, and the color comes after the drawing. Groups hold `COMP`s placed in them.
- `VIEW/VWDT` has a record per effect; the first byte says whether it is on: `SFTS` shadow, `SFTG` glow, `SFTV` soft edges, `SFEO` photo changes. Not read.
- `Backdrop`: `02160008`, and `02160009` if it can be recolored: clip art, with two more bytes before its data. Four have `02160003`, not read.
- Banners don't say how long they were, but their picture has all of it: many are 2.5 sheets. `SpecialHeadline` is the one a new banner came with.
- The third of an item's numbers in `.rmc` is its kind: 0 sign, 1 certificate, 2 letterhead, 4 month, 7 to 10 half-fold and 11 to 14 quarter-fold cards,
  21 banner, 111 and 112 embossed cards. 1,030 of the 5,805 are of these kinds, which are what the chooser offers (`DesignLibrary.swift`).

**Quotes and verses (`.qvc`), 2026-12-24** (`rmc_quotes.py`): 1,999 `QVTX` in `QVHD`: offset of the title in `NAMS`, of the keywords in `QVKW` (a length, then
zero-terminated words), the text's length, its category, and the text, in Windows letters. `CTQV` lists the categories like `CTGR`. Copied, never in git or the DMG.

## 6. Dot-matrix printing

Realistic, and cheap to start: this macOS still includes Epson 9-pin, Epson 24-pin and Oki 9-pin drivers.

1. **Through macOS.** The adapter must present itself as a USB *printer* (most USB-to-parallel printer cables do; USB-serial
   ones don't). Then the printer is added in System Settings with the built-in driver, and any project prints.
2. **Our own ESC/P output**, for what the driver does badly: crisp 1-bit art, fanfold banners with no gap at the
   perforation, draft mode, ribbon colors. Sent as a raw job to the same queue. Testable without a printer by drawing the
   bytes back into an image.

**The printer:** none to test with; the user's was a Panasonic KX-P, exact model unknown. Printing is tested on the user's laser
and inkjet printers, and dot matrix waits until there is a printer. The family imitates Epson printers: the KX-P1124 (24-pin) an Epson
LQ by default, the KX-P1091 (9-pin) an Epson RX-80, set by DIP switches. So: Epson 24-pin driver for the first, 9-pin
for the second, and the model decides which ESC/P dialect we write.

Risk: Apple has deprecated printer drivers for years, so step 2 also protects against step 1 disappearing.

## 7. Privacy and rights

- `TWPM/` holds a school's and family's documents. It stays out of git, and tests that need it skip when it is absent;
  committed fixtures are made up.
- The old app, its art and its fonts are licensed to the owner of that copy: they stay out of git and out of the DMG. The
  app builds its library from your copy, into Application Support.

## 8. Milestones

Each ends with something to try, and tests that fail without the work.

| | Deliverable | Done when |
|---|---|---|
| M0 | Project, kit, empty document app | `./build.sh --dmg` makes an app that opens, saves, reopens |
| M1 (done) | Editor, text, images, **month calendar**, printing | a new October calendar can be made and printed |
| M2 (done) | **`.psf` import** without vector art | all 45 open; October 2008 matches its PDF in text, dates, layout |
| M3 (done) | Clip-art decoder, art library with search | the pumpkin and harvest corn match the PDF; library searchable |
| M4 (done, not yet on paper) | **Greeting cards**, headline shapes | a quarter-fold card prints and folds correctly |
| M5 (done, not yet on paper) | **Banners**, tiled | a banner tapes together with aligned seams |
| M6 (retro look done) | **Dot matrix**, retro look | the ESC/P bytes draw back to the right image; on paper only if a printer turns up |
| M7a (done) | **Borders and lines** | they match the old previews; dragged, resized and swapped on the page |
| M7b | **QuickStart designs**: backgrounds, panels, named photos, headline shapes; a chooser | most designs look like their previews |
| M7c | Other calendar kinds, layouts | as far as the formats allow |

Calendars come first because 41 of the 45 old projects are calendars, so M1 and M2 check each other.
