# Changelog

All notable changes to JCore will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/).

## [Unreleased]

### Changed
- Renamed the JUX definition source file from `uidef.dart` to `uxdef.dart`, then updated its public export and internal imports. The definition format is unchanged.

### Added
- Added the generic `SurfaceLayoutDefinition` catalog for single, dual, triple and four-Panel Surface arrangements.
- Clarified that Surface column and slot keys identify geometry. Host applications own Panel route and accessibility identities.
- Collection view preference storage in `SurfaceController`
  - Preference persists across workspace sessions
  - Initialized automatically on workspace activation
  - Prevents unnecessary panel rebuilds when toggling collection view
- 7 unit tests for collection view preference behavior in `test/jux/collection_view_preference_test.dart`

### Fixed
- `selectDomain()` now correctly passes authorization headers to API requests
  - Resolves authentication failures during domain selection after login
  - Headers properly include credential token from active session

### Technical Details
- **Files Changed:**
  - `lib/src/jux/surface_controller.dart` - Added preference storage
  - `lib/src/jux/workspace_controller.dart` - Added preference initialization
  - `lib/src/metax/api_gateway.dart` - Fixed auth header propagation
  - `test/jux/collection_view_preference_test.dart` - New test suite

### Performance
- Collection view toggle no longer triggers full panel rebuild
- State preservation improved for record panel interactions
