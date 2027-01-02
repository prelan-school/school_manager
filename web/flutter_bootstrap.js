{{flutter_js}}
{{flutter_build_config}}

// Omit serviceWorkerSettings so Flutter's deprecated self-unregistering
// flutter_service_worker.js never overwrites or removes /sw.js on scope '/'.
_flutter.loader.load();
