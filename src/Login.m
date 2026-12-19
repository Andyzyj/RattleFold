#import "Login.h"
#import <ServiceManagement/SMAppService.h>

static NSString *const approvalHint = @"请在“系统设置 → 通用 → 登录项与扩展”中允许此应用在登录时启动。";

static SMAppServiceStatus setLogin(BOOL enable, NSString **failure) {
    SMAppService *service = SMAppService.mainAppService;
    SMAppServiceStatus status = service.status;
    SMAppServiceStatus goal = enable ? SMAppServiceStatusEnabled : SMAppServiceStatusNotRegistered;
    if (status == goal) return status;

    NSError *error = nil;
    if (!enable) [service unregisterAndReturnError:&error];
    else if (status != SMAppServiceStatusRequiresApproval) [service registerAndReturnError:&error];

    status = service.status;
    if (status != goal) {
        *failure = enable && status == SMAppServiceStatusRequiresApproval ? approvalHint
                   : error.localizedDescription ?: @"未能更新登录项，请检查系统设置。";
    }
    return status;
}

@interface TrayLogin : NSObject
@end

@implementation TrayLogin
+ (void)toggle:(NSMenuItem *)sender {
    NSString *failure = nil;
    setLogin(sender.state != NSControlStateValueOn, &failure);
    if (!failure) return;
    NSAlert *alert = [NSAlert new];
    alert.messageText = @"登录时启动";
    alert.informativeText = failure;
    [alert runModal];
}

+ (void)openSettings:(id)sender {
    [SMAppService openSystemSettingsLoginItems];
}
@end

void tray_add_login_item(NSMenu *menu) {
    SMAppServiceStatus status = SMAppService.mainAppService.status;
    BOOL pending = status == SMAppServiceStatusRequiresApproval;
    NSMenuItem *item = [menu addItemWithTitle:pending ? @"登录时启动（前往系统设置允许）…" : @"登录时启动"
                                      action:pending ? @selector(openSettings:) : @selector(toggle:)
                               keyEquivalent:@""];
    item.target = TrayLogin.class;
    item.state = status == SMAppServiceStatusEnabled ? NSControlStateValueOn : NSControlStateValueOff;
}

int tray_login_command(NSArray<NSString *> *args) {
    BOOL enable = [args containsObject:@"--enable-login"];
    BOOL disable = [args containsObject:@"--disable-login"];
    BOOL query = [args containsObject:@"--login-status"];
    if (!enable && !disable && !query) return -1;
    if (enable + disable + query > 1) {
        fprintf(stderr, "请只指定一个登录项命令。\n");
        return 2;
    }

    NSString *failure = nil;
    SMAppServiceStatus status = query ? SMAppService.mainAppService.status : setLogin(enable, &failure);
    if (failure) fprintf(stderr, "%s\n", failure.UTF8String);
    switch (status) {
        case SMAppServiceStatusNotRegistered: puts("login=disabled"); break;
        case SMAppServiceStatusEnabled: puts("login=enabled"); break;
        case SMAppServiceStatusRequiresApproval:
            puts("login=requires-approval");
            if (query) fprintf(stderr, "%s\n", approvalHint.UTF8String);
            break;
        case SMAppServiceStatusNotFound: puts("login=not-found"); return 1;
        default: puts("login=unknown"); return 1;
    }
    return failure != nil;
}
