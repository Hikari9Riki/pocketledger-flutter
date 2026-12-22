# FYP1 verification · 22 December 2026

PocketLedger 1.0.2+3 for Android, based on Design v5 at `3d02d92`. Windows host, Flutter 3.50.3, Dart 3.14.3. The [recorded sequential run](flutter-test.txt) passed all 59 tests. Static analysis found no issues.

**Physical acceptance is pending.** There was no connected phone. The local Android emulator did not reach an online state. No phone timing, phone screenshots or native integration results are claimed.

## Verified release artifact

The local APK at `build/app/outputs/flutter-apk/app-release.apk` is 169,929,016 bytes. Android Build Tools 36.0.0 verified the v2 signature from the demo debug key. The application ID is `my.pocketledger.pocketledger_mobile`, minimum API 24, target API 36. The merged release manifest requests neither internet access nor network state. The archive includes the Latin recognition assets and OCR and ONNX libraries for arm64-v8a, armeabi-v7a and x86_64.

| File | SHA-256 |
| --- | --- |
| PP-OCRv6_det_small.onnx | `090f04abcd9d9a7498bc4ebf677e4cb9bdce1fe4197ddb7e529f1ef44e1ff94f` |
| PP-OCRv6_rec_small.onnx | `6f327246b50388f3c176ae304bd95767ea6dc0c9ae92153ef8cbe210b3c14884` |
| app-release.apk | `17608a54f936bc232c4401ebe101881471546889c677511c8d5f1c4277938121` |
| receipt_hybrid_v2.onnx | `73db48b9e0407ce3e99f5698abb87d532ca9f5dd77141f193e36713f9faadd90` |
| calibration_v2.json | `6209f7c4116a4a3ff11fd442fea5eba11f366f1bdf0400d3941f5293222214aa` |
| 001_initial.sql | `f104de0a3c92439002adf0ddaf1f1e0df5aeeacd9acb61d984b32b1dc0b9e30e` |

The last three checksums match across the original v2 files, Flutter assets and decompressed APK entries. The Android build reported a future Kotlin Gradle Plugin compatibility warning for `file_picker`. Recheck this dependency before upgrading Flutter.

## Test evidence

The [acceptance suite](../test/acceptance_test.dart) starts independent cases with RM100 opening funds, RM1,200 received, RM2,000 pending and RM350 spent. Initial available cash is RM950. Food and Transport each have a plan of RM700. Tests use the app's SQL migration with a local SQLite database via FFI. Each row records the expected behavior observed by the host assertions. A device check in the last column remains open.

| Case | Host input | Observed result | Phone check |
| --- | --- | --- | --- |
| F1 | JPG and PNG, supplied recognition boxes | Two drafts with two items and RM28.50 each. Available stayed RM950. | Real photo recognition and previews |
| F2 | Two ordered pages with one final amount | One two-page draft with RM28.50 and two items | Native PDF rendering and recognition |
| F3 | Damaged, oversize and excessive pixel counts | Invalid input rejected before posting | File picker error recovery |
| F4 | Blur and missing total | Warning and missing amount retained for review | Faded print, retake and manual fallback |
| F5 | Correct date and confirm RM28.50 Food | RM921.50 available, RM471.50 Food remaining and corrected purchase identity | |
| F6 | Reimport the same file | Existing record reused without a second debit | |
| F7 | Altered bytes and equivalent manual details | Matching purchase blocked. Unicode merchant and reference folds checked. | Rephotograph a receipt |
| F8 | Two RM7.50 meals with different references | Reason required. Reusing a reference blocked. Available became RM935. | |
| F9 | Submit the same save twice | One result, RM921.50 available. A failed insert rolled back the receipt update. | |
| F10 | Add RM500 expected aid | RM2,500 pending and RM950 available | |
| F11 | Receive RM2,000 twice with one request | RM2,950 available and RM0 pending | |
| F12 | Receive RM500 and retry | RM1,450 available and RM1,500 pending. Competing payments cannot exceed the remainder. | |
| F13 | Test both boundaries and adjacent dates | Days 1 and 98 accepted in weeks 1 and 14. Out-of-range dates rejected. Shares preserve the exact plan. | |
| F14 | Manual RM7.50 lunch | RM942.50 available. No receipt required. | |
| F15 | RM1,000 Food purchase | RM50 cash shortfall and RM500 over plan | |
| F16 | Close with RM100 remaining and retry | One successor with RM100 opening funds and preserved plans | |
| F17 | Close and reopen SQLite, restore a ZIP separately | Draft, expense, aid and linked receipt data recovered | Force-stop and launch again |
| F18 | Inspect release manifest and model checksums, execute ONNX locally | Bundle checks passed | Cold launch and scan in airplane mode |
| F19 | RM7.50 on 16 November 2026 | Week 7 includes it. Week 8 begins 23 November and the term ends 10 January. | |
| F20 | Change RM28.50 to RM26.50 and retry | RM923.50 available. One correction with the original receipt link | |
| F21 | Move RM10 Food from week 4 to Transport in week 7 | Spending stays RM360. Stale and closed edits rejected. | |
| F22 | Repeat, then provide distinct time and reason | Equivalent times blocked. Valid separate purchases allowed. Edits rechecked. | |
| F23 | Rehearse a local file, confirmation, duplicate, payment and database restart | RM1,421.50 available and original bytes retained | All five journeys with laptop off |
| F24 | Resize, change text scale, simulate camera denial and lifecycle changes | Layout, fallback choices, draft edit, selected page, enhancement and zoom checks passed | Real denial, gestures, rotation, background and resume |

## Additional coverage

- [Category splits](../test/item_categories_test.dart) cover English and Malay suggestions, ambiguous names, manual choices in the [review screen](../test/interface_test.dart), missing prices, invalid categories, discounts, rounding ties, migration and restart. A RM31.80 purchase with RM1.80 tax contributed RM21.20 to Food and RM10.60 to Transport. Saving again or moving everything to Food left the available balance at RM918.20.
- The scanner checks the variance of the grayscale Laplacian against the existing threshold of 60. This measures edge sharpness and does not estimate the probability that a price is right. A blurred test image prompted before recognition. Canceling, retaking and choosing another photo left no draft or scan folder. Continuing kept the warning and the original balance. PDFs skip the photo prompt.

- [Offline recovery](../test/offline_ocr_test.dart) feeds generated JPG and PNG receipts through the packaged PP-OCR and hybrid models. The primary reader is simulated as throwing an exception or returning an empty result. Both yield the expected RM28.50 and date. A separate worker test verifies the background request for fallback assets, the saved draft, duplicate reimport and unchanged funds. If both readers fail, the original and previews remain available in Review with the total blank.
- Both camera and gallery now distinguish selection failures from later processing failures. Test both again on the release APK, including denial and reselecting the same image. Review the item totals before confirming.
- [Receipt pipeline](../test/widget_test.dart) uses a real ONNX runtime on Windows. Four [v2 fixtures](../test/reference.json) compare all 96 row and 48 candidate inputs within 0.000001 and check the resulting headers, summaries, confidence values and item fields. The JPG, PNG and PDF worker test simulates the native OCR and PDF channels.
- [Interface checks](../test/interface_test.dart) cover 320, 360, 390, 430, 600, 840 and 1280 dp at normal and double text scale. They select week 14, change category and check the retained controller, offset and 150 ms transition.
- [Widget journey](../test/journey_test.dart) covers launch, scan options, manual purchase, saved detail, a partial payment, budget and reopening an edited draft. [Preview images](previews/) come from the host renderer.
- [Recovery](../test/backup_test.dart) restores a closed ledger and its original from a private ZIP into a new directory.
- [Desktop evaluation](reference-desktop/EVALUATION.md) and [raw metrics](reference-desktop/evaluation.json) are historical, copied unchanged. The original report lists 96 held-out examples after quarantine, 62 after deduplication and 19 campus examples. These metrics apply to the desktop pipeline.

## Phone verification

1. Run the [Android integration test](../integration_test/offline_test.dart) on a connected test phone first. It submits synthetic JPG, PNG and PDF files to the native processing path and records per-file elapsed time and process RSS. It does not replace the independent offline demonstration.
2. Install the release APK. Record its SHA-256, the device, Android version, RAM and display width. Prepare local receipt files. Turn the laptop off, enable airplane mode, disable Wi-Fi and mobile data and cold-launch the app.
3. Create a term and the amounts above. Capture a photo, import a JPG, a PNG and a two-page PDF, then check blur, rejection and camera-denial recovery. Inspect the original, zoom, change pages, edit a draft, switch apps, resume and confirm. Check the F5 amounts.
4. Repeat the upload, enter a manual lunch, correct a saved expense, receive part of the aid and inspect spending, dated weeks and category limits. Check filters, reduced motion, large text, screen-reader labels, resizing and rotation. Leave another draft open. Force-stop, reopen and verify the ledger, draft, originals and previews. Check rollover in a separate term.
5. Test an update with existing purchases. Try a blurry camera photo and a blurry gallery image. Retake one and continue with the other. Check a mixed receipt, change a suggested category and verify the category shares, donut, budget and cash balance. Open a filtered share and edit the whole purchase.
6. Record actual outcomes, screen captures and failures. Measure warm scan p50 and p95, memory delta from baseline and frame timing on the device. The targets are 3.5 s, 6.0 s, 350 MB and 60 fps. A single RSS sample cannot establish a memory delta or a percentile.

