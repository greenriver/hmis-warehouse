## HmisCsvTwentyTwentyFour README

This driver holds the read-only models for historical FY2024 HMIS CSV imports (the `Loader` and `Importer` tables and classes that
existing import logs and staged rows reference).

It no longer imports or exports data. New uploads are migrated to the current HUD format and processed by
`HmisCsvImporter::Loader` and `HmisCsvImporter::Importer`.

`Loader::Export#load_from_csv` is kept so the auto-migration can read `Export.csv` with the source version's class.
