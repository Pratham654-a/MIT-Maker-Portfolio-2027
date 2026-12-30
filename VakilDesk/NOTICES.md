# Third-party notices and credits

This file records the third-party credit and rights information for this candidate.
It preserves the earlier notice's information and adds no licence grant.

- No dependency source trees, prebuilt dependencies or native binaries are included
  in this candidate. Retain upstream notices and verify licence terms before
  distribution.
- The application declares `publish_to: 'none'` and includes no `LICENSE` file. No
  authority to redistribute the app is assumed; confirm authorship and rights first.
- Flutter and the Dart SDK, Material UI and icons, Cupertino icons, sqflite/SQLite,
  Google ML Kit, notification, PDF, image, file-picking, sharing and other
  dependencies retain their own terms. See `pubspec.lock` for full identities and
  `android/` Gradle/manifest declarations for platform components.
- Review model, font and icon rights separately. The widget tests reference system
  preview fonts (Material fonts via `FLUTTER_ROOT`; Segoe UI Symbol and Nirmala UI
  via `WINDIR`); no font files are bundled in this candidate.

## Direct dependencies (resolved in `pubspec.lock`)

| Package | Version | Kind |
| --- | --- | --- |
| flutter | SDK | runtime |
| material_ui | 1.11.1 | runtime |
| cupertino_icons | 1.0.9 | runtime |
| sqflite | 2.4.6 | runtime |
| path | 1.9.1 | runtime |
| file_picker | 13.4.1 | runtime |
| path_provider | 2.1.6 | runtime |
| open_filex | 5.0.0 | runtime |
| pdf | 3.13.1 | runtime |
| printing | 5.15.1 | runtime |
| share_plus | 13.3.1 | runtime |
| image_picker | 1.2.4 | runtime |
| google_mlkit_text_recognition | 1.0.3 | runtime |
| image | 4.13.1 | runtime |
| crypto | 3.0.8 | runtime |
| flutter_local_notifications | 23.2.0 | runtime |
| timezone | 0.11.2 | runtime |
| flutter_test | SDK | development |
| flutter_lints | 6.0.0 | development |
| sqflite_common_ffi | 2.4.8 | development |

The lockfile contains 126 resolved packages in total. Declared licence identifiers
are not embedded for Dart packages; inspect each package's own licence before
distribution. Android Gradle/Google Play services components may carry additional
terms (for example ML Kit).

## App identity, data and assets

- VakilDesk and its app icons are the project's own name and simple vector drawables
  under `android/app/src/main/res`; no third-party organisation logo is included.
- All sample parties, courts, emails (`aarav@example.com`, `meera@example.com`),
  case numbers and dates are fictional or reserved example values. No real court
  record, client data, scanned diary or school document is included.
- The evaluation build follows a synthetic-only configuration; no production
  endpoint, API key, signing keystore or credential is present.
