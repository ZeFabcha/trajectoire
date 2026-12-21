# Trajectoire Privacy Policy

[Getting started](docs/index.md) · [Support](docs/support.md) · [Français](docs/fr/privacy.md)

**Last updated 18 December 2026** · Chatelain Fabrice

This policy covers Trajectoire for iPhone and iPad, its widget and its Apple Watch companion.

**Your vehicle history is analysed on your device.** Trajectoire does not send your readings to the developer. You can import a ZIP from Files without creating an account or signing in. The app has no advertising, tracking or third-party analytics SDKs.

## What the app processes and why

- **Vehicle readings.** The app reads timestamps, odometer values, speed, gear selection, driving inputs, battery measurements, estimated range, charging power and tyre pressures from your XPENG exports. When available, it also reads steering, acceleration, motor speed, torque and motor temperature. It uses these readings to reconstruct trips and charging sessions and calculate statistics.
- **Vehicle identity and imports.** During import, the app reads the vehicle identification number (VIN). It stores a SHA-256 fingerprint as the vehicle identifier. It also keeps the last four VIN characters for display in My garage. The same VIN produces the same fingerprint, so records can be linked across exports. The import log also records file fingerprints, dates, time ranges and reading counts to detect duplicates.
- **Information you enter.** The app uses vehicle names and models, rates, charging locations by category (such as home or work), invoice amounts, lease terms, expenses, notes, battery capacity and service dates or mileage thresholds to personalise reports and reminders. It saves your chart favourites, layout and device preferences.

## Where data is stored

Trajectoire stores the garage and vehicle histories in the app’s protected storage on your device. It uses iOS file protection for these files and marks their folder for exclusion from system backups. Keep a separate backup if you want to restore a vehicle later.

Device preferences, screen layouts and reminder identifiers are stored separately and may be included in device backups. The widget summary also uses separate storage.

The optional **App lock** uses Face ID, Touch ID or your device passcode. The system performs authentication. Trajectoire receives the result and cannot access your biometric data. The lock does not cover exported files, widget or watch summaries, or notification previews.

## Optional services and permissions

### XPENG portal

**Open XPENG portal** opens the XPENG website outside Trajectoire, in Safari or your default browser. Your browser manages the session and cookies. XPENG and its service providers can process sign-in details, network information, cookies and export requests under the [XPENG Privacy Policy](https://www.xpeng.com/policy). Trajectoire has no access to your password or browser session.

Save your ZIP to Files and select it in Trajectoire. After a successful import, the app only deletes the selected originals if you choose **Delete from Files**. Deletion can propagate to other devices through your storage provider. Your imported history stays in the app. If deletion fails, check the listed files in Files. At launch, Trajectoire still cleans up private temporary downloads left by older versions.

### Files, backups and sync

You choose which files to import and where to save exports. A vehicle backup contains its readings, fingerprints, the VIN suffix when available, import log, settings, invoices, logbook and saved charts.

A CSV contains daily statistics. Suggested filenames for CSVs and manual backups can include the first eight hexadecimal characters of the VIN fingerprint. PDFs show the vehicle name or, by default, the model or XPENG label and the short fingerprint when available. They can also show expenses and lease estimates. **Trajectoire does not encrypt these exports.** Keep them in a private location.

When you enable sync, the app saves a reference to the selected folder on your device so it can access it again. It can automatically write unencrypted vehicle backups there and merge readings and recover a missing VIN suffix from other copies. Automatic filenames contain a timestamp and a random identifier for that folder connection.

When setting up an empty garage, the app can also restore vehicle settings and notes from a backup in the folder. If you choose a cloud folder, its provider handles storage and transfer. For iCloud Drive, see the [Apple Privacy Policy](https://www.apple.com/legal/privacy/en-ww/). Anyone with access to the folder may be able to read its contents.

### Widget, Apple Watch and notifications

Widget and Apple Watch sharing are off by default. You can enable each separately in **Settings**. Both summaries include your distance unit. Each shows a summary of the active vehicle and can switch to another vehicle when your selection changes.

- **Widget.** The app writes the latest reading date, monthly distance, consumption, recent daily distances and available lease balance to a shared folder on the device.
- **Apple Watch.** The app sends the latest reading date, monthly distance and available lease balance to your paired watch.
- **Local reminders.** If you enable reminders and allow notifications, the app can schedule import, service and lease reminders on your device for each vehicle with a report. They may appear on your lock screen.

## Retention, deletion and your choices

Trajectoire keeps your vehicle history locally until you clear, replace or remove it. Clear history in **My data** or remove a vehicle in **My garage**.

- **Clear history** removes readings, the import log and charging invoices. It disconnects the sync folder and keeps the VIN fingerprint and suffix, vehicle profile, rates, lease, logbook and favourites.
- **Remove this vehicle** removes the vehicle and its VIN fingerprint and suffix from My garage. The app attempts to delete the old local files. If cleanup fails, a file may remain on the device. Trajectoire shows a warning in **My data**, where you can retry deletion. It also retries at launch. Other vehicles, external copies and your XPENG account remain unchanged.
- **Disconnect folder** stops future sync for that vehicle. Restoring a backup also disconnects that vehicle’s folder. Each connection normally keeps its three most recent automatic copies. Older modified files, manual exports and copies from other connections may remain. Delete external files separately on your devices and with your storage provider. Reconnecting a folder can restore readings.
- **Turn off sharing or reminders** to stop updates. The widget or watch may show an earlier summary until it refreshes or reconnects. Previously delivered notifications may still be visible. You can also revoke notification permission in system settings.

## Support and privacy questions

Chatelain Fabrice provides support through [GitHub Issues](https://github.com/ZeFabcha/trajectoire/issues). The developer can read the information you choose to post. GitHub hosts these discussions and processes activity on its services under the [GitHub Privacy Statement](https://docs.github.com/en/site-policy/privacy-policies/github-general-privacy-statement).

**Treat issues as public.** Do not post personal details, credentials, VINs, exports, backups or invoices. For a general privacy question, describe the feature involved. The developer cannot access or erase your on-device history remotely. For data held by XPENG, GitHub or a storage provider, use that service’s privacy controls or contact the provider.
