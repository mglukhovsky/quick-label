# Quick Label

A native Swift macOS app for composing and printing labels on Brother PT-P910BT
printers. The editor supports Basic text, title/detail, and converter labels, with
automatic length sizing, a live preview, and actual-size PDF export.

## Build and run

Requires macOS 14 or later and full Xcode (the Command Line Tools alone may not
include the SwiftUI macros). Quit any running copy of Quick Label before rebuilding.

```sh
bash scripts/build-app.sh
open "build/Quick Label.app"
```

The script defaults to Xcode at `/Applications/Xcode.app`; set `DEVELOPER_DIR` for
another installation. It builds a release app for this Mac, includes Bluetooth
permission descriptions, generates the macOS icon from `Resources/QuickLabelIcon.png`,
and ad-hoc signs the bundle for local use. It is not notarized for distribution.
With Octo, the bundle in `build/` is synced, signed, and relaunched automatically;
do not manually copy it into Applications.
Launch the bundle rather than `swift run` when using Bluetooth so macOS can attribute
permission to Quick Label.

The bundle identifier is `com.local.quick-label`. On its first launch, the app copies
the draft, saved presets, and recent labels from `local.quicklabel.app` without
overwriting settings already saved under the new identity. The old settings remain
untouched. Bluetooth permission cannot be migrated; macOS may ask again.

## Editing and alignment

The preview draws directly into the existing view while you type; it does not
replace a PDF document on each edit. PDF export still uses the same drawing code.
Label content and the preview occupy the main editor, with tighter section spacing.
Below the preview, **Typography** and **Padding** share an equal-width row with
a vertical divider. **Tape settings** sits below **Printer** in the left sidebar.
Printer and Tape settings stay pinned in a lightly tinted bottom panel; templates,
presets, and recent labels scroll independently above it.
Operation errors appear in a separate, dismissible pane immediately above that panel.
Its height adapts to the message; very long messages scroll inside the error pane
instead of pushing either column out of the window. Use **X** to dismiss the message;
dismissal does not reset a connection or retry a job.

**Basic text** starts with one line. Use **+ Add line** to add more and the minus
buttons to remove lines. There is no fixed line limit; text that cannot fit blocks
printing and export. Blank rows do not take up printed space. Existing single-line
and two-line drafts, presets, and recents migrate to Basic text on loading.
Each row has grouped **B / I / U** icon toggles for bold, italic, and underline;
new rows inherit the preceding row's formatting. Title and detail have independent
groups too; Converter has one group for both endpoints. Existing labels
retain their previous formatting when loaded. Strikethrough is no longer applied,
including on previously saved labels.
Beside the icons, each Basic text, Title, and Detail row has an optional
**6–48 pt** font-size override. Leave it blank (`Default`) to inherit the template's
default sizing. Title/detail retain their usual relative sizes when unset.
Overrides stay fixed
even with **Scale to fit**; only rows without overrides scale into the remaining
height. An oversized fixed row blocks printing and export instead of being shrunk.
Clear the field to restore inheritance. Overrides are saved with drafts, presets,
and recents; older labels and newly added rows have no override.

The **Typography** section contains typeface, numeric **Default font size**, **Scale to fit**,
**Line spacing**, and **Letter spacing**.
Typeface and Default font size share the first row; line spacing and letter spacing share
the second. Scale to fit stays in the section header.
Scale to fit shows the calculated base size; turn it off to enter a size from
6–48 pt or use the 0.5 pt stepper. Title/detail
labels retain their relative size difference unless overridden per row. Editor sections are separated by
horizontal rules rather than rounded panels. The tape dropdown includes converted decimal
inches in parentheses, for example **12 mm (0.47 in)**.

**Line spacing** is the extra gap between row boxes, in points (0–72). Leave it
blank (`Auto`) for the existing automatic gap, or use 0 to remove that extra gap.
This applies to Basic text, title/detail, and vertically stacked Converter labels.
Scale to fit accounts for the gap; an overfull stack blocks printing and export.

**Letter spacing** adjusts character gaps in points (−5–20), not glyph width.
Use a negative value, such as **−0.5 pt**, to tighten text; 0 restores the typeface's
normal spacing. It applies to endpoint text but not the standalone vertical arrow.
Both spacing settings persist with drafts, presets, and recents and affect preview,
PDF export, and printing. Older labels retain their original spacing.
The printer's minimum label length still applies when tightening text.

The sidebar's **Tape settings** section contains width, copies, and cutting.
Adjust **Vertical offset** in **Padding** for physical alignment errors:

- Positive millimeters move printed text up; negative values move it down, relative
  to the readable text orientation. The stepper uses 0.1 mm increments.
- The offset is saved with each label, draft, and preset, not with the printer.
- Changing tape width loads that width's default: **−0.6 mm for 12 mm**, and
  **0 mm for other widths**. Manual edits affect only the current label.
- Only printing is shifted. Preview and exported PDFs remain centered.
- Corrections round to the nearest 360 dpi dot (about 0.071 mm). Printing is blocked
  if the corrected text would leave the printable tape area; reduce the offset or
  font size. The offset's context menu can reset it to the tape default.

The 12 mm default reflects the user's observed alignment, not a manufacturer
calibration table. Other widths remain uncalibrated. The printer's documented head
geometry remains unchanged. Old per-printer corrections are no longer applied.

Remove a recent label with its **X** button, or use **Clear all** in the Recent labels
header. Both actions persist; saved presets are unaffected.
Clear all sits immediately left of a separate collapse arrow and is available
even when the recent-label rows are collapsed.

**Command-P** invokes Print label, with the same fit validation, printer selection,
and tape checks as clicking the button.

### Converter layout

Enable **Vertical layout** to stack the first endpoint above the second, with a
vertical arrow between them. The text remains horizontal and centered. Directions
become **↕**, **↓** (first to second), or **↑** (second to first). **Swap endpoints**
reverses a one-way arrow to preserve the relationship.

The vertical arrow defaults to **150% of the endpoint text size**. The optional
**Arrow size** field accepts a fixed **6–72 pt** override; leave it blank (`Auto`)
to use the default. Overrides persist with saved labels and remain fixed with
Scale to fit, which sizes the endpoint text into the remaining space. This control
does not affect horizontal layouts. Existing vertical labels without an override
use the new 150% default.

**Arrow offset** moves only the arrow, without moving either endpoint, changing
the label length, or changing automatic font sizing. Values are signed points
(−72–72): positive moves right from the left in horizontal layout, or down from
the top in vertical layout; negative moves the opposite way. Enter **0** to reset.
The offset is saved with drafts, presets, and recents; older labels default to 0.
It affects preview, PDF, and printing. An offset outside the printable area blocks
export and printing. Large offsets can overlap endpoint text, so check the preview.

The layout choice is saved with drafts, presets, and recents; older labels remain
horizontal. Bold/italic/underline apply to both endpoint texts; the vertical arrow
stays upright without an underline. Scale to fit sizes the stack to the tape width.
Very narrow tape may require less vertical padding or a wider tape; fixed-size
stacks that do not fit block printing/export rather than being clipped.

### Padding

The **Padding** section has horizontal and vertical millimeters-per-side controls,
with 0.1 mm steps and **Reset padding**, plus the print-only **Vertical offset**.
Reset padding restores both margins without changing that offset; use the offset's
context menu to reset it to the tape default.
Defaults are 2 mm horizontally and 1 mm vertically,
including when loading older saved labels. Padding is saved in drafts and presets
and is reflected in preview, export, and printing.

Hover over Padding or focus one of its numeric fields to show a dotted padding
frame and a vertical-offset marker on the preview. The marker uses the same
360 dpi rounding as printing; the preview text itself remains unshifted.
These guides disappear when neither hovered nor focused and never appear in
exported PDFs or printed labels. At zero padding, the frame shows the printer-safe
minimums; excessive padding collapses the available area instead of drawing an inverted frame.

Reduce horizontal padding to shorten labels, down to the 27 mm minimum cut length.
Reduce vertical padding to give Auto size more room for larger text; fixed-size text
remains centered on the selected tape. Zero means the smallest printer-safe margins,
not edge-to-edge printing: the head's printable width and 14-dot (about 0.99 mm)
feed margins still apply. Glyph overhangs and a one-dot rendering allowance protect
the feed margins.

## Bluetooth printing

1. Power on the PT-P910BT and pair it in **System Settings > Bluetooth**.
2. Close P-touch Editor, and allow Quick Label Bluetooth access when prompted.
3. Use the printer's **… > Refresh list** menu and select its **Bluetooth:** entry.
   No macOS printer queue is needed. **Bluetooth settings…** in the same menu opens pairing settings.
4. In the printer sidebar, use **Check printer** to check the
   connection, or print a label directly. The last successfully checked tape appears
   beside the model number, for example **PT-P910BT • 12 mm TZe**.

One dropdown lists USB queues and paired Bluetooth printers, with the transport
shown first. There is no separate connection selector or pairing badge.
**Refresh list** reloads queues and pairings without contacting the printer;
**Check printer** actively connects and reads tape status. Printing still checks
tape automatically. Refresh preserves the selected printer when it remains available.

Quick Label opens the cached Serial Port Profile service using asynchronous RFCOMM,
initializes the idle printer, then requests fresh status. Do not check or print while
another job is running: initialization resets the printer's receive buffer. It is required
on the tested printer to obtain valid loaded-tape information. A mismatched cassette,
unsupported media, printer error, or failed connection prevents the job from being sent.
The last displayed tape check is a snapshot, not a claim of a persistent connection;
every print job checks again.
If macOS temporarily returns no cached serial service, use **Refresh list**, then
retry. This error happens before opening the printer channel or sending data and
does not necessarily mean pairing is broken. If it persists, power-cycle the printer;
re-pair in System Settings only if needed.

Direct printing supports laminated TZe tape in 3.5, 6, 9, 12, 18, 24, and 36 mm
widths, 1–99 copies, and individual cuts or a half-cut peel-off strip with a final
full cut. The 360 dpi raster uses the same layout and drawing code as the PDF preview,
with the PT-P910BT's actual printable head margins. Label length is automatic,
with a 27 mm minimum cut length and 1,000 mm maximum. A leading offcut may be produced.

Writes are split to the channel's negotiated packet size without blocking the UI.
Copies are sent one at a time, waiting for printer completion and readiness before
the next copy. Success is shown only after printer acknowledgment. Timeouts,
disconnects, and **Stop sending** never automatically resend a job; a partially sent
job may still print, so inspect the printer before retrying. No status polls are
sent during printing. The channel is closed after each check or job.

Failed opens and confirmed device disconnects release the old channel, even if a
channel-close callback is missing. A canceled open that succeeds late is closed
without sending data. If closure remains unconfirmed, Quick Label blocks another
connection and offers **Reset connection** in the sidebar. Reset explicitly
disconnects this printer's Bluetooth link, including other apps; it never resends
a label. Close P-touch Editor before retrying, and inspect any possibly printed label.
If reset fails, turn the printer off and on, then refresh. Operation errors appear
only in the dismissible sidebar error pane and wrap to its width.

Protocol source: Brother's
[Raster Command Reference](https://download.brother.com/welcome/docp100407/cv_ptp900_eng_raster_102.pdf).

## USB driver printing

USB keeps the macOS driver path: install the Brother printer queue in
**System Settings > Printers & Scanners**. Initial selection prefers an installed
USB queue; queue presence does not prove that the printer is physically connected.
There is no automatic resend or transport fallback after a failed job.

The generic macOS print API cannot reliably expose loaded tape or physical
completion. USB jobs therefore require manual tape confirmation and report
**submitted to macOS**, not **printed**. Use the Brother print dialog for cutting
options. Direct USB raster support is not included.

## Tests

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swift test
```

Automated tests do not contact the printer. They cover layout, PDF dimensions,
raster bounds and framing, copy/cut commands, fragmented status packets, media
mismatch/error rejection, completion gating, and compatibility with saved drafts.
Calibration tests compare positive/negative ink displacement in raster and printed
PDF output, verify unchanged export layout, and reject invalid or clipping offsets.
Template tests cover legacy saved-label migration, multiple text rows, overflow,
independent per-row font weights, fixed size overrides, mixed automatic/fixed rows,
and invalid override rejection. Padding tests measure label length and font
sizing, and check zero-padding PDF ink against the raster feed margins.
Mock Bluetooth lifecycle tests cover failed opens, cancellation with a late open,
missing close callbacks, failed/successful explicit reset, and stale callbacks.
Settings tests cover per-tape defaults, per-label overrides, decorations, and
non-destructive migration between app identities. These tests do not print.
Hardware validation is separate: the production backend rejected a 24 mm job on
loaded 12 mm tape before sending print data, then received completion acknowledgment
for one approved 12 mm label. Other widths, multi-copy cutting, and USB printing still
require physical validation. Native UI interaction was not automated.