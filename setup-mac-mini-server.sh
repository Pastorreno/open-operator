#!/usr/bin/env bash
#
# setup-mac-mini-server.sh
#
# Idempotent setup for repurposing an Intel Mac Mini (macOS 12 "Monterey",
# a Homebrew "Tier 3" / unsupported config) as a lightweight server / automation box.
#
# Safe to run repeatedly: every step checks current state before acting.
# Brew installs are wrapped so a Tier-3 source-compile failure is logged and
# skipped rather than aborting the whole run.
#
# Usage:
#   chmod +x setup-mac-mini-server.sh
#   ./setup-mac-mini-server.sh                 # normal run
#   SKIP_SSH=1 ./setup-mac-mini-server.sh      # don't touch Remote Login
#   SWITCH_ZSH=1 ./setup-mac-mini-server.sh    # also make zsh the login shell
#   WORKSPACE=~/srv ./setup-mac-mini-server.sh # custom workspace dir
#
# This script never erases disks, never reformats, and asks before anything
# that needs sudo. Read it before running it.

set -uo pipefail

# ----- config (override via env) --------------------------------------------
WORKSPACE="${WORKSPACE:-$HOME/server}"
SKIP_SSH="${SKIP_SSH:-0}"
SWITCH_ZSH="${SWITCH_ZSH:-0}"
# Small, low-risk CLI utilities. wget is intentionally omitted (curl is built in).
BREW_UTILS=(${BREW_UTILS:-tmux htop tree})

export HOMEBREW_NO_ENV_HINTS=1
export HOMEBREW_NO_ANALYTICS=1

# ----- pretty output --------------------------------------------------------
if [[ -t 1 ]]; then
  C_BLUE=$'\033[1;34m'; C_GREEN=$'\033[1;32m'; C_YELLOW=$'\033[1;33m'
  C_RED=$'\033[1;31m'; C_RESET=$'\033[0m'
else
  C_BLUE=""; C_GREEN=""; C_YELLOW=""; C_RED=""; C_RESET=""
fi
info()  { printf "%s==>%s %s\n" "$C_BLUE"   "$C_RESET" "$*"; }
ok()    { printf "%s[ok]%s %s\n" "$C_GREEN"  "$C_RESET" "$*"; }
warn()  { printf "%s[warn]%s %s\n" "$C_YELLOW" "$C_RESET" "$*" >&2; }
err()   { printf "%s[err]%s %s\n" "$C_RED"    "$C_RESET" "$*" >&2; }

# ----- preflight ------------------------------------------------------------
if [[ "$(uname -s)" != "Darwin" ]]; then
  err "This script is for macOS. Detected: $(uname -s). Aborting."
  exit 1
fi
info "macOS version: $(sw_vers -productVersion)  (hardware: $(uname -m))"

# Load Homebrew into PATH if it isn't already (covers a fresh shell).
if ! command -v brew >/dev/null 2>&1; then
  if [[ -x /usr/local/bin/brew ]]; then
    eval "$(/usr/local/bin/brew shellenv)"
  elif [[ -x /opt/homebrew/bin/brew ]]; then
    eval "$(/opt/homebrew/bin/brew shellenv)"
  fi
fi

if ! command -v brew >/dev/null 2>&1; then
  err "Homebrew not found on PATH. Install it first, then re-run this script."
  exit 1
fi
ok "Homebrew present: $(brew --version | head -n1)"

# ----- helpers --------------------------------------------------------------

# brew_install_if_missing <formula>
# Skips if already installed. On failure (common on Tier 3 source builds),
# warns and returns 0 so the rest of the script continues.
brew_install_if_missing() {
  local f="$1"
  if brew list --formula --versions "$f" >/dev/null 2>&1; then
    ok "brew: $f already installed"
    return 0
  fi
  info "brew: installing $f ..."
  if brew install "$f"; then
    ok "brew: installed $f"
  else
    warn "brew: failed to install '$f' (likely a Tier 3 source-compile failure on Monterey)."
    warn "      Skipping it. If you need it, look for a prebuilt binary instead of compiling."
  fi
}

# npm_global_prefix_writable
# True if the current npm global prefix can receive 'npm install -g' as this user.
# Node installed from the official .pkg lives under root-owned /usr/local, which is
# why a plain 'npm install -g' fails with EACCES.
npm_global_prefix_writable() {
  local prefix; prefix="$(npm config get prefix 2>/dev/null)"
  [[ -n "$prefix" ]] || return 1
  [[ -w "$prefix/lib/node_modules" ]] || [[ -w "$prefix" ]]
}

# setup_user_npm_prefix
# Points npm's global installs at a user-owned ~/.npm-global so no sudo is needed,
# now or for any future global package. Idempotent: safe to call repeatedly.
setup_user_npm_prefix() {
  local npmdir="$HOME/.npm-global"
  local binpath="$npmdir/bin"
  mkdir -p "$npmdir"
  npm config set prefix "$npmdir" >/dev/null 2>&1
  # Make the new global bin visible to this run.
  case ":$PATH:" in
    *":$binpath:"*) ;;
    *) export PATH="$binpath:$PATH" ;;
  esac
  # Persist to the right shell rc, once.
  local rc line
  if [[ "${SHELL:-}" == */zsh ]]; then rc="$HOME/.zshrc"; else rc="$HOME/.bash_profile"; fi
  line='export PATH="$HOME/.npm-global/bin:$PATH"'
  if [[ -f "$rc" ]] && grep -Fq '.npm-global/bin' "$rc"; then
    ok "PATH for ~/.npm-global/bin already present in $rc"
  else
    printf '\n# Added by setup-mac-mini-server.sh: user-local npm global bin\n%s\n' "$line" >> "$rc"
    ok "Added ~/.npm-global/bin to PATH in $rc (open a new shell to pick it up)"
  fi
}

# ----- 1. core tool sanity check -------------------------------------------
info "Verifying core tools (git / python / node / npm)"
for tool in git python3 node npm; do
  if command -v "$tool" >/dev/null 2>&1; then
    ok "$tool -> $(command -v "$tool")  ($("$tool" --version 2>&1 | head -n1))"
  else
    warn "$tool is NOT on PATH."
    if [[ "$tool" == "node" || "$tool" == "npm" ]]; then
      warn "Install Node from the official binary installer (NOT 'brew install node' on this box):"
      warn "  https://nodejs.org/dist/  ->  node-vXX.XX.X.pkg, then: open the .pkg"
    fi
  fi
done

# ----- 2. utility packages --------------------------------------------------
info "Installing utility packages: ${BREW_UTILS[*]:-<none>}"
if [[ ${#BREW_UTILS[@]} -gt 0 ]]; then
  for f in "${BREW_UTILS[@]}"; do
    brew_install_if_missing "$f"
  done
else
  ok "No utility packages requested."
fi

# ----- 3. PM2 (global npm, no compilation) ----------------------------------
if command -v npm >/dev/null 2>&1; then
  if npm ls -g --depth=0 pm2 >/dev/null 2>&1; then
    ok "pm2 already installed globally ($(pm2 -v 2>/dev/null || echo '?'))"
  else
    # The official Node .pkg installs into root-owned /usr/local, so a plain
    # 'npm install -g' fails with EACCES. Switch to a user-owned prefix first.
    if ! npm_global_prefix_writable; then
      warn "npm global prefix '$(npm config get prefix 2>/dev/null)' isn't writable by $(whoami)."
      info "Configuring a user-local npm prefix (~/.npm-global) so no sudo is needed ..."
      setup_user_npm_prefix
    fi
    info "Installing pm2 globally via npm ..."
    if npm install -g pm2; then
      ok "pm2 installed ($(pm2 -v 2>/dev/null || echo '?'))"
    else
      # Last-resort: an EACCES we didn't predict. Set up the user prefix and retry once.
      warn "pm2 install failed; setting up user-local npm prefix and retrying ..."
      setup_user_npm_prefix
      if npm install -g pm2; then
        ok "pm2 installed ($(pm2 -v 2>/dev/null || echo '?'))"
      else
        warn "pm2 still failed. Inspect the npm log printed above, or try: sudo npm install -g pm2"
      fi
    fi
  fi

  # Configure PM2 to resurrect managed apps after reboot. 'pm2 startup' prints a
  # sudo command to run; we surface it rather than executing sudo silently.
  if command -v pm2 >/dev/null 2>&1; then
    info "To make PM2 apps restart on boot, run the command PM2 prints below, then 'pm2 save':"
    pm2 startup 2>/dev/null | grep -E '^sudo ' || \
      warn "Could not get a 'pm2 startup' command automatically; run 'pm2 startup' manually."
  fi
else
  warn "npm not available; skipping pm2."
fi

# ----- 4. workspace ---------------------------------------------------------
if [[ -d "$WORKSPACE" ]]; then
  ok "Workspace already exists: $WORKSPACE"
else
  info "Creating workspace: $WORKSPACE"
  mkdir -p "$WORKSPACE" && ok "Created $WORKSPACE"
fi

# ----- 5. SSH / Remote Login ------------------------------------------------
if [[ "$SKIP_SSH" == "1" ]]; then
  ok "SKIP_SSH=1 set; leaving Remote Login untouched."
else
  current_ssh="$(systemsetup -getremotelogin 2>/dev/null || echo 'unknown')"
  if echo "$current_ssh" | grep -qi 'On'; then
    ok "SSH (Remote Login) already enabled."
  else
    info "SSH (Remote Login) is currently: $current_ssh"
    info "Enabling it requires sudo (and Terminal may need Full Disk Access on Monterey)."
    if sudo systemsetup -setremotelogin on 2>/dev/null; then
      verify="$(sudo systemsetup -getremotelogin 2>/dev/null || echo 'unknown')"
      if echo "$verify" | grep -qi 'On'; then
        ok "SSH enabled. Connect with: ssh $(whoami)@$(ipconfig getifaddr en0 2>/dev/null || echo '<this-mac-ip>')"
      else
        warn "Ran the enable command but Remote Login still reads: $verify"
        warn "Grant Terminal 'Full Disk Access' (System Preferences > Security & Privacy > Privacy), then re-run."
      fi
    else
      warn "Could not enable SSH automatically. Enable it via:"
      warn "  System Preferences > Sharing > Remote Login, or"
      warn "  sudo systemsetup -setremotelogin on  (after granting Terminal Full Disk Access)"
    fi
  fi
fi

# ----- 6. optional: make zsh the login shell --------------------------------
if [[ "$SWITCH_ZSH" == "1" ]]; then
  if [[ "${SHELL:-}" == */zsh ]]; then
    ok "Login shell is already zsh."
  elif [[ -x /bin/zsh ]]; then
    info "Switching login shell to /bin/zsh (you'll be prompted for your password)."
    if chsh -s /bin/zsh; then
      ok "Login shell set to zsh. Open a new terminal for it to take effect."
    else
      warn "chsh failed; you can switch manually with: chsh -s /bin/zsh"
    fi
  else
    warn "/bin/zsh not found; skipping shell switch."
  fi
else
  ok "Shell switch skipped (set SWITCH_ZSH=1 to make zsh your login shell)."
fi

# ----- summary --------------------------------------------------------------
echo
info "Setup pass complete. Current state:"
printf "  %-10s %s\n" "git:"  "$(command -v git  >/dev/null 2>&1 && git  --version 2>&1 | head -n1 || echo 'missing')"
printf "  %-10s %s\n" "python:" "$(command -v python3 >/dev/null 2>&1 && python3 --version 2>&1 | head -n1 || echo 'missing')"
printf "  %-10s %s\n" "node:" "$(command -v node >/dev/null 2>&1 && node -v 2>&1 || echo 'missing')"
printf "  %-10s %s\n" "npm:"  "$(command -v npm  >/dev/null 2>&1 && npm  -v 2>&1 || echo 'missing')"
printf "  %-10s %s\n" "pm2:"  "$(command -v pm2  >/dev/null 2>&1 && pm2  -v 2>&1 || echo 'missing')"
printf "  %-10s %s\n" "workspace:" "$WORKSPACE"
echo
ok "Re-run this script any time; it only changes what isn't already done."
