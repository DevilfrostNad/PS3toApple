#!/bin/bash
set -euo pipefail
app=${1:?Pass a packaged PS3toApple.app}
source_dir=$(cd "$(dirname "$0")/.." && pwd)
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
contents="$scratch/LanguageTest.app/Contents"
mkdir -p "$contents/MacOS" "$contents/Resources" "$scratch/home"
cp -R "$app/Contents/Resources/en.lproj" "$contents/Resources/"
cp "$app/Contents/Info.plist" "$contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set CFBundleIdentifier local.ps3toapple.test.$(uuidgen)" "$contents/Info.plist"
binary="$contents/MacOS/PS3toApple"
xcrun swiftc -parse-as-library "$source_dir/InterfaceLanguage.swift" "$source_dir/LaunchOptions.swift" \
    "$source_dir/TestReport.swift" "$source_dir/Tests/InterfaceLanguageCheck.swift" -o "$binary"
CFFIXED_USER_HOME="$scratch/home" "$binary"
CFFIXED_USER_HOME="$scratch/home" "$binary" reopen
echo 'PASS: bilingual UI strings, build messages, reports, persisted preference and separate game language.'
