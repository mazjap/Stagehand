# Concepts

## Documents

- A `.stagehand` project has everything it needs inside: slides, its template set, captures, fonts, images and bezels.
- A `.stagehandstyle` file is a template set alone. The `template`, `style`, `device`, `target` and `render template` commands work on one too.

A command reads the document, makes its change and replaces the document in one step. If something else saved it in between, the command makes its edit again on the new version. It never writes a document it can't read, like one from a newer Stagehand.

When the document is **open in the app**, the command works through the app instead. It starts from what's on screen (unsaved changes included), its change appears there at once as one undo step, and the app saves the file a few seconds later. If the user changes something at the same moment, the command makes its edit again on top.

## Devices and sizes

A **device** is a kind of screen: `iphone`, `duo-outer`, `duo-inner`, `ipad`, `mac` or `watch`. A **size** (or target) is one of the pixel sizes App Store Connect takes for a device. `stagehand target list` shows them all. You design once per device, and every size of it is drawn from that.

## Slides

- **Title:** names the exported file. It's never drawn.
- **Text:** `primary` is the headline and `secondary` the line under it, in each language. A language without its own text shows the source language's, and validation says so.
- **Template:** where everything goes.
- **Capture key:** which screenshot it shows.

Slides are in one order for every device. A slide can be off for a device, and the numbering closes up. Taking a slide out of the lineup keeps it as a draft.

**Custom product pages** are other lineups made from the same slides. A change to a shared slide shows on every page, unless you give the page its own copy with `slide split`.

## Templates

A template has a **layout for each device**, which places:

- `primary`, `secondary` and `device`: every template has these three. They can be hidden, not removed.
- **Extra elements:** more text, devices or images. Slides fill them with `slide content`.

Each element has an **anchor** (one of nine points, like `top` or `bottomLeading`), a position for that anchor, and a width. Text wraps to its width, and its height follows, growing away from the anchor. So anchor a headline at its `top` to have it grow down, or at its `bottom` to have it grow up.

Positions and sizes are in pixels of the device's first size, or percentages of the image. They're saved as fractions, so they fit every size.

Slides follow their template. `slide place --detach` moves an element on one slide only, and `slide reattach` undoes that.

## Shared values

Slide text, capture keys, a slide's template, and the style's fonts, sizes, colors and background are shared by every device until a device gets its own.

- Without `--device`, a command changes the shared value. A device that has its own keeps it, and the command warns you.
- With `--device`, it changes only that device.
- `--revert --device <device>` goes back to the shared value.

## The template set's style

Colors have names (like `accent`), and text, backgrounds and glows use them by name. Change the color once and everything follows. There are two text styles, `primary` and `secondary`. They look the same on every template.

A template set can be saved to the **library** with `style save`, and used in new projects. When the library has a newer version, `style check` says so and `style merge` brings it in, keeping the project's own changes.

## Captures

A capture is a raw screenshot, stored by **key, device and language**. A slide shows the captures with its key. A language without its own capture shows the source language's.

## Bezels

A bezel is the picture of a device around the capture. They're Apple's, so Stagehand doesn't come with any: a person downloads them and accepts Apple's license. Without one, a plain frame is drawn. A project keeps a copy of each bezel it uses.
