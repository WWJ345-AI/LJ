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
// 1.2.2: how far the arc opens on both sides, in radians (half angle).
// 0 means the built-in default (~76°). The screen-edge shrink still applies
// on top, so icons never leave the screen. Set before beginInView:….
@property(nonatomic, assign) CGFloat spreadHalfAngle;
// 1.2.2: how plump the arc's belly is. 1 = the current circular arc; below 1
// the arc flattens (the middle pulls in toward the chord), above 1 it bulges
// out. The icons' angles follow spreadHalfAngle only — the two settings are
// independent. Set before beginInView:…; 0 is treated as 1.
@property(nonatomic, assign) CGFloat bellyScale;
// Fixed icon size in points; 0 (the default) sizes the icons from the ring.
@property(nonatomic, assign) CGFloat iconSizeOverride;
// YES once a layout has had to cut the requested icon size so the icons on the
// arc keep a minimum of air between them.
@property(nonatomic, readonly) BOOL iconSizeCapped;

// 1.1.8: an optional second, larger ring of extra apps, 48 points outside the
// first. Set before beginInView:…; the wheel lays out inner × 1.4 of them,
// rounded (4→6 … 8→11), capped at 12, by the same rules as the first.
@property(nonatomic, copy, nullable) NSArray<NSDictionary *> *outerItems;
// -1 unless the finger is on an outer-ring icon; otherwise the index into
// outerItems of the highlighted one. Read together with tier and hoverIndex
// on release: tier 1 means home, hoverOuterIndex wins over hoverIndex.
@property(nonatomic, readonly) NSInteger hoverOuterIndex;

// 1.1.9: the second ring's icon count for a first-ring count — inner × 1.4
// rounded, capped at 12 — the one place the ratio lives.
+ (NSInteger)outerCountForInnerCount:(NSInteger)inner;
// 1.1.9: how many of `total` candidates the first ring should take when the
// second ring is on, so neither ring ends up nearly empty: ceil(total / 2.4)
// (the inner share that leaves the outer's 1.4× its room), at least 4, at
// most `max` (the slider). 8 apps → 4 + 4; 14 and up → slider + 1.4×, as before.
+ (NSInteger)balancedInnerCountForTotal:(NSInteger)total max:(NSInteger)max;

// items: @{@"icon": UIImage, @"title": NSString, @"payload": id}
// An item may also carry @"live": @YES (a running app: a small dot marks it),
// @"dock": @YES to be pinned to the bottom of the arc,
// and @"background": UIColor to sit on a disc. radius is the ring radius in
// points; icon size, icon spacing and the dead zone all scale with it, so one
// number grows or shrinks the whole wheel as a piece.
// The view is a full-screen transparent overlay added to `view`; it never
// receives touches itself.
- (void)beginInView:(UIView *)view
             center:(CGPoint)center
              items:(NSArray<NSDictionary *> *)items
             radius:(CGFloat)radius;
- (void)updatePoint:(CGPoint)point;
// Re-lays out a running wheel around a new ring radius. Icons, their spacing,
// the dead zone and the desktop strip follow exactly as in beginInView, but
// nothing is torn down, so a thumb dragging a slider sees it move in place.
- (void)setRadiusLive:(CGFloat)radius;
// Gives a running wheel a fixed icon size (0 = back to following the ring).
- (void)setIconSizeLive:(CGFloat)size;
// Moves the desktop strip of a running wheel nearer or further from the ring.
- (void)setHomeGapLive:(CGFloat)gap;
// 1.2.2: re-lays out a running wheel around a new arc half angle (radians).
// The dashed ring, the yellow strip and the icons open and close in place.
- (void)setSpreadLive:(CGFloat)radians;
// 1.2.2: gives a running wheel a new belly scale (1 = circular arc).
- (void)setBellyLive:(CGFloat)scale;
- (void)cancel;

@end

NS_ASSUME_NONNULL_END
