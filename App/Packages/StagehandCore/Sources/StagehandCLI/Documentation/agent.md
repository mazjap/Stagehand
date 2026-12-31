# Start here (for agents)

`stagehand` makes App Store screenshots: marketing text and a device around an app's raw screenshots, at every size App Store Connect asks for. It edits the same `.stagehand` projects as the Stagehand app.

## The model

- A **project** has **devices** (`iphone`, `ipad`, `duo-outer`, `duo-inner`, `mac`, `watch`), **sizes** to export, **languages**, a **template set** and **slides**.
- A **template** places everything (headline, line under it, device), separately on each device. Slides follow their template, so **fix a layout in the template, not on each slide**.
- A **slide** has text, a template and a **capture key**. It shows the capture stored under that key for each device and language.
- Values are **shared by every device** until one gets its own. Without `--device` you change the shared value; with it, only that device.

`stagehand docs concepts` has the details.

## From nothing to finished

```sh
stagehand doctor
stagehand project new Shots.stagehand --name "My App" --device iphone --device ipad --starter darkGlow
stagehand slide add --title "Read the Land" --primary "Read the land" --secondary "Topo maps with every trail"
stagehand capture import Screenshots/
stagehand project validate
stagehand render sheet -o sheet.png
stagehand export -o Export
```

Commands use the only project in the current folder. Elsewhere, pass `-p <path>` or set `STAGEHAND_PROJECT`.

## Check your work

1. `stagehand slide show 1 --resolved --json` gives every element's frame in pixels, how many lines its text takes, what overlaps, and every problem. Read `overlaps` after changing text: a headline that wraps to one more line grows into what's under it.
2. `stagehand render sheet -o sheet.png` draws every slide in one image. Look at it before you say you're done.
3. `stagehand project validate` exits with 4 when something's wrong.

Check each device and each language, not just the first: text is longer in German, and layouts are per device.

4. Read the warnings. A new slide starts with its template's sample text, so `slide add` without `--secondary` leaves “A line about what this screen shows” on it until you set it.

## Working well

- Add `--json` to any command. You get `{schemaVersion, ok, data, warnings, error}` on standard output. Read `warnings`.
- Branch on the exit status: 0 worked, 1 failed, 3 not found or ambiguous, 4 invalid, 5 the document changed, 6 a person has to do this, 64 bad arguments. `error.hint` says what to do next.
- Name slides by number, title, slug or ID, and templates by name or ID. Numbers change when slides move, so use titles or IDs in scripts.
- `--dry-run` shows what an edit would change.
- For more than a few edits, use `stagehand batch`: it's one save, and nothing is saved if any line fails.
- The project can be open in the app. Your changes show up there right away, each command as one undo step, and you see the user's unsaved changes. Exit status 5 means they were changing it at the same time: run the command again.
- `stagehand capture run` runs the linked app's screenshot tests and takes minutes, so run it in the background if you can. With `--json`, its progress is one JSON object per line on standard error.
- Never edit the files inside a `.stagehand` package yourself.

## What needs a person

Exit status 6 means a step is a person's to do. Ask them, and don't look for a way around it. That's agreeing to the license on Apple's bezels (`bezel install`) and unfolding the iPhone Duo's simulator (`capture run`). Uploading to App Store Connect happens in the app, and so does entering API keys. Deleting needs `--yes`: only pass it when you were asked to delete.

## More

`stagehand docs` lists the guides, `stagehand docs reference` has every command, and `--help` works on all of them.
