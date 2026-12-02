// LCOrbitRail — 侧拉弧轨：贴边的一段小弧，按住往里拉就长出一列 App 图标。
//
// 这一层只画，不接触摸：唯一的入口是 FMManager 放在边上的那个小热区。
// 几何全部由「弦长 / 弓高 / 半径」三个量推出来，跟 0.27 那张示意图一致：
//   gap   = iconSize * 1.5
//   chord = (count-1) * gap          // 首尾图标中心之间的直线距离
//   sag   = chord/2 * flat           // 弓高，flat 就是设置里的「扁度」
//   R     = (half^2 + sag^2) / (2*sag)
//   halfAngle = asin(half / R)       // 只由 flat 决定：0.27 → 30.2°
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

typedef struct {
    NSInteger count;
    CGFloat width;        // 宿主宽度，左停靠镜像时要用
    CGFloat iconSize;     // 压缩后的实际图标边长
    CGFloat gap;          // 相邻图标中心距
    CGFloat chord;        // 首尾图标中心距
    CGFloat sag;          // 弓高
    CGFloat radius;       // 圆心半径
    CGFloat halfAngle;    // 半张角（弧度）
    CGFloat edgeX;        // 弧两端所在的 x（图标中心离屏幕边 22 点）
    CGFloat centerX;      // 右停靠时的圆心 x，左停靠不镜像
    CGFloat centerY;      // 弧的中点 y
    BOOL left;
} FMRailGeometry;

extern FMRailGeometry FMRailGeometryMake(CGFloat width, CGFloat height, UIEdgeInsets insets,
                                         NSInteger count, CGFloat iconSize, CGFloat flat,
                                         BOOL left, CGFloat anchor);
// t ∈ [-1,1]：-1 是上端，0 是中点（最靠里那一点），1 是下端。左停靠已经镜像好。
extern CGPoint FMRailPointAt(FMRailGeometry geo, CGFloat t);
// 一列图标里第 index 个的 t。
extern CGFloat FMRailTForIndex(NSInteger index, NSInteger count);

@interface LCOrbitRail : NSObject

+ (instancetype)sharedRail;

@property(nonatomic,readonly,getter=isActive) BOOL active;
@property(nonatomic,readonly) BOOL isOpen;
@property(nonatomic,readonly) FMRailGeometry geometry;
@property(nonatomic,readonly) CGPoint handlePoint;   // 小弧所在的位置（屏幕坐标）
@property(nonatomic,readonly) NSInteger hoverIndex;  // 手指正压着的图标；-1 = 没压着
@property(nonatomic,readonly) NSInteger tier;        // 0 选图标；1 已推到图标外侧，松手回桌面
@property(nonatomic,readonly) NSArray<NSDictionary *> *items;
// 预览模式：设置页拖滑杆时用，直接摆成展开态。
@property(nonatomic,assign) BOOL previewMode;

- (void)beginInView:(UIView *)view
             anchor:(CGFloat)anchor
               left:(BOOL)left
              count:(NSInteger)count
           iconSize:(CGFloat)iconSize
               flat:(CGFloat)flat
              items:(NSArray<NSDictionary *> *)items;
// 设置页预览：一上来就是展开态。
- (void)beginPreviewInView:(UIView *)view anchor:(CGFloat)anchor left:(BOOL)left
                     count:(NSInteger)count iconSize:(CGFloat)iconSize flat:(CGFloat)flat
                     items:(NSArray<NSDictionary *> *)items;
// 预览中滑杆变了：就地重排，不重建。
- (void)previewCount:(NSInteger)count iconSize:(CGFloat)iconSize flat:(CGFloat)flat
               items:(NSArray<NSDictionary *> *)items;
// 0 = 只有那段小弧，1 = 一整列图标。手指拉多少就是多少，松手由调用方补弹簧。
- (void)setOpenProgress:(CGFloat)progress;
// 展开后手指的位置（宿主视图坐标）：算出压着哪个图标、是不是推到了外侧。
- (void)updatePoint:(CGPoint)point;
// 松手后弹到目标进度（0 收回、1 展开），自己跑一个小弹簧。
- (void)settleToProgress:(CGFloat)target;
- (void)setAnchor:(CGFloat)anchor;
- (void)reloadItems:(NSArray<NSDictionary *> *)items;
- (void)cancel;

@end

NS_ASSUME_NONNULL_END
