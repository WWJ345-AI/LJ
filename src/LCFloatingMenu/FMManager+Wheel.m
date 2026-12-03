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
// 1.1.8: the ring and the second ring draw from one candidate pool, so the
// two lanes can never show the same app. live = running tasks in multitask
// order (flagged, so the wheel can dot them); idle = launchable apps, in the
// recency order from idleAppsInRecencyOrder below.
- (NSDictionary *)wheelCandidates {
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
        [live addObject:@{@"icon":icon,@"title":task[@"title"]?:@"",@"payload":task,@"live":@YES}];
    }
    // Apps that are not up yet, so the ring can launch something new.
    NSMutableArray *idle=[NSMutableArray array];
    for(NSDictionary *app in [self idleAppsInRecencyOrder]) {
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
    return @{@"live":live,@"idle":idle};
}

// 1.1.8: the fallback queue for empty ring slots follows the module's own
// "recently opened" list (recentOpenedAppKeys) instead of the raw install
// scan. The apps from the last session then stay on the wheel across a
// restart, and a just-closed app lingers instead of vanishing; entries that
// are not in the list (fresh installs) keep the install order behind them.
- (NSArray *)idleAppsInRecencyOrder {
    NSMutableArray *apps=[NSMutableArray array];
    for(NSDictionary *app in [LCOrbitGuestService installedApps])
        if([app[@"launchable"] boolValue]) [apps addObject:app];
    if(apps.count<2) return apps;
    id preference=[HostDefaults() objectForKey:Pref(@"recentOpenedAppKeys")];
    NSArray *recent=[preference isKindOfClass:NSArray.class]?preference:@[];
    if(recent.count==0) return apps;
    NSMutableDictionary<NSString *,NSNumber *> *recentRank=[NSMutableDictionary dictionaryWithCapacity:recent.count];
    for(NSUInteger i=0;i<recent.count;i++) {
        NSString *key=recent[i];
        if([key isKindOfClass:NSString.class]&&key.length&&!recentRank[key]) recentRank[key]=@(i);
    }
    if(recentRank.count==0) return apps;
    // The comparator is not guaranteed stable, so the install order is kept
    // explicitly: apps with the same recency rank stay where the scan put them.
    NSMutableDictionary<NSValue *,NSNumber *> *installRank=[NSMutableDictionary dictionaryWithCapacity:apps.count];
    for(NSUInteger i=0;i<apps.count;i++)
        installRank[[NSValue valueWithPointer:(__bridge const void *)apps[i]]]=@(i);
    NSMutableArray *sorted=[apps mutableCopy];
    [sorted sortUsingComparator:^NSComparisonResult(NSDictionary *a,NSDictionary *b) {
        NSNumber *ra=recentRank[FMAppKey(a)]?:nil, *rb=recentRank[FMAppKey(b)]?:nil;
        NSUInteger indexA=ra?ra.unsignedIntegerValue:NSNotFound;
        NSUInteger indexB=rb?rb.unsignedIntegerValue:NSNotFound;
        if(indexA!=indexB) return indexA<indexB?NSOrderedAscending:NSOrderedDescending;
        NSNumber *ma=installRank[[NSValue valueWithPointer:(__bridge const void *)a]];
        NSNumber *mb=installRank[[NSValue valueWithPointer:(__bridge const void *)b]];
        NSUInteger manualA=ma?ma.unsignedIntegerValue:NSNotFound;
        NSUInteger manualB=mb?mb.unsignedIntegerValue:NSNotFound;
        return manualA<manualB?NSOrderedAscending:manualA>manualB?NSOrderedDescending:NSOrderedSame;
    }];
    return sorted;
}

// Running apps hold the middle of the arc and the idle ones take both ends,
// so the ring reads at a glance as "these are up, everything else is spare".
// Both rings assemble their share with this one shape.
- (NSArray *)arrangeLive:(NSArray *)live idle:(NSArray *)idle liveUsed:(NSInteger)liveUsed total:(NSInteger)total {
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

- (NSArray *)wheelItemsWithCount:(NSInteger)want {
    want=(NSInteger)Clamp((CGFloat)want,4,8);
    NSDictionary *pool=[self wheelCandidates];
    // Hand the scan over to the second ring, which is asked next.
    _wheelCandidatePool=pool;
    NSArray *live=pool[@"live"], *idle=pool[@"idle"];
    NSInteger liveCount=(NSInteger)live.count, idleCount=(NSInteger)idle.count;
    // 1.1.10: remembered for the settings label, which shows the split the
    // wheel would build now without scanning again.
    _wheelPoolTotal=liveCount+idleCount;
    // 1.1.9: with the second ring on, the first ring no longer takes its whole
    // quota and leaves the outer one nearly empty — both fill together. With
    // the switch off the quota is the slider, exactly as in 1.1.7.
    BOOL secondRing=BoolPref(@"wheelSecondRing",NO);
    NSInteger inner=secondRing
        ? [LCOrbitWheel balancedInnerCountForTotal:liveCount+idleCount max:want] : want;
    NSInteger liveUsed=MIN(liveCount,inner);
    NSInteger total=MIN(inner,liveUsed+idleCount);
    NSArray *items=[self arrangeLive:live idle:idle liveUsed:liveUsed total:total];
    NSInteger leftovers=liveCount+idleCount-(NSInteger)items.count;
    NSInteger outer=secondRing
        ? MIN(leftovers,[LCOrbitWheel outerCountForInnerCount:(NSInteger)items.count]) : 0;
    FMLog(@"wheel",[NSString stringWithFormat:@"wheel-pool live=%ld idle=%ld inner=%ld outer=%ld",
        (long)liveCount,(long)idleCount,(long)items.count,(long)outer]);
    return items;
}

// 1.1.8: what the inner ring did not take, same priority — leftover running
// apps first (centred on the outer arc), then the recency/idle queue. The
// wheel lays out only what the bigger circle fits, so a few extras are fine.
// It reuses the pool the inner ring just scanned; called on its own it scans.
- (NSArray *)wheelOuterPoolWithInnerCount:(NSInteger)want {
    want=(NSInteger)Clamp((CGFloat)want,4,8);
    NSDictionary *pool=_wheelCandidatePool?:[self wheelCandidates];
    _wheelCandidatePool=nil;
    NSArray *live=pool[@"live"], *idle=pool[@"idle"];
    NSInteger liveUsed=MIN((NSInteger)live.count,want);
    NSInteger innerIdle=MIN((NSInteger)idle.count,want-liveUsed);
    NSArray *restLive=liveUsed<(NSInteger)live.count
        ? [live subarrayWithRange:NSMakeRange((NSUInteger)liveUsed,(NSUInteger)(live.count-liveUsed))] : @[];
    NSArray *restIdle=innerIdle<(NSInteger)idle.count
        ? [idle subarrayWithRange:NSMakeRange((NSUInteger)innerIdle,(NSUInteger)(idle.count-innerIdle))] : @[];
    NSInteger outerLive=MIN((NSInteger)restLive.count,16);
    NSInteger outerTotal=MIN(16,outerLive+(NSInteger)restIdle.count);
    return [self arrangeLive:restLive idle:restIdle liveUsed:outerLive total:outerTotal];
}
// 1.1.10: the "转盘应用数" label. Off = the old "N 个". On = the thumb only caps
// the inner ring (the apps are split by balancedInnerCountForTotal), so the
// label says what the two rings hold right now: "两圈 4 + 4 = 8 个". The pool
// size is the one the last wheel build scanned; with none yet it scans once.
- (NSString *)wheelCountTextForInner:(NSInteger)inner {
    inner=(NSInteger)Clamp((CGFloat)inner,4,8);
    if(!BoolPref(@"wheelSecondRing",NO)) return [NSString stringWithFormat:@"%ld 个",(long)inner];
    if(_wheelPoolTotal<=0) [self wheelItemsWithCount:inner];
    NSInteger total=_wheelPoolTotal;
    if(total<=0) return [NSString stringWithFormat:@"%ld 个",(long)inner];
    NSInteger in=MIN(total,[LCOrbitWheel balancedInnerCountForTotal:total max:inner]);
    NSInteger outer=MIN([LCOrbitWheel outerCountForInnerCount:in],MAX(0,total-in));
    return [NSString stringWithFormat:@"两圈 %ld + %ld = %ld 个",(long)in,(long)outer,(long)(in+outer)];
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
- (void)settingWheelSizeRow:(UIStackView *)s {
    [self settingWheelLiveSlider:s title:@"转盘大小" key:@"wheelRadius" min:90 max:170 def:118 tag:40
                         format:^NSString *(CGFloat v){return [NSString stringWithFormat:@"半径 %.0f 点",v];}
                           hint:@"按住拖动，屏幕上会显示真实大小的转盘；松手后停 1.5 秒消失"];
}
// 1.2.2: how far the arc opens on both sides of the bead. The dashed ring and
// the yellow strip always follow the full setting, so the drag always shows
// movement; with few icons the icons themselves only spread as far as they
// need, exactly as before.
- (void)settingSpreadRow:(UIStackView *)s {
    [self settingWheelLiveSlider:s title:@"张开弧度" key:@"wheelSpreadAngle" min:30 max:120 def:76 tag:41
                         format:^NSString *(CGFloat v){return [NSString stringWithFormat:@"±%.0f°",v];}
                           hint:@"按住拖动，转盘两边的弧实时开合；图标少时只张开到够放为止"];
}
// 1.2.2: the belly of the arc. 100% is the circular arc every version so far
// has drawn; left of that the arc flattens toward the chord, right of it the
// middle bulges out. The label also says the sagitta (弦高) the current
// radius and spread add up to — the number the mock-ups annotate.
- (void)settingBellyRow:(UIStackView *)s {
    [self settingWheelLiveSlider:s title:@"弧的饱扁" key:@"wheelBelly" min:0.4 max:1.6 def:1.0 tag:42
                         format:^NSString *(CGFloat v){return [self wheelBellyText:v];}
                           hint:@"按住拖动，弧的肚子实时变胖变瘦；100% 是正圆弧"];
}
- (NSString *)wheelBellyText:(CGFloat)value {
    CGFloat radius=Clamp(FloatPref(@"wheelRadius",118),90,170);
    CGFloat spread=Clamp(FloatPref(@"wheelSpreadAngle",76),30,120)*M_PI/180.0;
    CGFloat sagitta=value*radius*(1-cos(spread));
    return [NSString stringWithFormat:@"%.0f%% · 弦高 %.0f 点",value*100,sagitta];
}
- (void)settingArcGapRow:(UIStackView *)s {
    // 1.1.8: with the second ring on, the strip measures from the outer ring,
    // so the value label follows the switch (the row is rebuilt on toggle).
    BOOL secondRing=BoolPref(@"wheelSecondRing",NO);
    [self settingWheelLiveSlider:s title:@"黄弧距离" key:@"wheelArcGap" min:20 max:110 def:48 tag:43
                         format:^NSString *(CGFloat v){
                             return secondRing
                                 ? [NSString stringWithFormat:@"离外圈 %.0f 点",v]
                                 : [NSString stringWithFormat:@"离圈 %.0f 点",v];
                         }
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
    wheel.outerItems=BoolPref(@"wheelSecondRing",NO) ? [self wheelOuterPoolWithInnerCount:(NSInteger)items.count] : @[];
    [wheel beginInView:host
                center:[self wheelPreviewCenterInHost:host]
                 items:items
                radius:Clamp(FloatPref(@"wheelRadius",118),90,170)];
}
// The four wheel settings beginInView does not take as parameters.
- (void)applyWheelSettingsTo:(LCOrbitWheel *)wheel {
    wheel.homeGap=Clamp(FloatPref(@"wheelArcGap",48),20,110);
    wheel.iconSizeOverride=Clamp(FloatPref(@"wheelIconSize",0),0,64);
    // 1.2.2: the spread slider stores degrees; the wheel works in radians.
    // 76° is the built-in arc every version so far has drawn, so an old
    // config with no value looks exactly as before.
    wheel.spreadHalfAngle=Clamp(FloatPref(@"wheelSpreadAngle",76),30,120)*M_PI/180.0;
    wheel.bellyScale=Clamp(FloatPref(@"wheelBelly",1.0),.4,1.6);
}
- (void)updateWheelPreviewForSlider:(UISlider *)slider value:(CGFloat)value {
    LCOrbitWheel *wheel=[LCOrbitWheel sharedWheel];
    if(!wheel.isActive || !wheel.previewMode) [self showWheelPreview];
    if(!wheel.isActive || !wheel.previewMode) return;
    if(slider.tag==40) {
        [wheel setRadiusLive:Clamp(value,90,170)];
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
    // 1.2.2: the spread and belly sliders re-lay the running wheel out in
    // place, exactly like the radius one above.
    if(slider.tag==41) {
        [wheel setSpreadLive:Clamp(value,30,120)*M_PI/180.0];
        return;
    }
    if(slider.tag==42) {
        [wheel setBellyLive:Clamp(value,.4,1.6)];
        return;
    }
    // A different app count changes which icons sit on the ring, so the wheel
    // is built again; preview mode has no pop-in, so nothing flickers.
    UIWindow *host=self.settingsWindow?:self.settingsScreen.window;
    if(!host) return;
    NSArray *items=[self wheelItemsWithCount:(NSInteger)value];
    if(items.count==0) return;
    [self applyWheelSettingsTo:wheel];
    wheel.outerItems=BoolPref(@"wheelSecondRing",NO) ? [self wheelOuterPoolWithInnerCount:(NSInteger)items.count] : @[];
    [wheel beginInView:host
                center:[self wheelPreviewCenterInHost:host]
                 items:items
                radius:Clamp(FloatPref(@"wheelRadius",118),90,170)];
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

@end

