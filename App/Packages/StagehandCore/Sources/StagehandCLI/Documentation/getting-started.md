# Getting started

This makes a project with two slides and exports it.

## 0. Install it

In Stagehand, choose **Stagehand › Install Command Line Tool…**. It adds a small script, `~/.local/bin/stagehand`, that runs the app's own command. If your shell can't find it, add `~/.local/bin` to your `PATH`.

Without installing, the app's executable is the same command:

```sh
/Applications/Stagehand.app/Contents/MacOS/Stagehand --stagehand-cli docs
```

## 1. Check that it works

```sh
stagehand doctor
```

It shows which library the command uses and that it can draw. The library holds template sets and device bezels, and it's the app's own.

## 2. Make a project

```sh
stagehand project new Shots.stagehand --name "My App" --device iphone --device ipad --starter lightClean
```

There are three starters (`darkGlow`, `lightClean` and `boldColor`). Use `--template-set <name>` for one of your own from the library, or `--blank` to design from scratch.

The commands below find the project by themselves, because it's the only one in the folder.

## 3. Add slides

```sh
stagehand slide add --title "Read the Land" --primary "Read the land" --secondary "Topo maps with every trail"
stagehand slide add --title "Go Offline" --primary "No signal? No problem" --template Tilted
stagehand slide list
```

The title names the exported file and the slide's capture key (`read-the-land`). It isn't drawn.

## 4. Import screenshots

Name each file after its slide, and put each device's in a folder of its own or give the slide directly:

```sh
stagehand capture import Screenshots/iPhone Screenshots/iPad
stagehand capture import ipad-map.png --slide "Read the Land"
```

Stagehand knows the device from the image's size, so screenshots have to be full size, straight from the device or simulator.

## 5. Look

```sh
stagehand render sheet -o sheet.png
stagehand project validate
```

## 6. Export

```sh
stagehand export -o Export
```

You get `Export/<language>/<size>/<number>-<slide>.png`, ready for App Store Connect.

Next: `stagehand docs concepts` explains how it fits together, and `stagehand docs recipes` has common jobs.
