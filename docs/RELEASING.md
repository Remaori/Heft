# Releasing a new version of Heft

A checklist, in order. Nothing is public until the last step: a tag only creates a
**draft** release that nobody else can see.

## 1. Version and notes

- In `CMakeLists.txt`, bump `project(Heft VERSION x.y.z ...)`.
- In [`CHANGELOG.md`](../CHANGELOG.md), move the notes under **Unreleased** to a new
  `## x.y.z` section and leave "Unreleased" with "Nothing yet.". Write them for people
  who use the plugin: what changed and what they'll notice. This section becomes the
  text of the release.
- Commit both and get them onto `main`.

## 2. Tag

```sh
git tag vx.y.z
git push origin main vx.y.z
```

Wait for GitHub Actions (the **Actions** tab, about 20 minutes). It builds the plugin for
Windows and for macOS, validates it with pluginval (strictness 10) and, on macOS, auval,
runs HeftMeasure and HeftTests, and creates the draft release with a zip for each system.
There's no draft unless both builds passed. If one failed for a reason unrelated to the
code (a runner hiccup), open the run and press **Re-run failed jobs**: it repeats only that
build, then makes the draft. If the tag doesn't match the version in `CMakeLists.txt`, or
`CHANGELOG.md` has no section for it, no draft is created and the log says why.

## 3. Install the macOS zip as someone new would

Use a second macOS user account (System Settings → Users & Groups) that has never had Heft:

1. Log in to GitHub in its browser (only you can see the draft), open **Releases**, then
   the draft, and download `Heft-vx.y.z-macOS-Universal.zip`.
2. Follow only the macOS steps of the draft's notes.

- [ ] The notes were enough: nothing missing or wrong, and the `xattr` command unblocked Heft.
- [ ] Heft loads and makes sound in REAPER (VST3 and AU) and in GarageBand (AU).

## 4. Install it in your own account

1. Download the same zip and quit REAPER and GarageBand.
2. Replace `~/Library/Audio/Plug-Ins/VST3/Heft.vst3` and
   `~/Library/Audio/Plug-Ins/Components/Heft.component` with the ones from the zip, and run
   the `xattr` command of the notes.
3. Open REAPER again.

## 5. Test by hand

In REAPER, with the VST3:

- [ ] Load Heft in an existing project: it sounds the same as with the previous version.
- [ ] Save as, Rename, Delete (the file goes to the Trash), Import and Open presets folder.
- [ ] Type a name in the Save as dialog: the letters go into the field and REAPER doesn't
      react to them (no playback, no shortcuts).
- [ ] Drag a `.heftpreset` file onto Heft's window.
- [ ] Close the plugin window while a dialog is open.
- [ ] Save, close and reopen the project: the preset, the asterisk and both A/B slots come back.
- [ ] Switch between A and B with Level Match on.

In REAPER, with the AU:

- [ ] Load it, save, close and reopen the project: it comes back as it was.

In GarageBand (AU):

- [ ] On a mono track (an audio track with a mono file), Heft loads and makes sound.
      REAPER can't check this: its tracks are always at least stereo.
- [ ] Save a preset: REAPER lists it too (both use `~/Documents/Heft/Presets`).

## 6. Windows

With a Windows PC:

1. Download `Heft-vx.y.z-Windows-x64.zip` from the draft and close REAPER.
2. Replace `%USERPROFILE%\VST3\Heft.vst3` with the `Heft.vst3` folder from the zip.
3. Open REAPER and go through the VST3 list of step 5 (Delete sends the file to the
   Recycle Bin).
4. Repeat loading the project and the A/B check in JUCE's AudioPluginHost (see "Testing
   in a second host" in the [README](../README.md)).

Without one, Windows only gets the automatic checks: the CI (pluginval, HeftMeasure,
HeftTests), Sonolint and, for changes to the sound, the **Null test** workflow. Say so at
the top of the draft's notes before publishing:

> **Testing note:** this build passed the automatic checks on Windows (pluginval at
> strictness 10, HeftMeasure and the unit tests), but its zip hasn't been tried by hand in
> a DAW on Windows. If something doesn't work, please open an issue. The previous version
> is still available in Releases.

## 7. Publish, or start over

- **Everything passed:** on GitHub, edit the draft and press **Publish release**.
- **Something failed:** delete the draft (Releases → the draft → Delete) and the tag:

  ```sh
  git push --delete origin vx.y.z
  git tag -d vx.y.z
  ```

  Fix the problem and go back to step 1.
