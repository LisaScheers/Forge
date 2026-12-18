#import <Foundation/Foundation.h>
#import <LocalAuthentication/LocalAuthentication.h>
#import <dispatch/dispatch.h>
#include <stdio.h>

int main(int argc, const char *argv[]) {
  @autoreleasepool {
    NSString *reason = @"Unlock AI SSH agent keys";
    if (argc > 1 && argv[1][0] != '\0') {
      reason = [NSString stringWithUTF8String:argv[1]];
    }

    LAContext *context = [[LAContext alloc] init];
    NSError *canEvalError = nil;
    LAPolicy policy = LAPolicyDeviceOwnerAuthenticationWithBiometrics;
    if (![context canEvaluatePolicy:policy error:&canEvalError]) {
      policy = LAPolicyDeviceOwnerAuthentication;
      canEvalError = nil;
      if (![context canEvaluatePolicy:policy error:&canEvalError]) {
        fprintf(stderr, "LocalAuthentication unavailable: %s\n",
                canEvalError ? [[canEvalError localizedDescription] UTF8String]
                             : "unknown error");
        return 1;
      }
    }

    dispatch_semaphore_t sem = dispatch_semaphore_create(0);
    __block int exitCode = 1;

    [context evaluatePolicy:policy
            localizedReason:reason
                      reply:^(BOOL success, NSError *evalError) {
                        if (success) {
                          exitCode = 0;
                        } else {
                          fprintf(
                              stderr, "Touch ID authentication failed: %s\n",
                              evalError
                                  ? [[evalError localizedDescription] UTF8String]
                                  : "cancelled");
                          exitCode = 1;
                        }
                        dispatch_semaphore_signal(sem);
                      }];

    dispatch_semaphore_wait(sem, DISPATCH_TIME_FOREVER);
    return exitCode;
  }
}
