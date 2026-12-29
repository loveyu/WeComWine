#include <windows.h>
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <wchar.h>

static BOOL is_wecom_shadow(HWND window)
{
    char class_name[64];
    WCHAR process_path[MAX_PATH];
    WCHAR *basename;
    DWORD pid, path_length = MAX_PATH;
    HANDLE process;
    BOOL matches;

    if (!GetClassNameA(window, class_name, sizeof(class_name)) ||
        strcmp(class_name, "PerryShadowWnd"))
        return FALSE;

    GetWindowThreadProcessId(window, &pid);
    process = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pid);
    if (!process) return FALSE;
    matches = QueryFullProcessImageNameW(process, 0, process_path, &path_length);
    CloseHandle(process);
    if (!matches) return FALSE;
    basename = wcsrchr(process_path, L'\\');
    return !_wcsicmp(basename ? basename + 1 : process_path, L"WXWork.exe");
}

static const char *residual_reason(HWND window)
{
    HWND owner;

    if (!IsWindowVisible(window)) return NULL;
    owner = GetWindow(window, GW_OWNER);
    if (!owner) return NULL;
    if (!IsWindow(owner)) return "owner-invalid";
    if (!IsWindowVisible(owner)) return "owner-hidden";
    return NULL;
}

static BOOL CALLBACK inspect_window(HWND window, LPARAM data)
{
    const char *reason;
    HWND owner;
    DWORD pid;
    RECT rect;
    ULONG xid;
    (void)data;

    if (!is_wecom_shadow(window) || !residual_reason(window)) return TRUE;

    /* 菜单显示/隐藏时会短暂失同步，延迟后再次确认，避免报告正常切换。 */
    Sleep(300);
    if (!is_wecom_shadow(window)) return TRUE;
    reason = residual_reason(window);
    if (!reason || !GetWindowRect(window, &rect)) return TRUE;
    xid = HandleToULong(GetPropA(window, "__wine_x11_whole_window"));
    if (!xid) return TRUE;

    GetWindowThreadProcessId(window, &pid);
    owner = GetWindow(window, GW_OWNER);
    printf("0x%lx 0x%lx %lu 0x%lx %ld %ld %ld %ld %s\n",
           xid, HandleToULong(window), pid, HandleToULong(owner),
           rect.left, rect.top, rect.right - rect.left,
           rect.bottom - rect.top, reason);
    return TRUE;
}

struct cleanup_context
{
    const ULONG *target_xids;
    int target_count;
    int close_failed;
};

static BOOL xid_in_list(ULONG xid, const ULONG *list, int count)
{
    int index;

    for (index = 0; index < count; ++index)
    {
        if (list[index] == xid) return TRUE;
    }
    return FALSE;
}

static BOOL CALLBACK inspect_and_cleanup_window(HWND window, LPARAM data)
{
    struct cleanup_context *ctx = (struct cleanup_context *)data;
    const char *reason;
    HWND owner;
    DWORD pid;
    RECT rect;
    ULONG xid;

    if (!is_wecom_shadow(window) || !residual_reason(window)) return TRUE;
    xid = HandleToULong(GetPropA(window, "__wine_x11_whole_window"));
    if (!xid || !xid_in_list(xid, ctx->target_xids, ctx->target_count)) return TRUE;

    /* 菜单显示/隐藏时会短暂失同步，延迟后再次确认，避免误关正常切换。 */
    Sleep(300);
    if (!is_wecom_shadow(window)) return TRUE;
    reason = residual_reason(window);
    if (!reason || !GetWindowRect(window, &rect)) return TRUE;
    if (HandleToULong(GetPropA(window, "__wine_x11_whole_window")) != xid) return TRUE;

    GetWindowThreadProcessId(window, &pid);
    owner = GetWindow(window, GW_OWNER);
    printf("0x%lx 0x%lx %lu 0x%lx %ld %ld %ld %ld %s\n",
           xid, HandleToULong(window), pid, HandleToULong(owner),
           rect.left, rect.top, rect.right - rect.left,
           rect.bottom - rect.top, reason);

    if (!strcmp(reason, "owner-invalid"))
    {
        if (!PostMessageW(window, WM_CLOSE, 0, 0))
        {
            fprintf(stderr, "PostMessage(WM_CLOSE) failed: %lu\n", GetLastError());
            ctx->close_failed = 1;
            return FALSE;
        }
        printf("close-requested 0x%lx 0x%lx %s\n",
               xid, HandleToULong(window), reason);
    }
    return TRUE;
}

static int close_residual_shadow(const char *window_arg, const char *xid_arg)
{
    char *end;
    ULONG window_id, xid;
    HWND window;
    const char *reason;

    errno = 0;
    window_id = strtoul(window_arg, &end, 0);
    if (errno || !window_id || end == window_arg || *end) return 2;
    xid = strtoul(xid_arg, &end, 0);
    if (errno || !xid || end == xid_arg || *end) return 2;
    window = (HWND)(ULONG_PTR)window_id;

    /* 关闭前重新核对身份；自动清理仅处理 owner 已失效的阴影。 */
    reason = is_wecom_shadow(window) ? residual_reason(window) : NULL;
    if (!reason || strcmp(reason, "owner-invalid") ||
        HandleToULong(GetPropA(window, "__wine_x11_whole_window")) != xid)
    {
        puts("close-skipped");
        return 1;
    }
    if (!PostMessageW(window, WM_CLOSE, 0, 0))
    {
        fprintf(stderr, "PostMessage(WM_CLOSE) failed: %lu\n", GetLastError());
        return 2;
    }
    puts("close-requested");
    return 0;
}

int main(int argc, char **argv)
{
    SetProcessDPIAware();
    if (argc == 4 && !strcmp(argv[1], "--close"))
        return close_residual_shadow(argv[2], argv[3]);
    if (argc >= 3 && !strcmp(argv[1], "--cleanup-xids"))
    {
        struct cleanup_context ctx;
        ULONG *xids;
        int i, count = argc - 2;

        xids = (ULONG *)malloc((size_t)count * sizeof(*xids));
        if (!xids) return 2;
        for (i = 0; i < count; ++i)
        {
            char *end;
            errno = 0;
            xids[i] = strtoul(argv[i + 2], &end, 0);
            if (errno || !xids[i] || end == argv[i + 2] || *end)
            {
                free(xids);
                return 2;
            }
        }
        ctx.target_xids = xids;
        ctx.target_count = count;
        ctx.close_failed = 0;
        if (!EnumWindows(inspect_and_cleanup_window, (LPARAM)&ctx) && !ctx.close_failed)
        {
            fprintf(stderr, "EnumWindows failed: %lu\n", GetLastError());
            free(xids);
            return 2;
        }
        free(xids);
        if (ctx.close_failed) return 2;
        puts("scan-complete");
        return 0;
    }
    if (argc != 1) return 2;
    if (!EnumWindows(inspect_window, 0))
    {
        fprintf(stderr, "EnumWindows failed: %lu\n", GetLastError());
        return 2;
    }
    puts("scan-complete");
    return 0;
}
