#import "PythonGateway.h"
#import <Python/Python.h>
#import <unistd.h>

static BOOL WBGatewayInitialized = NO;
static NSString *_Nullable WBGatewayError = nil;

static void WBSetError(NSString *message) {
    WBGatewayError = message;
    NSLog(@"[WorkBuddyGateway] %@", message);
}

// MARK: - 路径工具

static NSString *WBDocumentsDirectory(void) {
    return [NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES) firstObject];
}

static NSString *WBGatewaySourceDirectory(void) {
    return [NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:@"gateway"];
}

static NSString *WBGatewayWorkingDirectory(void) {
    return [WBDocumentsDirectory() stringByAppendingPathComponent:@"gateway"];
}

static BOOL WBCopyTree(NSString *source, NSString *destination, NSError **error) {
    NSFileManager *fm = NSFileManager.defaultManager;
    if (![fm fileExistsAtPath:source]) return YES;
    [fm createDirectoryAtPath:destination withIntermediateDirectories:YES attributes:nil error:nil];

    NSDirectoryEnumerator<NSString *> *enumerator =
        [fm enumeratorAtPath:source];
    for (NSString *relative in enumerator) {
        NSString *from = [source stringByAppendingPathComponent:relative];
        NSString *to = [destination stringByAppendingPathComponent:relative];
        BOOL isDirectory = NO;
        [fm fileExistsAtPath:from isDirectory:&isDirectory];
        if (isDirectory) {
            [fm createDirectoryAtPath:to withIntermediateDirectories:YES attributes:nil error:nil];
            continue;
        }
        if ([fm fileExistsAtPath:to]) {
            [fm removeItemAtPath:to error:nil];
        }
        if (![fm copyItemAtPath:from toPath:to error:error]) {
            return NO;
        }
    }
    return YES;
}

/// 首次启动时把网关整棵树复制到 Documents（可写，重启后保留账号/用量数据）；
/// 之后只覆盖 .py 与 dashboard.html，避免冲掉用户数据。
static BOOL WBPrepareGatewayFiles(NSError **error) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *source = WBGatewaySourceDirectory();
    NSString *target = WBGatewayWorkingDirectory();

    if (![fm fileExistsAtPath:source]) {
        if (error) *error = [NSError errorWithDomain:@"WBGateway" code:1 userInfo:@{NSLocalizedDescriptionKey: @"App 内缺少 gateway 目录"}];
        return NO;
    }

    if (![fm fileExistsAtPath:target]) {
        if (!WBCopyTree(source, target, error)) return NO;
    } else {
        NSArray<NSString *> *entries = [fm contentsOfDirectoryAtPath:source error:nil];
        for (NSString *entry in entries) {
            if ([entry hasSuffix:@".py"] || [entry isEqualToString:@"dashboard.html"]) {
                NSString *from = [source stringByAppendingPathComponent:entry];
                NSString *to = [target stringByAppendingPathComponent:entry];
                if ([fm fileExistsAtPath:to]) [fm removeItemAtPath:to error:nil];
                if (![fm copyItemAtPath:from toPath:to error:error]) return NO;
            }
        }
        // 首次启动后新增的静态资源目录（如 assets/）也补一份
        for (NSString *entry in entries) {
            if ([entry isEqualToString:@"accounts"] || [entry isEqualToString:@"usage"]) continue;
            NSString *from = [source stringByAppendingPathComponent:entry];
            NSString *to = [target stringByAppendingPathComponent:entry];
            BOOL isDirectory = NO;
            [fm fileExistsAtPath:from isDirectory:&isDirectory];
            if (isDirectory && ![fm fileExistsAtPath:to]) {
                if (!WBCopyTree(from, to, error)) return NO;
            }
        }
    }
    return YES;
}

// MARK: - Python 初始化

static void WBAppendSearchPath(PyConfig *config, NSString *path) {
    wchar_t *wide = Py_DecodeLocale(path.fileSystemRepresentation, NULL);
    if (wide) {
        PyWideStringList_Append(&config->module_search_paths, wide);
        PyMem_RawFree(wide);
    }
}

static void WBRunGateway(NSInteger port) {
    NSString *bundle = NSBundle.mainBundle.bundlePath;
    NSString *pythonHome = [bundle stringByAppendingPathComponent:@"python"];
    NSString *stdlib = [pythonHome stringByAppendingPathComponent:@"lib/python3.13"];
    NSString *dynload = [stdlib stringByAppendingPathComponent:@"lib-dynload"];
    NSString *gateway = WBGatewayWorkingDirectory();

    NSError *copyError = nil;
    if (!WBPrepareGatewayFiles(&copyError)) {
        WBSetError(copyError.localizedDescription ?: @"无法准备网关文件");
        return;
    }
    if (chdir(gateway.fileSystemRepresentation) != 0) {
        WBSetError([NSString stringWithFormat:@"无法切换工作目录：%@", gateway]);
        return;
    }

    PyConfig config;
    PyConfig_InitIsolatedConfig(&config);
    config.parse_argv = 0;
    config.install_signal_handlers = 0;
    config.write_bytecode = 0;
    config.use_environment = 0;
    config.user_site_directory = 0;

    PyConfig_SetBytesString(&config, &config.home, pythonHome.fileSystemRepresentation);
    config.module_search_paths_set = 1;
    WBAppendSearchPath(&config, stdlib);
    WBAppendSearchPath(&config, dynload);
    WBAppendSearchPath(&config, gateway);

    NSString *portText = [NSString stringWithFormat:@"%ld", (long)port];
    char *argv[] = { "wb_proxy.py", "--port", (char *)portText.UTF8String,
                     "--host", "127.0.0.1", NULL };
    PyConfig_SetBytesArgv(&config, 5, argv);

    PyStatus status = Py_InitializeFromConfig(&config);
    PyConfig_Clear(&config);
    if (PyStatus_Exception(status)) {
        NSString *message = status.err_msg ? [NSString stringWithUTF8String:status.err_msg] : @"Python 初始化失败";
        WBSetError(message);
        return;
    }

    WBGatewayInitialized = YES;
    NSLog(@"[WorkBuddyGateway] Python ready, gateway dir: %@", gateway);

    NSString *script = [gateway stringByAppendingPathComponent:@"wb_proxy.py"];
    FILE *handle = fopen(script.fileSystemRepresentation, "r");
    if (!handle) {
        WBSetError([NSString stringWithFormat:@"找不到网关入口：%@", script]);
        return;
    }

    NSLog(@"[WorkBuddyGateway] starting gateway on 127.0.0.1:%ld", (long)port);
    int result = PyRun_SimpleFileExFlags(handle, script.fileSystemRepresentation, 1, NULL);
    NSLog(@"[WorkBuddyGateway] gateway exited with %d", result);
    if (result != 0) {
        WBSetError(@"网关进程退出，请查看运行日志");
    }
}

// MARK: - 入口

@implementation WBGateway

+ (void)startWithPort:(NSInteger)port {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        dispatch_queue_t queue = dispatch_queue_create("com.minis.workbuddy.gateway", DISPATCH_QUEUE_SERIAL);
        dispatch_async(queue, ^{
            @autoreleasepool {
                WBRunGateway(port);
            }
        });
    });
}

+ (BOOL)isInitialized { return WBGatewayInitialized; }

+ (NSString *)lastError { return WBGatewayError; }

@end
