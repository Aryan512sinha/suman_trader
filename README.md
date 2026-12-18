# Suman Traders

A Flutter app for managing wholesale and retail bangle stock, billing, and payments. The app uses SQLite for local data and Supabase for sign-in and cross-device sync.

## What the app does

- **Sign-in.** The app opens directly to the Admin and Staff login screen. Both roles sign in with a username and password. Supabase verifies the account role and checks whether staff accounts are disabled. Admin Settings can add staff accounts, reset staff passwords, and enable or disable access.
- **Stock.** Admin and staff can browse stock by type with **All** selected by default. Staff can also search, filter by colour and size, switch between list and grid views, add or edit stock, and undo a swipe sale or deletion. Stock is tracked in sets and boxes.
- **Photo matching.** Both roles can take a photo or pick one from the gallery. The bundled TensorFlow Lite model ranks the closest matches and displays their scores. Stock cards use thumbnails and support full-screen zoom. **Sell** on an admin stock card opens a new bill.
- **Box inventory.** A standard box recipe specifies how many sets of each colour and size it contains. Staff can also add a 20-box bundle with one colour and a size mix; each bundle repeats that mix. Admins can sell a whole bundle or single boxes from an opened bundle, with remaining sizes visible in inventory.
- **Billing.** Admins can create wholesaler and retailer bills with multiple items and choose matching stock variants. Wholesale billing includes discount, paid, and due amounts. Saving a bill records it and deducts stock in a single SQLite transaction. The PDF preview opens after the local save and supports printing and sharing.
- **Wholesalers, Purchases, and Income.** Admins can record customer opening dues and payments, and separately track bangle purchases from suppliers, including firm contact details, manually entered descriptions and quantities, delivery dates, totals, and installment payments. Income shows cash and online customer receipts by day, month, or year using Kolkata calendar dates.
- **Navigation.** Admin tabs load on first visit and preserve their state while switching. Android uses short page and tab transitions and respects the system's reduced-motion setting.

## Getting started

Install Flutter, Android Studio, the Android SDK, and Platform Tools. The current lockfile requires Flutter 3.47 or later. Open this repository in Android Studio and start an emulator in Device Manager, or connect a phone with USB debugging enabled.

```bash
flutter doctor
flutter pub get
flutter devices
flutter run -d <device_id>
```

For a configured Supabase project, provide `SUPABASE_URL` and `SUPABASE_KEY` as build-time Dart defines. `SUPABASE_KEY` is the project's public client key.

```bash
flutter run -d <device_id> --dart-define=SUPABASE_URL=<project_url> --dart-define=SUPABASE_KEY=<public_client_key>
```

The Dart defines take precedence over the fallback values in the git-ignored `lib/config/supabase_config.dart`. For a fresh checkout, create that file with the constants below so the import resolves, even when supplying Dart defines.

```dart
const supabaseUrl = '';
const supabaseAnonKey = '';
```

### Supabase schema

The base SQL, row-level security policies, and RPCs are in [supabase/schema.sql](supabase/schema.sql). For an existing project, apply its pending migrations in this order.

1. [Separate stock counts](supabase/migrations/20261207_separate_stock_counts.sql)
2. [Box recipes, open-box state, and box sales](supabase/migrations/20261208_box_composition_inventory.sql)
3. [Shop profile](supabase/migrations/20261211_shop_profile.sql)
4. [Staff access to the shop profile](supabase/migrations/20261211_shop_profile_staff_read.sql)
5. [Wholesalers, billing, and payments](supabase/migrations/20261211_wholesalers_bills_payments.sql)
6. [Wholesaler opening due](supabase/migrations/20261212_wholesalers_opening_due.sql)
7. [Wholesaler expected pay date](supabase/migrations/20261213_wholesalers_expected_pay_date.sql)
8. [Lock wholesaler identity and opening balance](supabase/migrations/20261213165005_lock_wholesaler_fields.sql)
9. [Restrict sales to active admins](supabase/migrations/20261213165006_restrict_staff_sales.sql)
10. [Staff profile permissions](supabase/migrations/20261213165007_manage_staff_profiles.sql)
11. [Allow staff box corrections](supabase/migrations/20261216_staff_box_corrections.sql)
12. [Support 20-box bundle inventory and sales](supabase/migrations/20261217132000_bundle_inventory.sql)
13. [Supplier purchases and payment ledger](supabase/migrations/20261217160000_supplier_purchase_ledger.sql)
14. [Wholesaler collection schedules and linked payments](supabase/migrations/20261218120000_wholesaler_collections.sql)

Supabase Auth maps usernames to `username@sumantraders.app`. The corresponding `public.profiles` row uses the Auth user's UUID as its `id` and has the `admin` or `staff` role. Once an admin can sign in, use **Settings → Staff accounts** to create staff through the deployed `manage-staff` Edge Function.

## Local data and sync

- SQLite stores data in `bangles.db`. The app upgrades the schema to version **26** automatically on launch. Version 26 adds wholesaler reminder preferences and collection tracking.
- Stock, billing, and supplier-purchase edits are marked dirty locally. Stock sales use local outbox tables. The sync button starts cloud sync, and pull-to-refresh shows local data first while sync runs in the background. Admin billing sync pushes and pulls related records in dependency order and preserves pending local edits.
- Bangles and billing pull incrementally. Box inventory uses a paginated full pull and skips writes for matching local rows. Stock photos download on demand and are cached on the device.

## Code layout

| Path | Contents |
| --- | --- |
| `lib/screens/` | Admin inventory, billing, wholesalers, purchases, Income, staff stock, and sign-in |
| `lib/design/`, `lib/theme/` | Material 3 theme, components, and navigation transitions |
| `lib/db/`, `lib/sync/` | SQLite migrations, stock and billing transactions, Supabase sync |
| `lib/services/` | Authentication, photo matching, billing calculations, PDF receipts |
| `assets/` | Branding, Poppins and Playfair Display fonts, bundled image model |
| `test/` | Stock, navigation, photo matching, billing, migrations, and sync regression tests |

## Checks and Android builds

```bash
flutter analyze
flutter test
flutter build apk --debug
adb -s <device_id> install -r build/app/outputs/flutter-apk/app-debug.apk
```

Use `flutter run --profile -d <device_id>` on a physical Android device to measure performance. Startup, sign-in, tab, frame, and sync timings appear in the Flutter logs. Add the same Supabase Dart defines when the build needs cloud access.

Branding configuration lives in `pubspec.yaml`. To regenerate Android branding assets, run `dart run flutter_launcher_icons` and `dart run flutter_native_splash:create`.
