# quick-label — Agent Instructions

quick-label is a native macOS project. These rules apply to every coding agent working in this repository.

## Platform & language

- Target **macOS 14+**.
- Follow modern Swift 6 conventions: strict concurrency, `async`/`await`, and the `@Observable` macro for state (not `ObservableObject`).

## Build & verify

- Always build so that a valid `.app` bundle is produced inside this folder (for example in `./build/`).
- Verify the project builds with zero compiler errors before finishing any task.

## Installing & launching

- Never move or copy `.app` bundles manually to `/Applications` or `~/Applications`. Octo watches `./build/` and automatically syncs, signs, and relaunches updated bundles.

## Bundle identity

- Keep the `CFBundleIdentifier` in `Info.plist` stable (`com.local.quick-label`) so macOS TCC permissions persist across rebuilds.

## Paths

- Use relative paths (`./build/`) and `$HOME` in scripts — never hardcode machine-specific `/Users/<name>` paths.

## Dependencies

- No third-party Swift packages are enabled. Prefer Apple frameworks, and ask before adding a dependency.
