#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN
// A host-only management screen. The supplied palette comes from FloatingMenu's theme.
@interface LCOrbitSharedTweaksViewController : UIViewController
- (instancetype)initWithBackground:(UIColor *)background
                           surface:(UIColor *)surface
                              text:(UIColor *)text
                         secondary:(UIColor *)secondary
                            accent:(UIColor *)accent;
- (void)updateBackground:(UIColor *)background
                  surface:(UIColor *)surface
                     text:(UIColor *)text
                secondary:(UIColor *)secondary
                   accent:(UIColor *)accent;
// v1.3.2: 插件设置入口。注入后 section 0 多出一行「插件设置」；点击调用。
// 不注入（nil）时不显示该行——LCOrbit 不依赖任何具体插件。
@property(nonatomic,copy,nullable) void (^pluginSettingsHandler)(void);
@end
NS_ASSUME_NONNULL_END
