# PocketLedger · FYP1

An offline Flutter app for a 14-week semester. Scan a receipt, check its original, and decide what to save. A draft never changes the available balance. The ledger accounts for confirmed purchases, opening funds and received aid in integer sen. It shows pending aid separately.

[Acceptance results](docs/ACCEPTANCE.md) · [Test output](docs/flutter-test.txt) · [Desktop reference metrics](docs/reference-desktop/EVALUATION.md)

## Android demo

Install the 1.0.2 demo APK over the previous demo and choose **Update** to keep your data. Existing purchases keep their original category until edited. The app can suggest categories for individual items on new receipts. Review the suggestions before saving.

The local build is at `build/app/outputs/flutter-apk/app-release.apk`. Transfer it to a test phone and open the file to install. This release-mode build uses the local Android debug key for the demonstration. Configure a private release key before store distribution. The APK and signing keys are excluded from Git.

1. Create a semester, pick the start date and divide the plan among categories. The term covers 98 calendar days including breaks.
2. Add funding as pending or received. Use **Mark received** for a payment against pending funding.
3. On Home, choose **Scan** for a photo, JPG, PNG or PDF. Use one receipt per document, up to 16 MiB, 25 megapixels per image or rendered page, and five pages. If a photo looks blurry, retake it, choose another image or continue and check for mistakes. Keep the original on the phone.
4. Use **View original** to zoom and switch pages. Check the merchant, date, total and items. Choose a category for any unrecognized item and change any suggestion you disagree with. Check **Category totals** before saving. Manual entries and receipts without items use a single category. **Finish later** keeps a draft. Only save after checking the printed total. If the same purchase appears again, open the saved entry or provide a distinct time or reference and a reason.
5. Use **Manual** for a stall without a receipt. Check the donut and the dated week in Budget. Select a row in Expenses to review or correct it. Closing a semester preserves its history and carries forward positive cash once.

### How split receipts work

A receipt is one purchase. Home, Expenses and Budget use each category’s share. With RM20 of food, RM10 of stationery and RM1.80 tax, Food gets RM21.20 and Academic gets RM10.60. The balance drops by RM31.80 once. Filtering by Academic shows its share. Tap the purchase to view or edit the whole receipt.

The app groups line totals by category. Put a line discount in the category it reduces. The app shares tax, fees, receipt discounts, rounding and any confirmed difference in proportion to the category amounts, assigning spare sen by largest remainder. Splitting across categories needs a price on every line. If items are missing, correct the lines before accepting a difference.

## Build from source

The Windows build used Flutter 3.50.3, Dart 3.14.3, the Android Studio JBR and Android SDK platform 36. Run from this directory with Flutter on PATH. Adjust the SDK paths if installed elsewhere. Initial dependency downloads need network access on the build machine.

```powershell
$env:ANDROID_HOME = "$HOME/develop/android-sdk"
$env:JAVA_HOME = "C:/Program Files/Android/Android Studio/jbr"
flutter pub get
flutter analyze --no-pub
flutter test --no-pub --concurrency=1 --reporter expanded
flutter build apk --release
```

For the Windows fallback and blur tests, set `$env:ORT_DLL` to the absolute path of an x64 ONNX Runtime 1.22+ `onnxruntime.dll` before running the tests. The tests can also use the existing v2 workspace runtime. Without either, the runtime-dependent Windows tests are skipped. The Android build bundles its own runtime.

For the native integration test, connect a test Android phone with debugging enabled. Use `flutter devices` to get its ID, then run `flutter test integration_test/offline_test.dart -d DEVICE_ID`. The test creates synthetic images, a two-page PDF and a separate ledger. The physical acceptance run uses the installed release APK with the laptop disconnected. See [the device checklist](docs/ACCEPTANCE.md#phone-verification).

## Implementation

| Area | Files and behavior |
| --- | --- |
| UI | `lib/ui/` contains the Material 3 shell, Home chart, filters, setup, funding, receipt review and correction. The main tabs retain state. Wider layouts use an expandable preview or a side-by-side review. |
| Import | `lib/scanner/scanner.dart` checks the file, looks up previous imports, and runs document processing in a background isolate. PDFx renders pages locally. Bundled ML Kit Latin text recognition supplies boxes. `preprocessing.dart` handles orientation, contrast, paper geometry, skew and a faded pass. |
| Recognition | `features.dart`, `patterns.dart`, `layout.dart` and `hybrid.dart` implement spatial grouping, numbered tables, 96 row features, 48 candidate features, ONNX inference and calibration. Android uses Microsoft's ONNX Runtime 1.22.0 AAR via the Dart binding. |
| Confirmation | `audit.dart` checks amounts and identifies uncertain fields. `lib/data/allocations.dart` suggests categories from English and Malay keywords and calculates each share in sen. `lib/data/rules.dart` holds money, dates and purchase identity rules. `case_fold.dart` contains the Unicode 15 default case-fold mapping for matching the reference service. |
| Persistence | `lib/data/ledger.dart` applies both bundled migrations with foreign keys, writes expenses and funding in transactions, rejects stale edits, and returns the saved result on a matching retry. The app keeps originals and previews in private storage. |
| Recovery | `lib/data/backup.dart` is a maintenance API. Close the database, then call `LocalBackup.save` with the ledger file, receipts folder and a new ZIP path. Restore into a new directory with `LocalBackup.restore`. Keep these unencrypted archives private. See `test/backup_test.dart`. |

The APK requires no laptop service, account, cloud storage or Python runtime. Uninstalling the app or clearing its data can remove the local ledger and receipt files. Android automatic backup is disabled.

## Reference and scope

The original ONNX file, calibration JSON and SQL migration were copied directly from Project Development FYP 1 v2. No training, fine-tuning or recalibration was performed. The source files under `assets/` are byte-preserved in Git. Desktop benchmark files under `docs/reference-desktop/` describe the supplied v2 work. Phone metrics are pending.

The app uses ML Kit and Dart image processing. The [offline fallback](lib/scanner/offline_ocr.dart) uses the pre-trained PP-OCRv6 small detection and recognition models distributed with RapidOCR 3.10.0. Both files were copied unchanged from the existing v2 installation. The character list comes from the recognizer metadata. See the [RapidOCR license](assets/ocr/LICENSE) and [model checksums](docs/ACCEPTANCE.md). No receipt images are required for the synthetic tests.

The four reference comparisons cover fixed recognition boxes. They establish parity on those inputs only. The mobile forms reject malformed thousands separators and exponent notation, and require explicit confirmation for a receipt without usable line items.

## Widget previews

These are host-rendered Flutter widgets at 390 dp with fictional entries. Phone captures are pending.

| Home | Scan | Review |
| --- | --- | --- |
| ![Home](docs/previews/home.png) | ![Scan](docs/previews/scan.png) | ![Review](docs/previews/review.png) |

[Item category](docs/previews/item.png) · [Manual entry](docs/previews/manual.png) · [Expenses](docs/previews/expenses.png) · [Funding](docs/previews/funding.png) · [Budget](docs/previews/budget.png)

