# Output and exit statuses

## For people

Results go to standard output. Warnings, errors, hints and progress go to standard error.

## For scripts

With `--json`, a command prints one JSON object to standard output, whether it works or not:

```json
{
  "schemaVersion": 1,
  "ok": false,
  "data": null,
  "warnings": [],
  "error": {
    "code": "not_found",
    "message": "There's no slide called “Map”.",
    "hint": "There's Read the Land, Go Offline."
  }
}
```

- `data` depends on the command. Commands that edit always add `changes` (what differs in the document), `saved`, and `openInApp` (the change was made in the app, which saves the file).
- `warnings` are worth reading: the command worked, but something may not be what you wanted.
- `hint` can be `null`.
- `project validate` prints its `data` even when it exits with 4.

New keys can appear at any time. Removing or renaming one changes `schemaVersion`.

`capture run --json` also reports its progress, on standard error, as one object per line. Each has an `event`: `building`, `preparing`, `capturing`, `saved` (with how many `captures`), `failed`, and with `--verbose`, `log`.

## Exit statuses

| Status | `error.code` | What to do |
|---|---|---|
| 0 | | It worked. |
| 1 | `failed` | Read the message. |
| 3 | `not_found` | Check the name. The hint lists what there is. When a name matches more than one, use an ID. |
| 4 | `invalid` | The change isn't allowed, or validation found errors. |
| 5 | `conflict` | The document kept changing. Nothing was saved. Run the command again. |
| 6 | `needs_person` | Ask a person to do it. |
| 64 | `usage` | Check the arguments with `--help`. |

These numbers never change.

## The layout report

`slide show --resolved --json` has one entry per device under `data.resolved`:

- `canvas`: the image's size in pixels.
- `elements`: each element's `name`, `frame` (from the top left), whether it's `insideCanvas`, and for text its `text`, `fontSize` and `lines`. A device often runs off the bottom on purpose.
- `overlaps`: pairs of names where text runs over something else. Some designs mean to; most don't.
- `flags`: what's missing, like a capture or a translation.
