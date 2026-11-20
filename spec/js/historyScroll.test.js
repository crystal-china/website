import { afterEach, beforeEach, expect, mock, test } from "bun:test";
import setupHistoryScroll from "../../src/js/historyScroll.js";

const originalDocument = globalThis.document;
const originalWindow = globalThis.window;
const originalHistory = globalThis.history;

beforeEach(() => {
    globalThis.document = new EventTarget();
    globalThis.window = { scrollX: 0, scrollY: 850, scrollTo: mock(() => {}) };
    globalThis.history = {
        state: { htmx: true, existing: "preserved" },
        replaceState(state) { this.state = state; },
    };
    setupHistoryScroll();
});

afterEach(() => {
    globalThis.document = originalDocument;
    globalThis.window = originalWindow;
    globalThis.history = originalHistory;
});

function swap(headers = {}, status = 200) {
    document.dispatchEvent(new CustomEvent("htmx:after:swap", {
        detail: { ctx: { request: { headers }, response: { status } } },
    }));
}

test("saves the outgoing scroll position while preserving existing history state", () => {
    document.dispatchEvent(new CustomEvent("htmx:before:history:update"));

    expect(history.state).toEqual({
        htmx: true,
        existing: "preserved",
        scrollPosition: { left: 0, top: 850 },
    });
});

test("restores the list position only after its history response has been swapped", () => {
    document.dispatchEvent(new CustomEvent("htmx:before:history:update"));
    const listState = history.state;

    history.state = { htmx: true };
    window.scrollY = 0;
    swap();

    expect(window.scrollTo).not.toHaveBeenCalled();

    history.state = listState;
    swap({ "HX-History-Restore-Request": "true" });

    expect(window.scrollTo).toHaveBeenCalledWith({ left: 0, top: 850, behavior: "instant" });
});

test("does not scroll for normal swaps, failed history responses or entries without a saved position", () => {
    swap({ "HX-History-Restore-Request": "true" });
    history.state.scrollPosition = { left: 0, top: 850 };
    swap();
    swap({ "HX-History-Restore-Request": "true" }, 500);

    expect(window.scrollTo).not.toHaveBeenCalled();
});

test("restores a saved position at the top of the page", () => {
    history.state.scrollPosition = { left: 0, top: 0 };
    swap({ "HX-History-Restore-Request": "true" });

    expect(window.scrollTo).toHaveBeenCalledWith({ left: 0, top: 0, behavior: "instant" });
});
