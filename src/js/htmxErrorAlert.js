import t from "./i18n.js";

let hideTimer;

function showError(message, networkError = false) {
    const alert = document.getElementById("htmx-error-alert");

    if (alert == null) {
        return;
    }

    alert.querySelector("[data-htmx-error-icon]").hidden = !networkError;
    alert.querySelector("[data-htmx-error-message]").textContent = message;
    alert.hidden = false;

    clearTimeout(hideTimer);
    hideTimer = setTimeout(() => {
        if (alert.isConnected) {
            alert.hidden = true;
        }
    }, 6000);
}

function messageForStatus(status) {
    switch (status) {
        case 400:
        case 422:
            return t("invalid_request");
        case 401:
            return t("sign_in_required");
        case 403:
            return t("forbidden");
        case 404:
            return t("not_found");
        case 409:
            return t("conflict");
        default:
            return t("server_error");
    }
}

export default function setupHtmxErrorAlert() {
    // 错误响应只显示提示，不让 hx-head 提前修改当前页面的标题和元数据。
    document.addEventListener("htmx:head:before:merge", (event) => {
        if (event.detail.ctx.response.status >= 400) {
            event.preventDefault();
        }
    });

    document.addEventListener("htmx:response:error", (event) => {
        const { response } = event.detail.ctx;
        const errorCode = response.raw.headers.get("X-Error-Code");

        showError(errorCode === "topic_closed" ? t("topic_closed") : messageForStatus(response.status));
    });

    document.addEventListener("htmx:error", (event) => {
        const { ctx, error } = event.detail;
        // HTMX 原生超时使用 "timeout" 作为取消原因，主动取消请求时不显示错误。
        const timedOut = ctx?.request?.signal?.reason === "timeout";

        if ((error?.name === "AbortError" || ctx?.request?.signal?.aborted) && !timedOut) {
            return;
        }

        if (!navigator.onLine) {
            showError(t("offline"), true);
        } else if (timedOut) {
            showError(t("timeout"));
        } else if (ctx != null && ctx.response == null) {
            showError(t("connection_failed"), true);
        } else {
            showError(t("interaction_failed"));
        }
    });
}
