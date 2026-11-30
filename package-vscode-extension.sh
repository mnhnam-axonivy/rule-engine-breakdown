#!/usr/bin/env bash
# Builds process-editor and vscode-designer into target/*.vsix and installs it in VS Code, then waits for "build" or
# "install". The Linux version of package-vscode-extension.ps1.
#
# The packages of process-editor are part of the pnpm workspace of vscode-designer: one install covers both, and
# vscode-designer is built with them.
#
# Needs Node.js 24.11+ and pnpm 12.20.0. If the Node.js on the PATH does not fit, a portable one is downloaded into
# vscode-designer/.tools; nothing is installed on the system.
#
# Usage: ./package-vscode-extension.sh
set -euo pipefail
shopt -s inherit_errexit

NODE_VERSION='24.22.3'
MINIMUM_NODE_VERSION='24.11.0'
PNPM_VERSION='12.20.0'

root="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo="$root/vscode-designer"
process_editor="$root/process-editor"
extension="$repo/extension"
tools="$repo/.tools"
target="$root/target"

# true if version $1 is at least version $2
version_at_least() {
  [ "$(printf '%s\n%s\n' "$2" "$1" | sort -V | head -n 1)" = "$2" ]
}

# Runs a command with its output on stderr: the standard output of a function carries only its result.
# set -e does not hold in a function called with ||, so every step says itself whether it failed.
step() {
  "$@" >&2 || {
    local code=$?
    echo "'$(basename "$1") ${*:2}' failed with exit code $code." >&2
    return 1
  }
}

node_platform() {
  case "$(uname -m)" in
    x86_64 | amd64) echo 'linux-x64' ;;
    aarch64 | arm64) echo 'linux-arm64' ;;
    *) echo "No portable Node.js for the architecture $(uname -m)." >&2; return 1 ;;
  esac
}

install_portable_node() {
  local name directory base archive expected
  name="node-v$NODE_VERSION-$(node_platform)"
  directory="$tools/$name"
  if [ -x "$directory/bin/node" ]; then
    echo "$directory/bin"
    return
  fi
  mkdir -p "$tools"
  base="https://nodejs.org/dist/v$NODE_VERSION"
  archive="$tools/$name.tar.xz"
  echo "Downloading Node.js $NODE_VERSION into $tools ..." >&2
  curl -fsSL "$base/$name.tar.xz" -o "$archive"
  expected="$(curl -fsSL "$base/SHASUMS256.txt" | awk -v file="$name.tar.xz" '$2 == file { print $1 }')"
  if [ -z "$expected" ] || [ "$(sha256sum "$archive" | cut -d ' ' -f 1)" != "$expected" ]; then
    rm -f "$archive"
    echo "The checksum of $name.tar.xz does not match SHASUMS256.txt of nodejs.org." >&2
    return 1
  fi
  tar -xJf "$archive" -C "$tools"
  rm -f "$archive"
  echo "$directory/bin"
}

resolve_node_directory() {
  local node version
  if node="$(command -v node)"; then
    version="$("$node" -v)"
    version="${version#v}"
    if ! version_at_least "$version" "$MINIMUM_NODE_VERSION"; then
      echo "Node.js $version on the PATH is older than $MINIMUM_NODE_VERSION." >&2
    elif [ ! -x "$(dirname "$node")/npm" ]; then
      # e.g. a shim of nvm, volta or asdf: its npm is elsewhere
      echo "Node.js $version on the PATH has no npm next to it." >&2
    else
      dirname "$node"
      return
    fi
  fi
  install_portable_node
}

resolve_pnpm() {
  local node_directory="$1" prefix="$tools/pnpm-$PNPM_VERSION" bin="$tools/bin"
  if [ ! -f "$prefix/node_modules/pnpm/bin/pnpm.mjs" ]; then
    echo "Installing pnpm $PNPM_VERSION into $prefix ..." >&2
    step "$node_directory/npm" install --no-audit --no-fund --ignore-scripts --prefix "$prefix" "pnpm@$PNPM_VERSION"
  fi
  # installed without its scripts, pnpm has no launcher of its own: this one starts it through Node.js
  mkdir -p "$bin"
  printf '#!/usr/bin/env sh\nexec node "$(dirname "$0")/../pnpm-%s/node_modules/pnpm/bin/pnpm.mjs" "$@"\n' \
    "$PNPM_VERSION" > "$bin/pnpm"
  chmod +x "$bin/pnpm"
  echo "$bin/pnpm"
}

new_extension_package() {
  local pnpm="$1" name version vsix
  cd "$repo" || return 1
  echo 'Installing the dependencies ...' >&2
  step "$pnpm" install --frozen-lockfile || return 1
  echo 'Building the process editor ...' >&2
  step "$pnpm" run --filter '@axonivy/process-editor*' build || return 1
  echo 'Building the extension and its editors ...' >&2
  step "$pnpm" run build:production || return 1

  # the version scheme of the published extension: 14.0.3 becomes 140.3.<yyyyMMddHH>
  name="$(node -p "require('$extension/package.json').name")" || return 1
  version="$(node -p "require('$extension/package.json').version.replace(/^(\d+)\./, '\$1')")" || return 1
  version="$version.$(date +%Y%m%d%H)"
  mkdir -p "$target" || return 1
  rm -f "$target/$name"-*.vsix
  vsix="$target/$name-$version.vsix"

  cd "$extension" || return 1
  echo "Packaging version $version ..." >&2
  step "$extension/node_modules/.bin/vsce" package --no-update-package-json --no-git-tag-version --no-dependencies \
    "$version" --out "$vsix" || return 1
  echo "$vsix"
}

install_extension_package() {
  local vsix="$1" code
  if ! code="$(command -v code)"; then
    echo "Packaged: $vsix"
    echo 'The command line "code" of VS Code was not found: install it with "Extensions: Install from VSIX...".'
    return
  fi
  echo "Installing $vsix ..."
  # --force: two builds of the same hour have the same version
  if ! "$code" --install-extension "$vsix" --force; then
    echo 'If VS Code is busy with another install, run "Developer: Reload Window" and type "install".' >&2
    return 1
  fi
  echo 'Installed. Run "Developer: Reload Window" in VS Code to use it.'
}

if [ ! -f "$extension/package.json" ]; then
  echo "No extension at $extension." >&2
  exit 1
fi
if [ ! -f "$process_editor/packages/inscription-view/package.json" ]; then
  echo "No process editor at $process_editor." >&2
  exit 1
fi

node_directory="$(resolve_node_directory)"
pnpm="$(resolve_pnpm "$node_directory")"
export PATH="$node_directory:$(dirname "$pnpm"):$PATH"
echo "Node.js $(node -v), pnpm $("$pnpm" -v)"

vsix=''
command='build'
while [ "$command" = 'build' ] || [ "$command" = 'install' ]; do
  if [ "$command" = 'build' ]; then
    vsix="$(new_extension_package "$pnpm")" || { echo 'Failed: the build stopped, see above.' >&2; vsix=''; }
  fi
  if [ -n "$vsix" ]; then
    install_extension_package "$vsix" || echo 'Failed: the install stopped, see above.' >&2
  else
    echo 'There is no package yet: type "build".'
  fi
  echo ''
  read -r -p 'Type "build" to build and install again, "install" to install the last package again, or press Enter to quit: ' answer || answer=''
  command="$(echo "$answer" | tr '[:upper:]' '[:lower:]' | xargs)"
done
