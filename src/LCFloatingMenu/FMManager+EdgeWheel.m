// FMManager+EdgeWheel.m — 侧滑轮盘：贴边那段小弧的入口、拖动状态机、滑选/执行/回桌面、位置记忆、设置页。
//
// 「切换手势」三选一：系统（LC）/ 微珠 / 侧滑轮盘（1.2.0，去掉自适应；老配置存过自适应的迁到系统 LC）。
//   选侧滑轮盘 → 微珠、边缘热区、抽屉全部退场，屏幕上只剩边上那段小弧（沿用 1.1.13 的二选一短路）。
//   选微珠     → 一切照旧。
// 和「多任务」开关解耦：轮盘永远拉得出。多任务开着 → 条目带后台任务 + 弧后面压一层预览；
// 多任务关着 → 条目只有能启动的 App，纯启动器列表，弧后面什么都不垫。
// 开关键名沿用 railMode / railCount / railIconSize / railFlat / railAnchor / railLeft，1.1.11 起的老配置直接生效。
//   按住小弧往里拉  → 两排图标沿着扁平弧长出来（最新打开的在正中，往两边依次排）
//   沿弧滑          → 压着的图标放大，后台预览里对应的卡片亮起来，每换一个图标轻震一下
//   松手            → 压着图标就打开它；没压着收回
//   推过距离线      → 整条弧变暗一点（位置大小不动）；松手回桌面，不震不闪
//   收合态按住拖    → 小弧跟手上下走，松手吸到离得近的那条边，高度记住
//   长按小弧        → 进设置
#import "FMInternal.h"
#import "../LCOrbit/Core/LCOrbitEdgeWheel.h"

@implementation FMManager (EdgeWheel)

// ---- 参数

- (BOOL)edgeWheelModeEnabled {
    return BoolPref(@"railMode",NO);
}

// 「切换手势」分段现在停在哪：0 系统（LC）、1 微珠、2 侧滑轮盘。
- (NSInteger)switchGestureIndex {
    if([self edgeWheelModeEnabled]) return 2;
    return [LCOrbitMultitask usesSystemMenu]?0:1;
}

- (FMEdgeWheelConfig)edgeWheelConfig {
    FMEdgeWheelConfig c;
    c.innerCount=(NSInteger)Clamp(FloatPref(@"railCount",7),3,12);
    c.outerCount=FMEdgeWheelOuterCount(c.innerCount);
    c.iconSize=Clamp(FloatPref(@"railIconSize",38),32,48);
    c.chord=Clamp(FloatPref(@"wheelChord",340),160,560);
    c.flat=Clamp(FloatPref(@"railFlat",.27),.05,1.0);
    c.homeDistance=Clamp(FloatPref(@"wheelHomeDistance",60),20,120);
    return c;
}
- (BOOL)edgeWheelLeft { return BoolPref(@"railLeft",NO); }
- (CGFloat)edgeWheelAnchor { return Clamp(FloatPref(@"railAnchor",.5),.12,.88); }

// 屏幕坐标的 y → 沿边位置的比例（0 顶、1 底），跟几何里那一套一致。
- (CGFloat)edgeWheelAnchorForY:(CGFloat)y {
    UIView *host=self.overlayView;
    CGFloat top=host.safeAreaInsets.top, bottom=host.safeAreaInsets.bottom;
    CGFloat usable=host.bounds.size.height-top-bottom-34;
    if(usable<200) usable=MAX(200,host.bounds.size.height-top-bottom);
    return Clamp((y-top-17)/usable,.12,.88);
}

// 条目：所有候选按「最近打开」排好，最新的在最前；轮盘自己再按中间往两边站。
// 运行中的只在右上角标个绿点，不影响位置。
- (NSArray *)edgeWheelItemsWithConfig:(FMEdgeWheelConfig)config {
    NSDictionary *pool=[self wheelCandidates];
    NSArray *live=pool[@"live"]?:@[], *idle=pool[@"idle"]?:@[];
    NSMutableArray *all=[NSMutableArray arrayWithCapacity:live.count+idle.count];
    [all addObjectsFromArray:live];
    [all addObjectsFromArray:idle];
    if(all.count==0) return @[];
    // 「最近打开」名单：第 0 个最新。没进过名单的排在最后，按原来的先后。
    id stored=[HostDefaults() objectForKey:Pref(@"recentOpenedAppKeys")];
    NSArray *recent=[stored isKindOfClass:NSArray.class]?stored:@[];
    NSMutableDictionary<NSString *,NSNumber *> *rank=[NSMutableDictionary dictionaryWithCapacity:recent.count];
    for(NSUInteger i=0;i<recent.count;i++) {
        NSString *key=recent[i];
        if([key isKindOfClass:NSString.class] && key.length && !rank[key]) rank[key]=@(i);
    }
    NSMutableDictionary<NSValue *,NSNumber *> *original=[NSMutableDictionary dictionaryWithCapacity:all.count];
    for(NSUInteger i=0;i<all.count;i++)
        original[[NSValue valueWithPointer:(__bridge const void *)all[i]]]=@(i);
    [all sortUsingComparator:^NSComparisonResult(NSDictionary *a,NSDictionary *b) {
        NSNumber *ra=rank[FMAppKey(a)], *rb=rank[FMAppKey(b)];
        NSUInteger indexA=ra?ra.unsignedIntegerValue:NSNotFound;
        NSUInteger indexB=rb?rb.unsignedIntegerValue:NSNotFound;
        if(indexA!=indexB) return indexA<indexB?NSOrderedAscending:NSOrderedDescending;
        NSNumber *ma=original[[NSValue valueWithPointer:(__bridge const void *)a]];
        NSNumber *mb=original[[NSValue valueWithPointer:(__bridge const void *)b]];
        NSUInteger positionA=ma?ma.unsignedIntegerValue:NSNotFound;
        NSUInteger positionB=mb?mb.unsignedIntegerValue:NSNotFound;
        return positionA<positionB?NSOrderedAscending:(positionA>positionB?NSOrderedDescending:NSOrderedSame);
    }];
    NSInteger take=config.innerCount+config.outerCount;
    return [all subarrayWithRange:NSMakeRange(0,MIN((NSUInteger)MAX(0,take),all.count))];
}

// 弧后面那层预览：只有多任务开着、且有正在运行的任务才画。多任务关着 = 没后台 = 不垫。
// 这就是「能不能拉出」和「拉出来是什么」拆开的那一刀：拉不拉得出看 railMode，不看这里。
- (NSArray *)edgeWheelBackdropTasks {
    if(![LCOrbitMultitask isEnabled]) return nil;
    NSDictionary *pool=[self wheelCandidates];
    NSArray *live=pool[@"live"]?:@[];
    if(live.count==0) return nil;
    NSMutableArray *cards=[NSMutableArray arrayWithCapacity:live.count];
    for(NSDictionary *task in live)
        [cards addObject:@{@"icon":task[@"icon"]?:[UIImage systemImageNamed:@"app.fill"],
                           @"title":task[@"title"]?:@"",@"payload":task[@"payload"]?:task}];
    return cards;
}

// ---- 小弧

- (void)drawEdgeWheelHandle {
    UIView *host=self.overlayView;
    if(!host || !self.window) return;
    // 正在拉的时候别重建，否则手指还按着小弧就没了。
    if(_edgeWheelIntent!=0) return;
    if(self.isOpen) {
        self.isOpen=NO;
        [self removePanel];
    }
    // 两个入口不能同时在：微珠、边缘热区、抽屉全部退场。
    [self.orb removeFromSuperview];
    self.orb=nil;
    [self removeEdgeHotspot];
    // 小弧已经在边上就什么都不动：弧后面那层和图标在手指按下去那一刻刷新（见 edgeWheelPan: 的 Began），
    // 这里不扫盘——draw 在转屏、关设置、多任务变动时都会来一遍。
    if(_edgeWheelHandle && CGSizeEqualToSize(_edgeWheelBuiltSize,host.bounds.size)) return;
    [self teardownEdgeWheel];
    _edgeWheelBuiltSize=host.bounds.size;

    LCOrbitEdgeWheel *wheel=[LCOrbitEdgeWheel sharedWheel];
    wheel.previewMode=NO;
    wheel.backdropGrid=BoolPref(@"wheelBackdropGrid",NO);
    wheel.backdropTasks=[self edgeWheelBackdropTasks];
    FMEdgeWheelConfig config=[self edgeWheelConfig];
    [wheel beginInView:host
                 anchor:[self edgeWheelAnchor]
                   left:[self edgeWheelLeft]
                 config:config
                  items:[self edgeWheelItemsWithConfig:config]];

    CGPoint at=wheel.handlePoint;
    UIView *hit=[[UIView alloc] initWithFrame:CGRectMake(0,0,44,72)];
    hit.center=at;
    hit.backgroundColor=UIColor.clearColor;
    hit.accessibilityLabel=@"侧滑轮盘";
    hit.accessibilityHint=@"按住往里拉出图标，沿弧滑选，松手打开；推过距离线松手回桌面；按住拖动挪位置，长按进设置";
    UIPanGestureRecognizer *pan=[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(edgeWheelPan:)];
    pan.delaysTouchesBegan=NO;
    pan.delaysTouchesEnded=NO;
    pan.cancelsTouchesInView=YES;
    [hit addGestureRecognizer:pan];
    UILongPressGestureRecognizer *hold=[[UILongPressGestureRecognizer alloc] initWithTarget:self
                                                                                    action:@selector(edgeWheelHold:)];
    hold.minimumPressDuration=FMHoldOpenSeconds();
    hold.allowableMovement=10;
    hold.cancelsTouchesInView=NO;
    [hit addGestureRecognizer:hold];
    [host addSubview:hit];
    _edgeWheelHandle=hit;
    FMLog(@"edge-wheel",[NSString stringWithFormat:@"handle %.0f,%.0f inner=%ld outer=%ld",
                         at.x,at.y,(long)config.innerCount,(long)config.outerCount]);
}

// 换边、改位置之后要重建小弧：drawEdgeWheelHandle 见尺寸没变会直接返回，得先拆。
- (void)edgeWheelRebuild {
    [self teardownEdgeWheel];
    [self drawEdgeWheelHandle];
}

// 小弧不动，只把展开后要画的东西（两排图标 + 弧后面那层）按现在扫到的重摆一遍。
- (void)edgeWheelRefreshLive {
    LCOrbitEdgeWheel *wheel=[LCOrbitEdgeWheel sharedWheel];
    if(!wheel.isActive || wheel.previewMode || !self.overlayView) return;
    wheel.previewMode=NO;
    wheel.backdropGrid=BoolPref(@"wheelBackdropGrid",NO);
    wheel.backdropTasks=[self edgeWheelBackdropTasks];
    FMEdgeWheelConfig config=[self edgeWheelConfig];
    [wheel beginInView:self.overlayView
                anchor:[self edgeWheelAnchor]
                  left:[self edgeWheelLeft]
                config:config
                 items:[self edgeWheelItemsWithConfig:config]];
    FMLog(@"edge-wheel",[NSString stringWithFormat:@"refresh-live backdrop=%lu inner=%ld",
                         (unsigned long)wheel.backdropTasks.count,(long)config.innerCount]);
}

- (void)teardownEdgeWheel {
    [_edgeWheelHandle removeFromSuperview];
    _edgeWheelHandle=nil;
    _edgeWheelBuiltSize=CGSizeZero;
    _edgeWheelIntent=0;
    if([LCOrbitEdgeWheel sharedWheel].isActive) [[LCOrbitEdgeWheel sharedWheel] cancel];
}

// ---- 手势

- (void)edgeWheelPan:(UIPanGestureRecognizer *)g {
    LCOrbitEdgeWheel *wheel=[LCOrbitEdgeWheel sharedWheel];
    if(!wheel.isActive || !_edgeWheelHandle || wheel.previewMode) return;
    UIView *host=self.overlayView;
    CGPoint t=[g translationInView:host];
    CGPoint location=[g locationInView:host];
    // 往里拉 = 离开屏幕边，朝屏幕里走。
    CGFloat inward=self.edgeWheelLeft ? t.x : -t.x;
    switch(g.state) {
        case UIGestureRecognizerStateBegan:
            _edgeWheelStartCenter=_edgeWheelHandle.center;
            _edgeWheelIntent=0;
            // 手指落地这一下按最新状态重摆一遍：多任务开着时后台任务随时会开会关，
            // 弧后面那层和两排图标都以这一刻为准（扫一次盘，进度 0 时重建看不出来）。
            if([LCOrbitMultitask isEnabled]) [self edgeWheelRefreshLive];
            break;
        case UIGestureRecognizerStateChanged: {
            if(_edgeWheelIntent==0) {
                if(inward>9) _edgeWheelIntent=1;
                else if(fabs(t.y)>11 && fabs(t.y)>fabs(t.x)*1.15) _edgeWheelIntent=2;
            }
            if(_edgeWheelIntent==1) {
                CGFloat p=Clamp((inward-9)/44,0,1);
                [wheel setOpenProgress:p];
                // 展开了才算手指压在哪：压着的图标放大、后台预览跟着亮。
                if(p>=.98) {
                    NSInteger before=wheel.hoverIndex;
                    [wheel updatePoint:location];
                    if(wheel.hoverIndex>=0 && wheel.hoverIndex!=before)
                        FMHaptic(UIImpactFeedbackStyleLight,.35);
                }
            } else if(_edgeWheelIntent==2) {
                // 小弧跟手走：上下挪位置，左右跨过中线就换边。
                CGFloat half=_edgeWheelHandle.bounds.size.height*.5;
                CGFloat y=Clamp(_edgeWheelStartCenter.y+t.y,half,host.bounds.size.height-half);
                CGFloat x=Clamp(_edgeWheelStartCenter.x+t.x,22,host.bounds.size.width-22);
                _edgeWheelHandle.center=CGPointMake(x,y);
                [wheel setLeft:(x<host.bounds.size.width*.5)];
                [wheel setAnchor:[self edgeWheelAnchorForY:y]];
            }
            break;
        }
        case UIGestureRecognizerStateEnded:
        case UIGestureRecognizerStateCancelled: {
            if(_edgeWheelIntent==1) {
                NSInteger index=wheel.hoverIndex, tier=wheel.tier;
                NSArray *items=wheel.items;
                // 先把弧收回小弧，再去干正事。
                [wheel settleToProgress:0];
                if(tier==1) {
                    // 推过了距离线：直接回桌面，不震不闪。
                    FMLog(@"edge-wheel",@"home");
                    [self goHomeSwipe];
                } else if(index>=0 && index<(NSInteger)items.count) {
                    FMLog(@"edge-wheel",[NSString stringWithFormat:@"activate %ld",(long)index]);
                    [self activateWheelTask:items[(NSUInteger)index][@"payload"]];
                } else {
                    FMLog(@"edge-wheel",@"dismiss");
                }
            } else if(_edgeWheelIntent==2) {
                // 松手吸到离得近的那条边，高度记住。
                BOOL nowLeft=_edgeWheelHandle.center.x<host.bounds.size.width*.5;
                CGFloat anchor=[self edgeWheelAnchorForY:_edgeWheelHandle.center.y];
                SetPref(@"railLeft",@(nowLeft));
                SetPref(@"railAnchor",@(anchor));
                [wheel setLeft:nowLeft];
                [wheel setAnchor:anchor];
                CGPoint target=wheel.handlePoint;
                UIView *handle=_edgeWheelHandle;
                [UIView animateWithDuration:.26 delay:0 usingSpringWithDamping:.72 initialSpringVelocity:.3
                    options:UIViewAnimationOptionBeginFromCurrentState|UIViewAnimationOptionAllowUserInteraction
                    animations:^{ handle.center=CGPointMake(target.x,handle.center.y); }
                    completion:^(BOOL finished){ if(finished) handle.center=target; }];
                FMLog(@"edge-wheel",[NSString stringWithFormat:@"side=%@ anchor=%.2f",nowLeft?@"left":@"right",anchor]);
            }
            _edgeWheelIntent=0;
            break;
        }
        default: break;
    }
}

- (void)edgeWheelHold:(UILongPressGestureRecognizer *)g {
    if(g.state!=UIGestureRecognizerStateBegan) return;
    if(_edgeWheelIntent!=0) return;
    FMLog(@"edge-wheel",@"hold-settings");
    [self openSettings];
}

// ---- 设置页：五根滑杆（拖动时实时预览）+ 后台显示形式（只有多任务开着才有）

- (NSString *)edgeWheelCountText:(NSInteger)inner {
    return [NSString stringWithFormat:@"%ld 个（外排 %ld）",(long)inner,(long)FMEdgeWheelOuterCount(inner)];
}
// 扁平度其实就是张角，标签里直接说出来：0.27 → 30°
- (NSString *)edgeWheelFlatText:(CGFloat)value {
    CGFloat f=Clamp(value,.05,1.0);
    CGFloat deg=asinf((float)(2*f/(1+f*f)))*180/(CGFloat)M_PI;
    return [NSString stringWithFormat:@"%.2f · 张角 %.0f°",f,deg];
}
- (NSString *)edgeWheelIconText:(CGFloat)value {
    LCOrbitEdgeWheel *wheel=[LCOrbitEdgeWheel sharedWheel];
    if(wheel.isActive && wheel.previewMode && wheel.geometry.iconCapped)
        return [NSString stringWithFormat:@"%.0f 点（已压缩）",value];
    return [NSString stringWithFormat:@"%.0f 点",value];
}

- (void)edgeWheelSettingsRows:(UIStackView *)s {
    [self settingValueSlider:s title:@"图标数量（内排）" key:@"railCount" min:3 max:12 def:7 tag:50
                      format:^NSString *(CGFloat v){return [self edgeWheelCountText:(NSInteger)v];}];
    [self settingValueSlider:s title:@"图标大小" key:@"railIconSize" min:32 max:48 def:38 tag:51
                      format:^NSString *(CGFloat v){return [self edgeWheelIconText:v];}];
    [self settingValueSlider:s title:@"弧度的大小" key:@"wheelChord" min:160 max:560 def:340 tag:52
                      format:^NSString *(CGFloat v){return [NSString stringWithFormat:@"%.0f 点",v];}];
    [self settingValueSlider:s title:@"扁平度" key:@"railFlat" min:0.05 max:1.0 def:0.27 tag:53
                      format:^NSString *(CGFloat v){return [self edgeWheelFlatText:v];}];
    [self settingValueSlider:s title:@"距离（推多远回桌面）" key:@"wheelHomeDistance" min:20 max:120 def:60 tag:54
                      format:^NSString *(CGFloat v){return [NSString stringWithFormat:@"%.0f 点",v];}];
    // 多任务开着：弧后面垫后台预览，所以才有「显示形式」可选；关着就是纯启动器，这一行没意义。
    if([LCOrbitMultitask isEnabled]) [self edgeWheelBackdropRow:s];
    [self note:(@"按住滑杆拖动，屏幕边上会实时画出真实的弧。外排自动是内排的 1.4 倍；放不下会自动把图标缩小一点，不会丢图标。小弧的位置靠按住它上下拖来挪，松手贴到离得近的那条边、高度记住。") in:s];
    [self note:([LCOrbitMultitask isEnabled]
        ? @"多任务开着：拉出来的图标里带正在运行的任务，弧后面垫一层后台预览，滑到哪个任务哪张卡片亮。"
        : @"多任务关着：轮盘就是纯启动器列表，只有能启动的 App，弧后面不垫预览。想要后台切换，把上面「开启多任务」打开。") in:s];
}

// 后台显示形式：轮盘展开时弧后面显示正在运行的任务，iPhone 是卡片堆叠，iPad 是网格。
- (void)edgeWheelBackdropRow:(UIStackView *)s {
    UIView *row=[UIView new];
    row.translatesAutoresizingMaskIntoConstraints=NO;
    [row.heightAnchor constraintEqualToConstant:52].active=YES;
    UILabel *title=[self label:@"后台显示形式" size:15 weight:UIFontWeightMedium];
    title.translatesAutoresizingMaskIntoConstraints=NO;
    [row addSubview:title];
    UISegmentedControl *segment=[[UISegmentedControl alloc] initWithItems:@[@"iPhone",@"iPad"]];
    segment.selectedSegmentIndex=BoolPref(@"wheelBackdropGrid",NO)?1:0;
    segment.accessibilityLabel=@"轮盘后台显示形式：iPhone 卡片堆叠，iPad 网格";
    segment.translatesAutoresizingMaskIntoConstraints=NO;
    [segment addTarget:self action:@selector(edgeWheelBackdropChanged:) forControlEvents:UIControlEventValueChanged];
    [row addSubview:segment];
    [NSLayoutConstraint activateConstraints:@[
        [title.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:16],
        [title.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        [title.trailingAnchor constraintLessThanOrEqualToAnchor:segment.leadingAnchor constant:-12],
        [segment.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-16],
        [segment.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        [segment.widthAnchor constraintEqualToConstant:150]
    ]];
    UIView *card=FMCreateGroupedCard(@[row],16);
    if(card) [s addArrangedSubview:card];
    [self note:@"轮盘展开时，弧后面显示正在运行的任务：iPhone 是卡片堆叠，iPad 是网格铺开；滑到哪个任务，哪张卡片亮。" in:s];
}

- (void)edgeWheelBackdropChanged:(UISegmentedControl *)segment {
    BOOL grid=(segment.selectedSegmentIndex==1);
    SetPref(@"wheelBackdropGrid",@(grid));
    FMLog(@"edge-wheel",grid?@"backdrop=grid":@"backdrop=cards");
    LCOrbitEdgeWheel *wheel=[LCOrbitEdgeWheel sharedWheel];
    if(wheel.isActive && wheel.previewMode)
        [wheel refreshBackdropWithGrid:grid tasks:[self edgeWheelBackdropTasks]];
}

// 和转盘那套预览同构：按下滑杆 → 在设置窗口上画出展开的弧；拖动 → 就地重排；松手 1.5 秒后消失。
- (void)attachEdgeWheelPreviewToSlider:(UISlider *)slider {
    [slider addTarget:self action:@selector(edgeWheelPreviewBegan:) forControlEvents:UIControlEventTouchDown];
    [slider addTarget:self action:@selector(edgeWheelPreviewEnded:)
     forControlEvents:UIControlEventTouchUpInside|UIControlEventTouchUpOutside|UIControlEventTouchCancel];
}
- (void)edgeWheelPreviewBegan:(UISlider *)slider {
    _edgeWheelPreviewGeneration++;
    _edgeWheelPreviewTouches++;
    [self showEdgeWheelPreview];
}
- (void)edgeWheelPreviewEnded:(UISlider *)slider {
    if(_edgeWheelPreviewTouches>0) _edgeWheelPreviewTouches--;
    NSString *key=[self valueSliderKeyForTag:slider.tag];
    if(key) {
        CGFloat value=(slider.tag==53) ? round(slider.value*100)/100 : round(slider.value);
        SetPref(key,@(value));
        FMLog(@"edge-wheel-setting",[NSString stringWithFormat:@"%@=%.2f",key,value]);
    }
    if(_edgeWheelPreviewTouches>0) return;
    NSUInteger generation=_edgeWheelPreviewGeneration;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(1.5*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        if(generation!=_edgeWheelPreviewGeneration || _edgeWheelPreviewTouches>0) return;
        [self hideEdgeWheelPreview];
    });
}
// 预览画在设置窗口自己身上：叠加层在设置页下面，画在那里看不见。
- (void)showEdgeWheelPreview {
    UIWindow *host=self.settingsWindow?:self.settingsScreen.window;
    if(!host || host.bounds.size.width<=0) return;
    FMEdgeWheelConfig config=[self edgeWheelConfig];
    NSArray *items=[self edgeWheelItemsWithConfig:config];
    if(items.count==0) return;
    LCOrbitEdgeWheel *wheel=[LCOrbitEdgeWheel sharedWheel];
    wheel.backdropGrid=BoolPref(@"wheelBackdropGrid",NO);
    wheel.backdropTasks=[self edgeWheelBackdropTasks];
    [wheel beginPreviewInView:host
                        anchor:[self edgeWheelAnchor]
                          left:[self edgeWheelLeft]
                        config:config
                         items:items];
}
- (void)updateEdgeWheelPreviewForSlider:(UISlider *)slider value:(CGFloat)value {
    LCOrbitEdgeWheel *wheel=[LCOrbitEdgeWheel sharedWheel];
    if(!wheel.isActive || !wheel.previewMode) [self showEdgeWheelPreview];
    if(!wheel.isActive || !wheel.previewMode) return;
    FMEdgeWheelConfig config=[self edgeWheelConfig];
    switch(slider.tag) {
        case 50: config.innerCount=(NSInteger)value; config.outerCount=FMEdgeWheelOuterCount(config.innerCount); break;
        case 51: config.iconSize=value; break;
        case 52: config.chord=value; break;
        case 53: config.flat=value; break;
        case 54: config.homeDistance=value; break;
        default: break;
    }
    [wheel previewConfig:config items:[self edgeWheelItemsWithConfig:config]];
}
- (void)hideEdgeWheelPreview {
    _edgeWheelPreviewGeneration++;
    _edgeWheelPreviewTouches=0;
    LCOrbitEdgeWheel *wheel=[LCOrbitEdgeWheel sharedWheel];
    if(wheel.isActive && wheel.previewMode) [wheel cancel];
    // 预览把真小弧顶掉了，这里按新参数把它建回来（设置页开着时 draw 会早退，所以直接建）。
    if([self edgeWheelModeEnabled] && self.overlayView) [self edgeWheelRebuild];
}

@end
