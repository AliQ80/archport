#!/usr/bin/env bash

set -euo pipefail

###=== CONFIG ===###
config_dir="$HOME/.config/archport"
main_file="$config_dir/pkglist-main"
aur_file="$config_dir/pkglist-aur"
flatpak_file="$config_dir/pkglist-flathub"

# Ensure config directory exists
mkdir -p "$config_dir"

###=== FUNCTIONS ===###

# Use pacman with sudo for main repo installs
sudo_pacman() {
  sudo pacman -S "$@"
}

check_and_install_deps() {
  required_cmds=(paru flatpak gum bat)
  missing=()

  for cmd in "${required_cmds[@]}"; do
    if ! command -v "$cmd" &>/dev/null; then
      missing+=("$cmd")
    fi
  done

  if (( ${#missing[@]} > 0 )); then
    echo "🔍 Missing required commands: ${missing[*]}"
    echo "🛠 Installing dependencies..."

    sudo pacman -Sy --needed base-devel git

    for pkg in "${missing[@]}"; do
      case "$pkg" in
        paru)
          echo "📦 Installing paru..."
          if command -v yay &>/dev/null; then
            echo "➡️ yay detected. Installing paru via yay..."
            yay -S --noconfirm paru
          else
            echo "❌ yay not found. Cloning paru from AUR..."
            git clone https://aur.archlinux.org/paru.git /tmp/paru
            pushd /tmp/paru
            makepkg -si --noconfirm
            popd
          fi
          ;;
        *)
          echo "📦 Installing $pkg via pacman or paru..."
          sudo pacman -S --needed "$pkg" || paru -S --needed "$pkg"
          ;;
      esac
    done
  fi
}

sort_installed() {
  case "$1" in
    main)
      pacman -Qent | awk '{print $1}' | sort -u
      ;;
    aur)
      paru -Qqem | sort -u
      ;;
    flathub)
      flatpak list --app --columns=application | awk '{$1=$1};1' | grep -v '^$' | sort -u
      ;;
  esac
}

generate_lists() {
  echo "💾 Saving package lists to $config_dir"
  pacman -Qent | awk '{print $1}' | sort -u > "$main_file"
  paru -Qqem | sort -u > "$aur_file"
  flatpak list --app --columns=application | awk '{$1=$1};1' | grep -v '^$' | sort -u > "$flatpak_file"
  echo "✅ Lists saved."
}

install_from_list() {
  local file=$1
  local cmd=$2
  local label=$3
  local -n summary_ref=$4
  local -n failed_ref=$5

  mapfile -t to_install < <(comm -23 <(sort "$file") <(sort_installed "$label") | gum choose --no-limit --header="Select $label packages to install" || true)

  if [[ ${#to_install[@]} -gt 0 ]]; then
    echo "📦 Installing selected $label packages:"
    printf '%s
' "${to_install[@]}"
    if eval "$cmd --needed ${to_install[*]}"; then
      summary_ref+=("$label: $(IFS=, ; echo "${to_install[*]}")")
    else
      echo "❌ Failed to install some $label packages."
      failed_ref+=("$label: $(IFS=, ; echo "${to_install[*]}")")
    fi
  else
    echo "❕ No $label packages selected or all are already installed."
    summary_ref+=("$label: skipped")
  fi
}


###=== MAIN ===###

if [[ ${1:-} == "--last-run" ]]; then
  log_file="$HOME/.config/archport/archport.log"
  if [[ -f $log_file ]]; then
    awk '/\[.*\] Run:/ {i++} {if(i==run) print} /\[.*\] Run:/ {run++}' run=$(grep -c '^\[.*\] Run:' "$log_file") "$log_file"
  else
    echo "No log file found at $log_file"
  fi
  exit 0
fi

if [[ ${1:-} == "--view-log" ]]; then
  log_file="$HOME/.config/archport/archport.log"
  if [[ -f $log_file ]]; then
    bat --paging=always "$log_file"
  else
    echo "No log file found at $log_file"
  fi
  exit 0
fi

if [[ ${1:-} == "--check-deps-only" ]]; then
  check_and_install_deps
  exit 0
fi

check_and_install_deps

echo "📁 Package list location: $config_dir"
echo

choice=$(gum choose "Install packages" "Update package list")

if [[ $choice == "Update package list" ]]; then
  update_action=$(gum choose --header="⚠️ This will overwrite your current package lists. What would you like to do?" "Backup and overwrite" "Overwrite without backup" "Cancel update package list")

  case "$update_action" in
    "Backup and overwrite")
      timestamp=$(date +%Y%m%d-%H%M%S)
      cp "$main_file" "$main_file.bak-$timestamp" 2>/dev/null || true
      cp "$aur_file" "$aur_file.bak-$timestamp" 2>/dev/null || true
      cp "$flatpak_file" "$flatpak_file.bak-$timestamp" 2>/dev/null || true
      echo "🗄️ Backup created with timestamp: $timestamp"
      ;&
    "Overwrite without backup")
      generate_lists
      ;;
    "Cancel update package list")
      echo "❌ Cancelled by user."
      exit 0
      ;;
  esac
  exit 0
  exit 0
fi

# Validate lists exist
missing_files=0
[[ ! -f $main_file ]] && missing_files=1
[[ ! -f $aur_file ]] && missing_files=1
[[ ! -f $flatpak_file ]] && missing_files=1

if (( missing_files )); then
  echo "❌ One or more list files are missing in $config_dir. Please run 'Update package list' first."
  exit 1
fi

source_choice=$(gum choose "all" "main" "aur" "flathub")
declare -a summary=()
declare -a summary_failed=()

[[ $source_choice == "main" || $source_choice == "all" ]] && install_from_list "$main_file" sudo_pacman "main" summary summary_failed
[[ $source_choice == "aur" || $source_choice == "all" ]] && install_from_list "$aur_file" "paru -S" "aur" summary summary_failed

if [[ $source_choice == "flathub" || $source_choice == "all" ]]; then
  mapfile -t to_install < <(comm -23 <(sort "$flatpak_file") <(sort_installed flathub) | gum choose --no-limit --header="Select Flatpak apps to install")
  if [[ ${#to_install[@]} -gt 0 ]]; then
    for app in "${to_install[@]}"; do
      flatpak install -y flathub "$app"
    done
    summary+=("flathub: $(IFS=, ; echo "${to_install[*]}")")
  else
    echo "❕ No Flatpak apps selected or all are already installed."
    summary+=("flathub: skipped")
  fi
fi

echo -e "\n🎯 Summary of actions:"
for line in "${summary[@]}"; do
  echo -e "[1;34m - $line[0m"
done

log_file="$config_dir/archport.log"

# Limit log file to last 10 runs
if [[ -f $log_file ]]; then
  line_count=$(grep -c '^\[.*\] Run:' "$log_file" || true)
  if (( line_count >= 10 )); then
    tmp_log=$(mktemp)
    awk '/\[.*\] Run:/ {i++} i>=(line_count-9)' line_count=$line_count "$log_file" > "$tmp_log"
    mv "$tmp_log" "$log_file"
  fi
fi
echo "[$(date '+%Y-%m-%d %H:%M:%S')] Run:" >> "$log_file"
echo -e "
🎯 Summary of successful actions:" >> "$log_file"
for line in "${summary[@]}"; do
  echo " - $line" >> "$log_file"
done
if (( ${#summary_failed[@]} > 0 )); then
  echo -e "
❌ Failed installs:" | tee -a "$log_file"
  for fail in "${summary_failed[@]}"; do
    echo " - $fail" >> "$log_file"
    echo -e "[1;31m - $fail[0m"
  done
fi

echo -e "
🎉 All done!" | tee -a "$log_file"
