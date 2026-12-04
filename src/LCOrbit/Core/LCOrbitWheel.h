// LCOrbitWheel — a radial mini-switcher that grows out of the floating bead.
//
// The finger never leaves the screen: pulling the bead inward opens a half ring
// of app icons, the angle under the finger picks one, and pushing further out
// lands on the desktop strip. No action happens here; the caller reads `tier`
// and `hoverIndex` on release and does whatever the gesture asked for.
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface LCOrbitWheel : NSObject

+ (instancetype)sharedWheel;

@property(nonatomic, readonly, getter=isActive) BOOL active;
// 0 while the finger is over the icons, 1 once it is pushed past the ring into
// the "back to the desktop" strip.
@property(nonatomic, readonly) NSInteger tier;
// -1 when the finger is still inside the dead zone.
@property(nonatomic, readonly) NSInteger hoverIndex;
@property(nonatomic, readonly) CGFloat radius;
// Set before beginInView:… to show the wheel as a live preview on the settings
// page: it appears without the pop-in animation, marks the spot the bead sits
// on and never fires a haptic.
@property(nonatomic, assign) BOOL previewMode;
// Air between the ring and the desktop strip, in points, not scaled with the
// ring. Set before beginInView:…; 0 means the built-in default.
@property(nonatomic, assign) CGFloat homeGap;
// v1.3: the wheel's shape, as three decoupled visual dimensions. Each one
// owns exactly one thing on screen, so dragging any slider leaves the other
// two untouched:
//   reach — how far the middle icon sits from the bead (the wheel stretches
//           out toward the screen centre);
//   span  — the full vertical opening between the two end icons (the chord);
//   bulge — how far the middle icon sits beyond that chord (the sagitta;
//           0 is a straight vertical line, = reach is a semicircle).
// Derived per layout: halfAngle = acos(1 - bulge/reach),
// radius = (span/2)/sin(halfAngle), belly = reach/radius. The screen-edge
// shrink still clamps the half angle on top, so icons never leave the screen.
- (void)setShapeReach:(CGFloat)reach span:(CGFloat)span bulge:(CGFloat)bulge;
// Fixed icon size in points; 0 (the default) sizes the icons from the ring.
@property(nonatomic, assign) CGFloat iconSizeOverride;
// YES once a layout has had to cut the requested icon size so the icons on the
// arc keep a minimum of air between them.
@property(nonatomic, readonly) BOOL iconSizeCapped;
// v1.3.13: background effect layers behind the whole wheel (set before
// beginInView:…; both default NO = the plain see-through wheel of old).
// v1.3.14: glass is TRUE clear glass — a flat translucent white veil (no
// blur at all; the content under it stays perfectly legible). Alpha amounts:
// dimAlpha (black) and glassAlpha (white), 0…0.6, defaults 0.18 / 0.25.
@property(nonatomic, assign) BOOL dimBackground;
@property(nonatomic, assign) CGFloat dimAlpha;
@property(nonatomic, assign) BOOL glassBackground;
@property(nonatomic, assign) CGFloat glassAlpha;

// items: @{@"icon": UIImage, @"title": NSString, @"payload": id}
// An item may also carry @"dock": @YES to be pinned to the bottom of the arc,
// and @"background": UIColor to sit on a disc. The shape is whatever
// setShapeReach:span:bulge: last set (the built-in arc until then); icon size
// and the dead zone scale with it.
// v1.3.4: an item may carry @"ring": @YES to sit on the second, outer ring —
// an arc scaled 1.55× from the same shape triple. Outer icons are the SAME
// size as the inner ones (the visual hierarchy is the radial air, not smaller
// icons); the outer arc flattens itself to stay on screen, and the wheel
// falls back to one ring when the shape is too tight for two.
// The view is a full-screen transparent overlay added to `view`; it never
// receives touches itself.
- (void)beginInView:(UIView *)view
              center:(CGPoint)center
                items:(NSArray<NSDictionary *> *)items;
- (void)updatePoint:(CGPoint)point;
// v1.3: re-lays out a running wheel around a new shape triple. The dashed
// ring, the yellow strip and the icons all move in place — nothing is torn
// down, so a thumb dragging a slider sees it happen live.
- (void)setShapeLiveReach:(CGFloat)reach span:(CGFloat)span bulge:(CGFloat)bulge;
// Gives a running wheel a fixed icon size (0 = back to following the shape).
- (void)setIconSizeLive:(CGFloat)size;
// Moves the desktop strip of a running wheel nearer or further from the ring.
- (void)setHomeGapLive:(CGFloat)gap;
// v1.3.14: retints a RUNNING wheel's background veil live (alpha 0…0.6;
// dim=YES the black veil, NO the white glass). No rebuild, no flicker.
- (void)setBackgroundAlphaLive:(CGFloat)alpha dim:(BOOL)dim;
- (void)cancel;

@end

NS_ASSUME_NONNULL_END
