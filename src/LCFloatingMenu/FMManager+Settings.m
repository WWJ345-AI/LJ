// FMManager+Settings.m — 设置页：打开/关闭设置窗口、各分类页面、开关与滑杆回调、重置、日志导出。
// 纯搬家文件：方法体与 1.0.94 完全一致，实例变量和方法声明见 FMInternal.h。
#import "FMInternal.h"

@implementation FMManager (Settings)

- (void)openSettings {
    [self openSettingsInScene:self.window.windowScene?:[self foregroundScene]];
}
// The settings window is a separate UIWindow built from a scene; inside a Guest
// that scene lookup fails silently and nothing appears. Presenting from the overlay
// root can also fail when the root view is not in the hierarchy, so the settings
// controller is embedded straight into the overlay window's root view instead.
- (void)openSettingsPresented {
    if(self.settingsNavigation || self.settingsScreen) return;
    UIWindow *hostWindow=self.window?:self.overlayView.window;
    if(!hostWindow) return;
    @try {
        UIViewController *root=hostWindow.rootViewController;
        if(!root) {
            root=[UIViewController new];
            root.view.backgroundColor=[UIColor clearColor];
            hostWindow.rootViewController=root;
        }
        UIView *parent=root.view;
        if(!parent) return;
        parent.userInteractionEnabled=YES;
        FMSettingsRootController *home=[FMSettingsRootController new];
        UINavigationController *nav=[[UINavigationController alloc] initWithRootViewController:home];
        nav.navigationBar.prefersLargeTitles=YES;
        FMApplyNavigationTheme(nav);
        home.navigationItem.leftBarButtonItem=[[UIBarButtonItem alloc]
            initWithImage:[UIImage systemImageNamed:@"chevron.left"] style:UIBarButtonItemStylePlain
            target:self action:@selector(closePresentedSettings)];
        home.navigationItem.leftBarButtonItem.accessibilityLabel=@"返回";
        nav.view.frame=parent.bounds;
        nav.view.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
        [root addChildViewController:nav];
        [parent addSubview:nav.view];
        [nav didMoveToParentViewController:root];
        self.settingsNavigation=nav;
        self.settingsScreen=nav.view;
        self.page=@"settings";
        self.isOpen=NO;
        [self removePanel];
        // The page covers the screen: park the bead and stop every press clock so a
        // finger resting where the bead used to be cannot keep buzzing on top of it.
        [self clearOrbPress];
        if(self.orb) {
            self.orb.hidden=YES;
            self.orb.userInteractionEnabled=NO;
        }
        FMLog(@"settings-open",@"embedded");
    } @catch(NSException *exception) {
        FMLog(@"settings-open",[NSString stringWithFormat:@"embedded-failed %@",exception.reason?:@""]);
    }
}
- (void)closePresentedSettings {
    [self hideWheelPreview];
    [self hideEdgeWheelPreview];
    UINavigationController *nav=self.settingsNavigation;
    if(!nav) return;
    self.settingsNavigation=nil;
    [nav willMoveToParentViewController:nil];
    UIView *view=nav.view;
    [view removeFromSuperview];
    [nav removeFromParentViewController];
    self.settingsScreen=nil;
    self.page=@"apps";
    self.isOpen=NO;
    [self draw];
}
- (void)openSettingsInScene:(UIWindowScene *)scene {
    if(self.settingsWindow || !scene) return;
    [self clearOrbPress];
    if(!self.orbitContext) self.orbitContext=[LCOrbitCore sharedCore].context;
    // The Guest is still running, but its window must not receive any taps
    // while native navigation is open. This is a separate opaque UIWindow.
    [self persistAppsScroll];
    self.page=@"settings";
    self.isOpen=NO;
    [self removePanel];
    [self.orb removeFromSuperview];self.orb=nil;
    self.previousKeyWindow=nil;
    for(UIWindow *candidate in scene.windows) {
        if(candidate.isKeyWindow && candidate!=self.window) {
            self.previousKeyWindow=candidate;
            break;
        }
    }
    [self.orbitContext.overlays setModule:@"FloatingMenu" visible:NO];
    UIWindow *settings=[[UIWindow alloc] initWithWindowScene:scene];
    settings.frame=scene.coordinateSpace.bounds;
    settings.windowLevel=UIWindowLevelNormal+90;
    settings.backgroundColor=FMThemeColor(FMColorBackground);
    settings.overrideUserInterfaceStyle=FMMenuOverride();
    FMSettingsRootController *home=[FMSettingsRootController new];
    UINavigationController *nav=[[UINavigationController alloc] initWithRootViewController:home];
    nav.navigationBar.prefersLargeTitles=YES;
    FMApplyNavigationTheme(nav);
    home.navigationItem.leftBarButtonItem=[[UIBarButtonItem alloc]
        initWithImage:[UIImage systemImageNamed:@"chevron.left"] style:UIBarButtonItemStylePlain
        target:self action:@selector(closeSettings)];
    home.navigationItem.leftBarButtonItem.accessibilityLabel=@"返回";
    settings.rootViewController=nav;
    self.settingsNavigation=nav;
    self.settingsWindow=settings;
    [settings makeKeyAndVisible];
    self.orbPreviewHost=[[UIView alloc] initWithFrame:settings.bounds];
    self.orbPreviewHost.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
    self.orbPreviewHost.userInteractionEnabled=NO;
    self.orbPreviewHost.accessibilityElementsHidden=YES;
    [settings addSubview:self.orbPreviewHost];
    [self refreshOrbPreview];
    FMLog(@"settings-open",@"navigation-window");
}
- (void)closeSettings {
    if(!self.settingsWindow) return;
    [self hideWheelPreview];
    [self hideEdgeWheelPreview];
    UIWindow *prior=self.previousKeyWindow;
    UIWindow *old=self.settingsWindow;
    UIWindowScene *scene=old.windowScene;
    [self.orbPreviewHost removeFromSuperview];self.orbPreviewHost=nil;self.dimensionsPreview=nil;
    self.settingsWindow=nil;
    self.settingsNavigation=nil;
    self.previousKeyWindow=nil;
    old.hidden=YES;
    old.rootViewController=nil;
    BOOL visible=[LCOrbitMultitask shouldShowFloatingMenu];
    [self.orbitContext.overlays setModule:@"FloatingMenu" visible:visible];
    if(prior && prior!=old && !prior.hidden) [prior makeKeyWindow];
    else {
        // Try to return keyboard status to a normal Guest window.
        for(UIWindow *candidate in scene.windows) {
            if(candidate!=self.window && candidate!=old && !candidate.hidden &&
               candidate.windowLevel<UIWindowLevelAlert) {
                [candidate makeKeyWindow]; break;
            }
        }
    }
    self.page=@"apps";
    self.isOpen=visible;
    self.apps=InstalledAppsCached();
    if(visible) { [self rememberCurrentApp]; [self loadAppsScroll]; }
    FMLog(@"settings-close",FMHostUI()?@"lc-host-foreground":@"guest-foreground");
    [self draw];
}
- (void)updateSettingsContent {
    [self refreshOrbPreview];
    self.settingsWindow.backgroundColor=FMThemeColor(FMColorBackground);
    FMApplyNavigationTheme(self.settingsNavigation);
    // Refresh all loaded pages so Back never reveals the previous palette.
    for(UIViewController *controller in self.settingsNavigation.viewControllers) {
        if(!controller.isViewLoaded) continue;
        controller.view.backgroundColor=FMThemeColor(FMColorBackground);
        if([controller isKindOfClass:FMSettingsSectionController.class])
            [(FMSettingsSectionController*)controller rebuild];
        else if([controller isKindOfClass:FMSettingsRootController.class])
            [(FMSettingsRootController*)controller rebuild];
        else if([controller isKindOfClass:FMDockSettingsController.class])
            [(FMDockSettingsController*)controller rebuild];
        else if([controller isKindOfClass:LCOrbitSharedTweaksViewController.class])
            [(LCOrbitSharedTweaksViewController*)controller
                updateBackground:FMThemeColor(FMColorBackground)
                          surface:FMThemeColor(FMColorSurface)
                             text:FMThemeColor(FMColorText)
                        secondary:FMThemeColor(FMColorSecondary)
                           accent:FMAccent()];
    }
}
- (void)populateSettingsCategory:(NSString *)category stack:(UIStackView *)s {
    // The page is being rebuilt: a wheel left over from a slider is stale.
    [self hideWheelPreview];
    [self hideEdgeWheelPreview];
    if([category isEqualToString:@"appearance"]) {
        [self section:@"日间与夜间" sub:FMHostUI()?@"仅调整悬浮菜单，不影响 LC 主界面。":@"仅调整悬浮菜单，不影响 Guest App。" in:s];
        [self appearanceModeControl:s];
        [self spacer:s size:14];
        [self section:@"显示方式" sub:nil in:s];
        [self addRow:FMSettingsNavigationRow(@"侧边栏",@"微珠形态、展开栏布局、透明度与回弹动画",nil,nil,self,@selector(openDock)) height:60 to:s];
        [self spacer:s size:16];
        [self diyPage:s];
    } else if([category isEqualToString:@"behavior"]) {
        {
            // 1.2.0：多任务开关只管「有没有后台」，不再管微珠/轮盘拉不拉得出——那归「切换手势」。
            [self section:@"多任务" sub:(@"开着：切换 App 保留其他任务，轮盘里能切回后台、弧后面垫一层预览。关着：轮盘就是纯启动器列表。子任务不需要单独启用微珠。") in:s];
            [self settingSwitch:s title:@"开启多任务" key:@"fullscreenMultitask" defaultValue:NO tag:19];
            [self spacer:s size:14];
            if(!FMHostUI()) [self note:@"多任务需要运行在 LiveContainer 本体：在 LiveContainer 设置里连点版本号 5 次进入开发者模式，开启「Load Tweaks to LiveContainer Itself」。" in:s];
        }
        // 1.1.6: the keep-alive rows were written for the old embedded sheet
        // (settingsPage:), which the navigation root never calls, so since 1.1.0
        // they were unreachable and the engine sat at its default (off). Now
        // under 多任务 — host only, like the engine.
        // 1.1.7: the length only matters once keep-alive is on, so the row only
        // exists then (the switch rebuilds this page). The watchdog is no longer
        // a choice: it costs nothing measurable and keep-alive needs it.
        if(FMHostUI()) {
            [self spacer:s size:10];
            [self section:@"后台保活" sub:@"切到后台时循环播放一段听不见的音频，让系统认为 LC 还在工作，从而不挂起多任务任务。前台完全不播。" in:s];
            [self settingSwitch:s title:@"后台保活" key:@"keepAliveEnabled" defaultValue:NO tag:28];
            if(BoolPref(@"keepAliveEnabled",NO)) {
                [self settingValueSlider:s title:@"保活时长" key:@"keepAliveMinutes" min:5 max:120 def:30 tag:29
                                  format:^NSString *(CGFloat v){return [NSString stringWithFormat:@"%.0f 分钟",v];}];
            }
        }
        [self section:@"屏幕与旋转" sub:@"开启后跟随设备自由进入横屏自适应，播放视频时可保持屏幕常亮防息屏。" in:s];
        UIView *sw1=[self switchRowWithTitle:@"左横屏自适应" key:@"unlockOrientation" defaultValue:YES tag:22];
        UIView *sw2=[self switchRowWithTitle:@"锁定禁右横屏" key:@"lockBanRightLandscape" defaultValue:YES tag:24];
        UIView *sw3=[self switchRowWithTitle:@"保持屏幕常亮" key:@"keepScreenAwake" defaultValue:NO tag:23];
        UIView *rotCard=FMCreateGroupedCard(@[sw1,sw2,sw3],16);
        if(rotCard) [s addArrangedSubview:rotCard];
        [self note:@"LiveContainer 右横屏有 BUG，默认禁止向右横屏，按需启用。" in:s];
        [self spacer:s size:14];
        [self section:@"悬浮控件" sub:nil in:s];
        UIView *hideLand=[self switchRowWithTitle:@"横屏时自动隐藏" key:@"hideOrbLandscape" defaultValue:YES tag:36];
        UIView *hideNow=[self switchRowWithTitle:@"隐藏微珠" key:@"orbHidden" defaultValue:NO tag:37];
        UIView *hideCard=FMCreateGroupedCard(@[hideLand,hideNow],16);
        if(hideCard) [s addArrangedSubview:hideCard];
        [self note:@"隐藏后点屏幕右边缘中间那一条（看不见），微珠立刻回来；转回竖屏也会自动恢复。" in:s];
        [self spacer:s size:10];
        [self settingHapticSlider:s];
        [self spacer:s size:14];
        [self section:@"应用切换" sub:nil in:s];
        UIView *sw4=[self switchRowWithTitle:@"最近打开的 App 置顶" key:@"recentAppsFirst" defaultValue:NO tag:20];
        // 启动时自动打开上次退出或使用的页面（若在 LC 主页退出则停留在主页，在子 App 退出则打开子 App）
        UIView *sw7=[self switchRowWithTitle:@"启动上次选择的页面" key:@"autoLaunchLastApp" defaultValue:NO tag:26];
        UIView *sw5=[self switchRowWithTitle:@"切换前二次确认" key:@"confirm" defaultValue:YES tag:2];
        UIView *sw6=[self switchRowWithTitle:@"显示重启按钮" key:@"showRestart" defaultValue:YES tag:3];
        UIView *appCard=FMCreateGroupedCard(@[sw4,sw7,sw5,sw6],16);
        if(appCard) [s addArrangedSubview:appCard];
        // Gesture tuning lives on the same page as the rest of the interaction
        // switches: the old embedded settings sheet carried it, but the navigation
        // settings page only rendered appearance and behaviour, so these rows were
        // unreachable.
        [self spacer:s size:14];
        [self gestureSettingsInStack:s];
    } else if([category isEqualToString:@"compatibility"]) {
        [self compatibilityPage:s];
    } else if([category isEqualToString:@"apps"]) {
        [self managePage:s];
        [self spacer:s size:20];
        [self perAppPage:s];
    } else {
        // 1.1.2: the two log-viewer pages went away in 1.1.0, but these rows still
        // pointed at their (deleted) actions, so a tap was an unrecognized selector.
        // The page now offers the same two actions as the home page's 诊断 block.
        [self section:@"诊断日志" sub:@"导出当前运行日志，或清空。" in:s];
        [self addRow:[self rowForTitle:@"导出诊断日志" icon:@"square.and.arrow.up" height:44 action:@selector(exportLogs)] height:44 to:s];
        [self addRow:[self rowForTitle:@"清空日志" icon:@"trash" height:44 action:@selector(clearLogs)] height:44 to:s];
    }
}
- (void)openDIY { [self openSettings]; }
- (void)openPerApp { [self openSettings]; }
- (void)openManage { [self openSettings]; }
- (void)backToSettings { [self openSettings]; }
- (void)backToApps { [self closeSettings]; }
- (UIView *)switchRowWithTitle:(NSString *)title key:(NSString *)key defaultValue:(BOOL)def tag:(NSInteger)tag {
    UIView *row=[UIView new];
    row.translatesAutoresizingMaskIntoConstraints=NO;
    [row.heightAnchor constraintEqualToConstant:52].active=YES;
    UILabel *l=[self label:title size:15 weight:UIFontWeightMedium];
    l.translatesAutoresizingMaskIntoConstraints=NO;
    l.adjustsFontSizeToFitWidth=YES;
    l.minimumScaleFactor=.79;
    [row addSubview:l];
    UISwitch *sw=[UISwitch new]; sw.on=BoolPref(key,def); sw.tag=tag;
    if(tag==19) sw.enabled=FMHostUI() && [[LCOrbitCore sharedCore] isModuleEnabled:@"FloatingMenu"];
    sw.translatesAutoresizingMaskIntoConstraints=NO;
    sw.onTintColor=FMSwitchGreen();
    [sw addTarget:self action:@selector(switchChanged:) forControlEvents:UIControlEventValueChanged];
    [row addSubview:sw];
    [NSLayoutConstraint activateConstraints:@[
        [l.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:16],
        [l.trailingAnchor constraintLessThanOrEqualToAnchor:sw.leadingAnchor constant:-10],
        [l.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        [sw.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-16],
        [sw.centerYAnchor constraintEqualToAnchor:row.centerYAnchor]
    ]];
    return row;
}
- (UIView *)gestureLegendRow:(NSString *)symbol title:(NSString *)title detail:(NSString *)detail {
    UIView *row=[UIView new];
    row.translatesAutoresizingMaskIntoConstraints=NO;
    [row.heightAnchor constraintEqualToConstant:42].active=YES;
    UIImageView *icon=[[UIImageView alloc] initWithImage:
        [UIImage systemImageNamed:symbol withConfiguration:
            [UIImageSymbolConfiguration configurationWithPointSize:17 weight:UIImageSymbolWeightMedium]]];
    icon.tintColor=FMAccent();
    icon.contentMode=UIViewContentModeScaleAspectFit;
    icon.translatesAutoresizingMaskIntoConstraints=NO;
    [row addSubview:icon];
    UILabel *name=[self label:title size:14 weight:UIFontWeightMedium];
    name.translatesAutoresizingMaskIntoConstraints=NO;
    [row addSubview:name];
    UILabel *desc=[self label:detail size:12 weight:UIFontWeightRegular];
    desc.textColor=FMThemeColor(FMColorSecondary);
    desc.textAlignment=NSTextAlignmentRight;
    desc.translatesAutoresizingMaskIntoConstraints=NO;
    [desc setContentHuggingPriority:250 forAxis:UILayoutConstraintAxisHorizontal];
    [row addSubview:desc];
    [NSLayoutConstraint activateConstraints:@[
        [icon.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:16],
        [icon.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        [icon.widthAnchor constraintEqualToConstant:24],
        [icon.heightAnchor constraintEqualToConstant:24],
        [name.leadingAnchor constraintEqualToAnchor:icon.trailingAnchor constant:10],
        [name.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        [desc.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-16],
        [desc.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        [desc.leadingAnchor constraintGreaterThanOrEqualToAnchor:name.trailingAnchor constant:8]
    ]];
    row.accessibilityLabel=[NSString stringWithFormat:@"%@，%@",title,detail];
    row.accessibilityTraits=UIAccessibilityTraitStaticText;
    return row;
}
// Gesture rows shared by the settings sheet and the navigation category, so
// the two pages can never drift apart again.
- (void)gestureSettingsInStack:(UIStackView *)s {
    // 1.2.0：「切换手势」三选一——系统（LC）/ 微珠 / 侧滑轮盘（去掉了自适应）。
    // 选侧滑轮盘：微珠、转盘、抽屉全部退场，图例和滑杆都换成轮盘自己的；选微珠：一切照旧。
    BOOL wheel=[self edgeWheelModeEnabled];
    [self section:@"切换手势" sub:(@"系统（LC）：多任务开着时用 LC 自带的后台切换，微珠不出现（多任务关着时和微珠一样）。微珠：屏幕边上一颗微珠。侧滑轮盘：屏幕边上一段小弧，按住往里拉出两排图标。") in:s];
    [self switchGestureRow:s];

    [self section:@"手势" sub:(wheel
        ? @"轮盘模式：只有边上那段小弧能起手，别处照常给 App 用。下面调它的图标数、图标、弧度、扁平度和回桌面的距离。"
        : @"全部手势就这四种；下面先定向内滑出不出转盘，再调转盘的应用数、大小、图标、黄弧。") in:s];
    NSArray *legend=wheel ? @[
        @[@"arrow.left",@"按住小弧往里拉",@"长出两排图标"],
        @[@"hand.draw",@"沿弧滑",@"压着的放大，松手打开"],
        @[@"arrow.left.circle",@"推过距离线松手",@"回桌面"],
        @[@"arrow.up.arrow.down",@"按住小弧上下拖",@"挪位置，松手贴边记住"],
        @[@"hand.point.up.left",@"长按小弧",@"进设置"]] : @[
        @[@"hand.tap",@"轻点",@"进后台"],
        @[@"arrow.up.arrow.down",@"上下滑",@"挪微珠，松手贴边"],
        @[@"hand.point.up.left",@"按住不动",@"震一下，松手开设置"],
        @[@"arrow.left",@"向内滑",@"出转盘，越过黄弧回桌面"]];
    NSMutableArray *legendRows=[NSMutableArray array];
    for(NSArray *item in legend)
        [legendRows addObject:[self gestureLegendRow:item[0] title:item[1] detail:item[2]]];
    UIView *legendCard=FMCreateGroupedCard(legendRows,16);
    if(legendCard) [s addArrangedSubview:legendCard];

    if(wheel) {
        [self edgeWheelSettingsRows:s];
        // 长按时长对两种手势都管用：微珠长按、小弧长按读的都是它。
        [self settingValueSlider:s title:@"长按时长" key:@"holdOpenSeconds" min:0.10 max:2.00 def:0.35 tag:46
                              format:^NSString *(CGFloat v){return [NSString stringWithFormat:@"%.2f 秒",v];}];
        return;
    }
    // 1.1.1: on = an inward swipe builds no ring and goes home on release.
    // Off = the 1.1.0 behaviour, unchanged.
    [self settingSwitch:s title:@"向内滑直接回桌面（不出转盘）" key:@"wheelDirectHome" defaultValue:NO tag:45];
    // 1.1.8: a second, larger ring of extra apps. Off = exactly the 1.1.7 wheel.
    [self settingSwitch:s title:@"第二圈应用（转盘外圈）" key:@"wheelSecondRing" defaultValue:NO tag:47];
    // 1.1.5: how long the bead must be held before the buzz, and before a release
    // opens the settings page. 0.05 s steps; the old fixed 0.35 s is the default,
    // so nothing changes until the thumb moves.
    [self settingValueSlider:s title:@"长按时长" key:@"holdOpenSeconds" min:0.10 max:2.00 def:0.35 tag:46
                          format:^NSString *(CGFloat v){return [NSString stringWithFormat:@"%.2f 秒",v];}];
    // 1.1.10: with the second ring on the thumb only caps the inner ring (the
    // apps are split between both), so the label says what the two rings hold
    // right now, e.g. "两圈 4 + 4 = 8 个"; off it is the old "N 个".
    [self settingValueSlider:s title:@"转盘应用数" key:@"wheelItemCount" min:4 max:8 def:6 tag:39
                      format:^NSString *(CGFloat v){return [self wheelCountTextForInner:(NSInteger)v];}];
    [self settingWheelSizeRow:s];
    // 1.2.2: the arc's spread and belly, right after the size they shape.
    [self settingSpreadRow:s];
    [self settingBellyRow:s];
    [self settingIconSizeRow:s];
    [self settingArcGapRow:s];
}
// 「切换手势」分段。微珠 / 侧滑轮盘在游客里也能选（这两个是模块自己的偏好，走共享配置）；
// 「系统（LC）」要写 LC 本体的多任务模式，只有 LC 主界面能选，游客里这一段灰掉。
- (void)switchGestureRow:(UIStackView *)s {
    UISegmentedControl *segment=[[UISegmentedControl alloc] initWithItems:@[@"系统（LC）",@"微珠",@"侧滑轮盘"]];
    segment.selectedSegmentIndex=[self switchGestureIndex];
    [segment setEnabled:FMHostUI() forSegmentAtIndex:0];
    segment.accessibilityLabel=@"切换手势：系统 LC、微珠或侧滑轮盘";
    [segment addTarget:self action:@selector(switchGestureChanged:) forControlEvents:UIControlEventValueChanged];
    [self addRow:segment height:38 to:s];
}
// 1.2.0：分段拨到哪：
//   0 系统（LC）→ 轮盘关、LC 多任务菜单 = 系统（多任务开着时微珠不出现，用 LC 自带的后台切换）
//   1 微珠      → 轮盘关、LC 多任务菜单 = 微珠
//   2 侧滑轮盘  → 轮盘开；多任务菜单也必须是微珠，否则多任务一开 LC 就把悬浮层整个藏掉，小弧跟着没了
- (void)switchGestureChanged:(UISegmentedControl *)segment {
    NSInteger choice=segment.selectedSegmentIndex;
    if(choice<0 || choice>2) return;
    NSString *log=[NSString stringWithFormat:@"gesture=%@",choice==2?@"edge-wheel":(choice==0?@"lc-system":@"bead")];
    if(choice==2 || choice==1) {
        // 先把多任务菜单从「系统」切走（它会让悬浮层消失），再开轮盘；反过来切回系统时先关轮盘。
        NSError *error=nil;
        if(FMHostUI() && [LCOrbitMultitask usesSystemMenu] && ![LCOrbitMultitask setUseSystemMenu:NO error:&error]) {
            segment.selectedSegmentIndex=[self switchGestureIndex];
            [self showMessage:@"无法切换手势" details:error.localizedDescription?:@"当前 LC 不支持此功能。"];
            return;
        }
        SetPref(@"railMode",@(choice==2));
    } else {
        SetPref(@"railMode",@NO);
        NSError *error=nil;
        if(FMHostUI() && ![LCOrbitMultitask usesSystemMenu] && ![LCOrbitMultitask setUseSystemMenu:YES error:&error]) {
            // 没切成系统菜单：轮盘照样关掉（微珠模式），只是多任务菜单还停在微珠那档，分段如实显示。
            segment.selectedSegmentIndex=[self switchGestureIndex];
            [self showMessage:@"无法切到系统（LC）" details:error.localizedDescription?:@"当前 LC 不支持此功能。"];
        }
    }
    FMLog(@"switch-gesture",log);
    // 页面按新手势重建（图例、滑杆整组换），小弧/微珠在设置页关掉时由 draw 换。
    [self refreshUI];
}
- (void)settingSwitch:(UIStackView*)s title:(NSString*)title key:(NSString*)key defaultValue:(BOOL)def tag:(NSInteger)tag {
    UIView *row=[self switchRowWithTitle:title key:key defaultValue:def tag:tag];
    UIView *card=FMCreateGroupedCard(@[row],16);
    if(card) [s addArrangedSubview:card];
}
// A switch can only say off or on. The slider keeps that off position at its left
// end, puts the old fixed feel in the middle and lets the right end reach twice
// the intensity. Only the release writes, so dragging does not hammer the config
// file, and the touch that lands the value previews the new strength.
- (void)settingHapticSlider:(UIStackView*)s {
    UIView *row=[UIView new];
    row.translatesAutoresizingMaskIntoConstraints=NO;
    [row.heightAnchor constraintEqualToConstant:74].active=YES;
    UILabel *title=[self label:@"触觉反馈" size:15 weight:UIFontWeightMedium];
    title.translatesAutoresizingMaskIntoConstraints=NO;
    [row addSubview:title];
    // Percent sits opposite the title, sharing its baseline so the two sizes line up.
    UILabel *pct=[self label:@"" size:12 weight:UIFontWeightMedium];
    pct.tag=1113;
    pct.textAlignment=NSTextAlignmentRight;
    pct.textColor=FMThemeColor(FMColorSecondary);
    pct.translatesAutoresizingMaskIntoConstraints=NO;
    [pct setContentHuggingPriority:1000 forAxis:UILayoutConstraintAxisHorizontal];
    [pct setContentCompressionResistancePriority:1000 forAxis:UILayoutConstraintAxisHorizontal];
    [row addSubview:pct];
    UISlider *slider=[UISlider new];
    slider.minimumValue=0;slider.maximumValue=1;
    slider.value=HapticStrength();slider.tag=113;
    slider.continuous=YES; // The percent follows the thumb; only touch-up persists.
    slider.tintColor=FMAccent();
    slider.accessibilityLabel=@"触觉反馈强度";
    slider.translatesAutoresizingMaskIntoConstraints=NO;
    [slider addTarget:self action:@selector(sliderChanged:) forControlEvents:UIControlEventValueChanged];
    // The release is what writes; dragging only updates the percent shown.
    [slider addTarget:self action:@selector(hapticSliderReleased:)
     forControlEvents:UIControlEventTouchUpInside|UIControlEventTouchUpOutside|UIControlEventTouchCancel];
    [row addSubview:slider];
    [NSLayoutConstraint activateConstraints:@[
        [title.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:16],
        [title.topAnchor constraintEqualToAnchor:row.topAnchor constant:12],
        [pct.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-16],
        [pct.firstBaselineAnchor constraintEqualToAnchor:title.firstBaselineAnchor],
        [pct.leadingAnchor constraintGreaterThanOrEqualToAnchor:title.trailingAnchor constant:8],
        [slider.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:16],
        [slider.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-16],
        [slider.topAnchor constraintEqualToAnchor:title.bottomAnchor constant:8]
    ]];
    pct.text=FMHapticPercent(slider.value);
    UIView *card=FMCreateGroupedCard(@[row],16);
    if(card) [s addArrangedSubview:card];
}
- (void)settingSlider:(UIStackView*)s title:(NSString*)title key:(NSString*)key min:(float)min max:(float)max def:(float)def tag:(NSInteger)tag {
    UILabel *l=[self label:title size:14 weight:UIFontWeightMedium];
    [s addArrangedSubview:l];
    UISlider *slider=[UISlider new];slider.minimumValue=min;slider.maximumValue=max;
    slider.value=FloatPref(key,def);slider.tag=tag;
    if(tag==112) slider.continuous=NO; // One persisted write on release, not each frame.
    slider.tintColor=FMAccent();
    [slider addTarget:self action:@selector(sliderChanged:) forControlEvents:UIControlEventValueChanged];
    [self addRow:slider height:28 to:s];
}
// A slider that shows its value as text. Gesture and keep-alive settings are
// numbers a thumb has to judge, so the row must say what the thumb picked.
- (void)settingValueSlider:(UIStackView*)s title:(NSString*)title key:(NSString*)key
                        min:(CGFloat)min max:(CGFloat)max def:(CGFloat)def tag:(NSInteger)tag
                     format:(NSString *(^)(CGFloat))format {
    UIView *row=[UIView new];
    row.translatesAutoresizingMaskIntoConstraints=NO;
    [row.heightAnchor constraintEqualToConstant:64].active=YES;
    UILabel *caption=[self label:title size:14 weight:UIFontWeightMedium];
    caption.translatesAutoresizingMaskIntoConstraints=NO;
    [row addSubview:caption];
    UILabel *value=[self label:format(FloatPref(key,def)) size:12 weight:UIFontWeightMedium];
    value.tag=1200+tag;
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
    slider.continuous=NO; // One write when the thumb lands, not on every frame.
    slider.tintColor=FMAccent();
    [slider addTarget:self action:@selector(valueSliderChanged:) forControlEvents:UIControlEventValueChanged];
    if(tag==39) {
        // The app-count slider shows the live wheel too, so every stop must
        // arrive while the thumb is still down.
        slider.continuous=YES;
        [self attachWheelPreviewToSlider:slider];
    }
    // 1.2.0：侧滑轮盘的五根滑杆同款——每一档都要在手指按着的时候就画出来。
    if(tag==50 || tag==51 || tag==52 || tag==53 || tag==54) {
        slider.continuous=YES;
        [self attachEdgeWheelPreviewToSlider:slider];
    }
    slider.translatesAutoresizingMaskIntoConstraints=NO;
    [row addSubview:slider];
    [NSLayoutConstraint activateConstraints:@[
        [caption.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:16],
        [caption.topAnchor constraintEqualToAnchor:row.topAnchor constant:10],
        [value.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-16],
        [value.firstBaselineAnchor constraintEqualToAnchor:caption.firstBaselineAnchor],
        [value.leadingAnchor constraintGreaterThanOrEqualToAnchor:caption.trailingAnchor constant:8],
        [slider.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:16],
        [slider.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-16],
        [slider.topAnchor constraintEqualToAnchor:caption.bottomAnchor constant:4]
    ]];
    UIView *card=FMCreateGroupedCard(@[row],16);
    if(card) [s addArrangedSubview:card];
}
- (NSString *)valueSliderTextForTag:(NSInteger)tag value:(CGFloat)value {
    if(tag==29) return [NSString stringWithFormat:@"%.0f 分钟",value];
    if(tag==40) return [NSString stringWithFormat:@"半径 %.0f 点",value];
    // 1.1.10: the strip sits on the outer ring while the second ring is on, so
    // the label keeps saying so while the thumb moves (the row is built with
    // that wording; this path is what rewrites it on every step).
    if(tag==43) return BoolPref(@"wheelSecondRing",NO)
        ? [NSString stringWithFormat:@"离外圈 %.0f 点",value]
        : [NSString stringWithFormat:@"离圈 %.0f 点",value];
    if(tag==44) return [self wheelIconSizeText:value];
    // 1.2.2: the spread shows the half angle both sides; the belly shows the
    // scale plus the sagitta (弦高) it works out to at the current size.
    if(tag==41) return [NSString stringWithFormat:@"±%.0f°",value];
    if(tag==42) return [self wheelBellyText:value];
    if(tag==39) return [self wheelCountTextForInner:(NSInteger)value];
    if(tag==46) return [NSString stringWithFormat:@"%.2f 秒",value];
    // 1.2.0：侧滑轮盘五根滑杆的数值文案。
    if(tag==50) return [self edgeWheelCountText:(NSInteger)value];
    if(tag==51) return [self edgeWheelIconText:value];
    if(tag==53) return [self edgeWheelFlatText:value];
    return [NSString stringWithFormat:@"%.0f 点",value];
}
- (NSString *)valueSliderKeyForTag:(NSInteger)tag {
    if(tag==39) return @"wheelItemCount";
    if(tag==40) return @"wheelRadius";
    if(tag==41) return @"wheelSpreadAngle";
    if(tag==42) return @"wheelBelly";
    if(tag==43) return @"wheelArcGap";
    if(tag==44) return @"wheelIconSize";
    if(tag==29) return @"keepAliveMinutes";
    if(tag==46) return @"holdOpenSeconds";
    if(tag==50) return @"railCount";
    if(tag==51) return @"railIconSize";
    if(tag==52) return @"wheelChord";
    if(tag==53) return @"railFlat";
    if(tag==54) return @"wheelHomeDistance";
    return nil;
}
- (void)valueSliderChanged:(UISlider*)slider {
    NSString *key=[self valueSliderKeyForTag:slider.tag];
    if(!key) return;
    // 1.1.5: the hold-length slider steps in 0.05 s; 1.1.7: keep-alive minutes
    // step in 5; 1.2.0: the edge wheel's flatness steps in 0.01; 1.2.2: the
    // wheel's belly steps in 0.05; the others stay whole points.
    CGFloat value=slider.tag==46 ? round(slider.value*20)/20
               :(slider.tag==53 ? round(slider.value*100)/100
               :(slider.tag==42 ? round(slider.value*20)/20
               :(slider.tag==29 ? round(slider.value/5)*5 : round(slider.value))));
    slider.value=value;
    UILabel *text=(UILabel *)[slider.superview viewWithTag:1200+slider.tag];
    text.text=[self valueSliderTextForTag:slider.tag value:value];
    // The wheel sliders are continuous: while the thumb is down only the
    // label and the live wheel follow, and the write waits for release.
    // 1.2.2: the spread (41) and belly (42) rows drive the same live wheel.
    if(slider.tag==39 || slider.tag==40 || slider.tag==41 || slider.tag==42
       || slider.tag==43 || slider.tag==44) {
        [self updateWheelPreviewForSlider:slider value:value];
        // Whether the icon size had to be cut depends on the ring and the app
        // count too, so its label is refreshed after any wheel slider moved.
        text.text=[self valueSliderTextForTag:slider.tag value:value];
        UILabel *iconLabel=(UILabel *)[self.settingsScreen viewWithTag:1244];
        UISlider *iconSlider=(UISlider *)[self.settingsScreen viewWithTag:44];
        if(iconLabel && slider.tag!=44 && [iconSlider isKindOfClass:UISlider.class])
            iconLabel.text=[self wheelIconSizeText:round(iconSlider.value)];
        if(slider.tracking) return;
    }
    // 1.2.0：侧滑轮盘的五根——拖的时候设置页边上的弧跟着变；松手那一下由 edgeWheelPreviewEnded: 写。
    if(slider.tag==50 || slider.tag==51 || slider.tag==52 || slider.tag==53 || slider.tag==54) {
        [self updateEdgeWheelPreviewForSlider:slider value:value];
        // 图标有没有被压小、张角多少，都看预览重排之后的几何，所以重排后再刷一次文案。
        text.text=[self valueSliderTextForTag:slider.tag value:value];
        if(slider.tracking) return;
    }
    SetPref(key,@(value));
    if(slider.tag==29) [[LCOrbitKeepAlive shared] refreshConfiguration];
    FMLog(@"gesture-setting",[NSString stringWithFormat:(slider.tag==46?@"%@=%.2f":@"%@=%.1f"),key,value]);
}
- (void)note:(NSString *)text in:(UIStackView *)stack {
    UILabel *description=[self label:text size:12 weight:UIFontWeightRegular];
    description.textColor=FMThemeColor(FMColorSecondary);
    [stack addArrangedSubview:description];
}
- (void)section:(NSString *)title sub:(NSString *)sub in:(UIStackView *)stack {
    UILabel *heading=[self label:title size:13 weight:UIFontWeightSemibold];
    heading.textColor=FMThemeColor(FMColorSecondary);
    [stack addArrangedSubview:heading];
    if(sub.length) [self note:sub in:stack];
}
- (void)settingsPage:(UIStackView*)s {
    // The page is being rebuilt: a wheel left over from a slider is stale.
    [self hideWheelPreview];
    [self section:@"显示布局" sub:nil in:s];
    [self addRow:FMSettingsNavigationRow(@"侧边栏",@"微珠形态、展开栏布局、透明度与回弹动画",nil,nil,self,@selector(openDock)) height:60 to:s];
    [self spacer:s size:8];
    [self section:@"基础交互" sub:nil in:s];
    [self settingSwitch:s title:@"最近打开的 App 置顶"
                 key:@"recentAppsFirst" defaultValue:NO tag:20];
    [self settingHapticSlider:s];
    [self settingSwitch:s title:@"切换前二次确认" key:@"confirm" defaultValue:YES tag:2];
    [self spacer:s size:10];
    [self gestureSettingsInStack:s];
    if(FMHostUI()) {
        [self spacer:s size:10];
        [self section:@"后台保活" sub:@"切到后台时循环播放一段听不见的音频，让系统认为 LC 还在工作，从而不挂起多任务任务。前台完全不播。" in:s];
        [self settingSwitch:s title:@"后台保活" key:@"keepAliveEnabled" defaultValue:NO tag:28];
        [self settingValueSlider:s title:@"保活时长" key:@"keepAliveMinutes" min:5 max:60 def:30 tag:29
                          format:^NSString *(CGFloat v){return [NSString stringWithFormat:@"%.0f 分钟",v];}];
        [self settingSwitch:s title:@"看门狗" key:@"keepAliveWatchdog" defaultValue:YES tag:30];
        [self spacer:s size:10];
        [self section:@"音乐保护" sub:@"音乐在 LC 回前台时停掉的真正原因：LC 修改版自带的 CZFKeepAlive 保活插件也会注入到游客 App 里，它在游客“回前台”时把游客自己的音频会话关掉。插件在游客 App 里会拦下这一步（常开，不用设置）。下面的开关只管 LC 本体：回前台时不去关音频会话，并把前后台音频动作记进日志。" in:s];
        [self settingSwitch:s title:@"回前台不打断音乐" key:@"audioGuardEnabled" defaultValue:YES tag:41];
        [self settingSwitch:s title:@"最小化省电保护" key:@"audioSceneGuardEnabled" defaultValue:NO tag:42];
    }
    [self spacer:s size:10];
    [self diyPage:s];
    [self spacer:s size:10];
    [self managePage:s];
    [self spacer:s size:10];
    [self perAppPage:s];
    [self spacer:s size:10];
    [self section:@"诊断" sub:nil in:s];
    [self addRow:[self rowForTitle:@"导出诊断日志" icon:@"square.and.arrow.up" height:44 action:@selector(exportLogs)] height:44 to:s];
    [self addRow:[self rowForTitle:@"清空日志" icon:@"trash" height:44 action:@selector(clearLogs)] height:44 to:s];
}

- (void)appearanceModeSegmentChanged:(UISegmentedControl *)control {
    NSInteger mode=control.selectedSegmentIndex;
    if(mode<0 || mode>2) return;
    SetPref(@"appearanceMode",@(mode));
    dispatch_async(dispatch_get_main_queue(), ^{
        UIUserInterfaceStyle style=FMMenuOverride();
        self.overlayView.overrideUserInterfaceStyle=style;
        if(self.settingsWindow) self.settingsWindow.overrideUserInterfaceStyle=style;
        [self draw];
        [self updateSettingsContent];
    });
}
- (void)appearanceModeControl:(UIStackView *)stack {
    NSArray *titles=@[@"跟随系统",@"日间模式",@"夜间模式"];
    UISegmentedControl *control=[[UISegmentedControl alloc] initWithItems:titles];
    NSInteger selected=[HostDefaults() integerForKey:Pref(@"appearanceMode")];
    control.selectedSegmentIndex=(selected>=0 && selected<=2)?selected:0;
    control.accessibilityLabel=@"日间与夜间外观模式";
    [control addTarget:self action:@selector(appearanceModeSegmentChanged:) forControlEvents:UIControlEventValueChanged];
    [self addRow:control height:38 to:stack];
}
- (void)themeColorChanged:(UIColorWell *)well {
    BOOL dark=well.tag==201;
    NSString *hex=FMHex(well.selectedColor);
    if(!hex) return;
    NSArray *before=FMSettingsPalette();
    SetPref(dark?@"accentDark":@"accentLight",hex);
    if(self.settingsWindow) {
        NSArray *after=FMSettingsPalette();
        self.settingsWindow.backgroundColor=FMThemeColor(FMColorBackground);
        FMApplyNavigationTheme(self.settingsNavigation);
        for(UIViewController *controller in self.settingsNavigation.viewControllers)
            if(controller.isViewLoaded) FMRefreshSettingsColors(controller.view,before,after);
        [self refreshOrbPreview];
    } else [self draw];
    FMLog(@"theme-color",[NSString stringWithFormat:@"%@=%@",dark?@"dark":@"light",hex]);
}
- (void)customThemeColorRow:(UIStackView *)stack title:(NSString *)title dark:(BOOL)dark {
    UIView *row=[UIView new];
    row.backgroundColor=FMThemeColor(FMColorSurface);
    row.layer.cornerRadius=13;
    UILabel *label=[self label:title size:14 weight:UIFontWeightMedium];
    label.translatesAutoresizingMaskIntoConstraints=NO;
    [row addSubview:label];
    UIColorWell *well=[UIColorWell new];
    well.translatesAutoresizingMaskIntoConstraints=NO;
    well.title=title;
    well.tag=dark?201:200;
    well.supportsAlpha=NO;
    well.selectedColor=FMAccentFor(dark);
    [well addTarget:self action:@selector(themeColorChanged:)
      forControlEvents:UIControlEventValueChanged];
    [row addSubview:well];
    [NSLayoutConstraint activateConstraints:@[
        [label.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:14],
        [label.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        [well.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-12],
        [well.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        [well.widthAnchor constraintEqualToConstant:64],
        [well.heightAnchor constraintEqualToConstant:42],
        [label.trailingAnchor constraintLessThanOrEqualToAnchor:well.leadingAnchor constant:-8]
    ]];
    if(dark) self.darkColorWell=well; else self.lightColorWell=well;
    [self addRow:row height:54 to:stack];
}
- (void)diyPage:(UIStackView*)s {
    [self section:@"自定义主题配色"
        sub:@"日间与夜间分别选择颜色，菜单会自动生成配套颜色。" in:s];
    [self customThemeColorRow:s title:@"日间主题色" dark:NO];
    [self customThemeColorRow:s title:@"夜间主题色" dark:YES];
}
- (void)openDock {
    FMDockSettingsController *controller=[FMDockSettingsController new];
    __weak typeof(self) weakSelf=self;
    controller.dockSettingsChanged=^{
        // The settings page keeps a window of its own, so the bead behind it is
        // redrawn on the next close. Rebuild it now anyway so reopening shows the
        // new shape, size and colours instead of the ones from before the edit.
        // One redraw per burst, not one per control event.
        FMManager *manager=weakSelf;
        if(!manager || manager.settingsDockRedrawScheduled) return;
        manager.settingsDockRedrawScheduled=YES;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.12*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
            manager.settingsDockRedrawScheduled=NO;
            [manager drawOrb];
            [manager applyOrbUpdateIndicator];
            [manager refreshOrbPreview];
        });
    };
    [self.settingsNavigation pushViewController:controller animated:YES];
}
// Everything the sidebar page edits, back to its default.
- (void)resetDockSettings {
    for(NSDictionary *option in FMOrbStyleOptions()) SetPref(option[@"key"],option[@"default"]);
    for(NSDictionary *option in FMMenuStyleOptions()) SetPref(option[@"key"],option[@"default"]);
    SetPref(@"orbHandleStyle",@0);SetPref(@"orbScale",@(1.0));
    SetPref(@"orbDropletPull",@NO);
    SetPref(@"idleAlpha",@(.72));SetPref(@"idleFade",@YES);
    SetPref(@"compactMode",@NO);SetPref(@"panelScale",@(1.0));
    SetPref(@"popAnimation",@0);SetPref(@"iconFrame",@NO);SetPref(@"glowLine",@YES);
    SetPref(@"blueBreathingLight",@NO);
    SetPref(@"orbGlowColor",@"#3899FF");
    SetPref(@"roundedTop",@YES);SetPref(@"previewFollowsMode",@YES);
    SetPref(@"glassTint",@(0));SetPref(@"clearGlass",@NO);
}
- (void)managePage:(UIStackView*)stack {
    BOOL hostUI=FMHostUI();
    [self section:@"应用列表" sub:hostUI?
        @"左侧圆圈收藏 · 长按整行排序 · 右侧开关控制离开 LC 自动画中画":
        @"左侧圆圈收藏 · 长按整行排序" in:stack];
    NSArray<NSDictionary*> *apps=[self visibleApps];
    NSArray<NSString *> *pins=[self favorites];
    self.manageRows=[NSMutableArray arrayWithCapacity:apps.count];
    UIStackView *group=[UIStackView new];
    group.axis=UILayoutConstraintAxisVertical;
    group.alignment=UIStackViewAlignmentFill;
    group.distribution=UIStackViewDistributionFill;
    group.spacing=0;
    group.backgroundColor=FMThemeColor(FMColorSurface);
    group.layer.cornerRadius=17;
    // Don't clip a lifted row during the full-row drag gesture.
    group.clipsToBounds=NO;
    [stack addArrangedSubview:group];
    for(NSUInteger i=0;i<apps.count;i++) {
        NSDictionary *app=apps[i];
        UIView *row=[UIView new];
        row.backgroundColor=UIColor.clearColor;
        [row.heightAnchor constraintEqualToConstant:68].active=YES;
        [group addArrangedSubview:row];
        // Selected circular control = favorite. The four-favorite limit and
        // scoped private/shared identity are handled by the existing pinApp:.
        BOOL favored=[pins containsObject:FMAppKey(app)] || [pins containsObject:app[@"path"]];
        UIButton *selection=[UIButton buttonWithType:UIButtonTypeCustom];
        selection.translatesAutoresizingMaskIntoConstraints=NO;
        UIImageSymbolConfiguration *symConfig=[UIImageSymbolConfiguration
            configurationWithPointSize:22 weight:UIImageSymbolWeightRegular];
        UIColor *iosBlue=[UIColor systemBlueColor];
        UIColor *iosGray;
        if(@available(iOS 13.0, *)) {
            iosGray=[UIColor systemGrayColor];
        } else {
            iosGray=[UIColor colorWithRed:142/255.0 green:142/255.0 blue:147/255.0 alpha:1.0];
        }
        if(favored) {
            selection.tintColor=iosBlue;
            UIImage *img=nil;
            if(@available(iOS 15.0, *)) {
                UIImageSymbolConfiguration *palette=[UIImageSymbolConfiguration
                    configurationWithPaletteColors:@[UIColor.whiteColor, iosBlue]];
                img=[UIImage systemImageNamed:@"checkmark.circle.fill"
                             withConfiguration:[symConfig configurationByApplyingConfiguration:palette]];
            } else {
                img=[[UIImage systemImageNamed:@"checkmark.circle.fill"
                             withConfiguration:symConfig] imageWithTintColor:iosBlue renderingMode:UIImageRenderingModeAlwaysOriginal];
            }
            [selection setImage:[img imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal]
                       forState:UIControlStateNormal];
        } else {
            selection.tintColor=iosGray;
            UIImage *img=[[UIImage systemImageNamed:@"circle"
                         withConfiguration:symConfig] imageWithTintColor:iosGray renderingMode:UIImageRenderingModeAlwaysOriginal];
            [selection setImage:img forState:UIControlStateNormal];
        }
        selection.accessibilityLabel=[NSString stringWithFormat:@"%@，%@",
            app[@"title"]?:@"App",favored?@"已收藏，点击取消":@"未收藏，点击收藏"];
        selection.accessibilityTraits=UIAccessibilityTraitButton|
            (favored?UIAccessibilityTraitSelected:0);
        objc_setAssociatedObject(selection,@selector(pinApp:),app,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [selection addTarget:self action:@selector(pinApp:) forControlEvents:UIControlEventTouchUpInside];
        [row addSubview:selection];
        UIView *icon=[self iconViewForApp:app size:42];
        icon.translatesAutoresizingMaskIntoConstraints=NO;
        icon.userInteractionEnabled=NO;
        [row addSubview:icon];
        UILabel *name=[self label:app[@"title"] size:15 weight:UIFontWeightMedium];
        name.translatesAutoresizingMaskIntoConstraints=NO;
        name.numberOfLines=1;
        name.lineBreakMode=NSLineBreakByTruncatingTail;
        [row addSubview:name];
        [NSLayoutConstraint activateConstraints:@[
            [selection.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:9],
            [selection.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
            [selection.widthAnchor constraintEqualToConstant:42],
            [selection.heightAnchor constraintEqualToConstant:54],
            [icon.leadingAnchor constraintEqualToAnchor:selection.trailingAnchor constant:5],
            [icon.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
            [icon.widthAnchor constraintEqualToConstant:42],
            [icon.heightAnchor constraintEqualToConstant:42],
            [name.leadingAnchor constraintEqualToAnchor:icon.trailingAnchor constant:11],
            [name.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
            [name.trailingAnchor constraintLessThanOrEqualToAnchor:row.trailingAnchor constant:-16]
        ]];
        UILongPressGestureRecognizer *drag=[[UILongPressGestureRecognizer alloc]
            initWithTarget:self action:@selector(sortDrag:)];
        drag.minimumPressDuration=.35;
        drag.cancelsTouchesInView=YES;
        [row addGestureRecognizer:drag];
        objc_setAssociatedObject(row,@selector(sortDrag:),app,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        row.accessibilityIdentifier=[@"fm.manage.row." stringByAppendingString:FMAppKey(app)];
        if(i+1<apps.count) {
            UIView *divider=[UIView new];
            divider.translatesAutoresizingMaskIntoConstraints=NO;
            divider.backgroundColor=[FMThemeColor(FMColorBorder) colorWithAlphaComponent:.38];
            [row addSubview:divider];
            [NSLayoutConstraint activateConstraints:@[
                [divider.leadingAnchor constraintEqualToAnchor:name.leadingAnchor],
                [divider.trailingAnchor constraintEqualToAnchor:row.trailingAnchor],
                [divider.bottomAnchor constraintEqualToAnchor:row.bottomAnchor],
                [divider.heightAnchor constraintEqualToConstant:.5]
            ]];
        }
        [self.manageRows addObject:row];
    }
    if(!apps.count) {
        UILabel *empty=[self label:@"暂无可管理的应用" size:14 weight:UIFontWeightRegular];
        empty.textColor=FMThemeColor(FMColorSecondary);
        empty.textAlignment=NSTextAlignmentCenter;
        [self addRow:empty height:64 to:group];
    }
    NSArray<NSString *> *missing=[self unavailableFavorites];
    if(missing.count) {
        [self spacer:stack size:12];
        [self section:@"未显示的收藏"
            sub:@"以下收藏未出现在当前应用列表中，仍保留原标识。轻触可取消收藏并释放名额。" in:stack];
        for(NSString *key in missing) {
            UIView *row=[self rowForTitle:key icon:@"star.slash" height:54 action:@selector(removeFavorite:)];
            row.accessibilityLabel=[@"取消收藏 " stringByAppendingString:key];
            objc_setAssociatedObject(row,@selector(removeFavorite:),key,OBJC_ASSOCIATION_COPY_NONATOMIC);
            [self addRow:row height:54 to:stack];
        }
    }
}

- (void)compatibilityPage:(UIStackView *)stack {
    [self section:@"应用兼容性" sub:@"默认：完整窗口由 App 自行避让；UIKit：实验性同步宿主安全区，不压缩 App 画面；物理：将窗口避开顶部，可能压缩部分内容。部分 App 需关闭任务后重启。" in:stack];
    [self spacer:stack size:10];

    // Settings is a one-off screen, not the drawer's hot path; keep the
    // uncached scan so the switches never render a stale inventory.
    NSArray<NSDictionary *> *apps=InstalledApps();
    NSMutableArray<UIView *> *rows=[NSMutableArray arrayWithCapacity:apps.count];
    for(NSDictionary *app in apps) {
        // LC's scene bundleId is the relative installation path, not CFBundleIdentifier.
        NSString *bundle=app[@"path"];
        NSString *title=app[@"title"]?:bundle?:@"App";
        UIView *row=[UIView new];
        UIView *icon=[self iconViewForApp:app size:42];
        icon.translatesAutoresizingMaskIntoConstraints=NO;
        icon.userInteractionEnabled=NO;
        [row addSubview:icon];
        UILabel *name=[self label:title size:15 weight:UIFontWeightMedium];
        name.translatesAutoresizingMaskIntoConstraints=NO;
        name.numberOfLines=1;
        name.lineBreakMode=NSLineBreakByTruncatingTail;
        [row addSubview:name];
        UISegmentedControl *mode=[[UISegmentedControl alloc] initWithItems:@[@"默认",@"UIKit",@"物理"]];
        mode.translatesAutoresizingMaskIntoConstraints=NO;
        mode.selectedSegmentIndex=[LCOrbitMultitask topInsetModeForBundle:bundle];
        mode.enabled=bundle.length>0;
        mode.accessibilityLabel=[title stringByAppendingString:@"，顶部安全区模式"];
        [mode setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        objc_setAssociatedObject(mode,@selector(guestTopInsetModeChanged:),bundle,OBJC_ASSOCIATION_COPY_NONATOMIC);
        [mode addTarget:self action:@selector(guestTopInsetModeChanged:) forControlEvents:UIControlEventValueChanged];
        [row addSubview:mode];
        [NSLayoutConstraint activateConstraints:@[
            [row.heightAnchor constraintEqualToConstant:68],
            [icon.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:15],
            [icon.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
            [icon.widthAnchor constraintEqualToConstant:42],
            [icon.heightAnchor constraintEqualToConstant:42],
            [name.leadingAnchor constraintEqualToAnchor:icon.trailingAnchor constant:11],
            [name.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
            [name.trailingAnchor constraintLessThanOrEqualToAnchor:mode.leadingAnchor constant:-8],
            [mode.widthAnchor constraintEqualToConstant:174],
            [mode.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-12],
            [mode.centerYAnchor constraintEqualToAnchor:row.centerYAnchor]
        ]];
        [rows addObject:row];
    }
    UIView *card=FMCreateGroupedCard(rows,68);
    if(card) [stack addArrangedSubview:card];
    if(!apps.count) [self note:@"暂无已安装的应用" in:stack];
}
- (void)guestTopInsetModeChanged:(UISegmentedControl *)control {
    NSString *bundle=objc_getAssociatedObject(control,@selector(guestTopInsetModeChanged:));
    if(bundle.length) [LCOrbitMultitask setTopInsetMode:control.selectedSegmentIndex forBundle:bundle];
}

- (void)perAppPage:(UIStackView*)s {
    [self section:FMHostUI()?@"LC 主界面独立设置":@"当前 App 独立设置" sub:GuestID() in:s];
    [self settingSwitch:s title:@"启用独立设置" key:[@"override." stringByAppendingString:GuestID()] defaultValue:NO tag:7];
    [self spacer:s size:4];
    [self section:@"外观与位置" sub:nil in:s];
    [self settingSlider:s title:@"当前 App 微珠透明度" key:[@"appAlpha." stringByAppendingString:GuestID()] min:.20 max:1 def:FloatPref(@"idleAlpha",.72) tag:12];
    [self settingSwitch:s title:@"双击展开（游戏防误触）" key:[@"doubleTap." stringByAppendingString:GuestID()] defaultValue:NO tag:8];
    [self spacer:s size:4];
    [self section:@"单任务切换行为" sub:nil in:s];
    [self settingSwitch:s title:@"当前 App 切换前确认" key:AppPref() defaultValue:BoolPref(@"confirm",YES) tag:4];

}
- (void)switchChanged:(UISwitch*)sw {
    if(sw.tag==19) {
        NSError *error=nil;
        if(![LCOrbitMultitask setEnabled:sw.isOn error:&error]) {
            sw.on=[LCOrbitMultitask isEnabled];
            [self showMessage:@"无法调整多任务" details:error.localizedDescription];
        }
        [self refreshUI];return;
    }
    NSString *key=nil;
    switch(sw.tag) {
        case 1:key=@"haptic";break;
        case 2:key=@"confirm";break;
        case 3:key=@"showRestart";break;
        case 7:key=[@"override." stringByAppendingString:GuestID()];break;
        case 8:key=[@"doubleTap." stringByAppendingString:GuestID()];break;
        case 20:key=@"recentAppsFirst";break;
        case 22:key=@"unlockOrientation";break;
        case 23:key=@"keepScreenAwake";break;
        case 24:key=@"lockBanRightLandscape";break;
        case 26:key=@"autoLaunchLastApp";break;
        case 27:key=@"adaptiveActivePreviewOnly";break;
        case 28:key=@"keepAliveEnabled";break;
        case 41:key=@"audioGuardEnabled";break;
        case 42:key=@"audioSceneGuardEnabled";break;
        case 36:key=@"hideOrbLandscape";break;
        case 37:key=@"orbHidden";break;
        case 45:key=@"wheelDirectHome";break;
        case 47:key=@"wheelSecondRing";break;
        case 48:key=@"railLeft";break;
        case 4:key=AppPref();break;
        default:return;
    }
    SetPref(key,@(sw.isOn));
    if(sw.tag==28) {
        [[LCOrbitKeepAlive shared] refreshConfiguration];
        FMLog(@"keep-alive",sw.isOn?@"on":@"off");
        // The 保活时长 row exists only while keep-alive is on: rebuild the page
        // in place (scroll position is kept) so the row appears or leaves now.
        [self updateSettingsContent];
    }
    if(sw.tag==36||sw.tag==37) [self draw];
    if(sw.tag==48) {
        // 换边要重建小弧：设置页开着时 draw 会早退，所以直接重建。
        [self edgeWheelRebuild];
        FMLog(@"edge-wheel",sw.isOn?@"side=left":@"side=right");
    }
    if(sw.tag==45) FMLog(@"wheel-direct-home",sw.isOn?@"on":@"off");
    if(sw.tag==47) {
        FMLog(@"wheel-second-ring",sw.isOn?@"on":@"off");
        // The 黄弧距离 hint measures from the outer ring while the second ring
        // is on: rebuild in place (scroll position kept) so the text follows.
        [self updateSettingsContent];
    }
    if(sw.tag==24) {
        FMLog(@"lock-ban-right-landscape",sw.isOn?@"on":@"off");
    }
    if(sw.tag==26) {
        FMLog(@"auto-launch-last-app",sw.isOn?@"on":@"off");
    }
    if(sw.tag==27) {
        FMLog(@"adaptive-active-preview-only",sw.isOn?@"on":@"off");
    }
    if(sw.tag==23) {
        [self syncScreenAwakeState];
        FMLog(@"keep-screen-awake",sw.isOn?@"on":@"off");
    }
    if(sw.tag==20) {
        if(sw.isOn) { self.appsScrollOffset=0; [self rememberCurrentApp]; }
        FMLog(@"recent-apps-first",sw.isOn?@"on":@"off");
    }
    if(sw.tag==3||sw.tag==7||sw.tag==8) [self draw];
}
// The per-app bead opacity slider.
- (void)sliderChanged:(UISlider*)slider {
    if(slider.tag==113) {
        // Follow the thumb so the percent tracks it, but leave the write to release.
        CGFloat strength=round(Clamp(slider.value,0,1)*20)/20; // 5% steps keep the middle a real midpoint
        ((UILabel *)[slider.superview viewWithTag:1113]).text=FMHapticPercent(strength);
        return;
    }
    if(slider.tag==112) {
        CGFloat bottomGap=round(Clamp(slider.value,0,80));
        slider.value=bottomGap;
        SetPref(@"adaptiveDockBottomGap",@(bottomGap));
        FMLog(@"adaptive-dock-position",[NSString stringWithFormat:@"bottom-gap=%.0f",bottomGap]);
        return;
    }
    if(slider.tag!=12) return;
    SetPref([@"appAlpha." stringByAppendingString:GuestID()],@(slider.value));
    [self refreshOrbPreview];
    CGFloat alpha=BoolPref([@"override." stringByAppendingString:GuestID()],NO)?
        FloatPref([@"appAlpha." stringByAppendingString:GuestID()],FloatPref(@"idleAlpha",.72)):
        FloatPref(@"idleAlpha",.72);
    self.orb.alpha=alpha;
}
// Settle the haptic strength slider: snap to the 5% grid, store it, preview it.
- (void)hapticSliderReleased:(UISlider*)slider {
    CGFloat strength=round(Clamp(slider.value,0,1)*20)/20;
    slider.value=strength;
    ((UILabel *)[slider.superview viewWithTag:1113]).text=FMHapticPercent(strength);
    FMStagePreference(@"hapticStrength",@(strength));
    // The boolean is what older builds read. Keep it in step with the slider.
    SetPref(@"haptic",@(strength>0));
    FMCommitStagedPreferences();
    FMHaptic(UIImpactFeedbackStyleLight,.40);
}
- (void)exportLogs {
    FMLog(@"diagnostics-export",@"user-requested");
    NSData *content=[LCOrbitLog dataForKind:@"runtime"];
    NSString *out=[NSTemporaryDirectory() stringByAppendingPathComponent:@"LCOrbit-Runtime.json"];
    if(![content writeToFile:out atomically:YES]) {
        [self showMessage:@"导出失败" details:@"无法准备诊断文件"];
        return;
    }
    UIViewController *presenter=self.settingsNavigation.topViewController ?: self.window.rootViewController;
    if(presenter.presentedViewController) return;
    UIActivityViewController *share=[[UIActivityViewController alloc]
        initWithActivityItems:@[[NSURL fileURLWithPath:out]] applicationActivities:nil];
    UIPopoverPresentationController *popover=share.popoverPresentationController;
    if(popover) {
        popover.sourceView=presenter.view;
        popover.sourceRect=CGRectMake(CGRectGetMidX(presenter.view.bounds), 80, 1, 1);
    }
    [presenter presentViewController:share animated:YES completion:nil];
}
- (void)clearLogs {
    UIAlertController *alert=[UIAlertController alertControllerWithTitle:@"清空诊断日志？"
        message:@"只会清除悬浮菜单日志，不影响 App 或设置。"
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"清空" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        [LCOrbitLog clearKind:@"runtime"];
    }]];
    UIViewController *presenter=self.settingsNavigation.topViewController ?: self.window.rootViewController;
    if(!presenter.presentedViewController)
        [presenter presentViewController:alert animated:YES completion:nil];
}
- (void)appendResetStyleRow:(UIStackView *)stack {
    [self appendResetRow:stack title:@"恢复默认设置" action:@selector(resetStyle)];
}
- (void)appendResetRow:(UIStackView *)stack title:(NSString *)title action:(SEL)action {
    UIView *row=[UIView new];
    row.backgroundColor=FMThemeColor(FMColorSurface);
    row.layer.cornerRadius=14;
    UIControl *button=[UIControl new];
    button.translatesAutoresizingMaskIntoConstraints=NO;
    [row addSubview:button];
    
    UIView *badge=[UIView new];
    badge.translatesAutoresizingMaskIntoConstraints=NO;
    badge.layer.cornerRadius=8;
    badge.layer.masksToBounds=YES;
    badge.backgroundColor=[UIColor colorWithRed:255/255.0 green:59/255.0 blue:48/255.0 alpha:1.0];
    [button addSubview:badge];
    
    UIImageSymbolConfiguration *config=[UIImageSymbolConfiguration configurationWithPointSize:16 weight:UIImageSymbolWeightSemibold];
    UIImage *baseImg=[UIImage systemImageNamed:@"arrow.counterclockwise" withConfiguration:config] ?: [UIImage systemImageNamed:@"arrow.counterclockwise"];
    UIImageView *symbol=[[UIImageView alloc] initWithImage:
        [baseImg imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate]];
    symbol.translatesAutoresizingMaskIntoConstraints=NO;
    symbol.tintColor=UIColor.whiteColor;
    symbol.contentMode=UIViewContentModeScaleAspectFit;
    [badge addSubview:symbol];
    
    UILabel *label=[self label:title size:15.5 weight:UIFontWeightSemibold];
    label.textColor=UIColor.systemRedColor;
    label.translatesAutoresizingMaskIntoConstraints=NO;
    [button addSubview:label];
    
    [NSLayoutConstraint activateConstraints:@[
        [button.leadingAnchor constraintEqualToAnchor:row.leadingAnchor],
        [button.trailingAnchor constraintEqualToAnchor:row.trailingAnchor],
        [button.topAnchor constraintEqualToAnchor:row.topAnchor],
        [button.bottomAnchor constraintEqualToAnchor:row.bottomAnchor],
        [badge.leadingAnchor constraintEqualToAnchor:button.leadingAnchor constant:14],
        [badge.centerYAnchor constraintEqualToAnchor:button.centerYAnchor],
        [badge.widthAnchor constraintEqualToConstant:32],
        [badge.heightAnchor constraintEqualToConstant:32],
        [symbol.centerXAnchor constraintEqualToAnchor:badge.centerXAnchor],
        [symbol.centerYAnchor constraintEqualToAnchor:badge.centerYAnchor],
        [symbol.widthAnchor constraintEqualToConstant:19],
        [symbol.heightAnchor constraintEqualToConstant:19],
        [label.leadingAnchor constraintEqualToAnchor:badge.trailingAnchor constant:12],
        [label.centerYAnchor constraintEqualToAnchor:button.centerYAnchor]
    ]];
    button.accessibilityLabel=title;
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    [self addRow:row height:60 to:stack];
}
- (void)resetStyle {
    UIViewController *top=self.settingsNavigation.topViewController?:self.settingsWindow.rootViewController;
    if(top.presentedViewController) return;
    UIAlertController *alert=[UIAlertController alertControllerWithTitle:@"恢复所有默认设置？"
        message:@"悬浮微珠、展开栏布局、透明度、主题配色及基础交互等所有设置都会恢复为初始默认值。"
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf=self;
    [alert addAction:[UIAlertAction actionWithTitle:@"恢复默认" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        [weakSelf performResetAllSettings];
    }]];
    if(top) {
        [top presentViewController:alert animated:YES completion:nil];
    } else {
        [self performResetAllSettings];
    }
}
- (void)performResetAllSettings {
    [self resetDockSettings];
    SetPref(@"showRestart",@YES);
    SetPref(@"haptic",@YES);
    FMStagePreference(@"hapticStrength",@(.5));
    FMCommitStagedPreferences();
    SetPref(@"recentAppsFirst",@NO);
    SetPref(@"wheelSecondRing",@NO);
    // 1.2.0：默认手势是微珠，侧滑轮盘关掉。
    SetPref(@"railMode",@NO);
    SetPref(@"appearanceMode",@(0));
    SetPref(@"unlockOrientation",@YES);
    SetPref(@"lockBanRightLandscape",@YES);
    for(NSString *key in @[@"accentLight",@"accentDark",@"theme",@"preferDarkIcons",@"orbWidth"]) {
        [HostDefaults() removeObjectForKey:Pref(key)];
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        UIUserInterfaceStyle skin=FMMenuOverride();
        self.overlayView.overrideUserInterfaceStyle=skin;
        if(self.settingsWindow) self.settingsWindow.overrideUserInterfaceStyle=skin;
        [self refreshUI];
    });
}

@end

