// FMManager+Rail.m — 侧拉弧轨：贴边那段小弧的入口、拖动状态机、滑选/执行/回桌面、位置记忆、设置页。
//
// 和微珠二选一：开了弧轨，微珠、边缘热区、抽屉全部退场，屏幕上只剩边上那段小弧。
//   按住小弧往里拉  → 一列图标顺着弧长出来
//   沿弧滑          → 压着的图标放大，光晕变成它的颜色
//   松手            → 压着图标就打开它；推到图标外侧松手就回桌面；否则收回
//   收合态上下滑    → 沿边挪位置，松手记住
//   长按小弧        → 进设置
#import "FMInternal.h"
#import "../LCOrbit/Core/LCOrbitRail.h"

@implementation FMManager (Rail)

// ---- 参数

- (BOOL)railModeEnabled {
    return BoolPref(@"railMode",NO);
}
// 弧轨自己能放 3–12 个，不走转盘那套 4–8 的限制。
- (NSInteger)railCount {
    return (NSInteger)Clamp(FloatPref(@"railCount",7),3,12);
}
- (CGFloat)railIconSize { return Clamp(FloatPref(@"railIconSize",38),32,48); }
- (CGFloat)railFlat { return Clamp(FloatPref(@"railFlat",.27),.18,.36); }
- (BOOL)railLeft { return BoolPref(@"railLeft",NO); }
- (CGFloat)railAnchor { return Clamp(FloatPref(@"railAnchor",.5),.12,.88); }

// 屏幕坐标的 y → 沿边位置的比例（0 顶、1 底），跟几何里那一套一致。
- (CGFloat)railAnchorForY:(CGFloat)y {
    UIView *host=self.overlayView;
    CGFloat top=host.safeAreaInsets.top, bottom=host.safeAreaInsets.bottom;
    CGFloat usable=host.bounds.size.height-top-bottom-34;
    if(usable<200) usable=MAX(200,host.bounds.size.height-top-bottom);
    return Clamp((y-top-17)/usable,.12,.88);
}

// 3–12 个条目：正在运行的 App 居中，其余用最近用过的补满两端（和转盘一个排法）。
- (NSArray *)railItemsWithCount:(NSInteger)want {
    want=(NSInteger)Clamp((CGFloat)want,3,12);
    NSDictionary *pool=[self wheelCandidates];
    NSArray *live=pool[@"live"]?:@[], *idle=pool[@"idle"]?:@[];
    NSInteger total=MIN(want,(NSInteger)live.count+(NSInteger)idle.count);
    if(total<=0) return @[];
    NSInteger liveUsed=MIN((NSInteger)live.count,total);
    return [self arrangeLive:live idle:idle liveUsed:liveUsed total:total];
}

// ---- 小弧

- (void)drawRailHandle {
    UIView *host=self.overlayView;
    if(!host || !self.window) return;
    // 正在拉的时候别重建，否则手指还按着弧就没了。
    if(_railIntent!=0) return;
    if(self.isOpen) {
        self.isOpen=NO;
        [self removePanel];
    }
    // 两个入口不能同时在：微珠、边缘热区、抽屉全部退场。
    [self.orb removeFromSuperview];
    self.orb=nil;
    [self removeEdgeHotspot];
    if(_railHandle && CGSizeEqualToSize(_railBuiltSize,host.bounds.size)) {
        return;
    }
    [self teardownRail];
    _railBuiltSize=host.bounds.size;

    [self railBegin];

    CGPoint at=[LCOrbitRail sharedRail].handlePoint;
    UIView *hit=[[UIView alloc] initWithFrame:CGRectMake(0,0,44,72)];
    hit.center=CGPointMake(at.x,at.y);
    hit.backgroundColor=UIColor.clearColor;
    hit.accessibilityLabel=@"侧拉弧轨";
    hit.accessibilityHint=@"按住往里拉出图标，沿弧滑选，松手打开；上下滑挪位置，长按进设置";
    UIPanGestureRecognizer *pan=[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(railPan:)];
    pan.delaysTouchesBegan=NO;
    pan.delaysTouchesEnded=NO;
    pan.cancelsTouchesInView=YES;
    [hit addGestureRecognizer:pan];
    UILongPressGestureRecognizer *hold=[[UILongPressGestureRecognizer alloc] initWithTarget:self
                                                                                    action:@selector(railHold:)];
    hold.minimumPressDuration=FMHoldOpenSeconds();
    hold.allowableMovement=10;
    hold.cancelsTouchesInView=NO;
    [hit addGestureRecognizer:hold];
    [host addSubview:hit];
    _railHandle=hit;
    FMLog(@"rail",[NSString stringWithFormat:@"handle %.0f,%.0f count=%ld",at.x,at.y,(long)[self railCount]]);
}

- (void)railBegin {
    [LCOrbitRail sharedRail].previewMode=NO;
    [[LCOrbitRail sharedRail] beginInView:self.overlayView
                                   anchor:[self railAnchor]
                                     left:[self railLeft]
                                    count:[self railCount]
                                 iconSize:[self railIconSize]
                                     flat:[self railFlat]
                                    items:[self railItemsWithCount:[self railCount]]];
}

// 换边、改位置之后要重建小弧：drawRailHandle 见尺寸没变会直接返回，得先拆。
- (void)railRebuild {
    [self teardownRail];
    [self drawRailHandle];
}

- (void)teardownRail {
    [_railHandle removeFromSuperview];
    _railHandle=nil;
    _railBuiltSize=CGSizeZero;
    _railIntent=0;
    _railHomeBuzzed=NO;
    if([LCOrbitRail sharedRail].isActive) [[LCOrbitRail sharedRail] cancel];
}

// ---- 手势

- (void)railPan:(UIPanGestureRecognizer *)g {
    LCOrbitRail *rail=[LCOrbitRail sharedRail];
    if(!rail.isActive || !_railHandle || rail.previewMode) return;
    UIView *host=self.overlayView;
    CGPoint t=[g translationInView:host];
    BOOL left=self.railLeft;
    // 往里拉 = 离开屏幕边，朝屏幕里走。
    CGFloat inward=left ? t.x : -t.x;
    switch(g.state) {
        case UIGestureRecognizerStateBegan:
            _railStartCenter=_railHandle.center;
            _railIntent=0;
            _railMaxProgress=0;
            _railHomeBuzzed=NO;
            break;
        case UIGestureRecognizerStateChanged: {
            if(_railIntent==0) {
                if(inward>9) _railIntent=1;
                else if(fabs(t.y)>11 && fabs(t.y)>fabs(t.x)*1.15) _railIntent=2;
            }
            if(_railIntent==1) {
                CGFloat p=Clamp((inward-9)/44,0,1);
                if(p>_railMaxProgress) _railMaxProgress=p;
                [rail setOpenProgress:p];
                if(p>=.98) {
                    // 展开了才算手指压在哪：压着的图标放大、光晕变色、进外侧档震一下。
                    NSInteger before=rail.hoverIndex;
                    [rail updatePoint:[g locationInView:host]];
                    if(rail.hoverIndex>=0 && rail.hoverIndex!=before)
                        FMHaptic(UIImpactFeedbackStyleLight,.35);
                    if(rail.tier==1 && !_railHomeBuzzed) {
                        _railHomeBuzzed=YES;
                        FMHaptic(UIImpactFeedbackStyleRigid,.5);
                    }
                    if(rail.tier==0) _railHomeBuzzed=NO;
                }
            } else if(_railIntent==2) {
                CGFloat half=_railHandle.bounds.size.height*.5;
                CGFloat y=Clamp(_railStartCenter.y+t.y,half,
                                host.bounds.size.height-half);
                _railHandle.center=CGPointMake(_railStartCenter.x,y);
                [rail setAnchor:[self railAnchorForY:y]];
            }
            break;
        }
        case UIGestureRecognizerStateEnded:
        case UIGestureRecognizerStateCancelled: {
            if(_railIntent==1) {
                NSInteger index=rail.hoverIndex, tier=rail.tier;
                NSArray *items=rail.items;
                // 先把弧收回小弧，再去干正事：切换 App 的过程中弹簧自己跑完。
                [rail settleToProgress:0];
                if(tier==1) {
                    FMLog(@"rail",@"home");
                    [self railHomeFlash];
                    [self goHomeSwipe];
                } else if(index>=0 && index<(NSInteger)items.count) {
                    FMLog(@"rail",[NSString stringWithFormat:@"activate %ld",(long)index]);
                    [self activateWheelTask:items[(NSUInteger)index][@"payload"]];
                } else {
                    FMLog(@"rail",@"dismiss");
                }
            } else if(_railIntent==2) {
                CGFloat anchor=[self railAnchorForY:_railHandle.center.y];
                SetPref(@"railAnchor",@(anchor));
                [rail setAnchor:anchor];
                FMLog(@"rail",[NSString stringWithFormat:@"anchor=%.2f",anchor]);
            }
            _railIntent=0;
            _railHomeBuzzed=NO;
            break;
        }
        default: break;
    }
}

// 回桌面的那一下黑场：盖在整个覆盖窗口上，淡出 0.4 秒。
- (void)railHomeFlash {
    UIView *host=self.window ?: self.overlayView;
    if(!host) return;
    UIView *flash=[[UIView alloc] initWithFrame:host.bounds];
    flash.backgroundColor=[UIColor colorWithWhite:0 alpha:.9];
    flash.userInteractionEnabled=NO;
    flash.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
    [host addSubview:flash];
    [UIView animateWithDuration:.4 delay:.06 options:UIViewAnimationOptionCurveEaseOut
                     animations:^{flash.alpha=0;}
                     completion:^(BOOL finished){[flash removeFromSuperview];}];
}

- (void)railHold:(UILongPressGestureRecognizer *)g {
    if(g.state!=UIGestureRecognizerStateBegan) return;
    if(_railIntent==1 || _railIntent==2) return;
    FMHaptic(UIImpactFeedbackStyleMedium,.55);
    FMLog(@"rail",@"hold-settings");
    [self openSettings];
}

// ---- 设置页：三根滑杆（拖动时实时预览）+ 停靠边 + 回到中间

- (void)railModeRow:(UIStackView *)s {
    UIView *row=[UIView new];
    row.translatesAutoresizingMaskIntoConstraints=NO;
    [row.heightAnchor constraintEqualToConstant:52].active=YES;
    UILabel *title=[self label:@"侧拉弧轨（实验）" size:15 weight:UIFontWeightMedium];
    title.translatesAutoresizingMaskIntoConstraints=NO;
    [row addSubview:title];
    UISwitch *toggle=[UISwitch new];
    toggle.on=BoolPref(@"railMode",NO);
    toggle.onTintColor=FMSwitchGreen();
    toggle.accessibilityLabel=@"侧拉弧轨";
    toggle.translatesAutoresizingMaskIntoConstraints=NO;
    [toggle addTarget:self action:@selector(railModeChanged:) forControlEvents:UIControlEventValueChanged];
    [row addSubview:toggle];
    [NSLayoutConstraint activateConstraints:@[
        [title.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:16],
        [title.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        [title.trailingAnchor constraintLessThanOrEqualToAnchor:toggle.leadingAnchor constant:-12],
        [toggle.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-16],
        [toggle.centerYAnchor constraintEqualToAnchor:row.centerYAnchor]
    ]];
    UIView *card=FMCreateGroupedCard(@[row],16);
    if(card) [s addArrangedSubview:card];
}

- (void)railModeChanged:(UISwitch *)toggle {
    SetPref(@"railMode",@(toggle.isOn));
    FMLog(@"rail",toggle.isOn?@"mode=rail":@"mode=bead");
    [self teardownRail];
    [self refreshUI];
}

// 扁度其实就是张角，标签里直接说出来：0.27 → 30°
- (NSString *)railFlatText:(CGFloat)value {
    CGFloat f=Clamp(value,.18,.36);
    CGFloat deg=asinf((float)(2*f/(1+f*f)))*180/(CGFloat)M_PI;
    return [NSString stringWithFormat:@"%.2f · 张角 %.0f°",f,deg];
}

- (void)railSettingsRows:(UIStackView *)s {
    [self settingValueSlider:s title:@"图标数量" key:@"railCount" min:3 max:12 def:7 tag:50
                      format:^NSString *(CGFloat v){return [NSString stringWithFormat:@"%.0f 个",v];}];
    [self settingValueSlider:s title:@"图标大小" key:@"railIconSize" min:32 max:48 def:38 tag:51
                      format:^NSString *(CGFloat v){return [NSString stringWithFormat:@"%.0f 点",v];}];
    [self settingValueSlider:s title:@"弧的扁度" key:@"railFlat" min:0.18 max:0.36 def:0.27 tag:52
                      format:^NSString *(CGFloat v){return [self railFlatText:v];}];
    [self settingSwitch:s title:@"贴左边（关 = 贴右边）" key:@"railLeft" defaultValue:NO tag:48];
    [self railResetAnchorRow:s];
    [self note:@"按住前三根滑杆拖动，右边缘会实时画出真实的弧；「位置」靠在小弧上上下滑来挪，这里只负责回到中间。" in:s];
}

- (void)railResetAnchorRow:(UIStackView *)s {
    UIView *row=[UIView new];
    row.translatesAutoresizingMaskIntoConstraints=NO;
    [row.heightAnchor constraintEqualToConstant:52].active=YES;
    UILabel *title=[self label:@"小弧位置" size:15 weight:UIFontWeightMedium];
    title.translatesAutoresizingMaskIntoConstraints=NO;
    [row addSubview:title];
    UIButton *button=[UIButton buttonWithType:UIButtonTypeSystem];
    [button setTitle:@"回到中间" forState:UIControlStateNormal];
    button.titleLabel.font=[UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
    button.accessibilityLabel=@"小弧位置回到中间";
    button.translatesAutoresizingMaskIntoConstraints=NO;
    [button addTarget:self action:@selector(railResetAnchor:) forControlEvents:UIControlEventTouchUpInside];
    [row addSubview:button];
    [NSLayoutConstraint activateConstraints:@[
        [title.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:16],
        [title.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        [title.trailingAnchor constraintLessThanOrEqualToAnchor:button.leadingAnchor constant:-12],
        [button.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-16],
        [button.centerYAnchor constraintEqualToAnchor:row.centerYAnchor]
    ]];
    UIView *card=FMCreateGroupedCard(@[row],16);
    if(card) [s addArrangedSubview:card];
}

- (void)railResetAnchor:(UIButton *)sender {
    SetPref(@"railAnchor",@.5);
    FMLog(@"rail",@"anchor=0.50 (reset)");
    [self railRebuild];
    FMHaptic(UIImpactFeedbackStyleLight,.4);
}

// 和转盘那套预览同构：按下滑杆 → 在设置窗口上画出展开的弧；拖动 → 就地重排；松手 1.5 秒后消失。
- (void)attachRailPreviewToSlider:(UISlider *)slider {
    [slider addTarget:self action:@selector(railPreviewBegan:) forControlEvents:UIControlEventTouchDown];
    [slider addTarget:self action:@selector(railPreviewEnded:)
     forControlEvents:UIControlEventTouchUpInside|UIControlEventTouchUpOutside|UIControlEventTouchCancel];
}
- (void)railPreviewBegan:(UISlider *)slider {
    _railPreviewGeneration++;
    _railPreviewTouches++;
    [self showRailPreview];
}
- (void)railPreviewEnded:(UISlider *)slider {
    if(_railPreviewTouches>0) _railPreviewTouches--;
    NSString *key=[self valueSliderKeyForTag:slider.tag];
    if(key) {
        CGFloat value=(slider.tag==52) ? round(slider.value*100)/100 : round(slider.value);
        SetPref(key,@(value));
        FMLog(@"rail-setting",[NSString stringWithFormat:@"%@=%.2f",key,value]);
    }
    if(_railPreviewTouches>0) return;
    NSUInteger generation=_railPreviewGeneration;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(1.5*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        if(generation!=_railPreviewGeneration || _railPreviewTouches>0) return;
        [self hideRailPreview];
    });
}
// 预览画在设置窗口自己身上：叠加层在设置页下面，画在那里看不见。
- (void)showRailPreview {
    UIWindow *host=self.settingsWindow?:self.settingsScreen.window;
    if(!host || host.bounds.size.width<=0) return;
    NSArray *items=[self railItemsWithCount:[self railCount]];
    if(items.count==0) return;
    LCOrbitRail *rail=[LCOrbitRail sharedRail];
    [rail beginPreviewInView:host
                       anchor:[self railAnchor]
                         left:[self railLeft]
                        count:[self railCount]
                     iconSize:[self railIconSize]
                         flat:[self railFlat]
                        items:items];
}
- (void)updateRailPreviewForSlider:(UISlider *)slider value:(CGFloat)value {
    LCOrbitRail *rail=[LCOrbitRail sharedRail];
    if(!rail.isActive || !rail.previewMode) [self showRailPreview];
    if(!rail.isActive || !rail.previewMode) return;
    NSInteger count=(slider.tag==50) ? (NSInteger)value : [self railCount];
    CGFloat icon=(slider.tag==51) ? value : [self railIconSize];
    CGFloat flat=(slider.tag==52) ? value : [self railFlat];
    [rail previewCount:count iconSize:icon flat:flat items:[self railItemsWithCount:count]];
}
- (void)hideRailPreview {
    _railPreviewGeneration++;
    _railPreviewTouches=0;
    LCOrbitRail *rail=[LCOrbitRail sharedRail];
    if(rail.isActive && rail.previewMode) [rail cancel];
    // 预览把真小弧顶掉了，这里按新参数把它建回来（设置页开着时 draw 会早退，所以直接建）。
    if([self railModeEnabled] && self.overlayView) [self railRebuild];
}

@end
