// LCOrbitEdgeWheel — 侧滑轮盘：贴边的一段小弧，按住往里拉，长出两排 App 图标（扁平弧）。
//
// 这一层只画，不接触摸：唯一的入口是 FMManager 放在边上的那个小热区。
// 几何由「弦长 / 弓高 / 半径」三个量推出来：
//   chord = 设置里的「弧度的大小」（内排首尾图标中心的直线距离，放不下时按屏高压短）
//   sag   = chord/2 * flat          // 弓高，flat 就是设置里的「扁平度」
//   R     = (half^2 + sag^2) / (2*sag)
//   halfAngle = asin(half / R)      // 只由 flat 决定：0.27 → 30.2°，1.0 → 90°（半圆，1.1.8 的样子）
// 外排和内排同一圆心、同一段角度，半径多一个图标身位，所以外排弧更长、能多放图标。
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

typedef struct {
    NSInteger innerCount;    // 内排图标数（滑杆 3–12）
    NSInteger outerCount;    // 外排图标数（内排 × 1.4 四舍五入）
    CGFloat iconSize;        // 图标边长（滑杆 32–48）
    CGFloat chord;           // 弧度的大小（滑杆 160–560）
    CGFloat flat;            // 扁平度（滑杆 0.05–1.00）
    CGFloat homeDistance;    // 距离：手指离外排再往里这么多，松手回桌面（滑杆 20–120）
} FMEdgeWheelConfig;

typedef struct {
    CGFloat width;        // 宿主宽度，左停靠镜像时要用
    CGFloat iconSize;     // 压缩后的实际图标边长
    BOOL iconCapped;      // 图标被压小过（标签要提示）
    CGFloat chord;        // 内排首尾图标中心距（可能比滑杆值短）
    CGFloat sag;          // 内排弓高
    CGFloat radius;       // 内排半径
    CGFloat radiusOuter;  // 外排半径（0 = 没有外排）
    CGFloat halfAngle;    // 半张角（弧度）
    CGFloat edgeX;        // 内排两端所在的 x（图标中心离屏幕边 22 点）
    CGFloat centerX;      // 右停靠时的圆心 x，左停靠不镜像
    CGFloat centerY;      // 弧的中点 y
    NSInteger innerCount;
    NSInteger outerCount;
    CGFloat pitchInner;   // 内排相邻图标中心距（沿弧量）
    CGFloat pitchOuter;   // 外排相邻图标中心距
    BOOL left;
} FMEdgeWheelGeometry;

extern FMEdgeWheelGeometry FMEdgeWheelGeometryMake(CGFloat width, CGFloat height, UIEdgeInsets insets,
                                                    FMEdgeWheelConfig config, BOOL left, CGFloat anchor);
// t ∈ [-1,1]：-1 是上端，0 是中点（最靠里那一点），1 是下端。radius 传内排或外排半径。左停靠已经镜像好。
extern CGPoint FMEdgeWheelPointAt(FMEdgeWheelGeometry geo, CGFloat t, CGFloat radius);
// 一排 count 个图标均匀铺在弧上的 t 值，按「中间往两边」排好：第 0 个在正中，第 1 个在一边，
// 第 2 个在另一边，依次往外。tOut[0..count-1] 就是第 i 新的图标该站的 t。
extern void FMEdgeWheelCenterOutT(NSInteger count, CGFloat *tOut);
// 外排数量：内排 × 1.4 四舍五入（3→4，7→10，12→17）。
extern NSInteger FMEdgeWheelOuterCount(NSInteger inner);

// 后台预览：轮盘展开时垫在弧后面的一层，把正在运行的任务画成卡片。
// grid=NO 是卡片堆叠（iPhone 样式），grid=YES 是网格（iPad 样式）。
@interface LCOrbitEdgeWheelBackdrop : UIView
@property(nonatomic,assign) BOOL grid;
// 每张卡片：@{@"icon": UIImage, @"title": NSString, @"payload": id}
@property(nonatomic,copy) NSArray<NSDictionary *> *tasks;
// 弧占掉的那一侧不摆卡片：insets.left / insets.right 就是两边要让出的宽度。
@property(nonatomic,assign) UIEdgeInsets contentInsets;
// 压着的图标对应哪张卡片：按 payload 相等来对。
@property(nonatomic,strong,nullable) id highlightPayload;
@end

@interface LCOrbitEdgeWheel : NSObject

+ (instancetype)sharedWheel;

@property(nonatomic,readonly,getter=isActive) BOOL active;
@property(nonatomic,readonly) BOOL isOpen;
@property(nonatomic,readonly) FMEdgeWheelGeometry geometry;
@property(nonatomic,readonly) CGPoint handlePoint;   // 小弧所在的位置（屏幕坐标）
@property(nonatomic,readonly) NSInteger hoverIndex;  // 手指正压着的图标在 items 里的序号；-1 = 没压着
@property(nonatomic,readonly) NSInteger tier;        // 0 选图标；1 已推过距离线，松手回桌面
// 和调用方传进来的一模一样：前 innerCount 个是内排，后面的是外排。
@property(nonatomic,readonly) NSArray<NSDictionary *> *items;
// 预览模式：设置页拖滑杆时用，直接摆成展开态、不弹、不震。
@property(nonatomic,assign) BOOL previewMode;
// 后台预览。tasks 为空或 nil 就不画。
@property(nonatomic,assign) BOOL backdropGrid;
@property(nonatomic,copy,nullable) NSArray<NSDictionary *> *backdropTasks;
// 轮盘已经在边上的时候，后台任务变了（多任务开关拨了、有任务关了）用这个就地换掉弧后面那层，
// 不用把小弧拆了重建。tasks 为空就把那层拿掉——多任务关着时不该有压暗的底。
- (void)refreshBackdropWithGrid:(BOOL)grid tasks:(nullable NSArray<NSDictionary *> *)tasks;

// items: @{@"icon": UIImage, @"title": NSString, @"payload": id, @"live": @YES（可选，运行中，标绿点）}
// 顺序就是「最新打开的在最前」，轮盘自己按中间往两边排。
- (void)beginInView:(UIView *)view
             anchor:(CGFloat)anchor
               left:(BOOL)left
             config:(FMEdgeWheelConfig)config
              items:(NSArray<NSDictionary *> *)items;
// 设置页预览：一上来就是展开态。
- (void)beginPreviewInView:(UIView *)view
                    anchor:(CGFloat)anchor
                      left:(BOOL)left
                    config:(FMEdgeWheelConfig)config
                     items:(NSArray<NSDictionary *> *)items;
// 预览中滑杆变了：就地重排，不重建（只有图标数变了才重建图标）。
- (void)previewConfig:(FMEdgeWheelConfig)config items:(NSArray<NSDictionary *> *)items;
// 0 = 只有那段小弧，1 = 两排图标全出来。手指拉多少就是多少，松手由调用方补弹簧。
- (void)setOpenProgress:(CGFloat)progress;
// 展开后手指的位置（宿主视图坐标）：算出压着哪个图标、是不是推过了距离线。
- (void)updatePoint:(CGPoint)point;
// 松手后弹到目标进度（0 收回、1 展开），自己跑一个小弹簧。
- (void)settleToProgress:(CGFloat)target;
- (void)setAnchor:(CGFloat)anchor;
- (void)setLeft:(BOOL)left;
- (void)cancel;

@end

NS_ASSUME_NONNULL_END
