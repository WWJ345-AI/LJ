// FMManager+Rail.m — 侧拉弧轨：贴边那段小弧的入口、拖动、开合，以及设置页里的开关。
//
// 1.1.11：只有骨架——小弧在、能拉出一列图标、松手收回、上下滑挪位置并记住。
// 选哪个图标、推到外面回桌面留给 1.1.12；参数滑块留给 1.1.13。
#import "FMInternal.h"
#import "../LCOrbit/Core/LCOrbitRail.h"

@implementation FMManager (Rail)

// 二选一：开了弧轨，微珠就不出现。
- (BOOL)railModeEnabled {
    return BoolPref(@"railMode",NO);
}

- (NSInteger)railCount {
    return (NSInteger)Clamp(FloatPref(@"railCount",7),4,8);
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

    LCOrbitRail *rail=[LCOrbitRail sharedRail];
    [rail beginInView:host
               anchor:[self railAnchor]
                 left:[self railLeft]
                count:[self railCount]
             iconSize:[self railIconSize]
                 flat:[self railFlat]
                items:[self wheelItemsWithCount:[self railCount]]];

    CGPoint at=[rail handlePoint];
    UIView *hit=[[UIView alloc] initWithFrame:CGRectMake(0,0,44,72)];
    hit.center=CGPointMake(at.x,at.y);
    hit.backgroundColor=UIColor.clearColor;
    hit.accessibilityLabel=@"侧拉弧轨";
    hit.accessibilityHint=@"按住往里拉出图标，上下滑挪位置，长按进设置";
    UIPanGestureRecognizer *pan=[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(railPan:)];
    pan.delaysTouchesBegan=NO;
    pan.delaysTouchesEnded=NO;
    pan.cancelsTouchesInView=YES;
    [hit addGestureRecognizer:pan];
    UILongPressGestureRecognizer *hold=[[UILongPressGestureRecognizer alloc] initWithTarget:self
                                                                                    action:@selector(railHold:)];
    hold.minimumPressDuration=0.45;
    hold.allowableMovement=10;
    hold.cancelsTouchesInView=NO;
    [hit addGestureRecognizer:hold];
    [host addSubview:hit];
    _railHandle=hit;
    FMLog(@"rail",[NSString stringWithFormat:@"handle %.0f,%.0f count=%ld",at.x,at.y,(long)[self railCount]]);
}

- (void)teardownRail {
    [_railHandle removeFromSuperview];
    _railHandle=nil;
    _railBuiltSize=CGSizeZero;
    _railIntent=0;
    if([LCOrbitRail sharedRail].isActive) [[LCOrbitRail sharedRail] cancel];
}

- (void)railPan:(UIPanGestureRecognizer *)g {
    LCOrbitRail *rail=[LCOrbitRail sharedRail];
    if(!rail.isActive || !_railHandle) return;
    CGPoint t=[g translationInView:self.overlayView];
    BOOL left=self.railLeft;
    // 往里拉 = 离开屏幕边，朝屏幕里走。
    CGFloat inward=left ? t.x : -t.x;
    switch(g.state) {
        case UIGestureRecognizerStateBegan:
            _railStartCenter=_railHandle.center;
            _railIntent=0;
            _railMaxProgress=0;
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
            } else if(_railIntent==2) {
                CGFloat half=_railHandle.bounds.size.height*.5;
                CGFloat y=Clamp(_railStartCenter.y+t.y,half,
                                self.overlayView.bounds.size.height-half);
                _railHandle.center=CGPointMake(_railStartCenter.x,y);
                [rail setAnchor:[self railAnchorForY:y]];
            }
            break;
        }
        case UIGestureRecognizerStateEnded:
        case UIGestureRecognizerStateCancelled: {
            if(_railIntent==1) {
                // 1.1.11 还不会选也不会执行，松手先收回。
                [rail settleToProgress:0];
            } else if(_railIntent==2) {
                CGFloat anchor=[self railAnchorForY:_railHandle.center.y];
                SetPref(@"railAnchor",@(anchor));
                [rail setAnchor:anchor];
                FMLog(@"rail",[NSString stringWithFormat:@"anchor=%.2f",anchor]);
            }
            _railIntent=0;
            break;
        }
        default: break;
    }
}

- (void)railHold:(UILongPressGestureRecognizer *)g {
    if(g.state!=UIGestureRecognizerStateBegan) return;
    if(_railIntent==1 || _railIntent==2) return;
    FMHaptic(UIImpactFeedbackStyleMedium,.55);
    FMLog(@"rail",@"hold-settings");
    [self openSettings];
}

// ---- 设置里那一行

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
    [self refreshUI];
}

@end
