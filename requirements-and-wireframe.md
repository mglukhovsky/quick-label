# Quick Label — Requirements and Wireframe

## Purpose

Quick Label is a native Swift macOS app for quickly printing labels on a **Brother PT-P910BT**, with minimal setup. It is intended for personal use.

## Core requirements

| Area | Requirement |
| --- | --- |
| Platform | Native Swift app for macOS. |
| Printer | Brother PT-P910BT. |
| Templates | Basic text, title + detail, and converter labels. No column-based label layouts. |
| Converter mode | Two endpoints, such as **USB-A ↔ USB-C**, with bidirectional or one-way arrows and a swap button. Optional vertical stack, keeping both texts horizontal, with ↕ / ↓ / ↑ between them. |
| Typography | Adjustable font size; centered text with balanced spacing. |
| Tape widths | **3.5, 6, 9, 12, 18, 24, and 36 mm**, with converted decimal inches in parentheses in the dropdown. |
| Label length | Always calculated automatically from text and font size. No manual length field. |
| Connections | **USB and Bluetooth**, with printer selection and connection feedback. |
| Preview | Show the label layout before printing. |
| Printing | Check loaded tape and flag text that cannot fit; provide clear success or error feedback. |

## Current design defaults and conveniences

These are implementation choices and supporting features, separate from the core requirements above.

| Feature | Current design |
| --- | --- |
| Minimum OS | macOS 14 or later. |
| Default font size | Always-visible numeric **6–48 pt** entry with a 0.5 pt stepper and **Scale to fit** checkbox. No slider. Basic text, Title, and Detail rows can override it with fixed 6–48 pt sizes. |
| Line spacing | Optional 0–72 pt gap between row boxes. Blank preserves automatic spacing; 0 removes the extra gap. |
| Letter spacing | −5–20 pt tracking, default 0. Negative values tighten character gaps without squeezing glyphs. |
| Padding | Horizontal and vertical mm per side, 0.1 mm steps and Reset padding. Defaults: 2 mm horizontal, 1 mm vertical. Includes the print-only vertical offset, which Reset padding leaves unchanged. Saved with labels/presets. Zero uses printer-safe minimums. |
| Typeface | System, Rounded, Monospaced, or Serif. Independent grouped B/I/U icon toggles per row; no strikethrough. |
| Printer selection | One dropdown with USB/Bluetooth prefixes. Prefer USB initially; preserve the selected printer across refreshes. |
| Reuse | Named presets, a persistent draft, and recent labels with individual removal and Clear all. |
| Export | Actual-size PDF export. |
| Copies | **1–99** copies per job. |
| Cutting | Individual labels or a peel-off strip. |
| Initial media scope | Laminated TZe tape. |
| Physical length limits | Automatic length, minimum 27 mm for cutting; maximum 1,000 mm. |
| Label calibration | In Padding: saved vertical offset per label, in mm. Width changes load defaults: −0.6 mm for 12 mm, 0 mm for untested widths. Print only; preview/export remain centered. |
| Live preview | Redraw in place while typing, without reloading a PDF document. Hovering/focusing Padding shows a dotted padding frame and print-offset marker; guides never print or export. |

## Wireframe

This is a static Markdown representation of the interactive wireframe. It preserves the screen structure and controls; it does not connect to a printer or execute actions.

### Window layout

| Left sidebar | Main editor |
| --- | --- |
| **Templates**: Basic text; Title + detail; **Converter selected** | **Converter** — Two endpoints, with the direction in between. **Save preset** action. |
| **Presets**: USB adapter | **Left end:** `USB-A` · **Swap endpoints** · **Right end:** `USB-C` |
| **Recent labels** · **Clear all** · collapse arrow; MONOLITH with remove X | **Direction:** `↔` selected · `→` · `←` · **B / I / U** |
| **Printer:** PT-P910BT · 12 mm TZe (last checked tape) | **Label preview:** **USB-A ↔ USB-C** |
| **Printer dropdown:** Bluetooth: PT-P910BT · **…** actions menu | **Dimensions:** Automatic length × 12 mm. Preview scaled to fit. |
| **… menu:** Refresh list · Bluetooth settings… | **Typography (left half):** Typeface System · Default font size · Scale to fit · Line spacing · Letter spacing |
| **Check printer** · **Reset connection** when needed | **Padding (right half, same row):** Horizontal 2 mm · Vertical 1 mm · Vertical offset −0.6 mm · **Reset padding** |
| **Tape settings:** Width 12 mm (0.47 in) · Copies 1 · Cutting Individual labels | |
| | **PDF** · **Print label** (Command-P) |

The sidebar organizes templates and reusable labels. Its columns are part of the app interface, not columns printed on a label.
Editor sections use compact spacing and horizontal separators, without rounded
panel borders. Typography and Padding sit side by side below the preview, each
using half the available width, separated by a vertical rule. Tape settings is
below Printer in the sidebar; its settings still belong to the current label.
Printer and Tape settings are pinned at the bottom in a tinted panel with a top
separator. Templates, presets, and recent labels scroll independently above it.
Operation errors temporarily occupy a second fixed pane immediately above Printer,
with an X dismiss button and message-dependent height. Very long errors scroll
within that pane without displacing either column outside the window.
Typography pairs typeface with Default font size on its first row, and line spacing with
letter spacing on its second row. Scale to fit is in the Typography header.

### Template behavior

| Template | Inputs | Label layout |
| --- | --- | --- |
| Basic text | One or more text rows, each with B/I/U icons and an optional 6–48 pt size; plus adds a row, minus removes one. | Lines are centered together. Blank rows are omitted. New rows inherit the preceding row's formatting and use the global size. |
| Title + detail | Title; detail; independent B/I/U controls and optional 6–48 pt sizes per row. | A title with a smaller secondary line by default. Explicit row sizes remain fixed with Scale to fit; blank restores the template's relative sizing. |
| Converter | Endpoints; direction; Vertical layout; optional Arrow size; Arrow offset in pt; shared B/I/U for the endpoint text | Horizontal by default. Vertical layout stacks top text, upright arrow, and bottom text; endpoint text stays horizontal. |

### Interactions

1. Select a template and enter text.
2. Select tape width, font, and font size. Length adjusts automatically.
3. Check the preview and resolve any fit warning.
4. Select the printer, copies, and cutting option.
5. Print with the button or **Command-P**, or export a PDF. The shortcut uses the same validation as the button.

For converter labels, **Swap** exchanges the endpoints and reverses a one-way arrow, preserving the relationship. A bidirectional arrow remains bidirectional.
In vertical layout, first-to-second points down and second-to-first points up.
The layout choice persists with saved labels; existing labels stay horizontal.
Existing sizing and overflow validation apply to the entire three-line stack.
The vertical arrow defaults to 150% of the endpoint text size. An optional 6–72 pt
override stays fixed with Scale to fit and is saved with the label. Clearing it
restores the relative default; horizontal labels are unaffected. Oversized fixed
arrows block output rather than being clipped.
Arrow offset accepts signed points (−72–72). Positive moves only the arrow right
in horizontal layout or down in vertical layout; negative reverses the movement.
Endpoint positions, automatic font sizing, and label length remain unchanged.
Zero restores the original position and is the default for older labels. The
offset persists with drafts, presets, and recents and affects preview, PDF, and
printing. Offsets outside the printable area block output. Overlap with endpoint
text is allowed and visible in the preview.
Typography line spacing applies to all stacked rows, including the vertical
converter's arrow row. Letter spacing applies to text, excluding the standalone
vertical arrow. Both settings persist with saved labels and share the preview,
PDF, and print rendering path; excessive spacing that cannot fit blocks output.

Basic text has no fixed line-count limit; existing fit validation blocks printing
and export when the text cannot fit. At least one editable row remains. Saved
single-line and two-line labels migrate to Basic text, preserving their active text.
Per-row font sizes override global sizing and stay fixed with Scale to fit. Other
rows scale into the remaining height; a fixed row that cannot fit blocks output.
Clear a row size to inherit the global setting. Overrides persist with saved labels.
The Recent labels Clear all button has its own fixed hit target, separated by a
small gap from the collapse arrow.

For Bluetooth setup, pair the printer in **System Settings → Bluetooth**, allow the app Bluetooth access when prompted, and refresh the printer list.

Refresh list (in the printer's actions menu) reloads installed queues and saved
pairings. Check printer connects to read the current cassette; these actions are
distinct. The selected printer's USB/Bluetooth prefix replaces the pairing badge.
Pairing settings are available from the same actions menu.

Existing shared italic/underline settings migrate to each row without changing
its appearance. Explicit row settings persist independently. Strikethrough is removed,
including when loading old labels.

Reducing horizontal padding shortens the label until minimum feed margins or the
27 mm cut length apply. Reducing vertical padding gives Auto size more usable height;
manual-size text stays centered. Printable head bounds and glyph overhangs remain
protected at zero padding.

### Feedback and validation

- Indicate the selected connection; show wrapped operation errors in a dismissible fixed pane above Printer.
- Recover confirmed closed connections; offer an explicit Bluetooth reset when closure is unconfirmed. Never resend automatically.
- Check loaded tape before printing and flag a mismatch.
- If an explicit font size cannot fit, prompt for Auto sizing, a smaller font, or wider tape.
- Confirm completion only after the printer acknowledges completion.
- Avoid automatically resending a job whose outcome is uncertain.
- Positive vertical correction moves printed text up; negative moves down. Reject
  corrections that move ink outside the printable tape area. Reset restores the tape's default.

## Validation status

The native app builds successfully. The integrated direct Bluetooth backend has
rejected a tape mismatch before transmitting print data and received completion
acknowledgment for a 12 mm label. Automated tests cover raster bounds for supported
widths, templates and typefaces, packet framing, media validation and completion
handling. Other tape widths and multi-copy cutting still need physical validation.

USB retains the macOS driver path: it requires manual tape confirmation and reports
submission rather than physical completion. Direct USB support is not implemented;
physical USB printing and native UI interaction remain to be validated.
