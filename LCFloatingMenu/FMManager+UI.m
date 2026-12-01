// FMManager+UI.m — 通用 UI 工厂：标签、可点击行、堆叠容器、间距行。
// 纯搬家文件：方法体与 1.0.94 完全一致，实例变量和方法声明见 FMInternal.h。
#import "FMInternal.h"

@implementation FMManager (UI)

- (UILabel *)label:(NSString *)text size:(CGFloat)size weight:(UIFontWeight)weight {
    UILabel *l=[UILabel new]; l.text=text; l.font=[UIFont systemFontOfSize:size weight:weight];
    l.textColor=FMThemeColor(FMColorText); l.numberOfLines=0; return l;
}
- (UIView *)rowForTitle:(NSString *)title icon:(NSString *)icon height:(CGFloat)height action:(SEL)action {
    UIControl *row=[[UIControl alloc] initWithFrame:CGRectMake(0,0,278,height)];
    row.backgroundColor=FMThemeColor(FMColorSurface);
    row.layer.cornerRadius=MIN(18,height*.38);
    row.layer.borderWidth=.4;
    row.layer.borderColor=FMThemeColor(FMColorBorder).CGColor;
    UIImageView *symbol=[[UIImageView alloc] initWithImage:
        [UIImage systemImageNamed:icon withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:18 weight:UIImageSymbolWeightMedium]]];
    symbol.tintColor=FMAccent();
    symbol.contentMode=UIViewContentModeScaleAspectFit;
    symbol.frame=CGRectMake(13,(height-22)/2,22,22);
    [row addSubview:symbol];
    UILabel *name=[self label:title size:14 weight:UIFontWeightMedium];
    name.frame=CGRectMake(47,0,225,height);
    [row addSubview:name];
    if(action) [row addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return row;
}
- (UIStackView *)stack { return [self stackOfClass:UIStackView.class]; }
- (UIStackView *)stackOfClass:(Class)stackClass {
    UIStackView *s=[stackClass new]; s.axis=UILayoutConstraintAxisVertical;
    s.spacing=9; s.alignment=UIStackViewAlignmentFill; s.distribution=UIStackViewDistributionFill;
    s.translatesAutoresizingMaskIntoConstraints=NO;
    return s;
}
- (void)spacer:(UIStackView *)stack size:(CGFloat)height {
    UIView *spacer=[UIView new];[spacer.heightAnchor constraintEqualToConstant:height].active=YES;
    [stack addArrangedSubview:spacer];
}
- (void)addRow:(UIView *)row height:(CGFloat)height to:(UIStackView *)stack {
    [row.heightAnchor constraintEqualToConstant:height].active=YES;
    [stack addArrangedSubview:row];
}
// Where the drawer's content starts, measured from the top of its glass. A head that
// sweeps onto the wall has to clear the sweep; a rounded one only has to clear its own
// corner, and that corner hugs the top edge closely enough that a row's far end meets it
// below four points at the widest settings. 上方留白 is added to whichever it is.
- (CGFloat)menuHeadroom:(BOOL)compact {
    CGFloat shoulder=FMMenuStyleValue(@"menuExtension")*(compact?22./28:1);
    CGFloat base=FMDrawerRoundedTop()?(compact?6:8):(compact?shoulder+8:shoulder+6);
    // A negative setting lifts the whole block; it can reach the top edge but not pass it.
    return MAX(0,base+FMMenuStyleValue(@"menuTopPadding"));
}
// The strip of favorites and the row below it, from that same start.
- (CGFloat)menuHeaderDepth { return 58; }

@end

