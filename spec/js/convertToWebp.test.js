import { afterEach, beforeEach, expect, mock, test } from "bun:test";
import convertToWebp from "../../src/js/convertToWebp.js";

const originalDocument = globalThis.document;
const originalCreateImageBitmap = globalThis.createImageBitmap;
let image;
let canvas;
let output;

beforeEach(() => {
    image = { width: 1361, height: 663, close: mock() };
    output = new Blob(["webp"], { type: "image/webp" });
    canvas = {
        getContext: mock(() => ({ drawImage: mock() })),
        toBlob: mock((callback) => callback(output)),
    };
    globalThis.createImageBitmap = mock(async () => image);
    globalThis.document = { createElement: mock(() => canvas) };
});

afterEach(() => {
    globalThis.document = originalDocument;
    globalThis.createImageBitmap = originalCreateImageBitmap;
});

function source(type = "image/png", name = "screenshot.png") {
    return new File([new Uint8Array(100)], name, { type });
}

test("converts static screenshots without resizing and names the actual WebP file", async () => {
    for (const type of ["image/png", "image/jpeg", "image/bmp", "image/x-ms-bmp"]) {
        const file = source(type);
        const result = await convertToWebp(file);
        expect(result.name).toBe("screenshot.webp");
        expect(result.type).toBe("image/webp");
        expect(result.size).toBe(4);
        expect(canvas.width).toBe(image.width);
        expect(canvas.height).toBe(image.height);
        expect(canvas.toBlob.mock.calls.at(-1).slice(1)).toEqual(["image/webp", 0.85]);
    }
    expect(image.close).toHaveBeenCalledTimes(4);
});

test("keeps the original when WebP is unsupported, empty or not smaller", async () => {
    const file = source();
    for (const blob of [null, new Blob(["png"], { type: "image/png" }),
        new Blob([], { type: "image/webp" }),
        new Blob([new Uint8Array(100)], { type: "image/webp" }),
        new Blob([new Uint8Array(101)], { type: "image/webp" })]) {
        output = blob;
        expect(await convertToWebp(file)).toBe(file);
    }
    expect(image.close).toHaveBeenCalledTimes(5);
});

test("keeps animated or unsupported formats and does not recompress existing WebP", async () => {
    for (const type of ["image/gif", "image/webp", "image/avif", "image/svg+xml"]) {
        const file = source(type);
        expect(await convertToWebp(file)).toBe(file);
    }
    const chunks = new Uint8Array(20);
    new DataView(chunks.buffer).setUint32(12, 0x6163544c);
    const apng = new File([chunks], "animated.png", { type: "image/png" });
    expect(await convertToWebp(apng)).toBe(apng);
    expect(globalThis.createImageBitmap).not.toHaveBeenCalled();
});

test("falls back when decoding or encoding fails and closes decoded images", async () => {
    const file = source();
    canvas.toBlob = () => { throw new Error("Encoding failed"); };
    expect(await convertToWebp(file)).toBe(file);
    expect(image.close).toHaveBeenCalledTimes(1);

    canvas.getContext = () => null;
    expect(await convertToWebp(file)).toBe(file);
    expect(image.close).toHaveBeenCalledTimes(2);

    globalThis.createImageBitmap = async () => { throw new Error("Invalid image"); };
    expect(await convertToWebp(file)).toBe(file);
    expect(image.close).toHaveBeenCalledTimes(2);
});
