import setupUserAutocomplete from "./userAutocomplete.js";

export default function setupMentions(textarea) {
    function currentToken() {
        if (textarea.selectionStart !== textarea.selectionEnd) {
            return null;
        }
        const end = textarea.selectionStart;
        const source = textarea.value.slice(0, end);
        const topicMatch = source.match(/(?:^|[^A-Za-z0-9_\/#&])#([1-9][0-9]{3,})$/u);
        const match = topicMatch || source.match(/(?:^|[^A-Za-z0-9@])@([^\s<>`,，。!！?？:：;；@]*)$/u);

        if (!match) return null;

        const start = end - match[1].length - 1;
        let backslashes = 0;

        for (let index = start - 1; index >= 0 && textarea.value[index] === "\\"; index--) {
            backslashes++;
        }

        if (backslashes % 2 === 1) return null;

        return { start, end, prefix: match[1], type: topicMatch ? "topic" : "user" };
    }

    setupUserAutocomplete(textarea, {
        currentToken,
        replace(suggestion, token) {
            const reference = token.type === "topic" ? `#${suggestion.id}` : `@${suggestion.login_name}`;
            textarea.setRangeText(`${reference} `, token.start, token.end, "end");
            textarea.dispatchEvent(new Event("input", { bubbles: true }));
        },
        selectFirst: true,
        selectOnTab: true,
        requestUrl: (token) => token.type === "topic" ? textarea.dataset.topicsAutocompleteUrl : textarea.dataset.usersAutocompleteUrl,
        requestDelay: (token) => token.type === "topic" ? 500 : 250,
        displayText: (suggestion, token) => token.type === "topic" ? `#${suggestion.id} ${suggestion.title}` : `${suggestion.nickname} @${suggestion.login_name}`,
    });
}
