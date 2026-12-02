// LCOrbitRail.m — 画一套「贴边小弧 → 图标弧轨」的东西。只画，不接触摸。
#import "LCOrbitRail.h"

// 手指离圆心超过 R + 这么多，就算推到了图标外侧（松手回桌面）。
static const CGFloat kRailHomeGap = 44;
// 手指离弧线（径向）不超过这么宽，就算压在这个图标上。
static inline CGFloat RailHoverBand(FMRailGeometry g) { return g.iconSize * .5 + 12; }
static inline CGFloat RailClamp(CGFloat x, CGFloat a, CGFloat b) { return fmax(a, fmin(b, x)); }
static inline CGFloat RailSmooth(CGFloat x) { x=RailClamp(x,0,1); return x*x*(3-2*x); }
static inline CGPoint RailLerp(CGPoint a, CGPoint b, CGFloat t) {
    return CGPointMake(a.x+(b.x-a.x)*t, a.y+(b.y-a.y)*t);
}
// 右停靠时圆心在 g.centerX；左停靠整条弧镜像，圆心也镜像。
static inline CGPoint RailCenter(FMRailGeometry g) {
    return CGPointMake(g.left ? g.width-g.centerX : g.centerX, g.centerY);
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

// 图标的平均色：光晕跟着它变色。缩成 1 像素读一下就够，结果按图标缓存。
static UIColor *RailAverageColor(UIImage *image) {
    if(!image.CGImage) return nil;
    unsigned char px[4] = {0};
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(px, 1, 1, 8, 4, space, kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    if(!ctx) return nil;
    CGContextSetInterpolationQuality(ctx, kCGInterpolationMedium);
    CGContextDrawImage(ctx, CGRectMake(0, 0, 1, 1), image.CGImage);
    CGContextRelease(ctx);
    CGFloat a = px[3] / 255.f;
    if (a < .05f) return nil;
    return [UIColor colorWithRed:(px[0] / 255.f) / a
                           green:(px[1] / 255.f) / a
                            blue:(px[2] / 255.f) / a alpha:1];
}

// ---------------------------------------------------------------------------

@interface LCOrbitRail ()
@property(nonatomic,strong) UIView *stage;
@property(nonatomic,strong) CAShapeLayer *handleLayer;
@property(nonatomic,strong) CAShapeLayer *trackLayer;
@property(nonatomic,strong) CAShapeLayer *haloLayer;
@property(nonatomic,strong) NSMutableArray<UIView *> *cells;
@property(nonatomic,strong) NSMutableDictionary<NSNumber *,UIColor *> *colorCache;
@property(nonatomic,strong) NSArray<NSDictionary *> *items;
@property(nonatomic,assign) FMRailGeometry geometry;
@property(nonatomic,assign) CGFloat progress;
@property(nonatomic,assign) CGFloat anchor;
@property(nonatomic,assign) BOOL left;
@property(nonatomic,assign) NSInteger count;
@property(nonatomic,assign) CGFloat iconSize;
@property(nonatomic,assign) CGFloat flat;
@property(nonatomic,assign) NSInteger hoverIndex;
@property(nonatomic,assign) NSInteger tier;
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
    if((self=[super init])) {
        _cells=[NSMutableArray array];
        _colorCache=[NSMutableDictionary dictionary];
        _items=@[];
        _hoverIndex=-1;
    }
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
    // 这里必须直接写 ivar：self.anchor= 会再进一次 setAnchor:，1.1.11 就是在这里爆栈闪退的。
    _anchor=RailClamp(anchor,.12,.88);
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
    self.haloLayer.strokeColor=[self.accentColor colorWithAlphaComponent:.12].CGColor;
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
    self.handleLayer.shadowColor=self.accentColor.CGColor;
    self.handleLayer.shadowOpacity=.45;
    self.handleLayer.shadowRadius=6;
    self.handleLayer.shadowOffset=CGSizeZero;
    // 小弧本身是白线，光晕是淡彩色的（随呼吸忽明忽暗）。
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

- (void)beginPreviewInView:(UIView *)view anchor:(CGFloat)anchor left:(BOOL)left
                     count:(NSInteger)count iconSize:(CGFloat)iconSize flat:(CGFloat)flat
                     items:(NSArray<NSDictionary *> *)items {
    [self beginInView:view anchor:anchor left:left count:count iconSize:iconSize
                 flat:flat items:items];
    if(!self.active) return;
    self.previewMode=YES;
    [self applyProgress:1];
}

- (void)previewCount:(NSInteger)count iconSize:(CGFloat)iconSize flat:(CGFloat)flat
               items:(NSArray<NSDictionary *> *)items {
    if(!self.active || !self.previewMode) return;
    BOOL countChanged=(count!=(NSInteger)self.count);
    self.count=count;
    self.iconSize=iconSize;
    self.flat=flat;
    if(items) self.items=items;
    if(countChanged) [self rebuildCells];
    UIView *host=self.stage.superview;
    if(!host) return;
    [self applyGeometry:FMRailGeometryMake(host.bounds.size.width,host.bounds.size.height,
                                           host.safeAreaInsets,self.count,self.iconSize,
                                           self.flat,self.left,self.anchor)];
    [self applyProgress:1];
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
    self.hoverIndex=-1;
    self.tier=0;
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
    // 收回去的过程里把高亮和「推到外侧」的状态一起清掉，别让收着的图标还放大着。
    if(p<.98 && (self.hoverIndex!=-1 || self.tier!=0)) {
        self.hoverIndex=-1;
        self.tier=0;
        [self reflectHaloColor:[self accentColor]];
    }
    self.handleLayer.opacity=(float)(1.0-RailSmooth(RailClamp(p*2.2,0,1)));
    self.trackLayer.opacity=(float)RailSmooth(RailClamp((p-.15)/.6,0,1));
    self.haloLayer.opacity=(float)(RailSmooth(RailClamp((p-.1)/.7,0,1))*.85);
    self.isOpen=p>.98;
}

// ---- 手指

// 按指尖到圆心的距离分三档：压在弧上 → 选图标；超过 R+44 → 回桌面；其余 → 什么都没选。
- (void)updatePoint:(CGPoint)point {
    if(!self.active || self.progress<.98) return;
    FMRailGeometry g=self.geometry;
    NSInteger count=(NSInteger)self.cells.count;
    if(count<=0) return;
    CGPoint c=RailCenter(g);
    CGFloat px=g.left ? g.width-point.x : point.x;
    CGFloat cx=g.left ? g.width-c.x : c.x;   // 等于 g.centerX
    CGFloat dx=px-cx, dy=point.y-c.y;
    CGFloat d=sqrtf((float)(dx*dx+dy*dy));
    NSInteger newTier=(d>g.radius+kRailHomeGap)?1:0;
    NSInteger index=-1;
    if(newTier==0 && fabs(d-g.radius)<=RailHoverBand(g)) {
        // 弧上的点满足 x = cx - R·cos(a)，y = cy + R·sin(a)，所以 a = atan2(dy, -dx)。
        CGFloat a=atan2f((float)dy,(float)-dx);
        CGFloat t=RailClamp(a/g.halfAngle,-1,1);
        index=(NSInteger)llround((t+1)*.5*(CGFloat)(count-1));
        if(index<0) index=0;
        if(index>count-1) index=count-1;
    }
    if(index!=self.hoverIndex) {
        self.hoverIndex=index;
        [self reflectHover];
    }
    if(newTier!=self.tier) {
        self.tier=newTier;
        [self reflectTier];
    }
}

- (UIColor *)colorForIndex:(NSInteger)index {
    if(index<0 || index>=(NSInteger)self.items.count) return nil;
    NSNumber *key=@(index);
    UIColor *cached=self.colorCache[key];
    if(cached) return cached;
    id icon=self.items[(NSUInteger)index][@"icon"];
    UIColor *color=[icon isKindOfClass:UIImage.class] ? RailAverageColor(icon) : nil;
    if(color) self.colorCache[key]=color;
    return color;
}

// 压着的那个图标放大一点；光晕换成它的颜色。
- (void)reflectHover {
    NSInteger count=(NSInteger)self.cells.count;
    NSInteger hover=self.hoverIndex;
    [UIView animateWithDuration:.14 delay:0 options:UIViewAnimationOptionBeginFromCurrentState|UIViewAnimationOptionAllowUserInteraction
                     animations:^{
        for(NSInteger i=0;i<count;i++) {
            CGFloat s=(i==hover)?1.28:1;
            self.cells[(NSUInteger)i].transform=CGAffineTransformMakeScale(s,s);
        }
    } completion:nil];
    [self reflectHaloColor:[self colorForIndex:hover] ?: [self accentColor]];
}

- (void)reflectHaloColor:(UIColor *)color {
    if(!color || !self.haloLayer) return;
    [CATransaction begin];
    [CATransaction setAnimationDuration:.2];
    self.haloLayer.strokeColor=[color colorWithAlphaComponent:.12].CGColor;
    self.haloLayer.shadowColor=color.CGColor;
    [CATransaction commit];
}

// 推到外侧：整条弧往里缩 20 点、图标淡到三成，告诉手指「松手就回桌面」。
- (void)reflectTier {
    BOOL home=(self.tier==1);
    FMRailGeometry g=self.geometry;
    NSInteger count=(NSInteger)self.cells.count;
    CGPoint c=RailCenter(g);
    [UIView animateWithDuration:.18 delay:0 options:UIViewAnimationOptionBeginFromCurrentState|UIViewAnimationOptionAllowUserInteraction
                     animations:^{
        for(NSInteger i=0;i<count;i++) {
            CGPoint p=FMRailPointAt(g,FMRailTForIndex(i,g.count));
            if(home) {
                CGFloat dx=c.x-p.x, dy=c.y-p.y, len=fmax(1,sqrtf((float)(dx*dx+dy*dy)));
                p=CGPointMake(p.x+dx/len*20,p.y+dy/len*20);
            }
            self.cells[(NSUInteger)i].center=p;
            self.cells[(NSUInteger)i].alpha=home?.32:1;
        }
        self.trackLayer.opacity=home?.10:1;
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
    // 直接写 ivar：self.anchor= 会再进一次本方法。
    _anchor=RailClamp(anchor,.12,.88);
    UIView *host=self.stage.superview;
    if(!host) return;
    [self applyGeometry:FMRailGeometryMake(host.bounds.size.width,host.bounds.size.height,
                                           host.safeAreaInsets,self.count,self.iconSize,
                                           self.flat,self.left,self.anchor)];
}

- (void)reloadItems:(NSArray<NSDictionary *> *)items {
    if(!self.active) return;
    self.items=items?:@[];
    [self.colorCache removeAllObjects];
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
    self.previewMode=NO;
    self.hoverIndex=-1;
    self.tier=0;
}
@end
