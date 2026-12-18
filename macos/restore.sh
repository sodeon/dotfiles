#!/usr/bin/env bash
set -euo pipefail

# Copy tracked macOS configs from dotfiles/macos/ to $HOME, preserving permissions & timestamps,
# stripping macOS xattrs/.DS_Store, and replacing any existing symlinks with real copies.
#
# Usage:
#   ./macos/restore.sh [--dry-run] [--diff]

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

restore_file() {
	local repo_rel="$1" live_rel="$2" mode="$3"
	local src="$SCRIPT_DIR/$repo_rel"
	local dst="$HOME/$live_rel"

	if [[ ! -f "$src" ]]; then
		printf "  [SKIP] missing repo file: %s\n" "$repo_rel" >&2
		return 0
	fi

	local is_link=0
	[[ -L "$dst" ]] && is_link=1

	if [[ "$is_link" == "0" && -f "$dst" ]] && cmp -s "$src" "$dst"; then
		if [[ "$DRY_RUN" == "0" && "$DIFF_ONLY" == "0" && -n "$mode" ]]; then
			chmod "$mode" "$dst"
		fi
		return 0
	fi

	if [[ "$DIFF_ONLY" == "1" ]]; then
		if [[ "$is_link" == "1" ]]; then
			printf "  [SYMLINK] ~/%s -> %s (will convert to regular copy)\n" "$live_rel" "$(readlink "$dst")"
		fi
		diff -u "$dst" "$src" || true
		return 0
	fi
	if [[ "$DRY_RUN" == "1" ]]; then
		if [[ "$is_link" == "1" ]]; then
			printf "  [DRY-RUN] de-link & restore %s -> ~/%s\n" "$repo_rel" "$live_rel"
		else
			printf "  [DRY-RUN] restore %s -> ~/%s\n" "$repo_rel" "$live_rel"
		fi
		return 0
	fi

	mkdir -p "$(dirname "$dst")"
	local tmp="${dst}.tmp.$$"
	cp -pX "$src" "$tmp"
	if [[ -n "$mode" ]]; then
		chmod "$mode" "$tmp"
	fi
	mv -f "$tmp" "$dst"
	if [[ "$is_link" == "1" ]]; then
		printf "  [DE-LINKED & RESTORED] %s -> ~/%s\n" "$repo_rel" "$live_rel"
	else
		printf "  [RESTORED] %s -> ~/%s\n" "$repo_rel" "$live_rel"
	fi
}

restore_template() {
	local repo_rel="$1" live_rel="$2" mode="$3"
	local src="$SCRIPT_DIR/$repo_rel"
	local dst="$HOME/$live_rel"

	if [[ ! -f "$src" ]]; then
		printf "  [SKIP] missing repo file: %s\n" "$repo_rel" >&2
		return 0
	fi

	local is_link=0
	[[ -L "$dst" ]] && is_link=1

	local tmp
	tmp="$(mktemp "${TMPDIR:-/tmp}/dotfiles-tpl.XXXXXX")"
	sed "s|/Users/andy|${HOME}|g" "$src" > "$tmp"

	if [[ "$is_link" == "0" && -f "$dst" ]] && cmp -s "$tmp" "$dst"; then
		rm -f "$tmp"
		if [[ "$DRY_RUN" == "0" && "$DIFF_ONLY" == "0" && -n "$mode" ]]; then
			chmod "$mode" "$dst"
		fi
		return 0
	fi

	if [[ "$DIFF_ONLY" == "1" ]]; then
		diff -u "$dst" "$tmp" || true
		rm -f "$tmp"
		return 0
	fi
	if [[ "$DRY_RUN" == "1" ]]; then
		printf "  [DRY-RUN] restore (template) %s -> ~/%s\n" "$repo_rel" "$live_rel"
		rm -f "$tmp"
		return 0
	fi

	mkdir -p "$(dirname "$dst")"
	touch -r "$src" "$tmp"
	if [[ -n "$mode" ]]; then
		chmod "$mode" "$tmp"
	fi
	mv -f "$tmp" "$dst"
	printf "  [RESTORED] %s -> ~/%s (template)\n" "$repo_rel" "$live_rel"
}

restore_dir() {
	local repo_rel="$1" live_rel="$2"
	local src="$SCRIPT_DIR/$repo_rel"
	local dst="$HOME/$live_rel"

	if [[ ! -d "$src" ]]; then
		printf "  [SKIP] missing repo dir: %s\n" "$repo_rel" >&2
		return 0
	fi

	local is_link=0
	[[ -L "$dst" ]] && is_link=1

	if [[ "$DIFF_ONLY" == "1" ]]; then
		if [[ "$is_link" == "1" ]]; then
			printf "  [SYMLINK] ~/%s -> %s (will convert to regular dir copy)\n" "$live_rel" "$(readlink "$dst")"
		fi
		diff -ru --exclude='.DS_Store' --exclude='.localized' "$dst" "$src" || true
		return 0
	fi
	if [[ "$DRY_RUN" == "1" ]]; then
		if [[ "$is_link" == "1" ]]; then
			printf "  [DRY-RUN] de-link & restore dir %s/ -> ~/%s/\n" "$repo_rel" "$live_rel"
			return 0
		fi
		local changes
		changes="$(rsync -rptn --itemize-changes --delete --exclude='.DS_Store' --exclude='.localized' "$src/" "$dst/" 2>/dev/null || true)"
		if [[ -n "$changes" ]]; then
			printf "  [DRY-RUN] restore dir %s/ -> ~/%s/\n" "$repo_rel" "$live_rel"
			printf "%s\n" "$changes" | sed 's/^/    /'
		fi
		return 0
	fi

	if [[ "$is_link" == "1" ]]; then
		rm -f "$dst"
	fi
	mkdir -p "$dst"
	local changes
	changes="$(rsync -rpt --itemize-changes --delete --exclude='.DS_Store' --exclude='.localized' "$src/" "$dst/")"
	if [[ "$is_link" == "1" ]]; then
		printf "  [DE-LINKED & RESTORED] %s/ -> ~/%s/\n" "$repo_rel" "$live_rel"
	elif [[ -n "$changes" ]]; then
		printf "  [RESTORED] %s/ -> ~/%s/\n" "$repo_rel" "$live_rel"
	fi
}

sync_omniwm_blank_helpers() {
	local default_lib="$HOME/.config/omniwm/shell/default/lib"
	local blank_lib="$HOME/.config/omniwm/shell/blank/lib"
	local cc_src="$SCRIPT_DIR/.config/omniwm/shell/widgets/control-center"
	local blank_cc="$HOME/.config/omniwm/shell/blank/widgets/control-center"

	if [[ "$DIFF_ONLY" == "1" || "$DRY_RUN" == "1" ]]; then
		return 0
	fi
	if [[ -d "$default_lib" ]]; then
		[[ -L "$blank_lib" ]] && rm -f "$blank_lib"
		mkdir -p "$blank_lib"
		rsync -rpt --delete --exclude='.DS_Store' --exclude='.localized' "$default_lib/" "$blank_lib/"
	fi
	if [[ -d "$cc_src" ]]; then
		[[ -L "$blank_cc" ]] && rm -f "$blank_cc"
		mkdir -p "$blank_cc"
		rsync -rpt --delete --exclude='.DS_Store' --exclude='.localized' "$cc_src/" "$blank_cc/"
	fi
}

sync_shared_mpv_assets() {
	local shared_mpv="$(cd "$SCRIPT_DIR/.." && pwd)/ubuntu/.config/mpv"
	local sub
	for sub in luts scripts shaders; do
		local src="$shared_mpv/$sub"
		local dst="$HOME/.config/mpv/$sub"
		[[ -d "$src" ]] || continue

		if [[ "$DIFF_ONLY" == "1" ]]; then
			diff -ru --exclude='.DS_Store' --exclude='.localized' --exclude='*.so' "$dst" "$src" || true
			continue
		fi
		if [[ "$DRY_RUN" == "1" ]]; then
			local changes
			changes="$(rsync -rptn --itemize-changes --delete --exclude='.DS_Store' --exclude='.localized' --exclude='*.so' "$src/" "$dst/" 2>/dev/null || true)"
			if [[ -n "$changes" ]]; then
				printf "  [DRY-RUN] restore shared mpv/%s/ -> ~/.config/mpv/%s/\n" "$sub" "$sub"
				printf "%s\n" "$changes" | sed 's/^/    /'
			fi
			continue
		fi

		[[ -L "$dst" ]] && rm -f "$dst"
		mkdir -p "$dst"
		local changes
		changes="$(rsync -rpt --itemize-changes --delete --exclude='.DS_Store' --exclude='.localized' --exclude='*.so' "$src/" "$dst/")"
		if [[ -n "$changes" ]]; then
			printf "  [RESTORED] shared mpv/%s/ -> ~/.config/mpv/%s/\n" "$sub" "$sub"
		fi
	done
}

for entry in "${FILE_ENTRIES[@]}"; do
	IFS='|' read -r repo_rel live_rel mode <<< "$entry"
	restore_file "$repo_rel" "$live_rel" "$mode"
done

for entry in "${DIR_ENTRIES[@]}"; do
	IFS='|' read -r repo_rel live_rel <<< "$entry"
	restore_dir "$repo_rel" "$live_rel"
done

for entry in "${TEMPLATE_ENTRIES[@]}"; do
	IFS='|' read -r repo_rel live_rel mode <<< "$entry"
	restore_template "$repo_rel" "$live_rel" "$mode"
done

sync_omniwm_blank_helpers
sync_shared_mpv_assets
