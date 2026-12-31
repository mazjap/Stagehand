# Troubleshooting

## "No project was given, and there's none in this folder"

Pass `-p <path>`, set `STAGEHAND_PROJECT`, or run the command in the project's folder.

## "command not found: stagehand"

Install it from **Stagehand › Install Command Line Tool…**, and add `~/.local/bin` to your `PATH`. For zsh, put this in `~/.zshrc`:

```sh
export PATH="$HOME/.local/bin:$PATH"
```

For fish, run `fish_add_path ~/.local/bin` once. If the app has moved since, install it again.

## The upload plan replaces screenshots that didn't change

A glow is drawn on the graphics processor, which can round a few pixels differently each time. App Store Connect's copy then has another checksum, so the plan lists it as new. It's safe, just not needed.

## The command and the app show different libraries

`stagehand doctor` prints the library it's using. A command built from the source with `swift run` has no iCloud access, so it uses a local library. Use the command that comes with the app, or pass `--library <folder>`.

## "Stagehand is open, but didn't answer"

The app is running but can't say which documents it has open, so the command won't write underneath it. It may be an older version from before the command existed, or stuck. Quit it and run the command again.

## The first command is slow

iCloud may have moved the library's files off this Mac, and they're downloaded when they're needed.

## Devices are drawn as plain frames

The library has no bezel for that device. `stagehand doctor` lists which ones are missing.

## A slide shows a gray placeholder

There's no capture with its key for that device. Compare the two:

```sh
stagehand slide show 1
stagehand capture list
```

Then import one, or point the slide at another key with `slide capture-key`.

## An imported screenshot is refused

Its size isn't one of the device sizes in `stagehand target list`. Use the full-size screenshot, with no scaling or cropping.

## A capture run fails

- **"The … scheme doesn't test …":** the link's scheme doesn't include the screenshot tests. `stagehand capture schemes <project>` shows which one does; change it with `stagehand capture link --scheme`.
- **"The screenshot tests didn't build":** the message starts with the build's errors. A package macro that "must be enabled before it can be used" has to be trusted by a person, by building the app once in Xcode.
- **"No capture came back for this cell":** the test failed, or its capture has another name. The message has the test's failure when there was one, and `capture list` shows the names that did come back.
- **"… has no simulator":** choose one with `stagehand capture link --simulator`.

Run one capture run at a time: two at once can crash the simulators.

## Text is in the wrong font

Drawing never fails for a missing font; it uses another. Set it again with `stagehand style text --font`, which checks that the font exists.

## A device didn't change when the others did

It has its own value, and the command warned about it. Change it with `--device`, or go back to the shared value with `--revert --device <device>`.
