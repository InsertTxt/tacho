# Releasing

Conventions for publishing Tacho on GitHub (InsertTxt/tacho):

1. **Versioning** lives in `build.sh` (`CFBundleShortVersionString`, `CFBundleVersion`).
   - New features → minor bump (1.2 → 1.3)
   - Fixes → patch bump (1.2 → **1.2.1**)
2. **Always create a new release** (`gh release create vX.Y.Z ...`) with a new tag.
   Never edit an existing release or re-upload (`--clobber`) its assets — published
   releases stay immutable. A fix goes out as v1.2.1, not as a changed v1.2.
3. **Two downloads per release**, built from the two branches:
   - `Tacho-macOS-13-Ventura.zip` — branch `ventura`, `LSMinimumSystemVersion 13.0`, **universal binary (arm64 + x86_64, also Intel-Macs)**
   - `Tacho-macOS-14-Sonoma.zip` — branch `main`, `LSMinimumSystemVersion 14.0`
4. Build each zip in its branch with `./build.sh && ./build.sh release`, verify the zip
   (binary `minos`, `Info.plist`, icons present), then upload both to the new release.
   Point the tag at `main` HEAD.
5. The newest release is the one GitHub shows as "Latest"; older releases stay as history.

Example for a fix release:

```bash
# on main and on ventura: bump CFBundleShortVersionString to 1.2.1, CFBundleVersion +1, commit, push
cd <main checkout>   && ./build.sh && ./build.sh release   # -> Tacho-macOS-14-Sonoma.zip
cd <ventura checkout> && ./build.sh && ./build.sh release  # -> Tacho-macOS-13-Ventura.zip
gh release create v1.2.1 Tacho-macOS-13-Ventura.zip Tacho-macOS-14-Sonoma.zip \
  --repo InsertTxt/tacho --title "Tacho 1.2.1" --notes "..."
```
