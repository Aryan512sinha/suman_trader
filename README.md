# Bangle Stock

A local-first Flutter app for managing bangle wholesale stock on-device.

## Features

- Add bangle stock items with photo, color, size, unit, quantity, and description
- Capture a photo with camera or pick from gallery (`image_picker`), resized on the device
- Store item images in the app documents directory for persistence
- Photo-first cards with full-screen pinch-to-zoom viewing
- Searchable stock list with horizontal color and size filter chips
- List/grid browsing toggle (remembered for the session)
- Swipe right to sell, swipe left to delete; both have Undo
- Sell bottom sheet with stepper, quick amounts (1/5/10/All), live remaining count and validation
- Edit existing items, with a confirmation before discarding unsaved changes
- In-stock / low-stock (<=5) / out-of-stock badges
- Summary of item count, total quantity and low-stock count
- Pull-to-refresh, loading shimmer and staggered fade-in
- Material 3 light/dark themes with bundled Poppins font (works fully offline)
- Local persistence using SQLite (`sqflite`); schema unchanged

## Tech Stack

- Flutter / Dart (`sdk: >=3.0.0 <4.0.0`)
- `sqflite` + `path` for local database
- `image_picker` for camera/gallery images
- `path_provider` for app document storage
- `flutter_slidable`, `animations`, `shimmer`, `photo_view` for UI
- `flutter_launcher_icons` + `flutter_native_splash` for branding
- Offline Poppins font files in `assets/fonts/`

## Project Structure

```text
lib/
  main.dart                         # App entry point and theme selection
  constants.dart                    # Color/size/unit options, swatches, low-stock threshold
  models/bangle.dart                # Bangle data model (schema unchanged)
  db/db_helper.dart                 # SQLite CRUD, sale/undo restore helpers
  theme/
    app_theme.dart                  # Material 3 light/dark theme and global styles
    shared_axis_page_transitions.dart
  utils/
    stock_filters.dart              # Search/filter logic used by the UI and tests
  screens/
    home_screen.dart                # Stock list/grid, search, filters, swipe actions
    add_edit_screen.dart            # Add/edit form with photo header and validation
  widgets/
    bangle_image.dart               # Shared photo, placeholder, Hero and semantics
    bangle_card.dart                # Compact/grid stock card
    stock_badge.dart                # In stock / low / out badges
    color_dot.dart                  # Color-name swatch
    sell_sheet.dart                 # Sell flow, validation and commit helper
    empty_state.dart                # No-data / no-results states
    shimmer_card.dart               # Loading skeleton
    photo_viewer.dart               # Full-screen zoomable photo
assets/
  branding/app_icon.png
  branding/splash_logo.png
  fonts/Poppins-*.ttf
test/
  widget_test.dart                  # Sale, over-sale and search/filter tests
```

## Getting Started

### Prerequisites

- [Flutter SDK](https://docs.flutter.dev/get-started/install)
- Android SDK / device or emulator for Android builds

### Setup

```bash
flutter pub get
```

### Run

Check connected devices:

```bash
flutter devices
```

Run on a device:

```bash
flutter run -d <device_id>
```

### Build Debug APK

```bash
flutter build apk --debug
```

The APK is generated at:

```text
build/app/outputs/flutter-apk/app-debug.apk
```

Install to a specific Android device with adb:

```bash
adb -s <device_id> install -r build/app/outputs/flutter-apk/app-debug.apk
```

### Checks

```bash
flutter analyze
flutter test
```

### Regenerate branding

Config lives at the bottom of `pubspec.yaml`.

```bash
dart run flutter_launcher_icons
dart run flutter_native_splash:create
```

## Notes

- Stock data is stored locally in `bangles.db` via SQLite; no migration was needed.
- Dropdown options were replaced by chips, but the values still come from `lib/constants.dart`.
- Undo for delete restores the original database row; the image file is never deleted, so the photo returns with it.
- The low-stock threshold is `kLowStockThreshold` in `lib/constants.dart`.
- `test/widget_test.dart` now contains real stock/sale tests, not the Flutter template.
