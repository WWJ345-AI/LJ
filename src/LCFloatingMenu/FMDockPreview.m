// FMDockPreview.m — 侧栏（dock）设置页顶部的实时预览：按当前样式重放展开/弹出动画。
#import "FMInternal.h"

@implementation FMDockPreviewView {
    UIView *_scene,*_drawer,*_glass,*_content,*_bead,*_edge;
    NSArray<NSDictionary *> *_popItems;
    NSArray<UIView *> *_popDividers;
    FMNotchParams _beadParams,_dropletParams,_drawerParams;
    NSArray<NSDictionary *> *_favorites;
    BOOL _dirty,_placed,_left,_compact,_open,_revealed,_started,_faded,_rebuildScheduled,_slideActive;
    NSUInteger _slideGeneration;
    CGFloat _pw,_ph,_actual,_fit,_closedHeight,_openHeight,_beadW,_beadH,_shadow,_builtWidth,_listTop,_headroom;
    CGFloat _idleAlpha,_fadedAlpha;
    CGFloat _progress,_velocity,_omega,_zeta,_outlineProgress;
    CFTimeInterval _tick,_elapsed,_builtAt;
    CADisplayLink *_link;
    NSTimer *_fadeTimer;
}
+ (Class)layerClass { return CAGradientLayer.class; }
- (instancetype)initWithFrame:(CGRect)frame {
    if(!(self=[super initWithFrame:frame])) return nil;
    CAGradientLayer *gradient=(CAGradientLayer *)self.layer;
    [self applyScene];
    gradient.startPoint=CGPointMake(0,0);
    gradient.endPoint=CGPointMake(1,1);
    gradient.cornerRadius=22;
    gradient.cornerCurve=kCACornerCurveContinuous;
    self.clipsToBounds=YES;
    self.isAccessibilityElement=YES;
    self.accessibilityLabel=@"侧边栏预览";
    self.accessibilityHint=@"轻点展开或收起";
    self.accessibilityTraits=UIAccessibilityTraitButton;
    [self addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tapped)]];
    return self;
}
// The card stands in for the screen behind the dock, so following the chosen appearance
// shows the glass over something like what it will really sit on. The dock's own settings
// page keeps its light wash whatever the mode, which is why this is a setting.
- (void)applyScene {
    BOOL night=BoolPref(@"previewFollowsMode",YES) && FMMenuDark();
    ((CAGradientLayer *)self.layer).colors=night?
        @[(id)RGBA(.17,.20,.25,1).CGColor,(id)RGBA(.06,.08,.12,1).CGColor]:
        @[(id)RGBA(.74,.86,.78,1).CGColor,(id)RGBA(.62,.78,.92,1).CGColor];
}
- (BOOL)isOpen { return _open; }
- (void)setMaxHeight:(CGFloat)maxHeight {
    _maxHeight=maxHeight;
    [self reload];
}
- (void)dealloc {
    [_link invalidate];
    [_fadeTimer invalidate];
}
- (void)willMoveToWindow:(UIWindow *)newWindow {
    [super willMoveToWindow:newWindow];
    if(newWindow) return;
    [self stopLink];
    [_fadeTimer invalidate];
    _fadeTimer=nil;
}
- (void)didMoveToWindow {
    [super didMoveToWindow];
    if(!self.window) return;
    // A spring stopped by leaving the window must not leave the card half open.
    if(!_link && fabs(_progress-(_open?1:0))>.001 && _glass) {
        _velocity=0;
        [self applyProgress:_open?1:0];
    }
    [self scheduleFade];
}
// The drawer's size from the current settings, exactly as the real drawer lays out
// three apps, and how tall the card is closed and open.
- (void)measure {
    FMBeginPreferenceSnapshot();
    FMManager *manager=[FMManager shared];
    _left=BoolPref(@"onLeft",manager.left);
    _compact=BoolPref(@"compactMode",NO);
    _actual=Clamp(FloatPref(@"panelScale",1.0),.50,1.20);
    CGFloat shoulder=FMMenuStyleValue(@"menuExtension")*(_compact?22./28:1);
    CGFloat headroom=[manager menuHeadroom:_compact];
    CGFloat rowHeight=_compact?63:MAX(56,48/MAX(.50,_actual));
    CGFloat footer=_compact?76:44;
    _pw=_compact?76:240;
    NSArray<NSDictionary *> *pinned=[manager pinnedApps];
    if(!pinned.count) {
        NSArray<NSDictionary *> *allApps=[manager orderedAppsForMenu];
        if(allApps.count) pinned=[allApps subarrayWithRange:NSMakeRange(0,MIN(allApps.count,4))];
    }
    _favorites=_compact?@[]:pinned;
    _headroom=headroom;
    _listTop=headroom+(_compact?0:[manager menuHeaderDepth]);
    _ph=_listTop+(footer+6+shoulder)+(_compact?3*65+18:3*(rowHeight+4));
    _closedHeight=MAX([manager orbHeight]+100,190);
    // A short window cannot spare that much: the card gives way before the options do.
    if(_maxHeight>0) _closedHeight=MIN(_closedHeight,MAX(_maxHeight,[manager orbHeight]+24));
    CGFloat opened=MIN(_ph*_actual+24,420);
    if(_maxHeight>0) opened=MIN(opened,MAX(_maxHeight,_closedHeight));
    _openHeight=opened;
    // Read once here: every frame of a spring needs them.
    _idleAlpha=Clamp(FloatPref(@"idleAlpha",.72),.25,1);
    _fadedAlpha=FMOrbStyleValue(@"fadedOpacity");
    FMEndPreferenceSnapshot();
}
- (void)syncHeight {
    CGFloat height=_closedHeight+(_openHeight-_closedHeight)*Clamp(_progress,-.03,1.1);
    NSLayoutConstraint *constraint=self.heightConstraint;
    if(constraint && fabs(constraint.constant-height)>.01) constraint.constant=height;
}
// Settings changed: measure again now (the card's height follows) and redraw at the
// next layout, however many changes arrive before it.
- (void)reload {
    if(_slideActive) {
        _slideActive=NO;_slideGeneration++;
        [_drawer.layer removeAllAnimations];
    }
    [self applyScene];
    [self measure];
    [self syncHeight];
    _dirty=YES;
    [self setNeedsLayout];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width=CGRectGetWidth(self.bounds);
    if(width<1) return;
    // A drag moves a slider many times a second: the picture is rebuilt at most about twenty
    // times a second, and the last value always gets its turn.
    BOOL due=CACurrentMediaTime()-_builtAt>=.05;
    BOOL rebuild=!_scene || fabs(width-_builtWidth)>.5 || (_dirty && due);
    // Nothing in the card may ride on an animation that happens to be running around it
    // (the page's groups unfolding lays this view out too).
    [UIView performWithoutAnimation:^{
        if(rebuild) {
            if(self->_pw<=0) [self measure];
            self->_dirty=NO;
            self->_builtWidth=width;
            [self build];
        } else if(self->_dirty) [self rebuildSoon];
        [self placeScene];
    }];
}
- (void)rebuildSoon {
    if(_rebuildScheduled) return;
    _rebuildScheduled=YES;
    __weak typeof(self) weakSelf=self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.05*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        typeof(self) strongSelf=weakSelf;
        if(!strongSelf) return;
        strongSelf->_rebuildScheduled=NO;
        [strongSelf setNeedsLayout];
    });
}
- (UIView *)iconForSlot:(NSUInteger)slot size:(CGFloat)size apps:(NSArray<NSDictionary *> *)apps {
    if(slot<apps.count) return [[FMManager shared] iconViewForApp:apps[slot] size:size];
    UIView *box=[[UIView alloc] initWithFrame:CGRectMake(0,0,size,size)];
    box.layer.cornerRadius=size*.225;
    if (@available(iOS 13.0, *)) {
        box.layer.cornerCurve=kCACornerCurveContinuous;
    }
    box.clipsToBounds=YES;
    box.layer.masksToBounds=YES;
    box.backgroundColor=[FMThemeColor(FMColorRow) colorWithAlphaComponent:.50];
    UIImageView *glyph=[[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"app.fill"]];
    glyph.tintColor=FMAccent();
    glyph.contentMode=UIViewContentModeScaleAspectFit;
    glyph.frame=CGRectInset(box.bounds,size*.26,size*.26);
    [box addSubview:glyph];
    return box;
}
// A footer button as the drawer draws it, without the action.
- (UIView *)footerTile:(NSString *)symbol compact:(BOOL)compact size:(CGFloat)size {
    BOOL dark=FMMenuDark();
    UIView *tile=[[UIView alloc] initWithFrame:CGRectMake(0,0,size,size)];
    tile.layer.cornerRadius=size*.26;
    tile.layer.cornerCurve=kCACornerCurveContinuous;
    tile.backgroundColor=compact?[UIColor.whiteColor colorWithAlphaComponent:dark?.10:.18]:FMClearGlassEnabled()?
        [FMThemeColor(FMColorTool) colorWithAlphaComponent:UIAccessibilityIsReduceTransparencyEnabled()?.94:.48]:
        FMThemeColor(FMColorTool);
    tile.layer.borderWidth=.8;
    tile.layer.borderColor=[UIColor.whiteColor colorWithAlphaComponent:dark?.55:.28].CGColor;
    tile.layer.shadowColor=UIColor.blackColor.CGColor;
    tile.layer.shadowOpacity=dark?.20:.09;
    tile.layer.shadowRadius=3;
    UIImageSymbolConfiguration *configuration=[UIImageSymbolConfiguration
        configurationWithPointSize:compact?23:22 weight:UIImageSymbolWeightSemibold];
    UIImageView *glyph=[[UIImageView alloc] initWithImage:[UIImage systemImageNamed:symbol withConfiguration:configuration]];
    glyph.frame=CGRectInset(tile.bounds,compact?12:7,compact?12:7);
    glyph.contentMode=UIViewContentModeScaleAspectFit;
    glyph.tintColor=compact?FMThemeColor(FMColorText):FMClearGlassEnabled()?FMThemeColor(FMColorText):FMAccent();
    [tile addSubview:glyph];
    return tile;
}
// Three apps (a strip of favorites on top in the list layout), the footer buttons and
// the dividers, at the positions buildPanel and its helpers give them.
- (void)buildContents {
    FMManager *manager=[FMManager shared];
    NSArray<NSDictionary *> *apps=[manager orderedAppsForMenu];
    _content=[[UIView alloc] initWithFrame:_glass.bounds];
    [FMGlassContent(_glass) addSubview:_content];
    NSMutableArray<UIView *> *items=[NSMutableArray array],*dividers=[NSMutableArray array];
    CGFloat pw=_pw,ph=_ph,hairline=1/UIScreen.mainScreen.scale;
    CGFloat shoulder=FMMenuStyleValue(@"menuExtension")*(_compact?22./28:1);
    UIColor *rule=[FMThemeColor(FMColorBorder) colorWithAlphaComponent:.55];
    BOOL dark=FMMenuDark();
    if(_compact) {
        CGFloat top=_listTop,size=FMMenuStyleValue(@"menuCompactIconSize"),width=pw-6;
        for(NSUInteger index=0;index<3;index++) {
            UIView *row=[[UIView alloc] initWithFrame:CGRectMake(3,top+index*66,width,63)];
            if(FMHostUI() && BoolPref(@"iconFrame",NO)) {
                CGFloat backingSize=round(size+8);
                UIView *backing=[[UIView alloc] initWithFrame:CGRectMake((width-backingSize)*.5,(63-backingSize)*.5,backingSize,backingSize)];
                backing.backgroundColor=[FMThemeColor(FMColorRow) colorWithAlphaComponent:FMClearGlassEnabled()?.64:.74];
                backing.layer.cornerRadius=round(backingSize*0.26);
                backing.layer.cornerCurve=kCACornerCurveContinuous;
                [row addSubview:backing];
            }
            UIView *icon=[self iconForSlot:index size:size apps:apps];
            icon.center=CGPointMake(width*.5,63*.5);
            [row addSubview:icon];
            [_content addSubview:row];
            [items addObject:row];
        }
        UIView *bar=[[UIView alloc] initWithFrame:CGRectMake(3,ph-76-6-22,width,76)];
        [_content addSubview:bar];
        UIView *divider=FMMakeGlowSeparator(CGRectMake(13,0,width-26,1.0));
        [bar addSubview:divider];
        [dividers addObject:divider];
        UIView *home=[self footerTile:@"house.fill" compact:YES size:50];
        home.center=CGPointMake(width*.5,4+(76-4)*.5);
        [bar addSubview:home];
        [items addObject:home];
    } else {
        CGFloat inner=pw-24,gap=4,cell=(inner-gap*3)/4;
        NSUInteger pins=_favorites.count?_favorites.count:4;
        CGFloat strip=12+(inner-(cell*pins+gap*(pins?pins-1:0)))*.5;
        for(NSUInteger index=0;index<pins;index++) {
            UIView *tile=[[UIView alloc] initWithFrame:CGRectMake(strip+index*(cell+gap),_headroom+2,cell,40)];
            UIView *icon=[self iconForSlot:index size:32 apps:_favorites.count?_favorites:apps];
            icon.frame=CGRectMake((cell-32)*.5,4,32,32);
            [tile addSubview:icon];
            [_content addSubview:tile];
            [items addObject:tile];
        }
        UIView *divider=FMMakeGlowSeparator(CGRectMake(12,_headroom+50,inner,1.0));
        [_content addSubview:divider];
        [dividers addObject:divider];
        CGFloat top=_listTop,rowHeight=MAX(56,48/MAX(.50,_actual)),size=FMMenuStyleValue(@"menuListIconSize");
        for(NSUInteger index=0;index<3;index++) {
            UIView *row=[[UIView alloc] initWithFrame:CGRectMake(12,top+index*(rowHeight+4),inner,rowHeight)];
            row.backgroundColor=[FMThemeColor(FMColorRow) colorWithAlphaComponent:
                FMHostUI()?(FMClearGlassEnabled()?.79:.88):FMReadableRowAlpha()];
            row.layer.cornerRadius=17;
            UIView *icon=[self iconForSlot:index size:size apps:apps];
            icon.frame=CGRectMake(12,(rowHeight-size)*.5,size,size);
            [row addSubview:icon];
            NSString *name=index<apps.count?FMAppCaption(apps[index]):[NSString stringWithFormat:@"应用 %lu",(unsigned long)index+1];
            UILabel *title=[manager label:name size:13 weight:UIFontWeightSemibold];
            title.numberOfLines=1;
            title.lineBreakMode=NSLineBreakByTruncatingTail;
            title.frame=CGRectMake(12+size+8,0,inner-12-size-8-26,rowHeight);
            [row addSubview:title];
            UIImageView *arrow=[[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.right"]];
            arrow.tintColor=FMThemeColor(FMColorText);
            arrow.contentMode=UIViewContentModeScaleAspectFit;
            arrow.frame=CGRectMake(inner-4-18,(rowHeight-18)*.5,18,18);
            [row addSubview:arrow];
            [_content addSubview:row];
            [items addObject:row];
        }
        UIView *bar=[[UIView alloc] initWithFrame:CGRectMake(12,ph-44-6-28,inner,44)];
        [_content addSubview:bar];
        NSArray<NSString *> *glyphs=@[@"house.fill",@"gearshape.fill",_left?@"chevron.compact.left":@"chevron.compact.right"];
        CGFloat slot=inner/glyphs.count;
        for(NSUInteger index=0;index<glyphs.count;index++) {
            UIView *tile=[self footerTile:glyphs[index] compact:NO size:36];
            tile.frame=CGRectMake(index*slot+(slot-36)*.5,(44-36)*.5,36,36);
            [bar addSubview:tile];
            [items addObject:tile];
        }
    }
    // The pop-in order: lowest row first, and within a row the one nearest the wall.
    NSMutableArray<NSDictionary *> *entries=[NSMutableArray array];
    CGFloat wall=_left?0:pw;
    for(UIView *view in items) {
        CGRect frame=[view convertRect:view.bounds toView:_content];
        [entries addObject:@{@"view":view,@"row":@(lround(CGRectGetMidY(frame)/8)),
                             @"gap":@(fabs(CGRectGetMidX(frame)-wall))}];
    }
    _popItems=entries;
    _popDividers=dividers;
}
// The whole picture again: the drawer as a real glass shell, then the docked bead over
// it, both at real size inside a scene that is scaled to fit the card.
- (void)build {
    FMBeginPreferenceSnapshot();
    FMManager *manager=[FMManager shared];
    [_fadeTimer invalidate];
    _fadeTimer=nil;
    [_scene removeFromSuperview];
    _scene=[UIView new];
    _scene.userInteractionEnabled=NO;
    [self addSubview:_scene];
    _fit=Clamp(MIN((_openHeight-24)/MAX(1,_ph*_actual),(CGRectGetWidth(self.bounds)-16)/MAX(1,_pw*_actual)),.3,1);
    _drawer=[[UIView alloc] initWithFrame:CGRectMake(0,0,_pw,_ph)];
    _shadow=FMMenuDark()?.30:.18;
    _drawer.layer.shadowColor=UIColor.blackColor.CGColor;
    _drawer.layer.shadowRadius=18;
    _drawer.layer.shadowOffset=CGSizeMake(0,3);
    FMAddOrbBackdrop(_drawer,_left);
    _edge=[_drawer viewWithTag:9204];
    _glass=[manager glass:_drawer.bounds radius:_compact?MIN(25,_pw*.33):29 strong:YES];
    FMApplySideNotch(_glass,_drawer.layer,_left,_compact,NO);
    for(CALayer *layer in _glass.layer.sublayers)
        if([layer isKindOfClass:CAShapeLayer.class]) layer.name=@"fm.panel.rim";
    [_drawer addSubview:_glass];
    [_scene addSubview:_drawer];
    [self buildContents];
    _beadW=[manager orbWidth];
    _beadH=[manager orbHeight];
    _bead=[manager orbPreviewWithFrame:CGRectMake(0,0,_beadW,_beadH) left:_left];
    [_scene addSubview:_bead];
    CGFloat shift=0;
    _outlineProgress=-1;
    _placed=FMPlaceHandles(FMOrbHandleMetrics(YES),FMOrbHandleMetrics(NO),FMOrbHandleIsCapsule(),1/_actual,_pw,_ph,
                           _ph*.5,&_beadParams,&_dropletParams,&shift);
    _drawerParams=FMDrawerNotchParams(_pw,_ph,_compact);
    _faded=NO;
    // A rebuild mid-way keeps what is on show; it must not pop the contents in again.
    _revealed=_started=_progress>=.5;
    [self applyProgress:_progress];
    [self scheduleFade];
    _builtAt=CACurrentMediaTime();
    FMEndPreferenceSnapshot();
}
- (void)placeScene {
    if(!_scene) return;
    CGFloat width=CGRectGetWidth(self.bounds),height=CGRectGetHeight(self.bounds);
    CGFloat sceneWidth=width/_fit,sceneHeight=height/_fit;
    _scene.transform=CGAffineTransformIdentity;
    _scene.bounds=CGRectMake(0,0,sceneWidth,sceneHeight);
    _scene.center=CGPointMake(width*.5,height*.5);
    _scene.transform=CGAffineTransformMakeScale(_fit,_fit);
    // Past fully open the drawer stretches toward the screen about its wall.
    CGFloat stretch=Clamp(MAX(_progress,0)-1,0,.08),visible=_pw*_actual;
    _drawer.transform=CGAffineTransformMakeScale(_actual*(1+stretch),_actual);
    CGFloat rest=_left?visible*.5:sceneWidth-visible*.5;
    if(!_slideActive)
        _drawer.center=CGPointMake(rest+(_left?1:-1)*stretch*visible*.5,sceneHeight*.5);
    _bead.frame=CGRectMake(_left?0:sceneWidth-_beadW,(sceneHeight-_beadH)*.5,_beadW,_beadH);
}
- (CGFloat)restAlpha { return _faded?_fadedAlpha:_idleAlpha; }
// One frame at progress 0 (the docked bead) to 1 (the open drawer), as the real drawer's
// applyMorphProgress: draws it.
- (void)applyProgress:(CGFloat)progress {
    _progress=progress;
    [self syncHeight];
    if(!_glass) return;
    CGFloat raw=MAX(progress,0),t=MIN(raw,1);
    CGFloat outlineProgress=_placed?t:0;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if(_outlineProgress!=outlineProgress) {
        UIBezierPath *outline=_placed?
            FMDrawerMorphPath(_glass.bounds,_beadParams,_dropletParams,_drawerParams,_left,_compact,t):
            FMSideNotchPath(_glass.bounds,_left,_compact,NO);
        FMSetDrawerOutline(_glass,_drawer.layer,outline);
        _outlineProgress=outlineProgress;
    }
    _drawer.layer.shadowOpacity=_shadow*FMSmooth(t/.5);
    [CATransaction commit];
    BOOL reveal=_revealed?t>=.42:t>=.5,flipped=reveal!=_revealed,still=UIAccessibilityIsReduceMotionEnabled();
    _revealed=reveal;
    if(reveal) _started=YES;
    if(flipped) {
        // With the pop-in off, or no motion wanted, the contents leave with the shell instead of waiting for it to shrink around them.
        if(!reveal && (FMPopMode()==2 || still)) _started=NO;
        if(!still) FMPopItems(_popItems,_popDividers,_left,reveal);
    }
    // Closed, nothing of the contents may remain, whatever became of their animations.
    if(raw<=.001) _started=NO;
    _content.alpha=_started?1:0;
    _edge.alpha=FMSmooth((t-.1)/.5);
    // At rest the bead is all there is: a shell clipped to its outline would show through
    // when the bead fades. Without room for the morph the two cross-fade instead.
    _drawer.hidden=raw<=.001;
    _drawer.alpha=_placed?1:FMSmooth(t);
    _bead.alpha=[self restAlpha]*(1-FMSmooth(t/.3));
    [self setNeedsLayout];
}
- (void)stopLink {
    [_link invalidate];
    _link=nil;
}
- (void)setOpen:(BOOL)open animated:(BOOL)animated {
    _slideGeneration++;
    if(_slideActive) {
        _slideActive=NO;
        [_drawer.layer removeAllAnimations];
    }
    [self wake];
    _open=open;
    CGFloat target=open?1:0;
    if(open && !FMOrbHandleIsCapsule()) {
        [self stopLink];
        _velocity=0;_revealed=YES;_started=YES;
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        for(NSDictionary *entry in _popItems) {
            CALayer *layer=((UIView *)entry[@"view"]).layer;
            [layer removeAnimationForKey:@"fm.pop.in"];
            [layer removeAnimationForKey:@"fm.pop.out"];
            layer.opacity=1;layer.transform=CATransform3DIdentity;
        }
        for(UIView *divider in _popDividers) {
            [divider.layer removeAnimationForKey:@"fm.pop.in"];
            [divider.layer removeAnimationForKey:@"fm.pop.out"];
            divider.layer.opacity=1;divider.layer.transform=CATransform3DIdentity;
        }
        [CATransaction commit];
        [self applyProgress:1];
        [self layoutIfNeeded];
        if(!animated || FMPopMode()==2 || UIAccessibilityIsReduceMotionEnabled() || !self.window) return;
        UIView *drawer=_drawer;
        CGPoint destination=drawer.center;
        CGFloat travel=CGRectGetWidth(drawer.frame)+1;
        drawer.center=CGPointMake(destination.x+(_left?-travel:travel),destination.y);
        _slideActive=YES;
        NSUInteger generation=_slideGeneration;
        [UIView animateWithDuration:.36 delay:0 usingSpringWithDamping:.86
            initialSpringVelocity:.3 options:UIViewAnimationOptionBeginFromCurrentState
            animations:^{drawer.center=destination;}
            completion:^(BOOL finished) {
                if(self->_drawer==drawer && generation==self->_slideGeneration) {
                    self->_slideActive=NO;
                    [self setNeedsLayout];
                }
            }];
        return;
    }
    if(!animated || FMPopMode()==2 || UIAccessibilityIsReduceMotionEnabled() || !self.window) {
        [self stopLink];
        _velocity=0;
        [self applyProgress:target];
        if(!open) [self scheduleFade];
        return;
    }
    [_bead.layer removeAnimationForKey:@"opacity"];
    // The dock's springs: opening bounces, closing is firmer so it does not hang around.
    _omega=2*M_PI/(open?.46:.40);
    _zeta=open?.68:.82;
    _tick=0;
    _elapsed=0;
    if(_link) return;
    _link=[CADisplayLink displayLinkWithTarget:self selector:@selector(springFrame:)];
    [_link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
}
- (void)springFrame:(CADisplayLink *)link {
    CFTimeInterval dt=_tick>0?MIN(link.timestamp-_tick,1/20.):1/60.;
    _tick=link.timestamp;
    _elapsed+=dt;
    CGFloat target=_open?1:0,x=_progress,v=_velocity;
    FMSpringStep(&x,&v,target,_omega,_zeta,dt);
    _velocity=v;
    BOOL arrived=(fabs(x-target)<.004 && fabs(v)<.15) || _elapsed>1.2;
    [self applyProgress:arrived?target:x];
    if(!arrived) return;
    _velocity=0;
    [self stopLink];
    if(!_open) [self scheduleFade];
}
- (void)tapped {
    BOOL open=!_open;
    [self setOpen:open animated:YES];
    if(self.onToggle) self.onToggle(open);
}
// Closes without ceremony, then opens with the animation: to show what a setting does.
- (void)replay {
    [self setOpen:NO animated:NO];
    [self setOpen:YES animated:YES];
    if(self.onToggle) self.onToggle(YES);
}
// Left alone the bead fades after the set time to the set opacity, and a touch brings it
// back, like the real one.
- (void)scheduleFade {
    [_fadeTimer invalidate];
    _fadeTimer=nil;
    if(!BoolPref(@"idleFade",YES) || _open || !self.window) return;
    __weak typeof(self) weakSelf=self;
    _fadeTimer=[NSTimer scheduledTimerWithTimeInterval:FMOrbStyleValue(@"fadeDelay") repeats:NO block:^(NSTimer *timer) {
        [weakSelf fade];
    }];
}
- (void)fade {
    if(_open || _link || _faded) return;
    _faded=YES;
    [UIView animateWithDuration:.45 delay:0 options:UIViewAnimationOptionCurveEaseInOut|UIViewAnimationOptionAllowUserInteraction
        animations:^{ self->_bead.alpha=[self restAlpha]; } completion:nil];
}
- (void)wake {
    [_fadeTimer invalidate];
    _fadeTimer=nil;
    if(!_faded) return;
    _faded=NO;
    CGFloat t=Clamp(_progress,0,1);
    [UIView animateWithDuration:.2 delay:0 options:UIViewAnimationOptionCurveEaseInOut|UIViewAnimationOptionAllowUserInteraction
        animations:^{ self->_bead.alpha=[self restAlpha]*(1-FMSmooth(t/.3)); } completion:nil];
}
@end

