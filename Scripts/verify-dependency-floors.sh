#!/bin/bash

set -euo pipefail

ios_build=0
if [[ "${1:-}" == "--ios-build" ]]; then
    ios_build=1
    shift
fi

if [[ "$#" -gt 1 ]]; then
    printf 'Usage: %s [--ios-build] [package-root]\n' "$0" >&2
    exit 64
fi

package_root="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)}"
if [[ ! -d "$package_root" ]]; then
    printf 'Package directory not found: %s\n' "$package_root" >&2
    exit 64
fi
package_root="$(cd "$package_root" && pwd -P)"

if [[ ! -f "$package_root/Package.swift" ]]; then
    printf 'Package.swift not found in %s\n' "$package_root" >&2
    exit 64
fi

if ! git -C "$package_root" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    printf '%s is not a Git working tree\n' "$package_root" >&2
    exit 64
fi

temporary_package="$(mktemp -d "${TMPDIR:-/tmp}/dependency-floor.XXXXXX")"
trap 'rm -rf "$temporary_package"' EXIT

while IFS= read -r -d '' relative_path; do
    source_path="$package_root/$relative_path"
    if [[ ! -e "$source_path" && ! -L "$source_path" ]] || [[ -d "$source_path" && ! -L "$source_path" ]]; then
        continue
    fi
    mkdir -p "$temporary_package/$(dirname "$relative_path")"
    cp -PRp "$source_path" "$temporary_package/$relative_path"
done < <(git -C "$package_root" ls-files -z -- .)

touch "$temporary_package/.dev-tooling"

perl -0pi -e '
    my $ws_or_comment = qr{(?:\s|//[^\n]*\n|/\*.*?\*/)*};
    my $pattern = qr{\.package${ws_or_comment}\(${ws_or_comment}(?:name${ws_or_comment}:${ws_or_comment}"[^"]+"${ws_or_comment},${ws_or_comment})?url${ws_or_comment}:${ws_or_comment}"[^"]+"${ws_or_comment},${ws_or_comment}}s;
    my $count = 0;
    s{(//[^\n]*|/\*.*?\*/|"(?:\\.|[^"\\])*")|($pattern)from(${ws_or_comment}:${ws_or_comment}"[^"]+"${ws_or_comment},?${ws_or_comment}\))}{
        if (defined $1) {
            $1;
        } else {
            $count++;
            "$2exact$3";
        }
    }ges;
    die "no from: dependency requirements found\n" unless $count;
    my $code = $_;
    $code =~ s{("(?:\\.|[^"\\])*")|//[^\n]*|/\*.*?\*/}{defined $1 ? $1 : ""}ges;
    die "an unconverted from: dependency requirement remains\n" if $code =~ /$pattern\Kfrom\s*:/s;
' "$temporary_package/Package.swift"

rm -f "$temporary_package/Package.resolved"

printf 'Testing exact dependency floors from Package.swift:\n'
perl -0ne '
    s{("(?:\\.|[^"\\])*")|//[^\n]*|/\*.*?\*/}{defined $1 ? $1 : ""}ges;
    while (/\.package\s*\(\s*(?:name\s*:\s*"[^"]+"\s*,\s*)?url\s*:\s*"([^"]+)"\s*,\s*exact\s*:\s*"([^"]+)"\s*,?\s*\)/gs) {
        printf "  %s @ %s\n", $1, $2;
    }
' "$temporary_package/Package.swift"

package_name="$(perl -ne 'if (/^\s*name:\s*"([^"]+)"/) { print $1; exit }' "$temporary_package/Package.swift")"
if [[ -z "$package_name" ]]; then
    printf 'Unable to determine package name from %s/Package.swift\n' "$temporary_package" >&2
    exit 64
fi

cd "$temporary_package"
swift package resolve
if [[ "$ios_build" -eq 1 ]]; then
    xcodebuild build \
        -scheme "${package_name}-Package" \
        -destination 'generic/platform=iOS Simulator' \
        -skipMacroValidation \
        -skipPackagePluginValidation
else
    swift test
fi
