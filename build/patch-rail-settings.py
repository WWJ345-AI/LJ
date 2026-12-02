# -*- coding: utf-8 -*-
# 1.1.13：把弧轨接进设置页（手势页）。在仓库根目录运行：python build\patch-rail-settings.py
import sys, io
ROOT = r"D:\桌面\LCFloatingMenu-Dev\src\LCFloatingMenu"

def edit(name, pairs):
    p = ROOT + "\\" + name
    s = io.open(p, encoding="utf-8", newline="").read()
    crlf = "\r\n" in s
    if crlf:
        s = s.replace("\r\n", "\n")
    for a, b in pairs:
        if a not in s:
            print("!! 没找到:", name, a[:70].replace("\n", "\\n")); sys.exit(1)
        s = s.replace(a, b, 1)
    if crlf:
        s = s.replace("\n", "\r\n")
    io.open(p, "w", encoding="utf-8", newline="").write(s)
    print("改好", name)

edit("FMInternal.h", [
("""    NSInteger _railIntent;
    CGFloat _railMaxProgress;
}""",
"""    NSInteger _railIntent;
    CGFloat _railMaxProgress;
    BOOL _railHomeBuzzed;              // 这次拖动里「推到外侧」那一下震过没有
    NSInteger _railPreviewTouches;     // 设置页有几根手指按在弧轨滑杆上
    NSUInteger _railPreviewGeneration; // 预览的第几代，延迟消失时用来防串
}"""),
("""- (void)railModeRow:(UIStackView *)s;""",
"""- (void)railModeRow:(UIStackView *)s;
- (NSArray *)railItemsWithCount:(NSInteger)want;
- (void)railRebuild;
- (void)railSettingsRows:(UIStackView *)s;
- (NSString *)railFlatText:(CGFloat)value;
- (void)railResetAnchorRow:(UIStackView *)s;
- (void)attachRailPreviewToSlider:(UISlider *)slider;
- (void)showRailPreview;
- (void)updateRailPreviewForSlider:(UISlider *)slider value:(CGFloat)value;
- (void)hideRailPreview;
- (NSDictionary *)wheelCandidates;
- (NSArray *)arrangeLive:(NSArray *)live idle:(NSArray *)idle liveUsed:(NSInteger)liveUsed total:(NSInteger)total;"""),
])

edit("FMManager+Settings.m", [
# 图例 + 弧轨行 + 三根滑杆
("""    [self section:@"手势" sub:@"全部手势就这四种；下面先定向内滑出不出转盘，再调转盘的应用数、大小、图标、黄弧。" in:s];
    NSArray *legend=@[
        @[@"hand.tap",@"轻点",@"进后台"],
        @[@"arrow.up.arrow.down",@"上下滑",@"挪微珠，松手贴边"],
        @[@"hand.point.up.left",@"按住不动",@"震一下，松手开设置"],
        @[@"arrow.left",@"向内滑",@"出转盘，越过黄弧回桌面"]];""",
"""    // 1.1.13：开了弧轨，图例和下面的滑杆都换成弧轨自己的；微珠那一套一行不动。
    BOOL rail=[self railModeEnabled];
    [self section:@"手势" sub:(rail
        ? @"弧轨模式：只有边上那段小弧能起手，别处照常给 App 用。下面调它的格数、图标和弧度。"
        : @"全部手势就这四种；下面先定向内滑出不出转盘，再调转盘的应用数、大小、图标、黄弧。") in:s];
    NSArray *legend=rail ? @[
        @[@"arrow.left",@"按住往里拉",@"长出一列图标"],
        @[@"hand.draw",@"沿弧滑",@"压着的放大，松手打开"],
        @[@"arrow.left.circle",@"推到图标外侧松手",@"回桌面"],
        @[@"arrow.up.arrow.down",@"上下滑",@"挪小弧位置"],
        @[@"hand.point.up.left",@"按住不动",@"进设置"]] : @[
        @[@"hand.tap",@"轻点",@"进后台"],
        @[@"arrow.up.arrow.down",@"上下滑",@"挪微珠，松手贴边"],
        @[@"hand.point.up.left",@"按住不动",@"震一下，松手开设置"],
        @[@"arrow.left",@"向内滑",@"出转盘，越过黄弧回桌面"]];"""),
("""    [self railModeRow:s];
    [self note:@"侧拉弧轨还只是骨架：边上那段小弧按住往里拉能拉出一列图标，松手收回；上下滑可以挪位置。图标数量、大小、扁度和「选哪个、怎么回桌面」在后面的版本里补。长按小弧照旧进设置。" in:s];

    // 1.1.1: on = an inward swipe builds no ring and goes home on release.
    // Off = the 1.1.0 behaviour, unchanged.
    [self settingSwitch:s title:@"向内滑直接回桌面（不出转盘）" key:@"wheelDirectHome" defaultValue:NO tag:45];
    // 1.1.8: a second, larger ring of extra apps. Off = exactly the 1.1.7 wheel.
    [self settingSwitch:s title:@"第二圈应用（转盘外圈）" key:@"wheelSecondRing" defaultValue:NO tag:47];""",
"""    [self railModeRow:s];
    if(rail) [self railSettingsRows:s];
    [self note:(rail
        ? @"拉出图标后沿弧滑，压着的图标放大、光晕变成它的颜色，松手就打开；再往里推过图标松手回桌面；没压着松手收回。长按小弧进设置。"
        : @"侧拉弧轨：开了以后微珠和转盘都不出现，换成屏幕边上一段小弧——按住往里拉出一列图标，沿弧滑选，松手打开；推到图标外侧松手回桌面。长按小弧进设置。") in:s];

    if(!rail) {
    // 1.1.1: on = an inward swipe builds no ring and goes home on release.
    // Off = the 1.1.0 behaviour, unchanged.
    [self settingSwitch:s title:@"向内滑直接回桌面（不出转盘）" key:@"wheelDirectHome" defaultValue:NO tag:45];
    // 1.1.8: a second, larger ring of extra apps. Off = exactly the 1.1.7 wheel.
    [self settingSwitch:s title:@"第二圈应用（转盘外圈）" key:@"wheelSecondRing" defaultValue:NO tag:47];
    }"""),
("""    [self settingWheelSizeRow:s];
    [self settingIconSizeRow:s];
    [self settingArcGapRow:s];
}""",
"""    if(!rail) {
    [self settingWheelSizeRow:s];
    [self settingIconSizeRow:s];
    [self settingArcGapRow:s];
    }
}"""),
# 滑杆：数值文案、键、步进、预览
("""    if(tag==46) return [NSString stringWithFormat:@"%.2f 秒",value];
    return [NSString stringWithFormat:@"%.0f 点",value];""",
"""    if(tag==46) return [NSString stringWithFormat:@"%.2f 秒",value];
    if(tag==50) return [NSString stringWithFormat:@"%.0f 个",value];
    if(tag==52) return [self railFlatText:value];
    return [NSString stringWithFormat:@"%.0f 点",value];"""),
("""    if(tag==46) return @"holdOpenSeconds";
    return nil;""",
"""    if(tag==46) return @"holdOpenSeconds";
    if(tag==50) return @"railCount";
    if(tag==51) return @"railIconSize";
    if(tag==52) return @"railFlat";
    return nil;"""),
("""    CGFloat value=slider.tag==46 ? round(slider.value*20)/20
               :(slider.tag==29 ? round(slider.value/5)*5 : round(slider.value));""",
"""    CGFloat value=slider.tag==46 ? round(slider.value*20)/20
               :(slider.tag==52 ? round(slider.value*100)/100
               :(slider.tag==29 ? round(slider.value/5)*5 : round(slider.value)));"""),
("""        if(slider.tracking) return;
    }
    SetPref(key,@(value));""",
"""        if(slider.tracking) return;
    }
    // 1.1.13：弧轨的三根滑杆同款——拖的时候设置页边上的弧跟着变，松手才写。
    if(slider.tag==50 || slider.tag==51 || slider.tag==52) {
        [self updateRailPreviewForSlider:slider value:value];
        if(slider.tracking) return;
    }
    SetPref(key,@(value));"""),
("""        slider.continuous=YES;
        [self attachWheelPreviewToSlider:slider];
    }""",
"""        slider.continuous=YES;
        [self attachWheelPreviewToSlider:slider];
    }
    // 弧轨的三根也一样，每一档都要在手指按着的时候就画出来。
    if(tag==50 || tag==51 || tag==52) {
        slider.continuous=YES;
        [self attachRailPreviewToSlider:slider];
    }"""),
# 换边开关
("""        case 47:key=@"wheelSecondRing";break;""",
"""        case 47:key=@"wheelSecondRing";break;
        case 48:key=@"railLeft";break;"""),
("""    if(sw.tag==36||sw.tag==37) [self draw];""",
"""    if(sw.tag==36||sw.tag==37) [self draw];
    if(sw.tag==48) {
        // 换边要重建小弧：设置页开着时 draw 会早退，所以直接重建。
        [self railRebuild];
        FMLog(@"rail",sw.isOn?@"side=left":@"side=right");
    }"""),
])
print("全部完成")
