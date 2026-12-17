#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────────────────────
# Omarchy 4 & Dotfiles Unified Setup Script
# Bootstraps Omarchy (Quattro+), restores packages, custom themes, Quickshell
# plugins, system/user services, default apps, Superwhisper settings, and links
# all personal dotfiles to match the current workspace.
# ─────────────────────────────────────────────────────────────────────────────

set -eEo pipefail

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m' # No Color

# Directories
DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPTS_DIR="$DOTFILES_DIR/scripts"

# ─────────────────────────────────────────────────────────────────────────────
# Logging Helpers
# ─────────────────────────────────────────────────────────────────────────────

log_info() {
    echo -e "${BLUE}[INFO]${NC} $1"
}

log_success() {
    echo -e "${GREEN}[OK]${NC} $1"
}

log_warning() {
    echo -e "${YELLOW}[WARN]${NC} $1"
}

log_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

log_step() {
    echo -e "\n${CYAN}══════════════════════════════════════════════════════════════${NC}"
    echo -e "${CYAN}  $1${NC}"
    echo -e "${CYAN}══════════════════════════════════════════════════════════════${NC}\n"
}

command_exists() {
    command -v "$1" >/dev/null 2>&1
}

# ─────────────────────────────────────────────────────────────────────────────
# 1. OS Detection & Preflight Checks
# ─────────────────────────────────────────────────────────────────────────────

preflight_checks() {
    log_step "Preflight & System Checks"

    if [[ $EUID -eq 0 ]]; then
        log_error "Please do not run this script as root/sudo directly. Run it as a regular user."
        exit 1
    fi

    if [[ ! -f /etc/arch-release ]]; then
        log_error "This script is designed for Arch Linux (Omarchy requirement). Exiting."
        exit 1
    fi
    log_success "Verified Arch Linux base."

    if ! ping -c 1 -W 2 google.com >/dev/null 2>&1; then
        log_warning "No internet connection detected. Please connect to the internet to proceed."
        exit 1
    fi
    log_success "Internet connection active."

    if ! command_exists curl || ! command_exists git || ! command_exists make; then
        log_info "Installing core requirements (curl, git, base-devel)..."
        sudo pacman -S --noconfirm --needed curl git base-devel
        log_success "Core requirements verified."
    fi
}

# ─────────────────────────────────────────────────────────────────────────────
# 2. Bootstrapping Omarchy
# ─────────────────────────────────────────────────────────────────────────────

bootstrap_omarchy() {
    log_step "Bootstrapping Omarchy"

    if command_exists omarchy; then
        log_success "Omarchy is already installed ($(omarchy version 2>/dev/null || which omarchy))"
        log_info "Updating system and Omarchy core..."
        omarchy update || log_warning "Failed to run omarchy update, continuing..."
    else
        log_info "Omarchy not detected. Starting fresh installation..."
        bash -c "$(curl -fsSL https://omarchy.org/install)"
        log_success "Omarchy installed successfully!"
    fi
}

# ─────────────────────────────────────────────────────────────────────────────
# 3. Installing Custom System & Dev Packages
# ─────────────────────────────────────────────────────────────────────────────

install_custom_packages() {
    log_step "Restoring Custom System, Desktop & Dev Packages"

    local aur_helper="yay"
    if ! command_exists "$aur_helper"; then
        log_info "AUR helper '$aur_helper' not found. Bootstrapping 'yay-bin'..."
        sudo pacman -S --noconfirm --needed git base-devel
        local temp_dir
        temp_dir=$(mktemp -d)
        git clone https://aur.archlinux.org/yay-bin.git "$temp_dir"
        (
            cd "$temp_dir"
            makepkg -si --noconfirm
        )
        rm -rf "$temp_dir"
        log_success "AUR helper '$aur_helper' bootstrapped!"
    fi

    local custom_packages=(
        # Shell, Terminals & CLI Tooling
        zsh
        tmux
        kitty
        foot
        alacritty
        docker
        mise-bin
        jq
        zoxide
        fzf
        fd
        eza
        bat
        starship
        fastfetch
        lazygit
        neovim
        qrencode

        # Coding Agents & IDEs
        visual-studio-code-bin
        antigravity-ide
        antigravity-cli
        claude-code
        openai-codex
        opencode

        # Fonts & Input Methods
        ttf-firacode-nerd
        ttf-jetbrains-mono-nerd-basic
        fcitx5
        fcitx5-gtk
        fcitx5-qt
        fcitx5-chewing
        fcitx5-chinese-addons
        fcitx5-hangul
        fcitx5-mozc
        openbangla-keyboard-fcitx-git

        # Desktop Apps, Dictation, VPN & Wallpaper Engine
        google-chrome
        1password
        1password-cli
        obsidian
        typora
        telegram-desktop-bin
        beekeeper-studio-bin
        freedownloadmanager
        superwhisper-bin
        cloudflare-warp-bin
        owe
        owe-lockfeed

        # Web Stack & Databases (on-demand services; not force-enabled at boot)
        nginx
        valkey
        mariadb
        php
        php-fpm
        php-gd
        php-sqlite
        xdebug
        composer
    )

    log_info "Installing custom packages via $aur_helper..."
    "$aur_helper" -S --noconfirm --needed "${custom_packages[@]}"
    log_success "All custom packages restored!"

    if [[ ! -d "/var/lib/mysql/mysql" ]]; then
        log_info "Initializing MariaDB system database tables..."
        sudo mariadb-install-db --user=mysql --basedir=/usr --datadir=/var/lib/mysql || \
            log_warning "Failed to initialize MariaDB automatically. Run 'sudo mariadb-install-db' manually if needed."
    fi

    # Enable active system services & timers (keep mariadb/nginx/valkey/php-fpm/docker manual per optimize-system.sh)
    log_info "Enabling system services & maintenance timers..."
    for unit in warp-svc.service paccache.timer fstrim.timer; do
        if systemctl list-unit-files | grep -q "^${unit}"; then
            sudo systemctl enable --now "$unit" || log_warning "Could not enable $unit"
        fi
    done

    # Enable user services matching current workspace
    for user_unit in owed.service superwhisper.service warp-taskbar.service omarchy-fcitx5.service; do
        if systemctl --user list-unit-files | grep -q "^${user_unit}"; then
            systemctl --user enable --now "$user_unit" || log_warning "Could not enable user service $user_unit"
        fi
    done

    if command_exists docker && ! groups "$USER" | grep -q "\bdocker\b"; then
        log_info "Adding $USER to the docker group..."
        sudo usermod -aG docker "$USER"
        log_success "User added to docker group!"
    fi
}

# ─────────────────────────────────────────────────────────────────────────────
# 4. Restoring Custom Themes & Third-Party Omarchy Plugins
# ─────────────────────────────────────────────────────────────────────────────

clone_or_update_repo() {
    local repo_url=$1
    local dest_dir=$2
    local label=$3

    mkdir -p "$(dirname "$dest_dir")"
    if [[ ! -d "$dest_dir" ]]; then
        log_info "Cloning $label..."
        git clone "$repo_url" "$dest_dir"
        log_success "$label installed."
    elif [[ -d "$dest_dir/.git" ]]; then
        log_info "Updating $label..."
        git -C "$dest_dir" pull --ff-only || log_warning "Failed to update $label, continuing..."
    fi
}

setup_custom_themes() {
    log_step "Configuring Omarchy Themes"

    local theme_dir="$HOME/.config/omarchy/themes"
    clone_or_update_repo "https://github.com/abhijeet-swami/omarchy-ayaka-theme" "$theme_dir/ayaka" "Ayaka theme"
    clone_or_update_repo "https://github.com/HANCORE-linux/omarchy-whitegold-theme" "$theme_dir/whitegold" "Whitegold theme"

    if command_exists omarchy; then
        log_info "Setting active theme: Ristretto..."
        omarchy theme set ristretto || log_warning "Could not set theme to ristretto."
    else
        log_warning "Omarchy CLI not active, skipping theme activation."
    fi
}

setup_third_party_plugins() {
    log_step "Restoring Third-Party Omarchy Shell Plugins"

    local plugins_dir="$HOME/.config/omarchy/plugins"
    clone_or_update_repo "https://github.com/shrobin13/omarchy-global-window-tree.git" \
        "$plugins_dir/io.github.shrobin13.global-window-tree" "Global Window Tree plugin"
    clone_or_update_repo "https://github.com/twiking/omacontrol.git" \
        "$plugins_dir/io.github.twiking.omacontrol" "OmaControl plugin"
}

# ─────────────────────────────────────────────────────────────────────────────
# 5. Creating Symlinks
# ─────────────────────────────────────────────────────────────────────────────

link_config() {
    local src=$1
    local dest=$2

    if [[ ! -e "$src" ]] && [[ ! -L "$src" ]]; then
        log_warning "Source config $src not found, skipping"
        return 1
    fi

    if [[ -L "$dest" ]] && [[ "$(readlink "$dest")" == "$src" ]]; then
        log_success "Already linked: $dest"
        return 0
    fi

    local parent_dir
    parent_dir="$(dirname "$dest")"
    mkdir -p "$parent_dir"

    if [[ -e "$dest" ]] && [[ ! -L "$dest" ]]; then
        local backup_dest="${dest}.backup"
        log_warning "Existing config found at $dest. Backing up to $backup_dest"
        rm -rf "$backup_dest"
        mv "$dest" "$backup_dest"
    elif [[ -L "$dest" ]]; then
        log_info "Replacing outdated symlink: $dest"
        rm -f "$dest"
    fi

    log_info "Linking $src -> $dest"
    ln -s "$src" "$dest"
    log_success "Linked: $dest"
}

apply_dotfiles_symlinks() {
    log_step "Applying Dotfiles Symlinks"

    # Hyprland & Terminals
    link_config "$DOTFILES_DIR/hypr"               "$HOME/.config/hypr"
    link_config "$DOTFILES_DIR/kitty"              "$HOME/.config/kitty"
    link_config "$DOTFILES_DIR/foot/foot.ini"      "$HOME/.config/foot/foot.ini"
    link_config "$DOTFILES_DIR/xdg-terminals.list" "$HOME/.config/xdg-terminals.list"

    # Dev Tools, Git, MIME & Autostart
    link_config "$DOTFILES_DIR/git/config"                     "$HOME/.config/git/config"
    link_config "$DOTFILES_DIR/lazygit"                        "$HOME/.config/lazygit"
    link_config "$DOTFILES_DIR/neovim"                         "$HOME/.config/nvim"
    link_config "$DOTFILES_DIR/starship.toml"                  "$HOME/.config/starship.toml"
    link_config "$DOTFILES_DIR/mimeapps.list"                  "$HOME/.config/mimeapps.list"
    link_config "$DOTFILES_DIR/applications/Zoom.desktop"      "$HOME/.local/share/applications/Zoom.desktop"
    link_config "$DOTFILES_DIR/autostart/FDM.desktop"          "$HOME/.config/autostart/FDM.desktop"
    link_config "$DOTFILES_DIR/autostart/com.onepassword.OnePassword.desktop" \
        "$HOME/.config/autostart/com.onepassword.OnePassword.desktop"

    # Fcitx5 (US + OpenBangla)
    link_config "$DOTFILES_DIR/fcitx5/config"  "$HOME/.config/fcitx5/config"
    link_config "$DOTFILES_DIR/fcitx5/profile" "$HOME/.config/fcitx5/profile"
    for conf_file in "$DOTFILES_DIR/fcitx5/conf"/*.conf; do
        [[ -f "$conf_file" ]] || continue
        link_config "$conf_file" "$HOME/.config/fcitx5/conf/$(basename "$conf_file")"
    done

    # Omarchy 4 Shell, Controls, Defaults & Hooks
    link_config "$DOTFILES_DIR/omarchy/shell.json"       "$HOME/.config/omarchy/shell.json"
    link_config "$DOTFILES_DIR/omarchy/shell.toml"       "$HOME/.config/omarchy/shell.toml"
    link_config "$DOTFILES_DIR/omarchy/omacontrol.json"  "$HOME/.config/omarchy/omacontrol.json"
    link_config "$DOTFILES_DIR/omarchy/defaults/agent"     "$HOME/.config/omarchy/defaults/agent"
    link_config "$DOTFILES_DIR/omarchy/defaults/dictation" "$HOME/.config/omarchy/defaults/dictation"
    link_config "$DOTFILES_DIR/omarchy/hooks/post-update.d/update-center-refresh.hook" \
        "$HOME/.config/omarchy/hooks/post-update.d/update-center-refresh.hook"
    link_config "$DOTFILES_DIR/omarchy/hooks/theme-set.d/10-owe-sync" \
        "$HOME/.config/omarchy/hooks/theme-set.d/10-owe-sync"

    # Custom Omarchy Shell Plugins (rafi.*)
    if [[ -d "$DOTFILES_DIR/omarchy/plugins" ]]; then
        for plugin_dir in "$DOTFILES_DIR/omarchy/plugins"/rafi.*; do
            [[ -d "$plugin_dir" ]] || continue
            link_config "$plugin_dir" "$HOME/.config/omarchy/plugins/$(basename "$plugin_dir")"
        done
    fi

    # Shells
    link_config "$SCRIPTS_DIR/zshrc"  "$HOME/.zshrc"
    link_config "$SCRIPTS_DIR/bashrc" "$HOME/.bashrc"

    if [[ "$SHELL" != */zsh ]] && command_exists zsh; then
        log_info "Changing default shell to Zsh..."
        sudo chsh -s "$(which zsh)" "$USER"
        log_success "Shell set to Zsh!"
    fi
}

# ─────────────────────────────────────────────────────────────────────────────
# 6. Applying Omarchy Defaults, Controls & Superwhisper Settings
# ─────────────────────────────────────────────────────────────────────────────

apply_workspace_controls() {
    log_step "Applying Omarchy Defaults, Controls & Superwhisper Settings"

    if command_exists omarchy; then
        omarchy default browser chrome             || true
        omarchy default editor code                || true
        omarchy default terminal kitty             || true
        omarchy default agent --select agy         || true
        omarchy default dictation superwhisper     || true

        omarchy display text size 12               || true
        omarchy dock background auto               || true
        omarchy powerprofiles set ac balanced      || true
        omarchy powerprofiles set battery balanced || true

        if ! omarchy toggle enabled screensaver-off >/dev/null 2>&1; then
            omarchy toggle screensaver || true
        fi
        log_success "Omarchy workspace defaults & toggles applied."
    fi

    if command_exists superwhisper; then
        log_info "Applying Superwhisper dictation settings..."
        superwhisper models select cloud                        >/dev/null 2>&1 || true
        superwhisper general set language '"en"'                >/dev/null 2>&1 || true
        superwhisper general set tone '"semi-formal"'           >/dev/null 2>&1 || true
        superwhisper general set autoPasteEnabled true          >/dev/null 2>&1 || true
        superwhisper general set launchAtLogin true             >/dev/null 2>&1 || true
        superwhisper general set errorLoggingEnabled true       >/dev/null 2>&1 || true
        superwhisper general set linux.autoUnloadModels false   >/dev/null 2>&1 || true
        superwhisper general set linux.historyEnabled true      >/dev/null 2>&1 || true
        superwhisper general set linux.saveRecordingAudio false >/dev/null 2>&1 || true
        superwhisper general set recordingPreservationPeriod 0    >/dev/null 2>&1 || true
        superwhisper audio select ""                            >/dev/null 2>&1 || true
        superwhisper audio style simple                         >/dev/null 2>&1 || true
        superwhisper audio set enableSoundEffects true          >/dev/null 2>&1 || true
        superwhisper audio set soundEffectVolume 1.0            >/dev/null 2>&1 || true
        superwhisper shortcuts set toggle "Ctrl+Alt+Space"      >/dev/null 2>&1 || true
        superwhisper shortcuts set hold none                    >/dev/null 2>&1 || true
        superwhisper shortcuts set cancel "Escape"              >/dev/null 2>&1 || true
        log_success "Superwhisper settings applied."
    fi
}

# ─────────────────────────────────────────────────────────────────────────────
# 7. Post-Installation Setup (Node, PHP, Oh-My-Zsh)
# ─────────────────────────────────────────────────────────────────────────────

post_installation_runtimes() {
    log_step "Configuring Node, PHP & Zsh Runtimes"

    export NVM_DIR="$HOME/.config/nvm"
    if [[ -d "$NVM_DIR" ]] && [[ -s "$NVM_DIR/nvm.sh" ]]; then
        log_success "NVM already installed"
    else
        log_info "Installing NVM..."
        mkdir -p "$NVM_DIR"
        curl -o- https://raw.githubusercontent.com/nvm-sh/nvm/v0.40.1/install.sh | bash
        log_success "NVM installed!"
    fi

    if command_exists mise; then
        log_info "Configuring Node.js & pnpm via Mise..."
        mise use -g node@latest || log_warning "Mise node installation warning"
        eval "$(mise activate bash)"
        if command_exists npm; then
            npm install -g pnpm@latest || log_warning "Failed to install pnpm globally"
        fi
        export PATH="$HOME/.local/share/pnpm:$PATH"
    else
        log_warning "Mise not found, skipping global node/pnpm setup"
    fi

    if command_exists composer; then
        log_info "Installing global Laravel & Valet packages via Composer..."
        export PATH="$HOME/.config/composer/vendor/bin:$PATH"
        composer global require "laravel/installer" "genesisweb/valet-linux-plus" --no-interaction || \
            log_warning "Failed to install global Composer packages"
        if command_exists valet; then
            valet install --no-interaction || log_warning "Valet installation completed with warnings"
        fi
    fi

    if [[ ! -d "$HOME/.oh-my-zsh" ]]; then
        log_info "Installing Oh-My-Zsh..."
        RUNZSH=no KEEP_ZSHRC=yes sh -c "$(curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh)" "" --unattended
    fi

    local zsh_custom_plugins="$HOME/.oh-my-zsh/custom/plugins"
    mkdir -p "$zsh_custom_plugins"
    [[ -d "$zsh_custom_plugins/zsh-autosuggestions" ]] || \
        git clone https://github.com/zsh-users/zsh-autosuggestions "$zsh_custom_plugins/zsh-autosuggestions"
    [[ -d "$zsh_custom_plugins/zsh-syntax-highlighting" ]] || \
        git clone https://github.com/zsh-users/zsh-syntax-highlighting "$zsh_custom_plugins/zsh-syntax-highlighting"
    [[ -d "$zsh_custom_plugins/zsh-history-substring-search" ]] || \
        git clone https://github.com/zsh-users/zsh-history-substring-search "$zsh_custom_plugins/zsh-history-substring-search"
}

# ─────────────────────────────────────────────────────────────────────────────
# Main
# ─────────────────────────────────────────────────────────────────────────────

SKIP_OMARCHY=false
SKIP_PACKAGES=false

parse_args() {
    while [[ "$#" -gt 0 ]]; do
        case $1 in
            --skip-omarchy) SKIP_OMARCHY=true ;;
            --skip-packages) SKIP_PACKAGES=true ;;
            -h|--help)
                echo "Usage: ./setup.sh [options]"
                echo "Options:"
                echo "  --skip-omarchy   Skip Omarchy installation/bootstrapping"
                echo "  --skip-packages  Skip custom system package restoration via yay"
                exit 0
                ;;
            *) echo "Unknown parameter: $1"; exit 1 ;;
        esac
        shift
    done
}

main() {
    parse_args "$@"

    echo ""
    echo -e "${CYAN}╔══════════════════════════════════════════════════════════════╗${NC}"
    echo -e "${CYAN}║         Unified Omarchy 4 & Dotfiles Setup Script            ║${NC}"
    echo -e "${CYAN}╚══════════════════════════════════════════════════════════════╝${NC}"
    echo ""

    preflight_checks

    if [[ "$SKIP_OMARCHY" == "true" ]]; then
        log_warning "Skipping Omarchy bootstrapping..."
    else
        bootstrap_omarchy
    fi

    if [[ "$SKIP_PACKAGES" == "true" ]]; then
        log_warning "Skipping custom system package restoration..."
    else
        install_custom_packages
    fi

    if [[ "$SKIP_OMARCHY" == "true" ]]; then
        log_warning "Skipping theme & plugin restore..."
    else
        setup_custom_themes
        setup_third_party_plugins
    fi

    apply_dotfiles_symlinks

    if [[ "$SKIP_OMARCHY" != "true" ]]; then
        apply_workspace_controls
    fi

    post_installation_runtimes

    if command_exists hyprctl; then
        hyprctl reload >/dev/null 2>&1 || true
    fi
    if command_exists omarchy; then
        omarchy restart shell >/dev/null 2>&1 || true
    fi

    echo ""
    echo -e "${GREEN}══════════════════════════════════════════════════════════════${NC}"
    echo -e "${GREEN}        Omarchy 4 & Dotfiles Setup Complete!                  ${NC}"
    echo -e "${GREEN}══════════════════════════════════════════════════════════════${NC}"
    echo -e "  Next steps:"
    echo -e "    1. Restart your terminal or run: ${CYAN}exec zsh${NC}"
    echo -e "    2. Log out/in (or run 'newgrp docker') for docker group access"
    echo ""
}

main "$@"
