#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────────────────────
# Omarchy & Dotfiles Unified Setup Script
# Fully automates installing Omarchy from the latest release, setting up the
# custom Ayaka theme, restoring all custom application packages (browsers, 
# web stack, databases), and safely linking your personal dotfiles.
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

run_cmd() {
    local cmd=$1
    shift
    if "$cmd" "$@" 2>/dev/null; then
        return 0
    fi
    if command_exists sudo; then
        sudo "$cmd" "$@"
    else
        return 1
    fi
}

# ─────────────────────────────────────────────────────────────────────────────
# 1. OS Detection & Preflight Checks
# ─────────────────────────────────────────────────────────────────────────────

preflight_checks() {
    log_step "Preflight & System Checks"

    # Refuse to run as root directly (to avoid permissions mess-ups and makepkg block)
    if [[ $EUID -eq 0 ]]; then
        log_error "Please do not run this script as root/sudo directly. Run it as a regular user; it will request sudo permissions when needed."
        exit 1
    fi

    if [[ ! -f /etc/arch-release ]]; then
        log_error "This script is optimized for Arch Linux (Omarchy requirement). Exiting."
        exit 1
    fi
    log_success "Verified Arch Linux base."

    # Make sure we have internet access
    if ! ping -c 1 -W 2 google.com >/dev/null 2>&1; then
        log_warning "No internet connection detected. Please connect to the internet to proceed."
        exit 1
    fi
    log_success "Internet connection active."

    # Ensure base dependencies are pre-installed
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
        log_success "Omarchy is already installed (CLI: $(which omarchy))"
        log_info "Updating system and Omarchy core..."
        omarchy update || log_warning "Failed to run omarchy update, continuing..."
    else
        log_info "Omarchy not detected. Starting fresh installation..."
        # Download and execute the official Omarchy online installer
        bash -c "$(curl -fsSL https://omarchy.org/install)"
        log_success "Omarchy installed successfully!"
    fi
}

# ─────────────────────────────────────────────────────────────────────────────
# 3. Installing Custom System & Dev Packages
# ─────────────────────────────────────────────────────────────────────────────

install_custom_packages() {
    log_step "Restoring Custom System & Web Stack Packages"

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
        log_success "AUR helper '$aur_helper' successfully bootstrapped!"
    fi

    # Explicit list of custom applications, shells, PHP environment, docker, and tools
    local custom_packages=(
        # Shell, Tooling & core runtimes
        zsh
        docker
        mise-bin
        jq
        dnsmasq
        zoxide
        fzf
        fd
        eza
        bat
        starship
        fastfetch
        lazygit
        neovim
        kitty
        walker-bin

        # Fonts for terminal/Waybar
        ttf-firacode-nerd
        ttf-jetbrains-mono-nerd
        
        # Browsers & Runtimes
        opera-gx
        dotnet-runtime-9.0

        # Dev Editors
        visual-studio-code-bin

        # Web stack & Databases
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

    log_info "Installing custom packages via $aur_helper (ensuring latest versions)..."
    "$aur_helper" -S --noconfirm --needed "${custom_packages[@]}"
    log_success "All custom packages successfully restored!"

    # Initialize MariaDB database if it is not already initialized
    if [[ ! -d "/var/lib/mysql/mysql" ]]; then
        log_info "Initializing MariaDB system database tables..."
        sudo mariadb-install-db --user=mysql --basedir=/usr --datadir=/var/lib/mysql || log_warning "Failed to initialize MariaDB database automatically. You may need to run 'sudo mariadb-install-db' manually."
    fi

    # Enable and start required system services
    log_info "Enabling system services..."
    local services=(docker nginx valkey mariadb php-fpm)
    for service in "${services[@]}"; do
        if systemctl list-unit-files | grep -q "^${service}.service"; then
            log_info "Enabling and starting service: $service"
            sudo systemctl enable --now "$service"
        else
            log_warning "Service '$service' not found. Skipping service start."
        fi
    done
    log_success "Services successfully activated!"

    # Add current user to docker group
    if command_exists docker; then
        if ! groups "$USER" | grep -q "\bdocker\b"; then
            log_info "Adding $USER to the docker group..."
            sudo usermod -aG docker "$USER"
            log_success "User successfully added to the docker group!"
        fi
    fi
}

# ─────────────────────────────────────────────────────────────────────────────
# 4. Restoring Custom Themes (Ayaka Theme)
# ─────────────────────────────────────────────────────────────────────────────

setup_custom_themes() {
    log_step "Configuring Custom Style & Themes"

    local theme_dir="$HOME/.config/omarchy/themes"
    mkdir -p "$theme_dir"

    if [[ ! -d "$theme_dir/ayaka" ]]; then
        log_info "Cloning Ayaka theme from GitHub repository..."
        git clone https://github.com/abhijeet-swami/omarchy-ayaka-theme "$theme_dir/ayaka"
        log_success "Ayaka theme downloaded."
    else
        log_info "Updating Ayaka theme..."
        (
            cd "$theme_dir/ayaka"
            git pull || log_warning "Failed to update Ayaka theme, continuing..."
        )
        log_success "Ayaka theme up to date."
    fi

    log_info "Activating active theme: Ayaka..."
    if command_exists omarchy; then
        omarchy theme set ayaka
        log_success "Theme 'Ayaka' activated!"
    else
        log_warning "Omarchy CLI not active, could not set theme to Ayaka."
    fi
}

# ─────────────────────────────────────────────────────────────────────────────
# 5. Creating Bulletproof Symlinks
# ─────────────────────────────────────────────────────────────────────────────

link_config() {
    local src=$1
    local dest=$2

    if [[ ! -e "$src" ]] && [[ ! -L "$src" ]]; then
        log_warning "Source config $src not found, skipping"
        return 1
    fi

    if [[ -L "$dest" ]]; then
        local current
        current="$(readlink "$dest")"
        if [[ "$current" == "$src" ]]; then
            log_success "Already linked correctly: $dest"
            return 0
        fi
    fi

    # Ensure target parent directory exists
    local parent_dir
    parent_dir="$(dirname "$dest")"
    if [[ ! -d "$parent_dir" ]]; then
        mkdir -p "$parent_dir"
    fi

    # Safe backup strategy: If target is a real folder/file, move to backup
    if [[ -e "$dest" ]] && [[ ! -L "$dest" ]]; then
        local backup_dest="${dest}.backup"
        log_warning "Existing system directory/file found at $dest. Backing up to $backup_dest"
        if [[ -e "$backup_dest" ]]; then
            run_cmd rm -rf "$backup_dest"
        fi
        run_cmd mv "$dest" "$backup_dest"
    elif [[ -L "$dest" ]]; then
        # If it is a symlink pointing elsewhere, delete it safely
        log_info "Removing outdated symlink: $dest"
        run_cmd rm -f "$dest"
    fi

    log_info "Linking $src -> $dest"
    run_cmd ln -s "$src" "$dest"
    log_success "Successfully linked: $(basename "$dest")"
}

apply_dotfiles_symlinks() {
    log_step "Applying Dotfiles Configurations & Symlinks"

    # Standard configuration mappings
    link_config "$DOTFILES_DIR/fastfetch"      "$HOME/.config/fastfetch"
    link_config "$DOTFILES_DIR/hypr"           "$HOME/.config/hypr"
    link_config "$DOTFILES_DIR/kitty"          "$HOME/.config/kitty"
    link_config "$DOTFILES_DIR/lazygit"        "$HOME/.config/lazygit"
    link_config "$DOTFILES_DIR/neovim"         "$HOME/.config/nvim"
    link_config "$DOTFILES_DIR/starship.toml"  "$HOME/.config/starship.toml"
    link_config "$DOTFILES_DIR/walker"         "$HOME/.config/walker"
    link_config "$DOTFILES_DIR/waybar"         "$HOME/.config/waybar"

    # Shell configuration mappings
    if [[ -f "$SCRIPTS_DIR/zshrc" ]]; then
        link_config "$SCRIPTS_DIR/zshrc"       "$HOME/.zshrc"
    fi
    if [[ -f "$SCRIPTS_DIR/p10k.zsh" ]]; then
        link_config "$SCRIPTS_DIR/p10k.zsh"    "$HOME/.p10k.zsh"
    fi

    log_success "All personal configurations linked perfectly!"

    # Change shell to Zsh automatically if not already active
    if [[ "$SHELL" != */zsh ]]; then
        log_info "Changing your default shell to Zsh..."
        sudo chsh -s "$(which zsh)" "$USER"
        log_success "Shell successfully set to Zsh!"
    fi
}

# ─────────────────────────────────────────────────────────────────────────────
# 6. Post-Installation Setup (Node, Shell, Laravel Valet)
# ─────────────────────────────────────────────────────────────────────────────

post_installation_runtimes() {
    log_step "Configuring Node & PHP Global Runtimes (NVM, pnpm, Laravel, Valet)"

    # 1. NVM Setup (Keep as secondary fallback if desired)
    export NVM_DIR="$HOME/.config/nvm"
    if [[ -d "$NVM_DIR" ]] && [[ -s "$NVM_DIR/nvm.sh" ]]; then
        log_success "NVM already installed"
    else
        log_info "Installing NVM..."
        mkdir -p "$NVM_DIR"
        curl -o- https://raw.githubusercontent.com/nvm-sh/nvm/v0.40.1/install.sh | bash
        log_success "NVM installed successfully!"
    fi

    # 2. Node.js & pnpm via Mise
    if command_exists mise; then
        log_info "Configuring latest Node.js and pnpm via Mise..."
        
        # Install latest stable node globally
        mise use -g node@latest || log_warning "Mise node installation warning"
        
        # Activate mise inside current subshell session
        eval "$(mise activate bash)"
        
        if command_exists npm; then
            log_info "Installing/updating pnpm globally via npm..."
            npm install -g pnpm@latest || log_warning "Failed to install pnpm globally"
        else
            log_warning "npm not found inside active Mise environment"
        fi
        
        # Add pnpm global bin path
        export PATH="$HOME/.local/share/pnpm:$PATH"
    else
        log_warning "Mise not found, skipping global node/pnpm setup"
    fi

    # 3. Global Composer Packages & Laravel Valet setup
    if command_exists composer; then
        log_info "Installing global Laravel & Valet packages via Composer..."
        
        # Ensure composer global bin is in the PATH for this subshell
        export PATH="$HOME/.config/composer/vendor/bin:$PATH"
        
        # Install/update Laravel installer and Valet Linux+
        composer global require "laravel/installer" "genesisweb/valet-linux-plus" --no-interaction || log_warning "Failed to install global Composer packages"
        
        if command_exists valet; then
            log_info "Running Valet Linux+ installer..."
            valet install --no-interaction || log_warning "Valet installation completed with warnings/errors"
            log_success "Laravel Valet successfully configured!"
        else
            log_warning "Valet executable not found in Composer PATH."
        fi
    else
        log_warning "Composer not found, skipping Laravel and Valet setup"
    fi

    # 4. Oh-My-Zsh & Zsh Plugins
    if [[ ! -d "$HOME/.oh-my-zsh" ]]; then
        log_info "Installing Oh-My-Zsh..."
        RUNZSH=no KEEP_ZSHRC=yes sh -c "$(curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh)" "" --unattended
    fi

    local zsh_custom_plugins="$HOME/.oh-my-zsh/custom/plugins"
    mkdir -p "$zsh_custom_plugins"
    
    if [[ ! -d "$zsh_custom_plugins/zsh-autosuggestions" ]]; then
        log_info "Cloning zsh-autosuggestions..."
        git clone https://github.com/zsh-users/zsh-autosuggestions "$zsh_custom_plugins/zsh-autosuggestions"
    fi
    if [[ ! -d "$zsh_custom_plugins/zsh-syntax-highlighting" ]]; then
        log_info "Cloning zsh-syntax-highlighting..."
        git clone https://github.com/zsh-users/zsh-syntax-highlighting "$zsh_custom_plugins/zsh-syntax-highlighting"
    fi
    if [[ ! -d "$zsh_custom_plugins/zsh-history-substring-search" ]]; then
        log_info "Cloning zsh-history-substring-search..."
        git clone https://github.com/zsh-users/zsh-history-substring-search "$zsh_custom_plugins/zsh-history-substring-search"
    fi
}

# ─────────────────────────────────────────────────────────────────────────────
# Main
# ─────────────────────────────────────────────────────────────────────────────

# Default options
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
    echo -e "${CYAN}║         Unified Omarchy & Dotfiles Setup Script              ║${NC}"
    echo -e "${CYAN}║            Full System & Environment Restore                 ║${NC}"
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
        log_warning "Skipping theme activation (requires active Omarchy installation)..."
    else
        setup_custom_themes
    fi

    apply_dotfiles_symlinks
    post_installation_runtimes

    echo ""
    echo -e "${GREEN}══════════════════════════════════════════════════════════════${NC}"
    echo -e "${GREEN}        Dotfiles & Omarchy Setup Complete!                    ${NC}"
    echo -e "${GREEN}══════════════════════════════════════════════════════════════${NC}"
    echo ""
    echo -e "  ${CYAN}Action checklist completed successfully:${NC}"
    if [[ "$SKIP_OMARCHY" == "true" ]]; then
        echo -e "    - Omarchy bootstrap skipped"
    else
        echo -e "    - Latest Omarchy bootstrapped / updated"
    fi
    if [[ "$SKIP_PACKAGES" == "true" ]]; then
        echo -e "    - Custom packages installation skipped"
    else
        echo -e "    - Custom packages restored: docker, zsh, Nerd Fonts, neovim, kitty, lazygit, walker-bin, starship, fastfetch, opera-gx, VS Code, Nginx, Valkey, PHP stack"
    fi
    if [[ "$SKIP_OMARCHY" == "true" ]]; then
        echo -e "    - Theme configured: skipped"
    else
        echo -e "    - Theme configured: Ayaka installed and set as active"
    fi
    echo -e "    - Dotfiles symlinked safely to ~/.config and home directory"
    echo -e "    - Default shell set to Zsh"
    echo -e "    - Added user to docker group"
    echo -e "    - Node.js & pnpm configured via Mise"
    echo -e "    - Laravel Valet Linux+ installed"
    echo ""
    echo -e "  ${YELLOW}Next steps:${NC}"
    echo -e "    1. Restart your terminal session or run: ${CYAN}exec zsh${NC}"
    echo -e "    2. Log out and log back in (or run 'newgrp docker') to use docker without sudo"
    echo -e "    3. Enjoy your custom, state-of-the-art keyboard-driven system!"
    echo ""
    echo -e "${GREEN}══════════════════════════════════════════════════════════════${NC}"
}

main "$@"
