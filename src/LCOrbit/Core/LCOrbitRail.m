// LCOrbitRail.m — 画一套「贴边小弧 → 图标弧轨」的东西。只画，不接触摸。
#import "LCOrbitRail.h"

static inline CGFloat RailClamp(CGFloat x, CGFloat a, CGFloat b) { return fmax(a, fmin(b, x)); }
static inline CGFloat RailSmooth(CGFloat x) { x=RailClamp(x,0,1); return x*x*(3-2*x); }
static inline CGPoint RailLerp(CGPoint a, CGPoint b, CGFloat t) {
    return CGPointMake(a.x+(b.x-a.x)*t, a.y+(b.y-a.y)*t);
}

FMRailGeometry FMRailGeometryMake(CGFloat width, CGFloat height, UIEdgeInsets insets,
                                  NSInteger count, CGFloat iconSize, CGFloat flat,
                                  BOOL left, CGFloat anchor) {
    FMRailGeometry g;
    memset(&g, 0, sizeof(g));
    count = (NSInteger)RailClamp((CGFloat)count, 2, 12);
    flat = RailClamp(flat, .12, .48);
    CGFloat usable = height - insets.top - insets.bottom - 34;
    if (usable < 200) usable = fmax(200, height - insets.top - insets.bottom);
    // 放不下先压图标，不压格数。
    CGFloat icon = iconSize;
    CGFloat maxGap = usable / (CGFloat)(count - 1);
    if (icon * 1.5 > maxGap) icon = fmax(24, maxGap / 1.5);
    CGFloat gap = icon * 1.5;
    CGFloat chord = gap * (CGFloat)(count - 1);
    // 弓高按「首尾图标外沿」量：那是眼睛看到的那段弧，0.27 那张图就是这么算的
    // （7 格 38 图标 → 外沿 380、弓高 51、半径 378、半张角 30.2°）。
    CGFloat half = (chord + icon) * .5;
    CGFloat sag = half * flat;
    CGFloat radius = (half * half + sag * sag) / (2 * sag);
    CGFloat cy = insets.top + 17 + RailClamp(anchor, .12, .88) * usable;
    CGFloat edge = width - 22;
    g.count = count;
    g.width = width;
    g.iconSize = icon;
    g.gap = gap;
    g.chord = chord;
    g.sag = sag;
    g.radius = radius;
    g.halfAngle = asinf((float)RailClamp(half / radius, -1, 1));
    g.edgeX = edge;
    g.centerX = edge + (radius - sag);
    g.centerY = cy;
    g.left = left;
    return g;
}

CGPoint FMRailPointAt(FMRailGeometry geo, CGFloat t) {
    CGFloat a = RailClamp(t, -1, 1) * geo.halfAngle;
    CGFloat x = geo.centerX - geo.radius * cos(a);
    CGFloat y = geo.centerY + geo.radius * sin(a);
    if (geo.left) x = geo.width - x;
    return CGPointMake(x, y);
}

CGFloat FMRailTForIndex(NSInteger index, NSInteger count) {
    if (count < 2) return 0;
    return 2.0 * (CGFloat)index / (CGFloat)(count - 1) - 1;
}

// ---------------------------------------------------------------------------

@interface LCOrbitRail ()
@property(nonatomic,strong) UIView *stage;
@property(nonatomic,strong) CAShapeLayer *handleLayer;
@property(nonatomic,strong) CAShapeLayer *trackLayer;
@property(nonatomic,strong) CAShapeLayer *haloLayer;
@property(nonatomic,strong) NSMutableArray<UIView *> *cells;
@property(nonatomic,copy) NSArray<NSDictionary *> *items;
@property(nonatomic,assign) FMRailGeometry geometry;
@property(nonatomic,assign) CGFloat progress;
@property(nonatomic,assign) CGFloat anchor;
@property(nonatomic,assign) BOOL left;
@property(nonatomic,assign) NSInteger count;
@property(nonatomic,assign) CGFloat iconSize;
@property(nonatomic,assign) CGFloat flat;
@property(nonatomic,assign,getter=isActive) BOOL active;
@property(nonatomic,assign) BOOL isOpen;
@property(nonatomic,strong) CADisplayLink *settleLink;
@property(nonatomic,assign) CGFloat settleTarget;
@end

@implementation LCOrbitRail
+ (instancetype)sharedRail {
    static LCOrbitRail *shared;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ shared=[LCOrbitRail new]; });
    return shared;
}

- (instancetype)init {
    if((self=[super init])) _cells=[NSMutableArray array];
    return self;
}

- (UIColor *)accentColor {
    return [UIColor colorWithRed:.24 green:.44 blue:.88 alpha:1];
}

// ---- 画

- (void)beginInView:(UIView *)view anchor:(CGFloat)anchor left:(BOOL)left
              count:(NSInteger)count iconSize:(CGFloat)iconSize flat:(CGFloat)flat
              items:(NSArray<NSDictionary *> *)items {
    [self cancel];
    if(!view || view.bounds.size.width<=0 || view.bounds.size.height<=0) return;
    self.active=YES;
    self.left=left;
    self.anchor=RailClamp(anchor,.12,.88);
    self.items=items?:@[];
    self.count=count;
    self.iconSize=iconSize;
    self.flat=flat;
    self.progress=0;
    self.isOpen=NO;

    UIView *stage=[[UIView alloc] initWithFrame:view.bounds];
    stage.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
    stage.backgroundColor=UIColor.clearColor;
    // 这一层只负责看：触摸永远交给 App 和边上那个小热区。
    stage.userInteractionEnabled=NO;
    [view addSubview:stage];
    self.stage=stage;

    self.haloLayer=[CAShapeLayer layer];
    self.haloLayer.fillColor=UIColor.clearColor.CGColor;
    self.haloLayer.strokeColor=[self.accentColor colorWithAlphaComponent:.10].CGColor;
    self.haloLayer.lineWidth=26;
    self.haloLayer.lineCap=kCALineCapRound;
    self.haloLayer.shadowColor=self.accentColor.CGColor;
    self.haloLayer.shadowOpacity=.55;
    self.haloLayer.shadowRadius=10;
    self.haloLayer.shadowOffset=CGSizeZero;
    self.haloLayer.opacity=0;
    [stage.layer addSublayer:self.haloLayer];

    self.trackLayer=[CAShapeLayer layer];
    self.trackLayer.fillColor=UIColor.clearColor.CGColor;
    self.trackLayer.strokeColor=[UIColor.whiteColor colorWithAlphaComponent:.22].CGColor;
    self.trackLayer.lineWidth=1.6;
    self.trackLayer.lineCap=kCALineCapRound;
    self.trackLayer.opacity=0;
    [stage.layer addSublayer:self.trackLayer];

    self.handleLayer=[CAShapeLayer layer];
    self.handleLayer.fillColor=UIColor.clearColor.CGColor;
    self.handleLayer.strokeColor=[UIColor.whiteColor colorWithAlphaComponent:.62].CGColor;
    self.handleLayer.lineWidth=2.2;
    self.handleLayer.lineCap=kCALineCapRound;
    self.handleLayer.shadowColor=UIColor.whiteColor.CGColor;
    self.handleLayer.shadowOpacity=.45;
    self.handleLayer.shadowRadius=5;
    self.handleLayer.shadowOffset=CGSizeZero;
    // 呼吸只动光晕的浓度，不动 opacity：opacity 是拉开过程中要跟着进度走的。
    CABasicAnimation *breathe=[CABasicAnimation animationWithKeyPath:@"shadowOpacity"];
    breathe.fromValue=@.18;
    breathe.toValue=@.52;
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

- (void)rebuildCells {
    for(UIView *cell in self.cells) [cell removeFromSuperview];
    [self.cells removeAllObjects];
    for(NSDictionary *item in self.items) {
        UIView *cell=[[UIView alloc] initWithFrame:CGRectMake(0,0,40,40)];
        cell.userInteractionEnabled=NO;
        cell.layer.shadowColor=UIColor.blackColor.CGColor;
        cell.layer.shadowOpacity=.35;
        cell.layer.shadowRadius=6;
        cell.layer.shadowOffset=CGSizeMake(0,2);
        UIImageView *icon=[[UIImageView alloc] initWithFrame:cell.bounds];
        icon.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
        icon.contentMode=UIViewContentModeScaleAspectFill;
        icon.image=item[@"icon"];
        icon.layer.masksToBounds=YES;
        icon.tag=9401;
        [cell addSubview:icon];
        [self.stage addSubview:cell];
        [self.cells addObject:cell];
    }
}

- (void)layoutForSize:(CGSize)size insets:(UIEdgeInsets)insets {
    [self applyGeometry:FMRailGeometryMake(size.width,size.height,insets,self.count,
                                           self.iconSize,self.flat,self.left,self.anchor)];
}

- (void)applyGeometry:(FMRailGeometry)g {
    self.geometry=g;
    if(!self.stage) return;
    CGFloat icon=g.iconSize;

    // 小弧：弦长 26、弓高 4.6 的一小段，贴着边走。
    CGFloat half=13, sag=4.6;
    CGFloat radius=(half*half+sag*sag)/(2*sag);
    CGFloat cx=g.width+(radius-sag)-.6;
    NSInteger steps=40;
    UIBezierPath *handle=[UIBezierPath bezierPath];
    for(NSInteger i=0;i<=steps;i++) {
        CGFloat t=-1.0+2.0*(CGFloat)i/(CGFloat)steps;
        CGFloat p=t*asinf((float)(half/radius));
        CGPoint pt=CGPointMake(cx-radius*cos(p),g.centerY+radius*sin(p));
        if(g.left) pt.x=g.width-pt.x;
        if(i==0) [handle moveToPoint:pt]; else [handle addLineToPoint:pt];
    }
    self.handleLayer.path=handle.CGPath;
    self.handleLayer.frame=self.stage.bounds;

    // 轨：相邻图标之间留一小段短线，图标处断开。
    UIBezierPath *track=[UIBezierPath bezierPath];
    for(NSInteger i=0;i+1<g.count;i++) {
        CGPoint a=FMRailPointAt(g,FMRailTForIndex(i,g.count));
        CGPoint b=FMRailPointAt(g,FMRailTForIndex(i+1,g.count));
        CGFloat dx=b.x-a.x, dy=b.y-a.y, len=sqrtf((float)(dx*dx+dy*dy));
        if(len<=0) continue;
        CGFloat trim=icon*.5+2.5;
        if(len<=trim*2) continue;
        CGFloat ux=dx/len, uy=dy/len;
        CGPoint p1=CGPointMake(a.x+ux*trim,a.y+uy*trim);
        CGPoint p2=CGPointMake(b.x-ux*trim,b.y-uy*trim);
        [track moveToPoint:p1];
        [track addLineToPoint:p2];
    }
    self.trackLayer.path=track.CGPath;
    self.trackLayer.frame=self.stage.bounds;

    // 光晕：贴在弧的凹侧（朝屏幕边那一边）一条，很淡。
    UIBezierPath *halo=[UIBezierPath bezierPath];
    CGFloat glowRadius=MAX(40,g.radius-16);
    NSInteger hsteps=64;
    for(NSInteger i=0;i<=hsteps;i++) {
        CGFloat t=-1.0+2.0*(CGFloat)i/(CGFloat)hsteps;
        CGFloat p=t*g.halfAngle;
        CGPoint pt=CGPointMake(g.centerX-glowRadius*cos(p),g.centerY+g.radius*sin(p));
        if(g.left) pt.x=g.width-pt.x;
        if(i==0) [halo moveToPoint:pt]; else [halo addLineToPoint:pt];
    }
    self.haloLayer.path=halo.CGPath;
    self.haloLayer.frame=self.stage.bounds;

    for(NSInteger i=0;i<(NSInteger)self.cells.count;i++) {
        UIView *cell=self.cells[i];
        cell.bounds=CGRectMake(0,0,icon,icon);
        cell.center=FMRailPointAt(g,FMRailTForIndex(i,g.count));
        cell.layer.cornerRadius=icon*.245;
        cell.layer.cornerCurve=kCACornerCurveContinuous;
        for(UIView *sub in cell.subviews)
            if(sub.tag==9401) sub.layer.cornerRadius=icon*.245;
    }
    [self applyProgress:self.progress];
}

- (void)applyProgress:(CGFloat)progress {
    CGFloat p=RailClamp(progress,0,1);
    self.progress=p;
    if(!self.stage) return;
    FMRailGeometry g=self.geometry;
    CGPoint origin=CGPointMake(g.left?(g.width-g.edgeX):g.edgeX,g.centerY);
    NSInteger count=(NSInteger)self.cells.count;
    CGFloat stagger=count>1?.30:0;
    for(NSInteger i=0;i<count;i++) {
        UIView *cell=self.cells[i];
        CGFloat start=count>1?(CGFloat)i/(CGFloat)(count-1)*stagger:0;
        CGFloat local=RailSmooth(RailClamp((p-start)/fmax(.001,1-start),0,1));
        CGPoint finish=FMRailPointAt(g,FMRailTForIndex(i,g.count));
        cell.center=RailLerp(origin,finish,local);
        cell.alpha=RailSmooth(RailClamp(p*1.6,0,1));
        CGFloat scale=.55+.45*local;
        cell.transform=CGAffineTransformMakeScale(scale,scale);
    }
    self.handleLayer.opacity=(float)(1.0-RailSmooth(RailClamp(p*2.2,0,1)));
    self.trackLayer.opacity=(float)RailSmooth(RailClamp((p-.15)/.6,0,1));
    self.haloLayer.opacity=(float)(RailSmooth(RailClamp((p-.1)/.7,0,1))*.85);
    self.isOpen=p>.98;
}

- (void)setOpenProgress:(CGFloat)progress {
    if(!self.active) return;
    [self.settleLink invalidate];
    self.settleLink=nil;
    [self applyProgress:progress];
}

// 松手之后的那一下：不外乎弹回去或者停在展开，用一段指数收敛就够顺。
- (void)settleToProgress:(CGFloat)target {
    if(!self.active) return;
    self.settleTarget=RailClamp(target,0,1);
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
    self.anchor=RailClamp(anchor,.12,.88);
    UIView *host=self.stage.superview;
    if(!host) return;
    [self applyGeometry:FMRailGeometryMake(host.bounds.size.width,host.bounds.size.height,
                                           host.safeAreaInsets,self.count,self.iconSize,
                                           self.flat,self.left,self.anchor)];
}

- (void)reloadItems:(NSArray<NSDictionary *> *)items {
    if(!self.active) return;
    self.items=items?:@[];
    [self rebuildCells];
    UIView *host=self.stage.superview;
    if(host) [self applyGeometry:FMRailGeometryMake(host.bounds.size.width,host.bounds.size.height,
                                                    host.safeAreaInsets,self.count,self.iconSize,
                                                    self.flat,self.left,self.anchor)];
}

- (CGPoint)handlePoint {
    FMRailGeometry g=self.geometry;
    return CGPointMake(g.left?g.width-g.edgeX:g.edgeX,g.centerY);
}

- (void)cancel {
    [self.settleLink invalidate];
    self.settleLink=nil;
    [self.handleLayer removeAllAnimations];
    [self.stage removeFromSuperview];
    self.stage=nil;
    self.handleLayer=nil;
    self.trackLayer=nil;
    self.haloLayer=nil;
    [self.cells removeAllObjects];
    self.active=NO;
    self.isOpen=NO;
    self.progress=0;
}
@end
