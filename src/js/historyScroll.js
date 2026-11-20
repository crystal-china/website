// HTMX 4 已经通过浏览器的 Navigation API 处理恢复, 但是 Firefox 的实现存在时序问题，
// 因此退回 popstate，效果仍不总是可靠。
// 此扩展保存离开页面时的滚动位置，确保在 Firefox 下， HTMX 重新显示历史页面后恢复。
export default function setupHistoryScroll() {
    document.addEventListener("htmx:before:history:update", () => {
        history.replaceState({
            ...history.state,
            scrollPosition: { left: window.scrollX, top: window.scrollY },
        }, "");
    });

    document.addEventListener("htmx:after:swap", (event) => {
        const ctx = event.detail.ctx;

        if (ctx.request.headers["HX-History-Restore-Request"] !== "true" || ctx.response.status >= 400) {
            return;
        }

        const position = history.state?.scrollPosition;

        if (position) {
            window.scrollTo({ ...position, behavior: "instant" });
        }
    });
}
