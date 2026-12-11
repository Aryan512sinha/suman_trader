# Suman Traders – Bangles Wholesale & Retail

A local-first Flutter app for managing bangle wholesale stock on-device.

## Features

- Splash screen with ST winged emblem and brand gradient (2s auto-advance)
- Login screen with Admin / Staff segmented toggle
  - Admin: Username + Password (Show/Hide), "Login as Admin", "Forgot password?"
  - Staff: "Continue as Staff" enters the stock app directly (no password)
- Admin has a dedicated inventory page; staff use the stock-management screen
- Admin inventory uses the bundled image model to find matching bangles; tapping **Sell** opens a new bill
- Add identical boxes with a per-box colour/size recipe; old box stock stays in inventory but must be configured before sale
- Sell a sealed box or a loose set of a selected colour/size; loose sales open a box and preserve per-box remaining contents
- Create wholesaler and retailer bills with separate customer lists, multiple stock items, and colour selection from matching stock variants
- Wholesaler bills calculate subtotal, percentage discount, paid amount, and due; retailer bills show the total only
- Saving a bill records it locally and deducts the selected colour's set and box counts from stock in one transaction
- Admin screens: inventory (type filter + photo match), all stock, bills (bill history, bill preview), wholesalers (add/edit/delete, record payments), income (Day/Month/Year totals)
- Add bangle stock items with photo, color, size, separate set and box quantities, and description
- Capture a photo with camera or pick from gallery (`image_picker`), resized on the device
- Store item images in the app documents directory for persistence
- Photo-first cards with full-screen pinch-to-zoom viewing
- Searchable stock list with horizontal color and size filter chips
- List/grid browsing toggle (remembered for the session)
- Swipe right to sell, swipe left to delete; both have Undo
- Sell bottom sheet with separate set/box counts, live remaining stock, and validation
- Edit existing items, with a confirmation before discarding unsaved changes
- In-stock / low-stock (<=5) / out-of-stock badges
- Summary of item count, total quantity and low-stock count
- Pull-to-refresh, loading shimmer and staggered fade-in
- Material 3 light/dark themes with bundled Poppins font (works fully offline)
- Serif headings (Playfair Display) for brand titles
- Admin Settings includes Staff accounts management via Supabase (add, reset password, enable/disable)

## Sync (Supabase)

- Offline-first sync: changes are queued locally in an `outbox` table (`sqflite`) and pushed to Supabase when online; cloud changes are pulled down and merged locally.
- `lib/sync/sync_service.dart` — push/pull engine with conflict-safe upserts (`onConflict: 'bangle_id'`), dirty tracking, and nullable-field normalization (`sets`, `boxes`, `quantity` default to `0`).
- `lib/widgets/sync_button.dart` — `SyncButton` that spins/disables while syncing and shows success/error SnackBars.
- `lib/sync/sync_reload_mixin.dart` — `SyncAndReloadMixin<T>` shared by staff/admin list screens for pull-to-refresh + sync button reuse.
- Staff photo lazy-loading: `lib/widgets/bangle_image.dart` downloads a remote photo to the local cache when the local file is missing.
- `lib/db/db_helper.dart` — schema version 15 with `outbox`, billing, wholesaler and payment tables; defensive create at DB open for existing installs.
- `lib/services/staff_session.dart` — `StaffSession.verifyAndSave` uses a temporary Supabase client and never touches the main session.
- Auth maps usernames to `username@sumantraders.app`; admin login tries Supabase then falls back to local.

### Supabase setup

Config is provided at build time via `--dart-define` or a git-ignored `lib/config/supabase_config.dart`. Schema with RLS policies and RPCs lives in `supabase/schema.sql`.

Run migrations in order in the Supabase SQL Editor:

1. `supabase/migrations/20261207_separate_stock_counts.sql`
2. `supabase/migrations/20261208_box_composition_inventory.sql`
3. `supabase/migrations/20261211_shop_profile.sql`
4. `supabase/migrations/20261211_shop_profile_staff_read.sql`
5. `supabase/migrations/20261211_wholesalers_bills_payments.sql`
6. `supabase/migrations/20261212_wholesalers_opening_due.sql`
7. `supabase/migrations/20261213_wholesalers_expected_pay_date.sql`

### Checks

```bash
flutter analyze
flutter test
```


## Tech Stack

- Flutter / Dart (`sdk: >=3.0.0 <4.0.0`)
- `sqflite` + `path` for local database
- `supabase_flutter` / `supabase` for cloud sync and auth
- `image_picker` for camera/gallery images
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
  db/db_helper.dart                 # SQLite CRUD, sale/undo restore helpers, migrations and outbox table
  sync/
    sync_service.dart               # Push/pull sync engine with dirty tracking and conflict-safe upserts
    sync_reload_mixin.dart          # Shared pull-to-refresh + sync-button logic for list screens
  services/
    staff_session.dart              # Staff session: temporary Supabase client, never touches main session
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
      admin_all_stock_screen.dart   # All stock list with added-by names
      admin_bill_screen.dart       # Bill form (wholesaler/retailer), line items and total
      admin_income_screen.dart      # Income by Day/Month/Year with tabbed totals
      admin_wholesalers_screen.dart # Wholesalers with totals, edit, delete, record payment
      admin_settings_screen.dart    # Change admin username/password and log out
      bill_history_screen.dart      # Bill history list
      bill_preview_screen.dart      # Bill receipt preview
      forgot_password_screen.dart   # Forgot admin password
      shop_details_screen.dart      # Shop details view
    staff/
      home_screen.dart              # Staff stock list/grid, search, sell and delete
      add_edit_screen.dart           # Add/edit form with type, photo and stock details
    auth/
      splash_screen.dart            # Brand splash: gradient, ST emblem, serif title
      login_screen.dart             # Admin/Staff login with segmented toggle
  widgets/
    bangle_image.dart               # Shared photo, placeholder, Hero and semantics
    bangle_card.dart                # Compact/grid stock card
    sync_button.dart                # Spinning/disabling sync button with success/error SnackBars
    sync_status_chip.dart           # Sync status indicator chip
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
  fonts/Poppins-*.ttf
  fonts/PlayfairDisplay-*.ttf     # serif heading font (to be added)
test/
  widget_test.dart                  # Sale, over-sale, search/filter and custom-option tests
  admin_auth_test.dart
  admin_bill_screen_test.dart
  bill_pdf_service_test.dart
  billing_db_upgrade_test.dart
  billing_repository_test.dart
  billing_sync_test.dart
  design_widgets_test.dart
  stock_db_upgrade_test.dart
  sync_test.dart                    # Sync engine tests (mock Supabase HTTP server)
  wholesaler_income_test.dart
```

## Getting Started in Android Studio

### Prerequisites

- Install [Android Studio](https://developer.android.com/studio) and its Android SDK, Platform Tools, and an Android emulator from **Tools → SDK Manager**.
- Install the Flutter SDK and the Flutter and Dart plugins for Android Studio. Add the Flutter SDK's `bin` folder to your Windows `PATH`.
- In Android Studio, open this project folder (`bangle_stock`) and accept any Gradle/Android SDK setup prompts.
- In a terminal, run `flutter doctor` and resolve any Android toolchain issues it reports. A physical Android phone with USB debugging enabled can be used instead of an emulator.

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

### Supabase inventory migrations

Before syncing, run these migrations in order in the Supabase SQL Editor:

1. `supabase/migrations/20261207_separate_stock_counts.sql`
2. `supabase/migrations/20261208_box_composition_inventory.sql`
3. `supabase/migrations/20261211_shop_profile.sql`
4. `supabase/migrations/20261211_shop_profile_staff_read.sql`
5. `supabase/migrations/20261211_wholesalers_bills_payments.sql`
6. `supabase/migrations/20261212_wholesalers_opening_due.sql`
7. `supabase/migrations/20261213_wholesalers_expected_pay_date.sql`

The box migration preserves existing box counts as unconfigured inventory. Staff must enter the recipe before admins can sell those boxes. It adds shared box recipes/open-box state and the box-sale RPC.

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

- Stock data is stored locally in `bangles.db` via SQLite; app version 15 migrates saved stock and marks existing boxes without a recipe as unconfigured.
- Dropdown options were replaced by chips, but the values still come from `lib/constants.dart`.
- Undo for delete restores the original database row; the image file is never deleted, so the photo returns with it.
- The low-stock threshold is `kLowStockThreshold` in `lib/constants.dart`.
- `test/widget_test.dart` now contains real stock/sale tests, not the Flutter template.
- Sync changes are queued locally in the `outbox` table (`sqflite`) and pushed to Supabase when online; cloud changes are pulled and merged locally. Schema version 15 adds the `outbox`, billing, wholesaler and payment tables via `onUpgrade` with a defensive create at DB open for existing installs.
