# Recipes

## Move something on every slide

Change the template. It's per device, so do each one:

```sh
stagehand template show Straight
stagehand template place Straight device --y 62% --width 80% --device iphone
stagehand template place Straight device --y 60% --width 70% --device ipad
stagehand render template Straight -o template.png --width 600
```

## Fix a headline that runs into the text under it

`slide show --resolved` lists it under `overlaps`. Shorten the text, make its box wider, make it smaller, or move what's below:

```sh
stagehand slide show 1 --resolved --device ipad
stagehand template place Straight primary --width 90% --device ipad
stagehand style text primary --size 5% --device ipad
stagehand template place Straight secondary --y 18% --device ipad
```

## Restyle everything

```sh
stagehand style show
stagehand style color accent "#FF9F40"
stagehand style background background backgroundEnd --angle 30
stagehand style text primary --font system-heavy --size 120 --color accent
```

For another font, find its PostScript name first:

```sh
stagehand style font available --matching avenir
stagehand style text primary --font AvenirNext-Heavy
```

## Add a device

```sh
stagehand device add ipad
stagehand template list
stagehand template layout add Straight ipad --from iphone
stagehand template show Straight --device ipad
stagehand render sheet -o ipad.png --device ipad
```

A layout copied from another device needs adjusting, since the shapes differ.

## Translate

One language at a time:

```sh
stagehand locale add de-DE
stagehand slide text "Read the Land" --primary "Lies das Land" --secondary "Karten mit jedem Weg" --locale de-DE
stagehand capture import Screenshots/de --locale de-DE
stagehand render sheet -o de.png --locale de-DE
```

Or with a String Catalog, which Xcode and translators can edit:

```sh
stagehand strings export -o Marketing.xcstrings
stagehand strings import Marketing.xcstrings
```

## Make many edits at once

Write one command per line, without `stagehand`:

```
# edits.txt
slide add --title "Read the Land" --primary "Read the land"
slide add --title "Go Offline" --primary "No signal? No problem"
["slide", "text", "Go Offline", "--secondary", "A line with \"quotes\""]
style color accent "#FF9F40"
```

```sh
stagehand batch edits.txt --dry-run
stagehand batch edits.txt
```

If any line fails, nothing is saved, and the error says which line it was.

## Show a different screenshot on one device

```sh
stagehand slide capture-key "Read the Land" map-wide --device ipad
```

## Leave a slide out on one device

```sh
stagehand slide off "Go Offline" --device watch
```

## Make a custom product page

```sh
stagehand page add Hikers
stagehand page move-slide Hikers "Go Offline" --to 1
stagehand page remove-slide Hikers "Read the Land"
stagehand render sheet -o hikers.png --page Hikers
```

## Use one look in several apps

```sh
stagehand style rename "House Style"
stagehand style save
stagehand project new Other.stagehand --template-set "House Style"
```

Later, after saving a newer version from either project:

```sh
stagehand style check
stagehand style merge
```

To start another app's project with the same slides too:

```sh
stagehand project derive Other.stagehand --slides
```
