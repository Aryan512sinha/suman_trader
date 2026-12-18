# Suman Traders

A Flutter app for managing wholesale and retail bangle stock, billing, and payments. The app uses SQLite for local data and Supabase for sign-in and cross-device sync.

## What the app does

- **Sign-in and staff accounts.** Admin and Staff sign in with a username and password. The button shows connection progress, and a successful sign-in transitions to the dashboard. Admin Settings supports creating, editing, disabling, and deleting staff accounts through the `manage-staff` Edge Function.
- **Inventory.** Both roles can browse stock by type, with **All** selected by default. The compact cards highlight the description, colour, size, and quantities. Inventory IDs remain searchable. Staff can add and edit stock, swipe to delete, and undo deletion. Sales are admin-only.
- **Photo matching.** Both roles can take a photo or pick one from the gallery. The bundled TensorFlow Lite model ranks the closest matches and displays their scores. Stock cards use thumbnails and support full-screen zoom. **Sell** on an admin stock card opens a new bill.
- **Boxes and bundles.** Stock tracks boxes of sets, individual whole boxes, and 20-box bundles. Staff can correct stock and use dropdowns to add or edit configured colour and size variants. Renaming preserves quantities and is restricted when an active bill or pending sale relies on the variant. Admins can sell a whole bundle or add separate bill lines for individual boxes in different colours or sizes.
- **Billing.** Admins can create wholesale and retail bills. Wholesale billing supports discounts, partial payments, expected payment dates, and bill-only transportation and packing charges. Retail bills are paid in full. Saving a bill and deducting stock use one SQLite transaction. The PDF preview supports print and share.
- **Wholesalers and Income.** Admins can track opening dues, expected payment dates, payments, and overdue balances. Android due-date reminders and weekly, monthly, or yearly collection schedules are available under **Wholesalers**. Recording a collection uses the normal payment flow. Income shows cash and online customer receipts by day, month, or year using Kolkata dates.
- **Supplier purchases.** Under **Admin → Purchases**, choose a saved supplier to reuse their firm name, location, and mobile number, or add a new supplier. Contact fields can be edited when saving a new purchase. Each supplier card shows total outstanding due and expands to show separate purchases, delivery details, and payments. Payments are applied to the selected purchase.
- **Contact fields and motion.** Phone numbers are optional and must contain exactly 10 digits when supplied. Admin's five tabs support swiping and a sliding navigation indicator. Sign-in, stock saves, deletion and undo, and supplier card expansion provide visual feedback and respect reduced-motion settings.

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
13. [Bill transportation and packing charges](supabase/migrations/20261217150000_bill_charges.sql)
14. [Supplier purchases and payment ledger](supabase/migrations/20261217160000_supplier_purchase_ledger.sql)
15. [Fix stock corrections for bundles and loose stock](supabase/migrations/20261217235000_fix_stock_corrections.sql)
16. [Wholesaler collection schedules and linked payments](supabase/migrations/20261218120000_wholesaler_collections.sql)
17. [Add and rename stock variants](supabase/migrations/20261218130000_whole_box_variants.sql)
18. [Link purchases from the same supplier](supabase/migrations/20261218140000_supplier_purchase_link.sql)

Apply the supplier-link migration before syncing purchases from a build that uses SQLite v27. It adds the cloud field that preserves supplier grouping between devices.

Supabase Auth maps usernames to `username@sumantraders.app`. The corresponding `public.profiles` row uses the Auth user's UUID as its `id` and has the `admin` or `staff` role. Once an admin can sign in, use **Settings → Staff accounts** to create staff through the deployed `manage-staff` Edge Function.

## Local data and sync

- SQLite stores data in `bangles.db`. The app upgrades the schema to version **27** automatically on launch. Version 27 adds supplier links to purchase records.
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
flutter build apk --release --split-per-abi
adb -s <device_id> install -r build/app/outputs/flutter-apk/app-arm64-v8a-release.apk
```

Use `flutter run --profile -d <device_id>` on a physical Android device to measure performance. Startup, sign-in, tab, frame, and sync timings appear in the Flutter logs. Add the same Supabase Dart defines when the build needs cloud access.

Branding configuration lives in `pubspec.yaml`. To regenerate Android branding assets, run `dart run flutter_launcher_icons` and `dart run flutter_native_splash:create`.
