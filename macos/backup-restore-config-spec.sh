#!/usr/bin/env bash
# Declarative sync spec for dotfiles/macos/{backup.sh,restore.sh}.
#
# Entry format (pipe-delimited so paths with spaces work safely):
#   FILE_ENTRIES:     "repo_rel|live_rel|mode"
#   DIR_ENTRIES:      "repo_rel|live_rel"
#   TEMPLATE_ENTRIES: "repo_rel|live_rel|mode"  ($HOME <-> /Users/andy)

FILE_ENTRIES=(
	# Shell & terminal
	".bash_aliases|.bash_aliases|644"
	".tmux.conf|.tmux.conf|644"
	".vimrc|.vimrc|644"
	".zshrc|.zshrc|644"
	".oh-my-zsh/themes/andy.zsh-theme|.oh-my-zsh/themes/andy.zsh-theme|644"
	".config/ghostty/config.ghostty|Library/Application Support/com.mitchellh.ghostty/config.ghostty|644"

	# Input & media
	".config/karabiner/karabiner.json|.config/karabiner/karabiner.json|600"
	".config/mpv/mpv.conf|.config/mpv/mpv.conf|644"
	".config/mpv/input.conf|.config/mpv/input.conf|644"
	".config/sioyek/prefs_user.config|.config/sioyek/prefs_user.config|644"
	".config/sioyek/keys_user.config|.config/sioyek/keys_user.config|644"

	# OmniWM core & shell profiles (forked widgets tracked explicitly so stock files/.orig stay untouched)
	".config/omniwm/init.luau|.config/omniwm/init.luau|644"
	".config/omniwm/settings.luau|.config/omniwm/settings.luau|644"
	".config/omniwm/shell/default/shell.luau|.config/omniwm/shell/default/shell.luau|644"
	".config/omniwm/shell/blank/shell.luau|.config/omniwm/shell/blank/shell.luau|644"
	".config/omniwm/shell/widgets/active-window/init.luau|.config/omniwm/shell/default/widgets/active-window/init.luau|644"
	".config/omniwm/shell/widgets/active-window/settings.luau|.config/omniwm/shell/default/widgets/active-window/settings.luau|644"
	".config/omniwm/shell/widgets/battery-details/init.luau|.config/omniwm/shell/default/widgets/battery-details/init.luau|644"
	".config/omniwm/shell/widgets/clock/init.luau|.config/omniwm/shell/default/widgets/clock/init.luau|644"
	".config/omniwm/shell/widgets/clock/settings.luau|.config/omniwm/shell/default/widgets/clock/settings.luau|644"
	".config/omniwm/shell/widgets/control-center/init.luau|.config/omniwm/shell/default/widgets/control-center/init.luau|644"
	".config/omniwm/shell/widgets/media/init.luau|.config/omniwm/shell/default/widgets/media/init.luau|644"
	".config/omniwm/shell/widgets/volume/init.luau|.config/omniwm/shell/default/widgets/volume/init.luau|644"
	".config/omniwm/shell/widgets/workspaces/init.luau|.config/omniwm/shell/default/widgets/workspaces/init.luau|644"
	".config/omniwm/shell/widgets/workspaces/settings.luau|.config/omniwm/shell/default/widgets/workspaces/settings.luau|644"

	# Yazi configs (third-party plugins managed by `ya pkg` via package.toml)
	".config/yazi/init.lua|.config/yazi/init.lua|644"
	".config/yazi/keymap.toml|.config/yazi/keymap.toml|644"
	".config/yazi/package.toml|.config/yazi/package.toml|644"
	".config/yazi/theme.toml|.config/yazi/theme.toml|644"
	".config/yazi/yazi.toml|.config/yazi/yazi.toml|644"

	# CLI scripts in ~/.local/bin (Swift *.swift sources are compiled by provision.sh)
	".local/bin/backup-dotfiles|.local/bin/backup-dotfiles|755"
	".local/bin/restore-dotfiles|.local/bin/restore-dotfiles|755"
	".local/bin/mpv-ilog|.local/bin/mpv-ilog|755"
	".local/bin/mpv-slog3|.local/bin/mpv-slog3|755"
	".local/bin/omniwm-mode|.local/bin/omniwm-mode|755"
	".local/bin/vim-tmux-i3-integration|.local/bin/vim-tmux-i3-integration|755"
)

DIR_ENTRIES=(
	".config/vivaldi-windowed-fs|.config/vivaldi-windowed-fs"
	".config/yazi/plugins/hide-ds-store.yazi|.config/yazi/plugins/hide-ds-store.yazi"
	".config/yazi/plugins/ranger-toggles.yazi|.config/yazi/plugins/ranger-toggles.yazi"
	".config/yazi/plugins/raw-preview.yazi|.config/yazi/plugins/raw-preview.yazi"
	".config/yazi/plugins/video-spot.yazi|.config/yazi/plugins/video-spot.yazi"
)

TEMPLATE_ENTRIES=(
	"Library/LaunchAgents/com.andy.omniwm-autostart.plist|Library/LaunchAgents/com.andy.omniwm-autostart.plist|644"
)
