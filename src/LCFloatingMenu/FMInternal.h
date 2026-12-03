// ---------------------------------------------------------------------------
// FMInternal.h — 微珠模块内部头：FMManager 的类扩展（实例变量 + 全部方法声明）、
// 设置页控制器接口。所有 FMManager+*.m 分类与控制器文件都只 import 这一个头。
// 文件地图：
//   - LCFloatingMenu.m（核心：安装/生命周期/绘制入口/刷新/提示）
//   - FMManager+Orb.m（水滴把手：绘制、玻璃、边缘热区、淡入淡出）
//   - FMManager+Gesture.m（手势：拖动、水滴拉出、面板拖拽、长按滚动选择、排序）
//   - FMManager+Panel.m（抽屉：展开/收起动画、形变、面板构建）
//   - FMManager+Apps.m（应用：列表、收藏、隐藏、启动/切换/关闭任务）
//   - FMManager+Settings.m（设置页：行为/外观/多任务/兼容/重置/日志导出）
//   - FMManager+Wheel.m（转盘：条目、预览、尺寸设置）
//   - FMManager+UI.m（通用行/标签/堆叠工厂）
//   - FMKit.h / FMKit.m：共享 C 助手；FMSystemHooks.m：系统钩子；
//   - FMSettingsRoot.m / FMSettingsSection.m：设置首页与分页；
//   - FMDockPreview.m / FMDockSettings.m：侧栏（dock）预览与设置页；
//   - LCFloatingMenuModule.m：注册到 LCOrbit 的模块入口。
#import "FMKit.h"

// ---------------------------------------------------------------------------
// 设置页控制器接口（原 LCFloatingMenu.m 内部声明）
@interface FMSettingsRootController : UIViewController <UIDocumentPickerDelegate>
@property(nonatomic,strong) UIScrollView *contentScroll;
@property(nonatomic,assign) BOOL isImportingConfig;
- (void)rebuild;
@end
@interface FMSettingsSectionController : UIViewController
@property(nonatomic,copy) NSString *sectionKey;
@property(nonatomic,strong) UIScrollView *contentScroll;
- (instancetype)initWithSection:(NSString *)key;
- (void)rebuild;
@end
// The sidebar page: the bead, the drawer and the pop-in, with a preview.
@interface FMDockSettingsController : UIViewController
- (void)rebuild;
// Fires after any sidebar preference changes so the live bead and drawer pick it up
// without forcing the user to close and reopen the settings page.
@property(nonatomic,copy) void (^dockSettingsChanged)(void);
- (void)commitStagedSlider;
@end

// ---------------------------------------------------------------------------
// FMManager 公开接口（原 LCFloatingMenu.m 1925-2035 行）
@interface FMManager : NSObject <UIScrollViewDelegate,UIGestureRecognizerDelegate>
@property(nonatomic,strong) UIWindow *window;
@property(nonatomic,strong) UIView *overlayView;
@property(nonatomic,strong) LCOrbitContext *orbitContext;
@property(nonatomic,strong) UIButton *orb;
@property(nonatomic,strong) UIView *panel;
@property(nonatomic,assign) CGFloat panelContentScale;
@property(nonatomic,assign) CGFloat panelFooterHeight;
@property(nonatomic,assign) BOOL panelShowsHeader;
@property(nonatomic,weak) UIColorWell *lightColorWell;
@property(nonatomic,weak) UIColorWell *darkColorWell;
@property(nonatomic,strong) UIView *dismissLayer;
@property(nonatomic,strong) NSMutableArray<UIView*> *manageRows;
@property(nonatomic,weak) UIScrollView *settingsScroll;
@property(nonatomic,weak) UIScrollView *appsScroll;
@property(nonatomic,weak) UIView *appsHeaderGlass;
@property(nonatomic,copy) NSArray<UIView *> *appsHeaderTiles;
@property(nonatomic,assign) BOOL appsScrollRestorePending;
@property(nonatomic,assign) BOOL appsRefreshScheduled;
@property(nonatomic,assign) BOOL inventoryRefreshPending;
@property(nonatomic,assign) NSUInteger morphGeneration;
@property(nonatomic,assign) NSUInteger launchGeneration;
- (void)toggle;
- (void)toggleMenu:(BOOL)forceMenu;
- (void)openSettingsPresented;
- (void)closePresentedSettings;
@property(nonatomic,assign) BOOL launchPending;
@property(nonatomic,assign) BOOL launchMultitaskMode;
@property(nonatomic,assign) BOOL launchSystemMenuMode;
@property(nonatomic,strong) UIView *settingsScreen;
@property(nonatomic,assign) BOOL settingsDockRedrawScheduled;
@property(nonatomic,strong) UIWindow *settingsWindow;
@property(nonatomic,strong) UIView *orbPreviewHost;
@property(nonatomic,weak) UIView *dimensionsPreview;
@property(nonatomic,strong) UINavigationController *settingsNavigation;
@property(nonatomic,weak) UIWindow *previousKeyWindow;
@property(nonatomic,assign) UIUserInterfaceStyle lastSystemStyle;
@property(nonatomic,assign) UIUserInterfaceStyle lastMenuStyle;
@property(nonatomic,weak) UIWindowScene *appearanceScene;
@property(nonatomic,strong) id appearanceRegistration;
@property(nonatomic,assign) BOOL appearanceRefreshPending;
@property(nonatomic,assign) BOOL appearancePollScheduled;
@property(nonatomic,assign) NSUInteger appearancePollGeneration;
@property(nonatomic,assign) CGFloat settingsScrollOffset;
@property(nonatomic,assign) CGFloat appsScrollOffset;
@property(nonatomic,assign) CGFloat orbY;
@property(nonatomic,assign) BOOL left;
@property(nonatomic,assign) BOOL isOpen;
@property(nonatomic,strong) NSTimer *orbFadeTimer;
@property(nonatomic,assign) BOOL orbFaded;
@property(nonatomic,assign) CGFloat orbNormalAlpha;
@property(nonatomic,strong) id screenTouchObserver;
@property(nonatomic,weak) UIView *orbUpdateLine;
@property(nonatomic,copy) NSString *page;
@property(nonatomic,strong) NSArray<NSDictionary*> *apps;
// visibleApps sorts a copy on every call and one drawer build calls it seven
// times. Remember the last result until the inventory or the order changes.
+ (instancetype)shared;
- (void)installIfPossible;
- (void)applyOrbUpdateIndicator;
- (void)draw;
- (void)refreshSystemAppearance;
- (void)scheduleAppearanceCheck;
- (void)cancelAppearanceCheck;
- (void)cancelDropletInteraction;
- (void)detachFromScene;
- (void)observeAppearanceInScene:(UIWindowScene *)scene;
- (void)queueAppearanceRefresh;
- (void)refreshUI;
- (void)refreshAppsContent;
- (void)requestAppsRefresh;
- (void)refreshInventoryInBackground;
- (BOOL)usesAdaptiveDrawer;
- (BOOL)presentAdaptiveDrawer;
- (void)persistAppsScroll;
- (void)loadAppsScroll;
- (void)rememberCurrentApp;
- (NSArray<NSDictionary *> *)orderedAppsForMenu;
- (void)closeSettings;
- (void)populateSettingsCategory:(NSString *)category stack:(UIStackView *)stack;
- (void)compatibilityPage:(UIStackView *)stack;
- (void)updateSettingsContent;
- (void)appendResetStyleRow:(UIStackView *)stack;
- (void)launchApp:(NSDictionary *)app;
- (void)switchToApp:(NSDictionary *)app;
- (void)invalidatePendingLaunch;
- (void)showMessage:(NSString *)title details:(NSString *)detail;
- (void)showMultitaskMenuExpanded:(BOOL)expanded;
- (void)openSettingsInScene:(UIWindowScene *)scene;
- (void)syncScreenAwakeState;
- (void)checkAutoLaunchLastAppIfNeeded;
- (UIView *)switchRowWithTitle:(NSString *)title key:(NSString *)key defaultValue:(BOOL)def tag:(NSInteger)tag;
- (void)settingHapticSlider:(UIStackView *)s;
- (void)settingWheelLiveSlider:(UIStackView *)s title:(NSString *)title key:(NSString *)key
                           min:(CGFloat)min max:(CGFloat)max def:(CGFloat)def tag:(NSInteger)tag
                        format:(NSString *(^)(CGFloat))format hint:(NSString *)hintText;
- (void)settingArcGapRow:(UIStackView *)s;
- (void)settingIconSizeRow:(UIStackView *)s;
// 1.2.2: the two new wheel rows — how far the arc opens on both sides, and
// how plump the arc's belly is (1.0 = the circular arc of every older build).
- (void)settingSpreadRow:(UIStackView *)s;
- (void)settingBellyRow:(UIStackView *)s;
- (NSString *)wheelBellyText:(CGFloat)value;
- (NSString *)wheelIconSizeText:(CGFloat)value;
- (void)applyWheelSettingsTo:(LCOrbitWheel *)wheel;
- (NSString *)valueSliderKeyForTag:(NSInteger)tag;
- (void)hapticSliderReleased:(UISlider *)slider;
- (void)attachWheelPreviewToSlider:(UISlider *)slider;
- (void)wheelPreviewBegan:(UISlider *)slider;
- (void)wheelPreviewEnded:(UISlider *)slider;
- (void)showWheelPreview;
- (void)hideWheelPreview;
- (void)updateWheelPreviewForSlider:(UISlider *)slider value:(CGFloat)value;
- (CGPoint)wheelPreviewCenterInHost:(UIView *)host;
- (NSArray *)wheelItemsWithCount:(NSInteger)want;
- (NSArray *)wheelOuterPoolWithInnerCount:(NSInteger)want;
// 1.1.10: the "转盘应用数" label — with the second ring on it names the split
// the wheel would build now ("两圈 4 + 4 = 8 个"), otherwise "N 个".
- (NSString *)wheelCountTextForInner:(NSInteger)inner;
@end

// ---------------------------------------------------------------------------
// FMManager 类扩展：实例变量从 @implementation 搬到这里，分类（FMManager+*.m）才能直接访问
@interface FMManager () {
    CGPoint _panStartPoint;
    CGPoint _panOriginalCenter;
    CGRect _panOriginalOrbFrame;
    BOOL _panUsesDroplet;
    BOOL _dropletPanelPrepared;
    BOOL _drawerSlideActive;
    CGPoint _drawerSlideRestCenter;
    BOOL _panOriginalLeft;
    CGFloat _panMaxInwardDist;
    CGFloat _panMaxVerticalDist;
    BOOL _panIsRepositioning;
    BOOL _panIsInwardPull;
    BOOL _panIsEdgeSwipe;
    // A fresh swipe whose direction has not been decided yet: vertical movement
    // will move the bead, a pull toward the centre will grow the wheel.
    BOOL _panPending;
    // Press time on the bead, measured from the button's own touch-down. The
    // long-press recognizer cannot be relied on here (it never armed on device),
    // so the hold duration is also judged from this timestamp.
    NSTimeInterval _orbTouchAt;
    // Bumped on every touch-down and on every swipe/tap, so a pending one- or
    // three-second timer can tell it has been superseded.
    NSUInteger _pressGeneration;
    // Set once the bead has been held long enough and the haptic has fired; the
    // settings page itself waits for the finger to lift.
    BOOL _holdReady;
    CADisplayLink *_holdWatch;
    // 1.1.3: the finger is on the bead right now. This is the duplicate-touch
    // guard (a touch-down that arrives while the finger is still down is the
    // same press); every release path clears it, so a tap that follows a swipe
    // starts a fresh press.
    BOOL _orbTouching;
    // 1.1.4 diagnostics: when the system says the finger landed (touch.timestamp)
    // and when the hold haptic was requested, both on the CACurrentMediaTime clock.
    CFTimeInterval _holdDownAt, _holdBuzzAt;
    BOOL _wheelActive;
    NSArray *_wheelItems;
    // 1.1.8: the second ring's items (the pool the inner ring did not take).
    NSArray *_wheelOuterItems;
    // 1.1.8: the candidate pool wheelItemsWithCount: just scanned (icons
    // included), handed to wheelOuterPoolWithInnerCount: so the disk is read
    // once per wheel; cleared as soon as it is taken.
    NSDictionary *_wheelCandidatePool;
    // 1.1.10: running + idle apps from the last wheel pool scan; the settings
    // label reads it to show the two-ring split without scanning again.
    NSInteger _wheelPoolTotal;
    // The live wheel on the settings page: how many slider thumbs are down and
    // which hide request is the current one, so an old request cannot dismiss
    // a preview a newer touch has just brought back.
    NSInteger _wheelPreviewTouches;
    NSUInteger _wheelPreviewGeneration;
    NSTimeInterval _suppressToggleAt;
    BOOL _orbPokedInLandscape;
    UIView *_edgeHotspot;
    BOOL _isPanning;
    NSDictionary *_panPreferences;
    __weak UIButton *_panOrb;
    CADisplayLink *_dropletPullLink;
    CGFloat _dropletPullTarget,_dropletOffsetTarget,_dropletPullShown,_dropletOffsetShown;
    BOOL _dropletReleasePending;
    NSUInteger _dropletReleaseFrames;
    // Bead <-> drawer morph. Progress 0 is the docked bead, 1 the open drawer;
    // a finger or a spring moves it, and every transition goes through it.
    FMNotchParams _morphBead,_morphDroplet,_morphDrawer;
    CGPoint _morphRestCenter,_morphShift;
    CGFloat _morphProgress,_morphVelocity,_morphTarget,_morphTravel,_morphCommit;
    // Outline rate limiting: when the last exact outline was made, the progress it was made
    // at, how much overshoot the transform already carries, and the tick itself.
    CFTimeInterval _morphFrameAt,_morphFrameTick;
    CGFloat _morphShownT;
    CGFloat _morphBeadAlpha,_morphShadow,_morphElapsed,_panelDragStart;
    CGFloat _morphScale,_morphOmega,_morphZeta;
    CFTimeInterval _morphTick;
    CADisplayLink *_morphLink;
    BOOL _morphCompact,_morphActive,_morphDragging,_morphOpening,_morphFromBead;
    BOOL _drawDeferred,_panUsesMorph,_panelDragLive;
    BOOL _popRevealed,_popStarted;
    // Long-press scrub: a glass lens over the app list.
    UIView *_scrubLens,*_scrubLabel;
    NSArray<UIView *> *_scrubRows;
    NSArray<UIControl *> *_scrubControls;
    NSData *_scrubEdges; // Sorted row tops, followed by row bottoms, in stack coordinates.
    __weak FMAppRowsStack *_scrubStack;
    NSUInteger _scrubLayoutGeneration;
    CGRect _scrubViewport;
    CGFloat _scrubFirstMid,_scrubLastMid,_scrubHalf,_scrubStartY;
    CGPoint _scrubPoint;
    CADisplayLink *_scrubLink;
    CFTimeInterval _scrubScrollTick;
    NSInteger _scrubIndex;
    BOOL _scrubActive,_scrubCancelling;
    BOOL _hiddenAppsExpanded;
    // 侧滑轮盘（1.2.0）：边上那个小热区、它建立时的画布尺寸，以及这次拖动的意图
    // （0 还没定、1 往里拉展开、2 按住拖动挪位置）。
    UIView *_edgeWheelHandle;
    CGSize _edgeWheelBuiltSize;
    CGPoint _edgeWheelStartCenter;
    NSInteger _edgeWheelIntent;
    NSInteger _edgeWheelPreviewTouches;     // 设置页有几根手指按在轮盘滑杆上
    NSUInteger _edgeWheelPreviewGeneration; // 预览的第几代，延迟消失时用来防串
}

// ---- 分类实现的方法声明（拆分前都在同一个 @implementation 里，跨分类调用需要可见声明） ----
+ (instancetype)shared;
- (UIWindowScene *)foregroundScene;
- (void)installIfPossible;
- (void)syncScreenAwakeState;
- (void)handleOrientationOrLayoutChange;
- (void)refreshLayoutForOrientation;
- (CGFloat)orbWidth;
- (CGFloat)orbHeight;
- (CGRect)orbFrame;
- (UIView *)glass:(CGRect)frame radius:(CGFloat)radius strong:(BOOL)strong;
- (void)captureAppsScroll;
- (void)persistAppsScroll;
- (void)loadAppsScroll;
- (void)scrollViewDidScroll:(UIScrollView *)scrollView;
- (void)scrollViewDidEndDragging:(UIScrollView *)scrollView willDecelerate:(BOOL)decelerate;
- (void)scrollViewDidEndDecelerating:(UIScrollView *)scrollView;
- (void)removePanel;
- (void)applyOrbUpdateIndicator;
- (void)scheduleOrbFade;
- (void)cancelOrbFade;
- (void)fadeOrb;
- (void)screenTouched;
- (void)wakeOrb;
- (void)startHoldWatch;
- (void)stopHoldWatch;
- (void)tickHoldWatch;
- (void)clearOrbPress;
- (void)drawOrb;
- (void)installEdgeHotspot;
- (void)removeEdgeHotspot;
- (void)revealOrbFromHotspot;
- (void)holdPanel:(UILongPressGestureRecognizer *)gesture;
- (void)draw;
- (void)stopDropletPull;
- (void)cancelDropletInteraction;
- (void)updateDropletPull:(CGFloat)pull offsetY:(CGFloat)offsetY;
- (void)dropletPullFrame:(CADisplayLink *)link;
- (void)applyDropletPull:(CGFloat)pull offsetY:(CGFloat)offsetY;
- (void)restoreDropletToOriginalAnimated:(BOOL)animated;
- (void)pan:(UIPanGestureRecognizer *)g;
- (NSArray *)wheelItems;
- (void)activateWheelTask:(NSDictionary *)task;
- (void)goHomeSwipe;
- (void)announceDrawerState;
- (void)commitDrawerOpen;
- (void)commitDrawerClose;
- (void)toggle;
- (BOOL)prepareDrawerMorph;
- (void)applyMorphProgress:(CGFloat)progress;
- (void)popContent:(BOOL)reveal;
- (void)prepareDropletDrawer;
- (void)openDrawerFromDroplet;
- (BOOL)beginDrawerDragFromBead;
- (void)setDrawerContentsHidden:(BOOL)hidden inPanel:(UIView *)panel;
- (void)slideDropletDrawerOpen;
- (void)morphDrawerOpen:(BOOL)open;
- (void)settleDrawerMorphOpen:(BOOL)open velocity:(CGFloat)velocity;
- (void)morphFrame:(CADisplayLink *)link;
- (void)endDrawerMorph;
- (void)finishDrawerMorph;
- (void)completeDrawerMorphNow;
- (void)abortDrawerMorph;
- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gestureRecognizer;
- (void)panelPan:(UIPanGestureRecognizer *)g;
- (UIControl *)switchControlIn:(UIView *)view;
- (NSArray<UIView *> *)scrubRowsWithControls:(NSArray<UIControl *> **)controls;
- (NSUInteger)scrubRowIndexAtPoint:(CGPoint)point;
- (NSUInteger)scrubRowIndexAtPoint:(CGPoint)point rows:(NSArray<UIView *> *)rows;
- (UIView *)scrubLensWithFrame:(CGRect)frame;
- (void)updateScrubLabel;
- (void)scrubFocus:(NSInteger)index previous:(NSInteger)previous;
- (void)beginScrub:(UILongPressGestureRecognizer *)g;
- (void)scrubMeasure;
- (NSInteger)scrubIndexAtLensY:(CGFloat)y;
- (void)refreshScrub;
- (void)moveScrub:(UILongPressGestureRecognizer *)g;
- (void)scrubScrollRangeLow:(CGFloat *)low high:(CGFloat *)high;
- (CGFloat)scrubAutoScrollSpeed;
- (void)updateScrubAutoScroll;
- (void)scrubScrollFrame:(CADisplayLink *)link;
- (void)endScrubAnimated:(BOOL)animated;
- (void)finishScrub:(BOOL)commit;
- (void)scrubPress:(UILongPressGestureRecognizer *)g;
- (UILabel *)label:(NSString *)text size:(CGFloat)size weight:(UIFontWeight)weight;
- (UIView *)rowForTitle:(NSString *)title icon:(NSString *)icon height:(CGFloat)height action:(SEL)action;
- (UIView *)iconViewForApp:(NSDictionary*)app size:(CGFloat)size;
- (void)toggleAppHide:(NSDictionary *)app;
- (void)appIconHold:(UILongPressGestureRecognizer *)g;
- (CGFloat)taskCloseSize;
- (CGFloat)appRowHeight;
- (UIView *)appRow:(NSDictionary *)app;
- (UIStackView *)stack;
- (UIStackView *)stackOfClass:(Class)stackClass;
- (void)spacer:(UIStackView *)stack size:(CGFloat)height;
- (void)addRow:(UIView *)row height:(CGFloat)height to:(UIStackView *)stack;
- (CGFloat)menuHeadroom:(BOOL)compact;
- (CGFloat)menuHeaderDepth;
- (void)buildPanel;
- (void)header:(UIStackView *)stack title:(NSString *)title sub:(NSString *)sub;
- (NSArray<NSDictionary*> *)visibleApps;
- (void)rememberCurrentApp;
- (NSArray<NSDictionary *> *)orderedAppsForMenu;
- (NSArray<NSString*> *)favorites;
- (NSArray<NSString*> *)unavailableFavorites;
- (void)appPage:(UIStackView *)stack;
- (void)buildAppHeader:(UIView *)glass;
- (void)toggleHiddenAppsExpansion;
- (UIView *)compactHiddenAppsStackView:(NSArray<NSDictionary *> *)hiddenApps;
- (UIView *)compactHiddenCollapseBarWithCount:(NSUInteger)count;
- (UIView *)standardHiddenAppsStackView:(NSArray<NSDictionary *> *)hiddenApps;
- (UIView *)standardHiddenCollapseBarWithCount:(NSUInteger)count;
- (NSArray<NSDictionary *> *)pinnedApps;
- (void)buildAppFooter:(UIView *)glass;
- (void)refreshUI;
- (void)refreshInventoryInBackground;
- (void)refreshAppsContent;
- (void)requestAppsRefresh;
- (void)holdHomeButton:(UILongPressGestureRecognizer *)gesture;
- (void)openSettings;
- (void)openSettingsPresented;
- (void)closePresentedSettings;
- (void)closeSettings;
- (UIView *)orbPreviewWithFrame:(CGRect)frame left:(BOOL)left;
- (void)refreshOrbPreview;
- (void)updateSettingsContent;
- (void)queueAppearanceRefresh;
- (void)refreshSystemAppearance;
- (void)cancelAppearanceCheck;
- (void)scheduleAppearanceCheck;
- (void)detachFromScene;
- (void)openDIY;
- (void)openPerApp;
- (void)openManage;
- (void)backToSettings;
- (void)backToApps;
- (UIView *)gestureLegendRow:(NSString *)symbol title:(NSString *)title detail:(NSString *)detail;
- (void)gestureSettingsInStack:(UIStackView *)s;
- (void)settingWheelLiveSlider:(UIStackView *)s title:(NSString *)title key:(NSString *)key min:(CGFloat)min max:(CGFloat)max def:(CGFloat)def tag:(NSInteger)tag format:(NSString *(^)(CGFloat))format hint:(NSString *)hintText;
- (void)settingWheelSizeRow:(UIStackView *)s;
- (void)settingSwitch:(UIStackView*)s title:(NSString*)title key:(NSString*)key defaultValue:(BOOL)def tag:(NSInteger)tag;
- (void)settingSlider:(UIStackView*)s title:(NSString*)title key:(NSString*)key min:(float)min max:(float)max def:(float)def tag:(NSInteger)tag;
- (void)settingValueSlider:(UIStackView*)s title:(NSString*)title key:(NSString*)key min:(CGFloat)min max:(CGFloat)max def:(CGFloat)def tag:(NSInteger)tag format:(NSString *(^)(CGFloat))format;
- (NSString *)valueSliderTextForTag:(NSInteger)tag value:(CGFloat)value;
- (void)valueSliderChanged:(UISlider*)slider;
- (void)showWheelPreview;
- (void)hideWheelPreview;
- (void)note:(NSString *)text in:(UIStackView *)stack;
- (void)section:(NSString *)title sub:(NSString *)sub in:(UIStackView *)stack;
- (void)settingsPage:(UIStackView*)s;
- (void)appearanceModeSegmentChanged:(UISegmentedControl *)control;
- (void)appearanceModeControl:(UIStackView *)stack;
- (void)themeColorChanged:(UIColorWell *)well;
- (void)customThemeColorRow:(UIStackView *)stack title:(NSString *)title dark:(BOOL)dark;
- (void)diyPage:(UIStackView*)s;
- (void)openDock;
- (void)resetDockSettings;
- (void)pinApp:(UIControl *)button;
- (void)removeFavorite:(UIControl *)button;
- (void)promoteApp:(UIControl *)button;
- (void)sortDrag:(UILongPressGestureRecognizer *)gesture;
- (void)managePage:(UIStackView*)stack;
- (void)guestTopInsetModeChanged:(UISegmentedControl *)control;
- (void)perAppPage:(UIStackView*)s;
// 1.2.0：「切换手势」三选一（系统 LC / 微珠 / 侧滑轮盘），替代原「多任务切换模式」分段。
- (void)switchGestureRow:(UIStackView *)s;
- (void)switchGestureChanged:(UISegmentedControl *)segment;
- (void)switchChanged:(UISwitch*)sw;
- (void)sliderChanged:(UISlider*)slider;
- (void)exportLogs;
- (void)clearLogs;
- (void)appendResetRow:(UIStackView *)stack title:(NSString *)title action:(SEL)action;
- (void)resetStyle;
- (void)performResetAllSettings;
- (void)invalidatePendingLaunch;
- (void)launchPath:(NSString *)path uuid:(NSString *)uuid;
- (void)checkAutoLaunchLastAppIfNeeded;
- (void)confirmTitle:(NSString*)title action:(void(^)(void))action;
- (void)confirmTitle:(NSString *)title action:(void (^)(void))action cancellation:(void (^)(void))cancel;
- (void)openBuiltinSideStore;
- (void)compactReturnHome;
- (BOOL)usesAdaptiveDrawer;
- (BOOL)presentAdaptiveDrawer;
- (void)goHome;
// 侧滑轮盘
- (BOOL)edgeWheelModeEnabled;
- (void)drawEdgeWheelHandle;
- (void)teardownEdgeWheel;
- (void)edgeWheelPan:(UIPanGestureRecognizer *)g;
- (void)edgeWheelHold:(UILongPressGestureRecognizer *)g;
- (NSArray *)edgeWheelItemsWithConfig:(FMEdgeWheelConfig)config;
- (NSArray *)edgeWheelBackdropTasks;
- (void)edgeWheelRebuild;
- (void)edgeWheelRefreshLive;
- (void)edgeWheelSettingsRows:(UIStackView *)s;
// 1.2.1：弧后预览固定卡片堆叠，「后台显示形式」那行开关拆掉了（edgeWheelBackdropRow / edgeWheelBackdropChanged 已删）。
- (NSString *)edgeWheelFlatText:(CGFloat)value;
- (NSString *)edgeWheelIconText:(CGFloat)value;
- (NSString *)edgeWheelCountText:(NSInteger)inner;
- (void)attachEdgeWheelPreviewToSlider:(UISlider *)slider;
- (void)showEdgeWheelPreview;
- (void)updateEdgeWheelPreviewForSlider:(UISlider *)slider value:(CGFloat)value;
- (void)hideEdgeWheelPreview;
- (NSInteger)switchGestureIndex;
// 转盘的候选池（后台在跑的 + 能启动的），侧滑轮盘的条目也从这里拿。
- (NSDictionary *)wheelCandidates;
- (void)closeApp:(NSDictionary *)app sender:(UIControl *)sender collapse:(BOOL)collapse;
- (void)closeTaskFromButton:(UIControl *)sender;
- (void)closePictureInPicture;
- (void)closeMultitaskGuest;
- (void)restart;
- (void)switchFromRow:(UIControl *)sender;
@end

// ---------------------------------------------------------------------------
// FMDockSettingsController 类扩展（侧栏设置页私有属性）
@interface FMDockSettingsController ()
@property(nonatomic,strong) FMDockPreviewView *preview;
@property(nonatomic,strong) UISegmentedControl *stateControl;
@property(nonatomic,strong) UIScrollView *scroll;
@property(nonatomic,strong) UIStackView *stack;
@property(nonatomic,strong) NSLayoutConstraint *previewHeight;
@property(nonatomic,strong) NSMutableArray<NSDictionary *> *bodyRows;
@property(nonatomic,strong) NSMutableArray<UIStackView *> *groupStacks;
@property(nonatomic,strong) NSMutableArray<UIImageView *> *chevrons;
@property(nonatomic,strong) NSMutableArray<UIControl *> *headers;
@property(nonatomic,strong) UILabel *handleNote;
@property(nonatomic,weak) CAGradientLayer *backdrop;
@property(nonatomic,assign) NSInteger openGroup;
@end

