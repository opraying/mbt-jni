# Changelog

## [0.1.15] - 2026-12-12

_Changes since `398172a5fa3aa19758aeb15e5001bba7bd2f9c55`_

### Bug Fixes

- fix(package): ship only packages and standard docs (#2) (`5db8d1a`)

## [0.1.14] - 2026-12-12

_Changes since `4b492458ef988d51aa2e2adbd65c50da5561691e`_

### Performance & Refactors

- refactor(prebuild): port prebuild hook to MoonBit (.mbtx), drop the node dependency (`378a0a8`)

## [0.1.13] - 2026-12-12

_Changes since `ebbac0a94caac25b8f98e5a1d277eabebcef5faa`_

### Features

- feat(jni): Location/NFC/Speech/MediaSession bindings, window security, IME, and runtime updates (0.1.11) (`70b19bf`)
- feat(jni): Wear OS Jetpack, AAB packaging, NDK MediaCodec & MotionEvent batch, system overlays, and Play Store DEX compliance (0.1.9) (`5f6ab1e`)
- feat: typed multi-method interface ::implement, async Activity permissions/results, event-driven SensorStream, and host-stub CI gate (0.1.8) (`1343243`)
- feat(jni): complete JNI/NDK primitives, cold-start bootstrap, AAudio input, DrawBatch clear, and Nsd/BLE/Camera2 (0.1.6) (`780290b`)

### Bug Fixes

- fix(jni): harden FFI/GIL runtime, deferred ref cleanup, tests & sanitizer scripts, bump to 0.1.12 (`6d87483`)
- fix(runtime): add missing non-Android host C stubs for 2..5-arg direct invokers (0.1.7) (`f5973b8`)

### Performance & Refactors

- perf(JniRuntime): eliminate Perceus field-drop explosion in fire_life and lazily init waiter maps (`ebbef24`)

### Other Changes

- test(JniTools): use /tmp for empty-dir wbtest to avoid in-repo _build (`a360589`)
- chore: remove hardcoded home-directory paths (`aef020e`)
- docs: align AGENTS, README, and CHANGELOG with the opraying notes (`f7de15c`)
- chore: bump version to 0.1.13 (`d1b750c`)
- JniRuntime: zero-GIL MainLoopWaker, main-looper NDK callbacks, and wake_raw_fn_addr (`d9a856d`)
- build: moonfmt generated bindings, drop legacy prebuild.py (`bb0dbcc`)
- build(android): restrict dynamic exports via version script and enable safe ICF (`301eb1b`)
- docs: align the README row_view example with examples/hello (`c3a2ff5`)
- docs: unify AGENTS.md to standard mbt-* template (`4db68e4`)
- docs: add Hand-written sources map to README (`1b35a88`)
- chore: manage generated bindings via mbt-generated submodule and tracked symlinks (`fa534c0`)
- docs: rewrite the README around scripts, design, and an example (`0fc8f62`)

All notable changes to this project are documented here. The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

## 0.1.13

- Version currently recorded in `moon.mod`. Earlier changes are in the git history.



