# Changelog

Every OCCA version with its new features, improvements and bug fixes. The same list lives in the HRIS back office
(License Manager › OCCA › Versions), where versions are published and tied to licenses.

## Versioning

OCCA uses semantic versioning, `MAJOR.MINOR.PATCH`:

| Change | Example | Contains | Lifetime licenses |
| --- | --- | --- | --- |
| Patch | 1.0.0 → 1.0.1 | Bug fixes | Included |
| Minor | 1.0 → 1.1 | New features and improvements | Included |
| Major | 1.x → 2.0 | A new major version | Paid upgrade (OCCA 1 keeps working) |

- Trial, Professional and Organization licenses get every version while they run.
- A Lifetime license covers one major version and all its updates (License Terms 2.3: "for the current major version
  and its updates"). The back office stores it per license (`updates_major`) and puts it in the signed license token;
  a newer major version asks for the upgrade instead of opening on the Lifetime plan.
- A release marked **critical** in the back office means older versions must update (e.g. a bug that can damage
  projects).
- Each entry below is `New`, `Improved` or `Fixed`, grouped by area.

## How to add a version

1. Bump `MARKETING_VERSION` (and `CURRENT_PROJECT_VERSION`, the build) in Xcode.
2. Add the version at the top of this file.
3. Add the same version in HRIS (License Manager › OCCA › Versions) as a draft, then publish it on release day.

## 1.1.0 — Unreleased

New standards, indoor maps and cutting tools. Mac and iPad.

### Map making

- **New:** Cut areas with a rectangle, ellipse or drawn path anywhere in the shape: cut away a part, split it, or punch a hole in the middle (areas with holes are kept through edits, import and export).
- **New:** Cut lines with a drag box.
- **New:** Corner Tool [C]: round sharp corners selectively on areas (holes included) and lines, as in Affinity Designer. Click an object to select it, drag to select corners (Shift adds, ⌃ removes, ⌥ lasso or polygon), then drag the round handle or type a radius in metres; Rounded or Straight corners.
- **New:** Group (⌘G) and Ungroup (⌥⌘G): selected objects become one group. In the Move Tool a click on any member selects the whole group in one box with scale and rotation handles; double-click edits one object's points. Several selected objects (Shift-click or a selection box) also get one common box to scale and rotate together.
- **New:** Indoor maps: an "Indoor map" option for new projects with the ISInOM 6.7.3 symbol set (OCCA), the 1:700 base scale and indoor course symbols.
- **Improved:** ISOM 2017-2 and ISSprOM 2019-2 symbols reviewed against the specifications; corrected shapes, sizes and patterns (e.g. 115, 203.2, 208/209, 311, 313, 520, 524–529, 532, 709, 713).
- **Improved:** Colours follow IOF Printing and Colour Definitions Rev. 4: new CMYK values (brown, green, olive) and a separate colour order for ISOM and ISSprOM. Existing maps update their colours when opened.

### Fieldwork

- **New:** Sketch notes: draw or mark on the map with a finger, Apple Pencil or the mouse (Draw in the Field panel and in field mode), then save the drawing with a note (category, text, photos). Two fingers still move the map while drawing. Sketches appear on the map in the note's colour, in the note detail (Redraw, Zoom to sketch), in the field report and in .occa / .occafield files.
- **New:** Make map object turns a sketch into line objects or an area, with symbols suggested for the note's category.
- **New:** Show or hide each track and note on the map with its own eye, all tracks or notes with the section eye, or several at once with Select (Mac: also ⌘-click and ⇧-click). Survey coverage counts only the tracks shown.

### Course planning

- **New:** Duplicate for course objects (text, shapes, lines, images, IOF course symbols): the Duplicate button in the object panel, or right-click / touch and hold a row in the Objects list. The copy keeps text, style, rotation and courses, sits 3 mm right and down, in front of the original, and is selected. One undo step.
- **Fixed:** the "All controls" view and master map show only the objects set to all courses; objects for one or some courses (e.g. each course's title) no longer pile up there. They stay in the Objects list and can be edited from any view.
- **New:** the IOF point course symbols (702 map issue point, 710 crossing point, 712 first aid, 713 refreshment, 715 map exchange) can be rotated in the object panel (slider, 5° steps, quick angles): e.g. 710 along the crossing, 715's triangle towards the next control. Same on screen and in every export.
- **Fixed:** 710 crossing point has its IOF length overall, round ends included (ISSprOM 710.1: 4.5 mm; ISOM 710: 3.0 mm); it was one line width too long. The other course symbols were checked against ISOM 2017-2 / ISSprOM 2019-2 and match (702, 707, 708, 709, 711, 712, 713, 715).
- **Fixed:** a control used by several courses keeps its number in the same spot on every course (and in "All controls"): the number placement looks at the legs of all courses, not only the open one.
- **Fixed:** printed control descriptions follow the IOF 2024 sample sheet: ink in DeviceCMYK (black 0/0/0/100 without rich black, purple 35/85/0/0), line weights relative to the box (thin 1/48, thick 1/20 of a box: 0.125 / 0.30 mm at 6 mm), thick lines between the heading rows and below the start, start triangle pointing right, codes in bold.
- **Fixed:** a long event title on the control descriptions wraps onto more lines (the row grows) instead of being cut off with "..."; the organizer line is bold and, like the title, left-aligned. Same on screen.
- **Fixed:** the course heading row of the control descriptions is split 3 | 3 | 2 boxes (course A–C, length D–F, climb G–H) as on the IOF sample sheet, so its thick lines line up with the C|D and F|G column lines; long course names shrink before they are cut off. Same on screen.
- **New:** the symbol menus of the control description editor (columns C–H) have a List / Grid switch. Grid shows only the pictograms; the code and name appear as a tooltip and above the grid when pointing at a symbol (Mac, iPad with a pointer) or touching and holding it (iPad). The choice is remembered.
- **New:** column E of the control descriptions takes a second feature (any column D symbol, under "Second feature" in its menu), as IOF 2024 asks for Between (12.14), Crossing (10.1) and Junction (10.2). The text follows the IOF examples: "Between buildings", "Between boulder and knoll", "Road, fence junction". The second features are offered only with those three symbols; a second feature left over after G or F changed is flagged.
- **New:** text objects on the course map have an alignment (left / center / right; the text block stays where it is) and a line height (1.0–3.0 × the letter height, default 1.25). Same on screen, in PNG / TIFF / JPEG and in the PDF.
- **Fixed:** the control description editor lists the columns in sheet order C, D, E, F, G, H (Which before Feature).
- **Fixed:** the 5.22 Stairway control description pictogram is a staircase rising to the right with a flat tread at both ends, as in the IOF symbol.
- **Improved:** control description pictograms (columns C–H) are the artwork of the IOF Control Descriptions 2024 specification, traced into vector outlines: same shapes and line weights as the official symbols, on screen and in every PDF. Directional symbols (0.1, 12.1–12.7, 12.12) are drawn to match, a little heavier (line 0.06 of a box).
- **Fixed:** column C codes follow IOF 2024: Upper 0.3, Lower 0.4, Middle 0.5 (Middle is three vertical lines with a dot). Existing projects are converted when opened.
- **New:** "Descriptions only PDF…" in the Descriptions tab: just the control descriptions at print size (the page is exactly the description block, with the box size, columns and white border from Print layout), for this course or all courses (one page each).
- **New:** text alignment (left / center / right) for the event title, organizer, classes and course name on the control descriptions, in Print layout. Same on screen and in every PDF.
- **Improved:** PDF text widths use the real Helvetica / Helvetica-Bold character widths, so centred and right-aligned text and line wrapping are exact.
- **Fixed:** control descriptions draw a thick line above the finish row (16.x), as for other special instructions.
- **Improved:** control descriptions on the map get a white border like OCAD (a quarter box, 1.5 mm at 6 mm boxes) around each column, so the frame stands clear of the map; side-by-side columns stand apart with 1 mm of map showing between their white borders.
- **Improved:** the course Preview opens much larger (about the size of the window on Mac, page-sized sheet on iPad).
- **Fixed:** IOF XML 3.0 CourseData export validates against the official IOF.xsd: number of competitors is a `numberOfCompetitors` attribute (was an element the schema rejects), map positions are measured from the top-left corner with y down as the standard defines, and courses with fewer than 2 controls are left out.
- **New:** IOF XML export carries class-to-course assignments (from each course's Classes field), special instructions (taped route with length, mandatory crossing point, out-of-bounds passage) and the taped / funnel finish route.
- **Fixed:** north lines in the PDF are DeviceCMYK (default blue = IOF blue 100/0/0/0) instead of RGB.
- **New:** rectangles and ellipses on the course map: fill None / Transparent / Solid.
- **Fixed:** PDF export is CMYK throughout, per the IOF Printing and Colour Definitions (Rev 4): objects without a symbol, sketch lines, the map area border, caption and credit no longer use RGB (black and grey print with K only). Checked with the IOF Print Test Sheet 2025 (.ocd and .omap): every colour in the exported PDF matches the IOF table.
- **Fixed:** white (and other light) text and shapes vanished on the Course page map: the preview's multiply blending now only applies to the course overprint; layout objects draw in their own colours. IOF course symbols (702–715) always stay IOF purple (no custom colour), like the controls.
- **Improved:** course text objects are edited in a multi-line text box (Return = new line; lines are printed centred under each other).
- **New:** course objects: layer order (↑ ↓ in the Objects list, To front / To back in the editor; top of the list = front) and border width for rectangles and ellipses (None, default course line, 0.1–3 mm) and line width for lines. Objects are drawn above the course in that order (images no longer always at the bottom), so a logo can sit on a solid panel.
- **New:** Node Tool (A) on the Course page: reshape course objects: drag a point, tap the outline to add one, double-tap a point to remove it. Rectangles and 709 out-of-bounds areas become free polygons; ellipses resize by their corners.
- **Improved:** Description position shows the printed map of the course behind the box, so it can be placed clear of controls and map detail.
- **New:** control order list: pick several controls (○) and remove them from the course at once; ⊕ on a row adds the next tapped control (grey or new) right after it, and further taps continue in order; ↑ ↓ and ⊖ are always shown (no Reorder button).
- **New:** controls a course doesn't use stay on the map in grey with their code while planning (not exported or printed), so tapping one adds it to the open course. Course menu → "Use controls of …" fills an existing course from another one.
- **New:** New course → "Same controls as …": a new course starts from another course's start, controls and finish, so courses that differ in a few controls only need those added or removed.
- **New:** IOF Control Descriptions 2024: new and changed symbols (column G directions, Bend in column F, Canopy, Out of bounds area, Railway), classes per course, special instructions and finish routes. Older courses are converted when opened.
- **New:** Indoor control description symbols (pillar, toilet, shower, sink, table, cupboard, couch).
- **Improved:** Dashed distance rows in the description sheet are symmetric around the label.
- **Improved:** A selected start, control or finish shows a small see-through purple dot on its exact centre, also while it is dragged, as a placement guide.

### Files and export

- **Improved:** Export saves straight into Documents › OCCA › Exports (iPad: Files › On My iPad › OCCA; Mac: your Documents folder) with a File name field; a Saved screen shows the files with Show in Finder / Files and Share.
- **Improved:** A cleaner Export window for the map sheet and courses: the PDF is the default, other formats (raster, OOM .omap, DXF, IOF XML, PNG) are optional and folded away, and the longer explanations moved into ⓘ hints.
- **Improved:** GeoPDF exports use the official IOF CMYK colours; OOM .omap exports carry the same CMYK values.
- **Improved:** The course overprint in PDF follows the IOF rule: lower purple is placed in the colour order instead of multiply (the screen preview is unchanged).
- **Fixed:** OCAD (.ocd) import draws the symbols OCAD repeats along a line (fence tags, small tags on 202 / 516 / 518) and at its ends (bridge ends), from the OCAD map's own symbol definitions.
- **Fixed:** OCAD areas whose symbol has a border line (521 buildings, 522 canopies, 301 / 501 / 520 outlines) now import with that outline as a closed line of the border symbol.
- **Fixed:** Objects imported from an OCAD map keep that map's own symbols (colour order, area patterns, line decorations). Before, any symbol code the map shared with OCCA's sets took OCCA's look, and codes OCCA doesn't have (e.g. 518.3, 501.110) lost their layer, so many objects were hidden under areas.
- **Fixed:** OCAD point symbols keep their sharp shapes (flat line ends and mitred corners, e.g. 313 water feature, 521.15 small building, 701 start triangle), rotated point objects keep their angle, and a line symbol's frame is drawn under it when wider.
- **Improved:** The OCAD import summary counts the outlines added and the objects skipped for having too few points.

### App

- **Improved:** Sheets close with an X button on the left (New project, License, About, Export).
- **Improved:** The Appearance button switches mode on each click: Light → Dark → System → Light (no menu).
- **New:** About OCCA shows what's new in this version (summary, number of new / improved / fixed items, highlights per area) and **All release notes** with every version, read from this changelog bundled in the app. The specification credits name the IOF Control Descriptions 2024.
- **Improved:** Mac: the compass only appears while the map is rotated (click = north up); following the heading works on iPad only.

### License

- **New:** A key replaced after a plan change (or a released one-per-device key) signs the device out with the server's message and opens the License screen to enter the new key.
- **New:** Deleting and reinstalling OCCA keeps the license: at launch OCCA asks the back office whether this device is still activated and takes the license back silently, without the key and without a new seat (also from "Check now" on the License screen). Not after "Release this device".
- **New:** On a Mac the license device id comes from the Mac's hardware (salted hash, the hardware id never leaves the Mac), so deleting OCCA and its data no longer needs a new seat. Macs activated with 1.0 move their activation to the new id once online, also for one-key-per-device keys.
- **Improved:** On iPad the device id is kept in the Keychain so it also comes back with a backup of the same iPad.
- **Fixed:** "Release this device" while offline is sent again later instead of leaving the seat taken.

## 1.0.0 — Unreleased

First release. Mac and iPad.

### Map making

- **New:** Georeferenced A4 map frame in UTM (WGS84): scales 1:1000-1:15000 in steps of 500, portrait or landscape, margins, corner snap, lock, unlock and reselect the area.
- **New:** Basemaps: Apple Maps Satellite, Hybrid and Standard as a saved HD image of the locked area or Live, your own GeoTIFF, one opacity control and Map data info.
- **New:** ISOM 2017-2 and ISSprOM 2019-2 symbol sets (Rev. 6) with the OCAD color hierarchy, area patterns and line decorations; import and export symbol sets (.occasym, OCAD .ocd, OOM .omap / .xmap).
- **New:** Vector tools like OCAD and OOM: bezier Pen, Freehand, Rectangle, Ellipse, Move Tool, Node Tool (sharp, smooth, smart points) and Measure Tool.
- **New:** Shape editing: follow object, auto-join, Join / Merge, fill area, cut line, split area, scale, parallel, reverse direction and precise Shift rotation.
- **New:** Multi-select with selection box, move, duplicate, delete and change the symbol of every selected object.
- **New:** Apple Pencil sketching with ISOM pen presets, stroke eraser, undo and redo.
- **New:** Contours from a DEM (built-in Terrain Tiles, GeoTIFF, ASCII Grid, GeoJSON) with interval, index and form lines; convert contours to map objects.
- **New:** North lines grid (grid or magnetic north), labeled scale bar and frame corners in UTM, decimal degrees and DMS.
- **New:** Symbol guide: the IOF omapwiki page of the active symbol in a side panel.

### Course planning

- **New:** Course Settings page: start, controls and finish, several courses sharing controls, automatic codes, lengths, climb, competitors and checks.
- **New:** Illustrated IOF 2018 control descriptions, course objects (text, shapes, images, IOF course symbols 702-715) and one-page race maps with an All controls master map.
- **New:** Import courses from OCCA projects, OCAD course setting files and OOM maps.

### Fieldwork

- **New:** Field panel: GPS position, field notes with photos and photo markup, position averaging, bearing and distance offset, quick vegetation notes and external GNSS receivers.
- **New:** Track recording on iPad Wi-Fi + Cellular, field mode with big buttons and touch lock, and a Ready check before going out.
- **New:** GPX import and export, track to line, survey coverage and a field report PDF.
- **New:** Field data between devices with .occafield files: only new tracks and notes are added, desk work is kept.

### Files and export

- **New:** .occa project files that open on both iPad and Mac (Files, Finder, AirDrop).
- **New:** Import OCAD 10-2018 (.ocd) and OOM (.omap / .xmap) maps into a project or as a new project.
- **New:** Export PNG / TIFF / JPEG with world file, georeferenced PDF, OOM .omap, DXF, IOF XML 3.0 and contours to Shapefile / KML / KMZ, optionally with the basemap underneath.

### App

- **New:** iPad and Mac with the same features and a layout for each device: touch and Apple Pencil on iPad, mouse, trackpad and keyboard shortcuts on Mac.
- **New:** Project list with previews, search and sort; splash screen; short guide for new users; light, dark or system appearance.

### License

- **New:** License keys from Jendela Cakra Digital: a Mac key (OC31-OC34) activates on a Mac and an iPad key (OC52-OC54) on an iPad; works offline for up to 30 days between checks.
- **New:** Starter on Mac (up to 3 projects at 1:4000 or 1:10000, up to 4 courses) and view-only projects on iPad without a license; a small STARTER / TRIAL label on Starter and Trial.
