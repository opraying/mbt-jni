# jni (`mbt-jni`)

MoonBit bindings to JNI and the Android SDK (`opraying/jni`, `native` target). UI and logic stay in MoonBit; the Activity class (`mbt.runtime.MbtActivity`) is emitted as JVM bytecode at pack time with no Kotlin or Java source in apps.

## Layout

| Path | Role |
| --- | --- |
| `JniRuntime/` | Hand-written C trampolines over `JNIEnv`, global-ref `JObject`, GIL, `JLocal`, `JWeak`, `CallBox` |
| `JniEncode/` | Pure MoonBit JVM descriptor parser |
| `JniTools/`, `JniGen/`, `JniHostGen/` | Classfile reader/writer, `*.generated.mbt` generator (`JniTools/TRANSLATOR.md`), pack-time Activity bytecode emitter |
| `JniUi/`, `JniHarness/` | Declarative widget tree diffed onto Android views; device-test harness |
| `JavaLang/`, `AndroidApp/`, `AndroidWidget/`, ... | One MoonBit package per Java package (hand-written overlays + `<Pkg>/*.generated.mbt` symlinks) |
| `generated/` | `opraying/mbt-generated` submodule (branch `jni`); `<Pkg>/*.generated.mbt` are tracked relative symlinks |
| `scripts/` | `jni-build.sh`, `ci.sh`, `check-tree.sh`, `check-min-sdk.sh`, `env.sh`, `prebuild.mbtx`, `gen-androidx.sh`, `pack-sdk.sh`, `android-test.sh` |
| `examples/` | Emulator apps (`counter`, `hello`, `notes`, `bench`, `abort`, `device-test`) |
| `BUILD.md`, `README.md` | Build/APK/device-test cookbook and human introduction |

## Invariants

- **Generated bindings & package READMEs**: Stubs live in the `generated/` submodule (`opraying/mbt-generated`, branch `jni`) and are linked as tracked `<Pkg>/*.generated.mbt` symlinks. Never edit `generated/` or `<Pkg>/README.md` by hand; after regenerating, commit inside `generated/` (local `.param-cache`/`.run-stamp` stay gitignored inside the submodule) and bump the submodule pointer.
- **No direct `JNIEnv` calls from `.mbt`**: All JNI calls go through `JniRuntime` C trampolines; checked Java exceptions raise `JniError`.
- **minSdk 26 & link flags**: Never use Java APIs above minSdk 26 in `JniRuntime/java` or emitted bytecode (`./scripts/check-min-sdk.sh` enforces it); guard higher-API bindings with `@JniRuntime.require_api`. Keep `-llog`/`-landroid` in `scripts/prebuild.mbtx`, never in `moon.pkg`.
- **UI thread & async**: The Activity entry returns the UI thread; blocking calls suspend on `CallBox` inside `@async` (`start_async`), and UI mutations marshal back via `run_on_main`.
- **Device acceptance & androidx**: Never treat host-only debug tests as runtime acceptance (device tests run under CheckJNI in `--release`). Never crawl Maven POMs from a REPL; use local `JNI_ANDROIDX_DIRS` (`fetch-androidx.sh`).
- **Single-process checking & loop bans**: Always run `./scripts/jni-build.sh check` (one `moon check` process). Never loop `for p in ...; moon check "$p"` or `generate "$p"`, never `rm -rf _build` to switch ABIs (`--target-dir` isolates ABIs), and never run `ci.sh` per file save.
- **No machine-local paths or credentials**: Resolve Android SDK/NDK via `JNI_ANDROID_ENV` + `source scripts/env.sh`.

## Forced Recipes

| # | Situation | Command (from repo root) | Forbidden substitutes |
| --- | --- | --- | --- |
| R1 | Inner loop: one package after translator / `translation-config.toml` edit | `./scripts/jni-build.sh generate <Pkg> --with-deps` then `./scripts/jni-build.sh check` | `for p in ...; generate $p`; `ci.sh` |
| R2 | Emitter schema bump or regenerate default Android platform set | `./scripts/jni-build.sh generate -j 8` then `./scripts/jni-build.sh check` | per-package generate; deleting `generated/.param-cache` |
| R3 | Whole-module 0-warning check after `.mbt` edit | `./scripts/jni-build.sh check` | per-package `moon check` loop; `ci.sh` |
| R4 | Host unit tests (`JniEncode`, `JniTools`, `JniRuntime`) | `./scripts/jni-build.sh test` | — |
| R5 | Tree / symlink / import invariants | `./scripts/check-tree.sh` | — |
| R6 | PR / release gate (**once** at end) | `./scripts/ci.sh` (add `--device` for emulator CheckJNI) | `ci.sh` per save |
| R7 | Consumer SDK tarball | `./scripts/jni-build.sh pack --check` | packing without `--check` |
| R8 | Android APK | `./scripts/jni-build.sh apk <example>` after `source scripts/env.sh` | crawling Maven |
| R9 | Android CheckJNI | `./scripts/jni-build.sh device-test` or `./scripts/ci.sh --device` | treating host test as device acceptance |
| R10 | androidx bindings | `./scripts/gen-androidx.sh -j 8` with `JNI_ANDROIDX_DIRS` | `curl` POM-by-POM from REPL |
| R11 | After `JniRuntime/java` / `JniHostGen` / stub emitter edit | `./scripts/check-min-sdk.sh` | assuming `d8 --min-api` rejects newer APIs |
| R14 | Ignore generate stamp | `./scripts/jni-build.sh generate ... --force` | deleting `generated/` first |
| R15 | README-only refresh | `moon run JniGen --target native -- --readmes` | full generate |
| R16 | Example apps end to end | `./scripts/jni-build.sh apk-smoke` (`ci.sh --smoke`) | hand-launching apps |
| R17 | 32-bit / x86_64 ABI changes | `./scripts/jni-build.sh check-abi` (`ci.sh --abi`) | assuming arm64 covers ILP32 |
| R18 | Whole device suite | `./scripts/jni-build.sh device-test --all` | `for p in ...; android-test.sh -p $p` |

## Guardrails

- **Write-if-changed**: `JniTools` only writes `generated/<Pkg>/*`, `moon.pkg`, or `<Pkg>/README.md` when content differs, and checks `readlink` before touching `<Pkg>/*.generated.*` symlinks so warm `moon check` stays incremental.
- **`--release` Tools & stamps**: `scripts/jni-build.sh generate` runs `JniGen` with `--release` (default `-j 8`); keep `generated/.run-stamp` and `generated/.param-cache` intact.
- **Regression check**: After editing `scripts/{jni-build,ci,pack-sdk}.sh` or `JniTools/`, run `../../mbt-platforms/verify-script-ux.sh` and `../../mbt-platforms/bench-platforms.py --only jni --compare ../../mbt-platforms/.bench/after-opt.json`.
## Workspace & Temporary Files

- **Shared workspace**: Build/test via `source "$HOME/.cache/mbt/workspaces/core/env.sh"` (one shared `_build/` + `ccache`). Never leave in-repo `_build/`, `.mooncakes/`, or `moon.work` (`mbt-workspace ws hygiene --clean`), and keep registry pins only in `moon.mod`.
- **Temp files (`scratchpad/`)**: Put all agent temp files, logs, screenshots, and probes in `scratchpad/` (gitignored & `.moonignore`d) — never `/tmp`, `$TMPDIR`, or `$HOME`. Never commit or import it.
- **Ephemeral workspaces (exception, must expire)**: A non-core workspace is allowed ONLY for an isolated branch override, a custom member subset absent from core, or parallel-session isolation. It MUST be named with task + date (`$HOME/.cache/mbt/workspaces/<task>-<MMDD>` or `scratchpad/<task>-ws-<MMDD>`) and MUST be deleted at task end. Backstop collector: `mbt-workspace ws gc --clean` (default expiry 48h; `core` and `proofs/` are never collected). Unnamed or undated workspaces are garbage by definition.
- **Task-end cleanup contract (proof-only retention)**: A task is NOT done until cleanup runs. Delete every build workspace/directory you created (cache workspaces, trial `*-ws` dirs, in-repo `_build/`, introduced `node_modules/`/`target/`), then run `mbt-workspace ws hygiene --clean`. Retain ONLY acceptance/handoff proof under `scratchpad/proofs/<MMDD>-<task>/`: screenshots of finished pages, trimmed logs for failures/blockers, and a short report — enough for a human to verify the result and continue the work. Limits per proof dir: at most 20 files and 100 MB total (one representative screenshot per page; tail logs and redact secrets). Everything else left in `scratchpad/` becomes garbage. The final reply MUST carry a cleanup line — `Cleanup: deleted <dirs>; proofs retained at <path> (<n> files, <size>)` — no cleanup line means the task is incomplete.
- **Recovery**: Missing/moved repo → re-run `mbt-workspace ws init ...`; isolated branch build → `mbt-workspace ws init --workspace-dir "$HOME/.cache/mbt/workspaces/<branch>" --override <mod>=<dir>`.

## Development & Release Workflow

- **Daily loop**: Load workspace env → edit across repos → run checks/tests → sync `pkg.generated.mbti` (`moon info`) → commit with Conventional Commits (`feat:`, `fix:`, `feat!:`/`BREAKING CHANGE:` for public API changes, `docs:`/`test:`/`chore:` for non-release changes).
- **No manual versioning**: Never bump `moon.mod` `version`, tag `v*`, or run `moon publish` manually; keep `.moonignore` / `.mbtx` prebuilds clean (`mbt-workspace ci package-audit`).
- **Milestones**: Versioning, `CHANGELOG.md`, `moon work sync` pins, `MOON_WORK=off` gating, consumer acceptance, and publishing are automated in `mbt-workspace` (`milestone plan` → `run` → `remote`; see `mbt-workspace/RELEASE_FLOW.md`).

## Platform Notes

- **Android toolchain**: Set `JNI_ANDROID_ENV` to export Android SDK/NDK/JDK 17, then `source scripts/env.sh`. `ANDROID_MIN_API` (26) must match `min_sdk` in `JniTools/translation-config.toml`; `ANDROID_API` (35) is compile/target SDK. Cross-compiles use `MOON_CC=scripts/android-cc/cc` with per-ABI `--target-dir` (`_build/android-{arm64,x86_64,armv7}`). `scripts/android-test.sh` runs `*_device_test.mbt` on `ANDROID_SERIAL` (default `emulator-5554`).
- **Extras**: `./scripts/jni-build.sh bench`, `./scripts/api-snapshot.sh save|diff`, `./scripts/test-sdk-consumer.sh`.
- **App packaging (`mx`)**: End-user Android app packaging (16 KiB `.apk`, zero-Gradle `.aab`, `android-universal` multi-ABI, custom `AndroidManifest.xml` AST merge, `MX_ANDROID_KEYSTORE` signing, `adb` deploy, `mx dev`, `mx symbolize`) is handled by **`mx`** (`opraying/xtool`); `scripts/pack-{apk,aab}.sh` and `scripts/android-test.sh` remain only for repo-internal CheckJNI/AndroidX test harnesses.
