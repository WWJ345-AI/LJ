#import "LCOrbitWheel.h"

// Geometry, in points. Everything below is given at the reference radius and
// scales with the ring, so the wheel grows or shrinks as one piece.
static const CGFloat kWheelReferenceRadius = 118.0;
static const CGFloat kWheelDeadZone = 38.0;       // at the reference radius
// Distance from the ring to the desktop strip, at the reference radius. With
// 40-point icons this leaves 28 points of air between an icon's edge and the
// yellow arc: close enough to read as "just outside the ring", far enough
// that aiming at an outer icon never trips it.
static const CGFloat kWheelHomeGap = 48.0;
static const CGFloat kWheelArcHalfAngle = 1.33;   // ~76 degrees either side
// Centre-to-centre spacing keeps this much clear air between two icons when
// the arc has room, so a short row of apps never looks glued together.
static const CGFloat kWheelIconGap = 26.0;
// Icons are never allowed closer than this, whatever the settings ask for:
// the requested size is cut until this much air fits.
static const CGFloat kWheelMinIconAir = 4.0;
// A haptic fires only when the selection has been steady for this long.
static const CFTimeInterval kWheelHapticDebounce = 0.10;
// 1.1.8: the second ring sits this far outside the first, in points; the
// desktop strip keeps the home gap outside whichever ring is outermost. 48
// matches the built-in home gap, so the two lanes read as one wheel.
static const CGFloat kWheelOuterRingGap = 48.0;
// It holds inner × 1.4 icons, rounded: 4→6, 5→7, 6→8, 7→10, 8→11.
static const CGFloat kWheelOuterRatio = 1.4;
static const NSInteger kWheelOuterMaxCount = 12;

@interface LCOrbitWheel ()
@property(nonatomic, readwrite, getter=isActive) BOOL active;
@property(nonatomic, readwrite) NSInteger tier;
@property(nonatomic, readwrite) NSInteger hoverIndex;
@property(nonatomic, readwrite) CGFloat radius;
@property(nonatomic, readwrite) CGFloat deadZone;
@property(nonatomic, readwrite) CGFloat iconGap;
@property(nonatomic, strong) UIView *view;
@property(nonatomic, strong) NSArray<NSDictionary *> *items;
@property(nonatomic, copy) NSArray<UIImageView *> *iconViews;
@property(nonatomic, strong) CAShapeLayer *ringLayer;
@property(nonatomic, strong) CAShapeLayer *homeArcLayer;
@property(nonatomic, strong) UIImpactFeedbackGenerator *haptic;
@property(nonatomic) CGPoint center;
@property(nonatomic) CGFloat baseAngle;
@property(nonatomic) CGFloat halfAngle;
// 1.2.2: the clamped belly scale layoutInSize works with (bellyScale as set,
// defaulted to 1 and clamped to the slider's range). The bulge axis is always
// horizontal — baseAngle is 0 or π — so the squash is a plain x scale.
@property(nonatomic) CGFloat belly;
@property(nonatomic) BOOL facingLeft;
@property(nonatomic) CGFloat iconSize;
@property(nonatomic) NSInteger dockIndex;
@property(nonatomic) NSInteger arcCount;
@property(nonatomic) NSInteger lastHapticIndex;
@property(nonatomic) CFTimeInterval lastHapticAt;
// The radius as asked for, before the clamp, so a live relayout can reuse it.
@property(nonatomic) CGFloat requestedRadius;
@property(nonatomic, readwrite) BOOL iconSizeCapped;
// 1.1.8: the second ring. outerRadius is 0 while no outer ring is shown;
// outerVisibleCount is decided once per beginInView and stays fixed through
// live relayouts, so a dragged slider changes spacing, not the roster.
// (outerItems itself is declared in the header: public, nullable.)
@property(nonatomic) CGFloat outerRadius;
@property(nonatomic) CGFloat outerHalfAngle;
@property(nonatomic) NSInteger outerArcCount;
@property(nonatomic) NSInteger outerVisibleCount;
@property(nonatomic, strong) CAShapeLayer *outerRingLayer;
@property(nonatomic, strong) NSArray<UIImageView *> *outerIconViews;
@property(nonatomic, readwrite) NSInteger hoverOuterIndex;
@end

@implementation LCOrbitWheel

+ (NSInteger)outerCountForInnerCount:(NSInteger)inner {
    NSInteger want = (NSInteger)llround((CGFloat)inner * kWheelOuterRatio);
    return MIN(want, kWheelOuterMaxCount);
}

// inner + outer ≥ total with outer ≤ 1.4 × inner means inner ≥ total / 2.4.
// The floor of 4 is the slider's left stop; callers pass max ≥ 4.
// 1.1.10: the bigger circle should also hold more than the inner one whenever
// the apps allow it, so an even split (10 = 5 + 5) is tipped to 4 + 6; only
// totals too small for the floor of 4 (8 apps = 4 + 4) stay level.
+ (NSInteger)balancedInnerCountForTotal:(NSInteger)total max:(NSInteger)max {
    NSInteger inner = (NSInteger)ceil((CGFloat)total / (1.0 + kWheelOuterRatio));
    inner = MIN(inner, (total - 1) / 2);
    return MAX(4, MIN(max, inner));
}

+ (instancetype)sharedWheel {
    static LCOrbitWheel *wheel = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ wheel = [LCOrbitWheel new]; });
    return wheel;
}

- (void)beginInView:(UIView *)view
             center:(CGPoint)center
              items:(NSArray<NSDictionary *> *)items
             radius:(CGFloat)radius {
    // The caller hands outerItems over before this call; teardown clears the
    // whole outer state, so keep the roster across it.
    NSArray *outerRoster = self.outerItems;
    [self teardown];
    self.outerItems = outerRoster;
    if(!view || items.count == 0) return;
    self.active = YES;
    self.tier = 0;
    self.hoverIndex = -1;
    self.hoverOuterIndex = -1;
    self.lastHapticIndex = -1;
    self.lastHapticAt = 0;
    self.items = items;
    self.center = center;
    self.requestedRadius = radius;
    [self layoutInSize:view.bounds.size radius:radius];
    self.haptic = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
    [self.haptic prepare];

    UIView *overlay = [[UIView alloc] initWithFrame:view.bounds];
    overlay.backgroundColor = UIColor.clearColor;
    overlay.userInteractionEnabled = NO;
    overlay.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.view = overlay;
    [view addSubview:overlay];

    if(self.previewMode) [self addBeadMarkerToView:overlay];
    [self buildRingInView:overlay];
    [self buildIconsInView:overlay];
    [self animateIn];
}

// Everything that depends on the ring radius lives here, so a running wheel
// given a new radius ends up exactly where beginInView would have put it.
- (void)layoutInSize:(CGSize)size radius:(CGFloat)radius {
    CGFloat width = size.width;
    CGFloat height = size.height;
    self.radius = fmax(70, fmin(220, radius));
    // The ring scales the dead zone under the finger; icons scale with it only
    // while no fixed size is set.
    CGFloat scale = self.radius / kWheelReferenceRadius;
    NSInteger count = self.items.count;
    CGFloat baseIcon = count >= 9 ? 30 : (count >= 8 ? 32 : (count >= 6 ? 40 : 44));
    self.iconSize = self.iconSizeOverride > 0 ? self.iconSizeOverride : MAX(24, baseIcon * scale);
    self.iconGap = kWheelIconGap;
    self.deadZone = kWheelDeadZone * scale;
    // The desktop strip keeps its own distance in points, whatever the ring
    // does, so the number in the settings is the number on the screen.
    self.homeGap = self.homeGap > 0 ? fmax(12, fmin(140, self.homeGap)) : kWheelHomeGap;
    // 1.2.2: the belly scale, defaulted and clamped to the slider's range.
    self.belly = self.bellyScale > 0 ? fmax(.4, fmin(1.6, self.bellyScale)) : 1.0;
    self.facingLeft = self.center.x > width * .5;
    self.baseAngle = self.facingLeft ? M_PI : 0;
    // Shrink the arc when the bead sits near the top or bottom edge, so no
    // icon ends up outside the screen. The first limit is the original feel;
    // the second is the geometric one that matters once the ring grows.
    // 1.2.2: the arc opens as far as the spread setting asks (0 = the built-in
    // ~76°); the edge shrink still applies on top of it.
    CGFloat spread = self.spreadHalfAngle > 0 ? self.spreadHalfAngle : kWheelArcHalfAngle;
    CGFloat headroom = MIN(self.center.y, height - self.center.y);
    CGFloat available = headroom > 1 ? (headroom - 46) / MAX(headroom, 1) : 1;
    CGFloat half = spread;
    if(headroom < 240) half = MAX(.55, spread * MAX(.55, available));
    CGFloat reach = headroom - self.iconSize * .5 - 6;
    if(reach < self.radius) half = MIN(half, asin(MAX(0, reach) / MAX(self.radius, 1)));
    self.halfAngle = MAX(.55, half);
    // One entry may be pinned to the bottom of the ring instead of taking a
    // place on the arc; it then does not count toward the arc spacing.
    self.dockIndex = -1;
    self.arcCount = 0;
    for(NSInteger i = 0; i < count; i++) {
        if([self.items[(NSUInteger)i][@"dock"] boolValue]) self.dockIndex = i;
        else self.arcCount++;
    }
    // 1.1.8: the second ring, same rules at radius + gap. The count is decided
    // once per wheel (beginInView): inner × 1.4 rounded, capped at 12 and at
    // what the caller handed over. A live relayout keeps that roster and only
    // re-clamps the arc for its own radius, so no outer icon leaves the screen.
    CGFloat outer = self.radius + kWheelOuterRingGap;
    self.outerRadius = self.outerItems.count > 0 ? outer : 0;
    if(self.outerRadius > 0 && self.outerVisibleCount <= 0) {
        NSInteger want = [LCOrbitWheel outerCountForInnerCount:count];
        if(want > (NSInteger)self.outerItems.count) want = (NSInteger)self.outerItems.count;
        self.outerVisibleCount = want;
    }
    self.outerArcCount = self.outerRadius > 0 ? self.outerVisibleCount : 0;
    self.outerHalfAngle = 0;
    if(self.outerRadius > 0) {
        CGFloat outerHalf = spread;
        if(headroom < 240) outerHalf = MAX(.55, spread * MAX(.55, available));
        CGFloat outerReach = headroom - self.iconSize * .5 - 6;
        if(outerReach < outer) outerHalf = MIN(outerHalf, asin(MAX(0, outerReach) / outer));
        self.outerHalfAngle = MAX(.55, outerHalf);
    }
    // No two icons ever touch: however big the size asks for, it is cut to
    // what the tighter of the two arcs can hold with a minimum of air between
    // neighbours.
    self.iconSizeCapped = NO;
    CGFloat minPitch = CGFLOAT_MAX;
    if(self.arcCount >= 2) {
        CGFloat pitch = (2 * self.halfAngle * self.radius) / (CGFloat)(self.arcCount - 1);
        if(pitch < minPitch) minPitch = pitch;
    }
    if(self.outerArcCount >= 2) {
        CGFloat pitch = (2 * self.outerHalfAngle * self.outerRadius) / (CGFloat)(self.outerArcCount - 1);
        if(pitch < minPitch) minPitch = pitch;
    }
    if(minPitch < CGFLOAT_MAX) {
        CGFloat fits = minPitch - kWheelMinIconAir;
        if(self.iconSize > fits + .5) {
            self.iconSizeCapped = YES;
            self.iconSize = MAX(20, fits);
        }
    }
}

- (void)setRadiusLive:(CGFloat)radius {
    self.requestedRadius = radius;
    [self relayoutLive];
}

- (void)setIconSizeLive:(CGFloat)size {
    self.iconSizeOverride = size;
    [self relayoutLive];
}

- (void)relayoutLive {
    if(!self.active || !self.view) return;
    [self layoutInSize:self.view.bounds.size radius:self.requestedRadius];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.ringLayer.path = [self ringPath].CGPath;
    self.outerRingLayer.path = [self ringPathAtRadius:self.outerRadius halfAngle:self.outerHalfAngle].CGPath;
    self.homeArcLayer.path = [self tierArcPathAtRadius:[self homeArcRadius]].CGPath;
    [CATransaction commit];
    CGFloat iconSize = self.iconSize;
    for(NSInteger i = 0; i < (NSInteger)self.iconViews.count; i++) {
        UIImageView *image = self.iconViews[(NSUInteger)i];
        BOOL disc = [self.items[(NSUInteger)i][@"background"] isKindOfClass:UIColor.class];
        image.transform = CGAffineTransformIdentity;
        image.frame = CGRectMake(0, 0, iconSize, iconSize);
        image.layer.cornerRadius = disc ? iconSize * .5 : iconSize * .24;
        image.center = [self iconCenterAtIndex:i];
        [self placeRunningDot:image size:iconSize];
    }
    for(NSInteger i = 0; i < (NSInteger)self.outerIconViews.count; i++) {
        UIImageView *image = self.outerIconViews[(NSUInteger)i];
        BOOL disc = [self.outerItems[(NSUInteger)i][@"background"] isKindOfClass:UIColor.class];
        image.transform = CGAffineTransformIdentity;
        image.frame = CGRectMake(0, 0, iconSize, iconSize);
        image.layer.cornerRadius = disc ? iconSize * .5 : iconSize * .24;
        image.center = [self outerIconCenterAtIndex:i];
        [self placeRunningDot:image size:iconSize];
    }
}

- (void)setHomeGapLive:(CGFloat)gap {
    if(!self.active || !self.view) return;
    self.homeGap = fmax(12, fmin(140, gap));
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.homeArcLayer.path = [self tierArcPathAtRadius:[self homeArcRadius]].CGPath;
    [CATransaction commit];
}

// 1.2.2: the spread and belly sliders drive the same live relayout as the
// radius one — the geometry is recomputed and every path and icon lands where
// beginInView would have put it, so the thumb sees the arc open and the belly
// fill in place.
- (void)setSpreadLive:(CGFloat)radians {
    self.spreadHalfAngle = radians;
    [self relayoutLive];
}

- (void)setBellyLive:(CGFloat)scale {
    self.bellyScale = scale;
    [self relayoutLive];
}

// A preview has no bead of its own, so a stand-in shows where the wheel grows
// from.
- (void)addBeadMarkerToView:(UIView *)overlay {
    CGFloat side = 26;
    UIView *marker = [[UIView alloc] initWithFrame:CGRectMake(self.center.x - side * .5, self.center.y - side * .5, side, side)];
    marker.backgroundColor = [UIColor colorWithWhite:1 alpha:.92];
    marker.layer.cornerRadius = side * .5;
    marker.layer.shadowColor = UIColor.blackColor.CGColor;
    marker.layer.shadowOpacity = .25;
    marker.layer.shadowRadius = 6;
    marker.layer.shadowOffset = CGSizeMake(0, 3);
    marker.userInteractionEnabled = NO;
    [overlay addSubview:marker];
}

// 1.2.2: with a belly scale other than 1 the ring is an ellipse arc — the
// circular arc squashed along the (always horizontal) bulge axis around the
// bead, which is exactly where the squashed icons sit.
- (UIBezierPath *)ringPathAtRadius:(CGFloat)r halfAngle:(CGFloat)half {
    UIBezierPath *path = [UIBezierPath bezierPathWithArcCenter:self.center
                                                         radius:r
                                                     startAngle:self.baseAngle - half
                                                       endAngle:self.baseAngle + half
                                                      clockwise:self.facingLeft];
    if(self.belly != 1) {
        CGAffineTransform squash = CGAffineTransformMake(self.belly, 0, 0, 1,
                                                          self.center.x * (1 - self.belly), 0);
        [path applyTransform:squash];
    }
    return path;
}

- (UIBezierPath *)ringPath {
    return [self ringPathAtRadius:self.radius halfAngle:self.halfAngle];
}

// The desktop strip sits outside whichever ring is outermost, so with the
// second ring on the same 黄弧距离 setting measures from that ring.
- (CGFloat)homeArcRadius {
    return (self.outerRadius > 0 ? self.outerRadius : self.radius) + self.homeGap;
}

- (UIBezierPath *)tierArcPathAtRadius:(CGFloat)r {
    CGFloat span = self.halfAngle * .55;
    UIBezierPath *path = [UIBezierPath bezierPathWithArcCenter:self.center
                                                         radius:r
                                                     startAngle:self.baseAngle - span
                                                       endAngle:self.baseAngle + span
                                                      clockwise:self.facingLeft];
    // 1.2.2: the desktop strip follows the same belly squash as the ring, so
    // the yellow arc keeps its distance from the icons on both axes.
    if(self.belly != 1) {
        CGAffineTransform squash = CGAffineTransformMake(self.belly, 0, 0, 1,
                                                          self.center.x * (1 - self.belly), 0);
        [path applyTransform:squash];
    }
    return path;
}

- (void)teardown {
    [self.view removeFromSuperview];
    self.view = nil;
    self.iconViews = nil;
    self.ringLayer = nil;
    self.homeArcLayer = nil;
    self.active = NO;
    self.hoverIndex = -1;
    self.hoverOuterIndex = -1;
    self.tier = 0;
    self.outerRadius = 0;
    self.outerHalfAngle = 0;
    self.outerArcCount = 0;
    self.outerVisibleCount = 0;
    self.outerItems = nil;
    self.outerIconViews = nil;
    self.outerRingLayer = nil;
}

- (void)buildRingInView:(UIView *)overlay {
    CAShapeLayer *ring = [CAShapeLayer layer];
    ring.path = [self ringPath].CGPath;
    ring.fillColor = UIColor.clearColor.CGColor;
    ring.strokeColor = [UIColor colorWithWhite:1 alpha:.22].CGColor;
    ring.lineWidth = 1;
    ring.lineDashPattern = @[@4, @7];
    ring.opacity = 0;
    [overlay.layer addSublayer:ring];
    self.ringLayer = ring;

    // The outer lane is a touch fainter, so the inner ring stays the lead.
    if(self.outerRadius > 0) {
        CAShapeLayer *outer = [CAShapeLayer layer];
        outer.path = [self ringPathAtRadius:self.outerRadius halfAngle:self.outerHalfAngle].CGPath;
        outer.fillColor = UIColor.clearColor.CGColor;
        outer.strokeColor = [UIColor colorWithWhite:1 alpha:.16].CGColor;
        outer.lineWidth = 1;
        outer.lineDashPattern = @[@4, @7];
        outer.opacity = 0;
        [overlay.layer addSublayer:outer];
        self.outerRingLayer = outer;
    }

    CAShapeLayer *home = [self tierArcLayerAtRadius:[self homeArcRadius]
                                              color:[UIColor colorWithRed:.98 green:.78 blue:.20 alpha:1]];
    [overlay.layer addSublayer:home];
    self.homeArcLayer = home;
}

- (CAShapeLayer *)tierArcLayerAtRadius:(CGFloat)r color:(UIColor *)color {
    CAShapeLayer *layer = [CAShapeLayer layer];
    layer.path = [self tierArcPathAtRadius:r].CGPath;
    layer.fillColor = UIColor.clearColor.CGColor;
    layer.strokeColor = color.CGColor;
    layer.lineWidth = 3;
    layer.lineCap = kCALineCapRound;
    layer.opacity = 0;
    return layer;
}

// One icon view, styled the same on both rings: rounded, optional disc, the
// running dot for live items.
- (UIImageView *)iconViewForItem:(NSDictionary *)item size:(CGFloat)iconSize inView:(UIView *)overlay {
    UIImage *icon = [item[@"icon"] isKindOfClass:UIImage.class] ? item[@"icon"] : nil;
    UIImageView *image = [[UIImageView alloc] initWithImage:icon ?: [UIImage systemImageNamed:@"app.fill"]];
    image.contentMode = UIViewContentModeScaleAspectFit;
    image.frame = CGRectMake(0, 0, iconSize, iconSize);
    image.layer.cornerRadius = iconSize * .24;
    image.layer.cornerCurve = kCACornerCurveContinuous;
    image.clipsToBounds = YES;
    image.tintColor = UIColor.whiteColor;
    // A disc behind the icon keeps a pale glyph readable on any wallpaper.
    id background = item[@"background"];
    if([background isKindOfClass:UIColor.class]) {
        image.backgroundColor = background;
        image.layer.cornerRadius = iconSize * .5;
    }
    if([item[@"live"] boolValue]) [self addRunningDotToIcon:image size:iconSize];
    image.transform = CGAffineTransformMakeScale(.6, .6);
    image.alpha = 0;
    image.userInteractionEnabled = NO;
    image.isAccessibilityElement = NO;
    [overlay addSubview:image];
    return image;
}

// 1.1.8: a 3-point dot marks a running app, so "these are up" still reads at a
// glance once two rings hold a dozen icons. It lives inside the icon view, so
// the pop-in and the hover zoom carry it along for free.
- (void)addRunningDotToIcon:(UIImageView *)image size:(CGFloat)iconSize {
    UIView *dot = [[UIView alloc] initWithFrame:[self runningDotFrame:iconSize]];
    dot.tag = 9301;
    dot.backgroundColor = [UIColor colorWithRed:.20 green:.78 blue:.34 alpha:1];
    dot.layer.cornerRadius = 1.5;
    dot.layer.borderColor = [UIColor colorWithWhite:0 alpha:.35].CGColor;
    dot.layer.borderWidth = .5;
    dot.userInteractionEnabled = NO;
    [image addSubview:dot];
}
- (CGRect)runningDotFrame:(CGFloat)iconSize {
    CGFloat side = 3.0;
    CGFloat margin = iconSize * .10;
    return CGRectMake(iconSize - side - margin, margin, side, side);
}
- (void)placeRunningDot:(UIImageView *)image size:(CGFloat)iconSize {
    UIView *dot = [image viewWithTag:9301];
    if(dot) dot.frame = [self runningDotFrame:iconSize];
}

- (void)buildIconsInView:(UIView *)overlay {
    NSInteger count = self.items.count;
    // Icon size was decided in beginInView from the ring radius; both rings
    // share it, so the two lanes read as one wheel.
    CGFloat iconSize = self.iconSize;
    NSMutableArray<UIImageView *> *views = [NSMutableArray arrayWithCapacity:count];
    for(NSInteger i = 0; i < count; i++) {
        UIImageView *image = [self iconViewForItem:self.items[(NSUInteger)i] size:iconSize inView:overlay];
        image.center = [self iconCenterAtIndex:i];
        [views addObject:image];
    }
    self.iconViews = views;
    NSMutableArray<UIImageView *> *outerViews = [NSMutableArray arrayWithCapacity:(NSUInteger)self.outerVisibleCount];
    for(NSInteger i = 0; i < self.outerVisibleCount; i++) {
        UIImageView *image = [self iconViewForItem:self.outerItems[(NSUInteger)i] size:iconSize inView:overlay];
        image.center = [self outerIconCenterAtIndex:i];
        [outerViews addObject:image];
    }
    self.outerIconViews = outerViews;
}

- (NSInteger)arcOrdinalForIndex:(NSInteger)index {
    NSInteger ordinal = 0;
    for(NSInteger i = 0; i < index && i < (NSInteger)self.items.count; i++)
        if(![self.items[(NSUInteger)i][@"dock"] boolValue]) ordinal++;
    return ordinal;
}

- (NSInteger)arcIndexForOrdinal:(NSInteger)ordinal {
    NSInteger seen = 0;
    for(NSInteger i = 0; i < (NSInteger)self.items.count; i++) {
        if([self.items[(NSUInteger)i][@"dock"] boolValue]) continue;
        if(seen == ordinal) return i;
        seen++;
    }
    return -1;
}

// Few apps sit around the middle of the arc instead of being spread across the
// whole half circle; many apps still use the full arc. Both rings share the
// formula; each brings its own radius and clamped half-angle.
- (CGFloat)angleForOrdinal:(NSInteger)ordinal count:(NSInteger)count
                    radius:(CGFloat)radius halfAngle:(CGFloat)halfAngle {
    if(count <= 1) return self.baseAngle;
    CGFloat step = (self.iconSize + self.iconGap) / MAX(radius, 1);
    CGFloat span = step * (CGFloat)(count - 1);
    CGFloat half = MIN(halfAngle, span * .5);
    CGFloat t = (CGFloat)ordinal / (CGFloat)(count - 1);
    return self.baseAngle - half + t * (half * 2);
}

- (CGPoint)iconCenterAtIndex:(NSInteger)index {
    if(index == self.dockIndex) {
        // Pinned straight below the bead: always reachable, never off screen.
        CGFloat h = self.view ? self.view.bounds.size.height : 0;
        CGFloat y = self.center.y + self.radius;
        if(h > 0) y = MIN(y, h - self.iconSize * .5 - 6);
        return CGPointMake(self.center.x, y);
    }
    CGFloat angle = [self angleForOrdinal:[self arcOrdinalForIndex:index] count:self.arcCount
                                   radius:self.radius halfAngle:self.halfAngle];
    // 1.2.2: the belly squash hits the bulge axis only, so the icons keep
    // their angles (the spread setting owns those) and only the belly moves.
    return CGPointMake(self.center.x + cos(angle) * self.radius * self.belly,
                       self.center.y + sin(angle) * self.radius);
}

// Outer entries have no dock concept, so the arc ordinal is the item index.
- (CGPoint)outerIconCenterAtIndex:(NSInteger)index {
    CGFloat angle = [self angleForOrdinal:index count:self.outerArcCount
                                   radius:self.outerRadius halfAngle:self.outerHalfAngle];
    return CGPointMake(self.center.x + cos(angle) * self.outerRadius * self.belly,
                        self.center.y + sin(angle) * self.outerRadius);
}

- (void)animateIn {
    if(self.previewMode) {
        // A preview simply has to be there: no pop, no spring, nothing to wait
        // for while a thumb is moving.
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        self.ringLayer.opacity = 1;
        if(self.outerRingLayer) self.outerRingLayer.opacity = 1;
        // The desktop strip normally lights up only once the finger has
        // crossed into it; a preview has no finger, so it shows from the start
        // or the "yellow arc distance" slider would move something invisible.
        self.homeArcLayer.opacity = 1;
        [CATransaction commit];
        for(UIImageView *image in self.iconViews) {
            image.transform = CGAffineTransformIdentity;
            image.alpha = 1;
        }
        for(UIImageView *image in self.outerIconViews) {
            image.transform = CGAffineTransformIdentity;
            image.alpha = 1;
        }
        return;
    }
    [CATransaction begin];
    [CATransaction setAnimationDuration:.12];
    self.ringLayer.opacity = 1;
    if(self.outerRingLayer) self.outerRingLayer.opacity = 1;
    [CATransaction commit];
    [self.iconViews enumerateObjectsUsingBlock:^(UIImageView *image, NSUInteger index, BOOL *stop) {
        [UIView animateWithDuration:.34 delay:index * .018
             usingSpringWithDamping:.62 initialSpringVelocity:.3
                            options:UIViewAnimationOptionAllowUserInteraction
                         animations:^{
            image.transform = CGAffineTransformIdentity;
            image.alpha = 1;
        } completion:nil];
    }];
    [self.outerIconViews enumerateObjectsUsingBlock:^(UIImageView *image, NSUInteger index, BOOL *stop) {
        [UIView animateWithDuration:.34 delay:(self.iconViews.count + index) * .018
             usingSpringWithDamping:.62 initialSpringVelocity:.3
                            options:UIViewAnimationOptionAllowUserInteraction
                         animations:^{
            image.transform = CGAffineTransformIdentity;
            image.alpha = 1;
        } completion:nil];
    }];
}

- (void)updatePoint:(CGPoint)point {
    if(!self.active) return;
    CGFloat dx = point.x - self.center.x;
    CGFloat dy = point.y - self.center.y;
    // 1.2.2: the ring is squashed along the bulge axis, so the finger is
    // un-squashed into circle space first; every distance and angle below then
    // lands exactly on the parametric angles the icons were laid out at. The
    // dock check keeps the raw point — the dock sits on the y axis, where the
    // squash moves nothing.
    if(self.belly != 1) dx = dx / self.belly;
    CGFloat distance = hypot(dx, dy);

    // Tier by distance from the bead: past the outermost ring plus the gap is
    // the desktop strip.
    NSInteger tier = distance >= [self homeArcRadius] ? 1 : 0;
    if(tier != self.tier) {
        self.tier = tier;
        [self reflectTier];
        [self fireTierHaptic:tier];
    }

    NSInteger index = -1;
    NSInteger outerIndex = -1;
    if(tier == 0 && distance >= self.deadZone) {
        // The pinned entry sits off the arc, so it is matched by distance
        // instead of by angle. It is the one that is always under the finger,
        // and it belongs to the inner ring only.
        if(self.dockIndex >= 0) {
            CGPoint dock = [self iconCenterAtIndex:self.dockIndex];
            if(hypot(point.x - dock.x, point.y - dock.y) <= self.iconSize) index = self.dockIndex;
        }
        if(index < 0) {
            // 1.1.8: two lanes — the finger belongs to whichever ring it is
            // circling, then the same angle match as before runs on that arc.
            BOOL outer = self.outerRadius > 0
                && fabs(distance - self.outerRadius) < fabs(distance - self.radius);
            if(outer) outerIndex = [self outerIndexForOffsetX:dx dy:dy];
            else if(self.arcCount > 0) {
                CGFloat relative = atan2(dy, dx) - self.baseAngle;
                while(relative > M_PI) relative -= 2 * M_PI;
                while(relative < -M_PI) relative += 2 * M_PI;
                // Same arc the icons were laid out on, so a finger on an icon always
                // picks that icon.
                CGFloat step = (self.iconSize + self.iconGap) / MAX(self.radius, 1);
                CGFloat span = step * (CGFloat)(self.arcCount - 1);
                CGFloat half = MIN(self.halfAngle, span * .5);
                CGFloat t = self.arcCount <= 1 ? .5 : (relative + half) / (half * 2);
                t = MIN(MAX(t, 0), 1);
                NSInteger ordinal = (NSInteger)llround(t * (CGFloat)(self.arcCount - 1));
                if(ordinal < 0) ordinal = 0;
                if(ordinal > self.arcCount - 1) ordinal = self.arcCount - 1;
                index = [self arcIndexForOrdinal:ordinal];
            }
        }
    }
    if(index != self.hoverIndex || outerIndex != self.hoverOuterIndex)
        [self reflectHover:index outerIndex:outerIndex];
}

// 1.1.8: the outer arc runs the same angle match as the inner one, with its
// own radius, spacing and clamped half-angle. No dock entries out there, so
// the arc ordinal is the item index.
- (NSInteger)outerIndexForOffsetX:(CGFloat)dx dy:(CGFloat)dy {
    if(self.outerArcCount <= 0) return -1;
    CGFloat relative = atan2(dy, dx) - self.baseAngle;
    while(relative > M_PI) relative -= 2 * M_PI;
    while(relative < -M_PI) relative += 2 * M_PI;
    CGFloat step = (self.iconSize + self.iconGap) / MAX(self.outerRadius, 1);
    CGFloat span = step * (CGFloat)(self.outerArcCount - 1);
    CGFloat half = MIN(self.outerHalfAngle, span * .5);
    CGFloat t = self.outerArcCount <= 1 ? .5 : (relative + half) / (half * 2);
    t = MIN(MAX(t, 0), 1);
    NSInteger ordinal = (NSInteger)llround(t * (CGFloat)(self.outerArcCount - 1));
    if(ordinal < 0) ordinal = 0;
    if(ordinal > self.outerArcCount - 1) ordinal = self.outerArcCount - 1;
    return ordinal;
}

- (void)reflectTier {
    BOOL home = self.tier >= 1;
    [CATransaction begin];
    [CATransaction setAnimationDuration:.16];
    self.ringLayer.opacity = home ? .35 : 1;
    if(self.outerRingLayer) self.outerRingLayer.opacity = home ? .35 : 1;
    self.homeArcLayer.opacity = home ? 1 : 0;
    [CATransaction commit];
}

- (void)reflectHover:(NSInteger)index outerIndex:(NSInteger)outerIndex {
    _hoverIndex = index;
    _hoverOuterIndex = outerIndex;
    NSInteger count = self.iconViews.count;
    for(NSInteger i = 0; i < count; i++) {
        UIImageView *image = self.iconViews[i];
        BOOL selected = (outerIndex < 0 && i == index);
        // Only the icon under the finger grows. Everything keeps normal
        // brightness, so the ring never looks dimmed.
        CGFloat scale = selected ? 1.5 : 1;
        [UIView animateWithDuration:.16 delay:0 options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                         animations:^{
            image.transform = CGAffineTransformMakeScale(scale, scale);
            image.alpha = 1;
        } completion:nil];
        image.layer.shadowColor = UIColor.blackColor.CGColor;
        image.layer.shadowOpacity = selected ? .32 : 0;
        image.layer.shadowRadius = selected ? 10 : 0;
        image.layer.shadowOffset = CGSizeMake(0, selected ? 5 : 0);
    }
    NSInteger outerCount = self.outerIconViews.count;
    for(NSInteger i = 0; i < outerCount; i++) {
        UIImageView *image = self.outerIconViews[i];
        BOOL selected = (i == outerIndex);
        // Only the icon under the finger grows. Everything keeps normal
        // brightness, so the ring never looks dimmed.
        CGFloat scale = selected ? 1.5 : 1;
        [UIView animateWithDuration:.16 delay:0 options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                         animations:^{
            image.transform = CGAffineTransformMakeScale(scale, scale);
            image.alpha = 1;
        } completion:nil];
        image.layer.shadowColor = UIColor.blackColor.CGColor;
        image.layer.shadowOpacity = selected ? .32 : 0;
        image.layer.shadowRadius = selected ? 10 : 0;
        image.layer.shadowOffset = CGSizeMake(0, selected ? 5 : 0);
    }
    if(index >= 0 || outerIndex >= 0) [self fireHoverHaptic];
}

- (void)fireHoverHaptic {
    CFTimeInterval now = CACurrentMediaTime();
    if(self.lastHapticIndex == self.hoverIndex && now - self.lastHapticAt < kWheelHapticDebounce) return;
    self.lastHapticIndex = self.hoverIndex;
    self.lastHapticAt = now;
    [self.haptic impactOccurredWithIntensity:.42];
    [self.haptic prepare];
}

- (void)fireTierHaptic:(NSInteger)tier {
    if(tier == 0) return;
    [self.haptic impactOccurredWithIntensity:.6];
    [self.haptic prepare];
}

- (void)cancel {
    self.previewMode = NO;
    if(!self.active) { [self teardown]; return; }
    UIView *view = self.view;
    NSArray<UIImageView *> *icons = [self.iconViews arrayByAddingObjectsFromArray:self.outerIconViews ?: @[]];
    CAShapeLayer *ring = self.ringLayer, *outer = self.outerRingLayer, *home = self.homeArcLayer;
    self.active = NO;
    [CATransaction begin];
    [CATransaction setAnimationDuration:.14];
    ring.opacity = 0;
    if(outer) outer.opacity = 0;
    home.opacity = 0;
    [CATransaction commit];
    [UIView animateWithDuration:.16 animations:^{
        for(UIImageView *image in icons) { image.alpha = 0; image.transform = CGAffineTransformMakeScale(.7, .7); }
    } completion:^(BOOL finished) {
        [view removeFromSuperview];
    }];
    self.view = nil;
    self.iconViews = nil;
    self.outerIconViews = nil;
    self.ringLayer = nil;
    self.outerRingLayer = nil;
    self.homeArcLayer = nil;
    self.hoverIndex = -1;
    self.hoverOuterIndex = -1;
    self.tier = 0;
}

@end
