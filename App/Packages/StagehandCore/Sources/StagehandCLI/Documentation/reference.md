# Command reference

Every command and option. This file is written from the commands themselves; don't edit it by hand.

These work on every command that they apply to, so they aren't repeated below:

- `--dry-run`: Show what would change, without saving it.
- `-h, --help`: Show help information.
- `--json`: Print JSON: {schemaVersion, ok, data, warnings, error}.
- `--library <folder>`: Use the library in this folder instead of Stagehand's.
- `-p, --project <path>`: The .stagehand project (or .stagehandstyle template set). Defaults to $STAGEHAND_PROJECT, or the only one in this folder.

## Exit statuses

| Status | `error.code` | Meaning |
|---|---|---|
| 0 | `ok` | The command worked. |
| 1 | `failed` | Something went wrong. The message says what. |
| 3 | `not_found` | A file, slide, template or other name wasn't found, or matches more than one. |
| 4 | `invalid` | Validation found errors, or a value isn't allowed. |
| 5 | `conflict` | The document changed while the command ran, or is open in an app that didn't answer. Nothing was saved. |
| 6 | `needs_person` | A person has to do this step in a terminal, like agreeing to a license. Ask them; don't work around it. |
| 64 | `usage` | The arguments aren't valid. |

## project

Make, inspect and check projects.

### project new

Make a new project from a template set.

```
stagehand project new <path> [options]
```

Its templates pin the library's best bezel for each device, and the project keeps copies of them.

- `<path>`: Where to save it, ending in .stagehand.
- `--name <name>`: The project's name. Defaults to the file's.
- `--device <device>`: A device to include. Repeat it for more. Defaults to iphone. One of `iphone`, `duo-outer`, `duo-inner`, `ipad`, `mac`, `watch`.
- `--starter <starter>`: A built-in template set: darkGlow, lightClean, boldColor.
- `--template-set <template-set>`: A template set in the library, by name.
- `--blank`: Start with one blank template.
- `--bundle-id <bundle-id>`: The app's bundle identifier, for planning uploads.

Examples:

```sh
stagehand project new Shots.stagehand --name MyApp --device iphone --device ipad
stagehand project new Shots.stagehand --starter lightClean
stagehand project new Shots.stagehand --template-set "My Look"
```

### project show

Show a project's devices, languages, templates and slides.

```
stagehand project show [options]
```

- `--raw`: Print the whole project as it's saved (project.json).

Examples:

```sh
stagehand project show -p Shots.stagehand
stagehand project show -p Shots.stagehand --json
stagehand project show -p Shots.stagehand --raw
```

### project set

Change a project's name or bundle identifier.

```
stagehand project set [options]
```

- `--name <name>`: The new name.
- `--bundle-id <bundle-id>`: The app's bundle identifier, or an empty string for none.

Examples:

```sh
stagehand project set -p Shots.stagehand --name "My App"
stagehand project set -p Shots.stagehand --bundle-id com.example.MyApp
```

### project derive

Make another app's project from this one.

```
stagehand project derive <path> [options]
```

The new project gets this one's template set, devices, languages, fonts and bezels, but never its captures or linked app.

- `<path>`: Where to save the new project, ending in .stagehand.
- `--name <name>`: The new project's name. Defaults to the file's.
- `--slides`: Bring the slides, in order, with their templates and capture keys.
- `--text`: Bring the slides' text too.

Examples:

```sh
stagehand project derive Other.stagehand -p Shots.stagehand --slides
stagehand project derive Other.stagehand -p Shots.stagehand --slides --text --name "Other App"
```

### project validate

List what's missing or wrong, like the app's Issues window.

```
stagehand project validate [options]
```

Exits with 4 when there are errors, so it can guard an export.

- `--strict`: Fail on warnings too.

Examples:

```sh
stagehand project validate -p Shots.stagehand
stagehand project validate -p Shots.stagehand --strict --json
```

## device

Choose the devices a project has screenshots for.

### device list

List every device, and which the project includes.

```
stagehand device list
```

Examples:

```sh
stagehand device list -p Shots.stagehand
```

### device add

Add a device to the project.

```
stagehand device add <device> [options]
```

Templates need a layout for it: add missing ones with `stagehand template layout add`.

- `<device>`: The device. One of `iphone`, `duo-outer`, `duo-inner`, `ipad`, `mac`, `watch`.
- `--without-slides`: Leave the slides there are now off for this device.

Examples:

```sh
stagehand device add ipad -p Shots.stagehand
stagehand device add watch --without-slides -p Shots.stagehand
```

### device remove

Remove a device. Slides keep their captures and text for it.

```
stagehand device remove <device>
```

- `<device>`: The device. One of `iphone`, `duo-outer`, `duo-inner`, `ipad`, `mac`, `watch`.

Examples:

```sh
stagehand device remove watch -p Shots.stagehand
```

## target

Choose the sizes a project exports.

### target list

List App Store Connect's sizes, and which the project exports.

```
stagehand target list
```

Examples:

```sh
stagehand target list -p Shots.stagehand
```

### target add

Export another size, for a device the project includes.

```
stagehand target add <target>
```

- `<target>`: The size's ID, from `stagehand target list`.

Examples:

```sh
stagehand target add ipad-13 -p Shots.stagehand
```

### target remove

Stop exporting a size.

```
stagehand target remove <target>
```

- `<target>`: The size's ID, from `stagehand target list`.

Examples:

```sh
stagehand target remove ipad-13 -p Shots.stagehand
```

## locale

Choose the languages a project is in.

### locale list

List the project's languages.

```
stagehand locale list
```

Examples:

```sh
stagehand locale list -p Shots.stagehand
```

### locale add

Add a language, by its App Store Connect code.

```
stagehand locale add <locale> [options]
```

By default it's both exported and captured. Capture only the languages your app is translated into.

- `<locale>`: The language, like de-DE or ja.
- `--for <for>`: What it's for: listing (exported), app (captured) or both. One of `listing`, `app`, `both`. Default: `both`.

Examples:

```sh
stagehand locale add de-DE -p Shots.stagehand
stagehand locale add fr-FR --for listing -p Shots.stagehand
```

### locale remove

Remove a language. Its text and captures stay in the project.

```
stagehand locale remove <locale> [options]
```

- `<locale>`: The language.
- `--for <for>`: Which list to take it off: listing (exported), app (captured) or both. One of `listing`, `app`, `both`. Default: `both`.

Examples:

```sh
stagehand locale remove de-DE -p Shots.stagehand
```

### locale source

Set the language text falls back to when it isn't translated.

```
stagehand locale source <locale>
```

- `<locale>`: The language.

Examples:

```sh
stagehand locale source en-US -p Shots.stagehand
```

### locale map

Set the language and region the app launches in for one of the project's languages.

```
stagehand locale map <locale> [options]
```

App Store Connect's codes don't always match an app's.

- `<locale>`: The project's language.
- `--language <language>`: The app's language code.
- `--region <region>`: The app's region code.
- `--reset`: Go back to working it out from the language's own code.

Examples:

```sh
stagehand locale map es-MX --language es --region MX -p Shots.stagehand
stagehand locale map es-MX --reset -p Shots.stagehand
```

## slide

Add, order and edit slides.

### slide list

List the slides, in order, then the drafts.

```
stagehand slide list
```

Examples:

```sh
stagehand slide list -p Shots.stagehand
```

### slide show

Show a slide's text, template and captures on each device.

```
stagehand slide show <slide> [options]
```

With --resolved, the output also has each element's frame in pixels, the text's size and every problem, so you can check a layout without looking at an image.

- `<slide>`: The slide's number, title, slug or ID.
- `--resolved`: Lay the slide out, and report where everything is.
- `--device <device>`: Only this device. One of `iphone`, `duo-outer`, `duo-inner`, `ipad`, `mac`, `watch`.
- `--locale <locale>`: The language to lay it out in. Defaults to the source language.

Examples:

```sh
stagehand slide show 1 -p Shots.stagehand
stagehand slide show 1 -p Shots.stagehand --resolved --device ipad --locale de --json
```

### slide add

Add a slide made from a template.

```
stagehand slide add [options]
```

Its capture key is made from its title unless you give one, and its text starts as the template's placeholder.

- `--title <title>`: The slide's title, which names its exported files. It isn't shown on the slide.
- `--template <template>`: The template to use. Defaults to the first.
- `--primary <primary>`: The headline, in the source language.
- `--secondary <secondary>`: The line under it, in the source language.
- `--capture-key <capture-key>`: The key of the capture it shows.
- `--at <at>`: Its position, from 1. Defaults to the end.

Examples:

```sh
stagehand slide add -p Shots.stagehand --title "Read the Land" --primary "Read the land" --secondary "Topo maps with every trail"
stagehand slide add -p Shots.stagehand --title Offline --template Tilted --at 2 --capture-key offline-maps
```

### slide duplicate

Copy a slide, right after the original.

```
stagehand slide duplicate <slide> [options]
```

- `<slide>`: The slide's number, title, slug or ID.
- `--title <title>`: The copy's title.

Examples:

```sh
stagehand slide duplicate 1 -p Shots.stagehand --title "Read the Land 2"
```

### slide split

Give a custom product page its own copy of a slide it shares.

```
stagehand slide split <slide> --page <page>
```

- `<slide>`: The slide's number, title, slug or ID.
- `--page <page>`: The custom product page that gets the copy.

Examples:

```sh
stagehand slide split 1 -p Shots.stagehand --page "Hikers"
```

### slide rename

Change a slide's title, which names its exported files.

```
stagehand slide rename <slide> <title>
```

The capture key stays the same; change it with `stagehand slide capture-key`.

- `<slide>`: The slide's number, title, slug or ID.
- `<title>`: The new title.

Examples:

```sh
stagehand slide rename 1 "Read the Land" -p Shots.stagehand
```

### slide move

Move a slide to another position.

```
stagehand slide move <slide> --to <to>
```

- `<slide>`: The slide's number, title, slug or ID.
- `--to <to>`: The position, from 1.

Examples:

```sh
stagehand slide move 3 --to 1 -p Shots.stagehand
```

### slide remove

Take a slide out of the lineup, keeping it as a draft.

```
stagehand slide remove <slide>
```

- `<slide>`: The slide's number, title, slug or ID.

Examples:

```sh
stagehand slide remove 3 -p Shots.stagehand
```

### slide restore

Put a draft back at the end of the lineup.

```
stagehand slide restore <slide>
```

- `<slide>`: The slide's number, title, slug or ID.

Examples:

```sh
stagehand slide restore "Read the Land" -p Shots.stagehand
```

### slide delete

Delete a slide from the project and every custom product page.

```
stagehand slide delete <slide> [options]
```

Its captures stay in the project. To keep the slide as a draft, use `stagehand slide remove`.

- `<slide>`: The slide's number, title, slug or ID.
- `-y, --yes`: Don't ask before deleting.

Examples:

```sh
stagehand slide delete 3 -p Shots.stagehand --yes
```

### slide text

Set a slide's text, in one language.

```
stagehand slide text <slide> [options]
```

Without --device, the text changes on every device that doesn't have its own. Text wraps by itself: use a line break only where one always belongs.

- `<slide>`: The slide's number, title, slug or ID.
- `--device <device>`: Change it on this device only. Without this, it changes on every device that doesn't have its own. One of `iphone`, `duo-outer`, `duo-inner`, `ipad`, `mac`, `watch`.
- `--revert`: Go back to the shared value on --device.
- `--primary <primary>`: The headline.
- `--secondary <secondary>`: The line under it.
- `--locale <locale>`: The language. Defaults to the source language.

Examples:

```sh
stagehand slide text 1 --primary "Read the land" --secondary "Topo maps with every trail" -p Shots.stagehand
stagehand slide text 1 --primary "Lies das Land" --locale de -p Shots.stagehand
stagehand slide text 1 --primary "Read it" --device watch -p Shots.stagehand
stagehand slide text 1 --revert --device watch -p Shots.stagehand
```

### slide template

Change the template a slide uses.

```
stagehand slide template <slide> [<template>] [options]
```

Anything detached on a device whose template changes goes back to following the template.

- `<slide>`: The slide's number, title, slug or ID.
- `--device <device>`: Change it on this device only. Without this, it changes on every device that doesn't have its own. One of `iphone`, `duo-outer`, `duo-inner`, `ipad`, `mac`, `watch`.
- `--revert`: Go back to the shared value on --device.
- `<template>`: The template's name or ID.

Examples:

```sh
stagehand slide template 2 Tilted -p Shots.stagehand
stagehand slide template 2 Straight --device ipad -p Shots.stagehand
stagehand slide template 2 --revert --device ipad -p Shots.stagehand
```

### slide capture-key

Choose which capture a slide shows.

```
stagehand slide capture-key <slide> [<key>] [options]
```

A capture is stored by key, device and language, and a slide shows the ones with its key. `stagehand capture list` shows every key there is.

- `<slide>`: The slide's number, title, slug or ID.
- `--device <device>`: Change it on this device only. Without this, it changes on every device that doesn't have its own. One of `iphone`, `duo-outer`, `duo-inner`, `ipad`, `mac`, `watch`.
- `--revert`: Go back to the shared value on --device.
- `<key>`: The capture key.

Examples:

```sh
stagehand slide capture-key 1 read-the-land -p Shots.stagehand
stagehand slide capture-key 1 read-the-land-wide --device ipad -p Shots.stagehand
stagehand slide capture-key 1 --revert --device ipad -p Shots.stagehand
```

### slide on

Show a slide on a device.

```
stagehand slide on <slide> [options]
```

- `<slide>`: The slide's number, title, slug or ID.
- `--device <device>`: The device. Repeat it for more. Defaults to all of them. One of `iphone`, `duo-outer`, `duo-inner`, `ipad`, `mac`, `watch`.

Examples:

```sh
stagehand slide on 2 --device watch -p Shots.stagehand
```

### slide off

Leave a slide out on a device.

```
stagehand slide off <slide> --device <device>
```

- `<slide>`: The slide's number, title, slug or ID.
- `--device <device>`: The device. Repeat it for more. One of `iphone`, `duo-outer`, `duo-inner`, `ipad`, `mac`, `watch`.

Examples:

```sh
stagehand slide off 2 --device watch -p Shots.stagehand
```

### slide place

Move or resize an element on this slide only.

```
stagehand slide place <slide> <element> [options]
```

Slides follow their templates, so this needs --detach the first time: the element then stops following the template on this slide and device. To move it on every slide, use `stagehand template place`.

- `<slide>`: The slide's number, title, slug or ID.
- `<element>`: primary, secondary, device, or an extra element's name or ID.
- `--device <device>`: The device. Defaults to the project's first. One of `iphone`, `duo-outer`, `duo-inner`, `ipad`, `mac`, `watch`.
- `--x <x>`: The anchor point's distance from the left, in pixels or as a percentage of the width.
- `--y <y>`: The anchor point's distance from the top, in pixels or as a percentage of the height.
- `--width <width>`: The element's width, in pixels or as a percentage of the image's. Its height follows.
- `--rotation <rotation>`: Degrees clockwise. Text doesn't rotate.
- `--anchor <anchor>`: The point of the element that --x and --y place, and that it grows from. One of `topLeading`, `top`, `topTrailing`, `leading`, `center`, `trailing`, `bottomLeading`, `bottom`, `bottomTrailing`.
- `--align <align>`: How text lines up in its box. One of `leading`, `center`, `trailing`.
- `--detach`: Stop following the template for this element, on this slide and device.

Examples:

```sh
stagehand slide place 2 device --y 60% --width 85% --detach -p Shots.stagehand
stagehand slide place 2 primary --x 50% --y 200 --anchor top --device ipad --detach -p Shots.stagehand
```

### slide detach

Stop an element following its template on this slide.

```
stagehand slide detach <slide> <element> [options]
```

- `<slide>`: The slide's number, title, slug or ID.
- `<element>`: primary, secondary, device, or an extra element's name or ID.
- `--device <device>`: The device. Defaults to the project's first. One of `iphone`, `duo-outer`, `duo-inner`, `ipad`, `mac`, `watch`.

Examples:

```sh
stagehand slide detach 2 device --device iphone -p Shots.stagehand
```

### slide reattach

Make elements follow their template again.

```
stagehand slide reattach <slide> [<element>] [options]
```

- `<slide>`: The slide's number, title, slug or ID.
- `<element>`: The element. Leave it out for all of them.
- `--device <device>`: The device. Defaults to the project's first. One of `iphone`, `duo-outer`, `duo-inner`, `ipad`, `mac`, `watch`.

Examples:

```sh
stagehand slide reattach 2 device --device iphone -p Shots.stagehand
stagehand slide reattach 2 --device iphone -p Shots.stagehand
```

### slide content

Fill one of the template's extra elements on a slide.

```
stagehand slide content <slide> <element> [options]
```

A text element takes --text, a device element --capture-key, and an image element --image.

- `<slide>`: The slide's number, title, slug or ID.
- `<element>`: The extra element's name or ID.
- `--text <text>`: The text.
- `--capture-key <capture-key>`: The key of the capture to show.
- `--image <image>`: An image file, which is copied into the project.
- `--locale <locale>`: The text's language. Defaults to the source language.
- `--device <device>`: Change it on this device only. One of `iphone`, `duo-outer`, `duo-inner`, `ipad`, `mac`, `watch`.

Examples:

```sh
stagehand slide content 1 Badge --text "New" -p Shots.stagehand
stagehand slide content 1 "Second Phone" --capture-key map -p Shots.stagehand
stagehand slide content 1 Logo --image logo.png -p Shots.stagehand
```

## page

Make custom product pages, which reuse the project's slides.

### page list

List the custom product pages.

```
stagehand page list
```

Examples:

```sh
stagehand page list -p Shots.stagehand
```

### page add

Add a custom product page, starting with the main lineup's slides.

```
stagehand page add <name> [options]
```

- `<name>`: The page's name, which names its export folder.
- `--empty`: Start with no slides.
- `--page-id <page-id>`: The page's ID in App Store Connect.

Examples:

```sh
stagehand page add Hikers -p Shots.stagehand
stagehand page add Hikers --empty --page-id 1a2b3c -p Shots.stagehand
```

### page rename

Rename a custom product page.

```
stagehand page rename <page> <name>
```

- `<page>`: The custom product page's name or ID.
- `<name>`: The new name.

Examples:

```sh
stagehand page rename Hikers Climbers -p Shots.stagehand
```

### page set-id

Set the page's ID in App Store Connect, for planning uploads.

```
stagehand page set-id <page> <id>
```

- `<page>`: The custom product page's name or ID.
- `<id>`: The ID, or an empty string for none.

Examples:

```sh
stagehand page set-id Hikers 1a2b3c -p Shots.stagehand
```

### page remove

Delete a custom product page. Its slides stay in the project.

```
stagehand page remove <page> [options]
```

- `<page>`: The custom product page's name or ID.
- `-y, --yes`: Don't ask before deleting.

Examples:

```sh
stagehand page remove Hikers --yes -p Shots.stagehand
```

### page add-slide

Add one of the project's slides to a page.

```
stagehand page add-slide <page> <slide>
```

- `<page>`: The custom product page's name or ID.
- `<slide>`: The slide's number, title, slug or ID.

Examples:

```sh
stagehand page add-slide Hikers "Read the Land" -p Shots.stagehand
```

### page remove-slide

Take a slide off a page.

```
stagehand page remove-slide <page> <slide>
```

A number means the slide's position on the page.

- `<page>`: The custom product page's name or ID.
- `<slide>`: The slide's number, title, slug or ID.

Examples:

```sh
stagehand page remove-slide Hikers 2 -p Shots.stagehand
```

### page move-slide

Move a slide to another position on a page.

```
stagehand page move-slide <page> <slide> --to <to>
```

A number means the slide's position on the page.

- `<page>`: The custom product page's name or ID.
- `<slide>`: The slide's number, title, slug or ID.
- `--to <to>`: The position, from 1.

Examples:

```sh
stagehand page move-slide Hikers 3 --to 1 -p Shots.stagehand
```

## template

Design templates. A change shows on every slide that uses the template.

### template list

List the templates, and the devices each has a layout for.

```
stagehand template list
```

Examples:

```sh
stagehand template list -p Shots.stagehand
```

### template show

Show where a template puts everything, in pixels.

```
stagehand template show <template> [options]
```

- `<template>`: The template's name or ID.
- `--device <device>`: Only this device. One of `iphone`, `duo-outer`, `duo-inner`, `ipad`, `mac`, `watch`.

Examples:

```sh
stagehand template show Straight -p Shots.stagehand
stagehand template show Straight --device ipad --json -p Shots.stagehand
```

### template add

Add a blank template, with a layout for each of the project's devices.

```
stagehand template add <name>
```

- `<name>`: The template's name.

Examples:

```sh
stagehand template add "Two Phones" -p Shots.stagehand
```

### template duplicate

Add a copy of a template.

```
stagehand template duplicate <template> <name>
```

- `<template>`: The template's name or ID.
- `<name>`: The copy's name.

Examples:

```sh
stagehand template duplicate Straight "Straight, Low" -p Shots.stagehand
```

### template rename

Rename a template.

```
stagehand template rename <template> <name>
```

- `<template>`: The template's name or ID.
- `<name>`: The new name.

Examples:

```sh
stagehand template rename Straight Centered -p Shots.stagehand
```

### template move

Move a template to another position in the list.

```
stagehand template move <template> --to <to>
```

New slides use the first template unless they're given another.

- `<template>`: The template's name or ID.
- `--to <to>`: The position, from 1.

Examples:

```sh
stagehand template move Tilted --to 1 -p Shots.stagehand
```

### template delete

Delete a template. Its slides move to the first one left.

```
stagehand template delete <template> [options]
```

- `<template>`: The template's name or ID.
- `-y, --yes`: Don't ask before deleting.

Examples:

```sh
stagehand template delete Zoomed --yes -p Shots.stagehand
```

### template placeholder

Set the text a template shows, and new slides made from it start with.

```
stagehand template placeholder <template> [options]
```

- `<template>`: The template's name or ID.
- `--primary <primary>`: The headline.
- `--secondary <secondary>`: The line under it.

Examples:

```sh
stagehand template placeholder Straight --primary "Your headline" -p Shots.stagehand
```

### template layout add

Add a layout for a device, blank or copied from another device's.

```
stagehand template layout add <template> <device> [options]
```

- `<template>`: The template's name or ID.
- `<device>`: The device. One of `iphone`, `duo-outer`, `duo-inner`, `ipad`, `mac`, `watch`.
- `--from <from>`: Copy this device's layout. Without it, the layout starts blank. One of `iphone`, `duo-outer`, `duo-inner`, `ipad`, `mac`, `watch`.

Examples:

```sh
stagehand template layout add Straight ipad --from iphone -p Shots.stagehand
```

### template layout remove

Remove a template's layout for a device.

```
stagehand template layout remove <template> <device> [options]
```

- `<template>`: The template's name or ID.
- `-y, --yes`: Don't ask before deleting.
- `<device>`: The device. One of `iphone`, `duo-outer`, `duo-inner`, `ipad`, `mac`, `watch`.

Examples:

```sh
stagehand template layout remove Straight watch --yes -p Shots.stagehand
```

### template element add

Add an extra text, device or image element.

```
stagehand template element add <template> <name> --kind <kind> [options]
```

It shows on every device the template has a layout for, or only on --device. Slides fill it with `stagehand slide content`.

- `<template>`: The template's name or ID.
- `<name>`: The element's name.
- `--kind <kind>`: What it is. One of `text`, `device`, `image`.
- `--device <device>`: Show it on this device only. One of `iphone`, `duo-outer`, `duo-inner`, `ipad`, `mac`, `watch`.

Examples:

```sh
stagehand template element add Straight Badge --kind text -p Shots.stagehand
stagehand template element add Straight "Second Phone" --kind device --device iphone -p Shots.stagehand
```

### template element remove

Remove an extra element from a template, and what slides put in it.

```
stagehand template element remove <template> <element> [options]
```

The standard elements can only be hidden.

- `<template>`: The template's name or ID.
- `<element>`: primary, secondary, device, or an extra element's name or ID.
- `-y, --yes`: Don't ask before deleting.

Examples:

```sh
stagehand template element remove Straight Badge --yes -p Shots.stagehand
```

### template element show

Show an element.

```
stagehand template element show <template> <element> [options]
```

- `<template>`: The template's name or ID.
- `<element>`: primary, secondary, device, or an extra element's name or ID.
- `--device <device>`: Only on this device. One of `iphone`, `duo-outer`, `duo-inner`, `ipad`, `mac`, `watch`.

Examples:

```sh
stagehand template element show Straight secondary --device watch -p Shots.stagehand
```

### template element hide

Hide an element.

```
stagehand template element hide <template> <element> [options]
```

- `<template>`: The template's name or ID.
- `<element>`: primary, secondary, device, or an extra element's name or ID.
- `--device <device>`: Only on this device. One of `iphone`, `duo-outer`, `duo-inner`, `ipad`, `mac`, `watch`.

Examples:

```sh
stagehand template element hide Straight secondary --device watch -p Shots.stagehand
```

### template element rename

Rename an extra element.

```
stagehand template element rename <template> <element> <name>
```

- `<template>`: The template's name or ID.
- `<element>`: primary, secondary, device, or an extra element's name or ID.
- `<name>`: The new name.

Examples:

```sh
stagehand template element rename Straight Badge "New Badge" -p Shots.stagehand
```

### template element text-style

Choose which text style an extra text element uses.

```
stagehand template element text-style <template> <element> <style>
```

- `<template>`: The template's name or ID.
- `<element>`: primary, secondary, device, or an extra element's name or ID.
- `<style>`: The text style. One of `primary`, `secondary`.

Examples:

```sh
stagehand template element text-style Straight Badge primary -p Shots.stagehand
```

### template place

Move or resize an element, on every slide that uses the template.

```
stagehand template place <template> <element> [options]
```

Layouts are per device, so this changes one device's. Pixels are of that device's first exported size.

- `<template>`: The template's name or ID.
- `<element>`: primary, secondary, device, or an extra element's name or ID.
- `--x <x>`: The anchor point's distance from the left, in pixels or as a percentage of the width.
- `--y <y>`: The anchor point's distance from the top, in pixels or as a percentage of the height.
- `--width <width>`: The element's width, in pixels or as a percentage of the image's. Its height follows.
- `--rotation <rotation>`: Degrees clockwise. Text doesn't rotate.
- `--anchor <anchor>`: The point of the element that --x and --y place, and that it grows from. One of `topLeading`, `top`, `topTrailing`, `leading`, `center`, `trailing`, `bottomLeading`, `bottom`, `bottomTrailing`.
- `--align <align>`: How text lines up in its box. One of `leading`, `center`, `trailing`.
- `--device <device>`: The device. Defaults to the first the template has a layout for. One of `iphone`, `duo-outer`, `duo-inner`, `ipad`, `mac`, `watch`.

Examples:

```sh
stagehand template place Straight device --y 62% --width 80% -p Shots.stagehand
stagehand template place Straight primary --anchor top --x 50% --y 160 --width 84% --align center --device ipad -p Shots.stagehand
stagehand template place Tilted device --rotation -12 -p Shots.stagehand
```

### template glow

Change the glow behind a template's device.

```
stagehand template glow <template> [options]
```

- `<template>`: The template's name or ID.
- `--color <color>`: A color's name, from `stagehand style show`.
- `--blur <blur>`: How soft it is, in pixels or as a percentage of the image's width.
- `--opacity <opacity>`: From 0 to 1.
- `--spread <spread>`: Its size, as a multiple of the device's.
- `--off`: Remove the glow.
- `--device <device>`: Only on this device. One of `iphone`, `duo-outer`, `duo-inner`, `ipad`, `mac`, `watch`.

Examples:

```sh
stagehand template glow Straight --color accent --blur 6% --opacity 0.7 -p Shots.stagehand
stagehand template glow Straight --off -p Shots.stagehand
```

### template bezel

Choose the bezel a template draws its device in.

```
stagehand template bezel <template> <bezel> [options]
```

`stagehand bezel list` shows every bezel's ID. The project keeps a copy of the one it uses.

- `<template>`: The template's name or ID.
- `<bezel>`: A bezel's ID, best (the library's best match), default (follow the library) or none.
- `--device <device>`: The device. Defaults to the bezel's, or the first the template has a layout for. One of `iphone`, `duo-outer`, `duo-inner`, `ipad`, `mac`, `watch`.
- `--element <element>`: The element: device, or an extra device element. Default: `device`.

Examples:

```sh
stagehand template bezel Straight phone-iphone-18-pro-max-silver-portrait -p Shots.stagehand
stagehand template bezel Straight best --device ipad -p Shots.stagehand
stagehand template bezel Straight none -p Shots.stagehand
```

## style

Change the template set's fonts, colors and background, and share it through the library.

### style show

Show the template set's colors, background and text styles.

```
stagehand style show
```

Examples:

```sh
stagehand style show -p Shots.stagehand
```

### style text

Change how primary or secondary text looks, on every template.

```
stagehand style text <role> [options]
```

Sizes are in pixels of the device's first exported size, or a percentage of its width. They're saved as fractions, so every size scales.

- `<role>`: The text style. One of `primary`, `secondary`.
- `--device <device>`: Change it on this device only. Without this, it changes on every device that doesn't have its own. One of `iphone`, `duo-outer`, `duo-inner`, `ipad`, `mac`, `watch`.
- `--revert`: Go back to the shared value on --device.
- `--font <font>`: A font's PostScript name (see `stagehand style font available`), or system-regular, system-medium, system-bold or system-heavy.
- `--size <size>`: The size, in pixels or as a percentage of the image's width.
- `--color <color>`: A color's name, from `stagehand style show`.
- `--case <case>`: The letter case. One of `asWritten`, `uppercase`, `lowercase`.
- `--tracking <tracking>`: Extra space between letters, as a fraction of the size.
- `--line-spacing <line-spacing>`: Extra space between lines, as a fraction of the size. 0 is the font's own.

Examples:

```sh
stagehand style text primary --font system-heavy --size 120 --color accent -p Shots.stagehand
stagehand style text secondary --size 4.5% --case asWritten --line-spacing 0.1 -p Shots.stagehand
stagehand style text primary --size 60 --device watch -p Shots.stagehand
stagehand style text primary --revert --device watch -p Shots.stagehand
```

### style color

Set, add or remove a named color.

```
stagehand style color <name> [<hex>] [options]
```

Text, backgrounds and glows use colors by name, so changing one changes everything that uses it.

- `<name>`: The color's name.
- `<hex>`: The color, like #FF9F40.
- `--remove`: Remove it. A color that's in use can't be removed.

Examples:

```sh
stagehand style color accent "#FF9F40" -p Shots.stagehand
stagehand style color badge --remove -p Shots.stagehand
```

### style background

Change the background to a color or a gradient of named colors.

```
stagehand style background [<colors>] [options]
```

- `--device <device>`: Change it on this device only. Without this, it changes on every device that doesn't have its own. One of `iphone`, `duo-outer`, `duo-inner`, `ipad`, `mac`, `watch`.
- `--revert`: Go back to the shared value on --device.
- `<colors>`: One color's name, or two or more for a gradient.
- `--angle <angle>`: A linear gradient's angle in degrees. 0 runs top to bottom. Default: `0.0`.
- `--radial`: Make the gradient radial.
- `--center-x <center-x>`: A radial gradient's center, from the left. Default: `Length(value: 50.0, isPercentage: true)`.
- `--center-y <center-y>`: A radial gradient's center, from the top. Default: `Length(value: 50.0, isPercentage: true)`.
- `--radius <radius>`: A radial gradient's radius, in pixels or as a percentage of the width. Default: `Length(value: 100.0, isPercentage: true)`.

Examples:

```sh
stagehand style background background -p Shots.stagehand
stagehand style background background backgroundEnd --angle 30 -p Shots.stagehand
stagehand style background glow background --radial --center-x 50% --center-y 40% --radius 90% -p Shots.stagehand
```

### style font available

List the fonts installed on this Mac, by PostScript name.

```
stagehand style font available [options]
```

- `--matching <matching>`: Only fonts whose name contains this.

Examples:

```sh
stagehand style font available --matching avenir
```

### style font add

Embed font files in the project.

```
stagehand style font add <files> ...
```

Then use one with `stagehand style text --font`. A font that's installed doesn't need this: using it embeds it.

- `<files>`: The font files.

Examples:

```sh
stagehand style font add Fonts/Brand-Bold.otf -p Shots.stagehand
```

### style font remove

Remove an embedded font file.

```
stagehand style font remove <file>
```

- `<file>`: The file's name, from `stagehand style show`.

Examples:

```sh
stagehand style font remove Brand-Bold.otf -p Shots.stagehand
```

### style rename

Rename the template set.

```
stagehand style rename <name>
```

- `<name>`: The new name.

Examples:

```sh
stagehand style rename "My Look" -p Shots.stagehand
```

### style new

Make a template set file, to design without an app.

```
stagehand style new <path> [options]
```

- `<path>`: Where to save it, ending in .stagehandstyle.
- `--starter <starter>`: The built-in template set to start from: darkGlow, lightClean, boldColor. Default: `darkGlow`.

Examples:

```sh
stagehand style new "My Look.stagehandstyle" --starter lightClean
```

### style save

Save the template set to the library, for other projects.

```
stagehand style save [options]
```

Saves a new version of the library template set this one came from, or a new one with --as-new.

- `--as-new`: Save it as a new template set.

Examples:

```sh
stagehand style save -p Shots.stagehand
stagehand style save --as-new -p Shots.stagehand
```

### style check

See whether the library has a newer version of the project's template set.

```
stagehand style check
```

Examples:

```sh
stagehand style check -p Shots.stagehand
```

### style merge

Bring in the library's newer version, keeping this project's own changes.

```
stagehand style merge [options]
```

When both changed the same thing, nothing is merged until you choose: the error lists every conflict's path. Use --take library or --take project for all of them, and --library-path for the ones to take from the library.

- `--take <take>`: Whose value to keep where both changed. One of `project`, `library`.
- `--library-path <library-path>`: A conflict to take from the library. Repeat it for more.

Examples:

```sh
stagehand style merge -p Shots.stagehand
stagehand style merge --take project -p Shots.stagehand
stagehand style merge --take project --library-path primary.size.base -p Shots.stagehand
```

## capture

Bring in the raw screenshots slides show: import them, or run an app's screenshot tests.

### capture list

List the project's captures, and the slides that show them.

```
stagehand capture list
```

Examples:

```sh
stagehand capture list -p Shots.stagehand
```

### capture import

Import screenshots, from files or folders.

```
stagehand capture import <paths> ... [options]
```

The device comes from each image's size. The capture key comes from its file name ("Read the Land.png" is read-the-land), or from --slide. If any file can't be used, nothing is imported.

- `<paths>`: Image files, or folders of them.
- `--slide <slide>`: Import them as this slide's captures, one per device.
- `--locale <locale>`: The language they're in. Defaults to the source language.

Examples:

```sh
stagehand capture import Screenshots/ -p Shots.stagehand
stagehand capture import iphone.png ipad.png --slide 1 -p Shots.stagehand
stagehand capture import Screenshots/de/ --locale de-DE -p Shots.stagehand
```

### capture remove

Remove a capture.

```
stagehand capture remove <key> [options]
```

- `<key>`: The capture key, from `stagehand capture list`.
- `--device <device>`: The device. Defaults to the project's first. One of `iphone`, `duo-outer`, `duo-inner`, `ipad`, `mac`, `watch`.
- `--locale <locale>`: The language. Defaults to the source language.
- `-y, --yes`: Don't ask before deleting.

Examples:

```sh
stagehand capture remove read-the-land --device ipad --yes -p Shots.stagehand
```

### capture undo-quirk

Undo a fix for a simulator bug that the capture's runtime doesn't have anymore.

```
stagehand capture undo-quirk <key> <quirk> [options]
```

The capture kit corrects known bugs, like the iPhone Duo's upside-down inner display. `stagehand capture list --json` lists the fixes to check on each capture. Draw the slide, and undo the fix if the capture is wrong.

- `<key>`: The capture key, from `stagehand capture list`.
- `--device <device>`: The device. Defaults to the project's first. One of `iphone`, `duo-outer`, `duo-inner`, `ipad`, `mac`, `watch`.
- `--locale <locale>`: The language. Defaults to the source language.
- `<quirk>`: The fix's ID.

Examples:

```sh
stagehand capture undo-quirk map duo-inner-rotated-180 --device duo-inner -p Shots.stagehand
```

### capture schemes

List an Xcode project's schemes, and the test targets each one runs.

```
stagehand capture schemes <path>
```

- `<path>`: The .xcodeproj or .xcworkspace, or the folder it's in.

Examples:

```sh
stagehand capture schemes ~/Developer/TrekPoint
stagehand capture schemes ~/Developer/TrekPoint/TrekPoint.xcodeproj --json
```

### capture simulators

List the simulators a device's captures can run on.

```
stagehand capture simulators [options]
```

These are Xcode's device types and the systems they run. Stagehand makes its own simulators from them, named "Stagehand …", and never touches yours.

- `--device <device>`: Only this device's. One of `iphone`, `duo-outer`, `duo-inner`, `ipad`, `mac`, `watch`.
- `--developer-dir <path>`: Another Xcode's developer directory.

Examples:

```sh
stagehand capture simulators --device iphone
stagehand capture simulators --device ipad --json
```

### capture link

Link the project to an app's Xcode project, so its screenshot tests can run.

```
stagehand capture link [options]
```

With no options, it shows the link. A scheme with one test target needs no --test-target. Each device needs a simulator: pick one whose screenshots are the size you export, like a Pro Max for the 6.9-inch iPhone.

- `--xcode <path>`: The app's .xcodeproj or .xcworkspace, or the folder it's in.
- `--scheme <scheme>`: The scheme that builds the screenshot tests.
- `--test-target <test-target>`: The test target with the screenshot tests. Only these tests run.
- `--platform <platform>`: Set --scheme and --test-target for this platform only. An empty --scheme goes back to the shared one. One of `watch`, `mac`.
- `--simulator <device=type[@version]>`: A device's simulator, from `stagehand capture simulators`. The newest system is used unless one follows an @. Repeat it for each device.
- `--developer-dir <device=path>`: Another Xcode for a device's simulator, like a beta's Contents/Developer folder. Repeat it for each device.
- `--status-bar`: Show 9:41 and full bars. Turn it off when the app hides the status bar itself.
- `--no-status-bar`: Show 9:41 and full bars. Turn it off when the app hides the status bar itself.
- `--unlink`: Remove the link. Captures stay.

Examples:

```sh
stagehand capture link --xcode ~/Developer/TrekPoint --scheme TrekPointScreenshots --simulator "iphone=iPhone 17 Pro Max" --simulator "ipad=iPad Pro 13-inch (M5)" -p Shots.stagehand
stagehand capture link --simulator "iphone=iPhone 17 Pro Max@27.1" -p Shots.stagehand
stagehand capture link --platform watch --scheme WatchScreenshots -p Shots.stagehand
stagehand capture link -p Shots.stagehand
```

### capture run

Run the linked app's screenshot tests, and import what they capture.

```
stagehand capture run [options]
```

It builds once, then runs the tests on Stagehand's own simulators, once per device and language, which takes minutes. Each device's captures are saved as soon as they're in, so stopping it (Ctrl-C) keeps what's finished. Progress goes to standard error: as text, or with --json as one JSON object per line.

An iPhone Duo has to be unfolded by a person, so without a terminal its inner display is skipped. Run one at a time, here or in the app.

- `--device <device>`: Only this device. Repeat it for more. One of `iphone`, `duo-outer`, `duo-inner`, `ipad`, `mac`, `watch`.
- `--locale <locale>`: Only this language. Repeat it for more.
- `--slide <slide>`: Only the tests that took this slide's captures before. Repeat it for more.
- `--verbose`: Show xcodebuild's output too, on standard error.

Examples:

```sh
stagehand capture run -p Shots.stagehand
stagehand capture run --device iphone --locale de-DE -p Shots.stagehand
stagehand capture run --slide 2 --device ipad -p Shots.stagehand
```

## strings

Translate slides' text through a String Catalog.

### strings export

Write every slide's text as a String Catalog (.xcstrings).

```
stagehand strings export -o, --output <file>
```

- `-o, --output <file>`: The file to write, ending in .xcstrings.

Examples:

```sh
stagehand strings export -p Shots.stagehand -o Marketing.xcstrings
```

### strings import

Read slides' text from a String Catalog.

```
stagehand strings import <file>
```

Text is matched to slides by title, so don't rename slides between exporting and importing.

- `<file>`: The String Catalog.

Examples:

```sh
stagehand strings import Marketing.xcstrings -p Shots.stagehand
```

## library

Look at the library's template sets, which new projects start from.

### library list

List the library's template sets, and where the library is.

```
stagehand library list
```

Save a project's template set to it with `stagehand style save`, and start from one with `stagehand project new --template-set`.

Examples:

```sh
stagehand library list
```

## bezel

Manage the library's device bezels.

### bezel list

List the library's bezels.

```
stagehand bezel list [options]
```

- `--device <device>`: Only this device's. One of `iphone`, `duo-outer`, `duo-inner`, `ipad`, `mac`, `watch`.

Examples:

```sh
stagehand bezel list
stagehand bezel list --device iphone --json
```

### bezel import

Import a bezel from a PNG with a transparent screen.

```
stagehand bezel import <file> --device <device> [options]
```

Stagehand finds the screen in the image. The same image again changes nothing.

- `<file>`: The PNG.
- `--device <device>`: The device it's for. One of `iphone`, `duo-outer`, `duo-inner`, `ipad`, `mac`, `watch`.
- `--model <model>`: The model's name. Defaults to the file's.
- `--color <color>`: The color's name.

Examples:

```sh
stagehand bezel import "iPhone 17 Pro - Silver.png" --device iphone --model "iPhone 17 Pro" --color Silver
```

### bezel remove

Remove a bezel from the library.

```
stagehand bezel remove <bezel> [options]
```

Projects keep the bezels they've pinned, since they hold copies of their own.

- `-y, --yes`: Don't ask before deleting.
- `<bezel>`: The bezel's ID or name.

Examples:

```sh
stagehand bezel remove phone-iphone-17-pro-silver --yes
```

### bezel default

Choose the bezel templates on Library Default use for a device.

```
stagehand bezel default <device> [<bezel>] [options]
```

- `<device>`: The device. One of `iphone`, `duo-outer`, `duo-inner`, `ipad`, `mac`, `watch`.
- `<bezel>`: The bezel's ID or name.
- `--clear`: Have no default, so the closest screen shape is used.

Examples:

```sh
stagehand bezel default iphone "iPhone 17 Pro Silver"
stagehand bezel default iphone --clear
```

### bezel available

List the bezels Apple offers, and which are installed.

```
stagehand bezel available [options]
```

They come from Apple Design Resources, so this needs the internet.

- `--device <device>`: Only this device's. One of `iphone`, `duo-outer`, `duo-inner`, `ipad`, `mac`, `watch`.

Examples:

```sh
stagehand bezel available
stagehand bezel available --device ipad
```

### bezel install

Download one of Apple's bezel sets, and install it once a person agrees to its license.

```
stagehand bezel install <product>
```

Only a person can agree to Apple's license, so this needs a terminal: it shows the license and waits for them to type agree. There's no option to skip that. Downloads are 7 MB to 450 MB.

- `<product>`: The product, from `stagehand bezel available`.

Examples:

```sh
stagehand bezel install "iPhone 17"
```

## batch

Make many edits as one: either all of them are saved, or none.

```
stagehand batch <file>
```

Each line is a command without `stagehand` and without --project, written as in a shell or as a JSON array of arguments. Blank lines and lines starting with # are skipped. It's much faster than separate commands, and one undo step when the project is open in the app.

- `<file>`: A file of commands, or - to read standard input.

Examples:

```sh
stagehand batch edits.txt -p Shots.stagehand
stagehand batch - -p Shots.stagehand

edits.txt:
slide add --title "Read the Land" --primary "Read the land"
["slide", "text", "1", "--secondary", "Topo maps with every trail"]
style color accent "#FF9F40"
```

## render

Draw a slide, a template or every slide to one image, to check your work.

### render slide

Draw one slide on one device.

```
stagehand render slide <slide> -o, --output <file> [options]
```

- `-o, --output <file>`: The PNG to write.
- `--width <width>`: The image's width in pixels. Defaults to the full size for a slide or template, and 320 per slide for a sheet.
- `<slide>`: The slide's number, title, slug or ID.
- `--device <device>`: The device to draw it on. Defaults to the project's first. One of `iphone`, `duo-outer`, `duo-inner`, `ipad`, `mac`, `watch`.
- `--locale <locale>`: The language to draw it in. Defaults to the source language.

Examples:

```sh
stagehand render slide 1 -p Shots.stagehand -o slide.png --width 600
stagehand render slide "Read the Land" -p Shots.stagehand --device ipad --locale de -o slide.png
```

### render template

Draw a template with its placeholder text.

```
stagehand render template <template> -o, --output <file> [options]
```

- `-o, --output <file>`: The PNG to write.
- `--width <width>`: The image's width in pixels. Defaults to the full size for a slide or template, and 320 per slide for a sheet.
- `<template>`: The template's name or ID.
- `--device <device>`: The device to draw it on. Defaults to the project's first. One of `iphone`, `duo-outer`, `duo-inner`, `ipad`, `mac`, `watch`.

Examples:

```sh
stagehand render template Straight -p Shots.stagehand -o template.png --width 600
```

### render sheet

Draw every slide in one image: a row per size, in order.

```
stagehand render sheet -o, --output <file> [options]
```

The JSON output lists what's in each row, left to right.

- `-o, --output <file>`: The PNG to write.
- `--width <width>`: The image's width in pixels. Defaults to the full size for a slide or template, and 320 per slide for a sheet.
- `--device <device>`: Only this device. Repeat it for more. One of `iphone`, `duo-outer`, `duo-inner`, `ipad`, `mac`, `watch`.
- `--locale <locale>`: The language to draw in. Defaults to the source language.
- `--page <page>`: A custom product page, instead of the main lineup.

Examples:

```sh
stagehand render sheet -p Shots.stagehand -o sheet.png
stagehand render sheet -p Shots.stagehand --device iphone --locale de -o sheet.png --width 240
```

## export

Export the finished screenshots, at every size the project includes.

```
stagehand export -o, --output <folder> [options]
```

Writes <language>/<size>/<number>-<slide>.png, inside a folder of its own for each custom product page. Files already there with the same names are replaced; others are left alone.

- `-o, --output <folder>`: The folder to export into.
- `--slide <slide>`: Only this slide. Repeat it for more.
- `--device <device>`: Only this device. Repeat it for more. One of `iphone`, `duo-outer`, `duo-inner`, `ipad`, `mac`, `watch`.
- `--locale <locale>`: Only this language. Repeat it for more.
- `--allow-errors`: Export even when validation finds errors, like a slide with no capture.

Examples:

```sh
stagehand export -p Shots.stagehand -o Export
stagehand export -p Shots.stagehand -o Export --device iphone --locale en-US --slide 1
```

## upload

See what an upload to App Store Connect would change. Uploading itself happens in the app.

### upload plan

Compare a fresh export with App Store Connect, changing nothing there.

```
stagehand upload plan [options]
```

It uses the API key from the app's Settings and the project's bundle identifier (`project set --bundle-id`). To upload, a person uses File › Upload to App Store Connect… in the app.

- `--keep-order`: Plan for keeping App Store Connect's order, with new screenshots at the end.

Examples:

```sh
stagehand upload plan -p Shots.stagehand
stagehand upload plan --keep-order --json -p Shots.stagehand
```

## docs

Read the guides. Agents: start with `stagehand docs agent`.

```
stagehand docs [<topic>]
```

- `<topic>`: The guide to read. Leave it out to list them.

Examples:

```sh
stagehand docs
stagehand docs agent
stagehand docs recipes
```

## doctor

Check that Stagehand can find its library and draw.

```
stagehand doctor
```

Examples:

```sh
stagehand doctor
stagehand doctor --json
```
