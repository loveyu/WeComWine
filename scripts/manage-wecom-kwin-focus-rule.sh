#!/usr/bin/env bash

set -Eeuo pipefail

readonly RULE_ID="wecom-wine-allow-focus"
readonly KWIN_RULES_FILE="kwinrulesrc"
readonly XDG_CONFIG_HOME="${XDG_CONFIG_HOME:-${HOME}/.config}"
readonly XDG_STATE_HOME="${XDG_STATE_HOME:-${HOME}/.local/state}"
readonly KWIN_RULES_PATH="${XDG_CONFIG_HOME}/${KWIN_RULES_FILE}"
readonly BACKUP_DIR="${XDG_STATE_HOME}/wecom-flatpak-poc/backups"
readonly BACKUP_FILE="${BACKUP_DIR}/kwinrulesrc.before-wecom-focus-rule"

mode="install"
case "${1:-}" in
    ''|--install)
        mode="install"
        ;;
    --remove)
        mode="remove"
        ;;
    *)
        printf '用法：%s [--install|--remove]\n' "$0" >&2
        exit 64
        ;;
esac

read_key() {
    local group="$1"
    local key="$2"

    kreadconfig6 --file "${KWIN_RULES_PATH}" \
        --group "${group}" --key "${key}" 2>/dev/null || true
}

rule_list_count() {
    local rule_list="$1"

    tr ',' '\n' <<< "${rule_list}" | awk 'NF { count++ } END { print count + 0 }'
}

reconfigure_kwin() {
    local qdbus_command=''
    local variable=''
    local value=''

    if [[ "${WECOM_SKIP_KWIN_RECONFIGURE:-0}" == "1" || \
          "${WECOM_SKIP_SYSTEMD_RELOAD:-0}" == "1" ]]; then
        return 0
    fi

    for variable in DISPLAY DBUS_SESSION_BUS_ADDRESS; do
        [[ -n "${!variable:-}" ]] && continue
        value="$(systemctl --user show-environment 2>/dev/null | \
            sed -n "s/^${variable}=//p" | head -n 1 || true)"
        [[ -n "${value}" ]] && export "${variable}=${value}"
    done

    for qdbus_command in qdbus6 qdbus; do
        command -v "${qdbus_command}" >/dev/null 2>&1 || continue
        timeout 5s "${qdbus_command}" org.kde.KWin /KWin reconfigure \
            >/dev/null 2>&1 || true
        return 0
    done
}

backup_rules_once() {
    if [[ -f "${KWIN_RULES_PATH}" ]]; then
        install -d "${BACKUP_DIR}"
        if [[ ! -e "${BACKUP_FILE}" ]]; then
            cp -a "${KWIN_RULES_PATH}" "${BACKUP_FILE}"
        fi
    fi
}

if ! command -v kwriteconfig6 >/dev/null 2>&1 || \
   ! command -v kreadconfig6 >/dev/null 2>&1; then
    exit 0
fi

if [[ "${mode}" == "remove" ]]; then
    if [[ ! -f "${KWIN_RULES_PATH}" ]] || \
       ! grep -Fq "${RULE_ID}" "${KWIN_RULES_PATH}"; then
        exit 0
    fi

    rule_list="$(read_key General rules)"
    filtered_list="$(tr ',' '\n' <<< "${rule_list}" | \
        awk -v rule_id="${RULE_ID}" 'NF && $0 != rule_id' | \
        paste -sd, - || true)"
    if [[ -n "${filtered_list}" ]]; then
        kwriteconfig6 --file "${KWIN_RULES_PATH}" \
            --group General --key rules "${filtered_list}"
    else
        kwriteconfig6 --file "${KWIN_RULES_PATH}" \
            --group General --key rules --delete ''
    fi
    kwriteconfig6 --file "${KWIN_RULES_PATH}" \
        --group General --key count "$(rule_list_count "${filtered_list}")"

    for key in Description Enabled wmclass wmclassmatch wmclasscomplete \
        fsplevel fsplevelrule; do
        kwriteconfig6 --file "${KWIN_RULES_PATH}" \
            --group "${RULE_ID}" --key "${key}" --delete ''
    done

    reconfigure_kwin
    printf '已清理 KWin 企业微信焦点规则：%s\n' "${RULE_ID}"
    exit 0
fi

# 仅设置焦点防抢占级别（fsplevel=0），绝不写入任何边框或置顶规则。
install -d "${XDG_CONFIG_HOME}"
rule_list="$(read_key General rules)"
rule_listed=0
if tr ',' '\n' <<< "${rule_list}" | grep -Fxq "${RULE_ID}"; then
    rule_listed=1
fi

if (( rule_listed == 1 )) && \
   [[ "$(read_key "${RULE_ID}" Enabled)" == "true" ]] && \
   [[ "$(read_key "${RULE_ID}" wmclass)" == "com.qq.weixin.work.deepin" ]] && \
   [[ "$(read_key "${RULE_ID}" wmclassmatch)" == "1" ]] && \
   [[ "$(read_key "${RULE_ID}" wmclasscomplete)" == "false" ]] && \
   [[ "$(read_key "${RULE_ID}" fsplevel)" == "0" ]] && \
   [[ "$(read_key "${RULE_ID}" fsplevelrule)" == "2" ]]; then
    exit 0
fi

backup_rules_once

if (( rule_listed == 0 )); then
    if [[ -n "${rule_list}" ]]; then
        updated_list="${rule_list},${RULE_ID}"
    else
        updated_list="${RULE_ID}"
    fi
    kwriteconfig6 --file "${KWIN_RULES_PATH}" \
        --group General --key rules "${updated_list}"
    kwriteconfig6 --file "${KWIN_RULES_PATH}" \
        --group General --key count "$(rule_list_count "${updated_list}")"
fi

kwriteconfig6 --file "${KWIN_RULES_PATH}" \
    --group "${RULE_ID}" --key Description '企业微信：允许弹出图片等窗口获得焦点'
kwriteconfig6 --file "${KWIN_RULES_PATH}" \
    --group "${RULE_ID}" --key Enabled --type bool true
kwriteconfig6 --file "${KWIN_RULES_PATH}" \
    --group "${RULE_ID}" --key wmclass 'com.qq.weixin.work.deepin'
kwriteconfig6 --file "${KWIN_RULES_PATH}" \
    --group "${RULE_ID}" --key wmclassmatch 1
kwriteconfig6 --file "${KWIN_RULES_PATH}" \
    --group "${RULE_ID}" --key wmclasscomplete --type bool false
kwriteconfig6 --file "${KWIN_RULES_PATH}" \
    --group "${RULE_ID}" --key fsplevel 0
kwriteconfig6 --file "${KWIN_RULES_PATH}" \
    --group "${RULE_ID}" --key fsplevelrule 2

reconfigure_kwin
printf '已配置 KWin 企业微信弹窗焦点规则：%s\n' "${RULE_ID}"
