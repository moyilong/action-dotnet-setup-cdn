#!/usr/bin/env bash
set -euo pipefail

# Install one or more .NET SDK versions. A full SDK version (for example
# 11.0.100) is installed exactly; a major/minor version (11.0 or 11) is
# resolved by dotnet-install.sh to the latest SDK in that channel.

versions="${DOTNET_SDK_VERSION:-${DOTNET_SDK_VERSIONS:-}}"
if [[ -z "$versions" ]]; then
  echo "DOTNET_SDK_VERSION must contain at least one version" >&2
  exit 2
fi

install_dir="${DOTNET_INSTALL_DIR:-$HOME/.dotnet}"
http_timeout="${DOTNET_HTTP_TIMEOUT:-600}"
if [[ ! "$http_timeout" =~ ^[0-9]+$ || ! "$http_timeout" =~ [1-9] ]]; then
  echo "DOTNET_HTTP_TIMEOUT must be a positive integer (seconds)" >&2
  exit 2
fi
curl_args=(--connect-timeout "$http_timeout" --max-time "$http_timeout"
  --retry 3 --retry-delay 2 --retry-all-errors)
download_dir="$(mktemp -d)"
trap 'rm -rf "$download_dir"' EXIT

download_http() {
  echo "Downloading $1" >&2
  curl "${curl_args[@]}" -fsSL "$1" -o "$2"
}

installer="${DOTNET_INSTALLER:-}"
if [[ -z "$installer" ]]; then
  installer="$download_dir/dotnet-install.sh"
  if ! download_http https://dot.net/v1/dotnet-install.sh "$installer"; then
    echo "dot.net installer download failed after retries; trying the official GitHub source." >&2
    download_http https://raw.githubusercontent.com/dotnet/install-scripts/main/src/dotnet-install.sh "$installer"
  fi
fi

args_common=(--install-dir "$install_dir")
if [[ -n "${DOTNET_CDN:-}" ]]; then
  args_common+=(--azure-feed "${DOTNET_CDN%/}")
fi
if [[ "${SKIP_NON_VERSIONED_FILES:-true}" == "true" ]]; then
  args_common+=(--skip-non-versioned-files)
fi
if [[ "${DOTNET_INSTALL_VERBOSE:-false}" == "true" ]]; then
  args_common+=(--verbose)
fi

versions="${versions//,/ }"
versions="${versions//;/ }"
for version in $versions; do
  [[ -z "$version" ]] && continue
  if [[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+([-.].*)?$ ]]; then
    args=(--version "$version")
  elif [[ "$version" =~ ^[0-9]+\.[0-9]+$ || "$version" =~ ^[0-9]+$ ]]; then
    # Channel installs normally resolve the latest SDK through aka.ms. When a
    # custom CDN is configured, resolve the channel from that CDN instead and
    # pass the resulting exact version to avoid any Microsoft download.
    if [[ -n "${DOTNET_CDN:-}" ]]; then
      channel_version_url="${DOTNET_CDN%/}/Sdk/${version}/latest.version"
      # Download to a file so partial responses from retries cannot be mixed
      # into the version text consumed below.
      download_http "$channel_version_url" "$download_dir/latest.version"
      resolved_version="$(tail -n 1 "$download_dir/latest.version" | tr -d '\r')"
      if [[ ! "$resolved_version" =~ ^[0-9]+\.[0-9]+\.[0-9]+([-.].*)?$ ]]; then
        echo "Could not resolve a valid SDK version from $channel_version_url" >&2
        exit 1
      fi
      echo "Resolved .NET SDK channel $version to $resolved_version from CDN"
      args=(--version "$resolved_version")
    else
      args=(--channel "$version" --quality GA)
    fi
  else
    echo "Invalid .NET SDK version: $version (expected X, X.Y, or X.Y.Z)" >&2
    exit 2
  fi
  echo "Installing .NET SDK $version"
  (
    # The upstream installer hardcodes curl's connection timeout. Append our
    # options so they take precedence, without changing the downloaded script.
    export DOTNET_HTTP_TIMEOUT="$http_timeout"
    curl() {
      command curl "$@" --connect-timeout "$DOTNET_HTTP_TIMEOUT" --max-time "$DOTNET_HTTP_TIMEOUT" --retry-all-errors
    }
    export -f curl
    bash "$installer" "${args_common[@]}" "${args[@]}"
  )
done

if [[ -n "${GITHUB_ENV:-}" ]]; then
  echo "DOTNET_ROOT=$install_dir" >> "$GITHUB_ENV"
fi
if [[ -n "${GITHUB_PATH:-}" ]]; then
  echo "$install_dir" >> "$GITHUB_PATH"
fi
if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
  echo "dotnet-root=$install_dir" >> "$GITHUB_OUTPUT"
fi

export DOTNET_ROOT="$install_dir"
export PATH="$install_dir:$PATH"

# dotnet requires ICU for normal globalization on Linux. Hosted runners usually
# provide it, but minimal self-hosted images often do not. Install the runtime
# package when a supported package manager is available.
install_icu_if_needed() {
  [[ "$(uname -s)" == "Linux" ]] || return 0

  if command -v ldconfig >/dev/null 2>&1 && ldconfig -p 2>/dev/null | grep -qiE 'libicu[^ ]*\.so'; then
    return 0
  fi
  if find /usr/lib /lib -type f -name 'libicu*.so*' -print -quit 2>/dev/null | grep -q .; then
    return 0
  fi

  local runner=()
  if [[ "$(id -u)" -eq 0 ]]; then
    runner=()
  elif command -v sudo >/dev/null 2>&1; then
    runner=(sudo)
  else
    echo "No ICU library found and sudo is unavailable; install ICU (libicu/icu-libs) or set DOTNET_SYSTEM_GLOBALIZATION_INVARIANT=true." >&2
    return 1
  fi

  if command -v apt-get >/dev/null 2>&1; then
    "${runner[@]}" apt-get update
    "${runner[@]}" apt-get install -y libicu-dev
  elif command -v dnf >/dev/null 2>&1; then
    "${runner[@]}" dnf install -y libicu
  elif command -v yum >/dev/null 2>&1; then
    "${runner[@]}" yum install -y libicu
  elif command -v apk >/dev/null 2>&1; then
    "${runner[@]}" apk add --no-cache icu-libs
  elif command -v zypper >/dev/null 2>&1; then
    "${runner[@]}" zypper --non-interactive install libicu
  else
    echo "No supported package manager found; install ICU (libicu/icu-libs) or set DOTNET_SYSTEM_GLOBALIZATION_INVARIANT=true." >&2
    return 1
  fi
}

install_icu_if_needed
dotnet --info
