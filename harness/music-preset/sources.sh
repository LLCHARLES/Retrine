#!/bin/sh
set -eu
SRC=$1
sed '/^NSString \*SGRLyricsLookSummary/,$d' "$SRC/Redesigned/Lyrics/LyricsLook.m"
sed -n -e '/^NSNotificationName const SGRLyricsStyleDidChangeNotification/p' -e '/^NSArray<NSString \*> \*SGRLyricsStyleIDs/,/^NSString \*SGRLyricsStyleName/{ /^NSString \*SGRLyricsStyleName/!p; }' "$SRC/Redesigned/Lyrics/LyricsStyle.m"
sed -n '/^NSString \*const SGRKeyPlayerMusicClose =/p' "$SRC/Redesigned/Player/PlayerMorph.x"
sed -n '/^NSString \*const SGRKeyPlayerShrinkOnPause =/p' "$SRC/Redesigned/Player/PlayerArtwork.x"
