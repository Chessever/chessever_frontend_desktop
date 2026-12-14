import 'import_storage_flush_io.dart'
    if (dart.library.js_interop) 'import_storage_flush_web.dart'
    as platform;

/// Makes a committed batch durable before its cursor moves (hub
/// import-progress contract 4.2, 4.8). On desktop the file flush already
/// did; in the browser this awaits the IndexedDB save of the file system.
/// False means the save failed (storage full): the batch does not count.
Future<bool> persistImportStorage() => platform.persistImportStorage();

/// Whether this window may run the stored jobs and write the job store:
/// always on desktop; in the browser only the tab that saves the files
/// (another tab shows them as running elsewhere).
bool importJobsOwnStorage() => platform.importJobsOwnStorage();
