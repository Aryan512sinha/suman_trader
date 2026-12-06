# Suman Traders – Bangles Wholesale & Retail

A local-first Flutter app for managing bangle wholesale stock on-device.

## Features

- Splash screen with ST winged emblem and brand gradient (2s auto-advance)
- Login screen with Admin / Staff segmented toggle
  - Admin: Username + Password (Show/Hide), "Login as Admin", "Forgot password?"
  - Staff: "Continue as Staff" enters the stock app directly (no password)
- Admin has a dedicated inventory page; staff use the stock-management screen
- Admin inventory uses the bundled TensorFlow Lite model to rank visually similar bangles from a camera photo
- Add bangle stock items with photo, color, size, unit, quantity, and description
- Staff photos are converted to 256-value image embeddings and saved with the stock item
- Embeddings sync through Supabase so admin can compare staff-added stock across devices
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
- Serif headings (Playfair Display) for brand titles
- Local persistence using SQLite (`sqflite`) with automatic database migrations

## Tech Stack

- Flutter / Dart (`sdk: >=3.0.0 <4.0.0`)
- `sqflite` + `path` for local database
- `image_picker` for camera/gallery images
- `tflite_flutter` for on-device bangle image embeddings and similarity matching
- `path_provider` for app document storage
- `flutter_slidable`, `animations`, `shimmer`, `photo_view` for UI
- `flutter_launcher_icons` + `flutter_native_splash` for branding
- Offline Poppins font files in `assets/fonts/`
- Playfair Display serif font for headings (declared in pubspec; TTF to be added to `assets/fonts/`)

## Project Structure

```text
lib/
  main.dart                         # App entry point and theme selection
  constants.dart                    # Color/size/unit options, swatches, low-stock threshold
  models/bangle.dart                # Bangle data model
  db/db_helper.dart                 # SQLite CRUD, embeddings, sync metadata and migrations
  services/bangle_embedding_service.dart # TFLite preprocessing and cosine similarity
  theme/
    app_theme.dart                  # Material 3 light/dark theme and global styles
    app_colors.dart                 # Central brand palette (dark green, gold, cream, beige)
    shared_axis_page_transitions.dart
  state/
    stock_store.dart                # In-memory stock store and StockSummary
  utils/
    stock_filters.dart              # Search/filter logic used by the UI and tests
    custom_options.dart             # Preset + custom colour/size options (normalize, dedupe)
    image_store.dart                # Thumbnail generation and image file helpers
  screens/
    admin/
      admin_home_screen.dart        # Admin entry point
      admin_inventory_screen.dart   # Type-filtered admin inventory and photo-match UI
      admin_settings_screen.dart    # Change admin username/password and log out
    staff/
      home_screen.dart              # Staff stock list/grid, search, sell and delete
      add_edit_screen.dart           # Add/edit form with type, photo and stock details
    auth/
      splash_screen.dart            # Brand splash: gradient, ST emblem, serif title
      login_screen.dart             # Admin/Staff login with segmented toggle
  widgets/
    bangle_image.dart               # Shared photo, placeholder, Hero and semantics
    bangle_card.dart                # Compact/grid stock card
    stock_badge.dart                # In stock / low / out badges
    color_dot.dart                  # Color-name swatch
    sell_sheet.dart                 # Sell flow, validation and commit helper
    empty_state.dart                # No-data / no-results states
    shimmer_card.dart               # Loading skeleton
    photo_viewer.dart               # Full-screen zoomable photo
    st_logo.dart                    # Winged "ST" emblem (CustomPainter)
assets/
  branding/app_icon.png
  branding/splash_logo.png
  model/bangle_model.tflite         # 224x224 RGB image encoder (256-value output)
  fonts/Poppins-*.ttf
  fonts/PlayfairDisplay-*.ttf     # serif heading font (to be added)
test/
  widget_test.dart                  # Sale, over-sale, search/filter and custom-option tests
```

## Getting Started in Android Studio

### Prerequisites

- Install [Android Studio](https://developer.android.com/studio) and its Android SDK, Platform Tools, and an Android emulator from **Tools → SDK Manager**.
- Install the Flutter SDK and the Flutter and Dart plugins for Android Studio. Add the Flutter SDK's `bin` folder to your Windows `PATH`.
- In Android Studio, open this project folder (`bangle_stock`) and accept any Gradle/Android SDK setup prompts.
- In a terminal, run `flutter doctor` and resolve any Android toolchain issues it reports. A physical Android phone with USB debugging enabled can be used instead of an emulator.
- The TensorFlow Lite runtime requires Android 8.0 (API 26) or newer.

### Supabase update for image matching

Before using cross-device image matching, run this once in the Supabase Dashboard's **SQL Editor**:

```sql
alter table public.bangles
  add column if not exists image_embedding jsonb;
```

Staff devices save an embedding with each newly added photo and sync it to this column. The admin model creates an embedding for its camera photo and ranks up to eight items in the selected bangle type by cosine similarity. Scores are similarity values, not calibrated confidence percentages.

### Setup

```bash
flutter pub get
```

### Run the app

Start an emulator in Android Studio's **Device Manager**, or connect an Android phone. Then check that Flutter can see it:

```bash
flutter devices
```

Run from the project terminal:

```bash
flutter run -d <device_id>
```

You can also select the device in Android Studio and press **Run**.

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

- Stock data is stored locally in `bangles.db` via SQLite; schema migrations add the image embedding column automatically.
- Image embeddings are feature vectors from the bundled model, not text/document chunks.
- Dropdown options were replaced by chips, but the values still come from `lib/constants.dart`.
- Undo for delete restores the original database row; the image file is never deleted, so the photo returns with it.
- The low-stock threshold is `kLowStockThreshold` in `lib/constants.dart`.
- `test/widget_test.dart` now contains real stock/sale tests, not the Flutter template.
