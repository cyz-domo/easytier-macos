#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ARTIFACTS_DIR="${EASYTIER_ARTIFACTS_DIR:-$ROOT_DIR/.build/artifacts}"
ARCHIVE_APP_SCRIPT="${EASYTIER_ARCHIVE_APP_SCRIPT:-$ROOT_DIR/scripts/archive-app.sh}"
CREATE_DMG_SCRIPT="${EASYTIER_CREATE_DMG_SCRIPT:-$ROOT_DIR/scripts/create-dmg.sh}"

die() {
  printf '[package-adhoc] %s\n' "$*" >&2
  exit 1
}

log() {
  printf '[package-adhoc] %s\n' "$*"
}

resolve_changelog_version() {
  python3 - "$ROOT_DIR/CHANGELOG.md" <<'PY'
import pathlib
import re
import sys

changelog = pathlib.Path(sys.argv[1])
if not changelog.is_file():
    sys.exit(0)

text = changelog.read_text(encoding="utf-8")
match = re.search(r"^##\s+\[(\d+\.\d+(?:\.\d+)?)\]", text, re.MULTILINE)
if match:
    print(match.group(1))
PY
}

resolve_target_architecture() {
  local raw_arch="${EASYTIER_TARGET_ARCH:-$(uname -m)}"
  case "$raw_arch" in
    arm64|ARM64|aarch64)
      TARGET_ARCH="arm64"
      RELEASE_ARCH="ARM64"
      ;;
    x86_64|X86_64|x64|X64)
      TARGET_ARCH="x86_64"
      RELEASE_ARCH="X64"
      ;;
    *)
      die "Unsupported EASYTIER_TARGET_ARCH: $raw_arch"
      ;;
  esac
}

resolve_version_metadata() {
  local app_version="${EASYTIER_APP_VERSION:-}"
  local release_tag="${EASYTIER_RELEASE_TAG:-}"
  local exact_tag=""

  if [[ -z "$app_version" ]]; then
    if [[ -z "$release_tag" && "${GITHUB_REF_TYPE:-}" == "tag" ]]; then
      release_tag="${GITHUB_REF_NAME:-}"
    fi
    if [[ -z "$release_tag" ]]; then
      exact_tag="$(git -C "$ROOT_DIR" describe --tags --exact-match HEAD 2>/dev/null || true)"
      if [[ "$exact_tag" =~ ^[vV]?[0-9]+(\.[0-9]+){1,2}$ ]]; then
        release_tag="$exact_tag"
      fi
    fi
    if [[ -n "$release_tag" ]]; then
      app_version="${release_tag#[vV]}"
    else
      app_version="$(resolve_changelog_version)"
    fi
  fi

  app_version="${app_version#[vV]}"
  app_version="${app_version:-0.1.0}"
  [[ "$app_version" =~ ^[0-9]+(\.[0-9]+){1,2}$ ]] \
    || die "EASYTIER_APP_VERSION must be numeric (e.g. 1.5.0); got '$app_version'."

  local build_time="${EASYTIER_BUILD_TIME:-$(date -u +%Y-%m-%dT%H:%M:%SZ)}"
  local build_number="${EASYTIER_BUILD_NUMBER:-$(date -u +%Y%m%d%H%M%S)}"
  if [[ -z "${EASYTIER_BUILD_NUMBER:-}" && -n "$release_tag" ]]; then
    local commit_epoch
    commit_epoch="$(git -C "$ROOT_DIR" show -s --format=%ct "$release_tag" 2>/dev/null || true)"
    if [[ "$commit_epoch" =~ ^[0-9]+$ ]]; then
      build_number="$(date -u -r "$commit_epoch" +%Y%m%d%H%M%S)"
      build_time="$(date -u -r "$commit_epoch" +%Y-%m-%dT%H:%M:%SZ)"
    fi
  fi

  export EASYTIER_APP_VERSION="$app_version"
  export EASYTIER_BUILD_NUMBER="$build_number"
  export EASYTIER_BUILD_TIME="$build_time"
  export EASYTIER_BUILD_CHANNEL="${EASYTIER_BUILD_CHANNEL:-stable}"
}

main() {
  resolve_target_architecture
  resolve_version_metadata

  local app_path="${EASYTIER_EXPORT_APP_DIR:-$ARTIFACTS_DIR/EasyTier.app}"
  local dmg_name="EasyTier-macOS-${RELEASE_ARCH}-v${EASYTIER_APP_VERSION}-adhoc.dmg"
  local dmg_path="${EASYTIER_DMG_PATH:-$ARTIFACTS_DIR/$dmg_name}"
  local sha_path="${dmg_path}.sha256"

  mkdir -p "$ARTIFACTS_DIR" "$(dirname "$app_path")" "$(dirname "$dmg_path")"
  rm -rf "$app_path"
  rm -f "$dmg_path" "$sha_path"

  log "Archiving ad-hoc signed EasyTier.app (version=${EASYTIER_APP_VERSION}, build=${EASYTIER_BUILD_NUMBER}, arch=${TARGET_ARCH})"
  export EASYTIER_SIGNING_MODE=adhoc
  export EASYTIER_TARGET_ARCH="$TARGET_ARCH"
  export EASYTIER_BUILD_CONFIGURATION=release
  export EASYTIER_EXPORT_APP_DIR="$app_path"
  export EASYTIER_SPARKLE_FEED_URL="${EASYTIER_SPARKLE_FEED_URL:-}"
  export EASYTIER_SPARKLE_PUBLIC_ED_KEY="${EASYTIER_SPARKLE_PUBLIC_ED_KEY:-}"
  "$ARCHIVE_APP_SCRIPT"

  log "Creating DMG at $dmg_path"
  "$CREATE_DMG_SCRIPT" "$app_path" "$dmg_path"

  (
    cd "$(dirname "$dmg_path")"
    shasum -a 256 "$(basename "$dmg_path")" > "$(basename "$sha_path")"
  )

  log "Ad-hoc release artifact is complete"
  printf 'App: %s\nDMG: %s\nSHA256: %s\n' "$app_path" "$dmg_path" "$sha_path"
}

main "$@"
