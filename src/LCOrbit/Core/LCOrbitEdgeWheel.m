// LCOrbitEdgeWheel.m — 侧滑轮盘：贴边小弧、两排扁平弧上的 App 图标、弧后面的后台预览。只画，不接触摸。
#import "LCOrbitEdgeWheel.h"

static inline CGFloat EWClamp(CGFloat x, CGFloat a, CGFloat b) { return fmax(a, fmin(b, x)); }
static inline CGFloat EWSmooth(CGFloat x) { x=EWClamp(x,0,1); return x*x*(3-2*x); }
// 两个图标之间最少留的空；内外两排之间在这个基础上再多留一点。
static const CGFloat kEWIconAir = 4.0;
static const CGFloat kEWRowAir = 14.0;
// 小弧：弦长 26、弓高 4.6 的一小段。
static const CGFloat kEWHandleHalf = 13.0, kEWHandleSag = 4.6;
// 推过距离线时整条弧变暗到这个程度。
static const CGFloat kEWHomeAlpha = .45;

// ---------------------------------------------------------------------------
// 几何

NSInteger FMEdgeWheelOuterCount(NSInteger inner) {
    return (NSInteger)llround((CGFloat)inner * 1.4);
}

void FMEdgeWheelCenterOutT(NSInteger count, CGFloat *tOut) {
    if(count<=0 || !tOut) return;
    if(count==1) { tOut[0]=0; return; }
    // 先均匀铺满 [-1,1]，再按「离中间近的先站」排序；一样远的，先站一边再站另一边。
    NSMutableArray<NSNumber *> *values=[NSMutableArray arrayWithCapacity:(NSUInteger)count];
    for(NSInteger j=0;j<count;j++)
        [values addObject:@(-1.0+2.0*(CGFloat)j/(CGFloat)(count-1))];
    [values sortUsingComparator:^NSComparisonResult(NSNumber *a, NSNumber *b) {
        CGFloat fa=fabs(a.doubleValue), fb=fabs(b.doubleValue);
        if(fa<fb-.0001) return NSOrderedAscending;
        if(fa>fb+.0001) return NSOrderedDescending;
        if(a.doubleValue>=0 && b.doubleValue<0) return NSOrderedAscending;
        if(a.doubleValue<0 && b.doubleValue>=0) return NSOrderedDescending;
        return NSOrderedSame;
    }];
    for(NSInteger i=0;i<count;i++) tOut[i]=values[(NSUInteger)i].doubleValue;
}

FMEdgeWheelGeometry FMEdgeWheelGeometryMake(CGFloat width, CGFloat height, UIEdgeInsets insets,
                                            FMEdgeWheelConfig config, BOOL left, CGFloat anchor) {
    FMEdgeWheelGeometry g;
    memset(&g,0,sizeof(g));
    NSInteger inner=MAX(1,config.innerCount), outer=MAX(0,config.outerCount);
    CGFloat usable=height-insets.top-insets.bottom-34;
    if(usable<200) usable=fmax(200,height-insets.top-insets.bottom);
    CGFloat icon=EWClamp(config.iconSize,20,64);
    CGFloat flat=EWClamp(config.flat,.05,1.0);
    CGFloat chord=EWClamp(config.chord,40,usable);
    CGFloat half=chord*.5, sag=MAX(.5,half*flat);
    CGFloat radius=(half*half+sag*sag)/(2*sag);
    CGFloat halfAngle=asinf((float)EWClamp(half/radius,-1,1));
    // 外排比内排长（同一段角度、半径更大），所以弦长要按外排算够不够放；不够就把弦压短。两轮就收敛。
    for(NSInteger pass=0;pass<2;pass++) {
        CGFloat ratio=(radius+icon+kEWRowAir)/radius;
        CGFloat maxChord=(usable-icon)/ratio;
        if(chord>maxChord) chord=maxChord;
        half=chord*.5; sag=MAX(.5,half*flat);
        radius=(half*half+sag*sag)/(2*sag);
        halfAngle=asinf((float)EWClamp(half/radius,-1,1));
    }
    // 图标放不下就压图标，不减数量。
    CGFloat arc=2*halfAngle*radius;
    CGFloat pitchInner=inner>1?arc/(CGFloat)(inner-1):1e9;
    CGFloat pitchOuter=outer>1?arc*((radius+icon+kEWRowAir)/radius)/(CGFloat)(outer-1):1e9;
    BOOL capped=NO;
    CGFloat pitch=MIN(pitchInner,pitchOuter);
    if(pitch<icon+kEWIconAir) { capped=YES; icon=MAX(22,pitch-kEWIconAir); }
    CGFloat rowGap=icon+kEWRowAir;
    g.width=width; g.iconSize=icon; g.iconCapped=capped;
    g.chord=chord; g.sag=sag; g.radius=radius; g.halfAngle=halfAngle;
    g.radiusOuter=outer>0?radius+rowGap:0;
    g.edgeX=width-22;
    g.centerX=g.edgeX+(radius-sag);
    g.centerY=insets.top+17+EWClamp(anchor,.12,.88)*usable;
    g.innerCount=inner; g.outerCount=outer;
    g.pitchInner=pitchInner; g.pitchOuter=pitchOuter;
    g.left=left;
    return g;
}

CGPoint FMEdgeWheelPointAt(FMEdgeWheelGeometry g, CGFloat t, CGFloat radius) {
    CGFloat a=EWClamp(t,-1,1)*g.halfAngle;
    CGFloat x=g.centerX-radius*cos(a);
    CGFloat y=g.centerY+radius*sin(a);
    if(g.left) x=g.width-x;
    return CGPointMake(x,y);
}

// ---------------------------------------------------------------------------
// 后台预览的一张卡片

@interface EWBackdropCard : UIView
@property(nonatomic,strong) id payload;
@property(nonatomic,strong) UIImageView *iconView;
@property(nonatomic,strong) UILabel *titleLabel;
@end
@implementation EWBackdropCard
@end

// ---------------------------------------------------------------------------
// 后台预览：压暗一层，把正在运行的任务摆成卡片堆叠或网格；压着的图标对应那张卡片亮起来。

@interface LCOrbitEdgeWheelBackdrop ()
@property(nonatomic,strong) NSMutableArray<EWBackdropCard *> *cards;
@end

@implementation LCOrbitEdgeWheelBackdrop

- (instancetype)initWithFrame:(CGRect)frame {
    if((self=[super initWithFrame:frame])) {
        _tasks=@[];
        _cards=[NSMutableArray array];
        self.userInteractionEnabled=NO;
        self.backgroundColor=[UIColor colorWithWhite:0 alpha:.40];
    }
    return self;
}

- (void)setTasks:(NSArray<NSDictionary *> *)tasks {
    _tasks=[tasks copy]?:@[];
    [self rebuild];
}
- (void)setGrid:(BOOL)grid {
    _grid=grid;
    [self rebuild];
}
- (void)setContentInsets:(UIEdgeInsets)contentInsets {
    _contentInsets=contentInsets;
    [self setNeedsLayout];
}
- (void)setHighlightPayload:(id)highlightPayload {
    _highlightPayload=highlightPayload;
    [self reflectHighlight];
}

- (void)rebuild {
    for(EWBackdropCard *card in self.cards) [card removeFromSuperview];
    [self.cards removeAllObjects];
    for(NSDictionary *task in self.tasks) {
        EWBackdropCard *card=[EWBackdropCard new];
        card.payload=task[@"payload"];
        card.userInteractionEnabled=NO;
        card.backgroundColor=[UIColor colorWithWhite:0 alpha:.46];
        card.layer.cornerRadius=16;
        card.layer.cornerCurve=kCACornerCurveContinuous;
        card.layer.borderWidth=1.2;
        card.layer.borderColor=[UIColor colorWithWhite:1 alpha:.14].CGColor;
        card.layer.shadowColor=UIColor.blackColor.CGColor;
        card.layer.shadowOpacity=.25;
        card.layer.shadowRadius=10;
        card.layer.shadowOffset=CGSizeMake(0,6);
        UIImageView *icon=[[UIImageView alloc] initWithImage:[task[@"icon"] isKindOfClass:UIImage.class]?task[@"icon"]:[UIImage systemImageNamed:@"app.fill"]];
        icon.contentMode=UIViewContentModeScaleAspectFill;
        icon.clipsToBounds=YES;
        icon.layer.cornerRadius=13;
        icon.layer.cornerCurve=kCACornerCurveContinuous;
        card.iconView=icon;
        [card addSubview:icon];
        UILabel *title=[UILabel new];
        title.text=[task[@"title"] isKindOfClass:NSString.class]?task[@"title"]:@"";
        title.font=[UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
        title.textColor=[UIColor colorWithWhite:1 alpha:.86];
        title.textAlignment=NSTextAlignmentCenter;
        title.numberOfLines=2;
        card.titleLabel=title;
        [card addSubview:title];
        [self addSubview:card];
        [self.cards addObject:card];
    }
    [self setNeedsLayout];
    [self reflectHighlight];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    [self layoutCards];
}

// 卡片堆叠：横着排开、相互压住一截，最新的在最前面；网格：铺成格子。
- (void)layoutCards {
    NSInteger n=(NSInteger)self.cards.count;
    if(n==0) return;
    CGRect area=UIEdgeInsetsInsetRect(self.bounds,self.contentInsets);
    area.origin.x+=16; area.size.width-=32;
    if(area.size.width<60 || area.size.height<60) return;
    BOOL grid=self.grid;
    CGFloat cardW,cardH,stride=0,cellW=0,cellH=0,top=0;
    NSInteger columns=1;
    if(grid) {
        columns=area.size.width>420?3:(area.size.width>240?2:1);
        NSInteger rows=(NSInteger)ceil((CGFloat)n/(CGFloat)columns);
        cellW=area.size.width/(CGFloat)columns;
        cellH=MIN(150,MAX(96,area.size.height/MAX(1,rows)));
        top=MAX(area.origin.y,(CGRectGetHeight(self.bounds)-cellH*(CGFloat)rows)*.5);
    } else {
        cardW=MIN(150,area.size.width*.62);
        cardH=MIN(214,cardW*1.46);
        if(n>1) stride=MAX(0,MIN(cardW*.52,(area.size.width-cardW)/(CGFloat)(n-1)));
    }
    CGFloat cx=CGRectGetMidX(area), cy=CGRectGetMidY(self.bounds);
    for(NSInteger i=0;i<n;i++) {
        EWBackdropCard *card=self.cards[(NSUInteger)i];
        CGRect frame;
        if(grid) {
            NSInteger col=i%columns,row=i/columns;
            frame=CGRectMake(area.origin.x+(CGFloat)col*cellW+6,top+(CGFloat)row*cellH+6,cellW-12,cellH-12);
        } else {
            CGFloat x=cx+((CGFloat)i-(CGFloat)(n-1)*.5)*stride;
            frame=CGRectMake(x-cardW*.5,cy-cardH*.5,cardW,cardH);
        }
        card.frame=frame;
        CGFloat side=grid?48:64;
        card.iconView.frame=CGRectMake(CGRectGetMidX(frame)-side*.5,grid?CGRectGetMinY(frame)+16:CGRectGetMinY(frame)+22,side,side);
        card.titleLabel.frame=grid
            ? CGRectMake(CGRectGetMinX(frame)+6,CGRectGetMaxY(frame)-38,CGRectGetWidth(frame)-12,30)
            : CGRectMake(CGRectGetMinX(frame)+8,CGRectGetMaxY(frame)-46,CGRectGetWidth(frame)-16,38);
    }
    // 没有高亮时最新的（第 0 张）在最前面：从最后一张往前依次提到最上层，第 0 张最后提。
    for(NSInteger i=n-1;i>=0;i--) [self bringSubviewToFront:self.cards[(NSUInteger)i]];
    [self reflectHighlight];
}

- (void)reflectHighlight {
    id highlight=self.highlightPayload;
    EWBackdropCard *front=nil;
    for(EWBackdropCard *card in self.cards) {
        BOOL hit=highlight!=nil && card.payload!=nil && (card.payload==highlight || [card.payload isEqual:highlight]);
        card.layer.borderColor=[UIColor colorWithWhite:1 alpha:hit?.88:.14].CGColor;
        card.alpha=(highlight==nil || hit)?1:.72;
        card.transform=CGAffineTransformMakeScale(hit?1.06:1,hit?1.06:1);
        if(hit) front=card;
    }
    if(front) [self bringSubviewToFront:front];
}

@end

// ---------------------------------------------------------------------------
// 轮盘

@interface LCOrbitEdgeWheel ()
@property(nonatomic,strong) UIView *stage;
@property(nonatomic,strong) LCOrbitEdgeWheelBackdrop *backdrop;
@property(nonatomic,strong) CAShapeLayer *handleLayer;
@property(nonatomic,strong) CAShapeLayer *handleGlowLayer;
@property(nonatomic,strong) CAShapeLayer *trackLayer;
@property(nonatomic,strong) CAShapeLayer *haloLayer;
@property(nonatomic,strong) NSMutableArray<UIView *> *cells;     // 和 items 一一对应
@property(nonatomic,strong) NSArray<NSDictionary *> *items;
@property(nonatomic,assign) FMEdgeWheelConfig config;
@property(nonatomic,assign) FMEdgeWheelGeometry geometry;
@property(nonatomic,assign) CGFloat progress;
@property(nonatomic,assign) CGFloat anchor;
@property(nonatomic,assign) BOOL left;
@property(nonatomic,assign) NSInteger hoverIndex;
@property(nonatomic,assign) NSInteger tier;
@property(nonatomic,assign,getter=isActive) BOOL active;
@property(nonatomic,assign) BOOL isOpen;
@property(nonatomic,strong) CADisplayLink *settleLink;
@property(nonatomic,assign) CGFloat settleTarget;
// 中间往两边的排位：xT[i] = 第 i 新的图标站的 t；xAtSlot[j] = 弧上从上往下第 j 个位置站的是第几新的。
@property(nonatomic,strong) NSArray<NSNumber *> *innerT,*innerAtSlot,*outerT,*outerAtSlot;
@end

@implementation LCOrbitEdgeWheel

+ (instancetype)sharedWheel {
    static LCOrbitEdgeWheel *shared;
    static dispatch_once_t once;
    dispatch_once(&once,^{ shared=[LCOrbitEdgeWheel new]; });
    return shared;
}

- (instancetype)init {
    if((self=[super init])) {
        _cells=[NSMutableArray array];
        _items=@[];
        _hoverIndex=-1;
    }
    return self;
}

- (UIColor *)accentColor {
    return [UIColor colorWithRed:.52 green:.48 blue:.96 alpha:1];
}

// ---- 建

- (void)beginInView:(UIView *)view anchor:(CGFloat)anchor left:(BOOL)left
             config:(FMEdgeWheelConfig)config items:(NSArray<NSDictionary *> *)items {
    [self cancel];
    if(!view || view.bounds.size.width<=0 || view.bounds.size.height<=0) return;
    self.active=YES;
    _anchor=EWClamp(anchor,.12,.88);
    self.left=left;
    self.config=config;
    // 只留两排放得下的那些：内排 innerCount 个，外排 outerCount 个。
    NSInteger take=MAX(0,config.innerCount)+MAX(0,config.outerCount);
    self.items=[items subarrayWithRange:NSMakeRange(0,MIN((NSUInteger)take,items.count))]?:@[];
    self.progress=0;
    self.isOpen=NO;
    self.hoverIndex=-1;
    self.tier=0;

    UIView *stage=[[UIView alloc] initWithFrame:view.bounds];
    stage.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
    stage.backgroundColor=UIColor.clearColor;
    // 这一层只负责看：触摸永远交给 App 和边上那个小热区。
    stage.userInteractionEnabled=NO;
    [view addSubview:stage];
    self.stage=stage;
    self.backdrop=nil;
    [self refreshBackdropWithGrid:self.backdropGrid tasks:self.backdropTasks];

    self.haloLayer=[CAShapeLayer layer];
    self.haloLayer.fillColor=UIColor.clearColor.CGColor;
    self.haloLayer.strokeColor=[self.accentColor colorWithAlphaComponent:.10].CGColor;
    self.haloLayer.lineWidth=30;
    self.haloLayer.lineCap=kCALineCapRound;
    self.haloLayer.shadowColor=self.accentColor.CGColor;
    self.haloLayer.shadowOpacity=.40;
    self.haloLayer.shadowRadius=12;
    self.haloLayer.shadowOffset=CGSizeZero;
    self.haloLayer.opacity=0;
    [stage.layer addSublayer:self.haloLayer];

    self.trackLayer=[CAShapeLayer layer];
    self.trackLayer.fillColor=UIColor.clearColor.CGColor;
    self.trackLayer.strokeColor=[UIColor.whiteColor colorWithAlphaComponent:.20].CGColor;
    self.trackLayer.lineWidth=1.4;
    self.trackLayer.lineCap=kCALineCapRound;
    self.trackLayer.opacity=0;
    [stage.layer addSublayer:self.trackLayer];

    self.handleGlowLayer=[CAShapeLayer layer];
    self.handleGlowLayer.fillColor=UIColor.clearColor.CGColor;
    self.handleGlowLayer.strokeColor=[self.accentColor colorWithAlphaComponent:.22].CGColor;
    self.handleGlowLayer.lineWidth=9;
    self.handleGlowLayer.lineCap=kCALineCapRound;
    self.handleGlowLayer.opacity=1;
    [stage.layer addSublayer:self.handleGlowLayer];

    // 小弧本身是一条偏暗的白线，外面一层淡彩色的光晕随呼吸忽明忽暗。
    self.handleLayer=[CAShapeLayer layer];
    self.handleLayer.fillColor=UIColor.clearColor.CGColor;
    self.handleLayer.strokeColor=[UIColor.whiteColor colorWithAlphaComponent:.46].CGColor;
    self.handleLayer.lineWidth=2.4;
    self.handleLayer.lineCap=kCALineCapRound;
    self.handleLayer.shadowColor=self.accentColor.CGColor;
    self.handleLayer.shadowOpacity=.40;
    self.handleLayer.shadowRadius=7;
    self.handleLayer.shadowOffset=CGSizeZero;
    CABasicAnimation *breathe=[CABasicAnimation animationWithKeyPath:@"shadowOpacity"];
    breathe.fromValue=@.16;
    breathe.toValue=@.46;
    breathe.duration=2.1;
    breathe.autoreverses=YES;
    breathe.repeatCount=HUGE_VALF;
    breathe.timingFunction=[CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
    [self.handleLayer addAnimation:breathe forKey:@"breathe"];
    [stage.layer addSublayer:self.handleLayer];

    [self rebuildCells];
    [self layoutForSize:view.bounds.size insets:view.safeAreaInsets];
    [self applyProgress:0];
}

- (void)refreshBackdropWithGrid:(BOOL)grid tasks:(NSArray<NSDictionary *> *)tasks {
    self.backdropGrid=grid;
    self.backdropTasks=[tasks copy]?:@[];
    if(!self.stage) return;
    if(self.backdropTasks.count==0) {
        // 多任务关着（或没任务）：弧后面那层压暗的底整个拿掉，轮盘就是纯启动器。
        [self.backdrop removeFromSuperview];
        self.backdrop=nil;
        return;
    }
    if(!self.backdrop) {
        LCOrbitEdgeWheelBackdrop *backdrop=[[LCOrbitEdgeWheelBackdrop alloc] initWithFrame:self.stage.bounds];
        backdrop.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
        backdrop.alpha=0;
        // 垫在最底下：图标、轨、光晕都画在它上面。
        [self.stage insertSubview:backdrop atIndex:0];
        self.backdrop=backdrop;
        [self relayout];
    }
    self.backdrop.grid=grid;
    self.backdrop.tasks=self.backdropTasks;
}

- (void)beginPreviewInView:(UIView *)view anchor:(CGFloat)anchor left:(BOOL)left
                    config:(FMEdgeWheelConfig)config items:(NSArray<NSDictionary *> *)items {
    [self beginInView:view anchor:anchor left:left config:config items:items];
    if(!self.active) return;
    self.previewMode=YES;
    [self applyProgress:1];
}

- (void)previewConfig:(FMEdgeWheelConfig)config items:(NSArray<NSDictionary *> *)items {
    if(!self.active || !self.previewMode) return;
    BOOL rebuild=(config.innerCount!=self.config.innerCount)||(config.outerCount!=self.config.outerCount)
        ||(items && items.count!=self.items.count);
    self.config=config;
    NSInteger take=MAX(0,config.innerCount)+MAX(0,config.outerCount);
    if(items) self.items=[items subarrayWithRange:NSMakeRange(0,MIN((NSUInteger)take,items.count))];
    if(rebuild) [self rebuildCells];
    UIView *host=self.stage.superview;
    if(!host) return;
    [self applyGeometry:FMEdgeWheelGeometryMake(host.bounds.size.width,host.bounds.size.height,
                                                 host.safeAreaInsets,self.config,self.left,self.anchor)];
    [self applyProgress:1];
}

- (void)rebuildCells {
    for(UIView *cell in self.cells) [cell removeFromSuperview];
    [self.cells removeAllObjects];
    CGFloat icon=self.config.iconSize>0?self.config.iconSize:38;
    for(NSDictionary *item in self.items) {
        UIView *cell=[[UIView alloc] initWithFrame:CGRectMake(0,0,icon,icon)];
        cell.userInteractionEnabled=NO;
        cell.layer.shadowColor=UIColor.blackColor.CGColor;
        cell.layer.shadowOpacity=.38;
        cell.layer.shadowRadius=7;
        cell.layer.shadowOffset=CGSizeMake(0,3);
        UIImageView *iv=[[UIImageView alloc] initWithImage:[item[@"icon"] isKindOfClass:UIImage.class]?item[@"icon"]:[UIImage systemImageNamed:@"app.fill"]];
        iv.contentMode=UIViewContentModeScaleAspectFill;
        iv.frame=cell.bounds;
        iv.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
        iv.clipsToBounds=YES;
        iv.layer.cornerRadius=icon*.245;
        iv.layer.cornerCurve=kCACornerCurveContinuous;
        iv.tag=9401;
        [cell addSubview:iv];
        // 运行中的应用：右上角一个小绿点。
        if([item[@"live"] boolValue]) {
            UIView *dot=[[UIView alloc] initWithFrame:CGRectMake(icon-8-2,2,8,8)];
            dot.backgroundColor=[UIColor colorWithRed:.22 green:.80 blue:.38 alpha:1];
            dot.layer.cornerRadius=4;
            dot.layer.borderColor=[UIColor colorWithWhite:1 alpha:.75].CGColor;
            dot.layer.borderWidth=1.2;
            dot.userInteractionEnabled=NO;
            dot.tag=9402;
            [cell addSubview:dot];
        }
        [self.stage addSubview:cell];
        [self.cells addObject:cell];
    }
    self.hoverIndex=-1;
    self.tier=0;
}

- (void)layoutForSize:(CGSize)size insets:(UIEdgeInsets)insets {
    [self applyGeometry:FMEdgeWheelGeometryMake(size.width,size.height,insets,self.config,self.left,self.anchor)];
}

// 两排各放多少个：图标不够就少放，外排先少。
- (void)rowCount:(NSInteger *)inner outer:(NSInteger *)outer {
    NSInteger total=(NSInteger)self.items.count;
    NSInteger nIn=MIN(MAX(0,self.config.innerCount),total);
    NSInteger nOut=MIN(MAX(0,self.config.outerCount),total-nIn);
    if(inner) *inner=nIn;
    if(outer) *outer=nOut;
}

// 弧上从上往下第 j 个位置站的是第几新的：第 i 新的站 t_i，反推 j 就行。
- (NSArray<NSNumber *> *)atSlotForT:(NSArray<NSNumber *> *)t count:(NSInteger)count {
    if(count<=0) return @[];
    NSMutableArray<NSNumber *> *slots=[NSMutableArray arrayWithCapacity:(NSUInteger)count];
    for(NSInteger j=0;j<count;j++) [slots addObject:@0];
    for(NSInteger i=0;i<count && i<(NSInteger)t.count;i++) {
        CGFloat value=t[(NSUInteger)i].doubleValue;
        NSInteger j=(NSInteger)llround((value+1)*.5*(CGFloat)(count-1));
        j=MAX(0,MIN(count-1,j));
        slots[(NSUInteger)j]=@(i);
    }
    return slots;
}

- (void)applyGeometry:(FMEdgeWheelGeometry)g {
    self.geometry=g;
    if(!self.stage) return;
    NSInteger nIn=0,nOut=0;
    [self rowCount:&nIn outer:&nOut];
    CGFloat innerRaw[nIn>0?nIn:1], outerRaw[nOut>0?nOut:1];
    FMEdgeWheelCenterOutT(nIn,innerRaw);
    FMEdgeWheelCenterOutT(nOut,outerRaw);
    NSMutableArray<NSNumber *> *innerT=[NSMutableArray arrayWithCapacity:(NSUInteger)MAX(1,nIn)];
    NSMutableArray<NSNumber *> *outerT=[NSMutableArray arrayWithCapacity:(NSUInteger)MAX(1,nOut)];
    for(NSInteger i=0;i<nIn;i++) [innerT addObject:@(innerRaw[i])];
    for(NSInteger i=0;i<nOut;i++) [outerT addObject:@(outerRaw[i])];
    self.innerT=innerT;
    self.outerT=outerT;
    self.innerAtSlot=[self atSlotForT:innerT count:nIn];
    self.outerAtSlot=[self atSlotForT:outerT count:nOut];
    CGFloat icon=g.iconSize;

    // 小弧：贴着边走，右停靠圆心在屏幕外一点，左停靠整体镜像。
    CGFloat radius=(kEWHandleHalf*kEWHandleHalf+kEWHandleSag*kEWHandleSag)/(2*kEWHandleSag);
    CGFloat cx=g.width+(radius-kEWHandleSag)-.6;
    CGFloat handleAngle=asinf((float)(kEWHandleHalf/radius));
    NSInteger steps=40;
    UIBezierPath *handle=[UIBezierPath bezierPath];
    for(NSInteger i=0;i<=steps;i++) {
        CGFloat t=-1.0+2.0*(CGFloat)i/(CGFloat)steps;
        CGFloat p=t*handleAngle;
        CGPoint pt=CGPointMake(cx-radius*cos(p),g.centerY+radius*sin(p));
        if(g.left) pt.x=g.width-pt.x;
        if(i==0) [handle moveToPoint:pt]; else [handle addLineToPoint:pt];
    }
    self.handleLayer.path=handle.CGPath;
    self.handleLayer.frame=self.stage.bounds;
    self.handleGlowLayer.path=handle.CGPath;
    self.handleGlowLayer.frame=self.stage.bounds;

    // 轨：相邻图标之间留一小段短线，图标处断开；两排都有。
    UIBezierPath *track=[UIBezierPath bezierPath];
    void (^addRow)(NSInteger,NSArray<NSNumber *> *,CGFloat)=^(NSInteger count,NSArray<NSNumber *> *ts,CGFloat r){
        for(NSInteger i=0;i+1<count;i++) {
            CGPoint a=FMEdgeWheelPointAt(g,ts[(NSUInteger)i].doubleValue,r);
            CGPoint b=FMEdgeWheelPointAt(g,ts[(NSUInteger)(i+1)].doubleValue,r);
            CGFloat dx=b.x-a.x,dy=b.y-a.y,len=sqrtf((float)(dx*dx+dy*dy));
            if(len<=0) continue;
            CGFloat trim=icon*.5+3;
            if(len<=trim*2) continue;
            CGFloat ux=dx/len,uy=dy/len;
            [track moveToPoint: CGPointMake(a.x+ux*trim,a.y+uy*trim)];
            [track addLineToPoint:CGPointMake(b.x-ux*trim,b.y-uy*trim)];
        }
    };
    addRow(nIn,innerT,g.radius);
    if(nOut>0) addRow(nOut,outerT,g.radiusOuter);
    self.trackLayer.path=track.CGPath;
    self.trackLayer.frame=self.stage.bounds;

    // 光晕：贴在内排弧的凹侧（朝屏幕边那一边）一条，很淡。
    UIBezierPath *halo=[UIBezierPath bezierPath];
    CGFloat glowRadius=MAX(40,g.radius-18);
    NSInteger hsteps=64;
    for(NSInteger i=0;i<=hsteps;i++) {
        CGFloat t=-1.0+2.0*(CGFloat)i/(CGFloat)hsteps;
        CGPoint pt=FMEdgeWheelPointAt(g,t,glowRadius);
        if(i==0) [halo moveToPoint:pt]; else [halo addLineToPoint:pt];
    }
    self.haloLayer.path=halo.CGPath;
    self.haloLayer.frame=self.stage.bounds;

    for(NSInteger i=0;i<(NSInteger)self.cells.count;i++) {
        UIView *cell=self.cells[(NSUInteger)i];
        BOOL isInner=i<nIn;
        NSArray<NSNumber *> *ts=isInner?innerT:outerT;
        NSInteger k=isInner?i:(i-nIn);
        CGFloat r=isInner?g.radius:g.radiusOuter;
        cell.bounds=CGRectMake(0,0,icon,icon);
        cell.center=k<(NSInteger)ts.count?FMEdgeWheelPointAt(g,ts[(NSUInteger)k].doubleValue,r):CGPointZero;
        cell.layer.cornerRadius=icon*.245;
        cell.layer.cornerCurve=kCACornerCurveContinuous;
        for(UIView *sub in cell.subviews) {
            if(sub.tag==9401) { sub.frame=cell.bounds; sub.layer.cornerRadius=icon*.245; }
            else if(sub.tag==9402) sub.frame=CGRectMake(icon-8-2,2,8,8);
        }
    }
    // 弧往屏里伸了多深，后台预览就让出多少。
    CGFloat reach=g.sag+icon+kEWRowAir+icon*.5+8;
    self.backdrop.contentInsets=g.left?UIEdgeInsetsMake(0,reach,0,0):UIEdgeInsetsMake(0,0,0,reach);
    [self applyProgress:self.progress];
}

// ---- 开合

- (void)applyProgress:(CGFloat)progress {
    CGFloat p=EWClamp(progress,0,1);
    self.progress=p;
    if(!self.stage) return;
    FMEdgeWheelGeometry g=self.geometry;
    NSInteger nIn=0,nOut=0;
    [self rowCount:&nIn outer:&nOut];
    NSInteger count=(NSInteger)self.cells.count;
    // 正中间的先出来，两端的最后出来。
    for(NSInteger i=0;i<count;i++) {
        UIView *cell=self.cells[(NSUInteger)i];
        BOOL isInner=i<nIn;
        NSArray<NSNumber *> *ts=isInner?self.innerT:self.outerT;
        NSInteger k=isInner?i:(i-nIn);
        CGFloat t=(k>=0 && k<(NSInteger)ts.count)?ts[(NSUInteger)k].doubleValue:0;
        CGFloat start=fabs(t)*.35;
        CGFloat local=EWSmooth((p-start)/fmax(.001,1-start));
        cell.alpha=local;
        CGFloat base=.6+.4*local;
        CGFloat scale=base*(i==self.hoverIndex?1.28:1);
        cell.transform=CGAffineTransformMakeScale(scale,scale);
        cell.layer.shadowOpacity=(i==self.hoverIndex)?.5:.38;
    }
    // 收回去的过程中把高亮和「推过距离线」的状态一起清掉。
    if(p<.98 && (self.hoverIndex!=-1 || self.tier!=0)) {
        self.hoverIndex=-1;
        self.tier=0;
        self.stage.alpha=1;
        [self reflectBackdropHighlight];
    }
    self.handleLayer.opacity=(float)(1.0-EWSmooth(p*2.2));
    self.handleGlowLayer.opacity=(float)(1.0-EWSmooth(p*2.2));
    self.trackLayer.opacity=(float)(EWSmooth((p-.15)/.6)*.9);
    self.haloLayer.opacity=(float)(EWSmooth((p-.1)/.7)*.85);
    self.backdrop.alpha=EWSmooth((p-.2)/.7);
    self.isOpen=p>.98;
}

// ---- 手指

- (void)updatePoint:(CGPoint)point {
    if(!self.active || self.progress<.98) return;
    FMEdgeWheelGeometry g=self.geometry;
    NSInteger nIn=0,nOut=0;
    [self rowCount:&nIn outer:&nOut];
    if(nIn+nOut<=0) return;
    CGFloat px=g.left?g.width-point.x:point.x;
    CGFloat dx=px-g.centerX,dy=point.y-g.centerY;
    CGFloat d=sqrtf((float)(dx*dx+dy*dy));
    // 离圆心超过最外面那排再加「距离」，就是推过了距离线：松手回桌面。
    CGFloat outermost=g.radiusOuter>0?g.radiusOuter:g.radius;
    NSInteger newTier=(d>outermost+self.config.homeDistance)?1:0;
    NSInteger index=-1;
    CGFloat band=g.iconSize*.5+12;
    if(newTier==0) {
        // 弧上的点满足 x = cx - R·cos(a)，y = cy + R·sin(a)，所以 a = atan2(dy, -dx)。
        CGFloat a=atan2f((float)dy,(float)-dx);
        CGFloat t=EWClamp(a/g.halfAngle,-1.08,1.08);
        if(nOut>0 && fabs(d-g.radiusOuter)<=band) {
            NSInteger j=(NSInteger)llround((t+1)*.5*(CGFloat)(nOut-1));
            j=MAX(0,MIN(nOut-1,j));
            index=nIn+self.outerAtSlot[(NSUInteger)j].integerValue;
        } else if(nIn>0 && fabs(d-g.radius)<=band) {
            NSInteger j=(NSInteger)llround((t+1)*.5*(CGFloat)(nIn-1));
            j=MAX(0,MIN(nIn-1,j));
            index=self.innerAtSlot[(NSUInteger)j].integerValue;
        }
    }
    if(index!=self.hoverIndex) {
        self.hoverIndex=index;
        [self reflectHover];
        [self reflectBackdropHighlight];
    }
    if(newTier!=self.tier) {
        self.tier=newTier;
        [self reflectTier];
    }
}

- (void)reflectHover {
    if(self.progress<.98) return;
    NSInteger count=(NSInteger)self.cells.count;
    for(NSInteger i=0;i<count;i++) {
        UIView *cell=self.cells[(NSUInteger)i];
        BOOL selected=(i==self.hoverIndex);
        [UIView animateWithDuration:.14 delay:0 options:UIViewAnimationOptionBeginFromCurrentState|UIViewAnimationOptionAllowUserInteraction
                         animations:^{
            cell.transform=CGAffineTransformMakeScale(selected?1.28:1,selected?1.28:1);
            cell.layer.shadowOpacity=selected?.5:.38;
        } completion:nil];
    }
}

- (void)reflectBackdropHighlight {
    if(!self.backdrop) return;
    id payload=(self.hoverIndex>=0 && self.hoverIndex<(NSInteger)self.items.count)
        ? self.items[(NSUInteger)self.hoverIndex][@"payload"] : nil;
    self.backdrop.highlightPayload=payload;
}

// 推过距离线：整条弧（图标、轨、光晕）变暗一点，位置和大小都不动；不震、不闪。
- (void)reflectTier {
    BOOL home=(self.tier==1);
    [UIView animateWithDuration:.18 delay:0 options:UIViewAnimationOptionBeginFromCurrentState|UIViewAnimationOptionAllowUserInteraction
                     animations:^{
        self.stage.alpha=home?kEWHomeAlpha:1;
    } completion:nil];
}

// ---- 开合

- (void)setOpenProgress:(CGFloat)progress {
    if(!self.active) return;
    [self.settleLink invalidate];
    self.settleLink=nil;
    [self applyProgress:progress];
}

// 松手之后的那一下：不外乎弹回去或者停在展开，用一段指数收敛就够顺。
- (void)settleToProgress:(CGFloat)target {
    if(!self.active) return;
    self.settleTarget=EWClamp(target,0,1);
    if(!self.settleLink) {
        self.settleLink=[CADisplayLink displayLinkWithTarget:self selector:@selector(settleStep:)];
        [self.settleLink addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    }
}

- (void)settleStep:(CADisplayLink *)link {
    CGFloat next=self.progress+(self.settleTarget-self.progress)*.28;
    if(fabs(self.settleTarget-next)<.004) {
        [self applyProgress:self.settleTarget];
        [link invalidate];
        self.settleLink=nil;
        return;
    }
    [self applyProgress:next];
}

- (void)setAnchor:(CGFloat)anchor {
    if(!self.active) return;
    // 直接写 ivar：self.anchor= 会再进一次本方法（1.1.11 的闪退就是这么来的）。
    _anchor=EWClamp(anchor,.12,.88);
    [self relayout];
}

- (void)setLeft:(BOOL)left {
    if(!self.active) return;
    if(_left==left) return;
    _left=left;
    [self relayout];
}

- (void)relayout {
    UIView *host=self.stage.superview;
    if(!host) return;
    [self applyGeometry:FMEdgeWheelGeometryMake(host.bounds.size.width,host.bounds.size.height,
                                                 host.safeAreaInsets,self.config,self.left,self.anchor)];
}

- (CGPoint)handlePoint {
    FMEdgeWheelGeometry g=self.geometry;
    return CGPointMake(g.left?g.width-g.edgeX:g.edgeX,g.centerY);
}

- (void)cancel {
    [self.settleLink invalidate];
    self.settleLink=nil;
    [self.handleLayer removeAllAnimations];
    [self.stage removeFromSuperview];
    self.stage=nil;
    self.backdrop=nil;
    self.handleLayer=nil;
    self.handleGlowLayer=nil;
    self.trackLayer=nil;
    self.haloLayer=nil;
    [self.cells removeAllObjects];
    self.active=NO;
    self.isOpen=NO;
    self.progress=0;
    self.previewMode=NO;
    self.hoverIndex=-1;
    self.tier=0;
}
@end
