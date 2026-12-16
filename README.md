# Kuva

An image viewer for Linux in Tokyo Night with Material 3 Expressive shapes and motion.
C++ / Qt 6 / QML, same stack as Kansio.

## Build and run

Needs Qt 6.4 or newer (Base, Declarative, and the Qt Quick Dialogs and Shapes modules),
CMake and Ninja. On Arch / CachyOS:

```sh
sudo pacman -S --needed qt6-base qt6-declarative qt6-imageformats qt6-svg cmake ninja
sudo pacman -S --needed kimageformats libraw   # optional: AVIF, HEIC, JXL, camera RAW, PSD, QOI…
cmake -S . -B build -G Ninja -DCMAKE_BUILD_TYPE=Release
cmake --build build
./build/kuva ~/Pictures/some-image.jpg     # or a folder, or nothing
```

Install, so it shows up in "Open with" (Kansio, Nautilus…):

```sh
sudo cmake --install build             # /usr/local/bin/kuva + kuva.desktop
xdg-mime default kuva.desktop image/png image/jpeg image/webp image/gif   # optional: make it the default
```

Fonts: Google Sans, like your other projects. `qt6-imageformats` adds WebP, TIFF, TGA and more;
`qt6-svg` adds SVG; `kimageformats` adds AVIF, HEIC/HEIF, JPEG XL, QOI, PSD, XCF, EXR and,
with `libraw`, camera RAW (DNG, CR2/CR3, NEF, ARW, RAF, ORF, RW2…). Kuva picks up whatever
plugins are installed; nothing to configure.

## Stage 1: core viewer

- Opens a file (and the rest of its folder, in natural order: `img2` before `img10`), a folder,
  or starts empty. Drag and drop a file or folder onto the window, or Ctrl+O.
- The folder is watched: new, renamed or deleted images show up without reopening.
- Zoom with the wheel or a touchpad pinch, centred on the pointer; drag to pan, with a short fling.
- Fit (shrinks big images, never blows up small ones), Fill and 100%. Double-click toggles fit and 100%.
- Images slide in from the side you're moving towards; neighbours are preloaded.
- Animated GIF/WebP play. Broken files show a message, and you can keep browsing.
- EXIF rotation is respected.
- Floating pill chrome: file name, size and dimensions at the top; toolbar at the bottom; big
  arrows on the sides. It hides after 2 s without mouse movement, and so does the cursor in fullscreen.
- Expressive touches: buttons squeeze their corners when pressed, the selected mode sits on a
  squarer container, the loading indicator morphs between a cookie and a clover shape, and
  the empty-state cookie turns into a clover when you drag a file over it.

## Stage 2: formats and transparency

- Every format your installed Qt plugins read is listed and opened, animated WebP/AVIF/JXL included.
- AVIF, HEIC, JXL, RAW and the other kimageformats types are listed even without the plugin;
  opening one then says what to install instead of failing silently. Other broken files say why.
- SVGs: Fit scales them up to fill the window, and zooming re-renders them at screen
  resolution (debounced, two renders taking turns so nothing flickers), so they stay sharp
  up to an 8192 px render. You can zoom vectors to 40 000%.
- Transparent images sit on a checkerboard by default; T cycles checkerboard, dark and light.
  The choice is remembered (`~/.config/kuva/kuva.conf`).
- Images wider or taller than 16384 px (more than a GPU texture holds) are shown scaled to fit
  that limit instead of failing; the top pill still shows the real size.
- The top pill now shows the format too (PNG, JPG, SVG vector…).

## Stage 3: browsing

- Filmstrip above the toolbar (S, or the filmstrip button): square thumbnails, the current one
  full-size with a ring, the rest smaller and dimmed. Click to jump; the wheel scrolls it.
  It hides and shows with the rest of the chrome, and keeps the current image centred.
  On or off is remembered.
- All images (G, or the grid button): every image in the folder as a grid that always fills the
  window width. The image you're viewing has a solid ring; arrow keys move an outline ring,
  Enter or a click opens, Esc or G goes back.
- Sorting in the grid's header: Name, Size, Date or Type, plus ascending / descending, like
  Kansio. Ties fall back to the name; the image you're on stays selected. Remembered.
- Thumbnails use the shared freedesktop.org cache (`~/.cache/thumbnails`, normal / large /
  x-large), so ones Kansio, Nautilus or GIMP made are reused and the other way round. Files that
  can't be thumbnailed are remembered under `fail/kuva`.
- Clicking or scrolling the image now also brings the chrome back.

## Stage 4: details and edits

- Details pane (I, Ctrl+I or the ⓘ button), sliding in on the right like Kansio's: cards for
  File (name, size, format, dimensions and megapixels, modified, folder — click to open it),
  Shot (date taken with its time zone, aperture / shutter / ISO / focal length as chips,
  35 mm equivalent, exposure compensation, flash, white balance), Camera (camera, lens,
  software), Location (coordinates, altitude, "Open in OpenStreetMap") and More (colour
  space, bit depth, transparency, artist, copyright). Click a row to copy it. Remembered.
- EXIF is read by Kuva itself (no library): JPEG, PNG, WebP, TIFF, TIFF-based camera RAW,
  and HEIF/AVIF/JXL by scanning for the EXIF block.
- Edit mode (E or the edit button) swaps the toolbar for edit tools:
  rotate left / right, flip horizontally / vertically (as seen on screen, also when
  rotated), crop, undo, reset. Everything animates and nothing touches the file until you save.
- Crop: drag the corners or edges, or drag inside to move. Free, Original, 1:1, 4:3, 3:2,
  16:9, with a portrait / landscape switch; a thirds grid and the size in pixels show while
  dragging. Enter applies, Esc cancels.
- Save copy (Ctrl+S) writes `name-edited.ext` next to the original (`-edited-2` and so on if
  taken) and opens it. Replace (Ctrl+Shift+S) asks once more ("Replace original?"), then
  overwrites the file safely (written to a temporary file first).
- JPEGs keep their EXIF and XMP: orientation is reset to normal (the pixels are upright now),
  the stale embedded thumbnail is dropped and the stored pixel size updated. Colour profiles
  are kept. JPEG/WebP are saved at quality 95. Formats Qt can't write (RAW, HEIC without a
  writer…) can only be saved as a PNG copy.
- Animated and vector images can't be edited.
- Leaving with unsaved edits: Esc asks once ("Press Esc again…"); switching images discards
  them with a note.
- The toolbar drops Fill, 100% and Open when the window is narrow (they keep their keys).

## Stage 5: slideshow, wallpaper and more

- The ⋮ button opens a menu: Slideshow, Set as wallpaper, Copy image, Copy path,
  Show in folder, Ambient background (switch) and Move to Trash.
- Ambient background: a soft, blurred glow of the image fills the space around it and
  crossfades as you move between images. A (or the menu switch) turns it off. Remembered.
- Slideshow (F5): goes fullscreen (and back afterwards, if you weren't), hides the
  toolbar and filmstrip, and slowly drifts closer into each image. Moving the mouse shows
  its controls: stop, play/pause, a wavy M3 Expressive progress bar (it flattens when
  paused), 3 / 5 / 10 / 30 seconds, and shuffle. Space pauses, the arrows step and restart
  the timer, Esc stops. Interval and shuffle are remembered.
- Set as wallpaper: through hyprpaper (`hyprctl hyprpaper wallpaper`, with a preload for older
  versions), the same way shell-new does it, or `swww` when hyprpaper isn't there. With
  two or more monitors the menu asks: All monitors or one of them (named as Hyprland
  names them). The choice is also written to `~/.local/state/shell-new/wallpapers`, so
  shell-new restores it at startup and Kansio's wallpaper colours follow.
- Copy image (Ctrl+C) puts the picture on the clipboard (PNG, JPEG, WebP… for editors and
  chats) together with its file (for file managers). Copy path is Ctrl+Shift+C.
- Move to Trash (Delete) uses the standard Linux trash (the drive's own trash on other
  drives, like Kansio), moves on to the next image and shows an Undo button for a few
  seconds. Notifications with a button stay while hovered.

## Stage 6: settings and wallpaper colours

- Colours follow the wallpaper shell-new set on the monitor Kuva is on, with the same engine
  as Kansio (so both apps get identical colours): the wallpaper's most vivid hue turns
  Tokyo Night's accents and surfaces, keeping their lightness; red, green, yellow and the
  other meaning colours only lean towards it. Picking a new wallpaper (in shell-new, or
  Kuva's own "Set as wallpaper") fades the colours over live. Sources, first match wins:
  `~/.local/state/shell-new/palette.json`, then shell-new's `wallpapers` file, then
  `hyprctl hyprpaper listactive`. No wallpaper found: Tokyo Night.
- Settings (Ctrl+, or ⋮ → Settings), applied at once and remembered:
  - Appearance: colours (Wallpaper / Tokyo Night, with the picked colour and the wallpaper's
    name), ambient background and its strength, what's behind transparent images
  - Viewing: open images at Fit / Fill / 100%, enlarge small images to fit, mouse wheel
    zooms or changes image (then Ctrl+wheel zooms), loop through the folder (off: a little
    bounce at either end), filmstrip
  - Slideshow: time per image, shuffle, go fullscreen
  - Editing: save quality (85–100), ask before replacing the original
  - Files: sort order, show hidden images (names starting with a dot; off by default now)

## Stage 7: huge images, RAW, compare

- Huge images (over 16384 px on a side, like long panoramas): the scaled-down base shows at
  once; zoom in past its sharpness and the part on screen is rendered at full detail on a
  worker thread and laid over it (a small spinning shape in the corner while it comes).
  Panning around only copies pixels: the full image is decoded once and kept while you look
  at it. Mipmaps are off for these, which saves GPU memory.
- RAW files: the camera's embedded JPEG preview (usually full size) shows straight away,
  turned the right way up, while the RAW itself decodes, and the RAW fades in over it.
  Without kimageformats + libraw, the preview stays, with a small note saying so, instead
  of an error. Thumbnails of RAW files use the preview too, which is much faster.
- Big JPEGs (over 3 MB) show a quick low-resolution version first.
- Compare (K, or ⋮ → Compare): the current image and the next one, side by side or with a
  slider divider you drag. Zoom and position stay linked (the link button turns it off
  side by side). ← / → change the right-hand image, Shift+← / → the left one, X swaps
  sides, M switches layout, Esc or K stops.

## Keys

| Key | Action |
| --- | --- |
| → / Space / PgDown / L | Next image |
| ← / Backspace / PgUp / H | Previous image |
| Home / End | First / last |
| + / = and − | Zoom in / out |
| 0 | Fit |
| 1 | 100% |
| T | Transparency background: checkerboard / dark / light |
| S | Filmstrip on / off |
| G | All images (grid) / back |
| I, Ctrl+I | Details pane |
| E | Edit |
| F5 | Slideshow (Space pauses, Esc stops) |
| A | Ambient background on / off |
| Ctrl+C / Ctrl+Shift+C | Copy image / copy path |
| Delete | Move to Trash (with Undo) |
| Ctrl+, | Settings |
| K | Compare (in it: ←/→ right image, Shift+←/→ left image, X swap, M layout, Esc stop) |

In edit mode:

| Key | Action |
| --- | --- |
| R / Shift+R (or ] / [) | Rotate right / left |
| H / V | Flip horizontally / vertically |
| C | Crop (Enter applies, Esc cancels) |
| Ctrl+Z | Undo |
| Ctrl+S | Save copy |
| Ctrl+Shift+S | Replace original (press twice) |
| Esc | Stop editing |
| F / F11 | Fullscreen |
| Esc | Leave fullscreen |
| Ctrl+O | Open |
| Ctrl+Q / Ctrl+W | Quit |

## Layout

- `src/imagelist.*` – the folder's images, natural sorting, folder watching, header info, error texts.
- `src/settings.h` – remembered settings.
- `qml/Viewer.qml` – zoom, pan and image switching.
- `src/thumbnails.*` – thumbnail provider and shared cache.
- `src/exif.*` – EXIF reader and the metadata fix-up for saved JPEGs.
- `src/editor.*` – applies edits to the full-size file and saves it in the background.
- `src/actions.*` – wallpaper, clipboard and trash.
- `src/colorscheme.*` – wallpaper colours (same engine as Kansio's).
- `src/bigimages.*` – RAW previews and full-detail parts of huge images.
- `qml/SettingsPage.qml`, `qml/Switch.qml` – settings.
- `qml/MoreMenu.qml`, `qml/AmbientBackground.qml`, `qml/WavyProgress.qml` – menu, glow, slideshow progress.
- `qml/DetailsPane.qml`, `qml/CropOverlay.qml`, `qml/TextButton.qml` – details pane, crop frame, buttons.
- `qml/GridPage.qml`, `qml/Thumb.qml`, `qml/ButtonGroup.qml` – grid page and its pieces.
- `qml/Theme.qml` – colours, type, corner radii, motion curves. Swap in Kansio's values here if they differ.
- `qml/Icons.qml` – icon paths from Material Design Icons (Pictogrammers, Apache 2.0).

`KUVA_SNAPSHOT=/tmp/shot.png ./build/kuva image.jpg` saves a screenshot of the window and quits (used for testing).
