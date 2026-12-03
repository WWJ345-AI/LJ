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
// v1.3: the clamped belly scale layoutInSize works with (bellyScale as set,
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
@end

@implementation LCOrbitWheel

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
    [self teardown];
    if(!view || items.count == 0) return;
    self.active = YES;
    self.tier = 0;
    self.hoverIndex = -1;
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
    // v1.3: the belly scale, defaulted and clamped to the slider's range.
    self.belly = self.bellyScale > 0 ? fmax(.4, fmin(1.6, self.bellyScale)) : 1.0;
    self.facingLeft = self.center.x > width * .5;
    self.baseAngle = self.facingLeft ? M_PI : 0;
    // Shrink the arc when the bead sits near the top or bottom edge, so no
    // icon ends up outside the screen. The first limit is the original feel;
    // the second is the geometric one that matters once the ring grows.
    // v1.3: the arc opens as far as the spread setting asks (0 = the built-in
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
    // No two icons ever touch: however big the size asks for, it is cut to
    // what the arc can hold with a minimum of air between neighbours.
    self.iconSizeCapped = NO;
    if(self.arcCount >= 2) {
        CGFloat pitch = (2 * self.halfAngle * self.radius) / (CGFloat)(self.arcCount - 1);
        CGFloat fits = pitch - kWheelMinIconAir;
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
    self.homeArcLayer.path = [self tierArcPathAtRadius:self.radius + self.homeGap].CGPath;
    [CATransaction commit];
    CGFloat iconSize = self.iconSize;
    for(NSInteger i = 0; i < (NSInteger)self.iconViews.count; i++) {
        UIImageView *image = self.iconViews[(NSUInteger)i];
        BOOL disc = [self.items[(NSUInteger)i][@"background"] isKindOfClass:UIColor.class];
        image.transform = CGAffineTransformIdentity;
        image.frame = CGRectMake(0, 0, iconSize, iconSize);
        image.layer.cornerRadius = disc ? iconSize * .5 : iconSize * .24;
        image.center = [self iconCenterAtIndex:i];
    }
}

- (void)setHomeGapLive:(CGFloat)gap {
    if(!self.active || !self.view) return;
    self.homeGap = fmax(12, fmin(140, gap));
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.homeArcLayer.path = [self tierArcPathAtRadius:self.radius + self.homeGap].CGPath;
    [CATransaction commit];
}

// v1.3: the spread and belly sliders drive the same live relayout as the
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

// v1.3: with a belly scale other than 1 the ring is an ellipse arc — the
// circular arc squashed along the (always horizontal) bulge axis around the
// bead, which is exactly where the squashed icons sit.
- (UIBezierPath *)ringPath {
    UIBezierPath *path = [UIBezierPath bezierPathWithArcCenter:self.center
                                                         radius:self.radius
                                                     startAngle:self.baseAngle - self.halfAngle
                                                       endAngle:self.baseAngle + self.halfAngle
                                                      clockwise:self.facingLeft];
    if(self.belly != 1) {
        CGAffineTransform squash = CGAffineTransformMake(self.belly, 0, 0, 1,
                                                          self.center.x * (1 - self.belly), 0);
        [path applyTransform:squash];
    }
    return path;
}

- (UIBezierPath *)tierArcPathAtRadius:(CGFloat)r {
    CGFloat span = self.halfAngle * .55;
    UIBezierPath *path = [UIBezierPath bezierPathWithArcCenter:self.center
                                                         radius:r
                                                     startAngle:self.baseAngle - span
                                                       endAngle:self.baseAngle + span
                                                      clockwise:self.facingLeft];
    // v1.3: the desktop strip follows the same belly squash as the ring, so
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
    self.tier = 0;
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

    CAShapeLayer *home = [self tierArcLayerAtRadius:self.radius + self.homeGap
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

- (void)buildIconsInView:(UIView *)overlay {
    NSInteger count = self.items.count;
    // Icon size was decided in beginInView from the ring radius.
    CGFloat iconSize = self.iconSize;
    NSMutableArray<UIImageView *> *views = [NSMutableArray arrayWithCapacity:count];
    for(NSInteger i = 0; i < count; i++) {
        NSDictionary *item = self.items[i];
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
        image.center = [self iconCenterAtIndex:i];
        image.transform = CGAffineTransformMakeScale(.6, .6);
        image.alpha = 0;
        image.userInteractionEnabled = NO;
        image.isAccessibilityElement = NO;
        [overlay addSubview:image];
        [views addObject:image];
    }
    self.iconViews = views;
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
// whole half circle; many apps still use the full arc.
- (CGFloat)angleForOrdinal:(NSInteger)ordinal count:(NSInteger)count {
    if(count <= 1) return self.baseAngle;
    CGFloat step = (self.iconSize + self.iconGap) / MAX(self.radius, 1);
    CGFloat span = step * (CGFloat)(count - 1);
    CGFloat half = MIN(self.halfAngle, span * .5);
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
    CGFloat angle = [self angleForOrdinal:[self arcOrdinalForIndex:index] count:self.arcCount];
    // v1.3: the belly squash hits the bulge axis only, so the icons keep
    // their angles (the spread setting owns those) and only the belly moves.
    return CGPointMake(self.center.x + cos(angle) * self.radius * self.belly,
                       self.center.y + sin(angle) * self.radius);
}

- (void)animateIn {
    if(self.previewMode) {
        // A preview simply has to be there: no pop, no spring, nothing to wait
        // for while a thumb is moving.
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        self.ringLayer.opacity = 1;
        // The desktop strip normally lights up only once the finger has
        // crossed into it; a preview has no finger, so it shows from the start
        // or the "yellow arc distance" slider would move something invisible.
        self.homeArcLayer.opacity = 1;
        [CATransaction commit];
        for(UIImageView *image in self.iconViews) {
            image.transform = CGAffineTransformIdentity;
            image.alpha = 1;
        }
        return;
    }
    [CATransaction begin];
    [CATransaction setAnimationDuration:.12];
    self.ringLayer.opacity = 1;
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
}

- (void)updatePoint:(CGPoint)point {
    if(!self.active) return;
    CGFloat dx = point.x - self.center.x;
    CGFloat dy = point.y - self.center.y;
    // v1.3: the ring is squashed along the bulge axis, so the finger is
    // un-squashed into circle space first; every distance and angle below then
    // lands exactly on the parametric angles the icons were laid out at. The
    // dock check keeps the raw point — the dock sits on the y axis, where the
    // squash moves nothing.
    if(self.belly != 1) dx = dx / self.belly;
    CGFloat distance = hypot(dx, dy);

    // Tier by distance from the bead: past the ring plus the gap is the
    // desktop strip.
    NSInteger tier = distance >= self.radius + self.homeGap ? 1 : 0;
    if(tier != self.tier) {
        self.tier = tier;
        [self reflectTier];
        [self fireTierHaptic:tier];
    }

    NSInteger index = -1;
    if(tier == 0 && distance >= self.deadZone) {
        // The pinned entry sits off the arc, so it is matched by distance
        // instead of by angle. It is the one that is always under the finger.
        if(self.dockIndex >= 0) {
            CGPoint dock = [self iconCenterAtIndex:self.dockIndex];
            if(hypot(point.x - dock.x, point.y - dock.y) <= self.iconSize) index = self.dockIndex;
        }
        if(index < 0 && self.arcCount > 0) {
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
    if(index != self.hoverIndex) [self reflectHover:index];
}

- (void)reflectTier {
    BOOL home = self.tier >= 1;
    [CATransaction begin];
    [CATransaction setAnimationDuration:.16];
    self.ringLayer.opacity = home ? .35 : 1;
    self.homeArcLayer.opacity = home ? 1 : 0;
    [CATransaction commit];
}

- (void)reflectHover:(NSInteger)index {
    _hoverIndex = index;
    NSInteger count = self.iconViews.count;
    for(NSInteger i = 0; i < count; i++) {
        UIImageView *image = self.iconViews[i];
        BOOL selected = (i == index);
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
    if(index >= 0) [self fireHoverHaptic];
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
    NSArray<UIImageView *> *icons = self.iconViews;
    CAShapeLayer *ring = self.ringLayer, *home = self.homeArcLayer;
    self.active = NO;
    [CATransaction begin];
    [CATransaction setAnimationDuration:.14];
    ring.opacity = 0;
    home.opacity = 0;
    [CATransaction commit];
    [UIView animateWithDuration:.16 animations:^{
        for(UIImageView *image in icons) { image.alpha = 0; image.transform = CGAffineTransformMakeScale(.7, .7); }
    } completion:^(BOOL finished) {
        [view removeFromSuperview];
    }];
    self.view = nil;
    self.iconViews = nil;
    self.ringLayer = nil;
    self.homeArcLayer = nil;
    self.hoverIndex = -1;
    self.tier = 0;
}

@end
