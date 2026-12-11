import t from "./i18n.js";

export default function setupQuoteSelection(htmx) {
    const button = document.createElement("button");
    button.type = "button";
    button.hidden = true;
    button.className = "fixed z-50 cursor-pointer rounded-md bg-gray-900 px-3 py-1.5 text-sm font-medium text-white shadow-lg hover:bg-gray-700";
    let selected;
    let pending = false;
    let frame;

    document.addEventListener("selectionchange", () => {
        cancelAnimationFrame(frame);
        frame = requestAnimationFrame(show);
    });
    document.addEventListener("scroll", hide, true);
    window.addEventListener("resize", hide);
    document.addEventListener("htmx:before:swap", hide);
    document.addEventListener("keydown", (event) => {
        if (event.key === "Escape") hide();
    });
    button.addEventListener("pointerdown", (event) => event.preventDefault());
    button.addEventListener("click", quote);

    function hide() {
        cancelAnimationFrame(frame);
        button.hidden = true;
        selected = null;
    }

    function show() {
        hide();
        if (pending) return;

        const selection = window.getSelection();
        if (!selection || selection.rangeCount !== 1 || selection.isCollapsed) return;

        const range = selection.getRangeAt(0);
        const body = commentBody(range.startContainer);
        if (!body || body !== commentBody(range.endContainer)) return;

        const text = selection.toString().trim();
        const reply = document.getElementById(`comment-${body.dataset.quoteCommentId}-controls`)
            ?.querySelector("[data-comment-reply]");
        if (!text || !reply || reply.disabled || !reply.getClientRects().length) return;

        const rect = range.getBoundingClientRect();
        if (!rect.width && !rect.height) return;

        selected = { body, reply, text };
        button.textContent = t("quote");
        if (!button.isConnected) document.body.append(button);
        button.hidden = false;
        const left = Math.max(8, Math.min(rect.left, window.innerWidth - button.offsetWidth - 8));
        const top = rect.top > button.offsetHeight + 16
            ? rect.top - button.offsetHeight - 8 : rect.bottom + 8;
        button.style.left = `${left}px`;
        button.style.top = `${Math.max(8, Math.min(top, window.innerHeight - button.offsetHeight - 8))}px`;
    }

    function commentBody(node) {
        const element = node.nodeType === Node.ELEMENT_NODE ? node : node.parentElement;
        return element?.closest("[data-quote-comment-id]");
    }

    async function quote() {
        if (!selected || pending) return;
        const { body, reply, text } = selected;
        hide();
        if (!body.isConnected || !reply.isConnected || reply.disabled || !reply.getClientRects().length) return;

        const link = `[${t("quote")} #${body.dataset.quoteCommentId}](${body.dataset.quoteSource})`;
        const quoted = `> ${link}\n>\n${text.split(/\r?\n/).map((line) => `> ${line}`).join("\n")}\n\n`;
        const append = (event) => {
            if (!event.detail.ctx.response.raw.ok) return;
            const textarea = document.querySelector('#comment-dialog form textarea[name="content"]');
            if (!textarea) return;

            // HTMX 已初始化表单并恢复草稿；追加引用后触发原有草稿保存。
            textarea.value = textarea.value.trim() ? `${textarea.value.trimEnd()}\n\n${quoted}` : quoted;
            textarea.dispatchEvent(new Event("input", { bubbles: true }));
            textarea.focus();
            textarea.setSelectionRange(textarea.value.length, textarea.value.length);
        };

        pending = true;
        reply.addEventListener("htmx:after:swap", append, { once: true });
        try {
            await htmx.ajax("GET", reply.getAttribute("hx-get"), { source: reply });
        } finally {
            reply.removeEventListener("htmx:after:swap", append);
            pending = false;
        }
    }
}
