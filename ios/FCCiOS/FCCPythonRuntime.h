#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface FCCPythonRuntime : NSObject
- (BOOL)start:(NSError * _Nullable * _Nullable)error NS_SWIFT_NAME(start());
- (NSInteger)startServer:(NSError * _Nullable * _Nullable)error NS_SWIFT_NAME(startServer(error:));
- (void)stopServer;
- (NSString *)executePython:(NSString *)source error:(NSError **)error NS_SWIFT_NAME(executePython(_:error:));
- (NSString *)readConsoleOutput NS_SWIFT_NAME(readConsoleOutput());
@end

NS_ASSUME_NONNULL_END
