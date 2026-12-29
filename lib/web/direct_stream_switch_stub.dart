/// Native desktop builds have no page meta tag; they rely on the build flag
/// and the Worker-provided `directStream` field in `/api/events/directory`.
bool directStreamMetaEnabled() => true;
