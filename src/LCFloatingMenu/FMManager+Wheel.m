// FMManager+Wheel.m — 转盘：条目生成、任务激活、转盘预览与尺寸设置。
// 纯搬家文件：方法体与 1.0.94 完全一致，实例变量和方法声明见 FMInternal.h。
#import "FMInternal.h"

@implementation FMManager (Wheel)

// Running tasks first: those are one tap away. With nothing in the background
// the wheel falls back to the launcher inventory so it is never empty.
- (NSArray *)wheelItems {
    return [self wheelItemsWithCount:(NSInteger)Clamp(FloatPref(@"wheelItemCount",6),4,8)];
}
// The count is a parameter so the settings preview can show a value the slider
// is still deciding on, before it has been written anywhere.
- (NSArray *)wheelItemsWithCount:(NSInteger)want {
    want=(NSInteger)Clamp((CGFloat)want,4,8);
    NSMutableSet<NSString*> *seen=[NSMutableSet set];
    // Apps already in a multitask window.
    NSMutableArray *live=[NSMutableArray array];
    for(NSDictionary *task in [LCOrbitMultitask runningTasks]) {
        NSString *key=task[@"path"];
        if(![key isKindOfClass:NSString.class]||!key.length) key=task[@"bundle"];
        if([key isKindOfClass:NSString.class]&&key.length) {
            if([seen containsObject:key]) continue;
            [seen addObject:key];
        }
        UIImage *icon=FMWheelIconForTask(task);
        if(!icon) icon=[UIImage systemImageNamed:@"app.fill"];
        [live addObject:@{@"icon":icon,@"title":task[@"title"]?:@"",@"payload":task}];
    }
    // Apps that are not up yet, so the ring can launch something new.
    NSMutableArray *idle=[NSMutableArray array];
    for(NSDictionary *app in [LCOrbitGuestService installedApps]) {
        if(![app[@"launchable"] boolValue]) continue;
        NSString *key=app[@"path"];
        if([key isKindOfClass:NSString.class]&&key.length) {
            if([seen containsObject:key]) continue;
            [seen addObject:key];
        }
        UIImage *icon=FMWheelIconForTask(app);
        if(!icon) icon=[UIImage systemImageNamed:@"app.fill"];
        [idle addObject:@{@"icon":icon,@"title":app[@"title"]?:@"",@"payload":app}];
    }
    // v1.3.2: 记忆补位——后台全划掉后 runningTasks 为空、live 段没人时，
    // 按 wheelRecentKeys（轮盘自己的 MRU，FMRememberWheelApp 维护）把 idle
    // 里的记忆项挪进 live 尾部：真在跑的任务依然优先，跑的不足额时记忆
    // 顶上，弧上顺序恢复成划掉前的打开顺序（MRU 顺序即打开顺序）。
    // 注意条目结构：live/idle 里装的是 @{icon,title,payload}，键在 payload 里。
    if((NSInteger)live.count<want) {
        id stored=[HostDefaults() objectForKey:Pref(@"wheelRecentKeys")];
        NSArray *memory=[stored isKindOfClass:NSArray.class]?stored:@[];
        if(memory.count) {
            // 先算 idle 的记忆表（key → 条目），一次遍历避免 O(记忆×idle) 双重循环。
            NSMutableDictionary<NSString *,NSDictionary *> *idleByKey=[NSMutableDictionary dictionary];
            for(NSDictionary *item in idle) {
                NSDictionary *app=item[@"payload"];
                if(![app isKindOfClass:NSDictionary.class]) continue;
                NSString *k=FMAppKey(app);
                if([k isKindOfClass:NSString.class]&&k.length) idleByKey[k]=item;
            }
            for(NSString *key in memory) {
                if((NSInteger)live.count>=want) break;
                if(![key isKindOfClass:NSString.class]||!key.length) continue;
                NSDictionary *item=idleByKey[key];
                if(item) {
                    [idleByKey removeObjectForKey:key];
                    [live addObject:item];
                }
            }
        }
    }
    // Running apps hold the middle of the arc and the idle ones take both ends,
    // so the ring reads at a glance as "these are up, everything else is spare".
    NSInteger liveUsed=MIN((NSInteger)live.count,want);
    NSInteger total=MIN(want,liveUsed+(NSInteger)idle.count);
    NSInteger prefix=(total-liveUsed)/2;
    NSMutableArray *items=[NSMutableArray array];
    NSInteger idleCursor=0;
    for(NSInteger i=0;i<prefix&&idleCursor<(NSInteger)idle.count;i++)
        [items addObject:idle[idleCursor++]];
    for(NSInteger i=0;i<liveUsed;i++) [items addObject:live[i]];
    while((NSInteger)items.count<total&&idleCursor<(NSInteger)idle.count)
        [items addObject:idle[idleCursor++]];
    // No desktop glyph in the ring: the pull past the outer line is the only
    // way to go home now.
    return items;
}
- (void)activateWheelTask:(NSDictionary *)task {
    if(![task isKindOfClass:NSDictionary.class]) return;
    if([task[@"payload"] isKindOfClass:NSString.class] &&
       [task[@"payload"] isEqualToString:FMWheelHomePayload]) {
        FMHaptic(UIImpactFeedbackStyleRigid,.5);
        FMLog(@"edge-swipe",@"wheel-home-icon");
        [self goHomeSwipe];
        return;
    }
    FMHaptic(UIImpactFeedbackStyleRigid,.5);
    // v1.3.2: 轮盘自己的 MRU——后台全划掉后轮盘还能按打开顺序排位。
    FMRememberWheelApp(task);
    // Inside the host a running task is switched to; a Guest can only ask LC
    // to launch the app again, and a plain inventory entry is launched the same
    // way.
    if(task[@"token"] && FMHostUI()) {
        NSError *error=nil;
        if(![LCOrbitMultitask activateTask:task error:&error]) {
            FMLog(@"wheel",[NSString stringWithFormat:@"activate-failed %@",error.localizedDescription?:@""]);
            NSString *path=task[@"path"];
            if([path isKindOfClass:NSString.class]&&path.length) [self launchPath:path uuid:task[@"uuid"]];
        }
        return;
    }
    NSString *path=task[@"path"];
    if([path isKindOfClass:NSString.class]&&path.length)
        [self launchPath:path uuid:task[@"uuid"]];
}
- (void)goHomeSwipe {
    // A gesture must land at once: no confirmation sheet, unlike the explicit
    // "back to LiveContainer" row.
    SetPref(@"lastActiveAppKey",@"ui");
    sHasAttemptedAutoLaunch=YES;
    if([LCOrbitMultitask isEnabled]) {
        [LCOrbitMultitask showHome];self.isOpen=NO;[self draw];return;
    }
    if(FMHostUI()) { self.isOpen=NO;[self draw];return; }
    [self launchPath:@"ui" uuid:nil];
}
// The wheel sliders are continuous and drive the real wheel on the page (see
// showWheelPreview), so a row itself only needs a number and a hint.
- (void)settingWheelLiveSlider:(UIStackView *)s title:(NSString *)title key:(NSString *)key
                           min:(CGFloat)min max:(CGFloat)max def:(CGFloat)def tag:(NSInteger)tag
                        format:(NSString *(^)(CGFloat))format hint:(NSString *)hintText {
    UIView *row=[UIView new];
    row.translatesAutoresizingMaskIntoConstraints=NO;
    [row.heightAnchor constraintEqualToConstant:98].active=YES;
    UILabel *caption=[self label:title size:14 weight:UIFontWeightMedium];
    caption.translatesAutoresizingMaskIntoConstraints=NO;
    [row addSubview:caption];
    UILabel *value=[self label:@"" size:12 weight:UIFontWeightMedium];
    value.tag=1200+tag;
    value.text=format(Clamp(FloatPref(key,def),min,max));
    value.textAlignment=NSTextAlignmentRight;
    value.textColor=FMThemeColor(FMColorSecondary);
    value.translatesAutoresizingMaskIntoConstraints=NO;
    [value setContentHuggingPriority:1000 forAxis:UILayoutConstraintAxisHorizontal];
    [row addSubview:value];
    UISlider *slider=[UISlider new];
    slider.minimumValue=min;
    slider.maximumValue=max;
    slider.value=Clamp(FloatPref(key,def),min,max);
    slider.tag=tag;
    slider.accessibilityLabel=title;
    // Every step is shown live; the write still waits for release.
    slider.continuous=YES;
    slider.tintColor=FMAccent();
    [slider addTarget:self action:@selector(valueSliderChanged:) forControlEvents:UIControlEventValueChanged];
    [self attachWheelPreviewToSlider:slider];
    slider.translatesAutoresizingMaskIntoConstraints=NO;
    [row addSubview:slider];
    UILabel *hint=[self label:hintText size:11 weight:UIFontWeightRegular];
    hint.textColor=FMThemeColor(FMColorSecondary);
    hint.numberOfLines=0;
    hint.translatesAutoresizingMaskIntoConstraints=NO;
    [row addSubview:hint];
    [NSLayoutConstraint activateConstraints:@[
        [caption.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:16],
        [caption.topAnchor constraintEqualToAnchor:row.topAnchor constant:10],
        [value.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-16],
        [value.firstBaselineAnchor constraintEqualToAnchor:caption.firstBaselineAnchor],
        [value.leadingAnchor constraintGreaterThanOrEqualToAnchor:caption.trailingAnchor constant:8],
        [slider.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:16],
        [slider.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-16],
        [slider.topAnchor constraintEqualToAnchor:caption.bottomAnchor constant:6],
        [hint.topAnchor constraintEqualToAnchor:slider.bottomAnchor constant:2],
        [hint.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:16],
        [hint.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-16]
    ]];
    UIView *card=FMCreateGroupedCard(@[row],16);
    if(card) [s addArrangedSubview:card];
}
// v1.3: the wheel's shape in three decoupled dimensions — each slider owns
// exactly one thing on screen (see LCOrbitWheel.h): reach how far the middle
// icon sits from the bead, span how wide the ends open, bulge how much the
// middle stands off the chord. The defaults are the built-in arc of every
// version so far.
- (void)settingReachRow:(UIStackView *)s {
    NSDictionary *shape=[self wheelShapeValues];
    [self settingWheelLiveSlider:s title:@"伸展距离" key:@"wheelReach" min:60 max:260
                              def:[shape[@"reach"] doubleValue] tag:40
                         format:^NSString *(CGFloat v){return [NSString stringWithFormat:@"%.0f 点",v];}
                           hint:@"按住拖动，转盘实时伸远收近；张开的宽度和弧的鼓度不变"];
}
- (void)settingSpanRow:(UIStackView *)s {
    NSDictionary *shape=[self wheelShapeValues];
    [self settingWheelLiveSlider:s title:@"张开宽度" key:@"wheelSpan" min:80 max:520
                              def:[shape[@"span"] doubleValue] tag:41
                         format:^NSString *(CGFloat v){return [NSString stringWithFormat:@"%.0f 点",v];}
                           hint:@"按住拖动，两边图标实时上下张开收拢；伸出的距离和鼓度不变"];
}
- (void)settingBulgeRow:(UIStackView *)s {
    NSDictionary *shape=[self wheelShapeValues];
    [self settingWheelLiveSlider:s title:@"弧的鼓度" key:@"wheelBulge" min:6 max:220
                              def:[shape[@"bulge"] doubleValue] tag:42
                         format:^NSString *(CGFloat v){return [self wheelBulgeText:v];}
                           hint:@"按住拖动，弧中间实时鼓起压平；到伸展距离就是半圆（最胖）"];
}
// The bulge label: the sagitta in points, and the ceiling — a bulge past the
// reach would curl the ends behind the bead, so the arc stops at the
// semicircle and the label says so.
- (NSString *)wheelBulgeText:(CGFloat)value {
    NSDictionary *shape=[self wheelShapeValues];
    CGFloat reach=[shape[@"reach"] doubleValue];
    if(value >= reach) return [NSString stringWithFormat:@"%.0f 点（半圆最胖）",reach];
    return [NSString stringWithFormat:@"%.0f 点",value];
}
// v1.3: the shape prefs, with the 1.1.7 handover — an old config only has
// wheelRadius, so the three values that draw the identical built-in arc
// (the 76° circle at that radius) stand in until the sliders are touched.
// Nothing is written back; the first slider release saves the new keys.
- (NSDictionary *)wheelShapeValues {
    id saved=[HostDefaults() objectForKey:Pref(@"wheelReach")];
    if([saved isKindOfClass:NSNumber.class])
        return @{@"reach":@(Clamp(FloatPref(@"wheelReach",118),60,260)),
                 @"span":@(Clamp(FloatPref(@"wheelSpan",229),80,520)),
                 @"bulge":@(Clamp(FloatPref(@"wheelBulge",90),6,220))};
    CGFloat radius=Clamp(FloatPref(@"wheelRadius",118),90,170);
    // The built-in arc: half angle 1.33 rad (≈76°), a plain circle — span and
    // bulge follow from the old radius.
    return @{@"reach":@(radius),
             @"span":@(2*radius*sin(1.33)),
             @"bulge":@(radius*(1-cos(1.33)))};
}
- (void)settingArcGapRow:(UIStackView *)s {
    [self settingWheelLiveSlider:s title:@"黄弧距离" key:@"wheelArcGap" min:20 max:110 def:48 tag:43
                         format:^NSString *(CGFloat v){return [NSString stringWithFormat:@"离圈 %.0f 点",v];}
                           hint:@"按住拖动，屏幕上的黄弧会跟着内外移动；数值越小越贴近图标"];
}
// Left stop = follow the ring; anything else is a fixed size in points. The
// wheel cuts a size the arc cannot hold, so the label says when that happened.
- (void)settingIconSizeRow:(UIStackView *)s {
    [self settingWheelLiveSlider:s title:@"图标大小" key:@"wheelIconSize" min:0 max:64 def:0 tag:44
                         format:^NSString *(CGFloat v){return [self wheelIconSizeText:v];}
                           hint:@"最左边是跟随转盘；往右是固定点数，圆弧不变、只有图标变。放不下时自动停在最大值"];
}
- (NSString *)wheelIconSizeText:(CGFloat)value {
    if(value<=0) return @"跟随转盘";
    LCOrbitWheel *wheel=[LCOrbitWheel sharedWheel];
    if(wheel.isActive && wheel.previewMode && wheel.iconSizeCapped)
        return [NSString stringWithFormat:@"%.0f 点（已到上限）",value];
    return [NSString stringWithFormat:@"%.0f 点",value];
}
// The real wheel drawn over the settings page, around the spot the bead is
// parked on, with the user's own app icons: the slider then shows the gesture
// itself rather than a diagram of it. The overlay ignores touches, so the
// slider underneath keeps working. It goes away by itself shortly after the
// thumb lifts.
- (void)attachWheelPreviewToSlider:(UISlider *)slider {
    [slider addTarget:self action:@selector(wheelPreviewBegan:) forControlEvents:UIControlEventTouchDown];
    [slider addTarget:self action:@selector(wheelPreviewEnded:)
     forControlEvents:UIControlEventTouchUpInside|UIControlEventTouchUpOutside|UIControlEventTouchCancel];
}
- (void)wheelPreviewBegan:(UISlider *)slider {
    _wheelPreviewGeneration++;
    _wheelPreviewTouches++;
    [self showWheelPreview];
}
- (void)wheelPreviewEnded:(UISlider *)slider {
    if(_wheelPreviewTouches>0) _wheelPreviewTouches--;
    // The value only counts once it has landed. A cancelled touch keeps what
    // the slider shows, because the thumb has already moved there.
    NSString *key=[self valueSliderKeyForTag:slider.tag];
    if(key) {
        CGFloat value=round(slider.value);
        SetPref(key,@(value));
        FMLog(@"gesture-setting",[NSString stringWithFormat:@"%@=%.1f",key,value]);
    }
    if(_wheelPreviewTouches>0) return;
    NSUInteger generation=_wheelPreviewGeneration;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(1.5*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        if(generation!=_wheelPreviewGeneration || _wheelPreviewTouches>0) return;
        [self hideWheelPreview];
    });
}
- (void)showWheelPreview {
    if(_wheelActive) return;
    UIWindow *host=self.settingsWindow?:self.settingsScreen.window;
    if(!host || host.bounds.size.width<=0) return;
    NSArray *items=[self wheelItems];
    if(items.count==0) return;
    LCOrbitWheel *wheel=[LCOrbitWheel sharedWheel];
    wheel.previewMode=YES;
    [self applyWheelSettingsTo:wheel];
    [wheel beginInView:host
                center:[self wheelPreviewCenterInHost:host]
                 items:items];
}
// The wheel settings beginInView does not take as parameters.
- (void)applyWheelSettingsTo:(LCOrbitWheel *)wheel {
    wheel.homeGap=Clamp(FloatPref(@"wheelArcGap",48),20,110);
    wheel.iconSizeOverride=Clamp(FloatPref(@"wheelIconSize",0),0,64);
    // v1.3: the shape in three decoupled dimensions; wheelShapeValues carries
    // the 1.1.7 wheelRadius handover.
    NSDictionary *shape=[self wheelShapeValues];
    [wheel setShapeReach:[shape[@"reach"] doubleValue]
                    span:[shape[@"span"] doubleValue]
                   bulge:[shape[@"bulge"] doubleValue]];
}
- (void)updateWheelPreviewForSlider:(UISlider *)slider value:(CGFloat)value {
    LCOrbitWheel *wheel=[LCOrbitWheel sharedWheel];
    if(!wheel.isActive || !wheel.previewMode) [self showWheelPreview];
    if(!wheel.isActive || !wheel.previewMode) return;
    // v1.3: the three shape sliders re-lay the running wheel out in place —
    // the dragged one changes, the other two hold their stored values.
    if(slider.tag==40 || slider.tag==41 || slider.tag==42) {
        NSDictionary *shape=[self wheelShapeValues];
        CGFloat reach=[shape[@"reach"] doubleValue];
        CGFloat span=[shape[@"span"] doubleValue];
        CGFloat bulge=[shape[@"bulge"] doubleValue];
        if(slider.tag==40) reach=value;
        else if(slider.tag==41) span=value;
        else bulge=value;
        [wheel setShapeLiveReach:reach span:span bulge:bulge];
        return;
    }
    if(slider.tag==43) {
        [wheel setHomeGapLive:Clamp(value,20,110)];
        return;
    }
    if(slider.tag==44) {
        [wheel setIconSizeLive:Clamp(value,0,64)];
        return;
    }
    // A different app count changes which icons sit on the ring, so the wheel
    // is built again; preview mode has no pop-in, so nothing flickers.
    UIWindow *host=self.settingsWindow?:self.settingsScreen.window;
    if(!host) return;
    NSArray *items=[self wheelItemsWithCount:(NSInteger)value];
    if(items.count==0) return;
    [self applyWheelSettingsTo:wheel];
    [wheel beginInView:host
                center:[self wheelPreviewCenterInHost:host]
                 items:items];
}
- (CGPoint)wheelPreviewCenterInHost:(UIView *)host {
    CGSize size=host.bounds.size;
    CGPoint fallback=CGPointMake(size.width-28,size.height*.45);
    UIView *orb=self.orb;
    if(!orb || !orb.superview) return fallback;
    CGPoint center=[orb.superview convertPoint:orb.center toView:host];
    // The bead may sit on another display or mid-screen after a drag; the
    // preview still has to land on this screen.
    if(center.x<40 || center.x>size.width-40 || center.y<40 || center.y>size.height-40) return fallback;
    return center;
}
- (void)hideWheelPreview {
    _wheelPreviewGeneration++;
    _wheelPreviewTouches=0;
    LCOrbitWheel *wheel=[LCOrbitWheel sharedWheel];
    if(wheel.isActive && wheel.previewMode) [wheel cancel];
}

// ---------------------------------------------------------------------------
// v1.3: the wheel's life cycle, shared by whoever drives it. The bead no
// longer opens the wheel — the edge handle does (FMManager+EdgeHandle.m) —
// but the items, the settings application and the release handling are the
// same for any driver.

// Builds the wheel around an anchor (the edge handle's centre). NO when there
// is nothing to show (empty inventory); the caller then just does nothing.
- (BOOL)beginWheelAtAnchor:(CGPoint)anchor {
    if(_wheelActive) return YES;
    NSArray *items=[self wheelItems];
    if(items.count==0) return NO;
    _wheelItems=items;
    _wheelActive=YES;
    LCOrbitWheel *wheel=[LCOrbitWheel sharedWheel];
    wheel.previewMode=NO;
    [self applyWheelSettingsTo:wheel];
    [wheel beginInView:self.overlayView
                center:anchor
                 items:items];
    return YES;
}
- (void)updateWheelPoint:(CGPoint)point {
    [[LCOrbitWheel sharedWheel] updatePoint:point];
}
// Reads what the finger landed on, tears the wheel down, then acts: past the
// yellow strip = desktop, on an icon = that task, inside the dead zone = nothing.
- (void)endWheelAndActivate {
    if(!_wheelActive) return;
    _wheelActive=NO;
    LCOrbitWheel *wheel=[LCOrbitWheel sharedWheel];
    NSInteger tier=wheel.tier;
    NSInteger index=wheel.hoverIndex;
    [wheel cancel];
    NSArray *items=_wheelItems;
    _wheelItems=nil;
    if(tier>=1) {
        FMLog(@"edge-wheel",@"wheel-home");
        [self goHomeSwipe];
    } else if(index>=0 && index<(NSInteger)items.count) {
        [self activateWheelTask:items[(NSUInteger)index][@"payload"]];
    }
}
- (void)cancelWheel {
    if(_wheelActive) {
        [[LCOrbitWheel sharedWheel] cancel];
        _wheelActive=NO;
        _wheelItems=nil;
    }
}

@end

