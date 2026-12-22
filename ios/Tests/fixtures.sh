#!/usr/bin/env bash
set -euo pipefail
out="$1/live/1234567890abcdef"
mkdir -p "$out"
ffmpeg -loglevel error -f lavfi -i testsrc2=size=640x360:rate=10 -frames:v 1 -c:v libx264 -preset ultrafast -tune zerolatency -f h264 "$1/test.h264"
ffmpeg -loglevel error -f lavfi -i testsrc2=size=640x360:rate=24 -t 18 -c:v libx264 -preset veryfast -pix_fmt yuv420p -g 48 -an -hls_list_size 0 -hls_time 2 -hls_segment_filename "$out/seg%09d.ts" -f hls "$out/live.m3u8"
