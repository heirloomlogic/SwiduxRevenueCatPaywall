#!/bin/bash

set -euo pipefail

repository_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
floor_script="$repository_root/Scripts/verify-dependency-floors.sh"
test_root="$(mktemp -d "${TMPDIR:-/tmp}/dependency-floor-tests.XXXXXX")"
trap 'rm -rf "$test_root"' EXIT

fail() {
    printf 'FAIL: %s\n' "$1" >&2
    exit 1
}

fixture="$test_root/fixture"
mkdir -p "$fixture/Sources/Fixture" "$test_root/bin" "$test_root/observations" "$test_root/tmp"

printf 'public struct Fixture {}\n' > "$fixture/Sources/Fixture/Fixture.swift"
printf 'original lockfile\n' > "$fixture/Package.resolved"
printf 'ignored local tooling\n' > "$fixture/.dev-tooling"

cat > "$fixture/Package.swift" <<'SWIFT'
// swift-tools-version: 6.0

import Foundation
import PackageDescription

// .package(url: "https://example.com/commented-out", from: "0.0.1")
var package = Package(
    name: "Fixture",
    dependencies: [
        .package(url: "https://example.com/dependency", from: "1.2.3"),
        .package(
            name: "NamedDependency",
            url: "https://example.com/named-dependency",
            // trailing comma and inline comment
            from: "4.5.6",
        ),
    ],
    targets: [
        .target(name: "Fixture", dependencies: [.product(name: "Dependency", package: "dependency")]),
    ]
)

let packageDirectory = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
if FileManager.default.fileExists(atPath: packageDirectory.appendingPathComponent(".dev-tooling").path) {
    package.dependencies += [
        .package(url: "https://example.com/dev-tool", from: "7.8.9"),
        .package(name: "NamedDevTool", url: "https://example.com/named-dev-tool", from: "10.11.12"),
    ]
}
SWIFT

(
    cd "$fixture"
    git init -q
    git add Package.swift Package.resolved Sources
)

cat > "$test_root/bin/swift" <<'SH'
#!/bin/bash
set -euo pipefail

printf 'swift %s\n' "$*" >> "$FLOOR_TEST_OBSERVATION_DIR/invocations"

case "$*" in
    "package resolve")
        if [[ "${FLOOR_TEST_SKIP_FIXTURE_CHECKS:-0}" != "1" ]]; then
            grep -Fq '.package(url: "https://example.com/dependency", exact: "1.2.3")' Package.swift
            grep -Fq 'exact: "4.5.6",' Package.swift
            grep -Fq '.package(url: "https://example.com/dev-tool", exact: "7.8.9")' Package.swift
            grep -Fq '.package(name: "NamedDevTool", url: "https://example.com/named-dev-tool", exact: "10.11.12")' Package.swift
            grep -Fq '// .package(url: "https://example.com/commented-out", from: "0.0.1")' Package.swift
            if grep -Ev '^[[:space:]]*//' Package.swift | grep -Fq 'from:'; then
                printf 'a floor requirement was not replaced\n' >&2
                exit 1
            fi
        fi
        if [[ -e Package.resolved ]]; then
            printf 'the tracked lockfile was present before fresh resolution\n' >&2
            exit 1
        fi
        if [[ ! -e .dev-tooling ]]; then
            printf 'conditional dev tooling was not activated\n' >&2
            exit 1
        fi
        cp Package.swift "$FLOOR_TEST_OBSERVATION_DIR/resolved-Package.swift"
        printf 'fresh lockfile\n' > Package.resolved
        ;;
    "test")
        grep -Fq 'fresh lockfile' Package.resolved
        touch "$FLOOR_TEST_OBSERVATION_DIR/tested"
        ;;
    *)
        printf 'unexpected swift invocation: %s\n' "$*" >&2
        exit 1
        ;;
esac
SH
chmod +x "$test_root/bin/swift"

cat > "$test_root/bin/xcodebuild" <<'SH'
#!/bin/bash
set -euo pipefail

printf 'xcodebuild %s\n' "$*" >> "$FLOOR_TEST_OBSERVATION_DIR/invocations"
grep -Fq 'fresh lockfile' Package.resolved
touch "$FLOOR_TEST_OBSERVATION_DIR/ios-built"
SH
chmod +x "$test_root/bin/xcodebuild"

manifest_before="$(shasum -a 256 "$fixture/Package.swift")"
lock_before="$(shasum -a 256 "$fixture/Package.resolved")"

FLOOR_TEST_OBSERVATION_DIR="$test_root/observations" PATH="$test_root/bin:$PATH" TMPDIR="$test_root/tmp" "$floor_script" "$fixture" > "$test_root/floor-output"

[[ -f "$test_root/observations/tested" ]] || fail "the temporary package was not tested"
[[ "$(cat "$test_root/observations/invocations")" == $'swift package resolve\nswift test' ]] || fail "resolve and test did not run in order"
grep -Fq '  https://example.com/dependency @ 1.2.3' "$test_root/floor-output" || fail "single-line floor was omitted from summary"
grep -Fq '  https://example.com/named-dependency @ 4.5.6' "$test_root/floor-output" || fail "multiline trailing-comma floor was omitted from summary"
if grep -Fq 'commented-out' "$test_root/floor-output"; then
    fail "a commented-out package requirement appeared in summary"
fi
[[ "$(shasum -a 256 "$fixture/Package.swift")" == "$manifest_before" ]] || fail "the source manifest changed"
[[ "$(shasum -a 256 "$fixture/Package.resolved")" == "$lock_before" ]] || fail "the source lockfile changed"
if find "$test_root/tmp" -mindepth 1 -print -quit | grep -q .; then
    fail "the temporary package copy was not removed"
fi

# Verify --ios-build invokes xcodebuild against the converted manifest.
: > "$test_root/observations/invocations"
rm -f "$test_root/observations/ios-built"
FLOOR_TEST_OBSERVATION_DIR="$test_root/observations" PATH="$test_root/bin:$PATH" TMPDIR="$test_root/tmp" "$floor_script" --ios-build "$fixture" > "$test_root/ios-floor-output"
[[ -f "$test_root/observations/ios-built" ]] || fail "--ios-build did not run xcodebuild"
grep -Fq 'xcodebuild build -scheme Fixture-Package -destination generic/platform=iOS Simulator' "$test_root/observations/invocations" || fail "unexpected xcodebuild invocation"

# Verify the real repository manifest converts and summarizes cleanly under a stubbed swift.
# TODO(3.0): assert `Swidux @` again once Swidux 3.0.0 is tagged and Package.swift uses `from: "3.0.0"`.
: > "$test_root/observations/invocations"
rm -f "$test_root/observations/tested"
FLOOR_TEST_SKIP_FIXTURE_CHECKS=1 FLOOR_TEST_OBSERVATION_DIR="$test_root/observations" PATH="$test_root/bin:$PATH" TMPDIR="$test_root/tmp" "$floor_script" "$repository_root" > "$test_root/repo-floor-output"
[[ -f "$test_root/observations/tested" ]] || fail "the real repository manifest was not tested"
grep -Fq 'https://github.com/RevenueCat/purchases-ios-spm @' "$test_root/repo-floor-output" || fail "RevenueCat floor missing from real manifest summary"

# Nonexistent path exits cleanly with 64.
set +e
"$floor_script" "$test_root/does-not-exist" > "$test_root/missing-dir-output" 2>&1
missing_status=$?
set -e
[[ "$missing_status" -eq 64 ]] || fail "expected exit 64 for missing directory, got $missing_status"

exact_fixture="$test_root/exact-fixture"
mkdir -p "$exact_fixture"
sed 's/from:/exact:/g' "$fixture/Package.swift" > "$exact_fixture/Package.swift"
(
    cd "$exact_fixture"
    git init -q
    git add Package.swift
)

if FLOOR_TEST_OBSERVATION_DIR="$test_root/observations" PATH="$test_root/bin:$PATH" TMPDIR="$test_root/tmp" "$floor_script" "$exact_fixture" > "$test_root/no-floor-output" 2>&1; then
    fail "a manifest without from requirements was accepted"
fi
grep -Fq 'no from: dependency requirements found' "$test_root/no-floor-output" || fail "the missing-floor error was unclear"
if find "$test_root/tmp" -mindepth 1 -print -quit | grep -q .; then
    fail "the temporary package copy was not removed after failure"
fi

printf 'Dependency floor script tests passed.\n'
