#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// 在 App 进程内启动内嵌的 CPython 运行时，并跑起 WorkBuddy 网关（127.0.0.1:port）。
@interface WBGateway : NSObject

+ (void)startWithPort:(NSInteger)port;
+ (BOOL)isInitialized;
+ (nullable NSString *)lastError;

@end

NS_ASSUME_NONNULL_END
