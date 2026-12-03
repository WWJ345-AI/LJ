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

// 热区（含透明抓取边距）与可视把手的尺寸，点。
// v1.3.1: 把手就是微珠的胶囊形状压扁一点——同一套缺口轮廓/玻璃/描边/投影/边缘
// 光，尺寸换成半圆比例（凸出 22 × 沿边 56；微珠默认 22×80 的竖胶囊）。
static const CGFloat kEdgeHandleHitWidth = 60.0;
static const CGFloat kEdgeHandleHitHeight = 120.0;
static const CGFloat kEdgeHandleReach = 22.0;    // 从墙里凸出来的宽度
static const CGFloat kEdgeHandleLength = 56.0;   // 沿边的长度（半圆比例）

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

// 把手的可视层：微珠的画法原样搬来（同一套缺口轮廓 + 玻璃 + 描边 + 投影 +
// 边缘光 + 胶囊渐变），只有尺寸是压扁的半圆规格。FMApplySideNotch 内部读的是
// 微珠自己的设置尺寸，没法直接复用，这里按它的实现用半圆规格重走一遍。
- (void)edgeHandleBuildVisualInView:(UIView *)hit left:(BOOL)left {
    // 半圆规格的微珠胶囊参数：凸出、沿边、圆角曲线全跟微珠的样式设置走，
    // 只是 reach/length 换成扁的比例。
    FMHandleMetrics m=FMHandleMetricsFor(kEdgeHandleReach,kEdgeHandleLength,
                                         FMOrbStyleValue(@"orbSoftness"),
                                         FMOrbHandleIsCapsule(),
                                         FMOrbStyleValue(@"orbCapsuleCorner"));
    CGSize size=FMHandleFrameSize(m);
    // 贴墙摆：左边贴热区左缘，右边贴热区右缘，垂直居中。
    CGRect f=CGRectMake(left?0:hit.bounds.size.width-size.width,
                        (hit.bounds.size.height-size.height)*.5,
                        size.width,size.height);
    UIView *body=[[UIView alloc] initWithFrame:f];
    body.tag=9401;
    body.userInteractionEnabled=NO;
    // 投影挂在 body 层上（和微珠一样带主题色），shadowPath 稍后用轮廓设置。
    body.layer.shadowColor=FMAccent().CGColor;
    body.layer.shadowOpacity=.24;
    body.layer.shadowRadius=6;
    body.layer.shadowOffset=CGSizeMake(0,1);
    [hit addSubview:body];
    // 边缘光垫底（微珠同款）。
    FMAddOrbBackdrop(body,left);
    // 缺口轮廓：基础路径贴右墙，左边镜像。
    UIBezierPath *outline=FMNotchFamilyPath(FMHandleNotchParams(m,1,0,0));
    if(left) [outline applyTransform:CGAffineTransformMake(-1,0,0,1,body.bounds.size.width,0)];
    // 玻璃 + 轮廓（FMApplySideNotch 的 collapsed 分支，按扁规格重走）。
    UIView *glass=[self glass:body.bounds radius:0 strong:NO];
    glass.tag=9402;
    glass.userInteractionEnabled=NO;
    CAShapeLayer *clip=[CAShapeLayer layer];
    clip.frame=body.bounds;
    clip.path=outline.CGPath;
    glass.layer.cornerRadius=0;
    glass.layer.borderWidth=0;
    glass.layer.mask=clip;
    body.layer.shadowPath=outline.CGPath;
    CAShapeLayer *rim=[CAShapeLayer layer];
    rim.frame=body.bounds;
    rim.path=outline.CGPath;
    rim.fillColor=UIColor.clearColor.CGColor;
    rim.strokeColor=[(FMMenuDark()?UIColor.blackColor:UIColor.whiteColor) colorWithAlphaComponent:
                     (FMMenuDark()?.42:.32)].CGColor;
    rim.lineWidth=.7;
    [glass.layer addSublayer:rim];
    [body addSubview:glass];
    // 表面高光 + 胶囊主体（FMAddOrbCapsule 的渐变，按半圆尺寸摆）。
    CAGradientLayer *surface=[CAGradientLayer layer];
    surface.frame=glass.bounds;
    surface.colors=@[(id)[UIColor.whiteColor colorWithAlphaComponent:.08].CGColor,
                     (id)[UIColor.whiteColor colorWithAlphaComponent:.02].CGColor,
                     (id)[UIColor.whiteColor colorWithAlphaComponent:.10].CGColor];
    surface.locations=@[@0,@.48,@1];
    surface.startPoint=CGPointMake(0,0);surface.endPoint=CGPointMake(1,1);
    [glass.layer addSublayer:surface];
    CAGradientLayer *capsule=[CAGradientLayer layer];
    capsule.frame=CGRectMake(0,(body.bounds.size.height-size.height)*.5,
                             kEdgeHandleReach,size.height);
    capsule.colors=FMMenuDark()?@[(id)[UIColor.whiteColor colorWithAlphaComponent:.24].CGColor,
                                  (id)[UIColor.whiteColor colorWithAlphaComponent:.09].CGColor,
                                  (id)[UIColor.whiteColor colorWithAlphaComponent:.18].CGColor]:
                                 @[(id)[UIColor.blackColor colorWithAlphaComponent:.16].CGColor,
                                  (id)[UIColor.blackColor colorWithAlphaComponent:.07].CGColor,
                                  (id)[UIColor.blackColor colorWithAlphaComponent:.12].CGColor];
    capsule.locations=@[@0,@.52,@1];
    capsule.startPoint=CGPointMake(left?1:0,0);capsule.endPoint=CGPointMake(left?0:1,1);
    capsule.cornerCurve=kCACornerCurveCircular;
    CGFloat radius=kEdgeHandleReach*.5*FMOrbStyleValue(@"orbCapsuleCorner");
    CAShapeLayer *pillMask=[CAShapeLayer layer];
    pillMask.frame=capsule.bounds;
    pillMask.path=[UIBezierPath bezierPathWithRoundedRect:capsule.bounds cornerRadius:radius].CGPath;
    capsule.mask=pillMask;
    [glass.layer addSublayer:capsule];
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
