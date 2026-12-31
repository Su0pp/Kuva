<p align="center">
  <img src="data/kuva.svg" width="96" alt="Kuva icon">
</p>

<h1 align="center">Kuva</h1>

<p align="center">
  An image viewer for Linux in Tokyo Night colours, or colours taken from your wallpaper,
  with Material&nbsp;3 Expressive shapes.<br>
  Built with C++, Qt&nbsp;6 and QML.
</p>

<p align="center">
  <a href="https://github.com/Su0pp/Kuva/actions/workflows/build.yml"><img src="https://github.com/Su0pp/Kuva/actions/workflows/build.yml/badge.svg" alt="Build"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-GPL--3.0-blue" alt="License: GPL-3.0"></a>
</p>

*Kuva* is Finnish for "picture".

![Kuva showing a lake photo with the details pane open](docs/screenshots/viewer.png)

<p>
<img src="docs/screenshots/wallpaper-colours.png" width="49%" alt="The same view with colours taken from the wallpaper">
<img src="docs/screenshots/grid.png" width="49%" alt="All images in a folder as a grid">
</p>

## Features

**Viewing**
- Opens a file (and the rest of its folder), a whole folder, or starts empty. Drag and
  drop works too. The folder is watched, so new, renamed and deleted images show up live.
- Smooth zoom centred on the pointer (mouse wheel or touchpad pinch), drag to pan with a
  short fling, Fit / Fill / 100%, double-click to switch between Fit and 100%.
- Images slide in from the direction you're browsing; the next one is decoded ahead of time.
- Floating pill-shaped toolbars that hide when the mouse is still, and a fullscreen mode
  that hides the cursor too.
- Animated GIF, WebP, AVIF and JPEG XL play. EXIF orientation is respected.
- SVGs stay sharp at any zoom: they are re-rendered at screen resolution as you zoom.
- Transparent images sit on a checkerboard, a dark or a light background (your choice).
- Colour profiles are respected: Display P3 photos from phones and Adobe RGB from cameras are
  converted for the screen.
- An optional ambient background: a soft, blurred glow of the image around it.

**Formats**
- Everything your installed Qt image plugins can read: PNG, JPEG, GIF, WebP, BMP, SVG,
  TIFF, TGA, ICO and, with [KImageFormats](https://invent.kde.org/frameworks/kimageformats),
  AVIF, HEIC/HEIF, JPEG XL, QOI, PSD, XCF, EXR and camera RAW.
- Camera RAW files (DNG, CR2, CR3, NEF, ARW, RAF, ORF, RW2…) show the camera's embedded
  preview instantly, and the full RAW fades in once decoded. Without a RAW plugin the
  preview is still shown.
- Huge images (panoramas over 16384 px) open quickly at reduced size; zoomed-in parts are
  rendered at full detail in the background.
- Files Kuva can't read say why, including which package would add support.

**Browsing**
- A filmstrip of the folder, and a full grid of every image (G).
- Select several images in the grid (the circle on a thumbnail, Ctrl+click, Shift+click, a
  box dragged from an empty spot, or the keyboard), then trash, move, copy, rotate, compare
  or export them together. Runs in the background with progress and a Stop button; trash,
  move and rotate have Undo, and existing files are never overwritten.
- Sort by name (natural order: `img2` before `img10`), size, date or type, ascending or
  descending.
- Search and filter the grid (Ctrl+F) by name, type and date, with or without subfolders.
  Opening a result browses only the results until you say otherwise.
- Find duplicates (D): identical files, the same picture in another size, format or quality,
  or similar shots. Pick the ones to keep, or compare two side by side first.
- Thumbnails use the shared [freedesktop.org thumbnail cache](https://specifications.freedesktop.org/thumbnail-spec/latest/),
  so ones made by other apps are reused, and Kuva's are reused by them.
- Compare mode (K): two images side by side or under a draggable slider, with zoom and
  position kept in sync.
- Slideshow (F5) with a slow drift into each picture, adjustable timing and shuffle.

**Details**
- A details pane (I) with file info, the date taken, camera, lens, exposure settings,
  GPS location (with a link to OpenStreetMap) and more. Click a row to copy it.
- A histogram, the embedded colour profile, the bit depth, and whether the picture really
  has see-through pixels.
- Kuva reads EXIF itself: JPEG, PNG, WebP, TIFF, TIFF-based RAW and HEIF/AVIF/JXL.

**Editing**
- Rotate, flip and crop, with undo and redo. Nothing touches the file until you save.
- Cropping is free, to a fixed ratio (common ones, your monitors', or your own) or to an exact
  size in pixels, with a thirds grid.
- Straighten in the crop view, up to 30° either way in steps of 0.1°. The crop stays clear of
  the empty corners by itself, and markup turns with the picture.
- Colour adjustments (A): exposure, brightness, contrast, highlights, shadows, saturation,
  warmth and sharpness, previewed live on the GPU as you drag. Auto picks a starting point,
  and adjustments can be copied from one image to another, or applied to many at once when
  exporting. Hold the compare button or `\` to see the original.
- Curves and levels, for all colours or for red, green and blue apart, over a histogram that
  follows the sliders. Levels can be stretched to the full range with one button.
- Remove the background (B): automatically, or by drawing loosely around what should stay; Shift
  adds another loop. An exact outline keeps just what is inside it, and two brushes bring parts
  back or erase them. It runs on your computer with ONNX Runtime and a model (179 MB) that Kuva
  offers to download the first time; exact outlines and brushes work without either.
- Markup (M): pen, highlighter, line, arrow, box, ellipse, text and numbered steps, in nine
  Tokyo Night colours or any other, and three sizes. Boxes and ellipses can be outlined, tinted
  or filled. A spotlight darkens everything around it, and blur and pixelate hide faces, names
  or numbers.
- Every mark can be changed afterwards: select it (V, or right-click) to move, resize, recolour,
  duplicate or delete it, and double-click text to retype it. Steps renumber themselves. Hold
  Shift for straight lines, squares and circles. Markup scales with the picture, follows
  rotations and flips, and keeps its colours when you adjust the photo.
- Save a copy, or replace the original (asks first by default; written safely through a
  temporary file).
- JPEGs keep their EXIF, XMP and colour profile; the orientation tag and stored size are
  updated to match the edited pixels.
- Lossless JPEG rotation: Ctrl+R / Ctrl+Shift+R (or the ⋮ menu) turn a JPEG by rewriting only
  its orientation tag, so the picture is never re-encoded. Saving a JPEG whose only edits
  are rotations and flips works the same way.
- Export (Ctrl+Shift+E): JPEG, PNG, WebP, TIFF and, when the plugins are installed, AVIF and
  JPEG XL; resize to a longest side; choose the quality; keep all metadata, remove just the
  GPS location, or remove everything. Current edits can be included.

**Other actions**
- Set as wallpaper (hyprpaper or awww, formerly swww), with a choice of monitor when you have
  several.
- Copy the image or its path to the clipboard.
- Colour picker (P): a magnifier shows the exact pixels, and a click copies the colour as
  HEX, RGB or HSL. The last eight are kept.
- Copy text from a picture (O): screenshots, documents, signs. Every word found is
  highlighted; drag across words to select them like text, double-click for a line, or
  copy it all. Reads with tesseract in the languages you pick in Settings; dark
  screenshots and faint text are prepared so they read well.
- Move to the Trash (freedesktop.org trash, including other drives' trash folders), with Undo.

**Look and feel**
- Colours can follow your wallpaper: its most vivid hue tints the Tokyo Night palette,
  and the theme fades over live when the wallpaper changes. Or keep plain Tokyo Night.
- Material 3 Expressive details: buttons that squeeze when pressed, shape-morphing loading
  indicators, a wavy slideshow progress bar, spring-based motion.
- Opening and choosing folders goes through the system's file picker (xdg-desktop-portal),
  with Qt's own dialog where there is none.
- A settings page (Ctrl+,) for the default zoom, mouse wheel behaviour (zoom or change
  image), looping, slideshow timing, save quality and more. Everything is remembered.

## Dependencies

Required:
- Qt 6.4 or newer: Base (Gui, DBus), Declarative (Qml, Quick), and the Qt Quick Dialogs and
  Qt Quick Shapes modules
- Qt SVG (for SVG images and the app icon)
- Qt Shader Tools (build time only, for the adjustment preview shader)
- CMake 3.21 or newer and a C++17 compiler

Optional:
- **Qt Image Formats**: WebP, TIFF, TGA, ICNS and more
- **KImageFormats** (KF6): AVIF, HEIC/HEIF, JPEG XL, QOI, PSD, XCF, EXR; with **LibRaw**,
  camera RAW decoding
- **xdg-desktop-portal** and a backend with a file picker (such as Kansio,
  xdg-desktop-portal-gtk or -kde): for the system's file picker
- **hyprpaper** or **awww** (formerly swww): for "Set as wallpaper"
- **ffmpeg**: lets wallpaper colours work with video wallpapers
- **ONNX Runtime** (`onnxruntime-cpu` on Arch): for removing the background. It isn't needed
  to build Kuva.
- **tesseract** and its language data: for "Copy text" (found at run time, no rebuild
  needed)
- **Google Sans**: the intended font (any sans-serif works as a fallback)

## Building

### Arch Linux / CachyOS

```sh
sudo pacman -S --needed qt6-base qt6-declarative qt6-svg qt6-shadertools qt6-imageformats cmake ninja
sudo pacman -S --needed kimageformats libraw   # optional: AVIF, HEIC, JXL, RAW…
sudo pacman -S --needed tesseract tesseract-data-eng   # optional: Copy text (add e.g. tesseract-data-fin)
sudo pacman -S --needed onnxruntime-cpu   # optional: Remove the background
```

### Debian / Ubuntu

```sh
sudo apt install qt6-base-dev qt6-declarative-dev qt6-shadertools-dev qml6-module-qtquick \
    qml6-module-qtquick-dialogs qml6-module-qtquick-shapes qml6-module-qtquick-window \
    qml6-module-qtqml-workerscript libqt6svg6 qt6-image-formats-plugins cmake ninja-build g++
sudo apt install tesseract-ocr   # optional: Copy text (add e.g. tesseract-ocr-fin)
```

### NixOS / Nix

Nix builds Kuva together with everything it needs, including the optional parts, so skip the
steps below and see [Install on NixOS](#install-on-nixos). To work on the code, `nix-shell`
opens a shell with all dependencies, where the commands below work as they are.

### Other distributions

The equivalent Qt 6 packages are needed.

### Compile and run

```sh
git clone https://github.com/Su0pp/Kuva.git kuva
cd kuva
cmake -S . -B build -G Ninja -DCMAKE_BUILD_TYPE=Release
cmake --build build
./build/kuva ~/Pictures/photo.jpg    # a file, a folder, or nothing
```

### Install

```sh
sudo cmake --install build
```

This installs the `kuva` binary, `kuva.desktop` (so Kuva appears in your launcher and in
"Open with" menus) and the app icon. To install elsewhere, configure with
`-DCMAKE_INSTALL_PREFIX=/usr` or another prefix.

### Install on NixOS

To try Kuva without installing it:

```sh
nix run https://github.com/Su0pp/Kuva/archive/refs/heads/main.tar.gz -- ~/Pictures/photo.jpg
```

To install it from a flake-based configuration, add the input:

```nix
inputs.kuva = {
  url = "https://github.com/Su0pp/Kuva/archive/refs/heads/main.tar.gz";
  inputs.nixpkgs.follows = "nixpkgs";
};
```

and the package, in a module that gets `inputs` (through `specialArgs`):

```nix
environment.systemPackages = [
  inputs.kuva.packages.${pkgs.stdenv.hostPlatform.system}.default
];
```

`nix flake update kuva` brings in a newer version. Without flakes:

```nix
environment.systemPackages = [
  (pkgs.callPackage "${fetchTarball "https://github.com/Su0pp/Kuva/archive/refs/heads/main.tar.gz"}/package.nix" { })
];
```

"Copy text" reads English unless you add languages:

```nix
(inputs.kuva.packages.${pkgs.stdenv.hostPlatform.system}.default.override {
  ocrLanguages = [ "eng" "fin" ];
})
```

In a clone, `nix-build` puts the program in `result/bin/kuva`.

> [!NOTE]
> This repository uses SHA-256 git, which Nix can't read yet. `github:Su0pp/Kuva`, `git+https:`
> and a plain `nix build` in a clone therefore fail. Use the archive link above, and
> `nix build path:.` or `nix-build` in a clone.

### After installing

To make Kuva the default image viewer:

```sh
xdg-mime default kuva.desktop image/png image/jpeg image/webp image/gif image/avif image/heic image/jxl
```

If your launcher still shows a generic icon, refresh the icon cache
(`sudo gtk-update-icon-cache /usr/local/share/icons/hicolor`) or log out and back in.

## Keyboard shortcuts

| Key | Action |
| --- | --- |
| → / Space / PgDown / L | Next image |
| ← / Backspace / PgUp / H | Previous image |
| Home / End | First / last image |
| + / = and − | Zoom in / out |
| 0 | Fit |
| 1 | 100% |
| F / F11 | Fullscreen (Esc leaves) |
| S | Filmstrip on / off |
| P | Colour picker |
| O | Copy text from the picture (Ctrl+A selects all, Ctrl+C copies, Esc closes) |
| G | All images (grid) |
| I / Ctrl+I | Details pane |
| T | Background behind transparent images |
| A | Ambient background on / off |
| E | Edit |
| K | Compare |
| F5 | Slideshow |
| Ctrl+R / Ctrl+Shift+R | Rotate a JPEG right / left (lossless) |
| Ctrl+Shift+E | Export |
| Ctrl+C / Ctrl+Shift+C | Copy image / copy path |
| Delete | Move to Trash (with Undo) |
| Ctrl+O | Open |
| Ctrl+, | Settings |
| Ctrl+Q / Ctrl+W | Quit |

In the grid:

| Key | Action |
| --- | --- |
| Arrows / Enter | Move / open |
| Space | Select or deselect |
| Shift + arrows / Home / End | Extend the selection |
| Ctrl+A / Esc | Select all / clear the selection |
| Ctrl+F or / | Search and filter |
| D | Find duplicates |
| Delete | Move the selected images to the Trash |
| Ctrl+C | Copy the files |
| Ctrl+R / Ctrl+Shift+R | Rotate the JPEGs right / left (lossless) |
| Ctrl+Shift+E | Export them |
| K | Compare two selected images |

While editing:

| Key | Action |
| --- | --- |
| R / Shift+R (or ] / [) | Rotate right / left |
| H / V | Flip horizontally / vertically |
| C | Crop (Enter applies, Esc cancels) |
| ← / → (+ Shift) | Straighten by 0.1° (1°), while cropping |
| A | Colour adjustments |
| Ctrl+Shift+C / Ctrl+Shift+V | Copy / paste the adjustments (in edit mode) |
| B | Remove the background |
| 1 / 2 / 3 / 4 | There: automatic, draw around, brush back, erase |
| X, [ and ] | There: exact outline, brush size |
| M | Markup (Enter when done) |
| `\` (hold) | Show the original colours |
| Ctrl+Z | Undo |
| Ctrl+Shift+Z / Ctrl+Y | Redo |
| Ctrl+S | Save a copy |
| Ctrl+Shift+S | Replace the original |
| Esc | Stop editing |

In markup:

| Key | Action |
| --- | --- |
| V | Select and change marks |
| 1 – 8 | Pen, highlighter, arrow, box, text, steps, blur, pixelate |
| L / O / S | Line, ellipse, spotlight |
| X | Outline, tinted or filled; for a spotlight, rectangle or ellipse |
| Shift while drawing | Straight line / square / circle |
| Arrows (+ Shift) | Nudge the selected mark (further) |
| Ctrl+D | Duplicate the selected mark |
| Delete | Delete the selected mark |
| Ctrl+Z | Undo |
| Ctrl+Shift+Z / Ctrl+Y | Redo |
| Esc | Deselect, then leave markup |

While comparing: ← / → change the right image, Shift+← / → the left one, X swaps sides,
M switches between side by side and slider, Esc stops.

During a slideshow: Space pauses, ← / → step, Esc stops.

## Configuration

Settings are changed in the app (Ctrl+,) and stored in `~/.config/kuva/kuva.conf`.

### Wallpaper colours

When "Colours: Wallpaper" is selected, Kuva looks for the current wallpaper in this order:

1. `$XDG_STATE_HOME/newshell/palette.json`, containing `{"source": "#rrggbb"}`
   (a colour chosen by a shell that themes itself), or `{"source": {"DP-1": "#…", "": "#…"}}`
   per monitor
2. `$XDG_STATE_HOME/newshell/wallpapers`, written by
   [NewShell](https://github.com/Su0pp/NewShell), with lines of `MONITOR|/path/to/image`
   (an empty monitor name means every monitor)
3. `hyprctl hyprpaper listactive`
4. `awww query` (or `swww query`)

`$XDG_STATE_HOME` is `~/.local/state` unless set. If only a `shell-new` folder (NewShell's
old name) exists there, that one is used.

The state folder is watched, so the colours change as soon as the wallpaper does. If
nothing is found, Kuva uses Tokyo Night. "Set as wallpaper" also records its choice in
the `wallpapers` file above, so it survives restarts.

## Project layout

```
src/
  main.cpp          start-up, image providers
  imagelist.*       the folder's images: sorting, watching, file and header info
  thumbnails.*      thumbnail provider (freedesktop.org cache) and ambient glow
  bigimages.*       RAW previews and full-detail parts of huge images
  exif.*            EXIF reader, metadata fix-up for edited JPEGs
  editor.*          applies edits and saves in the background
  adjust.*          colour adjustments for saving (same maths as the shader)
  markup.*          draws markup into the saved image
  ocr.*             reads text with tesseract (Copy text)
  batch.*           one action on many files (the grid's selection)
  duplicates.*      finds copies and similar shots by looking at the pictures
  cutout.*          removing the background: starting the work, the model download
  cutouttool.*      the work itself, in a process of its own
  curves.*          levels and curves, for saving and for the preview
  systempicker.*    the system's file picker, through xdg-desktop-portal
  colourpicker.*    exact pixel colours for the picker
  colours.h         conversion between colour profiles
  imagestats.*      histogram, colour profile and transparency for the details pane
  actions.*         wallpaper, clipboard, trash
  shellstate.h      where NewShell keeps its state
  scaledload.h      which files can be scaled while loading
  colorscheme.*     wallpaper-based colours (OKLCH)
  settings.h        stored settings
qml/
  Main.qml          window, toolbars, keyboard shortcuts, modes
  Viewer.qml        zoom, pan, image switching and transitions
  Theme.qml         colours, type, shapes and motion
  …                 grid, details pane, crop overlay, menus, settings page
shaders/
  adjust.frag       live preview of colour adjustments
  blur.frag         blur markup
data/
  kuva.svg          app icon
docs/screenshots/   pictures for this README
package.nix         the Nix package, used by default.nix (nix-build) and flake.nix
shell.nix           development shell for Nix
```

For testing, `KUVA_SNAPSHOT=/tmp/shot.png ./build/kuva image.jpg` saves a screenshot of the
window after a short delay and quits (`KUVA_SNAPSHOT_DELAY` sets the delay in milliseconds).

## Credits

- Icons: [Material Design Icons](https://pictogrammers.com/library/mdi/) by Pictogrammers,
  under the Apache License 2.0.
- Colour scheme: based on [Tokyo Night](https://github.com/folke/tokyonight.nvim).
- Colour maths: [OKLab / OKLCH](https://bottosson.github.io/posts/oklab/) by Björn Ottosson.

## License

Kuva is free software: you can redistribute it and/or modify it under the terms of the
GNU General Public License as published by the Free Software Foundation, either version 3
of the License, or (at your option) any later version. See [LICENSE](LICENSE).

The bundled Material Design Icons paths are under the Apache License 2.0, which is
compatible with GPL-3.0.

`third_party/onnxruntime` holds a header of [ONNX Runtime](https://github.com/microsoft/onnxruntime),
under the MIT license. The model is [ISNet](https://github.com/xuebinqin/DIS), in the version the
[rembg](https://github.com/danielgatis/rembg) project provides; it is downloaded separately and is
not part of Kuva.
