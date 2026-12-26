import { afterEach, beforeEach, expect, mock, spyOn, test } from "bun:test";
import pasteImage from "../../src/js/pasteImage.js";

const original = {
    document: globalThis.document,
    window: globalThis.window,
    createImageBitmap: globalThis.createImageBitmap,
    fetch: globalThis.fetch,
    alert: globalThis.alert,
};
const MIB = 1024 * 1024;
let handlePaste;
let textarea;
let output;
let errors;

beforeEach(() => {
    const translations = { textContent: JSON.stringify({
        file_too_large: "Maximum %{size}MB",
        upload_failed: "Upload failed: %{message}",
        upload_error: "Upload error",
    }) };
    globalThis.document = {
        getElementById: () => translations,
        querySelector: () => ({ content: "csrf-token" }),
        createElement: () => ({
            getContext: () => ({ drawImage() {} }),
            toBlob: (callback) => callback(output),
        }),
    };
    globalThis.window = { location: { origin: "https://forum.example.com" } };
    globalThis.createImageBitmap = mock(async () => ({ width: 100, height: 100, close() {} }));
    globalThis.fetch = mock(async () => new Response(JSON.stringify({
        id: "image", ext: ".webp", directLink: "https://patchy.invalid/-/file/image",
    })));
    globalThis.alert = mock();
    errors = spyOn(console, "error").mockImplementation(() => {});
    textarea = {
        value: "Before ", selectionStart: 7, selectionEnd: 7,
        addEventListener: (_, listener) => { handlePaste = listener; },
        setSelectionRange() {}, focus() {}, dispatchEvent: mock(),
    };
    pasteImage(textarea);
});

afterEach(() => {
    Object.assign(globalThis, original);
    errors.mockRestore();
});

async function paste(size, type) {
    const file = new File([new Uint8Array(size)], "image.original", { type });
    await handlePaste({
        clipboardData: { items: [{ type, getAsFile: () => file }] },
        preventDefault() {},
    });
}

test("allows a source above 2 MiB when conversion reduces it to the upload limit", async () => {
    output = new Blob([new Uint8Array(2 * MIB)], { type: "image/webp" });
    await paste(5 * MIB, "image/jpeg");
    expect(globalThis.fetch).toHaveBeenCalledTimes(1);
    expect(globalThis.fetch.mock.calls[0][0]).toBe("/uploads");
    const options = globalThis.fetch.mock.calls[0][1];
    const uploaded = options.body.get("file");
    expect(options.body.has("source")).toBe(false);
    expect(uploaded.size).toBe(2 * MIB);
    expect(uploaded.name).toBe("image.webp");
    expect(uploaded.type).toBe("image/webp");
    expect(options.headers["X-CSRF-TOKEN"]).toBe("csrf-token");
    expect(textarea.value).toBe("Before ![image](https://forum.example.com/files/image.webp)");
    expect(textarea.dispatchEvent).toHaveBeenCalledTimes(1);
});

test("rejects converted files above 2 MiB without issuing an upload", async () => {
    output = new Blob([new Uint8Array(2 * MIB + 1)], { type: "image/webp" });
    await paste(3 * MIB, "image/jpeg");
    expect(globalThis.fetch).not.toHaveBeenCalled();
    expect(textarea.value).toContain("Upload failed: Maximum 2MB");
    expect(textarea.value).not.toContain("Uploading_");
    expect(textarea.dispatchEvent).toHaveBeenCalledTimes(1);
});

test("applies the same final limit to original files kept without conversion", async () => {
    await paste(2 * MIB, "image/gif");
    expect(globalThis.fetch).toHaveBeenCalledTimes(1);
    await paste(2 * MIB + 1, "image/gif");
    expect(globalThis.fetch).toHaveBeenCalledTimes(1);
    expect(textarea.value).toContain("Upload failed: Maximum 2MB");
    expect(globalThis.createImageBitmap).not.toHaveBeenCalled();
});

test("rejects sources above 5 MiB before decoding or uploading", async () => {
    await paste(5 * MIB + 1, "image/jpeg");
    expect(globalThis.alert).toHaveBeenCalledWith("Maximum 5MB");
    expect(globalThis.createImageBitmap).not.toHaveBeenCalled();
    expect(globalThis.fetch).not.toHaveBeenCalled();
    expect(textarea.value).toBe("Before ");
});

test("shows Patchy's upload error and saves the changed draft", async () => {
    globalThis.fetch = mock(async () => new Response(JSON.stringify({ error: "File is too big" }), { status: 413 }));
    await paste(100, "image/gif");
    expect(textarea.value).toContain("Upload failed: File is too big");
    expect(textarea.value).not.toContain("Uploading_");
    expect(textarea.dispatchEvent).toHaveBeenCalledTimes(1);
});

test("handles non-JSON proxy errors without showing JSON parsing details", async () => {
    globalThis.fetch = mock(async () => new Response("<html>Forbidden</html>", { status: 403 }));
    await paste(100, "image/gif");
    expect(textarea.value).toContain("Upload failed: Upload error");
    expect(textarea.value).not.toContain("Uploading_");
});

test("rejects an incomplete successful upload response", async () => {
    globalThis.fetch = mock(async () => new Response(JSON.stringify({ id: "image" })));
    await paste(100, "image/gif");
    expect(textarea.value).toContain("Upload failed: Upload error");
});
