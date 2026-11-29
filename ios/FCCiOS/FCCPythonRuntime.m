#import "FCCPythonRuntime.h"
#import <Python/Python.h>

static BOOL FCCPythonStarted = NO;

static wchar_t *FCCWideString(NSString *value) {
    return Py_DecodeLocale(value.UTF8String, NULL);
}

@implementation FCCPythonRuntime

- (BOOL)start:(NSError **)error {
    @synchronized ([FCCPythonRuntime class]) {
        if (FCCPythonStarted || Py_IsInitialized()) {
            FCCPythonStarted = YES;
            return YES;
        }

        PyStatus status;
        PyPreConfig preconfig;
        PyPreConfig_InitIsolatedConfig(&preconfig);
        preconfig.utf8_mode = 1;
        status = Py_PreInitialize(&preconfig);
        if (PyStatus_Exception(status)) {
            if (error) *error = [NSError errorWithDomain:@"FCCPython"
                code:1 userInfo:@{NSLocalizedDescriptionKey:
                    [NSString stringWithUTF8String:status.err_msg ?: "Python pre-initialization failed"]}];
            return NO;
        }

        NSString *bundle = NSBundle.mainBundle.bundlePath;
        NSString *pythonHome = [bundle stringByAppendingPathComponent:@"python"];
        NSString *versionPath = [pythonHome stringByAppendingPathComponent:@"lib/python3.14"];
        NSString *dynloadPath = [versionPath stringByAppendingPathComponent:@"lib-dynload"];
        NSString *nativePackagesPath = [bundle stringByAppendingPathComponent:@"native-packages"];
        NSString *packagesPath = [bundle stringByAppendingPathComponent:@"python-packages.zip"];

        PyConfig config;
        PyConfig_InitIsolatedConfig(&config);
        config.install_signal_handlers = 1;
        config.use_environment = 0;
        config.write_bytecode = 0;
        config.buffered_stdio = 0;
        config.site_import = 1;

        wchar_t *home = FCCWideString(pythonHome);
        wchar_t *program = FCCWideString(NSBundle.mainBundle.executablePath ?: @"FCC");
        if (!home || !program) {
            if (home) PyMem_RawFree(home);
            if (program) PyMem_RawFree(program);
            PyConfig_Clear(&config);
            if (error) *error = [NSError errorWithDomain:@"FCCPython" code:2
                userInfo:@{NSLocalizedDescriptionKey: @"Unable to prepare Python paths"}];
            return NO;
        }

        status = PyConfig_SetString(&config, &config.home, home);
        PyMem_RawFree(home);
        if (!PyStatus_Exception(status)) {
            status = PyConfig_SetString(&config, &config.program_name, program);
        }
        PyMem_RawFree(program);

        if (!PyStatus_Exception(status)) {
            config.module_search_paths_set = 1;
            for (NSString *path in @[versionPath, dynloadPath, nativePackagesPath, packagesPath]) {
                wchar_t *widePath = FCCWideString(path);
                if (!widePath) {
                    status = PyStatus_Error("Unable to decode Python module path");
                    break;
                }
                status = PyWideStringList_Append(&config.module_search_paths, widePath);
                PyMem_RawFree(widePath);
                if (PyStatus_Exception(status)) break;
            }
        }

        if (!PyStatus_Exception(status)) {
            status = Py_InitializeFromConfig(&config);
        }
        PyConfig_Clear(&config);

        if (PyStatus_Exception(status)) {
            if (error) *error = [NSError errorWithDomain:@"FCCPython"
                code:3 userInfo:@{NSLocalizedDescriptionKey:
                    [NSString stringWithUTF8String:status.err_msg ?: "Python initialization failed"]}];
            return NO;
        }

        int result = PyRun_SimpleString(
            "import sys\n"
            "sys.dont_write_bytecode = True\n"
            "import pydantic_core\n"
            "import pydantic_core._pydantic_core\n"
            "print('FCC embedded CPython', sys.version)\n"
            "print('pydantic-core', pydantic_core.__version__)\n"
        );
        if (result != 0) {
            if (error) *error = [NSError errorWithDomain:@"FCCPython" code:4
                userInfo:@{NSLocalizedDescriptionKey: @"Python initialized but native dependency check failed"}];
            return NO;
        }

        FCCPythonStarted = YES;
        return YES;
    }
}
@end
