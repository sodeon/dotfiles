#!/usr/bin/env bash
set -euo pipefail

# Copy live macOS configs from $HOME into dotfiles/macos/, preserving permissions & timestamps
# while stripping macOS extended attributes and Finder clutter (.DS_Store, .localized).
#
# Usage:
#   ./macos/backup.sh [--dry-run] [--diff]

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=./backup-restore-config-spec.sh
source "$SCRIPT_DIR/backup-restore-config-spec.sh"

DRY_RUN=0
DIFF_ONLY=0
for arg in "$@"; do
	case "$arg" in
		--dry-run|-n) DRY_RUN=1 ;;
		--diff|-d)    DIFF_ONLY=1 ;;
		-h|--help)
			sed -n '4,8p' "$0" | sed 's/^# \{0,1\}//'
			exit 0
			;;
		*)
			echo "Unknown option: $arg" >&2
			exit 1
			;;
	esac
done

same_physical_path() {
	local a="$1" b="$2"
	[[ -e "$a" && -e "$b" ]] && [[ "$(realpath "$a")" == "$(realpath "$b")" ]]
}

backup_file() {
	local repo_rel="$1" live_rel="$2" mode="$3"
	local src="$HOME/$live_rel"
	local dst="$SCRIPT_DIR/$repo_rel"

	if [[ ! -f "$src" ]]; then
		printf "  [SKIP] missing live file: ~/%s\n" "$live_rel" >&2
		return 0
	fi
	if same_physical_path "$src" "$dst"; then
		return 0
	fi
	if [[ -f "$dst" && ! -L "$dst" ]] && cmp -s "$src" "$dst"; then
		return 0
	fi

	if [[ "$DIFF_ONLY" == "1" ]]; then
		diff -u "$dst" "$src" || true
		return 0
	fi
	if [[ "$DRY_RUN" == "1" ]]; then
		printf "  [DRY-RUN] backup ~/%s -> %s\n" "$live_rel" "$repo_rel"
		return 0
	fi

	mkdir -p "$(dirname "$dst")"
	local tmp="${dst}.tmp.$$"
	cp -pX "$src" "$tmp"
	if [[ -n "$mode" ]]; then
		chmod "$mode" "$tmp"
	fi
	mv -f "$tmp" "$dst"
	printf "  [BACKED UP] ~/%s -> %s\n" "$live_rel" "$repo_rel"
}

backup_template() {
	local repo_rel="$1" live_rel="$2" mode="$3"
	local src="$HOME/$live_rel"
	local dst="$SCRIPT_DIR/$repo_rel"

	if [[ ! -f "$src" ]]; then
		printf "  [SKIP] missing live file: ~/%s\n" "$live_rel" >&2
		return 0
	fi

	local tmp
	tmp="$(mktemp "${TMPDIR:-/tmp}/dotfiles-tpl.XXXXXX")"
	sed "s|${HOME}|/Users/andy|g" "$src" > "$tmp"

	if [[ -f "$dst" && ! -L "$dst" ]] && cmp -s "$tmp" "$dst"; then
		rm -f "$tmp"
		return 0
	fi

	if [[ "$DIFF_ONLY" == "1" ]]; then
		diff -u "$dst" "$tmp" || true
		rm -f "$tmp"
		return 0
	fi
	if [[ "$DRY_RUN" == "1" ]]; then
		printf "  [DRY-RUN] backup (template) ~/%s -> %s\n" "$live_rel" "$repo_rel"
		rm -f "$tmp"
		return 0
	fi

	mkdir -p "$(dirname "$dst")"
	touch -r "$src" "$tmp"
	if [[ -n "$mode" ]]; then
		chmod "$mode" "$tmp"
	fi
	mv -f "$tmp" "$dst"
	printf "  [BACKED UP] ~/%s -> %s (template)\n" "$live_rel" "$repo_rel"
}

backup_dir() {
	local repo_rel="$1" live_rel="$2"
	local src="$HOME/$live_rel"
	local dst="$SCRIPT_DIR/$repo_rel"

	if [[ ! -d "$src" ]]; then
		printf "  [SKIP] missing live dir: ~/%s\n" "$live_rel" >&2
		return 0
	fi
	if same_physical_path "$src" "$dst"; then
		return 0
	fi

	if [[ "$DIFF_ONLY" == "1" ]]; then
		diff -ru --exclude='.DS_Store' --exclude='.localized' "$dst" "$src" || true
		return 0
	fi
	if [[ "$DRY_RUN" == "1" ]]; then
		local changes
		changes="$(rsync -rptn --itemize-changes --delete --exclude='.DS_Store' --exclude='.localized' "$src/" "$dst/" 2>/dev/null || true)"
		if [[ -n "$changes" ]]; then
			printf "  [DRY-RUN] backup dir ~/%s -> %s\n" "$live_rel" "$repo_rel"
			printf "%s\n" "$changes" | sed 's/^/    /'
		fi
		return 0
	fi

	mkdir -p "$dst"
	local changes
	changes="$(rsync -rpt --itemize-changes --delete --exclude='.DS_Store' --exclude='.localized' "$src/" "$dst/")"
	if [[ -n "$changes" ]]; then
		printf "  [BACKED UP] ~/%s/ -> %s/\n" "$live_rel" "$repo_rel"
	fi
}

for entry in "${FILE_ENTRIES[@]}"; do
	IFS='|' read -r repo_rel live_rel mode <<< "$entry"
	backup_file "$repo_rel" "$live_rel" "$mode"
done

for entry in "${DIR_ENTRIES[@]}"; do
	IFS='|' read -r repo_rel live_rel <<< "$entry"
	backup_dir "$repo_rel" "$live_rel"
done

for entry in "${TEMPLATE_ENTRIES[@]}"; do
	IFS='|' read -r repo_rel live_rel mode <<< "$entry"
	backup_template "$repo_rel" "$live_rel" "$mode"
done
