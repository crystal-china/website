import { expect, test } from "bun:test";
import setupHtmxErrorAlert from "../../src/js/htmxErrorAlert.js";

test("shows the closed-topic message for its error code and preserves generic status messages", () => {
    const originalDocument = globalThis.document;
    const originalSetTimeout = globalThis.setTimeout;
    const message = { textContent: "" };
    const icon = { hidden: true };
    const alert = {
        hidden: true,
        querySelector: (selector) => selector === "[data-htmx-error-message]" ? message : icon,
    };
    const translations = { textContent: JSON.stringify({ topic_closed: "主题已关闭，无法回复。", conflict: "发生冲突" }) };

    try {
        globalThis.setTimeout = () => 0;
        globalThis.document = Object.assign(new EventTarget(), {
            getElementById: (id) => id === "htmx-error-alert" ? alert : translations,
        });
        setupHtmxErrorAlert({});

        for (const [code, expected] of [["topic_closed", "主题已关闭，无法回复。"], [null, "发生冲突"], ["unknown", "发生冲突"]]) {
            const headers = code ? { "X-Error-Code": code } : {};
            const raw = new Response(null, { status: 409, headers });

            document.dispatchEvent(new CustomEvent("htmx:response:error", {
                detail: { ctx: { response: { status: 409, raw } } },
            }));

            expect(message.textContent).toBe(expected);
            expect(alert.hidden).toBe(false);
        }
    } finally {
        globalThis.document = originalDocument;
        globalThis.setTimeout = originalSetTimeout;
    }
});

test("allows successful head merges but keeps error responses from changing the current page head", () => {
    const originalDocument = globalThis.document;

    try {
        globalThis.document = new EventTarget();
        setupHtmxErrorAlert({});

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
