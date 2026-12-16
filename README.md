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
| F / F11 | Fullscreen |
| Esc | Leave fullscreen |
| Ctrl+O | Open |
| Ctrl+Q / Ctrl+W | Quit |

## Layout

- `src/imagelist.*` – the folder's images, natural sorting, folder watching, header info, error texts.
- `src/settings.h` – remembered settings.
- `qml/Viewer.qml` – zoom, pan and image switching.
- `qml/Theme.qml` – colours, type, corner radii, motion curves. Swap in Kansio's values here if they differ.
- `qml/Icons.qml` – icon paths from Material Design Icons (Pictogrammers, Apache 2.0).

`KUVA_SNAPSHOT=/tmp/shot.png ./build/kuva image.jpg` saves a screenshot of the window and quits (used for testing).
