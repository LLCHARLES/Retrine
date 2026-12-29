#import "PlayerState.h"

static inline BOOL SGSpotifyActive(SPTPlayerState *state) {
    return !state.isPaused && (state.isPlaying || state.isLoading);
}

static inline id<SPTPlayer> SGSpotifyPlayer(void) {
    id<SPTPlayer> source = SGPublishedPlayer();
    return [source respondsToSelector:@selector(pause:)] ? source : SGPlayerInstance();
}

// The player can already be resuming before its report arrives on main.
static inline BOOL SGSpotifyBusy(void) {
    id<SPTPlayer> player = SGSpotifyPlayer();
    return SGSpotifyActive(SGPlayerState()) || ([player respondsToSelector:@selector(state)] && SGSpotifyActive(player.state));
}
