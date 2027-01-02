#pragma mark - the player

- (NSArray<SPTPlayerTrack *> *)carry {
    return _historyTracker.carry;
}

- (void)djQueueChanged {
    if ([self queueIsVisible] && djOwnsQueue(SGPlayerState())) [self takeState:SGPlayerState()];
}

- (void)showPlayerState:(SPTPlayerState *)state key:(NSArray *)key {
    BOOL keepHistory = _musicStyle && key && [SGQueueHistoryTrackKey(_current) isEqualToString:SGQueueHistoryTrackKey(state.track)];
    if (!keepHistory) _optimisticMove = NO;
    NSArray *past = keepHistory ? _historyTracker.rawPast : SGQueueHistoryStatePast(state);
    BOOL dj = djOwnsQueue(state);
    SGDJPlayableSnapshot *snapshot = dj ? SGDJQueuePlayableSnapshot() : nil;
    BOOL preview = !dj && (_optimisticMove || _pendingMove);
    NSArray *next = dj ? snapshot.tracks : (preview ? _tracks : SGPlayerUpcomingTracks(state, kMaxRows));
    NSArray *playlist = _playlistTracks;
    if (!preview) {
        NSArray *future = dj ? snapshot.tracks : ([state respondsToSelector:@selector(future)] ? state.future : nil);
        playlist = playlistFromQueue(future);
    }
    [self showTracks:next past:past current:state.track dj:snapshot playlist:playlist];
}

- (void)takeState:(SPTPlayerState *)state {
    BOOL dj = djOwnsQueue(state);
    if (state != SGPlayerState() || _reordering) return;
    id source = SGPublishedPlayer();
    if (dj != _djOwned || _reportPlayer != source) {
        [self resetSwipe];
        _lastQueueWritable = NO;
        _pendingMove = nil;
        _reportPlayer = source;
        _djOwned = dj;
        ++_fetchGeneration;
        _fetching = _optimisticMove = NO;
        _reportedKey = _completedKey = nil;
        _snapshot = nil;
        [self releaseSubmission];
    }
    if (_musicStyle) {
        [_historyTracker notePast:_historyTracker.carrying ? SGQueueHistoryStatePast(state) : nil
                          current:state.track
                    authoritative:YES];
    }
    if (![self queueIsVisible]) {
        [self suspendQueue];
        return;
    }
    NSArray *key = reportKey(state);
    if (_pendingMove && (![_reportedKey[0][0] isEqual:key[0][0]] || ![_reportedKey[1] isEqual:key[1]] ||
                         ![_reportedKey[2] isEqual:key[2]])) _pendingMove = nil;
    BOOL sameReport = [_reportedKey isEqual:key];
    BOOL needsSync = _needsSync;
    _needsSync = NO;
    if (sameReport) {
        if (needsSync) {
            [self showPlayerState:state key:key];
            if (!_fetching && ![_completedKey isEqual:key]) [self refreshQueue];
        } else {
            if (SGAlbumCoverHasStills() || _hasAlbumFrames) [self reconcileArtwork:state repaint:YES];
            [self updateHistoryVisibility];
        }
        return;
    }
    if (_pendingMove && _snapshot) {
        // Keep UIKit's drop in view until the new revision provides a write base.
        NSArray *preview = _pendingMove(_snapshot);
        if (preview) {
            _tracks = SGQueueHistoryFilterTracks(preview, kMaxRows, NO);
            _playlistTracks = playlistTracks(SGQueueEntries(preview));
        }
    }
    _reportedKey = key;
    _snapshot = nil;
    _completedKey = nil;
    [self showPlayerState:state key:key];
    if (key && !_fetching) [self refreshQueue];
}

- (void)updateHistoryVisibility {
    if (!_heldShow && _showsHistory != SGFlag(SGRKeyPlayerQueueHistory, YES))
        [self showTracks:_tracks past:_historyTracker.rawPast current:_current dj:_displayedDJ playlist:_playlistTracks];
}
