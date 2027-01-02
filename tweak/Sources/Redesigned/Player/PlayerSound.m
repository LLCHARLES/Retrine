#import "PlayerSound.h"
#import "Core/SGGlass.h"
#import "Core/SGLocalize.h"
#import "Shared/Player/SoundStyle.h"
#import "Shared/Player/SpeedPitch.h"
#import "Shared/Player/SpeedPitchEvents.h"
#import "Shared/Player/SpeedPitchSongs.h"
#import "Shared/AudioEffects/AudioEffects.h"
#import "Shared/AudioEffects/AudioEffectsApply.h"
#import "Shared/AudioEffects/AudioEffectsPresets.h"
#import "Shared/AudioEffects/SGDSPCurveView.h"

BOOL SGRPlayerSoundActive(void) {
    if (SGPlayerSpeed() != 1 || SGPlayerPitch() != 0) return YES;
    if (!SGDSPSwitch(SGKeyDSP)) return NO;
    for (NSString *key in SGDSPEffectSwitches())
        if (SGDSPSwitch(key)) return YES;
    return SGDSPNumber(SGKeyDSPPostGain) != 0;
}

static UIColor *white(CGFloat alpha) { return [UIColor colorWithWhite:1 alpha:alpha]; }

static UILabel *label(NSString *text, CGFloat size, UIFontWeight weight) {
    UILabel *item = [UILabel new];
    item.text = text;
    item.textColor = UIColor.whiteColor;
    item.font = [UIFont systemFontOfSize:size weight:weight];
    item.numberOfLines = 0;
    return item;
}

static UIStackView *column(NSArray *views, CGFloat gap) {
    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:views];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = gap;
    return stack;
}

static UIStackView *card(NSArray *views) {
    UIStackView *stack = column(views, 16);
    stack.backgroundColor = white(0.065);
    stack.layer.cornerRadius = 21;
    stack.layer.cornerCurve = kCACornerCurveContinuous;
    stack.layoutMarginsRelativeArrangement = YES;
    stack.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(16, 16, 16, 16);
    return stack;
}

static UIStackView *row(NSString *title, UILabel *detail, UIView *control) {
    UILabel *name = label(title, 15, UIFontWeightSemibold);
    detail.font = [UIFont systemFontOfSize:12];
    detail.textColor = white(0.58);
    UIStackView *words = column(detail ? @[name, detail] : @[name], 2);
    if (!control) return words;
    [control setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    UIStackView *line = [[UIStackView alloc] initWithArrangedSubviews:@[words, control]];
    line.alignment = UIStackViewAlignmentCenter;
    line.spacing = 12;
    return line;
}

static UIButton *pill(NSString *title, NSInteger tag, id target, SEL action) {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
    button.tag = tag;
    button.layer.cornerRadius = 17;
    button.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
    button.titleLabel.adjustsFontSizeToFitWidth = YES;
    button.titleLabel.minimumScaleFactor = 0.7;
    [button setTitle:title forState:UIControlStateNormal];
    [button setTitleColor:UIColor.blackColor forState:UIControlStateSelected];
    [button addTarget:target action:action forControlEvents:UIControlEventTouchUpInside];
    return button;
}

@interface SGRSoundChips : UIScrollView
@property (nonatomic, copy) NSArray<UIButton *> *buttons;
- (void)selectStyle:(SGSoundStyle)style;
@end

@implementation SGRSoundChips {
    UIButton *_selected;
    BOOL _reveal;
    CGFloat _width;
}

- (void)selectStyle:(SGSoundStyle)style {
    for (UIButton *button in _buttons) {
        button.enabled = SGPlayerSpeedAllowed();
        button.alpha = button.enabled ? 1 : 0.4;
        button.selected = button.tag == style;
        button.backgroundColor = white(button.selected ? 1 : 0.085);
        if (button.selected) _selected = button;
    }
    _reveal = style != SGSoundStyleCustom;
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = self.bounds.size.width;
    if (width <= 0 || (!_reveal && width == _width)) return;
    _width = width;
    BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    CGFloat x = 0;
    for (UIButton *button in _buttons) {
        CGFloat size = MIN(width, ceil(button.intrinsicContentSize.width) + 28);
        button.frame = CGRectMake(x, 0, size, 34);
        x += size + 8;
    }
    CGFloat length = MAX(width, x - 8);
    self.contentSize = CGSizeMake(length, 34);
    if (rtl) for (UIButton *button in _buttons) button.center = CGPointMake(length - button.center.x, button.center.y);
    CGFloat offset = _selected ? _selected.center.x - width / 2 : (rtl ? length - width : 0);
    _reveal = NO;
    self.contentOffset = CGPointMake(MIN(length - width, MAX(0, offset)), 0);
}
@end

@interface SGRPlayerSoundSheet : UIViewController
@end

@implementation SGRPlayerSoundSheet {
    UIStackView *_tabs, *_effects, *_equalizer;
    UIScrollView *_scroll;
    SGRSoundChips *_chips;
    UISwitch *_song, *_follows, *_eq;
    UISlider *_speed, *_pitch, *_reverb;
    UILabel *_songDetail, *_speedDetail, *_speedValue, *_pitchValue, *_reverbValue, *_heading;
    SGDSPCurveView *_curve;
    BOOL _editing;
}

- (UISwitch *)toggle:(NSString *)name {
    UISwitch *control = [UISwitch new];
    control.onTintColor = white(0.48);
    control.accessibilityLabel = name;
    [control addTarget:self action:@selector(edit:) forControlEvents:UIControlEventValueChanged];
    return control;
}

- (UIStackView *)sliderRow:(NSString *)name detail:(UILabel *)detail value:(UILabel *)value
                    slider:(UISlider *)slider min:(float)min max:(float)max {
    slider.minimumValue = min;
    slider.maximumValue = max;
    slider.minimumTrackTintColor = white(0.95);
    slider.maximumTrackTintColor = white(0.16);
    slider.accessibilityLabel = name;
    [slider addTarget:self action:@selector(edit:) forControlEvents:UIControlEventValueChanged];
    value.textColor = white(0.8);
    return column(@[row(name, detail, value), slider], 5);
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithRed:0.145 green:0.123 blue:0.148 alpha:1];
    NSString *title = SGL(@"player.sound.effects", @"Speed and effects");
    NSString *eq = SGL(@"settings.audioeffects.equalizer.title", @"Equalizer");
    _tabs = [[UIStackView alloc] initWithArrangedSubviews:@[pill(title, 0, self, @selector(tab:)), pill(eq, 1, self, @selector(tab:))]];
    _tabs.distribution = UIStackViewDistributionFillEqually;
    _tabs.backgroundColor = white(0.07);
    _tabs.layer.cornerRadius = 23;
    _tabs.layoutMarginsRelativeArrangement = YES;
    _tabs.layoutMargins = UIEdgeInsetsMake(6, 6, 6, 6);
    _tabs.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:_tabs];

    NSString *song = SGL(@"player.sound.song", @"Just for this song");
    _song = [self toggle:song];
    _songDetail = label(nil, 12, UIFontWeightRegular);
    _songDetail.numberOfLines = 3;
    UIStackView *keep = card(@[row(song, _songDetail, _song)]);
    _heading = label(title, 21, UIFontWeightHeavy);
    _heading.accessibilityTraits = UIAccessibilityTraitHeader;
    _chips = [SGRSoundChips new];
    _chips.showsHorizontalScrollIndicator = NO;
    _chips.buttons = @[
        pill(SGL(@"settings.player.sound.normal", @"Normal"), SGSoundStyleNormal, self, @selector(style:)),
        pill(SGL(@"player.sound.slowed", @"Slowed"), SGSoundStyleSlowed, self, @selector(style:)),
        pill(SGL(@"player.sound.slowed_reverb", @"Slowed + reverb"), SGSoundStyleSlowedReverb, self, @selector(style:)),
        pill(SGL(@"player.sound.nightcore", @"Nightcore"), SGSoundStyleNightcore, self, @selector(style:))
    ];
    for (UIButton *button in _chips.buttons) [_chips addSubview:button];
    [_chips.heightAnchor constraintEqualToConstant:34].active = YES;
    UIStackView *style = column(@[row(SGL(@"player.sound.style", @"Style"),
        label(SGL(@"player.sound.style_hint", @"The usual edits, in one tap"), 12, UIFontWeightRegular), nil), _chips], 10);
    _speed = [UISlider new];
    _pitch = [UISlider new];
    _reverb = [UISlider new];
    _speedValue = label(nil, 15, UIFontWeightMedium);
    _pitchValue = label(nil, 15, UIFontWeightMedium);
    _reverbValue = label(nil, 15, UIFontWeightMedium);
    _speedDetail = label(nil, 12, UIFontWeightRegular);
    UIStackView *speed = [self sliderRow:SGL(@"player.speed_pitch.speed", @"Speed") detail:_speedDetail
                                  value:_speedValue slider:_speed min:0.5 max:2];
    NSString *follow = SGL(@"player.sound.follow", @"Pitch follows the speed");
    _follows = [self toggle:follow];
    UIStackView *link = row(follow, label(SGL(@"player.sound.record", @"Like a record: slower is deeper, faster is higher"), 12, UIFontWeightRegular), _follows);
    UIStackView *pitch = [self sliderRow:SGL(@"player.speed_pitch.pitch", @"Pitch")
        detail:label(SGL(@"player.sound.pitch_hint", @"In half tones, the speed stays"), 12, UIFontWeightRegular)
        value:_pitchValue slider:_pitch min:-12 max:12];
    UIStackView *reverb = [self sliderRow:SGL(@"player.speed_pitch.reverb", @"Reverb")
        detail:label(SGL(@"player.sound.room", @"As if the song played in a room"), 12, UIFontWeightRegular)
        value:_reverbValue slider:_reverb min:0 max:100];
    _effects = column(@[card(@[style, speed, link, pitch]), card(@[reverb])], 14);
    _eq = [self toggle:eq];
    _curve = [[SGDSPCurveView alloc] initWithKey:SGKeyDSPEqualizerGains];
    [_curve.heightAnchor constraintEqualToConstant:[SGDSPCurveView heightForKey:SGKeyDSPEqualizerGains]].active = YES;
    _equalizer = card(@[row(eq, nil, _eq), _curve]);
    _scroll = [UIScrollView new];
    _scroll.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:_scroll];
    UIStackView *content = column(@[keep, _heading, _effects], 16);
    content.translatesAutoresizingMaskIntoConstraints = NO;
    [_scroll addSubview:content];
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    UILayoutGuide *guide = _scroll.contentLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [_tabs.topAnchor constraintEqualToAnchor:safe.topAnchor constant:24],
        [_tabs.heightAnchor constraintEqualToConstant:46],
        [_tabs.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:32],
        [_tabs.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-32],
        [_scroll.topAnchor constraintEqualToAnchor:_tabs.bottomAnchor],
        [_scroll.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [_scroll.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [_scroll.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor],
        [content.leadingAnchor constraintEqualToAnchor:guide.leadingAnchor constant:16],
        [content.trailingAnchor constraintEqualToAnchor:guide.trailingAnchor constant:-16],
        [content.topAnchor constraintEqualToAnchor:guide.topAnchor constant:16],
        [content.bottomAnchor constraintEqualToAnchor:guide.bottomAnchor constant:-16],
        [content.widthAnchor constraintEqualToAnchor:_scroll.frameLayoutGuide.widthAnchor constant:-32],
    ]];
    [self tab:(UIButton *)_tabs.arrangedSubviews.firstObject];
    for (NSString *name in @[SGSpeedPitchSongDidChange, SGSpeedPitchDidRestore, SGSpeedPitchOutputReady,
                             SGDSPTrackPresetsChangedNotification, SGAutoEqOutputsChangedNotification,
                             SGSoundControlsDidChange, SGPlayerSpeedDidChangeNotification, SGSoundEffectsDidChange])
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(soundChanged:) name:name object:nil];
}

- (void)soundChanged:(NSNotification *)note {
    // An automatic preset publishes the whole curve after the last setter.
    if (_editing || ([note.name isEqual:SGSoundEffectsDidChange] && SGDSPFollowingPreset())) return;
    [self reload];
}

- (void)tab:(UIButton *)selection {
    for (UIButton *button in _tabs.arrangedSubviews) {
        button.selected = button == selection;
        button.backgroundColor = button.selected ? UIColor.whiteColor : UIColor.clearColor;
    }
    _heading.text = selection.currentTitle;
    UIStackView *content = (id)_heading.superview;
    UIView *page = selection.tag == 1 ? _equalizer : _effects;
    if (content.arrangedSubviews.lastObject != page) {
        [content.arrangedSubviews.lastObject removeFromSuperview];
        [content addArrangedSubview:page];
    }
    _scroll.contentOffset = CGPointZero;
    [self reload];
}

- (void)style:(UIButton *)button {
    _editing = YES;
    SGApplySoundStyle(button.tag);
    _editing = NO;
    [self reload];
}

- (void)edit:(UIControl *)sender {
    _editing = YES;
    if (sender == _song) SGPlayerSongSetSoundKept(_song.on);
    if (sender == _speed) SGPlayerEditSpeed(roundf(_speed.value * 20) / 20);
    if (sender == _pitch) SGPlayerEditPitch(roundf(_pitch.value));
    if (sender == _follows) SGSetPlayerPitchFollowsSpeed(_follows.on);
    if (sender == _reverb) SGPlayerSetReverb(roundf(_reverb.value));
    if (sender == _eq) {
        SGDSPSetSwitch(SGKeyDSPEqualizer, _eq.on);
        if (_eq.on && !SGDSPSwitch(SGKeyDSP)) SGDSPSetSwitch(SGKeyDSP, YES);
    }
    _editing = NO;
    [self reload];
}

- (void)reload {
    _song.enabled = SGPlayerSongCanKeep();
    _song.on = SGPlayerSongSoundKept();
    NSString *title = SGPlayerState().track.trackTitle;
    _songDetail.text = !_song.enabled ? SGL(@"player.sound.no_song", @"Play a song to use this setting") :
        title.length ? [NSString stringWithFormat:SGL(@"player.sound.song_hint", @"Give “%@” a speed, pitch, effects and equalizer of its own"), title] : nil;
    _songDetail.hidden = !_songDetail.text.length;
    _eq.on = SGDSPSwitch(SGKeyDSP) && SGDSPSwitch(SGKeyDSPEqualizer);
    _curve.userInteractionEnabled = _eq.on;
    _curve.accessibilityElementsHidden = !_eq.on;
    _curve.alpha = _eq.on ? 1 : 0.5;
    if (_equalizer.superview) [_curve reload];
    _speed.enabled = SGPlayerSpeedAllowed();
    _speed.value = SGPlayerSpeed();
    _follows.on = SGPlayerPitchFollowsSpeed();
    _speedDetail.text = _follows.on ? SGL(@"player.sound.linked", @"The pitch goes along with it") :
        SGL(@"player.sound.fixed", @"The pitch stays the same");
    _speedValue.text = _speed.accessibilityValue = !_speed.enabled ? SGL(@"player.speed_pitch.unavailable", @"Unavailable") :
        [NSString stringWithFormat:@"%.3g×", _speed.value];
    BOOL linked = _speed.enabled && _follows.on && _speed.value != 1;
    _pitch.enabled = SGPlayerPitchAvailable() && !linked;
    _pitch.alpha = _pitch.enabled ? 1 : 0.4;
    _pitch.value = linked ? 0 : SGPlayerPitch();
    _pitchValue.text = _pitch.value == 0 ? @"0" : [NSString stringWithFormat:@"%@%.0f", _pitch.value < 0 ? @"−" : @"+", fabsf(_pitch.value)];
    _pitch.accessibilityValue = linked ? SGL(@"player.speed_pitch.follows_speed", @"Follows speed") : _pitchValue.text;
    _reverb.value = SGPlayerReverb();
    _reverbValue.text = _reverb.accessibilityValue = _reverb.value ?
        [NSString stringWithFormat:SGL(@"player.speed_pitch.reverb_value", @"%.0f%%"), _reverb.value] : SGL(@"common.off", @"Off");
    [_chips selectStyle:SGCurrentSoundStyle()];
}
@end

void SGRShowPlayerSound(UIView *source) {
    UIViewController *top = source.window.rootViewController;
    while (top.presentedViewController) top = top.presentedViewController;
    if (!top || top.isBeingDismissed || [top isKindOfClass:SGRPlayerSoundSheet.class]) return;
    SGRPlayerSoundSheet *panel = [SGRPlayerSoundSheet new];
    panel.modalPresentationStyle = UIModalPresentationPageSheet;
    SGPresentDark(panel);
    UISheetPresentationController *sheet = panel.sheetPresentationController;
    sheet.prefersGrabberVisible = YES;
    sheet.preferredCornerRadius = 26;
    sheet.detents = @[[UISheetPresentationControllerDetent customDetentWithIdentifier:@"sound" resolver:^CGFloat(id<UISheetPresentationControllerDetentResolutionContext> context) {
        return context.maximumDetentValue * 0.88;
    }], UISheetPresentationControllerDetent.largeDetent];
    [top presentViewController:panel animated:YES completion:nil];
}
