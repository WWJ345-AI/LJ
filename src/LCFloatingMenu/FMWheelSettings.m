// FMWheelSettings.m — 轮盘设置子页：真轮盘预览钉顶 + 四组手风琴（一次展开一组）。
// 结构与微珠侧边栏（FMDockSettings）对称：外观页只留一行动航行进来，
// 形状/把手/淡化/行为全部收进本页，解决外观页 22 行翻不过来的问题。
// 滑杆实时预览复用 FMManager 现有机制（attachWheelPreviewToSlider /
// updateWheelPreviewForSlider），进页即亮一次真轮盘当预览底图。
#import "FMInternal.h"

typedef NS_ENUM(NSInteger, FMWheelGroup) {
    FMWheelGroupHandle,    // 把手样式：凸出宽度/长度/透明度
    FMWheelGroupFade,      // 停手自动淡化：开关 + 秒数 + 淡化透明度
    FMWheelGroupShape,     // 转盘形状：伸展/张开/鼓度/图标大小/黄弧距离
    FMWheelGroupBehavior,  // 转盘行为：应用数/第二圈/向内拉回桌面/显示形式
    FMWheelGroupCount
};

@interface FMWheelSettingsController () <UIScrollViewDelegate>
@property(nonatomic,strong) UIScrollView *scroll;
@property(nonatomic,strong) UIStackView *stack;
@property(nonatomic,strong) NSMutableArray<NSDictionary *> *bodyRows;
@property(nonatomic,strong) NSMutableArray<UIStackView *> *groupStacks;
@property(nonatomic,strong) NSMutableArray<UIImageView *> *chevrons;
@property(nonatomic,strong) NSMutableArray<UIControl *> *headers;
@property(nonatomic,assign) NSInteger openGroup;
// v1.3.7: 把手样式实时预览——把手画在预览卡片里，滑杆拖动时按当前值重建。
@property(nonatomic,strong) UIView *handlePreviewHost;
@end

@implementation FMWheelSettingsController

- (void)viewDidLoad {
    [super viewDidLoad];
    // v1.3.6 修复：1.3.4/1.3.5 里这四个数组从未初始化——addObject: 全发给 nil，
    // 分组行没被记录、applyVisibility 无行可加，分组永远打不开。
    if(!self.bodyRows) self.bodyRows=[NSMutableArray array];
    if(!self.groupStacks) self.groupStacks=[NSMutableArray array];
    if(!self.chevrons) self.chevrons=[NSMutableArray array];
    if(!self.headers) self.headers=[NSMutableArray array];
    self.title=@"轮盘设置";
    self.view.backgroundColor=FMThemeColor(FMColorBackground);
    if(@available(iOS 11.0,*))
        self.navigationItem.largeTitleDisplayMode=UINavigationItemLargeTitleDisplayModeNever;
    UIScrollView *scroll=[UIScrollView new];
    scroll.translatesAutoresizingMaskIntoConstraints=NO;
    scroll.backgroundColor=UIColor.clearColor;
    scroll.alwaysBounceVertical=YES;
    scroll.showsVerticalScrollIndicator=YES;
    [self.view addSubview:scroll];
    [NSLayoutConstraint activateConstraints:@[
        [scroll.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [scroll.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor]
    ]];
    self.scroll=scroll;
    [self rebuild];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    // v1.3.6 修复：1.3.4/1.3.5 的进页主动预览已整个删除——轮盘画在设置窗口
    // 最上层，一进页就亮会盖住分组行，选项没法点。现在预览只在拖动滑杆时
    // 出现（attachWheelPreviewToSlider 的老机制：拖时实时出、松手 1.5 秒收）。
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [[FMManager shared] hideWheelPreview];
}

- (void)rebuild {
    if(!self.isViewLoaded) return;
    self.view.backgroundColor=FMThemeColor(FMColorBackground);
    UIScrollView *scroll=self.scroll;
    CGFloat offset=scroll.contentOffset.y;
    [self.stack removeFromSuperview];
    [self.bodyRows removeAllObjects];
    [self.groupStacks removeAllObjects];
    [self.chevrons removeAllObjects];
    [self.headers removeAllObjects];
    UIStackView *stack=[UIStackView new];
    stack.axis=UILayoutConstraintAxisVertical;
    stack.spacing=12;
    stack.translatesAutoresizingMaskIntoConstraints=NO;
    [scroll addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [stack.leadingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.leadingAnchor constant:16],
        [stack.trailingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.trailingAnchor constant:-16],
        [stack.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor constant:16],
        [stack.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor constant:-32],
        [stack.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-32]
    ]];
    self.stack=stack;
    FMManager *manager=[FMManager shared];
    [manager section:@"预览" sub:@"展开分组拖动里面的滑杆，屏幕上的真轮盘实时跟着变；松手后约一秒半自动收起。" in:stack];
    for(NSInteger group=0;group<FMWheelGroupCount;group++) [self addGroup:(FMWheelGroup)group];
    [self applyVisibilityAnimated:NO];
    dispatch_async(dispatch_get_main_queue(),^{
        if(self.scroll!=scroll || !scroll.window) return;
        [scroll layoutIfNeeded];
        CGFloat maxY=MAX(0,scroll.contentSize.height-scroll.bounds.size.height);
        [scroll setContentOffset:CGPointMake(0,MIN(offset,maxY)) animated:NO];
    });
}

// ---- rows

- (UIControl *)headerForGroup:(FMWheelGroup)group {
    NSArray<NSString *> *titles=@[@"把手样式",@"停手自动淡化",@"转盘形状",@"转盘行为"];
    NSArray<NSString *> *symbols=@[@"capsule.portrait",@"circle.lefthalf.filled",@"circle.dotted",@"hand.tap"];
    UIControl *row=[UIControl new];
    row.tag=group;
    UIImageSymbolConfiguration *regular=[UIImageSymbolConfiguration configurationWithPointSize:17 weight:UIImageSymbolWeightRegular];
    UIImageSymbolConfiguration *small=[UIImageSymbolConfiguration configurationWithPointSize:13 weight:UIImageSymbolWeightSemibold];
    UIImageView *icon=[[UIImageView alloc] initWithImage:[UIImage systemImageNamed:symbols[group] withConfiguration:regular]];
    icon.tintColor=FMThemeColor(FMColorText);
    icon.contentMode=UIViewContentModeScaleAspectFit;
    UILabel *title=FMDockLabelWithWeight(titles[group],16,UIFontWeightSemibold,FMThemeColor(FMColorText));
    UIImageView *chevron=[[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.right" withConfiguration:small]];
    chevron.tintColor=FMThemeColor(FMColorSecondary);
    for(UIView *view in @[icon,title,chevron]) {
        view.translatesAutoresizingMaskIntoConstraints=NO;
        view.userInteractionEnabled=NO;
        [row addSubview:view];
    }
    [NSLayoutConstraint activateConstraints:@[
        [row.heightAnchor constraintEqualToConstant:52],
        [icon.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:20],
        [icon.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        [icon.widthAnchor constraintEqualToConstant:26],
        [title.leadingAnchor constraintEqualToAnchor:icon.trailingAnchor constant:10],
        [title.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        [title.trailingAnchor constraintLessThanOrEqualToAnchor:chevron.leadingAnchor constant:-8],
        [chevron.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-20],
        [chevron.centerYAnchor constraintEqualToAnchor:row.centerYAnchor]
    ]];
    row.accessibilityLabel=titles[group];
    row.accessibilityTraits=UIAccessibilityTraitButton;
    [row addTarget:self action:@selector(headerTapped:) forControlEvents:UIControlEventTouchUpInside];
    [self.chevrons addObject:chevron];
    [self.headers addObject:row];
    return row;
}

// Rows are recorded in order and go into their group's stack only while that
// group is open (see applyVisibilityAnimated:).
- (void)add:(UIView *)row to:(UIStackView *)rows group:(FMWheelGroup)group {
    [self.bodyRows addObject:@{@"view":row,@"stack":rows,@"group":@(group)}];
}

// ---- groups

- (void)addGroup:(FMWheelGroup)group {
    UIStackView *rows=[UIStackView new];
    rows.axis=UILayoutConstraintAxisVertical;
    [rows addArrangedSubview:[self headerForGroup:group]];
    [self.groupStacks addObject:rows];
    [self.stack addArrangedSubview:rows];
    FMManager *manager=[FMManager shared];
    switch(group) {
        case FMWheelGroupHandle: [self addHandleRows:rows manager:manager]; break;
        case FMWheelGroupFade: [self addFadeRows:rows manager:manager]; break;
        case FMWheelGroupShape: [self addShapeRows:rows manager:manager]; break;
        case FMWheelGroupBehavior: [self addBehaviorRows:rows manager:manager]; break;
        default: break;
    }
}

// 把手样式：v1.3.7 加实时预览卡片（真实把手同款画法），三滑杆拖动时
// 预览当场变形/变透明（不等松手）；松手才写入偏好。凸出宽度/长度/透明度。
- (void)addHandleRows:(UIStackView *)rows manager:(FMManager *)manager {
    // 预览卡片：卡片当「屏幕」，把手按当前设置画在中间。拖滑杆时实时重建。
    UIView *previewHost=[UIView new];
    previewHost.translatesAutoresizingMaskIntoConstraints=NO;
    [previewHost.heightAnchor constraintEqualToConstant:96].active=YES;
    previewHost.backgroundColor=FMThemeColor(FMColorSurface);
    previewHost.layer.cornerRadius=12;
    previewHost.layer.masksToBounds=YES;
    previewHost.clipsToBounds=YES;
    self.handlePreviewHost=previewHost;
    [self add:previewHost to:rows group:FMWheelGroupHandle];
    [self add:[self handleRow:manager title:@"凸出宽度" key:@"edgeHandleReach" min:14 max:34 def:22 tag:55
                        format:^NSString *(CGFloat v){return [NSString stringWithFormat:@"%.0f 点",v];}]
        to:rows group:FMWheelGroupHandle];
    [self add:[self handleRow:manager title:@"长度" key:@"edgeHandleLength" min:40 max:120 def:56 tag:56
                        format:^NSString *(CGFloat v){return [NSString stringWithFormat:@"%.0f 点",v];}]
        to:rows group:FMWheelGroupHandle];
    [self add:[self handleRow:manager title:@"透明度" key:@"edgeHandleAlpha" min:0.20 max:1.00 def:0.50 tag:57
                        format:^NSString *(CGFloat v){return [NSString stringWithFormat:@"%.0f%%",v*100];}]
        to:rows group:FMWheelGroupHandle];
}

// 预览刷新：按三个滑杆的当前显示值（拖动中未写入的值也生效）重建把手。
// value 参数 -1 表示「没有实时值，读已存偏好」。
- (void)refreshHandlePreviewWithTag:(NSInteger)tag value:(CGFloat)value {
    UIView *host=self.handlePreviewHost;
    if(!host) return;
    FMManager *manager=[FMManager shared];
    CGFloat reach=Clamp(FloatPref(@"edgeHandleReach",22),14,34);
    CGFloat length=Clamp(FloatPref(@"edgeHandleLength",56),40,120);
    CGFloat alpha=Clamp(FloatPref(@"edgeHandleAlpha",.5),.2,1);
    if(tag==55) reach=Clamp(value,14,34);
    else if(tag==56) length=Clamp(value,40,120);
    else if(tag==57) alpha=Clamp(value,.2,1);
    [manager buildEdgeHandlePreviewInView:host reach:reach length:length alpha:alpha];
}

// 停手自动淡化：开关 + 秒数 + 淡化透明度（三行整组搬入，不合行）。
- (void)addFadeRows:(UIStackView *)rows manager:(FMManager *)manager {
    [self add:[self switchRow:manager title:@"停手自动淡化" key:@"edgeHandleAutoFade" def:YES tag:58]
        to:rows group:FMWheelGroupFade];
    if(BoolPref(@"edgeHandleAutoFade",YES)) {
        // v1.3.6: 滑杆范围按反馈改短/放全——秒数 1-10（原 3-30 太长），
        // 透明度 0-100%（原 0-60）。
        [self add:[self valueRow:manager title:@"停手多久淡化" key:@"edgeHandleFadeDelay" min:1 max:10 def:3 tag:59
                            format:^NSString *(CGFloat v){return [NSString stringWithFormat:@"%.0f 秒",v];}]
            to:rows group:FMWheelGroupFade];
        [self add:[self valueRow:manager title:@"淡化后的透明度" key:@"edgeHandleFadedAlpha" min:0 max:1 def:0.30 tag:60
                            format:^NSString *(CGFloat v){return [NSString stringWithFormat:@"%.0f%%",v*100];}]
            to:rows group:FMWheelGroupFade];
    }
}

// 转盘形状：五滑杆带实时预览（伸展/张开/鼓度/图标大小/黄弧距离）。
- (void)addShapeRows:(UIStackView *)rows manager:(FMManager *)manager {
    NSDictionary *shape=[manager wheelShapeValues];
    [self add:[self wheelRow:manager title:@"伸展距离" key:@"wheelReach" min:60 max:260
                          def:[shape[@"reach"] doubleValue] tag:40
                       format:^NSString *(CGFloat v){return [NSString stringWithFormat:@"%.0f 点",v];}
                          hint:@"按住拖动，转盘实时伸远收近；张开的宽度和弧的鼓度不变"]
        to:rows group:FMWheelGroupShape];
    [self add:[self wheelRow:manager title:@"张开宽度" key:@"wheelSpan" min:80 max:520
                          def:[shape[@"span"] doubleValue] tag:41
                       format:^NSString *(CGFloat v){return [NSString stringWithFormat:@"%.0f 点",v];}
                          hint:@"按住拖动，两边图标实时上下张开收拢；伸出的距离和鼓度不变"]
        to:rows group:FMWheelGroupShape];
    [self add:[self wheelRow:manager title:@"弧的鼓度" key:@"wheelBulge" min:6 max:220
                          def:[shape[@"bulge"] doubleValue] tag:42
                       format:^NSString *(CGFloat v){return [manager wheelBulgeText:v];}
                          hint:@"按住拖动，弧中间实时鼓起压平；到伸展距离就是半圆（最胖）"]
        to:rows group:FMWheelGroupShape];
    [self add:[self wheelRow:manager title:@"图标大小" key:@"wheelIconSize" min:0 max:64 def:0 tag:44
                       format:^NSString *(CGFloat v){return [manager wheelIconSizeText:v];}
                          hint:@"最左边是跟随转盘；往右是固定点数，圆弧不变、只有图标变。放不下时自动停在最大值"]
        to:rows group:FMWheelGroupShape];
    [self add:[self wheelRow:manager title:@"黄弧距离" key:@"wheelArcGap" min:20 max:110 def:48 tag:43
                       format:^NSString *(CGFloat v){return [NSString stringWithFormat:@"离圈 %.0f 点",v];}
                          hint:@"按住拖动，屏幕上的黄弧会跟着内外移动；数值越小越贴近图标"]
        to:rows group:FMWheelGroupShape];
}

// 转盘行为：应用数/第二圈开关+数量/向内拉回桌面/显示形式。
- (void)addBehaviorRows:(UIStackView *)rows manager:(FMManager *)manager {
    [self add:[self valueRow:manager title:@"轮盘应用数" key:@"wheelItemCount" min:4 max:8 def:6 tag:39
                        format:^NSString *(CGFloat v){return [NSString stringWithFormat:@"%.0f 个",v];}]
        to:rows group:FMWheelGroupBehavior];
    [self add:[self switchRow:manager title:@"第二圈应用（更多应用上外圈）" key:@"wheelOuterEnabled" def:YES tag:61]
        to:rows group:FMWheelGroupBehavior];
    if(BoolPref(@"wheelOuterEnabled",YES)) {
        [self add:[self valueRow:manager title:@"第二圈应用数" key:@"wheelOuterCount" min:6 max:14 def:10 tag:62
                            format:^NSString *(CGFloat v){return [NSString stringWithFormat:@"%.0f 个（至少比内圈多 2）",v];}]
            to:rows group:FMWheelGroupBehavior];
    }
    [self add:[self switchRow:manager title:@"向内拉直接回桌面（不出转盘）" key:@"wheelDirectHome" def:NO tag:45]
        to:rows group:FMWheelGroupBehavior];
    if(FMHostUI() && [LCOrbitMultitask isEnabled]) {
        UISegmentedControl *presentation=[[UISegmentedControl alloc] initWithItems:@[@"iPhone",@"iPad"]];
        presentation.selectedSegmentIndex=[LCOrbitMultitask taskSwitcherPresentation];
        presentation.accessibilityLabel=@"任务呈现方式";
        [presentation addTarget:manager action:@selector(multitaskPresentationChanged:)
          forControlEvents:UIControlEventValueChanged];
        UIView *holder=[UIView new];
        holder.translatesAutoresizingMaskIntoConstraints=NO;
        [holder.heightAnchor constraintEqualToConstant:60].active=YES;
        [holder addSubview:presentation];
        [NSLayoutConstraint activateConstraints:@[
            [presentation.leadingAnchor constraintEqualToAnchor:holder.leadingAnchor constant:16],
            [presentation.trailingAnchor constraintEqualToAnchor:holder.trailingAnchor constant:-16],
            [presentation.centerYAnchor constraintEqualToAnchor:holder.centerYAnchor]
        ]];
        [self add:holder to:rows group:FMWheelGroupBehavior];
    }
}

// ---- row builders (thin wrappers over FMManager's, wrapped in a card)

- (UIView *)valueRow:(FMManager *)manager title:(NSString *)title key:(NSString *)key
                  min:(CGFloat)min max:(CGFloat)max def:(CGFloat)def tag:(NSInteger)tag
               format:(NSString *(^)(CGFloat))format {
    UIStackView *s=[UIStackView new];
    s.axis=UILayoutConstraintAxisVertical;
    s.alignment=UIStackViewAlignmentFill;
    [manager settingValueSlider:s title:title key:key min:min max:max def:def tag:tag format:format];
    return s.arrangedSubviews.count?s.arrangedSubviews.lastObject:[UIView new];
}

// v1.3.7: 把手样式专用行——和 valueRow 同一底座（manager 的 settingValueSlider），
// 但滑杆改成 continuous 且把拖动事件转给本页：拖动中实时刷新预览（值暂不写），
// 松手调回 manager 的 valueSliderChanged: 落值（此时 tracking 已结束，走完整的
// 取整 → 写偏好 → teardownEdgeHandle 路径，同轮盘滑杆的 release 模式）。
- (UIView *)handleRow:(FMManager *)manager title:(NSString *)title key:(NSString *)key
                  min:(CGFloat)min max:(CGFloat)max def:(CGFloat)def tag:(NSInteger)tag
               format:(NSString *(^)(CGFloat))format {
    UIView *row=[self valueRow:manager title:title key:key min:min max:max def:def tag:tag format:format];
    // 从行里把滑杆翻出来（settingValueSlider 的结构：card → stack → row → slider）。
    UISlider *slider=[self firstSliderInView:row];
    if(slider) {
        slider.continuous=YES;
        [slider addTarget:self action:@selector(handleSliderChanged:) forControlEvents:UIControlEventValueChanged];
        [slider addTarget:self action:@selector(handleSliderReleased:)
          forControlEvents:UIControlEventTouchUpInside|UIControlEventTouchUpOutside|UIControlEventTouchCancel];
    }
    return row;
}

// 拖动中：实时把当前值喂给预览（不写偏好——valueSliderChanged: 对 55/56/57 有
// tracking 守卫，拖动中只刷标签）。
- (void)handleSliderChanged:(UISlider *)slider {
    if(slider.tag<55 || slider.tag>57) return;
    [self refreshHandlePreviewWithTag:slider.tag value:slider.value];
}

// 松手：调回 manager 的落值路径（取整、写偏好、拆真实把手、记日志），
// 再用落定值把预览定格。
- (void)handleSliderReleased:(UISlider *)slider {
    if(slider.tag<55 || slider.tag>57) return;
    [[FMManager shared] valueSliderChanged:slider];
    [self refreshHandlePreviewWithTag:slider.tag value:slider.value];
}

// 深度优先找行里的第一个 UISlider。
- (UISlider *)firstSliderInView:(UIView *)view {
    for(UIView *sub in view.subviews) {
        if([sub isKindOfClass:UISlider.class]) return (UISlider *)sub;
        UISlider *nested=[self firstSliderInView:sub];
        if(nested) return nested;
    }
    return nil;
}

- (UIView *)wheelRow:(FMManager *)manager title:(NSString *)title key:(NSString *)key
                 min:(CGFloat)min max:(CGFloat)max def:(CGFloat)def tag:(NSInteger)tag
              format:(NSString *(^)(CGFloat))format hint:(NSString *)hint {
    UIStackView *s=[UIStackView new];
    s.axis=UILayoutConstraintAxisVertical;
    s.alignment=UIStackViewAlignmentFill;
    [manager settingWheelLiveSlider:s title:title key:key min:min max:max def:def tag:tag format:format hint:hint];
    return s.arrangedSubviews.count?s.arrangedSubviews.lastObject:[UIView new];
}

- (UIView *)switchRow:(FMManager *)manager title:(NSString *)title key:(NSString *)key def:(BOOL)def tag:(NSInteger)tag {
    UIStackView *s=[UIStackView new];
    s.axis=UILayoutConstraintAxisVertical;
    s.alignment=UIStackViewAlignmentFill;
    [manager settingSwitch:s title:title key:key defaultValue:def tag:tag];
    UIView *row=s.arrangedSubviews.count?s.arrangedSubviews.lastObject:[UIView new];
    // v1.3.6: 开关拨动后本页要原地重建（数量行跟着出现/消失）。FMManager 的
    // switchChanged: 会写偏好并重建导航栈里的页面，但重建不到本子页——
    // 这里自己再挂一个监听（在 manager 的处理器之后触发，偏好已写好）。
    for(UIView *sub in row.subviews) {
        if([sub isKindOfClass:UISwitch.class]) {
            UISwitch *sw=(UISwitch *)sub;
            __weak typeof(self) weakSelf=self;
            [sw addTarget:weakSelf action:@selector(pageSwitchChanged:) forControlEvents:UIControlEventValueChanged];
            break;
        }
    }
    return row;
}

// 本页开关的重建监听：偏好已被 FMManager 的 switchChanged: 写好，
// 这里只负责把本页按新状态重建（保留展开的分组和滚动位置）。
// 不亮预览（上版的教训：主动亮没有配套的收，会常驻盖住行）。
- (void)pageSwitchChanged:(UISwitch *)sw {
    NSInteger group=self.openGroup;
    [self rebuild];
    self.openGroup=group;
    [self applyVisibilityAnimated:YES];
}

// ---- accordion

// Puts the rows of the open group into its card, takes every other group's
// rows out, and turns the chevrons. Rows are added and removed rather than
// hidden (same reason as FMDockSettings: hiding an arranged subview twice
// leaves the stack holding it at no height for good).
- (void)applyVisibilityAnimated:(BOOL)animated {
    void (^apply)(void)=^{
        for(UIStackView *rows in self.groupStacks)
            while(rows.arrangedSubviews.count>1) [rows.arrangedSubviews.lastObject removeFromSuperview];
        for(NSDictionary *entry in self.bodyRows) {
            if([entry[@"group"] integerValue]!=self.openGroup) continue;
            UIStackView *rows=entry[@"stack"];
            UIView *row=entry[@"view"];
            row.alpha=1;
            [rows addArrangedSubview:row];
        }
        [self.chevrons enumerateObjectsUsingBlock:^(UIImageView *chevron,NSUInteger index,BOOL *stop){
            BOOL open=(NSInteger)index==self.openGroup;
            chevron.transform=open?CGAffineTransformMakeRotation(M_PI_2):CGAffineTransformIdentity;
            self.headers[index].accessibilityValue=open?@"已展开":@"已收起";
        }];
        // v1.3.7: 把手分组展开后（布局完成）画预览——addHandleRows 时卡片宽度
        // 还是零，画不了；这里等 stack 摆好再按已存偏好画一次。
        if(self.openGroup==FMWheelGroupHandle) {
            dispatch_async(dispatch_get_main_queue(),^{
                UIView *host=self.handlePreviewHost;
                if(!host || !host.superview) return;
                [host layoutIfNeeded];
                if(host.bounds.size.width>10) [self refreshHandlePreviewWithTag:0 value:0];
            });
        }
        if(animated) [self.view layoutIfNeeded];
    };
    if(!animated) { apply(); return; }
    [UIView animateWithDuration:.32 delay:0 usingSpringWithDamping:.9 initialSpringVelocity:0
        options:UIViewAnimationOptionBeginFromCurrentState|UIViewAnimationOptionAllowUserInteraction
        animations:apply completion:nil];
}

- (void)headerTapped:(UIControl *)header {
    NSInteger group=header.tag;
    BOOL opening=self.openGroup!=group;
    self.openGroup=opening?group:-1;
    [self applyVisibilityAnimated:YES];
}
@end
