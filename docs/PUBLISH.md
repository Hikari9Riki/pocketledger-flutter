# Publish PocketLedger v1.0.2

Use PowerShell in the Flutter repository, the directory containing `pubspec.yaml`. Check that the current branch is `main` and that `origin` is `Hikari9Riki/pocketledger-flutter`. Keep the parent design repository separate.

## 1. Verify the demo

Install the verified APK over the previous demo with **Update**. Keep the existing app installed so its local ledger stays intact. Check that previous purchases still show their original categories. Try a blurred camera photo and gallery photo, then a mixed receipt. Change a suggestion and check that the category totals add up to the receipt total. See [the phone checklist](ACCEPTANCE.md#phone-verification).

```powershell
git status -sb
git remote -v
git log -1 --oneline
Get-FileHash -Algorithm SHA256 .\build\app\outputs\flutter-apk\app-release.apk
```

Compare the hash with [the verification record](ACCEPTANCE.md#verified-release-artifact). A rebuild can change the hash. Upload the exact verified APK.

## 2. Review the changes

```powershell
git add -- README.md docs/ACCEPTANCE.md docs/flutter-test.txt docs/PUBLISH.md pubspec.yaml
git add -- assets/db/002_expense_allocations.sql lib/data/allocations.dart lib/data/ledger.dart
git add -- lib/scanner/audit.dart lib/scanner/scanner.dart lib/ui/app.dart lib/ui/dashboard.dart lib/ui/review.dart
git add -- docs/previews/review.png docs/previews/item.png test/journey_test.dart
git add -- test/interface_test.dart test/item_categories_test.dart test/offline_ocr_test.dart
git diff --cached --check
git diff --cached --stat
```

Check the staged paths before committing. Keep receipts, videos, signing keys and build outputs private. Attach the demo APK separately through Releases.

## 3. Commit and push

Run each command after the previous one succeeds. If Git reports a conflicting tag or the remote has moved ahead, stop and reconcile the difference. Avoid force-pushing.

```powershell
git commit -m "Warn about blurry photos and split receipt spending by item category"
git tag -a v1.0.2 -m "PocketLedger 1.0.2"
git push --atomic origin main refs/tags/v1.0.2
```

## 4. Upload the Android demo

1. Open [New release](https://github.com/Hikari9Riki/pocketledger-flutter/releases/new?tag=v1.0.2) and select the existing tag `v1.0.2`.
2. Title the release **PocketLedger Flutter v1.0.2**. Suggested notes follow.
3. Attach `build/app/outputs/flutter-apk/app-release.apk` and include its SHA-256 from step 1. Wait for the upload to finish.
4. Choose **Publish release**, then check [the release page](https://github.com/Hikari9Riki/pocketledger-flutter/releases/tag/v1.0.2) for the APK.

> The app warns when a receipt photo looks blurry and lets you retake it, pick another image or continue. Check the suggested category on each item and change it if needed. Mixed receipts count once and show the correct share in each category. Existing purchases keep their categories. Install the demo APK over your previous version and select Update to keep your data.
