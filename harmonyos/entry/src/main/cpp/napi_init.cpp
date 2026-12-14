#include "napi/native_api.h"
#include <web/arkweb_error_code.h>
#include <web/arkweb_interface.h>
#include <web/arkweb_scheme_handler.h>
#include <cstdlib>
#include <cstring>
#include <string>

// 由 libxray.so 导出的 CGo 桥接接口（API Version 3）
extern "C" {
char* CGoInvoke(char* requestJSON);
void CGoFree(char* value);
}

namespace {

static const char* kNullRespError = "{\"success\":false,\"error\":\"LibXray 返回空响应\"}";

// 从 napi_value 安全读取完整 UTF-8 字符串
bool ReadUtf8String(napi_env env, napi_value val, std::string& out) {
    size_t len = 0;
    napi_status st = napi_get_value_string_utf8(env, val, nullptr, 0, &len);
    if (st != napi_ok) {
        return false;
    }
    out.assign(len, '\0');
    if (len == 0) {
        return true;
    }
    size_t copied = 0;
    st = napi_get_value_string_utf8(env, val, &out[0], len + 1, &copied);
    if (st != napi_ok) {
        return false;
    }
    out.resize(copied);
    return true;
}

// 在当前线程调用 CGoInvoke 并安全释放内存
std::string CallLibXray(const std::string& reqJson) {
    char* reqBuf = strdup(reqJson.c_str());
    if (reqBuf == nullptr) {
        return "{\"success\":false,\"error\":\"内存分配失败\"}";
    }
    char* resPtr = CGoInvoke(reqBuf);
    free(reqBuf);
    if (resPtr == nullptr) {
        return kNullRespError;
    }
    std::string result(resPtr);
    CGoFree(resPtr);
    return result;
}

struct AsyncInvokeContext {
    napi_async_work work = nullptr;
    napi_deferred deferred = nullptr;
    std::string requestJson;
    std::string responseJson;
};

void ExecuteInvokeWork(napi_env /*env*/, void* data) {
    auto* ctx = static_cast<AsyncInvokeContext*>(data);
    ctx->responseJson = CallLibXray(ctx->requestJson);
}

void CompleteInvokeWork(napi_env env, napi_status status, void* data) {
    auto* ctx = static_cast<AsyncInvokeContext*>(data);
    napi_value resultVal = nullptr;
    if (status == napi_ok) {
        napi_create_string_utf8(env, ctx->responseJson.c_str(), ctx->responseJson.size(), &resultVal);
        napi_resolve_deferred(env, ctx->deferred, resultVal);
    } else {
        const char* errJson = "{\"success\":false,\"error\":\"异步调度失败\"}";
        napi_create_string_utf8(env, errJson, strlen(errJson), &resultVal);
        napi_resolve_deferred(env, ctx->deferred, resultVal);
    }
    napi_delete_async_work(env, ctx->work);
    delete ctx;
}

// 同步调用入口：invoke(requestJson: string): string
napi_value InvokeSync(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1] = {nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);

    if (argc < 1) {
        napi_throw_error(env, nullptr, "缺少 requestJson 参数");
        return nullptr;
    }

    std::string reqJson;
    if (!ReadUtf8String(env, args[0], reqJson)) {
        napi_throw_error(env, nullptr, "requestJson 必须为字符串");
        return nullptr;
    }

    std::string resp = CallLibXray(reqJson);
    napi_value out = nullptr;
    napi_create_string_utf8(env, resp.c_str(), resp.size(), &out);
    return out;
}

// 异步调用入口：invokeAsync(requestJson: string): Promise<string>
napi_value InvokeAsync(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1] = {nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);

    if (argc < 1) {
        napi_throw_error(env, nullptr, "缺少 requestJson 参数");
        return nullptr;
    }

    std::string reqJson;
    if (!ReadUtf8String(env, args[0], reqJson)) {
        napi_throw_error(env, nullptr, "requestJson 必须为字符串");
        return nullptr;
    }

    auto* ctx = new AsyncInvokeContext();
    ctx->requestJson = std::move(reqJson);

    napi_value promise = nullptr;
    napi_status st = napi_create_promise(env, &ctx->deferred, &promise);
    if (st != napi_ok) {
        delete ctx;
        napi_throw_error(env, nullptr, "创建 Promise 失败");
        return nullptr;
    }

    napi_value resourceName = nullptr;
    napi_create_string_utf8(env, "LibXrayInvokeAsync", NAPI_AUTO_LENGTH, &resourceName);

    st = napi_create_async_work(
        env,
        nullptr,
        resourceName,
        ExecuteInvokeWork,
        CompleteInvokeWork,
        ctx,
        &ctx->work);
    if (st != napi_ok) {
        delete ctx;
        napi_throw_error(env, nullptr, "创建异步任务失败");
        return nullptr;
    }

    st = napi_queue_async_work(env, ctx->work);
    if (st != napi_ok) {
        napi_delete_async_work(env, ctx->work);
        delete ctx;
        napi_throw_error(env, nullptr, "入队异步任务失败");
        return nullptr;
    }

    return promise;
}

// 同步读取 ArkWeb Cookie（支持包含 HttpOnly，用于 Boq HTTP 中继复用登录态）
napi_value FetchWebCookie(napi_env env, napi_callback_info info) {
    size_t argc = 3;
    napi_value args[3] = {nullptr, nullptr, nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);

    std::string url;
    if (argc < 1 || !ReadUtf8String(env, args[0], url) || url.empty()) {
        napi_value emptyOut = nullptr;
        napi_create_string_utf8(env, "", 0, &emptyOut);
        return emptyOut;
    }

    bool incognito = false;
    if (argc >= 2) {
        napi_valuetype valType = napi_undefined;
        if (napi_typeof(env, args[1], &valType) == napi_ok && valType == napi_boolean) {
            napi_get_value_bool(env, args[1], &incognito);
        }
    }

    bool includeHttpOnly = true;
    if (argc >= 3) {
        napi_valuetype valType = napi_undefined;
        if (napi_typeof(env, args[2], &valType) == napi_ok && valType == napi_boolean) {
            napi_get_value_bool(env, args[2], &includeHttpOnly);
        }
    }

    auto* api = reinterpret_cast<ArkWeb_CookieManagerAPI*>(
        OH_ArkWeb_GetNativeAPI(ARKWEB_NATIVE_COOKIE_MANAGER));
    if (api == nullptr || ARKWEB_MEMBER_MISSING(api, fetchCookieSync)) {
        napi_value emptyOut = nullptr;
        napi_create_string_utf8(env, "", 0, &emptyOut);
        return emptyOut;
    }

    char* cookieVal = nullptr;
    ArkWeb_ErrorCode code = api->fetchCookieSync(url.c_str(), incognito, includeHttpOnly, &cookieVal);
    std::string result;
    if (code == ARKWEB_SUCCESS && cookieVal != nullptr) {
        result.assign(cookieVal);
    }
    if (cookieVal != nullptr) {
        OH_ArkWeb_ReleaseString(cookieVal);
    }

    napi_value out = nullptr;
    napi_create_string_utf8(env, result.c_str(), result.size(), &out);
    return out;
}

} // namespace

EXTERN_C_START
static napi_value Init(napi_env env, napi_value exports) {
    napi_property_descriptor desc[] = {
        {"invoke", nullptr, InvokeSync, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"invokeAsync", nullptr, InvokeAsync, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"fetchWebCookie", nullptr, FetchWebCookie, nullptr, nullptr, nullptr, napi_default, nullptr},
    };
    napi_define_properties(env, exports, sizeof(desc) / sizeof(desc[0]), desc);
    return exports;
}
EXTERN_C_END

static napi_module xrayBridgeModule = {
    .nm_version = 1,
    .nm_flags = 0,
    .nm_filename = nullptr,
    .nm_register_func = Init,
    .nm_modname = "xraybridge",
    .nm_priv = ((void*)0),
    .reserved = {0},
};

extern "C" __attribute__((constructor)) void RegisterXraybridgeModule(void) {
    napi_module_register(&xrayBridgeModule);
}
