#import "MxCookie.h"
#import "RCTAppDelegate.h"
#import <React/RCTReloadCommand.h>
#import "MendixNative-Swift.h"

@implementation MxCookie

+ (NSString *)moduleName {
    return @"MxCookie";
}

- (std::shared_ptr<facebook::react::TurboModule>)getTurboModule:
(const facebook::react::ObjCTurboModule::InitParams &)params
{
    return std::make_shared<facebook::react::NativeMxCookieSpecJSI>(params);
}

- (void)clearAll:(nonnull RCTPromiseResolveBlock)resolve
          reject:(nonnull RCTPromiseRejectBlock)reject {
    Promise *promise = [Promise instance:resolve reject:reject];
    [[[NativeCookieModule alloc] init] clearAll:promise];
}

- (void)clearForUrl:(NSString *)url
           resolve:(nonnull RCTPromiseResolveBlock)resolve
            reject:(nonnull RCTPromiseRejectBlock)reject {
    Promise *promise = [Promise instance:resolve reject:reject];
    [[[NativeCookieModule alloc] init] clearForUrl:url promise:promise];
}

@end
