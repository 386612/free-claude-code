#import "FCCPythonRuntime.h"
#import <Python/Python.h>

static BOOL FCCPythonStarted = NO;
static PyObject *FCCConsoleGlobals = NULL;

static wchar_t *FCCWideString(NSString *value) {
    return Py_DecodeLocale(value.UTF8String, NULL);
}

static NSError *FCCPythonNSError(NSInteger code, NSString *message) {
    return [NSError errorWithDomain:@"FCCPython"
        code:code
        userInfo:@{NSLocalizedDescriptionKey: message ?: @"Python runtime error"}];
}

static NSString *FCCCurrentPythonError(void) {
    if (!PyErr_Occurred()) {
        NSString *path = [NSHomeDirectory() stringByAppendingPathComponent:@"fcc-python-startup-error.txt"];
        NSString *saved = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil];
        return saved.length ? saved : @"Python側でエラーが発生しました。";
    }
    PyObject *type = NULL;
    PyObject *value = NULL;
    PyObject *traceback = NULL;
    PyErr_Fetch(&type, &value, &traceback);
    PyErr_NormalizeException(&type, &value, &traceback);
    PyObject *description = value ? PyObject_Str(value) : NULL;
    const char *utf8 = description ? PyUnicode_AsUTF8(description) : NULL;
    NSString *message = utf8 ? [NSString stringWithUTF8String:utf8] : @"Python側でエラーが発生しました。";
    Py_XDECREF(description);
    Py_XDECREF(type);
    Py_XDECREF(value);
    Py_XDECREF(traceback);
    return message;
}

@implementation FCCPythonRuntime

- (BOOL)start:(NSError **)error {
    @synchronized ([FCCPythonRuntime class]) {
        if (FCCPythonStarted) return YES;
        if (Py_IsInitialized()) {
            // A previous validation may have failed after CPython initialized.
            // Re-run the imports instead of permanently blocking every retry.
            PyGILState_STATE gil = PyGILState_Ensure();
            NSString *diagnosticPath = [NSHomeDirectory() stringByAppendingPathComponent:@"fcc-python-startup-error.txt"];
            [[NSFileManager defaultManager] removeItemAtPath:diagnosticPath error:nil];
            int retryResult = PyRun_SimpleString(
                "import sys, traceback\n"
                "sys.dont_write_bytecode = True\n"
                "try:\n"
                " import os, certifi\n"
                " ca_bundle = certifi.where()\n"
                " os.environ['SSL_CERT_FILE'] = ca_bundle\n"
                " os.environ['REQUESTS_CA_BUNDLE'] = ca_bundle\n"
                " os.environ['CURL_CA_BUNDLE'] = ca_bundle\n"
                " import jiter\n"
                " import os, certifi\n"
            " ca_bundle = certifi.where()\n"
            " os.environ['SSL_CERT_FILE'] = ca_bundle\n"
            " os.environ['REQUESTS_CA_BUNDLE'] = ca_bundle\n"
            " os.environ['CURL_CA_BUNDLE'] = ca_bundle\n"
            " import jiter\n"
            " import pydantic_core\n"
                " import pydantic_core._pydantic_core\n"
                " import fastapi\n"
                " import uvicorn\n"
                " import fcc_ios_runtime\n"
                "except BaseException:\n"
                " import os\n"
                " details = ['[iOS Python diagnostics]', 'sys.executable=' + repr(sys.executable), 'sys.path=' + repr(sys.path)]\n"
                " details += ['package check ' + p + ': ' + str(os.path.exists(os.path.join(p, 'pydantic_core', '__init__.py'))) for p in sys.path]\n"
                " open(os.path.join(os.path.expanduser('~'), 'fcc-python-startup-error.txt'), 'w').write(traceback.format_exc() + '\\n' + '\\n'.join(details))\n"
                " raise\n"
            );
            if (retryResult != 0) {
                NSString *message = FCCCurrentPythonError();
                if (error) *error = FCCPythonNSError(5, message);
                PyErr_Clear();
                PyGILState_Release(gil);
                return NO;
            }
            FCCPythonStarted = YES;
            PyGILState_Release(gil);
            return YES;
        }

        NSString *homeDirectory = NSHomeDirectory();
        setenv("HOME", homeDirectory.UTF8String, 1);
        setenv("PYTHONDONTWRITEBYTECODE", "1", 1);

        PyStatus status;
        PyPreConfig preconfig;
        PyPreConfig_InitIsolatedConfig(&preconfig);
        preconfig.utf8_mode = 1;
        status = Py_PreInitialize(&preconfig);
        if (PyStatus_Exception(status)) {
            if (error) *error = FCCPythonNSError(2,
                [NSString stringWithUTF8String:status.err_msg ?: "Pythonの事前初期化に失敗しました。"]);
            return NO;
        }

        NSString *bundle = NSBundle.mainBundle.bundlePath;
        NSString *pythonHome = [bundle stringByAppendingPathComponent:@"python"];
        NSString *versionPath = [pythonHome stringByAppendingPathComponent:@"lib/python3.14"];
        NSString *dynloadPath = [versionPath stringByAppendingPathComponent:@"lib-dynload"];
        // Resolve bundled Python packages from the app resource directory, with layout fallbacks.
        NSString *resourceRoot = NSBundle.mainBundle.resourcePath ?: bundle;
        NSArray<NSString *> *packageSearchPaths = @[
            [bundle stringByAppendingPathComponent:@"python-packages"],
            [resourceRoot stringByAppendingPathComponent:@"python-packages"],
            [[bundle stringByAppendingPathComponent:@"Resources"] stringByAppendingPathComponent:@"python-packages"]
        ];
        NSString *packagesPath = packageSearchPaths.firstObject;
        for (NSString *candidate in packageSearchPaths) {
            BOOL isDirectory = NO;
            if ([[NSFileManager defaultManager] fileExistsAtPath:candidate isDirectory:&isDirectory] && isDirectory) {
                packagesPath = candidate;
                break;
            }
        }

        PyConfig config;
        PyConfig_InitIsolatedConfig(&config);
        config.install_signal_handlers = 0;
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
            if (error) *error = FCCPythonNSError(3, @"Pythonのパスを設定できません。");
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
            NSMutableArray<NSString *> *pythonPaths = [@[versionPath, dynloadPath] mutableCopy];
            [pythonPaths addObjectsFromArray:packageSearchPaths];
            for (NSString *path in pythonPaths) {
                wchar_t *widePath = FCCWideString(path);
                if (!widePath) {
                    status = PyStatus_Error("Pythonモジュールのパスを読み取れません。");
                    break;
                }
                status = PyWideStringList_Append(&config.module_search_paths, widePath);
                PyMem_RawFree(widePath);
                if (PyStatus_Exception(status)) break;
            }
        }

        if (!PyStatus_Exception(status)) status = Py_InitializeFromConfig(&config);
        PyConfig_Clear(&config);

        if (PyStatus_Exception(status)) {
            if (error) *error = FCCPythonNSError(4,
                [NSString stringWithUTF8String:status.err_msg ?: "Pythonの初期化に失敗しました。"]);
            return NO;
        }

        NSString *diagnosticPath = [homeDirectory stringByAppendingPathComponent:@"fcc-python-startup-error.txt"];
        [[NSFileManager defaultManager] removeItemAtPath:diagnosticPath error:nil];
        int result = PyRun_SimpleString(
            "import sys, traceback\n"
            "sys.dont_write_bytecode = True\n"
            "try:\n"
            " import os, certifi\n"
            " ca_bundle = certifi.where()\n"
            " os.environ['SSL_CERT_FILE'] = ca_bundle\n"
            " os.environ['REQUESTS_CA_BUNDLE'] = ca_bundle\n"
            " os.environ['CURL_CA_BUNDLE'] = ca_bundle\n"
            " import jiter\n"
            " import pydantic_core\n"
            " import pydantic_core._pydantic_core\n"
            " import fastapi\n"
            " import uvicorn\n"
            " import fcc_ios_runtime\n"
            " print('FCC embedded CPython', sys.version)\n"
            " print('pydantic-core', pydantic_core.__version__)\n"
            " print('FastAPI', fastapi.__version__)\n"
            "except BaseException:\n"
            " import os\n"
            " details = ['[iOS Python diagnostics]', 'sys.executable=' + repr(sys.executable), 'sys.path=' + repr(sys.path)]\n"
            " details += ['package check ' + p + ': ' + str(os.path.exists(os.path.join(p, 'pydantic_core', '__init__.py'))) for p in sys.path]\n"
            " open(os.path.join(os.path.expanduser('~'), 'fcc-python-startup-error.txt'), 'w').write(traceback.format_exc() + '\\n' + '\\n'.join(details))\n"
            " raise\n"
        );
        if (result != 0) {
            NSString *message = FCCCurrentPythonError();
            if (error) *error = FCCPythonNSError(5, message);
            PyErr_Clear();
            PyEval_SaveThread();
            return NO;
        }

        FCCPythonStarted = YES;
        PyEval_SaveThread();
        return YES;
    }
}

- (NSInteger)startServer:(NSError **)error {
    if (!FCCPythonStarted || !Py_IsInitialized()) {
        if (error) *error = FCCPythonNSError(6, @"先にPython実行環境を初期化してください。");
        return 0;
    }

    PyGILState_STATE gil = PyGILState_Ensure();
    PyObject *module = PyImport_ImportModule("fcc_ios_runtime");
    PyObject *function = module ? PyObject_GetAttrString(module, "start_server") : NULL;
    PyObject *result = function ? PyObject_CallNoArgs(function) : NULL;
    NSInteger port = 0;
    if (result && PyLong_Check(result)) {
        port = (NSInteger)PyLong_AsLong(result);
    } else if (error) {
        *error = FCCPythonNSError(7, FCCCurrentPythonError());
    }
    Py_XDECREF(result);
    Py_XDECREF(function);
    Py_XDECREF(module);
    if (PyErr_Occurred()) PyErr_Clear();
    PyGILState_Release(gil);
    return port;
}

- (void)stopServer {
    if (!FCCPythonStarted || !Py_IsInitialized()) return;
    PyGILState_STATE gil = PyGILState_Ensure();
    PyObject *module = PyImport_ImportModule("fcc_ios_runtime");
    PyObject *function = module ? PyObject_GetAttrString(module, "stop_server") : NULL;
    PyObject *result = function ? PyObject_CallNoArgs(function) : NULL;
    Py_XDECREF(result);
    Py_XDECREF(function);
    Py_XDECREF(module);
    if (PyErr_Occurred()) PyErr_Clear();
    PyGILState_Release(gil);
}

- (NSString *)executePython:(NSString *)source error:(NSError **)error {
    if (!FCCPythonStarted || !Py_IsInitialized()) {
        if (error) *error = FCCPythonNSError(8, @"先にPython実行環境を初期化してください。");
        return @"";
    }

    PyGILState_STATE gil = PyGILState_Ensure();
    if (!FCCConsoleGlobals) {
        FCCConsoleGlobals = PyDict_New();
        if (FCCConsoleGlobals) {
            PyDict_SetItemString(FCCConsoleGlobals, "__builtins__", PyEval_GetBuiltins());
            const char *bootstrap =
                "import ast, contextlib, os, traceback\n"
                "def _fcc_console_execute(source):\n"
                "    path = os.path.join(os.path.expanduser('~'), '.fcc', 'logs', 'console-output.txt')\n"
                "    os.makedirs(os.path.dirname(path), exist_ok=True)\n"
                "    with open(path, 'w', encoding='utf-8', buffering=1) as output:\n"
                "        with contextlib.redirect_stdout(output), contextlib.redirect_stderr(output):\n"
                "            try:\n"
                "                tree = ast.parse(source, filename='<fcc-console>', mode='exec')\n"
                "                if tree.body and isinstance(tree.body[-1], ast.Expr):\n"
                "                    last = tree.body.pop()\n"
                "                    if tree.body:\n"
                "                        exec(compile(ast.Module(body=tree.body, type_ignores=[]), '<fcc-console>', 'exec'), globals(), globals())\n"
                "                    value = eval(compile(ast.Expression(last.value), '<fcc-console>', 'eval'), globals(), globals())\n"
                "                    if value is not None: print(repr(value))\n"
                "                else:\n"
                "                    exec(compile(tree, '<fcc-console>', 'exec'), globals(), globals())\n"
                "            except BaseException:\n"
                "                traceback.print_exc()\n"
                "            output.flush()\n";
            PyObject *bootstrapResult = PyRun_String(bootstrap, Py_file_input, FCCConsoleGlobals, FCCConsoleGlobals);
            Py_XDECREF(bootstrapResult);
        }
    }

    PyObject *function = FCCConsoleGlobals ? PyDict_GetItemString(FCCConsoleGlobals, "_fcc_console_execute") : NULL;
    PyObject *argument = PyUnicode_FromString(source.UTF8String ?: "");
    PyObject *result = (function && argument) ? PyObject_CallFunctionObjArgs(function, argument, NULL) : NULL;
    NSString *output = [self readConsoleOutput];
    if (!result && error) *error = FCCPythonNSError(9, FCCCurrentPythonError());
    Py_XDECREF(result);
    Py_XDECREF(argument);
    if (PyErr_Occurred()) PyErr_Clear();
    PyGILState_Release(gil);
    return output ?: @"";
}

- (NSString *)readConsoleOutput {
    NSString *path = [NSHomeDirectory() stringByAppendingPathComponent:@".fcc/logs/console-output.txt"];
    NSString *output = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil];
    return output ?: @"";
}

@end
