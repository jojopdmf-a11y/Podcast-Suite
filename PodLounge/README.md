# Pod Lounge

Pod Lounge is the project home for Stripper, Fixer, Trimmer, and Limiter. This build is a native macOS shell plus a self-contained project folder. The four cards open inside the same window. Limiter hosts the real PodLeveler UI and can save a leveled file into TheValet. Stripper, Fixer, and Trimmer do not process audio, and nothing here launches the other apps.

Placeholder names (Stripper, Fixer, Trimmer, Limiter) are fine until the tools are connected.

## Project folder

A project is a directory ending in `.podlounge`:

```
ShowName.podlounge/
  ShowName.json                 project info, formatVersion 1, written atomically
  theValet/originals/<name>.<ext>  imported copies, readable file name, id stays a UUID
  theValet/results/<name>.<ext>    Limiter results, same naming; " 2", " 3" on collisions
  workspaces/limiter.json       Limiter preset, meters, and output choices
  workspaces/*.json             other cards stay empty stubs; the project file holds notes
  recovery/                     reserved for future long recordings
```

The project info file is named after the folder: `ShowName.podlounge/ShowName.json`. That file is the source of truth. Media references are package-relative paths (`theValet/originals/Morning Show.wav`), never absolute paths and never `..`. New imports and Limiter results are stored under the sanitized display name. A second file with the same name gets " 2", " 3", and so on. Asset ids stay UUIDs. Older projects whose audio files are still named with those UUIDs open unchanged; nothing renames them. A project that already has a `depot/` folder keeps using it. Lounge does not rename or delete that folder. The file you picked is only read.

An older project that still has `manifest.json` opens as before. Opening it does not rename or delete anything. The next Save writes `ShowName.json`, reads it back to confirm the same format version, and only then removes `manifest.json`. If that Save fails, `manifest.json` stays and the project still opens. A folder renamed in Finder still opens from the old info file; Save writes the new name and then removes the old one. Save never deletes any other JSON file, and it never changes files inside `theValet`, `depot`, `recovery`, or `workspaces`.

**Save Project** updates the project info file (name, notes, selection) and `workspaces/limiter.json` with a temp file and rename. It does not rewrite TheValet audio and it does not make another copy.

**Save As** copies the folder once, then writes `<NewName>.json` on the copy and removes the old info file from the copy only. The original folder is left as it was. Moving the folder does not break the relative paths.

**Export to TheValet** in the Limiter workspace writes a new file into `theValet/results` (`producedBy` is `limiter`). An older project that still uses `depot/results` keeps writing there. The TheValet selection stays on the file you were leveling. The TheValet file you leveled is not modified. Export does not write a second project file. A recovered take moved into TheValet is recorded in `<Name>.json`.

Opening a newer `formatVersion`, a broken project file, or a path that escapes the folder fails and leaves the folder untouched. A missing TheValet file stays listed as missing. Save does not recreate it.

## Future Fixer recording

When Fixer can record, the user stays in Fixer until they press Stop. Lounge navigation — Back to Lounge, switching cards, New, Open, Save — must never stop or discard a take. This build has no recorder. The Fixer screen only says that the rule exists; it does not pretend a take is in progress.

## Build

Requires macOS 14 or newer and the command-line developer tools.

```bash
cd PodLounge/app
swift test
SKIP_REVEAL=1 ./scripts/build_app.sh
```

The app bundle is `PodLounge/dist/PodLounge.app` (not committed). Launch it from Finder when you want the window. Bundle id: `com.cougarcalc.podlounge`.

## What is not in this build

- No Stripper, Fixer, or Trimmer engines. Limiter is the real PodLeveler, including its playback.
- No recording. Fixer still does not record.
- TheValet length is read from the file header when AudioToolbox can do that; otherwise the row shows an em dash
- No licensing or shipping packaging
