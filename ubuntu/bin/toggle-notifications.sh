#!/bin/bash -ue
dunstctl set-paused toggle
pkill -RTMIN+22 waybar 2>/dev/null || true
