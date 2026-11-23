import { expect, test } from "bun:test";
import setupHtmxErrorAlert from "../../src/js/htmxErrorAlert.js";

function withErrorAlert(callback) {
    const originalDocument = globalThis.document;
    const originalSetTimeout = globalThis.setTimeout;
    const originalNavigator = Object.getOwnPropertyDescriptor(globalThis, "navigator");
    const message = { textContent: "" };
    const icon = { hidden: true };
    const alert = {
        hidden: true,
        querySelector: (selector) => selector === "[data-htmx-error-message]" ? message : icon,
    };
    const translations = { textContent: JSON.stringify({
        invalid_request: "请求内容有误",
        sign_in_required: "请先登录",
        forbidden: "没有权限",
        not_found: "内容不存在",
        conflict: "发生冲突",
        topic_closed: "主题已关闭，无法回复。",
        server_error: "服务器错误",
        offline: "网络已断开",
        timeout: "请求超时",
        connection_failed: "无法连接服务器",
        interaction_failed: "页面交互失败",
    }) };

    try {
        globalThis.setTimeout = () => 0;
        globalThis.document = Object.assign(new EventTarget(), {
            getElementById: (id) => id === "htmx-error-alert" ? alert : translations,
        });
        Object.defineProperty(globalThis, "navigator", { configurable: true, value: { onLine: true } });
        setupHtmxErrorAlert();

        callback({ alert, message, icon });
    } finally {
        globalThis.document = originalDocument;
        globalThis.setTimeout = originalSetTimeout;

        if (originalNavigator) {
            Object.defineProperty(globalThis, "navigator", originalNavigator);
        } else {
            delete globalThis.navigator;
        }
    }
}

test("shows localized messages for HTTP error statuses", () => {
    withErrorAlert(({ alert, message }) => {
        for (const [status, expected] of [
            [400, "请求内容有误"], [401, "请先登录"], [403, "没有权限"],
            [404, "内容不存在"], [409, "发生冲突"], [422, "请求内容有误"], [500, "服务器错误"],
        ]) {
            const raw = new Response(null, { status });

            document.dispatchEvent(new CustomEvent("htmx:response:error", {
                detail: { ctx: { response: { status, raw } } },
            }));

            expect(message.textContent).toBe(expected);
            expect(alert.hidden).toBe(false);
        }
    });
});

test("shows the closed-topic message for its error code and preserves generic status messages", () => {
    withErrorAlert(({ alert, message }) => {
        for (const [code, expected] of [["topic_closed", "主题已关闭，无法回复。"], [null, "发生冲突"], ["unknown", "发生冲突"]]) {
            const headers = code ? { "X-Error-Code": code } : {};
            const raw = new Response(null, { status: 409, headers });

            document.dispatchEvent(new CustomEvent("htmx:response:error", {
                detail: { ctx: { response: { status: 409, raw } } },
            }));

            expect(message.textContent).toBe(expected);
            expect(alert.hidden).toBe(false);
        }
    });
});

test("shows a generic server error for proxy failures", () => {
    withErrorAlert(({ alert, message }) => {
        const raw = new Response("Bad Gateway", { status: 502 });

        document.dispatchEvent(new CustomEvent("htmx:response:error", {
            detail: { ctx: { response: { status: 502, raw } } },
        }));

        expect(message.textContent).toBe("服务器错误");
        expect(alert.hidden).toBe(false);
    });
});

test("keeps offline, connection and timeout messages on the client", () => {
    withErrorAlert(({ alert, message, icon }) => {
        navigator.onLine = false;
        document.dispatchEvent(new CustomEvent("htmx:error", { detail: { ctx: {} } }));

        expect(message.textContent).toBe("网络已断开");
        expect(icon.hidden).toBe(false);
        expect(alert.hidden).toBe(false);

        navigator.onLine = true;
        document.dispatchEvent(new CustomEvent("htmx:error", { detail: { ctx: {} } }));

        expect(message.textContent).toBe("无法连接服务器");

        const controller = new AbortController();
        controller.abort("timeout");
        document.dispatchEvent(new CustomEvent("htmx:error", {
            detail: { ctx: { request: { signal: controller.signal } }, error: "timeout" },
        }));

        expect(message.textContent).toBe("请求超时");
        expect(icon.hidden).toBe(true);

        document.dispatchEvent(new CustomEvent("htmx:error", {
            detail: { ctx: { response: { status: 200 } }, error: new Error("Swap failed") },
        }));

        expect(message.textContent).toBe("页面交互失败");
    });
});

test("ignores requests intentionally cancelled by HTMX", () => {
    withErrorAlert(({ alert }) => {
        const controller = new AbortController();
        controller.abort();
        document.dispatchEvent(new CustomEvent("htmx:error", {
            detail: { ctx: { request: { signal: controller.signal } }, error: controller.signal.reason },
        }));

        expect(alert.hidden).toBe(true);
    });
});

test("allows successful head merges but keeps error responses from changing the current page head", () => {
    const originalDocument = globalThis.document;

    try {
        globalThis.document = new EventTarget();
        setupHtmxErrorAlert();

        for (const status of [200, 404, 500]) {
            const event = new CustomEvent("htmx:head:before:merge", {
                cancelable: true,
                detail: { ctx: { response: { status } } },
            });

            document.dispatchEvent(event);
            expect(event.defaultPrevented).toBe(status >= 400);
        }
    } finally {
        globalThis.document = originalDocument;
    }
});
