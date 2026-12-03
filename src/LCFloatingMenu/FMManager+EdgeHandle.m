// FMManager+EdgeHandle.m — 侧滑轮盘的边缘把手：绘制、贴边定位、拖动状态机、长按设置。
//
// 「切换手势」三选一里选了侧滑轮盘（switchGesture==2）时，微珠、边缘热区、抽屉全部
// 退场，屏幕上只剩这个把手；按住往里拉出转盘（转盘本体在 LCOrbitWheel，形状三参数
// 在设置页调），沿弧滑选、松手打开、推过黄弧回桌面；沿边拖动换位置（高度和左右边
// 记住），长按进设置。
//
// v1.3.1: 1.2.x 的小弧太小不好抓——把手加到 26×76 的胶囊，热区 60×120（贴边向内
// 60 点、沿边 120 点都算按到），面积约为小弧的 2.3 倍；按下轻放大给反馈。
#import "FMInternal.h"

// 热区（含透明抓取边距，不变——只换可视层）与可视半圆的尺寸，点。
// v1.3.1: 竖胶囊和微珠撞脸，改成贴边半圆（扁一点点的半椭圆，弧面朝屏内）。
static const CGFloat kEdgeHandleHitWidth = 60.0;
static const CGFloat kEdgeHandleHitHeight = 120.0;
static const CGFloat kEdgeHandleArcHeight = 52.0;   // 沿边的高度（半圆直径）
static const CGFloat kEdgeHandleArcDepth = 20.0;    // 向屏内鼓的深度（压扁后）

@implementation FMManager (EdgeHandle)

// ---- 位置：左右边 + 沿边高度（0 顶、1 底），存共享偏好，跨启动记住。
// 键沿用 1.2.x 的 railLeft / railAnchor：装过 1.2.x 的老位置直接回来。

- (BOOL)edgeHandleLeft { return BoolPref(@"railLeft",NO); }
- (CGFloat)edgeHandleAnchor { return Clamp(FloatPref(@"railAnchor",.5),.12,.88); }

// 沿边可用高度（避开上下安全区，再留一点呼吸），与 anchorForY: 互为逆运算。
- (CGFloat)edgeHandleUsableHeight {
    UIView *host=self.overlayView;
    CGFloat top=host.safeAreaInsets.top, bottom=host.safeAreaInsets.bottom;
    CGFloat usable=host.bounds.size.height-top-bottom-34;
    if(usable<200) usable=MAX(200,host.bounds.size.height-top-bottom);
    return usable;
}
- (CGFloat)edgeHandleAnchorForY:(CGFloat)y {
    UIView *host=self.overlayView;
    return Clamp((y-host.safeAreaInsets.top-17)/[self edgeHandleUsableHeight],.12,.88);
}
- (CGPoint)edgeHandleCenter {
    UIView *host=self.overlayView;
    BOOL left=[self edgeHandleLeft];
    CGFloat y=host.safeAreaInsets.top+17+[self edgeHandleAnchor]*[self edgeHandleUsableHeight];
    CGFloat x=left?kEdgeHandleHitWidth*.5:host.bounds.size.width-kEdgeHandleHitWidth*.5;
    return CGPointMake(x,y);
}

// 半圆路径（热区坐标系）：平边贴屏幕边（略压进 2 点，不留发丝缝），弧面朝
// 屏内；右边把手是同一路径绕热区中线镜像。
- (UIBezierPath *)edgeHandlePathInView:(UIView *)hit left:(BOOL)left {
    CGFloat h=kEdgeHandleArcHeight, d=kEdgeHandleArcDepth;
    // 以平边为 x=0 的真半圆，横向压扁到深度 d。
    UIBezierPath *path=[UIBezierPath bezierPath];
    [path moveToPoint:CGPointMake(0,0)];
    [path addLineToPoint:CGPointMake(0,h)];
    [path addArcWithCenter:CGPointMake(0,h*.5) radius:h*.5
                startAngle:M_PI_2 endAngle:-M_PI_2 clockwise:NO];
    [path closePath];
    [path applyTransform:CGAffineTransformMake(d/(h*.5),0,0,1,0,0)];
    CGAffineTransform place=CGAffineTransformMakeTranslation(-2,(hit.bounds.size.height-h)*.5);
    if(!left)
        place=CGAffineTransformConcat(CGAffineTransformMakeTranslation(hit.bounds.size.width,0),
                    CGAffineTransformConcat(CGAffineTransformMakeScale(-1,1),place));
    [path applyTransform:place];
    return path;
}

// 半圆的视觉层：投影（shadowPath 跟着形走，朝屏内）+ 主题色填充 + 上亮下暗的
// 明暗渐变 + 弧面白描边。
// v1.3.1 修正：这里不用模糊玻璃——UIVisualEffectView 被形状蒙版裁剪时合成会坏
// （真机上渲染成一团黑，就是这个把手曾显示的“黑乎乎”）。普通图层配蒙版永远稳。
- (void)edgeHandleBuildVisualInView:(UIView *)hit left:(BOOL)left {
    UIBezierPath *path=[self edgeHandlePathInView:hit left:left];
    // 投影垫底：透明度 0.01 才投得出来，shadowPath 用半圆路径，影子朝屏内。
    UIView *shadow=[[UIView alloc] initWithFrame:hit.bounds];
    shadow.tag=9402;
    shadow.backgroundColor=[UIColor colorWithWhite:0 alpha:.01];
    shadow.layer.shadowPath=path.CGPath;
    shadow.layer.shadowColor=UIColor.blackColor.CGColor;
    shadow.layer.shadowOpacity=.28;
    shadow.layer.shadowRadius=9;
    shadow.layer.shadowOffset=CGSizeMake(left?3:-3,4);
    shadow.userInteractionEnabled=NO;
    [hit addSubview:shadow];
    // 主题色主体。
    CAShapeLayer *body=[CAShapeLayer layer];
    body.frame=hit.bounds;
    body.path=path.CGPath;
    body.fillColor=[FMAccent() colorWithAlphaComponent:.92].CGColor;
    body.strokeColor=UIColor.clearColor.CGColor;
    [hit.layer addSublayer:body];
    // 上亮下暗的明暗渐变，一点点立体感。
    CAGradientLayer *shade=[CAGradientLayer layer];
    shade.frame=hit.bounds;
    shade.colors=@[(__bridge id)[UIColor colorWithWhite:1 alpha:.16].CGColor,
                   (__bridge id)[UIColor colorWithWhite:0 alpha:.12].CGColor];
    CAShapeLayer *shadeMask=[CAShapeLayer layer];
    shadeMask.frame=hit.bounds;
    shadeMask.path=path.CGPath;
    shade.mask=shadeMask;
    [hit.layer addSublayer:shade];
    // 弧面白描边（平边贴墙在屏幕外）。
    CAShapeLayer *rim=[CAShapeLayer layer];
    rim.frame=hit.bounds;
    rim.path=path.CGPath;
    rim.fillColor=UIColor.clearColor.CGColor;
    rim.strokeColor=[UIColor colorWithWhite:1 alpha:.65].CGColor;
    rim.lineWidth=1;
    [hit.layer addSublayer:rim];
}

// 胶囊贴哪条边就把可视部分换到热区的哪一侧（拖动跨中线时跟着翻）。
- (void)edgeHandleApplySide:(BOOL)left {
    UIView *hit=_edgeHandleHandle;
    if(!hit) return;
    // 半圆的平边永远贴边：换边就是拆掉视觉层按新边重建。
    for(UIView *sub in [hit.subviews copy]) [sub removeFromSuperview];
    [self edgeHandleBuildVisualInView:hit left:left];
}

// ---- 绘制。幂等：尺寸没变就什么都不动（draw 在转屏、关设置、多任务变动时都来一遍）。

- (void)drawEdgeHandle {
    UIView *host=self.overlayView;
    if(!host || !self.window) return;
    // 两个入口不能同时在：微珠、边缘热区、抽屉全部退场。
    [self.orb removeFromSuperview];
    self.orb=nil;
    [self removeEdgeHotspot];
    if(self.isOpen) {
        self.isOpen=NO;
        [self removePanel];
    }
    if(_edgeHandleHandle && CGSizeEqualToSize(_edgeHandleBuiltSize,host.bounds.size)) return;
    // 手指还按着（拉动或挪位）或转盘正开着：把手必须留在原地，等手势结束 draw 再来。
    if(_edgeHandleIntent!=0 || _wheelActive) return;
    [self teardownEdgeHandle];
    _edgeHandleBuiltSize=host.bounds.size;

    BOOL left=[self edgeHandleLeft];
    UIView *hit=[[UIView alloc] initWithFrame:CGRectMake(0,0,kEdgeHandleHitWidth,kEdgeHandleHitHeight)];
    hit.center=[self edgeHandleCenter];
    hit.backgroundColor=UIColor.clearColor;
    hit.accessibilityLabel=@"侧滑轮盘";
    hit.accessibilityHint=@"按住往里拉出转盘，沿弧滑选，松手打开；推过黄弧回桌面；沿边拖动挪位置，长按进设置";
    hit.accessibilityTraits=UIAccessibilityTraitButton;

    // v1.3.1: 主题色玻璃半圆（见 edgeHandleBuildVisualInView:left:）。
    [self edgeHandleBuildVisualInView:hit left:left];

    UIPanGestureRecognizer *pan=[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(edgeHandlePan:)];
    pan.delaysTouchesBegan=NO;
    pan.delaysTouchesEnded=NO;
    pan.cancelsTouchesInView=YES;
    [hit addGestureRecognizer:pan];
    UILongPressGestureRecognizer *hold=[[UILongPressGestureRecognizer alloc] initWithTarget:self
                                                                                    action:@selector(edgeHandleHold:)];
    hold.minimumPressDuration=FMHoldOpenSeconds();
    hold.allowableMovement=12;
    hold.cancelsTouchesInView=NO;
    [hit addGestureRecognizer:hold];
    [host addSubview:hit];
    _edgeHandleHandle=hit;
    FMLog(@"edge-wheel",@"handle-ready");
}

- (void)teardownEdgeHandle {
    [_edgeHandleHandle removeFromSuperview];
    _edgeHandleHandle=nil;
    _edgeHandleBuiltSize=CGSizeZero;
    _edgeHandleIntent=0;
    [self cancelWheel];
}

// ---- 手势。

- (void)edgeHandlePan:(UIPanGestureRecognizer *)g {
    UIView *host=self.overlayView;
    UIView *handle=_edgeHandleHandle;
    if(!host || !handle) return;
    CGPoint t=[g translationInView:host];
    CGPoint location=[g locationInView:host];
    // 往里拉 = 离开屏幕边，朝屏幕里走。
    BOOL left=handle.center.x<host.bounds.size.width*.5;
    CGFloat inward=left?t.x:-t.x;
    switch(g.state) {
        case UIGestureRecognizerStateBegan:
            _edgeHandleStartCenter=handle.center;
            _edgeHandleIntent=0;
            _edgeHandlePulledInward=0;
            // 按下轻放大：告诉手指抓到了（热区大，看得见的胶囊不一定在指下）。
            handle.transform=CGAffineTransformMakeScale(1.08,1.08);
            break;
        case UIGestureRecognizerStateChanged: {
            if(_edgeHandleIntent==0) {
                if(inward>9) _edgeHandleIntent=1;
                else if(fabs(t.y)>11 && fabs(t.y)>fabs(t.x)*1.15) _edgeHandleIntent=2;
            }
            if(_edgeHandleIntent==1) {
                if(inward>_edgeHandlePulledInward) _edgeHandlePulledInward=inward;
                if(!_wheelActive) {
                    if(!BoolPref(@"wheelDirectHome",NO)) {
                        // 转盘从把手位置长出来；开张那一下轻震一下。
                        if([self beginWheelAtAnchor:handle.center])
                            FMHaptic(UIImpactFeedbackStyleLight,.35);
                    }
                } else {
                    [self updateWheelPoint:location];
                }
            } else if(_edgeHandleIntent==2) {
                // 把手跟手走：上下挪位置，左右跨过中线就换边（胶囊翻到另一侧）。
                CGFloat half=handle.bounds.size.height*.5;
                CGFloat y=Clamp(_edgeHandleStartCenter.y+t.y,
                                half+host.safeAreaInsets.top,
                                host.bounds.size.height-half-host.safeAreaInsets.bottom);
                CGFloat x=Clamp(_edgeHandleStartCenter.x+t.x,kEdgeHandleHitWidth*.5,host.bounds.size.width-kEdgeHandleHitWidth*.5);
                handle.center=CGPointMake(x,y);
                BOOL nowLeft=x<host.bounds.size.width*.5;
                if(nowLeft!=left) [self edgeHandleApplySide:nowLeft];
            }
            break;
        }
        case UIGestureRecognizerStateEnded:
        case UIGestureRecognizerStateCancelled: {
            handle.transform=CGAffineTransformIdentity;
            if(_edgeHandleIntent==1) {
                if(_wheelActive) {
                    [self endWheelAndActivate];
                } else if(BoolPref(@"wheelDirectHome",NO) && _edgeHandlePulledInward>=14) {
                    // 「向内拉直接回桌面」开着：不出转盘，拉够 14 点松手回桌面。
                    FMLog(@"edge-wheel",@"direct-home");
                    [self goHomeSwipe];
                }
            } else if(_edgeHandleIntent==2 && g.state==UIGestureRecognizerStateEnded) {
                // 吸到离得近的那条边，高度和边记住。
                BOOL nowLeft=handle.center.x<host.bounds.size.width*.5;
                CGFloat anchor=[self edgeHandleAnchorForY:handle.center.y];
                SetPref(@"railLeft",@(nowLeft));
                SetPref(@"railAnchor",@(anchor));
                CGFloat y=host.safeAreaInsets.top+17+anchor*[self edgeHandleUsableHeight];
                CGFloat x=nowLeft?kEdgeHandleHitWidth*.5:host.bounds.size.width-kEdgeHandleHitWidth*.5;
                UIView *dragged=handle;
                [UIView animateWithDuration:.26 delay:0 usingSpringWithDamping:.72 initialSpringVelocity:.3
                    options:UIViewAnimationOptionBeginFromCurrentState|UIViewAnimationOptionAllowUserInteraction
                    animations:^{dragged.center=CGPointMake(x,y);}
                    completion:nil];
            }
            _edgeHandleIntent=0;
            break;
        }
        default:
            break;
    }
}

- (void)edgeHandleHold:(UILongPressGestureRecognizer *)g {
    if(g.state!=UIGestureRecognizerStateBegan) return;
    // 正在拉转盘或挪把手的按住不算——那是手势，不是设置入口。
    if(_edgeHandleIntent!=0 || _wheelActive) return;
    FMHaptic(UIImpactFeedbackStyleHeavy,.9);
    FMLog(@"edge-wheel",@"hold-open");
    [self openSettingsPresented];
}

@end
