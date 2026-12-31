# Using the `stagehand` command

The command documents itself, at the version that's installed. Read these before guessing:

```sh
stagehand docs agent
stagehand docs recipes
stagehand docs reference
```

Every command also takes `--help`.

## The loop

1. **Look:** `project show`, `slide list` and `template show` say what's there.
2. **Change** the most general thing that does the job: the template set's style, then a template, then a slide's shared value, then one device's own value (`--device`). Detach a slide's element only when no template can do it.
3. **Check:** `slide show <slide> --resolved --json` for each device and language you changed (read `overlaps`, `lineCount` and `flags`), then look at `render sheet`. `project validate` exits with 4 when there are problems.

```sh
stagehand project show --json
stagehand style color accent "#FF9F40"
stagehand slide show 1 --resolved --device ipad --json
stagehand render sheet -o sheet.png
stagehand project validate
```

Put related edits in one `stagehand batch`: they're saved together or not at all, and they're one undo step for the person.

## Setting up captures

```sh
stagehand capture schemes ~/Developer/MyApp
stagehand capture simulators --device iphone
stagehand capture link --xcode ~/Developer/MyApp --scheme MyAppScreenshots --simulator "iphone=iPhone 17 Pro Max"
stagehand capture run --device iphone
stagehand capture list
```

A capture's key is the name its test gives it. If a slide stays empty, compare `capture list` with the slide's key and set it with `slide capture-key`. A run takes minutes and builds the app, so run it in the background, one at a time.

## What to leave to a person

- **Exit status 6** (`needs_person`): agreeing to Apple's bezel license, unfolding the iPhone Duo's simulator, or adding an API key. Say what's needed and the exact command, then stop. Never drive the prompt with a script.
- **Uploading.** `stagehand upload plan` only compares. A person uploads, in the app.
- **Deleting.** `--yes` is for when you were asked to delete that thing.
